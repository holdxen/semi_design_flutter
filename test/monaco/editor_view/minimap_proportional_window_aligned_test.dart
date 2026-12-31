// wave188 (b) — upstream's PROPORTIONAL window anchoring: integer
// `startLineNumber`, `previousLayout` hysteresis and `sliderTopAligned`
// (`browser/viewParts/minimap/minimap.ts:443-495`), the wave185/186 residual.
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `minimap.ts:443-446` — when every line fits in the canvas
//     (`minimapLinesFitting >= extraLinesAtTheTop + lineCount +
//     extraLinesAtTheBottom`) the layout keeps the RAW `sliderTop` (`:441`)
//     and pins `startLineNumber = 1`, `topPaddingLineCount =
//     extraLinesAtTheTop`, `endLineNumber = lineCount`;
//   * `minimap.ts:448-463` — otherwise `startLineNumber` is
//     `max(1, floor(consideringStartLineNumber - sliderTop * pixelRatio /
//     minimapLineHeight))` and then shifted by `extraLinesAtTheTop`: the
//     window's first row is always a WHOLE document line;
//   * `minimap.ts:465-478` — the `previousLayout` hysteresis ("Avoid
//     flickering caused by a partial viewport start line by being consistent
//     w.r.t. the previous layout decision"): scrolling up never INCREASES
//     `startLineNumber`, scrolling down never DECREASES it, and the paired
//     `topPaddingLineCount` moves the opposite way;
//   * `minimap.ts:481-493` — `partialLine` (how far the viewport has
//     scrolled into its first line) and the returned `sliderTopAligned`,
//     the WINDOW Y of the content position `scrollTop`, so the thumb covers
//     the viewport's rows inside the quantized window;
//   * `minimap.ts:278-280` — `getYForLineNumber` places a line at
//     `(lineNumber - startLineNumber + topPaddingLineCount) *
//     minimapLineHeight`;
//   * `minimap.ts:1675` — `this._slider.setTop(layout.sliderTop)`, i.e. the
//     value returned above IS what upstream draws;
//   * `src/vs/editor/test/browser/view/minimapLayout.test.ts:57-60` — the
//     upstream oracle: `sliderLine = startLineNumber - topPaddingLineCount +
//     sliderTop / minimapLineHeight` must never move backward while
//     scrolling down.
//
// What this suite decides
// ----------------------
// The port used to anchor a FRACTIONAL window with `withSliderTop(rect.top)`
// and returned the raw `scrollTop * computedSliderRatio` (`minimap.ts:441`)
// as the thumb. Measured against the transcription below (1px scroll steps,
// four fixtures) the port's thumb and window were up to **2.173 minimap
// rows** away from upstream's — above the 1-row budget — so the quantized
// window, the hysteresis and `sliderTopAligned` were ported. These tests
// pin the result: exact equality on the sliding branch, the bounded ≤1-row
// residual on the all-lines-fit branch, and the two-frame hysteresis.
//
// wave190 closed the two remaining residuals, both of them places where
// upstream's THUMB is not the window y of `scrollTop` and the port was
// deriving the window from the thumb anyway:
//   * `minimap.ts:443-446` — all lines fit: raw thumb, window pinned to
//     line 1 (was up to exactly 1 row / 20 content px off);
//   * `minimap.ts:491-493` — `scrollTop < paddingTop`: thumb ramped from 0
//     while the window keeps `startLineNumber` (was up to 16.6 content px
//     = 0.83 rows off at pad 110).
// The two regime-split tests below pin both to floating-point noise; the
// existing tests keep their own bounds — wave188's all-lines-fit ≤1-row
// budget guard, and the full-sweep window bound, tightened from ≤1 row to
// `1e-6` content px.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';

const double _lineHeight = 20;
const double _viewportHeight = 400;
const double _minimapHeight = 400;

// ---------------------------------------------------------------------------
// Transcription of `MinimapLayout.create` (`minimap.ts:358-497`), the
// proportional branch, with `pixelRatio == 1` (the port's logical pixels).
// This is the ORACLE: every expectation below is derived from it, and it is
// in turn a line-by-line copy of the upstream source cited above.
// ---------------------------------------------------------------------------

class _UpstreamLayout {
  const _UpstreamLayout({
    required this.sliderTop,
    required this.startLineNumber,
    required this.topPaddingLineCount,
    required this.endLineNumber,
    required this.sliderHeight,
    required this.computedSliderRatio,
    required this.sliderNeeded,
    required this.allLinesFit,
  });

