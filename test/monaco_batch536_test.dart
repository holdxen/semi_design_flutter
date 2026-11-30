// 1:1 replay of editor/browser/view_parts/overlay_widgets/overlayWidgets.ts.
// Truth: tool/ts2dart/_batch536_truth.cjs -> batch536_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' show IDomNodePagePosition;
import '../lib/src/monaco/editor/browser/view_parts/overlay_widgets/overlay_widgets.dart'
    show
        IOverlayWidget,
        IOverlayWidgetElement,
        IOverlayWidgetNode,
        IOverlayWidgetPosition,
        OverlayWidgetsEnvironment,
        ViewOverlayWidgets;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch536_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Element implements IOverlayWidgetElement {
  _Element(this.calls, [this.id = '']);
  final List<Object?> calls;
  final String id;
  @override
  final Map<String, Object?> style = <String, Object?>{};
  @override
  int get clientHeight => 20;
  @override
  int get clientWidth => 30;
  @override
  Object? parentElement;
  @override
  void remove() => calls.add('nodeRemove');
}

class _Node implements IOverlayWidgetNode {
  _Node(this._element);
  final _Element _element;
  @override
  IOverlayWidgetElement get domNode => _element;
  @override
  void setAttribute(String name, String value) =>
      _element.calls.add(['attr', name, value]);
  @override
  void setClassName(String className) =>
      _element.calls.add(['className', className]);
  @override
  void setPosition(String value) => _element.calls.add(['position', value]);
  @override
  void setTop(Object value) => _element.calls.add(['top', value]);
  @override
  void setLeft(Object value) => _element.calls.add(['left', value]);
  @override
  void setRight(Object value) => _element.calls.add(['right', value]);
  @override
  void setWidth(Object value) => _element.calls.add(['width', value]);
  @override
  void appendChild(IOverlayWidgetNode child) =>
      _element.calls.add(['append', child.domNode]);
}

class _Coordinates {
  const _Coordinates(this.top, this.left);
  final num top;
  final num left;
}

class _Widget implements IOverlayWidget {
  _Widget(this.id, this.element, this.minWidth, this.allowEditorOverflow);
  final String id;
  final _Element element;
  final num minWidth;
  @override
  final bool allowEditorOverflow;
  @override
  String getId() => id;
  @override
  Object getDomNode() => element;
  @override
  num? getMinContentWidthInPx() => minWidth;
}

class _ViewLayout {
  _ViewLayout(this.events);
  final List<Object?> events;
  void setOverlayWidgetsMinWidth(num width) => events.add('minWidth:$width');
}

class _Options {
  _Options(this.events, this.layoutInfo);
  final List<Object?> events;
  final Object layoutInfo;
  Object? get(int id) {
    if (id == EditorOption.layoutInfo) return layoutInfo;
    if (id == EditorOption.allowOverflow) return true;
    if (id == EditorOption.fixedOverflowWidgets) return true;
    return null;
  }
}

class _Context {
  _Context(this.events);
  final List<Object?> events;
  late _Options options;
  late _ViewLayout viewLayout;
  _Context get configuration => this;
}

Map<String, Object> _layoutInfo({
  required int verticalScrollbarWidth,
  required int minimapWidth,
  required int horizontalScrollbarHeight,
  required int height,
  required int width,
}) =>
    <String, Object>{
      'verticalScrollbarWidth': verticalScrollbarWidth,
      'minimap': <String, Object>{'minimapWidth': minimapWidth},
      'horizontalScrollbarHeight': horizontalScrollbarHeight,
      'height': height,
      'width': width,
    };

class _RecordingView extends ViewOverlayWidgets {
  _RecordingView(Object context, IOverlayWidgetNode viewDomNode,
      OverlayWidgetsEnvironment env, this.events)
      : super(context, viewDomNode, env);
  final List<Object?> events;
  @override
  void setShouldRender() {
    events.add('shouldRender');
    super.setShouldRender();
  }
}

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((Object? k, Object? v) => MapEntry<String, Object?>(
        k as String, v is List ? v.first : _norm(v)));
  }
  return value;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ViewOverlayWidgets matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Context context = _Context(events);
    context.options = _Options(events, _layoutInfo(
      verticalScrollbarWidth: 10,
      minimapWidth: 20,
      horizontalScrollbarHeight: 5,
      height: 500,
      width: 800,
    ));
    context.viewLayout = _ViewLayout(events);
    final OverlayWidgetsEnvironment env = OverlayWidgetsEnvironment(
      createNode: (Object element) => _Node(element as _Element),
      createElement: () => _Element(<Object?>[]),
      getPagePosition: (Object node) => IDomNodePagePosition(
          top: 11, left: 13, width: 100, height: 200),
    );
    final _Node viewDomNode = _Node(_Element(<Object?>[]));
    final ViewOverlayWidgets view =
        _RecordingView(context, viewDomNode, env, events);

    final List<_Widget> widgets = <_Widget>[];
    for (int i = 0; i < 4; i++) {
      final _Element element = _Element(<Object?>[], 'w$i');
      widgets.add(_Widget('w$i', element, (i + 1) * 10, i >= 2));
    }
    final List<Object?> positions = <Object?>[
      0,
      1,
      2,
      const _Coordinates(7, 9),
    ];
    final List<int?> stacks = <int?>[null, 0, 1, null];
    for (int i = 0; i < widgets.length; i++) {
      view.addWidget(widgets[i]);
      view.setWidgetPosition(
          widgets[i],
          IOverlayWidgetPosition(positions[i], stacks[i]));
    }
    expect(events, _norm(expected['add']), reason: 'add');

    events.clear();
    view.prepareRender(null);
    view.render(null);
    final List<Object?> rendered = <Object?>[
      for (final _Widget w in widgets) <Object?>[w.id, w.element.calls],
    ];
    expect(_norm(rendered), _norm(expected['render']), reason: 'render');
    expect(events, isEmpty, reason: 'render events');

    events.clear();
    context.options = _Options(events, _layoutInfo(
      verticalScrollbarWidth: 11,
      minimapWidth: 22,
      horizontalScrollbarHeight: 6,
      height: 501,
      width: 801,
    ));
    expect(view.onConfigurationChanged(const <String, Object?>{}), isTrue);
    expect(events, _norm(expected['config']), reason: 'config');

    events.clear();
    view.removeWidget(widgets[2]);
    expect(events, _norm(expected['remove']), reason: 'remove');
    view.dispose();
  });
}
