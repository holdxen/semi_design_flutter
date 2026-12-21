// Standalone Monaco-style facade over the Flutter editor pieces.
//
// It owns global model/command/keybinding/theme/marker registration and creates
// controllers that inherit registered commands. Widgets still take an explicit
// controller, so the facade is optional (the `Monaco.instance` global exists
// for hosts that want the upstream singleton shape).
//
// The 38 upstream standalone exports are mapped as follows:
//   * create/createModel/createDiffEditor/... -> methods here;
//   * onDid* events -> `MonacoEvent` fields;
//   * ICommandDescriptor / IKeybindingRule / ILinkOpener / ICodeEditorOpener ->
//     Dart value types (Dart has no TypeScript interface declarations);
//   * createWebWorker/colorizeElement (DOM-only hooks) -> explicit
//     UnsupportedError; colorize/tokenize return Dart tokens / HTML strings.
import 'dart:convert' show HtmlEscape;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, ValueListenable, ValueNotifier;

import '../commands/keybinding.dart';
import '../commands/context_key_service.dart' show ContextKeyService;
import '../controller/clipboard.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../diff/diff.dart' show ILinesDiffComputerOptions, LinesDiff;
import '../diff/diff_computer.dart' show ILineChange;
import '../diff/editor/diff_editor_options.dart'
    show
        DiffEditorLayoutController,
        DiffEditorOptions,
        DiffEditorOptionsHandle,
        DiffWordWrap,
        diffAccessibilityNavigationTip,
        isSimpleLineDiff;
import '../diff/editor/diff_editor_api.dart'
    show
        DiffComputationResult,
        revealFirstDiffCommandId,
        toLineChanges,
        translatePosition;
import '../diff/editor/diff_editor_view_model.dart'
    show DiffEditorModel, DiffEditorViewModel;
import '../diff/editor/diff_editor_context_keys.dart'
    show DiffEditorContextKeyValues, applyDiffEditorContextKeys;
import '../diff/editor/diff_editor_model_state.dart'
    show DiffEditorModelState, DiffEditorModelStateHandle;
import '../diff/editor/diff_moved_blocks.dart' show DiffMovedBlockCompareHandle;
import '../diff/editor/diff_revert.dart'
    show
        DiffRevertEdit,
        applyDiffRevertEdits,
        revertEditForMapping,
        revertEditsForFocusedRangeMappings,
        revertEditsForRangeMappings;
import '../diff/line_range.dart' show LineRange;
import '../diff/document_diff_provider.dart'
    show DiffTextModel, IDocumentDiffProvider;
import '../diff/document_diff_provider_impl.dart' show DocumentDiffProvider;
import '../diff/lines_diff_computer.dart' show MovedText;
import '../diff/lines_diff_computers.dart' show LinesDiffComputers;
import '../diff/range_mapping.dart' show DetailedLineRangeMapping, RangeMapping;
import '../editor_view/monaco_builtin_themes.dart'
    show MonacoTheme, MonacoThemes;
import '../editor_view/editor_scroll_state.dart' show EditorScrollState;
import '../editor_view/semi_code_editor.dart'
    show MonacoEditorViewState, MonacoRevealType, SemiCodeEditorHandle;
import '../language/formatting.dart';
import '../language/language_configuration.dart';
import '../language/marker_service.dart';
import '../language/tokenization/tokenization.dart';
import '../languages/builtin_tokenizers.dart';
import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart' show startsWithUTF8BOM;
import '../textbuffer/position.dart' show Position;
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart' show Selection;
import '../textmate/textmate.dart' show RawTheme;

export '../language/tokenization/tokenization.dart';
export '../languages/languages.dart';
export '../diff/editor/diff_editor_api.dart';
export '../diff/document_diff_provider.dart'
    show
        DiffFallbackReason,
        DiffTextModel,
        DocumentDiff,
        IDocumentDiffProvider,
        IDocumentDiffProviderOptions,
        nullDocumentDiff;
export '../diff/document_diff_provider_impl.dart' show DocumentDiffProvider;
export '../diff/editor/diff_editor_view_model.dart'
    show DiffEditorModel, DiffEditorViewModel, DiffState;
export '../diff/lines_diff_with_fallback.dart'
    show ILinesDiffWithFallback, resolveLinesDiffComputerWithFallback;
export '../diff/verify_lines_diff.dart' show LinesDiffValidity, verifyLinesDiff;

/// A disposable returned by event subscriptions and command registration.
class MonacoSubscription {
  MonacoSubscription(this._dispose);

  final void Function() _dispose;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dispose();
  }
}

/// A tiny listenable event, mirroring Monaco's `IEvent<T>`.
class MonacoEvent<T> {
  final List<void Function(T)> _listeners = <void Function(T)>[];

  MonacoSubscription listen(void Function(T) listener) {
    _listeners.add(listener);
    return MonacoSubscription(() => _listeners.remove(listener));
  }

  void emit(T value) {
    for (final void Function(T) listener in List<void Function(T)>.of(
      _listeners,
    )) {
      listener(value);
    }
  }
}

/// A payload-less `Event<void>` notifier (`Emitter<void>` upstream).
///
/// Used for the diff facade's `onDidChangeModel` / `onDidUpdateDiff`
/// (`Listenable` so subscribers use `addListener` / `removeListener`, like
/// `onDidContentSizeChange`).
class _VoidNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// Upstream `ICommandDescriptor` shape.
class MonacoCommandDescriptor {
  const MonacoCommandDescriptor({
    required this.id,
    required this.handler,
    this.allowReadOnly = false,
  });

  final String id;
  final MonacoEditorCommandHandler handler;
  final bool allowReadOnly;
}

/// Upstream `ILinkOpener` (Dart callback).
typedef MonacoLinkOpener = bool Function(String link);

/// Upstream `ICodeEditorOpener` (Dart callback).
typedef MonacoCodeEditorOpener = bool Function(
  MonacoModel source,
  MonacoModel target,
  Range? selection,
);

/// One opener registration entry, the port equivalent of the linked-list node
/// each upstream registration creates (`openerService.ts` `registerOpener` and
/// `abstractCodeEditorService.ts` `registerCodeEditorOpenHandler`).
///
/// Identity is per registration rather than per callback: registering the
/// same function twice creates two independent entries, so disposing one
/// subscription removes only that registration (upstream's `LinkedList.remove`
/// removes the node returned by the matching `unshift`/`push`).
class _OpenerRegistration<T> {
  _OpenerRegistration(this.opener);

  final T opener;
}

/// One model owned by [MonacoModelService].
///
/// Mirrors the lifecycle of an upstream `ITextModel`:
///   * [id] is the model URI and identity (`getModel(id)`);
///   * [languageId] behaves like `ITextModel.setLanguage`: writing the same id
///     is a no-op, a change notifies the owning service and therefore
///     `Monaco.onDidChangeModelLanguage`;
///   * [dispose] removes the model from its service, fires
///     `onWillDisposeModel` once and releases an owned [Document]. This works
///     even when the model was not destroyed through the service, like
///     upstream `model.dispose()`.
class MonacoModel implements DiffTextModel {
  MonacoModel({
    required this.id,
    required this.document,
    required String languageId,
    bool ownsDocument = false,
    void Function(MonacoModel model)? onDispose,
    void Function(
      MonacoModel model,
      String oldLanguageId,
      String newLanguageId,
    )?
    onLanguageChanged,
  }) : _ownsDocument = ownsDocument,
       _onDispose = onDispose,
       _onLanguageChanged = onLanguageChanged,
       _languageId = languageId;

  @override
  final String id;

  @override
  final Document document;
  final bool _ownsDocument;
  final void Function(MonacoModel model)? _onDispose;
  final void Function(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  )?
  _onLanguageChanged;
  String _languageId;
  bool _disposed = false;

  @override
  bool get isDisposed => _disposed;

  /// User-facing URI; Monaco uses the model URI as its identity.
  String get uri => id;

  /// Upstream `ITextModel.getLanguageId` / `setLanguage`.
  String get languageId => _languageId;

  set languageId(String value) {
    if (_languageId == value) return;
    final String oldLanguageId = _languageId;
    _languageId = value;
    _onLanguageChanged?.call(this, oldLanguageId, value);
  }

  void dispose() {
    if (_disposed) return;
    final void Function(MonacoModel model)? onDispose = _onDispose;
    if (onDispose != null) {
      // Route through the owning service so the model is removed from the
      // service and `onWillDisposeModel` fires exactly once.
      onDispose(this);
      return;
    }
    _markDisposed();
    _disposeOwnedDocument();
  }

  void _markDisposed() {
    _disposed = true;
  }

  void _disposeOwnedDocument() {
    if (_ownsDocument) document.dispose();
  }
}

class MonacoModelService {
  final Map<String, MonacoModel> _models = <String, MonacoModel>{};
  final List<void Function(MonacoModel)> _onCreate =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel)> _onWillDispose =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel, String)> _onLanguage =
      <void Function(MonacoModel, String)>[];

  void addCreateListener(void Function(MonacoModel) listener) =>
      _onCreate.add(listener);
  void addWillDisposeListener(void Function(MonacoModel) listener) =>
      _onWillDispose.add(listener);
  void addLanguageListener(void Function(MonacoModel, String) listener) =>
      _onLanguage.add(listener);

  /// Creates a model and registers it under [id] (the model URI).
  ///
  /// Upstream `ModelService.createModel` throws when a model with the same URI
  /// already exists (`ModelService: Cannot add model because it already
  /// exists!`); [StateError] is the Dart equivalent.
  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) {
    if (_models.containsKey(id)) {
      throw StateError(
        'ModelService: Cannot add model because it already exists! ($id)',
      );
    }
    final MonacoModel model = MonacoModel(
      id: id,
      document: document ?? Document.create(text),
      languageId: languageId,
      ownsDocument: document == null,
      onDispose: _handleModelDisposed,
      onLanguageChanged: _handleLanguageChanged,
    );
    _models[id] = model;
    for (final void Function(MonacoModel) listener
        in List<void Function(MonacoModel)>.of(_onCreate)) {
      listener(model);
    }
    return model;
  }

  MonacoModel? getModel(String id) => _models[id];
  Iterable<MonacoModel> get models => _models.values;

  /// Upstream `setModelLanguage` / `ITextModel.setLanguage`: a same-language
  /// write is a no-op and does not fire a language-change event.
  void setModelLanguage(MonacoModel model, String languageId) {
    model.languageId = languageId;
  }

  /// Destroys the model registered under [id] (upstream `destroyModel`):
  /// removes it, disposes it and fires `onWillDisposeModel` once.
  void removeModel(String id) {
    final MonacoModel? model = _models[id];
    if (model == null) return;
    model.dispose();
  }

  void _handleModelDisposed(MonacoModel model) {
    final bool registered = identical(_models[model.id], model);
    if (registered) _models.remove(model.id);
    model._markDisposed();
    try {
      if (registered) {
        for (final void Function(MonacoModel) listener
            in List<void Function(MonacoModel)>.of(_onWillDispose)) {
          listener(model);
        }
      }
    } finally {
      model._disposeOwnedDocument();
    }
  }

  void _handleLanguageChanged(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  ) {
    // A model that was already removed/disposed keeps its own language value
    // but no longer emits service-level events (upstream removes the model's
    // listeners when it is disposed).
    if (!identical(_models[model.id], model)) return;
    for (final void Function(MonacoModel, String) listener
        in List<void Function(MonacoModel, String)>.of(_onLanguage)) {
      listener(model, newLanguageId);
    }
  }

  void dispose() {
    for (final String id in List<String>.of(_models.keys)) {
      removeModel(id);
    }
    _models.clear();
    _onCreate.clear();
    _onWillDispose.clear();
    _onLanguage.clear();
  }
}

/// A created diff editor pair, mirroring upstream `IDiffEditor`.
///
/// In this Flutter port the widget side is `SemiDiffEditor`; the facade owns
/// the two controllers/models, the diff-editor options and the width-based
/// layout state. The options it applies to the inner controllers follow
/// upstream `DiffEditorEditors`:
///
///   * original `readOnly = !originalEditable`; modified `readOnly` follows
///     the editor options (`diffEditor.originalEditable`, `editor.readOnly`);
///   * `diffWordWrap` overrides `wordWrap` on both editors (`off` / `on`);
///     `inherit` keeps the editor's `wordWrap`;
///   * `folding` is disabled, `minimap` is disabled, `codeLens` follows
///     `diffCodeLens` and `stickyScroll` is disabled while
///     `hideUnchangedRegions.enabled` is on (`_adjustOptionsForSubEditor`);
///   * `accessibilityVerbose` appends the navigation tip to the aria labels.
///
/// `getOriginalEditor` / `getModifiedEditor` return the controllers;
/// `renderSideBySide`, `renderSideBySideInAutomaticMode`,
/// `temporaryInlineMode` and `resetWidthBasedLayout` read/control the
/// [layoutController] (pass `diff.layoutController` to `SemiDiffEditor` to
/// share the state with the widget). `goToDiff` and the accessible diff viewer
/// methods execute the upstream command ids on the modified controller, which
/// a hosting widget registers while mounted.