  /// `MinimapLayout.sliderTop` — the RAW `scrollTop * ratio` in the
  /// all-lines-fit branch (`minimap.ts:441`), `sliderTopAligned` in the
  /// sliding-window branch (`:495`).
  final double sliderTop;

  final int startLineNumber;
  final int topPaddingLineCount;
  final int endLineNumber;
  final double sliderHeight;
  final double computedSliderRatio;
  final bool sliderNeeded;

  /// Whether `MinimapLayout.create` took the "All lines fit in the minimap"
  /// branch (`minimap.ts:443`), i.e.
  /// `minimapLinesFitting >= extraLinesAtTheTop + lineCount +
  /// extraLinesAtTheBottom`.
  final bool allLinesFit;
}

/// Previous-frame record carried through `MinimapLayout.create`'s
/// `previousLayout` parameter (`minimap.ts:465-478`).
typedef _PrevLayout = ({
  double scrollTop,
  double scrollHeight,
  int startLineNumber,
  int topPaddingLineCount,
});

/// `MinimapLayout.create` (`minimap.ts:358-497`), `pixelRatio = 1`.
_UpstreamLayout _upstreamCreate({
  required double minimapLineHeight,
  required double canvasInnerHeight,
  required double lineHeight,
  required double viewportHeight,
  required double minimapHeight,
  required double paddingTop,
  required double paddingBottom,
  required bool scrollBeyondLastLine,
  required int viewportStartLineNumber,
  required double viewportStartLineNumberVerticalOffset,
  required double viewportStartLineNumberLineHeight,
  required int viewportEndLineNumber,
  required bool viewportContainsWhitespaceGaps,
  required int lineCount,
  required double scrollTop,
  required double scrollHeight,
  required _PrevLayout? previous,
}) {
  const double pixelRatio = 1;
  final double minimapLinesFitting =
      (canvasInnerHeight / minimapLineHeight).floorToDouble();
  final double expectedViewportLineCount = viewportHeight / lineHeight;

  // `minimap.ts:408-418`
  final double sliderHeight;
  if (viewportContainsWhitespaceGaps && viewportEndLineNumber != lineCount) {
    final int viewportLineCount =
        viewportEndLineNumber - viewportStartLineNumber + 1;
    sliderHeight = (viewportLineCount * minimapLineHeight / pixelRatio)
        .floorToDouble();
  } else {
    sliderHeight =
        (expectedViewportLineCount * minimapLineHeight / pixelRatio)
            .floorToDouble();
  }

  // `minimap.ts:420-425`
  final double extraLinesAtTheTop = (paddingTop / lineHeight).floorToDouble();
  double extraLinesAtTheBottom = (paddingBottom / lineHeight).floorToDouble();
  if (scrollBeyondLastLine) {
    extraLinesAtTheBottom = math.max(
      extraLinesAtTheBottom,
      expectedViewportLineCount - 1,
    );
  }

  // `minimap.ts:427-436`
  final double branchMax = extraLinesAtTheBottom > 0
      ? (extraLinesAtTheTop +
                lineCount +
                extraLinesAtTheBottom -
                expectedViewportLineCount -
                1) *
            minimapLineHeight /
            pixelRatio
      : math.max(
          0,
          (extraLinesAtTheTop + lineCount) * minimapLineHeight / pixelRatio -
              sliderHeight,
        );
  final double maxMinimapSliderTop = math.min(
    minimapHeight - sliderHeight,
    branchMax,
  );

  // `minimap.ts:440-441`
  final double computedSliderRatio =
      maxMinimapSliderTop / (scrollHeight - viewportHeight);
  final double sliderTop = scrollTop * computedSliderRatio;

  if (minimapLinesFitting >=
      extraLinesAtTheTop + lineCount + extraLinesAtTheBottom) {
    // `minimap.ts:443-446` — all lines fit: raw thumb, pinned window.
    return _UpstreamLayout(
      sliderTop: sliderTop,
      startLineNumber: 1,
      topPaddingLineCount: extraLinesAtTheTop.toInt(),
      endLineNumber: lineCount,
      sliderHeight: sliderHeight,
      computedSliderRatio: computedSliderRatio,
      sliderNeeded: maxMinimapSliderTop > 0,
      allLinesFit: true,
    );
  }

  // `minimap.ts:448-463`
  final double consideringStartLineNumber;
  if (viewportStartLineNumber > 1) {
    consideringStartLineNumber = viewportStartLineNumber + extraLinesAtTheTop;
  } else {
    consideringStartLineNumber = math.max(1, scrollTop / lineHeight);
  }
  int topPaddingLineCount;
  int startLineNumber = math.max(
    1,
    (consideringStartLineNumber - sliderTop * pixelRatio / minimapLineHeight)
        .floor(),
  );
  if (startLineNumber < extraLinesAtTheTop) {
    topPaddingLineCount = (extraLinesAtTheTop - startLineNumber + 1).toInt();
    startLineNumber = 1;
  } else {
    topPaddingLineCount = 0;
    startLineNumber = math.max(1, startLineNumber - extraLinesAtTheTop.toInt());
  }

  // `minimap.ts:465-478` — `previousLayout` hysteresis.
  if (previous != null && previous.scrollHeight == scrollHeight) {
    if (previous.scrollTop > scrollTop) {
      // Scrolling up => never increase `startLineNumber`.
      startLineNumber = math.min(startLineNumber, previous.startLineNumber);
      topPaddingLineCount = math.max(
        topPaddingLineCount,
        previous.topPaddingLineCount,
      );
    }
    if (previous.scrollTop < scrollTop) {
      // Scrolling down => never decrease `startLineNumber`.
      startLineNumber = math.max(startLineNumber, previous.startLineNumber);
      topPaddingLineCount = math.min(
        topPaddingLineCount,
        previous.topPaddingLineCount,
      );
    }
  }

  // `minimap.ts:480`
  final int endLineNumber = math.min(
    lineCount,
    startLineNumber - topPaddingLineCount + minimapLinesFitting.toInt() - 1,
  );

  // `minimap.ts:481-486`
  final double partialLine =
      viewportStartLineNumberLineHeight > 0
      ? math.min(
            math.max(0, scrollTop - viewportStartLineNumberVerticalOffset),
            viewportStartLineNumberLineHeight,
          ) /
          viewportStartLineNumberLineHeight
      : 0;

  // `minimap.ts:488-493`
  final double sliderTopAligned;
  if (scrollTop >= paddingTop) {
    sliderTopAligned =
        (viewportStartLineNumber -
                startLineNumber +
                topPaddingLineCount +
                partialLine) *
        minimapLineHeight /
        pixelRatio;
  } else {
    sliderTopAligned =
        (scrollTop / paddingTop) *
            (topPaddingLineCount + partialLine) *
            minimapLineHeight /
            pixelRatio;
  }

  return _UpstreamLayout(
    sliderTop: sliderTopAligned,
    startLineNumber: startLineNumber,
    topPaddingLineCount: topPaddingLineCount,
    endLineNumber: endLineNumber,
    sliderHeight: sliderHeight,
    computedSliderRatio: computedSliderRatio,
    sliderNeeded: true,
    allLinesFit: false,
  );
}

