// batch960 — replay of tool/ts2dart/_batch960_truth.json, recorded from the
// real `minimap.ts` `MinimapLayout` geometry.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/minimap/minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch960_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _ViewLayout implements IViewLayoutForMinimap {
  @override
  int getVerticalOffsetForLineNumber(int lineNumber, [bool includeViewZones = true]) =>
      (lineNumber - 1) * 20;
  @override
  int getVerticalOffsetAfterLineNumber(int lineNumber,
          [bool includeViewZones = true]) =>
      lineNumber * 20 + (includeViewZones ? 200 : 0);
  @override
  int getLineHeightForLineNumber(int lineNumber) => 20;
}

MinimapLayout _layout() => const MinimapLayout(
      500, // scrollTop
      5000, // scrollHeight
      true, // sliderNeeded
      0.25, // computedSliderRatio
      100, // sliderTop
      50, // sliderHeight
      2, // topPaddingLineCount
      10, // startLineNumber
      100, // endLineNumber
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch960 minimap MinimapLayout (truth replay)', () {
    test('getDesiredScrollTopFromDelta matches truth', () {
      final MinimapLayout sut = _layout();
      for (final Object? raw
          in truth['getDesiredScrollTopFromDelta']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(sut.getDesiredScrollTopFromDelta(c['delta']! as num),
            c['result'],
            reason: 'delta=${c['delta']}');
      }
    });

    test('getDesiredScrollTopFromTouchLocation matches truth', () {
      final MinimapLayout sut = _layout();
      for (final Object? raw
          in truth['getDesiredScrollTopFromTouchLocation']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(sut.getDesiredScrollTopFromTouchLocation(c['pageY']! as num),
            c['result'],
            reason: 'pageY=${c['pageY']}');
      }
    });

    test('intersectWithViewport matches truth', () {
      final MinimapLayout sut = _layout();
      for (final Object? raw
          in truth['intersectWithViewport']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final (int, int)? actual = sut.intersectWithViewport(
            Range(c['s']! as int, 1, c['e']! as int, 1));
        final Object? expected = c['result'];
        if (expected == null) {
          expect(actual, isNull, reason: c['name']! as String);
        } else {
          final List<Object?> pair = expected as List<Object?>;
          expect(actual, (pair[0]! as int, pair[1]! as int),
              reason: c['name']! as String);
        }
      }
    });

    test('getYForLineNumber matches truth', () {
      final MinimapLayout sut = _layout();
      for (final Object? raw
          in truth['getYForLineNumber']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(
          sut.getYForLineNumber(
              c['lineNumber']! as int, c['minimapLineHeight']! as num),
          c['result'],
          reason: 'line=${c['lineNumber']} lh=${c['minimapLineHeight']}',
        );
      }
    });

    test('getZoneFreeScrollPosition and its inverse match truth', () {
      for (final Object? raw in truth['zoneFree']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int scrollTop = c['scrollTop']! as int;
        final int scrollHeight = c['scrollHeight']! as int;
        final int viewportHeight = c['viewportHeight']! as int;
        final ({int scrollTop, int scrollHeight}) actual =
            MinimapLayout.getZoneFreeScrollPosition(
          viewLayout: _ViewLayout(),
          lineCount: c['lineCount']! as int,
          lineHeight: c['lineHeight']! as int,
          paddingTop: c['paddingTop']! as int,
          viewportStartLineNumber: c['viewportStartLineNumber']! as int,
          viewportHeight: viewportHeight,
          scrollTop: scrollTop,
          scrollHeight: scrollHeight,
        );
        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(actual.scrollTop, expected['scrollTop'],
            reason: 'scrollTop=$scrollTop');
        expect(actual.scrollHeight, expected['scrollHeight'],
            reason: 'scrollTop=$scrollTop');

        final int inverse =
            MinimapLayout.getScrollTopFromZoneFreeScrollTop(
          viewLayout: _ViewLayout(),
          lineCount: c['lineCount']! as int,
          lineHeight: c['lineHeight']! as int,
          paddingTop: c['paddingTop']! as int,
          viewportHeight: viewportHeight,
          zoneFreeScrollTop: actual.scrollTop,
          scrollHeight: scrollHeight,
        );
        expect(inverse, c['inverse'],
            reason: 'inverse for scrollTop=$scrollTop');
      }
    });

    test('scrollEquals compares scrollTop and scrollHeight only', () {
      final MinimapLayout a = _layout();
      const MinimapLayout sameScroll = MinimapLayout(
          500, 5000, false, 0.5, 0, 0, 0, 1, 2);
      expect(a.scrollEquals(sameScroll), isTrue);

      const MinimapLayout different = MinimapLayout(
          501, 5000, true, 0.25, 100, 50, 2, 10, 100);
      expect(a.scrollEquals(different), isFalse);
    });

    test('MinimapOptions equality matches truth', () {
      MinimapOptions opts({
        bool renderMinimap = true,
        String size = 'proportional',
        int paddingTop = 2,
        int paddingBottom = 2,
        int lineHeight = 19,
        int minimapLeft = 800,
        int minimapWidth = 100,
        num foregroundAlpha = 0.8,
      }) =>
          MinimapOptions(
            renderMinimap: renderMinimap,
            size: size,
            minimapHeightIsEditorHeight: false,
            scrollBeyondLastLine: false,
            paddingTop: paddingTop,
            paddingBottom: paddingBottom,
            showSlider: true,
            autohide: false,
            pixelRatio: 1,
            typicalHalfwidthCharacterWidth: 10,
            lineHeight: lineHeight,
            minimapLeft: minimapLeft,
            minimapWidth: minimapWidth,
            minimapHeight: 100,
            canvasInnerWidth: 100,
            canvasInnerHeight: 200,
            canvasOuterWidth: 100,
            canvasOuterHeight: 200,
            isSampling: false,
            editorHeight: 600,
            fontScale: 1,
            minimapLineHeight: 2,
            minimapCharWidth: 1,
            sectionHeaderFontSize: 8,
            sectionHeaderLetterSpacing: 0.5,
            sectionHeaderFontColor: null,
            defaultBackgroundColor: null,
            backgroundColor: null,
            foregroundAlpha: foregroundAlpha,
          );

      for (final Object? raw in truth['optionsEquals']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final MinimapOptions other = switch (name) {
          'same' => opts(),
          'padding' => opts(paddingTop: 3),
          'size' => opts(size: 'fill'),
          'alpha' => opts(foregroundAlpha: 0.5),
          _ => opts(),
        };
        expect(opts().equalsOptions(other), c['result'], reason: name);
      }
    });

    test('constructing a layout keeps every input field', () {
      final MinimapLayout sut = _layout();
      expect(sut.scrollTop, 500);
      expect(sut.scrollHeight, 5000);
      expect(sut.sliderNeeded, isTrue);
      expect(sut.computedSliderRatio, 0.25);
      expect(sut.sliderTop, 100);
      expect(sut.sliderHeight, 50);
      expect(sut.topPaddingLineCount, 2);
      expect(sut.startLineNumber, 10);
      expect(sut.endLineNumber, 100);
    });
  });
}
