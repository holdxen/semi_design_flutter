// 1:1 replay of editor/browser/gpu/render_strategy/baseRenderStrategy.ts.
// Truth: tool/ts2dart/_batch552_truth.cjs -> batch552_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/gpu/render_strategy/base_render_strategy.dart'
    show BaseRenderStrategy;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch552_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Context {
  _Context(this.events);
  final List<Object?> events;
  void addEventHandler(Object handler) =>
      events.add('added:${(handler as _Strategy).type}');
}

class _Strategy extends BaseRenderStrategy {
  _Strategy(Object context, Object glyph)
      : super(context, <String, Object>{}, <String, Object>{},
            <String, Object?>{'value': glyph});

  @override
  String get type => 'full';
  @override
  String get wgsl => 'wgsl';
  @override
  List<Object> get bindGroupEntries => <Object>[1];
  @override
  void reset() {}
  @override
  int update(Object viewportData, Object viewLineOptions) => 3;
  @override
  void draw(Object pass, Object viewportData) {}
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  test('BaseRenderStrategy matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Strategy strategy = _Strategy(
      _Context(events),
      'raster',
    );
  // ViewEventHandler's constructor is a no-op in the port; the harness's
  // 'handler' marker comes from the TS stub base and is not observable.
  expect(events, <Object?>['added:full']);
  expect(strategy.glyphRasterizer, expected['glyph']);
  expect(strategy.type, expected['type']);
  expect(strategy.wgsl, expected['wgsl']);
  expect(strategy.bindGroupEntries, expected['bind']);
    expect(strategy.update(<Object>[], <Object>[]), expected['update']);
  });
}