/// 1:1 with upstream `IDiffEditorViewState` (`editorCommon.ts`): each inner
/// editor's serializable view state plus the diff model's serialized state.
///
/// `MonacoEditorViewState` is the port's `ICodeEditorViewState` (selections,
/// scroll offsets, collapsed folds). The port has no separate
/// `contributionsState`.
class DiffEditorViewState {
  const DiffEditorViewState({
    required this.original,
    required this.modified,
    this.modelState,
  });

  final MonacoEditorViewState? original;
  final MonacoEditorViewState? modified;

  /// The serialized unchanged-region state (`DiffEditorViewModel.serializeState`).
  ///
  /// 1:1: `diffEditorWidget.ts` `saveViewState()` stores
  /// `this._diffModel.get()?.serializeState()` here and `restoreViewState()`
  /// passes it to `restoreSerializedState`. The port's collapse/reveal state
  /// lives in the `SemiDiffEditor` widget, which publishes it through
  /// [MonacoDiffEditor.modelStateHandle]; while no widget is attached this
  /// stays `null`, like upstream without a diff model.
  final DiffEditorModelState? modelState;

  @override
  String toString() =>
      'DiffEditorViewState(original: $original, modified: $modified, '
      'modelState: $modelState)';
}

class MonacoDiffEditor extends ChangeNotifier {
  MonacoDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    required this.originalController,
    required this.modifiedController,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    EditorScrollState? scrollState,
    IDocumentDiffProvider? diffProvider,
    this.diffDebounce = Duration.zero,
  }) : _original = original,
       _modified = modified,
       _editorOptions = options ?? MonacoEditorOptions.defaults,
       _diffOptions = diffOptions ?? DiffEditorOptions(),
       _ownsScrollState = scrollState == null,
       _ownsDiffProvider = diffProvider == null,
       _diffProvider =
           diffProvider ??
           DocumentDiffProvider(
             diffAlgorithm: (diffOptions ?? DiffEditorOptions()).diffAlgorithm,
           ) {
    // Both panes are row-aligned and share one scroll model (upstream's
    // synchronized scrolling); a host can pass its own state so the widget and
    // the API observe the same offsets (`saveViewState` / `restoreViewState`).
    this.scrollState = scrollState ?? EditorScrollState();
    final DiffEditorLayoutController layout =
        layoutController ?? DiffEditorLayoutController();
    _ownsLayout = layoutController == null;
    this.layoutController = layout;
    layout.updateOptions(_diffOptions, notify: false);
    _syncSimpleDiff();
    layout.addListener(_onLayoutChanged);
    _applyControllerOptions();
    // Upstream `DiffEditorWidget` owns one `DiffEditorViewModel` per model pair:
    // `_diffModelSrc = disposableObservableValue<RefCounted<DiffEditorViewModel>>`
    // created from `createViewModel(model)`. The port's facade creates the view
    // model here and replaces it on `setModel` / `setDiffModel`.
    _diffViewModel = _createDiffViewModel(_original, _modified);
    _ownsDiffModel = true;
    _diffModelListener = _handleDiffModelUpdated;
    _diffViewModel!.onDidUpdateDiff.addListener(_diffModelListener!);
    diffOptionsHandle.update(_diffOptions, notify: false);
  }

  /// Upstream `IDiffEditor.getModel()?.original`: the original model.
  ///
  /// Upstream's model pair lives on the `DiffEditorViewModel`
  /// (`_diffModel.get()?.model`) and is replaced through `setModel` /
  /// `setDiffModel`, which also re-points both inner editors' models. The port
  /// keeps the pair in mutable fields and mirrors that swap onto the fixed
  /// controllers (`MonacoEditorController.setModel`), so a hosting
  /// `SemiDiffEditor` rebuilds through its `MonacoEditorChange.model`
  /// notification.
  MonacoModel get original => _original;

  /// Upstream `IDiffEditor.getModel()?.modified`: the modified model.
  MonacoModel get modified => _modified;

  MonacoModel _original;
  MonacoModel _modified;

  /// The async diff provider owned by this facade's default view model
  /// (`WorkerBasedDocumentDiffProvider` upstream, resolved through
  /// `IDiffProviderFactoryService`).
  final IDocumentDiffProvider _diffProvider;
  final bool _ownsDiffProvider;

  /// The debounce of `DiffEditorViewModel`'s content-change recompute
  /// (`diffEditorViewModel.ts`: `new RunOnceScheduler(..., 200)`).
  ///
  /// Upstream hard-codes 200 ms there because each computation is a worker
  /// round trip. The port's provider computes synchronously and coalesces
  /// consecutive schedules into one microtask, so `Duration.zero` (the default)
  /// recomputes on the next microtask and needs no timer — a documented
  /// deviation from the upstream 200 ms. Set a nonzero duration for exact
  /// scheduler parity, or in tests that assert the debounce.
  final Duration diffDebounce;

  /// `_diffModelSrc` / `_diffModel` (`DiffEditorWidget`): the current view
  /// model, replaced by [setModel] / [setDiffModel].
  DiffEditorViewModel? _diffViewModel;

  /// Whether the current view model is owned by this facade (created by
  /// [createViewModel]/[setModel]) rather than adopted caller-owned
  /// ([setDiffModel]).
  bool _ownsDiffModel = false;

  /// The `onDidUpdateDiff` subscription on [_diffViewModel].
  void Function()? _diffModelListener;

  final _VoidNotifier _onDidChangeModelNotifier = _VoidNotifier();
  final _VoidNotifier _onDidUpdateDiffNotifier = _VoidNotifier();
  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;

  /// Diff-specific options (`IDiffEditorOptions`).
  DiffEditorOptions get diffOptions => _diffOptions;
  DiffEditorOptions _diffOptions;

  /// Upstream `DiffEditorWidget._options`: the shared observable diff options.
  ///
  /// Pass it to the hosting `SemiDiffEditor` (`diffOptionsHandle:
  /// diff.diffOptionsHandle`) so [updateOptions]'s `diffOptions` reach the
  /// mounted widget in place (`DiffEditorOptionsHandle`) — the widget recomputes
  /// its diff model and re-renders without the host rebuilding it, exactly like
  /// upstream forwarding to `this._options.updateOptions(changedOptions)`.
  ///
  /// The handle always carries the facade's current [diffOptions]; only the
  /// widget-side options are consumed in place: computation-class options
  /// (`ignoreTrimWhitespace`, `maxComputationTime`, `diffAlgorithm`,
  /// `experimental.showMoves` and `hideUnchangedRegions.contextLineCount` /
  /// `minimumLineCount`) recompute the diff, render-class options
  /// (`hideUnchangedRegions.enabled` / `revealLineCount`,
  /// `experimental.showEmptyDecorations`, `renderIndicators`,
  /// `renderMarginRevertIcon`, `renderGutterMenu`, `accessibilityVerbose`,
  /// `onlyShowAccessibleDiffViewer`, `diffWordWrap`, `enableSplitViewResizing`,
  /// `splitViewDefaultRatio`) only re-render, and layout-class options stay on
  /// [layoutController] (updated next to this handle by [updateOptions]).
  final DiffEditorOptionsHandle diffOptionsHandle = DiffEditorOptionsHandle();

  /// Editor options the inner controllers are built from (`IEditorOptions`).
  MonacoEditorOptions get editorOptions => _editorOptions;
  MonacoEditorOptions _editorOptions;

  /// Width-based layout state, shareable with `SemiDiffEditor`.
  late final DiffEditorLayoutController layoutController;
  late final bool _ownsLayout;

  /// Shared vertical/horizontal scroll state of both panes.
  ///
  /// Pass it to the hosting `SemiDiffEditor`
  /// (`scrollState:`), otherwise the widget owns a private one and
  /// [saveViewState] can only report selection state.
  late final EditorScrollState scrollState;
  late final bool _ownsScrollState;

  /// View-level handle for the original pane.
  ///
  /// Pass `handle: diff.originalHandle` to the hosting `SemiCodeEditor` so
  /// [saveViewState] / [restoreViewState] capture the real scroll offset and
  /// collapsed folds; while unattached the API falls back to the controller's
  /// selections and the shared [scrollState].
  final SemiCodeEditorHandle originalHandle = SemiCodeEditorHandle();

  /// View-level handle for the modified pane (see [originalHandle]).
  final SemiCodeEditorHandle modifiedHandle = SemiCodeEditorHandle();

  /// The unchanged-region state handle, shared with a hosting
  /// `SemiDiffEditor` (`modelStateHandle: diff.modelStateHandle`).
  ///
  /// 1:1 with `IDiffEditor.saveViewState()`'s `modelState` slot
  /// (`diffEditorWidget.ts`, `diffEditorViewModel.ts` `serializeState` /
  /// `restoreSerializedState`). While no widget is attached the handle has no
  /// state, and `saveViewState` reports `modelState: null` like upstream does
  /// without a diff model.
  final DiffEditorModelStateHandle modelStateHandle =
      DiffEditorModelStateHandle();

  /// The compare-selection handle (`DiffEditorViewModel.movedTextToCompare`),
  /// shared with a hosting `SemiDiffEditor`
  /// (`movedBlockCompareHandle: diff.movedBlockCompareHandle`).
  ///
  /// 1:1 with `DiffEditorViewModel.movedTextToCompare` + `DiffEditorWidget
  /// .exitCompareMove()`. While no widget is attached the handle stores the
  /// selection itself, so [movedTextToCompare] / [exitCompareMove] /
  /// [contextKeyValues]' `comparingMovedCode` still behave like upstream's view
  /// model (which exists without a mounted DOM widget too).
  final DiffMovedBlockCompareHandle movedBlockCompareHandle =
      DiffMovedBlockCompareHandle();

  bool _disposed = false;

  // Cache for the compact-mode simple-diff check.
  String? _cachedSimpleOriginal;
  String? _cachedSimpleModified;
  bool _cachedSimpleDiff = false;

  /// `IDiffEditor.ignoreTrimWhitespace`.
  bool get ignoreTrimWhitespace => _diffOptions.ignoreTrimWhitespace;

  /// `IDiffEditor.maxComputationTime`.
  int get maxComputationTime => _diffOptions.maxComputationTime;

  /// `IDiffEditor.renderSideBySide`: the effective layout (width fallback,
  /// compact mode and `temporaryInlineMode` included).
  bool get renderSideBySide {
    _syncSimpleDiff();
    return layoutController.renderSideBySide;
  }

  /// `IDiffEditor.renderSideBySideInAutomaticMode`: what automatic width-based
  /// layout would choose for the current width / compact mode.
  bool get renderSideBySideInAutomaticMode {
    _syncSimpleDiff();
    return layoutController.renderSideBySideInAutomaticMode;
  }

  /// `IDiffEditor.temporaryInlineMode`: `true` while a smooth resize pins the
  /// inline layout above the breakpoint.
  bool get temporaryInlineMode => layoutController.temporaryInlineMode;

  /// Upstream `IDiffEditor.getOriginalEditor()`.
  MonacoEditorController getOriginalEditor() => originalController;

  /// Upstream `IDiffEditor.getModifiedEditor()`.
  MonacoEditorController getModifiedEditor() => modifiedController;

  /// Upstream `IDiffEditor.getModel()` (`IDiffEditorModel`).
  ({MonacoModel original, MonacoModel modified}) getModel() =>
      (original: original, modified: modified);

  /// `DiffEditorWidget.onDidChangeModel`: fired when [setModel] /
  /// [setDiffModel] replace the diff model.
  ///
  /// Upstream derives it from the `_diffModel` observable
  /// (`Event.fromObservableLight(this._diffModel)`), which changes only when the
  /// view model object changes, i.e. on `setModel` / `setDiffModel` — editing a
  /// model's content does not fire it.
  Listenable get onDidChangeModel => _onDidChangeModelNotifier;

  /// `IDiffEditor.onDidUpdateDiff` (`diffEditorWidget.ts`):
  /// `Event.fromObservableLight(this._diffValue)`.
  ///
  /// Fired when the view model commits a new diff state: the initial
  /// computation, a content edit (debounced by [diffDebounce]), an option change
  /// the computation depends on ([updateOptions]) or an
  /// `IDocumentDiffProvider.onDidChange`.
  Listenable get onDidUpdateDiff => _onDidUpdateDiffNotifier;

  /// Upstream `DiffEditorWidget.createViewModel(model)`.
  ///
  /// Creates the async view model for [original] / [modified] (defaulting to
  /// the current models) on the facade's [IDocumentDiffProvider] and
  /// [DiffEditorOptions]. The returned view model is caller-owned; pass it back
  /// to [setDiffModel] to keep one computation shared across diff widgets.
  DiffEditorViewModel createViewModel({
    MonacoModel? original,
    MonacoModel? modified,
  }) => _createDiffViewModel(original ?? _original, modified ?? _modified);

  /// Upstream `DiffEditorWidget.setModel(model: IDiffEditorModel)`.
  ///
  /// 1:1 flow: `_editors.original.setModel(vm.model.original)`,
  /// `_editors.modified.setModel(vm.model.modified)` and
  /// `_diffModelSrc.set(RefCounted.create(this.createViewModel(model)))`. The
  /// port swaps the models, re-points both inner controllers
  /// (`MonacoEditorController.setModel`, which also fires
  /// `MonacoEditorChange.model` for a hosting `SemiDiffEditor`) and replaces the
  /// view model, so the diff is recomputed asynchronously.
  ///
  /// Switching to the same model pair is a no-op, like upstream's
  /// `if (this._diffModel.get() !== viewModel?.object)` guard.
  void setModel(MonacoModel original, MonacoModel modified) {
    if (_disposed) return;
    if (identical(original, _original) && identical(modified, _modified)) {
      return;
    }
    _replaceDiffModel(
      _createDiffViewModel(original, modified),
      owned: true,
      notifyModelChanged: true,
    );
  }

  /// Upstream `DiffEditorWidget.setDiffModel(viewModel)`.
  ///
  /// Adopts an external [DiffEditorViewModel] (created with [createViewModel]).
  /// The adopted model stays caller-owned — the facade does not dispose it.
  ///
  /// Deviation: upstream accepts `RefCounted<IDiffEditorViewModel> | null`
  /// (`setDiffModel(null)` clears both inner editors' models); the port's two
  /// inner controllers are bound for the facade's lifetime and [original] /
  /// [modified] are non-nullable, so the no-model state is not representable.
  /// Use [setModel] to change the diffed documents.
  void setDiffModel(DiffEditorViewModel viewModel) {
    if (_disposed) return;
    _replaceDiffModel(viewModel, owned: false, notifyModelChanged: true);
  }

  /// Reports a measured width.
  ///
  /// [smoothResizeStartWidth] mirrors upstream: the width at which the ongoing
  /// smooth resize began. Pass `null` for a one-shot layout change.
  void setWidth(double width, {double? smoothResizeStartWidth}) {
    if (_disposed) return;
    _syncSimpleDiff();
    layoutController.setWidth(
      width,
      smoothResizeStartWidth: smoothResizeStartWidth,
    );
  }

  /// Upstream `IDiffEditor.resetWidthBasedLayout()`: leaves a temporary inline
  /// layout and returns to automatic width-based rendering.
  void resetWidthBasedLayout() {
    if (_disposed) return;
    layoutController.resetWidthBasedLayout();
  }

  /// Upstream `IDiffEditor.goToDiff('next' | 'previous')`.
  ///
  /// Dispatches `workbench.action.compareEditor.nextChange` /
  /// `previousChange` on the modified controller (registered by the hosting
  /// widget). Returns whether a handler ran.
  bool goToDiff({required bool next}) => modifiedController.executeCommand(
    next
        ? 'workbench.action.compareEditor.nextChange'
        : 'workbench.action.compareEditor.previousChange',
  );

  /// Upstream `IDiffEditor.accessibleDiffViewerNext`.
  bool accessibleDiffViewerNext() => modifiedController.executeCommand(
    'editor.action.accessibleDiffViewer.next',
  );

  /// Upstream `IDiffEditor.accessibleDiffViewerPrev`.
  bool accessibleDiffViewerPrev() => modifiedController.executeCommand(
    'editor.action.accessibleDiffViewer.prev',
  );

  /// Upstream `IDiffEditor.getLineChanges()` (`diffEditorWidget.ts`).
  ///
  /// Deprecated upstream in favour of `getDiffComputationResult().changes2`;
  /// returns the legacy `ILineChange` list (insertions/deletions use the
  /// zero-line convention, see `toLineChanges`). Upstream returns `null`
  /// while no diff model is available; the port always has a model, so it
  /// returns `null` only after [dispose].
  ///
  /// Deviation: upstream reads the *committed* view-model state
  /// (`this._diffModel.get()?.diff.get()`), which can lag an edit until the
  /// worker round trip finishes; the port's computers are synchronous, so the
  /// result is computed from the inner editors' current documents and is
  /// always up to date.
  List<ILineChange>? getLineChanges() {
    if (_disposed) return null;
    return toLineChanges(_computeLinesDiff().changes);
  }

  /// Upstream `IDiffEditor.getDiffComputationResult()` (`diffEditorWidget.ts`).
  ///
  /// The legacy and modern change lists, byte-wise `identical` and the
  /// `quitEarly` timeout flag. See [DiffComputationResult] for the `moves`
  /// field, which upstream exposes on the internal diff state only.
  ///
  /// Deviation (see [getLineChanges]): computed synchronously from the current
  /// documents instead of returning the last committed
  /// `DiffEditorViewModel.diff` state.
  DiffComputationResult? getDiffComputationResult() {
    if (_disposed) return null;
    final List<String> originalLines = _currentOriginalLines();
    final List<String> modifiedLines = _currentModifiedLines();
    final LinesDiff diff = _computeLinesDiff(
      originalLines: originalLines,
      modifiedLines: modifiedLines,
    );
    return DiffComputationResult.fromLinesDiff(
      diff,
      identical: _linesIdentical(originalLines, modifiedLines),
    );
  }

  // ---------------------------------------------------------------------------
  // Editability (`diffEditor.originalEditable` + the inner editors' `readOnly`)
  // ---------------------------------------------------------------------------

  /// `diffEditorOriginalWritable`: the original pane is writable iff
  /// `diffEditor.originalEditable` is on.
  ///
  /// 1:1: `components/diffEditorEditors.ts` `_adjustOptionsForLeftHandSide`:
  /// `result.readOnly = !this._options.originalEditable.get()` — the editor
  /// `readOnly` option does *not* affect the original pane.
  bool get originalWritable => _diffOptions.originalEditable;

  /// `diffEditorModifiedWritable`: the modified pane is writable iff the inner
  /// editors' `readOnly` is off.
  ///
  /// 1:1: `_adjustOptionsForRightHandSide` keeps the editor options' `readOnly`
  /// (no override), and `diffEditorWidget.ts` binds
  /// `diffEditorModifiedWritable` to `!readOnly`.
  bool get modifiedWritable => !_editorOptions.readOnly;

  /// The diff editor's context-key values (`MonacoDiffEditor.applyContextKeys`).
  ///
  /// `isInDiffEditor` defaults to `true` (the diff editor's scoped context key
  /// service upstream always has it set); the pane-focus and viewer keys are
  /// supplied by the caller because they describe the hosting widget, not the
  /// headless facade.
  DiffEditorContextKeyValues contextKeyValues({
    bool isInDiffEditor = true,
    bool isInDiffLeftEditor = false,
    bool isInDiffRightEditor = false,
    bool accessibleDiffViewerVisible = false,
  }) {
    _syncSimpleDiff();
    final List<String> originalLines = _currentOriginalLines();
    final List<String> modifiedLines = _currentModifiedLines();
    final LinesDiff diff = _computeLinesDiff(
      originalLines: originalLines,
      modifiedLines: modifiedLines,
    );
    return DiffEditorContextKeyValues(
      renderSideBySide: layoutController.renderSideBySide,
      renderSideBySideInAutomaticMode:
          layoutController.renderSideBySideInAutomaticMode,
      temporaryInlineMode: layoutController.temporaryInlineMode,
      couldShowInlineViewBecauseOfSize:
          layoutController.couldShowInlineViewBecauseOfSize,
      originalEditable: _diffOptions.originalEditable,
      readOnly: _editorOptions.readOnly,
      hasChanges: diff.changes.isNotEmpty,
      isInEmbeddedEditor: _diffOptions.isInEmbeddedEditor,
      isInDiffEditor: isInDiffEditor,
      isInDiffLeftEditor: isInDiffLeftEditor,
      isInDiffRightEditor: isInDiffRightEditor,
      // `diffEditorWidget.ts`: `bindContextKey(EditorContextKeys.comparingMovedCode,
      // ..., reader => !!this._diffModel.read(reader)?.movedTextToCompare.read(reader))`.
      comparingMovedCode: comparingMovedCode,
      accessibleDiffViewerVisible: accessibleDiffViewerVisible,
      originalUri: original.id,
      modifiedUri: modified.id,
    );
  }

  /// Applies the inner editors' own context keys (`MonacoEditorController.
  /// applyContextKeys`) and then the diff editor's overlay
  /// (`applyDiffEditorContextKeys`), which is what the upstream
  /// `DiffEditorWidget` does for its two inner editors.
  void applyContextKeys(
    ContextKeyService context, {
    bool isInDiffEditor = true,
    bool isInDiffLeftEditor = false,
    bool isInDiffRightEditor = false,
    bool accessibleDiffViewerVisible = false,
  }) {
    if (_disposed) return;
    originalController.applyContextKeys(context);
    modifiedController.applyContextKeys(context);
    applyDiffEditorContextKeys(
      context,
      contextKeyValues(
        isInDiffEditor: isInDiffEditor,
        isInDiffLeftEditor: isInDiffLeftEditor,
        isInDiffRightEditor: isInDiffRightEditor,
        accessibleDiffViewerVisible: accessibleDiffViewerVisible,
      ),
    );
  }

  /// Upstream `IDiffEditor.saveViewState()` (`diffEditorWidget.ts`).
  ///
  /// Captures both inner editors' view states (cursor state, scroll offsets and
  /// collapsed folds) through [originalHandle] / [modifiedHandle] when a widget
  /// attached them; unattached panes fall back to the controller selections
  /// plus the shared [scrollState]. `modelState` (the collapsed unchanged
  /// regions) is not published by the widget yet and stays `null`.
  DiffEditorViewState saveViewState() {
    if (_disposed) {
      return const DiffEditorViewState(original: null, modified: null);
    }
    return DiffEditorViewState(
      original: _savePaneViewState(originalHandle, originalController),
      modified: _savePaneViewState(modifiedHandle, modifiedController),
      modelState: modelStateHandle.saveModelState(),
    );
  }

  /// Upstream `IDiffEditor.restoreViewState(state)`.
  ///
  /// Requires both pane states (upstream guards on `s.original && s.modified`);
  /// attached panes restore through their handles (cursor state first, scroll
  /// after the next frame, as the port's editor does), unattached panes restore
  /// the controller selections and the shared [scrollState] directly.
  void restoreViewState(DiffEditorViewState state) {
    if (_disposed) return;
    final MonacoEditorViewState? originalState = state.original;
    final MonacoEditorViewState? modifiedState = state.modified;
    if (originalState == null || modifiedState == null) return;
    _restorePaneViewState(originalHandle, originalController, originalState);
    _restorePaneViewState(modifiedHandle, modifiedController, modifiedState);
    // 1:1: `diffEditorWidget.ts` restores the untouched-region state *after* the
    // two inner editors, and only when the saved state carried one.
    if (state.modelState != null) {
      modelStateHandle.restoreModelState(state.modelState);
    }
  }

  /// `diffEditor.collapseAllUnchangedRegions`
  /// (`DiffEditorWidget.collapseAllUnchangedRegions()`).
  ///
  /// Returns whether a mounted `SemiDiffEditor` consumed the command (through
  /// [modelStateHandle]); without one there is no unchanged-region view state to
  /// change.
  bool collapseAllUnchangedRegions() =>
      modelStateHandle.collapseAllUnchangedRegions();

  /// `diffEditor.showAllUnchangedRegions`
  /// (`DiffEditorWidget.showAllUnchangedRegions()`).
  bool showAllUnchangedRegions() => modelStateHandle.showAllUnchangedRegions();

  /// `DiffEditorViewModel.movedTextToCompare`: the moved block currently
  /// selected for comparison (the moved-block `Compare` action's state), or
  /// `null`.
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` `actionCompare` sets
  /// `model.movedTextToCompare` to the clicked move and back to `undefined` on a
  /// second click; `diffEditorWidget.ts` binds the `comparingMovedCode` context
  /// key to `!!movedTextToCompare` and `exitCompareMove()` clears it.
  MovedText? get movedTextToCompare =>
      movedBlockCompareHandle.movedTextToCompare;

  /// `EditorContextKeys.comparingMovedCode`
  /// (`!!this._diffModel.read(reader)?.movedTextToCompare.read(reader)`).
  bool get comparingMovedCode => movedBlockCompareHandle.comparingMovedCode;

  /// Upstream `DiffEditorWidget.exitCompareMove()`
  /// (`model.movedTextToCompare.set(undefined, undefined)`), i.e. the
  /// `diffEditor.exitCompareMove` command / Escape keybinding.
  ///
  /// Returns whether a compare selection was active (upstream's command has the
  /// `comparingMovedCode` precondition, so it is a no-op otherwise).
  bool exitCompareMove() => movedBlockCompareHandle.exitCompareMove();

  /// `diffEditor.toggleCollapseUnchangedRegions`
  /// (`ToggleCollapseUnchangedRegions` in `commands.ts`).
  ///
  /// Upstream flips the `diffEditor.hideUnchangedRegions.enabled` *configuration
  /// value*; the port's matching `DiffEditorOptions` field is flipped and the
  /// unchanged-region view state is collapsed/expanded accordingly (the feature
  /// collapses regions once enabled, `hideUnchangedRegionsFeature.ts`).
  void toggleCollapseUnchangedRegions() {
    if (_disposed) return;
    final bool enabled = _diffOptions.hideUnchangedRegions.enabled;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        hideUnchangedRegions: _diffOptions.hideUnchangedRegions.copyWith(
          enabled: !enabled,
        ),
      ),
    );
    if (enabled) {
      modelStateHandle.showAllUnchangedRegions();
    } else {
      modelStateHandle.collapseAllUnchangedRegions();
    }
  }

  /// Upstream `IDiffEditor.waitForDiff()` (`diffEditorWidget.ts`).
  ///
  /// 1:1: `const diffModel = this._diffModel.get(); if (!diffModel) return;
  /// await diffModel.waitForDiff();` — waits for the view model's in-flight
  /// computation (`isDiffUpToDate`). The provider backend is synchronous
  /// (no web worker), so the future normally completes within a microtask, but
  /// it does await a pending debounce/option/provider recompute.
  Future<void> waitForDiff() async {
    if (_disposed) return;
    await _diffViewModel?.waitForDiff();
  }

  /// Upstream `IDiffEditor.getContentHeight()` (`diffEditorWidget.ts`):
  /// the modified editor's content height.
  double getContentHeight() => modifiedHandle.contentHeight;

  /// Upstream `IDiffEditor.onDidContentSizeChange`: the port exposes the pane
  /// handles' notifications (the event payload is the handle state rather than
  /// upstream's `(width, height)` object).
  Listenable get onDidContentSizeChange =>
      Listenable.merge(<Listenable>[originalHandle, modifiedHandle]);

  /// Upstream `IDiffEditor.mapToOtherSide()` (`diffEditorWidget.ts`).
  ///
  /// The source is the focused inner editor; the destination selection is the
  /// source selection translated through the diff mappings (`translatePosition`,
  /// `utils.ts`). Mapping flips when the source is the modified side.
  ({MonacoEditorController destination, Range? destinationSelection})
  mapToOtherSide() {
    final bool isModifiedFocus = modifiedHandle.hasFocus;
    final MonacoEditorController source = isModifiedFocus
        ? modifiedController
        : originalController;
    final MonacoEditorController destination = isModifiedFocus
        ? originalController
        : modifiedController;
    Range? destinationSelection;
    final Selection sourceSelection = source.primarySelection;
    final List<DetailedLineRangeMapping> mappings = _computeLinesDiff().changes;
    final List<DetailedLineRangeMapping> translated = isModifiedFocus
        ? <DetailedLineRangeMapping>[
            for (final DetailedLineRangeMapping m in mappings) m.flip(),
          ]
        : mappings;
    final Range start = translatePosition(
      sourceSelection.getStartPosition(),
      translated,
    );
    final Range end = translatePosition(
      sourceSelection.getEndPosition(),
      translated,
    );
    destinationSelection = Range(
      start.startLineNumber,
      start.startColumn,
      end.startLineNumber,
      end.startColumn,
    );
    return (
      destination: destination,
      destinationSelection: destinationSelection,
    );
  }

  /// Upstream `DiffEditorWidget.switchSide()`: moves focus and the translated
  /// selection to the other inner editor.
  void switchSide() {
    if (_disposed) return;
    final ({MonacoEditorController destination, Range? destinationSelection})
    mapped = mapToOtherSide();
    if (mapped.destination == modifiedController) {
      modifiedHandle.focus();
    } else {
      originalHandle.focus();
    }
    final Range? selection = mapped.destinationSelection;
    if (selection != null) {
      mapped.destination.setSelections(<Selection>[
        Selection(
          selection.startLineNumber,
          selection.startColumn,
          selection.endLineNumber,
          selection.endColumn,
        ),
      ]);
    }
  }

  /// Upstream `IDiffEditor.revealFirstDiff()` (`diffEditorWidget.ts`).
  ///
  /// Upstream waits for the diff, then `_goTo(diffs[0])`: it moves the modified
  /// editor's cursor to the first change's start and reveals the change
  /// centered (`revealRangeInCenter`). The port computes the diff
  /// synchronously, sets the modified cursor the same way, then:
  ///   * with [modifiedHandle] attached, reveals the change range centered
  ///     through the handle (which owns the shared scroll offset);
  ///   * otherwise dispatches the port-internal [revealFirstDiffCommandId]
  ///     command, which a mounted widget can handle.
  void revealFirstDiff() {
    if (_disposed) return;
    final LinesDiff diff = _computeLinesDiff();
    if (diff.changes.isEmpty) return;
    final LineRange modified = diff.changes.first.modified;
    modifiedController.setSelections(<Selection>[
      Selection.collapsed(Position(modified.startLineNumber, 1)),
    ]);
    if (modifiedHandle.isAttached) {
      modifiedHandle.revealRange(
        Range(modified.startLineNumber, 1, modified.endLineNumberExclusive, 1),
        revealType: MonacoRevealType.center,
      );
      return;
    }
    modifiedController.executeCommand(revealFirstDiffCommandId);
  }

  // ---------------------------------------------------------------------------
  // Revert chain (`IDiffEditor.revert` / `revertRangeMappings` /
  // `revertFocusedRangeMappings`, `diffEditorWidget.ts`)
  // ---------------------------------------------------------------------------

  /// Upstream `IDiffEditor.revert(diff: LineRangeMapping)`
  /// (`diffEditorWidget.ts`): replaces the mapping's `modified` line range with
  /// `original.getValueInRange(diff.original.toExclusiveRange())` on the
  /// modified editor, wrapped in the editor's undo stops.
  ///
  /// Upstream guards on `model.isDiffUpToDate`; the port computes the diff
  /// synchronously, so the guard is always satisfied. Returns whether the
  /// document changed (a read-only modified editor rejects the edit, like
  /// upstream's `executeEdits`).
  bool revert(DetailedLineRangeMapping diff) {
    if (_disposed) return false;
    return applyDiffRevertEdits(modifiedController, <DiffRevertEdit>[
      revertEditForMapping(diff, _currentOriginalLines()),
    ]);
  }

  /// Upstream `IDiffEditor.revertRangeMappings(diffs: RangeMapping[])`
  /// (`diffEditorWidget.ts`): one edit per inner range mapping, used by the
  /// selection revert of the glyph-margin button and the `diffEditor.revert`
  /// toolbar context.
  bool revertRangeMappings(List<RangeMapping> diffs) {
    if (_disposed) return false;
    return applyDiffRevertEdits(
      modifiedController,
      revertEditsForRangeMappings(diffs, _currentOriginalLines()),
    );
  }

  /// Upstream `IDiffEditor.revertFocusedRangeMappings()`
  /// (`diffEditorWidget.ts`): reverts every mapping whose modified line range
  /// intersects the modified editor's selection (or the collapsed cursor).
  ///
  /// Upstream additionally requires `modifiedEditor.hasTextFocus()`. The
  /// headless facade cannot observe pane focus, so the caller states it with
  /// [hasTextFocus]; a hosting `SemiDiffEditor` applies the same precondition
  /// when it handles the `diffEditor.revert` command.
  bool revertFocusedRangeMappings({bool hasTextFocus = true}) {
    if (_disposed || !hasTextFocus) return false;
    final Selection primary = modifiedController.primarySelection;
    return applyDiffRevertEdits(
      modifiedController,
      revertEditsForFocusedRangeMappings(
        mappings: _computeLinesDiff().changes,
        originalLines: _currentOriginalLines(),
        selectionRange: primary.getRange(),
      ),
    );
  }

  /// `diffEditor.toggleUseInlineViewWhenSpaceIsLimited`
  /// (`ToggleUseInlineViewWhenSpaceIsLimited` in `commands.ts`).
  ///
  /// Upstream's action flips the `diffEditor.useInlineViewWhenSpaceIsLimited`
  /// *configuration value*; the port's equivalent is the matching
  /// `DiffEditorOptions` field, so this method flips it and re-applies the
  /// layout state — `DiffEditorOptions.updateOptions` resets a temporary inline
  /// layout when that option changes, exactly as upstream does.
  void toggleUseInlineViewWhenSpaceIsLimited() {
    if (_disposed) return;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        useInlineViewWhenSpaceIsLimited:
            !_diffOptions.useInlineViewWhenSpaceIsLimited,
      ),
    );
  }

  /// `diffEditor.toggleShowMovedCodeBlocks` (`ToggleShowMovedCodeBlocks`).
  ///
  /// Flips `diffEditor.experimental.showMoves`. Moves are only requested when
  /// the effective layout is side by side (`diffEditorOptions.ts` `showMoves` =
  /// `experimental.showMoves && renderSideBySide`), which
  /// `getDiffComputationResult().moves` reflects.
  void toggleShowMovedCodeBlocks() {
    if (_disposed) return;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        experimental: _diffOptions.experimental.copyWith(
          showMoves: !_diffOptions.experimental.showMoves,
        ),
      ),
    );
  }

  /// Replaces the editor / diff options and re-applies them to the inner
  /// controllers and the layout state.
  ///
  /// Unlike upstream's partial `updateOptions`, a provided [diffOptions]
  /// replaces the previous diff options as a whole; use
  /// `diff.diffOptions.copyWith(...)` to change individual fields. Passing
  /// `null` keeps that group unchanged.
  void updateOptions({
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
  }) {
    if (_disposed) return;
    final DiffEditorOptions previousDiffOptions = _diffOptions;
    if (options != null) _editorOptions = options;
    if (diffOptions != null) {
      _diffOptions = diffOptions;
      // The simple-diff result depends on ignoreTrimWhitespace /
      // maxComputationTime as well as the text; drop the cache.
      _cachedSimpleOriginal = null;
      _cachedSimpleModified = null;
    }
    _applyControllerOptions();
    layoutController.updateOptions(_diffOptions);
    _syncSimpleDiff(notify: true);
    if (diffOptions != null) {
      // `diffEditorViewModel.ts` reads the diff provider from
      // `IDiffProviderFactoryService.createDiffProvider({diffAlgorithm})`, so
      // an algorithm change creates a new provider and recomputes the diff.
      // The port's provider keeps the algorithm as a mutable option
      // (`WorkerBasedDocumentDiffProvider.setOptions`) and fires
      // `onDidChange`, which makes the view model recompute.
      _syncDiffProviderAlgorithm(previousDiffOptions);
      _updateDiffModelOptions();
      // `diffEditorWidget.ts` `updateOptions` forwards the changed options to
      // the shared options object (`this._options.updateOptions(changedOptions)`);
      // a mounted `SemiDiffEditor` reads it through [diffOptionsHandle] and
      // re-applies the computation-class options in place.
      diffOptionsHandle.update(_diffOptions);
    }
    notifyListeners();
  }

  /// Pushes a `diffEditor.diffAlgorithm` change into the provider (upstream
  /// rebuilds the provider from the factory service instead).
  ///
  /// Only the port's own `DocumentDiffProvider` exposes the algorithm as an
  /// option (`setOptions`); for a caller-injected provider the algorithm is
  /// the caller's responsibility (upstream's factory creates one provider per
  /// algorithm too).
  void _syncDiffProviderAlgorithm(DiffEditorOptions previous) {
    if (previous.diffAlgorithm == _diffOptions.diffAlgorithm) return;
    final IDocumentDiffProvider provider = _diffProvider;
    if (provider is DocumentDiffProvider) {
      provider.setOptions(diffAlgorithm: _diffOptions.diffAlgorithm);
    }
  }

  /// Re-reads the computation options in the view model
  /// (`diffEditorViewModel.ts`: `ignoreTrimWhitespace`, `maxComputationTimeMs`,
  /// `showMoves`). Layout-only options only re-render.
  void _updateDiffModelOptions() {
    _diffViewModel?.updateOptions(
      options: _diffOptions,
      computeMoves:
          _diffOptions.experimental.showMoves && _diffOptions.renderSideBySide,
    );
  }

  void _onLayoutChanged() {
    if (!_disposed) notifyListeners();
  }

  /// `DiffEditorWidget.createViewModel(model)` result for a model pair.
  ///
  /// `computeMoves` is `diffEditorOptions.ts`'s `showMoves`
  /// (`experimental.showMoves && renderSideBySide`), the flag
  /// `diffEditorViewModel.ts` forwards to the provider.
  DiffEditorViewModel _createDiffViewModel(
    MonacoModel original,
    MonacoModel modified,
  ) => DiffEditorViewModel(
    model: DiffEditorModel(original: original, modified: modified),
    diffProvider: _diffProvider,
    options: _diffOptions,
    computeMoves:
        _diffOptions.experimental.showMoves && _diffOptions.renderSideBySide,
    debounce: diffDebounce,
  );

  /// `_diffModelSrc.set(...)`: swaps the view model, re-points both inner
  /// controllers at the new model pair and fires [onDidChangeModel].
  void _replaceDiffModel(
    DiffEditorViewModel? next, {
    required bool owned,
    required bool notifyModelChanged,
  }) {
    if (identical(_diffViewModel, next)) return;
    // `setDiffModel` accepts a typed view model; the port additionally has to
    // recover the `MonacoModel` handles (for `getModel()` and the controllers),
    // so validate before disposing the previous view model.
    final DiffEditorModel? nextModel = next?.model;
    final MonacoModel? nextOriginal = nextModel == null
        ? null
        : _requireMonacoModel(nextModel.original, 'original');
    final MonacoModel? nextModified = nextModel == null
        ? null
        : _requireMonacoModel(nextModel.modified, 'modified');

    final DiffEditorViewModel? previous = _diffViewModel;
    final void Function()? listener = _diffModelListener;
    if (previous != null && listener != null) {
      previous.onDidUpdateDiff.removeListener(listener);
    }
    if (previous != null && _ownsDiffModel) previous.dispose();
    _diffViewModel = next;
    _ownsDiffModel = owned;
    _diffModelListener = null;

    if (next != null) {
      _original = nextOriginal!;
      _modified = nextModified!;
      // `DiffEditorWidget.setDiffModel`: `if (currentModel?.model.original !==
      // vm?.model.original || currentModel?.model.modified !==
      // vm?.model.modified) this._options.resetWidthBasedLayout(tx);` — a new
      // model pair leaves a smooth-resize temporary inline layout.
      final bool documentsChanged =
          previous != null &&
          (!identical(
                previous.model.original.document,
                nextOriginal.document,
              ) ||
              !identical(
                previous.model.modified.document,
                nextModified.document,
              ));
      if (documentsChanged) layoutController.resetWidthBasedLayout();
      if (!identical(originalController.model, nextOriginal.document)) {
        originalController.setModel(
          nextOriginal.document,
          languageId: nextOriginal.languageId,
        );
      }
      if (!identical(modifiedController.model, nextModified.document)) {
        modifiedController.setModel(
          nextModified.document,
          languageId: nextModified.languageId,
        );
      }
      _cachedSimpleOriginal = null;
      _cachedSimpleModified = null;
      _diffModelListener = _handleDiffModelUpdated;
      next.onDidUpdateDiff.addListener(_diffModelListener!);
    }
    if (notifyModelChanged) {
      _onDidChangeModelNotifier.emit();
      notifyListeners();
    }
  }

  void _handleDiffModelUpdated() {
    if (!_disposed) _onDidUpdateDiffNotifier.emit();
  }

  /// Recovers the `MonacoModel` behind a view model's `DiffTextModel`.
  ///
  /// The view model's `model` is typed with the diff layer's `DiffTextModel`;
  /// `MonacoModel implements DiffTextModel`, so a model built through
  /// [createViewModel] always satisfies this. A view model built by a host over
  /// some other `DiffTextModel` cannot back the facade's `getModel()` /
  /// controllers, so it is rejected with a clear error.
  MonacoModel _requireMonacoModel(DiffTextModel model, String side) {
    if (model is MonacoModel) return model;
    throw ArgumentError.value(
      model,
      side,
      'MonacoDiffEditor.setDiffModel requires a view model over MonacoModel '
      'instances (create one with MonacoDiffEditor.createViewModel())',
    );
  }

  /// Applies the upstream `DiffEditorEditors` option mapping to both
  /// controllers.
  void _applyControllerOptions() {
    originalController.options = _diffControllerOptions(
      _editorOptions,
      _diffOptions,
      originalSide: true,
    );
    modifiedController.options = _diffControllerOptions(
      _editorOptions,
      _diffOptions,
      originalSide: false,
    );
  }

  /// 1:1: `isSimpleDiff` from `diffEditorOptions.ts` over the controllers'
  /// current text; only computed while `compactMode` is on.
  bool _syncSimpleDiff({bool notify = false}) {
    final bool simple = _diffOptions.compactMode ? _computeSimpleDiff() : false;
    layoutController.setSimpleDiff(simple, notify: notify);
    return simple;
  }

  bool _computeSimpleDiff() {
    final String originalValue = originalController.value;
    final String modifiedValue = modifiedController.value;
    if (_cachedSimpleOriginal == originalValue &&
        _cachedSimpleModified == modifiedValue) {
      return _cachedSimpleDiff;
    }
    _cachedSimpleOriginal = originalValue;
    _cachedSimpleModified = modifiedValue;
    final LinesDiff diff =
        LinesDiffComputers.resolve(_diffOptions.diffAlgorithm).computeDiff(
          _splitDiffLines(originalValue),
          _splitDiffLines(modifiedValue),
          ILinesDiffComputerOptions(
            ignoreTrimWhitespace: _diffOptions.ignoreTrimWhitespace,
            maxComputationTimeMs: _diffOptions.maxComputationTime,
            computeMoves: false,
            extendToSubwords: false,
          ),
        );
    _cachedSimpleDiff = isSimpleLineDiff(diff.changes);
    return _cachedSimpleDiff;
  }

  List<String> _currentOriginalLines() =>
      _splitDiffLines(originalController.value);

  List<String> _currentModifiedLines() =>
      _splitDiffLines(modifiedController.value);

  /// Computes the current diff with the effective `IDiffEditorOptions`
  /// (`ignoreTrimWhitespace`, `maxComputationTime`) like
  /// `DiffEditorViewModel` does.
  ///
  /// Moves are requested only when `experimental.showMoves` is on **and** the
  /// effective layout is side by side (`diffEditorOptions.ts` `showMoves`),
  /// which is also the flag fed to `computeMoves`.
  LinesDiff _computeLinesDiff({
    List<String>? originalLines,
    List<String>? modifiedLines,
  }) {
    final bool showMoves =
        _diffOptions.experimental.showMoves && renderSideBySide;
    return LinesDiffComputers.resolve(_diffOptions.diffAlgorithm).computeDiff(
      originalLines ?? _currentOriginalLines(),
      modifiedLines ?? _currentModifiedLines(),
      ILinesDiffComputerOptions(
        ignoreTrimWhitespace: _diffOptions.ignoreTrimWhitespace,
        maxComputationTimeMs: _diffOptions.maxComputationTime,
        computeMoves: showMoves,
        extendToSubwords: false,
      ),
    );
  }

  /// Byte-wise identity of the two documents, matching upstream's
  /// `_modelsAreIdentical` used for `IDiffComputationResult.identical`
  /// (`editorWebWorker.ts`): the computed diff alone is not enough because
  /// `ignoreTrimWhitespace` can hide whitespace-only differences.
  bool _linesIdentical(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// View state of one pane: the attached editor's full state when available
  /// (`SemiCodeEditorHandle.saveViewState`: selections, scroll, collapsed
  /// folds), else a headless fallback from the controller's selections plus the
  /// shared [scrollState].
  MonacoEditorViewState _savePaneViewState(
    SemiCodeEditorHandle handle,
    MonacoEditorController controller,
  ) {
    final MonacoEditorViewState? attached = handle.saveViewState();
    if (attached != null) return attached;
    return MonacoEditorViewState(
      selections: List<Selection>.unmodifiable(controller.selections),
      scrollTop: scrollState.scrollTop,
      scrollLeft: scrollState.scrollLeft,
    );
  }

  void _restorePaneViewState(
    SemiCodeEditorHandle handle,
    MonacoEditorController controller,
    MonacoEditorViewState state,
  ) {
    if (handle.isAttached) {
      handle.restoreViewState(state);
      return;
    }
    if (state.selections.isNotEmpty) {
      controller.setSelections(state.selections);
    }
    scrollState.setScrollPosition(top: state.scrollTop, left: state.scrollLeft);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // `DiffEditorWidget` disposes the `_diffModelSrc` ref (which owns the
    // `DiffEditorViewModel` it created). A caller-owned model adopted through
    // [setDiffModel] is left to its owner.
    final DiffEditorViewModel? viewModel = _diffViewModel;
    final void Function()? modelListener = _diffModelListener;
    if (viewModel != null && modelListener != null) {
      viewModel.onDidUpdateDiff.removeListener(modelListener);
    }
    if (viewModel != null && _ownsDiffModel) viewModel.dispose();
    _diffViewModel = null;
    _diffModelListener = null;
    if (_ownsDiffProvider && _diffProvider is DocumentDiffProvider) {
      _diffProvider.dispose();
    }
    _onDidChangeModelNotifier.dispose();
    _onDidUpdateDiffNotifier.dispose();
    layoutController.removeListener(_onLayoutChanged);
    if (_ownsLayout) layoutController.dispose();
    originalHandle.dispose();
    modifiedHandle.dispose();
    if (_ownsScrollState) scrollState.dispose();
    originalController.dispose();
    modifiedController.dispose();
    super.dispose();
  }
}

