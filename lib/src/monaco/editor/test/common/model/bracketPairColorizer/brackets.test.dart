// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/bracketPairColorizer/
// brackets.test.ts
// Runtime truth: tool/ts2dart/_batch634_truth.cjs
// The production source (bracketPairsTree/brackets.ts) is still pending, so
// BracketTokens/LanguageAgnosticBracketTokens are inlined here 1:1 with local
// Token/TokenKind/ast carriers.
// ---------------------------------------------------------------------------

import '../../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../../../../common/languages/languageConfiguration.dart'
    show LanguageConfiguration;
import '../../../../common/languages/languageConfigurationRegistry.dart'
    show ResolvedLanguageConfiguration;
import '../../../../common/languages/supports/languageBracketsConfiguration.dart'
    show BracketKind;
import '../../../../common/model/bracketPairsTextModelPart/bracketPairsTree/length.dart'
    show Length, toLength;
import '../../../../common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.dart'
    show
        DenseKeyProvider,
        IDenseKeyProvider,
        SmallImmutableSet;
import '../../../common/modes/testLanguageConfigurationService.dart'
    show TestLanguageConfigurationService;

/// Bridges the dense id provider to the `IDenseKeyProvider<String>` expected
/// by a `SmallImmutableSet<String>` (TS structural typing is implicit here).
class _BracketIdKeyProvider implements IDenseKeyProvider<String> {
  const _BracketIdKeyProvider();

  @override
  int getKey(String value) => _provider!.getKey(value);

  static DenseKeyProvider<String>? _provider;

  static void configure(DenseKeyProvider<String> provider) => _provider = provider;
}

String _idKey(BracketKind kind) =>
    '${(kind as dynamic).languageId}:::${(kind as dynamic).bracketText}';

/// 1:1: `const enum TokenKind` (tokenizer.ts).
class TokenKind {
  static const int Text = 0;
  static const int OpeningBracket = 1;
  static const int ClosingBracket = 2;
}

/// 1:1: `class Token` (tokenizer.ts) subset.
class BracketToken {
  BracketToken(this.length, this.kind, this.bracketId, this.bracketIds,
      [this.astNode]);

  final Length length;
  final int kind;
  final int bracketId;
  final SmallImmutableSet<String> bracketIds;
  final Object? astNode;
}

/// 1:1: `BracketAstNode.create` carrier (ast.ts pending).
class _BracketAstNode {
  static Object create(Length length, BracketKind kind,
          SmallImmutableSet<String> bracketIds) =>
      Object();
}

/// 1:1: `class BracketTokens`.
class BracketTokens {
  BracketTokens(this._map);

  final Map<String, BracketToken> _map;
  bool _hasRegExp = false;
  Object? _regExpGlobal;

  /// 1:1: `BracketTokens.createFromLanguage`.
  static BracketTokens createFromLanguage(
      ResolvedLanguageConfiguration configuration,
      DenseKeyProvider<String> denseKeyProvider) {
    int getId(BracketKind bracketInfo) => denseKeyProvider
        .getKey('${(bracketInfo as dynamic).languageId}:::${(bracketInfo as dynamic).bracketText}');

    final Map<String, BracketToken> map = <String, BracketToken>{};
    for (final Object openingBracket
        in configuration.bracketsNew.openingBrackets) {
      final Length length = toLength(
          0, (openingBracket as dynamic).bracketText.length);
      final int openingTextId = getId(openingBracket as BracketKind);
      SmallImmutableSet<String> bracketIds =
          SmallImmutableSet.getEmpty<String>().add(_idKey(openingBracket as BracketKind), const _BracketIdKeyProvider());
      map[(openingBracket as dynamic).bracketText] = BracketToken(
        length,
        TokenKind.OpeningBracket,
        openingTextId,
        bracketIds,
        _BracketAstNode.create(length, openingBracket as BracketKind, bracketIds),
      );
    }

    for (final Object closingBracket
        in configuration.bracketsNew.closingBrackets) {
      final Length length = toLength(
          0, (closingBracket as dynamic).bracketText.length as int);
      SmallImmutableSet<String> bracketIds = SmallImmutableSet.getEmpty<String>();
      final List<Object> closingBrackets = ((closingBracket as dynamic)
              .getOpeningBrackets() as Iterable)
          .cast<Object>()
          .toList();
      for (final Object bracket in closingBrackets) {
        bracketIds = bracketIds.add(_idKey(bracket as BracketKind), const _BracketIdKeyProvider());
      }
      map[(closingBracket as dynamic).bracketText] = BracketToken(
        length,
        TokenKind.ClosingBracket,
        getId(closingBrackets[0] as BracketKind),
        bracketIds,
        _BracketAstNode.create(length, closingBracket as BracketKind, bracketIds),
      );
    }

    return BracketTokens(map);
  }

