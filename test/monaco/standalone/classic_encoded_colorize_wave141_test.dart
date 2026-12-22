// Wave141 MON-CORE-01: the classic `Colorizer` / model-store seams now use
// upstream's encoded metadata for every support, not only encoded providers.
//
// Upstream references (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * `standalone/browser/colorizer.ts:104-109` `Colorizer.colorizeModelLine`:
//     `model.tokenization.forceTokenization(lineNumber)` then
//     `model.tokenization.getLineTokens(lineNumber).inflate()`.
//   * `:182-222` `_actualColorize`: `tokenizeEncoded(line, true, state)` for
//     every support, `LineTokens.convertToEndOffset`, state flows through
//     `tokenizeResult.endState`.
//   * `:111-167` `_fakeColorize`: for an unregistered language, one token with
//     `FontStyle.None`, `ColorId.DefaultForeground` 1 and
//     `ColorId.DefaultBackground` 2 per line -> `mtk1`.
//   * `standalone/browser/standaloneLanguages.ts:209-264`
//     `TokenizationSupportAdapter._toBinaryTokens` /
//     `tokenizeEncoded`: classic scopes go through the editor `TokenTheme`
//     (`theme match | BALANCED_BRACKETS_MASK`), equal adjacent metadata
//     collapses, `endState.equals(state)` reuses the incoming state.
//   * `common/encodedTokenAttributes.ts:125-144`
//     `TokenMetadata.getClassNameFromMetadata`: `mtk<foreground>` plus
//     `mtki`/`mtkb`/`mtku`/`mtks`.
//   * `common/model/textModelTokens.ts:426-443` `safeTokenize` and
//     `tokenizerSyntaxTokenBackend.ts:258-263` `forceTokenization` fill the
//     model's encoded store; `common/model/tokens/contiguousTokensStore.ts:
//     36-52` returns the default encoded stream for a not-yet-tokenized line.
//
// Oracle: `monaco-editor` 0.57.0 (`esm/vs/editor/editor.api.js` +
// `languages/definitions/{typescript,javascript,css,html}` +
// `languages/features/json/jsonMode`) run under Node + jsdom; classes below
// were checked against its `monaco.editor.colorize` output in `vs`/`vs-dark`
// (the port's simplified HTML shape keeps spans + escaped text + plain `\n`,
// without upstream's outer spans/nbsp/`<br/>`).
//
// Port specifics pinned here:
//   * classic supports get `ClassicEncodedTokenizationSupport` from
//     `encodedSupportFor` once the facade theme is installed;
//   * `TextModelTokenization` fills the encoded store through that wrapper and
//     the typed store from the SAME classic `tokenizeLine` call
//     (`tokenizeEncodedWithClassicResult`), so the editor renderer keeps its
//     typed tokens and the provider call count is still one per line;
//   * `colorizeModelLine` reuses the cached encoded prefix;
//   * `safeTokenize` fallbacks (line limit, throw, throwing `getInitialState`)
//     fill both projections; `getInitialState` throwing makes the tokenizer
//     absent for the whole model.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

class _ProbeState extends TokenizerState {
  const _ProbeState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _ProbeState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _ProbeState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_ProbeState($inComment)';
}

/// Classic typed support used for the wrapper/encoded-store probes.
///
/// * `/*...` (or a line while in comment) emits one `comment` scope token,
///   closing on `*/`; the end state carries the in-comment flag.
/// * every other non-empty line emits one whole-line [tokenType] token with
///   the same string as its scope (default `keyword` -> `mtk6` in `vs`).
/// * records every `tokenizeLine`/initialState call; [throwOn] lines throw
///   from `tokenizeLine`, [throwInitial] throws from `initialState`.
class _ProbeClassicTokenizer extends TokenizationSupport {
  _ProbeClassicTokenizer({
    required this.languageId,
    this.throwOn = const <String>{},
    this.throwInitial = false,
  });

