// P3 acceptance — the widget really drives a `FlutterView`.
//
// The spike (`flutter_view_spike_test.dart`) proved the `hasRealView == false`
// escape hatch works. This test takes the harder path: it hands
// `CodeEditorWidget` a **production `FlutterView`** and asserts the widget
// actually appends the DOM node, forwards widget registrations, and calls
// `render` — i.e. the real integration, not the bypass.
//
// Everything else (services, extensions, configuration, view model) reuses the
// same seams the spike established, because those are still test-only in this
// codebase.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/dom.dart'
    show DomElement;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/config/editor_configuration.dart'
    show
        EditorConfiguration,
        EditorOptionsByName,
        IEditorConstructionOptions;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_contributions.dart'
    show IEditorContributionDescriptionForCodeEditor;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show LanguageConfigurationService, LanguageServiceForConfig;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/actions/common/actions.dart'
    show MenuId;
import 'package:semi_design_flutter/src/monaco/platform/accessibility/test/common/test_accessibility_service.dart'
    show TestAccessibilityService;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show
        ContextKeyExpression,
        IContext,
        IContextKey,
        IContextKeyServiceTarget,
        IContextKeyServiceType,
        IScopedContextKeyService;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/descriptors.dart'
    show SyncDescriptor0;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/service_collection.dart'
    show ServiceCollection;
import 'package:semi_design_flutter/src/monaco/platform/theme/test/common/test_theme_service.dart'
    show TestThemeService;
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_impl.dart'
    show ViewModel;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

IDisposable _never(dynamic l, [dynamic a, dynamic b]) => _Noop();

Event<Object?> get _neverEvent => _never;

class _Noop implements IDisposable {
  @override
  void dispose() {}
}

/// Context key service the widget needs; the scoped variant is what it stores.
class _ContextKeyService implements IScopedContextKeyService {
  @override
  Object get onDidChangeContext => _neverEvent;
  @override
  void bufferChangeEvents(void Function() callback) {}
  @override
  IContextKey<T> createKey<T>(String key, T? defaultValue) => _ContextKey<T>();
  @override
  bool contextMatchesRules(ContextKeyExpression? rules) => true;
  @override
  T? getContextKeyValue<T>(String key) => null;
  @override
  IScopedContextKeyService createScoped(IContextKeyServiceTarget target) =>
      this;
  @override
  IContextKeyServiceType createOverlay(Iterable<List<Object?>> overlay) => this;
  @override
  IContext? getContext(IContextKeyServiceTarget? target) => null;
  @override
  void updateParent(IContextKeyServiceType parent) {}
  @override
  void dispose() {}
}

class _ContextKey<T> implements IContextKey<T> {
  T? _value;
  @override
  void set(T? value) => _value = value;
  @override
  void reset() => _value = null;
  @override
  T? get_() => _value;
}

class _CodeEditorService {
  final List<Object?> editors = <Object?>[];
  void willCreateCodeEditor() {}
  void addCodeEditor(Object? e) => editors.add(e);
  void removeCodeEditor(Object? e) => editors.remove(e);
  Object? getFocusedCodeEditor() => null;
  Object? getActiveCodeEditor() => null;
  void setActiveCodeEditor(Object? e) {}
  Event<Object?> get onCodeEditorAdd => _neverEvent;
  Event<Object?> get onCodeEditorRemove => _neverEvent;
}

class _CommandService {
  Object? executeCommand(String id, [Object? payload]) => null;
}

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
}

