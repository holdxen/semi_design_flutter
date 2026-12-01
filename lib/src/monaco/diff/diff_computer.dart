// Port of the legacy `DiffComputer` from VSCode
// `src/vs/editor/common/diff/legacyLinesDiffComputer.ts`.
//
// 这层在核心 Myers 算法之上，产出编辑器直接消费的结构：
//   * `ILineChange`：行区间的增/删/改（1-based 行号，`EndLineNumber == 0` 表示插入/删除）；
//   * `ICharChange`：行内字符级变化（1-based 行列号），用于 inline diff 高亮。
//
// 关键行为（与上游一致）：
//   * 行 diff 始终「忽略行首尾空白」计算，保证结果好看；
//   * 若 `shouldIgnoreTrimWhitespace == false`，再单独把「仅空白不同」的行补成 char change；
//   * 行内 diff 只对不超过 20 行的变更块计算；
//   * `shouldPostProcessCharChanges` 会把距离过近（< 3 字符）的字符变化合并；
//   * `maxComputationTime` 到时会提前退出（`quitEarly`）。
//
// Reference: legacyLinesDiffComputer.ts @ microsoft/vscode。

import 'diff_change.dart';
import 'lcs_diff.dart';

/// 一处变更（1-based 行号）。`originalEndLineNumber == 0` 表示纯插入，
/// `modifiedEndLineNumber == 0` 表示纯删除。
abstract interface class IChange {
  int get originalStartLineNumber;
  int get originalEndLineNumber;
  int get modifiedStartLineNumber;
  int get modifiedEndLineNumber;
}

/// 字符级变更（1-based 行列号）。
abstract interface class ICharChange implements IChange {
  int get originalStartColumn;
  int get originalEndColumn;
  int get modifiedStartColumn;
  int get modifiedEndColumn;
}

/// 行级变更，附带行内字符变化。
abstract interface class ILineChange implements IChange {
  List<ICharChange>? get charChanges;
}

/// [DiffComputer.computeDiff] 的结果。
class IDiffComputerResult {
  const IDiffComputerResult({required this.quitEarly, required this.changes});

  final bool quitEarly;
  final List<ILineChange> changes;
}

/// [DiffComputer] 的选项（对应 TS `IDiffComputerOpts`）。
class IDiffComputerOpts {
  const IDiffComputerOpts({
    this.shouldComputeCharChanges = true,
    this.shouldPostProcessCharChanges = true,
    this.shouldIgnoreTrimWhitespace = false,
    this.shouldMakePrettyDiff = true,
    this.maxComputationTime = 0,
  });

  /// 是否计算行内字符变化。
  final bool shouldComputeCharChanges;

  /// 是否合并过近的字符变化（< 3 字符间隔）。
  final bool shouldPostProcessCharChanges;

  /// 是否忽略行首尾空白（为 false 时会把空白差异补成 char change）。
  final bool shouldIgnoreTrimWhitespace;

  /// 是否启用 diff 美化（`PrettifyChanges`）。
  final bool shouldMakePrettyDiff;

  /// 最大耗时（毫秒）；0 表示不限制。超时会提前退出。
  final int maxComputationTime;
}

const int _minimumMatchingCharacterLength = 3;
const int _lineFeed = 0x0A;

/// 对两段文本按行做 diff，并可选地计算行内字符变化。
class DiffComputer {
  DiffComputer(this.originalLines, this.modifiedLines, IDiffComputerOpts opts)
      : shouldComputeCharChanges = opts.shouldComputeCharChanges,
        shouldPostProcessCharChanges = opts.shouldPostProcessCharChanges,
        shouldIgnoreTrimWhitespace = opts.shouldIgnoreTrimWhitespace,
        shouldMakePrettyDiff = opts.shouldMakePrettyDiff,
        _original = _LineSequence(originalLines),
        _modified = _LineSequence(modifiedLines),
        _continueLineDiff =
            _createContinueProcessingPredicate(opts.maxComputationTime),
        _continueCharDiff = _createContinueProcessingPredicate(
            opts.maxComputationTime == 0
                ? 0
                : (opts.maxComputationTime < 5000
                    ? opts.maxComputationTime
                    : 5000));

