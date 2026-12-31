// wave186 (a) — upstream's PROPORTIONAL slider geometry
// (`browser/viewParts/minimap/minimap.ts:406-441`), the wave185 §6.1 residual.
//
// The port's `_minimapSlider` was a track/thumb linear map: it scaled the
// whole `contentHeight` by `scale`, capped it at the minimap box and took
// `thumb = floor(viewportHeight * scale)`. It never saw `paddingTop`,
// `paddingBottom` or `scrollBeyondLastLine`, so it could not express either
// of upstream's `maxMinimapSliderTop` branches, and it kept a thumb alive
// where upstream hides the slider.
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `minimap.ts:406-414` — `sliderHeight`: `floor(expectedViewportLineCount
//     * minimapLineHeight / pixelRatio)` with `expectedViewportLineCount =
//     viewportHeight / lineHeight` (the whitespace-gap variant at `:409-412`
//     uses `viewportEndLineNumber - viewportStartLineNumber + 1`);
//   * `minimap.ts:416-421` — `extraLinesAtTheTop = floor(paddingTop /
//     lineHeight)`, `extraLinesAtTheBottom = floor(paddingBottom /
//     lineHeight)`, raised to `expectedViewportLineCount - 1` by
//     `scrollBeyondLastLine`;
//   * `minimap.ts:423-436` — the two branches:
//     `extraLinesAtTheBottom > 0` → `(extraLinesAtTheTop + lineCount +
//     extraLinesAtTheBottom - expectedViewportLineCount - 1) *
//     minimapLineHeight / pixelRatio` (dragging to the bottom keeps the LAST
//     LINE at the thumb's top), otherwise `max(0, (extraLinesAtTheTop +
//     lineCount) * minimapLineHeight / pixelRatio - sliderHeight)` (the last
//     line stops at the thumb's bottom); both are then clamped by
//     `Math.min(minimapHeight - sliderHeight, …)`;
//   * `minimap.ts:438-441` — `computedSliderRatio = maxMinimapSliderTop /
//     (scrollHeight - viewportHeight)`, `sliderTop = scrollTop *
//     computedSliderRatio`, `sliderNeeded = maxMinimapSliderTop > 0`;
//   * `minimap.ts:135` — `options.minimapHeight = layoutInfo.height` (the
//     editor height the minimap box keeps);
//   * `editorOptions.ts:2890` — `minimapLineHeight = baseCharHeight *
//     minimapScale` (`baseCharHeight` is 2 for `renderCharacters`, 3 for
//     blocks), which is the row height this geometry is measured in.
//
// The port's scroll extent is upstream's `scrollHeight`: the host adds
// `max(0, viewportHeight - lineHeight - paddingBottom)` when
// `scrollBeyondLastLine` is on (`monaco_editor_view.dart` mirrors
// `viewLayout.ts:_getContentHeight`, `:263-274`), so `contentHeight` and
// `maxScrollTop = contentHeight - viewportHeight` are upstream's
// `scrollHeight` / `scrollHeight - viewportHeight`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';

const double _lineHeight = 20;
const double _viewportHeight = 400;
const double _minimapHeight = 400;

/// Text rows (`renderCharacters` defaults to `true`), so
/// `minimapLineHeight = baseCharHeight * minimapScale = 2 * 1`
/// (`editorOptions.ts:2890`) — the row height the upstream
/// `minimapLayout.test.ts` fixture uses.
MinimapVerticalMapping _mapping({
  int lineCount = 100,
  double scrollTop = 0,
  double paddingTop = 0,
  double paddingBottom = 0,
  bool scrollBeyondLastLine = true,
}) => MinimapVerticalMapping.resolve(
  lineHeight: _lineHeight,
  scrollTop: scrollTop,
  viewportHeight: _viewportHeight,
  documentLineCount: lineCount,
  paddingTop: paddingTop,
  paddingBottom: paddingBottom,
  scrollBeyondLastLine: scrollBeyondLastLine,
  outerHeight: _minimapHeight,
  minimapWidth: 84,
  outerWidth: 800,
);

MinimapSliderLayout _slider(
  MinimapVerticalMapping mapping, {
  required double contentHeight,
  required double scrollTop,
  required double maxScrollTop,
}) => resolveMinimapSlider(
  layoutInfo: mapping.layoutInfo,
  mapping: mapping,
  size: const Size(84, _minimapHeight),
  contentHeight: contentHeight,
  viewportHeight: _viewportHeight,
  scrollTop: scrollTop,
  maxScrollTop: maxScrollTop,
);

void main() {
  group(
    'proportional maxMinimapSliderTop (minimap.ts:416-441)',
    () {
      test(
        'extraLinesAtTheBottom > 0 (scrollBeyondLastLine): the last line '
        'stops at the thumb’s top (minimap.ts:427-434)',
        () {
          // 100 lines of 20px, viewport 400, minimap 400, no padding,
          // `scrollBeyondLastLine: true` (the upstream default,
          // `editorOptions.ts:6810`).
          //
          //   expectedViewportLineCount = 400 / 20 = 20
          //   sliderHeight              = floor(20 * 2 / 1) = 40
          //   extraLinesAtTheTop        = 0
          //   extraLinesAtTheBottom     = max(0, 20 - 1) = 19 > 0  → branch 1
          //   maxTop = (0 + 100 + 19 - 20 - 1) * 2 = 196
          //   maxTop = min(400 - 40, 196) = 196
          //
          // The host's scroll extent carries the same `scrollBeyondLastLine`
          // page: `100 * 20 + max(0, 400 - 20 - 0) = 2380`, so
          // `scrollHeight - viewportHeight = 1980`.
          final MinimapVerticalMapping mapping = _mapping(lineCount: 100);

          final MinimapSliderLayout atEnd = _slider(
            mapping,
            contentHeight: 2380,
            scrollTop: 1980,
            maxScrollTop: 1980,
          );
          expect(atEnd.sliderNeeded, isTrue);
          expect(atEnd.sliderHeight, 40); // floor((400 / 20) * 2)
          expect(atEnd.rect.height, 40);
          expect(atEnd.rect.top, closeTo(196, 1e-9));
          // `computedSliderRatio` (`minimap.ts:440`) and its inverse
          // (`editorPixelsPerPixel`, `getDesiredScrollTopFromDelta`).
          expect(atEnd.editorPixelsPerPixel, closeTo(1980 / 196, 1e-9));

          final MinimapSliderLayout halfway = _slider(
            mapping,
            contentHeight: 2380,
            scrollTop: 990,
            maxScrollTop: 1980,
          );
          expect(halfway.rect.top, closeTo(990 * 196 / 1980, 1e-9));
          expect(halfway.rect.height, 40);
        },
      );

      test(
        'extraLinesAtTheTop floors paddingTop into the same branch '
        '(minimap.ts:416,427-434)',
        () {
          // `paddingTop: 100` → `extraLinesAtTheTop = floor(100 / 20) = 5`
          // and the host's extent grows by the padding:
          // `100 * 20 + 100 + 380 = 2480`, `scrollRange = 2080`.
          //
          //   maxTop = (5 + 100 + 19 - 20 - 1) * 2 = 206
          //   maxTop = min(400 - 40, 206) = 206
          final MinimapVerticalMapping mapping = _mapping(
            lineCount: 100,
            paddingTop: 100,
          );
          final MinimapSliderLayout slider = _slider(
            mapping,
            contentHeight: 2480,
            scrollTop: 2080,
            maxScrollTop: 2080,
          );
          expect(slider.sliderHeight, 40);
          expect(slider.rect.top, closeTo(206, 1e-9));
          expect(slider.editorPixelsPerPixel, closeTo(2080 / 206, 1e-9));
        },
      );

      test(
        'extraLinesAtTheBottom == 0: whole content lines only, view-zone '
        'band excluded (minimap.ts:435-436)',
        () {
          // `scrollBeyondLastLine: false` and no bottom padding → the else
          // branch counts `extraLinesAtTheTop + lineCount` WHOLE LINES:
          //
          //   maxTop = max(0, (0 + 100) * 2 - 40) = 160
          //   maxTop = min(400 - 40, 160) = 160
          //
          // The host's `contentHeight` also carries the view-zone band
          // (`LinesLayout.getLinesTotalHeight`, `linesLayout.ts:406-411`
          // adds `whitespacesHeight`), so here it is `100 * 20 + 100 =
          // 2100` with `scrollRange = 1700`. Upstream's max-top never sees
          // that band: it is a whole-line quantity, so the thumb stops at
          // 160 while the raw content-scaled track would travel 170.
          final MinimapVerticalMapping mapping = _mapping(
            lineCount: 100,
            scrollBeyondLastLine: false,
          );
          final MinimapSliderLayout slider = _slider(
            mapping,
            contentHeight: 2100,
            scrollTop: 1700,
            maxScrollTop: 1700,
          );
          expect(slider.sliderNeeded, isTrue);
          expect(slider.sliderHeight, 40);
          expect(slider.rect.top, closeTo(160, 1e-9));
          expect(slider.editorPixelsPerPixel, closeTo(1700 / 160, 1e-9));
        },
      );

      test(
        'the slider is hidden when maxMinimapSliderTop <= 0 '
        '(minimap.ts:436,441)',
      () {
        // One line, `paddingTop: 10`, `scrollBeyondLastLine: true`:
        // `extraLinesAtTheBottom = 19` → branch 1 gives
        // `(0 + 1 + 19 - 20 - 1) * 2 = -2`, clamped by `min(400 - 40, -2)
        // = -2`. Upstream then reports `sliderNeeded = maxMinimapSliderTop >
        // 0` false (`minimap.ts:441`) and hides the thumb, even though the
        // document is scrollable (`20 + 10 + 380 = 410 > 400`,
        // `scrollRange = 10`).
        final MinimapVerticalMapping mapping = _mapping(
          lineCount: 1,
          paddingTop: 10,
        );
        final MinimapSliderLayout slider = _slider(
          mapping,
          contentHeight: 410,
          scrollTop: 10,
          maxScrollTop: 10,
        );
        expect(slider.sliderNeeded, isFalse);
        expect(slider.rect, Rect.zero);
        expect(slider.editorPixelsPerPixel, 0);
        },
      );

      test(
        'a tall document clamps to minimapHeight - sliderHeight and the '
        'window still tracks the thumb (minimap.ts:436,449-495)',
        () {
        // 1000 lines (the `minimapLayout.test.ts` document): branch 1 gives
        // `(0 + 1000 + 19 - 20 - 1) * 2 = 1996`, clamped by
        // `min(400 - 40, 1996) = 360`; `scrollHeight = 1000 * 20 + 380 =
        // 20380` → `scrollRange = 19980`.
        final MinimapVerticalMapping mapping = _mapping(
          lineCount: 1000,
          scrollTop: 8000,
        );
        final MinimapSliderLayout slider = _slider(
          mapping,
          contentHeight: 20380,
          scrollTop: 8000,
          maxScrollTop: 19980,
        );
        expect(slider.sliderHeight, 40);
        // The thumb is upstream's `sliderTopAligned`, not the raw
        // `scrollTop * ratio` (`minimap.ts:441` vs `:488-493`):
        //   viewportStartLineNumber = 8000 / 20 + 1 = 401, partialLine = 0
        //   raw    = 8000 * 360 / 19980 = 144.1441
        //   start  = floor(401 - 144.1441 / 2) = floor(328.928) = 328
        //   aligned = (401 - 328 + 0 + 0) * 2 = 146
        expect(slider.rect.top, closeTo(146, 1e-9));

        // wave185's anchoring invariants: the window follows whatever
        // slider the port computes (`MinimapVerticalMapping.withSliderTop`),
        // so the viewport's first line (`8000 / 20 + 1 = 401`) sits at the
        // thumb's top and the thumb covers the viewport's rows.
        final MinimapVerticalMapping window = mapping.withSliderTop(
          slider.rect.top,
        );
        expect(window.yForViewLine(401), closeTo(slider.rect.top, 1e-9));
        expect(window.viewLineAtY(slider.rect.top), 401);
        expect(
          window.viewLineAtY(slider.rect.top + slider.rect.height),
          421,
          reason: '400 content px = 40 minimap px at scale 0.1',
        );
        expect(window.viewLineAtY(0), greaterThan(1));
        for (final int line in <int>[401, 421, 526]) {
          expect(window.viewLineAtY(window.yForViewLine(line)), line);
        }
      });
    },
  );
}
