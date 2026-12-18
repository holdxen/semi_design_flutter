// Port of vscode `src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/brackets.ts` — the `BracketTokens` container and the
// `LanguageAgnosticBracketTokens.getToken(value, languageId)` entry point.
//
// Scope of this port: the token *lookup* half of the file, i.e. what the two
// public upstream consumers of `getToken` need (guessing a language from a
// first-line bracket and answering "is this text an opening/closing bracket of
// this language, and which pairs does it close?"). The AST/regExp half
// (`BracketAstNode`, `getRegExpStr`, `regExpGlobal`, `findClosingTokenText`)
// belongs to the bracket-pair colorizer, which is not ported.
//
// Followed 1:1 from `BracketTokens.createFromLanguage`:
//  * opening brackets are inserted in configuration order, so the first
//    bracket of each opening text wins (a `Map.set` of the same key keeps the
//    original position but replaces the value in both JS and Dart);
//  * a closing bracket's `bracketId` is its first opening bracket and its
//    `bracketIds` are *all* openings that share this closing text, in
//    configuration order;
//  * lookups are case-insensitive (`map.set` uses lower-cased keys and
//    `getToken` lower-cases the needle).
//
// Deliberate simplification: upstream keys the dense-id provider with
// `${languageId}:::${bracketText}` and stores the raw numbers; this port keeps
// the same strings as ids directly, so the ids the bracket-pair colorizer
// tests read back (`testMode1:::{`) are identical without a key provider.
import '../language/language_configuration.dart'
    show CharacterPair, LanguageConfiguration;

/// Upstream `TokenKind`.
enum BracketTokenKind { openingBracket, closingBracket, text }

/// 1:1: `Token` — the colouring token for one bracket text.
class BracketToken {
  const BracketToken({
    required this.length,
    required this.kind,
    required this.bracketId,
    required this.bracketIds,
  });

  /// Upstream `Length` for a bracket is `toLength(0, text.length)`, i.e. the
  /// bracket text lies on a single line, so only the column count matters.
  final int length;

  final BracketTokenKind kind;

  /// Upstream `bracketId`: an opening bracket's own id, or (for a closing
  /// bracket) the id of its first opening bracket.
  final String bracketId;

  /// Upstream `bracketIds`: this bracket plus every opening bracket it closes,
  /// in configuration order.
  final List<String> bracketIds;
}

/// 1:1: `BracketTokens` (the lookup half, see the file header).
class BracketTokens {
  BracketTokens._(this._tokens);

  /// 1:1: `BracketTokens.createFromLanguage(configuration, denseKeyProvider)`.
  ///
  /// The `languageId` prefixes the ids exactly like the upstream key provider
  /// (`` `${bracketInfo.languageId}:::${bracketInfo.bracketText}` ``).
  factory BracketTokens.createFromConfiguration(
    LanguageConfiguration configuration,
    String languageId,
  ) {
    String getId(String bracketText) => '$languageId:::$bracketText';

    final Map<String, BracketToken> map = <String, BracketToken>{};

    for (final CharacterPair pair in configuration.brackets) {
      final String openingText = pair.open;
      if (openingText.isEmpty) continue;
      final String openingTextId = getId(openingText);
      map[openingText.toLowerCase()] = BracketToken(
        length: openingText.length,
        kind: BracketTokenKind.openingBracket,
        bracketId: openingTextId,
        bracketIds: <String>[openingTextId],
      );
    }

    for (final CharacterPair pair in configuration.brackets) {
      final String closingText = pair.close;
      if (closingText.isEmpty) continue;
      final List<String> closingBracketIds = <String>[
        for (final CharacterPair candidate in configuration.brackets)
          if (candidate.close == closingText) getId(candidate.open),
      ];
      map[closingText.toLowerCase()] = BracketToken(
        length: closingText.length,
        kind: BracketTokenKind.closingBracket,
        bracketId: closingBracketIds.first,
        bracketIds: closingBracketIds,
      );
    }

    return BracketTokens._(map);
  }

  final Map<String, BracketToken> _tokens;

  /// 1:1: `getToken(value)` — case-insensitive lookup.
  BracketToken? getToken(String value) => _tokens[value.toLowerCase()];

  /// 1:1: `get isEmpty`.
  bool get isEmpty => _tokens.isEmpty;
}

/// 1:1: `LanguageAgnosticBracketTokens` — one `BracketTokens` per language,
/// created lazily and cached.
class LanguageAgnosticBracketTokens {
  LanguageAgnosticBracketTokens(
    this._getLanguageConfiguration,
  );

  /// Upstream `(languageId: string) => ResolvedLanguageConfiguration`.
  ///
  /// Returns null for a language without a configuration; upstream never
  /// returns null there, so callers must only ask for configured languages
  /// (the same contract `getLanguageConfiguration` has upstream).
  final LanguageConfiguration? Function(String languageId)
      _getLanguageConfiguration;

  final Map<String, BracketTokens> _languageIdToBracketTokens =
      <String, BracketTokens>{};

  /// Upstream `didLanguageChange(languageId)`: true when this language's
  /// brackets were already materialised (so the caller has to re-read them).
  bool didLanguageChange(String languageId) =>
      _languageIdToBracketTokens.containsKey(languageId);

  /// Upstream `getSingleLanguageBracketTokens(languageId)`.
  BracketTokens getSingleLanguageBracketTokens(String languageId) {
    final BracketTokens? cached = _languageIdToBracketTokens[languageId];
    if (cached != null) return cached;
    final LanguageConfiguration? configuration =
        _getLanguageConfiguration(languageId);
    if (configuration == null) {
      throw StateError('No language configuration for "$languageId"');
    }
    final BracketTokens tokens = BracketTokens.createFromConfiguration(
      configuration,
      languageId,
    );
    _languageIdToBracketTokens[languageId] = tokens;
    return tokens;
  }

  /// Upstream `getToken(value, languageId)`.
  BracketToken? getToken(String value, String languageId) =>
      getSingleLanguageBracketTokens(languageId).getToken(value);
}
