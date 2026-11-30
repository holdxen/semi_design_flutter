// 1:1 replay of platform/quickinput/browser/tree/quickInputTreeRenderer.ts
// (198 lines) against truth produced by tool/ts2dart/_batch761_truth.cjs
// (real TS + fake DOM / tree / checkbox / icon-label / toolbar / theme / events).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/actions.dart' show IAction;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' as event;
import 'package:semi_design_flutter/src/monaco/base/common/filters.dart'
    show IMatch;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    as lifecycle;
import 'package:semi_design_flutter/src/monaco/base/common/themables.dart'
    show ThemeColor;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/tree/quick_input_tree_renderer.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/tree/quick_input_tree.dart'
    show IQuickTreeFilterData;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/common/quick_input.dart'
    show
        IQuickInputButton,
        IQuickTreeCheckboxEvent,
        IQuickTreeItem,
        IQuickTreeItemButtonEvent,
        QuickInputToggle;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch761_truth.json').readAsStringSync(),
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

// ---------------------------------------------------------------------------
// Recorded fakes (identical semantics to the JS truth harness).
// ---------------------------------------------------------------------------

class _ClassList {
  _ClassList(this.owner);

  final _Element owner;

  Set<String> get values => owner.classes;

  void add(String name) {
    values.add(name);
    owner.state.ops.add(<Object?>['classAdd', owner.id, name]);
  }

  void remove(String name) {
    values.remove(name);
    owner.state.ops.add(<Object?>['classRemove', owner.id, name]);
  }
}

class _Style {
  _Style(this.owner);

  final _Element owner;
  String? _display;
  String? _backgroundImage;
  String? _color;

  String get display => _display ?? '';
  set display(String value) {
    _display = value;
    owner.state.ops.add(<Object?>['styleSet', owner.id, 'display', value]);
  }

  String get backgroundImage => _backgroundImage ?? '';
  set backgroundImage(String value) {
    _backgroundImage = value;
    owner.state.ops
        .add(<Object?>['styleSet', owner.id, 'backgroundImage', value]);
  }

  String get color => _color ?? '';
  set color(String value) {
    _color = value;
    owner.state.ops.add(<Object?>['styleSet', owner.id, 'color', value]);
  }
}

class _Element {
  _Element(this.state, this.id, this.tag, this.source);

  final _State state;
  final String id;
  final String tag;
  final String source;
  final List<Object> children = <Object>[];
  _Element? parentElement;
  final Set<String> classes = <String>{};
  late final _ClassList classList = _ClassList(this);
  late final _Style style = _Style(this);

  String get className => classes.join(' ');
  set className(String value) {
    classes
      ..clear()
      ..addAll(value.split(RegExp(r'\s+')).where((String s) => s.isNotEmpty));
    state.ops.add(<Object?>['classNameSet', id, value]);
  }

  Object appendChild(Object child) => state.append(this, child);
}

class _State {
  int nextId = 1;
  int nextCheckbox = 1;
  int nextToolbar = 1;
  final List<Object?> ops = <Object?>[];
  _Element? activeElement;
  String themeType = 'dark';
  List<IQuickInputButton> buttons = <IQuickInputButton>[];

  _Element makeElement(String tag, String source) =>
      _Element(this, 'e${nextId++}', tag, source);

  _Element createElement(String tag) {
    final _Element el = makeElement(tag, 'createElement');
    ops.add(<Object?>['createElement', tag, el.id]);
    return el;
  }

  _Element dollar(String selector) {
    final RegExpMatch? match =
        RegExp(r'^([a-zA-Z0-9]*)((?:[.#][^\s.#]+)*)$').firstMatch(selector);
    final String tag =
        match == null || match.group(1)!.isEmpty ? 'div' : match.group(1)!;
    final List<String> classes = match == null
        ? <String>[]
        : match.group(2)!.split('.').where((String s) => s.isNotEmpty).toList();
    final _Element el = makeElement(tag, '\$');
    ops.add(<Object?>[
      'dollar',
      selector,
      el.id,
      classes,
      <Object?>[],
      <Object?>[],
    ]);
    return el;
  }

