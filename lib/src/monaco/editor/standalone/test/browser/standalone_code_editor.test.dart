// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/test/browser/standaloneCodeEditor.test.ts
// Truth: tool/ts2dart/_batch560_truth.cjs -> batch560_truth.json
// ---------------------------------------------------------------------------

import 'dart:convert';
import 'dart:io';

import '../../browser/standalone_code_editor.dart'
    show applyStandaloneMarkdownImagesDefault;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch560_truth.json').readAsStringSync())
        as Map<String, dynamic>);

Map<String, Object?> _options(String name) => switch (name) {
      'empty' => <String, Object?>{},
      'true' => <String, Object?>{
          'markdownImages': <String, Object?>{'allowedOrigins': true}
        },
      'list' => <String, Object?>{
          'markdownImages': <String, Object?>{
            'allowedOrigins': <Object>['https://a.example']
          }
        },
      'resetUndefined' => <String, Object?>{'markdownImages': null},
      'resetAllowedUndefined' => <String, Object?>{
          'markdownImages': <String, Object?>{'allowedOrigins': null}
        },
      _ => <String, Object?>{'fontSize': 12},
    };

/// 1:1 replay of the official `Standalone editor Markdown images` suite.
void runAll() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  for (final String name in <String>[
    'empty',
    'true',
    'list',
    'resetUndefined',
    'resetAllowedUndefined',
    'noMarkdown'
  ]) {
    final bool isUpdate = name.startsWith('reset') || name == 'noMarkdown';
    final Map<String, Object?> actual =
        applyStandaloneMarkdownImagesDefault(_options(name), isUpdate);
    if (actual.toString() != expected[name].toString()) {
      throw StateError(
          'standaloneCodeEditor $name: expected ${expected[name]}, got $actual');
    }
  }
  final Map<String, Object?> options = <String, Object?>{'fontSize': 12};
  if (!identical(
      applyStandaloneMarkdownImagesDefault(options, true), options)) {
    throw StateError('standaloneCodeEditor: update identity changed');
  }
}