/// 1:1: upstream `DiffEditorEditors._updateAriaLabel`.
String _diffAriaLabel(String ariaLabel, bool verbose) {
  if (verbose) return '$ariaLabel$diffAccessibilityNavigationTip';
  return ariaLabel.replaceAll(diffAccessibilityNavigationTip, '');
}

/// Inner-editor options for a diff pane, mirroring upstream
/// `DiffEditorEditors._adjustOptionsForLeftHandSide` /
/// `_adjustOptionsForRightHandSide` / `_adjustOptionsForSubEditor`.
MonacoEditorOptions _diffControllerOptions(
  MonacoEditorOptions base,
  DiffEditorOptions diff, {
  required bool originalSide,
}) {
  final MonacoWordWrap? wrap = switch (diff.diffWordWrap) {
    DiffWordWrap.off => MonacoWordWrap.off,
    DiffWordWrap.on => MonacoWordWrap.on,
    DiffWordWrap.inherit => null,
  };
  final String aria = _diffAriaLabel(
    originalSide
        ? (diff.originalAriaLabel ?? base.ariaLabel)
        : (diff.modifiedAriaLabel ?? base.ariaLabel),
    diff.accessibilityVerbose,
  );
  return base.copyWith(
    // Original: `!originalEditable`; modified: the editor options' readOnly.
    readOnly: originalSide ? !diff.originalEditable : base.readOnly,
    // `wordWrapOverride1 = diffWordWrap`; `inherit` keeps the editor value.
    wordWrap: wrap ?? base.wordWrap,
    // `_adjustOptionsForSubEditor`: folding disabled, minimap disabled,
    // `codeLens = diffCodeLens`, sticky scroll disabled while unchanged
    // regions are hidden.
    folding: false,
    minimap: false,
    codeLens: diff.diffCodeLens,
    stickyScroll: diff.hideUnchangedRegions.enabled ? false : base.stickyScroll,
    ariaLabel: aria,
  );
}