// ---------------------------------------------------------------------------
// Uniform-document fixture + the port side.
// ---------------------------------------------------------------------------

/// `LinesLayout.getLineNumberAtOrAfterVerticalOffset` for the uniform
/// document: the first line whose BOTTOM is past `scrollTop`
/// (`linesLayout.ts`), i.e. `floor((scrollTop - paddingTop) / lineHeight) +
/// 1`, clamped to the document.
int _viewportStartLine(
  double scrollTop, {
  double paddingTop = 0,
  required int lineCount,
}) {
  final int n = ((scrollTop - paddingTop) / _lineHeight).floor() + 1;
  if (n < 1) return 1;
  if (n > lineCount) return lineCount;
  return n;
}

MinimapVerticalMapping _mapping({
  required int lineCount,
  required double scrollTop,
  double paddingTop = 0,
  double paddingBottom = 0,
  bool scrollBeyondLastLine = true,
  MinimapSize size = MinimapSize.proportional,
}) => MinimapVerticalMapping.resolve(
  lineHeight: _lineHeight,
  scrollTop: scrollTop,
  viewportHeight: _viewportHeight,
  documentLineCount: lineCount,
  paddingTop: paddingTop,
  paddingBottom: paddingBottom,
  scrollBeyondLastLine: scrollBeyondLastLine,
  size: size,
  outerHeight: _minimapHeight,
  minimapWidth: 84,
  outerWidth: 800,
);

