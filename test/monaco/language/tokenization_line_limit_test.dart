// Upstream-derived tests for `editor.maxTokenizationLineLength` (MON-F-59).
//
// Upstream reference:
//   * `standalone/common/monarch/monarchLexer.ts:480` (`tokenize`) and `:489`
//     (`tokenizeEncoded`): `if (line.length >= this._maxTokenizationLineLength)
//     return nullTokenize(this._languageId, lineState);` /
//     `nullTokenizeEncoded(...)`. The value comes from
//     `editor.maxTokenizationLineLength` (`:430`, updated on configuration
//     change `:434-437`).
//   * `workbench/services/textMate/browser/tokenizationSupport/
//     tokenizationSupportWithLineLimit.ts:40`: same `>=` check returning
//     `nullTokenizeEncoded(encodedLanguageId, state)`.
//   * `common/config/editorConfigurationSchema.ts:94-98`: `default: 20_000`.
//   * `standalone/browser/standaloneCodeEditor.ts:151`: the standalone
//     construction option `maxTokenizationLineLength?: number`.
//   * `standalone/test/browser/monarch.test.ts:400-431`
//     ("microsoft/monaco-editor#3025: Check maxTokenizationLineLength before
//     tokenizing"): with the limit set to 4, `'ham'` (length 3) is tokenized to
//     `ham.test`, and `'hamham'` (length 6) becomes the null-tokenization token
//     (`Token(0, '', 'test')`).
//
// The port canonicalises upstream's empty token type to `text` and drops the
// language postfix of unscoped tokens (see `null_tokenize.dart`), so the
// skipped line is one `text` token covering the whole line.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/line_limit.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

List<(int, int, String)> _triples(List<TokenizedToken> tokens) => tokens
    .map((TokenizedToken t) => (t.startIndex, t.endIndex, t.type))
    .toList();

/// Stateless state used by the Monarch-style `ham` tokenizer.
class _PlainState extends TokenizerState {
  const _PlainState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainState;

  @override
  bool operator ==(Object other) => other is _PlainState;

  @override
  int get hashCode => 0;
}

/// Port of the language definition from upstream `monarch.test.ts:400-431`:
/// `{ regex: /ham/, action: { token: 'ham' } }` with language id `test`.
class _HamTokenizer extends StatefulTokenizationSupport<_PlainState> {
  const _HamTokenizer();

  @override
  String get languageId => 'test';

  @override
  String get tokenPostfix => 'test';

  @override
  _PlainState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLineWithState(String line, _PlainState state) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    for (final RegExpMatch match in RegExp('ham').allMatches(line)) {
      builder.add(match.start, match.end, 'ham');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

/// Tokens whose entire line is a keyword; lets a skipped line (`text`) be told
/// apart from a tokenized line (anything produced by the support).
class _WholeLineTokenizer extends TokenizationSupport {
  const _WholeLineTokenizer();

  @override
  String get languageId => 'all';

  @override
  String get tokenPostfix => 'all';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length,
          type: line.isEmpty ? 'text' : 'keyword',
          scope: line.isEmpty ? '' : 'keyword.all',
          language: line.isEmpty ? '' : 'all',
        ),
      ],
      endState: state,
    );
  }
}

class _CommentState extends TokenizerState {
  const _CommentState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _CommentState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _CommentState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_CommentState($inComment)';
}

/// Stateful block-comment tokenizer: `/*` opens a comment that `*/` closes.
/// Every line inside the comment is one `comment` token; outside it, a line is
/// plain text. Used to prove that a skipped line keeps the incoming state.
class _CommentTokenizer extends StatefulTokenizationSupport<_CommentState> {
  const _CommentTokenizer();

  @override
  String get languageId => 'comments';

  @override
  String get tokenPostfix => 'cm';