  Object append(Object parent, Object child) {
    final _Element p = parent as _Element;
    final _Element c = child as _Element;
    c.parentElement = p;
    p.children.add(c);
    ops.add(<Object?>['append', p.id, c.id, c.tag]);
    return c;
  }

  Object prepend(Object parent, Object child) {
    final _Element p = parent as _Element;
    final _Element c = child as _Element;
    c.parentElement = p;
    p.children.insert(0, c);
    ops.add(<Object?>['prepend', p.id, c.id, c.tag]);
    return c;
  }

  bool isAncestorOfActiveElement(Object element) {
    _Element? node = activeElement;
    while (node != null) {
      if (identical(node, element)) return true;
      node = node.parentElement;
    }
    return false;
  }

  String asCssUrl(Object? uri) {
    final String text = uri == null ? '' : '$uri';
    ops.add(<Object?>['asCssUrl', text]);
    return "url('$text')";
  }

  String asCssVariable(String id) =>
      'var(--vscode-${id.replaceAll('.', '-')})';

  String escape(String html) => html.replaceAllMapped(
        RegExp(r'[<>&]'),
        (Match m) => m.group(0) == '<'
            ? '&lt;'
            : m.group(0) == '>'
                ? '&gt;'
                : '&amp;',
      );

  bool isDark(String scheme) => scheme == 'dark' || scheme == 'hc-dark';
}

class _FakeUri {
  const _FakeUri(this.href);

  final String href;

  @override
  String toString() => href;
}

class _FakeIconPath {
  const _FakeIconPath(this.dark, [this.light]);

  final Object dark;
  final Object? light;
}

class _FakeColorTheme {
  const _FakeColorTheme(this.type);

  final String type;
}

class _FakeThemeService {
  _FakeThemeService(this.state);

  final _State state;

  _FakeColorTheme getColorTheme() {
    state.ops.add(<Object?>['getColorTheme', state.themeType]);
    return _FakeColorTheme(state.themeType);
  }
}

class _FakeCheckbox implements lifecycle.IDisposable {
  _FakeCheckbox(this.state, this.label, Object? checked, this.styles) {
    id = 'cb${state.nextCheckbox++}';
    domNode = state.makeElement('input', 'checkbox');
    _checked = checked;
    state.ops
        .add(<Object?>['checkboxCreate', id, label, checked, styles['size']]);
  }

  final _State state;
  final String label;
  final Map<String, Object?> styles;
  late final String id;
  late final _Element domNode;
  Object? _checked;
  bool disabled = false;
  final List<void Function(dynamic)> handlers = <void Function(dynamic)>[];

  Object? get checked => _checked;
  set checked(Object? value) {
    _checked = value;
    state.ops.add(<Object?>['checkboxSetChecked', id, value]);
  }

  void disable() {
    disabled = true;
    state.ops.add(<Object?>['checkboxDisable', id]);
  }

  lifecycle.IDisposable onChange(void Function(dynamic e) handler) {
    handlers.add(handler);
    state.ops.add(<Object?>['checkboxOnChangeSubscribe', id]);
    return lifecycle.toDisposable(() => handlers.remove(handler));
  }

  void fireChange() {
    state.ops.add(<Object?>['checkboxChangeFire', id]);
    for (final void Function(dynamic) handler in handlers.toList()) {
      handler(<String, Object?>{});
    }
  }

  @override
  void dispose() {}
}

List<Object?>? _descMatches(Object? matches) {
  if (matches == null) return null;
  return (matches as List<Object?>)
      .map((Object? m) => <Object?>[(m as IMatch).start, m.end])
      .toList();
}

Object? _descTitle(Object? title) {
  if (title == null) return null;
  final Map<String, Object?> map = title as Map<String, Object?>;
  final Map<String, Object?> markdown = map['markdown']! as Map<String, Object?>;
  return <Object?>[
    markdown['value'],
    markdown['supportThemeIcons'],
    map['markdownNotSupportedFallback'],
  ];
}

class _FakeIconLabel implements lifecycle.IDisposable {
  _FakeIconLabel(this.state, this.container, this.options) {
    state.ops.add(<Object?>[
      'iconLabelCreate',
      container.id,
      <Object?>[
        options['supportHighlights'],
        options['supportDescriptionHighlights'],
        options['supportIcons'],
        options['hoverDelegate'] == null ? null : 'hover',
      ],
    ]);
  }

