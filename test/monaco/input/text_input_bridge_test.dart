// Platform input-bridge parity tests: auto-closing delete/overtype semantics,
// surrounding pairs, overtype ordering, multi-cursor overtype and composition
// end auto-closing (E2, E3, E10, E15).
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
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

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus,
) async {
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(
  WidgetTester tester,
  String text, {
  int? caret,
  TextRange? composing,
}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: composing ?? TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  testWidgets('backspace between a user-typed pair deletes one character only', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '()',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, controller, focus);
    _input(tester, ')', caret: 0);
    await tester.pump();
    expect(controller.value, ')');
    expect(controller.primarySelection, caret(1, 1));

    // The same backspace deletes both characters when the pair was inserted
    // by the editor's auto-closing.
    final MonacoEditorController auto = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode autoFocus = FocusNode();
    addTearDown(auto.dispose);
    addTearDown(autoFocus.dispose);
    await _pumpEditor(tester, auto, autoFocus);
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(auto.value, '()');
    expect(auto.primarySelection, caret(1, 2));
    _input(tester, ')', caret: 0);
    await tester.pump();
    expect(auto.value, '');
    expect(auto.primarySelection, caret(1, 1));
  });

  testWidgets('autoClosingOvertype auto skips only editor-inserted close chars', (
    WidgetTester tester,
  ) async {
    // User-typed pair: second ')' is inserted instead of skipped.
    final MonacoEditorController user = MonacoEditorController(
      text: '()',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode userFocus = FocusNode();
    addTearDown(user.dispose);
    addTearDown(userFocus.dispose);
    user.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, user, userFocus);
    _input(tester, '())', caret: 2);
    await tester.pump();
    expect(user.value, '())');
    expect(user.primarySelection, caret(1, 3));

    // Auto-inserted pair: typing the closing char skips over it.
    final MonacoEditorController auto = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode autoFocus = FocusNode();
    addTearDown(auto.dispose);
    addTearDown(autoFocus.dispose);
    await _pumpEditor(tester, auto, autoFocus);
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(auto.value, '()');
    _input(tester, '())', caret: 2);
    await tester.pump();
    expect(auto.value, '()');
    expect(auto.primarySelection, caret(1, 3));

    // `always` skips even a user-typed close char.
    final MonacoEditorController always = MonacoEditorController(
      text: '()',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        autoClosingOvertype: MonacoAutoClosingOvertype.always,
      ),
    );
    final FocusNode alwaysFocus = FocusNode();
    addTearDown(always.dispose);
    addTearDown(alwaysFocus.dispose);
    always.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, always, alwaysFocus);
    _input(tester, '())', caret: 2);
    await tester.pump();
    expect(always.value, '()');
    expect(always.primarySelection, caret(1, 3));

    // `never` inserts even after auto-closing the pair.
    final MonacoEditorController never = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        autoClosingOvertype: MonacoAutoClosingOvertype.never,
      ),
    );
    final FocusNode neverFocus = FocusNode();
    addTearDown(never.dispose);
    addTearDown(neverFocus.dispose);
    await _pumpEditor(tester, never, neverFocus);
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(never.value, '()');
    _input(tester, '())', caret: 2);
    await tester.pump();
    expect(never.value, '())');
    expect(never.primarySelection, caret(1, 3));
  });

  testWidgets('quotes after a backslash are not overtyped', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: "a\\'",
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        autoClosingOvertype: MonacoAutoClosingOvertype.always,
        autoClosingQuotes: MonacoAutoClosingBehavior.never,
      ),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[caret(1, 3)]);
    await _pumpEditor(tester, controller, focus);
    _input(tester, "a\\''", caret: 3);
    await tester.pump();
    expect(controller.value, "a\\''");
    expect(controller.primarySelection, caret(1, 4));
  });

  testWidgets('surround uses language surroundingPairs, not autoClosingPairs', (
    WidgetTester tester,
  ) async {
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register(
          'custom',
          const LanguageConfiguration(
            autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
            surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
          ),
        );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'custom',
      languageConfigurations: registry,
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await _pumpEditor(tester, controller, focus);
    _input(tester, '<', caret: 1);
    await tester.pump();
    expect(controller.value, '<abc>');
    // Upstream SurroundSelectionCommand keeps the surrounded text selected.
    expect(controller.primarySelection, Selection(1, 2, 1, 5));

    // Typing '(' over a selection is not a surround char anymore.
    controller.value = 'abc';
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(controller.value, '(');
  });

  testWidgets('whitespace-only selection is not surrounded', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '   ',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await _pumpEditor(tester, controller, focus);
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(controller.value, '(');
    expect(controller.primarySelection, caret(1, 2));
  });

  testWidgets('auto-closing an opener happens before overtype', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a b',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        overtype: true,
      ),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, controller, focus);
    _input(tester, 'a( b', caret: 2);
    await tester.pump();
    // Auto-close inserts ')' and keeps the pair; overtype would have replaced
    // the space and produced `a(b`.
    expect(controller.value, 'a() b');
    expect(controller.primarySelection, caret(1, 3));
  });

  testWidgets('toggleOvertypeInsertMode drives bridge typing overtype through '
      'the cached inputMode', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, controller, focus);
    // Insert mode: typing X at column 2 inserts before 'b'.
    _input(tester, 'aXbc', caret: 2);
    await tester.pump();
    expect(controller.value, 'aXbc');
    expect(controller.primarySelection, caret(1, 3));
    expect(controller.cursorConfiguration.inputMode, 'insert');

    // `InputMode.setInputMode('overtype')` refresh: the cached `inputMode`
    // becomes `overtype`; the bridge overtypes the next character ('b') with
    // the typed 'Y' instead of inserting.
    expect(
      controller.executeCommand('editor.action.toggleOvertypeInsertMode'),
      isTrue,
    );
    expect(controller.cursorConfiguration.inputMode, 'overtype');
    _input(tester, 'aXYbc', caret: 3);
    await tester.pump();
    expect(controller.value, 'aXYc');
    expect(controller.primarySelection, caret(1, 4));
  });

  testWidgets('composition end still auto-closes a bracket/quote', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await _pumpEditor(tester, controller, focus);
    _input(
      tester,
      '(',
      caret: 1,
      composing: const TextRange(start: 0, end: 1),
    );
    await tester.pump();
    expect(controller.value, '');
    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(controller.value, '()');
    expect(controller.primarySelection, caret(1, 2));
  });
}
