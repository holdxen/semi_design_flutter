import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

Future<({EditorScrollState scroll, Offset origin})> _mountMinimap(
  WidgetTester tester, {
  double scrollTop = 1000,
  ViewZoneController? zones,
  double contentHeight = 20000,
}) async {
  final Document document = Document.create(
    List<String>.generate(1000, (int i) => 'line $i').join('\n'),
  );
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(document.dispose);
  addTearDown(scroll.dispose);
  scroll.applyMetrics(
    contentWidth: 500,
    contentHeight: contentHeight,
    viewportWidth: 500,
    viewportHeight: 200,
  );
  scroll.setScrollPosition(top: scrollTop);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: 200,
          child: EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            viewZoneController: zones,
          ),
        ),
      ),
    ),
  );
  return (
    scroll: scroll,
    origin: tester.getTopLeft(
      find.byKey(const ValueKey<String>('monaco-minimap')),
    ),
  );
}

void main() {
  test('minimap window follows the editor scroll offset', () {
    expect(minimapScrollOffset(10000, 20), 1000);
    expect(minimapLineAt(100, 10000, 20, 1000), 551);
  });

  testWidgets('clicking the minimap centers the clicked line', (
    WidgetTester tester,
  ) async {
    final (:scroll, :origin) = await _mountMinimap(tester, scrollTop: 10000);
    await tester.tapAt(
      origin + const Offset(40, 140),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    // The click maps through the slider-anchored window, exactly like
    // upstream `lineNumber = floor(offsetY / minimapLineHeight) +
    // renderedLayout.startLineNumber - topPaddingLineCount`
    // (`minimap.ts:1388-1396`): sliderTop = 10000 / 19800 * 180 = 90.909,
    // so the window top is 10000 - 909.09 = 9090.91 and y=140 is content
    // 10490.91 → line 525. Line 525 centered:
    // (525 - 1) * 20 - (200 - 20) / 2 = 10390.
    expect(scroll.scrollTop, 10390);
  });

  testWidgets('thumb drag tracks its grab point and can reach both limits', (
    WidgetTester tester,
  ) async {
    final (:scroll, :origin) = await _mountMinimap(tester);
    // The thumb is 20px high, with 180px of travel for 19800 editor pixels.
    final Offset start = origin + const Offset(40, 15);
    final TestGesture mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(scroll.scrollTop, 1000); // Holding the thumb is not a map click.
    await mouse.moveBy(const Offset(0, 1));
    expect(scroll.scrollTop, 1110); // No gesture slop.
    await tester.pump();
    await mouse.moveTo(start + const Offset(0, 300));
    expect(scroll.scrollTop, scroll.maxScrollTop);
    await tester.pump();
    await mouse.moveTo(start + const Offset(0, 250));
    expect(scroll.scrollTop, scroll.maxScrollTop); // Still beyond the track.
    await mouse.moveTo(start - const Offset(0, 20));
    expect(scroll.scrollTop, 0);
    await mouse.moveTo(start);
    expect(scroll.scrollTop, 1000);
    await mouse.up();
  });

  testWidgets('the proportional map background reveals once, not on drag', (
    WidgetTester tester,
  ) async {
    final (:scroll, :origin) = await _mountMinimap(tester);
    final Offset start = origin + const Offset(40, 100);
    final TestGesture mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    // Slider-anchored window (`minimap.ts:1388-1396`): sliderTop = 1000 /
    // 19800 * 180 = 9.09, window top = 1000 - 90.91 = 909.09, so y=100 is
    // content 1909.09 → line 96, centered at (96 - 1) * 20 - 90 = 1810.
    expect(scroll.scrollTop, 1810);
    await tester.pump();
    await mouse.moveBy(const Offset(0, 30));
    expect(scroll.scrollTop, 1810);
    await mouse.up();
    await tester.tapAt(
      start,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    expect(scroll.scrollTop, 1810);
  });

  testWidgets('a tall view zone does not pin the thumb to the bottom early', (
    WidgetTester tester,
  ) async {
    final ViewZoneController zones = ViewZoneController();
    addTearDown(zones.dispose);
    zones.setZones(<ViewZoneSpec>[
      ViewZoneSpec.beforeLine(2, id: 'tall-zone', heightInPx: 20000),
    ]);
    final (:scroll, :origin) = await _mountMinimap(
      tester,
      zones: zones,
      contentHeight: 40000,
      scrollTop: 19900,
    );
    // The slider geometry is upstream's (`minimap.ts:406-441`): the
    // viewport sits inside the zone, so `visibleRowRange` is 2..5
    // (`getLinesViewportData`, `linesLayout.ts:613-620`), the whitespace-gap
    // branch gives `sliderHeight = floor(4 * 2) = 8` and
    // `maxTop = min(200 - 8, (0 + 1000 + 9 - 10 - 1) * 2) = 192`
    // (`extraLinesAtTheBottom = 9` from `scrollBeyondLastLine`), so at
    // scrollTop 19900 = half of 39800 the RAW thumb would sit at
    // 19900 * 192 / 39800 = 96. The RETURNED thumb is upstream's
    // `sliderTopAligned` (`minimap.ts:488-493`): while the viewport is
    // inside the zone `viewportStartLineNumber` stays 2 and `partialLine`
    // clamps to 0 (`:482-487`), `startLineNumber = max(1, floor(2 - 96/2))
    // = 1` (`:456`), so the thumb marks the first line BELOW the zone at
    // y = (2 - 1 + 0 + 0) * 2 = 2 — the thumb does not travel while the
    // editor scrolls through a zone the minimap has no rows for. Grab it
    // there: half of its 192px track (96px of drag * 39800/192) still
    // reaches the bottom, i.e. the thumb is NOT pinned early.
    final TestGesture mouse = await tester.startGesture(
      origin + const Offset(40, 6),
      kind: PointerDeviceKind.mouse,
    );
    expect(scroll.scrollTop, 19900);
    await mouse.moveBy(const Offset(0, 96));
    expect(scroll.scrollTop, 39800);
    await mouse.up();
  });

  testWidgets('touch centers the slider under the finger', (
    WidgetTester tester,
  ) async {
    final (:scroll, :origin) = await _mountMinimap(tester);
    final TestGesture touch = await tester.startGesture(
      origin + const Offset(40, 100),
    );
    expect(scroll.scrollTop, 9900);
    await tester.pump();
    await touch.moveBy(const Offset(0, 20));
    expect(scroll.scrollTop, 12100);
    await touch.cancel();
    final TestGesture next = await tester.startGesture(
      origin + const Offset(40, 10),
    );
    expect(scroll.scrollTop, 0);
    await next.up();
  });

  testWidgets(
    'Windows drag snaps back outside the minimap and resumes on return',
    (WidgetTester tester) async {
      final (:scroll, :origin) = await _mountMinimap(tester);
      final Offset start = origin + const Offset(40, 15);
      final TestGesture mouse = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(start + const Offset(0, 10));
      expect(scroll.scrollTop, 2100);
      await mouse.moveTo(start + const Offset(200, 15));
      expect(scroll.scrollTop, 1000);
      await mouse.moveTo(start + const Offset(0, 20));
      expect(scroll.scrollTop, 3200);
      await mouse.up();
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.windows,
    }),
  );
}
