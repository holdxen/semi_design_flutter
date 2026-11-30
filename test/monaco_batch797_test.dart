// Replay test for batch797: editableTextModelAuto.test.ts (test-vector port).
// Mirrors tool/ts2dart/_batch797_truth.cjs: a recorder for
// testApplyEditsWithSyncedModels captures the (original, edits, expected)
// fingerprint of each of the 4 official cases; compared against JSON produced
// from the real TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/editable_text_model_auto.test.dart'
    as sut;

Object _runCase(String name) {
  final List<Object?> calls = <Object?>[];
  sut.configureEditableTextModelAuto(sut.EditableTextModelAutoEnvironment(
    (
      List<String> original,
      List<sut.AutoEditOp> edits,
      List<String> expected,
    ) {
      calls.add(<String, Object?>{
        'original': original,
        'edits': edits
            .map((sut.AutoEditOp e) => <String, Object?>{
                  'startLineNumber': e.startLineNumber,
                  'startColumn': e.startColumn,
                  'endLineNumber': e.endLineNumber,
                  'endColumn': e.endColumn,
                  'text': e.textLines.join('\n'),
                  'forceMoveMarkers': false,
                })
            .toList(),
        'expected': expected,
        'inputEditsAreInvalid': false,
      });
    },
  ));
  sut.runCase(name);
  return calls;
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch797_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch797 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