  /// 1:1: `getRegExpStr()`.
  String? getRegExpStr() {
    if (isEmpty) return null;
    final List<String> keys = _map.keys.toList()
      ..sort();
    final List<String> reversed = keys.reversed.toList();
    return reversed.map(prepareBracketForRegExp).join('|');
  }

  Object? get regExpGlobal {
    if (!_hasRegExp) {
      final String? regExpStr = getRegExpStr();
      _regExpGlobal = regExpStr != null ? regExpStr : null;
      _hasRegExp = true;
    }
    return _regExpGlobal;
  }

  BracketToken? getToken(String value) => _map[value.toLowerCase()];

  String? findClosingTokenText(SmallImmutableSet<String> openingBracketIds) {
    for (final MapEntry<String, BracketToken> entry in _map.entries) {
      if (entry.value.kind == TokenKind.ClosingBracket &&
          entry.value.bracketIds.intersects(openingBracketIds)) {
        return entry.key;
      }
    }
    return null;
  }

  bool get isEmpty => _map.isEmpty;
}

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

/// 1:1: `class LanguageAgnosticBracketTokens`.
class LanguageAgnosticBracketTokens {
  LanguageAgnosticBracketTokens(this._denseKeyProvider, this._getLanguageConfiguration);

  final DenseKeyProvider<String> _denseKeyProvider;
  final ResolvedLanguageConfiguration Function(String languageId)
      _getLanguageConfiguration;
  final Map<String, BracketTokens> _languageIdToBracketTokens =
      <String, BracketTokens>{};

  bool didLanguageChange(String languageId) =>
      _languageIdToBracketTokens.containsKey(languageId);

  BracketTokens getSingleLanguageBracketTokens(String languageId) =>
      _languageIdToBracketTokens.putIfAbsent(
          languageId,
          () => BracketTokens.createFromLanguage(
              _getLanguageConfiguration(languageId), _denseKeyProvider));

  BracketToken? getToken(String value, String languageId) =>
      getSingleLanguageBracketTokens(languageId).getToken(value);
}

const String _languageId = 'testMode1';
const List<List<String>> _brackets = <List<String>>[
  <String>['{', '}'],
  <String>['[', ']'],
  <String>['(', ')'],
  <String>['begin', 'end'],
  <String>['case', 'endcase'],
  <String>['casez', 'endcase'],
  <String>['\\left(', '\\right)'],
  <String>['\\left(', '\\right.'],
  <String>['\\left.', '\\right)'],
  <String>['\\left[', '\\right]'],
  <String>['\\left[', '\\right.'],
  <String>['\\left.', '\\right]'],
];

