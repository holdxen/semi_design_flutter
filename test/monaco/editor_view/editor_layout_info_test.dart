// Upstream-derived tests for `ICodeEditor.getLayoutInfo()` +
// `EditorLayoutInfoComputer` (`MON-CORE-02` D5):
//
// Upstream sources (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:1472-1476` —
//    `getLayoutInfo()` returns `options.get(EditorOption.layoutInfo)` directly
//    (no `hasRealView` / model guard; the computed option is available without
//    a model).
//  * `src/vs/editor/browser/editorBrowser.ts:1099-1102` — `ICodeEditor`
//    `getLayoutInfo(): EditorLayoutInfo` ("Get the layout info for the editor").
//  * `src/vs/editor/common/config/editorOptions.ts:2556-2683` —
//    `OverviewRulerPosition` (`width`/`height`/`top`/`right`),
//    `RenderMinimap` (`None=0, Text=1, Blocks=2`), `EditorLayoutInfo` and
//    `EditorMinimapLayoutInfo` interfaces.
//  * `src/vs/editor/common/config/editorOptions.ts:2747-3170` —
//    `EditorLayoutInfoComputer.computeLayout` + `_computeMinimapLayout`:
//    `lineDecorationsWidth += 16` when `folding && showFoldingControls !==
//    'never'` (`:3047-3053`); `lineNumbersWidth = Math.round(digitCount *
//    maxDigitWidth)` with `digitCount = Math.max(lineNumbersDigitCount,
//    lineNumbersMinChars)` and 0 when line numbers off (`:3055-3059`);
//    `glyphMarginWidth = lineHeight * glyphMarginDecorationLaneCount` when
//    glyphMargin on (`:3061-3064`); left edges `glyphMarginLeft = 0`,
//    `lineNumbersLeft = glyphMarginLeft + glyphMarginWidth`,
//    `decorationsLeft = lineNumbersLeft + lineNumbersWidth`,
//    `contentLeft = decorationsLeft + lineDecorationsWidth` (`:3066-3069`);
//    `remainingWidth = outerWidth - glyphMarginWidth - lineNumbersWidth -
//    lineDecorationsWidth` (`:3071`); word-wrap flags (`:3073-3085`);
//    minimap left placement shifts gutter/content by `minimapWidth`
//    (`:3098-3105`); `contentWidth = remainingWidth - minimapWidth` (`:3106`);
//    `viewportColumn = Math.max(1, Math.floor((contentWidth -
//    verticalScrollbarWidth - 2) / typicalHalfwidthCharacterWidth))`
//    (`:3108-3110`); bounded/indicator wrappingColumn adjustment
//    (`:3114-3122`); overviewRuler `{top: verticalArrowSize, width:
//    verticalScrollbarWidth, height: outerHeight - 2 * verticalArrowSize,
//    right: 0}` (`:3124,3160-3165`).
//  * `src/vs/editor/common/config/editorOptions.ts:2805-3005` —
//    `computeContainedMinimapLineCount` / `_computeMinimapScale` /
//    `_computeMinimapLayout` (disabled defaults `:2846-2861`; proportional
//    width `:2987-2992`, `MINIMAP_GUTTER_WIDTH = 8` at `:889`; `fill`/`fit`/
//    sampling `:2909-2971`; `minimapLeft` `:2999`; canvas sizes `:2994-2996`).
//  * `src/vs/editor/common/model/textModel.ts:649-668,126,189-190` —
//    `isDominatedByLongLines()` (`LONG_LINE_BOUNDARY = 10000`, sum of long-line
//    chars > sum of short-line chars; false when too large for tokenization).
//  * `src/vs/editor/browser/config/editorConfiguration.ts:122-148` — env:
//    `outerWidth = container width`, `outerHeight = container height -
//    reservedHeight`; `:190-235` digit count / view line count.
//  * Upstream test suite: `src/vs/editor/test/browser/config/
//    editorLayoutProvider.test.ts:1-810` — `EditorLayoutProvider 1/1.1/2/...
//    14` cases + `issue #236999` minimap scale + `issue #31312` cursor 2px +
//    word-wrap indicator case (`:753-810`), mirrored below.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layout_info.dart';

