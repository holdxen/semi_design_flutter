// Upstream `diffComputer.test.ts` 的 Dart 移植（MON-CORE-10）。
//
// 来源：本地 VS Code checkout `bfbf12b35b9` 的
// `src/vs/editor/test/common/diff/diffComputer.test.ts`。
// 每个用例的 original/modified/expected 与断言方式均照搬上游；预期值来自上游源码
// 字面量，不是 Dart 当前实现输出。
//
// 除逐字段比对 changes 外，还复刻上游 `assertDiff` 的两个不变量：
//   1. 只应用 line changes 可把 original 重建为 modified；
//   2. 应用 char changes（无 charChanges 时回退到 line change）同样可重建 modified。
// 这两个不变量在 `shouldIgnoreTrimWhitespace == true` 时按上游约定跳过。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 与上游 `Constants.MAX_SAFE_SMALL_INTEGER` 相同（`1 << 30`）。
const int _maxSafeSmallInteger = 1 << 30;

/// 对应上游测试文件内定义的 `LineRange`。
class _LineRange {
  _LineRange(this.startLineNumber, this.lineCount);

  final int startLineNumber;
  final int lineCount;

  bool get isEmpty => lineCount == 0;

  int get endLineNumberExclusive => startLineNumber + lineCount;
}

/// 测试内最小的文本模型：复刻 VS Code `TextModel` 对越界 range 的夹取规则，
/// 用于按上游 `getLineEdit` / `getCharEdits` 的方式应用编辑。
class _SimpleText {
  _SimpleText(this.text) : lines = text.split('\n') {
    int offset = 0;
    for (final String line in lines) {
      lineStarts.add(offset);
      offset += line.length + 1;
    }
  }

  final String text;
  final List<String> lines;
  final List<int> lineStarts = <int>[];

  Position _validate(int lineNumber, int column) {
    final int lineCount = lines.length;
    if (lineNumber < 1) return const Position(1, 1);
    if (lineNumber > lineCount) {
      return Position(lineCount, lines[lineCount - 1].length + 1);
    }
    final int maxColumn = lines[lineNumber - 1].length + 1;
    if (column <= 1) return Position(lineNumber, 1);
    if (column >= maxColumn) return Position(lineNumber, maxColumn);
    return Position(lineNumber, column);
  }

  Range validateRange(Range range) => Range.fromPositions(
        _validate(range.startLineNumber, range.startColumn),
        _validate(range.endLineNumber, range.endColumn),
      );

  int offsetOf(Position position) =>
      lineStarts[position.lineNumber - 1] + position.column - 1;

  String getValueInRange(Range range) {
    final Range validated = validateRange(range);
    return text.substring(
        offsetOf(validated.getStartPosition()), offsetOf(validated.getEndPosition()));
  }
}

Map<String, Object?> _createCharChange(
  int originalStartLineNumber,
  int originalStartColumn,
  int originalEndLineNumber,
  int originalEndColumn,
  int modifiedStartLineNumber,
  int modifiedStartColumn,
  int modifiedEndLineNumber,
  int modifiedEndColumn,
) =>
    <String, Object?>{
      'originalStartLineNumber': originalStartLineNumber,
      'originalStartColumn': originalStartColumn,
      'originalEndLineNumber': originalEndLineNumber,
      'originalEndColumn': originalEndColumn,
      'modifiedStartLineNumber': modifiedStartLineNumber,
      'modifiedStartColumn': modifiedStartColumn,
      'modifiedEndLineNumber': modifiedEndLineNumber,
      'modifiedEndColumn': modifiedEndColumn,
    };

Map<String, Object?> _createLineChange(
  int originalStartLineNumber,
  int originalEndLineNumber,
  int modifiedStartLineNumber,
  int modifiedEndLineNumber, [
  List<Map<String, Object?>>? charChanges,
]) =>
    <String, Object?>{
      'originalStartLineNumber': originalStartLineNumber,
      'originalEndLineNumber': originalEndLineNumber,
      'modifiedStartLineNumber': modifiedStartLineNumber,
      'modifiedEndLineNumber': modifiedEndLineNumber,
      'charChanges': charChanges,
    };

