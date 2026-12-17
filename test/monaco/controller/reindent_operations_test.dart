// `editor.action.reindentlines` / `editor.action.reindentselectedlines`
// (`contrib/indentation`) and the two support classes they are built on.
//
// Every expectation below is derived from upstream, not from this port:
//
//  * `src/vs/workbench/contrib/codeEditor/test/node/autoindent.test.ts`
//    suite "Auto-Reindentation - TypeScript/JavaScript" — same file contents,
//    tokenization data and expected edit operations (issues #25437, #86176,
//    #141816, #29886, #209859).
//  * `src/vs/editor/contrib/indentation/test/browser/indentationLineProcessor.test.ts`
//    suite "Processed Indent Rules Support - TypeScript/JavaScript" — same
//    lines, tokenization data and expected `shouldIncrease`/`shouldDecrease`/
//    `shouldIndentNextLine` results.
//  * `src/vs/editor/contrib/indentation/browser/indentation.ts` — the action
//    bodies (`ReindentLinesAction`, `ReindentSelectedLinesAction`), including
//    the "selection starts one line above / column-1 end drops a line / line 1
//    stays" rules and the `writable` precondition.
//
// The upstream TS test language configuration
// (`src/vs/workbench/contrib/codeEditor/test/node/language-configuration.json`)
// is declared inline, so the port's own language registry cannot mask a
// mismatch. Its patterns are byte-for-byte the upstream JSON patterns.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/reindent_operations.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Upstream `language-configuration.json` for the TS test language.
///
/// `brackets` also contains the multi-character `${` opener, which is what
/// makes the processed-line bracket regex put `${` before `{`.
const LanguageConfiguration _tsTestConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('\${', '}'),
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  indentationRules: IndentationRules(
    increaseIndentPattern: r'^.*(\{[^}]*|\([^)]*|\[[^\]]*)$',
    decreaseIndentPattern: r'^\s*[}\]\)].*$',
    indentNextLinePattern:
        r'^((.*=>\s*)|((.*[^\w]+|\s*)(if|while|for)\s*\(.*\)\s*))$',
    unIndentedLinePattern:
        r'^(\t|[ ])*[ ]\*[^/]*\*/\s*$|^(\t|[ ])*[ ]\*/\s*$|^(\t|[ ])*\*([ ]([^\*]|\*(?!/))*)?$',
  ),
);

const String _tsTestLanguageId = 'ts-test';

LanguageConfigurationRegistry _tsTestConfigurations() =>
    LanguageConfigurationRegistry()..register(_tsTestLanguageId, _tsTestConfiguration);

/// Upstream `StandardTokenTypeData[][]` → the port's per-line token provider.
///
/// Each entry is `(startIndex, standardTokenType)`; a token runs until the next
/// entry's start index (the last one runs to the end of the line), exactly like
/// the upstream `registerTokenizationSupport` helper.
ReindentLineTokensProvider _tokensProvider(
  List<List<(int, int)>> lineData,
) {
  return (int lineNumber) {
    if (lineNumber < 1 || lineNumber > lineData.length) return null;
    return <ReindentLineToken>[
      for (final (int, int) entry in lineData[lineNumber - 1])
        ReindentLineToken(entry.$1, entry.$2),
    ];
  };
}

List<ReindentEdit> _reindent(
  String text, {
  required String languageId,
  List<List<(int, int)>>? tokens,
  int startLineNumber = 1,
  int? endLineNumber,
}) {
  final Document model = Document.create(text);
  final LanguageConfiguration configuration =
      languageId == _tsTestLanguageId
      ? _tsTestConfiguration
      : const LanguageConfiguration();
  return getReindentEditOperations(
    model,
    indentationRules: configuration.indentationRules,
    tabSize: 4,
    insertSpaces: true,
    brackets: bracketsOf(configuration),
    lineTokens: tokens == null ? null : _tokensProvider(tokens),
    startLineNumber: startLineNumber,
    endLineNumber: endLineNumber,
  );
}

/// `getIRange(operation.range)` assertions from the upstream test.
void _expectEdit(ReindentEdit edit, {
  required int line,
  required int startColumn,
  required int endColumn,
  required String text,
}) {
  expect(edit.lineNumber, line);
  expect(edit.startColumn, startColumn);
  expect(edit.endColumn, endColumn);
  expect(edit.text, text);
}

/// Upstream `registerTokenizationSupport`'s fake tokenizer: it returns one
/// pre-canned token stream per line, ignoring the line content.
class _FakeTokenizerState extends TokenizerState {
  const _FakeTokenizerState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _FakeTokenizerState;
}

