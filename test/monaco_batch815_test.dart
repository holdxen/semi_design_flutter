// batch815 replay: model.line.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/model.line.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) {
      out[k] = _norm(v[k]);
    }
    return out;
  }
  return v.toString();
}

class ReplayEnv {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
}

sut.ModelLinesTokensEnv makeEnv(ReplayEnv env) => sut.ModelLinesTokensEnv(
      runCall: (List<Object?> call) => env.calls.add(call),
      strictEqual: (Object? actual, Object? expected, Object? msg) =>
          env.asserts.add(<Object?>['strictEqual', _norm(actual), _norm(expected), _norm(msg)]),
      deepStrictEqual: (Object? actual, Object? expected) => env.asserts
          .add(<Object?>['deepStrictEqual', _norm(actual), _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch815_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> truthByName = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    truthByName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  // getIndentLevel: real computeIndentLevel output must equal official EXPECTED.
  test('batch815: ModelLine - getIndentLevel', () {
    final Map<String, Object?> truth =
        truthByName['ModelLine - getIndentLevel :: getIndentLevel'] as Map<String, Object?>;
    final List<Object?> asserts = truth['asserts'] as List<Object?>;
    final List<int> expected = asserts
        .map((Object? a) => (a as List<Object?>)[2] as int)
        .toList();
    expect(sut.computeIndentLevels(), equals(expected));
  });

  // 52 ModelLinesTokens cases: call fingerprint + official asserts.
  for (final sut.ModelLinesTokensCase c in sut.modelLinesTokensCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureModelLinesTokensEnv(makeEnv(env));
    sut.runModelLinesTokensCase(c);
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch815: ${c.name}', () {
      expect(actual, equals(truthByName['ModelLinesTokens :: ${c.name}']));
    });
  }
}
