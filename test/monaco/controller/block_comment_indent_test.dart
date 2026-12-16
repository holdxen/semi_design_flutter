// Block comments and whole-line indentation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  test('blockComment wraps and unwraps the selection', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc', languageId: 'dart');
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.blockComment');
    // Upstream default `comments.insertSpace: true` wraps with spaces and
    // selects the wrapped text.
    expect(controller.value, '/* abc */');
    expect(controller.primarySelection, sel(1, 4, 1, 7));

    controller.setSelections(<Selection>[sel(1, 4, 1, 7)]);
    controller.executeCommand('editor.action.blockComment');
    expect(controller.value, 'abc');
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.dispose();
  });

  test('blockComment with an empty selection inserts a spaced pair', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc', languageId: 'dart');
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.blockComment');
    // Upstream `_createAddBlockCommentOperations` hardcodes two spaces for an
    // empty range: `<start>  <end>`.
    expect(controller.value, 'a/*  */bc');
    expect(controller.primarySelection, caret(1, 5));
    controller.dispose();
  });

  test('languages without block comments are left unchanged', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: '{"a": 1}', languageId: 'json');
    controller.setSelections(<Selection>[sel(1, 1, 1, 5)]);
    controller.executeCommand('editor.action.blockComment');
    expect(controller.value, '{"a": 1}');
    controller.dispose();
  });

  test('indentLines indents every selected line and keeps the start column', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'a\nb\nc', languageId: 'dart');
    controller.setSelections(<Selection>[sel(1, 1, 2, 2)]);
    controller.executeCommand('editor.action.indentLines');
    expect(controller.value, '    a\n    b\nc');
    // Upstream ShiftCommand keeps a selection start that sits inside the
    // leading indentation at its original column (1:1-2:6, not 1:5-2:6).
    expect(controller.primarySelection, sel(1, 1, 2, 6));
    controller.dispose();
  });

  test('outdentLines removes up to one level from each selected line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    a\n  b\nc',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    controller.setSelections(<Selection>[sel(1, 1, 3, 2)]);
    controller.executeCommand('editor.action.outdentLines');
    expect(controller.value, 'a\nb\nc');
    controller.dispose();
  });

  test('Tab on a selection indents lines instead of replacing them', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'a\nb', languageId: 'dart');
    controller.setSelections(<Selection>[sel(1, 1, 2, 2)]);
    controller.executeCommand('tab');
    expect(controller.value, '    a\n    b');
    controller.dispose();
  });

  test('outdent command works for a collapsed caret line', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: '    a', languageId: 'dart');
    controller.setSelections(<Selection>[caret(1, 5)]);
    controller.executeCommand('outdent');
    expect(controller.value, 'a');
    expect(controller.primarySelection, caret(1, 1));
    controller.dispose();
  });

  test('read-only blocks block comment and line indentation', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      languageId: 'dart',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.blockComment'), isFalse);
    expect(controller.executeCommand('editor.action.indentLines'), isFalse);
    expect(controller.value, 'a');
    controller.dispose();
  });
}
