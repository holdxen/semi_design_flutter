// Port of VSCode `src/vs/base/common/diff/diff.ts` (Myers O(ND) diff).
//
// 1:1 移植自 VSCode / Monaco 的 `LcsDiff`——"An O(ND) Difference Algorithm and its
// variations"（Eugene W. Myers）的线性空间分治实现，外加 VSCode 的 `PrettifyChanges`
// 美化步骤。`stringDiff(original, modified, pretty)` 与 `linesDiff(...)` 是公开入口。
//
// 与 TS 的差异（Dart 语义映射，均不影响结果）：
//   * `Int32Array` → `Int32List`；`GetElements` 的联合类型用 `Object` + 类型判断。
//   * `numberHash`/`stringHash` 用 `toSigned(32)` 复刻 JS 的 `| 0` 截断。
//   * `array.splice` → `removeAt`；`Debug.Assert` → 抛 `StateError`。
//   * `MaxDifferencesHistory`(=1447) 是历史缓冲深度，保持不变。
//
// Reference: diff.ts @ microsoft/vscode, diffChange.ts, hash.ts(stringHash), strings.ts。

import 'dart:typed_data';

import 'diff_change.dart';

/// `LcsDiff._getStrictElement` 用到的序列接口。
///
/// `getElements()` 返回 `Int32List`（整数序列）或 `List<String>`（字符串序列）；
/// 后者会额外走「严格相等」与「按行长美化」的分支。
abstract class ISequence {
  Object getElements();

  /// 可选的严格相等元素（用于区分哈希碰撞）。默认 null。
  String? getStrictElement(int index) => null;
}

/// 把字符串按 UTF-16 code unit 展开为整数序列（与 TS `StringDiffSequence` 一致）。
class StringDiffSequence extends ISequence {
  StringDiffSequence(this.source);

  final String source;

  @override
  Object getElements() {
    final Int32List characters = Int32List(source.length);
    for (int i = 0; i < source.length; i++) {
      characters[i] = source.codeUnitAt(i);
    }
    return characters;
  }
}

/// 按 Unicode 码点展开（处理代理对），用于含 emoji 等场景。
class CodePointDiffSequence extends ISequence {
  CodePointDiffSequence(String source) {
    int elementCount = 0;
    for (int offset = 0; offset < source.length;) {
      final int charCode = source.codeUnitAt(offset);
      offset += (_isHighSurrogate(charCode) &&
              offset + 1 < source.length &&
              _isLowSurrogate(source.codeUnitAt(offset + 1)))
          ? 2
          : 1;
      elementCount++;
    }

    _elements = Int32List(elementCount);
    _offsets = Int32List(elementCount + 1);
    int elementIndex = 0;
    for (int offset = 0; offset < source.length; elementIndex++) {
      _offsets[elementIndex] = offset;
      final int charCode = source.codeUnitAt(offset);
      if (_isHighSurrogate(charCode) && offset + 1 < source.length) {
        final int nextCharCode = source.codeUnitAt(offset + 1);
        if (_isLowSurrogate(nextCharCode)) {
          _elements[elementIndex] = _computeCodePoint(charCode, nextCharCode);
          offset += 2;
          continue;
        }
      }
      _elements[elementIndex] = charCode;
      offset++;
    }
    _offsets[elementCount] = source.length;
  }

  late final Int32List _elements;
  late final Int32List _offsets;

  @override
  Object getElements() => _elements;

  int getOffset(int elementIndex) => _offsets[elementIndex];
}

/// 行级 / 任意字符串数组序列。返回 `List<String>`，从而启用 VSCode 的字符串美化分支。
class ArrayDiffSequence extends ISequence {
  ArrayDiffSequence(this.elements);

  final List<String> elements;

  @override
  Object getElements() => elements;

  @override
  String? getStrictElement(int index) => elements[index];
}

/// 提前停止谓词：返回 false 时 diff 尽快产出「部分结果」。
typedef IContinueProcessingPredicate = bool Function(
    int furthestOriginalIndex, int matchLengthOfLongest);

/// diff 结果：是否提前退出 + 变更列表。
class IDiffResult {
  const IDiffResult({required this.quitEarly, required this.changes});

  final bool quitEarly;
  final List<DiffChange> changes;
}

/// 字符串 diff 的便捷入口（1:1 `stringDiff`）。
///
/// 无代理对时按 code unit；含代理对时按码点并在返回前换算回 code unit 偏移。
List<DiffChange> stringDiff(String original, String modified, bool pretty) {
  if (!_containsSurrogatePair(original) && !_containsSurrogatePair(modified)) {
    return LcsDiff(StringDiffSequence(original), StringDiffSequence(modified))
        .computeDiff(pretty)
        .changes;
  }

  final CodePointDiffSequence originalSequence = CodePointDiffSequence(original);
  final CodePointDiffSequence modifiedSequence = CodePointDiffSequence(modified);
  return LcsDiff(originalSequence, modifiedSequence)
      .computeDiff(pretty)
      .changes
      .map((DiffChange change) {
    final int originalStart =
        originalSequence.getOffset(change.originalStart);
    final int originalEnd = originalSequence
        .getOffset(change.originalStart + change.originalLength);
    final int modifiedStart =
        modifiedSequence.getOffset(change.modifiedStart);
    final int modifiedEnd = modifiedSequence
        .getOffset(change.modifiedStart + change.modifiedLength);
    return DiffChange(
      originalStart,
      originalEnd - originalStart,
      modifiedStart,
      modifiedEnd - modifiedStart,
    );
  }).toList();
}

