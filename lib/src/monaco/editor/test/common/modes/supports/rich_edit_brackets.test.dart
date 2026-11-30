// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/supports/richEditBrackets.test.ts
// @bfbf12b
// Translated 1:1. All ten cases preserved. Dart RegExp has no `/i` flag;
// `RegExp(pattern, caseSensitive: false)` is the exact equivalent.
// ---------------------------------------------------------------------------

import '../../../../common/core/range.dart' show Range;
import '../../../../common/languages/supports/rich_edit_brackets.dart'
    show BracketsUtils;

Range? findPrevBracketInRange(
        RegExp reversedBracketRegex, String lineText, int s, int e) =>
    BracketsUtils.findPrevBracketInRange(reversedBracketRegex, 1, lineText, s, e);

Range? findNextBracketInRange(
        RegExp forwardBracketRegex, String lineText, int s, int e) =>
    BracketsUtils.findNextBracketInRange(forwardBracketRegex, 1, lineText, s, e);

void _columns(Range? result, int start, int end, String msg) {
  assert(result != null, '$msg: expected non-null');
  assert(result!.startColumn == start,
      '$msg start: expected $start, got ${result!.startColumn}');
  assert(result!.endColumn == end,
      '$msg end: expected $end, got ${result!.endColumn}');
}

/// 1:1: `findPrevBracketInToken one char 1`
void testPrevOneChar1() {
  _columns(findPrevBracketInRange(
      RegExp(r'(\{)|(\})', caseSensitive: false), '{', 0, 1), 1, 2, 'prev1');
}

/// 1:1: `findPrevBracketInToken one char 2`
void testPrevOneChar2() {
  _columns(findPrevBracketInRange(
      RegExp(r'(\{)|(\})', caseSensitive: false), '{{', 0, 1), 1, 2, 'prev2');
}

/// 1:1: `findPrevBracketInToken one char 3`
void testPrevOneChar3() {
  _columns(findPrevBracketInRange(
      RegExp(r'(\{)|(\})', caseSensitive: false), '{hello world!', 0, 13), 1, 2,
      'prev3');
}

/// 1:1: `findPrevBracketInToken more chars 1`
void testPrevMoreChars1() {
  _columns(findPrevBracketInRange(
      RegExp(r'(olleh)', caseSensitive: false), 'hello world!', 0, 12), 1, 6,
      'prev4');
}

/// 1:1: `findPrevBracketInToken more chars 2`
void testPrevMoreChars2() {
  _columns(findPrevBracketInRange(
      RegExp(r'(olleh)', caseSensitive: false), 'hello world!', 0, 5), 1, 6,
      'prev5');
}

/// 1:1: `findPrevBracketInToken more chars 3`
void testPrevMoreChars3() {
  _columns(findPrevBracketInRange(
      RegExp(r'(olleh)', caseSensitive: false), ' hello world!', 0, 6), 2, 7,
      'prev6');
}

/// 1:1: `findNextBracketInToken one char`
void testNextOneChar() {
  _columns(findNextBracketInRange(
      RegExp(r'(\{)|(\})', caseSensitive: false), '{', 0, 1), 1, 2, 'next1');
}

/// 1:1: `findNextBracketInToken more chars`
void testNextMoreChars() {
  _columns(findNextBracketInRange(
      RegExp(r'(world)', caseSensitive: false), 'hello world!', 0, 12), 7, 12,
      'next2');
}

/// 1:1: `findNextBracketInToken with empty result`
void testNextEmpty() {
  final Range? result = findNextBracketInRange(
      RegExp(r'(\{)|(\})', caseSensitive: false), '', 0, 0);
  assert(result == null, 'expected null, got $result');
}

/// 1:1: `issue #3894: [Handlebars] Curly braces edit issues`
void testIssue3894() {
  _columns(
      findPrevBracketInRange(
          RegExp(r'(\-\-!<)|(>\-\-)|(\{\{)|(\}\})', caseSensitive: false),
          '{{asd}}',
          0,
          2),
      1,
      3,
      'issue3894');
}

void runAll() {
  testPrevOneChar1();
  testPrevOneChar2();
  testPrevOneChar3();
  testPrevMoreChars1();
  testPrevMoreChars2();
  testPrevMoreChars3();
  testNextOneChar();
  testNextMoreChars();
  testNextEmpty();
  testIssue3894();
}
