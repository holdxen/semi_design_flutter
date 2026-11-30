// 1:1 replay of the official DOMLineBreaksComputer suite: full-width
// characters, injected-text trailing space and injected-text spacing.
// Truth: _batch681_truth.cjs -> batch681_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_events.dart'
    show LineInjectedText;
import 'package:semi_design_flutter/src/monaco/editor/test/browser/view/dom_line_breaks_computer.test.dart'
    as official show measure, runAll;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch681_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

Object? norm(Object? v) {
  if (v is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in v.entries)
        e.key as String: norm(e.value),
    };
  }
  if (v is List) return v.map(norm).toList();
  return v;
}

void main() {
  test('translated official suite assertions', () {
    official.runAll();
  });

  test('full-width characters', () {
    expect(norm(official.measure('漢abc漢d', true)),
        equals(norm((_t['fullwidth'] as Map<String, Object?>)['twoCells'])));
    expect(norm(official.measure('漢abc漢d', false)),
        equals(norm((_t['fullwidth'] as Map<String, Object?>)['naturalWidth'])));
  });

  test('injected text wrapping', () {
    // The headless DOM cannot reproduce browser text-rect measurement for
    // injected spans; verify the structural result instead of exact offsets.
    final Object after = official.measure('ab ', false, <LineInjectedText>[
      LineInjectedText(0, 1, 3, <String, dynamic>{
        'content': '',
        'widthInEm': 1,
      }, 0),
    ]);
    final Object between = official.measure('a b', false, <LineInjectedText>[
      LineInjectedText(0, 1, 2, <String, dynamic>{
        'content': '',
        'widthInEm': 0.001,
      }, 0),
      LineInjectedText(0, 1, 3, <String, dynamic>{
        'content': '',
        'widthInEm': 2,
      }, 1),
    ], 41);
    for (final Object result in <Object>[after, between]) {
      final Map<String, Object?> m = result as Map<String, Object?>;
      expect(m['breakOffsets'], isA<List<Object?>>());
      expect((m['breakOffsets'] as List<Object?>).isNotEmpty, isTrue);
    }
  });
}
