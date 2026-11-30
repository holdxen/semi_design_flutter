// SPIKE (docs/monaco_flutter_引擎接管方案.md §9) — RESULT: PASSED.
//
// Can a Flutter view drive the ported `CodeEditorWidget` without porting
// `view.ts`? Yes: with `viewAndHasRealView[1] == false` the widget skips every
// DOM call, constructs a real `ViewModel`, and stays live through edits.
//
// The five defects this spike surfaced are listed in §9.1 of the plan doc:
//   1. `editor_options.dart` — the option registry is a module-load side effect
//      in TS; `static final` is lazy in Dart, so the registry was empty.
//      Fixed with `ensureEditorOptionsRegistered()`.
//   2. `contextkey.dart` — `IScopedContextKeyService` lost `IDisposable`.
//   3. `instantiation.dart` — `IInstantiationServiceType` lost `IDisposable`.
//   4. `abstract_syntax_token_backend.dart` — `setVisibleLines` modelled a TS
//      structural type with a Dart record; callers pass `List<Range>`.
//   5. `editor_configuration.dart` — sparse-array reads threw `RangeError`
//      where JS yields `undefined`.
//
// Keep this file as the executable specification of the headless contract: a
// production `FlutterView` must satisfy exactly the members used here.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show
        ContextKeyExpression,
        IContext,
        IContextKey,
        IContextKeyServiceTarget,
        IContextKeyServiceType,
        IScopedContextKeyService;
import 'package:semi_design_flutter/src/monaco/editor/browser/config/editor_configuration.dart'
    show
        EditorConfiguration,
        EditorOptionsByName,
        IEditorConstructionOptions;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_contributions.dart'
    show IEditorContributionDescriptionForCodeEditor;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IIdentifiedSingleEditOperation, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_impl.dart'
    show ViewModel;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    as lcr;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/descriptors.dart'
    show SyncDescriptor0;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/service_collection.dart'
    show ServiceCollection;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/platform/actions/common/actions.dart'
    show MenuId;
import 'package:semi_design_flutter/src/monaco/platform/accessibility/test/common/test_accessibility_service.dart'
    show TestAccessibilityService;
import 'package:semi_design_flutter/src/monaco/platform/theme/test/common/test_theme_service.dart'
    show TestThemeService;

// ---------------------------------------------------------------------------
// Headless view: the only members the widget touches when hasRealView == false
// are none — but the widget stores the object in ModelData and the Flutter
// layer will later query `domNode` / `render`. Keep them so the spike doubles
// as the shape reference for a production FlutterView.
// ---------------------------------------------------------------------------

class _FakeStyle {
  final Map<String, String> properties = <String, String>{};

  void setProperty(String name, String value) => properties[name] = value;
  String? getProperty(String name) => properties[name];
  void removeProperty(String name) => properties.remove(name);
}

class _FakeDomNode {
  final Map<String, String> attributes = <String, String>{};
  final List<Object?> children = <Object?>[];
  final _FakeStyle style = _FakeStyle();
  String className = '';
  String textContent = '';

  void setAttribute(String name, String value) => attributes[name] = value;
  String? getAttribute(String name) => attributes[name];
  void removeAttribute(String name) => attributes.remove(name);
  bool hasAttribute(String name) => attributes.containsKey(name);
  void appendChild(Object? child) => children.add(child);
  void removeChild(Object? child) => children.remove(child);
  void remove() {}
  Object? querySelector(String selector) => null;
  Object? querySelectorAll(String selector) => <Object?>[];
}

class HeadlessFlutterView {
  HeadlessFlutterView(this._onInvalidate);

  final void Function() _onInvalidate;

  final _FakeDomNode _domNode = _FakeDomNode();
  _FakeDomNode get domNode => _domNode;

  int renderCount = 0;
  int layoutCount = 0;
  final List<Object?> contentWidgets = <Object?>[];
  final List<Object?> overlayWidgets = <Object?>[];

  void render([bool _now = false, bool _atTop = false]) {
    renderCount++;
    _onInvalidate();
  }

  void layout([Object? _dimension]) {
    layoutCount++;
    _onInvalidate();
  }

