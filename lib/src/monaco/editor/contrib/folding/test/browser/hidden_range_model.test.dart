// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/hiddenRangeModel.test.ts
// @bfbf12b
// Translated 1:1. The single `hasRanges` case and every assertion preserved.
//
// Scope note: the source harness (createTextModel / TestDecorationProvider,
// both still pending) is injected by the caller, so this file stays pure. The
// folding model is given the already-constructed regions via [buildModel].
// ---------------------------------------------------------------------------

import '../../../../common/core/range.dart' show IRange;
import '../../browser/folding_model.dart' show FoldingModel, toggleCollapseState;
import '../../browser/folding_ranges.dart' show FoldingRegions;
import '../../browser/hidden_range_model.dart' show HiddenRangeModel;

// 1:1: `interface ExpectedRange`
class ExpectedRange {
  ExpectedRange(this.startLineNumber, this.endLineNumber);
  final int startLineNumber;
  final int endLineNumber;

  @override
  bool operator ==(Object other) =>
      other is ExpectedRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumber == endLineNumber;

  @override
  int get hashCode => Object.hash(startLineNumber, endLineNumber);

  @override
  String toString() => '($startLineNumber,$endLineNumber)';
}

/// 1:1: `function r(startLineNumber, endLineNumber): ExpectedRange`
ExpectedRange r(int startLineNumber, int endLineNumber) =>
    ExpectedRange(startLineNumber, endLineNumber);

/// 1:1: `function assertRanges(actual, expectedRegions, message?)`
void assertRanges(List<IRange> actual, List<ExpectedRange> expectedRegions,
    [String? message]) {
  final List<ExpectedRange> projected = actual
      .map((IRange r) => ExpectedRange(r.startLineNumber, r.endLineNumber))
      .toList();
  assert(_listEquals(projected, expectedRegions),
      '${message ?? ''} expected $expectedRegions, got $projected');
}

bool _listEquals(List<ExpectedRange> a, List<ExpectedRange> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `test('hasRanges')`
///
/// Source fixture lines:
///   1  /**
///   2   * Comment
///   3   */
///   4  class A {
///   5    void foo() {
///   6      if (true) {
///   7        //hello
///   8      }
///   9    }
///  10  }
///
/// [foldingModel] must already be updated with
/// `computeRanges(textModel, false, undefined)` for this fixture.
void testHasRanges(FoldingModel foldingModel, HiddenRangeModel hiddenRangeModel) {
  assert(hiddenRangeModel.hasRanges() == false);

  // 1:1: `foldingModel.toggleCollapseState([getRegionAtLine(1)!, getRegionAtLine(6)!])`
  toggleCollapseState(foldingModel, 1, <int>[1, 6]);
  assertRanges(
      hiddenRangeModel.hiddenRanges, <ExpectedRange>[r(2, 3), r(7, 7)]);

  assert(hiddenRangeModel.hasRanges() == true);
  assert(hiddenRangeModel.isHidden(1) == false);
  assert(hiddenRangeModel.isHidden(2) == true);
  assert(hiddenRangeModel.isHidden(3) == true);
  assert(hiddenRangeModel.isHidden(4) == false);
  assert(hiddenRangeModel.isHidden(5) == false);
  assert(hiddenRangeModel.isHidden(6) == false);
  assert(hiddenRangeModel.isHidden(7) == true);
  assert(hiddenRangeModel.isHidden(8) == false);
  assert(hiddenRangeModel.isHidden(9) == false);
  assert(hiddenRangeModel.isHidden(10) == false);

  // 1:1: `foldingModel.toggleCollapseState([getRegionAtLine(4)!])`
  toggleCollapseState(foldingModel, 1, <int>[4]);
  assertRanges(
      hiddenRangeModel.hiddenRanges, <ExpectedRange>[r(2, 3), r(5, 9)]);

  assert(hiddenRangeModel.hasRanges() == true);
  assert(hiddenRangeModel.isHidden(1) == false);
  assert(hiddenRangeModel.isHidden(2) == true);
  assert(hiddenRangeModel.isHidden(3) == true);
  assert(hiddenRangeModel.isHidden(4) == false);
  assert(hiddenRangeModel.isHidden(5) == true);
  assert(hiddenRangeModel.isHidden(6) == true);
  assert(hiddenRangeModel.isHidden(7) == true);
  assert(hiddenRangeModel.isHidden(8) == true);
  assert(hiddenRangeModel.isHidden(9) == true);
  assert(hiddenRangeModel.isHidden(10) == false);

  // 1:1: `toggleCollapseState([getRegionAtLine(1)!, getRegionAtLine(6)!, getRegionAtLine(4)!])`
  toggleCollapseState(foldingModel, 1, <int>[1, 6, 4]);
  assertRanges(hiddenRangeModel.hiddenRanges, <ExpectedRange>[]);
  assert(hiddenRangeModel.hasRanges() == false);
  for (int line = 1; line <= 10; line++) {
    assert(hiddenRangeModel.isHidden(line) == false);
  }
}

/// Convenience: regions argument kept for symmetry with the source where the
/// folding model is pre-fed by the caller. Unused regions must be non-null.
FoldingRegions requireRegions(FoldingRegions regions) => regions;
