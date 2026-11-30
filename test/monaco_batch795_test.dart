// Replay test for batch795: outlineModel.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch795_truth.cjs: the 3 synchronous updateMarker
// cases run against the real imported outlineModel.dart (OutlineElement /
// OutlineGroup / OutlineMarker) and their asserted marker counts are compared
// against JSON produced from the REAL TS outlineModel.ts + test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/document_symbols/browser/outline_model.dart'
    as om;
import 'package:semi_design_flutter/src/monaco/editor/contrib/document_symbols/test/browser/outline_model.test.dart'
    as sut;

class _Env {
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

sut.OutlineModelTestEnvironment _build(_Env env) => sut.OutlineModelTestEnvironment(
      range: (int sl, int sc, int el, int ec) => Range(sl, sc, el, ec),
      fakeSymbol: (Object r, [String name = 'foo']) {
        final IRange ir = r as IRange;
        return om.OutlineDocumentSymbol(
          name: name,
          detail: 'fake',
          kind: 27, // SymbolKind.Boolean
          tags: const <int>[],
          selectionRange: ir,
          range: ir,
        );
      },
      fakeMarker: (Object r) {
        final IRange range = r as IRange;
        return om.OutlineMarker(
          startLineNumber: range.startLineNumber,
          startColumn: range.startColumn,
          endLineNumber: range.endLineNumber,
          endColumn: range.endColumn,
          severity: 8, // MarkerSeverity.Error
        );
      },
      strictEqual: (Object? actual, Object? expected) =>
          env.asserts.add(<Object?>['strictEqual', _norm(actual), _norm(expected)]),
      sortByStarts: (List<om.OutlineMarker> markers) =>
          markers.sort((om.OutlineMarker a, om.OutlineMarker b) =>
              Range.compareRangesUsingStarts(a.range, b.range)),
    );

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureOutlineModelTest(_build(env));
  sut.runCase(name);
  return <String, Object?>{'asserts': env.asserts};
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch795_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  group('batch795 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        final Object? expected = byName[name];
        final Map<String, Object?> expMap = expected as Map<String, Object?>;
        if (expMap['skipped'] == true) {
          // async service cases are skipped in both harnesses.
          expect(_runCase(name), equals(<String, Object?>{'asserts': <Object?>[]}));
        } else {
          expect(_runCase(name), equals(expected), reason: name);
        }
      });
    }
  });
}