  final bool shouldComputeCharChanges;
  final bool shouldPostProcessCharChanges;
  final bool shouldIgnoreTrimWhitespace;
  final bool shouldMakePrettyDiff;
  final List<String> originalLines;
  final List<String> modifiedLines;
  final _LineSequence _original;
  final _LineSequence _modified;
  final bool Function() _continueLineDiff;
  final bool Function() _continueCharDiff;

  IDiffComputerResult computeDiff() {
    if (originalLines.length == 1 && originalLines[0].isEmpty) {
      // empty original => fast path
      if (modifiedLines.length == 1 && modifiedLines[0].isEmpty) {
        return const IDiffComputerResult(
            quitEarly: false, changes: <ILineChange>[]);
      }
      return IDiffComputerResult(quitEarly: false, changes: <ILineChange>[
        _LineChange(1, 1, 1, modifiedLines.length, null),
      ]);
    }

    if (modifiedLines.length == 1 && modifiedLines[0].isEmpty) {
      // empty modified => fast path
      return IDiffComputerResult(quitEarly: false, changes: <ILineChange>[
        _LineChange(1, originalLines.length, 1, 1, null),
      ]);
    }

    final IDiffResult diffResult = _computeDiff(
        _original, _modified, _continueLineDiff, shouldMakePrettyDiff);
    final List<DiffChange> rawChanges = diffResult.changes;
    final bool quitEarly = diffResult.quitEarly;

    if (shouldIgnoreTrimWhitespace) {
      final List<_LineChange> lineChanges = <_LineChange>[
        for (final DiffChange change in rawChanges)
          _LineChange.createFromDiffResult(
            shouldIgnoreTrimWhitespace,
            change,
            _original,
            _modified,
            _continueCharDiff,
            shouldComputeCharChanges,
            shouldPostProcessCharChanges,
          ),
      ];
      return IDiffComputerResult(quitEarly: quitEarly, changes: lineChanges);
    }

    // Need to post-process and introduce changes where the trim whitespace is different.
    // Loop from -1 to also cover the lines before the first change.
    final List<_LineChange> result = <_LineChange>[];

    int originalLineIndex = 0;
    int modifiedLineIndex = 0;
    for (int i = -1, len = rawChanges.length; i < len; i++) {
      final DiffChange? nextChange = (i + 1 < len ? rawChanges[i + 1] : null);
      final int originalStop =
          nextChange != null ? nextChange.originalStart : originalLines.length;
      final int modifiedStop =
          nextChange != null ? nextChange.modifiedStart : modifiedLines.length;

      while (originalLineIndex < originalStop &&
          modifiedLineIndex < modifiedStop) {
        final String originalLine = originalLines[originalLineIndex];
        final String modifiedLine = modifiedLines[modifiedLineIndex];

        if (originalLine != modifiedLine) {
          // These lines differ only in trim whitespace.

          // Leading whitespace.
          {
            int originalStartColumn = _getFirstNonBlankColumn(originalLine, 1);
            int modifiedStartColumn = _getFirstNonBlankColumn(modifiedLine, 1);
            while (originalStartColumn > 1 && modifiedStartColumn > 1) {
              final int originalChar =
                  originalLine.codeUnitAt(originalStartColumn - 2);
              final int modifiedChar =
                  modifiedLine.codeUnitAt(modifiedStartColumn - 2);
              if (originalChar != modifiedChar) break;
              originalStartColumn--;
              modifiedStartColumn--;
            }

            if (originalStartColumn > 1 || modifiedStartColumn > 1) {
              _pushTrimWhitespaceCharChange(
                result,
                originalLineIndex + 1,
                1,
                originalStartColumn,
                modifiedLineIndex + 1,
                1,
                modifiedStartColumn,
              );
            }
          }

          // Trailing whitespace.
          {
            int originalEndColumn = _getLastNonBlankColumn(originalLine, 1);
            int modifiedEndColumn = _getLastNonBlankColumn(modifiedLine, 1);
            final int originalMaxColumn = originalLine.length + 1;
            final int modifiedMaxColumn = modifiedLine.length + 1;
            while (originalEndColumn < originalMaxColumn &&
                modifiedEndColumn < modifiedMaxColumn) {
              final int originalChar =
                  originalLine.codeUnitAt(originalEndColumn - 1);
              // NOTE: 上游这里对两侧都取 `originalLine`（历史实现如此），1:1 保留。
              final int modifiedChar =
                  originalLine.codeUnitAt(modifiedEndColumn - 1);
              if (originalChar != modifiedChar) break;
              originalEndColumn++;
              modifiedEndColumn++;
            }

            if (originalEndColumn < originalMaxColumn ||
                modifiedEndColumn < modifiedMaxColumn) {
              _pushTrimWhitespaceCharChange(
                result,
                originalLineIndex + 1,
                originalEndColumn,
                originalMaxColumn,
                modifiedLineIndex + 1,
                modifiedEndColumn,
                modifiedMaxColumn,
              );
            }
          }
        }
        originalLineIndex++;
        modifiedLineIndex++;
      }

      if (nextChange != null) {
        // Emit the actual change.
        result.add(_LineChange.createFromDiffResult(
          shouldIgnoreTrimWhitespace,
          nextChange,
          _original,
          _modified,
          _continueCharDiff,
          shouldComputeCharChanges,
          shouldPostProcessCharChanges,
        ));
        originalLineIndex += nextChange.originalLength;
        modifiedLineIndex += nextChange.modifiedLength;
      }
    }

    return IDiffComputerResult(quitEarly: quitEarly, changes: result);
  }

