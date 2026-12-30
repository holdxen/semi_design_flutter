// Upstream-derived WRITE-side parity of the model token store's `setTokens`
// seam — the "Ensure the last token covers the end of the text" clamp of
// `_massageTokens` (wave184, MON-CORE-01 residual from wave182 §6.3 /
// wave183 §6.2).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/tokens/contiguousTokensStore.ts:117-118` —
//     `setTokens(topLevelLanguageId, lineIndex, lineTextLength, tokens,
//     checkEquality)` runs `ContiguousTokensStore._massageTokens(...)` before
//     storing the entry;
//   * `:55-85` — `_massageTokens`: the ZERO-LENGTH fold (`:57-67`,
//     `EMPTY_LINE_TOKENS` unless the first token carries a different language
//     id), the empty-stream default (`:69-74`), and finally `:76-77`:
//
//     ```ts
//     // Ensure the last token covers the end of the text
//     tokens[tokens.length - 2] = lineTextLength;
//     ```
//
//     an UNCONDITIONAL assignment of the last token's end offset to the line
//     end — it both clamps an overshooting token down and extends an
//     undershooting one, and it is the only write-side step the port replays.
//
// The port stores provider streams raw at the tokenizer fills (those already
// end at the line end: `toClassicTokens` / `EncodedLineTokens.endOffsetTokens`
// force it, mirroring upstream's `LineTokens.convertToEndOffset` inside
// `safeTokenize`), and wave182/183 moved the other two `_massageTokens`
// branches to the READ seam (`_readStoredLine`, `text_model_tokens.dart`) —
// so only the test seams `setTokens` (typed) and `setEncodedTokens` (encoded)
// were still writing unclamped streams where upstream's single `setTokens`
// call would have clamped. This file pins the clamp at both seams, the
// "ONLY the clamp" property (no other normalization is replayed), that an
// ordinary write stays byte-identical (same list object — the `identical()`
// expectations several suites rely on), and the no-tokenizer control.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/encoded_tokens_provider.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Trivial classic support so the typed store's reads go through the cache
/// (with no support installed both reads return the null-tokenization
/// default and never look at the store — the control below pins that).
class _PlainTokenizer extends TokenizationSupport {
  const _PlainTokenizer();

  @override
  String get languageId => 'wave184';

  @override
  String get tokenPostfix => 'w4';

  @override
  TokenizerState get initialState => const NullTokenizeState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      TokenizationLineResult(
        tokens: <TokenizedToken>[
          TokenizedToken(startIndex: 0, endIndex: line.length, type: 'text'),
        ],
        endState: state,
      );
}

/// Encoded-only provider (its classic `tokenize` throws, like upstream's
/// `EncodedTokensProviderTokenizationSupport` adapter for a provider without
/// the optional `tokenize`) so `setEncodedTokens` writes go to a store the
/// encoded reads consult.
class _EncodedOnlyProvider extends MonacoEncodedTokensProvider {
  @override
  TokenizerState getInitialState() => const NullTokenizeState();

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) =>
      MonacoEncodedLineTokens(
        tokens: <int>[0, 0],
        endState: state,
      );
}

