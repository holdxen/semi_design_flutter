// Upstream-derived tests for encoded language ids in the TextMate editor
// pipeline (`TextMateCodeTheme` + `SyntaxHighlighter`, wave134 / MON-CORE-01).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:
//     300-301` — `encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)`
//     before `grammarFactory.createGrammar(languageId, encodedLanguageId)`;
//     `:153-166` — the grammar's `embeddedLanguages` `{scope: language}` map is
//     encoded through the same codec, skipping unregistered targets.
//   * `src/vs/workbench/services/textMate/browser/tokenizationSupport/
//     tokenizationSupportWithLineLimit.ts:36-43` — `tokenizeEncoded` returns
//     `nullTokenizeEncoded(this._encodedLanguageId, state)` for a line at or
//     above `maxTokenizationLineLength`: one `Other` token at offset 0 with
//     metadata `0x02008000 | encodedLanguageId` and the incoming state kept.
//   * `src/vs/editor/common/languages/nullTokenize.ts:29-41` — the packed
//     metadata word just described.
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64` —
//     `LanguageIdCodec`: `0` null, `1` plaintext, built-ins in registration
//     order `json=2, jsonc=3, javascript=4, typescript=5, css=6, html=7`,
//     dynamic ids from `8`, unknown/empty encode to `0`.
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12,39-63` — the 8-bit
//     language slot read with `getLanguageId(metadata)`.
//
// Port notes pinned below:
//   * `TextMateCodeTheme` defaults to `languageId = 'plaintext'` and the shared
//     `Monaco.instance` registry's codec, so a theme built without either
//     argument still compiles with `initialLanguage = 1`: the old hard-coded
//     `grammarForScopeName(scope, 1)` behaviour is preserved exactly.
//   * The old fallback `const <int>[0, 0]` wrote no language id; a line at or
//     above the limit now carries the grammar's encoded id (`0` for an
//     unknown language, `1` for plaintext, `6` for css, dynamic ids included)
//     in exactly one token, `<int>[0, nullTokenizeEncodedMetadata(id)]`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show LanguageIdCodec, Monaco, MonacoLanguageMetadata, MonacoSubscription;
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

/// A small grammar covering a host token, two embedded scopes and the token
/// types whose bits must survive beside the language slot.
const String _grammarJson = r'''
{
  "scopeName": "source.host",
  "patterns": [
    {"include": "#embedded"},
    {"include": "#blockComment"},
    {"include": "#comment"},
    {"include": "#string"},
    {"include": "#keyword"}
  ],
  "repository": {
    "embedded": {
      "patterns": [
        {"match": "css", "name": "meta.embedded.css"},
        {"match": "js", "name": "meta.embedded.js"}
      ]
    },
    "blockComment": {
      "name": "comment.block.host",
      "begin": "/\\*",
      "end": "\\*/"
    },
    "comment": {"match": "comment", "name": "comment.line"},
    "string": {"match": "str", "name": "string.quoted"},
    "keyword": {"match": "kw", "name": "keyword.control"}
  }
}
''';

const int _defaultFg = 0xFF111111;
const int _commentFg = 0xFF3366AA;
const int _stringFg = 0xFF22AA33;
const int _keywordFg = 0xFFAA2222;

/// Default `#111111`, comment `#3366aa`, keyword `#aa2222`, string `#22aa33`.
RawTheme _rawTheme() => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#111111',
        'background': '#ffffff',
      },
    },
    <String, Object?>{
      'scope': 'comment',
      'settings': <String, Object?>{'foreground': '#3366aa'},
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#aa2222'},
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': '#22aa33'},
    },
  ],
};

RawGrammar _grammar() =>
    parseRawGrammar(_grammarJson, 'textmate-code-theme-language-id-test.json');

TextMateCodeTheme _theme({
  String? languageId,
  LanguageIdEncoder? encodeLanguageId,
  Map<String, String> embeddedLanguages = const <String, String>{},
  bool Function(String languageId)? isRegisteredLanguageId,
  bool followGlobalTheme = false,
}) => TextMateCodeTheme.fromGrammar(
  rawGrammar: _grammar(),
  rawTheme: _rawTheme(),
  languageId: languageId ?? LanguageIdCodec.plaintextLanguageId,
  encodeLanguageId: encodeLanguageId,
  embeddedLanguages: embeddedLanguages,
  isRegisteredLanguageId: isRegisteredLanguageId,
  followGlobalTheme: followGlobalTheme,
);

