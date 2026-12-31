// One side of the side-by-side diff editor, rendered as a **real inner editor**.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0),
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorEditors.ts` and
// `diffEditorWidget.ts`: the diff editor is two inner `CodeEditorWidget`s whose
// views render the **model documents** directly; alignment comes from view zones
// (`components/diffEditorViewZones`), hiding from `setHiddenAreas`
// (`features/hideUnchangedRegionsFeature.ts`) and the collapsed band is a
// `PlaceholderViewZone` overlay.
//
// Migration status: `SemiDiffEditor` uses this pane for the **side-by-side**
// layout and for the revert affordances of the modified pane
// (`features/revertButtonsFeature.ts` glyph-margin arrows /
// `features/gutterFeature.ts` split-gutter toolbar). The **inline** layout
// (`renderSideBySide: false`) is this same modified pane: upstream's inline
// view is the modified editor with deleted-code *view zones*
// (`diffEditorViewZones.ts` + `inlineDiffDeletedCodeMargin.ts`), and the port
// mounts one `ViewZoneSpec` per `DiffEditorProjection.deletedCodeZones`
// (`afterModelLine = change.modified.startLineNumber - 1`,
// `heightInPx = heightInLines * lineHeight`, `showInHiddenAreas: true`,
// `suppressMouseDown: false` → `hitPolicy.nearestLine`). The zone's content renders
// the original model's deleted lines with the `.line-delete` background and the
// `diffDeleteDecoration` char ranges; its margin
// (`.inline-deleted-margin-view-zone`) shows one `−` per line under
// `renderIndicators`. The original strip shows the deleted line numbers.
//
// `inlineDiffDeletedCodeMargin.ts` margin actions are wired: hovering the
// deleted-code margin lane shows the upstream lightbulb
// (`Codicon.lightBulb`, snapped to the hovered rendered line), and tapping it
// opens the same three actions — `Copy deleted line(s)` / `Copy changed
// line(s)` (with the `({0})` single-line variant when the change deleted more
// than one line) and `Revert this change` when the modified editor is writable
// (`InlineDiffDeletedCodeZone.copyDeletedContent` / `copyDeletedLine`, revert
// through the widget's `_revertHunk`). Copies are written through the
// `onCopyText` seam (platform clipboard by default). `copySelection.ts`'s
// DOM-selection handler is wired at the **model** level
// (`InlineDeletedCodeZone.getModelPositionAt`, `columnAtOffset` /
// `copySelectionBetweenZoneLines`) and the pane's zone content listens for the
// Ctrl/Cmd+C `copy` of the browser (see `_DiffDeletedCodeZoneLines`). The
// remaining gap is making that gesture **reachable**: the viewport paints the
// editor rows over the zone slot (`EditorViewport` adds the zone to
// `EditorLinesViewport` before the rows of the same band) and its hit test
// walks the rows top-down, so a pointer over the deleted lines is delivered to
// an `EditorLine` and the zone content never sees `PointerDown`/`copy`. Upstream
// the zone is a `suppressMouseDown: false` DOM node whose text the browser
// paints over the rows, so the mousedown lands in the zone and the mousedown
// path (`_helpPositionJumpOverViewZone`) is unchanged. Closing the gap needs a
// hit-test order (or a stacked paint) for view-zone slots in
// `editor_view/editor_lines_viewport.dart` and `editor_view/editor_viewport.dart`
// — owned by the editor-view merge, not by the diff module.
// `experimental.useTrueInlineView` also stays on the display-document renderer
// (`DiffPane`): upstream injects the deleted text into
// the modified editor's view model (`InjectedText`), which the port's inner
// editor does not support yet. Both layouts share the same `DiffModel` and
// collapse state.
//
// This pane is the port's counterpart of one of those inner editors:
//
//   * the text is the real document (`controller.model`) rendered by
//     `MonacoEditorView` through a `ViewModel` — **no synthetic display rows**,
//     no spacer lines materialised into a document;
//   * alignment spacers are `ViewZoneSpec`s (`kind: diffSpacer`) carrying a
//     `diagonal-fill` placeholder, exactly the upstream `createFakeLinesDiv`;
//   * collapsed unchanged regions are hidden through `ViewModel.setHiddenAreas`
//     (the upstream `setHiddenAreas` projection hook)
//     and their band is a `ViewZoneSpec` (`kind: diffCollapsed`) of 24/40/12 px
//     whose builder renders the shared [DiffCollapsedBandWidget];
//   * decorations (`diffEditorDecorations.ts`) are applied in model coordinates;
//   * the margin (`+` / `−` signs and the changed-line gutter tint) is painted
//     from the same `ViewLayout` the editor uses, so zones/hidden lines move it
//     exactly like the text.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        PointerExitEvent,
        PointerHoverEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        kPrimaryMouseButton;
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        LogicalKeyboardKey,
        SystemMouseCursors;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';

import '../../codicon/codicon.dart';
import '../../controller/monaco_editor_controller.dart';
import '../../editor_view/editor_gutter.dart' show lineNumberLabel;
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart';
import '../../editor_view/layers/background_layer.dart' show EditorLayerColors;
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import '../../editor_view/text_model.dart' show TextModel;
import '../../editor_view/view_layout.dart';
import '../../editor_view/view_model.dart';
import '../../controller/editor_options.dart'
    show LineNumberRenderFn, MonacoLineNumbers, MonacoRenderFinalNewline;
import '../../editor_view/view_zones.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/range.dart';
import '../../textbuffer/selection.dart' show Selection;
import '../lines_diff_computer.dart' show MovedText;
import '../range_mapping.dart' show DetailedLineRangeMapping, RangeMapping;
import 'diff_breadcrumbs.dart';
import 'diff_collapsed_band.dart';
import 'diff_editor_view_zones.dart';
import 'diff_moved_blocks.dart';
import 'diff_revert_feature.dart';
import 'diff_content_size.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';

/// Monaco's default `lineDecorationsWidth`, separate from the digit column.
const double diffSignColumnWidth = 10;

/// Font size of the upstream `.insert-sign` and `.delete-sign` decorations.
const double diffSignFontSize = 11;

/// 1:1: `features/gutterFeature.ts` `const width = 35` — the split gutter that
/// hosts the per-hunk / selection action toolbars.
const double diffGutterMenuWidth = 35;

/// Width the port reserves for the glyph margin column.
///
/// Upstream `components/diffEditorEditors.ts` sets
/// `result.glyphMargin = renderSideBySide`; the glyph margin is one lane per
/// line height and the port renders one lane (`revertButtonsFeature.ts` uses
/// `GlyphMarginLane.Right`, which upstream paints inside the same glyph margin
/// column).
const double diffGlyphMarginWidth = 16;

/// `inlineDiffDeletedCodeMargin.ts`'s context menu, as rendered by the pane:
/// the menu's width, per-action row height and vertical padding.
///
/// Upstream gets these from `IContextMenuService` (`ContextMenuControl`'s
/// default width and `.monaco-menu .action-item`'s 22 px row); the port's
/// in-pane overlay uses the same metrics so the labels read like VS Code's
/// margin menu.
const double _deletedCodeMenuWidth = 220;
const double _deletedCodeActionHeight = 22;
const double _deletedCodeMenuPadding = 4;

/// `inlineDiffDeletedCodeMargin.ts`'s lightbulb glyph column width.
const double _deletedCodeLightbulbWidth = 18;

/// 1:1: the per-hunk toolbar height from `gutterFeature.ts`
/// (`height: '20px', width: '34px'`).
const double diffGutterToolbarHeight = 20;

/// Test-only view of a pane's inline-zone drag selection.
///
/// `DiffEditorPane`'s state class is private, so tests reach the selection
/// through this interface on the state object:
/// `tester.state<DiffEditorPaneStateTestApi>(find.byType(DiffEditorPane))`.
abstract interface class DiffEditorPaneStateTestApi {
  /// The zone selection this pane currently holds, or `null` when no zone holds
  /// a non-collapsed selection.
  DeletedCodeZoneSelection? get zoneSelectionForTest;

  /// The `ViewModel` the pane rendered in its last build.
  ViewModel? get viewModelForTest;

  /// The `ViewZoneController` the pane mounts its projection zones on.
  ViewZoneController? get viewZoneControllerForTest;
}

/// The pane's inline-zone drag selection (`copySelection.ts`'s DOM range over
/// the zone's `domNode`), in the zone's own coordinates.
typedef DeletedCodeZoneSelection = ({
  String zoneId,
  int anchorLine,
  int anchorColumn,
  int extentLine,
  int extentColumn,
});

/// One side-by-side pane backed by an inner editor.
class DiffEditorPane extends StatefulWidget {
  const DiffEditorPane({
    super.key,
    required this.controller,
    required this.document,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    required this.scroll,
    required this.gutterWidth,
    required this.projection,
    required this.isOriginal,
    required this.theme,
    required this.showLineNumbers,
    required this.showIndentGuides,
    required this.showScrollbars,
    this.verticalScrollbarVisibility = ScrollbarVisibility.auto,
    this.horizontalScrollbarVisibility = ScrollbarVisibility.auto,
    this.verticalScrollbarSize = kDefaultVerticalScrollbarSize,
    this.verticalSliderSize,
    this.horizontalScrollbarSize = kDefaultHorizontalScrollbarSize,
    this.horizontalSliderSize,
    this.verticalHasArrows = false,
    this.horizontalHasArrows = false,
    this.arrowSize = 11,
    this.thumbActiveColor,
    this.scrollByPage = false,
    this.handleMouseWheel = true,
    this.alwaysConsumeMouseWheel = true,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.onZoomChange,
    this.revealHorizontalRightPadding = 45,
    this.applyScrollMetrics = true,
    required this.renderIndicators,
    required this.persistentCollapseControl,
    required this.onExpand,
    this.onCollapse,
    this.onRevealAbove,
    this.onRevealBelow,
    this.onRevealByLines,
    this.breadcrumbsSource,
    this.onBreadcrumbTap,
    this.highlighter,
    this.sideLabel,
    this.onPreviewKeyEvent,
    this.glyphMargin = false,
    this.showRevertButtons = false,
    this.showRevertGutterMenu = false,
    this.mappings = const <DetailedLineRangeMapping>[],
    this.onRevertHunk,
    this.onRevertSelection,
    this.onCopyText,
    this.onFocusChanged,
    this.editorFocusNode,
    this.resolveActiveMovedMove,
    this.onToggleCompareMove,
    this.inlineOriginalLineNumbers,
    this.inlineOriginalLineNumbersWidth = 0,
    this.inlineOriginalLineNumbersMode = MonacoLineNumbers.on,
    this.inlineOriginalLineNumberRenderFn,
    this.inlineOriginalCursorLine,
    this.inlineOriginalFinalLineNumber = 1,
    this.inlineOriginalRenderFinalNewline = MonacoRenderFinalNewline.on,
    this.inlineOriginalFinalLineIsEmpty = false,
    this.onContentWidthChanged,
  });

  /// The inner editor's controller — the source of truth for selections, edits
  /// and the document (`controller.model`).
  final MonacoEditorController controller;

  /// The document being rendered: `controller.model` (upstream
  /// `this._editors.modified.getModel()`).
  final Document document;

  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;

  /// Shared scroll state (both panes scroll as one, upstream's synchronized
  /// scrolling).
  final EditorScrollState scroll;

  final double gutterWidth;

  /// Model-space projection: spacer zones, hidden ranges, band zones,
  /// decorations and margin sign lines.
  final DiffEditorProjection projection;

  final bool isOriginal;
  final SemiDiffTheme theme;
  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;

  /// 1:1: `editor.scrollbar.vertical` / `.horizontal` (diff sub-editor
  /// scrollbar visibility).
  final ScrollbarVisibility verticalScrollbarVisibility;
  final ScrollbarVisibility horizontalScrollbarVisibility;

  /// 1:1: `editor.scrollbar.verticalScrollbarSize` (default 14): the
  /// cross-axis thickness of the pane's vertical scrollbar track.
  final double verticalScrollbarSize;

  /// 1:1: `editor.scrollbar.verticalSliderSize`; defaults to
  /// [verticalScrollbarSize] (upstream's validator falls back to the track
  /// size).
  final double? verticalSliderSize;

  /// 1:1: `editor.scrollbar.horizontalScrollbarSize` (default 12).
  final double horizontalScrollbarSize;

  /// 1:1: `editor.scrollbar.horizontalSliderSize`; defaults to
  /// [horizontalScrollbarSize].
  final double? horizontalSliderSize;

  /// 1:1: `editor.scrollbar.verticalHasArrows` / `horizontalHasArrows`.
  final bool verticalHasArrows;
  final bool horizontalHasArrows;

  /// 1:1: `editor.scrollbar.arrowSize` (default 11).
  final double arrowSize;

  /// Colour of a dragged (upstream `.slider.active`) thumb; `null` uses the
  /// palette's `scrollbarSlider.activeBackground`, then the hover colour.
  ///
  /// Not an editor option: `SemiDiffEditor` passes the modified editor's
  /// `.modified-in-monaco-diff-editor .slider.active` override
  /// (`diffEditor/style.css:321-323`) here.
  final Color? thumbActiveColor;

  /// 1:1: `editor.scrollbar.scrollByPage`.
  final bool scrollByPage;

  /// 1:1: `editor.scrollbar.handleMouseWheel` (default `true`): a wheel over
  /// the pane scrolls it.
  final bool handleMouseWheel;

  /// 1:1: `editor.scrollbar.alwaysConsumeMouseWheel` (default `true`). When
  /// false, a wheel that does not change the scroll offset is not consumed and
  /// an enclosing scrollable can take it.
  final bool alwaysConsumeMouseWheel;

  /// 1:1: `editor.mouseWheelScrollSensitivity` (default `1`).
  final double mouseWheelScrollSensitivity;

  /// 1:1: `editor.fastScrollSensitivity` (default `5`), the multiplier used
  /// while Alt is held.
  final double fastScrollSensitivity;

  /// 1:1: `editor.scrollPredominantAxis` (default `true`).
  final bool scrollPredominantAxis;

  /// The `editor.mouseWheelZoom` step callback of this pane's inner editor
  /// (`null` = option off, the upstream default `false` at
  /// `editorOptions.ts:6614-6615`).
  ///
  /// 1:1: `mouseHandler.ts:149-188` — the view-node zoom listener gated at
  /// `:152` on `EditorOption.mouseWheelZoom`. `SemiDiffEditor` owns the zoom
  /// level and hands the *same* callback to both panes, because upstream's
  /// zoom target is the global `EditorZoom` (`mouseHandler.ts:161-163,182`)
  /// that every inner editor follows (`editorConfiguration.ts:94`).
  final ValueChanged<double>? onZoomChange;

  /// 1:1: modified inner editor `revealHorizontalRightPadding`: the diff editor
  /// gives its modified / unified pane `15 + ENTIRE_DIFF_OVERVIEW_WIDTH(30)
  /// = 45` (`diffEditorEditors.ts:174` `_adjustOptionsForRightHandSide`:
  /// `result.revealHorizontalRightPadding = EditorOptions.revealHorizontalRightPadding.defaultValue
  /// + OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH`); the original pane
  /// keeps the editor option. Defaults to 45 here so a directly constructed
  /// pane matches the modified side.
  final int revealHorizontalRightPadding;

  /// Whether this pane writes its content/viewport dimensions into the shared
  /// [scroll] state. The side-by-side layout turns this off for the original
  /// pane so the modified pane owns the shared extents (see
  /// `MonacoEditorView.applyScrollMetrics`).
  final bool applyScrollMetrics;

  /// Called with the pane's measured `ICodeEditor.getContentWidth()` after
  /// its inner `MonacoEditorView` reports a new row width.
  ///
  /// `SemiDiffEditor` sums the original and modified values with the overview
  /// ruler width (`diffEditorEditors.ts:129`).
  final ValueChanged<double>? onContentWidthChanged;

  /// `diffEditor.renderIndicators`: paint the `+` / `−` margin signs.
  final bool renderIndicators;
  final bool persistentCollapseControl;

  final void Function(int expandId) onExpand;
  final void Function(int expandId)? onCollapse;
  final void Function(DiffCollapsedBand band)? onRevealAbove;
  final void Function(DiffCollapsedBand band)? onRevealBelow;
  final void Function(
    int expandId, {
    required bool above,
    required int deltaLines,
  })?
  onRevealByLines;
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;
  final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
  onBreadcrumbTap;
  final SyntaxHighlighter? highlighter;

  /// `original` / `modified`; keep only for widget keys.
  final String? sideLabel;

  /// Diff-editor key bindings that must win over the inner editor's keymap.
  ///
  /// Upstream binds F7 / Shift+F7 / Alt+F5 in the *diff editor's* context scope,
  /// so the inner editors never consume them. The port's `MonacoEditorView`
  /// dispatches through the standalone editor keymap first (where F7 belongs to
  /// `editor.action.wordHighlight.next`), so the diff widget hands its handler
  /// to the view as `onPreviewKeyEvent`, which runs before that dispatch.
  final KeyEventResult Function(KeyEvent event)? onPreviewKeyEvent;

  /// Whether the pane reserves the glyph margin column.
  ///
  /// 1:1: `components/diffEditorEditors.ts` `_adjustOptionsForLeftHandSide`
  /// (`result.glyphMargin = this._options.renderSideBySide.get()`): the
  /// glyph-margin lane only exists in the side-by-side layout.
  final bool glyphMargin;

  /// `diffEditorOptions.ts` `shouldRenderOldRevertArrows`
  /// (`renderMarginRevertIcon && renderSideBySide && !readOnly &&
  /// !renderGutterMenu`): one revert arrow per hunk in the modified pane's
  /// glyph margin (`features/revertButtonsFeature.ts`).
  final bool showRevertButtons;

  /// `diffEditor.renderGutterMenu` (`features/gutterFeature.ts`): the 35 px
  /// split gutter with a `Revert` toolbar per hunk / selection.
  final bool showRevertGutterMenu;

  /// The diff mappings (`DiffState.mappings`), in modified coordinates.
  ///
  /// Only the modified pane receives them; the original pane keeps the empty
  /// list.
  final List<DetailedLineRangeMapping> mappings;

  /// Inline layout's original line-number strip: modified line → original line
  /// (`null` for inserted rows). `null` hides the strip (not the inline layout,
  /// or `inlineViewHideOriginalLineNumbers`).
  final Map<int, int?>? inlineOriginalLineNumbers;
  final double inlineOriginalLineNumbersWidth;

  /// `editor.lineNumbers` of the original inner editor.
  final MonacoLineNumbers inlineOriginalLineNumbersMode;

  /// `lineNumbers.renderFn` of the original inner editor (Custom mode).
  final LineNumberRenderFn? inlineOriginalLineNumberRenderFn;

  final int? inlineOriginalCursorLine;
  final int inlineOriginalFinalLineNumber;

  /// `editor.renderFinalNewline` of the original inner editor.
  final MonacoRenderFinalNewline inlineOriginalRenderFinalNewline;

  /// Whether the original model's final line is empty
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool inlineOriginalFinalLineIsEmpty;

  /// `RevertButton` hunk click → `DiffEditorWidget.revert(lineRangeMapping)`.
  final void Function(DetailedLineRangeMapping mapping)? onRevertHunk;

  /// Selection `RevertButton` click →
  /// `DiffEditorWidget.revertRangeMappings(rangeMappings)`.
  final void Function(List<RangeMapping> rangeMappings)? onRevertSelection;

