// The controller-backed path of MonacoEditorView: keyboard commands, selection
// publishing and controller → view synchronisation. The legacy (no controller)
// path stays covered by the existing keyboard/selection tests.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kMiddleMouseButton, kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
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

Future<void> _focus(WidgetTester tester) async {
  tester
      .widgetList<Focus>(find.byType(Focus))
      .lastWhere((Focus f) => f.canRequestFocus)
      .focusNode
      ?.requestFocus();
  await tester.pump();
}

Range _paintedRange(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.selection;
}

void main() {
  testWidgets('arrow keys dispatch commands on the controller', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await _focus(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 2)),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 2, 1, 3));
    expect(_paintedRange(tester), Range(1, 2, 1, 3));
  });

  testWidgets('ctrl+A selects all through the keybinding table', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await _focus(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 1, 2, 4));
  });

  testWidgets('external controller selection changes repaint the view', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await _focus(tester);

    controller.setSelections(<Selection>[Selection(2, 1, 2, 3)]);
    await tester.pump();
    expect(_paintedRange(tester), Range(2, 1, 2, 3));
  });

  testWidgets('Alt+click adds a cursor without replacing the existing one', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    expect(controller.selections, hasLength(1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tapAt(const Offset(4, 24));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(controller.selections.length, 2);
    expect(controller.selections[1].getPosition().lineNumber, 2);
  });

  testWidgets('Alt+drag creates a column selection across lines', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef\nghi',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );
    final TestGesture gesture = await tester.startGesture(
      Offset(row.localOffsetOfColumn(2), 10),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(Offset(row.localOffsetOfColumn(3), 50));
    await tester.pump();
    await gesture.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();

    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      Selection(2, 2, 2, 3),
      Selection(3, 2, 3, 3),
    ]);
  });

  testWidgets('Middle-button drag creates a column selection by default', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef\nghi',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );
    final TestGesture gesture = await tester.startGesture(
      Offset(row.localOffsetOfColumn(2), 10),
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await gesture.moveTo(Offset(row.localOffsetOfColumn(3), 50));
    await tester.pump();
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      Selection(2, 2, 2, 3),
      Selection(3, 2, 3, 3),
    ]);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('mouse selection is published to the controller', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    // Click on the first character cell of the content.
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
  });
}
