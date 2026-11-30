// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/wordHighlighter/browser/wordHighlighter.ts
// @bfbf12b (1027 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor` / `IActiveCodeEditor` / `ITextModel` / services /
//     `IEditorDecorationsCollection` are erased interfaces; they are carried
//     as `Object`/`dynamic` and supplied by the host editor (same convention as
//     linkedEditing.dart / bracketMatching.dart).
//   - `DocumentHighlight` (from languages.ts, still type-level upstream) is a
//     local runtime carrier with the exact `{ range, kind? }` shape.
//   - `TextualDocumentHighlightProvider`'s erased model parameter is a
//     file-local `ITextualHighlightModel` interface; the generic provider call
//     sites adapt the real model through `_TextualModelAdapter` so the textual
//     provider receives the interface it declares (cross-layer seam only).
//   - TS module-level registration side effects become the explicit, lazy
//     [registerWordHighlighterCommands]; observed values are exposed for replay.
//   - TS `setTimeout`/`clearTimeout` -> `Timer`; `(new Date()).getTime()` ->
//     `DateTime.now().millisecondsSinceEpoch`.
//   - `Promise.all(...).then(...)` -> `Future.wait(...).then(...)`; the
//     `first(...)` helper is the ported `async.dart` one.
// ---------------------------------------------------------------------------

import 'dart:async' show Timer;

import '../../../../base/common/arrays.dart' show coalesce, distinct;
import '../../../../base/common/async.dart'
    show CancelablePromise, Delayer, createCancelablePromise, first;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart'
    show onUnexpectedError, onUnexpectedExternalError;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../base/common/map.dart' show ResourceMap;
import '../../../../base/common/network.dart' show Schemas, matchesScheme;
import '../../../../base/common/resources.dart' show isEqual;
import '../../../../base/common/uri.dart' show URI;
import '../../../../nls.dart' show localize2;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationService;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType, RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_browser.dart' show isDiffEditor;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorContribution,
        registerModelAndPositionCommand;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/core/word_helper.dart' show IWordAtPosition;
import '../../../common/cursor_events.dart' show CursorChangeReason;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/editor_features.dart' show registerEditorFeature;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../common/language_selector.dart' show score;
import '../../../common/model.dart' show shouldSynchronizeModel;
import '../../../common/services/language_features.dart'
    show ILanguageFeaturesService;
import '../../../common/services/resolver_service.dart'
    show ITextModelServiceType;
import '../../wordHighlighter/browser/highlight_decorations.dart' show getHighlightDecorationOptions;
import '../../wordHighlighter/browser/textual_highlight_provider.dart'
    show
        IFindMatch,
        ITextualHighlightModel,
        TextualDocumentHighlightProvider,
        TextualMultiDocumentHighlightFeature;

/// 1:1: `export interface DocumentHighlight` (from languages.ts).
/// `kind` is optional upstream, so `null` reproduces `undefined`.
class DocumentHighlight {
  const DocumentHighlight(this.range, [this.kind]);

  final IRange range;
  final int? kind;
}

/// 1:1: `const ctxHasWordHighlights = new RawContextKey&lt;boolean&gt;(
/// 'hasWordHighlights', false)`.
final RawContextKey<bool> ctxHasWordHighlights =
    RawContextKey<bool>('hasWordHighlights', false);

// ---------------------------------------------------------------------------
// Erased / dynamic event payload helpers.
// ---------------------------------------------------------------------------

/// Reads `e.<name>` from a map-shaped or object-shaped event payload.
Object? _field(Object? e, String name) {
  if (e is Map) {
    return e[name];
  }
  try {
    return (e as dynamic).noSuchMethod(Invocation.getter(Symbol(name)));
  } on NoSuchMethodError {
    return null;
  }
}

/// `ITextModel.isDisposed()` in this port's TextModel is `isModelDisposed()`.
bool _modelIsDisposed(Object model) {
  final dynamic m = model;
  try {
    return m.isModelDisposed() as bool;
  } on NoSuchMethodError {
    return m.isDisposed() as bool;
  }
}

/// Adapts a real text model to the textual provider's erased model interface.
class _TextualModelAdapter implements ITextualHighlightModel {
  _TextualModelAdapter(this._model);

  final dynamic _model;

  @override
  URI get uri => _model.uri as URI;

  @override
  bool isDisposed() => _modelIsDisposed(_model);

  @override
  IWordAtPosition? getWordAtPosition(Position position) =>
      _model.getWordAtPosition(position) as IWordAtPosition?;

  @override
  List<IFindMatch> findMatches(
    String word,
    bool searchOnlyEditableRange,
    bool isRegex,
    bool matchCase,
    String wordSeparators,
    bool captureMatches,
  ) {
    final List<dynamic> matches = (_model.findMatches(
      word,
      searchOnlyEditableRange,
      isRegex,
      matchCase,
      wordSeparators,
      captureMatches,
    ) as List)
        .cast<dynamic>();
    return matches
        .map((dynamic m) => _FindMatchAdapter(m.range as IRange))
        .toList();
  }
}

class _FindMatchAdapter implements IFindMatch {
  _FindMatchAdapter(this.range);

  @override
  final IRange range;
}

/// Erased provider result -> [DocumentHighlight] carrier. The textual provider
/// port declares its own structurally identical highlight carrier, so results
/// are copied into this file's carrier (cross-layer seam only, same values).
List<DocumentHighlight>? _toHighlights(Object? value) {
  if (value == null) return null;
  if (value is List<DocumentHighlight>) return value;
  final List<Object?> list = value as List<Object?>;
  return list
      .map((Object? e) => DocumentHighlight(
            (e as dynamic).range as IRange,
            (e as dynamic).kind as int?,
          ))
      .toList();
}

ResourceMap<List<DocumentHighlight>> _toHighlightMap(Object? value) {
  final ResourceMap<List<DocumentHighlight>> out =
      ResourceMap<List<DocumentHighlight>>();
  if (value is ResourceMap) {
    for (final URI key in value.keys()) {
      out.set(key, _toHighlights(value.get(key)) ?? <DocumentHighlight>[]);
    }
  }
  return out;
}

Object? _callProvideDocumentHighlights(
  Object provider,
  Object model,
  Position position,
  CancellationToken token,
) {
  if (provider is TextualDocumentHighlightProvider) {
    return provider.provideDocumentHighlights(
        _TextualModelAdapter(model), position, token);
  }
  return (provider as dynamic)
      .provideDocumentHighlights(model, position, token);
}

