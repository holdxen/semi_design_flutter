// Keyboard caret movement, through the widget.
//
// `cursor_movement_test.dart` proves the arithmetic; this proves the keys are connected to
// it. The gap between those two is exactly where the caret sat invisible for a while, so
// every assertion here goes through `SemiCodeView` and reads the position back from the
// layer stack that actually paints it.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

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

/// The caret the view is painting, read back from the layer stack.
Position _caret(WidgetTester tester) {
  final EditorLayerStackView stack =
      tester.widget<EditorLayerStackView>(find.byKey(const ValueKey<String>('editor-underlays')));
  return Position(stack.selection.startLineNumber, stack.selection.startColumn);
}

/// Focuses the editor so key events reach it, **without** clicking.
///
/// Tapping to focus also places the caret, which silently overwrote `initialCaret` in the
/// first version of this file and made every assertion look off by whatever the tap hit.
/// Requesting focus directly tests the keyboard and nothing else.
Future<void> _focus(WidgetTester tester) async {
  // The tree contains two `Focus` widgets: Framework-provided `FocusTraversalGroup`s come
  // first and are not focusable, so the editor's own node is the *last* one. Picking
  // `.first` silently focused nothing.
  final Focus editorFocus = tester
      .widgetList<Focus>(find.byType(Focus))
      .lastWhere((Focus f) => f.canRequestFocus);
  editorFocus.focusNode?.requestFocus();
  await tester.pump();
}

void main() {
  group('arrow keys', () {
    testWidgets('left and right move by one column', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'abcdef',
        initialCaret: Position(1, 3),
      )));
      await tester.pump();
      await _focus(tester);
      expect(_caret(tester), const Position(1, 3));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_caret(tester), const Position(1, 4));

      // A pump between events is required: each move calls `setState` on the owner, and
      // without a frame the next event reads the pre-move caret.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(_caret(tester), const Position(1, 2));
    });

    testWidgets('up and down move by one line', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'aaa\nbbb\nccc',
        initialCaret: Position(2, 2),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_caret(tester), const Position(3, 2));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_caret(tester), const Position(1, 2));
    });

    testWidgets('down onto a short line clamps, and back returns to the column',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'long line here\nab\nlong line here',
        initialCaret: Position(1, 10),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_caret(tester), const Position(2, 3),
          reason: 'column 10 does not exist on "ab"');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_caret(tester), const Position(3, 10),
          reason: 'column memory must restore 10, not stay at the clamp');
    });
  });

  group('home and end', () {
    testWidgets('home goes to the first non-whitespace, then to column 1',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: '    indented',
        initialCaret: Position(1, 14),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(_caret(tester), const Position(1, 5));

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(_caret(tester), const Position(1, 1),
          reason: 'a second Home must leave the indent');
    });

    testWidgets('end goes to the position after the last character',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'abc\ndef',
        initialCaret: Position(1, 1),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(_caret(tester), const Position(1, 4));
    });
  });

  group('modifiers', () {
    testWidgets('ctrl+left moves by word', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'foo bar baz',
        initialCaret: Position(1, 11),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(_caret(tester), const Position(1, 9),
          reason: 'from after "baz" the previous word starts at column 9');
    });

    testWidgets('ctrl+home goes to the document start',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'aaa\nbbb\nccc',
        initialCaret: Position(3, 2),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(_caret(tester), const Position(1, 1));
    });

    testWidgets('ctrl+end goes to the document end', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'aaa\nbbb\nccc',
        initialCaret: Position(1, 1),
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(_caret(tester), const Position(3, 4));
    });
  });

  group('page keys', () {
    testWidgets('pageDown advances by roughly the viewport height',
        (WidgetTester tester) async {
      final StringBuffer sb = StringBuffer();
      for (int i = 1; i <= 60; i++) {
        sb.writeln('line $i');
      }
      await tester.pumpWidget(_host(
        SemiCodeView(
          text: sb.toString(),
          initialCaret: const Position(1, 1),
        ),
        height: 200,
      ));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();

      // ~200px of rows at the default line height; the exact count is a metrics detail,
      // so the assertion is "moved down by several lines".
      final int line = _caret(tester).lineNumber;
      expect(line, greaterThan(3),
          reason: 'pageDown must move more than one line');
      expect(line, lessThan(20),
          reason: 'pageDown must not jump to the document end');
    });
  });

  group('interaction with the owner', () {
    testWidgets('every move reports through onCaretChanged',
        (WidgetTester tester) async {
      final List<Position> reported = <Position>[];
      await tester.pumpWidget(_host(SemiCodeView(
        text: 'abc\ndef',
        initialCaret: const Position(1, 1),
        onCaretChanged: reported.add,
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(reported, isNotEmpty);
      expect(reported.last, const Position(2, 2),
          reason: 'the host must see where the caret ended up');
    });

    testWidgets('a viewer without onCaretChanged ignores keys',
        (WidgetTester tester) async {
      // `showCaret: false` with no callback: keys must not throw or move anything.
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'abc',
        showCaret: false,
      )));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