  /// `inlineDiffDeletedCodeMargin.ts`'s `_clipboardService.writeText` seam for
  /// the deleted-code margin's copy actions
  /// (`diff.clipboard.copyDeletedContent` / `copyDeletedLineContent`).
  ///
  /// When `null` the pane writes to the platform clipboard itself
  /// (`Clipboard.setData`); hosts and tests inject this callback to observe the
  /// copied text (the port has no `IClipboardService` on the widget).
  final void Function(String text)? onCopyText;

  /// Whether the pane (including the inner editor) currently has focus.
  ///
  /// `revertFocusedRangeMappings()` requires
  /// `modifiedEditor.hasTextFocus()`; the diff widget forwards the modified
  /// pane's state so its `diffEditor.revert` command handler can apply it.
  final void Function(bool hasFocus)? onFocusChanged;

  /// Focus node of the inner editor itself (`MonacoEditorView(_focus)`), i.e.
  /// the port's equivalent of `ICodeEditor.focus()` on upstream's inner
  /// `CodeEditorWidget`.
  ///
  /// The diff widget passes its own nodes so it can move focus like upstream's
  /// `AccessibleDiffViewerModelFromEditors` (`originalReveal` /
  /// `modifiedReveal` / `modifiedFocus` in
  /// `components/accessibleDiffViewer.ts:704-732`).
  /// `null` keeps the view's internally owned node.
  final FocusNode? editorFocusNode;

  /// Resolves the move the cursor currently sits in
  /// (`DiffEditorViewModel.activeMovedText` via `setActiveMovedTextFromCursor`).
  ///
  /// 1:1: `diffEditorDecorations.ts` adds the `currentMove` class to the block
  /// decoration of `m === activeMovedText`, which `style.css` paints with
  /// `diffEditor.moveActive.border` instead of `diffEditor.move.border`.
  ///
  /// A resolver rather than a value: upstream's `activeMovedText` is an
  /// observable that changes on every cursor move, while the pane's own
  /// `onCaretMoved` only rebuilds *this* widget — a value captured at the
  /// parent's build would stay stale until the parent rebuilt for another
  /// reason.
  final MovedText? Function()? resolveActiveMovedMove;

  /// The `Compare` action of a moved block's `MovedBlockOverlayWidget`
  /// (`movedBlocksLinesFeature.ts:365-375`):
  ///
  /// ```ts
  /// () => {
  ///   this._editor.focus();
  ///   this._diffModel.movedTextToCompare.set(
  ///     this._diffModel.movedTextToCompare.get() === _move ? undefined : this._move,
  ///     undefined,
  ///   );
  /// }
  /// ```
  ///
  /// The pane only reports the click; the diff widget owns the
  /// `movedTextToCompare` state (`DiffEditorViewModel.movedTextToCompare`).
  ///
  /// `null` disables the action (used by tests / hosts that do not want it); the
  /// widget always provides it, and it is additionally gated on `showMoves` by
  /// the projection (no moved-block zone → no action).
  final void Function(MovedText move)? onToggleCompareMove;

  @override
  State<DiffEditorPane> createState() => _DiffEditorPaneState();
}

/// The `ViewModel` currently attached to each controller by a pane.
///
/// A layout flip (side-by-side <-> inline) builds the new pane before the old
/// pane's state is disposed; without this guard the outgoing pane would detach
/// the incoming pane's view model from the shared controller.
final Expando<ViewModel> _paneAttachedViewModels = Expando<ViewModel>(
  'diffEditorPaneViewModel',
);

