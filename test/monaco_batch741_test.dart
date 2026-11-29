// 1:1 replay of base/browser/ui/actionbar/actionbar.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/dom.dart' show EventType;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/actionbar/actionbar.dart' as ab;
import 'package:semi_design_flutter/src/monaco/base/common/actions.dart' as act;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' as ev;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart' as lc;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch741_truth.json').readAsStringSync())
        as Map<String, Object?>;

final Map<String, Map<String, Object?>> _expected = () {
  final Map<String, Map<String, Object?>> out = <String, Map<String, Object?>>{};
  for (final Object? raw in _truth['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    final List<Object?> asserts =
        (pair[1] as Map<String, Object?>)['asserts'] as List<Object?>;
    out[pair[0] as String] =
        jsonDecode((asserts[0] as List<Object?>)[1] as String)
            as Map<String, Object?>;
  }
  return out;
}();

Map<String, Object?> _snapKeyboard(ab.ActionBarKeyboardEvent event) {
  final Map<Object?, Object?> raw =
      event.raw is Map ? event.raw as Map<Object?, Object?> : <Object?, Object?>{};
  return <String, Object?>{
    'altKey': event.altKey,
    'ctrlKey': raw['ctrlKey'],
    'keyCode': raw['keyCode'],
    'keybinding': event.keybinding,
    'metaKey': raw['metaKey'],
    'raw': raw,
    'shiftKey': event.shiftKey,
  };
}

/// Recursive normalization: Dart `num` -> `toDouble()`, sorted JSON maps.
Object? _norm(Object? value) {
  if (value is ab.ActionBarKeyboardEvent) return _norm(_snapKeyboard(value));
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    value.forEach((Object? k, Object? v) => out['$k'] = _norm(v));
    return out;
  }
  if (value is List) return value.map(_norm).toList();
  if (value is num) return value.toDouble();
  return value;
}

void _expectCase(String name, Object? actual) {
  expect(_norm(actual), equals(_norm(_expected[name])), reason: name);
}

// ---------------------------------------------------------------------------
// Fake DOM / services — state is reset before every case.
// ---------------------------------------------------------------------------

List<Object?> _calls = <Object?>[];
int _counter = 0;
Object? _activeElement;
final List<ab.ActionBarFocusTracker> _trackers =
    <ab.ActionBarFocusTracker>[];

class _El extends ab.ActionBarElement {
  _El(super.tag);

  String label = '';
}

class _Action implements act.IAction {
  _Action(this.id, {this.label = '', this.enabled = true, this.alt});

  @override
  final String id;
  @override
  final String label;
  @override
  String get tooltip => '';
  @override
  String? get cssClass => '';
  @override
  final bool enabled;
  @override
  bool? get checked => null;
  @override
  final act.IAction? alt;

  @override
  Object? run([Object? event, Object? data]) => null;
}

Object? _ctxName(Object? ctx) {
  if (ctx == null) return null;
  if (ctx is _ViewItem) return 'self';
  if (ctx is _Action) return ctx.id;
  if (ctx is Map) return 'object';
  return ctx.runtimeType.toString();
}

class _RecordingRunner implements act.IActionRunner {
  _RecordingRunner(this.label);

  final String label;
  final ev.Emitter<act.IRunEvent> _will = ev.Emitter<act.IRunEvent>();
  final ev.Emitter<act.IRunEvent> _did = ev.Emitter<act.IRunEvent>();

  @override
  ev.Event<act.IRunEvent> get onWillRun => _will.event;
  @override
  ev.Event<act.IRunEvent> get onDidRun => _did.event;

  @override
  Object? run(act.IAction action, [Object? context]) {
    _calls.add(<Object?>['run', action.id, context]);
    return null;
  }

  void fireWill(String id) => _will.fire(act.IRunEvent(_Action(id)));
  void fireDid(String id) => _did.fire(act.IRunEvent(_Action(id)));

  @override
  void dispose() {}
}

class _ViewItem implements ab.ActionBarViewItem {
  _ViewItem(Object? context, this.action, [this.options = const <Object?, Object?>{}]) {
    _context = context ?? this;
    _calls.add(<Object?>['viCtor', action.id]);
    trapsArrowNavigation = options['trapsArrowNavigation'] == true;
  }

  final act.IAction action;
  final Map<Object?, Object?> options;
  Object? _context;
  act.IActionRunner? _runner;
  bool _enabled = true;
  bool _focused = false;

  @override
  late final bool trapsArrowNavigation;

  @override
  act.IActionRunner get actionRunner => _runner!;

