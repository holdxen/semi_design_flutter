// Widget-level reveal acceptance for `contrib/wordPartOperations`
// (`cursorWordPartRight/Left`, `...Select`) — MON-F-64.
//
// The controller tests (`test/monaco/controller/word_part_operations_test.dart`)
// pin the stop positions and deletion ranges. These tests pin what the closure
// plan asks for at the widget level:
//   * the macOS Ctrl+Alt+Right / Ctrl+Alt+Shift+Right chords reach the
//     controller through the keybinding path;
//   * the view reveals the primary caret horizontally through
//     `ViewLayout`'s metrics/`EditorScrollState` as it moves along a long line
//     (observed through `scrollLeft` and the viewport);
//   * multi-cursor word-part selection changes are reported per cursor while
//     the primary caret drives the horizontal reveal.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const double _fontSize = 14;
const double _lineHeight = 20;
const double _viewportWidth = 500;
const double _viewportHeight = 120;

/// One long camelCase token: every capital starts a word part, so
/// `cursorWordPartRight` advances a few columns per press.
const String _longToken =
    'alphaBetaGammaDeltaEpsilonZetaEtaThetaIotaKappaLambdaMuNuXiOmicron'
    'PiRhoSigmaTauUpsilonPhiChiPsiOmega';

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required EditorScrollState scroll,
  required String text,
  MonacoEditorController? controller,
  ValueChanged<List<Selection>>? onSelectionsChanged,
}) async {
  final MonacoEditorController c =
      controller ??
      MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          fontSize: _fontSize,
          lineHeight: _lineHeight,
        ),
      );
  final FocusNode focus = FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: _viewportWidth,
              height: _viewportHeight,
              child: SemiCodeEditor(
                controller: c,
                focusNode: focus,
                scrollState: scroll,
                onSelectionsChanged: onSelectionsChanged,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return c;
}

