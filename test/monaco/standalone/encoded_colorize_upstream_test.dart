// Upstream-derived tests for wave138 MON-CORE-01: the encoded `Colorizer`
// consumer (`Monaco.colorize` / `Monaco.colorizeModelLine`) and the editor
// `LineTokens` representation (`EncodedLineTokens`, `convertToEndOffset`).
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/colorizer.ts:182-222`
//       `_actualColorize`: `let state = tokenizationSupport.getInitialState()`
//       then per line `tokenizeEncoded(line, true, state)` ->
//       `LineTokens.convertToEndOffset(tokenizeResult.tokens, line.length)` ->
//       `new LineTokens(...)` -> `renderViewLine`; `state =
//       tokenizeResult.endState`. No try/catch around `tokenizeEncoded` (a
//       throwing provider rejects the colorize promise); the port is
//       synchronous so the throw propagates.
//   * `:52-73` `Colorizer.colorize`: BOM strip (`startsWithUTF8BOM`), `tabSize`
//       default 4, `splitLines`, for an unregistered language -> `_fakeColorize`.
//       `colorizeModelLine` (`:104-109`) uses the model token store
//       (`forceTokenization` + `getLineTokens().inflate()`), which
//       `safeTokenize` fills with `tokenizeEncoded` + `convertToEndOffset`.
//   * `:101-108` `Colorizer.colorizeLine` -> `renderViewLine`, which writes
//       `tokens.getClassName(tokenIndex)` into each span's `class`
//       (`viewLineRenderer.ts:597,1066-1077`).
//   * `src/vs/editor/common/encodedTokenAttributes.ts:125-144`
//       `TokenMetadata.getClassNameFromMetadata`: `mtk<foreground>` plus
//       `mtki`/`mtkb`/`mtku`/`mtks`.
//   * `src/vs/editor/common/tokens/lineTokens.ts:55-62`
//       `LineTokens.convertToEndOffset`.
//   * `src/vs/editor/common/model/textModelTokens.ts:426-443` `safeTokenize`:
//       try `tokenizeEncoded(line, true, state.clone())`, catch -> fallback
//       `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`, then
//       `LineTokens.convertToEndOffset(r.tokens, text.length)`.
//   * `src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:
//     97-114` `initializeTokenization`: a throwing `getInitialState` counts as
//       an absent tokenizer (every line uses the null encoded fallback).
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:115-139,343-356`
//       encoded manual provider: `tokenizeEncoded` works without the optional
//       classic `tokenize`; the latter throws `'Not supported!'`, which is why
//       `monaco.editor.tokenize` (classic `ITokenizationSupport.tokenize`)
//       throws for an encoded-only provider while `Colorizer` works.
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:353-366`
//       `monaco.editor.colorize` / `colorizeModelLine`.
//
// The port keeps its simplified HTML shape for both paths: spans + escaped
// gaps + plain `\n` between lines (no nested `<span>`/`&nbsp;`/`<br/>`), tabs
// expanded at tab stops. Every support uses the upstream metadata class name
// (`mtk<foreground>` + font classes): wave141 switches classic supports to the
// encoded path too (`ClassicEncodedTokenizationSupport`, upstream
// `TokenizationSupportAdapter.tokenizeEncoded`), matching
// `Colorizer._actualColorize`'s `tokenizeEncoded` call for every support.
// An empty encoded token list renders its line as escaped plain text (port
// robustness; upstream logs a text/token length mismatch and renders nothing
// for that line). Lines are split on `\n` only, like the port's classic
// `tokenize`/`colorize` (upstream `splitLines` also splits `\r\n`/`\r`).
//
// Wave139: `colorizeModelLine` now reads `MonacoModel.tokenization` (the
// encoded `ModelLineEncodedTokens` store) when the model language has an
// encoded support. Repeated calls reuse the cached prefix instead of
// re-tokenizing it (`forceTokenization` fills only the invalid suffix,
// `tokenizerSyntaxTokenBackend.ts:258-263`), so the two model-line tests below
// expect only the newly needed lines to reach the provider. The store's own
// fallback/invalidation matrix lives in `encoded_model_store_upstream_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

