// Replay test for batch801: diffEditorWidget.test.ts (UnchangedRegion suite).
// The 4 UnchangedRegion cases run against the real ported UnchangedRegion.dart
// and their serialized regions are compared against truth generated from the
// real TS source (real inverse + LineRange). The 3 browser-widget suites are
// skipped in both harnesses.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/widget/diff_editor_widget.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map<String, Object?>) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.toList()..sort();
    for (final String k in keys) {
      out[k] = _norm(v[k]);
    }
    return out;
  }
  return v.toString();
}

Object? _runCase(String name) {
  final List<Object?> asserts = <Object?>[];
  sut.configureDiffEditorWidgetTest(sut.DiffEditorWidgetTestEnvironment(
    (Object? actual, Object? expected) => asserts.add(<Object?>[
          'deepStrictEqual',
          _norm(actual),
          _norm(expected),
        ]),
  ));
  sut.runCase(name);
  return <String, Object?>{'asserts': asserts};
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch801_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  group('batch801 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        final Map<String, Object?> expected = byName[name] as Map<String, Object?>;
        if (expected['skipped'] == true) {
          expect(expected['skipped'], isTrue);
          return;
        }
        expect(_runCase(name), equals(expected), reason: name);
      });
    }
  });
}
