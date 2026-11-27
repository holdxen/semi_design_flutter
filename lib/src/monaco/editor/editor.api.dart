// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/editor.api.ts
// (73 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the API factories / global environment are injected so the
// setup sequence can be replayed without the full standalone editor.
// ---------------------------------------------------------------------------

/// 1:1: exported Monaco API surface.
class EditorApi {
  EditorApi({
    required this.editor,
    required this.languages,
    required this.CancellationTokenSource,
    required this.Emitter,
    required this.KeyCode,
    required this.KeyMod,
    required this.Position,
    required this.Range,
    required this.Selection,
    required this.SelectionDirection,
    required this.MarkerSeverity,
    required this.MarkerTag,
    required this.Uri,
    required this.Token,
  });

  final Object editor;
  final Object languages;
  final Object CancellationTokenSource;
  final Object Emitter;
  final Object KeyCode;
  final Object KeyMod;
  final Object Position;
  final Object Range;
  final Object Selection;
  final Object SelectionDirection;
  final Object MarkerSeverity;
  final Object MarkerTag;
  final Object Uri;
  final Object Token;
}

/// 1:1: environment for API factories and globals.
class EditorApiEnvironment {
  EditorApiEnvironment({
    required this.options,
    required this.createMonacoBaseAPI,
    required this.createMonacoEditorAPI,
    required this.createMonacoLanguagesAPI,
    required this.setFormatterSelector,
    required this.globalAPI,
    required this.requireConfig,
  });

  final Map<String, Object?> options;
  final Map<String, Object> Function() createMonacoBaseAPI;
  final Object Function() createMonacoEditorAPI;
  final Object Function() createMonacoLanguagesAPI;
  final void Function(Object? Function(List<Object> formatters, Object document, Object mode))
      setFormatterSelector;
  final bool globalAPI;
  final void Function(List<String> ignoreDuplicateModules) requireConfig;
}

/// 1:1: standalone editor API setup.
EditorApi initializeEditorApi(EditorApiEnvironment env) {
  // Set defaults for standalone editor
  env.options['wrappingIndent'] = 0; // WrappingIndent.None
  env.options['glyphMargin'] = false;
  env.options['autoIndent'] = 4; // EditorAutoIndentStrategy.Advanced
  env.options['overviewRulerLanes'] = 2;

  // Pick the first available formatter.
  env.setFormatterSelector((List<Object> formatters, Object document, Object mode) =>
      formatters.isNotEmpty ? formatters.first : null);

  final Map<String, Object> api = env.createMonacoBaseAPI();
  api['editor'] = env.createMonacoEditorAPI();
  api['languages'] = env.createMonacoLanguagesAPI();

  if (env.globalAPI) {
    // globalWithAMD.monaco = api (host applies it to globalThis)
  }

  env.requireConfig(<String>[
    'vscode-languageserver-types',
    'vscode-languageserver-types/main',
    'vscode-languageserver-textdocument',
    'vscode-languageserver-textdocument/main',
    'vscode-nls',
    'vscode-nls/vscode-nls',
    'jsonc-parser',
    'jsonc-parser/main',
    'vscode-uri',
    'vscode-uri/index',
    'vs/basic-languages/typescript/typescript',
  ]);

  return EditorApi(
    editor: api['editor']!,
    languages: api['languages']!,
    CancellationTokenSource: api['CancellationTokenSource']!,
    Emitter: api['Emitter']!,
    KeyCode: api['KeyCode']!,
    KeyMod: api['KeyMod']!,
    Position: api['Position']!,
    Range: api['Range']!,
    Selection: api['Selection']!,
    SelectionDirection: api['SelectionDirection']!,
    MarkerSeverity: api['MarkerSeverity']!,
    MarkerTag: api['MarkerTag']!,
    Uri: api['Uri']!,
    Token: api['Token']!,
  );
}
