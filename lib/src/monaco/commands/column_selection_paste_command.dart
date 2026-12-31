// Port of `ColumnSelectionPasteCommand`
// (`src/vs/editor/common/commands/columnSelectionPasteCommand.ts:13-74`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/commands/columnSelectionPasteCommand.ts:13-74` —
//     the command itself. `getEditOperations` (`:22-53`) emits one edit
//     operation per pasted row: row 0 replaces the whole selection, row *i*
//     > 0 is a caret insert at the block's visible column on
//     `selection.endLineNumber + i` (padded to the block column when that
//     column sits at/after the line's end), and rows past the end of the
//     document are appended after the last line as one `'\n' + padding + …`
//     edit. `_padTextToBlockWidth` (`:55-68`) right-pads every pasted row to
//     the widest visible column of the block, and `computeCursorState`
//     (`:70-73`) leaves the caret at the end position of the *last* edit
//     operation the command added.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:711-733` —
//     `PasteOperation.getEdits` routes here only when
//     `isBlock && config.multiCursorPaste === 'spread' && selections.length
//     === 1` (`:712`), and `_blockPaste` (`:725-733`) builds the command from
//     `strings.splitLines(text)`, `config.tabSize` and
//     `shouldOvertypeOnPaste = config.overtypeOnPaste && config.inputMode ===
//     'overtype'`, wrapped in an `EditOperationResult` with
//     `shouldPushStackElementBefore: true` / `shouldPushStackElementAfter:
//     true` (`:730-731`).
//   * `src/vs/editor/common/commands/replaceCommand.ts:35-77,214-238` —
//     `ReplaceCommand` vs `ReplaceOvertypeCommand` (chosen by `overtype`) and
//     the module-level `addPositiveOffsetToModelPosition` that stretches the
//     overtype range past the replaced one.
//   * `src/vs/editor/common/core/cursorColumns.ts:41,83` —
//     `visibleColumnFromColumn` / `columnFromVisibleColumn`, reused from
//     `goto_line.dart` exactly as `column_selection.dart` does.
//   * `src/vs/editor/test/browser/controller/columnSelectionPaste.test.ts` —
//     the oracle for every behaviour encoded here.
//
// Port shape: the controller does not build upstream `ICommand`s, it builds
// pre-edit `_EditPlan`s, so `getEditOperations` returns the pre-edit offset
// range + inserted text of each `builder.addTrackedEditOperation` call, and
// `computeCursorState` returns a post-edit caret *offset* for the controller
// to materialise after the edit has been applied.

import 'dart:math' as math;

import '../controller/goto_line.dart'
    show columnFromVisibleColumn, visibleColumnFromColumn;
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/selection.dart';

/// One `builder.addTrackedEditOperation(range, text)` call of
/// `ColumnSelectionPasteCommand.getEditOperations`, in pre-edit UTF-16
/// offsets (`columnSelectionPasteCommand.ts:22-53`).
class ColumnPasteEditOperation {
  const ColumnPasteEditOperation({
    required this.startOffset,
    required this.endOffset,
    required this.text,
  });

  /// Start of the replaced range, pre-edit.
  final int startOffset;

  /// End of the replaced range, pre-edit. Equal to [startOffset] for the
  /// caret inserts of rows > 0 and for the end-of-document append.
  final int endOffset;

  /// Inserted text (may be empty upstream; never empty here).
  final String text;

  /// Length delta this operation contributes to the document.
  int get delta => text.length - (endOffset - startOffset);
}

/// 1:1: `ColumnSelectionPasteCommand` (`columnSelectionPasteCommand.ts:13-74`).
class ColumnSelectionPasteCommand {
  ColumnSelectionPasteCommand({
    required this.selection,
    required this.text,
    required this.tabSize,
    this.overtype = false,
  });

  /// The (single) selection the block is pasted into — upstream's `_selection`.
  ///
  /// Its normalised `startLine/startColumn`/`endLine/endColumn` are the block
  /// anchor; upstream's `Selection extends Range`, so row 0's replace range
  /// *is* this selection (`columnSelectionPasteCommand.ts:41`).
  final Selection selection;

  /// `strings.splitLines(text)` (`cursorTypeEditOperations.ts:726`).
  final List<String> text;

  /// `config.tabSize` (`cursorTypeEditOperations.ts:727`).
  final int tabSize;

  /// `shouldOvertypeOnPaste = config.overtypeOnPaste && config.inputMode ===
  /// 'overtype'` (`cursorTypeEditOperations.ts:727`); picks
  /// `ReplaceOvertypeCommand` over `ReplaceCommand`.
  final bool overtype;

