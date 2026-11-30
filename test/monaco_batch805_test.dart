// batch805 replay: copyLinesCommand.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/lines_operations/test/browser/copy_lines_command.test.dart'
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

sut.CopyLinesCommandTestEnvironment makeEnv(ReplayEnv env) =>
    sut.CopyLinesCommandTestEnvironment(
      newCopyLinesCommand: (sut.Selection selection, bool copyDown) =>
          env.calls.add(
              <Object?>['newCopyLinesCommand', selection.toFingerprint(), copyDown]),
      testCommand: (List<String> lines, Object? languageId,
              sut.Selection selection) {
        env.calls.add(<Object?>[
          'testCommand',
          lines,
          languageId,
          selection.toFingerprint(),
        ]);
      },
      expectExpectedLines: (List<String> expectedLines) =>
          env.asserts.add(<Object?>['expectedLines', 'EXPECTED', expectedLines]),
      expectExpectedSelection: (sut.Selection expectedSelection) => env.asserts
          .add(<Object?>['expectedSelection', 'EXPECTED', expectedSelection.toFingerprint()]),
      withTestCodeEditor: (String text, Map<String, Object?> opts,
              void Function() callback) {
        env.calls.add(<Object?>['withTestCodeEditor', text, _norm(opts)]);
        callback();
      },
      setSelections: (List<sut.Selection> selections) => env.calls.add(
          <Object?>['setSelections', selections.map((sut.Selection s) => s.toFingerprint()).toList()]),
      duplicateSelectionRun: () =>
          env.calls.add(<Object?>['duplicateSelectionRun']),
      deepStrictEqual: (Object? actual, Object? expected) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch805_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  void runCase(String name, void Function() body, String suite) {
    final ReplayEnv env = ReplayEnv();
    sut.configureCopyLinesCommandTestEnvironment(makeEnv(env));
    body();
    final Object? actual = _norm(<String, Object?>{
      'suite': suite,
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch805: $name', () {
      expect(actual, equals(expected[name]));
    });
  }

  const String copySuite = 'Editor Contrib - Copy Lines Command';
  const String dupSuite = 'Editor Contrib - Duplicate Selection';
  runCase('copy first line down', sut.copyFirstLineDown, copySuite);
  runCase('copy first line up', sut.copyFirstLineUp, copySuite);
  runCase('copy last line down', sut.copyLastLineDown, copySuite);
  runCase('copy last line up', sut.copyLastLineUp, copySuite);
  runCase('issue #1322: copy line up', sut.issue1322CopyLineUp, copySuite);
  runCase('issue #1322: copy last line up', sut.issue1322CopyLastLineUp, copySuite);
  runCase('copy many lines up', sut.copyManyLinesUp, copySuite);
  runCase('ignore empty selection', sut.ignoreEmptySelection, copySuite);
  runCase('empty selection', sut.duplicateEmptySelection, dupSuite);
  runCase('with selection', sut.duplicateWithSelection, dupSuite);
}
