// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/caretOperations/test/browser/moveCarretCommand.test.ts
// @bfbf12b
// Translated 1:1. All four cases preserved.
//
// Scope note: the source uses `testCommand(lines, null, selection, factory,
// expectedLines, expectedSelection)` from editor/test/browser/testCommand.ts
// (still pending). The helpers below replay the same behaviour: build a model
// from lines, let MoveCaretCommand emit its two edit operations, apply them to
// the line, then compare line/selection with the source expectations.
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
import '../../../caretOperations/browser/move_caret_command.dart' show MoveCaretCommand;

class _Op {
  _Op(this.range, this.text);
  final IRange range;
  final String? text;
}

class _FakeBuilder implements IEditOperationBuilder {
  final List<_Op> ops = <_Op>[];
  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  void addTrackedEditOperation(IRange range, String? text,
          [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) => '';
}

class _FakeModel implements ITextModelForCommand {
  _FakeModel(this._lines);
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
  String getValueInRange(IRange range) {
    final String line = getLineContent(range.startLineNumber);
    if (range.startLineNumber != range.endLineNumber) {
      return line.substring(range.startColumn - 1);
    }
    return line.substring(range.startColumn - 1, range.endColumn - 1);
  }

  @override
  ITokenizationForCommand get tokenization => _FakeTokenization();

  /// Apply delete/insert ops the way the editor test harness does.
  List<String> apply(List<_Op> ops) {
    String line = _lines[0];
    // Monaco applies edits back-to-front so earlier offsets stay valid.
    final List<_Op> sorted = List<_Op>.from(ops)
      ..sort((_Op a, _Op b) => b.range.startColumn.compareTo(a.range.startColumn));
    for (final _Op op in sorted) {
      final int s = op.range.startColumn - 1;
      final int e = op.range.endColumn - 1;
      if (op.text == null) {
        line = line.substring(0, s) + line.substring(e);
      } else {
        line = line.substring(0, s) + op.text! + line.substring(e);
      }
    }
    return <String>[line];
  }
}

class _FakeCursorState implements ICursorStateComputerData {
  @override
  List<Object?> getInverseEditOperations() => <Object?>[];
  @override
  Selection getTrackedSelection(String id) => Selection(1, 1, 1, 1);
}

/// 1:1: helper `testMoveCaretLeftCommand`
void testMoveCaretLeftCommand(List<String> lines, Selection selection,
    List<String> expectedLines, Selection expectedSelection) {
  final _FakeModel model = _FakeModel(lines);
  final MoveCaretCommand command = MoveCaretCommand(selection, true);
  final _FakeBuilder builder = _FakeBuilder();
  command.getEditOperations(model, builder);
  final List<String> actualLines = model.apply(builder.ops);
  // testCommand keeps the original selection when the command emits no edits.
  final Selection actualSelection = builder.ops.isEmpty
      ? selection
      : command.computeCursorState(model, _FakeCursorState());
  assert(_sameLines(actualLines, expectedLines),
      'lines: expected $expectedLines, got $actualLines');
  assert(_sameSelection(actualSelection, expectedSelection),
      'selection: expected $expectedSelection, got $actualSelection');
}

/// 1:1: helper `testMoveCaretRightCommand`
void testMoveCaretRightCommand(List<String> lines, Selection selection,
    List<String> expectedLines, Selection expectedSelection) {
  final _FakeModel model = _FakeModel(lines);
  final MoveCaretCommand command = MoveCaretCommand(selection, false);
  final _FakeBuilder builder = _FakeBuilder();
  command.getEditOperations(model, builder);
  final List<String> actualLines = model.apply(builder.ops);
  // testCommand keeps the original selection when the command emits no edits.
  final Selection actualSelection = builder.ops.isEmpty
      ? selection
      : command.computeCursorState(model, _FakeCursorState());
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

/// 1:1: `test('move selection to left')`
void testMoveSelectionToLeft() {
  testMoveCaretLeftCommand(<String>['012345'], Selection(1, 3, 1, 5),
      <String>['023145'], Selection(1, 2, 1, 4));
}

/// 1:1: `test('move selection to right')`
void testMoveSelectionToRight() {
  testMoveCaretRightCommand(<String>['012345'], Selection(1, 3, 1, 5),
      <String>['014235'], Selection(1, 4, 1, 6));
}

/// 1:1: `test('move selection to left - from first column - no change')`
void testMoveSelectionToLeftFromFirstColumn() {
  testMoveCaretLeftCommand(<String>['012345'], Selection(1, 1, 1, 1),
      <String>['012345'], Selection(1, 1, 1, 1));
}

/// 1:1: `test('move selection to right - from last column - no change')`
void testMoveSelectionToRightFromLastColumn() {
  testMoveCaretRightCommand(<String>['012345'], Selection(1, 5, 1, 7),
      <String>['012345'], Selection(1, 5, 1, 7));
}

void runAll() {
  testMoveSelectionToLeft();
  testMoveSelectionToRight();
  testMoveSelectionToLeftFromFirstColumn();
  testMoveSelectionToRightFromLastColumn();
}


class _FakeTokenization implements ITokenizationForCommand {
  @override
  bool hasAccurateTokensForLine(int lineNumber) => false;
  @override
  ILineTokensForCommand getLineTokens(int lineNumber) => _FakeLineTokens();
}

class _FakeLineTokens implements ILineTokensForCommand {
  @override
  int getStandardTokenType(int tokenIndex) => 0;
  @override
  int findTokenIndexAtOffset(int offset) => 0;
}
