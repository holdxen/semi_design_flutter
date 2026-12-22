// Upstream-derived tests for `SyncRegistry.grammarForLanguage`: the
// `LanguageIdCodec` → TextMate encoded metadata language slot end-to-end path
// (wave133, MON-CORE-01).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/workbench/services/textMate/common/TMGrammarFactory.ts:114-150`
//     — `createGrammar(languageId, encodedLanguageId)` passes
//     `encodedLanguageId` to `loadGrammarWithConfiguration(scopeName,
//     encodedLanguageId, { embeddedLanguages, ... })`.
//   * `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:300-301`
//     — `encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)`
//     before `createGrammar`; `:153-166` — `_validateGrammarDefinition`
//     converts `embeddedLanguages` `{scope: language}` to
//     `{scope: languageIdCodec.encodeLanguageId(language)}` and skips targets
//     that are not registered languages.
//   * vscode-textmate 9.4.0 `src/grammar/basicScopesAttributeProvider.ts`
//     (port: `textmate/basic_scopes_attribute_provider.dart`) — a scope's
//     metadata gets the embedded language id from that map; `grammar.ts`'s
//     initial metadata uses `initialLanguage`; `EncodedTokenAttributes.set`
//     leaves the slot unchanged when the language id is 0, so an unmatched
//     scope keeps the host language.
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12,39-59` — the 8-bit
//     slot at bits 0..7 (`getLanguageId(metadata)`).
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64` — codec
//     seeds/mapping: null=0, plaintext=1, unknown/empty=0, allocation is
//     first-come and append-only.
//
// The inline grammar's scopes deliberately cover: host tokens, a registered
// embedded language target, an unregistered embedded target that upstream's
// validation drops (so the host language stays in the slot), and a token type
// (`comment.line`) that must survive alongside the language id.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show LanguageIdCodec, Monaco, MonacoLanguageMetadata, MonacoSubscription;
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

RawGrammar _hostGrammar() => <String, Object?>{
  'name': 'language-id-host',
  'scopeName': 'source.host',
  'patterns': <Object?>[
    <String, Object?>{'match': 'css', 'name': 'meta.embedded.css'},
    <String, Object?>{'match': 'js', 'name': 'meta.embedded.js'},
    <String, Object?>{'match': 'other', 'name': 'meta.embedded.unknown'},
    <String, Object?>{'match': 'comment', 'name': 'comment.line'},
    <String, Object?>{'match': 'string', 'name': 'string.quoted'},
  ],
};

