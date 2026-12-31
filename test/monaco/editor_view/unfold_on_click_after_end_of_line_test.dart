// `editor.unfoldOnClickAfterEndOfLine`, from the upstream folding contribution.
//
// `src/vs/editor/contrib/folding/browser/folding.ts`:
//
//  * `FoldingController.onEditorMouseDown` records the pressed line only when
//    `MouseTargetType.CONTENT_TEXT` reports
//    `range.startColumn === model.getLineMaxColumn(lineNumber)` (a press in the
//    empty content after the line's text), or when `CONTENT_EMPTY` hits a line
//    (`!data.isAfterLines`) and `_unfoldOnClickAfterEndOfLine` is on. The
//    default is `false` (`editorOptions.ts` `unfoldOnClickAfterEndOfLine`);
//  * `onEditorMouseUp` then toggles only a region that starts at that line and
//    is already collapsed (`iconClicked || isCollapsed`), so a plain click on an
//    expanded head never folds it.
//  * The mousedown still places the caret, so an option-off click simply leaves
//    the caret at the end of the head line.
//
// These tests pin the option gate, the caret behaviour and the "after the text,
// not on it" hit condition.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 300, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

/// The rendered row for `lineNumber`, whatever its view position.
Finder _row(int lineNumber) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is EditorLineWidget && widget.line.lineNumber == lineNumber,
);

/// A single fold over lines 1..4 of a 5-line document; line 1 is the head.
const List<FoldingRegion> _collapsedHead = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 4, isCollapsed: true),
];

class _Harness {
  _Harness(this.tester, {MonacoEditorOptions? options})
    : controller = MonacoEditorController(
        text: 'head\na\nb\nc\ntail',
        options: options,
      ) {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;

  Future<void> pump() async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRegions: _collapsedHead),
      ),
    );
    await tester.pump();
  }

  /// A left click in the empty content to the right of the head line's text.
  ///
  /// The row's own box ends where its text ends, so a point near the content's
  /// right edge is unambiguously "after the end of line".
  Future<void> clickAfterEndOfLine() async {
    final Rect strip = tester.getRect(
      find.byKey(const ValueKey<String>('monaco-minimap')),
    );
    final Offset rowCentre = tester.getCenter(_row(1));
    // The view's box reaches the editor's right edge
    // (`editorScrollbar.ts:104-117`); the text viewport ends where the strip
    // starts (`minimapLeft`, `editorOptions.ts:2999`), so 24px left of it is
    // the old "far right of the content" point.
    await tester.tapAt(Offset(strip.left - 24, rowCentre.dy));
    await tester.pump();
  }

  /// A left click on a character of the head line's text.
  Future<void> clickInsideText() async {
    final Offset rowLeft = tester.getTopLeft(_row(1));
    final Offset rowCentre = tester.getCenter(_row(1));
    await tester.tapAt(Offset(rowLeft.dx + 6, rowCentre.dy));
    await tester.pump();
  }

  Position caret() => controller.primarySelection.getPosition();
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('a click after a collapsed head line unfolds it', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(unfoldOnClickAfterEndOfLine: true),
    );
    await harness.pump();
    expect(_rowCount(tester), 2, reason: 'line 1 is the only visible head');

    await harness.clickAfterEndOfLine();

    expect(
      _rowCount(tester),
      5,
      reason: 'the fold must expand to reveal lines 2..4',
    );
    expect(
      harness.caret(),
      const Position(1, 5),
      reason: 'mousedown still places the caret at the end of `head` (max column 5)',
    );
  });

  testWidgets('the default is off: the same click does not unfold', (
    WidgetTester tester,
  ) async {
    // `unfoldOnClickAfterEndOfLine` defaults to false upstream.
    final _Harness harness = _Harness(tester);
    await harness.pump();
    expect(_rowCount(tester), 2);

    await harness.clickAfterEndOfLine();

    expect(
      _rowCount(tester),
      2,
      reason: 'without the option the fold stays collapsed',
    );
    expect(
      harness.caret(),
      const Position(1, 5),
      reason: 'the click still lands at the end of the head line',
    );
  });

  testWidgets('a click on the head text does not unfold', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(unfoldOnClickAfterEndOfLine: true),
    );
    await harness.pump();
    expect(_rowCount(tester), 2);

    await harness.clickInsideText();

    expect(
      _rowCount(tester),
      2,
      reason:
          'upstream only accepts CONTENT_TEXT presses at the line max column',
    );
    expect(
      harness.caret().lineNumber,
      1,
      reason: 'the caret lands on the text it hit',
    );
    expect(
      harness.caret().column,
      lessThan(5),
      reason: 'the click resolved to a character before the end of `head`',
    );
  });
}
