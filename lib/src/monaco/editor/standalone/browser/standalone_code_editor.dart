// ---------------------------------------------------------------------------
// Port of the exported helper from
// vscode/src/vs/editor/standalone/browser/standaloneCodeEditor.ts (line 270).
// The full StandaloneCodeEditor class remains pending; this helper is ported
// 1:1 for the official standaloneCodeEditor.test.ts replay.
// ---------------------------------------------------------------------------

/// 1:1: `applyStandaloneMarkdownImagesDefault(options, isUpdate)`.
Map<String, Object?> applyStandaloneMarkdownImagesDefault(
  Map<String, Object?> options, [
  bool isUpdate = false,
]) {
  if (isUpdate && !options.containsKey('markdownImages')) {
    return options;
  }
  final Object? markdownImages = options['markdownImages'];
  final Map<String, Object?> result = markdownImages is Map
      ? Map<String, Object?>.from(markdownImages as Map)
      : <String, Object?>{};
  result['allowedOrigins'] = result['allowedOrigins'] ?? <Object>[];
  return <String, Object?>{...options, 'markdownImages': result};
}