  final _State state;
  final _Element container;
  final Map<String, Object?> options;

  void setLabel(
      Object? label, Object? description, Map<String, Object?> options) {
    state.ops.add(<Object?>[
      'labelSet',
      label,
      description,
      _descMatches(options['matches']),
      _descMatches(options['descriptionMatches']),
      options['extraClasses'],
      options['italic'],
      options['strikethrough'],
      options['labelEscapeNewLines'],
      _descTitle(options['descriptionTitle']),
    ]);
  }

  @override
  void dispose() {}
}

List<Object?> _descAction(IAction action) => <Object?>[
      action.id,
      action.label,
      action.tooltip,
      action.cssClass,
      action.enabled,
      action.checked,
    ];

class _FakeToolBar implements lifecycle.IDisposable {
  _FakeToolBar(this.state, this.container, this.options) {
    id = 'tb${state.nextToolbar++}';
    element = state.makeElement('div', 'toolbar');
    state.ops.add(<Object?>[
      'toolbarCreate',
      id,
      container.id,
      <Object?>[
        options['actionViewItemProvider'] == null ? null : 'provider',
        options['hoverDelegate'] == null ? null : 'hover',
        options['icon'],
        options['label'],
      ],
    ]);
  }

  final _State state;
  final _Element container;
  final Map<String, Object?> options;
  late final String id;
  late final _Element element;
  List<IAction> primary = <IAction>[];
  List<IAction> secondary = <IAction>[];

  Object getElement() {
    state.ops.add(<Object?>['toolbarGetElement', id, element.id]);
    return element;
  }

  void setActions(List<Object?> primary, [List<Object?>? secondary]) {
    this.primary = primary.cast<IAction>();
    this.secondary = (secondary ?? <Object?>[]).cast<IAction>();
    state.ops.add(<Object?>[
      'toolbarSetActions',
      id,
      this.primary.map(_descAction).toList(),
      this.secondary.map(_descAction).toList(),
    ]);
  }

  @override
  void dispose() {}
}

Object _toggleProvider(Map<String, Object?> styles) {
  _currentState!.ops.add(<Object?>['toggleProvider', <Object?>[styles['size']]]);
  return (Object item) => <String, Object?>{'toggleStyles': styles};
}

_State? _currentState;

target.QuickInputTreeRendererEnvironment _envOf(_State state) {
  _currentState = state;
  return target.QuickInputTreeRendererEnvironment(
    createElement: state.createElement,
    dollar: state.dollar,
    append: state.append,
    prepend: state.prepend,
    isAncestorOfActiveElement: state.isAncestorOfActiveElement,
    createCheckbox: (String label, Object? checked, Map<String, Object?> styles) =>
        _FakeCheckbox(state, label, checked, styles),
    createIconLabel: (Object container, Map<String, Object?> options) =>
        _FakeIconLabel(state, container as _Element, options),
    createToolBar: (Object container, Object? contextMenuService,
            Map<String, Object?> options) =>
        _FakeToolBar(state, container as _Element, options),
    createToggleActionViewItemProvider: _toggleProvider,
    asCssUrl: state.asCssUrl,
    asCssVariable: state.asCssVariable,
    themeIsDark: (Object themeType) => state.isDark(themeType as String),
    escape: state.escape,
    reviveUri: (Object? data) => data,
    defaultCheckboxStyles: <String, Object?>{'size': 9, 'selectBackground': 'x'},
  );
}

class _Node {
  _Node(this.element, [this.filterData]);

  final Object element;
  final IQuickTreeFilterData? filterData;
}

class _Setup {
  _Setup({
    required this.state,
    required this.renderer,
    required this.template,
    required this.checkedEmitter,
    required this.buttonEmitter,
    required this.stateHandler,
    required this.container,
  });

  final _State state;
  final target.QuickInputTreeRenderer<IQuickTreeItem> renderer;
  final target.IQuickTreeTemplateData? template;
  final event.Emitter<IQuickTreeCheckboxEvent<IQuickTreeItem>> checkedEmitter;
  final event.Emitter<IQuickTreeItemButtonEvent<IQuickTreeItem>> buttonEmitter;
  final target.QuickInputCheckboxStateHandler<IQuickTreeItem> stateHandler;
  final _Element container;
}

