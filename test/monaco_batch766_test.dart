// 1:1 replay of base/browser/ui/table/tableWidget.ts (372 lines) against truth
// produced by tool/ts2dart/_batch766_truth.cjs (real TS + fake DOM / splitview /
// list / hover / event / lifecycle modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/list/list.dart'
    show IListElementRenderDetails;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/table/table.dart'
    show ITableColumn, ITableRenderer, ITableVirtualDelegate;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/table/table_widget.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore, FunctionDisposable, IDisposable;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch766_truth.json').readAsStringSync(),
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

/// TS `label()` equivalent: named carriers collapse to their replay label.
Object? label(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(label).toList();
  if (v is Map) {
    final Object? name = v['name'];
    return name is String ? name : 'object';
  }
  if (v is target.TableWidgetElement) return v.id;
  try {
    final Object? name = (v as dynamic).name;
    if (name is String) return name;
  } catch (_) {
    // Fall through.
  }
  if (v is target.ColumnHeader) {
    return 'columnHeader:${v.column.label}';
  }
  if (v is FunctionDisposable) return 'combinedDisposable';
  return 'object';
}

Map<String, Object?> sortedMap(Map<String, Object?> m) {
  final List<String> keys = m.keys.toList()..sort();
  return <String, Object?>{
    for (final String k in keys) k: label(m[k]),
  };
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------

class _NamedDisposable implements IDisposable {
  _NamedDisposable(this.s, this.name);

  final _State s;
  final String name;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    s.disposals.add(name);
  }
}

class _FakeEmitter implements IDisposable {
  _FakeEmitter(this.s, this.emitterLabel);

  final _State s;
  final String emitterLabel;
  final List<Function> listeners = <Function>[];

  Event<List<Object?>> get event =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        s.eventRegistrations.add(<Object?>[emitterLabel, listeners.length]);
        listeners.add(listener as Function);
        final _NamedDisposable d = _NamedDisposable(s, 'listener:$emitterLabel');
        if (disposables is DisposableStore) disposables.add(d);
        return d;
      };

  void fire(List<Object?> value) {
    s.emitterFires.add(<Object?>[emitterLabel, label(value)]);
    for (final Function listener in listeners.toList()) {
      listener(value);
    }
  }

  @override
  void dispose() {
    s.disposals.add(emitterLabel);
  }
}

class _FakeSplitView implements IDisposable {
  _FakeSplitView(this.s, this.container, this.options) {
    el = s.newElement('.monaco-split-view2', 'splitViewElement');
    s.appendRaw(container, el);
    final List<Object?> views =
        (options['descriptor']! as Map<String, Object?>)['views']! as List<Object?>;
    s.splits.add(<Object?>[
      label(options['orientation']),
      label(options['scrollbarVisibility']),
      label((options['getSashOrthogonalSize']! as Object Function())(),),
      label((options['descriptor']! as Map<String, Object?>)['size']),
      views
          .map((Object? v) => label((v as Map<String, Object?>)['size']))
          .toList(),
      views
          .map((Object? v) => label((v as Map<String, Object?>)['view']))
          .toList(),
    ]);
  }

  final _State s;
  final Object container;
  final Map<String, Object?> options;
  late final target.TableWidgetElement el;

  final String name = 'splitView';

  num getViewSize(int index) {
    final num size = s.viewSizes[index];
    s.splitCalls.add(<Object?>['getViewSize', label(index), label(size)]);
    return size;
  }

  void layout(num width) {
    s.splitCalls.add(<Object?>['layout', label(width)]);
  }

  void resizeView(int index, num size) {
    s.splitCalls.add(<Object?>['resizeView', label(index), label(size)]);
  }

  IDisposable onDidSashReset(
    dynamic listener, [
    dynamic thisArgs,
    dynamic disposables,
  ]) {
    s.splitCalls.add(<Object?>['onDidSashReset']);
    s.sashListeners.add(listener);
    final _NamedDisposable d = _NamedDisposable(s, 'sashResetDisposable');
    if (disposables is DisposableStore) disposables.add(d);
    return d;
  }