  /// 1:1: `getEditOperations` (`columnSelectionPasteCommand.ts:22-53`).
  List<ColumnPasteEditOperation> getEditOperations(Document model) {
    final int visibleColumn = visibleColumnFromColumn(
      model.getLineContent(selection.startLineNumber),
      selection.startColumn,
      tabSize,
    );
    final List<String> lines = _padTextToBlockWidth(visibleColumn);
    final int lineCount = model.getLineCount();
    final List<ColumnPasteEditOperation> operations =
        <ColumnPasteEditOperation>[];

    for (int i = 0; i < lines.length; i++) {
      final int lineNumber = selection.endLineNumber + i;
      if (lineNumber > lineCount) {
        // Rows past the end of the document are appended after the last line
        // in one edit, left-padded to the block column
        // (`columnSelectionPasteCommand.ts:30-36`).
        final int endColumn = model.getLineMaxColumn(lineCount);
        final String padding = ' ' * visibleColumn;
        final String separator = '\n$padding';
        final String appendedText =
            '$separator${lines.sublist(i).join(separator)}';
        operations.add(
          ColumnPasteEditOperation(
            startOffset: model.getOffsetAt(lineCount, endColumn),
            endOffset: model.getOffsetAt(lineCount, endColumn),
            text: appendedText,
          ),
        );
        break;
      }

      String lineText = lines[i];
      int startOffset;
      int endOffset;
      if (i == 0) {
        // Row 0 replaces the whole (normalised) selection
        // (`columnSelectionPasteCommand.ts:40-42`).
        startOffset = model.getOffsetAt(
          selection.startLineNumber,
          selection.startColumn,
        );
        endOffset = model.getOffsetAt(
          selection.endLineNumber,
          selection.endColumn,
        );
      } else {
        final String lineContent = model.getLineContent(lineNumber);
        final int column = columnFromVisibleColumn(
          lineContent,
          visibleColumn,
          tabSize,
        );
        startOffset = model.getOffsetAt(lineNumber, column);
        endOffset = startOffset;
        if (column == model.getLineMaxColumn(lineNumber)) {
          // The block column is at/past this line's end: pad up to it so the
          // row lines up with the rows above (`:46-49`).
          final int endVisibleColumn = visibleColumnFromColumn(
            lineContent,
            column,
            tabSize,
          );
          lineText =
              ' ' * math.max(0, visibleColumn - endVisibleColumn) + lineText;
        }
      }

      if (overtype) {
        final ({int start, int end}) stretched = _overtypeReplaceRange(
          model,
          startOffset,
          endOffset,
          lineText,
        );
        startOffset = stretched.start;
        endOffset = stretched.end;
      }

      operations.add(
        ColumnPasteEditOperation(
          startOffset: startOffset,
          endOffset: endOffset,
          text: lineText,
        ),
      );
    }
    return operations;
  }

  /// 1:1: `computeCursorState` (`columnSelectionPasteCommand.ts:70-73`) —
  /// `Selection.fromPositions(operations[operations.length - 1].range.
  /// getEndPosition())`.
  ///
  /// Upstream reads the inverse edit operations of *this* command, ordered by
  /// the edit's `minor` (`cursor.ts:833-842`), i.e. in the order the
  /// operations were added, and takes the last one. The inverse of a replace
  /// is the inserted text in **post-edit** coordinates, so the caret is the
  /// post-edit end of the last-added operation's inserted text — which is what
  /// this returns, as a UTF-16 offset into the post-edit document.
  ///
  /// The post-edit start of an operation is its pre-edit start plus the
  /// accumulated length delta of every operation the buffer applies before
  /// it — the operations sorted ascending by (start, end, added index), which
  /// is exactly `_sortOpsAscending`
  /// (`piece_tree_text_buffer.dart:480-487`) together with
  /// `_doApplyEdits`' descending application
  /// (`piece_tree_text_buffer.dart:626-675`). For a block paste the
  /// last-added operation is also the last in that ascending order (row 0 is
  /// lowest, the end-of-document append is highest), so the loop below stops
  /// with every other operation's delta counted.
  /// `computeCursorState` ([operations]) lets a caller that already ran
  /// [getEditOperations] reuse that list instead of deriving it twice.
  int computeCursorState(
    Document model, [
    List<ColumnPasteEditOperation>? operations,
  ]) {
    final List<ColumnPasteEditOperation> resolved =
        operations ?? getEditOperations(model);
    final int last = resolved.length - 1;
    final List<int> order = List<int>.generate(resolved.length, (int i) => i)
      ..sort((int a, int b) {
        final int startCmp = resolved[a].startOffset.compareTo(
          resolved[b].startOffset,
        );
        if (startCmp != 0) return startCmp;
        final int endCmp = resolved[a].endOffset.compareTo(
          resolved[b].endOffset,
        );
        if (endCmp != 0) return endCmp;
        return a - b;
      });
    int delta = 0;
    for (final int index in order) {
      if (index == last) {
        return resolved[index].startOffset +
            delta +
            resolved[index].text.length;
      }
      delta += resolved[index].delta;
    }
    return resolved[last].startOffset + resolved[last].text.length;
  }

