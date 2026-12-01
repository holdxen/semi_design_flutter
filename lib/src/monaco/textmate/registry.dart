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
}
