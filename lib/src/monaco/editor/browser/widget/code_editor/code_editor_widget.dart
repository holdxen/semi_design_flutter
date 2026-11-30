// 1:1 port of
// vscode/src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts
// @bfbf12b35b9978b92b2d341e81ade49f2b18c68c
//
// Adaptations:
//   - TS interfaces erased in this port (`ICodeEditor`, `IViewModel`,
//     `ITextModel`, `IView`, the editor/notification/theme services, ...)
//     are represented by file-local narrow carriers; their members are read
//     through `dynamic` so that a fake can preserve the exact call shape.
//   - Browser/DI boundaries (`getWindow`, `scheduleAtNextAnimationFrame`,
//     configuration/view-model/view construction, service creation, drag &
//     drop observation, theme participant registration) are injectable replay
//     seams. Defaults use the real ports where one exists.
//   - `Disposable`, `Emitter`, `EventDeliveryQueue`, `Position`, `Range`,
//     `Selection`, `CodeEditorContributions` and the enum-like constants are
//     the complete same-version bodies from their existing ports.

import '../../../../base/browser/dom.dart'
    show getWindow, scheduleAtNextAnimationFrame;
import '../../../../base/browser/window.dart' show CodeWindow;
import '../../../../base/common/color.dart' show Color;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/event.dart'
    show
        Emitter,
        EmitterOptions,
        Event,
        EventDeliveryQueue,
        createEventDeliveryQueue;
import '../../../../base/common/hash.dart' show hash;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/network.dart' show Schemas;
import '../../../../nls.dart' show localize;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpression, IContextKey, IContextKeyService, IContextKeyServiceType;
import '../../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import '../../../../platform/instantiation/common/service_collection.dart'
    show ServiceCollection;
import '../../../../platform/theme/common/theme_service.dart'
    show registerThemingParticipant;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show ISelection, Selection;
import '../../../common/editor_common.dart' show EditorType, Handler, ScrollType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/model.dart' show EndOfLinePreference;
import '../../../common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import '../../../common/view_events.dart' show VerticalRevealType;
import '../../config/editor_configuration.dart'
    show
        EditorConfiguration,
        EditorOptionsByName,
        IEditorConstructionOptions;
import 'code_editor_contributions.dart'
    show
        CodeEditorContributions,
        ICodeEditorForCodeEditorContributions,
        IEditorContributionDescriptionForCodeEditor;

/// Narrow carrier for the erased `ICodeEditorWidgetOptions` interface.
abstract class ICodeEditorWidgetOptionsForCodeEditorWidget {
  bool? get isSimpleWidget;
  List<IEditorContributionDescriptionForCodeEditor>? get contributions;
  Object? get telemetryData;
  Object? get contextMenuId;
  Map<String, Object?>? get contextKeyValues;
}

/// 1:1: `ICodeEditorWidgetOptions`.
typedef ICodeEditorWidgetOptions = ICodeEditorWidgetOptionsForCodeEditorWidget;

/// Narrow carrier for the erased `ICodeEditor` interface.
abstract class ICodeEditorForCodeEditorWidget {}

/// Narrow carrier for the erased `IViewModel` interface.
abstract class IViewModelForCodeEditorWidget {}

/// Narrow carrier for the erased `ITextModel` interface.
abstract class ITextModelForCodeEditorWidget {}

/// Narrow carrier for the erased `IView` interface.
abstract class IViewForCodeEditorWidget {}

/// Narrow carrier for the erased `ICodeEditorService` interface.
abstract class ICodeEditorServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `ICommandService` interface.
abstract class ICommandServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `IContextKeyService` interface.
abstract class IContextKeyServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `EditorConfiguration` of the common layer.
abstract class IEditorConfigurationForCodeEditorWidget {}

/// Narrow carrier for the erased `IAccessibilityService` interface.
abstract class IAccessibilityServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `ILanguageConfigurationService` interface.
abstract class ILanguageConfigurationServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `ILanguageFeaturesService` interface.
abstract class ILanguageFeaturesServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `IUserInteractionService` interface.
abstract class IUserInteractionServiceForCodeEditorWidget {}

/// Narrow carrier for the erased `IThemeService` interface.
abstract class IThemeServiceForCodeEditorWidget {}

/// Narrow carrier for erased decoration option records.
abstract class IDecorationOptionsForCodeEditorWidget {}

// --- replay seams -----------------------------------------------------------

int _editorId = 0;
int Function()? _editorIdForReplay;
Object Function(Object? element)? _getWindowForReplay;
IDisposable Function(Object window, void Function(Object) callback,
    [int? priority])? _scheduleAtNextFrameForReplay;
Object Function(bool isSimpleWidget, Object contextMenuId,
    Map<String, Object?> options, Object accessibilityService)?
    _configurationFactoryForReplay;
Object Function(Object service, Object element)? _createScopedForReplay;
Object Function(Object service, Object scoped)? _createChildForReplay;
Object Function(Object service, Function fn)? _invokeFunctionForReplay;
void Function(Object service, Object id, [Object? payload])?
    _executeCommandForReplay;
Object Function(Object domElement, Map<String, Object?> handlers)?
    _dragAndDropObserverForReplay;
Object Function(
  int id,
  Object configuration,
  Object model,
  Object domLineBreaksComputerFactory,
  Object monospaceLineBreaksComputerFactory,
  Object scheduleAtNextAnimationFrame,
  Object languageConfigurationService,
  Object themeService,
  Object attachedView,
  Map<String, Object?> options,
)?
    _viewModelFactoryForReplay;
List<Object?> Function(
  Object domElement,
  String id,
  Object commandDelegate,
  Object configuration,
  Object colorTheme,
  Object viewModel,
  Object viewUserInputEvents,
  Object? overflowWidgetsDomNode,
  Object instantiationService,
  Object userInteractionService,
)?
    _viewFactoryForReplay;
void Function(Object service,
    int severity, Object message, List<Object?> actions)? _promptForReplay;
void Function(String message)? _warnForReplay;
void Function(Object error)? _unexpectedErrorForReplay;
void Function(void Function(Object theme, Object collector) participant)?
    _themingParticipantForReplay;
Object Function()? _extensionsRegistryForReplay;
void Function(
  CodeEditorContributions contributions,
  CodeEditorWidget editor,
  List<IEditorContributionDescriptionForCodeEditor> contributionsList,
  Object instantiationService,
)? _contributionsInitializerForReplay;
Object Function(Object action, Function run)? _internalActionForReplay;
void Function()? _contributionsBeforeInteractionForReplay;
Object? Function()? _contributionsSaveForReplay;
void Function(Object)? _contributionsRestoreForReplay;
IDisposable Function()? _contributionsAfterModelAttachedForReplay;
Object? Function(String)? _contributionsGetForReplay;
Object? _cursorColumnsForReplay;
Object Function(Object)? _createDynamicDecorationOptionsForReplay;
int Function(Object value)? _hashForReplay;
void Function(Object, Object)? _applyFontInfoForReplay;
String Function(String, List<Object?>)? _notificationTextFormatForReplay;
String Function(String, String)? _notificationTextLinkForReplay;
Object Function(Object)? _domLineBreaksForReplay;
Object Function(Object)? _monospaceLineBreaksForReplay;
Object Function(Object)? _viewUserInputEventsForReplay;
Object Function(CodeEditorWidget)? _commandDelegateForReplay;
Object? Function(Object position, Object wordSeparators,
    Object? wordSegmenterLocales)? _wordAtPositionForReplay;

void configureCodeEditorWidgetEditorIdForReplay(int Function()? factory) {
  _editorIdForReplay = factory;
}

void configureCodeEditorWidgetGetWindowForReplay(
  Object Function(Object? element)? factory,
) {
  _getWindowForReplay = factory;
}

void configureCodeEditorWidgetScheduleAtNextFrameForReplay(
  IDisposable Function(Object window, void Function(Object) callback,
      [int? priority])? factory,
) {
  _scheduleAtNextFrameForReplay = factory;
}

void configureCodeEditorWidgetConfigurationForReplay(
  Object Function(bool isSimpleWidget, Object contextMenuId,
      Map<String, Object?> options, Object accessibilityService)? factory,
) {
  _configurationFactoryForReplay = factory;
}

void configureCodeEditorWidgetCreateScopedForReplay(
  Object Function(Object service, Object element)? factory,
) {
  _createScopedForReplay = factory;
}

void configureCodeEditorWidgetCreateChildForReplay(
  Object Function(Object service, Object scoped)? factory,
) {
  _createChildForReplay = factory;
}

void configureCodeEditorWidgetInvokeFunctionForReplay(
  Object Function(Object service, Function fn)? factory,
) {
  _invokeFunctionForReplay = factory;
}

void configureCodeEditorWidgetExecuteCommandForReplay(
  void Function(Object service, Object id, [Object? payload])? factory,
) {
  _executeCommandForReplay = factory;
}

void configureCodeEditorWidgetDragAndDropObserverForReplay(
  Object Function(Object domElement, Map<String, Object?> handlers)? factory,
) {
  _dragAndDropObserverForReplay = factory;
}

void configureCodeEditorWidgetViewModelForReplay(
  Object Function(
    int id,
    Object configuration,
    Object model,
    Object domLineBreaksComputerFactory,
    Object monospaceLineBreaksComputerFactory,
    Object scheduleAtNextAnimationFrame,
    Object languageConfigurationService,
    Object themeService,
    Object attachedView,
    Map<String, Object?> options,
  )?
      factory,
) {
  _viewModelFactoryForReplay = factory;
}

void configureCodeEditorWidgetViewForReplay(
  List<Object?> Function(
    Object domElement,
    String id,
    Object commandDelegate,
    Object configuration,
    Object colorTheme,
    Object viewModel,
    Object viewUserInputEvents,
    Object? overflowWidgetsDomNode,
    Object instantiationService,
    Object userInteractionService,
  )?
      factory,
) {
  _viewFactoryForReplay = factory;
}

void configureCodeEditorWidgetPromptForReplay(
  void Function(Object service, int severity, Object message,
      List<Object?> actions)? handler,
) {
  _promptForReplay = handler;
}

void configureCodeEditorWidgetWarnForReplay(void Function(String message)? handler) {
  _warnForReplay = handler;
}

void configureCodeEditorWidgetUnexpectedErrorForReplay(
  void Function(Object error)? handler,
) {
  _unexpectedErrorForReplay = handler;
}

void configureCodeEditorWidgetThemingParticipantForReplay(
  void Function(void Function(Object theme, Object collector) participant)?
      handler,
) {
  _themingParticipantForReplay = handler;
}

void configureCodeEditorWidgetWordAtPositionForReplay(
  Object? Function(Object position, Object wordSeparators,
      Object? wordSegmenterLocales)? handler,
) {
  _wordAtPositionForReplay = handler;
}

void configureCodeEditorWidgetExtensionsRegistryForReplay(
  Object Function()? factory,
) {
  _extensionsRegistryForReplay = factory;
}

void configureCodeEditorWidgetContributionsInitializerForReplay(
  void Function(
    CodeEditorContributions contributions,
    CodeEditorWidget editor,
    List<IEditorContributionDescriptionForCodeEditor> contributionsList,
    Object instantiationService,
  )? handler,
) {
  _contributionsInitializerForReplay = handler;
}

void configureCodeEditorWidgetInternalActionForReplay(
  Object Function(Object action, Function run)? factory,
) {
  _internalActionForReplay = factory;
}

void configureCodeEditorWidgetContributionsBeforeInteractionForReplay(
  void Function()? handler,
) {
  _contributionsBeforeInteractionForReplay = handler;
}

void configureCodeEditorWidgetContributionsSaveForReplay(
  Object? Function()? handler,
) {
  _contributionsSaveForReplay = handler;
}

void configureCodeEditorWidgetContributionsRestoreForReplay(
  void Function(Object)? handler,
) {
  _contributionsRestoreForReplay = handler;
}

void configureCodeEditorWidgetContributionsAfterModelAttachedForReplay(
  IDisposable Function()? handler,
) {
  _contributionsAfterModelAttachedForReplay = handler;
}

void configureCodeEditorWidgetContributionsGetForReplay(
  Object? Function(String)? handler,
) {
  _contributionsGetForReplay = handler;
}

void configureCodeEditorWidgetCursorColumnsForReplay(Object? factory) {
  _cursorColumnsForReplay = factory;
}

void configureCodeEditorWidgetApplyFontInfoForReplay(
  void Function(Object target, Object fontInfo)? handler,
) {
  _applyFontInfoForReplay = handler;
}

void configureCodeEditorWidgetNotificationTextForReplay({
  String Function(String template, List<Object?> args)? format,
  String Function(String label, String href)? link,
}) {
  _notificationTextFormatForReplay = format;
  _notificationTextLinkForReplay = link;
}

void configureCodeEditorWidgetLineBreaksForReplay({
  Object Function(Object window)? dom,
  Object Function(Object options)? monospace,
}) {
  _domLineBreaksForReplay = dom;
  _monospaceLineBreaksForReplay = monospace;
}

void configureCodeEditorWidgetViewInputForReplay({
  Object Function(Object coordinatesConverter)? viewUserInputEvents,
  Object Function(CodeEditorWidget editor)? commandDelegate,
}) {
  _viewUserInputEventsForReplay = viewUserInputEvents;
  _commandDelegateForReplay = commandDelegate;
}

void configureCodeEditorWidgetDynamicDecorationOptionsForReplay(
  Object Function(Object options)? factory,
) {
  _createDynamicDecorationOptionsForReplay = factory;
}

void configureCodeEditorWidgetHashForReplay(int Function(Object value)? factory) {
  _hashForReplay = factory;
}

int _nextEditorId() =>
    _editorIdForReplay?.call() ?? (++_editorId);

Object _getWindow(Object? element) =>
    _getWindowForReplay?.call(element) ?? getWindow(element);

IDisposable _scheduleAtNextAnimationFrame(
  Object window,
  void Function(Object) callback, [
  int priority = 0,
]) {
  final IDisposable Function(Object, void Function(Object), [int?])? factory =
      _scheduleAtNextFrameForReplay;
  if (factory != null) {
    return factory(window, callback, priority);
  }
  return scheduleAtNextAnimationFrame(
      window as CodeWindow, () => callback(window), priority);
}

Object _createConfigurationImpl(
  bool isSimpleWidget,
  Object contextMenuId,
  Map<String, Object?> options,
  Object accessibilityService,
  Object domElement,
) {
  final Object Function(bool, Object, Map<String, Object?>, Object)? factory =
      _configurationFactoryForReplay;
  if (factory != null) {
    return factory(isSimpleWidget, contextMenuId, options, accessibilityService);
  }
  final IEditorConstructionOptions carrier = IEditorConstructionOptions();
  options.forEach((String key, Object? value) => carrier.write(key, value));
  return EditorConfiguration(
    isSimpleWidget,
    contextMenuId as MenuId,
    carrier,
    domElement as dynamic,
    accessibilityService as dynamic,
  );
}