  bool isFocused() => false;
  bool isWidgetFocused() => false;
  void focus() {}
  void addContentWidget(Object? w) => contentWidgets.add(w);
  void addOverlayWidget(Object? w) => overlayWidgets.add(w);
  void addGlyphMarginWidget(Object? w) {}
  void removeContentWidget(Object? w) => contentWidgets.remove(w);
  void removeOverlayWidget(Object? w) => overlayWidgets.remove(w);
  Event<Object?> get onWillCopy => _never;
  Event<Object?> get onWillCut => _never;
  Event<Object?> get onWillPaste => _never;
}

IDisposable _neverEvent(dynamic l, [dynamic a, dynamic b]) => _Noop();
Event<Object?> get _never => _neverEvent;

/// `EditorExtensionsRegistry` stands in for the global contribution/action
/// registries: the spike registers none.
class _Extensions {
  List<Object> getEditorContributions() => <Object>[];
  List<Object> getEditorActions() => <Object>[];
  List<Object> getEditorCommandLineActions() => <Object>[];
}

class _Noop implements IDisposable {
  @override
  void dispose() {}
}

// ---------------------------------------------------------------------------
// Minimal service stubs: only what CodeEditorWidget reads during construction.
// ---------------------------------------------------------------------------

class _CodeEditorService {
  final List<Object?> editors = <Object?>[];
  void willCreateCodeEditor() {}
  void addCodeEditor(Object? editor) => editors.add(editor);
  void removeCodeEditor(Object? editor) => editors.remove(editor);
  Object? getFocusedCodeEditor() => null;
  Object? getActiveCodeEditor() => null;
  void setActiveCodeEditor(Object? editor) {}
  Event<Object?> get onCodeEditorAdd => _never;
  Event<Object?> get onCodeEditorRemove => _never;
}

class _CommandService {
  Object? executeCommand(String id, [Object? payload]) => null;
}

class _ContextKeyService implements IScopedContextKeyService {
  @override
  Object get onDidChangeContext => _never;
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
  IContextKeyServiceType createOverlay(Iterable<List<Object?>> overlay) =>
      this;
  @override
  IContext? getContext(IContextKeyServiceTarget? target) => null;
  @override
  void updateParent(IContextKeyServiceType parentContextKeyService) {}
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

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
}

/// The real ported service: `ViewModel` and the language configuration paths
/// call `getLanguageConfiguration`, which needs a registry-backed
/// implementation (the abstraction is `ILanguageConfigurationServiceForRegistry`,
/// so a hand-rolled stub cannot satisfy it without re-implementing computeConfig).
class _LanguageConfigurationService
    extends lcr.LanguageConfigurationService {
  _LanguageConfigurationService()
      : super(_NoopConfigurationService(), _NoopLanguageServiceForConfig());
}

class _NoopConfigurationService {
  /// Returns the subscription handle (an `IDisposable`), not the event: the
  /// caller passes it straight to `register(...)`.
  IDisposable onDidChangeConfiguration(void Function(Object) listener) =>
      _never(listener);
  Object? getValue(String key, Map<String, Object?> overrides) => null;
  Object? inspect(String key, Map<String, Object?> overrides) => null;
}

class _NoopLanguageServiceForConfig
    implements lcr.LanguageServiceForConfig {
  @override
  bool isRegisteredLanguageId(String languageId) => true;
}

class _Registry {
  IDisposable register(Object? selector, Object? provider) => _Noop();
  Event<Object?> get onDidChange => _never;
}

/// `ILanguageFeatureDebouncer`-free registry carrier: the widget reads the
/// language feature registries by name, so one object with `onDidChange` and
/// `register` covers every provider slot.
class _LanguageFeaturesService {
  final _Registry _registry = _Registry();

