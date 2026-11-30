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
    'editor/standalone/browser/iPadShowKeyboard/iPadShowKeyboard.ts',
    'editor/standalone/browser/inspectTokens/inspectTokens.ts',
    'editor/standalone/browser/quickAccess/standaloneHelpQuickAccess.ts',
    'editor/standalone/browser/quickAccess/standaloneGotoLineQuickAccess.ts',
    'editor/standalone/browser/quickAccess/standaloneGotoSymbolQuickAccess.ts',
    'editor/standalone/browser/quickAccess/standaloneCommandsQuickAccess.ts',
    'editor/standalone/browser/referenceSearch/standaloneReferenceSearch.ts',
    'editor/standalone/browser/toggleHighContrast/toggleHighContrast.ts',
    'editor/editor.api.ts',
  ]) {
    import(path);
  }
}
