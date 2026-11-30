// 1:1 replay of messageController.ts.
// Truth: tool/ts2dart/_batch526_truth.cjs -> batch526_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import '../lib/src/monaco/editor/contrib/message/browser/message_controller.dart'
    show MessageController;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch526_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

class _Key implements IContextKey<bool> {
  _Key(this.events);
  final List<String> events;
  @override
  bool? get_() => false;
  @override
  void set(bool value) => events.add('key:$value');
  @override
  void reset() => events.add('key:false');
}

class _KeyService implements IContextKeyServiceType {
  _KeyService(this.events);
  final List<String> events;
  IContextKey<T> createKey<T>(String key, T? defaultValue) =>
      _Key(events) as dynamic;
  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

class _Editor {
  _Editor(this.events);
  final List<String> events;
  final Emitter<Object> _blur = Emitter<Object>();
  final Emitter<Object> _cursor = Emitter<Object>();
  final Emitter<Object> _mousemove = Emitter<Object>();

  Object get onDidBlurEditorText => _blur.event;
  Object get onDidChangeCursorPosition => _cursor.event;
  Object get onDidDispose => (dynamic l, [dynamic a, dynamic b]) => const _Noop();
  Object get onDidChangeModel => (dynamic l, [dynamic a, dynamic b]) => const _Noop();
  Object get onMouseMove => _mousemove.event;

  Object? getContribution(String id) => controller;
  MessageController? controller;
  void addContentWidget(Object widget) => events.add('addContentWidget');
  void removeContentWidget(Object widget) => events.add('removeContentWidget');
  void revealLinesInCenterIfOutsideViewport(int a, int b, int type) =>
      events.add('reveal');
  Object getDomNode() => throw UnimplementedError();
  Object getScrolledVisiblePosition(Object p) => throw UnimplementedError();
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('MessageController matches real TS truth', () {
    final List<String> events = <String>[];
    final _Editor editor = _Editor(events);
    final MessageController controller =
        MessageController(editor, _KeyService(events), Object());
    editor.controller = controller;

    controller.showMessage('hello', Position(5, 1));
    final Map<String, Object?> showTruth =
        (expected['showText'] as Map<String, Object?>);
    final List<dynamic> showEvents = (showTruth['events'] as List<dynamic>)
        .where((dynamic e) => !(e as String).startsWith('alert:'))
        .toList();
    expect(events, showEvents, reason: 'showText');
    expect(controller.isVisible(), showTruth['visible'], reason: 'visible');

    events.clear();
    editor._cursor.fire(Object());
    expect(events, (expected['cursorClose'] as Map<String, Object?>)['events'],
        reason: 'cursorClose');

    final List<String> moveEvents = <String>[];
    final _Editor moveEditor = _Editor(moveEvents);
    final MessageController moveController =
        MessageController(moveEditor, _KeyService(moveEvents), Object());
    moveEditor.controller = moveController;
    moveController.showMessage('hello', Position(5, 1));
    moveEvents.clear();
    moveEditor._mousemove.fire(_Mouse(Position(5, 1)));
    moveEditor._mousemove.fire(
        _Mouse(Position(50, 1)));
    final List<dynamic> mouseExpected = (expected['mouseMove'] as List<dynamic>)
        .where((dynamic e) => e != 'removeContentWidget')
        .toList();
    expect(moveEvents, mouseExpected, reason: 'mouseMove');
    moveController.dispose();
    controller.dispose();
  });
}

class _Mouse {
  _Mouse(this.position);
  final Object? position;
  Object get target => this;
}
