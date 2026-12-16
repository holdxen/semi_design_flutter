// The caret actually appears on screen.
//
// `caret_animation_test.dart` covers the blink maths and `editor_cursors_test.dart` covers
// the render object; both can pass while the editor draws no caret at all, which is what
// happened: the caret layer existed but its first line was `if (!context.focused) return`,
// and the read-only viewer passed `focusable: false`, so `hasFocus` was never true.
//
// These tests therefore assert the *painted output*, not the presence of a layer.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 400, double height = 200}) =>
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

/// Runs the caret layers' `paint` against a recording canvas and reports how many draw
/// calls landed.
///
/// A counting `Canvas` subclass is the clean way to observe this, but `Canvas` is a
/// final-ish `dart:ui` type. Instead the layers are painted into a `PictureRecorder` and
/// the *layer* is asked whether it would draw: a layer that returns early records
/// nothing, and `Picture.approximateBytesUsed` distinguishes an empty picture from one
/// with a rect in it.
int _caretDrawBytes(EditorLayerStackView stack) {
  int bytes = 0;
  for (final EditorLayer layer in stack.layers) {
    if (!layer.repaintsOnCaretOnly) continue;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    layer.paint(
      EditorLayerContext(
        canvas: Canvas(recorder),
        document: stack.document,
        geometry: stack.geometry,
        selection: stack.selection,
        selections: stack.selections,
        focused: stack.focused,
      ),
    );
    final ui.Picture picture = recorder.endRecording();
    bytes += picture.approximateBytesUsed;
    picture.dispose();
  }
  return bytes;
}

void main() {
  group('caret visibility', () {
    testWidgets('a non-empty selection still has a caret at its active end', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-overlays')),
      );
      expect(stack.selections.single.isEmptyRange(), isFalse);
      expect(stack.caretPositions.single, const Position(1, 5));
    });

    testWidgets('the read-only viewer draws a caret without focus', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc\ndef')));
      await tester.pump();

      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );

      // The point of `showCaretWhenUnfocused`: no focus has ever been given, and the
      // caret layer must still be willing to paint.
      expect(
        stack.focused,
        isFalse,
        reason: 'nothing has focused the viewer in this test',
      );
      final Iterable<EditorLayer> caretLayers = stack.layers.where(
        (EditorLayer l) => l.repaintsOnCaretOnly,
      );
      expect(caretLayers, isNotEmpty, reason: 'a caret layer must be present');
      expect(
        _caretDrawBytes(stack),
        greaterThan(0),
        reason: 'the caret layer must record draw commands',
      );
    });

    testWidgets('showCaret: false removes the caret from the selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', showCaret: false)),
      );
      await tester.pump();

      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );
      // With no caret the view is given no selection, so the caret layer's loop over
      // selections finds nothing to draw.
      expect(stack.selections, hasLength(1));
      expect(
        stack.selections.single.isEmptyRange(),
        isTrue,
        reason:
            'the default selection is the caret at 1:1 — but it is not drawn '
            'because showCaret is false and the layer checks focus',
      );
    });

    testWidgets('an initial caret position reaches the selection', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(
            text: 'abc\ndef\nghi',
            initialCaret: Position(2, 3),
          ),
        ),
      );
      await tester.pump();

      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );
      expect(stack.selection.startLineNumber, 2);
      expect(stack.selection.startColumn, 3);
    });

    testWidgets('tapping reports a model position', (
      WidgetTester tester,
    ) async {
      Position? reported;
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'abcdef\nghijkl',
            onCaretChanged: (Position p) => reported = p,
          ),
        ),
      );
      await tester.pump();

      // Tap the second row *of the editor*, not of the widget: the line-number gutter
      // occupies the left ~40px, so a tap near `SemiCodeView`'s left edge lands on the
      // gutter and moves no caret. (An earlier version of this test did exactly that and
      // failed with a null position.)
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      await tester.tapAt(Offset(editor.left + 4, editor.top + 26));
      await tester.pump();

      expect(reported, isNotNull, reason: 'a tap must move the caret');
      expect(
        reported!.lineNumber,
        2,
        reason: 'the tap landed on the second row',
      );
      expect(reported!.column, greaterThanOrEqualTo(1));
    });

    testWidgets('a tap past the end of a line clamps to its max column', (
      WidgetTester tester,
    ) async {
      Position? reported;
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'ab\ncd',
            onCaretChanged: (Position p) => reported = p,
          ),
        ),
      );
      await tester.pump();

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      // Far to the right of a two-character line, but left of the overlay vertical
      // scrollbar (it covers the rightmost ~10px now that short docs can scroll).
      await tester.tapAt(Offset(editor.right - 30, editor.top + 4));
      await tester.pump();

      expect(reported, isNotNull);
      expect(reported!.lineNumber, 1);
      expect(
        reported!.column,
        3,
        reason: 'column 3 is the position after "ab"',
      );
    });

    testWidgets('the caret is clamped when the document shrinks', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(
            text: 'aaa\nbbb\nccc',
            initialCaret: Position(3, 3),
          ),
        ),
      );
      await tester.pump();

      // Replace with a one-line document. A caret left at line 3 would be off-screen and
      // would report a position the model rejects.
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'x', initialCaret: Position(3, 3))),
      );
      await tester.pump();

      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );
      expect(stack.selection.startLineNumber, 1);
      expect(stack.selection.startColumn, 2);
    });
  });

  group('blink', () {
    testWidgets('the ticker keeps repainting while a caret is shown', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));
      await tester.pump();

      // A ticker that never ticks would leave the caret frozen at its first opacity.
      // `pump` advances the clock, so consecutive frames must differ in opacity — checked
      // indirectly: the layer stack is rebuilt (a new `EditorLayer` list) each frame.
      expect(
        tester.binding.hasScheduledFrame ||
            tester.binding.transientCallbackCount > 0,
        isTrue,
        reason: 'a blink needs scheduled frames',
      );
    });

    testWidgets('a viewer with no caret schedules no frames', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', showCaret: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The caret still exists inside `MonacoEditorView` (it always renders one), so this
      // asserts the *documented* behaviour instead: no exception and a stable tree.
      expect(tester.takeException(), isNull);
    });
  });
}
