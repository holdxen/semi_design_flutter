// Upstream-derived tests for the goto-line parser (MON-F-24).
//
// Reference: `src/vs/editor/contrib/quickAccess/browser/gotoLineQuickAccess.ts`
// (`AbstractGotoLineQuickAccessProvider.parsePosition`) and its test
// `test/browser/gotoLineQuickAccess.test.ts`. Every vector below is lifted from
// the upstream test suite (line / line,column / offset / negative / tabs /
// clamping), plus boundary and malformed inputs.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

Document _document() =>
    Document.create('line 1\nline 2\nline 3\nline 4\nline 5');

Document _tabDocument() => Document.create('\tline 1\n\t\tline 2\n\tline 3');

GotoLineResult _parse(Document model, String input, {bool zeroBased = false}) =>
    GotoLineParser.parse(model, input, useZeroBasedOffset: zeroBased);

void _runTest(
  String input,
  int expectedLine, {
  int? expectedColumn,
  bool zeroBased = false,
}) {
  final Document model = _document();
  final GotoLineResult result = _parse(model, input, zeroBased: zeroBased);
  expect(result.lineNumber, expectedLine, reason: input);
  expect(result.column, expectedColumn ?? 1, reason: input);
}

void _runTabTest(
  String input,
  int expectedLine, {
  int? expectedColumn,
  bool zeroBased = false,
}) {
  final Document model = _tabDocument();
  final GotoLineResult result = _parse(model, input, zeroBased: zeroBased);
  expect(result.lineNumber, expectedLine, reason: input);
  expect(result.column, expectedColumn ?? 1, reason: input);
}

