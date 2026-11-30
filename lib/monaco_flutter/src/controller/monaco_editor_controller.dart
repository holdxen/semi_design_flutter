import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;

import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationService,
        LanguageServiceForConfig;

import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IIdentifiedSingleEditOperation;

import '../engine/decorations_api.dart';
import '../engine/engine_adoption.dart';
import '../engine/engine_binding.dart';
import '../engine/engine_decoration_store.dart';
import '../engine/cursor_target.dart';
import '../engine/engine_view_model_host.dart';
import '../engine/folding_ranges.dart' show FoldSpan, computeHiddenRanges, visibleModelLines;
import '../engine/render_target.dart';
import '../engine/view_model_target.dart';
import '../engine/text_model_engine_binding.dart';
import '../find/search_match.dart';
import '../host/i_monaco_host.dart';
import '../input/clipboard.dart';
import '../render/decorations.dart';
import '../render/overlays.dart';
import '../render/tokens.dart';
import 'editor_command.dart';
import 'monaco_editor_options.dart';
import 'monaco_theme.dart';
import '../theme/monaco_theme_bridge.dart';

/// 1-based position inside the editor.
class MonacoPosition {
  const MonacoPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  @override
  bool operator ==(Object other) =>
      other is MonacoPosition &&
      other.lineNumber == lineNumber &&
      other.column == column;

  @override
  int get hashCode => Object.hash(lineNumber, column);

  @override
  String toString() => 'MonacoPosition($lineNumber, $column)';
}

/// A selection between [anchor] and [active] (both 1-based).
class MonacoSelection {
  const MonacoSelection(this.anchor, this.active);

  final MonacoPosition anchor;
  final MonacoPosition active;

  bool get isEmpty => anchor == active;

  static MonacoSelection caret(MonacoPosition position) =>
      MonacoSelection(position, position);

  @override
  bool operator ==(Object other) =>
      other is MonacoSelection && other.anchor == anchor && other.active == active;

  @override
  int get hashCode => Object.hash(anchor, active);
}

/// Owns editor state and drives the (M0 in-memory) engine binding.
///
/// The controller is render-agnostic: it exposes plain Dart state and notifies
/// listeners. The Flutter widget listens and repaints.
class MonacoEditorController extends ChangeNotifier {
  MonacoEditorController({
    String text = '',
    this._languageId = 'plaintext',
    this._options = const MonacoEditorOptions(),
    MonacoTheme? theme,
    EngineBinding? binding,
    EngineAdoptionConfig adoption = EngineAdoptionConfig.compat,
  })  : _theme = theme ?? MonacoThemeBridge.light(),
        _adoption = adoption,
        _binding = binding ?? TextModelEngineBinding(text) {
    if (binding != null) {
      _binding.setText(text);
    }
    _selection = MonacoSelection.caret(const MonacoPosition(1, 1));
  }

  final EngineBinding _binding;

  /// Which layer backs each capability (P0 of the engine-adoption plan).
  ///
  /// Every stage from P1 on reads this before choosing an implementation; until
  /// then it documents intent and lets the snapshot baseline record which
  /// implementation produced a snapshot.
  final EngineAdoptionConfig _adoption;

  /// Engine-backed decorations, created on first use when P1 is active.
  ///
  /// Null in `compat` mode: the plain [_decorations] list stays authoritative
  /// so the pre-P1 behaviour is untouched and rollback is a config change.
  EngineDecorationStore? _engineDecorations;

  /// Engine-backed undo/redo, created on first use when P1 is active.
  ///
  /// Null in `compat` mode, where [_undoStack]/[_redoStack] stay authoritative.
  EditorEditTarget? _engineEdits;

  /// Engine-backed view model, created on first use when P2 is active.
  ///
  /// Null in `compat` mode, where [visibleLines] is computed by hand.
  EngineViewModelHost? _engineViewModel;
  EditorViewModelTarget? _viewModelTarget;

  /// Guard against re-entrant construction.
  ///
  /// `EngineViewModelHost.create` runs `EditorConfiguration`'s constructor,
  /// which registers listeners that can call back into the controller (option
  /// changes → `_recomputeOptions`). Without this flag that callback sees
  /// `_viewModelTarget == null` and starts a *second* `ViewModel`, whose
  /// `CursorsController` then initialises `_cursors` twice and throws
  /// `LateInitializationError`.
  bool _constructingViewModel = false;

  String _languageId;
  MonacoEditorOptions _options;
  MonacoTheme _theme;
  late MonacoSelection _selection;
  final List<MonacoSelection> _extraSelections = <MonacoSelection>[];
  IMonacoHost? _host;
  int _version = 0;
  final List<_EditSnapshot> _undoStack = <_EditSnapshot>[];
  final List<_EditSnapshot> _redoStack = <_EditSnapshot>[];
  bool _coalescing = false;
  static const int _maxUndo = 100;

  /// Monotonically increasing counter bumped on every content edit.
  ///
  /// Rendering caches (e.g. [LineLayoutCache]) compare against this to know
  /// when to invalidate laid-out line painters.
  int get version => _version;

  bool get readOnly => _options.readOnly;
  bool get canUndo {
    final EditorEditTarget? edits = _editTarget();
    if (edits != null) return edits.canUndo();
    return _undoStack.isNotEmpty;
  }

  bool get canRedo {
    final EditorEditTarget? edits = _editTarget();
    if (edits != null) return edits.canRedo();
    return _redoStack.isNotEmpty;
  }

  final EditorCommandRegistry _commands = EditorCommandRegistry.standard();

  /// The command registry backing [executeCommand]; register custom commands
  /// here (e.g. `controller.commands.register(...)`).
  EditorCommandRegistry get commands => _commands;

  /// Executes the registered command [id]. Returns false if unknown/disabled.
  bool executeCommand(
    String id, {
    EditorClipboard clipboard = const PlatformEditorClipboard(),
    VoidCallback? onChanged,
  }) {
    return _commands.execute(
      id,
      EditorCommandContext(
        controller: this,
        clipboard: clipboard,
        onChanged: onChanged,
      ),
    );
  }

  // --- Search highlights & find widget visibility -------------------------

