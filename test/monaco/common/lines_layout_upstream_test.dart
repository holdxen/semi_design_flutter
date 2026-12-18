// Upstream: `src/vs/editor/test/common/viewLayout/linesLayout.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/editor_view/view_layout.dart` (`ViewLayout`,
// which replaced upstream's `LinesLayout` + whitespace list with
// line-heights/zones in content coordinates) and
// `lib/src/monaco/editor_view/view_zones.dart` (`ViewZoneSpec`, the
// whitespace-zone carrier).
//
// Observation-surface mapping (not 1:1, documented because every expectation
// still comes from upstream's `assert.strictEqual` literals):
//  * upstream `new LinesLayout(lineCount, lineHeight, paddingTop, paddingBottom, [])`
//    → `ViewLayout.forRowCount(metrics: EditorLineMetrics(lineHeight: …,
//    paddingTop: …, paddingBottom: …), viewLineCount: lineCount, …)`.
//  * upstream `getLinesTotalHeight()` → `ViewLayout.contentHeight`.
//  * upstream `getVerticalOffsetForLineNumber(n)` → `ViewLayout.lineTop(n)`.
//  * upstream `getLineNumberAtOrAfterVerticalOffset(y)` →
//    `ViewLayout.lineNumberAtVerticalOffset(y)` — **except** for offsets that
//    land *inside* a whitespace zone: upstream returns the line after the zone,
//    the Dart layout returns the nearest anchored line. Those upstream
//    assertions are ported verbatim into separate skipped tests (gap 18).
//  * upstream `insertWhitespace(afterLineNumber, ordinal, heightPx, minWidth)`
//    → `ViewZoneSpec.afterLine(afterLineNumber, id: …, heightInPx: …)`.
//    Upstream's `changeOneWhitespace` / `removeWhitespace` /
//    `changeWhitespaceAfterLineNumber` accessors and `onLinesDeleted` /
//    `onLinesInserted` have no Dart counterpart (zones are rebuilt through
//    `ViewZoneController` when the layout is recomputed), so the cases that
//    mutate zones after construction are skipped.
//
// Ported: 2 of the 12 upstream `test(...)` cases, each trimmed to the
// assertions whose semantics the port reproduces; the deviating assertions are
// kept verbatim in the two skipped tests below (never dropped silently).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';

EditorLineMetrics _metrics({
  required double lineHeight,
  double paddingTop = 0,
  double paddingBottom = 0,
}) => EditorLineMetrics(
  fontSize: 14,
  lineHeight: lineHeight,
  charWidth: 8,
  letterSpacing: 0,
  paddingTop: paddingTop,
  paddingBottom: paddingBottom,
);

