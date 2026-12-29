// Command metadata shared by quick command (F1), quick help (`?`) and any
// future command discovery UI.
//
// Monaco gets this information from editor actions (`EditorAction.label`,
// `alias`, `precondition`, `kbOpts`) and the keybinding service. The Dart port
// keeps the same information in one pure-Dart catalog so the widget layer does
// not have to know command ids or titles:
//
//  * id       — the upstream command id passed to `controller.executeCommand`
//  * title    — the human label shown in quick command/help
//  * category — the group shown beside the label (and used for filtering)
//  * aliases  — extra search terms (English labels, synonyms)
//  * when     — optional Monaco-style context expression for availability
//  * keybindingLabel — optional explicit label (otherwise derived from the
//               default keymap by `monacoCommandKeybindingLabel`)
//
// The catalog deliberately contains no Flutter dependency. The widget owns the
// platform OS, focus context and rendering.

import 'command_history.dart';
import 'command_match.dart';
import 'context_key_service.dart';
import 'tf_idf.dart';

/// Command ids for quick-access actions handled by `SemiCodeEditor` itself
/// rather than by a controller command handler.
///
/// `editor.action.quickCommand` is upstream's `GotoLineAction.ID`
/// (`standaloneCommandsQuickAccess.ts`). `editor.action.quickHelp` is this
/// port's equivalent of the `?` quick-access provider; it has no upstream
/// editor action and is only a Dart UI action.
abstract final class MonacoQuickAccessCommands {
  static const String quickCommand = 'editor.action.quickCommand';
  static const String quickHelp = 'editor.action.quickHelp';

  /// `workbench.action.showAllSymbols`
  /// (`workbench/contrib/search/browser/searchActionsSymbol.ts:15-49`
  /// `ShowAllSymbolsAction`): `quickAccess.show('#')`, i.e. the `#` quick
  /// access provider ("Go to Symbol in Workspace...").
  static const String showAllSymbols = 'workbench.action.showAllSymbols';

  /// `contrib/codelens/browser/codelensController.ts` `ShowLensesInCurrentLine`.
  static const String showLensesInCurrentLine =
      'codelens.showLensesInCurrentLine';

  /// `contrib/links/browser/links.ts` `OpenLinkAction`.
  static const String openLink = 'editor.action.openLink';

  /// `contrib/parameterHints/browser/parameterHints.ts`.
  static const String triggerParameterHints =
      'editor.action.triggerParameterHints';
  static const String closeParameterHints = 'closeParameterHints';
  static const String showPrevParameterHint = 'showPrevParameterHint';
  static const String showNextParameterHint = 'showNextParameterHint';

  /// `contrib/codeAction/browser/codeActionCommands.ts`:
  ///   * editor.action.quickFix        CtrlCmd+.
  ///   * editor.action.refactor        CtrlCmd+Shift+R
  ///   * editor.action.sourceAction    (no default keybinding)
  ///   * editor.action.organizeImports Shift+Alt+O
  static const String quickFix = 'editor.action.quickFix';
  static const String refactor = 'editor.action.refactor';
  static const String sourceAction = 'editor.action.sourceAction';
  static const String organizeImports = 'editor.action.organizeImports';

  /// Actions that `SemiCodeEditor` dispatches itself. They are advertised to
  /// the overlay through the same metadata as controller commands, but are not
  /// registered on the controller (so `controller.executeCommand` returns
  /// false for them).
  ///
  /// `SemiCodeEditor` registers every id in this list on its controller while
  /// the widget is mounted (and removes them on dispose/controller swap), so a
  /// mounted editor can run them through `controller.executeCommand` as well
  /// as through the palette/keymap. A headless controller still returns false
  /// for them because no view exists to handle them.
  static const List<String> uiActionIds = <String>[
    quickCommand,
    quickHelp,
    showAllSymbols,
    showLensesInCurrentLine,
    openLink,
    triggerParameterHints,
    closeParameterHints,
    showPrevParameterHint,
    showNextParameterHint,
    quickFix,
    refactor,
    sourceAction,
    organizeImports,
    ...MonacoDropOrPasteCommands.uiActionIds,
  ];
}

/// Command ids from `contrib/clipboard/browser/clipboard.ts`.
///
/// The three platform clipboard commands are upstream `MultiCommand`s
/// registered only when the platform supports the corresponding browser
/// command; the Dart controller registers them when a clipboard adapter is
/// injected. `copyWithSyntaxHighlighting` is
/// `ExecCommandCopyWithSyntaxHighlightingAction` (label "Copy with Syntax
/// Highlighting", no precondition and no default keybinding: upstream passes
/// `primary: 0`).
abstract final class MonacoClipboardCommands {
  static const String copy = 'editor.action.clipboardCopyAction';
  static const String cut = 'editor.action.clipboardCutAction';
  static const String paste = 'editor.action.clipboardPasteAction';
  static const String copyWithSyntaxHighlighting =
      'editor.action.clipboardCopyWithSyntaxHighlightingAction';

  /// Every clipboard command id, in upstream registration order.
  static const List<String> allIds = <String>[
    copy,
    cut,
    paste,
    copyWithSyntaxHighlighting,
  ];
}

/// Command ids from `contrib/dropOrPasteInto` (the paste-as / post-edit chooser
/// family).
///
/// Upstream sources:
///   * `browser/copyPasteContribution.ts`: `editor.action.pasteAs`,
///     `editor.action.pasteAsText`, `editor.changePasteType` (precondition
///     `pasteWidgetVisible`, CtrlCmd+.) and `editor.hidePasteWidget`
///     (precondition `pasteWidgetVisible`, Escape).
///   * `browser/dropIntoEditorContribution.ts`: `editor.changeDropType`
///     (precondition `dropWidgetVisible`, CtrlCmd+.) and
///     `editor.hideDropWidget` (precondition `dropWidgetVisible`, Escape).
///
/// The controller owns the provider registries, so these are view-level actions
/// of `SemiCodeEditor` (registered while the widget is mounted and listed in
/// [MonacoQuickAccessCommands.uiActionIds]).
abstract final class MonacoDropOrPasteCommands {
  /// `PasteAsAction.ID` (label "Paste As…", precondition `writable`).
  static const String pasteAs = 'editor.action.pasteAs';

  /// `editor.action.pasteAsText` (label "Paste as Text", precondition
  /// `writable`).
  static const String pasteAsText = 'editor.action.pasteAsText';

  /// `changePasteTypeCommandId` (label "Show paste options…").
  static const String changePasteType = 'editor.changePasteType';

  /// `editor.hidePasteWidget` (Escape while `pasteWidgetVisible`).
  static const String hidePasteWidget = 'editor.hidePasteWidget';

  /// `changeDropTypeCommandId` (label "Show drop options…").
  static const String changeDropType = 'editor.changeDropType';

  /// `editor.hideDropWidget` (Escape while `dropWidgetVisible`).
  static const String hideDropWidget = 'editor.hideDropWidget';

  static const List<String> uiActionIds = <String>[
    pasteAs,
    pasteAsText,
    changePasteType,
    hidePasteWidget,
    changeDropType,
    hideDropWidget,
  ];
}

/// Internal command ids from `contrib/smartSelect/browser/smartSelect.ts`.
abstract final class MonacoSmartSelectCommands {
  /// `CommandsRegistry.registerCommand('_executeSelectionRangeProvider', ...)`:
  /// the extension-facing bridge for `vscode.executeSelectionRangeProvider`
  /// (`vs/workbench/api/common/extHostApiCommands.ts`). It takes the positions
  /// to query and returns the selection-range chains.
  ///
  /// Like upstream it is an internal command: it has no palette entry (a
  /// palette row cannot supply the positions argument) and no default
  /// keybinding.
  static const String executeSelectionRangeProvider =
      '_executeSelectionRangeProvider';
}

/// Command ids from `contrib/structuralDiff/common/structuralDiff.contribution.ts`.
abstract final class MonacoStructuralDiffCommands {
  /// `CommandsRegistry.registerCommand('_executeStructuralDiffProvider', ...)`
  /// (`structuralDiff.contribution.ts:17-40`): the extension-facing bridge for
  /// `vscode.executeStructuralDiffProvider` (`extHostApiCommands.ts:387-391`).
  /// It takes the original/modified resource URIs and resolves to the
  /// `StructuralDiffResult` (or `undefined` when no provider supplies one).
  ///
  /// Like upstream it is an internal command: it has no palette entry (a
  /// palette row cannot supply the two URI arguments) and no default
  /// keybinding (upstream registers none for it).
  static const String executeStructuralDiffProvider =
      '_executeStructuralDiffProvider';
}

/// Command ids for the view-level actions registered by a mounted
/// `SemiCodeEditor` (fold/unfold, navigation pickers, context menu, rename,
/// goto line, hover, suggest, sticky scroll).
///
/// These actions need the widget's overlay state or provider registries, so
/// they are not part of the pure-Dart controller's built-in set. The widget
/// registers them on its controller while attached and unregisters them on
/// dispose, which makes `controller.executeCommand(id)` and keybindings able
/// to reach them (MON-CORE-06).
abstract final class MonacoViewCommands {
  // `contrib/folding/browser/folding.ts`.
  static const String fold = 'editor.fold';
  static const String unfold = 'editor.unfold';
  static const String toggleFold = 'editor.toggleFold';
  static const String foldRecursively = 'editor.foldRecursively';
  static const String unfoldRecursively = 'editor.unfoldRecursively';
  static const String toggleFoldRecursively = 'editor.toggleFoldRecursively';
  static const String foldAll = 'editor.foldAll';
  static const String unfoldAll = 'editor.unfoldAll';
  static const String foldAllBlockComments = 'editor.foldAllBlockComments';
  static const String foldAllMarkerRegions = 'editor.foldAllMarkerRegions';
  static const String unfoldAllMarkerRegions = 'editor.unfoldAllMarkerRegions';
  static const String foldAllExcept = 'editor.foldAllExcept';
  static const String unfoldAllExcept = 'editor.unfoldAllExcept';
  static const String toggleImportFold = 'editor.toggleImportFold';
  static const String createFoldingRangeFromSelection =
      'editor.createFoldingRangeFromSelection';
  static const String removeManualFoldingRanges =
      'editor.removeManualFoldingRanges';
  static const String gotoParentFold = 'editor.gotoParentFold';
  static const String gotoPreviousFold = 'editor.gotoPreviousFold';
  static const String gotoNextFold = 'editor.gotoNextFold';

  // Upstream registers `FoldLevelAction` for levels 1..7 in a loop
  // (`FoldLevelAction.ID(level)` = `editor.foldLevel<level>`).
  static const String foldLevel1 = 'editor.foldLevel1';
  static const String foldLevel2 = 'editor.foldLevel2';
  static const String foldLevel3 = 'editor.foldLevel3';
  static const String foldLevel4 = 'editor.foldLevel4';
  static const String foldLevel5 = 'editor.foldLevel5';
  static const String foldLevel6 = 'editor.foldLevel6';
  static const String foldLevel7 = 'editor.foldLevel7';

  /// `editor.foldLevel1` .. `editor.foldLevel7`, in level order.
  static const List<String> foldLevelIds = <String>[
    foldLevel1,
    foldLevel2,
    foldLevel3,
    foldLevel4,
    foldLevel5,
    foldLevel6,
    foldLevel7,
  ];

  /// The 1-based level carried by a `editor.foldLevel<N>` id, or null for any
  /// other id.
  static int? foldLevelOf(String id) {
    const String prefix = 'editor.foldLevel';
    if (!id.startsWith(prefix)) return null;
    final int? level = int.tryParse(id.substring(prefix.length));
    if (level == null || level < 1 || level > 7) return null;
    return level;
  }

  // `contrib/gotoSymbol`, `contrib/contextmenu`, `contrib/rename`,
  // `standalone/browser/quickAccess`, `contrib/hover`, `contrib/suggest`,
  // `contrib/stickyScroll`.
  static const String quickOutline = 'editor.action.quickOutline';
  static const String revealDefinition = 'editor.action.revealDefinition';
  static const String peekDefinition = 'editor.action.peekDefinition';

  /// `contrib/gotoSymbol/browser/goToCommands.ts:743`
  /// (`GenericGoToLocationAction`): "Go to Any Symbol". Upstream constructs the
  /// action with an explicit `Location[]` reference list, so the port's handler
  /// takes the location(s) as its command argument (see
  /// `SemiCodeEditor._runGoToLocation`).
  static const String goToLocation = 'editor.action.goToLocation';

  /// `contrib/gotoSymbol/browser/goToCommands.ts:447`
  /// (`PeekDeclarationAction` + `DeclarationAction`): title "Peek Declaration",
  /// precondition `hasDeclarationProvider && !inPeekEditor &&
  /// !isInEmbeddedEditor`, `openInPeek: true`, menu
  /// `MenuId.EditorContextPeek` group `peek` order 3 and **no** default
  /// keybinding.
  static const String peekDeclaration = 'editor.action.peekDeclaration';

  /// `contrib/gotoSymbol/browser/goToCommands.ts:403` `GoToDeclarationAction`
  /// (`DeclarationAction` with `openToSide: false, openInPeek: false`): title
  /// "Go to Declaration", precondition `hasDeclarationProvider &&
  /// !isInEmbeddedEditor`, menu `MenuId.EditorContext` group `navigation`
  /// order 1.3, and **no** default keybinding.
  static const String revealDeclaration = 'editor.action.revealDeclaration';
  static const String goToReferences = 'editor.action.goToReferences';
  static const String peekReferences = 'editor.action.referenceSearch.trigger';

  // --- references peek / generic goto-symbol command family ---------------
  //
  // Upstream sources (VS Code `bfbf12b35b9`):
  //   * `contrib/gotoSymbol/browser/goToCommands.ts`:
  //       - `editor.action.referenceSearch.trigger` (PeekReferencesAction,
  //         already [peekReferences] above; no default keybinding, only the
  //         `MenuId.EditorContextPeek` menu item);
  //       - `editor.action.findReferences`, `editor.action.goToLocations`,
  //         `editor.action.peekLocations` — `CommandsRegistry` commands that
  //         take (uri, position, locations, multiple, …) arguments;
  //   * `contrib/gotoSymbol/browser/peek/referencesController.ts`:
  //       - `closeReferenceSearch` (+ alias `closeReferenceSearchEditor`),
  //       - `goToNextReference` / `goToPreviousReference`,
  //       - `revealReference` (Enter; mac secondary `Cmd+DownArrow`, weight
  //         `WorkbenchContrib`),
  //       - `openReferenceToSide` (Ctrl+Enter; mac `WinCtrl+Enter` = Ctrl+Enter,
  //         weight `EditorContrib`),
  //       - `openReference` (`CommandsRegistry`, no default keybinding);
  //   * `contrib/gotoSymbol/browser/symbolNavigation.ts`:
  //       - `editor.gotoNextSymbolFromResult`,
  //       - `editor.gotoNextSymbolFromResult.cancel`.
  //
  // These ids are deliberately **not** part of [allIds]: a host may drive the
  // references-peek session itself (`ReferencesModel` +
  // `ReferencePeekController` in `editor_view/reference_peek_widget.dart`)
  // without a `SemiCodeEditor`; a mounted `SemiCodeEditor` registers the
  // family through `_registerViewCommands`, like the other view-owned commands.
  static const String findReferences = 'editor.action.findReferences';
  static const String goToLocations = 'editor.action.goToLocations';
  static const String peekLocations = 'editor.action.peekLocations';
  static const String closeReferenceSearch = 'closeReferenceSearch';
  static const String goToNextReference = 'goToNextReference';
  static const String goToPreviousReference = 'goToPreviousReference';
  static const String revealReference = 'revealReference';
  static const String openReferenceToSide = 'openReferenceToSide';
  static const String openReference = 'openReference';
  static const String gotoNextSymbolFromResult =
      'editor.gotoNextSymbolFromResult';
  static const String gotoNextSymbolFromResultCancel =
      'editor.gotoNextSymbolFromResult.cancel';

