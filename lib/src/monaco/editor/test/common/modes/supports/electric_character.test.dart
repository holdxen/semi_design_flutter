// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/supports/electricCharacter.test.ts
// @bfbf12b
// Translated 1:1. Both cases preserved.
// ---------------------------------------------------------------------------

import '../../../../common/encoded_token_attributes.dart'
    show StandardTokenType;
import '../../../../common/languages/supports/electric_character.dart'
    show BracketElectricCharacterSupport, IElectricAction, IScopedLineTokensForElectric;
import '../../../../common/languages/supports/rich_edit_brackets.dart'
    show RichEditBrackets;
import '../../modes_test_utils.dart'
    show TokenText, createFakeScopedLineTokens;

const String fakeLanguageId = 'test';

BracketElectricCharacterSupport _makeSupport() =>
    BracketElectricCharacterSupport(RichEditBrackets(fakeLanguageId,
        <List<String>>[<String>['{', '}'], <String>['(', ')']]));

IElectricAction? _testOnElectricCharacter(
        BracketElectricCharacterSupport support, List<TokenText> line,
        String character, int offset) =>
    support.onElectricCharacter(
        character, _ScopedLineTokensAdapter(createFakeScopedLineTokens(line)),
        offset);

void _testDoesNothing(BracketElectricCharacterSupport sup, List<TokenText> line,
    String character, int offset) {
  final IElectricAction? actual =
      _testOnElectricCharacter(sup, line, character, offset);
  assert(actual == null, 'expected null, got $actual');
}

void _testMatchBracket(BracketElectricCharacterSupport sup,
    List<TokenText> line, String character, int offset, String matchOpenBracket) {
  final IElectricAction? actual =
      _testOnElectricCharacter(sup, line, character, offset);
  assert(actual != null, 'expected action, got null');
  assert(actual!.matchOpenBracket == matchOpenBracket,
      'expected $matchOpenBracket, got ${actual.matchOpenBracket}');
}

/// 1:1: `test('getElectricCharacters uses all sources and dedups')`
void testGetElectricCharacters() {
  final BracketElectricCharacterSupport sup = _makeSupport();
  final List<String> actual = sup.getElectricCharacters();
  final bool ok = actual.length == 2 && actual[0] == '}' && actual[1] == ')';
  assert(ok, 'expected [}, ], got $actual');
}

/// 1:1: `test('matchOpenBracket')`
void testMatchOpenBracket() {
  final BracketElectricCharacterSupport sup = _makeSupport();

  _testDoesNothing(sup, <TokenText>[TokenText('\t{', StandardTokenType.other)], '\t', 1);
  _testDoesNothing(sup, <TokenText>[TokenText('\t{', StandardTokenType.other)], '\t', 2);
  _testDoesNothing(sup, <TokenText>[TokenText('\t\t', StandardTokenType.other)], '{', 3);

  _testDoesNothing(sup, <TokenText>[TokenText('\t}', StandardTokenType.other)], '\t', 1);
  _testDoesNothing(sup, <TokenText>[TokenText('\t}', StandardTokenType.other)], '\t', 2);
  _testMatchBracket(
      sup, <TokenText>[TokenText('\t\t', StandardTokenType.other)], '}', 3, '}');
}

void runAll() {
  testGetElectricCharacters();
  testMatchOpenBracket();
}


/// Adapter: modesTestUtils' ScopedLineTokens is structurally compatible with
/// IScopedLineTokensForElectric but does not nominally implement it.
class _ScopedLineTokensAdapter implements IScopedLineTokensForElectric {
  _ScopedLineTokensAdapter(this._inner);
  final dynamic _inner;
  @override
  int findTokenIndexAtOffset(int offset) =>
      _inner.findTokenIndexAtOffset(offset) as int;
  @override
  int getStandardTokenType(int tokenIndex) =>
      _inner.getStandardTokenType(tokenIndex) as int;
  @override
  String getLineContent() => _inner.getLineContent() as String;
  @override
  String getActualLineContentBefore(int offset) =>
      _inner.getActualLineContentBefore(offset) as String;
}
