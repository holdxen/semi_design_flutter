// Upstream-derived tests for on-demand cheap tokenization
// (`common/model/textModelTokens.ts:124-139`, `TokenizerSyntaxTokenBackend`
// `:258-276`, `AbstractSyntaxTokenBackend.tokenizeIfCheap` `:175-180`):
//
//   hasAccurateTokensForLine(line): lineNumber < firstInvalidLineNumber
//   isCheapToTokenize(line): accurate, or the first invalid line and
//       getLineLength(line) < Constants.CHEAP_TOKENIZATION_LENGTH_LIMIT (2048)
//   tokenizeIfCheap(line): if cheap -> forceTokenization(line)
//   forceTokenization(line): updateTokensUntilLine(builder, line)
//   getLineTokens(line): reads the token store; upstream never tokenizes here.
//
// The port's `getLineTokens` keeps its documented eager on-demand deviation, so
// the read half is pinned separately through `getLineTokensWithoutTokenizing`:
// an untokenized line is upstream `ContiguousTokensStore.getTokens`'s default
// stream — one whole-line `Other` token (`text` in the port's canonical
// spelling), not a full-document tokenization. `_validLineCount` is the
// upstream state store's accurate prefix (`firstInvalidLineNumber ==
// _validLineCount + 1`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _TagState extends TokenizerState {
  const _TagState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _TagState;

  @override
  bool operator ==(Object other) => other is _TagState;

  @override
  int get hashCode => (_TagState).hashCode;
}

/// Whole-line tokenizer that counts `tokenizeLine` calls and records which
/// line contents were tokenized, so both "did not tokenize" and "only
/// tokenized the cheap line" are observable.
class _CountingTokenizer extends TokenizationSupport {
  _CountingTokenizer(this.tag, {this.languageId = 'mylang'});

  final String tag;

  @override
  final String languageId;

  int calls = 0;

  final List<String> tokenizedLines = <String>[];

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _TagState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calls++;
    tokenizedLines.add(line);
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        if (line.isNotEmpty)
          TokenizedToken(startIndex: 0, endIndex: line.length, type: tag),
      ],
      endState: state,
    );
  }
}

/// A stateful tokenizer: a line ending with `\` makes the *next* line a string
/// (the upstream state carried from one line's end state to the next line's
/// start state). Used to prove the cheap incremental path carries state.
class _ContinuationState extends TokenizerState {
  const _ContinuationState(this.inString);

  final bool inString;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _ContinuationState && other.inString == inString;

  @override
  bool operator ==(Object other) =>
      other is _ContinuationState && other.inString == inString;

  @override
  int get hashCode => inString.hashCode;
}

class _ContinuationTokenizer extends TokenizationSupport {
  _ContinuationTokenizer();

  int calls = 0;

  @override
  String get languageId => 'continuation';

  @override
  String get tokenPostfix => 'cn';

  @override
  TokenizerState get initialState => const _ContinuationState(false);

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calls++;
    final bool inString = state is _ContinuationState && state.inString;
    final String type = inString ? 'string' : 'text';
    final bool continues = !inString && line.endsWith(r'\');
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        if (line.isNotEmpty)
          TokenizedToken(startIndex: 0, endIndex: line.length, type: type),
      ],
      endState: _ContinuationState(continues),
    );
  }
}