  @override
  final String languageId;
  final Set<String> throwOn;
  final bool throwInitial;

  int calls = 0;
  int initialCalls = 0;
  final List<String> tokenizedLines = <String>[];
  final List<TokenizerState> receivedStates = <TokenizerState>[];

  @override
  String get tokenPostfix => 'probe';

  @override
  TokenizerState get initialState {
    initialCalls++;
    if (throwInitial) throw StateError('initial boom');
    return const _ProbeState(false);
  }

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calls++;
    tokenizedLines.add(line);
    receivedStates.add(state);
    if (throwOn.contains(line)) throw StateError('tokenize boom: $line');
    final bool inComment = state is _ProbeState && state.inComment;
    if (inComment || line.startsWith('/*')) {
      final bool closes = line.contains('*/');
      return TokenizationLineResult(
        tokens: <TokenizedToken>[
          if (line.isNotEmpty)
            TokenizedToken(
              startIndex: 0,
              endIndex: line.length,
              type: 'comment',
              scope: 'comment',
            ),
        ],
        endState: _ProbeState(!closes),
      );
    }
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        if (line.isNotEmpty)
          TokenizedToken(
            startIndex: 0,
            endIndex: line.length,
            type: 'keyword',
            scope: 'keyword',
          ),
      ],
      endState: state,
    );
  }
}

/// Classic manual provider emitting scopes with theme font styles: `emphasis`
/// (italic) and `strong` (bold) in the `vs`/`vs-dark` standalone token themes.
class _FontStyleClassicProvider extends MonacoTokensProvider {
  _FontStyleClassicProvider(this.languageId);

  final String languageId;
  int calls = 0;

  @override
  TokenizerState getInitialState() => const _ProbeState(false);

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    calls++;
    final List<MonacoProviderToken> tokens = <MonacoProviderToken>[];
    if (line.startsWith('emphasis')) {
      tokens.add(
        MonacoProviderToken(startIndex: 0, scopes: 'emphasis.$languageId'),
      );
    }
    final int strong = line.indexOf('strong');
    if (strong >= 0) {
      tokens.add(
        MonacoProviderToken(startIndex: strong, scopes: 'strong.$languageId'),
      );
    }
    return MonacoLineTokens(tokens: tokens, endState: state);
  }
}

void _registerLanguage(Monaco monaco, String id) {
  monaco.languages.register(MonacoLanguageMetadata(id: id));
}

