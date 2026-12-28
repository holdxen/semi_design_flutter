// Colours for the diff editor.
//
// Defaults are VSCode's own (`src/vs/platform/theme/common/colors/editorColors.ts`):
//
//   diffEditor.insertedTextBackground  #9ccc2c33 (dark) / #9ccc2c40 (light)
//   diffEditor.removedTextBackground   #ff000033
//   diffEditor.insertedLineBackground  rgba(155, 185, 85, .2)
//   diffEditor.removedLineBackground   rgba(255, 0, 0, .2)
//   diffEditor.diagonalFill            #cccccc33 (dark) / #22222233 (light)
//   diffEditor.unchangedRegionBackground            sideBar.background
//   diffEditor.unchangedRegionForeground            foreground
//   diffEditor.unchangedRegionShadow                #000000 (dark/hcDark) /
//                                                   #737373BF (light/hcLight)
//   diffEditor.insertedTextBorder                   null in vs/vs-dark; hcDark
//                                                   #33ff2eff, hcLight #374E06
//   diffEditor.removedTextBorder                    null in vs/vs-dark; hcDark
//                                                   #FF008F, hcLight #AD0707
//   diffEditorOverview.insertedForeground           null; falls back to
//                                                   insertedTextBackground * 2 alpha
//   diffEditorOverview.removedForeground            null; falls back to
//                                                   removedTextBackground * 2 alpha
//   diffEditorGutter.*                              null; falls back to the line colour
//   diffEditor.border                               null in vs/vs-dark; hc themes use
//                                                   contrastBorder
//
// `diffEditor.move.border` (#8b8b8b9c) and `diffEditor.moveActive.border`
// (#FFA500) are resolved as [SemiDiffTheme.moveBorder] /
// [SemiDiffTheme.moveActiveBorder]; their consumers are the moved-blocks
// connector overlay (`movedBlocksLinesFeature.ts` `.moved-blocks-lines
// path` / `.arrow`) and the moved-block block decorations
// (`diffEditorDecorations.ts` `.movedOriginal` / `.movedModified`, plus
// `.currentMove` for the active move). No `diffEditorOverview.*` or
// `diffEditor.unchangedRegion*` key participates in either feature.
//
// `actionBar.toggledBackground` is resolved as
// [SemiDiffTheme.toggledActionBackground]: an `ActionBar` created with
// `highlightToggledItems` paints `.actions-container.highlight-toggled
// .action-label.checked { background: var(--vscode-actionBar-toggledBackground) }`
// (`actionWidget.css`), which is how the moved-block `Compare` action shows its
// checked state (`movedBlocksLinesFeature.ts` `actionCompare.checked`). The
// editor-side registration (`actionWidget.ts`) defaults the key to
// `inputActiveOptionBackground` = `transparent(focusBorder, 0.4)` (dark) /
// `transparent(focusBorder, 0.2)` (light), i.e. `#66007FD4` / `#330090F1` for
// the built-in themes — not the workbench-level `#383a49` / `#dddddd` defaults.
//
// The line/text colours keep their alpha so the glyphs stay readable.
//
// `editor.selectionBackground` / `editor.inactiveSelectionBackground` are not
// `diffEditor.*` ids, but the inline deleted-code zone is ordinary *selectable*
// DOM text (`line-delete-selectable`, `style.css`), so the browser paints the
// native `::selection` over it, and the workbench maps `::selection` to exactly
// these two editor ids. They are resolved as [SemiDiffTheme.selection] /
// [SemiDiffTheme.inactiveSelection] for that zone's selection tint.

import 'dart:ui' show Color;

import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;