/// 行级 diff 的便捷入口：按行（字符串数组）比较，返回行区间变更。
List<DiffChange> linesDiff(
  List<String> original,
  List<String> modified, {
  bool pretty = true,
}) {
  return LcsDiff(ArrayDiffSequence(original), ArrayDiffSequence(modified))
      .computeDiff(pretty)
      .changes;
}

// ---------------------------------------------------------------------------
// 小工具（对应 hash.ts / strings.ts / uint.ts）
// ---------------------------------------------------------------------------

const int _maxSafeSmallInteger = 1 << 30;
const int _minSafeSmallInteger = -(1 << 30);
const int _maxDifferencesHistory = 1447;

bool _isHighSurrogate(int charCode) => 0xD800 <= charCode && charCode <= 0xDBFF;

bool _isLowSurrogate(int charCode) => 0xDC00 <= charCode && charCode <= 0xDFFF;

int _computeCodePoint(int highSurrogate, int lowSurrogate) =>
    ((highSurrogate - 0xD800) << 10) + (lowSurrogate - 0xDC00) + 0x10000;

bool _containsSurrogatePair(String value) {
  for (int i = 0; i + 1 < value.length; i++) {
    if (_isHighSurrogate(value.codeUnitAt(i)) &&
        _isLowSurrogate(value.codeUnitAt(i + 1))) {
      return true;
    }
  }
  return false;
}

int _numberHash(int val, int initialHashVal) =>
    ((initialHashVal << 5) - initialHashVal + val).toSigned(32);

int _stringHash(String s, int hashVal) {
  hashVal = _numberHash(149417, hashVal);
  for (int i = 0; i < s.length; i++) {
    hashVal = _numberHash(s.codeUnitAt(i), hashVal);
  }
  return hashVal;
}

void _debugAssert(bool condition, String message) {
  if (!condition) throw StateError(message);
}

// ---------------------------------------------------------------------------
// LcsDiff.cs 的 Dart 翻译
// ---------------------------------------------------------------------------

/// 构造变更列表的帮助类（对应 TS `DiffChangeHelper`）。
class _DiffChangeHelper {
  final List<DiffChange> _changes = <DiffChange>[];
  int _originalStart = _maxSafeSmallInteger;
  int _modifiedStart = _maxSafeSmallInteger;
  int _originalCount = 0;
  int _modifiedCount = 0;

  void markNextChange() {
    if (_originalCount > 0 || _modifiedCount > 0) {
      _changes.add(DiffChange(
          _originalStart, _originalCount, _modifiedStart, _modifiedCount));
    }
    _originalCount = 0;
    _modifiedCount = 0;
    _originalStart = _maxSafeSmallInteger;
    _modifiedStart = _maxSafeSmallInteger;
  }

  void addOriginalElement(int originalIndex, int modifiedIndex) {
    if (originalIndex < _originalStart) _originalStart = originalIndex;
    if (modifiedIndex < _modifiedStart) _modifiedStart = modifiedIndex;
    _originalCount++;
  }

  void addModifiedElement(int originalIndex, int modifiedIndex) {
    if (originalIndex < _originalStart) _originalStart = originalIndex;
    if (modifiedIndex < _modifiedStart) _modifiedStart = modifiedIndex;
    _modifiedCount++;
  }

  List<DiffChange> getChanges() {
    if (_originalCount > 0 || _modifiedCount > 0) {
      markNextChange();
    }
    return _changes;
  }

  List<DiffChange> getReverseChanges() {
    if (_originalCount > 0 || _modifiedCount > 0) {
      markNextChange();
    }
    return _changes.reversed.toList();
  }
}

/// Myers O(ND) diff（1:1 `LcsDiff`）。
class LcsDiff {
  LcsDiff(this._originalSequence, this._modifiedSequence,
      [this.continueProcessingPredicate]) {
    final (List<String>, Int32List, bool) original =
        _getElements(_originalSequence);
    final (List<String>, Int32List, bool) modified =
        _getElements(_modifiedSequence);
    _hasStrings = original.$3 && modified.$3;
    _originalStringElements = original.$1;
    _originalElementsOrHash = original.$2;
    _modifiedStringElements = modified.$1;
    _modifiedElementsOrHash = modified.$2;
    _forwardHistory = <Int32List>[];
    _reverseHistory = <Int32List>[];
  }

  final IContinueProcessingPredicate? continueProcessingPredicate;
  final ISequence _originalSequence;
  final ISequence _modifiedSequence;

  late bool _hasStrings;
  late final List<String> _originalStringElements;
  late final Int32List _originalElementsOrHash;
  late final List<String> _modifiedStringElements;
  late final Int32List _modifiedElementsOrHash;

  late List<Int32List> _forwardHistory;
  late List<Int32List> _reverseHistory;

  static (List<String>, Int32List, bool) _getElements(ISequence sequence) {
    final Object elements = sequence.getElements();
    if (elements is List<String>) {
      final Int32List hashes = Int32List(elements.length);
      for (int i = 0; i < elements.length; i++) {
        hashes[i] = _stringHash(elements[i], 0);
      }
      return (elements, hashes, true);
    }
    if (elements is Int32List) {
      return (const <String>[], elements, false);
    }
    final List<int> numbers = (elements as List<dynamic>).cast<int>();
    return (const <String>[], Int32List.fromList(numbers), false);
  }