class _ColorState extends TokenizerState {
  const _ColorState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _ColorState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _ColorState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_ColorState($inComment)';
}

/// Configurable encoded provider whose metadata is built through
/// `EncodedTokenAttributes.set` with the facade's encoded language id, so the
/// rendered classes are the upstream `TokenMetadata.getClassNameFromMetadata`
/// values.
///
/// Tokens:
///   * `let x` -> `[0, Other/bold/fg5], [4, String/underline/fg6]`;
///   * `abc` -> one token `[0, Other/bold/fg9]`;
///   * block-comment writing (`/*` / `*/`) -> one comment/italic/fg9/bg3
///     balanced token covering the whole line, with the carried in-comment
///     state;
///   * an empty line -> `[]`;
///   * anything else -> one `[0, Other/fg4]` token;
///   * [specialTokens] overrides individual lines (start-offset pairs from the
///     encoded language id);
///   * [throwOn] lines throw from `tokenizeEncoded`; [throwInitial] throws from
///     `getInitialState`.
class _EncodedColorProvider extends MonacoEncodedTokensProvider {
  _EncodedColorProvider({
    required this.monaco,
    required this.languageId,
    this.classic = false,
    this.throwOn = const <String>{},
    this.throwInitial = false,
    this.specialTokens =
        const <String, List<int> Function(int encodedLanguageId)>{},
  });

  final Monaco monaco;
  final String languageId;
  final bool classic;
  final Set<String> throwOn;
  final bool throwInitial;
  final Map<String, List<int> Function(int encodedLanguageId)> specialTokens;

  final List<String> encodedLines = <String>[];
  final List<String> classicLines = <String>[];
  final List<TokenizerState> receivedStates = <TokenizerState>[];

  int get encodedLanguageId =>
      monaco.languages.getEncodedLanguageId(languageId);

  int _meta({
    int tokenType = OptionalStandardTokenType.other,
    int fontStyle = FontStyle.none,
    int foreground = 1,
    int background = 2,
    bool balanced = false,
  }) => EncodedTokenAttributes.set(
    0,
    languageId: encodedLanguageId,
    tokenType: tokenType,
    fontStyle: fontStyle,
    foreground: foreground,
    background: background,
    containsBalancedBrackets_: balanced,
  );

  @override
  TokenizerState getInitialState() {
    if (throwInitial) throw StateError('initial boom');
    return const _ColorState(false);
  }

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    encodedLines.add(line);
    receivedStates.add(state);
    if (throwOn.contains(line)) throw StateError('encode boom: $line');
    final List<int> Function(int encodedLanguageId)? special =
        specialTokens[line];
    if (special != null) {
      return MonacoEncodedLineTokens(
        tokens: special(encodedLanguageId),
        endState: state,
      );
    }
    final _ColorState colorState = state as _ColorState;
    if (colorState.inComment || line.startsWith('/*')) {
      final bool stillOpen = !line.contains('*/');
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(
            tokenType: OptionalStandardTokenType.comment,
            fontStyle: FontStyle.italic,
            foreground: 9,
            background: 3,
            balanced: true,
          ),
        ],
        endState: _ColorState(stillOpen),
      );
    }
    if (line.isEmpty) {
      return MonacoEncodedLineTokens(
        tokens: const <int>[],
        endState: colorState,
      );
    }
    if (line == 'let x') {
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(fontStyle: FontStyle.bold, foreground: 5, background: 2),
          4,
          _meta(
            tokenType: OptionalStandardTokenType.string,
            fontStyle: FontStyle.underline,
            foreground: 6,
            background: 3,
          ),
        ],
        endState: colorState,
      );
    }
    if (line == 'abc') {
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(fontStyle: FontStyle.bold, foreground: 9, background: 1),
        ],
        endState: colorState,
      );
    }
    return MonacoEncodedLineTokens(
      tokens: <int>[0, _meta(foreground: 4, background: 2)],
      endState: colorState,
    );
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    if (!classic) return super.tokenize(line, state);
    classicLines.add(line);
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'keyword.$languageId'),
      ],
      endState: state,
    );
  }
}

