// Editable side-by-side diff: two external controllers, a shared diff model,
// spacer view zones that keep both panes aligned, and hunk controls.
//
// Materialised rows: the two controllers are edited independently; a diff is
// recomputed on value changes and changed model lines are tinted (whole-line
// `removedLine` / `insertedLine` decorations from [SemiDiffTheme]). Rows where
// one side has no line become `diffSpacer` view zones on that side.
//
// Hide-unchanged / breadcrumb semantics (aligned with upstream
// `HideUnchangedRegionsFeature` + `UnchangedRegion`):
//   * Unchanged runs keep `contextLineCount` lines next to every change (and at
//     the document edge they touch); the middle collapses only when it holds at
//     least `minimumLineCount` rows (`UnchangedRegion.fromDiffs`). Both panes
//     fold the same row window, so they stay aligned.
//   * The collapsed band is a `diffCollapsed` view zone anchored after the last
//     visible line before the hidden window (`showInHiddenAreas: true`), and
//     every band queries the *modified* outline with the *modified* hidden
//     range, like upstream `CollapsedCodeOverlayWidget`.
//   * A band's top/bottom strips reveal `revealLineCount` hidden rows
//     (`UnchangedRegion.showMoreAbove` / `showMoreBelow`); revealing from the
//     bottom anchors the scroll so content below stays put. Tapping the band
//     unfolds the whole run (`showAll`). Clicking a breadcrumb reveals the
//     hidden target line from the bottom (`showModifiedLine` with
//     `RevealPreference.FromBottom`); like upstream's
//     `CollapsedCodeOverlayWidget` handler it does not scroll either pane (the
//     revealed target row appears directly below the band).
//   * The trail is rendered inside the band's own `diffCollapsed` view-zone row
//     (the placeholder row after the anchor line), so it never overlays the
//     anchor line's text. (An earlier implementation used a 220px content
//     widget anchored at the fold's first visible line; that bubble is gone.)
//   * `SemiCodeEditor` folds anchor on a visible head line, so a hidden window
//     that would start at model line 1 keeps its first row visible on both
//     panes. The window is trimmed by that row on both panes so the hidden
//     counts stay equal; this is the one documented deviation from upstream
//     `getHiddenModifiedRange`, whose range may start at line 1.
//   * Breadcrumb sources: an explicit `breadcrumbsSource`, then
//     `symbolProvider` / `symbolService`, then the global
//     `setBreadcrumbsSourceFactory` hook (upstream's contribution registers a
//     global factory; see `diff_breadcrumbs.dart`).
//
// Commands (registered on the two controllers, matching upstream ids):
//   `diffEditor.revert`, `diffEditor.toggleCollapseUnchangedRegions`,
//   `diffEditor.collapseAllUnchangedRegions`, `diffEditor.showAllUnchangedRegions`,
//   `editor.action.accessibleDiffViewer.next`/`prev`, and
//   `workbench.action.compareEditor.nextChange`/`previousChange` (F7 / Shift+F7
//   and Alt+F5 / Alt+Shift+F5).
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;

import '../range_mapping.dart' show DetailedLineRangeMapping;

import '../../commands/command_catalog.dart' show MonacoCommandMetadata;
import '../../commands/keybinding.dart'
    show EditorKey, EditorKeyChord, KeybindingRule;
import '../../controller/editor_options.dart';
import '../../controller/monaco_editor_controller.dart';
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/semi_code_editor.dart';
import '../../editor_view/monaco_content_widget.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../editor_view/view_zones.dart';
import '../../language/document_symbol.dart';
import '../../language/language_features.dart';
import '../../textbuffer/folding_model.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import '../../textbuffer/selection.dart';
import 'diff_theme.dart';
import 'diff_editor_api.dart' show revealFirstDiffCommandId;
import 'diff_unchanged_runs.dart';
import 'semi_diff_editor.dart';
import 'diff_view_model.dart';

export 'diff_breadcrumbs.dart';
export 'diff_breadcrumb_icons.dart';

class EditableDiffEditor extends StatefulWidget {
  const EditableDiffEditor({
    super.key,
    required this.originalController,
    required this.modifiedController,
    this.theme = SemiCodeTheme.vs,
    this.diffTheme,
    this.ignoreTrimWhitespace = true,
    this.maxComputationTimeMs = 5000,
    this.options,
    this.scrollState,
    this.renderMarginRevertIcon = true,
    this.hideUnchangedRegions = false,
    this.contextLineCount = 3,
    this.minimumLineCount = 3,
    this.revealLineCount = 20,
    this.breadcrumbsSource,
    this.symbolProvider,
    this.symbolService,
    this.persistentCollapseControl = false,
  });

  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;
  final SemiCodeTheme theme;
  final SemiDiffTheme? diffTheme;
  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;
  final MonacoEditorOptions? options;
  final EditorScrollState? scrollState;

  /// 1:1 option name: `diffEditor.renderMarginRevertIcon` (default `true`).
  ///
  /// Upstream renders a `RevertButton` glyph-margin widget per modified hunk
  /// (`features/revertButtonsFeature.ts`, gated by `shouldRenderOldRevertArrows`
  /// = `renderMarginRevertIcon && renderSideBySide && !readOnly && !renderGutterMenu`).
  /// The port has no glyph-margin *widget* lane, so this option gates the
  /// existing inline `→` / `←` hunk revert controls instead: `false` hides
  /// every per-hunk control in both panes, and a read-only modified editor
  /// hides them like upstream's `!readOnly` term. `renderSideBySide` is always
  /// true for this widget (the inline mode is a separate preview), and the
  /// `renderGutterMenu` term is treated as false because no gutter menu is
  /// rendered (documented gap: `renderGutterMenu` is unimplemented).
  final bool renderMarginRevertIcon;

  /// Collapse unchanged line runs in both panes
  /// (`diffEditor.hideUnchangedRegions.enabled`).
  final bool hideUnchangedRegions;

  /// Unchanged context lines kept next to each change and at touched document
  /// edges (`diffEditor.hideUnchangedRegions.contextLineCount`, default `3`).
  final int contextLineCount;

  /// Minimum hidden middle length for a run to collapse
  /// (`diffEditor.hideUnchangedRegions.minimumLineCount`, default `3`).
  final int minimumLineCount;

  /// Rows one top/bottom band strip reveals
  /// (`diffEditor.hideUnchangedRegions.revealLineCount`, default `20`).
  final int revealLineCount;

  /// Optional breadcrumb source for collapsed unchanged regions.
  ///
  /// When `null`, [symbolProvider] / [symbolService] are consulted, then the
  /// global [diffBreadcrumbsSourceFactory] (`setBreadcrumbsSourceFactory`);
  /// when none is configured, the bands show their "N hidden lines" label only.
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;

  /// Optional document-symbol provider for the modified controller's model.
  final DocumentSymbolProvider? symbolProvider;

  /// Optional document-symbol service for the modified controller. Takes
  /// precedence over [symbolProvider] when both are given.
  final DocumentSymbolService? symbolService;

  /// Keeps a "Collapse unchanged lines" control visible after a collapsed run
  /// was fully revealed.
  ///
  /// Mirrors `SemiDiffEditor.persistentCollapseControl` / upstream's
  /// `variant: 'compact'` disclosure toggle. Off by default: the default
  /// variant removes the band once a run is fully revealed.
  ///
  /// When on, the band centre is a focusable disclosure button with
  /// `aria-expanded` that toggles on Enter/Space and keeps keyboard focus;
  /// breadcrumb items are focusable `Go to {name}` buttons.
  final bool persistentCollapseControl;

  @override
  State<EditableDiffEditor> createState() => _EditableDiffEditorState();
}

class _EditableDiffEditorState extends State<EditableDiffEditor> {
  late EditorScrollState _scroll;
  bool _ownsScroll = false;
  String _lastOriginal = '';
  String _lastModified = '';
  List<EditorDecoration> _originalDecorations = const <EditorDecoration>[];
  List<EditorDecoration> _modifiedDecorations = const <EditorDecoration>[];
  List<DiffRow> _rows = const <DiffRow>[];
  List<DetailedLineRangeMapping> _changes = const <DetailedLineRangeMapping>[];
  int _hunkIndex = 0;
  late bool _hideUnchangedRegions;
  bool _alignedPreview = false;

