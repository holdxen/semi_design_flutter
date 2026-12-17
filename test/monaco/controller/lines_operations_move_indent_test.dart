// Upstream-derived tests for `MoveLinesCommand` auto-indentation.
//
// Sources:
//  * `src/vs/editor/contrib/linesOperations/test/browser/moveLinesCommand.test.ts`
//    (the `IndentRulesMode` and `EnterRulesMode` suites at HEAD bfbf12b35b9)
//  * `src/vs/editor/contrib/linesOperations/browser/moveLinesCommand.ts`
//  * `src/vs/editor/common/languages/autoIndent.ts` /
//    `enterAction.ts` / `supports/onEnter.ts` / `supports/indentRules.ts`
//
// Additional cases below exercise the same upstream code paths
// (`increaseIndentPattern` fallback, onEnterRules, tabs) that the two upstream
// suites do not isolate.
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

/// `IndentRulesMode` language configuration from `moveLinesCommand.test.ts`.
const LanguageConfiguration _indentRulesConfiguration = LanguageConfiguration(
  indentationRules: IndentationRules(
    decreaseIndentPattern:
        r'''^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    increaseIndentPattern:
        r'''(\{[^}"'`]*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    indentNextLinePattern:
        r'''^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$)''',
    unIndentedLinePattern:
        r'''^(?!.*([;{}]|\S:)\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!.*(\{[^}"']*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$))''',
  ),
);

/// `EnterRulesMode` language configuration from `moveLinesCommand.test.ts`.
const LanguageConfiguration _enterRulesConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('{', '}')],
  indentationRules: IndentationRules(
    decreaseIndentPattern: r'^\s*\[$',
    increaseIndentPattern: r'^\s*\]$',
  ),
);

MonacoEditorController editor(
  String text, {
  required String languageId,
  required List<Selection> selections,
  LanguageConfigurationRegistry? registry,
  MonacoEditorOptions? options,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options:
        options ??
        MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
  );
  controller.setSelections(selections);
  return controller;
}

LanguageConfigurationRegistry registryWith(
  String languageId,
  LanguageConfiguration configuration,
) {
  return LanguageConfigurationRegistry()..register(languageId, configuration);
}

