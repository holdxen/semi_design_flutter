// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/indentFold.test.ts
// @bfbf12b
// Translated 1:1. The single `Limit by indent` case and all 11 assertLimit
// groups preserved. createTextModel (pending) is replaced by a minimal model
// double, identical in shape to foldingRanges.test.dart's.
// ---------------------------------------------------------------------------

import '../../browser/folding.dart' show FoldingLimitReporter;
import '../../browser/folding_ranges.dart' show FoldingRegions;
import '../../browser/indent_range_provider.dart'
    show
        ITextModelForIndentRanges,
        ITextModelOptionsForIndentRanges,
        computeRanges;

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

class _FakeOptions implements ITextModelOptionsForIndentRanges {
  _FakeOptions(this.tabSize);
  @override
  final int tabSize;
}

class FakeTextModel implements ITextModelForIndentRanges {
  FakeTextModel(String text) : _lines = text.split('\n');
  final List<String> _lines;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  String getLanguageId() => 'plaintext';

  @override
  ITextModelOptionsForIndentRanges getOptions() => _FakeOptions(4);
}

class _LimitReporter implements FoldingLimitReporter {
  _LimitReporter(this.limit);
  @override
  final int limit;
  Object? reported = false;
  @override
  void update(int computed, Object? limited) {
    reported = limited;
  }
}

/// 1:1: `test('Limit by indent')`
void testLimitByIndent() {
  const List<String> lines = <String>[
    'A',
    '  A',
    '  A',
    '    A',
    '      A',
    '    A',
    '      A',
    '      A',
    '         A',
    '      A',
    '         A',
    '  A',
    '              A',
    '                 A',
    'A',
    '  A',
  ];

  final IndentRange r1 = r(1, 14); // 0
  final IndentRange r2 = r(3, 11); // 1
  final IndentRange r3 = r(4, 5); // 2
  final IndentRange r4 = r(6, 11); // 2
  final IndentRange r5 = r(8, 9); // 3
  final IndentRange r6 = r(10, 11); // 3
  final IndentRange r7 = r(12, 14); // 1
  final IndentRange r8 = r(13, 14); // 4
  final IndentRange r9 = r(15, 16); // 0

  final FakeTextModel model = FakeTextModel(lines.join('\n'));

  void assertLimit(
      int maxEntries, List<IndentRange> expectedRanges, String message) {
    final _LimitReporter reporter = _LimitReporter(maxEntries);
    final FoldingRegions indentRanges =
        computeRanges(model, true, null, reporter);
    assert(indentRanges.length <= maxEntries, 'max $message');
    final List<IndentRange> actual = <IndentRange>[];
    for (int i = 0; i < indentRanges.length; i++) {
      actual.add(
          IndentRange(indentRanges.getStartLineNumber(i), indentRanges.getEndLineNumber(i)));
    }
    assert(_listEquals(actual, expectedRanges),
        '$message: expected $expectedRanges, got $actual');
    final Object? expectedLimited = (9 <= maxEntries) ? false : maxEntries;
    assert(reporter.reported == expectedLimited,
        'limited: expected $expectedLimited, got ${reporter.reported}');
  }

  assertLimit(1000,
      <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r8, r9], '1000');
  assertLimit(9, <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r8, r9], '9');
  assertLimit(8, <IndentRange>[r1, r2, r3, r4, r5, r6, r7, r9], '8');
  assertLimit(7, <IndentRange>[r1, r2, r3, r4, r5, r7, r9], '7');
  assertLimit(6, <IndentRange>[r1, r2, r3, r4, r7, r9], '6');
  assertLimit(5, <IndentRange>[r1, r2, r3, r7, r9], '5');
  assertLimit(4, <IndentRange>[r1, r2, r7, r9], '4');
  assertLimit(3, <IndentRange>[r1, r2, r9], '3');
  assertLimit(2, <IndentRange>[r1, r9], '2');
  assertLimit(1, <IndentRange>[r1], '1');
  assertLimit(0, <IndentRange>[], '0');
}

bool _listEquals(List<IndentRange> a, List<IndentRange> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void runAll() => testLimitByIndent();