  @override
  set actionRunner(act.IActionRunner runner) {
    _runner = runner;
    final String label = runner is _RecordingRunner ? runner.label : 'runner';
    _calls.add(<Object?>['setRunner', action.id, label]);
  }

  @override
  Object? get actionContext => _context;

  @override
  void setActionContext(Object? context) {
    _context = context;
    _calls.add(<Object?>['setActionContext', action.id, _ctxName(context)]);
  }

  @override
  void render(dynamic container) {
    final String label = container is _El ? container.label : container.toString();
    _calls.add(<Object?>['viRender', action.id, label]);
  }

  @override
  bool isEnabled() => _enabled && action.enabled;

  @override
  void focus([bool? fromRight]) {
    _focused = true;
    _calls.add(<Object?>['viFocus', action.id, fromRight]);
  }

  @override
  void blur() {
    _focused = false;
    _calls.add(<Object?>['viBlur', action.id]);
  }

  @override
  bool isFocused() => _focused;

  @override
  void setFocusable(bool focusable) =>
      _calls.add(<Object?>['setFocusable', action.id, focusable]);

  @override
  void showHover() => _calls.add(<Object?>['showHover', action.id]);

  @override
  act.IAction getActionToRun(Object event) {
    final bool altKey = event is Map && event['altKey'] == true;
    if (altKey && action.alt != null) return action.alt!;
    return action;
  }

  @override
  void dispose() {}
}

_El _makeEl(String tag) {
  final _El e = _El(tag);
  e.label = '$tag#${++_counter}';
  return e;
}

Map<String, Object?> _snapEl(ab.ActionBarElement e) {
  final Map<String, String> attrs = <String, String>{};
  e.attributes.forEach((String k, String v) => attrs[k] = v);
  final List<String> classes = e.classList.values.toList()..sort();
  final List<String> listeners = e.listeners.keys.toList()..sort();
  return <String, Object?>{
    'label': e is _El ? e.label : e.tag,
    'tag': e.tag,
    'className': e.className,
    'classes': classes,
    'attrs': attrs,
    'text': e.textContent,
    'tabIndex': e.tabIndex,
    'draggable': e.draggable,
    'clientWidth': e.clientWidth,
    'clientHeight': e.clientHeight,
    'focusCalls': e.focusCalls,
    'blurCalls': e.blurCalls,
    'listeners': listeners,
    'children': e.children.map((dynamic c) => _snapEl(c as ab.ActionBarElement)).toList(),
    'removed': e.removed,
    'parent': e.parentElement is _El ? (e.parentElement as _El).label : null,
  };
}

Map<String, Object?> _kbd(int keyCode,
        {bool altKey = false, bool shiftKey = false, bool ctrlKey = false, bool metaKey = false}) =>
    <String, Object?>{
      'keyCode': keyCode,
      'altKey': altKey,
      'shiftKey': shiftKey,
      'ctrlKey': ctrlKey,
      'metaKey': metaKey,
    };

({ab.ActionBar bar, _El container}) _makeBar([ab.IActionBarOptions? options]) {
  final _El container = _makeEl('div');
  container.label = 'container';
  return (bar: ab.ActionBar(container, options), container: container);
}

List<Object?> _ids(ab.ActionBar bar) =>
    bar.viewItems.map((ab.ActionBarViewItem vi) => vi.action.id).toList();