  /// 1:1: `_padTextToBlockWidth` (`columnSelectionPasteCommand.ts:55-68`).
  List<String> _padTextToBlockWidth(int visibleColumn) {
    final String prefix = ' ' * visibleColumn;
    final List<int> endVisibleColumns = <int>[];
    int blockEndVisibleColumn = visibleColumn;

    for (final String row in text) {
      final String textWithPrefix = prefix + row;
      final int endVisibleColumn = visibleColumnFromColumn(
        textWithPrefix,
        textWithPrefix.length + 1,
        tabSize,
      );
      endVisibleColumns.add(endVisibleColumn);
      blockEndVisibleColumn = math.max(blockEndVisibleColumn, endVisibleColumn);
    }

    return <String>[
      for (int i = 0; i < text.length; i++)
        text[i] + ' ' * (blockEndVisibleColumn - endVisibleColumns[i]),
    ];
  }
}

/// `ReplaceOvertypeCommand.getEditOperations` (`replaceCommand.ts:56-68`):
/// the replaced range ends `text.length - 1` characters past a non-empty
/// range's end (`text.length` past a caret), computed by
/// `addPositiveOffsetToModelPosition` and clamped to the initial end line's
/// max column. Returns the pre-edit offsets of that stretched range.
///
/// A negative delta (an empty paste over a non-empty range) throws upstream;
/// the port keeps the plain replace range instead of surfacing the exception
/// from a paste — the same deviation `MonacoEditorController.
/// _overtypeReplaceEndOffset` documents.
({int start, int end}) _overtypeReplaceRange(
  Document model,
  int startOffset,
  int endOffset,
  String text,
) {
  final Position initialEndPosition = model.getPositionAt(endOffset);
  final int initialEndLineNumber = initialEndPosition.lineNumber;
  final int offsetDelta = text.length + (startOffset == endOffset ? 0 : -1);
  if (offsetDelta < 0) {
    return (start: startOffset, end: endOffset);
  }
  Position endPosition = addPositiveOffsetToModelPosition(
    model,
    initialEndPosition,
    offsetDelta,
  );
  if (endPosition.lineNumber > initialEndLineNumber) {
    endPosition = Position(
      initialEndLineNumber,
      model.getLineMaxColumn(initialEndLineNumber),
    );
  }
  return (
    start: startOffset,
    end: model.getOffsetAt(endPosition.lineNumber, endPosition.column),
  );
}

/// 1:1: `addPositiveOffsetToModelPosition` (`replaceCommand.ts:214-238`).
///
/// Walks [offset] characters forward from [position] through the line breaks
/// of [model], stopping at the end of the document. Upstream throws on a
/// negative [offset]; callers guard before reaching here (see
/// [_overtypeReplaceRange]).
Position addPositiveOffsetToModelPosition(
  Document model,
  Position position,
  int offset,
) {
  final int lineCount = model.getLineCount();
  Position endPosition = Position(
    lineCount,
    model.getLineMaxColumn(lineCount),
  );
  for (
    int lineNumber = position.lineNumber;
    lineNumber <= lineCount;
    lineNumber++
  ) {
    if (lineNumber == position.lineNumber) {
      final int futureOffset =
          offset - model.getLineMaxColumn(position.lineNumber) + position.column;
      if (futureOffset <= 0) {
        endPosition = Position(position.lineNumber, position.column + offset);
        break;
      }
      offset = futureOffset;
    } else {
      final int futureOffset = offset - model.getLineMaxColumn(lineNumber);
      if (futureOffset <= 0) {
        endPosition = Position(lineNumber, offset);
        break;
      }
      offset = futureOffset;
    }
  }
  return endPosition;
}