  bool _elementsAreEqual(int originalIndex, int newIndex) {
    if (_originalElementsOrHash[originalIndex] !=
        _modifiedElementsOrHash[newIndex]) {
      return false;
    }
    return _hasStrings
        ? _originalStringElements[originalIndex] ==
            _modifiedStringElements[newIndex]
        : true;
  }

  bool _elementsAreStrictEqual(int originalIndex, int newIndex) {
    if (!_elementsAreEqual(originalIndex, newIndex)) return false;
    final String? original =
        _originalSequence.getStrictElement(originalIndex);
    final String? modified = _modifiedSequence.getStrictElement(newIndex);
    return original == modified;
  }

  bool _originalElementsAreEqual(int index1, int index2) {
    if (_originalElementsOrHash[index1] != _originalElementsOrHash[index2]) {
      return false;
    }
    return _hasStrings
        ? _originalStringElements[index1] == _originalStringElements[index2]
        : true;
  }

  bool _modifiedElementsAreEqual(int index1, int index2) {
    if (_modifiedElementsOrHash[index1] != _modifiedElementsOrHash[index2]) {
      return false;
    }
    return _hasStrings
        ? _modifiedStringElements[index1] == _modifiedStringElements[index2]
        : true;
  }

  IDiffResult computeDiff(bool pretty) => _computeDiff(
      0,
      _originalElementsOrHash.length - 1,
      0,
      _modifiedElementsOrHash.length - 1,
      pretty);

  IDiffResult _computeDiff(int originalStart, int originalEnd, int modifiedStart,
      int modifiedEnd, bool pretty) {
    final List<bool> quitEarlyArr = <bool>[false];
    List<DiffChange> changes = _computeDiffRecursive(
        originalStart, originalEnd, modifiedStart, modifiedEnd, quitEarlyArr);
    if (pretty) {
      changes = _prettifyChanges(changes);
    }
    return IDiffResult(quitEarly: quitEarlyArr[0], changes: changes);
  }

  List<DiffChange> _computeDiffRecursive(int originalStart, int originalEnd,
      int modifiedStart, int modifiedEnd, List<bool> quitEarlyArr) {
    quitEarlyArr[0] = false;

    while (originalStart <= originalEnd &&
        modifiedStart <= modifiedEnd &&
        _elementsAreEqual(originalStart, modifiedStart)) {
      originalStart++;
      modifiedStart++;
    }

    while (originalEnd >= originalStart &&
        modifiedEnd >= modifiedStart &&
        _elementsAreEqual(originalEnd, modifiedEnd)) {
      originalEnd--;
      modifiedEnd--;
    }

    if (originalStart > originalEnd || modifiedStart > modifiedEnd) {
      if (modifiedStart <= modifiedEnd) {
        _debugAssert(originalStart == originalEnd + 1,
            'originalStart should only be one more than originalEnd');
        return <DiffChange>[
          DiffChange(
              originalStart, 0, modifiedStart, modifiedEnd - modifiedStart + 1)
        ];
      } else if (originalStart <= originalEnd) {
        _debugAssert(modifiedStart == modifiedEnd + 1,
            'modifiedStart should only be one more than modifiedEnd');
        return <DiffChange>[
          DiffChange(
              originalStart, originalEnd - originalStart + 1, modifiedStart, 0)
        ];
      } else {
        _debugAssert(originalStart == originalEnd + 1,
            'originalStart should only be one more than originalEnd');
        _debugAssert(modifiedStart == modifiedEnd + 1,
            'modifiedStart should only be one more than modifiedEnd');
        return <DiffChange>[];
      }
    }

    final List<int> midOriginalArr = <int>[0];
    final List<int> midModifiedArr = <int>[0];
    final List<DiffChange>? result = _computeRecursionPoint(originalStart,
        originalEnd, modifiedStart, modifiedEnd, midOriginalArr, midModifiedArr,
        quitEarlyArr);

    final int midOriginal = midOriginalArr[0];
    final int midModified = midModifiedArr[0];

    if (result != null) {
      return result;
    } else if (!quitEarlyArr[0]) {
      final List<DiffChange> leftChanges = _computeDiffRecursive(
          originalStart, midOriginal, modifiedStart, midModified, quitEarlyArr);
      List<DiffChange> rightChanges = <DiffChange>[];
      if (!quitEarlyArr[0]) {
        rightChanges = _computeDiffRecursive(midOriginal + 1, originalEnd,
            midModified + 1, modifiedEnd, quitEarlyArr);
      } else {
        rightChanges = <DiffChange>[
          DiffChange(midOriginal + 1, originalEnd - (midOriginal + 1) + 1,
              midModified + 1, modifiedEnd - (midModified + 1) + 1)
        ];
      }
      return _concatenateChanges(leftChanges, rightChanges);
    }

    return <DiffChange>[
      DiffChange(originalStart, originalEnd - originalStart + 1, modifiedStart,
          modifiedEnd - modifiedStart + 1)
    ];
  }

