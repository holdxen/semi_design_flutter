// Minimap `size` / `side` / `showSlider` / `autohide` (MON-F-59 residuals).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `common/config/editorOptions.ts:3512-3534,3576-3586,3703-3710` —
//     `IEditorMinimapOptions` / `EditorMinimap` defaults and `stringSet`
//     validation: `size: proportional` (`proportional|fill|fit`),
//     `side: right` (`left|right`), `showSlider: mouseover`
//     (`always|mouseover`), `autohide: none` (`none|mouseover|scroll`).
//   * `common/config/editorOptions.ts:2805-2824` — `computeContainedMinimapLineCount`:
//     `desiredRatio = (extraBefore + viewLineCount + extraAfter) / (pixelRatio * height)`,
//     `minimapLineCount = floor(viewLineCount / desiredRatio)`, with
//     `extraLinesBeyondLastLine = max(floor(paddingBottom / lineHeight),
//     typicalViewportLineCount - 1)` when `scrollBeyondLastLine`.
//   * `common/config/editorOptions.ts:2899-2970` — `_computeMinimapLayout`:
//     `ratio = viewLineCount / minimapLineCount`; `ratio > 1` → sampling
//     (`minimapHeightIsEditorHeight`, `minimapIsSampling`, `minimapScale = 1`,
//     `minimapLineHeight = 1`); else `fit` becomes `fill` when
//     `ceil((extraBefore + viewLineCount + extraAfter) * minimapLineHeight) >
//     minimapCanvasInnerHeight`; in fill `minimapLineHeight = min(lineHeight,
//     max(1, floor(1 / desiredRatio)))`, `minimapScale = min(configured + 1,
//     max(1, floor(minimapLineHeight / baseCharHeight)))`,
//     `minimapWidthMultiplier = min(2, scale / configured)`,
//     `minimapCanvasInnerHeight = ceil(max(typicalViewportLineCount,
//     extraBefore + viewLineCount + extraAfter) * minimapLineHeight)`;
//     `baseCharHeight = 2` for `renderCharacters` (text), `3` for blocks.
//   * `common/config/editorOptions.ts:2999` — `minimapLeft = side === 'left'
//     ? 0 : outerWidth - minimapWidth - verticalScrollbarWidth`.
//   * `browser/viewParts/minimap/minimap.ts:377-395` — the
//     `minimapHeightIsEditorHeight` slider branch (`logicalScrollHeight`,
//     `sliderHeight = max(1, floor(viewportHeight² / logicalScrollHeight))`,
//     `maxMinimapSliderTop = max(0, minimapHeight - sliderHeight)`,
//     `computedSliderRatio = maxMinimapSliderTop / (scrollHeight - viewportHeight)`).
//   * `minimap.ts:1375-1397` — in `fill`/`fit`, a left click pretends to be at
//     the centre of the slider and starts slider dragging; `proportional`
//     clicks reveal the clicked line.
//   * `minimap.ts:1437-1450,1510-1528,1612-1619` and `minimap.css:8-19,38-55`
//     — `slider-always` / `slider-mouseover`, `.slider-scrolling` (500ms after
//     a scroll), `.minimap-slider.active`, `minimap-autohide-mouseover`
//     (`:hover`), `minimap-autohide-scroll` (`.active` on scroll, hidden 500ms
//     after unless hovered, `pointer-events: none` while hidden).
//   * `minimap.ts:713-807,1126-1163,1239-1242` — `MinimapSamplingState`:
//     sampled row 1 = view line 1, last row = last view line, intermediate
//     rows `round(i * ratio + ratio / 2)`; `revealLineNumber` maps sampled
//     rows back to view lines.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

class _RectRecorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

/// Solid-bar map tops (rects painted at x=8, upstream `MINIMAP_GUTTER_WIDTH`
/// `minimap.ts:2353`, by the Blocks stand-in).
List<double> _barTops(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, Size(painter.width, painter.height));
  return <double>[
    for (final ({Rect rect, Paint paint}) r in recorder.rects)
      if (r.rect.left == 8) r.rect.top,
  ];
}

/// The slider rect (full minimap width, shorter than the minimap box), when
/// painted. A `minimap.background` fill would be the full box height.
List<Rect> _sliderRects(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, Size(painter.width, painter.height));
  return <Rect>[
    for (final ({Rect rect, Paint paint}) r in recorder.rects)
      if (r.rect.left == 0 &&
          r.rect.width == painter.width &&
          r.rect.height < painter.height)
        r.rect,
  ];
}

/// All rects painted by [painter].
List<Rect> _paintedRects(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, Size(painter.width, painter.height));
  return <Rect>[for (final r in recorder.rects) r.rect];
}

/// Paints a standalone [MinimapPainter] with a 1000-line proportional document
/// (scrollTop 1000 of 19800, viewport 200) so slider state can be checked
/// without a widget.
MinimapPainter _statePainter(
  Document document, {
  MinimapShowSlider showSlider = MinimapShowSlider.mouseover,
  MinimapAutohide autohide = MinimapAutohide.none,
  bool pointerOver = false,
  bool sliderActive = false,
  bool sliderScrolling = false,
  bool autohideScrollActive = false,
}) => MinimapPainter(
  document: document,
  colors: SemiCodeTheme.vs.colors,
  width: 84,
  height: 200,
  versionId: document.getVersionId(),
  scrollTop: 1000,
  maxScrollTop: 19800,
  contentHeight: 20000,
  viewportHeight: 200,
  lineHeight: 20,
  renderCharacters: false,
  showSlider: showSlider,
  autohide: autohide,
  pointerOver: pointerOver,
  sliderActive: sliderActive,
  sliderScrolling: sliderScrolling,
  autohideScrollActive: autohideScrollActive,
);