Object _createScoped(Object service, Object element) =>
    _createScopedForReplay?.call(service, element) ??
    (service as dynamic).createScoped(element);

Object _createChild(Object service, Object scoped) {
  final Object Function(Object, Object)? factory = _createChildForReplay;
  if (factory != null) {
    return factory(service, scoped);
  }
  return (service as dynamic)
      .createChild(ServiceCollection(<List<Object?>>[
    <Object?>[
      IContextKeyService,
      scoped,
    ],
  ])) as Object;
}

Object _invokeFunction(Object service, Function fn) =>
    _invokeFunctionForReplay?.call(service, fn) ??
    (service as dynamic).invokeFunction(fn) as Object;

void _executeCommand(Object service, Object id, [Object? payload]) {
  final void Function(Object, Object, [Object?])? factory =
      _executeCommandForReplay;
  if (factory != null) {
    factory(service, id, payload);
    return;
  }
  (service as dynamic).executeCommand(id, payload);
}

Object? _field(Object? carrier, String key, Object? Function(dynamic) getter) {
  if (carrier is Map) {
    return carrier[key];
  }
  return getter(carrier as dynamic);
}

void _warn(String message) {
  final void Function(String)? handler = _warnForReplay;
  if (handler != null) {
    handler(message);
  }
}

void _onUnexpectedError(Object error) {
  final void Function(Object)? handler = _unexpectedErrorForReplay;
  if (handler != null) {
    handler(error);
    return;
  }
  onUnexpectedError(error);
}

Object _createViewModel(
  int id,
  Object configuration,
  Object model,
  Object domLineBreaksComputerFactory,
  Object monospaceLineBreaksComputerFactory,
  Object scheduleAtNextAnimationFrame,
  Object languageConfigurationService,
  Object themeService,
  Object attachedView,
  Map<String, Object?> options,
) {
  final Object Function(int, Object, Object, Object, Object, Object, Object,
      Object, Object, Map<String, Object?>)? factory = _viewModelFactoryForReplay;
  if (factory == null) {
    throw StateError(
        'ViewModel carrier must be configured for codeEditorWidget replay');
  }
  return factory(id, configuration, model, domLineBreaksComputerFactory,
      monospaceLineBreaksComputerFactory, scheduleAtNextAnimationFrame,
      languageConfigurationService, themeService, attachedView, options);
}

List<Object?> _createViewImpl(
  Object domElement,
  String id,
  Object commandDelegate,
  Object configuration,
  Object colorTheme,
  Object viewModel,
  Object viewUserInputEvents,
  Object? overflowWidgetsDomNode,
  Object instantiationService,
  Object userInteractionService,
) {
  final List<Object?> Function(Object, String, Object, Object, Object, Object,
      Object, Object?, Object, Object)? factory = _viewFactoryForReplay;
  if (factory == null) {
    throw StateError('View carrier must be configured for codeEditorWidget replay');
  }
  return factory(domElement, id, commandDelegate, configuration, colorTheme,
      viewModel, viewUserInputEvents, overflowWidgetsDomNode,
      instantiationService, userInteractionService);
}

Object? _wordAtPosition(
  Object position,
  Object wordSeparators,
  Object? wordSegmenterLocales,
) =>
    _wordAtPositionForReplay?.call(position, wordSeparators, wordSegmenterLocales);

/// 1:1: `const enum BooleanEventValue`.
class BooleanEventValue {
  static const int NotSet = 0;
  static const int False = 1;
  static const int True = 2;

  const BooleanEventValue._();
}

/// 1:1: `class BooleanEventEmitter extends Disposable`.
class BooleanEventEmitter extends Disposable {
  BooleanEventEmitter(EmitterOptions emitterOptions) : super() {
    _onDidChangeToTrue = register(Emitter<void>(emitterOptions));
    onDidChangeToTrue = _onDidChangeToTrue.event;
    _onDidChangeToFalse = register(Emitter<void>(emitterOptions));
    onDidChangeToFalse = _onDidChangeToFalse.event;
  }

  late final Emitter<void> _onDidChangeToTrue;
  late final Event<void> onDidChangeToTrue;
  late final Emitter<void> _onDidChangeToFalse;
  late final Event<void> onDidChangeToFalse;
  int _value = BooleanEventValue.NotSet;

  void setValue(bool value) {
    final int v = value ? BooleanEventValue.True : BooleanEventValue.False;
    if (_value == v) {
      return;
    }
    _value = v;
    if (_value == BooleanEventValue.True) {
      _onDidChangeToTrue.fire(null);
    } else if (_value == BooleanEventValue.False) {
      _onDidChangeToFalse.fire(null);
    }
  }
}

/// 1:1: `class InteractionEmitter<T> extends Emitter<T>`.
class InteractionEmitter<T> extends Emitter<T> {
  InteractionEmitter(
    this._contributions,
    EventDeliveryQueue deliveryQueue,
  ) : super(EmitterOptions(deliveryQueue: deliveryQueue));

  final CodeEditorContributions _contributions;

  @override
  void fire(T event) {
    final void Function()? handler = _contributionsBeforeInteractionForReplay;
    if (handler != null) {
      handler();
    } else {
      _contributions.onBeforeInteractionEvent();
    }
    super.fire(event);
  }
}

/// 1:1: `class ModelData`.
class ModelData {
  ModelData(
    this.model,
    this.viewModel,
    this.view,
    this.hasRealView,
    this.listenersToRemove,
    this.attachedView,
  );

  final dynamic model;
  final dynamic viewModel;
  final dynamic view;
  final bool hasRealView;
  final List<IDisposable> listenersToRemove;
  final Object attachedView;

  void dispose() {
    for (final IDisposable disposable in listenersToRemove) {
      disposable.dispose();
    }
    (model as dynamic).onBeforeDetached(attachedView);
    if (hasRealView) {
      (view as dynamic).dispose();
    }
    (viewModel as dynamic).dispose();
  }
}

/// Narrow carrier for a scoped context key.
abstract class IContextKeyForCodeEditorWidget {
  void set(Object? value);
  void reset();
}

/// 1:1: `class EditorContextKeysManager extends Disposable`.
class EditorContextKeysManager extends Disposable {
  EditorContextKeysManager(
    this._editor,
    this._contextKeyService,
  ) : super() {
    _contextKeyService.createKey('editorId', _editor.getId());

    _editorSimpleInput = EditorContextKeys.editorSimpleInput
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _editorFocus = EditorContextKeys.focus
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _textInputFocus = EditorContextKeys.textInputFocus
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _editorTextFocus = EditorContextKeys.editorTextFocus
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _tabMovesFocus = EditorContextKeys.tabMovesFocus
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _editorReadonly = EditorContextKeys.readOnly
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _inDiffEditor = EditorContextKeys.inDiffEditor
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _editorColumnSelection = EditorContextKeys.columnSelection
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _hasMultipleSelections = EditorContextKeys.hasMultipleSelections
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _hasNonEmptySelection = EditorContextKeys.hasNonEmptySelection
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _canUndo = EditorContextKeys.canUndo
        .bindTo(_contextKeyService) as IContextKey<dynamic>;
    _canRedo = EditorContextKeys.canRedo
        .bindTo(_contextKeyService) as IContextKey<dynamic>;

    register(_editor.onDidChangeConfiguration((dynamic e) => _updateFromConfig()));
    register(
        _editor.onDidChangeCursorSelection((dynamic e) => _updateFromSelection()));
    register(_editor.onDidFocusEditorWidget((dynamic e) => _updateFromFocus()));
    register(_editor.onDidBlurEditorWidget((dynamic e) => _updateFromFocus()));
    register(_editor.onDidFocusEditorText((dynamic e) => _updateFromFocus()));
    register(_editor.onDidBlurEditorText((dynamic e) => _updateFromFocus()));
    register(_editor.onDidChangeModel((dynamic e) => _updateFromModel()));
    register(_editor.onDidChangeConfiguration((dynamic e) => _updateFromModel()));

    _updateFromConfig();
    _updateFromSelection();
    _updateFromFocus();
    _updateFromModel();

    _editorSimpleInput.set(_editor.isSimpleWidget);
  }

  final CodeEditorWidget _editor;
  final IContextKeyServiceType _contextKeyService;

  late final IContextKey<dynamic> _editorSimpleInput;
  late final IContextKey<dynamic> _editorFocus;
  late final IContextKey<dynamic> _textInputFocus;
  late final IContextKey<dynamic> _editorTextFocus;
  late final IContextKey<dynamic> _tabMovesFocus;
  late final IContextKey<dynamic> _editorReadonly;
  late final IContextKey<dynamic> _inDiffEditor;
  late final IContextKey<dynamic> _editorColumnSelection;
  late final IContextKey<dynamic> _hasMultipleSelections;
  late final IContextKey<dynamic> _hasNonEmptySelection;
  late final IContextKey<dynamic> _canUndo;
  late final IContextKey<dynamic> _canRedo;

  void _updateFromConfig() {
    final Object options = _editor.getOptions();
    _tabMovesFocus.set((options as dynamic).get(EditorOption.tabFocusMode));
    _editorReadonly.set((options as dynamic).get(EditorOption.readOnly));
    _inDiffEditor.set((options as dynamic).get(EditorOption.inDiffEditor));
    _editorColumnSelection
        .set((options as dynamic).get(EditorOption.columnSelection));
  }

  void _updateFromSelection() {
    final List<Selection>? selections = _editor.getSelections();
    if (selections == null) {
      _hasMultipleSelections.reset();
      _hasNonEmptySelection.reset();
    } else {
      _hasMultipleSelections.set(selections.length > 1);
      _hasNonEmptySelection.set(selections.any((Selection s) => !s.isEmpty()));
    }
  }

  void _updateFromFocus() {
    _editorFocus.set(_editor.hasWidgetFocus() && !_editor.isSimpleWidget);
    _editorTextFocus.set(_editor.hasTextFocus() && !_editor.isSimpleWidget);
    _textInputFocus.set(_editor.hasTextFocus());
  }

  void _updateFromModel() {
    final Object? model = _editor.getModel();
    _canUndo.set(model != null && (model as dynamic).canUndo() as bool);
    _canRedo.set(model != null && (model as dynamic).canRedo() as bool);
  }
}

/// 1:1: `class EditorModeContext extends Disposable`.
class EditorModeContext extends Disposable {
  EditorModeContext(
    this._editor,
    this._contextKeyService,
    this._languageFeaturesService,
  ) : super() {
    IContextKey<dynamic> bind(Object key) =>
        (key as dynamic).bindTo(_contextKeyService) as IContextKey<dynamic>;

    _langId = bind(EditorContextKeys.languageId);
    _hasCompletionItemProvider =
        bind(EditorContextKeys.hasCompletionItemProvider);
    _hasCodeActionsProvider = bind(EditorContextKeys.hasCodeActionsProvider);
    _hasCodeLensProvider = bind(EditorContextKeys.hasCodeLensProvider);
    _hasDefinitionProvider = bind(EditorContextKeys.hasDefinitionProvider);
    _hasDeclarationProvider = bind(EditorContextKeys.hasDeclarationProvider);
    _hasImplementationProvider =
        bind(EditorContextKeys.hasImplementationProvider);
    _hasTypeDefinitionProvider =
        bind(EditorContextKeys.hasTypeDefinitionProvider);
    _hasHoverProvider = bind(EditorContextKeys.hasHoverProvider);
    _hasDocumentHighlightProvider =
        bind(EditorContextKeys.hasDocumentHighlightProvider);
    _hasDocumentSymbolProvider =
        bind(EditorContextKeys.hasDocumentSymbolProvider);
    _hasReferenceProvider = bind(EditorContextKeys.hasReferenceProvider);
    _hasRenameProvider = bind(EditorContextKeys.hasRenameProvider);
    _hasSignatureHelpProvider = bind(EditorContextKeys.hasSignatureHelpProvider);
    _hasInlayHintsProvider = bind(EditorContextKeys.hasInlayHintsProvider);
    _hasDocumentFormattingProvider =
        bind(EditorContextKeys.hasDocumentFormattingProvider);
    _hasDocumentSelectionFormattingProvider =
        bind(EditorContextKeys.hasDocumentSelectionFormattingProvider);
    _hasMultipleDocumentFormattingProvider =
        bind(EditorContextKeys.hasMultipleDocumentFormattingProvider);
    _hasMultipleDocumentSelectionFormattingProvider =
        bind(EditorContextKeys.hasMultipleDocumentSelectionFormattingProvider);
    _isInEmbeddedEditor = bind(EditorContextKeys.isInEmbeddedEditor);

    final void Function(dynamic e) update = (dynamic e) => _update();

    register(_editor.onDidChangeModel(update));
    register(_editor.onDidChangeModelLanguage(update));

    final dynamic features = _languageFeaturesService;
    register(features.completionProvider.onDidChange(update) as IDisposable);
    register(features.codeActionProvider.onDidChange(update) as IDisposable);
    register(features.codeLensProvider.onDidChange(update) as IDisposable);
    register(features.definitionProvider.onDidChange(update) as IDisposable);
    register(features.declarationProvider.onDidChange(update) as IDisposable);
    register(features.implementationProvider.onDidChange(update) as IDisposable);
    register(features.typeDefinitionProvider.onDidChange(update) as IDisposable);
    register(features.hoverProvider.onDidChange(update) as IDisposable);
    register(
        features.documentHighlightProvider.onDidChange(update) as IDisposable);
    register(features.documentSymbolProvider.onDidChange(update) as IDisposable);
    register(features.referenceProvider.onDidChange(update) as IDisposable);
    register(features.renameProvider.onDidChange(update) as IDisposable);
    register(features.documentFormattingEditProvider.onDidChange(update)
        as IDisposable);
    register(features.documentRangeFormattingEditProvider.onDidChange(update)
        as IDisposable);
    register(features.signatureHelpProvider.onDidChange(update) as IDisposable);
    register(features.inlayHintsProvider.onDidChange(update) as IDisposable);

    _update();
  }

  final CodeEditorWidget _editor;
  final IContextKeyServiceType _contextKeyService;
  final Object _languageFeaturesService;

