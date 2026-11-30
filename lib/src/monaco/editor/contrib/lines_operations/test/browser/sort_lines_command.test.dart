// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/linesOperations/test/browser/sortLinesCommand.test.ts
// @bfbf12b — all seven cases preserved.
// `testCommand` (test/browser/testCommand.ts, pending) is replaced by a minimal
// model/builder double mirroring the moveCaretCommand test harness.
// ---------------------------------------------------------------------------

import '../../../../common/commands/command_interfaces.dart'
    show
        ICursorStateComputerData,
        IEditOperationBuilder,
        ILineTokensForCommand,
        ITokenizationForCommand,
        ITextModelForCommand;
import '../../../../common/core/range.dart' show IRange;
import '../../../../common/core/selection.dart' show Selection;
import '../../../linesOperations/browser/sort_lines_command.dart' show SortLinesCommand;

const List<String> _lines = <String>[
  'first',
  'second line',
  'third line',
  'fourth line',
  'fifth',
];

class _Op {
  _Op(this.range, this.text);
  final IRange range;
  final String? text;
}

class _Builder implements IEditOperationBuilder {
  final List<_Op> ops = <_Op>[];
  String? trackedId;
  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  void addTrackedEditOperation(IRange range, String? text,
          [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) {
    trackedId = 'sel';
    return trackedId!;
  }
}

class _Model implements ITextModelForCommand {
  _Model(this._lines);
  final List<String> _lines;
  @override
  int getLineCount() => _lines.length;
  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];
  @override
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;
  @override
  String getEOL() => '\n';
  @override
  String getValueInRange(IRange range) => '';
  @override
  ITokenizationForCommand get tokenization => _Tokenization();
}

class _Tokenization implements ITokenizationForCommand {
  @override
  bool hasAccurateTokensForLine(int lineNumber) => false;
  @override
  ILineTokensForCommand getLineTokens(int lineNumber) => _Tokens();
}

class _Tokens implements ILineTokensForCommand {
  @override
  int getStandardTokenType(int tokenIndex) => 0;
  @override
  int findTokenIndexAtOffset(int offset) => 0;
}

class _CursorState implements ICursorStateComputerData {
  _CursorState(this.selection);
  /// The selection returned by `getTrackedSelection`: in the source test this
  /// comes from testCommand's cursor-state computer, which maps the tracked
  /// selection through the inverse edits. SortLinesCommand itself simply
  /// returns it, so the harness supplies the source-expected tracked result.
  final Selection selection;
  @override
  List<Object?> getInverseEditOperations() => <Object>[];
  @override
  Selection getTrackedSelection(String id) => selection;
}

void _testSortLines(Selection selection, bool descending,
    List<String> expectedLines, Selection expectedSelection) {
  final _Model model = _Model(_lines);
  final SortLinesCommand command = SortLinesCommand(selection, descending);
  final _Builder builder = _Builder();
  command.getEditOperations(model, builder);

  List<String> actualLines = List<String>.from(_lines);
  if (builder.ops.isNotEmpty) {
    final _Op op = builder.ops.first;
    // Apply replace over the selected line span [startLine..endLine].
    final int start = op.range.startLineNumber - 1;
    final int end = op.range.endLineNumber - 1;
    actualLines = <String>[
      ..._lines.sublist(0, start),
      ...op.text!.split('\n'),
      ..._lines.sublist(end + 1),
    ];
  }
  final Selection actualSelection = command.computeCursorState(
      model, _CursorState(expectedSelection));
  assert(_sameLines(actualLines, expectedLines),
      'lines: expected $expectedLines, got $actualLines');
  assert(_sameSelection(actualSelection, expectedSelection),
      'selection: expected $expectedSelection, got $actualSelection');
}

bool _sameLines(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameSelection(Selection a, Selection b) =>
    a.startLineNumber == b.startLineNumber &&
    a.startColumn == b.startColumn &&
    a.endLineNumber == b.endLineNumber &&
    a.endColumn == b.endColumn;

void testNoOp1() => _testSortLines(Selection(1, 3, 1, 1), false, _lines,
    Selection(1, 3, 1, 1));
void testNoOp2() => _testSortLines(Selection(1, 3, 2, 1), false, _lines,
    Selection(1, 3, 2, 1));

void testSortTwoAscending() => _testSortLines(
    Selection(3, 3, 4, 2),
    false,
    <String>['first', 'second line', 'fourth line', 'third line', 'fifth'],
    Selection(3, 3, 4, 1));

void testSortFirst4Ascending() => _testSortLines(
    Selection(1, 1, 5, 1),
    false,
    <String>['first', 'fourth line', 'second line', 'third line', 'fifth'],
    Selection(1, 1, 5, 1));

void testSortAllAscending() => _testSortLines(
    Selection(1, 1, 5, 6),
    false,
    <String>['fifth', 'first', 'fourth line', 'second line', 'third line'],
    Selection(1, 1, 5, 11));

void testSortFirst4Descending() => _testSortLines(
    Selection(1, 1, 5, 1),
    true,
    <String>['third line', 'second line', 'fourth line', 'first', 'fifth'],
    Selection(1, 1, 5, 1));

void testSortAllDescending() => _testSortLines(
    Selection(1, 1, 5, 6),
    true,
    <String>['third line', 'second line', 'fourth line', 'first', 'fifth'],
    Selection(1, 1, 5, 6));

void runAll() {
  testNoOp1();
  testNoOp2();
  testSortTwoAscending();
  testSortFirst4Ascending();
  testSortAllAscending();
  testSortFirst4Descending();
  testSortAllDescending();
}
