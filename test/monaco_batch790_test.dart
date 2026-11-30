// Replay test for batch790: tokenizer.test.ts (test-file port).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/bracket_pair_colorizer/tokenizer.test.dart'
    as t;

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch790_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final List<Object?> cases = truthDoc['cases'] as List<Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in cases) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  Object? norm(Object? v) {
    if (v == null) return null;
    if (v is String || v is num || v is bool) return v;
    if (v is List) return v.map((Object? e) => norm(e)).toList();
    if (v is Map<String, Object?>) {
      return v.map((String k, Object? value) => MapEntry<String, Object?>(k, norm(value)));
    }
    if (v is t.TokenObj) return norm(v.toJson());
    return v.toString();
  }

  group('batch790 replay', () {
    test('Basic', () {
      // 1:1 translation of the test body's TokenInfo document construction.
      final t.TokenizedDocument doc = t.TokenizedDocument(<t.TokenInfo>[
        t.TokenInfo(' { } ', 1, t.StandardTokenType.Other, true),
        t.TokenInfo('be', 1, t.StandardTokenType.Other, true),
        t.TokenInfo('gin end', 1, t.StandardTokenType.Other, true),
        t.TokenInfo('\n', 1, t.StandardTokenType.Other, true),
        t.TokenInfo('hello', 1, t.StandardTokenType.Other, true),
        t.TokenInfo('{', 1, t.StandardTokenType.Comment, true),
        t.TokenInfo('}', 1, t.StandardTokenType.Other, true),
      ]);

      // Official EXPECTED token stream from the test body (1:1).
      final List<t.TokenObj> expected = <t.TokenObj>[
        t.TokenObj(' ', null, <String>[], 'Text'),
        t.TokenObj('{', 'testMode1:::{', <String>['testMode1:::{'], 'OpeningBracket'),
        t.TokenObj(' ', null, <String>[], 'Text'),
        t.TokenObj('}', 'testMode1:::{', <String>['testMode1:::{'], 'ClosingBracket'),
        t.TokenObj(' ', null, <String>[], 'Text'),
        t.TokenObj('begin', 'testMode1:::begin', <String>['testMode1:::begin'], 'OpeningBracket'),
        t.TokenObj(' ', null, <String>[], 'Text'),
        t.TokenObj('end', 'testMode1:::begin', <String>['testMode1:::begin'], 'ClosingBracket'),
        t.TokenObj('\nhello{', null, <String>[], 'Text'),
        t.TokenObj('}', 'testMode1:::{', <String>['testMode1:::{'], 'ClosingBracket'),
      ];

      final Map<String, Object?> truthResult = byName['Basic'] as Map<String, Object?>;
      final Map<String, Object?> payload = <String, Object?>{
        'tokenInfos': <Object?>[],
        'modelText': doc.getText(),
        'asserts': <Object?>[
          <Object?>['deepStrictEqual', 'EXPECTED', norm(expected)],
        ],
      };
      expect(norm(payload), norm(truthResult));
    });
  });
}
