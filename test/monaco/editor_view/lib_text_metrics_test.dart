import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  test('character width uses the n sample and includes letterSpacing', () {
    final double base = measureCharWidth(fontSize: 14, fontFamily: 'monospace');
    final double spaced = measureCharWidth(
      fontSize: 14,
      fontFamily: 'monospace',
      letterSpacing: 2,
    );
    expect(spaced - base, closeTo(2, 0.5));
  });

  test('digit width includes letterSpacing', () {
    final double base = measureDigitWidth(
      fontSize: 14,
      fontFamily: 'monospace',
    );
    final double spaced = measureDigitWidth(
      fontSize: 14,
      fontFamily: 'monospace',
      letterSpacing: 1.5,
    );
    expect(spaced - base, closeTo(1.5, 0.5));
  });
}
