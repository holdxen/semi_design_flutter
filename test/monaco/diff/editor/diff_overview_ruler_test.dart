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
}