  List<DiffChange> _walkTrace(
    int diagonalForwardBase,
    int diagonalForwardStart,
    int diagonalForwardEnd,
    int diagonalForwardOffset,
    int diagonalReverseBase,
    int diagonalReverseStart,
    int diagonalReverseEnd,
    int diagonalReverseOffset,
    Int32List forwardPoints,
    Int32List reversePoints,
    int originalIndex,
    int originalEnd,
    List<int> midOriginalArr,
    int modifiedIndex,
    int modifiedEnd,
    List<int> midModifiedArr,
    bool deltaIsEven,
    List<bool> quitEarlyArr,
  ) {
    List<DiffChange>? forwardChanges;
    List<DiffChange>? reverseChanges;

    _DiffChangeHelper changeHelper = _DiffChangeHelper();
    int diagonalMin = diagonalForwardStart;
    int diagonalMax = diagonalForwardEnd;
    int diagonalRelative =
        (midOriginalArr[0] - midModifiedArr[0]) - diagonalForwardOffset;
    int lastOriginalIndex = _minSafeSmallInteger;
    int historyIndex = _forwardHistory.length - 1;

    do {
      final int diagonal = diagonalRelative + diagonalForwardBase;

      if (diagonal == diagonalMin ||
          (diagonal < diagonalMax &&
              forwardPoints[diagonal - 1] < forwardPoints[diagonal + 1])) {
        originalIndex = forwardPoints[diagonal + 1];
        modifiedIndex =
            originalIndex - diagonalRelative - diagonalForwardOffset;
        if (originalIndex < lastOriginalIndex) {
          changeHelper.markNextChange();
        }
        lastOriginalIndex = originalIndex;
        changeHelper.addModifiedElement(originalIndex + 1, modifiedIndex);
        diagonalRelative = (diagonal + 1) - diagonalForwardBase;
      } else {
        originalIndex = forwardPoints[diagonal - 1] + 1;
        modifiedIndex =
            originalIndex - diagonalRelative - diagonalForwardOffset;
        if (originalIndex < lastOriginalIndex) {
          changeHelper.markNextChange();
        }
        lastOriginalIndex = originalIndex - 1;
        changeHelper.addOriginalElement(originalIndex, modifiedIndex + 1);
        diagonalRelative = (diagonal - 1) - diagonalForwardBase;
      }

      if (historyIndex >= 0) {
        forwardPoints = _forwardHistory[historyIndex];
        diagonalForwardBase = forwardPoints[0];
        diagonalMin = 1;
        diagonalMax = forwardPoints.length - 1;
      }
    } while (--historyIndex >= -1);

    forwardChanges = changeHelper.getReverseChanges();

    if (quitEarlyArr[0]) {
      int originalStartPoint = midOriginalArr[0] + 1;
      int modifiedStartPoint = midModifiedArr[0] + 1;

      if (forwardChanges.isNotEmpty) {
        final DiffChange lastForwardChange = forwardChanges.last;
        originalStartPoint =
            _maxOf(originalStartPoint, lastForwardChange.getOriginalEnd());
        modifiedStartPoint =
            _maxOf(modifiedStartPoint, lastForwardChange.getModifiedEnd());
      }

      reverseChanges = <DiffChange>[
        DiffChange(originalStartPoint, originalEnd - originalStartPoint + 1,
            modifiedStartPoint, modifiedEnd - modifiedStartPoint + 1)
      ];
    } else {
      changeHelper = _DiffChangeHelper();
      diagonalMin = diagonalReverseStart;
      diagonalMax = diagonalReverseEnd;
      diagonalRelative =
          (midOriginalArr[0] - midModifiedArr[0]) - diagonalReverseOffset;
      lastOriginalIndex = _maxSafeSmallInteger;
      historyIndex =
          deltaIsEven ? _reverseHistory.length - 1 : _reverseHistory.length - 2;

      do {
        final int diagonal = diagonalRelative + diagonalReverseBase;

        if (diagonal == diagonalMin ||
            (diagonal < diagonalMax &&
                reversePoints[diagonal - 1] >= reversePoints[diagonal + 1])) {
          originalIndex = reversePoints[diagonal + 1] - 1;
          modifiedIndex =
              originalIndex - diagonalRelative - diagonalReverseOffset;
          if (originalIndex > lastOriginalIndex) {
            changeHelper.markNextChange();
          }
          lastOriginalIndex = originalIndex + 1;
          changeHelper.addOriginalElement(originalIndex + 1, modifiedIndex + 1);
          diagonalRelative = (diagonal + 1) - diagonalReverseBase;
        } else {
          originalIndex = reversePoints[diagonal - 1];
          modifiedIndex =
              originalIndex - diagonalRelative - diagonalReverseOffset;
          if (originalIndex > lastOriginalIndex) {
            changeHelper.markNextChange();
          }
          lastOriginalIndex = originalIndex;
          changeHelper.addModifiedElement(originalIndex + 1, modifiedIndex + 1);
          diagonalRelative = (diagonal - 1) - diagonalReverseBase;
        }

        if (historyIndex >= 0) {
          reversePoints = _reverseHistory[historyIndex];
          diagonalReverseBase = reversePoints[0];
          diagonalMin = 1;
          diagonalMax = reversePoints.length - 1;
        }
      } while (--historyIndex >= -1);

      reverseChanges = changeHelper.getChanges();
    }

    return _concatenateChanges(forwardChanges, reverseChanges);
  }

