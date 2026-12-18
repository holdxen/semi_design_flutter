// Upstream: src/vs/editor/test/common/viewModel/prefixSumComputer.test.ts
// Baseline: VS Code bfbf12b35b9978b92b2d341e81ade49f2b18c68c.
//
// Dart target: lib/src/monaco/editor_view/prefix_sum_computer.dart
// [PrefixSumComputer] / [ConstantTimePrefixSumComputer] /
// [PrefixSumIndexOfResult], ported from
// src/vs/editor/common/model/prefixSumComputer.ts. That file did not exist in
// this port before, so it was added 1:1 for this batch, including the
// src/vs/base/common/ helpers [toUint32] and [arrayInsert].
//
// Every expectation is copied from the upstream assert calls. The upstream
// helpers createBoth / forBoth are rebuilt here, so every case runs against
// **both** implementations exactly like upstream; the wrapped adapter's
// getPrefixSum(count - 1) off-by-one is reproduced in
// [_WrappedPrefixSumComputer].
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * assert.strictEqual -> [_expectEqual]; for the result objects the upstream
//    deepStrictEqual over PrefixSumIndexOfResult becomes an [_expectEqual] of
//    the actual result against a literal result, which compares index and
//    remainder field by field (Dart has no structural equality) and names the
//    implementation in the failure reason;
//  * new Array(100).fill(x) -> _filled; for (let i = ...) -> for (int i = ...).
//
// Scope: all 48 upstream test cases; no skips, no out-of-scope cases. (Prose
// avoids a literal declaration keyword so the drift guard count stays 48.)
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/prefix_sum_computer.dart';

/// Upstream interface IPrefixSumComputer - both implementations expose the
/// same surface here, so recording the common interface needs no adapter.
abstract class IPrefixSumComputer {
  int getTotalSum();

  /// Returns sum of first count values.
  int getPrefixSum(int count);

  PrefixSumIndexOfResult getIndexOf(num sum);

  void setValue(int index, int value);

  void insertValues(int insertIndex, List<int> insertArr);

  void removeValues(int start, int deleteCount);
}

/// Upstream wrapped adapter for PrefixSumComputer.
class _WrappedPrefixSumComputer implements IPrefixSumComputer {
  _WrappedPrefixSumComputer(List<int> values) : _psc = PrefixSumComputer(values);

  final PrefixSumComputer _psc;

  @override
  int getTotalSum() => _psc.getTotalSum();

  @override
  int getPrefixSum(int count) => count == 0 ? 0 : _psc.getPrefixSum(count - 1);

  @override
  PrefixSumIndexOfResult getIndexOf(num sum) => _psc.getIndexOf(sum);

  @override
  void setValue(int index, int value) => _psc.setValue(index, value);

  @override
  void insertValues(int insertIndex, List<int> insertArr) =>
      _psc.insertValues(insertIndex, insertArr);

  @override
  void removeValues(int start, int deleteCount) =>
      _psc.removeValues(start, deleteCount);

  @override
  String toString() => 'PrefixSumComputer';
}

/// Upstream wrappedCt adapter for ConstantTimePrefixSumComputer.
class _WrappedConstantTimePrefixSumComputer implements IPrefixSumComputer {
  _WrappedConstantTimePrefixSumComputer(List<int> values)
      : _ct = ConstantTimePrefixSumComputer(<int>[...values]);

  final ConstantTimePrefixSumComputer _ct;

  @override
  int getTotalSum() => _ct.getTotalSum();

  @override
  int getPrefixSum(int count) => _ct.getPrefixSum(count);

  @override
  PrefixSumIndexOfResult getIndexOf(num sum) => _ct.getIndexOf(sum);

  @override
  void setValue(int index, int value) => _ct.setValue(index, value);

  @override
  void insertValues(int insertIndex, List<int> insertArr) =>
      _ct.insertValues(insertIndex, insertArr);

  @override
  void removeValues(int start, int deleteCount) =>
      _ct.removeValues(start, deleteCount);

  @override
  String toString() => 'ConstantTimePrefixSumComputer';
}

/// Upstream createBoth(values).
List<IPrefixSumComputer> _createBoth(List<int> values) => <IPrefixSumComputer>[
      _WrappedPrefixSumComputer(values),
      _WrappedConstantTimePrefixSumComputer(values),
    ];

/// Upstream forBoth(values, callback).
void forBoth(List<int> values, void Function(IPrefixSumComputer psc) callback) {
  for (final IPrefixSumComputer psc in _createBoth(values)) {
    callback(psc);
  }
}

