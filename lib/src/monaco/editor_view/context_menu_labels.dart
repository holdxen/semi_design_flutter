// Host-overridable copy for the editor context menus (`MON-F-11 contextmenu`,
// residual "英文文案/宿主可覆盖文案").
//
// Upstream never hard-codes a menu label: every string the three menus render
// goes through `nls.localize('<key>', '<default English>')`, so the *key* is
// the stable id a host overrides (`ILocalizationService` resolves key ->
// localized string, `src/vs/base/common/l10n.ts` / `vs/nls.ts`; a translation
// bundle registered by the workbench wins over the built-in default).
//
// Evidence (upstream `bfbf12b35b9`):
//  * workbench scrollbar/minimap menu —
//    `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts:312-365`
//    (12 `context.minimap.*` keys) and the Shift+F10 action label
//    `contextmenu.ts:402` (`action.showContextMenu.label`);
//  * `MenuId.EditorContext` rows — each contributing action's own title:
//    `clipboard.ts:61,98,115,139`, `goToCommands.ts:286,354,711`,
//    `rename.ts:366`, `formatActions.ts:219`, `codeActionCommands.ts:138,188,231`,
//    `multicursor.ts:828`, `standaloneStrings.ts:65` (`contextMenuOpts`
//    defaults to `MenuId.EditorContext`, `editorExtensions.ts:370`);
//    `undo` / `redo` / `selectAll` (`editorExtensions.ts:661,695,718`) carry
//    the same keys upstream registers on `MenuId.SimpleEditorContext` /
//    `MenuId.CommandPalette` — the port lists Undo/Redo/Select All in its
//    `EditorContext` menu as a documented extension;
//  * `MenuId.StickyScrollContext` — the toggled short title
//    `stickyScrollActions.ts:33` (`localize('stickyScroll', "Sticky Scroll")`,
//    rendered because the menu uses `renderShortTitle: true`). The action's
//    own title key `toggleEditorStickyScroll` (`stickyScrollActions.ts:24`) is
//    *not* the row label and is deliberately not exposed.
//
// The port renders `MenuId.EditorContext` (`_contextMenuItems`) and the
// workbench scrollbar/minimap menu (`_scrollbarContextMenuItems`) with zh
// defaults; the sticky menu (`_stickyContextMenuItems`) defaults to upstream's
// built-in English `Sticky Scroll` (wave182), because that is exactly what
// `localize('stickyScroll', "Sticky Scroll")` renders without an installed
// bundle. [MonacoContextMenuLabels.upstreamEnglish]
// documents the built-in English upstream renders for every key the port
// reads, so a host can reproduce upstream-identical English:
//
// ```dart
// SemiCodeEditor(
//   contextMenuLabels: Map<String, String>.of(
//     MonacoContextMenuLabels.upstreamEnglish,
//   ),
//   ...
// )
// ```
//
// Keys absent from a host's map keep the port's current label, so supplying
// no map (the default) renders exactly the port's current defaults (zh for
// the two menus above, upstream English for the sticky title).
abstract final class MonacoContextMenuLabels {
  // --- MenuId.EditorContext rows ------------------------------------------

  /// `undo` — "Undo" (`editorExtensions.ts:661`).
  static const String undo = 'undo';

  /// `redo` — "Redo" (`editorExtensions.ts:695`).
  static const String redo = 'redo';

  /// `actions.clipboard.cutLabel` — "Cut" (`clipboard.ts:61`).
  static const String clipboardCut = 'actions.clipboard.cutLabel';

  /// `actions.clipboard.copyLabel` — "Copy" (`clipboard.ts:98`).
  static const String clipboardCopy = 'actions.clipboard.copyLabel';

  /// `actions.clipboard.pasteLabel` — "Paste" (`clipboard.ts:139`).
  static const String clipboardPaste = 'actions.clipboard.pasteLabel';

  /// Port-only plain-text entry of the upstream `copy as` "Copy As" submenu
  /// (`clipboard.ts:114`): upstream fills that submenu from workbench and
  /// extension contributions (`menusExtensionPoint.ts:72`), so editor core has
  /// no nls key for the row itself.
  static const String copyAsPlainText = 'port.context.copyAsPlainText';

  /// Port-only host hook rendered next to [copyAsPlainText] (upstream has no
  /// "Copy as HTML" editor-context row; only the terminal menu has one,
  /// `terminalMenus.ts:154`, a different menu id).
  static const String copyAsHtml = 'port.context.copyAsHtml';

  /// `selectAll` — "Select All" (`editorExtensions.ts:718`).
  static const String selectAll = 'selectAll';