/// `{startOffset: languageId}` for one `[start, metadata, ...]` token stream.
Map<int, int> _languageIdsByStart(List<int> tokens) {
  expect(tokens.length.isEven, isTrue, reason: 'tokens are flat pairs');
  final Map<int, int> out = <int, int>{};
  for (int i = 0; i < tokens.length; i += 2) {
    out[tokens[i]] = EncodedTokenAttributes.getLanguageId(tokens[i + 1]);
  }
  return out;
}

/// Default-colour metadata without a language id: `0x02008000`.
const int _defaultMetadata = 0x02008000;

/// Registers languages on a private `Monaco` facade; returns their codec.
({Monaco monaco, LanguageIdCodec codec, List<MonacoSubscription> subscriptions})
_privateMonaco(List<String> languages) {
  final Monaco monaco = Monaco();
  final List<MonacoSubscription> subscriptions = <MonacoSubscription>[];
  for (final String language in languages) {
    subscriptions.add(
      monaco.languages.register(MonacoLanguageMetadata(id: language)),
    );
  }
  return (
    monaco: monaco,
    codec: monaco.languages.languageIdCodec,
    subscriptions: subscriptions,
  );
}

void _disposePrivateMonaco(
  ({
    Monaco monaco,
    LanguageIdCodec codec,
    List<MonacoSubscription> subscriptions,
  })
  m,
) {
  for (final MonacoSubscription subscription in m.subscriptions) {
    subscription.dispose();
  }
  m.monaco.dispose();
}

