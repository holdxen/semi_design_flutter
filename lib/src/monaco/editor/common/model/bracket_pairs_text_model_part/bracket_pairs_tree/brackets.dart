// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/brackets.ts (140 lines). Translated 1:1. Do not refactor.
//
// `Token` / `TokenKind` / `OpeningBracketId` come from tokenizer.dart and
// `BracketAstNode` from ast.dart (aligned once tokenizer.ts landed). Bracket
// ids are dense numeric keys (via the string composite `languageId:::bracketText`
// in the DenseKeyProvider<String>); the id sets hold ints with
// `identityKeyProvider`, matching the source.
// ---------------------------------------------------------------------------

import '../../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../../../languages/language_configuration_registry.dart'
    show ResolvedLanguageConfiguration;
import '../../../languages/supports/language_brackets_configuration.dart'
    show BracketKind, BracketKindBase;
import './ast.dart' show BracketAstNode;
import './length.dart' show Length, toLength;
import '../../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart'
    show DenseKeyProvider, SmallImmutableSet, identityKeyProvider;
import './tokenizer.dart' show OpeningBracketId, Token, TokenKind;

String _bracketId(BracketKind kind) =>
    '${(kind as dynamic).languageId}:::${(kind as dynamic).bracketText}';

/// 1:1: `export class BracketTokens`.
class BracketTokens {
  BracketTokens(this._map);

  final Map<String, Token> _map;
  bool _hasRegExp = false;
  RegExp? _regExpGlobal;

  /// 1:1: `BracketTokens.createFromLanguage`.
  static BracketTokens createFromLanguage(
      ResolvedLanguageConfiguration configuration,
      DenseKeyProvider<String> denseKeyProvider) {
    int getId(BracketKind bracketInfo) =>
        denseKeyProvider.getKey(_bracketId(bracketInfo));

    final Map<String, Token> map = <String, Token>{};
    for (final Object openingBracket
        in configuration.bracketsNew.openingBrackets) {
      final Length length =
          toLength(0, (openingBracket as dynamic).bracketText.length as int);
      final OpeningBracketId openingTextId = getId(openingBracket as BracketKind);
      SmallImmutableSet<OpeningBracketId> bracketIds =
          SmallImmutableSet.getEmpty<OpeningBracketId>()
              .add(openingTextId, identityKeyProvider);
      map[(openingBracket as dynamic).bracketText as String] = Token(
        length,
        TokenKind.OpeningBracket,
        openingTextId,
        bracketIds,
        BracketAstNode.create(
            length, openingBracket as BracketKindBase, bracketIds),
      );
    }

    for (final Object closingBracket
        in configuration.bracketsNew.closingBrackets) {
      final Length length = toLength(
          0, (closingBracket as dynamic).bracketText.length as int);
      SmallImmutableSet<OpeningBracketId> bracketIds =
          SmallImmutableSet.getEmpty<OpeningBracketId>();
      final List<Object> closingBrackets = ((closingBracket as dynamic)
              .getOpeningBrackets() as Iterable)
          .cast<Object>()
          .toList();
      for (final Object bracket in closingBrackets) {
        bracketIds = bracketIds.add(
            getId(bracket as BracketKind), identityKeyProvider);
      }
      map[(closingBracket as dynamic).bracketText as String] = Token(
        length,
        TokenKind.ClosingBracket,
        getId(closingBrackets[0] as BracketKind),
        bracketIds,
        BracketAstNode.create(
            length, closingBracket as BracketKindBase, bracketIds),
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

  /// 1:1: `regExpGlobal` (source builds `new RegExp(regExpStr, 'gi')`;
  /// the Dart RegExp uses `caseSensitive: false` for the `i` flag, and
  /// `firstMatch`/`allMatches` scans replace the `g` flag's `lastIndex`).
  RegExp? get regExpGlobal {
    if (!_hasRegExp) {
      final String? regExpStr = getRegExpStr();
      _regExpGlobal = regExpStr != null
          ? RegExp(regExpStr, caseSensitive: false)
          : null;
      _hasRegExp = true;
    }
    return _regExpGlobal;
  }

  /// 1:1: `getToken(value)`.
  Token? getToken(String value) => _map[value.toLowerCase()];

  /// 1:1: `findClosingTokenText`.
  String? findClosingTokenText(SmallImmutableSet<OpeningBracketId> openingBracketIds) {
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