  /// `actions.goToDecl.label` — "Go to Definition" (`goToCommands.ts:286`).
  static const String goToDecl = 'actions.goToDecl.label';

  /// `actions.previewDecl.label` — "Peek Definition" (`goToCommands.ts:354`).
  static const String previewDecl = 'actions.previewDecl.label';

  /// `references.action.label` — "Peek References" (`goToCommands.ts:711`).
  static const String referencesAction = 'references.action.label';

  /// `rename.label` — "Rename Symbol" (`rename.ts:366`).
  static const String rename = 'rename.label';

  /// `formatDocument.label` — "Format Document" (`formatActions.ts:219`).
  static const String formatDocument = 'formatDocument.label';

  /// `source.label` — "Source Action..." (`codeActionCommands.ts:188`).
  static const String sourceAction = 'source.label';

  /// `refactor.label` — "Refactor..." (`codeActionCommands.ts:138`).
  static const String refactor = 'refactor.label';

  /// `organizeImports.label` — "Organize Imports" (`codeActionCommands.ts:231`).
  static const String organizeImports = 'organizeImports.label';

  /// `changeAll.label` — "Change All Occurrences" (`multicursor.ts:828`).
  static const String changeAll = 'changeAll.label';

  /// `share` — "Share" (`clipboard.ts:115`, `MenuId.EditorContextShare`
  /// submenu title; the port renders it as a row gated on `onShare`).
  static const String share = 'share';

  /// `quickCommandActionLabel` — "Command Palette"
  /// (`standaloneStrings.ts:65`; `GotoLineAction` registers it on
  /// `MenuId.EditorContext` through `contextMenuOpts`,
  /// `standaloneCommandsQuickAccess.ts:59,67-69`).
  static const String quickCommandAction = 'quickCommandActionLabel';

  // --- MenuId.StickyScrollContext -----------------------------------------

  /// `stickyScroll` — "Sticky Scroll" (`stickyScrollActions.ts:33`, the
  /// toggled short title the checked row renders). Also the port's *default*
  /// label since wave182: `_stickyContextMenuItems` falls back to the upstream
  /// default English string, not a zh translation (the mnemonic title
  /// `"&&Sticky Scroll"`, `stickyScrollActions.ts:34`, is not rendered — the
  /// port's menus carry no mnemonics).
  static const String stickyScroll = 'stickyScroll';

  // --- workbench scrollbar / minimap menu (contextmenu.ts) -----------------

  /// `context.minimap.minimap` — "Minimap" (`contextmenu.ts:312`).
  static const String minimapMinimap = 'context.minimap.minimap';

  /// `context.minimap.renderCharacters` — "Render Characters"
  /// (`contextmenu.ts:320`).
  static const String minimapRenderCharacters =
      'context.minimap.renderCharacters';

  /// `context.minimap.size` — "Vertical size" (`contextmenu.ts:328`).
  static const String minimapSize = 'context.minimap.size';

  /// `context.minimap.size.proportional` — "Proportional"
  /// (`contextmenu.ts:333`).
  static const String minimapSizeProportional =
      'context.minimap.size.proportional';

  /// `context.minimap.size.fill` — "Fill" (`contextmenu.ts:336`).
  static const String minimapSizeFill = 'context.minimap.size.fill';

  /// `context.minimap.size.fit` — "Fit" (`contextmenu.ts:339`).
  static const String minimapSizeFit = 'context.minimap.size.fit';

  /// `context.minimap.slider` — "Slider" (`contextmenu.ts:344`).
  static const String minimapSlider = 'context.minimap.slider';

  /// `context.minimap.slider.mouseover` — "Mouse Over" (`contextmenu.ts:349`).
  static const String minimapSliderMouseover =
      'context.minimap.slider.mouseover';

  /// `context.minimap.slider.always` — "Always" (`contextmenu.ts:352`).
  static const String minimapSliderAlways = 'context.minimap.slider.always';

  /// `context.minimap.side` — "Side" (`contextmenu.ts:357`).
  static const String minimapSide = 'context.minimap.side';

  /// `context.minimap.side.right` — "Right" (`contextmenu.ts:362`).
  static const String minimapSideRight = 'context.minimap.side.right';

  /// `context.minimap.side.left` — "Left" (`contextmenu.ts:365`).
  static const String minimapSideLeft = 'context.minimap.side.left';

  // --- documented but not rendered ----------------------------------------

  /// `action.showContextMenu.label` — "Show Editor Context Menu"
  /// (`contextmenu.ts:402`): the Shift+F10 `EditorAction` label. The port
  /// executes that keybinding without a menu row, so overriding this key
  /// changes nothing — it exists so hosts and tests can address an upstream
  /// key no menu renders.
  static const String showContextMenuAction = 'action.showContextMenu.label';

