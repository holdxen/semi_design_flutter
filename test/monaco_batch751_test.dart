// 1:1 replay of base/browser/ui/dropdown/dropdownActionViewItem.ts (275 lines)
// against truth produced by tool/ts2dart/_batch751_truth.cjs (real TS + fake
// DOM / services / action / base-view-item / dropdown-menu modules).
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/actionbar/action_view_items.dart'
    as base;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/dropdown/dropdown.dart'
    show IActionProvider, IDropdownMenuOptions, ILabelRenderer;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/dropdown/dropdown_action_view_item.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/base/common/actions.dart'
    show Action, IAction, IActionRunner, IRunEvent;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch751_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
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

String? _marker(Object? o) {
  if (o == null) return null;
  if (o is Map) {
    final Object? v = o['name'];
    return v is String ? v : null;
  }
  try {
    final Object? v = (o as dynamic).name;
    return v is String ? v : null;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Recorded fakes
// ---------------------------------------------------------------------------

class _State {
  final Map<String, base.ActionViewItemElement> elements =
      <String, base.ActionViewItemElement>{};
  final Map<Object, String> ids = HashMap<Object, String>.identity();
  final List<Object> items = <Object>[];
  int nextId = 1;

  final List<Object?> creates = <Object?>[];
  final List<Object?> appends = <Object?>[];
  final List<Object?> listeners = <Object?>[];
  final List<Object?> gestures = <Object?>[];
  final List<Object?> defaultDelegates = <Object?>[];
  final List<Object?> hovers = <Object?>[];
  final List<Object?> hoverUpdates = <Object?>[];
  final List<Object?> localizes = <Object?>[];
  final List<Object?> asClassNameArrays = <Object?>[];
  final List<Object?> actionCreates = <Object?>[];
  final List<Object?> actionSets = <Object?>[];
  int runnerCreates = 0;
  final List<Object?> dropdownCreates = <Object?>[];
  final List<Object?> menuOptionSets = <Object?>[];
  final List<Object?> visibilityEvents = <Object?>[];
  final List<Object?> dropdownShows = <Object?>[];
  int dropdownHides = 0;
  final List<Object?> getActionsCalls = <Object?>[];
  final List<_KeyRec> keyEvents = <_KeyRec>[];
  final List<Object?> anchorAlignments = <Object?>[];
  final Map<Object, String> ariaLabels = HashMap<Object, String>.identity();

  String idOf(Object? o) => o == null ? '' : (ids[o] ?? '');

  Map<String, Object?> describeElement(String id, base.ActionViewItemElement e) {
    final Map<String, Object?> attrs = <String, Object?>{};
    e.attributes.forEach((String k, String v) => attrs[k] = v);
    final List<String> keys = e.listeners.keys.toList()..sort();
    final Map<String, Object?> listeners = <String, Object?>{};
    for (final String k in keys) {
      listeners[k] = e.listeners[k]!.length;
    }
    return <String, Object?>{
      'id': id,
      'kind': e.tag.startsWith('h:')
          ? 'h'
          : (e.tag.startsWith('container:') ? 'container' : 'dollar'),
      'tag': e.tag.replaceFirst(RegExp(r'^(?:h|container|dollar):'), ''),
      'classes': e.classList.values.toList(),
      'attrs': attrs,
      'ariaLabel': ariaLabels[e] ?? '',
      'tabIndex': e.tabIndex,
      'focusCalls': e.focusCalls,
      'blurCalls': e.blurCalls,
      'children': e.children.map((base.ActionViewItemElement c) => idOf(c)).toList(),
      'listeners': listeners,
      'textContent': e.textContent,
      'removed': e.removed,
    };
  }

  Map<String, Object?> snapshot() {
    final Map<String, Object?> separator = <String, Object?>{
      'separatorId': null,
    };
    for (final MapEntry<String, base.ActionViewItemElement> entry in elements.entries) {
      if (entry.value.classList.contains('action-dropdown-item-separator')) {
        separator['separatorId'] = entry.key;
        separator['separatorProminent'] =
            entry.value.classList.contains('prominent');
      }
    }
    return <String, Object?>{
      'elements': elements.entries
          .map((MapEntry<String, base.ActionViewItemElement> e) =>
              describeElement(e.key, e.value))
          .toList(),
      'creates': creates,
      'appends': appends,
      'listeners': listeners,
      'gestures': gestures,
      'defaultDelegates': defaultDelegates,
      'hovers': hovers,
      'hoverUpdates': hoverUpdates,
      'localizes': localizes,
      'asClassNameArrays': asClassNameArrays,
      'actionCreates': actionCreates,
      'actionSets': actionSets,
      'dropdownCreates': dropdownCreates,
      'menuOptionSets': menuOptionSets,
      'visibilityEvents': visibilityEvents,
      'dropdownShows': dropdownShows,
      'dropdownHides': dropdownHides,
      'getActionsCalls': getActionsCalls,
      'keyEvents': keyEvents.map((_KeyRec r) => r.toJson()).toList(),
      'anchorAlignments': anchorAlignments,
      'state': separator,
    };
  }
}

class _KeyRec {
  _KeyRec(this.key);

  final int key;
  final List<Object?> equalsCalls = <Object?>[];
  bool preventedDefault = false;
  bool stoppedPropagation = false;

  Map<String, Object?> toJson() => <String, Object?>{
        'key': key,
        'equalsCalls': equalsCalls,
        'preventedDefault': preventedDefault,
        'stoppedPropagation': stoppedPropagation,
      };
}

class _FakeKeyEvent implements target.DropdownActionViewItemKeyboardEvent {
  _FakeKeyEvent(this.state, this.key, this.raw) {
    _rec = _KeyRec(key);
    state.keyEvents.add(_rec);
  }

  final _State state;
  final int key;
  final Object raw;
  late _KeyRec _rec;

  @override
  bool equals(int keybinding) {
    _rec.equalsCalls.add(keybinding);
    return keybinding == key;
  }

  @override
  void preventDefault() {
    _rec.preventedDefault = true;
  }

  @override
  void stopPropagation() {
    _rec.stoppedPropagation = true;
  }
}

class _Hover implements base.ActionViewItemManagedHover {
  _Hover(this.state);

  final _State state;

  void update(Object title, [Object? options]) => state.hoverUpdates.add(title);
  void hide() {}

  @override
  void dispose() {}
}

class _Runner implements IActionRunner {
  _Runner([this.name = 'runner']);

  final String name;
  final Emitter<IRunEvent> _onDidRun = Emitter<IRunEvent>();
  final Emitter<IRunEvent> _onWillRun = Emitter<IRunEvent>();

  @override
  Event<IRunEvent> get onDidRun => _onDidRun.event;

  @override
  Event<IRunEvent> get onWillRun => _onWillRun.event;

  @override
  Object? run(IAction action, [Object? context]) => null;

  @override
  void dispose() {
    _onDidRun.dispose();
    _onWillRun.dispose();
  }
}

class _RecordedAction extends Action {
  _RecordedAction(this.state, super.id, [super.label = '', super.cssClass = '', super.enabled = true]);

  final _State state;

  @override
  set enabled(bool value) {
    if (super.enabled != value) state.actionSets.add(<Object?>[id, value]);
    super.enabled = value;
  }
}

class _Provider implements IActionProvider {
  _Provider(this.state, this.ids);

  final _State state;
  final List<String> ids;

  @override
  List<Object> getActions() {
    final List<Object> actions = <Object>[
      for (final String id in ids) _action(state, id),
    ];
    state.getActionsCalls.add(actions.map((Object a) => (a as IAction).id).toList());
    return actions;
  }
}

class _FakeDropdown {
  _FakeDropdown(this.state, this.container, this.options);

  final _State state;
  final base.ActionViewItemElement container;
  final Object options;
  final Emitter<bool> _emitter = Emitter<bool>();

  Object? _menuOptions;
  bool? visible;

  Event<bool> get onDidChangeVisibility => _emitter.event;

  Object? get menuOptions => _menuOptions;
  set menuOptions(Object? value) {
    _menuOptions = value;
    state.menuOptionSets.add(_normMenuOptions(value, state));
  }

  void show() {
    final bool enabled =
        (options as IDropdownMenuOptions).isEnabled?.call() != false;
    state.dropdownShows.add(enabled);
    if (enabled && visible != true) {
      visible = true;
      _emitter.fire(true);
    }
  }

  void hide() {
    if (visible == true) {
      visible = false;
      state.dropdownHides++;
      _emitter.fire(false);
    }
  }

  void fireVisible(bool value) => _emitter.fire(value);

  void dispose() {}
}

// ---------------------------------------------------------------------------
// Normalizers (mirror the truth harness exactly).
// ---------------------------------------------------------------------------

Object? _normContext(Object? c, _State s) {
  if (c is String) return c;
  if (c is target.DropdownMenuActionViewItem ||
      c is target.ActionWithDropdownActionViewItem ||
      s.items.any((Object item) => identical(item, c))) {
    return '<item>';
  }
  return _marker(c);
}

Map<String, Object?>? _normMenuOptions(Object? o, _State s) {
  if (o == null) return null;
  final Map<String, Object?> m = o as Map<String, Object?>;
  final Map<String, Object?> out = <String, Object?>{};
  final Object? avip = m['actionViewItemProvider'];
  out['actionViewItemProvider'] = avip == null
      ? null
      : (avip is Function ? 'fn' : _marker(avip));
  out['actionRunner'] = _marker(m['actionRunner']);
  out['getKeyBinding'] = m['getKeyBinding'] is Function ? 'fn' : null;
  out['context'] = _normContext(m['context'], s);
  if (m.containsKey('anchorAlignment')) {
    final Object? alignment = m['anchorAlignment'];
    if (alignment is int Function()) {
      final int value = alignment();
      out['anchorAlignment'] = value;
    } else {
      out['anchorAlignment'] = alignment;
    }
  }
  return out;
}

Map<String, Object?> _normDropdownOptions(Object o) {
  final IDropdownMenuOptions options = o as IDropdownMenuOptions;
  return <String, Object?>{
    'contextMenuProvider': _marker(options.contextMenuProvider),
    'labelRenderer': options.labelRenderer != null ? 'fn' : null,
    'isEnabled': options.isEnabled != null ? 'fn' : null,
    'menuAsChild': options.menuAsChild,
    'menuAsPopover': options.menuAsPopover,
    'actions': options.actions
        ?.map((Object a) => (a as IAction).id)
        .toList(),
    'actionProvider': options.actionProvider != null ? 'fn' : null,
    'menuClassName': options.menuClassName,
    'closeAnimation': _marker(options.closeAnimation),
    'getAnchor': options.getAnchor != null ? 'fn' : null,
    'skipTelemetry': options.skipTelemetry,
  };
}

// ---------------------------------------------------------------------------
// Hooks (reset for every case).
// ---------------------------------------------------------------------------

base.ActionViewItemElement _makeElement(
  _State s,
  String kind,
  String tag, [
  List<String> classes = const <String>[],
]) {
  final String id = 'e${s.nextId++}';
  final base.ActionViewItemElement e =
      base.ActionViewItemElement('$kind:$tag');
  e.classList.addAll(classes);
  s.elements[id] = e;
  s.ids[e] = id;
  s.creates.add(<Object?>[id, kind, tag]);
  return e;
}

_RecordedAction _action(
  _State s,
  String id, {
  String? label,
  bool enabled = true,
  String? tooltip,
}) {
  final String resolvedLabel = label ?? id;
  final _RecordedAction a = _RecordedAction(s, id, resolvedLabel, '', enabled);
  s.actionCreates.add(<Object?>[id, resolvedLabel, null, enabled]);
  if (tooltip != null) a.tooltip = tooltip;
  return a;
}

void _installHooks(_State s) {
  base.actionViewItemsIsFirefox = () => false;
  base.actionViewItemsIsMacintosh = () => false;
  base.actionViewItemsCreateElement = (String tag) =>
      _makeElement(s, 'dollar', tag);
  base.actionViewItemsAddDisposableListener = (
    Object node,
    String type,
    void Function(dynamic event) handler,
  ) {
    if (node is base.ActionViewItemElement) node.addListener(type, handler);
    s.listeners.add(<Object?>[s.idOf(node), type]);
    return Disposable.none;
  };
  base.actionViewItemsGestureAddTarget = (Object node) {
    s.gestures.add(s.idOf(node));
    return Disposable.none;
  };
  base.actionViewItemsGetDefaultHoverDelegate = (String placement) {
    s.defaultDelegates.add(placement);
    return <String, Object?>{'name': 'default:$placement'};
  };
  base.actionViewItemsSetupManagedHover = (
    Object delegate,
    Object element,
    Object title, [
    Object? options,
  ]) {
    s.hovers.add(<Object?>[_marker(delegate), s.idOf(element), title]);
    return _Hover(s);
  };
  base.actionViewItemsCreateActionRunner = () {
    s.runnerCreates++;
    return _Runner();
  };

  target.dropdownActionViewItemCreateElement = (String selector) {
    final RegExpMatch? match = RegExp(
      r'^([a-zA-Z0-9]+)?((?:\.[\w~-]+)*)$',
    ).firstMatch(selector);
    final String tag = match?.group(1) ?? 'div';
    final List<String> classes = (match?.group(2) ?? '')
        .split('.')
        .where((String c) => c.isNotEmpty)
        .toList();
    return _makeElement(s, 'dollar', tag, classes);
  };
  target.dropdownActionViewItemAppend = (
    base.ActionViewItemElement parent,
    Object child,
  ) {
    parent.appendChild(child as base.ActionViewItemElement);
    s.appends.add(<Object?>[s.idOf(parent), s.idOf(child)]);
    return child;
  };
  target.dropdownActionViewItemH = (
    String tag,
    Object? attributesOrChildren, [
    List<Object>? children,
  ]) {
    final RegExpMatch? match = RegExp(
      r'^(?<tag>[\w-]+)?(?:#(?<id>[\w-]+))?(?<class>(?:\.[\w-]+)*)$',
    ).firstMatch(tag);
    final List<String> classes = (match?.namedGroup('class') ?? '')
        .split('.')
        .where((String c) => c.isNotEmpty)
        .toList();
    final base.ActionViewItemElement el =
        _makeElement(s, 'h', match?.namedGroup('tag') ?? 'div', classes);
    if (attributesOrChildren is List) {
      for (final Object child in attributesOrChildren) {
        if (child is base.ActionViewItemElement) el.appendChild(child);
      }
    }
    if (children != null) {
      for (final Object child in children) {
        if (child is base.ActionViewItemElement) el.appendChild(child);
      }
    }
    return <String, base.ActionViewItemElement>{'root': el};
  };
  target.dropdownActionViewItemAddDisposableListener = (
    Object node,
    String type,
    void Function(dynamic event) handler,
  ) {
    if (node is base.ActionViewItemElement) node.addListener(type, handler);
    s.listeners.add(<Object?>[s.idOf(node), type]);
    return Disposable.none;
  };
  target.dropdownActionViewItemGetDefaultHoverDelegate = (String placement) {
    s.defaultDelegates.add(placement);
    return <String, Object?>{'name': 'default:$placement'};
  };
  target.dropdownActionViewItemGetBaseLayerHoverDelegate = () =>
      <String, Object?>{'name': 'base'};
  target.dropdownActionViewItemSetupManagedHover = (
    Object delegate,
    Object element,
    Object title, [
    Object? options,
  ]) {
    s.hovers.add(<Object?>[_marker(delegate), s.idOf(element), title]);
    return _Hover(s);
  };
  target.dropdownActionViewItemLocalize = (
    Object data,
    String message, [
    List<Object?> args = const <Object?>[],
  ]) {
    final Object? key = data is Map ? data['key'] : null;
    s.localizes.add(<Object?>[key, message, args]);
    return '$message!';
  };
  target.dropdownActionViewItemAsClassNameArray = (Object icon) {
    final String? name = _marker(icon);
    s.asClassNameArrays.add(name);
    return <String>['codicon', 'codicon-$name'];
  };
  target.dropdownActionViewItemCodiconDropDownButton =
      () => <String, Object?>{'name': 'drop-down-button'};
  target.dropdownActionViewItemCreateAction = (
    String id,
    String label,
    Object? cssClass,
    bool enabled,
  ) {
    final _RecordedAction a = _RecordedAction(s, id, label, '', enabled);
    s.actionCreates.add(<Object?>[id, label, cssClass, enabled]);
    return a;
  };
  target.dropdownActionViewItemCreateDropdownMenu = (
    Object container,
    Object options,
  ) {
    s.dropdownCreates.add(<Object?>[
      s.idOf(container),
      _normDropdownOptions(options),
    ]);
    final _FakeDropdown menu =
        _FakeDropdown(s, container as base.ActionViewItemElement, options);
    final ILabelRenderer? labelRenderer =
        (options as IDropdownMenuOptions).labelRenderer;
    if (labelRenderer != null) {
      labelRenderer(container)?.dispose();
    }
    return menu;
  };
  target.dropdownActionViewItemNewStandardKeyboardEvent = (Object event) {
    final int key = (event as Map)['keybinding'] as int;
    return _FakeKeyEvent(s, key, event);
  };
  target.dropdownActionViewItemSetAriaLabel = (
    Object element,
    String value,
  ) =>
      s.ariaLabels[element] = value;
}

// ---------------------------------------------------------------------------
// Case fixtures
// ---------------------------------------------------------------------------

target.IDropdownMenuActionViewItemOptions _itemOptions([
  Map<String, Object?> source = const <String, Object?>{},
]) {
  return target.IDropdownMenuActionViewItemOptions(
    actionViewItemProvider: source['actionViewItemProvider'] as target.IActionViewItemProvider?,
    keybindingProvider: source['keybindingProvider'] as target.IKeybindingProvider?,
    actionRunner: source['actionRunner'] as IActionRunner?,
    classNames: source['classNames'],
    menuClassName: source['menuClassName'] as String?,
    closeAnimation: source['closeAnimation'],
    getAnchor: source['getAnchor'] as Object Function()?,
    anchorAlignmentProvider:
        source['anchorAlignmentProvider'] as target.IAnchorAlignmentProvider?,
    menuAsChild: source['menuAsChild'] as bool?,
    menuAsPopover: source['menuAsPopover'] as bool?,
    skipTelemetry: source['skipTelemetry'] as bool?,
  );
}

target.DropdownMenuActionViewItem _makeItem(
  _State s, {
  IAction? action,
  Object? actions,
  Object? provider,
  Map<String, Object?> options = const <String, Object?>{},
}) {
  final IAction a = action ?? _action(s, 'a');
  final Object menuActions = actions ?? <IAction>[
    _action(s, 'x'),
    _action(s, 'y'),
  ];
  final target.DropdownMenuActionViewItem item =
      target.DropdownMenuActionViewItem(
    a,
    provider ?? menuActions,
    const <String, Object?>{'name': 'ctxMenu'},
    _itemOptions(options),
  );
  s.items.add(item);
  return item;
}

base.ActionViewItemElement _container(_State s) =>
    _makeElement(s, 'container', 'div');

void _observeVisibility(_State s, target.DropdownMenuActionViewItem item) {
  item.onDidChangeVisibility((bool v) => s.visibilityEvents.add(v));
}

Map<String, Object?> _snapshot(_State s, dynamic item) {
  final Map<String, Object?> result = s.snapshot();
  final Object? dm = item is target.DropdownMenuActionViewItem
      ? item.dropdownMenu
      : null;
  final dynamic inner = item is target.ActionWithDropdownActionViewItem
      ? item.dropdownMenuActionViewItem
      : null;
  final Map<String, Object?> state = result['state']! as Map<String, Object?>;
  state.addAll(<String, Object?>{
    'actionItemId': item is target.DropdownMenuActionViewItem &&
            item.actionItem != null
        ? s.idOf(item.actionItem)
        : null,
    'elementId': item.element == null ? null : s.idOf(item.element),
    'outerEnabled': item.action.enabled,
    'innerEnabled': inner == null ? null : inner.action.enabled,
    'runnerCreates': s.runnerCreates,
    'dropdownMenuOptions': dm == null
        ? null
        : _normMenuOptions((dm as dynamic).menuOptions, s),
    'dropdownVisible': dm == null
        ? null
        : (((dm as dynamic).visible as bool?) ?? null),
    'innerDropdownVisible': inner == null || inner.dropdownMenu == null
        ? null
        : (((inner.dropdownMenu as dynamic).visible as bool?) ?? null),
    'innerFocused': inner?.isFocused(),
    'outerFocused': item.isFocused(),
  });
  return result;
}

target.ActionWithDropdownActionViewItem _makeWithDropdown(
  _State s, {
  List<String>? actionIds,
  _Provider? provider,
  List<String>? menuActionClassNames,
  target.IKeybindingProvider? keybindingProvider,
}) {
  // TS evaluates constructor arguments left-to-right: the outer `Action` is
  // created before the menu-action array.
  final IAction outer = _action(s, 'outer', label: 'Outer');
  final Object menuActions = provider ??
      (actionIds ?? const <String>[]).map((String id) => _action(s, id)).toList();
  final target.ActionWithDropdownActionViewItem item =
      target.ActionWithDropdownActionViewItem(
    'outerCtx',
    outer,
    target.IActionWithDropdownActionViewItemOptions(
      menuActionsOrProvider: menuActions,
      menuActionClassNames: menuActionClassNames,
      keybindingProvider: keybindingProvider,
    ),
    const <String, Object?>{'name': 'ctxMenu'},
  );
  s.items.add(item);
  return item;
}

void _fireKey(base.ActionViewItemElement element, int key) {
  element.fire(
    'keydown',
    <String, Object?>{'keybinding': key, 'button': 0, 'ctrlKey': false},
  );
}

Map<String, Object?> _runCase(String name, _State s) {
  switch (name) {
    case 'renderDefaults':
      final target.DropdownMenuActionViewItem item = _makeItem(
          s,
          action: _action(s, 'a', label: 'Open'),
          actions: <IAction>[_action(s, 'x'), _action(s, 'y')]);
      item.render(_container(s));
      _observeVisibility(s, item);
      return _snapshot(s, item);

    case 'classNamesString':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        action: _action(s, 'a', label: 'Seed'),
        options: <String, Object?>{'classNames': 'my-action  icon extra'},
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'classNamesArray':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        action: _action(s, 'a', label: ''),
        options: <String, Object?>{
          'classNames': <String>['first', 'second'],
        },
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'tooltipFromAction':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        action: _action(s, 'a', label: 'Label', tooltip: 'Tip'),
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'tooltipFallbackToLabel':
      final target.DropdownMenuActionViewItem item = _makeItem(
          s, action: _action(s, 'a', label: 'Fallback'));
      item.render(_container(s));
      return _snapshot(s, item);

    case 'visibilityEvents':
      final target.DropdownMenuActionViewItem item = _makeItem(s);
      item.render(_container(s));
      _observeVisibility(s, item);
      (item.dropdownMenu as _FakeDropdown).fireVisible(true);
      (item.dropdownMenu as _FakeDropdown).fireVisible(false);
      return _snapshot(s, item);

    case 'showEnabled':
      final target.DropdownMenuActionViewItem item = _makeItem(s);
      item.render(_container(s));
      _observeVisibility(s, item);
      item.show();
      return _snapshot(s, item);

    case 'showDisabled':
      final target.DropdownMenuActionViewItem item =
          _makeItem(s, action: _action(s, 'a', enabled: false));
      item.render(_container(s));
      _observeVisibility(s, item);
      item.show();
      return _snapshot(s, item);

    case 'anchorAlignmentProvider':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        options: <String, Object?>{
          'anchorAlignmentProvider': () {
            s.anchorAlignments.add(3);
            return 3;
          },
        },
      );
      item.render(_container(s));
      final Map<String, Object?> menuOptions =
          (item.dropdownMenu as _FakeDropdown).menuOptions as Map<String, Object?>;
      final int Function() getter = menuOptions['anchorAlignment']! as int Function();
      getter();
      return _snapshot(s, item);

    case 'setActionContextBeforeRender':
      final target.DropdownMenuActionViewItem item = _makeItem(s);
      item.setActionContext('ctx-before');
      item.render(_container(s));
      return _snapshot(s, item);

    case 'setActionContextAfterRender':
      final target.DropdownMenuActionViewItem item = _makeItem(s);
      item.render(_container(s));
      item.setActionContext('ctx-after');
      return _snapshot(s, item);

    case 'customActionRunner':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        options: <String, Object?>{
          'actionRunner': _Runner('customRunner'),
        },
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'updateEnabledFromAction':
      final target.DropdownMenuActionViewItem item = _makeItem(
          s, action: _action(s, 'a', label: 'Toggle'));
      item.render(_container(s));
      (item.action as dynamic).enabled = false;
      return _snapshot(s, item);

    case 'keybindingProviderInMenuOptions':
      final target.DropdownMenuActionViewItem item = _makeItem(
        s,
        options: <String, Object?>{
          'keybindingProvider': (IAction a) => null,
        },
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'actionWithDropdownRender':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        actionIds: <String>['m1', 'm2'],
        menuActionClassNames: <String>['prominent'],
      );
      item.render(_container(s));
      return _snapshot(s, item);

    case 'actionWithDropdownProviderActions':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        provider: _Provider(s, <String>['p1', 'p2']),
      );
      final base.ActionViewItemElement c = _container(s);
      item.render(c);
      item.dropdownMenuActionViewItem!.focus();
      _fireKey(c, 15); // KeyCode.LeftArrow
      return _snapshot(s, item);

    case 'actionWithDropdownRightArrow':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        provider: _Provider(s, <String>['p1']),
      );
      final base.ActionViewItemElement c = _container(s);
      item.render(c);
      item.focus();
      _fireKey(c, 17); // KeyCode.RightArrow
      return _snapshot(s, item);

    case 'actionWithDropdownNoActions':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        provider: _Provider(s, <String>[]),
      );
      final base.ActionViewItemElement c = _container(s);
      item.render(c);
      _fireKey(c, 15);
      return _snapshot(s, item);

    case 'actionWithDropdownUpdateEnabled':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        actionIds: <String>['m1'],
      );
      item.render(_container(s));
      (item.action as dynamic).enabled = false;
      return _snapshot(s, item);

    case 'blurAndSetFocusable':
      final target.ActionWithDropdownActionViewItem item = _makeWithDropdown(
        s,
        actionIds: <String>['m1'],
      );
      item.render(_container(s));
      item.dropdownMenuActionViewItem!.focus();
      item.focus();
      item.blur();
      item.setFocusable(false);
      return _snapshot(s, item);

    default:
      throw StateError('unknown truth case: $name');
  }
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
      final _State state = _State();
      _installHooks(state);
      final Map<String, Object?> actual =
          _norm(_runCase(name, state)) as Map<String, Object?>;
      expect(actual, equals(expected), reason: name);
    });
  }
}
