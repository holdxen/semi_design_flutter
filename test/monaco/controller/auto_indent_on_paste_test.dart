// `AutoIndentOnPaste` (`contrib/indentation/browser/indentation.ts`).
//
// Expectations come from upstream, not from this port:
//
//  * `AutoIndentOnPaste.trigger(range)`: only a single selection; skip when the
//    pasted range contains only whitespace; skip when the option
//    `autoIndentOnPasteWithinString` is false and either end of the range is a
//    `StandardTokenType.String` token; re-indent the pasted first line with
//    `getGoodIndentForLine` when only whitespace precedes the pasted text, and
//    shift every following pasted line by the space-count delta of the pasted
//    second line (`getInheritIndentForLine` over `ProcessedIndentRulesSupport`,
//    so brackets inside strings/comments are stripped before the indentation
//    regexes run).
//  * `AutoIndentOnPaste.update`: the contribution is enabled only when
//    `editor.autoIndentOnPaste` is on and `editor.autoIndent` is `Full`;
//    `editor.autoIndentOnPaste` defaults to false.
//  * The no-indentation tests mirror
//    `src/vs/editor/contrib/indentation/test/browser/indentation.test.ts`
//    suite "Auto Indent On Paste - TypeScript/JavaScript":
//    "issue #29803: do not indent when pasting text with only one line" and
//    "issue #209859: do not do change indentation when pasted inside of a
//    string".
//  * The change tests follow the trigger algorithm above over the same
//    TypeScript/JavaScript indentation rules the upstream suite registers.
//
// The controller has no paste event (`onDidPaste`); `_paste` calls the
// contribution directly, so tests drive the real clipboard paste path and wait
// for its async clipboard read.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/reindent_operations.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// `EditorAutoIndentStrategy.Full` + `autoIndentOnPaste` on (upstream's
/// contribution gate), with `autoIndentOnPasteWithinString` configurable.
MonacoEditorOptions _pasteOptions({
  bool autoIndentOnPaste = true,
  bool withinString = true,
  MonacoAutoIndent autoIndent = MonacoAutoIndent.full,
}) => MonacoEditorOptions(
  detectIndentation: false,
  tabSize: 4,
  insertSpaces: true,
  autoIndent: autoIndent,
  extraOptions: <String, Object?>{
    'autoIndentOnPaste': autoIndentOnPaste,
    'autoIndentOnPasteWithinString': withinString,
  },
);

MonacoEditorController _controller(
  String text, {
  MonacoEditorOptions? options,
  MemoryMonacoClipboard? clipboard,
}) {
  return MonacoEditorController(
    text: text,
    languageId: 'javascript',
    options: options ?? _pasteOptions(),
    clipboard: clipboard ?? MemoryMonacoClipboard(),
  );
}

/// Upstream `registerTokenizationSupport`'s fake tokenizer: one pre-canned
/// `(startIndex, standardTokenType)` stream per line, ignoring line content.
class _FakeTokenizerState extends TokenizerState {
  const _FakeTokenizerState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _FakeTokenizerState;
}

String _scopeForTokenType(int tokenType) {
  switch (tokenType) {
    case ReindentTokenType.string:
      return 'string.js';
    case ReindentTokenType.regex:
      return 'regexp.js';
    case ReindentTokenType.comment:
      return 'comment.line.js';
    default:
      return '';
  }
}

class _FakeTokenizationSupport extends TokenizationSupport {
  _FakeTokenizationSupport(this._lineData);

  final List<List<(int, int)>> _lineData;
  int _nextLineIndex = 0;

  @override
  String get languageId => 'javascript';

  @override
  String get tokenPostfix => 'js';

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
            endIndex: i + 1 < entries.length ? entries[i + 1].$1 : line.length,
            type: _scopeForTokenType(entries[i].$2),
            scope: _scopeForTokenType(entries[i].$2),
          ),
      ],
      endState: state,
    );
  }
}

MonacoEditorController _tokenizedController(
  String text,
  List<List<(int, int)>> lineData, {
  MonacoEditorOptions? options,
  MemoryMonacoClipboard? clipboard,
}) {
  final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
    ..register('javascript', _FakeTokenizationSupport(lineData));
  final MonacoEditorController controller = _controller(
    text,
    options: options,
    clipboard: clipboard,
  );
  controller.tokenizationRegistry = registry;
  return controller;
}

