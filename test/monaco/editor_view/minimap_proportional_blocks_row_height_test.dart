// wave186 (b) — PROPORTIONAL blocks rows use upstream's `baseCharHeight 3`
// (the wave185 §6.3 / wave184 §6.5 residual: "2px legacy blocks row height").
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `common/config/editorOptions.ts:2887-2890` —
//     `const baseCharHeight = minimapRenderCharacters ? 2 : 3;` and
//     `let minimapLineHeight = baseCharHeight * minimapScale;`, so a
//     proportional BLOCKS strip has 3px rows at scale 1 (a TEXT strip 2px);
//     the port's layout-info computer already mirrors that
//     (`editor_layout_info.dart`, pinned by
//     `editor_layout_info_test.dart` "Blocks use baseCharHeight 3 =>
//     minimapLineHeight 3 in proportional") while `computeMinimapLayout` in
//     `editor_minimap.dart` kept a 2px "port adaptation";
//   * `minimap.ts:2184-2186` — per row the renderer sizes
//     `baseCharHeight = (renderMinimap === Text ? 2 : 3)`,
//     `renderMinimapLineHeight = baseCharHeight * fontScale` and centres with
//     `innerLinePadding = floor((minimapLineHeight - renderMinimapLineHeight)
//     / 2)`;
//   * `minimapCharRenderer.ts:83-95` (`blockRenderChar`) — a block glyph is
//     `Constants.BASE_CHAR_HEIGHT * scale` = `2 * fontScale` px tall, drawn
//     at `dy + innerLinePadding` (`minimap.ts:2384`), i.e. a 2px block in a
//     3px row with a 1px gap below it at scale 1;
//   * `minimapCharSheet.ts:15` — `BASE_CHAR_HEIGHT = 2`.
//
// Scope: PROPORTIONAL rows (the `fill`/`fit` bar geometry is pinned at the
// bottom of this file and re-anchored by wave189 to the same upstream box,
// see `minimap_contained_blocks_test.dart`).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const double _lineHeight = 20;
const double _viewportHeight = 400;
const double _minimapHeight = 400;

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

class _RectRecorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Bars are drawn at x=8 (upstream `MINIMAP_GUTTER_WIDTH`, `minimap.ts:2353`);
/// the slider occupies the full width at x=0.
List<Rect> _bars(_RectRecorder recorder) => <Rect>[
  for (final ({Rect rect, Paint paint}) r in recorder.rects)
    if (r.rect.left == 8) r.rect,
];

