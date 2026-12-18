// Port of VSCode `src/vs/editor/common/model/prefixSumComputer.ts`
// (`PrefixSumComputer`, `ConstantTimePrefixSumComputer`,
// `PrefixSumIndexOfResult`) plus the two `src/vs/base/common/` helpers they
// use (`uint.ts#toUint32`, `arrays.ts#arrayInsert`).
//
// 1:1 with these Dart differences (documented):
//  * TS `Uint32Array` becomes [List<int>]; the `values` of
//    `PrefixSumComputer` are normalized with [toUint32] on construction, on
//    `setValue` and on every inserted value, exactly like the typed-array
//    stores upstream.
//  * `prefixSumValidIndex` upstream is an `Int32Array(1)` used as a one-slot
//    mutable box; here it is a plain `int` field.
//  * `Math.floor(sum)` -> `sum.floor()`; `(x) | 0` -> `toInt32`-free integer
//    truncation (`x.toInt()`), `Math.max` -> conditional.
//  * `getIndexOf` reads `_indexBySum[sum]` (`undefined` when absent) — here a
//    `List<int>` is bounds-checked, so the lookup is guarded by
//    `sum >= 0 && sum < length` (identical to `undefined` in that case, the
//    negative index cannot be produced by `getIndexBySum.length`-bounded
//    values).
//  * `Constants.MAX_UINT_32` is `0xFFFFFFFF`.
//
// `getIndexOf`'s comments and the exact binary search of `PrefixSumComputer`
// (including the `mid`/`midStart` values left over from the last probe when
// the loop falls through) are copied verbatim.

/// Upstream `src/vs/base/common/uint.ts#toUint32`.
int toUint32(num v) {
  if (v < 0) {
    return 0;
  }
  if (v > _maxUint32) {
    return _maxUint32;
  }
  return v.truncate(); // upstream `v | 0`
}

/// Upstream `Constants.MAX_UINT_32`.
const int _maxUint32 = 0xFFFFFFFF;

/// Upstream `src/vs/base/common/arrays.ts#arrayInsert`.
List<T> arrayInsert<T>(List<T> target, int insertIndex, List<T> insertArr) {
  final List<T> before = target.sublist(0, insertIndex);
  final List<T> after = target.sublist(insertIndex);
  return <T>[...before, ...insertArr, ...after];
}

/// 1:1: `export class PrefixSumIndexOfResult`.
class PrefixSumIndexOfResult {
  const PrefixSumIndexOfResult(this.index, this.remainder);

  final int index;
  final int remainder;

  @override
  String toString() => '($index,$remainder)';
}

/// 1:1: `export class PrefixSumComputer` (the binary-search implementation;
/// `getIndexOf` is O(log n)).
class PrefixSumComputer {
  /// 1:1: the constructor — `values` is `Uint32Array` upstream, so every
  /// element is truncated to uint32 here.
  PrefixSumComputer(List<int> values)
      : values = <int>[for (final int v in values) toUint32(v)],
        prefixSum = List<int>.filled(values.length, 0);

  /// `values[i]` is the value at index `i`.
  List<int> values;

  /// `prefixSum[i] = SUM(values[j]), 0 <= j <= i`.
  List<int> prefixSum;

  /// `prefixSum[i], 0 <= i <= prefixSumValidIndex` can be trusted.
  int prefixSumValidIndex = -1;

  /// 1:1: `getCount()`.
  int getCount() => values.length;

  /// 1:1: `insertValues(insertIndex, insertValues)`.
  bool insertValues(int insertIndex, List<int> insertValues) {
    insertIndex = toUint32(insertIndex);
    final List<int> oldValues = values;
    final List<int> oldPrefixSum = prefixSum;
    final int insertValuesLen = insertValues.length;

    if (insertValuesLen == 0) {
      return false;
    }

    values = List<int>.filled(
        oldValues.length + insertValuesLen, 0, growable: true);
    values.setRange(0, insertIndex, oldValues.sublist(0, insertIndex));
    values.setRange(insertIndex + insertValuesLen, values.length,
        oldValues.sublist(insertIndex));
    values.setAll(
        insertIndex, <int>[for (final int v in insertValues) toUint32(v)]);

    if (insertIndex - 1 < prefixSumValidIndex) {
      prefixSumValidIndex = insertIndex - 1;
    }

    prefixSum = List<int>.filled(values.length, 0, growable: true);
    if (prefixSumValidIndex >= 0) {
      prefixSum.setRange(0, prefixSumValidIndex + 1,
          oldPrefixSum.sublist(0, prefixSumValidIndex + 1));
    }
    return true;
  }

