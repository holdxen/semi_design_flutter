// Match-range helpers for quick access label highlighting, MON-F-45.
//
// Derived from upstream `src/vs/base/test/common/filters.test.ts`
// (`matchesBaseContiguousSubString` / `WordFilter` cases): upstream
// `AbstractCommandsQuickAccessProvider` filters with
// `or(matchesBaseContiguousSubString, matchesWords)` and forwards
// `highlights.label`, so the same expectations must hold here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_match.dart';

void _filterOk(
  List<MonacoCommandMatch>? Function(String, String) filter,
  String word,
  String target,
  List<MonacoCommandMatch> expected,
) {
  final List<MonacoCommandMatch>? matches = filter(word, target);
  expect(matches, isNotNull, reason: '$word should match $target');
  expect(matches, expected, reason: '$word vs $target');
}

void main() {
  group('matchesBaseContiguousSubString', () {
    // Upstream normalizes accents and case (`tryNormalizeToBase`).
    test('finds one contiguous range', () {
      _filterOk(matchesBaseContiguousSubString, 'cela', 'cancelAnimationFrame()', <MonacoCommandMatch>[
        const MonacoCommandMatch(3, 7),
      ]);
      _filterOk(matchesBaseContiguousSubString, 'cafe', 'café', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 4),
      ]);
      _filterOk(matchesBaseContiguousSubString, 'cafe', 'caféBar', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 4),
      ]);
      _filterOk(matchesBaseContiguousSubString, 'resume', 'résumé', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 6),
      ]);
      _filterOk(matchesBaseContiguousSubString, 'naive', 'naïve', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 5),
      ]);
      _filterOk(matchesBaseContiguousSubString, 'aeou', 'àéöü', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 4),
      ]);
    });

    test('rejects a substring that does not occur', () {
      expect(matchesBaseContiguousSubString('zzz', 'cancelAnimationFrame()'), isNull);
      expect(matchesBaseContiguousSubString('Animation', 'cancelAnimationFrame()'), isNotNull);
    });

    test('an empty filter yields no ranges', () {
      expect(matchesBaseContiguousSubString('', 'anything'), isEmpty);
    });
  });

  group('matchesWords', () {
    // Upstream `WordFilter` cases.
    test('matches whole words, prefixes and single characters', () {
      _filterOk(matchesWords, 'alpha', 'alpha', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 5),
      ]);
      _filterOk(matchesWords, 'alpha', 'alphasomething', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 5),
      ]);
      expect(matchesWords('alpha', 'alp'), isNull);
      _filterOk(matchesWords, 'a', 'alpha', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
      ]);
      expect(matchesWords('x', 'alpha'), isNull);
      _filterOk(matchesWords, 'A', 'alpha', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
      ]);
      _filterOk(matchesWords, 'AlPh', 'alPHA', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 4),
      ]);
      // Upstream asserts this matches without pinning the ranges (the
      // separator between the words is part of one merged range).
      expect(matchesWords('Debug Console', 'Open: Debug Console'), isNotNull);
    });

    test('skips word boundaries for word initials', () {
      _filterOk(matchesWords, 'gp', 'Git: Pull', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
        const MonacoCommandMatch(5, 6),
      ]);
      _filterOk(matchesWords, 'g p', 'Git: Pull', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
        const MonacoCommandMatch(5, 6),
      ]);
      _filterOk(matchesWords, 'gipu', 'Git: Pull', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 2),
        const MonacoCommandMatch(5, 7),
      ]);
      _filterOk(matchesWords, 'gp', 'Category: Git: Pull', <MonacoCommandMatch>[
        const MonacoCommandMatch(10, 11),
        const MonacoCommandMatch(15, 16),
      ]);
      expect(matchesWords('it', 'Git: Pull'), isNull);
      expect(matchesWords('ll', 'Git: Pull'), isNull);
    });

    test('treats word separators as one equivalence class', () {
      _filterOk(matchesWords, 'foo bar', 'foo-bar', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 3),
        const MonacoCommandMatch(4, 7),
      ]);
      _filterOk(matchesWords, 'foo-bar', 'foo bar', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 3),
        const MonacoCommandMatch(4, 7),
      ]);
      _filterOk(matchesWords, '.', ':', <MonacoCommandMatch>[]);
      _filterOk(matchesWords, '.', '.', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
      ]);
      _filterOk(matchesWords, 'C++', 'C/C++: command', <MonacoCommandMatch>[
        const MonacoCommandMatch(2, 5),
      ]);
    });

    test('case and accents are ignored', () {
      _filterOk(matchesWords, 'öäk', 'Öhm: Älles Klar', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 1),
        const MonacoCommandMatch(5, 6),
        const MonacoCommandMatch(11, 12),
      ]);
      _filterOk(matchesWords, 'git プル', 'git: プル', <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 3),
        const MonacoCommandMatch(5, 7),
      ]);
    });
  });

  group('commandHighlightRanges', () {
    test('merges term ranges for a label query', () {
      final List<MonacoCommandMatch> matches = commandHighlightRanges(
        <String>['undo'],
        'cursor undo',
      );
      expect(matches, <MonacoCommandMatch>[
        const MonacoCommandMatch(7, 11),
      ]);
    });

    test('adjacent ranges merge into one highlight', () {
      // `transform` and `To` are adjacent words; no whitespace is highlighted.
      final List<MonacoCommandMatch> matches = commandHighlightRanges(
        <String>['transform', 'to'],
        'transform to uppercase',
      );
      expect(matches, <MonacoCommandMatch>[
        const MonacoCommandMatch(0, 9),
        const MonacoCommandMatch(10, 12),
      ]);
    });

    test('terms that only match aliases contribute no label range', () {
      final List<MonacoCommandMatch> matches = commandHighlightRanges(
        <String>['command', 'palette'],
        '显示并运行命令',
      );
      expect(matches, isEmpty);
    });
  });
}