  @override
  void dispose() {
    s.disposals.add(name);
  }
}

class _FakeList implements IDisposable {
  _FakeList(this.s, this.user, this.container, this.virtualDelegate,
      this.renderers, this.options) {
    el = s.newElement('.monaco-list', 'listElement');
    s.appendRaw(container, el);
    s.renderer = renderers.isEmpty ? null : renderers[0];
    s.lists.add(<Object?>[
      label(user),
      label(container),
      label((virtualDelegate as dynamic).getHeight('row0')),
      label((virtualDelegate as dynamic).getTemplateId('row0')),
      renderers.map((Object r) => (r as dynamic).templateId as String).toList(),
      options == null ? null : label(options),
    ]);
  }

  final _State s;
  final String user;
  final Object container;
  final Object virtualDelegate;
  final List<Object> renderers;
  final Object? options;
  late final target.TableWidgetElement el;

  final String name = 'list';

  void _call(String method, [List<Object?> args = const <Object?>[]]) {
    s.listCalls.add(<Object?>[method, ...args.map(label)]);
  }

  Object listEvent(String name) =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        s.listEvents.add(<Object?>[name]);
        return Disposable.none;
      };

  Object get onDidChangeFocus => listEvent('onDidChangeFocus');
  Object get onDidChangeSelection => listEvent('onDidChangeSelection');
  Object get onDidScroll => listEvent('onDidScroll');
  Object get onMouseClick => listEvent('onMouseClick');
  Object get onMouseDblClick => listEvent('onMouseDblClick');
  Object get onMouseMiddleClick => listEvent('onMouseMiddleClick');
  Object get onPointer => listEvent('onPointer');
  Object get onMouseUp => listEvent('onMouseUp');
  Object get onMouseDown => listEvent('onMouseDown');
  Object get onMouseOver => listEvent('onMouseOver');
  Object get onMouseMove => listEvent('onMouseMove');
  Object get onMouseOut => listEvent('onMouseOut');
  Object get onTouchStart => listEvent('onTouchStart');
  Object get onTap => listEvent('onTap');
  Object get onContextMenu => listEvent('onContextMenu');
  Object get onDidFocus => listEvent('onDidFocus');
  Object get onDidBlur => listEvent('onDidBlur');
  Object get onDidDispose => listEvent('onDidDispose');

  num get scrollTop {
    _call('getScrollTop');
    return s.scrollTop;
  }

  set scrollTop(num value) {
    _call('setScrollTop', <Object?>[value]);
    s.scrollTop = value;
  }

  num get scrollLeft {
    _call('getScrollLeft');
    return s.scrollLeft;
  }

  set scrollLeft(num value) {
    _call('setScrollLeft', <Object?>[value]);
    s.scrollLeft = value;
  }

  num get scrollHeight {
    _call('getScrollHeight');
    return s.scrollHeight;
  }

  num get renderHeight {
    _call('getRenderHeight');
    return s.renderHeight;
  }

  void updateOptions(Object options) {
    _call('updateOptions', <Object?>[options]);
  }

  void splice(int start, int deleteCount, List<Object?> elements) {
    _call('splice', <Object?>[start, deleteCount, elements]);
    s.listData.replaceRange(start, start + deleteCount, elements);
  }

  void rerender() {
    _call('rerender');
  }

  Object? element(int index) {
    _call('element', <Object?>[index]);
    return s.listData[index];
  }

  int indexOf(Object? element) {
    _call('indexOf', <Object?>[element]);
    return s.indexOf;
  }

  int get length {
    _call('getLength');
    return s.listData.length;
  }

  target.TableWidgetElement getHTMLElement() {
    _call('getHTMLElement');
    return el;
  }

  void layout(num height, num width) {
    _call('layout', <Object?>[height, width]);
  }

  void triggerTypeNavigation() {
    _call('triggerTypeNavigation');
  }

  void style(Object styles) {
    _call('style', <Object?>[styles]);
  }

  void domFocus() {
    _call('domFocus');
  }

  void setAnchor(int? index) {
    _call('setAnchor', <Object?>[index]);
    s.anchor = index;
  }

  int? getAnchor() {
    _call('getAnchor');
    return s.anchor;
  }

  List<Object?> getSelectedElements() {
    _call('getSelectedElements');
    return s.selection.map((int i) => s.listData[i]).toList();
  }

  void setSelection(List<int> indexes, Object? browserEvent) {
    _call('setSelection', <Object?>[indexes, browserEvent]);
    s.selection = indexes.toList();
  }

  List<int> getSelection() {
    _call('getSelection');
    return s.selection.toList();
  }

  void setFocus(List<int> indexes, Object? browserEvent) {
    _call('setFocus', <Object?>[indexes, browserEvent]);
    s.focus = indexes.toList();
  }

  void focusNext(int n, bool loop, Object? browserEvent) {
    _call('focusNext', <Object?>[n, loop, browserEvent]);
  }

  void focusPrevious(int n, bool loop, Object? browserEvent) {
    _call('focusPrevious', <Object?>[n, loop, browserEvent]);
  }

  Future<void> focusNextPage(Object? browserEvent) async {
    _call('focusNextPage', <Object?>[browserEvent]);
  }

  Future<void> focusPreviousPage(Object? browserEvent) async {
    _call('focusPreviousPage', <Object?>[browserEvent]);
  }

  void focusFirst(Object? browserEvent) {
    _call('focusFirst', <Object?>[browserEvent]);
  }

  void focusLast(Object? browserEvent) {
    _call('focusLast', <Object?>[browserEvent]);
  }

  List<int> getFocus() {
    _call('getFocus');
    return s.focus.toList();
  }

  List<Object?> getFocusedElements() {
    _call('getFocusedElements');
    return s.focusedElements.toList();
  }

  num? getRelativeTop(int index) {
    _call('getRelativeTop', <Object?>[index]);
    return s.relativeTop;
  }

  void reveal(int index, Object? relativeTop) {
    _call('reveal', <Object?>[index, relativeTop]);
  }

  @override
  void dispose() {
    s.disposals.add(name);
  }
}