  void _pushTrimWhitespaceCharChange(
    List<_LineChange> result,
    int originalLineNumber,
    int originalStartColumn,
    int originalEndColumn,
    int modifiedLineNumber,
    int modifiedStartColumn,
    int modifiedEndColumn,
  ) {
    if (_mergeTrimWhitespaceCharChange(result, originalLineNumber,
        originalStartColumn, originalEndColumn, modifiedLineNumber,
        modifiedStartColumn, modifiedEndColumn)) {
      return;
    }

    List<_CharChange>? charChanges;
    if (shouldComputeCharChanges) {
      charChanges = <_CharChange>[
        _CharChange(originalLineNumber, originalStartColumn, originalLineNumber,
            originalEndColumn, modifiedLineNumber, modifiedStartColumn,
            modifiedLineNumber, modifiedEndColumn),
      ];
    }
    result.add(_LineChange(originalLineNumber, originalLineNumber,
        modifiedLineNumber, modifiedLineNumber, charChanges));
  }

  bool _mergeTrimWhitespaceCharChange(
    List<_LineChange> result,
    int originalLineNumber,
    int originalStartColumn,
    int originalEndColumn,
    int modifiedLineNumber,
    int modifiedStartColumn,
    int modifiedEndColumn,
  ) {
    final int len = result.length;
    if (len == 0) return false;

    final _LineChange prevChange = result[len - 1];
    if (prevChange.originalEndLineNumber == 0 ||
        prevChange.modifiedEndLineNumber == 0) {
      // Don't merge with inserts/deletes.
      return false;
    }

    if (prevChange.originalEndLineNumber == originalLineNumber &&
        prevChange.modifiedEndLineNumber == modifiedLineNumber) {
      if (shouldComputeCharChanges && prevChange.charChanges != null) {
        prevChange.charChanges!.add(_CharChange(
            originalLineNumber,
            originalStartColumn,
            originalLineNumber,
            originalEndColumn,
            modifiedLineNumber,
            modifiedStartColumn,
            modifiedLineNumber,
            modifiedEndColumn));
      }
      return true;
    }

    if (prevChange.originalEndLineNumber + 1 == originalLineNumber &&
        prevChange.modifiedEndLineNumber + 1 == modifiedLineNumber) {
      prevChange.originalEndLineNumber = originalLineNumber;
      prevChange.modifiedEndLineNumber = modifiedLineNumber;
      if (shouldComputeCharChanges && prevChange.charChanges != null) {
        prevChange.charChanges!.add(_CharChange(
            originalLineNumber,
            originalStartColumn,
            originalLineNumber,
            originalEndColumn,
            modifiedLineNumber,
            modifiedStartColumn,
            modifiedLineNumber,
            modifiedEndColumn));
      }
      return true;
    }

    return false;
  }
}