class _LangFeatures {
  final _Registry _r = _Registry();
  _Registry get completionProvider => _r;
  _Registry get codeActionProvider => _r;
  _Registry get codeLensProvider => _r;
  _Registry get definitionProvider => _r;
  _Registry get declarationProvider => _r;
  _Registry get implementationProvider => _r;
  _Registry get typeDefinitionProvider => _r;
  _Registry get hoverProvider => _r;
  _Registry get documentHighlightProvider => _r;
  _Registry get documentSymbolProvider => _r;
  _Registry get referenceProvider => _r;
  _Registry get renameProvider => _r;
  _Registry get documentFormattingEditProvider => _r;
  _Registry get documentRangeFormattingEditProvider => _r;
  _Registry get signatureHelpProvider => _r;
  _Registry get inlayHintsProvider => _r;
  _Registry get linksProvider => _r;
  _Registry get colorProvider => _r;
  _Registry get foldingRangeProvider => _r;
  _Registry get selectionRangeProvider => _r;
  _Registry get semanticTokensProvider => _r;
  _Registry get documentOnDropEditProvider => _r;
}

class _Registry {
  IDisposable register(Object? selector, Object? provider) => _Noop();
  Event<Object?> get onDidChange => _neverEvent;
}

class _UserInteractionService {
  Object? get mouseGesture => null;
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  Object? createInstanceFromDescriptor(SyncDescriptor0 descriptor) => null;
  @override
  Object? createInstance(Object ctor, List<Object?> args) => null;
  @override
  Object? invokeFunction(Object fn, List<Object?> args) => null;
  @override
  IInstantiationServiceType createChild(ServiceCollection services,
          [DisposableStore? store]) =>
      this;
  @override
  void dispose() {}
}

class _Extensions {
  List<Object> getEditorContributions() => <Object>[];
  List<Object> getEditorActions() => <Object>[];
  List<Object> getEditorCommandLineActions() => <Object>[];
}

class _WidgetOptions implements ICodeEditorWidgetOptionsForCodeEditorWidget {
  @override
  List<IEditorContributionDescriptionForCodeEditor>? get contributions =>
      <IEditorContributionDescriptionForCodeEditor>[];
  @override
  bool? get isSimpleWidget => null;
  @override
  Object? get telemetryData => null;
  @override
  Object? get contextMenuId => null;
  @override
  Map<String, Object?>? get contextKeyValues => null;
}

class _NoopConfig {
  IDisposable onDidChangeConfiguration(void Function(Object) l) => _never(l);
  Object? getValue(String key, Map<String, Object?> o) => null;
  Object? inspect(String key, Map<String, Object?> o) => null;
}

class _NoopLangForConfig implements LanguageServiceForConfig {
  @override
  bool isRegisteredLanguageId(String id) => true;
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'plaintext';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation i) => null;
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _never;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _never;
  @override
  Event<void> get onDidChange => _never;
  @override
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
}

class _DialogSvc {
  Future<Map<String, Object?>> confirm(Object? o) async =>
      <String, Object?>{'confirmed': true};
}

