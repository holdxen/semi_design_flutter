// Differential tests for `MonacoCollator` against Node's `Intl.Collator`.
//
// Expected values in this file were captured from Node v26.11.1 on macOS with
// the default collator (`new Intl.Collator()`, which resolves to
// `locale: 'en-US', usage: 'sort', sensitivity: 'variant', caseFirst: 'false',
// numeric: false, ignorePunctuation: false`). They are transcribed verbatim,
// including the stable order of canonically/equivalent strings.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/collation.dart';

List<String> stableSort(
  List<String> values,
  int Function(String, String) compare,
) {
  final List<({int index, String value})> indexed = <({int index, String value})>[
    for (int i = 0; i < values.length; i++) (index: i, value: values[i]),
  ];
  indexed.sort((({int index, String value}) a, ({int index, String value}) b) {
    final int result = compare(a.value, b.value);
    if (result != 0) return result;
    return a.index.compareTo(b.index);
  });
  return <String>[for (final ({int index, String value}) entry in indexed) entry.value];
}

void main() {
  const MonacoCollator collator = MonacoCollator();

  group('Intl.Collator default (en-US, sensitivity variant)', () {
    test('case: lowercase before uppercase, tertiary ordering', () {
      expect(
        stableSort(
          <String>['a', 'A', 'b', 'B', 'aa', 'aA', 'Aa', 'AA'],
          collator.compare,
        ),
        <String>['a', 'A', 'aa', 'aA', 'Aa', 'AA', 'b', 'B'],
      );
    });

    test('accents are secondary; base letters are primary', () {
      expect(
        stableSort(
          <String>[
            'e', 'é', 'E', 'É', 'è', 'f', 'ä', 'z', 'å', 'ø', 'o', 'ö', 'œ',
            'oe', 'æ', 'ae', 'ß', 'ss',
          ],
          collator.compare,
        ),
        <String>[
          'å', 'ä', 'ae', 'æ', 'e', 'E', 'é', 'É', 'è', 'f', 'o', 'ö', 'ø',
          'oe', 'œ', 'ss', 'ß', 'z',
        ],
      );
    });

    test('punctuation and symbols primary order', () {
      expect(
        stableSort(
          <String>[
            ' ', '_', '-', '–', '—', ',', ';', ':', '!', '?', '.', '…', "'",
            '’', '"', '“', '”', '(', ')', '[', ']', '{', '}', '@', '*', '/',
            r'\', '&', '#', '%', '`', '^', '°', '©', '+', '±', '÷', '×', '<',
            '=', '>', '|', '~', r'$', '£', '¥', '€', '0', '1', '9', 'a', 'z',
          ],
          collator.compare,
        ),
        <String>[
          ' ', '_', '-', '–', '—', ',', ';', ':', '!', '?', '.', '…', "'",
          '’', '"', '“', '”', '(', ')', '[', ']', '{', '}', '@', '*', '/',
          r'\', '&', '#', '%', '`', '^', '°', '©', '+', '±', '÷', '×', '<',
          '=', '>', '|', '~', r'$', '£', '¥', '€', '0', '1', '9', 'a', 'z',
        ],
      );
    });

    test('numeric: false (lexicographic digit comparison)', () {
      expect(
        stableSort(
          <String>['a10', 'a2', 'a1', 'a', 'A'],
          collator.compare,
        ),
        <String>['a', 'A', 'a1', 'a10', 'a2'],
      );
    });

    test('prefix and punctuation ordering', () {
      expect(
        stableSort(
          <String>['a', 'a!', 'a ', 'ab', 'a b', 'a-b', 'a_b', 'a.b', 'a1'],
          collator.compare,
        ),
        <String>['a', 'a ', 'a b', 'a_b', 'a-b', 'a!', 'a.b', 'a1', 'ab'],
      );
    });

    test('words with mixed case and accents', () {
      expect(
        stableSort(
          <String>[
            'apple', 'Apple', 'APPLE', 'apples', 'ápple', 'banana', 'Banana',
            'BANANA', 'Äpfel', 'apfel',
          ],
          collator.compare,
        ),
        <String>[
          'apfel', 'Äpfel', 'apple', 'Apple', 'APPLE', 'ápple', 'apples',
          'banana', 'Banana', 'BANANA',
        ],
      );
    });

    test('ligatures expand at primary and sort after their expansion', () {
      expect(
        stableSort(
          <String>['ae', 'æ', 'aé', 'af', 'ss', 'ß', 'sš', 'oe', 'œ', 'oé'],
          collator.compare,
        ),
        <String>['ae', 'aé', 'æ', 'af', 'oe', 'oé', 'œ', 'ss', 'sš', 'ß'],
      );
    });

    test('whitespace: tab < spaces (more spaces first) < other whitespace', () {
      expect(
        stableSort(
          <String>['\tfoo', ' foo', 'foo', '    foo', '\u00A0foo'],
          collator.compare,
        ),
        <String>['\tfoo', '    foo', ' foo', '\u00A0foo', 'foo'],
      );
    });

    test('canonical equivalence: precomposed and decomposed accents tie', () {
      expect(collator.compare('é', 'e\u0301'), 0);
      expect(collator.compare('e', 'é'), lessThan(0));
      expect(collator.compare('é', 'è'), lessThan(0));
      expect(
        stableSort(
          <String>['é', 'e\u0301', 'è', 'e', 'f'],
          collator.compare,
        ),
        <String>['e', 'é', 'e\u0301', 'è', 'f'],
      );
    });

    test('CJK code point order and script order', () {
      expect(
        stableSort(
          <String>['中文', '中', '文', 'abc', 'z', 'é', '1', '中a', 'a中'],
          collator.compare,
        ),
        <String>['1', 'abc', 'a中', 'é', 'z', '中', '中a', '中文', '文'],
      );
    });

    test('currency symbols sort before digits', () {
      expect(
        stableSort(
          <String>['€', r'$', '£', '¥', '0', '9', 'a', 'A'],
          collator.compare,
        ),
        <String>[r'$', '£', '¥', '€', '0', '9', 'a', 'A'],
      );
    });

    test('compare is antisymmetric and transitive on a mixed corpus', () {
      final List<String> corpus = <String>[
        'a', 'A', 'á', 'Á', 'b', 'B', 'æ', 'ae', 'é', 'e', 'e\u0301', '中',
        '中a', '中文', 'z', 'Z', 'ä', 'å', 'ø', 'oe', 'œ', 'ss', 'ß', '-',
        '_', ' ', '\t', '1', '10', '2',
      ];
      for (final String x in corpus) {
        for (final String y in corpus) {
          final int xy = collator.compare(x, y);
          final int yx = collator.compare(y, x);
          expect(xy == 0 ? yx == 0 : xy == -yx, isTrue, reason: '$x vs $y');
        }
      }
      final List<String> sorted = stableSort(corpus, collator.compare);
      for (int i = 0; i + 1 < sorted.length; i++) {
        expect(
          collator.compare(sorted[i], sorted[i + 1]),
          lessThanOrEqualTo(0),
          reason: '${sorted[i]} <= ${sorted[i + 1]}',
        );
      }
    });
  });

  group('Intl.Collator options', () {
    test('sensitivity: base ignores case and accents', () {
      final MonacoCollator base = MonacoCollator(
        sensitivity: MonacoCollationSensitivity.base,
      );
      const List<String> input = <String>[
        'a', 'A', 'á', 'Á', 'b', 'B', 'æ', 'ae', 'é', 'e', 'e\u0301',
      ];
      expect(
        stableSort(input, base.compare),
        <String>['a', 'A', 'á', 'Á', 'æ', 'ae', 'b', 'B', 'é', 'e', 'e\u0301'],
      );
    });

    test('sensitivity: accent ignores case but honours accents', () {
      final MonacoCollator accent = MonacoCollator(
        sensitivity: MonacoCollationSensitivity.accent,
      );
      const List<String> input = <String>[
        'a', 'A', 'á', 'Á', 'b', 'B', 'æ', 'ae', 'é', 'e', 'e\u0301',
      ];
      expect(
        stableSort(input, accent.compare),
        <String>['a', 'A', 'á', 'Á', 'ae', 'æ', 'b', 'B', 'e', 'é', 'e\u0301'],
      );
    });

    test('sensitivity: case ignores accents but honours case', () {
      final MonacoCollator caseSensitive = MonacoCollator(
        sensitivity: MonacoCollationSensitivity.caseSensitivity,
      );
      const List<String> input = <String>[
        'a', 'A', 'á', 'Á', 'b', 'B', 'æ', 'ae', 'é', 'e', 'e\u0301',
      ];
      expect(
        stableSort(input, caseSensitive.compare),
        <String>['a', 'á', 'A', 'Á', 'æ', 'ae', 'b', 'B', 'é', 'e', 'e\u0301'],
      );
    });

    test('caseFirst: upper sorts uppercase first (tertiary)', () {
      final MonacoCollator upper = MonacoCollator(
        caseFirst: MonacoCaseFirst.upper,
      );
      expect(
        stableSort(
          <String>['a', 'A', 'b', 'B', 'aA', 'Aa', 'AA'],
          upper.compare,
        ),
        <String>['A', 'a', 'AA', 'Aa', 'aA', 'B', 'b'],
      );
    });

    test('caseFirst: lower matches the en-US default', () {
      final MonacoCollator lower = MonacoCollator(
        caseFirst: MonacoCaseFirst.lower,
      );
      expect(
        stableSort(
          <String>['a', 'A', 'b', 'B', 'aA', 'Aa', 'AA'],
          lower.compare,
        ),
        <String>['a', 'A', 'aA', 'Aa', 'AA', 'b', 'B'],
      );
    });
  });
}
