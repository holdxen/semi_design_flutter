// Mouse drag, through the full `SemiCodeView`.
//
// `selection_rendering_test.dart` already covers a drag, but with a hand-built
// `MonacoEditorView`. These tests use `SemiCodeView`, which is what the demos use, and it
// routes through a `ViewModel` and a host `setState` — two extra layers a drag can be lost
// in.
//
// Two bugs have already been caught here:
//
//   1. The view re-seeded its selection whenever the parent rebuilt. The guard compared
//      with `identical`, and a parent that rebuilds constructs a *fresh* `Range` every time,
//      so the guard never held and the selection was reset mid-drag.
//   2. (test-side) `moveBy` does not advance a pan the way an absolute `moveTo` does, so a
//      drag written with `moveBy` looked like it stopped after one step. Every test below
//      uses absolute positions for that reason.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 400, double height = 300}) =>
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

/// Sweeps the pointer one character cell at a time from [fromColumn] to [toColumn] on
/// [line], and returns everything `onSelectionChanged` reported.
Future<List<Range?>> _dragAcross(
  WidgetTester tester, {
  required int line,
  required int fromColumn,
  required int toColumn,
}) async {
  final List<Range?> reported = <Range?>[];
  // Re-pump so the callback list is the one the current widget holds.
  await tester.pump();

  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  final Rect editor = tester.getRect(find.byType(MonacoEditorView));
  final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
    find.byWidgetPredicate(
      (Widget w) => w is EditorLineWidget && w.line.lineNumber == line,
    ),
  );
  final double lineHeight = view.metrics.lineHeight;

  // Target actual caret stops, not the ambiguous midpoint between stops.
  Offset at(int column) => Offset(
    editor.left + row.localOffsetOfColumn(column) + 0.1,
    editor.top + (line - 1) * lineHeight + lineHeight / 2,
  );

  final TestGesture gesture = await tester.startGesture(
    at(fromColumn),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();

  // The sweep starts one cell in because `onPanStart` fires only after the touch slop. The
  // *anchor* is the press point (`onPanDown`), not this position — that distinction is what
  // these tests check.
  final int step = toColumn >= fromColumn ? 1 : -1;
  for (
    int column = fromColumn + step;
    step > 0 ? column <= toColumn : column >= toColumn;
    column += step
  ) {
    await gesture.moveTo(at(column));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
  return reported;
}

void main() {
  group('drag with the demo configuration', () {
    testWidgets('dragging right selects the swept text', (
      WidgetTester tester,
    ) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdefghijklmnop\nqrstuvwxyz',
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();

      await _dragAcross(tester, line: 1, fromColumn: 1, toColumn: 5);

      expect(reported, isNotEmpty, reason: 'a drag must report selections');
      final Range? last = reported.last;
      expect(last, isNotNull);
      expect(
        last!.isEmptyRange(),
        isFalse,
        reason: 'the selection must not collapse',
      );
      expect(last.startLineNumber, 1);
      // The anchor is the *press* point, not where the pan recogniser picked up. Reading 2
      // here would mean the anchor drifted one cell, which is the bug `onPanDown` fixed.
      expect(
        last.startColumn,
        1,
        reason: 'the anchor must be where the pointer went down',
      );
      expect(last.endColumn, 5);
    });

    testWidgets('dragging survives the host rebuilding on every step', (
      WidgetTester tester,
    ) async {
      // `SemiCodeView` calls `setState` from `onCaretChanged` on every drag update, so the
      // view is rebuilt mid-drag. This is the scenario the `identical` guard broke.
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdefghijklmnop',
            onCaretChanged: (_) {}, // forces the host rebuild path
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();

      await _dragAcross(tester, line: 1, fromColumn: 1, toColumn: 6);

      final Range? last = reported.last;
      expect(last, isNotNull);
      expect(
        last!.endColumn,
        6,
        reason:
            'the selection must reach the final drag position, not the first',
      );
    });

    testWidgets('dragging leftwards normalises the range', (
      WidgetTester tester,
    ) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdefghijklmnop',
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();

      await _dragAcross(tester, line: 1, fromColumn: 9, toColumn: 3);

      final Range? last = reported.last;
      expect(last, isNotNull);
      expect(
        last!.startColumn,
        3,
        reason: 'a backwards drag still reports a forward range',
      );
      expect(
        last.endColumn,
        9,
        reason: 'the anchor is the press point at column 9',
      );
    });

    testWidgets('drag with folding enabled still selects', (
      WidgetTester tester,
    ) async {
      // Folding routes the position through `viewToModelPosition`, a longer path than the
      // identity case.
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'fn {\n  a\n  b\n}\nz',
            folds: const <FoldingRegion>[],
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();

      await _dragAcross(tester, line: 1, fromColumn: 1, toColumn: 4);

      final Range? last = reported.last;
      expect(last, isNotNull);
      expect(
        last!.isEmptyRange(),
        isFalse,
        reason: 'the view model path must not swallow the drag',
      );
    });

    testWidgets('a drag inside a collapsed fold still selects its head', (
      WidgetTester tester,
    ) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'fn {\n  a\n  b\n}\nz',
            folds: const <FoldingRegion>[
              FoldingRegion(startLine: 1, endLine: 4, isCollapsed: true),
            ],
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();

      // With lines 2..4 hidden, the visible rows are `fn {` and `z`.
      await _dragAcross(tester, line: 1, fromColumn: 1, toColumn: 3);

      final Range? last = reported.last;
      expect(last, isNotNull);
      expect(last!.isEmptyRange(), isFalse);
      expect(last.startLineNumber, 1);
    });
  });
}
