// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/syntaxFold.test.ts
// @bfbf12b
// Translated 1:1. The single `Limit by nesting level` case, all 11 assertLimit
// groups and every expected range preserved.
//
// Scope note: createTextModel (still pending) is replaced by a minimal model
// double; CancellationToken.none is the ported cancellation.dart instance.
// ---------------------------------------------------------------------------

import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../browser/folding.dart' show FoldingLimitReporter;
import '../../browser/folding_ranges.dart' show FoldingRegions;
import '../../browser/syntax_range_provider.dart'
    show
        FoldingContext,
        FoldingRangeCarrier,
        FoldingRangeProvider,
        ITextModelForSyntaxRanges,
        SyntaxRangeProvider;

/// 1:1: `interface IndentRange`
class IndentRange {
  IndentRange(this.start, this.end);
  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is IndentRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '($start,$end)';
}

/// 1:1: `function r(start, end): IndentRange`
IndentRange r(int start, int end) => IndentRange(start, end);

/// Minimal model double (replaces createTextModel).
class _FakeSyntaxModel implements ITextModelForSyntaxRanges {
  _FakeSyntaxModel(String text) : _lineCount = text.split('\n').length;

  final int _lineCount;
  bool disposed = false;

  @override
  int getLineCount() => _lineCount;

  @override
  bool isDisposed() => disposed;
}

/// 1:1: `class TestFoldingRangeProvider implements FoldingRangeProvider`
class TestFoldingRangeProvider implements FoldingRangeProvider {
  TestFoldingRangeProvider(this.model, this.ranges);

  final ITextModelForSyntaxRanges model;
  final List<IndentRange> ranges;

  @override
  Future<List<FoldingRangeCarrier>?> provideFoldingRanges(
      ITextModelForSyntaxRanges model, FoldingContext context,
      CancellationToken token) {
    if (identical(model, this.model)) {
      return Future<List<FoldingRangeCarrier>?>.value(ranges
          .map((IndentRange i) =>
              FoldingRangeCarrier(start: i.start, end: i.end))
          .toList());
    }
    return Future<List<FoldingRangeCarrier>?>.value(null);
  }

  @override
  Object? get onDidChange => null; // typeof !== 'function' in the source test
}

class _TestLimitReporter implements FoldingLimitReporter {
  _TestLimitReporter(this.limit);
  @override
  final int limit;
  Object? reported = false;
  @override
  void update(int computed, Object? limited) {
    reported = limited;
  }
}

/// 1:1: `test('Limit by nesting level')`
Future<void> testLimitByNestingLevel() async {
  const List<String> lines = <String>[
    '{',
    '  A',
    '  {',
    '    {',
    '      B',
    '    }',
    '    {',
    '      A',
    '      {',
    '         A',
    '      }',
    '      {',
    '        {',
    '          {',
    '             A',
    '          }',
    '        }',
    '      }',
    '    }',
    '  }',
    '}',
    '{',
    '  A',
    '}',
  ];

  final IndentRange r1 = r(1, 20); // 0
  final IndentRange r2 = r(3, 19); // 1
  final IndentRange r3 = r(4, 5); // 2
  final IndentRange r4 = r(7, 18); // 2
  final IndentRange r5 = r(9, 10); // 3
  final IndentRange r6 = r(12, 17); // 4
  final IndentRange r7 = r(13, 16); // 5
  final IndentRange r8 = r(14, 15); // 6
  final IndentRange r9 = r(22, 23); // 0

  final _FakeSyntaxModel model = _FakeSyntaxModel(lines.join('\n'));
  final List<IndentRange> ranges = <IndentRange>[
    r1, r2, r3, r4, r5, r6, r7, r8, r9,
  ];
  final List<TestFoldingRangeProvider> providers = <TestFoldingRangeProvider>[
    TestFoldingRangeProvider(model, ranges),
  ];

  Future<void> assertLimit(
      int maxEntries, List<IndentRange> expectedRanges, String message) async {
    final _TestLimitReporter foldingRangesLimit =
        _TestLimitReporter(maxEntries);
    final SyntaxRangeProvider syntaxRangeProvider = SyntaxRangeProvider(
      model,
      providers,
      () {},
      foldingRangesLimit,
      null,
    );
    try {
      final FoldingRegions? indentRanges = await syntaxRangeProvider
          .compute(CancellationToken.none) as FoldingRegions?;
      final List<IndentRange> actual = <IndentRange>[];
      if (indentRanges != null) {
        for (int i = 0; i < indentRanges.length; i++) {
          actual.add(IndentRange(
              indentRanges.getStartLineNumber(i),
              indentRanges.getEndLineNumber(i)));
        }
        final Object? expectedLimited =
            (9 <= maxEntries) ? false : maxEntries;
        assert(foldingRangesLimit.reported == expectedLimited,
            'limited: expected $expectedLimited, got ${foldingRangesLimit.reported}');
      }
      assert(_listEquals(actual, expectedRanges),
          '$message: expected $expectedRanges, got $actual');
    } finally {
      syntaxRangeProvider.dispose();
    }
  }

  await assertLimit(1000, <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r8, r9],
      '1000');
  await assertLimit(
      9, <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r8, r9], '9');
  await assertLimit(
      8, <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r9], '8');
  await assertLimit(7, <IndentRange>[r1, r2, r3, r4, r5, r6, r9], '7');
  await assertLimit(6, <IndentRange>[r1, r2, r3, r4, r5, r9], '6');
  await assertLimit(5, <IndentRange>[r1, r2, r3, r4, r9], '5');
  await assertLimit(4, <IndentRange>[r1, r2, r3, r9], '4');
  await assertLimit(3, <IndentRange>[r1, r2, r9], '3');
  await assertLimit(2, <IndentRange>[r1, r9], '2');
  await assertLimit(1, <IndentRange>[r1], '1');
  await assertLimit(0, <IndentRange>[], '0');
}

bool _listEquals(List<IndentRange> a, List<IndentRange> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> runAll() => testLimitByNestingLevel();
