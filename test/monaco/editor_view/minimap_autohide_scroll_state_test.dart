// Standalone `EditorMinimap` state → `Opacity` / painter synchronisation
// (wave148; MON-F-59 residual from wave147).
//
// Regression: `_onScrollChanged` flipped `_autohideScrollActive` (and
// `_sliderScrolling`) without `setState`. The inner `ListenableBuilder`
// repainted the canvas from the live state, but the whole-map `Opacity` is
// computed in `State.build`, so a standalone `EditorMinimap` stayed
// transparent (`opacity: 0`) for the entire 500ms `.active` window after a
// scroll. The `SemiCodeEditor` host happened to mask it with an outer
// `ListenableBuilder(listenable: _scroll)`. These tests mount a standalone
// `EditorMinimap` (no host workaround) and pin the full scroll / hover /
// pointer / showSlider state machine.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `minimap.ts:1302-1303,1355-1356` — `_isMouseOverMinimap`,
//     `_hideDelayedScheduler` and `_hideSliderAfterScrollScheduler` (500ms);
//   * `minimap.ts:1358-1363` — `MOUSE_OVER` / `MOUSE_LEAVE` set
//     `_isMouseOverMinimap`;
//   * `minimap.ts:1437-1450` — `_hideSoon` / `_hideImmediatelyIfMouseIsOutside`:
//     after 500ms drop `.active` unless the pointer is over the minimap; if it
//     is, re-check 500ms later;
//   * `minimap.ts:1510-1528` — `minimap-autohide-mouseover` /
//     `minimap-autohide-scroll` classes;
//   * `minimap.ts:1608-1621` — `onScrollChanged` toggles `.active`
//     (`autohide: scroll`; scrollTop or scrollHeight change) and
//     `.slider-scrolling` (`showSlider: mouseover`; scrollTop change);
//   * `minimap.css:8-19,38-55` — `.slider-mouseover` / `.slider-scrolling` /
//     `.minimap-slider.active`; `.minimap-autohide-scroll` is `opacity: 0` until
//     `.active` (or hover for `-mouseover`), with `pointer-events: none` while
//     hidden and `pointer-events: auto` while `.active`.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

/// The whole-map `Opacity` `EditorMinimap` adds for `autohide: mouseover` /
/// `scroll` (upstream sets `opacity` on the whole minimap node); null when
/// `autohide: none` (no wrapper).
Opacity? _minimapOpacity(WidgetTester tester) {
  final Finder finder = find.descendant(
    of: find.byType(EditorMinimap),
    matching: find.byType(Opacity),
  );
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Opacity>(finder.first);
}

class _RectRecorder implements Canvas {
  final List<Rect> rects = <Rect>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// All rects the painter draws at its own size (nothing when the whole map is
/// hidden: `paint` returns early on `!isMinimapVisible`).
List<Rect> _paintedRects(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, Size(painter.width, painter.height));
  return recorder.rects;
}

/// Slider rects: full minimap width and shorter than the box (a background
/// fill would be the full box height).
List<Rect> _sliderRects(MinimapPainter painter) => <Rect>[
  for (final Rect r in _paintedRects(painter))
    if (r.left == 0 && r.width == painter.width && r.height < painter.height) r,
];

/// Solid-bar map tops (rects painted at x=8, upstream `MINIMAP_GUTTER_WIDTH`
/// `minimap.ts:2353`, by the Blocks stand-in).
List<double> _barTops(MinimapPainter painter) => <double>[
  for (final Rect r in _paintedRects(painter))
    if (r.left == 8) r.top,
];

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

Future<void> _pumpMinimap(
  WidgetTester tester, {
  required Document document,
  required EditorScrollState scroll,
  MinimapAutohide autohide = MinimapAutohide.none,
  MinimapShowSlider showSlider = MinimapShowSlider.mouseover,
  double width = 84,
  double height = 200,
  double boxWidth = 84,
}) async {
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
            lineHeight: 20,
            showSlider: showSlider,
            autohide: autohide,
            renderCharacters: false,
          ),
        ),
      ),
    ),
  );
}