  /// 1:1: `setValue(index, value)`.
  bool setValue(int index, num value) {
    index = toUint32(index);
    value = toUint32(value);

    if (values[index] == value) {
      return false;
    }
    values[index] = value.toInt();
    if (index - 1 < prefixSumValidIndex) {
      prefixSumValidIndex = index - 1;
    }
    return true;
  }

  /// 1:1: `removeValues(startIndex, count)`.
  bool removeValues(int startIndex, num count) {
    // upstream takes `number` and truncates with `toUint32`
    startIndex = toUint32(startIndex);
    count = toUint32(count);

    final List<int> oldValues = values;
    final List<int> oldPrefixSum = prefixSum;

    if (startIndex >= oldValues.length) {
      return false;
    }

    final int maxCount = oldValues.length - startIndex;
    if (count >= maxCount) {
      count = maxCount;
    }

    if (count == 0) {
      return false;
    }

    final int deleteCount = count.toInt();
    values = List<int>.filled(
        oldValues.length - deleteCount, 0, growable: true);
    values.setRange(0, startIndex, oldValues.sublist(0, startIndex));
    values.setRange(
        startIndex, values.length, oldValues.sublist(startIndex + deleteCount));

    prefixSum = List<int>.filled(values.length, 0, growable: true);
    if (startIndex - 1 < prefixSumValidIndex) {
      prefixSumValidIndex = startIndex - 1;
    }
    if (prefixSumValidIndex >= 0) {
      prefixSum.setRange(0, prefixSumValidIndex + 1,
          oldPrefixSum.sublist(0, prefixSumValidIndex + 1));
    }
    return true;
  }

  /// 1:1: `getTotalSum()`.
  int getTotalSum() {
    if (values.isEmpty) {
      return 0;
    }
    return _getPrefixSum(values.length - 1);
  }

  /// 1:1: `getPrefixSum(index)` — `SUM(0 <= j <= index, values[j])`.
  int getPrefixSum(num index) {
    if (index < 0) {
      return 0;
    }
    return _getPrefixSum(toUint32(index));
  }

  /// 1:1: `_getPrefixSum(index)`.
  int _getPrefixSum(int index) {
    if (index <= prefixSumValidIndex) {
      return prefixSum[index];
    }

    int startIndex = prefixSumValidIndex + 1;
    if (startIndex == 0) {
      prefixSum[0] = values[0];
      startIndex++;
    }

    if (index >= values.length) {
      index = values.length - 1;
    }

    for (int i = startIndex; i <= index; i++) {
      prefixSum[i] = prefixSum[i - 1] + values[i];
    }
    if (index > prefixSumValidIndex) {
      prefixSumValidIndex = index; // upstream `Math.max(...)`
    }
    return prefixSum[index];
  }

  /// 1:1: `getIndexOf(sum)`.
  PrefixSumIndexOfResult getIndexOf(num sum) {
    final int floorSum = sum.floor();

    // Compute all sums (to get a fully valid prefixSum)
    getTotalSum();

    int low = 0;
    int high = values.length - 1;
    int mid = 0;
    int midStop = 0;
    int midStart = 0;

    while (low <= high) {
      mid = low + ((high - low) / 2).truncate(); // upstream `| 0`

      midStop = prefixSum[mid];
      midStart = midStop - values[mid];

      if (floorSum < midStart) {
        high = mid - 1;
      } else if (floorSum >= midStop) {
        low = mid + 1;
      } else {
        break;
      }
    }

    return PrefixSumIndexOfResult(mid, floorSum - midStart);
  }
}

/// 1:1: `export class ConstantTimePrefixSumComputer` — `getIndexOf` has an
/// amortized O(1) runtime (`PrefixSumComputer.getIndexOf` is O(log n)).
class ConstantTimePrefixSumComputer {
  ConstantTimePrefixSumComputer(this._values);

  List<int> _values;
  bool _isValid = false;
  int _validEndIndex = -1;

  /// `_prefixSum[i] = SUM(_values[j]), 0 <= j <= i`.
  final List<int> _prefixSum = <int>[];

