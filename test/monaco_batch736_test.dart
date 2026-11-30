// 1:1 replay of base/browser/ui/actionbar/actionViewItems.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/actionbar/action_view_items.dart' as av;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/select_box/select_box.dart'
    as sb;
import 'package:semi_design_flutter/src/monaco/base/common/actions.dart' as act;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' as ev;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch736_truth.json').readAsStringSync())
        as Map<String, Object?>;

final Map<String, Map<String, Object?>> _expected = () {
  final Map<String, Map<String, Object?>> out = <String, Map<String, Object?>>{};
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

class _RecordingHover implements av.ActionViewItemManagedHover {
  _RecordingHover(this.calls);

  final List<Object?> calls;

  @override
  void update(Object title, [Object? options]) =>
      calls.add(<Object?>['hoverUpdate', title]);

  @override
  void hide() => calls.add(<Object?>['hoverHide']);

  @override
  void dispose() {}
}

class _RecordingRunner implements act.IActionRunner {
  _RecordingRunner(this.calls);

  final List<Object?> calls;
  final ev.Emitter<act.IRunEvent> _willRun = ev.Emitter<act.IRunEvent>();
  final ev.Emitter<act.IRunEvent> _didRun = ev.Emitter<act.IRunEvent>();

  @override
  ev.Event<act.IRunEvent> get onWillRun => _willRun.event;

  @override
  ev.Event<act.IRunEvent> get onDidRun => _didRun.event;

  @override
  Object? run(act.IAction action, [Object? context]) {
    calls.add(<Object?>['run', action.id, context]);
    return null;
  }

  @override
  void dispose() {}
}

class _AltAction extends act.Action {
  _AltAction(
    super.id,
    super.label,
    super.cssClass,
    super.enabled,
    this.altAction,
  );

  final act.IAction? altAction;

  @override
  act.IAction? get alt => altAction;
}

class _FakeStyles implements sb.ISelectBoxStyles {
  const _FakeStyles();

  @override
  String? get selectBackground => null;
  @override
  String? get selectListBackground => null;
  @override
  String? get selectForeground => null;
  @override
  String? get decoratorRightForeground => null;
  @override
  String? get selectBorder => null;
  @override
  String? get selectListBorder => null;
  @override
  String? get focusBorder => null;
}

class _RecordingSelectBox implements sb.ISelectBoxDelegate {
  _RecordingSelectBox(
    this.calls,
    this.options,
    this.selected,
    this.provider,
    this.styles,
    this.selectBoxOptions,
    this.labels,
  );

  final List<Object?> calls;
  final List<sb.ISelectOptionItem> options;
  final int selected;
  final Object provider;
  final sb.ISelectBoxStyles styles;
  final sb.ISelectBoxOptions? selectBoxOptions;
  final Map<av.ActionViewItemElement, String> labels;
  final List<dynamic> _handlers = <dynamic>[];

  @override
  ev.Event<sb.ISelectData> get onDidSelect =>
      (dynamic handler, [dynamic thisArgs, dynamic disposables]) {
        _handlers.add(handler);
        return const _D();
      };

  void fire(Map<String, Object?> data) {
    for (final dynamic handler in _handlers) {
      handler(data);
    }
  }

  @override
  void setOptions(List<sb.ISelectOptionItem> options, [int? selected]) {
    calls.add(<Object?>[
      'selectBoxSetOptions',
      options.map((sb.ISelectOptionItem o) => o.text).toList(),
      selected,
    ]);
  }

  @override
  void select(int index) => calls.add(<Object?>['selectBoxSelect', index]);

  @override
  void setAriaLabel(String label) {}

  @override
  void focus() => calls.add(<Object?>['selectBoxFocus']);

  @override
  void blur() => calls.add(<Object?>['selectBoxBlur']);

  @override
  void setFocusable(bool focusable) =>
      calls.add(<Object?>['selectBoxSetFocusable', focusable]);

  @override
  void setEnabled(bool enabled) {}

  @override
  void render(Object container) => calls.add(<Object?>[
        'selectBoxRender',
        container is av.ActionViewItemElement
            ? (labels[container] ?? container.tag)
            : container,
      ]);

  @override
  void dispose() => calls.add(<Object?>['selectBoxDispose']);
}

class _RecordingBase extends av.BaseActionViewItem {
  _RecordingBase(super.context, super.action, this.updates);

  final List<Object?> updates;

  @override
  void updateEnabled() => updates.add('updateEnabled');

  @override
  void updateChecked() => updates.add('updateChecked');

  @override
  void updateClass() => updates.add('updateClass');

  @override
  void updateLabel() => updates.add('updateLabel');

  @override
  void updateTooltip() => updates.add('updateTooltip');
}

Map<String, Object?> _snapEl(av.ActionViewItemElement e) {
  final Map<String, Object?> attrs = <String, Object?>{};
  final List<String> keys = e.attributes.keys.toList()..sort();
  for (final String key in keys) {
    attrs[key] = e.attributes[key];
  }
  final List<String> classes = e.classList.values.toList()..sort();
  final List<String> listeners = e.listeners.keys.toList()..sort();
  return <String, Object?>{
    'tag': e.tag,
    'classes': classes,
    'attrs': attrs,
    'text': e.textContent,
    'tabIndex': e.tabIndex,
    'draggable': e.draggable,
    'focusCalls': e.focusCalls,
    'blurCalls': e.blurCalls,
    'listeners': listeners,
    'children': e.children.map(_snapEl).toList(),
    'removed': e.removed,
  };
}

String _jsFormat(String message, List<Object?> args) =>
    message.replaceAllMapped(RegExp(r'\{(\d+)\}'), (Match match) {
      final int index = int.parse(match.group(1)!);
      final Object? arg = index < args.length ? args[index] : null;
      return arg == null ? '' : '$arg';
    });

void main() {
  late List<Object?> calls;
  late Map<av.ActionViewItemElement, String> labels;
  late bool isFirefox;
  late int runnerCreations;

  late bool Function() oldIsFirefox;
  late bool Function() oldIsMacintosh;
  late dynamic oldAddListener;
  late dynamic oldStop;
  late dynamic oldGesture;
  late dynamic oldRunner;
  late dynamic oldDefaultHover;
  late dynamic oldSetupHover;
  late dynamic oldLocalize;
  late dynamic oldCreateElement;
  late dynamic oldCreateSelectBox;

  av.ActionViewItemElement el(String tag, [String? label]) {
    final av.ActionViewItemElement e = av.ActionViewItemElement(tag);
    labels[e] = label ?? tag;
    return e;
  }

  String labelOf(Object node) => node is av.ActionViewItemElement
      ? (labels[node] ?? node.tag)
      : node.toString();

  Map<String, Object?> eventOf(String type, [Map<String, Object?> extra = const <String, Object?>{}]) =>
      <String, Object?>{
        'type': type,
        'button': 0,
        'ctrlKey': false,
        'altKey': false,
        'shiftKey': false,
        ...extra,
      };

  act.Action actionOf(
    String id, [
    String label = '',
    String cssClass = '',
    bool enabled = true,
    bool? checked,
    act.IAction? alt,
  ]) {
    final act.Action a = alt == null
        ? act.Action(id, label, cssClass, enabled)
        : _AltAction(id, label, cssClass, enabled, alt);
    if (checked != null) a.checked = checked;
    return a;
  }

  List<Object?> runIds() => calls
      .where((Object? c) => c is List<Object?> && c.isNotEmpty && c[0] == 'run')
      .map((Object? c) => (c as List<Object?>)[1])
      .toList();

  setUp(() {
    oldIsFirefox = av.actionViewItemsIsFirefox;
    oldIsMacintosh = av.actionViewItemsIsMacintosh;
    oldAddListener = av.actionViewItemsAddDisposableListener;
    oldStop = av.actionViewItemsStopPropagation;
    oldGesture = av.actionViewItemsGestureAddTarget;
    oldRunner = av.actionViewItemsCreateActionRunner;
    oldDefaultHover = av.actionViewItemsGetDefaultHoverDelegate;
    oldSetupHover = av.actionViewItemsSetupManagedHover;
    oldLocalize = av.actionViewItemsLocalize;
    oldCreateElement = av.actionViewItemsCreateElement;
    oldCreateSelectBox = av.actionViewItemsCreateSelectBox;

    calls = <Object?>[];
    labels = <av.ActionViewItemElement, String>{};
    isFirefox = false;
    runnerCreations = 0;

    av.actionViewItemsIsFirefox = () => isFirefox;
    av.actionViewItemsIsMacintosh = () => false;
    av.actionViewItemsAddDisposableListener =
        (Object node, String type, void Function(dynamic event) handler) {
      if (node is av.ActionViewItemElement) node.addListener(type, handler);
      calls.add(<Object?>['listen', labelOf(node), type]);
      return const _D();
    };
    av.actionViewItemsStopPropagation = (Object event, [bool? cancelBubble]) =>
        calls.add(<Object?>['stop', cancelBubble]);
    av.actionViewItemsGestureAddTarget = (Object node) {
      calls.add(<Object?>['gestureTarget', labelOf(node)]);
      return const _D();
    };
    av.actionViewItemsCreateActionRunner = () {
      runnerCreations++;
      return _RecordingRunner(calls);
    };
    av.actionViewItemsGetDefaultHoverDelegate = (String placement) {
      calls.add(<Object?>['defaultHoverDelegate', placement]);
      return placement;
    };
    av.actionViewItemsSetupManagedHover = (
      Object delegate,
      Object element,
      Object title, [
      Object? options,
    ]) {
      calls.add(<Object?>['setupHover', delegate, title]);
      return _RecordingHover(calls);
    };
    av.actionViewItemsLocalize = (Object data, String message,
            [List<Object?> args = const <Object?>[]]) =>
        _jsFormat(message, args);
    av.actionViewItemsCreateElement = (String tag) =>
        el(tag, tag == 'a' ? 'label' : tag);
    av.actionViewItemsCreateSelectBox = (
      List<sb.ISelectOptionItem> options,
      int selected,
      Object provider,
      sb.ISelectBoxStyles styles, [
      sb.ISelectBoxOptions? selectBoxOptions,
    ]) {
      calls.add(<Object?>[
        'selectBoxCtor',
        options.map((sb.ISelectOptionItem o) => o.text).toList(),
        selected,
        provider,
        'styles',
        selectBoxOptions,
      ]);
      return _RecordingSelectBox(
          calls, options, selected, provider, styles, selectBoxOptions, labels);
    };
  });

  tearDown(() {
    av.actionViewItemsIsFirefox = oldIsFirefox;
    av.actionViewItemsIsMacintosh = oldIsMacintosh;
    av.actionViewItemsAddDisposableListener = oldAddListener;
    av.actionViewItemsStopPropagation = oldStop;
    av.actionViewItemsGestureAddTarget = oldGesture;
    av.actionViewItemsCreateActionRunner = oldRunner;
    av.actionViewItemsGetDefaultHoverDelegate = oldDefaultHover;
    av.actionViewItemsSetupManagedHover = oldSetupHover;
    av.actionViewItemsLocalize = oldLocalize;
    av.actionViewItemsCreateElement = oldCreateElement;
    av.actionViewItemsCreateSelectBox = oldCreateSelectBox;
  });

  test('exports', () {
    _expectCase('exports', <String, Object?>{
      'exports': <Object?>[
        'ActionViewItem',
        'BaseActionViewItem',
        'SelectActionViewItem',
      ],
    });
    av.registerActionViewItems();
    expect(av.actionViewItemsRegistered, isTrue);
  });

  test('baseConstructor', () {
    final act.Action a = actionOf('a', 'Alpha', 'icon', true);
    final av.BaseActionViewItem item =
        av.BaseActionViewItem('ctx', a, const av.IBaseActionViewItemOptions());
    final int before = runnerCreations;
    final act.IActionRunner runner = item.actionRunner;
    final int after = runnerCreations;
    final bool reused = identical(item.actionRunner, runner);
    final _RecordingRunner replacement = _RecordingRunner(calls);
    item.actionRunner = replacement;
    _expectCase('baseConstructor', <String, Object?>{
      'actionId': item.action.id,
      'enabled': item.isEnabled(),
      'runnerCreatedByGetter': after - before,
      'runnerReused': reused,
      'customRunnerUsed': identical(item.actionRunner, replacement),
      'trapsArrowNavigation': item.trapsArrowNavigation,
      'isFocused': item.isFocused(),
    });
  });

  test('renderListeners', () {
    final av.BaseActionViewItem item = av.BaseActionViewItem(
        'ctx', actionOf('a', 'Alpha'), const av.IBaseActionViewItemOptions());
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    final List<String> types = container.listeners.keys.toList()..sort();
    for (final String type in types) {
      container.fire(type, eventOf(type));
    }
    _expectCase('renderListeners', <String, Object?>{
      'container': _snapEl(container),
      'calls': calls,
    });
  });

  test('draggableFirefox', () {
    isFirefox = true;
    final av.BaseActionViewItem item = av.BaseActionViewItem(
      'ctx',
      actionOf('drag', 'Drag'),
      const av.IBaseActionViewItemOptions(draggable: true),
    );
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    container.fire('dragstart', eventOf('dragstart', <String, Object?>{
      'dataTransfer': <String, Object?>{
        'setData': (Object? key, Object? value) =>
            calls.add(<Object?>['setData', key, value]),
      },
    }));
    _expectCase('draggableFirefox', <String, Object?>{
      'container': _snapEl(container),
      'calls': calls,
    });
  });

  test('clickContexts', () {
    final List<Object?> runs = <Object?>[];

    void fire(av.IBaseActionViewItemOptions options, Object? ctx, String type,
        [Map<String, Object?> extra = const <String, Object?>{}]) {
      final av.BaseActionViewItem item =
          av.BaseActionViewItem(ctx, actionOf('a', 'Alpha'), options);
      final av.ActionViewItemElement container = el('div', 'container');
      item.render(container);
      if (ctx == null) item.setActionContext(null);
      final int from = calls.length;
      container.fire(type, eventOf(type, extra));
      Object? found;
      for (final Object? c in calls.skip(from)) {
        if (c is List<Object?> && c.isNotEmpty && c[0] == 'run') {
          found = c[2];
          break;
        }
      }
      runs.add(found);
    }

    fire(const av.IBaseActionViewItemOptions(), 'ctx', 'click');
    fire(const av.IBaseActionViewItemOptions(useEventAsContext: true), null, 'click');
    fire(const av.IBaseActionViewItemOptions(), null, 'click');
    fire(const av.IBaseActionViewItemOptions(), null, '-monaco-gesturetap');

    _expectCase('clickContexts', <String, Object?>{'runs': runs});
  });

  test('altModeMenu', () {
    final act.IAction alt = actionOf('alt', 'Alt');
    final av.ActionViewItem item = av.ActionViewItem(
      'ctx',
      actionOf('a', 'Alpha', '', true, null, alt),
      av.IActionViewItemOptions(isMenu: true),
    );
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    calls.clear();
    container.fire('-monaco-gesturetap',
        eventOf('-monaco-gesturetap', <String, Object?>{'altKey': true}));
    final List<Object?> altRun = runIds();
    calls.clear();
    container.fire('-monaco-gesturetap',
        eventOf('-monaco-gesturetap', <String, Object?>{'altKey': false}));
    final List<Object?> normalRun = runIds();
    _expectCase('altModeMenu', <String, Object?>{
      'role': item.label!.getAttribute('role'),
      'altRun': altRun,
      'normalRun': normalRun,
    });
  });

  test('focusBlur', () {
    final av.BaseActionViewItem item = av.BaseActionViewItem(
        'ctx', actionOf('a', 'Alpha'), const av.IBaseActionViewItemOptions());
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    item.focus();
    final Map<String, Object?> afterFocus = _snapEl(container);
    final bool focused = item.isFocused();
    item.blur();
    final Map<String, Object?> afterBlur = _snapEl(container);
    item.setFocusable(false);
    final Map<String, Object?> afterDisable = _snapEl(container);
    item.setFocusable(true);
    final Map<String, Object?> afterEnable = _snapEl(container);
    _expectCase('focusBlur', <String, Object?>{
      'afterFocus': afterFocus,
      'focused': focused,
      'afterBlur': afterBlur,
      'afterDisable': afterDisable,
      'afterEnable': afterEnable,
    });
  });

  test('actionChangeEvents', () {
    final act.Action a = actionOf('a', 'Alpha', 'icon', true);
    final List<Object?> updates = <Object?>[];
    final _RecordingBase item = _RecordingBase('ctx', a, updates);
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    a.enabled = false;
    a.checked = true;
    a.cssClass = 'new-class';
    a.label = 'Beta';
    a.tooltip = 'Tip';
    _expectCase('actionChangeEvents', <String, Object?>{
      'updates': updates,
      'container': _snapEl(container),
    });
  });

  test('actionViewItemRender', () {
    final av.ActionViewItem item = av.ActionViewItem(
        'ctx', actionOf('a', 'Alpha', 'icon', true), av.IActionViewItemOptions());
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    _expectCase('actionViewItemRender', <String, Object?>{
      'container': _snapEl(container),
      'label': _snapEl(item.label!),
      'calls': calls,
      'isFocused': item.isFocused(),
    });
  });

  test('actionViewItemStates', () {
    final act.Action a =
        actionOf('a', 'Alpha', 'codicon-add', false, true);
    final av.ActionViewItem item = av.ActionViewItem(
      'ctx',
      a,
      av.IActionViewItemOptions(
        icon: true,
        keybinding: 'Ctrl+K',
        isTabList: true,
        label: true,
      ),
    );
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    final Map<String, Object?> before = <String, Object?>{
      'container': _snapEl(container),
      'calls': List<Object?>.from(calls),
    };
    calls.clear();
    a.enabled = true;
    a.checked = false;
    a.cssClass = '';
    a.label = 'Beta';
    _expectCase('actionViewItemStates', <String, Object?>{
      'before': before,
      'after': <String, Object?>{
        'container': _snapEl(container),
        'calls': calls,
      },
    });
  });

  test('tooltipNls', () {
    final av.ActionViewItem item = av.ActionViewItem(
      'ctx',
      actionOf('a', 'Save'),
      av.IActionViewItemOptions(keybinding: 'Ctrl+S', label: true),
    );
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    _expectCase('tooltipNls', <String, Object?>{
      'label': _snapEl(item.label!),
      'calls': calls,
    });
  });

  test('separatorRole', () {
    final av.ActionViewItem item = av.ActionViewItem(
      'ctx',
      actionOf('vs.actions.separator', 'Section', 'sep-class', true),
      av.IActionViewItemOptions(),
    );
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    _expectCase('separatorRole', <String, Object?>{
      'label': _snapEl(item.label!),
      'calls': calls,
    });
  });

  test('selectActionViewItem', () {
    final av.SelectActionViewItem<String> item = av.SelectActionViewItem<String>(
      'ctx',
      actionOf('sel', 'Select'),
      <sb.ISelectOptionItem>[
        const sb.ISelectOptionItem(text: 'a'),
        const sb.ISelectOptionItem(text: 'b'),
      ],
      1,
      'provider',
      const _FakeStyles(),
    );
    item.setOptions(<sb.ISelectOptionItem>[
      const sb.ISelectOptionItem(text: 'x'),
      const sb.ISelectOptionItem(text: 'y'),
    ], 0);
    item.select(1);
    final List<Object?> beforeFire = List<Object?>.from(calls);
    (item.selectBox as _RecordingSelectBox)
        .fire(<String, Object?>{'selected': 'b', 'index': 1});
    final List<Object?> afterFire = calls.skip(beforeFire.length).toList();
    item.setFocusable(true);
    item.focus();
    item.blur();
    final av.ActionViewItemElement container = el('div', 'container');
    item.render(container);
    item.dispose();
    _expectCase('selectActionViewItem', <String, Object?>{
      'beforeFire': beforeFire,
      'afterFire': afterFire,
      'calls': calls,
    });
  });
}
