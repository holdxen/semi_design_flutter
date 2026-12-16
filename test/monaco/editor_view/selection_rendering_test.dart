// Selection through the widget: Shift+arrow and drag.
//
// `selection_controller_test.dart` pins the anchor semantics; this proves the two input
// paths that create a selection are connected to it, and that the range the *layer* paints
// is the one the controller holds.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

/// The range the layers are painting right now.
Range _paintedRange(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.selection;
}

Future<void> _focus(WidgetTester tester) async {
  tester
      .widgetList<Focus>(find.byType(Focus))
      .lastWhere((Focus f) => f.canRequestFocus)
      .focusNode
      ?.requestFocus();
  await tester.pump();
}

Future<void> _shiftKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  // A pump between events: each move calls setState on the owner.
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  group('shift + arrows', () {
    testWidgets('shift+right selects one character', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abcdef', initialCaret: Position(1, 1))),
      );
      await tester.pump();
      await _focus(tester);

      expect(
        _paintedRange(tester).isEmptyRange(),
        isTrue,
        reason: 'nothing is selected before Shift',
      );

      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(
        _paintedRange(tester),
        Range(1, 1, 1, 2),
        reason: 'the selection must cover one character',
      );
    });

    testWidgets('repeated shift+right grows the selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abcdef', initialCaret: Position(1, 1))),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(_paintedRange(tester), Range(1, 1, 1, 3));
    });

    testWidgets('shift+left from a mid-line caret selects leftwards', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abcdef', initialCaret: Position(1, 5))),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      // The *painted* range is normalised even though the caret moved left.
      expect(_paintedRange(tester), Range(1, 4, 1, 5));
    });

    testWidgets('shift+down selects across lines', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(
            text: 'aaa\nbbb\nccc',
            initialCaret: Position(1, 2),
          ),
        ),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_paintedRange(tester), Range(1, 2, 2, 2));
    });

    testWidgets('a plain arrow collapses the selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abcdef', initialCaret: Position(1, 1))),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(_paintedRange(tester).isEmptyRange(), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(
        _paintedRange(tester).isEmptyRange(),
        isTrue,
        reason: 'an unshifted arrow must collapse the selection',
      );
    });

    testWidgets('shrinking from the caret end keeps the anchor', (
      WidgetTester tester,
    ) async {
      // Grown leftwards from column 5 to column 1, then shrunk rightwards. The range must
      // keep ending at column 5 — the case a Range-only model cannot express.
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abcdef', initialCaret: Position(1, 5))),
      );
      await tester.pump();
      await _focus(tester);

      for (int i = 0; i < 4; i++) {
        await _shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(_paintedRange(tester), Range(1, 1, 1, 5));

      await _shiftKey(tester, LogicalKeyboardKey.arrowRight);
      expect(
        _paintedRange(tester),
        Range(1, 2, 1, 5),
        reason: 'the anchor stayed at column 5',
      );
    });

    testWidgets('shift+home selects to the line start', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(
            text: '    indented',
            initialCaret: Position(1, 14),
          ),
        ),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.home);
      // Home goes to the first non-whitespace column (5). The line has 12
      // characters, so the supplied initialCaret column 14 is clamped to the
      // line's max column 13 when the controller seeds the selection; the
      // selection is therefore 5..13 (the old viewer kept the out-of-range 14
      // as an anchor, which painted an impossible range).
      expect(_paintedRange(tester), Range(1, 5, 1, 13));
    });
  });

  group('drag', () {
    testWidgets('dragging selects the swept range', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abcdefgh')));
      await tester.pump();
      await _focus(tester);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final TestGesture gesture = await tester.startGesture(
        Offset(editor.left + 2, editor.top + 8),
        kind: PointerDeviceKind.mouse,
      );
      // A pan recogniser needs to exceed the touch slop before it claims the gesture, so a
      // single large `moveTo` is not enough: it must move past the threshold first.
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      await gesture.moveTo(Offset(editor.left + 60, editor.top + 8));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      final Range range = _paintedRange(tester);
      expect(
        range.isEmptyRange(),
        isFalse,
        reason: 'a drag must produce a selection',
      );
      expect(range.startLineNumber, 1);
      expect(range.endColumn, greaterThan(range.startColumn));
    });

    testWidgets('a click after a drag collapses the selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abcdefgh')));
      await tester.pump();
      await _focus(tester);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final TestGesture gesture = await tester.startGesture(
        Offset(editor.left + 2, editor.top + 8),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      await gesture.moveTo(Offset(editor.left + 60, editor.top + 8));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(_paintedRange(tester).isEmptyRange(), isFalse);

      await tester.tapAt(Offset(editor.left + 20, editor.top + 8));
      await tester.pump();
      expect(
        _paintedRange(tester).isEmptyRange(),
        isTrue,
        reason: 'a plain click must clear the selection',
      );
    });

    testWidgets('a drag anchors at its own press, not the previous click', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: '0123456789abcdefghij')),
      );
      await tester.pump();
      await _focus(tester);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double charWidth = tester
          .widget<MonacoEditorView>(find.byType(MonacoEditorView))
          .metrics
          .charWidth;

      // A plain click leaves its press position behind. The next gesture is a
      // *fast* drag, so the tap recogniser is rejected before its 100ms deadline
      // and `onTapDown` never runs for it — `onPanDown` must overwrite the stale
      // position rather than keep it with `??=`.
      await tester.tapAt(
        Offset(editor.left + charWidth * 1 + 2, editor.top + 8),
      );
      await tester.pump();

      final TestGesture gesture = await tester.startGesture(
        Offset(editor.left + charWidth * 9 + 2, editor.top + 8),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(Offset(charWidth * 2, 0));
      await tester.pump();
      await gesture.moveTo(
        Offset(editor.left + charWidth * 12 + 2, editor.top + 8),
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(
        _paintedRange(tester),
        Range(1, 10, 1, 13),
        reason: 'the anchor is this drag\'s press at column 10, not the click at column 2',
      );
    });
  });

  group('reporting', () {
    testWidgets('onSelectionChanged reports the normalised range', (
      WidgetTester tester,
    ) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdef',
            initialCaret: const Position(1, 5),
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(reported, isNotEmpty);
      expect(reported.last, Range(1, 4, 1, 5));
    });

    testWidgets('collapsing reports null', (WidgetTester tester) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdef',
            initialCaret: const Position(1, 3),
            onSelectionChanged: reported.add,
          ),
        ),
      );
      await tester.pump();
      await _focus(tester);

      await _shiftKey(tester, LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(
        reported.last,
        isNull,
        reason: 'a collapsed selection is reported as null, not an empty range',
      );
    });
  });

  group('double click', () {
    testWidgets('selects the word under the pointer', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'foo bar baz')));
      await tester.pump();
      // Double-click the `b` of `bar`, which is the 5th character.
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double charWidth = tester
          .widget<MonacoEditorView>(find.byType(MonacoEditorView))
          .metrics
          .charWidth;
      final Offset target = Offset(
        editor.left + charWidth * 4 + 2,
        editor.top + 8,
      );

      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(target);
      await tester.pump();

      expect(
        _paintedRange(tester),
        Range(1, 5, 1, 8),
        reason: '"bar" spans columns 5..7, so its range ends at 8',
      );
    });

    testWidgets('a distant second click is a new single click', (
      WidgetTester tester,
    ) async {
      // Time-based separation cannot be tested here: the click counter uses `DateTime.now()`
      // (wall clock) while `pump` advances Flutter's fake clock, so a `pump` of 600ms does
      // not age the sequence. Distance is the other half of the rule and *is* testable, and
      // it exercises the same promotion condition.
      await tester.pumpWidget(_host(const SemiCodeView(text: 'foo bar baz')));
      await tester.pump();
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));

      await tester.tapAt(Offset(editor.left + 4, editor.top + 8));
      await tester.pump();
      // Far from the first click: outside the slop, so not a double click.
      await tester.tapAt(Offset(editor.left + 120, editor.top + 8));
      await tester.pump();

      expect(
        _paintedRange(tester).isEmptyRange(),
        isTrue,
        reason: 'a click elsewhere must not pair with the previous one',
      );
    });

    testWidgets('double-clicking punctuation selects the punctuation', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'foo.bar')));
      await tester.pump();
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double charWidth = tester
          .widget<MonacoEditorView>(find.byType(MonacoEditorView))
          .metrics
          .charWidth;
      // The `.` is the 4th character.
      final Offset target = Offset(
        editor.left + charWidth * 3 + 2,
        editor.top + 8,
      );

      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(target);
      await tester.pump();

      expect(_paintedRange(tester), Range(1, 4, 1, 5));
    });
  });

  group('triple click', () {
    testWidgets('selects the whole line including its break', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc\ndef')));
      await tester.pump();
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final Offset target = Offset(editor.left + 8, editor.top + 8);

      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(target);
      await tester.pump();

      expect(
        _paintedRange(tester),
        Range(1, 1, 2, 1),
        reason: 'the range must end at the next line start so the newline is included',
      );
    });

    testWidgets('a fourth click selects all', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc\ndef')));
      await tester.pump();
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double charWidth = tester
          .widget<MonacoEditorView>(find.byType(MonacoEditorView))
          .metrics
          .charWidth;
      final Offset target = Offset(
        editor.left + charWidth * 2 + 2,
        editor.top + 8,
      );

      for (int i = 0; i < 3; i++) {
        await tester.tapAt(target);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_paintedRange(tester), Range(1, 1, 2, 1));

      // 1:1: `ViewController` sends `mouseDownCount >= 4` to `selectAll`.
      await tester.tapAt(target);
      await tester.pump();
      expect(
        _paintedRange(tester),
        Range(1, 1, 2, 4),
        reason: 'click 4 selects the whole document',
      );
    });
  });

  group('shift click', () {
    testWidgets('extends from the existing anchor', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(text: 'abcdefgh', initialCaret: Position(1, 3)),
        ),
      );
      await tester.pump();
      await _focus(tester);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double charWidth = tester
          .widget<MonacoEditorView>(find.byType(MonacoEditorView))
          .metrics
          .charWidth;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(
        Offset(editor.left + charWidth * 5 + 2, editor.top + 8),
      );
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(
        _paintedRange(tester),
        Range(1, 3, 1, 6),
        reason: 'the anchor stays at column 3; the click moves the caret to 6',
      );
    });
  });

  group('select all', () {
    testWidgets('Cmd/Ctrl+A selects the whole document', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc\ndef')));
      await tester.pump();
      await _focus(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(_paintedRange(tester), Range(1, 1, 2, 4));
    });
  });
}