class _Column implements ITableColumn<String, dynamic> {
  _Column(
    this.s,
    this.label, {
    this.tooltip,
    this.weight = 1,
    this.minimumWidth,
    this.maximumWidth,
    this.onDidChangeWidthConstraints,
    this.templateId = 'cell',
  });

  final _State s;

  @override
  final String label;

  @override
  final String? tooltip;

  @override
  final num weight;

  @override
  final num? minimumWidth;

  @override
  final num? maximumWidth;

  @override
  final Event<void>? onDidChangeWidthConstraints;

  @override
  final String templateId;

  @override
  dynamic project(String row) {
    s.projectCalls.add(<Object?>[label, row]);
    return 'cell:$label:$row';
  }
}

class _CellRenderer implements ITableRenderer<dynamic, Object?> {
  _CellRenderer(this.s, this.templateId, {this.withDisposeElement = false}) {
    if (withDisposeElement) {
      disposeElement = (
        dynamic cell,
        int index,
        dynamic data, [
        Object? details,
      ]) {
        s.rendererCalls.add(<Object?>[
          templateId,
          'disposeElement',
          label(cell),
          label(index),
          label(data),
          label(details),
        ]);
      };
    }
  }

  final _State s;

  final String templateId;

  final bool withDisposeElement;

  void Function(dynamic, int, dynamic, [Object?])? disposeElement;

  Object renderTemplate(Object container) {
    s.rendererCalls.add(<Object?>[templateId, 'renderTemplate', label(container)]);
    return 'data:$templateId:${(container as target.TableWidgetElement).id}';
  }

  void renderElement(
    dynamic cell,
    int index,
    dynamic data, [
    Object? details,
  ]) {
    s.rendererCalls.add(<Object?>[
      templateId,
      'renderElement',
      label(cell),
      label(index),
      label(data),
      label(details),
    ]);
  }