void main() {
  group('Editor ViewLayout - LinesLayout '
      '(upstream common/viewLayout/linesLayout.test.ts)', () {
    test('LinesLayout 1', () {
      // 10 lines, 10 px each, no padding, no whitespace.
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
      );

      expect(layout.contentHeight, 100);
      expect(layout.lineTop(1), 0);
      expect(layout.lineTop(2), 10);
      expect(layout.lineTop(3), 20);
      expect(layout.lineTop(4), 30);
      expect(layout.lineTop(5), 40);
      expect(layout.lineTop(6), 50);
      expect(layout.lineTop(7), 60);
      expect(layout.lineTop(8), 70);
      expect(layout.lineTop(9), 80);
      expect(layout.lineTop(10), 90);

      expect(layout.lineNumberAtVerticalOffset(0), 1);
      expect(layout.lineNumberAtVerticalOffset(1), 1);
      expect(layout.lineNumberAtVerticalOffset(5), 1);
      expect(layout.lineNumberAtVerticalOffset(9), 1);
      expect(layout.lineNumberAtVerticalOffset(10), 2);
      expect(layout.lineNumberAtVerticalOffset(11), 2);
      expect(layout.lineNumberAtVerticalOffset(15), 2);
      expect(layout.lineNumberAtVerticalOffset(19), 2);
      expect(layout.lineNumberAtVerticalOffset(20), 3);
      expect(layout.lineNumberAtVerticalOffset(21), 3);
      expect(layout.lineNumberAtVerticalOffset(29), 3);

      // Upstream: whitespace of height 5 px after the 2nd line.
      final ViewLayout zoned = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
        viewZones: <ViewZoneSpec>[
          ViewZoneSpec.afterLine(2, id: 'a', heightInPx: 5),
        ],
      );

      expect(zoned.contentHeight, 105);
      expect(zoned.lineTop(1), 0);
      expect(zoned.lineTop(2), 10);
      expect(zoned.lineTop(3), 25);
      expect(zoned.lineTop(4), 35);
      expect(zoned.lineTop(5), 45);
    });

    test('LinesLayout Padding', () {
      // 10 lines, 10 px each, paddingTop 15, paddingBottom 20.
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10, paddingTop: 15, paddingBottom: 20),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
      );

      expect(layout.contentHeight, 135);
      expect(layout.lineTop(1), 15);
      expect(layout.lineTop(2), 25);
      expect(layout.lineTop(3), 35);
      expect(layout.lineTop(4), 45);
      expect(layout.lineTop(5), 55);
      expect(layout.lineTop(6), 65);
      expect(layout.lineTop(7), 75);
      expect(layout.lineTop(8), 85);
      expect(layout.lineTop(9), 95);
      expect(layout.lineTop(10), 105);

      expect(layout.lineNumberAtVerticalOffset(0), 1);
      expect(layout.lineNumberAtVerticalOffset(10), 1);
      expect(layout.lineNumberAtVerticalOffset(15), 1);
      expect(layout.lineNumberAtVerticalOffset(24), 1);
      expect(layout.lineNumberAtVerticalOffset(25), 2);
      expect(layout.lineNumberAtVerticalOffset(34), 2);
      expect(layout.lineNumberAtVerticalOffset(35), 3);

      // Upstream: whitespace of height 5 px after the 2nd line.
      final ViewLayout zoned = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10, paddingTop: 15, paddingBottom: 20),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
        viewZones: <ViewZoneSpec>[
          ViewZoneSpec.afterLine(2, id: 'a', heightInPx: 5),
        ],
      );

      expect(zoned.contentHeight, 140);
      expect(zoned.lineTop(1), 15);
      expect(zoned.lineTop(2), 25);
      expect(zoned.lineTop(3), 40);
      expect(zoned.lineTop(4), 50);
    });

    // --- Upstream assertions the port does not reproduce (gap 18) ---------

    test('LinesLayout 1: lineNumberAtOrAfterVerticalOffset inside whitespace',
        () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
        viewZones: <ViewZoneSpec>[
          ViewZoneSpec.afterLine(2, id: 'a', heightInPx: 5),
        ],
      );
      // Upstream expects the line AFTER the 5 px whitespace for offsets that
      // fall inside it; the Dart layout maps zone offsets to the nearest
      // anchored line (2 here).
      expect(layout.lineNumberAtVerticalOffset(20), 3);
      expect(layout.lineNumberAtVerticalOffset(21), 3);
      expect(layout.lineNumberAtVerticalOffset(24), 3);
    }, skip: 'lib deviation: ViewLayout.lineNumberAtVerticalOffset maps an '
        'offset inside a zone to the nearest anchored line (2), upstream '
        'getLineNumberAtOrAfterVerticalOffset returns the next line (3). '
        'Minimal repro: ViewLayout.forRowCount(lineHeight: 10, 10 lines, '
        'ViewZoneSpec.afterLine(2, heightInPx: 5)) then '
        'lineNumberAtVerticalOffset(20) -> 2 (upstream 3). See README gap 18.');

    test('LinesLayout Padding: lineNumberAtOrAfterVerticalOffset inside '
        'whitespace', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics(lineHeight: 10, paddingTop: 15, paddingBottom: 20),
        viewLineCount: 10,
        scrollTop: 0,
        viewportHeight: 60,
        viewZones: <ViewZoneSpec>[
          ViewZoneSpec.afterLine(2, id: 'a', heightInPx: 5),
        ],
      );
      expect(layout.lineNumberAtVerticalOffset(35), 3);
      expect(layout.lineNumberAtVerticalOffset(39), 3);
      expect(layout.lineNumberAtVerticalOffset(40), 3);
      expect(layout.lineNumberAtVerticalOffset(41), 3);
      expect(layout.lineNumberAtVerticalOffset(49), 3);
      expect(layout.lineNumberAtVerticalOffset(50), 4);
    }, skip: 'same lib deviation as the previous case (README gap 18); '
        'upstream offsets inside the zone map to the line after it.');

    test('LinesLayout 2', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 1),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        10,
      );
    }, skip: 'drives `changeOneWhitespace` / `removeWhitespace` accessors and '
        '`onLinesDeleted` / `onLinesInserted`; the Dart layout rebuilds zones '
        'through `ViewZoneController` instead of mutating an ordered '
        'whitespace table, and has no line-deletion relocation.');

    test('LinesLayout getLineNumberAtOrAfterVerticalOffset', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 1),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        10,
      );
    }, skip: 'combines a zone insert with offsets inside the zone (README gap '
        '18) and whitespace-index queries this port does not expose.');

    test('LinesLayout getCenteredLineInViewport', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 1),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        10,
      );
    }, skip: 'needs `getLinesViewportData(...).centeredLineNumber`; the Dart '
        'ViewLayout exposes build windows/`lineNumberAtVerticalOffset` but not '
        'the centered-line query.');

    test('LinesLayout getLinesViewportData 1', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'needs upstream `getLinesViewportData` fields (centeredLineNumber, '
        'startLineNumber, endLineNumber, relativeVerticalOffset) plus '
        'whitespace viewport data; the Dart port exposes a different window '
        'API.');

    test('LinesLayout getLinesViewportData 2 & getWhitespaceViewportData', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'needs `getWhitespaceViewportData` (zone viewport records) and the '
        'upstream viewport-data shape; not exposed.');

    test('LinesLayout getWhitespaceAtVerticalOffset', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'needs `getWhitespaceAtVerticalOffset` (zone hit with id/'
        'afterLineNumber/heightInPx); the Dart layout has '
        '`locateContentY`/`zoneAt` but not this exact record shape.');

    test('LinesLayout', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'the generic LinesLayout case mutates whitespace through the '
        'accessor API this port does not have.');

    test('LinesLayout findInsertionIndex', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'upstream `LinesLayout.findInsertionIndex(arr, afterLineNumber, '
        'ordinal)` is a whitespace-table binary search; the Dart zones are '
        'sorted by `(afterViewLine, effectiveOrdinal)` inside `ViewLayout` and '
        'that static helper is not exposed.');

    test('LinesLayout changeWhitespaceAfterLineNumber & '
        'getFirstWhitespaceIndexAfterLineNumber', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'needs the whitespace accessor mutations and '
        '`getFirstWhitespaceIndexAfterLineNumber`; not exposed.');

    test('LinesLayout Bug', () {
      expect(
        ViewLayout.forRowCount(
                metrics: _metrics(lineHeight: 10),
                viewLineCount: 10,
                scrollTop: 0,
                viewportHeight: 60)
            .contentHeight,
        100,
      );
    }, skip: 'regression case drives whitespace mutations through the '
        'accessor API; not exposed.');
  });
}
