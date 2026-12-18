import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

// Regression: the header of a narrow column used to render blank.
//
// `computeHeaderLayout` gives the title `width - cellHorizontalPadding` of
// room. Two ways that went wrong in this port:
//   1. `maxWidth` was clamped to 1px, which cannot fit even the `…` ellipsis,
//      so `TextPainter` painted nothing.
//   2. An ellipsis was requested for boxes that could hold it but not a glyph
//      alongside it, again painting nothing.
//
// Upstream glide-data-grid calls `ctx.fillText` and lets the canvas clip
// (`data-grid-render.header.ts:396`), so the leading glyphs always show.

/// Columns whose headers must keep painting something, narrowest last.
const _widths = <double>[120, 44, 30, 20, 12, 6];

/// x positions with header ink for a single-column grid [width] wide.
Future<Set<int>> _headerInk(WidgetTester tester, double width) async {
  tester.view.physicalSize = const Size(200, 100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: 200,
          height: 100,
          child: SemiDataEditor(
            props: SemiDataEditorProps(
              theme: SemiDataGridTheme.light(),
              rowMarkers: null,
              headerHeight: 32,
              rowHeight: const SemiRowHeight.fixed(32),
              rows: 2,
              columns: <SemiGridColumn>[
                SemiGridColumn(title: '修订', width: width),
              ],
              getCellContent: (_, [_]) =>
                  const SemiTextCell(data: '', displayData: ''),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final image = (await tester.runAsync(() => boundary.toImage(pixelRatio: 1)))!;
  final data = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final bytes = data.buffer.asUint8List();

  final xs = <int>{};
  for (var px = 0; px < width.round(); px++) {
    for (var py = 4; py < 28; py++) {
      final i = (py * image.width + px) * 4;
      final lum = (bytes[i] + bytes[i + 1] + bytes[i + 2]) / 3;
      // 表头底色约 247；文字明显更深。
      if (247 - lum > 25) xs.add(px);
    }
  }
  return xs;
}

void main() {
  for (final w in _widths) {
    testWidgets('列宽 $w 的表头不会整块空白', (tester) async {
      final ink = await _headerInk(tester, w);
      expect(ink, isNotEmpty, reason: '列宽 $w 的表头什么都没画');
    });
  }

  testWidgets('列宽变窄时表头按上游语义被裁掉，而不是整体消失', (tester) async {
    final wide = await _headerInk(tester, 120);
    final narrow = await _headerInk(tester, 12);
    // 宽列完整画出标题（起始于左侧 padding）。
    expect(wide.reduce((a, b) => a < b ? a : b), greaterThanOrEqualTo(8));
    // 窄列仍保留前几个像素的字形，而不是空白。
    expect(narrow, isNotEmpty);
    expect(narrow.length, lessThan(wide.length));
  });
}