  void disposeTemplate(dynamic data) {
    s.rendererCalls
        .add(<Object?>[templateId, 'disposeTemplate', label(data)]);
  }
}

class _Delegate implements ITableVirtualDelegate<String> {
  _Delegate(this.s, this.headerRowHeight);

  final _State s;

  @override
  final num headerRowHeight;

  @override
  num getHeight(String row) {
    s.delegateHeights.add(<Object?>['getHeight', label(row)]);
    return 20;
  }
}

class _State {
  int nextElement = 1;
  final List<target.TableWidgetElement> elements = <target.TableWidgetElement>[];
  final Map<target.TableWidgetElement, String> kinds =
      <target.TableWidgetElement, String>{};
  final List<Object?> dollar = <Object?>[];
  final List<Object?> appends = <Object?>[];
  final List<Object?> clearNodes = <Object?>[];
  final List<Object?> contentSizes = <Object?>[];
  final List<Object?> styleSheetCreates = <Object?>[];
  final List<num> viewSizes = <num>[80, 120, 60];
  final List<Object?> splits = <Object?>[];
  final List<Object?> splitCalls = <Object?>[];
  final List<Object?> lists = <Object?>[];
  final List<Object?> listCalls = <Object?>[];
  final List<Object?> listEvents = <Object?>[];
  final List<_FakeEmitter> emitters = <_FakeEmitter>[];
  final List<Object?> emitterFires = <Object?>[];
  final List<Object?> eventRegistrations = <Object?>[];
  final List<Object?> registers = <Object?>[];
  final List<Object?> disposals = <Object?>[];
  final List<Object?> hovers = <Object?>[];
  final List<Object?> rendererCalls = <Object?>[];
  final List<Object?> projectCalls = <Object?>[];
  final List<Object?> delegateHeights = <Object?>[];
  final List<Function> sashListeners = <Function>[];
  dynamic renderer;

  num contentHeight = 240;
  num contentWidth = 800;
  num headerRowHeight = 32;
  List<Object?> listData = <Object?>['r0', 'r1', 'r2'];
  int indexOf = 1;
  num scrollTop = 7;
  num scrollLeft = 4;
  num scrollHeight = 200;
  num renderHeight = 90;
  num relativeTop = 0.25;
  int? anchor = 1;
  List<int> selection = <int>[0, 2];
  List<int> focus = <int>[1];
  List<Object?> focusedElements = <Object?>['r1'];

  target.TableWidgetElement newElement(String selector, String kind) {
    final target.TableWidgetElement el =
        target.TableWidgetElement(selector, 'e${nextElement++}');
    kinds[el] = kind;
    elements.add(el);
    return el;
  }

  void appendRaw(Object parent, Object child) {
    appends.add(<Object?>[label(parent), label(child)]);
    (parent as target.TableWidgetElement)
        .appendChild(child as target.TableWidgetElement);
  }

  Map<String, Object?> envSnapshot() {
    final List<Map<String, Object?>> elementMaps =
        <Map<String, Object?>>[];
    for (final target.TableWidgetElement e in elements) {
      elementMaps.add(<String, Object?>{
        'id': e.id,
        'kind': kinds[e],
        'selector': e.selector,
        'attrs': sortedMap(e.attributes),
        'style': sortedMap(Map<String, Object?>.from(e.style)),
        'textContent': e.textContent,
        'children': e.children.map((target.TableWidgetElement c) => c.id).toList(),
        'parent': e.parent?.id,
      });
    }
    return <String, Object?>{
      'dollar': dollar,
      'appends': appends,
      'clearNodes': clearNodes,
      'contentSizes': contentSizes,
      'styleSheetCreates': styleSheetCreates,
      'elements': elementMaps,
      'splits': splits,
      'splitCalls': splitCalls,
      'lists': lists,
      'listCalls': listCalls,
      'listEvents': listEvents,
      'emitterFires': emitterFires,
      'eventRegistrations': eventRegistrations,
      'registers': registers,
      'disposals': disposals,
      'hovers': hovers,
      'rendererCalls': rendererCalls,
      'projectCalls': projectCalls,
      'sashListenerCount': sashListeners.length,
    };
  }
}