void main() {
  group(
    'proportional blocks rows = baseCharHeight 3 (editorOptions.ts:2890)',
    () {
      test(
        'computeMinimapLayout gives blocks 3px rows, text 2px rows',
        () {
          final MinimapLayoutInfo blocks = computeMinimapLayout(
            size: MinimapSize.proportional,
            outerWidth: 800,
            outerHeight: _minimapHeight,
            lineHeight: _lineHeight,
            viewLineCount: 1000,
            minimapWidth: 84,
            renderCharacters: false,
          );
          // `minimapLineHeight = baseCharHeight * minimapScale = 3 * 1`.
          expect(blocks.minimapLineHeight, 3);
          expect(blocks.minimapScale, 1);
          expect(blocks.minimapHeightIsEditorHeight, isFalse);
          expect(blocks.minimapIsSampling, isFalse);
          // `minimapLineCount = floor(canvasInnerHeight / minimapLineHeight)`
          // (`minimap.ts:361`): 133 rows fit in 400px, not 200.
          expect(blocks.minimapLineCount, 133);

          final MinimapLayoutInfo text = computeMinimapLayout(
            size: MinimapSize.proportional,
            outerWidth: 800,
            outerHeight: _minimapHeight,
            lineHeight: _lineHeight,
            viewLineCount: 1000,
            minimapWidth: 84,
            renderCharacters: true,
          );
          expect(text.minimapLineHeight, 2);
          expect(text.minimapLineCount, 200);
        },
      );

      test(
        'the proportional mapping scales rows, y and hit testing by 3px',
        () {
          final MinimapVerticalMapping blocks =
              MinimapVerticalMapping.resolve(
                lineHeight: _lineHeight,
                scrollTop: 0,
                viewportHeight: _viewportHeight,
                documentLineCount: 1000,
                renderCharacters: false,
                outerHeight: _minimapHeight,
                minimapWidth: 84,
                outerWidth: 800,
              );
          expect(blocks.rowHeight, 3);
          expect(blocks.scale, closeTo(3 / 20, 1e-12));
          expect(blocks.yForViewLine(1), closeTo(0, 1e-12));
          expect(blocks.yForViewLine(2), closeTo(3, 1e-12));
          expect(blocks.viewLineAtY(3), 2);
          expect(blocks.rowHeightForViewLine(7), closeTo(3, 1e-12));
          // paint ↔ hit stay inverses on the static (no view model) path,
          // which goes through `minimapLineAt`'s row height.
          for (final int line in <int>[1, 2, 50, 133]) {
            expect(blocks.viewLineAtY(blocks.yForViewLine(line)), line);
          }

          final MinimapVerticalMapping text =
              MinimapVerticalMapping.resolve(
                lineHeight: _lineHeight,
                scrollTop: 0,
                viewportHeight: _viewportHeight,
                documentLineCount: 1000,
                renderCharacters: true,
                outerHeight: _minimapHeight,
                minimapWidth: 84,
                outerWidth: 800,
              );
          // Text rows are unchanged: `baseCharHeight` 2.
          expect(text.rowHeight, 2);
          expect(text.scale, closeTo(0.1, 1e-12));
        },
      );

      test(
        'the proportional blocks painter draws 3px rows with the 2px block '
        'glyph (minimap.ts:2184-2186, minimapCharRenderer.ts:83-95)',
        () {
          final Document document = Document.create(_lines(100));
          addTearDown(document.dispose);
          final MinimapPainter painter = MinimapPainter(
            document: document,
            colors: SemiCodeTheme.vs.colors,
            width: 84,
            height: _minimapHeight,
            versionId: document.getVersionId(),
            scrollTop: 0,
            maxScrollTop: 1600, // 100 * 20 - 400
            contentHeight: 2000,
            viewportHeight: _viewportHeight,
            lineHeight: _lineHeight,
            renderCharacters: false,
          );
          final _RectRecorder recorder = _RectRecorder();
          painter.paint(recorder, const Size(84, _minimapHeight));

          final List<Rect> bars = _bars(recorder);
          expect(bars, hasLength(100), reason: 'one bar per window line');
          expect(bars.first.top, closeTo(0, 1e-9));
          // Row pitch = `minimapLineHeight` = 3px, not the legacy 2px.
          expect(bars[1].top - bars[0].top, closeTo(3, 1e-9));
          expect(bars[99].top, closeTo(99 * 3, 1e-9));
          // Block glyph height = `Constants.BASE_CHAR_HEIGHT * scale`
          // = 2 * 1, drawn at `dy + innerLinePadding` with
          // `innerLinePadding = floor((3 - 3) / 2) = 0`.
          expect(bars.first.height, closeTo(2, 1e-9));
        },
      );

      test(
        'fill/fit keeps the contained bar geometry byte-identical',
        () {
          // A `fit` that stays fit: 10 lines of 20px in a 400px editor with
          // `scrollBeyondLastLine` → `desiredRatio = 29 / 400`,
          // `containedLineCount = 137`, `ratio < 1`, and
          // `effectiveMinimapHeight = ceil(29 * 3) = 87 <= 400`, so the row
          // height stays `baseCharHeight * minimapScale = 3` and the window
          // draws the whole document from line 1.
          final MinimapVerticalMapping fit =
              MinimapVerticalMapping.resolve(
                lineHeight: _lineHeight,
                scrollTop: 0,
                viewportHeight: _viewportHeight,
                documentLineCount: 10,
                size: MinimapSize.fit,
                renderCharacters: false,
                outerHeight: _minimapHeight,
                minimapWidth: 84,
                outerWidth: 800,
              );
          expect(fit.isContained, isTrue);
          expect(fit.rowHeight, 3);
          // `withSliderTop` stays a no-op for contained windows
          // (`minimap.ts:377-395`), so the slider cannot move them.
          expect(identical(fit.withSliderTop(17), fit), isTrue);

          final Document document = Document.create(_lines(10));
          addTearDown(document.dispose);
          final MinimapPainter painter = MinimapPainter(
            document: document,
            colors: SemiCodeTheme.vs.colors,
            width: 84,
            height: _minimapHeight,
            versionId: document.getVersionId(),
            scrollTop: 0,
            maxScrollTop: 0,
            contentHeight: 200,
            viewportHeight: _viewportHeight,
            lineHeight: _lineHeight,
            renderCharacters: false,
            size: MinimapSize.fit,
          );
          final _RectRecorder recorder = _RectRecorder();
          painter.paint(recorder, const Size(84, _minimapHeight));

          final List<Rect> bars = _bars(recorder);
          expect(bars, hasLength(10));
          expect(bars.first.top, closeTo(0, 1e-9));
          expect(bars[1].top - bars[0].top, closeTo(3, 1e-9));
          // wave189: the contained bar takes the SAME upstream box as the
          // proportional one — `renderMinimapLineHeight = 3 * fontScale`
          // (`minimap.ts:2184-2186`) centres nothing here (row 3 == 3) and
          // `blockRenderChar` paints `BASE_CHAR_HEIGHT * scale` = 2px
          // (`minimapCharRenderer.ts:93-94`).
          expect(bars.first.height, closeTo(2, 1e-9));
        },
      );
    },
  );
}
