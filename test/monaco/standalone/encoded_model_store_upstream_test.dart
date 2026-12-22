// Upstream-derived tests for the wave139 standalone consumer of the encoded
// model token store: `Monaco.colorizeModelLine` now reads
// `model.tokenization` (`ModelLineEncodedTokens`) instead of re-tokenizing the
// prefix on every call.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `standalone/browser/colorizer.ts:104-109` `Colorizer.colorizeModelLine`:
//     `model.tokenization.forceTokenization(lineNumber)` then
//     `model.tokenization.getLineTokens(lineNumber).inflate()` — the model
//     store is filled by `safeTokenize` and reused across calls; only the
//     invalid suffix is tokenized (`tokenizerSyntaxTokenBackend.ts:258-263`,
//     `textModelTokens.ts:59-75`).
//   * `tokenizerSyntaxTokenBackend.ts:49-57` registry change listener:
//     provider registration/replacement/removal, `setColorMap` and a
//     `maxTokenizationLineLength` change flush the store.
//   * `tokenizerSyntaxTokenBackend.ts:211-226` `handleDidChangeContent`:
//     an edit invalidates the line tokens / end states from the changed line.
//   * `textModel.ts:2094-2102` `setLanguage` resets tokenization and adopts
//     the new language's support.
//   * `contiguousTokensStore.ts:36-52,247-257`: default read stream
//     `[lineLength, getDefaultMetadata(encodedLanguageId)]` with
//     `BALANCED_BRACKETS_MASK`.
//   * `standalone/browser/colorizer.ts:182-222` metadata class names remain
//     the wave138 `mtk<foreground>` + `mtki`/`mtkb`/`mtku`/`mtks` path; the
//     rendered HTML keeps the port's simplified shape.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

class _StoreState extends TokenizerState {
  const _StoreState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _StoreState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _StoreState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_StoreState($inComment)';
}

/// Encoded provider used by the standalone store tests. It records the lines
/// handed to `tokenizeEncoded` and the state each call received, so the tests
/// can prove cache reuse and state carry:
///   * `/*...` (or a line while in comment) -> one comment/italic token with
///     [foreground], closing on `*/`; the encoded language slot is the facade
///     codec's id for [languageId];
///   * `let x` -> `[0, Other/bold/fg5], [4, String/underline/fg6/bg3]`;
///   * any other non-empty line -> one `[0, Other/fg4]` token;
///   * empty line -> no tokens.
class _StoreProvider extends MonacoEncodedTokensProvider {
  _StoreProvider({
    required this.monaco,
    required this.languageId,
    this.foreground = 9,
  });

  final Monaco monaco;
  final String languageId;
  final int foreground;

  final List<String> encodedLines = <String>[];
  final List<TokenizerState> receivedStates = <TokenizerState>[];

  int get encodedLanguageId =>
      monaco.languages.getEncodedLanguageId(languageId);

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
  TokenizerState getInitialState() => const _StoreState(false);

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    encodedLines.add(line);
    receivedStates.add(state);
    final bool inComment = state is _StoreState && state.inComment;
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
        endState: _StoreState(!closes),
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
}

MonacoSubscription _registerLanguage(Monaco monaco, String id) =>
    monaco.languages.register(MonacoLanguageMetadata(id: id));

/// Registers [id], installs an encoded provider and returns it.
_StoreProvider _bindEncoded(Monaco monaco, String id, {int foreground = 9}) {
  _registerLanguage(monaco, id);
  final _StoreProvider provider = _StoreProvider(
    monaco: monaco,
    languageId: id,
    foreground: foreground,
  );
  monaco.languages.setTokensProvider(id, provider);
  return provider;
}

