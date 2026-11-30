// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/languageConfiguration.test.ts
// @bfbf12b — all eleven cases preserved.
// The priority case uses LanguageConfigurationRegistry directly (the source's
// TestLanguageConfigurationService wraps the same registry).
// ---------------------------------------------------------------------------

import '../../../common/encoded_token_attributes.dart' show StandardTokenType;
import '../../../common/languages/language_configuration.dart'
    show
        CommentRule,
        IAutoClosingPairConditional,
        LanguageConfiguration,
        StandardAutoClosingPairConditional;
import '../../../common/languages/language_configuration_registry.dart'
    show LanguageConfigurationRegistry;

StandardAutoClosingPairConditional _pair([List<String>? notIn]) =>
    StandardAutoClosingPairConditional(_PairSource(notIn));

class _PairSource implements IAutoClosingPairConditional {
  _PairSource(this.notIn);
  @override
  final String open = '{';
  @override
  final String close = '}';
  @override
  final List<String>? notIn;
  @override
  RegExp? get beforeText => null;
}

void _assertOk(StandardAutoClosingPairConditional v, int token, bool expected,
    String msg) {
  final bool actual = v.isOK(token);
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

void _assertAll(StandardAutoClosingPairConditional v, bool other, bool comment,
    bool string, bool regex, String msg) {
  _assertOk(v, StandardTokenType.other, other, '$msg other');
  _assertOk(v, StandardTokenType.comment, comment, '$msg comment');
  _assertOk(v, StandardTokenType.string, string, '$msg string');
  _assertOk(v, StandardTokenType.regEx, regex, '$msg regEx');
}

void testMissingNotIn() => _assertAll(_pair(), true, true, true, true, 'missing');
void testEmptyNotIn() => _assertAll(_pair(<String>[]), true, true, true, true, 'empty');
void testInvalidNotIn() =>
    _assertAll(_pair(<String>['bla']), true, true, true, true, 'invalid');
void testNotInStrings() =>
    _assertAll(_pair(<String>['string']), true, true, false, true, 'strings');
void testNotInComments() =>
    _assertAll(_pair(<String>['comment']), true, false, true, true, 'comments');
void testNotInRegex() =>
    _assertAll(_pair(<String>['regex']), true, true, true, false, 'regex');
void testNotInStringsNorComments() => _assertAll(
    _pair(<String>['string', 'comment']), true, false, false, true, 's+c');
void testNotInStringsNorRegex() => _assertAll(
    _pair(<String>['string', 'regex']), true, true, false, false, 's+r');
void testNotInCommentsNorRegex() => _assertAll(
    _pair(<String>['comment', 'regex']), true, false, true, false, 'c+r');
void testNotInAll() => _assertAll(
    _pair(<String>['string', 'comment', 'regex']),
    true,
    false,
    false,
    false,
    'all');

/// 1:1: `test('language configurations priorities')`
void testPriorities() {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry();
  const String id = 'testLang1';
  final d1 = registry.registerConfiguration(
      id,
      LanguageConfiguration(comments: CommentRule(lineComment: '1')),
      100);
  registry.registerConfiguration(
      id,
      LanguageConfiguration(comments: CommentRule(lineComment: '2')),
      10);
  final String? token = registry
      .getLanguageConfiguration(id)!
      .comments
      ?.lineCommentToken;
  assert(token == '1', 'higher priority (100) should win, got $token');
  d1.dispose();
}

void runAll() {
  testMissingNotIn();
  testEmptyNotIn();
  testInvalidNotIn();
  testNotInStrings();
  testNotInComments();
  testNotInRegex();
  testNotInStringsNorComments();
  testNotInStringsNorRegex();
  testNotInCommentsNorRegex();
  testNotInAll();
  testPriorities();
}