  /// `_indexBySum[sum] = idx => _prefixSum[idx - 1] <= sum < _prefixSum[idx]`.
  final List<int> _indexBySum = <int>[];

  /// 1:1: `getTotalSum()` — `SUM(0 <= j < values.length, values[j])`.
  int getTotalSum() {
    _ensureValid();
    return _indexBySum.length;
  }

  /// 1:1: `getPrefixSum(count)` — `SUM(0 <= j < count, values[j])`.
  int getPrefixSum(int count) {
    _ensureValid();
    if (count == 0) {
      return 0;
    }
    return _prefixSum[count - 1];
  }

  /// 1:1: `getIndexOf(sum)` — `result`, such that
  /// `getPrefixSum(result.index) + result.remainder = sum`.
  PrefixSumIndexOfResult getIndexOf(num sum) {
    _ensureValid();
    final int idx = _lookupIndexBySum(sum);
    if (idx == -1) {
      // sum does not have a direct entry in _indexBySum (e.g.
      // sum >= getTotalSum() or the array is empty / all values are zero)
      final int lastIdx = _values.isEmpty ? 0 : _values.length - 1;
      final int lastPrefixSum = lastIdx > 0 ? _prefixSum[lastIdx - 1] : 0;
      return PrefixSumIndexOfResult(lastIdx, sum.floor() - lastPrefixSum);
    }
    final int viewLinesAbove = idx > 0 ? _prefixSum[idx - 1] : 0;
    return PrefixSumIndexOfResult(idx, sum.floor() - viewLinesAbove);
  }

  /// Upstream `this._indexBySum[sum]` (`undefined` when out of bounds).
  int _lookupIndexBySum(num sum) {
    // `getIndexOf` is always called with an integer sum in this port (upstream
    // indexes the array with the raw number, which JS truncates as well).
    final int index = sum.toInt();
    if (index < 0 || index >= _indexBySum.length) {
      return -1;
    }
    return _indexBySum[index];
  }

  /// 1:1: `removeValues(start, deleteCount)`.
  void removeValues(int start, int deleteCount) {
    _values.removeRange(start, start + deleteCount); // upstream `splice`
    _invalidate(start);
  }

  /// 1:1: `insertValues(insertIndex, insertArr)`.
  void insertValues(int insertIndex, List<int> insertArr) {
    _values = arrayInsert(_values, insertIndex, insertArr);
    _invalidate(insertIndex);
  }

  /// 1:1: `_invalidate(index)`.
  void _invalidate(int index) {
    _isValid = false;
    _validEndIndex = _validEndIndex < index - 1 ? _validEndIndex : index - 1;
  }

  /// 1:1: `_ensureValid()`.
  void _ensureValid() {
    if (_isValid) {
      return;
    }

    for (int i = _validEndIndex + 1, len = _values.length; i < len; i++) {
      final int value = _values[i];
      final int sumAbove = i > 0 ? _prefixSum[i - 1] : 0;

      // upstream: `this._prefixSum[i] = ...` on a JS array, which grows
      // implicitly; the Dart list must be grown first.
      _prefixSumSet(_prefixSum, i, sumAbove + value);
      for (int j = 0; j < value; j++) {
        _prefixSumSet(_indexBySum, sumAbove + j, i);
      }
    }

    // trim things
    _resize(_prefixSum, _values.length);
    _resize(_indexBySum,
        _values.isNotEmpty ? _prefixSum[_values.length - 1] : 0);

    // mark as valid
    _isValid = true;
    _validEndIndex = _values.length - 1;
  }

  /// Upstream `const _prefixSum: number[]` / `_indexBySum: number[]` — JS
  /// arrays that grow on assignment and are truncated on the way down.
  static void _prefixSumSet(List<int> list, int index, int value) {
    while (list.length <= index) {
      list.add(0);
    }
    list[index] = value;
  }

  static void _resize(List<int> list, int length) {
    if (list.length > length) {
      list.removeRange(length, list.length);
    }
    while (list.length < length) {
      list.add(0);
    }
  }

  /// 1:1: `setValue(index, value)`.
  void setValue(int index, int value) {
    if (_values[index] == value) {
      // no change
      return;
    }
    _values[index] = value;
    _invalidate(index);
  }
}