Future<void> _pressChord(
  WidgetTester tester, {
  required bool shift,
  LogicalKeyboardKey key = LogicalKeyboardKey.arrowRight,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// Char width implied by the scroll state's measured content width.
///
/// `MonacoEditorView` computes `contentWidth = widestRow +
/// scrollBeyondLastColumn * charWidth + scrollbarWidth`, and for the long
/// single line the widest row is `lineLength * charWidth`.
double _charWidthFromScroll(EditorScrollState scroll, int lineLength) {
  const int scrollBeyondLastColumn = 4;
  const double scrollbarWidth = 14;
  return (scroll.contentWidth - scrollbarWidth) /
      (lineLength + scrollBeyondLastColumn);
}

/// Asserts the caret column is inside the horizontal viewport, using the same
/// measurements MonacoEditorView's `_revealCaret` uses.
void _expectColumnVisible(
  EditorScrollState scroll,
  int column,
  double charWidth,
) {
  final double left = (column - 1) * charWidth;
  // Upstream `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:784-870`)
  // pads the reveal box: 30px left (`HORIZONTAL_EXTRA_PX`, `:101`) and
  // `revealHorizontalRightPadding` (default 15, `:821-823`) right, and the
  // viewport end excludes the vertical scrollbar width (14 here).
  const double horizontalExtraPx = 30;
  const double revealHorizontalRightPadding = 15;
  const double verticalScrollbarWidth = 14;
  expect(
    left,
    greaterThanOrEqualTo(scroll.scrollLeft - horizontalExtraPx - 0.5),
    reason:
        'column $column left=$left is left of scrollLeft=${scroll.scrollLeft}',
  );
  expect(
    left + charWidth,
    lessThanOrEqualTo(
      scroll.scrollLeft +
          scroll.viewportWidth -
          verticalScrollbarWidth +
          revealHorizontalRightPadding +
          0.5,
    ),
    reason:
        'column $column right=${left + charWidth} is right of viewport '
        '${scroll.scrollLeft + scroll.viewportWidth}',
  );
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('Ctrl+Alt+Right moves by word part and scrolls the caret into '
      'view', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      text: _longToken,
    );
    controller.setSelections(<Selection>[_caret(1, 1)]);
    await tester.pump();
    expect(scroll.scrollLeft, 0);
    expect(scroll.viewportWidth, greaterThan(0));
    expect(
      scroll.contentWidth,
      greaterThan(scroll.viewportWidth),
      reason: 'the long token must make the content horizontally scrollable',
    );

    final double charWidth = _charWidthFromScroll(scroll, _longToken.length);
    expect(charWidth, greaterThan(0));

    int previousColumn = 1;
    for (int press = 1; press <= 12; press++) {
      await _pressChord(tester, shift: false);
      final int column = controller.primarySelection.getPosition().column;
      expect(
        column,
        greaterThan(previousColumn),
        reason: 'press $press should move right by one word part',
      );
      previousColumn = column;
      _expectColumnVisible(scroll, column, charWidth);
    }

    // The caret passed the initial viewport edge, so horizontal reveal kicked
    // in and followed it.
    expect(scroll.scrollLeft, greaterThan(0));
    _expectColumnVisible(scroll, previousColumn, charWidth);
    // Once the caret is back at column 1 the view scrolls left again.
    controller.setSelections(<Selection>[_caret(1, 1)]);
    await tester.pump();
    expect(scroll.scrollLeft, 0);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Ctrl+Alt+Left scrolls the caret back to the left', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      text: _longToken,
    );
    controller.setSelections(<Selection>[_caret(1, _longToken.length + 1)]);
    await tester.pump();
    expect(scroll.scrollLeft, greaterThan(0));

    final double charWidth = _charWidthFromScroll(scroll, _longToken.length);
    int previousColumn = controller.primarySelection.getPosition().column;
    for (int press = 1; press <= 8; press++) {
      await _pressChord(
        tester,
        shift: false,
        key: LogicalKeyboardKey.arrowLeft,
      );
      final int column = controller.primarySelection.getPosition().column;
      expect(column, lessThan(previousColumn));
      previousColumn = column;
      _expectColumnVisible(scroll, column, charWidth);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('multi-cursor: Ctrl+Alt+Shift+Right extends every cursor by a '
      'word part and reports both selections', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final List<List<Selection>> reportedLists = <List<Selection>>[];
    final String text = '$_longToken\nalphaBetaGammaDeltaEpsilonZetaEtaTheta';
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      text: text,
      onSelectionsChanged: reportedLists.add,
    );
    // Normalisation orders cursors by start position: the first line is
    // primary, the second line is the secondary cursor.
    controller.setSelections(<Selection>[_caret(1, 1), _caret(2, 1)]);
    await tester.pump();
    expect(controller.selections.length, 2);

    for (int press = 1; press <= 12; press++) {
      await _pressChord(tester, shift: true);
    }

    final List<Selection> selections = controller.selections;
    expect(selections.length, 2);
    // Every cursor grew an anchored selection from its own start column.
    expect(selections[0].selectionStartLineNumber, 1);
    expect(selections[0].selectionStartColumn, 1);
    expect(selections[0].positionLineNumber, 1);
    expect(selections[0].positionColumn, greaterThan(1));
    expect(selections[1].selectionStartLineNumber, 2);
    expect(selections[1].selectionStartColumn, 1);
    expect(selections[1].positionLineNumber, 2);
    expect(selections[1].positionColumn, greaterThan(1));

    // The primary active end drives the horizontal reveal.
    final double charWidth = _charWidthFromScroll(scroll, _longToken.length);
    expect(
      selections[0].positionColumn * charWidth,
      greaterThan(scroll.viewportWidth),
      reason: 'the primary active end must have passed the viewport edge',
    );
    // The selection is anchored at column 1, so the reveal box is
    // `[0 .. activeEnd]` (upstream `ViewLines._computeScrollLeftToReveal`
    // `viewLines.ts:796-803`: the box spans the selection's visible range).
    // Its left edge padded by `HORIZONTAL_EXTRA_PX` (30) is 0 while the box is
    // narrower than the viewport, and its right edge padded by
    // `revealHorizontalRightPadding` (15) stays inside `viewport - 14` (the
    // vertical scrollbar width), so the box fits and the scroll offset stays 0.
    expect(scroll.scrollLeft, 0);
    expect(reportedLists.last, selections);
    expect(reportedLists.last.length, 2);
    debugDefaultTargetPlatformOverride = null;
  });
}