Map<String, Object?> _createLineDeletion(
        int startLineNumber, int endLineNumber, int modifiedLineNumber) =>
    _createLineChange(startLineNumber, endLineNumber, modifiedLineNumber, 0);

Map<String, Object?> _createLineInsertion(
        int startLineNumber, int endLineNumber, int originalLineNumber) =>
    _createLineChange(originalLineNumber, 0, startLineNumber, endLineNumber);

(Range, String) _getLineEdit(
    ILineChange lineChange, _SimpleText modifiedModel) {
  late final _LineRange originalRange;
  if (lineChange.originalEndLineNumber == 0) {
    // Insertion
    originalRange =
        _LineRange(lineChange.originalStartLineNumber + 1, 0);
  } else {
    originalRange = _LineRange(lineChange.originalStartLineNumber,
        lineChange.originalEndLineNumber - lineChange.originalStartLineNumber + 1);
  }

  late final _LineRange modifiedRange;
  if (lineChange.modifiedEndLineNumber == 0) {
    // Deletion
    modifiedRange = _LineRange(lineChange.modifiedStartLineNumber + 1, 0);
  } else {
    modifiedRange = _LineRange(lineChange.modifiedStartLineNumber,
        lineChange.modifiedEndLineNumber - lineChange.modifiedStartLineNumber + 1);
  }

  final (Range r1, Range r2) = _diffFromLineRanges(originalRange, modifiedRange);
  return (r1, modifiedModel.getValueInRange(r2));
}

(Range, Range) _diffFromLineRanges(
    _LineRange originalRange, _LineRange modifiedRange) {
  if (originalRange.startLineNumber == 1 ||
      modifiedRange.startLineNumber == 1) {
    if (!originalRange.isEmpty && !modifiedRange.isEmpty) {
      return (
        Range(originalRange.startLineNumber, 1,
            originalRange.endLineNumberExclusive - 1, _maxSafeSmallInteger),
        Range(modifiedRange.startLineNumber, 1,
            modifiedRange.endLineNumberExclusive - 1, _maxSafeSmallInteger),
      );
    }

    // When one of them is one and one of them is empty, the other cannot be the last line of the document
    return (
      Range(originalRange.startLineNumber, 1,
          originalRange.endLineNumberExclusive, 1),
      Range(modifiedRange.startLineNumber, 1,
          modifiedRange.endLineNumberExclusive, 1),
    );
  }

  return (
    Range(originalRange.startLineNumber - 1, _maxSafeSmallInteger,
        originalRange.endLineNumberExclusive - 1, _maxSafeSmallInteger),
    Range(modifiedRange.startLineNumber - 1, _maxSafeSmallInteger,
        modifiedRange.endLineNumberExclusive - 1, _maxSafeSmallInteger),
  );
}

List<(Range, String)> _getCharEdits(
    ILineChange lineChange, _SimpleText modifiedModel) {
  if (lineChange.charChanges == null) {
    return <(Range, String)>[_getLineEdit(lineChange, modifiedModel)];
  }
  return lineChange.charChanges!.map<(Range, String)>((ICharChange c) {
    final Range originalRange = Range(c.originalStartLineNumber,
        c.originalStartColumn, c.originalEndLineNumber, c.originalEndColumn);
    final Range modifiedRange = Range(c.modifiedStartLineNumber,
        c.modifiedStartColumn, c.modifiedEndLineNumber, c.modifiedEndColumn);
    return (originalRange, modifiedModel.getValueInRange(modifiedRange));
  }).toList();
}