/// The port's scroll extent for the uniform document: upstream's
/// `scrollHeight` = lines + padding (+ the `scrollBeyondLastLine` page), so
/// `contentHeight` and `maxScrollTop = contentHeight - viewportHeight` are
/// upstream's `scrollHeight` / `scrollHeight - viewportHeight`.
double _scrollHeight({
  required int lineCount,
  double paddingTop = 0,
  double paddingBottom = 0,
  bool scrollBeyondLastLine = true,
}) =>
    paddingTop +
    lineCount * _lineHeight +
    paddingBottom +
    (scrollBeyondLastLine
        ? math.max(0, _viewportHeight - _lineHeight - paddingBottom)
        : 0);

MinimapSliderLayout _slider(
  MinimapVerticalMapping mapping, {
  required double contentHeight,
  required double scrollTop,
  MinimapWindowHistory? history,
}) => resolveMinimapSlider(
  layoutInfo: mapping.layoutInfo,
  mapping: mapping,
  size: const Size(84, _minimapHeight),
  contentHeight: contentHeight,
  viewportHeight: _viewportHeight,
  scrollTop: scrollTop,
  maxScrollTop: contentHeight - _viewportHeight,
  history: history,
);

_UpstreamLayout _upstreamFor({
  required int lineCount,
  required double scrollTop,
  double paddingTop = 0,
  double paddingBottom = 0,
  bool scrollBeyondLastLine = true,
  _PrevLayout? previous,
}) {
  final int vs = _viewportStartLine(
    scrollTop,
    paddingTop: paddingTop,
    lineCount: lineCount,
  );
  return _upstreamCreate(
    minimapLineHeight: 2,
    canvasInnerHeight: _minimapHeight,
    lineHeight: _lineHeight,
    viewportHeight: _viewportHeight,
    minimapHeight: _minimapHeight,
    paddingTop: paddingTop,
    paddingBottom: paddingBottom,
    scrollBeyondLastLine: scrollBeyondLastLine,
    viewportStartLineNumber: vs,
    viewportStartLineNumberVerticalOffset: paddingTop + (vs - 1) * _lineHeight,
    viewportStartLineNumberLineHeight: _lineHeight,
    viewportEndLineNumber: vs,
    viewportContainsWhitespaceGaps: false,
    lineCount: lineCount,
    scrollTop: scrollTop,
    scrollHeight: _scrollHeight(
      lineCount: lineCount,
      paddingTop: paddingTop,
      paddingBottom: paddingBottom,
      scrollBeyondLastLine: scrollBeyondLastLine,
    ),
    previous: previous,
  );
}

/// One sweep of the uniform document: the port (chaining through one shared
/// [MinimapWindowHistory], exactly like upstream chains `previousLayout`)
/// against the transcription, in scroll steps of [step] px.
({double maxThumbDiff, double maxWindowDiff, double worstAt})
_sweep({
  required int lineCount,
  required double paddingTop,
  required bool sbl,
  required double step,
}) {
  final double scrollHeight = _scrollHeight(
    lineCount: lineCount,
    paddingTop: paddingTop,
    scrollBeyondLastLine: sbl,
  );
  final double maxScrollTop = scrollHeight - _viewportHeight;
  final MinimapWindowHistory history = MinimapWindowHistory();
  _PrevLayout? previous;
  double maxThumbDiff = 0;
  double maxWindowDiff = 0;
  double worstAt = 0;
  for (double scrollTop = 0; scrollTop <= maxScrollTop; scrollTop += step) {
    final MinimapVerticalMapping mapping = _mapping(
      lineCount: lineCount,
      scrollTop: scrollTop,
      paddingTop: paddingTop,
      scrollBeyondLastLine: sbl,
    );
    final MinimapSliderLayout port = _slider(
      mapping,
      contentHeight: scrollHeight,
      scrollTop: scrollTop,
      history: history,
    );
    final _UpstreamLayout up = _upstreamFor(
      lineCount: lineCount,
      scrollTop: scrollTop,
      paddingTop: paddingTop,
      scrollBeyondLastLine: sbl,
      previous: previous,
    );
    previous = (
      scrollTop: scrollTop,
      scrollHeight: scrollHeight,
      startLineNumber: up.startLineNumber,
      topPaddingLineCount: up.topPaddingLineCount,
    );
    if (!port.sliderNeeded || !up.sliderNeeded) continue;
    final double thumbDiff = (port.rect.top - up.sliderTop).abs();
    // The window is what production anchors with (`withSliderTop`), which is
    // the thumb except where wave190 decoupled the two (`:443-446`,
    // `:491-493`).
    final double portWindowTop = scrollTop - port.windowTop / mapping.scale;
    final double upWindowTop =
        paddingTop +
        (up.startLineNumber - 1) * _lineHeight -
        up.topPaddingLineCount * _lineHeight;
    final double windowDiff = (portWindowTop - upWindowTop).abs();
    if (thumbDiff > maxThumbDiff) {
      maxThumbDiff = thumbDiff;
      worstAt = scrollTop;
    }
    if (windowDiff > maxWindowDiff) maxWindowDiff = windowDiff;
  }
  return (
    maxThumbDiff: maxThumbDiff,
    maxWindowDiff: maxWindowDiff,
    worstAt: worstAt,
  );
}