void main() {
  test('parsePosition works as expected (upstream vectors)', () {
    // :line — negative lines count from the end and everything clamps.
    _runTest('-100', 1);
    _runTest('-5', 1);
    _runTest('-1', 5);
    _runTest('0', 1);
    _runTest('1', 1);
    _runTest('2', 2);
    _runTest('5', 5);
    _runTest('6', 5);
    _runTest('7', 5);
    _runTest('100', 5);

    // :line,column — visible column, negative columns from line end.
    _runTest('2:-100', 2, expectedColumn: 1);
    _runTest('2:-5', 2, expectedColumn: 2);
    _runTest('2:-1', 2, expectedColumn: 6);
    _runTest('2:0', 2, expectedColumn: 1);
    _runTest('2:1', 2, expectedColumn: 1);
    _runTest('2:2', 2, expectedColumn: 2);
    _runTest('2:6', 2, expectedColumn: 6);
    _runTest('2:7', 2, expectedColumn: 7);
    _runTest('2:8', 2, expectedColumn: 7);
    _runTest('2:100', 2, expectedColumn: 7);

    // ::offset (1-based).
    _runTest(':-1000', 1, expectedColumn: 1);
    _runTest(':-10', 4, expectedColumn: 5);
    _runTest(':-1', 5, expectedColumn: 7);
    _runTest(':0', 1, expectedColumn: 1);
    _runTest(':1', 1, expectedColumn: 1);
    _runTest(':10', 2, expectedColumn: 3);
    _runTest(':1000', 5, expectedColumn: 7);

    // offset (0-based).
    _runTest(':-1000', 1, expectedColumn: 1, zeroBased: true);
    _runTest(':-10', 4, expectedColumn: 4, zeroBased: true);
    _runTest(':-1', 5, expectedColumn: 6, zeroBased: true);
    _runTest(':0', 1, expectedColumn: 1, zeroBased: true);
    _runTest(':1', 1, expectedColumn: 2, zeroBased: true);
    _runTest(':10', 2, expectedColumn: 4, zeroBased: true);
    _runTest(':1000', 5, expectedColumn: 7, zeroBased: true);

    // :line#column, :line,column and whitespace.
    _runTest('-1#6', 5, expectedColumn: 6);
    _runTest('2,4', 2, expectedColumn: 4);
    _runTest('  2  :  3  ', 2, expectedColumn: 3);
  });

  test('parsePosition works with tabs (upstream vectors)', () {
    _runTabTest('1:1', 1, expectedColumn: 1);
    _runTabTest('1:2', 1, expectedColumn: 1);
    _runTabTest('1:3', 1, expectedColumn: 1);
    _runTabTest('1:4', 1, expectedColumn: 2);
    _runTabTest('1:5', 1, expectedColumn: 2);
    _runTabTest('1:6', 1, expectedColumn: 3);
    _runTabTest('1:11', 1, expectedColumn: 8);
    _runTabTest('1:12', 1, expectedColumn: 8);
    _runTabTest('1:-5', 1, expectedColumn: 3);
    _runTabTest('1:-6', 1, expectedColumn: 2);
    _runTabTest('1:-7', 1, expectedColumn: 2);
    _runTabTest('1:-8', 1, expectedColumn: 1);
    _runTabTest('1:-9', 1, expectedColumn: 1);
    _runTabTest('1:-10', 1, expectedColumn: 1);
    _runTabTest('1:-11', 1, expectedColumn: 1);
    _runTabTest('2:1', 2, expectedColumn: 1);
    _runTabTest('2:2', 2, expectedColumn: 1);
    _runTabTest('2:3', 2, expectedColumn: 1);
    _runTabTest('2:4', 2, expectedColumn: 2);
    _runTabTest('2:5', 2, expectedColumn: 2);
    _runTabTest('2:8', 2, expectedColumn: 3);
    _runTabTest('2:9', 2, expectedColumn: 3);
    _runTabTest('2:11', 2, expectedColumn: 5);
  });

  test('invalid and empty input yields no position and an upstream-style prompt', () {
    final Document model = _document();
    for (final String input in <String>['', '   ', 'abc', ':', '::', 'x:1']) {
      final GotoLineResult result = _parse(model, input);
      expect(result.lineNumber, isNull, reason: input);
      expect(result.position, isNull, reason: input);
      expect(result.label, isNotEmpty, reason: input);
    }
    // `:` enters offset mode even when the offset is missing.
    expect(_parse(model, ':').inOffsetMode, isTrue);
    expect(_parse(model, '2').inOffsetMode, isFalse);

    // Missing column after a separator keeps the line and defaults to column 1.
    final GotoLineResult missingColumn = _parse(model, '2:abc');
    expect(missingColumn.lineNumber, 2);
    expect(missingColumn.column, 1);
    expect(missingColumn.label, contains('列号'));

    // JavaScript `parseInt` prefix semantics: trailing characters are ignored.
    expect(_parse(model, '2abc').lineNumber, 2);
    expect(_parse(model, '2:3xyz').column, 3);
  });

  test('prompts mention the target position or the valid range', () {
    final Document model = _document();
    expect(_parse(model, '2:3').label, '按 Enter 转到第 2 行第 3 列。');
    expect(_parse(model, '2').label, '按 Enter 转到第 2 行，或输入冒号添加列号。');
    expect(_parse(model, '').label, '输入要转到的行号（1 至 5）。');
    expect(_parse(model, '2:').label, '按 Enter 转到第 2 行，或输入列号（1 至 7）。');
    expect(_parse(model, ':').label, '输入要转到的字符位置（1 至 34）。');
    expect(_parse(model, ':', zeroBased: true).label, '输入要转到的字符位置（0 至 33）。');
  });

  test('offset mode uses one-based offsets and clamps at both ends', () {
    final Document model = _document();
    // Offset 1 (1-based) is the first character; 35 is the last position of
    // the buffer (line 5, column 7).
    void expectPosition(String input, int line, int column) {
      final result = _parse(model, input);
      expect(result.lineNumber, line, reason: input);
      expect(result.column, column, reason: input);
    }

    expectPosition(':1', 1, 1);
    expectPosition(':2', 1, 2);
    expectPosition(':34', 5, 6);
    expectPosition(':35', 5, 7);
    // `:0` clamps to the first position.
    expectPosition(':0', 1, 1);
    // Negative offsets count back from the end.
    expectPosition(':-1', 5, 7);
    expectPosition(':-6', 5, 2);
  });

  test('visible-column helpers agree with upstream CursorColumns', () {
    // \tline 1: tab stops at 0, 4.
    expect(visibleColumnFromColumn('\tline 1', 1, 4), 0);
    expect(visibleColumnFromColumn('\tline 1', 2, 4), 4);
    expect(visibleColumnFromColumn('\tline 1', 8, 4), 10);
    expect(columnFromVisibleColumn('\tline 1', 0, 4), 1);
    expect(columnFromVisibleColumn('\tline 1', 1, 4), 1);
    expect(columnFromVisibleColumn('\tline 1', 3, 4), 2);
    expect(columnFromVisibleColumn('\tline 1', 4, 4), 2);
    expect(columnFromVisibleColumn('\tline 1', 10, 4), 8);
    // Full-width characters occupy two visible columns.
    expect(visibleColumnFromColumn('中a', 2, 4), 2);
    expect(columnFromVisibleColumn('中a', 2, 4), 2);
  });

  test('GotoLinePreferences mirrors the upstream storage key and toggle', () {
    expect(GotoLinePreferences.storageKey, 'gotoLine.useZeroBasedOffset');
    final GotoLinePreferences preferences = GotoLinePreferences();
    expect(preferences.useZeroBasedOffset, isFalse);
    preferences.useZeroBasedOffset = true;
    expect(preferences.useZeroBasedOffset, isTrue);
    preferences.useZeroBasedOffset = true;
    expect(preferences.useZeroBasedOffset, isTrue);
    preferences.useZeroBasedOffset = false;
    expect(preferences.useZeroBasedOffset, isFalse);
  });

  test('the picker strips exactly one ":" quick-access prefix', () {
    // Upstream `updatePickerAndEditor`: `picker.value.trim().substring(1)` with
    // `GO_TO_LINE_PREFIX = ':'`, so `:3` is line 3 and `::3` is offset 3.
    final Document model = _document();
    GotoLineResult picker(String value) =>
        GotoLineParser.parsePickerValue(model, value);

    expect(picker(':3').lineNumber, 3);
    expect(picker(':3').column, 1);
    expect(picker(':3').inOffsetMode, isFalse);
    expect(picker(' :3 ').lineNumber, 3);
    expect(picker(':3:2').lineNumber, 3);
    expect(picker(':3:2').column, 2);

    // `::` (offset prefix) keeps the second colon for `parsePosition`.
    expect(picker('::3').inOffsetMode, isTrue);
    expect(picker('::3').lineNumber, 1);
    expect(picker('::3').column, 3);
    expect(picker('::10').lineNumber, 2);
    expect(picker('::10').column, 3);

    // A bare `:` leaves the line prompt (the value is empty after the prefix);
    // `::` leaves the offset prompt.
    expect(picker(':').inOffsetMode, isFalse);
    expect(picker(':').lineNumber, isNull);
    expect(picker(':').label, '输入要转到的行号（1 至 5）。');
    expect(picker('::').inOffsetMode, isTrue);
    expect(picker('::').lineNumber, isNull);

    // Values without a prefix are the post-prefix value already, exactly the
    // shape upstream's `parsePosition` tests use.
    expect(picker('2:3').lineNumber, 2);
    expect(picker('2:3').column, 3);
    expect(picker('-1').lineNumber, 5);
  });

  test('the preview range is the collapsed `toRange(lineNumber, column)`', () {
    // Upstream `toRange` builds a zero-width range at the target position; the
    // picker reveals it (`revealRangeInCenter`) and decorates it whole-line.
    final Document model = _document();
    final GotoLineResult at = GotoLineParser.parse(model, '2:3');
    expect(at.range, isNotNull);
    expect(at.range!.startLineNumber, 2);
    expect(at.range!.startColumn, 3);
    expect(at.range!.endLineNumber, 2);
    expect(at.range!.endColumn, 3);

    final GotoLineResult lineOnly = GotoLineParser.parse(model, '4');
    expect(lineOnly.range!.startLineNumber, 4);
    expect(lineOnly.range!.startColumn, 1);

    // Invalid input clears the preview: no range.
    expect(GotoLineParser.parse(model, 'abc').range, isNull);
    expect(GotoLineParser.parsePickerValue(model, ':').range, isNull);
  });

  test('valid items expose the upstream item aria label', () {
    // Upstream `item.ariaLabel`:
    // lineNumber ? "Go to line {0}, column {1}. Press Enter to navigate." : label.
    final Document model = _document();
    final GotoLineResult valid = GotoLineParser.parse(model, '2:3');
    expect(valid.ariaLabel, '按 Enter 转到第 2 行第 3 列。');
    final GotoLineResult invalid = GotoLineParser.parse(model, 'abc');
    expect(invalid.ariaLabel, invalid.label);
  });
}