  late final IContextKey<dynamic> _langId;
  late final IContextKey<dynamic> _hasCompletionItemProvider;
  late final IContextKey<dynamic> _hasCodeActionsProvider;
  late final IContextKey<dynamic> _hasCodeLensProvider;
  late final IContextKey<dynamic> _hasDefinitionProvider;
  late final IContextKey<dynamic> _hasDeclarationProvider;
  late final IContextKey<dynamic> _hasImplementationProvider;
  late final IContextKey<dynamic> _hasTypeDefinitionProvider;
  late final IContextKey<dynamic> _hasHoverProvider;
  late final IContextKey<dynamic> _hasDocumentHighlightProvider;
  late final IContextKey<dynamic> _hasDocumentSymbolProvider;
  late final IContextKey<dynamic> _hasReferenceProvider;
  late final IContextKey<dynamic> _hasRenameProvider;
  late final IContextKey<dynamic> _hasDocumentFormattingProvider;
  late final IContextKey<dynamic> _hasDocumentSelectionFormattingProvider;
  late final IContextKey<dynamic> _hasMultipleDocumentFormattingProvider;
  late final IContextKey<dynamic> _hasMultipleDocumentSelectionFormattingProvider;
  late final IContextKey<dynamic> _hasSignatureHelpProvider;
  late final IContextKey<dynamic> _hasInlayHintsProvider;
  late final IContextKey<dynamic> _isInEmbeddedEditor;

  @override
  void dispose() {
    super.dispose();
  }

  void reset() {
    _contextKeyService.bufferChangeEvents(() {
      _langId.reset();
      _hasCompletionItemProvider.reset();
      _hasCodeActionsProvider.reset();
      _hasCodeLensProvider.reset();
      _hasDefinitionProvider.reset();
      _hasDeclarationProvider.reset();
      _hasImplementationProvider.reset();
      _hasTypeDefinitionProvider.reset();
      _hasHoverProvider.reset();
      _hasDocumentHighlightProvider.reset();
      _hasDocumentSymbolProvider.reset();
      _hasReferenceProvider.reset();
      _hasRenameProvider.reset();
      _hasDocumentFormattingProvider.reset();
      _hasDocumentSelectionFormattingProvider.reset();
      _hasSignatureHelpProvider.reset();
      _isInEmbeddedEditor.reset();
    });
  }

  void _update() {
    final Object? model = _editor.getModel();
    if (model == null) {
      reset();
      return;
    }
    final dynamic features = _languageFeaturesService;
    final dynamic m = model;
    _contextKeyService.bufferChangeEvents(() {
      _langId.set(m.getLanguageId());
      _hasCompletionItemProvider.set(features.completionProvider.has(model));
      _hasCodeActionsProvider.set(features.codeActionProvider.has(model));
      _hasCodeLensProvider.set(features.codeLensProvider.has(model));
      _hasDefinitionProvider.set(features.definitionProvider.has(model));
      _hasDeclarationProvider.set(features.declarationProvider.has(model));
      _hasImplementationProvider.set(features.implementationProvider.has(model));
      _hasTypeDefinitionProvider.set(features.typeDefinitionProvider.has(model));
      _hasHoverProvider.set(features.hoverProvider.has(model));
      _hasDocumentHighlightProvider
          .set(features.documentHighlightProvider.has(model));
      _hasDocumentSymbolProvider.set(features.documentSymbolProvider.has(model));
      _hasReferenceProvider.set(features.referenceProvider.has(model));
      _hasRenameProvider.set(features.renameProvider.has(model));
      _hasSignatureHelpProvider.set(features.signatureHelpProvider.has(model));
      _hasInlayHintsProvider.set(features.inlayHintsProvider.has(model));
      _hasDocumentFormattingProvider.set(
          features.documentFormattingEditProvider.has(model) ||
              features.documentRangeFormattingEditProvider.has(model));
      _hasDocumentSelectionFormattingProvider
          .set(features.documentRangeFormattingEditProvider.has(model));
      _hasMultipleDocumentFormattingProvider.set(
          (features.documentFormattingEditProvider.all(model) as List).length +
                  (features.documentRangeFormattingEditProvider.all(model)
                      as List)
                      .length >
              1);
      _hasMultipleDocumentSelectionFormattingProvider.set(
          (features.documentRangeFormattingEditProvider.all(model) as List)
                  .length >
              1);
      _isInEmbeddedEditor.set(m.uri.scheme == Schemas.walkThroughSnippet ||
          m.uri.scheme == Schemas.vscodeChatCodeBlock);
    });
  }
}

/// 1:1: `class EditorDecorationsCollection`.
class EditorDecorationsCollection {
  EditorDecorationsCollection(
    this._editor,
    List<Object?>? decorations,
  ) {
    if (decorations != null && decorations.isNotEmpty) {
      set(decorations);
    }
  }

  final Object _editor;
  final List<String> _decorationIds = <String>[];
  bool _isChangingDecorations = false;

  int get length => _decorationIds.length;

  IDisposable onDidChange(
    void Function(Object e) listener, [
    Object? thisArgs,
    Object? disposables,
  ]) {
    return (_editor as dynamic).onDidChangeModelDecorations((Object e) {
      if (_isChangingDecorations) {
        return;
      }
      listener(e);
    }, thisArgs, disposables) as IDisposable;
  }

  Range? getRange(int index) {
    final dynamic editor = _editor;
    if (!editor.hasModel()) {
      return null;
    }
    if (index >= _decorationIds.length) {
      return null;
    }
    return editor.getModel().getDecorationRange(_decorationIds[index]) as Range?;
  }

  List<Range> getRanges() {
    final dynamic editor = _editor;
    if (!editor.hasModel()) {
      return <Range>[];
    }
    final dynamic model = editor.getModel();
    final List<Range> result = <Range>[];
    for (final String decorationId in _decorationIds) {
      final Object? range = model.getDecorationRange(decorationId) as Object?;
      if (range != null) {
        result.add(range as Range);
      }
    }
    return result;
  }

  bool has(Object decoration) => _decorationIds.contains(
      _field(decoration, 'id', (dynamic o) => o.id));

  void clear() {
    if (_decorationIds.isEmpty) {
      return;
    }
    set(<Object?>[]);
  }

  List<String> set(List<Object?> newDecorations) {
    try {
      _isChangingDecorations = true;
      (_editor as dynamic).changeDecorations((dynamic accessor) {
        final List<String> oldIds = List<String>.from(_decorationIds);
        final List<String> newIds =
            (accessor.deltaDecorations(oldIds, newDecorations) as List)
                .cast<String>();
        _decorationIds.clear();
        _decorationIds.addAll(newIds);
      });
    } finally {
      _isChangingDecorations = false;
    }
    return _decorationIds;
  }

  List<String> append(List<Object?> newDecorations) {
    final List<String> newDecorationIds = <String>[];
    try {
      _isChangingDecorations = true;
      (_editor as dynamic).changeDecorations((dynamic accessor) {
        newDecorationIds.addAll((accessor.deltaDecorations(
                <String>[], newDecorations) as List)
            .cast<String>());
        _decorationIds.addAll(newDecorationIds);
      });
    } finally {
      _isChangingDecorations = false;
    }
    return newDecorationIds;
  }
}

