// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsDeletionView.ts (209 lines)
// against truth produced by tool/ts2dart/_batch767_truth.cjs (real TS + fake
// DOM / editor / observable / theme / service modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_deletion_view.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch767_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

Map<String, Object?> _uiState(String editorType, [List<Object?>? deletions]) =>
    <String, Object?>{
      'originalRange': <String, Object?>{
        'startLineNumber': 10,
        'endLineNumberExclusive': 12,
      },
      'deletions': deletions ?? <Object?>[],
      'editorType': editorType,
    };

Object? _runCase(String name) {
  target.resetDeletionEnv();
  final target.DeletionEnv env = target.deletionEnv;

  bool noEdit = false;
  bool noUiState = false;
  String editorType = 'textEditor';
  String tabAction = 'inactive';
  List<Object?> deletions = <Object?>[];

  switch (name) {
    case 'noEdit':
      noEdit = true;
      break;
    case 'editWithoutUiState':
      noUiState = true;
      break;
    case 'diffEditor':
      editorType = 'diffEditor';
      break;
    case 'notebookEditor':
      editorType = 'notebook';
      break;
    case 'tabAccept':
      tabAction = 'accept';
      break;
    case 'tabJump':
      tabAction = 'jump';
      break;
    case 'overflowLeft':
      env.prefixLeftOffsetValue = 60;
      break;
    case 'scrollOffsets':
      env.scrollLeft = 25;
      env.scrollTop = 40;
      break;
    case 'deletionsPresent':
      env.prefixTrimValue = 2;
      env.prefixLeftOffsetValue = 8;
      deletions = <Object?>[
        <String, Object?>{'startColumn': 3},
        <String, Object?>{'startColumn': 5},
      ];
      break;
  }

  final target.DeletionStoredObservable edit = target.DeletionStoredObservable(
    'edit',
    noEdit
        ? null
        : target.DeletionInlineEdit(target.DeletionLineRange(10, 12)),
  );
  final target.DeletionStoredObservable uiState =
      target.DeletionStoredObservable('uiState',
          noUiState ? null : _uiState(editorType, deletions));
  final target.DeletionStoredObservable tabActionObs =
      target.DeletionStoredObservable('tabAction', tabAction);
  final target.InlineEditsDeletionView view = target.InlineEditsDeletionView(
    target.DeletionEditor(),
    edit,
    uiState,
    tabActionObs,
  );

  if (name == 'versionChange') {
    final Map<String, Object?> before = view.readState();
    env.maxWidthValue = 80;
    view.editorObsForReplay.versionId.set(2);
    final Map<String, Object?> after = view.readState();
    return view.truthSnapshot(<String, Object?>{
      'before': before,
      'after': after,
    });
  }

  if (name == 'uiStateChange') {
    final Map<String, Object?> before = view.readState();
    view.setUiStateForReplay(_uiState('diffEditor', <Object?>[
      <String, Object?>{'startColumn': 3},
    ]));
    final Map<String, Object?> after = view.readState();
    return view.truthSnapshot(<String, Object?>{
      'before': before,
      'after': after,
    });
  }

  return view.truthSnapshot();
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () {
      final Object? actual = _norm(_runCase(name));
      expect(actual, equals(expected), reason: name);
    });
  }
}