TextModel _model(String text, {String languageId = 'mylang'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  addTearDown(model.dispose);
  return model;
}

List<(int, int, String)> _triples(List<TokenizedToken> tokens) => tokens
    .map((TokenizedToken t) => (t.startIndex, t.endIndex, t.type))
    .toList();

void main() {
  group('cheapness criterion (textModelTokens.ts:124-139)', () {
    test('accurate lines and only the short first invalid line are cheap', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('comment');
      final TextModel model = _model('aa\nbb\ncc\ndd');
      model.setTokensProvider(tokenizer);

      // Nothing is tokenized: line 1 is the first invalid line and is short, so
      // it is cheap; lines 2..4 are beyond it and must not trigger the suffix
      // tokenization.
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(4), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(2), isFalse);
      expect(model.tokenization.isCheapToTokenize(4), isFalse);

      model.tokenization.tokenizeIfCheap(2);
      expect(
        tokenizer.calls,
        0,
        reason: 'line 2 is not the first invalid line',
      );

      // Each cheap step tokenizes exactly its own line (line 1's end state is
      // valid afterwards), making the next short line the cheap first invalid
      // line.
      model.tokenization.tokenizeIfCheap(1);
      expect(tokenizer.calls, 1);
      expect(tokenizer.tokenizedLines, <String>['aa']);
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(2), isTrue);
      expect(model.tokenization.isCheapToTokenize(3), isFalse);

      model.tokenization.tokenizeIfCheap(2);
      expect(tokenizer.calls, 2);
      expect(tokenizer.tokenizedLines, <String>['aa', 'bb']);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
      expect(model.tokenization.isCheapToTokenize(3), isTrue);
      expect(model.tokenization.isCheapToTokenize(4), isFalse);

      model.tokenization.tokenizeIfCheap(3);
      model.tokenization.tokenizeIfCheap(4);
      expect(tokenizer.calls, 4);
      expect(tokenizer.tokenizedLines, <String>['aa', 'bb', 'cc', 'dd']);
      expect(model.tokenization.hasAccurateTokensForLine(4), isTrue);
      expect(model.tokenization.isCheapToTokenize(4), isTrue);
    });

    test('the 2048-character limit applies to the first invalid line', () {
      // Upstream `Constants.CHEAP_TOKENIZATION_LENGTH_LIMIT = 2048`; a line of
      // exactly 2048 characters is already too long.
      final _CountingTokenizer tokenizer = _CountingTokenizer('comment');
      final TextModel longModel = _model('a' * kCheapTokenizationLengthLimit);
      longModel.setTokensProvider(tokenizer);

      expect(kCheapTokenizationLengthLimit, 2048);
      expect(longModel.tokenization.isCheapToTokenize(1), isFalse);
      expect(longModel.tokenization.hasAccurateTokensForLine(1), isFalse);
      longModel.tokenization.tokenizeIfCheap(1);
      expect(tokenizer.calls, 0, reason: 'not cheap -> store untouched');
      expect(
        _triples(
          longModel.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        ),
        <(int, int, String)>[(0, 2048, 'text')],
      );

      // At 2047 characters the first invalid line is cheap and tokenizes.
      final _CountingTokenizer shortTokenizer = _CountingTokenizer('comment');
      final TextModel shortModel = _model('b' * 2047);
      shortModel.setTokensProvider(shortTokenizer);
      expect(shortModel.tokenization.isCheapToTokenize(1), isTrue);
      shortModel.tokenization.tokenizeIfCheap(1);
      expect(shortTokenizer.calls, 1);
      expect(shortModel.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(
        _triples(
          shortModel.tokenization.getLineTokensWithoutTokenizing(1).tokens,
        ),
        <(int, int, String)>[(0, 2047, 'comment')],
      );

      // Upstream `isCheapToTokenize` only checks the state store, so once the
      // line is accurate it is cheap regardless of its length; an explicit
      // `forceTokenization` always tokenizes, independent of cheapness.
      final TextModel forcedModel = _model('c' * kCheapTokenizationLengthLimit);
      forcedModel.setTokensProvider(tokenizer);
      forcedModel.tokenization.forceTokenization(1);
      expect(tokenizer.calls, 1);
      expect(forcedModel.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(forcedModel.tokenization.isCheapToTokenize(1), isTrue);
    });

    test('cheapness uses the fixed 2048 limit, not editor.maxTokenizationLineLength', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('comment');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', tokenizer)
            ..maxTokenizationLineLength = 4;
      final TextModel model = _model('abcdef');
      model.tokenization.bindTokenizationRegistry(registry);

      // 'abcdef' (6) is far below 2048, so the first invalid line is cheap;
      // its length being >= the configured 4 makes the tokenizer return the
      // null-tokenization fallback rather than being "not cheap".
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      model.tokenization.tokenizeIfCheap(1);
      expect(tokenizer.calls, 0, reason: 'line is skipped by the line limit');
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 6, 'text')],
      );

      // Raising the limit resets the bound cache (registry change) and the
      // same cheap line is now really tokenized.
      registry.maxTokenizationLineLength = 7;
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      model.tokenization.tokenizeIfCheap(1);
      expect(tokenizer.calls, 1);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 6, 'comment')],
      );
    });

    test(
      'a non-cheap line is not tokenized and reads the default Other token',
      () {
        final _CountingTokenizer tokenizer = _CountingTokenizer('comment');
        final TextModel model = _model('aa\nbb\ncc');
        model.setTokensProvider(tokenizer);

        // Line 3's start state is line 2's end state, which is not known yet.
        model.tokenization.tokenizeIfCheap(3);
        expect(tokenizer.calls, 0);
        expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);

        final ModelLineTokens line3 = model.tokenization
            .getLineTokensWithoutTokenizing(3);
        expect(_triples(line3.tokens), <(int, int, String)>[(0, 2, 'text')]);
        expect(line3.endState, isNull);

        // Even line 1 is still the default stream until something tokenizes it.
        expect(
          _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
          <(int, int, String)>[(0, 2, 'text')],
        );

        model.tokenization.tokenizeIfCheap(1);
        expect(tokenizer.calls, 1);
        expect(
          _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
          <(int, int, String)>[(0, 2, 'comment')],
        );
        // Line 2 is the first invalid line now, but reading it before the cheap
        // tokenization still yields the default stream, not a tokenizer call.
        expect(
          _triples(model.tokenization.getLineTokensWithoutTokenizing(2).tokens),
          <(int, int, String)>[(0, 2, 'text')],
        );
        expect(tokenizer.calls, 1);
      },
    );

    test('the cheap incremental path carries tokenizer state across lines', () {
      final _ContinuationTokenizer tokenizer = _ContinuationTokenizer();
      final TextModel model = _model('a\\\nbb\ncc');
      model.setTokensProvider(tokenizer);

      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      model.tokenization.tokenizeIfCheap(1);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 2, 'text')],
      );

      // Line 2 is the next cheap first invalid line; its start state is line
      // 1's end state (`inString`), so it is tokenized as a string.
      expect(model.tokenization.isCheapToTokenize(2), isTrue);
      model.tokenization.tokenizeIfCheap(2);
      expect(tokenizer.calls, 2);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(2).tokens),
        <(int, int, String)>[(0, 2, 'string')],
      );

      // The continuation ends after line 2, so line 3 is plain text.
      model.tokenization.tokenizeIfCheap(3);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(3).tokens),
        <(int, int, String)>[(0, 2, 'text')],
      );
    });
  });

  group('invalidation', () {
    test('a content edit invalidates the suffix from the first changed line', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('comment');
      final TextModel model = _model('aa\nbb\ncc\ndd\nee');
      model.setTokensProvider(tokenizer);
      model.tokenization.forceTokenization(5);
      expect(tokenizer.calls, 5);
      expect(model.tokenization.hasAccurateTokensForLine(5), isTrue);

      model.pushEditOperations(null, <ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(3, 1, 3, 1),
          'xx ',
          false,
          false,
          false,
        ),
      ], null);

      // Upstream `_invalidateLineTokens`: the accurate prefix ends before line
      // 3, so line 3 is the first invalid line and lines 4..5 are not cheap.
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(model.tokenization.isCheapToTokenize(3), isTrue);
      expect(model.tokenization.isCheapToTokenize(4), isFalse);
      expect(model.tokenization.isCheapToTokenize(5), isFalse);

      final int before = tokenizer.calls;
      model.tokenization.tokenizeIfCheap(5);
      expect(tokenizer.calls, before, reason: 'line 5 is not cheap');
      model.tokenization.tokenizeIfCheap(3);
      expect(tokenizer.calls, before + 1);
      expect(tokenizer.tokenizedLines.last, startsWith('xx cc'));
      expect(model.tokenization.hasAccurateTokensForLine(3), isTrue);
      expect(model.tokenization.isCheapToTokenize(4), isTrue);
      expect(model.tokenization.isCheapToTokenize(5), isFalse);
    });

    test('a language switch clears the cache and adopts the new support', () {
      final _CountingTokenizer first = _CountingTokenizer(
        'comment',
        languageId: 'langA',
      );
      final _CountingTokenizer second = _CountingTokenizer(
        'string',
        languageId: 'langB',
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('langA', first)
            ..register('langB', second);
      final TextModel model = _model('aa\nbb', languageId: 'langA');
      model.tokenization.bindTokenizationRegistry(registry);

      model.tokenization.tokenizeIfCheap(1);
      model.tokenization.tokenizeIfCheap(2);
      expect(first.calls, 2);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);

      model.setLanguage('langB');
      // `TextModel.setLanguage` -> `resetTokenization`, then the language
      // listener adopts `registry.supportFor('langB')`.
      expect(model.tokenization.tokenizationSupport, same(second));
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(2), isFalse);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 2, 'text')],
      );

      model.tokenization.tokenizeIfCheap(1);
      expect(first.calls, 2, reason: 'the old language support is not used');
      expect(second.calls, 1);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 2, 'string')],
      );
    });

    test('registry support replacement and colour-map changes drop the cache', () {
      final _CountingTokenizer first = _CountingTokenizer('comment');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('mylang', first);
      final TextModel model = _model('aa\nbb');
      model.tokenization.bindTokenizationRegistry(registry);

      model.tokenization.tokenizeIfCheap(1);
      model.tokenization.tokenizeIfCheap(2);
      expect(first.calls, 2);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);

      // `register` replaces the support -> `todo_resetTokenization`.
      final _CountingTokenizer second = _CountingTokenizer('string');
      registry.register('mylang', second);
      expect(model.tokenization.tokenizationSupport, same(second));
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      expect(model.tokenization.isCheapToTokenize(2), isFalse);
      model.tokenization.tokenizeIfCheap(1);
      expect(first.calls, 2);
      expect(second.calls, 1);
      expect(
        _triples(model.tokenization.getLineTokensWithoutTokenizing(1).tokens),
        <(int, int, String)>[(0, 2, 'string')],
      );

      // `setColorMap` also fires for every registered language; the bound part
      // flushes its cache, so the next cheap line is tokenized again.
      registry.setColorMap(<String?>[null, '#ffffff', '#000000']);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.isCheapToTokenize(1), isTrue);
      model.tokenization.tokenizeIfCheap(1);
      expect(second.calls, 2);
    });
  });

  test('an unregistered language reports every line cheap/accurate and reads Other', () {
    final TextModel bare = _model('aa\nbb');
    expect(bare.tokenization.tokenizationSupport, isNull);
    expect(bare.tokenization.hasAccurateTokensForLine(1), isTrue);
    expect(bare.tokenization.hasAccurateTokensForLine(2), isTrue);
    expect(bare.tokenization.isCheapToTokenize(1), isTrue);
    expect(bare.tokenization.isCheapToTokenize(99), isTrue);
    bare.tokenization.tokenizeIfCheap(1);
    final ModelLineTokens line = bare.tokenization
        .getLineTokensWithoutTokenizing(1);
    expect(_triples(line.tokens), <(int, int, String)>[(0, 2, 'text')]);
    expect(line.endState, isA<NullTokenizeState>());

    // A registry-bound model whose language has no registered support has
    // `_support == null`: upstream `TokenizerSyntaxTokenBackend`'s
    // `!this._tokenizer` branch reports cheap + accurate.
    final TextModel bound = _model('aa\nbb', languageId: 'unknown');
    bound.tokenization.bindTokenizationRegistry(LanguageTokenizationRegistry());
    expect(bound.tokenization.tokenizationSupport, isNull);
    expect(bound.tokenization.hasAccurateTokensForLine(2), isTrue);
    expect(bound.tokenization.isCheapToTokenize(2), isTrue);
    bound.tokenization.tokenizeIfCheap(2);
    expect(
      _triples(bound.tokenization.getLineTokensWithoutTokenizing(2).tokens),
      <(int, int, String)>[(0, 2, 'text')],
    );
  });

  test('findTokenIndexAtOffset mirrors LineTokens.findIndexInTokensArray', () {
    // Upstream `findIndexInTokensArray` (`lineTokens.ts:61-84`) binary
    // searches token end offsets and returns `mid + 1` when the desired
    // offset equals a token's end offset: the offset is the first character
    // of the next token. Out-of-range offsets clamp to the first/last token.
    const List<TokenizedToken> tokens = <TokenizedToken>[
      TokenizedToken(startIndex: 0, endIndex: 2, type: 'text'),
      TokenizedToken(startIndex: 2, endIndex: 5, type: 'comment'),
      TokenizedToken(startIndex: 5, endIndex: 9, type: 'string'),
    ];
    final Map<int, int> expected = <int, int>{
      -5: 0,
      0: 0,
      1: 0,
      2: 1, // boundary: start of the comment token
      3: 1,
      4: 1,
      5: 2, // boundary: start of the string token
      6: 2,
      8: 2,
      9: 2, // last token end
      100: 2,
    };
    final ModelLineTokens line = ModelLineTokens(
      tokens: tokens,
      endState: null,
    );
    expected.forEach((int offset, int index) {
      expect(
        findLineTokenIndexAtOffset(tokens, offset),
        index,
        reason: 'offset $offset',
      );
      expect(
        line.findTokenIndexAtOffset(offset),
        index,
        reason: 'ModelLineTokens.offset $offset',
      );
    });

    expect(findLineTokenIndexAtOffset(const <TokenizedToken>[], 3), 0);
    const List<TokenizedToken> single = <TokenizedToken>[
      TokenizedToken(startIndex: 0, endIndex: 2, type: 'text'),
    ];
    expect(findLineTokenIndexAtOffset(single, 0), 0);
    expect(findLineTokenIndexAtOffset(single, 2), 0);
    expect(findLineTokenIndexAtOffset(single, 99), 0);
  });
}
