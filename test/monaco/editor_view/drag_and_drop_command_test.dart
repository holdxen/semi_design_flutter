// `DragAndDropCommand` semantics (`src/vs/editor/contrib/dnd/browser/
// dragAndDropCommand.ts`) and the `_onEditorMouseDrop` conditions that decide
// whether the command runs at all.
//
// ```ts
// public getEditOperations(model, builder) {
//     const text = model.getValueInRange(this.selection);
//     if (!this.copy) builder.addEditOperation(this.selection, null);
//     builder.addEditOperation(new Range(target..., target...), text);
//     ...
// }
// ```
//
// A move deletes the dragged selection and re-inserts it at the target; a copy
// (`copy: true`) only inserts. `computeCursorState` returns the selection of
// the inserted text, so the dropped block stays selected.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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

RenderEditorLine _firstRow(WidgetTester tester) =>
    tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );

/// Presses [fromColumn] of line 1 with the mouse.
Future<TestGesture> _press(
  WidgetTester tester, {
  required int fromColumn,
}) async {
  final RenderEditorLine row = _firstRow(tester);
  return tester.startGesture(
    Offset(row.localOffsetOfColumn(fromColumn), 10),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
}

/// Moves an open gesture to [column] of line 1.
Future<void> _moveTo(
  WidgetTester tester,
  TestGesture gesture, {
  required int column,
}) async {
  final RenderEditorLine row = _firstRow(tester);
  await gesture.moveTo(Offset(row.localOffsetOfColumn(column), 10));
  await tester.pump();
}

/// `dnd.ts` `hasTriggerModifier`: Alt on macOS, Ctrl elsewhere.
LogicalKeyboardKey get _triggerKey =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.altLeft
    : LogicalKeyboardKey.controlLeft;

void main() {
  testWidgets('a move applies the drop edit and undoes as one step', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    // Drag `bcd` (columns 2..5) from column 3 to column 10.
    final TestGesture gesture = await _press(tester, fromColumn: 3);
    await _moveTo(tester, gesture, column: 10);
    await gesture.up();
    await tester.pump();

    expect(controller.value, 'aefghibcdjkl');
    expect(
      controller.primarySelection,
      Selection(1, 7, 1, 10),
      reason: '`computeCursorState` selects the inserted text',
    );

    // `_onEditorMouseDrop` pushes an undo stop around the command.
    controller.undo();
    await tester.pump();
    expect(controller.value, 'abcdefghijkl');
    controller.redo();
    await tester.pump();
    expect(controller.value, 'aefghibcdjkl');
  });

  testWidgets('the trigger modifier duplicates the text (copy, not move)', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    // `mouseHandler.start` refuses a drag while Alt is already down, so the
    // trigger is pressed *during* the drag, exactly like `_modifierPressed`.
    final TestGesture gesture = await _press(tester, fromColumn: 3);
    await _moveTo(tester, gesture, column: 10);
    await tester.sendKeyDownEvent(_triggerKey);
    await gesture.up();
    await tester.sendKeyUpEvent(_triggerKey);
    await tester.pump();

    expect(controller.value, 'abcdefghibcdjkl', reason: 'the source stays');
    expect(controller.primarySelection, Selection(1, 10, 1, 13));

    controller.undo();
    await tester.pump();
    expect(controller.value, 'abcdefghijkl');
  });

  testWidgets('a plain drop inside the dragged selection is a no-op', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 13)]);

    final TestGesture gesture = await _press(tester, fromColumn: 3);
    await _moveTo(tester, gesture, column: 8);
    await gesture.up();
    await tester.pump();

    expect(controller.value, 'abcdefghijkl');
    expect(
      controller.primarySelection,
      Selection(1, 2, 1, 13),
      reason: '`_onEditorMouseDrop` runs no command, so the selection stays',
    );
  });

  testWidgets('a copy drop inside the selection (not beside it) is a no-op', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 13)]);

    final TestGesture gesture = await _press(tester, fromColumn: 3);
    await _moveTo(tester, gesture, column: 8);
    await tester.sendKeyDownEvent(_triggerKey);
    await gesture.up();
    await tester.sendKeyUpEvent(_triggerKey);
    await tester.pump();

    expect(controller.value, 'abcdefghijkl');
  });

  testWidgets('a copy drop beside the selection inserts next to it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    // Column 5 is the selection end: "we allow users to paste content beside
    // the selection".
    final TestGesture gesture = await _press(tester, fromColumn: 3);
    await _moveTo(tester, gesture, column: 10);
    await _moveTo(tester, gesture, column: 5);
    await tester.sendKeyDownEvent(_triggerKey);
    await gesture.up();
    await tester.sendKeyUpEvent(_triggerKey);
    await tester.pump();

    expect(controller.value, 'abcdbcdefghijkl');
    expect(controller.primarySelection, Selection(1, 5, 1, 8));
  });
}