/// Mirrors upstream `noMinimapInput` (`editorLayoutProvider.test.ts:121-134`)
/// plus the harness' option writes (`:53-110`: folding off, padding 0,
/// no minimap, word wrap off, overrides inherit, scrollBeyondLastLine
/// uninitialized -> falsy).
EditorLayoutInfoInput _noMinimapInput({
  double outerWidth = 1000,
  double outerHeight = 800,
  bool showGlyphMargin = false,
  double lineHeight = 16,
  bool showLineNumbers = false,
  int lineNumbersMinChars = 0,
  int lineNumbersDigitCount = 1,
  double lineDecorationsWidth = 10,
  double typicalHalfwidthCharacterWidth = 10,
  double maxDigitWidth = 10,
  double verticalScrollbarWidth = 0,
  bool verticalScrollbarHasArrows = false,
  double scrollbarArrowSize = 0,
  double horizontalScrollbarHeight = 0,
  double pixelRatio = 1,
  String wordWrap = 'off',
  int wordWrapColumn = 80,
  bool wordWrapIndicator = false,
  String minimapSize = 'proportional',
  String minimapSide = 'right',
  bool minimap = false,
  bool minimapRenderCharacters = true,
  int minimapMaxColumn = 150,
  int minimapScale = 1,
  double viewLineCount = 9,
}) => EditorLayoutInfoInput(
  outerWidth: outerWidth,
  outerHeight: outerHeight,
  lineHeight: lineHeight,
  lineNumbersDigitCount: lineNumbersDigitCount,
  typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
  maxDigitWidth: maxDigitWidth,
  pixelRatio: pixelRatio,
  viewLineCount: viewLineCount,
  glyphMarginDecorationLaneCount: 1,
  glyphMargin: showGlyphMargin,
  lineNumbersEnabled: showLineNumbers,
  lineNumbersMinChars: lineNumbersMinChars,
  lineDecorationsWidth: lineDecorationsWidth,
  folding: false,
  showFoldingDecoration: false,
  minimapEnabled: minimap,
  minimapSize: minimapSize,
  minimapSide: minimapSide,
  minimapRenderCharacters: minimapRenderCharacters,
  minimapMaxColumn: minimapMaxColumn,
  minimapScale: minimapScale,
  verticalScrollbarSize: verticalScrollbarWidth,
  horizontalScrollbarSize: horizontalScrollbarHeight,
  verticalHasArrows: verticalScrollbarHasArrows,
  arrowSize: scrollbarArrowSize,
  scrollBeyondLastLine: false,
  wordWrap: wordWrap,
  wordWrapColumn: wordWrapColumn,
  wordWrapIndicator: wordWrapIndicator,
);

/// Mirrors upstream `noMinimapLayout` (`editorLayoutProvider.test.ts:156-167`).
EditorMinimapLayoutInfo _noMinimapLayout(double outerHeight) =>
    EditorMinimapLayoutInfo(
      renderMinimap: RenderMinimap.none,
      minimapLeft: 0,
      minimapWidth: 0,
      minimapHeightIsEditorHeight: false,
      minimapIsSampling: false,
      minimapScale: 1,
      minimapLineHeight: 1,
      minimapCanvasInnerWidth: 0,
      minimapCanvasInnerHeight: outerHeight,
      minimapCanvasOuterWidth: 0,
      minimapCanvasOuterHeight: outerHeight,
    );

EditorLayoutInfo _layout(EditorLayoutInfoInput input) =>
    EditorLayoutInfoComputer.computeLayout(input);

void expectNoMinimapBase(
  EditorLayoutInfo actual, {
  required double width,
  required double height,
}) {
  expect(actual.width, width);
  expect(actual.height, height);
  expect(actual.glyphMarginLeft, 0);
  expect(actual.glyphMarginWidth, 0);
  expect(actual.glyphMarginDecorationLaneCount, 1);
  expect(actual.decorationsWidth, 10);
  expect(actual.isWordWrapMinified, isFalse);
  expect(actual.isViewportWrapping, isFalse);
  expect(actual.wrappingColumn, -1);
}