Object? _callProvideMultiDocumentHighlights(
  Object provider,
  Object model,
  Position position,
  List<Object> otherModels,
  CancellationToken token,
) {
  if (provider is TextualDocumentHighlightProvider) {
    return provider.provideMultiDocumentHighlights(
      _TextualModelAdapter(model),
      position,
      otherModels.map<_TextualModelAdapter>(_TextualModelAdapter.new).toList(),
      token,
    );
  }
  return (provider as dynamic).provideMultiDocumentHighlights(
      model, position, otherModels, token);
}

/// 1:1: `export function getOccurrencesAtPosition(...)`.
Future<ResourceMap<List<DocumentHighlight>>?> getOccurrencesAtPosition(
  LanguageFeatureRegistry<Object?> registry,
  Object model,
  Position position,
  CancellationToken token,
  bool mergeProviders,
) {
  final List<Object> orderedByScore =
      registry.ordered(model as ILanguageFeatureModel).cast<Object>();

  if (mergeProviders) {
    final List<Object> providers = orderedByScore
        .where((Object provider) => provider is! TextualDocumentHighlightProvider)
        .toList();
    final List<Object> effectiveProviders =
        providers.length > 0 ? providers : orderedByScore;

    final List<Future<List<DocumentHighlight>?>> pending = effectiveProviders
        .map<Future<List<DocumentHighlight>?>>((Object provider) async {
      try {
        final Object? value = await Future<Object?>.value(
            _callProvideDocumentHighlights(provider, model, position, token));
        return _toHighlights(value);
      } catch (error) {
        onUnexpectedExternalError(error);
        return null;
      }
    }).toList();

    return Future.wait(pending).then((List<List<DocumentHighlight>?> results) {
      final List<List<DocumentHighlight>> result = coalesce(results);
      if (result.length > 0) {
        final ResourceMap<List<DocumentHighlight>> map =
            ResourceMap<List<DocumentHighlight>>();
        map.set((model as dynamic).uri as URI, mergeHighlights(result));
        return map;
      }
      return ResourceMap<List<DocumentHighlight>>();
    });
  }

  // in order of score ask the occurrences provider
  // until someone response with a good result
  // (good = non undefined and non null value)
  // (result of size == 0 is valid, no highlights is a valid/expected result --
  //  not a signal to fall back to other providers)
  final List<Future<Object?> Function()> factories =
      orderedByScore.map<Future<Object?> Function()>((Object provider) {
    return () {
      final Object? value = _callProvideDocumentHighlights(
          provider, model, position, token);
      return Future<Object?>.value(value).then<Object?>(
        (Object? result) => result,
        onError: (Object error) {
          onUnexpectedExternalError(error);
          return null;
        },
      );
    };
  }).toList();

  return first<Object?>(
    factories,
    (Object? result) => result != null,
  ).then((Object? result) {
    if (result != null) {
      final ResourceMap<List<DocumentHighlight>> map =
          ResourceMap<List<DocumentHighlight>>();
      map.set((model as dynamic).uri as URI,
          _toHighlights(result) ?? <DocumentHighlight>[]);
      return map;
    }
    return ResourceMap<List<DocumentHighlight>>();
  });
}

/// 1:1: `function mergeHighlights(results)`.
List<DocumentHighlight> mergeHighlights(List<List<DocumentHighlight>> results) {
  return distinct<DocumentHighlight>(
    results.expand((List<DocumentHighlight> r) => r).toList(),
    (DocumentHighlight highlight) {
      final IRange range = highlight.range;
      return '${range.startLineNumber}:${range.startColumn}:'
          '${range.endLineNumber}:${range.endColumn}';
    },
  );
}

/// 1:1: `export function getOccurrencesAcrossMultipleModels(...)`.
Future<ResourceMap<List<DocumentHighlight>>?> getOccurrencesAcrossMultipleModels(
  LanguageFeatureRegistry<Object?> registry,
  Object model,
  Position position,
  CancellationToken token,
  List<Object> otherModels,
) {
  final List<Object> orderedByScore =
      registry.ordered(model as ILanguageFeatureModel).cast<Object>();

  final List<Future<Object?> Function()> factories =
      orderedByScore.map<Future<Object?> Function()>((Object provider) {
    return () {
      final List<Object> filteredModels = otherModels
          .where((Object otherModel) => shouldSynchronizeModel(otherModel))
          .where((Object otherModel) {
        final dynamic m = otherModel;
        return score(
              (provider as dynamic).selector,
              m.uri as URI,
              m.getLanguageId() as String,
              true,
              null,
              null,
            ) >
            0;
      }).toList();
      final Object? value = _callProvideMultiDocumentHighlights(
          provider, model, position, filteredModels, token);
      return Future<Object?>.value(value).then<Object?>(
        (Object? result) => result,
        onError: (Object error) {
          onUnexpectedExternalError(error);
          return null;
        },
      );
    };
  }).toList();

  return first<Object?>(
    factories,
    (Object? result) => result != null,
  ).then((Object? result) {
    if (result == null) return null;
    return _toHighlightMap(result);
  });
}

/// 1:1: `interface IOccurenceAtPositionRequest`.
abstract class IOccurenceAtPositionRequest {
  Future<ResourceMap<List<DocumentHighlight>>> get result;
  bool isValid(
    Object model,
    Selection selection,
    Object decorations,
  );
  void cancel();
}

/// 1:1: `interface IWordHighlighterQuery`.
class WordHighlighterQuery {
  WordHighlighterQuery(this.modelInfo);

  WordHighlighterModelInfo? modelInfo;
}

class WordHighlighterModelInfo {
  WordHighlighterModelInfo(this.modelURI, this.selection);

  final URI modelURI;
  final Selection selection;
}

/// 1:1: `abstract class OccurenceAtPositionRequest`.
abstract class OccurenceAtPositionRequest implements IOccurenceAtPositionRequest {
  OccurenceAtPositionRequest(
    this._model,
    this._selection,
    this._wordSeparators,
  ) {
    _wordRange = _getCurrentWordRange(_model, _selection);
    _result = null;
  }

  final Object _model;
  final Selection _selection;
  final String _wordSeparators;
  Range? _wordRange;
  CancelablePromise<ResourceMap<List<DocumentHighlight>>>? _result;