/// 1:1: `export class CodeEditorWidget extends Disposable`.
class CodeEditorWidget extends Disposable implements ICodeEditorForCodeEditorWidget {
  CodeEditorWidget(
    Object domElement,
    Map<String, Object?> options,
    ICodeEditorWidgetOptionsForCodeEditorWidget codeEditorWidgetOptions, {
    required Object instantiationService,
    required Object codeEditorService,
    required Object commandService,
    required Object contextKeyService,
    required Object themeService,
    required Object notificationService,
    required Object accessibilityService,
    required Object languageConfigurationService,
    required Object languageFeaturesService,
    required Object userInteractionService,
  }) : super() {
    (codeEditorService as dynamic).willCreateCodeEditor();

    final Map<String, Object?> opts = Map<String, Object?>.from(options);
    _domElement = domElement;
    _userInteractionService = userInteractionService;
    _overflowWidgetsDomNode = opts.remove('overflowWidgetsDomNode');
    _id = _nextEditorId();
    _decorationTypeKeysToIds = <String, List<String>>{};
    _decorationTypeSubtypes = <String, Map<String, bool>>{};
    _telemetryData = codeEditorWidgetOptions.telemetryData;

    _deliveryQueue = createEventDeliveryQueue();
    _contributions = register(CodeEditorContributions());
    _onDidDispose = register(Emitter<void>());
    onDidDispose = _onDidDispose.event;
    _onDidChangeModelContent = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelContent = _onDidChangeModelContent.event;
    _onDidChangeModelLanguage = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelLanguage = _onDidChangeModelLanguage.event;
    _onDidChangeModelLanguageConfiguration =
        register(Emitter<Object?>(EmitterOptions(
            deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelLanguageConfiguration =
        _onDidChangeModelLanguageConfiguration.event;
    _onDidChangeModelOptions = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelOptions = _onDidChangeModelOptions.event;
    _onDidChangeModelDecorations = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelDecorations = _onDidChangeModelDecorations.event;
    _onDidChangeLineHeight = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeLineHeight = _onDidChangeLineHeight.event;
    _onDidChangeFont = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeFont = _onDidChangeFont.event;
    _onDidChangeModelTokens = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModelTokens = _onDidChangeModelTokens.event;
    _onDidChangeConfiguration = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeConfiguration = _onDidChangeConfiguration.event;
    _onWillChangeModel = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onWillChangeModel = _onWillChangeModel.event;
    _onDidChangeModel = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeModel = _onDidChangeModel.event;
    _onDidChangeCursorPosition = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeCursorPosition = _onDidChangeCursorPosition.event;
    _onDidChangeCursorSelection = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeCursorSelection = _onDidChangeCursorSelection.event;
    _onDidAttemptReadOnlyEdit = register(InteractionEmitter<void>(
        _contributions, _deliveryQueue));
    onDidAttemptReadOnlyEdit = _onDidAttemptReadOnlyEdit.event;
    _onDidLayoutChange = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidLayoutChange = _onDidLayoutChange.event;
    _editorTextFocus = register(BooleanEventEmitter(
        EmitterOptions(deliveryQueue: _deliveryQueue as dynamic)));
    onDidFocusEditorText = _editorTextFocus.onDidChangeToTrue;
    onDidBlurEditorText = _editorTextFocus.onDidChangeToFalse;
    _editorWidgetFocus = register(BooleanEventEmitter(
        EmitterOptions(deliveryQueue: _deliveryQueue as dynamic)));
    onDidFocusEditorWidget = _editorWidgetFocus.onDidChangeToTrue;
    onDidBlurEditorWidget = _editorWidgetFocus.onDidChangeToFalse;
    _onWillType = register(InteractionEmitter<String>(
        _contributions, _deliveryQueue));
    onWillType = _onWillType.event;
    _onDidType = register(
        InteractionEmitter<String>(_contributions, _deliveryQueue));
    onDidType = _onDidType.event;
    _onDidCompositionStart = register(InteractionEmitter<void>(
        _contributions, _deliveryQueue));
    onDidCompositionStart = _onDidCompositionStart.event;
    _onDidCompositionEnd = register(InteractionEmitter<void>(
        _contributions, _deliveryQueue));
    onDidCompositionEnd = _onDidCompositionEnd.event;
    _onDidPaste = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onDidPaste = _onDidPaste.event;
    _onWillCopy = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onWillCopy = _onWillCopy.event;
    _onWillCut = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onWillCut = _onWillCut.event;
    _onWillPaste = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onWillPaste = _onWillPaste.event;
    _onMouseUp = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseUp = _onMouseUp.event;
    _onMouseDown = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseDown = _onMouseDown.event;
    _onMouseDrag = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseDrag = _onMouseDrag.event;
    _onMouseDrop = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseDrop = _onMouseDrop.event;
    _onMouseDropCanceled = register(InteractionEmitter<void>(
        _contributions, _deliveryQueue));
    onMouseDropCanceled = _onMouseDropCanceled.event;
    _onDropIntoEditor = register(InteractionEmitter<Object?>(
        _contributions, _deliveryQueue));
    onDropIntoEditor = _onDropIntoEditor.event;
    _onContextMenu = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onContextMenu = _onContextMenu.event;
    _onMouseMove = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseMove = _onMouseMove.event;
    _onMouseLeave = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseLeave = _onMouseLeave.event;
    _onMouseWheel = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onMouseWheel = _onMouseWheel.event;
    _onKeyUp = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onKeyUp = _onKeyUp.event;
    _onKeyDown = register(
        InteractionEmitter<Object?>(_contributions, _deliveryQueue));
    onKeyDown = _onKeyDown.event;
    _onDidContentSizeChange = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidContentSizeChange = _onDidContentSizeChange.event;
    _onDidScrollChange = register(Emitter<Object?>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidScrollChange = _onDidScrollChange.event;
    _onDidChangeViewZones = register(Emitter<void>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeViewZones = _onDidChangeViewZones.event;
    _onDidChangeHiddenAreas = register(Emitter<void>(EmitterOptions(
        deliveryQueue: _deliveryQueue as dynamic)));
    onDidChangeHiddenAreas = _onDidChangeHiddenAreas.event;
    _onWillTriggerEditorOperationEvent = register(Emitter<Object?>());
    onWillTriggerEditorOperationEvent =
        _onWillTriggerEditorOperationEvent.event;
    _onBeginUpdate = register(Emitter<void>());
    onBeginUpdate = _onBeginUpdate.event;
    _onEndUpdate = register(Emitter<void>());
    onEndUpdate = _onEndUpdate.event;
    _onBeforeExecuteEdit = register(Emitter<Object?>());
    onBeforeExecuteEdit = _onBeforeExecuteEdit.event;

    _configuration = register(createConfiguration(
      codeEditorWidgetOptions.isSimpleWidget ?? false,
      codeEditorWidgetOptions.contextMenuId ??
          (codeEditorWidgetOptions.isSimpleWidget ?? false
              ? MenuId.SimpleEditorContext
              : MenuId.EditorContext),
      opts,
      accessibilityService,
    ) as IDisposable) as Object;
    _setStyleProperty(
        '--editor-font-size',
        '${(_configuration as dynamic).options.get(EditorOption.fontSize)}px');
    register((_configuration as dynamic).onDidChange((Object e) {
      _onDidChangeConfiguration.fire(e);
      final dynamic options = (_configuration as dynamic).options;
      final dynamic change = e;
      if (change.hasChanged(EditorOption.layoutInfo) as bool) {
        _onDidLayoutChange.fire(options.get(EditorOption.layoutInfo));
      }
      if (change.hasChanged(EditorOption.fontSize) as bool) {
        _setStyleProperty(
            '--editor-font-size', '${options.get(EditorOption.fontSize)}px');
      }
    }) as IDisposable);

    _contextKeyService = register(
            _createScoped(contextKeyService, domElement) as IDisposable)
        as IContextKeyServiceType;
    final Map<String, Object?>? contextKeyValues =
        codeEditorWidgetOptions.contextKeyValues;
    if (contextKeyValues != null) {
      for (final MapEntry<String, Object?> entry in contextKeyValues.entries) {
        _contextKeyService.createKey(entry.key, entry.value);
      }
    }
    _notificationService = notificationService;
    _codeEditorService = codeEditorService;
    _commandService = commandService;
    _themeService = themeService;
    register(EditorContextKeysManager(this, _contextKeyService));
    register(EditorModeContext(
        this, _contextKeyService, languageFeaturesService));
    _instantiationService = register(
            _createChild(instantiationService, _contextKeyService)
                as IDisposable)
        as IInstantiationServiceType;
    _languageConfigurationService = languageConfigurationService;

    _modelData = null;
    _contentWidgets = <String, Object?>{};
    _overlayWidgets = <String, Object?>{};
    _glyphMarginWidgets = <String, Object?>{};

    final List<Object?> contributions;
    final List<IEditorContributionDescriptionForCodeEditor>? given =
        codeEditorWidgetOptions.contributions;
    if (given != null) {
      contributions = given.cast<Object?>();
    } else {
      contributions = (_getExtensions() as dynamic).getEditorContributions()
          as List<Object?>;
    }
    _initializeContributions(
      contributions.cast<IEditorContributionDescriptionForCodeEditor>().toList(),
    );

    for (final Object action in (_getExtensions() as dynamic).getEditorActions()
        as List<Object>) {
      final dynamic a = action;
      if (_actions.containsKey(a.id)) {
        _onUnexpectedError(StateError(
            'Cannot have two actions with the same id ${a.id}'));
        continue;
      }
      final Object internalAction = _createInternalAction(
        a,
        (Object? args) => Future<void>.value(_invokeFunction(
            _instantiationService,
            (Object accessor) => Future<void>.value(
                (a.runEditorCommand as dynamic)(accessor, this, args)))),
      );
      _actions[(internalAction as dynamic).id as String] = internalAction;
    }

    final bool Function() isDropIntoEnabled = () =>
        !(_configuration as dynamic).options.get(EditorOption.readOnly) &&
        ((_configuration as dynamic).options.get(EditorOption.dropIntoEditor)
                as Map<String, Object?>)['enabled'] ==
            true;

    register(_createDragAndDropObserver(domElement, <String, Object>{
      'onDragOver': (Object e) {
        if (!isDropIntoEnabled()) {
          return;
        }
        final Object? target = getTargetAtClientPoint(
            (e as dynamic).clientX as int, (e as dynamic).clientY as int);
        if (target != null && (target as dynamic).position != null) {
          showDropIndicatorAt((target as dynamic).position as Position);
        }
      },
      'onDrop': (Object e) async {
        if (!isDropIntoEnabled()) {
          return;
        }
        removeDropIndicator();
        if ((e as dynamic).dataTransfer == null) {
          return;
        }
        final Object? target = getTargetAtClientPoint(
            (e as dynamic).clientX as int, (e as dynamic).clientY as int);
        if (target != null && (target as dynamic).position != null) {
          _onDropIntoEditor.fire(<String, Object?>{
            'position': (target as dynamic).position,
            'event': e,
          });
        }
      },
      'onDragLeave': (Object e) => removeDropIndicator(),
      'onDragEnd': (Object e) => removeDropIndicator(),
    }) as IDisposable);

    (_codeEditorService as dynamic).addCodeEditor(this);
    _dropIntoEditorDecorations = createDecorationsCollection();
  }

  void _initializeContributions(
    List<IEditorContributionDescriptionForCodeEditor> contributions,
  ) {
    final void Function(CodeEditorContributions, CodeEditorWidget,
            List<IEditorContributionDescriptionForCodeEditor>, Object)?
        handler = _contributionsInitializerForReplay;
    if (handler != null) {
      handler(_contributions, this, contributions, _instantiationService);
      return;
    }
    _contributions.initialize(
        _ContributionsEditorAdapter(this), contributions, _instantiationService);
  }

  Object _createInternalAction(Object action, Future<void> Function(Object? args) run) {
    final Object Function(Object, Function)? factory = _internalActionForReplay;
    if (factory != null) {
      return factory(action, run);
    }
    final dynamic a = action;
    final Object? precondition = a.precondition;
    return _InternalEditorActionForCodeEditorWidget(
      a.id as String,
      a.label as String,
      a.alias as String,
      precondition as ContextKeyExpression?,
      _contextKeyService,
      run,
    );
  }

  void _setStyleProperty(String name, String value) {
    final dynamic style = (_domElement as dynamic).style;
    style?.setProperty(name, value);
  }

  late final EventDeliveryQueue _deliveryQueue;
  late final CodeEditorContributions _contributions;
  late final Emitter<void> _onDidDispose;
  late final Event<void> onDidDispose;
  late final Emitter<Object?> _onDidChangeModelContent;
  late final Event<Object?> onDidChangeModelContent;
  late final Emitter<Object?> _onDidChangeModelLanguage;
  late final Event<Object?> onDidChangeModelLanguage;
  late final Emitter<Object?> _onDidChangeModelLanguageConfiguration;
  late final Event<Object?> onDidChangeModelLanguageConfiguration;
  late final Emitter<Object?> _onDidChangeModelOptions;
  late final Event<Object?> onDidChangeModelOptions;
  late final Emitter<Object?> _onDidChangeModelDecorations;
  late final Event<Object?> onDidChangeModelDecorations;
  late final Emitter<Object?> _onDidChangeLineHeight;
  late final Event<Object?> onDidChangeLineHeight;
  late final Emitter<Object?> _onDidChangeFont;
  late final Event<Object?> onDidChangeFont;
  late final Emitter<Object?> _onDidChangeModelTokens;
  late final Event<Object?> onDidChangeModelTokens;
  late final Emitter<Object?> _onDidChangeConfiguration;
  late final Event<Object?> onDidChangeConfiguration;
  late final Emitter<Object?> _onWillChangeModel;
  late final Event<Object?> onWillChangeModel;
  late final Emitter<Object?> _onDidChangeModel;
  late final Event<Object?> onDidChangeModel;
  late final Emitter<Object?> _onDidChangeCursorPosition;
  late final Event<Object?> onDidChangeCursorPosition;
  late final Emitter<Object?> _onDidChangeCursorSelection;
  late final Event<Object?> onDidChangeCursorSelection;
  late final Emitter<void> _onDidAttemptReadOnlyEdit;
  late final Event<void> onDidAttemptReadOnlyEdit;
  late final Emitter<Object?> _onDidLayoutChange;
  late final Event<Object?> onDidLayoutChange;
  late final BooleanEventEmitter _editorTextFocus;
  late final Event<void> onDidFocusEditorText;
  late final Event<void> onDidBlurEditorText;
  late final BooleanEventEmitter _editorWidgetFocus;
  late final Event<void> onDidFocusEditorWidget;
  late final Event<void> onDidBlurEditorWidget;
  late final Emitter<String> _onWillType;
  late final Event<String> onWillType;
  late final Emitter<String> _onDidType;
  late final Event<String> onDidType;
  late final Emitter<void> _onDidCompositionStart;
  late final Event<void> onDidCompositionStart;
  late final Emitter<void> _onDidCompositionEnd;
  late final Event<void> onDidCompositionEnd;
  late final Emitter<Object?> _onDidPaste;
  late final Event<Object?> onDidPaste;
  late final Emitter<Object?> _onWillCopy;
  late final Event<Object?> onWillCopy;
  late final Emitter<Object?> _onWillCut;
  late final Event<Object?> onWillCut;
  late final Emitter<Object?> _onWillPaste;
  late final Event<Object?> onWillPaste;
  late final Emitter<Object?> _onMouseUp;
  late final Event<Object?> onMouseUp;
  late final Emitter<Object?> _onMouseDown;
  late final Event<Object?> onMouseDown;
  late final Emitter<Object?> _onMouseDrag;
  late final Event<Object?> onMouseDrag;
  late final Emitter<Object?> _onMouseDrop;
  late final Event<Object?> onMouseDrop;
  late final Emitter<void> _onMouseDropCanceled;
  late final Event<void> onMouseDropCanceled;
  late final Emitter<Object?> _onDropIntoEditor;
  late final Event<Object?> onDropIntoEditor;
  late final Emitter<Object?> _onContextMenu;
  late final Event<Object?> onContextMenu;
  late final Emitter<Object?> _onMouseMove;
  late final Event<Object?> onMouseMove;
  late final Emitter<Object?> _onMouseLeave;
  late final Event<Object?> onMouseLeave;
  late final Emitter<Object?> _onMouseWheel;
  late final Event<Object?> onMouseWheel;
  late final Emitter<Object?> _onKeyUp;
  late final Event<Object?> onKeyUp;
  late final Emitter<Object?> _onKeyDown;
  late final Event<Object?> onKeyDown;
  late final Emitter<Object?> _onDidContentSizeChange;
  late final Event<Object?> onDidContentSizeChange;
  late final Emitter<Object?> _onDidScrollChange;
  late final Event<Object?> onDidScrollChange;
  late final Emitter<void> _onDidChangeViewZones;
  late final Event<void> onDidChangeViewZones;
  late final Emitter<void> _onDidChangeHiddenAreas;
  late final Event<void> onDidChangeHiddenAreas;
  late final Emitter<Object?> _onWillTriggerEditorOperationEvent;
  late final Event<Object?> onWillTriggerEditorOperationEvent;
  late final Emitter<void> _onBeginUpdate;
  late final Event<void> onBeginUpdate;
  late final Emitter<void> _onEndUpdate;
  late final Event<void> onEndUpdate;
  late final Emitter<Object?> _onBeforeExecuteEdit;
  late final Event<Object?> onBeforeExecuteEdit;

  int _updateCounter = 0;
  Object? _telemetryData;
  late final Object _domElement;
  Object? _overflowWidgetsDomNode;
  late final int _id;
  late final Object _configuration;
  IDisposable? _contributionsDisposable;
  final Map<String, Object> _actions = <String, Object>{};
  ModelData? _modelData;
  late final IInstantiationServiceType _instantiationService;
  late final IContextKeyServiceType _contextKeyService;
  late final Object _notificationService;
  late final Object _codeEditorService;
  late final Object _commandService;
  late final Object _themeService;
  late final Object _userInteractionService;
  late final Object _languageConfigurationService;
  late Map<String, Object?> _contentWidgets;
  late Map<String, Object?> _overlayWidgets;
  late Map<String, Object?> _glyphMarginWidgets;
  late Map<String, List<String>> _decorationTypeKeysToIds;
  late Map<String, Map<String, bool>> _decorationTypeSubtypes;
  Object? _bannerDomNode;
  late EditorDecorationsCollection _dropIntoEditorDecorations;
  bool inComposition = false;

  bool get isSimpleWidget =>
      (_configuration as dynamic).isSimpleWidget as bool;
  Object get contextMenuId => (_configuration as dynamic).contextMenuId as Object;

  Object _getExtensions() =>
      _extensionsRegistryForReplay?.call() ?? _extensionsCarrier;
  Object _createDragAndDropObserver(Object element, Map<String, Object?> handlers) {
    final Object Function(Object, Map<String, Object?>)? factory =
        _dragAndDropObserverForReplay;
    if (factory != null) {
      return factory(element, handlers);
    }
    return Disposable.none;
  }

  void writeScreenReaderContent(String reason) {
    final ModelData? data = _modelData;
    if (data != null) {
      (data.view as dynamic).writeScreenReaderContent(reason);
    }
  }

  String getId() => getEditorType() + ':' + _id.toString();

  String getEditorType() => EditorType.ICodeEditor;

  @override
  void dispose() {
    (_codeEditorService as dynamic).removeCodeEditor(this);
    _actions.clear();
    _contentWidgets = <String, Object?>{};
    _overlayWidgets = <String, Object?>{};
    _removeDecorationTypes();
    _postDetachModelCleanup(_detachModel());
    _onDidDispose.fire(null);
    super.dispose();
  }

  Object invokeWithinContext(Object fn) =>
      _invokeFunction(_instantiationService, fn as Function);

  void updateOptions(Map<String, Object?>? newOptions) {
    (_configuration as dynamic).updateOptions(newOptions ?? <String, Object?>{});
  }

  Object getOptions() => (_configuration as dynamic).options as Object;

  Object? getOption(int id) => (_configuration as dynamic).options.get(id);

  /// The attached view model, or null when no model is set.
  ///
  /// Not in the TS source: `_getViewModel()` is protected there, and the
  /// Flutter renderer (a different library) needs a public read.
  Object? getViewModel() => _modelData?.viewModel;


  Map<String, Object?> getRawOptions() =>
      (_configuration as dynamic).getRawOptions() as Map<String, Object?>;

  Object? getOverflowWidgetsDomNode() => _overflowWidgetsDomNode;

  Object? getConfiguredWordAtPosition(Position position) {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return _wordAtPosition(
      position,
      (_configuration as dynamic).options.get(EditorOption.wordSeparators),
      (_configuration as dynamic).options.get(EditorOption.wordSegmenterLocales),
    );
  }

  String getValue([Map<String, Object?>? options]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return '';
    }
    final bool preserveBOM = options != null && options['preserveBOM'] == true;
    int eolPreference = EndOfLinePreference.TextDefined;
    if (options != null && options['lineEnding'] == '\n') {
      eolPreference = EndOfLinePreference.LF;
    } else if (options != null && options['lineEnding'] == '\r\n') {
      eolPreference = EndOfLinePreference.CRLF;
    }
    return (data.model as dynamic).getValue(eolPreference, preserveBOM) as String;
  }

  void setValue(String newValue) {
    try {
      _beginUpdate();
      final ModelData? data = _modelData;
      if (data == null) {
        return;
      }
      (data.model as dynamic).setValue(newValue);
    } finally {
      _endUpdate();
    }
  }

  Object? getModel() {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return data.model as Object?;
  }

  void setModel([Object? model]) {
    try {
      _beginUpdate();
      final ModelData? current = _modelData;
      if (current == null && model == null) {
        return;
      }
      if (current != null && identical(current.model, model)) {
        return;
      }
      final Map<String, Object?> e = <String, Object?>{
        'oldModelUrl': current == null
            ? null
            : (current.model as dynamic).uri ?? null,
        'newModelUrl': model == null ? null : (model as dynamic).uri ?? null,
      };
      _onWillChangeModel.fire(e);
      final bool hadTextFocus = hasTextFocus();
      final Object? detachedModel = _detachModel();
      _attachModel(model);
      if (hasModel()) {
        if (hadTextFocus) {
          focus();
        }
      } else {
        _editorTextFocus.setValue(false);
        _editorWidgetFocus.setValue(false);
      }
      _removeDecorationTypes();
      _onDidChangeModel.fire(e);
      _postDetachModelCleanup(detachedModel);
      final IDisposable Function()? attachedHandler =
          _contributionsAfterModelAttachedForReplay;
      _contributionsDisposable = attachedHandler != null
          ? attachedHandler()
          : _contributions.onAfterModelAttached();
    } finally {
      _endUpdate();
    }
  }

  void _removeDecorationTypes() {
    _decorationTypeKeysToIds = <String, List<String>>{};
    final Map<String, Map<String, bool>> subtypes = _decorationTypeSubtypes;
    for (final MapEntry<String, Map<String, bool>> entry in subtypes.entries) {
      for (final String subType in entry.value.keys) {
        _removeDecorationType(entry.key + '-' + subType);
      }
    }
    _decorationTypeSubtypes = <String, Map<String, bool>>{};
  }

  List<Range> getVisibleRanges() {
    final ModelData? data = _modelData;
    if (data == null) {
      return <Range>[];
    }
    return (data.viewModel as dynamic).getVisibleRanges() as List<Range>;
  }

  List<Range> getVisibleRangesPlusViewportAboveBelow() {
    final ModelData? data = _modelData;
    if (data == null) {
      return <Range>[];
    }
    return (data.viewModel as dynamic).getVisibleRangesPlusViewportAboveBelow()
        as List<Range>;
  }

  List<Object?> getWhitespaces() {
    final ModelData? data = _modelData;
    if (data == null) {
      return <Object?>[];
    }
    return (data.viewModel as dynamic).viewLayout.getWhitespaces() as List<Object?>;
  }

  static Object _viewPositionLine(Object position) =>
      position is Map
          ? position['lineNumber'] as Object
          : (position as dynamic).lineNumber as Object;

  static int _getVerticalOffsetAfterPosition(ModelData modelData,
          int modelLineNumber, int modelColumn, bool includeViewZones) =>
      (modelData.viewModel as dynamic).viewLayout.getVerticalOffsetAfterLineNumber(
          _viewPositionLine((modelData.viewModel as dynamic).coordinatesConverter
              .convertModelPositionToViewPosition(
                  (modelData.model as dynamic).validatePosition(
                      <String, Object>{
                'lineNumber': modelLineNumber,
                'column': modelColumn,
              })) as Object),
          includeViewZones) as int;

  int getTopForLineNumber(int lineNumber, [bool includeViewZones = false]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return _getVerticalOffsetForPosition(data, lineNumber, 1, includeViewZones);
  }

  int getTopForPosition(int lineNumber, int column) {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return _getVerticalOffsetForPosition(data, lineNumber, column, false);
  }

  static int _getVerticalOffsetForPosition(ModelData modelData,
          int modelLineNumber, int modelColumn,
          [bool includeViewZones = false]) =>
      (modelData.viewModel as dynamic).viewLayout.getVerticalOffsetForLineNumber(
          _viewPositionLine((modelData.viewModel as dynamic).coordinatesConverter
              .convertModelPositionToViewPosition(
                  (modelData.model as dynamic).validatePosition(
                      <String, Object>{
                'lineNumber': modelLineNumber,
                'column': modelColumn,
              })) as Object),
          includeViewZones) as int;

  int getBottomForLineNumber(int lineNumber,
          [bool includeViewZones = false]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return _getVerticalOffsetAfterPosition(
        data, lineNumber, 9007199254740991, includeViewZones);
  }

  int getLineHeightForPosition(IPosition position) {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    final dynamic viewModel = data.viewModel;
    final dynamic coordinatesConverter = viewModel.coordinatesConverter;
    final Position pos = Position.lift(position);
    if (coordinatesConverter.modelPositionIsVisible(pos) as bool) {
      final dynamic viewPosition =
          coordinatesConverter.convertModelPositionToViewPosition(pos);
      return viewModel.viewLayout.getLineHeightForLineNumber(
          (viewPosition as dynamic).lineNumber) as int;
    }
    return 0;
  }

  void setHiddenAreas(List<IRange> ranges, [Object? source, bool? forceUpdate]) {
    final ModelData? data = _modelData;
    if (data != null) {
      (data.viewModel as dynamic).setHiddenAreas(
          ranges.map((IRange r) => Range.lift(r)!).toList(), source, forceUpdate);
    }
  }

  int getVisibleColumnFromPosition(IPosition rawPosition) {
    final ModelData? data = _modelData;
    if (data == null) {
      return rawPosition.column;
    }
    final dynamic position =
        (data.model as dynamic).validatePosition(rawPosition);
    final int tabSize =
        ((data.model as dynamic).getOptions() as Map<String, Object?>)['tabSize']
            as int;
    return _cursorColumnsVisibleColumnFromColumn(
            (data.model as dynamic).getLineContent(position.lineNumber) as String,
            position.column as int,
            tabSize) +
        1;
  }

  int getStatusbarColumn(IPosition rawPosition) {
    final ModelData? data = _modelData;
    if (data == null) {
      return rawPosition.column;
    }
    final dynamic position =
        (data.model as dynamic).validatePosition(rawPosition);
    final int tabSize =
        ((data.model as dynamic).getOptions() as Map<String, Object?>)['tabSize']
            as int;
    return _cursorColumnsToStatusbarColumn(
        (data.model as dynamic).getLineContent(position.lineNumber) as String,
        position.column as int,
        tabSize);
  }

  int _cursorColumnsVisibleColumnFromColumn(String line, int column, int tabSize) {
    final Object? factory = _cursorColumnsForReplay;
    if (factory != null) {
      return (factory as dynamic).visibleColumnFromColumn(line, column, tabSize)
          as int;
    }
    return 1;
  }

  int _cursorColumnsToStatusbarColumn(String line, int column, int tabSize) {
    final Object? factory = _cursorColumnsForReplay;
    if (factory != null) {
      return (factory as dynamic).toStatusbarColumn(line, column, tabSize) as int;
    }
    return column;
  }


  Position? getPosition() {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return (data.viewModel as dynamic).getPosition() as Position?;
  }

  void setPosition(IPosition position, [String source = 'api']) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    if (!Position.isIPosition(position)) {
      throw StateError('Invalid arguments');
    }
    (data.viewModel as dynamic).setSelections(source, <Map<String, Object?>>[
      <String, Object?>{
        'selectionStartLineNumber': position.lineNumber,
        'selectionStartColumn': position.column,
        'positionLineNumber': position.lineNumber,
        'positionColumn': position.column,
      },
    ]);
  }

  void _sendRevealRange(Range modelRange, int verticalType,
      bool revealHorizontal, int scrollType) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    if (!Range.isIRange(modelRange)) {
      throw StateError('Invalid arguments');
    }
    final dynamic validatedModelRange =
        (data.model as dynamic).validateRange(modelRange);
    final dynamic viewRange = (data.viewModel as dynamic).coordinatesConverter
        .convertModelRangeToViewRange(validatedModelRange);
    (data.viewModel as dynamic)
        .revealRange('api', revealHorizontal, viewRange, verticalType, scrollType);
  }

  void revealAllCursors(bool revealHorizontal, [bool? minimalReveal]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic)
        .revealAllCursors('api', revealHorizontal, minimalReveal);
  }

  void revealLine(int lineNumber, [int scrollType = ScrollType.Smooth]) =>
      _revealLine(lineNumber, VerticalRevealType.Simple, scrollType);
  void revealLineInCenter(int lineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLine(lineNumber, VerticalRevealType.Center, scrollType);
  void revealLineInCenterIfOutsideViewport(int lineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLine(
          lineNumber, VerticalRevealType.CenterIfOutsideViewport, scrollType);
  void revealLineNearTop(int lineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLine(lineNumber, VerticalRevealType.NearTop, scrollType);

  void _revealLine(int lineNumber, int revealType, int scrollType) {
    _sendRevealRange(Range(lineNumber, 1, lineNumber, 1), revealType, false,
        scrollType);
  }

  void revealPosition(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _revealPosition(position, VerticalRevealType.Simple, true, scrollType);
  void revealPositionInCenter(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _revealPosition(position, VerticalRevealType.Center, true, scrollType);
  void revealPositionInCenterIfOutsideViewport(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _revealPosition(
          position, VerticalRevealType.CenterIfOutsideViewport, true, scrollType);
  void revealPositionNearTop(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _revealPosition(position, VerticalRevealType.NearTop, true, scrollType);

  void _revealPosition(IPosition position, int verticalType,
      bool revealHorizontal, int scrollType) {
    if (!Position.isIPosition(position)) {
      throw StateError('Invalid arguments');
    }
    _sendRevealRange(
        Range(position.lineNumber, position.column, position.lineNumber,
            position.column),
        verticalType,
        revealHorizontal,
        scrollType);
  }

  Selection? getSelection() {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return (data.viewModel as dynamic).getSelection() as Selection?;
  }

  List<Selection>? getSelections() {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return (data.viewModel as dynamic).getSelections() as List<Selection>?;
  }

  void setSelection(Object something, [String source = 'api']) {
    final bool isSelection = Selection.isISelection(something);
    final bool isRange = Range.isIRange(something);
    if (!isSelection && !isRange) {
      throw StateError('Invalid arguments');
    }
    _setSelectionImpl(<String, Object?>{
      'selectionStartLineNumber': _field(
        something,
        isSelection ? 'selectionStartLineNumber' : 'startLineNumber',
        (dynamic o) => isSelection ? o.selectionStartLineNumber : o.startLineNumber,
      ),
      'selectionStartColumn': _field(
        something,
        isSelection ? 'selectionStartColumn' : 'startColumn',
        (dynamic o) => isSelection ? o.selectionStartColumn : o.startColumn,
      ),
      'positionLineNumber': _field(
        something,
        isSelection ? 'positionLineNumber' : 'endLineNumber',
        (dynamic o) => isSelection ? o.positionLineNumber : o.endLineNumber,
      ),
      'positionColumn': _field(
        something,
        isSelection ? 'positionColumn' : 'endColumn',
        (dynamic o) => isSelection ? o.positionColumn : o.endColumn,
      ),
    }, source);
  }

  void _setSelectionImpl(Object sel, String source) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    final Selection selection = Selection(
      _field(sel, 'selectionStartLineNumber',
              (dynamic o) => o.selectionStartLineNumber) as int,
      _field(sel, 'selectionStartColumn',
              (dynamic o) => o.selectionStartColumn) as int,
      _field(sel, 'positionLineNumber',
              (dynamic o) => o.positionLineNumber) as int,
      _field(sel, 'positionColumn', (dynamic o) => o.positionColumn) as int,
    );
    (data.viewModel as dynamic).setSelections(source, <Selection>[selection]);
  }

  void revealLines(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLines(
          startLineNumber, endLineNumber, VerticalRevealType.Simple, scrollType);
  void revealLinesInCenter(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLines(
          startLineNumber, endLineNumber, VerticalRevealType.Center, scrollType);
  void revealLinesInCenterIfOutsideViewport(int startLineNumber,
          int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLines(startLineNumber, endLineNumber,
          VerticalRevealType.CenterIfOutsideViewport, scrollType);
  void revealLinesNearTop(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _revealLines(
          startLineNumber, endLineNumber, VerticalRevealType.NearTop, scrollType);

  void _revealLines(int startLineNumber, int endLineNumber, int verticalType,
      int scrollType) {
    _sendRevealRange(Range(startLineNumber, 1, endLineNumber, 1), verticalType,
        false, scrollType);
  }

  void revealRange(IRange range,
          [int scrollType = ScrollType.Smooth,
          bool revealVerticalInCenter = false,
          bool revealHorizontal = true]) =>
      _revealRange(
          range,
          revealVerticalInCenter
              ? VerticalRevealType.Center
              : VerticalRevealType.Simple,
          revealHorizontal,
          scrollType);
  void revealRangeInCenter(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _revealRange(range, VerticalRevealType.Center, true, scrollType);
  void revealRangeInCenterIfOutsideViewport(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _revealRange(
          range, VerticalRevealType.CenterIfOutsideViewport, true, scrollType);
  void revealRangeNearTop(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _revealRange(range, VerticalRevealType.NearTop, true, scrollType);
  void revealRangeNearTopIfOutsideViewport(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _revealRange(
          range, VerticalRevealType.NearTopIfOutsideViewport, true, scrollType);
  void revealRangeAtTop(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _revealRange(range, VerticalRevealType.Top, true, scrollType);

  void _revealRange(IRange range, int verticalType, bool revealHorizontal,
      int scrollType) {
    if (!Range.isIRange(range)) {
      throw StateError('Invalid arguments');
    }
    _sendRevealRange(
        Range.lift(range)!, verticalType, revealHorizontal, scrollType);
  }

  void setSelections(List<ISelection> ranges,
      [String source = 'api', Object? reason]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    if (ranges.isEmpty) {
      throw StateError('Invalid arguments');
    }
    for (final ISelection sel in ranges) {
      if (!Selection.isISelection(sel)) {
        throw StateError('Invalid arguments');
      }
    }
    (data.viewModel as dynamic).setSelections(source, ranges, reason);
  }

  int getContentWidth() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getContentWidth() as int;
  }

  int getScrollWidth() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getScrollWidth() as int;
  }

  int getScrollLeft() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getCurrentScrollLeft() as int;
  }

  int getContentHeight() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getContentHeight() as int;
  }

  int getScrollHeight() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getScrollHeight() as int;
  }

  int getScrollTop() {
    final ModelData? data = _modelData;
    if (data == null) {
      return -1;
    }
    return (data.viewModel as dynamic).viewLayout.getCurrentScrollTop() as int;
  }

  void setScrollLeft(int newScrollLeft,
          [int scrollType = ScrollType.Immediate]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).viewLayout.setScrollPosition(
        <String, Object?>{'scrollLeft': newScrollLeft}, scrollType);
  }

  void setScrollTop(int newScrollTop,
          [int scrollType = ScrollType.Immediate]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).viewLayout.setScrollPosition(
        <String, Object?>{'scrollTop': newScrollTop}, scrollType);
  }

  void setScrollPosition(Map<String, Object?> position,
          [int scrollType = ScrollType.Immediate]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).viewLayout.setScrollPosition(position, scrollType);
  }

  bool hasPendingScrollAnimation() {
    final ModelData? data = _modelData;
    if (data == null) {
      return false;
    }
    return (data.viewModel as dynamic).viewLayout.hasPendingScrollAnimation()
        as bool;
  }

  Map<String, Object?>? saveViewState() {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    final Object? Function()? saveHandler = _contributionsSaveForReplay;
    final Map<String, Object?> contributionsState =
        (saveHandler != null ? saveHandler() : _contributions.saveViewState())
            as Map<String, Object?>;
    final Object? cursorState = (data.viewModel as dynamic).saveCursorState();
    final Object? viewState = (data.viewModel as dynamic).saveState();
    return <String, Object?>{
      'cursorState': cursorState,
      'viewState': viewState,
      'contributionsState': contributionsState,
    };
  }

  void restoreViewState(Map<String, Object?>? state) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    final Map<String, Object?>? codeEditorState = state;
    if (codeEditorState != null &&
        codeEditorState['cursorState'] != null &&
        codeEditorState['viewState'] != null) {
      final Object cursorState = codeEditorState['cursorState'] as Object;
      if (cursorState is List) {
        if (cursorState.isNotEmpty) {
          (data.viewModel as dynamic).restoreCursorState(cursorState);
        }
      } else {
        (data.viewModel as dynamic).restoreCursorState(<Object>[cursorState]);
      }
      final Object contributions = codeEditorState['contributionsState'] ??
          <String, Object?>{};
      final Map<String, Object?> contributionsMap =
          (contributions as Map).cast<String, Object?>();
      final void Function(Object)? restoreHandler = _contributionsRestoreForReplay;
      if (restoreHandler != null) {
        restoreHandler(contributionsMap);
      } else {
        _contributions.restoreViewState(contributionsMap);
      }
      final Object reducedState = (data.viewModel as dynamic)
          .reduceRestoreState(codeEditorState['viewState']) as Object;
      (data.view as dynamic).restoreState(reducedState);
    }
  }

  void handleInitialized() {
    final ModelData? data = _modelData;
    if (data != null) {
      (data.viewModel as dynamic).visibleLinesStabilized();
    }
  }

  void onVisible() {
    final ModelData? data = _modelData;
    if (data != null) {
      (data.view as dynamic).refreshFocusState();
    }
  }

  void onHide() {
    final ModelData? data = _modelData;
    if (data != null) {
      (data.view as dynamic).refreshFocusState();
    }
  }

  Object? getContribution(String id) {
    final Object? Function(String)? handler = _contributionsGetForReplay;
    return handler != null ? handler(id) : _contributions.get(id);
  }

  List<Object> getActions() => _actions.values.toList();

  List<Object> getSupportedActions() => getActions()
      .where((Object action) => (action as dynamic).isSupported() as bool)
      .toList();

  Object? getAction(String id) => _actions[id];

  void trigger(String? source, String handlerId, Object? payload) {
    final Object effectivePayload = payload ?? <String, Object?>{};
    try {
      _onWillTriggerEditorOperationEvent.fire(<String, Object?>{
        'source': source,
        'handlerId': handlerId,
        'payload': effectivePayload,
      });
      _beginUpdate();
      switch (handlerId) {
        case Handler.CompositionStart:
          _startComposition();
          return;
        case Handler.CompositionEnd:
          _endComposition(source);
          return;
        case Handler.Type:
          final dynamic args = effectivePayload;
          _type(source, (args['text'] as String?) ?? '');
          return;
        case Handler.ReplacePreviousChar:
          final dynamic args = effectivePayload;
          _compositionType(source, (args['text'] as String?) ?? '',
              (args['replaceCharCnt'] as int?) ?? 0, 0, 0);
          return;
        case Handler.CompositionType:
          final dynamic args = effectivePayload;
          _compositionType(
              source,
              (args['text'] as String?) ?? '',
              (args['replacePrevCharCnt'] as int?) ?? 0,
              (args['replaceNextCharCnt'] as int?) ?? 0,
              (args['positionDelta'] as int?) ?? 0);
          return;
        case Handler.Paste:
          final dynamic args = effectivePayload;
          _paste(
              source,
              (args['text'] as String?) ?? '',
              (args['pasteOnNewLine'] as bool?) ?? false,
              (args['multicursorText'] as List?)?.cast<String>(),
              args['mode'] as String?,
              (args['isBlock'] as bool?) ?? false,
              args['clipboardEvent'] as Object?);
          return;
        case Handler.Cut:
          _cut(source);
          return;
      }
      final Object? action = getAction(handlerId);
      if (action != null) {
        _runAction(action, effectivePayload);
        return;
      }
      if (_modelData == null) {
        return;
      }
      if (_triggerEditorCommand(source, handlerId, effectivePayload)) {
        return;
      }
      _triggerCommand(handlerId, effectivePayload);
    } finally {
      _endUpdate();
    }
  }

  void _runAction(Object action, Object payload) {
    final Object result = (action as dynamic).run(payload) as Object;
    if (result is Future<void>) {
      result.then<void>((void value) {}, onError: (Object error, StackTrace stack) {
        _onUnexpectedError(error);
      });
    }
  }

  void _triggerCommand(String handlerId, Object payload) {
    _executeCommand(_commandService, handlerId, payload);
  }

  void _startComposition() {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    inComposition = true;
    (data.viewModel as dynamic).startComposition();
    _onDidCompositionStart.fire(null);
  }

  void _endComposition(Object? source) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    inComposition = false;
    (data.viewModel as dynamic).endComposition(source);
    _onDidCompositionEnd.fire(null);
  }

  void _type(Object? source, String text) {
    final ModelData? data = _modelData;
    if (data == null || text.isEmpty) {
      return;
    }
    if (source == 'keyboard') {
      _onWillType.fire(text);
    }
    (data.viewModel as dynamic).type(text, source);
    if (source == 'keyboard') {
      _onDidType.fire(text);
    }
  }

  void _compositionType(Object? source, String text, int replacePrevCharCnt,
      int replaceNextCharCnt, int positionDelta) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).compositionType(
        text, replacePrevCharCnt, replaceNextCharCnt, positionDelta, source);
  }

  void _paste(Object? source, String text, bool pasteOnNewLine,
      List<String>? multicursorText, String? mode, bool isBlock,
      [Object? clipboardEvent]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    final dynamic viewModel = data.viewModel;
    final dynamic startPosition =
        viewModel.getSelection().getStartPosition();
    viewModel.paste(text, pasteOnNewLine, multicursorText, source, isBlock);
    final dynamic endPosition = viewModel.getSelection().getStartPosition();
    if (source == 'keyboard') {
      _onDidPaste.fire(<String, Object?>{
        'clipboardEvent': clipboardEvent,
        'range': Range(
            startPosition.lineNumber as int,
            startPosition.column as int,
            endPosition.lineNumber as int,
            endPosition.column as int),
        'languageId': mode,
      });
    }
  }

  void _cut(Object? source) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).cut(source);
  }

  bool _triggerEditorCommand(Object? source, String handlerId, Object payload) {
    final Object? command =
        (_getExtensions() as dynamic).getEditorCommand(handlerId);
    if (command != null) {
      final Object p = payload is Map ? Map<Object?, Object?>.from(payload) : payload;
      if (p is Map) {
        p['source'] = source;
      }
      _invokeFunction(_instantiationService, (Object accessor) {
        final Object result = (command as dynamic).runEditorCommand(
                accessor, this, p) as Object;
        if (result is Future<void>) {
          result.then<void>((void value) {},
              onError: (Object error, StackTrace stack) =>
                  _onUnexpectedError(error));
        }
        return result;
      });
      return true;
    }
    return false;
  }

  bool pushUndoStop() {
    final ModelData? data = _modelData;
    if (data == null) {
      return false;
    }
    if ((_configuration as dynamic).options.get(EditorOption.readOnly) as bool) {
      return false;
    }
    (data.model as dynamic).pushStackElement();
    return true;
  }

  bool popUndoStop() {
    final ModelData? data = _modelData;
    if (data == null) {
      return false;
    }
    if ((_configuration as dynamic).options.get(EditorOption.readOnly) as bool) {
      return false;
    }
    (data.model as dynamic).popStackElement();
    return true;
  }

  bool edit(Object edit, Object reason) {
    final List<Object?> replacements =
        (_field(edit, 'replacements', (dynamic o) => o.replacements) as List?) ??
            <Object?>[];
    return executeEdits(
      reason,
      replacements.map<Object?>((Object? r) => <String, Object?>{
            'range': _field(r, 'range', (dynamic o) => o.range),
            'text': _field(r, 'text', (dynamic o) => o.text),
          }).toList(),
      null,
    );
  }

  bool executeEdits(Object? source, List<Object?> edits,
      [Object? endCursorState]) {
    final ModelData? data = _modelData;
    if (data == null) {
      return false;
    }
    if ((_configuration as dynamic).options.get(EditorOption.readOnly) as bool) {
      return false;
    }
    final Object cursorStateComputer;
    if (endCursorState == null) {
      cursorStateComputer = () => null;
    } else if (endCursorState is List) {
      cursorStateComputer = () => endCursorState;
    } else {
      cursorStateComputer = endCursorState;
    }
    final Object? sourceStr;
    final Object reason;
    if (source is TextModelEditSource) {
      reason = source;
      sourceStr = source.metadata['source'] as String?;
    } else {
      reason = EditSources.unknown(name: source?.toString());
      sourceStr = source;
    }
    _onBeforeExecuteEdit
        .fire(<String, Object?>{'source': sourceStr});
    (data.viewModel as dynamic)
        .executeEdits(sourceStr, edits, cursorStateComputer, reason);
    return true;
  }

  void executeCommand(Object? source, Object command) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).executeCommand(command, source);
  }

