// The port's single diff editor widget (`DiffEditorWidget`).
//
// Editability is an option on the one widget, as upstream models it: upstream's
// `DiffEditorWidget` composes two `CodeEditorWidget`s and applies
// `originalEditable` / `readOnly` to them through `DiffEditorEditors`
// (`components/diffEditorEditors.ts`: original `readOnly = !originalEditable`,
// modified keeps the editor `readOnly`). The port keeps the same single-widget
// model but splits the responsibilities the same way upstream splits them:
//
//   * the two editable panes are `MonacoEditorController`s owned by
//     `MonacoDiffEditor` (`lib/src/monaco/standalone/monaco.dart`), which applies
//     the upstream `DiffEditorEditors` projection (including the `readOnly` /
//     `originalEditable` gating and the resulting
//     `diffEditorOriginalWritable` / `diffEditorModifiedWritable` context keys);
//   * this widget is the aligned row renderer (two `DiffPane`s over
//     `MonacoEditorView`) and therefore renders no text input of its own.
//
// Remaining gap: typing *inside* this widget's panes. Upstream's inner editors
// own the text input; the port's panes are read-only projections of the model,
// so an in-widget editable diff needs the inner-editor surface (view zones for
// the alignment spacers) rather than another diff widget. Recorded in the
// manifest as the editable-diff gap; do not reintroduce `EditableDiffEditor`.
//
// Layout:
//
//   original pane | divider | modified pane | overview ruler
//
// Both panes render the same number of **display rows** (spacers fill the side
// that has no line for a pairing), and share one [EditorScrollState], so scrolling
// either pane keeps the corresponding lines aligned.
//
// Diff decorations use [EditorContentDecorationsLayer]:
//   * whole-line red/green strips (`line-insert` / `line-delete`);
//   * character-range strips for `innerChanges` (`char-insert` / `char-delete`);
//   * diagonal fill for alignment spacers.
//
// Collapsed unchanged regions (when `hideUnchangedRegions` is on) are bands
// whose top/bottom strips reveal lines from the top/bottom of the hidden run
// while the middle stays collapsed (`DiffCollapseReveal`, mirroring upstream
// `UnchangedRegion.showMoreAbove` / `showMoreBelow`); tapping the band itself
// unfolds the whole run, double-clicking it does the same, and dragging a
// strip reveals/hides lines continuously.
//
// Navigation (read-only): F7 / Shift+F7 open the accessible diff viewer and
// step between change groups, Alt+F5 / Alt+Shift+F5 (`workbench.action.
// compareEditor.nextChange` / `previousChange`) jump directly to the next /
// previous change in the panes. The viewer mirrors upstream
// `components/accessibleDiffViewer.ts` (simplified): grouped changes, a
// `i/N: @@ -a,len +b,len @@` header, removed/added/context rows and
// Previous / Next / Close buttons; Up/Down select rows, Enter/Space or a tap
// reveals the row and closes it, Escape closes it.
// A compact navigation bar (`showNavigationBar`, default on) renders the
// upstream title-menu action ("Open Accessible Diff Viewer") and the
// previous/next change actions inline for mouse and touch users.
//
// Layout: `renderSideBySide` plus the width-based fallback from
// `DiffEditorOptions` — `renderSideBySideInlineBreakpoint` (default 900) and
// `useInlineViewWhenSpaceIsLimited` (default true) switch to the inline view
// while the diff is at most that wide. Both layouts are computed in
// `_applyRender`, so resizing across the breakpoint never drops the diff.
// `DiffEditorLayoutController` carries the smooth-resize `temporaryInlineMode`
// memory: a pointer-driven resize that crosses from at or below the breakpoint
// to above it stays inline until reset (`resetWidthBasedLayout`), an option
// change or a width at or below the breakpoint.
//
// `compactMode` follows `diffEditor.compactMode`: a simple diff (only
// insertions/deletions) is always rendered inline, the inline view hides the
// original line numbers and only the inner collapsed regions show a
// compact non-interactive overlay (upstream `CompactCollapsedCodeOverlayWidget`).
// `hideOriginalLineNumbers` hides the original line numbers in the inline view.
// `renderIndicators: false` drops the gutter +/- markers (`diffEditor.renderIndicators`).
// `accessibilityVerbose` appends the navigation hint to the semantic label
// (`diffEditor.accessibilityVerbose`).
//
// `diffWordWrap` is applied to the inner editors by `Monaco.createDiffEditor`;
// this read-only renderer draws fixed rows through `DiffPane` without a wrap
// projection, so it does not visually wrap long lines yet.
//
// Hidden-region breadcrumbs follow upstream `diffEditorBreadcrumbs` +
// `CollapsedCodeOverlayWidget`:
//   * the trail is rendered inside the collapsed band's own placeholder row
//     (never as an overlay on the anchor line);
//   * both panes query the modified hidden range against the modified outline;
//   * clicking an item runs `showModifiedLine(line, FromBottom)` only — it
//     reveals rows and does not scroll either pane;
//   * a source can come from `breadcrumbsSource`, `symbolProvider` /
//     `symbolService`, or the global `setBreadcrumbsSourceFactory` hook.
//
// 1:1 reference: `DiffEditorWidget` + `DiffEditorViewModel` in
// `src/vs/editor/browser/widget/diffEditor/`.

import 'dart:async' show scheduleMicrotask;
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show GestureBinding, PointerEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../controller/editor_options.dart'
    show
        LineNumberRenderFn,
        MonacoEditorOptions,
        MonacoLineNumbers,
        MonacoRenderFinalNewline,
        MonacoWordWrap;
import '../../controller/monaco_editor_controller.dart';
import '../../controller/word_highlighter.dart';
import '../../language/document_symbol.dart';
import '../../language/language_features.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/selection.dart';
import '../range_mapping.dart' show DetailedLineRangeMapping, RangeMapping;
import 'diff_accessible_viewer.dart';
import 'diff_editor_api.dart' show exitCompareMoveCommandId, revertCommandId;
import 'diff_breadcrumbs.dart';
import 'diff_content_size.dart';
import 'diff_editor_options.dart';
import 'diff_editor_model_state.dart';
import 'diff_editor_pane.dart';
import 'diff_editor_view_zones.dart';
import 'diff_moved_blocks.dart';
import 'diff_moved_blocks_overlay.dart';
import 'diff_revert.dart'
    show
        DiffRevertEdit,
        applyDiffRevertEdits,
        revertEditForMapping,
        revertEditsForFocusedRangeMappings,
        revertEditsForRangeMappings;
import 'diff_overview_ruler.dart';
import 'diff_pane.dart';
import 'diff_theme.dart';
import 'diff_unchanged_runs.dart';
import '../lines_diff_computer.dart' show MovedText;
import 'diff_view_model.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart'
    show
        ScrollbarVisibility,
        kDefaultVerticalScrollbarSize,
        kDefaultHorizontalScrollbarSize;
import '../../editor_view/lib_text_metrics.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../editor_view/syntax_highlighter.dart';

export 'diff_breadcrumbs.dart';
export 'diff_breadcrumb_icons.dart';
export 'diff_accessible_viewer.dart';
export 'diff_editor_options.dart';
export 'diff_content_size.dart';

/// 1:1: `EditorOptions.revealHorizontalRightPadding.defaultValue (15) +
/// OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH (30)` = 45
/// (`diffEditorEditors.ts:174`, `_adjustOptionsForRightHandSide`). The diff
/// editor gives this value to its modified / unified inner editor; the original
/// inner editor keeps the editor option.
const int _modifiedRevealHorizontalRightPadding = 45;

/// A side-by-side diff editor.
class SemiDiffEditor extends StatefulWidget {
  const SemiDiffEditor({
    super.key,
    required this.originalText,
    required this.modifiedText,
    this.languageId = 'plaintext',
    this.fontSize = 13,
    this.lineHeight,
    this.fontFamily,
    this.theme = SemiCodeTheme.vs,
    this.diffTheme,
    this.ignoreTrimWhitespace = true,
    this.maxComputationTimeMs = 5000,
    this.diffAlgorithm = DiffAlgorithm.advanced,
    this.hideUnchangedRegions = false,
    this.contextLineCount = 3,
    this.minimumLineCount = 3,
    this.revealLineCount = 20,
    this.showLineNumbers = true,
    this.showIndentGuides = true,
    this.showScrollbars = true,
    this.verticalScrollbarVisibility = ScrollbarVisibility.auto,
    this.horizontalScrollbarVisibility = ScrollbarVisibility.auto,
    this.verticalScrollbarSize = kDefaultVerticalScrollbarSize,
    this.verticalSliderSize,
    this.horizontalScrollbarSize = kDefaultHorizontalScrollbarSize,
    this.horizontalSliderSize,
    this.verticalHasArrows = false,
    this.horizontalHasArrows = false,
    this.arrowSize = 11,
    this.scrollByPage = false,
    this.handleMouseWheel = true,
    this.alwaysConsumeMouseWheel = true,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.mouseWheelZoom = false,
    this.revealHorizontalRightPadding = 15,
    this.showOverviewRuler = true,
    this.renderOverviewRuler,
    this.showEmptyDecorations = true,
    this.showMoves = false,
    this.renderSideBySide = true,
    this.renderSideBySideInlineBreakpoint = 900,
    this.useInlineViewWhenSpaceIsLimited = true,
    this.scrollState,
    this.originalHighlighter,
    this.modifiedHighlighter,
    this.semanticLabel,
    this.breadcrumbsSource,
    this.symbolProvider,
    this.symbolService,
    this.persistentCollapseControl = false,
    this.showNavigationBar = true,
    this.compactMode = false,
    this.hideOriginalLineNumbers = false,
    this.renderIndicators = true,
    this.useTrueInlineView = false,
    this.renderMarginRevertIcon = true,
    this.renderGutterMenu = true,
    this.accessibilityVerbose = false,
    this.onlyShowAccessibleDiffViewer = false,
    this.enableSplitViewResizing = true,
    this.splitViewDefaultRatio = 0.5,
    this.layoutController,
    this.modelStateHandle,
    this.contentSizeHandle,
    this.movedBlockCompareHandle,
    this.diffOptionsHandle,
    this.originalController,
    this.modifiedController,
    this.readOnly = true,
    this.originalEditable = false,
    this.onCopyText,
    this.onDidUpdateDiff,
  });

  final String originalText;
  final String modifiedText;
  final String languageId;
  final double fontSize;
  final double? lineHeight;
  final String? fontFamily;
  final SemiCodeTheme theme;

  /// Diff-specific colours; defaults to [SemiDiffTheme.of].
  final SemiDiffTheme? diffTheme;

  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;

  /// 1:1: `diffEditor.diffAlgorithm` (Monaco default `'advanced'`).
  ///
  /// Selects the lines-diff computer: `legacy` → `LegacyLinesDiffComputer`,
  /// `advanced` → `DefaultLinesDiffComputer`; `advanced-external` /
  /// `advanced-wasm` fall back to the default computer because the port has no
  /// editor web worker / WASM module (see [DiffAlgorithm]).
  final DiffAlgorithm diffAlgorithm;

  /// 1:1: `diffEditor.hideUnchangedRegions.enabled` (Monaco default `false`).
  final bool hideUnchangedRegions;
  final int contextLineCount;
  final int minimumLineCount;

  /// How many lines one top/bottom band interaction reveals.
  ///
  /// 1:1: `diffEditor.hideUnchangedRegions.revealLineCount` (Monaco default
  /// `20`). Clicking the top strip of a collapsed band reveals this many lines
  /// from the top of the hidden run, the bottom strip from the bottom, while
  /// the remaining middle stays collapsed (`UnchangedRegion.showMoreAbove` /
  /// `showMoreBelow`). Clicking the band itself still unfolds the whole run.
  final int revealLineCount;

  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;

  /// 1:1: `editor.scrollbar.vertical` / `.horizontal` for the diff panes
  /// (upstream diff sub-editors inherit the editor scrollbar visibility).
  final ScrollbarVisibility verticalScrollbarVisibility;
  final ScrollbarVisibility horizontalScrollbarVisibility;

  /// 1:1: `editor.scrollbar.verticalScrollbarSize` (default 14), inherited by
  /// the diff panes' overlay scrollbars (upstream sub-editors use the parent
  /// editor options).
  final double verticalScrollbarSize;

  /// 1:1: `editor.scrollbar.verticalSliderSize`; defaults to
  /// [verticalScrollbarSize] (upstream validator falls back to the track size).
  final double? verticalSliderSize;

  /// 1:1: `editor.scrollbar.horizontalScrollbarSize` (default 12).
  final double horizontalScrollbarSize;

  /// 1:1: `editor.scrollbar.horizontalSliderSize`; defaults to
  /// [horizontalScrollbarSize].
  final double? horizontalSliderSize;

  /// 1:1: `editor.scrollbar.verticalHasArrows` / `horizontalHasArrows`.
  ///
  /// Upstream's diff editor forces `verticalHasArrows = false` on the modified
  /// inner editor (`components/diffEditorEditors.ts:175`
  /// `_adjustOptionsForRightHandSide`; the inline view's single editor is the
  /// modified one), so [verticalHasArrows] only reaches the original pane.
  /// The horizontal arrows are not adjusted.
  final bool verticalHasArrows;
  final bool horizontalHasArrows;

  /// 1:1: `editor.scrollbar.arrowSize` (default 11).
  final double arrowSize;

  /// 1:1: `editor.scrollbar.scrollByPage`.
  final bool scrollByPage;

  /// 1:1: `editor.scrollbar.handleMouseWheel` (default `true`).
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

  /// 1:1: `editor.mouseWheelZoom` (default `false`, `editorOptions.ts:
  /// 6614-6619`): when true, Ctrl+wheel (Cmd/Ctrl on macOS) over a pane
  /// zooms the diff's font instead of scrolling.
  ///
  /// Upstream this option reaches both inner editors with the rest of the
  /// `editor.*` table (`diffEditorEditors.ts:64-65,96-100`), and each
  /// editor's `MouseHandler` gates its view-node zoom listener on it
  /// (`mouseHandler.ts:152`).
  final bool mouseWheelZoom;

  /// 1:1: `editor.revealHorizontalRightPadding` (default 15, range
  /// `0..1000`, `editorOptions.ts:6794-6797`).
  ///
  /// Upstream's diff editor keeps this editor option on the original inner
  /// editor and overrides the modified one to
  /// `EditorOptions.revealHorizontalRightPadding.defaultValue +
  /// OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH` = `15 + 30 = 45`
  /// (`diffEditorEditors.ts:166-177` `_adjustOptionsForRightHandSide`, `:174`).
  /// The inline / unified editor is the modified one and also gets 45.
  ///
  /// The port's `SemiDiffEditor` has no editor-options object, so this prop
  /// supplies the original pane's value (`MonacoEditorView.revealHorizontalRightPadding`);
  /// the modified and unified panes always use [_modifiedRevealHorizontalRightPadding]
  /// (45), which is not overridable — matching upstream, where the diff option
  /// does not reach the right-hand side.
  final int revealHorizontalRightPadding;

  /// Port-compatibility alias of [renderOverviewRuler].
  ///
  /// Kept because it predates the option wiring; [renderOverviewRuler] takes
  /// precedence when it is set. Upstream only has `diffEditor.renderOverviewRuler`.
  final bool showOverviewRuler;

  /// 1:1: `diffEditor.renderOverviewRuler` (default `true`).
  ///
  /// `false` gates the whole overview-ruler part, exactly like
  /// `diffEditorWidget.ts`:
  ///
  /// ```ts
  /// this._overviewRulerPart = derivedDisposable(this, reader =>
  ///   !this._options.renderOverviewRuler.read(reader) ? undefined : ...);
  /// ```
  ///
  /// When `null` the widget falls back to [showOverviewRuler].
  final bool? renderOverviewRuler;

  /// 1:1: `diffEditor.experimental.showEmptyDecorations` (default `true`).
  ///
  /// For an empty inner change range, `components/diffEditorDecorations.ts`
  /// uses the `diff-range-empty` decoration (a 3px `border-left` in the text
  /// background colour) when this is on, and the ordinary `char-insert` /
  /// `char-delete` decoration — which paints nothing on a zero-width range —
  /// when it is off. The port paints the existing 2px `anchor` bar for the empty
  /// range (see `DiffModel._addInline` for the geometry deviation).
  final bool showEmptyDecorations;

  /// 1:1: `diffEditor.experimental.showMoves` (default `false`).
  ///
  /// Upstream derives `showMoves = experimental.showMoves && renderSideBySide`
  /// (`diffEditorOptions.ts`) and feeds it to the diff computation
  /// (`diffEditorViewModel.ts` `computeMoves`); `movedBlocksLinesFeature.ts`
  /// then draws one connector per `MovedText`. When off, the diff computer does
  /// not even look for moves.
  final bool showMoves;

  /// 1:1: `diffEditor.renderSideBySide` (default `true`).
  ///
  /// `false` renders the inline / unified single-column variant.
  final bool renderSideBySide;

  /// 1:1: `diffEditor.renderSideBySideInlineBreakpoint` (Monaco default `900`).
  ///
  /// A side-by-side diff whose width is at most this value falls back to the
  /// inline / unified layout when [useInlineViewWhenSpaceIsLimited] is on.
  final int renderSideBySideInlineBreakpoint;

  /// 1:1: `diffEditor.useInlineViewWhenSpaceIsLimited` (Monaco default `true`).
  ///
  /// When on, a side-by-side diff automatically switches to the inline layout
  /// while its width is `<=` [renderSideBySideInlineBreakpoint]. This mirrors
  /// `DiffEditorOptions.couldShowInlineViewBecauseOfSize` /
  /// `renderSideBySide`; the smooth-resize `temporaryInlineMode` memory is not
  /// ported.
  final bool useInlineViewWhenSpaceIsLimited;

  /// Keeps a "Collapse unchanged lines" control visible after a collapsed run
  /// was fully revealed.
  ///
  /// Upstream's `variant: 'compact'` renders a disclosure toggle in place of
  /// the hidden-lines overlay even when `isFullyRevealed` (the default variant
  /// removes the band once a run is fully revealed). Off by default so the
  /// default layout matches `variant: 'default'`.
  ///
  /// With the flag on, the band centre is a focusable disclosure button
  /// (`role=button`, `aria-expanded`, label `Show N hidden lines` /
  /// `Collapse unchanged lines`) that toggles on Enter/Space and keeps
  /// keyboard focus across collapse/expand; breadcrumb items are focusable
  /// `Go to {name}` buttons.
  final bool persistentCollapseControl;

  /// Shows the compact read-only navigation bar above the panes: change
  /// counter, previous / next change buttons and the accessible diff viewer
  /// button.
  ///
  /// Upstream exposes these through the workbench title menu ("Open Accessible
  /// Diff Viewer") and the `workbench.action.compareEditor.nextChange` /
  /// `previousChange` commands; the standalone widget renders them inline so
  /// mouse/touch users can navigate without the keyboard. Set `false` for a
  /// bare editor surface (F7 / Shift+F7 / Alt+F5 / Alt+Shift+F5 still work).
  final bool showNavigationBar;

  /// 1:1: `diffEditor.compactMode` (default `false`).
  ///
  /// * a simple diff (pure insertions/deletions) is always rendered inline,
  ///   regardless of width (`shouldRenderInlineViewInSmartMode`);
  /// * the inline view hides the original line numbers;
  /// * only the inner collapsed regions show compact non-interactive
  ///   "N hidden lines" overlays (the first and last have no overlay).
  final bool compactMode;

  /// 1:1: `diffEditor.hideOriginalLineNumbers` (default `false`).
  ///
  /// Hides the original line numbers in the inline view. Implied by
  /// [compactMode] (`inlineViewHideOriginalLineNumbers`).
  final bool hideOriginalLineNumbers;

  /// 1:1: `diffEditor.renderIndicators` (default `true`).
  ///
  /// `false` removes the `+` / `−` markers from the gutter; the line
  /// backgrounds and inline highlights stay (upstream
  /// `diffLineAddDecorationBackground` vs
  /// `diffLineAddDecorationBackgroundWithIndicator`).
  final bool renderIndicators;

