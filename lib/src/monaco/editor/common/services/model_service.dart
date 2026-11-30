// Port of vscode/src/vs/editor/common/services/modelService.ts (591 lines) @bfbf12b. Translated 1:1. Do not refactor.
//
// Adaptations (Dart has no structural typing / DI decorators / JS `undefined`):
//  * constructor-injection decorators are replaced by positional parameters;
//    `IInstantiationService.createInstance(TextModel, ...)` becomes the injected
//    [ModelServiceTextModelFactory] (Dart's `IInstantiationServiceType` has no
//    `get`/typed `createInstance` and `TextModel` takes named parameters).
//  * `ITextModel` is erased to `Object?` in `../model.dart`, so internal
//    signatures use the concrete [TextModel] (the only implementation);
//    `updateModel` keeps the `ITextModelForModelService` interface parameter and
//    casts once at the boundary.
//  * `ITextBuffer` is a marker in `pieceTreeTextBuffer.dart`, so
//    `_commonPrefix` / `_commonSuffix` / `_computeEdits` / `updateModel` cast the
//    buffer to the concrete [PieceTreeTextBuffer] to read line content.
//  * static `_computeEdits` is renamed `computeEdits`: Dart privacy is
//    library-scoped, so the record-replay test (another library) cannot call a
//    leading-underscore member. The method itself is kept 1:1.
//  * `IConfigurationService.getValue(...)` overloads are named `getValue$3`
//    (section + overrides) and `getValue$1` (section); overrides are carried by
//    the local `_Overrides` implementing `IConfigurationOverrides`.
//  * the `'editor'` config value is a `Map<String, Object?>` here; JS
//    `typeof x !== 'undefined'` becomes `containsKey`, `Boolean(x)` / `!!x`
//    become `_truthy` (also treats the truthy `jsUndefined` sentinel safely).
//  * `Object.create(null)` -> `Map<String, ...>`; `Date.now()` ->
//    `DateTime.now().millisecondsSinceEpoch`.
//  * `EditStackElement = Single | Multi` has two heapSize shapes; a local
//    `_heapSize` helper branches instead of passing the source's ignored arg.
//  * `IModelLanguageChangedEvent` is carried by `Map<String, dynamic>` (the
//    ported tokenization part's event type); `e['oldLanguage']` is the id.
//  * emitters/events expose `ITextModelForModelService`; ModelService implements
//    `IModelServiceType` (with `languageIdOrSelection` widened to `Object`).
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/hash.dart' show StringSHA1;
import '../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../base/common/network.dart' show Schemas;
import '../../../base/common/objects.dart' show equals;
import '../../../base/common/platform.dart' as platform;
import '../../../base/common/uri.dart' show URI;
import '../../../platform/configuration/common/configuration.dart'
    show IConfigurationChangeEvent, IConfigurationOverrides;
import '../../../platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import '../../../platform/undo_redo/common/undo_redo.dart'
    show
        IUndoRedoElement,
        IUndoRedoServiceType,
        IPastFutureElements,
        ResourceEditStackSnapshot;
import '../config/editor_options.dart' show clampedInt;
import '../core/edit_operation.dart' show EditOperation, ISingleEditOperation;
import '../core/misc/text_model_defaults.dart' show EDITOR_MODEL_DEFAULTS;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../languages/language.dart' show ILanguageSelection;
import '../languages/modes_registry.dart' show PLAINTEXT_LANGUAGE_ID;
import '../model.dart'
    show DefaultEndOfLine, EndOfLinePreference, EndOfLineSequence;
import '../model/edit_stack.dart'
    show
        IValidEditOperationCarrier,
        MultiModelEditStackElement,
        SingleModelEditStackElement,
        isEditStackElement;
import '../model/piece_tree_text_buffer/piece_tree_base.dart' show ITextSnapshot;
import '../model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show ITextBuffer, PieceTreeTextBuffer;
import '../model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart'
    show ITextBufferFactoryCreateResult;
import '../model/text_model.dart'
    show
        ITextModelCreationOptions,
        ITextModelUpdateOptions,
        TextModel,
        createTextBuffer;
import '../text_model_edit_source.dart' show EditSources, TextModelEditSource;
import './model.dart'
    show IModelServiceType, ITextModelForModelService;