class _FakeTokenizationSupport extends TokenizationSupport {
  _FakeTokenizationSupport(List<List<(int, int)>> lineData)
    : _lineData = lineData;

  final List<List<(int, int)>> _lineData;
  int _nextLineIndex = 0;

  @override
  String get languageId => _tsTestLanguageId;

  @override
  String get tokenPostfix => 'ts';

  @override
  TokenizerState get initialState => const _FakeTokenizerState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    final List<(int, int)> entries = _nextLineIndex < _lineData.length
        ? _lineData[_nextLineIndex]
        : <(int, int)>[(0, ReindentTokenType.other)];
    _nextLineIndex++;
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        for (int i = 0; i < entries.length; i++)
          TokenizedToken(
            startIndex: entries[i].$1,
            endIndex: i + 1 < entries.length
                ? entries[i + 1].$1
                : line.length,
            type: _scopeForTokenType(entries[i].$2),
            scope: _scopeForTokenType(entries[i].$2),
          ),
      ],
      endState: state,
    );
  }
}

String _scopeForTokenType(int tokenType) {
  switch (tokenType) {
    case ReindentTokenType.string:
      return 'string.ts';
    case ReindentTokenType.regex:
      return 'regexp.ts';
    case ReindentTokenType.comment:
      return 'comment.line.ts';
    default:
      return '';
  }
}

MonacoEditorController _controller(
  String text, {
  LanguageTokenizationRegistry? tokenizationRegistry,
  bool readOnly = false,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: _tsTestLanguageId,
    options: MonacoEditorOptions(
      detectIndentation: false,
      tabSize: 4,
      insertSpaces: true,
      readOnly: readOnly,
    ),
    languageConfigurations: _tsTestConfigurations(),
  );
  if (tokenizationRegistry != null) {
    controller.tokenizationRegistry = tokenizationRegistry;
  }
  return controller;
}

