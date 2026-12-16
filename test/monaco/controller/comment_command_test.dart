// Toggle/add/remove line comments from the language configuration.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  test('toggle line comment adds and removes the language token', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: '  code', languageId: 'dart');
    controller.setSelections(<Selection>[caret(1, 3)]);
    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '  // code');

    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '  code');
    controller.dispose();
  });

  test('toggle comments every selected line', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'a\nb\nc', languageId: 'dart');
    controller.setSelections(<Selection>[Selection(1, 1, 2, 2)]);
    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '// a\n// b\nc');
    controller.dispose();
  });

  test('mixed commented and uncommented lines are all commented', () {
    // Upstream `LineCommentCommand._analyzeLines`: in toggle mode a single
    // uncommented line switches the whole payload to "add", so already
    // commented lines get a second comment token.
    final MonacoEditorController controller =
        MonacoEditorController(text: '// a\nb', languageId: 'dart');
    controller.setSelections(<Selection>[Selection(1, 1, 2, 2)]);
    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '// // a\n// b');
    controller.dispose();
  });

  test('add and remove commands are one-way', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'x', languageId: 'dart');
    controller.executeCommand('editor.action.addCommentLine');
    expect(controller.value, '// x');
    // `ForceAdd` always inserts another line comment token.
    controller.executeCommand('editor.action.addCommentLine');
    expect(controller.value, '// // x');
    controller.executeCommand('editor.action.removeCommentLine');
    expect(controller.value, '// x');
    controller.executeCommand('editor.action.removeCommentLine');
    expect(controller.value, 'x');
    controller.executeCommand('editor.action.removeCommentLine');
    expect(controller.value, 'x');
    controller.dispose();
  });

  test('languages without a line comment token leave the text unchanged', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: '{"a": 1}', languageId: 'json');
    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '{"a": 1}');
    controller.dispose();
  });

  test('custom language configurations can be supplied to the controller', () {
    final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
      ..register(
        'sql',
        const LanguageConfiguration(
          comments: CommentRule(lineComment: '--'),
        ),
      );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'select 1',
      languageId: 'sql',
      languageConfigurations: registry,
    );
    controller.executeCommand('editor.action.commentLine');
    expect(controller.value, '-- select 1');
    controller.dispose();
  });

  test('read-only blocks comment commands', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'x',
      languageId: 'dart',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.commentLine'), isFalse);
    expect(controller.value, 'x');
    controller.dispose();
  });
}