List<String> _splitDiffLines(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

class MonacoMultiFileDiffEditor {
  MonacoMultiFileDiffEditor(this.editors);

  final List<MonacoDiffEditor> editors;

  void dispose() {
    for (final MonacoDiffEditor editor in editors) {
      editor.dispose();
    }
  }
}

/// One token from [Monaco.tokenize].
///
/// For tokens produced by a registered language tokenizer (the real path):
/// * [type] is the canonical token class with the language postfix stripped
///   (`keyword`, `delimiter.parenthesis`, `string.key`, ...), or `text` for
///   unscoped text;
/// * [scope] is the upstream scoped token type including the postfix
///   (`keyword.ts`, `delimiter.parenthesis.ts`, `tag.css`, ...), or null for
///   unscoped text;
/// * [language] is the token's language postfix (`ts`, `css`, ...), or null
///   for unscoped text. Embedded-language tokens (CSS inside HTML `<style>`)
///   keep their own postfix, which also appears in [type] (`tag.css`);
/// * [isFallback] is false.
///
/// For a language without a registered tokenizer, tokens come from upstream's
/// null tokenization (`nullTokenize` through `getSafeTokenizationSupport` in
/// `standalone/browser/standaloneEditor.ts`): exactly one token per line,
/// [type] is `text` (upstream's empty token type, StandardTokenType.Other),
/// [scope] and [language] are null, and [isFallback] is **true**. The token
/// covers the whole line (`[0, lineLength)`, like
/// `LineTokens.convertToEndOffset`), and an empty line yields one zero-length
/// token (upstream never returns an empty token list).
class MonacoToken {
  const MonacoToken({
    required this.text,
    required this.startIndex,
    required this.endIndex,
    required this.type,
    this.scope,
    this.language,
    this.isFallback = false,
  });

  final String text;
  final int startIndex;
  final int endIndex;
  final String type;

  /// Upstream scoped token type (`keyword.ts`, `string.key.json`, ...), or
  /// null for unscoped text and for fallback tokens.
  final String? scope;

  /// Language postfix of the token (`ts`, `js`, `css`, `json`, `html`), or null
  /// for unscoped text and for fallback tokens.
  final String? language;

  /// True when this token came from upstream's null-tokenization fallback
  /// (`nullTokenize`) instead of a registered language tokenizer, i.e. the
  /// requested language has no registered tokenizer.
  final bool isFallback;

  @override
  String toString() =>
      '$startIndex-$endIndex:$type${scope == null ? '' : '[$scope]'}'
      '${isFallback ? '(fallback)' : ''}';
}

/// Where [Monaco.tokenizeResult]'s tokens came from.
enum MonacoTokenizationSource {
  /// A real language tokenizer registered in [Monaco.tokenizers] produced the
  /// tokens. This includes `plaintext`, whose real tokenizer emits no scopes
  /// (one `text` token per non-empty line), matching upstream `nullTokenize`.
  languageTokenizer,

  /// No tokenizer is registered for the language, so upstream's null
  /// tokenization ran (`nullTokenize`, fed to `monaco.editor.tokenize` by
  /// `getSafeTokenizationSupport` in
  /// `standalone/browser/standaloneEditor.ts`): one `text`/`Other` token per
  /// line covering the whole line. Every token has
  /// [MonacoToken.isFallback] set to true. (`null` is a Dart literal, hence the
  /// port name `nullTokenization`.)
  nullTokenization,
}

/// Source-aware result of [Monaco.tokenizeResult].
class MonacoTokenizationResult {
  const MonacoTokenizationResult({
    required this.languageId,
    required this.source,
    required this.tokens,
  });

  final String languageId;
  final MonacoTokenizationSource source;
  final List<MonacoToken> tokens;

  /// Whether the null-tokenization fallback was used (no registered
  /// tokenizer).
  bool get usedFallback => source != MonacoTokenizationSource.languageTokenizer;
}

/// Upstream `createMonacoEditorAPI()` result shape: a thin namespace over
/// [Monaco] with the editor namespace's most used entry points.
class MonacoEditorAPI {
  MonacoEditorAPI(this._monaco);

  final Monaco _monaco;

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) => _monaco.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoModel? getModel(String id) => _monaco.getModel(id);
  Iterable<MonacoModel> getModels() => _monaco.getModels();
  void setModelLanguage(MonacoModel model, String languageId) =>
      _monaco.setModelLanguage(model, languageId);

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) => _monaco.setModelMarkers(model, owner, markers);

  void removeAllMarkers({MonacoModel? model, String? owner}) =>
      _monaco.removeAllMarkers(model: model, owner: owner);

  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => _monaco.getModelMarkers(
    model,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Model/marker events, matching the upstream `monaco.editor` namespace.
  MonacoEvent<MonacoModel> get onDidCreateModel => _monaco.onDidCreateModel;
  MonacoEvent<MonacoModel> get onWillDisposeModel => _monaco.onWillDisposeModel;
  MonacoEvent<(MonacoModel, String)> get onDidChangeModelLanguage =>
      _monaco.onDidChangeModelLanguage;
  MonacoEvent<MonacoModel?> get onDidChangeMarkers =>
      _monaco.onDidChangeMarkers;

  MonacoEditorController create({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
  }) => _monaco.createEditor(
    text: text,
    languageId: languageId,
    options: options,
    model: model,
  );

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    Duration diffDebounce = Duration.zero,
  }) => _monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
    diffOptions: diffOptions,
    layoutController: layoutController,
    diffDebounce: diffDebounce,
  );

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => _monaco.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => _monaco.setTheme(id);

  /// Upstream `monaco.editor.registerLinkOpener`
  /// (`standaloneEditor.ts:444-454,567`): same registration lifecycle and
  /// order as [Monaco.registerLinkOpener] (last registered runs first;
  /// dispose the returned subscription to unregister).
  MonacoSubscription registerLinkOpener(MonacoLinkOpener opener) =>
      _monaco.registerLinkOpener(opener);

  /// Upstream `monaco.editor.registerEditorOpener`
  /// (`standaloneEditor.ts:479-497,569`): same registration lifecycle and
  /// order as [Monaco.registerEditorOpener] (last registered runs first;
  /// dispose the returned subscription to unregister).
  MonacoSubscription registerEditorOpener(MonacoCodeEditorOpener opener) =>
      _monaco.registerEditorOpener(opener);

  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) =>
      _monaco.addCommand(descriptor);

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) => _monaco.registerCommand(id, handler, allowReadOnly: allowReadOnly);
}

