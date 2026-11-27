// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/brackets.ts (140 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `Token` / `TokenKind` (tokenizer.ts, pending) and
// `BracketAstNode` (ast.ts, pending) are local carriers. Erased TS structural
// typing between `SmallImmutableSet<OpeningBracketId>` and the string-keyed
// DenseKeyProvider is bridged by [_BracketIdKeyProvider].
// ---------------------------------------------------------------------------

import '../../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../../../languages/languageConfigurationRegistry.dart'
    show ResolvedLanguageConfiguration;
import '../../../languages/supports/languageBracketsConfiguration.dart'
    show BracketKind;
import './length.dart' show Length, toLength;
import './smallImmutableSet.dart'
    show DenseKeyProvider, IDenseKeyProvider, SmallImmutableSet;

/// 1:1: `const enum TokenKind` (tokenizer.ts).
class TokenKind {
  static const int Text = 0;
  static const int OpeningBracket = 1;
  static const int ClosingBracket = 2;
}

/// 1:1: `type OpeningBracketId = number`.
typedef OpeningBracketId = int;

/// 1:1: `class Token` (tokenizer.ts) subset used here.
class Token {
  Token(this.length, this.kind, this.bracketId, this.bracketIds, [this.astNode]);

  final Length length;
  final int kind;
  final OpeningBracketId bracketId;
  final SmallImmutableSet<String> bracketIds;
  final Object? astNode;
}

/// 1:1: `BracketAstNode.create` (ast.ts pending).
class BracketAstNode {
  static Object create(Length length, BracketKind kind,
          SmallImmutableSet<String> bracketIds) =>
      Object();
}

/// Bridges the `DenseKeyProvider<String>` to a set of string ids. TS handles
/// this structurally; Dart needs the explicit adapter.
class _BracketIdKeyProvider implements IDenseKeyProvider<String> {
  const _BracketIdKeyProvider(this._provider);

  final DenseKeyProvider<String> _provider;

  @override
  int getKey(String value) => _provider.getKey(value);
}

String _bracketId(BracketKind kind) =>
    '${(kind as dynamic).languageId}:::${(kind as dynamic).bracketText}';

/// 1:1: `export class BracketTokens`.
class BracketTokens {
  BracketTokens(this._map);

  final Map<String, Token> _map;
  bool _hasRegExp = false;
  Object? _regExpGlobal;

  /// 1:1: `BracketTokens.createFromLanguage`.
  static BracketTokens createFromLanguage(
      ResolvedLanguageConfiguration configuration,
      DenseKeyProvider<String> denseKeyProvider) {
    final IDenseKeyProvider<String> keyProvider =
        _BracketIdKeyProvider(denseKeyProvider);

    int getId(BracketKind bracketInfo) => denseKeyProvider.getKey(_bracketId(bracketInfo));

    final Map<String, Token> map = <String, Token>{};
    for (final Object openingBracket
        in configuration.bracketsNew.openingBrackets) {
      final Length length = toLength(
          0, (openingBracket as dynamic).bracketText.length);
      final int openingTextId = getId(openingBracket as BracketKind);
      SmallImmutableSet<String> bracketIds = SmallImmutableSet.getEmpty<String>()
          .add(_bracketId(openingBracket as BracketKind), keyProvider);
      map[(openingBracket as dynamic).bracketText as String] = Token(
        length,
        TokenKind.OpeningBracket,
        openingTextId,
        bracketIds,
        BracketAstNode.create(length, openingBracket as BracketKind, bracketIds),
      );
    }

    for (final Object closingBracket
        in configuration.bracketsNew.closingBrackets) {
      final Length length = toLength(
          0, (closingBracket as dynamic).bracketText.length);
      SmallImmutableSet<String> bracketIds = SmallImmutableSet.getEmpty<String>();
      final List<Object> closingBrackets = ((closingBracket as dynamic)
              .getOpeningBrackets() as Iterable)
          .cast<Object>()
          .toList();
      for (final Object bracket in closingBrackets) {
        bracketIds = bracketIds.add(
            _bracketId(bracket as BracketKind), keyProvider);
      }
      map[(closingBracket as dynamic).bracketText as String] = Token(
        length,
        TokenKind.ClosingBracket,
        getId(closingBrackets[0] as BracketKind),
        bracketIds,
        BracketAstNode.create(length, closingBracket as BracketKind, bracketIds),
      );
    }

    return BracketTokens(map);
  }

  /// 1:1: `getRegExpStr()`.
  String? getRegExpStr() {
    if (isEmpty) return null;
    final List<String> keys = _map.keys.toList()..sort();
    return keys.reversed.map(prepareBracketForRegExp).join('|');
  }

  /// 1:1: `regExpGlobal`.
  Object? get regExpGlobal {
    if (!_hasRegExp) {
      final String? regExpStr = getRegExpStr();
      _regExpGlobal = regExpStr != null ? regExpStr : null;
      _hasRegExp = true;
    }
    return _regExpGlobal;
  }

  /// 1:1: `getToken(value)`.
  Token? getToken(String value) => _map[value.toLowerCase()];

  /// 1:1: `findClosingTokenText`.
  String? findClosingTokenText(SmallImmutableSet<String> openingBracketIds) {
    for (final MapEntry<String, Token> entry in _map.entries) {
      if (entry.value.kind == TokenKind.ClosingBracket &&
          entry.value.bracketIds.intersects(openingBracketIds)) {
        return entry.key;
      }
    }
    return null;
  }

  /// 1:1: `isEmpty`.
  bool get isEmpty => _map.isEmpty;
}

/// 1:1: `prepareBracketForRegExp`.
String prepareBracketForRegExp(String str) {
  String escaped = escapeRegExpCharacters(str);
  if (RegExp(r'^[\w ]+').hasMatch(str)) {
    escaped = '\\b$escaped';
  }
  if (RegExp(r'[\w ]+$').hasMatch(str)) {
    escaped = '$escaped\\b';
  }
  return escaped;
}

/// 1:1: `export class LanguageAgnosticBracketTokens`.
class LanguageAgnosticBracketTokens {
  LanguageAgnosticBracketTokens(
      this._denseKeyProvider, this._getLanguageConfiguration);

  final DenseKeyProvider<String> _denseKeyProvider;
  final ResolvedLanguageConfiguration Function(String languageId)
      _getLanguageConfiguration;
  final Map<String, BracketTokens> _languageIdToBracketTokens =
      <String, BracketTokens>{};

  /// 1:1: `didLanguageChange`.
  bool didLanguageChange(String languageId) =>
      _languageIdToBracketTokens.containsKey(languageId);

  /// 1:1: `getSingleLanguageBracketTokens`.
  BracketTokens getSingleLanguageBracketTokens(String languageId) =>
      _languageIdToBracketTokens.putIfAbsent(
        languageId,
        () => BracketTokens.createFromLanguage(
            _getLanguageConfiguration(languageId), _denseKeyProvider),
      );

  /// 1:1: `getToken`.
  Token? getToken(String value, String languageId) =>
      getSingleLanguageBracketTokens(languageId).getToken(value);
}
