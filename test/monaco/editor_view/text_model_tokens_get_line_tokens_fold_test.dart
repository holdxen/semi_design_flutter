// Upstream-derived read parity of `getLineTokens` — the TOKENIZING store
// read — with the model token store's empty-line / empty-stream handling
// (wave183, MON-CORE-01 residual from wave182 §6.1).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/tokenizationTextModelPart.ts:73-76` — the
//     `getLineTokens(lineNumber)` contract: "The tokens might be inaccurate.
//     Use `forceTokenization` to ensure accurate tokens" — a pure store read;
//   * `src/vs/editor/common/model/tokens/abstractSyntaxTokenBackend.ts:181`
//     — the abstract `getLineTokens`, implemented by
//     `src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:
//     279-300` as `this._tokens.getTokens(languageId, lineNumber - 1,
//     lineText)` — the SAME `ContiguousTokensStore` read
//     `getLineTokensWithoutTokenizing` mirrors;
//   * `src/vs/editor/common/tokens/contiguousTokensStore.ts:36-52` —
//     `getTokens`: a stored entry that is `EMPTY_LINE_TOKENS` (or a line
//     missing from the store) is read back as ONE token
//     `[lineText.length, getDefaultMetadata(topLevelLanguageId)]`;
//   * `:55-85` — `_massageTokens` (run by `setTokens`, `:117-118`): a
//     ZERO-LENGTH line collapses to `EMPTY_LINE_TOKENS` unless its first
//     token carries a *different* language id (`hasDifferentLanguageId`,
//     the embedded-region escape), and a stored stream without tokens
//     becomes the default whole-line `Other` token;
//   * `:247-257` — `getDefaultMetadata`: `StandardTokenType.Other` plus
//     `BALANCED_BRACKETS_MASK`.
//
// The port stores the raw provider stream (no write-side massage), so both
// reads must fold at the read seam: wave182 folded
// `getLineTokensWithoutTokenizing` (`_readStoredLine`), wave183 applies the
// identical fold to `getLineTokens` (which tokenizes the invalid suffix
// first — the port's documented eager deviation — and then performs the
// same store read). This file pins that the two reads agree for the fold
// cases, that the embedded-language escape is kept, that the end state
// survives, and that ordinary lines keep returning the SAME cached object
// (the `identical()` expectations several suites rely on).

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
  String get languageId => 'wave183';

  @override
  String get tokenPostfix => 'w3';

  @override
  _CommentState get initialState => const _CommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'w3',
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
/// token — the shape upstream's `_massageTokens` folds away on write and the
/// store's read folds away on read.
class _EmptyLineEmittingTokenizer
    extends StatefulTokenizationSupport<_CommentState> {
  const _EmptyLineEmittingTokenizer();

  @override
  String get languageId => 'wave183';

  @override
  String get tokenPostfix => 'w3';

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
            scope: 'comment.w3',
            language: 'w3',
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

TextModel _model(String text, {String languageId = 'wave183'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('getLineTokens mirrors getTokens/_massageTokens (wave183)', () {
    test('a tokenized empty line reads back as one default Other token', () {
      // Line 2 opens the block comment, line 3 is EMPTY while it is open:
      // the tokenizer stores `[]` (`TokenLineBuilder.build()`), upstream's
      // store stores `EMPTY_LINE_TOKENS` and reads it back as
      // `[0, getDefaultMetadata]` — one `Other` token covering the line.
      // The tokenizing read (`getLineTokens`) must fold exactly like the
      // pure read (`getLineTokensWithoutTokenizing`, wave182).
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.setTokensProvider(const _BlockCommentTokenizer());

      final ModelLineTokens line3 = model.getLineTokens(3);
      expect(line3.tokens, <TokenizedToken>[nullTokenizeToken(0)]);
      // The tokenizer's end state is the next line's start state and must
      // survive the fold (upstream keeps the state store separate from the
      // token store).
      expect(line3.endState, const _CommentState(inComment: true));
      // The two reads agree token-for-token on the folded line.
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(3).tokens,
        line3.tokens,
      );
      // Line 4 (`*/`) still tokenizes from the carried state.
      model.getLineTokens(4);
      expect(model.tokenization.getLineTokensWithoutTokenizing(4).tokens, isNotEmpty);
    });

    test('an empty-line token of the model language folds to the default '
        'Other token', () {
      // The TextMate shape: the provider emits a `comment` token for `''`
      // with the model's own postfix. Upstream `_massageTokens`
      // (`contiguousTokensStore.ts:57-67`) folds it to `EMPTY_LINE_TOKENS`
      // because `getLanguageId(tokens[1]) === topLevelLanguageId`, so
      // `getTokens` reads one default `Other` token — from BOTH store reads.
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('wave183', const _EmptyLineEmittingTokenizer());
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.bindTokenizationRegistry(registry);

      final ModelLineTokens line3 = model.getLineTokens(3);
      expect(line3.tokens, <TokenizedToken>[nullTokenizeToken(0)]);
      expect(line3.endState, const _CommentState(inComment: true));
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(3).tokens,
        line3.tokens,
      );
    });

    test('an empty-line token of a different language is kept (embedded '
        'region)', () {
      // `_massageTokens`' `hasDifferentLanguageId` escape: when the first
      // token's language id differs from the model's top-level language the
      // raw stream is stored and read back unchanged, so the embedded
      // `comment.js` token on the empty line stays a comment — in the
      // tokenizing read too (control: this branch must NOT fold).
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('wave183', const _EmbeddedEmptyLineTokenizer())
        ..register('js', const _JsTokenizer());
      final TextModel model = _model('  {\n/*\n\n*/');
      model.tokenization.bindTokenizationRegistry(registry);

      final ModelLineTokens line3 = model.getLineTokens(3);
      expect(line3.tokens, hasLength(1));
      expect(line3.tokens.single.type, 'comment');
      expect(line3.tokens.single.language, 'js');
      expect(line3.endState, const _CommentState(inComment: true));
    });

    test('an empty token list on a non-empty line reads as the default '
        'whole-line Other token', () {
      // `_massageTokens` (`:69-74`): a stored stream without tokens becomes
      // `[lineTextLength, getDefaultMetadata]`, so `getTokens` never reports
      // an empty token list for a tokenized line — from either read.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _BlockCommentTokenizer());
      model.tokenization.setTokens(1, const <TokenizedToken>[]);

      expect(
        model.getLineTokens(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
    });

    test('without a tokenizer the whole-line Other read is unchanged', () {
      // No support installed: upstream `nullTokenizeEncoded` fallback, one
      // `Other` token covering the line (empty line: zero length) — the
      // fold must not touch this branch (control, both reads).
      final TextModel model = _model('abc\n');
      expect(model.tokenization.tokenizationSupport, isNull);
      expect(
        model.getLineTokens(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
      expect(model.getLineTokens(1).endState, isA<NullTokenizeState>());
      expect(
        model.getLineTokens(2).tokens,
        <TokenizedToken>[nullTokenizeToken(0)],
      );
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
    });

    test('a line missing from the store reads as the default whole-line '
        'Other token', () {
      // Upstream `getTokens` (`contiguousTokensStore.ts:44-51`): a line the
      // store has no entry for reads back as the default whole-line
      // `[lineText.length, getDefaultMetadata]` stream — never `[]`. The
      // port reaches that state only through the `setTokens` test seam's
      // unfilled slots (`_ensureValidThrough` fills every line it marks
      // valid), and both reads must agree on it.
      final TextModel model = _model('ab\ncd');
      model.tokenization.setTokensProvider(const _BlockCommentTokenizer());
      model.tokenization.setTokens(2, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 2, type: 'text'),
      ]);

      expect(
        model.getLineTokens(1).tokens,
        <TokenizedToken>[nullTokenizeToken(2)],
      );
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(2)],
      );
    });

    test('ordinary tokenized lines keep returning the cached object', () {
      // The fold only allocates for the fold cases: a line with tokens and
      // a length above 0 returns the SAME cached `ModelLineTokens` (and the
      // same token list) every time, which the `identical()` expectations
      // in the registry / language-configuration suites rely on.
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('wave183', const _EmptyLineEmittingTokenizer());
      final TextModel model = _model('ab\n\ncd');
      model.tokenization.bindTokenizationRegistry(registry);

      final ModelLineTokens line3 = model.getLineTokens(3);
      expect(line3.tokens.single.type, 'text');
      expect(identical(model.getLineTokens(3), line3), isTrue);
      expect(identical(model.getLineTokens(3).tokens, line3.tokens), isTrue);
      // …and the empty line of the same document still folds (the object
      // identity above must not come from folding everything away).
      expect(
        model.getLineTokens(2).tokens,
        <TokenizedToken>[nullTokenizeToken(0)],
      );
    });
  });
}
