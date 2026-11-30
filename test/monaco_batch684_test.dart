// 1:1 replay of viewOverlays.ts: dynamic overlay dispatch, ViewOverlayLine
// caching, content/margin overlay sizing. Truth: batch684_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/view/view_overlays.dart'
    show
        ContentViewOverlays,
        MarginViewOverlays,
        ViewOverlayLine,
        ViewOverlays;
import 'package:semi_design_flutter/src/monaco/editor/common/core/string_builder.dart'
    show StringBuilder;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch684_truth.json').readAsStringSync())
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
  _Options(this.fontInfo, this.layoutInfo);
  final Object fontInfo;
  final Object layoutInfo;
  Object get(String key) => key == 'fontInfo' ? fontInfo : layoutInfo;
}

class _Configuration {
  _Configuration(this.options);
  final _Options options;
}

class _LayoutInfo {
  _LayoutInfo(this.contentWidth, this.contentLeft);
  final num contentWidth;
  final num contentLeft;
}

class _FontInfo {
  String get fontFamily => 'monospace';
  String get fontWeight => 'normal';
  num get fontSize => 14;
  String get fontFeatureSettings => '';
  String get fontVariationSettings => '';
  num get lineHeight => 19;
  num get letterSpacing => 0;
  String getMassagedFontFamily() => fontFamily;
}

class _FakeVisibleLines {
  _FakeVisibleLines(this.domNode, this.factory);
  final Object domNode;
  final Object factory;
  Object? lastViewport;
  bool onConfigurationChanged(dynamic e) => true;
  bool onFlushed(dynamic e) => false;
  bool onLinesChanged(dynamic e) => true;
  bool onLinesDeleted(dynamic e) => true;
  bool onLinesInserted(dynamic e) => true;
  bool onScrollChanged(dynamic e) => true;
  bool onTokensChanged(dynamic e) => false;
  bool onZonesChanged(dynamic e) => true;
  void renderLines(dynamic data) {
    lastViewport = data;
  }
}

Object createVisibleLines(dynamic context, Object factory) =>
    _FakeVisibleLines(_Node(), factory);

class _Context {
  _Context();
  num get contentWidth => 500;
  num get contentLeft => 70;
  _Configuration get configuration => _Configuration(
        _Options(
          _FontInfo(),
          _LayoutInfo(contentWidth, contentLeft),
        ),
      );
  void addEventHandler(Object handler) {}
  void removeEventHandler(Object handler) {}
}

class _Overlay {
  _Overlay(this.html, [this.should = true]);
  final String html;
  final bool should;
  int prepared = 0;
  int rendered = 0;
  bool shouldRender() => should;
  void prepareRender(dynamic ctx) => prepared++;
  void onDidRender() => rendered++;
  String render(int start, int line) => html;
  void dispose() {}
}

class _Node {
  final List<String> classes = <String>[];
  final Map<String, Object?> style = <String, Object?>{};
  num width = 0;
  num height = 0;
  void setClassName(String c) {
    classes
      ..clear()
      ..add(c);
  }

  void toggleClassName(String c, [bool? on]) {
    if (on == true && !classes.contains(c)) classes.add(c);
    if (on == false) classes.remove(c);
  }

  void setWidth(num v) => width = v;
  void setHeight(num v) => height = v;
  void setTop(num v) {}
  void setLineHeight(num v) {}
  Object get domNode => this;
}

class _ViewportData {
  _ViewportData(this.startLineNumber);
  final int startLineNumber;
}

class _RenderContext {
  _RenderContext(this.scrollWidth, this.scrollHeight);
  final num scrollWidth;
  final num scrollHeight;
  Object get viewportData => _ViewportData(1);
}

void main() {
  test('dynamic overlay dispatch', () {
    final ViewOverlays view = ViewOverlays(_Context(), createVisibleLines);
    final _Overlay a = _Overlay('<span>A</span>');
    final _Overlay b = _Overlay('<span>B</span>', false);
    view.addDynamicOverlay(a as dynamic);
    view.addDynamicOverlay(b as dynamic);
    view.prepareRender(<String, Object?>{});
    view.render(_RenderContext(800, 2000));
    expect(<String, Object?>{
      'prepared': <Object?>[a.prepared, b.prepared],
      'rendered': <Object?>[a.rendered, b.rendered],
      'focused': false,
    }, equals(_t['dynamicOverlays']));
  });

  test('overlay line caches rendered content', () {
    final ViewOverlayLine line = ViewOverlayLine(<dynamic>[
      _Overlay('<b>x</b>'),
      _Overlay('<i>y</i>'),
    ]);
    final StringBuilder sb = StringBuilder(100);
    final bool first = line.renderLine(1, 20, 19,
        _ViewportData(1), sb);
    final StringBuilder sb2 = StringBuilder(100);
    final bool second = line.renderLine(1, 20, 19,
        _ViewportData(1), sb2);
    expect(<String, Object?>{
      'first': first,
      'html': sb.build(),
      'second': second,
      'html2': sb2.build(),
    }, equals(_t['overlayLine']));
  });

  test('content and margin sizing', () {
    final ContentViewOverlays content = ContentViewOverlays(_Context(), createVisibleLines);
    content.render(_RenderContext(800, 2000));
    expect(<String, Object?>{
      'width': (content.getDomNode() as dynamic).domNode.width,
      'height': (content.getDomNode() as dynamic).domNode.height,
    }, equals(_t['contentWidth']));

    final MarginViewOverlays margin = MarginViewOverlays(_Context(), createVisibleLines);
    margin.render(_RenderContext(800, 2000000));
    expect(<String, Object?>{
      'width': (margin.getDomNode() as dynamic).domNode.width,
      'height': (margin.getDomNode() as dynamic).domNode.height,
      'classes': (margin.getDomNode() as dynamic).classes,
    }, equals(_t['margin']));
  });
}
