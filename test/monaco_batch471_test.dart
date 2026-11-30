// 1:1 replay of editor/contrib/cursor_undo/browser/cursorUndo.test behavior.
// Truth: tool/ts2dart/_batch471_truth.cjs -> batch471_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;

import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/contrib/cursor_undo/browser/cursor_undo.dart'
    show CursorUndoRedoController;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch471_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

List<Object?> _scenario(List<Map<String, Object?>> events, List<String> ops) {
  final Map<String, void Function(Object)> listeners =
      <String, void Function(Object)>{};
  final List<Object?> calls = <Object?>[];
  List<Selection> selections = <Selection>[Selection(1, 1, 1, 1)];
  late final CursorUndoRedoController controller;
  final Object editor = _FakeEditor(
    listeners: listeners,
    calls: calls,
    getSelections: () => selections,
    setSelections: (List<Selection> s) {
      selections = s;
      calls.add('set:${s.map((Selection x) => '${x.startLineNumber},${x.startColumn}').join('|')}');
    },
    getController: () => controller,
  );
  controller = CursorUndoRedoController(editor);
  for (final Map<String, Object?> e in events) {
    listeners[e['type'] as String]!(e['data'] ?? Object());
  }
  for (final String op in ops) {
    if (op == 'cursorUndo') {
      controller.cursorUndo();
    } else {
      controller.cursorRedo();
    }
  }
  return calls;
}

class _CursorEvent {
  _CursorEvent(this.oldSelections, this.oldModelVersionId, this.modelVersionId);
  final List<Selection>? oldSelections;
  final int oldModelVersionId;
  final int modelVersionId;
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _FakeEditor {
  _FakeEditor({
    required this.listeners,
    required this.calls,
    required this.getSelections,
    required this.setSelections,
    required this.getController,
  });

  final Map<String, void Function(Object)> listeners;
  final List<Object?> calls;
  final List<Selection> Function() getSelections;
  final void Function(List<Selection>) setSelections;
  final Object? Function() getController;

  IDisposable onDidChangeModel(void Function(Object) fn) {
    listeners['model'] = fn;
    return const _NoopDisposable();
  }

  IDisposable onDidChangeModelContent(void Function(Object) fn) {
    listeners['content'] = fn;
    return const _NoopDisposable();
  }

  IDisposable onDidChangeCursorSelection(void Function(Object) fn) {
    listeners['cursor'] = fn;
    return const _NoopDisposable();
  }

  T getContribution<T>(String id) => getController() as T;

  bool hasModel() => true;

  int getScrollTop() => 100;

  int getScrollLeft() => 50;

  void setScrollPosition(Map<String, Object?> p) =>
      calls.add('scroll:${p['scrollTop']},${p['scrollLeft']}');
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  List<Map<String, Object?>> cursor([Object? oldSelections, int oldV = 1, int v = 1]) =>
      <Map<String, Object?>>[
        <String, Object?>{
          'type': 'cursor',
          'data': _CursorEvent(oldSelections as List<Selection>?, oldV, v),
        }
      ];

  test('CursorUndoRedoController matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'undoempty': _scenario(<Map<String, Object?>>[], <String>['cursorUndo']),
      'redoempty': _scenario(<Map<String, Object?>>[], <String>['cursorRedo']),
      'recordThenUndo':
          _scenario(cursor(<Selection>[Selection(1, 1, 1, 1)]), <String>['cursorUndo']),
      'recordThenUndoRedo': _scenario(
          cursor(<Selection>[Selection(1, 1, 1, 1)]),
          <String>['cursorUndo', 'cursorRedo']),
      'noOldSelections': _scenario(cursor(null), <String>['cursorUndo']),
      'versionChanged': _scenario(
          cursor(<Selection>[Selection(1, 1, 1, 1)], 1, 2),
          <String>['cursorUndo']),
      'modelChangeClears': _scenario(
          <Map<String, Object?>>[
            ...cursor(<Selection>[Selection(1, 1, 1, 1)]),
            <String, Object?>{'type': 'model'},
          ],
          <String>['cursorUndo']),
      'contentChangeClears': _scenario(
          <Map<String, Object?>>[
            ...cursor(<Selection>[Selection(1, 1, 1, 1)]),
            <String, Object?>{'type': 'content'},
          ],
          <String>['cursorUndo']),
    };

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
