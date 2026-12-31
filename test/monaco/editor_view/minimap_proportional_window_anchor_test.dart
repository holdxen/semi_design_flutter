// wave185 — the two proportional-mode residuals of MON-F-59:
//
//   (a) window/slider agreement: upstream anchors the proportional view-line
//       window so the SLIDER covers the viewport;
//   (b) the proportional blocks window paints every window line.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `browser/viewParts/minimap/minimap.ts:440-441` — the scroll-driven
//     slider: `computedSliderRatio = maxMinimapSliderTop /
//     (scrollHeight - viewportHeight)`, `sliderTop = scrollTop *
//     computedSliderRatio`;
//   * `minimap.ts:449-463` (`MinimapLayout.create`) — the window's
//     `startLineNumber` is derived FROM that slider top:
//     `startLineNumber = floor(consideringStartLineNumber - sliderTop *
//     pixelRatio / minimapLineHeight)` (with the `extraLinesAtTheTop`
//     shift), so the viewport's first line lands at the slider's top inside
//     the window instead of at the top of the canvas;
//   * `minimap.ts:465-478` — scroll-direction hysteresis on
//     `startLineNumber`/`topPaddingLineCount` (the port's window is not
//     quantised to whole rows, so it has no rounding to stabilise);
//   * `minimap.ts:480` — `endLineNumber = min(lineCount, startLineNumber -
//     topPaddingLineCount + minimapLinesFitting - 1)`;
//   * `minimap.ts:484-493` — `partialLine` and `sliderTopAligned`: the
//     RETURNED `sliderTop` is the window y of the content position
//     `scrollTop` (aligned onto the integer window start), i.e. "the slider
//     covers the viewport";
//   * `minimap.ts:2141-2143,2198-2220` — `renderLines` walks EVERY line of
//     `[startLineNumber, endLineNumber]`; the `needed[]` array produced by
//     `_renderUntouchedLines` (`minimap.ts:2238-2329`) only skips
//     re-rendering pixels the retained canvas buffer already holds — it is a
//     frame-reuse optimisation, never a content skip;
//   * `src/vs/editor/test/browser/view/minimapLayout.test.ts:27-31,57` — the
//     upstream oracle: "the minimap canvas may re-anchor beneath the slider,
//     so the slider's document line is tracked rather than its dom top":
//     `sliderLine = startLineNumber - topPaddingLineCount + sliderTop /
//     minimapLineHeight`.
//
// wave186 adjusted this file's FIXTURES where upstream demands it: the
// upstream `minimapLayout.test.ts` fixture sets `minimapLineHeight: 2`
// (= a TEXT strip, `editorOptions.ts:2890`) and turns `scrollBeyondLastLine`
// off, so `_mapping()` now says both explicitly (the slider then takes
// `maxMinimapSliderTop`'s else branch, `minimap.ts:435-436`). The two
// painter tests stay on `renderCharacters: false` — BLOCKS rows are 3px now
// (`baseCharHeight` 3) — and carry re-derived numbers; the window/slider
// invariants are unchanged.
//
// The port's slider geometry already matches upstream's scroll-driven math
// (`_minimapSlider` / `resolveMinimapSlider`), but its window used to be
// viewport-anchored (`y = (contentY - scrollTop) * scale`), so the thumb and
// the painted rows disagreed. `MinimapVerticalMapping.withSliderTop` now
// re-anchors the window under the slider exactly like `MinimapLayout.create`,
// and paint (`yForViewLine`), hit testing (`viewLineAtY`) and the slider
// (`resolveMinimapSlider`) share the same window.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

/// The upstream `minimapLayout.test.ts:16-19,33-34` fixture: 1000 lines of
/// 20px, viewport 400, minimap 400px tall, `minimapLineHeight` 2 (a TEXT
/// strip, `baseCharHeight` 2), `pixelRatio` 1, `canvasInnerHeight` 400, no
/// padding, no `scrollBeyondLastLine`.
const int _lineCount = 1000;
const double _lineHeight = 20;
const double _viewportHeight = 400;
const double _minimapHeight = 400;
const double _scrollTop = 8000;
const double _maxScrollTop = 19600; // 1000 * 20 - 400
const double _contentHeight = 20000;

