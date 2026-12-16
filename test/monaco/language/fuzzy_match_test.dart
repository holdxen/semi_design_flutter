import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/fuzzy_match.dart';

void main() {
  test('fuzzy matching accepts subsequences that are not prefixes', () {
    expect(fuzzyMatchScore('fb', 'fooBar'), isNotNull);
    expect(fuzzyMatchScore('fb', 'barfoo'), isNull);
    expect(fuzzyMatchScore('ab', 'a_b'), isNotNull);
    expect(fuzzyMatchScore('zz', 'abc'), isNull);
    expect(fuzzyMatchScore('', 'anything'), 0);
  });

  test('prefix and word-boundary matches score higher', () {
    final int? prefix = fuzzyMatchScore('foo', 'fooBar');
    expect(prefix, greaterThan(0));
    expect(fuzzyMatchScore('foo', 'xfooBar'), isNull);
    final int? camel = fuzzyMatchScore('fb', 'fooBar');
    final int? flat = fuzzyMatchScore('fb', 'fxxbxx');
    expect(camel, greaterThan(flat!));
  });

  test('matched indices locate the subsequence', () {
    expect(fuzzyMatchIndices('fb', 'fooBar'), <int>[0, 3]);
    expect(fuzzyMatchIndices('zz', 'foo'), isEmpty);
  });
}