TextModel _model(String text, {String languageId = 'wave184'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('setTokens write-side line-end clamp (wave184)', () {
    test('a last token overshooting the line end is clamped on write (typed '
        'store, both reads)', () {
      // `_massageTokens` `contiguousTokensStore.ts:76-77`:
      // `tokens[tokens.length - 2] = lineTextLength` — upstream stores the
      // stream with the last END offset rewritten to the line length, so
      // `getTokens` (and every consumer of the seam) never sees a token that
      // runs past the end of the line.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _PlainTokenizer());
      model.tokenization.setTokens(1, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 10, type: 'string'),
      ]);

      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[
          const TokenizedToken(startIndex: 0, endIndex: 3, type: 'string'),
        ],
      );
      // The tokenizing read returns the same clamped store entry.
      expect(
        model.getLineTokens(1).tokens,
        <TokenizedToken>[
          const TokenizedToken(startIndex: 0, endIndex: 3, type: 'string'),
        ],
      );
    });

    test('a last token ending before the line end is extended to the line end '
        'on write (typed store)', () {
      // `:76-77` is an unconditional assignment, not a min(): a stream whose
      // last token stops short of the line end is extended so the last token
      // always covers the end of the text.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _PlainTokenizer());
      model.tokenization.setTokens(1, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 1, type: 'text'),
      ]);

      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[
          const TokenizedToken(startIndex: 0, endIndex: 3, type: 'text'),
        ],
      );
    });

    test('only the last token is rewritten — no other normalization is '
        'replayed (typed store)', () {
      // `_massageTokens` touches exactly one slot (`tokens[length - 2]`): the
      // first token keeps its (here: overshooting) end offset, tokens are not
      // re-sorted, re-based or merged. The zero-length / empty-stream
      // branches (`:57-74`) are the read-side folds wave182/183 already
      // ported and must NOT run again on write.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _PlainTokenizer());
      model.tokenization.setTokens(1, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 5, type: 'text'),
        const TokenizedToken(startIndex: 5, endIndex: 9, type: 'comment'),
      ]);

      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[
          const TokenizedToken(startIndex: 0, endIndex: 5, type: 'text'),
          const TokenizedToken(startIndex: 5, endIndex: 3, type: 'comment'),
        ],
      );
    });

    test('an ordinary write (last token already at the line end) is '
        'byte-identical — same list object', () {
      // The clamp is a no-op for the streams the tokenizer fills produce, so
      // the seam must not copy or rewrite anything: the `identical()`
      // expectations the registry / language suites rely on keep holding.
      final TextModel model = _model('abc');
      model.tokenization.setTokensProvider(const _PlainTokenizer());
      final List<TokenizedToken> injected = <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 3, type: 'keyword'),
      ];
      model.tokenization.setTokens(1, injected);

      expect(
        identical(
          model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
          injected,
        ),
        isTrue,
      );
      expect(identical(model.getLineTokens(1).tokens, injected), isTrue);
    });

    test('without a tokenizer the reads keep the null-tokenization default '
        '(control)', () {
      // No support installed: both reads ignore the store entirely (upstream
      // `safeTokenize` fallback), so a clamped write cannot surface — the
      // control pins that the clamp changes nothing on this path.
      final TextModel model = _model('abc');
      expect(model.tokenization.tokenizationSupport, isNull);
      model.tokenization.setTokens(1, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 10, type: 'string'),
      ]);

      expect(
        model.getLineTokens(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
      expect(
        model.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        <TokenizedToken>[nullTokenizeToken(3)],
      );
    });

    test('the encoded setTokens seam clamps the last end offset on write', () {
      // Upstream's single model store IS the encoded one, so upstream
      // `setTokens` (`:117-118`) massages the ENCODED stream; the port's
      // encoded test seam `setEncodedTokens` must replay the same `:76-77`
      // assignment on its end-offset pairs — visible through the raw store
      // read and through the typed decode the gates consume.
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register(
              'encClamp',
              EncodedTokensProviderTokenizationSupport(
                languageId: 'encClamp',
                provider: _EncodedOnlyProvider(),
                tokenPostfix: 'ec',
              ),
            );
      final TextModel model = _model('abc', languageId: 'encClamp');
      model.tokenization.bindTokenizationRegistry(registry);
      final int meta = EncodedTokenAttributes.set(
        0,
        tokenType: OptionalStandardTokenType.string,
      );

      model.tokenization.setEncodedTokens(1, <int>[10, meta]);

      expect(
        model.tokenization
            .getLineEncodedTokensWithoutTokenizing(1)!
            .tokens,
        <int>[3, meta],
      );
      // Behavior-level consequence: the decoded read the auto-closing /
      // electric gates perform shows the clamped token too.
      expect(
        model.tokenization.getLineTokensFromEncodedStoreWithoutTokenizing(1)!
            .tokens,
        <TokenizedToken>[
          const TokenizedToken(startIndex: 0, endIndex: 3, type: 'string'),
        ],
      );
    });

    test('an ordinary encoded write (last end already at the line end) is '
        'unchanged (control)', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register(
              'encClamp',
              EncodedTokensProviderTokenizationSupport(
                languageId: 'encClamp',
                provider: _EncodedOnlyProvider(),
                tokenPostfix: 'ec',
              ),
            );
      final TextModel model = _model('abc', languageId: 'encClamp');
      model.tokenization.bindTokenizationRegistry(registry);
      final int meta = EncodedTokenAttributes.set(
        0,
        tokenType: OptionalStandardTokenType.other,
      );

      model.tokenization.setEncodedTokens(1, <int>[3, meta]);

      expect(
        model.tokenization
            .getLineEncodedTokensWithoutTokenizing(1)!
            .tokens,
        <int>[3, meta],
      );
    });
  });
}
