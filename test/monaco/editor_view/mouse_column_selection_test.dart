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
import 'package:semi_design_flutter/src/monaco/cursor_columns.dart';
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

  group('MouseTarget mouse column (mouseTarget.ts:413,466-472,866-872)', () {
    test('the static _getMouseColumn oracle (mouseTarget.ts:866-872)', () {
      // 1-based, exactly like `MouseTargetFactory._getMouseColumn`: negative
      // offsets answer 1, otherwise `Math.round(offset / typicalWidth) + 1`.
      expect(mouseTargetMouseColumn(-5, 8), 1);
      expect(mouseTargetMouseColumn(0, 8), 1);
      expect(mouseTargetMouseColumn(4, 8), 2); // round(0.5) -> 1, +1
      expect(mouseTargetMouseColumn(8, 8), 2); // round(1) -> 1, +1
      expect(mouseTargetMouseColumn(12, 8), 3); // round(1.5) -> 2, +1
      expect(mouseTargetMouseColumn(83, 8), 11); // round(10.375) -> 10, +1
      expect(mouseTargetMouseColumn(84, 8), 12); // round(10.5) -> 11, +1
    });

    testWidgets(
      'drag active end past the end of a line shorter than the click',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abcdef\nab',
          options: MonacoEditorOptions(columnSelection: true),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller));
        await tester.pump();
        final RenderEditorLine line1 = tester.renderObject<RenderEditorLine>(
          find.byType(EditorLineWidget).at(0),
        );
        // Press on line 1 at visible column 1 (model column 2), then drag to
        // x = 44 = 5.5 typical-width cells (charWidth 8) on line 2 — well past
        // "ab", whose rendered width is 2 cells (16px).
        final TestGesture gesture = await tester.startGesture(
          Offset(line1.localOffsetOfColumn(2), 10),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryButton,
        );
        await gesture.moveTo(const Offset(44, 30));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        // Upstream hit-tests past the line width to CONTENT_EMPTY at
        // (2, lineMaxColumn) (`mouseTarget.ts:754-770`), whose mouse column is
        // the raw typical-width cell column
        // `round(44 / 8) + 1 = 7` (`mouseTarget.ts:866-872`); `ColumnSelect`
        // converts it back with `- 1` (`coreCommands.ts:471`), so the active
        // end is visible column 6 — NOT the line's own end (visible 2) and not
        // a per-glyph clamp.
        //  * line 1 "abcdef": visible 1..6 -> (1,2)-(1,7)
        //  * line 2 "ab": visible 1..6 -> start column 2, end clamped to the
        //    line end -> (2,2)-(2,3)
        expect(controller.selections, <Selection>[
          Selection(1, 2, 1, 7),
          Selection(2, 2, 2, 3),
        ]);
      },
    );
  });
}
