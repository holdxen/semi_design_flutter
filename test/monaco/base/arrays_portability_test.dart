// Portability checks for the VS Code base helpers mirrored by
// `lib/src/monaco/diff/diff_support.dart` and
// `lib/src/monaco/textbuffer/char_code.dart`, plus the cancellation token in
// `lib/src/monaco/language/language_features.dart`.
//
// Expected values come from `reference/upstream_base_reference.json`, captured
// by `reference/capture_upstream_base.mts` from the real VS Code 1.148.0
// sources (commit `bfbf12b35b9`) through `tsx`. None come from the Dart port.
//
// These are *subsets*, not the whole `src/vs/base` layer: the port only mirrors
// the members its own code reads. See `test/monaco/base/README.md` for the per-
// module status and the unported remainder.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff_support.dart' as base;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/char_code.dart' as tb;

const String _referencePath =
    'test/monaco/base/reference/upstream_base_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  if (!file.existsSync()) {
    fail('missing captured reference at $_referencePath');
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final Map<String, dynamic> arrays =
      reference['arrays'] as Map<String, dynamic>;
  final Map<String, dynamic> map = reference['map'] as Map<String, dynamic>;
  final Map<String, dynamic> charCode =
      reference['charCode'] as Map<String, dynamic>;
  final Map<String, dynamic> cancellation =
      reference['cancellation'] as Map<String, dynamic>;

  group('charCode', () {
    test('diff_support CharCode constants match upstream charCode.ts', () {
      final Map<String, int> expected = <String, int>{
        'Tab': base.CharCode.tab,
        'LineFeed': base.CharCode.lineFeed,
        'CarriageReturn': base.CharCode.carriageReturn,
        'Space': base.CharCode.space,
        'Comma': base.CharCode.comma,
        'Digit0': base.CharCode.digit0,
        'Digit9': base.CharCode.digit9,
        'Semicolon': base.CharCode.semicolon,
        'A': base.CharCode.upperA,
        'Z': base.CharCode.upperZ,
        'a': base.CharCode.lowerA,
        'z': base.CharCode.lowerZ,
      };
      for (final MapEntry<String, int> entry in expected.entries) {
        expect(
          entry.value,
          charCode[entry.key],
          reason: 'CharCode.${entry.key}',
        );
      }
      // `UTF8_BOM` is not ported into diff_support's subset (gap, not a claim).
      expect(charCode['UTF8_BOM'], 0xFEFF);
    });

    test('textbuffer CharCode subset matches upstream', () {
      expect(tb.CharCode.tab, charCode['Tab']);
      expect(tb.CharCode.lineFeed, charCode['LineFeed']);
      expect(tb.CharCode.carriageReturn, charCode['CarriageReturn']);
    });
  });

  group('arrays', () {
    test('forEachAdjacent agrees with upstream', () {
      final List<dynamic> expected = arrays['forEachAdjacent'] as List<dynamic>;
      final List<List<int?>> actual = <List<int?>>[];
      base.forEachAdjacent<int>(<int>[
        1,
        2,
        3,
      ], (int? a, int? b) => actual.add(<int?>[a, b]));
      expect(actual.length, expected.length);
      for (int i = 0; i < expected.length; i++) {
        final List<dynamic> e = expected[i] as List<dynamic>;
        expect(actual[i], <int?>[
          e[0] as int?,
          e[1] as int?,
        ], reason: 'adjacent pair $i');
      }
    });

    test('forEachWithNeighbors agrees with upstream', () {
      final List<dynamic> expected =
          arrays['forEachWithNeighbors'] as List<dynamic>;
      final List<List<int?>> actual = <List<int?>>[];
      base.forEachWithNeighbors<int>(
        <int>[1, 2, 3],
        (int? before, int element, int? after) =>
            actual.add(<int?>[before, element, after]),
      );
      expect(actual.length, expected.length);
      for (int i = 0; i < expected.length; i++) {
        final List<dynamic> e = expected[i] as List<dynamic>;
        expect(actual[i], <int?>[
          e[0] as int?,
          e[1] as int?,
          e[2] as int?,
        ], reason: 'neighbors triple $i');
      }
    });

    test('groupAdjacentBy agrees with upstream', () {
      final List<List<int>> groups = base.groupAdjacentBy<int>(<int>[
        1,
        2,
        4,
        5,
        7,
        8,
      ], (int a, int b) => b - a == 1);
      final List<dynamic> expected = arrays['groupAdjacentBy'] as List<dynamic>;
      expect(groups, hasLength(expected.length));
      for (int i = 0; i < expected.length; i++) {
        expect(groups[i], (expected[i] as List<dynamic>).cast<int>());
      }
    });

    test('pushMany agrees with upstream', () {
      final List<int> target = <int>[1, 2];
      base.pushMany<int>(target, <int>[3, 4]);
      expect(target, (arrays['pushMany'] as List<dynamic>).cast<int>());
    });

    test('equalsList agrees with upstream arrays.equals', () {
      for (final dynamic raw in arrays['equals'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final List<dynamic>? one = c['one'] as List<dynamic>?;
        final List<dynamic>? other = c['other'] as List<dynamic>?;
        expect(
          base.equalsList<dynamic>(one, other),
          c['expected'] as bool,
          reason: 'equals(${c['one']}, ${c['other']})',
        );
      }
    });

    test('numberComparator / compareBy / reverseOrder agree with upstream', () {
      final Map<String, dynamic> ordering =
          arrays['compareByReverseOrder'] as Map<String, dynamic>;
      final List<int> values = <int>[3, 1, 2];

      final List<int> ascending = values.toList()
        ..sort(base.compareBy<int, int>((int x) => x, base.numberComparator));
      expect(
        ascending,
        (ordering['sortedAscending'] as List<dynamic>).cast<int>(),
      );

      final List<int> descending = values.toList()
        ..sort(base.reverseOrder<int>(base.numberComparator));
      expect(
        descending,
        (ordering['sortedDescending'] as List<dynamic>).cast<int>(),
      );

      final Map<String, dynamic> numberComparator =
          arrays['numberComparator'] as Map<String, dynamic>;
      // `Comparator` only promises the sign: Upstream returns the raw difference
      // (`1 - 3 === -2`) while Dart's `num.compareTo` normalises to -1/0/1.
      int signOf(int value) => value < 0 ? -1 : (value > 0 ? 1 : 0);
      expect(
        signOf(base.numberComparator(1, 3)),
        signOf(numberComparator['negative'] as int),
      );
      expect(
        signOf(base.numberComparator(3, 1)),
        signOf(numberComparator['positive'] as int),
      );
      expect(base.numberComparator(2, 2), numberComparator['zero']);
    });

    test('monotonous searches agree with upstream', () {
      final List<int> monotone = <int>[1, 3, 5, 7, 9];
      for (final dynamic raw
          in arrays['findLastIdxMonotonous'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final bool Function(int) predicate = switch (c['label'] as String) {
          'item < 0' => (int item) => item < 0,
          'item <= 1' => (int item) => item <= 1,
          'item < 3' => (int item) => item < 3,
          'item < 6' => (int item) => item < 6,
          'item < 10' => (int item) => item < 10,
          _ => throw StateError('unknown predicate ${c['label']}'),
        };
        expect(
          base.findLastIdxMonotonous(monotone, predicate),
          c['findLastIdxMonotonous'],
        );
        expect(
          base.findFirstIdxMonotonousOrArrLen(monotone, predicate),
          c['findFirstIdxMonotonousOrArrLen'],
        );
        expect(
          base.findLastMonotonous(monotone, predicate),
          c['findLastMonotonous'],
        );
        expect(
          base.findFirstMonotonous(monotone, predicate),
          c['findFirstMonotonous'],
        );
      }

      for (final dynamic raw
          in arrays['findLastIdxMonotonousStartEnd'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final int startIdx = c['startIdx'] as int;
        final int endIdxEx = c['endIdxEx'] as int;
        expect(
          base.findLastIdxMonotonous(
            monotone,
            (int item) => item < 6,
            startIdx,
            endIdxEx,
          ),
          c['findLastIdxMonotonous'],
          reason: 'startIdx=$startIdx endIdxEx=$endIdxEx',
        );
        expect(
          base.findFirstIdxMonotonousOrArrLen(
            monotone,
            (int item) => item < 6,
            startIdx,
            endIdxEx,
          ),
          c['findFirstIdxMonotonousOrArrLen'],
          reason: 'startIdx=$startIdx endIdxEx=$endIdxEx',
        );
      }
    });

    test('checkAdjacentItems agrees with upstream', () {
      for (final dynamic raw in arrays['checkAdjacentItems'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final List<int> items = (c['items'] as List<dynamic>).cast<int>();
        expect(
          base.checkAdjacentItems<int>(items, (int a, int b) => b - a == 1),
          c['expected'] as bool,
          reason: 'items=${c['items']}',
        );
      }
    });
  });

  group('map.SetMap', () {
    test('add / delete / forEach / get agree with upstream', () {
      final Map<String, dynamic> expected =
          map['afterMutations'] as Map<String, dynamic>;
      final base.SetMap<int, String> setMap = base.SetMap<int, String>();
      setMap.add(1, 'a');
      setMap.add(1, 'b');
      setMap.add(2, 'c');
      setMap.delete(1, 'a');
      setMap.delete(2, 'c');
      setMap.delete(3, 'x');

      final List<String> forEachValues = <String>[];
      setMap.forEach(1, forEachValues.add);
      expect(forEachValues, (expected['forEachValues'] as List<dynamic>));
      expect(setMap.get(1).toList(), (expected['getKey1'] as List<dynamic>));
      expect(setMap.get(3), isEmpty);
    });
  });

  group('cancellation', () {
    test('CancellationTokenSource state transitions match upstream', () {
      final CancellationTokenSource source = CancellationTokenSource();
      expect(source.token.isCancelled, cancellation['beforeCancel']);
      source.cancel();
      expect(source.token.isCancelled, cancellation['afterCancel']);
      expect(() => source.token.throwIfCancelled(), throwsStateError);
    });

    test('not-yet-cancelled token does not throw', () {
      final CancellationTokenSource source = CancellationTokenSource();
      expect(() => source.token.throwIfCancelled(), returnsNormally);
    });

    test('upstream static tokens are not ported (documented gap)', () {
      // Upstream exposes `CancellationToken.None` / `.Cancelled`; Dart has no
      // static tokens. The captured values pin what the gap is.
      expect(cancellation['noneIsCancellationRequested'], isFalse);
      expect(cancellation['cancelledIsCancellationRequested'], isTrue);
    });
  });
}
