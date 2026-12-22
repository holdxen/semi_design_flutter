// Wave135 / MON-CORE-01 residual: `MonacoTheme.textMateTheme` forwards the
// TextMate language-id configuration to `TextMateCodeTheme.fromGrammar`.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:
//     300-301` — `encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)`
//     before `grammarFactory.createGrammar(languageId, encodedLanguageId)`.
//     The theme factory is the one-call seam (theme + grammar) that used to
//     compile the grammar without a language id, so every token fell back to
//     plaintext/1.
//   * `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:
//     153-166` — `_validateGrammarDefinition` encodes the grammar's
//     `embeddedLanguages` `{scope: language}` map through the same codec and
//     drops targets where `isRegisteredLanguageId` is false.
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64` — the
//     `LanguageIdCodec` ids: `javascript=4`, `css=6`, `html=7`, dynamic ids
//     from `8`, unknown/empty → `0`.
//   * `src/vs/editor/common/encodedTokenAttributes.ts` — the 8-bit language
//     slot read back with `EncodedTokenAttributes.getLanguageId(metadata)`.
//   * `src/vs/workbench/services/textMate/common/TMGrammarFactory.ts:114-146` —
//     `createGrammar` loads the grammar with the encoded language id and the
//     embedded language map.
//
// The factory still follows the global theme (`followGlobalTheme: true`), and
// `_applyMonacoTheme` recompiles through the same language-id configuration,
// so switching the theme keeps the grammar's encoded language slot.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show Monaco, MonacoLanguageMetadata, MonacoSubscription;
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

/// A small grammar with a host scope, two embedded scopes (`css`, `js`), a
/// comment and a keyword, so both the host language slot and the encoded
/// embedded-language map can be observed through `tokenizeLine2`.
const String _grammarJson = r'''
{
  "scopeName": "source.host",
  "patterns": [
    {"include": "#embedded"},
    {"include": "#comment"},
    {"include": "#keyword"}
  ],
  "repository": {
    "embedded": {
      "patterns": [
        {"match": "css", "name": "meta.embedded.css"},
        {"match": "js", "name": "meta.embedded.js"}
      ]
    },
    "comment": {"match": "comment", "name": "comment.line"},
    "keyword": {"match": "kw", "name": "keyword.control"}
  }
}
''';

RawGrammar _grammar() => parseRawGrammar(
  _grammarJson,
  'monaco-builtin-themes-textmate-factory-test.json',
);

/// The language id stored in the metadata of the first token of [line].
///
/// `tokenizeLine2` returns flat `[startOffset, metadata, ...]` pairs; for the
/// single-word lines used below the first pair starts at offset 0.
int _languageIdAt(Grammar grammar, String line) {
  final List<int> tokens = grammar.tokenizeLine2(line, null).tokens;
  expect(tokens.length.isEven, isTrue, reason: 'tokens are flat pairs');
  expect(tokens.length, greaterThanOrEqualTo(2));
  expect(tokens.first, 0, reason: 'the first token starts at offset 0');
  return EncodedTokenAttributes.getLanguageId(tokens[1]);
}

Map<int, int> _languageIdsByStart(List<int> tokens) {
  expect(tokens.length.isEven, isTrue, reason: 'tokens are flat pairs');
  final Map<int, int> out = <int, int>{};
  for (int i = 0; i < tokens.length; i += 2) {
    out[tokens[i]] = EncodedTokenAttributes.getLanguageId(tokens[i + 1]);
  }
  return out;
}

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  group('MonacoTheme.textMateTheme language-id wiring', () {
    test('omitted languageId keeps the legacy plaintext (1) slot', () {
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(_grammar());
      addTearDown(theme.dispose);

      // Old positional/named calls (`textMateTheme(rawGrammar, scopeName: ...,
      // onigLib: ...)`) still compile and keep the old plaintext/1 behaviour.
      expect(theme.languageId, 'plaintext');
      expect(theme.encodedLanguageId, 1);
      expect(theme.grammar.initialLanguageId, 1);
      expect(theme.highlighter.grammar.initialLanguageId, 1);
      expect(theme.embeddedLanguages, isEmpty);
      expect(theme.isRegisteredLanguageId, isNull);

      final List<int> tokens = theme.grammar
          .tokenizeLine2('comment kw', null)
          .tokens;
      final Map<int, int> languageIds = _languageIdsByStart(tokens);
      expect(languageIds.values.toSet(), <int>{1});
      expect(languageIds[0], 1);
      expect(languageIds[8], 1);
      expect(
        EncodedTokenAttributes.getTokenType(tokens[1]),
        StandardTokenType.comment,
      );
      // Theme colours still resolve through `MonacoThemes.vs.tokenTheme`
      // (`keyword` = #0000FF, `comment` = #008000).
      expect(
        theme.highlighter
            .spansForText('kw comment')
            .single
            .map((SyntaxSpan s) => s.foreground),
        <int>[0xFF0000FF, 0xFF000000, 0xFF008000],
      );
    });

    test('omitted encodeLanguageId defaults to the shared Monaco codec', () {
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
        _grammar(),
        languageId: 'javascript',
      );
      addTearDown(theme.dispose);

      // `Monaco.instance.languages.getEncodedLanguageId` is the default codec
      // `TextMateCodeTheme.fromGrammar` falls back to; the factory's default
      // exposes that same table.
      expect(Monaco.instance.languages.getEncodedLanguageId('javascript'), 4);
      expect(theme.encodeLanguageId('javascript'), 4);
      expect(theme.encodeLanguageId('css'), 6);
      expect(theme.languageId, 'javascript');
      expect(theme.encodedLanguageId, 4);
      expect(theme.grammar.initialLanguageId, 4);
      expect(theme.highlighter.grammar.initialLanguageId, 4);

      // Every token of the line carries javascript(4) while token types survive.
      final List<int> tokens = theme.grammar
          .tokenizeLine2('comment kw', null)
          .tokens;
      final Map<int, int> languageIds = _languageIdsByStart(tokens);
      expect(languageIds.values.toSet(), <int>{4});
      expect(languageIds[0], 4);
      expect(languageIds[8], 4);
      expect(
        EncodedTokenAttributes.getTokenType(tokens[1]),
        StandardTokenType.comment,
      );
      // Colours still come from the theme's token rules.
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF0000FF,
      );
    });

    test('embeddedLanguages defaults through the shared codec (html host, css/js embedded)', () {
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
        _grammar(),
        languageId: 'html',
        embeddedLanguages: const <String, String>{
          'meta.embedded.css': 'css',
          'meta.embedded.js': 'javascript',
        },
      );
      addTearDown(theme.dispose);

      expect(theme.languageId, 'html');
      expect(theme.encodedLanguageId, 7);
      expect(theme.embeddedLanguages, const <String, String>{
        'meta.embedded.css': 'css',
        'meta.embedded.js': 'javascript',
      });
      expect(theme.isRegisteredLanguageId, isNull);

      // css scope → 6, js scope → 4, host tokens → 7.
      expect(_languageIdAt(theme.grammar, 'css'), 6);
      expect(_languageIdAt(theme.grammar, 'js'), 4);
      expect(_languageIdAt(theme.grammar, 'kw'), 7);
      expect(_languageIdAt(theme.grammar, 'comment'), 7);

      final List<int> tokens = theme.grammar
          .tokenizeLine2('css js kw comment', null)
          .tokens;
      final Map<int, int> languageIds = _languageIdsByStart(tokens);
      expect(languageIds[0], 6);
      expect(languageIds[4], 4);
      expect(languageIds.values.toSet(), <int>{6, 4, 7});
    });

    test('explicit codec: dynamic host + registered embedded ids, unregistered embedded filtered out', () {
      final Monaco monaco = Monaco();
      final List<MonacoSubscription> subscriptions = <MonacoSubscription>[
        monaco.languages.register(MonacoLanguageMetadata(id: 'host-lang')),
        monaco.languages.register(MonacoLanguageMetadata(id: 'embed-lang')),
      ];
      addTearDown(() {
        for (final MonacoSubscription subscription in subscriptions) {
          subscription.dispose();
        }
        monaco.dispose();
      });
      expect(monaco.languages.getEncodedLanguageId('host-lang'), 8);
      expect(monaco.languages.getEncodedLanguageId('embed-lang'), 9);

      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
        _grammar(),
        languageId: 'host-lang',
        encodeLanguageId: monaco.languages.getEncodedLanguageId,
        embeddedLanguages: const <String, String>{
          'meta.embedded.css': 'embed-lang',
          // Not registered on this facade: upstream `_validateGrammarDefinition`
          // drops it before `loadGrammarWithConfiguration`.
          'meta.embedded.js': 'not-a-language',
        },
        isRegisteredLanguageId: monaco.languages.isRegisteredLanguageId,
      );
      addTearDown(theme.dispose);

      expect(theme.languageId, 'host-lang');
      expect(theme.encodedLanguageId, 8);
      expect(theme.grammar.initialLanguageId, 8);
      expect(theme.highlighter.grammar.initialLanguageId, 8);
      expect(theme.encodeLanguageId('host-lang'), 8);
      expect(theme.encodeLanguageId('embed-lang'), 9);
      // `monaco.languages.isRegisteredLanguageId` is a function, so wrap it in
      // `equals` (a bare function second argument would be read as a matcher).
      expect(
        theme.isRegisteredLanguageId,
        equals(monaco.languages.isRegisteredLanguageId),
      );
      expect(theme.isRegisteredLanguageId!('embed-lang'), isTrue);
      expect(theme.isRegisteredLanguageId!('not-a-language'), isFalse);

      // css → embed-lang(9); the filtered js target leaves the host slot (8).
      expect(_languageIdAt(theme.grammar, 'css'), 9);
      expect(_languageIdAt(theme.grammar, 'js'), 8);
      expect(_languageIdAt(theme.grammar, 'kw'), 8);
      expect(_languageIdAt(theme.grammar, 'comment'), 8);

      // Token type and theme colours are untouched by the language wiring.
      final List<int> commentTokens = theme.grammar
          .tokenizeLine2('comment', null)
          .tokens;
      expect(
        EncodedTokenAttributes.getTokenType(commentTokens[1]),
        StandardTokenType.comment,
      );
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF0000FF,
      );
    });

    test('embedded map without a registration filter encodes unknown targets to 0 (host kept)', () {
      final Monaco monaco = Monaco();
      final List<MonacoSubscription> subscriptions = <MonacoSubscription>[
        monaco.languages.register(MonacoLanguageMetadata(id: 'host-lang')),
        monaco.languages.register(MonacoLanguageMetadata(id: 'embed-lang')),
      ];
      addTearDown(() {
        for (final MonacoSubscription subscription in subscriptions) {
          subscription.dispose();
        }
        monaco.dispose();
      });

      final TextMateCodeTheme theme = MonacoThemes.vsDark.textMateTheme(
        _grammar(),
        languageId: 'host-lang',
        encodeLanguageId: monaco.languages.languageIdCodec.encodeLanguageId,
        embeddedLanguages: const <String, String>{
          'meta.embedded.css': 'embed-lang',
          'meta.embedded.js': 'unknown-embedded',
        },
      );
      addTearDown(theme.dispose);

      expect(theme.languageId, 'host-lang');
      expect(theme.encodedLanguageId, 8);
      expect(theme.isRegisteredLanguageId, isNull);
      expect(theme.encodeLanguageId('unknown-embedded'), 0);

      // Registered target → 9; unknown target encodes to 0, which leaves the
      // host language id 8 in place rather than replacing it.
      expect(_languageIdAt(theme.grammar, 'css'), 9);
      expect(_languageIdAt(theme.grammar, 'js'), 8);
      expect(_languageIdAt(theme.grammar, 'kw'), 8);
      // Built-in dark theme colours are still applied (vs-dark keyword
      // #569CD6).
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF569CD6,
      );
    });

    test('unknown / empty languageId encodes to LanguageId.Null (0), never plaintext', () {
      for (final String unknown in <String>['missing-language', '']) {
        final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
          _grammar(),
          languageId: unknown,
        );
        addTearDown(theme.dispose);

        expect(theme.languageId, unknown);
        expect(theme.encodedLanguageId, LanguageId.nullId);
        expect(theme.encodedLanguageId, 0);
        expect(theme.encodedLanguageId, isNot(LanguageId.plainText));
        expect(theme.grammar.initialLanguageId, 0);
        expect(_languageIdAt(theme.grammar, 'kw'), 0);
        expect(_languageIdAt(theme.grammar, 'comment'), 0);
      }
    });

    test('legacy named scopeName/onigLib arguments remain compatible', () {
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
        _grammar(),
        scopeName: 'source.host',
        onigLib: const OnigurumaDartOnigLib(),
        languageId: 'css',
      );
      addTearDown(theme.dispose);

      expect(theme.scopeName, 'source.host');
      expect(theme.onigLib, isA<OnigurumaDartOnigLib>());
      expect(theme.languageId, 'css');
      expect(theme.encodedLanguageId, 6);
      expect(_languageIdAt(theme.grammar, 'kw'), 6);
    });

    test('global theme switch keeps the factory language id and rethemes colours', () {
      final TextMateCodeTheme theme = MonacoThemes.vs.textMateTheme(
        _grammar(),
        languageId: 'javascript',
      );
      addTearDown(theme.dispose);

      expect(MonacoThemes.currentTheme.id, 'vs');
      expect(theme.encodedLanguageId, 4);
      expect(theme.highlighter.grammar.initialLanguageId, 4);
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF0000FF,
      );
      final int beforeRevision = theme.highlighter.themeRevision;

      MonacoThemes.setTheme('vs-dark');
      expect(MonacoThemes.currentTheme.id, 'vs-dark');

      // The recompiled grammar keeps javascript(4); the old
      // `grammarForScopeName(scope, 1)` path would have reset it to plaintext.
      expect(theme.languageId, 'javascript');
      expect(theme.encodedLanguageId, 4);
      expect(theme.grammar.initialLanguageId, 4);
      expect(theme.highlighter.grammar.initialLanguageId, 4);
      expect(_languageIdAt(theme.grammar, 'kw'), 4);
      expect(_languageIdAt(theme.grammar, 'comment'), 4);
      expect(theme.highlighter.themeRevision, greaterThan(beforeRevision));
      // vs keyword #0000FF → vs-dark keyword #569CD6: a real retheme, and the
      // chrome palette switched with it.
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF569CD6,
      );
      expect(theme.semiTheme, MonacoThemes.vsDark.semiTheme);

      MonacoThemes.setTheme('vs');
      expect(theme.encodedLanguageId, 4);
      expect(
        theme.highlighter.spansForText('kw').single.single.foreground,
        0xFF0000FF,
      );
    });
  });
}