class _RectRecorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

MinimapVerticalMapping _mapping({
  MinimapSize size = MinimapSize.proportional,
  double scrollTop = _scrollTop,
  double viewportHeight = _viewportHeight,
  int lineCount = _lineCount,
  double outerHeight = _minimapHeight,
}) => MinimapVerticalMapping.resolve(
  lineHeight: _lineHeight,
  scrollTop: scrollTop,
  viewportHeight: viewportHeight,
  documentLineCount: lineCount,
  size: size,
  renderCharacters: true,
  scrollBeyondLastLine: false,
  outerHeight: outerHeight,
  minimapWidth: 84,
  outerWidth: 800,
);

/// The slider over the same box the painter gets (`Size(84, 400)`).
MinimapSliderLayout _slider(MinimapVerticalMapping mapping) =>
    resolveMinimapSlider(
      layoutInfo: mapping.layoutInfo,
      mapping: mapping,
      size: const Size(84, _minimapHeight),
      contentHeight: _contentHeight,
      viewportHeight: _viewportHeight,
      scrollTop: _scrollTop,
      maxScrollTop: _maxScrollTop,
    );

/// Bars start at upstream's `MINIMAP_GUTTER_WIDTH` = 8 (`minimap.ts:2353`);
/// the slider occupies the full width at x=0.
List<double> _barTops(_RectRecorder recorder) => <double>[
  for (final ({Rect rect, Paint paint}) r in recorder.rects)
    if (r.rect.left == 8) r.rect.top,
];

List<Rect> _bars(_RectRecorder recorder) => <Rect>[
  for (final ({Rect rect, Paint paint}) r in recorder.rects)
    if (r.rect.left == 8) r.rect,
];