  /// Every key the port's context menus read, mapped to the default English
  /// upstream renders for it. The two `port.*` keys have no upstream
  /// equivalent (see [copyAsPlainText] / [copyAsHtml]) and are intentionally
  /// absent: a host iterating this map falls back to the port's label for
  /// them.
  ///
  /// Key -> default English -> source:
  ///
  /// | key | default English | upstream |
  /// | --- | --- | --- |
  /// | `undo` | Undo | `editorExtensions.ts:661` |
  /// | `redo` | Redo | `editorExtensions.ts:695` |
  /// | `actions.clipboard.cutLabel` | Cut | `clipboard.ts:61` |
  /// | `actions.clipboard.copyLabel` | Copy | `clipboard.ts:98` |
  /// | `actions.clipboard.pasteLabel` | Paste | `clipboard.ts:139` |
  /// | `selectAll` | Select All | `editorExtensions.ts:718` |
  /// | `actions.goToDecl.label` | Go to Definition | `goToCommands.ts:286` |
  /// | `actions.previewDecl.label` | Peek Definition | `goToCommands.ts:354` |
  /// | `references.action.label` | Peek References | `goToCommands.ts:711` |
  /// | `rename.label` | Rename Symbol | `rename.ts:366` |
  /// | `formatDocument.label` | Format Document | `formatActions.ts:219` |
  /// | `source.label` | Source Action... | `codeActionCommands.ts:188` |
  /// | `refactor.label` | Refactor... | `codeActionCommands.ts:138` |
  /// | `organizeImports.label` | Organize Imports | `codeActionCommands.ts:231` |
  /// | `changeAll.label` | Change All Occurrences | `multicursor.ts:828` |
  /// | `share` | Share | `clipboard.ts:115` |
  /// | `quickCommandActionLabel` | Command Palette | `standaloneStrings.ts:65` |
  /// | `stickyScroll` | Sticky Scroll | `stickyScrollActions.ts:33` |
  /// | `context.minimap.minimap` | Minimap | `contextmenu.ts:312` |
  /// | `context.minimap.renderCharacters` | Render Characters | `contextmenu.ts:320` |
  /// | `context.minimap.size` | Vertical size | `contextmenu.ts:328` |
  /// | `context.minimap.size.proportional` | Proportional | `contextmenu.ts:333` |
  /// | `context.minimap.size.fill` | Fill | `contextmenu.ts:336` |
  /// | `context.minimap.size.fit` | Fit | `contextmenu.ts:339` |
  /// | `context.minimap.slider` | Slider | `contextmenu.ts:344` |
  /// | `context.minimap.slider.mouseover` | Mouse Over | `contextmenu.ts:349` |
  /// | `context.minimap.slider.always` | Always | `contextmenu.ts:352` |
  /// | `context.minimap.side` | Side | `contextmenu.ts:357` |
  /// | `context.minimap.side.right` | Right | `contextmenu.ts:362` |
  /// | `context.minimap.side.left` | Left | `contextmenu.ts:365` |
  /// | `action.showContextMenu.label` | Show Editor Context Menu | `contextmenu.ts:402` (not rendered) |
  static const Map<String, String> upstreamEnglish = <String, String>{
    undo: 'Undo',
    redo: 'Redo',
    clipboardCut: 'Cut',
    clipboardCopy: 'Copy',
    clipboardPaste: 'Paste',
    selectAll: 'Select All',
    goToDecl: 'Go to Definition',
    previewDecl: 'Peek Definition',
    referencesAction: 'Peek References',
    rename: 'Rename Symbol',
    formatDocument: 'Format Document',
    sourceAction: 'Source Action...',
    refactor: 'Refactor...',
    organizeImports: 'Organize Imports',
    changeAll: 'Change All Occurrences',
    share: 'Share',
    quickCommandAction: 'Command Palette',
    stickyScroll: 'Sticky Scroll',
    minimapMinimap: 'Minimap',
    minimapRenderCharacters: 'Render Characters',
    minimapSize: 'Vertical size',
    minimapSizeProportional: 'Proportional',
    minimapSizeFill: 'Fill',
    minimapSizeFit: 'Fit',
    minimapSlider: 'Slider',
    minimapSliderMouseover: 'Mouse Over',
    minimapSliderAlways: 'Always',
    minimapSide: 'Side',
    minimapSideRight: 'Right',
    minimapSideLeft: 'Left',
    showContextMenuAction: 'Show Editor Context Menu',
  };
}