_Setup setup({
  String theme = 'dark',
  bool hover = true,
  bool skipTemplate = false,
  List<IQuickInputButton> buttons = const <IQuickInputButton>[],
}) {
  final _State state = _State()
    ..themeType = theme
    ..buttons = buttons;
  final _Element container = state.createElement('div');
  final _FakeThemeService themeService = _FakeThemeService(state);

  final target.QuickInputCheckboxStateHandler<IQuickTreeItem> stateHandler =
      target.QuickInputCheckboxStateHandler<IQuickTreeItem>();
  stateHandler.onDidChangeCheckboxState(
    (dynamic e) => state.ops.add(<Object?>[
      'checkboxStateEvent',
      (e as IQuickTreeCheckboxEvent<IQuickTreeItem>).item.id,
      e.checked,
    ]),
  );

  final event.Emitter<IQuickTreeCheckboxEvent<IQuickTreeItem>> checkedEmitter =
      event.Emitter<IQuickTreeCheckboxEvent<IQuickTreeItem>>();
  final event.Emitter<IQuickTreeItemButtonEvent<IQuickTreeItem>>
      buttonEmitter =
          event.Emitter<IQuickTreeItemButtonEvent<IQuickTreeItem>>();

  final target.QuickInputTreeRenderer<IQuickTreeItem> renderer =
      target.QuickInputTreeRenderer<IQuickTreeItem>(
    hover ? <String, Object?>{'id': 'hover'} : null,
    buttonEmitter,
    checkedEmitter.event,
    stateHandler,
    <String, Object?>{'size': 11},
    <String, Object?>{'id': 'ctx'},
    themeService,
    _envOf(state),
  );

  buttonEmitter.event(
    (dynamic e) => state.ops.add(<Object?>[
      'buttonEvent',
      (e as IQuickTreeItemButtonEvent<IQuickTreeItem>).item.id,
      state.buttons.indexOf(e.button),
    ]),
  );
  renderer.onDidDisposeFocusedElement(
    (dynamic _) => state.ops.add(<Object?>['focusedDisposeEvent']),
  );

  final target.IQuickTreeTemplateData? template =
      skipTemplate ? null : renderer.renderTemplate(container);
  return _Setup(
    state: state,
    renderer: renderer,
    template: template,
    checkedEmitter: checkedEmitter,
    buttonEmitter: buttonEmitter,
    stateHandler: stateHandler,
    container: container,
  );
}

IQuickTreeItem makeItem({
  String id = 'item',
  String label = 'Label',
  Object? checked,
  String? description,
  bool? pickable,
  bool? disabled,
  String? iconClass,
  List<String>? iconClasses,
  ThemeColor? iconColor,
  Object? iconPath,
  bool? italic,
  bool? strikethrough,
  List<IQuickInputButton>? buttons,
}) =>
    IQuickTreeItem(
      id: id,
      label: label,
      checked: checked,
      description: description,
      pickable: pickable,
      disabled: disabled,
      iconClass: iconClass,
      iconClasses: iconClasses,
      iconColor: iconColor,
      iconPath: iconPath,
      italic: italic,
      strikethrough: strikethrough,
      buttons: buttons,
    );

List<Object?> _childrenOf(_Element? el) =>
    el == null ? <Object?>[] : el.children.map((Object c) => (c as _Element).id).toList();

List<String> _classesOf(_Element? el) =>
    el == null ? <String>[] : el.classes.toList()..sort();