/// 1:1: the single `Basic` case's expectation table.
List<List<Object?>> _expected(DenseKeyProvider<String> denseKeyProvider,
    SmallImmutableSet<String> Function(List<String>) getImmutableSet) {
  int getKey(String value) => denseKeyProvider.getKey('$_languageId:::$value');
  return <List<Object?>>[
    <Object?>['{', 'OpeningBracket', getKey('{'), getImmutableSet(<String>['{'])],
    <Object?>['[', 'OpeningBracket', getKey('['), getImmutableSet(<String>['['])],
    <Object?>['(', 'OpeningBracket', getKey('('), getImmutableSet(<String>['('])],
    <Object?>['begin', 'OpeningBracket', getKey('begin'), getImmutableSet(<String>['begin'])],
    <Object?>['case', 'OpeningBracket', getKey('case'), getImmutableSet(<String>['case'])],
    <Object?>['casez', 'OpeningBracket', getKey('casez'), getImmutableSet(<String>['casez'])],
    <Object?>['\\left(', 'OpeningBracket', getKey('\\left('), getImmutableSet(<String>['\\left('])],
    <Object?>['\\left.', 'OpeningBracket', getKey('\\left.'), getImmutableSet(<String>['\\left.'])],
    <Object?>['\\left[', 'OpeningBracket', getKey('\\left['), getImmutableSet(<String>['\\left['])],
    <Object?>['}', 'ClosingBracket', getKey('{'), getImmutableSet(<String>['{'])],
    <Object?>[']', 'ClosingBracket', getKey('['), getImmutableSet(<String>['['])],
    <Object?>[')', 'ClosingBracket', getKey('('), getImmutableSet(<String>['('])],
    <Object?>['end', 'ClosingBracket', getKey('begin'), getImmutableSet(<String>['begin'])],
    <Object?>['endcase', 'ClosingBracket', getKey('case'), getImmutableSet(<String>['case', 'casez'])],
    <Object?>['\\right)', 'ClosingBracket', getKey('\\left('), getImmutableSet(<String>['\\left(', '\\left.'])],
    <Object?>['\\right.', 'ClosingBracket', getKey('\\left('), getImmutableSet(<String>['\\left(', '\\left['])],
    <Object?>['\\right]', 'ClosingBracket', getKey('\\left['), getImmutableSet(<String>['\\left[', '\\left.'])],
  ];
}

/// 1:1: `tokenToObject` projection used by the test.
Map<String, Object?> tokenToObject(BracketToken? token, String text,
        DenseKeyProvider<String> denseKeyProvider) =>
    <String, Object?>{
      'text': text,
      'length': token?.length,
      'bracketId': token?.bracketId,
      'bracketIds': token == null
          ? null
          : denseKeyProvider.reverseLookupSet(token.bracketIds),
      'kind': token == null
          ? null
          : <int, String>{
              TokenKind.ClosingBracket: 'ClosingBracket',
              TokenKind.OpeningBracket: 'OpeningBracket',
              TokenKind.Text: 'Text',
            }[token.kind],
    };

/// 1:1: the `Basic` test. Returns the 17 projected tokens plus the expectation
/// table (both projections use the same dense key provider).
Map<String, Object?> testBasic() {
  final DenseKeyProvider<String> denseKeyProvider = DenseKeyProvider<String>();
  _BracketIdKeyProvider.configure(denseKeyProvider);
  SmallImmutableSet<String> getImmutableSet(List<String> elements) {
    SmallImmutableSet<String> set = SmallImmutableSet.getEmpty<String>();
    for (final String x in elements) {
      set = set.add('$_languageId:::$x', const _BracketIdKeyProvider());
    }
    return set;
  }

  final TestLanguageConfigurationService languageConfigService =
      TestLanguageConfigurationService();
  languageConfigService.registerConfiguration(
    _languageId,
    LanguageConfiguration(brackets: _brackets),
  );
  final LanguageAgnosticBracketTokens brackets = LanguageAgnosticBracketTokens(
      denseKeyProvider,
      (String l) => languageConfigService.getLanguageConfiguration(l));
  final List<List<Object?>> expected =
      _expected(denseKeyProvider, getImmutableSet);
  final List<Map<String, Object?>> actual = expected
      .map((List<Object?> x) => tokenToObject(
          brackets.getToken(x[0] as String, _languageId),
          x[0] as String,
          denseKeyProvider))
      .toList();
  final List<Map<String, Object?>> expectedObjects = expected
      .map((List<Object?> x) => <String, Object?>{
            'text': x[0],
            'length': x[0].toString().length,
            'bracketId': x[2],
            'bracketIds': denseKeyProvider.reverseLookupSet(x[3] as SmallImmutableSet<String>)
                ..sort(),
            'kind': x[1],
          })
      .toList();
  return <String, Object?>{'actual': actual, 'expected': expectedObjects};
}

void runAll() {
  final Map<String, Object?> result = testBasic();
  final String actual = result['actual'].toString();
  final String expected = result['expected'].toString();
  assert(actual == expected, 'expected $expected, got $actual');
}