class _NotifSvc {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

class _InstSvc implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  group('P3 real view — CodeEditorWidget drives a FlutterView', () {
    test('hasRealView=true appends the dom node and calls render', () {
      FlutterView? captured;

      configureCodeEditorWidgetExtensionsRegistryForReplay(() => _Extensions());
      configureCodeEditorWidgetCreateScopedForReplay(
          (Object service, Object element) => service);
      configureCodeEditorWidgetCreateChildForReplay(
          (Object service, Object scoped) => service);
      configureCodeEditorWidgetConfigurationForReplay(
        (bool isSimpleWidget, Object menuId, Map<String, Object?> options,
            Object accessibility) {
          final IEditorConstructionOptions carrier =
              IEditorConstructionOptions();
          final Map<String, Object?> withFonts = <String, Object?>{
            'fontFamily': 'monospace',
            'fontWeight': 'normal',
            'fontSize': 13,
            'fontLigatures': 'normal',
            'fontVariations': 'normal',
            'lineHeight': 19,
            'letterSpacing': 0,
            ...options,
          };
          for (final MapEntry<String, Object?> e in withFonts.entries) {
            carrier.write(e.key, e.value);
          }
          return EditorConfiguration(
              false, MenuId.EditorContext, carrier, null,
              TestAccessibilityService());
        },
      );
      configureCodeEditorWidgetViewForReplay(
        (Object domElement, String id, Object commandDelegate,
            Object configuration, Object colorTheme, Object viewModel,
            Object viewUserInputEvents, Object? overflowWidgetsDomNode,
            Object instantiationService, Object userInteractionService) {
          captured = FlutterView();
          // hasRealView = TRUE: the widget must drive the view.
          return <Object?>[captured!, true];
        },
      );
      configureCodeEditorWidgetViewModelForReplay(
        (int id, Object configuration, Object model, Object domFactory,
            Object monoFactory, Object schedule, Object languageConfiguration,
            Object theme, Object attachedView, Map<String, Object?> options) {
          return _buildViewModel(id, configuration, model, schedule,
              languageConfiguration, theme, attachedView, options);
        },
      );

      final DomElement container = DomElement('div');
      final TextModel model = TextModel(
        'hello\nworld',
        'plaintext',
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService: UndoRedoService(_DialogSvc(), _NotifSvc()),
        languageService: _LanguageService(),
        languageConfigurationService: LanguageConfigurationService(
            _NoopConfig(), _NoopLangForConfig()),
        instantiationService: _InstSvc(),
      );

      final CodeEditorWidget widget = CodeEditorWidget(
        container,
        <String, Object?>{'lineNumbers': 'on'},
        _WidgetOptions(),
        instantiationService: _InstantiationService(),
        codeEditorService: _CodeEditorService(),
        commandService: _CommandService(),
        contextKeyService: _ContextKeyService(),
        themeService: TestThemeService(),
        notificationService: _NotificationService(),
        accessibilityService: TestAccessibilityService(),
        languageConfigurationService: LanguageConfigurationService(
            _NoopConfig(), _NoopLangForConfig()),
        languageFeaturesService: _LangFeatures(),
        userInteractionService: _UserInteractionService(),
      );

      widget.setModel(model);

      expect(captured, isNotNull, reason: 'view factory ran');
      // The widget appended the view's DOM node into the container.
      expect(container.childNodes, contains(captured!.domNode.domNode),
          reason: 'hasRealView=true must append the view element');
      // ...and asked for at least one render.
      expect(captured!.renderCount, greaterThan(0),
          reason: 'the widget must drive the view, not bypass it');
      // ...and tagged the node with the model URI.
      expect(captured!.domNode.domNode.getAttribute('data-uri'), isNotNull);

      widget.dispose();
    });

    test('the view node carries the editor class', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);
      expect(view.domNode.domNode.className, contains('editor'));
    });
  });
}

/// Builds the real ported `ViewModel` (same shape as the spike).
Object _buildViewModel(
  int id,
  Object configuration,
  Object model,
  Object schedule,
  Object languageConfiguration,
  Object theme,
  Object attachedView,
  Map<String, Object?> options,
) {
  return ViewModel(
    id,
    configuration as dynamic,
    model,
    _NoBreaksFactory(),
    _NoBreaksFactory(),
    (void Function() cb) {
      cb();
      return _Noop();
    },
    languageConfiguration as dynamic,
    theme as dynamic,
    attachedView,
    options,
  );
}

class _NoBreaksFactory implements ILineBreaksComputerFactory {
  @override
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context,
    FontInfo fontInfo,
    int tabSize,
    int wrappingColumn,
    int wrappingIndent,
    String wordBreak,
    bool wrapOnEscapedLineFeeds,
    bool useTwoCellFullwidthCharacters,
  ) =>
      _NoBreaksComputer();
}

class _NoBreaksComputer implements ILineBreaksComputer {
  final List<int> _requests = <int>[];
  @override
  void addRequest(
      int lineNumber, ModelLineProjectionData? previousLineBreakData) {
    _requests.add(lineNumber);
  }

  @override
  List<ModelLineProjectionData?> finalize() =>
      List<ModelLineProjectionData?>.filled(_requests.length, null);
}