void main() {
  late Monaco monaco;

  setUp(() => monaco = Monaco());
  tearDown(() {
    monaco.setColorMap(null);
    monaco.dispose();
  });

  group('Monaco.colorize classic supports use encoded metadata (mtk<fg>)', () {
    test('TypeScript / JSON / HTML / CSS in the default vs theme match the '
        'monaco-editor 0.57 Node oracle', () {
      // Oracle vs: `const` mtk6, ` x = ` mtk1, `1` mtk7, `;` mtk1.
      expect(
        monaco.colorize('const x = 1;', languageId: 'typescript'),
        '<span class="mtk6">const</span>'
        '<span class="mtk1"> x = </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">;</span>',
      );
      // Oracle vs JSON: `{`/`: `/`, `/`}` mtk1, key strings mtk20, number
      // mtk7, keyword `true` mtk5.
      expect(
        monaco.colorize('{"a": 1, "b": true}', languageId: 'json'),
        '<span class="mtk1">{</span>'
        '<span class="mtk20">&quot;a&quot;</span>'
        '<span class="mtk1">: </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">, </span>'
        '<span class="mtk20">&quot;b&quot;</span>'
        '<span class="mtk1">: </span>'
        '<span class="mtk5">true</span>'
        '<span class="mtk1">}</span>',
      );
      // Oracle vs HTML: delimiters mtk10, tag mtk14, attribute name mtk4,
      // attribute value mtk6, text mtk1.
      expect(
        monaco.colorize('<div class="x">hi</div>', languageId: 'html'),
        '<span class="mtk10">&lt;</span>'
        '<span class="mtk14">div</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk4">class</span>'
        '<span class="mtk10">=</span>'
        '<span class="mtk6">&quot;x&quot;</span>'
        '<span class="mtk10">&gt;</span>'
        '<span class="mtk1">hi</span>'
        '<span class="mtk10">&lt;&#47;</span>'
        '<span class="mtk14">div</span>'
        '<span class="mtk10">&gt;</span>',
      );
      // Oracle vs CSS: selector `a` mtk14, ` { ` mtk1, property `color:`
      // mtk4, value `red` mtk5, `; }` mtk1.
      expect(
        monaco.colorize('a { color: red; }', languageId: 'css'),
        '<span class="mtk14">a</span>'
        '<span class="mtk1"> { </span>'
        '<span class="mtk4">color:</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk5">red</span>'
        '<span class="mtk1">; }</span>',
      );
    });

    test('vs-dark retargets the classic wrapper: the same source renders the '
        'dark theme metadata ids', () {
      monaco.setTheme('vs-dark');
      // Oracle vs-dark: `let`/`const` keyword mtk8, ` x ` mtk1, `=`/`;`
      // delimiter mtk9, string `"hi"` mtk5, number `1` mtk6, comment mtk7.
      expect(
        monaco.colorize('let x', languageId: 'typescript'),
        '<span class="mtk8">let</span><span class="mtk1"> x</span>',
      );
      expect(
        monaco.colorize('const x = 1;', languageId: 'typescript'),
        '<span class="mtk8">const</span>'
        '<span class="mtk1"> x </span>'
        '<span class="mtk9">=</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk6">1</span>'
        '<span class="mtk9">;</span>',
      );
      expect(
        monaco.colorize('const x = "hi"; // c', languageId: 'javascript'),
        '<span class="mtk8">const</span>'
        '<span class="mtk1"> x </span>'
        '<span class="mtk9">=</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk5">&quot;hi&quot;</span>'
        '<span class="mtk9">;</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk7">&#47;&#47; c</span>',
      );
      // Oracle vs-dark JSON: `{`/`:`/`,`/`}` mtk9, key strings mtk4, number
      // mtk6, keyword `true` mtk5.
      expect(
        monaco.colorize('{"a": 1, "b": true}', languageId: 'json'),
        '<span class="mtk9">{</span>'
        '<span class="mtk4">&quot;a&quot;</span>'
        '<span class="mtk9">:</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk6">1</span>'
        '<span class="mtk9">,</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk4">&quot;b&quot;</span>'
        '<span class="mtk9">:</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk5">true</span>'
        '<span class="mtk9">}</span>',
      );
    });

    test('classic theme scopes carry font-style classes (emphasis italic, '
        'strong bold) like upstream TokenTheme.match', () {
      const String lang = 'wave141-font';
      _registerLanguage(monaco, lang);
      final _FontStyleClassicProvider provider = _FontStyleClassicProvider(
        lang,
      );
      monaco.languages.setTokensProvider(lang, provider);
      // Oracle custom classic provider in vs: `emphasis ` -> `mtk1 mtki`,
      // `strong` -> `mtk1 mtkb`.
      expect(
        monaco.colorize('emphasis strong', languageId: lang),
        '<span class="mtk1 mtki">emphasis </span>'
        '<span class="mtk1 mtkb">strong</span>',
      );
      expect(provider.calls, 1);
      // The same font styles are theme-independent in vs-dark.
      monaco.setTheme('vs-dark');
      addTearDown(() => monaco.setTheme('vs'));
      expect(
        monaco.colorize('emphasis strong', languageId: lang),
        '<span class="mtk1 mtki">emphasis </span>'
        '<span class="mtk1 mtkb">strong</span>',
      );
      // Classic tokenize stays typed.
      expect(
        monaco
            .tokenize('emphasis strong', languageId: lang)
            .map((MonacoToken t) => t.type)
            .toSet(),
        <String>{'emphasis', 'strong'},
      );
    });
  });

  group('Monaco.colorize unregistered languages use _fakeColorize (mtk1)', () {
    const String lang = 'wave141-unknown';

    test(
      'one default-metadata span per non-empty line; no fallback marker',
      () {
        expect(
          monaco.colorize('hello world', languageId: lang),
          '<span class="mtk1">hello world</span>',
        );
        expect(monaco.colorize(''), '');
        expect(monaco.colorize('\n'), '\n');
        // An empty line has no span (upstream `_fakeColorize` renders only the
        // line's default token when the line is non-empty).
        expect(
          monaco.colorize('a\n\nb', languageId: lang),
          '<span class="mtk1">a</span>\n\n<span class="mtk1">b</span>',
        );
        expect(
          monaco.colorize('var x = 1;\nconst y = 2;', languageId: lang),
          '<span class="mtk1">var x = 1;</span>\n'
          '<span class="mtk1">const y = 2;</span>',
        );
        expect(monaco.colorize('x', languageId: lang), isNot(contains('mtk-')));
      },
    );

    test('tabs expand inside the single mtk1 span and HTML is escaped', () {
      expect(
        monaco.colorize('\tvar x = 1;', languageId: lang),
        '<span class="mtk1">    var x = 1;</span>',
      );
      expect(
        monaco.colorize('a\tb', languageId: lang, tabSize: 2),
        '<span class="mtk1">a b</span>',
      );
      expect(
        monaco.colorize('a < b & c', languageId: lang),
        '<span class="mtk1">a &lt; b &amp; c</span>',
      );
      // A registered language without a tokenizer also takes `_fakeColorize`.
      final String registered = 'wave141-registered-no-tokenizer';
      _registerLanguage(monaco, registered);
      expect(
        monaco.colorize('hello', languageId: registered),
        '<span class="mtk1">hello</span>',
      );
      // `colorizeModelLine` for a model without a tokenizer renders the same
      // default metadata (upstream null encoded stream), no fallback class.
      final MonacoModel model = monaco.createModel(
        id: 'wave141-unknown.txt',
        text: 'first\nsecond',
        languageId: lang,
      );
      addTearDown(model.dispose);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">second</span>',
      );
      expect(model.tokenization.tokenizationRegistry, isNull);
      expect(model.tokenization.hasEncodedTokenStore, isFalse);
    });

    test('port-only allowFallback: false still throws before rendering', () {
      expect(
        () => monaco.colorize('x', languageId: lang, allowFallback: false),
        throwsStateError,
      );
    });
  });

  group('classic TextModelTokenization encoded store via the wrapper', () {
    const String lang = 'wave141-store-classic';

    setUp(() => _registerLanguage(monaco, lang));

    test('hasEncodedTokenStore is true for a classic support with the registry '
        'theme; getLineEncodedTokens returns the wrapper end-offset pairs and '
        'the typed store still serves getLineTokens', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-store.txt',
        text: '/*\nabc\n*/ tail',
        languageId: lang,
      );
      addTearDown(model.dispose);
      final TextModelTokenization store = model.tokenization;
      store.bindTokenizationRegistry(monaco.tokenizers);
      final int encodedId = monaco.languages.getEncodedLanguageId(lang);
      store.encodedLanguageIdEncoder = monaco.languages.getEncodedLanguageId;

      // A classic support resolves to the registry's cached encoded wrapper.
      expect(store.tokenizationSupport, isA<_ProbeClassicTokenizer>());
      final EncodedTokenizationSupport? wrapper = monaco.tokenizers
          .encodedSupportFor(lang);
      expect(wrapper, isA<ClassicEncodedTokenizationSupport>());
      expect(store.hasEncodedTokenStore, isTrue);

      // Pure store read before any tokenization: upstream
      // `ContiguousTokensStore.getTokens`'s default stream.
      expect(store.getLineEncodedTokensWithoutTokenizing(1)!.tokens, <int>[
        2,
        defaultEncodedTokenMetadata(encodedId),
      ]);
      expect(tokenizer.calls, 0);

      // Line 1 is the comment opener: one end-offset pair, `comment` scope ->
      // vs comment foreground mtk8.
      final ModelLineEncodedTokens line1 = store.getLineEncodedTokens(1)!;
      expect(tokenizer.calls, 1);
      expect(tokenizer.tokenizedLines, <String>['/*']);
      expect(line1.tokens, hasLength(2));
      expect(line1.tokens[0], 2);
      final int line1Metadata = line1.tokens[1];
      expect(
        EncodedTokenAttributes.getTokenType(line1Metadata),
        StandardTokenType.comment,
      );
      expect(
        EncodedTokenAttributes.getFontStyle(line1Metadata),
        FontStyle.none,
      );
      expect(
        monaco.tokenizers.getColorMap()![EncodedTokenAttributes.getForeground(
          line1Metadata,
        )],
        '#008000',
      );
      expect(
        EncodedTokenAttributes.getBackground(line1Metadata),
        ColorId.defaultBackground,
      );
      expect(EncodedTokenAttributes.getLanguageId(line1Metadata), encodedId);
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(line1Metadata),
        isTrue,
      );
      expect(
        line1
            .toLineTokens('/*', monaco.languages.languageIdCodec)
            .getClassName(0),
        'mtk8',
      );
      expect(line1.endState, const _ProbeState(true));
      // The same pairs the registry's `safeTokenizeEncodedLine` seam returns.
      final EncodedTokenizationResult safeLine1 = monaco.tokenizers
          .safeTokenizeEncodedLine(
            '/*',
            languageId: lang,
            encodedLanguageId: encodedId,
          );
      expect(line1.tokens, safeLine1.tokens);
      // The registry seam call above is a second classic tokenizeLine call
      // (`safeTokenizeEncodedLine` resolves the wrapper's initialState itself).
      expect(tokenizer.calls, 2);

      // Line 2 carries the block-comment state; the wrapper's end state is
      // the incoming state reused (`endState.equals(state)`).
      final ModelLineEncodedTokens line2 = store.getLineEncodedTokens(2)!;
      expect(tokenizer.calls, 3);
      expect(tokenizer.tokenizedLines, <String>['/*', '/*', 'abc']);
      expect(tokenizer.receivedStates.last, const _ProbeState(true));
      final int commentFg = monaco.tokenizers.getColorMap()!.indexOf('#008000');
      expect(line2.tokens.length, 2);
      expect(line2.getEndOffset(0), 3);
      expect(
        EncodedTokenAttributes.getTokenType(line2.getMetadata(0)),
        StandardTokenType.comment,
      );
      expect(
        EncodedTokenAttributes.getForeground(line2.getMetadata(0)),
        commentFg,
      );
      expect(line2.endState, const _ProbeState(true));
      expect(
        line2
            .toLineTokens('abc', monaco.languages.languageIdCodec)
            .getClassName(0),
        'mtk8',
      );

      // Cache reuse: neither the encoded nor the typed read calls the classic
      // tokenizer again (one call per line, like upstream's one
      // `tokenizeEncoded` per line).
      expect(identical(store.getLineEncodedTokens(2), line2), isTrue);
      final ModelLineTokens typed2 = store.getLineTokens(2);
      expect(tokenizer.calls, 3);
      expect(typed2.tokens.single.type, 'comment');
      expect(typed2.tokens.single.scope, 'comment');
      expect(store.hasAccurateTokensForLine(2), isTrue);
      expect(store.hasAccurateTokensForLine(3), isFalse);
      expect(store.isCheapToTokenize(3), isTrue);
      expect(
        store.getLineEncodedTokensWithoutTokenizing(2)!.tokens,
        line2.tokens,
      );

      // `forceTokenization` (upstream `updateTokensUntilLine`) extends both
      // projections together from the first invalid line.
      store.forceTokenization(3);
      expect(tokenizer.calls, 4);
      expect(tokenizer.tokenizedLines, <String>['/*', '/*', 'abc', '*/ tail']);
      expect(tokenizer.receivedStates.last, const _ProbeState(true));
      expect(store.hasAccurateTokensForLine(3), isTrue);
      // Line 3 leaves the comment at `*/` and the trailing `tail` is the
      // next token (`keyword` after the comment state closes). The encoded
      // tokens may split at `*/`; the typed tokens still carry the comment.
      final ModelLineTokens typed3 = store.getLineTokens(3);
      expect(typed3.tokens.first.type, 'comment');
      expect(
        store
            .getLineEncodedTokensWithoutTokenizing(3)!
            .toLineTokens('*/ tail', monaco.languages.languageIdCodec)
            .getCount(),
        greaterThanOrEqualTo(1),
      );
      expect(tokenizer.calls, 4);
    });

    test('tokenizeIfCheap / forceTokenization fill the encoded store for '
        'classic supports and keep the typed store in sync', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-cheap.txt',
        text: 'aa\nbb\ncc',
        languageId: lang,
      );
      addTearDown(model.dispose);
      final TextModelTokenization store = model.tokenization;
      store.bindTokenizationRegistry(monaco.tokenizers);

      expect(store.hasEncodedTokenStore, isTrue);
      expect(store.isCheapToTokenize(1), isTrue);
      expect(store.isCheapToTokenize(2), isFalse);
      store.tokenizeIfCheap(2);
      expect(tokenizer.calls, 0);

      store.forceTokenization(2);
      expect(tokenizer.calls, 2);
      expect(store.hasAccurateTokensForLine(1), isTrue);
      expect(store.hasAccurateTokensForLine(2), isTrue);
      expect(store.hasAccurateTokensForLine(3), isFalse);
      expect(store.getLineEncodedTokensWithoutTokenizing(2)!.tokens.length, 2);
      expect(
        store.getLineTokensWithoutTokenizing(2).tokens.single.type,
        'keyword',
      );
      // Both projections come from the same two classic tokenizeLine calls.
      store.tokenizeIfCheap(3);
      expect(tokenizer.calls, 3);
      expect(store.hasAccurateTokensForLine(3), isTrue);
      expect(
        store.getLineTokensWithoutTokenizing(3).tokens.single.type,
        'keyword',
      );
      expect(store.getLineEncodedTokens(3)!.tokens.length, 2);
      expect(tokenizer.calls, 3);
    });

    test('line limit: the skipped classic line stores nullTokenizeEncoded '
        'plus the typed nullTokenize token and keeps the incoming state', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
      );
      monaco.registerTokenizer(lang, tokenizer);
      monaco.maxTokenizationLineLength = 4;
      final MonacoModel model = monaco.createModel(
        id: 'wave141-limit.txt',
        text: '/*\nabcd\nx',
        languageId: lang,
      );
      addTearDown(model.dispose);
      final int encodedId = monaco.languages.getEncodedLanguageId(lang);
      final TextModelTokenization store = model.tokenization;
      store.bindTokenizationRegistry(monaco.tokenizers);

      // `abcd` (length 4 >= 4) is skipped: neither projection calls the
      // provider for it; both keep the in-comment state from line 1.
      final String line2Html = monaco.colorizeModelLine(model, 2);
      expect(line2Html, '<span class="mtk1">abcd</span>');
      expect(tokenizer.tokenizedLines, <String>['/*']);
      expect(tokenizer.calls, 1);
      expect(tokenizer.initialCalls, 1);

      final ModelLineEncodedTokens line2 = store.getLineEncodedTokens(2)!;
      expect(line2.tokens, <int>[4, nullTokenizeEncodedMetadata(encodedId)]);
      expect(line2.endState, const _ProbeState(true));
      final ModelLineTokens typed2 = store.getLineTokensWithoutTokenizing(2);
      expect(typed2.tokens, <TokenizedToken>[nullTokenizeToken(4)]);
      expect(typed2.tokens.single.type, 'text');
      expect(typed2.endState, const _ProbeState(true));

      // Line 3 resumes from the kept in-comment state: `x` is a comment, not
      // a keyword, and the provider sees the carried state.
      expect(monaco.colorizeModelLine(model, 3), '<span class="mtk8">x</span>');
      expect(tokenizer.tokenizedLines, <String>['/*', 'x']);
      expect(tokenizer.receivedStates.last, const _ProbeState(true));
      expect(store.hasAccurateTokensForLine(3), isTrue);

      // Raising the limit fires the registry's colour-map/limit change path:
      // both prefixes are dropped and line 2 is tokenized normally.
      monaco.maxTokenizationLineLength = 5;
      expect(store.hasAccurateTokensForLine(1), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">abcd</span>',
      );
      expect(tokenizer.tokenizedLines, <String>['/*', 'x', '/*', 'abcd']);
      expect(store.hasAccurateTokensForLine(2), isTrue);
    });

    test('a throwing classic tokenizeLine stores the null fallbacks for that '
        'line only and carries the state into the next line', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
        throwOn: const <String>{'boom'},
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-throw.txt',
        text: 'ok\nboom\nok',
        languageId: lang,
      );
      addTearDown(model.dispose);
      final int encodedId = monaco.languages.getEncodedLanguageId(lang);
      final TextModelTokenization store = model.tokenization;
      store.bindTokenizationRegistry(monaco.tokenizers);

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk6">ok</span>',
      );
      // Upstream `safeTokenize` catches the throwing line and stores
      // `nullTokenizeEncoded(encodedId, state)` (one default `mtk1` span) plus
      // the typed `nullTokenize` token, keeping the incoming state.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">boom</span>',
      );
      final ModelLineEncodedTokens line2 = store.getLineEncodedTokens(2)!;
      expect(line2.tokens, <int>[4, nullTokenizeEncodedMetadata(encodedId)]);
      expect(line2.endState, const _ProbeState(false));
      final ModelLineTokens typed2 = store.getLineTokensWithoutTokenizing(2);
      expect(typed2.tokens, <TokenizedToken>[nullTokenizeToken(4)]);
      expect(typed2.endState, const _ProbeState(false));

      // The next line resumes normally.
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk6">ok</span>',
      );
      expect(tokenizer.tokenizedLines, <String>['ok', 'boom', 'ok']);
      expect(tokenizer.receivedStates.last, const _ProbeState(false));
      expect(store.hasAccurateTokensForLine(3), isTrue);
    });

    test('a throwing classic getInitialState makes the tokenizer absent for '
        'the whole model: provider never called, every line null fallback', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
        throwInitial: true,
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-initial-throw.txt',
        text: 'aa\nbb',
        languageId: lang,
      );
      addTearDown(model.dispose);
      final int encodedId = monaco.languages.getEncodedLanguageId(lang);
      final TextModelTokenization store = model.tokenization;
      store.bindTokenizationRegistry(monaco.tokenizers);

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk1">aa</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">bb</span>',
      );
      expect(tokenizer.initialCalls, 1);
      expect(tokenizer.calls, 0);
      expect(store.getLineEncodedTokens(1)!.tokens, <int>[
        2,
        nullTokenizeEncodedMetadata(encodedId),
      ]);
      expect(store.getLineEncodedTokens(2)!.tokens, <int>[
        2,
        nullTokenizeEncodedMetadata(encodedId),
      ]);
      expect(store.getLineTokensWithoutTokenizing(1).tokens, <TokenizedToken>[
        nullTokenizeToken(2),
      ]);
      expect(store.hasAccurateTokensForLine(2), isTrue);
      expect(store.isCheapToTokenize(2), isTrue);
      // The provider is never called again, even after a reset/reselect.
      store.resetTokenization();
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">bb</span>',
      );
      expect(tokenizer.calls, 0);
    });
  });

  group('Monaco.colorizeModelLine classic store reuse and state', () {
    const String lang = 'wave141-model-classic';

    setUp(() {
      _registerLanguage(monaco, lang);
    });

    test('the cached encoded prefix is reused; only the invalid suffix is '
        'tokenized; theme switches invalidate it', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-model.txt',
        text: '/*\nabc\n*/ tail\nend',
        languageId: lang,
      );
      addTearDown(model.dispose);

      // Line 2 requires line 1's in-comment state: both classic lines are
      // tokenized once through the wrapper and rendered `mtk8`.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">abc</span>',
      );
      expect(tokenizer.tokenizedLines, <String>['/*', 'abc']);
      expect(tokenizer.calls, 2);
      expect(model.tokenization.hasEncodedTokenStore, isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);

      // A second call for the same line is a pure cache hit.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">abc</span>',
      );
      expect(tokenizer.calls, 2);
      // An earlier line is a cache hit too.
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk8">&#47;*</span>',
      );
      expect(tokenizer.calls, 2);

      // Only line 3 (the comment-closing line) is tokenized next; the prefix
      // lines 1..2 are reused and the state flows in.
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk8">*&#47; tail</span>',
      );
      expect(tokenizer.tokenizedLines, <String>['/*', 'abc', '*/ tail']);
      expect(tokenizer.receivedStates[2], const _ProbeState(true));
      expect(tokenizer.calls, 3);

      // Line 4 is outside the comment: keyword `end` -> `mtk6`, one call.
      expect(
        monaco.colorizeModelLine(model, 4),
        '<span class="mtk6">end</span>',
      );
      expect(tokenizer.calls, 4);
      expect(tokenizer.tokenizedLines.last, 'end');

      // A theme switch fires `setColorMap` -> the bound store drops both
      // prefixes; the same line is re-tokenized under the new theme.
      monaco.setTheme('vs-dark');
      addTearDown(() => monaco.setTheme('vs'));
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(4), isFalse);
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk7">abc</span>',
      );
      expect(tokenizer.calls, 6);
      expect(tokenizer.tokenizedLines, <String>[
        '/*',
        'abc',
        '*/ tail',
        'end',
        '/*',
        'abc',
      ]);
      monaco.setTheme('vs');
    });

    test('a content edit invalidates the classic encoded suffix from the '
        'changed line', () {
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: lang,
      );
      monaco.registerTokenizer(lang, tokenizer);
      final MonacoModel model = monaco.createModel(
        id: 'wave141-edit.txt',
        text: '/*\nabc\ndef',
        languageId: lang,
      );
      addTearDown(model.dispose);

      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk8">def</span>',
      );
      expect(tokenizer.calls, 3);

      model.document.setValue('/* x\nabc\ndef');
      // Both prefixes are dropped from line 1; the next read re-tokenizes
      // the edited line and carries state forward again.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">abc</span>',
      );
      expect(tokenizer.tokenizedLines.sublist(3), <String>['/* x', 'abc']);
      expect(tokenizer.calls, 5);
    });
  });

  group('classic encoded store stays inactive without a registry theme', () {
    test('a classic support in a bare registry has no encoded projection '
        '(existing typed-only behavior preserved)', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final _ProbeClassicTokenizer tokenizer = _ProbeClassicTokenizer(
        languageId: 'wave141-bare',
      );
      registry.register('wave141-bare', tokenizer);
      expect(registry.encodedSupportFor('wave141-bare'), isNull);
      expect(registry.supportFor('wave141-bare'), same(tokenizer));
    });
  });
}