void main() {
  group('EditorLayoutInfoComputer.computeLayout — upstream '
      'editorLayoutProvider.test.ts cases', () {
    test('EditorLayoutProvider 1 (no minimap, no scrollbars)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(outerWidth: 1000, outerHeight: 800),
      );
      expectNoMinimapBase(actual, width: 1000, height: 800);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.lineNumbersWidth, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 990);
      expect(actual.minimap, _noMinimapLayout(800));
      expect(actual.viewportColumn, 98);
      expect(actual.verticalScrollbarWidth, 0);
      expect(actual.horizontalScrollbarHeight, 0);
      expect(
        actual.overviewRuler,
        const OverviewRulerPosition(top: 0, width: 0, height: 800, right: 0),
      );
    });

    test('EditorLayoutProvider 1.1 (scrollbar width + arrows)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 1000,
          outerHeight: 800,
          verticalScrollbarWidth: 11,
          horizontalScrollbarHeight: 12,
          scrollbarArrowSize: 13,
          verticalScrollbarHasArrows: true,
        ),
      );
      expectNoMinimapBase(actual, width: 1000, height: 800);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.lineNumbersWidth, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 990);
      expect(actual.minimap, _noMinimapLayout(800));
      expect(actual.viewportColumn, 97);
      expect(actual.verticalScrollbarWidth, 11);
      expect(actual.horizontalScrollbarHeight, 12);
      expect(
        actual.overviewRuler,
        const OverviewRulerPosition(
          top: 13,
          width: 11,
          height: 800 - 2 * 13,
          right: 0,
        ),
      );
    });

    test('EditorLayoutProvider 2/3 (900 width / 900 height)', () {
      for (final double height in <double>[800, 900]) {
        final EditorLayoutInfo actual = _layout(
          _noMinimapInput(outerWidth: 900, outerHeight: height),
        );
        expectNoMinimapBase(actual, width: 900, height: height);
        expect(actual.lineNumbersLeft, 0);
        expect(actual.lineNumbersWidth, 0);
        expect(actual.decorationsLeft, 0);
        expect(actual.contentLeft, 10);
        expect(actual.contentWidth, 890);
        expect(actual.minimap, _noMinimapLayout(height));
        expect(actual.viewportColumn, 88);
        expect(actual.verticalScrollbarWidth, 0);
        expect(actual.horizontalScrollbarHeight, 0);
        expect(
          actual.overviewRuler,
          OverviewRulerPosition(top: 0, width: 0, height: height, right: 0),
        );
      }
    });

    test('EditorLayoutProvider 4 (line numbers off ignores min chars)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 900,
          outerHeight: 900,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 1,
        ),
      );
      expectNoMinimapBase(actual, width: 900, height: 900);
      expect(actual.lineNumbersWidth, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 890);
      expect(actual.viewportColumn, 88);
    });

    test(
      'EditorLayoutProvider 5/6 (lineNumbersWidth = minChars * maxDigitWidth)',
      () {
        for (final int digitCount in <int>[1, 5]) {
          final EditorLayoutInfo actual = _layout(
            _noMinimapInput(
              outerWidth: 900,
              outerHeight: 900,
              showLineNumbers: true,
              lineNumbersMinChars: 5,
              lineNumbersDigitCount: digitCount,
            ),
          );
          expectNoMinimapBase(actual, width: 900, height: 900);
          expect(actual.lineNumbersLeft, 0);
          expect(actual.lineNumbersWidth, 50);
          expect(actual.decorationsLeft, 50);
          expect(actual.contentLeft, 60);
          expect(actual.contentWidth, 840);
          expect(actual.viewportColumn, 83);
        }
      },
    );

    test('EditorLayoutProvider 7 (digit count above minChars)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
        ),
      );
      expect(actual.lineNumbersLeft, 0);
      expect(actual.lineNumbersWidth, 60);
      expect(actual.decorationsLeft, 60);
      expect(actual.contentLeft, 70);
      expect(actual.contentWidth, 830);
      expect(actual.viewportColumn, 82);
    });

    test('EditorLayoutProvider 8 (5px digits)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
          typicalHalfwidthCharacterWidth: 5,
          maxDigitWidth: 5,
        ),
      );
      expect(actual.lineNumbersWidth, 30);
      expect(actual.decorationsLeft, 30);
      expect(actual.contentLeft, 40);
      expect(actual.contentWidth, 860);
      expect(actual.viewportColumn, 171);
    });

    test('EditorLayoutProvider 8 - rounds floats', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
          typicalHalfwidthCharacterWidth: 5.05,
          maxDigitWidth: 5.05,
        ),
      );
      expect(actual.lineNumbersWidth, 30);
      expect(actual.decorationsLeft, 30);
      expect(actual.contentLeft, 40);
      expect(actual.contentWidth, 860);
      expect(actual.viewportColumn, 169);
    });
  });

  group('EditorLayoutInfoComputer.computeLayout — upstream minimap cases', () {
    EditorLayoutInfoInput minimapInput({
      required int lineNumbersDigitCount,
      String minimapSide = 'right',
      String minimapSize = 'proportional',
      double pixelRatio = 1,
      int minimapScale = 1,
      double viewLineCount = 9,
    }) => _noMinimapInput(
      outerWidth: 1000,
      outerHeight: 800,
      lineNumbersDigitCount: lineNumbersDigitCount,
      minimap: true,
      minimapSide: minimapSide,
      minimapSize: minimapSize,
      minimapRenderCharacters: true,
      minimapMaxColumn: 150,
      minimapScale: minimapScale,
      pixelRatio: pixelRatio,
      viewLineCount: viewLineCount,
    );

    test('EditorLayoutProvider 9 - render minimap', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(lineNumbersDigitCount: 1),
      );
      expect(actual.width, 1000);
      expect(actual.height, 800);
      expect(actual.glyphMarginWidth, 0);
      expect(actual.glyphMarginDecorationLaneCount, 1);
      expect(actual.lineNumbersWidth, 0);
      expect(actual.decorationsWidth, 10);
      expect(actual.isWordWrapMinified, isFalse);
      expect(actual.isViewportWrapping, isFalse);
      expect(actual.wrappingColumn, -1);
      expect(actual.verticalScrollbarWidth, 0);
      expect(actual.horizontalScrollbarHeight, 0);
      expect(
        actual.overviewRuler,
        const OverviewRulerPosition(top: 0, width: 0, height: 800, right: 0),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 893);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 903,
          minimapWidth: 97,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 1,
          minimapLineHeight: 2,
          minimapCanvasInnerWidth: 97,
          minimapCanvasInnerHeight: 800,
          minimapCanvasOuterWidth: 97,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 89);
    });

    test('EditorLayoutProvider 9 - render minimap with pixelRatio = 2', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(lineNumbersDigitCount: 1, pixelRatio: 2),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 893);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 903,
          minimapWidth: 97,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 2,
          minimapLineHeight: 4,
          minimapCanvasInnerWidth: 194,
          minimapCanvasInnerHeight: 1600,
          minimapCanvasOuterWidth: 97,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 89);
    });

    test('EditorLayoutProvider 9 - render minimap with pixelRatio = 4', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(lineNumbersDigitCount: 1, pixelRatio: 4),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 935);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 945,
          minimapWidth: 55,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 2,
          minimapLineHeight: 4,
          minimapCanvasInnerWidth: 220,
          minimapCanvasInnerHeight: 3200,
          minimapCanvasOuterWidth: 55,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 93);
    });

    test('EditorLayoutProvider 10 - render minimap to left', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(
          lineNumbersDigitCount: 1,
          minimapSide: 'left',
          pixelRatio: 4,
        ),
      );
      expect(actual.glyphMarginLeft, 55);
      expect(actual.lineNumbersLeft, 55);
      expect(actual.decorationsLeft, 55);
      expect(actual.contentLeft, 65);
      expect(actual.contentWidth, 935);
      expect(actual.minimap.minimapLeft, 0);
      expect(actual.minimap.minimapWidth, 55);
      expect(actual.minimap.minimapScale, 2);
      expect(actual.minimap.minimapLineHeight, 4);
      expect(actual.minimap.minimapCanvasInnerWidth, 220);
      expect(actual.minimap.minimapCanvasInnerHeight, 3200);
      expect(actual.minimap.minimapCanvasOuterWidth, 55);
      expect(actual.minimap.renderMinimap, RenderMinimap.text);
      expect(actual.viewportColumn, 93);
    });

    test('EditorLayoutProvider 11 - fill without sampling', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(
          lineNumbersDigitCount: 3,
          minimapSize: 'fill',
          pixelRatio: 2,
          viewLineCount: 120,
        ),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 893);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 903,
          minimapWidth: 97,
          minimapHeightIsEditorHeight: true,
          minimapIsSampling: false,
          minimapScale: 3,
          minimapLineHeight: 13,
          minimapCanvasInnerWidth: 291,
          minimapCanvasInnerHeight: 1560,
          minimapCanvasOuterWidth: 97,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 89);
    });

    test('EditorLayoutProvider 12 - fill with sampling', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(
          lineNumbersDigitCount: 4,
          minimapSize: 'fill',
          pixelRatio: 2,
          viewLineCount: 2500,
        ),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 935);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 945,
          minimapWidth: 55,
          minimapHeightIsEditorHeight: true,
          minimapIsSampling: true,
          minimapScale: 1,
          minimapLineHeight: 1,
          minimapCanvasInnerWidth: 110,
          minimapCanvasInnerHeight: 1600,
          minimapCanvasOuterWidth: 55,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 93);
    });

    test('EditorLayoutProvider 13 - fit without sampling', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(
          lineNumbersDigitCount: 3,
          minimapSize: 'fit',
          pixelRatio: 2,
          viewLineCount: 120,
        ),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 893);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 903,
          minimapWidth: 97,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 2,
          minimapLineHeight: 4,
          minimapCanvasInnerWidth: 194,
          minimapCanvasInnerHeight: 1600,
          minimapCanvasOuterWidth: 97,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 89);
    });

    test('EditorLayoutProvider 14 - fit with sampling', () {
      final EditorLayoutInfo actual = _layout(
        minimapInput(
          lineNumbersDigitCount: 4,
          minimapSize: 'fit',
          pixelRatio: 2,
          viewLineCount: 2500,
        ),
      );
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
      expect(actual.decorationsLeft, 0);
      expect(actual.contentLeft, 10);
      expect(actual.contentWidth, 935);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 945,
          minimapWidth: 55,
          minimapHeightIsEditorHeight: true,
          minimapIsSampling: true,
          minimapScale: 1,
          minimapLineHeight: 1,
          minimapCanvasInnerWidth: 110,
          minimapCanvasInnerHeight: 1600,
          minimapCanvasOuterWidth: 55,
          minimapCanvasOuterHeight: 800,
        ),
      );
      expect(actual.viewportColumn, 93);
    });

    test(
      'issue #236999: minimap scale does not jump crossing pixel ratio 2',
      () {
        final List<double> pixelRatios = <double>[
          1,
          1.25,
          1.5,
          1.75,
          1.96,
          1.9999998,
          2,
          2.5,
        ];
        final List<List<double>> actual = <int>[1, 2, 3].map((
          int minimapScale,
        ) {
          return pixelRatios
              .map(
                (double pixelRatio) => _layout(
                  minimapInput(
                    lineNumbersDigitCount: 1,
                    pixelRatio: pixelRatio,
                    minimapScale: minimapScale,
                  ),
                ).minimap.minimapScale,
              )
              .toList();
        }).toList();
        expect(actual, <List<double>>[
          <double>[1, 1, 1, 1, 2, 2, 2, 2],
          <double>[2, 2, 3, 3, 4, 4, 4, 4],
          <double>[3, 3, 4, 5, 6, 6, 6, 6],
        ]);
      },
    );
  });

  group('EditorLayoutInfoComputer.computeLayout — glyph margin / folding / '
      'word wrap', () {
    test('issue #31312: when wrapping, leave 2px for the cursor', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 1201,
          outerHeight: 422,
          showGlyphMargin: true,
          lineHeight: 30,
          showLineNumbers: true,
          lineNumbersMinChars: 3,
          lineNumbersDigitCount: 1,
          lineDecorationsWidth: 26,
          typicalHalfwidthCharacterWidth: 12.04296875,
          maxDigitWidth: 12.04296875,
          verticalScrollbarWidth: 14,
          horizontalScrollbarHeight: 10,
          scrollbarArrowSize: 11,
          minimap: true,
          minimapSide: 'right',
          minimapRenderCharacters: true,
          minimapMaxColumn: 120,
          pixelRatio: 2,
          viewLineCount: 9,
        ),
      );
      expect(actual.width, 1201);
      expect(actual.height, 422);
      expect(actual.glyphMarginLeft, 0);
      expect(actual.glyphMarginWidth, 30);
      expect(actual.glyphMarginDecorationLaneCount, 1);
      expect(actual.lineNumbersLeft, 30);
      expect(actual.lineNumbersWidth, 36);
      expect(actual.decorationsLeft, 66);
      expect(actual.decorationsWidth, 26);
      expect(actual.contentLeft, 92);
      expect(actual.contentWidth, 1018);
      expect(
        actual.minimap,
        const EditorMinimapLayoutInfo(
          renderMinimap: RenderMinimap.text,
          minimapLeft: 1096,
          minimapWidth: 91,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 2,
          minimapLineHeight: 4,
          minimapCanvasInnerWidth: 182,
          minimapCanvasInnerHeight: 844,
          minimapCanvasOuterWidth: 91,
          minimapCanvasOuterHeight: 422,
        ),
      );
      expect(actual.viewportColumn, 83);
      expect(actual.isWordWrapMinified, isFalse);
      expect(actual.isViewportWrapping, isFalse);
      expect(actual.wrappingColumn, -1);
      expect(actual.verticalScrollbarWidth, 14);
      expect(actual.horizontalScrollbarHeight, 10);
      expect(
        actual.overviewRuler,
        const OverviewRulerPosition(top: 0, width: 14, height: 422, right: 0),
      );
    });

    test('leaves the rightmost column for the word wrap indicator', () {
      EditorLayoutInfo wrappingOf(
        String wordWrap,
        bool wordWrapIndicator, {
        int wordWrapColumn = 40,
      }) => _layout(
        _noMinimapInput(
          outerWidth: 1000,
          outerHeight: 800,
          wordWrap: wordWrap,
          wordWrapColumn: wordWrapColumn,
          wordWrapIndicator: wordWrapIndicator,
        ),
      );
      final EditorLayoutInfo off = wrappingOf('off', true);
      final EditorLayoutInfo on = wrappingOf('on', false);
      final EditorLayoutInfo onWithIndicator = wrappingOf('on', true);
      final EditorLayoutInfo bounded = wrappingOf('bounded', false);
      final EditorLayoutInfo boundedWithIndicator = wrappingOf('bounded', true);
      final EditorLayoutInfo wordWrapColumnWithIndicator = wrappingOf(
        'wordWrapColumn',
        true,
      );
      final EditorLayoutInfo wideWordWrapColumnWithIndicator = wrappingOf(
        'wordWrapColumn',
        true,
        wordWrapColumn: 120,
      );
      expect(
        <String, (double, double)>{
          'off': (off.viewportColumn, off.wrappingColumn),
          'on': (on.viewportColumn, on.wrappingColumn),
          'onWithIndicator': (
            onWithIndicator.viewportColumn,
            onWithIndicator.wrappingColumn,
          ),
          'bounded': (bounded.viewportColumn, bounded.wrappingColumn),
          'boundedWithIndicator': (
            boundedWithIndicator.viewportColumn,
            boundedWithIndicator.wrappingColumn,
          ),
          'wordWrapColumnWithIndicator': (
            wordWrapColumnWithIndicator.viewportColumn,
            wordWrapColumnWithIndicator.wrappingColumn,
          ),
          'wideWordWrapColumnWithIndicator': (
            wideWordWrapColumnWithIndicator.viewportColumn,
            wideWordWrapColumnWithIndicator.wrappingColumn,
          ),
        },
        <String, (double, double)>{
          'off': (98, -1),
          'on': (98, 98),
          'onWithIndicator': (98, 97),
          'bounded': (98, 40),
          'boundedWithIndicator': (98, 40),
          'wordWrapColumnWithIndicator': (98, 40),
          'wideWordWrapColumnWithIndicator': (98, 120),
        },
      );
      expect(on.isViewportWrapping, isTrue);
      expect(on.isWordWrapMinified, isFalse);
      expect(bounded.isViewportWrapping, isTrue);
      expect(wordWrapColumnWithIndicator.isViewportWrapping, isFalse);
      expect(wordWrapColumnWithIndicator.isWordWrapMinified, isFalse);
    });

    test(
      'folding adds 16px to decorationsWidth when folding controls shown',
      () {
        final EditorLayoutInfo folding = _layout(
          _noMinimapInput(
            outerWidth: 800,
            outerHeight: 600,
            lineDecorationsWidth: 10,
          ).copyWith(folding: true, showFoldingDecoration: true),
        );
        expect(folding.decorationsWidth, 26);
        expect(folding.contentLeft, 26);
        expect(folding.contentWidth, 774);

        // `editorOptions.ts:3047-3053`: `folding && showFoldingControls !==
        // 'never'`; folding off or controls 'never' keep the base width.
        final EditorLayoutInfo foldingOff = _layout(
          _noMinimapInput(
            outerWidth: 800,
            outerHeight: 600,
            lineDecorationsWidth: 10,
          ).copyWith(folding: false, showFoldingDecoration: true),
        );
        expect(foldingOff.decorationsWidth, 10);
        expect(foldingOff.contentLeft, 10);
        expect(foldingOff.contentWidth, 790);

        final EditorLayoutInfo controlsNever = _layout(
          _noMinimapInput(
            outerWidth: 800,
            outerHeight: 600,
            lineDecorationsWidth: 10,
          ).copyWith(folding: true, showFoldingDecoration: false),
        );
        expect(controlsNever.decorationsWidth, 10);
        expect(controlsNever.contentLeft, 10);
        expect(controlsNever.contentWidth, 790);
      },
    );

    test('glyphMarginWidth scales with glyphMarginDecorationLaneCount '
        '(editorOptions.ts:3061-3064,3133)', () {
      final EditorLayoutInfo oneLane = _layout(
        _noMinimapInput(
          outerWidth: 800,
          outerHeight: 600,
          showGlyphMargin: true,
          lineHeight: 20,
        ),
      );
      expect(oneLane.glyphMarginWidth, 20);
      expect(oneLane.glyphMarginDecorationLaneCount, 1);
      expect(oneLane.lineNumbersLeft, 20);
      expect(oneLane.decorationsLeft, 20);
      expect(oneLane.contentLeft, 30);
      expect(oneLane.contentWidth, 770);
      final EditorLayoutInfo threeLanes = _layout(
        EditorLayoutInfoInput(
          outerWidth: 800,
          outerHeight: 600,
          lineHeight: 20,
          lineNumbersDigitCount: 2,
          typicalHalfwidthCharacterWidth: 8,
          maxDigitWidth: 8,
          viewLineCount: 50,
          glyphMarginDecorationLaneCount: 3,
          glyphMargin: true,
          lineNumbersEnabled: true,
          lineNumbersMinChars: 5,
          lineDecorationsWidth: 10,
          folding: false,
          showFoldingDecoration: false,
          minimapEnabled: false,
          scrollBeyondLastLine: false,
          verticalScrollbarSize: 14,
          horizontalScrollbarSize: 12,
        ),
      );
      expect(threeLanes.glyphMarginWidth, 60);
      expect(threeLanes.glyphMarginDecorationLaneCount, 3);
      expect(threeLanes.lineNumbersLeft, 60);
      expect(threeLanes.lineNumbersWidth, 40);
      expect(threeLanes.decorationsLeft, 100);
      expect(threeLanes.contentLeft, 110);
      expect(threeLanes.contentWidth, 690);
      // viewportColumn = max(1, floor((690 - 14 - 2) / 8)) = 84.
      expect(threeLanes.viewportColumn, 84);
    });

    test('glyphMargin off => width 0 regardless of lane count', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(showGlyphMargin: false, lineHeight: 20),
      );
      expect(actual.glyphMarginWidth, 0);
      expect(actual.glyphMarginLeft, 0);
      expect(actual.lineNumbersLeft, 0);
    });

    test('viewportColumn clamps to at least 1 for tiny content '
        '(editorOptions.ts:3108-3110)', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 12,
          outerHeight: 100,
          lineDecorationsWidth: 10,
        ),
      );
      expect(actual.contentWidth, 2);
      expect(actual.viewportColumn, 1);
    });
  });

  group('EditorLayoutInfoComputer.computeLayout — word wrap overrides and '
      'minified wrapping', () {
    EditorLayoutInfo wrap({
      String wordWrap = 'off',
      String wordWrapOverride1 = 'inherit',
      String wordWrapOverride2 = 'inherit',
      bool accessibilitySupportEnabled = false,
      bool isDominatedByLongLines = false,
      int wordWrapColumn = 40,
    }) => _layout(
      EditorLayoutInfoInput(
        outerWidth: 1000,
        outerHeight: 800,
        lineHeight: 16,
        lineNumbersDigitCount: 1,
        typicalHalfwidthCharacterWidth: 10,
        maxDigitWidth: 10,
        viewLineCount: 100,
        glyphMargin: false,
        lineNumbersEnabled: false,
        lineNumbersMinChars: 0,
        lineDecorationsWidth: 10,
        folding: false,
        showFoldingDecoration: false,
        minimapEnabled: false,
        verticalScrollbarSize: 0,
        horizontalScrollbarSize: 0,
        arrowSize: 0,
        scrollBeyondLastLine: false,
        wordWrap: wordWrap,
        wordWrapColumn: wordWrapColumn,
        wordWrapOverride1: wordWrapOverride1,
        wordWrapOverride2: wordWrapOverride2,
        accessibilitySupportEnabled: accessibilitySupportEnabled,
        isDominatedByLongLines: isDominatedByLongLines,
      ),
    );

    test(
      'wordWrapOverride2 wins when not inherit (editorOptions.ts:3026-3028)',
      () {
        // override2 = wordWrapColumn, override1 = on => override2 replaces
        // override1, so the effective wordWrap is wordWrapColumn (column 40).
        final EditorLayoutInfo actual = wrap(
          wordWrap: 'on',
          wordWrapOverride1: 'on',
          wordWrapOverride2: 'wordWrapColumn',
          wordWrapColumn: 40,
        );
        expect(actual.isViewportWrapping, isFalse);
        expect(actual.wrappingColumn, 40);
      },
    );

    test('wordWrapOverride1 wins when override2 is inherit', () {
      final EditorLayoutInfo actual = wrap(
        wordWrap: 'off',
        wordWrapOverride1: 'on',
      );
      expect(actual.isViewportWrapping, isTrue);
      expect(actual.wrappingColumn, 98);
    });

    test(
      'accessibility + long lines forces viewport wrapping and minified flag',
      () {
        // `editorOptions.ts:3077-3081`: only when
        // accessibilitySupport === Enabled, wordWrapOverride1 === 'inherit'
        // (after override2) and isDominatedByLongLines.
        final EditorLayoutInfo minified = wrap(
          wordWrap: 'off',
          accessibilitySupportEnabled: true,
          isDominatedByLongLines: true,
        );
        expect(minified.isWordWrapMinified, isTrue);
        expect(minified.isViewportWrapping, isTrue);
        expect(minified.wrappingColumn, 98);

        final EditorLayoutInfo notAccessible = wrap(
          wordWrap: 'off',
          accessibilitySupportEnabled: false,
          isDominatedByLongLines: true,
        );
        expect(notAccessible.isWordWrapMinified, isFalse);
        expect(notAccessible.isViewportWrapping, isFalse);
        expect(notAccessible.wrappingColumn, -1);

        // `editorOptions.ts:3077`: the minified branch requires the resolved
        // `wordWrapOverride1 === 'inherit'`; an explicit override disables it.
        final EditorLayoutInfo overridden = wrap(
          wordWrap: 'on',
          wordWrapOverride1: 'on',
          accessibilitySupportEnabled: true,
          isDominatedByLongLines: true,
        );
        expect(overridden.isWordWrapMinified, isFalse);
        expect(overridden.isViewportWrapping, isTrue);
      },
    );
  });

  group('EditorLayoutInfoComputer port integration inputs', () {
    test('minimapWidthOverride replaces computed width but keeps upstream '
        'contentWidth / viewportColumn relation', () {
      final EditorLayoutInfo actual = _layout(
        EditorLayoutInfoInput(
          outerWidth: 400,
          outerHeight: 300,
          lineHeight: 20,
          lineNumbersDigitCount: 2,
          typicalHalfwidthCharacterWidth: 8,
          maxDigitWidth: 8,
          viewLineCount: 50,
          glyphMargin: true,
          lineNumbersEnabled: true,
          lineNumbersMinChars: 5,
          lineDecorationsWidth: 10,
          folding: true,
          showFoldingDecoration: true,
          minimapEnabled: true,
          minimapSize: 'proportional',
          minimapSide: 'right',
          minimapRenderCharacters: true,
          minimapMaxColumn: 120,
          minimapScale: 1,
          verticalScrollbarSize: 14,
          horizontalScrollbarSize: 12,
          scrollBeyondLastLine: true,
          minimapWidthOverride: 40,
        ),
      );
      expect(actual.glyphMarginWidth, 20);
      expect(actual.lineNumbersWidth, 40);
      expect(actual.decorationsWidth, 26);
      expect(actual.contentLeft, 86);
      expect(actual.minimap.minimapWidth, 40);
      expect(actual.minimap.minimapLeft, 400 - 40 - 14);
      expect(actual.contentWidth, 400 - 20 - 40 - 26 - 40);
      expect(
        actual.viewportColumn,
        ((actual.contentWidth - 14 - 2) / 8).floor(),
      );
    });

    test('minimap disabled: renderMinimap none and canvas inner width 0', () {
      final EditorLayoutInfo actual = _layout(
        EditorLayoutInfoInput(
          outerWidth: 400,
          outerHeight: 300,
          lineHeight: 20,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 8,
          maxDigitWidth: 8,
          viewLineCount: 10,
          glyphMargin: false,
          lineNumbersEnabled: true,
          lineNumbersMinChars: 5,
          lineDecorationsWidth: 10,
          folding: false,
          showFoldingDecoration: false,
          minimapEnabled: false,
          scrollBeyondLastLine: false,
        ),
      );
      expect(actual.minimap.renderMinimap, RenderMinimap.none);
      expect(actual.minimap.minimapWidth, 0);
      expect(actual.minimap.minimapLeft, 0);
      expect(actual.minimap.minimapScale, 1);
      expect(actual.minimap.minimapLineHeight, 1);
      expect(actual.minimap.minimapCanvasInnerWidth, 0);
      expect(actual.minimap.minimapCanvasInnerHeight, 300);
      expect(actual.minimap.minimapCanvasOuterWidth, 0);
      expect(actual.minimap.minimapCanvasOuterHeight, 300);
      expect(actual.minimap.minimapHeightIsEditorHeight, isFalse);
      expect(actual.minimap.minimapIsSampling, isFalse);
    });

    test('renderCharacters false selects RenderMinimap.blocks', () {
      final EditorLayoutInfo actual = _layout(
        _noMinimapInput(
          outerWidth: 1000,
          outerHeight: 800,
          minimap: true,
          minimapRenderCharacters: false,
        ),
      );
      expect(actual.minimap.renderMinimap, RenderMinimap.blocks);
      // Blocks use baseCharHeight 3 => minimapLineHeight 3 in proportional.
      expect(actual.minimap.minimapLineHeight, 3);
    });
  });

  group('EditorLayoutInfoComputer.isDominatedByLongLines '
      '(textModel.ts:649-668)', () {
    test('long lines dominate when their char sum is strictly greater', () {
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[10000]),
        isTrue,
      );
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[9999, 9999]),
        isFalse,
      );
      // 10000 long vs 10000 small -> not strictly greater.
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[10000, 9999, 1]),
        isFalse,
      );
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[20000, 500]),
        isTrue,
      );
    });

    test('lines below the 10000 boundary never count as long', () {
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[9999, 9999]),
        isFalse,
      );
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[10000, 9999]),
        isTrue,
      );
    });

    test('too-large-for-tokenization models return false', () {
      expect(
        EditorLayoutInfoComputer.isDominatedByLongLines(<int>[
          100000,
        ], tooLargeForTokenization: true),
        isFalse,
      );
    });
  });

  group('EditorLayoutInfo value semantics', () {
    test('== / hashCode / toString cover every field', () {
      final EditorLayoutInfo a = _layout(
        _noMinimapInput(minimap: true, outerWidth: 1000, outerHeight: 800),
      );
      final EditorLayoutInfo b = _layout(
        _noMinimapInput(minimap: true, outerWidth: 1000, outerHeight: 800),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('EditorLayoutInfo('));
      expect(a.toString(), contains('minimap'));
      expect(a.minimap.toString(), contains('renderMinimap'));
      expect(a.overviewRuler.toString(), contains('OverviewRulerPosition'));
      final EditorLayoutInfo c = _layout(
        _noMinimapInput(minimap: true, outerWidth: 1001, outerHeight: 800),
      );
      expect(a == c, isFalse);
    });
  });
}
