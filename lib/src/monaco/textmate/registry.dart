// Port of vscode-textmate `src/registry.ts` @faa1ee7b (v9.4.0).
//
// Owns the grammars and the theme for one editor instance. It is the object that
// answers the three questions a `Grammar` asks while compiling:
//
//   `lookup(scopeName)`       → the raw grammar for an `include: source.js`
//   `injections(scopeName)`   → which extra grammars target this scope
//   `themeMatch(scopePath)`   → what style a scope path resolves to
//
// Grammars are compiled lazily and cached: `grammarForScopeName` is the only way a
// `Grammar` comes into existence, and asking twice returns the same instance — which
// matters because a `Grammar` is stateful in its rule-id allocation, and two
// instances would assign different ids to the same rules.

import 'grammar.dart';
import 'language_id_configuration.dart';
import 'line_tokens.dart' show BalancedBracketSelectors;
import 'onig_lib.dart';
import 'raw_grammar.dart';
import 'theme.dart';

/// 1:1: `SyncRegistry`.
///
/// "Sync" in the name: the TS class itself is synchronous, and only
/// `grammarForScopeName` awaits the onig library promise. The port takes an already
/// resolved [IOnigLib], so nothing here is async.
class SyncRegistry
    implements
        IGrammarRepository,
        IThemeProvider,
        GrammarRepositoryAndThemeProvider {
  SyncRegistry(Theme theme, this._onigLib) : _theme = theme;

  final Map<String, Grammar> _grammars = <String, Grammar>{};
  final Map<String, RawGrammar> _rawGrammars = <String, RawGrammar>{};
  final Map<String, List<String>> _injectionGrammars =
      <String, List<String>>{};
  late Theme _theme;
  final IOnigLib _onigLib;

  void dispose() {
    for (final Grammar grammar in _grammars.values) {
      grammar.dispose();
    }
  }

  /// 1:1: `setTheme`.
  ///
  /// Changing the theme invalidates every previously returned rule stack, because a
  /// stack carries resolved token metadata. Callers must re-tokenize from scratch.
  void setTheme(Theme theme) => _theme = theme;

  /// 1:1: `getColorMap`.
  List<String?> getColorMap() => _theme.getColorMap();

  /// 1:1: `addGrammar` — registers a raw grammar and, optionally, the scope names
  /// whose injection grammars target it.
  void addGrammar(RawGrammar grammar, [List<String>? injectionScopeNames]) {
    _rawGrammars[rawScopeName(grammar)] = grammar;
    if (injectionScopeNames != null) {
      _injectionGrammars[rawScopeName(grammar)] = injectionScopeNames;
    }
  }

  /// 1:1: `lookup`.
  @override
  RawGrammar? lookup(String scopeName) => _rawGrammars[scopeName];

  /// 1:1: `injections`.
  @override
  List<String> injections(String targetScope) =>
      _injectionGrammars[targetScope] ?? const <String>[];

  /// 1:1: `getDefaults`.
  @override
  ThemeStyleAttributes getDefaults() => _theme.getDefaults();

  /// 1:1: `themeMatch`.
  @override
  ThemeStyleAttributes? themeMatch(ScopeStack scopePath) =>
      _theme.match(scopePath);

  /// 1:1: `grammarForScopeName` — compiles on first use and caches.
  ///
  /// Returns null when the scope was never registered, which callers treat as
  /// "show the text unstyled" rather than an error.
  Grammar? grammarForScopeName(
    String scopeName,
    int initialLanguage, {
    Map<String, int>? embeddedLanguages,
    Map<String, int>? tokenTypes,
    BalancedBracketSelectors? balancedBracketSelectors,
  }) {
    final Grammar? existing = _grammars[scopeName];
    if (existing != null) return existing;

    final RawGrammar? rawGrammar = _rawGrammars[scopeName];
    if (rawGrammar == null) return null;

    final Grammar grammar = createGrammar(
      scopeName: scopeName,
      grammar: rawGrammar,
      initialLanguage: initialLanguage,
      embeddedLanguages: embeddedLanguages,
      tokenTypes: tokenTypes,
      balancedBracketSelectors: balancedBracketSelectors,
      grammarRepository: this,
      onigLib: _onigLib,
    );
    _grammars[scopeName] = grammar;
    return grammar;
  }

  /// 1:1: upstream `TMGrammarFactory.createGrammar(languageId, encodedLanguageId)`
  /// (`workbench/services/textMate/common/TMGrammarFactory.ts:114-150`), as
  /// driven by `TextMateTokenizationFeature._createTokenizationSupport`
  /// (`workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:300-301`):
  /// compiles the grammar with its metadata language slot seeded from the
  /// standalone language-id table instead of a hard-coded
  /// `LanguageId.PlainText` (`1`).
  ///
  /// [encodeLanguageId] is `LanguageIdCodec.encodeLanguageId` (or its
  /// tear-off): the host tokens get `encodeLanguageId(languageId)`, so an
  /// unknown or empty language id becomes `0` (`LanguageId.Null`), never a
  /// plaintext fallback. [embeddedLanguages] is the grammar contribution's
  /// `{scopeName: languageId}` map; every target language is encoded through
  /// the same table and, for a matching scope, `BasicScopeAttributesProvider`
  /// writes that id into the token metadata's 8-bit language slot — so
  /// `LineTokens` binary metadata reports the embedded language's id for the
  /// scope (`EncodedTokenAttributes.getLanguageId(metadata)`). Pass
  /// [isRegisteredLanguageId] (`monaco.languages.isRegisteredLanguageId`) to
  /// reproduce upstream `_validateGrammarDefinition`'s filtering of
  /// unregistered embedded targets
  /// (`textMateTokenizationFeatureImpl.ts:153-166`).
  ///
  /// Like [grammarForScopeName], a grammar already compiled for [scopeName] is
  /// returned as-is: vscode-textmate's `SyncRegistry` caches by scope name and
  /// the first load's initial language wins. Callers that need a different
  /// initial language need a fresh registry (the port's `TextMateCodeTheme`
  /// builds one per theme).
  Grammar? grammarForLanguage({
    required String scopeName,
    required String languageId,
    required LanguageIdEncoder encodeLanguageId,
    Map<String, String> embeddedLanguages = const <String, String>{},
    bool Function(String languageId)? isRegisteredLanguageId,
    Map<String, int>? tokenTypes,
    BalancedBracketSelectors? balancedBracketSelectors,
  }) {
    return grammarForScopeName(
      scopeName,
      encodeLanguageId(languageId),
      embeddedLanguages: encodeTextMateEmbeddedLanguages(
        embeddedLanguages,
        encodeLanguageId: encodeLanguageId,
        isRegisteredLanguageId: isRegisteredLanguageId ?? (_) => true,
      ),
      tokenTypes: tokenTypes,
      balancedBracketSelectors: balancedBracketSelectors,
    );
  }
}