  List<DiffChange>? _computeRecursionPoint(
    int originalStart,
    int originalEnd,
    int modifiedStart,
    int modifiedEnd,
    List<int> midOriginalArr,
    List<int> midModifiedArr,
    List<bool> quitEarlyArr,
  ) {
    int originalIndex = 0, modifiedIndex = 0;
    int diagonalForwardStart = 0, diagonalForwardEnd = 0;
    int diagonalReverseStart = 0, diagonalReverseEnd = 0;

    originalStart--;
    modifiedStart--;

    midOriginalArr[0] = 0;
    midModifiedArr[0] = 0;

    _forwardHistory = <Int32List>[];
    _reverseHistory = <Int32List>[];

    final int maxDifferences =
        (originalEnd - originalStart) + (modifiedEnd - modifiedStart);
    final int numDiagonals = maxDifferences + 1;
    Int32List forwardPoints = Int32List(numDiagonals);
    Int32List reversePoints = Int32List(numDiagonals);
    int diagonalForwardBase = (modifiedEnd - modifiedStart);
    final int diagonalReverseBase = (originalEnd - originalStart);
    final int diagonalForwardOffset = (originalStart - modifiedStart);
    final int diagonalReverseOffset = (originalEnd - modifiedEnd);

    final int delta = diagonalReverseBase - diagonalForwardBase;
    final bool deltaIsEven = (delta % 2 == 0);

    forwardPoints[diagonalForwardBase] = originalStart;
    reversePoints[diagonalReverseBase] = originalEnd;

    quitEarlyArr[0] = false;

    for (int numDifferences = 1;
        numDifferences <= maxDifferences ~/ 2 + 1;
        numDifferences++) {
      int furthestOriginalIndex = 0;
      int furthestModifiedIndex = 0;

      diagonalForwardStart = _clipDiagonalBound(diagonalForwardBase - numDifferences,
          numDifferences, diagonalForwardBase, numDiagonals);
      diagonalForwardEnd = _clipDiagonalBound(diagonalForwardBase + numDifferences,
          numDifferences, diagonalForwardBase, numDiagonals);
      for (int diagonal = diagonalForwardStart;
          diagonal <= diagonalForwardEnd;
          diagonal += 2) {
        if (diagonal == diagonalForwardStart ||
            (diagonal < diagonalForwardEnd &&
                forwardPoints[diagonal - 1] < forwardPoints[diagonal + 1])) {
          originalIndex = forwardPoints[diagonal + 1];
        } else {
          originalIndex = forwardPoints[diagonal - 1] + 1;
        }
        modifiedIndex =
            originalIndex - (diagonal - diagonalForwardBase) - diagonalForwardOffset;

        final int tempOriginalIndex = originalIndex;

        while (originalIndex < originalEnd &&
            modifiedIndex < modifiedEnd &&
            _elementsAreEqual(originalIndex + 1, modifiedIndex + 1)) {
          originalIndex++;
          modifiedIndex++;
        }
        forwardPoints[diagonal] = originalIndex;

        if (originalIndex + modifiedIndex >
            furthestOriginalIndex + furthestModifiedIndex) {
          furthestOriginalIndex = originalIndex;
          furthestModifiedIndex = modifiedIndex;
        }

        if (!deltaIsEven &&
            (diagonal - diagonalReverseBase).abs() <= (numDifferences - 1)) {
          if (originalIndex >= reversePoints[diagonal]) {
            midOriginalArr[0] = originalIndex;
            midModifiedArr[0] = modifiedIndex;

            if (tempOriginalIndex <= reversePoints[diagonal] &&
                _maxDifferencesHistory > 0 &&
                numDifferences <= (_maxDifferencesHistory + 1)) {
              return _walkTrace(
                  diagonalForwardBase,
                  diagonalForwardStart,
                  diagonalForwardEnd,
                  diagonalForwardOffset,
                  diagonalReverseBase,
                  diagonalReverseStart,
                  diagonalReverseEnd,
                  diagonalReverseOffset,
                  forwardPoints,
                  reversePoints,
                  originalIndex,
                  originalEnd,
                  midOriginalArr,
                  modifiedIndex,
                  modifiedEnd,
                  midModifiedArr,
                  deltaIsEven,
                  quitEarlyArr);
            } else {
              return null;
            }
          }
        }
      }

      final int matchLengthOfLongest =
          ((furthestOriginalIndex - originalStart) +
                  (furthestModifiedIndex - modifiedStart) -
                  numDifferences) ~/
              2;

      final IContinueProcessingPredicate? predicate = continueProcessingPredicate;
      if (predicate != null &&
          !predicate(furthestOriginalIndex, matchLengthOfLongest)) {
        quitEarlyArr[0] = true;
        midOriginalArr[0] = furthestOriginalIndex;
        midModifiedArr[0] = furthestModifiedIndex;

        if (matchLengthOfLongest > 0 &&
            _maxDifferencesHistory > 0 &&
            numDifferences <= (_maxDifferencesHistory + 1)) {
          return _walkTrace(
              diagonalForwardBase,
              diagonalForwardStart,
              diagonalForwardEnd,
              diagonalForwardOffset,
              diagonalReverseBase,
              diagonalReverseStart,
              diagonalReverseEnd,
              diagonalReverseOffset,
              forwardPoints,
              reversePoints,
              originalIndex,
              originalEnd,
              midOriginalArr,
              modifiedIndex,
              modifiedEnd,
              midModifiedArr,
              deltaIsEven,
              quitEarlyArr);
        } else {
          originalStart++;
          modifiedStart++;
          return <DiffChange>[
            DiffChange(originalStart, originalEnd - originalStart + 1,
                modifiedStart, modifiedEnd - modifiedStart + 1)
          ];
        }
      }

      diagonalReverseStart = _clipDiagonalBound(
          diagonalReverseBase - numDifferences,
          numDifferences,
          diagonalReverseBase,
          numDiagonals);
      diagonalReverseEnd = _clipDiagonalBound(
          diagonalReverseBase + numDifferences,
          numDifferences,
          diagonalReverseBase,
          numDiagonals);
      for (int diagonal = diagonalReverseStart;
          diagonal <= diagonalReverseEnd;
          diagonal += 2) {
        if (diagonal == diagonalReverseStart ||
            (diagonal < diagonalReverseEnd &&
                reversePoints[diagonal - 1] >= reversePoints[diagonal + 1])) {
          originalIndex = reversePoints[diagonal + 1] - 1;
        } else {
          originalIndex = reversePoints[diagonal - 1];
        }
        modifiedIndex =
            originalIndex - (diagonal - diagonalReverseBase) - diagonalReverseOffset;

        final int tempOriginalIndex = originalIndex;

        while (originalIndex > originalStart &&
            modifiedIndex > modifiedStart &&
            _elementsAreEqual(originalIndex, modifiedIndex)) {
          originalIndex--;
          modifiedIndex--;
        }
        reversePoints[diagonal] = originalIndex;

        if (deltaIsEven &&
            (diagonal - diagonalForwardBase).abs() <= numDifferences) {
          if (originalIndex <= forwardPoints[diagonal]) {
            midOriginalArr[0] = originalIndex;
            midModifiedArr[0] = modifiedIndex;

            if (tempOriginalIndex >= forwardPoints[diagonal] &&
                _maxDifferencesHistory > 0 &&
                numDifferences <= (_maxDifferencesHistory + 1)) {
              return _walkTrace(
                  diagonalForwardBase,
                  diagonalForwardStart,
                  diagonalForwardEnd,
                  diagonalForwardOffset,
                  diagonalReverseBase,
                  diagonalReverseStart,
                  diagonalReverseEnd,
                  diagonalReverseOffset,
                  forwardPoints,
                  reversePoints,
                  originalIndex,
                  originalEnd,
                  midOriginalArr,
                  modifiedIndex,
                  modifiedEnd,
                  midModifiedArr,
                  deltaIsEven,
                  quitEarlyArr);
            } else {
              return null;
            }
          }
        }
      }

      if (numDifferences <= _maxDifferencesHistory) {
        Int32List temp =
            Int32List(diagonalForwardEnd - diagonalForwardStart + 2);
        temp[0] = diagonalForwardBase - diagonalForwardStart + 1;
        _copyInt32(forwardPoints, diagonalForwardStart, temp, 1,
            diagonalForwardEnd - diagonalForwardStart + 1);
        _forwardHistory.add(temp);

        temp = Int32List(diagonalReverseEnd - diagonalReverseStart + 2);
        temp[0] = diagonalReverseBase - diagonalReverseStart + 1;
        _copyInt32(reversePoints, diagonalReverseStart, temp, 1,
            diagonalReverseEnd - diagonalReverseStart + 1);
        _reverseHistory.add(temp);
      }
    }

    return _walkTrace(
        diagonalForwardBase,
        diagonalForwardStart,
        diagonalForwardEnd,
        diagonalForwardOffset,
        diagonalReverseBase,
        diagonalReverseStart,
        diagonalReverseEnd,
        diagonalReverseOffset,
        forwardPoints,
        reversePoints,
        originalIndex,
        originalEnd,
        midOriginalArr,
        modifiedIndex,
        modifiedEnd,
        midModifiedArr,
        deltaIsEven,
        quitEarlyArr);
  }