  /// 1:1: `diffEditor.experimental.useTrueInlineView` (default `false`).
  ///
  /// Only applies while the layout is inline (upstream
  /// `useTrueInlineDiffRendering = !renderSideBySide && useTrueInlineView`).
  /// The inline view then renders the deleted content of a mapping that
  /// `allowsTrueInlineDiffRendering` **inside** the modified row (upstream's
  /// `before` content decoration) instead of as separate deleted rows, and
  /// skips the deleted-code view zone for it (`diffEditorViewZones.ts`).
  final bool useTrueInlineView;

  /// 1:1: `diffEditor.renderMarginRevertIcon` (default `true`).
  ///
  /// Feeds `DiffEditorOptions.shouldRenderOldRevertArrows`
  /// (`renderMarginRevertIcon && renderSideBySide && !readOnly &&
  /// !renderGutterMenu`): the side-by-side layout then shows one revert arrow
  /// per hunk in the modified pane's glyph margin
  /// (`features/revertButtonsFeature.ts`). The arrow reverts the hunk (or the
  /// selected inner changes while the selection intersects the hunk).
  final bool renderMarginRevertIcon;

  /// 1:1: `diffEditor.renderGutterMenu` (default `true`).
  ///
  /// `features/gutterFeature.ts`: while on, a 35 px split gutter between the
  /// panes hosts the per-hunk and selection action toolbars
  /// (`MenuId.DiffEditorHunkToolbar` / `DiffEditorSelectionToolbar`). The port
  /// has no workbench menu service, so the built-in action is `Revert`
  /// (`diffEditor.revert`); the toolbar is only shown while the modified pane is
  /// writable (upstream's Revert action has `precondition: isInDiffEditor` and
  /// every menu contribution is gated on a writable modified editor).
  final bool renderGutterMenu;

  /// 1:1: `diffEditor.accessibilityVerbose` (default `false`).
  ///
  /// Appends [diffAccessibilityNavigationTip] to the semantic label.
  final bool accessibilityVerbose;

  /// 1:1: `diffEditor.onlyShowAccessibleDiffViewer` (default `false`).
  ///
  /// When on, the accessible diff viewer replaces the panes permanently and
  /// cannot be closed, mirroring `diffEditorWidget.ts`:
  /// `_accessibleDiffViewerVisible = onlyShowAccessibleDiffViewer ? true :
  /// shouldBeVisible` and the viewer's `shouldClose: !onlyShow...`.
  final bool onlyShowAccessibleDiffViewer;

  /// 1:1: `diffEditor.enableSplitViewResizing` (default `true`).
  ///
  /// When on, the sash between the panes can be dragged (and double-tapped to
  /// reset to [splitViewDefaultRatio]); when off the split is pinned at
  /// [splitViewDefaultRatio] (`DiffEditorSash._computeSashLeft`).
  final bool enableSplitViewResizing;

  /// 1:1: `diffEditor.splitViewDefaultRatio` (default `0.5`, clamped
  /// `0.1..0.9` by `DiffEditorOptions`). The starting share of the width given
  /// to the original pane.
  final double splitViewDefaultRatio;

  /// Width-based layout state shared with a `MonacoDiffEditor` /
  /// `IDiffEditor` handle.
  ///
  /// When `null` the editor owns a private controller. A host that owns a
  /// `MonacoDiffEditor` can pass `diff.layoutController` so
  /// `resetWidthBasedLayout` / `temporaryInlineMode` apply to the widget.
  final DiffEditorLayoutController? layoutController;

  /// The unchanged-region state handle shared with a `MonacoDiffEditor`.
  ///
  /// 1:1 with `IDiffEditorViewState.modelState` (`diffEditorWidget.ts`
  /// `saveViewState` / `restoreViewState` + `diffEditorViewModel.ts`
  /// `serializeState` / `restoreSerializedState`) and with the
  /// `diffEditor.collapseAllUnchangedRegions` /
  /// `diffEditor.showAllUnchangedRegions` widget methods.
  ///
  /// Pass `diff.modelStateHandle` so `saveViewState()` captures the collapse /
  /// reveal state of this mounted widget and `restoreViewState()` restores it.
  final DiffEditorModelStateHandle? modelStateHandle;

  /// The content-size handle shared with a `MonacoDiffEditor`.
  ///
  /// 1:1 with upstream `DiffEditorWidget.onDidContentSizeChange`
  /// (`diffEditorEditors.ts:128-137` + `diffEditorWidget.ts:71`): the mounted
  /// widget sums both inner editors' `getContentWidth()` plus
  /// `ENTIRE_DIFF_OVERVIEW_WIDTH` (30) and reports
  /// `{contentWidth, contentHeight, contentWidthChanged, contentHeightChanged}`
  /// to this handle. Pass `diff.contentSizeHandle` so the facade's
  /// `onDidContentSizeChange` / `getContentWidth()` observe the mounted view's
  /// sizes.
  final DiffContentSizeHandle? contentSizeHandle;

  /// The compare-selection handle shared with a `MonacoDiffEditor`.
  ///
  /// 1:1 with `DiffEditorViewModel.movedTextToCompare` (the moved block selected
  /// by the `Compare` action) and with the `diffEditor.exitCompareMove` widget
  /// method. Pass `diff.movedBlockCompareHandle` so `MonacoDiffEditor
  /// .movedTextToCompare` / `exitCompareMove()` / the `comparingMovedCode`
  /// context key observe this widget's state.
  ///
  /// When `null` the widget keeps a private handle, so the `Compare` action and
  /// `diffEditor.exitCompareMove` work without a facade.
  final DiffMovedBlockCompareHandle? movedBlockCompareHandle;

  /// The shared options object of the owning facade
  /// (`MonacoDiffEditor.diffOptionsHandle`), i.e. upstream
  /// `DiffEditorWidget._options`.
  ///
  /// When attached, the computation-class diff options
  /// (`ignoreTrimWhitespace`, `maxComputationTime`, `diffAlgorithm`,
  /// `experimental.showMoves`) and the render-class options
  /// (`hideUnchangedRegions.*`, `experimental.showEmptyDecorations`,
  /// `renderIndicators`, `renderMarginRevertIcon`, `renderGutterMenu`,
  /// `accessibilityVerbose`, `onlyShowAccessibleDiffViewer`, `diffWordWrap`,
  /// `enableSplitViewResizing`, `splitViewDefaultRatio`) are read from the
  /// handle instead of the matching props, so
  /// `MonacoDiffEditor.updateOptions(diffOptions: ...)` recomputes and re-renders
  /// this widget in place. The layout-class options (`renderSideBySide`,
  /// `useInlineViewWhenSpaceIsLimited`, `renderSideBySideInlineBreakpoint`,
  /// `compactMode`) stay on the shared `DiffEditorLayoutController`; the
  /// widget follows a `compactMode` pushed on the handle in [_RenderOptions]
  /// (and reconfigures the attached controller with it). See
  /// `DiffEditorOptionsHandle` for the documented deviation.
  final DiffEditorOptionsHandle? diffOptionsHandle;

  /// Optional inner editor controller for the original pane.
  ///
  /// 1:1: upstream `DiffEditorWidget` composes two inner `CodeEditorWidget`s
  /// (`components/diffEditorEditors.ts`); a host that already owns the
  /// controllers (e.g. `MonacoDiffEditor`'s `getOriginalEditor()` /
  /// `getModifiedEditor()`) passes them here so the panes edit the same editors
  /// the `IDiffEditor` API operates on. When `null` the widget creates a
  /// private controller over [originalText].
  final MonacoEditorController? originalController;

  /// Optional inner editor controller for the modified pane (see
  /// [originalController]).
  final MonacoEditorController? modifiedController;

  /// `editor.readOnly` of the modified pane when the widget owns the
  /// controllers.
  ///
  /// Upstream's default is `false` (the modified pane is editable); the port's
  /// text-based widget keeps the read-only viewer default so a bare
  /// `SemiDiffEditor` does not suddenly become an editor. Pass `false` for
  /// upstream editing behaviour.
  final bool readOnly;

  /// 1:1: `diffEditor.originalEditable` (`components/diffEditorEditors.ts`
  /// `result.readOnly = !originalEditable`) for the widget-owned original pane.
  final bool originalEditable;

  /// Clipboard write seam for the inline deleted-code margin's copy actions
  /// (`inlineDiffDeletedCodeMargin.ts`'s `_clipboardService.writeText`,
  /// `diff.clipboard.copyDeletedContent` / `diff.clipboard.copyDeletedLineContent`).
  ///
  /// `null` writes through Flutter's platform clipboard
  /// (`Clipboard.setData`); hosts and tests inject this callback to observe the
  /// copied text synchronously.
  final void Function(String text)? onCopyText;

  /// Equivalent of upstream `DiffEditorWidget.onDidUpdateDiff`
  /// (`Event.fromObservableLight(this._diffValue)`).
  ///
  /// Fired when this widget commits a recomputed diff state — the initial
  /// computation, a content edit, a model swap (`MonacoDiffEditor.setModel`) or
  /// a computation option change pushed through [diffOptionsHandle] — and *not*
  /// for render-only changes (collapse/expand, theme, layout switch). Same event
  /// semantics as `MonacoDiffEditor.onDidUpdateDiff` (the facade's view model
  /// commits its own diff state), so a host listening to both observes one event
  /// per recompute.
  ///
  /// Delivered in a microtask, so a host may call `setState` from it even when
  /// the recompute was triggered during a build (`initState` /
  /// `didUpdateWidget`); upstream's worker round trip is asynchronous too.
  final VoidCallback? onDidUpdateDiff;

  final EditorScrollState? scrollState;
  final SyntaxHighlighter? originalHighlighter;
  final SyntaxHighlighter? modifiedHighlighter;
  final String? semanticLabel;

  /// Optional breadcrumb source for collapsed unchanged regions.
  ///
  /// When `null`, [symbolProvider] / [symbolService] are consulted, then the
  /// global [diffBreadcrumbsSourceFactory] (`setBreadcrumbsSourceFactory`);
  /// when none is configured, the bands show their "N hidden lines" label only.
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;

  /// Optional document-symbol provider for the modified document. The provider
  /// receives a normalized copy of [modifiedText] and its symbols feed the
  /// hidden-region breadcrumbs.
  final DocumentSymbolProvider? symbolProvider;

  /// Optional document-symbol service for the modified document. Takes
  /// precedence over [symbolProvider] when both are given.
  final DocumentSymbolService? symbolService;

  @override
  State<SemiDiffEditor> createState() => _SemiDiffEditorState();
}

/// The diff computation inputs of one rebuild (`diffEditorViewModel.ts`'s
/// compute autorun): a change to any of them invalidates the computed diff.
typedef _DiffComputationOptions = ({
  bool ignoreTrimWhitespace,
  int maxComputationTimeMs,
  DiffAlgorithm diffAlgorithm,
  bool showMoves,
  int contextLineCount,
  int minimumLineCount,
});

/// The render-class diff options of one frame (`diffEditorOptions.ts`'s
/// render observables: `hideUnchangedRegions` (view zones),
/// `showEmptyDecorations` / `renderIndicators` (decorations),
/// `renderMarginRevertIcon` / `renderGutterMenu` (side-by-side revert
/// affordances), `accessibilityVerbose` (aria label),
/// `onlyShowAccessibleDiffViewer` (viewer visibility), `diffWordWrap` (inner
/// editors' `wordWrapOverride1`) and `enableSplitViewResizing` /
/// `splitViewDefaultRatio` (`SashLayout`)).
///
/// `hideUnchangedRegions.contextLineCount` / `minimumLineCount` are **not**
/// part of this record: upstream's compute autorun reads them explicitly, so
/// they belong to [_DiffComputationOptions] and a change commits a new diff
/// state (`diffEditorViewModel.ts`).
typedef _RenderOptions = ({
  bool hideUnchangedRegions,
  int revealLineCount,
  bool hideOriginalLineNumbers,
  bool compactMode,
  bool showEmptyDecorations,
  bool renderIndicators,
  bool renderMarginRevertIcon,
  bool renderGutterMenu,
  bool accessibilityVerbose,
  bool onlyShowAccessibleDiffViewer,
  DiffWordWrap diffWordWrap,
  bool enableSplitViewResizing,
  double splitViewDefaultRatio,
});

