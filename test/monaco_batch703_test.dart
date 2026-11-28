// 1:1 replay of dnd.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/contrib/dnd/browser/dnd.dart'
    as dnd;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch703_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

String _sel(Selection s) =>
    '${s.startLineNumber}:${s.startColumn}-${s.endLineNumber}:${s.endColumn}';
String _pos(Position p) => '${p.lineNumber}:${p.column}';

class _D implements IDisposable {
  @override
  void dispose() {}
}

class _Decorations {
  final List<Object?> value = <Object?>[];
  void set(List<Object?> v) {
    value
      ..clear()
      ..addAll(v);
  }
  void clear() => value.clear();
}

class _Editor {
  _Editor(this.calls)
      : decorations = _Decorations(),
        selections = <Selection>[Selection(2, 1, 2, 5)];
  final List<Object?> calls;
  final _Decorations decorations;
  List<Selection> selections;
  final Map<String, Function> events = <String, Function>{};
  void _on(String name, Function cb) => events[name] = cb;
  Object onMouseDown(Function cb) { _on('down', cb); return _D(); }
  Object onMouseUp(Function cb) { _on('up', cb); return _D(); }
  Object onMouseDrag(Function cb) { _on('drag', cb); return _D(); }
  Object onMouseDrop(Function cb) { _on('drop', cb); return _D(); }
  Object onMouseDropCanceled(Function cb) { _on('cancel', cb); return _D(); }
  Object onKeyDown(Function cb) { _on('keydown', cb); return _D(); }
  Object onKeyUp(Function cb) { _on('keyup', cb); return _D(); }
  Object onDidBlurEditorWidget(Function cb) { _on('blurWidget', cb); return _D(); }
  Object onDidBlurEditorText(Function cb) { _on('blurText', cb); return _D(); }
  Object createDecorationsCollection() => decorations;
  bool getOption(Object id) => id.toString().contains('dragAndDrop') ? true : false;
  void updateOptions(Map<String, Object?> opts) =>
      calls.add('updateOptions,${jsonEncode(opts)}');
  List<Selection> getSelections() => selections;
  Selection? getSelection() => selections.isEmpty ? null : selections.first;
  void setSelections(List<Selection> s, String source, int reason) =>
      calls.add('setSelections,${s.map(_sel).join(',')},$source,$reason');
  void pushUndoStop() => calls.add('pushUndoStop');
  void executeCommand(String id, Object command) =>
      calls.add('executeCommand,$id,${(command as dynamic).range},'
          '${(command as dynamic).position},${(command as dynamic).copy}');
  void revealPosition(Position p, int scroll) =>
      calls.add('revealPosition,${_pos(p)},$scroll');
}

class _Target {
  _Target(this.type, this.position);
  final int type;
  final Position? position;
}

class _Event {
  _Event({this.ctrlKey = false, this.keyCode = 0});
  final bool ctrlKey;
  final bool altKey = false;
  final bool shiftKey = false;
  final int keyCode;
}

class _Mouse {
  _Mouse(this.target, this.event);
  final _Target target;
  final _Event event;
}

class _Command {
  _Command(this.range, this.position, this.copy);
  final String range;
  final String position;
  final bool copy;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late _Editor editor;
  setUp(() {
    calls = <Object?>[];
    editor = _Editor(calls);
    dnd.dndIsMacintosh = false;
    dnd.createDragAndDropCommand = (Selection s, Position p, bool copy) =>
        _Command(_sel(s), _pos(p), copy);
  });

  dnd.DragAndDropController create() => dnd.DragAndDropController(editor);
  List<Object?> callValues() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    final dnd.DragAndDropController c = create();
    expect(
      <Object?>[
        <Object?>['val', dnd.DragAndDropController.ID],
        <Object?>['vals', jsonEncode(editor.events.keys.toList()..sort())],
        <Object?>['val', dnd.DragAndDropController.TRIGGER_KEY_VALUE.toString()],
      ],
      equals(expected['constructor']),
    );
    c.dispose();
  });

  test('keyboard modifier', () {
    final dnd.DragAndDropController c = create();
    editor.events['keydown']!(_Event(ctrlKey: true, keyCode: 57));
    expect(<Object?>[<Object?>['vals', jsonEncode(callValues())]],
        equals(<Object?>[expected['keyboard modifier']![0]]));
    calls.clear();
    editor.events['keyup']!(_Event(ctrlKey: true, keyCode: 57));
    expect(<Object?>[<Object?>['vals', jsonEncode(callValues())]],
        equals(<Object?>[expected['keyboard modifier']![1]]));
    c.dispose();
  });

  test('mouse down up cancel', () {
    final dnd.DragAndDropController c = create();
    editor.events['down']!(_Mouse(_Target(1, Position(2, 2)), _Event()));
    editor.events['up']!(_Mouse(_Target(1, Position(2, 2)), _Event()));
    editor.events['cancel']!();
    expect(<Object?>[<Object?>['vals', jsonEncode(callValues())]],
        equals(<Object?>[expected['mouse down up cancel']!.single]));
    c.dispose();
  });

  test('mouse drag', () {
    final dnd.DragAndDropController c = create();
    editor.events['down']!(_Mouse(_Target(1, Position(2, 2)), _Event()));
    editor.events['drag']!(
        _Mouse(_Target(1, Position(2, 3)), _Event(ctrlKey: true)));
    editor.events['drag']!(_Mouse(_Target(1, Position(3, 3)), _Event()));
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(callValues())],
        <Object?>['val', c.dragSelectionForReplay],
      ],
      equals(expected['mouse drag']),
    );
    c.dispose();
  });

  test('mouse drop no selection move', () {
    final dnd.DragAndDropController c = create();
    editor.events['drop']!(_Mouse(_Target(1, Position(2, 3)), _Event()));
    expect(<Object?>[<Object?>['vals', jsonEncode(callValues())]],
        equals(<Object?>[expected['mouse drop no selection move']!.single]));
    c.dispose();
  });

  test('mouse drop with selection', () {
    final dnd.DragAndDropController c = create();
    editor.events['down']!(_Mouse(_Target(1, Position(2, 2)), _Event()));
    editor.events['drag']!(_Mouse(_Target(1, Position(2, 3)), _Event()));
    calls.clear();
    editor.events['drop']!(
        _Mouse(_Target(1, Position(4, 1)), _Event(ctrlKey: true)));
    expect(<Object?>[<Object?>['vals', jsonEncode(callValues())]],
        equals(<Object?>[expected['mouse drop with selection']!.single]));
    c.dispose();
  });
}