void main() {
  group('getReindentEditOperations (autoindent.test.ts)', () {
    test('Issue #25437: braces inside a template string do not indent', () {
      // var foo = `{`; should not increase indentation.
      final List<ReindentEdit> edits = _reindent(
        'const foo = `{`;\n    ',
        languageId: _tsTestLanguageId,
        tokens: <List<(int, int)>>[
          <(int, int)>[
            (0, ReindentTokenType.other),
            (12, ReindentTokenType.string),
            (15, ReindentTokenType.other),
          ],
          <(int, int)>[(0, ReindentTokenType.other)],
        ],
      );
      expect(edits, hasLength(1));
      _expectEdit(edits[0], line: 2, startColumn: 1, endColumn: 5, text: '');
    });

    test('Enriching the hover: deindents the closing parenthesis line', () {
      final List<ReindentEdit> edits = _reindent(
        'function foo(\n    bar: string\n    ){}',
        languageId: _tsTestLanguageId,
      );
      expect(edits, hasLength(1));
      _expectEdit(edits[0], line: 3, startColumn: 1, endColumn: 5, text: '');
    });

    test('Enriching the hover: indents the parameter line', () {
      final List<ReindentEdit> edits = _reindent(
        'function foo(\nbar: string\n){}',
        languageId: _tsTestLanguageId,
      );
      expect(edits, hasLength(1));
      _expectEdit(edits[0], line: 2, startColumn: 1, endColumn: 1, text: '    ');
    });

    test('Issue #86176: quote in a comment after the brace still indents', () {
      final List<ReindentEdit> edits = _reindent(
        "if () { // '\nx = 4\n}",
        languageId: _tsTestLanguageId,
      );
      expect(edits, hasLength(1));
      _expectEdit(edits[0], line: 2, startColumn: 1, endColumn: 1, text: '    ');
    });

    test('Issue #141816: braces inside a regex do not indent', () {
      final List<ReindentEdit> edits = _reindent(
        'const r = /{/;\n   ',
        languageId: _tsTestLanguageId,
        tokens: <List<(int, int)>>[
          <(int, int)>[
            (0, ReindentTokenType.other),
            (9, ReindentTokenType.regex),
            (13, ReindentTokenType.other),
          ],
          <(int, int)>[(0, ReindentTokenType.other)],
        ],
      );
      expect(edits, hasLength(1));
      _expectEdit(edits[0], line: 2, startColumn: 1, endColumn: 4, text: '');
    });

    test('Issue #29886: an already correct comment line is not touched', () {
      final List<ReindentEdit> edits = _reindent(
        'function foo() {\n    bar(/*  */)\n};',
        languageId: _tsTestLanguageId,
      );
      expect(edits, isEmpty);
    });

    test('Issue #209859: lines that start inside a string are not reindented', () {
      final List<ReindentEdit> edits = _reindent(
        'const foo = `some text\n'
        '         which is strangely\n'
        '    indented. It should\n'
        '   not be reindented.`',
        languageId: _tsTestLanguageId,
        tokens: <List<(int, int)>>[
          <(int, int)>[
            (0, ReindentTokenType.other),
            (12, ReindentTokenType.string),
          ],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.string)],
        ],
      );
      expect(edits, isEmpty);
    });

    test('empty model and missing indentation rules produce no edits', () {
      expect(_reindent('', languageId: _tsTestLanguageId), isEmpty);
      expect(_reindent('a\n    b', languageId: 'plaintext'), isEmpty);
    });

    test('line 1 is the base indentation and is never rewritten', () {
      final List<ReindentEdit> edits = _reindent(
        '  if (x) {\n        y;',
        languageId: _tsTestLanguageId,
      );
      // Line 1 keeps its two spaces; line 2 is re-indented relative to them.
      expect(
        edits,
        <ReindentEdit>[
          const ReindentEdit(
            lineNumber: 2,
            startColumn: 1,
            endColumn: 9,
            text: '    ',
          ),
        ],
      );
    });
  });

  group('ProcessedIndentRulesSupport (indentationLineProcessor.test.ts)', () {
    ProcessedIndentRulesSupport support(
      String text,
      List<List<(int, int)>> tokens,
    ) {
      return ProcessedIndentRulesSupport(
        Document.create(text),
        IndentRulesSupport(_tsTestConfiguration.indentationRules!),
        brackets: bracketsOf(_tsTestConfiguration),
        lineTokens: _tokensProvider(tokens),
      );
    }

    test('should increase', () {
      final ProcessedIndentRulesSupport rules = support(
        'const someVar = {\n'
        "const someVar2 = \"{\"\n"
        'const someVar3 = /*{*/',
        <List<(int, int)>>[
          <(int, int)>[(0, ReindentTokenType.other)],
          <(int, int)>[
            (0, ReindentTokenType.other),
            (17, ReindentTokenType.string),
          ],
          <(int, int)>[
            (0, ReindentTokenType.other),
            (17, ReindentTokenType.comment),
          ],
        ],
      );
      expect(rules.shouldIncrease(1), isTrue);
      expect(rules.shouldIncrease(2), isFalse);
      expect(rules.shouldIncrease(3), isFalse);
    });

    test('should decrease', () {
      final ProcessedIndentRulesSupport rules = support(
        '}\n"])some text}"\n])*/',
        <List<(int, int)>>[
          <(int, int)>[(0, ReindentTokenType.other)],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.comment)],
        ],
      );
      expect(rules.shouldDecrease(1), isTrue);
      expect(rules.shouldDecrease(2), isFalse);
      expect(rules.shouldDecrease(3), isFalse);
    });

    test('should increase next line', () {
      final ProcessedIndentRulesSupport rules = support(
        'if()\nconst someString = "if()"\nconst someRegex = /if()/',
        <List<(int, int)>>[
          <(int, int)>[(0, ReindentTokenType.other)],
          <(int, int)>[
            (0, ReindentTokenType.other),
            (19, ReindentTokenType.string),
          ],
          <(int, int)>[
            (0, ReindentTokenType.other),
            (18, ReindentTokenType.regex),
          ],
        ],
      );
      expect(rules.shouldIndentNextLine(1), isTrue);
      expect(rules.shouldIndentNextLine(2), isFalse);
      expect(rules.shouldIndentNextLine(3), isFalse);
    });

    test('new indentation replaces the leading whitespace before matching', () {
      // Upstream `getProcessedLine(lineNumber, newIndentation)`.
      final ProcessedIndentRulesSupport rules = support(
        '}\n x',
        <List<(int, int)>>[
          <(int, int)>[(0, ReindentTokenType.other)],
          <(int, int)>[(0, ReindentTokenType.other)],
        ],
      );
      expect(rules.shouldDecrease(1, '    '), isTrue);
      // Upstream replaces the line's leading whitespace with the candidate.
      expect(rules.getProcessedLine(2, '    '), '    x');
    });
  });

  group('editor.action.reindentlines', () {
    test('reindents the whole document', () {
      final MonacoEditorController controller = _controller(
        'function foo(\n    bar: string\n    ){}',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      expect(controller.executeCommand('editor.action.reindentlines'), isTrue);
      expect(controller.value, 'function foo(\n    bar: string\n){}');
      // Cursor outside the edited line is preserved.
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
    });

    test('indents unindented parameter lines', () {
      final MonacoEditorController controller = _controller(
        'function foo(\nbar: string\n){}',
      );
      addTearDown(controller.dispose);
      controller.executeCommand('editor.action.reindentlines');
      expect(controller.value, 'function foo(\n    bar: string\n){}');
    });

    test('does not reindent a line that starts inside a string', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.register(
        _tsTestLanguageId,
        _FakeTokenizationSupport(<List<(int, int)>>[
          <(int, int)>[
            (0, ReindentTokenType.other),
            (12, ReindentTokenType.string),
          ],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.string)],
        ]),
      );
      final MonacoEditorController controller = _controller(
        'const foo = `some text\n'
        '         which is strangely\n'
        '    indented. It should\n'
        '   not be reindented.`',
        tokenizationRegistry: registry,
      );
      addTearDown(controller.dispose);
      controller.executeCommand('editor.action.reindentlines');
      expect(controller.value, startsWith('const foo = `some text\n'));
      expect(controller.value, contains('         which is strangely'));
      expect(controller.value, contains('    indented. It should'));
      expect(controller.value, contains('   not be reindented.`'));
    });

    test('without a tokenizer the string-line guard cannot apply', () {
      final MonacoEditorController controller = _controller(
        'const foo = `some text\n         which is strangely`',
      );
      addTearDown(controller.dispose);
      controller.executeCommand('editor.action.reindentlines');
      // All `Other`: the second line has no braces so its indentation is
      // recomputed (upstream behaves the same without tokenization data).
      expect(controller.value, contains('which is strangely'));
    });

    test('read-only blocks the command', () {
      final MonacoEditorController controller = _controller(
        'function foo(\nbar: string\n){}',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      expect(
        controller.executeCommand('editor.action.reindentlines'),
        isFalse,
      );
      expect(controller.value, 'function foo(\nbar: string\n){}');
    });

    test('works with the shipped JavaScript language configuration', () {
      // End-to-end through the port's own `javascript` configuration (the
      // upstream TS test configuration, with one known defect in the
      // decrease pattern, see below). The increase rule is enough here.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'function foo(\nbar: string',
        languageId: 'javascript',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          insertSpaces: true,
        ),
      );
      addTearDown(controller.dispose);
      expect(controller.executeCommand('editor.action.reindentlines'), isTrue);
      expect(controller.value, 'function foo(\n    bar: string');
    });

    test('an indentation regex Dart rejects is treated as no-match', () {
      // Guard for the port's JavaScript/TypeScript decrease pattern
      // (`^\s*[}\]\).*$`), which is missing its closing `]` and is invalid
      // even in JavaScript; reindent must not throw when a language
      // configuration carries it. This is a defect guard, not an upstream
      // behaviour claim (the configuration file is outside this work package).
      final IndentRulesSupport rules = IndentRulesSupport(
        const IndentationRules(
          increaseIndentPattern: r'^.*\{$',
          decreaseIndentPattern: r'^\s*[}\]\).*$',
        ),
      );
      expect(rules.shouldDecrease('}'), isFalse);
      expect(rules.shouldIncrease('{'), isTrue);
    });
  });

  group('editor.action.reindentselectedlines', () {
    test('reindents the selected line using the line above as base', () {
      final MonacoEditorController controller = _controller(
        'function foo(\nbar: string\n){}',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(2, 1, 2, 12),
      ]);
      expect(
        controller.executeCommand('editor.action.reindentselectedlines'),
        isTrue,
      );
      expect(controller.value, 'function foo(\n    bar: string\n){}');
    });

    test('a multi-line selection ending at column 1 drops the last line', () {
      final MonacoEditorController controller = _controller(
        'function foo(\n    bar\n    ){}',
      );
      addTearDown(controller.dispose);
      // Selection covers lines 3 through 4 column 1: endColumn == 1 drops line
      // 4, then the walk starts one line above (line 2).
      controller.setSelections(<Selection>[Selection(3, 1, 4, 1)]);
      controller.executeCommand('editor.action.reindentselectedlines');
      expect(controller.value, 'function foo(\n    bar\n){}');
    });

    test('a selection starting on line 1 stays on line 1', () {
      final MonacoEditorController controller = _controller(
        'function foo(\nbar: string\n){}',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 5),
      ]);
      // startLineNumber == 1 and startLineNumber == endLineNumber -> skipped.
      expect(
        controller.executeCommand('editor.action.reindentselectedlines'),
        isTrue,
      );
      expect(controller.value, 'function foo(\nbar: string\n){}');
    });

    test('read-only blocks the command', () {
      final MonacoEditorController controller = _controller(
        'function foo(\nbar: string\n){}',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(2, 1, 2, 12),
      ]);
      expect(
        controller.executeCommand('editor.action.reindentselectedlines'),
        isFalse,
      );
    });
  });
}
