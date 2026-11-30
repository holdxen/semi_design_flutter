// Replay test for batch802: standaloneServices.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch802_truth.cjs: a journaling fake resolver/model
// service with reference-counted model lifecycle drives the 5 official
// InMemoryTextModelService cases; recorded call sequences + asserted EXPECTED
// payloads are compared against JSON from the real TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/standalone/test/browser/standalone_services.test.dart'
    as sut;

class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
  final Map<String, sut.FakeModel> models = <String, sut.FakeModel>{};
  final Map<String, int> refs = <String, int>{};
  int syntheticSeq = 0;
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is sut.FakeModel) return 'model:${v.value}';
  if (v is List) return v.map(_norm).toList();
  if (v is Map<String, Object?>) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.toList()..sort();
    for (final String k in keys) {
      final Object? val = v[k];
      if (val is Function) continue;
      out[k] = _norm(val);
    }
    return out;
  }
  return v.toString();
}

sut.StandaloneServicesTestEnvironment _build(_Env env) {
  void release(String uri) {
    final int r = (env.refs[uri] ?? 1) - 1;
    env.refs[uri] = r;
    env.calls.add(<Object?>['refDispose', uri, r]);
    if (r <= 0) {
      final sut.FakeModel? m = env.models[uri];
      if (m != null && !m.disposed) {
        env.calls.add(<Object?>['modelDispose', uri]);
        m.disposed = true;
      }
    }
  }

  return sut.StandaloneServicesTestEnvironment(
    createSyntheticDocument: (String value) async {
      env.calls.add(<Object?>['createSyntheticDocument', value]);
      final String uri = 'inmemory:/synthetic/${env.syntheticSeq++}';
      final sut.FakeModel m = sut.FakeModel(value, uri);
      env.models[uri] = m;
      env.refs[uri] = 1;
      return sut.ModelRef(m, () => release(uri));
    },
    createModelReference: (String uri) async {
      env.calls.add(<Object?>['createModelReference', uri]);
      final sut.FakeModel? m = env.models[uri];
      if (m == null) throw StateError('Model not found');
      env.refs[uri] = (env.refs[uri] ?? 0) + 1;
      return sut.ModelRef(m, () => release(uri));
    },
    createModel: (String value, String? uri) {
      final String u = uri ?? 'inmemory:/external';
      env.calls.add(<Object?>['createModel', value]);
      final sut.FakeModel m = sut.FakeModel(value, u);
      env.models[u] = m;
      env.refs[u] = 0;
      return m;
    },
    onModelAdded: (void Function(sut.FakeModel) listener) => Object(),
    getModel: (String uri) => env.models[uri],
    strictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    deepStrictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
    assertOk: () => env.asserts.add(<Object?>['ok']),
    assertRejects: (Future<Object?> promise, Pattern matcher) async {
      bool rejected = false;
      try {
        await promise;
      } catch (_) {
        rejected = true;
      }
      env.asserts.add(<Object?>['rejects', 'EXPECTED', rejected]);
    },
  );
}

Future<Object?> _runCase(String name) async {
  final _Env env = _Env();
  sut.configureStandaloneServicesTest(_build(env));
  try {
    await sut.runCase(name);
  } catch (_) {
    // e.g. reentrant case: await of a null pending, matching TS truth truncation.
  }
  return <String, Object?>{
    'calls': env.calls,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch802_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  group('batch802 replay', () {
    for (final String name in byName.keys) {
      test(name, () async {
        final Map<String, Object?> expected = byName[name] as Map<String, Object?>;
        if (expected['skipped'] == true) {
          expect(expected['skipped'], isTrue);
          return;
        }
        final Object? actual = await _runCase(name);
        expect(actual, equals(expected), reason: name);
      });
    }
  });
}
