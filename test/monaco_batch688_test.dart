// 1:1 replay of glyphMargin.ts: decoration dedup rendering and widget
// add/set-position/remove. Truth: batch688_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/glyph_margin/glyph_margin.dart'
    as gm;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch688_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

class _Node {
  _Node() : style = <String, Object?>{};
  _Node? parentElement;
  final List<_Node> children = <_Node>[];
  final Map<String, Object?> attrs = <String, Object?>{};
  final Map<String, Object?> style;
  void appendChild(_Node n) {
    n.parentElement = this;
    children.add(n);
  }

  void remove() {
    if (parentElement != null) {
      parentElement!.children.remove(this);
      parentElement = null;
    }
  }

  void setAttribute(String k, Object? v) => attrs[k] = v;
}

class _FastNode {
  _FastNode(this.domNode);
  final _Node domNode;
  final Map<String, Object?> attrs = <String, Object?>{};
  void setClassName(String c) => attrs['className'] = c;
  void setPosition(String p) => attrs['position'] = p;
  void setTop(Object? v) => attrs['top'] = v;
  void setDisplay(String v) => attrs['display'] = v;
  void setWidth(Object? v) => attrs['width'] = v;
  void setHeight(Object? v) => attrs['height'] = v;
  void setLeft(Object? v) => attrs['left'] = v;
  void setAttribute(String k, Object? v) => domNode.setAttribute(k, v);
  void appendChild(_FastNode n) => domNode.appendChild(n.domNode);
}

class _LayoutInfo {
  _LayoutInfo(this.left, this.width, this.laneCount);
  final num left;
  final num width;
  final int laneCount;
  num get glyphMarginLeft => left;
  num get glyphMarginWidth => width;
  int get glyphMarginDecorationLaneCount => laneCount;
}

class _Options {
  _Options(this.values);
  final Map<String, Object?> values;
  Object? get(String key) => values[key];
}

class _Configuration {
  _Configuration(this.options);
  final _Options options;
}

class _Context {
  _Context()
      : options = _Options(<String, Object?>{
          'layoutInfo': _LayoutInfo(10, 20, 2),
          'lineHeight': 19,
          'glyphMargin': true,
        });
  final _Options options;
  Object get configuration => _Configuration(options);
  void addEventHandler(Object handler) {}
  void removeEventHandler(Object handler) {}
}

class _Preference {
  _Preference(this.lane, this.zIndex, this.range);
  final int lane;
  final int zIndex;
  final Range range;
}

class _Widget {
  _Widget()
      : _range = Range(1, 1, 1, 1),
        _node = _Node();
  final Range _range;
  final _Node _node;
  String getId() => 'w1';
  Object getDomNode() => _node;
  Object getPosition() => _Preference(1, 0, _range);
}

Object? jsonLines(List<gm.VisibleLineDecorationsToRender> lines) => lines
    .map((gm.VisibleLineDecorationsToRender line) => line
        .getDecorations()
        .map((gm.LineDecorationToRender d) => <String, Object?>{
              'className': d.className,
              'zIndex': d.zIndex,
              'tooltip': d.tooltip,
            })
        .toList())
    .toList();

void main() {
  setUp(() {
    gm.createElement = () => _Node();
    gm.createFastDomNode = (Object node) => _FastNode(node as _Node);
  });

  test('dedup overlay rendering', () {
    final gm.DedupOverlay overlay = gm.DedupOverlay();
    expect(jsonLines(overlay.renderLines(1, 3, <gm.DecorationToRender>[])),
        equals(_t['empty']));
    expect(
        jsonLines(overlay.renderLines(1, 3, <gm.DecorationToRender>[
          gm.DecorationToRender(1, 2, 'a', null, null),
          gm.DecorationToRender(2, 3, 'a', null, null),
        ])),
        equals(_t['sameClass']));
    expect(
        jsonLines(overlay.renderLines(1, 3, <gm.DecorationToRender>[
          gm.DecorationToRender(1, 3, 'b', 'tt', 5),
          gm.DecorationToRender(1, 2, 'a', null, null),
        ])),
        equals(_t['sorted']));
    expect(
        jsonLines(overlay.renderLines(1, 3, <gm.DecorationToRender>[
          gm.DecorationToRender(0, 10, 'c', null, 2),
        ])),
        equals(_t['clipped']));
  });

  test('widget management', () {
    final gm.GlyphMarginWidgets widgets = gm.GlyphMarginWidgets(_Context());
    final _Widget widget = _Widget();
    widgets.addWidget(widget);
    expect(<String, Object?>{
      'count': widgets.getWidgets().length,
      'ids': widgets.getWidgets().map((dynamic w) => w['widget'].getId()).toList(),
    }, equals(_t['addWidget']));
    final bool changed = widgets.setWidgetPosition(widget, _Preference(2, 0, Range(2, 1, 2, 1)));
    expect(<String, Object?>{
      'changed': changed,
      'lane': (widgets.getWidgets().first['preference'] as dynamic).lane,
    }, equals(_t['setWidgetPosition']));
    widgets.removeWidget(widget);
    expect(<String, Object?>{'count': widgets.getWidgets().length},
        equals(_t['removeWidget']));
  });
}
