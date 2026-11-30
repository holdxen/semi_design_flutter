// batch807 replay: sideEditing.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/commands/side_editing.test.dart'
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

sut.SideEditingEnvironment makeEnv(ReplayEnv env) =>
    sut.SideEditingEnvironment(
      withTestCodeEditor: (Object text, Map<String, Object?> opts,
              void Function() callback) {
        env.calls.add(<Object?>['withTestCodeEditor', _norm(text), _norm(opts)]);
        callback();
      },
      setSelections: (String source, List<sut.Selection> selections) {
        env.calls.add(<Object?>[
          'setSelections',
          source,
          selections.map((sut.Selection s) => s.toFingerprint()).toList(),
        ]);
      },
      applyEdits: (List<sut.EditOp> edits) {
        env.calls.add(<Object?>[
          'applyEdits',
          edits.map((sut.EditOp e) => e.toFingerprint()).toList(),
        ]);
      },
      deepStrictEqual: (Object? expected, String? msg) {
        env.asserts.add(<Object?>[
          'deepStrictEqual',
          'EXPECTED',
          _norm(expected),
          msg,
        ]);
      },
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch807_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final List<Object?> cases = truthData['cases'] as List<Object?>;
  final Map<String, Object?> expectedByName = <String, Object?>{};
  final List<Object?> expectedOrdered = <Object?>[];
  for (final Object? entry in cases) {
    final List<Object?> pair = entry as List<Object?>;
    final String path = pair[0] as String;
    final Object? data = jsonDecode(pair[1] as String) as Object?;
    expectedByName[path] = data;
    expectedOrdered.add(data);
  }

  // First suite (7 named cases), in truth order.
  final List<String> firstPaths = <String>[
    'Editor Side Editing - collapsed selection / replace at selection',
    'Editor Side Editing - collapsed selection / replace at selection 2',
    'Editor Side Editing - collapsed selection / insert at selection',
    'Editor Side Editing - collapsed selection / insert at selection sitting on max column',
    'Editor Side Editing - collapsed selection / issue #3994: replace on top of selection',
    'Editor Side Editing - collapsed selection / issue #15267: Suggestion that adds a line - cursor goes to the wrong line ',
    'Editor Side Editing - collapsed selection / issue #15236: Selections broke after deleting text using vscode.TextEditor.edit ',
  ];
  final List<void Function()> firstCases = <void Function()>[
    sut.replaceAtSelection,
    sut.replaceAtSelection2,
    sut.insertAtSelection,
    sut.insertAtSelectionMaxColumn,
    sut.issue3994ReplaceOnTop,
    sut.issue15267SuggestionAddsLine,
    sut.issue15236SelectionsBroke,
  ];

  int caseIndex = 0;
  for (int i = 0; i < firstCases.length; i++) {
    final String path = firstPaths[i];
    final void Function() body = firstCases[i];
    final ReplayEnv env = ReplayEnv();
    sut.configureSideEditingEnvironment(makeEnv(env));
    body();
    final Object? actual = _norm(<String, Object?>{'calls': env.calls, 'asserts': env.asserts});
    final int idx = caseIndex++;
    test('batch807: $path', () {
      expect(actual, equals(expectedOrdered[idx]));
    });
  }

  // Remaining 62 parameterized cases, in data-table order (matches truth order).
  for (int i = 0; i < sut.sideEditingCases.length; i++) {
    final sut.SideEditingCase c = sut.sideEditingCases[i];
    final ReplayEnv env = ReplayEnv();
    sut.configureSideEditingEnvironment(makeEnv(env));
    sut.runParameterizedCase(c);
    final Object? actual = _norm(<String, Object?>{'calls': env.calls, 'asserts': env.asserts});
    final int idx = caseIndex++;
    test('batch807: SideEditing / ${c.name}', () {
      expect(actual, equals(expectedOrdered[idx]));
    });
  }
}
