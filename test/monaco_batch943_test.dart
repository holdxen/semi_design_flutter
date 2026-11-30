// batch943 — replay of tool/ts2dart/_batch943_truth.json, recorded from the
// real `standaloneLanguages.ts` `score`, token-provider guards,
// `_toClassicTokens` and `_toBinaryTokens`.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart'
    show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/language_selector.dart'
    show score;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/standalone/browser/standalone_languages.dart';
import 'package:semi_design_flutter/src/monaco/editor/standalone/common/standalone_theme.dart'
    show IStandaloneTheme, IStandaloneThemeServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/tokenization.dart'
    show ITokenThemeRule, TokenTheme;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch943_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _State {
  _State(this.id);

  final String id;

  @override
  bool operator ==(Object other) => other is _State && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 3;

  @override
  String decodeLanguageId(int languageId) => 'ts';
}

/// A provider whose theme match mirrors the truth harness mapping.
class _ThemedAdapter extends TokenizationSupportAdapter {
  _ThemedAdapter()
      : super(
          'ts',
          _NoopTokensProvider(),
          _FakeLanguageService(),
          _FakeThemeService(),
          themeMatch: (int languageId, String scopes) {
            if (scopes == 'same') return 100;
            if (scopes == 'other') return 200;
            return scopes.codeUnitAt(0);
          },
        );
}

class _NoopTokensProvider implements TokensProvider {
  @override
  IState getInitialState() => _State('init');

  @override
  ILineTokens tokenize(String line, IState state) =>
      ILineTokens(<IToken>[IToken(0, 'a')], state);
}