void main() {
  group('IndentRulesMode (moveLinesCommand.test.ts)', () {
    test('first line indentation adjust to 0 (issue #28552)', () {
      final MonacoEditorController c = editor(
        'class X {\n\tz = 2\n}',
        languageId: 'moveLinesIndentMode',
        registry: registryWith(
          'moveLinesIndentMode',
          _indentRulesConfiguration,
        ),
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'z = 2\nclass X {\n}');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('move lines across block', () {
      final MonacoEditorController c = editor(
        <String>[
          'const value = 2;',
          'const standardLanguageDescriptions = [',
          '    {',
          "        diagnosticSource: 'js',",
          '    }',
          '];',
        ].join('\n'),
        languageId: 'moveLinesIndentMode',
        registry: registryWith(
          'moveLinesIndentMode',
          _indentRulesConfiguration,
        ),
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        <String>[
          'const standardLanguageDescriptions = [',
          '    const value = 2;',
          '    {',
          "        diagnosticSource: 'js',",
          '    }',
          '];',
        ].join('\n'),
      );
      expectSelections(c, <Selection>[caret(2, 5)]);
      c.dispose();
    });

    test('still works as before when there are no indentation rules', () {
      final MonacoEditorController c = editor(
        <String>[
          'if (true) {',
          '    var task = new Task(() => {',
          '        var work = 1234;',
          '    });',
          '}',
        ].join('\n'),
        languageId: 'plaintext',
        selections: <Selection>[caret(3, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        <String>[
          'if (true) {',
          '        var work = 1234;',
          '    var task = new Task(() => {',
          '    });',
          '}',
        ].join('\n'),
      );
      expectSelections(c, <Selection>[caret(2, 1)]);
      c.dispose();
    });
  });

  group('EnterRulesMode (moveLinesCommand.test.ts)', () {
    test('issue #54829: move block across block', () {
      final MonacoEditorController c = editor(
        <String>[
          'if (true) {',
          '    if (false) {',
          '        if (1) {',
          "            console.log('b');",
          '        }',
          "        console.log('a');",
          '    }',
          '}',
        ].join('\n'),
        languageId: 'moveLinesEnterMode',
        registry: registryWith('moveLinesEnterMode', _enterRulesConfiguration),
        selections: <Selection>[s(3, 9, 5, 10)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        <String>[
          'if (true) {',
          '    if (false) {',
          "        console.log('a');",
          '        if (1) {',
          "            console.log('b');",
          '        }',
          '    }',
          '}',
        ].join('\n'),
      );
      expectSelections(c, <Selection>[s(4, 9, 6, 10)]);
      c.dispose();
    });
  });

  group('indentationRules fallback', () {
    test('moving a line down into a block indents the moved block', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^.*:$',
          decreaseIndentPattern: r'^\s*}$',
        ),
      );
      final MonacoEditorController c = editor(
        'start\nlabel:\n    body',
        languageId: 'labels',
        registry: registryWith('labels', config),
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'label:\n    start\n    body');
      expectSelections(c, <Selection>[caret(2, 5)]);
      c.dispose();
    });

    test('moving a line up out of a block removes one indent level', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^\s*start$',
          decreaseIndentPattern: r'^\s*end$',
        ),
      );
      final MonacoEditorController c = editor(
        'start\n    body\nend',
        languageId: 'blocks',
        registry: registryWith('blocks', config),
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'body\nstart\nend');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('uses tabs when insertSpaces is false', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^.*:$',
          decreaseIndentPattern: r'^\s*}$',
        ),
      );
      final MonacoEditorController c = editor(
        'start\nlabel:\n    body',
        languageId: 'labels',
        registry: registryWith('labels', config),
        selections: <Selection>[caret(1, 1)],
        options: MonacoEditorOptions(
          autoIndent: MonacoAutoIndent.full,
          insertSpaces: false,
          detectIndentation: false,
        ),
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'label:\n\tstart\n    body');
      expectSelections(c, <Selection>[caret(2, 2)]);
      c.dispose();
    });
  });

  group('onEnterRules', () {
    test('a matching onEnterRule indents the moved block', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^never$',
          decreaseIndentPattern: r'^never$',
        ),
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: r'^foo$',
            beforePattern: r'^$',
            action: OnEnterAction.indent,
          ),
        ],
      );
      final MonacoEditorController c = editor(
        'intro\nfoo\n    bar',
        languageId: 'enterRules',
        registry: registryWith('enterRules', config),
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'foo\n    intro\n    bar');
      // The cursor follows the inserted line break and indentation because an
      // empty cursor that is not at the line's max column uses
      // `GrowsOnlyWhenTypingAfter`.
      expectSelections(c, <Selection>[caret(2, 5)]);
      c.dispose();
    });
  });

  group('autoIndent gating and edge cases', () {
    test('autoIndent: advanced does not apply indentationRules', () {
      final MonacoEditorController c = editor(
        'class X {\n\tz = 2\n}',
        languageId: 'moveLinesIndentMode',
        registry: registryWith(
          'moveLinesIndentMode',
          _indentRulesConfiguration,
        ),
        selections: <Selection>[caret(2, 1)],
        options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.advanced),
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, '\tz = 2\nclass X {\n}');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('moving an empty line moves the neighbouring content without '
        'auto-indentation', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^foo$',
          decreaseIndentPattern: r'^bar$',
        ),
      );
      final MonacoEditorController c = editor(
        'foo\n\n    b',
        languageId: 'blocks',
        registry: registryWith('blocks', config),
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'foo\n    b\n');
      expectSelections(c, <Selection>[caret(3, 1)]);
      c.dispose();
    });

    test('built-in javascript configuration honours indentationRules', () {
      final MonacoEditorController c = editor(
        'function f() {\n    const a = 1;\n}',
        languageId: 'javascript',
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, 'const a = 1;\nfunction f() {\n}');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('auto-indented move is one undo step', () {
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^.*:$',
          decreaseIndentPattern: r'^\s*}$',
        ),
      );
      final MonacoEditorController c = editor(
        'start\nlabel:\n    body',
        languageId: 'labels',
        registry: registryWith('labels', config),
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'label:\n    start\n    body');
      c.undo();
      expect(c.value, 'start\nlabel:\n    body');
      c.dispose();
    });
  });
}