class Monaco {
  /// Convenience global instance; callers may also construct their own.
  static final Monaco instance = Monaco();

  final MonacoModelService models = MonacoModelService();
  final MarkerService markers = MarkerService();

  /// Registry of real language tokenizers (`languageId -> support`).
  ///
  /// Built-ins (JSON/JSONC, plaintext, TypeScript, JavaScript, CSS, HTML) are
  /// registered by the constructor. Register a custom language with
  /// [registerTokenizer] (or `tokenizers.register(...)`); a language without
  /// a registered tokenizer uses upstream's null tokenization, which
  /// [tokenizeResult] reports as
  /// [MonacoTokenizationSource.nullTokenization] and whose single-per-line
  /// `text` tokens carry `isFallback: true`.
  final LanguageTokenizationRegistry tokenizers =
      LanguageTokenizationRegistry();
  final Map<String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>
  _commands =
      <String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>{};
  final List<KeybindingRule> _keybindingRules = <KeybindingRule>[];
  final ValueNotifier<int> _keybindingRevision = ValueNotifier<int>(0);
  final List<MonacoEditorController> _editors = <MonacoEditorController>[];
  final Set<MonacoEditorController> _attachedEditors =
      <MonacoEditorController>{};

  /// Commands this facade registered on each attached controller through
  /// [attachEditor]; [detachEditor] removes exactly those so a widget that
  /// detaches does not leave global commands behind on a host-owned controller.
  final Map<MonacoEditorController, Set<String>> _attachedCommandIds =
      <MonacoEditorController, Set<String>>{};

