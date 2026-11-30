// 1:1 replay of computeGhostText.test.ts.
// Truth: tool/ts2dart/_batch632_truth.cjs -> batch632_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/src/monaco/editor/contrib/inline_completions/test/browser/compute_ghost_text.test.dart'
    as cgt;

void main() {
  final List<Object?> cases =
      ((jsonDecode(File('tool/ts2dart/batch632_truth.json').readAsStringSync())
              as Map<String, dynamic>)['cases'] as List)
          .cast<Object?>();

  group('computeGhostText.test.ts (1:1 translated mocha suite)', () {
    test('official cases', () => cgt.runAll());
    for (final Object? c in cases) {
      final List<Object?> item = (c as List).cast<Object?>();
      test('truth ${item[0]} ${item[1]} / ${item[2]}', () {
        final Object? actual = cgt.getOutput(item[1] as String, item[2] as String);
        Object? expected = item[3];
        if (expected is Map) {
          final Map<String, Object?> map =
              expected.cast<String, Object?>();
          expected = <String, Object?>{
            'prefix': map['prefix'],
            'subword': map['subword'],
          };
        }
        final String e = jsonEncode(expected);
        final String a = jsonEncode(actual);
        assert(a == e, 'expected $e, got $a');
      });
    }
  });
}
