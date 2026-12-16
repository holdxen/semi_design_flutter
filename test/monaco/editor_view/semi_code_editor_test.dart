// M1 skeleton behaviour of SemiCodeEditor: controller-driven selection,
// programmatic text updates, callbacks, ownership and internal/external
// controller modes. Text input/IME is intentionally absent until M2.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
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

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

void main() {
  testWidgets('renders rows and a gutter from the internal controller', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const SemiCodeEditor(text: 'one\ntwo')));
    await tester.pump();
    expect(_rowCount(tester), 2);
    expect(find.byKey(const ValueKey<String>('editor-line-number-gutter')),
        findsOneWidget);
  });

  testWidgets('internal text prop updates edit the same document', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const SemiCodeEditor(text: 'one')));
    await tester.pump();
    expect(_rowCount(tester), 1);

    await tester.pumpWidget(_host(const SemiCodeEditor(text: 'one\ntwo\nthree')));
    await tester.pump();
    expect(_rowCount(tester), 3);
  });

  testWidgets('options control the gutter', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const SemiCodeEditor(
      text: 'one',
      options: MonacoEditorOptions(lineNumbers: false),
    )));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('editor-line-number-gutter')),
        findsNothing);

    await tester.pumpWidget(_host(const SemiCodeEditor(
      text: 'one',
      options: MonacoEditorOptions(lineNumbers: true),
    )));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('editor-line-number-gutter')),
        findsOneWidget);
  });

  testWidgets('external controller drives selection callbacks and keys', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc\ndef');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final List<Selection> primaryChanges = <Selection>[];
    final List<List<Selection>> allChanges = <List<Selection>>[];
    final List<bool> focusChanges = <bool>[];

    await tester.pumpWidget(_host(SemiCodeEditor(
      controller: controller,
      focusNode: focus,
      onSelectionChanged: primaryChanges.add,
      onSelectionsChanged: allChanges.add,
      onFocusChanged: focusChanges.add,
    )));
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(controller.primarySelection,
        Selection.collapsed(const Position(1, 2)));
    expect(primaryChanges.last, Selection.collapsed(const Position(1, 2)));
    expect(allChanges.last, <Selection>[Selection.collapsed(const Position(1, 2))]);
    expect(focusChanges, isNotEmpty);
    expect(focusChanges.last, isTrue);
  });

  testWidgets('programmatic value changes do not call onChanged, user undo does', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final List<String> changed = <String>[];

    await tester.pumpWidget(_host(SemiCodeEditor(
      controller: controller,
      focusNode: focus,
      onChanged: changed.add,
    )));
    await tester.pump();

    controller.value = 'abcd';
    await tester.pump();
    expect(changed, isEmpty);
    expect(_rowCount(tester), 1);

    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.value, 'abc');
    expect(changed, <String>['abc']);
  });

  group('input bridge', inputTests);

  testWidgets('an external controller is not disposed with the widget', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    addTearDown(controller.dispose);

    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    await tester.pumpWidget(_host(const SizedBox()));
    // The controller still works after the widget is gone.
    controller.value = 'xyz';
    expect(controller.value, 'xyz');
  });
}

// --- M2 input bridge -------------------------------------------------------

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus, {
  ValueChanged<String>? onChanged,
}) async {
  await tester.pumpWidget(_host(SemiCodeEditor(
    controller: controller,
    focusNode: focus,
    onChanged: onChanged,
  )));
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(WidgetTester tester, String text, {int? caret, TextRange? composing}) {
  final TextSelection selection = TextSelection.collapsed(
    offset: caret ?? text.length,
  );
  tester.testTextInput.updateEditingValue(TextEditingValue(
    text: text,
    selection: selection,
    composing: composing ?? TextRange.empty,
  ));
}

void inputTests() {
  testWidgets('platform text input edits the controller and fires onChanged', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final List<String> changed = <String>[];

    await _pumpEditor(tester, controller, focus, onChanged: changed.add);
    _input(tester, 'abcX', caret: 4);
    await tester.pump();

    expect(controller.value, 'abcX');
    expect(controller.primarySelection.getPosition().lineNumber, 1);
    expect(controller.primarySelection.getPosition().column, 5);
    expect(changed, <String>['abcX']);
  });

  testWidgets('composition applies preedit text and commits as one undo step', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'abcni', caret: 5, composing: const TextRange(start: 3, end: 5));
    await tester.pump();
    expect(controller.value, 'abcni');

    _input(tester, 'abc你', caret: 4);
    await tester.pump();
    expect(controller.value, 'abc你');

    // The preedit and the commit belong to the same undo element.
    controller.undo();
    expect(controller.value, 'abc');
  });

  testWidgets('a cancelled composition restores the pre-composition text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'abcni', caret: 5, composing: const TextRange(start: 3, end: 5));
    await tester.pump();
    expect(controller.value, 'abcni');

    // The platform cancels: the original text comes back without a commit.
    _input(tester, 'abc', caret: 3);
    await tester.pump();
    expect(controller.value, 'abc');
    expect(controller.primarySelection.getPosition().lineNumber, 1);
    expect(controller.primarySelection.getPosition().column, 4);
  });

  testWidgets('consecutive typing undoes as one group and a caret move splits it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'abcd', caret: 4);
    await tester.pump();
    _input(tester, 'abcde', caret: 5);
    await tester.pump();
    expect(controller.value, 'abcde');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    // The caret move closed the typing group; one undo removes both letters.
    controller.undo();
    expect(controller.value, 'abc');
  });

  testWidgets('newline action uses the language auto-indent', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (x) {',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 9)),
    ]);

    await _pumpEditor(tester, controller, focus);
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(controller.value, 'if (x) {\n    ');
    expect(controller.primarySelection.getPosition(), const Position(2, 5));
  });

  testWidgets('auto-closing pairs insert the closing token and keep the caret inside', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'if (x) ', languageId: 'dart');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 8)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'if (x) {', caret: 8);
    await tester.pump();
    expect(controller.value, 'if (x) {}');
    expect(controller.primarySelection.getPosition(), const Position(1, 9));
  });

  testWidgets('typing over an existing closing token skips it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'if (x) {}', languageId: 'dart');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 9)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'if (x) {}}', caret: 9);
    await tester.pump();
    expect(controller.value, 'if (x) {}');
    expect(controller.primarySelection.getPosition(), const Position(1, 10));
  });

  testWidgets('backspace between an auto-closed pair removes both characters', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: '()', languageId: 'dart');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, ')', caret: 0);
    await tester.pump();
    expect(controller.value, '');
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
  });

  testWidgets('typing an opening token over a selection wraps it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc', languageId: 'dart');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);

    await _pumpEditor(tester, controller, focus);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '(',
      selection: TextSelection.collapsed(offset: 1),
    ));
    await tester.pump();
    expect(controller.value, '(abc)');
    expect(controller.primarySelection.getPosition(), const Position(1, 5));
  });

  testWidgets('read-only controllers do not open a text input connection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: const MonacoEditorOptions(readOnly: true),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(_host(SemiCodeEditor(
      controller: controller,
      focusNode: focus,
    )));
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);

    controller.options = controller.options.copyWith(readOnly: false);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('newline TextInputAction inserts a line break', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);

    await _pumpEditor(tester, controller, focus);
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(controller.value, 'ab\n');
    expect(controller.primarySelection.getPosition().lineNumber, 2);
  });
}
