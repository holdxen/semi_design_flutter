// Upstream-derived tests for the sticky-scroll Shift-hover end-line preview and
// `lastLineRelativePosition` (MON-F-55, wave138).
//
// Upstream references:
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts`
//    (`_onMouseMoveOrKeyDown` / window MOUSE_MOVE + KEY_DOWN listeners,
//    `KEY_UP` clearing `_showEndForLine`, `onDidScrollChange` scroll-top reset,
//    the `lineNumbers: 'relative'` cursor listener, `findScrollWidgetState`
//    computing `lastLineRelativePosition`);
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts`
//    (`_findRenderingData` swapping `candidateLineNumbers[showEndForLine]` for
//    `endLineNumbers[showEndForLine]`, `_setHeight(top +
//    lastLineRelativePosition)`, `_updatePosition` for the last row and the
//    z-index 0/1 relationship with the earlier rows).
//
// Behaviour pinned here:
//  * Shift held over a sticky row previews that row's scope end line (line
//    number, content, folding icon, click target); a plain hover does not;
//  * moving to another row with Shift previews that row; releasing Shift
//    restores the start lines;
//  * a plain mouse leave does not restore upstream (`_mouseTarget` turns null
//    but `_showEndForLine` stays); releasing Shift / a scroll-top change does,
//    and the next pointer move over a row re-arms the preview;
//  * with `lineNumbers: 'relative'` a cursor line change clears the preview,
//    while with `'on'` it does not;
//  * `lastLineRelativePosition` pulls the last sticky row up under the earlier
//    rows and clips the widget to the scope's end line; scrolling out restores
//    the full stack and an option refresh keeps the computed value.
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
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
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

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');

ValueKey<String> _stickyRowBackgroundKey(int line) =>
    ValueKey<String>('monaco-sticky-line-bg-$line');

Finder _stickyRow(int line) => find.byKey(_stickyRowKey(line));

/// Every `monaco-sticky-line-N` row key, ignoring the background/text/fold keys
/// that share the prefix.
Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  final Key? key = widget.key;
  if (key is! ValueKey<String>) return false;
  final String value = key.value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-fold-');
});

/// Text inside the row whose identity key is the scope start line [rowLine].
Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

Finder _inSticky(Finder matching) =>
    find.descendant(of: find.byKey(_stickyScrollKey), matching: matching);

/// 9 lines with two nested scopes:
/// root (1..8 fold) > child (2..7 fold) > body lines 3..7 > `  end` > `end`.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const List<FoldingRegion> _nestedFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 8),
  FoldingRegion(startLine: 2, endLine: 7),
];

/// 80 lines: root fold (1..60) > child fold (2..58). The lines right after the
/// folds are the preview targets: 59 = `  line after child`, 61 = `  line after
/// root` (the end line numbers `findScrollWidgetState` pushes).
String _clipText() {
  final List<String> lines = <String>['root header', '  child header'];
  for (int i = 0; i < 55; i++) {
    lines.add('    body $i');
  }
  lines
    ..add('  child last line') // 58
    ..add('  line after child') // 59
    ..add('  root last line') // 60
    ..add('  line after root'); // 61
  for (int i = 0; i < 19; i++) {
    lines.add('    tail $i'); // 62..80
  }
  return lines.join('\n');
}

const List<FoldingRegion> _clipFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 60),
  FoldingRegion(startLine: 2, endLine: 58),
];