  List<DiffChange> _prettifyChanges(List<DiffChange> changes) {
    // Shift all the changes down first
    for (int i = 0; i < changes.length; i++) {
      final DiffChange change = changes[i];
      final int originalStop =
          (i < changes.length - 1) ? changes[i + 1].originalStart : _originalElementsOrHash.length;
      final int modifiedStop =
          (i < changes.length - 1) ? changes[i + 1].modifiedStart : _modifiedElementsOrHash.length;
      final bool checkOriginal = change.originalLength > 0;
      final bool checkModified = change.modifiedLength > 0;

      while (change.originalStart + change.originalLength < originalStop &&
          change.modifiedStart + change.modifiedLength < modifiedStop &&
          (!checkOriginal ||
              _originalElementsAreEqual(change.originalStart,
                  change.originalStart + change.originalLength)) &&
          (!checkModified ||
              _modifiedElementsAreEqual(change.modifiedStart,
                  change.modifiedStart + change.modifiedLength))) {
        final bool startStrictEqual = _elementsAreStrictEqual(
            change.originalStart, change.modifiedStart);
        final bool endStrictEqual = _elementsAreStrictEqual(
            change.originalStart + change.originalLength,
            change.modifiedStart + change.modifiedLength);
        if (endStrictEqual && !startStrictEqual) {
          break;
        }
        change.originalStart++;
        change.modifiedStart++;
      }

      final List<DiffChange?> mergedChangeArr = <DiffChange?>[null];
      if (i < changes.length - 1 &&
          _changesOverlap(changes[i], changes[i + 1], mergedChangeArr)) {
        changes[i] = mergedChangeArr[0]!;
        changes.removeAt(i + 1);
        i--;
        continue;
      }
    }

    // Shift changes back up until we hit empty or whitespace-only lines
    for (int i = changes.length - 1; i >= 0; i--) {
      final DiffChange change = changes[i];

      int originalStop = 0;
      int modifiedStop = 0;
      if (i > 0) {
        final DiffChange prevChange = changes[i - 1];
        originalStop = prevChange.originalStart + prevChange.originalLength;
        modifiedStop = prevChange.modifiedStart + prevChange.modifiedLength;
      }

      final bool checkOriginal = change.originalLength > 0;
      final bool checkModified = change.modifiedLength > 0;

      int bestDelta = 0;
      int bestScore = _boundaryScore(change.originalStart, change.originalLength,
          change.modifiedStart, change.modifiedLength);

      for (int delta = 1;; delta++) {
        final int originalStart = change.originalStart - delta;
        final int modifiedStart = change.modifiedStart - delta;

        if (originalStart < originalStop || modifiedStart < modifiedStop) {
          break;
        }
        if (checkOriginal &&
            !_originalElementsAreEqual(
                originalStart, originalStart + change.originalLength)) {
          break;
        }
        if (checkModified &&
            !_modifiedElementsAreEqual(
                modifiedStart, modifiedStart + change.modifiedLength)) {
          break;
        }

        final bool touchingPreviousChange =
            (originalStart == originalStop && modifiedStart == modifiedStop);
        final int score = (touchingPreviousChange ? 5 : 0) +
            _boundaryScore(originalStart, change.originalLength, modifiedStart,
                change.modifiedLength);
        if (score > bestScore) {
          bestScore = score;
          bestDelta = delta;
        }
      }

      change.originalStart -= bestDelta;
      change.modifiedStart -= bestDelta;

      final List<DiffChange?> mergedChangeArr = <DiffChange?>[null];
      if (i > 0 &&
          _changesOverlap(changes[i - 1], changes[i], mergedChangeArr)) {
        changes[i - 1] = mergedChangeArr[0]!;
        changes.removeAt(i);
        i++;
        continue;
      }
    }

    // There could be multiple longest common substrings. Give preference to longer lines.
    if (_hasStrings) {
      for (int i = 1, len = changes.length; i < len; i++) {
        final DiffChange aChange = changes[i - 1];
        final DiffChange bChange = changes[i];
        final int matchedLength =
            bChange.originalStart - aChange.originalStart - aChange.originalLength;
        final int aOriginalStart = aChange.originalStart;
        final int bOriginalEnd = bChange.originalStart + bChange.originalLength;
        final int abOriginalLength = bOriginalEnd - aOriginalStart;
        final int aModifiedStart = aChange.modifiedStart;
        final int bModifiedEnd = bChange.modifiedStart + bChange.modifiedLength;
        final int abModifiedLength = bModifiedEnd - aModifiedStart;
        if (matchedLength < 5 &&
            abOriginalLength < 20 &&
            abModifiedLength < 20) {
          final (int, int)? t = _findBetterContiguousSequence(
              aOriginalStart, abOriginalLength, aModifiedStart, abModifiedLength,
              matchedLength);
          if (t != null) {
            final (int, int) match = t;
            if (match.$1 != aChange.originalStart + aChange.originalLength ||
                match.$2 != aChange.modifiedStart + aChange.modifiedLength) {
              aChange.originalLength = match.$1 - aChange.originalStart;
              aChange.modifiedLength = match.$2 - aChange.modifiedStart;
              bChange.originalStart = match.$1 + matchedLength;
              bChange.modifiedStart = match.$2 + matchedLength;
              bChange.originalLength = bOriginalEnd - bChange.originalStart;
              bChange.modifiedLength = bModifiedEnd - bChange.modifiedStart;
            }
          }
        }
      }
    }

    return changes;
  }