Map<String, Object?> snapshot(_Setup s, IQuickTreeItem? item,
    [Map<String, Object?>? extras]) {
  final _State state = s.state;
  final target.IQuickTreeTemplateData? t = s.template;
  _Element? entry;
  _FakeCheckbox? checkbox;
  _Element? icon;
  _FakeToolBar? toolbar;
  if (t != null) {
    entry = t.entry as _Element;
    checkbox = t.checkbox as _FakeCheckbox;
    icon = t.icon as _Element;
    toolbar = t.actionBar as _FakeToolBar;
  }
  _Element? checkboxLabel =
      entry != null && entry.children.length > 1 ? entry.children[1] as _Element : null;
  _Element? rows = checkboxLabel != null && checkboxLabel.children.isNotEmpty
      ? checkboxLabel.children[0] as _Element
      : null;
  _Element? row1 = rows != null && rows.children.isNotEmpty
      ? rows.children[0] as _Element
      : null;

  final Map<String, Object?> stateMap = <String, Object?>{
    'staticId': target.QuickInputTreeRenderer.ID,
    'rendererTemplateId': s.renderer.templateId,
    'checkedListeners': s.checkedEmitter.hasListeners(),
    'itemId': item?.id,
    'template': t == null
        ? null
        : <String, Object?>{
            'entry': entry!.id,
            'entryChildren': _childrenOf(entry),
            'entryClasses': _classesOf(entry),
            'checkbox': checkbox!.id,
            'checkboxChecked': checkbox.checked,
            'checkboxDisabled': checkbox.disabled,
            'checkboxDisplay': checkbox.domNode.style.display,
            'checkboxLabelChildren': _childrenOf(checkboxLabel),
            'rowsChildren': _childrenOf(rows),
            'row1Children': _childrenOf(row1),
            'icon': icon!.id,
            'iconClassName': icon.className,
            'iconBackground': icon.style.backgroundImage,
            'iconColor': icon.style.color,
            'labelContainer': row1 != null && row1.children.length > 1
                ? (row1.children[1] as _Element).id
                : null,
            'toolbar': toolbar!.id,
            'toolbarElement': toolbar.element.id,
            'toolbarClasses': _classesOf(toolbar.element),
            'toolbarPrimary': toolbar.primary.map(_descAction).toList(),
            'toolbarSecondary': toolbar.secondary.map(_descAction).toList(),
            'elementStoreDisposed': t.toDisposeElement.isDisposed,
            'templateStoreDisposed': t.toDisposeTemplate.isDisposed,
          },
  };
  if (extras != null) stateMap.addAll(extras);
  return <String, Object?>{
    'ops': state.ops,
    'state': stateMap,
  };
}

