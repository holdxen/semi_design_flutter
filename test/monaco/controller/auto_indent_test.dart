// Enter-time indentation driven by LanguageConfiguration.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  test('newline after an opening brace adds one indent level', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (x) {',
      languageId: 'dart',
    );
    controller.setSelections(<Selection>[caret(1, 9)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, 'if (x) {\n    ');
    expect(controller.primarySelection.getPosition(), const Position(2, 5));
    controller.dispose();
  });

  test('newline keeps the current indentation and adds relative indent', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    if (x) {',
      languageId: 'dart',
    );
    controller.setSelections(<Selection>[caret(1, 13)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, '    if (x) {\n        ');
    expect(controller.primarySelection.getPosition(), const Position(2, 9));
    controller.dispose();
  });

  test('a closing line does not increase indentation for the next line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    }',
      languageId: 'dart',
    );
    controller.setSelections(<Selection>[caret(1, 6)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, '    }\n    ');
    controller.dispose();
  });

  test('tabs are used when insertSpaces is false', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (x) {',
      languageId: 'dart',
      options: MonacoEditorOptions(insertSpaces: false),
    );
    controller.setSelections(<Selection>[caret(1, 9)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, 'if (x) {\n\t');
    controller.dispose();
  });

  test('onEnterRules can override the indentation action', () {
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register(
          'custom',
          const LanguageConfiguration(
            onEnterRules: <OnEnterRule>[
              OnEnterRule(
                afterPattern: r'^foo$',
                beforePattern: r'^$',
                action: OnEnterAction.indent,
              ),
            ],
          ),
        );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
      languageId: 'custom',
      languageConfigurations: registry,
    );
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, 'foo\n    ');
    controller.dispose();
  });

  test('newline replaces a selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'dart',
    );
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, '\n');
    expect(controller.primarySelection.getPosition(), const Position(2, 1));
    controller.dispose();
  });

  test('autoIndent: none inserts no indentation', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    foo',
      languageId: 'dart',
      options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.none),
    );
    controller.setSelections(<Selection>[caret(1, 8)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, '    foo\n');
    controller.dispose();
  });

  test('autoIndent: keep preserves current indentation only', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    if (x) {',
      languageId: 'dart',
      options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.keep),
    );
    controller.setSelections(<Selection>[caret(1, 13)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, '    if (x) {\n    ');
    controller.dispose();
  });

  test('autoIndent: brackets honours brackets but not onEnterRules', () {
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register(
          'custom',
          const LanguageConfiguration(
            onEnterRules: <OnEnterRule>[
              OnEnterRule(
                afterPattern: r'^foo$',
                beforePattern: r'^$',
                action: OnEnterAction.indent,
              ),
            ],
          ),
        );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
      languageId: 'custom',
      languageConfigurations: registry,
      options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.brackets),
    );
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, 'foo\n');
    controller.dispose();
  });

  test('autoIndent: full honours indentationRules', () {
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register(
          'custom',
          const LanguageConfiguration(
            indentationRules: IndentationRules(
              increaseIndentPattern: r'^foo$',
              decreaseIndentPattern: r'^bar$',
            ),
          ),
        );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
      languageId: 'custom',
      languageConfigurations: registry,
      options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
    );
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.insertNewline');
    expect(controller.value, 'foo\n    ');
    controller.dispose();
  });

  test('read-only blocks insertNewline', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'x',
      languageId: 'dart',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.insertNewline'), isFalse);
    expect(controller.value, 'x');
    controller.dispose();
  });
}