  /// The references-peek command family (see the field docs above).
  ///
  /// Kept separate from [allIds] because the host owns their handlers; they
  /// still have quick-command metadata in `MonacoCommandCatalog.builtIn` and
  /// default keybindings in `default_keybindings.dart`.
  static const List<String> referencePeekIds = <String>[
    peekReferences,
    findReferences,
    goToLocations,
    peekLocations,
    closeReferenceSearch,
    goToNextReference,
    goToPreviousReference,
    revealReference,
    openReferenceToSide,
    openReference,
    gotoNextSymbolFromResult,
    gotoNextSymbolFromResultCancel,
  ];

  static const String showContextMenu = 'editor.action.showContextMenu';
  static const String rename = 'editor.action.rename';
  static const String gotoLine = 'editor.action.gotoLine';
  static const String gotoOffset = 'editor.action.gotoOffset';
  static const String showHover = 'editor.action.showHover';
  // `contrib/hover/browser/hoverActionIds.ts`: `increaseHoverVerbosityLevel` /
  // `decreaseHoverVerbosityLevel` ("Increase/Decrease Hover Verbosity Level"),
  // registered as `Increase/DecreaseHoverVerbosityLevel` in `hoverActions.ts`
  // with precondition `EditorContextKeys.hoverVisible` (the
  // `editorHoverVisible` context key) and **no** `kbOpts` — the actions are
  // only reachable through the hover's own verbosity buttons, so the port adds
  // no default keybinding either.
  static const String increaseHoverVerbosity =
      'editor.action.increaseHoverVerbosityLevel';
  static const String decreaseHoverVerbosity =
      'editor.action.decreaseHoverVerbosityLevel';
  // `contrib/hover/browser/hoverActions.ts` `ShowDefinitionPreviewHoverAction`:
  // "Show Definition Preview Hover", precondition `undefined`, no `kbOpts`.
  static const String showDefinitionPreviewHover =
      'editor.action.showDefinitionPreviewHover';
  // `contrib/hover/browser/hoverActionIds.ts`
  // `INCREASE/DECREASE_HOVER_VERBOSITY_ACCESSIBLE_ACTION_ID` — the ids of the
  // two `IAction`s the hover accessible view shows
  // (`hoverAccessibleViews.ts` `HoverAccessibleViewProvider.get actions`).
  // Upstream registers them only as accessible-view actions, never as editor
  // commands: `_getActionFor` builds `new Action(accessibleActionId, …)` whose
  // handler runs the *plain* editor action with `{ index:
  // focusedHoverPartIndex, focus: false }`. They report `enabled` from
  // `doesHoverAtIndexSupportVerbosityAction`.
  static const String increaseHoverVerbosityFromAccessibleView =
      'editor.action.increaseHoverVerbosityLevelFromAccessibleView';
  static const String decreaseHoverVerbosityFromAccessibleView =
      'editor.action.decreaseHoverVerbosityLevelFromAccessibleView';
  static const String triggerSuggest = 'editor.action.triggerSuggest';
  // `contrib/suggest/browser/suggestController.ts`: `toggleSuggestionDetails`
  // (the "Show More"/"Show Less" status bar action).
  static const String toggleSuggestionDetails =
      'editor.action.toggleSuggestionDetails';
  // `contrib/suggest/browser/suggestController.ts`: `toggleSuggestionFocus`
  // (precondition `SuggestContext.Visible` = `suggestWidgetVisible`;
  // Ctrl+Alt+Space on every platform, weight `EditorContrib + 90`).
  static const String toggleSuggestionFocus =
      'editor.action.toggleSuggestionFocus';
  // `contrib/suggest/browser/suggestController.ts`: `suggestWidgetCopy`
  // (precondition + `kbExpr` `SuggestContext.DetailsFocused` =
  // `suggestWidgetDetailsFocused`; CtrlCmd+C with a Windows Ctrl+Insert
  // secondary, weight `EditorContrib + 90 + 10`).
  static const String suggestWidgetCopy = 'suggestWidgetCopy';
  // `contrib/inlineCompletions/browser/controller/commands.ts` +
  // `commandIds.ts`.
  static const String inlineSuggestTrigger =
      'editor.action.inlineSuggest.trigger';
  static const String inlineSuggestAccept =
      'editor.action.inlineSuggest.commit';
  static const String inlineSuggestAcceptNextWord =
      'editor.action.inlineSuggest.acceptNextWord';
  static const String inlineSuggestAcceptNextLine =
      'editor.action.inlineSuggest.acceptNextLine';
  static const String inlineSuggestHide = 'editor.action.inlineSuggest.hide';
  static const String inlineSuggestShowNext =
      'editor.action.inlineSuggest.showNext';
  static const String inlineSuggestShowPrevious =
      'editor.action.inlineSuggest.showPrevious';
  // The remaining inline-completion command ids (`commandIds.ts` +
  // `commands.ts`). See the metadata block below for their upstream
  // preconditions and the port's explicit no-op/unsupported semantics.
  static const String inlineSuggestCommitAlternativeAction =
      'editor.action.inlineSuggest.commitAlternativeAction';
  static const String inlineSuggestJump = 'editor.action.inlineSuggest.jump';
  static const String inlineSuggestToggleShowCollapsed =
      'editor.action.inlineSuggest.toggleShowCollapsed';
  static const String inlineSuggestRenameSymbol =
      'editor.action.inlineSuggest.renameSymbol';
  static const String inlineSuggestToggleAlwaysShowToolbar =
      'editor.action.inlineSuggest.toggleAlwaysShowToolbar';
  static const String inlineSuggestDevExtractRepro =
      'editor.action.inlineSuggest.dev.extractRepro';
  static const String toggleStickyScroll = 'editor.action.toggleStickyScroll';

  // `contrib/stickyScroll/browser/stickyScrollActions.ts`:
  //   * focusStickyScroll — "Focus Editor Sticky Scroll", precondition
  //     `config.editor.stickyScroll.enabled && stickyScrollVisible`, no
  //     keybinding;
  //   * selectNextStickyScrollLine — DownArrow,
  //   * selectPreviousStickyScrollLine — UpArrow,
  //   * goToFocusedStickyScrollLine — Enter,
  //   * selectEditor — Escape,
  //     all four with precondition `stickyScrollFocused == true` and weight
  //     `KeybindingWeight.EditorContrib`.
  static const String focusStickyScroll = 'editor.action.focusStickyScroll';
  static const String selectNextStickyScrollLine =
      'editor.action.selectNextStickyScrollLine';
  static const String selectPreviousStickyScrollLine =
      'editor.action.selectPreviousStickyScrollLine';
  static const String goToFocusedStickyScrollLine =
      'editor.action.goToFocusedStickyScrollLine';
  static const String selectEditor = 'editor.action.selectEditor';

  /// Every sticky-scroll action id: the toggle plus the focus family.
  static const List<String> stickyScrollIds = <String>[
    toggleStickyScroll,
    focusStickyScroll,
    selectNextStickyScrollLine,
    selectPreviousStickyScrollLine,
    goToFocusedStickyScrollLine,
    selectEditor,
  ];

  // `contrib/find/browser/findModel.ts` (FindCommandIds).
  static const String find = 'actions.find';
  static const String findWithSelection = 'actions.findWithSelection';
  static const String startFindReplace = 'editor.action.startFindReplaceAction';
  static const String nextMatchFind = 'editor.action.nextMatchFindAction';
  static const String previousMatchFind =
      'editor.action.previousMatchFindAction';
  static const String replaceOne = 'editor.action.replaceOne';
  static const String replaceAll = 'editor.action.replaceAll';
  static const String selectAllMatches = 'editor.action.selectAllMatches';
  static const String closeFindWidget = 'closeFindWidget';
  static const String toggleFindCaseSensitive = 'toggleFindCaseSensitive';
  static const String toggleFindWholeWord = 'toggleFindWholeWord';
  static const String toggleFindRegex = 'toggleFindRegex';
  static const String toggleFindInSelection = 'toggleFindInSelection';
  // The find contribution's remaining command ids (`FIND_IDS` in
  // `contrib/find/browser/findModel.ts`):
  //   * `editor.actions.findWithArgs` (`StartFindWithArgsAction`);
  //   * `editor.action.goToMatchFindAction` (`MoveToMatchFindAction`,
  //     precondition `findWidgetVisible`);
  //   * `editor.action.nextSelectionMatchFindAction` /
  //     `editor.action.previousSelectionMatchFindAction`
  //     (`SelectionMatchFindAction.run` family);
  //   * `togglePreserveCase` (`TogglePreserveCaseCommand`, no precondition).
  static const String findWithArgs = 'editor.actions.findWithArgs';
  static const String goToMatchFind = 'editor.action.goToMatchFindAction';
  static const String nextSelectionMatchFind =
      'editor.action.nextSelectionMatchFindAction';
  static const String previousSelectionMatchFind =
      'editor.action.previousSelectionMatchFindAction';
  static const String togglePreserveCase = 'togglePreserveCase';

  // `contrib/colorPicker/browser/standaloneColorPicker/
  // standaloneColorPickerActions.ts`:
  //   * editor.action.showOrFocusStandaloneColorPicker (EditorAction2, only in
  //     MenuId.CommandPalette, no default keybinding);
  //   * editor.action.hideColorPicker (Escape, precondition
  //     `standaloneColorPickerVisible == true`);
  //   * editor.action.insertColorWithStandaloneColorPicker (Enter,
  //     precondition `standaloneColorPickerFocused == true`).
  static const String showOrFocusStandaloneColorPicker =
      'editor.action.showOrFocusStandaloneColorPicker';
  static const String hideColorPicker = 'editor.action.hideColorPicker';
  static const String insertColorWithStandaloneColorPicker =
      'editor.action.insertColorWithStandaloneColorPicker';

  static const List<String> allIds = <String>[
    fold,
    unfold,
    toggleFold,
    foldRecursively,
    unfoldRecursively,
    toggleFoldRecursively,
    foldAll,
    unfoldAll,
    foldAllBlockComments,
    foldAllMarkerRegions,
    unfoldAllMarkerRegions,
    foldAllExcept,
    unfoldAllExcept,
    toggleImportFold,
    createFoldingRangeFromSelection,
    removeManualFoldingRanges,
    gotoParentFold,
    gotoPreviousFold,
    gotoNextFold,
    foldLevel1,
    foldLevel2,
    foldLevel3,
    foldLevel4,
    foldLevel5,
    foldLevel6,
    foldLevel7,
    quickOutline,
    revealDefinition,
    peekDefinition,
    goToLocation,
    peekDeclaration,
    revealDeclaration,
    goToReferences,
    peekReferences,
    showContextMenu,
    rename,
    gotoLine,
    gotoOffset,
    showHover,
    increaseHoverVerbosity,
    decreaseHoverVerbosity,
    showDefinitionPreviewHover,
    increaseHoverVerbosityFromAccessibleView,
    decreaseHoverVerbosityFromAccessibleView,
    triggerSuggest,
    toggleSuggestionDetails,
    toggleSuggestionFocus,
    suggestWidgetCopy,
    inlineSuggestTrigger,
    inlineSuggestAccept,
    inlineSuggestAcceptNextWord,
    inlineSuggestAcceptNextLine,
    inlineSuggestHide,
    inlineSuggestShowNext,
    inlineSuggestShowPrevious,
    inlineSuggestCommitAlternativeAction,
    inlineSuggestJump,
    inlineSuggestToggleShowCollapsed,
    inlineSuggestRenameSymbol,
    inlineSuggestToggleAlwaysShowToolbar,
    inlineSuggestDevExtractRepro,
    toggleStickyScroll,
    focusStickyScroll,
    selectNextStickyScrollLine,
    selectPreviousStickyScrollLine,
    goToFocusedStickyScrollLine,
    selectEditor,
    find,
    findWithSelection,
    startFindReplace,
    nextMatchFind,
    previousMatchFind,
    replaceOne,
    replaceAll,
    selectAllMatches,
    closeFindWidget,
    toggleFindCaseSensitive,
    toggleFindWholeWord,
    toggleFindRegex,
    toggleFindInSelection,
    findWithArgs,
    goToMatchFind,
    nextSelectionMatchFind,
    previousSelectionMatchFind,
    togglePreserveCase,
    showOrFocusStandaloneColorPicker,
    hideColorPicker,
    insertColorWithStandaloneColorPicker,
  ];
}

/// Static description of one editor command.
class MonacoCommandMetadata {
  const MonacoCommandMetadata({
    required this.id,
    required this.title,
    required this.category,
    this.aliases = const <String>[],
    this.when,
    this.keybindingLabel,
    this.showInQuickAccess = true,
  });

  /// Command id passed to `MonacoEditorController.executeCommand`.
  final String id;

  /// Human-readable label shown in quick command and quick help.
  final String title;

  /// Group label (for example 导航, 编辑, 行操作).
  final String category;

  /// Additional search terms. English labels and common synonyms live here so
  /// both Chinese and English queries find the command.
  final List<String> aliases;

  /// Optional Monaco-style `when` expression. Null means always available.
  /// Evaluated against the editor's context keys; read-only editing commands
  /// use `!editorReadonly`.
  final String? when;

  /// Optional explicit keybinding label. When null, quick command/help derive
  /// one from the default keymap for the current platform.
  final String? keybindingLabel;

  /// Whether the command is worth listing in quick command/help.
  ///
  /// Internal commands that need a structured argument and cannot run from a
  /// palette (for example `editor.action.applyTextEdits`) keep their metadata
  /// but are hidden from both overlays.
  final bool showInQuickAccess;

  /// Evaluates [when] against [context]. A malformed expression is treated as
  /// unavailable rather than crashing the keyboard path (same policy as
  /// `KeybindingResolver`).
  bool isAvailable(ContextKeyService context) {
    final String? expression = when;
    if (expression == null || expression.trim().isEmpty) return true;
    try {
      return context.evaluate(expression);
    } on FormatException {
      return false;
    }
  }
}

/// One row of the quick command/help picker.
///
/// Mirrors upstream `ICommandQuickPick` + `IQuickPickSeparator`:
///  * [separatorLabel] non-null marks a separator ("recently used", "similar
///    commands", "other commands");
///  * [descriptor] carries the command of a command row;
///  * [labelHighlights] are the label ranges upstream forwards as
///    `highlights.label` (rendered highlighted by the quick picker);
///  * [detail] replaces the category when several commands share a label;
///    upstream sets `description = commandId` in that case;
///  * [tfIdfScore] marks "similar commands" results and keeps them at the
///    bottom of the list (`AbstractCommandsQuickAccessProvider`).
class MonacoCommandQuickPick {
  const MonacoCommandQuickPick.command(
    this.descriptor, {
    this.labelHighlights = const <MonacoCommandMatch>[],
    this.detail,
    this.tfIdfScore,
  }) : separatorLabel = null;

  const MonacoCommandQuickPick.separator(this.separatorLabel)
    : descriptor = null,
      labelHighlights = const <MonacoCommandMatch>[],
      detail = null,
      tfIdfScore = null;

