// Upstream-derived tests for `editor.revealHorizontalRightPadding` and the
// horizontal reveal box of `ViewLines` (VS Code 1.148.0 @ bfbf12b35b9):
//
//   * option: `src/vs/editor/common/config/editorOptions.ts:6794-6797`
//     `EditorIntOption(EditorOption.revealHorizontalRightPadding,
//     'revealHorizontalRightPadding', 15, 0, 1000)`; interface field `:165`.
//   * reveal maths: `src/vs/editor/browser/viewParts/viewLines/viewLines.ts`
//       - `HORIZONTAL_EXTRA_PX = 30` (`:101`, "no-one wants to type near the
//         edge of the viewport"),
//       - field `_revealHorizontalRightPadding` (`:112`, set from the option
//         at `:141` / `:201`),
//       - `_computeScrollLeftToReveal` (`:784-838`): box from
//         `_visibleRangesForLineRange`, then when `!minimalReveal`
//         `boxStartX = Math.max(0, boxStartX - HORIZONTAL_EXTRA_PX);
//         boxEndX += this._revealHorizontalRightPadding`, viewport end
//         `viewport.left + viewport.width - layoutInfo.verticalScrollbarWidth`
//         (`:787-791`), selection across lines returns null (`:805-807`),
//       - `_computeMinimumScrolling` (`:839-870`): fits → stay / `boxStart` /
//         `max(0, boxEnd - viewportLength)`; too wide → `boxStart`.
//   * multi-line reveal: `viewLines.ts:283-291` — a `range` across lines sets
//     `scrollLeft: 0` and requests no horizontal reveal; a selections request
//     returns null for a selection spanning lines (`:805-807`).
//   * diff editor: `src/vs/editor/browser/widget/diffEditor/components/
//     diffEditorEditors.ts:166-177` `_adjustOptionsForRightHandSide`
//     (`:174`): `result.revealHorizontalRightPadding =
//     EditorOptions.revealHorizontalRightPadding.defaultValue +
//     OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH` = `15 + 30 = 45`; the
//     original side (`_adjustOptionsForLeftHandSide`) keeps the option.
//
// Port deviations pinned here: the box x is the character-grid estimate
// `(column - 1) * charWidth` (no proportional-text shaping); `minimalReveal`
// is not modelled; the port's scroll extent clamps `scrollLeft` against
// `maxScrollLeft` (content width), exactly as `ViewLayout.setScrollPosition`
// validates the scroll position.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_overview_ruler.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 10,
  letterSpacing: 0,
);

const TextStyle _style = TextStyle(fontSize: 14, fontFamily: 'monospace');

