import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/numbers.dart' as numbers;
import 'package:semi_design_flutter/src/monaco/base/common/strings.dart' as strings;

/// Differential checks against **JavaScript runtime semantics** (not just the
/// Dart port). Expected values were produced by
/// `tool/ts2dart/_js_semantics_truth.cjs`.
void main() {
  const Map<String, dynamic> expected = <String, dynamic>{
    'clamp_hi': 5,
    'clamp_lo': 0,
    'clamp_inverted': 0,
    'rot_neg': 4,
    'rot_pos': 2,
    'format_1000': "1K",
    'format_1500': "2K",
    'format_999999': "1M",
    'format_1000000': "1M",
    'format_1250000': "1.2M",
    'count': 2,
    'truncate': "hello\u2026",
    'truncateMiddle': "abc\u2026hij",
    'ltrim_multi': "X",
    'rtrim_multi': "X",
    'trim_multi': "hello",
    'splitLines': ["a", "b", "c", "d"],
    'splitSep': ["a\n", "b\n", ""],
    'firstNonWs': 3,
    'leadingWs': " \t ",
    'lastNonWs': 0,
    'indentLength': 2,
    'escape': "&lt;a &amp; b&gt;",
    'escapeRegExp': "a\\+b\\*c\\?",
    'convertSimple': "foo.*bar\\.baz",
    'joinStrings': "1,a,0",
  };

  test('JS semantics conformance (numbers/strings)', () {
    final Map<String, dynamic> actual = <String, dynamic>{
      'clamp_hi': numbers.clamp(5, 0, 10),
      'clamp_lo': numbers.clamp(-5, 0, 10),
      'clamp_inverted': numbers.clamp(5, 10, 0),
      'rot_neg': numbers.rot(-1, 5),
      'rot_pos': numbers.rot(7, 5),
      'format_1000': numbers.formatTokenCount(1000),
      'format_1500': numbers.formatTokenCount(1500),
      'format_999999': numbers.formatTokenCount(999999),
      'format_1000000': numbers.formatTokenCount(1000000),
      'format_1250000': numbers.formatTokenCount(1250000),
      'count': strings.count('aaaa', 'aa'),
      'truncate': strings.truncate('hello world', 5),
      'truncateMiddle': strings.truncateMiddle('abcdefghij', 7),
      'ltrim_multi': strings.ltrim('abcabcX', 'abc'),
      'rtrim_multi': strings.rtrim('Xabcabc', 'abc'),
      'trim_multi': strings.trim('xxhelloxx', 'xx'),
      'splitLines': strings.splitLines('a\r\nb\rc\nd'),
      'splitSep': strings.splitLinesIncludeSeparators('a\nb\n'),
      'firstNonWs': strings.firstNonWhitespaceIndex(' \t x'),
      'leadingWs': strings.getLeadingWhitespace(' \t x'),
      'lastNonWs': strings.lastNonWhitespaceIndex('x  '),
      'indentLength': strings.getIndentationLength(' \t'),
      'escape': strings.escape('<a & b>'),
      'escapeRegExp': strings.escapeRegExpCharacters('a+b*c?'),
      'convertSimple': strings.convertSimple2RegExpPattern('foo*bar.baz'),
      'joinStrings': strings.joinStrings(<Object?>[1, null, 'a', false, 0], ','),
    };

    for (final MapEntry<String, dynamic> e in expected.entries) {
      expect(actual[e.key], e.value, reason: e.key);
    }
  });
}
