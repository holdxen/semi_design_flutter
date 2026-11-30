// 1:1 replay of editor/test/browser/controller/clipboardUtils.test.ts.
// Truth: tool/ts2dart/_batch465_truth.cjs -> batch465_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/controller/clipboard_utils.test.dart'
    as official;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch465_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('the official suite runs', () {
    official.runAll();
  });

  test('createClipboardPasteEvent matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'filesWithPaths': official.paste((Object file) {
        const Map<String, String> paths = <String, String>{
          'example.txt': '/home/john/Downloads/example.txt',
          'notes #1.md': '/home/john/Downloads/my folder/notes #1.md',
        };
        return paths[(file as dynamic).name as String];
      }),
      'filesWithoutPaths': official.paste((Object file) => null),
      'inMemoryFiles': official.paste(null),
    };
    for (final entry in expected.entries) {
      final Map<dynamic, dynamic> e = entry.value as Map<dynamic, dynamic>;
      final Object? result = actual[entry.key];
      expect((result as dynamic).text, e['text'], reason: '${entry.key} text');
      expect((result as dynamic).metadata, e['metadata'],
          reason: '${entry.key} metadata');
    }
    expect(actual.length, expected.length);
  });
}