class _Harness {
  _Harness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  required String text,
  List<FoldingRegion> folds = _nestedFolds,
  MonacoEditorOptions? options,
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
    ),
  );
  await tester.pump();
  return _Harness(controller, scroll);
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

  testWidgets('Shift+hover previews the scope end line; moving and releasing '
      'Shift restores the start lines', (WidgetTester tester) async {
    final _Harness harness = await _mount(tester, text: _nestedText);
    await _scrollToCleanStack(tester, harness.scroll);

    // Start lines: root 1/`root`, child 2/`  child`.
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    // A plain hover (no Shift) must not change the displayed lines.
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_inSticky(find.text('8')), findsNothing);
    expect(_inSticky(find.text('  end')), findsNothing);

    // Shift pressed while the pointer already rests on row 2:
    // `_onMouseMoveOrKeyDown` picks the hovered index up from KEY_DOWN too.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // `endLineNumbers[1]` is line 8 (`  end`); the row keeps its start-line
    // identity key (MouseRegion must not remount) and its hover highlight.
    expect(_stickyRow(2), findsOneWidget);
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);
    expect(_inSticky(find.text('  child')), findsNothing);
    // The other row keeps its start line.
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(2))).color,
      isNotNull,
      reason: 'the previewed row is still the hovered row',
    );
    // The accessible name follows the rendered (end) line.
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey<String>('monaco-sticky-semantics-2')),
          )
          .properties
          .label,
      '8:   end',
    );

    // With `lineNumbers: 'on'` a cursor line change does not clear the preview
    // (upstream only installs the cursor listener for relative line numbers).
    // The target stays inside the viewport so the port's reveal-caret hook does
    // not scroll (a scroll-top change would legitimately clear the preview).
    final double scrollBefore = harness.scroll.scrollTop;
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(Position(10, 1)),
    ]);
    await tester.pump();
    expect(harness.scroll.scrollTop, scrollBefore);
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // Moving to the first row with Shift still held previews its end line 9.
    await mouse.moveTo(tester.getCenter(_stickyRow(1)));
    await tester.pump();
    expect(_rowText(1, '9'), findsOneWidget);
    expect(_rowText(1, 'end'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // Releasing Shift (`KEY_UP`) clears `_showEndForLine` and re-renders.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_stickyRows(), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a plain mouse leave keeps the preview; Shift release or a '
      'scroll-top change clears it; the next pointer move re-arms it', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(tester, text: _nestedText);
    final double lineHeight = await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // Upstream: moving off the widget sets `_mouseTarget = null` only, so
    // `_showEndForLine` survives a plain mouse leave.
    await mouse.moveTo(const Offset(900, 900));
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // Releasing Shift restores the start line.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // Moving back over the row with Shift held starts the preview again.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(_stickyRow(2)));
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // Any key up clears it while Shift is held: `KEY_UP` is not modifier-gated.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // Re-arm, then scroll: `onDidScrollChange` (scrollTopChanged) resets the
    // preview even though Shift is still held.
    await mouse.moveTo(tester.getCenter(_stickyRow(2)) + const Offset(20, 0));
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    harness.scroll.setScrollPosition(top: 3.5 * lineHeight);
    await tester.pump();
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // A pointer move over a row re-arms the preview after the scroll reset.
    await mouse.moveTo(tester.getCenter(_stickyRow(2)) - const Offset(20, 0));
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with lineNumbers:relative a cursor line change clears the '
      'preview', (WidgetTester tester) async {
    final _Harness harness = await _mount(
      tester,
      text: _nestedText,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.relative,
      ),
    );
    await _scrollToCleanStack(tester, harness.scroll);
    final double scrollBefore = harness.scroll.scrollTop;
    // Put the cursor on a visible line first (no scroll: line 6 is on screen).
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(Position(6, 2)),
    ]);
    await tester.pump();
    expect(harness.scroll.scrollTop, scrollBefore);
    await _hoverAt(tester, tester.getCenter(_stickyRow(2)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // `RenderedStickyLine` with `lineNumbers: 'relative'` renders
    // `|line - cursor line|`; the previewed end line 8 with the cursor on
    // line 6 therefore shows `2` (upstream has no absolute-number exception
    // in the sticky widget).
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // Same cursor line (column-only move): upstream's `_positionLineNumber`
    // guard leaves the preview alone.
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(Position(6, 3)),
    ]);
    await tester.pump();
    expect(harness.scroll.scrollTop, scrollBefore);
    expect(_rowText(2, '2'), findsOneWidget);

    // A different cursor line that is already visible (so no scroll happens):
    // `onDidChangeCursorPosition` clears `_showEndForLine` and re-renders.
    // Position(10, 1) clamps to the 9-line document's last line, so the
    // restored start line 2 renders `|2 - 9| = 7` (not the absolute `2`), and
    // the outer root row renders `|1 - 9| = 8`.
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(Position(10, 1)),
    ]);
    await tester.pump();
    expect(harness.scroll.scrollTop, scrollBefore);
    expect(harness.controller.primarySelection.positionLineNumber, 9);
    expect(_rowText(2, '7'), findsOneWidget);
    expect(_rowText(1, '8'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a candidate-model change clears the preview', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(tester, text: _nestedText);
    await _scrollToCleanStack(tester, harness.scroll);
    final TestGesture mouse = await _hoverAt(
      tester,
      tester.getCenter(_stickyRow(2)),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '8'), findsOneWidget);
    expect(_rowText(2, '  end'), findsOneWidget);

    // New fold source -> new candidate model (upstream
    // `StickyLineCandidateProvider.onDidChangeStickyScroll` clears
    // `_showEndForLine` and re-renders). The inner scope now ends at line 6,
    // so its end line becomes 7; the preview must not silently follow the
    // stale index onto the new candidate.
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
    await mouse.moveTo(const Offset(900, 900));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('lastLineRelativePosition pulls up and clips the last sticky '
      'row; scrolling out restores the full stack', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      text: _clipText(),
      folds: _clipFolds,
    );
    harness.scroll.setScrollPosition(top: 97);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    final double lineHeight = tester.getSize(_stickyRow(1)).height;

    // Far from the scope ends: no offset, rows stack at 0 and lineHeight.
    harness.scroll.setScrollPosition(top: 4.5 * lineHeight);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    Rect widget = tester.getRect(find.byKey(_stickyScrollKey));
    expect(widget.height, closeTo(2 * lineHeight, 0.01));
    expect(
      tester.getRect(_stickyRow(2)).top - widget.top,
      closeTo(lineHeight, 0.01),
    );
    expect(_rowText(1, 'root header'), findsOneWidget);
    expect(_rowText(2, '  child header'), findsOneWidget);

    // `candidate.top + candidate.height` (2 * lineHeight for the child row)
    // passes `getBottomForLineNumber(58) - scrollTop` (1.5 * lineHeight):
    // lastLineRelativePosition = -0.5 * lineHeight.
    harness.scroll.setScrollPosition(top: 56.5 * lineHeight);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    widget = tester.getRect(find.byKey(_stickyScrollKey));
    expect(widget.height, closeTo(1.5 * lineHeight, 0.01));
    final Rect first = tester.getRect(_stickyRow(1));
    final Rect last = tester.getRect(_stickyRow(2));
    expect(first.top - widget.top, closeTo(0, 0.01));
    expect(first.height, closeTo(lineHeight, 0.01));
    expect(last.top - widget.top, closeTo(0.5 * lineHeight, 0.01));
    expect(last.bottom - widget.top, closeTo(1.5 * lineHeight, 0.01));
    expect(last.height, closeTo(lineHeight, 0.01));
    // Contents stay the actual start lines; only geometry is clipped.
    expect(_rowText(1, 'root header'), findsOneWidget);
    expect(_rowText(2, '  child header'), findsOneWidget);

    // Shift-hover on the (visible bottom half of the) pulled-up row previews
    // its end line 59 and leaves the geometry untouched.
    await _hoverAt(
      tester,
      Offset(widget.center.dx, widget.top + 1.25 * lineHeight),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '59'), findsOneWidget);
    expect(_rowText(2, '  line after child'), findsOneWidget);
    expect(
      tester.getRect(_stickyRow(2)).top - widget.top,
      closeTo(0.5 * lineHeight, 0.01),
    );
    expect(
      tester.getRect(find.byKey(_stickyScrollKey)).height,
      closeTo(1.5 * lineHeight, 0.01),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowText(2, '2'), findsOneWidget);
    expect(_rowText(2, '  child header'), findsOneWidget);

    // Scrolling back into the scope restores the full stack (offset 0).
    harness.scroll.setScrollPosition(top: 4.5 * lineHeight);
    await tester.pump();
    widget = tester.getRect(find.byKey(_stickyScrollKey));
    expect(widget.height, closeTo(2 * lineHeight, 0.01));
    expect(
      tester.getRect(_stickyRow(2)).top - widget.top,
      closeTo(lineHeight, 0.01),
    );

    // Option refresh: disabling removes the widget; re-enabling recomputes
    // the same clipped geometry at the clipped scroll position.
    harness.controller.options = MonacoEditorOptions(stickyScroll: false);
    await tester.pump();
    expect(find.byKey(_stickyScrollKey), findsNothing);
    harness.controller.options = MonacoEditorOptions(stickyScroll: true);
    await tester.pump();
    expect(find.byKey(_stickyScrollKey), findsOneWidget);
    harness.scroll.setScrollPosition(top: 56.5 * lineHeight);
    await tester.pump();
    widget = tester.getRect(find.byKey(_stickyScrollKey));
    expect(widget.height, closeTo(1.5 * lineHeight, 0.01));
    expect(
      tester.getRect(_stickyRow(2)).top - widget.top,
      closeTo(0.5 * lineHeight, 0.01),
    );
    expect(tester.takeException(), isNull);
  });
}