  @override
  Future<ResourceMap<List<DocumentHighlight>>> get result {
    if (_result == null) {
      _result = createCancelablePromise<ResourceMap<List<DocumentHighlight>>>(
        (CancellationToken token) => _compute(
            _model, _selection, _wordSeparators, token),
      );
    }
    return _result!;
  }

  Future<ResourceMap<List<DocumentHighlight>>> _compute(
    Object model,
    Selection selection,
    String wordSeparators,
    CancellationToken token,
  );

  Range? _getCurrentWordRange(Object model, Selection selection) {
    final IWordAtPosition? word = (model as dynamic)
        .getWordAtPosition(selection.getPosition()) as IWordAtPosition?;
    if (word != null) {
      return Range(selection.startLineNumber, word.startColumn,
          selection.startLineNumber, word.endColumn);
    }
    return null;
  }

  @override
  bool isValid(
    Object model,
    Selection selection,
    Object decorations,
  ) {
    final int lineNumber = selection.startLineNumber;
    final int startColumn = selection.startColumn;
    final int endColumn = selection.endColumn;
    final Range? currentWordRange = _getCurrentWordRange(model, selection);

    bool requestIsValid =
        _wordRange != null && _wordRange!.equalsRange(currentWordRange);

    // Even if we are on a different word, if that word is in the decorations
    // ranges, the request is still valid (Same symbol)
    final dynamic decos = decorations;
    final int len = decos.length as int;
    for (int i = 0; !requestIsValid && i < len; i++) {
      final IRange? range = decos.getRange(i) as IRange?;
      if (range != null && range.startLineNumber == lineNumber) {
        if (range.startColumn <= startColumn && range.endColumn >= endColumn) {
          requestIsValid = true;
        }
      }
    }

    return requestIsValid;
  }

  @override
  void cancel() {
    result;
    _result?.cancel();
  }
}

/// 1:1: `class SemanticOccurenceAtPositionRequest`.
class SemanticOccurenceAtPositionRequest
    extends OccurenceAtPositionRequest {
  SemanticOccurenceAtPositionRequest(
    Object model,
    Selection selection,
    String wordSeparators,
    this._providers,
    this._mergeProviders,
  ) : super(model, selection, wordSeparators);

  final LanguageFeatureRegistry<Object?> _providers;
  final bool _mergeProviders;

  @override
  Future<ResourceMap<List<DocumentHighlight>>> _compute(
    Object model,
    Selection selection,
    String wordSeparators,
    CancellationToken token,
  ) {
    return getOccurrencesAtPosition(
      _providers,
      model,
      selection.getPosition(),
      token,
      _mergeProviders,
    ).then((ResourceMap<List<DocumentHighlight>>? value) {
      if (value == null) {
        return ResourceMap<List<DocumentHighlight>>();
      }
      return value;
    });
  }
}

/// 1:1: `class MultiModelOccurenceRequest`.
class MultiModelOccurenceRequest extends OccurenceAtPositionRequest {
  MultiModelOccurenceRequest(
    Object model,
    Selection selection,
    String wordSeparators,
    this._providers,
    this._otherModels,
  ) : super(model, selection, wordSeparators);

  final LanguageFeatureRegistry<Object?> _providers;
  final List<Object> _otherModels;

  @override
  Future<ResourceMap<List<DocumentHighlight>>> _compute(
    Object model,
    Selection selection,
    String wordSeparators,
    CancellationToken token,
  ) {
    return getOccurrencesAcrossMultipleModels(
      _providers,
      model,
      selection.getPosition(),
      token,
      _otherModels,
    ).then((ResourceMap<List<DocumentHighlight>>? value) {
      if (value == null) {
        return ResourceMap<List<DocumentHighlight>>();
      }
      return value;
    });
  }
}

/// 1:1: `function computeOccurencesAtPosition(...)`.
IOccurenceAtPositionRequest computeOccurencesAtPosition(
  LanguageFeatureRegistry<Object?> registry,
  Object model,
  Selection selection,
  String wordSeparators,
  bool mergeProviders,
) {
  return SemanticOccurenceAtPositionRequest(
      model, selection, wordSeparators, registry, mergeProviders);
}

/// 1:1: `function computeOccurencesMultiModel(...)`.
IOccurenceAtPositionRequest computeOccurencesMultiModel(
  LanguageFeatureRegistry<Object?> registry,
  Object model,
  Selection selection,
  String wordSeparators,
  List<Object> otherModels,
) {
  return MultiModelOccurenceRequest(
      model, selection, wordSeparators, registry, otherModels);
}