  final String? separatorLabel;
  final MonacoCommandMetadata? descriptor;
  final List<MonacoCommandMatch> labelHighlights;
  final String? detail;
  final double? tfIdfScore;

  bool get isSeparator => separatorLabel != null;
}

/// A command plus the catalog metadata.
///
/// The controller exposes registered commands as descriptors; the overlays
/// combine those descriptors with quick-access UI actions and filter them.
class MonacoCommandCatalog {
  MonacoCommandCatalog(Iterable<MonacoCommandMetadata> descriptors)
    : descriptors = List<MonacoCommandMetadata>.unmodifiable(descriptors) {
    for (final MonacoCommandMetadata descriptor in this.descriptors) {
      _byId[descriptor.id] = descriptor;
    }
  }

  /// Built-in metadata for every command registered by the Dart controller
  /// (including conditional formatting/clipboard commands and argument-only
  /// commands that are hidden from quick access).
  static final MonacoCommandCatalog builtIn = MonacoCommandCatalog(
    _buildBuiltInDescriptors(),
  );

  final List<MonacoCommandMetadata> descriptors;
  final Map<String, MonacoCommandMetadata> _byId =
      <String, MonacoCommandMetadata>{};

  MonacoCommandMetadata? metadataFor(String id) => _byId[id];

  /// Keeps only descriptors that are executable, available in [context], and
  /// visible in quick access.
  ///
  /// [availableIds] is the set of ids that currently have a handler. For the
  /// widget that is `controller.registeredCommandIds` plus the quick-access UI
  /// actions; for tests it can be any set. [includeHidden] can be used by
  /// diagnostics to inspect commands with `showInQuickAccess == false`.
  static List<MonacoCommandMetadata> availableCommands(
    Iterable<MonacoCommandMetadata> descriptors, {
    required Set<String> availableIds,
    ContextKeyService? context,
    bool includeHidden = false,
  }) {
    final ContextKeyService effective = context ?? ContextKeyService();
    return descriptors
        .where(
          (MonacoCommandMetadata descriptor) =>
              availableIds.contains(descriptor.id) &&
              (includeHidden || descriptor.showInQuickAccess) &&
              descriptor.isAvailable(effective),
        )
        .toList(growable: false);
  }

  /// Command rows only (no separators), in quick-access order.
  ///
  /// Kept for callers that only need the descriptors (host tests and other
  /// discovery surfaces). The picker should use [quickAccessEntries], which
  /// adds upstream's groups, duplicate-label detail and match highlights.
  ///
  /// See [quickAccessEntries] for the matching/ordering rules.
  List<MonacoCommandMetadata> search(
    String query, {
    required Iterable<MonacoCommandMetadata> candidates,
    List<String> recentCommandIds = const <String>[],
  }) {
    final CommandsHistory history = CommandsHistory(length: 1 << 20);
    // recency is expressed by list position (most recent first), matching the
    // historical signature of this helper.
    for (int i = recentCommandIds.length - 1; i >= 0; i--) {
      history.push(recentCommandIds[i]);
    }
    return <MonacoCommandMetadata>[
      for (final MonacoCommandQuickPick pick in quickAccessEntries(
        query,
        candidates: candidates,
        history: history,
      ))
        if (pick.descriptor != null) pick.descriptor!,
    ];
  }

  /// Filters, highlights and groups [candidates] for quick command/help.
  ///
  /// Mirrors `AbstractCommandsQuickAccessProvider._getPicks`:
  ///  * a command matches when the label/alias/word filter matches, when the
  ///    query is exactly its id, or when TF-IDF similarity is above `0.5`
  ///    (filters of at least 3 characters, at most 5 results);
  ///  * matching commands carry the label highlight ranges from
  ///    `or(matchesBaseContiguousSubString, matchesWords)`;
  ///  * duplicate labels get the command id as detail (upstream `description`);
  ///  * ordering is "similar commands" last, then recently used (MRU counter),
  ///    then label; the Developer category sinks below other untouched
  ///    commands;
  ///  * separators are emitted for "recently used", "similar commands" and
  ///    "other commands".
  ///
  /// Port adaptation (documented, not silent): the direct match keeps this
  /// port's existing rule (every whitespace-separated term must occur
  /// case-insensitively in the title, an alias, the category or the id), which
  /// is a superset of upstream's label/alias filter; it also keeps the
  /// category searchable, which the previous quick command already exposed.
  List<MonacoCommandQuickPick> quickAccessEntries(
    String query, {
    required Iterable<MonacoCommandMetadata> candidates,
    CommandsHistory? history,
    Set<String>? suggestedCommandIds,
  }) {
    final List<MonacoCommandMetadata> all = candidates.toList(growable: false);
    final String trimmed = query.trim();
    final List<String> terms = trimmed.isEmpty
        ? const <String>[]
        : trimmed.toLowerCase().split(RegExp(r'\s+'));

    final List<MonacoCommandQuickPick> matched = <MonacoCommandQuickPick>[];
    final Set<String> matchedIds = <String>{};
    final Map<String, String> labelToId = <String, String>{};
    for (final MonacoCommandMetadata descriptor in all) {
      if (!_matchesAll(descriptor, terms)) continue;
      matched.add(
        MonacoCommandQuickPick.command(
          descriptor,
          labelHighlights: terms.isEmpty
              ? const <MonacoCommandMatch>[]
              : commandHighlightRanges(terms, descriptor.title.toLowerCase()),
        ),
      );
      matchedIds.add(descriptor.id);
      labelToId.putIfAbsent(descriptor.title, () => descriptor.id);
    }

    // Upstream TF-IDF tier: only for filters of at least 3 characters and only
    // for commands that did not match directly. `TFIDF_THRESHOLD = 0.5`,
    // `TFIDF_MAX_RESULTS = 5`.
    final List<MonacoCommandQuickPick> similar = <MonacoCommandQuickPick>[];
    if (trimmed.length >= 3) {
      final TfIdfCalculator calculator = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          for (final MonacoCommandMetadata descriptor in all)
            TfIdfDocument(
              key: descriptor.id,
              textChunks: <String>[_tfIdfChunk(descriptor)],
            ),
        ]);
      final List<NormalizedTfIdfScore> scores = normalizeTfIdfScores(
        calculator.calculateScores(trimmed),
      );
      int added = 0;
      for (final NormalizedTfIdfScore score in scores) {
        if (added >= 5) break;
        if (score.score <= 0.5) continue;
        if (matchedIds.contains(score.key)) continue;
        final MonacoCommandMetadata? descriptor = all
            .where((MonacoCommandMetadata d) => d.id == score.key)
            .firstOrNull;
        if (descriptor == null) continue;
        similar.add(
          MonacoCommandQuickPick.command(descriptor, tfIdfScore: score.score),
        );
        labelToId.putIfAbsent(descriptor.title, () => descriptor.id);
        added++;
      }
    }

    final List<MonacoCommandQuickPick> picks = <MonacoCommandQuickPick>[
      ...matched,
      ...similar,
    ];

    // Duplicate labels: show the command id as detail (upstream sets
    // `description` for every pick sharing a label).
    final Map<String, int> labelCounts = <String, int>{};
    for (final MonacoCommandQuickPick pick in picks) {
      final MonacoCommandMetadata? descriptor = pick.descriptor;
      if (descriptor == null) continue;
      labelCounts[descriptor.title] = (labelCounts[descriptor.title] ?? 0) + 1;
    }
    for (int i = 0; i < picks.length; i++) {
      final MonacoCommandMetadata? descriptor = picks[i].descriptor;
      if (descriptor == null) continue;
      if ((labelCounts[descriptor.title] ?? 0) > 1) {
        picks[i] = MonacoCommandQuickPick.command(
          descriptor,
          labelHighlights: picks[i].labelHighlights,
          detail: descriptor.id,
          tfIdfScore: picks[i].tfIdfScore,
        );
      }
    }

    // Upstream keeps the candidate order for two picks in the same tier
    // ("honor the order of the array") because `Array.prototype.sort` is
    // stable; Dart's `List.sort` is not, so the candidate index is the explicit
    // tie-break for the suggested tier.
    final Map<String, int> candidateOrder = <String, int>{
      for (int i = 0; i < all.length; i++) all[i].id: i,
    };
    picks.sort(
      (MonacoCommandQuickPick a, MonacoCommandQuickPick b) =>
          _compareQuickPicks(a, b, history, suggestedCommandIds, candidateOrder),
    );

    // Group separators, matching upstream's `toCommandPick` loop.
    final List<MonacoCommandQuickPick> rows = <MonacoCommandQuickPick>[];
    bool addOtherSeparator = false;
    bool addSuggestedSeparator = true;
    // Upstream `addCommonlyUsedSeparator = !!options.suggestedCommandIds`.
    bool addCommonlyUsedSeparator = suggestedCommandIds != null;
    for (int i = 0; i < picks.length; i++) {
      final MonacoCommandQuickPick pick = picks[i];
      final String? id = pick.descriptor?.id;
      final bool isInHistory =
          id != null && history != null && history.peek(id) != null;
      if (i == 0 && isInHistory) {
        rows.add(const MonacoCommandQuickPick.separator('最近使用'));
        addOtherSeparator = true;
      }
      if (addSuggestedSeparator && pick.tfIdfScore != null) {
        rows.add(const MonacoCommandQuickPick.separator('相似命令'));
        addSuggestedSeparator = false;
      }
      if (addCommonlyUsedSeparator &&
          pick.tfIdfScore == null &&
          !isInHistory &&
          (suggestedCommandIds?.contains(id) ?? false)) {
        rows.add(const MonacoCommandQuickPick.separator('常用命令'));
        addOtherSeparator = true;
        addCommonlyUsedSeparator = false;
      }
      if (addOtherSeparator &&
          pick.tfIdfScore == null &&
          !isInHistory &&
          !(suggestedCommandIds?.contains(id) ?? false)) {
        rows.add(const MonacoCommandQuickPick.separator('其他命令'));
        addOtherSeparator = false;
      }
      rows.add(pick);
    }
    return rows;
  }

  /// Upstream `getTfIdfChunk`: label plus alias/description when different.
  String _tfIdfChunk(MonacoCommandMetadata descriptor) {
    final StringBuffer chunk = StringBuffer(descriptor.title);
    final String aliases = descriptor.aliases
        .where((String alias) => alias != descriptor.title)
        .join(' ');
    if (aliases.isNotEmpty) chunk.write(' - $aliases');
    return chunk.toString();
  }

  int _compareQuickPicks(
    MonacoCommandQuickPick a,
    MonacoCommandQuickPick b,
    CommandsHistory? history,
    Set<String>? suggestedCommandIds,
    Map<String, int> candidateOrder,
  ) {
    final MonacoCommandMetadata? aDescriptor = a.descriptor;
    final MonacoCommandMetadata? bDescriptor = b.descriptor;
    if (aDescriptor == null || bDescriptor == null) {
      return (a.separatorLabel ?? '').compareTo(b.separatorLabel ?? '');
    }

    // 1. "Similar commands" results go towards the bottom.
    final double? aScore = a.tfIdfScore;
    final double? bScore = b.tfIdfScore;
    if (aScore != null && bScore != null) {
      if (aScore == bScore) return _compareTitles(aDescriptor, bDescriptor);
      return bScore.compareTo(aScore);
    }
    if (aScore != null) return 1;
    if (bScore != null) return -1;

    // 2. Recently used commands first (larger MRU counter wins).
    final int? aCounter = history?.peek(aDescriptor.id);
    final int? bCounter = history?.peek(bDescriptor.id);
    if (aCounter != null && bCounter != null) {
      if (aCounter != bCounter) return bCounter.compareTo(aCounter);
    } else if (aCounter != null) {
      return -1;
    } else if (bCounter != null) {
      return 1;
    }

    // 3. Suggested ("commonly used") commands win over other untouched ones;
    //    two suggestions keep the candidate order (upstream returns 0 and
    //    relies on the stable sort).
    final bool aSuggested =
        suggestedCommandIds?.contains(aDescriptor.id) ?? false;
    final bool bSuggested =
        suggestedCommandIds?.contains(bDescriptor.id) ?? false;
    if (aSuggested && bSuggested) {
      final int aOrder = candidateOrder[aDescriptor.id] ?? 0;
      final int bOrder = candidateOrder[bDescriptor.id] ?? 0;
      return aOrder.compareTo(bOrder);
    }
    if (aSuggested) return -1;
    if (bSuggested) return 1;

    // 4. Untouched commands: Developer category last (upstream
    //    `Categories.Developer`).
    final bool aDeveloper = aDescriptor.category == _developer;
    final bool bDeveloper = bDescriptor.category == _developer;
    if (aDeveloper != bDeveloper) return aDeveloper ? 1 : -1;

    // 5. Fall back to the label order.
    return _compareTitles(aDescriptor, bDescriptor);
  }

  int _compareTitles(MonacoCommandMetadata a, MonacoCommandMetadata b) {
    final int byLabel = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (byLabel != 0) return byLabel;
    return a.id.compareTo(b.id);
  }

  static bool _matchesAll(
    MonacoCommandMetadata descriptor,
    List<String> terms,
  ) {
    if (terms.isEmpty) return true;
    final List<String> haystacks = <String>[
      descriptor.title,
      descriptor.category,
      descriptor.id,
      ...descriptor.aliases,
    ].map((String value) => value.toLowerCase()).toList(growable: false);
    for (final String term in terms) {
      if (!haystacks.any((String value) => value.contains(term))) {
        return false;
      }
    }
    return true;
  }
}

const String _nav = '导航';
const String _selection = '选择';
const String _edit = '编辑';
const String _lines = '行操作';
const String _transform = '转换';
const String _multiCursor = '多光标';
const String _clipboard = '剪贴板';
const String _history = '历史';
const String _format = '格式';
const String _quickAccess = '命令面板';
const String _appearance = '外观';
const String _developer = '开发';
const String _fold = '折叠';
const String _find = '查找';
/// Structural diff (`vscode.executeStructuralDiffProvider`): upstream has no
/// palette entry for the internal command, so the category is metadata only.
const String _diff = '差异';

/// Commands that mutate the document require `!editorReadonly`. Read-only safe
/// commands (movement, selection, copy, cursor undo, ...) leave `when` null.
const String _writable = '!editorReadonly';

MonacoCommandMetadata _d(
  String id,
  String title,
  String category, {
  List<String> aliases = const <String>[],
  String? when,
  String? keybindingLabel,
  bool showInQuickAccess = true,
}) => MonacoCommandMetadata(
  id: id,
  title: title,
  category: category,
  aliases: aliases,
  when: when,
  keybindingLabel: keybindingLabel,
  showInQuickAccess: showInQuickAccess,
);

