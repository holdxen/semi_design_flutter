// 1:1 replay of bracketPairColorizer/brackets.test.ts.
// Truth: tool/ts2dart/_batch634_truth.cjs -> batch634_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/src/monaco/editor/test/common/model/bracket_pair_colorizer/brackets.test.dart'
    as bp;

void main() {
  final List<Object?> cases =
      ((jsonDecode(File('tool/ts2dart/batch634_truth.json').readAsStringSync())
              as Map<String, dynamic>)['cases'] as List)
          .cast<Object?>();
  group('brackets.test.ts (1:1 translated mocha suite)', () {
    test('official case', () => bp.runAll());
    test('truth Basic (17 tokens)', () {
      final Map<String, Object?> result = bp.testBasic();
      final List<Object?> actual = (result['actual'] as List).cast<Object?>();
      assert(actual.length == cases.length,
          'expected ${cases.length} tokens, got ${actual.length}');
      for (int i = 0; i < cases.length; i++) {
        final List<Object?> expected = (cases[i] as List).cast<Object?>();
        final Map<String, Object?> token =
            (actual[i] as Map).cast<String, Object?>();
        final String e = jsonEncode(<Object?>[
          expected[0],
          expected[1],
          expected[2],
          expected[3],
          expected[4],
        ]);
        final String a = jsonEncode(<Object?>[
          token['text'],
          token['kind'],
          token['length'],
          token['bracketId'],
          // truth stores bracketIds as sorted plain strings
          (token['bracketIds'] as List)
              .map((Object? x) => x.toString().replaceFirst('testMode1:::', ''))
              .toList()
            ..sort(),
        ]);
        assert(a == e, 'token $i: expected $e, got $a');
      }
    });
  });
}