/// 1:1: `class WordHighlighter`.
class WordHighlighter {
  WordHighlighter(
    this._editor,
    this._providers,
    this._multiDocumentProviders,
    Object contextKeyService,
    this._textModelService,
    this._codeEditorService,
    this._configurationService,
    this._logService,
  ) {
    _toUnhook = DisposableStore();
    _runDelayer = _toUnhook.add(Delayer<void>(50));
    _hasWordHighlights = ctxHasWordHighlights
        .bindTo(contextKeyService as IContextKeyServiceType);
    _ignorePositionChangeEvent = false;
    occurrencesHighlightEnablement =
        (_editor as dynamic).getOption(EditorOption.occurrencesHighlight)
            as String;
    occurrencesHighlightFromAllProvidersEnablement = (_editor as dynamic)
        .getOption(EditorOption.occurrencesHighlightFromAllProviders) as bool;
    occurrencesHighlightDelay = (_configurationService as dynamic)
        .getValue$1('editor.occurrencesHighlightDelay') as int;
    _model = (_editor as dynamic).getModel() as Object;

    _toUnhook.add(((_editor as dynamic).onDidChangeCursorPosition(
        (Object e) {
      if (_ignorePositionChangeEvent) {
        // We are changing the position => ignore this event
        return;
      }

      if (occurrencesHighlightEnablement == 'off') {
        // Early exit if nothing needs to be done!
        return;
      }

      _runDelayer.trigger(() {
        _onPositionChanged(e);
      }).catchError(onUnexpectedError);
    }) as IDisposable));
    _toUnhook.add(((_editor as dynamic).onDidFocusEditorText((Object e) {
      if (occurrencesHighlightEnablement == 'off') {
        // Early exit if nothing needs to be done
        return;
      }

      if (_workerRequest == null) {
        _runDelayer.trigger(() {
          _run();
        }).catchError(onUnexpectedError);
      }
    }) as IDisposable));
    _toUnhook.add(((_editor as dynamic).onDidChangeModelContent((Object e) {
      if (!matchesScheme((_model as dynamic).uri as URI, 'output')) {
        _stopAll();
      }
    }) as IDisposable));
    _toUnhook.add(((_editor as dynamic).onDidChangeModel((Object e) {
      final Object? newModelUrl = _field(e, 'newModelUrl');
      final Object? oldModelUrl = _field(e, 'oldModelUrl');
      if (newModelUrl == null && oldModelUrl != null) {
        _stopSingular();
      } else if (WordHighlighter.query != null) {
        _run();
      }
    }) as IDisposable));
    _toUnhook.add(((_editor as dynamic).onDidChangeConfiguration((Object e) {
      final dynamic event = e;
      final String newEnablement = (_editor as dynamic)
          .getOption(EditorOption.occurrencesHighlight) as String;
      if (occurrencesHighlightEnablement != newEnablement) {
        occurrencesHighlightEnablement = newEnablement;
        switch (newEnablement) {
          case 'off':
            _stopAll();
            break;
          case 'singleFile':
            _stopAll(WordHighlighter.query?.modelInfo?.modelURI);
            break;
          case 'multiFile':
            if (WordHighlighter.query != null) {
              _run(true);
            }
            break;
          default:
            // console.warn('Unknown occurrencesHighlight setting value:', ...)
            break;
        }
      }
      if (event.hasChanged(
              EditorOption.occurrencesHighlightFromAllProviders) as bool) {
        occurrencesHighlightFromAllProvidersEnablement = (_editor as dynamic)
            .getOption(
                EditorOption.occurrencesHighlightFromAllProviders) as bool;
        _stopAll();
        if (occurrencesHighlightEnablement != 'off') {
          _run();
        }
      }
    }) as IDisposable));
    _toUnhook.add(((_configurationService as dynamic)
        .onDidChangeConfiguration((Object e) {
      final dynamic event = e;
      if (event.affectsConfiguration('editor.occurrencesHighlightDelay')
          as bool) {
        final int newDelay = (_configurationService as dynamic)
            .getValue$1('editor.occurrencesHighlightDelay') as int;
        if (occurrencesHighlightDelay != newDelay) {
          occurrencesHighlightDelay = newDelay;
        }
      }
    }) as IDisposable));
    _toUnhook.add(((_editor as dynamic).onDidBlurEditorWidget(() {
      // logic is as follows
      // - didBlur => active null => stopall
      // - didBlur => active nb   => if this.editor is notebook, do nothing
      // - didBlur => active nb   => if this.editor is NOT nb, stopAll
      final Object? activeEditor =
          (_codeEditorService as dynamic).getFocusedCodeEditor();
      if (activeEditor == null) {
        _stopAll();
      } else {
        final dynamic active = activeEditor;
        final Object? activeModel = active.getModel();
        final Object? thisModel = (_editor as dynamic).getModel();
        if (activeModel != null &&
            (activeModel as dynamic).uri.scheme ==
                Schemas.vscodeNotebookCell &&
            (thisModel == null ||
                (thisModel as dynamic).uri.scheme !=
                    Schemas.vscodeNotebookCell)) {
          _stopAll();
        }
      }
    }) as IDisposable));

    _decorations = (_editor as dynamic).createDecorationsCollection() as Object;
    _workerRequestTokenId = 0;
    _workerRequest = null;
    _workerRequestCompleted = false;
    _workerRequestValue = ResourceMap<List<DocumentHighlight>>();

    _lastCursorPositionChangeTime = 0;
    _renderDecorationsTimer = null;

    // if there is a query already, highlight off that query
    if (WordHighlighter.query != null) {
      _run();
    }
  }

  final Object _editor;
  final LanguageFeatureRegistry<Object?> _providers;
  final LanguageFeatureRegistry<Object?> _multiDocumentProviders;
  final ITextModelServiceType _textModelService;
  final Object _codeEditorService;
  final Object _configurationService;
  final Object _logService;

  late final DisposableStore _toUnhook;
  late final Delayer<void> _runDelayer;
  late final Object _decorations;

  Object _model = Object();
  late String occurrencesHighlightEnablement;
  late bool occurrencesHighlightFromAllProvidersEnablement;
  late int occurrencesHighlightDelay;

  int _workerRequestTokenId = 0;
  IOccurenceAtPositionRequest? _workerRequest;
  bool _workerRequestCompleted = false;
  ResourceMap<List<DocumentHighlight>> _workerRequestValue =
      ResourceMap<List<DocumentHighlight>>();

  int _lastCursorPositionChangeTime = 0;
  Timer? _renderDecorationsTimer;

  late final IContextKey<bool> _hasWordHighlights;
  bool _ignorePositionChangeEvent = false;

  /// 1:1: `private static storedDecorationIDs`.
  static ResourceMap<List<String>> storedDecorationIDs =
      ResourceMap<List<String>>();

  /// 1:1: `private static query`.
  static WordHighlighterQuery? query = null;

  bool hasDecorations() {
    return ((_decorations as dynamic).length as int) > 0;
  }

  void restore(int delay) {
    if (occurrencesHighlightEnablement == 'off') {
      return;
    }

    _runDelayer.cancel();
    _runDelayer.trigger(() {
      _run(false, delay);
    }).catchError(onUnexpectedError);
  }

  void trigger() {
    _runDelayer.cancel();
    _run(false, 0); // immediate rendering (delay = 0)
  }

  void stop() {
    if (occurrencesHighlightEnablement == 'off') {
      return;
    }

    _stopAll();
  }

  List<Range> _getSortedHighlights() {
    final List<Range> ranges = ((_decorations as dynamic).getRanges() as List)
        .cast<Range>()
        .toList();
    ranges.sort(Range.compareRangesUsingStarts);
    return ranges;
  }

  void moveNext() {
    final List<Range> highlights = _getSortedHighlights();
    final int index = highlights.indexWhere(
        (Range range) => range.containsPosition((_editor as dynamic).getPosition()));
    final int newIndex = ((index + 1) % highlights.length);
    final Range dest = highlights[newIndex];
    try {
      _ignorePositionChangeEvent = true;
      (_editor as dynamic).setPosition(dest.getStartPosition());
      (_editor as dynamic).revealRangeInCenterIfOutsideViewport(dest);
      final IWordAtPosition? word = _getWord();
      if (word != null) {
        final String lineContent =
            (_editor as dynamic).getModel().getLineContent(dest.startLineNumber)
                as String;
        _alert("$lineContent, ${newIndex + 1} of ${highlights.length} "
            "for '${word.word}'");
      }
    } finally {
      _ignorePositionChangeEvent = false;
    }
  }