void main() {
  group('AutoIndentOnPaste', () {
    test('multi-line paste is reindented from the pasted context', () async {
      // Pasted into the body of `function foo() {`: the first pasted line
      // inherits one indent level from the previous line
      // (`getInheritIndentForLine` → IndentAction.Indent → shiftIndent('') =
      // four spaces), then every following pasted line moves by the second
      // line's space-count delta (0 -> 4).
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController controller = _controller(
        'function foo() {\n',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(controller.value, 'function foo() {\n    bar();\n    baz();');
    });

    test('issue #29803: a single-line paste keeps its indentation', () async {
      // Upstream "do not indent when pasting text with only one line": the
      // pasted text does not start at the beginning of its line, so the
      // pasted range has no line below and the trigger makes no edit.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(', null');
      final MonacoEditorController controller = _controller(
        'const linkHandler = new Class(a, b, c,\n    d)',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(2, 6)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(
        controller.value,
        'const linkHandler = new Class(a, b, c,\n    d, null)',
      );
    });

    test('disabled by default and while autoIndent is not full', () async {
      // `AutoIndentOnPaste.update` requires both `autoIndentOnPaste` (default
      // false upstream) and `autoIndent >= Full`.
      for (final MonacoEditorOptions options in <MonacoEditorOptions>[
        // Option off (upstream default).
        _pasteOptions(autoIndentOnPaste: false),
        // Option on but `autoIndent: advanced` (the default of the ported
        // Monaco standalone API: `editor.api.js:14` overrides the VS Code
        // desktop default of `full`).
        _pasteOptions(autoIndent: MonacoAutoIndent.advanced),
      ]) {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
          'bar();\nbaz();',
        );
        final MonacoEditorController controller = _controller(
          'function foo() {\n',
          options: options,
          clipboard: clipboard,
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[_caret(2, 1)]);
        expect(
          controller.executeCommand('editor.action.clipboardPasteAction'),
          isTrue,
        );
        await _settle();
        expect(controller.value, 'function foo() {\nbar();\nbaz();');
      }
    });

    test('whitespace-only pasted text makes no edit', () async {
      // `rangeContainsOnlyWhitespaceCharacters(model, range)` returns early.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard('   ');
      final MonacoEditorController controller = _controller(
        'if (x) {\n',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(controller.value, 'if (x) {\n   ');
    });
  });

  group('AutoIndentOnPaste tokenization wiring', () {
    test('issue #209859: paste inside a string is not reindented when '
        'autoIndentOnPasteWithinString is false', () async {
      // Upstream tokens for the three lines: the second and third line start
      // inside a string token. With `autoIndentOnPasteWithinString: false` the
      // trigger returns before touching the text.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard('which');
      final MonacoEditorController controller = _tokenizedController(
        'const foo = "some text\n'
        '         which is strangely\n'
        '    indented"',
        <List<(int, int)>>[
          <(int, int)>[
            (0, ReindentTokenType.other),
            (12, ReindentTokenType.string),
          ],
          <(int, int)>[(0, ReindentTokenType.string)],
          <(int, int)>[(0, ReindentTokenType.string)],
        ],
        options: _pasteOptions(withinString: false),
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(2, 10, 2, 15)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(
        controller.value,
        'const foo = "some text\n'
        '         which is strangely\n'
        '    indented"',
      );
    });

    test('brackets inside a string do not indent the pasted lines', () async {
      // `ProcessedIndentRulesSupport` strips the bracket characters that live
      // in string tokens before `shouldIncrease` sees the line: the previous
      // line ends with `{` inside a string literal, so it does not raise the
      // indentation of the pasted block. Without a tokenizer every character
      // is `Other` (upstream `nullTokenize`), and the same paste indents.
      final String text = 'const foo = "{"\n';
      final List<List<(int, int)>> tokens = <List<(int, int)>>[
        <(int, int)>[
          (0, ReindentTokenType.other),
          (12, ReindentTokenType.string),
        ],
        <(int, int)>[(0, ReindentTokenType.other)],
        <(int, int)>[(0, ReindentTokenType.other)],
      ];

      final MemoryMonacoClipboard tokenizedClipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController tokenized = _tokenizedController(
        text,
        tokens,
        clipboard: tokenizedClipboard,
      );
      addTearDown(tokenized.dispose);
      tokenized.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        tokenized.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(tokenized.value, 'const foo = "{"\nbar();\nbaz();');

      final MemoryMonacoClipboard plainClipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController plain = _controller(
        text,
        clipboard: plainClipboard,
      );
      addTearDown(plain.dispose);
      plain.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        plain.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(plain.value, 'const foo = "{"\n    bar();\n    baz();');
    });
  });
}
