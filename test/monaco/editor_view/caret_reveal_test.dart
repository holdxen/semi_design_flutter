import 'package:flutter/widgets.dart';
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
      child: SizedBox(width: 400, height: 120, child: child),
    ),
  ),
);

void main() {
  testWidgets('a controller selection change scrolls the caret into view', (
    WidgetTester tester,
  ) async {
    final String text = List<String>.generate(80, (i) => 'line $i').join('\n');
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    expect(scroll.scrollTop, 0);

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(70, 1)),
    ]);
    await tester.pump();
    expect(scroll.scrollTop, greaterThan(0));

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    expect(scroll.scrollTop, 0);
  });
}