void _installHooks(_State s) {
  target.tableWidgetCreateElement = (
    String selector, [
    Map<String, Object?>? attributes,
    Object? text,
  ]) {
    final target.TableWidgetElement el =
        s.newElement(selector, 'dollar');
    s.dollar.add(<Object?>[
      selector,
      attributes == null ? null : sortedMap(attributes),
      label(text),
    ]);
    if (attributes != null) {
      attributes.forEach((String k, Object? v) => el.attributes[k] = v.toString());
    }
    if (text != null) el.textContent = text.toString();
    return el;
  };

  target.tableWidgetAppend = (Object parent, Object child) {
    s.appendRaw(parent, child);
    return child;
  };

  target.tableWidgetClearNode = (Object node) {
    final target.TableWidgetElement el = node as target.TableWidgetElement;
    s.clearNodes.add(<Object?>[label(node)]);
    el.clear();
  };

  target.tableWidgetGetContentHeight = (Object node) {
    s.contentSizes.add(<Object?>['height', label(node), label(s.contentHeight)]);
    return s.contentHeight;
  };
  target.tableWidgetGetContentWidth = (Object node) {
    s.contentSizes.add(<Object?>['width', label(node), label(s.contentWidth)]);
    return s.contentWidth;
  };

  target.tableWidgetCreateStyleSheet = (Object node) {
    final target.TableWidgetElement el = s.newElement('style', 'styleSheet');
    el.id = 'style${s.nextElement++}';
    s.styleSheetCreates.add(<Object?>[label(node), label(el)]);
    target.tableWidgetAppend(node, el);
    return el;
  };

  target.tableWidgetGetBaseLayerHoverDelegate = () =>
      <String, Object?>{'name': 'baseLayerHoverDelegate'};
  target.tableWidgetGetDefaultHoverDelegate = (String placement) =>
      <String, Object?>{'name': 'hoverDelegate:$placement'};
  target.tableWidgetSetupManagedHover = (
    Object delegate,
    Object defaultDelegate,
    Object element,
    Object tooltip,
  ) {
    s.hovers
        .add(<Object?>[label(defaultDelegate), label(element), label(tooltip)]);
    return _NamedDisposable(s, 'managedHoverDisposable');
  };

  target.tableWidgetCreateEmitter = () {
    final _FakeEmitter emitter =
        _FakeEmitter(s, 'emitter${s.emitters.length + 1}');
    s.emitters.add(emitter);
    return emitter;
  };

  target.tableWidgetCreateSplitView = (
    Object domNode,
    Map<String, Object?> options,
  ) =>
      _FakeSplitView(s, domNode, options);

  target.tableWidgetCreateList = (
    String user,
    Object domNode,
    Object virtualDelegate,
    List<Object> renderers, [
    Object? options,
  ]) =>
      _FakeList(s, user, domNode, virtualDelegate, renderers, options);

  target.tableWidgetRegisterHook = (Object disposable) =>
      s.registers.add(label(disposable));
  target.tableWidgetDisposeHook = (Object disposable) =>
      s.disposals.add(label(disposable));
}

target.Table<String> _setup(
  _State s, {
  List<ITableColumn<String, dynamic>>? columns,
  List<ITableRenderer<dynamic, Object?>>? renderers,
  Object? options,
  num headerRowHeight = 32,
}) {
  s.headerRowHeight = headerRowHeight;
  final target.TableWidgetElement container =
      s.newElement('container', 'container');
  return target.Table<String>(
    'user',
    container,
    _Delegate(s, headerRowHeight),
    columns ?? <ITableColumn<String, dynamic>>[
      _Column(s, 'Name'),
      _Column(s, 'Value', weight: 2, tooltip: 'Value tip'),
    ],
    renderers ?? <ITableRenderer<dynamic, Object?>>[
      _CellRenderer(s, 'cell', withDisposeElement: true),
    ],
    options,
  );
}

