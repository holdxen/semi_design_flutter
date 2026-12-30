// Bridge-level electric-character tests: the single-cursor platform path
// runs the input bridge's interceptors first (surround / overtype-skip /
// auto-closing, `text_input_bridge.dart`) and lands in
// `MonacoEditorController.applyTextInput`, where the electric-character
// interceptor sits after the auto-indent attempt and before the plain
// insert — the `cursorTypeOperations.ts:165-187` order.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4327-4329` —
//     `moreElectricCharacterCases` `appends text` / `appends text 2`:
//     typing `*` after `/*` completes the legacy doc-comment opener
//     (`__electricCharacterSupport.docComment` → open `/**`, close ` */`)
//     through `CharacterPairSupport` (`characterPair.ts:27-31`).
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4291` — the
//     electric `}` re-indent through the full platform path.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:487-545` —
//     `InterceptorElectricCharOperation`.
//
// The fixture mirrors upstream's `electricCharLanguage`
// (`cursor.test.ts:1206-1213`).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show Monaco;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const LanguageConfiguration _electricCharConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  electricCharacterSupport: ElectricCharacterSupport(
    docComment: DocComment(open: '/**', close: ' */'),
  ),
);

LanguageConfigurationRegistry _registry() =>
    LanguageConfigurationRegistry()
      ..register('electricCharLanguage', _electricCharConfiguration);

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
  FocusNode focus, {
  Monaco? monaco,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, focusNode: focus, monaco: monaco),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(WidgetTester tester, String text, {required int caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('electric-character typing through the input bridge', () {
    testWidgets(
      'typing `}` on an indented empty line re-indents to the open brace '
      '(cursor.test.ts:4291)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: '  if (a) {\n',
          languageId: 'electricCharLanguage',
          languageConfigurations: _registry(),
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 1)]);
        await _pumpEditor(tester, controller, focus);

        // The bridge's `_autoClose` finds no opener ending in `}` and hands
        // the plain insertion to `applyTextInput`, whose interceptor
        // re-indents the line.
        _input(tester, '  if (a) {\n}', caret: 12);
        await tester.pump();

        expect(controller.value, '  if (a) {\n  }');
        expect(controller.primarySelection.getPosition(), const Position(2, 4));
      },
    );

    testWidgets(
      'typing `*` after `/*` appends the docComment close (cursor.test.ts:4327)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: '  if (a) {\n/*',
          languageId: 'electricCharLanguage',
          languageConfigurations: _registry(),
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 3)]);
        await _pumpEditor(tester, controller, focus);

        // The typed `*` completes the `/**` opener; the bridge appends the
        // docComment pair's close (` */`) after it.
        _input(tester, '  if (a) {\n/**', caret: 14);
        await tester.pump();

        expect(controller.value, '  if (a) {\n/** */');
        expect(controller.primarySelection.getPosition(), const Position(2, 4));
      },
    );

    testWidgets(
      'typing `*` after `  /*` appends the docComment close (cursor.test.ts:4328)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: '  if (a) {\n  /*',
          languageId: 'electricCharLanguage',
          languageConfigurations: _registry(),
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 5)]);
        await _pumpEditor(tester, controller, focus);

        _input(tester, '  if (a) {\n  /**', caret: 16);
        await tester.pump();

        expect(controller.value, '  if (a) {\n  /** */');
      },
    );
  });
}