class SemiDiffTheme {
  const SemiDiffTheme({
    required this.insertedLine,
    required this.removedLine,
    required this.insertedText,
    required this.removedText,
    required this.diagonalFill,
    required this.gutterInserted,
    required this.gutterRemoved,
    required this.unchangedRegionBackground,
    required this.unchangedRegionForeground,
    required this.unchangedRegionShadow,
    required this.overviewInserted,
    required this.overviewRemoved,
    required this.border,
    this.insertedTextBorder,
    this.removedTextBorder,
    this.moveBorder = const Color(0x8B8B8B9C),
    this.moveActiveBorder = const Color(0xFFFFA500),
    this.toggledActionBackground = const Color(0x330090F1),
    this.selection = const Color(0xFFADD6FF),
    this.inactiveSelection = const Color(0xFFE5EBF1),
    this.lineNumberForeground = const Color(0xFF858585),
    this.lineNumberActiveForeground = const Color(0xFFC6C6C6),
    this.lineNumberDimmedForeground,
    this.codeLensForeground = const Color(0xFF919191),
    this.disclosureForeground = const Color(0xFF717171),
    this.disclosureHoverForeground = const Color(0xFF616161),
    this.disclosureHoverBackground = const Color(0xFFF0F0F0),
    this.disclosureRule = const Color(0x00000000),
    this.focusBorder = const Color(0xFF0090F1),
  });

  /// `diffEditor.insertedLineBackground`.
  final Color insertedLine;

  /// `diffEditor.removedLineBackground`.
  final Color removedLine;

  /// `diffEditor.insertedTextBackground`.
  final Color insertedText;

  /// `diffEditor.removedTextBackground`.
  final Color removedText;

  /// `diffEditor.diagonalFill`.
  final Color diagonalFill;

  /// `diffEditorGutter.insertedLineBackground` (falls back to the line colour).
  final Color gutterInserted;

  /// `diffEditorGutter.removedLineBackground` (falls back to the line colour).
  final Color gutterRemoved;

  /// `diffEditor.unchangedRegionBackground`.
  final Color unchangedRegionBackground;

  /// `diffEditor.unchangedRegionForeground`.
  final Color unchangedRegionForeground;

  /// `diffEditor.unchangedRegionShadow`.
  ///
  /// 1:1: `registrations.contribution.ts` registers it as
  /// `{ dark: '#000000', light: '#737373BF', hcDark: '#000000',
  /// hcLight: '#737373BF' }`. `style.css` uses it for the inset box-shadows at
  /// the top and bottom of the unchanged-region overlay's centre row
  /// (`.diff-hidden-lines .center`).
  final Color unchangedRegionShadow;

  final Color codeLensForeground;
  final Color disclosureForeground;
  final Color disclosureHoverForeground;
  final Color disclosureHoverBackground;
  final Color disclosureRule;
  final Color focusBorder;

  /// `diffEditorOverview.insertedForeground` (visible fallback).
  final Color overviewInserted;

  /// `diffEditorOverview.removedForeground` (visible fallback).
  final Color overviewRemoved;

  /// Divider between the two panes (`diffEditor.border` is null in the default
  /// themes; a subtle line separates the panes better on light backgrounds).
  final Color border;

  /// `diffEditor.insertedTextBorder`: outline around inserted text and lines.
  ///
  /// Upstream registers it as `null` in `vs` / `vs-dark` and only paints an
  /// outline in high-contrast themes (`hcDark: #33ff2eff`, `hcLight: #374E06`).
  /// `null` here means "no outline".
  final Color? insertedTextBorder;

  /// `diffEditor.move.border` (`editorColorRegistry` `diffEditorMoveBorder`,
  /// default `#8b8b8b9c`): the moved-blocks connector line and arrow.
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` draws the SVG path/arrow in this colour;
  /// `.currentMove` switches to [moveActiveBorder].
  final Color moveBorder;

  /// `diffEditor.moveActive.border` (`#FFA500`): the connector of the move the
  /// cursor is currently inside (`MovedBlocksLinesFeature` `.currentMove`).
  final Color moveActiveBorder;

