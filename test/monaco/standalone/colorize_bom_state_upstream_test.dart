// Upstream-derived tests for the two remaining CORE-01 `Colorizer` residuals
// (MON-CORE-01):
//   * `Colorizer.colorize` strips a leading UTF-8 BOM before tokenizing;
//   * `Colorizer.colorizeModelLine` force-tokenizes the model from line 1 up
//     to the requested line, so line state (block comment, template literal,
//     HTML comment, ...) is carried into the rendered line.
//
// References (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * src/vs/editor/standalone/browser/colorizer.ts:52-69
//     `Colorizer.colorize`: `let tabSize = 4; ... if
//     (strings.startsWithUTF8BOM(text)) text = text.substr(1); const lines =
//     strings.splitLines(text);` — the BOM is removed before splitting and
//     tokenizing, so it is neither tokenized nor rendered and a tab right
//     after it starts at visible column 0.
//   * src/vs/base/common/strings.ts:918-924 `startsWithUTF8BOM(str)` is
//     `!!(str && str.length > 0 && str.charCodeAt(0) === CharCode.UTF8_BOM)`;
//     only the first code unit is checked (one leading BOM, never one on a
//     later line or a second BOM behind the first).
//   * src/vs/base/common/strings.ts:259-261 `splitLines`.
//   * src/vs/editor/standalone/browser/standaloneEditor.ts:353-357
//     `colorize(text, languageId, options)` -> `Colorizer.colorize`.
//   * src/vs/editor/standalone/browser/standaloneEditor.ts:386-402
//     `tokenize(text, languageId)` splits `text` as given — it does NOT call
//     `startsWithUTF8BOM` — so the `tokenize`/`tokenizeResult` path keeps the
//     BOM in the first token.
//   * src/vs/editor/standalone/browser/colorizer.ts:182-222
//     `_actualColorize` starts in `getInitialState()` and feeds
//     `tokenizeResult.endState` into the next line, so full-document
//     `colorize` already carries state across lines.
//   * src/vs/editor/standalone/browser/colorizer.ts:104-109
//     `Colorizer.colorizeModelLine(model, lineNumber, tabSize = 4)`:
//     `const content = model.getLineContent(lineNumber);
//      model.tokenization.forceTokenization(lineNumber);
//      const tokens = model.tokenization.getLineTokens(lineNumber);
//      const inflatedTokens = tokens.inflate();
//      return this.colorizeLine(content, ..., inflatedTokens, tabSize);`
//     — the requested line is rendered with its model token stream, whose
//     token metadata was computed from line 1.
//   * src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:258-262
//     `forceTokenization(lineNumber)` ->
//     `this._tokenizer.updateTokensUntilLine(builder, lineNumber)`.
//   * src/vs/editor/common/model/textModelTokens.ts:59-75
//     `updateTokensUntilLine`: walks from the first invalid line up to
//     `lineNumber`, calls `safeTokenize(...)` on each `getLineContent` line and
//     stores `r.endState` so the next line starts in that state.
//   * src/vs/editor/common/model/textModelTokens.ts:426-443 `safeTokenize`:
//     a null `tokenizationSupport` or a throwing `tokenizeEncoded` is caught
//     (`onUnexpectedError(e)`) and replaced by `nullTokenizeEncoded(...)` with
//     the line's incoming state; `LineTokens.convertToEndOffset` closes the
//     token at the line length.
//   * src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:97-114
//     `initializeTokenization`: an unknown language or a throwing
//     `getInitialState()` leaves no tokenizer, so its lines run through the
//     safe null tokenization, carrying the null state.
//   * src/vs/editor/common/model/textModel.ts:799-809 `getValue` / the piece
//     tree buffer: model content excludes the BOM (captured separately), so
//     `getLineContent` never contains it and `colorizeModelLine` has no BOM
//     column to strip or count.
//
// The port keeps its own simplified HTML shape (`mtk-<type>` classes, plain
// spaces, `\n` between lines instead of upstream's nested spans / nbsp /
// `<br/>`); these tests pin that shape together with the upstream BOM and
// token-state semantics.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

