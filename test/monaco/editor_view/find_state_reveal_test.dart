// `FindReplaceState.isRevealed` / `isReplaceRevealed` (`findController.ts`'s
// state) are what the multicursor session and the find widget read. The port
// keeps the widget on the view, so `FindController` now mirrors the view's
// visibility (`setRevealed`/`setReplaceRevealed`, notifying listeners like
// upstream `_state.change({ isRevealed }, …)`), and the controller publishes
// it (`findController`, the port's `CommonFindController.get(editor)`).
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 500, height: 240, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets('opening the find bar reveals the find state', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo foo',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller)),
    );
    await tester.pump();
    final FindController? findController = controller.findController;
    expect(findController, isNotNull);
    expect(findController!.isRevealed, isFalse);
    expect(findController.isReplaceRevealed, isFalse);

    // `actions.find` opens the find bar (`CommonFindController._start`).
    expect(controller.executeCommand('actions.find'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(findController.isRevealed, isTrue);
    expect(findController.isReplaceRevealed, isFalse);

    // Toggling replace expands the replace row (`isReplaceRevealed`).
    await tester.tap(find.byKey(const ValueKey<String>('monaco-find-toggle-replace')));
    await tester.pump();
    expect(findController.isReplaceRevealed, isTrue);

    // Escape closes the bar (`_closeFind`).
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(findController.isRevealed, isFalse);
    expect(findController.isReplaceRevealed, isFalse);
  });

  testWidgets('setRevealed notifies listeners like upstream state changes', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    final FindController findController = controller.findController!;
    final List<String> events = <String>[];
    findController.addListener(() => events.add('changed'));
    expect(events, isEmpty);
    findController.setRevealed(true);
    expect(events, <String>['changed']);
    // No-op when the value does not change (upstream `change` skips equal
    // values).
    findController.setRevealed(true);
    expect(events, <String>['changed']);
    findController.setReplaceRevealed(true);
    expect(events, <String>['changed', 'changed']);
  });
}
