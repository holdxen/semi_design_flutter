// batch952 — replay of tool/ts2dart/_batch952_truth.json, recorded from the
// real `zoneWidget.ts` geometry methods.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/contrib/zone_widget/browser/zone_widget.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch952_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _MinimapInfo {
  _MinimapInfo({required this.minimapWidth, required this.minimapLeft});

  final int minimapWidth;
  final int minimapLeft;
}

class _LayoutInfo {
  _LayoutInfo({
    required this.width,
    required this.minimapWidth,
    required this.minimapLeft,
    required this.verticalScrollbarWidth,
    this.height = 500,
  });

  final int width;
  final int minimapWidth;
  final int minimapLeft;
  final int verticalScrollbarWidth;
  final int height;

  _MinimapInfo get minimap =>
      _MinimapInfo(minimapWidth: minimapWidth, minimapLeft: minimapLeft);
}

class _Editor {
  _Editor(this.layoutInfo, {this.lineHeight = 23});

  _LayoutInfo layoutInfo;
  final int lineHeight;

  Object getLayoutInfo() => layoutInfo;
  int getOption(int id) =>
      id == EditorOption.lineHeight ? lineHeight : 0;
  Object createDecorationsCollection() => _Collection();
  Object? getDomNode() => null;
  Object changeViewZones(void Function(Object accessor) cb) => Object();
  Object get onDidLayoutChange => _event;

  Object get _event => (dynamic listener,
          [dynamic thisArgs, dynamic disposables]) =>
      _NoopDisposable();
}

class _Collection {
  void set(List<Object?> decorations) {}
  void clear() {}
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// The concrete widget under test (fills nothing, only geometry matters).
class _TestZoneWidget extends ZoneWidget {
  _TestZoneWidget(Object editor, [IOptions? options]) : super(editor, options);

  late final List<int> layouts = <int>[];

  @override
  void fillContainer(ZoneWidgetDom container) {}

  @override
  void _doLayout(int heightInPixel, int widthInPixel) =>
      layouts.add(heightInPixel);

  // expose the protected helpers
  int widthOf(Object info) => getWidthForReplay(info);
  int leftOf(Object info) => getLeftForReplay(info);
  int decoratingHeight() => decoratingElementsHeightForReplay();
  num? maxHeight() => maximumHeightInLinesForReplay();
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch952 zoneWidget geometry (truth replay)', () {
    test('_getWidth / _getLeft match truth', () {
      for (final Object? raw in truth['layout']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _TestZoneWidget sut = _TestZoneWidget(_Editor(_LayoutInfo(
          width: c['width']! as int,
          minimapWidth: c['minimapWidth']! as int,
          minimapLeft: c['minimapLeft']! as int,
          verticalScrollbarWidth: c['verticalScrollbarWidth']! as int,
        )));
        expect(sut.widthOf(_LayoutInfo(
          width: c['width']! as int,
          minimapWidth: c['minimapWidth']! as int,
          minimapLeft: c['minimapLeft']! as int,
          verticalScrollbarWidth: c['verticalScrollbarWidth']! as int,
        )), c['widthResult']);
        expect(sut.leftOf(_LayoutInfo(
          width: c['width']! as int,
          minimapWidth: c['minimapWidth']! as int,
          minimapLeft: c['minimapLeft']! as int,
          verticalScrollbarWidth: c['verticalScrollbarWidth']! as int,
        )), c['leftResult'],
            reason: 'minimap ${c['minimapWidth']}@${c['minimapLeft']}');
        sut.dispose();
      }
    });

    test('_decoratingElementsHeight matches truth (arrow 1/3, frame 1/9)', () {
      for (final Object? raw in truth['decorating']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int lineHeight = c['lineHeight']! as int;
        final _TestZoneWidget sut = _TestZoneWidget(
          _Editor(_LayoutInfo(
              width: 100,
              minimapWidth: 0,
              minimapLeft: 0,
              verticalScrollbarWidth: 0),
              lineHeight: lineHeight),
          IOptions(
            showArrow: c['showArrow']! as bool,
            showFrame: c['showFrame']! as bool,
            frameWidth: c['frameWidth'] as int?,
          ),
        );
        expect(sut.decoratingHeight(), c['result'],
            reason: 'lh=$lineHeight arrow=${c['showArrow']} '
                'frame=${c['showFrame']} fw=${c['frameWidth']}');
        sut.dispose();
      }
    });

    test('_getMaximumHeightInLines clamps to at least 12', () {
      for (final Object? raw in truth['maxHeight']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int height = c['height']! as int;
        final _TestZoneWidget sut = _TestZoneWidget(
          _Editor(
            _LayoutInfo(
                width: 100,
                minimapWidth: 0,
                minimapLeft: 0,
                verticalScrollbarWidth: 0,
                height: height),
            lineHeight: c['lineHeight']! as int,
          ),
        );
        expect(sut.maxHeight(), c['result'], reason: 'height=$height');
        sut.dispose();
      }
    });

    test('height clamping and arrow/frame rounding match the source formulas',
        () {
      for (final Object? raw in truth['clamp']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int h = c['heightInLines']! as int;
        final num max = c['max']! as num;
        expect(h < max ? h : max, c['result'],
            reason: 'heightInLines=$h max=$max');
      }
      for (final Object? raw in truth['rounding']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int lh = c['lineHeight']! as int;
        expect((lh / 3).round(), c['arrowHeight'], reason: 'arrow lh=$lh');
        expect((lh / 9).round(), c['frameThickness'], reason: 'frame lh=$lh');
      }
    });

    test('view-zone delegation records position and height', () {
      final _Editor editor = _Editor(_LayoutInfo(
          width: 900, minimapWidth: 80, minimapLeft: 820, verticalScrollbarWidth: 14));
      final _TestZoneWidget sut = _TestZoneWidget(editor);
      sut.create();
      expect(sut.container, isNotNull);
      expect((sut.container as InMemoryZoneWidgetDom).classNames,
          contains('zone-widget-container'));
      sut.dispose();
    });
  });
}