import './text_resource_configuration.dart'
    show ITextResourcePropertiesServiceType;

/// 1:1: `function MODEL_ID(resource) { return resource.toString(); }`
String MODEL_ID(URI resource) => resource.toString();

/// 1:1: `ISingleEditOperation` result array alias (keeps signatures readable).
typedef ISingleEditOperationList = List<ISingleEditOperation>;

/// 1:1: `function (value, languageIdOrSelection, creationOptions, resource)`
/// — replaces `this._instantiationService.createInstance(TextModel, ...)`.
typedef ModelServiceTextModelFactory = TextModel Function(
    Object value,
    Object languageIdOrSelection,
    ITextModelCreationOptions creationOptions,
    URI? associatedResource);

/// 1:1: local `IConfigurationOverrides` carrier (`{ overrideIdentifier, resource }`).
class _Overrides implements IConfigurationOverrides {
  _Overrides({this.overrideIdentifier, this.resource});

  @override
  final String? overrideIdentifier;
  @override
  final URI? resource;
}

/// JS truthiness (`Boolean(x)` / `!!x`), safe for the `jsUndefined` sentinel.
bool _truthy(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// 1:1: `class ModelData implements IDisposable`.
class ModelData implements IDisposable {
  final DisposableStore _modelEventListeners = DisposableStore();

  ModelData(
    this.model,
    void Function(TextModel model) onWillDispose,
    void Function(TextModel model, Map<String, dynamic> e) onDidChangeLanguage,
  ) {
    _modelEventListeners.add(model.onWillDispose((dynamic _) => onWillDispose(model)));
    _modelEventListeners.add(
        model.onDidChangeLanguage((Map<String, dynamic> e) =>
            onDidChangeLanguage(model, e)));
  }

  final TextModel model;

  @override
  void dispose() {
    _modelEventListeners.dispose();
  }
}

/// 1:1: `interface IRawEditorConfig`.
class IRawEditorConfig {
  Object? tabSize;
  Object? indentSize;
  Object? insertSpaces;
  Object? detectIndentation;
  Object? trimAutoWhitespace;
  Object? creationOptions;
  Object? largeFileOptimizations;
  Object? bracketPairColorization;
}

/// 1:1: `interface IRawConfig` — carried as a `Map<String, Object?>` by callers.
typedef IRawConfig = Map<String, Object?>;

/// 1:1: `const DEFAULT_EOL = (platform.isLinux || platform.isMacintosh) ? LF : CRLF`.
final int DEFAULT_EOL = (platform.isLinux || platform.isMacintosh)
    ? DefaultEndOfLine.LF
    : DefaultEndOfLine.CRLF;

/// 1:1: `class DisposedModelInfo`.
class DisposedModelInfo {
  DisposedModelInfo(
    this.uri,
    this.initialUndoRedoSnapshot,
    this.time,
    this.sharesUndoRedoStack,
    this.heapSize,
    this.sha1,
    this.versionId,
    this.alternativeVersionId,
  );

  final URI uri;
  final ResourceEditStackSnapshot? initialUndoRedoSnapshot;
  final int time;
  final bool sharesUndoRedoStack;
  final int heapSize;
  final String sha1;
  final int versionId;
  final int alternativeVersionId;
}

/// 1:1: `export class ModelService extends Disposable implements IModelService`.
class ModelService extends Disposable implements IModelServiceType {
  static const int MAX_MEMORY_FOR_CLOSED_FILES_UNDO_STACK = 20 * 1024 * 1024;

  late final Emitter<ITextModelForModelService> _onModelAdded;
  late final Event<ITextModelForModelService> onModelAdded;

  late final Emitter<ITextModelForModelService> _onModelRemoved;
  late final Event<ITextModelForModelService> onModelRemoved;

  late final Emitter<({ITextModelForModelService model, String oldLanguageId})>
      _onModelModeChanged;
  late final Event<({ITextModelForModelService model, String oldLanguageId})>
      onModelLanguageChanged;

  late Map<String, ITextModelCreationOptions>
      _modelCreationOptionsByLanguageAndResource;

  /// All the models known in the system.
  final Map<String, ModelData> _models = <String, ModelData>{};
  final Map<String, DisposedModelInfo> _disposedModels =
      <String, DisposedModelInfo>{};
  int _disposedModelsHeapSize = 0;

  final IConfigurationServiceType _configurationService;
  final ITextResourcePropertiesServiceType _resourcePropertiesService;
  final IUndoRedoServiceType _undoRedoService;
  // Kept 1:1 with the source constructor; model creation goes through
  // `_textModelFactory` (see Adaptation list).
  // ignore: unused_field
  final IInstantiationServiceType _instantiationService;
  final ModelServiceTextModelFactory _textModelFactory;

  ModelService(
    this._configurationService,
    this._resourcePropertiesService,
    this._undoRedoService,
    this._instantiationService, {
    required ModelServiceTextModelFactory textModelFactory,
  }) : _textModelFactory = textModelFactory {
    _onModelAdded = register(Emitter<ITextModelForModelService>());
    onModelAdded = _onModelAdded.event;

    _onModelRemoved = register(Emitter<ITextModelForModelService>());
    onModelRemoved = _onModelRemoved.event;

    _onModelModeChanged = register(
        Emitter<({ITextModelForModelService model, String oldLanguageId})>());
    onModelLanguageChanged = _onModelModeChanged.event;

    _modelCreationOptionsByLanguageAndResource =
        <String, ITextModelCreationOptions>{};

    register(_configurationService.onDidChangeConfiguration(
        (IConfigurationChangeEvent e) => _updateModelOptions(e)));
    _updateModelOptions(null);
  }

  static ITextModelCreationOptions _readModelOptions(
      IRawConfig config, bool isForSimpleWidget) {
    num tabSize = EDITOR_MODEL_DEFAULTS['tabSize']! as num;
    final Object? editorRaw = config['editor'];
    final Map<String, Object?>? editor =
        editorRaw is Map<String, Object?> ? editorRaw : null;
    if (editor != null && editor.containsKey('tabSize')) {
      tabSize = clampedInt(editor['tabSize'],
          EDITOR_MODEL_DEFAULTS['tabSize']!, 1, 100) as num;
    }

    Object indentSize = 'tabSize';
    if (editor != null &&
        editor.containsKey('indentSize') &&
        editor['indentSize'] != 'tabSize') {
      indentSize = clampedInt(editor['indentSize'], 'tabSize', 1, 100);
    }

    bool insertSpaces = EDITOR_MODEL_DEFAULTS['insertSpaces']! as bool;
    if (editor != null && editor.containsKey('insertSpaces')) {
      insertSpaces = (editor['insertSpaces'] == 'false'
          ? false
          : _truthy(editor['insertSpaces']));
    }

    int newDefaultEOL = DEFAULT_EOL;
    final Object? eol = config['eol'];
    if (eol == '\r\n') {
      newDefaultEOL = DefaultEndOfLine.CRLF;
    } else if (eol == '\n') {
      newDefaultEOL = DefaultEndOfLine.LF;
    }

    bool trimAutoWhitespace =
        EDITOR_MODEL_DEFAULTS['trimAutoWhitespace']! as bool;
    if (editor != null && editor.containsKey('trimAutoWhitespace')) {
      trimAutoWhitespace = (editor['trimAutoWhitespace'] == 'false'
          ? false
          : _truthy(editor['trimAutoWhitespace']));
    }

    bool detectIndentation =
        EDITOR_MODEL_DEFAULTS['detectIndentation']! as bool;
    if (editor != null && editor.containsKey('detectIndentation')) {
      detectIndentation = (editor['detectIndentation'] == 'false'
          ? false
          : _truthy(editor['detectIndentation']));
    }

    bool largeFileOptimizations =
        EDITOR_MODEL_DEFAULTS['largeFileOptimizations']! as bool;
    if (editor != null && editor.containsKey('largeFileOptimizations')) {
      largeFileOptimizations = (editor['largeFileOptimizations'] == 'false'
          ? false
          : _truthy(editor['largeFileOptimizations']));
    }
    Object? bracketPairColorizationOptions =
        EDITOR_MODEL_DEFAULTS['bracketPairColorizationOptions'];
    final Object? bpRaw = editor?['bracketPairColorization'];
    if (_truthy(bpRaw) && bpRaw is Map<String, Object?>) {
      bracketPairColorizationOptions = <String, Object?>{
        'enabled': _truthy(bpRaw['enabled']),
        'independentColorPoolPerBracketType':
            _truthy(bpRaw['independentColorPoolPerBracketType']),
      };
    }

    return ITextModelCreationOptions(
      isForSimpleWidget: isForSimpleWidget,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      detectIndentation: detectIndentation,
      defaultEOL: newDefaultEOL,
      trimAutoWhitespace: trimAutoWhitespace,
      largeFileOptimizations: largeFileOptimizations,
      bracketPairColorizationOptions: bracketPairColorizationOptions,
    );
  }

  String _getEOL(URI? resource, String language) {
    if (resource != null) {
      return _resourcePropertiesService.getEOL(resource, language);
    }
    final Object? eol = _configurationService.getValue$3(
        'files.eol', _Overrides(overrideIdentifier: language, resource: null));
    if (_truthy(eol) && eol is String && eol != 'auto') {
      return eol;
    }
    return platform.OS == platform.OperatingSystem.Linux ||
            platform.OS == platform.OperatingSystem.Macintosh
        ? '\n'
        : '\r\n';
  }

  bool _shouldRestoreUndoStack() {
    final Object? result =
        _configurationService.getValue$1('files.restoreUndoStack');
    if (result is bool) {
      return result;
    }
    return true;
  }

  @override
  ITextModelCreationOptions getCreationOptions(Object languageIdOrSelection,
      URI? resource, bool isForSimpleWidget) {
    final String language = (languageIdOrSelection is String
        ? languageIdOrSelection
        : (languageIdOrSelection as ILanguageSelection).languageId);
    ITextModelCreationOptions? creationOptions =
        _modelCreationOptionsByLanguageAndResource['$language$resource'];
    if (creationOptions == null) {
      final Object? editor = _configurationService.getValue$3(
          'editor',
          _Overrides(overrideIdentifier: language, resource: resource));
      final String eol = _getEOL(resource, language);
      creationOptions = ModelService._readModelOptions(<String, Object?>{
        'editor': editor,
        'eol': eol,
      }, isForSimpleWidget);
      _modelCreationOptionsByLanguageAndResource['$language$resource'] =
          creationOptions;
    }
    return creationOptions;
  }

  void _updateModelOptions(IConfigurationChangeEvent? e) {
    final Map<String, ITextModelCreationOptions>
        oldOptionsByLanguageAndResource =
        _modelCreationOptionsByLanguageAndResource;
    _modelCreationOptionsByLanguageAndResource =
        <String, ITextModelCreationOptions>{};

    // Update options on all models
    final List<String> keys = _models.keys.toList();
    for (int i = 0, len = keys.length; i < len; i++) {
      final String modelId = keys[i];
      final ModelData modelData = _models[modelId]!;
      final String language = modelData.model.getLanguageId();
      final URI uri = modelData.model.uri;

      if (e != null &&
          !e.affectsConfiguration(
              'editor', _Overrides(overrideIdentifier: language, resource: uri)) &&
          !e.affectsConfiguration('files.eol',
              _Overrides(overrideIdentifier: language, resource: uri))) {
        continue; // perf: skip if this model is not affected by configuration change
      }

      final ITextModelCreationOptions? oldOptions =
          oldOptionsByLanguageAndResource['$language$uri'];
      final ITextModelCreationOptions newOptions = getCreationOptions(
          language, uri, modelData.model.isForSimpleWidget);
      ModelService._setModelOptionsForModel(
          modelData.model, newOptions, oldOptions);
    }
  }

  static void _setModelOptionsForModel(TextModel model,
      ITextModelCreationOptions newOptions,
      ITextModelCreationOptions? currentOptions) {
    if (currentOptions != null &&
        currentOptions.defaultEOL != newOptions.defaultEOL &&
        model.getLineCount() == 1) {
      model.setEOL(newOptions.defaultEOL == DefaultEndOfLine.LF
          ? EndOfLineSequence.LF
          : EndOfLineSequence.CRLF);
    }

    if (currentOptions != null &&
        (currentOptions.detectIndentation == newOptions.detectIndentation) &&
        (currentOptions.insertSpaces == newOptions.insertSpaces) &&
        (currentOptions.tabSize == newOptions.tabSize) &&
        (currentOptions.indentSize == newOptions.indentSize) &&
        (currentOptions.trimAutoWhitespace == newOptions.trimAutoWhitespace) &&
        equals(currentOptions.bracketPairColorizationOptions,
            newOptions.bracketPairColorizationOptions)) {
      // Same indent opts, no need to touch the model
      return;
    }

    if (newOptions.detectIndentation) {
      model.detectIndentation(newOptions.insertSpaces, newOptions.tabSize.toInt());
      model.updateOptions(ITextModelUpdateOptions(
        trimAutoWhitespace: newOptions.trimAutoWhitespace,
        bracketColorizationOptions: newOptions.bracketPairColorizationOptions,
      ));
    } else {
      model.updateOptions(ITextModelUpdateOptions(
        insertSpaces: newOptions.insertSpaces,
        tabSize: newOptions.tabSize,
        indentSize: newOptions.indentSize,
        trimAutoWhitespace: newOptions.trimAutoWhitespace,
        bracketColorizationOptions: newOptions.bracketPairColorizationOptions,
      ));
    }
  }

  // --- begin IModelService

  void _insertDisposedModel(DisposedModelInfo disposedModelData) {
    _disposedModels[MODEL_ID(disposedModelData.uri)] = disposedModelData;
    _disposedModelsHeapSize += disposedModelData.heapSize;
  }

  DisposedModelInfo? _removeDisposedModel(URI resource) {
    final DisposedModelInfo? disposedModelData =
        _disposedModels[MODEL_ID(resource)];
    if (disposedModelData != null) {
      _disposedModelsHeapSize -= disposedModelData.heapSize;
    }
    _disposedModels.remove(MODEL_ID(resource));
    return disposedModelData;
  }

  void _ensureDisposedModelsHeapSize(int maxModelsHeapSize) {
    if (_disposedModelsHeapSize > maxModelsHeapSize) {
      // we must remove some old undo stack elements to free up some memory
      final List<DisposedModelInfo> disposedModels = <DisposedModelInfo>[];
      for (final DisposedModelInfo entry in _disposedModels.values) {
        if (!entry.sharesUndoRedoStack) {
          disposedModels.add(entry);
        }
      }
      disposedModels.sort((DisposedModelInfo a, DisposedModelInfo b) =>
          a.time - b.time);
      while (disposedModels.isNotEmpty &&
          _disposedModelsHeapSize > maxModelsHeapSize) {
        final DisposedModelInfo disposedModel = disposedModels.removeAt(0);
        _removeDisposedModel(disposedModel.uri);
        if (disposedModel.initialUndoRedoSnapshot != null) {
          _undoRedoService
              .restoreSnapshot(disposedModel.initialUndoRedoSnapshot!);
        }
      }
    }
  }

  /// 1:1: `element.heapSize(model.uri)` — `Single` ignores the argument while
  /// `Multi` uses it, so branch instead of forwarding.
  static int _heapSize(IUndoRedoElement element, URI resource) {
    if (element is SingleModelEditStackElement) {
      return element.heapSize();
    }
    if (element is MultiModelEditStackElement) {
      return element.heapSize(resource);
    }
    return 0;
  }

  ModelData _createModelData(Object value, Object languageIdOrSelection,
      URI? resource, bool isForSimpleWidget) {
    // create & save the model
    final ITextModelCreationOptions options = getCreationOptions(
        languageIdOrSelection, resource, isForSimpleWidget);
    final TextModel model =
        _textModelFactory(value, languageIdOrSelection, options, resource);
    if (resource != null && _disposedModels.containsKey(MODEL_ID(resource))) {
      final DisposedModelInfo disposedModelData =
          _removeDisposedModel(resource)!;
      final IPastFutureElements elements =
          _undoRedoService.getElements(resource);
      final ITextModelSHA1Computer sha1Computer = _getSHA1Computer();
      final bool sha1IsEqual = (sha1Computer.canComputeSHA1(model)
          ? sha1Computer.computeSHA1(model) == disposedModelData.sha1
          : false);
      if (sha1IsEqual || disposedModelData.sharesUndoRedoStack) {
        for (final IUndoRedoElement element in elements.past) {
          if (isEditStackElement(element) &&
              (element as dynamic).matchesResource(resource)) {
            (element as dynamic).setModel(model);
          }
        }
        for (final IUndoRedoElement element in elements.future) {
          if (isEditStackElement(element) &&
              (element as dynamic).matchesResource(resource)) {
            (element as dynamic).setModel(model);
          }
        }
        _undoRedoService.setElementsValidFlag(resource, true,
            (IUndoRedoElement element) =>
                (isEditStackElement(element) &&
                    (element as dynamic).matchesResource(resource)));
        if (sha1IsEqual) {
          model.overwriteVersionId(disposedModelData.versionId);
          model.overwriteAlternativeVersionId(
              disposedModelData.alternativeVersionId);
          model.overwriteInitialUndoRedoSnapshot(
              disposedModelData.initialUndoRedoSnapshot);
        }
      } else {
        if (disposedModelData.initialUndoRedoSnapshot != null) {
          _undoRedoService
              .restoreSnapshot(disposedModelData.initialUndoRedoSnapshot!);
        }
      }
    }
    final String modelId = MODEL_ID(model.uri);

    if (_models[modelId] != null) {
      // There already exists a model with this id => this is a programmer error
      throw StateError('ModelService: Cannot add model because it already exists!');
    }

    final ModelData modelData = ModelData(
      model,
      (TextModel model) => _onWillDispose(model),
      (TextModel model, Map<String, dynamic> e) =>
          _onDidChangeLanguage(model, e),
    );
    _models[modelId] = modelData;

    return modelData;
  }

  @override
  void updateModel(ITextModelForModelService modelArg, Object value,
      [TextModelEditSource? reason]) {
    final TextModel model = modelArg as TextModel;
    final ITextModelCreationOptions options = getCreationOptions(
        model.getLanguageId(), model.uri, model.isForSimpleWidget);
    final ITextBufferFactoryCreateResult createResult =
        createTextBuffer(value, options.defaultEOL);
    final ITextBuffer textBuffer = createResult.textBuffer;
    final IDisposable disposable = createResult.disposable;

    // Return early if the text is already set in that form
    if (model.equalsTextBuffer(textBuffer)) {
      disposable.dispose();
      return;
    }

    // Otherwise find a diff between the values and update model
    model.pushStackElement();
    model.pushEOL(
        (textBuffer as PieceTreeTextBuffer).getEOL() == '\r\n'
            ? EndOfLineSequence.CRLF
            : EndOfLineSequence.LF);
    model.pushEditOperations(
      <Selection>[],
      ModelService.computeEdits(model, textBuffer),
      (List<IValidEditOperationCarrier> inverse) => <Selection>[],
      null,
      reason ?? EditSources.unknown(name: 'updateModel'),
    );
    model.pushStackElement();
    disposable.dispose();
  }

  static int _commonPrefix(TextModel a, int aLen, int aDelta,
      PieceTreeTextBuffer b, int bLen, int bDelta) {
    final int maxResult = aLen < bLen ? aLen : bLen;

    int result = 0;
    for (int i = 0;
        i < maxResult &&
            a.getLineContent(aDelta + i) == b.getLineContent(bDelta + i);
        i++) {
      result++;
    }
    return result;
  }

  static int _commonSuffix(TextModel a, int aLen, int aDelta,
      PieceTreeTextBuffer b, int bLen, int bDelta) {
    final int maxResult = aLen < bLen ? aLen : bLen;

    int result = 0;
    for (int i = 0;
        i < maxResult &&
            a.getLineContent(aDelta + aLen - i) ==
                b.getLineContent(bDelta + bLen - i);
        i++) {
      result++;
    }
    return result;
  }

  /// Compute edits to bring `model` to the state of `textSource`.
  static List<ISingleEditOperation> computeEdits(
      TextModel model, ITextBuffer textBufferRaw) {
    final PieceTreeTextBuffer textBuffer =
        textBufferRaw as PieceTreeTextBuffer;
    final int modelLineCount = model.getLineCount();
    final int textBufferLineCount = textBuffer.getLineCount();
    final int commonPrefix = _commonPrefix(
        model, modelLineCount, 1, textBuffer, textBufferLineCount, 1);

    if (modelLineCount == textBufferLineCount &&
        commonPrefix == modelLineCount) {
      // equality case
      return <ISingleEditOperation>[];
    }

    final int commonSuffix = _commonSuffix(model, modelLineCount - commonPrefix,
        commonPrefix, textBuffer, textBufferLineCount - commonPrefix,
        commonPrefix);

    late Range oldRange;
    late Range newRange;
    if (commonSuffix > 0) {
      oldRange = Range(commonPrefix + 1, 1, modelLineCount - commonSuffix + 1, 1);
      newRange = Range(
          commonPrefix + 1, 1, textBufferLineCount - commonSuffix + 1, 1);
    } else if (commonPrefix > 0) {
      oldRange = Range(commonPrefix, model.getLineMaxColumn(commonPrefix),
          modelLineCount, model.getLineMaxColumn(modelLineCount));
      newRange = Range(
          commonPrefix,
          1 + textBuffer.getLineLength(commonPrefix),
          textBufferLineCount,
          1 + textBuffer.getLineLength(textBufferLineCount));
    } else {
      oldRange = Range(
          1, 1, modelLineCount, model.getLineMaxColumn(modelLineCount));
      newRange = Range(1, 1, textBufferLineCount,
          1 + textBuffer.getLineLength(textBufferLineCount));
    }

    return <ISingleEditOperation>[
      EditOperation.replaceMove(oldRange,
          textBuffer.getValueInRange(newRange, EndOfLinePreference.TextDefined)),
    ];
  }

  @override
  ITextModelForModelService createModel(
      Object value, ILanguageSelection? languageSelection,
      [URI? resource, bool isForSimpleWidget = false]) {
    late ModelData modelData;

    if (languageSelection != null) {
      modelData = _createModelData(
          value, languageSelection, resource, isForSimpleWidget);
    } else {
      modelData = _createModelData(
          value, PLAINTEXT_LANGUAGE_ID, resource, isForSimpleWidget);
    }

    _onModelAdded.fire(modelData.model);

    return modelData.model;
  }

  @override
  void destroyModel(URI resource) {
    // We need to support that not all models get disposed through this service
    // (i.e. model.dispose() should work!)
    final ModelData? modelData = _models[MODEL_ID(resource)];
    if (modelData == null) {
      return;
    }
    modelData.model.dispose();
  }

  @override
  List<ITextModelForModelService> getModels() {
    final List<ITextModelForModelService> ret = <ITextModelForModelService>[];

    final List<String> keys = _models.keys.toList();
    for (int i = 0, len = keys.length; i < len; i++) {
      final String modelId = keys[i];
      ret.add(_models[modelId]!.model);
    }

    return ret;
  }

  @override
  ITextModelForModelService? getModel(URI resource) {
    final String modelId = MODEL_ID(resource);
    final ModelData? modelData = _models[modelId];
    if (modelData == null) {
      return null;
    }
    return modelData.model;
  }

  // --- end IModelService

  bool _schemaShouldMaintainUndoRedoElements(URI resource) {
    return (resource.scheme == Schemas.file ||
        resource.scheme == Schemas.vscodeRemote ||
        resource.scheme == Schemas.vscodeUserData ||
        resource.scheme == Schemas.vscodeNotebookCell ||
        resource.scheme == 'fake-fs' // for tests
    );
  }

  void _onWillDispose(TextModel model) {
    final String modelId = MODEL_ID(model.uri);
    final ModelData? modelData = _models[modelId];

    final bool sharesUndoRedoStack =
        (_undoRedoService.getUriComparisonKey(model.uri) !=
            model.uri.toString());
    bool maintainUndoRedoStack = false;
    int heapSize = 0;
    if (sharesUndoRedoStack ||
        (_shouldRestoreUndoStack() &&
            _schemaShouldMaintainUndoRedoElements(model.uri))) {
      final IPastFutureElements elements =
          _undoRedoService.getElements(model.uri);
      if (elements.past.isNotEmpty || elements.future.isNotEmpty) {
        for (final IUndoRedoElement element in elements.past) {
          if (isEditStackElement(element) &&
              (element as dynamic).matchesResource(model.uri)) {
            maintainUndoRedoStack = true;
            heapSize += _heapSize(element, model.uri);
            (element as dynamic).setModel(model.uri); // remove reference from text buffer instance
          }
        }
        for (final IUndoRedoElement element in elements.future) {
          if (isEditStackElement(element) &&
              (element as dynamic).matchesResource(model.uri)) {
            maintainUndoRedoStack = true;
            heapSize += _heapSize(element, model.uri);
            (element as dynamic).setModel(model.uri); // remove reference from text buffer instance
          }
        }
      }
    }

    const int maxMemory = ModelService.MAX_MEMORY_FOR_CLOSED_FILES_UNDO_STACK;
    final ITextModelSHA1Computer sha1Computer = _getSHA1Computer();
    if (!maintainUndoRedoStack) {
      if (!sharesUndoRedoStack) {
        final ResourceEditStackSnapshot? initialUndoRedoSnapshot =
            modelData!.model.getInitialUndoRedoSnapshot();
        if (initialUndoRedoSnapshot != null) {
          _undoRedoService.restoreSnapshot(initialUndoRedoSnapshot);
        }
      }
    } else if (!sharesUndoRedoStack &&
        (heapSize > maxMemory || !sha1Computer.canComputeSHA1(model))) {
      // the undo stack for this file would never fit in the configured memory or
      // the file is very large, so don't bother with it.
      final ResourceEditStackSnapshot? initialUndoRedoSnapshot =
          modelData!.model.getInitialUndoRedoSnapshot();
      if (initialUndoRedoSnapshot != null) {
        _undoRedoService.restoreSnapshot(initialUndoRedoSnapshot);
      }
    } else {
      _ensureDisposedModelsHeapSize(maxMemory - heapSize);
      // We only invalidate the elements, but they remain in the undo-redo
      // service.
      _undoRedoService.setElementsValidFlag(model.uri, false,
          (IUndoRedoElement element) =>
              (isEditStackElement(element) &&
                  (element as dynamic).matchesResource(model.uri)));
      _insertDisposedModel(DisposedModelInfo(
          model.uri,
          modelData!.model.getInitialUndoRedoSnapshot(),
          DateTime.now().millisecondsSinceEpoch,
          sharesUndoRedoStack,
          heapSize,
          sha1Computer.computeSHA1(model),
          model.getVersionId(),
          model.getAlternativeVersionId()));
    }

    _models.remove(modelId);
    modelData!.dispose();

    // clean up cache
    _modelCreationOptionsByLanguageAndResource
        .remove('${model.getLanguageId()}${model.uri}');

    _onModelRemoved.fire(model);
  }

  void _onDidChangeLanguage(TextModel model, Map<String, dynamic> e) {
    final String oldLanguageId = e['oldLanguage'] as String;
    final String newLanguageId = model.getLanguageId();
    final ITextModelCreationOptions oldOptions =
        getCreationOptions(oldLanguageId, model.uri, model.isForSimpleWidget);
    final ITextModelCreationOptions newOptions =
        getCreationOptions(newLanguageId, model.uri, model.isForSimpleWidget);
    ModelService._setModelOptionsForModel(model, newOptions, oldOptions);
    _onModelModeChanged
        .fire((model: model, oldLanguageId: oldLanguageId));
  }

  ITextModelSHA1Computer _getSHA1Computer() {
    return DefaultModelSHA1Computer();
  }
}

/// 1:1: `export interface ITextModelSHA1Computer`.
abstract class ITextModelSHA1Computer {
  bool canComputeSHA1(TextModel model);
  String computeSHA1(TextModel model);
}

/// 1:1: `export class DefaultModelSHA1Computer implements ITextModelSHA1Computer`.
class DefaultModelSHA1Computer implements ITextModelSHA1Computer {
  // takes 200ms to compute a sha1 on a 10MB model on a new machine
  static const int MAX_MODEL_SIZE = 10 * 1024 * 1024;

  @override
  bool canComputeSHA1(TextModel model) {
    return (model.getValueLength() <= DefaultModelSHA1Computer.MAX_MODEL_SIZE);
  }

  @override
  String computeSHA1(TextModel model) {
    // compute the sha1
    final StringSHA1 shaComputer = StringSHA1();
    final ITextSnapshot snapshot = model.createSnapshot();
    String? text = snapshot.read();
    while (text != null) {
      shaComputer.update(text);
      text = snapshot.read();
    }
    return shaComputer.digest();
  }
}