class _DiffEditorPaneState extends State<DiffEditorPane>
    implements DiffEditorPaneStateTestApi {
  late ViewModel _viewModel;
  MonacoEditorController? _attachedController;
  final ViewZoneController _zoneController = ViewZoneController();

  /// The pane's own focus node (`canRequestFocus: false`, so it is only ever
  /// focused through a descendant): `hasPrimaryFocus` is then the port's
  /// equivalent of "the inner editor has DOM focus", which decides whether a
  /// selection is the active (`editor.selectionBackground`) or the inactive
  /// (`editor.inactiveSelectionBackground`) one.
  final FocusNode _paneFocusNode = FocusNode(
    debugLabel: 'DiffEditorPane',
    canRequestFocus: false,
  );

  /// The one `mouseWheelZoom` gesture accumulator of this pane.
  ///
  /// Upstream keeps the gesture locals in one closure per inner editor's
  /// `MouseHandler` (`mouseHandler.ts:140-147`), and the pane's line-number
  /// gutter, glyph margin, bands and scrollbars all sit under that inner
  /// editor's `viewDomNode` (`view.ts:187-194`) — in the port they are
  /// siblings of the inner `MonacoEditorView`, so they share this instance
  /// with it (the same [DiffEditorPane.onZoomChange] reaches both).
  final EditorWheelZoomGesture _zoomWheelGesture = EditorWheelZoomGesture();

  /// The last pointer signal the revert gutter's own listener handled.
  ///
  /// Hit-test dispatch runs deepest-first, so for a wheel that lands on the
  /// strip this is the very signal [_handlePointerSignal] is about to see;
  /// [_sameSignal] then suppresses the pane's zoom claim for it.
  PointerSignalEvent? _revertGutterSignal;

  /// A drag selection inside one inline deleted-code zone
  /// (`copySelection.ts`'s `domNode` selection, in the zone's own coordinates).
  String? _zoneSelectionId;
  int _zoneSelectionAnchorLine = 0;
  int _zoneSelectionAnchorColumn = 1;
  int _zoneSelectionExtentLine = 0;
  int _zoneSelectionExtentColumn = 1;

  /// The zone-local selection of [zone], or `null` when this zone holds none
  /// (`domRange.collapsed`).
  ({
    int startLineIndex,
    int startColumn,
    int endLineIndex,
    int endColumn,
  })?
  _zoneSelectionFor(DiffDeletedCodeZone zone) {
    if (_zoneSelectionId != zone.zoneId) return null;
    if (_zoneSelectionAnchorLine == _zoneSelectionExtentLine &&
        _zoneSelectionAnchorColumn == _zoneSelectionExtentColumn) {
      return null;
    }
    return (
      startLineIndex: _zoneSelectionAnchorLine,
      startColumn: _zoneSelectionAnchorColumn,
      endLineIndex: _zoneSelectionExtentLine,
      endColumn: _zoneSelectionExtentColumn,
    );
  }

  /// The inline deleted-code zone selection this pane currently holds, or
  /// `null` when no zone holds a non-collapsed selection.
  @override
  ViewModel? get viewModelForTest => _viewModel;

  @override
  ViewZoneController? get viewZoneControllerForTest => _zoneController;

  @override
  DeletedCodeZoneSelection? get zoneSelectionForTest => _zoneSelectionId == null
      ? null
      : (
          zoneId: _zoneSelectionId!,
          anchorLine: _zoneSelectionAnchorLine,
          anchorColumn: _zoneSelectionAnchorColumn,
          extentLine: _zoneSelectionExtentLine,
          extentColumn: _zoneSelectionExtentColumn,
        );

  /// `addDisposableListener(domNode, 'copy')` of `copySelection.ts`: remap the
  /// zone selection to original-model positions and copy that range.
  void _copyZoneSelection(DiffDeletedCodeZone zone) {
    final ({
      int startLineIndex,
      int startColumn,
      int endLineIndex,
      int endColumn,
    })?
    selection = _zoneSelectionFor(zone);
    // `if (!domRange || domRange.collapsed) return;` — a collapsed selection
    // copies nothing.
    if (selection == null) return;
    _writeClipboard(
      zone.zone.copySelectionBetweenZoneLines(
        startLineIndex: selection.startLineIndex,
        startColumn: selection.startColumn,
        endLineIndex: selection.endLineIndex,
        endColumn: selection.endColumn,
      ),
    );
  }

  /// The pane's stand-in for the browser's `copy` event reaching the zone node.
  ///
  /// Upstream the deleted-code zone is selectable read-only DOM text
  /// (`line-delete-selectable`) and `copySelection.ts` subscribes to `copy` on
  /// the node itself; the browser dispatches that event to the *document*, not
  /// only to whatever element has focus, so a drag selection inside the zone
  /// copies without the zone holding keyboard focus. The port's zone content is
  /// a widget subtree that never takes focus (the inner editor keeps it, like
  /// upstream), so the pane handles the same keystroke at its own focus node.
  /// It claims the key only while a zone actually holds a non-collapsed
  /// selection, leaving every other Ctrl/Cmd+C to the editor's own copy action.
  ///
  /// Every other key is ignored here on purpose: upstream the zone is a
  /// **read-only DOM node** (`line-delete-selectable`, no `contenteditable`, no
  /// keyboard listener of its own — `copySelection.ts` only subscribes to
  /// `copy`), so `keydown` bubbles to the editor's DOM node and
  /// `EditorHandler._onKeyDown` runs it against the *editor*: Delete/Backspace
  /// delete at the model cursor, undo/redo go to the model's undo stack. The
  /// zone's DOM selection is untouched by those keybindings (none of them
  /// mutates the selection). The port's `Focus` therefore must not swallow any
  /// of them — returning `ignored` hands the key to the inner editor's own
  /// shortcuts below, which is the same routing. The zone selection is *not*
  /// cleared either: the drag's DOM selection survives a keypress upstream too.
  KeyEventResult _handleZoneCopyKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.keyC) {
      return KeyEventResult.ignored;
    }
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    // `CtrlCmd+C`: Control on Windows/Linux, Command on macOS.
    final bool primaryIsHeld =
        keyboard.isMetaPressed ||
        (!_isApplePlatform && keyboard.isControlPressed);
    if (!primaryIsHeld) return KeyEventResult.ignored;
    final String? zoneId = _zoneSelectionId;
    if (zoneId == null) return KeyEventResult.ignored;
    for (final DiffDeletedCodeZone zone in widget.projection.deletedCodeZones) {
      if (zone.zoneId != zoneId) continue;
      if (_zoneSelectionFor(zone) == null) return KeyEventResult.ignored;
      _copyZoneSelection(zone);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether `CtrlCmd+C` means Command here (macOS) or Control.
  ///
  /// Matches the editor's own `CtrlCmd` handling: the primary modifier is the
  /// platform's command key.
  bool get _isApplePlatform =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  /// Whether the inner editor holds the primary focus — the port's equivalent of
  /// the DOM editor having focus, which decides whether a selection is painted
  /// with `editor.selectionBackground` or
  /// `editor.inactiveSelectionBackground`.
  bool get _zoneHasEditorFocus => _paneFocusNode.hasPrimaryFocus;

  String get _side =>
      widget.sideLabel ?? (widget.isOriginal ? 'original' : 'modified');

  // --- Diff pane scrollbar reveal (`ScrollableElement` /
  // `ScrollbarVisibilityController`, upstream default `auto`).

  bool _scrollbarPointerInside = false;
  bool _scrollbarDragging = false;
  bool _scrollbarsRevealed = false;
  Timer? _scrollbarHideTimer;

  /// Offset changes + dimension changes of the shared scroll state: the
  /// scrollbar layer needs both (the modified pane owns the extents).
  late Listenable _scrollbarLayerListenable;

  void _revealScrollbarsOnScroll() {
    if (mounted) _revealScrollbars();
  }

  void _revealScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (!_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = true);
    } else {
      _scrollbarsRevealed = true;
    }
    _scheduleScrollbarHide();
  }

  void _scheduleScrollbarHide() {
    if (_scrollbarPointerInside || _scrollbarDragging) return;
    _scrollbarHideTimer?.cancel();
    _scrollbarHideTimer = Timer(
      const Duration(milliseconds: 500),
      _hideScrollbars,
    );
  }

  void _hideScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (_scrollbarPointerInside || _scrollbarDragging) return;
    if (_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = false);
    }
  }

  void _onScrollbarInteractionChanged(bool dragging) {
    _scrollbarDragging = dragging;
    if (dragging) {
      _revealScrollbars();
    } else {
      _hideScrollbars();
    }
  }

  void _onScrollbarAreaEnter() {
    if (_scrollbarPointerInside) return;
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  /// 1:1: DOM `mouseover` fires on every pointer move over the pane (and
  /// bubbles up from child elements), not only when the pointer first enters
  /// the region. Re-reveal on any movement so an auto-hidden scrollbar comes
  /// back as soon as the pointer moves over the pane again.
  void _onScrollbarAreaHover() {
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  void _onScrollbarAreaLeave() {
    if (!_scrollbarPointerInside) return;
    _scrollbarPointerInside = false;
    _hideScrollbars();
  }

  bool _scrollbarShouldBeVisible(ScrollbarVisibility visibility) {
    switch (visibility) {
      case ScrollbarVisibility.hidden:
        return false;
      case ScrollbarVisibility.visible:
        return true;
      case ScrollbarVisibility.auto:
        return _scrollbarsRevealed;
    }
  }

  @override
  void initState() {
    super.initState();
    _viewModel = ViewModel(TextModel.wrap(widget.document));
    _attachViewModel();
    _applyProjection();
    widget.scroll.addListener(_revealScrollbarsOnScroll);
    _scrollbarLayerListenable = Listenable.merge(<Listenable>[
      widget.scroll,
      widget.scroll.dimensionsListenable,
    ]);
  }

  void _attachViewModel() {
    widget.controller.attachViewModel(_viewModel);
    _paneAttachedViewModels[widget.controller] = _viewModel;
    _attachedController = widget.controller;
  }

  @override
  void didUpdateWidget(DiffEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scroll, widget.scroll)) {
      oldWidget.scroll.removeListener(_revealScrollbarsOnScroll);
      widget.scroll.addListener(_revealScrollbarsOnScroll);
      _scrollbarLayerListenable = Listenable.merge(<Listenable>[
        widget.scroll,
        widget.scroll.dimensionsListenable,
      ]);
    }
    if (!identical(oldWidget.document, widget.document)) {
      final MonacoEditorController? attached = _attachedController;
      if (attached != null &&
          identical(_paneAttachedViewModels[attached], _viewModel)) {
        attached.attachViewModel(null);
      }
      _attachedController = null;
      _viewModel.dispose();
      _viewModel = ViewModel(TextModel.wrap(widget.document));
      _attachViewModel();
      _applyProjection();
      return;
    }
    if (!identical(oldWidget.projection, widget.projection)) {
      _applyProjection();
    }
  }

  @override
  void dispose() {
    // Only detach the view model this pane attached (see
    // [_paneAttachedViewModels]).
    final MonacoEditorController? attached = _attachedController;
    if (attached != null &&
        identical(_paneAttachedViewModels[attached], _viewModel)) {
      attached.attachViewModel(null);
    }
    _attachedController = null;
    widget.scroll.removeListener(_revealScrollbarsOnScroll);
    _scrollbarHideTimer?.cancel();
    _zoneController.dispose();
    _viewModel.dispose();
    _paneFocusNode.dispose();
    super.dispose();
  }

  /// Publishes the projection to the inner editor: hidden areas
  /// (`setHiddenAreas`), alignment zones and band zones.
  /// `editor.lineNumbers` inherited from the inner editor's options
  /// (`diffEditorEditors.ts` does not override it on the sub-editors).
  MonacoLineNumbers get _lineNumbersMode => widget.controller.options.lineNumbers;

  /// `lineNumbers.renderFn` of the inner editor (Custom mode).
  LineNumberRenderFn? get _lineNumberRenderFn =>
      widget.controller.options.lineNumbersRenderFn;

  /// `editor.renderFinalNewline` of the inner editor
  /// (`editorOptions.ts:6750-6754`), inherited by the diff sub-editor.
  MonacoRenderFinalNewline get _renderFinalNewline =>
      widget.controller.options.renderFinalNewline;

  /// Whether the inner editor's final model line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`): the
  /// document ends with a newline, so `renderFinalNewline`'s `off`/`dimmed`
  /// applies to the final line.
  bool get _finalLineIsEmpty {
    final Document document = widget.document;
    final int lineCount = document.getLineCount();
    return lineCount >= 1 && document.getLineLength(lineCount) == 0;
  }

  /// `LineNumbersOverlay._lastCursorModelPosition`: the inner editor's primary
  /// cursor line in model coordinates (relative mode measures from it; interval
  /// mode always shows it).
  int? get _cursorModelLine =>
      widget.controller.primarySelection.getPosition().lineNumber;

  void _applyProjection() {
    final DiffEditorProjection projection = widget.projection;
    // `hideUnchangedRegionsFeature.ts`:
    // `modified.setHiddenAreas(regions.map(r => r.getHiddenModifiedRange()))`.
    // 1:1: `ViewModel.setHiddenAreas` hides the whole range (the first line
    // included), unlike a fold which keeps its head row.
    _viewModel.setHiddenAreas(
      <({int startLineNumber, int endLineNumberExclusive})>[
        for (final LineRange range in projection.hiddenRanges)
          (
            startLineNumber: range.startLineNumber,
            endLineNumberExclusive: range.endLineNumberExclusive,
          ),
      ],
    );
    _zoneController.setZones(<ViewZoneSpec>[
      for (final DiffSpacerZone spacer in projection.spacers)
        ViewZoneSpec(
          id: 'spacer-${spacer.changeIndex}',
          afterModelLine: spacer.afterModelLine,
          heightInPx: spacer.heightPx,
          showInHiddenAreas: true,
          hitPolicy: ViewZoneHitPolicy.capture,
          kind: ViewZoneKind.diffSpacer,
          builder: (BuildContext context) => _DiffSpacerPlaceholder(
            key: ValueKey<String>('diff-spacer-$_side-${spacer.changeIndex}'),
            color: widget.theme.diagonalFill,
          ),
        ),
      // `diffEditorViewZones.ts:145-164`: while a moved block is compared
      // (`movedTextToCompare`), the pane whose compared segment starts higher in
      // the document gets one `afterLineNumber: 0` zone of `deltaOrigToMod` px
      // (`_originalTopPadding` / `_modifiedTopPadding`), which pushes its content
      // down until both compared segments start at the same offset.
      //
      // 1:1: upstream pushes `{ afterLineNumber: 0, domNode:
      // document.createElement('div'), heightInPx: padding,
      // showInHiddenAreas: true, suppressMouseDown: true }` — a *bare* div
      // (no `diagonal-fill` class, unlike the alignment spacers above) and only
      // when the padding is positive.
      if (projection.topPadding > 0)
        ViewZoneSpec(
          id: 'compare-top-padding',
          afterModelLine: 0,
          heightInPx: projection.topPadding,
          showInHiddenAreas: true,
          // `suppressMouseDown: true`.
          hitPolicy: ViewZoneHitPolicy.capture,
          kind: ViewZoneKind.custom,
          // The bare div: the zone reserves the padding, nothing paints in it.
          builder: (BuildContext context) => const SizedBox.shrink(),
        ),
      // The band reserves its placeholder space through the zone; the widget
      // itself is drawn as a pane overlay above the editor (see [_buildBands]):
      // the port's `EditorViewport` does not forward pointer events into zone
      // content, so taps/cursor would never reach a zone-hosted band. Upstream
      // hosts the overlay's DOM node inside the `IViewZone`; the resulting
      // geometry is identical (same rect, same 24/40/12 px height).
      for (final DiffBandZone zone in projection.bands)
        ViewZoneSpec(
          id: 'band-${zone.band.expandId}',
          afterModelLine: zone.afterModelLine,
          heightInPx: zone.heightPx,
          showInHiddenAreas: true,
          hitPolicy: ViewZoneHitPolicy.nearestLine,
          kind: ViewZoneKind.diffCollapsed,
        ),
      // `movedBlocksLinesFeature.ts`: one 18 px `PlaceholderViewZone` per side
      // right before the moved range, hosting a `MovedBlockOverlayWidget` whose
      // caption is `movedBlockText` (`Code moved to/from line a-b`, with
      // `with changes` when the move also changed lines).
      //
      // The zone reserves the 18 px and its builder renders the caption; unlike
      // the collapsed band it needs no pointer input, so the caption lives in the
      // zone instead of a pane overlay. The `Compare` action upstream pushes into
      // the same action bar *does* need pointer input, so it is rendered as a pane
      // overlay above the zone (see [_buildMovedBlockCompareActions]).
      for (final DiffMovedBlockZone zone in projection.movedBlockZones)
        ViewZoneSpec(
          id: zone.zoneId,
          afterModelLine: zone.afterModelLine,
          heightInPx: zone.heightPx,
          // 1:1: `PlaceholderViewZone` sets `showInHiddenAreas = true`.
          showInHiddenAreas: true,
          // Upstream does not set `suppressMouseDown` for this zone; a click in
          // the caption band behaves like a click on the nearest line.
          hitPolicy: ViewZoneHitPolicy.nearestLine,
          kind: ViewZoneKind.custom,
          builder: (BuildContext context) => _DiffMovedBlockCaption(
            key: ValueKey<String>('diff-moved-block-caption-${zone.zoneId}'),
            text: zone.text,
            textStyle: widget.textStyle,
            foreground: widget.colors.foreground,
            verticalScrollbarWidth: widget.verticalScrollbarSize,
            // The `Compare` action sits to the right of the caption in the same
            // action bar upstream, so the caption has to stop before it.
            trailingWidth: widget.onToggleCompareMove == null
                ? 0
                : _movedBlockCompareActionWidth(widget.textStyle),
          ),
        ),
      // `diffEditorViewZones.ts`'s `!renderSideBySide` branch: the deleted lines
      // of a change are one view zone on the **modified** editor, anchored
      // before the change's modified lines. The content is the original model's
      // deleted lines (`renderLines`), the margin
      // (`.inline-deleted-margin-view-zone`) is painted by the pane overlay
      // below (see [_buildDeletedCodeZoneMargins]).
      for (final DiffDeletedCodeZone zone in projection.deletedCodeZones)
        ViewZoneSpec(
          id: zone.zoneId,
          // 1:1: `afterLineNumber: a.modifiedRange.startLineNumber - 1`.
          afterModelLine: zone.afterModelLine,
          // 1:1: `heightInPx: result.heightInLines * modLineHeight`.
          heightInPx: zone.heightPx,
          // 1:1: the upstream zone spec sets `showInHiddenAreas: true` — a zone
          // anchored inside a collapsed unchanged region shows at the fold head.
          showInHiddenAreas: true,
          // 1:1: upstream pushes this zone with `suppressMouseDown: false`, so
          // the editor's mouse handler still sees the click and
          // `_helpPositionJumpOverViewZone` (`mouseHandler.ts`) jumps the caret
          // to the position before/after the zone — the port's `nearestLine`
          // policy (`capture` mirrors `suppressMouseDown: true`).
          hitPolicy: ViewZoneHitPolicy.nearestLine,
          kind: ViewZoneKind.custom,
          builder: (BuildContext context) => _DiffDeletedCodeZoneLines(
            key: ValueKey<String>('diff-deleted-code-content-${zone.zoneId}'),
            zone: zone,
            textStyle: widget.textStyle,
            theme: widget.theme,
            // `::selection` takes `editor.selectionBackground` while the
            // editor holds focus and `editor.inactiveSelectionBackground`
            // otherwise; the pane knows whether the inner editor is focused.
            selectionColor: _zoneHasEditorFocus
                ? widget.theme.selection
                : widget.theme.inactiveSelection,
            // `diffEditorViewZones.ts` pushes the zone with
            // `suppressMouseDown: false`; `copySelection.ts` then listens for
            // `copy` on the zone's `domNode`, where the browser created a DOM
            // selection from the drag over the `line-delete-selectable` lines.
            // The port's zone content is a widget, so the drag and the copy key
            // are wired here: a press + drag selects text inside the zone, a
            // plain click stays the editor's caret jump (the zone's
            // `nearestLine` hit policy) and therefore leaves the lightbulb path
            // alone.
            selection: _zoneSelectionFor(zone),
            onSelectionStart: (int lineIndex, int column) => setState(() {
              _zoneSelectionId = zone.zoneId;
              _zoneSelectionAnchorLine = lineIndex;
              _zoneSelectionAnchorColumn = column;
              _zoneSelectionExtentLine = lineIndex;
              _zoneSelectionExtentColumn = column;
            }),
            onSelectionExtend: (int lineIndex, int column) => setState(() {
              _zoneSelectionId = zone.zoneId;
              _zoneSelectionExtentLine = lineIndex;
              _zoneSelectionExtentColumn = column;
            }),
            onCopy: () => _copyZoneSelection(zone),
          ),
        ),
    ]);
  }

  /// The `marginDomNode` of every inline deleted-code view zone
  /// (`.inline-deleted-margin-view-zone`).
  ///
  /// 1:1: `diffEditorViewZones.ts` attaches the margin to the zone's
  /// `marginDomNode` and fills it from `renderIndicators` with one
  /// `delete-sign diffRemoveIcon` per rendered line:
  ///
  /// ```ts
  /// for (let i = 0; i < result.heightInLines; i++) {
  ///   const marginElement = document.createElement('div');
  ///   marginElement.className = `delete-sign ${ThemeIcon.asClassName(diffRemoveIcon)}`;
  ///   marginElement.setAttribute('style', `position:absolute;top:${i * modLineHeight}px;...right:0;`);
  ///   marginDomNode.appendChild(marginElement);
  /// }
  /// ```
  ///
  /// The original strip renders deleted line numbers alongside this margin.
  /// Both follow the pane's view-zone layout so they stay aligned with the text.
  Widget _buildDeletedCodeZoneMargins() {
    final List<DiffDeletedCodeZone> zones = widget.projection.deletedCodeZones;
    final double originalWidth = _inlineOriginalStripWidth;
    if (zones.isEmpty || (originalWidth == 0 && !widget.showLineNumbers)) {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            _zoneController,
            widget.scroll,
          ]),
          builder: (BuildContext context, Widget? child) {
            return LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final ViewLayout layout = ViewLayout.compute(
                  metrics: widget.metrics,
                  viewModel: _viewModel,
                  scrollTop: widget.scroll.scrollTop,
                  viewportHeight: constraints.maxHeight,
                  viewZoneController: _zoneController,
                );
                final double scrollTop = widget.scroll.scrollTop;
                return Stack(
                  children: <Widget>[
                    for (final ({
                          DiffDeletedCodeZone zone,
                          double top,
                          double height,
                        })
                        visible
                        in _visibleDeletedCodeZones(
                          layout,
                          scrollTop,
                          constraints.maxHeight,
                        ))
                      Positioned(
                        left: _deletedCodeMarginLeft - originalWidth,
                        top: visible.top,
                        width: originalWidth + widget.gutterWidth,
                        height: visible.height,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (originalWidth > 0)
                              SizedBox(
                                width: originalWidth,
                                child: _buildDeletedCodeOriginalNumbers(
                                  visible.zone,
                                ),
                              ),
                            if (widget.showLineNumbers)
                              Expanded(
                                child: _DiffDeletedCodeZoneMargin(
                                  key: ValueKey<String>(
                                    'diff-deleted-code-margin-'
                                    '${visible.zone.zoneId}',
                                  ),
                                  zone: visible.zone,
                                  textStyle: widget.textStyle,
                                  theme: widget.theme,
                                  renderIndicators: widget.renderIndicators,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildDeletedCodeOriginalNumbers(DiffDeletedCodeZone zone) {
    final MonacoLineNumbers mode = widget.inlineOriginalLineNumbersMode;
    final LineNumberRenderFn? renderFn =
        widget.inlineOriginalLineNumberRenderFn;
    final int cursor = widget.inlineOriginalCursorLine ?? 1;
    final MonacoRenderFinalNewline renderFinalNewline =
        widget.inlineOriginalRenderFinalNewline;
    final bool finalLineIsEmpty = widget.inlineOriginalFinalLineIsEmpty;
    final int finalLine = widget.inlineOriginalFinalLineNumber;
    return ColoredBox(
      color: widget.theme.gutterRemoved,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < zone.zone.originalLineNumbers.length; i++)
            SizedBox(
              height: zone.lineHeight,
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  lineNumberLabel(
                    mode: mode,
                    modelLineNumber: zone.zone.originalLineNumbers[i],
                    cursorModelLineNumber: cursor,
                    finalModelLineNumber: finalLine,
                    renderFinalNewline: renderFinalNewline,
                    finalLineIsEmpty: finalLineIsEmpty,
                    renderFn: renderFn,
                  ),
                  key: ValueKey<String>(
                    'diff-deleted-code-number-${zone.zoneId}-$i',
                  ),
                  style: widget.textStyle.copyWith(
                    color: _deletedCodeNumberColor(
                      mode: mode,
                      lineNumber: zone.zone.originalLineNumbers[i],
                      cursor: cursor,
                      finalLine: finalLine,
                      renderFinalNewline: renderFinalNewline,
                      finalLineIsEmpty: finalLineIsEmpty,
                    ),
                    fontSize: widget.metrics.fontSize,
                  ),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The colour of a deleted-code original line number: the active colour on
  /// the cursor line (`lineNumbers.ts:195-197`, `lineNumbers.css:30-33`), and
  /// `.dimmed-line-number` on the empty final line when `renderFinalNewline`
  /// is `dimmed` (`lineNumbers.ts:191-193,224-226`); the dimmed rule is
  /// emitted last with equal specificity, so it wins on the active line too.
  Color _deletedCodeNumberColor({
    required MonacoLineNumbers mode,
    required int lineNumber,
    required int cursor,
    required int finalLine,
    required MonacoRenderFinalNewline renderFinalNewline,
    required bool finalLineIsEmpty,
  }) {
    final Color base =
        mode != MonacoLineNumbers.off && lineNumber == cursor
        ? widget.theme.lineNumberActiveForeground
        : widget.theme.lineNumberForeground;
    if (renderFinalNewline == MonacoRenderFinalNewline.dimmed &&
        lineNumber == finalLine &&
        finalLineIsEmpty) {
      return widget.theme.lineNumberDimmedForeground ?? base;
    }
    return base;
  }

  double get _inlineOriginalStripWidth => widget.inlineOriginalLineNumbersWidth;

  /// The modified gutter begins after the original strip and optional lanes.
  double get _deletedCodeMarginLeft =>
      _inlineOriginalStripWidth +
      (widget.showRevertGutterMenu && widget.onRevertHunk != null
          ? diffGutterMenuWidth
          : 0) +
      (widget.glyphMargin ? diffGlyphMarginWidth : 0);

  double get _contentLeft => _deletedCodeMarginLeft + widget.gutterWidth;

  /// The inline deleted-code zones that are visible at the current scroll
  /// offset, with the geometry of their `marginDomNode`.
  ///
  /// 1:1: `diffEditorViewZones.ts` attaches the margin to the view zone, so its
  /// top is the zone's resolved top (`ViewLayout`) minus `scrollTop`; the lane
  /// spans the gutter width and the zone's full height. A zone that is only
  /// partially on screen stays in the list (its top may be negative), exactly
  /// like a DOM node clipped by the editor's viewport.
  List<({DiffDeletedCodeZone zone, double top, double height})>
  _visibleDeletedCodeZones(
    ViewLayout layout,
    double scrollTop,
    double viewportHeight,
  ) {
    final List<DiffDeletedCodeZone> zones = widget.projection.deletedCodeZones;
    if (zones.isEmpty) {
      return const <({DiffDeletedCodeZone zone, double top, double height})>[];
    }
    final Map<String, DiffDeletedCodeZone> byZoneId =
        <String, DiffDeletedCodeZone>{
          for (final DiffDeletedCodeZone zone in zones) zone.zoneId: zone,
        };
    final List<({DiffDeletedCodeZone zone, double top, double height})>
    visible = <({DiffDeletedCodeZone zone, double top, double height})>[];
    for (final ResolvedViewZone resolved in layout.resolvedZones) {
      final DiffDeletedCodeZone? zone = byZoneId[resolved.spec.id];
      if (zone == null || !resolved.isVisible) continue;
      final double top = resolved.top - scrollTop;
      if (top <= -resolved.height || top >= viewportHeight) continue;
      visible.add((zone: zone, top: top, height: resolved.height));
    }
    return visible;
  }

  /// `inlineDiffDeletedCodeMargin.ts`'s hover affordance: the lightbulb
  /// (`ThemeIcon.asClassName(Codicon.lightBulb) + ' lightbulb-glyph'`,
  /// `right: 0`, one `lineHeight` tall) that appears while the pointer is over
  /// the zone's margin and opens the action menu on `mousedown`.
  ///
  /// The lane is a **translucent** `MouseRegion` (`opaque: false`): upstream
  /// pushes this zone with `suppressMouseDown: false`, so a click still reaches
  /// the editor underneath and `_helpPositionJumpOverViewZone` moves the caret
  /// over the zone. Only the lightbulb glyph itself (once visible) captures the
  /// tap.
  Widget _buildDeletedCodeZoneActionTargets() {
    // The margin only exists while the pane paints its gutter; without it the
    // lightbulb would float over the text.
    if (!widget.showLineNumbers || widget.projection.deletedCodeZones.isEmpty) {
      return const SizedBox.shrink();
    }
    final double left = _deletedCodeMarginLeft;
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _zoneController,
          widget.scroll,
        ]),
        builder: (BuildContext context, Widget? child) {
          return LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final ViewLayout layout = ViewLayout.compute(
                metrics: widget.metrics,
                viewModel: _viewModel,
                scrollTop: widget.scroll.scrollTop,
                viewportHeight: constraints.maxHeight,
                viewZoneController: _zoneController,
              );
              final double scrollTop = widget.scroll.scrollTop;
              return Stack(
                children: <Widget>[
                  for (final ({
                        DiffDeletedCodeZone zone,
                        double top,
                        double height,
                      })
                      visible
                      in _visibleDeletedCodeZones(
                        layout,
                        scrollTop,
                        constraints.maxHeight,
                      ))
                    Positioned(
                      left: left,
                      top: visible.top,
                      width: widget.gutterWidth,
                      height: visible.height,
                      child: MouseRegion(
                        // Translucent: hovering is observed here while the
                        // pointer still reaches the editor beneath.
                        opaque: false,
                        onHover: (PointerHoverEvent event) =>
                            _hoverDeletedCodeZone(
                              visible.zone,
                              event.localPosition.dy,
                            ),
                        onExit: (PointerExitEvent event) =>
                            _exitDeletedCodeZone(visible.zone),
                        child: _DiffDeletedCodeLightbulb(
                          zoneId: visible.zone.zoneId,
                          lineIndex: _lightbulbLineFor(visible.zone),
                          lineHeight: visible.zone.lineHeight,
                          color: widget.colors.foreground,
                          onPressed: () {
                            final int? line = _lightbulbLineFor(visible.zone);
                            if (line == null) return;
                            _openDeletedCodeActions(visible.zone, line);
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// The 0-based rendered line the lightbulb snaps to for [zone], or `null`
  /// when the lightbulb is hidden (upstream's `visibility = false`).
  int? _lightbulbLineFor(DiffDeletedCodeZone zone) {
    if (_hoveredDeletedCodeZoneId == zone.zoneId) {
      return _hoveredDeletedCodeLine;
    }
    // Keep the glyph visible while its action menu is open, like a DOM context
    // menu anchored to the (still highlighted) lightbulb.
    if (_deletedCodeActionsZoneId == zone.zoneId) {
      return _deletedCodeActionsLine;
    }
    return null;
  }

  /// `_updateLightBulbPosition`'s line snapping:
  /// `lineNumberOffset = Math.floor((y - top) / lineHeight)`.
  void _hoverDeletedCodeZone(DiffDeletedCodeZone zone, double offsetY) {
    final double lineHeight = widget.metrics.lineHeight;
    if (lineHeight <= 0 || zone.heightInLines <= 0) return;
    final int line = (offsetY / lineHeight).floor().clamp(
      0,
      zone.heightInLines - 1,
    );
    if (_hoveredDeletedCodeZoneId == zone.zoneId &&
        _hoveredDeletedCodeLine == line) {
      return;
    }
    setState(() {
      _hoveredDeletedCodeZoneId = zone.zoneId;
      _hoveredDeletedCodeLine = line;
    });
  }

  void _exitDeletedCodeZone(DiffDeletedCodeZone zone) {
    if (_hoveredDeletedCodeZoneId != zone.zoneId) return;
    setState(() {
      _hoveredDeletedCodeZoneId = null;
      _hoveredDeletedCodeLine = null;
    });
  }

  /// `mousedown` on the lightbulb → `showContextMenu` at the glyph.
  void _openDeletedCodeActions(DiffDeletedCodeZone zone, int lineIndex) {
    setState(() {
      _deletedCodeActionsZoneId = zone.zoneId;
      _deletedCodeActionsLine = lineIndex;
    });
  }

  void _closeDeletedCodeActions() {
    if (_deletedCodeActionsZoneId == null) return;
    setState(() {
      _deletedCodeActionsZoneId = null;
      _deletedCodeActionsLine = null;
    });
  }

  /// `inlineDiffDeletedCodeMargin.ts`'s `getActions()`.
  ///
  /// ```ts
  /// const isDeletion = _diff.modified.isEmpty;
  /// // default action
  /// actions.push(new Action('diff.clipboard.copyDeletedContent',
  ///   isDeletion
  ///     ? (_diff.original.length > 1
  ///         ? localize('...copyDeletedLinesContent.label', "Copy deleted lines")
  ///         : localize('...copyDeletedLinesContent.single.label', "Copy deleted line"))
  ///     : (_diff.original.length > 1
  ///         ? localize('...copyChangedLinesContent.label', "Copy changed lines")
  ///         : localize('...copyChangedLinesContent.single.label', "Copy changed line")),
  ///   undefined, true,
  ///   async () => {
  ///     const originalText =
  ///       this._originalTextModel.getValueInRange(_diff.original.toExclusiveRange());
  ///     await this._clipboardService.writeText(originalText);
  ///   }));
  ///
  /// if (_diff.original.length > 1) { ... "Copy deleted line ({0})" ... }
  /// const readOnly = _modifiedEditor.getOption(EditorOption.readOnly);
  /// if (!readOnly) { ... "Revert this change" ... }
  /// ```
  List<({String key, String label, VoidCallback onPressed})>
  _deletedCodeActions(DiffDeletedCodeZone zone, int lineIndex) {
    final InlineDeletedCodeZone inner = zone.zone;
    final bool isDeletion = zone.isDeletion;
    final bool multiple = inner.lines.length > 1;
    final String copyContentLabel = isDeletion
        ? (multiple ? 'Copy deleted lines' : 'Copy deleted line')
        : (multiple ? 'Copy changed lines' : 'Copy changed line');
    final List<({String key, String label, VoidCallback onPressed})> actions =
        <({String key, String label, VoidCallback onPressed})>[
          (
            key: 'copy-content',
            label: copyContentLabel,
            onPressed: () {
              _writeClipboard(inner.copyDeletedContent());
              _closeDeletedCodeActions();
            },
          ),
        ];
    if (multiple) {
      final int originalLineNumber = inner.originalLineNumbers[lineIndex];
      actions.add((
        key: 'copy-line',
        label: isDeletion
            ? 'Copy deleted line ($originalLineNumber)'
            : 'Copy changed line ($originalLineNumber)',
        onPressed: () {
          _writeClipboard(inner.copyDeletedLine(originalLineNumber));
          _closeDeletedCodeActions();
        },
      ));
    }
    // `const readOnly = _modifiedEditor.getOption(EditorOption.readOnly);
    //  if (!readOnly)` — the pane only receives `onRevertHunk` for a writable
    // modified editor, and the owning change must be resolvable from
    // `widget.mappings` (`model.changes`).
    final DetailedLineRangeMapping? mapping = _mappingForZone(zone);
    final void Function(DetailedLineRangeMapping)? onRevertHunk =
        widget.onRevertHunk;
    if (onRevertHunk != null && mapping != null) {
      actions.add((
        key: 'revert',
        label: 'Revert this change',
        onPressed: () {
          _closeDeletedCodeActions();
          onRevertHunk(mapping);
        },
      ));
    }
    return actions;
  }

  /// The change that owns [zone] (`InlineDeletedCodeZone.changeIndex`), or
  /// `null` when this pane was not given the mappings.
  DetailedLineRangeMapping? _mappingForZone(DiffDeletedCodeZone zone) {
    final int index = zone.zone.changeIndex;
    if (index < 0 || index >= widget.mappings.length) return null;
    return widget.mappings[index];
  }

  /// `_clipboardService.writeText`: the injected seam when the host supplied one,
  /// the platform clipboard otherwise.
  void _writeClipboard(String text) {
    final void Function(String text)? onCopyText = widget.onCopyText;
    if (onCopyText != null) {
      onCopyText(text);
      return;
    }
    Clipboard.setData(ClipboardData(text: text));
  }

  /// The margin action list rendered as an in-pane overlay.
  ///
  /// Upstream shows it through `IContextMenuService` anchored under the
  /// lightbulb; the pane owns no context-menu service, so the same `Action`s
  /// (same labels, same handlers in [_deletedCodeActions]) are rendered as a
  /// top-most, click-dismissable menu. This is a presentation deviation only:
  /// labels and clipboard/revert side effects match upstream.
  Widget _buildDeletedCodeZoneActionsMenu() {
    final String? zoneId = _deletedCodeActionsZoneId;
    final int? anchorLine = _deletedCodeActionsLine;
    if (zoneId == null || anchorLine == null) return const SizedBox.shrink();
    DiffDeletedCodeZone? menuZone;
    for (final DiffDeletedCodeZone zone in widget.projection.deletedCodeZones) {
      if (zone.zoneId == zoneId) {
        menuZone = zone;
        break;
      }
    }
    if (menuZone == null) return const SizedBox.shrink();
    final int lineIndex = anchorLine.clamp(0, menuZone.heightInLines - 1);
    final List<({String key, String label, VoidCallback onPressed})> actions =
        _deletedCodeActions(menuZone, lineIndex);
    final double menuHeight =
        actions.length * _deletedCodeActionHeight + 2 * _deletedCodeMenuPadding;
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _zoneController,
          widget.scroll,
        ]),
        builder: (BuildContext context, Widget? child) {
          return LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final ViewLayout layout = ViewLayout.compute(
                metrics: widget.metrics,
                viewModel: _viewModel,
                scrollTop: widget.scroll.scrollTop,
                viewportHeight: constraints.maxHeight,
                viewZoneController: _zoneController,
              );
              final double scrollTop = widget.scroll.scrollTop;
              double zoneTop = 0;
              bool found = false;
              for (final ({DiffDeletedCodeZone zone, double top, double height})
                  visible
                  in _visibleDeletedCodeZones(
                    layout,
                    scrollTop,
                    constraints.maxHeight,
                  )) {
                if (visible.zone.zoneId == zoneId) {
                  zoneTop = visible.top;
                  found = true;
                  break;
                }
              }
              // The menu stays anchored while it is open even if the zone
              // scrolls out of the viewport (clamped to the pane).
              final double anchor = found
                  ? zoneTop + (lineIndex + 1) * widget.metrics.lineHeight
                  : 0;
              final double top = anchor.clamp(
                0,
                math.max(0, constraints.maxHeight - menuHeight),
              );
              final double left = _contentLeft.clamp(
                0,
                math.max(0, constraints.maxWidth - _deletedCodeMenuWidth),
              );
              return Stack(
                children: <Widget>[
                  // Click outside the menu dismisses it (`onHide`).
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,

                      onPointerDown: (PointerDownEvent event) =>
                          _closeDeletedCodeActions(),
                    ),
                  ),
                  Positioned(
                    left: left,
                    top: top,
                    child: _DiffDeletedCodeActionsMenu(
                      key: ValueKey<String>(
                        'diff-deleted-code-actions-$zoneId',
                      ),
                      actions: actions,
                      textStyle: widget.textStyle,
                      foreground: widget.colors.foreground,
                      background: widget.colors.background,
                      border: widget.theme.border,
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// The collapsed unchanged-region bands, positioned at the placeholder zones
  /// the view layout reserved (`PlaceholderViewZone` in upstream).
  ///
  /// They live above the editor content so the label, breadcrumbs and the
  /// top/bottom reveal strips are hit-testable (the old display-document pane
  /// did the same with a `Positioned` overlay).
  Widget _buildBands() {
    final List<DiffBandZone> bands = widget.projection.bands;
    if (bands.isEmpty) return const SizedBox.shrink();
    final Map<String, DiffBandZone> byZoneId = <String, DiffBandZone>{
      for (final DiffBandZone zone in bands) 'band-${zone.band.expandId}': zone,
    };
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        _zoneController,
        widget.scroll,
      ]),
      builder: (BuildContext context, Widget? child) {
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final ViewLayout layout = ViewLayout.compute(
              metrics: widget.metrics,
              viewModel: _viewModel,
              scrollTop: widget.scroll.scrollTop,
              viewportHeight: constraints.maxHeight,
              viewZoneController: _zoneController,
            );
            final double scrollTop = widget.scroll.scrollTop;
            return Stack(
              children: <Widget>[
                for (final ResolvedViewZone zone in layout.resolvedZones)
                  if (zone.kind == ViewZoneKind.diffCollapsed &&
                      zone.isVisible &&
                      byZoneId.containsKey(zone.spec.id))
                    Positioned(
                      key: ValueKey<String>(zone.spec.id),
                      left: 0,
                      right: 0,
                      top: zone.top - scrollTop,
                      height: zone.height,
                      child: _buildBand(byZoneId[zone.spec.id]!.band),
                    ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildBand(DiffCollapsedBand band) => DiffCollapsedBandWidget(
    band: band,
    side: _side,
    metrics: widget.metrics,
    theme: widget.theme,
    showLineNumbers: widget.showLineNumbers || _inlineOriginalStripWidth > 0,
    gutterWidth: _contentLeft,
    persistentCollapseControl: widget.persistentCollapseControl,
    onExpand: widget.onExpand,
    onCollapse: widget.onCollapse,
    onRevealAbove: widget.onRevealAbove,
    onRevealBelow: widget.onRevealBelow,
    onRevealByLines: widget.onRevealByLines,
    breadcrumbsSource: widget.breadcrumbsSource,
    onBreadcrumbTap: widget.onBreadcrumbTap,
  );

  /// The `Compare` action of every moved block's `MovedBlockOverlayWidget`
  /// (`movedBlocksLinesFeature.ts:360-378`).
  ///
  /// Upstream builds one overlay widget per moved block and per side:
  ///
  /// ```ts
  /// const root = h('div.diff-hidden-lines-widget');
  /// root.root.appendChild(h('div.diff-moved-code-block', { style: { marginRight: '4px' } }, [
  ///   h('div.text-content@textContent'),
  ///   h('div.action-bar@actionBar'),
  /// ]));
  /// ...
  /// const actionBar = new ActionBar(this._nodes.actionBar, { highlightToggledItems: true });
  /// actionBar.push(caption, { icon: false, label: true });       // the "Code moved ..." label
  /// actionBar.push(actionCompare, { icon: false, label: true }); // this button
  /// ```
  ///
  /// The caption is rendered by the zone's own builder; this overlay renders the
  /// action, right-aligned in the same 18 px band, because the action needs
  /// pointer input and the port's zone content sits inside the editor's own
  /// pointer surface (a click there would also move the caret, which the
  /// `setActiveMovedTextFromCursor` exclusion would then use to clear the compare
  /// selection).
  ///
  /// 1:1 click handler: `this._editor.focus()` then
  /// `movedTextToCompare.set(get() === _move ? undefined : _move)`, i.e. a
  /// toggle; the checked state is `movedTextToCompare === _move`.
  Widget _buildMovedBlockCompareActions() {
    final void Function(MovedText move)? onToggle = widget.onToggleCompareMove;
    final List<DiffMovedBlockZone> zones = widget.projection.movedBlockZones;
    if (onToggle == null || zones.isEmpty) return const SizedBox.shrink();
    final MovedText? comparing = widget.projection.movedTextToCompare;
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _zoneController,
          widget.scroll,
        ]),
        builder: (BuildContext context, Widget? child) {
          return LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final ViewLayout layout = ViewLayout.compute(
                metrics: widget.metrics,
                viewModel: _viewModel,
                scrollTop: widget.scroll.scrollTop,
                viewportHeight: constraints.maxHeight,
                viewZoneController: _zoneController,
              );
              final double scrollTop = widget.scroll.scrollTop;
              final Map<String, DiffMovedBlockZone> byZoneId =
                  <String, DiffMovedBlockZone>{
                    for (final DiffMovedBlockZone zone in zones)
                      zone.zoneId: zone,
                  };
              return Stack(
                children: <Widget>[
                  for (final ResolvedViewZone zone in layout.resolvedZones)
                    if (zone.isVisible &&
                        byZoneId.containsKey(zone.spec.id) &&
                        zone.top - scrollTop > -zone.height &&
                        zone.top - scrollTop < constraints.maxHeight)
                      Positioned(
                        right: widget.verticalScrollbarSize,
                        top: zone.top - scrollTop,
                        height: zone.height,
                        child: _DiffMovedBlockCompareAction(
                          key: ValueKey<String>(
                            'diff-moved-block-compare-${zone.spec.id}',
                          ),
                          move: byZoneId[zone.spec.id]!.placeholder.move,
                          checked:
                              comparing != null &&
                              identical(
                                comparing,
                                byZoneId[zone.spec.id]!.placeholder.move,
                              ),
                          textStyle: widget.textStyle,
                          foreground: widget.colors.foreground,
                          checkedBackground:
                              widget.theme.toggledActionBackground,
                          onPressed: onToggle,
                        ),
                      ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// The moved-block **block decorations** (`diffEditorDecorations.ts` moved
  /// branch), painted as a pane overlay.
  ///
  /// Upstream attaches a `blockClassName: 'movedOriginal'/'movedModified'`
  /// decoration to the moved model range; `BlockDecorations`
  /// (`viewParts/blockDecorations/blockDecorations.ts`) then paints one absolute
  /// rectangle per such decoration:
  ///
  /// ```ts
  /// const [paddingTop, paddingRight, paddingBottom, paddingLeft] =
  ///   decoration.options.blockPadding ?? [0, 0, 0, 0];
  /// block.setLeft(this.contentLeft - paddingLeft);
  /// block.setWidth(this.contentWidth + paddingLeft + paddingRight);
  /// block.setTop(top - ctx.scrollTop - paddingTop);
  /// block.setHeight(bottom - top + paddingTop + paddingBottom);
  /// ```
  ///
  /// with `top = getVerticalOffsetForLineNumber(startLineNumber, true)` and
  /// `bottom = getVerticalOffsetAfterLineNumber(endLineNumber, true)`. The
  /// outline itself is the stylesheet rule
  /// `border: 2px solid var(--vscode-diffEditor-move-border)` (and
  /// `--vscode-diffEditor-moveActive-border` for `.currentMove`).
  ///
  /// The port has no block-decoration primitive in its decoration layer, so the
  /// same rectangle is painted here with the pane's own `ViewLayout` (which is
  /// the port's `getVerticalOffsetForLineNumber` / `AfterLineNumber`, view zones
  /// included).
  Widget _buildMovedBlockOutlines() {
    final List<MovedBlockDecoration> blocks =
        widget.projection.movedBlockDecorations;
    if (blocks.isEmpty) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            _zoneController,
            widget.scroll,
          ]),
          builder: (BuildContext context, Widget? child) {
            return LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final ViewLayout layout = ViewLayout.compute(
                  metrics: widget.metrics,
                  viewModel: _viewModel,
                  scrollTop: widget.scroll.scrollTop,
                  viewportHeight: constraints.maxHeight,
                  viewZoneController: _zoneController,
                );
                return CustomPaint(
                  key: ValueKey<String>('diff-moved-block-outlines-$_side'),
                  painter: _MovedBlockOutlinePainter(
                    blocks: blocks,
                    layout: layout,
                    viewModel: _viewModel,
                    scrollTop: widget.scroll.scrollTop,
                    viewportWidth: constraints.maxWidth,
                    // `contentLeft`: the split gutter (modified pane only), the
                    // glyph margin lane and the line-number gutter all sit left
                    // of the text.
                    contentLeft: _contentLeft,
                    // `contentWidth = remainingWidth - minimapWidth`; the port
                    // has no minimap and the vertical scrollbar is an overlay.
                    contentWidth: constraints.maxWidth,
                    activeMove: widget.resolveActiveMovedMove?.call(),
                    borderColor: widget.theme.moveBorder,
                    activeBorderColor: widget.theme.moveActiveBorder,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Model line under the pointer in the split gutter (0-based hover state).
  int? _hoveredModifiedLine;

  /// `inlineDiffDeletedCodeMargin.ts`'s hover state for the inline deleted-code
  /// margin: `_visibility` plus the lightbulb's snapped rendered line.
  ///
  /// Upstream flips the lightbulb's `visibility` from the modified editor's
  /// `onMouseMove` when the mouse target is that zone's view zone
  /// (`MouseTargetType.CONTENT_VIEW_ZONE` / `GUTTER_VIEW_ZONE`,
  /// `e.target.detail.viewZoneId === this._getViewZoneId()`), and snaps the
  /// glyph's `top` with `_updateLightBulbPosition`:
  ///
  /// ```ts
  /// const offset = y - top;
  /// const lineNumberOffset = Math.floor(offset / lineHeight);
  /// this._diffActions.style.top = `${lineNumberOffset * lineHeight}px`;
  /// ```
  ///
  /// The port tracks the pointer over the zone's **margin lane**
  /// (`.inline-deleted-margin-view-zone`), where the lightbulb lives.
  String? _hoveredDeletedCodeZoneId;
  int? _hoveredDeletedCodeLine;

  /// The open margin action menu (`showContextMenu`) and its anchor line.
  String? _deletedCodeActionsZoneId;
  int? _deletedCodeActionsLine;

  /// 1:1: `revertButtonsFeature.ts` `_selectedDiffs` for the current selections.
  List<DiffSelectedHunk> _selectedDiffs() {
    if (widget.mappings.isEmpty) return const <DiffSelectedHunk>[];
    return computeSelectedDiffHunks(
      mappings: widget.mappings,
      selections: <Range>[
        for (final selection in widget.controller.selections)
          selection.getRange(),
      ],
    );
  }

  ViewLayout _layoutFor(double viewportHeight) => ViewLayout.compute(
    metrics: widget.metrics,
    viewModel: _viewModel,
    scrollTop: widget.scroll.scrollTop,
    viewportHeight: viewportHeight,
    viewZoneController: _zoneController,
  );

  /// Top of [height]-tall widget centred on the row of [modelLine], in pane
  /// coordinates; `null` when the line is outside the viewport.
  double? _topForModelLine(
    ViewLayout layout,
    int modelLine,
    double viewportHeight, {
    required double height,
  }) {
    final int viewLine = _viewModel.modelToViewLine(modelLine);
    final double top =
        layout.lineTop(viewLine) -
        widget.scroll.scrollTop +
        (layout.lineHeightFor(viewLine) - height) / 2;
    if (top + height < 0 || top > viewportHeight) return null;
    return top.clamp(0, math.max(0, viewportHeight - height));
  }

  /// Top of the toolbar for [range], centred on the range's visible slice.
  ///
  /// 1:1-ish with `DiffToolBar.layout` (`gutterFeature.ts`): the toolbar is
  /// centred between the item's edges, then clipped into the viewport and the
  /// item range so it never leaves the hunk it belongs to.
  double? _toolbarTop(
    ViewLayout layout,
    LineRange range,
    double viewportHeight,
  ) {
    final int startView = _viewModel.modelToViewLine(range.startLineNumber);
    final int endView = range.isEmpty
        ? startView
        : _viewModel.modelToViewLine(range.endLineNumberExclusive - 1);
    final double contentTop = layout.lineTop(startView);
    final double contentBottom = layout.lineBottom(endView);
    final double viewTop = math.max(contentTop, widget.scroll.scrollTop);
    final double viewBottom = math.min(
      contentBottom,
      widget.scroll.scrollTop + viewportHeight,
    );
    if (viewBottom - viewTop < diffGutterToolbarHeight) return null;
    final double minTop = viewTop - widget.scroll.scrollTop;
    final double maxTop =
        viewBottom - widget.scroll.scrollTop - diffGutterToolbarHeight;
    final double middle =
        (viewTop + viewBottom) / 2 -
        widget.scroll.scrollTop -
        diffGutterToolbarHeight / 2;
    if (maxTop <= minTop) return minTop;
    return middle.clamp(minTop, maxTop);
  }

  /// `features/revertButtonsFeature.ts`: the glyph-margin revert arrows.
  ///
  /// Upstream adds a `RevertButton` glyph widget for each mapping with a
  /// non-empty modified range and inner changes (`canRevertHunkAtMapping`), plus
  /// one "Revert Selected Changes" button at the last selection's line while the
  /// selection intersects mappings (`selectedDiffs.flatMap(d => d.rangeMappings)`
  /// is the payload).
  Widget _buildRevertGlyphMargin() {
    // `shouldRenderOldRevertArrows`: without it the glyph margin lane exists
    // (`result.glyphMargin = renderSideBySide`) but carries no buttons.
    if (!widget.showRevertButtons) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            widget.scroll,
            _zoneController,
          ]),
          builder: (BuildContext context, Widget? child) {
            final ViewLayout layout = _layoutFor(constraints.maxHeight);
            final double viewportHeight = constraints.maxHeight;
            final List<DiffSelectedHunk> selected = _selectedDiffs();
            final List<Widget> buttons = <Widget>[];
            if (selected.isNotEmpty) {
              final List<Selection> selections = widget.controller.selections;
              final int line = selections.isEmpty
                  ? 1
                  : selections.last.positionLineNumber;
              final double? top = _topForModelLine(
                layout,
                line,
                viewportHeight,
                height: diffGlyphMarginWidth,
              );
              if (top != null) {
                buttons.add(
                  Positioned(
                    left: 0,
                    right: 0,
                    top: top,
                    height: diffGlyphMarginWidth,
                    child: _buildRevertGlyphButton(
                      key: const ValueKey<String>('diff-revert-selection'),
                      label: 'Revert Selected Changes',
                      onPressed: () {
                        widget.onRevertSelection?.call(<RangeMapping>[
                          for (final DiffSelectedHunk hunk in selected)
                            ...hunk.rangeMappings,
                        ]);
                      },
                    ),
                  ),
                );
              }
            }
            for (final DetailedLineRangeMapping mapping in revertHunkMappings(
              mappings: widget.mappings,
              selectedDiffs: selected,
            )) {
              final double? top = _topForModelLine(
                layout,
                mapping.modified.startLineNumber,
                viewportHeight,
                height: diffGlyphMarginWidth,
              );
              if (top == null) continue;
              buttons.add(
                Positioned(
                  left: 0,
                  right: 0,
                  top: top,
                  height: diffGlyphMarginWidth,
                  child: _buildRevertGlyphButton(
                    key: ValueKey<String>(
                      'diff-revert-hunk-'
                      '${mapping.modified.startLineNumber}',
                    ),
                    label: 'Revert Change',
                    onPressed: () => widget.onRevertHunk?.call(mapping),
                  ),
                ),
              );
            }
            return Stack(children: buttons);
          },
        );
      },
    );
  }

  Widget _buildRevertGlyphButton({
    required Key key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: CustomPaint(
            painter: _DiffRevertArrowPainter(
              widget.theme.unchangedRegionForeground,
            ),
          ),
        ),
      ),
    );
  }

  /// `features/gutterFeature.ts`: the 35 px split gutter with a `Revert`
  /// toolbar for the selected diffs, the hunk under the cursor and the hunk
  /// under the pointer.
  ///
  /// Upstream sizes the gutter by the available menu actions and marks the
  /// selection + cursor items `showAlways` (the others fade in on hover). The
  /// port has no workbench menu service, so `Revert` is the built-in action and
  /// the cursor/selection/hovered items are the ones rendered.
  Widget _buildRevertGutterMenu() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            widget.scroll,
            _zoneController,
          ]),
          builder: (BuildContext context, Widget? child) {
            final ViewLayout layout = _layoutFor(constraints.maxHeight);
            final double viewportHeight = constraints.maxHeight;
            final List<DiffSelectedHunk> selected = _selectedDiffs();
            final int cursorLine =
                widget.controller.primarySelection.positionLineNumber;
            final DetailedLineRangeMapping? current = mappingAtModifiedLine(
              mappings: widget.mappings,
              modifiedLineNumber: cursorLine,
            );
            final int? hoveredLine = _hoveredModifiedLine;
            final DetailedLineRangeMapping? hovered = hoveredLine == null
                ? null
                : mappingAtModifiedLine(
                    mappings: widget.mappings,
                    modifiedLineNumber: hoveredLine,
                  );
            final List<({DetailedLineRangeMapping mapping, bool selection})>
            toolbars = <({DetailedLineRangeMapping mapping, bool selection})>[];
            if (selected.isNotEmpty) {
              toolbars.add((
                mapping: DetailedLineRangeMapping.fromRangeMappings(
                  <RangeMapping>[
                    for (final DiffSelectedHunk hunk in selected)
                      ...hunk.rangeMappings,
                  ],
                ),
                selection: true,
              ));
            }
            final Set<DetailedLineRangeMapping> already =
                <DetailedLineRangeMapping>{
                  for (final ({
                        DetailedLineRangeMapping mapping,
                        bool selection,
                      })
                      toolbar
                      in toolbars)
                    toolbar.mapping,
                  for (final DiffSelectedHunk hunk in selected) hunk.mapping,
                };
            for (final DetailedLineRangeMapping? mapping
                in <DetailedLineRangeMapping?>[current, hovered]) {
              if (mapping == null || already.contains(mapping)) continue;
              already.add(mapping);
              toolbars.add((mapping: mapping, selection: false));
            }
            final List<Widget> children = <Widget>[
              // `style.css` `.gutterItem .background`: a 2 px separator line
              // down the middle of the gutter item.
              for (final ({DetailedLineRangeMapping mapping, bool selection})
                  toolbar
                  in toolbars)
                if (_toolbarTop(
                      layout,
                      toolbar.mapping.modified,
                      viewportHeight,
                    )
                    case final double top)
                  Positioned(
                    left: diffGutterMenuWidth / 2,
                    top: top,
                    height: diffGutterToolbarHeight,
                    child: IgnorePointer(
                      child: Container(width: 2, color: widget.theme.border),
                    ),
                  ),
              for (final ({DetailedLineRangeMapping mapping, bool selection})
                  toolbar
                  in toolbars)
                if (_toolbarTop(
                      layout,
                      toolbar.mapping.modified,
                      viewportHeight,
                    )
                    case final double top)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: top,
                    height: diffGutterToolbarHeight,
                    child: _buildRevertGutterToolbar(
                      key: ValueKey<String>(
                        toolbar.selection
                            ? 'diff-gutter-revert-selection'
                            : 'diff-gutter-revert-'
                                  '${toolbar.mapping.modified.startLineNumber}',
                      ),
                      label: toolbar.selection
                          ? 'Revert Selected Changes'
                          : 'Revert Change',
                      onPressed: () {
                        if (toolbar.selection) {
                          widget.onRevertSelection?.call(<RangeMapping>[
                            for (final DiffSelectedHunk hunk in selected)
                              ...hunk.rangeMappings,
                          ]);
                        } else {
                          widget.onRevertHunk?.call(toolbar.mapping);
                        }
                      },
                    ),
                  ),
            ];
            return MouseRegion(
              onHover: (PointerHoverEvent event) {
                final int viewLine = layout.lineNumberAtVerticalOffset(
                  event.localPosition.dy,
                );
                final int modelLine = _viewModel.getModelLineNumber(viewLine);
                if (modelLine != _hoveredModifiedLine) {
                  setState(() => _hoveredModifiedLine = modelLine);
                }
              },
              onExit: (PointerExitEvent event) {
                if (_hoveredModifiedLine != null) {
                  setState(() => _hoveredModifiedLine = null);
                }
              },
              child: Stack(children: children),
            );
          },
        );
      },
    );
  }

  Widget _buildRevertGutterToolbar({
    required Key key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Center(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              width: 34,
              height: diffGutterToolbarHeight,
              decoration: BoxDecoration(
                color: widget.theme.unchangedRegionBackground,
                borderRadius: BorderRadius.circular(4),
              ),
              child: CustomPaint(
                painter: _DiffRevertArrowPainter(
                  widget.theme.unchangedRegionForeground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // The zoom half (upstream `mouseHandler.ts:149-188`): claim the wheel
    // for `editor.mouseWheelZoom` before any scroll gate — the capture
    // listener on the viewDomNode runs before the scrollable element's
    // (`:188` vs `editorScrollbar.ts:45`) and `handleMouseWheel` only gates
    // that scroll half. Skipped for the root-level revert gutter, which
    // upstream's own listener keeps scroll-only (`gutterFeature.ts:166-170`).
    final PointerSignalEvent? stripSignal = _revertGutterSignal;
    if (!(stripSignal != null && _sameSignal(stripSignal, event)) &&
        _zoomWheelGesture.handleWheelSignal(
          event,
          zoomStep: widget.onZoomChange,
        )) {
      return;
    }
    _handleScrollWheel(event);
  }

  /// The scroll half of a pane wheel (`editorScrollbar.ts:45` +
  /// `scrollableElement.ts:467,471,487-488,572-577`), also used by the
  /// root-level revert gutter, whose upstream listener delegates straight to
  /// the modified editor's scroll (`gutterFeature.ts:166-170`).
  void _handleScrollWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (!widget.handleMouseWheel) return;
    if (!widget.alwaysConsumeMouseWheel &&
        !wheelWouldScroll(
          widget.scroll,
          event,
          shiftPressed: shift,
          altPressed: alt,
          sensitivity: widget.mouseWheelScrollSensitivity,
          fastSensitivity: widget.fastScrollSensitivity,
          predominantAxis: widget.scrollPredominantAxis,
        )) {
      // Upstream `consumeMouseWheel = didScroll`: a wheel that changes nothing
      // is left to an enclosing scrollable.
      return;
    }
    registerWheelScroll(
      event,
      widget.scroll,
      shiftPressed: shift,
      altPressed: alt,
      sensitivity: widget.mouseWheelScrollSensitivity,
      fastSensitivity: widget.fastScrollSensitivity,
      predominantAxis: widget.scrollPredominantAxis,
      stepX: 60,
      stepY: 60,
    );
  }

  /// The revert gutter's wheel listener (`gutterFeature.ts:166-170`): it
  /// records the event so [_handlePointerSignal] skips its zoom claim — this
  /// listener is deeper in the hit-test path, so it always runs first — and
  /// delegates the scroll, gated on the modified editor's `handleMouseWheel`.
  /// Upstream the strip sits outside both inner `viewDomNode`s
  /// (`gutterFeature.ts:64`), so a wheel there never zooms.
  void _handleRevertGutterSignal(PointerSignalEvent event) {
    _revertGutterSignal = event;
    _handleScrollWheel(event);
  }

  /// Whether [a] and [b] are the same pointer signal.
  ///
  /// Hit-test dispatch hands each entry `event.transformed(entry.transform)`
  /// (`events.dart:513-522`), so listeners at different depths can receive
  /// different instances of one signal; `original` is the identity Flutter
  /// itself uses (`PointerSignalResolver._isSameEvent`,
  /// `pointer_signal_resolver.dart`).
  static bool _sameSignal(PointerSignalEvent a, PointerSignalEvent b) =>
      (a.original ?? a) == (b.original ?? b);

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      // Pointer enter/leave over the whole pane reveals the auto scrollbars
      // (upstream `ScrollableElement._onMouseOver` / `_onMouseLeave`).
      onEnter: (_) => _onScrollbarAreaEnter(),
      onExit: (_) => _onScrollbarAreaLeave(),
      onHover: (_) => _onScrollbarAreaHover(),
      child: Focus(
      focusNode: _paneFocusNode,
      // The `MonacoEditorView` focus node inside is the traversal target;
      // `hasFocus` includes descendants, so this fires when the caret enters or
      // leaves the pane.
      canRequestFocus: false,
      // `copySelection.ts` listens for the *browser's* `copy` event on the zone
      // node, which fires wherever focus is inside the document — the zone's
      // `line-delete-selectable` text is not focused, it is merely selected.
      // A Flutter `Shortcuts` inside the zone would only see the key when focus
      // happened to sit below it, so the pane claims Ctrl/Cmd+C here, in the
      // browser's place, whenever a zone holds a non-collapsed selection.
      //
      //
      // Why bubbling `onKeyEvent` is the right phase, even though the browser's
      // `copy` event is not a keybinding: Flutter only reaches this parent
      // handler after the inner editor declined the key (`FocusManager` walks
      // `primaryFocus.ancestors`). That is precisely the state in which the
      // browser dispatches `copy` *before* any editor handler: for a writable
      // editor the editor's own `CopyAction` (`keyboard.ts`) answers
      // `CtrlCmd+C` first and copies the editor selection, so a zone copy must
      // not run either; the diff's modified pane keeps its own `CopyAction`
      // upstream too (`copySelection.ts` is an additional listener, not a
      // replacement). When the zone holds the only selection, the editor's copy
      // finds nothing to copy and the key falls through to this handler.
      onKeyEvent: _handleZoneCopyKey,
      onFocusChange: (bool hasFocus) {
        widget.onFocusChanged?.call(hasFocus);
        setState(() {});
      },
      child: Listener(
        // Catches the wheel over the margin, the bands and the scrollbars, which
        // absorb the hit test before the content's own listener.
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // `diffEditorWidget.ts:172-180` (inline layout): the original
                  // editor is laid out as a narrow column (`originalLeft =
                  // gutterWidth`, `originalWidth = decorationsLeft`) left of
                  // the modified editor; the port renders its line-number
                  // strip here.
                  if (widget.inlineOriginalLineNumbers != null)
                    SizedBox(
                      width: _inlineOriginalStripWidth,
                      child: DiffInlineOriginalLineNumberStrip(
                        scroll: widget.scroll,
                        viewModel: _viewModel,
                        zones: _zoneController,
                        metrics: widget.metrics,
                        textStyle: widget.textStyle,
                        theme: widget.theme,
                        gutterWidth: _inlineOriginalStripWidth,
                        originalLineNumbers: widget.inlineOriginalLineNumbers!,
                        lineNumbersMode: widget.inlineOriginalLineNumbersMode,
                        lineNumberRenderFn:
                            widget.inlineOriginalLineNumberRenderFn,
                        cursorLine: widget.inlineOriginalCursorLine,
                        finalOriginalLineNumber:
                            widget.inlineOriginalFinalLineNumber,
                        renderFinalNewline:
                            widget.inlineOriginalRenderFinalNewline,
                        finalOriginalLineIsEmpty:
                            widget.inlineOriginalFinalLineIsEmpty,
                      ),
                    ),
                  // `features/gutterFeature.ts`: the split-view gutter sits
                  // immediately left of the modified editor (upstream
                  // `modifiedLeft = sashLeft`, `gutterLeft = sashLeft - width`).
                  if (widget.showRevertGutterMenu &&
                      widget.onRevertHunk != null)
                    SizedBox(
                      width: diffGutterMenuWidth,
                      child: Listener(
                        onPointerSignal: _handleRevertGutterSignal,
                        child: _buildRevertGutterMenu(),
                      ),
                    ),
                  if (widget.glyphMargin)
                    SizedBox(
                      width: diffGlyphMarginWidth,
                      child: _buildRevertGlyphMargin(),
                    ),
                  if (widget.showLineNumbers)
                    SizedBox(
                      width: widget.gutterWidth,
                      child: ListenableBuilder(
                        listenable: _zoneController,
                        builder: (BuildContext context, Widget? child) {
                          return _DiffEditorGutter(
                            scroll: widget.scroll,
                            viewModel: _viewModel,
                            zones: _zoneController,
                            metrics: widget.metrics,
                            textStyle: widget.textStyle,
                            theme: widget.theme,
                            projection: widget.projection,
                            renderIndicators: widget.renderIndicators,
                            side: _side,
                            lineNumbersMode: _lineNumbersMode,
                            lineNumberRenderFn: _lineNumberRenderFn,
                            cursorLine: _cursorModelLine,
                            finalModelLineNumber: widget.document.getLineCount(),
                            renderFinalNewline: _renderFinalNewline,
                            finalLineIsEmpty: _finalLineIsEmpty,
                          );
                        },
                      ),
                    ),
                  Expanded(
                    child: MonacoEditorView(
                      document: widget.document,
                      controller: widget.controller,
                      metrics: widget.metrics,
                      textStyle: widget.textStyle,
                      colors: widget.colors,
                      scrollState: widget.scroll,
                      viewModel: _viewModel,
                      viewZoneController: _zoneController,
                      decorations: widget.projection.decorations,
                      showCurrentLine: false,
                      showIndentGuides: widget.showIndentGuides,
                      // The pane owns the scrollbars so they can sit above the
                      // bands and the margin. `showScrollbars: false` only hides
                      // the inner view's own overlay bars (the pane draws them);
                      // the inner view still reserves the vertical scrollbar
                      // width in its content width like upstream
                      // `ViewLayout._computeContentWidth` (`viewLayout.ts:332`),
                      // and the size is the pane's configured
                      // `editor.scrollbar.verticalScrollbarSize`
                      // (`editorOptions.ts:3042`, forwarded because the pane
                      // carries its own typed props rather than the controller
                      // options).
                      showScrollbars: false,
                      verticalScrollbarSize: widget.verticalScrollbarSize,
                      horizontalScrollbarSize: widget.horizontalScrollbarSize,
                      handleMouseWheel: widget.handleMouseWheel,
                      alwaysConsumeMouseWheel: widget.alwaysConsumeMouseWheel,
                      mouseWheelScrollSensitivity:
                          widget.mouseWheelScrollSensitivity,
                      fastScrollSensitivity: widget.fastScrollSensitivity,
                      scrollPredominantAxis: widget.scrollPredominantAxis,
                      onZoomChange: widget.onZoomChange,
                      // One gesture for the pane's gutter/bands/scrollbars
                      // and this content, like upstream's single per-editor
                      // closure (`mouseHandler.ts:144-147`).
                      zoomGesture: _zoomWheelGesture,
                      revealHorizontalRightPadding:
                          widget.revealHorizontalRightPadding,
                      // In the side-by-side layout both panes share `scroll`:
                      // only the modified pane writes its dimensions into it
                      // (otherwise the narrower original pane's build could
                      // clobber the horizontal extent — see
                      // `MonacoEditorView.applyScrollMetrics`).
                      applyScrollMetrics: widget.applyScrollMetrics,
                      focusNode: widget.editorFocusNode,
                      focusable: true,
                      showCaretWhenUnfocused: false,
                      mouseStyle: EditorMouseStyle.text,
                      highlighter: widget.highlighter,
                      onPreviewKeyEvent: widget.onPreviewKeyEvent,
                      onCaretMoved: (_) => setState(() {}),
                      onSelectionChanged: (_) => setState(() {}),
                      onContentWidthChanged: (double rowWidth) {
                        setState(() {});
                        widget.onContentWidthChanged?.call(
                          paneContentWidthFromReportedRow(
                            reportedRowWidth: rowWidth,
                            metrics: widget.metrics,
                            verticalScrollbarSize: widget.verticalScrollbarSize,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(child: _buildBands()),
            // `diffEditorViewZones.ts`: the deleted-code zone's `marginDomNode`
            // (`.inline-deleted-margin-view-zone`). Upstream attaches it to the
            // zone as a separate DOM node in the editor's margin area; the port
            // paints it as an overlay above the pane's own gutter, positioned
            // through the zone's resolved `ViewLayout` top.
            _buildDeletedCodeZoneMargins(),
            // `inlineDiffDeletedCodeMargin.ts`: the margin's lightbulb
            // (`this._diffActions`; the margin node itself gets `zIndex: 10`
            // "to make sure the diff margin shows above overlay") and its
            // hover tracking. Above the bands and the moved-block overlays so
            // the glyph is always hit-testable, below the scrollbars.
            _buildDeletedCodeZoneActionTargets(),
            // `MovedBlockOverlayWidget`'s `Compare` action
            // (`movedBlocksLinesFeature.ts:360-378`): above the bands and the
            // outlines so it is always hit-testable, below the scrollbars.
            _buildMovedBlockCompareActions(),
            // `diffEditorDecorations.ts` moved branch: the `movedOriginal` /
            // `movedModified` block decorations, painted as the upstream
            // `BlockDecorations` rectangle (below the bands so a collapsed band
            // still wins the hit test, above the text so the outline is visible).
            _buildMovedBlockOutlines(),
            if (widget.showScrollbars)
              Positioned.fill(
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return ListenableBuilder(
                        listenable: _scrollbarLayerListenable,
                        builder: (BuildContext context, Widget? child) =>
                            _DiffPaneScrollbars(
                              scroll: widget.scroll,
                              colors: widget.colors,
                              gutterWidth: _contentLeft,
                              side: _side,
                              verticalVisible: _scrollbarShouldBeVisible(
                                widget.verticalScrollbarVisibility,
                              ),
                              horizontalVisible: _scrollbarShouldBeVisible(
                                widget.horizontalScrollbarVisibility,
                              ),
                              onInteractionChanged: _onScrollbarInteractionChanged,
                              scrollByPage: widget.scrollByPage,
                              verticalHasArrows: widget.verticalHasArrows,
                              horizontalHasArrows: widget.horizontalHasArrows,
                              arrowSize: widget.arrowSize,
                              arrowScrollStep:
                                  50 * widget.mouseWheelScrollSensitivity,
                              thumbActiveColor: widget.thumbActiveColor,
                              verticalThickness: widget.verticalScrollbarSize,
                              verticalSliderThickness:
                                  widget.verticalSliderSize,
                              horizontalThickness:
                                  widget.horizontalScrollbarSize,
                              horizontalSliderThickness:
                                  widget.horizontalSliderSize,
                              // Upstream `HorizontalScrollbar`'s
                              // `oppositeScrollbarSize`: the horizontal track
                              // yields the right-hand stripe to the vertical
                              // bar unless `editor.scrollbar.vertical` is
                              // `hidden`, independent of whether content
                              // currently overflows vertically.
                              reserveVerticalTrack:
                                  widget.verticalScrollbarVisibility !=
                                  ScrollbarVisibility.hidden,
                            ),
                      );
                    },
                  ),
                ),
              ),
            // `showContextMenu`'s action list, topmost so it paints over the
            // scrollbars and the lightbulb lane.
            _buildDeletedCodeZoneActionsMenu(),
          ],
        ),
      ),
      ),
    );
  }
}

/// The content of one inline deleted-code view zone
/// (`diffEditorViewZones.ts`'s `deletedCodeDomNode`).
///
/// Upstream renders the original model's deleted lines with the modified
/// editor's `RenderOptions` into a node carrying the `view-lines line-delete
/// line-delete-selectable monaco-mouse-cursor-text` classes: every rendered line
/// gets the `.line-delete` background (`diffEditor.removedLineBackground`) plus
/// the 1px `.line-delete` border (`diffEditor.removedTextBorder`), and the inner
/// changes of the change are painted with the `char-delete`
/// (`diffEditor.removedTextBackground`) inline decoration.
///
/// The zone is `heightInLines * lineHeight` tall; each deleted line is one row
/// of exactly that height so the zone's content aligns with the modified lines
/// around it (upstream wraps deleted lines and counts the wrapped rows in
/// `heightInLines`; the port renders one row per deleted line and does not
/// re-wrap, see the deviation note in `SemiDiffEditor`'s docs).
class _DiffDeletedCodeZoneLines extends StatefulWidget {
  const _DiffDeletedCodeZoneLines({
    super.key,
    required this.zone,
    required this.textStyle,
    required this.theme,
    required this.selectionColor,
    this.selection,
    this.onSelectionStart,
    this.onSelectionExtend,
    this.onCopy,
  });

  final DiffDeletedCodeZone zone;
  final TextStyle textStyle;
  final SemiDiffTheme theme;

  /// The tint of the zone's drag selection.
  ///
  /// 1:1: the zone's `line-delete-selectable` text is ordinary selectable DOM
  /// text, so the browser paints the native selection over it and `::selection`
  /// resolves to `editor.selectionBackground`, or to
  /// `editor.inactiveSelectionBackground` while the editor is not focused. The
  /// pane picks between the two ([SemiDiffTheme.selection] /
  /// [SemiDiffTheme.inactiveSelection]).
  final Color selectionColor;

  /// The pane's drag selection of this zone, in the zone's own coordinates
  /// (anchored / extended endpoints, like `domRange.startContainer` /
  /// `endContainer`), or `null` while the zone holds no selection.
  final ({
    int startLineIndex,
    int startColumn,
    int endLineIndex,
    int endColumn,
  })?
  selection;

  /// A drag started at (`lineIndex`, `column`) — the press that will become a
  /// DOM selection once the pointer moves.
  final void Function(int lineIndex, int column)? onSelectionStart;

  /// The drag moved its extent to (`lineIndex`, `column`).
  final void Function(int lineIndex, int column)? onSelectionExtend;

  /// `copySelection.ts`'s `copy` listener on the zone node.
  final VoidCallback? onCopy;

  @override
  State<_DiffDeletedCodeZoneLines> createState() =>
      _DiffDeletedCodeZoneLinesState();
}

class _DiffDeletedCodeZoneLinesState extends State<_DiffDeletedCodeZoneLines> {
  /// The 1-based column of the pointer inside `lineIndex`, from its x offset
  /// into the line's content box (the zone renders the original line verbatim,
  /// so this is the model column, cf. `getModelPositionAt`).
  int _columnAt(int lineIndex, double dx) => widget.zone.zone.columnAtOffset(
    lineIndex: lineIndex,
    dx: dx,
    style: widget.textStyle,
  );

  Widget _line(int line) {
    final TextSpan built = _deletedLineSpan(
      widget.zone.zone.lines[line],
      widget.zone.removedSegments[line] ??
          const <({int startColumn, int endColumn})>[],
      widget.textStyle,
      widget.theme.removedText,
      _selectionRangeOnLine(line),
      widget.selectionColor,
    );
    return SizedBox(
      height: widget.zone.lineHeight,
      child: DecoratedBox(
        // `.monaco-editor .line-delete` =
        // `background-color: diffEditor.removedLineBackground` and
        // `border: 1px solid diffEditor.removedTextBorder`.
        decoration: BoxDecoration(
          color: widget.theme.removedLine,
          border: widget.theme.removedTextBorder == null
              ? null
              : Border.all(width: 1, color: widget.theme.removedTextBorder!),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text.rich(
              // The zone's drag selection is drawn into the span tree so it
              // tracks the same shaped text the columns came from.
              built,
              key: ValueKey<String>(
                'diff-deleted-code-line-${widget.zone.zoneId}-$line',
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
            ),
          ),
        ),
      ),
    );
  }

  /// The 0-based half-open column range of the zone selection on [line], or
  /// `null` when [line] is outside it.
  ///
  /// Mirrors the normalisation `copySelection.ts` performs on the DOM range
  /// (`adjustedEnd.isBefore(adjustedStart)` swaps the endpoints): the drag's
  /// anchor and extent may be in either order, and a range spans whole
  /// intermediate lines between its endpoints.
  ({int start, int end})? _selectionRangeOnLine(int line) {
    final ({
      int startLineIndex,
      int startColumn,
      int endLineIndex,
      int endColumn,
    })?
    selection = widget.selection;
    if (selection == null) return null;
    int firstLine = selection.startLineIndex;
    int firstColumn = selection.startColumn;
    int lastLine = selection.endLineIndex;
    int lastColumn = selection.endColumn;
    if (lastLine < firstLine ||
        (lastLine == firstLine && lastColumn < firstColumn)) {
      int swap = firstLine;
      firstLine = lastLine;
      lastLine = swap;
      swap = firstColumn;
      firstColumn = lastColumn;
      lastColumn = swap;
    }
    if (line < firstLine || line > lastLine) return null;
    final int length = widget.zone.zone.lines[line].length;
    // A zone column is a caret position between characters (1 = before the
    // first character), which is what `copySelectionBetweenZoneLines` consumes:
    // the selected characters on a line are `[startColumn - 1, endColumn - 1)`,
    // so a drag from column 1 to column 3 highlights `on`, exactly the text the
    // copy produces (`getValueInRange`). A selection spanning several lines
    // covers the whole of every line strictly between its endpoints.
    final int start = line == firstLine
        ? (firstColumn - 1).clamp(0, length)
        : 0;
    final int end = line == lastLine
        ? (lastColumn - 1).clamp(0, length)
        : length;
    if (end <= start) return null;
    return (start: start, end: end);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Listener(
        key: ValueKey<String>('diff-deleted-code-listen-${widget.zone.zoneId}'),
        // The zone's `line-delete-selectable` content: opaque so that, once a
        // pointer reaches the zone slot, the walk stops here instead of
        // falling through to the editor rows the way the upstream `domNode`
        // covers them. NOTE: today the viewport hit-tests the rows painted
        // over this slot first, so presses in the zone are delivered to an
        // `EditorLine`; see the module header for the remaining gap.
        behavior: HitTestBehavior.opaque,
        // A press starts the zone selection and a drag extends it
        // (`domRange.startContainer` / `endContainer`).
        onPointerDown: (PointerDownEvent event) {
          final Offset local = _localOf(event.position);
          final int line = _lineAt(local);
          widget.onSelectionStart?.call(
            line,
            _columnAt(line, _dxIntoLine(local)),
          );
        },
        onPointerMove: (PointerMoveEvent event) {
          if (event.buttons & kPrimaryMouseButton == 0) return;
          final Offset local = _localOf(event.position);
          final int line = _lineAt(local);
          widget.onSelectionExtend?.call(
            line,
            _columnAt(line, _dxIntoLine(local)),
          );
        },
        child: Shortcuts(
          // `copySelection.ts` listens for `copy` on the zone node: the pane's
          // deleted code is selectable read-only content
          // (`line-delete-selectable`), so Ctrl/Cmd+C inside it copies the zone
          // selection. `Copy` (`editor.action.clipboardCopyAction`) is bound to
          // `CtrlCmd+C`; the two activators are that binding's Control and
          // Command halves. `Shortcuts` (unlike `CallbackShortcuts`) runs for
          // every focused descendant of the pane's editor focus node, which is
          // where the keystroke lands once the drag started inside the zone.
          shortcuts: <ShortcutActivator, Intent>{
            const SingleActivator(LogicalKeyboardKey.keyC, control: true):
                const _CopyZoneSelectionIntent(),
            const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
                const _CopyZoneSelectionIntent(),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _CopyZoneSelectionIntent:
                  CallbackAction<_CopyZoneSelectionIntent>(
                    onInvoke: (_) {
                      widget.onCopy?.call();
                      return null;
                    },
                  ),
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int line = 0; line < widget.zone.zone.lines.length; line++)
                  _line(line),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The pointer's position in this zone's coordinates.
  ///
  /// `PointerEvent.localPosition` cannot be used for that: a `Listener` is an
  /// event *route* target and Flutter fills its local position from the
  /// transform recorded when the route was built, which here is the zone
  /// container's layout transform (the zone content is painted at its slot
  /// offset by `EditorLinesViewport`), so the delivered local position is off by
  /// that offset. Mapping the event's global position through this box is the
  /// authoritative answer, and it is the same mapping the hit test used to route
  /// the event here.
  Offset _localOf(Offset globalPosition) {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      return renderObject.globalToLocal(globalPosition);
    }
    return Offset.zero;
  }

  /// The row the pointer at [localPosition] is over
  /// (`lineNumberOffset = Math.floor((y - top) / lineHeight)`).
  int _lineAt(Offset localPosition) {
    final double lineHeight = widget.zone.lineHeight;
    if (lineHeight <= 0) return 0;
    return (localPosition.dy / lineHeight).floor().clamp(
      0,
      widget.zone.zone.lines.length - 1,
    );
  }

  /// The x offset of [localPosition] from the line's content box, i.e. without
  /// the row's `padding: EdgeInsets.symmetric(horizontal: 2)`.
  double _dxIntoLine(Offset localPosition) => localPosition.dx - 2;

  /// The line text with the `char-delete` inner-change segments highlighted.
  TextSpan _deletedLineSpan(
    String line,
    List<({int startColumn, int endColumn})> segments,
    TextStyle style,
    Color removedText,
    ({int start, int end})? selection,
    Color selectionColor,
  ) {
    if (selection == null) {
      return TextSpan(
        style: style,
        children: _charDeleteSpans(line, segments, style, removedText),
      );
    }
    // A selection may start or end inside a `char-delete` run, so the line is
    // split on every boundary (segment edges *and* the selection edges) and each
    // piece gets the backgrounds that actually cover it: the `char-delete`
    // highlight and, over it, the selection tint — the browser paints the native
    // selection above the inline decoration the same way.
    final Set<int> boundaries = <int>{
      0,
      line.length,
      selection.start,
      selection.end,
    };
    for (final ({int startColumn, int endColumn}) segment in segments) {
      boundaries
        ..add(segment.startColumn.clamp(1, line.length + 1) - 1)
        ..add(segment.endColumn.clamp(1, line.length + 1) - 1);
    }
    final List<int> sorted = boundaries.toList()..sort();
    final List<InlineSpan> children = <InlineSpan>[];
    for (int i = 0; i < sorted.length - 1; i++) {
      final int from = sorted[i];
      final int to = sorted[i + 1];
      if (to <= from) continue;
      final bool isDeleted = _coveredBySegment(segments, from + 1, to + 1);
      final bool isSelected = from >= selection.start && to <= selection.end;
      final TextStyle? pieceStyle = isSelected
          ? style.copyWith(
              background: Paint()..color = selectionColor,
              color: isDeleted ? null : style.color,
            )
          : (isDeleted
                ? style.copyWith(background: Paint()..color = removedText)
                : null);
      children.add(TextSpan(text: line.substring(from, to), style: pieceStyle));
    }
    return TextSpan(style: style, children: children);
  }

  /// Whether `[startColumn, endColumn)` lies inside one of [segments].
  bool _coveredBySegment(
    List<({int startColumn, int endColumn})> segments,
    int startColumn,
    int endColumn,
  ) {
    for (final ({int startColumn, int endColumn}) segment in segments) {
      if (startColumn >= segment.startColumn &&
          endColumn <= segment.endColumn) {
        return true;
      }
    }
    return false;
  }

  /// The `char-delete` runs of a zone line with no selection over them.
  List<InlineSpan> _charDeleteSpans(
    String line,
    List<({int startColumn, int endColumn})> segments,
    TextStyle style,
    Color removedText,
  ) {
    final int lineLength = line.length;
    final List<TextSpan> children = <TextSpan>[];
    int cursor = 1;
    for (final ({int startColumn, int endColumn}) segment in segments) {
      final int start = segment.startColumn.clamp(cursor, lineLength + 1);
      final int end = segment.endColumn.clamp(start, lineLength + 1);
      if (start > cursor) {
        children.add(TextSpan(text: line.substring(cursor - 1, start - 1)));
      }
      if (end > start) {
        children.add(
          TextSpan(
            text: line.substring(start - 1, end - 1),
            style: style.copyWith(background: Paint()..color = removedText),
          ),
        );
      }
      cursor = end;
    }
    if (cursor <= lineLength) {
      children.add(TextSpan(text: line.substring(cursor - 1)));
    }
    return children;
  }
}

/// One inline deleted-code zone's margin (`.inline-deleted-margin-view-zone`).
///
/// The modified gutter shows the removal tint and optional `−` signs, but no
/// line numbers. The original numbers belong to the strip on its left.
class _DiffDeletedCodeZoneMargin extends StatelessWidget {
  const _DiffDeletedCodeZoneMargin({
    super.key,
    required this.zone,
    required this.textStyle,
    required this.theme,
    required this.renderIndicators,
  });

  final DiffDeletedCodeZone zone;
  final TextStyle textStyle;
  final SemiDiffTheme theme;
  final bool renderIndicators;

  @override
  Widget build(BuildContext context) {
    final TextStyle signStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.7),
      fontSize: diffSignFontSize,
    );
    return DecoratedBox(
      // `.monaco-editor .inline-deleted-margin-view-zone` =
      // `background-color: diffEditorGutter.removedLineBackground`
      // (falls back to `diffEditor.removedLineBackground`).
      decoration: BoxDecoration(color: theme.gutterRemoved),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int line = 0; line < zone.zone.lines.length; line++)
            SizedBox(
              height: zone.lineHeight,
              child: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: diffSignColumnWidth,
                  child: renderIndicators
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '−',
                            key: ValueKey<String>(
                              'diff-deleted-code-sign-${zone.zoneId}-$line',
                            ),
                            style: signStyle,
                            maxLines: 1,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The `lightbulb-glyph` of `inlineDiffDeletedCodeMargin.ts`
/// (`inline-deleted-margin-view-zone`).
///
/// 1:1: the margin's action node is
///
/// ```ts
/// this._diffActions.className =
///   ThemeIcon.asClassName(Codicon.lightBulb) + ' lightbulb-glyph';
/// this._diffActions.style.position = 'absolute';
/// this._diffActions.style.right = '0px';
/// this._diffActions.style.visibility = 'hidden';
/// this._diffActions.style.height = `${lineHeight}px`;
/// this._diffActions.style.lineHeight = `${lineHeight}px`;
/// ```
///
/// and `_updateLightBulbPosition` snaps its `top` to the rendered line the
/// pointer is over; the `mousedown` handler opens the action menu. The port
/// renders the glyph in the zone's margin lane only while [lineIndex] is
/// non-null (`visibility === true`); the glyph's rect — keyed
/// `diff-deleted-code-lightbulb-<zoneId>` — is the only part of the lane that
/// captures a tap (the lane itself is translucent so the editor still sees
/// clicks, `suppressMouseDown: false`).
class _DiffDeletedCodeLightbulb extends StatelessWidget {
  const _DiffDeletedCodeLightbulb({
    required this.zoneId,
    required this.lineIndex,
    required this.lineHeight,
    required this.color,
    required this.onPressed,
  });

  final String zoneId;

  /// `_updateLightBulbPosition`'s 0-based rendered line, or `null` while
  /// hidden.
  final int? lineIndex;
  final double lineHeight;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final int? line = lineIndex;
    if (line == null) return const SizedBox.shrink();
    return Stack(
      children: <Widget>[
        Positioned(
          // 1:1: `right: 0` and `top: lineNumberOffset * lineHeight`.
          right: 0,
          top: line * lineHeight,
          width: _deletedCodeLightbulbWidth,
          height: lineHeight,
          child: Semantics(
            button: true,
            label: 'Diff actions',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: ValueKey<String>('diff-deleted-code-lightbulb-$zoneId'),
                behavior: HitTestBehavior.opaque,
                onTap: onPressed,
                child: Center(
                  child: CodiconIcon.byName(
                    // `ThemeIcon.asClassName(Codicon.lightBulb)`.
                    'light-bulb',
                    size: math.min(16, lineHeight),
                    color: color,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// `inlineDiffDeletedCodeMargin.ts`'s `showContextMenu` action list, rendered
/// as an in-pane overlay.
///
/// The pane has no `IContextMenuService`, so the menu is a plain widget overlay
/// instead of a native context menu. Its labels and handlers are the same
/// `Action`s the upstream margin pushes (`diff.clipboard.copyDeletedContent`,
/// `diff.clipboard.copyDeletedLineContent`, `diff.inline.revertChange`), and
/// tapping an item closes the menu (`autoSelectItem: true` + the menu's
/// `onHide`).
class _DiffDeletedCodeActionsMenu extends StatelessWidget {
  const _DiffDeletedCodeActionsMenu({
    super.key,
    required this.actions,
    required this.textStyle,
    required this.foreground,
    required this.background,
    required this.border,
  });

  final List<({String key, String label, VoidCallback onPressed})> actions;
  final TextStyle textStyle;
  final Color foreground;
  final Color background;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final TextStyle labelStyle = textStyle.copyWith(
      fontSize: 12,
      color: foreground,
    );
    return Listener(
      // Opaque: taps inside the menu never reach the dismissal layer below it.
      behavior: HitTestBehavior.opaque,
      onPointerDown: (PointerDownEvent event) {},
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 8,
              offset: Offset(2, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: _deletedCodeMenuPadding,
          ),
          child: SizedBox(
            width: _deletedCodeMenuWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final ({String key, String label, VoidCallback onPressed})
                    action
                    in actions)
                  Semantics(
                    button: true,
                    label: action.label,
                    excludeSemantics: true,
                    onTap: action.onPressed,
                    child: GestureDetector(
                      key: ValueKey<String>(
                        'diff-deleted-code-action-${action.key}',
                      ),
                      behavior: HitTestBehavior.opaque,
                      onTap: action.onPressed,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Container(
                          height: _deletedCodeActionHeight,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            action.label,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pane margin: changed-line gutter tint, model line numbers and the
/// `+` / `−` signs, positioned with the editor's own `ViewLayout`.
class _DiffEditorGutter extends StatelessWidget {
  const _DiffEditorGutter({
    required this.scroll,
    required this.viewModel,
    required this.zones,
    required this.metrics,
    required this.textStyle,
    required this.theme,
    required this.projection,
    required this.renderIndicators,
    required this.side,
    required this.lineNumbersMode,
    this.lineNumberRenderFn,
    required this.finalModelLineNumber,
    this.cursorLine,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalLineIsEmpty = false,
  });

  final EditorScrollState scroll;
  final ViewModel viewModel;
  final ViewZoneController zones;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final SemiDiffTheme theme;
  final DiffEditorProjection projection;
  final bool renderIndicators;
  final String side;
  final MonacoLineNumbers lineNumbersMode;
  final LineNumberRenderFn? lineNumberRenderFn;
  final int finalModelLineNumber;
  final int? cursorLine;

  /// `editor.renderFinalNewline` of the inner editor: `off` hides the final
  /// line's number when it is empty, `dimmed` dims it
  /// (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the pane's final model line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalLineIsEmpty;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: scroll,
      builder: (BuildContext context, Widget? child) {
        return CustomPaint(
          key: ValueKey<String>('diff-gutter-$side'),
          painter: DiffEditorGutterPainter(
            metrics: metrics,
            scrollTop: scroll.scrollTop,
            viewModel: viewModel,
            zones: zones,
            signLines: projection.signLines,
            isOriginal: side == 'original',
            renderIndicators: renderIndicators,
            theme: theme,
            textStyle: textStyle,
            lineNumbersMode: lineNumbersMode,
            lineNumberRenderFn: lineNumberRenderFn,
            cursorLine: cursorLine,
            finalModelLineNumber: finalModelLineNumber,
            renderFinalNewline: renderFinalNewline,
            finalLineIsEmpty: finalLineIsEmpty,
          ),
        );
      },
    );
  }
}

/// The inline layout's **original line-number strip**.
///
/// 1:1: `diffEditorWidget.ts:172-180` (the inline layout branch):
///
/// ```ts
/// const shouldHideOriginalLineNumbers = this._options.inlineViewHideOriginalLineNumbers.read(reader);
/// originalLeft = gutterWidth;
/// if (shouldHideOriginalLineNumbers) {
///   originalWidth = 0;
/// } else {
///   originalWidth = Math.max(5, this._editors.originalObs.layoutInfoDecorationsLeft.read(reader));
/// }
/// modifiedLeft = gutterWidth + originalWidth;
/// ```
///
/// Upstream keeps the original editor alive in the inline layout as a narrow
/// column (`lineNumbersLeft + lineNumbersWidth`, i.e. its line-number gutter)
/// that sits *before* the modified editor: the original numbers of unchanged
/// lines are printed there and the deleted-code view zones' `marginDomNode`
/// covers the modified gutter on their rows. The port's inline pane renders
/// only the modified model, so this widget paints the same narrow column from
/// the modified pane's own `ViewModel` / `ViewZoneController`:
///
///   * a visible modified row shows its paired original line number (or an
///     empty cell when the change inserted a line);
///   * a deleted-code zone row is not part of the modified view model; its
///     original number is rendered in this column by the zone overlay;
///   * the original editor's `editor.lineNumbers` mode, colours and gutter
///     width (`setHiddenAreas` hides the same rows the modified pane hides).
///
/// Not built when `inlineViewHideOriginalLineNumbers` is true
/// (`hideOriginalLineNumbers || compactMode`) — upstream lays the original
/// editor out with `originalWidth = 0` then.
class DiffInlineOriginalLineNumberStrip extends StatelessWidget {
  const DiffInlineOriginalLineNumberStrip({
    super.key,
    required this.scroll,
    required this.viewModel,
    required this.zones,
    required this.metrics,
    required this.textStyle,
    required this.theme,
    required this.gutterWidth,
    required this.originalLineNumbers,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.cursorLine,
    this.finalOriginalLineNumber = 1,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalOriginalLineIsEmpty = false,
  });

  final EditorScrollState scroll;
  final ViewModel viewModel;
  final ViewZoneController zones;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final SemiDiffTheme theme;
  final double gutterWidth;

  /// Modified model line → original line number for unchanged rows. The view
  /// model omits rows hidden by collapsed unchanged regions.
  final Map<int, int?> originalLineNumbers;

  /// `editor.lineNumbers` of the original editor (the diff sub-editor
  /// inherits the base editor option).
  final MonacoLineNumbers lineNumbersMode;
  final LineNumberRenderFn? lineNumberRenderFn;
  final int? cursorLine;
  final int finalOriginalLineNumber;

  /// `editor.renderFinalNewline` of the original editor.
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the original model's final line is empty
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalOriginalLineIsEmpty;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[scroll, zones]),
      builder: (BuildContext context, Widget? child) {
        return CustomPaint(
          key: const ValueKey<String>('diff-inline-original-strip'),
          painter: DiffInlineOriginalLineNumberStripPainter(
            metrics: metrics,
            scrollTop: scroll.scrollTop,
            viewModel: viewModel,
            zones: zones,
            gutterWidth: gutterWidth,
            originalLineNumbers: originalLineNumbers,
            theme: theme,
            textStyle: textStyle,
            lineNumbersMode: lineNumbersMode,
            lineNumberRenderFn: lineNumberRenderFn,
            cursorLine: cursorLine,
            finalOriginalLineNumber: finalOriginalLineNumber,
            renderFinalNewline: renderFinalNewline,
            finalOriginalLineIsEmpty: finalOriginalLineIsEmpty,
          ),
        );
      },
    );
  }
}

class DiffInlineOriginalLineNumberStripPainter extends CustomPainter {
  DiffInlineOriginalLineNumberStripPainter({
    required this.metrics,
    required this.scrollTop,
    required this.viewModel,
    required this.zones,
    required this.gutterWidth,
    required this.originalLineNumbers,
    required this.theme,
    required this.textStyle,
    required this.lineNumbersMode,
    this.lineNumberRenderFn,
    required this.cursorLine,
    required this.finalOriginalLineNumber,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalOriginalLineIsEmpty = false,
  }) : zoneRevision = zones.revision;

  final EditorLineMetrics metrics;
  final double scrollTop;
  final ViewModel viewModel;
  final ViewZoneController zones;
  final int zoneRevision;
  final double gutterWidth;
  final Map<int, int?> originalLineNumbers;
  final SemiDiffTheme theme;
  final TextStyle textStyle;
  final MonacoLineNumbers lineNumbersMode;
  final LineNumberRenderFn? lineNumberRenderFn;
  final int? cursorLine;
  final int finalOriginalLineNumber;

  /// `editor.renderFinalNewline` of the original editor: `off` hides the final
  /// original line when it is empty, `dimmed` dims it (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the original model's final line is empty
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalOriginalLineIsEmpty;

  /// The text runs painted by the last [paint] call (see [GutterPaintedText]).
  List<GutterPaintedText> lastPaintedTexts = const <GutterPaintedText>[];

  /// The original label painted for a modified model line (empty when the row
  /// is an insertion, a deleted-code zone row or hidden).
  String labelForModifiedLine(int modifiedLine) {
    final int? original = originalLineNumbers[modifiedLine];
    if (original == null) return '';
    return lineNumberLabel(
      mode: lineNumbersMode,
      modelLineNumber: original,
      cursorModelLineNumber: cursorLine ?? 1,
      finalModelLineNumber: finalOriginalLineNumber,
      renderFinalNewline: renderFinalNewline,
      finalLineIsEmpty: finalOriginalLineIsEmpty,
      renderFn: lineNumberRenderFn,
    );
  }

  /// Whether [originalLine] carries `dimmed-line-number`
  /// (`lineNumbers.ts:191-193`).
  bool isDimmedFinalLine(int originalLine) =>
      renderFinalNewline == MonacoRenderFinalNewline.dimmed &&
      originalLine == finalOriginalLineNumber &&
      finalOriginalLineIsEmpty;

  /// Upstream `LineNumbersOverlay.prepareRender` (`lineNumbers.ts:195-197`)
  /// marks the cursor line with `.active-line-number` in every rendered mode
  /// (`lineNumbers.css:31-33`: `editorLineNumber.activeForeground`); `off`
  /// renders nothing (`lineNumbers.ts:148-151`). The dimmed terminal line's
  /// rule (`lineNumbers.ts:224-226`) wins over the active rule
  /// (`lineNumbers.css:30-33`, equal specificity, later in the stylesheet).
  Color numberColorForOriginalLine(int originalLine) {
    final Color base =
        lineNumbersMode != MonacoLineNumbers.off &&
            cursorLine != null &&
            originalLine == cursorLine
        ? theme.lineNumberActiveForeground
        : theme.lineNumberForeground;
    if (isDimmedFinalLine(originalLine)) {
      return theme.lineNumberDimmedForeground ?? base;
    }
    return base;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ViewLayout layout = ViewLayout.compute(
      metrics: metrics,
      viewModel: viewModel,
      scrollTop: scrollTop,
      viewportHeight: size.height,
      viewZoneController: zones,
    );
    final ({int startLineNumber, int endLineNumber}) range =
        layout.visibleRowRange;
    final TextStyle baseStyle = textStyle.copyWith(fontSize: metrics.fontSize);
    final List<GutterPaintedText> painted = <GutterPaintedText>[];

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      final int modelLine = viewModel.getLine(row).modelLineNumber;
      if (row > 1 && viewModel.getLine(row - 1).modelLineNumber == modelLine) {
        continue;
      }
      final double top = layout.lineTop(row) - scrollTop;
      final double rowHeight = layout.lineHeightFor(row);
      final int? original = originalLineNumbers[modelLine];
      if (original == null) continue;
      final String label = labelForModifiedLine(modelLine);
      if (label.isNotEmpty) {
        final Color color = numberColorForOriginalLine(original);
        final TextPainter number = TextPainter(
          text: TextSpan(
            text: label,
            style: baseStyle.copyWith(color: color),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final Offset offset = Offset(
          size.width - number.width,
          top + (rowHeight - number.height) / 2,
        );
        number.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: label,
            color: color,
            fontSize: baseStyle.fontSize ?? metrics.fontSize,
            offset: offset,
            isSign: false,
            modelLine: original,
          ),
        );
        number.dispose();
      }
    }
    lastPaintedTexts = painted;
  }

  @override
  bool shouldRepaint(DiffInlineOriginalLineNumberStripPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.viewModel != viewModel ||
      oldDelegate.zoneRevision != zoneRevision ||
      oldDelegate.gutterWidth != gutterWidth ||
      oldDelegate.originalLineNumbers != originalLineNumbers ||
      oldDelegate.lineNumbersMode != lineNumbersMode ||
      !identical(oldDelegate.lineNumberRenderFn, lineNumberRenderFn) ||
      oldDelegate.cursorLine != cursorLine ||
      oldDelegate.finalOriginalLineNumber != finalOriginalLineNumber ||
      oldDelegate.renderFinalNewline != renderFinalNewline ||
      oldDelegate.finalOriginalLineIsEmpty != finalOriginalLineIsEmpty ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;
}

/// One text run painted by a gutter painter in the last [paint] call: the
/// gutter records what it actually drew, so tests can assert the painted
/// labels and `+` / `−` indicators without scraping the canvas.
class GutterPaintedText {
  const GutterPaintedText({
    required this.text,
    required this.color,
    required this.fontSize,
    required this.offset,
    required this.isSign,
    required this.modelLine,
  });

  final String text;
  final Color color;
  final double fontSize;
  final Offset offset;

  /// `true` for the diff indicator (`+` / `−`), `false` for a line number.
  final bool isSign;

  /// The model line the run was drawn for.
  final int modelLine;
}

class DiffEditorGutterPainter extends CustomPainter {
  DiffEditorGutterPainter({
    required this.metrics,
    required this.scrollTop,
    required this.viewModel,
    required this.zones,
    required this.signLines,
    required this.isOriginal,
    required this.renderIndicators,
    required this.theme,
    required this.textStyle,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.cursorLine,
    this.finalModelLineNumber = 1,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalLineIsEmpty = false,
  }) : zoneRevision = zones.revision;

  final EditorLineMetrics metrics;
  final double scrollTop;
  final ViewModel viewModel;
  final ViewZoneController zones;

  /// A snapshot of `zones.revision` at construction time: the widget passes
  /// the same controller instance every frame, so [shouldRepaint] compares
  /// this captured value instead of the live (and therefore identical)
  /// `oldDelegate.zones.revision`.
  final int zoneRevision;

  /// `editor.lineNumbers` of the inner editor: `off/on/relative/interval`
  /// (`LineNumbersOverlay._getLineRenderLineNumber`, `lineNumbers.ts:111-145`).
  /// The diff editor does not override it on its sub-editors
  /// (`diffEditorEditors.ts:180-210`), so the gutter follows the same four
  /// modes as the ordinary editor gutter.
  final MonacoLineNumbers lineNumbersMode;

  /// `lineNumbers.renderFn` for `MonacoLineNumbers.custom` (`lineNumbers.ts:109-112`).
  final LineNumberRenderFn? lineNumberRenderFn;

  /// Model line of the inner editor's primary cursor (relative mode measures
  /// from it; interval mode always shows it).
  final int? cursorLine;

  /// Last model line of the inner editor's document (interval mode shows it).
  final int finalModelLineNumber;

  /// `editor.renderFinalNewline` of the inner editor (`editorOptions.ts:
  /// 6750-6754`): `off` clears the final line's number when it is empty,
  /// `dimmed` adds `dimmed-line-number` (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the final model line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalLineIsEmpty;

  /// The label painted for [modelLineNumber] under the current mode/state
  /// (`LineNumbersOverlay._getLineRenderLineNumber` + the `renderFinalNewline`
  /// override in `prepareRender`); `''` when the mode hides the line. Exposed
  /// so tests can assert rendered labels without scraping the canvas.
  String labelForModelLine(int modelLineNumber) => lineNumberLabel(
    mode: lineNumbersMode,
    modelLineNumber: modelLineNumber,
    cursorModelLineNumber: cursorLine ?? 1,
    finalModelLineNumber: finalModelLineNumber,
    renderFinalNewline: renderFinalNewline,
    finalLineIsEmpty: finalLineIsEmpty,
    renderFn: lineNumberRenderFn,
  );

  /// Whether [modelLineNumber] carries `dimmed-line-number`
  /// (`lineNumbers.ts:191-193`).
  bool isDimmedFinalLine(int modelLineNumber) =>
      renderFinalNewline == MonacoRenderFinalNewline.dimmed &&
      modelLineNumber == finalModelLineNumber &&
      finalLineIsEmpty;

  /// The colour of the number painted for [modelLineNumber]:
  /// `editorLineNumber.foreground`, and `editorLineNumber.activeForeground` on
  /// the cursor line in every rendered mode
  /// (`.line-numbers.active-line-number`, `lineNumbers.css:31-33`;
  /// `lineNumbers.ts:195-197` adds the class for `on`, `relative` and
  /// `interval`, `off` renders nothing at `lineNumbers.ts:148-151`).
  ///
  /// The dimmed terminal line's rule (`.line-numbers.dimmed-line-number`,
  /// `lineNumbers.ts:224-226`) is emitted after the static active rule with
  /// equal specificity, so it wins even with the cursor on that line.
  /// [SemiDiffTheme.lineNumberDimmedForeground] is null for themes carrying no
  /// dimmed/foreground keys; the normal colour is kept then.
  Color numberColorForModelLine(int modelLineNumber) {
    final Color base =
        lineNumbersMode != MonacoLineNumbers.off &&
            cursorLine != null &&
            modelLineNumber == cursorLine
        ? theme.lineNumberActiveForeground
        : theme.lineNumberForeground;
    if (isDimmedFinalLine(modelLineNumber)) {
      return theme.lineNumberDimmedForeground ?? base;
    }
    return base;
  }

  /// Changed model lines for this side (`diffEditorDecorations.ts` lines).
  final Set<int> signLines;
  final bool isOriginal;
  final bool renderIndicators;
  final SemiDiffTheme theme;
  final TextStyle textStyle;

  /// The text runs painted by the last [paint] call, in paint order (numbers
  /// first then the `+` / `−` indicator for each visible changed line).
  List<GutterPaintedText> lastPaintedTexts = const <GutterPaintedText>[];

  @override
  void paint(Canvas canvas, Size size) {
    final ViewLayout layout = ViewLayout.compute(
      metrics: metrics,
      viewModel: viewModel,
      scrollTop: scrollTop,
      viewportHeight: size.height,
      viewZoneController: zones,
    );
    final ({int startLineNumber, int endLineNumber}) range =
        layout.visibleRowRange;
    final TextStyle baseNumberStyle = textStyle.copyWith(fontSize: metrics.fontSize);
    final TextStyle signStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.7),
      fontSize: diffSignFontSize,
    );
    final Paint fill = Paint();
    final List<GutterPaintedText> painted = <GutterPaintedText>[];

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      final int modelLine = viewModel.getLine(row).modelLineNumber;
      // Wrapped continuation rows do not repeat the number.
      if (row > 1 && viewModel.getLine(row - 1).modelLineNumber == modelLine) {
        continue;
      }
      final double top = layout.lineTop(row) - scrollTop;
      final double rowHeight = layout.lineHeightFor(row);
      final bool changed = signLines.contains(modelLine);
      if (changed) {
        fill.color = isOriginal ? theme.gutterRemoved : theme.gutterInserted;
        canvas.drawRect(Rect.fromLTWH(0, top, size.width, rowHeight), fill);
      }

      final String label = labelForModelLine(modelLine);
      if (label.isNotEmpty) {
        final Color color = numberColorForModelLine(modelLine);
        final TextPainter number = TextPainter(
          text: TextSpan(
            text: label,
            style: baseNumberStyle.copyWith(color: color),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final Offset offset = Offset(
          size.width - diffSignColumnWidth - number.width,
          top + (rowHeight - number.height) / 2,
        );
        number.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: label,
            color: color,
            fontSize: baseNumberStyle.fontSize ?? metrics.fontSize,
            offset: offset,
            isSign: false,
            modelLine: modelLine,
          ),
        );
        number.dispose();
      }

      if (renderIndicators && changed) {
        final String signText = isOriginal ? '−' : '+';
        final TextStyle style = signStyle;
        final TextPainter sign = TextPainter(
          text: TextSpan(text: signText, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final Offset offset = Offset(
          size.width - diffSignColumnWidth,
          top + (rowHeight - sign.height) / 2,
        );
        sign.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: signText,
            color: style.color ?? const Color(0x00000000),
            fontSize: diffSignFontSize,
            offset: offset,
            isSign: true,
            modelLine: modelLine,
          ),
        );
        sign.dispose();
      }
    }
    lastPaintedTexts = painted;
  }

  @override
  bool shouldRepaint(DiffEditorGutterPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.viewModel != viewModel ||
      // `ViewZoneController` is a `ChangeNotifier`: the painter cannot compare
      // a revision counter (the widget passes the same instance each frame, so
      // an old/new comparison never changes), and the zone list's content
      // comparison is the closest proxy for "the layout changed" (spacer/band/
      // moved-block zones shift line tops). The widget's `ListenableBuilder`
      // rebuilds on zone- and layout-controller notifications.
      oldDelegate.zoneRevision != zoneRevision ||
      oldDelegate.signLines.length != signLines.length ||
      !_sameSet(oldDelegate.signLines, signLines) ||
      oldDelegate.lineNumbersMode != lineNumbersMode ||
      !identical(oldDelegate.lineNumberRenderFn, lineNumberRenderFn) ||
      oldDelegate.cursorLine != cursorLine ||
      oldDelegate.finalModelLineNumber != finalModelLineNumber ||
      oldDelegate.renderFinalNewline != renderFinalNewline ||
      oldDelegate.finalLineIsEmpty != finalLineIsEmpty ||
      oldDelegate.isOriginal != isOriginal ||
      oldDelegate.renderIndicators != renderIndicators ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;

  static bool _sameSet(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);
}

/// The `diagonal-fill` placeholder that fills an alignment spacer zone.
///
/// 1:1: `createFakeLinesDiv()` returns a div with class `diagonal-fill`; the rule
/// (`style.css:445`) paints `diffEditor.diagonalFill` stripes.
class _DiffSpacerPlaceholder extends StatelessWidget {
  const _DiffSpacerPlaceholder({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _DiagonalFillPainter(color),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Width of the `Compare` action label, used to keep the caption from running
/// into it (upstream's action bar lays the two labels out side by side).
///
/// The action label uses the same `font-size: 11px; padding: 3px` rule as the
/// caption (`.monaco-action-bar .action-label`), so the width is measured with
/// the caption's own style.
double _movedBlockCompareActionWidth(TextStyle textStyle) {
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: movedBlockCompareActionLabel,
      style: textStyle.copyWith(fontSize: _DiffMovedBlockCaption.fontSize),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final double width = painter.width + _DiffMovedBlockCaption.labelPadding * 2;
  painter.dispose();
  return width;
}

/// The `Compare` action of a `MovedBlockOverlayWidget`
/// (`movedBlocksLinesFeature.ts:360-378`), rendered as an action-bar label.
///
/// ```ts
/// const actionCompare = this._register(new Action(
///   '',
///   'Compare',
///   ThemeIcon.asClassName(Codicon.compareChanges),
///   true,                       // checked-capable
///   () => {
///     this._editor.focus();
///     this._diffModel.movedTextToCompare.set(
///       this._diffModel.movedTextToCompare.get() === _move ? undefined : this._move,
///       undefined,
///     );
///   },
/// ));
/// this._register(autorun(reader => {
///   const isActive = this._diffModel.movedTextToCompare.read(reader) === _move;
///   actionCompare.checked = isActive;
/// }));
/// actionBar.push(actionCompare, { icon: false, label: true });
/// ```
///
/// `{ icon: false, label: true }` means the codicon is **not** rendered — the
/// action bar shows the bare `Compare` label — and `highlightToggledItems: true`
/// on the action bar makes a checked action paint
/// `actionBar.toggledBackground` behind the label (`actionWidget.css`).
class _DiffMovedBlockCompareAction extends StatelessWidget {
  const _DiffMovedBlockCompareAction({
    super.key,
    required this.move,
    required this.checked,
    required this.textStyle,
    required this.foreground,
    required this.checkedBackground,
    required this.onPressed,
  });

  /// The moved block this action belongs to (`MovedBlockOverlayWidget._move`).
  final MovedText move;

  /// `actionCompare.checked = movedTextToCompare === _move`.
  final bool checked;

  final TextStyle textStyle;
  final Color foreground;

  /// `actionBar.toggledBackground`.
  final Color checkedBackground;

  /// The action's `run()`; the diff widget owns the state and applies the
  /// upstream toggle.
  final void Function(MovedText move) onPressed;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = textStyle.copyWith(
      fontSize: _DiffMovedBlockCaption.fontSize,
      color: foreground,
    );
    return Center(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // `.actions-container.highlight-toggled .action-label.checked {
          //    background: var(--vscode-actionBar-toggledBackground) !important; }`
          onTap: () => onPressed(move),
          child: Container(
            padding: const EdgeInsets.all(_DiffMovedBlockCaption.labelPadding),
            color: checked ? checkedBackground : null,
            child: Text(
              movedBlockCompareActionLabel,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}

/// The `MovedBlockOverlayWidget` caption inside an 18 px moved-block zone.
///
/// 1:1: `movedBlocksLinesFeature.ts:297-330` builds
///
/// ```ts
/// h('div.diff-moved-code-block', { style: { marginRight: '4px' } }, [
///   h('div.text-content@textContent'),
///   h('div.action-bar@actionBar'),
/// ])
/// ```
///
/// inside a `div.diff-hidden-lines-widget` root, applies
/// `paddingRight: layoutInfo.verticalScrollbarWidth`, and pushes the caption
/// `Action('', text, '', false)` into the action bar with `{ icon: false,
/// label: true }` — i.e. the caption is a plain action-bar label.
///
/// Colours/layout come from `style.css`:
///
/// ```css
/// .monaco-diff-editor .diff-moved-code-block {
///   display: flex; justify-content: flex-end; margin-top: -4px;
/// }
/// .monaco-action-bar .action-label { font-size: 11px; padding: 3px; }
/// ```
///
/// There is **no** background rule for `.diff-moved-code-block` (the ancestor
/// `.diff-hidden-lines-widget` only sets `width: 100%`), so the caption paints no
/// background and inherits `.monaco-editor`'s `color:
/// var(--vscode-editor-foreground)` — the pane's `colors.foreground`. Neither
/// `peekViewResult.*` nor `diffEditor.unchangedRegion*` participates.
///
/// Documented deviations (cosmetic only):
///  * upstream's `margin-top: -4px` lifts the label out of the 18 px band; the
///    port centres it vertically in the band instead, which lands the 11 px label
///    in the same place without a negative offset (a negative offset inside a
///    clipped zone would cut the glyphs).
///  * `paddingRight` is `layoutInfo.verticalScrollbarWidth`, which upstream
///    takes from `editor.scrollbar.verticalScrollbarSize` (default 14,
///    `editorOptions.ts` `EditorLayoutInfoComputer` — independent of the
///    visibility setting). The pane's overlay scrollbar now uses the same
///    configured thickness, so the caption clears it exactly.
class _DiffMovedBlockCaption extends StatelessWidget {
  const _DiffMovedBlockCaption({
    super.key,
    required this.text,
    required this.textStyle,
    required this.foreground,
    required this.verticalScrollbarWidth,
    this.trailingWidth = 0,
  });

  final String text;
  final TextStyle textStyle;
  final Color foreground;

  /// `layoutInfo.verticalScrollbarWidth` (`editor.scrollbar.verticalScrollbarSize`).
  final double verticalScrollbarWidth;

  /// Width reserved on the right for the `Compare` action that upstream pushes
  /// into the same action bar after the caption.
  final double trailingWidth;

  /// `.monaco-action-bar .action-label { font-size: 11px; padding: 3px; }`.
  static const double fontSize = 11;
  static const double labelPadding = 3;

  /// `style: { marginRight: '4px' }`.
  static const double marginRight = 4;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Padding(
        // `applyStyle(this._nodes.root, { paddingRight: verticalScrollbarWidth })`.
        padding: EdgeInsets.only(
          right: verticalScrollbarWidth + trailingWidth,
        ),
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            // `.monaco-action-bar .action-label { padding: 3px; }` plus the
            // `.diff-moved-code-block { margin-right: 4px }` on the wrapper.
            padding: const EdgeInsets.fromLTRB(
              labelPadding,
              labelPadding,
              labelPadding + marginRight,
              labelPadding,
            ),
            child: Text(
              text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: textStyle.copyWith(fontSize: fontSize, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the moved-block block decorations (`movedOriginal` / `movedModified`).
///
/// 1:1: `viewParts/blockDecorations/blockDecorations.ts` `render`:
///
/// ```ts
/// top = ctx.getVerticalOffsetForLineNumber(decoration.range.startLineNumber, true);
/// bottom = decoration.range.isEmpty() && !decoration.options.blockDoesNotCollapse
///   ? ctx.getVerticalOffsetForLineNumber(decoration.range.startLineNumber, false)
///   : ctx.getVerticalOffsetAfterLineNumber(decoration.range.endLineNumber, true);
/// const [paddingTop, paddingRight, paddingBottom, paddingLeft] = blockPadding;
/// block.setLeft(this.contentLeft - paddingLeft);
/// block.setWidth(this.contentWidth + paddingLeft + paddingRight);
/// block.setTop(top - ctx.scrollTop - paddingTop);
/// block.setHeight(bottom - top + paddingTop + paddingBottom);
/// ```
///
/// plus `blockDecorations.css` (`.blockDecorations-block { position: absolute;
/// box-sizing: border-box; }`) and the `style.css` moved rules
/// (`border: 2px solid var(--vscode-diffEditor-move-border)` / `.currentMove` →
/// `--vscode-diffEditor-moveActive-border`).
///
/// `box-sizing: border-box` means the 2px border is drawn *inside* the rectangle,
/// which is what [Canvas.drawRect] with a `strokeWidth` of 2 and a half-pixel
/// inset does.
class _MovedBlockOutlinePainter extends CustomPainter {
  _MovedBlockOutlinePainter({
    required this.blocks,
    required this.layout,
    required this.viewModel,
    required this.scrollTop,
    required this.viewportWidth,
    required this.contentLeft,
    required this.contentWidth,
    required this.activeMove,
    required this.borderColor,
    required this.activeBorderColor,
  });

  final List<MovedBlockDecoration> blocks;
  final ViewLayout layout;
  final ViewModel viewModel;
  final double scrollTop;
  final double viewportWidth;
  final double contentLeft;
  final double contentWidth;
  final MovedText? activeMove;

  /// `diffEditor.move.border` (`#8b8b8b9c`).
  final Color borderColor;

  /// `diffEditor.moveActive.border` (`#FFA500`), the `.currentMove` outline.
  final Color activeBorderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()..style = PaintingStyle.stroke;
    for (final MovedBlockDecoration block in blocks) {
      final LineRange range = block.range;
      if (range.isEmpty) continue;
      final int startView = viewModel.modelToViewLine(range.startLineNumber);
      final int endView = viewModel.modelToViewLine(
        range.endLineNumberExclusive - 1,
      );
      if (startView <= 0 || endView <= 0) continue;
      // `BlockDecorations.render` geometry; the model line is mapped to its view
      // line first because the port's `ViewLayout` is view-space.
      final Rect? rect = block.rect(
        lineTop: (int modelLine) =>
            layout.lineTop(viewModel.modelToViewLine(modelLine)),
        lineBottom: (int modelLine) => layout.lineBottomIncludingAdjacentZone(
          viewModel.modelToViewLine(modelLine),
        ),
        scrollTop: scrollTop,
        contentLeft: contentLeft,
        contentWidth: contentWidth,
      );
      if (rect == null) continue;
      final bool active = activeMove != null && block.move == activeMove;
      stroke
        ..color = movedBlockOutlineColor(
          active: active,
          moveBorder: borderColor,
          moveActiveBorder: activeBorderColor,
        )
        ..strokeWidth = movedBlockBorderWidth;
      // `box-sizing: border-box`: inset by half the stroke so the 2px border
      // stays inside the rectangle.
      canvas.drawRect(rect.deflate(movedBlockBorderWidth / 2), stroke);
    }
  }

  @override
  bool shouldRepaint(_MovedBlockOutlinePainter oldDelegate) =>
      oldDelegate.blocks != blocks ||
      oldDelegate.layout != layout ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.viewportWidth != viewportWidth ||
      oldDelegate.contentLeft != contentLeft ||
      oldDelegate.contentWidth != contentWidth ||
      oldDelegate.activeMove != activeMove ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.activeBorderColor != activeBorderColor;
}

class _DiagonalFillPainter extends CustomPainter {
  const _DiagonalFillPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const double step = 6;
    for (double x = -size.height; x < size.width; x += step) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stroke,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DiagonalFillPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Vertical + horizontal scrollbars for one pane (same geometry as the inline
/// pane's, layered above the margin and content).
class _DiffPaneScrollbars extends StatelessWidget {
  const _DiffPaneScrollbars({
    required this.scroll,
    required this.colors,
    required this.gutterWidth,
    required this.side,
    required this.verticalVisible,
    required this.horizontalVisible,
    required this.onInteractionChanged,
    required this.scrollByPage,
    required this.verticalHasArrows,
    required this.horizontalHasArrows,
    required this.arrowSize,
    required this.arrowScrollStep,
    required this.thumbActiveColor,
    required this.verticalThickness,
    required this.verticalSliderThickness,
    required this.horizontalThickness,
    required this.horizontalSliderThickness,
    required this.reserveVerticalTrack,
  });

  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double gutterWidth;
  final String side;

  /// Effective per-axis visibility: `auto` shows while revealed by
  /// hover/scroll; `visible` always; `hidden` never.
  final bool verticalVisible;
  final bool horizontalVisible;
  final ValueChanged<bool> onInteractionChanged;
  final bool scrollByPage;
  final bool verticalHasArrows;
  final bool horizontalHasArrows;
  final double arrowSize;
  final double arrowScrollStep;

  /// Dragged-thumb colour override; `null` resolves from [colors] (see
  /// [DiffEditorPane.thumbActiveColor]).
  final Color? thumbActiveColor;

  /// Track thickness (`editor.scrollbar.verticalScrollbarSize` /
  /// `.horizontalScrollbarSize`).
  final double verticalThickness;
  final double horizontalThickness;

  /// Slider cross-axis size (`editor.scrollbar.verticalSliderSize` /
  /// `.horizontalSliderSize`); `null` falls back to the track thickness.
  final double? verticalSliderThickness;
  final double? horizontalSliderThickness;

  /// Whether the horizontal track yields its right end to the vertical
  /// scrollbar stripe (upstream `oppositeScrollbarSize`: 0 only when the
  /// vertical visibility is `hidden`).
  final bool reserveVerticalTrack;

  @override
  Widget build(BuildContext context) {
    final bool showVertical = scroll.canScrollVertically;
    final bool showHorizontal = scroll.canScrollHorizontally;
    // 1:1: `.monaco-scrollable-element > .scrollbar > .slider` / `:hover` /
    // `.active` take `scrollbarSlider.background` / `.hoverBackground` /
    // `.activeBackground` (`base/browser/ui/scrollbar/media/scrollbars.css:71-81`);
    // the inner editors inherit the diff editor's palette, resolved the same
    // way as `MonacoEditorView`.
    final Color thumb =
        colors.scrollbarSlider ??
        colors.foreground.withValues(alpha: 0.32);
    final Color thumbHover =
        colors.scrollbarSliderHover ??
        colors.foreground.withValues(alpha: 0.62);
    final Color thumbActive =
        thumbActiveColor ?? colors.scrollbarSliderActive ?? thumbHover;
    // 1:1: `ScrollbarArrow` arrows are `.scra` codicons that inherit the
    // editor's foreground (`--vscode-editor-foreground`), not the slider's
    // `scrollbarSlider.*` colour (see `EditorScrollbar.arrowColor`).
    final Color arrow = colors.foreground;

    return Stack(
      children: <Widget>[
        if (showVertical)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: verticalThickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-vertical-scrollbar-$side'),
              axis: Axis.vertical,
              scrollOffset: scroll.scrollTop,
              maxScrollOffset: scroll.maxScrollTop,
              thumbFraction: scroll.contentHeight <= 0
                  ? 1
                  : scroll.viewportHeight / scroll.contentHeight,
              visible: verticalVisible,
              onInteractionChanged: onInteractionChanged,
              scrollByPage: scrollByPage,
              thickness: verticalThickness,
              sliderThickness: verticalSliderThickness,
              hasArrows: verticalHasArrows,
              arrowSize: arrowSize,
              arrowScrollStep: arrowScrollStep,
              pageSize: scroll.viewportHeight,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              thumbActiveColor: thumbActive,
              arrowColor: arrow,
              // 1:1: `scrollbar.background` (`miscColors.ts:68-70`,
              // `scrollbars.css:67-69`) — the diff panes' scrollbars are
              // regular `EditorScrollbar`s with the same theme colour as the
              // outer editor's (`EditorScrollbar.trackColor`).
              trackColor: colors.scrollbarBackground,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(top: target),
            ),
          ),
        if (showHorizontal)
          Positioned(
            left: gutterWidth,
            right: reserveVerticalTrack ? verticalThickness : 0,
            bottom: 0,
            height: horizontalThickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-horizontal-scrollbar-$side'),
              axis: Axis.horizontal,
              scrollOffset: scroll.scrollLeft,
              maxScrollOffset: scroll.maxScrollLeft,
              thumbFraction: scroll.contentWidth <= 0
                  ? 1
                  : scroll.viewportWidth / scroll.contentWidth,
              visible: horizontalVisible,
              onInteractionChanged: onInteractionChanged,
              scrollByPage: scrollByPage,
              thickness: horizontalThickness,
              sliderThickness: horizontalSliderThickness,
              hasArrows: horizontalHasArrows,
              arrowSize: arrowSize,
              arrowScrollStep: arrowScrollStep,
              pageSize: scroll.viewportWidth,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              thumbActiveColor: thumbActive,
              arrowColor: arrow,
              trackColor: colors.scrollbarBackground,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(left: target),
            ),
          ),
      ],
    );
  }
}

/// Line-height-aware helper used by the widget when it needs the px offset of a
/// model line for navigation (upstream `revealRangeInCenter`).
double diffScrollOffsetForModelLine({
  required ViewModel viewModel,
  required EditorLineMetrics metrics,
  required ViewZoneController zones,
  required int modelLineNumber,
  required double viewportHeight,
  required double lineHeight,
}) {
  final int viewLine = viewModel.modelToViewLine(modelLineNumber);
  if (viewLine <= 0) return 0;
  final ViewLayout layout = ViewLayout.compute(
    metrics: metrics,
    viewModel: viewModel,
    scrollTop: 0,
    viewportHeight: viewportHeight,
    viewZoneController: zones,
  );
  final double top = layout.lineTop(viewLine);
  return math.max(0, top - (viewportHeight - lineHeight) / 2);
}

/// Kept for the widget's mouse cursor over the diff surface.
const MouseCursor diffPaneTextCursor = SystemMouseCursors.text;

/// The glyph of `RevertButton` (`features/revertButtonsFeature.ts`:
/// `renderIcon(Codicon.arrowRight)`): a right arrow drawn with strokes.
class _DiffRevertArrowPainter extends CustomPainter {
  const _DiffRevertArrowPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(w * 0.18, h / 2), Offset(w * 0.78, h / 2), stroke);
    final Path head = Path()
      ..moveTo(w * 0.55, h * 0.26)
      ..lineTo(w * 0.8, h / 2)
      ..lineTo(w * 0.55, h * 0.74);
    canvas.drawPath(head, stroke);
  }

  @override
  bool shouldRepaint(_DiffRevertArrowPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// `copySelection.ts`'s `copy` on the deleted-code view zone.
class _CopyZoneSelectionIntent extends Intent {
  const _CopyZoneSelectionIntent();
}
