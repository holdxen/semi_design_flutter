// batch841 replay: snippetSession.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/snippet/test/browser/snippet_session.test.dart'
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

sut.SnippetSessionEnv makeEnv(ReplayEnv env) => sut.SnippetSessionEnv(
      runCall: (List<Object?> call) => env.calls.add(call),
      strictEqual: (Object? expected, Object? msg) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected), _norm(msg)]),
      deepStrictEqual: (Object? expected, Object? msg) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected), _norm(msg)]),
      assertOk: (Object? expected, Object? msg) =>
          env.asserts.add(<Object?>['ok', 'EXPECTED', _norm(expected), _norm(msg)]),
      assertDoesNotThrow: (Object? expected, Object? msg) =>
          env.asserts.add(<Object?>['doesNotThrow', 'EXPECTED', _norm(expected), _norm(msg)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch841_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }
  for (final sut.SnippetSessionCase c in sut.snippetSessionCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureSnippetSessionEnv(makeEnv(env));
    sut.runSnippetSessionCase(c);
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls, 'asserts': env.asserts,
    });
    test('batch841: ${c.name}', () {
      expect(actual, equals(expected[c.name]));
    });
  }
}
