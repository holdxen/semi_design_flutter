// Behaviour matrix for line height derivation and the visible-row window.
//
// The rules come from `BareFontInfo._create`. They matter more than they look:
// the editor's entire virtualisation story depends on the row height being fixed
// and integral, so a "helpful" rounding change here would break scrolling maths
// everywhere else.
import 'package:flutter/painting.dart' show TextStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';

void main() {
  group('golden ratio default', () {
    test('lineHeight 0 selects the platform ratio', () {
      // Assert against the platform's own ratio so the test is portable — the
      // two Monaco values give different results for most font sizes.
      final double ratio = goldenLineHeightRatio;
      expect(
        resolveLineHeight(fontSize: 12, lineHeight: 0),
        (12 * ratio).roundToDouble(),
        reason: '12 * $ratio',
      );
    });

    test('null behaves like 0', () {
      expect(
        resolveLineHeight(fontSize: 12, lineHeight: null),
        resolveLineHeight(fontSize: 12, lineHeight: 0),
      );
    });

    test('the ratio is one of the two Monaco values', () {
      expect(goldenLineHeightRatio, anyOf(1.5, 1.35));
    });
  });

  group('em interpretation', () {
    test('a value below 8 is a multiplier of fontSize', () {
      // 1.4 * 13 = 18.2 -> rounded to 18.
      expect(resolveLineHeight(fontSize: 13, lineHeight: 1.4), 18);
    });

    test('exactly 8 is a pixel value, not an em', () {
      expect(resolveLineHeight(fontSize: 20, lineHeight: 8), 8);
    });

    test('7.9 is still an em', () {
      // 7.9 * 20 = 158.
      expect(resolveLineHeight(fontSize: 20, lineHeight: 7.9), 158);
    });
  });

  group('pixel values and clamping', () {
    test('a pixel value is used as-is, rounded', () {
      expect(resolveLineHeight(fontSize: 14, lineHeight: 19), 19);
      expect(resolveLineHeight(fontSize: 14, lineHeight: 19.4), 19);
      expect(resolveLineHeight(fontSize: 14, lineHeight: 19.6), 20);
    });

    test('the result never goes below the 8px minimum', () {
      // Tiny font sizes would otherwise produce unusable rows.
      expect(resolveLineHeight(fontSize: 1, lineHeight: 0), 8);
      expect(resolveLineHeight(fontSize: 2, lineHeight: 2), 8);
    });

    test('the minimum is 8', () {
      expect(minimumLineHeight, 8);
    });
  });

  group('zoom', () {
    test('the multiplier scales the resolved height', () {
      expect(
        resolveLineHeight(fontSize: 14, lineHeight: 20, zoomLevelMultiplier: 2),
        40,
      );
    });

    test('the multiplier applies after the minimum clamp', () {
      // 8 minimum, then doubled.
      expect(
        resolveLineHeight(fontSize: 1, lineHeight: 0, zoomLevelMultiplier: 2),
        16,
      );
    });
  });

  group('EditorLineMetrics', () {
    test('resolve keeps fontSize raw and lineHeight scaled', () {
      final EditorLineMetrics m = EditorLineMetrics.resolve(
        fontSize: 14,
        lineHeight: 20,
        measuredCharWidth: 8,
        zoomLevelMultiplier: 1.5,
      );
      expect(m.fontSize, 21, reason: '14 * 1.5');
      expect(m.lineHeight, 30, reason: '20 * 1.5');
      expect(m.charWidth, 8);
    });

    test('zoomed line height truncates like FontInfo', () {
      final EditorLineMetrics m = EditorLineMetrics.resolve(
        fontSize: 14,
        lineHeight: 21,
        measuredCharWidth: 8,
        zoomLevelMultiplier: 1.1,
      );
      expect(m.lineHeight, 23);
    });

    test('geometry equality ignores fontSize and letterSpacing', () {
      const EditorLineMetrics a = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      const EditorLineMetrics b = EditorLineMetrics(
        fontSize: 15,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 1,
      );

      expect(a.sameGeometry(b), isTrue);
      expect(a == b, isFalse);
    });

    test('geometry equality is false when the height differs', () {
      const EditorLineMetrics a = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      const EditorLineMetrics b = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 21,
        charWidth: 8,
        letterSpacing: 0,
      );
      expect(a.sameGeometry(b), isFalse);
    });
  });

  group('visible row window', () {
    const EditorLineMetrics metrics = EditorLineMetrics(
      fontSize: 14,
      lineHeight: 20,
      charWidth: 8,
      letterSpacing: 0,
    );

    test('the first row contains the scroll offset', () {
      final range = metrics.visibleRowRange(
        scrollTop: 0,
        viewportHeight: 100,
        totalLines: 1000,
      );
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 5, reason: '100px / 20px, inclusive');
    });

    test('scrolling by a partial row still includes it', () {
      final range = metrics.visibleRowRange(
        scrollTop: 10,
        viewportHeight: 40,
        totalLines: 1000,
      );
      // 10/20 = 0.5 -> first row 1; (10+40)/20 = 2.5 -> ceil 3.
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 3);
    });

    test('scrolling a whole row advances the window', () {
      final range = metrics.visibleRowRange(
        scrollTop: 20,
        viewportHeight: 40,
        totalLines: 1000,
      );
      expect(range.startLineNumber, 2);
      expect(range.endLineNumber, 3);
    });

    test('the window clamps to the document end', () {
      final range = metrics.visibleRowRange(
        scrollTop: 380,
        viewportHeight: 100,
        totalLines: 20,
      );
      expect(range.startLineNumber, 20);
      expect(range.endLineNumber, 20);
    });

    test('a document shorter than the viewport shows every line', () {
      final range = metrics.visibleRowRange(
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 3,
      );
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 3);
    });

    test('an empty document reports a single row', () {
      final range = metrics.visibleRowRange(
        scrollTop: 0,
        viewportHeight: 100,
        totalLines: 0,
      );
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 1);
    });

    test('a negative scroll offset is clamped away', () {
      final range = metrics.visibleRowRange(
        scrollTop: -50,
        viewportHeight: 40,
        totalLines: 100,
      );
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, greaterThanOrEqualTo(1));
    });
  });

  group('geometry helpers', () {
    const EditorLineMetrics metrics = EditorLineMetrics(
      fontSize: 14,
      lineHeight: 20,
      charWidth: 8,
      letterSpacing: 0,
    );

    test('rowTop is zero-based on the fixed height', () {
      expect(metrics.rowTop(1), 0);
      expect(metrics.rowTop(2), 20);
      expect(metrics.rowTop(100), 1980);
    });

    test('rowAtContentY inverts rowTop', () {
      expect(metrics.rowAtContentY(0), 1);
      expect(metrics.rowAtContentY(19.9), 1);
      expect(metrics.rowAtContentY(20), 2);
      expect(metrics.rowAtContentY(-5), 1);
    });

    test('contentHeight is rows times height', () {
      expect(metrics.contentHeight(10), 200);
      expect(metrics.contentHeight(0), 0);
    });
  });

  group('EditorLineWidget.fromMetrics', () {
    test('uses the resolved height as the row height', () {
      const EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 24,
        charWidth: 8,
        letterSpacing: 0,
      );
      final EditorLineWidget widget = EditorLineWidget.fromMetrics(
        line: const EditorLine(lineNumber: 1, text: 'x'),
        style: const TextStyle(fontSize: 14),
        metrics: metrics,
      );
      expect(widget.lineHeight, 24);
    });

    test('resolved from a golden-ratio config', () {
      final EditorLineMetrics metrics = EditorLineMetrics.resolve(
        fontSize: 14,
        lineHeight: null,
        measuredCharWidth: 8,
      );
      final EditorLineWidget widget = EditorLineWidget.fromMetrics(
        line: const EditorLine(lineNumber: 1, text: 'x'),
        style: const TextStyle(fontSize: 14),
        metrics: metrics,
      );
      // 14 * ratio, rounded; either ratio lands on 19 or 21.
      expect(widget.lineHeight, anyOf(19, 21));
    });
  });
}
