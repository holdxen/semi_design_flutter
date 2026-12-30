// Upstream-derived read parity of the model token store's empty-line and
// empty-stream handling (wave182, MON-CORE-01).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/tokens/contiguousTokensStore.ts:39-56` —
//     `getTokens`: a line whose stored stream is `EMPTY_LINE_TOKENS` (or a
//     line missing from the store) is read back as ONE token
//     `[lineText.length, getDefaultMetadata(topLevelLanguageId)]`;
//   * `:55-85` — `_massageTokens` (run by `setTokens`, `:117-118`): a
//     ZERO-LENGTH line collapses to `EMPTY_LINE_TOKENS` unless its first
//     token carries a *different* language id (`hasDifferentLanguageId`,
//     the embedded-region escape), and a stored stream without tokens
//     becomes the default whole-line `Other` token;
//   * `:247-257` — `getDefaultMetadata`: `StandardTokenType.Other` plus
//     `BALANCED_BRACKETS_MASK` ("If there is no grammar, we just take a
//     guess and try to match brackets").
//
// The port's `TextModelTokenization.getLineTokensWithoutTokenizing` is the
// read half of that store (`editor_view/text_model_tokens.dart`); this file
// pins that its result for a stored empty line / empty stream equals
// upstream's `getTokens` read, that the embedded-language escape is kept,
// and that the end state (next line's start state) survives the fold.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

class _CommentState extends TokenizerState {
  const _CommentState({this.inComment = false});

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
}

/// Block-comment tokenizer in the port's built-in shape: everything from an
/// unterminated `/*` to its `*/` (or the end of input) is a `comment` token
/// and an EMPTY line emits NO token at all — `TokenLineBuilder.build()`
/// returns `const []` for `line.isEmpty` (`tokenization_types.dart:361-362`).
class _BlockCommentTokenizer
    extends StatefulTokenizationSupport<_CommentState> {
  const _BlockCommentTokenizer();

  @override
  String get languageId => 'wave182';

  @override
  String get tokenPostfix => 'w2';

  @override
  _CommentState get initialState => const _CommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'w2',
    );
    int offset = 0;
    bool inComment = state.inComment;
    while (offset < line.length) {
      if (inComment) {
        final int end = line.indexOf('*/', offset);
        if (end < 0) {
          builder.add(offset, line.length, 'comment');
          offset = line.length;
          break;
        }
        builder.add(offset, end + 2, 'comment');
        offset = end + 2;
        inComment = false;
        continue;
      }
      final int start = line.indexOf('/*', offset);
      if (start < 0) break;
      builder.add(offset, start, 'text');
      builder.add(start, start + 2, 'comment');
      offset = start + 2;
      inComment = true;
    }
    return TokenizationLineResult(
      tokens: builder.build(),
      endState: _CommentState(inComment: inComment),
    );
  }
}

/// The TextMate shape: a grammar tokenizes `''` from the carried stack, so
/// the empty line inside the block comment still carries ONE `comment`
/// token — the shape upstream's `_massageTokens` folds away on write.
class _EmptyLineEmittingTokenizer
    extends StatefulTokenizationSupport<_CommentState> {
  const _EmptyLineEmittingTokenizer();

  @override
  String get languageId => 'wave182';

  @override
  String get tokenPostfix => 'w2';

  @override
  _CommentState get initialState => const _CommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    bool inComment = state.inComment;
    if (line.isEmpty) {
      // The carried stack emits a token for `''` with the model's OWN
      // language postfix (top-level language id upstream).
      return TokenizationLineResult(
        tokens: <TokenizedToken>[
          TokenizedToken(
            startIndex: 0,
            endIndex: 0,
            type: 'comment',
            scope: 'comment.w2',
            language: 'w2',
          ),
        ],
        endState: _CommentState(inComment: inComment),
      );
    }
    if (line.contains('/*')) inComment = true;
    if (line.contains('*/')) inComment = false;
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'text'),
      ],
      endState: _CommentState(inComment: inComment),
    );
  }
}

/// Same shape as [_EmptyLineEmittingTokenizer] but the empty-line token
/// carries a DIFFERENT language postfix (`js`) — upstream's embedded-region
/// escape keeps such a token instead of folding it.
class _EmbeddedEmptyLineTokenizer extends _EmptyLineEmittingTokenizer {
  const _EmbeddedEmptyLineTokenizer();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    if (line.isEmpty) {
      return TokenizationLineResult(
        tokens: <TokenizedToken>[
          const TokenizedToken(
            startIndex: 0,
            endIndex: 0,
            type: 'comment',
            scope: 'comment.js',
            language: 'js',
          ),
        ],
        endState: state,
      );
    }
    return super.tokenizeLineWithState(line, state);
  }
}