  /// Option-change listeners that mirror
  /// `MonacoEditorOptions.maxTokenizationLineLength` of controllers created or
  /// attached by this facade into [tokenizers]. See
  /// [_observeMaxTokenizationLineLength].
  final Map<MonacoEditorController, MonacoEditorListener>
      _tokenLimitOptionListeners =
      <MonacoEditorController, MonacoEditorListener>{};
  final List<MonacoDiffEditor> _diffEditors = <MonacoDiffEditor>[];

  /// Registered link openers, most recently registered first. Upstream
  /// `registerLinkOpener` -> `OpenerService.registerOpener` unshifts into
  /// `_openers` (`standaloneEditor.ts:444-454`, `openerService.ts:167-170`),
  /// so "the handler that was registered last will be called first".
  final List<_OpenerRegistration<MonacoLinkOpener>> _linkOpeners =
      <_OpenerRegistration<MonacoLinkOpener>>[];

  /// Registered code-editor openers, most recently registered first. Upstream
  /// `registerEditorOpener` -> `CodeEditorService.registerCodeEditorOpenHandler`
  /// unshifts into `_codeEditorOpenHandlers`
  /// (`standaloneEditor.ts:479-497`, `abstractCodeEditorService.ts:282-295`).
  final List<_OpenerRegistration<MonacoCodeEditorOpener>> _editorOpeners =
      <_OpenerRegistration<MonacoCodeEditorOpener>>[];
  MonacoModel? _disposingModel;

  final MonacoEvent<MonacoEditorController> onDidCreateEditor =
      MonacoEvent<MonacoEditorController>();
  final MonacoEvent<MonacoDiffEditor> onDidCreateDiffEditor =
      MonacoEvent<MonacoDiffEditor>();
  final MonacoEvent<MonacoModel> onDidCreateModel = MonacoEvent<MonacoModel>();
  final MonacoEvent<MonacoModel> onWillDisposeModel =
      MonacoEvent<MonacoModel>();
  final MonacoEvent<(MonacoModel, String)> onDidChangeModelLanguage =
      MonacoEvent<(MonacoModel, String)>();
  final MonacoEvent<MonacoModel?> onDidChangeMarkers =
      MonacoEvent<MonacoModel?>();

  Monaco() {
    registerBuiltinTokenizers(tokenizers);
    models.addCreateListener(onDidCreateModel.emit);
    models.addWillDisposeListener(onWillDisposeModel.emit);
    models.addLanguageListener((MonacoModel model, String language) {
      for (final MonacoEditorController controller in <MonacoEditorController>{
        ..._editors,
        ..._attachedEditors,
      }) {
        if (identical(controller.model, model.document)) {
          controller.languageId = language;
        }
      }
      onDidChangeModelLanguage.emit((model, language));
    });
    markers.addChangeListener(_handleMarkerChange);
  }

  /// Maps a marker resource key back to its model. Markers published through
  /// this facade are keyed by [MonacoModel.document] (the accepted
  /// `Document`-key shape), so resources are matched by document identity.
  /// Other keys (a bare URI string, a `Uri`, or a non-model `Document`) are
  /// still valid resources, but their change events report null.
  MonacoModel? _modelForResource(Object resource) {
    if (_disposingModel != null &&
        identical(_disposingModel!.document, resource)) {
      return _disposingModel;
    }
    for (final MonacoModel model in models.models) {
      if (identical(model.document, resource)) return model;
    }
    return null;
  }

  /// Forwards marker changes to [onDidChangeMarkers], one event per affected
  /// resource. The payload is the owning [MonacoModel], or null when the
  /// resource is not one of this facade's models. Unlike upstream's
  /// `readonly URI[]` payload (an accepted API-shape difference), the event
  /// still fires only for actual changes and never twice for one operation.
  void _handleMarkerChange(MarkerChange change) {
    for (final Object resource in change.resources) {
      onDidChangeMarkers.emit(_modelForResource(resource));
    }
  }

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => MonacoThemes.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => MonacoThemes.setTheme(id);

  /// Toggles between the current theme and its high-contrast counterpart;
  /// subsequent calls restore the previously active theme. Dart equivalent of
  /// the upstream `editor.action.toggleHighContrast` action.
  void toggleHighContrast() => MonacoThemes.toggleHighContrast();

  /// Enables/disables automatic high-contrast theme switching from a
  /// platform/host high-contrast signal.
  void setAutoDetectHighContrast(bool autoDetect) =>
      MonacoThemes.setAutoDetectHighContrast(autoDetect);

  /// Reports a host/platform high-contrast state; while auto-detection is
  /// enabled this switches the active theme to its high-contrast counterpart
  /// (or back) while preserving the dark/light base.
  void setHighContrastActive(bool active) =>
      MonacoThemes.setHighContrastActive(active);

  bool get isHighContrastActive => MonacoThemes.highContrastActive;

  bool get autoDetectHighContrast => MonacoThemes.autoDetectHighContrast;

  /// Font metrics are re-measured by the widgets on rebuild; the facade hook is
  /// kept for API parity and does not need to invalidate a global cache.
  void remeasureFonts() {}

  List<KeybindingRule> get keybindingRules =>
      List<KeybindingRule>.unmodifiable(_keybindingRules);