  /// Runs the user unfolded (whole run) or that were revealed completely.
  /// Cleared whenever the text or hide toggle changes.
  final Set<int> _expandedRegions = <int>{};

  /// Partial reveal state per collapsed run, keyed by run id (row index of the
  /// run's first row). A run fully revealed moves to [_expandedRegions].
  final Map<int, DiffCollapseReveal> _revealedRegions =
      <int, DiffCollapseReveal>{};

  /// Fractional vertical drag distance accumulated on a reveal strip.
  double _dragLineAccum = 0;

  /// Focusable compact-disclosure targets, keyed by side + region id, so the
  /// disclosure keeps focus across the collapse/expand rebuild.
  final Map<String, FocusNode> _bandFocusNodes = <String, FocusNode>{};
  final Map<String, FocusNode> _breadcrumbFocusNodes = <String, FocusNode>{};

  FocusNode _bandFocusNode(String side, int id) => _bandFocusNodes.putIfAbsent(
    '$side:$id',
    () => FocusNode(debugLabel: 'EditableDiffBand-$side-$id'),
  );

  FocusNode _breadcrumbFocusNode(String side, int id, int index) =>
      _breadcrumbFocusNodes.putIfAbsent(
        '$side:$id:$index',
        () => FocusNode(debugLabel: 'EditableDiffBreadcrumb-$side-$id-$index'),
      );

  /// Controller that received the most recent accept/revert edit, so the
  /// toolbar undo/redo acts on the side the user just changed.
  MonacoEditorController? _lastAppliedController;

  /// Breadcrumb source loaded from [EditableDiffEditor.symbolProvider] /
  /// [EditableDiffEditor.symbolService], or from the global
  /// [diffBreadcrumbsSourceFactory] when neither per-widget provider is set;
  /// `null` until the source arrives or when nothing is configured.
  DiffEditorBreadcrumbsSource? _loadedBreadcrumbs;
  int _breadcrumbRequest = 0;
  CancellationTokenSource? _breadcrumbToken;

  /// View handles for both panes, used by the port-internal
  /// [revealFirstDiffCommandId] command (a host's
  /// `MonacoDiffEditor.revealFirstDiff` dispatches it when the facade's own
  /// handles are not attached). The editors detach the handles when they
  /// unmount; the widget disposes them afterwards.
  final SemiCodeEditorHandle _originalHandle = SemiCodeEditorHandle();
  final SemiCodeEditorHandle _modifiedHandle = SemiCodeEditorHandle();

  /// Text last used to resolve breadcrumbs and reset fold/reveal state. Kept
  /// separate from [_lastOriginal] / [_lastModified] so a theme or option
  /// recompute (which does not change content) does not re-query the symbol
  /// provider or re-collapse a fold the user expanded.
  String _lastBreadcrumbOriginal = '\u0000';
  String _lastBreadcrumbModified = '\u0000';
  String _lastBreadcrumbLanguage = '\u0000';

  DiffEditorBreadcrumbsSource? get _breadcrumbs =>
      widget.breadcrumbsSource ?? _loadedBreadcrumbs;

  /// Upstream's `_breadcrumbsSourceFactory` is observable: a factory registered
  /// after the editor mounted re-creates its source. Mirror that here.
  void _onBreadcrumbsFactoryChanged() {
    if (!mounted) return;
    // `_resolveBreadcrumbs` clears the loaded source synchronously and may
    // return early when no factory/provider remains; rebuild so the stale
    // trail is dropped in that case too.
    setState(_resolveBreadcrumbs);
  }

  /// Per-pane view zones: alignment spacers plus `diffCollapsed` bands for
  /// hidden unchanged runs. Both panes receive the same band heights, so their
  /// rows stay aligned.
  final ViewZoneController _originalViewZones = ViewZoneController();
  final ViewZoneController _modifiedViewZones = ViewZoneController();

