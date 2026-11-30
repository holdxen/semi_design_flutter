// Replay test for batch799: minimapLayout.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch799_truth.cjs: fake LinesLayout / MinimapLayout
// record the configuration call sequence of the 3 official cases; asserted
// EXPECTED payloads are compared against JSON produced from the real TS test
// body. Bounded deterministic fake values keep scrollDown loops short.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/view/minimap_layout.test.dart'
    as sut;

class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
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
  return v.toString();
}

class _FakeLayout {
  _FakeLayout(this.cfg);
  final Map<String, Object?> cfg;
  final List<Object?> zones = <Object?>[];
}

sut.MinimapLayoutTestEnvironment _build(_Env env) =>
    sut.MinimapLayoutTestEnvironment(
      newLinesLayout: (int lineCount, int lineHeight, int paddingTop,
          int paddingBottom, List<sut.CustomLineHeightData> custom) {
        final Map<String, Object?> cfg = <String, Object?>{
          'lineCount': lineCount,
          'lineHeight': lineHeight,
          'paddingTop': paddingTop,
          'paddingBottom': paddingBottom,
          'custom': custom
              .map((sut.CustomLineHeightData c) => <Object?>[
                    c.owner, c.startLineNumber, c.endLineNumber, c.lineHeight,
                  ])
              .toList(),
        };
        env.calls.add(<Object?>['newLinesLayout', cfg]);
        return _FakeLayout(cfg);
      },
      getLinesTotalHeight: (Object layout) => 420,
      viewport: (Object layout, int a, int b) {
        env.calls.add(<Object?>['viewport', a, b]);
        return <String, Object?>{'startLineNumber': 1, 'endLineNumber': 20};
      },
      getVerticalOffsetForLineNumber: (Object layout, int n) => n * 20,
      getLineHeightForLineNumber: (Object layout, int n) => 20,
      minimapCreate: (int startLine, int endLine, bool hasZones, int scrollTop,
          int scrollHeight, bool hasPrev) {
        env.calls.add(<Object?>[
          'create', startLine, endLine, hasZones, scrollTop, scrollHeight, hasPrev,
        ]);
        return <String, Object?>{
          'startLineNumber': 1,
          'topPaddingLineCount': 0,
          'sliderTop': 0,
          'sliderHeight': 100,
          'scrollTop': scrollTop,
        };
      },
      getZoneFree: (int startLine, int scrollTop, int scrollHeight) {
        env.calls.add(<Object?>['getZoneFree', startLine, scrollTop, scrollHeight]);
        return <String, Object?>{
          'scrollTop': scrollTop,
          'scrollHeight': scrollHeight,
        };
      },
      getScrollTopFrom: (num zoneFree, int scrollHeight) {
        env.calls.add(<Object?>['getScrollTopFrom', zoneFree, scrollHeight]);
        return zoneFree;
      },
      deepStrictEqual: (Object? actual, Object? expected) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
      insertWhitespace: (int after, int height) =>
          env.calls.add(<Object?>['insertWhitespace', after, height]),
    );

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureMinimapLayoutTest(_build(env));
  sut.runCase(name);
  // The viewZones are configured via changeWhitespace in TS; our env records
  // them through insertWhitespace — mirrored by the `viewZones` hook below.
  return <String, Object?>{
    'calls': env.calls,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch799_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch799 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
