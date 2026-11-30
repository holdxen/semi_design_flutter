// 1:1 replay of base/browser/ui/dropdown/dropdown.ts against TS truth produced
// by tool/ts2dart/_batch746_truth.cjs (real TS + fake DOM/services/actions).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/dropdown/dropdown.dart'
    as dd;
import 'package:semi_design_flutter/src/monaco/base/common/key_codes.dart'
    show KeyCode;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch746_truth.json').readAsStringSync())
        as Map<String, Object?>;

final Map<String, Map<String, Object?>> _expected = () {
  final Map<String, Map<String, Object?>> out =
      <String, Map<String, Object?>>{};
  for (final Object? raw in _truth['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    final List<Object?> asserts =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>);
    out[pair[0] as String] =
        jsonDecode((asserts[0] as List<Object?>)[1] as String)
            as Map<String, Object?>;
  }
  return out;
}();

/// Recursive normalization: Dart `num` -> `toDouble()`, sorted JSON maps.
Object? _norm(Object? value) {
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

class _D implements IDisposable {
  const _D();

  @override
  void dispose() {}
}

class _CleanupDisposable implements IDisposable {
  _CleanupDisposable(this.calls);

  final List<Object?> calls;

  @override
  void dispose() => calls.add(<Object?>['cleanupDispose']);
}

class _Hover implements dd.DropdownManagedHover {
  _Hover(this.calls);

  final List<Object?> calls;

  @override
  void show([bool? focus]) => calls.add(<Object?>['hoverShow', focus]);

  @override
  void hide() => calls.add(<Object?>['hoverHide']);

  @override
  void update(Object title, [Object? options]) =>
      calls.add(<Object?>['hoverUpdate', title]);

  @override
  void dispose() => calls.add(<Object?>['hoverDispose']);
}

class _Provider {
  _Provider(this.calls);

  final List<Object?> calls;
  Map<String, Object?>? config;

  void showContextMenu(Object delegate) {
    calls.add(<Object?>['showContextMenu']);
    config = delegate as Map<String, Object?>;
  }
}

final List<Object?> calls = <Object?>[];
final List<bool> vis = <bool>[];

String _labelOf(Object node) {
  if (node is dd.DropdownElement) return node.name;
  return '$node';
}

Object? _eventProp(Object? event, String key) {
  if (event is Map) return event[key];
  return null;
}

Object? _nameOrNull(Object? node) {
  if (node == null) return null;
  return _labelOf(node);
}

Object? _id(Object action) {
  if (action is Map) return action['id'];
  return action;
}

Map<String, Object?> _snap(dd.DropdownElement el) {
  final List<String> classes = el.classList.values.toList()..sort();
  return <String, Object?>{
    'name': el.name,
    'cls': el.className,
    'text': el.textContent,
    'kids': el.children.map((dd.DropdownElement c) => c.name).toList(),
    'listeners': el.listeners.keys.toList(),
    'removed': el.removed,
    'classes': classes,
  };
}

Map<String, Object?> menuCtx([
  Map<String, Object?> overrides = const <String, Object?>{},
]) {
  return <String, Object?>{
    'context': 'ctx',
    'actionViewItemProvider': (Object a, Object o) => 'avi:${_id(a)}',
    'getKeyBinding': (Object a) => 'kb:${_id(a)}',
    'actionRunner': 'runner',
    'anchorAlignment': 1,
  }..addAll(overrides);
}

Object? _animationField(Object? animation) {
  if (animation == null) return null;
  final Map<String, Object?> out = <String, Object?>{
    'className': (animation as dynamic).className as String,
    'duration': (animation as dynamic).duration as int,
  };
  final Object? required = (animation as dynamic).requiredAncestorClasses;
  if (required != null) out['requiredAncestorClasses'] = required;
  return out;
}

Map<String, Object?> _configPayload(_Provider provider, [String aId = 'a']) {
  final Map<String, Object?> cfg = provider.config!;
  final Object action = <String, Object?>{'id': aId};
  final List<String> keys = cfg.keys.toList()..sort();
  return <String, Object?>{
    'cfgKeys': keys,
    'getAnchor': _nameOrNull((cfg['getAnchor'] as Object Function())()),
    'getActions': ((cfg['getActions'] as List<Object> Function())())
        .map(_id)
        .toList(),
    'getActionsContext': (cfg['getActionsContext'] as Object? Function())(),
    'getActionViewItem': _nameOrNull(
      (cfg['getActionViewItem'] as Object? Function(Object, Object))(
          action, 'opts'),
    ),
    'getKeyBinding': _nameOrNull(
      (cfg['getKeyBinding'] as Object? Function(Object))(action),
    ),
    'getMenuClassName': (cfg['getMenuClassName'] as String Function())(),
    'closeAnimation': _animationField(cfg['closeAnimation']),
    'actionRunner': cfg['actionRunner'] == null
        ? null
        : '${cfg['actionRunner']}',
    'anchorAlignment': cfg['anchorAlignment'],
    'domForShadowRoot': _nameOrNull(cfg['domForShadowRoot']),
    'hostAsPopover': cfg['hostAsPopover'],
    'skipTelemetry': cfg['skipTelemetry'],
  };
}

void main() {
  late dd.DropdownElement Function(String) oldCreate;
  late dd.DropdownElement Function(dd.DropdownElement, dd.DropdownElement)
      oldAppend;
  late IDisposable Function(Object, String, void Function(dynamic)) oldListen;
  late void Function(Object, [bool?]) oldStop;
  late bool Function(Object) oldIsMouse;
  late Object Function(Object) oldKeyboard;
  late IDisposable Function(Object) oldGesture;
  late Object Function() oldBaseHover;
  late Object Function(String) oldDefaultHover;
  late dd.DropdownManagedHover Function(Object, Object, Object, [Object?])
      oldSetupHover;

  setUp(() {
    oldCreate = dd.dropdownCreateElement;
    oldAppend = dd.dropdownAppend;
    oldListen = dd.dropdownAddDisposableListener;
    oldStop = dd.dropdownStopPropagation;
    oldIsMouse = dd.dropdownIsMouseEvent;
    oldKeyboard = dd.dropdownNewStandardKeyboardEvent;
    oldGesture = dd.dropdownGestureAddTarget;
    oldBaseHover = dd.dropdownGetBaseLayerHoverDelegate;
    oldDefaultHover = dd.dropdownGetDefaultHoverDelegate;
    oldSetupHover = dd.dropdownSetupManagedHover;

    calls.clear();
    vis.clear();

    dd.dropdownCreateElement = (String selector) {
      calls.add(<Object?>['createElement', selector]);
      return dd.DropdownElement(selector, selector);
    };
    dd.dropdownAppend = (dd.DropdownElement parent, dd.DropdownElement child) {
      parent.appendChild(child);
      calls.add(<Object?>['append', parent.name, child.name]);
      return child;
    };
    dd.dropdownAddDisposableListener = (
      Object node,
      String type,
      void Function(dynamic event) handler,
    ) {
      if (node is dd.DropdownElement) node.addListener(type, handler);
      calls.add(<Object?>['listen', _labelOf(node), type]);
      return const _D();
    };
    dd.dropdownStopPropagation = (Object event, [bool? cancelBubble]) =>
        calls.add(<Object?>['stop', cancelBubble]);
    dd.dropdownIsMouseEvent = (Object event) =>
        _eventProp(event, 'mouse') == true;
    dd.dropdownNewStandardKeyboardEvent = (Object event) =>
        dd.DropdownKeyboardEvent(event);
    dd.dropdownGestureAddTarget = (Object node) {
      calls.add(<Object?>['gestureTarget', _labelOf(node)]);
      return const _D();
    };
    dd.dropdownGetBaseLayerHoverDelegate = () {
      calls.add(<Object?>['baseHoverDelegate']);
      return 'base-hover-delegate';
    };
    dd.dropdownGetDefaultHoverDelegate = (String placement) {
      calls.add(<Object?>['defaultHoverDelegate', placement]);
      return 'mouse-hover-delegate';
    };
    dd.dropdownSetupManagedHover = (
      Object baseDelegate,
      Object element,
      Object title, [
      Object? hoverDelegate,
    ]) {
      calls.add(<Object?>[
        'setupHover',
        hoverDelegate,
        _labelOf(element),
        title,
      ]);
      return _Hover(calls);
    };
  });

  tearDown(() {
    dd.dropdownCreateElement = oldCreate;
    dd.dropdownAppend = oldAppend;
    dd.dropdownAddDisposableListener = oldListen;
    dd.dropdownStopPropagation = oldStop;
    dd.dropdownIsMouseEvent = oldIsMouse;
    dd.dropdownNewStandardKeyboardEvent = oldKeyboard;
    dd.dropdownGestureAddTarget = oldGesture;
    dd.dropdownGetBaseLayerHoverDelegate = oldBaseHover;
    dd.dropdownGetDefaultHoverDelegate = oldDefaultHover;
    dd.dropdownSetupManagedHover = oldSetupHover;
  });

  dd.DropdownElement container([String name = 'container']) =>
      dd.DropdownElement(name);

  test('baseConstructor', () {
    final dd.DropdownElement c = container();
    final dd.BaseDropdown d = dd.BaseDropdown(c, const dd.IBaseDropdownOptions(label: 'Hello'));
    _expectCase('baseConstructor', <String, Object?>{
      'calls': calls,
      'container': _snap(c),
      'element': _snap(d.element),
      'label': _snap(d.label!),
      'visible': d.isVisible(),
    });
  });

  test('customRenderer', () {
    final dd.DropdownElement c = container();
    final dd.BaseDropdown d = dd.BaseDropdown(
      c,
      dd.IBaseDropdownOptions(
        label: 'ignored',
        labelRenderer: (Object el) {
          calls.add(<Object?>['renderLabel', _labelOf(el), (el as dd.DropdownElement).textContent]);
          return _CleanupDisposable(calls);
        },
      ),
    );
    final List<Object?> before = List<Object?>.from(calls);
    final dd.DropdownElement label = d.label!;
    d.dispose();
    _expectCase('customRenderer', <String, Object?>{
      'calls': calls,
      'before': before,
      'label': _snap(label),
    });
  });

  test('elementEventsStopped', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    calls.clear();
    d.element.fire('click', <String, Object?>{});
    d.element.fire('mousedown', <String, Object?>{});
    d.element.fire('-monaco-gesturetap', <String, Object?>{});
    _expectCase('elementEventsStopped', <String, Object?>{'calls': calls});
  });

  test('labelToggle', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    calls.clear();
    d.label!.fire('mousedown', <String, Object?>{'mouse': true, 'button': 0});
    d.label!.fire('mousedown', <String, Object?>{'mouse': true, 'button': 0});
    d.label!.fire('-monaco-gesturetap', <String, Object?>{'mouse': false});
    _expectCase('labelToggle', <String, Object?>{
      'vis': vis,
      'visible': d.isVisible(),
      'calls': calls,
    });
  });

  test('disabledLabelToggle', () {
    final dd.BaseDropdown d = dd.BaseDropdown(
      container(),
      dd.IBaseDropdownOptions(label: 'x', isEnabled: () => false),
    );
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    d.label!.fire('mousedown', <String, Object?>{'mouse': true, 'button': 0});
    d.show();
    _expectCase('disabledLabelToggle', <String, Object?>{
      'vis': vis,
      'visible': d.isVisible(),
      'calls': calls,
    });
  });

  test('rightClickIgnored', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    d.label!.fire('mousedown', <String, Object?>{'mouse': true, 'button': 2});
    final bool afterRight = d.isVisible();
    d.label!.fire('mousedown', <String, Object?>{'mouse': true, 'button': 0});
    _expectCase('rightClickIgnored', <String, Object?>{
      'afterRight': afterRight,
      'vis': vis,
      'visible': d.isVisible(),
      'calls': calls,
    });
  });

  test('keyboardToggle', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    calls.clear();
    d.label!.fire('keydown', <String, Object?>{'keybinding': KeyCode.Enter});
    d.label!.fire('keydown', <String, Object?>{'keybinding': KeyCode.Space});
    d.label!.fire('keydown', <String, Object?>{'keybinding': 99});
    d.label!.fire('keydown', <String, Object?>{'keybinding': KeyCode.Enter});
    _expectCase('keyboardToggle', <String, Object?>{
      'vis': vis,
      'visible': d.isVisible(),
      'calls': calls,
    });
  });

  test('tooltip', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    calls.clear();
    d.tooltip = 'first';
    d.tooltip = 'second';
    d.tooltip = '';
    _expectCase('tooltip', <String, Object?>{'calls': calls});
  });

  test('visibilityAndDispose', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    d.show();
    d.show();
    d.hide();
    d.hide();
    final dd.DropdownElement label = d.label!;
    d.dispose();
    _expectCase('visibilityAndDispose', <String, Object?>{
      'vis': vis,
      'visible': d.isVisible(),
      'labelRemoved': label.removed,
      'calls': calls,
    });
  });

  test('onEventHides', () {
    final dd.BaseDropdown d =
        dd.BaseDropdown(container(), const dd.IBaseDropdownOptions(label: 'x'));
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    d.show();
    d.onEvent(<String, Object?>{}, d.element);
    _expectCase('onEventHides', <String, Object?>{
      'vis': vis,
      'visible': d.isVisible(),
      'calls': calls,
    });
  });

  test('isActionProvider', () {
    final List<Object?> results = <Object?>[
      dd.isActionProvider(null),
      dd.isActionProvider(<Object?>[]),
      dd.isActionProvider(<String, Object?>{}),
      dd.isActionProvider(<String, Object?>{'getActions': 1}),
      dd.isActionProvider(<String, Object?>{
        'getActions': () => <Object>[],
      }),
      dd.isActionProvider(() {}),
    ];
    _expectCase('isActionProvider', <String, Object?>{'results': results});
  });

  test('menuShowEnabled', () {
    final _Provider p = _Provider(calls);
    final dd.DropdownMenu d = dd.DropdownMenu(
      container(),
      dd.IDropdownMenuOptions(
        label: 'Menu',
        actions: <Object>[
          <String, Object?>{'id': 'a'},
          <String, Object?>{'id': 'b'},
        ],
        contextMenuProvider: p,
        menuClassName: 'foo  bar',
      ),
    );
    d.menuOptions = menuCtx();
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    calls.clear();
    d.show();
    final List<String> classesAfterShow = d.element.classList.values.toList()
      ..sort();
    final Map<String, Object?> config = _configPayload(p, 'a');
    final List<bool> visBeforeHide = List<bool>.from(vis);
    (p.config!['onHide'] as void Function())();
    _expectCase('menuShowEnabled', <String, Object?>{
      'calls': calls,
      'vis': visBeforeHide,
      'classesAfterShow': classesAfterShow,
      'config': config,
      'visAfterOnHide': vis,
      'classesAfterOnHide': d.element.classList.values.toList()..sort(),
      'visibleAfterOnHide': d.isVisible(),
    });
  });

  test('menuShowDisabled', () {
    final _Provider p = _Provider(calls);
    final dd.DropdownMenu d = dd.DropdownMenu(
      container(),
      dd.IDropdownMenuOptions(
        label: 'Menu',
        actions: <Object>[<String, Object?>{'id': 'a'}],
        contextMenuProvider: p,
        isEnabled: () => false,
      ),
    );
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    calls.clear();
    d.show();
    _expectCase('menuShowDisabled', <String, Object?>{
      'vis': vis,
      'calls': calls,
      'classes': d.element.classList.values.toList()..sort(),
    });
  });

  test('menuClassNameNormalization', () {
    final List<Object?> results = <Object?>[];
    for (final String? name in <String?>[
      null,
      '',
      'a  b',
      'a context-view-menu-motion b',
    ]) {
      final _Provider p = _Provider(calls);
      final dd.DropdownMenu d = dd.DropdownMenu(
        container(),
        dd.IDropdownMenuOptions(
          label: 'm',
          contextMenuProvider: p,
          menuClassName: name,
        ),
      );
      d.show();
      results.add((p.config!['getMenuClassName'] as String Function())());
    }
    _expectCase('menuClassNameNormalization', <String, Object?>{
      'results': results,
      'calls': calls.where((Object? c) => c is List<Object?> && c.isNotEmpty && c[0] == 'showContextMenu').length,
    });
  });

  test('menuActionProvider', () {
    final _Provider p = _Provider(calls);
    final dd.DropdownMenu d = dd.DropdownMenu(
      container(),
      dd.IDropdownMenuOptions(
        label: 'm',
        actions: <Object>[<String, Object?>{'id': 'ignored'}],
        actionProvider: _Actions(),
        contextMenuProvider: p,
      ),
    );
    calls.clear();
    d.show();
    _expectCase('menuActionProvider', <String, Object?>{
      'actions': ((p.config!['getActions'] as List<Object> Function())())
          .map(_id)
          .toList(),
      'calls': calls,
    });
  });

  test('menuPopoverFlags', () {
    final List<Object?> results = <Object?>[];
    for (final List<bool> flags in <List<bool>>[
      <bool>[false, false],
      <bool>[true, false],
      <bool>[false, true],
      <bool>[true, true],
    ]) {
      final _Provider p = _Provider(calls);
      final dd.DropdownMenu d = dd.DropdownMenu(
        container(),
        dd.IDropdownMenuOptions(
          label: 'm',
          contextMenuProvider: p,
          menuAsChild: flags[0],
          menuAsPopover: flags[1],
        ),
      );
      d.show();
      results.add(<String, Object?>{
        'domForShadowRoot': _nameOrNull(p.config!['domForShadowRoot']),
        'hostAsPopover': p.config!['hostAsPopover'],
      });
    }
    _expectCase('menuPopoverFlags', <String, Object?>{'results': results});
  });

  test('menuHideKeepsActive', () {
    final _Provider p = _Provider(calls);
    final dd.DropdownMenu d = dd.DropdownMenu(
      container(),
      dd.IDropdownMenuOptions(label: 'm', contextMenuProvider: p),
    );
    d.onDidChangeVisibility((dynamic v) => vis.add(v as bool));
    d.show();
    calls.clear();
    d.hide();
    final List<String> classesAfterHide = d.element.classList.values.toList()
      ..sort();
    (p.config!['onHide'] as void Function())();
    _expectCase('menuHideKeepsActive', <String, Object?>{
      'vis': vis,
      'classesAfterHide': classesAfterHide,
      'classesAfterOnHide': d.element.classList.values.toList()..sort(),
      'calls': calls,
    });
  });
}

class _Actions implements dd.IActionProvider {
  @override
  List<Object> getActions() => <Object>[
        <String, Object?>{'id': 'x'},
        <String, Object?>{'id': 'y'},
      ];
}