List<MonacoCommandMetadata> _buildBuiltInDescriptors() {
  return <MonacoCommandMetadata>[
    // --- Cursor movement -------------------------------------------------
    _d(
      'cursorLeft',
      '向左移动光标',
      _nav,
      aliases: <String>['Cursor Left', 'Move Left', 'Left'],
    ),
    _d(
      'cursorLeftSelect',
      '向左扩展选区',
      _selection,
      aliases: <String>['Cursor Left Select', 'Extend Selection Left'],
    ),
    _d(
      'cursorRight',
      '向右移动光标',
      _nav,
      aliases: <String>['Cursor Right', 'Move Right', 'Right'],
    ),
    _d(
      'cursorRightSelect',
      '向右扩展选区',
      _selection,
      aliases: <String>['Cursor Right Select', 'Extend Selection Right'],
    ),
    _d(
      'cursorUp',
      '向上移动光标',
      _nav,
      aliases: <String>['Cursor Up', 'Move Up', 'Up'],
    ),
    _d(
      'cursorUpSelect',
      '向上扩展选区',
      _selection,
      aliases: <String>['Cursor Up Select', 'Extend Selection Up'],
    ),
    _d(
      'cursorDown',
      '向下移动光标',
      _nav,
      aliases: <String>['Cursor Down', 'Move Down', 'Down'],
    ),
    _d(
      'cursorDownSelect',
      '向下扩展选区',
      _selection,
      aliases: <String>['Cursor Down Select', 'Extend Selection Down'],
    ),
    _d(
      'cursorHome',
      '移到行首非空白',
      _nav,
      aliases: <String>['Cursor Home', 'Smart Home', 'First Non-Whitespace'],
    ),
    _d(
      'cursorHomeSelect',
      '选择到行首非空白',
      _selection,
      aliases: <String>['Cursor Home Select', 'Select to First Non-Whitespace'],
    ),
    _d(
      'cursorLineStart',
      '移到行首',
      _nav,
      aliases: <String>['Cursor Line Start', 'Go to Line Start', 'Home'],
    ),
    _d(
      'cursorLineStartSelect',
      '选择到行首',
      _selection,
      aliases: <String>['Cursor Line Start Select', 'Select to Line Start'],
    ),
    _d(
      'cursorEnd',
      '移到行尾',
      _nav,
      aliases: <String>['Cursor End', 'Go to Line End', 'End'],
    ),
    _d(
      'cursorEndSelect',
      '选择到行尾',
      _selection,
      aliases: <String>['Cursor End Select', 'Select to Line End'],
    ),
    _d(
      'cursorLineEnd',
      '移到行尾（行末）',
      _nav,
      aliases: <String>['Cursor Line End', 'Go to Line End'],
    ),
    _d(
      'cursorLineEndSelect',
      '选择到行尾（行末）',
      _selection,
      aliases: <String>['Cursor Line End Select', 'Select to Line End'],
    ),
    _d(
      'cursorWordLeft',
      '向左移动一个词',
      _nav,
      aliases: <String>['Cursor Word Left', 'Move Word Left'],
    ),
    _d(
      'cursorWordLeftSelect',
      '向左扩展一个词',
      _selection,
      aliases: <String>['Cursor Word Left Select', 'Select Word Left'],
    ),
    _d(
      'cursorWordRight',
      '向右移动一个词',
      _nav,
      aliases: <String>['Cursor Word Right', 'Move Word Right'],
    ),
    _d(
      'cursorWordRightSelect',
      '向右扩展一个词',
      _selection,
      aliases: <String>['Cursor Word Right Select', 'Select Word Right'],
    ),
    _d(
      'cursorWordStartLeft',
      '向左移到词首',
      _nav,
      aliases: <String>['Cursor Word Start Left', 'Move to Word Start Left'],
    ),
    _d(
      'cursorWordStartLeftSelect',
      '向左选择到词首',
      _selection,
      aliases: <String>['Cursor Word Start Left Select'],
    ),
    _d(
      'cursorWordEndLeft',
      '向左移到词尾',
      _nav,
      aliases: <String>['Cursor Word End Left', 'Move to Word End Left'],
    ),
    _d(
      'cursorWordEndLeftSelect',
      '向左选择到词尾',
      _selection,
      aliases: <String>['Cursor Word End Left Select'],
    ),
    _d(
      'cursorWordStartRight',
      '向右移到词首',
      _nav,
      aliases: <String>['Cursor Word Start Right', 'Move to Word Start Right'],
    ),
    _d(
      'cursorWordStartRightSelect',
      '向右选择到词首',
      _selection,
      aliases: <String>['Cursor Word Start Right Select'],
    ),
    _d(
      'cursorWordEndRight',
      '向右移到词尾',
      _nav,
      aliases: <String>['Cursor Word End Right', 'Move to Word End Right'],
    ),
    _d(
      'cursorWordEndRightSelect',
      '向右选择到词尾',
      _selection,
      aliases: <String>['Cursor Word End Right Select'],
    ),
    _d(
      'cursorWordAccessibilityLeft',
      '向左移动一个词（无障碍）',
      _nav,
      aliases: <String>['Cursor Word Accessibility Left'],
    ),
    _d(
      'cursorWordAccessibilityLeftSelect',
      '向左扩展一个词（无障碍）',
      _selection,
      aliases: <String>['Cursor Word Accessibility Left Select'],
    ),
    _d(
      'cursorWordAccessibilityRight',
      '向右移动一个词（无障碍）',
      _nav,
      aliases: <String>['Cursor Word Accessibility Right'],
    ),
    _d(
      'cursorWordAccessibilityRightSelect',
      '向右扩展一个词（无障碍）',
      _selection,
      aliases: <String>['Cursor Word Accessibility Right Select'],
    ),
    _d(
      'cursorWordPartLeft',
      '向左移动一个词段',
      _nav,
      aliases: <String>['Cursor Word Part Left', 'Move Word Part Left'],
    ),
    _d(
      'cursorWordPartLeftSelect',
      '向左扩展一个词段',
      _selection,
      aliases: <String>['Cursor Word Part Left Select'],
    ),
    _d(
      'cursorWordPartStartLeft',
      '移到词段开头',
      _nav,
      aliases: <String>['Cursor Word Part Start Left'],
    ),
    _d(
      'cursorWordPartStartLeftSelect',
      '选择到词段开头',
      _selection,
      aliases: <String>['Cursor Word Part Start Left Select'],
    ),
    _d(
      'cursorWordPartRight',
      '向右移动一个词段',
      _nav,
      aliases: <String>['Cursor Word Part Right', 'Move Word Part Right'],
    ),
    _d(
      'cursorWordPartRightSelect',
      '向右扩展一个词段',
      _selection,
      aliases: <String>['Cursor Word Part Right Select'],
    ),
    _d(
      'cursorPageUp',
      '向上翻页移动光标',
      _nav,
      aliases: <String>['Cursor Page Up', 'Page Up'],
    ),
    _d(
      'cursorPageUpSelect',
      '向上翻页扩展选区',
      _selection,
      aliases: <String>['Cursor Page Up Select', 'Select Page Up'],
    ),
    _d(
      'cursorPageDown',
      '向下翻页移动光标',
      _nav,
      aliases: <String>['Cursor Page Down', 'Page Down'],
    ),
    _d(
      'cursorPageDownSelect',
      '向下翻页扩展选区',
      _selection,
      aliases: <String>['Cursor Page Down Select', 'Select Page Down'],
    ),
    _d(
      'cursorTop',
      '移到文档开头',
      _nav,
      aliases: <String>['Cursor Top', 'Go to Top', 'Document Start'],
    ),
    _d(
      'cursorTopSelect',
      '选择到文档开头',
      _selection,
      aliases: <String>['Cursor Top Select', 'Select to Top'],
    ),
    _d(
      'cursorBottom',
      '移到文档末尾',
      _nav,
      aliases: <String>['Cursor Bottom', 'Go to Bottom', 'Document End'],
    ),
    _d(
      'cursorBottomSelect',
      '选择到文档末尾',
      _selection,
      aliases: <String>['Cursor Bottom Select', 'Select to Bottom'],
    ),
    _d(
      'editor.action.jumpToBracket',
      '跳转到匹配括号',
      _nav,
      aliases: <String>['Go to Bracket', 'Jump to Bracket', 'Matching Bracket'],
    ),
    _d(
      'editor.action.fontZoomIn',
      '增大编辑器字体',
      _edit,
      aliases: <String>['Increase Editor Font Size', 'Font Zoom In', 'Zoom In'],
    ),
    _d(
      'editor.action.fontZoomOut',
      '减小编辑器字体',
      _edit,
      aliases: <String>[
        'Decrease Editor Font Size',
        'Font Zoom Out',
        'Zoom Out',
      ],
    ),
    _d(
      'editor.action.fontZoomReset',
      '重置编辑器字体',
      _edit,
      aliases: <String>[
        'Reset Editor Font Size',
        'Font Zoom Reset',
        'Zoom Reset',
      ],
    ),
    _d(
      'editor.action.selectToBracket',
      '选择到括号',
      _selection,
      aliases: <String>[
        'Select to Bracket',
        'Select Inside Bracket',
        'Select Bracket',
      ],
    ),
    _d(
      'editor.action.removeBrackets',
      '移除括号',
      _edit,
      when: '!editorReadonly',
      aliases: <String>['Remove Brackets', 'Delete Brackets'],
    ),
    _d(
      'editor.action.wordHighlight.next',
      '跳到下一个符号高亮',
      _nav,
      when: 'hasWordHighlights',
      aliases: <String>[
        'Go to Next Symbol Highlight',
        'Word Highlight Next',
        'Next Occurrence',
      ],
    ),
    _d(
      'editor.action.wordHighlight.prev',
      '跳到上一个符号高亮',
      _nav,
      when: 'hasWordHighlights',
      aliases: <String>[
        'Go to Previous Symbol Highlight',
        'Word Highlight Previous',
        'Previous Occurrence',
      ],
    ),
    _d(
      'editor.action.wordHighlight.trigger',
      '触发符号高亮',
      _nav,
      aliases: <String>['Trigger Symbol Highlight', 'Word Highlight Trigger'],
    ),
    // `contrib/gotoError/browser/gotoError.ts`:
    //   * editor.action.marker.next/prev — single-file navigation,
    //     Alt+F8 / Shift+Alt+F8;
    //   * editor.action.marker.nextInFiles/prevInFiles — multi-file
    //     navigation, F8 / Shift+F8;
    //   * closeMarkersNavigation — Escape/Shift+Escape while the marker
    //     navigation widget is visible (`markersNavigationVisible`).
    // Upstream's action labels are "Go to Next/Previous Problem (Error,
    // Warning, Info)" and "Go to Next/Previous Problem in Files (Error,
    // Warning, Info)"; none of them carries a writable precondition.
    _d(
      'editor.action.marker.next',
      '转到下一个问题',
      _nav,
      aliases: <String>[
        'Go to Next Problem (Error, Warning, Info)',
        'Go to Next Problem',
        'Next Problem',
        'Next Marker',
        '下一个问题',
      ],
    ),
    _d(
      'editor.action.marker.prev',
      '转到上一个问题',
      _nav,
      aliases: <String>[
        'Go to Previous Problem (Error, Warning, Info)',
        'Go to Previous Problem',
        'Previous Problem',
        'Previous Marker',
        '上一个问题',
      ],
    ),
    _d(
      'editor.action.marker.nextInFiles',
      '转到文件中的下一个问题',
      _nav,
      aliases: <String>[
        'Go to Next Problem in Files (Error, Warning, Info)',
        'Go to Next Problem in Files',
        'Next Problem in Files',
        '下一个问题（文件）',
      ],
    ),
    _d(
      'editor.action.marker.prevInFiles',
      '转到文件中的上一个问题',
      _nav,
      aliases: <String>[
        'Go to Previous Problem in Files (Error, Warning, Info)',
        'Go to Previous Problem in Files',
        'Previous Problem in Files',
        '上一个问题（文件）',
      ],
    ),
    _d(
      'closeMarkersNavigation',
      '关闭问题导航',
      _nav,
      when: 'markersNavigationVisible',
      aliases: <String>[
        'Close Markers Navigation',
        'Close Problems Navigation',
        '关闭问题导航浮层',
      ],
    ),
    // `contrib/linkedEditing/browser/linkedEditing.ts`:
    //   * editor.action.linkedEditing — label "Start Linked Editing",
    //     precondition `writable && hasRenameProvider`; the context key is
    //     `EditorContextKeys.hasRenameProvider` (`editorHasRenameProvider`).
    //   * cancelLinkedEditingInput — only while `LinkedEditingInputVisible`;
    //     no writable precondition upstream.
    _d(
      'editor.action.linkedEditing',
      '开始链接编辑',
      _edit,
      when: '$_writable && editorHasRenameProvider',
      aliases: <String>[
        'Start Linked Editing',
        'Linked Editing',
        'Linked Editing Range',
        '链接编辑',
        '同步编辑',
      ],
    ),
    _d(
      'cancelLinkedEditingInput',
      '取消链接编辑',
      _edit,
      when: 'LinkedEditingInputVisible',
      aliases: <String>[
        'Cancel Linked Editing',
        'Cancel Linked Editing Input',
        '取消链接编辑',
      ],
    ),

    // --- Selection -------------------------------------------------------
    _d(
      'expandLineSelection',
      '扩展行选区',
      _selection,
      aliases: <String>['Expand Line Selection', 'Select Line'],
    ),
    _d(
      'editor.action.selectAll',
      '全选',
      _selection,
      aliases: <String>['Select All'],
    ),
    _d(
      'cancelSelection',
      '取消选区',
      _selection,
      aliases: <String>['Cancel Selection', 'Collapse Selection'],
    ),
    // `contrib/anchorSelect`: all four commands carry no writable
    // precondition upstream; the anchor commands are gated on the
    // `selectionAnchorSet` context key.
    _d(
      'editor.action.setSelectionAnchor',
      '设置选择锚点',
      _selection,
      aliases: <String>['Set Selection Anchor', 'Selection Anchor'],
    ),
    _d(
      'editor.action.goToSelectionAnchor',
      '跳转到选择锚点',
      _nav,
      when: 'selectionAnchorSet',
      aliases: <String>['Go to Selection Anchor', 'Jump to Selection Anchor'],
    ),
    _d(
      'editor.action.selectFromAnchorToCursor',
      '从锚点选择到光标',
      _selection,
      when: 'selectionAnchorSet',
      aliases: <String>[
        'Select from Anchor to Cursor',
        'Select Anchor to Cursor',
      ],
    ),
    _d(
      'editor.action.cancelSelectionAnchor',
      '取消选择锚点',
      _selection,
      when: 'selectionAnchorSet',
      aliases: <String>['Cancel Selection Anchor', 'Clear Selection Anchor'],
    ),
    _d(
      'editor.action.addSelectionToNextFindMatch',
      '添加到下一个匹配项',
      _selection,
      aliases: <String>['Add Selection to Next Find Match', 'Next Occurrence'],
    ),
    _d(
      'editor.action.addSelectionToPreviousFindMatch',
      '添加到上一个匹配项',
      _selection,
      aliases: <String>[
        'Add Selection to Previous Find Match',
        'Previous Occurrence',
      ],
    ),
    _d(
      'editor.action.selectHighlights',
      '选中所有匹配项',
      _selection,
      aliases: <String>['Select All Occurrences', 'Select Highlights'],
    ),
    _d(
      'editor.action.moveSelectionToNextFindMatch',
      '将最后一个选择移到下一个匹配项',
      _selection,
      aliases: <String>['Move Last Selection to Next Find Match'],
    ),
    _d(
      'editor.action.moveSelectionToPreviousFindMatch',
      '将最后一个选择移到上一个匹配项',
      _selection,
      aliases: <String>['Move Last Selection to Previous Find Match'],
    ),
    _d(
      'editor.action.smartSelect.expand',
      '扩展智能选区',
      _selection,
      aliases: <String>['Expand Selection', 'Smart Select Expand'],
    ),
    // 1:1: `smartSelect.ts:176` `registerCommandAlias('editor.action.smartSelect.grow',
    // 'editor.action.smartSelect.expand')`: the renamed command id stays an
    // alias of `expand` (same handler, same precondition, no own keybinding /
    // palette row).
    _d(
      'editor.action.smartSelect.grow',
      '扩展智能选区',
      _selection,
      aliases: <String>['Expand Selection', 'Smart Select Expand'],
      when: null,
      showInQuickAccess: false,
    ),
    _d(
      'editor.action.smartSelect.shrink',
      '缩小智能选区',
      _selection,
      aliases: <String>['Shrink Selection', 'Smart Select Shrink'],
    ),
    _d(
      MonacoSmartSelectCommands.executeSelectionRangeProvider,
      '执行选区范围提供程序',
      _selection,
      aliases: <String>['Execute Selection Range Provider'],
      // `smartSelect.ts` internal `CommandsRegistry` command: it needs the
      // positions to query, so a palette row cannot run it; upstream registers
      // no menu item for it either.
      showInQuickAccess: false,
    ),
    _d(
      MonacoStructuralDiffCommands.executeStructuralDiffProvider,
      '执行结构化差异提供程序',
      _diff,
      aliases: <String>['Execute Structural Diff Provider'],
      // `structuralDiff.contribution.ts:17-40` internal `CommandsRegistry`
      // command behind `vscode.executeStructuralDiffProvider`
      // (`extHostApiCommands.ts:387`): a palette row cannot supply the
      // original/modified URIs, and upstream registers no menu item or
      // keybinding for it either.
      showInQuickAccess: false,
    ),

    // --- Multi-cursor ----------------------------------------------------
    _d(
      'removeSecondaryCursors',
      '移除次级光标',
      _multiCursor,
      aliases: <String>['Remove Secondary Cursors', 'Single Cursor'],
    ),
    _d(
      'editor.action.insertCursorAbove',
      '在上方添加光标',
      _multiCursor,
      when: _writable,
      aliases: <String>['Add Cursor Above', 'Insert Cursor Above'],
    ),
    _d(
      'editor.action.insertCursorBelow',
      '在下方添加光标',
      _multiCursor,
      when: _writable,
      aliases: <String>['Add Cursor Below', 'Insert Cursor Below'],
    ),
    _d(
      'editor.action.insertCursorAtEndOfEachLineSelected',
      '在所选各行末尾添加光标',
      _multiCursor,
      aliases: <String>['Add Cursors to Line Ends', 'Cursor at Line Ends'],
    ),
    _d(
      'editor.action.addCursorsToTop',
      '在每行开头添加光标（向上）',
      _multiCursor,
      aliases: <String>['Add Cursors to Top'],
    ),
    _d(
      'editor.action.addCursorsToBottom',
      '在每行开头添加光标（向下）',
      _multiCursor,
      aliases: <String>['Add Cursors to Bottom'],
    ),
    _d(
      'editor.action.changeAll',
      '更改所有匹配项',
      _multiCursor,
      when: _writable,
      aliases: <String>['Change All Occurrences', 'Change All'],
    ),
    _d(
      'editor.action.focusNextCursor',
      '聚焦下一个光标',
      _multiCursor,
      aliases: <String>['Focus Next Cursor'],
    ),
    _d(
      'editor.action.focusPreviousCursor',
      '聚焦上一个光标',
      _multiCursor,
      aliases: <String>['Focus Previous Cursor'],
    ),
    _d(
      'cursorColumnSelectUp',
      '向上扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Up'],
    ),
    _d(
      'cursorColumnSelectDown',
      '向下扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Down'],
    ),
    _d(
      'cursorColumnSelectPageUp',
      '向上翻页扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Page Up'],
    ),
    _d(
      'cursorColumnSelectPageDown',
      '向下翻页扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Page Down'],
    ),
    _d(
      'cursorColumnSelectLeft',
      '向左扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Left'],
    ),
    _d(
      'cursorColumnSelectRight',
      '向右扩展列选区',
      _multiCursor,
      when: _writable,
      aliases: <String>['Column Select Right'],
    ),
    _d(
      'cursorUndo',
      '撤销光标更改',
      _multiCursor,
      aliases: <String>['Undo Cursor Change', 'Cursor Undo'],
    ),
    _d(
      'cursorRedo',
      '重做光标更改',
      _multiCursor,
      aliases: <String>['Redo Cursor Change', 'Cursor Redo'],
    ),

    // --- History ---------------------------------------------------------
    _d('undo', '撤销', _history, when: _writable, aliases: <String>['Undo']),
    _d('redo', '重做', _history, when: _writable, aliases: <String>['Redo']),

    // --- Editing ---------------------------------------------------------
    _d(
      'editor.action.insertSnippet',
      '插入代码片段',
      _edit,
      when: _writable,
      aliases: <String>['Insert Snippet', 'Snippet'],
      // The controller handler needs a snippet string or map argument; there
      // is no snippet picker yet, so running this from a palette is a no-op.
      showInQuickAccess: false,
    ),
    // `snippetController2.ts:378-400`: `leaveSnippet` and `acceptSnippet` are
    // `EditorCommand`s (not `EditorAction`s, no `menuOpts` upstream) with
    // precondition `inSnippetMode` and no `writable` precondition. They only
    // act on the controller-owned session, so availability follows that
    // context key and both are read-only safe.
    _d(
      'leaveSnippet',
      '离开代码片段模式',
      _edit,
      when: 'inSnippetMode',
      aliases: <String>['Leave Snippet', 'Cancel Snippet Mode', '退出代码片段'],
    ),
    _d(
      'acceptSnippet',
      '接受代码片段',
      _edit,
      when: 'inSnippetMode',
      aliases: <String>['Accept Snippet', 'Finish Snippet', '完成代码片段'],
    ),
    // `snippetController2.ts:348-357`: `jumpToNextSnippetPlaceholder` is an
    // `EditorCommand` with precondition `InSnippetMode && HasNextTabstop` and
    // no `writable` precondition (its default Tab keybinding is routed
    // through the port's `tab` command instead).
    _d(
      'jumpToNextSnippetPlaceholder',
      '跳到下一个代码片段占位符',
      _edit,
      when: 'inSnippetMode && hasNextTabstop',
      aliases: <String>[
        'Jump To Next Snippet Placeholder',
        'Next Placeholder',
        '下一个占位符',
      ],
    ),
    _d(
      'deleteLeft',
      '删除左侧字符',
      _edit,
      when: _writable,
      aliases: <String>['Delete Left', 'Backspace'],
    ),
    _d(
      'deleteRight',
      '删除右侧字符',
      _edit,
      when: _writable,
      aliases: <String>['Delete Right', 'Delete'],
    ),
    _d(
      'deleteWordLeft',
      '删除左侧一个词',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Left'],
    ),
    _d(
      'deleteWordRight',
      '删除右侧一个词',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Right'],
    ),
    _d(
      'deleteWordPartLeft',
      '删除左侧一个词段',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Part Left'],
    ),
    _d(
      'deleteWordPartRight',
      '删除右侧一个词段',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Part Right'],
    ),
    _d(
      'deleteWordStartLeft',
      '删除左侧到词首',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Start Left'],
    ),
    _d(
      'deleteWordEndLeft',
      '删除左侧到词尾',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word End Left'],
    ),
    _d(
      'deleteWordStartRight',
      '删除右侧到词首',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word Start Right'],
    ),
    _d(
      'deleteWordEndRight',
      '删除右侧到词尾',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word End Right'],
    ),
    _d(
      'deleteInsideWord',
      '删除光标处的词',
      _edit,
      when: _writable,
      aliases: <String>['Delete Word', 'Delete Inside Word'],
    ),
    _d(
      'tab',
      '插入制表符',
      _edit,
      when: _writable,
      aliases: <String>['Tab', 'Indent'],
    ),
    _d(
      'editor.action.insertNewline',
      '插入换行',
      _edit,
      when: _writable,
      aliases: <String>['Insert Newline', 'Enter', 'New Line'],
    ),
    // `contrib/insertFinalNewLine`: upstream action label "Insert Final New
    // Line", writable precondition.
    _d(
      'editor.action.insertFinalNewLine',
      '在文档末尾插入换行',
      _lines,
      when: _writable,
      aliases: <String>[
        'Insert Final New Line',
        'Insert Final Newline',
        'Final New Line',
        '末尾换行',
      ],
    ),
    // `contrib/inPlaceReplace/browser/inPlaceReplace.ts`:
    //   * editor.action.inPlaceReplace.up — "Replace with Previous Value",
    //     CtrlCmd+Shift+, (editorTextFocus, writable);
    //   * editor.action.inPlaceReplace.down — "Replace with Next Value",
    //     CtrlCmd+Shift+. (editorTextFocus, writable).
    // Note the naming: `.up` moves to the *previous* value in the set and
    // `.down` to the next one; the chord follows the list direction, not the
    // action suffix.
    _d(
      'editor.action.inPlaceReplace.up',
      '替换为上一个值',
      _edit,
      when: _writable,
      aliases: <String>[
        'Replace with Previous Value',
        'In Place Replace Up',
        'InPlaceReplace Up',
        'Previous Value',
        '上一个值',
      ],
    ),
    _d(
      'editor.action.inPlaceReplace.down',
      '替换为下一个值',
      _edit,
      when: _writable,
      aliases: <String>[
        'Replace with Next Value',
        'In Place Replace Down',
        'InPlaceReplace Down',
        'Next Value',
        '下一个值',
      ],
    ),
    _d(
      'editor.action.commentLine',
      '切换行注释',
      _edit,
      when: _writable,
      aliases: <String>['Toggle Line Comment', 'Comment Line'],
    ),
    _d(
      'editor.action.addCommentLine',
      '添加行注释',
      _edit,
      when: _writable,
      aliases: <String>['Add Line Comment'],
    ),
    _d(
      'editor.action.removeCommentLine',
      '移除行注释',
      _edit,
      when: _writable,
      aliases: <String>['Remove Line Comment'],
    ),
    _d(
      'editor.action.blockComment',
      '切换块注释',
      _edit,
      when: _writable,
      aliases: <String>['Toggle Block Comment', 'Block Comment'],
    ),
    _d(
      'leaveEditorMessage',
      '关闭编辑器消息',
      _edit,
      when: 'messageVisible',
      aliases: <String>['Close Message', 'Leave Editor Message'],
    ),
    _d(
      'editor.action.duplicateSelection',
      '复制选区',
      _edit,
      when: _writable,
      aliases: <String>['Duplicate Selection', 'Duplicate'],
    ),
    _d(
      'editor.action.transpose',
      '交换光标两侧字符',
      _edit,
      when: _writable,
      aliases: <String>['Transpose'],
    ),
    _d(
      'editor.action.transposeLetters',
      '交换光标两侧字母',
      _edit,
      when: _writable,
      aliases: <String>['Transpose Letters'],
    ),
    _d(
      'editor.action.moveCarretLeftAction',
      '左移选区一个字符',
      _edit,
      when: _writable,
      aliases: <String>['Move Selection Left', 'Move Caret Left'],
    ),
    _d(
      'editor.action.moveCarretRightAction',
      '右移选区一个字符',
      _edit,
      when: _writable,
      aliases: <String>['Move Selection Right', 'Move Caret Right'],
    ),
    // Corrected-spelling aliases of the two upstream ids above.
    _d(
      'editor.action.moveCaretLeftAction',
      '左移选区一个字符',
      _edit,
      when: _writable,
      aliases: <String>['Move Selection Left', 'Move Caret Left'],
    ),
    _d(
      'editor.action.moveCaretRightAction',
      '右移选区一个字符',
      _edit,
      when: _writable,
      aliases: <String>['Move Selection Right', 'Move Caret Right'],
    ),
    _d(
      'editor.action.toggleOvertypeInsertMode',
      '切换插入/覆盖模式',
      _edit,
      aliases: <String>['Toggle Overtype/Insert Mode', 'Overtype'],
    ),
    // Host-facing commands that require arguments; keep metadata for
    // discovery but do not offer them as palette actions.
    _d(
      'editor.action.applyTextEdits',
      '应用文本编辑',
      _edit,
      when: _writable,
      aliases: <String>['Apply Text Edits'],
      showInQuickAccess: false,
    ),
    _d(
      'editor.action.dropText',
      '插入拖放文本',
      _edit,
      when: _writable,
      aliases: <String>['Drop Text', 'Insert Dropped Text'],
      showInQuickAccess: false,
    ),
    // `contrib/dropOrPasteInto/browser/copyPasteContribution.ts` /
    // `dropIntoEditorContribution.ts`: paste-as and the post-edit chooser
    // commands. `editor.changePasteType` / `editor.changeDropType` are
    // `EditorCommand`s gated on `pasteWidgetVisible` / `dropWidgetVisible`.
    _d(
      MonacoDropOrPasteCommands.pasteAs,
      '粘贴为…',
      _edit,
      when: _writable,
      aliases: <String>['Paste As…', 'Paste As...', 'Paste As'],
    ),
    _d(
      MonacoDropOrPasteCommands.pasteAsText,
      '粘贴为纯文本',
      _edit,
      when: _writable,
      aliases: <String>['Paste as Text', 'Paste As Text'],
    ),
    _d(
      MonacoDropOrPasteCommands.changePasteType,
      '更改粘贴类型',
      _edit,
      when: 'pasteWidgetVisible',
      aliases: <String>[
        'Show paste options…',
        'Show Paste Options',
        'Change Paste Type',
        'Paste Options',
      ],
    ),
    _d(
      MonacoDropOrPasteCommands.changeDropType,
      '更改拖放类型',
      _edit,
      when: 'dropWidgetVisible',
      aliases: <String>[
        'Show drop options…',
        'Show Drop Options',
        'Change Drop Type',
        'Drop Options',
      ],
    ),
    // Upstream's hide commands exist only to back the Escape keybinding; quick
    // access never lists them (an action list cannot dismiss itself).
    _d(
      MonacoDropOrPasteCommands.hidePasteWidget,
      '隐藏粘贴选项',
      _edit,
      when: 'pasteWidgetVisible',
      aliases: <String>['Hide Paste Widget'],
      showInQuickAccess: false,
    ),
    _d(
      MonacoDropOrPasteCommands.hideDropWidget,
      '隐藏拖放选项',
      _edit,
      when: 'dropWidgetVisible',
      aliases: <String>['Hide Drop Widget'],
      showInQuickAccess: false,
    ),

    // --- Line operations -------------------------------------------------
    _d(
      'editor.action.insertLineBefore',
      '在上方插入行',
      _lines,
      when: _writable,
      aliases: <String>['Insert Line Above', 'Insert Line Before'],
    ),
    _d(
      'editor.action.insertLineAfter',
      '在下方插入行',
      _lines,
      when: _writable,
      aliases: <String>['Insert Line Below', 'Insert Line After'],
    ),
    _d(
      'editor.action.indentLines',
      '增加缩进',
      _lines,
      when: _writable,
      aliases: <String>['Indent Lines'],
    ),
    _d(
      'editor.action.outdentLines',
      '减少缩进',
      _lines,
      when: _writable,
      aliases: <String>['Outdent Lines'],
    ),
    _d(
      'outdent',
      '减少缩进',
      _lines,
      when: _writable,
      aliases: <String>['Outdent'],
    ),
    _d(
      'editor.action.reindentlines',
      '重新缩进全文',
      _lines,
      when: _writable,
      aliases: <String>['Reindent Lines'],
    ),
    _d(
      'editor.action.reindentselectedlines',
      '重新缩进所选行',
      _lines,
      when: _writable,
      aliases: <String>['Reindent Selected Lines'],
    ),
    _d(
      'editor.action.indentationToSpaces',
      '缩进转换为空格',
      _lines,
      when: _writable,
      aliases: <String>['Convert Indentation to Spaces'],
    ),
    _d(
      'editor.action.indentationToTabs',
      '缩进转换为制表符',
      _lines,
      when: _writable,
      aliases: <String>['Convert Indentation to Tabs'],
    ),
    _d(
      'editor.action.detectIndentation',
      '从内容检测缩进',
      _lines,
      aliases: <String>[
        'Detect Indentation from Content',
        'Detect Indentation',
      ],
    ),
    _d(
      'editor.action.deleteLines',
      '删除行',
      _lines,
      when: _writable,
      aliases: <String>['Delete Lines'],
    ),
    _d(
      'editor.action.moveLinesUpAction',
      '上移行',
      _lines,
      when: _writable,
      aliases: <String>['Move Lines Up'],
    ),
    _d(
      'editor.action.moveLinesDownAction',
      '下移行',
      _lines,
      when: _writable,
      aliases: <String>['Move Lines Down'],
    ),
    _d(
      'editor.action.copyLinesUpAction',
      '向上复制行',
      _lines,
      when: _writable,
      aliases: <String>['Copy Lines Up'],
    ),
    _d(
      'editor.action.copyLinesDownAction',
      '向下复制行',
      _lines,
      when: _writable,
      aliases: <String>['Copy Lines Down'],
    ),
    _d(
      'editor.action.joinLines',
      '合并行',
      _lines,
      when: _writable,
      aliases: <String>['Join Lines'],
    ),
    _d(
      'editor.action.sortLinesAscending',
      '升序排序行',
      _lines,
      when: _writable,
      aliases: <String>['Sort Lines Ascending'],
    ),
    _d(
      'editor.action.sortLinesDescending',
      '降序排序行',
      _lines,
      when: _writable,
      aliases: <String>['Sort Lines Descending'],
    ),
    _d(
      'editor.action.removeDuplicateLines',
      '删除重复行',
      _lines,
      when: _writable,
      aliases: <String>['Delete Duplicate Lines', 'Remove Duplicate Lines'],
    ),
    _d(
      'editor.action.reverseLines',
      '反转行',
      _lines,
      when: _writable,
      aliases: <String>['Reverse Lines'],
    ),

    // --- Transformations -------------------------------------------------
    _d(
      'editor.action.transformToUppercase',
      '转换为大写',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Uppercase', 'Uppercase'],
    ),
    _d(
      'editor.action.transformToLowercase',
      '转换为小写',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Lowercase', 'Lowercase'],
    ),
    _d(
      'editor.action.transformToTitlecase',
      '转换为标题式大小写',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Title Case', 'Titlecase'],
    ),
    _d(
      'editor.action.transformToSnakecase',
      '转换为蛇形命名',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Snake Case', 'snake_case'],
    ),
    _d(
      'editor.action.transformToKebabcase',
      '转换为短横线命名',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Kebab Case', 'kebab-case'],
    ),
    _d(
      'editor.action.transformToCamelcase',
      '转换为驼峰命名',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Camel Case', 'camelCase'],
    ),
    _d(
      'editor.action.transformToPascalcase',
      '转换为帕斯卡命名',
      _transform,
      when: _writable,
      aliases: <String>['Transform to Pascal Case', 'PascalCase'],
    ),

    // --- Clipboard -------------------------------------------------------
    _d(
      MonacoClipboardCommands.copy,
      '复制',
      _clipboard,
      aliases: <String>['Copy', 'Clipboard Copy'],
    ),
    _d(
      MonacoClipboardCommands.cut,
      '剪切',
      _clipboard,
      when: _writable,
      aliases: <String>['Cut', 'Clipboard Cut'],
    ),
    _d(
      MonacoClipboardCommands.paste,
      '粘贴',
      _clipboard,
      when: _writable,
      aliases: <String>['Paste', 'Clipboard Paste'],
    ),
    // `contrib/clipboard/browser/clipboard.ts`:
    //   id: 'editor.action.clipboardCopyWithSyntaxHighlightingAction'
    //   label: "Copy with Syntax Highlighting"
    //   precondition: undefined, kbOpts { kbExpr: textInputFocus, primary: 0 }
    // so it stays available on read-only models and has no default keybinding.
    // The handler lives on the controller (`MonacoClipboardCommands.copyWith
    // SyntaxHighlighting`) and degrades to a plain-text copy when the hosting
    // view installed no [MonacoRichTextCopyStyle].
    _d(
      MonacoClipboardCommands.copyWithSyntaxHighlighting,
      '复制（带语法高亮）',
      _clipboard,
      aliases: <String>[
        'Copy with Syntax Highlighting',
        'Copy as HTML',
        'Syntax Highlighting Copy',
        'HTML 复制',
        '带语法高亮复制',
        '语法高亮复制',
      ],
    ),

    // --- Formatting (registered only with a formatting service) ----------
    _d(
      'editor.action.formatDocument',
      '格式化文档',
      _format,
      when: _writable,
      aliases: <String>['Format Document'],
    ),
    _d(
      'editor.action.formatSelection',
      '格式化选区',
      _format,
      when: _writable,
      aliases: <String>['Format Selection'],
    ),

    // --- Appearance / standalone theme actions ---------------------------
    // `standalone/browser/toggleHighContrast/toggleHighContrast.ts`: label
    // "Toggle High Contrast Theme", no writable precondition.
    _d(
      'editor.action.toggleHighContrast',
      '切换高对比度主题',
      _appearance,
      aliases: <String>[
        'Toggle High Contrast Theme',
        'Toggle High Contrast',
        'High Contrast',
        '高对比度',
      ],
    ),
    // `contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts`: label
    // "Toggle Tab Key Moves Focus", no precondition (so read-only editors can
    // run it), default keybinding Ctrl+M (macOS Control+Shift+M).
    _d(
      'editor.action.toggleTabFocusMode',
      '切换 Tab 键移动焦点',
      _appearance,
      aliases: <String>[
        'Toggle Tab Key Moves Focus',
        'Toggle Tab Focus Mode',
        'Tab Moves Focus',
        'Tab Focus Mode',
        'Tab Trapping',
        'Tab 焦点模式',
        'Tab 移动焦点',
      ],
    ),
    // `standalone/browser/inspectTokens/inspectTokens.ts`: label "Inspect
    // Tokens", alias "Developer: Inspect Tokens", no precondition and no
    // default keybinding upstream.
    _d(
      'editor.action.inspectTokens',
      '检查 Token',
      _developer,
      aliases: <String>[
        'Inspect Tokens',
        'Developer: Inspect Tokens',
        'Token Inspector',
        'Tokens',
        'Token 检查器',
        '检查 Token',
      ],
    ),
    // `contrib/codelens/browser/codelensController.ts`:
    //   id: 'codelens.showLensesInCurrentLine'
    //   precondition: EditorContextKeys.hasCodeLensProvider
    //   label: "Show CodeLens Commands for Current Line"
    // Handled by `SemiCodeEditor` (the picker only exists in the view).
    _d(
      MonacoQuickAccessCommands.showLensesInCurrentLine,
      '显示当前行的 CodeLens 命令',
      _nav,
      when: 'editorHasCodeLensProvider',
      aliases: <String>[
        'Show CodeLens Commands for Current Line',
        'Show CodeLens Commands',
        'CodeLens',
        '显示 CodeLens 命令',
        '显示当前行的 CodeLens 命令',
      ],
    ),
    // `contrib/links/browser/links.ts`:
    //   id: 'editor.action.openLink', label "Open Link", no precondition and
    //   no default keybinding upstream. Handled by `SemiCodeEditor` because
    //   it needs the link occurrences of the view; not a controller command.
    _d(
      MonacoQuickAccessCommands.openLink,
      '打开链接',
      _nav,
      aliases: <String>['Open Link', 'Open link', 'Follow Link', '打开链接'],
    ),
    // `contrib/parameterHints/browser/parameterHints.ts`:
    //   * editor.action.triggerParameterHints — CtrlCmd+Shift+Space,
    //     precondition `editorHasSignatureHelpProvider`
    //   * closeParameterHints — Escape / Shift+Escape, `parameterHintsVisible`
    //   * showPrev/NextParameterHint — Up/Down (+ Alt), visible and multiple
    //     signatures
    // The keybinding rules live in `defaultMonacoKeybindings`; the actions
    // themselves are dispatched by `SemiCodeEditor`.
    _d(
      MonacoQuickAccessCommands.triggerParameterHints,
      '触发参数提示',
      _edit,
      when: 'editorHasSignatureHelpProvider',
      aliases: <String>[
        'Trigger Parameter Hints',
        'Parameter Hints',
        'Signature Help',
        '触发参数提示',
      ],
    ),
    _d(
      MonacoQuickAccessCommands.closeParameterHints,
      '关闭参数提示',
      _edit,
      when: 'parameterHintsVisible',
      aliases: <String>[
        'Close Parameter Hints',
        'Hide Parameter Hints',
        '关闭参数提示',
      ],
    ),
    _d(
      MonacoQuickAccessCommands.showPrevParameterHint,
      '上一个参数提示',
      _edit,
      when: 'parameterHintsVisible && parameterHintsMultipleSignatures',
      aliases: <String>[
        'Show Previous Parameter Hint',
        'Previous Signature',
        '上一个参数提示',
      ],
    ),
    _d(
      MonacoQuickAccessCommands.showNextParameterHint,
      '下一个参数提示',
      _edit,
      when: 'parameterHintsVisible && parameterHintsMultipleSignatures',
      aliases: <String>[
        'Show Next Parameter Hint',
        'Next Signature',
        '下一个参数提示',
      ],
    ),

    // `contrib/codeAction/browser/codeActionCommands.ts`:
    //   * quickFix — CtrlCmd+., writable && hasCodeActionsProvider
    //   * refactor — CtrlCmd+Shift+R, writable && hasCodeActionsProvider
    //     (upstream additionally requires a provider supporting Refactor kinds;
    //     the Dart port has no `contextKeyForSupportedActions` metadata)
    //   * sourceAction — writable && hasCodeActionsProvider
    //   * organizeImports — Shift+Alt+O; upstream requires a provider
    //     supporting `source.organizeImports`
    // The actions are dispatched by `SemiCodeEditor` (they need the picker
    // overlay and provider registry); they are not controller commands.
    _d(
      MonacoQuickAccessCommands.quickFix,
      '快速修复…',
      _edit,
      when: '$_writable && editorHasCodeActionsProvider',
      aliases: <String>['Quick Fix', 'Quick Fix...', 'Code Action', '快速修复'],
    ),
    _d(
      MonacoQuickAccessCommands.refactor,
      '重构…',
      _edit,
      when: '$_writable && editorHasCodeActionsProvider',
      aliases: <String>['Refactor', 'Refactor...', '重构'],
    ),
    _d(
      MonacoQuickAccessCommands.sourceAction,
      '源代码操作…',
      _edit,
      when: '$_writable && editorHasCodeActionsProvider',
      aliases: <String>['Source Action', 'Source Action...', '源代码操作'],
    ),
    _d(
      MonacoQuickAccessCommands.organizeImports,
      '组织导入',
      _edit,
      when: '$_writable && editorHasCodeActionsProvider',
      aliases: <String>[
        'Organize Imports',
        'Organize imports',
        'Optimize Imports',
        '组织导入',
      ],
    ),

    // --- View-level actions registered by `SemiCodeEditor` ---------------
    // Folding (`contrib/folding/browser/folding.ts`). Upstream actions carry
    // the `foldingEnabled` precondition (bound from `editor.folding`); the
    // handlers are view state only and stay available on read-only models.
    _d(
      MonacoViewCommands.fold,
      '折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold', 'Collapse', '折叠区域', '收起'],
    ),
    _d(
      MonacoViewCommands.unfold,
      '展开',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Unfold', 'Expand', '展开区域'],
    ),
    _d(
      MonacoViewCommands.toggleFold,
      '切换折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Toggle Fold', '折叠/展开'],
    ),
    _d(
      MonacoViewCommands.foldRecursively,
      '递归折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold Recursively', '递归折叠区域'],
    ),
    _d(
      MonacoViewCommands.unfoldRecursively,
      '递归展开',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Unfold Recursively', '递归展开区域'],
    ),
    _d(
      MonacoViewCommands.toggleFoldRecursively,
      '递归切换折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Toggle Fold Recursively', '递归切换折叠区域'],
    ),
    _d(
      MonacoViewCommands.foldAll,
      '折叠全部',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold All', '全部折叠'],
    ),
    _d(
      MonacoViewCommands.unfoldAll,
      '展开全部',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Unfold All', '全部展开'],
    ),
    _d(
      MonacoViewCommands.foldAllBlockComments,
      '折叠全部块注释',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold All Block Comments', '折叠注释', '折叠区块注释'],
    ),
    _d(
      MonacoViewCommands.foldAllMarkerRegions,
      '折叠全部标记区域',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold All Regions', 'Fold All Marker Regions', '折叠区域'],
    ),
    _d(
      MonacoViewCommands.unfoldAllMarkerRegions,
      '展开全部标记区域',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>[
        'Unfold All Regions',
        'Unfold All Marker Regions',
        '展开区域',
      ],
    ),
    _d(
      MonacoViewCommands.foldAllExcept,
      '折叠全部（当前选中除外）',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Fold All Except Selected', '折叠全部除选中'],
    ),
    _d(
      MonacoViewCommands.unfoldAllExcept,
      '展开全部（当前选中除外）',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Unfold All Except Selected', '展开全部除选中'],
    ),
    _d(
      MonacoViewCommands.toggleImportFold,
      '切换导入折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Toggle Import Fold', '导入折叠'],
    ),
    _d(
      MonacoViewCommands.createFoldingRangeFromSelection,
      '从选区创建折叠区域',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Create Folding Range from Selection', '创建折叠区域'],
    ),
    _d(
      MonacoViewCommands.removeManualFoldingRanges,
      '移除手动折叠区域',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Remove Manual Folding Ranges', '移除手动折叠'],
    ),
    for (
      int level = 1;
      level <= MonacoViewCommands.foldLevelIds.length;
      level++
    )
      _d(
        MonacoViewCommands.foldLevelIds[level - 1],
        '折叠层级 $level',
        _fold,
        when: 'foldingEnabled',
        aliases: <String>['Fold Level $level', '折叠第 $level 层'],
      ),
    _d(
      MonacoViewCommands.gotoParentFold,
      '转到父折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Go to Parent Fold', '父折叠'],
    ),
    _d(
      MonacoViewCommands.gotoPreviousFold,
      '转到上一个折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Go to Previous Fold', '上一个折叠'],
    ),
    _d(
      MonacoViewCommands.gotoNextFold,
      '转到下一个折叠',
      _fold,
      when: 'foldingEnabled',
      aliases: <String>['Go to Next Fold', '下一个折叠'],
    ),
    // `standalone/browser/quickAccess/standaloneGotoSymbolQuickAccess.ts`.
    _d(
      MonacoViewCommands.quickOutline,
      '转到符号…',
      _nav,
      when: 'editorHasDocumentSymbolProvider',
      aliases: <String>[
        'Go to Symbol',
        'Go to Symbol...',
        'Quick Outline',
        'Outline',
        '转到符号',
        '符号',
      ],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts`.
    _d(
      MonacoViewCommands.revealDefinition,
      '转到定义',
      _nav,
      when: 'editorHasDefinitionProvider',
      aliases: <String>[
        'Go to Definition',
        'Definition',
        'Peek Definition',
        '转到定义',
        '定义',
      ],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts` PeekDefinitionAction. The
    // Dart port uses the definition picker as its peek surface.
    _d(
      MonacoViewCommands.peekDefinition,
      '查看定义',
      _nav,
      when: 'editorHasDefinitionProvider',
      aliases: <String>['Peek Definition', 'Peek', '查看定义', '预览定义'],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts:447` PeekDeclarationAction
    // (via `DeclarationAction`, `openInPeek: true`): title "Peek Declaration",
    // precondition `hasDeclarationProvider && !inPeekEditor &&
    // !isInEmbeddedEditor`, no default keybinding.
    _d(
      MonacoViewCommands.peekDeclaration,
      '查看声明',
      _nav,
      when: 'editorHasDeclarationProvider',
      aliases: <String>[
        'Peek Declaration',
        'Peek',
        'Declaration',
        '查看声明',
        '预览声明',
      ],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts:403` `GoToDeclarationAction`
    // (via `DeclarationAction`, `openInPeek: false`): the *jump* variant of the
    // declaration navigation. `_onResult` opens the peek only when
    // `editor.gotoLocation.multipleDeclarations` is `peek` and there is more
    // than one result; otherwise it jumps to the first location (and, for
    // `gotoAndPeek`, also opens the peek). No default keybinding.
    _d(
      MonacoViewCommands.revealDeclaration,
      '转到声明',
      _nav,
      when: 'editorHasDeclarationProvider',
      aliases: <String>['Go to Declaration', 'Declaration', '转到声明', '跳转声明'],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts:743`
    // `GenericGoToLocationAction` (id `editor.action.goToLocation`, title
    // "Go to Any Symbol", precondition `!inPeekEditor &&
    // !isInEmbeddedEditor`). Upstream builds the action with the reference
    // list it must navigate to, so the port's handler takes that list as a
    // command argument and the palette row stays hidden.
    _d(
      MonacoViewCommands.goToLocation,
      '跳转到任意符号',
      _nav,
      aliases: <String>[
        'Go to Any Symbol',
        'Go to Location',
        '跳转到任意符号',
        '跳转位置',
      ],
      showInQuickAccess: false,
    ),
    _d(
      MonacoViewCommands.goToReferences,
      '转到引用',
      _nav,
      when: 'editorHasReferenceProvider',
      aliases: <String>[
        'Go to References',
        'Find References',
        'References',
        '转到引用',
        '引用',
      ],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts` PeekReferencesAction
    // (`editor.action.referenceSearch.trigger`).
    _d(
      MonacoViewCommands.peekReferences,
      '查看引用',
      _nav,
      when: 'editorHasReferenceProvider',
      aliases: <String>['Peek References', 'Peek', '查看引用', '预览引用'],
    ),
    // `contrib/gotoSymbol/browser/goToCommands.ts` generic location commands.
    // `editor.action.goToLocations` and `editor.action.peekLocations` are
    // `CommandsRegistry` commands (not editor actions), so they have no title,
    // no precondition and no keybinding upstream; the palette still lists them
    // but they need a (uri, position, locations, multiple) argument, so they
    // stay hidden from quick access like the other argument-only commands.
    _d(
      MonacoViewCommands.goToLocations,
      '跳转到位置',
      _nav,
      aliases: <String>['Go to Locations', 'Go to Location', '跳转位置'],
      showInQuickAccess: false,
    ),
    _d(
      MonacoViewCommands.peekLocations,
      '查看位置',
      _nav,
      aliases: <String>['Peek Locations', 'Peek Location', '查看位置'],
      showInQuickAccess: false,
    ),
    // `editor.action.findReferences` — the `CommandsRegistry` variant of the
    // references search that takes an explicit (uri, position) argument.
    _d(
      MonacoViewCommands.findReferences,
      '查找引用',
      _nav,
      aliases: <String>[
        'Find References',
        'Find All References',
        '查找引用',
        '查找所有引用',
      ],
      showInQuickAccess: false,
    ),
    // `contrib/gotoSymbol/browser/peek/referencesController.ts`:
    //   * closeReferenceSearch — Escape / Shift+Escape while the references
    //     peek is visible (precondition `referenceSearchVisible`, see
    //     `language/navigation.dart`'s
    //     `referenceSearchVisibleContextKey`);
    //   * goToNextReference / goToPreviousReference — F4 / Shift+F4 while the
    //     peek is visible (upstream `referenceSearchVisible || inPeekEditor`;
    //     the port has no embedded peek editor, so the visible key is enough).
    _d(
      MonacoViewCommands.closeReferenceSearch,
      '关闭引用搜索',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>[
        'Close Reference Search',
        'Close Peek References',
        '关闭引用搜索',
      ],
    ),
    _d(
      MonacoViewCommands.goToNextReference,
      '转到下一个引用',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>['Go to Next Reference', 'Next Reference', '下一个引用'],
    ),
    _d(
      MonacoViewCommands.goToPreviousReference,
      '转到上一个引用',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>[
        'Go to Previous Reference',
        'Previous Reference',
        '上一个引用',
      ],
    ),
    // `referencesController.ts:389-430`: `revealReference` (Enter; mac
    // secondary Cmd+DownArrow, weight `WorkbenchContrib`) and
    // `openReferenceToSide` (Ctrl+Enter, weight `EditorContrib`) are
    // `KeybindingsRegistry.registerCommandAndKeybindingRule` commands;
    // `openReference` is a plain `CommandsRegistry.registerCommand` with no
    // default keybinding. All three read the focused list element
    // (`WorkbenchListFocusContextKey && !canCollapse && !canExpand`); the
    // mounted `SemiCodeEditor` publishes those tree context keys and its
    // `revealReference` / `openReferenceToSide` keybindings carry the full
    // `when` clause (`default_keybindings.dart`). The command descriptors keep
    // the view-owned `referenceSearchVisible` gate: the peek's tree element and
    // the focused-row state are the only thing that varies, and `openReference`
    // itself has no precondition upstream.
    _d(
      MonacoViewCommands.revealReference,
      '转到当前引用',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>[
        'Reveal Reference',
        'Reveal Current Reference',
        'Go to Current Reference',
        '转到当前引用',
      ],
    ),
    _d(
      MonacoViewCommands.openReferenceToSide,
      '在侧边打开引用',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>[
        'Open Reference to Side',
        'Open Reference to the Side',
        '在侧边打开引用',
      ],
    ),
    _d(
      MonacoViewCommands.openReference,
      '打开引用',
      _nav,
      when: 'referenceSearchVisible',
      aliases: <String>['Open Reference', '打开引用'],
    ),
    // `contrib/gotoSymbol/browser/symbolNavigation.ts`:
    //   * editor.gotoNextSymbolFromResult — F12 while `hasSymbols`
    //     (`SymbolNavigationAction` "goto" results awaiting keyboard
    //     confirmation);
    //   * editor.gotoNextSymbolFromResult.cancel — Escape while `hasSymbols`.
    _d(
      MonacoViewCommands.gotoNextSymbolFromResult,
      '跳转到下一个符号结果',
      _nav,
      when: 'hasSymbols',
      aliases: <String>[
        'Go to Next Symbol From Result',
        'Next Symbol From Result',
        '下一个符号结果',
      ],
    ),
    _d(
      MonacoViewCommands.gotoNextSymbolFromResultCancel,
      '取消符号结果导航',
      _nav,
      when: 'hasSymbols',
      aliases: <String>[
        'Cancel Go to Next Symbol From Result',
        'Cancel Symbol Navigation',
        '取消符号结果导航',
      ],
    ),
    // `contrib/contextmenu/browser/contextmenu.ts` — no precondition upstream.
    _d(
      MonacoViewCommands.showContextMenu,
      '显示编辑器上下文菜单',
      _appearance,
      aliases: <String>[
        'Show Editor Context Menu',
        'Context Menu',
        '上下文菜单',
        '右键菜单',
      ],
    ),
    // `contrib/rename/browser/rename.ts`.
    _d(
      MonacoViewCommands.rename,
      '重命名符号',
      _edit,
      when: '$_writable && editorHasRenameProvider',
      aliases: <String>['Rename Symbol', 'Rename', '重命名', 'Rename Symbol'],
    ),
    // `standalone/browser/quickAccess/standaloneGotoLineQuickAccess.ts`.
    _d(
      MonacoViewCommands.gotoLine,
      '转到行…',
      _nav,
      aliases: <String>[
        'Go to Line/Column...',
        'Go to Line',
        'Goto Line',
        '转到行',
        '跳转到行',
      ],
    ),
    // `GotoOffsetAction` in the same file: same provider, `::` prefix,
    // label "Go to Offset..." and no default keybinding.
    _d(
      MonacoViewCommands.gotoOffset,
      '转到偏移…',
      _nav,
      aliases: <String>[
        'Go to Offset...',
        'Go to Offset',
        'Goto Offset',
        '转到偏移',
        '跳转到偏移',
      ],
    ),
    // `contrib/hover/browser/hoverActions.ts`.
    _d(
      MonacoViewCommands.showHover,
      '显示悬停提示',
      _nav,
      when: 'editorHasHoverProvider',
      aliases: <String>[
        'Show or Focus Hover',
        'Show Hover',
        'Hover',
        '悬停提示',
        '显示悬停',
      ],
    ),
    // `hoverActions.ts` `IncreaseHoverVerbosityLevel` /
    // `DecreaseHoverVerbosityLevel`: precondition `EditorContextKeys.hoverVisible`
    // and no default keybinding (they are driven by the hover's own
    // `.verbosity-actions` buttons).
    _d(
      MonacoViewCommands.increaseHoverVerbosity,
      '增加悬停信息详细度',
      _nav,
      when: 'hoverVisible',
      aliases: <String>[
        'Increase Hover Verbosity Level',
        'Increase Hover Verbosity',
        '增加悬停详细度',
      ],
    ),
    _d(
      MonacoViewCommands.decreaseHoverVerbosity,
      '减少悬停信息详细度',
      _nav,
      when: 'hoverVisible',
      aliases: <String>[
        'Decrease Hover Verbosity Level',
        'Decrease Hover Verbosity',
        '减少悬停详细度',
      ],
    ),
    // `hoverActions.ts` `ShowDefinitionPreviewHoverAction`: precondition
    // `undefined`, no `kbOpts`.
    _d(
      MonacoViewCommands.showDefinitionPreviewHover,
      '显示定义预览悬停',
      _nav,
      aliases: <String>[
        'Show Definition Preview Hover',
        'Definition Preview Hover',
        '定义预览悬停',
      ],
    ),
    // `hoverAccessibleViews.ts` `HoverAccessibleViewProvider`: the accessible
    // view's own increase/decrease actions. They are `Action`s inside the
    // accessible view (id + `labelForHoverVerbosityAction` label), not
    // `registerAction2` editor actions: no precondition and no `kbOpts`, and
    // the accessible view itself is entered with
    // `editor.action.accessibleView` ("Open Accessible View", Alt+F2), which
    // the port does not have. Labels are the same
    // `Increase/Decrease Hover Verbosity Level` strings
    // (`labelForHoverVerbosityAction`).
    _d(
      MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
      '增加悬停信息详细度（可访问视图）',
      _nav,
      aliases: <String>['Increase Hover Verbosity Level', '增加悬停详细度'],
    ),
    _d(
      MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView,
      '减少悬停信息详细度（可访问视图）',
      _nav,
      aliases: <String>['Decrease Hover Verbosity Level', '减少悬停详细度'],
    ),
    // `contrib/suggest/browser/suggestController.ts`.
    _d(
      MonacoViewCommands.triggerSuggest,
      '触发建议',
      _edit,
      when: '$_writable && editorHasCompletionItemProvider',
      aliases: <String>[
        'Trigger Suggest',
        'Suggest',
        'Completion',
        '触发建议',
        '代码补全',
      ],
    ),
    // `toggleSuggestionDetails` (`suggestController.ts`): precondition
    // `SuggestContext.Visible && SuggestContext.HasFocusedSuggestion`, and the
    // "Show More"/"Show Less" entries of the status bar menu (group `right`,
    // order 1, gated by `DetailsVisible` + `CanResolve`). Upstream declares
    // CtrlCmd+Space / CtrlCmd+I `kbOpts`, which collide with
    // `editor.action.triggerSuggest` at the same weight; the port registers no
    // default chord (a status-bar-only action, like the hover verbosity
    // actions) so the label is empty unless a host rule binds it.
    _d(
      MonacoViewCommands.toggleSuggestionDetails,
      '切换建议详情',
      _edit,
      when: 'suggestWidgetVisible && suggestWidgetHasFocusedSuggestion',
      aliases: <String>[
        'Toggle Suggestion Details',
        'Show More',
        'Show Less',
        '切换建议详情',
        '显示更多',
      ],
    ),
    // `toggleSuggestionFocus` (`suggestController.ts:1050-1062`): precondition
    // `SuggestContext.Visible` (`suggestWidgetVisible`), handler
    // `widget.toggleDetailsFocus()`. Upstream builds the label as an
    // `EditorCommand` (no title); the port titles it for quick command.
    _d(
      MonacoViewCommands.toggleSuggestionFocus,
      '切换建议焦点',
      _edit,
      when: 'suggestWidgetVisible',
      aliases: <String>[
        'Toggle Suggestion Focus',
        'Toggle Suggestion Details Focus',
        'Focus Suggestion Details',
        '切换建议焦点',
        '切换建议详情焦点',
      ],
    ),
    // `suggestWidgetCopy` (`suggestController.ts:1119-1135`): precondition
    // `SuggestContext.DetailsFocused` (`suggestWidgetDetailsFocused`), handler
    // `document.execCommand('copy')` on the details text selection. No title
    // upstream; the port gives it a quick-command title.
    _d(
      MonacoViewCommands.suggestWidgetCopy,
      '复制建议详情',
      _clipboard,
      when: 'suggestWidgetDetailsFocused',
      aliases: <String>[
        'Copy Suggestion Details',
        'Copy Suggest Details',
        'Copy Suggest Widget',
        '复制建议详情',
      ],
    ),
    // `contrib/inlineCompletions/browser/controller/commands.ts` +
    // `commandIds.ts`. Upstream labels: "Trigger Inline Suggestion",
    // "Accept Inline Suggestion", "Accept Next Word Of Inline Suggestion"
    // (toolbar "Accept Word"), "Accept Next Line Of Inline Suggestion"
    // (toolbar "Accept Line"), "Hide Inline Suggestion" (toolbar "Reject").
    // Preconditions: `writable && inlineSuggestionVisible` for the partial
    // accept actions and `writable` for the trigger action; `accept` and
    // `hide` are `ContextKeyExpr.or(inlineSuggestionVisible,
    // inlineEditVisible)` — the port has no inline edits, so a visible
    // suggestion alone. `AcceptInlineCompletion` is registered under
    // `inlineSuggestCommitId` = `editor.action.inlineSuggest.commit`.
    _d(
      MonacoViewCommands.inlineSuggestTrigger,
      '触发内联建议',
      _edit,
      when: _writable,
      aliases: <String>['Trigger Inline Suggestion', '触发内联建议', '内联补全'],
    ),
    _d(
      MonacoViewCommands.inlineSuggestAccept,
      '接受内联建议',
      _edit,
      when: 'inlineSuggestionVisible',
      aliases: <String>['Accept Inline Suggestion', 'Accept', '接受内联建议'],
    ),
    _d(
      MonacoViewCommands.inlineSuggestAcceptNextWord,
      '接受内联建议的下一个词',
      _edit,
      when: '$_writable && inlineSuggestionVisible',
      aliases: <String>[
        'Accept Next Word Of Inline Suggestion',
        'Accept Word',
        '接受内联建议的下一个词',
      ],
    ),
    _d(
      MonacoViewCommands.inlineSuggestAcceptNextLine,
      '接受内联建议的下一行',
      _edit,
      when: '$_writable && inlineSuggestionVisible',
      aliases: <String>[
        'Accept Next Line Of Inline Suggestion',
        'Accept Line',
        '接受内联建议的下一行',
      ],
    ),
    _d(
      MonacoViewCommands.inlineSuggestHide,
      '隐藏内联建议',
      _edit,
      when: 'inlineSuggestionVisible',
      aliases: <String>['Hide Inline Suggestion', 'Reject', '隐藏内联建议'],
    ),
    // `ShowNextInlineSuggestionAction` / `ShowPreviousInlineSuggestionAction`
    // (same file): both have the `writable && inlineSuggestionVisible`
    // precondition, which VS Code folds into the `when` clause of their
    // default Alt+] / Alt+[ bindings.
    _d(
      MonacoViewCommands.inlineSuggestShowNext,
      '显示下一个内联建议',
      _edit,
      when: '$_writable && inlineSuggestionVisible',
      aliases: <String>[
        'Show Next Inline Suggestion',
        '显示下一个内联建议',
        '下一个内联建议',
      ],
    ),
    _d(
      MonacoViewCommands.inlineSuggestShowPrevious,
      '显示上一个内联建议',
      _edit,
      when: '$_writable && inlineSuggestionVisible',
      aliases: <String>[
        'Show Previous Inline Suggestion',
        '显示上一个内联建议',
        '上一个内联建议',
      ],
    ),
    // `AcceptInlineCompletionAlternativeAction`
    // (`inlineSuggestCommitAlternativeActionId` = `.commitAlternativeAction`):
    // label "Accept Inline Suggestion Alternative Action", precondition
    // `inlineSuggestionAlternativeActionVisible && inlineEditVisible`,
    // Shift+Tab weight 203. `accept(editor, true)` runs the inline edit's
    // `alternativeAction.command` (e.g. the rename-symbol command) instead of
    // the primary edit. The port has no inline edits and no alternative
    // actions, so neither precondition key is ever true; the handler is an
    // explicit no-op that never accepts or cycles the ghost text.
    _d(
      MonacoViewCommands.inlineSuggestCommitAlternativeAction,
      '接受内联建议的替代操作',
      _edit,
      when: 'inlineSuggestionAlternativeActionVisible && inlineEditVisible',
      aliases: <String>[
        'Accept Inline Suggestion Alternative Action',
        'Accept Inline Suggestion Alternative',
        '接受内联建议的替代操作',
      ],
    ),
    // `JumpToNextInlineEdit` (`jumpToNextInlineEditId` = `.jump`):
    // label "Jump to next inline edit", precondition `inlineEditVisible`,
    // Tab weight 201, `kbExpr` `inlineEditVisible && !tabMovesFocus &&
    // !suggestWidgetVisible && !hoverFocused && tabShouldJumpToInlineEdit`;
    // `InlineCompletionsModel.jump()` moves the cursor to the inline edit's
    // `targetRange`. The port has no inline-edit (NES) state, so
    // `inlineEditVisible` is always false and the handler is an explicit
    // no-op: it never cycles the ghost candidates or moves the cursor.
    _d(
      MonacoViewCommands.inlineSuggestJump,
      '跳转到下一个内联编辑',
      _edit,
      when: 'inlineEditVisible',
      aliases: <String>[
        'Jump to next inline edit',
        'Jump to Next Inline Edit',
        'Jump',
        '跳转到下一个内联编辑',
      ],
    ),
    // `ToggleInlineCompletionShowCollapsed` (`toggleShowCollapsedId`):
    // label "Toggle Inline Suggestions Show Collapsed", precondition
    // `ContextKeyExpr.true()`, no keybinding. It toggles the
    // `editor.inlineSuggest.edits.showCollapsed` configuration value. The port
    // stores that runtime value through `extraOptions` (the typed `edits`
    // sub-options are not modeled) and publishes
    // `config.editor.inlineSuggest.edits.showCollapsed`; it has no inline-edit
    // view to collapse.
    _d(
      MonacoViewCommands.inlineSuggestToggleShowCollapsed,
      '切换内联建议折叠显示',
      _appearance,
      aliases: <String>[
        'Toggle Inline Suggestions Show Collapsed',
        'Show Collapsed',
        '切换内联建议折叠显示',
      ],
    ),
    // `renameSymbolCommandId` (`RenameSymbolProcessor` constructor,
    // `CommandsRegistry.registerCommand`): internal command taking
    // `(source: TextModelEditSource, renameRunnable: RenameSymbolRunnable)`;
    // it applies `renameRunnable.getWorkspaceEdit()` with
    // `IBulkEditService`. No title, keybinding or palette entry upstream; the
    // title here is the alternative action's "Rename". The port has no
    // inline-edit rename processor/workspace-edit service, so the metadata is
    // hidden from quick access and the handler is an explicit no-op.
    _d(
      MonacoViewCommands.inlineSuggestRenameSymbol,
      '重命名符号（内联建议）',
      _edit,
      showInQuickAccess: false,
      aliases: <String>['Rename', 'Rename Symbol', '重命名符号'],
    ),
    // `ToggleAlwaysShowInlineSuggestionToolbar`
    // (`editor.action.inlineSuggest.toggleAlwaysShowToolbar`): an `Action2`
    // titled "Always Show Toolbar", `f1: false`, shown only in
    // `MenuId.InlineSuggestionToolbar` (`toggled:
    // config.editor.inlineSuggest.showToolbar == 'always'`), precondition
    // undefined, no keybinding. It toggles `editor.inlineSuggest.showToolbar`
    // between `'always'` and `'onHover'`; the port flips the typed option and
    // publishes the config key (no hints toolbar is rendered yet).
    _d(
      MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      '始终显示工具栏',
      _appearance,
      aliases: <String>[
        'Always Show Toolbar',
        'Toggle Always Show Toolbar',
        '始终显示工具栏',
      ],
    ),
    // `DevExtractReproSample` (`editor.action.inlineSuggest.dev.extractRepro`):
    // label "Developer: Extract Inline Suggest State", alias "Developer:
    // Inline Suggest Extract Repro", precondition
    // `inlineEditVisible || inlineSuggestionVisible`, no keybinding. Writes
    // the document plus an indented JSON comment block holding
    // `{ inlineCompletion: <source completion> }` to the clipboard.
    _d(
      MonacoViewCommands.inlineSuggestDevExtractRepro,
      '开发者：提取内联建议状态',
      _developer,
      when: 'inlineEditVisible || inlineSuggestionVisible',
      aliases: <String>[
        'Developer: Extract Inline Suggest State',
        'Developer: Inline Suggest Extract Repro',
        'Extract Inline Suggest State',
        '提取内联建议状态',
      ],
    ),
    // `contrib/stickyScroll/browser/stickyScrollActions.ts`.
    _d(
      MonacoViewCommands.toggleStickyScroll,
      '切换粘性滚动',
      _appearance,
      aliases: <String>[
        'Toggle Editor Sticky Scroll',
        'Toggle Sticky Scroll',
        'Sticky Scroll',
        '粘性滚动',
      ],
    ),
    // `contrib/stickyScroll/browser/stickyScrollActions.ts` focus family.
    _d(
      MonacoViewCommands.focusStickyScroll,
      '聚焦粘性滚动',
      _appearance,
      when: 'config.editor.stickyScroll.enabled && stickyScrollVisible',
      aliases: <String>[
        'Focus Editor Sticky Scroll',
        'Focus Sticky Scroll',
        '聚焦粘性滚动',
      ],
    ),
    _d(
      MonacoViewCommands.selectNextStickyScrollLine,
      '选择下一个粘性滚动行',
      _appearance,
      when: 'stickyScrollFocused',
      aliases: <String>[
        'Select the next editor sticky scroll line',
        'Next Sticky Scroll Line',
        '下一个粘性滚动行',
      ],
    ),
    _d(
      MonacoViewCommands.selectPreviousStickyScrollLine,
      '选择上一个粘性滚动行',
      _appearance,
      when: 'stickyScrollFocused',
      aliases: <String>[
        'Select the previous sticky scroll line',
        'Previous Sticky Scroll Line',
        '上一个粘性滚动行',
      ],
    ),
    _d(
      MonacoViewCommands.goToFocusedStickyScrollLine,
      '转到聚焦的粘性滚动行',
      _nav,
      when: 'stickyScrollFocused',
      aliases: <String>[
        'Go to the focused sticky scroll line',
        'Go to Sticky Scroll Line',
        '转到粘性滚动行',
      ],
    ),
    _d(
      MonacoViewCommands.selectEditor,
      '选择编辑器',
      _nav,
      when: 'stickyScrollFocused',
      aliases: <String>['Select Editor', '选择编辑器', '返回编辑器'],
    ),
    // Find/replace (`contrib/find/browser/findModel.ts` FindCommandIds).
    // The find bar and its actions live in the view; the commands are
    // registered while the editor is mounted so hosts and keybindings can
    // trigger them.
    //
    // Preconditions follow `findController.ts`:
    //   * `StartFindAction` / `StartFindReplaceAction` use
    //     `EditorContextKeys.focus || editorIsOpen`; the port is editor-local
    //     and has no `editorIsOpen` provider, so `editorFocus` is the
    //     equivalent condition;
    //   * `NextMatchFindAction`, `PreviousMatchFindAction` and the toggle
    //     commands have no precondition upstream (they start/retarget a find
    //     even while the widget is hidden), so their `when` is null;
    //   * `ReplaceOne`, `ReplaceAll`, `SelectAllMatches` and
    //     `CloseFindWidget` are gated on `findWidgetVisible`.
    _d(
      MonacoViewCommands.find,
      '查找',
      _find,
      when: 'editorFocus',
      aliases: <String>['Find', 'Find in File', '查找', '搜索'],
    ),
    _d(
      MonacoViewCommands.findWithSelection,
      '在选区中查找',
      _find,
      aliases: <String>['Find with Selection', 'Find in Selection', '选区查找'],
    ),
    _d(
      MonacoViewCommands.startFindReplace,
      '查找和替换',
      _find,
      when: 'editorFocus',
      aliases: <String>['Replace', 'Find and Replace', '替换', '查找替换'],
    ),
    _d(
      MonacoViewCommands.nextMatchFind,
      '查找下一个',
      _find,
      aliases: <String>['Find Next', 'Next Match', '下一个匹配'],
    ),
    _d(
      MonacoViewCommands.previousMatchFind,
      '查找上一个',
      _find,
      aliases: <String>['Find Previous', 'Previous Match', '上一个匹配'],
    ),
    _d(
      MonacoViewCommands.replaceOne,
      '替换当前匹配',
      _find,
      when: 'findWidgetVisible',
      aliases: <String>['Replace', 'Replace One', '替换当前'],
    ),
    _d(
      MonacoViewCommands.replaceAll,
      '全部替换',
      _find,
      when: 'findWidgetVisible',
      aliases: <String>['Replace All', '全部替换'],
    ),
    _d(
      MonacoViewCommands.selectAllMatches,
      '选择所有匹配项',
      _find,
      when: 'findWidgetVisible',
      aliases: <String>['Select All Matches', 'Select All Occurrences', '全选匹配'],
    ),
    _d(
      MonacoViewCommands.closeFindWidget,
      '关闭查找',
      _find,
      when: 'findWidgetVisible',
      aliases: <String>['Close Find Widget', '关闭查找', '关闭搜索'],
    ),
    _d(
      MonacoViewCommands.toggleFindCaseSensitive,
      '切换查找区分大小写',
      _find,
      aliases: <String>['Toggle Find Case Sensitive', '区分大小写'],
    ),
    _d(
      MonacoViewCommands.toggleFindWholeWord,
      '切换查找全词匹配',
      _find,
      aliases: <String>['Toggle Find Whole Word', '全词匹配'],
    ),
    _d(
      MonacoViewCommands.toggleFindRegex,
      '切换查找正则表达式',
      _find,
      aliases: <String>['Toggle Find Regex', 'Use Regular Expression', '正则'],
    ),
    _d(
      MonacoViewCommands.toggleFindInSelection,
      '切换在选区中查找',
      _find,
      aliases: <String>['Toggle Find in Selection', '在选区中查找'],
    ),
    _d(
      MonacoViewCommands.findWithArgs,
      '带参数查找',
      _find,
      aliases: <String>['Find with Arguments', '带参数查找'],
    ),
    _d(
      MonacoViewCommands.goToMatchFind,
      '跳转到匹配项',
      _find,
      when: 'findWidgetVisible',
      aliases: <String>['Go to Match', 'Go to Match...', '跳转到匹配项'],
    ),
    _d(
      MonacoViewCommands.nextSelectionMatchFind,
      '查找下一个选区匹配',
      _find,
      aliases: <String>['Find Next Selection', '下一个选区匹配'],
    ),
    _d(
      MonacoViewCommands.previousSelectionMatchFind,
      '查找上一个选区匹配',
      _find,
      aliases: <String>['Find Previous Selection', '上一个选区匹配'],
    ),
    _d(
      MonacoViewCommands.togglePreserveCase,
      '切换查找保留大小写',
      _find,
      aliases: <String>['Toggle Find Preserve Case', '保留大小写'],
    ),

    // --- Quick access UI actions ----------------------------------------
    _d(
      MonacoQuickAccessCommands.quickCommand,
      '显示并运行命令',
      _quickAccess,
      aliases: <String>[
        'Command Palette',
        'Show and Run Commands',
        '命令面板',
        'quickCommand',
      ],
    ),
    _d(
      MonacoQuickAccessCommands.quickHelp,
      '显示快速帮助',
      _quickAccess,
      aliases: <String>['Quick Help', 'Help', '帮助', 'quickHelp'],
      keybindingLabel: '?',
    ),
    // `workbench/contrib/search/browser/searchActionsSymbol.ts`
    // `ShowAllSymbolsAction`: title "Go to Symbol in Workspace...", `f1: true`
    // (no category), primary `CtrlCmd | KeyT`. Upstream has no precondition;
    // the port gates the row on a registered workspace symbol provider
    // (`quick_access.dart` `symbolsQuickAccessProvider`), because the `#`
    // picker it opens has nothing to query without one.
    _d(
      MonacoQuickAccessCommands.showAllSymbols,
      '转到工作区中的符号…',
      _nav,
      when: 'hasWorkspaceSymbolProvider',
      aliases: <String>[
        'Go to Symbol in Workspace',
        'Go to Symbol in Workspace...',
        'Workspace Symbols',
        '工作区符号',
        'showAllSymbols',
      ],
    ),

    // --- Standalone color picker -----------------------------------------
    // `standaloneColorPickerActions.ts`.
    _d(
      MonacoViewCommands.showOrFocusStandaloneColorPicker,
      '显示或聚焦独立取色器',
      _appearance,
      aliases: <String>[
        'Show or Focus Standalone Color Picker',
        'Show Color Picker',
        'Color Picker',
        '取色器',
        '独立取色器',
      ],
    ),
    _d(
      MonacoViewCommands.hideColorPicker,
      '隐藏取色器',
      _appearance,
      when: 'standaloneColorPickerVisible',
      aliases: <String>['Hide the Color Picker', 'Hide Color Picker', '隐藏取色器'],
    ),
    _d(
      MonacoViewCommands.insertColorWithStandaloneColorPicker,
      '插入取色器颜色',
      _appearance,
      when: 'standaloneColorPickerFocused',
      aliases: <String>[
        'Insert Color with Standalone Color Picker',
        'Insert Color',
        '插入颜色',
      ],
    ),
  ];
}