  /// Changes whenever a global keybinding is added or removed.
  ValueListenable<int> get keybindingRevision => _keybindingRevision;

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) {
    _commands[id] = (handler: handler, allowReadOnly: allowReadOnly);
    for (final MonacoEditorController controller in <MonacoEditorController>{
      ..._editors,
      ..._attachedEditors,
    }) {
      controller.registerCommand(id, handler, allowReadOnly: allowReadOnly);
    }
    // Attached widgets own their controller's command set; remember which ids
    // the facade pushed so detaching can take them back out.
    for (final MonacoEditorController controller in _attachedEditors) {
      (_attachedCommandIds[controller] ??= <String>{}).add(id);
    }
  }

  /// Removes a facade command from the registry and from every live controller.
  ///
  /// Mirrors disposing the registration returned by upstream `addCommand`:
  /// after this call no editor can run [id] through the facade registration.
  void _unregisterCommand(String id) {
    _commands.remove(id);
    for (final MonacoEditorController controller in <MonacoEditorController>{
      ..._editors,
      ..._attachedEditors,
    }) {
      controller.unregisterCommand(id);
    }
    for (final Set<String> ids in _attachedCommandIds.values) {
      ids.remove(id);
    }
  }

  /// Registers a command and optionally its keybindings in one call.
  MonacoSubscription addEditorAction({
    required String id,
    required MonacoEditorCommandHandler handler,
    bool allowReadOnly = false,
    Iterable<KeybindingRule>? keybindings,
  }) {
    registerCommand(id, handler, allowReadOnly: allowReadOnly);
    final MonacoSubscription? keybindingSubscription = keybindings == null
        ? null
        : addKeybindingRules(keybindings);
    return MonacoSubscription(() {
      _unregisterCommand(id);
      keybindingSubscription?.dispose();
    });
  }

  /// Upstream `addCommand` shape.
  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) {
    registerCommand(
      descriptor.id,
      descriptor.handler,
      allowReadOnly: descriptor.allowReadOnly,
    );
    return MonacoSubscription(() {
      _unregisterCommand(descriptor.id);
    });
  }

  MonacoSubscription addKeybindingRule(KeybindingRule rule) {
    final KeybindingRule effective = _withGlobalWeight(rule);
    _keybindingRules.add(effective);
    _keybindingRevision.value++;
    return MonacoSubscription(() {
      if (_keybindingRules.remove(effective)) _keybindingRevision.value++;
    });
  }

  MonacoSubscription addKeybindingRules(Iterable<KeybindingRule> rules) {
    final List<KeybindingRule> added = <KeybindingRule>[
      for (final KeybindingRule rule in rules) _withGlobalWeight(rule),
    ];
    _keybindingRules.addAll(added);
    if (added.isNotEmpty) _keybindingRevision.value++;
    return MonacoSubscription(() {
      bool changed = false;
      for (final KeybindingRule rule in added) {
        changed = _keybindingRules.remove(rule) || changed;
      }
      if (changed) _keybindingRevision.value++;
    });
  }

  KeybindingRule _withGlobalWeight(KeybindingRule rule) => KeybindingRule(
    rule.chord,
    rule.commandId,
    when: rule.when,
    weight: rule.weight < 1000 ? 1000 : rule.weight,
    nextChord: rule.nextChord,
  );

  /// Port of standalone `updateConfigurationService(configurationService,
  /// options, false)` for `editor.maxTokenizationLineLength`
  /// (`standaloneCodeEditor.ts:457/495`, `standaloneServices.ts:801-820`):
  /// creating or updating an editor updates the standalone-global
  /// configuration value the tokenizers read (`monarchLexer.ts:430-437`,
  /// `textMateTokenizationFeatureImpl.ts:305-331`). The port keeps one value
  /// per [tokenizers] registry, so the most recent created/attached editor or
  /// option update wins, like the shared `StandaloneConfigurationService`.
  void _syncMaxTokenizationLineLength(MonacoEditorOptions options) {
    tokenizers.maxTokenizationLineLength = options.maxTokenizationLineLength;
  }

  /// Mirrors [controller]'s `maxTokenizationLineLength` option into
  /// [tokenizers] now and on later option changes. Registers the listener at
  /// most once per controller.
  void _observeMaxTokenizationLineLength(MonacoEditorController controller) {
    _syncMaxTokenizationLineLength(controller.options);
    if (_tokenLimitOptionListeners.containsKey(controller)) return;
    void listener(MonacoEditorChange change) {
      if (change.options) {
        _syncMaxTokenizationLineLength(controller.options);
      }
    }

    _tokenLimitOptionListeners[controller] = listener;
    controller.addListener(listener);
  }

  /// Stops mirroring [controller]'s option changes (detach / dispose). The
  /// registry keeps the last value, as upstream's configuration service does.
  void _stopObservingMaxTokenizationLineLength(
    MonacoEditorController controller,
  ) {
    final MonacoEditorListener? listener =
        _tokenLimitOptionListeners.remove(controller);
    if (listener != null) controller.removeListener(listener);
  }

  /// Connect a widget-owned or host-owned controller to this facade's globals.
  void attachEditor(MonacoEditorController controller) {
    _observeMaxTokenizationLineLength(controller);
    _attachedEditors.add(controller);
    final Set<String> attachedIds = _attachedCommandIds[controller] ??=
        <String>{};
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
      attachedIds.add(entry.key);
    }
    MonacoModel? model;
    for (final MonacoModel candidate in models.models) {
      if (identical(candidate.document, controller.model)) {
        model = candidate;
        break;
      }
    }
    if (model != null) controller.languageId = model.languageId;
  }

  void detachEditor(MonacoEditorController controller) {
    _stopObservingMaxTokenizationLineLength(controller);
    _attachedEditors.remove(controller);
    final Set<String>? attachedIds = _attachedCommandIds.remove(controller);
    if (attachedIds != null) {
      for (final String id in attachedIds) {
        controller.unregisterCommand(id);
      }
    }
  }

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) => models.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoModel? getModel(String id) => models.getModel(id);
  Iterable<MonacoModel> getModels() => models.models;

  void setModelLanguage(MonacoModel model, String languageId) =>
      models.setModelLanguage(model, languageId);

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) {
    this.markers.setMarkers(model.document, owner, markers);
  }

  /// Upstream `removeAllMarkers(owner)` clears that owner across every
  /// resource. With a [model] it only clears that model (all owners unless
  /// [owner] is given); with neither it clears every marker. No event fires
  /// when nothing changed.
  void removeAllMarkers({MonacoModel? model, String? owner}) {
    if (model != null) {
      markers.removeAll(model.document, owner: owner);
    } else if (owner != null) {
      markers.removeOwner(owner);
    } else {
      markers.clear();
    }
  }

  /// Upstream `getModelMarkers(filter)`: markers for [model], optionally
  /// filtered by [owner], a single [severity], a set of [severities] or a
  /// [take] limit.
  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => markers.markersFor(
    model.document,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Upstream `destroyModel(uri)` + standalone cleanup: disposes the model
  /// (firing `onWillDisposeModel` once, after it left the service) and clears
  /// its markers. The marker change event still identifies the disposed model
  /// while the cleanup runs.
  void disposeModel(MonacoModel model) {
    if (identical(models.getModel(model.id), model)) {
      models.removeModel(model.id);
    } else if (!model.isDisposed) {
      // A stale or foreign model: never destroy a different model that
      // happens to own the same URI now.
      model.dispose();
    }
    final MonacoModel? previous = _disposingModel;
    _disposingModel = model;
    try {
      markers.removeAll(model.document);
    } finally {
      _disposingModel = previous;
    }
    if (!model.isDisposed) model.dispose();
  }

  MonacoEditorController createEditor({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) {
    // Upstream editor creation with an existing model keeps the model's
    // language; an explicit `languageId` still wins.
    final String resolvedLanguageId =
        languageId ??
        (model == null ? null : _modelForResource(model)?.languageId) ??
        'plaintext';
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      languageId: resolvedLanguageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
    );
    _observeMaxTokenizationLineLength(controller);
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
    }
    _editors.add(controller);
    onDidCreateEditor.emit(controller);
    return controller;
  }

  List<MonacoEditorController> getEditors() =>
      List<MonacoEditorController>.unmodifiable(_editors);

  void disposeEditor(MonacoEditorController controller) {
    _stopObservingMaxTokenizationLineLength(controller);
    _editors.remove(controller);
    controller.dispose();
  }

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    EditorScrollState? scrollState,
    Duration diffDebounce = Duration.zero,
  }) {
    final MonacoEditorOptions editorOptions =
        options ?? MonacoEditorOptions.defaults;
    final DiffEditorOptions diff = diffOptions ?? DiffEditorOptions();
    final MonacoEditorController originalController = createEditor(
      model: original.document,
      languageId: original.languageId,
      options: _diffControllerOptions(editorOptions, diff, originalSide: true),
    );
    final MonacoEditorController modifiedController = createEditor(
      model: modified.document,
      languageId: modified.languageId,
      options: _diffControllerOptions(editorOptions, diff, originalSide: false),
    );
    final MonacoDiffEditor editor = MonacoDiffEditor(
      original: original,
      modified: modified,
      originalController: originalController,
      modifiedController: modifiedController,
      options: editorOptions,
      diffOptions: diff,
      layoutController: layoutController,
      scrollState: scrollState,
      diffDebounce: diffDebounce,
    );
    _diffEditors.add(editor);
    onDidCreateDiffEditor.emit(editor);
    return editor;
  }

  List<MonacoDiffEditor> getDiffEditors() =>
      List<MonacoDiffEditor>.unmodifiable(_diffEditors);

  MonacoMultiFileDiffEditor createMultiFileDiffEditor({
    required List<MonacoModel> originalModels,
    required List<MonacoModel> modifiedModels,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
  }) {
    final int count = originalModels.length < modifiedModels.length
        ? originalModels.length
        : modifiedModels.length;
    return MonacoMultiFileDiffEditor(<MonacoDiffEditor>[
      for (int i = 0; i < count; i++)
        createDiffEditor(
          original: originalModels[i],
          modified: modifiedModels[i],
          options: options,
          diffOptions: diffOptions,
        ),
    ]);
  }

  /// DOM-specific in upstream; Flutter has no DOM worker implementation.
  Never createWebWorker() => throw UnsupportedError(
    'createWebWorker is not supported by the Flutter editor port; '
    'use a Dart isolate or a custom language service.',
  );

  /// DOM-specific in upstream; unavailable without a browser DOM.
  Never colorizeElement() => throw UnsupportedError(
    'colorizeElement needs a browser DOM element; use tokenize/colorize '
    'strings in Flutter.',
  );

  /// Escaped HTML view of a line/string, useful for non-widget hosts.
  ///
  /// Every token becomes `<span class="mtk-<type>">...</span>`, where `<type>`
  /// is the canonical token class ([MonacoToken.type]): real tokenizer classes
  /// such as `keyword`, `delimiter.parenthesis`, `string.key`, `tag`,
  /// `attribute.value.hex`, or `text` for the null-tokenization fallback of
  /// an unregistered language. Un-tokenized gaps (line breaks in real
  /// tokenizer output) are emitted as escaped plain text, so the returned HTML
  /// reproduces the input text when stripped, except that tabs are expanded to
  /// spaces at [tabSize] tab stops (see below).
  ///
  /// Null-tokenization fallback tokens (no language tokenizer registered, and
  /// `allowFallback` left true) additionally carry the `mtk-fallback` class,
  /// so consumers can tell the upstream null fallback from a real language
  /// token.
  ///
  /// Tabs are expanded to spaces at [tabSize] column tab stops before the
  /// spans are emitted, the way upstream `Colorizer.colorize` renders through
  /// `renderViewLine` (`viewLineRenderer.ts` `_renderLine`): a tab at visible
  /// column `c` produces `tabSize - (c % tabSize)` spaces, the visible column
  /// advances by the produced width (full-width characters advance it by two,
  /// `strings.isFullWidthCharacter`), and it restarts at every line break.
  /// [tabSize] defaults to 4, which is what upstream `Colorizer.colorize` uses
  /// when `IColorizerOptions.tabSize` is absent or not a number
  /// (`standalone/browser/colorizer.ts:54-57`). A numeric value is used
  /// literally (upstream checks `typeof options.tabSize === 'number'`, not
  /// `|| 4`), so a non-positive [tabSize] makes tabs expand to zero spaces,
  /// matching the upstream renderer whose `for (... <= producedCharacters)`
  /// loop emits nothing for a non-positive width.
  ///
  /// A leading UTF-8 BOM (`U+FEFF`) is stripped before tokenizing and
  /// rendering, like upstream `Colorizer.colorize`
  /// (`standalone/browser/colorizer.ts:59-61`
  /// `if (strings.startsWithUTF8BOM(text)) text = text.substr(1);`): the BOM
  /// is absent from the returned HTML, and a tab directly after it starts at
  /// visible column 0. Only one leading BOM is stripped; a BOM elsewhere in
  /// the text is tokenized and rendered like any other character. The
  /// [tokenizeResult]/[tokenize] path does not strip the BOM, matching
  /// upstream `monaco.editor.tokenize` (`standaloneEditor.ts:386-397`), which
  /// splits the text as given.
  String colorize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
    int tabSize = 4,
  }) {
    final String source = startsWithUTF8BOM(text) ? text.substring(1) : text;
    final List<MonacoToken> tokens = tokenizeResult(
      source,
      languageId: languageId,
      allowFallback: allowFallback,
    ).tokens;
    return _renderColorizedText(source, tokens, tabSize);
  }

  /// Renders [tokens] (document-relative ranges over [text]) as escaped HTML
  /// with tabs expanded at [tabSize] column tab stops.
  ///
  /// Shared by [colorize] and [colorizeModelLine] so both use the same
  /// token-class mapping, escaping and tab-column state.
  String _renderColorizedText(
    String text,
    List<MonacoToken> tokens,
    int tabSize,
  ) {
    final StringBuffer out = StringBuffer();
    final _TabExpandWriter writer = _TabExpandWriter(tabSize);
    int cursor = 0;
    for (final MonacoToken token in tokens) {
      if (token.startIndex > cursor) {
        writer.writeHtml(out, text, cursor, token.startIndex);
      }
      final String classes = token.isFallback
          ? 'mtk-${token.type} mtk-fallback'
          : 'mtk-${token.type}';
      out.write('<span class="$classes">');
      writer.writeHtml(out, text, token.startIndex, token.endIndex);
      out.write('</span>');
      cursor = token.endIndex;
    }
    if (cursor < text.length) {
      writer.writeHtml(out, text, cursor, text.length);
    }
    return out.toString();
  }

  /// Colorizes line [lineNumber] (1-based; clamped to the model's line count)
  /// of [model] with [model]'s language tokenizer.
  ///
  /// The line is tokenized from line 1 through [lineNumber], carrying the
  /// tokenizer state between lines like upstream `Colorizer.colorizeModelLine`
  /// (`standalone/browser/colorizer.ts:104-109`), which calls
  /// `model.tokenization.forceTokenization(lineNumber)` and then renders
  /// `model.tokenization.getLineTokens(lineNumber)` inflated. Upstream
  /// `forceTokenization` tokenizes every invalid line from the first one up to
  /// the requested line (`tokenizerSyntaxTokenBackend.ts:258-262`,
  /// `textModelTokens.ts:59-75`), so a block comment or template literal
  /// opened on an earlier line keeps its token class on this line. Each line
  /// goes through the registry's safe tokenizer (upstream `safeTokenize`,
  /// `textModelTokens.ts:426-443`: an unknown language, an over-long line or
  /// a throwing tokenizer falls back to null tokenization and keeps the
  /// incoming state).
  ///
  /// [tabSize] is forwarded to [colorize] so tabs expand at the requested tab
  /// stops (upstream `Colorizer.colorizeModelLine` passes its `tabSize`
  /// argument, default 4, to `colorizeLine`;
  /// `standalone/browser/colorizer.ts:101-108`, `standaloneEditor.ts:363-366`).
  /// Unlike [colorize], the line is not BOM-stripped: upstream
  /// `colorizeModelLine` renders `model.getLineContent(lineNumber)` directly,
  /// and model content excludes the BOM (the piece tree captures it separately
  /// at creation), so a BOM never shifts tab columns in a model line.
  String colorizeModelLine(
    MonacoModel model,
    int lineNumber, {
    int tabSize = 4,
  }) {
    final int line = lineNumber.clamp(1, model.document.getLineCount());
    final String content = model.document.getLineContent(line);
    final String languageId = model.languageId;
    // Rebuild the token state from line 1 up to the requested line, exactly
    // like `updateTokensUntilLine(builder, lineNumber)`: lines are tokenized
    // in order without their EOL and each line's end state feeds the next.
    final StringBuffer prefix = StringBuffer();
    for (int n = 1; n < line; n++) {
      prefix
        ..write(model.document.getLineContent(n))
        ..write('\n');
    }
    prefix.write(content);
    final TokenizedDocument document = tokenizers.safeTokenize(
      prefix.toString(),
      languageId: languageId,
    );
    final List<MonacoToken> tokens = <MonacoToken>[
      for (final TokenizedToken token in document.lines[line - 1].tokens)
        MonacoToken(
          text: content.substring(token.startIndex, token.endIndex),
          startIndex: token.startIndex,
          endIndex: token.endIndex,
          type: token.type,
          scope: token.scope.isEmpty ? null : token.scope,
          language: token.language.isEmpty ? null : token.language,
          isFallback: !tokenizers.isRegistered(languageId),
        ),
    ];
    return _renderColorizedText(content, tokens, tabSize);
  }

  /// Registers a real language tokenizer for [languageId] (or replaces the
  /// existing one). Also available as `tokenizers.register(...)`.
  void registerTokenizer(String languageId, TokenizationSupport support) =>
      tokenizers.register(languageId, support);

  /// Unregisters the tokenizer for [languageId]; returns true when one was
  /// registered. After unregistering, [tokenize] for that language uses
  /// upstream's null tokenization (or throws with `allowFallback: false`).
  bool unregisterTokenizer(String languageId) =>
      tokenizers.unregister(languageId) != null;

  /// Whether a real language tokenizer is registered for [languageId].
  bool hasTokenizer(String languageId) => tokenizers.isRegistered(languageId);

  /// The standalone `editor.maxTokenizationLineLength` value used by
  /// [tokenizers] (default 20000, `editorConfigurationSchema.ts:94`).
  ///
  /// This is the port's equivalent of the standalone configuration value that
  /// `MonacoEditorOptions.maxTokenizationLineLength` updates on editor
  /// creation/update in upstream (`standaloneServices.ts:801-820`). It is
  /// mirrored automatically from editors created with [createEditor] or
  /// attached with [attachEditor]; set it directly for [tokenize]/[colorize]
  /// calls made without an editor. A line whose length is at or above the
  /// value is not tokenized: upstream `MonarchTokenizer`
  /// (`monarchLexer.ts:480/489`) and `TokenizationSupportWithLineLimit`
  /// (`tokenizationSupportWithLineLimit.ts:40`) return the null tokenization
  /// for it (one whole-line `Other` token, incoming state kept).
  int get maxTokenizationLineLength => tokenizers.maxTokenizationLineLength;
  set maxTokenizationLineLength(int value) =>
      tokenizers.maxTokenizationLineLength = value;

  /// Tokenizes [text] and reports which implementation produced the tokens.
  ///
  /// A registered tokenizer (see [tokenizers], [registerTokenizer]) is used
  /// for [languageId]; the result source is
  /// [MonacoTokenizationSource.languageTokenizer] and tokens are per-line
  /// (never spanning `\n`), carrying both the canonical `type` and the
  /// upstream `scope`/`language`.
  ///
  /// When no tokenizer is registered, upstream's null tokenization runs
  /// (`getSafeTokenizationSupport` -> `nullTokenize`): exactly one token per
  /// line (an empty line yields one zero-length token), typed `text`
  /// (upstream's empty token type, StandardTokenType.Other), covering
  /// `[0, lineLength)`. Those tokens are marked
  /// [MonacoToken.isFallback] == true and the result source is
  /// [MonacoTokenizationSource.nullTokenization]; they must not be mistaken for
  /// a language tokenizer. Pass `allowFallback: false` (a port-only guard —
  /// upstream always uses the safe support) to fail instead.
  MonacoTokenizationResult tokenizeResult(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) {
    final TokenizedDocument? document = tokenizers.tokenize(
      text,
      languageId: languageId,
    );
    if (document != null) {
      return _monacoTokenizationResult(
        text,
        document,
        languageId: languageId,
        source: MonacoTokenizationSource.languageTokenizer,
        isFallback: false,
      );
    }
    if (!allowFallback) {
      throw StateError(
        'No language tokenizer is registered for "$languageId"; '
        'register one with Monaco.registerTokenizer or allow the fallback.',
      );
    }
    // Upstream `getSafeTokenizationSupport(languageId)` returns the safe
    // support whose `tokenize` is `nullTokenize`, and `tokenize(text)` loops
    // over `splitLines(text)` carrying `NullState`; every line, including an
    // empty one, gets exactly one token that
    // `LineTokens.convertToEndOffset` closes at the line end.
    return _monacoTokenizationResult(
      text,
      tokenizers.safeTokenize(text, languageId: languageId),
      languageId: languageId,
      source: MonacoTokenizationSource.nullTokenization,
      isFallback: true,
    );
  }

  /// Maps a [TokenizedDocument] onto document-relative [MonacoToken]s.
  ///
  /// [isFallback] marks tokens that did not come from a registered language
  /// tokenizer (the null-tokenization fallback).
  MonacoTokenizationResult _monacoTokenizationResult(
    String text,
    TokenizedDocument document, {
    required String languageId,
    required MonacoTokenizationSource source,
    required bool isFallback,
  }) {
    final List<MonacoToken> tokens = <MonacoToken>[];
    for (final TokenizedToken token in document.flatTokens) {
      tokens.add(
        MonacoToken(
          text: text.substring(token.startIndex, token.endIndex),
          startIndex: token.startIndex,
          endIndex: token.endIndex,
          type: token.type,
          scope: token.scope.isEmpty ? null : token.scope,
          language: token.language.isEmpty ? null : token.language,
          isFallback: isFallback,
        ),
      );
    }
    return MonacoTokenizationResult(
      languageId: languageId,
      source: source,
      tokens: tokens,
    );
  }

  /// Tokenizes [text] with the real language tokenizer registered for
  /// [languageId].
  ///
  /// Tokens are document-relative and per-line (they never span `\n`).
  /// Plaintext is a registered real tokenizer (one `text` token per non-empty
  /// line), so it is never reported as fallback.
  ///
  /// When no tokenizer is registered, [allowFallback] (default true) selects
  /// upstream's null tokenization: one `text`/`Other` token per line covering
  /// the whole line, each marked [MonacoToken.isFallback] == true. Use
  /// [tokenizeResult] to inspect [MonacoTokenizationSource], or pass
  /// `allowFallback: false` to throw a [StateError] instead of using the null
  /// fallback. Full TextMate tokenization for widget hosts remains available
  /// through [SyntaxHighlighter].
  List<MonacoToken> tokenize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) => tokenizeResult(
    text,
    languageId: languageId,
    allowFallback: allowFallback,
  ).tokens;

  /// Registers a link handler and returns a disposable that unregisters it
  /// again.
  ///
  /// Upstream `registerLinkOpener` (`standaloneEditor.ts:444-454`) forwards
  /// the opener to `IOpenerService.registerOpener`, which unshifts it: the
  /// most recently registered opener is asked first, and an opener returning
  /// `false` falls through to the next older one
  /// (`openerService.ts:167-170,215-223`). Disposing the returned
  /// [MonacoSubscription] removes exactly this registration.
  MonacoSubscription registerLinkOpener(MonacoLinkOpener opener) {
    final _OpenerRegistration<MonacoLinkOpener> registration =
        _OpenerRegistration<MonacoLinkOpener>(opener);
    _linkOpeners.insert(0, registration);
    return MonacoSubscription(() {
      _linkOpeners.remove(registration);
    });
  }

  /// Registers a code-editor opener and returns a disposable that unregisters
  /// it again.
  ///
  /// Upstream `registerEditorOpener` (`standaloneEditor.ts:479-497`) forwards
  /// to `CodeEditorService.registerCodeEditorOpenHandler`, which unshifts the
  /// handler: the most recently registered handler is tried first and a
  /// handler returning `false`/"not handled" falls through to older ones
  /// (`abstractCodeEditorService.ts:282-295`). Disposing the returned
  /// [MonacoSubscription] removes exactly this registration.
  MonacoSubscription registerEditorOpener(MonacoCodeEditorOpener opener) {
    final _OpenerRegistration<MonacoCodeEditorOpener> registration =
        _OpenerRegistration<MonacoCodeEditorOpener>(opener);
    _editorOpeners.insert(0, registration);
    return MonacoSubscription(() {
      _editorOpeners.remove(registration);
    });
  }

  /// Tries registered link openers, most recently registered first, until one
  /// returns `true` (upstream `OpenerService.open`,
  /// `openerService.ts:215-223`).
  bool openLink(String link) {
    for (final _OpenerRegistration<MonacoLinkOpener> registration
        in List<_OpenerRegistration<MonacoLinkOpener>>.of(_linkOpeners)) {
      if (registration.opener(link)) return true;
    }
    return false;
  }

  /// Tries registered code-editor openers, most recently registered first,
  /// until one returns `true`; returns `false` when none handles the request
  /// (upstream `CodeEditorService.openCodeEditor`,
  /// `abstractCodeEditorService.ts:282-295`).
  bool openEditor(MonacoModel source, MonacoModel target, {Range? selection}) {
    for (final _OpenerRegistration<MonacoCodeEditorOpener> registration
        in List<_OpenerRegistration<MonacoCodeEditorOpener>>.of(
          _editorOpeners,
        )) {
      if (registration.opener(source, target, selection)) return true;
    }
    return false;
  }

  MonacoEditorAPI createMonacoEditorAPI() => MonacoEditorAPI(this);

  void dispose() {
    for (final MonacoEditorController controller
        in _tokenLimitOptionListeners.keys.toList()) {
      _stopObservingMaxTokenizationLineLength(controller);
    }
    for (final MonacoEditorController controller
        in List<MonacoEditorController>.of(_editors)) {
      controller.dispose();
    }
    _editors.clear();
    _attachedEditors.clear();
    _attachedCommandIds.clear();
    for (final MonacoDiffEditor editor in List<MonacoDiffEditor>.of(
      _diffEditors,
    )) {
      editor.dispose();
    }
    _diffEditors.clear();
    models.dispose();
    markers.dispose();
    _commands.clear();
    _keybindingRules.clear();
    _linkOpeners.clear();
    _editorOpeners.clear();
  }
}