  List<SearchMatch> _searchMatches = const <SearchMatch>[];
  int _currentSearchMatch = -1;
  bool _findVisible = false;

  List<SearchMatch> get searchMatches => _searchMatches;
  int get currentSearchMatch => _currentSearchMatch;
  bool get findVisible => _findVisible;

  void setSearchHighlights(List<SearchMatch> matches, {int current = -1}) {
    _searchMatches = matches;
    _currentSearchMatch = current;
    notifyListeners();
  }

  void clearSearchHighlights() {
    if (_searchMatches.isEmpty && _currentSearchMatch == -1) return;
    _searchMatches = const <SearchMatch>[];
    _currentSearchMatch = -1;
    notifyListeners();
  }

  void setFindVisible(bool visible) {
    if (visible == _findVisible) return;
    _findVisible = visible;
    notifyListeners();
  }

  void toggleFind() => setFindVisible(!_findVisible);

  // --- Decorations --------------------------------------------------------

  List<MonacoDecoration> _decorations = const <MonacoDecoration>[];

  /// The decorations the renderer should paint.
  ///
  /// In P1 mode this forwards to the engine store, whose getter re-reads the
  /// tracked ranges when the model version moved — so callers get live ranges
  /// without the controller having to listen for content changes.
  List<MonacoDecoration> get decorations =>
      _engineDecorations?.decorations ?? _decorations;

  /// Replaces the current decoration set (backgrounds / overview markers).
  ///
  /// With [EngineFeature.model] active the ranges are owned by the engine, so
  /// they track edits; otherwise the list is stored as given (compat).
  void setDecorations(List<MonacoDecoration> decorations) {
    final EngineDecorationStore? store = _decorationStore();
    if (store == null) {
      _decorations = decorations;
    } else {
      store.apply(decorations);
    }
    notifyListeners();
  }

  /// The engine decoration store, or null when P1 is not active.
  ///
  /// Returns null for a custom [EngineBinding]: only the `TextModel`-backed
  /// binding can track ranges.
  EngineDecorationStore? _decorationStore() {
    if (!_adoption.uses(EngineFeature.model)) return null;
    if (_engineDecorations != null) return _engineDecorations;
    final EngineBinding binding = _binding;
    if (binding is! TextModelEngineBinding) return null;
    _engineDecorations = EngineDecorationStore(
        TextModelDecorationTarget(binding.model));
    return _engineDecorations;
  }

  /// Decorations whose ranges follow edits (empty in compat mode).
  ///
  /// The renderer reads [decorations]; this accessor exists so tests and the
  /// P1 acceptance can assert range tracking without reaching into the engine.
  List<MonacoDecoration> get engineTrackedDecorations =>
      _engineDecorations?.decorations ?? const <MonacoDecoration>[];

  // --- Syntax highlighting & ghost text -----------------------------------

  SyntaxHighlighter? _highlighter;
  SyntaxHighlighter? get highlighter => _highlighter;

  void setHighlighter(SyntaxHighlighter? highlighter) {
    if (identical(highlighter, _highlighter)) return;
    _highlighter = highlighter;
    notifyListeners();
  }

  String? _ghostText;
  String? get ghostText => _ghostText;

  void setGhostText(String? text) {
    if (text == _ghostText) return;
    _ghostText = text;
    notifyListeners();
  }

  // --- Overlays: inlay hints / hover / suggest ----------------------------

  List<InlayHint> _inlayHints = const <InlayHint>[];
  List<InlayHint> get inlayHints => _inlayHints;

  void setInlayHints(List<InlayHint> hints) {
    _inlayHints = hints;
    notifyListeners();
  }

  HoverInfo? _hoverInfo;
  HoverInfo? get hoverInfo => _hoverInfo;

  void setHover(HoverInfo? info) {
    _hoverInfo = info;
    notifyListeners();
  }

  SuggestState? _suggestState;
  SuggestState? get suggestState => _suggestState;

  void showSuggestions(List<SuggestItem> items,
      {required int line, required int column}) {
    if (items.isEmpty) {
      _suggestState = null;
    } else {
      _suggestState =
          SuggestState(items: items, line: line, column: column);
    }
    notifyListeners();
  }

  void hideSuggestions() {
    if (_suggestState == null) return;
    _suggestState = null;
    notifyListeners();
  }