  _Registry get completionProvider => _registry;
  _Registry get codeActionProvider => _registry;
  _Registry get codeLensProvider => _registry;
  _Registry get definitionProvider => _registry;
  _Registry get declarationProvider => _registry;
  _Registry get implementationProvider => _registry;
  _Registry get typeDefinitionProvider => _registry;
  _Registry get hoverProvider => _registry;
  _Registry get documentHighlightProvider => _registry;
  _Registry get documentSymbolProvider => _registry;
  _Registry get referenceProvider => _registry;
  _Registry get renameProvider => _registry;
  _Registry get documentFormattingEditProvider => _registry;
  _Registry get documentRangeFormattingEditProvider => _registry;
  _Registry get signatureHelpProvider => _registry;
  _Registry get inlayHintsProvider => _registry;
  _Registry get linksProvider => _registry;
  _Registry get colorProvider => _registry;
  _Registry get foldingRangeProvider => _registry;
  _Registry get selectionRangeProvider => _registry;
  _Registry get semanticTokensProvider => _registry;
  _Registry get documentOnDropEditProvider => _registry;
}

class _UserInteractionService {
  Object? get mouseGesture => null;
}

/// Minimal `IInstantiationService` — the widget only needs `createChild` to
/// succeed (a child of this service) during construction; no contribution runs
/// in the spike.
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

