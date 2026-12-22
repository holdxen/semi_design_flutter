// Upstream-derived tests for the wave139 encoded model token store
// (`common/model/textModelTokens.ts` / `tokenizerSyntaxTokenBackend.ts` /
// `contiguousTokensStore.ts`).
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `common/model/textModelTokens.ts:59-75` `updateTokensUntilLine`: from
//     the first invalid line through the requested line, each line goes
//     through `safeTokenize` with the previous line's end state, and the end
//     state is stored.
//   * `:426-443` `safeTokenize`: `tokenizeEncoded(text, hasEOL, state.clone())`
//     in try/catch; on a throw (or with no tokenizer) the line is
//     `nullTokenizeEncoded(encodeLanguageId(languageId), state)`; then
//     `LineTokens.convertToEndOffset(r.tokens, text.length)`.
//   * `:124-139` `hasAccurateTokensForLine` / `isCheapToTokenize` and
//     `tokenizerSyntaxTokenBackend.ts:258-276` `forceTokenization` /
//     `hasAccurateTokensForLine` / `isCheapToTokenize`.
//   * `tokenizerSyntaxTokenBackend.ts:97-114` `initializeTokenization`: a
//     throwing `getInitialState()` is treated as "no tokenizer" for the model.
//   * `contiguousTokensStore.ts:36-52` `getTokens`: a line not in the store
//     yields `[lineText.length, getDefaultMetadata(encodeLanguageId(languageId))]`
//     (`:247-257`: `Other`, no font style, default foreground/background,
//     `BALANCED_BRACKETS_MASK`).
//   * `tokenizerSyntaxTokenBackend.ts:211-226` `handleDidChangeContent`: an
//     edit invalidates the token store / end states from the changed line.
//     The port's on-demand store keeps its documented deviation: the suffix
//     starting at the first changed line is dropped instead of partially
//     adjusted.
//   * `tokenizerSyntaxTokenBackend.ts:49-57` registry change listener: a
//     support registration/replacement/removal, `setColorMap` or a line-limit
//     change (`:408-416` / port `maxTokenizationLineLength`) flushes the store.
//   * `textModel.ts:2094-2102` `setLanguage`: resets tokenization, then the
//     backend is recreated from the registry for the new language.
//   * `common/tokens/lineTokens.ts:99-247` `LineTokens` getters: end-offset
//     pairs, metadata, `getLanguageId`, `getClassName`,
//     `findTokenIndexAtOffset`.
//
// Port layout: `TextModelTokenization` keeps the classic `ModelLineTokens`
// store for the typed renderer unchanged and a parallel encoded store
// (`_encodedLineCache`: `ModelLineEncodedTokens` = end-offset pairs + end
// state) for an active `EncodedTokenizationSupport`. The encoded-only
// provider's classic `getLineTokens` path keeps its documented
// `nullTokenize` fallback. `MonacoModel.tokenization` owns the same part over
// a `TextModel.wrap(document)` view; `Monaco.colorizeModelLine`'s store reuse
// is tested in `test/monaco/standalone/encoded_model_store_upstream_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/encoded_line_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokens_provider.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/encoded_tokens_provider.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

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

/// Encoded manual provider (`MonacoEncodedTokensProvider`) whose metadata is
/// built through `EncodedTokenAttributes.set` and records every call:
///   * `/*...` (or a line while in comment) -> one comment/italic token with
///     [foreground], closing on `*/`;
///   * `let x` -> `[0, Other/bold/fg5], [4, String/underline/fg6/bg3]`;
///   * any other non-empty line -> one `[0, Other/fg4]` token;
///   * an empty line -> no tokens;
///   * [throwOn] lines throw from `tokenizeEncoded`; [throwInitial] throws
///     from `getInitialState`;
///   * the optional classic `tokenize` records and throws the upstream
///     encoded adapter's `'Not supported!'` error (encoded-only provider).
class _EncodedModelProvider extends MonacoEncodedTokensProvider {
  _EncodedModelProvider({
    required this.languageId,
    this.throwOn = const <String>{},
    this.throwInitial = false,
    this.foreground = 9,
  });

