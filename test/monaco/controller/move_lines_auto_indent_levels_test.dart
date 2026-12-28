// Upstream-derived tests for the `autoIndent` strategy ladder
// (`none < keep < brackets < advanced < full`) as seen by `MoveLinesCommand`
// and its indentation helpers.
//
// Baseline: VS Code `bfbf12b35b9` (1.148.0).
//
// Upstream evidence:
//  * `src/vs/editor/common/config/editorOptions.ts:42-48` —
//    `EditorAutoIndentStrategy { None = 0, Keep = 1, Brackets = 2,
//    Advanced = 3, Full = 4 }`.
//  * `src/vs/editor/common/config/editorOptions.ts:6272-6286` — the
//    `autoIndent` option registration: default `Full` / `'full'`, enum
//    `['none', 'keep', 'brackets', 'advanced', 'full']`, enum descriptions
//    (`advanced` adds onEnterRules, `full` additionally honours
//    indentationRules).
//  * `src/vs/editor/contrib/linesOperations/browser/moveLinesCommand.ts:367-383`
//    — `shouldAutoIndent` returns false when
//    `this._autoIndent < EditorAutoIndentStrategy.Full` (line 368), then
//    requires cheap tokenization, the same language at both selection ends,
//    and non-null `indentRulesSupport`. So at `advanced` the whole
//    move-lines indentation path is skipped.
//  * `src/vs/editor/common/languages/autoIndent.ts:81-83,226-228` — both
//    `getInheritIndentForLine` (line 82) and `getGoodIndentForLine` (line 227)
//    return null when `autoIndent < EditorAutoIndentStrategy.Full`.
//  * `src/vs/editor/common/languages/supports/onEnter.ts:52-79` — onEnterRules
//    are only evaluated at `autoIndent >= EditorAutoIndentStrategy.Advanced`
//    (line 54); bracket indent-outdent (line 82) and open-bracket indentation
//    (line 95) require `autoIndent >= EditorAutoIndentStrategy.Brackets`.
//  * `src/vs/editor/contrib/linesOperations/browser/linesOperations.ts:181` —
//    the move-lines actions pass the live `editor.getOption(
//    EditorOption.autoIndent)` value into `MoveLinesCommand`.
//  * Upstream test suites this file derives from:
//    `src/vs/editor/contrib/linesOperations/test/browser/moveLinesCommand.test.ts`
//    (suite "Editor contrib - Move Lines Command honors Indentation Rules":
//    "first line indentation adjust to 0", "move lines across block"; suite
//    "Editor - contrib - Move Lines Command honors onEnter Rules":
//    "issue #54829. move block across block"; `IndentRulesMode` /
//    `EnterRulesMode` language configurations) and
//    `src/vs/editor/test/common/modes/supports/onEnter.test.ts`
//    (`uses brackets`: Indent / IndentOutdent / None over the default
//    `(`/`{`/`[` brackets).
//
// Port mapping: `MoveLinesIndentSupport.enabled` is the port's
// `MoveLinesCommand.shouldAutoIndent` and keeps the upstream
// `autoIndent < Full` early return (`move_lines_indent.dart:63-67`);
// `MonacoAutoIndent.index` mirrors the upstream enum's numeric ladder.
//
// Default-difference note (documented, not changed here): VS Code desktop
// registers `autoIndent` with default `full` (editorOptions.ts:6272-6274),
// while the port keeps `MonacoAutoIndent.advanced` because that is the
// captured Monaco standalone value (docs/monaco_parity/reference/defaults.json
// → 3; options_registry.dart `autoIndent` note; reference_defaults_test.dart
// "upstream reference snapshots"). With the port default, move-lines
// auto-indentation is therefore off until a caller selects `full`; the tests
// below pin every level explicitly and the last group pins the default.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/move_lines_indent.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection _caret(int line, int column) => Selection(line, column, line, column);