  /// F7 / Shift+F7 (`editor.action.accessibleDiffViewer.next` / `prev`).
  ///
  /// Registered with a high weight so the diff navigation wins over the word
  /// highlighter's F7 binding while a diff pane is focused (upstream gives the
  /// accessible diff viewer the F7 chord inside a diff editor).
  static const List<KeybindingRule> _diffKeybindings = <KeybindingRule>[
    KeybindingRule(
      EditorKeyChord(EditorKey.f7),
      'editor.action.accessibleDiffViewer.next',
      weight: 2000,
    ),
    KeybindingRule(
      EditorKeyChord(EditorKey.f7, shift: true),
      'editor.action.accessibleDiffViewer.prev',
      weight: 2000,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _scroll = widget.scrollState ?? EditorScrollState();
    _ownsScroll = widget.scrollState == null;
    _hideUnchangedRegions = widget.hideUnchangedRegions;
    widget.originalController.addListener(_onControllerChanged);
    widget.modifiedController.addListener(_onControllerChanged);
    _registerCommands();
    // Force the first recompute to run even when both documents are empty, so
    // the symbol provider is queried.
    _lastOriginal = '\u0000';
    _lastModified = '\u0000';
    diffBreadcrumbsSourceFactoryListenable.addListener(
      _onBreadcrumbsFactoryChanged,
    );
    _recompute();
  }

  @override
  void didUpdateWidget(EditableDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.originalController, widget.originalController)) {
      oldWidget.originalController.removeListener(_onControllerChanged);
      widget.originalController.addListener(_onControllerChanged);
      _lastOriginal = '\u0000';
      _lastBreadcrumbOriginal = '\u0000';
      _lastAppliedController = null;
    }
    if (!identical(oldWidget.modifiedController, widget.modifiedController)) {
      oldWidget.modifiedController.removeListener(_onControllerChanged);
      widget.modifiedController.addListener(_onControllerChanged);
      _lastModified = '\u0000';
      _lastBreadcrumbModified = '\u0000';
      _lastBreadcrumbLanguage = '\u0000';
      _lastAppliedController = null;
    }
    if (!identical(oldWidget.originalController, widget.originalController) ||
        !identical(oldWidget.modifiedController, widget.modifiedController)) {
      _registerCommands();
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      if (_ownsScroll) _scroll.dispose();
      _scroll = widget.scrollState ?? EditorScrollState();
      _ownsScroll = widget.scrollState == null;
    }
    if (oldWidget.hideUnchangedRegions != widget.hideUnchangedRegions) {
      _hideUnchangedRegions = widget.hideUnchangedRegions;
      _resetCollapseState();
      _applyViewZones();
    }
    if (oldWidget.persistentCollapseControl !=
        widget.persistentCollapseControl) {
      _applyViewZones();
    }
    final bool collapseOptionsChanged =
        oldWidget.contextLineCount != widget.contextLineCount ||
        oldWidget.minimumLineCount != widget.minimumLineCount;
    if (collapseOptionsChanged) {
      _resetCollapseState();
      _lastOriginal = '';
      _lastModified = '';
    }
    if (oldWidget.ignoreTrimWhitespace != widget.ignoreTrimWhitespace ||
        oldWidget.maxComputationTimeMs != widget.maxComputationTimeMs ||
        oldWidget.theme != widget.theme ||
        oldWidget.diffTheme != widget.diffTheme) {
      _lastOriginal = '';
      _lastModified = '';
    }
    final bool breadcrumbConfigChanged =
        oldWidget.symbolProvider != widget.symbolProvider ||
        oldWidget.symbolService != widget.symbolService ||
        oldWidget.breadcrumbsSource != widget.breadcrumbsSource;
    final bool willRecomputeText =
        widget.originalController.value != _lastOriginal ||
        widget.modifiedController.value != _lastModified;
    if (breadcrumbConfigChanged && !willRecomputeText) {
      _resolveBreadcrumbs();
    }
    _recompute();
  }

  @override
  void dispose() {
    widget.originalController.removeListener(_onControllerChanged);
    widget.modifiedController.removeListener(_onControllerChanged);
    if (_ownsScroll) _scroll.dispose();
    _originalViewZones.dispose();
    _modifiedViewZones.dispose();
    for (final FocusNode node in _bandFocusNodes.values) {
      node.dispose();
    }
    for (final FocusNode node in _breadcrumbFocusNodes.values) {
      node.dispose();
    }
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    _originalHandle.dispose();
    _modifiedHandle.dispose();
    diffBreadcrumbsSourceFactoryListenable.removeListener(
      _onBreadcrumbsFactoryChanged,
    );
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
    super.dispose();
  }

  void _onControllerChanged(MonacoEditorChange change) {
    _recompute();
  }

  /// Registers the upstream diff-editor commands on both controllers.
  ///
  /// The handlers are no-ops once the controller is no longer owned by this
  /// widget, so swapping controllers or disposing the widget the controller
  /// outlives cannot drive stale state.
  void _registerCommands() {
    _registerCommandsOn(widget.originalController, isModified: false);
    _registerCommandsOn(widget.modifiedController, isModified: true);
  }

  void _registerCommandsOn(
    MonacoEditorController controller, {
    required bool isModified,
  }) {
    bool alive() =>
        identical(controller, widget.originalController) ||
        identical(controller, widget.modifiedController);

    const String category = '差异编辑器';
    void nav(String id, String title, String alias, int delta) {
      controller.registerCommand(
        id,
        (_) {
          if (alive()) _stepHunk(delta);
        },
        allowReadOnly: true,
        metadata: MonacoCommandMetadata(
          id: id,
          title: title,
          category: category,
          aliases: <String>[alias],
        ),
      );
    }

    nav(
      'workbench.action.compareEditor.nextChange',
      '转到下一个差异',
      'Go to Next Change',
      1,
    );
    nav(
      'workbench.action.compareEditor.previousChange',
      '转到上一个差异',
      'Go to Previous Change',
      -1,
    );
    nav(
      'editor.action.accessibleDiffViewer.next',
      '转到下一个差异（无障碍）',
      'Go to Next Difference',
      1,
    );
    nav(
      'editor.action.accessibleDiffViewer.prev',
      '转到上一个差异（无障碍）',
      'Go to Previous Difference',
      -1,
    );
    controller.registerCommand(
      revealFirstDiffCommandId,
      (_) {
        if (alive()) _revealFirstDiff();
      },
      allowReadOnly: true,
      metadata: const MonacoCommandMetadata(
        id: revealFirstDiffCommandId,
        title: '显示第一个差异',
        category: category,
        aliases: <String>['Reveal First Diff'],
      ),
    );
    controller.registerCommand(
      'diffEditor.toggleCollapseUnchangedRegions',
      (_) {
        if (alive()) _toggleHideUnchangedRegions();
      },
      allowReadOnly: true,
      metadata: const MonacoCommandMetadata(
        id: 'diffEditor.toggleCollapseUnchangedRegions',
        title: '切换折叠未变更区域',
        category: category,
        aliases: <String>['Toggle Collapse Unchanged Regions'],
      ),
    );
    controller.registerCommand(
      'diffEditor.collapseAllUnchangedRegions',
      (_) {
        if (alive()) _collapseAll();
      },
      allowReadOnly: true,
      metadata: const MonacoCommandMetadata(
        id: 'diffEditor.collapseAllUnchangedRegions',
        title: '折叠全部未变更区域',
        category: category,
        aliases: <String>['Collapse All Unchanged Regions'],
      ),
    );
    controller.registerCommand(
      'diffEditor.showAllUnchangedRegions',
      (_) {
        if (alive()) _expandAll();
      },
      allowReadOnly: true,
      metadata: const MonacoCommandMetadata(
        id: 'diffEditor.showAllUnchangedRegions',
        title: '展开全部未变更区域',
        category: category,
        aliases: <String>['Show All Unchanged Regions'],
      ),
    );
    if (isModified) {
      controller.registerCommand(
        'diffEditor.revert',
        (_) {
          if (alive()) _revertAtCursor();
        },
        metadata: const MonacoCommandMetadata(
          id: 'diffEditor.revert',
          title: '还原光标处的差异块',
          category: category,
          aliases: <String>['Revert', 'Revert Block'],
        ),
      );
    }
  }

  List<String> _lines(String value) => value.split(RegExp(r'\r\n|\r|\n'));

  void _recompute() {
    final String original = widget.originalController.value;
    final String modified = widget.modifiedController.value;
    final String languageId = widget.modifiedController.languageId;
    final bool textChanged =
        original != _lastOriginal || modified != _lastModified;
    final bool languageChanged = languageId != _lastBreadcrumbLanguage;
    if (!textChanged && !languageChanged) return;
    if (!textChanged) {
      // A language switch does not change the diff; it only changes which
      // symbols / providers the breadcrumb source resolves. Re-query it and
      // leave the rows and folds untouched.
      _lastBreadcrumbLanguage = languageId;
      _resolveBreadcrumbs();
      return;
    }
    _lastOriginal = original;
    _lastModified = modified;
    final bool contentChanged =
        original != _lastBreadcrumbOriginal ||
        modified != _lastBreadcrumbModified;
    if (contentChanged || languageChanged) {
      _lastBreadcrumbOriginal = original;
      _lastBreadcrumbModified = modified;
      _lastBreadcrumbLanguage = languageId;
      if (contentChanged) _resetCollapseState();
      _resolveBreadcrumbs();
    }
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final List<String> originalLines = _lines(original);
    final List<String> modifiedLines = _lines(modified);
    final DiffModel diff = DiffModel.compute(
      originalLines: originalLines,
      modifiedLines: modifiedLines,
      ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
      maxComputationTimeMs: widget.maxComputationTimeMs,
    );
    _rows = diff.rows;
    _changes = diff.changes;
    if (_hunkIndex >= _changes.length) {
      _hunkIndex = _changes.isEmpty ? 0 : _changes.length - 1;
    }
    final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
    final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];

    void addLineBorder(
      List<String> sourceLines,
      int modelLine,
      Color? borderColor,
      List<EditorDecoration> out,
    ) {
      if (borderColor == null) return;
      // Upstream `.line-insert` / `.line-delete` carry the HC
      // `diffEditor.*TextBorder` outline; `EditorDecoration.line` has no
      // border, so use the transparent-fill `bracketMatch` primitive (1px
      // outline) over the line's text, like the read-only diff model.
      final int endColumn = math.max(2, sourceLines[modelLine - 1].length + 1);
      out.add(
        EditorDecoration.bracketMatch(
          range: Range(modelLine, 1, modelLine, endColumn),
          color: transparentDiffDecoration,
          borderColor: borderColor,
        ),
      );
    }

    for (final DiffRow row in diff.rows) {
      if (row.originalLine != null &&
          (row.kind == DiffRowKind.deleted ||
              row.kind == DiffRowKind.modified)) {
        originalDecorations.add(
          EditorDecoration.line(
            range: Range(row.originalLine!, 1, row.originalLine!, 1),
            color: diffTheme.removedLine,
          ),
        );
        addLineBorder(
          originalLines,
          row.originalLine!,
          diffTheme.removedTextBorder,
          originalDecorations,
        );
      }
      if (row.modifiedLine != null &&
          (row.kind == DiffRowKind.inserted ||
              row.kind == DiffRowKind.modified)) {
        modifiedDecorations.add(
          EditorDecoration.line(
            range: Range(row.modifiedLine!, 1, row.modifiedLine!, 1),
            color: diffTheme.insertedLine,
          ),
        );
        addLineBorder(
          modifiedLines,
          row.modifiedLine!,
          diffTheme.insertedTextBorder,
          modifiedDecorations,
        );
      }
    }
    _applyViewZones();
    if (!mounted) return;
    setState(() {
      _originalDecorations = originalDecorations;
      _modifiedDecorations = modifiedDecorations;
    });
  }

  /// Resolved default line height of the panes, used for the bottom-reveal
  /// scroll anchor (same formula as `SemiCodeEditor._measureMetrics`).
  double _lineHeight() {
    final MonacoEditorOptions options = widget.options ?? MonacoEditorOptions();
    return EditorLineMetrics.resolve(
      fontSize: options.fontSize,
      lineHeight: options.lineHeight == 0 ? null : options.lineHeight,
      measuredCharWidth: 1,
      letterSpacing: options.letterSpacing,
      zoomLevelMultiplier: 1 + options.zoomLevel * 0.1,
      paddingTop: options.paddingTop,
      paddingBottom: options.paddingBottom,
    ).lineHeight;
  }

  // ---------------------------------------------------------------------------
  // Collapse state
  // ---------------------------------------------------------------------------

  void _resetCollapseState() {
    _expandedRegions.clear();
    _revealedRegions.clear();
  }

  /// Every collapsible unchanged run of the current diff, before reveal state.
  List<DiffUnchangedRun> _runs() {
    if (_rows.isEmpty) return const <DiffUnchangedRun>[];
    return computeDiffUnchangedRuns(
      _rows,
      contextLineCount: widget.contextLineCount,
      minimumLineCount: widget.minimumLineCount,
    );
  }

  /// Collapsed unchanged runs with the current reveal state applied.
  ///
  /// A run's hidden window is `[hiddenStartRow, hiddenEndRowExclusive)` before
  /// reveal. Because `FoldingRegion` anchors on a visible head line, a window
  /// starting at model line 1 keeps that first row visible; the row is trimmed
  /// on both panes so the hidden counts (and therefore the row alignment) stay
  /// identical.
  List<_EditableUnchangedRegion> _regions() {
    if (!_hideUnchangedRegions || _rows.isEmpty) {
      return const <_EditableUnchangedRegion>[];
    }
    final List<_EditableUnchangedRegion> result = <_EditableUnchangedRegion>[];
    for (final DiffUnchangedRun run in _runs()) {
      int hs = run.hiddenStartRow;
      final int he = run.hiddenEndRowExclusive;
      // `FoldingRegion(startLine, endLine)` always keeps `startLine` visible,
      // and the band is anchored after `hiddenStart - 1`; a hidden window that
      // would start at model line 1 therefore keeps that first row visible on
      // both panes. Rows are aligned, so a single side reaching line 1 also
      // means the same row is trimmed for the other side.
      while (hs < he &&
          (_rows[hs].originalLine == 1 || _rows[hs].modifiedLine == 1)) {
        hs++;
      }
      if (hs >= he) continue;
      final int baseCount = he - hs;
      final DiffCollapseReveal reveal =
          _revealedRegions[run.id] ?? DiffCollapseReveal.none;
      final int top = reveal.top.clamp(0, baseCount);
      final int bottom = reveal.bottom.clamp(0, baseCount - top);
      final bool fullyRevealed =
          _expandedRegions.contains(run.id) || top + bottom >= baseCount;
      // The default presentation removes the band once the run is fully
      // revealed; `persistentCollapseControl` (upstream compact disclosure)
      // keeps a "Collapse unchanged lines" row at the former hidden window.
      if (fullyRevealed && !widget.persistentCollapseControl) continue;
      final int rowStart = fullyRevealed ? hs : hs + top;
      final int rowEnd = fullyRevealed ? hs : he - bottom;
      final DiffRow firstHidden = _rows[rowStart];
      final DiffRow lastHidden = fullyRevealed
          ? firstHidden
          : _rows[rowEnd - 1];
      final int? firstOriginal = firstHidden.originalLine;
      final int? lastOriginal = lastHidden.originalLine;
      final int? firstModified = firstHidden.modifiedLine;
      final int? lastModified = lastHidden.modifiedLine;
      if (firstOriginal == null ||
          lastOriginal == null ||
          firstModified == null ||
          lastModified == null) {
        continue;
      }
      result.add(
        _EditableUnchangedRegion(
          run: run,
          hiddenStartRow: hs,
          hiddenEndRowExclusive: he,
          // For the persistent control the ranges are empty and anchored at
          // the first previously-hidden row: the band anchors before it and
          // breadcrumbs query nothing.
          originalHiddenRange: fullyRevealed
              ? LineRange(firstOriginal, firstOriginal)
              : LineRange(firstOriginal, lastOriginal + 1),
          modifiedHiddenRange: fullyRevealed
              ? LineRange(firstModified, firstModified)
              : LineRange(firstModified, lastModified + 1),
          revealedTop: fullyRevealed ? 0 : top,
          revealedBottom: fullyRevealed ? 0 : bottom,
          fullyRevealed: fullyRevealed,
          keyOriginalLine: _rows[run.startRow].originalLine ?? firstOriginal,
          keyModifiedLine: _rows[run.startRow].modifiedLine ?? firstModified,
        ),
      );
    }
    return result;
  }

  _EditableUnchangedRegion? _regionById(int id) {
    for (final _EditableUnchangedRegion region in _regions()) {
      if (region.id == id) return region;
    }
    return null;
  }

  /// Toggles a whole run (`UnchangedRegion.showAll` / `collapseAll`).
  void _expandRegion(int id) {
    setState(() {
      _expandedRegions.add(id);
      _revealedRegions.remove(id);
      _applyViewZones();
    });
  }

  void _collapseAll() {
    setState(() {
      _resetCollapseState();
      _applyViewZones();
    });
  }

  void _expandAll() {
    setState(() {
      for (final DiffUnchangedRun run in _runs()) {
        _expandedRegions.add(run.id);
      }
      _revealedRegions.clear();
      _applyViewZones();
    });
  }

  void _toggleHideUnchangedRegions() {
    setState(() {
      _hideUnchangedRegions = !_hideUnchangedRegions;
      _resetCollapseState();
      _applyViewZones();
    });
  }

  /// Reveals up to [EditableDiffEditor.revealLineCount] hidden rows above or
  /// below the band (`UnchangedRegion.showMoreAbove` / `showMoreBelow`).
  ///
  /// Revealing from the bottom inserts rows below the band, so the shared
  /// scroll offset is moved down by the inserted rows after layout, keeping the
  /// content below the region steady.
  void _revealMore(int id, {required bool above}) {
    final int step = widget.revealLineCount;
    if (step <= 0) return;
    final _EditableUnchangedRegion? region = _regionById(id);
    if (region == null || region.fullyRevealed) return;
    final int baseCount = region.baseHiddenCount;
    int top = region.revealedTop;
    int bottom = region.revealedBottom;
    int addedBottom = 0;
    if (above) {
      top = math.min(top + step, baseCount - bottom);
    } else {
      bottom = math.min(bottom + step, baseCount - top);
      addedBottom = bottom - region.revealedBottom;
    }
    final bool fullyRevealed = top + bottom >= baseCount;
    setState(() {
      if (fullyRevealed) {
        _expandedRegions.add(id);
        _revealedRegions.remove(id);
      } else {
        _revealedRegions[id] = DiffCollapseReveal(top: top, bottom: bottom);
      }
      _applyViewZones();
    });
    if (addedBottom > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(
          top: _scroll.scrollTop + addedBottom * _lineHeight(),
        );
      });
    }
  }

  /// Continuous strip reveal: adjusts the reveal window by [deltaLines] lines
  /// relative to the region's current revealed top/bottom.
  ///
  /// Dragging the top strip down reveals more at the top; dragging the bottom
  /// strip up reveals more at the bottom. Revealing from the bottom anchors the
  /// scroll so content below stays put (`_runWithLowerScrollAnchor`).
  void _revealByLines(int id, {required bool above, required int deltaLines}) {
    if (deltaLines == 0) return;
    final _EditableUnchangedRegion? region = _regionById(id);
    if (region == null || region.fullyRevealed) return;
    final int baseCount = region.baseHiddenCount;
    int top = region.revealedTop;
    int bottom = region.revealedBottom;
    final int oldBottom = bottom;
    if (above) {
      top = (top + deltaLines).clamp(0, baseCount - bottom);
    } else {
      bottom = (bottom - deltaLines).clamp(0, baseCount - top);
    }
    final bool fullyRevealed = top + bottom >= baseCount;
    setState(() {
      if (fullyRevealed) {
        _expandedRegions.add(id);
        _revealedRegions.remove(id);
      } else {
        _revealedRegions[id] = DiffCollapseReveal(top: top, bottom: bottom);
      }
      _applyViewZones();
    });
    final int addedBottom = bottom - oldBottom;
    if (addedBottom != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(
          top: _scroll.scrollTop + addedBottom * _lineHeight(),
        );
      });
    }
  }

  /// Collapses a fully revealed run while
  /// [EditableDiffEditor.persistentCollapseControl] keeps its control visible.
  void _collapseRegion(int id) {
    setState(() {
      _expandedRegions.remove(id);
      _revealedRegions.remove(id);
      _applyViewZones();
    });
  }

  // ---------------------------------------------------------------------------
  // View zones
  // ---------------------------------------------------------------------------

  void _applyViewZones() {
    final List<_EditableUnchangedRegion> regions = _regions();
    _originalViewZones.setZones(<ViewZoneSpec>[
      ..._spacerZones(originalSide: true),
      ..._bandZones(regions, originalSide: true),
    ]);
    _modifiedViewZones.setZones(<ViewZoneSpec>[
      ..._spacerZones(originalSide: false),
      ..._bandZones(regions, originalSide: false),
    ]);
  }

  /// View zones for the rows where [originalSide] has no line.
  ///
  /// Consecutive spacer rows collapse into one zone of `heightInLines`, so a
  /// 3-line insertion on the other side costs one zone, not three. Zones carry
  /// no builder: they only reserve vertical space (the diagonal fill comes from
  /// the unchanged spacer decoration path) and `capture` clicks so a click on a
  /// spacer cannot move the caret.
  List<ViewZoneSpec> _spacerZones({required bool originalSide}) {
    final List<ViewZoneSpec> zones = <ViewZoneSpec>[];
    int? anchor;
    int runLength = 0;
    int runStartRow = 0;

    void flush() {
      if (runLength == 0) return;
      zones.add(
        ViewZoneSpec(
          id: 'diffSpacer:${originalSide ? 'original' : 'modified'}:$runStartRow',
          afterModelLine: anchor ?? 0,
          heightInLines: runLength,
          showInHiddenAreas: true,
          kind: ViewZoneKind.diffSpacer,
          hitPolicy: ViewZoneHitPolicy.capture,
        ),
      );
      runLength = 0;
    }

    for (int row = 0; row < _rows.length; row++) {
      final DiffRow diffRow = _rows[row];
      final int? line = originalSide
          ? diffRow.originalLine
          : diffRow.modifiedLine;
      if (line == null) {
        if (runLength == 0) runStartRow = row;
        runLength++;
      } else {
        flush();
        anchor = line;
      }
    }
    flush();
    return zones;
  }

  /// One `diffCollapsed` band per collapsed run.
  ///
  /// Upstream anchors the placeholder zone after the line before the hidden
  /// range (`getHiddenOriginalRange().startLineNumber - 1` on the original
  /// pane, `getHiddenModifiedRange().startLineNumber - 1` on the modified
  /// pane). `showInHiddenAreas` is true like upstream `PlaceholderViewZone`,
  /// and `capture` makes the band own its clicks instead of moving the caret
  /// to the surrounding line.
  List<ViewZoneSpec> _bandZones(
    List<_EditableUnchangedRegion> regions, {
    required bool originalSide,
  }) {
    final String side = originalSide ? 'original' : 'modified';
    return <ViewZoneSpec>[
      for (final _EditableUnchangedRegion region in regions)
        ViewZoneSpec(
          id: 'diffBand:$side:${region.id}',
          afterModelLine: originalSide
              ? region.originalHiddenRange.startLineNumber - 1
              : region.modifiedHiddenRange.startLineNumber - 1,
          heightInLines: 1,
          showInHiddenAreas: true,
          kind: ViewZoneKind.diffCollapsed,
          hitPolicy: ViewZoneHitPolicy.capture,
          builder: (BuildContext context) =>
              _buildBand(context, region: region, originalSide: originalSide),
        ),
    ];
  }

  List<FoldingRegion> _collapsedRegions(
    List<_EditableUnchangedRegion> regions, {
    required bool originalSide,
  }) {
    return <FoldingRegion>[
      for (final _EditableUnchangedRegion region in regions)
        if (!region.fullyRevealed)
          if (originalSide)
            FoldingRegion(
              startLine: region.originalHiddenRange.startLineNumber - 1,
              endLine: region.originalHiddenRange.endLineNumberExclusive - 1,
              isCollapsed: true,
            )
          else
            FoldingRegion(
              startLine: region.modifiedHiddenRange.startLineNumber - 1,
              endLine: region.modifiedHiddenRange.endLineNumberExclusive - 1,
              isCollapsed: true,
            ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Collapsed band widget
  // ---------------------------------------------------------------------------

  Widget _buildBand(
    BuildContext context, {
    required _EditableUnchangedRegion region,
    required bool originalSide,
  }) {
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final String side = originalSide ? 'original' : 'modified';
    final int id = region.id;
    final int keyLine = originalSide
        ? region.keyOriginalLine
        : region.keyModifiedLine;
    final TextStyle labelStyle = TextStyle(
      color: diffTheme.unchangedRegionForeground,
      fontSize: 11,
    );
    final DiffEditorBreadcrumbsSource? source = _breadcrumbs;
    final bool persistent = region.fullyRevealed;
    final List<DiffBreadcrumbItem> items = persistent || source == null
        ? const <DiffBreadcrumbItem>[]
        : source.getBreadcrumbItems(region.modifiedHiddenRange);
    final double stripHeight = math.max(4, _lineHeight() / 3);
    // Upstream compact disclosure variant (`variant: 'compact'`, exposed as
    // [EditableDiffEditor.persistentCollapseControl]): the centre is a
    // focusable disclosure button (`role=button`, `aria-expanded`) and the
    // breadcrumbs are focusable buttons.
    final bool disclosure = widget.persistentCollapseControl;
    final String visibleLabel = persistent
        ? 'Collapse unchanged lines'
        : '${region.remainingHiddenCount} hidden lines';
    final String semanticLabel = disclosure
        ? (persistent
              ? 'Collapse unchanged lines'
              : 'Show ${region.remainingHiddenCount} hidden lines')
        : visibleLabel;
    final FocusNode? disclosureFocus = disclosure
        ? _bandFocusNode(side, id)
        : null;

    void activate({bool fromKeyboard = false}) {
      if (!fromKeyboard && disclosure && disclosureFocus != null) {
        disclosureFocus.requestFocus();
      }
      if (persistent) {
        _collapseRegion(id);
      } else {
        _expandRegion(id);
      }
    }

    KeyEventResult handleDisclosureKey(FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final LogicalKeyboardKey key = event.logicalKey;
      if (key != LogicalKeyboardKey.enter &&
          key != LogicalKeyboardKey.numpadEnter &&
          key != LogicalKeyboardKey.space) {
        return KeyEventResult.ignored;
      }
      final bool hadFocus = disclosureFocus?.hasFocus ?? false;
      activate(fromKeyboard: true);
      if (hadFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) disclosureFocus?.requestFocus();
        });
      }
      return KeyEventResult.handled;
    }

    Widget labelControl = Text(
      visibleLabel,
      style: labelStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (disclosure) {
      labelControl = Focus(
        key: ValueKey<String>('editable-diff-unchanged-disclosure-$side'),
        focusNode: disclosureFocus,
        onKeyEvent: handleDisclosureKey,
        child: Semantics(
          button: true,
          expanded: persistent,
          label: semanticLabel,
          excludeSemantics: true,
          onTap: activate,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: activate,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: labelControl,
            ),
          ),
        ),
      );
    } else {
      labelControl = Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        onTap: activate,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: activate,
          child: labelControl,
        ),
      );
    }

    return GestureDetector(
      key: ValueKey<String>('editable-diff-unchanged-band-$side-$keyLine'),
      behavior: HitTestBehavior.opaque,
      // Single tap unfolds the whole run (or collapses the persistent
      // control). Double click is bound on the label only, mirroring
      // upstream's "Double click to unfold" label binding while keeping the
      // top/bottom strips and breadcrumbs immediate.
      onTap: activate,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: diffTheme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: diffTheme.border),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              // Both the label and the trail are flexible so a narrow pane
              // never paints outside the band: the label ellipsizes only when a
              // trail shares the row, and the trail scrolls horizontally when
              // it has more items than fit. This mirrors the read-only diff
              // pane's band and upstream's centered overlay.
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Flexible(child: labelControl),
                  if (items.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 6),
                    Text('|', style: labelStyle),
                    const SizedBox(width: 6),
                    Flexible(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            for (int i = 0; i < items.length; i++) ...<Widget>[
                              _buildBreadcrumbTrailItem(
                                region: region,
                                item: items[i],
                                index: i,
                                side: side,
                                keyLine: keyLine,
                                labelStyle: labelStyle,
                                focusable: disclosure,
                              ),
                              if (i != items.length - 1)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: buildDiffBreadcrumbSeparator(
                                    size: (labelStyle.fontSize ?? 11) + 1,
                                    color: labelStyle.color,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // Upstream's `CollapsedCodeOverlayWidget` puts clickable strips along
          // the top and bottom of the band (`diff.hiddenLines.top` / `.bottom`):
          // clicking them reveals only the top/bottom of the run. The centre
          // unfolds the whole run.
          if (!persistent && widget.revealLineCount > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: stripHeight,
              child: _buildRevealStrip(
                region: region,
                originalSide: originalSide,
                keyLine: keyLine,
                above: true,
              ),
            ),
          if (!persistent && widget.revealLineCount > 0)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: stripHeight,
              child: _buildRevealStrip(
                region: region,
                originalSide: originalSide,
                keyLine: keyLine,
                above: false,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRevealStrip({
    required _EditableUnchangedRegion region,
    required bool originalSide,
    required int keyLine,
    required bool above,
  }) {
    final String side = originalSide ? 'original' : 'modified';
    return Semantics(
      button: true,
      label: above ? 'Show more lines above' : 'Show more lines below',
      child: GestureDetector(
        key: ValueKey<String>(
          'editable-diff-reveal-${above ? 'above' : 'below'}-$side-$keyLine',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: () => _revealMore(region.id, above: above),
        onVerticalDragStart: (_) => _dragLineAccum = 0,
        onVerticalDragUpdate: (DragUpdateDetails details) {
          _dragLineAccum += details.delta.dy;
          final double lineHeight = _lineHeight();
          if (lineHeight <= 0) return;
          final int lines = (_dragLineAccum / lineHeight).truncate();
          if (lines == 0) return;
          _dragLineAccum -= lines * lineHeight;
          _revealByLines(region.id, above: above, deltaLines: lines);
        },
        onVerticalDragEnd: (_) => _dragLineAccum = 0,
        onVerticalDragCancel: () => _dragLineAccum = 0,
        child: const SizedBox.expand(),
      ),
    );
  }

  /// One tappable breadcrumb item: upstream renders `SymbolKinds.toIcon(kind)`
  /// before the label; a missing/unknown kind degrades to the label alone.
  Widget _buildBreadcrumbTrailItem({
    required _EditableUnchangedRegion region,
    required DiffBreadcrumbItem item,
    required int index,
    required String side,
    required int keyLine,
    required TextStyle labelStyle,
    bool focusable = false,
  }) {
    final double iconSize = (labelStyle.fontSize ?? 11) + 2;
    final Widget? icon = buildDiffBreadcrumbKindIcon(
      item.kind,
      key: ValueKey<String>(
        'editable-diff-breadcrumb-icon-$side-$keyLine-$index',
      ),
      size: iconSize,
      color: labelStyle.color,
    );
    final Widget tappable = GestureDetector(
      key: ValueKey<String>('editable-diff-breadcrumb-$side-$keyLine-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _revealBreadcrumb(region, item),
      child: Semantics(
        button: true,
        label: 'Go to ${item.name}',
        excludeSemantics: true,
        onTap: () => _revealBreadcrumb(region, item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[icon, const SizedBox(width: 3)],
              Text(item.name, style: labelStyle),
            ],
          ),
        ),
      ),
    );
    if (!focusable) return tappable;
    // Upstream compact variant: breadcrumb items are focusable buttons
    // (`tabIndex=0`, `role=button`, `aria-label="Go to {name}"`) activated by
    // Enter/Space.
    final FocusNode node = _breadcrumbFocusNode(side, region.id, index);
    return Focus(
      key: ValueKey<String>(
        'editable-diff-breadcrumb-focus-$side-$keyLine-$index',
      ),
      focusNode: node,
      onKeyEvent: (FocusNode focusNode, KeyEvent event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final LogicalKeyboardKey key = event.logicalKey;
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space) {
          _revealBreadcrumb(region, item);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: tappable,
    );
  }

  /// Reveals the region up to the breadcrumb's hidden line from the bottom
  /// (`UnchangedRegion.showModifiedLine` with `RevealPreference.FromBottom`).
  ///
  /// The breadcrumb item is in modified coordinates and the click behaves like
  /// upstream's `CollapsedCodeOverlayWidget` on both panes: it only changes the
  /// shared hidden areas. Neither pane is scrolled and the original pane is not
  /// given a mapped original reveal line; the revealed target row appears
  /// directly below the band.
  void _revealBreadcrumb(
    _EditableUnchangedRegion region,
    DiffBreadcrumbItem item,
  ) {
    final int hs = region.hiddenStartRow;
    final int he = region.hiddenEndRowExclusive;
    int? targetRow;
    for (int row = hs; row < he; row++) {
      if (_rows[row].modifiedLine == item.startLineNumber) {
        targetRow = row;
        break;
      }
    }
    if (targetRow == null) {
      // The item no longer starts inside this run's row window (stale
      // breadcrumbs between a reveal and the next frame); ignore it rather
      // than revealing an unrelated line.
      return;
    }
    final int top = region.revealedTop;
    int bottom = region.revealedBottom;
    final int baseCount = region.baseHiddenCount;
    final int visibleTopRow = hs + top;
    final int visibleBottomRow = he - bottom;
    if (targetRow >= visibleTopRow && targetRow < visibleBottomRow) {
      // Hidden: reveal every row from the target down to the end of the hidden
      // window; rows already visible below stay visible.
      bottom = he - targetRow;
    }
    final bool fullyRevealed = top + bottom >= baseCount;
    setState(() {
      if (fullyRevealed) {
        _expandedRegions.add(region.id);
        _revealedRegions.remove(region.id);
      } else if (bottom != region.revealedBottom) {
        _revealedRegions[region.id] = DiffCollapseReveal(
          top: top,
          bottom: bottom,
        );
      }
      _applyViewZones();
    });
  }

  // ---------------------------------------------------------------------------
  // Hunk actions
  // ---------------------------------------------------------------------------

  String _joinText(String originalValue, List<String> lines) {
    final String eol = originalValue.contains('\r\n') ? '\r\n' : '\n';
    return lines.join(eol);
  }

  void _applyHunk({required bool fromOriginal}) {
    _applyChangeAt(_hunkIndex, fromOriginal: fromOriginal);
  }

  void _applyChangeAt(int index, {required bool fromOriginal}) {
    if (index < 0 || index >= _changes.length) return;
    _applyMapping(_changes[index], fromOriginal: fromOriginal);
  }

  /// Copies one change's lines from the source side into the destination side.
  ///
  /// The write goes through `controller.value`, which applies the smallest
  /// edit and closes an undo step, so `undo` on the destination reverts it.
  void _applyMapping(
    DetailedLineRangeMapping change, {
    required bool fromOriginal,
  }) {
    final MonacoEditorController source = fromOriginal
        ? widget.originalController
        : widget.modifiedController;
    final MonacoEditorController destination = fromOriginal
        ? widget.modifiedController
        : widget.originalController;
    final LineRange sourceRange = fromOriginal
        ? change.original
        : change.modified;
    final LineRange destinationRange = fromOriginal
        ? change.modified
        : change.original;
    final List<String> sourceLines = _lines(source.value);
    final List<String> destinationLines = _lines(destination.value);
    final List<String> replacement = sourceLines.sublist(
      (sourceRange.startLineNumber - 1).clamp(0, sourceLines.length),
      (sourceRange.endLineNumberExclusive - 1).clamp(0, sourceLines.length),
    );
    final int start = (destinationRange.startLineNumber - 1).clamp(
      0,
      destinationLines.length,
    );
    final int end = (destinationRange.endLineNumberExclusive - 1).clamp(
      0,
      destinationLines.length,
    );
    final List<String> next = <String>[
      ...destinationLines.take(start),
      ...replacement,
      ...destinationLines.skip(end),
    ];
    destination.value = _joinText(destination.value, next);
    _lastAppliedController = destination;
  }

  /// 1:1-ish with `revertFocusedRangeMappings`: reverts every hunk whose
  /// modified range intersects the modified editor's selection (or cursor line)
  /// by copying the original text into the modified model.
  ///
  /// Upstream requires the modified editor to have text focus; EditableDiff
  /// registers the command only on the modified controller, so
  /// `executeCommand('diffEditor.revert')` on the original controller returns
  /// `false` while the modified one reverts the selected hunks. All targets are
  /// merged into one edit so the revert is a single undo step (upstream wraps
  /// `executeEdits` in `pushUndoStop`).
  void _revertAtCursor() {
    final MonacoEditorController modified = widget.modifiedController;
    if (_changes.isEmpty || modified.selections.isEmpty) return;
    final Selection primary = modified.primarySelection;
    final int startLine = math.min(
      primary.startLineNumber,
      primary.endLineNumber,
    );
    final int endLine = math.max(
      primary.startLineNumber,
      primary.endLineNumber,
    );
    final LineRange selected = LineRange(startLine, endLine + 1);
    final List<DetailedLineRangeMapping> targets = <DetailedLineRangeMapping>[
      for (final DetailedLineRangeMapping change in _changes)
        if (change.modified.intersect(selected) != null) change,
    ];
    if (targets.isEmpty) return;
    targets.sort(
      (DetailedLineRangeMapping a, DetailedLineRangeMapping b) =>
          b.modified.startLineNumber.compareTo(a.modified.startLineNumber),
    );
    final List<String> originalLines = _lines(widget.originalController.value);
    final List<String> lines = _lines(modified.value);
    for (final DetailedLineRangeMapping change in targets) {
      // Bottom-up: replacing a later hunk never invalidates the line numbers of
      // the earlier hunks above it.
      final List<String> replacement = originalLines.sublist(
        (change.original.startLineNumber - 1).clamp(0, originalLines.length),
        (change.original.endLineNumberExclusive - 1).clamp(
          0,
          originalLines.length,
        ),
      );
      final int start = (change.modified.startLineNumber - 1).clamp(
        0,
        lines.length,
      );
      final int end = (change.modified.endLineNumberExclusive - 1).clamp(
        0,
        lines.length,
      );
      lines.replaceRange(start, end, replacement);
    }
    final String next = _joinText(modified.value, lines);
    if (next == modified.value) return;
    modified.value = next;
    _lastAppliedController = modified;
  }

  void _acceptAll({required bool fromOriginal}) {
    final MonacoEditorController destination = fromOriginal
        ? widget.modifiedController
        : widget.originalController;
    if (fromOriginal) {
      destination.value = widget.originalController.value;
    } else {
      destination.value = widget.modifiedController.value;
    }
    _lastAppliedController = destination;
  }

  MonacoEditorController _lastEditedController() {
    final MonacoEditorController? last = _lastAppliedController;
    if (last != null &&
        (identical(last, widget.originalController) ||
            identical(last, widget.modifiedController))) {
      return last;
    }
    return widget.modifiedController;
  }

  void _undoLastApply() {
    final MonacoEditorController target = _lastEditedController();
    if (target.canUndo) target.undo();
  }

  void _redoLastApply() {
    final MonacoEditorController target = _lastEditedController();
    if (target.canRedo) target.redo();
  }

  void _stepHunk(int delta) {
    if (_changes.isEmpty || !mounted) return;
    setState(() {
      _hunkIndex = (_hunkIndex + delta + _changes.length) % _changes.length;
    });
  }

  /// Centers the first change, mirroring upstream `revealFirstDiff()` ->
  /// `_goTo(diffs[0])` (`diffEditorWidget.ts`): the facade moves the modified
  /// cursor; this method scrolls the viewport with `revealRangeInCenter`.
  ///
  /// With the split panes mounted the pane handles know about view zones and
  /// hidden-line offsets, so they reveal the exact modified range. In the
  /// aligned-preview mode (`SemiDiffEditor`, no handles) it falls back to the
  /// shared scroll state with the fixed line-height arithmetic.
  void _revealFirstDiff() {
    if (_changes.isEmpty || !mounted) return;
    final DetailedLineRangeMapping first = _changes.first;
    setState(() => _hunkIndex = 0);
    final LineRange modified = first.modified;
    if (_modifiedHandle.isAttached) {
      _modifiedHandle.revealRange(
        Range(
          modified.startLineNumber,
          1,
          modified.endLineNumberExclusive,
          1,
        ),
        revealType: MonacoRevealType.center,
      );
      return;
    }
    final double lineHeight = _lineHeight();
    final double top = (modified.startLineNumber - 1) * lineHeight;
    final double centered = top - (_scroll.viewportHeight - lineHeight) / 2;
    _scroll.setScrollPosition(top: centered < 0 ? 0 : centered);
  }

  /// F7 / Shift+F7 (accessible diff viewer next/prev) and Alt+F5 /
  /// Alt+Shift+F5 (`workbench.action.compareEditor.nextChange` / `previousChange`).
  ///
  /// Only the key-down event steps: Flutter delivers both down and up to
  /// `onKeyEvent`, and acting on both would advance two hunks per press. F7 is
  /// consumed by the high-weight keybinding passed to `SemiCodeEditor`; the
  /// ancestor handler is the fallback when no diff pane has focus.
  KeyEventResult _handleHunkKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool shift = keyboard.isShiftPressed;
    final bool alt = keyboard.isAltPressed;
    if (event.logicalKey == LogicalKeyboardKey.f7) {
      _stepHunk(shift ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.f5 && alt) {
      _stepHunk(shift ? -1 : 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildHunkBar(SemiDiffTheme diffTheme) {
    final Color fg = widget.theme.colors.foreground;
    final TextStyle style = TextStyle(
      color: fg.withValues(alpha: 0.8),
      fontSize: 12,
    );
    Widget action(String key, String label, VoidCallback onTap) {
      return GestureDetector(
        key: ValueKey<String>(key),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(label, style: style),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: widget.theme.colors.background,
        border: Border(bottom: BorderSide(color: diffTheme.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _changes.isEmpty
                  ? '无差异'
                  : '差异 ${_hunkIndex + 1}/${_changes.length}',
              key: const ValueKey<String>('editable-diff-hunk-count'),
              style: style,
            ),
          ),
          action('editable-diff-undo', '撤销', _undoLastApply),
          action('editable-diff-redo', '重做', _redoLastApply),
          if (_changes.isNotEmpty) ...<Widget>[
            action('editable-diff-prev', '上一个', () => _stepHunk(-1)),
            action('editable-diff-next', '下一个', () => _stepHunk(1)),
            action(
              'editable-diff-accept-left',
              '采用左侧',
              () => _applyHunk(fromOriginal: true),
            ),
            action(
              'editable-diff-accept-right',
              '采用右侧',
              () => _applyHunk(fromOriginal: false),
            ),
            action(
              'editable-diff-all-left',
              '全部左侧',
              () => _acceptAll(fromOriginal: true),
            ),
            action(
              'editable-diff-all-right',
              '全部右侧',
              () => _acceptAll(fromOriginal: false),
            ),
          ],
          action(
            'editable-diff-toggle-unchanged',
            _hideUnchangedRegions ? '显示未变更' : '隐藏未变更',
            _toggleHideUnchangedRegions,
          ),
          action(
            'editable-diff-toggle-aligned',
            _alignedPreview ? '返回编辑' : '对齐预览',
            () => setState(() => _alignedPreview = !_alignedPreview),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Breadcrumbs
  // ---------------------------------------------------------------------------

  /// Loads breadcrumbs for the modified controller.
  ///
  /// Precedence:
  ///   1. an explicit [EditableDiffEditor.breadcrumbsSource] (read directly by
  ///      `_breadcrumbs`, so nothing is loaded here);
  ///   2. the per-widget [EditableDiffEditor.symbolService] /
  ///      [EditableDiffEditor.symbolProvider];
  ///   3. the global [diffBreadcrumbsSourceFactory] (`setBreadcrumbsSourceFactory`).
  ///
  /// The visible source stays `null` until it arrives.
  void _resolveBreadcrumbs() {
    final DocumentSymbolProvider? provider = widget.symbolProvider;
    final DocumentSymbolService? service = widget.symbolService;
    final DiffBreadcrumbsSourceFactory? factory = diffBreadcrumbsSourceFactory;
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    final int request = ++_breadcrumbRequest;
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
    _lastBreadcrumbLanguage = widget.modifiedController.languageId;
    // A per-widget source wins; like upstream's `!factory` case there is
    // nothing to create.
    if (widget.breadcrumbsSource != null) return;
    if (provider == null && service == null && factory == null) return;
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _breadcrumbToken = tokenSource;
    final Future<DiffEditorBreadcrumbsSource?> future;
    if (service != null) {
      future = loadDiffBreadcrumbsFromService(
        service: service,
        controller: widget.modifiedController,
        token: tokenSource.token,
      );
    } else if (provider != null) {
      future = loadDiffBreadcrumbsFromProvider(
        provider: provider,
        document: widget.modifiedController.model,
        token: tokenSource.token,
      );
    } else {
      // Global factory: upstream builds `_modifiedOutlineSource` from
      // `_editors.modifiedModel`, so hand it the live modified model and the
      // current language.
      final MonacoEditorController controller = widget.modifiedController;
      future = Future<DiffEditorBreadcrumbsSource?>.sync(
        () => factory!(controller.model, controller.languageId),
      );
    }
    future
        .then<void>((DiffEditorBreadcrumbsSource? source) {
          if (!mounted ||
              request != _breadcrumbRequest ||
              tokenSource.isCancelled) {
            source?.dispose();
            return;
          }
          setState(() => _loadedBreadcrumbs = source);
        })
        .catchError((Object _) {
          if (!mounted ||
              request != _breadcrumbRequest ||
              tokenSource.isCancelled) {
            return;
          }
          setState(() => _loadedBreadcrumbs = null);
        });
  }

  // ---------------------------------------------------------------------------
  // Inline hunk widgets
  // ---------------------------------------------------------------------------

  List<MonacoContentWidget> _buildInlineHunkWidgets({
    required bool originalSide,
    required SemiDiffTheme diffTheme,
  }) {
    if (!widget.renderMarginRevertIcon || widget.modifiedController.readOnly) {
      return const <MonacoContentWidget>[];
    }
    final List<MonacoContentWidget> result = <MonacoContentWidget>[];
    for (int i = 0; i < _changes.length; i++) {
      final DetailedLineRangeMapping change = _changes[i];
      final int line = originalSide
          ? change.original.startLineNumber
          : change.modified.startLineNumber;
      final Document document = originalSide
          ? widget.originalController.model
          : widget.modifiedController.model;
      final int column = document.getLineMaxColumn(line);
      result.add(
        MonacoContentWidget(
          id: 'editable-diff-inline-$i-${originalSide ? 'original' : 'modified'}',
          position: Position(line, column),
          builder: (BuildContext context) => GestureDetector(
            key: ValueKey<String>(
              'editable-diff-inline-${originalSide ? 'original' : 'modified'}-$i',
            ),
            behavior: HitTestBehavior.opaque,
            onTap: () => _applyChangeAt(i, fromOriginal: originalSide),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              color: widget.theme.colors.background.withValues(alpha: 0.9),
              child: Text(
                originalSide ? '→' : '←',
                style: TextStyle(
                  color: originalSide
                      ? diffTheme.removedText.withValues(alpha: 1)
                      : diffTheme.insertedText.withValues(alpha: 1),
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final DetailedLineRangeMapping? currentHunk = _changes.isEmpty
        ? null
        : _changes[_hunkIndex.clamp(0, _changes.length - 1)];
    final List<_EditableUnchangedRegion> regions = _regions();
    final List<FoldingRegion> originalCollapsed = _collapsedRegions(
      regions,
      originalSide: true,
    );
    final List<FoldingRegion> modifiedCollapsed = _collapsedRegions(
      regions,
      originalSide: false,
    );
    // Hunk navigation is the only programmatic reveal target: stepping changes
    // `_hunkIndex`, so both panes scroll to the new hunk's start lines. A
    // breadcrumb click does not set a reveal target (upstream only changes the
    // hidden areas), so it never scrolls either pane.
    final int? originalRevealLine = currentHunk?.original.startLineNumber;
    final int? modifiedRevealLine = currentHunk?.modified.startLineNumber;
    return Focus(
      onKeyEvent: _handleHunkKey,
      child: Column(
        children: <Widget>[
          _buildHunkBar(diffTheme),
          Expanded(
            child: _alignedPreview
                ? SemiDiffEditor(
                    originalText: widget.originalController.value,
                    modifiedText: widget.modifiedController.value,
                    theme: widget.theme,
                    diffTheme: widget.diffTheme,
                    hideUnchangedRegions: _hideUnchangedRegions,
                    contextLineCount: widget.contextLineCount,
                    minimumLineCount: widget.minimumLineCount,
                    revealLineCount: widget.revealLineCount,
                    persistentCollapseControl: widget.persistentCollapseControl,
                    ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
                    maxComputationTimeMs: widget.maxComputationTimeMs,
                    scrollState: _scroll,
                    breadcrumbsSource: widget.breadcrumbsSource,
                    symbolProvider: widget.symbolProvider,
                    symbolService: widget.symbolService,
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: SemiCodeEditor(
                          controller: widget.originalController,
                          handle: _originalHandle,
                          theme: widget.theme,
                          options: widget.options,
                          scrollState: _scroll,
                          viewZoneController: _originalViewZones,
                          extraKeybindings: _diffKeybindings,
                          revealLine: originalRevealLine,
                          decorations: _originalDecorations,
                          collapsedRegions: originalCollapsed,
                          contentWidgets: _buildInlineHunkWidgets(
                            originalSide: true,
                            diffTheme: diffTheme,
                          ),
                        ),
                      ),
                      Container(width: 1, color: diffTheme.border),
                      Expanded(
                        child: SemiCodeEditor(
                          controller: widget.modifiedController,
                          handle: _modifiedHandle,
                          theme: widget.theme,
                          options: widget.options,
                          scrollState: _scroll,
                          viewZoneController: _modifiedViewZones,
                          extraKeybindings: _diffKeybindings,
                          revealLine: modifiedRevealLine,
                          decorations: _modifiedDecorations,
                          collapsedRegions: modifiedCollapsed,
                          contentWidgets: _buildInlineHunkWidgets(
                            originalSide: false,
                            diffTheme: diffTheme,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// One collapsed unchanged run with its current reveal state, in row and model
/// coordinates.
class _EditableUnchangedRegion {
  const _EditableUnchangedRegion({
    required this.run,
    required this.hiddenStartRow,
    required this.hiddenEndRowExclusive,
    required this.originalHiddenRange,
    required this.modifiedHiddenRange,
    required this.revealedTop,
    required this.revealedBottom,
    required this.keyOriginalLine,
    required this.keyModifiedLine,
    this.fullyRevealed = false,
  });

  final DiffUnchangedRun run;

  /// Hidden window before reveal (after the leading-line-1 trim). Both panes
  /// hide the rows `[hiddenStartRow, hiddenEndRowExclusive)` when collapsed.
  final int hiddenStartRow;
  final int hiddenEndRowExclusive;

  /// Ranges currently hidden on each side (trimmed by the reveal state). Both
  /// panes query the modified range against the modified outline, as upstream.
  final LineRange originalHiddenRange;
  final LineRange modifiedHiddenRange;

  final int revealedTop;
  final int revealedBottom;

  /// Persistent "Collapse unchanged lines" control for a fully revealed run
  /// (upstream compact disclosure control). When true both hidden ranges are
  /// empty and anchored at the first previously-hidden line.
  final bool fullyRevealed;

  /// First unchanged line of the whole run (including context) on each side.
  ///
  /// Used as the widget-key component: unlike the fold anchor it does not move
  /// when a top reveal shifts the hidden window, so keys stay stable across
  /// partial reveals and match the old whole-run breadcrumb keys.
  final int keyOriginalLine;
  final int keyModifiedLine;

  int get id => run.id;

  int get baseHiddenCount => hiddenEndRowExclusive - hiddenStartRow;

  /// Upstream labels the band with `getHiddenModifiedRange().length` on both
  /// panes; because the region is shared, the original pane shows the same
  /// count.
  int get remainingHiddenCount => modifiedHiddenRange.length;
}