  final String languageId;

  /// The encoded language slot written into every metadata word (7 decodes to
  /// `encA` in the test decoder; 9 to `encB`).
  static const int encodedLanguageId = 7;
  final Set<String> throwOn;
  final bool throwInitial;
  final int foreground;

  int initialCalls = 0;
  final List<(String, TokenizerState)> encodedCalls =
      <(String, TokenizerState)>[];
  final List<(String, TokenizerState)> classicCalls =
      <(String, TokenizerState)>[];

  int _meta({
    int tokenType = OptionalStandardTokenType.other,
    int fontStyle = FontStyle.none,
    int fg = 1,
    int bg = 2,
    bool balanced = false,
  }) => EncodedTokenAttributes.set(
    0,
    languageId: encodedLanguageId,
    tokenType: tokenType,
    fontStyle: fontStyle,
    foreground: fg,
    background: bg,
    containsBalancedBrackets_: balanced,
  );

  @override
  TokenizerState getInitialState() {
    initialCalls++;
    if (throwInitial) throw StateError('initial boom');
    return const _CommentState(false);
  }

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    encodedCalls.add((line, state));
    if (throwOn.contains(line)) throw StateError('encode boom: $line');
    final bool inComment = state is _CommentState && state.inComment;
    if (line.isEmpty) {
      return MonacoEncodedLineTokens(tokens: const <int>[], endState: state);
    }
    if (inComment || line.startsWith('/*')) {
      final bool closes = line.contains('*/');
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(
            tokenType: OptionalStandardTokenType.comment,
            fontStyle: FontStyle.italic,
            fg: foreground,
            bg: 3,
            balanced: true,
          ),
        ],
        endState: _CommentState(!closes),
      );
    }
    if (line == 'let x') {
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(fontStyle: FontStyle.bold, fg: 5),
          4,
          _meta(
            tokenType: OptionalStandardTokenType.string,
            fontStyle: FontStyle.underline,
            fg: 6,
            bg: 3,
          ),
        ],
        endState: state,
      );
    }
    return MonacoEncodedLineTokens(
      tokens: <int>[0, _meta(fg: 4)],
      endState: state,
    );
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    classicCalls.add((line, state));
    return super.tokenize(line, state);
  }
}

class _ClassicSupport extends TokenizationSupport {
  _ClassicSupport();

  int calls = 0;

  @override
  String get languageId => 'classicC';

  @override
  String get tokenPostfix => 'cc';

  @override
  TokenizerState get initialState => const _CommentState(false);

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calls++;
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        if (line.isNotEmpty)
          TokenizedToken(startIndex: 0, endIndex: line.length, type: 'keyword'),
      ],
      endState: state,
    );
  }
}

EncodedTokensProviderTokenizationSupport _support(
  _EncodedModelProvider provider,
) => EncodedTokensProviderTokenizationSupport(
  languageId: provider.languageId,
  provider: provider,
  tokenPostfix: 'enc',
);

class _LanguageIdDecoder implements LanguageIdDecoder {
  const _LanguageIdDecoder(this.names);

  final Map<int, String> names;

  @override
  String decodeLanguageId(int languageId) =>
      names[languageId] ?? 'unknown-$languageId';
}