Selection _range(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void _expectSelections(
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

/// `IndentRulesMode` language configuration from `moveLinesCommand.test.ts`
/// (the `indentRules` literal of the "honors Indentation Rules" suite).
const LanguageConfiguration _indentRulesConfiguration = LanguageConfiguration(
  indentationRules: IndentationRules(
    decreaseIndentPattern: r'''^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    increaseIndentPattern: r'''(\{[^}"'`]*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    indentNextLinePattern: r'''^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$)''',
    unIndentedLinePattern: r'''^(?!.*([;{}]|\S:)\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!.*(\{[^}"']*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$))''',
  ),
);

/// `EnterRulesMode` language configuration from `moveLinesCommand.test.ts`
/// (`brackets: [['{', '}']]` + `indentationRules`).
const LanguageConfiguration _enterRulesConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('{', '}')],
  indentationRules: IndentationRules(
    decreaseIndentPattern: r'^\s*\[$',
    increaseIndentPattern: r'^\s*\]$',
  ),
);

LanguageConfigurationRegistry _registryWith(
  String languageId,
  LanguageConfiguration configuration,
) => LanguageConfigurationRegistry()..register(languageId, configuration);

MonacoEditorController _editor(
  String text, {
  required String languageId,
  required List<Selection> selections,
  LanguageConfigurationRegistry? registry,
  MonacoAutoIndent? autoIndent,
}) {
  final MonacoEditorOptions base = MonacoEditorOptions(
    detectIndentation: false,
    tabSize: 4,
    insertSpaces: true,
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options: autoIndent == null ? base : base.copyWith(autoIndent: autoIndent),
  );
  controller.setSelections(selections);
  return controller;
}

/// Expected results of moving `\tz = 2` up over `class X {` (lines 1-3 =
/// `class X {` / `\tz = 2` / `}`), an `IndentRulesMode` document whose
/// `decreaseIndentPattern` matches `}` and whose `increaseIndentPattern`
/// matches `class X {`:
///  * `full`: `getGoodIndentForLine` returns `''` for the moved line
///    (the `{` of `class X {` increases the indent of the virtual line) and
///    the block offset unindents `\tz = 2` to `z = 2` — upstream
///    "first line indentation adjust to 0" (`moveLinesCommand.test.ts:317-343`).
///  * `none` / `keep` / `brackets` / `advanced`: `shouldAutoIndent` is false,
///    so the block keeps its indentation; only the leading whitespace is
///    regenerated for the model options (`\t` → four spaces with
///    `insertSpaces: true, tabSize: 4`, exactly `generateIndent(getSpaceCnt(
///    '\t', 4), 4, true)`). The moved line itself is inserted verbatim.
String _moveUpExpected(MonacoAutoIndent level) => level == MonacoAutoIndent.full
    ? 'z = 2\nclass X {\n}'
    : '    z = 2\nclass X {\n}';

/// `move lines across block` (moveLinesCommand.test.ts:345-377).
const String _moveAcrossBlockInput =
    'const value = 2;\n'
    'const standardLanguageDescriptions = [\n'
    '    {\n'
    "        diagnosticSource: 'js',\n"
    '    }\n'
    '];';

/// Expected result for each `autoIndent` level. At `full`, the moved line
/// inherits four spaces from `const standardLanguageDescriptions = [`
/// (`increaseIndentPattern`); at every lower level the block is unchanged
/// except for the leading-whitespace regeneration (already four spaces, so
/// the text is identical).
const String _moveAcrossBlockFull =
    'const standardLanguageDescriptions = [\n'
    '    const value = 2;\n'
    '    {\n'
    "        diagnosticSource: 'js',\n"
    '    }\n'
    '];';

/// Below `full` `shouldAutoIndent` is false (`moveLinesCommand.ts:368`), so
/// the moved line is swapped with no indentation: it lands at column 1 of
/// line 2 and the following lines keep their 4/8/4-space indentation.
const String _moveAcrossBlockNoAutoIndent =
    'const standardLanguageDescriptions = [\n'
    'const value = 2;\n'
    '    {\n'
    "        diagnosticSource: 'js',\n"
    '    }\n'
    '];';

/// `issue #54829. move block across block` (`moveLinesCommand.test.ts:426-461`,
/// `EnterRulesMode`).
const String _issue54829Input =
    'if (true) {\n'
    '    if (false) {\n'
    '        if (1) {\n'
    "            console.log('b');\n"
    '        }\n'
    "        console.log('a');\n"
    '    }\n'
    '}';

/// Expected values of the issue #54829 move for `autoIndent` `full` vs
/// `advanced` (both below `full` run no move-lines indentation at all).
/// At `full` the `brackets: [['{', '}']]` configuration's bracket-based
/// `onEnter` (onEnter.ts:82,95, reachable at `>= Brackets`) gives the block
/// the `if (1) {` indent. At `advanced`, `shouldAutoIndent` returns false at
/// `moveLinesCommand.ts:368` and the block simply swaps lines.
const String _issue54829Full =
    'if (true) {\n'
    '    if (false) {\n'
    "        console.log('a');\n"
    '        if (1) {\n'
    "            console.log('b');\n"
    '        }\n'
    '    }\n'
    '}';

const String _issue54829NoAutoIndent =
    'if (true) {\n'
    '    if (false) {\n'
    "        console.log('a');\n"
    '        if (1) {\n'
    "            console.log('b');\n"
    '        }\n'
    '    }\n'
    '}';

void main() {
  group('MoveLinesCommand.shouldAutoIndent ladder '
      '(moveLinesCommand.ts:367-383)', () {
    test('enabled is true only for autoIndent full with indentationRules', () {
      MoveLinesIndentSupport supportFor(
        MonacoAutoIndent level, {
        LanguageConfiguration? configuration = _indentRulesConfiguration,
      }) => MoveLinesIndentSupport(
        configuration: configuration,
        autoIndent: level,
        tabSize: 4,
        insertSpaces: true,
        lineCount: 1,
        lineContent: (int lineNumber) => '',
      );
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        expect(
          supportFor(level).enabled,
          level == MonacoAutoIndent.full,
          reason: 'shouldAutoIndent at $level',
        );
      }
      // `indentRulesSupport === null` (upstream `shouldAutoIndent`'s last
      // check, moveLinesCommand.ts:377-379): `full` still cannot use rules.
      expect(
        supportFor(
          MonacoAutoIndent.full,
          configuration: const LanguageConfiguration(),
        ).enabled,
        isFalse,
        reason: 'no indentationRules',
      );
      expect(
        supportFor(MonacoAutoIndent.full, configuration: null).enabled,
        isFalse,
        reason: 'no configuration',
      );
    });

    test('the numeric ladder mirrors EditorAutoIndentStrategy '
        '(editorOptions.ts:42-48)', () {
      expect(
        MonacoAutoIndent.values.map((MonacoAutoIndent v) => v.index).toList(),
        <int>[0, 1, 2, 3, 4],
      );
      // The thresholds the consumers compare against:
      // `autoIndent >= Brackets` (onEnter.ts:82,95) and
      // `autoIndent >= Advanced` (onEnter.ts:54).
      expect(
        MonacoAutoIndent.brackets.index < MonacoAutoIndent.advanced.index,
        isTrue,
      );
      expect(
        MonacoAutoIndent.advanced.index < MonacoAutoIndent.full.index,
        isTrue,
      );
      expect(MonacoAutoIndent.full.index, 4);
    });
  });

  group(
    'move lines up (IndentRulesMode, moveLinesCommand.test.ts:317-343)',
    () {
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        test('autoIndent: ${level.name}: move 2nd line up', () {
          final MonacoEditorController controller = _editor(
            'class X {\n\tz = 2\n}',
            languageId: 'moveLinesIndentMode',
            registry: _registryWith(
              'moveLinesIndentMode',
              _indentRulesConfiguration,
            ),
            selections: <Selection>[_caret(2, 1)],
            autoIndent: level,
          );
          addTearDown(controller.dispose);
          controller.executeCommand('editor.action.moveLinesUpAction');
          expect(controller.value, _moveUpExpected(level));
          _expectSelections(controller, <Selection>[_caret(1, 1)]);
        });
      }
    },
  );

  group('move lines down across block '
      '(IndentRulesMode, moveLinesCommand.test.ts:345-377)', () {
    for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
      test('autoIndent: ${level.name}: move line across block', () {
        final MonacoEditorController controller = _editor(
          _moveAcrossBlockInput,
          languageId: 'moveLinesIndentMode',
          registry: _registryWith(
            'moveLinesIndentMode',
            _indentRulesConfiguration,
          ),
          selections: <Selection>[_caret(1, 1)],
          autoIndent: level,
        );
        addTearDown(controller.dispose);
        controller.executeCommand('editor.action.moveLinesDownAction');
        expect(
          controller.value,
          level == MonacoAutoIndent.full
              ? _moveAcrossBlockFull
              : _moveAcrossBlockNoAutoIndent,
          reason: 'autoIndent: ${level.name}',
        );
        // `advanced` and below: the moved line gets no indentation, so the
        // cursor lands at column 1 of line 2; `full` indents to column 5
        // (upstream expected `Selection(2, 5, 2, 5)`).
        _expectSelections(
          controller,
          level == MonacoAutoIndent.full
              ? <Selection>[_caret(2, 5)]
              : <Selection>[_caret(2, 1)],
        );
      });
    }
  });

  group('move block across block (EnterRulesMode, moveLinesCommand.test.ts:426-461)', () {
    for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
      test('autoIndent: ${level.name}: issue #54829', () {
        final MonacoEditorController controller = _editor(
          _issue54829Input,
          languageId: 'moveLinesEnterMode',
          registry: _registryWith(
            'moveLinesEnterMode',
            _enterRulesConfiguration,
          ),
          selections: <Selection>[_range(3, 9, 5, 10)],
          autoIndent: level,
        );
        addTearDown(controller.dispose);
        controller.executeCommand('editor.action.moveLinesDownAction');
        expect(
          controller.value,
          level == MonacoAutoIndent.full
              ? _issue54829Full
              : _issue54829NoAutoIndent,
          reason: 'autoIndent: ${level.name}',
        );
        // The selection is tracked through the swap either way: lines 3-5
        // (columns 9-10) map onto lines 4-6 (`Selection(4, 9, 6, 10)`).
        _expectSelections(controller, <Selection>[_range(4, 9, 6, 10)]);
      });
    }

    test('advanced vs full: onEnterRules are never consulted below full '
        '(moveLinesCommand.ts:368)', () {
      // Configuration: an `indentationRules` block whose patterns match
      // nothing, plus an onEnterRule for `    foo`. `matchEnterRule` evaluates
      // `getEnterAction` at the *preceding* line `    foo` (caret at
      // column 5 = maxColumn) with `beforeEnterText = '    foo'` and an empty
      // `afterEnterText`; the rule returns `IndentAction.Indent` with
      // `appendText = '\t'` (enterAction.ts:37-46), so `parseEnterResult`
      // (`moveLinesCommand.ts:242-289`) exposes the rule to the move.
      const String input = '    foo\n        bar\nintro';
      const LanguageConfiguration config = LanguageConfiguration(
        indentationRules: IndentationRules(
          increaseIndentPattern: r'^never$',
          decreaseIndentPattern: r'^never$',
        ),
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: r'^never$',
            beforePattern: r'^$',
            previousLineText: r'^    foo$',
            action: OnEnterAction.indent,
          ),
        ],
      );
      String runWith(MonacoAutoIndent level) {
        final MonacoEditorController controller = _editor(
          input,
          languageId: 'enterRules',
          registry: _registryWith('enterRules', config),
          selections: <Selection>[_caret(3, 1)],
          autoIndent: level,
        );
        addTearDown(controller.dispose);
        controller.executeCommand('editor.action.moveLinesUpAction');
        return controller.value;
      }

      // `advanced`: `shouldAutoIndent` is false at `moveLinesCommand.ts:368`,
      // so the onEnterRule is never consulted and the block is swapped in
      // place (no indentation is applied by the port's move path at all).
      expect(runWith(MonacoAutoIndent.none), '    foo\nintro\n        bar');
      expect(runWith(MonacoAutoIndent.keep), '    foo\nintro\n        bar');
      expect(runWith(MonacoAutoIndent.brackets), '    foo\nintro\n        bar');
      expect(runWith(MonacoAutoIndent.advanced), '    foo\nintro\n        bar');
      // `full`: the onEnterRule fires in `matchEnterRule`
      // (`moveLinesCommand.ts:258`) and `getEnterAction` returns
      // `indentation = '    '` (`getIndentationAtPosition`; enterAction.ts:55-58)
      // + `appendText = '\t'` → `parseEnterResult` computes
      // `newSpaceCnt ('    \t') = 8` vs `oldSpaceCnt ('        ') = 8` on the
      // virtual line 3 (`        bar`), i.e. a zero offset, so the moved block
      // is unchanged — the rule WAS read (it computes the offset 0 from the
      // rule's indentation, whereas below `full` no rule is read at all).
      expect(runWith(MonacoAutoIndent.full), '    foo\n        bar\nintro');
    });
  });

  group('OnEnterSupport thresholds (onEnter.ts:52-104)', () {
    MoveLinesIndentSupport supportFor(
      MonacoAutoIndent level,
      LanguageConfiguration configuration,
    ) => MoveLinesIndentSupport(
      configuration: configuration,
      autoIndent: level,
      tabSize: 4,
      insertSpaces: true,
      lineCount: 1,
      lineContent: (int lineNumber) => '',
    );

    const LanguageConfiguration ruleConfiguration = LanguageConfiguration(
      onEnterRules: <OnEnterRule>[
        OnEnterRule(
          afterPattern: r'^foo$',
          beforePattern: r'^$',
          action: OnEnterAction.indent,
          appendText: 'X',
        ),
      ],
    );

    test('onEnterRules fire at advanced and full only '
        '(onEnter.ts:54 `autoIndent >= Advanced`)', () {
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MoveLinesIndentSupport support = supportFor(
          level,
          ruleConfiguration,
        );
        final ({OnEnterAction action, String? appendText, int? removeText})?
        result = support.onEnterSupport(
          previousLineText: '',
          beforeEnterText: 'foo',
          afterEnterText: '',
        );
        expect(
          result?.action,
          level.index >= MonacoAutoIndent.advanced.index
              ? OnEnterAction.indent
              : isNull,
          reason: 'onEnterRules at $level',
        );
        if (result != null) {
          expect(result.appendText, 'X', reason: 'appendText at $level');
        }
      }
    });

    // No onEnterRules: only the bracket branches of `onEnter` can fire.
    const LanguageConfiguration bracketsOnlyConfiguration =
        LanguageConfiguration();

    test('bracket indent-outdent fires at brackets and above '
        '(onEnter.ts:82 `autoIndent >= Brackets`)', () {
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MoveLinesIndentSupport support = supportFor(
          level,
          bracketsOnlyConfiguration,
        );
        // Default brackets `(`/`)` apply (`onEnter.ts:30-34`).
        final ({OnEnterAction action, String? appendText, int? removeText})? r =
            support.onEnterSupport(
              previousLineText: '',
              beforeEnterText: '  (',
              afterEnterText: ')',
            );
        expect(
          r?.action,
          level.index >= MonacoAutoIndent.brackets.index
              ? OnEnterAction.indentOutdent
              : isNull,
          reason: 'indentOutdent at $level',
        );
      }
    });

    test('open-bracket indent fires at brackets and above '
        '(onEnter.ts:95 `autoIndent >= Brackets`)', () {
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MoveLinesIndentSupport support = supportFor(
          level,
          bracketsOnlyConfiguration,
        );
        final ({OnEnterAction action, String? appendText, int? removeText})? r =
            support.onEnterSupport(
              previousLineText: '',
              beforeEnterText: '  {',
              afterEnterText: '',
            );
        expect(
          r?.action,
          level.index >= MonacoAutoIndent.brackets.index
              ? OnEnterAction.indent
              : isNull,
          reason: 'open bracket indent at $level',
        );
      }
    });
  });

  group('getGoodIndentForLine / getInheritIndentForLine gate '
      '(autoIndent.ts:81-83,226-228)', () {
    MoveLinesIndentSupport supportFor(MonacoAutoIndent level) =>
        MoveLinesIndentSupport(
          configuration: _indentRulesConfiguration,
          autoIndent: level,
          tabSize: 4,
          insertSpaces: true,
          lineCount: 4,
          lineContent: (int lineNumber) =>
              <String>['', 'class X {', '    z = 2', '}'][lineNumber - 1],
        );

    test('only full yields a move-lines block offset', () {
      // `moveUpBlockOffset` exercises `matchEnterRule` and
      // `getGoodIndentForLine`; below `full` the `shouldAutoIndent` gate
      // returns 0 without reading the line.
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MoveLinesIndentSupport support = supportFor(level);
        final int offset = support.moveUpBlockOffset(startLine: 3, endLine: 3);
        expect(
          offset,
          level == MonacoAutoIndent.full ? -4 : 0,
          reason: 'moveUpBlockOffset at $level',
        );
      }
    });

    test('moveDown below full returns the moving line verbatim', () {
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MoveLinesIndentSupport support = supportFor(level);
        final ({String insertingText, int blockOffset}) result = support
            .moveDown(startLine: 2, endLine: 2, movingLineText: '    z = 2');
        expect(result.blockOffset, 0, reason: 'blockOffset at $level');
        // `full`: `getGoodIndentForLine(content, 2)` returns `''` for the
        // virtual line 2 (`class X {` is at line 1 and increases the next
        // line), so `insertingText` is rebuilt from `newSpaceCnt` 0 as
        // `'' + trimStart('    z = 2')`. Below `full` the moving line is
        // returned verbatim.
        expect(
          result.insertingText,
          level == MonacoAutoIndent.full ? 'z = 2' : '    z = 2',
          reason: 'insertingText at $level',
        );
      }
    });
  });

  group('autoIndent option default (documented difference)', () {
    test('port default is advanced (3), Monaco standalone capture; VS Code '
        'desktop registers full (4) (editorOptions.ts:6272-6274)', () {
      // `docs/monaco_parity/reference/defaults.json` → 3; the port keeps the
      // standalone default (options_registry.dart `autoIndent` note).
      expect(
        MonacoEditorOptions.defaults.autoIndent,
        MonacoAutoIndent.advanced,
      );
      expect(MonacoAutoIndent.advanced.index, 3);
      expect(MonacoAutoIndent.full.index, 4);
    });

    test('default-constructed editor does not auto-indent moved lines '
        '(shouldAutoIndent needs full)', () {
      final MonacoEditorController controller = _editor(
        'class X {\n\tz = 2\n}',
        languageId: 'moveLinesIndentMode',
        registry: _registryWith(
          'moveLinesIndentMode',
          _indentRulesConfiguration,
        ),
        selections: <Selection>[_caret(2, 1)],
      );
      addTearDown(controller.dispose);
      expect(controller.options.autoIndent, MonacoAutoIndent.advanced);
      controller.executeCommand('editor.action.moveLinesUpAction');
      // Same as the `advanced` row of the ladder above.
      expect(controller.value, _moveUpExpected(MonacoAutoIndent.advanced));
    });

    test('option round-trips through the integer value and the cached '
        'cursor configuration for every level', () {
      expect(
        MonacoEditorOptions.defaults.optionValue('autoIndent'),
        MonacoAutoIndent.advanced.index,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
        languageId: 'plaintext',
      );
      addTearDown(controller.dispose);
      for (final MonacoAutoIndent level in MonacoAutoIndent.values) {
        final MonacoEditorOptions options = MonacoEditorOptions.defaults
            .copyWith(autoIndent: level);
        expect(options.autoIndent, level);
        expect(options.optionValue('autoIndent'), level.index);
        // The cached cursor configuration built from the copied options reads
        // the same level back.
        final MonacoEditorController other = MonacoEditorController(
          text: 'x',
          languageId: 'plaintext',
          options: options,
        );
        addTearDown(other.dispose);
        expect(other.options.autoIndent, level);
        expect(other.cursorConfiguration.autoIndent, level);
        // A second `copyWith` from another options object round-trips the
        // registry integer too.
        expect(
          controller.options
              .copyWith(autoIndent: level)
              .optionValue('autoIndent'),
          level.index,
        );
      }
    });
  });
}