IDiffResult _computeDiff(ISequence originalSequence, ISequence modifiedSequence,
    bool Function() continueProcessingPredicate, bool pretty) {
  final LcsDiff diffAlgo = LcsDiff(
    originalSequence,
    modifiedSequence,
    (int a, int b) => continueProcessingPredicate(),
  );
  return diffAlgo.computeDiff(pretty);
}

/// 行序列：以「去掉行首尾空白后的内容」作为比较元素，但严格相等用原始行。
class _LineSequence extends ISequence {
  _LineSequence(this.lines)
      : _startColumns = List<int>.generate(
            lines.length, (int i) => _getFirstNonBlankColumn(lines[i], 1)),
        _endColumns = List<int>.generate(
            lines.length, (int i) => _getLastNonBlankColumn(lines[i], 1));

  final List<String> lines;
  final List<int> _startColumns;
  final List<int> _endColumns;

  @override
  Object getElements() => <String>[
        for (int i = 0; i < lines.length; i++)
          lines[i].substring(_startColumns[i] - 1, _endColumns[i] - 1),
      ];

  @override
  String? getStrictElement(int index) => lines[index];

  int getStartLineNumber(int i) => i + 1;

  int getEndLineNumber(int i) => i + 1;

  _CharSequence createCharSequence(
      bool shouldIgnoreTrimWhitespace, int startIndex, int endIndex) {
    final List<int> charCodes = <int>[];
    final List<int> lineNumbers = <int>[];
    final List<int> columns = <int>[];
    for (int index = startIndex; index <= endIndex; index++) {
      final String lineContent = lines[index];
      final int startColumn =
          (shouldIgnoreTrimWhitespace ? _startColumns[index] : 1);
      final int endColumn = (shouldIgnoreTrimWhitespace
          ? _endColumns[index]
          : lineContent.length + 1);
      for (int col = startColumn; col < endColumn; col++) {
        charCodes.add(lineContent.codeUnitAt(col - 1));
        lineNumbers.add(index + 1);
        columns.add(col);
      }
      if (!shouldIgnoreTrimWhitespace && index < endIndex) {
        // Add \n if trim whitespace is not ignored.
        charCodes.add(_lineFeed);
        lineNumbers.add(index + 1);
        columns.add(lineContent.length + 1);
      }
    }
    return _CharSequence(charCodes, lineNumbers, columns);
  }
}

/// 字符序列：元素是 UTF-16 code unit（换行用 `\n`），并保留每个元素的行列号。
class _CharSequence extends ISequence {
  _CharSequence(this._charCodes, this._lineNumbers, this._columns);

  final List<int> _charCodes;
  final List<int> _lineNumbers;
  final List<int> _columns;

  void _assertIndex(int index, List<int> arr) {
    if (index < 0 || index >= arr.length) {
      throw StateError('Illegal index');
    }
  }

  @override
  Object getElements() => _charCodes;

  int getStartLineNumber(int i) {
    if (i > 0 && i == _lineNumbers.length) {
      return getEndLineNumber(i - 1);
    }
    _assertIndex(i, _lineNumbers);
    return _lineNumbers[i];
  }

  int getEndLineNumber(int i) {
    if (i == -1) {
      return getStartLineNumber(i + 1);
    }
    _assertIndex(i, _lineNumbers);
    if (_charCodes[i] == _lineFeed) {
      return _lineNumbers[i] + 1;
    }
    return _lineNumbers[i];
  }

  int getStartColumn(int i) {
    if (i > 0 && i == _columns.length) {
      return getEndColumn(i - 1);
    }
    _assertIndex(i, _columns);
    return _columns[i];
  }

  int getEndColumn(int i) {
    if (i == -1) {
      return getStartColumn(i + 1);
    }
    _assertIndex(i, _columns);
    if (_charCodes[i] == _lineFeed) {
      return 1;
    }
    return _columns[i] + 1;
  }
}

