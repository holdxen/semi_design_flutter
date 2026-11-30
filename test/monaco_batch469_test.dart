// 1:1 replay of textAreaEditContextInput.ts CompositionContext (pure part).
// Truth: tool/ts2dart/_batch469_truth.cjs -> batch469_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/controller/edit_context/text_area/text_area_edit_context_input.dart'
    show CompositionContext;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch469_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('CompositionContext.handleCompositionUpdate matches the real TS results', () {
    final CompositionContext ctx = CompositionContext();
    final Map<String, Object?> actual = <String, Object?>{};
    for (final entry in expected.entries) {
      final String? text = (entry.value as Map)['text'] as String?;
      final Object r = ctx.handleCompositionUpdate(text);
      actual[entry.key] = <String, Object?>{
        'text': (r as dynamic).text,
        'replacePrevCharCnt': (r as dynamic).replacePrevCharCnt,
        'replaceNextCharCnt': (r as dynamic).replaceNextCharCnt,
        'positionDelta': (r as dynamic).positionDelta,
      };
    }
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