  (int, int)? _findBetterContiguousSequence(int originalStart,
      int originalLength, int modifiedStart, int modifiedLength, int desiredLength) {
    if (originalLength < desiredLength || modifiedLength < desiredLength) {
      return null;
    }
    final int originalMax = originalStart + originalLength - desiredLength + 1;
    final int modifiedMax = modifiedStart + modifiedLength - desiredLength + 1;
    int bestScore = 0;
    int bestOriginalStart = 0;
    int bestModifiedStart = 0;
    for (int i = originalStart; i < originalMax; i++) {
      for (int j = modifiedStart; j < modifiedMax; j++) {
        final int score = _contiguousSequenceScore(i, j, desiredLength);
        if (score > 0 && score > bestScore) {
          bestScore = score;
          bestOriginalStart = i;
          bestModifiedStart = j;
        }
      }
    }
    if (bestScore > 0) return (bestOriginalStart, bestModifiedStart);
    return null;
  }

  int _contiguousSequenceScore(int originalStart, int modifiedStart, int length) {
    int score = 0;
    for (int l = 0; l < length; l++) {
      if (!_elementsAreEqual(originalStart + l, modifiedStart + l)) {
        return 0;
      }
      score += _originalStringElements[originalStart + l].length;
    }
    return score;
  }

  bool _originalIsBoundary(int index) {
    if (index <= 0 || index >= _originalElementsOrHash.length - 1) {
      return true;
    }
    return _hasStrings && _whitespaceOnly.hasMatch(_originalStringElements[index]);
  }