Future<({Document document, EditorScrollState scroll, Offset origin})> _mount(
  WidgetTester tester, {
  String? text,
  int lineCount = 1000,
  double width = 84,
  double height = 200,
  double boxWidth = 84,
  double viewportHeight = 200,
  double contentHeight = 20000,
  double scrollTop = 1000,
  double lineHeight = 20,
  MinimapSize size = MinimapSize.proportional,
  MinimapSide side = MinimapSide.right,
  MinimapShowSlider showSlider = MinimapShowSlider.mouseover,
  MinimapAutohide autohide = MinimapAutohide.none,
  bool renderCharacters = false,
  bool scrollBeyondLastLine = true,
}) async {
  final Document document = Document.create(text ?? _lines(lineCount));
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(document.dispose);
  addTearDown(scroll.dispose);
  scroll.applyMetrics(
    contentWidth: 500,
    contentHeight: contentHeight,
    viewportWidth: 500,
    viewportHeight: viewportHeight,
  );
  scroll.setScrollPosition(top: scrollTop);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: boxWidth,
          height: height,
          child: EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            width: width,
            lineHeight: lineHeight,
            size: size,
            side: side,
            showSlider: showSlider,
            autohide: autohide,
            renderCharacters: renderCharacters,
            scrollBeyondLastLine: scrollBeyondLastLine,
          ),
        ),
      ),
    ),
  );
  return (
    document: document,
    scroll: scroll,
    origin: tester.getTopLeft(find.byKey(_minimapKey)),
  );
}

