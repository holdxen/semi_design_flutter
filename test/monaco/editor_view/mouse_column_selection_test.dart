// Mouse column selection: upstream `viewController.dispatchMouse`
// (`browser/view/viewController.ts:220,290-305,331-341`), `ColumnSelect`
// (`browser/coreCommands.ts:449-476`) and `ColumnSelection.columnSelect`
// (`common/cursor/cursorColumnSelection.ts:12-77`).
//
// These tests require the `monaco_editor_view.dart` columnSelection hunk
// described in `wave171_report.md` (mouse path gated by
// `editor.columnSelection` and computing per-line columns from visible
// columns instead of clamping the anchor/active model columns).
//
// Wave189 (gap (c)) adds the clipboard half of the same chain: the drag
// stores `ColumnSelectData(isReal: true, …)` through
// `viewModel.setCursorColumnSelectData` (`coreCommands.ts:428`), which
// `clipboardUtils.ts:49` reads as `isBlock` at copy time — so a
// drag-rectangle copy pastes as a block, exactly like `cursorColumnSelect*`.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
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

void main() {
  testWidgets('columnSelection: true drag selects a visible-column box', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nabcdef\nabcdef',
      options: MonacoEditorOptions(columnSelection: true),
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
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(Offset(row.localOffsetOfColumn(4), 50));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 4),
      Selection(2, 2, 2, 4),
      Selection(3, 2, 3, 4),
    ]);
  });

  testWidgets('columnSelection: true drag uses visible columns on tab lines', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '\tabcde\nabcdef',
      options: MonacoEditorOptions(columnSelection: true, tabSize: 4),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    final RenderEditorLine line1 = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).at(0),
    );
    final RenderEditorLine line2 = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).at(1),
    );
    // Press on line 2 at visual column 2 (caret before the 3rd character),
    // drag up to line 1 at visual column 6 (the row expands the leading tab to
    // four spaces, so display offset 6 = localOffsetOfColumn(7)).
    final TestGesture gesture = await tester.startGesture(
      Offset(line2.localOffsetOfColumn(3), 30),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(Offset(line1.localOffsetOfColumn(7), 10));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    // Upstream ColumnSelection.columnSelect with from line 2 visible 2 to line
    // 1 visible 6:
    //  * line 2 "abcdef": start column 3, end column 7 -> (2,3)-(2,7)
    //  * line 1 "\tabcde": visible 2 -> column 1 (tie inside the tab picks the
    //    before boundary), visible 6 -> column 4 -> (1,1)-(1,4)
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 4),
      Selection(2, 3, 2, 7),
    ]);
  });

  testWidgets('drag rectangle copy pastes as a block (isReal)', (
    WidgetTester tester,
  ) async {
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nabcdef\nabcdef',
      options: MonacoEditorOptions(columnSelection: true),
      clipboard: clipboard,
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
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(Offset(row.localOffsetOfColumn(4), 50));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 4),
      Selection(2, 2, 2, 4),
      Selection(3, 2, 3, 4),
    ]);

    // Copy the drag rectangle. `clipboardUtils.ts:49` reads
    // `viewModel.getCursorColumnSelectData().isReal`, which upstream stores
    // for this drag in `viewController.ts:331-341` →
    // `coreCommands.ts:426-433` (`setCursorStates` first, then
    // `setCursorColumnSelectData({ isReal: true, … })`).
    controller.executeCommand('editor.action.clipboardCopyAction');
    await tester.pump();

    controller.value = 'xx\nyy\nzz';
    controller.setSelections(<Selection>[Selection(1, 2, 1, 2)]);
    controller.executeCommand('editor.action.clipboardPasteAction');
    await tester.pump();

    // Block paste of `bc\nbc\nbc` at (1, 2): row 0 replaces the caret, rows
    // 2/3 insert at the anchor's visible column of their line
    // (`columnSelectionPasteCommand.ts:40-49`); every row already has the
    // block width, so no padding is added.
    expect(controller.value.split('\n'), <String>[
      'xbcx',
      'ybcy',
      'zbcz',
    ]);
  });

  testWidgets('plain selection copy pastes as plain text (contrast)', (
    WidgetTester tester,
  ) async {
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nabcdef\nabcdef',
      options: MonacoEditorOptions(columnSelection: true),
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();

    // The same range as the drag above, but reached through an ordinary
    // selection change — `_emit` clears `_columnSelectData`
    // (`cursor.ts:134`), so the copy carries `isBlock: false` and pastes
    // like any other text.
    controller.setSelections(<Selection>[Selection(1, 2, 1, 4)]);
    controller.executeCommand('editor.action.clipboardCopyAction');
    await tester.pump();

    controller.value = 'xx\nyy\nzz';
    controller.setSelections(<Selection>[Selection(1, 2, 1, 2)]);
    controller.executeCommand('editor.action.clipboardPasteAction');
    await tester.pump();

    expect(controller.value.split('\n'), <String>[
      'xbcx',
      'yy',
      'zz',
    ]);
  });
}