/// Writes [text] substrings as escaped HTML with tabs expanded at [tabSize]
/// column tab stops, carrying the visible column across calls.
///
/// Mirrors the tab handling of upstream `renderViewLine`
/// (`viewLineRenderer.ts` `_renderLine`): a tab at visible column `c` produces
/// `tabSize - (c % tabSize)` spaces when that width is positive (a
/// non-positive [tabSize] makes upstream emit no spaces for a tab, so none are
/// emitted here either), and each line break restarts the column. Full-width
/// characters advance the column by two
/// (`strings.isFullWidthCharacter`); every other code unit advances it by one,
/// exactly like the upstream renderer's per-code-unit loop.
class _TabExpandWriter {
  _TabExpandWriter(this.tabSize);

  /// Tab stop width, used literally like upstream's resolved `tabSize`.
  final int tabSize;

  int _visibleColumn = 0;

  void writeHtml(StringBuffer out, String text, int start, int end) {
    final HtmlEscape escape = const HtmlEscape();
    int chunkStart = start;
    for (int i = start; i < end; i++) {
      final int codeUnit = text.codeUnitAt(i);
      if (codeUnit == 0x09) {
        if (i > chunkStart) {
          out.write(escape.convert(text.substring(chunkStart, i)));
        }
        if (tabSize > 0) {
          final int width = tabSize - (_visibleColumn % tabSize);
          out.write(' ' * width);
          _visibleColumn += width;
        }
        chunkStart = i + 1;
      } else if (codeUnit == 0x0A || codeUnit == 0x0D) {
        // `strings.splitLines` splits on `\r\n`, `\r`, `\n`; each break starts
        // a new line whose first visible column is 0.
        out.write(escape.convert(text.substring(chunkStart, i + 1)));
        chunkStart = i + 1;
        _visibleColumn = 0;
      } else {
        _visibleColumn += _isFullWidthCharacter(codeUnit) ? 2 : 1;
      }
    }
    if (end > chunkStart) {
      out.write(escape.convert(text.substring(chunkStart, end)));
    }
  }
}

/// Unit-for-unit port of `strings.isFullWidthCharacter`
/// (VS Code `src/vs/base/common/strings.ts:717-767`): these code units count as
/// two visible columns, so a tab after one lands on the right tab stop.
bool _isFullWidthCharacter(int codeUnit) =>
    (codeUnit >= 0x2E80 && codeUnit <= 0xD7AF) ||
    (codeUnit >= 0xF900 && codeUnit <= 0xFAFF) ||
    (codeUnit >= 0xFF01 && codeUnit <= 0xFF5E) ||
    (codeUnit >= 0xFFE0 && codeUnit <= 0xFFE6);