/// assert.strictEqual / assert.deepStrictEqual.
///
/// [psc] is threaded through so a failure names the implementation that
/// produced it; the values compared are the upstream literals only.
void _expectEqual(IPrefixSumComputer psc, Object? actual, Object? expected) {
  if (actual is PrefixSumIndexOfResult && expected is PrefixSumIndexOfResult) {
    expect(actual.index, expected.index,
        reason: '$psc getIndexOf(...) index');
    expect(actual.remainder, expected.remainder,
        reason: '$psc getIndexOf(...) remainder');
    return;
  }
  expect(actual, expected, reason: '$psc');
}

/// new Array(length).fill(value).
List<int> _filled(int length, int value) => List<int>.filled(length, value);

void main() {
  group('Editor ViewModel - PrefixSumComputer', () {
    test('comprehensive setValue and getIndexOf', () {
      forBoth([1, 1, 2, 1, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 8);
        _expectEqual(psc, psc.getPrefixSum(0), 0);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 2);
        _expectEqual(psc, psc.getPrefixSum(3), 4);
        _expectEqual(psc, psc.getPrefixSum(4), 5);
        _expectEqual(psc, psc.getPrefixSum(5), 8);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 1));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(4, 0));
        _expectEqual(psc, psc.getIndexOf(6), PrefixSumIndexOfResult(4, 1));
        _expectEqual(psc, psc.getIndexOf(7), PrefixSumIndexOfResult(4, 2));
        _expectEqual(psc, psc.getIndexOf(8), PrefixSumIndexOfResult(4, 3));

        // [1, 2, 2, 1, 3]
        psc.setValue(1, 2);
        _expectEqual(psc, psc.getTotalSum(), 9);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 3);
        _expectEqual(psc, psc.getPrefixSum(3), 5);
        _expectEqual(psc, psc.getPrefixSum(4), 6);
        _expectEqual(psc, psc.getPrefixSum(5), 9);

        // [1, 0, 2, 1, 3]
        psc.setValue(1, 0);
        _expectEqual(psc, psc.getTotalSum(), 7);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 1);
        _expectEqual(psc, psc.getPrefixSum(3), 3);
        _expectEqual(psc, psc.getPrefixSum(4), 4);
        _expectEqual(psc, psc.getPrefixSum(5), 7);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 1));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(4, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(4, 1));
        _expectEqual(psc, psc.getIndexOf(6), PrefixSumIndexOfResult(4, 2));

        // [1, 0, 0, 1, 3]
        psc.setValue(2, 0);
        _expectEqual(psc, psc.getTotalSum(), 5);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 1);
        _expectEqual(psc, psc.getPrefixSum(3), 1);
        _expectEqual(psc, psc.getPrefixSum(4), 2);
        _expectEqual(psc, psc.getPrefixSum(5), 5);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(4, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(4, 1));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(4, 2));

        // [1, 0, 0, 0, 3]
        psc.setValue(3, 0);
        _expectEqual(psc, psc.getTotalSum(), 4);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 1);
        _expectEqual(psc, psc.getPrefixSum(3), 1);
        _expectEqual(psc, psc.getPrefixSum(4), 1);
        _expectEqual(psc, psc.getPrefixSum(5), 4);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(4, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(4, 1));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(4, 2));

        // [1, 1, 0, 1, 1]
        psc.setValue(1, 1);
        psc.setValue(3, 1);
        psc.setValue(4, 1);
        _expectEqual(psc, psc.getTotalSum(), 4);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 2);
        _expectEqual(psc, psc.getPrefixSum(3), 2);
        _expectEqual(psc, psc.getPrefixSum(4), 3);
        _expectEqual(psc, psc.getPrefixSum(5), 4);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(4, 0));
      });
    });
    test('getTotalSum with typical values', () {
      forBoth([1, 1, 2, 1, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 8);
      });
      forBoth([10], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 10);
      });
      forBoth([5, 5, 5], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 15);
      });
    });
    test('getTotalSum with all zeroes', () {
      forBoth([0, 0, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 0);
      });
      forBoth([0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 0);
      });
    });
    test('getTotalSum with empty array', () {
      forBoth([], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 0);
      });
    });
    test('getTotalSum with single element', () {
      forBoth([0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 0);
      });
      forBoth([1], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 1);
      });
      forBoth([100], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 100);
      });
    });
    test('getPrefixSum with typical values', () {
      forBoth([1, 1, 2, 1, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getPrefixSum(0), 0);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 2);
        _expectEqual(psc, psc.getPrefixSum(3), 4);
        _expectEqual(psc, psc.getPrefixSum(4), 5);
        _expectEqual(psc, psc.getPrefixSum(5), 8);
      });
    });
    test('getPrefixSum with all zeroes', () {
      forBoth([0, 0, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getPrefixSum(0), 0);
        _expectEqual(psc, psc.getPrefixSum(1), 0);
        _expectEqual(psc, psc.getPrefixSum(2), 0);
        _expectEqual(psc, psc.getPrefixSum(3), 0);
      });
    });
    test('getPrefixSum with single element', () {
      forBoth([7], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getPrefixSum(0), 0);
        _expectEqual(psc, psc.getPrefixSum(1), 7);
      });
    });
    test('getPrefixSum with empty array', () {
      forBoth([], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getPrefixSum(0), 0);
      });
    });
    test('getPrefixSum with leading/trailing zeroes', () {
      forBoth([0, 0, 3, 0, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getPrefixSum(0), 0);
        _expectEqual(psc, psc.getPrefixSum(1), 0);
        _expectEqual(psc, psc.getPrefixSum(2), 0);
        _expectEqual(psc, psc.getPrefixSum(3), 3);
        _expectEqual(psc, psc.getPrefixSum(4), 3);
        _expectEqual(psc, psc.getPrefixSum(5), 3);
      });
    });
    test('getIndexOf with typical values', () {
      forBoth([1, 1, 2, 1, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 1));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(4, 0));
        _expectEqual(psc, psc.getIndexOf(6), PrefixSumIndexOfResult(4, 1));
        _expectEqual(psc, psc.getIndexOf(7), PrefixSumIndexOfResult(4, 2));
        _expectEqual(psc, psc.getIndexOf(8), PrefixSumIndexOfResult(4, 3));
      });
    });
    test('getIndexOf with all zeroes', () {
      forBoth([0, 0, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('getIndexOf with single zero', () {
      forBoth([0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
      });
    });
    test('getIndexOf with single element', () {
      forBoth([5], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(0, 1));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(0, 4));
      });
    });
    test('getIndexOf with leading zeroes', () {
      forBoth([0, 0, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(2, 1));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 2));
      });
    });
    test('getIndexOf with trailing zeroes', () {
      forBoth([3, 0, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(0, 1));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(0, 2));
      });
    });
    test('getIndexOf with interleaved zeroes', () {
      forBoth([0, 1, 0, 2, 0], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(3, 1));
      });
    });
    test('getIndexOf with all ones', () {
      forBoth([1, 1, 1, 1, 1], (IPrefixSumComputer psc) {
        for (int i = 0; i < 5; i++) {
          _expectEqual(psc, psc.getIndexOf(i), PrefixSumIndexOfResult(i, 0));
        }
      });
    });
    test('getIndexOf with large value in single element', () {
      forBoth([1000], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(500), PrefixSumIndexOfResult(0, 500));
        _expectEqual(psc, psc.getIndexOf(999), PrefixSumIndexOfResult(0, 999));
      });
    });
    test('setValue no-op when value unchanged', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 6);
        psc.setValue(1, 2);
        _expectEqual(psc, psc.getTotalSum(), 6);
      });
    });
    test('setValue increase', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.setValue(1, 5);
        _expectEqual(psc, psc.getTotalSum(), 9);
        _expectEqual(psc, psc.getPrefixSum(2), 6);
        _expectEqual(psc, psc.getPrefixSum(3), 9);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(1, 4));
        _expectEqual(psc, psc.getIndexOf(6), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('setValue decrease', () {
      forBoth([1, 5, 3], (IPrefixSumComputer psc) {
        psc.setValue(1, 2);
        _expectEqual(psc, psc.getTotalSum(), 6);
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(1, 1));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('setValue to zero', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.setValue(1, 0);
        _expectEqual(psc, psc.getTotalSum(), 4);
        _expectEqual(psc, psc.getPrefixSum(2), 1);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('setValue from zero', () {
      forBoth([0, 0, 0], (IPrefixSumComputer psc) {
        psc.setValue(1, 3);
        _expectEqual(psc, psc.getTotalSum(), 3);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(1, 2));
      });
    });
    test('setValue on first element', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.setValue(0, 10);
        _expectEqual(psc, psc.getTotalSum(), 15);
        _expectEqual(psc, psc.getPrefixSum(1), 10);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(9), PrefixSumIndexOfResult(0, 9));
        _expectEqual(psc, psc.getIndexOf(10), PrefixSumIndexOfResult(1, 0));
      });
    });
    test('setValue on last element', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.setValue(2, 10);
        _expectEqual(psc, psc.getTotalSum(), 13);
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(12), PrefixSumIndexOfResult(2, 9));
      });
    });
    test('set all values to zero then restore', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.setValue(0, 0);
        psc.setValue(1, 0);
        psc.setValue(2, 0);
        _expectEqual(psc, psc.getTotalSum(), 0);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(2, 0));

        psc.setValue(0, 4);
        _expectEqual(psc, psc.getTotalSum(), 4);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(0, 3));
      });
    });
    test('setValue multiple times on same index', () {
      forBoth([1, 1, 1], (IPrefixSumComputer psc) {
        psc.setValue(1, 5);
        psc.setValue(1, 2);
        psc.setValue(1, 10);
        _expectEqual(psc, psc.getTotalSum(), 12);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(10), PrefixSumIndexOfResult(1, 9));
        _expectEqual(psc, psc.getIndexOf(11), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('insertValues at beginning', () {
      forBoth([3, 4], (IPrefixSumComputer psc) {
        psc.insertValues(0, [1, 2]);
        _expectEqual(psc, psc.getTotalSum(), 10);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 3);
        _expectEqual(psc, psc.getPrefixSum(3), 6);
        _expectEqual(psc, psc.getPrefixSum(4), 10);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('insertValues at end', () {
      forBoth([1, 2], (IPrefixSumComputer psc) {
        psc.insertValues(2, [3, 4]);
        _expectEqual(psc, psc.getTotalSum(), 10);
        _expectEqual(psc, psc.getPrefixSum(3), 6);
        _expectEqual(psc, psc.getPrefixSum(4), 10);
      });
    });
    test('insertValues in the middle', () {
      forBoth([1, 4], (IPrefixSumComputer psc) {
        psc.insertValues(1, [2, 3]);
        _expectEqual(psc, psc.getTotalSum(), 10);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 3);
        _expectEqual(psc, psc.getPrefixSum(3), 6);
        _expectEqual(psc, psc.getPrefixSum(4), 10);
      });
    });
    test('insertValues with zeroes', () {
      forBoth([1, 2], (IPrefixSumComputer psc) {
        psc.insertValues(1, [0, 0]);
        _expectEqual(psc, psc.getTotalSum(), 3);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 1);
        _expectEqual(psc, psc.getPrefixSum(3), 1);
        _expectEqual(psc, psc.getPrefixSum(4), 3);
      });
    });
    test('insertValues into all-zeroes', () {
      forBoth([0, 0, 0], (IPrefixSumComputer psc) {
        psc.insertValues(1, [2, 3]);
        _expectEqual(psc, psc.getTotalSum(), 5);
        _expectEqual(psc, psc.getPrefixSum(1), 0);
        _expectEqual(psc, psc.getPrefixSum(2), 2);
        _expectEqual(psc, psc.getPrefixSum(3), 5);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(2, 2));
      });
    });
    test('insertValues into empty computer', () {
      forBoth([], (IPrefixSumComputer psc) {
        psc.insertValues(0, [5, 3]);
        _expectEqual(psc, psc.getTotalSum(), 8);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(0, 4));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(1, 0));
      });
    });
    test('removeValues from beginning', () {
      forBoth([1, 2, 3, 4], (IPrefixSumComputer psc) {
        psc.removeValues(0, 2);
        _expectEqual(psc, psc.getTotalSum(), 7);
        _expectEqual(psc, psc.getPrefixSum(1), 3);
        _expectEqual(psc, psc.getPrefixSum(2), 7);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(1, 0));
      });
    });
    test('removeValues from end', () {
      forBoth([1, 2, 3, 4], (IPrefixSumComputer psc) {
        psc.removeValues(2, 2);
        _expectEqual(psc, psc.getTotalSum(), 3);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 3);
      });
    });
    test('removeValues from the middle', () {
      forBoth([1, 2, 3, 4], (IPrefixSumComputer psc) {
        psc.removeValues(1, 2);
        _expectEqual(psc, psc.getTotalSum(), 5);
        _expectEqual(psc, psc.getPrefixSum(1), 1);
        _expectEqual(psc, psc.getPrefixSum(2), 5);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(1, 3));
      });
    });
    test('removeValues all', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.removeValues(0, 3);
        _expectEqual(psc, psc.getTotalSum(), 0);
      });
    });
    test('removeValues single element', () {
      forBoth([5, 10, 15], (IPrefixSumComputer psc) {
        psc.removeValues(1, 1);
        _expectEqual(psc, psc.getTotalSum(), 20);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(19), PrefixSumIndexOfResult(1, 14));
      });
    });
    test('removeValues zero-valued elements', () {
      forBoth([0, 0, 5, 0, 0], (IPrefixSumComputer psc) {
        psc.removeValues(0, 2);
        _expectEqual(psc, psc.getTotalSum(), 5);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(0, 4));
      });
    });
    test('insert then remove', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.insertValues(1, [10, 20]);
        _expectEqual(psc, psc.getTotalSum(), 36);
        psc.removeValues(1, 2);
        _expectEqual(psc, psc.getTotalSum(), 6);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(3), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('remove then insert at same position', () {
      forBoth([1, 2, 3], (IPrefixSumComputer psc) {
        psc.removeValues(1, 1);
        psc.insertValues(1, [5]);
        _expectEqual(psc, psc.getTotalSum(), 9);
        _expectEqual(psc, psc.getIndexOf(1), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(1, 4));
        _expectEqual(psc, psc.getIndexOf(6), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('setValue then insert then remove', () {
      forBoth([1, 1, 1], (IPrefixSumComputer psc) {
        psc.setValue(0, 5);
        psc.insertValues(1, [10]);
        psc.removeValues(3, 1);
        // [5, 10, 1]
        _expectEqual(psc, psc.getTotalSum(), 16);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(4), PrefixSumIndexOfResult(0, 4));
        _expectEqual(psc, psc.getIndexOf(5), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(14), PrefixSumIndexOfResult(1, 9));
        _expectEqual(psc, psc.getIndexOf(15), PrefixSumIndexOfResult(2, 0));
      });
    });
    test('multiple queries between mutations are consistent', () {
      forBoth([2, 3, 5], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 10);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));

        psc.setValue(1, 0);
        _expectEqual(psc, psc.getTotalSum(), 7);
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 0));

        psc.setValue(1, 3);
        _expectEqual(psc, psc.getTotalSum(), 10);
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(1, 0));
      });
    });
    test('large values', () {
      forBoth([100, 200, 300], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 600);
        _expectEqual(psc, psc.getPrefixSum(1), 100);
        _expectEqual(psc, psc.getPrefixSum(2), 300);
        _expectEqual(psc, psc.getPrefixSum(3), 600);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(0, 0));
        _expectEqual(psc, psc.getIndexOf(99), PrefixSumIndexOfResult(0, 99));
        _expectEqual(psc, psc.getIndexOf(100), PrefixSumIndexOfResult(1, 0));
        _expectEqual(psc, psc.getIndexOf(299), PrefixSumIndexOfResult(1, 199));
        _expectEqual(psc, psc.getIndexOf(300), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(599), PrefixSumIndexOfResult(2, 299));
      });
    });
    test('many elements', () {
      forBoth(_filled(100, 1), (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 100);
        _expectEqual(psc, psc.getPrefixSum(50), 50);

        for (int i = 0; i < 100; i++) {
          _expectEqual(psc, psc.getIndexOf(i), PrefixSumIndexOfResult(i, 0));
        }
      });
    });
    test('many elements all zeroes', () {
      forBoth(_filled(100, 0), (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 0);
        for (int i = 0; i <= 100; i++) {
          _expectEqual(psc, psc.getPrefixSum(i), 0);
        }
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(99, 0));
      });
    });
    test('setValue between queries re-validates correctly', () {
      forBoth([1, 1, 1, 1, 1], (IPrefixSumComputer psc) {
        _expectEqual(psc, psc.getTotalSum(), 5);

        psc.setValue(2, 10);
        _expectEqual(psc, psc.getTotalSum(), 14);
        _expectEqual(psc, psc.getPrefixSum(3), 12);
        _expectEqual(psc, psc.getIndexOf(2), PrefixSumIndexOfResult(2, 0));
        _expectEqual(psc, psc.getIndexOf(11), PrefixSumIndexOfResult(2, 9));
        _expectEqual(psc, psc.getIndexOf(12), PrefixSumIndexOfResult(3, 0));
        _expectEqual(psc, psc.getIndexOf(13), PrefixSumIndexOfResult(4, 0));

        psc.setValue(0, 0);
        _expectEqual(psc, psc.getTotalSum(), 13);
        _expectEqual(psc, psc.getIndexOf(0), PrefixSumIndexOfResult(1, 0));
      });
    });
  });
}