void _reset() {
  _calls = <Object?>[];
  _counter = 0;
  _activeElement = null;
  _trackers.clear();
  ab.actionBarIsBaseActionViewItem = (Object item) => item is _ViewItem;
  ab.actionBarCreateElement = (String tag) {
    final _El e = _makeEl(tag);
    return e;
  };
  ab.actionBarAddDisposableListener = (
    Object node,
    String type,
    void Function(dynamic event) handler,
  ) {
    final String label = node is _El ? node.label : node.toString();
    _calls.add(<Object?>['listen', label, type]);
    if (node is ab.ActionBarElement) node.addListener(type, handler);
    return lc.Disposable.none;
  };
  ab.actionBarTrackFocus = (Object node) {
    final String label = node is _El ? node.label : node.toString();
    _calls.add(<Object?>['trackFocus', label]);
    final ab.ActionBarFocusTracker tracker = ab.ActionBarFocusTracker();
    _trackers.add(tracker);
    return tracker;
  };
  ab.actionBarGetActiveElement = () => _activeElement;
  ab.actionBarClearNode = (Object node) {
    final String label = node is _El ? node.label : node.toString();
    _calls.add(<Object?>['clearNode', label]);
    if (node is ab.ActionBarElement) {
      for (final ab.ActionBarElement child in [...node.childElements]) {
        child.parentElement = null;
      }
      node.children.clear();
    }
  };
  ab.actionBarRemoveElement = (Object element) {
    if (element is ab.ActionBarElement) element.remove();
  };
  ab.actionBarFocusElement = (
    dynamic element, [
    bool? preventScroll,
  ]) {
    if (element is _El) element.focusCalls++;
    final String label = element is _El ? element.label : element.tag;
    _calls.add(<Object?>['elFocus', label, preventScroll ?? false]);
  };
  ab.actionBarStopPropagation = (Object event, [bool? cancelBubble]) =>
      _calls.add(<Object?>['stop', cancelBubble]);
  ab.actionBarKeyboardPreventDefault = () => _calls.add(<Object?>['preventDefault']);
  ab.actionBarKeyboardStopPropagation = () => _calls.add(<Object?>['stopPropagation']);
  ab.actionBarCreateKeyboardEvent = (Object raw) {
    final ab.ActionBarKeyboardEvent event = ab.ActionBarKeyboardEvent(raw);
    _calls.add(<Object?>['kbd', event.keybinding]);
    return event;
  };
  ab.actionBarCreateInstantHoverDelegate = () {
    _calls.add(<Object?>['instantHoverDelegate']);
    return lc.Disposable.none;
  };
  ab.actionBarCreateActionRunner = () => _RecordingRunner('runner');
  ab.actionBarCreateActionViewItem = (
    Object? context,
    act.IAction action,
    Object options,
  ) {
    if (options is Map<Object?, Object?>) return _ViewItem(context, action, options);
    return _ViewItem(context, action);
  };
}