class _SemiDiffEditorState extends State<SemiDiffEditor>
    with WidgetsBindingObserver {
  static const String _defaultMonospaceFamily = 'monospace';
  static const List<String> _defaultMonospaceFallback = <String>[
    'Menlo',
    'Consolas',
    'Courier New',
    'monospace',
  ];

  /// Whether the overview-ruler part is rendered
  /// (`diffEditor.renderOverviewRuler`; [SemiDiffEditor.showOverviewRuler] is
  /// the port's legacy alias).
  bool get _overviewRulerEnabled =>
      widget.renderOverviewRuler ?? widget.showOverviewRuler;

  Document? _unifiedDocument;
  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;
  late DiffModel _model;

  /// The side-by-side editor projections (view zones / hidden areas / band
  /// zones / model-space decorations); the panes are real inner editors over
  /// the model documents, like upstream `DiffEditorWidget`.
  DiffEditorProjection? _originalProjection;
  DiffEditorProjection? _modifiedProjection;

  /// Display-row render, kept **only** to derive the overview ruler's marker
  /// rows (the panes themselves render the model documents through their inner
  /// editors; upstream draws each editor's own overview ruler from model
  /// ranges). Follow-up: derive the ruler markers from the projections instead.
  DiffRender? _sideRows;

  /// The unified display-row render.
  ///
  /// The inline layout renders the **modified model document** through
  /// `DiffEditorPane` (upstream's `!renderSideBySide` form: the modified editor
  /// plus deleted-code view zones). This display render is still needed for
  /// three consumers: the overview ruler's marker rows, read-only navigation
  /// (`_currentRows` / `_currentBands`) and the `useTrueInlineView` fallback
  /// (`DiffPane`), which renders the injected deleted text that the port's real
  /// editor cannot inject into the modified document.
  UnifiedDiffRender? _unifiedRender;

  /// The inline layout's projection: the modified pane's projection (decorations,
  /// hidden unchanged regions, band zones) plus the deleted-code view zones
  /// (`buildDiffEditorInlineProjection`).
  DiffEditorProjection? _inlineProjection;

  /// The two inner editor controllers.
  ///
  /// Host-provided ones (e.g. `MonacoDiffEditor.getOriginalEditor()`) are
  /// caller-owned; the widget-owned ones are created from [widget]'s texts and
  /// disposed here.
  MonacoEditorController? _originalController;
  MonacoEditorController? _modifiedController;
  bool _ownsControllers = false;

  /// Coalesces controller-driven rebuilds into one per frame.
  bool _rebuildScheduled = false;

  /// Whether the pending coalesced rebuild is still required. A direct
  /// [_rebuild] clears it, so a handle push followed by a host rebuild (or a
  /// prop update) does not compute the diff twice.
  bool _rebuildNeeded = false;

  /// Whether the pending coalesced rebuild was caused by a model swap, so the
  /// breadcrumb source has to follow the new modified model (upstream
  /// `hideUnchangedRegionsFeature.ts` derives `_modifiedOutlineSource` from
  /// `this._editors.modifiedModel.read(reader)`).
  bool _breadcrumbModelChanged = false;

  /// The options pushed by an owning facade through
  /// [SemiDiffEditor.diffOptionsHandle] (upstream `DiffEditorWidget._options`);
  /// `null` while no handle is attached.
  DiffEditorOptions? _pushedDiffOptions;
  DiffEditorOptionsHandle? _attachedDiffOptionsHandle;

  /// The computation options [_model] was last rebuilt with, so a
  /// computation-class option change is detected
  /// (`diffEditorViewModel.ts` reads `ignoreTrimWhitespace`,
  /// `maxComputationTimeMs`, `showMoves`; `diffAlgorithm` selects the computer).
  _DiffComputationOptions? _lastComputedComputation;

  /// The effective computation options: the attached handle's value wins over
  /// the matching props (upstream reads the shared `DiffEditorOptions`).
  ///
  /// 1:1: `diffEditorViewModel.ts`'s compute autorun reads
  /// `hideUnchangedRegionsMinimumLineCount` / `hideUnchangedRegionsContextLineCount`
  /// explicitly ("so that they get recomputed when these settings change") — a
  /// change therefore recomputes the unchanged regions and commits a new diff
  /// state, while `hideUnchangedRegions.enabled` / `revealLineCount` are only
  /// read by the feature (render-class, see [_render]).
  _DiffComputationOptions get _computationOptions => (
    ignoreTrimWhitespace:
        _pushedDiffOptions?.ignoreTrimWhitespace ?? widget.ignoreTrimWhitespace,
    maxComputationTimeMs:
        _pushedDiffOptions?.maxComputationTime ?? widget.maxComputationTimeMs,
    diffAlgorithm: _pushedDiffOptions?.diffAlgorithm ?? widget.diffAlgorithm,
    showMoves: _pushedDiffOptions?.experimental.showMoves ?? widget.showMoves,
    contextLineCount:
        _pushedDiffOptions?.hideUnchangedRegions.contextLineCount ??
        widget.contextLineCount,
    minimumLineCount:
        _pushedDiffOptions?.hideUnchangedRegions.minimumLineCount ??
        widget.minimumLineCount,
  );

  /// The render-class diff options resolved for the current frame.
  ///
  /// Upstream every diff option lives on the shared `DiffEditorOptions` object
  /// (`diffEditorOptions.ts`) and the features read the observables they need,
  /// so `diffEditorWidget.ts`'s `updateOptions` re-renders without rebuilding
  /// the widget. The port keeps that split: computation-class options re-run
  /// the diff, layout-class options stay on [DiffEditorLayoutController], and
  /// these render-class options drive the projection / decoration / affordance
  /// code.
  _RenderOptions get _render =>
      _resolveRenderOptions(widget, _pushedDiffOptions);

  /// Resolves [SemiDiffEditor]'s render-class props against the attached
  /// handle's options (upstream reads the shared options object).
  static _RenderOptions _resolveRenderOptions(
    SemiDiffEditor widget,
    DiffEditorOptions? pushed,
  ) {
    final DiffHideUnchangedRegionsOptions? hidden =
        pushed?.hideUnchangedRegions;
    return (
      hideUnchangedRegions: hidden?.enabled ?? widget.hideUnchangedRegions,
      revealLineCount: hidden?.revealLineCount ?? widget.revealLineCount,
      // `diffEditorOptions.ts` `inlineViewHideOriginalLineNumbers =
      // hideOriginalLineNumbers || compactMode`: both are DiffEditorOptions
      // fields, so a handle push re-renders the inline deleted-code margin and
      // the compact collapsed bands in place.
      hideOriginalLineNumbers:
          pushed?.hideOriginalLineNumbers ?? widget.hideOriginalLineNumbers,
      compactMode: pushed?.compactMode ?? widget.compactMode,
      showEmptyDecorations:
          pushed?.experimental.showEmptyDecorations ??
          widget.showEmptyDecorations,
      renderIndicators: pushed?.renderIndicators ?? widget.renderIndicators,
      renderMarginRevertIcon:
          pushed?.renderMarginRevertIcon ?? widget.renderMarginRevertIcon,
      renderGutterMenu: pushed?.renderGutterMenu ?? widget.renderGutterMenu,
      accessibilityVerbose:
          pushed?.accessibilityVerbose ?? widget.accessibilityVerbose,
      onlyShowAccessibleDiffViewer:
          pushed?.onlyShowAccessibleDiffViewer ??
          widget.onlyShowAccessibleDiffViewer,
      diffWordWrap: pushed?.diffWordWrap ?? DiffWordWrap.inherit,
      enableSplitViewResizing:
          pushed?.enableSplitViewResizing ?? widget.enableSplitViewResizing,
      splitViewDefaultRatio:
          pushed?.splitViewDefaultRatio ?? widget.splitViewDefaultRatio,
    );
  }

  /// 1:1: `DiffEditorEditors._adjustOptionsForLeftHandSide` /
  /// `_adjustOptionsForRightHandSide` set `wordWrapOverride1 = diffWordWrap`
  /// on both inner editors (`diffWordWrap: 'off' | 'on'`); `inherit` keeps the
  /// inner editors' `editor.wordWrap`, like upstream's override falling
  /// through to `wordWrap`.
  ///
  /// Deviation: the port has no `wordWrapOverride1` layer, so `off` / `on` are
  /// applied to the inner `MonacoEditorOptions.wordWrap` directly. Switching
  /// back to `inherit` is a no-op here (the current `wordWrap` stays): the
  /// `MonacoDiffEditor` facade re-derives `wordWrap` from the inner-editor
  /// options on every `updateOptions` (`_applyControllerOptions` →
  /// `_diffControllerOptions`), so the facade path restores it, while a widget
  /// that only has a handle cannot.
  void _applyDiffWordWrap() {
    final MonacoWordWrap? wrap = switch (_render.diffWordWrap) {
      DiffWordWrap.off => MonacoWordWrap.off,
      DiffWordWrap.on => MonacoWordWrap.on,
      DiffWordWrap.inherit => null,
    };
    if (wrap == null) return;
    final MonacoEditorController? original = _originalController;
    final MonacoEditorController? modified = _modifiedController;
    if (original == null || modified == null) return;
    if (original.options.wordWrap != wrap) {
      original.options = original.options.copyWith(wordWrap: wrap);
    }
    if (modified.options.wordWrap != wrap) {
      modified.options = modified.options.copyWith(wordWrap: wrap);
    }
  }

  final Set<int> _expanded = <int>{};

  /// Partial reveal state (top/bottom rows shown) per collapsed run, keyed by
  /// [DiffCollapsedBand.expandId]. A run fully revealed moves to [_expanded].
  final Map<int, DiffCollapseReveal> _revealed = <int, DiffCollapseReveal>{};

  /// Current change for read-only navigation (`_changeIndex` cycles over
  /// [_model.changes]). `-1` means "before the first change": the first
  /// next-change step lands on change 0, like upstream `goToDiff('next')`
  /// starting from the cursor on line 1.
  int _changeIndex = -1;

  /// Dragged sash position as a fraction of the content width, or null to use
  /// `SemiDiffEditor.splitViewDefaultRatio` (upstream `SashLayout._sashRatio`).
  double? _sashRatio;

  /// Accessible diff viewer state (`editor.action.accessibleDiffViewer.next` /
  /// `prev`, F7 / Shift+F7).
  bool _viewerVisible = false;
  List<DiffAccessibleGroup> _accessibleGroups = const <DiffAccessibleGroup>[];
  int _viewerGroupIndex = 0;
  int _viewerElementIndex = 0;

  /// Upstream `_accessibleDiffViewerVisible`: the effective visibility is forced
  /// on while `onlyShowAccessibleDiffViewer` is set.
  bool get _viewerShown =>
      _render.onlyShowAccessibleDiffViewer || _viewerVisible;

  /// Whether the last build laid the panes out side by side (or inline). The
  /// accessible viewer's reveal targets and navigation rows depend on it.
  bool _lastSideBySide = true;

  /// Per-pane `ICodeEditor.getContentWidth()` values reported by the inner
  /// `MonacoEditorView`s (`onContentWidthChanged`). `null` until a pane has
  /// reported; the missing side is estimated from the document.
  double? _originalContentWidth;
  double? _modifiedContentWidth;

  /// The content-size handle this widget registered with (if any).
  DiffContentSizeHandle? _attachedContentSizeHandle;

  void _attachContentSizeHandle(DiffContentSizeHandle? handle) {
    _detachContentSizeHandle();
    if (handle == null) return;
    handle.attach();
    _attachedContentSizeHandle = handle;
  }

  void _detachContentSizeHandle() {
    final DiffContentSizeHandle? handle = _attachedContentSizeHandle;
    _attachedContentSizeHandle = null;
    handle?.detach();
  }

  /// A pane reported its measured `getContentWidth()`
  /// (`monaco_editor_view.dart` `onContentWidthChanged`).
  void _onPaneContentWidth(bool isOriginal, double width) {
    if (isOriginal) {
      _originalContentWidth = width;
    } else {
      _modifiedContentWidth = width;
    }
    _reportContentSize();
  }

  /// The shared scroll state published a dimension change
  /// (`EditorScrollState.dimensionsListenable`, post-frame).
  void _onScrollDimensionsChanged() {
    _reportContentSize();
  }

  /// Fires the diff content size event
  /// (`diffEditorEditors.ts:128-137`):
  /// `contentWidth = original.getContentWidth() + modified.getContentWidth() +
  /// ENTIRE_DIFF_OVERVIEW_WIDTH`, `contentHeight = max(...)`, plus the
  /// changed flags. Only fires when the size actually changed.
  void _reportContentSize() {
    final DiffContentSizeHandle? handle = _attachedContentSizeHandle;
    if (!mounted || handle == null) return;
    final double original =
        _originalContentWidth ??
        estimatedPaneContentWidth(
          lines: _toLines(_originalText),
          metrics: _metrics,
          verticalScrollbarSize: widget.verticalScrollbarSize,
        );
    final double modified =
        _modifiedContentWidth ??
        estimatedPaneContentWidth(
          lines: _toLines(_modifiedText),
          metrics: _metrics,
          verticalScrollbarSize: widget.verticalScrollbarSize,
        );
    final double width = diffContentWidth(
      originalContentWidth: original,
      modifiedContentWidth: modified,
    );
    // The port's panes share one `EditorScrollState` and keep aligned rows, so
    // the shared height is the modified pane's layout height; upstream
    // `getContentHeight()` is the max of both inner editors' heights.
    final double height = _scroll.contentHeight;
    final DiffContentSizeChangedEvent? previous = handle.current;
    final bool widthChanged =
        previous == null || (previous.contentWidth - width).abs() > 0.001;
    final bool heightChanged =
        previous == null || (previous.contentHeight - height).abs() > 0.001;
    if (!widthChanged && !heightChanged) return;
    handle.report(
      DiffContentSizeChangedEvent(
        contentWidth: width,
        contentHeight: height,
        contentWidthChanged: widthChanged,
        contentHeightChanged: heightChanged,
      ),
    );
  }

  /// Width-based layout state (effective layout + `temporaryInlineMode`).
  late DiffEditorLayoutController _layout;
  bool _ownsLayout = false;

  /// Smooth-resize detection, mirroring `DiffEditorWidget`'s
  /// `lastWidth` / `resizeStartWidth` / `pointerDown` / window-resize counter.
  ///
  /// A resize is "smooth" when a pointer is down while the width changes
  /// (dragging a sash) or when more than one window-resize event arrives
  /// within 200 ms. Upstream schedules a 200 ms timer to finish a smooth
  /// resize; the port compares frame timestamps instead so no timer can stay
  /// pending in tests or outlive the widget.
  double? _resizeLastWidth;
  double? _resizeStartWidth;
  bool _resizePointerDown = false;
  bool _resizeWasPointerDriven = false;
  int _windowResizeEventCount = 0;
  Duration? _lastWindowResizeStamp;
  Duration? _lastWidthChangeStamp;

  /// Focus anchor for the diff editor: the ancestor `Focus` receives keys that
  /// no pane consumed (F7, Alt+F5) and gets focus back after the accessible
  /// viewer closes, so keyboard navigation keeps working without re-clicking a
  /// pane.
  final FocusNode _focusNode = FocusNode(debugLabel: 'SemiDiffEditor');

  /// The inner editors' own focus nodes (`ICodeEditor.focus()` upstream):
  /// upstream's accessible diff viewer moves focus to the original editor for
  /// removed rows, to the modified editor for every other row and on close
  /// (`components/accessibleDiffViewer.ts:217-239, 704-732`). The pane hands
  /// this node to its `MonacoEditorView` (`DiffEditorPane.editorFocusNode`).
  final FocusNode _originalEditorFocusNode = FocusNode(
    debugLabel: 'SemiDiffEditor.original',
  );
  final FocusNode _modifiedEditorFocusNode = FocusNode(
    debugLabel: 'SemiDiffEditor.modified',
  );

  /// Whether the modified pane has focus (`modifiedEditor.hasTextFocus()`, the
  /// precondition of `revertFocusedRangeMappings()`).
  bool _modifiedPaneFocused = false;

  /// Whether the original pane has focus.
  ///
  /// `setActiveMovedTextFromCursor` tracks the **last changed** editor
  /// (`lastChangedEditor`), which starts as `'modified'`; a side is therefore
  /// only authoritative once it actually reported focus.
  bool _originalPaneFocused = false;

  /// `DiffEditorViewModel.movedTextToCompare`: the moved block selected through
  /// the `Compare` action, or `null`.
  ///
  /// Upstream keeps it on the view model next to `activeMovedText`; the port's
  /// [DiffModel] is rebuilt from the two documents on every edit, so the
  /// selection lives here (it has to survive a recompute, which
  /// [syncedMovedTextToCompare] handles) and is mirrored to the headless facade
  /// through [SemiDiffEditor.movedBlockCompareHandle].
  MovedText? _movedTextToCompare;

  /// Symbol-derived breadcrumbs loaded from [SemiDiffEditor.symbolProvider] /
  /// [SemiDiffEditor.symbolService], or from the global
  /// [diffBreadcrumbsSourceFactory] when neither per-widget provider is set.
  /// Replaced asynchronously; `null` until the source arrives (or forever when
  /// no provider / factory is configured).
  DiffEditorBreadcrumbsSource? _loadedBreadcrumbs;
  int _breadcrumbRequest = 0;
  CancellationTokenSource? _breadcrumbToken;
  MonacoEditorController? _symbolController;

  /// Owned snapshot of the modified text handed to the global breadcrumb
  /// factory. The factory may keep a reference to the [Document], so it lives
  /// until the next resolution / dispose.
  Document? _breadcrumbDocument;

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

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  SemiDiffTheme get _diffTheme =>
      widget.diffTheme ?? SemiDiffTheme.of(widget.theme);

  // ---------------------------------------------------------------------------
  // Width-based layout (`DiffEditorLayoutController`) + smooth-resize tracking
  // ---------------------------------------------------------------------------

  void _onGlobalPointerEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      _resizePointerDown = true;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _resizePointerDown = false;
      _finishSmoothResize();
    }
  }

  /// Clears the in-flight smooth-resize tracking; a temporary inline layout
  /// already entered stays until `resetWidthBasedLayout`, an option change or
  /// a width at or below the breakpoint.
  void _finishSmoothResize() {
    _resizeStartWidth = null;
    _resizeWasPointerDriven = false;
    _windowResizeEventCount = 0;
    _lastWindowResizeStamp = null;
    _lastWidthChangeStamp = null;
  }

  @override
  void didChangeMetrics() {
    final Duration now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final Duration? last = _lastWindowResizeStamp;
    if (last == null || now - last > const Duration(milliseconds: 200)) {
      _windowResizeEventCount = 0;
    }
    _windowResizeEventCount++;
    _lastWindowResizeStamp = now;
  }

  /// Upstream `DiffEditorWidget`'s width observables + `setWidth`.
  void _recordWidth(double width) {
    double? smoothResizeStartWidth;
    if (_resizeLastWidth != null && width != _resizeLastWidth) {
      final Duration now =
          SchedulerBinding.instance.currentSystemFrameTimeStamp;
      final Duration? lastChange = _lastWidthChangeStamp;
      if (lastChange != null &&
          now - lastChange > const Duration(milliseconds: 200) &&
          !_resizePointerDown) {
        // A new resize sequence: upstream's 200 ms `finishSmoothResize` reset.
        _resizeStartWidth = _resizeLastWidth;
        _resizeWasPointerDriven = false;
        _windowResizeEventCount = 0;
      }
      _resizeStartWidth ??= _resizeLastWidth;
      _resizeWasPointerDriven = _resizeWasPointerDriven || _resizePointerDown;
      _lastWidthChangeStamp = now;
      if (_resizeStartWidth != null &&
          (_resizeWasPointerDriven || _windowResizeEventCount > 1)) {
        smoothResizeStartWidth = _resizeStartWidth;
      }
    }
    _resizeLastWidth = width;
    _layout.setWidth(
      width,
      smoothResizeStartWidth: smoothResizeStartWidth,
      notify: false,
    );
  }

  void _attachLayout(DiffEditorLayoutController controller) {
    _layout = controller;
    _layout.configureLayout(
      renderSideBySide: widget.renderSideBySide,
      useInlineViewWhenSpaceIsLimited: widget.useInlineViewWhenSpaceIsLimited,
      renderSideBySideInlineBreakpoint: widget.renderSideBySideInlineBreakpoint,
      compactMode: _render.compactMode,
      notify: false,
    );
    _layout.addListener(_onLayoutChanged);
  }

  void _detachLayout() {
    _layout.removeListener(_onLayoutChanged);
    if (_ownsLayout) _layout.dispose();
  }

  void _onLayoutChanged() {
    if (!mounted) return;
    setState(() {});
  }

  /// Attaches the facade's shared options object (upstream
  /// `DiffEditorWidget._options`). Once attached, [_computationOptions] reads
  /// the handle's value instead of the matching props.
  void _attachDiffOptionsHandle(DiffEditorOptionsHandle? handle) {
    _detachDiffOptionsHandle();
    _attachedDiffOptionsHandle = handle;
    _pushedDiffOptions = handle?.value;
    handle?.addListener(_onDiffOptionsChanged);
  }

  void _detachDiffOptionsHandle() {
    _attachedDiffOptionsHandle?.removeListener(_onDiffOptionsChanged);
    _attachedDiffOptionsHandle = null;
    _pushedDiffOptions = null;
  }

  /// `diffEditorWidget.ts` `updateOptions(changedOptions)` →
  /// `this._options.updateOptions(changedOptions)`: a computation-class option
  /// change invalidates the diff (`DiffEditorViewModel`'s compute autorun reads
  /// these); a render-class change only re-renders (upstream re-renders through
  /// the options observables without recomputing).
  void _onDiffOptionsChanged() {
    if (!mounted) return;
    final DiffEditorOptions? previouslyPushed = _pushedDiffOptions;
    final _DiffComputationOptions? computedBefore = _lastComputedComputation;
    _pushedDiffOptions = _attachedDiffOptionsHandle?.value;
    if (computedBefore != _computationOptions) {
      _rebuildNeeded = true;
      _scheduleRebuild();
      return;
    }

    final _RenderOptions before = _resolveRenderOptions(
      widget,
      previouslyPushed,
    );
    final _RenderOptions after = _render;
    if (before.compactMode != after.compactMode) {
      // The layout controller owns the compact-mode layout switch when a host
      // shares it; keep it in sync with the compactMode pushed on the handle
      // (`compactMode` is also carried in [_RenderOptions] so a widget without
      // a facade still follows the handle).
      _layout.configureLayout(
        renderSideBySide: _layout.renderSideBySideOption,
        useInlineViewWhenSpaceIsLimited:
            _layout.useInlineViewWhenSpaceIsLimited,
        renderSideBySideInlineBreakpoint:
            _layout.renderSideBySideInlineBreakpoint,
        compactMode: after.compactMode,
        notify: true,
      );
    }
    if (before == after) return;
    setState(() {
      // `hideUnchangedRegionsFeature.ts`'s view zones follow the option, but
      // the shape of a collapsed run can change (the counts are computation
      // class), so a reveal window for the old shape is dropped.
      if (before.hideUnchangedRegions != after.hideUnchangedRegions) {
        _clearCollapseState();
      }
      // `diffEditorWidget.ts` derives `_accessibleDiffViewerVisible =
      // onlyShowAccessibleDiffViewer ? true : shouldBeVisible`.
      if (before.onlyShowAccessibleDiffViewer !=
          after.onlyShowAccessibleDiffViewer) {
        if (after.onlyShowAccessibleDiffViewer) {
          _showAccessibleViewerOnly();
        } else {
          _viewerVisible = false;
          _accessibleGroups = const <DiffAccessibleGroup>[];
        }
      }
      if (before.diffWordWrap != after.diffWordWrap) _applyDiffWordWrap();
      _applyRender();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointerEvent);
    _scroll; // create the fallback before the first build
    _attachDiffOptionsHandle(widget.diffOptionsHandle);
    _attachControllers(widget.originalController, widget.modifiedController);
    _ownsLayout = widget.layoutController == null;
    _attachLayout(widget.layoutController ?? DiffEditorLayoutController());
    _measure();
    _rebuild();
    _attachModelStateHandle(widget.modelStateHandle);
    _attachContentSizeHandle(widget.contentSizeHandle);
    _scroll.dimensionsListenable.addListener(_onScrollDimensionsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportContentSize());
    _attachMovedBlockCompareHandle(widget.movedBlockCompareHandle);
    diffBreadcrumbsSourceFactoryListenable.addListener(
      _onBreadcrumbsFactoryChanged,
    );
    _resolveBreadcrumbs();
  }

  /// Creates or adopts the two inner editor controllers
  /// (`components/diffEditorEditors.ts`: the diff widget owns two inner editors).
  void _attachControllers(
    MonacoEditorController? original,
    MonacoEditorController? modified,
  ) {
    _detachControllers();
    if (original != null && modified != null) {
      _originalController = original;
      _modifiedController = modified;
      _ownsControllers = false;
    } else {
      // Upstream's `_adjustOptionsForLeftHandSide` / `...RightHandSide`: the
      // original pane is read-only unless `originalEditable`, the modified pane
      // follows the editor `readOnly`; sub-editors never fold or show a minimap
      // (`_adjustOptionsForSubEditor`).
      _originalController = MonacoEditorController(
        text: _normalizedOriginalText(),
        languageId: widget.languageId,
        options: MonacoEditorOptions(
          readOnly: !widget.originalEditable,
          folding: false,
          minimap: false,
        ),
      );
      _modifiedController = MonacoEditorController(
        text: _normalizedModifiedText(),
        languageId: widget.languageId,
        options: MonacoEditorOptions(
          readOnly: widget.readOnly,
          folding: false,
          minimap: false,
        ),
      );
      _ownsControllers = true;
    }
    // Upstream `getOtherModelsToHighlight` inline case
    // (`wordHighlighter.ts:634-655`) identifies a diff editor's modified model
    // through `listDiffEditors()`; the port registers the modified controller
    // while mounted so the word highlighter's inline-diff special case applies.
    WordHighlighterRegistry.registerInlineDiffModified(_modifiedController!);
    _originalController!.addListener(_onControllerChanged);
    _modifiedController!.addListener(_onControllerChanged);
    // `commands.ts` `RevertHunkOrSelection` (`diffEditor.revert`): registered on
    // the modified editor, like every upstream diff-editor action that runs in
    // the modified editor's context. `allowReadOnly: true` mirrors the action's
    // `isInDiffEditor`-only precondition; the edit itself is rejected by a
    // read-only modified editor (`executeEdits`).
    _modifiedController!.registerCommand(
      revertCommandId,
      _handleRevertCommand,
      allowReadOnly: true,
    );
    // `commands.ts` `ExitCompareMove` (`diffEditor.exitCompareMove`): the action
    // runs in the focused diff editor's context, so the port registers it on both
    // inner editors (whichever one has focus can dispatch it). Its precondition
    // is `EditorContextKeys.comparingMovedCode`, which this handler enforces
    // itself (`exitCompareMove` is a no-op without a compare selection).
    _originalController!.registerCommand(
      exitCompareMoveCommandId,
      _handleExitCompareMoveCommand,
      allowReadOnly: true,
    );
    _modifiedController!.registerCommand(
      exitCompareMoveCommandId,
      _handleExitCompareMoveCommand,
      allowReadOnly: true,
    );
    _applyDiffWordWrap();
  }

  void _detachControllers() {
    final MonacoEditorController? modified = _modifiedController;
    if (modified != null) {
      WordHighlighterRegistry.unregisterInlineDiffModified(modified);
    }
    _modifiedController?.unregisterCommand(revertCommandId);
    _originalController?.unregisterCommand(exitCompareMoveCommandId);
    _modifiedController?.unregisterCommand(exitCompareMoveCommandId);
    _originalController?.removeListener(_onControllerChanged);
    _modifiedController?.removeListener(_onControllerChanged);
    if (_ownsControllers) {
      _originalController?.dispose();
      _modifiedController?.dispose();
    }
    _originalController = null;
    _modifiedController = null;
    _ownsControllers = false;
  }

  /// `commands.ts` `RevertHunkOrSelection`: the optional toolbar context
  /// (`DiffEditorSelectionHunkToolbarContext.mapping.innerChanges`) reverts that
  /// hunk's range mappings; a bare invocation reverts the hunks under the
  /// modified selection/cursor (`revertFocusedRangeMappings`).
  void _handleRevertCommand(Object? argument) {
    if (argument is DetailedLineRangeMapping) {
      _revertHunk(argument);
      return;
    }
    if (argument is List<RangeMapping>) {
      _revertRangeMappings(argument);
      return;
    }
    _revertFocusedRangeMappings();
  }

  /// `commands.ts` `ExitCompareMove.runEditorCommand` →
  /// `DiffEditorWidget.exitCompareMove()`.
  void _handleExitCompareMoveCommand(Object? argument) {
    _exitCompareMove();
  }

  /// `diffEditorWidget.ts` `revert(diff)`: 1:1 edit of the modified document
  /// from the original text, through the modified controller's undo stack.
  bool _revertHunk(DetailedLineRangeMapping diff) {
    final MonacoEditorController? modified = _modifiedController;
    if (modified == null) return false;
    return applyDiffRevertEdits(modified, <DiffRevertEdit>[
      revertEditForMapping(diff, _model.originalSource),
    ]);
  }

  /// `diffEditorWidget.ts` `revertRangeMappings(diffs)`.
  bool _revertRangeMappings(List<RangeMapping> diffs) {
    final MonacoEditorController? modified = _modifiedController;
    if (modified == null) return false;
    return applyDiffRevertEdits(
      modified,
      revertEditsForRangeMappings(diffs, _model.originalSource),
    );
  }

  /// `diffEditorWidget.ts` `revertFocusedRangeMappings()`: the modified editor
  /// must have text focus (`hasTextFocus()`), and the mappings intersecting its
  /// selection (or the collapsed cursor) are reverted.
  bool _revertFocusedRangeMappings() {
    final MonacoEditorController? modified = _modifiedController;
    if (modified == null || !_modifiedPaneFocused) return false;
    return applyDiffRevertEdits(
      modified,
      revertEditsForFocusedRangeMappings(
        mappings: _model.changes,
        originalLines: _model.originalSource,
        selectionRange: modified.primarySelection.getRange(),
      ),
    );
  }

  /// Content edits inside an inner editor (upstream `onDidChangeModelContent`
  /// → recompute the diff). Coalesced to one rebuild per frame.
  void _onControllerChanged(MonacoEditorChange change) {
    // `setActiveMovedTextFromCursor` (`movedBlocksLinesFeature.ts:215-250`) runs
    // whenever the cursor of the last focused editor moves; it clears the compare
    // selection when the cursor no longer sits in that move. A pure selection
    // change therefore has to reach the compare state even though it does not
    // recompute the diff.
    if (change.selection && !change.content && !change.model) {
      _scheduleMovedTextFromCursor();
      return;
    }
    if (!change.content && !change.model) return;
    // Upstream `hideUnchangedRegionsFeature.ts` derives `_modifiedOutlineSource`
    // from `this._editors.modifiedModel.read(reader)`, so a model swap re-points
    // the breadcrumb source at the new modified model.
    if (change.model) _breadcrumbModelChanged = true;
    _rebuildNeeded = true;
    _scheduleRebuild();
  }

  /// Coalesced rebuild of the diff model (one per frame), used for content
  /// edits, model swaps and computation option pushes.
  void _scheduleRebuild() {
    if (!mounted || _rebuildScheduled) return;
    _rebuildScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rebuildScheduled = false;
      if (!mounted) return;
      if (_breadcrumbModelChanged) {
        _breadcrumbModelChanged = false;
        _resolveBreadcrumbs();
      }
      if (!_rebuildNeeded) return;
      setState(_rebuild);
    });
  }

  bool _cursorSyncScheduled = false;

  /// Coalesced `setActiveMovedTextFromCursor` (one run per frame).
  void _scheduleMovedTextFromCursor() {
    if (!mounted || _cursorSyncScheduled) return;
    _cursorSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cursorSyncScheduled = false;
      if (!mounted) return;
      _applyMovedTextFromCursor();
    });
  }

  /// 1:1: `movedBlocksLinesFeature.ts:246-250`
  ///
  /// ```ts
  /// if (movedText !== m.movedTextToCompare.read(undefined)) {
  ///   m.movedTextToCompare.set(undefined, undefined);
  /// }
  /// m.setActiveMovedText(movedText);
  /// ```
  ///
  /// The port's `activeMovedText` is derived on demand
  /// ([_activeMovedText]), so only the clearing half has to be applied here.
  void _applyMovedTextFromCursor() {
    if (shouldExitCompareMove(
      movedTextToCompare: _movedTextToCompare,
      cursorMovedText: _cursorMovedText(),
    )) {
      _setMovedTextToCompare(null);
    }
  }

  // ---------------------------------------------------------------------------
  // Unchanged-region view state (`IDiffEditorViewState.modelState`)
  // ---------------------------------------------------------------------------

  /// Publishes the widget's collapse/reveal state to the facade's handle.
  ///
  /// 1:1: `DiffEditorViewModel.serializeState()` — the hidden modified range of
  /// every unchanged region (`UnchangedRegion.getHiddenModifiedRange`).
  DiffEditorModelState? _serializeModelState() {
    if (!_render.hideUnchangedRegions) {
      // Upstream `_unchangedRegions` is undefined while the feature is off, so
      // `collapsedRegions` is undefined too.
      return const DiffEditorModelState();
    }
    // Hidden areas include compact regions with no visible overlay.
    return DiffEditorModelState.fromHiddenModifiedRanges(
      _modifiedProjection?.hiddenRanges ?? const <LineRange>[],
    );
  }

  /// 1:1: `DiffEditorViewModel.restoreSerializedState(state)`.
  ///
  /// For every unchanged region, the first serialized range that intersects its
  /// `modifiedUnchangedRange` becomes its hidden modified range
  /// (`UnchangedRegion.setHiddenModifiedRange`), which this port expresses as
  /// the equivalent top/bottom reveal window.
  void _restoreModelState(DiffEditorModelState? state) {
    if (!mounted || !_render.hideUnchangedRegions) return;
    final List<LineRange> ranges =
        state?.collapsedLineRanges ?? const <LineRange>[];
    // 1:1: `restoreSerializedState` returns early without `regions`, and applies
    // only the serialized ranges — every region that does not intersect one of
    // them keeps its current hidden range (an empty list is therefore a no-op).
    if (ranges.isEmpty) return;
    setState(() {
      final _DiffComputationOptions computation = _computationOptions;
      for (final DiffHiddenRun hidden in _model.hiddenRuns(
        contextLineCount: computation.contextLineCount,
        minimumLineCount: computation.minimumLineCount,
      )) {
        _applySerializedHiddenRange(hidden, ranges);
      }
      _applyRender();
    });
  }

  void _applySerializedHiddenRange(
    DiffHiddenRun hidden,
    List<LineRange> ranges,
  ) {
    final LineRange? region = hidden.modifiedUnchangedRange;
    final LineRange? hiddenRange = hidden.hiddenModifiedRange;
    if (region == null || hiddenRange == null || hiddenRange.isEmpty) return;
    LineRange? match;
    for (final LineRange range in ranges) {
      if (region.intersect(range) != null) {
        match = range;
        break;
      }
    }
    if (match == null) return;
    // `UnchangedRegion.setHiddenModifiedRange`: the requested range becomes the
    // hidden window, clamped to the region's own hidden range.
    final int top = math.max(
      0,
      match.startLineNumber - hiddenRange.startLineNumber,
    );
    final int bottom = math.max(
      0,
      hiddenRange.endLineNumberExclusive - match.endLineNumberExclusive,
    );
    if (top + bottom >= hiddenRange.length) {
      // An empty hidden range means the region is fully revealed.
      _expanded.add(hidden.run.id);
      _revealed.remove(hidden.run.id);
    } else {
      // The run is expanded in the widget's default state; a partial hidden
      // window has to leave that set again (upstream's region list drops a
      // fully revealed region, this port keeps it in `_expanded`).
      _expanded.remove(hidden.run.id);
      _revealed[hidden.run.id] = DiffCollapseReveal(top: top, bottom: bottom);
    }
  }

  /// `DiffEditorWidget.collapseAllUnchangedRegions()`: every unchanged run
  /// collapses to its band (the widget's default state).
  void _collapseAllUnchangedRegions() {
    if (!mounted || !_render.hideUnchangedRegions) return;
    setState(() {
      _expanded.clear();
      _revealed.clear();
      _applyRender();
    });
  }

  /// `DiffEditorWidget.showAllUnchangedRegions()`: every unchanged run is
  /// revealed in full.
  void _showAllUnchangedRegions() {
    if (!mounted || !_render.hideUnchangedRegions) return;
    setState(() {
      _revealed.clear();
      final _DiffComputationOptions computation = _computationOptions;
      for (final DiffUnchangedRun run in _model.unchangedRuns(
        contextLineCount: computation.contextLineCount,
        minimumLineCount: computation.minimumLineCount,
      )) {
        _expanded.add(run.id);
      }
      _applyRender();
    });
  }

  /// The handle this widget registered with (if any), so [dispose] /
  /// `didUpdateWidget` detach only their own registration.
  DiffEditorModelStateHandle? _attachedModelStateHandle;

  void _attachModelStateHandle(DiffEditorModelStateHandle? handle) {
    _detachModelStateHandle();
    if (handle == null) return;
    handle.attach(
      serialize: _serializeModelState,
      restore: _restoreModelState,
      collapseAllUnchangedRegions: _collapseAllUnchangedRegions,
      showAllUnchangedRegions: _showAllUnchangedRegions,
    );
    _attachedModelStateHandle = handle;
  }

  void _detachModelStateHandle() {
    final DiffEditorModelStateHandle? handle = _attachedModelStateHandle;
    _attachedModelStateHandle = null;
    handle?.detach();
  }

  /// The compare handle this widget registered with (if any); see
  /// [_attachModelStateHandle] for the same ownership rule.
  DiffMovedBlockCompareHandle? _attachedCompareHandle;

  /// The handle the widget reads/writes; a private one when the host passed
  /// none, so the `Compare` action and `diffEditor.exitCompareMove` always work.
  DiffMovedBlockCompareHandle? _ownedCompareHandle;

  void _attachMovedBlockCompareHandle(DiffMovedBlockCompareHandle? handle) {
    _detachMovedBlockCompareHandle();
    final DiffMovedBlockCompareHandle target =
        handle ?? (_ownedCompareHandle ??= DiffMovedBlockCompareHandle());
    target.attach(
      read: () => _movedTextToCompare,
      write: _setMovedTextToCompare,
    );
    _attachedCompareHandle = target;
  }

  void _detachMovedBlockCompareHandle() {
    _attachedCompareHandle?.detach();
    _attachedCompareHandle = null;
  }

  /// `DiffEditorViewModel.movedTextToCompare.set(value, tx)`, followed by the
  /// re-render that consumes it (`diffEditorDecorations.ts` compare branch, the
  /// `Compare` action's checked state and `comparingMovedCode`).
  void _setMovedTextToCompare(MovedText? value) {
    if (identical(value, _movedTextToCompare)) return;
    if (!mounted) {
      _movedTextToCompare = value;
      return;
    }
    setState(() {
      _movedTextToCompare = value;
      _applyRender();
    });
  }

  /// The `Compare` action's `run()`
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
  /// `this._editor.focus()` is the overlay's own inner editor (the pane the
  /// action belongs to); the port's equivalent is handing keyboard focus to the
  /// diff widget, which then routes it to that pane's editor.
  void _toggleCompareMove(MovedText move) {
    _focusNode.requestFocus();
    _setMovedTextToCompare(
      toggledMovedTextToCompare(_movedTextToCompare, move),
    );
  }

  /// `DiffEditorWidget.exitCompareMove()`
  /// (`model.movedTextToCompare.set(undefined, undefined)`).
  void _exitCompareMove() {
    if (_movedTextToCompare == null) return;
    _setMovedTextToCompare(null);
  }

  /// Drops the compare selection once the layout became inline.
  ///
  /// `diffEditorOptions.ts` derives `showMoves = experimental.showMoves &&
  /// renderSideBySide`, so a width-driven switch to the inline layout makes the
  /// diff computer return no moves at all; `diffEditorViewModel.ts` then sets
  /// `movedTextToCompare` to `undefined` when the selection can no longer be
  /// found in the new move list. The port computes moves from the *option* only
  /// (so a resize does not recompute the diff), which is why this runs from the
  /// build callback: it is scheduled for after the frame because the build
  /// itself must not call `setState`.
  void _scheduleExitCompareMoveForInlineLayout() {
    if (_inlineExitScheduled) return;
    _inlineExitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inlineExitScheduled = false;
      if (!mounted) return;
      if (!_layout.renderSideBySide) _exitCompareMove();
    });
  }

  bool _inlineExitScheduled = false;

  @override
  void didUpdateWidget(SemiDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Render-class options come from the attached handle when there is one
    // (upstream reads the shared `DiffEditorOptions` observables), so the
    // before/after comparison below resolves both sides instead of comparing
    // the props. The handle's previous value is captured before re-attaching.
    final DiffEditorOptions? previouslyPushed = _pushedDiffOptions;

    if (!identical(oldWidget.diffOptionsHandle, widget.diffOptionsHandle)) {
      _attachDiffOptionsHandle(widget.diffOptionsHandle);
    }

    final bool textChanged =
        oldWidget.originalText != widget.originalText ||
        oldWidget.modifiedText != widget.modifiedText;
    final bool controllersSwapped =
        !identical(oldWidget.originalController, widget.originalController) ||
        !identical(oldWidget.modifiedController, widget.modifiedController);
    // `diffEditorViewModel.ts` recomputes when `ignoreTrimWhitespace`,
    // `maxComputationTimeMs` or `showMoves` change (and `diffAlgorithm` selects
    // the computer); these inputs come from the shared options handle while one
    // is attached, else from the matching props. With no moves left the compare
    // selection is dropped by the `movedTextToCompare` re-mapping in
    // [_applyRender].
    final bool algorithmChanged =
        _lastComputedComputation != _computationOptions;
    final _RenderOptions renderBefore = _resolveRenderOptions(
      oldWidget,
      previouslyPushed,
    );
    final _RenderOptions renderAfter = _render;
    // `diffEditor.experimental.showEmptyDecorations` and
    // `diffEditor.renderIndicators` only change the emitted decorations / margin
    // signs (`diffEditorDecorations.ts` / `diffEditorViewZones.ts`), so they
    // re-render without recomputing the diff.
    final bool decorationsChanged =
        renderBefore.showEmptyDecorations != renderAfter.showEmptyDecorations ||
        renderBefore.renderIndicators != renderAfter.renderIndicators;
    final bool styleChanged =
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.lineHeight != widget.lineHeight ||
        oldWidget.fontFamily != widget.fontFamily;
    final bool collapseChanged =
        renderBefore.hideUnchangedRegions != renderAfter.hideUnchangedRegions ||
        oldWidget.persistentCollapseControl !=
            widget.persistentCollapseControl ||
        renderBefore.compactMode != renderAfter.compactMode;
    final bool themeChanged =
        oldWidget.theme != widget.theme ||
        oldWidget.diffTheme != widget.diffTheme;
    final bool modeChanged =
        oldWidget.renderSideBySide != widget.renderSideBySide ||
        oldWidget.renderSideBySideInlineBreakpoint !=
            widget.renderSideBySideInlineBreakpoint ||
        oldWidget.useInlineViewWhenSpaceIsLimited !=
            widget.useInlineViewWhenSpaceIsLimited ||
        renderBefore.compactMode != renderAfter.compactMode;
    final bool hideOriginalLineNumbersChanged =
        renderBefore.hideOriginalLineNumbers !=
        renderAfter.hideOriginalLineNumbers;
    // `diffEditor.experimental.useTrueInlineView` only changes the emitted
    // inline rendering (and the compact-mode simple-diff verdict), so it
    // re-renders without recomputing the diff.
    final bool trueInlineViewChanged =
        oldWidget.useTrueInlineView != widget.useTrueInlineView;
    // `diffEditorWidget.ts` derives `_accessibleDiffViewerVisible`.
    final bool viewerOnlyChanged =
        renderBefore.onlyShowAccessibleDiffViewer !=
        renderAfter.onlyShowAccessibleDiffViewer;
    // `DiffEditorEditors._updateAriaLabel` (`diffEditorEditors.ts`).
    final bool accessibilityVerboseChanged =
        renderBefore.accessibilityVerbose != renderAfter.accessibilityVerbose;
    // `features/revertButtonsFeature.ts` / `features/gutterFeature.ts`:
    // `shouldRenderOldRevertArrows` / `shouldRenderGutterMenu`.
    final bool revertAffordanceChanged =
        renderBefore.renderMarginRevertIcon !=
            renderAfter.renderMarginRevertIcon ||
        renderBefore.renderGutterMenu != renderAfter.renderGutterMenu;
    // `SashLayout` (`diffEditorSash.ts`) reads `enableSplitViewResizing` and
    // `splitViewDefaultRatio`; a new default ratio drops a dragged ratio.
    final bool sashChanged =
        renderBefore.enableSplitViewResizing !=
            renderAfter.enableSplitViewResizing ||
        renderBefore.splitViewDefaultRatio != renderAfter.splitViewDefaultRatio;
    // `wordWrapOverride1 = diffWordWrap` on both inner editors.
    final bool diffWordWrapChanged =
        renderBefore.diffWordWrap != renderAfter.diffWordWrap;
    final bool breadcrumbInputChanged =
        oldWidget.symbolProvider != widget.symbolProvider ||
        oldWidget.symbolService != widget.symbolService ||
        oldWidget.breadcrumbsSource != widget.breadcrumbsSource ||
        oldWidget.modifiedText != widget.modifiedText ||
        oldWidget.languageId != widget.languageId ||
        controllersSwapped;

    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      final EditorScrollState previousScroll = _scroll;
      previousScroll.dimensionsListenable.removeListener(
        _onScrollDimensionsChanged,
      );
      _originalContentWidth = null;
      _modifiedContentWidth = null;
      _ownedScroll?.dispose();
      _ownedScroll = null;
      _scroll.dimensionsListenable.addListener(_onScrollDimensionsChanged);
    }

    if (!identical(oldWidget.layoutController, widget.layoutController)) {
      _detachLayout();
      _ownsLayout = widget.layoutController == null;
      _attachLayout(widget.layoutController ?? DiffEditorLayoutController());
      _layout.setSimpleDiff(
        isSimpleLineDiff(
          _model.changes,
          supportsTrueDiffRendering: widget.useTrueInlineView,
        ),
        notify: false,
      );
      _finishSmoothResize();
      _resizeLastWidth = null;
    } else {
      _layout.configureLayout(
        renderSideBySide: widget.renderSideBySide,
        useInlineViewWhenSpaceIsLimited: widget.useInlineViewWhenSpaceIsLimited,
        renderSideBySideInlineBreakpoint:
            widget.renderSideBySideInlineBreakpoint,
        compactMode: _render.compactMode,
        notify: false,
      );
    }

    if (!identical(oldWidget.modelStateHandle, widget.modelStateHandle)) {
      _attachModelStateHandle(widget.modelStateHandle);
    }

    if (!identical(oldWidget.contentSizeHandle, widget.contentSizeHandle)) {
      _attachContentSizeHandle(widget.contentSizeHandle);
      _originalContentWidth = null;
      _modifiedContentWidth = null;
      _reportContentSize();
    }

    if (!identical(
      oldWidget.movedBlockCompareHandle,
      widget.movedBlockCompareHandle,
    )) {
      _attachMovedBlockCompareHandle(widget.movedBlockCompareHandle);
    }

    // Inner editor lifecycle: a host may swap the controllers (upstream
    // `IDiffEditor.getOriginalEditor()` / `getModifiedEditor()` stay stable, but
    // the port lets a host hand over its own pair), and the widget-owned ones
    // follow the text/options props.
    if (controllersSwapped) {
      _attachControllers(widget.originalController, widget.modifiedController);
    } else if (_ownsControllers) {
      final MonacoEditorController original = _originalController!;
      final MonacoEditorController modified = _modifiedController!;
      if (oldWidget.originalText != widget.originalText) {
        original.value = _normalizedOriginalText();
      }
      if (oldWidget.modifiedText != widget.modifiedText) {
        modified.value = _normalizedModifiedText();
      }
      if (oldWidget.languageId != widget.languageId) {
        original.languageId = widget.languageId;
        modified.languageId = widget.languageId;
      }
      if (oldWidget.readOnly != widget.readOnly ||
          oldWidget.originalEditable != widget.originalEditable) {
        // `diffEditorEditors.ts`: original `readOnly = !originalEditable`;
        // modified keeps the editor `readOnly` option.
        original.options = original.options.copyWith(
          readOnly: !widget.originalEditable,
        );
        modified.options = modified.options.copyWith(readOnly: widget.readOnly);
      }
    }

    if (diffWordWrapChanged) _applyDiffWordWrap();

    if (viewerOnlyChanged) {
      if (renderAfter.onlyShowAccessibleDiffViewer) {
        _showAccessibleViewerOnly();
      } else {
        _viewerVisible = false;
        _accessibleGroups = const <DiffAccessibleGroup>[];
      }
    }

    if (sashChanged) _sashRatio = null;

    if (textChanged || algorithmChanged) {
      if (styleChanged) _measure();
      _rebuild();
    } else if (styleChanged ||
        themeChanged ||
        decorationsChanged ||
        collapseChanged ||
        modeChanged ||
        hideOriginalLineNumbersChanged ||
        trueInlineViewChanged ||
        accessibilityVerboseChanged ||
        revertAffordanceChanged ||
        sashChanged) {
      if (styleChanged || themeChanged) _measure();
      if (collapseChanged || modeChanged) _clearCollapseState();
      if (themeChanged ||
          decorationsChanged ||
          collapseChanged ||
          modeChanged ||
          hideOriginalLineNumbersChanged ||
          trueInlineViewChanged) {
        _applyRender();
      }
    }

    if (breadcrumbInputChanged) _resolveBreadcrumbs();

    // `diffEditorEditors.ts:128-137` reports a new content size whenever an
    // inner editor's content size changes (text edit, resize, option change).
    // The panes re-report their `onContentWidthChanged` after this rebuild;
    // a text/controller/style change also invalidates the cached per-pane
    // widths so the estimate (or the next pane report) is recomputed.
    if (textChanged ||
        controllersSwapped ||
        styleChanged ||
        themeChanged ||
        modeChanged ||
        diffWordWrapChanged ||
        oldWidget.verticalScrollbarSize != widget.verticalScrollbarSize) {
      if (textChanged || controllersSwapped) {
        _originalContentWidth = null;
        _modifiedContentWidth = null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportContentSize());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _onGlobalPointerEvent,
    );
    _detachDiffOptionsHandle();
    _detachModelStateHandle();
    _detachContentSizeHandle();
    _scroll.dimensionsListenable.removeListener(_onScrollDimensionsChanged);
    _detachMovedBlockCompareHandle();
    _detachLayout();
    _detachControllers();
    _focusNode.dispose();
    _originalEditorFocusNode.dispose();
    _modifiedEditorFocusNode.dispose();
    _unifiedDocument?.dispose();
    _ownedScroll?.dispose();
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    _symbolController?.dispose();
    _symbolController = null;
    diffBreadcrumbsSourceFactoryListenable.removeListener(
      _onBreadcrumbsFactoryChanged,
    );
    _breadcrumbDocument?.dispose();
    _breadcrumbDocument = null;
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
    super.dispose();
  }

  /// The current `editor.zoomLevel` of this diff editor, clamped to
  /// `-5..20` exactly like `EditorZoom.setZoomLevel` (`editorZoom.ts:26`).
  ///
  /// Upstream this lives in the global `EditorZoom` singleton that every
  /// editor's configuration observes (`editorConfiguration.ts:94`), so a
  /// zoom started in one pane also resizes the other; the port has no
  /// global zoom, so the diff editor owns one level shared by its panes.
  int _zoomLevel = 0;

  /// One `mouseWheelZoom` step (+1 zooms in), the port's `EditorZoom`
  /// mutation (`mouseHandler.ts:161-163,182`).
  void _zoomBy(double steps) {
    final int next = (_zoomLevel + steps.round()).clamp(-5, 20);
    if (next == _zoomLevel) return;
    setState(() {
      _zoomLevel = next;
      _measure();
    });
  }

  void _measure() {
    final String family = widget.fontFamily ?? _defaultMonospaceFamily;
    final List<String>? fallback = widget.fontFamily == null
        ? _defaultMonospaceFallback
        : null;
    // `fontInfo.ts:48`: `1 + EditorZoom.getZoomLevel() * 0.1`.
    final double zoomMultiplier = 1 + _zoomLevel * 0.1;
    final double fontSize = widget.fontSize * zoomMultiplier;

    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: fontSize,
      height: 1.0,
      color: widget.theme.colors.foreground,
    );

    _metrics = EditorLineMetrics.resolve(
      fontSize: widget.fontSize,
      lineHeight: widget.lineHeight,
      measuredCharWidth: measureCharWidth(
        fontSize: fontSize,
        fontFamily: family,
        fontFamilyFallback: fallback,
      ),
      zoomLevelMultiplier: zoomMultiplier,
    );
  }

  void _rebuild() {
    // Upstream computes the diff from the inner editors' models
    // (`_editors.modifiedModel` / `originalModel`); the widget-owned controllers
    // and host-provided controllers are both read through their documents.
    final _DiffComputationOptions computation = _computationOptions;
    _lastComputedComputation = computation;
    _rebuildNeeded = false;
    _model = DiffModel.compute(
      originalLines: _toLines(_originalText),
      modifiedLines: _toLines(_modifiedText),
      ignoreTrimWhitespace: computation.ignoreTrimWhitespace,
      maxComputationTimeMs: computation.maxComputationTimeMs,
      diffAlgorithm: computation.diffAlgorithm,
      // `diffEditorOptions.ts` derives `showMoves = experimental.showMoves &&
      // renderSideBySide` and `diffEditorViewModel.ts` forwards it as
      // `computeMoves`. Upstream computes the diff in a worker when the models
      // change, so a width-driven layout switch does not re-run the computer;
      // the port therefore computes moves whenever the option is on (a cheap
      // extra pass) and only *renders* them in the side-by-side layout, which
      // keeps the data available across a resize without recomputing the diff.
      computeMoves: computation.showMoves,
    );
    _changeIndex = -1;
    _viewerVisible = false;
    _accessibleGroups = const <DiffAccessibleGroup>[];
    _clearCollapseState();
    _applyRender();
    if (_render.onlyShowAccessibleDiffViewer) _showAccessibleViewerOnly();
    _notifyDiffUpdated();
  }

  /// Upstream `DiffEditorWidget.onDidUpdateDiff` (`_diffValue` observable):
  /// fired once per committed recompute of the diff state, not per render.
  ///
  /// Delivered in a microtask because [SemiDiffEditor] computes synchronously:
  /// the initial `initState` computation and a `didUpdateWidget` recompute run
  /// inside the build phase, where a host's `setState` in the callback would be
  /// illegal. Upstream's worker round trip is asynchronous too.
  void _notifyDiffUpdated() {
    if (widget.onDidUpdateDiff == null) return;
    scheduleMicrotask(() {
      if (!mounted) return;
      widget.onDidUpdateDiff?.call();
    });
  }

  /// `onlyShowAccessibleDiffViewer`: force the viewer open with the current
  /// change groups, mirroring upstream's derived
  /// `_accessibleDiffViewerVisible` (always `true` when the option is on).
  void _showAccessibleViewerOnly() {
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _model.changes,
      originalLineCount: _model.originalSource.length,
      modifiedLineCount: _model.modifiedSource.length,
    );
    _accessibleGroups = groups;
    _viewerGroupIndex = 0;
    _viewerElementIndex = 0;
    _viewerVisible = true;
    if (groups.isNotEmpty) {
      _changeIndex = groups.first.changeIndexes.first;
    }
  }

  void _clearCollapseState() {
    _expanded.clear();
    _revealed.clear();
  }

  void _applyRender() {
    _unifiedDocument?.dispose();
    _unifiedDocument = null;

    // `diffEditorViewModel.ts` re-maps the compare selection onto the recomputed
    // diff (three identical blocks in `_diffProvider`, e.g. lines 235-236):
    //
    // ```ts
    // const currentSyncedMovedText = this.movedTextToCompare.get();
    // this.movedTextToCompare.set(currentSyncedMovedText
    //   ? this._lastDiff!.moves.find(m =>
    //       m.lineRangeMapping.modified.intersect(currentSyncedMovedText.lineRangeMapping.modified))
    //   : undefined, tx);
    // ```
    if (_movedTextToCompare != null) {
      _movedTextToCompare = syncedMovedTextToCompare(
        movedTextToCompare: _movedTextToCompare,
        moves: _model.moves,
      );
    }

    // The side-by-side layout is an **editor-space projection**: alignment
    // spacer view zones, hidden unchanged regions and band placeholder zones
    // (upstream `diffEditorViewZones.ts` / `hideUnchangedRegionsFeature.ts`).
    // Both layouts are built up front because the width-based inline switch
    // happens inside `LayoutBuilder`.
    final _RenderOptions render = _render;
    final _DiffComputationOptions computation = _computationOptions;
    // `inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
    // compactMode` (`diffEditorOptions.ts`).
    final bool hideOriginalNumbers =
        render.hideOriginalLineNumbers || render.compactMode;
    final projections = buildDiffEditorSideProjections(
      model: _model,
      theme: _diffTheme,
      lineHeight: _metrics.lineHeight,
      hideUnchangedRegions: render.hideUnchangedRegions,
      showEmptyDecorations: render.showEmptyDecorations,
      contextLineCount: computation.contextLineCount,
      minimumLineCount: computation.minimumLineCount,
      expanded: _expanded,
      revealed: _revealed,
      persistentCollapseControl: widget.persistentCollapseControl,
      compactMode: render.compactMode,
      movedBlocks: _movedBlockPlaceholders(),
      movedTextToCompare: _movedTextToCompare,
      // `diffEditorOptions.ts` derives `showMoves = experimental.showMoves &&
      // renderSideBySide`; a compare selection can only be created through a
      // moved block's `Compare` action, which only exists while moves are shown.
      // The port's facade handle can set one directly, so the alignment padding
      // is gated explicitly (the moved-block placeholders are built from the
      // option alone, see [_movedBlockPlaceholders]).
      alignComparedMove:
          _computationOptions.showMoves && _layout.renderSideBySide,
      // `getTopForLineNumber(line, true)` padding only: the cap of the inserted
      // padding is expressed against the shared panes' measured viewport.
      viewportHeight: _scroll.viewportHeight,
    );
    _originalProjection = projections.original;
    _modifiedProjection = projections.modified;
    _sideRows = _model.render(
      theme: _diffTheme,
      hideUnchangedRegions: render.hideUnchangedRegions,
      contextLineCount: computation.contextLineCount,
      minimumLineCount: computation.minimumLineCount,
      expanded: _expanded,
      revealed: _revealed,
      persistentCollapseControl: widget.persistentCollapseControl,
      compactMode: render.compactMode,
    );

    final UnifiedDiffRender unified = _model.renderUnified(
      theme: _diffTheme,
      hideUnchangedRegions: render.hideUnchangedRegions,
      showEmptyDecorations: render.showEmptyDecorations,
      contextLineCount: computation.contextLineCount,
      minimumLineCount: computation.minimumLineCount,
      expanded: _expanded,
      revealed: _revealed,
      persistentCollapseControl: widget.persistentCollapseControl,
      compactMode: render.compactMode,
      hideOriginalLineNumbers: hideOriginalNumbers,
      // Upstream applies `useTrueInlineView` only in the inline layout
      // (`useTrueInlineDiffRendering = !renderSideBySide && ...`); the unified
      // render is only displayed while the effective layout is inline, so the
      // gate is the display itself.
      useTrueInlineView: widget.useTrueInlineView,
    );
    _unifiedRender = unified;
    _unifiedDocument = Document.create(unified.text.join('\n'));
    // The inline layout's real projection: the modified pane's model-space
    // projection plus the deleted-code view zones (`diffEditorViewZones.ts`'s
    // `!renderSideBySide` branch). The modified side already carries the
    // `hideUnchangedRegionsFeature.ts` hidden ranges / band zones and the
    // `diffEditorDecorations.ts` decorations, which are layout-independent.
    _inlineProjection = buildDiffEditorInlineProjection(
      model: _model,
      unified: unified,
      modified: _modifiedProjection!,
      lineHeight: _metrics.lineHeight,
      persistentCollapseControl: widget.persistentCollapseControl,
      compactMode: render.compactMode,
      // `inlineViewHideOriginalLineNumbers` (`hideOriginalLineNumbers ||
      // compactMode`): the port hides the deleted-code margin numbers with the
      // same gate the display renderer used.
      hideOriginalLineNumbers: hideOriginalNumbers,
    );
    // Compact mode only forces inline for a simple diff (upstream
    // `shouldRenderInlineViewInSmartMode` / `isSimpleDiff`).
    _layout.setSimpleDiff(
      isSimpleLineDiff(
        _model.changes,
        supportsTrueDiffRendering: widget.useTrueInlineView,
      ),
      notify: false,
    );
  }

  /// 1:1: the model normalises every line ending to `\n`.
  static List<String> _toLines(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

  /// `EditorLayoutInfoComputer`: the digit column depends on the individual
  /// model's line count and options. Signs occupy a separate decoration lane.
  double _lineNumbersWidth({required bool isOriginal, int? lineCount}) {
    final MonacoEditorOptions options =
        (isOriginal ? _originalController : _modifiedController)?.options ??
        MonacoEditorOptions.defaults;
    if (!widget.showLineNumbers || !options.lineNumbersEnabled) return 0;
    final int lines =
        lineCount ??
        (isOriginal ? _model.originalSource : _model.modifiedSource).length;
    final int digitCount = math.max(
      math.max(1, lines.toString().length),
      options.lineNumbersMinChars,
    );
    final double perDigit = measureDigitWidth(
      // The digits scale with the zoom like the rows beside them
      // (`fontInfo.ts:48`), the same rule `SemiCodeView._gutterWidth` uses.
      fontSize: widget.fontSize * (1 + _zoomLevel * 0.1),
      fontFamily: _textStyle.fontFamily,
      fontFamilyFallback: _textStyle.fontFamilyFallback,
    );
    return (digitCount * perDigit).roundToDouble();
  }

  double _gutterWidth({required bool isOriginal, int? lineCount}) {
    final double numbers = _lineNumbersWidth(
      isOriginal: isOriginal,
      lineCount: lineCount,
    );
    return numbers == 0 ? 0 : numbers + diffSignColumnWidth;
  }

  /// `editor.lineNumbers` of the inline/fallback pane (the modified editor's
  /// options), used by the `DiffPane` fallback gutter.
  MonacoLineNumbers get _fallbackLineNumbersMode =>
      (_modifiedController?.options ?? MonacoEditorOptions.defaults)
          .lineNumbers;

  /// `lineNumbers.renderFn` of the fallback pane (the modified editor's
  /// options), used when the mode is Custom.
  LineNumberRenderFn? get _fallbackLineNumberRenderFn =>
      (_modifiedController?.options ?? MonacoEditorOptions.defaults)
          .lineNumbersRenderFn;

  /// Primary cursor model line of the fallback pane's document.
  int? get _fallbackCursorLine =>
      _modifiedController?.primarySelection.getPosition().lineNumber;

  /// `editor.renderFinalNewline` of the fallback pane (the modified editor's
  /// options).
  MonacoRenderFinalNewline get _fallbackRenderFinalNewline =>
      (_modifiedController?.options ?? MonacoEditorOptions.defaults)
          .renderFinalNewline;

  /// Whether the fallback pane's final modified line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  bool get _fallbackFinalLineIsEmpty {
    final Document? document = _modifiedController?.model;
    if (document == null) return false;
    final int lines = document.getLineCount();
    return lines >= 1 && document.getLineLength(lines) == 0;
  }

  void _expand(int id) {
    setState(() {
      _expanded.add(id);
      _revealed.remove(id);
      _applyRender();
    });
  }

  /// 1:1-ish with `UnchangedRegion.showMoreAbove` / `showMoreBelow`: reveal up
  /// to [SemiDiffEditor.revealLineCount] more lines at the top or bottom of the
  /// hidden run while keeping the middle (and its band) collapsed. Once the
  /// remaining hidden count is consumed the run is fully expanded and the band
  /// disappears.
  void _revealMore(DiffCollapsedBand band, {required bool above}) {
    // `UnchangedRegion.showMoreAbove` / `showMoreBelow` read
    // `hideUnchangedRegionsRevealLineCount` at interaction time
    // (`hideUnchangedRegionsFeature.ts`), i.e. the current option value.
    final int step = _render.revealLineCount;
    if (step <= 0 || band.hiddenLineCount <= 0) return;
    int revealed = 0;
    setState(() {
      final int remaining = band.hiddenLineCount;
      final int count = math.min(step, remaining);
      revealed = count;
      if (count >= remaining) {
        _expanded.add(band.expandId);
        _revealed.remove(band.expandId);
      } else {
        final DiffCollapseReveal current =
            _revealed[band.expandId] ?? DiffCollapseReveal.none;
        _revealed[band.expandId] = above
            ? current.copyWith(top: current.top + count)
            : current.copyWith(bottom: current.bottom + count);
      }
      _applyRender();
    });
    if (!above && revealed > 0) {
      // 1:1-ish with `_runWithLowerScrollAnchor`: rows inserted below the band
      // shift the rest of the document down, so move the shared scroll offset
      // down by the same amount to keep the content below the region steady.
      // Both panes share the offset, so their alignment is unaffected. Run
      // after layout so the new content height is already reflected.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(
          top: _scroll.scrollTop + revealed * _metrics.lineHeight,
        );
      });
    }
  }

  String _normalizedModifiedText() => _toLines(widget.modifiedText).join('\n');

  String _normalizedOriginalText() => _toLines(widget.originalText).join('\n');

  /// Current text of one pane: the inner editor's document when the widget owns
  /// the controller (upstream reads `_editors.originalModel` /
  /// `_editors.modifiedModel`).
  String get _originalText =>
      _originalController?.value ?? _normalizedOriginalText();

  String get _modifiedText =>
      _modifiedController?.value ?? _normalizedModifiedText();

  /// The modified **model** text the breadcrumb source is built from.
  ///
  /// 1:1: `hideUnchangedRegionsFeature.ts` derives `_modifiedOutlineSource` from
  /// `this._editors.modifiedModel.read(reader)` — the current model, not the
  /// widget's `modifiedText` prop — so after a model swap (e.g.
  /// `MonacoDiffEditor.setModel`) the source follows the new document.
  String get _breadcrumbModifiedText => _toLines(_modifiedText).join('\n');

  /// Loads breadcrumbs for the modified document.
  ///
  /// Precedence:
  ///   1. an explicit [SemiDiffEditor.breadcrumbsSource] (used directly by the
  ///      build, so nothing is loaded here);
  ///   2. the per-widget [SemiDiffEditor.symbolService] / [symbolProvider];
  ///   3. the global [diffBreadcrumbsSourceFactory] (`setBreadcrumbsSourceFactory`).
  ///
  /// The visible source stays `null` until it arrives, matching upstream's
  /// `_currentModel` being `undefined` before the outline resolves. The global
  /// factory receives the modified document: upstream builds
  /// `_modifiedOutlineSource` from `_editors.modifiedModel` and queries the
  /// modified hidden range for both panes.
  void _resolveBreadcrumbs() {
    final DocumentSymbolProvider? provider = widget.symbolProvider;
    final DocumentSymbolService? service = widget.symbolService;
    final DiffBreadcrumbsSourceFactory? factory = diffBreadcrumbsSourceFactory;
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    final int request = ++_breadcrumbRequest;
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
    _symbolController?.dispose();
    _symbolController = null;
    _breadcrumbDocument?.dispose();
    _breadcrumbDocument = null;
    // A per-widget source is read directly by `_breadcrumbs`; like upstream's
    // `!factory` case there is nothing to create.
    if (widget.breadcrumbsSource != null) return;
    if (provider == null && service == null && factory == null) {
      return;
    }
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _breadcrumbToken = tokenSource;
    final Future<DiffEditorBreadcrumbsSource?> future;
    if (service != null) {
      final MonacoEditorController controller = _symbolController ??=
          MonacoEditorController(languageId: widget.languageId);
      controller
        ..languageId = widget.languageId
        ..value = _breadcrumbModifiedText;
      future = loadDiffBreadcrumbsFromService(
        service: service,
        controller: controller,
        token: tokenSource.token,
      );
    } else if (provider != null) {
      final Document symbolsDocument = Document.create(_breadcrumbModifiedText);
      future = loadDiffBreadcrumbsFromProvider(
        provider: provider,
        document: symbolsDocument,
        token: tokenSource.token,
      ).whenComplete(symbolsDocument.dispose);
    } else {
      // Global factory: hand it the raw modified model (not the display
      // document, whose rows include collapsed placeholders). The editor owns
      // the snapshot until the next resolution / dispose because the source may
      // keep reading it.
      final Document symbolsDocument = _breadcrumbDocument = Document.create(
        _breadcrumbModifiedText,
      );
      future = Future<DiffEditorBreadcrumbsSource?>.sync(
        () => factory!(symbolsDocument, widget.languageId),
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

  /// 1:1 with upstream breadcrumb reveal: clicking a breadcrumb calls
  /// `ensureModifiedLineIsVisible(line, RevealPreference.FromBottom)`, which
  /// runs `UnchangedRegion.showModifiedLine` and therefore reveals just enough
  /// hidden rows from the bottom of the region to show the target line. Like
  /// upstream's `CollapsedCodeOverlayWidget` handler, that is the *only* effect:
  /// the editor does not scroll, and the original pane uses the same modified
  /// line (the overlay always calls `_revealModifiedHiddenLine`), not a line
  /// mapped to original coordinates.
  ///
  /// The breadcrumb item is in modified coordinates (the outline is always the
  /// modified one). `k` is the item's offset inside the *currently hidden*
  /// modified range; rows `k..hiddenCount-1` become visible, the rows before
  /// `k` stay collapsed and the band stays visible until the whole window is
  /// consumed. Because both panes share the row-aligned hidden window, both
  /// keep the same hidden row count.
  void _revealBreadcrumb(DiffCollapsedBand band, DiffBreadcrumbItem item) {
    final LineRange? modifiedHidden = band.hiddenModifiedRange;
    if (modifiedHidden == null || band.hiddenLineCount <= 0) return;
    final int hiddenCount = band.hiddenLineCount;
    final int k = (item.startLineNumber - modifiedHidden.startLineNumber).clamp(
      0,
      hiddenCount - 1,
    );
    final int baseCount = band.revealedTop + hiddenCount + band.revealedBottom;
    final int top = band.revealedTop;
    final int bottom = band.revealedBottom + (hiddenCount - k);
    setState(() {
      if (top + bottom >= baseCount) {
        _expanded.add(band.expandId);
        _revealed.remove(band.expandId);
      } else {
        _revealed[band.expandId] = DiffCollapseReveal(top: top, bottom: bottom);
      }
      _applyRender();
    });
  }

  // ---------------------------------------------------------------------------
  // Read-only navigation + accessible diff viewer
  // ---------------------------------------------------------------------------

  /// Display rows of the inline/unified layout.
  ///
  /// The side-by-side panes are real editors over the model documents, so they
  /// have no display-row list; their collapses come from the model-space
  /// projections ([_originalProjection] / [_modifiedProjection]).
  List<DiffRow> get _currentRows => _unifiedRender?.rows ?? const <DiffRow>[];

  List<DiffCollapsedBand> get _currentBands => _lastSideBySide
      ? <DiffCollapsedBand>[
          for (final DiffBandZone zone
              in _originalProjection?.bands ?? const <DiffBandZone>[])
            zone.band,
        ]
      : (_unifiedRender?.collapsedBands ?? const <DiffCollapsedBand>[]);

  int _groupForChange(List<DiffAccessibleGroup> groups, int changeIndex) {
    for (int i = 0; i < groups.length; i++) {
      if (groups[i].changeIndexes.contains(changeIndex)) return i;
    }
    return 0;
  }

  /// Opens the accessible diff viewer, optionally moving [delta] groups.
  ///
  /// Mirrors upstream `AccessibleDiffViewer.next` / `prev`: F7 opens the viewer
  /// without advancing when it is hidden (and advances one group when it is
  /// already visible); Shift+F7 opens it and moves to the previous group.
  void _openAccessibleDiffViewer({required int delta}) {
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _model.changes,
      originalLineCount: _model.originalSource.length,
      modifiedLineCount: _model.modifiedSource.length,
    );
    if (groups.isEmpty) return;
    if (_viewerVisible) {
      _applyViewerGroupDelta(groups, delta);
      return;
    }
    final int groupIndex = _groupForChange(groups, _changeIndex);
    setState(() {
      _accessibleGroups = groups;
      _viewerVisible = true;
      _viewerGroupIndex = groupIndex;
      _viewerElementIndex = 0;
    });
    if (delta != 0) _applyViewerGroupDelta(groups, delta);
  }

  void _applyViewerGroupDelta(List<DiffAccessibleGroup> groups, int delta) {
    if (groups.isEmpty) return;
    setState(() {
      _viewerGroupIndex = (_viewerGroupIndex + delta) % groups.length;
      _viewerElementIndex = 0;
      _changeIndex = groups[_viewerGroupIndex].changeIndexes.first;
    });
  }

  /// `AccessibleDiffViewerModelFromEditors.modifiedFocus()`: the close paths
  /// move focus to the modified inner editor (`accessibleDiffViewer.ts:230-239,
  /// 730-732`). The display-document `useTrueInlineView` fallback has no inner
  /// editor view, so it falls back to the diff editor's own focus anchor.
  void _focusModifiedEditor() {
    if (_lastSideBySide || !widget.useTrueInlineView) {
      _modifiedEditorFocusNode.requestFocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  /// Upstream `ViewModel` autorun (`accessibleDiffViewer.ts:173-181`):
  ///
  /// ```ts
  /// if (currentViewItem && currentViewItem.type !== LineType.Header) {
  ///   const lineNumber = currentViewItem.modifiedLineNumber
  ///     ?? currentViewItem.diff.modified.startLineNumber;
  ///   this._models.modifiedSetSelection(Range.fromPositions(new Position(lineNumber, 1)));
  /// }
  /// ```
  ///
  /// Header rows leave the selection untouched; removed rows select the
  /// change's modified start line, every other row its own modified line.
  void _syncViewerModifiedSelection() {
    final MonacoEditorController? modified = _modifiedController;
    if (modified == null || _accessibleGroups.isEmpty) return;
    final DiffAccessibleGroup group =
        _accessibleGroups[_viewerGroupIndex.clamp(
          0,
          _accessibleGroups.length - 1,
        )];
    final DiffAccessibleElement element =
        group.lines[_viewerElementIndex.clamp(0, group.lines.length - 1)];
    if (element.kind == DiffAccessibleElementKind.header) return;
    final int? line = _viewerModifiedLine(element);
    if (line == null || line < 1) return;
    final int lineCount = _model.modifiedSource.length;
    final int target = lineCount < 1 ? 1 : line.clamp(1, lineCount);
    modified.setSelections(<Selection>[
      Selection.collapsed(Position(target, 1)),
    ]);
  }

  /// The modified line upstream selects for a viewer row
  /// (`currentViewItem.modifiedLineNumber ?? currentViewItem.diff.modified.startLineNumber`).
  int? _viewerModifiedLine(DiffAccessibleElement element) {
    final int? rowLine = element.modifiedLineNumber;
    if (rowLine != null) return rowLine;
    final int? changeIndex = element.changeIndex;
    if (changeIndex == null ||
        changeIndex < 0 ||
        changeIndex >= _model.changes.length) {
      return null;
    }
    return _model.changes[changeIndex].modified.startLineNumber;
  }

  void _closeAccessibleDiffViewer() {
    // Upstream's viewer gets `shouldClose: !onlyShowAccessibleDiffViewer`.
    if (_render.onlyShowAccessibleDiffViewer) return;
    if (!_viewerVisible) return;
    setState(() => _viewerVisible = false);
    // The viewer's autofocus node is disposed with the panel; upstream's
    // `close()` calls `AccessibleDiffViewerModelFromEditors.modifiedFocus()`,
    // so keyboard input lands in the modified inner editor again (F7 / Alt+F5
    // keep working through its preview-key handler).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusModifiedEditor();
    });
  }

  void _moveViewerElement(int delta) {
    if (_accessibleGroups.isEmpty) return;
    final DiffAccessibleGroup group =
        _accessibleGroups[_viewerGroupIndex.clamp(
          0,
          _accessibleGroups.length - 1,
        )];
    final int next = (_viewerElementIndex + delta).clamp(
      0,
      group.lines.length - 1,
    );
    if (next != _viewerElementIndex) {
      setState(() => _viewerElementIndex = next);
      // Upstream's `currentElement` autorun (`accessibleDiffViewer.ts:173-181`)
      // selects the row's line in the modified editor.
      _syncViewerModifiedSelection();
    }
  }

  void _activateViewerElement() {
    if (_accessibleGroups.isEmpty) {
      _closeAccessibleDiffViewer();
      return;
    }
    final DiffAccessibleGroup group =
        _accessibleGroups[_viewerGroupIndex.clamp(
          0,
          _accessibleGroups.length - 1,
        )];
    final DiffAccessibleElement element =
        group.lines[_viewerElementIndex.clamp(0, group.lines.length - 1)];
    _revealViewerElement(element);
  }

  /// Closes the viewer and reveals the activated row in the panes.
  ///
  /// Header rows only close (upstream passes `undefined` to
  /// `modifiedReveal`); removed lines reveal the original line; added and
  /// unchanged lines reveal the modified line. Upstream's
  /// `originalReveal` / `modifiedReveal` (`accessibleDiffViewer.ts:217-228,
  /// 704-724`) also collapse the selection at `(line, 1)` and focus that inner
  /// editor; the reveal is centred like upstream `revealRangeInCenter`.
  void _revealViewerElement(DiffAccessibleElement element) {
    // `revealCurrentElementInEditor()` starts with `if (!this.canClose.get())
    // { return; }` — while `onlyShowAccessibleDiffViewer` forces the viewer
    // open, Enter/Space/tap must not reveal or move focus.
    if (_render.onlyShowAccessibleDiffViewer) return;
    // The side-by-side panes reveal model lines directly (upstream
    // `revealRangeInCenter` on the target position); the inline layout still
    // maps through its display rows.
    if (_lastSideBySide) {
      final int? targetLine = element.kind == DiffAccessibleElementKind.deleted
          ? element.originalLineNumber
          : element.modifiedLineNumber;
      final bool onOriginal = element.kind == DiffAccessibleElementKind.deleted;
      final int? changeIndex = element.changeIndex;
      final int newChangeIndex =
          changeIndex ??
          (_accessibleGroups.isEmpty
              ? _changeIndex
              : _accessibleGroups[_viewerGroupIndex.clamp(
                      0,
                      _accessibleGroups.length - 1,
                    )]
                    .changeIndexes
                    .first);
      setState(() {
        _viewerVisible = false;
        if (_model.changes.isNotEmpty) {
          _changeIndex = newChangeIndex.clamp(0, _model.changes.length - 1);
        }
      });
      // `originalReveal` / `modifiedReveal`: `setSelection(range)` before
      // `focus()`. The zoomed-out inline strip has no original inner editor
      // view in the port, so the side-by-side branch is the only one where
      // focusing the original editor applies.
      final MonacoEditorController? targetController = onOriginal
          ? _originalController
          : _modifiedController;
      if (targetLine != null && targetLine > 0 && targetController != null) {
        targetController.setSelections(<Selection>[
          Selection.collapsed(Position(targetLine, 1)),
        ]);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // `originalReveal` ends with `original.focus()`; `modifiedReveal`
        // (including the header's `modifiedReveal(undefined)`) ends with
        // `modified.focus()`.
        final FocusNode focusNode = onOriginal
            ? _originalEditorFocusNode
            : _modifiedEditorFocusNode;
        focusNode.requestFocus();
        if (targetLine != null && targetLine > 0) {
          _scrollToModelLine(targetLine, originalSide: onOriginal);
        }
      });
      return;
    }
    final List<DiffRow> rows = _currentRows;
    int targetRow = -1;
    if (element.kind == DiffAccessibleElementKind.deleted) {
      for (int i = 0; i < rows.length; i++) {
        if (rows[i].originalLine == element.originalLineNumber) {
          targetRow = i;
          break;
        }
      }
    } else if (element.modifiedLineNumber != null) {
      for (int i = 0; i < rows.length; i++) {
        if (rows[i].modifiedLine == element.modifiedLineNumber) {
          targetRow = i;
          break;
        }
      }
    }
    final int? changeIndex = element.changeIndex;
    final int newChangeIndex =
        changeIndex ??
        (_accessibleGroups.isEmpty
            ? _changeIndex
            : _accessibleGroups[_viewerGroupIndex.clamp(
                    0,
                    _accessibleGroups.length - 1,
                  )]
                  .changeIndexes
                  .first);
    setState(() {
      _viewerVisible = false;
      if (_model.changes.isNotEmpty) {
        _changeIndex = newChangeIndex.clamp(0, _model.changes.length - 1);
      }
    });
    // The inline layout renders a single modified inner editor; removed rows
    // still `originalReveal` upstream, i.e. they set the original selection,
    // but the only editor this layout can focus is the modified one.
    final int? targetLine = element.kind == DiffAccessibleElementKind.deleted
        ? element.originalLineNumber
        : element.modifiedLineNumber;
    final MonacoEditorController? targetController =
        element.kind == DiffAccessibleElementKind.deleted
        ? _originalController
        : _modifiedController;
    if (targetLine != null && targetLine > 0 && targetController != null) {
      targetController.setSelections(<Selection>[
        Selection.collapsed(Position(targetLine, 1)),
      ]);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusModifiedEditor();
    });
    if (targetRow < 0) return;
    final int displayLine = targetRow + 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToLineCentered(displayLine);
    });
  }

  void _scrollToLineCentered(int displayLine) {
    final double top = (displayLine - 1) * _metrics.lineHeight;
    final double target =
        top - (_scroll.viewportHeight - _metrics.lineHeight) / 2;
    _scroll.setScrollPosition(top: math.max(0, target));
  }

  /// Scrolls so [modelLine] of one pane is centred, like upstream
  /// `revealRangeInCenter` on an inner editor.
  ///
  /// The row offset is derived from the pane's projection: hidden unchanged
  /// regions remove rows and spacer/band zones insert whitespace, so a plain
  /// `(line - 1) * lineHeight` would point past the target once anything is
  /// collapsed or aligned.
  void _scrollToModelLine(int modelLine, {required bool originalSide}) {
    final DiffEditorProjection? projection = originalSide
        ? _originalProjection
        : _modifiedProjection;
    if (projection == null) return;
    int visibleRows = modelLine - 1;
    for (final LineRange hidden in projection.hiddenRanges) {
      final int covered = math.max(
        0,
        math.min(hidden.endLineNumberExclusive, modelLine) -
            hidden.startLineNumber,
      );
      visibleRows -= covered;
    }
    // `getTopForLineNumber(line, true)` includes the compare alignment padding
    // (a zone anchored above line 1), like upstream's view-model-aware offset.
    double top = projection.topPadding + visibleRows * _metrics.lineHeight;
    for (final DiffSpacerZone spacer in projection.spacers) {
      if (spacer.afterModelLine < modelLine) top += spacer.heightPx;
    }
    for (final DiffBandZone band in projection.bands) {
      if (band.afterModelLine < modelLine) top += band.heightPx;
    }
    final double target =
        top - (_scroll.viewportHeight - _metrics.lineHeight) / 2;
    _scroll.setScrollPosition(top: math.max(0, target));
  }

  /// `workbench.action.compareEditor.nextChange` / `previousChange`
  /// (Alt+F5 / Alt+Shift+F5): cycles over [_model.changes] and scrolls the
  /// target change to the centre of the viewport (upstream `goToDiff`).
  void _stepChange(int delta) {
    if (_model.changes.isEmpty || !mounted) return;
    final int next;
    if (_changeIndex < 0) {
      next = delta > 0 ? 0 : _model.changes.length - 1;
    } else {
      next = (_changeIndex + delta) % _model.changes.length;
    }
    setState(() {
      _changeIndex = next;
      if (_viewerVisible) {
        _viewerGroupIndex = _groupForChange(_accessibleGroups, next);
        _viewerElementIndex = 0;
      }
    });
    if (!_viewerVisible) _revealChange(next);
  }

  void _revealChange(int index) {
    if (index < 0 || index >= _model.changes.length) return;
    final DetailedLineRangeMapping change = _model.changes[index];
    if (_lastSideBySide) {
      // Upstream `_goTo(diff)`: reveal the change's start in the modified
      // editor, or the removed lines in the original editor for a pure
      // deletion. Change lines are never inside a collapsed run.
      final bool originalSide = change.modified.isEmpty;
      final int targetLine = originalSide
          ? change.original.startLineNumber
          : change.modified.startLineNumber;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToModelLine(targetLine, originalSide: originalSide);
      });
      return;
    }
    final List<DiffRow> rows = _currentRows;
    int targetRow = -1;
    for (int i = 0; i < rows.length; i++) {
      if (rows[i].modifiedLine == change.modified.startLineNumber) {
        targetRow = i;
        break;
      }
    }
    // A pure deletion has no modified row; reveal the row pair holding the
    // first removed original line instead.
    if (targetRow < 0 && change.modified.isEmpty) {
      for (int i = 0; i < rows.length; i++) {
        if (rows[i].originalLine == change.original.startLineNumber) {
          targetRow = i;
          break;
        }
      }
    }
    if (targetRow < 0) {
      final int start = change.modified.isEmpty
          ? change.original.startLineNumber
          : change.modified.startLineNumber;
      for (int i = 0; i < rows.length; i++) {
        final int? line = rows[i].modifiedLine ?? rows[i].originalLine;
        if (line != null && line >= start) {
          targetRow = i;
          break;
        }
      }
    }
    if (targetRow < 0) return;
    final int displayLine = targetRow + 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToLineCentered(displayLine);
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) =>
      _handleDiffKey(event);

  /// The diff editor's own key bindings (`commands.ts`: F7 / Shift+F7 open and
  /// step the accessible diff viewer; `compareEditor.nextChange` /
  /// `previousChange` step changes).
  ///
  /// Handed to the inner editors as `onPreviewKeyEvent` so they cannot swallow
  /// these keys through their standalone editor keymap.
  KeyEventResult _handleDiffKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool shift = keyboard.isShiftPressed;
    final bool alt = keyboard.isAltPressed;
    final LogicalKeyboardKey key = event.logicalKey;

    if (key == LogicalKeyboardKey.f7) {
      _openAccessibleDiffViewer(
        delta: _viewerVisible ? (shift ? -1 : 1) : (shift ? -1 : 0),
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f5 && alt) {
      _stepChange(shift ? -1 : 1);
      return KeyEventResult.handled;
    }
    // `commands.ts` `ExitCompareMove`: `keybinding: { weight: 10000, primary:
    // KeyCode.Escape }` with `precondition: EditorContextKeys.comparingMovedCode`.
    // The accessible diff viewer owns Escape while it is visible (its own
    // keydown handler runs before the keybinding service upstream too), so the
    // compare move is the fallback.
    if (key == LogicalKeyboardKey.escape && !_viewerVisible) {
      if (_movedTextToCompare != null) {
        _exitCompareMove();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (!_viewerVisible) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      _closeAccessibleDiffViewer();
      return KeyEventResult.handled;
    }
    // Upstream's viewer keydown handler (`accessibleDiffViewer.ts:400-445`)
    // accepts plain, Ctrl/Cmd or Alt with Up/Down — not Shift.
    if (key == LogicalKeyboardKey.arrowDown && !shift) {
      _moveViewerElement(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && !shift) {
      _moveViewerElement(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _activateViewerElement();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Continuous strip reveal: adjusts the reveal window by [deltaLines] lines
  /// relative to the band's current revealed top/bottom.
  ///
  /// Dragging the top strip down reveals more at the top; dragging the bottom
  /// strip up reveals more at the bottom (`UnchangedRegion.visibleLineCountTop`
  /// / `visibleLineCountBottom` in upstream's `mousemove` handlers). Revealing
  /// from the bottom keeps the content below the region steady by moving the
  /// scroll offset with the inserted rows (`_runWithLowerScrollAnchor`).
  void _revealByLines(
    int expandId, {
    required bool above,
    required int deltaLines,
  }) {
    if (deltaLines == 0) return;
    DiffCollapsedBand? current;
    for (final DiffCollapsedBand band in _currentBands) {
      if (band.expandId == expandId) {
        current = band;
        break;
      }
    }
    if (current == null || current.hiddenLineCount <= 0) return;
    final int baseCount =
        current.revealedTop + current.hiddenLineCount + current.revealedBottom;
    int top = current.revealedTop;
    int bottom = current.revealedBottom;
    final int oldBottom = bottom;
    if (above) {
      top = (top + deltaLines).clamp(0, baseCount - bottom);
    } else {
      bottom = (bottom - deltaLines).clamp(0, baseCount - top);
    }
    final bool fullyRevealed = top + bottom >= baseCount;
    setState(() {
      if (fullyRevealed) {
        _expanded.add(expandId);
        _revealed.remove(expandId);
      } else {
        _revealed[expandId] = DiffCollapseReveal(top: top, bottom: bottom);
      }
      _applyRender();
    });
    final int addedBottom = bottom - oldBottom;
    if (addedBottom != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(
          top: _scroll.scrollTop + addedBottom * _metrics.lineHeight,
        );
      });
    }
  }

  /// Collapses a run that was fully revealed while
  /// [SemiDiffEditor.persistentCollapseControl] kept its control visible.
  void _collapseRun(int expandId) {
    setState(() {
      _expanded.remove(expandId);
      _revealed.remove(expandId);
      _applyRender();
    });
  }

  Widget _buildViewer(SemiDiffTheme diffTheme) {
    return Focus(
      autofocus: true,
      child: DiffAccessibleViewer(
        groups: _accessibleGroups,
        groupIndex: _viewerGroupIndex,
        originalLines: _model.originalSource,
        modifiedLines: _model.modifiedSource,
        theme: widget.theme,
        diffTheme: diffTheme,
        selectedElementIndex: _viewerElementIndex,
        onPreviousGroup: () => _applyViewerGroupDelta(_accessibleGroups, -1),
        onNextGroup: () => _applyViewerGroupDelta(_accessibleGroups, 1),
        onClose: _closeAccessibleDiffViewer,
        onRevealElement: _revealViewerElement,
      ),
    );
  }

  /// Compact navigation bar: change counter, previous / next change and the
  /// accessible diff viewer button.
  Widget _buildNavigationBar(SemiDiffTheme diffTheme) {
    final Color fg = widget.theme.colors.foreground;
    final TextStyle style = TextStyle(
      color: fg.withValues(alpha: 0.8),
      fontSize: 12,
    );
    final int total = _model.changes.length;
    // `-1` means "before the first change": the counter reads `0/N` until the
    // first next / previous step or viewer reveal selects a change.
    final int current = _changeIndex < 0 ? 0 : _changeIndex.clamp(0, total - 1);

    Widget action(
      String key,
      String label,
      String semanticLabel,
      VoidCallback onTap,
    ) {
      return Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: ValueKey<String>(key),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(label, style: style),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey<String>('diff-navigation-bar'),
      decoration: BoxDecoration(
        color: widget.theme.colors.background,
        border: Border(bottom: BorderSide(color: diffTheme.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              total == 0
                  ? '无差异'
                  : _changeIndex < 0
                  ? '差异 0/$total'
                  : '差异 ${current + 1}/$total',
              key: const ValueKey<String>('diff-nav-count'),
              style: style,
            ),
          ),
          if (total > 0) ...<Widget>[
            action(
              'diff-nav-prev',
              '上一个',
              'Go to Previous Change',
              () => _stepChange(-1),
            ),
            action(
              'diff-nav-next',
              '下一个',
              'Go to Next Change',
              () => _stepChange(1),
            ),
            action(
              'diff-nav-viewer',
              '无障碍视图',
              'Open Accessible Diff Viewer',
              () => _openAccessibleDiffViewer(delta: 0),
            ),
          ],
        ],
      ),
    );
  }

  /// Upstream `MovedBlocksLinesFeature` geometry for the current frame.
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` reads
  /// `editor.getTopForLineNumber(line, true)` — `includeViewZones: true`
  /// (`codeEditorWidget.ts:593`), i.e. the line top **plus** every zone anchored
  /// above it — and subtracts that editor's own `getScrollTop()`.
  ///
  /// The port therefore resolves each side's top from that side's projection
  /// (spacer zones, band zones and the moved-block placeholders themselves)
  /// instead of the bare `(line - 1) * lineHeight`: with `showMoves` on, every
  /// move contributes an 18px placeholder, so ignoring zones would drift each
  /// connector by the zones above it.
  /// `shouldRenderGutterMenu` (`gutterFeature.ts` / `diffEditorOptions.ts`):
  /// `renderGutterMenu && renderSideBySide && !readOnly` of the modified pane.
  bool _modifiedPaneShowsGutterMenu() {
    final MonacoEditorController? modified = _modifiedController;
    if (modified == null) return false;
    return _render.renderGutterMenu && !modified.readOnly;
  }

  MovedBlocksGeometry? _movedBlocksGeometry() {
    if (!_computationOptions.showMoves || !_layout.renderSideBySide)
      return null;
    final List<MovedText> moves = _model.moves;
    if (moves.isEmpty) return null;
    return MovedBlocksGeometry.compute(
      moves: moves,
      originalLineTop: (int line) =>
          _lineTopIncludingZones(_originalProjection, line),
      modifiedLineTop: (int line) =>
          _lineTopIncludingZones(_modifiedProjection, line),
      originalScrollTop: _scroll.scrollTop,
      modifiedScrollTop: _scroll.scrollTop,
      // `infoOrig.verticalScrollbarWidth` / `infoMod.contentLeft`: the port's
      // pane gutter is the line-number gutter plus the 16px glyph lane, and the
      // vertical scrollbar is the editor view's 14px default. The modified pane
      // also reserves the 35px split gutter on its left edge (the port's
      // layout deviation: upstream puts the gutter between the panes, so
      // `infoMod.contentLeft` starts after it); include it in `contentLeft`
      // so the connectors land at the modified pane's real content edge.
      // (`_sashLeftFor` is upstream's max(700, available/2), while this pane's
      // real content edge is `sashLeft - 14 + glyph + lineNumbers`.)
      originalVerticalScrollbarWidth: 14,
      modifiedContentLeft:
          _gutterWidth(isOriginal: false) +
          diffGlyphMarginWidth +
          (_modifiedPaneShowsGutterMenu() ? diffGutterMenuWidth : 0),
      // `movedBlocksLinesFeature.ts:114`: `rectWidth = infoMod.glyphMarginWidth
      // + infoMod.lineNumbersWidth` — the split gutter is not a ring-fenced
      // part of either column upstream.
      rectWidth: _lineNumbersWidth(isOriginal: false) + diffGlyphMarginWidth,
    );
  }

  /// `editor.getTopForLineNumber(line, includeViewZones: true)`
  /// (`codeEditorWidget.ts:593`) for one pane's projection.
  ///
  /// The arithmetic lives in `diff_editor_view_zones.dart`
  /// ([diffLineTopIncludingZones]) so it is unit-testable without a widget.
  double _lineTopIncludingZones(DiffEditorProjection? projection, int line) {
    final double lineHeight = _metrics.lineHeight;
    if (projection == null) return (line - 1) * lineHeight;
    return diffLineTopIncludingZones(projection, line, lineHeight: lineHeight);
  }

  /// `setActiveMovedTextFromCursor` (`movedBlocksLinesFeature.ts:215-245`):
  /// the move whose range on the last focused side contains the cursor line.
  ///
  /// 1:1: upstream keeps `let lastChangedEditor: 'original' | 'modified' =
  /// 'modified'` — the **modified** side is the default until one of the two
  /// editors reports focus — and then looks the cursor line up in that side's
  /// `lineRangeMapping`. The port starts with [_modifiedPaneFocused] `false`, so
  /// the default has to be spelled out here instead of deriving the side from
  /// the focus flag alone.
  MovedText? _activeMovedText() {
    if (!_computationOptions.showMoves) return null;
    final List<MovedText> moves = _model.moves;
    if (moves.isEmpty) return null;
    final bool isOriginal = _originalPaneFocused && !_modifiedPaneFocused;
    final MonacoEditorController controller = isOriginal
        ? _originalController!
        : _modifiedController!;
    // `diffEditorViewModel.ts` `activeMovedText = movedTextToCompare ??
    // _hoveredMovedText ?? _activeMovedText`: the compare selection wins over the
    // cursor's move (and the port has no hovered state).
    return activeMovedTextFor(
      movedTextToCompare: _movedTextToCompare,
      cursorMovedText: activeMovedTextAt(
        moves: moves,
        lineNumber: controller.primarySelection.getPosition().lineNumber,
        isOriginal: isOriginal,
      ),
    );
  }

  /// The move the cursor of the last focused pane sits in, ignoring the compare
  /// selection (`setActiveMovedTextFromCursor`'s own lookup).
  MovedText? _cursorMovedText() {
    if (!_computationOptions.showMoves) return null;
    final List<MovedText> moves = _model.moves;
    if (moves.isEmpty) return null;
    final bool isOriginal = _originalPaneFocused && !_modifiedPaneFocused;
    final MonacoEditorController controller = isOriginal
        ? _originalController!
        : _modifiedController!;
    return activeMovedTextAt(
      moves: moves,
      lineNumber: controller.primarySelection.getPosition().lineNumber,
      isOriginal: isOriginal,
    );
  }

  /// 1:1: `applyViewZones` for the moved-block placeholders: an 18px zone right
  /// before each moved range on both sides.
  ///
  /// Gate: upstream derives `showMoves = experimental.showMoves &&
  /// renderSideBySide`, but the projections are built from the diff model before
  /// the width (and therefore the effective layout) is known — the first build
  /// has no measured width at all. The port therefore builds the placeholders
  /// whenever the option is on (exactly like [DiffModel]'s `computeMoves`) and
  /// lets the layout gate them: only `_buildSideBySide` instantiates
  /// `DiffEditorPane`, which is the only consumer of the projections, so an
  /// inline layout never materialises a moved-block zone.
  List<MovedBlockPlaceholder> _movedBlockPlaceholders() {
    if (!_computationOptions.showMoves) {
      return const <MovedBlockPlaceholder>[];
    }
    return <MovedBlockPlaceholder>[
      for (final MovedText move in _model.moves)
        MovedBlockPlaceholder(
          move: move,
          originalAfterModelLine:
              move.lineRangeMapping.original.startLineNumber - 1,
          modifiedAfterModelLine:
              move.lineRangeMapping.modified.startLineNumber - 1,
        ),
    ];
  }

  Widget _buildSideBySide(SemiDiffTheme diffTheme, double rulerWidth) {
    final DiffRender? rows = _sideRows;
    final DiffEditorProjection? originalProjection = _originalProjection;
    final DiffEditorProjection? modifiedProjection = _modifiedProjection;
    final MonacoEditorController? originalController = _originalController;
    final MonacoEditorController? modifiedController = _modifiedController;
    if (rows == null ||
        originalProjection == null ||
        modifiedProjection == null ||
        originalController == null ||
        modifiedController == null) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double contentWidth = math.max(
          0,
          constraints.maxWidth - rulerWidth,
        );
        final double sashLeft = _sashLeftFor(contentWidth);
        final double modifiedWidth = math.max(
          0,
          contentWidth - sashLeft - _sashWidth,
        );
        // 1:1: `DiffEditorWidget` = two inner `CodeEditorWidget`s side by side;
        // alignment is provided by the panes' view zones, not by synthetic
        // display rows.
        //
        // Revert affordances (`features/revertButtonsFeature.ts` /
        // `features/gutterFeature.ts`): both require a writable modified editor
        // (`diffEditorModifiedWritable`), and upstream picks exactly one of
        // them — `shouldRenderOldRevertArrows = renderMarginRevertIcon &&
        // renderSideBySide && !readOnly && !renderGutterMenu`, while
        // `renderGutterMenu` creates the 35 px split gutter instead.
        //
        // Geometry deviation: upstream shrinks the *original* pane by the gutter
        // width (`originalWidth = sashLeft - gutterWidth`, the gutter then sits
        // immediately left of the modified editor). The port reserves the same
        // 35 px inside the modified pane's own row instead (`DiffEditorPane`
        // builds `[split gutter][glyph margin][line numbers][text]`), so the
        // original pane keeps its width and the modified editor's content is
        // 35 px narrower. The gutter still sits between the panes and the
        // toolbars use the modified pane's real `ViewLayout` for their rows.
        final bool modifiedWritable = !modifiedController.readOnly;
        // 1:1: `features/revertButtonsFeature.ts` bails out while a moved block
        // is selected for comparison:
        //
        // ```ts
        // if (!this._options.shouldRenderOldRevertArrows.read(reader)) { return; }
        // const model = this._diffModel.read(reader);
        // const diff = model?.diff.read(reader);
        // if (!model || !diff) { return; }
        // if (model.movedTextToCompare.read(reader)) { return; }
        // ```
        final bool showOldRevertArrows =
            _render.renderMarginRevertIcon &&
            modifiedWritable &&
            !_render.renderGutterMenu &&
            _movedTextToCompare == null;
        final bool showRevertGutterMenu =
            _render.renderGutterMenu && modifiedWritable;
        // `setActiveMovedTextFromCursor` (`movedBlocksLinesFeature.ts:215-245`):
        // the move the last focused pane's cursor sits in. Both the connector
        // overlay (`.currentMove` path/arrow) and the block decorations
        // (`movedOriginal.currentMove` / `movedModified.currentMove`) read it.
        final MovedText? activeMovedMove = _activeMovedText();
        final double originalGutterWidth = _gutterWidth(isOriginal: true);
        final double modifiedGutterWidth = _gutterWidth(isOriginal: false);
        Widget pane({required bool isOriginal}) => DiffEditorPane(
          controller: isOriginal ? originalController : modifiedController,
          document:
              (isOriginal ? originalController : modifiedController).model,
          metrics: _metrics,
          textStyle: _textStyle,
          colors: widget.theme.colors,
          scroll: _scroll,
          gutterWidth: isOriginal ? originalGutterWidth : modifiedGutterWidth,
          projection: isOriginal ? originalProjection : modifiedProjection,
          isOriginal: isOriginal,
          sideLabel: isOriginal ? 'original' : 'modified',
          theme: diffTheme,
          showLineNumbers:
              (isOriginal ? originalGutterWidth : modifiedGutterWidth) > 0,
          showIndentGuides: widget.showIndentGuides,
          showScrollbars: widget.showScrollbars,
          // Only the modified pane writes the shared scroll dimensions; the
          // original pane's (possibly much narrower) build must not clobber
          // them (e.g. a full addition, where the original is empty).
          applyScrollMetrics: !isOriginal,
          verticalScrollbarVisibility: widget.verticalScrollbarVisibility,
          horizontalScrollbarVisibility: widget.horizontalScrollbarVisibility,
          verticalScrollbarSize: widget.verticalScrollbarSize,
          verticalSliderSize: widget.verticalSliderSize,
          horizontalScrollbarSize: widget.horizontalScrollbarSize,
          horizontalSliderSize: widget.horizontalSliderSize,
          // `_adjustOptionsForRightHandSide`: the modified editor has no
          // vertical arrows and its pressed slider ignores the theme colour.
          verticalHasArrows: isOriginal && widget.verticalHasArrows,
          horizontalHasArrows: widget.horizontalHasArrows,
          arrowSize: widget.arrowSize,
          thumbActiveColor: isOriginal ? null : _modifiedThumbActiveColor,
          scrollByPage: widget.scrollByPage,
          handleMouseWheel: widget.handleMouseWheel,
          alwaysConsumeMouseWheel: widget.alwaysConsumeMouseWheel,
          mouseWheelScrollSensitivity: widget.mouseWheelScrollSensitivity,
          fastScrollSensitivity: widget.fastScrollSensitivity,
          scrollPredominantAxis: widget.scrollPredominantAxis,
          onZoomChange: widget.mouseWheelZoom ? _zoomBy : null,
          revealHorizontalRightPadding: isOriginal
              ? widget.revealHorizontalRightPadding
              : _modifiedRevealHorizontalRightPadding,
          onContentWidthChanged: (double width) =>
              _onPaneContentWidth(isOriginal, width),
          renderIndicators: _render.renderIndicators,
          persistentCollapseControl: widget.persistentCollapseControl,
          onExpand: _expand,
          onCollapse: _collapseRun,
          onRevealAbove: (DiffCollapsedBand band) =>
              _revealMore(band, above: true),
          onRevealBelow: (DiffCollapsedBand band) =>
              _revealMore(band, above: false),
          onRevealByLines: _revealByLines,
          breadcrumbsSource: _breadcrumbs,
          onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
              _revealBreadcrumb(band, item),
          highlighter: isOriginal
              ? widget.originalHighlighter
              : widget.modifiedHighlighter,
          onPreviewKeyEvent: _handleDiffKey,
          // `components/diffEditorEditors.ts`: `result.glyphMargin =
          // renderSideBySide` — the glyph margin lane exists only in this
          // layout, on both panes.
          glyphMargin: true,
          // `features/revertButtonsFeature.ts`: arrows live in the modified
          // pane only; `features/gutterFeature.ts` puts the split gutter at the
          // left edge of the modified pane.
          showRevertButtons: !isOriginal && showOldRevertArrows,
          showRevertGutterMenu: !isOriginal && showRevertGutterMenu,
          mappings: isOriginal
              ? const <DetailedLineRangeMapping>[]
              : _model.changes,
          onRevertHunk: isOriginal ? null : _revertHunk,
          onRevertSelection: isOriginal ? null : _revertRangeMappings,
          onFocusChanged: isOriginal
              ? (bool hasFocus) => _originalPaneFocused = hasFocus
              : (bool hasFocus) => _modifiedPaneFocused = hasFocus,
          editorFocusNode: isOriginal
              ? _originalEditorFocusNode
              : _modifiedEditorFocusNode,
          resolveActiveMovedMove: () => _activeMovedText(),
          onToggleCompareMove: _toggleCompareMove,
        );
        final MovedBlocksGeometry? movedGeometry = _movedBlocksGeometry();
        return Stack(
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(width: sashLeft, child: pane(isOriginal: true)),
                _buildSash(diffTheme, contentWidth, sashLeft),
                SizedBox(width: modifiedWidth, child: pane(isOriginal: false)),
                if (rulerWidth > 0)
                  SizedBox(
                    width: rulerWidth,
                    child: DiffOverviewRuler(
                      rows: rows.rows,
                      metrics: _metrics,
                      scroll: _scroll,
                      theme: diffTheme,
                      background: widget.theme.colors.background,
                      foreground: widget.theme.colors.foreground,
                    ),
                  ),
              ],
            ),
            // `MovedBlocksLinesFeature`: the connector SVG sits right after the
            // original pane's scrollbar and spans the gap to the modified
            // pane's content, so it is positioned at `sashLeft - 14` and sized
            // to the computed width.
            if (movedGeometry != null)
              Positioned(
                left: sashLeft - 14,
                top: 0,
                bottom: 0,
                width: movedGeometry.width,
                child: DiffMovedBlocksLines(
                  geometry: movedGeometry,
                  borderColor: diffTheme.moveBorder,
                  activeBorderColor: diffTheme.moveActiveBorder,
                  // `style.css` `.arrow-rectangle
                  // { fill: var(--vscode-editor-background) }`.
                  backgroundColor: widget.theme.colors.background,
                  activeMove: activeMovedMove,
                ),
              ),
          ],
        );
      },
    );
  }

  /// Port of `SashLayout._computeSashLeft` (`diffEditorSash.ts`):
  /// the default ratio drives the midpoint, a dragged ratio overrides it, and
  /// each pane keeps at least `MINIMUM_EDITOR_WIDTH` (100) unless the whole
  /// diff is narrower than two minimum panes.
  double _sashLeftFor(double contentWidth) {
    final _RenderOptions render = _render;
    final double defaultRatio = render.splitViewDefaultRatio;
    final double midPoint = (defaultRatio * contentWidth).floorToDouble();
    if (contentWidth <= 200) return midPoint;
    final double desiredRatio = _sashRatio ?? defaultRatio;
    final double sashLeft = render.enableSplitViewResizing
        ? (desiredRatio * contentWidth).floorToDouble()
        : midPoint;
    const double minimumEditorWidth = 100;
    if (sashLeft < minimumEditorWidth) return minimumEditorWidth;
    if (sashLeft > contentWidth - minimumEditorWidth) {
      return contentWidth - minimumEditorWidth;
    }
    return sashLeft;
  }

  static const double _sashWidth = 6;

  /// The draggable sash between the panes (`DiffEditorSash`).
  ///
  /// Dragging stores the ratio (`_sashRatio`, `SashLayout.sashLeft`'s setter);
  /// double-tapping resets it to `splitViewDefaultRatio`
  /// (`SashLayout.resetSash`). With `enableSplitViewResizing: false` upstream
  /// pins the split at the default ratio, so the sash is inert.
  Widget _buildSash(
    SemiDiffTheme diffTheme,
    double contentWidth,
    double sashLeft,
  ) {
    final Widget line = Container(width: 1, color: diffTheme.border);
    if (!_render.enableSplitViewResizing) {
      return SizedBox(
        key: const ValueKey<String>('diff-sash'),
        width: _sashWidth,
        child: Center(child: line),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        key: const ValueKey<String>('diff-sash'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (DragUpdateDetails details) {
          if (contentWidth <= 200) return;
          final double next = (sashLeft + details.delta.dx).clamp(
            100.0,
            contentWidth - 100.0,
          );
          setState(() => _sashRatio = next / contentWidth);
        },
        onDoubleTap: () {
          if (_sashRatio != null) setState(() => _sashRatio = null);
        },
        child: SizedBox(
          width: _sashWidth,
          child: Center(child: line),
        ),
      ),
    );
  }

  /// The inline (`renderSideBySide: false`) layout: the **modified** inner
  /// editor, exactly upstream's `diffEditorWidget.ts` inline form.
  ///
  /// 1:1: in the inline layout `DiffEditorWidget` lays the original editor out
  /// with `originalWidth = 0` (or the decoration strip width) and the modified
  /// editor over the remaining width; the deleted code is not part of the
  /// document but a **view zone** on the modified editor
  /// (`diffEditorViewZones.ts`'s `!renderSideBySide` branch). The port renders
  /// one [DiffEditorPane] over `controller.model` (the real modified document)
  /// and passes `_inlineProjection`, whose `deletedCodeZones` become the pane's
  /// view zones.
  ///
  /// `experimental.useTrueInlineView` is *not* rendered here: upstream injects
  /// the deleted text into the modified editor's view model (`InjectedText`),
  /// which the port's real editor does not support yet, so that mode keeps the
  /// display-document renderer ([_buildUnified]).
  ///
  /// Deviation: upstream wraps the deleted zone lines inside the modified editor
  /// and counts the wrapped rows in `heightInLines`; the port renders one row
  /// per deleted line and clips the text instead (the zone height stays
  /// `lineCount * lineHeight`, so its geometry is exact while a long deleted
  /// line is truncated rather than repeated on a continuation row).
  /// `editor.lineNumbers` of the original inner editor (the inline layout's
  /// original line-number strip): the original editor is hidden in the inline
  /// layout, but its line-number mode still decides what the strip shows.
  MonacoLineNumbers get _originalLineNumbersMode =>
      (_originalController?.options ?? MonacoEditorOptions.defaults)
          .lineNumbers;

  /// `lineNumbers.renderFn` of the original inner editor (Custom mode).
  LineNumberRenderFn? get _originalLineNumberRenderFn =>
      (_originalController?.options ?? MonacoEditorOptions.defaults)
          .lineNumbersRenderFn;

  /// `editor.renderFinalNewline` of the original inner editor, inherited from
  /// the same base options as [_originalLineNumbersMode].
  MonacoRenderFinalNewline get _originalRenderFinalNewline =>
      (_originalController?.options ?? MonacoEditorOptions.defaults)
          .renderFinalNewline;

  /// Whether the original model's final line is empty
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`):
  /// `_model.originalSource` is `_toLines(originalText)`, so a trailing
  /// newline leaves a final empty entry.
  bool get _originalFinalLineIsEmpty {
    final List<String> original = _model.originalSource;
    return original.isNotEmpty && original.last.isEmpty;
  }

  /// Whether the inline layout hides the original line-number strip
  /// (`inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
  /// compactMode`, `diffEditorOptions.ts:97`): upstream lays the original
  /// editor out with `originalWidth = 0` then (`diffEditorWidget.ts:172-180`).
  bool get _inlineViewHidesOriginalLineNumbers {
    final _RenderOptions render = _render;
    return render.hideOriginalLineNumbers || render.compactMode;
  }

  /// Modified model line → original model line for the inline original strip.
  ///
  /// Only unchanged rows have an original line on the same visual row.
  /// Deleted lines align with the modified editor's deleted-code zone, while
  /// inserted lines align with a spacer in the original editor
  /// (`diffEditorViewZones.ts`).
  Map<int, int?> _inlineOriginalLineNumbers() {
    final List<String> original = _model.originalSource;
    final List<String> modified = _model.modifiedSource;
    final Map<int, int?> byModifiedLine = <int, int?>{};
    int originalCursor = 1;
    int modifiedCursor = 1;
    for (final DetailedLineRangeMapping change in _model.changes) {
      final int originalStart = change.original.startLineNumber;
      final int modifiedStart = change.modified.startLineNumber;
      // Unchanged lines before this change map 1:1.
      while (originalCursor < originalStart && modifiedCursor < modifiedStart) {
        byModifiedLine[modifiedCursor] = originalCursor;
        originalCursor++;
        modifiedCursor++;
      }
      originalCursor = change.original.endLineNumberExclusive;
      modifiedCursor = change.modified.endLineNumberExclusive;
    }
    while (originalCursor <= original.length &&
        modifiedCursor <= modified.length) {
      byModifiedLine[modifiedCursor] = originalCursor;
      originalCursor++;
      modifiedCursor++;
    }
    return byModifiedLine;
  }

  Widget _buildInline(SemiDiffTheme diffTheme, double rulerWidth) {
    final UnifiedDiffRender? render = _unifiedRender;
    final DiffEditorProjection? projection = _inlineProjection;
    final MonacoEditorController? modifiedController = _modifiedController;
    if (render == null || projection == null || modifiedController == null) {
      return const SizedBox.shrink();
    }
    final double gutterWidth = _gutterWidth(isOriginal: false);
    final double originalNumbersWidth = _inlineViewHidesOriginalLineNumbers
        ? 0
        : _lineNumbersWidth(isOriginal: true);
    final bool showsStrip = originalNumbersWidth > 0;
    return _withInlineOverview(
      rows: render.rows,
      theme: diffTheme,
      rulerWidth: rulerWidth,
      pane: DiffEditorPane(
        controller: modifiedController,
        document: modifiedController.model,
        metrics: _metrics,
        textStyle: _textStyle,
        colors: widget.theme.colors,
        scroll: _scroll,
        gutterWidth: gutterWidth,
        projection: projection,
        isOriginal: false,
        sideLabel: 'unified',
        theme: diffTheme,
        showLineNumbers: gutterWidth > 0,
        // Inline layout's narrow original line-number strip
        // (`diffEditorWidget.ts:172-180` `originalWidth =
        // layoutInfoDecorationsLeft`, hidden by
        // `inlineViewHideOriginalLineNumbers`).
        inlineOriginalLineNumbers: showsStrip
            ? _inlineOriginalLineNumbers()
            : null,
        inlineOriginalLineNumbersWidth: originalNumbersWidth,
        inlineOriginalLineNumbersMode: _originalLineNumbersMode,
        inlineOriginalLineNumberRenderFn: _originalLineNumberRenderFn,
        inlineOriginalCursorLine: showsStrip
            ? _originalController?.primarySelection.getPosition().lineNumber
            : null,
        inlineOriginalFinalLineNumber: _model.originalSource.length,
        inlineOriginalRenderFinalNewline: _originalRenderFinalNewline,
        inlineOriginalFinalLineIsEmpty: _originalFinalLineIsEmpty,
        showIndentGuides: widget.showIndentGuides,
        showScrollbars: widget.showScrollbars,
        verticalScrollbarVisibility: widget.verticalScrollbarVisibility,
        horizontalScrollbarVisibility: widget.horizontalScrollbarVisibility,
        verticalScrollbarSize: widget.verticalScrollbarSize,
        verticalSliderSize: widget.verticalSliderSize,
        horizontalScrollbarSize: widget.horizontalScrollbarSize,
        horizontalSliderSize: widget.horizontalSliderSize,
        // `_adjustOptionsForRightHandSide`: the inline editor is the modified
        // one — no vertical arrows, pressed slider colour overridden.
        verticalHasArrows: false,
        horizontalHasArrows: widget.horizontalHasArrows,
        arrowSize: widget.arrowSize,
        thumbActiveColor: _modifiedThumbActiveColor,
        scrollByPage: widget.scrollByPage,
        handleMouseWheel: widget.handleMouseWheel,
        alwaysConsumeMouseWheel: widget.alwaysConsumeMouseWheel,
        mouseWheelScrollSensitivity: widget.mouseWheelScrollSensitivity,
        fastScrollSensitivity: widget.fastScrollSensitivity,
        scrollPredominantAxis: widget.scrollPredominantAxis,
        onZoomChange: widget.mouseWheelZoom ? _zoomBy : null,
        revealHorizontalRightPadding: _modifiedRevealHorizontalRightPadding,
        onContentWidthChanged: (double width) =>
            _onPaneContentWidth(false, width),
        renderIndicators: _render.renderIndicators,
        persistentCollapseControl: widget.persistentCollapseControl,
        onExpand: _expand,
        onCollapse: _collapseRun,
        onRevealAbove: (DiffCollapsedBand band) =>
            _revealMore(band, above: true),
        onRevealBelow: (DiffCollapsedBand band) =>
            _revealMore(band, above: false),
        onRevealByLines: _revealByLines,
        breadcrumbsSource: _breadcrumbs,
        onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
            _revealBreadcrumb(band, item),
        highlighter: widget.modifiedHighlighter ?? widget.originalHighlighter,
        // The diff editor's own key bindings (F7 / Alt+F5) win over the
        // modified editor's keymap, like in the side-by-side panes.
        onPreviewKeyEvent: _handleDiffKey,
        onFocusChanged: (bool hasFocus) => _modifiedPaneFocused = hasFocus,
        editorFocusNode: _modifiedEditorFocusNode,
        // `inlineDiffDeletedCodeMargin.ts` actions: the owning change
        // (`InlineDeletedCodeZone.changeIndex` → `DiffState.mappings`) and
        // its clipboard write seam; `Revert this change` is gated on the
        // modified editor's `readOnly` option like upstream.
        mappings: _model.changes,
        onRevertHunk: modifiedController.readOnly ? null : _revertHunk,
        onCopyText: widget.onCopyText,
        // `components/diffEditorEditors.ts` only enables the glyph margin
        // for the side-by-side layout, and the revert affordances
        // (`revertButtonsFeature.ts` / `gutterFeature.ts`) are side-by-side
        // only (`shouldRenderOldRevertArrows = renderMarginRevertIcon &&
        // renderSideBySide && ...`).
      ),
    );
  }

  /// 1:1: `.modified-in-monaco-diff-editor .slider.active`
  /// (`diffEditor/style.css:321-323`) — the modified inner editor's slider is
  /// `rgba(171, 171, 171, .4)` while pressed, for `vs` and `vs-dark` alike;
  /// `hc-black` / `hc-light` set `background: none`.
  static const Color _modifiedSliderActive = Color(0x66ABABAB);

  /// The pressed-slider colour handed to the modified / unified pane.
  ///
  /// Upstream keys the `none` variant on the theme *type* (`hc-black` /
  /// `hc-light`). A [SemiCodeTheme] carries no type, so the port reads it off
  /// the palette the way [SemiDiffTheme] reads its hc-only border colours:
  /// only the built-in HC palettes define `contrastBorder` (`vs` / `vs-dark`
  /// register it as `null`).
  Color get _modifiedThumbActiveColor =>
      widget.theme.themeColors.containsKey('contrastBorder')
      ? const Color(0x00000000)
      : _modifiedSliderActive;

  /// The `experimental.useTrueInlineView` fallback: the display-document renderer
  /// (`DiffPane`).
  ///
  /// Upstream's true inline view injects the deleted text into the modified
  /// editor's view model (`InjectedText` / `deleted-text` decorations,
  /// `diffEditorDecorations.ts`); the port's real editor has no injected-text
  /// support, so the injected rows stay a display document while this option is
  /// on. Every other inline configuration renders through [_buildInline].
  Widget _buildUnified(SemiDiffTheme diffTheme, double rulerWidth) {
    final UnifiedDiffRender? render = _unifiedRender;
    final Document? document = _unifiedDocument;
    if (render == null || document == null) {
      return const SizedBox.shrink();
    }
    // The single fallback gutter can contain numbers from either model.
    final double gutterWidth = _gutterWidth(
      isOriginal: false,
      lineCount: math.max(
        _model.originalSource.length,
        _model.modifiedSource.length,
      ),
    );
    return _withInlineOverview(
      rows: render.rows,
      theme: diffTheme,
      rulerWidth: rulerWidth,
      pane: DiffPane(
        document: document,
        metrics: _metrics,
        textStyle: _textStyle,
        colors: widget.theme.colors,
        scroll: _scroll,
        gutterWidth: gutterWidth,
        decorations: render.decorations,
        lineNumbers: render.lineNumbers,
        rows: render.rows,
        collapsedBands: render.collapsedBands,
        onExpand: _expand,
        onCollapse: _collapseRun,
        onRevealAbove: (DiffCollapsedBand band) =>
            _revealMore(band, above: true),
        onRevealBelow: (DiffCollapsedBand band) =>
            _revealMore(band, above: false),
        onRevealByLines: _revealByLines,
        breadcrumbsSource: _breadcrumbs,
        onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
            _revealBreadcrumb(band, item),
        isOriginal: true,
        unified: true,
        inlineDeletedCodeZones: render.inlineDeletedCodeZones,
        sideLabel: 'unified',
        theme: diffTheme,
        showLineNumbers: gutterWidth > 0,
        lineNumbersMode: _fallbackLineNumbersMode,
        lineNumberRenderFn: _fallbackLineNumberRenderFn,
        cursorLine: _fallbackCursorLine,
        renderFinalNewline: _fallbackRenderFinalNewline,
        finalLineIsEmpty: _fallbackFinalLineIsEmpty,
        showIndentGuides: widget.showIndentGuides,
        showScrollbars: widget.showScrollbars,
        verticalScrollbarVisibility: widget.verticalScrollbarVisibility,
        horizontalScrollbarVisibility: widget.horizontalScrollbarVisibility,
        verticalScrollbarSize: widget.verticalScrollbarSize,
        verticalSliderSize: widget.verticalSliderSize,
        horizontalScrollbarSize: widget.horizontalScrollbarSize,
        horizontalSliderSize: widget.horizontalSliderSize,
        // `_adjustOptionsForRightHandSide`: the inline editor is the modified
        // one — no vertical arrows, pressed slider colour overridden.
        verticalHasArrows: false,
        horizontalHasArrows: widget.horizontalHasArrows,
        arrowSize: widget.arrowSize,
        thumbActiveColor: _modifiedThumbActiveColor,
        scrollByPage: widget.scrollByPage,
        handleMouseWheel: widget.handleMouseWheel,
        alwaysConsumeMouseWheel: widget.alwaysConsumeMouseWheel,
        mouseWheelScrollSensitivity: widget.mouseWheelScrollSensitivity,
        fastScrollSensitivity: widget.fastScrollSensitivity,
        scrollPredominantAxis: widget.scrollPredominantAxis,
        onZoomChange: widget.mouseWheelZoom ? _zoomBy : null,
        revealHorizontalRightPadding: _modifiedRevealHorizontalRightPadding,
        onContentWidthChanged: (double width) =>
            _onPaneContentWidth(false, width),
        renderIndicators: _render.renderIndicators,
        persistentCollapseControl: widget.persistentCollapseControl,
        highlighter: widget.modifiedHighlighter ?? widget.originalHighlighter,
      ),
    );
  }

  Widget _withInlineOverview({
    required Widget pane,
    required List<DiffRow> rows,
    required SemiDiffTheme theme,
    required double rulerWidth,
  }) {
    if (rulerWidth <= 0) return pane;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.only(right: rulerWidth),
          child: pane,
        ),
        // Lay out the pane first so its scroll metrics exist on the first frame.
        Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          width: rulerWidth,
          child: DiffOverviewRuler(
            rows: rows,
            metrics: _metrics,
            scroll: _scroll,
            theme: theme,
            background: widget.theme.colors.background,
            foreground: widget.theme.colors.foreground,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme = _diffTheme;
    // 1:1: `OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH` (30) is the width
    // the diff editor reserves and subtracts from the panes' width.
    final double rulerWidth = _overviewRulerEnabled
        ? DiffOverviewRuler.entireDiffOverviewWidth
        : 0;
    final String baseLabel =
        widget.semanticLabel ??
        'Diff, ${widget.languageId}, '
            '${_model.originalSource.length} lines to '
            '${_model.modifiedSource.length} lines';
    final String semanticLabel = _render.accessibilityVerbose
        ? '$baseLabel$diffAccessibilityNavigationTip'
        : baseLabel;

    return Semantics(
      label: semanticLabel,
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: _handleKeyEvent,
        child: MouseRegion(
          // The whole diff surface behaves like a text input: the I-beam
          // cursor, including over the gutters and the unchanged-region band.
          // The panes' own `MouseRegion` already uses the same cursor; this
          // makes the non-text parts match instead of falling back to the
          // arrow.
          cursor: SystemMouseCursors.text,
          child: ColoredBox(
            color: widget.theme.colors.background,
            // Last-resort clip: a scroll thumb must never paint outside the
            // diff editor's box, whatever the surrounding layout does.
            child: ClipRect(
              child: _viewerShown
                  ? _buildViewer(diffTheme)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (widget.showNavigationBar)
                          _buildNavigationBar(diffTheme),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (BuildContext context, BoxConstraints c) {
                              // 1:1: report the measured width to the layout
                              // controller; the effective mode comes from
                              // `renderSideBySide` (width fallback, compact
                              // mode, temporary inline memory).
                              _recordWidth(c.maxWidth);
                              final bool sideBySide = _layout.renderSideBySide;
                              _lastSideBySide = sideBySide;
                              // `diffEditorOptions.ts` derives
                              // `showMoves = experimental.showMoves &&
                              // renderSideBySide`, and `diffEditorViewModel.ts`
                              // feeds it to the diff computer's `computeMoves`;
                              // with no moves the compare selection is re-mapped
                              // to `undefined` (`movedTextToCompare.set(...)`).
                              // The port computes moves whenever the option is on
                              // (see `_rebuild`) so a resize does not recompute
                              // the diff, which means the inline layout has to
                              // drop the selection itself.
                              if (!sideBySide && _movedTextToCompare != null) {
                                _scheduleExitCompareMoveForInlineLayout();
                              }
                               final Widget viewport = sideBySide
                                  ? _buildSideBySide(diffTheme, rulerWidth)
                                  : widget.useTrueInlineView
                                  // `experimental.useTrueInlineView` needs
                                  // injected text, which the real modified
                                  // editor cannot render yet (see
                                  // [_buildUnified]).
                                  ? _buildUnified(diffTheme, rulerWidth)
                                  : _buildInline(diffTheme, rulerWidth);
                               // A partially scrolled gutter row can paint above
                               // its layout bounds. Keep it out of the navigation bar.
                               return ClipRect(child: viewport);
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
