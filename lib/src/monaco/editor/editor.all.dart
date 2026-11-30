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
// import './browser/widget/code_editor/codeEditorWidget.js';
// import './browser/widget/diff_editor/diffEditor.contribution.js';
// import './contrib/anchor_select/browser/anchorSelect.js';
// import './contrib/bracket_matching/browser/bracketMatching.js';
// import './contrib/caret_operations/browser/caretOperations.js';
// import './contrib/caret_operations/browser/transpose.js';
// import './contrib/clipboard/browser/clipboard.js';
// import './contrib/code_action/browser/codeActionContributions.js';
// import './contrib/codelens/browser/codelensController.js';
// import './contrib/color_picker/browser/colorPickerContribution.js';
// import './contrib/comment/browser/comment.js';
// import './contrib/contextmenu/browser/contextmenu.js';
// import './contrib/cursor_undo/browser/cursorUndo.js';
// import './contrib/dnd/browser/dnd.js';
// import './contrib/drop_or_paste_into/browser/copyPasteContribution.js';
// import './contrib/drop_or_paste_into/browser/dropIntoEditorContribution.js';
// import './contrib/find/browser/findController.js';
// import './contrib/folding/browser/folding.js';
// import './contrib/font_zoom/browser/fontZoom.js';
// import './contrib/format/browser/formatActions.js';
// import './contrib/document_symbols/browser/documentSymbols.js';
// import './contrib/inline_completions/browser/inlineCompletions.contribution.js';
// import './contrib/inline_progress/browser/inlineProgress.js';
// import './contrib/goto_symbol/browser/goToCommands.js';
// import './contrib/goto_symbol/browser/link/goToDefinitionAtPosition.js';
// import './contrib/goto_error/browser/gotoError.js';
// import './contrib/goto_error/browser/markerSelectionStatus.js';
// import './contrib/gpu/browser/gpuActions.js';
// import './contrib/hover/browser/hoverContribution.js';
// import './contrib/indentation/browser/indentation.js';
// import './contrib/inlay_hints/browser/inlayHintsContribution.js';
// import './contrib/in_place_replace/browser/inPlaceReplace.js';
// import './contrib/insert_final_new_line/browser/insertFinalNewLine.js';
// import './contrib/line_selection/browser/lineSelection.js';
// import './contrib/lines_operations/browser/linesOperations.js';
// import './contrib/linked_editing/browser/linkedEditing.js';
// import './contrib/links/browser/links.js';
// import './contrib/long_lines_helper/browser/longLinesHelper.js';
// import './contrib/middle_scroll/browser/middleScroll.contribution.js';
// import './contrib/multicursor/browser/multicursor.js';
// import './contrib/parameter_hints/browser/parameterHints.js';
// import './contrib/placeholder_text/browser/placeholderText.contribution.js';
// import './contrib/rename/browser/rename.js';
// import './contrib/section_headers/browser/sectionHeaders.js';
// import './contrib/semantic_tokens/browser/documentSemanticTokens.js';
// import './contrib/semantic_tokens/browser/viewportSemanticTokens.js';
// import './contrib/smart_select/browser/smartSelect.js';
// import './contrib/snippet/browser/snippetController2.js';
// import './contrib/sticky_scroll/browser/stickyScrollContribution.js';
// import './contrib/structural_diff/common/structuralDiff.contribution.js';
// import './contrib/suggest/browser/suggestController.js';
// import './contrib/suggest/browser/suggestInlineCompletions.js';
// import './contrib/tokenization/browser/tokenization.js';
// import './contrib/toggle_tab_focus_mode/browser/toggleTabFocusMode.js';
// import './contrib/unicode_highlighter/browser/unicodeHighlighter.js';
// import './contrib/unusual_line_terminators/browser/unusualLineTerminators.js';
// import './contrib/word_highlighter/browser/wordHighlighter.js';
// import './contrib/word_operations/browser/wordOperations.js';
// import './contrib/word_part_operations/browser/wordPartOperations.js';
// import './contrib/read_only_message/browser/contribution.js';
// import './contrib/diff_editor_breadcrumbs/browser/contribution.js';
// import './contrib/floating_menu/browser/floatingMenu.contribution.js';
// import './common/standaloneStrings.js';
// import '../base/browser/ui/codicons/codiconStyles.js';