/// [ICharChange] 的可变实现。
class _CharChange implements ICharChange {
  _CharChange(
    this.originalStartLineNumber,
    this.originalStartColumn,
    this.originalEndLineNumber,
    this.originalEndColumn,
    this.modifiedStartLineNumber,
    this.modifiedStartColumn,
    this.modifiedEndLineNumber,
    this.modifiedEndColumn,
  );

  @override
  int originalStartLineNumber;
  @override
  int originalStartColumn;
  @override
  int originalEndLineNumber;
  @override
  int originalEndColumn;
  @override
  int modifiedStartLineNumber;
  @override
  int modifiedStartColumn;
  @override
  int modifiedEndLineNumber;
  @override
  int modifiedEndColumn;

  static _CharChange createFromDiffChange(
    IDiffChange diffChange,
    _CharSequence originalCharSequence,
    _CharSequence modifiedCharSequence,
  ) {
    return _CharChange(
      originalCharSequence.getStartLineNumber(diffChange.originalStart),
      originalCharSequence.getStartColumn(diffChange.originalStart),
      originalCharSequence.getEndLineNumber(
          diffChange.originalStart + diffChange.originalLength - 1),
      originalCharSequence.getEndColumn(
          diffChange.originalStart + diffChange.originalLength - 1),
      modifiedCharSequence.getStartLineNumber(diffChange.modifiedStart),
      modifiedCharSequence.getStartColumn(diffChange.modifiedStart),
      modifiedCharSequence.getEndLineNumber(
          diffChange.modifiedStart + diffChange.modifiedLength - 1),
      modifiedCharSequence.getEndColumn(
          diffChange.modifiedStart + diffChange.modifiedLength - 1),
    );
  }

  @override
  String toString() => '_CharChange(original: $originalStartLineNumber:'
      '$originalStartColumn-$originalEndLineNumber:$originalEndColumn, '
      'modified: $modifiedStartLineNumber:$modifiedStartColumn-'
      '$modifiedEndLineNumber:$modifiedEndColumn)';
}

/// [ILineChange] 的可变实现（空白后处理会原地扩展行范围）。
class _LineChange implements ILineChange {
  _LineChange(
    this.originalStartLineNumber,
    this.originalEndLineNumber,
    this.modifiedStartLineNumber,
    this.modifiedEndLineNumber,
    this.charChanges,
  );

  @override
  int originalStartLineNumber;
  @override
  int originalEndLineNumber;
  @override
  int modifiedStartLineNumber;
  @override
  int modifiedEndLineNumber;
  @override
  List<_CharChange>? charChanges;

  static _LineChange createFromDiffResult(
    bool shouldIgnoreTrimWhitespace,
    IDiffChange diffChange,
    _LineSequence originalLineSequence,
    _LineSequence modifiedLineSequence,
    bool Function() continueCharDiff,
    bool shouldComputeCharChanges,
    bool shouldPostProcessCharChanges,
  ) {
    int originalStartLineNumber;
    int originalEndLineNumber;
    int modifiedStartLineNumber;
    int modifiedEndLineNumber;
    List<_CharChange>? charChanges;

    if (diffChange.originalLength == 0) {
      originalStartLineNumber =
          originalLineSequence.getStartLineNumber(diffChange.originalStart) - 1;
      originalEndLineNumber = 0;
    } else {
      originalStartLineNumber =
          originalLineSequence.getStartLineNumber(diffChange.originalStart);
      originalEndLineNumber = originalLineSequence.getEndLineNumber(
          diffChange.originalStart + diffChange.originalLength - 1);
    }

    if (diffChange.modifiedLength == 0) {
      modifiedStartLineNumber =
          modifiedLineSequence.getStartLineNumber(diffChange.modifiedStart) - 1;
      modifiedEndLineNumber = 0;
    } else {
      modifiedStartLineNumber =
          modifiedLineSequence.getStartLineNumber(diffChange.modifiedStart);
      modifiedEndLineNumber = modifiedLineSequence.getEndLineNumber(
          diffChange.modifiedStart + diffChange.modifiedLength - 1);
    }

    if (shouldComputeCharChanges &&
        diffChange.originalLength > 0 &&
        diffChange.originalLength < 20 &&
        diffChange.modifiedLength > 0 &&
        diffChange.modifiedLength < 20 &&
        continueCharDiff()) {
      final _CharSequence originalCharSequence =
          originalLineSequence.createCharSequence(
              shouldIgnoreTrimWhitespace,
              diffChange.originalStart,
              diffChange.originalStart + diffChange.originalLength - 1);
      final _CharSequence modifiedCharSequence =
          modifiedLineSequence.createCharSequence(
              shouldIgnoreTrimWhitespace,
              diffChange.modifiedStart,
              diffChange.modifiedStart + diffChange.modifiedLength - 1);

      if ((originalCharSequence.getElements() as List<int>).isNotEmpty &&
          (modifiedCharSequence.getElements() as List<int>).isNotEmpty) {
        List<DiffChange> rawChanges = _computeDiff(
                originalCharSequence, modifiedCharSequence, continueCharDiff, true)
            .changes;

        if (shouldPostProcessCharChanges) {
          rawChanges = _postProcessCharChanges(rawChanges);
        }

        charChanges = <_CharChange>[
          for (final DiffChange change in rawChanges)
            _CharChange.createFromDiffChange(
                change, originalCharSequence, modifiedCharSequence),
        ];
      }
    }

    return _LineChange(originalStartLineNumber, originalEndLineNumber,
        modifiedStartLineNumber, modifiedEndLineNumber, charChanges);
  }

