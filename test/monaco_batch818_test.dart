// batch818 replay: model.modes.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/model.modes.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) { out[k] = _norm(v[k]); }
    return out;
  }
  return v.toString();
}

class ReplayEnv {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
}

sut.ModelModesEnvironment makeEnv(ReplayEnv env) => sut.ModelModesEnvironment(
      runCall: (List<Object?> call) => env.calls.add(call),
      deepStrictEqual: (Object? expected) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
      strictEqual: (Object? expected) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch818_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }
  for (final sut.ModelModesCase c in sut.modelModesCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureModelModesEnvironment(makeEnv(env));
    sut.runModelModesCase(c);
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls, 'asserts': env.asserts,
    });
    test('batch818: ${c.name}', () {
      expect(actual, equals(expected[c.name]));
    });
  }
}
