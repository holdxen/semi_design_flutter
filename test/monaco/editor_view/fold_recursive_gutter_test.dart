// `FoldingController.onEditorMouseDown` (`folding.ts:493-502`): a gutter click
// with `recursive` (`e.event.middleButton || e.event.shiftKey`) first collects
// the children sharing the target's state; if the target is collapsed, or not
// recursive, or no children were collected, the target is toggled too. This pins
// the port's recursive gutter toggle (Shift held).
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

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

int _rowCount(WidgetTester tester) =>
    tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget)).length;

Finder _toggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

void main() {
  testWidgets('shift+click folds only the children first, then the parent', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf',
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    addTearDown(controller.dispose);
    // Nested regions: outer (1-6) with children (2-3) and (4-5).
    await tester.pumpWidget(
      _host(SemiCodeEditor(
        controller: controller,
        foldingRegions: <FoldingRegion>[
          const FoldingRegion(startLine: 1, endLine: 6),
          const FoldingRegion(startLine: 2, endLine: 3),
          const FoldingRegion(startLine: 4, endLine: 5),
        ],
      )),
    );
    await tester.pump();
    expect(_rowCount(tester), 6);

    // Shift held + click the outer toggle (line 1): upstream collects the
    // expanded children (2-3, 4-5) and, since children were collected, does
    // NOT toggle the parent — only the children collapse.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(_toggle(1));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // Children (2-3, 4-5) collapse: their heads (lines 2, 4) stay visible
    // alongside the parent's head (line 1) and tail (line 6) — 4 rows.
    expect(_rowCount(tester), 4);

    // Shift held + click again: all children are already folded, so upstream
    // also toggles the parent — the outer region collapses too.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(_toggle(1));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_rowCount(tester), 1);
  });

  testWidgets('a plain click toggles only the target', (WidgetTester tester) async {
    final controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf',
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(
        controller: controller,
        foldingRegions: <FoldingRegion>[
          const FoldingRegion(startLine: 1, endLine: 6),
          const FoldingRegion(startLine: 2, endLine: 3),
        ],
      )),
    );
    await tester.pump();
    expect(_rowCount(tester), 6);

    // No shift: the target alone toggles (the outer folds; its children hide
    // with it).
    await tester.tap(_toggle(1));
    await tester.pump();
    expect(_rowCount(tester), 1);
  });
}
