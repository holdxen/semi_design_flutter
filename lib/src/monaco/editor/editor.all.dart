// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/editor.all.ts
// This module is a pure side-effect aggregator: importing it registers all
// contributions. In TypeScript every line below is a side-effect `import`.
// Dart has no equivalent of a bare side-effect import, so each specifier is
// preserved 1:1 as a comment. When the corresponding register.dart targets
// are ported, these become real imports. (Same convention as omitted CSS
// imports in earlier batches.)
// ---------------------------------------------------------------------------

// This file intentionally declares no API; it is a registration manifest.

// import './browser/coreCommands.js';
// import './browser/widget/codeEditor/codeEditorWidget.js';
// import './browser/widget/diff_editor/diffEditor.contribution.js';
// import './contrib/anchorSelect/browser/anchorSelect.js';
// import './contrib/bracket_matching/browser/bracketMatching.js';
// import './contrib/caretOperations/browser/caretOperations.js';
// import './contrib/caretOperations/browser/transpose.js';
// import './contrib/clipboard/browser/clipboard.js';
// import './contrib/codeAction/browser/codeActionContributions.js';
// import './contrib/codelens/browser/codelensController.js';
// import './contrib/color_picker/browser/colorPickerContribution.js';
// import './contrib/comment/browser/comment.js';
// import './contrib/contextmenu/browser/contextmenu.js';
// import './contrib/cursorUndo/browser/cursorUndo.js';
// import './contrib/dnd/browser/dnd.js';
// import './contrib/dropOrPasteInto/browser/copyPasteContribution.js';
// import './contrib/dropOrPasteInto/browser/dropIntoEditorContribution.js';
// import './contrib/find/browser/findController.js';
// import './contrib/folding/browser/folding.js';
// import './contrib/fontZoom/browser/fontZoom.js';
// import './contrib/format/browser/formatActions.js';
// import './contrib/documentSymbols/browser/documentSymbols.js';
// import './contrib/inline_completions/browser/inlineCompletions.contribution.js';
// import './contrib/inlineProgress/browser/inlineProgress.js';
// import './contrib/goto_symbol/browser/goToCommands.js';
// import './contrib/goto_symbol/browser/link/goToDefinitionAtPosition.js';
// import './contrib/gotoError/browser/gotoError.js';
// import './contrib/gotoError/browser/markerSelectionStatus.js';
// import './contrib/gpu/browser/gpuActions.js';
// import './contrib/hover/browser/hoverContribution.js';
// import './contrib/indentation/browser/indentation.js';
// import './contrib/inlay_hints/browser/inlayHintsContribution.js';
// import './contrib/in_place_replace/browser/inPlaceReplace.js';
// import './contrib/insertFinalNewLine/browser/insertFinalNewLine.js';
// import './contrib/lineSelection/browser/lineSelection.js';
// import './contrib/linesOperations/browser/linesOperations.js';
// import './contrib/linked_editing/browser/linkedEditing.js';
// import './contrib/links/browser/links.js';
// import './contrib/longLinesHelper/browser/longLinesHelper.js';
// import './contrib/middleScroll/browser/middleScroll.contribution.js';
// import './contrib/multicursor/browser/multicursor.js';
// import './contrib/parameter_hints/browser/parameterHints.js';
// import './contrib/placeholderText/browser/placeholderText.contribution.js';
// import './contrib/rename/browser/rename.js';
// import './contrib/sectionHeaders/browser/sectionHeaders.js';
// import './contrib/semanticTokens/browser/documentSemanticTokens.js';
// import './contrib/semanticTokens/browser/viewportSemanticTokens.js';
// import './contrib/smartSelect/browser/smartSelect.js';
// import './contrib/snippet/browser/snippetController2.js';
// import './contrib/sticky_scroll/browser/stickyScrollContribution.js';
// import './contrib/structural_diff/common/structuralDiff.contribution.js';
// import './contrib/suggest/browser/suggestController.js';
// import './contrib/suggest/browser/suggestInlineCompletions.js';
// import './contrib/tokenization/browser/tokenization.js';
// import './contrib/toggleTabFocusMode/browser/toggleTabFocusMode.js';
// import './contrib/unicodeHighlighter/browser/unicodeHighlighter.js';
// import './contrib/unusual_line_terminators/browser/unusualLineTerminators.js';
// import './contrib/word_highlighter/browser/wordHighlighter.js';
// import './contrib/word_operations/browser/wordOperations.js';
// import './contrib/wordPartOperations/browser/wordPartOperations.js';
// import './contrib/readOnlyMessage/browser/contribution.js';
// import './contrib/diff_editor_breadcrumbs/browser/contribution.js';
// import './contrib/floatingMenu/browser/floatingMenu.contribution.js';
// import './common/standaloneStrings.js';
// import '../base/browser/ui/codicons/codiconStyles.js';