  void executeCommands(Object? source, List<Object?> commands) {
    final ModelData? data = _modelData;
    if (data == null) {
      return;
    }
    (data.viewModel as dynamic).executeCommands(commands, source);
  }

  EditorDecorationsCollection createDecorationsCollection(
      [List<Object?>? decorations]) {
    return EditorDecorationsCollection(this, decorations);
  }

  dynamic changeDecorations(dynamic Function(dynamic accessor) callback) {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return (data.model as dynamic).changeDecorations(callback, _id);
  }

  List<Object?>? getLineDecorations(int lineNumber) {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    final Object options = (_configuration as dynamic).options;
    return (data.model as dynamic).getLineDecorations(
        lineNumber,
        _id,
        _filterValidationDecorations(options),
        _filterFontDecorations(options)) as List<Object?>?;
  }

  List<Object?>? getDecorationsInRange(Range range) {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    final Object options = (_configuration as dynamic).options;
    return (data.model as dynamic).getDecorationsInRange(
        range,
        _id,
        _filterValidationDecorations(options),
        _filterFontDecorations(options)) as List<Object?>?;
  }

  bool _filterValidationDecorations(Object options) =>
      (options as dynamic).get(EditorOption.renderValidationDecorations) !=
      'off';

  bool _filterFontDecorations(Object options) =>
      (options as dynamic).get(EditorOption.fontInfo) != null;