SyncRegistry _registry() {
  final Theme theme = Theme.createFromRawTheme(<String, Object?>{
    'settings': <Object?>[
      <String, Object?>{
        'settings': <String, Object?>{
          'foreground': '#000000',
          'background': '#ffffff',
        },
      },
    ],
  });
  final SyncRegistry registry = SyncRegistry(
    theme,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(_hostGrammar());
  return registry;
}

/// One `[startIndex, languageId]` entry per binary token (`[start, metadata]`).
Map<int, int> _languageIdsByStart(List<int> tokens) {
  expect(tokens.length.isEven, isTrue, reason: 'tokens are flat pairs');
  final Map<int, int> out = <int, int>{};
  for (int i = 0; i < tokens.length; i += 2) {
    out[tokens[i]] = EncodedTokenAttributes.getLanguageId(tokens[i + 1]);
  }
  return out;
}

void main() {
  group('grammarForLanguage seeds the language slot from LanguageIdCodec', () {
    test('builtin ids: host = html(7), embedded css(6)/javascript(4), unknown keeps host', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final LanguageIdCodec codec = monaco.languages.languageIdCodec;
      final SyncRegistry registry = _registry();

      final Grammar? grammar = registry.grammarForLanguage(
        scopeName: 'source.host',
        languageId: 'html',
        encodeLanguageId: codec.encodeLanguageId,
        isRegisteredLanguageId: monaco.languages.isRegisteredLanguageId,
        embeddedLanguages: <String, String>{
          'meta.embedded.css': 'css',
          'meta.embedded.js': 'javascript',
          // Not a registered language: upstream's `_validateGrammarDefinition`
          // drops this entry instead of encoding it as 0.
          'meta.embedded.unknown': 'not-a-language',
        },
      );
      expect(grammar, isNotNull);
      expect(grammar!.initialLanguageId, codec.encodeLanguageId('html'));
      expect(grammar.initialLanguageId, 7);

      // Offsets: `css` 0..3, `js` 4..6, `other` 7..12, `comment` 13..20.
      // The unregistered `other` scope stays on the host language/type, so its
      // metadata equals the plain-text run around it and vscode-textmate's
      // `LineTokens` merges it into the token starting at offset 6.
      final ITokenizeLineResult2 result = grammar.tokenizeLine2(
        'css js other comment',
        null,
      );
      final Map<int, int> languageIds = _languageIdsByStart(result.tokens);

      expect(languageIds[0], codec.encodeLanguageId('css'));
      expect(languageIds[0], 6);
      expect(codec.decodeLanguageId(languageIds[0]!), 'css');

      expect(languageIds[4], codec.encodeLanguageId('javascript'));
      expect(languageIds[4], 4);
      expect(codec.decodeLanguageId(languageIds[4]!), 'javascript');

      // The unregistered embedded target is dropped, so the scope is
      // unmatched and `set(languageId: 0)` leaves the host language in place.
      expect(languageIds[6], codec.encodeLanguageId('html'));
      expect(languageIds[6], 7);
      expect(codec.decodeLanguageId(languageIds[6]!), 'html');

      // Plain host text / comment tokens keep the host language id too.
      expect(languageIds[13], codec.encodeLanguageId('html'));
      expect(languageIds[13], 7);

      // The language id sits beside the standard token type in the same word:
      // `comment.line` is Comment(1) and still html(7).
      final int commentMetadata = result.tokens[result.tokens.indexOf(13) + 1];
      expect(
        EncodedTokenAttributes.getLanguageId(commentMetadata),
        codec.encodeLanguageId('html'),
      );
      expect(
        EncodedTokenAttributes.getTokenType(commentMetadata),
        StandardTokenType.comment,
      );

      // Binary merging compares the whole metadata word, so a token whose
      // language differs can never merge with its neighbour. The line's
      // token starts are the grammar's own boundaries.
      expect(languageIds.keys.toList(), containsAll(<int>[0, 4, 6, 13]));
    });

    test('dynamic registrations: 8 and 9 feed the host and embedded slots', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<MonacoSubscription> subscriptions = <MonacoSubscription>[
        monaco.languages.register(
          const MonacoLanguageMetadata(id: 'host-lang'),
        ),
        monaco.languages.register(const MonacoLanguageMetadata(id: 'css-lang')),
      ];
      addTearDown(() {
        for (final MonacoSubscription subscription in subscriptions) {
          subscription.dispose();
        }
      });

      final LanguageIdCodec codec = monaco.languages.languageIdCodec;
      expect(monaco.languages.getEncodedLanguageId('host-lang'), 8);
      expect(monaco.languages.getEncodedLanguageId('css-lang'), 9);
      expect(codec.decodeLanguageId(8), 'host-lang');
      expect(codec.decodeLanguageId(9), 'css-lang');

      final SyncRegistry registry = _registry();
      final Grammar grammar = registry.grammarForLanguage(
        scopeName: 'source.host',
        languageId: 'host-lang',
        encodeLanguageId: codec.encodeLanguageId,
        isRegisteredLanguageId: monaco.languages.isRegisteredLanguageId,
        embeddedLanguages: <String, String>{'meta.embedded.css': 'css-lang'},
      )!;
      expect(grammar.initialLanguageId, 8);
      expect(grammar.initialLanguageId, codec.encodeLanguageId('host-lang'));

      final Map<int, int> languageIds = _languageIdsByStart(
        grammar.tokenizeLine2('css other', null).tokens,
      );
      expect(languageIds[0], 9);
      expect(codec.decodeLanguageId(languageIds[0]!), 'css-lang');
      // `css` is 0..3; the space at 3 and the unmatched `other` scope from 4
      // keep the host language and merge into one token starting at 3.
      expect(languageIds[3], 8);
      expect(codec.decodeLanguageId(languageIds[3]!), 'host-lang');

      // The registry caches by scope name (vscode-textmate `SyncRegistry`):
      // calling it again hands back the same compiled grammar.
      expect(
        identical(
          registry.grammarForLanguage(
            scopeName: 'source.host',
            languageId: 'host-lang',
            encodeLanguageId: codec.encodeLanguageId,
          ),
          grammar,
        ),
        isTrue,
      );
    });

    test('unknown or empty language ids encode to LanguageId.Null (0), never plaintext', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      codec.register('css');

      for (final String unknown in <String>['missing', '', 'text/css']) {
        final Grammar grammar = _registry().grammarForLanguage(
          scopeName: 'source.host',
          languageId: unknown,
          encodeLanguageId: codec.encodeLanguageId,
          embeddedLanguages: <String, String>{'meta.embedded.css': 'css'},
        )!;
        expect(grammar.initialLanguageId, LanguageId.nullId);
        final Map<int, int> languageIds = _languageIdsByStart(
          grammar.tokenizeLine2('css comment', null).tokens,
        );
        // The embedded, registered target still gets its codec id (2)...
        expect(languageIds[0], 2);
        // ...while the host tokens carry `LanguageId.Null` (0), not
        // `LanguageId.PlainText` (1).
        expect(languageIds[4], LanguageId.nullId);
        expect(languageIds[4], isNot(LanguageId.plainText));
        expect(
          codec.decodeLanguageId(languageIds[4]!),
          LanguageIdCodec.nullLanguageId,
        );
      }
    });

    test('without a registration filter an unregistered embedded target encodes to 0 and keeps the host id', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      codec.register('host');
      codec.register('css');

      final Grammar grammar = _registry().grammarForLanguage(
        scopeName: 'source.host',
        languageId: 'host',
        encodeLanguageId: codec.encodeLanguageId,
        // No `isRegisteredLanguageId`: the unknown target is encoded as 0
        // instead of being dropped. `set(languageId: 0)` leaves the existing
        // slot, so the scope keeps the host language id.
        embeddedLanguages: <String, String>{
          'meta.embedded.css': 'css',
          'meta.embedded.unknown': 'not-registered',
        },
      )!;
      final Map<int, int> languageIds = _languageIdsByStart(
        grammar.tokenizeLine2('css other', null).tokens,
      );
      expect(languageIds[0], 3);
      expect(languageIds[3], 2);
    });

    test('plaintext keeps the upstream hard-coded initial language when encoded through the codec', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final LanguageIdCodec codec = monaco.languages.languageIdCodec;

      final Grammar byLanguage = _registry().grammarForLanguage(
        scopeName: 'source.host',
        languageId: 'plaintext',
        encodeLanguageId: codec.encodeLanguageId,
      )!;
      final Grammar byId = _registry().grammarForScopeName(
        'source.host',
        LanguageId.plainText,
      )!;

      final List<int> viaCodec = byLanguage
          .tokenizeLine2('comment', null)
          .tokens;
      final List<int> viaHardCoded = byId.tokenizeLine2('comment', null).tokens;
      // The codec path produces exactly what the old hard-coded id 1 did.
      expect(viaCodec, viaHardCoded);
      expect(byLanguage.initialLanguageId, LanguageId.plainText);
      expect(byId.initialLanguageId, LanguageId.plainText);
      expect(
        EncodedTokenAttributes.getLanguageId(viaCodec[1]),
        LanguageId.plainText,
      );
    });

    test('an unknown scope still returns null (no grammar to compile)', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      expect(
        _registry().grammarForLanguage(
          scopeName: 'source.missing',
          languageId: 'html',
          encodeLanguageId: codec.encodeLanguageId,
        ),
        isNull,
      );
    });
  });
}
