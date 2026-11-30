// 1:1 replay of clickLinkGesture.ts.
// Truth: tool/ts2dart/_batch502_truth.cjs -> batch502_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/key_codes.dart' show KeyCode;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/contrib/goto_symbol/browser/link/click_link_gesture.dart'
    show ClickLinkGesture, MouseMiddleClickAction;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch502_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

class _Target {
  _Target(this.line);
  final int? line;
  Object? get position => line == null ? null : _Position(line!);
}

class _Position {
  _Position(this.lineNumber);
  final int lineNumber;
}

class _MouseEvent {
  _MouseEvent({
    this.line,
    this.left = false,
    this.middle = false,
    this.right = false,
    this.ctrl = false,
    this.alt = false,
    this.meta = false,
    this.detail = 1,
  });

  final int? line;
  final bool left;
  final bool middle;
  final bool right;
  final bool ctrl;
  final bool alt;
  final bool meta;
  final int detail;
  Object get target => _Target(line);
  Object get event => this;
  bool get leftButton => left;
  bool get middleButton => middle;
  bool get rightButton => right;
  bool get ctrlKey => ctrl;
  bool get altKey => alt;
  bool get metaKey => meta;
  bool get shiftKey => false;
}

class _KeyEvent {
  _KeyEvent(this.keyCode,
      {this.ctrl = false, this.alt = false, this.meta = false});

  final int keyCode;
  final bool ctrl;
  final bool alt;
  final bool meta;
  bool get ctrlKey => ctrl;
  bool get altKey => alt;
  bool get metaKey => meta;
  bool get shiftKey => false;
}

class _Editor {
  _Editor(this.modifier, this.action);

  final String modifier;
  final String action;
  final Map<String, Object> listeners = <String, Object>{};

  Object getOption(int option) => option == EditorOption.multiCursorModifier
      ? modifier
      : action;

  IDisposable onDidChangeConfiguration(void Function(Object) cb) =>
      _listener('config', cb);
  IDisposable onMouseMove(void Function(Object) cb) => _listener('move', cb);
  IDisposable onMouseDown(void Function(Object) cb) => _listener('down', cb);
  IDisposable onMouseUp(void Function(Object) cb) => _listener('up', cb);
  IDisposable onKeyDown(void Function(Object) cb) => _listener('keydown', cb);
  IDisposable onKeyUp(void Function(Object) cb) => _listener('keyup', cb);
  IDisposable onMouseDrag(void Function() cb) => _listener('drag', cb);
  IDisposable onDidChangeCursorSelection(void Function(Object) cb) =>
      _listener('selection', cb);
  IDisposable onDidChangeModel(void Function(Object) cb) =>
      _listener('model', cb);
  IDisposable onDidChangeModelContent(void Function() cb) =>
      _listener('content', cb);
  IDisposable onDidScrollChange(void Function(Object) cb) =>
      _listener('scroll', cb);

  IDisposable _listener(String name, Object cb) {
    listeners[name] = cb;
    return const _Disposable();
  }

  void fire(String name, [Object arg = const Object()]) {
    switch (name) {
      case 'move':
      case 'down':
      case 'up':
        (listeners[name] as dynamic)(arg);
        break;
      case 'keydown':
      case 'keyup':
        (listeners[name] as dynamic)(arg);
        break;
      case 'config':
        (listeners[name] as dynamic)(_HasChanged(true));
        break;
      case 'scroll':
        (listeners[name] as dynamic)(_Scroll(true));
        break;
      case 'drag':
      case 'content':
        (listeners[name]! as void Function())();
        break;
    }
  }
}

class _HasChanged {
  _HasChanged(this.value);
  final bool value;
  bool hasChanged(int option) => value;
}

class _Scroll {
  _Scroll(this.top);
  final bool top;
  bool get scrollTopChanged => top;
  bool get scrollLeftChanged => false;
}

Map<String, Object?> _serializeMove(Object event, Object? keyEvent) {
  final dynamic m = event;
  return <String, Object?>{
    'type': 'move',
    'left': m.isLeftClick,
    'middle': m.isMiddleClick,
    'trigger': m.hasTriggerModifier,
    'side': m.hasSideBySideModifier,
    'detail': m.isNoneOrSingleMouseDown,
    'key': keyEvent == null
        ? null
        : (keyEvent as dynamic).keyCodeIsTriggerKey,
  };
}