  /// `editorLineNumber.foreground` (`editorColorRegistry.ts:30`): the inline
  /// deleted-code margin's line numbers. The diff's own gutter line numbers use
  /// the same colour (the inner editor's `LineNumbersOverlay` reads this key).
  final Color lineNumberForeground;

  /// `editorLineNumber.activeForeground` (`editorColorRegistry.ts:49-50`): the
  /// cursor line's line number in `relative` mode
  /// (`LineNumbersOverlay` `.active-line-number`).
  final Color lineNumberActiveForeground;

  /// `.dimmed-line-number` colour (`lineNumbers.ts:220-229`): the registered
  /// `editorLineNumber.dimmedForeground` when the theme sets it, else
  /// `editorLineNumber.foreground` at 40% alpha (`transparent(0.4)`). Null
  /// when the theme carries neither key (the dimmed rule is then not emitted,
  /// leaving the plain line-number colour). Resolved once per theme in
  /// [SemiDiffTheme.of]; the diff gutters use it for the final line when
  /// `renderFinalNewline: dimmed`.
  final Color? lineNumberDimmedForeground;

  /// `actionBar.toggledBackground`: the background of a **checked** action in an
  /// action bar created with `highlightToggledItems: true`.
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` pushes the moved block's `Compare` action
  /// into an `ActionBar` created with `{ highlightToggledItems: true }` and sets
  /// `actionCompare.checked = isActive`; `actionWidget.css` then paints
  /// `.monaco-action-bar .actions-container.highlight-toggled
  /// .action-label.checked { background:
  /// var(--vscode-actionBar-toggledBackground) !important; }`.
  ///
  /// `actionWidget.ts` registers the key as `inputActiveOptionBackground`
  /// (`transparent(focusBorder, 0.4)` dark / `transparent(focusBorder, 0.2)`
  /// light), so the built-in `vs` / `vs-dark` values are `#330090F1` /
  /// `#66007FD4`.
  final Color toggledActionBackground;

  /// `diffEditor.removedTextBorder`: outline around removed text and lines.
  ///
  /// Upstream registers it as `null` in `vs` / `vs-dark` and only paints an
  /// outline in high-contrast themes (`hcDark: #FF008F`, `hcLight: #AD0707`).
  final Color? removedTextBorder;

  /// `editor.selectionBackground`: the tint of the inline deleted-code zone's
  /// selection.
  ///
  /// The zone's deleted lines are `line-delete-selectable` text
  /// (`diffEditorViewZones.ts`), i.e. ordinary selectable DOM text, so the
  /// browser paints the *native* selection over them; `::selection` is driven by
  /// `editor.selectionBackground` (light `#ADD6FF`, dark `#264F78`).
  final Color selection;

  /// `editor.inactiveSelectionBackground`: the zone selection's tint while the
  /// modified editor does not have focus (light `#E5EBF1`, dark `#3A3D41`).
  ///
  /// A drag inside the zone does not move focus into the editor, and the
  /// diff editor's modified editor only holds focus after a click in it — this
  /// is the colour the native selection takes in that state.
  final Color inactiveSelection;

  /// 1:1: the light `vs` diff palette.
  static const SemiDiffTheme light = SemiDiffTheme(
    insertedLine: Color(0x339BB955),
    removedLine: Color(0x33FF0000),
    insertedText: Color(0x409CCC2C),
    removedText: Color(0x33FF0000),
    diagonalFill: Color(0x33222222),
    gutterInserted: Color(0x339BB955),
    gutterRemoved: Color(0x33FF0000),
    unchangedRegionBackground: Color(0xFFF3F3F3),
    unchangedRegionForeground: Color(0xFF616161),
    unchangedRegionShadow: Color(0xBF737373),
    // Upstream falls back to `diffEditor.insertedTextBackground` /
    // `removedTextBackground` with `transparent(2)` (alpha * 2).
    overviewInserted: Color(0x809CCC2C),
    overviewRemoved: Color(0x66FF0000),
    border: Color(0xFFE0E0E0),
    toggledActionBackground: Color(0x330090F1),
    selection: Color(0xFFADD6FF),
    inactiveSelection: Color(0xFFE5EBF1),
    // `editorColorRegistry.ts`: light `#237893` / `#0B216F`.
    lineNumberForeground: Color(0xFF237893),
    lineNumberActiveForeground: Color(0xFF0B216F),
  );