  String? getFontSizeAtPosition(IPosition position) {
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    return (data.viewModel as dynamic).getFontSizeAtPosition(position) as String?;
  }

  List<String> deltaDecorations(
      List<String> oldDecorations, List<Object?> newDecorations) {
    final ModelData? data = _modelData;
    if (data == null) {
      return <String>[];
    }
    if (oldDecorations.isEmpty && newDecorations.isEmpty) {
      return oldDecorations;
    }
    return ((data.model as dynamic).deltaDecorations(
        oldDecorations, newDecorations, _id) as List)
        .cast<String>();
  }

  void removeDecorations(List<String> decorationIds) {
    final ModelData? data = _modelData;
    if (data == null || decorationIds.isEmpty) {
      return;
    }
    (data.model as dynamic).changeDecorations((dynamic changeAccessor) {
      changeAccessor.deltaDecorations(decorationIds, <Object?>[]);
    });
  }

  List<String> setDecorationsByType(String description, String decorationTypeKey,
      List<Object?> decorationOptions) {
    final Map<String, bool> newDecorationsSubTypes = <String, bool>{};
    final Map<String, bool> oldDecorationsSubTypes =
        _decorationTypeSubtypes[decorationTypeKey] ?? <String, bool>{};
    _decorationTypeSubtypes[decorationTypeKey] = newDecorationsSubTypes;
    final List<Object?> newModelDecorations = <Object?>[];
    for (final Object? decorationOption in decorationOptions) {
      final Object? option = decorationOption;
      String typeKey = decorationTypeKey;
      final Object? renderOptions =
          _field(option, 'renderOptions', (dynamic o) => o.renderOptions);
      if (renderOptions != null) {
        final int Function(Object)? hashFactory = _hashForReplay;
        final String subType = (hashFactory != null
                ? hashFactory(renderOptions)
                : hash(renderOptions))
            .toRadixString(16);
        typeKey = decorationTypeKey + '-' + subType;
        if (!oldDecorationsSubTypes.containsKey(subType) &&
            !newDecorationsSubTypes.containsKey(subType)) {
          _registerDecorationType(
              description, typeKey, renderOptions, decorationTypeKey);
        }
        newDecorationsSubTypes[subType] = true;
      }
      final Object opts =
          _resolveDecorationOptions(typeKey, renderOptions != null);
      final Object? hoverMessage =
          _field(option, 'hoverMessage', (dynamic o) => o.hoverMessage);
      if (hoverMessage != null) {
        if (opts is Map) {
          opts['hoverMessage'] = hoverMessage;
        } else {
          (opts as dynamic).hoverMessage = hoverMessage;
        }
      }
      newModelDecorations.add(<String, Object?>{
        'range': _field(option, 'range', (dynamic o) => o.range),
        'options': opts,
      });
    }
    for (final String subType in oldDecorationsSubTypes.keys) {
      if (!newDecorationsSubTypes.containsKey(subType)) {
        _removeDecorationType(decorationTypeKey + '-' + subType);
      }
    }
    final List<String> oldDecorationsIds =
        _decorationTypeKeysToIds[decorationTypeKey] ?? <String>[];
    changeDecorations((dynamic accessor) {
      _decorationTypeKeysToIds[decorationTypeKey] =
          (accessor.deltaDecorations(oldDecorationsIds, newModelDecorations)
                  as List)
              .cast<String>();
      return null;
    });
    return _decorationTypeKeysToIds[decorationTypeKey] ?? <String>[];
  }

  void setDecorationsByTypeFast(String decorationTypeKey,
      List<IRange> ranges) {
    final Map<String, bool> oldDecorationsSubTypes =
        _decorationTypeSubtypes[decorationTypeKey] ?? <String, bool>{};
    for (final String subType in oldDecorationsSubTypes.keys) {
      _removeDecorationType(decorationTypeKey + '-' + subType);
    }
    _decorationTypeSubtypes[decorationTypeKey] = <String, bool>{};
    final Object opts = _createDynamicDecorationOptions(
        _resolveDecorationOptions(decorationTypeKey, false));
    final List<Object?> newModelDecorations =
        List<Object?>.filled(ranges.length, null);
    for (int i = 0; i < ranges.length; i++) {
      newModelDecorations[i] = <String, Object?>{
        'range': ranges[i],
        'options': opts,
      };
    }
    final List<String> oldDecorationsIds =
        _decorationTypeKeysToIds[decorationTypeKey] ?? <String>[];
    changeDecorations((dynamic accessor) {
      _decorationTypeKeysToIds[decorationTypeKey] =
          (accessor.deltaDecorations(oldDecorationsIds, newModelDecorations)
                  as List)
              .cast<String>();
      return null;
    });
  }

  Object _createDynamicDecorationOptions(Object options) {
    final Object Function(Object)? factory = _createDynamicDecorationOptionsForReplay;
    if (factory != null) {
      return factory(options);
    }
    return options;
  }


  void removeDecorationsByType(String decorationTypeKey) {
    final List<String>? oldDecorationsIds =
        _decorationTypeKeysToIds[decorationTypeKey];
    if (oldDecorationsIds != null) {
      changeDecorations((dynamic accessor) {
        accessor.deltaDecorations(oldDecorationsIds, <Object?>[]);
        return null;
      });
    }
    _decorationTypeKeysToIds.remove(decorationTypeKey);
    final Map<String, bool>? items =
        _decorationTypeSubtypes[decorationTypeKey];
    if (items != null) {
      for (final String subType in items.keys) {
        _removeDecorationType(decorationTypeKey + '-' + subType);
      }
      _decorationTypeSubtypes.remove(decorationTypeKey);
    }
  }