void main() {
  group('TextMateCodeTheme seeds the grammar language slot from the codec', () {
    test('omitted languageId + codec keep the old plaintext (1) behavior', () {
      final TextMateCodeTheme theme = _theme();
      addTearDown(theme.dispose);

      // The old `grammarForScopeName(scope, 1)` behaviour, now through
      // `grammarForLanguage` with the default `plaintext` language.
      expect(theme.languageId, 'plaintext');
      expect(theme.languageId, LanguageIdCodec.plaintextLanguageId);
      expect(theme.encodedLanguageId, LanguageId.plainText);
      expect(theme.encodedLanguageId, 1);
      expect(theme.grammar.initialLanguageId, 1);
      expect(theme.highlighter.grammar.initialLanguageId, 1);

      final List<int> tokens = theme.grammar
          .tokenizeLine2('comment', null)
          .tokens;
      expect(EncodedTokenAttributes.getLanguageId(tokens[1]), 1);
      expect(
        EncodedTokenAttributes.getTokenType(tokens[1]),
        StandardTokenType.comment,
      );
      // Colours still resolve through the theme.
      expect(
        theme.highlighter.spansForText('comment').single.single.foreground,
        _commentFg,
      );
    });

    test('builtin javascript = 4 through the default shared codec', () {
      // No explicit encoder: the shared `Monaco.instance` registry's codec is
      // the default, the same table `monaco.languages.getEncodedLanguageId`
      // exposes.
      expect(Monaco.instance.languages.getEncodedLanguageId('javascript'), 4);
      final TextMateCodeTheme theme = _theme(languageId: 'javascript');
      addTearDown(theme.dispose);

      expect(theme.languageId, 'javascript');
      expect(theme.encodedLanguageId, 4);
      expect(theme.grammar.initialLanguageId, 4);
      expect(theme.highlighter.grammar.initialLanguageId, 4);

      // Every token of the line carries the host language slot, including the
      // different token types; the token type bits are untouched.
      final List<int> tokens = theme.grammar
          .tokenizeLine2('comment kw str', null)
          .tokens;
      final Map<int, int> languageIds = _languageIdsByStart(tokens);
      expect(languageIds.values.toSet(), <int>{4});
      // `comment` 0..6, `kw` 8..9, `str` 11..13.
      expect(languageIds[0], 4);
      expect(languageIds[8], 4);
      expect(languageIds[11], 4);
      expect(
        EncodedTokenAttributes.getTokenType(tokens[1]),
        StandardTokenType.comment,
      );
      expect(
        EncodedTokenAttributes.getTokenType(tokens[3]),
        StandardTokenType.other,
      );
      // Spaces keep the default foreground, so they remain separate spans
      // between the coloured runs.
      expect(
        theme.highlighter
            .spansForText('comment kw str')
            .single
            .map((SyntaxSpan s) => s.foreground),
        <int>[_commentFg, _defaultFg, _keywordFg, _defaultFg, _stringFg],
      );
    });

    test('explicit codec: dynamic host + registered embedded ids, unregistered embedded dropped', () {
      final m = _privateMonaco(<String>['host-lang', 'embed-lang']);
      addTearDown(() => _disposePrivateMonaco(m));
      final LanguageIdCodec codec = m.codec;
      expect(codec.encodeLanguageId('host-lang'), 8);
      expect(codec.encodeLanguageId('embed-lang'), 9);

      final TextMateCodeTheme theme = _theme(
        languageId: 'host-lang',
        encodeLanguageId: codec.encodeLanguageId,
        embeddedLanguages: <String, String>{
          'meta.embedded.css': 'embed-lang',
          // Not registered: upstream `_validateGrammarDefinition` drops it.
          'meta.embedded.js': 'not-a-language',
        },
        isRegisteredLanguageId: m.monaco.languages.isRegisteredLanguageId,
      );
      addTearDown(theme.dispose);

      expect(theme.encodedLanguageId, 8);
      expect(theme.grammar.initialLanguageId, 8);
      expect(theme.embeddedLanguages, <String, String>{
        'meta.embedded.css': 'embed-lang',
        'meta.embedded.js': 'not-a-language',
      });
      expect(theme.isRegisteredLanguageId, isNotNull);
      expect(theme.isRegisteredLanguageId!('embed-lang'), isTrue);
      expect(theme.isRegisteredLanguageId!('not-a-language'), isFalse);

      // `css` 0..3 → embed-lang(9); `js` 4..6 is dropped so the unmatched
      // scope keeps the host slot 8 and merges with the host-coloured space at
      // 3; `comment` 7..14 starts a new (comment-typed) token, host 8.
      final List<int> tokens = theme.grammar
          .tokenizeLine2('css js comment', null)
          .tokens;
      final Map<int, int> languageIds = _languageIdsByStart(tokens);
      expect(languageIds[0], 9);
      expect(codec.decodeLanguageId(languageIds[0]!), 'embed-lang');
      expect(languageIds[3], 8);
      expect(languageIds[4], isNull);
      expect(codec.decodeLanguageId(languageIds[3]!), 'host-lang');
      expect(languageIds[7], 8);
    });

    test('embedded map is encoded through the same codec (no filter: unknown target → 0 keeps host)', () {
      final m = _privateMonaco(<String>['host-lang', 'embed-lang']);
      addTearDown(() => _disposePrivateMonaco(m));
      final LanguageIdCodec codec = m.codec;

      final TextMateCodeTheme theme = _theme(
        languageId: 'host-lang',
        encodeLanguageId: codec.encodeLanguageId,
        embeddedLanguages: <String, String>{
          'meta.embedded.css': 'embed-lang',
          'meta.embedded.js': 'unknown-embedded',
        },
      );
      addTearDown(theme.dispose);

      final Map<int, int> languageIds = _languageIdsByStart(
        theme.grammar.tokenizeLine2('css js', null).tokens,
      );
      expect(languageIds[0], 9);
      // The unregistered embedded target encodes to 0, which leaves the host
      // id in place; it therefore merges with the host-coloured space at 3.
      expect(languageIds[3], 8);
      expect(languageIds[4], isNull);
    });

    test('unknown / empty language ids encode to LanguageId.Null (0), never plaintext', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      codec.register('css');

      for (final String unknown in <String>['missing', '', 'text/css']) {
        final TextMateCodeTheme theme = _theme(
          languageId: unknown,
          encodeLanguageId: codec.encodeLanguageId,
          embeddedLanguages: <String, String>{'meta.embedded.css': 'css'},
        );
        addTearDown(theme.dispose);

        expect(theme.languageId, unknown);
        expect(theme.encodedLanguageId, LanguageId.nullId);
        expect(theme.encodedLanguageId, isNot(LanguageId.plainText));
        expect(theme.grammar.initialLanguageId, 0);

        final Map<int, int> languageIds = _languageIdsByStart(
          theme.grammar.tokenizeLine2('css comment', null).tokens,
        );
        // The registered embedded target still gets its codec id (2)...
        expect(languageIds[0], codec.encodeLanguageId('css'));
        expect(languageIds[0], 2);
        // ...while the host tokens carry 0, not plaintext 1.
        expect(languageIds[4], LanguageId.nullId);
        expect(languageIds[4], isNot(LanguageId.plainText));
        expect(
          codec.decodeLanguageId(languageIds[4]!),
          LanguageIdCodec.nullLanguageId,
        );
      }
    });

    test('fromJson forwards languageId + codec + embedded map', () {
      final m = _privateMonaco(<String>['host-lang', 'embed-lang']);
      addTearDown(() => _disposePrivateMonaco(m));
      final TextMateCodeTheme theme = TextMateCodeTheme.fromJson(
        grammarJson: _grammarJson,
        themeJson: '{"settings":[{"settings":{"foreground":"#111111","background":"#ffffff"}}]}',
        languageId: 'host-lang',
        encodeLanguageId: m.codec.encodeLanguageId,
        embeddedLanguages: <String, String>{'meta.embedded.css': 'embed-lang'},
      );
      addTearDown(theme.dispose);
      expect(theme.encodedLanguageId, 8);
      final Map<int, int> languageIds = _languageIdsByStart(
        theme.grammar.tokenizeLine2('css', null).tokens,
      );
      expect(languageIds[0], 9);
    });
  });

  group('language switch', () {
    test('setter recompiles the grammar, invalidates spans, keeps the colour map and notifies', () {
      final m = _privateMonaco(<String>['lang-a', 'lang-b', 'embed-a']);
      addTearDown(() => _disposePrivateMonaco(m));
      final LanguageIdCodec codec = m.codec;
      expect(codec.encodeLanguageId('lang-a'), 8);
      expect(codec.encodeLanguageId('lang-b'), 9);
      expect(codec.encodeLanguageId('embed-a'), 10);

      final TextMateCodeTheme theme = _theme(
        languageId: 'lang-a',
        encodeLanguageId: codec.encodeLanguageId,
        embeddedLanguages: <String, String>{'meta.embedded.css': 'embed-a'},
        isRegisteredLanguageId: m.monaco.languages.isRegisteredLanguageId,
      );
      addTearDown(theme.dispose);
      final highlighter = theme.highlighter;
      int notifications = 0;
      void onTheme() => notifications++;
      theme.addListener(onTheme);
      addTearDown(() => theme.removeListener(onTheme));

      // Warm the per-document cache under lang-a.
      List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'kw css',
        totalLines: 1,
      );
      expect(spans.map((SyntaxSpan s) => s.foreground), <int>[
        _keywordFg,
        _defaultFg,
      ]);
      final int revisionBefore = highlighter.themeRevision;
      final List<String?> colorMapBefore = List<String?>.of(theme.colorMap);

      theme.languageId = 'lang-b';
      expect(notifications, 1);
      expect(theme.languageId, 'lang-b');
      expect(theme.encodedLanguageId, 9);
      expect(highlighter.grammar.initialLanguageId, 9);
      // `retheme` dropped the cached spans and bumped the revision.
      expect(highlighter.themeRevision, greaterThan(revisionBefore));
      expect(highlighter.hasLine(1), isFalse);
      expect(theme.colorMap, colorMapBefore);

      final Map<int, int> switched = _languageIdsByStart(
        highlighter.grammar.tokenizeLine2('css kw', null).tokens,
      );
      // Embedded map survives the switch: css → embed-a(10); host kw → 9.
      expect(switched[0], 10);
      expect(switched[4], 9);
      // The cache re-tokenizes with the new grammar; colours are unchanged.
      spans = highlighter.spansFor(1, (_) => 'kw css', totalLines: 1);
      expect(spans.map((SyntaxSpan s) => s.foreground), <int>[
        _keywordFg,
        _defaultFg,
      ]);
      expect(highlighter.hasLine(1), isTrue);

      // Same id is a no-op (no recompile, no notification).
      theme.languageId = 'lang-b';
      expect(notifications, 1);

      // Unknown language via `setLanguage` → 0, not plaintext.
      expect(theme.setLanguage(languageId: 'missing'), isTrue);
      expect(notifications, 2);
      expect(theme.encodedLanguageId, 0);
      expect(
        _languageIdsByStart(
          highlighter.grammar.tokenizeLine2('kw', null).tokens,
        )[0],
        0,
      );

      // `setLanguage` can replace the embedded map too.
      expect(
        theme.setLanguage(
          languageId: 'lang-a',
          embeddedLanguages: <String, String>{'meta.embedded.css': 'lang-b'},
        ),
        isTrue,
      );
      expect(theme.encodedLanguageId, 8);
      final Map<int, int> embeddedSwitched = _languageIdsByStart(
        highlighter.grammar.tokenizeLine2('css kw', null).tokens,
      );
      expect(embeddedSwitched[0], 9);
      expect(embeddedSwitched[4], 8);
    });

    test('replacing the encoder recompiles for the current language', () {
      final m = _privateMonaco(<String>['late-lang']);
      addTearDown(() => _disposePrivateMonaco(m));
      expect(m.codec.encodeLanguageId('late-lang'), 8);

      // The default shared codec does not know this private-facade language.
      final TextMateCodeTheme theme = _theme(languageId: 'late-lang');
      addTearDown(theme.dispose);
      expect(theme.encodedLanguageId, 0);

      theme.encodeLanguageId = m.codec.encodeLanguageId;
      expect(theme.encodedLanguageId, 8);
      expect(theme.grammar.initialLanguageId, 8);
      expect(
        EncodedTokenAttributes.getLanguageId(
          theme.grammar.tokenizeLine2('comment', null).tokens[1],
        ),
        8,
      );
    });

    test('a global theme switch keeps the encoded language id', () {
      final TextMateCodeTheme theme = _theme(
        languageId: 'javascript',
        followGlobalTheme: true,
      );
      addTearDown(() {
        MonacoThemes.setTheme('vs');
        theme.dispose();
      });
      expect(theme.encodedLanguageId, 4);
      expect(MonacoThemes.currentTheme.id, 'vs');

      final int beforeRevision = theme.highlighter.themeRevision;
      final List<int> before = theme.grammar
          .tokenizeLine2('comment', null)
          .tokens;

      MonacoThemes.setTheme('vs-dark');
      expect(MonacoThemes.currentTheme.id, 'vs-dark');
      // `_applyMonacoTheme` recompiles through `grammarForLanguage` with the
      // same language id/encoder; the old `grammarForScopeName(scope, 1)`
      // would have reset the slot to plaintext.
      expect(theme.languageId, 'javascript');
      expect(theme.encodedLanguageId, 4);
      expect(theme.highlighter.grammar.initialLanguageId, 4);
      expect(theme.highlighter.themeRevision, greaterThan(beforeRevision));
      final List<int> after = theme.grammar
          .tokenizeLine2('comment', null)
          .tokens;
      expect(EncodedTokenAttributes.getLanguageId(after[1]), 4);
      expect(
        EncodedTokenAttributes.getLanguageId(before[1]),
        EncodedTokenAttributes.getLanguageId(after[1]),
      );
      // The theme's colour table really switched (the vs keyword blue differs
      // from vs-dark's), so this was a retheme, not a no-op.
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        isNot(_keywordFg),
      );
    });
  });

  group('SyntaxHighlighter over-long-line encoded fallback', () {
    test('2048 threshold: the skipped line carries the grammar language id (javascript=4)', () {
      final TextMateCodeTheme theme = _theme(languageId: 'javascript');
      addTearDown(theme.dispose);
      final highlighter = theme.highlighter;
      highlighter.maxTokenizationLineLength = 2048;
      expect(highlighter.grammar.initialLanguageId, 4);

      // 2047 < 2048: tokenized by the grammar, not the fallback. The string
      // scope runs to the end of the line, so every token carries id 4.
      final List<int> underLimit = highlighter
          .tokenizeLineEncoded('str${'a' * 2044}', null)
          .tokens;
      expect(_languageIdsByStart(underLimit).values.toSet(), <int>{4});
      expect(underLimit.length, greaterThan(2));

      // 2048 >= 2048: `nullTokenizeEncoded(4, state)` — one token at offset 0,
      // metadata `0x02008000 | 4`, default colours, `Other`, no font style.
      final encoded = highlighter.tokenizeLineEncoded('a' * 2048, null);
      expect(encoded.tokens, <int>[0, _defaultMetadata | 4]);
      expect(encoded.tokens, hasLength(2));
      expect(EncodedTokenAttributes.getLanguageId(encoded.tokens[1]), 4);
      expect(
        EncodedTokenAttributes.getTokenType(encoded.tokens[1]),
        StandardTokenType.other,
      );
      expect(
        EncodedTokenAttributes.getFontStyle(encoded.tokens[1]),
        FontStyle.none,
      );
      expect(EncodedTokenAttributes.getForeground(encoded.tokens[1]), 1);
      expect(EncodedTokenAttributes.getBackground(encoded.tokens[1]), 2);
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(encoded.tokens[1]),
        isFalse,
      );
      expect(encoded.endState, isA<StateStackImpl>());

      // The rendered fallback still becomes one default-foreground span.
      final List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'a' * 2048,
        totalLines: 1,
      );
      expect(
        spans.map((SyntaxSpan s) => (s.start, s.end, s.foreground)),
        <(int, int, int)>[(0, 2048, _defaultFg)],
      );
    });

    test(
      'dynamic (8) and unknown (0) ids: fallback metadata is 0x02008000 | id',
      () {
        final m = _privateMonaco(<String>['host-lang']);
        addTearDown(() => _disposePrivateMonaco(m));
        expect(m.codec.encodeLanguageId('host-lang'), 8);

        TextMateCodeTheme dynamicTheme = _theme(
          languageId: 'host-lang',
          encodeLanguageId: m.codec.encodeLanguageId,
        );
        addTearDown(dynamicTheme.dispose);
        dynamicTheme.highlighter.maxTokenizationLineLength = 2048;
        final encodedDynamic = dynamicTheme.highlighter.tokenizeLineEncoded(
          'a' * 2048,
          null,
        );
        expect(encodedDynamic.tokens, <int>[0, _defaultMetadata | 8]);
        expect(
          EncodedTokenAttributes.getLanguageId(encodedDynamic.tokens[1]),
          8,
        );

        TextMateCodeTheme unknownTheme = _theme(
          languageId: 'missing',
          encodeLanguageId: m.codec.encodeLanguageId,
        );
        addTearDown(unknownTheme.dispose);
        unknownTheme.highlighter.maxTokenizationLineLength = 2048;
        final encodedUnknown = unknownTheme.highlighter.tokenizeLineEncoded(
          'a' * 2048,
          null,
        );
        expect(encodedUnknown.tokens, <int>[0, _defaultMetadata]);
        expect(
          EncodedTokenAttributes.getLanguageId(encodedUnknown.tokens[1]),
          LanguageId.nullId,
        );
        expect(
          EncodedTokenAttributes.getLanguageId(encodedUnknown.tokens[1]),
          isNot(LanguageId.plainText),
        );
      },
    );

    test('a skipped line keeps the incoming state while its id follows a language switch', () {
      final TextMateCodeTheme theme = _theme(languageId: 'javascript');
      addTearDown(theme.dispose);
      final highlighter = theme.highlighter;
      highlighter.maxTokenizationLineLength = 2048;

      // Open a block comment on line 1, then skip an over-long line. Upstream
      // returns the incoming state unchanged, so line 3 is still in the block
      // comment — the fallback tokens plus state, not a reset.
      final first = highlighter.tokenizeLineEncoded('/* open', null);
      expect(first.tokens, isNotEmpty);
      final skipped = highlighter.tokenizeLineEncoded(
        'a' * 2048,
        first.endState,
      );
      expect(skipped.tokens, <int>[0, _defaultMetadata | 4]);
      expect(identical(skipped.endState, first.endState), isTrue);

      // Through the document cache: line 2 is skipped, line 3 is a comment.
      final List<SyntaxSpan> line2 = highlighter.spansFor(
        2,
        (line) => <String>['/* open', 'a' * 2048, 'close */'][line - 1],
        totalLines: 3,
      );
      expect(
        line2.map((SyntaxSpan s) => (s.start, s.end, s.foreground)),
        <(int, int, int)>[(0, 2048, _defaultFg)],
      );
      final List<SyntaxSpan> line3 = highlighter.spansFor(
        3,
        (line) => <String>['/* open', 'a' * 2048, 'close */'][line - 1],
        totalLines: 3,
      );
      expect(line3.single.foreground, _commentFg);

      // Switching language recompiles the grammar; the cached over-long line
      // is re-tokenized and now carries css(6), not the stale javascript(4).
      theme.languageId = 'css';
      expect(theme.encodedLanguageId, 6);
      expect(highlighter.hasLine(2), isFalse);
      final List<SyntaxSpan> line2After = highlighter.spansFor(
        2,
        (line) => <String>['/* open', 'a' * 2048, 'close */'][line - 1],
        totalLines: 3,
      );
      expect(
        line2After.map((SyntaxSpan s) => (s.start, s.end, s.foreground)),
        <(int, int, int)>[(0, 2048, _defaultFg)],
      );
      expect(highlighter.tokenizeLineEncoded('a' * 2048, null).tokens, <int>[
        0,
        _defaultMetadata | 6,
      ]);
    });

    test('spansForText uses the same fallback (one default span, language id in metadata)', () {
      final TextMateCodeTheme theme = _theme(languageId: 'css');
      addTearDown(theme.dispose);
      final highlighter = theme.highlighter;
      highlighter.maxTokenizationLineLength = 2048;
      expect(theme.encodedLanguageId, 6);

      final List<List<SyntaxSpan>> lines = highlighter.spansForText(
        'kw\n${'a' * 2048}\nstr',
      );
      expect(lines, hasLength(3));
      expect(
        lines[1].map((SyntaxSpan s) => (s.start, s.end, s.foreground)),
        <(int, int, int)>[(0, 2048, _defaultFg)],
      );
      expect(lines[2].single.foreground, _stringFg);
      // `spansForText` has no cache to expose metadata; the same helper's
      // encoded result is asserted directly.
      expect(highlighter.tokenizeLineEncoded('a' * 2048, null).tokens, <int>[
        0,
        _defaultMetadata | 6,
      ]);
    });
  });

  group('Monaco / highlighter factory seam', () {
    test('MonacoTheme.textMateTheme defaults to the legacy plaintext id (1)', () {
      // Wave135 wired `languageId`/codec/embeddedLanguages through
      // `MonacoTheme.textMateTheme` (monaco_builtin_themes.dart); with no
      // language arguments its default still matches the old
      // `grammarForScopeName(scope, 1)` behaviour instead of regressing.
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(_grammar());
      addTearDown(theme.dispose);
      expect(theme.languageId, 'plaintext');
      expect(theme.encodedLanguageId, 1);
      final List<int> tokens = theme.grammar.tokenizeLine2('kw', null).tokens;
      expect(EncodedTokenAttributes.getLanguageId(tokens[1]), 1);
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        isNot(_defaultFg),
      );
    });

    test('the in-scope seam: build with a MonacoTheme token theme + languageId/encoder', () {
      final TextMateCodeTheme theme = TextMateCodeTheme.fromGrammar(
        rawGrammar: _grammar(),
        rawTheme: MonacoThemes.vs.tokenTheme,
        languageId: 'javascript',
        encodeLanguageId: Monaco.instance.languages.getEncodedLanguageId,
      );
      addTearDown(theme.dispose);
      expect(theme.encodedLanguageId, 4);
      expect(
        EncodedTokenAttributes.getLanguageId(
          theme.grammar.tokenizeLine2('kw', null).tokens[1],
        ),
        4,
      );
      // Colour ids resolve against the MonacoTheme's token table.
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        isNot(_defaultFg),
      );
    });
  });
}