/// Classic-only manual provider: wave141 colorizes it through the encoded
/// wrapper (`ClassicEncodedTokenizationSupport`), so its `keyword` scope
/// renders as the theme's keyword foreground (`mtk6` in `vs`).
class _ClassicColorProvider extends MonacoTokensProvider {
  _ClassicColorProvider(this.languageId);

  final String languageId;
  int calls = 0;

  @override
  TokenizerState getInitialState() => const _ColorState(false);

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    calls++;
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'keyword.$languageId'),
      ],
      endState: state,
    );
  }
}

MonacoSubscription _registerLanguage(Monaco monaco, String id) =>
    monaco.languages.register(MonacoLanguageMetadata(id: id));

/// Registers [id] with an encoded [provider] and returns the language's
/// encoded id (through the facade's codec).
int _bindEncoded(Monaco monaco, String id, _EncodedColorProvider provider) {
  _registerLanguage(monaco, id);
  monaco.languages.setTokensProvider(id, provider);
  return monaco.languages.getEncodedLanguageId(id);
}

void main() {
  late Monaco monaco;

  setUp(() => monaco = Monaco());
  tearDown(() {
    monaco.setColorMap(null);
    monaco.dispose();
  });

  group('Monaco.colorize on an encoded provider (upstream '
      'Colorizer._actualColorize)', () {
    const String lang = 'wave138enc';

    test('renders TokenMetadata.getClassNameFromMetadata classes: '
        'mtk<foreground> + mtki/mtkb/mtku/mtks; balanced bit does not change '
        'the class name', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      final int encodedId = _bindEncoded(monaco, lang, provider);

      // Upstream oracle: 'let x' -> [Other, bold, fg 5] at 0 and
      // [String, underline, fg 6] at 4. `convertToEndOffset` closes the first
      // token at 4 and the last at 5, so spans are 'let ' and 'x'.
      expect(
        monaco.colorize('let x', languageId: lang),
        '<span class="mtk5 mtkb">let </span>'
        '<span class="mtk6 mtku">x</span>',
      );
      // The metadata language slot is the facade's encoded id; the rendered
      // class never contains the language id.
      expect(encodedId, greaterThan(7));

      // A whole-line token: 'abc' -> [Other, bold, fg 9] -> `mtk9 mtkb`.
      expect(
        monaco.colorize('abc', languageId: lang),
        '<span class="mtk9 mtkb">abc</span>',
      );

      // Block comment token: comment/italic/fg 9/bg 3 (balanced bit set) ->
      // `mtk9 mtki` (balanced brackets do not affect the class name).
      expect(
        monaco.colorize('/*', languageId: lang),
        '<span class="mtk9 mtki">&#47;*</span>',
      );

      // Default whole-line token: Other, fg 4 -> `mtk4`.
      expect(
        monaco.colorize('plain', languageId: lang),
        '<span class="mtk4">plain</span>',
      );
    });

    test('carries tokenizer state between lines; provider sees the previous '
        'line\'s endState', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);

      expect(
        monaco.colorize('/*\nlet x', languageId: lang),
        '<span class="mtk9 mtki">&#47;*</span>\n'
        '<span class="mtk9 mtki">let x</span>',
      );
      // Without carried state 'let x' would render mtk5/mtk6; with the
      // in-comment state it is one comment token spanning [0,5).
      expect(provider.encodedLines, <String>['/*', 'let x']);
      expect((provider.receivedStates[1] as _ColorState).inComment, isTrue);

      // State closes again on the '*/' line.
      expect(
        monaco.colorize('/*\na\n*/\nlet x', languageId: lang),
        '<span class="mtk9 mtki">&#47;*</span>\n'
        '<span class="mtk9 mtki">a</span>\n'
        '<span class="mtk9 mtki">*&#47;</span>\n'
        '<span class="mtk5 mtkb">let </span>'
        '<span class="mtk6 mtku">x</span>',
      );
    });

    test('strips a leading BOM before tokenizing (upstream startsWithUTF8BOM); '
        'only one BOM and only when leading', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);

      expect(
        monaco.colorize('\uFEFFlet x', languageId: lang),
        monaco.colorize('let x', languageId: lang),
      );
      expect(
        monaco.colorize('\uFEFFlet x', languageId: lang),
        '<span class="mtk5 mtkb">let </span>'
        '<span class="mtk6 mtku">x</span>',
      );
      // A second leading BOM stays text; a BOM mid-line is not stripped. Both
      // no longer match the provider's exact 'let x' rule, so they get its
      // default whole-line `mtk4` token.
      expect(
        monaco.colorize('\uFEFF\uFEFFlet x', languageId: lang),
        '<span class="mtk4">\uFEFFlet x</span>',
      );
      expect(
        monaco.colorize('let\uFEFF x', languageId: lang),
        '<span class="mtk4">let\uFEFF x</span>',
      );
      // Only the one leading BOM of each call is removed; the second BOM and
      // the mid-line BOM reach the provider as text.
      expect(provider.encodedLines, <String>[
        'let x',
        'let x',
        'let x',
        '\uFEFFlet x',
        'let\uFEFF x',
      ]);
    });

    test('expands tabs at tabSize inside encoded spans and restarts the '
        'visible column at each line break', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);

      // Tab at column 0 with tabSize 4 -> four spaces inside the span.
      expect(
        monaco.colorize('\tplain', languageId: lang),
        '<span class="mtk4">    plain</span>',
      );
      expect(
        monaco.colorize('\tplain', languageId: lang, tabSize: 2),
        '<span class="mtk4">  plain</span>',
      );
      // A tab at visible column 3 expands to the next tab stop: 1 space for
      // tabSize 4 / 2 and 5 spaces for tabSize 8. 'let\tx' is the provider's
      // default whole-line `mtk4` token.
      expect(
        monaco.colorize('let\tx', languageId: lang),
        '<span class="mtk4">let x</span>',
      );
      expect(
        monaco.colorize('let\tx', languageId: lang, tabSize: 2),
        '<span class="mtk4">let x</span>',
      );
      expect(
        monaco.colorize('let\tx', languageId: lang, tabSize: 8),
        '<span class="mtk4">let     x</span>',
      );
      // Lines restart the visible column at 0.
      expect(
        monaco.colorize('plain\nplain', languageId: lang, tabSize: 2),
        '<span class="mtk4">plain</span>\n'
        '<span class="mtk4">plain</span>',
      );
      expect(
        monaco.colorize('\tplain\n\tplain', languageId: lang, tabSize: 4),
        '<span class="mtk4">    plain</span>\n'
        '<span class="mtk4">    plain</span>',
      );
    });

    test('escapes HTML in encoded spans and gaps; empty token list renders '
        'escaped plain text (port robustness)', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
        specialTokens: <String, List<int> Function(int)>{
          'empty': (int id) => const <int>[],
        },
      );
      _bindEncoded(monaco, lang, provider);

      expect(
        monaco.colorize('<a>&"plain', languageId: lang),
        '<span class="mtk4">&lt;a&gt;&amp;&quot;plain</span>',
      );
      // Empty provider token list: upstream logs a mismatch and renders no
      // span; the port keeps the line's text as escaped plain text.
      expect(monaco.colorize('empty', languageId: lang), 'empty');
      expect(
        monaco.colorize('<empty>', languageId: lang),
        '<span class="mtk4">&lt;empty&gt;</span>',
      );
    });

    test('zero-length leading token produces no span; the following token '
        'covers the line (upstream transformAndRemoveOverflowing skips '
        'endIndex <= 0)', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
        specialTokens: <String, List<int> Function(int)>{
          'zero': (int id) => <int>[
            // start 0, fg 1; start 0 again, fg 2 -> convertToEndOffset:
            // [0, fg1, 4, fg2]; token 0 is zero-length and must be skipped.
            0,
            EncodedTokenAttributes.set(
              0,
              languageId: id,
              tokenType: OptionalStandardTokenType.other,
              fontStyle: FontStyle.none,
              foreground: 1,
              background: 2,
            ),
            0,
            EncodedTokenAttributes.set(
              0,
              languageId: id,
              tokenType: OptionalStandardTokenType.string,
              fontStyle: FontStyle.bold,
              foreground: 2,
              background: 3,
            ),
          ],
        },
      );
      _bindEncoded(monaco, lang, provider);

      expect(
        monaco.colorize('zero', languageId: lang),
        '<span class="mtk2 mtkb">zero</span>',
      );
    });

    test('provider tokenizeEncoded throw propagates (upstream _actualColorize '
        'has no try/catch)', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
        throwOn: const <String>{'BOOM'},
      );
      _bindEncoded(monaco, lang, provider);

      expect(
        () => monaco.colorize('BOOM', languageId: lang),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'encode boom: BOOM',
          ),
        ),
      );
      // A throwing getInitialState also propagates from colorize.
      final _EncodedColorProvider badInitial = _EncodedColorProvider(
        monaco: monaco,
        languageId: '$lang-bad',
        throwInitial: true,
      );
      _bindEncoded(monaco, '$lang-bad', badInitial);
      expect(
        () => monaco.colorize('abc', languageId: '$lang-bad'),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'initial boom',
          ),
        ),
      );
    });

    test('line limit: an over-long line is not tokenized and becomes the '
        'nullTokenizeEncoded fallback (default metadata -> mtk1); the next '
        'line resumes from the state before the skipped line', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      final int encodedId = _bindEncoded(monaco, lang, provider);
      monaco.maxTokenizationLineLength = 4;

      // '/*' (2) tokenized -> in-comment; 'abcd' (4 == limit) skipped ->
      // null fallback with the carried state kept; 'x' (1) resumes in-comment.
      expect(
        monaco.colorize('/*\nabcd\nx', languageId: lang),
        '<span class="mtk9 mtki">&#47;*</span>\n'
        '<span class="mtk1">abcd</span>\n'
        '<span class="mtk9 mtki">x</span>',
      );
      expect(provider.encodedLines, <String>['/*', 'x']);

      // The fallback metadata word is `nullTokenizeEncoded(encodedId)`; the
      // encoded language slot survives convertToEndOffset.
      final EncodedTokenizationResult fallback = monaco.tokenizers
          .safeTokenizeEncodedLine(
            'abcd',
            languageId: lang,
            encodedLanguageId: encodedId,
          );
      expect(fallback.tokens, <int>[4, nullTokenizeEncodedMetadata(encodedId)]);
      final EncodedLineTokens lineTokens = EncodedLineTokens.fromEncodedResult(
        fallback,
        'abcd',
        monaco.languages.languageIdCodec,
      );
      expect(lineTokens.getLanguageId(0), lang);
      expect(lineTokens.getEndOffset(0), 4);
      expect(lineTokens.getForeground(0), 1);
      expect(lineTokens.getClassName(0), 'mtk1');
    });

    test(
      'classic supports colorize through the encoded wrapper (mtk<fg>); a '
      'hybrid encoded provider uses encoded colorize but classic tokenize',
      () {
        // Classic-only manual provider.
        const String classicLang = 'wave138classic';
        _registerLanguage(monaco, classicLang);
        final _ClassicColorProvider classic = _ClassicColorProvider(
          classicLang,
        );
        monaco.languages.setTokensProvider(classicLang, classic);
        // Wave140 added the classic `_toBinaryTokens` wrapper (upstream
        // `TokenizationSupportAdapter` implements both `tokenize` and
        // `tokenizeEncoded`); wave141 makes the colorizer use it for classic
        // supports too, exactly like upstream `Colorizer._actualColorize`
        // (`tokenizeEncoded` for every support). The provider's `keyword.*`
        // scope matches the `vs` keyword rule (foreground id 6): `mtk6`.
        expect(
          monaco.tokenizers.encodedSupportFor(classicLang),
          isA<ClassicEncodedTokenizationSupport>(),
        );
        expect(
          monaco.colorize('let x', languageId: classicLang),
          '<span class="mtk6">let x</span>',
        );
        expect(classic.calls, 1);

        // Hybrid: encoded provider that also implements the optional classic
        // `tokenize`.
        const String hybridLang = 'wave138hybrid';
        final _EncodedColorProvider hybrid = _EncodedColorProvider(
          monaco: monaco,
          languageId: hybridLang,
          classic: true,
        );
        _bindEncoded(monaco, hybridLang, hybrid);
        expect(monaco.tokenizers.encodedSupportFor(hybridLang), isNotNull);

        // Classic tokenize still goes through the optional classic override.
        expect(
          monaco.tokenize('let x', languageId: hybridLang).single.type,
          'keyword',
        );
        expect(hybrid.classicLines, <String>['let x']);

        // Colorize uses the encoded stream (upstream Colorizer calls
        // tokenizeEncoded), taking precedence over the classic override.
        expect(
          monaco.colorize('let x', languageId: hybridLang),
          '<span class="mtk5 mtkb">let </span>'
          '<span class="mtk6 mtku">x</span>',
        );
        expect(hybrid.encodedLines, <String>['let x']);
        expect(hybrid.classicLines, <String>['let x']);
      },
    );
  });

  group('Monaco.colorizeModelLine on an encoded provider', () {
    const String lang = 'wave138mod';

    test('carries state from line 1 through the safe encoded seam and renders '
        'only the requested line with metadata classes', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);
      final MonacoModel model = monaco.createModel(
        id: 'wave138-encoded-state.txt',
        text: '/*\nlet x\n*/',
        languageId: lang,
      );

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">*&#47;</span>',
      );
      // Tokenizing a single line without state would be mtk5/mtk6.
      expect(
        monaco.colorize('let x', languageId: lang),
        '<span class="mtk5 mtkb">let </span>'
        '<span class="mtk6 mtku">x</span>',
      );

      // Line clamping matches the classic path.
      expect(
        monaco.colorizeModelLine(model, 0),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 99),
        '<span class="mtk9 mtki">*&#47;</span>',
      );
    });

    test('forwards tabSize and escapes HTML', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);
      final MonacoModel model = monaco.createModel(
        id: 'wave138-encoded-tabs.txt',
        text: '\tplain\n<&>',
        languageId: lang,
      );

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk4">    plain</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 1, tabSize: 2),
        '<span class="mtk4">  plain</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk4">&lt;&amp;&gt;</span>',
      );
    });

    test('a throwing tokenizeEncoded line falls back to nullTokenizeEncoded '
        'and keeps the incoming state (safeTokenize); the next line resumes '
        'from that state', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
        throwOn: const <String>{'BOOM'},
      );
      _bindEncoded(monaco, lang, provider);

      // Line 1 '/*' enters the in-comment state; line 2 throws -> fallback
      // mtk1 and keeps the incoming in-comment state; line 3 'x' resumes
      // in-comment (comment token, not the default mtk4).
      final MonacoModel model = monaco.createModel(
        id: 'wave138-encoded-throw.txt',
        text: '/*\nBOOM\nx',
        languageId: lang,
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">BOOM</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">x</span>',
      );
      // The model token store (wave139) caches lines 1..2 from the first call:
      // the second call force-tokenizes only line 3, reusing the stored
      // state/fallback. Upstream `forceTokenization` does not re-run the
      // valid prefix either.
      expect(provider.encodedLines, <String>['/*', 'BOOM', 'x']);
    });

    test('a throwing getInitialState treats the encoded tokenizer as absent '
        'for every model line (upstream initializeTokenization), while '
        'colorize propagates the throw', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
        throwInitial: true,
      );
      _bindEncoded(monaco, lang, provider);
      final MonacoModel model = monaco.createModel(
        id: 'wave138-encoded-bad-init.txt',
        text: 'abc\nlet x',
        languageId: lang,
      );

      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk1">abc</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">let x</span>',
      );
      // The provider was never called: the tokenizer counts as absent.
      expect(provider.encodedLines, isEmpty);
      expect(
        () => monaco.colorize('abc', languageId: lang),
        throwsA(isA<StateError>()),
      );
    });

    test('line limit applies on the model path too; describes the skipped '
        'line with the null fallback and keeps the provider state carry', () {
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      _bindEncoded(monaco, lang, provider);
      monaco.maxTokenizationLineLength = 4;
      final MonacoModel model = monaco.createModel(
        id: 'wave138-encoded-limit.txt',
        text: '/*\nabcd\nx',
        languageId: lang,
      );

      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">abcd</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 3),
        '<span class="mtk9 mtki">x</span>',
      );
      // The model token store caches line 1 and the skipped line 2 from the
      // first call; the second call force-tokenizes only line 3. The
      // over-long 'abcd' never reached the provider.
      expect(provider.encodedLines, <String>['/*', 'x']);
    });

    test('classic model languages read the encoded colorizeModelLine store '
        'through the wrapper (mtk8 comment in vs)', () {
      final MonacoModel model = monaco.createModel(
        id: 'wave138-classic-state.js',
        text: '/* comment\nstill comment',
        languageId: 'javascript',
      );
      // `vs` comment foreground id is 7/8 (`#008000`); the oracle renders
      // `still comment` (carried comment state) as `mtk8`.
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk8">still comment</span>',
      );
      expect(model.tokenization.hasEncodedTokenStore, isTrue);
      expect(model.tokenization.hasAccurateTokensForLine(2), isTrue);
    });
  });

  group('encoded language-id metadata through the facade codec', () {
    test('provider metadata language slot decodes through '
        'monaco.languages.languageIdCodec; convertToEndOffset keeps the '
        'metadata words', () {
      const String lang = 'wave138codec';
      final _EncodedColorProvider provider = _EncodedColorProvider(
        monaco: monaco,
        languageId: lang,
      );
      final int encodedId = _bindEncoded(monaco, lang, provider);

      final EncodedTokenizationResult raw = monaco.tokenizers
          .tokenizeEncodedLine(
            'let x',
            languageId: lang,
            encodedLanguageId: encodedId,
          )!;
      expect(raw.tokens, hasLength(4));
      // Raw provider result stays start-offset based: starts 0 and 4.
      expect(raw.tokens[0], 0);
      expect(raw.tokens[2], 4);

      final EncodedLineTokens lineTokens = EncodedLineTokens.fromEncodedResult(
        raw,
        'let x',
        monaco.languages.languageIdCodec,
      );
      // End-offset layout: ends 4 and 5; metadata words unchanged.
      expect(lineTokens.getCount(), 2);
      expect(lineTokens.getStartOffset(0), 0);
      expect(lineTokens.getEndOffset(0), 4);
      expect(lineTokens.getStartOffset(1), 4);
      expect(lineTokens.getEndOffset(1), 5);
      expect(lineTokens.getMetadata(0), raw.tokens[1]);
      expect(lineTokens.getMetadata(1), raw.tokens[3]);
      expect(lineTokens.getLanguageId(0), lang);
      expect(lineTokens.getLanguageId(1), lang);
      expect(
        EncodedTokenAttributes.getLanguageId(lineTokens.getMetadata(0)),
        encodedId,
      );

      // Decoding through the facade codec maps the encoded id back to the
      // registered language and reserves no extra id per call.
      expect(monaco.languages.getEncodedLanguageId(lang), encodedId);
      expect(
        monaco.languages.languageIdCodec.decodeLanguageId(encodedId),
        lang,
      );
      expect(
        monaco.languages.languageIdCodec.decodeLanguageId(LanguageId.nullId),
        LanguageIdCodec.nullLanguageId,
      );
    });
  });
}