  Object getLayoutInfo() =>
      (_configuration as dynamic).options.get(EditorOption.layoutInfo) as Object;

  Object? createOverviewRuler(String cssClassName) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return null;
    }
    return (data.view as dynamic).createOverviewRuler(cssClassName) as Object?;
  }

  Object getContainerDomNode() => _domElement;

  Object? getDomNode() {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return null;
    }
    return (data.view as dynamic).domNode.domNode as Object?;
  }

  void delegateVerticalScrollbarPointerDown(Object browserEvent) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).delegateVerticalScrollbarPointerDown(browserEvent);
  }

  void delegateScrollFromMouseWheelEvent(Object browserEvent) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).delegateScrollFromMouseWheelEvent(browserEvent);
  }

  void layout([Object? dimension, bool postponeRendering = false]) {
    (_configuration as dynamic).observeContainer(dimension);
    if (!postponeRendering) {
      render();
    }
  }

  void focus() {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).focus();
  }

  bool hasTextFocus() {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return false;
    }
    return (data.view as dynamic).isFocused() as bool;
  }

  bool hasWidgetFocus() {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return false;
    }
    return (data.view as dynamic).isWidgetFocused() as bool;
  }

  void addContentWidget(Object widget) {
    final dynamic w = widget;
    final Map<String, Object?> widgetData = <String, Object?>{
      'widget': widget,
      'position': w.getPosition(),
    };
    if (_contentWidgets.containsKey(w.getId())) {
      _warn('Overwriting a content widget with the same id:' +
          (w.getId() as String));
    }
    _contentWidgets[w.getId() as String] = widgetData;
    final ModelData? data = _modelData;
    if (data != null && data.hasRealView) {
      (data.view as dynamic).addContentWidget(widgetData);
    }
  }

  void layoutContentWidget(Object widget) {
    final dynamic w = widget;
    final String widgetId = w.getId() as String;
    if (_contentWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _contentWidgets[widgetId]! as Map<String, Object?>;
      widgetData['position'] = w.getPosition();
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).layoutContentWidget(widgetData);
      }
    }
  }

  void removeContentWidget(Object widget) {
    final String widgetId = (widget as dynamic).getId() as String;
    if (_contentWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _contentWidgets[widgetId]! as Map<String, Object?>;
      _contentWidgets.remove(widgetId);
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).removeContentWidget(widgetData);
      }
    }
  }

  void addOverlayWidget(Object widget) {
    final dynamic w = widget;
    final Map<String, Object?> widgetData = <String, Object?>{
      'widget': widget,
      'position': w.getPosition(),
    };
    if (_overlayWidgets.containsKey(w.getId())) {
      _warn('Overwriting an overlay widget with the same id.');
    }
    _overlayWidgets[w.getId() as String] = widgetData;
    final ModelData? data = _modelData;
    if (data != null && data.hasRealView) {
      (data.view as dynamic).addOverlayWidget(widgetData);
    }
  }

  void layoutOverlayWidget(Object widget) {
    final dynamic w = widget;
    final String widgetId = w.getId() as String;
    if (_overlayWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _overlayWidgets[widgetId]! as Map<String, Object?>;
      widgetData['position'] = w.getPosition();
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).layoutOverlayWidget(widgetData);
      }
    }
  }

  void removeOverlayWidget(Object widget) {
    final String widgetId = (widget as dynamic).getId() as String;
    if (_overlayWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _overlayWidgets[widgetId]! as Map<String, Object?>;
      _overlayWidgets.remove(widgetId);
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).removeOverlayWidget(widgetData);
      }
    }
  }

  void addGlyphMarginWidget(Object widget) {
    final dynamic w = widget;
    final Map<String, Object?> widgetData = <String, Object?>{
      'widget': widget,
      'position': w.getPosition(),
    };
    if (_glyphMarginWidgets.containsKey(w.getId())) {
      _warn('Overwriting a glyph margin widget with the same id.');
    }
    _glyphMarginWidgets[w.getId() as String] = widgetData;
    final ModelData? data = _modelData;
    if (data != null && data.hasRealView) {
      (data.view as dynamic).addGlyphMarginWidget(widgetData);
    }
  }

  void layoutGlyphMarginWidget(Object widget) {
    final dynamic w = widget;
    final String widgetId = w.getId() as String;
    if (_glyphMarginWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _glyphMarginWidgets[widgetId]! as Map<String, Object?>;
      widgetData['position'] = w.getPosition();
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).layoutGlyphMarginWidget(widgetData);
      }
    }
  }

  void removeGlyphMarginWidget(Object widget) {
    final String widgetId = (widget as dynamic).getId() as String;
    if (_glyphMarginWidgets.containsKey(widgetId)) {
      final Map<String, Object?> widgetData =
          _glyphMarginWidgets[widgetId]! as Map<String, Object?>;
      _glyphMarginWidgets.remove(widgetId);
      final ModelData? data = _modelData;
      if (data != null && data.hasRealView) {
        (data.view as dynamic).removeGlyphMarginWidget(widgetData);
      }
    }
  }

  void changeViewZones(Object Function(dynamic accessor) callback) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).change(callback);
  }

  Object? getTargetAtClientPoint(int clientX, int clientY) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return null;
    }
    return (data.view as dynamic).getTargetAtClientPoint(clientX, clientY);
  }

  Map<String, Object?>? getScrolledVisiblePosition(IPosition rawPosition) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return null;
    }
    final dynamic position = (data.model as dynamic).validatePosition(rawPosition);
    final Object options = (_configuration as dynamic).options;
    final Object layoutInfo = (options as dynamic).get(EditorOption.layoutInfo) as Object;
    final int line = _field(position, 'lineNumber', (dynamic o) => o.lineNumber) as int;
    final int column = _field(position, 'column', (dynamic o) => o.column) as int;
    final IPosition pos = position is IPosition ? position : Position(line, column);
    final int top = _getVerticalOffsetForPosition(data, line, column) -
        getScrollTop();
    final int left =
        ((data.view as dynamic).getOffsetForColumn(line, column) as int) +
            (_field(layoutInfo, 'glyphMarginWidth',
                    (dynamic o) => o.glyphMarginWidth) as int) +
            (_field(layoutInfo, 'lineNumbersWidth',
                    (dynamic o) => o.lineNumbersWidth) as int) +
            (_field(layoutInfo, 'decorationsWidth',
                    (dynamic o) => o.decorationsWidth) as int) -
            getScrollLeft();
    final int height = getLineHeightForPosition(pos);
    return <String, Object?>{
      'top': top,
      'left': left,
      'height': height,
    };
  }

  int getOffsetForColumn(int lineNumber, int column) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return -1;
    }
    return (data.view as dynamic).getOffsetForColumn(lineNumber, column) as int;
  }

  int getWidthOfLine(int lineNumber) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return -1;
    }
    return (data.view as dynamic).getLineWidth(lineNumber) as int;
  }

  void resetLineWidthCaches() {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).resetLineWidthCaches();
  }

  void render([bool forceRedraw = false]) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.viewModel as dynamic).batchEvents(() {
      (data.view as dynamic).render(true, forceRedraw);
    });
  }

  void renderAsync([bool forceRedraw = false]) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.viewModel as dynamic).batchEvents(() {
      (data.view as dynamic).render(false, forceRedraw);
    });
  }

  void setAriaOptions(Object options) {
    final ModelData? data = _modelData;
    if (data == null || !data.hasRealView) {
      return;
    }
    (data.view as dynamic).setAriaOptions(options);
  }

  void applyFontInfo(Object target) {
    _applyFontInfo(target, (_configuration as dynamic).options.get(EditorOption.fontInfo));
  }

  void _applyFontInfo(Object target, Object fontInfo) {
    final void Function(Object, Object)? handler = _applyFontInfoForReplay;
    if (handler != null) {
      handler(target, fontInfo);
    }
  }


  void setBanner(Object? domNode, int domNodeHeight) {
    final dynamic element = _domElement;
    if (_bannerDomNode != null &&
        (element.contains(_bannerDomNode) as bool)) {
      (_bannerDomNode as dynamic).remove();
    }
    _bannerDomNode = domNode;
    (_configuration as dynamic).setReservedHeight(domNode != null ? domNodeHeight : 0);
    if (_bannerDomNode != null) {
      element.prepend(_bannerDomNode);
    }
  }

  void _attachModel(Object? model) {
    if (model == null) {
      _modelData = null;
      return;
    }
    final List<IDisposable> listenersToRemove = <IDisposable>[];
    final dynamic m = model;
    (_domElement as dynamic).setAttribute('data-mode-id', m.getLanguageId());
    (_configuration as dynamic).setIsDominatedByLongLines(
        m.isDominatedByLongLines());
    (_configuration as dynamic).setModelLineCount(m.getLineCount());
    final Object attachedView = m.onBeforeAttached() as Object;

    final Object viewModel = _createViewModel(
      _id,
      _configuration,
      model,
      _createDomLineBreaksComputerFactory(),
      _createMonospaceLineBreaksComputerFactory(),
      (Object window, void Function(Object) callback,
              [int priority = 0]) =>
          _scheduleAtNextAnimationFrame(window, callback, priority),
      _languageConfigurationService,
      _themeService,
      attachedView,
      <String, Object?>{
        'batchChanges': (Object Function() cb) {
          try {
            _beginUpdate();
            return cb();
          } finally {
            _endUpdate();
          }
        },
      },
    );

    listenersToRemove.add(m.onWillDispose(() => setModel(null)) as IDisposable);
    listenersToRemove.add((viewModel as dynamic).onEvent((Object e) {
      final dynamic event = e;
      switch (event.kind) {
        case OutgoingViewModelEventKindForCodeEditorWidget.ContentSizeChanged:
          _onDidContentSizeChange.fire(e);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.FocusChanged:
          _editorTextFocus.setValue(event.hasFocus as bool);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.WidgetFocusChanged:
          _editorWidgetFocus.setValue(event.hasFocus as bool);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ScrollChanged:
          _onDidScrollChange.fire(e);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ViewZonesChanged:
          _onDidChangeViewZones.fire(null);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.HiddenAreasChanged:
          _onDidChangeHiddenAreas.fire(null);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ReadOnlyEditAttempt:
          _onDidAttemptReadOnlyEdit.fire(null);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.CursorStateChanged:
          _handleCursorStateChanged(event, model);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelDecorationsChanged:
          _onDidChangeModelDecorations.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelLanguageChanged:
          (_domElement as dynamic).setAttribute('data-mode-id', m.getLanguageId());
          _onDidChangeModelLanguage.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelLanguageConfigurationChanged:
          _onDidChangeModelLanguageConfiguration.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelContentChanged:
          _onDidChangeModelContent.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelOptionsChanged:
          _onDidChangeModelOptions.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelTokensChanged:
          _onDidChangeModelTokens.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelLineHeightChanged:
          _onDidChangeLineHeight.fire(event.event);
          break;
        case OutgoingViewModelEventKindForCodeEditorWidget.ModelFontChangedEvent:
          _onDidChangeFont.fire(event.event);
          break;
      }
    }) as IDisposable);

    final Object viewUserInputEvents = _createViewUserInputEvents(viewModel);
    final List<Object?> viewAndHasRealView = createView(
      _domElement,
      getId(),
      _createCommandDelegate(),
      _configuration,
      (_themeService as dynamic).getColorTheme(),
      viewModel,
      viewUserInputEvents,
      _overflowWidgetsDomNode,
      _instantiationService,
      _userInteractionService,
    );
    final Object view = viewAndHasRealView[0] as Object;
    final bool hasRealView = viewAndHasRealView[1] as bool;
    if (hasRealView) {
      final dynamic domNode = (view as dynamic).domNode.domNode;
      (_domElement as dynamic).appendChild(domNode);
      for (final String key in _contentWidgets.keys) {
        (view as dynamic).addContentWidget(_contentWidgets[key]);
      }
      for (final String key in _overlayWidgets.keys) {
        (view as dynamic).addOverlayWidget(_overlayWidgets[key]);
      }
      for (final String key in _glyphMarginWidgets.keys) {
        (view as dynamic).addGlyphMarginWidget(_glyphMarginWidgets[key]);
      }
      (view as dynamic).render(false, true);
      domNode.setAttribute('data-uri', m.uri.toString());
      listenersToRemove.add((view as dynamic)
          .onWillCopy((Object e) => _onWillCopy.fire(e)) as IDisposable);
      listenersToRemove.add((view as dynamic)
          .onWillCut((Object e) => _onWillCut.fire(e)) as IDisposable);
      listenersToRemove.add((view as dynamic)
          .onWillPaste((Object e) => _onWillPaste.fire(e)) as IDisposable);
    }
    _modelData = ModelData(
        model, viewModel, view, hasRealView, listenersToRemove, attachedView);
  }

  void _handleCursorStateChanged(dynamic e, Object model) {
    if (e.reachedMaxCursorCount as bool) {
      final int multiCursorLimit =
          (_configuration as dynamic).options.get(EditorOption.multiCursorLimit)
              as int;
      final String message = _notificationTextFormat(
        localize(
            'cursors.maximumLinked',
            'The number of cursors has been limited to {0}. Consider using {1} for larger changes or increase the editor multi cursor limit setting.'),
        <Object?>[
          multiCursorLimit.toString(),
          _notificationTextLink(
              localize('cursors.findAndReplaceLink', 'find and replace'),
              'https://code.visualstudio.com/docs/editor/codebasics#_find-and-replace'),
        ],
      );
      final void Function(Object, int, Object, List<Object?>)? prompt =
          _promptForReplay;
      if (prompt != null) {
        prompt(_notificationService, 2, message, <Object?>[
          <String, Object?>{
            'label': 'Find and Replace',
            'run': () => _executeCommand(
                _commandService, 'editor.action.startFindReplaceAction'),
          },
          <String, Object?>{
            'label': localize('goToSetting', 'Increase Multi Cursor Limit'),
            'run': () => _executeCommand(
                _commandService,
                'workbench.action.openSettings2',
                <String, Object?>{'query': 'editor.multiCursorLimit'}),
          },
        ]);
      } else {
        (_notificationService as dynamic).prompt(2, message, <Object?>[
          <String, Object?>{
            'label': 'Find and Replace',
            'run': () => _executeCommand(
                _commandService, 'editor.action.startFindReplaceAction'),
          },
          <String, Object?>{
            'label': localize('goToSetting', 'Increase Multi Cursor Limit'),
            'run': () => _executeCommand(
                _commandService,
                'workbench.action.openSettings2',
                <String, Object?>{'query': 'editor.multiCursorLimit'}),
          },
        ]);
      }
    }
    final List<Position> positions = <Position>[];
    final List<dynamic> selections = (e.selections as List?) ?? <dynamic>[];
    for (int i = 0; i < selections.length; i++) {
      positions.add((selections[i] as dynamic).getPosition() as Position);
    }
    _onDidChangeCursorPosition.fire(<String, Object?>{
      'position': positions.isNotEmpty ? positions[0] : null,
      'secondaryPositions': positions.skip(1).toList(),
      'reason': e.reason,
      'source': e.source,
    });
    _onDidChangeCursorSelection.fire(<String, Object?>{
      'selection': selections.isNotEmpty ? selections[0] : null,
      'secondarySelections': selections.skip(1).toList(),
      'modelVersionId': e.modelVersionId,
      'oldSelections': e.oldSelections,
      'oldModelVersionId': e.oldModelVersionId,
      'source': e.source,
      'reason': e.reason,
    });
  }

  String _notificationTextFormat(String template, List<Object?> args) {
    final String Function(String, List<Object?>)? handler =
        _notificationTextFormatForReplay;
    if (handler != null) {
      return handler(template, args);
    }
    String result = template;
    for (int i = 0; i < args.length; i++) {
      result = result.replaceAll('{${i}}', args[i].toString());
    }
    return result;
  }


  String _notificationTextLink(String label, String href) {
    final String Function(String, String)? handler =
        _notificationTextLinkForReplay;
    if (handler != null) {
      return handler(label, href);
    }
    return '[$label]($href)';
  }


  /// 1:1: `protected _createConfiguration(isSimpleWidget, contextMenuId,
  /// options, accessibilityService)` — overridable (TestCodeEditor swaps in
  /// `TestConfiguration`). Falls back to the replay hook, exactly like the
  /// module-level helper it replaces.
  Object createConfiguration(
    bool isSimpleWidget,
    Object contextMenuId,
    Map<String, Object?> options,
    Object accessibilityService,
  ) =>
      _createConfigurationImpl(isSimpleWidget, contextMenuId, options,
          accessibilityService, _domElement);

  /// 1:1: `protected _createView(viewModel): [View, boolean]` — overridable
  /// (`TestCodeEditor` never creates a view). Falls back to the replay hook.
  List<Object?> createView(
    Object domElement,
    String id,
    Object commandDelegate,
    Object configuration,
    Object colorTheme,
    Object viewModel,
    Object viewUserInputEvents,
    Object? overflowWidgetsDomNode,
    Object instantiationService,
    Object userInteractionService,
  ) =>
      _createViewImpl(
        domElement,
        id,
        commandDelegate,
        configuration,
        colorTheme,
        viewModel,
        viewUserInputEvents,
        overflowWidgetsDomNode,
        instantiationService,
        userInteractionService,
      );

  Object _createDomLineBreaksComputerFactory() {
    final Object Function(Object)? factory = _domLineBreaksForReplay;
    if (factory != null) {
      return factory(_getWindow(_domElement));
    }
    return <String, Object>{'kind': 'domLineBreaksComputerFactory'};
  }


  Object _createMonospaceLineBreaksComputerFactory() {
    final Object Function(Object)? factory = _monospaceLineBreaksForReplay;
    if (factory != null) {
      return factory((_configuration as dynamic).options);
    }
    return <String, Object>{'kind': 'monospaceLineBreaksComputerFactory'};
  }


  Object _createViewUserInputEvents(Object viewModel) {
    final Object Function(Object)? factory = _viewUserInputEventsForReplay;
    if (factory != null) {
      return factory((viewModel as dynamic).coordinatesConverter);
    }
    return _ViewUserInputEventsCarrier();
  }


  Object _createCommandDelegate() {
    final Object Function(CodeEditorWidget)? factory = _commandDelegateForReplay;
    if (factory != null) {
      return factory(this);
    }
    final Map<String, Object?> delegate = <String, Object?>{
      'paste': (String text, bool pasteOnNewLine, List<String>? multicursorText,
              String? mode, bool isBlock) =>
          isSimpleWidget
              ? _paste('keyboard', text, pasteOnNewLine, multicursorText, mode,
                  isBlock)
              : _executeCommand(
                  _commandService,
                  Handler.Paste,
                  <String, Object?>{
                    'text': text,
                    'pasteOnNewLine': pasteOnNewLine,
                    'multicursorText': multicursorText,
                    'mode': mode,
                    'isBlock': isBlock,
                  }),
      'type': (String text) => isSimpleWidget
          ? _type('keyboard', text)
          : _executeCommand(_commandService, Handler.Type, <String, Object?>{
              'text': text
            }),
      'compositionType': (String text, int replacePrevCharCnt,
              int replaceNextCharCnt, int positionDelta) {
        if (isSimpleWidget) {
          _compositionType('keyboard', text, replacePrevCharCnt,
              replaceNextCharCnt, positionDelta);
        } else if (replaceNextCharCnt != 0 || positionDelta != 0) {
          _executeCommand(
              _commandService,
              Handler.CompositionType,
              <String, Object?>{
                'text': text,
                'replacePrevCharCnt': replacePrevCharCnt,
                'replaceNextCharCnt': replaceNextCharCnt,
                'positionDelta': positionDelta,
              });
        } else {
          _executeCommand(
              _commandService,
              Handler.ReplacePreviousChar,
              <String, Object?>{
                'text': text,
                'replaceCharCnt': replacePrevCharCnt,
              });
        }
      },
      'startComposition': () => isSimpleWidget
          ? _startComposition()
          : _executeCommand(
              _commandService, Handler.CompositionStart, <String, Object?>{}),
      'endComposition': () => isSimpleWidget
          ? _endComposition('keyboard')
          : _executeCommand(
              _commandService, Handler.CompositionEnd, <String, Object?>{}),
      'cut': () => isSimpleWidget
          ? _cut('keyboard')
          : _executeCommand(_commandService, Handler.Cut, <String, Object?>{}),
    };
    return delegate;
  }


  void showDropIndicatorAt(Position position) {
    final List<Object?> newDecorations = <Object?>[
      <String, Object?>{
        'range': Range(position.lineNumber, position.column, position.lineNumber,
            position.column),
        'options': _dropIntoDecorationOptions,
      },
    ];
    _dropIntoEditorDecorations.set(newDecorations);
    revealPosition(position, ScrollType.Immediate);
  }

  void removeDropIndicator() {
    _dropIntoEditorDecorations.clear();
  }

  void setContextValue(String key, Object? value) {
    _contextKeyService.createKey(key, value);
  }

  void _beginUpdate() {
    _updateCounter++;
    if (_updateCounter == 1) {
      _onBeginUpdate.fire(null);
    }
  }

  void _endUpdate() {
    _updateCounter--;
    if (_updateCounter == 0) {
      _onEndUpdate.fire(null);
    }
  }

  Object? _detachModel() {
    _contributionsDisposable?.dispose();
    _contributionsDisposable = null;
    final ModelData? data = _modelData;
    if (data == null) {
      return null;
    }
    final Object model = data.model as Object;
    final Object? removeDomNode = data.hasRealView
        ? (data.view as dynamic).domNode.domNode as Object
        : null;
    data.dispose();
    _modelData = null;
    final dynamic element = _domElement;
    element.removeAttribute('data-mode-id');
    if (removeDomNode != null && (element.contains(removeDomNode) as bool)) {
      (removeDomNode as dynamic).remove();
    }
    if (_bannerDomNode != null &&
        (element.contains(_bannerDomNode) as bool)) {
      (_bannerDomNode as dynamic).remove();
    }
    return model;
  }

  void _postDetachModelCleanup(Object? detachedModel) {
    if (detachedModel != null) {
      (detachedModel as dynamic).removeAllDecorationsWithOwnerId(_id);
    }
  }

  void _registerDecorationType(String description, String key, Object options,
      [String? parentTypeKey]) {
    (_codeEditorService as dynamic)
        .registerDecorationType(description, key, options, parentTypeKey, this);
  }

  void _removeDecorationType(String key) {
    (_codeEditorService as dynamic).removeDecorationType(key);
  }

  Object _resolveDecorationOptions(String typeKey, bool writable) =>
      (_codeEditorService as dynamic)
          .resolveDecorationOptions(typeKey, writable) as Object;

  Object? getTelemetryData() => _telemetryData;

  bool hasModel() => _modelData != null;

  void fireWillTypeForReplay(String text) => _onWillType.fire(text);

  void fireDidTypeForReplay(String text) => _onDidType.fire(text);
}