  bool _originalRegionIsBoundary(int originalStart, int originalLength) {
    if (_originalIsBoundary(originalStart) ||
        _originalIsBoundary(originalStart - 1)) {
      return true;
    }
    if (originalLength > 0) {
      final int originalEnd = originalStart + originalLength;
      if (_originalIsBoundary(originalEnd - 1) ||
          _originalIsBoundary(originalEnd)) {
        return true;
      }
    }
    return false;
  }

  bool _modifiedIsBoundary(int index) {
    if (index <= 0 || index >= _modifiedElementsOrHash.length - 1) {
      return true;
    }
    return _hasStrings && _whitespaceOnly.hasMatch(_modifiedStringElements[index]);
  }

  bool _modifiedRegionIsBoundary(int modifiedStart, int modifiedLength) {
    if (_modifiedIsBoundary(modifiedStart) ||
        _modifiedIsBoundary(modifiedStart - 1)) {
      return true;
    }
    if (modifiedLength > 0) {
      final int modifiedEnd = modifiedStart + modifiedLength;
      if (_modifiedIsBoundary(modifiedEnd - 1) ||
          _modifiedIsBoundary(modifiedEnd)) {
        return true;
      }
    }
    return false;
  }

  int _boundaryScore(int originalStart, int originalLength, int modifiedStart,
      int modifiedLength) {
    final int originalScore =
        _originalRegionIsBoundary(originalStart, originalLength) ? 1 : 0;
    final int modifiedScore =
        _modifiedRegionIsBoundary(modifiedStart, modifiedLength) ? 1 : 0;
    return originalScore + modifiedScore;
  }

  List<DiffChange> _concatenateChanges(
      List<DiffChange> left, List<DiffChange> right) {
    final List<DiffChange?> mergedChangeArr = <DiffChange?>[null];

    if (left.isEmpty || right.isEmpty) {
      return right.isNotEmpty ? right : left;
    } else if (_changesOverlap(left.last, right.first, mergedChangeArr)) {
      // Upstream uses `new Array<DiffChange>(...)` (growable). `_prettifyChanges`
      // later calls `removeAt` on lists returned from here, so the Dart list
      // must be growable as well.
      final List<DiffChange> result = List<DiffChange>.filled(
          left.length + right.length - 1, left.first,
          growable: true);
      for (int i = 0; i < left.length - 1; i++) {
        result[i] = left[i];
      }
      result[left.length - 1] = mergedChangeArr[0]!;
      for (int i = 1; i < right.length; i++) {
        result[left.length - 1 + i] = right[i];
      }
      return result;
    } else {
      // Growable for the same reason as the merged branch above.
      final List<DiffChange> result = List<DiffChange>.filled(
          left.length + right.length, left.first,
          growable: true);
      for (int i = 0; i < left.length; i++) {
        result[i] = left[i];
      }
      for (int i = 0; i < right.length; i++) {
        result[left.length + i] = right[i];
      }
      return result;
    }
  }

  bool _changesOverlap(
      DiffChange left, DiffChange right, List<DiffChange?> mergedChangeArr) {
    _debugAssert(left.originalStart <= right.originalStart,
        'Left change is not less than or equal to right change');
    _debugAssert(left.modifiedStart <= right.modifiedStart,
        'Left change is not less than or equal to right change');

    if (left.originalStart + left.originalLength >= right.originalStart ||
        left.modifiedStart + left.modifiedLength >= right.modifiedStart) {
      final int originalStart = left.originalStart;
      int originalLength = left.originalLength;
      final int modifiedStart = left.modifiedStart;
      int modifiedLength = left.modifiedLength;

      if (left.originalStart + left.originalLength >= right.originalStart) {
        originalLength =
            right.originalStart + right.originalLength - left.originalStart;
      }
      if (left.modifiedStart + left.modifiedLength >= right.modifiedStart) {
        modifiedLength =
            right.modifiedStart + right.modifiedLength - left.modifiedStart;
      }

      mergedChangeArr[0] =
          DiffChange(originalStart, originalLength, modifiedStart, modifiedLength);
      return true;
    } else {
      mergedChangeArr[0] = null;
      return false;
    }
  }

  int _clipDiagonalBound(int diagonal, int numDifferences, int diagonalBaseIndex,
      int numDiagonals) {
    if (diagonal >= 0 && diagonal < numDiagonals) {
      return diagonal;
    }

    final int diagonalsBelow = diagonalBaseIndex;
    final int diagonalsAbove = numDiagonals - diagonalBaseIndex - 1;
    final bool diffEven = (numDifferences % 2 == 0);

    if (diagonal < 0) {
      final bool lowerBoundEven = (diagonalsBelow % 2 == 0);
      return (diffEven == lowerBoundEven) ? 0 : 1;
    } else {
      final bool upperBoundEven = (diagonalsAbove % 2 == 0);
      return (diffEven == upperBoundEven) ? numDiagonals - 1 : numDiagonals - 2;
    }
  }

  static final RegExp _whitespaceOnly = RegExp(r'^\s*$');
}

int _maxOf(int a, int b) => a > b ? a : b;

void _copyInt32(Int32List src, int srcStart, Int32List dst, int dstStart, int len) {
  for (int i = 0; i < len; i++) {
    dst[dstStart + i] = src[srcStart + i];
  }
}