Future<({Document document, EditorScrollState scroll, Offset origin})> _mount(
  WidgetTester tester, {
  MinimapAutohide autohide = MinimapAutohide.none,
  MinimapShowSlider showSlider = MinimapShowSlider.mouseover,
  int lineCount = 1000,
  double contentHeight = 20000,
  double scrollTop = 1000,
}) async {
  final Document document = Document.create(_lines(lineCount));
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
  await _pumpMinimap(
    tester,
    document: document,
    scroll: scroll,
    autohide: autohide,
    showSlider: showSlider,
  );
  return (
    document: document,
    scroll: scroll,
    origin: tester.getTopLeft(find.byKey(_minimapKey)),
  );
}

/// Moves a mouse pointer in from outside the minimap; removing it is registered
/// as a tear-down (the tree is disposed before the pointer is removed).
Future<TestGesture> _hover(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: const Offset(700, 500));
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

/// Disposes the tree so pending 500ms hide timers are cancelled.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  group('autohide: scroll — standalone Opacity follows the scroll state', () {
    testWidgets(
      'scroll turns the whole-map Opacity 1; the 500ms grace turns it back 0',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
        );
        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);

        // Hidden at rest: `opacity: 0`, the painter paints nothing and the
        // slider is hidden with the map.
        MinimapPainter painter = _painter(tester);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(painter.autohide, MinimapAutohide.scroll);
        expect(painter.autohideScrollActive, isFalse);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_paintedRects(painter), isEmpty);

        // A scroll activates `.active` for 500ms. The Opacity must flip on the
        // same frame (before wave148 it stayed 0 while the painter updated).
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isTrue);
        expect(painter.isMinimapVisible, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_barTops(painter), isNotEmpty);
        // default `showSlider: mouseover`: `.slider-scrolling` shows the slider
        // for the same 500ms window, even without hover.
        expect(painter.pointerOver, isFalse);
        expect(painter.sliderScrolling, isTrue);
        expect(painter.isSliderVisible, isTrue);
        expect(_sliderRects(painter), isNotEmpty);

        // 499ms later still inside the grace period.
        await tester.pump(const Duration(milliseconds: 499));
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_barTops(_painter(tester)), isNotEmpty);

        // The 500ms `_hideDelayedScheduler` (and the slider's own timer) drop
        // the classes: whole-map Opacity back to 0, painter hidden again.
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isFalse);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.sliderScrolling, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_paintedRects(painter), isEmpty);

        await _unmount(tester);
      },
    );

    testWidgets(
      'a scrollHeight change activates; a second scroll restarts the grace',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
        );
        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        expect(_minimapOpacity(tester)!.opacity, 0);

        // `e.scrollHeightChanged` alone activates (`minimap.ts:1613`): grow
        // the content without moving `scrollTop`.
        scroll.applyMetrics(
          contentWidth: 500,
          contentHeight: 22000,
          viewportWidth: 500,
          viewportHeight: 200,
        );
        scroll.notifyAfterClamp();
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // 300ms in, another scroll reschedules `_hideSoon`.
        await tester.pump(const Duration(milliseconds: 300));
        expect(_minimapOpacity(tester)!.opacity, 1);
        scroll.setScrollPosition(top: 3000);
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // 600ms after the content-height change, 300ms after the second scroll:
        // still active because the timer was restarted.
        await tester.pump(const Duration(milliseconds: 300));
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_barTops(_painter(tester)), isNotEmpty);

        // 500ms after the second scroll: hidden again, Opacity 0.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_paintedRects(_painter(tester)), isEmpty);

        await _unmount(tester);
      },
    );

    testWidgets(
      'hover keeps the map visible past the grace and re-checks every 500ms',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
        );
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        expect(_minimapOpacity(tester)!.opacity, 1);

        // Enter the active minimap: `_isMouseOverMinimap` becomes true.
        final TestGesture mouse = await _hover(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        expect(_painter(tester).pointerOver, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // First 500ms check: pointer is over → `_hideSoon` re-checks later.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // Second 500ms check: still over the minimap → still visible.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_barTops(_painter(tester)), isNotEmpty);

        // Leaving starts a fresh 500ms grace from the exit.
        await mouse.moveTo(const Offset(700, 500));
        await tester.pump();
        expect(_painter(tester).pointerOver, isFalse);
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        await tester.pump(const Duration(milliseconds: 499));
        expect(_minimapOpacity(tester)!.opacity, 1);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_painter(tester).isMinimapVisible, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_paintedRects(_painter(tester)), isEmpty);

        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        await _unmount(tester);
      },
    );

    testWidgets(
      'while hidden, hover and pointer input are ignored; hover works again '
      'once a scroll activates the map',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
        );
        // pointer-events: none while hidden: entering does not set
        // `_isMouseOverMinimap` or reveal the map.
        final TestGesture mouse = await _hover(
          tester,
          origin + const Offset(40, 100),
        );
        await tester.pump();
        expect(_painter(tester).pointerOver, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_paintedRects(_painter(tester)), isEmpty);

        // Neither a press nor a click reveals/scrolls the hidden map.
        final double before = scroll.scrollTop;
        await mouse.down(origin + const Offset(40, 100));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(scroll.scrollTop, before);
        expect(_painter(tester).pointerOver, isFalse);
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);

        // Leave, then scroll: the map activates with the pointer outside.
        await mouse.moveTo(const Offset(700, 500));
        await tester.pump();
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        expect(_painter(tester).pointerOver, isFalse);
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_barTops(_painter(tester)), isNotEmpty);

        // Once active the map accepts hover again: `_isMouseOverMinimap`.
        await mouse.moveTo(origin + const Offset(40, 100));
        await tester.pump();
        expect(_painter(tester).pointerOver, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // A background click in proportional mode reveals a line (the same
        // click was ignored above while hidden).
        final double activeBefore = scroll.scrollTop;
        await mouse.down(origin + const Offset(40, 100));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(scroll.scrollTop, isNot(activeBefore));
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        expect(document.getLineCount(), 1000);
        await _unmount(tester);
      },
    );
  });

  group('showSlider standalone visibility (no host rebuild helper)', () {
    testWidgets(
      'mouseover: hover shows the slider; a scroll shows it for 500ms and a '
      'second scroll restarts the slider grace',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(tester);
        // `autohide: none` → no whole-map Opacity wrapper; map always painted.
        expect(_minimapOpacity(tester), isNull);
        MinimapPainter painter = _painter(tester);
        expect(painter.autohide, MinimapAutohide.none);
        expect(painter.isMinimapVisible, isTrue);
        expect(_barTops(painter), isNotEmpty);
        expect(painter.showSlider, MinimapShowSlider.mouseover);
        expect(painter.pointerOver, isFalse);
        expect(painter.sliderScrolling, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_sliderRects(painter), isEmpty);

        // `:hover` → slider visible.
        final TestGesture mouse = await _hover(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        painter = _painter(tester);
        expect(painter.pointerOver, isTrue);
        expect(painter.isSliderVisible, isTrue);
        expect(_sliderRects(painter), isNotEmpty);

        // Leaving hides it again (no scroll yet).
        await mouse.moveTo(const Offset(700, 500));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.pointerOver, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_sliderRects(painter), isEmpty);

        // `.slider-scrolling`: scroll shows the slider for 500ms, pointer out.
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        painter = _painter(tester);
        expect(painter.pointerOver, isFalse);
        expect(painter.sliderScrolling, isTrue);
        expect(painter.isSliderVisible, isTrue);
        expect(_sliderRects(painter), isNotEmpty);

        await tester.pump(const Duration(milliseconds: 499));
        expect(_painter(tester).isSliderVisible, isTrue);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.sliderScrolling, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_sliderRects(painter), isEmpty);

        // A scroll at +300ms restarts the 500ms `_hideSliderAfterScrollScheduler`.
        scroll.setScrollPosition(top: 2200);
        await tester.pump();
        expect(_painter(tester).isSliderVisible, isTrue);
        await tester.pump(const Duration(milliseconds: 300));
        scroll.setScrollPosition(top: 2500);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(_painter(tester).sliderScrolling, isTrue);
        expect(_painter(tester).isSliderVisible, isTrue);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(_painter(tester).sliderScrolling, isFalse);
        expect(_painter(tester).isSliderVisible, isFalse);

        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        await _unmount(tester);
      },
    );

    testWidgets(
      'always + autohide: scroll: the slider is painted only while the map '
      'is visible',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
          showSlider: MinimapShowSlider.always,
        );
        // `slider-always` only shows the slider while the minimap itself is
        // visible (`isSliderVisible = isMinimapVisible && ...`).
        MinimapPainter painter = _painter(tester);
        expect(painter.showSlider, MinimapShowSlider.always);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_paintedRects(painter), isEmpty);
        expect(_minimapOpacity(tester)!.opacity, 0);

        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(painter.isMinimapVisible, isTrue);
        expect(painter.isSliderVisible, isTrue);
        expect(_sliderRects(painter), isNotEmpty);
        // `showSlider: always` does not track `.slider-scrolling`.
        expect(painter.sliderScrolling, isFalse);

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isFalse);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_paintedRects(painter), isEmpty);

        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        await _unmount(tester);
      },
    );
  });

  group('autohide: mouseover & live option updates', () {
    testWidgets(
      'mouseover: hover drives the whole-map Opacity; scroll does not '
      'activate it',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.mouseover,
        );
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_painter(tester).isMinimapVisible, isFalse);
        expect(_paintedRects(_painter(tester)), isEmpty);

        final TestGesture mouse = await _hover(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        MinimapPainter painter = _painter(tester);
        expect(painter.pointerOver, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(painter.isMinimapVisible, isTrue);
        expect(_barTops(painter), isNotEmpty);

        await mouse.moveTo(const Offset(700, 500));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.pointerOver, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(painter.isMinimapVisible, isFalse);
        expect(_paintedRects(painter), isEmpty);

        // `autohide: mouseover` is hover-only: a scroll does not activate it
        // (`onScrollChanged` only toggles `.active` for `autohide: scroll`).
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isFalse);
        expect(painter.isMinimapVisible, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);

        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        await _unmount(tester);
      },
    );

    testWidgets(
      'switching showSlider / autohide clears the scroll visibility state and '
      'does not leak `.active` into a later scroll mode',
      (WidgetTester tester) async {
        final (:document, :scroll, :origin) = await _mount(
          tester,
          autohide: MinimapAutohide.scroll,
        );
        scroll.setScrollPosition(top: 2000);
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_painter(tester).sliderScrolling, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // mouseover → always clears `.slider-scrolling` (and its timer) while
        // the map stays `.active`.
        await _pumpMinimap(
          tester,
          document: document,
          scroll: scroll,
          autohide: MinimapAutohide.scroll,
          showSlider: MinimapShowSlider.always,
        );
        await tester.pump();
        MinimapPainter painter = _painter(tester);
        expect(painter.showSlider, MinimapShowSlider.always);
        expect(painter.sliderScrolling, isFalse);
        expect(painter.isSliderVisible, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);

        // The map's own 500ms timer still hides it.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.autohideScrollActive, isFalse);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_minimapOpacity(tester)!.opacity, 0);

        // scroll → none clears `.active` and cancels pending timers; no
        // Opacity wrapper remains and the map is always painted.
        await _pumpMinimap(
          tester,
          document: document,
          scroll: scroll,
          autohide: MinimapAutohide.none,
        );
        await tester.pump();
        expect(_minimapOpacity(tester), isNull);
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_barTops(_painter(tester)), isNotEmpty);

        // Back to scroll with no new scroll: starts hidden (the old `.active`
        // must have been cleared by the option change), not visible.
        await _pumpMinimap(
          tester,
          document: document,
          scroll: scroll,
          autohide: MinimapAutohide.scroll,
        );
        await tester.pump();
        expect(_minimapOpacity(tester)!.opacity, 0);
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_painter(tester).isMinimapVisible, isFalse);
        expect(_paintedRects(_painter(tester)), isEmpty);

        // And a fresh scroll activates it again (Opacity follows).
        scroll.setScrollPosition(top: 2500);
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_minimapOpacity(tester)!.opacity, 1);
        expect(_painter(tester).sliderScrolling, isTrue);
        expect(_painter(tester).isSliderVisible, isTrue);

        expect(document.getLineCount(), 1000);
        expect(origin.dx, 0);
        await _unmount(tester);
      },
    );
  });
}