  void moveBack() {
    final List<Range> highlights = _getSortedHighlights();
    final int index = highlights.indexWhere(
        (Range range) => range.containsPosition((_editor as dynamic).getPosition()));
    final int newIndex =
        ((index - 1 + highlights.length) % highlights.length);
    final Range dest = highlights[newIndex];
    try {
      _ignorePositionChangeEvent = true;
      (_editor as dynamic).setPosition(dest.getStartPosition());
      (_editor as dynamic).revealRangeInCenterIfOutsideViewport(dest);
      final IWordAtPosition? word = _getWord();
      if (word != null) {
        final String lineContent =
            (_editor as dynamic).getModel().getLineContent(dest.startLineNumber)
                as String;
        _alert("$lineContent, ${newIndex + 1} of ${highlights.length} "
            "for '${word.word}'");
      }
    } finally {
      _ignorePositionChangeEvent = false;
    }
  }

  void _removeSingleDecorations() {
    if ((_editor as dynamic).getModel() != _model) {
      final bool hasOtherHighlighter = ((_codeEditorService as dynamic)
              .listCodeEditors() as List)
          .any((dynamic editor) {
        final dynamic ed = editor;
        final Object? model = ed.getModel();
        return isEqual(model == null ? null : (model as dynamic).uri as URI,
                (_model as dynamic).uri as URI) &&
            WordHighlighterContribution.get(editor)?.wordHighlighter != null;
      });
      if (!hasOtherHighlighter) {
        WordHighlighter.storedDecorationIDs.delete((_model as dynamic).uri as URI);
      }
      return;
    }

    final URI editorUri = ((_editor as dynamic).getModel() as dynamic).uri as URI;
    final List<String>? currentDecorationIDs =
        WordHighlighter.storedDecorationIDs.get(editorUri);
    if (currentDecorationIDs == null) {
      return;
    }

    (_editor as dynamic).removeDecorations(currentDecorationIDs);
    WordHighlighter.storedDecorationIDs.delete(editorUri);

    if (((_decorations as dynamic).length as int) > 0) {
      (_decorations as dynamic).clear();
      _hasWordHighlights.set(false);
    }
  }

  void _removeAllDecorations([URI? preservedModel]) {
    final List<Object> currentEditors =
        ((_codeEditorService as dynamic).listCodeEditors() as List)
            .cast<Object>();
    final List<URI> deleteURI = <URI>[];
    // iterate over editors and store models in currentModels
    for (final Object editor in currentEditors) {
      final dynamic ed = editor;
      if (!(ed.hasModel() as bool) ||
          isEqual(
              (ed.getModel() as dynamic).uri as URI, preservedModel)) {
        continue;
      }

      final URI uri = (ed.getModel() as dynamic).uri as URI;
      final List<String>? currentDecorationIDs =
          WordHighlighter.storedDecorationIDs.get(uri);
      if (currentDecorationIDs == null) {
        continue;
      }

      ed.removeDecorations(currentDecorationIDs);
      deleteURI.add(uri);

      final WordHighlighterContribution? editorHighlighterContrib =
          WordHighlighterContribution.get(editor);
      if (editorHighlighterContrib?.wordHighlighter == null) {
        continue;
      }

      final WordHighlighter highlighter =
          editorHighlighterContrib!.wordHighlighter!;
      if (((highlighter._decorations as dynamic).length as int) > 0) {
        (highlighter._decorations as dynamic).clear();
        highlighter._workerRequest = null;
        highlighter._hasWordHighlights.set(false);
      }
    }

    for (final URI uri in deleteURI) {
      WordHighlighter.storedDecorationIDs.delete(uri);
    }
  }

  void _stopSingular() {
    // Remove any existing decorations + a possible query, and re-run to update
    // decorations
    _removeSingleDecorations();

    if ((_editor as dynamic).hasTextFocus() as bool) {
      final Object? model = (_editor as dynamic).getModel();
      final Object? queryUri = WordHighlighter.query?.modelInfo?.modelURI;
      if ((model == null ||
              (model as dynamic).uri.scheme != Schemas.vscodeNotebookCell) &&
          (queryUri == null ||
              (queryUri as URI).scheme != Schemas.vscodeNotebookCell)) {
        // clear query if focused non-nb editor
        WordHighlighter.query = null;
        _run();
      } else {
        // remove modelInfo to account for nb cell being disposed
        if (WordHighlighter.query?.modelInfo != null) {
          WordHighlighter.query!.modelInfo = null;
        }
      }
    }

    // Cancel any renderDecorationsTimer
    if (_renderDecorationsTimer != null) {
      _renderDecorationsTimer!.cancel();
      _renderDecorationsTimer = null;
    }

    // Cancel any worker request
    if (_workerRequest != null) {
      _workerRequest!.cancel();
      _workerRequest = null;
    }

    // Invalidate any worker request callback
    if (!_workerRequestCompleted) {
      _workerRequestTokenId++;
      _workerRequestCompleted = true;
    }
  }

  void _stopAll([URI? preservedModel]) {
    // Remove any existing decorations
    _removeAllDecorations(preservedModel);

    // Cancel any renderDecorationsTimer
    if (_renderDecorationsTimer != null) {
      _renderDecorationsTimer!.cancel();
      _renderDecorationsTimer = null;
    }

    // Cancel any worker request
    if (_workerRequest != null) {
      _workerRequest!.cancel();
      _workerRequest = null;
    }

    // Invalidate any worker request callback
    if (!_workerRequestCompleted) {
      _workerRequestTokenId++;
      _workerRequestCompleted = true;
    }
  }

  void _onPositionChanged(Object e) {
    // disabled
    if (occurrencesHighlightEnablement == 'off') {
      _stopAll();
      return;
    }

    // ignore typing & other
    // need to check if the model is a notebook cell, should not stop if nb
    final dynamic event = e;
    if (event.source != 'api' &&
        event.reason != CursorChangeReason.Explicit) {
      _stopAll();
      return;
    }

    _run();
  }

  IWordAtPosition? _getWord() {
    final Selection editorSelection =
        (_editor as dynamic).getSelection() as Selection;
    final int lineNumber = editorSelection.startLineNumber;
    final int startColumn = editorSelection.startColumn;

    if (_modelIsDisposed(_model)) {
      return null;
    }

    return (_model as dynamic).getWordAtPosition(
        Position(lineNumber, startColumn)) as IWordAtPosition?;
  }

