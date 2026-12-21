import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_overview_ruler.dart';

void main() {
  const Size size = Size(12, 400);

  test('the slider ends exactly at the bottom when scrolled to the bottom', () {
    // scrollBeyondLastLine adds viewportHeight - lineHeight to the content
    // height; the state's contentHeight already includes it.
    const double contentHeight = 4380;
    const double viewportHeight = 400;
    const double maxScrollTop = contentHeight - viewportHeight;

    final Rect slider = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: contentHeight,
      viewportHeight: viewportHeight,
      scrollTop: maxScrollTop,
    );

    expect(slider.top, greaterThanOrEqualTo(0));
    expect(slider.bottom, lessThanOrEqualTo(size.height));
    expect(slider.bottom, closeTo(size.height, 0.001));
  });

  test('the slider is at the top at offset zero', () {
    final Rect slider = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: 4380,
      viewportHeight: 400,
      scrollTop: 0,
    );
    expect(slider.top, 0);
    expect(slider.bottom, lessThanOrEqualTo(size.height));
  });

  test('no slider without content', () {
    expect(
      DiffOverviewPainter.sliderRect(
        size: size,
        contentHeight: 0,
        viewportHeight: 400,
        scrollTop: 0,
      ),
      Rect.zero,
    );
  });

  test('a very long document keeps the minimum slider inside the ruler', () {
    // The proportional height here is 1.6px (< the 8px minimum); the slider
    // must still stop at the ruler's bottom edge, not spill past it.
    const double contentHeight = 100000;
    const double viewportHeight = 400;

    final Rect slider = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: contentHeight,
      viewportHeight: viewportHeight,
      scrollTop: contentHeight - viewportHeight,
    );

    expect(slider.height, 8);
    expect(slider.bottom, closeTo(size.height, 0.001));
    expect(slider.bottom, lessThanOrEqualTo(size.height));
  });

  test('the minimum-sized slider uses the same full travel as dragging', () {
    final Rect slider = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: 100000,
      viewportHeight: 400,
      scrollTop: (100000 - 400) / 2,
    );
    expect(slider.center.dy, size.height / 2);
  });

  test('the slider never escapes the ruler for any scroll position', () {
    const double contentHeight = 100000;
    for (final double scrollTop in <double>[
      0,
      1,
      contentHeight / 2,
      contentHeight - 400,
      contentHeight * 2,
    ]) {
      final Rect slider = DiffOverviewPainter.sliderRect(
        size: size,
        contentHeight: contentHeight,
        viewportHeight: 400,
        scrollTop: scrollTop,
      );
      expect(slider.top, greaterThanOrEqualTo(0));
      expect(slider.height, greaterThanOrEqualTo(0));
      expect(slider.bottom, lessThanOrEqualTo(size.height));
    }
  });
}
