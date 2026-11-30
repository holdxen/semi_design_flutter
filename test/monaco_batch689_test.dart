// 1:1 replay of decorationsOverviewRuler.ts lane layout, Settings equality
// and canvas render geometry. Truth: batch689_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/overview_ruler/decorations_overview_ruler.dart'
    as ov;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch689_truth.json').readAsStringSync())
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

class _Options {
  _Options(this.values);
  final Map<String, Object?> values;
  Object? get(String key) => values[key];
}

class _Config {
  _Config(this.options);
  final _Options options;
}

class _Color {
  _Color(this.value);
  final String value;
  _Color transparent(num a) => _Color('$value@$a');
  @override
  String toString() => value;
}

class _Theme {
  _Theme(this.type);
  final String type;
  Object? getColor(String id) => id == 'border' ? _Color('#fff') : null;
}

class _Minimap {
  _Minimap(this.enabled, this.side);
  final bool enabled;
  final String side;
}

class _LayoutInfo {
  _LayoutInfo(this.overviewRuler);
  final _Layout overviewRuler;
}

class _Layout {
  _Layout(this.top, this.right, this.width, this.height);
  final num top;
  final num right;
  final num width;
  final num height;
  num get glyphMarginLeft => 0;
}

Map<String, Object?> _values([int lanes = 3]) => <String, Object?>{
      'lineHeight': 19,
      'pixelRatio': 2,
      'overviewRulerLanes': lanes,
      'overviewRulerBorder': true,
      'hideCursorInOverviewRuler': false,
      'minimap': _Minimap(false, 'right'),
      'layoutInfo': _LayoutInfo(_Layout(0, 0, 30, 100)),
    };

_Config config([int lanes = 3]) => _Config(_Options(_values(lanes)));

class _Context {
  _Context(this.configuration, this.theme);
  final _Config configuration;
  final _Theme theme;
}

class _FastNode {
  _FastNode();
  final Map<String, Object?> attrs = <String, Object?>{};
  void setClassName(String v) => attrs['className'] = v;
  void setPosition(String v) => attrs['position'] = v;
  void setLayerHinting(bool v) => attrs['layerHinting'] = v;
  void setContain(String v) => attrs['contain'] = v;
  void setAttribute(String k, Object? v) => attrs[k] = v;
  void setTop(num v) => attrs['top'] = v;
  void setRight(num v) => attrs['right'] = v;
  void setWidth(num v) => attrs['width'] = v;
  void setHeight(num v) => attrs['height'] = v;
  void setCanvasWidth(num v) => attrs['canvasWidth'] = v;
  void setCanvasHeight(num v) => attrs['canvasHeight'] = v;
  void setCanvasPixelRatio(num v) => attrs['canvasPixelRatio'] = v;
}

class _Canvas {
  _Canvas() : ctx = _Ctx();
  int width = 0;
  int height = 0;
  final _Ctx ctx;
  Object getContext(String kind) => ctx;
}

class _Ctx {
  final List<List<Object?>> rects = <List<Object?>>[];
  Object? fillStyle;
  void clearRect(num a, num b, num c, num d) {}
  void fillRect(num x, num y, num w, num h) => rects.add(<Object?>[x, y, w, h]);
}

void main() {
  setUp(() {
    ov.createElement = () => _Canvas();
    ov.createFastDomNode = (Object node) => _FastNode();
  });

  test('lanes and equality', () {
    final ov.Settings s = ov.Settings(config(), _Theme('dark'));
    expect(<String, Object?>{
      'x': s.x,
      'w': s.w,
      'canvasWidth': s.canvasWidth,
      'canvasHeight': s.canvasHeight,
      'borderColor': s.borderColor,
    }, equals(_t['lanes3']));
    expect(<String, Object?>{
      'same': s.equals(ov.Settings(config(), _Theme('dark'))),
      'diff': s.equals(ov.Settings(config(2), _Theme('dark'))),
    }, equals(_t['equals']));
    final ov.Settings two = ov.Settings(config(2), _Theme('dark'));
    expect(<String, Object?>{'x': two.x, 'w': two.w}, equals(_t['lanes2']));
    final ov.Settings zero = ov.Settings(config(0), _Theme('dark'));
    expect(<String, Object?>{
      'canvasWidth': zero.canvasWidth,
      'canvasHeight': zero.canvasHeight,
      'w': zero.w,
    }, equals(_t['lanes0']));
  });

  test('render', () {
    final _Canvas canvas = _Canvas();
    ov.createElement = () => canvas;
    final ov.DecorationsOverviewRuler ruler = ov.DecorationsOverviewRuler(
        _Context(config(), _Theme('dark')));
    ruler.render(<String, Object?>{});
    expect(<String, Object?>{'rects': canvas.ctx.rects}, equals(_t['render']));
  });
}
