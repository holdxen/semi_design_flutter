// batch809 replay: editKind.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/test/browser/edit_kind.test.dart'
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

sut.EditKindEnvironment makeEnv(ReplayEnv env) => sut.EditKindEnvironment(
      createTextModel: (String text) =>
          env.calls.add(<Object?>['createTextModel', text]),
      runOp: (List<Object?> op) => env.calls.add(op),
      computeEditKind: (List<Object?> replacements) =>
          env.calls.add(<Object?>['computeEditKind', replacements]),
      assertOk: (bool value) =>
          env.asserts.add(<Object?>['ok', 'EXPECTED', value ? true : 'falsy']),
      strictEqual: (Object? expected) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch809_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  for (final sut.EditKindCase c in sut.editKindCases) {
    final String path = '${c.suite} / ${c.name}';
    final ReplayEnv env = ReplayEnv();
    sut.configureEditKindEnvironment(makeEnv(env));
    sut.runEditKindCase(c);
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch809: $path', () {
      expect(actual, equals(expected[path]));
    });
  }
}