  /// 1:1: the dark `vs-dark` diff palette.
  static const SemiDiffTheme dark = SemiDiffTheme(
    insertedLine: Color(0x339BB955),
    removedLine: Color(0x33FF0000),
    insertedText: Color(0x339CCC2C),
    removedText: Color(0x33FF0000),
    diagonalFill: Color(0x33CCCCCC),
    gutterInserted: Color(0x339BB955),
    gutterRemoved: Color(0x33FF0000),
    unchangedRegionBackground: Color(0xFF252526),
    unchangedRegionForeground: Color(0xFFCCCCCC),
    unchangedRegionShadow: Color(0xFF000000),
    overviewInserted: Color(0x669CCC2C),
    overviewRemoved: Color(0x66FF0000),
    border: Color(0xFF2A2A2A),
    toggledActionBackground: Color(0x66007FD4),
    selection: Color(0xFF264F78),
    inactiveSelection: Color(0xFF3A3D41),
    // `editorColorRegistry.ts`: dark `#858585` / `#C6C6C6`.
    lineNumberForeground: Color(0xFF858585),
    lineNumberActiveForeground: Color(0xFFC6C6C6),
    codeLensForeground: Color(0xFF999999),
    disclosureForeground: Color(0xB3CCCCCC),
    disclosureHoverForeground: Color(0xFFCCCCCC),
    disclosureHoverBackground: Color(0xFF2A2D2E),
    focusBorder: Color(0xFF007FD4),
  );

