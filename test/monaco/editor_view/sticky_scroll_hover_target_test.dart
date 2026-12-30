// Upstream-derived tests for the two sticky-scroll interaction residuals of
// MON-F-55 (wave183): the hover-background box and the retained `_mouseTarget`.
//
// Upstream references:
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScroll.css:70-73` —
//    `.sticky-line-content:hover { background-color:
//    var(--vscode-editorStickyScrollHover-background); cursor: pointer; }`.
//    The hover box is the `.sticky-line-content` span only: the rendered line
//    (`stickyScrollWidget.ts:487-495`), width
//    `--vscode-editorStickyScroll-scrollableWidth` (`stickyScroll.css:59-63`,
//    set to `getScrollWidth() - verticalScrollbarWidth` in
//    `stickyScrollWidget.ts:192`) and `top` only (`stickyScrollWidget.ts:315-331`),
//    i.e. the content area right of the `.sticky-line-number` strip
//    (`stickyScroll.css:16-19`, width `layoutInfo.contentLeft` =
//    glyph margin + line numbers + line decorations,
//    `stickyScrollWidget.ts:503-504`, `editorOptions.ts:3066-3069`). Neither the
//    list row nor the line-number strip carries a hover background upstream.
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts` —
//    `_mouseTarget` (`:77`) is written by exactly one place, the window
//    `MOUSE_MOVE` listener (`:323-328`: "Only remember targets inside the
//    widget", stored when the event target is inside the widget root, `null`
//    otherwise), and read by exactly one place, `_onMouseMoveOrKeyDown`
//    (`:421-436`, called from `MOUSE_MOVE` `:327` and `KEY_DOWN` `:329-331`),
//    which resolves `getLineIndexFromChildDomNode(_mouseTarget)`
//    (`stickyScrollWidget.ts:392-395`) into `_showEndForLine`. Nothing else
//    clears it: `KEY_UP` (`:332-336`), a scroll-top change, a candidate-model
//    change and the relative-line-number cursor change clear `_showEndForLine`
//    only, and the controller installs no `mouseleave` listener — an exit that
//    carries no pointer movement (the widget rebuilt/moved under a stationary
//    pointer, the pointer being removed, an overlay covering the widget) leaves
//    the retained target in place.
//
// The port's `MouseRegion` enter/hover/exit callbacks fire for those
// movement-free exits too, so a hover-only state loses the target upstream
// still resolves. These tests pin the retained-target semantics and the
// content-box hover geometry; `sticky_scroll_preview_test.dart` keeps pinning
// the `_showEndForLine` resets themselves.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

/// 500x240 host; [overlay] paints an opaque barrier over the editor so a
/// pointer resting on a sticky row loses the row without any pointer movement
/// (the DOM equivalent of an overlay widget appearing above the sticky scroll
/// widget while no `mousemove` fires).
Widget _host(
  Widget child, {
  bool overlay = false,
  double width = 500,
  double height = 240,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: <Widget>[
            child,
            if (overlay)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) {},
                  child: const ColoredBox(color: Color(0x66000000)),
                ),
              ),
          ],
        ),
      ),
    ),
  ),
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');

ValueKey<String> _stickyRowBackgroundKey(int line) =>
    ValueKey<String>('monaco-sticky-line-bg-$line');

ValueKey<String> _stickyRowTextKey(int line) =>
    ValueKey<String>('monaco-sticky-line-text-$line');

Finder _stickyRow(int line) => find.byKey(_stickyRowKey(line));

/// Text inside the row whose identity key is the scope start line [rowLine].
Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

/// 9 lines with two nested scopes:
/// root (1..8 fold) > child (2..7 fold) > body lines 3..7 > `  end` > `end`.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const List<FoldingRegion> _nestedFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 8),
  FoldingRegion(startLine: 2, endLine: 7),
];

class _Harness {
  _Harness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  String text = _nestedText,
  List<FoldingRegion> folds = _nestedFolds,
  MonacoEditorOptions? options,
  bool overlay = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(scroll.dispose);
  controller.options = options ?? MonacoEditorOptions(stickyScroll: true);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: folds,
      ),
      overlay: overlay,
    ),
  );
  await tester.pump();
  return _Harness(controller, scroll);
}

/// Rebuilds the host with the opaque barrier [overlay] without changing the
/// element path of the editor (the `Stack` is always present), so the sticky
/// rows keep their state and only the hit path changes.
Future<void> _setOverlay(
  WidgetTester tester,
  _Harness harness,
  bool overlay,
) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: harness.controller,
        scrollState: harness.scroll,
        foldingRegions: _nestedFolds,
      ),
      overlay: overlay,
    ),
  );
  await tester.pump();
}

/// Scrolls to 97 (inside a row for every expected test line height), reads the
/// sticky row height, then scrolls to `4.5 * lineHeight`: line 5 at the top,
/// both nested rows sticky and no `lastLineRelativePosition` clipping.
Future<double> _scrollToCleanStack(
  WidgetTester tester,
  EditorScrollState scroll,
) async {
  scroll.setScrollPosition(top: 97);
  await tester.pump();
  final double lineHeight = tester.getSize(_stickyRow(1)).height;
  scroll.setScrollPosition(top: 4.5 * lineHeight);
  await tester.pump();
  return lineHeight;
}

Future<TestGesture> _hoverAt(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  addTearDown(mouse.removePointer);
  await mouse.addPointer();
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('the hover background covers the line-content box, not the '
      'whole sticky row', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester);
    await _scrollToCleanStack(tester, harness.scroll);
    expect(_stickyRow(2), findsOneWidget);

    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );

    final Rect row = tester.getRect(_stickyRow(2));
    final Rect paint = tester.getRect(find.byKey(_stickyRowBackgroundKey(2)));
    final Rect content = tester.getRect(find.byKey(_stickyRowTextKey(2)));
    // Upstream `.sticky-line-content:hover` (`stickyScroll.css:70-73`) paints
    // the content span only: it starts where the line text starts (right of
    // the `.sticky-line-number` strip, width `layoutInfo.contentLeft`) and is
    // as wide as the widget's scrollable width — never over the line-number /
    // glyph-margin strip.
    expect(
      paint.left,
      greaterThan(row.left),
      reason: 'the gutter strip has no hover background upstream',
    );
    expect(paint.left, closeTo(content.left, 0.01));
    expect(paint.right, closeTo(row.right, 0.01));
    expect(paint.top, closeTo(row.top, 0.01));
    expect(paint.height, closeTo(row.height, 0.01));
    // The colour itself is unchanged: `editorStickyScrollHover.background`.
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNotNull,
    );
    // Leaving the row drops the background (`:hover` no longer matches).
    await mouse.moveTo(const Offset(900, 900));
    await tester.pump();
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with lineNumbers: off the hover background still starts after '
      'the decoration column', (WidgetTester tester) async {
    final _Harness harness = await _mount(
      tester,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.off,
      ),
    );
    await _scrollToCleanStack(tester, harness.scroll);
    expect(_stickyRow(2), findsOneWidget);

    await _hoverAt(tester, tester.getCenter(_stickyRow(2)));

    final Rect row = tester.getRect(_stickyRow(2));
    final Rect paint = tester.getRect(find.byKey(_stickyRowBackgroundKey(2)));
    final Rect content = tester.getRect(find.byKey(_stickyRowTextKey(2)));
    // With `lineNumbers: 'off'` upstream still renders the `.sticky-line-number`
    // span (empty inner text, `stickyScrollWidget.ts:497-515`) with width
    // `layoutInfo.contentLeft` = glyph margin + `lineDecorationsWidth`, so the
    // content box — and the hover background — starts after that column.
    expect(paint.left, greaterThan(row.left));
    expect(paint.left, closeTo(content.left, 0.01));
    expect(paint.right, closeTo(row.right, 0.01));
    expect(paint.top, closeTo(row.top, 0.01));
    expect(paint.height, closeTo(row.height, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing the pointer keeps the last sticky target and still '
      'resolves the Shift preview; KEY_UP clears only the preview', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(tester);
    final double lineHeight = await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    // `_mouseTarget` = the row the last pointer movement resolved.
    await mouse.removePointer();
    await tester.pump();

    // Upstream has no `mouseleave` listener: removing the pointing device is
    // not a `MOUSE_MOVE`, so `_mouseTarget` survives and `_onMouseMoveOrKeyDown`
    // still resolves it from KEY_DOWN (`stickyScrollController.ts:329-331,425-436`).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);
    expect(_rowText(2, '2'), findsNothing);

    // `KEY_UP` clears `_showEndForLine` only (`:332-336`), never `_mouseTarget`.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // ... so the next KEY_DOWN re-derives the preview from the retained target
    // without any pointer movement.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    // Scrolling back restores the full stack (the preview must not change it).
    expect(harness.scroll.scrollTop, closeTo(4.5 * lineHeight, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an overlay covering the sticky widget without a pointer move '
      'keeps the retained target', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester);
    await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    addTearDown(mouse.removePointer);

    // A widget appearing above the sticky scroll widget takes the row out of
    // the hit path (the port fires `MouseRegion.onExit`) while upstream sees
    // no `mousemove` at all and keeps `_mouseTarget`.
    await _setOverlay(tester, harness, true);
    expect(_rowText(2, '2'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // The preview itself still follows the upstream resets: KEY_UP clears it.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scroll-top and candidate-model changes clear the preview but '
      'not the retained target', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester);
    final double lineHeight = await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    await mouse.removePointer();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);

    // A scroll-top change clears `_showEndForLine`
    // (`stickyScrollController.ts:466-472`) ...
    harness.scroll.setScrollPosition(top: 3.5 * lineHeight);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_rowText(1, '1'), findsOneWidget);

    // ... but not `_mouseTarget`: KEY_DOWN re-derives the preview from it.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // A candidate-model change clears `_showEndForLine` as well
    // (`StickyLineCandidateProvider.onDidChangeStickyScroll`).
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: harness.controller,
          scrollState: harness.scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 8),
            FoldingRegion(startLine: 2, endLine: 6),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the retained target follows the last pointer movement across '
      'rows', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester);
    await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    // Moving within the widget re-resolves `_mouseTarget` to the row under the
    // pointer (`stickyScrollController.ts:326`).
    await mouse.moveTo(tester.getCenter(_stickyRow(1)));
    await tester.pump();
    await mouse.removePointer();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // Row 1's scope ends at line 8 -> `end + 1` = 9 (`end`), not row 2's 8.
    expect(_rowText(1, '9'), findsOneWidget);
    expect(_rowText(1, 'end'), findsOneWidget);
    expect(_rowText(1, '1'), findsNothing);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pointer on the line-number strip paints nothing but still '
      'retains the row as the `_mouseTarget`', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester);
    await _scrollToCleanStack(tester, harness.scroll);
    expect(_stickyRow(2), findsOneWidget);

    final Rect row = tester.getRect(_stickyRow(2));
    final Rect paint = tester.getRect(find.byKey(_stickyRowBackgroundKey(2)));

    // Over the content box the hover background paints
    // (`.sticky-line-content:hover`, `stickyScroll.css:70-73`).
    final TestGesture mouse = await _hoverAt(
      tester,
      Offset(paint.left + 4, row.center.dy),
    );
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNotNull,
    );

    // Left of `layoutInfo.contentLeft` the pointer is over the
    // `.sticky-line-number` strip (`stickyScroll.css:16-19`), which carries no
    // `:hover` rule upstream — nothing paints there, so nothing paints here.
    await mouse.moveTo(Offset(paint.left - 4, row.center.dy));
    await tester.pump();
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNull,
      reason: 'the gutter strip has no hover background upstream',
    );

    // Retention is widget-wide, not content-only: upstream `_mouseTarget` stores
    // any target inside the widget root (`stickyScrollController.ts:326`) and
    // both row spans carry `STICKY_INDEX_ATTR` (`stickyScrollWidget.ts:481,499`),
    // so a strip hover still resolves the row for the KEY_DOWN preview — with
    // no pointer movement, exactly like a content hover.
    await mouse.removePointer();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);
    expect(_rowText(2, '2'), findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with lineNumbers: off a pointer left of the decoration column '
      'paints nothing', (WidgetTester tester) async {
    final _Harness harness = await _mount(
      tester,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.off,
      ),
    );
    await _scrollToCleanStack(tester, harness.scroll);
    expect(_stickyRow(2), findsOneWidget);

    final Rect row = tester.getRect(_stickyRow(2));
    final Rect paint = tester.getRect(find.byKey(_stickyRowBackgroundKey(2)));
    final Rect content = tester.getRect(find.byKey(_stickyRowTextKey(2)));
    // The content box starts after the decoration column: with
    // `lineNumbers: 'off'` `_gutterWidth()` is already `lineDecorationsWidth`
    // (`editorOptions.ts:3035,3055-3059`), so `layoutInfo.contentLeft` is
    // glyph margin + that column (`editorOptions.ts:3066-3069`).
    expect(paint.left, closeTo(content.left, 0.01));
    expect(paint.left, greaterThan(row.left));

    final TestGesture mouse = await _hoverAt(
      tester,
      Offset(paint.left - 4, row.center.dy),
    );
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNull,
      reason: 'no `:hover` rule matches left of the content box',
    );

    await mouse.moveTo(Offset(paint.left + 4, row.center.dy));
    await tester.pump();
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNotNull,
    );

    await mouse.moveTo(const Offset(900, 900));
    await tester.pump();
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pointer cursor follows `.sticky-line-content:hover`: click '
      'over the content box, never over the line-number strip', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(tester);
    await _scrollToCleanStack(tester, harness.scroll);
    expect(_stickyRow(2), findsOneWidget);

    final Rect row = tester.getRect(_stickyRow(2));
    final Rect paint = tester.getRect(find.byKey(_stickyRowBackgroundKey(2)));

    final TestGesture mouse = await _hoverAt(
      tester,
      Offset(paint.left + 4, row.center.dy),
    );
    // `stickyScroll.css:72`: `.sticky-line-content:hover { cursor: pointer; }`.
    expect(
      tester.binding.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
      reason: 'hovering the line-content box shows the pointer cursor',
    );

    // No cursor rule exists for `.sticky-line-number` (`stickyScroll.css:42-48`
    // sets only colour / white-space / position / background), so the strip
    // keeps the editor cursor upstream.
    await mouse.moveTo(Offset(2, row.center.dy));
    await tester.pump();
    expect(
      tester.binding.mouseTracker.debugDeviceActiveCursor(1),
      isNot(SystemMouseCursors.click),
      reason: 'the gutter strip must not show the pointer cursor',
    );
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });
}
