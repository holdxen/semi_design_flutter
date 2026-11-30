// 1:1 replay of anchorSelect.ts.
// Truth: tool/ts2dart/_batch501_truth.cjs -> batch501_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import '../lib/src/monaco/editor/contrib/anchor_select/browser/anchor_select.dart'
    show SelectionAnchorController, SetSelectionAnchor;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch501_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IContextKey<bool> {
  _Key(this.events);
  final List<String> events;
  @override
  void set(bool value) => events.add('key:$value');
  @override
  void reset() => events.add('key:false');
  @override
  bool? get_() => null;
}

class _KeyService implements IContextKeyServiceType {
  _KeyService(this.events);
  final List<String> events;
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #createKey) return _Key(events);
    return super.noSuchMethod(inv);
  }
}

class _Disposable implements IDisposable {
  _Disposable([this._onDispose]);
  final void Function()? _onDispose;
  @override
  void dispose() => _onDispose?.call();
}

class _DecorationAccessor {
  _DecorationAccessor(this.events, this.ranges);
  final List<String> events;
  final Map<String, Range> ranges;
  int _nextId = 0;

  String addDecoration(IRange range, Object options) {
    final String id = 'dec${++_nextId}';
    ranges[id] = Range.lift(range)!;
    events.add('add:$id:${range.startLineNumber}:${range.startColumn}');
    return id;
  }

  void removeDecoration(String id) => events.add('remove:$id');
}

class _Model {
  _Model(this.ranges);
  final Map<String, Range> ranges;
  Range? getDecorationRange(String id) => ranges[id];
}

class _Editor {
  _Editor(this.events) {
    accessor = _DecorationAccessor(events, ranges);
    model = _Model(ranges);
  }

  final List<String> events;
  final Map<String, Range> ranges = <String, Range>{};
  late final _DecorationAccessor accessor;
  late final _Model model;
  SelectionAnchorController? controller;
  void Function()? modelListener;

  Object? getContribution(String id) => controller;
  bool hasModel() => true;
  Position getPosition() => Position(3, 7);

  void changeDecorations(void Function(Object) cb) => cb(accessor);

  Object getModel() => model;

  void setPosition(Position position) =>
      events.add('setPos:${position.lineNumber}:${position.column}');

  void setSelection(Selection selection) => events.add(
      'setSel:${selection.startLineNumber}:${selection.startColumn}-${selection.endLineNumber}:${selection.endColumn}');

  IDisposable onDidChangeModel(void Function() cb) {
    modelListener = cb;
    return _Disposable(() => events.add('disposeListener'));
  }
}

List<String> _scenario(void Function(_Editor, SelectionAnchorController) fn) {
  final List<String> events = <String>[];
  final _Editor editor = _Editor(events);
  final SelectionAnchorController controller =
      SelectionAnchorController(editor, _KeyService(events));
  editor.controller = controller;
  fn(editor, controller);
  return events.where((String e) => !e.startsWith('alert:')).toList();
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw)[0] as String: raw[1],
  };

  List<String> _expected(String name) =>
      ((expected[name] as List<dynamic>?) ?? <dynamic>[])
          .where((dynamic e) => !(e as String).startsWith('alert:'))
          .cast<String>()
          .toList();

  void check(String name,
      void Function(_Editor editor, SelectionAnchorController controller) fn) {
    expect(_scenario(fn), _expected(name), reason: name);
  }

  test('SelectionAnchorController matches real TS truth', () async {
    check('set', (editor, controller) {
      SetSelectionAnchor().run(_AccessorStub(), editor, null);
    });
    check('setViaController', (editor, controller) {
      controller.setSelectionAnchor();
    });
    check('goTo', (editor, controller) {
      controller.setSelectionAnchor();
      editor.events.clear();
      controller.goToSelectionAnchor();
    });
    check('select', (editor, controller) {
      controller.setSelectionAnchor();
      editor.events.clear();
      controller.selectFromAnchorToCursor();
    });
    check('cancel', (editor, controller) {
      controller.setSelectionAnchor();
      editor.events.clear();
      controller.cancelSelectionAnchor();
    });
    check('modelChange', (editor, controller) {
      controller.setSelectionAnchor();
      editor.events.clear();
      editor.modelListener!();
    });
    check('dispose', (editor, controller) {
      controller.setSelectionAnchor();
      editor.events.clear();
      controller.dispose();
    });
  });
}

class _AccessorStub implements ServicesAccessor {
  @override
  Object? get(Object id) => null;
}
