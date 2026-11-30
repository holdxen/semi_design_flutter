// batch817 replay: textureAtlas.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/gpu/atlas/texture_atlas.test.dart'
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

sut.TextureAtlasEnvironment makeEnv(ReplayEnv env) => sut.TextureAtlasEnvironment(
      runCall: (List<Object?> call) => env.calls.add(call),
      strictEqual: (Object? expected, Object? msg) => env.asserts
          .add(<Object?>['strictEqual', 'EXPECTED', _norm(expected), _norm(msg)]),
      throwsExpected: (Object? msg) =>
          env.asserts.add(<Object?>['throws', 'EXPECTED', true, _norm(msg)]),
      ok: () => env.asserts.add(<Object?>['ok', 'EXPECTED', true]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch817_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  for (final sut.TextureAtlasCase c in sut.textureAtlasCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureTextureAtlasEnvironment(makeEnv(env));
    sut.runTextureAtlasCase(c);
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch817: ${c.name}', () {
      expect(actual, equals(expected[c.name]));
    });
  }
}
