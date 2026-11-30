// 1:1 replay of editor/browser/view/domLineBreaksComputer.ts pure helpers.
// Truth: tool/ts2dart/_batch464_truth.cjs -> batch464_truth.json.
// The source test needs real browser layout; only the DOM-independent helpers
// are replayed here (documented in the plan).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/view/dom_line_breaks_computer.dart'
    show findSpanIndex, renderLine;
import '../lib/src/monaco/editor/common/core/string_builder.dart'
    show StringBuilder;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch464_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

Map<String, Object?> _render(String text,
    {int initial = 0,
    int tabSize = 4,
    int width = 20,
    int indent = 0,
    List<Map<String, dynamic>> fixed = const <Map<String, dynamic>>[],
    num? fullwidth}) {
  final sb = StringBuilder(10000);
  final List<List<int>> r = renderLine(
      text, initial, tabSize, width, sb, indent, fixed, fullwidth);
  return <String, Object?>{
    'html': sb.build(),
    'charOffsets': r[0],
    'visibleColumns': r[1],
    'spanStartOffsets': r[2],
  };
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};

  test('renderLine / findSpanIndex match the real TS results', () {
    actual['plain'] = _render('abc def');
    actual['tabs'] = _render('a\tb');
    actual['fullwidth'] = _render('漢abc', fullwidth: 2);
    actual['escaping'] = _render('a<b>&\u0000');
    actual['indent'] = _render('abc', indent: 8, width: 12);
    actual['fixedRange'] = _render('abc',
        fixed: <Map<String, dynamic>>[
          <String, dynamic>{
            'startOffset': 1,
            'endOffset': 2,
            'widthInEm': 3,
          }
        ]);

    actual['findFirst'] = findSpanIndex(<int>[0, 5, 10], 3);
    actual['findExact'] = findSpanIndex(<int>[0, 5, 10], 5);
    actual['findLast'] = findSpanIndex(<int>[0, 5, 10], 12);
    actual['findEmpty'] = findSpanIndex(<int>[], 0);

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
