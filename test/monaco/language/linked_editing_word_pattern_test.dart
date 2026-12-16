// Word-regex handling for linked editing.
//
// Upstream's `LinkedEditingRanges.wordPattern` is a JS `RegExp`; language
// configurations store their word pattern as a regex source string. These
// tests pin the Dart conversion (`compileLinkedEditingWordPattern`), the
// upstream full-match validation rule (`linkedEditingWordPatternMatches`) and
// the `LinkedEditingRanges.fromSource` provider convenience.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('compileLinkedEditingWordPattern', () {
    test('null and blank patterns mean no restriction', () {
      expect(compileLinkedEditingWordPattern(null), isNull);
      expect(compileLinkedEditingWordPattern(''), isNull);
      expect(compileLinkedEditingWordPattern('   '), isNull);
    });

    test('compiles a raw language-configuration pattern', () {
      final RegExp? pattern = compileLinkedEditingWordPattern(r'[a-zA-Z]+');
      expect(pattern, isNotNull);
      expect(pattern!.pattern, r'[a-zA-Z]+');
      expect(pattern.hasMatch('abc'), isTrue);
      expect(pattern.hasMatch('123'), isFalse);
    });

    test('unwraps a JS regex literal and maps its flags', () {
      final RegExp? caseInsensitive = compileLinkedEditingWordPattern(
        r'/^[a-z]+$/i',
      );
      expect(caseInsensitive, isNotNull);
      expect(caseInsensitive!.pattern, r'^[a-z]+$');
      expect(caseInsensitive.isCaseSensitive, isFalse);
      expect(caseInsensitive.hasMatch('ABC'), isTrue);

      final RegExp? multiline = compileLinkedEditingWordPattern(
        r'/^abc$/m',
      );
      expect(multiline!.isMultiLine, isTrue);

      final RegExp? dotAll = compileLinkedEditingWordPattern(
        '/a.b/s',
      );
      expect(dotAll!.isDotAll, isTrue);

      // A literal with no flags is still unwrapped.
      final RegExp? plainLiteral = compileLinkedEditingWordPattern(
        r'/^[a-z]+$/',
      );
      expect(plainLiteral, isNotNull);
      expect(plainLiteral!.pattern, r'^[a-z]+$');
      expect(plainLiteral.isCaseSensitive, isTrue);

      // Stateful `g`/`y` flags are accepted and ignored: linked editing only
      // asks for the first match.
      final RegExp? global = compileLinkedEditingWordPattern('/[a-z]+/g');
      expect(global, isNotNull);
      expect(global!.pattern, '[a-z]+');
    });

    test('the JavaScript `u` flag and \\p{...} select Unicode mode', () {
      final RegExp? unicodeFlag = compileLinkedEditingWordPattern(
        r'/\p{L}+/u',
      );
      expect(unicodeFlag, isNotNull);
      expect(unicodeFlag!.isUnicode, isTrue);
      expect(unicodeFlag.hasMatch('abcé'), isTrue);

      // JS `\p{L}` without the `u` flag is not valid JS either; Dart's
      // compiler is asked for Unicode mode so the property escape means what
      // the provider intended instead of matching a literal "p{L}".
      final RegExp? implicitUnicode = compileLinkedEditingWordPattern(
        r'\p{L}+',
      );
      expect(implicitUnicode, isNotNull);
      expect(implicitUnicode!.isUnicode, isTrue);
      expect(implicitUnicode.hasMatch('abcé'), isTrue);
    });

    test('unsupported pattern syntax degrades to no restriction', () {
      // `(?P<name>...)` is PCRE/Python syntax, not JS/Dart.
      expect(
        compileLinkedEditingWordPattern(r'(?P<name>[a-z]+)'),
        isNull,
      );
      // An unclosed group is invalid in every flavour.
      expect(compileLinkedEditingWordPattern(r'([a-z]+'), isNull);
    });

    test('a raw pattern that happens to start with a slash is kept raw', () {
      // Not a valid JS literal (flags contain characters outside the flag
      // set), so the whole string is treated as a raw pattern.
      final RegExp? pattern = compileLinkedEditingWordPattern(r'/foo/bar');
      expect(pattern, isNotNull);
      expect(pattern!.pattern, r'/foo/bar');
    });
  });

  group('linkedEditingWordPatternMatches', () {
    test('a null pattern accepts every value', () {
      expect(linkedEditingWordPatternMatches(null, 'anything'), isTrue);
      expect(linkedEditingWordPatternMatches(null, ''), isTrue);
    });

    test('requires the first match to cover the whole reference value', () {
      final RegExp pattern = RegExp(r'[a-zA-Z]+');
      expect(linkedEditingWordPatternMatches(pattern, 'ooo'), isTrue);
      // Upstream: "oo o".match(/[a-zA-Z]+/) -> "oo" (length 2 != 4).
      expect(linkedEditingWordPatternMatches(pattern, 'oo o'), isFalse);
      // A match that starts later also has the wrong length: "1abc" -> "abc".
      expect(linkedEditingWordPatternMatches(pattern, '1abc'), isFalse);
      // No match at all: matchLength 0; only an empty value validates.
      expect(linkedEditingWordPatternMatches(pattern, '123'), isFalse);
      expect(linkedEditingWordPatternMatches(pattern, ''), isTrue);
    });

    test('anchored and case-insensitive patterns follow the same rule', () {
      final RegExp anchored = RegExp(r'^[a-z]+$');
      expect(linkedEditingWordPatternMatches(anchored, 'abc'), isTrue);
      expect(linkedEditingWordPatternMatches(anchored, 'ab1'), isFalse);

      final RegExp insensitive = RegExp(
        r'^[a-z]+$',
        caseSensitive: false,
      );
      expect(linkedEditingWordPatternMatches(insensitive, 'ABC'), isTrue);
    });

    test('a pattern matching a shorter prefix breaks out', () {
      final RegExp digits = RegExp(r'\d+');
      expect(linkedEditingWordPatternMatches(digits, '12'), isTrue);
      expect(linkedEditingWordPatternMatches(digits, '12a'), isFalse);
    });
  });

  group('LinkedEditingRanges word pattern carriers', () {
    test('fromSource stores a JS regex source without a Dart RegExp', () {
      final Range range = Range(1, 1, 1, 4);
      final LinkedEditingRanges ranges = LinkedEditingRanges.fromSource(
        ranges: <Range>[range],
        wordPatternSource: '/[a-z]+/i',
      );
      expect(ranges.ranges, <Range>[range]);
      expect(ranges.wordPattern, isNull);
      expect(ranges.wordPatternSource, '/[a-z]+/i');
      final RegExp? compiled = compileLinkedEditingWordPattern(
        ranges.wordPatternSource,
      );
      expect(linkedEditingWordPatternMatches(compiled, 'abc'), isTrue);
    });

    test('an explicit Dart RegExp wins over a source string', () {
      final RegExp explicit = RegExp(r'[a-z]+');
      final LinkedEditingRanges ranges = LinkedEditingRanges.fromSource(
        ranges: <Range>[Range(1, 1, 1, 4)],
        wordPattern: explicit,
        wordPatternSource: r'\p{L}+',
      );
      expect(ranges.wordPattern, same(explicit));
      expect(ranges.wordPatternSource, r'\p{L}+');
    });
  });
}
