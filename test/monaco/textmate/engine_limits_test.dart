// Documents what the regex engine can and cannot compile.
//
// `oniguruma_dart` 1.0.1 has a parser defect: a bracket expression that mixes a
// literal with a *nested* POSIX class crashes when case-insensitivity is active,
// e.g. `(?i)[a[[:^ascii:]]]`. The C library upstream uses compiles it fine.
//
// The adapter (`_OnigurumaDartScanner`) skips such a pattern instead of aborting the
// grammar, so tokenization still runs. These tests pin down both halves of that
// trade-off: the workaround keeps the rest of the pattern list alive, and the cost is
// a named set of unstyled regions rather than silence.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

void main() {
  setUp(uncompilablePatterns.clear);

  group('tolerant compilation', () {
    test('one bad pattern does not take down its siblings', () {
      const OnigurumaDartOnigLib lib = OnigurumaDartOnigLib();

      // The defect: a literal plus a nested negated POSIX class under `(?i)`.
      final OnigScanner scanner = lib.createOnigScanner(<String>[
        r'\bkeyword\b',
        r'(?i)[a[[:^ascii:]]]', // crashes the engine
        r'\d+',
      ]);

      final IOnigMatch? m = scanner.findNextMatchSync('keyword 42', 0, 0);
      expect(m, isNotNull, reason: 'the good patterns must still match');
      expect(m!.index, 0, reason: 'pattern 0 is `keyword`');

      // Index 2 (`\d+`) must still be reachable: the remapping from compiled
      // indices back to the caller's must not shift it by the dropped slot.
      final IOnigMatch? digit = scanner.findNextMatchSync('keyword 42', 8, 0);
      expect(digit, isNotNull);
      expect(digit!.index, 2,
          reason: 'the dropped pattern must not renumber the survivors');
      expect(digit.captureIndices.first.start, 8);
    });

    test('a dropped pattern is recorded once', () {
      const OnigurumaDartOnigLib lib = OnigurumaDartOnigLib();
      const String bad = r'(?i)[a[[:^ascii:]]]';

      lib.createOnigScanner(<String>[bad]);
      lib.createOnigScanner(<String>[bad, r'x']);

      expect(uncompilablePatterns, hasLength(1),
          reason: 'recompiling the same rule must not duplicate the record');
      expect(uncompilablePatterns.single, bad);
    });

    test('a wholly uncompilable list matches nothing', () {
      const OnigurumaDartOnigLib lib = OnigurumaDartOnigLib();
      final OnigScanner scanner =
          lib.createOnigScanner(<String>[r'(?i)[a[[:^ascii:]]]']);
      expect(scanner.findNextMatchSync('anything', 0, 0), isNull);
    });

    test('every valid pattern still compiles', () {
      const OnigurumaDartOnigLib lib = OnigurumaDartOnigLib();
      // Constructs that separated the engines: the ECMAScript `RegExp` Dart ships
      // rejects all of these, which is why an Oniguruma port is required.
      for (final String pattern in <String>[
        r'(?<=a)b', // lookbehind
        r'a*+b', // possessive quantifier
        r'(?>a+)b', // atomic group
        r'\Aabc', // absolute start
        r'abc\z', // absolute end
        r'a\Z',
        r'\h', // hex digit
        r'(?i)abc', // inline flag
        r'(?i:abc)', // scoped inline flag
        r'a(?#comment)b', // comment group
        r'\Ga', // match-start anchor
        r'[a-z&&[^aeiou]]', // class intersection
        r'\R', // any linebreak
        r'a\Kb', // match-start reset
        r'\X', // extended grapheme
        r'(?<name>a)\k<name>', // named group + backreference
        r'[[:alpha:]]', // POSIX class
      ]) {
        expect(
          () => lib.createOnigScanner(<String>[pattern]),
          returnsNormally,
          reason: 'Oniguruma syntax must compile: $pattern',
        );
      }
    });

    test('the documented defect is still present', () {
      // If a future oniguruma_dart fixes this, the test fails and the workaround can
      // be reconsidered rather than silently kept.
      const OnigurumaDartOnigLib lib = OnigurumaDartOnigLib();
      lib.createOnigScanner(<String>[r'(?i)[a[[:^ascii:]]]']);
      expect(uncompilablePatterns, isNotEmpty,
          reason: 'oniguruma_dart no longer drops this pattern — revisit the '
              'tolerant-compilation workaround in oniguruma_dart_onig_lib.dart');
    });
  });
}
