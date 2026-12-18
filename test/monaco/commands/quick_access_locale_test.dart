// `localeCompare` port for the quick access provider ordering (MON-F-46).
//
// Upstream sorts with `String.prototype.localeCompare`:
//   * `helpQuickAccess.ts` `getQuickAccessProviders`:
//       .sort((providerA, providerB) => providerA.prefix.localeCompare(providerB.prefix))
//   * `commandsQuickAccess.ts`: `commandPickA.label.localeCompare(commandPickB.label)`
//     (the "both never used, sort by name" tie and the equal-TF-IDF tie)
//   * `gotoSymbolQuickAccess.ts` `compareByKindAndScore`:
//       kindA.localeCompare(kindB)
// `localeCompare()` without a locales argument uses the runtime's default
// collator (ICU in V8/Node and in Chrome/Firefox). Dart has no locale
// collation and this package has no `intl` dependency, so
// `quick_access.dart` implements the needed subset. Every expectation below
// was produced by `String.prototype.localeCompare` itself (Node 22 / ICU
// default collation), so the port is pinned to real upstream behaviour rather
// than to the author's guess.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';

/// `[a, b, expected sign of a.localeCompare(b)]`, all read off ICU.
const List<(String, String, int)> _icuSigns = <(String, String, int)>[
  // Variables (space/punctuation/symbols) before digits before letters.
  (' ', '~', -1),
  ('_', 'a', -1),
  ('>', 'a', -1),
  ('@', '0', -1),
  ('?', '@', -1),
  (':', '@', -1),
  ('@', '>', -1),
  ('>', '@', 1),
  ('…', '@', -1),
  ('\$', '@', 1),
  ('#', '%', -1),
  // Within the variable table (ICU's, not the code-unit order).
  ('-', ',', -1),
  (',', ':', -1),
  (':', '!', -1),
  ('!', '?', -1),
  ('?', '.', -1),
  ('.', '…', -1),
  ("'", '"', -1),
  ('(', ')', -1),
  ('[', ']', -1),
  ('{', '}', -1),
  ('@', '*', -1),
  ('*', '/', -1),
  ('/', '&', -1),
  ('&', '#', -1),
  ('#', '%', -1),
  ('%', '`', -1),
  ('`', '^', -1),
  ('^', '+', -1),
  ('+', '<', -1),
  ('<', '=', -1),
  ('=', '>', -1),
  ('>', '|', -1),
  ('|', '~', -1),
  ('~', '\$', -1),
  ('\$', '0', -1),
  // Digits.
  ('0', '1', -1),
  ('9', '10', 1),
  ('0', 'a', -1),
  ('9', 'A', -1),
  // Latin letters: case is tertiary, accents follow the base letter.
  ('a', 'B', -1),
  ('abc', 'AbD', -1),
  ('a', 'á', -1),
  ('á', 'b', -1),
  ('é', 'a', 1),
  ('Á', 'z', -1),
  ('z', '中', -1),
  ('中', 'a', 1),
  // Equal strings.
  ('a', 'a', 0),
  ('abc', 'abc', 0),
  ('', '', 0),
  ('', 'a', -1),
];

void main() {
  group('localeCompare matches ICU for the call sites that use it', () {
    test('sign agrees with String.prototype.localeCompare', () {
      final List<String> mismatches = <String>[];
      for (final (String a, String b, int expected) in _icuSigns) {
        final int got = localeCompare(a, b).sign;
        if (got != expected) {
          mismatches.add(
            'localeCompare("$a", "$b") = $got, ICU says $expected',
          );
        }
      }
      expect(mismatches, isEmpty);
    });

    test('is antisymmetric and reflexive on the sample set', () {
      for (final (String a, String b, _) in _icuSigns) {
        expect(localeCompare(a, b).sign, -localeCompare(b, a).sign);
        expect(localeCompare(a, a), 0);
      }
    });

    test('Dart String.compareTo would order ":" "@" ">" differently', () {
      // The reason for the port: code-unit order puts '>' (U+003E) before
      // '@' (U+0040), ICU puts '@' before '>'; and it sorts '…' (U+2026)
      // after every ASCII prefix.
      expect('>'.compareTo('@'), lessThan(0));
      expect(localeCompare('@', '>'), lessThan(0));
      expect('…'.compareTo('@'), greaterThan(0));
      expect(localeCompare('…', '@'), lessThan(0));
      expect('Á'.compareTo('z'), greaterThan(0));
      expect(localeCompare('Á', 'z'), lessThan(0));
    });

    test('the standalone provider prefixes sort like upstream', () {
      // Values read off `['', '::', ':', '@', '>'].sort((a, b) => a.localeCompare(b))`.
      final List<String> prefixes = <String>['', '::', ':', '@', '>']
        ..sort(localeCompare);
      expect(prefixes, <String>['', ':', '::', '@', '>']);
    });

    test('command labels sort case-insensitively before case', () {
      // `commandsQuickAccess.ts` ties on `label.localeCompare(label)`.
      // ICU (Node 22): `['Undo', 'undo', 'Redo', 'redo'].sort(localeCompare)`
      // is `['redo', 'Redo', 'undo', 'Undo']` — lowercase before uppercase.
      final List<String> labels = <String>['Undo', 'undo', 'Redo', 'redo']
        ..sort(localeCompare);
      expect(labels, <String>['redo', 'Redo', 'undo', 'Undo']);
    });

    test(
      'symbol kind group labels sort like upstream getQuickAccessProviders',
      () {
        // `gotoSymbolQuickAccess.ts` `compareByKindAndScore` compares the NLS
        // kind labels (see `symbolKindGroupLabel` in document_symbol.dart).
        final List<String> kinds = <String>[
          'variables',
          'classes',
          'enumeration members',
          'enumerations',
          'constants',
        ]..sort(localeCompare);
        expect(kinds, <String>[
          'classes',
          'constants',
          'enumeration members',
          'enumerations',
          'variables',
        ]);
      },
    );
  });
}