/// 按 VS Code `TextModel.applyEdits` 的方式把编辑应用到原文（同批编辑、范围不重叠）。
String _applyEdits(String originalText, List<(Range, String)> edits) {
  final _SimpleText model = _SimpleText(originalText);
  final List<(int start, int end, String text)> converted =
      edits.map<(int, int, String)>(((Range, String) edit) {
    final Range range = model.validateRange(edit.$1);
    return (
      model.offsetOf(range.getStartPosition()),
      model.offsetOf(range.getEndPosition()),
      edit.$2,
    );
  }).toList()
        ..sort(((int, int, String) a, (int, int, String) b) =>
            a.$1.compareTo(b.$1));

  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final (int start, int end, String text) in converted) {
    if (start < cursor) {
      throw StateError('overlapping edits: $start < $cursor');
    }
    out.write(originalText.substring(cursor, start));
    out.write(text);
    cursor = end;
  }
  out.write(originalText.substring(cursor));
  return out.toString();
}

void _assertDiff(
  List<String> originalLines,
  List<String> modifiedLines,
  List<Map<String, Object?>> expectedChanges, [
  bool shouldComputeCharChanges = true,
  bool shouldPostProcessCharChanges = false,
  bool shouldIgnoreTrimWhitespace = false,
]) {
  final DiffComputer diffComputer =
      DiffComputer(originalLines, modifiedLines, IDiffComputerOpts(
    shouldComputeCharChanges: shouldComputeCharChanges,
    shouldPostProcessCharChanges: shouldPostProcessCharChanges,
    shouldIgnoreTrimWhitespace: shouldIgnoreTrimWhitespace,
    shouldMakePrettyDiff: true,
    maxComputationTime: 0,
  ));
  final List<ILineChange> changes = diffComputer.computeDiff().changes;

  final List<Map<String, Object?>> actual =
      changes.map<Map<String, Object?>>((ILineChange lineChange) {
    return <String, Object?>{
      'originalStartLineNumber': lineChange.originalStartLineNumber,
      'originalEndLineNumber': lineChange.originalEndLineNumber,
      'modifiedStartLineNumber': lineChange.modifiedStartLineNumber,
      'modifiedEndLineNumber': lineChange.modifiedEndLineNumber,
      'charChanges': lineChange.charChanges
          ?.map<Map<String, Object?>>((ICharChange c) => _createCharChange(
                c.originalStartLineNumber,
                c.originalStartColumn,
                c.originalEndLineNumber,
                c.originalEndColumn,
                c.modifiedStartLineNumber,
                c.modifiedStartColumn,
                c.modifiedEndLineNumber,
                c.modifiedEndColumn,
              ))
          .toList(),
    };
  }).toList();

  expect(actual, equals(expectedChanges));

  if (!shouldIgnoreTrimWhitespace) {
    // The diffs should describe how to apply edits to the original text model to get to the modified text model.
    final String expectedValue = modifiedLines.join('\n');
    final _SimpleText modifiedModel = _SimpleText(expectedValue);

    {
      // Line changes:
      final List<(Range, String)> lineEdits = changes
          .map<(Range, String)>(
              (ILineChange c) => _getLineEdit(c, modifiedModel))
          .toList();
      expect(_applyEdits(originalLines.join('\n'), lineEdits), expectedValue);
    }

    if (shouldComputeCharChanges) {
      // Char changes:
      final List<(Range, String)> charEdits = changes
          .expand<(Range, String)>(
              (ILineChange c) => _getCharEdits(c, modifiedModel))
          .toList();
      expect(_applyEdits(originalLines.join('\n'), charEdits), expectedValue);
    }
  }
}


