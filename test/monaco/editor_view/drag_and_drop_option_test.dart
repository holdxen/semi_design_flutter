// `editor.dragAndDrop` at the drag start point.
//
// Upstream arms text dragging in `mouseHandler.ts` `MouseHandler.start`:
//
// ```ts
// if (!options.get(EditorOption.readOnly)
//     && options.get(EditorOption.dragAndDrop)
//     && !options.get(EditorOption.columnSelection)
//     && !this._mouseState.altKey // we don't support multiple mouse
//     && e.detail < 2 // only single click on a selection can work
//     && !this._isActive
//     && !this._currentSelection.isEmpty() // we don't drag single cursor
//     && (position.type === MouseTargetType.CONTENT_TEXT) // single click on text
//     && position.position && this._currentSelection.containsPosition(position.position)
// ) {
//     this._mouseState.isDragAndDrop = true;
// ```
//
// This port arms its own text drag at the same press, so every term of that
// gate is exercised here: the default (true) moves the selected text, and each
// disjunct that upstream refuses keeps the press a selection drag.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Widget _view(MonacoEditorController controller) => _host(
  MonacoEditorView(
    document: controller.model,
    controller: controller,
    metrics: _metrics,
    textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
    colors: EditorLayerPalettes.light,
  ),
);

/// The first painted row, which is the first model line here.
RenderEditorLine _firstRow(WidgetTester tester) =>
    tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );

/// Presses [fromColumn] of line 1 and drags to [toColumn], with the mouse.
///
/// `kPrimaryButton` and `PointerDeviceKind.mouse` matter: a touch gesture
/// takes the `_pendingTouchTap` path and never reaches the drag-and-drop gate.
Future<void> _mouseDrag(
  WidgetTester tester, {
  required int fromColumn,
  required int toColumn,
}) async {
  final RenderEditorLine row = _firstRow(tester);
  final TestGesture gesture = await tester.startGesture(
    Offset(row.localOffsetOfColumn(fromColumn), 10),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await gesture.moveTo(Offset(row.localOffsetOfColumn(toColumn), 10));
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

/// Lets real time pass so the next press is past `_multiClickInterval`.
///
/// The view's click counter compares `DateTime.now()`, which fake time cannot
/// advance, so this must run outside the fake-async zone.
Future<void> _waitPastMultiClickInterval(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 450)),
  );
}

void main() {
  testWidgets('dragAndDrop defaults to true: a drag on a selection moves it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    // Presses at column 3, which is inside the characters of columns 2..5.
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
    expect(MonacoEditorOptions.defaults.dragAndDrop, isTrue);

    await _mouseDrag(tester, fromColumn: 3, toColumn: 10);

    // Upstream `DragAndDropCommand.getEditOperations` for a move: the selected
    // text is removed and re-inserted at the target; `computeCursorState`
    // selects the inserted text.
    expect(controller.value, 'aefghibcdjkl');
    expect(controller.primarySelection, Selection(1, 7, 1, 10));
  });

  testWidgets('dragAndDrop: false keeps the press a selection drag', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
      options: MonacoEditorOptions.defaults.copyWith(dragAndDrop: false),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    await _mouseDrag(tester, fromColumn: 3, toColumn: 10);

    expect(controller.value, 'abcdefghijkl', reason: 'no text may move');
    expect(
      controller.primarySelection,
      Selection(1, 3, 1, 10),
      reason: 'the drag selects from the press point instead',
    );
  });

  testWidgets('a read-only editor never arms a text drag', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
      options: MonacoEditorOptions.defaults.copyWith(readOnly: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    await _mouseDrag(tester, fromColumn: 3, toColumn: 10);

    expect(controller.value, 'abcdefghijkl');
    expect(controller.primarySelection, Selection(1, 3, 1, 10));
  });

  testWidgets('columnSelection: true never arms a text drag', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
      options: MonacoEditorOptions.defaults.copyWith(columnSelection: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    await _mouseDrag(tester, fromColumn: 3, toColumn: 10);

    expect(controller.value, 'abcdefghijkl');
  });

  testWidgets('Alt is the multi-cursor modifier: Alt+drag never moves text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await _mouseDrag(tester, fromColumn: 3, toColumn: 10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();

    expect(controller.value, 'abcdefghijkl');
  });

  testWidgets('a press that continues a multi-click never moves text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef ghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    // Double-click column 3: `_handleTapDown` counts to 2 and selects the word
    // `abcdef` (columns 1..7), leaving a non-empty selection behind.
    final RenderEditorLine row = _firstRow(tester);
    await tester.tapAt(Offset(row.localOffsetOfColumn(3), 10));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tapAt(Offset(row.localOffsetOfColumn(3), 10));
    expect(controller.primarySelection, Selection(1, 1, 1, 7));

    // `e.detail >= 2` on the double-click's follow-up press: no text drag.
    await _mouseDrag(tester, fromColumn: 3, toColumn: 12);
    expect(controller.value, 'abcdef ghijkl');
  });

  testWidgets('a drag after the multi-click interval moves the text again', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef ghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    // The same double-click, then a press outside the 400ms multi-click
    // interval: a fresh single click on the word selection drags it.
    final RenderEditorLine row = _firstRow(tester);
    await tester.tapAt(Offset(row.localOffsetOfColumn(3), 10));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tapAt(Offset(row.localOffsetOfColumn(3), 10));
    await _waitPastMultiClickInterval(tester);
    expect(controller.primarySelection, Selection(1, 1, 1, 7));

    await _mouseDrag(tester, fromColumn: 3, toColumn: 12);
    expect(controller.value, ' ghijabcdefkl');
  });
}