List<Object?> _scenario(List<List<Object>> steps,
    [String modifier = 'altKey', String action = MouseMiddleClickAction.defaultValue]) {
  final List<Object?> events = <Object?>[];
  final _Editor editor = _Editor(modifier, action);
  final ClickLinkGesture gesture = ClickLinkGesture(editor);
  gesture.onMouseMoveOrRelevantKeyDown((List<Object?> pair) {
    events.add(_serializeMove(pair[0]!, pair[1]));
  });
  gesture.onExecute((Object m) {
    events.add(<String, Object?>{
      'type': 'execute',
      'line': ((m as dynamic).target as _Target).line,
    });
  });
  gesture.onCancel((Object? _) {
    events.add(<String, Object?>{'type': 'cancel'});
  });

  for (final List<Object> step in steps) {
    final String kind = step[0] as String;
    switch (kind) {
      case 'move':
      case 'down':
      case 'up':
        editor.fire(kind, step[1]);
        break;
      case 'key':
        editor.fire('keydown', step[1]);
        break;
      case 'keyup':
        editor.fire('keyup', step[1]);
        break;
      case 'config':
      case 'scroll':
      case 'drag':
        editor.fire(kind);
        break;
    }
  }
  gesture.dispose();
  return events;
}

_MouseEvent mouse(Map<String, Object?> o) => _MouseEvent(
      line: o['line'] as int?,
      left: o['left'] as bool? ?? false,
      middle: o['middle'] as bool? ?? false,
      right: o['right'] as bool? ?? false,
      ctrl: o['ctrl'] as bool? ?? false,
      alt: o['alt'] as bool? ?? false,
      meta: o['meta'] as bool? ?? false,
      detail: o['detail'] as int? ?? 1,
    );

_KeyEvent key(Map<String, Object?> o) => _KeyEvent(
      (o['code'] as int?) ?? KeyCode.Meta,
      ctrl: o['ctrl'] as bool? ?? false,
      alt: o['alt'] as bool? ?? false,
      meta: o['meta'] as bool? ?? false,
    );

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  void check(String name, List<List<Object>> testSteps,
      [String action = MouseMiddleClickAction.defaultValue]) {
    expect(_scenario(testSteps, 'altKey', action), expected[name], reason: name);
  }

  test('ClickLinkGesture matches real TS truth', () {
    check('optionsNonMacAlt', <List<Object>>[]);
    check('mouseMove', <List<Object>>[
      <Object>['move', mouse(<String, Object?>{'line': 5, 'left': true, 'ctrl': true})],
    ]);
    check('executeTrigger', <List<Object>>[
      <Object>['down', mouse(<String, Object?>{'line': 5, 'left': true, 'meta': true})],
      <Object>['up', mouse(<String, Object?>{'line': 5, 'left': true, 'meta': true})],
    ]);
    check('executeMiddle', <List<Object>>[
      <Object>['down', mouse(<String, Object?>{'line': 5, 'middle': true})],
      <Object>['up', mouse(<String, Object?>{'line': 5, 'middle': true})],
    ], MouseMiddleClickAction.openLink);
    check('middleRedirect', <List<Object>>[
      <Object>['move', mouse(<String, Object?>{'line': 5, 'middle': true})],
    ], MouseMiddleClickAction.ctrlLeftClick);
    check('keydownTrigger', <List<Object>>[
      <Object>['move', mouse(<String, Object?>{'line': 5, 'left': true})],
      <Object>['key', key(<String, Object?>{'code': KeyCode.Meta})],
    ]);
    check('keydownCancel', <List<Object>>[
      <Object>['key', key(<String, Object?>{'code': KeyCode.Ctrl, 'meta': true})],
    ]);
    check('keyupCancel', <List<Object>>[
      <Object>['keyup', key(<String, Object?>{'code': KeyCode.Meta})],
    ]);
    check('configCancel', <List<Object>>[
      <Object>['config', const <String, Object?>{}],
    ]);
    check('scrollReset', <List<Object>>[
      <Object>['down', mouse(<String, Object?>{'line': 5, 'left': true, 'meta': true})],
      <Object>['scroll', const <String, Object?>{}],
      <Object>['up', mouse(<String, Object?>{'line': 5, 'left': true, 'meta': true})],
    ]);
    check('macOptions', <List<Object>>[
      <Object>['key', key(<String, Object?>{'code': KeyCode.Meta, 'meta': true})],
    ]);
  });
}