Map<String, Object?> runCase(String name) {
  switch (name) {
    case 'idsAndTemplateId':
      return snapshot(setup(skipTemplate: true), null);

    case 'renderTemplate':
      return snapshot(setup(), null);

    case 'renderElementPickableChecked':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(
          checked: true,
          description: 'A <desc>',
          iconClass: 'codicon-check',
          iconClasses: <String>['one', 'two'],
          italic: true,
          strikethrough: false,
        );
        s.renderer.renderElement(
          _Node(
            item,
            IQuickTreeFilterData(
              labelHighlights: <IMatch>[IMatch(0, 2)],
              descriptionHighlights: <IMatch>[IMatch(1, 3)],
            ),
          ),
          3,
          s.template!,
        );
        return snapshot(s, item);
      }

    case 'renderElementNonPickable':
      {
        final _Setup s = setup();
        final IQuickTreeItem item =
            makeItem(pickable: false, checked: true, disabled: true);
        s.renderer.renderElement(_Node(item), 0, s.template!);
        return snapshot(s, item);
      }

    case 'renderElementDisabledMixed':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(checked: 'mixed', disabled: true);
        s.renderer.renderElement(_Node(item), 0, s.template!);
        return snapshot(s, item);
      }

    case 'checkedEventFiltersItem':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(id: 'a', checked: false);
        s.renderer.renderElement(_Node(item), 0, s.template!);
        s.state.ops
            .add(<Object?>['checkedEventFire', 'other', true]);
        s.checkedEmitter.fire(
          IQuickTreeCheckboxEvent<IQuickTreeItem>(
              item: makeItem(id: 'other'), checked: true),
        );
        s.state.ops.add(<Object?>['checkedEventFire', 'a', 'mixed']);
        s.checkedEmitter.fire(
          IQuickTreeCheckboxEvent<IQuickTreeItem>(item: item, checked: 'mixed'),
        );
        return snapshot(s, item);
      }

    case 'iconPathDarkTheme':
    case 'iconPathLightTheme':
    case 'iconPathLightFallback':
      {
        final bool dark = name == 'iconPathDarkTheme';
        final bool hasLight = name != 'iconPathLightFallback';
        final _Setup s = setup(theme: dark ? 'dark' : 'light');
        final IQuickTreeItem item = makeItem(
          iconPath: _FakeIconPath(
            const _FakeUri('file:///dark.svg'),
            hasLight ? const _FakeUri('file:///light.svg') : null,
          ),
        );
        s.renderer.renderElement(_Node(item), 0, s.template!);
        return snapshot(s, item);
      }

    case 'iconColorWithoutPath':
      {
        final _Setup s = setup();
        final IQuickTreeItem item =
            makeItem(iconColor: ThemeColor('charts.red'));
        s.renderer.renderElement(_Node(item), 0, s.template!);
        return snapshot(s, item);
      }

    case 'descriptionTitleEscape':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(description: 'a<b>&c');
        s.renderer.renderElement(_Node(item), 0, s.template!);
        return snapshot(s, item);
      }

    case 'buttonsPrimarySecondary':
      {
        final List<IQuickInputButton> buttons = <IQuickInputButton>[
          IQuickInputButton(
              iconClass: 'codicon-a', tooltip: 'Run', label: 'Run All'),
          IQuickInputButton(
            iconClass: 'codicon-b',
            tooltip: 'Stop',
            label: 'Stop',
            secondary: true,
          ),
        ];
        final _Setup s = setup(buttons: buttons);
        final IQuickTreeItem item = makeItem(buttons: buttons);
        s.renderer.renderElement(_Node(item), 0, s.template!);
        (s.template!.actionBar as _FakeToolBar).primary[0].run();
        (s.template!.actionBar as _FakeToolBar).secondary[0].run();
        return snapshot(s, item);
      }

    case 'buttonToggle':
      {
        final QuickInputToggle toggle = QuickInputToggle(checked: false);
        final List<IQuickInputButton> buttons = <IQuickInputButton>[
          IQuickInputButton(
            iconClass: 'codicon-t',
            tooltip: 'Toggle',
            alwaysVisible: true,
            toggle: toggle,
          ),
        ];
        final _Setup s = setup(buttons: buttons);
        final IQuickTreeItem item = makeItem(buttons: buttons);
        s.renderer.renderElement(_Node(item), 0, s.template!);
        (s.template!.actionBar as _FakeToolBar).primary[0].run();
        return snapshot(s, item, <String, Object?>{'toggleChecked': toggle.checked});
      }

    case 'disposeElementFocused':
    case 'disposeElementNotFocused':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(checked: true);
        final _Node node = _Node(item);
        s.renderer.renderElement(node, 0, s.template!);
        s.state.activeElement = name == 'disposeElementFocused'
            ? (s.template!.icon as _Element)
            : s.container;
        s.renderer.disposeElement(node, 0, s.template!);
        s.state.ops.add(<Object?>['checkedEventFire', 'a', false]);
        s.checkedEmitter.fire(
          IQuickTreeCheckboxEvent<IQuickTreeItem>(item: item, checked: false),
        );
        return snapshot(s, item);
      }

    case 'disposeTemplate':
      {
        final _Setup s = setup();
        final IQuickTreeItem item = makeItem(checked: false);
        final _Node node = _Node(item);
        s.renderer.renderElement(node, 0, s.template!);
        (s.template!.checkbox as _FakeCheckbox).fireChange();
        s.renderer.disposeTemplate(s.template!);
        (s.template!.checkbox as _FakeCheckbox).fireChange();
        return snapshot(s, item);
      }

    case 'checkboxStateHandlerEvent':
      {
        final _Setup s = setup(skipTemplate: true);
        final IQuickTreeItem item = makeItem();
        s.stateHandler.setCheckboxState(item, 'mixed');
        s.stateHandler.setCheckboxState(item, true);
        return snapshot(s, item);
      }

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final List<Object?> asserts =
        (entry[1] as Map<String, Object?>)['asserts']! as List<Object?>;
    final Object? expected =
        _norm(jsonDecode((asserts[0] as List<Object?>)[1] as String));

    test('case: $name', () {
      expect(_norm(runCase(name)), equals(expected), reason: name);
    });
  }
}
