// Replay test for batch803: markerDecorationsService.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch803_truth.cjs: journaling fakes for marker /
// decoration / model services record the API call sequences of the 8 official
// cases; asserted EXPECTED payloads are compared against JSON from the real TS
// test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/marker_decorations_service.test.dart'
    as sut;

class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
  final Map<String, int> counts = <String, int>{};
  final Map<String, bool> truncated = <String, bool>{};
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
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
  if (v is sut.UriCarrier) return v.toString();
  return v.toString();
}

Object? _limits(_Env env, String uri) {
  final int count = env.counts[uri] ?? 0;
  final bool tr = env.truncated[uri] ?? false;
  if (count > 5000) {
    return <String, Object?>{'isMarkersTruncated': 5000, 'isMarkersSourceTruncated': tr};
  }
  if (tr) return <String, Object?>{'isMarkersTruncated': null, 'isMarkersSourceTruncated': true};
  return null;
}

sut.MarkerDecorationsTestEnvironment _build(_Env env) =>
    sut.MarkerDecorationsTestEnvironment(
      createModel: (sut.UriCarrier uri) {
        env.calls.add(<Object?>['createModel', 5100, uri.toString()]);
        return sut.TestModel(uri);
      },
      disposeModel: (sut.TestModel model) => model.disposed = true,
      getAllDecorations: (sut.TestModel model) => model.decorations,
      changeMarkers: (sut.TestModel model, int count, String owner, bool tr) async {
        env.calls.add(<Object?>[
          'changeOne', owner, model.uri.toString(), count, tr,
        ]);
        env.counts[model.uri.toString()] = count;
        env.truncated[model.uri.toString()] = tr;
      },
      readMarkers: (sut.UriCarrier uri, bool ignore) {
        env.calls.add(<Object?>['read', uri.toString(), ignore]);
        return ignore ? 5100 : (env.counts[uri.toString()] ?? 0);
      },
      getLiveMarkers: (sut.UriCarrier uri) {
        env.calls.add(<Object?>['getLiveMarkers', uri.toString()]);
        final int n = env.counts[uri.toString()] ?? 0;
        return n > 5000 ? 5000 : n;
      },
      getMarkerLimits: (sut.UriCarrier uri) {
        env.calls.add(<Object?>['getMarkerLimits', uri.toString()]);
        return _limits(env, uri.toString());
      },
      onDidChangeMarker: (Object listener) => Object(),
      onDidChangeMarkerLimit: (Object listener) => Object(),
      installResourceFilter: (sut.UriCarrier uri, String owner) async {
        env.calls.add(<Object?>['installResourceFilter', uri.toString(), owner]);
        return sut.DisposableCarrier(() => env.calls.add(<Object?>['filterDispose']));
      },
      addMarkerSuppression: (sut.UriCarrier uri, int sl, int el) {
        env.calls.add(<Object?>['addMarkerSuppression', uri.toString(), sl, el]);
        return sut.DisposableCarrier(() => env.calls.add(<Object?>['suppressionDispose']));
      },
      disposeDecorationService: () =>
          env.calls.add(<Object?>['decorationServiceDispose']),
      newDecorationService: () {},
      createDisposableStore: () => Object(),
      deepStrictEqual: (Object? actual, Object? expected) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
    );

Future<Object?> _runCase(String name) async {
  final _Env env = _Env();
  sut.configureMarkerDecorationsTest(_build(env));
  await sut.runCase(name);
  return <String, Object?>{
    'calls': env.calls,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch803_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  group('batch803 replay', () {
    for (final String name in byName.keys) {
      test(name, () async {
        final Object? actual = await _runCase(name);
        expect(actual, equals(byName[name]), reason: name);
      });
    }
  });
}