/// A registered language whose support owns the `js` postfix, so the store's
/// postfix -> language id mapping resolves `js` to a real embedded language.
class _JsTokenizer extends TokenizationSupport {
  const _JsTokenizer();

  @override
  String get languageId => 'js';

  @override
  String get tokenPostfix => 'js';

  @override
  TokenizerState get initialState => const _CommentState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      TokenizationLineResult(
        tokens: <TokenizedToken>[
          TokenizedToken(startIndex: 0, endIndex: line.length, type: 'text'),
        ],
        endState: state,
      );
}

TextModel _model(String text, {String languageId = 'wave182'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('getLineTokensWithoutTokenizing mirrors getTokens/_massageTokens '
      '(wave182)', () {
    test('a tokenized empty line reads back as one default Other token', () {
      // Line 2 opens the block comment, line 3 is EMPTY while it is open:
      // the tokenizer stores `[]` (`TokenLineBuilder.build()`), upstream's
      // store stores `EMPTY_LINE_TOKENS` and reads it back as
      // `[0, getDefaultMetadata]` — one `Other` token covering the line.
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.setTokensProvider(const _BlockCommentTokenizer());
      model.tokenization.forceTokenization(3);

      final ModelLineTokens line3 = model.tokenization
          .getLineTokensWithoutTokenizing(3);
      expect(line3.tokens, <TokenizedToken>[nullTokenizeToken(0)]);
      // The tokenizer's end state is the next line's start state and must
      // survive the fold (upstream keeps the state store separate from the
      // token store).
      expect(line3.endState, const _CommentState(inComment: true));
      // Line 4 (`*/`) still tokenizes from the carried state.
      model.tokenization.forceTokenization(4);
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(4).tokens,
        isNotEmpty,
      );
    });

    test('an empty-line token of the model language folds to the default '
        'Other token', () {
      // The TextMate shape: the provider emits a `comment` token for `''`
      // with the model's own postfix. Upstream `_massageTokens`
      // (`contiguousTokensStore.ts:57-67`) folds it to `EMPTY_LINE_TOKENS`
      // because `getLanguageId(tokens[1]) === topLevelLanguageId`, so
      // `getTokens` reads one default `Other` token.
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('wave182', const _EmptyLineEmittingTokenizer());
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.bindTokenizationRegistry(registry);
      model.tokenization.forceTokenization(3);

      final ModelLineTokens line3 = model.tokenization
          .getLineTokensWithoutTokenizing(3);
      expect(line3.tokens, <TokenizedToken>[nullTokenizeToken(0)]);
      expect(line3.endState, const _CommentState(inComment: true));
    });

    test('an empty-line token of a different language is kept (embedded '
        'region)', () {
      // `_massageTokens`' `hasDifferentLanguageId` escape: when the first
      // token's language id differs from the model's top-level language the
      // raw stream is stored and read back unchanged, so the embedded
      // `comment.js` token on the empty line stays a comment.
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('wave182', const _EmbeddedEmptyLineTokenizer())
        ..register('js', const _JsTokenizer());
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.bindTokenizationRegistry(registry);
      model.tokenization.forceTokenization(3);

      final ModelLineTokens line3 = model.tokenization
          .getLineTokensWithoutTokenizing(3);
      expect(line3.tokens, hasLength(1));
      expect(line3.tokens.single.type, 'comment');
      expect(line3.tokens.single.language, 'js');
      expect(line3.endState, const _CommentState(inComment: true));
    });

    test('an empty token list on a non-empty line reads as the default '
        'whole-line Other token', () {
      // `_massageTokens` (`:69-74`): a stored stream without tokens becomes
      // `[lineTextLength, getDefaultMetadata]`, so `getTokens` never reports
      // an empty token list for a tokenized line.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _BlockCommentTokenizer());
      model.tokenization.setTokens(1, const <TokenizedToken>[]);

      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
    });

    test('without a tokenizer the whole-line Other read is unchanged', () {
      // No support installed: upstream `nullTokenizeEncoded` fallback, one
      // `Other` token covering the line (empty line: zero length) — the
      // wave182 fold must not touch this branch.
      final TextModel model = _model('abc\n');
      expect(model.tokenization.tokenizationSupport, isNull);
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(2).tokens,
        <TokenizedToken>[nullTokenizeToken(0)],
      );
    });
  });
}