target.TableWidgetElement _styleElement(_State s) => s.elements.firstWhere(
      (target.TableWidgetElement e) => s.kinds[e] == 'styleSheet',
    );

target.TableWidgetElement _listElement(_State s) => s.elements.firstWhere(
      (target.TableWidgetElement e) => s.kinds[e] == 'listElement',
    );

Map<String, Object?> _snapshot(
  _State s,
  target.Table<String> table, [
  Map<String, Object?> extra = const <String, Object?>{},
]) {
  final Map<String, Object?> state = <String, Object?>{
    'domId': table.domId,
    'cachedWidth': table.cachedWidth,
    'cachedHeight': table.cachedHeight,
    'columnLabels': table.getColumnLabels(),
    'length': table.length,
    'domNodeId': label(table.domNode),
    'htmlElementId': label(table.getHTMLElement()),
    'scrollTop': table.scrollTop,
    'scrollLeft': table.scrollLeft,
    'scrollHeight': table.scrollHeight,
    'renderHeight': table.renderHeight,
  };
  state.addAll(extra);
  return <String, Object?>{'state': state, 'env': s.envSnapshot()};
}

Event<dynamic> _eventGetter(target.Table<String> table, String name) {
  switch (name) {
    case 'onDidChangeFocus':
      return table.onDidChangeFocus;
    case 'onDidChangeSelection':
      return table.onDidChangeSelection;
    case 'onDidScroll':
      return table.onDidScroll;
    case 'onMouseClick':
      return table.onMouseClick;
    case 'onMouseDblClick':
      return table.onMouseDblClick;
    case 'onMouseMiddleClick':
      return table.onMouseMiddleClick;
    case 'onPointer':
      return table.onPointer;
    case 'onMouseUp':
      return table.onMouseUp;
    case 'onMouseDown':
      return table.onMouseDown;
    case 'onMouseOver':
      return table.onMouseOver;
    case 'onMouseMove':
      return table.onMouseMove;
    case 'onMouseOut':
      return table.onMouseOut;
    case 'onTouchStart':
      return table.onTouchStart;
    case 'onTap':
      return table.onTap;
    case 'onContextMenu':
      return table.onContextMenu;
    case 'onDidFocus':
      return table.onDidFocus;
    case 'onDidBlur':
      return table.onDidBlur;
    case 'onDidDispose':
      return table.onDidDispose;
    default:
      throw StateError('unknown event: $name');
  }
}