/// One sweep split by the upstream regime each frame belongs to:
///
/// * `allFit` — the transcription took `minimap.ts:443-446` (every line fits,
///   upstream pins `startLineNumber = 1` and keeps the RAW thumb);
/// * `ramp` — the sliding branch with `scrollTop < paddingTop`, where
///   upstream ramps the THUMB (`:491-493`) but keeps the quantized window;
/// * `sliding` — everything else (`:488-490`, thumb IS the window y).
///
/// The window difference is measured in CONTENT px
/// (`portWindowTop = scrollTop - windowTop / scale` vs the transcription's
/// `paddingTop + (startLineNumber - 1 - topPaddingLineCount) * lineHeight`),
/// and the frame counts are returned so no regime can pass vacuously.
({
  int allFitFrames,
  double allFitWindowDiff,
  int rampFrames,
  double rampWindowDiff,
  int slidingFrames,
  double slidingWindowDiff,
  double maxThumbDiff,
}) _regimeSweep({
  required int lineCount,
  required double paddingTop,
  required bool sbl,
  required double step,
  double? upTo,
}) {
  final double scrollHeight = _scrollHeight(
    lineCount: lineCount,
    paddingTop: paddingTop,
    scrollBeyondLastLine: sbl,
  );
  final double maxScrollTop = scrollHeight - _viewportHeight;
  final double limit = math.min(maxScrollTop, upTo ?? maxScrollTop);
  final MinimapWindowHistory history = MinimapWindowHistory();
  _PrevLayout? previous;
  int allFitFrames = 0;
  int rampFrames = 0;
  int slidingFrames = 0;
  double allFitWindowDiff = 0;
  double rampWindowDiff = 0;
  double slidingWindowDiff = 0;
  double maxThumbDiff = 0;
  for (double scrollTop = 0; scrollTop <= limit; scrollTop += step) {
    final MinimapVerticalMapping mapping = _mapping(
      lineCount: lineCount,
      scrollTop: scrollTop,
      paddingTop: paddingTop,
      scrollBeyondLastLine: sbl,
    );
    final MinimapSliderLayout port = _slider(
      mapping,
      contentHeight: scrollHeight,
      scrollTop: scrollTop,
      history: history,
    );
    final _UpstreamLayout up = _upstreamFor(
      lineCount: lineCount,
      scrollTop: scrollTop,
      paddingTop: paddingTop,
      scrollBeyondLastLine: sbl,
      previous: previous,
    );
    previous = (
      scrollTop: scrollTop,
      scrollHeight: scrollHeight,
      startLineNumber: up.startLineNumber,
      topPaddingLineCount: up.topPaddingLineCount,
    );
    if (!port.sliderNeeded || !up.sliderNeeded) continue;
    maxThumbDiff = math.max(maxThumbDiff, (port.rect.top - up.sliderTop).abs());
    final double portWindowTop = scrollTop - port.windowTop / mapping.scale;
    final double upWindowTop =
        paddingTop +
        (up.startLineNumber - 1) * _lineHeight -
        up.topPaddingLineCount * _lineHeight;
    final double diff = (portWindowTop - upWindowTop).abs();
    if (up.allLinesFit) {
      allFitFrames++;
      allFitWindowDiff = math.max(allFitWindowDiff, diff);
    } else if (scrollTop < paddingTop) {
      rampFrames++;
      rampWindowDiff = math.max(rampWindowDiff, diff);
    } else {
      slidingFrames++;
      slidingWindowDiff = math.max(slidingWindowDiff, diff);
    }
  }
  return (
    allFitFrames: allFitFrames,
    allFitWindowDiff: allFitWindowDiff,
    rampFrames: rampFrames,
    rampWindowDiff: rampWindowDiff,
    slidingFrames: slidingFrames,
    slidingWindowDiff: slidingWindowDiff,
    maxThumbDiff: maxThumbDiff,
  );
}

