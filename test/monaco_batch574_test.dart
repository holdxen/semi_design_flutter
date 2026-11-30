// 1:1 replay of editor/browser/view_parts/rulers_gpu/rulersGpu.ts.
// Truth: tool/ts2dart/_batch574_truth.cjs -> batch574_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/color.dart' show Color, RGBA;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/browser/view_parts/rulers_gpu/rulers_gpu.dart'
    show IRectangleShape, IViewGpuContext, RulersGpu;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch574_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Options {
  _Options(this.rulers, this.themeColor);
  List<dynamic> rulers;
  final Color? themeColor;
  Object? get(int id) =>
      id == EditorOption.rulers ? rulers : const _FontInfo(8);
}

class _Context {
  _Context(this.options);
  final _Options options;
  Object get configuration => this;
}

class _Ruler {
  _Ruler(this.column, [this.color]);
  final int column;
  final String? color;
}

class _FontInfo {
  const _FontInfo(this.typicalHalfwidthCharacterWidth);
  final num typicalHalfwidthCharacterWidth;
}

class _Shape implements IRectangleShape {
  _Shape(this.id, this.events);
  final int id;
  final List<Object?> events;
  @override
  void setRaw(List<Object?> data) => events.add(<Object?>['setRaw', ...data]);
  @override
  void dispose() => events.add('dispose:$id');
}

class _Gpu implements IViewGpuContext {
  _Gpu(this.events, this.dpr);
  final List<Object?> events;
  final num dpr;
  int _count = 0;
  @override
  Object readDevicePixelRatio() => dpr;
  @override
  IRectangleShape register(List<Object?> data) {
    final _Shape shape = _Shape(_count++, events);
    events.add(<Object?>['register', ...data]);
    return shape;
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('rulers gpu matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Options options = _Options(<dynamic>[
      _Ruler(10),
      _Ruler(20, '#ff0000'),
    ], Color(RGBA(10, 20, 30, 1)));
    final _Context context = _Context(options);
    final RulersGpu view = RulersGpu(context, _Gpu(events, 2));
    expect(events, expected['initial']);

    events.clear();
    view.onConfigurationChanged(const <String, Object?>{});
    expect(events, expected['config']);

    events.clear();
    options.rulers = <dynamic>[
      _Ruler(10),
    ];
    view.onConfigurationChanged(const <String, Object?>{});
    expect(events, expected['shrink']);

    final List<Object?> singleEvents = <Object?>[];
    RulersGpu(
        _Context(_Options(<dynamic>[
          _Ruler(5)
        ], Color(RGBA(10, 20, 30, 1)))),
        _Gpu(singleEvents, 1));
    expect(singleEvents, expected['single']);
  });
}