  List<Object> getOtherModelsToHighlight(Object model) {
    // notebook case
    final bool isNotebookEditor =
        (model as dynamic).uri.scheme == Schemas.vscodeNotebookCell;
    if (isNotebookEditor) {
      final List<Object> currentModels = <Object>[];
      final List<Object> currentEditors =
          ((_codeEditorService as dynamic).listCodeEditors() as List)
              .cast<Object>();
      for (final Object editor in currentEditors) {
        final Object? tempModel = (editor as dynamic).getModel();
        if (tempModel != null &&
            tempModel != model &&
            (tempModel as dynamic).uri.scheme ==
                Schemas.vscodeNotebookCell) {
          currentModels.add(tempModel);
        }
      }
      return currentModels;
    }

    // inline case
    final List<Object> currentModels = <Object>[];
    final List<Object> currentEditors =
        ((_codeEditorService as dynamic).listCodeEditors() as List)
            .cast<Object>();
    for (final Object editor in currentEditors) {
      if (!isDiffEditor(editor)) {
        continue;
      }
      final Object? diffModel = (editor as dynamic).getModel();
      if (diffModel == null) {
        continue;
      }
      if (model == (diffModel as dynamic).modified) {
        currentModels.add((diffModel as dynamic).modified);
      }
    }
    if (currentModels.isNotEmpty) {
      // no matching editors have been found
      return currentModels;
    }

    // multi-doc OFF
    if (occurrencesHighlightEnablement == 'singleFile') {
      return <Object>[];
    }

    // multi-doc ON
    for (final Object editor in currentEditors) {
      final Object? tempModel = (editor as dynamic).getModel();

      final bool isValidModel = tempModel != null && tempModel != model;

      if (isValidModel) {
        currentModels.add(tempModel);
      }
    }
    return currentModels;
  }

  Future<void> _run([bool multiFileConfigChange = false, int? delay]) async {
    final bool hasTextFocus = (_editor as dynamic).hasTextFocus() as bool;
    if (!hasTextFocus) {
      // new nb cell scrolled in, didChangeModel fires
      if (WordHighlighter.query == null) {
        // no previous query, nothing to highlight off of
        _stopAll();
        return;
      }
    } else {
      // has text focus
      final Selection? editorSelection =
          (_editor as dynamic).getSelection() as Selection?;

      // ignore multiline selection
      if (editorSelection == null ||
          editorSelection.startLineNumber != editorSelection.endLineNumber) {
        WordHighlighter.query = null;
        _stopAll();
        return;
      }

      final int startColumn = editorSelection.startColumn;
      final int endColumn = editorSelection.endColumn;

      final IWordAtPosition? word = _getWord();

      // The selection must be inside a word or surround one word at most
      if (word == null ||
          word.startColumn > startColumn ||
          word.endColumn < endColumn) {
        // no previous query, nothing to highlight
        WordHighlighter.query = null;
        _stopAll();
        return;
      }

      WordHighlighter.query = WordHighlighterQuery(
        WordHighlighterModelInfo(
          (_model as dynamic).uri as URI,
          editorSelection,
        ),
      );
    }

    _lastCursorPositionChangeTime = DateTime.now().millisecondsSinceEpoch;

    final Object? editorModel = (_editor as dynamic).getModel();
    if (isEqual(
        editorModel == null ? null : (editorModel as dynamic).uri as URI,
        WordHighlighter.query?.modelInfo?.modelURI)) {
      // only trigger new worker requests from the primary model that initiated
      // the query, case d)

      // check if the new queried word is contained in the range of a stored
      // decoration for this model
      if (!multiFileConfigChange) {
        final List<Range> currentModelDecorationRanges =
            ((_decorations as dynamic).getRanges() as List).cast<Range>();
        for (final Range storedRange in currentModelDecorationRanges) {
          if (storedRange
              .containsPosition((_editor as dynamic).getPosition() as Position)) {
            return;
          }
        }
      }

      // stop all previous actions if new word is highlighted
      // if we trigger the run off a setting change -> multifile highlighting,
      // we do not want to remove decorations from this model
      _stopAll(multiFileConfigChange ? (_model as dynamic).uri as URI : null);

      final int myRequestId = ++_workerRequestTokenId;
      _workerRequestCompleted = false;

      final List<Object> otherModelsToHighlight =
          getOtherModelsToHighlight(editorModel!);

      // when reaching here, there are two possible states.
      // 		1) we have text focus, and a valid query was updated.
      // 		2) we do not have text focus, and a valid query is cached.
      // the query will ALWAYS have the correct data for the current highlight
      // request, so it can always be passed to the workerRequest safely
      if (WordHighlighter.query == null ||
          WordHighlighter.query!.modelInfo == null) {
        return;
      }

      final WordHighlighterModelInfo queryModelInfo =
          WordHighlighter.query!.modelInfo!;
      final reference = await _textModelService
          .createModelReference(queryModelInfo.modelURI);
      try {
        _workerRequest = computeWithModel(
          (reference.object as dynamic).textEditorModel as Object,
          queryModelInfo.selection,
          otherModelsToHighlight,
        );
        _workerRequest?.result.then<void>((data) {
          if (myRequestId == _workerRequestTokenId) {
            _workerRequestCompleted = true;
            _workerRequestValue = data;
            _beginRenderDecorations(delay ?? occurrencesHighlightDelay);
          }
        }, onError: onUnexpectedError);
      } catch (e) {
        (_logService as dynamic)
            .error('Unexpected error during occurrence request. Log: ', e);
      } finally {
        reference.dispose();
      }
    } else if ((_model as dynamic).uri.scheme ==
        Schemas.vscodeNotebookCell) {
      // new wordHighlighter coming from a different model, NOT the query model,
      // need to create a textModel ref
      final int myRequestId = ++_workerRequestTokenId;
      _workerRequestCompleted = false;

      if (WordHighlighter.query == null ||
          WordHighlighter.query!.modelInfo == null) {
        return;
      }

      final WordHighlighterModelInfo queryModelInfo =
          WordHighlighter.query!.modelInfo!;
      final reference = await _textModelService
          .createModelReference(queryModelInfo.modelURI);
      try {
        _workerRequest = computeWithModel(
          (reference.object as dynamic).textEditorModel as Object,
          queryModelInfo.selection,
          <Object>[_model],
        );
        _workerRequest?.result.then<void>((data) {
          if (myRequestId == _workerRequestTokenId) {
            _workerRequestCompleted = true;
            _workerRequestValue = data;
            _beginRenderDecorations(delay ?? occurrencesHighlightDelay);
          }
        }, onError: onUnexpectedError);
      } catch (e) {
        (_logService as dynamic)
            .error('Unexpected error during occurrence request. Log: ', e);
      } finally {
        reference.dispose();
      }
    }
  }