Future<TestGesture> _hover(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  // Start outside the minimap so `MouseRegion.onEnter` fires on the move.
  await mouse.addPointer(location: const Offset(600, 400));
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

void main() {
  group('minimap option values (upstream `EditorMinimap.validate`)', () {
    test('defaults are proportional / right / mouseover / none', () {
      final Document document = Document.create('one\ntwo');
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(document.dispose);
      addTearDown(scroll.dispose);
      final EditorMinimap minimap = EditorMinimap(
        document: document,
        scroll: scroll,
        colors: SemiCodeTheme.vs.colors,
      );
      expect(minimap.size, MinimapSize.proportional);
      expect(minimap.side, MinimapSide.right);
      expect(minimap.showSlider, MinimapShowSlider.mouseover);
      expect(minimap.autohide, MinimapAutohide.none);
      expect(minimap.scrollBeyondLastLine, isTrue);
    });

    test('stringSet validation falls back to defaults for unknown values', () {
      expect(minimapSizeFromOption('proportional'), MinimapSize.proportional);
      expect(minimapSizeFromOption('fill'), MinimapSize.fill);
      expect(minimapSizeFromOption('fit'), MinimapSize.fit);
      expect(minimapSizeFromOption('stretch'), MinimapSize.proportional);
      expect(minimapSizeFromOption(null), MinimapSize.proportional);

      expect(minimapSideFromOption('left'), MinimapSide.left);
      expect(minimapSideFromOption('right'), MinimapSide.right);
      expect(minimapSideFromOption('center'), MinimapSide.right);
      expect(minimapSideFromOption(null), MinimapSide.right);

      expect(minimapShowSliderFromOption('always'), MinimapShowSlider.always);
      expect(
        minimapShowSliderFromOption('mouseover'),
        MinimapShowSlider.mouseover,
      );
      expect(minimapShowSliderFromOption('never'), MinimapShowSlider.mouseover);

      expect(minimapAutohideFromOption('none'), MinimapAutohide.none);
      expect(minimapAutohideFromOption('mouseover'), MinimapAutohide.mouseover);
      expect(minimapAutohideFromOption('scroll'), MinimapAutohide.scroll);
      expect(minimapAutohideFromOption('focus'), MinimapAutohide.none);
    });
  });

  group('computeMinimapLayout — upstream `_computeMinimapLayout` math', () {
    MinimapLayoutInfo layout({
      MinimapSize size = MinimapSize.proportional,
      MinimapSide side = MinimapSide.right,
      double outerWidth = 800,
      double outerHeight = 200,
      double lineHeight = 20,
      required int viewLineCount,
      int scale = 1,
      bool renderCharacters = true,
      bool scrollBeyondLastLine = false,
      double paddingTop = 0,
      double paddingBottom = 0,
    }) => computeMinimapLayout(
      size: size,
      side: side,
      outerWidth: outerWidth,
      outerHeight: outerHeight,
      lineHeight: lineHeight,
      viewLineCount: viewLineCount,
      minimapWidth: 84,
      scale: scale,
      renderCharacters: renderCharacters,
      scrollBeyondLastLine: scrollBeyondLastLine,
      paddingTop: paddingTop,
      paddingBottom: paddingBottom,
    );

    test('proportional keeps the base line height and editor height', () {
      final MinimapLayoutInfo info = layout(viewLineCount: 1000);
      expect(info.minimapWidth, 84);
      expect(info.minimapHeight, 200);
      expect(info.minimapCanvasOuterHeight, 200);
      expect(info.minimapHeightIsEditorHeight, isFalse);
      expect(info.minimapIsSampling, isFalse);
      expect(info.minimapScale, 1);
      expect(info.minimapLineHeight, 2);
      expect(info.minimapCharWidth, 1);
      expect(info.minimapWidthMultiplier, 1);
      expect(info.minimapCanvasInnerHeight, 200);
      expect(info.minimapLineCount, 100);
      // `minimapLeft` (`editorOptions.ts:2999`).
      expect(info.minimapLeft, 800 - 84 - 14);

      final MinimapLayoutInfo left = layout(
        viewLineCount: 1000,
        side: MinimapSide.left,
      );
      expect(left.minimapLeft, 0);

      // Blocks: `baseCharHeight` 3 in EVERY size mode
      // (`editorOptions.ts:2887-2890`, `minimapLineHeight =
      // baseCharHeight * minimapScale`), so scale 2 → 6px rows — the same
      // value the layout-info computer reports
      // (`editor_layout_info_test.dart`, "Blocks use baseCharHeight 3").
      final MinimapLayoutInfo blocks = layout(
        viewLineCount: 1000,
        renderCharacters: false,
        scale: 2,
      );
      expect(blocks.minimapLineHeight, 6);
      expect(blocks.minimapScale, 2);
      expect(blocks.minimapLineCount, 33); // floor(200 / 6)
    });

    test('fill: a short document stretches to the editor height', () {
      // 20 lines, height 200, lineHeight 20 → desiredRatio 0.1,
      // 1/desiredRatio 10 → lineHeight 10, scale min(2, floor(10/2)) = 2,
      // widthMultiplier min(2, 2/1) = 2, canvas ceil(20 * 10) = 200.
      final MinimapLayoutInfo info = layout(
        size: MinimapSize.fill,
        viewLineCount: 20,
        scrollBeyondLastLine: false,
      );
      expect(info.minimapHeightIsEditorHeight, isTrue);
      expect(info.minimapIsSampling, isFalse);
      expect(info.minimapLineHeight, 10);
      expect(info.minimapScale, 2);
      expect(info.minimapWidthMultiplier, 2);
      expect(info.minimapCharWidth, 1);
      expect(info.minimapCanvasInnerHeight, 200);
      expect(info.minimapLineCount, 20);
      expect(info.topPaddingLineCount, 0);
    });

    test('fill: a tall document samples at 1px rows', () {
      // desiredRatio 1000 / 200 = 5, minimapLineCount 200, ratio 5 > 1.
      final MinimapLayoutInfo info = layout(
        size: MinimapSize.fill,
        viewLineCount: 1000,
      );
      expect(info.minimapHeightIsEditorHeight, isTrue);
      expect(info.minimapIsSampling, isTrue);
      expect(info.minimapScale, 1);
      expect(info.minimapLineHeight, 1);
      expect(info.minimapCharWidth, 1);
      expect(info.samplingLineCount, 200);
      expect(info.samplingRatio, 5);
      expect(info.minimapCanvasInnerHeight, 200);
      expect(info.minimapLineCount, 200);
    });

    test('fill: line height clamps at 1px (min) and editor lineHeight (max)', () {
      // Min: 199 lines in 200px → floor(200/199) = 1, not sampling
      // (containedLineCount 200, ratio 0.995).
      final MinimapLayoutInfo min = layout(
        size: MinimapSize.fill,
        viewLineCount: 199,
      );
      expect(min.minimapIsSampling, isFalse);
      expect(min.minimapHeightIsEditorHeight, isTrue);
      expect(min.minimapLineHeight, 1);
      expect(min.minimapScale, 1);
      expect(min.minimapCanvasInnerHeight, 199);

      // Max: 2 lines in 200px → 1/desiredRatio = 100, clamped to lineHeight 20.
      final MinimapLayoutInfo max = layout(
        size: MinimapSize.fill,
        viewLineCount: 2,
      );
      expect(max.minimapIsSampling, isFalse);
      expect(max.minimapLineHeight, 20);
      expect(max.minimapScale, 2);
      expect(max.minimapCanvasInnerHeight, 200);

      // Fit that becomes fill at 101 lines (101 * 2 = 202 > 200):
      // floor(1 / 0.505) = 1 → 1px rows, canvas 101.
      final MinimapLayoutInfo fill = layout(
        size: MinimapSize.fit,
        viewLineCount: 101,
      );
      expect(fill.minimapHeightIsEditorHeight, isTrue);
      expect(fill.minimapLineHeight, 1);
      expect(fill.minimapScale, 1);
      expect(fill.minimapCanvasInnerHeight, 101);
    });

    test('fill: scrollBeyondLastLine adds the viewport tail lines', () {
      // 96 lines, height 200, lineHeight 20.
      // Without scrollBeyond: 96 * 2 = 192 <= 200 → stays fit.
      final MinimapLayoutInfo fit = layout(
        size: MinimapSize.fit,
        viewLineCount: 96,
        scrollBeyondLastLine: false,
      );
      expect(fit.minimapHeightIsEditorHeight, isFalse);
      expect(fit.minimapLineHeight, 2);
      expect(fit.minimapCanvasInnerHeight, 200);

      // With scrollBeyond: extraAfter = typicalViewportLineCount - 1 = 9;
      // (96 + 9) * 2 = 210 > 200 → becomes fill: floor(200 / 105) = 1,
      // canvas ceil(105 * 1) = 105.
      final MinimapLayoutInfo scroll = layout(
        size: MinimapSize.fit,
        viewLineCount: 96,
        scrollBeyondLastLine: true,
      );
      expect(scroll.minimapHeightIsEditorHeight, isTrue);
      expect(scroll.minimapLineHeight, 1);
      expect(scroll.minimapCanvasInnerHeight, 105);
    });

    test('fit: stays at the base line height while the document fits', () {
      // 100 lines * 2px = 200, not > 200 → fit stays fit (canvas 200).
      final MinimapLayoutInfo info = layout(
        size: MinimapSize.fit,
        viewLineCount: 100,
        scrollBeyondLastLine: false,
      );
      expect(info.minimapHeightIsEditorHeight, isFalse);
      expect(info.minimapIsSampling, isFalse);
      expect(info.minimapLineHeight, 2);
      expect(info.minimapScale, 1);
      expect(info.minimapCanvasInnerHeight, 200);

      // 101 lines * 2px = 202 > 200 → fill branch; `fit` never grows.
      final MinimapLayoutInfo growing = layout(
        size: MinimapSize.fit,
        viewLineCount: 101,
        scrollBeyondLastLine: false,
      );
      expect(growing.minimapHeightIsEditorHeight, isTrue);
      expect(growing.minimapCanvasInnerHeight, 101);
    });

    test('fill: blocks use baseCharHeight 3, scale 2 can be lowered to 1', () {
      // Blocks (renderCharacters false), 70 lines: 70 * 3 = 210 > 200 →
      // fill: floor(200 / 70) = 2, scale min(1 + 1, floor(2 / 3)) = 1.
      final MinimapLayoutInfo blocks = layout(
        size: MinimapSize.fit,
        viewLineCount: 70,
        renderCharacters: false,
      );
      expect(blocks.minimapHeightIsEditorHeight, isTrue);
      expect(blocks.minimapLineHeight, 2);
      expect(blocks.minimapScale, 1);
      expect(blocks.minimapCanvasInnerHeight, 140);

      // Scale 2, 60 lines: base lineHeight 4, 60 * 4 = 240 > 200 → fill:
      // floor(200 / 60) = 3, scale min(2 + 1, floor(3 / 2)) = 1.
      final MinimapLayoutInfo downscaled = layout(
        size: MinimapSize.fit,
        viewLineCount: 60,
        scale: 2,
      );
      expect(downscaled.minimapHeightIsEditorHeight, isTrue);
      expect(downscaled.minimapLineHeight, 3);
      expect(downscaled.minimapScale, 1);
      expect(downscaled.minimapWidthMultiplier, 1);
      expect(downscaled.minimapCanvasInnerHeight, 180);

      // `fit`, scale 2, 30 lines: 30 * 4 = 120 <= 200 → stays fit at 4px.
      final MinimapLayoutInfo fit = layout(
        size: MinimapSize.fit,
        viewLineCount: 30,
        scale: 2,
      );
      expect(fit.minimapHeightIsEditorHeight, isFalse);
      expect(fit.minimapLineHeight, 4);
      expect(fit.minimapScale, 2);
    });

    test('paddingTop reserves top rows in contained modes', () {
      // paddingTop 40 → 2 empty rows at minimapLineHeight 10.
      final MinimapLayoutInfo info = layout(
        size: MinimapSize.fill,
        viewLineCount: 18,
        paddingTop: 40,
      );
      expect(info.topPaddingLineCount, 2);
      // desiredRatio = (2 + 18) / 200 = 0.1, lineHeight = floor(10) = 10,
      // canvas = ceil((2 + 18) * 10) = 200.
      expect(info.minimapLineHeight, 10);
      expect(info.minimapCanvasInnerHeight, 200);
    });
  });

  group('MinimapVerticalMapping — contained rows and sampling', () {
    MinimapVerticalMapping mapping({
      required int lineCount,
      MinimapSize size = MinimapSize.fill,
      bool renderCharacters = false,
      bool scrollBeyondLastLine = false,
    }) => MinimapVerticalMapping.resolve(
      lineHeight: 20,
      scrollTop: 0,
      viewportHeight: 200,
      documentLineCount: lineCount,
      fontScale: 1,
      size: size,
      renderCharacters: renderCharacters,
      scrollBeyondLastLine: scrollBeyondLastLine,
      outerHeight: 200,
      minimapWidth: 84,
      outerWidth: 800,
    );

    test('fill rows are static from line 1 (no scroll offset)', () {
      final MinimapVerticalMapping m = mapping(lineCount: 60);
      expect(m.isContained, isTrue);
      expect(m.isSampling, isFalse);
      expect(m.lineCount, 60);
      expect(m.rowHeight, 3);
      expect(m.yForViewLine(1), 0);
      expect(m.yForViewLine(2), 3);
      expect(m.yForViewLine(60), 177);
      expect(m.rowHeightForViewLine(2), 3);
      expect(m.viewLineAtY(0), 1);
      expect(m.viewLineAtY(3), 2);
      expect(m.viewLineAtY(6), 3);
      expect(m.viewLineAtY(1000), 60); // clamped to the last view line
      // scrollTop is ignored in contained modes (the map does not scroll).
      expect(m.scrollOffset, 0);
    });

    test('sampling maps rows to view lines like MinimapSamplingState', () {
      // 1000 lines in 200 rows → ratio 5; `result[i] = round(i * ratio +
      // ratio / 2)` for 0-based i, so row r (1-based) = round((r - 1) * 5 +
      // 2.5) (row 1 = round(2.5) = 3, because the loop overwrites result[0] =
      // 1); the last row is always the last view line.
      final MinimapVerticalMapping m = mapping(lineCount: 1000);
      expect(m.isContained, isTrue);
      expect(m.isSampling, isTrue);
      expect(m.rowHeight, 1);
      expect(m.layoutInfo.samplingLineCount, 200);
      expect(m.layoutInfo.samplingRatio, 5);
      expect(m.sampledViewLineForRow(1), 3); // round(2.5)
      expect(m.sampledViewLineForRow(2), 8); // round(7.5)
      expect(m.sampledViewLineForRow(3), 13); // round(12.5)
      expect(m.sampledViewLineForRow(200), 1000);
      expect(m.yForContainedRow(1), 0);
      expect(m.yForContainedRow(2), 1);
      expect(m.yForContainedRow(200), 199);
      expect(m.minimapRowForViewLine(8), 2);
      expect(m.yForViewLine(8), 1);
      // `viewLineAtY` maps the sampled row back to its view line
      // (`revealLineNumber` in `minimap.ts:1239-1242`).
      expect(m.viewLineAtY(1.5), 8);
      expect(m.viewLineAtY(0.5), 3);
    });
  });

  test('resolveMinimapSlider — proportional and contained geometry', () {
    final Document document = Document.create(_lines(20));
    addTearDown(document.dispose);

    MinimapVerticalMapping mapping({
      required MinimapSize size,
      bool scrollBeyondLastLine = false,
    }) => MinimapVerticalMapping.resolve(
      lineHeight: 20,
      scrollTop: 0,
      viewportHeight: 200,
      documentLineCount: 20,
      size: size,
      renderCharacters: false,
      scrollBeyondLastLine: scrollBeyondLastLine,
      outerHeight: 200,
      minimapWidth: 84,
      outerWidth: 800,
    );

    // Proportional, upstream `minimap.ts:406-441` (blocks rows: 3px):
    //   expectedViewportLineCount = 200 / 20 = 10
    //   sliderHeight              = floor(10 * 3) = 30
    //   extraLinesAtTheBottom     = max(0, 10 - 1) = 9  (scrollBeyond)
    //   maxTop = (0 + 1000 + 9 - 10 - 1) * 3 = 2994
    //   maxTop = min(200 - 30, 2994) = 170
    //   ratio = 19800 / 170, rawTop = 1000 * 170 / 19800 = 8.5859.
    // The RETURNED `sliderTop` is upstream's `sliderTopAligned`
    // (`minimap.ts:488-493`): `viewportStartLineNumber` = floor(1000 / 20) +
    // 1 = 51, `startLineNumber` = floor(51 - 8.5859 / 3) = floor(48.138) =
    // 48 (`minimap.ts:456`), `partialLine` = 0 (scrollTop sits on a line
    // top) → aligned = (51 - 48 + 0 + 0) * 3 = 9.
    final MinimapVerticalMapping proportionalMapping =
        MinimapVerticalMapping.resolve(
          lineHeight: 20,
          scrollTop: 1000,
          viewportHeight: 200,
          documentLineCount: 1000,
          renderCharacters: false,
          outerHeight: 200,
          minimapWidth: 84,
          outerWidth: 800,
        );
    final MinimapSliderLayout proportional = resolveMinimapSlider(
      layoutInfo: proportionalMapping.layoutInfo,
      mapping: proportionalMapping,
      size: const Size(84, 200),
      contentHeight: 20000,
      viewportHeight: 200,
      scrollTop: 1000,
      maxScrollTop: 19800,
    );
    expect(proportional.sliderNeeded, isTrue);
    expect(proportional.sliderHeight, 30);
    expect(proportional.sliderTop, closeTo(9, 0.0001));
    expect(proportional.editorPixelsPerPixel, closeTo(19800 / 170, 0.0001));
    expect(proportional.rect.left, 0);
    expect(proportional.rect.width, 84);
    // `Rect.height` re-derives `bottom - top`, so it round-trips a fraction
    // off the stored thumb height.
    expect(proportional.rect.height, closeTo(30, 0.0001));
    expect(proportional.rect.top, closeTo(9, 0.0001));

    // Contained `fill`, 20 lines of 20px in a 200px editor (scrollBeyond off):
    // logicalScrollHeight 400 → sliderHeight floor(200² / 400) = 100,
    // maxTop 100, scrollRange 400 - 200 = 200 → ratio 0.5,
    // editorPixelsPerPixel 2; scrollTop 100 → sliderTop 50.
    final MinimapVerticalMapping containedMapping = mapping(
      size: MinimapSize.fill,
    );
    expect(containedMapping.isContained, isTrue);
    final MinimapSliderLayout contained = resolveMinimapSlider(
      layoutInfo: containedMapping.layoutInfo,
      mapping: containedMapping,
      size: const Size(84, 200),
      contentHeight: 400,
      viewportHeight: 200,
      scrollTop: 100,
      maxScrollTop: 200,
    );
    expect(contained.sliderNeeded, isTrue);
    expect(contained.sliderHeight, 100);
    expect(contained.sliderTop, 50);
    expect(contained.editorPixelsPerPixel, 2);
    expect(contained.rect, const Rect.fromLTWH(0, 50, 84, 100));

    // `scrollBeyondLastLine` adds `viewportHeight - lineHeight` = 180 to the
    // logical scroll height: 400 + 180 = 580 → sliderHeight floor(40000 / 580)
    // = 68, maxTop 132.
    final MinimapVerticalMapping scrollMapping = mapping(
      size: MinimapSize.fill,
      scrollBeyondLastLine: true,
    );
    final MinimapSliderLayout withScrollBeyond = resolveMinimapSlider(
      layoutInfo: scrollMapping.layoutInfo,
      mapping: scrollMapping,
      size: const Size(84, 200),
      contentHeight: 400,
      viewportHeight: 200,
      scrollTop: 100,
      maxScrollTop: 200,
    );
    expect(withScrollBeyond.sliderHeight, 68);
    expect(withScrollBeyond.sliderTop, closeTo(100 * 132 / 200, 0.0001));
    expect(withScrollBeyond.editorPixelsPerPixel, closeTo(200 / 132, 0.0001));
  });

  group('widget: size modes paint at the upstream-derived row heights', () {
    testWidgets('fill stretches 60 lines to 3px rows', (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        lineCount: 60,
        size: MinimapSize.fill,
        contentHeight: 1200,
        scrollTop: 0,
        scrollBeyondLastLine: false,
      );
      final MinimapPainter painter = _painter(tester);
      expect(painter.size, MinimapSize.fill);
      final MinimapLayoutInfo info = painter.layoutInfoFor(const Size(84, 200));
      expect(info.minimapHeightIsEditorHeight, isTrue);
      expect(info.minimapLineHeight, 3);
      expect(info.minimapCanvasInnerHeight, 180);
      final List<double> tops = _barTops(painter);
      expect(tops.length, 60);
      expect(tops.first, 0);
      expect(tops[1], 3);
      expect(tops.last, 177);
    });

    testWidgets('proportional blocks keep 3px rows for the scrolling window', (
      WidgetTester tester,
    ) async {
      // Blocks (`_mount`'s `renderCharacters: false`): `baseCharHeight` 3
      // gives `minimapLineHeight = 3` in proportional too
      // (`editorOptions.ts:2890`), so 60 rows span 177px instead of 118.
      await _mount(
        tester,
        lineCount: 60,
        contentHeight: 1200,
        scrollTop: 0,
        scrollBeyondLastLine: false,
      );
      final MinimapPainter painter = _painter(tester);
      final MinimapLayoutInfo info = painter.layoutInfoFor(const Size(84, 200));
      expect(info.minimapHeightIsEditorHeight, isFalse);
      expect(info.minimapLineHeight, 3);
      final List<double> tops = _barTops(painter);
      expect(tops.length, 60);
      expect(tops[1], 3);
      expect(tops.last, 177);
    });

    testWidgets(
      'fit stays at the base rows while it fits and shrinks to 1px when it must',
      (WidgetTester tester) async {
        // Blocks (`renderCharacters: false`): baseCharHeight 3 → base rows 3px
        // (`_mount` paints the solid-bar map).
        // 66 lines * 3px = 198 <= 200 → fit stays fit at 3px.
        await _mount(
          tester,
          lineCount: 66,
          size: MinimapSize.fit,
          contentHeight: 1320,
          scrollTop: 0,
          scrollBeyondLastLine: false,
        );
        MinimapPainter painter = _painter(tester);
        MinimapLayoutInfo info = painter.layoutInfoFor(const Size(84, 200));
        expect(info.minimapHeightIsEditorHeight, isFalse);
        expect(info.minimapLineHeight, 3);
        List<double> tops = _barTops(painter);
        expect(tops.length, 66);
        expect(tops[1], 3);
        expect(tops.last, 195);

        await _mount(
          tester,
          lineCount: 120,
          size: MinimapSize.fit,
          contentHeight: 2400,
          scrollTop: 0,
          scrollBeyondLastLine: false,
        );
        painter = _painter(tester);
        info = painter.layoutInfoFor(const Size(84, 200));
        // 120 * 3 = 360 > 200 → fit becomes fill: floor(200 / 120) = 1px.
        expect(info.minimapHeightIsEditorHeight, isTrue);
        expect(info.minimapLineHeight, 1);
        expect(info.minimapCanvasInnerHeight, 120);
        tops = _barTops(painter);
        expect(tops.length, 120);
        expect(tops.first, 0);
        expect(tops[1], 1);
        expect(tops.last, 119);
      },
    );

    testWidgets('fill sampling paints 1px sampled rows for a long document', (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        lineCount: 1000,
        size: MinimapSize.fill,
        contentHeight: 20000,
        scrollTop: 0,
        scrollBeyondLastLine: false,
      );
      final MinimapPainter painter = _painter(tester);
      final MinimapLayoutInfo info = painter.layoutInfoFor(const Size(84, 200));
      expect(info.minimapIsSampling, isTrue);
      expect(info.minimapLineHeight, 1);
      expect(info.samplingLineCount, 200);
      expect(info.samplingRatio, 5);
      final List<double> tops = _barTops(painter);
      expect(tops.length, 200);
      expect(tops.first, 0);
      expect(tops.last, 199);
    });
  });

  group('widget: side placement', () {
    testWidgets('EditorMinimap forwards size/side/showSlider/autohide/'
        'scrollBeyondLastLine to MinimapPainter', (WidgetTester tester) async {
      await _mount(
        tester,
        boxWidth: 300,
        width: 84,
        lineCount: 66,
        size: MinimapSize.fit,
        side: MinimapSide.left,
        showSlider: MinimapShowSlider.always,
        autohide: MinimapAutohide.scroll,
        scrollBeyondLastLine: false,
      );
      final EditorMinimap minimap = _minimap(tester);
      final MinimapPainter painter = _painter(tester);
      expect(minimap.size, MinimapSize.fit);
      expect(painter.size, MinimapSize.fit);
      expect(minimap.side, MinimapSide.left);
      expect(painter.side, MinimapSide.left);
      expect(minimap.showSlider, MinimapShowSlider.always);
      expect(painter.showSlider, MinimapShowSlider.always);
      expect(minimap.autohide, MinimapAutohide.scroll);
      expect(painter.autohide, MinimapAutohide.scroll);
      expect(minimap.scrollBeyondLastLine, isFalse);
      expect(painter.scrollBeyondLastLine, isFalse);
      expect(painter.outerWidth, 300);
      // `fit` 66 block rows * 3px = 198 <= 200 → stays fit at 3px, not the
      // scrolling window.
      expect(painter.layoutInfoFor(const Size(84, 200)).minimapLineHeight, 3);
    });

    testWidgets('side: left/right places the strip at the box edge', (
      WidgetTester tester,
    ) async {
      await _mount(tester, boxWidth: 300, width: 84);
      Rect rect = tester.getRect(find.byKey(_minimapKey));
      expect(rect.width, 84);
      expect(rect.left, 300 - 84); // default `right`
      expect(
        _painter(tester).layoutInfoFor(const Size(84, 200)).minimapLeft,
        300 - 84 - 14,
      );
      expect(_minimap(tester).side, MinimapSide.right);

      await _mount(tester, boxWidth: 300, width: 84, side: MinimapSide.left);
      rect = tester.getRect(find.byKey(_minimapKey));
      expect(rect.width, 84);
      expect(rect.left, 0);
      expect(_minimap(tester).side, MinimapSide.left);
      expect(_painter(tester).side, MinimapSide.left);
      expect(
        _painter(tester).layoutInfoFor(const Size(84, 200)).minimapLeft,
        0,
      );
    });

    testWidgets('a one-minimap-wide box is unchanged by side', (
      WidgetTester tester,
    ) async {
      for (final MinimapSide side in MinimapSide.values) {
        await _mount(tester, boxWidth: 84, width: 84, side: side);
        final Rect rect = tester.getRect(find.byKey(_minimapKey));
        expect(rect.left, 0);
        expect(rect.width, 84);
      }
    });
  });

  group('showSlider visibility (`.slider-always` / `.slider-mouseover`)', () {
    test('state matrix follows upstream CSS classes', () {
      final Document document = Document.create(_lines(1000));
      addTearDown(document.dispose);

      // `always`: painted regardless of hover / active / scrolling.
      for (final ({bool hover, bool active, bool scrolling}) state
          in <({bool hover, bool active, bool scrolling})>[
            (hover: false, active: false, scrolling: false),
            (hover: true, active: false, scrolling: false),
          ]) {
        final MinimapPainter painter = _statePainter(
          document,
          showSlider: MinimapShowSlider.always,
          pointerOver: state.hover,
          sliderActive: state.active,
          sliderScrolling: state.scrolling,
        );
        expect(painter.isSliderVisible, isTrue);
        expect(_sliderRects(painter), isNotEmpty);
      }

      // `mouseover`: hidden without hover, active drag or recent scroll.
      final MinimapPainter hidden = _statePainter(document);
      expect(hidden.showSlider, MinimapShowSlider.mouseover);
      expect(hidden.isSliderVisible, isFalse);
      expect(_sliderRects(hidden), isEmpty);

      // `:hover`
      expect(
        _statePainter(document, pointerOver: true).isSliderVisible,
        isTrue,
      );
      expect(
        _sliderRects(_statePainter(document, pointerOver: true)),
        isNotEmpty,
      );
      // `.minimap-slider.active`
      expect(
        _statePainter(document, sliderActive: true).isSliderVisible,
        isTrue,
      );
      // `.slider-scrolling` (500ms after a scroll)
      expect(
        _statePainter(document, sliderScrolling: true).isSliderVisible,
        isTrue,
      );
      // Hidden slider stays hit-testable: only its opacity changes upstream;
      // the geometry is unaffected by visibility.
      expect(
        _sliderRects(_statePainter(document, pointerOver: true)).single.top,
        closeTo(9, 0.0001),
      );
      // `shouldRepaint` reacts to a state change.
      expect(
        _statePainter(document, pointerOver: true).shouldRepaint(hidden),
        isTrue,
      );
    });

    testWidgets('always paints the slider fully; default mouseover hides it', (
      WidgetTester tester,
    ) async {
      await _mount(tester, showSlider: MinimapShowSlider.always);
      MinimapPainter painter = _painter(tester);
      expect(painter.isSliderVisible, isTrue);
      final List<Rect> sliders = _sliderRects(painter);
      expect(sliders.length, 1);
      expect(sliders.single.left, 0);
      expect(sliders.single.width, 84);
      expect(sliders.single.height, closeTo(30, 0.0001));
      expect(sliders.single.top, closeTo(9, 0.0001));

      await _mount(tester);
      painter = _painter(tester);
      expect(painter.showSlider, MinimapShowSlider.mouseover);
      expect(painter.isSliderVisible, isFalse);
      expect(_sliderRects(painter), isEmpty);
      // Bars are still painted.
      expect(_barTops(painter), isNotEmpty);
    });

    testWidgets('mouseover shows on hover and hides after the pointer leaves', (
      WidgetTester tester,
    ) async {
      await _mount(tester);
      expect(_painter(tester).isSliderVisible, isFalse);

      final TestGesture mouse = await _hover(
        tester,
        tester.getCenter(find.byKey(_minimapKey)),
      );
      expect(_painter(tester).pointerOver, isTrue);
      expect(_painter(tester).isSliderVisible, isTrue);
      expect(_sliderRects(_painter(tester)), isNotEmpty);

      await mouse.moveTo(const Offset(600, 400));
      await tester.pump();
      expect(_painter(tester).isSliderVisible, isFalse);
      expect(_sliderRects(_painter(tester)), isEmpty);
      await mouse.removePointer();
    });

    testWidgets('mouseover shows during a drag (`.active`) and after scroll', (
      WidgetTester tester,
    ) async {
      final (:document, :scroll, :origin) = await _mount(tester);
      // Drag starts on the (hidden) thumb at y = 15 (slider 8.59..38.59).
      final TestGesture drag = await tester.startGesture(
        origin + const Offset(40, 15),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      MinimapPainter painter = _painter(tester);
      expect(painter.sliderActive, isTrue);
      expect(painter.isSliderVisible, isTrue);
      expect(_sliderRects(painter), isNotEmpty);
      await drag.up();
      await tester.pump();
      expect(_painter(tester).sliderActive, isFalse);
      // The mouse is still over the minimap after `up`, so the hover keeps the
      // slider visible (`.slider-mouseover:hover`); leaving hides it.
      expect(_painter(tester).isSliderVisible, isTrue);
      await drag.moveTo(const Offset(600, 400));
      await tester.pump();
      expect(_painter(tester).isSliderVisible, isFalse);

      // A scroll keeps the slider visible for 500ms (`.slider-scrolling`),
      // even with the pointer outside.
      scroll.setScrollPosition(top: 2000);
      await tester.pump();
      painter = _painter(tester);
      expect(painter.sliderScrolling, isTrue);
      expect(painter.isSliderVisible, isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      painter = _painter(tester);
      expect(painter.sliderScrolling, isFalse);
      expect(painter.isSliderVisible, isFalse);
      expect(_sliderRects(painter), isEmpty);
      expect(document.getLineCount(), 1000);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('autohide (`.minimap-autohide-mouseover` / `-scroll`)', () {
    test('state matrix: whole minimap (and its slider) is hidden', () {
      final Document document = Document.create(_lines(1000));
      addTearDown(document.dispose);

      expect(_statePainter(document).isMinimapVisible, isTrue);

      final MinimapPainter mouseoverHidden = _statePainter(
        document,
        autohide: MinimapAutohide.mouseover,
      );
      expect(mouseoverHidden.isMinimapVisible, isFalse);
      expect(_paintedRects(mouseoverHidden), isEmpty);
      expect(mouseoverHidden.isSliderVisible, isFalse);
      final MinimapPainter mouseoverShown = _statePainter(
        document,
        autohide: MinimapAutohide.mouseover,
        pointerOver: true,
        showSlider: MinimapShowSlider.always,
      );
      expect(mouseoverShown.isMinimapVisible, isTrue);
      expect(mouseoverShown.isSliderVisible, isTrue);
      expect(_paintedRects(mouseoverShown), isNotEmpty);

      final MinimapPainter scrollHidden = _statePainter(
        document,
        autohide: MinimapAutohide.scroll,
        showSlider: MinimapShowSlider.always,
      );
      expect(scrollHidden.isMinimapVisible, isFalse);
      expect(scrollHidden.isSliderVisible, isFalse);
      expect(_paintedRects(scrollHidden), isEmpty);

      final MinimapPainter scrollShown = _statePainter(
        document,
        autohide: MinimapAutohide.scroll,
        autohideScrollActive: true,
        showSlider: MinimapShowSlider.always,
      );
      expect(scrollShown.isMinimapVisible, isTrue);
      expect(scrollShown.isSliderVisible, isTrue);
      expect(_paintedRects(scrollShown), isNotEmpty);
    });

    testWidgets('mouseover: hidden until hovered, hidden again on exit', (
      WidgetTester tester,
    ) async {
      final (:document, :scroll, :origin) = await _mount(
        tester,
        autohide: MinimapAutohide.mouseover,
      );
      MinimapPainter painter = _painter(tester);
      expect(painter.autohide, MinimapAutohide.mouseover);
      expect(painter.isMinimapVisible, isFalse);
      expect(_paintedRects(painter), isEmpty);
      expect(_barTops(painter), isEmpty);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);

      final TestGesture mouse = await _hover(
        tester,
        tester.getCenter(find.byKey(_minimapKey)),
      );
      painter = _painter(tester);
      expect(painter.isMinimapVisible, isTrue);
      expect(_barTops(painter), isNotEmpty);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);

      await mouse.moveTo(const Offset(600, 400));
      await tester.pump();
      painter = _painter(tester);
      expect(painter.isMinimapVisible, isFalse);
      expect(_paintedRects(painter), isEmpty);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
      await mouse.removePointer();
      expect(origin.dx, 0);
    });

    testWidgets(
      'scroll: shows on scroll for 500ms, stays while hovered, ignores input '
      'while hidden',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          lineCount: 1000,
          autohide: MinimapAutohide.scroll,
        );
        // Initially hidden with pointer-events none (the note is unused).
        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        expect(_painter(tester).isMinimapVisible, isFalse);
        expect(_paintedRects(_painter(tester)), isEmpty);

        // Hidden scroll mode ignores pointer input: clicking the map would
        // otherwise reveal a line in proportional mode.
        final double before = scroll.scrollTop;
        await tester.tapAt(origin + const Offset(40, 100));
        await tester.pump();
        expect(scroll.scrollTop, before);

        // A scroll activates the minimap (`.active`).
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        MinimapPainter painter = _painter(tester);
        expect(painter.autohideScrollActive, isTrue);
        expect(painter.isMinimapVisible, isTrue);
        expect(_barTops(painter), isNotEmpty);

        // Without hover, it hides 500ms after the scroll.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_painter(tester).isMinimapVisible, isFalse);

        // Scroll again; a hovered pointer keeps it visible past 500ms.
        scroll.setScrollPosition(top: 3000);
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isTrue);
        final TestGesture mouse = await _hover(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_painter(tester).autohideScrollActive, isTrue);

        // Leaving the minimap hides it after the 500ms grace period.
        await mouse.moveTo(const Offset(600, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isFalse);
        await mouse.removePointer();

        // Dispose the tree so the pending hide timer is cancelled.
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('widget: fill/fit click and drag behaviour', () {
    testWidgets(
      'fill click centres the slider under the pointer and drag maps by the '
      'contained slider ratio',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          lineCount: 20,
          size: MinimapSize.fill,
          contentHeight: 400,
          scrollTop: 0,
          scrollBeyondLastLine: false,
        );
        expect(document.getLineCount(), 20);
        // 20 lines in 200px (lineHeight 20): fill lineHeight floor(200/20) =
        // 10; sliderHeight 100, maxTop 100, scrollRange 200 → ratio 0.5.
        // slider centre is at y=50; clicking y=100 scrolls by (100-50)*2=100.
        await tester.tapAt(origin + const Offset(40, 100));
        await tester.pump();
        expect(scroll.scrollTop, 100);

        // A drag starting on the thumbnail maps 1 minimap px to 2 editor px.
        scroll.setScrollPosition(top: 0);
        await tester.pump();
        final TestGesture drag = await tester.startGesture(
          origin + const Offset(40, 60),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 10));
        await tester.pump();
        expect(scroll.scrollTop, 20);
        await drag.up();

        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}