  @override
  _CommentState get initialState => const _CommentState(false);

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    if (state.inComment) {
      builder.add(0, line.length, 'comment');
      return TokenizationLineResult(
        tokens: builder.build(),
        endState: _CommentState(!line.contains('*/')),
      );
    }
    if (line.startsWith('/*')) {
      builder.add(0, line.length, 'comment');
      return TokenizationLineResult(
        tokens: builder.build(),
        endState: _CommentState(!line.contains('*/')),
      );
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

void main() {
  group('upstream monarch.test.ts #3025: check maxTokenizationLineLength', () {
    test('a line at or above the limit is null-tokenized; a shorter line is not', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('test', const _HamTokenizer());
      registry.maxTokenizationLineLength = 4;

      // Document path (`safeTokenize` and `tokenize` alike).
      for (final TokenizedDocument doc in <TokenizedDocument>[
        registry.safeTokenize('ham\nhamham', languageId: 'test'),
        registry.tokenize('ham\nhamham', languageId: 'test')!,
      ]) {
        expect(doc.lines, hasLength(2));
        // Length 3 < 4: tokenized by the registered tokenizer.
        expect(_triples(doc.lines[0].tokens), <(int, int, String)>[
          (0, 3, 'ham'),
        ]);
        expect(doc.lines[0].tokens.single.scope, 'ham.test');
        // Length 6 >= 4: upstream nullTokenize -> one empty-type (`text`) token
        // at offset 0, converted to the whole line. Upstream `Token(0, '', 'test')`.
        expect(_triples(doc.lines[1].tokens), <(int, int, String)>[
          (0, 6, 'text'),
        ]);
        expect(doc.lines[1].tokens.single.scope, '');
        expect(doc.lines[1].tokens.single.language, '');
      }

      // Line-level path: the `>=` boundary means length 4 is already skipped.
      expect(
        _triples(registry.safeTokenizeLine('ham', languageId: 'test').tokens),
        <(int, int, String)>[(0, 3, 'ham')],
      );
      expect(
        _triples(registry.safeTokenizeLine('hamm', languageId: 'test').tokens),
        <(int, int, String)>[(0, 4, 'text')],
      );
      expect(
        _triples(registry.safeTokenizeLine('ham ', languageId: 'test').tokens),
        <(int, int, String)>[(0, 4, 'text')],
      );
      expect(
        _triples(registry.tokenizeLine('hamm', languageId: 'test')!.tokens),
        <(int, int, String)>[(0, 4, 'text')],
      );
    });

    test('the skipped line keeps the incoming tokenizer state', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('comments', const _CommentTokenizer());
      registry.maxTokenizationLineLength = 8;

      // Control: length 7 < 8 is tokenized, and line 2 is inside the comment
      // opened on line 1.
      final TokenizedDocument short = registry.safeTokenize(
        '/*\nabcdefg\n*/',
        languageId: 'comments',
      );
      expect(_triples(short.lines[1].tokens), <(int, int, String)>[
        (0, 7, 'comment'),
      ]);

      // Length 8 == limit: skipped. Upstream returns the *input* state
      // (`nullTokenize(this._languageId, lineState)`), so line 3 still starts
      // inside the block comment opened on line 1.
      final TokenizedDocument doc = registry.safeTokenize(
        '/*\nabcdefgh\n*/',
        languageId: 'comments',
      );
      expect(_triples(doc.lines[0].tokens), <(int, int, String)>[
        (0, 2, 'comment'),
      ]);
      expect(doc.lines[0].endState, const _CommentState(true));
      expect(_triples(doc.lines[1].tokens), <(int, int, String)>[
        (0, 8, 'text'),
      ]);
      expect(doc.lines[1].endState, const _CommentState(true));
      expect(doc.lines[1].endState.equals(doc.lines[0].endState), isTrue);
      // If the state had been reset, `*/` would fall through to `text`.
      expect(_triples(doc.lines[2].tokens), <(int, int, String)>[
        (0, 2, 'comment'),
      ]);
      expect(doc.lines[2].endState, const _CommentState(false));

      // Explicit incoming state at the line-level seam is returned unchanged.
      final TokenizationLineResult byLine = registry.safeTokenizeLine(
        '*/xxxxxx', // length 8 >= 8
        languageId: 'comments',
        state: const _CommentState(true),
      );
      expect(_triples(byLine.tokens), <(int, int, String)>[(0, 8, 'text')]);
      expect(byLine.endState, const _CommentState(true));
    });
  });