  IOccurenceAtPositionRequest? computeWithModel(
    Object model,
    Selection selection,
    List<Object> otherModels,
  ) {
    if (otherModels.isEmpty) {
      return computeOccurencesAtPosition(
        _providers,
        model,
        selection,
        (_editor as dynamic).getOption(EditorOption.wordSeparators) as String,
        occurrencesHighlightFromAllProvidersEnablement,
      );
    } else {
      return computeOccurencesMultiModel(
        _multiDocumentProviders,
        model,
        selection,
        (_editor as dynamic).getOption(EditorOption.wordSeparators) as String,
        otherModels,
      );
    }
  }

  void _beginRenderDecorations(int delay) {
    final int currentTime = DateTime.now().millisecondsSinceEpoch;
    final int minimumRenderTime = _lastCursorPositionChangeTime + delay;

    if (currentTime >= minimumRenderTime) {
      // Synchronous
      _renderDecorationsTimer = null;
      renderDecorations();
    } else {
      // Asynchronous
      _renderDecorationsTimer = Timer(
        Duration(milliseconds: minimumRenderTime - currentTime),
        () {
          renderDecorations();
        },
      );
    }
  }

  void renderDecorations() {
    _renderDecorationsTimer = null;
    // create new loop, iterate over current editors using
    // this.codeEditorService.listCodeEditors(), if the URI of that codeEditor
    // is in the map, then add the decorations to the decorations array
    // then set the decorations for the editor
    final List<Object> currentEditors =
        ((_codeEditorService as dynamic).listCodeEditors() as List)
            .cast<Object>();
    for (final Object editor in currentEditors) {
      final WordHighlighterContribution? editorHighlighterContrib =
          WordHighlighterContribution.get(editor);
      if (editorHighlighterContrib == null) {
        continue;
      }

      final List<Object> newDecorations = <Object>[];
      final Object? model = (editor as dynamic).getModel();
      final URI? uri = model == null ? null : (model as dynamic).uri as URI;
      if (uri != null && _workerRequestValue.has(uri)) {
        final List<String>? oldDecorationIDs =
            WordHighlighter.storedDecorationIDs.get(uri);
        final List<DocumentHighlight>? newDocumentHighlights =
            _workerRequestValue.get(uri);
        if (newDocumentHighlights != null) {
          for (final DocumentHighlight highlight in newDocumentHighlights) {
            newDecorations.add(<String, Object?>{
              'range': highlight.range,
              'options': getHighlightDecorationOptions(highlight.kind),
            });
          }
        }

        List<String> newDecorationIDs = <String>[];
        (editor as dynamic).changeDecorations((Object changeAccessor) {
          newDecorationIDs = ((changeAccessor as dynamic).deltaDecorations(
              oldDecorationIDs ?? <String>[],
              newDecorations) as List)
              .cast<String>();
        });
        WordHighlighter.storedDecorationIDs =
            WordHighlighter.storedDecorationIDs.set(uri, newDecorationIDs);

        if (newDecorations.length > 0) {
          (editorHighlighterContrib.wordHighlighter!._decorations as dynamic)
              .set(newDecorations);
          editorHighlighterContrib.wordHighlighter!._hasWordHighlights
              .set(true);
        }
      }
    }

    // clear the worker request when decorations are completed
    _workerRequest = null;
  }

  void dispose() {
    _stopSingular();
    _toUnhook.dispose();
  }

  /// TS `alert(...)` from `base/browser/ui/aria/aria.ts`; no DOM in this port.
  void _alert(String message) {}
}

/// 1:1: `export class WordHighlighterContribution extends Disposable
/// implements IEditorContribution`.
class WordHighlighterContribution extends Disposable {
  WordHighlighterContribution(
    this._editor,
    Object contextKeyService,
    Object languageFeaturesService,
    Object codeEditorService,
    Object textModelService,
    Object configurationService,
    Object logService,
  )  : _contextKeyService = contextKeyService,
        _languageFeaturesService = languageFeaturesService,
        _codeEditorService = codeEditorService,
        _textModelService = textModelService as ITextModelServiceType,
        _configurationService = configurationService,
        _logService = logService,
        super() {
    _wordHighlighter = null;
    void createWordHighlighterIfPossible() {
      final dynamic editor = _editor;
      final Object? model = editor.hasModel() as bool ? editor.getModel() : null;
      if (model != null &&
          !((model as dynamic).isTooLargeForTokenization() as bool) &&
          (model as dynamic).uri.scheme != Schemas.accessibleView) {
        _wordHighlighter = WordHighlighter(
          _editor,
          (_languageFeaturesService as dynamic).documentHighlightProvider
              as LanguageFeatureRegistry<Object?>,
          (_languageFeaturesService as dynamic)
                  .multiDocumentHighlightProvider
              as LanguageFeatureRegistry<Object?>,
          _contextKeyService,
          _textModelService,
          _codeEditorService,
          _configurationService,
          _logService,
        );
      }
    }

    register(((_editor as dynamic).onDidChangeModel((Object e) {
      if (_wordHighlighter != null) {
        final Object? newModelUrl = _field(e, 'newModelUrl');
        final Object? oldModelUrl = _field(e, 'oldModelUrl');
        if (newModelUrl == null &&
            (oldModelUrl == null ||
                (oldModelUrl as URI).scheme !=
                    Schemas.vscodeNotebookCell)) {
          // happens when switching tabs to a notebook that has focus in the
          // cell list, no new model URI
          wordHighlighter?.stop();
        }

        _wordHighlighter!.dispose();
        _wordHighlighter = null;
      }
      createWordHighlighterIfPossible();
    }) as IDisposable));
    createWordHighlighterIfPossible();
  }

  static const String ID = 'editor.contrib.wordHighlighter';

  static WordHighlighterContribution? get(Object editor) =>
      (editor as dynamic).getContribution(ID)
          as WordHighlighterContribution?;

  final Object _editor;
  final Object _contextKeyService;
  final Object _languageFeaturesService;
  final Object _codeEditorService;
  final ITextModelServiceType _textModelService;
  final Object _configurationService;
  final Object _logService;
  WordHighlighter? _wordHighlighter;