  /// Resolves the palette from [theme]'s `diffEditor.*` color ids, falling
  /// back to the built-in light/dark values when the theme does not carry them.
  static SemiDiffTheme of(SemiCodeTheme theme) {
    final SemiDiffTheme base = theme.colors.background.computeLuminance() < 0.5
        ? dark
        : light;
    Color c(String key, Color fallback) => theme.color(key, fallback: fallback);
    final Color insertedText = c(
      'diffEditor.insertedTextBackground',
      base.insertedText,
    );
    final Color removedText = c(
      'diffEditor.removedTextBackground',
      base.removedText,
    );
    // `Color.transparent(factor)` in upstream multiplies alpha by `factor`; the
    // overview ruler falls back to the text background colour doubled.
    Color doubledAlpha(Color color) =>
        color.withValues(alpha: (color.a * 2).clamp(0.0, 1.0).toDouble());
    return SemiDiffTheme(
      insertedLine: c('diffEditor.insertedLineBackground', base.insertedLine),
      removedLine: c('diffEditor.removedLineBackground', base.removedLine),
      insertedText: insertedText,
      removedText: removedText,
      diagonalFill: c('diffEditor.diagonalFill', base.diagonalFill),
      gutterInserted: c(
        'diffEditorGutter.insertedLineBackground',
        c('diffEditor.insertedLineBackground', base.gutterInserted),
      ),
      gutterRemoved: c(
        'diffEditorGutter.removedLineBackground',
        c('diffEditor.removedLineBackground', base.gutterRemoved),
      ),
      unchangedRegionBackground: c(
        'diffEditor.unchangedRegionBackground',
        c('sideBar.background', base.unchangedRegionBackground),
      ),
      unchangedRegionForeground: c(
        'diffEditor.unchangedRegionForeground',
        c('foreground', base.unchangedRegionForeground),
      ),
      unchangedRegionShadow: c(
        'diffEditor.unchangedRegionShadow',
        base.unchangedRegionShadow,
      ),
      overviewInserted: c(
        'diffEditorOverview.insertedForeground',
        doubledAlpha(insertedText),
      ),
      overviewRemoved: c(
        'diffEditorOverview.removedForeground',
        doubledAlpha(removedText),
      ),
      border: c('diffEditor.border', base.border),
      // Upstream's registered defaults are `null` for the two non-HC bases and
      // concrete colours for `hc-black` / `hc-light`. The built-in HC palettes
      // carry the keys in `themeColors`; every other theme falls back to
      // "no outline" so ordinary light/dark diffs stay borderless.
      insertedTextBorder: _optionalColor(
        theme,
        'diffEditor.insertedTextBorder',
      ),
      removedTextBorder: _optionalColor(theme, 'diffEditor.removedTextBorder'),
      moveBorder: c('diffEditor.move.border', base.moveBorder),
      moveActiveBorder: c('diffEditor.moveActive.border', base.moveActiveBorder),
      toggledActionBackground: c(
        'actionBar.toggledBackground',
        base.toggledActionBackground,
      ),
      // `editor.selectionBackground` / `editor.inactiveSelectionBackground` are
      // already resolved on the editor palette (`SemiCodeTheme.fromThemeColors`
      // reads exactly these two keys, and the built-in palettes carry the
      // upstream values); reuse them instead of duplicating the key lookup.
      selection: theme.colors.selection,
      // The editor palette leaves the inactive colour null for custom themes
      // that only set the active one; `editorColors.ts` registers
      // `editor.inactiveSelectionBackground` as
      // `transparent(editorSelectionBackground, 0.5)`, so a theme that omits it
      // resolves to exactly that (`SemiCodeTheme.builtin`'s fallback).
      inactiveSelection:
          theme.colors.inactiveSelection ??
          theme.colors.selection.withValues(alpha: 0.5),
      lineNumberForeground: c(
        'editorLineNumber.foreground',
        base.lineNumberForeground,
      ),
      lineNumberActiveForeground: c(
        'editorLineNumber.activeForeground',
        base.lineNumberActiveForeground,
      ),
      // `editorLineNumber.dimmedForeground` is registered `null` by default
      // (`editorColorRegistry.ts:51`), so `theme.getColor` is null for the
      // built-in themes and the theming participant falls back to
      // `editorLineNumber.foreground.transparent(0.4)`
      // (`lineNumbers.ts:222-227`).
      lineNumberDimmedForeground: _dimmedLineNumberColor(
        theme,
        c('editorLineNumber.foreground', base.lineNumberForeground),
      ),
      codeLensForeground: c('editorCodeLens.foreground', base.codeLensForeground),
      disclosureForeground: c(
        'descriptionForeground',
        identical(base, dark)
            ? c('foreground', base.disclosureHoverForeground).withValues(alpha: 0.7)
            : base.disclosureForeground,
      ),
      disclosureHoverForeground: c('foreground', base.disclosureHoverForeground),
      disclosureHoverBackground: c('list.hoverBackground', base.disclosureHoverBackground),
      disclosureRule: c('widget.border', c('contrastBorder', base.disclosureRule)),
      focusBorder: c('focusBorder', base.focusBorder),
    );
  }

  /// `.dimmed-line-number`: `editorLineNumber.dimmedForeground` when set,
  /// else `editorLineNumber.foreground` at 40% alpha
  /// (`lineNumbers.ts:220-229`; the colour is registered `null`,
  /// `editorColorRegistry.ts:51`).
  static Color? _dimmedLineNumberColor(SemiCodeTheme theme, Color foreground) {
    final Color? dimmed = _optionalColor(
      theme,
      'editorLineNumber.dimmedForeground',
    );
    if (dimmed != null) return dimmed;
    return foreground.withValues(alpha: foreground.a * 0.4);
  }

  /// Resolves a colour that upstream registers as `null` by default.
  static Color? _optionalColor(SemiCodeTheme theme, String key) {
    final int? value = theme.themeColors[key];
    return value == null ? null : Color(value);
  }
}