  @override
  String toString() => '_LineChange(original: $originalStartLineNumber-'
      '$originalEndLineNumber, modified: $modifiedStartLineNumber-'
      '$modifiedEndLineNumber, chars: ${charChanges?.length})';
}

/// 合并间隔小于 [minimumMatchingCharacterLength] 的字符变化。
List<DiffChange> _postProcessCharChanges(List<DiffChange> rawChanges) {
  if (rawChanges.length <= 1) return rawChanges;

  final List<DiffChange> result = <DiffChange>[rawChanges[0]];
  DiffChange prevChange = result[0];

  for (int i = 1; i < rawChanges.length; i++) {
    final DiffChange currChange = rawChanges[i];

    final int originalMatchingLength = currChange.originalStart -
        (prevChange.originalStart + prevChange.originalLength);
    final int modifiedMatchingLength = currChange.modifiedStart -
        (prevChange.modifiedStart + prevChange.modifiedLength);
    final int matchingLength = originalMatchingLength < modifiedMatchingLength
        ? originalMatchingLength
        : modifiedMatchingLength;

    if (matchingLength < _minimumMatchingCharacterLength) {
      prevChange.originalLength =
          (currChange.originalStart + currChange.originalLength) -
              prevChange.originalStart;
      prevChange.modifiedLength =
          (currChange.modifiedStart + currChange.modifiedLength) -
              prevChange.modifiedStart;
    } else {
      result.add(currChange);
      prevChange = currChange;
    }
  }

  return result;
}

int _getFirstNonBlankColumn(String txt, int defaultValue) {
  final int r = _firstNonWhitespaceIndex(txt);
  if (r == -1) return defaultValue;
  return r + 1;
}

int _getLastNonBlankColumn(String txt, int defaultValue) {
  final int r = _lastNonWhitespaceIndex(txt);
  if (r == -1) return defaultValue;
  return r + 2;
}

int _firstNonWhitespaceIndex(String str) {
  for (int i = 0; i < str.length; i++) {
    final int chCode = str.codeUnitAt(i);
    if (chCode != 0x20 && chCode != 0x09) return i;
  }
  return -1;
}

int _lastNonWhitespaceIndex(String str, [int? startIndex]) {
  for (int i = startIndex ?? str.length - 1; i >= 0; i--) {
    final int chCode = str.codeUnitAt(i);
    if (chCode != 0x20 && chCode != 0x09) return i;
  }
  return -1;
}

bool Function() _createContinueProcessingPredicate(int maximumRuntime) {
  if (maximumRuntime == 0) return () => true;
  final DateTime startTime = DateTime.now();
  return () =>
      DateTime.now().difference(startTime).inMilliseconds < maximumRuntime;
}