void main() {
  setUp(_reset);

  test('exports', () {
    _expectCase('exports', <String, Object?>{
      'exports': <Object?>['ActionBar', 'ActionsOrientation', 'prepareActions'],
    });
  });

  test('constructorHorizontal', () {
    final b = _makeBar();
    _expectCase('constructorHorizontal', <String, Object?>{
      'dom': _snapEl(b.bar.domNode),
      'list': _snapEl(b.bar.actionsList),
      'container': _snapEl(b.container),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('constructorVertical', () {
    final b = _makeBar(const ab.IActionBarOptions(
      orientation: 1,
      ariaLabel: 'Actions',
      ariaRole: 'tablist',
      highlightToggledItems: true,
      allowContextMenu: true,
    ));
    _expectCase('constructorVertical', <String, Object?>{
      'dom': _snapEl(b.bar.domNode),
      'list': _snapEl(b.bar.actionsList),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('pushSingle', () {
    final b = _makeBar();
    b.bar.push(_Action('a', label: 'Alpha'));
    _expectCase('pushSingle', <String, Object?>{
      'ids': _ids(b.bar),
      'list': _snapEl(b.bar.actionsList),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('pushArrayIndexed', () {
    final b = _makeBar();
    b.bar.push(<act.IAction>[_Action('a'), _Action('b'), _Action('c')]);
    _calls.clear();
    b.bar.push(_Action('d'), const ab.IActionOptions(index: 1));
    _expectCase('pushArrayIndexed', <String, Object?>{
      'ids': _ids(b.bar),
      'children': b.bar.actionsList.children.map((dynamic e) => (e as _El).label).toList(),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('providerAndContext', () {
    final b = _makeBar(ab.IActionBarOptions(
      context: <String, Object?>{'k': 1},
      ariaRole: 'tablist',
      actionViewItemProvider: (act.IAction a, Object opts) {
        final List<String> keys = (opts as Map<Object?, Object?>)
            .keys.map((Object? k) => '$k').toList()..sort();
        _calls.add(<Object?>['provider', a.id, keys]);
        return _ViewItem(null, a, opts);
      },
    ));
    b.bar.push(_Action('a'));
    _calls.clear();
    b.bar.context = <String, Object?>{'k': 2};
    _expectCase('providerAndContext', <String, Object?>{
      'ids': _ids(b.bar),
      'contexts': b.bar.viewItems
          .map((ab.ActionBarViewItem vi) => vi.actionContext).toList(),
      'list': _snapEl(b.bar.actionsList),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('runnerSwap', () {
    final _RecordingRunner r1 = _RecordingRunner('r1');
    final b = _makeBar(ab.IActionBarOptions(actionRunner: r1));
    final List<Object?> fired = <Object?>[];
    b.bar.onDidRun((dynamic e) => fired.add(<Object?>['did', (e as act.IRunEvent).action.id]));
    b.bar.onWillRun((dynamic e) => fired.add(<Object?>['will', (e as act.IRunEvent).action.id]));
    b.bar.onDidCancel((dynamic _) => fired.add(<Object?>['cancel']));
    b.bar.push(_Action('a'));
    _calls.clear();
    r1.fireDid('a');
    r1.fireWill('a');
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(9));
    final _RecordingRunner r2 = _RecordingRunner('r2');
    b.bar.actionRunner = r2;
    _calls.clear();
    r2.fireDid('b');
    _expectCase('runnerSwap', <String, Object?>{'fired': fired, 'calls': List<Object?>.from(_calls)});
  });

  test('getters', () {
    final b = _makeBar();
    final _Action a = _Action('a'), bAction = _Action('b');
    b.bar.push(<act.IAction>[a, bAction]);
    final _El inner = _makeEl('span');
    (b.bar.actionsList.children[0] as ab.ActionBarElement).appendChild(inner);
    final Map<String, Object?> before = <String, Object?>{
      'w': b.bar.getWidth(0), 'h': b.bar.getHeight(0),
    };
    b.bar.actionsList.item(0)!.clientWidth = 42;
    b.bar.actionsList.item(0)!.clientHeight = 9;
    _expectCase('getters', <String, Object?>{
      'byElement': b.bar.getAction(inner)?.id,
      'byIndex': b.bar.getAction(0)?.id,
      'hasA': b.bar.hasAction(a),
      'hasMissing': b.bar.hasAction(_Action('z')),
      'before': before,
      'after': <String, Object?>{'w': b.bar.getWidth(0), 'h': b.bar.getHeight(0)},
      'calls': List<Object?>.from(_calls),
    });
  });

  test('pullClear', () {
    final b = _makeBar();
    b.bar.push(<act.IAction>[_Action('a'), _Action('b'), _Action('c')]);
    b.bar.pull(1);
    final Map<String, Object?> afterPull = <String, Object?>{
      'ids': _ids(b.bar),
      'children': b.bar.actionsList.children.map((dynamic e) => (e as _El).label).toList(),
      'role': b.bar.actionsList.attributes['role'],
      'calls': List<Object?>.from(_calls),
    };
    _calls.clear();
    b.bar.clear();
    _expectCase('pullClear', <String, Object?>{
      'afterPull': afterPull,
      'afterClear': <String, Object?>{
        'ids': _ids(b.bar),
        'children': b.bar.actionsList.children.map((dynamic e) => (e as _El).label).toList(),
        'role': b.bar.actionsList.attributes['role'],
        'list': _snapEl(b.bar.actionsList),
        'calls': List<Object?>.from(_calls),
      },
    });
  });

  test('focusFlow', () {
    final b = _makeBar();
    b.bar.push(<act.IAction>[_Action('a'), _Action('b'), _Action('c')]);
    _calls.clear();
    b.bar.focus();
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(17));
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(15));
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(13));
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(14));
    _expectCase('focusFlow', <String, Object?>{
      'focusedItem': b.bar.focusedItem,
      'calls': List<Object?>.from(_calls),
    });
  });

  test('preventLoop', () {
    final b = _makeBar(const ab.IActionBarOptions(
      preventLoopNavigation: true,
      focusOnlyEnabledItems: true,
    ));
    b.bar.push(<act.IAction>[_Action('a'), _Action('b', enabled: false)]);
    _calls.clear();
    b.bar.focusedItem = 0;
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(17));
    final Map<String, Object?> afterNext = <String, Object?>{
      'focusedItem': b.bar.focusedItem, 'calls': List<Object?>.from(_calls),
    };
    _calls.clear();
    b.bar.focusedItem = 0;
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(15));
    _expectCase('preventLoop', <String, Object?>{
      'afterNext': afterNext,
      'afterPrevious': <String, Object?>{
        'focusedItem': b.bar.focusedItem, 'calls': List<Object?>.from(_calls),
      },
    });
  });

  test('triggerKeys', () {
    final one = _makeBar();
    one.bar.push(_Action('a'));
    one.bar.focus(0);
    _calls.clear();
    one.bar.domNode.fire(EventType.KEY_DOWN, _kbd(3));
    one.bar.domNode.fire(EventType.KEY_UP, _kbd(3));
    final List<Object?> keyUpPath = List<Object?>.from(_calls);
    final two = _makeBar(const ab.IActionBarOptions(
      triggerKeys: ab.ActionTrigger(keyDown: true, keys: <int>[10]),
    ));
    two.bar.push(_Action('b'));
    two.bar.focus(0);
    _calls.clear();
    two.bar.domNode.fire(EventType.KEY_DOWN, _kbd(10));
    two.bar.domNode.fire(EventType.KEY_UP, _kbd(10));
    _expectCase('triggerKeys', <String, Object?>{
      'keyUpPath': keyUpPath,
      'keyDownPath': List<Object?>.from(_calls),
    });
  });

  test('cancelEscape', () {
    final b = _makeBar();
    b.bar.push(_Action('a'));
    int cancels = 0;
    b.bar.onDidCancel((dynamic _) => cancels++);
    _calls.clear();
    b.bar.domNode.fire(EventType.KEY_DOWN, _kbd(9));
    _expectCase('cancelEscape', <String, Object?>{'cancels': cancels, 'calls': List<Object?>.from(_calls)});
  });

  test('setFocusableAria', () {
    final b = _makeBar(const ab.IActionBarOptions(ariaLabel: 'X'));
    b.bar.push(<act.IAction>[_Action('a'), _Action('b')]);
    _calls.clear();
    b.bar.setAriaLabel('Y');
    b.bar.setAriaLabel('');
    b.bar.setFocusable(false);
    b.bar.setFocusable(true);
    _expectCase('setFocusableAria', <String, Object?>{
      'list': _snapEl(b.bar.actionsList),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('blurTracking', () {
    final b = _makeBar();
    b.bar.push(<act.IAction>[_Action('a'), _Action('b')]);
    b.bar.focus(1);
    _activeElement = b.bar.actionsList.item(1);
    _calls.clear();
    final bool focusedBefore = b.bar.isFocused();
    final ab.ActionBarFocusTracker tracker = _trackers.single;
    tracker.fireBlur();
    final Map<String, Object?> ignoredBlur = <String, Object?>{
      'focusedItem': b.bar.focusedItem, 'calls': List<Object?>.from(_calls),
    };
    final _El outside = _makeEl('div');
    outside.label = 'outside';
    _activeElement = outside;
    _calls.clear();
    tracker.fireBlur();
    final Map<String, Object?> afterBlur = <String, Object?>{
      'focusedItem': b.bar.focusedItem,
      'previous': b.bar.previouslyFocusedItem,
      'calls': List<Object?>.from(_calls),
    };
    _calls.clear();
    _activeElement = b.bar.actionsList.item(1);
    tracker.fireFocus();
    _expectCase('blurTracking', <String, Object?>{
      'focusedBefore': focusedBefore,
      'ignoredBlur': ignoredBlur,
      'afterBlur': afterBlur,
      'afterFocus': <String, Object?>{
        'focusedItem': b.bar.focusedItem, 'calls': List<Object?>.from(_calls),
      },
    });
  });

  test('triggerContext', () {
    final one = _makeBar();
    one.bar.push(_Action('a', alt: _Action('alt')));
    one.bar.focus(0);
    _calls.clear();
    one.bar.domNode.fire(EventType.KEY_DOWN, _kbd(3));
    one.bar.domNode.fire(EventType.KEY_UP, _kbd(3));
    final List<Object?> nullContext = List<Object?>.from(_calls);
    final two = _makeBar(
      const ab.IActionBarOptions(context: <String, Object?>{'k': 7}),
    );
    two.bar.push(_Action('b'));
    two.bar.focus(0);
    _calls.clear();
    two.bar.domNode.fire(EventType.KEY_DOWN, _kbd(3));
    two.bar.domNode.fire(EventType.KEY_UP, _kbd(3));
    _expectCase('triggerContext', <String, Object?>{
      'nullContext': nullContext,
      'explicitContext': List<Object?>.from(_calls),
    });
  });

  test('disposeBar', () {
    final b = _makeBar();
    b.bar.push(<act.IAction>[_Action('a'), _Action('b')]);
    _calls.clear();
    b.bar.dispose();
    _expectCase('disposeBar', <String, Object?>{
      'container': _snapEl(b.container),
      'dom': _snapEl(b.bar.domNode),
      'ids': _ids(b.bar),
      'calls': List<Object?>.from(_calls),
    });
  });

  test('prepareActions', () {
    _Action sep() => _Action('vs.actions.separator');
    List<Object?> ids(List<act.IAction> list) =>
        list.map((act.IAction a) => a.id).toList();
    _expectCase('prepareActions', <String, Object?>{
      'empty': ids(ab.prepareActions(<act.IAction>[])),
      'allSeparators': ids(ab.prepareActions(<act.IAction>[sep(), sep()])),
      'cleanup': ids(ab.prepareActions(<act.IAction>[
        sep(), _Action('a'), sep(), sep(), _Action('b'), sep(),
      ])),
      'untouched': ids(ab.prepareActions(<act.IAction>[_Action('a'), _Action('b')])),
    });
  });
}