void main() {
  group('proportional window re-anchors under the slider (minimap.ts:449-495)', () {
    test('window top follows the slider, not raw scrollTop', () {
      final MinimapVerticalMapping mapping = _mapping();
      final MinimapSliderLayout slider = _slider(mapping);

      // The thumb is upstream's RETURNED `sliderTopAligned`
      // (`minimap.ts:488-493`), not the scroll-driven raw `sliderTop`
      // (`:441`). `maxMinimapSliderTop` clamps to `minimapHeight -
      // sliderHeight` = 400 - floor(400/20 * 2) = 360, so the raw top is
      // `scrollTop * 360 / 19600` = 146.9388, and the window quantises it:
      //   viewportStartLineNumber = 8000 / 20 + 1 = 401 (`:452`), partialLine
      //   = 0 (`:482-487`, scrollTop sits on a line top)
      //   startLineNumber = floor(401 - 146.9388 / 2) = 327 (`:456`)
      //   sliderTopAligned = (401 - 327 + 0 + 0) * 2 = 148 (`:490`)
      expect(mapping.scale, closeTo(0.1, 1e-12));
      expect(slider.rect.top, closeTo(148, 1e-9));
      expect(slider.rect.height, 40); // floor(400 * 0.1)

      final MinimapVerticalMapping window = mapping.withSliderTop(
        slider.rect.top,
      );
      // `sliderTopAligned` (`minimap.ts:488-493`): the window y of the
      // content position `scrollTop` IS the slider's top — line 401 starts
      // exactly at `scrollTop`, so it must be painted at the thumb's top.
      expect(window.yForViewLine(401), closeTo(slider.rect.top, 1e-9));
      expect(window.viewLineAtY(slider.rect.top), 401);
      // The slider covers the viewport: 400 content px = 40 minimap px, so
      // its bottom edge lands on line 421 (content 8400).
      expect(window.viewLineAtY(slider.rect.top + slider.rect.height), 421);
      // The window starts at upstream's `startLineNumber`
      // (`minimap.ts:449-463`, transcribed for this fixture):
      //   consideringStartLineNumber = 401 (viewportStartLineNumber > 1)
      //   startLineNumber = floor(401 - 146.9387755 / 2) = 327
      expect(window.viewLineAtY(0), 327);
      // …and the upstream `sliderLine` identity
      // (`minimapLayout.test.ts:57`) holds for the port's window too: the
      // slider's document line is `scrollTop / lineHeight + 1` = 401, not
      // the window's own top line plus the thumb offset from raw scrollTop.
      final double portSliderDocumentLine =
          (window.viewLineAtY(0) - 1) +
          (slider.rect.top - window.yForViewLine(window.viewLineAtY(0))) /
              mapping.scale /
              _lineHeight +
          1;
      expect(
        portSliderDocumentLine,
        closeTo(_scrollTop / _lineHeight + 1, 1e-6),
      );
      // paint (`yForViewLine`) and hit (`viewLineAtY`) stay inverses under
      // the new anchoring (wave184's round-trip pin, extended to the
      // re-anchored window).
      for (final int line in <int>[327, 401, 421, 526]) {
        expect(window.viewLineAtY(window.yForViewLine(line)), line);
      }
    });

    test('the painter applies the re-anchoring (window starts above the '
        'viewport)', () {
      final Document document = Document.create(_lines(_lineCount));
      addTearDown(document.dispose);
      final MinimapPainter painter = MinimapPainter(
        document: document,
        colors: SemiCodeTheme.vs.colors,
        width: 84,
        height: _minimapHeight,
        versionId: document.getVersionId(),
        scrollTop: _scrollTop,
        maxScrollTop: _maxScrollTop,
        contentHeight: _contentHeight,
        viewportHeight: _viewportHeight,
        lineHeight: _lineHeight,
        renderCharacters: false,
      );
      final _RectRecorder recorder = _RectRecorder();
      painter.paint(recorder, const Size(84, _minimapHeight));

      // The painter is a BLOCKS strip (`renderCharacters: false`), so its
      // rows are `baseCharHeight * scale` = 3px (`editorOptions.ts:2890`)
      // and the thumb follows `minimap.ts:406-441` with
      // `scrollBeyondLastLine` (the painter default) on:
      //   sliderHeight      = floor((400 / 20) * 3) = 60
      //   extraLinesBottom  = max(0, 400 / 20 - 1) = 19 > 0 → branch 1
      //   maxTop = (0 + 1000 + 19 - 20 - 1) * 3 = 2994
      //   maxTop = min(400 - 60, 2994) = 340
      //   raw sliderTop = 8000 * 340 / 19600 = 138.7755
      //   startLineNumber = floor(401 - 138.7755 / 3) = floor(354.7415) = 354
      //   sliderTopAligned = (401 - 354 + 0 + 0) * 3 = 141 (`minimap.ts:490`)
      final List<double> tops = _barTops(recorder);
      final List<Rect> bars = _bars(recorder);
      // Window top content = `scrollTop - sliderTopAligned / scale` = 8000 -
      // 141 / 0.15 = 7060 = line 354's top (`minimap.ts:278-280`), so the
      // quantised window starts exactly on a document row: the first bar
      // sits at y = 0, never a fraction above the canvas.
      expect(tops, isNotEmpty);
      expect(tops.first, closeTo(0, 1e-6));
      // The viewport's first line is painted at the slider's top.
      expect(
        tops.any((double t) => (t - 141).abs() < 1e-9),
        isTrue,
        reason: 'line 401 must sit at the slider top (sliderTopAligned)',
      );
      // One bar per window line — 354…487 (134 rows), 3px apart, with the
      // 2px block glyph (`minimapCharRenderer.ts:83-95`): upstream renders
      // every window line (`minimap.ts:2198-2220`), no `step` sampling.
      expect(tops.length, 134);
      expect(tops[1] - tops[0], closeTo(3, 1e-9));
      expect(bars.first.height, closeTo(2, 1e-9));
      expect(bars.length, tops.length);
    });

    test('fill/fit keep their static window; a bare resolve is untouched', () {
      final MinimapVerticalMapping fill = _mapping(
        size: MinimapSize.fill,
        scrollTop: 100,
        viewportHeight: 200,
        lineCount: 1000,
        outerHeight: 200,
      );
      expect(fill.isContained, isTrue);
      // `withSliderTop` is a no-op for `fill`/`fit`: their window starts at
      // line 1 whatever the slider does (`minimap.ts:377-395`), so the
      // contained painter/hit path stays byte-identical.
      expect(identical(fill.withSliderTop(123), fill), isTrue);
      expect(fill.withSliderTop(123).yForViewLine(1), fill.yForViewLine(1));
      expect(fill.withSliderTop(123).viewLineAtY(5), fill.viewLineAtY(5));

      // A mapping resolved without a slider (wave184's pins) still starts at
      // the viewport: the widget/painter anchor it right after
      // `resolveMinimapSlider`.
      final MinimapVerticalMapping bare = _mapping(
        scrollTop: 1000,
        viewportHeight: 200,
        lineCount: 100000,
        outerHeight: 200,
      );
      expect(bare.sliderTop, 0);
      expect(bare.viewLineAtY(0), 51);
      expect(bare.viewLineAtY(2), 52);
      expect(bare.viewLineAtY(198), 150);
    });
  });

  group('proportional blocks window paints every line (minimap.ts:2198-2220)', () {
    test('a huge document gets one bar per window row, not a sampled step', () {
      // 100000 lines: the port-only `step = ceil(lineCount / height)` used to
      // skip every other sampling unit here (one inflated bar, empty rest of
      // the window); upstream's `renderLines` renders all
      // `endLineNumber - startLineNumber + 1` lines.
      final Document document = Document.create(_lines(100000));
      addTearDown(document.dispose);
      final MinimapPainter painter = MinimapPainter(
        document: document,
        colors: SemiCodeTheme.vs.colors,
        width: 84,
        height: 200,
        versionId: document.getVersionId(),
        scrollTop: 1000000,
        maxScrollTop: 1999800, // 100000 * 20 - 200
        contentHeight: 2000000,
        viewportHeight: 200,
        lineHeight: _lineHeight,
        renderCharacters: false,
      );
      final _RectRecorder recorder = _RectRecorder();
      painter.paint(recorder, const Size(84, 200));

      final List<double> tops = _barTops(recorder);
      final List<Rect> bars = _bars(recorder);
      // BLOCKS rows again (3px), `scrollBeyondLastLine` on:
      //   sliderHeight     = floor((200 / 20) * 3) = 30
      //   extraLinesBottom = max(0, 200 / 20 - 1) = 9 > 0 → branch 1
      //   maxTop = (0 + 100000 + 9 - 10 - 1) * 3 = 299994
      //   maxTop = min(200 - 30, 299994) = 170
      // raw sliderTop = 1000000 / 1999800 * 170 = 85.0085;
      // startLineNumber = floor(50001 - 85.0085 / 3) = floor(49972.6638)
      // = 49972 (`minimap.ts:456`), sliderTopAligned = (50001 - 49972) * 3
      // = 87 → window top content = 1000000 - 87 / 0.15 = 999420 = line
      // 49972's top, so the first bar starts at y = 0; the window ends
      // where the row leaves the canvas (line 50038), i.e. 67 rows —
      // upstream's quantised window (`minimap.ts:480,490`).
      expect(tops, isNotEmpty);
      expect(tops.first, closeTo(0, 1e-6));
      expect(tops.length, 67);
      expect(tops[1] - tops[0], closeTo(3, 1e-9));
      // No `step` inflation: the bar is upstream's 2px block glyph
      // (`Constants.BASE_CHAR_HEIGHT * scale`) inside the 3px row.
      expect(bars.first.height, closeTo(2, 1e-9));
      // Every row of the window is painted — nothing is skipped.
      for (int i = 1; i < tops.length; i++) {
        expect(tops[i] - tops[i - 1], closeTo(3, 1e-9));
      }
    });
  });
}