void main() {
  group('sliderTopAligned + integer startLineNumber (minimap.ts:443-495)', () {
    test(
      'sliding window: the port thumb and window equal upstream exactly',
      () {
        // The wave185/186 fractional window was up to 2.173 rows away from
        // upstream's quantized window (measured at 1px steps over these four
        // fixtures BEFORE the fix: thumb 1.941 / 1.857 / 2.173 / 2.160 rows,
        // window 1.941 / 1.857 / 1.939 / 1.949 rows) — over the 1-row budget,
        // so `startLineNumber`, the hysteresis and `sliderTopAligned` were
        // ported. Both sides now agree to floating-point noise.
        for (final double paddingTop in <double>[0, 100]) {
          for (final bool sbl in <bool>[true, false]) {
            final ({double maxThumbDiff, double maxWindowDiff, double worstAt})
            r = _sweep(
              lineCount: 1000,
              paddingTop: paddingTop,
              sbl: sbl,
              step: 7,
            );
            expect(
              r.maxThumbDiff,
              lessThan(1e-9),
              reason: 'pad=$paddingTop sbl=$sbl at scrollTop ${r.worstAt}',
            );
            // The window follows the thumb exactly whenever `scrollTop >=
            // paddingTop` (the identity `paddingTop + (startLineNumber - 1 -
            // topPaddingLineCount) * lineHeight` collapses to the same
            // number on both sides). Below the padding upstream ramps the
            // thumb from 0 with `(scrollTop / paddingTop) * (topPadding +
            // partialLine) * minimapLineHeight` (`minimap.ts:491-493`),
            // which is deliberately NOT the window y of `scrollTop`, so
            // wave188 left the port's content-anchored window up to half a
            // row off there (measured 10.2 content px at pad 100). The window
            // is now anchored on `startLineNumber` in that branch too, so
            // every frame of this sweep is exact — the ≤1-row bound this test
            // used to carry is tightened to floating-point noise.
            expect(
              r.maxWindowDiff,
              lessThan(1e-6),
              reason: 'sbl=$sbl (content px)',
            );
          }
        }
      },
    );

    test(
      'all lines fit: raw thumb, window within one row (minimap.ts:443-446)',
      () {
        // Upstream returns the RAW `scrollTop * ratio` here and pins the
        // window to line 1, so the port's thumb is byte-for-byte upstream's
        // (0 rows) while its content-anchored window used to drift by at most
        // one row: `1 - floor(paddingTop / lineHeight)` rows with
        // `scrollBeyondLastLine` on (exactly 1 at the scroll limit) and
        // `floor(paddingTop/lineHeight) + floor(paddingBottom/lineHeight)`
        // without it. wave190 anchors the window on `startLineNumber = 1` /
        // `topPaddingLineCount = extraLinesAtTheTop` (`:445-446`) instead, so
        // that residual is gone; this 1-row budget stays as the guard it was
        // and the exactness is pinned by the regime-split test below.
        for (final double paddingTop in <double>[0, 10, 30, 100]) {
          for (final bool sbl in <bool>[true, false]) {
            for (final int lineCount in <int>[50, 100, 150]) {
              final ({
                double maxThumbDiff,
                double maxWindowDiff,
                double worstAt,
              }) r = _sweep(
                lineCount: lineCount,
                paddingTop: paddingTop,
                sbl: sbl,
                step: 7,
              );
              expect(
                r.maxThumbDiff,
                lessThan(1e-9),
                reason: 'pad=$paddingTop sbl=$sbl lines=$lineCount',
              );
              expect(
                r.maxWindowDiff / _lineHeight,
                lessThanOrEqualTo(1 + 1e-9),
                reason:
                    'pad=$paddingTop sbl=$sbl lines=$lineCount '
                    '(window drift in rows)',
              );
            }
          }
        }
      },
    );

    test(
      'all lines fit: the window is pinned to line 1 (minimap.ts:443-446)',
      () {
        // Upstream's all-lines-fit branch keeps the RAW thumb (`:441`) and
        // pins the WINDOW to `startLineNumber = 1`, `topPaddingLineCount =
        // extraLinesAtTheTop` (`:445-446`), so line 1 sits at row
        // `extraLinesAtTheTop` (`getYForLineNumber`, `:278-280`) and the
        // window never moves with the scroll. The port derived its window
        // from the raw thumb instead, so it drifted by up to exactly ONE
        // row (20 content px at the scroll limit of the pad-0
        // `scrollBeyondLastLine` fixture) — measured pre-fix at 7 px steps
        // over every fixture below. The thumb is untouched: it stays
        // upstream's raw `scrollTop * ratio`.
        for (final double paddingTop in <double>[0, 10, 30, 100]) {
          for (final bool sbl in <bool>[true, false]) {
            for (final int lineCount in <int>[50, 100, 150]) {
              final ({
                int allFitFrames,
                double allFitWindowDiff,
                int rampFrames,
                double rampWindowDiff,
                int slidingFrames,
                double slidingWindowDiff,
                double maxThumbDiff,
              }) r = _regimeSweep(
                lineCount: lineCount,
                paddingTop: paddingTop,
                sbl: sbl,
                step: 7,
              );
              expect(
                r.allFitFrames,
                greaterThan(0),
                reason:
                    'pad=$paddingTop sbl=$sbl lines=$lineCount must take the '
                    'all-lines-fit branch',
              );
              expect(
                r.maxThumbDiff,
                lessThan(1e-9),
                reason: 'pad=$paddingTop sbl=$sbl lines=$lineCount (thumb)',
              );
              expect(
                r.allFitWindowDiff,
                lessThan(1e-9),
                reason:
                    'pad=$paddingTop sbl=$sbl lines=$lineCount '
                    '(window top content px vs the line-1 pin)',
              );
            }
          }
        }
      },
    );

    test(
      'scrollTop < paddingTop: the window follows startLineNumber, not the '
      'ramped thumb (minimap.ts:491-493)',
      () {
        // Below the padding upstream ramps the THUMB from 0 with
        // `(scrollTop / paddingTop) * (topPaddingLineCount + partialLine) *
        // minimapLineHeight` (`:491-493`) while the window keeps the
        // quantized `startLineNumber` / `topPaddingLineCount` of `:448-478`,
        // so there the thumb is deliberately NOT the window y of
        // `scrollTop`. Anchoring the window on the thumb left the port up to
        // 10.2 content px = 0.51 rows off upstream's window (pad 100,
        // scrollTop 49, pre-fix); the window is pinned exactly now and the
        // ramped thumb itself is byte-for-byte upstream's.
        for (final double paddingTop in <double>[100, 110]) {
          for (final bool sbl in <bool>[true, false]) {
            final ({
              int allFitFrames,
              double allFitWindowDiff,
              int rampFrames,
              double rampWindowDiff,
              int slidingFrames,
              double slidingWindowDiff,
              double maxThumbDiff,
            }) r = _regimeSweep(
              lineCount: 1000,
              paddingTop: paddingTop,
              sbl: sbl,
              step: 1,
              upTo: paddingTop,
            );
            expect(
              r.rampFrames,
              greaterThan(0),
              reason: 'pad=$paddingTop sbl=$sbl must see scrollTop < padding',
            );
            expect(
              r.allFitFrames,
              0,
              reason: 'pad=$paddingTop sbl=$sbl must stay on the '
                  'sliding branch (1000 lines never all fit)',
            );
            expect(
              r.maxThumbDiff,
              lessThan(1e-9),
              reason: 'pad=$paddingTop sbl=$sbl (ramped thumb)',
            );
            expect(
              r.rampWindowDiff,
              lessThan(1e-9),
              reason:
                  'pad=$paddingTop sbl=$sbl '
                  '(window top content px below the padding)',
            );
            // …and the ramp meets the aligned branch exactly at
            // `scrollTop == paddingTop` (the frame `upTo` includes).
            expect(
              r.slidingFrames,
              greaterThan(0),
              reason: 'pad=$paddingTop sbl=$sbl must reach the boundary',
            );
            expect(
              r.slidingWindowDiff,
              lessThan(1e-9),
              reason: 'pad=$paddingTop sbl=$sbl (boundary continuity)',
            );
          }
        }
      },
    );

    test(
      'previousLayout hysteresis keeps the thumb on upstream’s frame chain '
      '(minimap.ts:465-478)',
      () {
        // Two-frame (here: 19981-frame) scroll sequence at 1px steps.
        const int lineCount = 1000;
        final double scrollHeight = _scrollHeight(lineCount: lineCount);
        final double maxScrollTop = scrollHeight - _viewportHeight;
        final MinimapWindowHistory history = MinimapWindowHistory();
        _PrevLayout? previous;
        int backwardMoves = 0;
        int hysteresisBinds = 0;
        int freshBackwardMoves = 0;
        double worstThumbDelta = 0;
        double lastSliderLine = double.negativeInfinity;
        int lastStart = 1;
        int lastFreshStart = 1;
        for (double scrollTop = 0; scrollTop <= maxScrollTop; scrollTop += 1) {
          final MinimapSliderLayout port = _slider(
            _mapping(lineCount: lineCount, scrollTop: scrollTop),
            contentHeight: scrollHeight,
            scrollTop: scrollTop,
            history: history,
          );
          final _UpstreamLayout hyst = _upstreamFor(
            lineCount: lineCount,
            scrollTop: scrollTop,
            previous: previous,
          );
          final _UpstreamLayout fresh = _upstreamFor(
            lineCount: lineCount,
            scrollTop: scrollTop,
            previous: null,
          );
          previous = (
            scrollTop: scrollTop,
            scrollHeight: scrollHeight,
            startLineNumber: hyst.startLineNumber,
            topPaddingLineCount: hyst.topPaddingLineCount,
          );

          // The port carries the same decision upstream's frame chain does.
          final MinimapWindowDecision? decision = history.decision;
          expect(decision, isNotNull);
          expect(decision!.startLineNumber, hyst.startLineNumber);
          expect(decision.topPaddingLineCount, hyst.topPaddingLineCount);
          expect(port.rect.top, closeTo(hyst.sliderTop, 1e-9));

          // `minimapLayout.test.ts:57-60`: the slider's DOCUMENT line never
          // moves backward while scrolling down.
          final double sliderLine =
              decision.startLineNumber -
              decision.topPaddingLineCount +
              port.rect.top / 2;
          if (sliderLine < lastSliderLine - 1e-9) backwardMoves++;
          lastSliderLine = math.max(lastSliderLine, sliderLine);

          // The ANTI-FLICKER property `:465-478` exists for: while scrolling
          // down the window's first line never moves backward.
          if (decision.startLineNumber < lastStart) {
            fail(
              'window moved backward at scrollTop $scrollTop: '
              'startLineNumber ${decision.startLineNumber} < $lastStart',
            );
          }
          lastStart = decision.startLineNumber;
          if (fresh.startLineNumber < lastFreshStart) freshBackwardMoves++;
          lastFreshStart = fresh.startLineNumber;

          // …and the hysteresis is NOT vacuous: without `previousLayout`
          // the fresh `floor(...)` walks backward and returns a different
          // thumb on ~8% of the frames (worst case 2px = 1 row).
          if (fresh.startLineNumber != hyst.startLineNumber ||
              fresh.topPaddingLineCount != hyst.topPaddingLineCount) {
            hysteresisBinds++;
            worstThumbDelta = math.max(
              worstThumbDelta,
              (fresh.sliderTop - hyst.sliderTop).abs(),
            );
          }
        }
        expect(backwardMoves, 0, reason: 'minimapLayout.test.ts:57-60');
        expect(
          freshBackwardMoves,
          greaterThan(100),
          reason: 'without `previousLayout` the window walks backward',
        );
        expect(hysteresisBinds, greaterThan(1000));
        expect(worstThumbDelta, greaterThan(1.9));
      },
    );

    test('fill/fit keep the raw editor-height thumb (minimap.ts:377-395)', () {
      // The contained branch never took the quantized window: its thumb stays
      // `scrollTop * maxSliderTop / (scrollHeight - viewportHeight)`
      // (`minimap.ts:391`) and `withSliderTop` is a no-op, so the wave146/186
      // contained pixels are untouched by this wave.
      //   logicalScrollHeight = 100 * 20 = 2000
      //   sliderHeight        = floor(400² / 2000) = 80
      //   maxSliderTop        = 400 - 80 = 320
      //   scrollRange         = 2000 - 400 = 1600
      //   sliderTop           = 800 * 320 / 1600 = 160
      final MinimapVerticalMapping fill = _mapping(
        lineCount: 100,
        scrollTop: 800,
        scrollBeyondLastLine: false,
        size: MinimapSize.fill,
      );
      expect(fill.isContained, isTrue);
      expect(identical(fill.withSliderTop(123), fill), isTrue);
      final MinimapSliderLayout contained = resolveMinimapSlider(
        layoutInfo: fill.layoutInfo,
        mapping: fill,
        size: const Size(84, 400),
        contentHeight: 2000,
        viewportHeight: 400,
        scrollTop: 800,
        maxScrollTop: 1600,
        history: MinimapWindowHistory(),
      );
      expect(contained.sliderNeeded, isTrue);
      expect(contained.sliderHeight, 80);
      expect(contained.rect.top, closeTo(160, 1e-9));
      expect(contained.editorPixelsPerPixel, closeTo(5, 1e-9));
    });
  });
}