void main() {
  late Monaco monaco;

  setUp(() => monaco = Monaco());
  tearDown(() {
    monaco.setColorMap(null);
    monaco.dispose();
  });

  group('Monaco.colorizeModelLine reads the model encoded token store', () {
    const String lang = 'wave139store';

    test('only the needed lines are tokenized; the cached prefix, end-offset '
        'pairs, end states and language metadata are exposed on '
        'model.tokenization', () {
      final _StoreProvider provider = _bindEncoded(monaco, lang);
      final int encodedId = monaco.languages.getEncodedLanguageId(lang);
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-state.txt',
        text: '/*\nlet x\n*/\nabc',
        languageId: lang,
      );
      addTearDown(model.dispose);

      // First call: force-tokenize through line 2; line 2 starts in line 1's
      // end state (in-comment), so it is one comment token.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'let x']);
      expect(provider.receivedStates, <TokenizerState>[
        const _StoreState(false),
        const _StoreState(true),
      ]);

      // The store is bound to the facade's registry and exposes the stored
      // pairs + state (`ModelLineEncodedTokens`), like upstream
      // `ITextModel.tokenization`.
      final TextModelTokenization store = model.tokenization;
      expect(store.tokenizationRegistry, same(monaco.tokenizers));
      expect(
        store.tokenizationSupport,
        same(monaco.tokenizers.supportFor(lang)),
      );
      expect(store.hasEncodedTokenStore, isTrue);
      expect(store.hasAccurateTokensForLine(2), isTrue);
      expect(store.hasAccurateTokensForLine(3), isFalse);

      final ModelLineEncodedTokens line1 = store.getLineEncodedTokens(1)!;
      final int commentMeta = EncodedTokenAttributes.set(
        0,
        languageId: encodedId,
        tokenType: OptionalStandardTokenType.comment,
        fontStyle: FontStyle.italic,
        foreground: 9,
        background: 3,
        containsBalancedBrackets_: true,
      );
      expect(line1.tokens, <int>[2, commentMeta]);
      expect(line1.endState, const _StoreState(true));
      expect(
        line1
            .toLineTokens('/*', monaco.languages.languageIdCodec)
            .getLanguageId(0),
        lang,
      );
      final ModelLineEncodedTokens line2 = store.getLineEncodedTokens(2)!;
      expect(line2.tokens, <int>[5, commentMeta]);
      expect(line2.endState, const _StoreState(true));
      expect(
        line2
            .toLineTokens('let x', monaco.languages.languageIdCodec)
            .getClassName(0),
        'mtk9 mtki',
      );

      // A not-yet-tokenized line's pure read is upstream
      // `ContiguousTokensStore.getTokens`'s default stream: `[lineLength,
      // getDefaultMetadata(encodedLanguageId)]`, endState null, no provider
      // call.
      final ModelLineEncodedTokens pending3 = store
          .getLineEncodedTokensWithoutTokenizing(3)!;
      expect(pending3.tokens, <int>[2, defaultEncodedTokenMetadata(encodedId)]);
      expect(pending3.endState, isNull);
      expect(
        EncodedTokenAttributes.getLanguageId(pending3.getMetadata(0)),
        encodedId,
      );
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(
          pending3.getMetadata(0),
        ),
        isTrue,
      );
      expect(provider.encodedLines, <String>['/*', 'let x']);

      // Repeated calls reuse the cached prefix: line 2 again, the earlier
      // line 1, and the clamped line 0 call no tokenizer at all.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 0),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'let x']);

      // Line 3 only tokenizes '*/' (state carried from line 2: in-comment,
      // closes the comment); line 4 then only tokenizes 'abc'.
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">*&#47;</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'let x', '*/']);
      expect(provider.receivedStates[2], const _StoreState(true));
      expect(store.getLineEncodedTokens(3)!.endState, const _StoreState(false));
      expect(
        monaco.colorizeModelLine(model, 4),
        '<span class="mtk4">abc</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'let x', '*/', 'abc']);
      expect(provider.receivedStates[3], const _StoreState(false));
      expect(store.hasAccurateTokensForLine(4), isTrue);
    });

    test('a content edit invalidates the stored suffix from the first changed '
        'line; the cached prefix is reused', () {
      final _StoreProvider provider = _bindEncoded(monaco, lang);
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-edit.txt',
        text: '/*\nlet x\n*/\nabc',
        languageId: lang,
      );
      addTearDown(model.dispose);

      expect(
        monaco.colorizeModelLine(model, 4),
        '<span class="mtk4">abc</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'let x', '*/', 'abc']);

      // Insert '*/ ' at the start of line 2: line 2 closes the comment, so
      // lines 2..4 must be re-tokenized from the edited line.
      model.document.pushEditOperations(null, <ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(2, 1, 2, 1),
          '*/ ',
          false,
          false,
          false,
        ),
      ], null);

      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(4), isFalse);

      expect(
        monaco.colorizeModelLine(model, 4),
        '<span class="mtk4">abc</span>',
      );
      expect(provider.encodedLines, <String>[
        '/*',
        'let x',
        '*/',
        'abc',
        '*/ let x',
        '*/',
        'abc',
      ]);
      expect(model.tokenization.hasAccurateTokensForLine(4), isTrue);

      // Line 2 is the comment/fg9 token again (closing comment) on the new
      // content; line 3 is now plain (not in-comment) -> mtk4.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">*&#47; let x</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk4">*&#47;</span>',
      );
      expect(provider.encodedLines, hasLength(7));
    });

    test('a model language switch resets the store and adopts the new '
        'encoded provider; switching back re-tokenizes from line 1', () {
      const String langA = 'wave139langA';
      const String langB = 'wave139langB';
      final _StoreProvider providerA = _bindEncoded(monaco, langA);
      final _StoreProvider providerB = _bindEncoded(
        monaco,
        langB,
        foreground: 6,
      );
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-lang.txt',
        text: '/*\nabc',
        languageId: langA,
      );
      addTearDown(model.dispose);

      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">abc</span>',
      );
      expect(providerA.encodedLines, <String>['/*', 'abc']);

      // `model.setLanguage` -> `resetTokenization` + language listener ->
      // support for langB.
      monaco.setModelLanguage(model, langB);
      expect(model.languageId, langB);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk6 mtki">&#47;*</span>',
      );
      expect(providerB.encodedLines, <String>['/*']);
      expect(providerA.encodedLines, <String>['/*', 'abc']);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk6 mtki">abc</span>',
      );
      expect(providerB.encodedLines, <String>['/*', 'abc']);

      // Switching back drops B's cache; A starts again from line 1.
      monaco.setModelLanguage(model, langA);
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(providerA.encodedLines, <String>['/*', 'abc', '/*']);
      expect(providerB.encodedLines, <String>['/*', 'abc']);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
    });

    test('a provider registered after the model is picked up on the first '
        'colorize; replacement, unregister, setColorMap and re-registration '
        'each invalidate the store', () {
      const String lang = 'wave139reg';
      _registerLanguage(monaco, lang);
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-registry.txt',
        text: '/*\nlet x',
        languageId: lang,
      );
      addTearDown(model.dispose);

      // No tokenizer yet: upstream `_fakeColorize`/null encoded metadata
      // renders `mtk1`, and no store is bound (the port does not bind the
      // model tokenization part for a model without a registered tokenizer).
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">let x</span>',
      );
      expect(model.tokenization.tokenizationRegistry, isNull);
      expect(model.tokenization.hasEncodedTokenStore, isFalse);

      // Registering the encoded provider: the first colorize binds the model
      // store to the facade registry and adopts the support.
      final _StoreProvider providerA = _StoreProvider(
        monaco: monaco,
        languageId: lang,
      );
      monaco.languages.setTokensProvider(lang, providerA);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(providerA.encodedLines, <String>['/*', 'let x']);
      expect(model.tokenization.tokenizationRegistry, same(monaco.tokenizers));
      expect(model.tokenization.hasEncodedTokenStore, isTrue);

      // `setColorMap` fires one change naming every registered language:
      // `TokenizerSyntaxTokenBackend.todo_resetTokenization` flushes the
      // store.
      monaco.tokenizers.setColorMap(const <String?>[
        '#000000',
        '#ffffff',
        '#000000',
      ]);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(2), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(providerA.encodedLines, <String>['/*', 'let x', '/*', 'let x']);

      // Replacing the provider flushes the store and the new provider is
      // used from line 1.
      final _StoreProvider providerB = _StoreProvider(
        monaco: monaco,
        languageId: lang,
        foreground: 6,
      );
      final MonacoSubscription registrationB = monaco.languages
          .setTokensProvider(lang, providerB);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk6 mtki">let x</span>',
      );
      expect(providerB.encodedLines, <String>['/*', 'let x']);
      expect(providerA.encodedLines, hasLength(4));

      // Disposing the registration removes the support (tokenizer absent):
      // the encoded store is inactive (`getLineEncodedTokens` null) and
      // colorizeModelLine renders the null-tokenization default `mtk1`.
      registrationB.dispose();
      expect(model.tokenization.hasEncodedTokenStore, isFalse);
      expect(model.tokenization.getLineEncodedTokens(1), isNull);
      expect(
        model.tokenization.getLineEncodedTokensWithoutTokenizing(1),
        isNull,
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">let x</span>',
      );

      // Re-registering an encoded provider is observed by the still-bound
      // store and re-tokenizes from line 1.
      final _StoreProvider providerC = _StoreProvider(
        monaco: monaco,
        languageId: lang,
        foreground: 5,
      );
      monaco.languages.setTokensProvider(lang, providerC);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk5 mtki">let x</span>',
      );
      expect(providerC.encodedLines, <String>['/*', 'let x']);
      expect(providerB.encodedLines, <String>['/*', 'let x']);
    });

    test('changing editor.maxTokenizationLineLength resets the store and the '
        'new threshold applies to the next colorize', () {
      final _StoreProvider provider = _bindEncoded(monaco, lang);
      monaco.maxTokenizationLineLength = 4;
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-limit.txt',
        text: '/*\nabcd\nx',
        languageId: lang,
      );
      addTearDown(model.dispose);

      // Line 2 is at the limit (4 >= 4): not handed to the provider, stored
      // as the null encoded fallback; line 3 resumes in-comment.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">abcd</span>',
      );
      expect(provider.encodedLines, <String>['/*']);
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">x</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'x']);
      expect(model.tokenization.hasAccurateTokensForLine(3), isTrue);

      // Raising the limit notifies the bound store (registry listener): both
      // prefixes are dropped, then line 2 is under the limit and tokenized.
      monaco.maxTokenizationLineLength = 5;
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(3), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">abcd</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'x', '/*', 'abcd']);
      expect(provider.receivedStates[3], const _StoreState(true));

      // Line 3 is tokenized again from the refreshed cache; line 1 is reused.
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">x</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'x', '/*', 'abcd', 'x']);
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(provider.encodedLines, hasLength(5));
    });

    test('disposing the model releases the tokenization store: reads return '
        'null and the provider is not called again', () {
      final _StoreProvider provider = _bindEncoded(monaco, lang);
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-dispose.txt',
        text: 'aa\nbb',
        languageId: lang,
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk4">bb</span>',
      );
      expect(provider.encodedLines, <String>['aa', 'bb']);
      final TextModelTokenization store = model.tokenization;

      monaco.disposeModel(model);
      expect(model.isDisposed, isTrue);
      // The same part is kept (like `TextModel.dispose`) but its caches,
      // support and registry binding are released.
      expect(model.tokenization, same(store));
      expect(store.tokenizationSupport, isNull);
      expect(store.tokenizationRegistry, isNull);
      expect(store.hasEncodedTokenStore, isFalse);
      expect(store.getLineEncodedTokens(1), isNull);
      expect(store.getLineEncodedTokensWithoutTokenizing(1), isNull);
      expect(provider.encodedLines, <String>['aa', 'bb']);
    });

    test(
      'a model built through MonacoModelService gets the facade language '
      'codec for the store\'s nullTokenizeEncoded fallback when colorized',
      () {
        const String lang = 'wave139svc';
        _registerLanguage(monaco, lang);
        final int encodedId = monaco.languages.getEncodedLanguageId(lang);
        final _StoreProvider provider = _StoreProvider(
          monaco: monaco,
          languageId: lang,
        );
        monaco.languages.setTokensProvider(lang, provider);
        // Direct service call: no `encodedLanguageIdEncoder` is passed.
        final MonacoModel model = monaco.models.createModel(
          id: 'wave139-store-svc.txt',
          text: 'abc',
          languageId: lang,
        );
        addTearDown(model.dispose);
        expect(model.encodedLanguageIdEncoder, isNull);

        // Line 'abc' (length 3 >= 2) is skipped: the stored fallback metadata
        // must still carry the facade's 8-bit language slot, not nullId.
        monaco.maxTokenizationLineLength = 2;
        expect(
          monaco.colorizeModelLine(model, 1),
          '<span class="mtk1">abc</span>',
        );
        expect(provider.encodedLines, isEmpty);
        final ModelLineEncodedTokens stored = model.tokenization
            .getLineEncodedTokens(1)!;
        expect(stored.tokens, <int>[3, nullTokenizeEncodedMetadata(encodedId)]);
        expect(
          EncodedTokenAttributes.getLanguageId(stored.getMetadata(0)),
          encodedId,
        );
        expect(
          stored
              .toLineTokens('abc', monaco.languages.languageIdCodec)
              .getLanguageId(0),
          lang,
        );
        expect(
          model.tokenization.getLineEncodedTokensWithoutTokenizing(1)!.tokens,
          stored.tokens,
        );
      },
    );

    test('classic model languages read the encoded colorizeModelLine store '
        'through the ClassicEncodedTokenizationSupport wrapper', () {
      final MonacoModel model = monaco.createModel(
        id: 'wave139-store-classic.js',
        text: '/* comment\nstill comment',
        languageId: 'javascript',
      );
      addTearDown(model.dispose);

      // Upstream `Colorizer.colorizeModelLine` reads the model's encoded
      // store for every support; wave141 routes the classic JavaScript support
      // through `encodedSupportFor`'s wrapper (`_toBinaryTokens` with the vs
      // theme): the carried block-comment line is the theme comment foreground
      // `mtk8` (oracle: `/* comment\nstill comment` in `vs`).
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">still comment</span>',
      );
      final TextModelTokenization store = model.tokenization;
      expect(store.tokenizationRegistry, same(monaco.tokenizers));
      expect(store.hasEncodedTokenStore, isTrue);
      final ModelLineEncodedTokens line1 = store.getLineEncodedTokens(1)!;
      expect(line1.count, 1);
      expect(line1.getEndOffset(0), 10);
      final ModelLineEncodedTokens line2 = store.getLineEncodedTokens(2)!;
      expect(line2.count, 1);
      expect(line2.getEndOffset(0), 13);
      expect(
        line2
            .toLineTokens('still comment', monaco.languages.languageIdCodec)
            .getClassName(0),
        'mtk8',
      );
      expect(store.hasAccurateTokensForLine(1), isTrue);
      expect(store.hasAccurateTokensForLine(2), isTrue);
      // The typed store still serves the classic comment token for the
      // editor renderer; it was filled by the same classic `tokenizeLine`
      // call that produced the encoded pairs.
      final ModelLineTokens typed = store.getLineTokensWithoutTokenizing(2);
      expect(typed.tokens.single.type, 'comment');
      expect(
        store.getLineEncodedTokensWithoutTokenizing(2)!.tokens,
        line2.tokens,
      );
    });
  });
}
