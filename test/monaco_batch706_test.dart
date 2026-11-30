// 1:1 replay of contextMenuHandler.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/platform/contextview/browser/context_menu_handler.dart'
    as ch;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch706_truth.json').readAsStringSync())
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

class _Element extends ch.ContextMenuElement {
  _Element(String className, this.calls) : super(className);
  final List<Object?> calls;
  @override
  void remove() {
    super.remove();
    calls.add('remove,$className');
  }
}

class _Action {
  _Action(this.id);
  final String id;
}

class _Delegate {
  _Delegate(this.actions);
  final List<Object> actions;
  List<Object> getActions() => actions;
  Object getAnchor() => <String, Object?>{'x': 1, 'y': 2};
  Object? get domForShadowRoot => null;
  bool? get useWindowContainerForShadowRoot => false;
  onHide(bool cancelled) => calls.add('delegate.onHide,$cancelled');
  static List<Object?> calls = <Object?>[];
  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

class _Menu implements ch.ContextMenuMenu {
  _Menu(this.actions, this.calls);
  final List<Object> actions;
  final List<Object?> calls;
  @override
  void onDidCancel(void Function() cb) {}
  @override
  void onDidBlur(void Function() cb) {}
  @override
  int indexOfAction(Object action) => actions.indexOf(action);
  @override
  void focus(int index) => calls.add('menu.focus,$index');
  @override
  void dispose() => calls.add('menu.dispose');
}

class _Runner implements ch.ContextMenuActionRunner {
  @override
  void onWillRun(void Function(Object e) cb, Object? thisArg, Object? store) {}
  @override
  void onDidRun(void Function(Object e) cb, Object? thisArg, Object? store) {}
}

class _Service {
  _Service(this.calls);
  final List<Object?> calls;
  Map<String, Object?>? shown;
  void showContextView(Map<String, Object?> options, Object? shadow,
      bool useShadowRoot, bool useWindowContainer) {
    shown = options;
    calls.add('showContextView,${shadow != null},$useShadowRoot,$useWindowContainer');
    final ch.ContextMenuElement container =
        ch.ContextMenuElement('container');
    (options['render'] as Function)(container, <String, Object?>{'domPosition': 'popover'});
    (options['focus'] as Function)();
  }
  void hideContextView(bool cancel) {
    calls.add('hideContextView,$cancel');
    (shown?['onHide'] as Function?)?.call(cancel);
  }
}

class _Telemetry {
  _Telemetry(this.calls);
  final List<Object?> calls;
  void publicLog2(String id, Map<String, Object?> data) =>
      calls.add('telemetry,$id,${jsonEncode(data)}');
}

class _Notifications {
  _Notifications(this.calls);
  final List<Object?> calls;
  void error(Object e) => calls.add('notification,$e');
}

class _Keybindings {
  Object lookupKeybinding(String id) => 'key:$id';
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late _Service contextViewService;
  late ch.ContextMenuElement active;
  setUp(() {
    calls = <Object?>[];
    _Delegate.calls = calls;
    contextViewService = _Service(calls);
    active = ch.ContextMenuElement('active');
    ch.contextMenuCreateElement = (String selector) => _Element(selector, calls);
    ch.contextMenuAddListener = (Object node, String type, void Function(dynamic) h) {
      calls.add('listen,${(node as dynamic).className},$type');
      return Object();
    };
    ch.contextMenuGetActiveElement = () => active;
    ch.contextMenuGetWindow = (ch.ContextMenuElement element) =>
        ch.ContextMenuElement('window');
    ch.contextMenuIsAncestor =
        (ch.ContextMenuElement ancestor, ch.ContextMenuElement node) => false;
    ch.contextMenuIsHTMLElement = (Object? value) => value is ch.ContextMenuElement;
    ch.contextMenuGetAutoSelectItem = (Object d, List<Object> a) => 1;
    ch.contextMenuIsPopoverDOMPosition = (Object p) => p == 'popover';
    ch.contextMenuGetMenuActionGroupTitle = (Object g) => g;
    ch.createContextMenuActionRunner = () => _Runner();
    ch.createContextMenuMenu = (container, actions, options, styles) {
      calls.add('menu,${actions.length},$styles');
      return _Menu(actions, calls);
    };
  });

  ch.ContextMenuHandler mk() => ch.ContextMenuHandler(
        contextViewService,
        _Telemetry(calls),
        _Notifications(calls),
        _Keybindings(),
      );

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('empty actions', () {
    final ch.ContextMenuHandler h = mk();
    expect(
      <Object?>[
        <Object?>['val', h.showContextMenu(_Delegate(<Object>[])).toString()],
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['empty actions']),
    );
  });

  test('show menu', () {
    final ch.ContextMenuHandler h = mk();
    final List<Object> actions = <Object>[_Action('a'), _Action('b')];
    expect(
      <Object?>[
        <Object?>['val', h.showContextMenu(_Delegate(actions)).toString()],
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['val', (contextViewService.shown != null).toString()],
      ],
      equals(expected['show menu']),
    );
  });

  test('blockMouse false', () {
    final ch.ContextMenuHandler h = mk()
      ..configure(ch.ContextMenuHandlerOptions(blockMouse: false));
    h.showContextMenu(_Delegate(<Object>[_Action('a'), _Action('b')]));
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings().where((Object? s) =>
            s.toString().startsWith('showContextView') ||
            s.toString().startsWith('menu,')).toList())],
        <Object?>['val', (contextViewService.shown != null).toString()],
      ],
      equals(expected['blockMouse false']),
    );
  });

  test('action telemetry and errors', () {
    final ch.ContextMenuHandler h = mk();
    h.showContextMenu(_Delegate(<Object>[_Action('a'), _Action('b')]));
    (contextViewService.shown!['render'] as Function)(
        ch.ContextMenuElement('c3'), <String, Object?>{});
    calls.clear();
    h.onActionRun(<Object?, Object?>{'action': _Action('x')}, true);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['action telemetry and errors']![0]),
    );
    calls.clear();
    h.onDidActionRun(<String, Object?>{'error': 'boom'});
    h.onDidActionRun(<String, Object?>{'error': 'cancel'});
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['action telemetry and errors']![1]),
    );
  });

  test('onHide restores focus', () {
    final ch.ContextMenuHandler h = mk();
    h.showContextMenu(_Delegate(<Object>[_Action('a'), _Action('b')]));
    calls.clear();
    (contextViewService.shown!['onHide'] as Function?)?.call(true);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['onHide restores focus']),
    );
  });
}