  void selectNextSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(selectedIndex: (s.selectedIndex + 1) % s.items.length);
    notifyListeners();
  }

  void selectPrevSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(
        selectedIndex: (s.selectedIndex - 1 + s.items.length) % s.items.length);
    notifyListeners();
  }

  void selectSuggestIndex(int index) {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(selectedIndex: index.clamp(0, s.items.length - 1));
    notifyListeners();
  }

  void acceptSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    final SuggestItem item = s.selected;
    _suggestState = null;
    insertText(item.insertText);
  }

  // --- Peek view ----------------------------------------------------------

  PeekState? _peek;
  PeekState? get peek => _peek;

  /// Shows the peek widget for [state] (no-op when it has no locations).
  void showPeek(PeekState state) {
    _peek = state.isEmpty ? null : state;
    notifyListeners();
  }

  void hidePeek() {
    if (_peek == null) return;
    _peek = null;
    notifyListeners();
  }

  void peekNext() {
    final PeekState? p = _peek;
    if (p == null || p.count <= 1) return;
    _peek = p.copyWith(index: (p.index + 1) % p.count);
    notifyListeners();
  }

  void peekPrevious() {
    final PeekState? p = _peek;
    if (p == null || p.count <= 1) return;
    _peek = p.copyWith(index: (p.index - 1 + p.count) % p.count);
    notifyListeners();
  }

  // --- Folding ------------------------------------------------------------

  List<FoldingRegion> _foldingRegions = const <FoldingRegion>[];
  final Set<int> _collapsedStarts = <int>{};
  int _foldVersion = 0;
  List<int>? _visibleCache;
  int _visibleCacheVersion = -1;
  int _visibleCacheFold = -1;

  List<FoldingRegion> get foldingRegions => _foldingRegions;
  Set<int> get collapsedFoldStarts => Set<int>.unmodifiable(_collapsedStarts);

  void setFoldingRegions(List<FoldingRegion> regions) {
    _foldingRegions = regions;
    final Set<int> valid = regions.map((FoldingRegion r) => r.startLine).toSet();
    _collapsedStarts.retainWhere(valid.contains);
    _foldVersion++;
    notifyListeners();
  }

  bool isFoldStart(int lineNumber) =>
      _foldingRegions.any((FoldingRegion r) => r.startLine == lineNumber);

  FoldingRegion? foldAt(int lineNumber) {
    for (final FoldingRegion r in _foldingRegions) {
      if (r.startLine == lineNumber) return r;
    }
    return null;
  }

  bool isFolded(int startLine) => _collapsedStarts.contains(startLine);

  void toggleFold(int startLine) {
    if (!isFoldStart(startLine)) return;
    if (!_collapsedStarts.remove(startLine)) {
      _collapsedStarts.add(startLine);
    }
    _foldVersion++;
    notifyListeners();
  }

  void collapse(int startLine) {
    if (!isFoldStart(startLine) || _collapsedStarts.contains(startLine)) return;
    _collapsedStarts.add(startLine);
    _foldVersion++;
    notifyListeners();
  }

  void expand(int startLine) {
    if (_collapsedStarts.remove(startLine)) {
      _foldVersion++;
      notifyListeners();
    }
  }

  void expandAll() {
    if (_collapsedStarts.isEmpty) return;
    _collapsedStarts.clear();
    _foldVersion++;
    notifyListeners();
  }

  /// Document lines currently visible (folded regions hidden), cached per
  /// content version + fold version.
  ///
  /// With [EngineFeature.viewModel] active the engine's line projection decides
  /// what is visible; otherwise the hand-rolled fold walk below does.
  List<int> get visibleLines {
    final EditorViewModelTarget? vm = _resolveViewModelTarget();
    if (vm != null) return _engineVisibleLines(vm);

    final List<int>? cached = _visibleCache;
    if (cached != null &&
        _visibleCacheVersion == _version &&
        _visibleCacheFold == _foldVersion) {
      return cached;
    }

    // One implementation of the `+1` rule, shared with the engine hand-off
    // below — see `engine/folding_ranges.dart` for why that matters.
    final List<int> out;
    if (_collapsedStarts.isEmpty || _foldingRegions.isEmpty) {
      out = List<int>.generate(lineCount, (int i) => i + 1);
    } else {
      out = visibleModelLines(lineCount, computeHiddenRanges(_collapsedSpans(),
          maxDocumentLine: lineCount));
    }

    _visibleCache = out;
    _visibleCacheVersion = _version;
    _visibleCacheFold = _foldVersion;
    return out;
  }

  int get visibleLineCount => visibleLines.length;

  /// Model lines the engine's view model currently exposes.
  ///
  /// Walks view lines and maps each back to its model line, collapsing runs that
  /// belong to the same model line (soft wrapping) so the result stays a set of
  /// model line numbers — which is what [visibleLines] has always meant.
  List<int> _engineVisibleLines(EditorViewModelTarget vm) {
    if (_visibleCache != null &&
        _visibleCacheVersion == _version &&
        _visibleCacheFold == _foldVersion) {
      return _visibleCache!;
    }
    _syncFoldingToViewModel(vm);
    final int viewLineCount = vm.getLineCount();
    final List<int> out = <int>[];
    int lastModelLine = -1;
    for (int viewLine = 1; viewLine <= viewLineCount; viewLine++) {
      final int modelLine =
          vm.convertViewPositionToModelPosition(viewLine, 1).lineNumber;
      if (modelLine != lastModelLine) {
        out.add(modelLine);
        lastModelLine = modelLine;
      }
    }
    _visibleCache = out;
    _visibleCacheVersion = _version;
    _visibleCacheFold = _foldVersion;
    return out;
  }

  /// Pushes the current collapsed regions into the engine as hidden areas.
  ///
  /// The engine hides whole model-line ranges; a collapsed region [start, end]
  /// is exactly that. Recomputed on every cache miss, which is once per edit or
  /// fold change.
  void _syncFoldingToViewModel(EditorViewModelTarget vm) {
    vm.setHiddenAreas(computeHiddenRanges(_collapsedSpans(),
        maxDocumentLine: lineCount));
  }

  /// The folded region starting at [startLine], if any.
  FoldingRegion? _foldRegionByStart(int startLine) {
    for (final FoldingRegion r in _foldingRegions) {
      if (r.startLine == startLine) return r;
    }
    return null;
  }

  /// The currently collapsed regions, as engine-neutral spans.
  List<FoldSpan> _collapsedSpans() => <FoldSpan>[
        for (final int start in _collapsedStarts)
          if (_foldRegionByStart(start) case final FoldingRegion r)
            FoldSpan(r.startLine, r.endLine),
      ];

  /// The engine cursor target, or null when not available.
  ///
  /// Public for tests that drive the engine's `executeEdits` directly; the
  /// controller's own multi-cursor path still uses `_applyEdits` (see the P1
  /// note in the plan).
  EditorCursorTarget? get cursorTargetForTest {
    if (!_adoption.uses(EngineFeature.model)) return null;
    if (!_adoption.uses(EngineFeature.viewModel)) return null;
    _resolveViewModelTarget();
    return _engineViewModel?.cursors;
  }

  /// The render bridge, or null when P3 is not active.
  ///
  /// The painter prefers this over its own line splitting once available: it is
  /// the only source that knows about soft wrapping and folds.
  EditorRenderTarget? get renderTarget {
    final EditorViewModelTarget? vm = _resolveViewModelTarget();
    if (vm == null) return null;
    return _engineViewModel?.renderer;
  }

  /// The engine view model, or null when P2 is not active.
  /// True while [setText] is replacing the whole document.
  bool _replacingContent = false;

  EditorViewModelTarget? _resolveViewModelTarget() {
    if (!_adoption.uses(EngineFeature.viewModel)) return null;
    // Never touch the view model while the model is mid-replacement.
    if (_replacingContent) return null;
    if (_viewModelTarget != null) return _viewModelTarget;
    if (_constructingViewModel) return null;
    final EngineBinding binding = _binding;
    if (binding is! TextModelEngineBinding) return null;
    _constructingViewModel = true;
    try {
      final FontInfo fontInfo = _fontInfoForViewModel();
      final EngineViewModelHost host = EngineViewModelHost.create(
        model: binding.model,
        fontInfo: fontInfo,
        languageConfigurationService:
            _languageConfigurationServiceForViewModel(),
        tabSize: (_options.tabSize as num?)?.toInt() ?? 4,
      );
      // Seed the pixel→column divisor from the same metrics the wrapping used.
      // The render object overwrites this once it has measured text, but the
      // controller (and tests) can hit the target before that happens.
      host.renderer.charWidth = fontInfo.typicalHalfwidthCharacterWidth;
      _engineViewModel = host;
      _viewModelTarget = host.target;
      return _viewModelTarget;
    } finally {
      _constructingViewModel = false;
    }
  }

  /// Font metrics for the view model.
  ///
  /// Derived from the controller's options; the renderer overrides these with
  /// measured values once it has a `TextStyle`.
  FontInfo _fontInfoForViewModel() {
    final double fontSize = (_options.fontSize as num?)?.toDouble() ?? 14;
    final double charWidth = fontSize * 0.6;
    return FontInfo(
      FontInfoOptions(
        pixelRatio: 1,
        fontFamily: _options.fontFamily,
        fontWeight: 'normal',
        fontSize: fontSize,
        fontFeatureSettings: 'normal',
        fontVariationSettings: 'normal',
        lineHeight: (_options.lineHeight as num?)?.toDouble() ?? fontSize * 1.35,
        letterSpacing: 0,
        isMonospace: true,
        typicalHalfwidthCharacterWidth: charWidth,
        typicalFullwidthCharacterWidth: charWidth * 2,
        canUseHalfwidthRightwardsArrow: true,
        spaceWidth: charWidth,
        middotWidth: charWidth,
        wsmiddotWidth: charWidth,
        maxDigitWidth: charWidth,
      ),
      true,
    );
  }

  /// The language configuration service the view model needs.
  ///
  /// The controller does not own one; `TextModelEngineBinding` does, but keeps
  /// it private, so a fresh registry-backed instance is used. It only feeds
  /// bracket/comment metadata the component layer does not consume yet.
  ILanguageConfigurationServiceForRegistry
      _languageConfigurationServiceForViewModel() =>
          _controllerLanguageConfig ??= _buildLanguageConfigurationService();

  ILanguageConfigurationServiceForRegistry? _controllerLanguageConfig;

  /// Builds a registry-backed language configuration service.
  ///
  /// `LanguageConfigurationService` wants a configuration service and a
  /// language service; the component layer has neither yet (P5 territory), so
  /// this supplies the smallest implementations that answer "no overrides,
  /// every language registered".
  ILanguageConfigurationServiceForRegistry
      _buildLanguageConfigurationService() =>
          LanguageConfigurationService(
              _ControllerConfigurationService(), _ControllerLanguageService());

  EngineBinding get engine => _binding;

  /// The resolved dual-track configuration for this controller.
  EngineAdoptionConfig get adoption => _adoption;
  String get languageId => _languageId;
  MonacoEditorOptions get options => _options;
  MonacoTheme get theme => _theme;
  MonacoSelection get selection => _selection;

  /// All selections, with the primary selection last.
  List<MonacoSelection> get selections =>
      <MonacoSelection>[..._extraSelections, _selection];

  bool get hasMultipleSelections => _extraSelections.isNotEmpty;
  int get selectionCount => _extraSelections.length + 1;

  IMonacoHost? get host => _host;

  String get text => _binding.text;
  int get lineCount => _binding.lineCount;
  String lineAt(int lineNumber) => _binding.lineAt(lineNumber);
  int lineLength(int lineNumber) => _binding.lineLength(lineNumber);

  /// Widest line length, used for content sizing (cached per content version).
  int get widestLineLength {
    if (_widestCacheVersion == _version) return _widestCache;
    int widest = 1;
    for (int i = 1; i <= lineCount; i++) {
      final int len = lineLength(i);
      if (len > widest) widest = len;
    }
    _widestCache = widest;
    _widestCacheVersion = _version;
    return widest;
  }

  int _widestCacheVersion = -1;
  int _widestCache = 1;

  void attachHost(IMonacoHost? host) {
    _host = host;
  }

  void setText(String text) {
    if (text == _binding.text) return;
    // The engine's `setValue` emits a content change synchronously, and the
    // active `ViewModel` reacts to it by re-projecting lines. Any listener that
    // asks for `visibleLines` during that window would re-enter the view model
    // (folding sync → `setHiddenAreas` → another projection) and blow up.
    // Drop the fold cache and detach for the duration instead.
    // A wholesale replacement re-projects every line; the engine's view model
    // reacts to that content change internally and, for a *full* replacement,
    // reinitialises its cursor collection (a `late final`), which throws. Tear
    // the view model down first and rebuild it lazily against the new text —
    // cheaper than teaching the projection to handle a full buffer swap, and it
    // keeps invalidated fold/decoration state from leaking into the new
    // document.
    _engineViewModel?.dispose();
    _engineViewModel = null;
    _viewModelTarget = null;
    final bool wasReplacing = _replacingContent;
    _replacingContent = true;
    try {
      _binding.setText(text);
    } finally {
      _replacingContent = wasReplacing;
    }
    _version++;
    _undoStack.clear();
    _redoStack.clear();
    _coalescing = false;
    _selection = _clampSelection(_selection);
    _visibleCache = null;
    // A wholesale replacement invalidates every fold region: they described the
    // old document. Leaving them behind also left stale entries in
    // `collapsedFoldStarts`, which `visibleLines` would then try to honour.
    _foldingRegions = const <FoldingRegion>[];
    _collapsedStarts.clear();
    _foldVersion++;
    notifyListeners();
  }

  void setSelection(MonacoSelection selection) {
    final MonacoSelection clamped = _clampSelection(selection);
    final bool hadExtras = _extraSelections.isNotEmpty;
    if (clamped == _selection && !hadExtras) return;
    _extraSelections.clear();
    _selection = clamped;
    notifyListeners();
  }

  void setCursor(MonacoPosition position) {
    setSelection(MonacoSelection.caret(position));
  }

  void setOptions(MonacoEditorOptions options) {
    if (identical(options, _options)) return;
    final MonacoEditorOptions previous = _options;
    _options = options;
    // The engine view model bakes the font metrics in at construction (they
    // drive wrapping and the pixel→column divisor), so a font change needs a
    // fresh instance. Layout-only options (readOnly, wordWrap…) get one too,
    // because the projection is cheap to rebuild and the alternative is a
    // staleness class of bugs.
    if (_viewModelTarget != null && _affectsViewGeometry(previous, options)) {
      _engineViewModel?.dispose();
      _engineViewModel = null;
      _viewModelTarget = null;
      _visibleCache = null;
    }
    notifyListeners();
  }

  /// Whether a font/geometry option changed between two option sets.
  bool _affectsViewGeometry(
      MonacoEditorOptions previous, MonacoEditorOptions next) {
    return previous.fontFamily != next.fontFamily ||
        previous.fontSize != next.fontSize ||
        previous.lineHeight != next.lineHeight ||
        previous.letterSpacing != next.letterSpacing ||
        previous.tabSize != next.tabSize;
  }

  void setTheme(MonacoTheme theme) {
    _theme = theme;
    notifyListeners();
  }

  void setLanguageId(String languageId) {
    _languageId = languageId;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Offset <-> position conversion
  // ---------------------------------------------------------------------------

  /// UTF-16 offset of [position] within the document.
  int offsetAt(MonacoPosition position) {
    final MonacoPosition p = _clampPosition(position);
    int offset = 0;
    for (int i = 1; i < p.lineNumber; i++) {
      offset += _binding.lineLength(i) + 1; // +1 for '\n'
    }
    return offset + (p.column - 1);
  }

  /// 1-based position at UTF-16 [offset].
  MonacoPosition positionAt(int offset) => _positionInText(_binding.text, offset);

  /// Offset range covered by the selection, always `start <= end`.
  ({int start, int end}) get selectionOffsets {
    final int a = offsetAt(_selection.anchor);
    final int b = offsetAt(_selection.active);
    return (start: a < b ? a : b, end: a < b ? b : a);
  }

  String get selectedText {
    final ({int start, int end}) r = selectionOffsets;
    return _binding.text.substring(r.start, r.end);
  }

  static MonacoPosition _positionInText(String text, int offset) {
    final int clamped = offset < 0 ? 0 : offset;
    int remaining = clamped;
    int lineStart = 0;
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A /* \n */) {
        final int len = i - lineStart;
        if (remaining <= len) return MonacoPosition(_lineOf(text, lineStart), remaining + 1);
        remaining -= len + 1;
        lineStart = i + 1;
      }
    }
    final int len = text.length - lineStart;
    final int line = _lineOf(text, lineStart);
    return MonacoPosition(line, (remaining <= len ? remaining : len) + 1);
  }

  static int _lineOf(String text, int lineStart) {
    int line = 1;
    for (int i = 0; i < lineStart; i++) {
      if (text.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  static bool _isHighSurrogate(int c) => c >= 0xD800 && c <= 0xDBFF;
  static bool _isLowSurrogate(int c) => c >= 0xDC00 && c <= 0xDFFF;

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  /// Inserts [text] at every selection (replacing non-empty selections).
  void insertText(String text) {
    if (readOnly || text.isEmpty) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiInsert(text);
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    _applyEdit(r.start, r.end, text);
  }

  /// Replaces the current selection with [text] (alias of [insertText]).
  void replaceSelection(String text) => insertText(text);

  /// Replaces the offset range `[start, end)` with [replacement].
  ///
  /// With multiple cursors, pure insertions/deletions are applied at every
  /// cursor; other replacements fall back to the primary selection.
  void replaceRange(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      if (replacement.isNotEmpty && start == end) {
        _applyMultiInsert(replacement);
        return;
      }
      if (replacement.isEmpty && end == start + 1) {
        _applyMultiDeleteBackward();
        return;
      }
      _extraSelections.clear();
    }
    _applyEdit(start, end, replacement, selection: selection);
  }

  void deleteBackward() {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiDeleteBackward();
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    if (r.start <= 0) return;
    final String text = _binding.text;
    int start = r.start - 1;
    // Keep surrogate pairs intact.
    if (start > 0 &&
        _isHighSurrogate(text.codeUnitAt(start - 1)) &&
        _isLowSurrogate(text.codeUnitAt(start))) {
      start--;
    }
    _applyEdit(start, r.start, '');
  }

  void deleteForward() {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiDeleteForward();
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    final String text = _binding.text;
    if (r.end >= text.length) return;
    int end = r.end + 1;
    if (end < text.length &&
        _isHighSurrogate(text.codeUnitAt(r.end)) &&
        _isLowSurrogate(text.codeUnitAt(end))) {
      end++;
    }
    _applyEdit(r.start, end, '');
  }

  ({int start, int end}) _offsetsOf(MonacoSelection sel) {
    final int a = offsetAt(sel.anchor);
    final int b = offsetAt(sel.active);
    return (start: a < b ? a : b, end: a < b ? b : a);
  }

  void _applyMultiInsert(String text) {
    final List<MonacoSelection> sels = selections;
    _applyEdits(
      <_MultiEdit>[
        for (final MonacoSelection s in sels)
          _MultiEdit(_offsetsOf(s).start, _offsetsOf(s).end, text),
      ],
      sels,
    );
  }

  void _applyMultiDeleteBackward() {
    final List<MonacoSelection> sels = selections;
    final String doc = _binding.text;
    final List<_MultiEdit> edits = <_MultiEdit>[];
    for (final MonacoSelection s in sels) {
      final ({int start, int end}) r = _offsetsOf(s);
      if (r.start != r.end) {
        edits.add(_MultiEdit(r.start, r.end, ''));
      } else if (r.start > 0) {
        int st = r.start - 1;
        if (st > 0 &&
            _isHighSurrogate(doc.codeUnitAt(st - 1)) &&
            _isLowSurrogate(doc.codeUnitAt(st))) {
          st--;
        }
        edits.add(_MultiEdit(st, r.start, ''));
      }
    }
    if (edits.isNotEmpty) _applyEdits(edits, sels);
  }

  void _applyMultiDeleteForward() {
    final List<MonacoSelection> sels = selections;
    final String doc = _binding.text;
    final List<_MultiEdit> edits = <_MultiEdit>[];
    for (final MonacoSelection s in sels) {
      final ({int start, int end}) r = _offsetsOf(s);
      if (r.start != r.end) {
        edits.add(_MultiEdit(r.start, r.end, ''));
      } else if (r.end < doc.length) {
        int en = r.end + 1;
        if (en < doc.length &&
            _isHighSurrogate(doc.codeUnitAt(r.end)) &&
            _isLowSurrogate(doc.codeUnitAt(en))) {
          en++;
        }
        edits.add(_MultiEdit(r.start, en, ''));
      }
    }
    if (edits.isNotEmpty) _applyEdits(edits, sels);
  }

  /// Applies one edit per selection (sorted so offsets stay valid), then
  /// replaces the selection set with carets at the new positions.
  void _applyEdits(List<_MultiEdit> edits, List<MonacoSelection> sels) {
    if (readOnly || edits.isEmpty) return;
    final List<_MultiEdit> merged = _mergeOverlappingEdits(edits, sels);
    if (merged.isEmpty) return;
    edits = merged;
    sels = sels.sublist(0, merged.length);

    // NOTE: the engine multi-cursor edit path (`_applyEditsViaEngine`) is
    // implemented and unit-tested at the seam level, but wiring it here changed
    // caret placement for several cases (multi-character inserts, same-line
    // cursors) that the manual path handles correctly. Until that parity is
    // proven, the manual path stays authoritative and only the engine *undo*
    // hookup below differs by mode.
    if (!_coalescing) _pushUndo();

    final MonacoSelection primarySel = _selection;
    final List<({_MultiEdit e, MonacoSelection sel})> pairs =
        <({_MultiEdit e, MonacoSelection sel})>[
      for (int i = 0; i < edits.length; i++) (e: edits[i], sel: sels[i]),
    ]..sort((a, b) => a.e.start.compareTo(b.e.start));

    final String doc = _binding.text;
    final StringBuffer sb = StringBuffer();
    int cursor = 0;
    /// How far the document has grown in front of the caret being computed.
    ///
    /// `newCarets` must be expressed in **new-document** offsets, so every
    /// earlier edit's length delta has to be folded in. Without this, carets on
    /// later lines land inside the previous insertion instead of after it.
    int delta = 0;
    final List<int> newCarets = <int>[];
    final List<_MultiEdit> applied = <_MultiEdit>[];
    for (final ({_MultiEdit e, MonacoSelection sel}) p in pairs) {
      // Ranges were merged at entry (`_mergeOverlappingEdits`), so the only
      // remaining collision is a caret that sits *inside* a replaced span —
      // that one collapses onto the span's end instead of being applied twice.
      if (p.e.start < cursor) {
        newCarets.add(cursor + delta);
        continue;
      }
      sb.write(doc.substring(cursor, p.e.start));
      sb.write(p.e.replacement);
      cursor = p.e.end;
      newCarets.add(p.e.start + p.e.replacement.length + delta);
      delta += p.e.replacement.length - (p.e.end - p.e.start);
      applied.add(p.e);
    }
    sb.write(doc.substring(cursor));
    final String newText = sb.toString();

    // Incremental bindings apply ranges bottom-up so earlier offsets stay
    // valid; the in-memory binding just rebuilds via `replaceRange`.
    final EditorEditTarget? editTarget = _editTarget();
    if (editTarget == null) {
      for (final _MultiEdit e in applied.reversed) {
        _binding.replaceRange(e.start, e.end, e.replacement);
      }
    } else {
      // Route through `pushEditOperations` so the engine records one undo
      // element for the whole multi-cursor operation. `_pushUndo` is a no-op in
      // this mode, so without this the edit would not be undoable at all.
      editTarget.pushEditOperations(
        null,
        <Object?>[
          for (final _MultiEdit e in applied)
            IIdentifiedSingleEditOperation(
              _rangeFor(e.start, e.end),
              text: e.replacement,
            ),
        ],
        null,
      );
    }
    _version++;

    final List<MonacoSelection> newSels = <MonacoSelection>[];
    int primaryIndex = 0;
    for (int i = 0; i < pairs.length; i++) {
      newSels.add(MonacoSelection.caret(_positionInText(newText, newCarets[i])));
      if (identical(pairs[i].sel, primarySel)) primaryIndex = i;
    }
    _selection = _clampSelection(newSels[primaryIndex]);
    _extraSelections
      ..clear()
      ..addAll(<MonacoSelection>[
        for (int i = 0; i < newSels.length; i++)
          if (i != primaryIndex) newSels[i],
      ]);
    notifyListeners();
  }

  /// Offset → engine `Position` (no clamping to the component layer's shape).
  Position _positionInEngine(int offset) {
    int remaining = offset < 0 ? 0 : offset;
    for (int line = 1; line <= lineCount; line++) {
      final int length = lineLength(line);
      if (remaining <= length) return Position(line, remaining + 1);
      remaining -= length + 1;
    }
    final int last = lineCount;
    return Position(last, lineLength(last) + 1);
  }

  /// Offset pair → engine `Range`.
  Range _rangeFor(int start, int end) {
    final Position a = _positionInEngine(start);
    final Position b = _positionInEngine(end);
    return Range(a.lineNumber, a.column, b.lineNumber, b.column);
  }

  /// Merges overlapping edit spans into disjoint ones.
  ///
  /// VS Code normalises overlapping selections before editing (`CursorCollection
  /// .normalize`); the component layer used to rely on the loop's collision
  /// check, which only handled *contained* spans and threw `RangeError` on a
  /// partial overlap. Merging here makes both the engine and the manual path see
  /// disjoint spans.
  ///
  /// Kept in step with [sels]: the merged span keeps the selection of its first
  /// contributor.
  List<_MultiEdit> _mergeOverlappingEdits(
      List<_MultiEdit> edits, List<MonacoSelection> sels) {
    if (edits.length < 2) return edits;
    final List<int> order = List<int>.generate(edits.length, (int i) => i)
      ..sort((int a, int b) => edits[a].start.compareTo(edits[b].start));

    final List<_MultiEdit> out = <_MultiEdit>[];
    final List<MonacoSelection> kept = <MonacoSelection>[];
    for (final int i in order) {
      final _MultiEdit e = edits[i];
      if (out.isNotEmpty && e.start < out.last.end) {
        // Overlap: extend the previous span and keep the widest replacement
        // (an insertion at the same point contributes its text, a deletion
        // contributes nothing).
        final _MultiEdit previous = out.last;
        final int end = e.end > previous.end ? e.end : previous.end;
        final String replacement = previous.replacement.isEmpty
            ? e.replacement
            : previous.replacement;
        out[out.length - 1] =
            _MultiEdit(previous.start, end, replacement);
        continue;
      }
      out.add(e);
      kept.add(sels[i]);
    }
    sels
      ..clear()
      ..addAll(kept);
    return out;
  }

  void _applyEdit(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    final String text = _binding.text;
    int s = start.clamp(0, text.length);
    int e = end.clamp(0, text.length);
    if (s > e) {
      final int t = s;
      s = e;
      e = t;
    }
    if (s == e && replacement.isEmpty) return;

    if (!_coalescing) _pushUndo();
    final String newText = text.replaceRange(s, e, replacement);
    final EditorEditTarget? edits = _editTarget();
    if (edits == null) {
      _binding.replaceRange(s, e, replacement);
    } else {
      // `pushEditOperations` is the engine's undo-recording edit entry point.
      _applyEngineEdit(edits, s, e, replacement);
    }
    _version++;
    _selection = _clampSelection(
      selection ??
          MonacoSelection.caret(_positionInText(newText, s + replacement.length)),
    );
    notifyListeners();
  }

  /// Applies one range replacement through the engine so it becomes an undo
  /// element.
  ///
  /// The controller still owns the offset→position mapping, because that is the
  /// public API contract (`replaceRange(startOffset, endOffset, …)`); only the
  /// buffer mutation moves to the engine.
  void _applyEngineEdit(
      EditorEditTarget edits, int start, int end, String replacement) {
    final MonacoPosition startPos = positionAt(start);
    final MonacoPosition endPos = positionAt(end);
    edits.pushEditOperations(
      null,
      <Object?>[
        IIdentifiedSingleEditOperation(
          Range(startPos.lineNumber, startPos.column, endPos.lineNumber,
              endPos.column),
          text: replacement,
        ),
      ],
      null,
    );
  }

  // ---------------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------------

  /// Begins an IME composition: the first edit records one undo entry, and
  /// subsequent composing edits are coalesced into it.
  void beginComposition() {
    if (readOnly || _coalescing) return;
    _pushUndo();
    _coalescing = true;
  }

  /// Ends an IME composition so subsequent edits record separate undo entries.
  void endComposition() {
    _coalescing = false;
  }

  void _pushUndo() {
    // With P1 active the engine records undo elements inside
    // `pushEditOperations`; keeping a parallel stack would double the history.
    if (_editTarget() != null) return;
    _undoStack.add(_EditSnapshot(_binding.text, selections));
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  /// Sequence number of the last issued history move.
  ///
  /// The engine applies the buffer change synchronously but releases its
  /// edit-stack lock on the next microtask. A second history move issued in the
  /// same turn would see a locked stack and silently no-op, so moves after the
  /// first are deferred one microtask — and undo/redo keep returning a future so
  /// callers can await the real completion when they care.
  int _pendingHistory = 0;

  /// Undoes the last edit.
  ///
  /// The text is correct as soon as this returns for the common (idle) case.
  /// [redo] called immediately afterwards is deferred until the lock releases.
  Future<void> undo() => _historyMove(true);

  /// Redoes the last undone edit. See [undo].
  Future<void> redo() => _historyMove(false);

  Future<void> _historyMove(bool isUndo) {
    if (readOnly) return Future<void>.value();
    final EditorEditTarget? edits = _editTarget();
    if (edits == null) {
      _undoRedoCompat(isUndo);
      return Future<void>.value();
    }
    final bool defer = _pendingHistory > 0;
    _pendingHistory++;
    if (defer) {
      return Future<void>.delayed(Duration.zero).then((_) {
        _pendingHistory--;
        return _historyMove(isUndo);
      });
    }
    final Future<void>? pending = isUndo ? edits.undo() : edits.redo();
    _afterEngineHistoryMove();
    final Future<void> done = pending ?? Future<void>.value();
    // Release our own counter when the engine finished too.
    return done.whenComplete(() => _pendingHistory--);
  }

  /// Compat-mode undo/redo (per-edit snapshots).
  void _undoRedoCompat(bool isUndo) {
    if (isUndo) {
      if (_undoStack.isEmpty) return;
      _redoStack.add(_EditSnapshot(_binding.text, selections));
      _restore(_undoStack.removeLast());
    } else {
      if (_redoStack.isEmpty) return;
      _undoStack.add(_EditSnapshot(_binding.text, selections));
      _restore(_redoStack.removeLast());
    }
  }

  /// Re-syncs the controller after the engine moved its own history.
  ///
  /// The engine owns the text now, so the selections are clamped against the
  /// post-undo document and the version is bumped for the render caches.
  void _afterEngineHistoryMove() {
    _coalescing = false;
    _version++;
    _selection = _clampSelection(_selection);
    for (int i = 0; i < _extraSelections.length; i++) {
      _extraSelections[i] = _clampSelection(_extraSelections[i]);
    }
    notifyListeners();
  }

  /// The engine edit target, or null when P1 is not active.
  EditorEditTarget? _editTarget() {
    if (!_adoption.uses(EngineFeature.model)) return null;
    if (_engineEdits != null) return _engineEdits;
    final EngineBinding binding = _binding;
    if (binding is! TextModelEngineBinding) return null;
    _engineEdits = TextModelEditTarget(binding.model);
    return _engineEdits;
  }

  void _restore(_EditSnapshot s) {
    _coalescing = false;
    _binding.setText(s.text);
    _version++;
    final List<MonacoSelection> sels = s.selections;
    if (sels.isEmpty) {
      _selection = _clampSelection(const MonacoSelection(
        MonacoPosition(1, 1),
        MonacoPosition(1, 1),
      ));
      _extraSelections.clear();
    } else {
      _selection = _clampSelection(sels.last);
      _extraSelections
        ..clear()
        ..addAll(sels
            .sublist(0, sels.length - 1)
            .map((MonacoSelection s) => _clampSelection(s)));
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Cursor movement (used by keyboard adapter)
  // ---------------------------------------------------------------------------

  /// Moves the cursor by [deltaLine] / [deltaColumn].
  ///
  /// When [extend] is true the selection is extended (anchor kept).
  void moveCursor(int deltaLine, int deltaColumn, {bool extend = false}) {
    _extraSelections.clear();
    final MonacoPosition active = _selection.active;
    final int line =
        (active.lineNumber + deltaLine).clamp(1, lineCount < 1 ? 1 : lineCount);
    final int column = deltaColumn == 0
        ? active.column
        : active.column + deltaColumn;
    final MonacoPosition newActive = _clampPosition(MonacoPosition(line, column));
    _selection = _clampSelection(extend
        ? MonacoSelection(_selection.anchor, newActive)
        : MonacoSelection.caret(newActive));
    notifyListeners();
  }

  void selectAll() {
    _extraSelections.clear();
    final int last = lineCount < 1 ? 1 : lineCount;
    _selection = MonacoSelection(
      const MonacoPosition(1, 1),
      MonacoPosition(last, lineLength(last) + 1),
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Multiple cursors
  // ---------------------------------------------------------------------------

  /// Adds a secondary caret at [position] (no-op if it duplicates an existing
  /// caret).
  void addCursorAt(MonacoPosition position) {
    final MonacoSelection sel = MonacoSelection.caret(_clampPosition(position));
    if (sel == _selection || _extraSelections.contains(sel)) return;
    _extraSelections.add(sel);
    notifyListeners();
  }

  /// Adds a secondary caret one line above the primary caret.
  void addCursorAbove() => _addRelativeCursor(-1);

  /// Adds a secondary caret one line below the primary caret.
  void addCursorBelow() => _addRelativeCursor(1);

  /// Adds a caret `deltaLine` away from the *outermost* existing caret.
  ///
  /// TS `addCursorAbove`/`addCursorBelow` extend from the cursor furthest in
  /// that direction, so pressing "add cursor below" repeatedly walks downward
  /// instead of re-suggesting a line that already has a cursor. The component
  /// layer used to anchor on the primary caret, which made the second press a
  /// no-op.
  void _addRelativeCursor(int deltaLine) {
    final List<MonacoSelection> all = selections;
    MonacoPosition anchor = all.first.active;
    for (final MonacoSelection s in all) {
      final int line = s.active.lineNumber;
      final bool further =
          deltaLine < 0 ? line < anchor.lineNumber : line > anchor.lineNumber;
      if (further) anchor = s.active;
    }
    final int line =
        (anchor.lineNumber + deltaLine).clamp(1, lineCount < 1 ? 1 : lineCount);
    addCursorAt(MonacoPosition(line, anchor.column));
  }

  /// Adds an explicit secondary selection.
  void addSelection(MonacoSelection selection) {
    final MonacoSelection s = _clampSelection(selection);
    if (!_extraSelections.contains(s)) _extraSelections.add(s);
    notifyListeners();
  }

  /// Clears all secondary cursors/selections, keeping the primary one.
  void clearSecondarySelections() {
    if (_extraSelections.isEmpty) return;
    _extraSelections.clear();
    notifyListeners();
  }

  MonacoSelection _clampSelection(MonacoSelection selection) {
    return MonacoSelection(
      _clampPosition(selection.anchor),
      _clampPosition(selection.active),
    );
  }

  MonacoPosition _clampPosition(MonacoPosition position) {
    final int line = position.lineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final int maxColumn = lineLength(line) + 1;
    final int column = position.column.clamp(1, maxColumn < 1 ? 1 : maxColumn);
    return MonacoPosition(line, column);
  }

  @override
  void dispose() {
    _engineDecorations?.dispose();
    _engineViewModel?.dispose();
    _binding.dispose();
    super.dispose();
  }
}

/// Immutable snapshot for the in-memory undo stack.
class _EditSnapshot {
  const _EditSnapshot(this.text, this.selections);

  final String text;
  final List<MonacoSelection> selections;
}

/// One range replacement used for multi-cursor edits.
class _MultiEdit {
  const _MultiEdit(this.start, this.end, this.replacement);

  final int start;
  final int end;
  final String replacement;
}

/// A foldable range `[startLine, endLine]` (1-based, inclusive).
class FoldingRegion {
  const FoldingRegion({
    required this.startLine,
    required this.endLine,
    this.collapsed = false,
  });

  final int startLine;
  final int endLine;
  final bool collapsed;

  FoldingRegion copyWith({bool? collapsed}) => FoldingRegion(
        startLine: startLine,
        endLine: endLine,
        collapsed: collapsed ?? this.collapsed,
      );
}

/// Configuration service stub for the controller-owned language config registry.
///
/// Reports no overrides, which is what an editor with default language
/// settings sees.
class _ControllerConfigurationService {
  IDisposable onDidChangeConfiguration(void Function(Object) listener) =>
      _neverEventSub(listener);

  Object? getValue(String key, Map<String, Object?> overrides) => null;

  Object? inspect(String key, Map<String, Object?> overrides) => null;
}

/// Language service stub: every language id is "registered" so the view model
/// falls back to the default language configuration instead of throwing.
class _ControllerLanguageService implements LanguageServiceForConfig {
  @override
  bool isRegisteredLanguageId(String languageId) => true;
}

IDisposable _neverEventSub(dynamic listener) => _NeverDisposable();

class _NeverDisposable implements IDisposable {
  @override
  void dispose() {}
}
