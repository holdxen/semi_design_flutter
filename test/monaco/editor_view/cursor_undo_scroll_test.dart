// Widget-level wiring tests for `contrib/cursorUndo` scroll restoration.
//
// Upstream `CursorUndoRedoController` stores the editor's `scrollTop` /
// `scrollLeft` with every cursor history element and restores them in
// `_applyState` (`editor.setSelections(...); editor.setScrollPosition(...)`).
// `SemiCodeEditor` and `MonacoEditorView` attach the scroll hooks to the
// controller; these tests exercise that wiring through the real widgets.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

String _longDocument() =>
    List<String>.generate(80, (int i) => 'line $i content').join('\n');

void main() {
  testWidgets('SemiCodeEditor restores the scroll offset on cursorUndo', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _longDocument(),
    );
    final EditorScrollState scroll = EditorScrollState(scrollTop: 200);
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    expect(scroll.maxScrollTop, greaterThan(0));
    // Keep the editor scrolled away from the caret so the history entry
    // records a non-zero scroll offset and the view's reveal moves it back.
    scroll.setScrollPosition(top: 200);
    await tester.pump();
    expect(scroll.scrollTop, 200);

    controller.executeCommand('cursorRight');
    await tester.pump();
    expect(controller.primarySelection.getPosition(), const Position(1, 2));

    // The view scrolled the caret into view after the selection change; the
    // history entry captured the pre-change scroll offset (200).
    expect(scroll.scrollTop, 0);

    controller.executeCommand('cursorUndo');
    await tester.pump();
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
    expect(scroll.scrollTop, 200);

    controller.executeCommand('cursorRedo');
    await tester.pump();
    expect(controller.primarySelection.getPosition(), const Position(1, 2));
    expect(scroll.scrollTop, 0);
  });
}