  WordHighlighter? get wordHighlighter => _wordHighlighter;

  bool saveViewState() {
    if (_wordHighlighter != null && _wordHighlighter!.hasDecorations()) {
      return true;
    }
    return false;
  }

  void moveNext() {
    _wordHighlighter?.moveNext();
  }

  void moveBack() {
    _wordHighlighter?.moveBack();
  }

  void restoreViewState(bool? state) {
    if (_wordHighlighter != null && state == true) {
      _wordHighlighter!.restore(250); // 250 ms delay to restoring view state
    }
  }

  void stopHighlighting() {
    _wordHighlighter?.stop();
  }

  @override
  void dispose() {
    if (_wordHighlighter != null) {
      _wordHighlighter!.dispose();
      _wordHighlighter = null;
    }
    super.dispose();
  }
}

/// 1:1: `class WordHighlightNavigationAction extends EditorAction`.
class WordHighlightNavigationAction extends EditorAction {
  WordHighlightNavigationAction(bool next, IActionOptions opts)
      : _isNext = next,
        super(opts);

  final bool _isNext;

  @override
  Object? run(ServicesAccessor accessor, Object editor, Object? args) {
    final WordHighlighterContribution? controller =
        WordHighlighterContribution.get(editor);
    if (controller == null) {
      return null;
    }

    if (_isNext) {
      controller.moveNext();
    } else {
      controller.moveBack();
    }
    return null;
  }
}

/// 1:1: `class NextWordHighlightAction extends WordHighlightNavigationAction`.
class NextWordHighlightAction extends WordHighlightNavigationAction {
  NextWordHighlightAction()
      : super(
          true,
          IActionOptions(
            id: 'editor.action.wordHighlight.next',
            label: localize2(
                'wordHighlight.next.label', 'Go to Next Symbol Highlight'),
            precondition: ctxHasWordHighlights,
            kbOpts: ICommandKeybindingsOptions(
              kbExpr: EditorContextKeys.editorTextFocus,
              primary: KeyCode.F7,
              weight: KeybindingWeight.EditorContrib,
            ),
          ),
        );
}

/// 1:1: `class PrevWordHighlightAction extends WordHighlightNavigationAction`.
class PrevWordHighlightAction extends WordHighlightNavigationAction {
  PrevWordHighlightAction()
      : super(
          false,
          IActionOptions(
            id: 'editor.action.wordHighlight.prev',
            label: localize2('wordHighlight.previous.label',
                'Go to Previous Symbol Highlight'),
            precondition: ctxHasWordHighlights,
            kbOpts: ICommandKeybindingsOptions(
              kbExpr: EditorContextKeys.editorTextFocus,
              primary: KeyMod.Shift | KeyCode.F7,
              weight: KeybindingWeight.EditorContrib,
            ),
          ),
        );
}

/// 1:1: `class TriggerWordHighlightAction extends EditorAction`.
class TriggerWordHighlightAction extends EditorAction {
  TriggerWordHighlightAction()
      : super(IActionOptions(
          id: 'editor.action.wordHighlight.trigger',
          label: localize2(
              'wordHighlight.trigger.label', 'Trigger Symbol Highlight'),
          precondition: null,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: 0,
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  Object? run(ServicesAccessor accessor, Object editor, Object? args) {
    final WordHighlighterContribution? controller =
        WordHighlighterContribution.get(editor);
    if (controller == null) {
      return null;
    }

    controller.restoreViewState(true);
    return null;
  }
}

// ---------------------------------------------------------------------------
// Registration (TS module-level side effects, now explicit and lazy).
// ---------------------------------------------------------------------------

/// Observed registrations of [registerWordHighlighterCommands].
final List<List<Object?>> wordHighlighterRegisteredContributions =
    <List<Object?>>[];
final List<EditorAction> wordHighlighterRegisteredActions = <EditorAction>[];
final List<Object?> wordHighlighterRegisteredFeatures = <Object?>[];
final List<String> wordHighlighterRegisteredCommands = <String>[];

bool _wordHighlighterRegistered = false;

/// 1:1: module-load `registerEditorContribution` / `registerEditorAction` x3 /
/// `registerEditorFeature` / `registerModelAndPositionCommand`.
void registerWordHighlighterCommands() {
  if (_wordHighlighterRegistered) return;
  _wordHighlighterRegistered = true;

  registerEditorContribution(WordHighlighterContribution.ID,
      WordHighlighterContribution, EditorContributionInstantiation.Eager);
  wordHighlighterRegisteredContributions.add(<Object?>[
    WordHighlighterContribution.ID,
    'WordHighlighterContribution',
    EditorContributionInstantiation.Eager,
  ]);

  final EditorAction next = registerEditorAction(() => NextWordHighlightAction());
  wordHighlighterRegisteredActions.add(next);
  final EditorAction prev = registerEditorAction(() => PrevWordHighlightAction());
  wordHighlighterRegisteredActions.add(prev);
  final EditorAction triggerAction =
      registerEditorAction(() => TriggerWordHighlightAction());
  wordHighlighterRegisteredActions.add(triggerAction);

  registerEditorFeature(TextualMultiDocumentHighlightFeature.new);
  wordHighlighterRegisteredFeatures.add(TextualMultiDocumentHighlightFeature.new);

  registerModelAndPositionCommand('_executeDocumentHighlights',
      (ServicesAccessor accessor, Object model, Position position,
          [List<Object?> args = const <Object?>[]]) async {
    final Object languageFeaturesService =
        accessor.get(ILanguageFeaturesService) as Object;
    final Object configurationService =
        accessor.get(IConfigurationService) as Object;
    final bool mergeProviders = (configurationService as dynamic).getValue$3(
      'editor.occurrencesHighlightFromAllProviders',
      <String, Object?>{
        'resource': (model as dynamic).uri,
        'overrideIdentifier': (model as dynamic).getLanguageId(),
      },
    ) as bool;
    final ResourceMap<List<DocumentHighlight>>? map =
        await getOccurrencesAtPosition(
      (languageFeaturesService as dynamic).documentHighlightProvider
          as LanguageFeatureRegistry<Object?>,
      model,
      position,
      CancellationToken.none,
      mergeProviders,
    );
    return map?.get((model as dynamic).uri as URI);
  });
  wordHighlighterRegisteredCommands.add('_executeDocumentHighlights');
}