/// 1:1: `const enum OutgoingViewModelEventKind` (used by the event switch).
class OutgoingViewModelEventKindForCodeEditorWidget {
  static const int ContentSizeChanged = 0;
  static const int FocusChanged = 1;
  static const int WidgetFocusChanged = 2;
  static const int ScrollChanged = 3;
  static const int ViewZonesChanged = 4;
  static const int HiddenAreasChanged = 5;
  static const int ReadOnlyEditAttempt = 6;
  static const int CursorStateChanged = 7;
  static const int ModelDecorationsChanged = 8;
  static const int ModelLanguageChanged = 9;
  static const int ModelLanguageConfigurationChanged = 10;
  static const int ModelContentChanged = 11;
  static const int ModelOptionsChanged = 12;
  static const int ModelTokensChanged = 13;
  static const int ModelLineHeightChanged = 14;
  static const int ModelFontChangedEvent = 15;

  const OutgoingViewModelEventKindForCodeEditorWidget._();
}

/// 1:1: `InternalEditorAction` carrier for editor actions.
class _InternalEditorActionForCodeEditorWidget {
  _InternalEditorActionForCodeEditorWidget(
    this.id,
    this.label,
    this.alias,
    this._precondition,
    this._contextKeyService,
    this._run,
  );

  final String id;
  final String label;
  final String alias;
  final ContextKeyExpression? _precondition;
  final IContextKeyServiceType _contextKeyService;
  final Future<void> Function(Object? args) _run;

  bool isSupported() =>
      _contextKeyService.contextMatchesRules(_precondition);

  Future<void> run(Object? args) async {
    if (!isSupported()) {
      return;
    }
    await _run(args);
  }
}

class _ViewUserInputEventsCarrier {}

/// Adapt CodeEditorWidget to the contributions carrier (whose `getDomNode`
/// is non-nullable) without changing the public `getDomNode` semantics.
class _ContributionsEditorAdapter
    implements ICodeEditorForCodeEditorContributions {
  _ContributionsEditorAdapter(this._editor);

  final CodeEditorWidget _editor;

  @override
  Object getDomNode() => _editor.getDomNode() ?? _editor.getContainerDomNode();
}

final Object _extensionsCarrier = <String, Object>{};

/// 1:1: `CodeEditorWidget.dropIntoEditorDecorationOptions`.
final Object _dropIntoDecorationOptions = <String, Object?>{
  'description': 'workbench-dnd-target',
  'className': 'dnd-target',
};

// --- SVG data URI helpers ---------------------------------------------------

final String squigglyStart = Uri.encodeComponent(
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 6 3' enable-background='new 0 0 6 3' height='3' width='6'><g fill='");
final String squigglyEnd = Uri.encodeComponent(
    "'><polygon points='5.5,0 2.5,3 1.1,3 4.1,0'/><polygon points='4,0 6,2 6,0.6 5.4,0'/><polygon points='0,2 1,3 2.4,3 0,0.6'/></g></svg>");

String getSquigglySVGData(Color color) =>
    squigglyStart + Uri.encodeComponent(color.toString()) + squigglyEnd;

final String dotdotdotStart = Uri.encodeComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" height="3" width="12"><g fill="');
final String dotdotdotEnd = Uri.encodeComponent(
    '"><circle cx="1" cy="1" r="1"/><circle cx="5" cy="1" r="1"/><circle cx="9" cy="1" r="1"/></g></svg>');

String getDotDotDotSVGData(Color color) =>
    dotdotdotStart + Uri.encodeComponent(color.toString()) + dotdotdotEnd;

/// 1:1: `registerThemingParticipant((theme, collector) => { ... })`.
Object? _registerCodeEditorWidgetThemingParticipant() {
  void participant(Object theme, Object collector) {
    final dynamic t = theme;
    final dynamic c = collector;
    final Color? errorForeground = t.getColor('editorError.foreground') as Color?;
    if (errorForeground != null) {
      c.addRule(
          '.monaco-editor .squiggly-error { background: url("data:image/svg+xml,${getSquigglySVGData(errorForeground)}") repeat-x bottom left; }');
      c.addRule(
          ':root { --monaco-editor-error-decoration: url("data:image/svg+xml,${getSquigglySVGData(errorForeground)}"); }');
    }
    final Color? warningForeground =
        t.getColor('editorWarning.foreground') as Color?;
    if (warningForeground != null) {
      c.addRule(
          '.monaco-editor .squiggly-warning { background: url("data:image/svg+xml,${getSquigglySVGData(warningForeground)}") repeat-x bottom left; }');
      c.addRule(
          ':root { --monaco-editor-warning-decoration: url("data:image/svg+xml,${getSquigglySVGData(warningForeground)}"); }');
    }
    final Color? infoForeground = t.getColor('editorInfo.foreground') as Color?;
    if (infoForeground != null) {
      c.addRule(
          '.monaco-editor .squiggly-info { background: url("data:image/svg+xml,${getSquigglySVGData(infoForeground)}") repeat-x bottom left; }');
      c.addRule(
          ':root { --monaco-editor-info-decoration: url("data:image/svg+xml,${getSquigglySVGData(infoForeground)}"); }');
    }
    final Color? hintForeground = t.getColor('editorHint.foreground') as Color?;
    if (hintForeground != null) {
      c.addRule(
          '.monaco-editor .squiggly-hint { background: url("data:image/svg+xml,${getDotDotDotSVGData(hintForeground)}") no-repeat bottom left; }');
      c.addRule(
          ':root { --monaco-editor-hint-decoration: url("data:image/svg+xml,${getDotDotDotSVGData(hintForeground)}"); }');
    }
    final Color? unnecessaryForeground =
        t.getColor('editorUnnecessaryCode.opacity') as Color?;
    if (unnecessaryForeground != null) {
      final num alpha = unnecessaryForeground.rgba.a;
      c.addRule(
          '.monaco-editor.showUnused .squiggly-inline-unnecessary { opacity: $alpha; }');
      c.addRule(
          ':root { --monaco-editor-unnecessary-decoration-opacity: $alpha; }');
    }
  }

  final void Function(void Function(Object, Object))? handler =
      _themingParticipantForReplay;
  if (handler != null) {
    handler(participant);
    return null;
  }
  registerThemingParticipant((theme, collector, environment) =>
      participant(theme, collector));
  return null;
}

final Object? _themingRegistration = _registerCodeEditorWidgetThemingParticipant();

Object? get codeEditorWidgetThemingRegistration => _themingRegistration;