class _FakeLanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeThemeService implements IStandaloneThemeServiceType {
  @override
  IStandaloneTheme getColorTheme() => _FakeTheme();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Only `.tokenTheme` is read (dynamically) by `toBinaryTokens`; the truth
/// harness's `themeMatch` hook short-circuits `match`, so noSuchMethod
/// covers the rest of the `IColorTheme` surface.
class _FakeTheme implements IStandaloneTheme {
  @override
  TokenTheme get tokenTheme =>
      TokenTheme.createFromRawTokenTheme(<ITokenThemeRule>[], <String>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch943 standaloneLanguages (truth replay)', () {
    test('score matches truth', () {
      final Map<String, (Object?, String, bool)> cases =
          <String, (Object?, String, bool)>{
        'exact-language': ('typescript', 'typescript', true),
        'wildcard-language': ('*', 'typescript', true),
        'language-mismatch': ('javascript', 'typescript', true),
        'filter-language+scheme': (
          <String, Object?>{'language': 'typescript', 'scheme': 'file'},
          'typescript',
          true,
        ),
        'filter-wildcards': (
          <String, Object?>{'language': '*', 'scheme': '*'},
          'typescript',
          true,
        ),
        'unsynced-denied': ('typescript', 'typescript', false),
        'unsynced-all-models': (
          <String, Object?>{'language': 'typescript', 'hasAccessToAllModels': true},
          'typescript',
          false,
        ),
        'selector-array-max': (
          <Object?>['javascript', '*'],
          'typescript',
          true,
        ),
      };

      for (final Object? raw in truth['score']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (Object?, String, bool) entry = cases[name]!;
        expect(
          score(entry.$1, URI.parse('file:///a.ts'), entry.$2, entry.$3, null, null),
          c['value'],
          reason: name,
        );
      }
    });

    test('token provider guards match truth', () {
      final Map<String, Object> providers = <String, Object>{
        'both': _BothTokensProvider(),
        'encodedOnly': _EncodedOnlyTokensProvider(),
        'monarchLike': <String, Object?>{'tokenizer': <String, Object?>{}},
      };
      for (final Object? raw in truth['guards']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(isATokensProvider(providers[name]!), c['atProvider'],
            reason: '$name.atProvider');
        expect(isEncodedTokensProvider(providers[name]!), c['encoded'],
            reason: '$name.encoded');
      }
    });

    test('_toClassicTokens matches truth', () {
      final Map<String, List<IToken>> cases = <String, List<IToken>>{
        'monotonic': <IToken>[const IToken(0, 'a'), const IToken(3, 'b')],
        'first-forced-zero': <IToken>[const IToken(4, 'a'), const IToken(8, 'b')],
        'decreasing-clamped': <IToken>[
          const IToken(0, 'a'),
          const IToken(5, 'b'),
          const IToken(2, 'c'),
        ],
        'empty': <IToken>[],
      };
      final Map<String, String> languages = <String, String>{
        'monotonic': 'ts',
        'first-forced-zero': 'js',
        'decreasing-clamped': 'ts',
        'empty': 'plain',
      };

      for (final Object? raw in truth['classic']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final List<int> actual = TokenizationSupportAdapter.toClassicTokens(
                cases[name]!, languages[name]!)
            .map((t) => t.offset)
            .toList();
        expect(actual, (c['result']! as List<Object?>).cast<int>(),
            reason: name);
      }
    });

    test('_toBinaryTokens matches truth', () {
      final Map<String, List<IToken>> cases = <String, List<IToken>>{
        'dedupe-same-metadata': <IToken>[
          const IToken(0, 'same'),
          const IToken(2, 'same'),
          const IToken(4, 'other'),
        ],
        'clamp-decreasing-start': <IToken>[
          const IToken(0, 'a'),
          const IToken(5, 'b'),
          const IToken(2, 'c'),
        ],
        'first-forced-zero': <IToken>[const IToken(7, 'a')],
        'all-same-metadata': <IToken>[const IToken(0, 'same'), const IToken(1, 'same')],
      };

      final _ThemedAdapter adapter = _ThemedAdapter();
      for (final Object? raw in truth['binary']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Uint32List actual =
            adapter.toBinaryTokens(_Codec(), cases[name]!);
        expect(actual.toList(), (c['tokens']! as List<Object?>).cast<int>(),
            reason: name);
      }
    });

    test('facade exposes the source API surface', () {
      final Map<String, Object?> api = createMonacoLanguagesAPI();
      // Exact key set of `createMonacoLanguagesAPI()` in the TS source
      // (6 core + 31 provider methods + 18 enums + 3 classes = 58).
      final List<String> expected = <String>[
        'register', 'getLanguages', 'onLanguage', 'onLanguageEncountered',
        'getEncodedLanguageId', 'score', 'setLanguageConfiguration',
        'setColorMap', 'registerTokensProviderFactory', 'setTokensProvider',
        'setMonarchTokensProvider', 'registerReferenceProvider',
        'registerRenameProvider', 'registerNewSymbolNameProvider',
        'registerCompletionItemProvider', 'registerSignatureHelpProvider',
        'registerHoverProvider', 'registerDocumentSymbolProvider',
        'registerDocumentHighlightProvider',
        'registerLinkedEditingRangeProvider', 'registerDefinitionProvider',
        'registerImplementationProvider', 'registerTypeDefinitionProvider',
        'registerCodeLensProvider', 'registerCodeActionProvider',
        'registerDocumentFormattingEditProvider',
        'registerDocumentRangeFormattingEditProvider',
        'registerOnTypeFormattingEditProvider', 'registerLinkProvider',
        'registerColorProvider', 'registerFoldingRangeProvider',
        'registerDeclarationProvider', 'registerSelectionRangeProvider',
        'registerDocumentSemanticTokensProvider',
        'registerDocumentRangeSemanticTokensProvider',
        'registerInlineCompletionsProvider', 'registerInlayHintsProvider',
        'DocumentHighlightKind', 'CompletionItemKind', 'CompletionItemTag',
        'CompletionItemInsertTextRule', 'SymbolKind', 'SymbolTag',
        'IndentAction', 'CompletionTriggerKind', 'SignatureHelpTriggerKind',
        'InlayHintKind', 'InlineCompletionTriggerKind',
        'CodeActionTriggerType', 'NewSymbolNameTag',
        'NewSymbolNameTriggerKind', 'PartialAcceptTriggerKind',
        'HoverVerbosityAction', 'InlineCompletionEndOfLifeReasonKind',
        'InlineCompletionHintStyle', 'FoldingRangeKind',
        'SelectedSuggestionInfo', 'EditDeltaInfo',
      ];
      expect(api.keys.toSet(), expected.toSet());
      expect(api.keys.length, 58);
      expect(api.containsKey('register'), isTrue);
      expect(api.containsKey('registerCompletionItemProvider'), isTrue);
      expect(api.containsKey('FoldingRangeKind'), isTrue);
    });
  });
}

class _BothTokensProvider implements TokensProvider {
  @override
  IState getInitialState() => _State('init');

  @override
  ILineTokens tokenize(String line, IState state) =>
      ILineTokens(<IToken>[], state);
}

class _EncodedOnlyTokensProvider implements EncodedTokensProvider {
  @override
  IState getInitialState() => _State('init');

  @override
  IEncodedLineTokens tokenizeEncoded(String line, IState state) =>
      IEncodedLineTokens(Uint32List(0), state);

  @override
  ILineTokens? tokenize(String line, IState state) => null;
}