TextModel _model(String text, {String languageId = 'encA'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('ModelLineEncodedTokens', () {
    test('exposes the LineTokens end-offset/metadata getters and binary '
        'search over the flat pairs', () {
      final int meta0 = EncodedTokenAttributes.set(
        0,
        languageId: 7,
        fontStyle: FontStyle.bold,
        foreground: 5,
      );
      final int meta1 = EncodedTokenAttributes.set(
        0,
        languageId: 9,
        tokenType: OptionalStandardTokenType.string,
        fontStyle: FontStyle.italic,
        foreground: 6,
        background: 3,
      );
      const ModelLineEncodedTokens line = ModelLineEncodedTokens(
        tokens: <int>[4, 0, 9, 0],
        endState: _CommentState(true),
      );
      expect(line.count, 2);
      expect(line.getStartOffset(0), 0);
      expect(line.getStartOffset(1), 4);
      expect(line.getEndOffset(0), 4);
      expect(line.getEndOffset(1), 9);
      expect(line.findTokenIndexAtOffset(0), 0);
      expect(line.findTokenIndexAtOffset(3), 0);
      // An offset equal to a token's end is the first character of the next
      // token (`mid + 1`), like `LineTokens.findTokenIndexAtOffset`.
      expect(line.findTokenIndexAtOffset(4), 1);
      expect(line.findTokenIndexAtOffset(8), 1);
      expect(line.findTokenIndexAtOffset(9), 1);

      final ModelLineEncodedTokens rich = ModelLineEncodedTokens(
        tokens: <int>[4, meta0, 9, meta1],
        endState: const _CommentState(true),
      );
      expect(rich.getMetadata(0), meta0);
      expect(rich.getMetadata(1), meta1);
      expect(
        rich.equals(
          ModelLineEncodedTokens(
            tokens: <int>[4, meta0, 9, meta1],
            endState: const _CommentState(true),
          ),
        ),
        isTrue,
      );
      expect(
        rich.equals(
          ModelLineEncodedTokens(
            tokens: <int>[4, meta0, 9, meta0],
            endState: const _CommentState(true),
          ),
        ),
        isFalse,
      );
      expect(
        rich.equals(
          ModelLineEncodedTokens(
            tokens: <int>[4, meta0, 9, meta1],
            endState: null,
          ),
        ),
        isFalse,
      );

      final EncodedLineTokens view = rich.toLineTokens(
        'let x1234',
        const _LanguageIdDecoder(<int, String>{7: 'encA', 9: 'embedded'}),
      );
      expect(view.getCount(), 2);
      expect(view.getTokenText(0), 'let ');
      expect(view.getTokenText(1), 'x1234');
      expect(view.getLanguageId(0), 'encA');
      expect(view.getLanguageId(1), 'embedded');
      expect(view.getClassName(0), 'mtk5 mtkb');
      expect(view.getClassName(1), 'mtk6 mtki');
      expect(view.getStandardTokenType(1), StandardTokenType.string);
      // `toLineTokens` copies the stored pairs: mutating the view's token
      // list is impossible from outside, and the store stays intact.
      expect(rich.tokens, <int>[4, meta0, 9, meta1]);
    });

    test('defaultEncodedTokenMetadata is ContiguousTokensStore.'
        'getDefaultMetadata: nullTokenizeEncodedMetadata | balanced mask', () {
      expect(defaultEncodedTokenMetadata(0), 0x02008400);
      expect(
        defaultEncodedTokenMetadata(7),
        nullTokenizeEncodedMetadata(7) |
            EncodedTokenAttributes.balancedBracketsMask,
      );
      final int meta = defaultEncodedTokenMetadata(7);
      expect(EncodedTokenAttributes.getLanguageId(meta), 7);
      expect(
        EncodedTokenAttributes.getTokenType(meta),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getFontStyle(meta), FontStyle.none);
      expect(EncodedTokenAttributes.getForeground(meta), 1);
      expect(EncodedTokenAttributes.getBackground(meta), 2);
      expect(EncodedTokenAttributes.containsBalancedBrackets(meta), isTrue);
      // `nullTokenizeEncodedMetadata` itself has no balanced-brackets bit.
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(
          nullTokenizeEncodedMetadata(7),
        ),
        isFalse,
      );
    });
  });

  group('encoded model store (safeTokenize end-offset pairs, state carry)', () {
    test('lazily tokenizes only through the requested line and stores '
        'end-offset pairs, language id metadata and the end state', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('/*\nlet x\n*/', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      expect(model.tokenization.hasEncodedTokenStore, isTrue);

      // Pure store read of a line that has not been tokenized yet: upstream
      // `ContiguousTokensStore.getTokens`'s default `[lineLength,
      // getDefaultMetadata(encodedLanguageId)]`, no end state, no tokenizer
      // call.
      final ModelLineEncodedTokens firstBefore = model.tokenization
          .getLineEncodedTokensWithoutTokenizing(1)!;
      expect(firstBefore.tokens, <int>[2, defaultEncodedTokenMetadata(7)]);
      expect(firstBefore.endState, isNull);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(2)!.tokens,
        <int>[5, defaultEncodedTokenMetadata(7)],
      );
      expect(provider.encodedCalls, isEmpty);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);

      // `getLineEncodedTokens` tokenizes the invalid suffix through line 1
      // only (port deviation shared with `getLineTokens`; upstream
      // `forceTokenization` does the same incremental extension).
      final ModelLineEncodedTokens line1 = model.tokenization
          .getLineEncodedTokens(1)!;
      expect(provider.encodedCalls, hasLength(1));
      expect(provider.encodedCalls.single.$1, '/*');
      expect(provider.encodedCalls.single.$2, const _CommentState(false));
      expect(line1.count, 1);
      expect(line1.tokens, <int>[
        2,
        provider._meta(
          tokenType: OptionalStandardTokenType.comment,
          fontStyle: FontStyle.italic,
          fg: 9,
          bg: 3,
          balanced: true,
        ),
      ]);
      expect(line1.getStartOffset(0), 0);
      expect(line1.getEndOffset(0), 2);
      expect(line1.endState, const _CommentState(true));

      // The stored pairs wrap into the editor LineTokens representation:
      // end-offset layout, 8-bit language slot decoded through the codec and
      // metadata class names.
      final EncodedLineTokens view = line1.toLineTokens(
        '/*',
        const _LanguageIdDecoder(<int, String>{7: 'encA'}),
      );
      expect(view.getCount(), 1);
      expect(view.getLanguageId(0), 'encA');
      expect(view.getStandardTokenType(0), StandardTokenType.comment);
      expect(view.getClassName(0), 'mtk9 mtki');
      expect(view.getTokenText(0), '/*');
      expect(view.getEndOffset(0), 2);

      // Only line 2 is tokenized next; it starts in line 1's end state
      // (in-comment), so `let x` is one whole-line comment token (not the
      // mtk5/mtk6 pair it would be from the initial state).
      final ModelLineEncodedTokens line2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>['/*', 'let x']);
      expect(provider.encodedCalls[1].$2, const _CommentState(true));
      expect(line2.count, 1);
      expect(line2.getEndOffset(0), 5);
      expect(
        line2
            .toLineTokens(
              'let x',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );
      expect(line2.endState, const _CommentState(true));

      final ModelLineEncodedTokens line3 = model.tokenization
          .getLineEncodedTokens(3)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        'let x',
        '*/',
      ]);
      expect(provider.encodedCalls[2].$2, const _CommentState(true));
      expect(line3.getEndOffset(0), 2);
      expect(line3.endState, const _CommentState(false));

      // Cached reads never call the provider again and return the stored
      // object; the accuracy/cheapness predicates follow the encoded prefix.
      expect(
        identical(model.tokenization.getLineEncodedTokens(1), line1),
        isTrue,
      );
      expect(
        identical(model.tokenization.getLineEncodedTokens(3), line3),
        isTrue,
      );
      expect(provider.encodedCalls, hasLength(3));
      expect(model.tokenization.hasAccurateTokensForLine(3), isTrue);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        line1.tokens,
      );
    });

    test('forceTokenization / tokenizeIfCheap fill the encoded store; the '
        'classic getLineTokens path keeps its nullTokenize fallback', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('aa\nbb\ncc', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(2), isFalse);
      model.tokenization.tokenizeIfCheap(2);
      expect(provider.encodedCalls, isEmpty);

      model.tokenization.forceTokenization(2);
      expect(provider.encodedCalls.map((c) => c.$1), <String>['aa', 'bb']);
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(model.tokenization.isCheapToTokenize(3), isTrue);

      // The pure read now returns the stored stream for lines 1..2 and the
      // default stream for line 3, without calling the provider.
      final ModelLineEncodedTokens cached2 = model.tokenization
          .getLineEncodedTokensWithoutTokenizing(2)!;
      expect(cached2.tokens, <int>[2, provider._meta(fg: 4)]);
      expect(cached2.endState, const _CommentState(false));
      final ModelLineEncodedTokens pending3 = model.tokenization
          .getLineEncodedTokensWithoutTokenizing(3)!;
      expect(pending3.tokens, <int>[2, defaultEncodedTokenMetadata(7)]);
      expect(pending3.endState, isNull);
      expect(provider.encodedCalls, hasLength(2));

      model.tokenization.tokenizeIfCheap(3);
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        'aa',
        'bb',
        'cc',
      ]);
      expect(model.tokenization.hasAccurateTokensForLine(3), isTrue);

      // Classic typed store (`ModelLineTokens`) is independent: for an
      // encoded-only provider its lines still fall back to `nullTokenize`
      // (one whole-line `text` token, incoming state kept). It tokenizes the
      // classic prefix through its own calls and never touches the encoded
      // cache.
      final ModelLineTokens classic2 = model.getLineTokens(2);
      expect(classic2.tokens, <TokenizedToken>[nullTokenizeToken(2)]);
      expect(classic2.tokens.single.type, 'text');
      expect(classic2.endState, const _CommentState(false));
      expect(provider.classicCalls, hasLength(2));
      expect(provider.classicCalls.map((c) => c.$2), <TokenizerState>[
        const _CommentState(false),
        const _CommentState(false),
      ]);

      // The encoded cache is untouched by the classic read.
      expect(provider.encodedCalls, hasLength(3));
      expect(model.tokenization.getLineEncodedTokens(3)!.tokens, <int>[
        2,
        provider._meta(fg: 4),
      ]);
      expect(provider.encodedCalls, hasLength(3));
    });
  });

  group('encoded safety fallbacks (safeTokenize / initializeTokenization)', () {
    test('a throwing tokenizeEncoded line stores nullTokenizeEncoded with '
        'the incoming state; the next line resumes from that state', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
        throwOn: const <String>{'BOOM'},
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('/*\nBOOM\nx', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      // Line 1 '/*' enters in-comment; line 2 throws -> null fallback keeping
      // the incoming in-comment state; line 3 'x' resumes in-comment.
      final ModelLineEncodedTokens line2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>['/*', 'BOOM']);
      expect(line2.count, 1);
      expect(line2.tokens, <int>[4, nullTokenizeEncodedMetadata(7)]);
      expect(EncodedTokenAttributes.getLanguageId(line2.getMetadata(0)), 7);
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(line2.getMetadata(0)),
        isFalse,
      );
      expect(line2.endState, const _CommentState(true));
      expect(
        line2
            .toLineTokens(
              'BOOM',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk1',
      );
      expect(
        line2
            .toLineTokens(
              'BOOM',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getLanguageId(0),
        'encA',
      );

      final ModelLineEncodedTokens line3 = model.tokenization
          .getLineEncodedTokens(3)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        'BOOM',
        'x',
      ]);
      expect(provider.encodedCalls[2].$2, const _CommentState(true));
      expect(
        line3
            .toLineTokens(
              'x',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );
      expect(line3.endState, const _CommentState(true));
    });

    test('without an encoder the nullTokenizeEncoded fallback uses '
        'LanguageId.nullId (0); the encoder supplies the 8-bit slot', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
        throwOn: const <String>{'BOOM'},
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('BOOM', languageId: 'encA');
      model.tokenization.bindTokenizationRegistry(registry);

      final ModelLineEncodedTokens line = model.tokenization
          .getLineEncodedTokens(1)!;
      expect(line.tokens, <int>[4, nullTokenizeEncodedMetadata(0)]);
      expect(EncodedTokenAttributes.getLanguageId(line.getMetadata(0)), 0);
      // The default read also uses the null language slot.
      final TextModel fresh = TextModel.createFromString(
        'abc',
        languageId: 'encA',
      )..attach();
      addTearDown(fresh.dispose);
      fresh.tokenization.bindTokenizationRegistry(registry);
      expect(
        fresh.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        <int>[3, defaultEncodedTokenMetadata(0)],
      );
    });

    test('a throwing getInitialState treats the encoded tokenizer as absent '
        'for the whole model: every line is the null encoded fallback and the '
        'provider is never called', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
        throwInitial: true,
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('abc\nlet x', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      final ModelLineEncodedTokens line2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls, isEmpty);
      expect(provider.initialCalls, 1);
      expect(line2.tokens, <int>[5, nullTokenizeEncodedMetadata(7)]);
      expect(line2.endState, const NullTokenizeState());
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);

      // A second read uses the stored fallback and does not retry
      // `getInitialState`.
      expect(model.tokenization.getLineEncodedTokens(1)!.tokens, <int>[
        3,
        nullTokenizeEncodedMetadata(7),
      ]);
      expect(provider.initialCalls, 1);
      expect(provider.encodedCalls, isEmpty);
    });

    test('the registry line limit skips the provider and keeps the state; '
        'changing the limit option invalidates the encoded store', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      registry.maxTokenizationLineLength = 8;
      final TextModel model = _model('/*\nabcdefgh\n*/', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      // Line 2 is at the limit (8 >= 8): not handed to the provider, stored as
      // nullTokenizeEncoded with the incoming in-comment state. Line 3 resumes
      // in-comment.
      final ModelLineEncodedTokens line2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>['/*']);
      expect(line2.tokens, <int>[8, nullTokenizeEncodedMetadata(7)]);
      expect(line2.endState, const _CommentState(true));

      final ModelLineEncodedTokens line3 = model.tokenization
          .getLineEncodedTokens(3)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>['/*', '*/']);
      expect(line3.getEndOffset(0), 2);
      expect(
        line3
            .toLineTokens(
              '*/',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );
      expect(line3.endState, const _CommentState(false));
      expect(model.tokenization.hasAccurateTokensForLine(3), isTrue);

      // The registry's option setter notifies the bound model: both prefixes
      // are dropped, and the next read re-tokenizes from line 1.
      registry.maxTokenizationLineLength = 9;
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        <int>[2, defaultEncodedTokenMetadata(7)],
      );

      final ModelLineEncodedTokens retokenized2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        '*/',
        '/*',
        'abcdefgh',
      ]);
      // 8 < 9 now: the provider tokenizes the line (in-comment -> comment).
      expect(retokenized2.getEndOffset(0), 8);
      expect(
        retokenized2
            .toLineTokens(
              'abcdefgh',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );
      expect(retokenized2.endState, const _CommentState(true));

      // The per-language override notifies the same way; the effective limit
      // is resolved per language at tokenize time.
      registry.setMaxTokenizationLineLengthOverride('encA', 4);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      final ModelLineEncodedTokens skipped2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        '*/',
        '/*',
        'abcdefgh',
        '/*',
      ]);
      expect(skipped2.tokens, <int>[8, nullTokenizeEncodedMetadata(7)]);
      expect(skipped2.endState, const _CommentState(true));
    });
  });

  group('invalidation, language switches and clearing', () {
    test('a content edit invalidates the encoded suffix from the first '
        'changed line and announces the changed range', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('/*\nabc\n*/\nlet x', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      expect(model.tokenization.getLineEncodedTokens(4)!.count, 2);
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        'abc',
        '*/',
        'let x',
      ]);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.addTokenChangeListener(events.add);

      // Insert on line 2; the comment state of lines 2..4 can change.
      model.pushEditOperations(null, <ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(2, 1, 2, 1),
          'z ',
          false,
          false,
          false,
        ),
      ], null);

      expect(events, hasLength(1));
      expect(events.single.ranges, hasLength(1));
      expect(events.single.ranges.single.startLineNumber, 2);
      expect(events.single.ranges.single.endLineNumber, 4);

      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(4), isFalse);

      // Line 1 is reused from the cache; lines 2..4 are tokenized again.
      expect(model.tokenization.getLineEncodedTokens(1)!.count, 1);
      expect(provider.encodedCalls, hasLength(4));
      final ModelLineEncodedTokens edited2 = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        'abc',
        '*/',
        'let x',
        'z abc',
      ]);
      expect(provider.encodedCalls[4].$2, const _CommentState(true));
      expect(edited2.getEndOffset(0), 5);
      expect(edited2.endState, const _CommentState(true));
      expect(
        model.tokenization.getLineEncodedTokens(4)!.count,
        2,
        reason: 'line 4 was re-tokenized after the edit',
      );
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        '/*',
        'abc',
        '*/',
        'let x',
        'z abc',
        '*/',
        'let x',
      ]);
    });

    test('a language switch clears both prefixes and adopts the new '
        'language\'s encoded support; a classic language has no encoded '
        'store and its typed tokens are unchanged', () {
      final _EncodedModelProvider providerA = _EncodedModelProvider(
        languageId: 'encA',
        foreground: 9,
      );
      final _EncodedModelProvider providerB = _EncodedModelProvider(
        languageId: 'encB',
        foreground: 6,
      );
      final _ClassicSupport classic = _ClassicSupport();
      final EncodedTokensProviderTokenizationSupport supportA = _support(
        providerA,
      );
      final EncodedTokensProviderTokenizationSupport supportB = _support(
        providerB,
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('encA', supportA)
            ..register('encB', supportB)
            ..register('classicC', classic);
      final TextModel model = _model('/*\nabc', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) =>
          languageId == 'encA' ? 7 : 9;
      model.tokenization.bindTokenizationRegistry(registry);

      expect(model.tokenization.getLineEncodedTokens(2)!.count, 1);
      expect(providerA.encodedCalls, hasLength(2));
      final int callsA = providerA.encodedCalls.length;

      model.setLanguage('encB');
      expect(model.tokenization.tokenizationSupport, same(supportB));
      expect(providerB.encodedCalls, isEmpty);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      // The null-language default read reflects the NEW language's 8-bit slot
      // through the model's encoder.
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        <int>[2, defaultEncodedTokenMetadata(9)],
      );

      final ModelLineEncodedTokens b1 = model.tokenization.getLineEncodedTokens(
        1,
      )!;
      expect(providerA.encodedCalls, hasLength(callsA));
      expect(providerB.encodedCalls, hasLength(1));
      expect(
        b1
            .toLineTokens(
              '/*',
              const _LanguageIdDecoder(<int, String>{9: 'encB'}),
            )
            .getClassName(0),
        'mtk6 mtki',
      );
      expect(model.tokenization.getLineEncodedTokens(2)!.count, 1);
      expect(providerB.encodedCalls, hasLength(2));

      // Switching back re-tokenizes A from line 1 (its old cache was dropped).
      model.setLanguage('encA');
      final ModelLineEncodedTokens a1 = model.tokenization.getLineEncodedTokens(
        1,
      )!;
      expect(providerA.encodedCalls, hasLength(callsA + 1));
      expect(
        a1
            .toLineTokens(
              '/*',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );

      // A classic support: no encoded store (reads return null) and the typed
      // `getLineTokens` is served by the classic support, not nullTokenize.
      model.tokenization.getLineEncodedTokens(2); // finish A's line 2 first
      final int callsA2 = providerA.encodedCalls.length;
      model.setLanguage('classicC');
      expect(model.tokenization.hasEncodedTokenStore, isFalse);
      expect(model.tokenization.tokenizationSupport, same(classic));
      expect(model.tokenization.getLineEncodedTokens(1), isNull);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1),
        isNull,
      );
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(providerA.encodedCalls, hasLength(callsA2));
      final ModelLineTokens classicTokens = model.getLineTokens(1);
      expect(classic.calls, 1);
      expect(classicTokens.tokens, <TokenizedToken>[
        const TokenizedToken(startIndex: 0, endIndex: 2, type: 'keyword'),
      ]);
      expect(classicTokens.tokens.single.type, 'keyword');
    });

    test('setTokensProvider(null) / resetTokenization / dispose clear the '
        'encoded store and release its memory', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        provider,
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', support);
      // Not through `_model`: its teardown would dispose the model a second
      // time (this test disposes it explicitly below).
      final TextModel model = TextModel.createFromString(
        'aa\nbb\ncc',
        languageId: 'encA',
      )..attach();
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      expect(model.tokenization.getLineEncodedTokens(2)!.count, 1);
      expect(provider.encodedCalls, hasLength(2));

      // `setTokensProvider` with the identical support keeps a non-empty
      // store (no reset), matching the classic early return.
      model.tokenization.setTokensProvider(support);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
      expect(provider.encodedCalls, hasLength(2));

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.addTokenChangeListener(events.add);

      // `resetTokenization` drops every cached line and announces the full
      // range.
      model.tokenization.resetTokenization();
      expect(events, hasLength(1));
      expect(events.single.ranges.single.startLineNumber, 1);
      expect(events.single.ranges.single.endLineNumber, 3);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        <int>[2, defaultEncodedTokenMetadata(7)],
      );
      expect(provider.encodedCalls, hasLength(2));

      model.tokenization.getLineEncodedTokens(1);
      expect(provider.encodedCalls, hasLength(3));

      // `setTokensProvider(null)` turns tokenization off: no encoded store,
      // reads return null and accuracy reports true like upstream's
      // `!this._tokenizer` branch.
      model.tokenization.setTokensProvider(null);
      expect(model.tokenization.hasEncodedTokenStore, isFalse);
      expect(model.tokenization.getLineEncodedTokens(1), isNull);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1),
        isNull,
      );
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.getLineTokens(1).tokens, hasLength(1));

      // A support installed directly with `setTokensProvider` (no registry)
      // still fills the encoded store through the direct safe seam.
      model.tokenization.setTokensProvider(support);
      expect(model.tokenization.hasEncodedTokenStore, isTrue);
      final ModelLineEncodedTokens direct = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(provider.encodedCalls, hasLength(5));
      expect(provider.encodedCalls.map((c) => c.$1), <String>[
        'aa',
        'bb',
        'aa',
        'aa',
        'bb',
      ]);
      expect(direct.tokens, <int>[2, provider._meta(fg: 4)]);
      expect(direct.endState, const _CommentState(false));

      // `dispose` releases the store (support and caches are nulled).
      model.dispose();
      expect(model.tokenization.tokenizationSupport, isNull);
      expect(model.tokenization.getLineEncodedTokens(1), isNull);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1),
        isNull,
      );
      expect(provider.encodedCalls, hasLength(5));
    });

    test('setEncodedTokens stores pairs/state, marks the prefix accurate '
        'through that line and announces the change', () {
      final _EncodedModelProvider provider = _EncodedModelProvider(
        languageId: 'encA',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('encA', _support(provider));
      final TextModel model = _model('aa\nbb\ncc', languageId: 'encA');
      model.tokenization.encodedLanguageIdEncoder = (String languageId) => 7;
      model.tokenization.bindTokenizationRegistry(registry);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.addTokenChangeListener(events.add);
      final int meta = provider._meta(fg: 5, fontStyle: FontStyle.bold);
      model.tokenization.setEncodedTokens(2, <int>[
        2,
        meta,
      ], endState: const _CommentState(true));

      expect(events, hasLength(1));
      expect(events.single.ranges.single.startLineNumber, 2);
      expect(events.single.ranges.single.endLineNumber, 3);
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(provider.encodedCalls, isEmpty);

      final ModelLineEncodedTokens stored = model.tokenization
          .getLineEncodedTokens(2)!;
      expect(stored.tokens, <int>[2, meta]);
      expect(stored.endState, const _CommentState(true));
      expect(provider.encodedCalls, isEmpty);

      // Line 1 is not in the cache (only the prefix length was set): the pure
      // read returns the default stream, like the classic `setTokens` seam.
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
        <int>[2, defaultEncodedTokenMetadata(7)],
      );
      // Line 3 starts from line 2's stored end state when tokenized.
      final ModelLineEncodedTokens line3 = model.tokenization
          .getLineEncodedTokens(3)!;
      expect(provider.encodedCalls.map((c) => c.$1), <String>['cc']);
      expect(provider.encodedCalls.single.$2, const _CommentState(true));
      expect(
        line3
            .toLineTokens(
              'cc',
              const _LanguageIdDecoder(<int, String>{7: 'encA'}),
            )
            .getClassName(0),
        'mtk9 mtki',
      );
    });
  });
}