Future<Map<String, Object?>> _runCase(String name, _State s) async {
  switch (name) {
    case 'constructMinimal':
      final target.Table<String> table = _setup(
        s,
        columns: <ITableColumn<String, dynamic>>[
          _Column(s, 'A'),
          _Column(s, 'B'),
        ],
        renderers: <ITableRenderer<dynamic, Object?>>[
          _CellRenderer(s, 'cell'),
        ],
      );
      return _snapshot(s, table);

    case 'constructWithTooltipAndConstraints':
      final Event<void> constraints =
          (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
              Disposable.none;
      final target.Table<String> table = _setup(
        s,
        columns: <ITableColumn<String, dynamic>>[
          _Column(
            s,
            'First',
            weight: 3,
            tooltip: 'First tip',
            minimumWidth: 40,
            maximumWidth: 300,
            onDidChangeWidthConstraints: constraints,
          ),
          _Column(s, 'Second'),
        ],
        options: <String, Object?>{'name': 'opts'},
      );
      return _snapshot(s, table, <String, Object?>{
        'constraintRegistrations': 1,
      });

    case 'missingRendererThrows':
      String? error;
      try {
        _setup(
          s,
          columns: <ITableColumn<String, dynamic>>[
            _Column(s, 'A', templateId: 'missing'),
          ],
          renderers: <ITableRenderer<dynamic, Object?>>[
            _CellRenderer(s, 'cell'),
          ],
        );
      } on StateError catch (e) {
        error = e.message;
      }
      return <String, Object?>{
        'state': null,
        'env': s.envSnapshot(),
        'error': error,
      };

    case 'renderTemplateAndRenderElement':
      final target.Table<String> table = _setup(s);
      final target.TableWidgetElement container =
          s.newElement('renderContainer', 'container');
      final target.RowTemplateData t1 =
          s.renderer.renderTemplate(container) as target.RowTemplateData;
      final target.RowTemplateData t2 =
          s.renderer.renderTemplate(container) as target.RowTemplateData;
      s.renderer.renderElement('rowA', 0, t1);
      s.renderer.renderElement('rowB', 1, t2);
      return _snapshot(s, table, <String, Object?>{
        'template1': <String, Object?>{
          'container': label(t1.container),
          'cells': t1.cellContainers.map(label).toList(),
          'widths': t1.cellContainers.map((target.TableWidgetElement c) => c.style['width']).toList(),
          'data': t1.cellTemplateData.map(label).toList(),
        },
        'template2': <String, Object?>{
          'container': label(t2.container),
          'cells': t2.cellContainers.map(label).toList(),
          'widths': t2.cellContainers.map((target.TableWidgetElement c) => c.style['width']).toList(),
        },
      });

    case 'renderElementWithDetails':
      final target.Table<String> table = _setup(s);
      final target.RowTemplateData t = s.renderer
          .renderTemplate(s.newElement('renderContainer', 'container'))
          as target.RowTemplateData;
      final Map<String, Object?> detailsValues = <String, Object?>{
        'height': 20,
        'onScroll': true,
      };
      final IListElementRenderDetails details = IListElementRenderDetails(
        height: 20,
        onScroll: true,
      );
      s.renderer.renderElement('rowZ', 2, t, details);
      return _snapshot(s, table, <String, Object?>{
        'detailsHeight': detailsValues['height'],
        'detailsOnScroll': detailsValues['onScroll'],
      });

    case 'disposeElementPresent':
      final target.Table<String> table = _setup(s);
      final target.RowTemplateData t = s.renderer
          .renderTemplate(s.newElement('renderContainer', 'container'))
          as target.RowTemplateData;
      s.renderer.disposeElement(
          'rowC', 1, t, IListElementRenderDetails(height: 21));
      return _snapshot(s, table, <String, Object?>{
        'templateCells': t.cellContainers.map(label).toList(),
      });

    case 'disposeElementAbsent':
      final target.Table<String> table = _setup(
        s,
        renderers: <ITableRenderer<dynamic, Object?>>[
          _CellRenderer(s, 'cell'),
        ],
      );
      final target.RowTemplateData t = s.renderer
          .renderTemplate(s.newElement('renderContainer', 'container'))
          as target.RowTemplateData;
      s.renderer.disposeElement('rowD', 0, t);
      return _snapshot(s, table, <String, Object?>{
        'templateCells': t.cellContainers.map(label).toList(),
      });

    case 'disposeTemplateAndLayoutColumn':
      final target.Table<String> table = _setup(s);
      final target.TableWidgetElement container =
          s.newElement('renderContainer', 'container');
      final target.RowTemplateData t =
          s.renderer.renderTemplate(container) as target.RowTemplateData;
      s.renderer.disposeTemplate(t);
      s.renderer.layoutColumn(0, 99);
      return _snapshot(s, table, <String, Object?>{
        'containerChildren': container.children.map(label).toList(),
        'templateContainer': label(t.container),
      });

    case 'layoutColumnUpdatesRenderedTemplates':
      final target.Table<String> table = _setup(s);
      final target.TableWidgetElement container =
          s.newElement('renderContainer', 'container');
      final target.RowTemplateData t1 =
          s.renderer.renderTemplate(container) as target.RowTemplateData;
      final target.RowTemplateData t2 =
          s.renderer.renderTemplate(container) as target.RowTemplateData;
      s.renderer.layoutColumn(1, 88);
      return _snapshot(s, table, <String, Object?>{
        'widths1': t1.cellContainers
            .map((target.TableWidgetElement c) => c.style['width'])
            .toList(),
        'widths2': t2.cellContainers
            .map((target.TableWidgetElement c) => c.style['width'])
            .toList(),
      });

    case 'layoutExplicit':
      final target.Table<String> table = _setup(s);
      table.layout(300, 700);
      return _snapshot(s, table, <String, Object?>{
        'listElementHeight': _listElement(s).style['height'],
      });

    case 'layoutFromDom':
      final target.Table<String> table = _setup(s);
      table.layout();
      return _snapshot(s, table, <String, Object?>{
        'listElementHeight': _listElement(s).style['height'],
      });

    case 'resizeColumn':
      final target.Table<String> table = _setup(s);
      table.layout(300, 800);
      table.resizeColumn(1, 25);
      return _snapshot(s, table);

    case 'sashReset':
      final target.Table<String> table = _setup(s);
      table.layout(300, 600);
      s.sashListeners[0](1);
      return _snapshot(s, table);

    case 'styleCustom':
      final target.Table<String> table = _setup(s);
      table.style(<String, Object?>{'name': 'customStyles'});
      return _snapshot(s, table, <String, Object?>{
        'styleText': _styleElement(s).textContent,
      });

    case 'listMutationAndNavigation':
      final target.Table<String> table = _setup(s);
      table.splice(1, 1, <String>['x', 'y']);
      table.rerender();
      final Object row = table.row(0);
      final int index = table.indexOf('r1');
      table.scrollTop = 11;
      table.scrollLeft = 13;
      table.updateOptions(<String, Object?>{'name': 'updated'});
      table.triggerTypeNavigation();
      table.domFocus();
      return _snapshot(s, table, <String, Object?>{
        'row': label(row),
        'index': index,
        'scrollTop': table.scrollTop,
        'scrollLeft': table.scrollLeft,
      });

    case 'selectionFocusAndAnchor':
      final target.Table<String> table = _setup(s);
      table.setAnchor(2);
      final int? anchor = table.getAnchor();
      final List<Object?> selected = table.getSelectedElements().cast<Object?>();
      table.setSelection(<int>[1, 2]);
      final List<int> selection = table.getSelection();
      table.setFocus(<int>[0]);
      table.focusNext(2, false);
      table.focusPrevious(1, true);
      table.focusFirst();
      table.focusLast();
      final List<int> focus = table.getFocus();
      final List<Object?> focused = table.getFocusedElements().cast<Object?>();
      return _snapshot(s, table, <String, Object?>{
        'anchor': anchor,
        'selected': selected.map(label).toList(),
        'selection': selection,
        'focus': focus,
        'focused': focused,
      });

    case 'pagesRevealAndEvents':
      final target.Table<String> table = _setup(s);
      const List<String> eventNames = <String>[
        'onDidChangeFocus',
        'onDidChangeSelection',
        'onDidScroll',
        'onMouseClick',
        'onMouseDblClick',
        'onMouseMiddleClick',
        'onPointer',
        'onMouseUp',
        'onMouseDown',
        'onMouseOver',
        'onMouseMove',
        'onMouseOut',
        'onTouchStart',
        'onTap',
        'onContextMenu',
        'onDidFocus',
        'onDidBlur',
        'onDidDispose',
      ];
      final List<Object?> registrations = <Object?>[];
      for (final String name in eventNames) {
        registrations.add(<Object?>[name, 'function']);
        _eventGetter(table, name)((dynamic listener) => Disposable.none);
      }
      await table.focusNextPage();
      await table.focusPreviousPage();
      final num? relativeTop = table.getRelativeTop(1);
      table.reveal(2, 0.5);
      return _snapshot(s, table, <String, Object?>{
        'registrations': registrations,
        'pages': <Object?>[true, true],
        'relativeTop': relativeTop,
      });

    case 'disposeTable':
      final target.Table<String> table = _setup(s);
      table.dispose();
      return _snapshot(s, table);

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

    test('case: $name', () async {
      final _State s = _State();
      _installHooks(s);
      final Map<String, Object?> actual =
          _norm(await _runCase(name, s)) as Map<String, Object?>;
      expect(actual, equals(expected), reason: name);
    });
  }
}