Widget _host(Widget child, {double width = 400, double height = 120}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

String _longLine(int columns) => 'x' * columns;

void main() {
  group('option revealHorizontalRightPadding', () {
    test(
      'default is 15 and clamps to 0..1000 (editorOptions.ts:6794-6797)',
      () {
        expect(MonacoEditorOptions.defaults.revealHorizontalRightPadding, 15);
        expect(MonacoEditorOptions().revealHorizontalRightPadding, 15);
        expect(
          MonacoEditorOptions(revealHorizontalRightPadding: -5)
              .revealHorizontalRightPadding,
          0,
        );
        expect(
          MonacoEditorOptions(revealHorizontalRightPadding: 5000)
              .revealHorizontalRightPadding,
          1000,
        );
        expect(
          MonacoEditorOptions(revealHorizontalRightPadding: 45)
              .revealHorizontalRightPadding,
          45,
        );
      },
    );

    test('copyWith, optionValue and equality round-trip the field', () {
      final MonacoEditorOptions options = MonacoEditorOptions.defaults.copyWith(
        revealHorizontalRightPadding: 45,
      );
      expect(options.revealHorizontalRightPadding, 45);
      expect(options.optionValue('revealHorizontalRightPadding'), 45);
      expect(
        options,
        MonacoEditorOptions.defaults.copyWith(revealHorizontalRightPadding: 45),
      );
      expect(
        options.copyWith(revealHorizontalRightPadding: 15),
        MonacoEditorOptions.defaults,
      );
      // copyWith clamps like the constructor.
      expect(
        MonacoEditorOptions.defaults
            .copyWith(revealHorizontalRightPadding: 2000)
            .revealHorizontalRightPadding,
        1000,
      );
      expect(options.toString(), contains('revealHorizontalRightPadding: 45'));
      expect(
        options.hashCode,
        MonacoEditorOptions.defaults
            .copyWith(revealHorizontalRightPadding: 45)
            .hashCode,
      );
    });

    test('registry spec is implemented with range 0..1000', () {
      final MonacoOptionSpec spec =
          monacoOptionSpecByKey['revealHorizontalRightPadding']!;
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.defaultValue, 15);
      expect(spec.min, 0);
      expect(spec.max, 1000);
    });
  });

  group('computeScrollLeftToReveal (viewLines.ts:784-870)', () {
    test('box that fits and starts inside stays put', () {
      // Box 100..120 padded to 70..135; viewport 0..386 (400 - 14).
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 100,
          boxEndX: 120,
          verticalScrollbarWidth: 14,
        ),
        0,
      );
    });

    test('box left of the viewport scrolls to its padded start (max 0)', () {
      // boxStartX 50 -> padded 20; viewport starts at 100.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 100,
          viewportWidth: 400,
          boxStartX: 50,
          boxEndX: 70,
          verticalScrollbarWidth: 14,
        ),
        20,
      );
      // boxStartX 20 -> padded max(0, -10) = 0.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 100,
          viewportWidth: 400,
          boxStartX: 20,
          boxEndX: 40,
          verticalScrollbarWidth: 14,
        ),
        0,
      );
    });

    test(
      'box right of the viewport scrolls by boxEnd + padding - viewport',
      () {
        // boxEndX 400 + 15 = 415; viewport 0..(400 - 14) = 0..386 -> 415 - 386.
        expect(
          computeScrollLeftToReveal(
            scrollLeft: 0,
            viewportWidth: 400,
            boxStartX: 390,
            boxEndX: 400,
            verticalScrollbarWidth: 14,
          ),
          29,
        );
      },
    );

    test('verticalScrollbarWidth 0 (showScrollbars: false) widens the '
        'viewport end', () {
      // Same box: viewport end 400 -> 415 - 400 = 15 instead of 29.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 390,
          boxEndX: 400,
          verticalScrollbarWidth: 0,
        ),
        15,
      );
      // A box fitting exactly at the edge needs no scroll without the bar.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 300,
          boxEndX: 385,
          verticalScrollbarWidth: 0,
        ),
        0,
      );
    });

    test('box wider than the viewport reveals its padded start', () {
      // box 0..800 padded to 0..815, viewport length 386: boxLength > viewport.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 100,
          boxEndX: 900,
          verticalScrollbarWidth: 14,
        ),
        70,
      );
    });

    test('custom padding (0 and 45) changes the right edge', () {
      // boxEndX 400, viewport 0..386.
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 390,
          boxEndX: 400,
          verticalScrollbarWidth: 14,
          revealHorizontalRightPadding: 0,
        ),
        14,
      );
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 390,
          boxEndX: 400,
          verticalScrollbarWidth: 14,
          revealHorizontalRightPadding: 45,
        ),
        59,
      );
    });

    test('multi-line selection returns null (no horizontal reveal)', () {
      expect(
        computeScrollLeftToReveal(
          scrollLeft: 0,
          viewportWidth: 400,
          boxStartX: 0,
          boxEndX: 800,
          multiLine: true,
        ),
        isNull,
      );
    });
  });

  group('MonacoEditorView caret reveal', () {
    Future<({MonacoEditorController controller, EditorScrollState scroll})>
    mount(
      WidgetTester tester, {
      required String text,
      int revealHorizontalRightPadding = 15,
      bool showScrollbars = true,
    }) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          revealHorizontalRightPadding: revealHorizontalRightPadding,
          showScrollbars: showScrollbars,
        ),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: controller.model,
            controller: controller,
            metrics: _metrics,
            textStyle: _style,
            colors: EditorLayerPalettes.light,
            scrollState: scroll,
            showScrollbars: showScrollbars,
            revealHorizontalRightPadding: revealHorizontalRightPadding,
            focusable: false,
            keyboardEnabled: false,
          ),
          width: 400,
        ),
      );
      await tester.pump();
      return (controller: controller, scroll: scroll);
    }

    testWidgets('caret past the right edge scrolls so caret + padding fit', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll}) m =
          await mount(tester, text: _longLine(120));
      expect(m.scroll.viewportWidth, 400);
      m.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 60)),
      ]);
      await tester.pump();
      // Column 60: left = 59 * 10 = 590, right = 600, + 15 = 615;
      // viewport length = 400 - 14 = 386 -> 615 - 386 = 229.
      expect(m.scroll.scrollLeft, 229);
    });

    testWidgets('caret at the left edge scrolls to max(0, left - 30)', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll}) m =
          await mount(tester, text: _longLine(120));
      m.scroll.setScrollPosition(left: 600);
      await tester.pump();
      expect(m.scroll.scrollLeft, 600);
      // Column 40: left = 390 -> padded start 360.
      m.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 40)),
      ]);
      await tester.pump();
      expect(m.scroll.scrollLeft, 360);
      // Column 2: left = 10 -> padded max(0, -20) = 0.
      m.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      expect(m.scroll.scrollLeft, 0);
    });

    testWidgets('caret inside the viewport with padding does not scroll', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll}) m =
          await mount(tester, text: _longLine(120));
      m.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 37)),
      ]);
      await tester.pump();
      // Column 37: right = 370, + 15 = 385 <= 386 -> fits.
      expect(m.scroll.scrollLeft, 0);
    });

    testWidgets('showScrollbars: false still subtracts the vertical bar', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll}) m =
          await mount(tester, text: _longLine(120), showScrollbars: false);
      m.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 40)),
      ]);
      await tester.pump();
      // Upstream `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:789`)
      // subtracts `layoutInfo.verticalScrollbarWidth` =
      // `scrollbar.verticalScrollbarSize` (14) regardless of whether the bar is
      // drawn; `showScrollbars: false` only hides the port's overlay bars. So
      // column 40: right = 400, + 15 = 415; viewport end = 400 - 14 = 386 ->
      // 29, same as the default mount.
      expect(m.scroll.scrollLeft, 29);
    });
  });

  group('SemiCodeEditor revealPosition / revealRange (imperative API)', () {
    Future<
      ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
    >
    mount(
      WidgetTester tester, {
      String? text,
      int revealHorizontalRightPadding = 15,
      bool showScrollbars = true,
    }) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: text ?? _longLine(160),
        options: MonacoEditorOptions(
          revealHorizontalRightPadding: revealHorizontalRightPadding,
          showScrollbars: showScrollbars,
        ),
      );
      final EditorScrollState scroll = EditorScrollState();
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            handle: handle,
          ),
          width: 400,
          height: 200,
        ),
      );
      await tester.pump();
      return (controller: controller, scroll: scroll, handle: handle);
    }

    // `SemiCodeEditor` owns the gutter/minimap: the content viewport is
    // narrower than the host box, so the expected target is computed from the
    // measured viewport and character width.
    double expectedRight(
      double charWidth,
      int endColumn,
      double viewportWidth,
      double padding,
    ) => endColumn * charWidth + padding - (viewportWidth - 14);

    testWidgets('revealPosition scrolls so caret + padding fit', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester);
      final double charWidth = _measureCharWidth(m.scroll);
      final double viewport = m.scroll.viewportWidth;
      expect(viewport, greaterThan(0));
      m.handle.revealPosition(const Position(1, 60));
      await tester.pump();
      expect(
        m.scroll.scrollLeft,
        closeTo(expectedRight(charWidth, 60, viewport, 15), 0.5),
        reason: 'boxEnd + padding - (viewport - 14)',
      );
      expect(m.scroll.scrollLeft, greaterThan(0));
    });

    testWidgets('revealPosition at the left edge uses max(0, left - 30)', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester);
      final double charWidth = _measureCharWidth(m.scroll);
      m.scroll.setScrollPosition(left: 1000);
      await tester.pump();
      // Column 40: left = 39 * charWidth, padded start = max(0, left - 30).
      m.handle.revealPosition(const Position(1, 40));
      await tester.pump();
      expect(
        m.scroll.scrollLeft,
        closeTo(math.max(0, 39 * charWidth - 30), 0.5),
      );
      // Column 2: left = charWidth -> padded 0.
      m.handle.revealPosition(const Position(1, 2));
      await tester.pump();
      expect(m.scroll.scrollLeft, 0);
    });

    testWidgets('revealPosition inside the viewport does not scroll', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester);
      final double charWidth = _measureCharWidth(m.scroll);
      final double viewport = m.scroll.viewportWidth;
      // Column 5: right = 5 * charWidth + 15 must stay inside viewport - 14.
      expect(5 * charWidth + 15, lessThan(viewport - 14));
      m.handle.revealPosition(const Position(1, 5));
      await tester.pump();
      expect(m.scroll.scrollLeft, 0);
    });

    testWidgets('revealHorizontalRightPadding 0 and 45 change the target', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m0 = await mount(tester, revealHorizontalRightPadding: 0);
      final double viewport0 = m0.scroll.viewportWidth;
      final double charWidth0 = _measureCharWidth(m0.scroll);
      m0.handle.revealPosition(const Position(1, 60));
      await tester.pump();
      expect(
        m0.scroll.scrollLeft,
        closeTo(expectedRight(charWidth0, 60, viewport0, 0), 0.5),
      );

      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m45 = await mount(tester, revealHorizontalRightPadding: 45);
      final double viewport45 = m45.scroll.viewportWidth;
      final double charWidth45 = _measureCharWidth(m45.scroll);
      m45.handle.revealPosition(const Position(1, 60));
      await tester.pump();
      expect(
        m45.scroll.scrollLeft,
        closeTo(expectedRight(charWidth45, 60, viewport45, 45), 0.5),
      );
    });

    testWidgets('revealPosition with showScrollbars: false still subtracts '
        'the vertical bar', (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester, showScrollbars: false);
      // Upstream `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:789`)
      // subtracts `layoutInfo.verticalScrollbarWidth` =
      // `scrollbar.verticalScrollbarSize` (14) regardless of whether the bar is
      // drawn; the port's `showScrollbars: false` only hides its overlay bars.
      final double charWidth = _measureCharWidth(m.scroll);
      final double viewport = m.scroll.viewportWidth;
      m.handle.revealPosition(const Position(1, 60));
      await tester.pump();
      expect(
        m.scroll.scrollLeft,
        closeTo(60 * charWidth + 15 - (viewport - 14), 0.5),
      );
    });

    testWidgets('revealRange on one line reveals the range box', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester);
      final double charWidth = _measureCharWidth(m.scroll);
      // Range columns 2..30: padded box starts at
      // `max(0, (2 - 1) * charWidth - 30)` = 0.
      m.scroll.setScrollPosition(left: 1000);
      await tester.pump();
      m.handle.revealRange(Range(1, 2, 1, 30));
      await tester.pump();
      expect(
        m.scroll.scrollLeft,
        closeTo(math.max(0, 1 * charWidth - 30), 0.5),
      );
      // Range columns 50..60: the box is `left(50) .. left(60)` (the visible
      // range `[startColumn .. endColumn]`, `viewLines.ts:796-803`), padded to
      // `boxStart - 30`; the box (10 * charWidth ≈ 77px) is still narrower
      // than the viewport (264px), so it fits and the view scrolls only when
      // the left edge is off screen: reveal the start.
      // The first reveal ended at 0; a range far to the right whose padded
      // start is `left(50) - 30` scrolls there only if the current scroll
      // position is left of it.
      // `left(49)` = 49 * charWidth: the box's left edge is the start
      // column's character (this harness's 14px grid gives left(49) = 656).
      final double startX = 49 * charWidth;
      m.scroll.setScrollPosition(left: 1000);
      await tester.pump();
      m.handle.revealRange(Range(1, 50, 1, 60));
      await tester.pump();
      expect(m.scroll.scrollLeft, closeTo(math.max(0, startX - 30), 0.5));
    });

    testWidgets('multi-line range does not scroll horizontally', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester, text: '${_longLine(160)}\n${_longLine(160)}');
      m.scroll.setScrollPosition(left: 1000);
      await tester.pump();
      final double before = m.scroll.scrollLeft;
      m.handle.revealRange(Range(1, 50, 2, 60));
      await tester.pump();
      expect(m.scroll.scrollLeft, before);
    });

    testWidgets('revealHorizontal: false does not change scrollLeft', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        EditorScrollState scroll,
        SemiCodeEditorHandle handle,
      })
      m = await mount(tester);
      m.handle.revealPosition(const Position(1, 60), revealHorizontal: false);
      await tester.pump();
      expect(m.scroll.scrollLeft, 0);
    });
  });

  group('diff modified editor padding (diffEditorEditors.ts:174)', () {
    test('constant is defaultValue 15 + ENTIRE_DIFF_OVERVIEW_WIDTH 30', () {
      expect(DiffOverviewRuler.entireDiffOverviewWidth, 30);
      expect(DiffOverviewRuler.oneOverviewWidth, 15);
      expect(15 + DiffOverviewRuler.entireDiffOverviewWidth, 45);
    });

    testWidgets(
      'split diff: modified pane uses 45, original keeps the option',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: 'original line\n${_longLine(200)}',
              modifiedText: 'modified line\n${_longLine(200)}',
              useInlineViewWhenSpaceIsLimited: false,
              revealHorizontalRightPadding: 15,
            ),
            width: 1000,
            height: 400,
          ),
        );
        await tester.pump();
        await tester.pump();

        final Iterable<MonacoEditorView> views = tester
            .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
            .toList();
        expect(views.length, 2);
        // Split layout: first pane is the original (option 15), second is the
        // modified (`15 + ENTIRE_DIFF_OVERVIEW_WIDTH = 45`).
        expect(views.first.revealHorizontalRightPadding, 15);
        expect(views.last.revealHorizontalRightPadding, 45);
      },
    );

    testWidgets('split diff: the option does not reach the modified pane', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _longLine(120),
            modifiedText: '${_longLine(120)}\nchanged',
            useInlineViewWhenSpaceIsLimited: false,
            revealHorizontalRightPadding: 0,
          ),
          width: 1400,
          height: 400,
        ),
      );
      await tester.pump();
      await tester.pump();
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(views.first.revealHorizontalRightPadding, 0);
      expect(views.last.revealHorizontalRightPadding, 45);
    });

    testWidgets('inline unified pane uses the modified padding 45', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _longLine(120),
            modifiedText: '${_longLine(120)}\nchanged',
            renderSideBySide: false,
            revealHorizontalRightPadding: 7,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await tester.pump();
      await tester.pump();
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(views, hasLength(1));
      expect(views.single.revealHorizontalRightPadding, 45);
      // The unified `DiffEditorPane` carries the same padding.
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      expect(pane.revealHorizontalRightPadding, 45);
    });

    testWidgets('true-inline fallback DiffPane uses 45', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _longLine(120),
            modifiedText: '${_longLine(120)}\nchanged',
            renderSideBySide: false,
            useTrueInlineView: true,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await tester.pump();
      await tester.pump();
      final DiffPane pane = tester.widget<DiffPane>(find.byType(DiffPane));
      expect(pane.revealHorizontalRightPadding, 45);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      expect(view.revealHorizontalRightPadding, 45);
    });
  });
}

/// Char width implied by the scroll state's measured content width, using the
/// same content-width model as `MonacoEditorView` (`widestRow +
/// scrollBeyondLastColumn * charWidth + verticalScrollbarSize`, default
/// `scrollBeyondLastColumn = 4`). The SemiCodeEditor harness above uses a
/// 160-column single line; its content width is
/// `160 * charWidth + 4 * charWidth + scrollbar`.
double _measureCharWidth(EditorScrollState scroll, {double scrollbar = 14}) {
  const int scrollBeyondLastColumn = 4;
  return (scroll.contentWidth - scrollbar) / (160 + scrollBeyondLastColumn);
}