/// The token stream produced for `const <name> = <number>;` by the
/// JavaScript/TypeScript tokenizer (spans introduced by the port).
String _constDecl(String name, String number) =>
    '<span class="mtk-keyword">const</span>'
    '<span class="mtk-text"> </span>'
    '<span class="mtk-identifier">$name</span>'
    '<span class="mtk-text"> </span>'
    '<span class="mtk-delimiter">=</span>'
    '<span class="mtk-text"> </span>'
    '<span class="mtk-number">$number</span>'
    '<span class="mtk-delimiter">;</span>';

/// `*/` rendered by the HTML escaper (`HtmlEscape` escapes `/` as `&#47;`).
const String _commentClose = '<span class="mtk-comment">*&#47;</span>';

void main() {
  late Monaco monaco;

  setUp(() => monaco = Monaco());
  tearDown(() => monaco.dispose());

  group('Monaco.colorize strips a leading UTF-8 BOM', () {
    test('strips the BOM before plaintext tokenization and rendering', () {
      expect(monaco.colorize('\uFEFFa'), '<span class="mtk-text">a</span>');
      expect(monaco.colorize('\uFEFFa'), monaco.colorize('a'));
      // Text without a BOM is unaffected.
      expect(monaco.colorize('a'), '<span class="mtk-text">a</span>');
    });

    test('only one leading BOM is stripped; a later BOM stays text', () {
      // `startsWithUTF8BOM` checks `charCodeAt(0)` once and `substr(1)`
      // removes exactly one code unit.
      expect(
        monaco.colorize('\uFEFF\uFEFFa'),
        '<span class="mtk-text">\uFEFFa</span>',
      );
      // A BOM after the first character is not leading.
      expect(
        monaco.colorize('a\uFEFFb'),
        '<span class="mtk-text">a\uFEFFb</span>',
      );
    });

    test('strips the BOM before language tokenization', () {
      expect(
        monaco.colorize('\uFEFFconst x = 1;', languageId: 'typescript'),
        _constDecl('x', '1'),
      );
      expect(
        monaco.colorize('\uFEFFconst x = 1;', languageId: 'typescript'),
        monaco.colorize('const x = 1;', languageId: 'typescript'),
      );
      expect(
        monaco.colorize('\uFEFF{"a": 1}', languageId: 'json'),
        monaco.colorize('{"a": 1}', languageId: 'json'),
      );
      expect(
        monaco.colorize('\uFEFF{"a": 1}', languageId: 'json'),
        contains('<span class="mtk-string.key">&quot;a&quot;</span>'),
      );
      expect(
        monaco.colorize('\uFEFF<div>x</div>', languageId: 'html'),
        monaco.colorize('<div>x</div>', languageId: 'html'),
      );
    });

    test('a tab right after the BOM starts at visible column 0', () {
      // With the BOM gone the tab is the first character of the line, so it
      // expands to the full tab stop instead of leaving a BOM column behind.
      expect(
        monaco.colorize('\uFEFF\tx'),
        '<span class="mtk-text">    x</span>',
      );
      expect(
        monaco.colorize('\uFEFF\tx', tabSize: 2),
        '<span class="mtk-text">  x</span>',
      );
      expect(
        monaco.colorize('\uFEFF\tx', tabSize: 8),
        '<span class="mtk-text">        x</span>',
      );
      expect(
        monaco.colorize('\uFEFF\tx', tabSize: 2),
        monaco.colorize('\tx', tabSize: 2),
      );
      expect(
        monaco.colorize('\uFEFF\tconst x = 1;', languageId: 'typescript'),
        '<span class="mtk-text">    </span>${_constDecl('x', '1')}',
      );
      expect(
        monaco.colorize('\uFEFF\tconst x = 1;', languageId: 'json'),
        '<span class="mtk-text">    const x = </span>'
        '<span class="mtk-number">1</span>'
        '<span class="mtk-text">;</span>',
      );
    });

    test('BOM-only input renders like empty input', () {
      expect(monaco.colorize('\uFEFF'), '');
      expect(monaco.colorize('\uFEFF'), monaco.colorize(''));
      expect(
        monaco.colorize('\uFEFF', languageId: 'typescript'),
        monaco.colorize('', languageId: 'typescript'),
      );
      expect(monaco.colorize('\uFEFF', languageId: 'typescript'), '');
      // After stripping, the text is just `\n`: one empty line.
      expect(monaco.colorize('\uFEFF\n'), monaco.colorize('\n'));
      expect(monaco.colorize('\uFEFF\n'), '\n');
      // An unregistered language takes the null-tokenization path in both
      // cases (one zero-length fallback token for the now-empty line).
      const String unregistered = 'colorize-bom-unregistered';
      expect(monaco.hasTokenizer(unregistered), isFalse);
      expect(
        monaco.colorize('\uFEFF', languageId: unregistered),
        monaco.colorize('', languageId: unregistered),
      );
    });

    test(
      'a BOM on a later line is not stripped and still advances the column',
      () {
        // Only the document's first code unit can be the stripped BOM; the BOM
        // at the start of line 2 remains text, so the tab after it is at
        // visible column 1 and expands to 3 spaces (tabSize 4).
        expect(
          monaco.colorize('a\n\uFEFF\tb'),
          '<span class="mtk-text">a</span>\n'
          '<span class="mtk-text">\uFEFF   b</span>',
        );
      },
    );

    test('BOM stripping keeps multi-line token state and tab columns', () {
      const String text = '/* c\n\tstill\n*/ const x = 1;';
      final String expected =
          '<span class="mtk-comment">&#47;* c</span>\n'
          '<span class="mtk-comment">    still</span>\n'
          '$_commentClose<span class="mtk-text"> </span>'
          '${_constDecl('x', '1')}';
      expect(
        monaco.colorize('\uFEFF$text', languageId: 'javascript'),
        expected,
      );
      expect(
        monaco.colorize('\uFEFF$text', languageId: 'javascript'),
        monaco.colorize(text, languageId: 'javascript'),
      );
    });

    test('tokenize and tokenizeResult keep the BOM (upstream tokenize does not strip it)', () {
      final MonacoTokenizationResult result = monaco.tokenizeResult('\uFEFFa');
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.tokens, hasLength(1));
      final MonacoToken token = result.tokens.single;
      expect(token.text, '\uFEFFa');
      expect(token.startIndex, 0);
      expect(token.endIndex, 2);
      expect(token.type, 'text');
      expect(monaco.tokenize('\uFEFF\tx').single.text, '\uFEFF\tx');
      // Without a BOM the tokenize path is unchanged.
      expect(monaco.tokenize('a').single.text, 'a');
    });
  });

  group('Monaco.colorizeModelLine carries token state from line 1', () {
    test('a JavaScript block comment opened on line 1 makes line 3 a comment token', () {
      final MonacoModel model = monaco.createModel(
        id: 'comment-state.js',
        text: '/* comment\nstill comment\n*/ const x = 1;',
        languageId: 'javascript',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-comment">&#47;* comment</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-comment">still comment</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '$_commentClose<span class="mtk-text"> </span>'
        '${_constDecl('x', '1')}',
      );
      // Tokenizing the single line from the initial state would classify the
      // comment body as identifiers and the closing `*/` as plain text.
      expect(
        monaco.colorize('still comment', languageId: 'javascript'),
        '<span class="mtk-identifier">still</span>'
        '<span class="mtk-text"> </span>'
        '<span class="mtk-identifier">comment</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        isNot(monaco.colorize('still comment', languageId: 'javascript')),
      );
      expect(
        monaco.colorize('*/ const x = 1;', languageId: 'javascript'),
        '<span class="mtk-text">*&#47; </span>${_constDecl('x', '1')}',
      );
    });

    test('state returns to normal after a carried block comment closes', () {
      final MonacoModel model = monaco.createModel(
        id: 'comment-close.js',
        text: '/* open\n*/ const a = 1;\nconst b = 2;',
        languageId: 'javascript',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '$_commentClose<span class="mtk-text"> </span>'
        '${_constDecl('a', '1')}',
      );
      // Line 3 starts in the normal state again.
      expect(monaco.colorizeModelLine(model, 3), _constDecl('b', '2'));
    });

    test('a template literal opened earlier strings later lines', () {
      final MonacoModel model = monaco.createModel(
        id: 'template-state.ts',
        text: 'const s = `abc\ndef\nghi`;',
        languageId: 'typescript',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-keyword">const</span>'
        '<span class="mtk-text"> </span>'
        '<span class="mtk-identifier">s</span>'
        '<span class="mtk-text"> </span>'
        '<span class="mtk-delimiter">=</span>'
        '<span class="mtk-text"> </span>'
        '<span class="mtk-string">`abc</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-string">def</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk-string">ghi`</span>'
        '<span class="mtk-delimiter">;</span>',
      );
      // From the initial state the middle line would be an identifier.
      expect(
        monaco.colorize('def', languageId: 'typescript'),
        '<span class="mtk-identifier">def</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        isNot(monaco.colorize('def', languageId: 'typescript')),
      );
    });

    test('an HTML comment opened earlier carries across lines', () {
      final MonacoModel model = monaco.createModel(
        id: 'comment-state.html',
        text: '<!-- comment\nalso comment\n--> <div>x</div>',
        languageId: 'html',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-comment">&lt;!--</span>'
        '<span class="mtk-comment.content"> comment</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-comment.content">also comment</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk-comment">--&gt;</span>'
        '<span class="mtk-text"> </span>'
        '<span class="mtk-delimiter">&lt;</span>'
        '<span class="mtk-tag">div</span>'
        '<span class="mtk-delimiter">&gt;</span>'
        '<span class="mtk-text">x</span>'
        '<span class="mtk-delimiter">&lt;&#47;</span>'
        '<span class="mtk-tag">div</span>'
        '<span class="mtk-delimiter">&gt;</span>',
      );
      // Line 2 tokenized alone from the initial state is plain text.
      expect(
        monaco.colorize('also comment', languageId: 'html'),
        '<span class="mtk-text">also comment</span>',
      );
    });

    test(
      'colorizeModelLine agrees with full-document colorize on every line',
      () {
        const String text = '/* c\n\tstill\n*/ const x = 1;';
        final MonacoModel model = monaco.createModel(
          id: 'agree.js',
          text: text,
          languageId: 'javascript',
        );
        final List<String> lines = monaco
            .colorize(text, languageId: 'javascript')
            .split('\n');
        expect(lines, hasLength(3));
        for (int i = 0; i < lines.length; i++) {
          expect(monaco.colorizeModelLine(model, i + 1), lines[i]);
        }
      },
    );

    test('tabs inside carried state expand at line column 0 for tabSize', () {
      final MonacoModel comment = monaco.createModel(
        id: 'comment-tab.js',
        text: '/*\n\tstill comment\n*/',
        languageId: 'javascript',
      );
      expect(
        monaco.colorizeModelLine(comment, 2),
        '<span class="mtk-comment">    still comment</span>',
      );
      expect(
        monaco.colorizeModelLine(comment, 2, tabSize: 2),
        '<span class="mtk-comment">  still comment</span>',
      );
      expect(
        monaco.colorizeModelLine(comment, 2, tabSize: 8),
        '<span class="mtk-comment">        still comment</span>',
      );

      final MonacoModel template = monaco.createModel(
        id: 'template-tab.ts',
        text: 'const s = `\n\tdef\n\tghi`;',
        languageId: 'typescript',
      );
      expect(
        monaco.colorizeModelLine(template, 2),
        '<span class="mtk-string">    def</span>',
      );
      expect(
        monaco.colorizeModelLine(template, 3),
        '<span class="mtk-string">    ghi`</span>'
        '<span class="mtk-delimiter">;</span>',
      );
      expect(
        monaco.colorizeModelLine(template, 3, tabSize: 2),
        '<span class="mtk-string">  ghi`</span>'
        '<span class="mtk-delimiter">;</span>',
      );
    });

    test(
      'tab columns include the text of preceding tokens on the rendered line',
      () {
        final MonacoModel model = monaco.createModel(
          id: 'comment-close-tab.js',
          text: '/*\n*/ \tconst x = 1;',
          languageId: 'javascript',
        );
        // `*/` occupies columns 0-2, the space sits at column 2 and the tab at
        // column 3 expands to 5 spaces at tabSize 8 (1 + 5 = 6 spaces in the
        // text token).
        expect(
          monaco.colorizeModelLine(model, 2, tabSize: 8),
          '$_commentClose<span class="mtk-text">      </span>'
          '<span class="mtk-keyword">const</span>'
          '<span class="mtk-text"> </span>'
          '<span class="mtk-identifier">x</span>'
          '<span class="mtk-text"> </span>'
          '<span class="mtk-delimiter">=</span>'
          '<span class="mtk-text"> </span>'
          '<span class="mtk-number">1</span>'
          '<span class="mtk-delimiter">;</span>',
        );
        // At tabSize 4 the tab at column 3 expands to 1 space: 1 + 1 = 2.
        expect(
          monaco.colorizeModelLine(model, 2),
          '$_commentClose<span class="mtk-text">  </span>'
          '${_constDecl('x', '1')}',
        );
      },
    );

    test('each rendered model line starts its tab column at 0', () {
      final MonacoModel model = monaco.createModel(
        id: 'tab-reset.txt',
        text: 'abcd\te\n\tx',
        languageId: 'plaintext',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-text">abcd    e</span>',
      );
      // The tab on line 2 is unaffected by the tab on line 1.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-text">    x</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2, tabSize: 2),
        '<span class="mtk-text">  x</span>',
      );
    });

    test(
      'CRLF model lines carry state between model lines without EOL columns',
      () {
        final MonacoModel model = monaco.createModel(
          id: 'crlf-comment.js',
          text: '/*\r\n\tstill\r\n*/ const x = 1;',
          languageId: 'javascript',
        );
        expect(model.document.getLineCount(), 3);
        expect(model.document.getLineContent(1), '/*');
        expect(model.document.getLineContent(2), '\tstill');
        expect(model.document.getLineContent(3), '*/ const x = 1;');
        expect(
          monaco.colorizeModelLine(model, 2),
          '<span class="mtk-comment">    still</span>',
        );
        expect(
          monaco.colorizeModelLine(model, 3),
          '$_commentClose<span class="mtk-text"> </span>'
          '${_constDecl('x', '1')}',
        );
      },
    );

    test('token state follows model edits (no stale cached state)', () {
      final MonacoModel model = monaco.createModel(
        id: 'edit-state.js',
        text: 'const a = 1;\nconst b = 2;',
        languageId: 'javascript',
      );
      expect(monaco.colorizeModelLine(model, 2), _constDecl('b', '2'));
      model.document.setValue('/* open\nconst b = 2;');
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-comment">&#47;* open</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-comment">const b = 2;</span>',
      );
      // Editing the state back to normal restores keyword tokenization.
      model.document.setValue('const a = 1;\nconst b = 2;');
      expect(monaco.colorizeModelLine(model, 2), _constDecl('b', '2'));
    });

    test('token state follows a model language change', () {
      final MonacoModel model = monaco.createModel(
        id: 'lang-state.txt',
        text: '/* c\nstill */ const x = 1;',
        languageId: 'plaintext',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-text">still *&#47; const x = 1;</span>',
      );
      monaco.setModelLanguage(model, 'javascript');
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-comment">still *&#47;</span>'
        '<span class="mtk-text"> </span>${_constDecl('x', '1')}',
      );
    });

    test('model content excludes a leading BOM, so tabs start at column 0', () {
      final MonacoModel model = monaco.createModel(
        id: 'bom-model.ts',
        text: '\uFEFF\tconst x = 1;',
        languageId: 'typescript',
      );
      // The piece tree buffer captures the BOM separately; the line has none.
      expect(model.document.getLineContent(1), '\tconst x = 1;');
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk-text">    </span>${_constDecl('x', '1')}',
      );
      expect(
        monaco.colorizeModelLine(model, 1, tabSize: 2),
        '<span class="mtk-text">  </span>${_constDecl('x', '1')}',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        monaco.colorize('\tconst x = 1;', languageId: 'typescript'),
      );

      // Multi-line state and tabs are unaffected by the model-level BOM too.
      final MonacoModel comment = monaco.createModel(
        id: 'bom-model.js',
        text: '\uFEFF/* c\n\tstill\n*/ const x = 1;',
        languageId: 'javascript',
      );
      expect(comment.document.getLineContent(1), '/* c');
      expect(
        monaco.colorizeModelLine(comment, 2),
        '<span class="mtk-comment">    still</span>',
      );
      expect(
        monaco.colorizeModelLine(comment, 3),
        '$_commentClose<span class="mtk-text"> </span>'
        '${_constDecl('x', '1')}',
      );
    });

    test('unregistered model language keeps null-tokenization fallback on later lines', () {
      const String languageId = 'colorize-state-unregistered';
      final MonacoModel model = monaco.createModel(
        id: 'unregistered.txt',
        text: 'first\nsecond',
        languageId: languageId,
      );
      expect(monaco.hasTokenizer(languageId), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk-text mtk-fallback">second</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        monaco.colorize('second', languageId: languageId),
      );
      // The null tokenizer emits one zero-length token for an empty line, as
      // in upstream `nullTokenize` + `convertToEndOffset`.
      final MonacoModel emptyLine = monaco.createModel(
        id: 'unregistered-empty.txt',
        text: 'first\n',
        languageId: languageId,
      );
      expect(
        monaco.colorizeModelLine(emptyLine, 2),
        '<span class="mtk-text mtk-fallback"></span>',
      );
    });

    test(
      'a throwing tokenizer falls back to null tokenization for that line only',
      () {
        monaco.registerTokenizer(
          'colorize-state-throwing',
          const _ThrowingLineTokenizer(),
        );
        final MonacoModel model = monaco.createModel(
          id: 'throwing.probe',
          text: 'ok line\nthrow line\nok again',
          languageId: 'colorize-state-throwing',
        );
        expect(
          monaco.colorizeModelLine(model, 1),
          '<span class="mtk-keyword">ok line</span>',
        );
        // Upstream `safeTokenize` catches the throwing line, reports it with
        // `onUnexpectedError` and renders `nullTokenizeEncoded` with the line's
        // incoming state (still a registered language, so no fallback marker).
        expect(
          monaco.colorizeModelLine(model, 2),
          '<span class="mtk-text">throw line</span>',
        );
        // Tokenization resumes normally on the next line.
        expect(
          monaco.colorizeModelLine(model, 3),
          '<span class="mtk-keyword">ok again</span>',
        );
        // `colorize` itself keeps upstream `_actualColorize`'s direct tokenizer
        // call, which is not the model's per-line `safeTokenize` path.
        expect(
          () => monaco.colorize(
            'throw line',
            languageId: 'colorize-state-throwing',
          ),
          throwsStateError,
        );
      },
    );
  });
}

/// Tokenizer whose middle line throws; other lines emit one `keyword` token.
///
/// Used to pin upstream `safeTokenize`'s catch-and-null-tokenize behavior on
/// the model tokenization path (`textModelTokens.ts:426-443`).
class _ThrowingLineTokenizer extends TokenizationSupport {
  const _ThrowingLineTokenizer();

  @override
  String get languageId => 'colorize-state-throwing';

  @override
  String get tokenPostfix => 'throwing';

  @override
  TokenizerState get initialState => const NullTokenizeState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    if (line.startsWith('throw')) {
      throw StateError('throwing tokenizer on "$line"');
    }
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    builder.add(0, line.length, 'keyword');
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}
