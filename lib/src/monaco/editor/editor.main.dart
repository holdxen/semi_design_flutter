// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/editor.main.ts
// (16 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

export './editor.api.dart';

/// 1:1: side-effect import seam.
typedef EditorMainImportHook = void Function(String path);

/// 1:1: side-effect imports in source order, followed by the API re-export.
void initializeEditorMain(EditorMainImportHook import) {
  for (final String path in const <String>[
    'editor/editor.all.ts',
    'editor/standalone/browser/i_pad_show_keyboard/iPadShowKeyboard.ts',
    'editor/standalone/browser/inspect_tokens/inspectTokens.ts',
    'editor/standalone/browser/quick_access/standaloneHelpQuickAccess.ts',
    'editor/standalone/browser/quick_access/standaloneGotoLineQuickAccess.ts',
    'editor/standalone/browser/quick_access/standaloneGotoSymbolQuickAccess.ts',
    'editor/standalone/browser/quick_access/standaloneCommandsQuickAccess.ts',
    'editor/standalone/browser/reference_search/standaloneReferenceSearch.ts',
    'editor/standalone/browser/toggle_high_contrast/toggleHighContrast.ts',
    'editor/editor.api.ts',
  ]) {
    import(path);
  }
}