  group('default and option surface', () {
    test('default is the upstream schema default 20000', () {
      expect(kDefaultMaxTokenizationLineLength, 20000);
      expect(LanguageTokenizationRegistry().maxTokenizationLineLength, 20000);
      final MonacoEditorOptions defaults = MonacoEditorOptions.defaults;
      expect(defaults.maxTokenizationLineLength, 20000);
      expect(defaults.optionValue('maxTokenizationLineLength'), 20000);
    });

    test('the default 20000 threshold is applied at or above the limit', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('all', const _WholeLineTokenizer());
      final String below = 'a' * 19999;
      final String atLimit = 'a' * 20000;
      expect(
        _triples(registry.safeTokenizeLine(below, languageId: 'all').tokens),
        <(int, int, String)>[(0, 19999, 'keyword')],
      );
      expect(
        _triples(registry.safeTokenizeLine(atLimit, languageId: 'all').tokens),
        <(int, int, String)>[(0, 20000, 'text')],
      );
    });

    test(
      'typed option: constructor, optionValue, copyWith, equality, hash',
      () {
        final MonacoEditorOptions a = MonacoEditorOptions(
          maxTokenizationLineLength: 4,
        );
        expect(a.maxTokenizationLineLength, 4);
        expect(a.optionValue('maxTokenizationLineLength'), 4);
        expect(a.copyWith().maxTokenizationLineLength, 4);
        final MonacoEditorOptions b = a.copyWith(
          maxTokenizationLineLength: 100,
        );
        expect(b.maxTokenizationLineLength, 100);
        expect(b.optionValue('maxTokenizationLineLength'), 100);
        final MonacoEditorOptions c = MonacoEditorOptions(
          maxTokenizationLineLength: 4,
        );
        expect(a, c);
        expect(a.hashCode, c.hashCode);
        expect(a, isNot(MonacoEditorOptions.defaults));
        expect(a, isNot(MonacoEditorOptions(maxTokenizationLineLength: 5)));

        // Not one of the 180 `EditorOption` keys: registered separately so the
        // captured options reference stays intact.
        expect(
          monacoOptionSpecs.any(
            (MonacoOptionSpec spec) => spec.key == 'maxTokenizationLineLength',
          ),
          isFalse,
        );
        final MonacoOptionSpec? spec =
            monacoStandaloneOptionSpecByKey['maxTokenizationLineLength'];
        expect(spec, isNotNull);
        expect(spec!.defaultValue, 20000);
        expect(spec.type, 'integer');
        expect(spec.note, isNotEmpty);
      },
    );
  });

  group('registry seam (Monaco / model tokenization)', () {
    test('Monaco.tokenize uses the facade threshold and keeps real source', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      monaco.registerTokenizer('test', const _HamTokenizer());
      monaco.maxTokenizationLineLength = 4;

      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'ham\nhamham',
        languageId: 'test',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.usedFallback, isFalse);
      expect(
        result.tokens
            .map(
              (MonacoToken t) => (
                t.text,
                t.startIndex,
                t.endIndex,
                t.type,
                t.scope,
                t.isFallback,
              ),
            )
            .toList(),
        <(String, int, int, String, String?, bool)>[
          ('ham', 0, 3, 'ham', 'ham.test', false),
          ('hamham', 4, 10, 'text', null, false),
        ],
      );
    });

    test('built-in registered tokenizers honor the threshold', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      const String line = 'var x = 1;'; // length 10
      monaco.maxTokenizationLineLength = 10;
      MonacoTokenizationResult result = monaco.tokenizeResult(
        line,
        languageId: 'javascript',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.usedFallback, isFalse);
      expect(result.tokens, hasLength(1));
      expect(result.tokens.single.text, line);
      expect(result.tokens.single.type, 'text');
      expect(result.tokens.single.scope, isNull);
      expect(result.tokens.single.startIndex, 0);
      expect(result.tokens.single.endIndex, line.length);
      expect(result.tokens.single.isFallback, isFalse);

      // One below the limit the real tokenizer runs.
      monaco.maxTokenizationLineLength = 11;
      result = monaco.tokenizeResult(line, languageId: 'javascript');
      expect(result.tokens.length, greaterThan(1));
      expect(result.tokens.any((MonacoToken t) => t.type == 'keyword'), isTrue);
      expect(result.tokens.any((MonacoToken t) => t.type == 'text'), isTrue);
    });

    test(
      'a TextModel bound to the registry skips long lines and keeps state',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('comments', const _CommentTokenizer());
        registry.maxTokenizationLineLength = 8;
        final TextModel model = TextModel.createFromString(
          '/*\nabcdefgh\n*/',
          languageId: 'comments',
        )..attach();
        addTearDown(model.dispose);
        model.tokenization.bindTokenizationRegistry(registry);

        final ModelLineTokens line2 = model.getLineTokens(2);
        expect(_triples(line2.tokens), <(int, int, String)>[(0, 8, 'text')]);
        expect(line2.endState, const _CommentState(true));
        // Line 3 is still inside the comment, so the state survived the skip.
        expect(_triples(model.getLineTokens(3).tokens), <(int, int, String)>[
          (0, 2, 'comment'),
        ]);

        // Changing the limit notifies the registry's listeners (the bound model
        // drops its cache) and line 2 is now tokenized: 8 < 9.
        registry.maxTokenizationLineLength = 9;
        expect(_triples(model.getLineTokens(2).tokens), <(int, int, String)>[
          (0, 8, 'comment'),
        ]);
      },
    );

    test(
      'port deviation: the registry-wide check also truncates JSON/JSONC',
      () {
        // Upstream standalone JSON is registered through
        // `monaco.languages.setTokensProvider(languageId,
        // createTokenizationSupport(true))` (`jsonMode.ts:106`), a
        // TokensProvider adapter (`standaloneLanguages.ts:436`), not a
        // `MonarchTokenizer`; it is not wrapped by
        // `TokenizationSupportWithLineLimit` (workbench TextMate only), so
        // upstream JSON keeps tokenizing long lines. The port applies the
        // registry-wide threshold uniformly; pinned here so the deviation is
        // deliberate and visible.
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        const String json = '{"a": 1}';
        expect(
          monaco.tokenize(json, languageId: 'json').length,
          greaterThan(1),
        );
        monaco.maxTokenizationLineLength = json.length;
        final List<MonacoToken> tokens = monaco.tokenize(
          json,
          languageId: 'json',
        );
        expect(tokens, hasLength(1));
        expect(tokens.single.type, 'text');
        expect(tokens.single.startIndex, 0);
        expect(tokens.single.endIndex, json.length);
      },
    );
  });

  test('TokenizationSupportWithLineLimit mirrors the workbench wrapper', () {
    const TokenizationSupportWithLineLimit wrapper =
        TokenizationSupportWithLineLimit(
          actual: _HamTokenizer(),
          maxTokenizationLineLength: 4,
        );
    expect(wrapper.languageId, 'test');
    expect(wrapper.tokenPostfix, 'test');
    expect(
      _triples(wrapper.tokenizeLine('ham', const _PlainState()).tokens),
      <(int, int, String)>[(0, 3, 'ham')],
    );
    final TokenizationLineResult skipped = wrapper.tokenizeLine(
      'hamm',
      const _PlainState(),
    );
    expect(_triples(skipped.tokens), <(int, int, String)>[(0, 4, 'text')]);
    expect(skipped.endState, const _PlainState());
  });

  test(
    'tokenizeLineWithLineLimit is the shared raw-support threshold helper',
    () {
      // Upstream consumers holding `TokenizationRegistry.get(languageId)`
      // (`inspectTokens.ts:164`, `bracketPairsImpl.ts:460`) get the limit from
      // the registered tokenizer itself. The port hands out raw supports, so
      // these consumers call this helper: `>=` threshold, `nullTokenize`
      // semantics (one whole-line `text`/`Other` token) and the incoming state
      // returned unchanged.
      const _CommentTokenizer support = _CommentTokenizer();

      // Length 8 == limit: skipped, state kept.
      final TokenizationLineResult skipped = tokenizeLineWithLineLimit(
        support: support,
        line: 'abcdefgh',
        state: const _CommentState(true),
        maxTokenizationLineLength: 8,
      );
      expect(_triples(skipped.tokens), <(int, int, String)>[(0, 8, 'text')]);
      expect(skipped.tokens.single.scope, isEmpty);
      expect(skipped.tokens.single.language, isEmpty);
      expect(skipped.endState, const _CommentState(true));

      // Length 7 < limit: the real tokenizer runs and returns its own state
      // transition (inside a block comment, without `*/` it stays in comment).
      final TokenizationLineResult tokenized = tokenizeLineWithLineLimit(
        support: support,
        line: 'abcdefg',
        state: const _CommentState(true),
        maxTokenizationLineLength: 8,
      );
      expect(_triples(tokenized.tokens), <(int, int, String)>[
        (0, 7, 'comment'),
      ]);
      expect(tokenized.endState, const _CommentState(true));

      // A short closer still leaves the comment.
      final TokenizationLineResult closed = tokenizeLineWithLineLimit(
        support: support,
        line: '*/',
        state: const _CommentState(true),
        maxTokenizationLineLength: 8,
      );
      expect(_triples(closed.tokens), <(int, int, String)>[(0, 2, 'comment')]);
      expect(closed.endState, const _CommentState(false));
    },
  );

  group('editor option wiring (upstream updateConfigurationService)', () {
    test('createEditor mirrors the option; option updates follow', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      expect(monaco.maxTokenizationLineLength, 20000);
      final MonacoEditorController controller = monaco.createEditor(
        text: 'const a = 1;',
        languageId: 'typescript',
        options: MonacoEditorOptions(maxTokenizationLineLength: 4),
      );
      // `Monaco.createEditor` behaves like `monaco.editor.create`: the
      // construction option updates the standalone configuration value
      // (`standaloneCodeEditor.ts:457` -> `standaloneServices.ts:801-820`).
      expect(monaco.tokenizers.maxTokenizationLineLength, 4);
      expect(monaco.maxTokenizationLineLength, 4);
      final MonacoTokenizationResult skipped = monaco.tokenizeResult(
        'const a = 1;',
        languageId: 'typescript',
      );
      expect(skipped.tokens, hasLength(1));
      expect(skipped.tokens.single.type, 'text');

      // `updateOptions` -> `updateConfigurationService` too
      // (`standaloneCodeEditor.ts:494-495`).
      controller.options = controller.options.copyWith(
        maxTokenizationLineLength: 100,
      );
      expect(monaco.tokenizers.maxTokenizationLineLength, 100);
      final MonacoTokenizationResult tokenized = monaco.tokenizeResult(
        'const a = 1;',
        languageId: 'typescript',
      );
      expect(tokenized.tokens.length, greaterThan(1));
      expect(
        tokenized.tokens.any((MonacoToken t) => t.type == 'keyword'),
        isTrue,
      );
    });

    testWidgets('a mounted editor attaches and mirrors its option changes', (
      WidgetTester tester,
    ) async {
      Future<void> pump(Monaco monaco, MonacoEditorController controller) =>
          tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: const MediaQueryData(),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: 200,
                    child: SemiCodeEditor(
                      controller: controller,
                      monaco: monaco,
                    ),
                  ),
                ),
              ),
            ),
          );

      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'const a = 1;',
        languageId: 'typescript',
        options: MonacoEditorOptions(maxTokenizationLineLength: 4),
      );
      addTearDown(controller.dispose);

      await pump(monaco, controller);
      await tester.pump();
      // `attachEditor` (`SemiCodeEditor` mount) applies the controller's
      // option to the facade's tokenizer registry.
      expect(monaco.tokenizers.maxTokenizationLineLength, 4);
      expect(
        monaco
            .tokenizeResult('const a = 1;', languageId: 'typescript')
            .tokens
            .single
            .type,
        'text',
      );

      controller.options = controller.options.copyWith(
        maxTokenizationLineLength: 100,
      );
      await tester.pump();
      expect(monaco.tokenizers.maxTokenizationLineLength, 100);
      expect(
        monaco
            .tokenizeResult('const a = 1;', languageId: 'typescript')
            .tokens
            .length,
        greaterThan(1),
      );
    });
  });
}