void main() {


	// ---- insertions

	test('one inserted line below', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['line', 'new line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(2, 2, 1)];
		_assertDiff(original, modified, expected);
	});

	test('two inserted lines below', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['line', 'new line', 'another new line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(2, 3, 1)];
		_assertDiff(original, modified, expected);
	});

	test('one inserted line above', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['new line', 'line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(1, 1, 0)];
		_assertDiff(original, modified, expected);
	});

	test('two inserted lines above', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['new line', 'another new line', 'line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(1, 2, 0)];
		_assertDiff(original, modified, expected);
	});

	test('one inserted line in middle', () {
		final List<String> original = <String>['line1', 'line2', 'line3', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'new line', 'line3', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(3, 3, 2)];
		_assertDiff(original, modified, expected);
	});

	test('two inserted lines in middle', () {
		final List<String> original = <String>['line1', 'line2', 'line3', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'new line', 'another new line', 'line3', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(3, 4, 2)];
		_assertDiff(original, modified, expected);
	});

	test('two inserted lines in middle interrupted', () {
		final List<String> original = <String>['line1', 'line2', 'line3', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'new line', 'line3', 'another new line', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineInsertion(3, 3, 2), _createLineInsertion(5, 5, 3)];
		_assertDiff(original, modified, expected);
	});

	// ---- deletions

	test('one deleted line below', () {
		final List<String> original = <String>['line', 'new line'];
		final List<String> modified = <String>['line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(2, 2, 1)];
		_assertDiff(original, modified, expected);
	});

	test('two deleted lines below', () {
		final List<String> original = <String>['line', 'new line', 'another new line'];
		final List<String> modified = <String>['line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(2, 3, 1)];
		_assertDiff(original, modified, expected);
	});

	test('one deleted lines above', () {
		final List<String> original = <String>['new line', 'line'];
		final List<String> modified = <String>['line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(1, 1, 0)];
		_assertDiff(original, modified, expected);
	});

	test('two deleted lines above', () {
		final List<String> original = <String>['new line', 'another new line', 'line'];
		final List<String> modified = <String>['line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(1, 2, 0)];
		_assertDiff(original, modified, expected);
	});

	test('one deleted line in middle', () {
		final List<String> original = <String>['line1', 'line2', 'new line', 'line3', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'line3', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(3, 3, 2)];
		_assertDiff(original, modified, expected);
	});

	test('two deleted lines in middle', () {
		final List<String> original = <String>['line1', 'line2', 'new line', 'another new line', 'line3', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'line3', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(3, 4, 2)];
		_assertDiff(original, modified, expected);
	});

	test('two deleted lines in middle interrupted', () {
		final List<String> original = <String>['line1', 'line2', 'new line', 'line3', 'another new line', 'line4'];
		final List<String> modified = <String>['line1', 'line2', 'line3', 'line4'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[_createLineDeletion(3, 3, 2), _createLineDeletion(5, 5, 3)];
		_assertDiff(original, modified, expected);
	});

	// ---- changes

	test('one line changed: chars inserted at the end', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['line changed'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 5, 1, 5, 1, 5, 1, 13)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('one line changed: chars inserted at the beginning', () {
		final List<String> original = <String>['line'];
		final List<String> modified = <String>['my line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 1, 1, 1, 1, 1, 1, 4)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('one line changed: chars inserted in the middle', () {
		final List<String> original = <String>['abba'];
		final List<String> modified = <String>['abzzba'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 3, 1, 3, 1, 3, 1, 5)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('one line changed: chars inserted in the middle (two spots)', () {
		final List<String> original = <String>['abba'];
		final List<String> modified = <String>['abzzbzza'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 3, 1, 3, 1, 3, 1, 5),
				_createCharChange(1, 4, 1, 4, 1, 6, 1, 8)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('one line changed: chars deleted 1', () {
		final List<String> original = <String>['abcdefg'];
		final List<String> modified = <String>['abcfg'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 4, 1, 6, 1, 4, 1, 4)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('one line changed: chars deleted 2', () {
		final List<String> original = <String>['abcdefg'];
		final List<String> modified = <String>['acfg'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 2, 1, 3, 1, 2, 1, 2),
				_createCharChange(1, 4, 1, 6, 1, 3, 1, 3)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('two lines changed 1', () {
		final List<String> original = <String>['abcd', 'efgh'];
		final List<String> modified = <String>['abcz'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 2, 1, 1, [
				_createCharChange(1, 4, 2, 5, 1, 4, 1, 5)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('two lines changed 2', () {
		final List<String> original = <String>['foo', 'abcd', 'efgh', 'BAR'];
		final List<String> modified = <String>['foo', 'abcz', 'BAR'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(2, 3, 2, 2, [
				_createCharChange(2, 4, 3, 5, 2, 4, 2, 5)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('two lines changed 3', () {
		final List<String> original = <String>['foo', 'abcd', 'efgh', 'BAR'];
		final List<String> modified = <String>['foo', 'abcz', 'zzzzefgh', 'BAR'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(2, 3, 2, 3, [
				_createCharChange(2, 4, 2, 5, 2, 4, 2, 5),
				_createCharChange(3, 1, 3, 1, 3, 1, 3, 5)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('two lines changed 4', () {
		final List<String> original = <String>['abc'];
		final List<String> modified = <String>['', '', 'axc', ''];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 4, [
				_createCharChange(1, 1, 1, 1, 1, 1, 3, 1),
				_createCharChange(1, 2, 1, 3, 3, 2, 3, 3),
				_createCharChange(1, 4, 1, 4, 3, 4, 4, 1)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('empty original sequence in char diff', () {
		final List<String> original = <String>['abc', '', 'xyz'];
		final List<String> modified = <String>['abc', 'qwe', 'rty', 'xyz'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(2, 2, 2, 3)
		];
		_assertDiff(original, modified, expected);
	});

	test('three lines changed', () {
		final List<String> original = <String>['foo', 'abcd', 'efgh', 'BAR'];
		final List<String> modified = <String>['foo', 'zzzefgh', 'xxx', 'BAR'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(2, 3, 2, 3, [
				_createCharChange(2, 1, 3, 1, 2, 1, 2, 4),
				_createCharChange(3, 5, 3, 5, 2, 8, 3, 4),
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('big change part 1', () {
		final List<String> original = <String>['foo', 'abcd', 'efgh', 'BAR'];
		final List<String> modified = <String>['hello', 'foo', 'zzzefgh', 'xxx', 'BAR'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(1, 1, 0),
			_createLineChange(2, 3, 3, 4, [
				_createCharChange(2, 1, 3, 1, 3, 1, 3, 4),
				_createCharChange(3, 5, 3, 5, 3, 8, 4, 4)
			])
		];
		_assertDiff(original, modified, expected);
	});

	test('big change part 2', () {
		final List<String> original = <String>['foo', 'abcd', 'efgh', 'BAR', 'RAB'];
		final List<String> modified = <String>['hello', 'foo', 'zzzefgh', 'xxx', 'BAR'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(1, 1, 0),
			_createLineChange(2, 3, 3, 4, [
				_createCharChange(2, 1, 3, 1, 3, 1, 3, 4),
				_createCharChange(3, 5, 3, 5, 3, 8, 4, 4)
			]),
			_createLineDeletion(5, 5, 5)
		];
		_assertDiff(original, modified, expected);
	});

	test('char change postprocessing merges', () {
		final List<String> original = <String>['abba'];
		final List<String> modified = <String>['azzzbzzzbzzza'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1, [
				_createCharChange(1, 2, 1, 4, 1, 2, 1, 13)
			])
		];
		_assertDiff(original, modified, expected, true, true);
	});

	test('ignore trim whitespace', () {
		final List<String> original = <String>['\t\t foo ', 'abcd', 'efgh', '\t\t BAR\t\t'];
		final List<String> modified = <String>['  hello\t', '\t foo   \t', 'zzzefgh', 'xxx', '   BAR   \t'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(1, 1, 0),
			_createLineChange(2, 3, 3, 4, [
				_createCharChange(2, 1, 2, 5, 3, 1, 3, 4),
				_createCharChange(3, 5, 3, 5, 4, 1, 4, 4)
			])
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('issue #12122 r.hasOwnProperty is not a function', () {
		final List<String> original = <String>['hasOwnProperty'];
		final List<String> modified = <String>['hasOwnProperty', 'and another line'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(2, 2, 1)
		];
		_assertDiff(original, modified, expected);
	});

	test('empty diff 1', () {
		final List<String> original = <String>[''];
		final List<String> modified = <String>['something'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('empty diff 2', () {
		final List<String> original = <String>[''];
		final List<String> modified = <String>['something', 'something else'];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 2)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('empty diff 3', () {
		final List<String> original = <String>['something', 'something else'];
		final List<String> modified = <String>[''];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 2, 1, 1)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('empty diff 4', () {
		final List<String> original = <String>['something'];
		final List<String> modified = <String>[''];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(1, 1, 1, 1)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('empty diff 5', () {
		final List<String> original = <String>[''];
		final List<String> modified = <String>[''];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('pretty diff 1', () {
		final List<String> original = <String>[
			'suite(function () {',
			'	test1() {',
			'		assert.ok(true);',
			'	}',
			'',
			'	test2() {',
			'		assert.ok(true);',
			'	}',
			'});',
			'',
		];
		final List<String> modified = <String>[
			'// An insertion',
			'suite(function () {',
			'	test1() {',
			'		assert.ok(true);',
			'	}',
			'',
			'	test2() {',
			'		assert.ok(true);',
			'	}',
			'',
			'	test3() {',
			'		assert.ok(true);',
			'	}',
			'});',
			'',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(1, 1, 0),
			_createLineInsertion(10, 13, 8)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('pretty diff 2', () {
		final List<String> original = <String>[
			'// Just a comment',
			'',
			'function compute(a, b, c, d) {',
			'	if (a) {',
			'		if (b) {',
			'			if (c) {',
			'				return 5;',
			'			}',
			'		}',
			'		// These next lines will be deleted',
			'		if (d) {',
			'			return -1;',
			'		}',
			'		return 0;',
			'	}',
			'}',
		];
		final List<String> modified = <String>[
			'// Here is an inserted line',
			'// and another inserted line',
			'// and another one',
			'// Just a comment',
			'',
			'function compute(a, b, c, d) {',
			'	if (a) {',
			'		if (b) {',
			'			if (c) {',
			'				return 5;',
			'			}',
			'		}',
			'		return 0;',
			'	}',
			'}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(1, 3, 0),
			_createLineDeletion(10, 13, 12),
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('pretty diff 3', () {
		final List<String> original = <String>[
			'class A {',
			'	/**',
			'	 * m1',
			'	 */',
			'	method1() {}',
			'',
			'	/**',
			'	 * m3',
			'	 */',
			'	method3() {}',
			'}',
		];
		final List<String> modified = <String>[
			'class A {',
			'	/**',
			'	 * m1',
			'	 */',
			'	method1() {}',
			'',
			'	/**',
			'	 * m2',
			'	 */',
			'	method2() {}',
			'',
			'	/**',
			'	 * m3',
			'	 */',
			'	method3() {}',
			'}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineInsertion(7, 11, 6)
		];
		_assertDiff(original, modified, expected, true, false, true);
	});

	test('issue #23636', () {
		final List<String> original = <String>[
			'if(!TextDrawLoad[playerid])',
			'{',
			'',
			'	TextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
			'	TextDrawHideForPlayer(playerid,TD_AppleJob[4]);',
			'	if(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
			'	{',
			'		for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[5+i]);',
			'	}',
			'	else',
			'	{',
			'		for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[15+i]);',
			'	}',
			'}',
			'else',
			'{',
			'	TextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
			'	TextDrawHideForPlayer(playerid,TD_AppleJob[27]);',
			'	if(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
			'	{',
			'		for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[28+i]);',
			'	}',
			'	else',
			'	{',
			'		for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[38+i]);',
			'	}',
			'}',
		];
		final List<String> modified = <String>[
			'	if(!TextDrawLoad[playerid])',
			'	{',
			'	',
			'		TextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
			'		TextDrawHideForPlayer(playerid,TD_AppleJob[4]);',
			'		if(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
			'		{',
			'			for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[5+i]);',
			'		}',
			'		else',
			'		{',
			'			for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[15+i]);',
			'		}',
			'	}',
			'	else',
			'	{',
			'		TextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
			'		TextDrawHideForPlayer(playerid,TD_AppleJob[27]);',
			'		if(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
			'		{',
			'			for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[28+i]);',
			'		}',
			'		else',
			'		{',
			'			for(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[38+i]);',
			'		}',
			'	}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				1, 27, 1, 27,
				[
					_createCharChange(1, 1, 1, 1, 1, 1, 1, 2),
					_createCharChange(2, 1, 2, 1, 2, 1, 2, 2),
					_createCharChange(3, 1, 3, 1, 3, 1, 3, 2),
					_createCharChange(4, 1, 4, 1, 4, 1, 4, 2),
					_createCharChange(5, 1, 5, 1, 5, 1, 5, 2),
					_createCharChange(6, 1, 6, 1, 6, 1, 6, 2),
					_createCharChange(7, 1, 7, 1, 7, 1, 7, 2),
					_createCharChange(8, 1, 8, 1, 8, 1, 8, 2),
					_createCharChange(9, 1, 9, 1, 9, 1, 9, 2),
					_createCharChange(10, 1, 10, 1, 10, 1, 10, 2),
					_createCharChange(11, 1, 11, 1, 11, 1, 11, 2),
					_createCharChange(12, 1, 12, 1, 12, 1, 12, 2),
					_createCharChange(13, 1, 13, 1, 13, 1, 13, 2),
					_createCharChange(14, 1, 14, 1, 14, 1, 14, 2),
					_createCharChange(15, 1, 15, 1, 15, 1, 15, 2),
					_createCharChange(16, 1, 16, 1, 16, 1, 16, 2),
					_createCharChange(17, 1, 17, 1, 17, 1, 17, 2),
					_createCharChange(18, 1, 18, 1, 18, 1, 18, 2),
					_createCharChange(19, 1, 19, 1, 19, 1, 19, 2),
					_createCharChange(20, 1, 20, 1, 20, 1, 20, 2),
					_createCharChange(21, 1, 21, 1, 21, 1, 21, 2),
					_createCharChange(22, 1, 22, 1, 22, 1, 22, 2),
					_createCharChange(23, 1, 23, 1, 23, 1, 23, 2),
					_createCharChange(24, 1, 24, 1, 24, 1, 24, 2),
					_createCharChange(25, 1, 25, 1, 25, 1, 25, 2),
					_createCharChange(26, 1, 26, 1, 26, 1, 26, 2),
					_createCharChange(27, 1, 27, 1, 27, 1, 27, 2),
				]
			)
			// _createLineInsertion(7, 11, 6)
		];
		_assertDiff(original, modified, expected, true, true, false);
	});

	test('issue #43922', () {
		final List<String> original = <String>[
			' * `yarn [install]` -- Install project NPM dependencies. This is automatically done when you first create the project. You should only need to run this if you add dependencies in `package.json`.',
		];
		final List<String> modified = <String>[
			' * `yarn` -- Install project NPM dependencies. You should only need to run this if you add dependencies in `package.json`.',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				1, 1, 1, 1,
				[
					_createCharChange(1, 9, 1, 19, 1, 9, 1, 9),
					_createCharChange(1, 58, 1, 120, 1, 48, 1, 48),
				]
			)
		];
		_assertDiff(original, modified, expected, true, true, false);
	});

	test('issue #42751', () {
		final List<String> original = <String>[
			'    1',
			'  2',
		];
		final List<String> modified = <String>[
			'    1',
			'   3',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 2, 2, 2,
				[
					_createCharChange(2, 3, 2, 4, 2, 3, 2, 5)
				]
			)
		];
		_assertDiff(original, modified, expected, true, true, false);
	});

	test('does not give character changes', () {
		final List<String> original = <String>[
			'    1',
			'  2',
			'A',
		];
		final List<String> modified = <String>[
			'    1',
			'   3',
			' A',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 3, 2, 3
			)
		];
		_assertDiff(original, modified, expected, false, false, false);
	});

	test('issue #44422: Less than ideal diff results', () {
		final List<String> original = <String>[
			'export class C {',
			'',
			'	public m1(): void {',
			'		{',
			'		//2',
			'		//3',
			'		//4',
			'		//5',
			'		//6',
			'		//7',
			'		//8',
			'		//9',
			'		//10',
			'		//11',
			'		//12',
			'		//13',
			'		//14',
			'		//15',
			'		//16',
			'		//17',
			'		//18',
			'		}',
			'	}',
			'',
			'	public m2(): void {',
			'		if (a) {',
			'			if (b) {',
			'				//A1',
			'				//A2',
			'				//A3',
			'				//A4',
			'				//A5',
			'				//A6',
			'				//A7',
			'				//A8',
			'			}',
			'		}',
			'',
			'		//A9',
			'		//A10',
			'		//A11',
			'		//A12',
			'		//A13',
			'		//A14',
			'		//A15',
			'	}',
			'',
			'	public m3(): void {',
			'		if (a) {',
			'			//B1',
			'		}',
			'		//B2',
			'		//B3',
			'	}',
			'',
			'	public m4(): boolean {',
			'		//1',
			'		//2',
			'		//3',
			'		//4',
			'	}',
			'',
			'}',
		];
		final List<String> modified = <String>[
			'export class C {',
			'',
			'	constructor() {',
			'',
			'',
			'',
			'',
			'	}',
			'',
			'	public m1(): void {',
			'		{',
			'		//2',
			'		//3',
			'		//4',
			'		//5',
			'		//6',
			'		//7',
			'		//8',
			'		//9',
			'		//10',
			'		//11',
			'		//12',
			'		//13',
			'		//14',
			'		//15',
			'		//16',
			'		//17',
			'		//18',
			'		}',
			'	}',
			'',
			'	public m4(): boolean {',
			'		//1',
			'		//2',
			'		//3',
			'		//4',
			'	}',
			'',
			'}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 0, 3, 9
			),
			_createLineChange(
				25, 55, 31, 0
			)
		];
		_assertDiff(original, modified, expected, false, false, false);
	});

	test('gives preference to matching longer lines', () {
		final List<String> original = <String>[
			'A',
			'A',
			'BB',
			'C',
		];
		final List<String> modified = <String>[
			'A',
			'BB',
			'A',
			'D',
			'E',
			'A',
			'C',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 2, 1, 0
			),
			_createLineChange(
				3, 0, 3, 6
			)
		];
		_assertDiff(original, modified, expected, false, false, false);
	});

	test('issue #119051: gives preference to fewer diff hunks', () {
		final List<String> original = <String>[
			'1',
			'',
			'',
			'2',
			'',
		];
		final List<String> modified = <String>[
			'1',
			'',
			'1.5',
			'',
			'',
			'2',
			'',
			'3',
			'',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 0, 3, 4
			),
			_createLineChange(
				5, 0, 8, 9
			)
		];
		_assertDiff(original, modified, expected, false, false, false);
	});

	test('issue #121436: Diff chunk contains an unchanged line part 1', () {
		final List<String> original = <String>[
			'if (cond) {',
			'    cmd',
			'}',
		];
		final List<String> modified = <String>[
			'if (cond) {',
			'    if (other_cond) {',
			'        cmd',
			'    }',
			'}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				1, 0, 2, 2
			),
			_createLineChange(
				2, 0, 4, 4
			)
		];
		_assertDiff(original, modified, expected, false, false, true);
	});

	test('issue #121436: Diff chunk contains an unchanged line part 2', () {
		final List<String> original = <String>[
			'if (cond) {',
			'    cmd',
			'}',
		];
		final List<String> modified = <String>[
			'if (cond) {',
			'    if (other_cond) {',
			'        cmd',
			'    }',
			'}',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				1, 0, 2, 2
			),
			_createLineChange(
				2, 2, 3, 3
			),
			_createLineChange(
				2, 0, 4, 4
			)
		];
		_assertDiff(original, modified, expected, false, false, false);
	});

	test('issue #169552: Assertion error when having both leading and trailing whitespace diffs', () {
		final List<String> original = <String>[
			'if True:',
			'    print(2)',
		];
		final List<String> modified = <String>[
			'if True:',
			'\tprint(2) ',
		];
		final List<Map<String, Object?>> expected = <Map<String, Object?>>[
			_createLineChange(
				2, 2, 2, 2,
				[
					_createCharChange(2, 1, 2, 5, 2, 1, 2, 2),
					_createCharChange(2, 13, 2, 13, 2, 10, 2, 11),
				]
			),
		];
		_assertDiff(original, modified, expected, true, false, false);
	});
}
