import '../controller/editor_options.dart';

/// Pure visibility policy for `editor.showFoldingControls`
/// (`'always' | 'never' | 'mouseover'`, default `'mouseover'`).
///
/// Derived from upstream VS Code:
///  * `src/vs/editor/contrib/folding/browser/foldingDecorations.ts:142-162`
///    (`FoldingDecorationProvider.getDecorationOption`) and the decoration
///    definitions at `:34-123`;
///  * `src/vs/editor/contrib/folding/browser/folding.css:5-31,33-46`;
///  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts:189-208,`
///    `:282-300,537-553` and `:565-569` (`StickyFoldingIcon.setVisible`);
///  * `src/vs/editor/common/config/editorOptions.ts:3047-3069` (the extra 16px
///    fold-control column is added to `lineDecorationsWidth` only when
///    `folding && showFoldingControls !== 'never'`, so `lineDecorationsWidth`
///    already includes the fold slot width used by the view geometry).

/// Whether a materialised main-gutter fold icon is opaque (`opacity: 1`).
///
/// `foldingDecorations.ts` + `folding.css`:
///  * `never` — `NO_CONTROLS_*` decorations carry no codicon class at all
///    (`false`, and `_buildFoldControls` materialises no icons anyway);
///  * collapsed — both `codicon-folding-collapsed` and
///    `codicon-folding-manual-collapsed` have `opacity: 1` unconditionally in
///    `folding.css:28-29`, in both `always` and `mouseover` modes;
///  * expanded + `always` — `EXPANDED_VISUAL_DECORATION` adds
///    `alwaysShowFoldIcons` (`folding.css:30` → `opacity: 1`);
///  * expanded + `mouseover` — `EXPANDED_AUTO_HIDE_VISUAL_DECORATION` has no
///    `alwaysShowFoldIcons`, so it is only opaque under
///    `.margin-view-overlays:hover .codicon` (`folding.css:26`, `marginHovered`).
///
/// The widget is kept in the tree with `opacity: 0` when hidden, matching CSS
/// `opacity: 0; display: flex` which remains pointer hit-testable in the DOM.
bool mainFoldIconVisible({
  required MonacoShowFoldingControls showControls,
  required bool isCollapsed,
  required bool marginHovered,
}) {
  switch (showControls) {
    case MonacoShowFoldingControls.never:
      return false;
    case MonacoShowFoldingControls.always:
      return true;
    case MonacoShowFoldingControls.mouseover:
      return isCollapsed || marginHovered;
  }
}

/// Whether the main gutter creates a fold-control icon widget/element at all.
///
/// Upstream `getDecorationOption` (`foldingDecorations.ts:145-150,118-123`)
/// selects `NO_CONTROLS_COLLAPSED_*` / `NO_CONTROLS_EXPANDED_RANGE_DECORATION`
/// for `'never'` — none sets `firstLineDecorationClassName`, so no codicon DOM
/// node exists. `folding: false` disables the folding model entirely.
bool mainFoldIconMaterialized({
  required bool folding,
  required MonacoShowFoldingControls showControls,
}) {
  return folding && showControls != MonacoShowFoldingControls.never;
}

/// Whether a collapsed range gets the `folded-background` whole-line highlight.
///
/// `getDecorationOption` (`foldingDecorations.ts:142-162`) picks the
/// `..._HIGHLIGHTED_...` variants — including
/// `NO_CONTROLS_COLLAPSED_HIGHLIGHTED_RANGE_DECORATION` (`:81-88`) for
/// `showFoldingControls: 'never'` — purely from `isCollapsed` and
/// `showFoldingHighlights` (`editor.foldingHighlight`), never from
/// `showFoldingControls`. Hidden ranges (`HIDDEN_RANGE_DECORATION`, `:131-138`)
/// never get it.
bool foldedBackgroundHighlightApplies({
  required bool folding,
  required bool isCollapsed,
  required bool isHidden,
  required bool showFoldingHighlights,
}) {
  return folding && isCollapsed && !isHidden && showFoldingHighlights;
}

/// Whether a collapsed range gets the inline `⋯` (`U+22EF`) placeholder
/// (`afterContentClassName: 'inline-folded'`, `folding.css:33-40`).
///
/// Every non-hidden collapsed variant in `getDecorationOption` sets
/// `afterContentClassName: 'inline-folded'` — including both
/// `NO_CONTROLS_COLLAPSED_*` variants (`foldingDecorations.ts:73-88`) — so it is
/// independent of both `showFoldingControls` and `showFoldingHighlights`.
bool inlineFoldPlaceholderApplies({
  required bool folding,
  required bool isCollapsed,
  required bool isHidden,
}) {
  return folding && isCollapsed && !isHidden;
}

/// Whether a sticky row creates a `StickyFoldingIcon` DOM node.
///
/// Upstream `_renderFoldingIconForLine` (`stickyScrollWidget.ts:537-548`):
/// `if (!foldingModel || showFoldingControls === 'never') return;` and returns
/// early when the line is not a folding scope start (`line !== startLineNumber`).
/// In `'never'` no invisible/hit-testable icon element is left behind; for
/// `always`/`mouseover` the icon is created and toggled with `setVisible`
/// (`opacity: 1/0`, `cursor: pointer/default`, `stickyScrollWidget.ts:565-568`).
bool stickyFoldIconMaterialized({
  required bool folding,
  required MonacoShowFoldingControls showControls,
  required bool isFoldingScope,
}) {
  return folding &&
      isFoldingScope &&
      showControls != MonacoShowFoldingControls.never;
}

/// Visibility of a materialised sticky folding icon (`setVisible`).
///
/// Upstream `stickyScrollWidget.ts`:
///  * `_renderFoldingIconForLine` (`:551`):
///    `setVisible(isOnGlyphMargin ? true : (isCollapsed || showFoldingControls === 'always'))`;
///  * `_setFoldingHoverListeners` (`:282-300`) only attaches listeners when
///    `showFoldingControls === 'mouseover'`, on `_lineNumbersDomNode` — the
///    single sticky line-number container whose width is `layoutInfo.contentLeft`
///    (`_updateWidgetWidth`, `:189-191`), i.e. glyph margin + line numbers +
///    line decorations (NOT the sticky text content and NOT per-row).
///  * Entering that strip calls `_setFoldingIconsVisibility(true)` (`:200-208`),
///    making **all** sticky fold icons visible; leaving calls
///    `_setFoldingIconsVisibility(false)` → `foldingIcon.isCollapsed`, leaving
///    only collapsed icons visible. In `'always'` no hover listeners are
///    attached and icons stay visible.
bool stickyFoldIconVisible({
  required bool folding,
  required MonacoShowFoldingControls showControls,
  required bool isCollapsed,
  required bool marginHovered,
}) {
  if (!folding || showControls == MonacoShowFoldingControls.never) {
    return false;
  }
  return showControls == MonacoShowFoldingControls.always ||
      isCollapsed ||
      marginHovered;
}
