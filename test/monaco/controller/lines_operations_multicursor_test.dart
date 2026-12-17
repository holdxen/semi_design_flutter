// Multi-cursor edge cases for `moveLines` (and the `linesOperations` edit
// bookkeeping they exercise).
//
// Expected values were captured from the real Upstream implementation:
// Monaco / VS Code HEAD's `MoveLinesCommand` + `CommandExecutor` executed in
// Monaco 0.57 (`monaco-editor-core` 0.56.0-dev-20260625) inside the repo's
// Playwright capture harness. The scenarios deliberately cover overlapping,
// adjacent and document-edge selections, where `_getLoserCursorMap` and
// tracked-range stickiness decide the outcome.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection s(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) => s(line, column, line, column);

void expectSelections(
  MonacoEditorController controller,
  List<Selection> expected,
) {
  final List<Selection> actual = controller.selections;
  expect(actual.length, expected.length, reason: 'selection count');
  for (int i = 0; i < expected.length; i++) {
    expect(
      actual[i].equalsSelection(expected[i]),
      isTrue,
      reason:
          'selection[$i] expected '
          '[${expected[i].selectionStartLineNumber},${expected[i].selectionStartColumn}'
          ' -> ${expected[i].positionLineNumber},${expected[i].positionColumn}] '
          'got [${actual[i].selectionStartLineNumber},${actual[i].selectionStartColumn}'
          ' -> ${actual[i].positionLineNumber},${actual[i].positionColumn}]',
    );
  }
}

MonacoEditorController editor(
  String text,
  List<Selection> selections, {
  String languageId = 'plaintext',
  LanguageConfigurationRegistry? registry,
  MonacoEditorOptions? options,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options: options,
  );
  controller.setSelections(selections);
  return controller;
}

void main() {
  group('moveLines multi-cursor: overlapping and adjacent selections', () {
    test('adjacent carets moving down: the higher cursor loses', () {
      final MonacoEditorController c = editor('a\nb\nc\nd', <Selection>[
        caret(1, 1),
        caret(2, 1),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'b\na\nc\nd');
      expectSelections(c, <Selection>[caret(2, 1)]);
      c.dispose();
    });

    test('adjacent carets moving up: the higher cursor loses', () {
      final MonacoEditorController c = editor('a\nb\nc\nd', <Selection>[
        caret(2, 1),
        caret(3, 1),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'b\na\nc\nd');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('overlapping selections on the same line keep the first cursor', () {
      final MonacoEditorController c = editor('a\nb\nc', <Selection>[
        s(1, 1, 1, 2),
        s(1, 2, 1, 3),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'b\na\nc');
      expectSelections(c, <Selection>[s(2, 1, 2, 2)]);
      c.dispose();
    });

    test('duplicate carets: only one moves', () {
      final MonacoEditorController c = editor('a\nb\nc', <Selection>[
        caret(1, 1),
        caret(1, 1),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'b\na\nc');
      expectSelections(c, <Selection>[caret(2, 1)]);
      c.dispose();
    });

    test('adjacent multi-line blocks moving down', () {
      final MonacoEditorController c = editor('a\nb\nc\nd\ne', <Selection>[
        s(1, 1, 2, 2),
        s(3, 1, 4, 2),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'c\na\nb\nd\ne');
      expectSelections(c, <Selection>[s(2, 1, 3, 2)]);
      c.dispose();
    });

    test('overlapping multi-line blocks moving down', () {
      final MonacoEditorController c = editor('a\nb\nc\nd\ne', <Selection>[
        s(1, 1, 2, 2),
        s(2, 1, 3, 2),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'd\na\nb\nc\ne');
      expectSelections(c, <Selection>[s(2, 1, 4, 2)]);
      c.dispose();
    });

    test('adjacent multi-line blocks moving up', () {
      final MonacoEditorController c = editor('a\nb\nc\nd\ne', <Selection>[
        s(2, 1, 3, 2),
        s(4, 1, 5, 2),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'b\nc\na\nd\ne');
      expectSelections(c, <Selection>[s(1, 1, 2, 2)]);
      c.dispose();
    });

    test('edge cursor keeps its selection when another cursor moves up', () {
      final MonacoEditorController c = editor('a\nb\nc', <Selection>[
        caret(1, 2),
        caret(2, 1),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'b\na\nc');
      expectSelections(c, <Selection>[caret(1, 2), caret(1, 1)]);
      c.dispose();
    });

    test('edge cursor plus two moving cursors', () {
      final MonacoEditorController c = editor('a\nb\nc\nd', <Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'b\na\nc\nd');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('selection inside the indentation of the end line', () {
      final MonacoEditorController c = editor('a\nb\n    c', <Selection>[
        s(2, 1, 3, 3),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'b\n    c\na');
      expectSelections(c, <Selection>[s(1, 1, 2, 3)]);
      c.dispose();
    });
  });

  group('moveLines multi-cursor: empty lines and indentation', () {
    test('moving an empty line between empty lines keeps the text', () {
      final MonacoEditorController c = editor('a\n\n\nb', <Selection>[
        caret(2, 1),
      ]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'a\n\n\nb');
      expectSelections(c, <Selection>[caret(3, 1)]);
      c.dispose();
    });

    test('moving an empty line up across a non-empty line', () {
      final MonacoEditorController c = editor('a\n\n\nb', <Selection>[
        caret(2, 1),
      ]);
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, '\na\n\nb');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('auto-indent shrink adjusts the end column of a full-line selection',
        () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^.*:$',
          decreaseIndentPattern: r'^\s*}$',
        ),
      );
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('shrinkLang', config);
      final MonacoEditorController c = editor(
        'start\n    foo\n    \nend',
        <Selection>[s(2, 1, 4, 1)],
        languageId: 'shrinkLang',
        registry: registry,
        options: MonacoEditorOptions(
          autoIndent: MonacoAutoIndent.full,
          detectIndentation: false,
          insertSpaces: true,
        ),
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'foo\n\nstart\nend');
      expectSelections(c, <Selection>[s(1, 1, 3, 2)]);
      c.dispose();
    });
  });
}