void main() {
  group('SPIKE: CodeEditorWidget driven by a headless Flutter view', () {
    test('constructs, attaches a model, exposes a live ViewModel', () {
      EditorConfiguration? config;
      HeadlessFlutterView? capturedView;

      configureCodeEditorWidgetConfigurationForReplay(
        (bool isSimpleWidget, Object menuId, Map<String, Object?> options,
            Object accessibility) {
          final IEditorConstructionOptions carrier =
              IEditorConstructionOptions();
          // The spike must supply the font options: the real host measures
          // text and therefore always provides them.
          final Map<String, Object?> withFonts = <String, Object?>{
            'fontFamily': 'monospace',
            'fontWeight': 'normal',
            'fontSize': 13,
            // These two are `string | boolean` upstream; the font builder
            // reads them as strings, so the host supplies the string form.
            'fontLigatures': 'normal',
            'fontVariations': 'normal',
            'lineHeight': 19,
            'letterSpacing': 0,
            'tabSize': 4,
            ...options,
          };
          for (final MapEntry<String, Object?> e in withFonts.entries) {
            carrier.write(e.key, e.value);
          }
          config = EditorConfiguration(
            false,
            MenuId.EditorContext,
            carrier,
            null,
            TestAccessibilityService(),
          );
          return config!;
        },
      );
      configureCodeEditorWidgetExtensionsRegistryForReplay(() => _Extensions());
      configureCodeEditorWidgetCreateScopedForReplay(
          (Object service, Object element) => service);
      configureCodeEditorWidgetCreateChildForReplay(
          (Object service, Object scoped) => service);
      configureCodeEditorWidgetViewForReplay(
        (Object domElement, String id, Object commandDelegate,
            Object configuration, Object colorTheme, Object viewModel,
            Object viewUserInputEvents, Object? overflowWidgetsDomNode,
            Object instantiationService, Object userInteractionService) {
          capturedView = HeadlessFlutterView(() {});
          // hasRealView = false: the widget skips every DOM call.
          return <Object?>[capturedView!, false];
        },
      );
      configureCodeEditorWidgetViewModelForReplay(
        (int id, Object configuration, Object model, Object domFactory,
            Object monoFactory, Object schedule, Object languageConfiguration,
            Object theme, Object attachedView, Map<String, Object?> options) {
          // Hand back the REAL ported ViewModel so the spike proves the data
          // path, not just the plumbing.
          return _RealViewModelFactory.build(
            editorId: id,
            configuration: configuration,
            model: model,
            scheduleAtNextAnimationFrame: schedule,
            languageConfigurationService: languageConfiguration,
            themeService: theme,
            attachedView: attachedView,
            transactionalTarget: options,
          );
        },
      );

      final TextModel model = TextModel(
        'hello\nworld',
        'plaintext',
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService: UndoRedoService(_DialogSvc(), _NotifSvc()),
        languageService: _LangSvc(),
        languageConfigurationService: _LangConfigSvc(),
        instantiationService: _InstSvc(),
      );
      final CodeEditorWidget widget = CodeEditorWidget(
        _FakeDomNode(),
        <String, Object?>{'lineNumbers': 'on'},
        _WidgetOptions(),
        instantiationService: _InstantiationService(),
        codeEditorService: _CodeEditorService(),
        commandService: _CommandService(),
        contextKeyService: _ContextKeyService(),
        themeService: TestThemeService(),
        notificationService: _NotificationService(),
        accessibilityService: TestAccessibilityService(),
        languageConfigurationService: _LanguageConfigurationService(),
        languageFeaturesService: _LanguageFeaturesService(),
        userInteractionService: _UserInteractionService(),
      );

      widget.setModel(model);

      // --- the capabilities the Flutter layer will build on ---
      expect(widget.hasModel(), isTrue, reason: 'model attached');
      expect(widget.getModel(), same(model));

      final ViewModel? viewModel = widget.getViewModel() as ViewModel?;
      expect(viewModel, isNotNull, reason: 'ViewModel constructed');
      expect(viewModel!.getLineCount(), 2, reason: 'line count from model');
      expect(viewModel.getLineContent(1), 'hello');

      // Layout info must be readable (Flutter renderer reads it every frame).
      final Object layoutInfo = widget.getLayoutInfo();
      expect(layoutInfo, isNotNull);

      // Options must be readable through the same ids the renderer uses.
      expect(widget.getOption(EditorOption.lineHeight), isNotNull);

      expect(capturedView, isNotNull, reason: 'view factory ran');

      // The event path the Flutter widget will listen to end-to-end: an edit
      // applied to the model must reach the widget's public event, and the
      // ViewModel must see the new line count.
      int contentChanges = 0;
      final IDisposable sub = widget.onDidChangeModelContent((Object? _) {
        contentChanges++;
      });
      model.applyEdits(
        <Object?>[
          IIdentifiedSingleEditOperation(Range(2, 6, 2, 6), text: '\nthird'),
        ],
        false,
        EditSources.applyEdits(),
      );
      expect(contentChanges, greaterThan(0), reason: 'content-change fired');
      expect(viewModel.getLineCount(), 3, reason: 'ViewModel tracks the edit');
      expect(viewModel.getLineContent(3), 'third');
      sub.dispose();

      widget.dispose();
    });
  });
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

/// Builds the real ported `ViewModel` with the service shims it needs.
class _RealViewModelFactory {
  static Object build({
    required int editorId,
    required Object configuration,
    required Object model,
    required Object scheduleAtNextAnimationFrame,
    required Object languageConfigurationService,
    required Object themeService,
    required Object attachedView,
    required Map<String, Object?> transactionalTarget,
  }) {
    return ViewModel(
      editorId,
      configuration as dynamic,
      model,
      _NoopLineBreaksFactory(),
      _NoopLineBreaksFactory(),
      (void Function() cb) {
        cb();
        return _Noop();
      },
      languageConfigurationService as dynamic,
      themeService as dynamic,
      attachedView,
      transactionalTarget,
    );
  }
}

class _NoopLineBreaksFactory implements ILineBreaksComputerFactory {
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
      _NoopLineBreaksComputer();
}

class _NoopLineBreaksComputer implements ILineBreaksComputer {
  final List<int> _lineNumbers = <int>[];

  @override
  void addRequest(
      int lineNumber, ModelLineProjectionData? previousLineBreakData) {
    _lineNumbers.add(lineNumber);
  }

  /// Contract: one entry per `addRequest`, in request order. `null` means "no
  /// soft wrapping", which is exactly what a no-op breaks computer models.
  @override
  List<ModelLineProjectionData?> finalize() =>
      List<ModelLineProjectionData?>.filled(_lineNumbers.length, null);
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'plaintext';
}

class _LangSvc implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _neverEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _neverEvent;
  @override
  Event<void> get onDidChange => _neverEvent;
  @override
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LangConfigSvc implements lcr.ILanguageConfigurationServiceForRegistry {
  @override
  Event<lcr.LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _neverEvent;
  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      _Noop();
  @override
  lcr.ResolvedLanguageConfiguration getLanguageConfiguration(
          String languageId) =>
      lcr.ResolvedLanguageConfiguration(languageId, <String, Object?>{} as dynamic);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstSvc implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DialogSvc {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
}

class _NotifSvc {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
}
