// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/lines_text_buffer/
//   linesTextBuffer.test.ts  (suite: PieceTreeTextBuffer._getInverseEdits)
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: Range / IValidatedEditOperation are the ported types; the REAL
//   PieceTreeTextBuffer.getInverseEditRanges is used to compute the inverse
//   edit ranges. The 11 _toSingleEditOperation cases need a live piece-tree
//   instance and are marked skipped in the truth harness.
// ---------------------------------------------------------------------------

import '../../../../common/core/range.dart' show Range;
import '../../../../common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show IValidatedEditOperation, PieceTreeTextBuffer;

/// 1:1: `editOp(sl, sc, el, ec, text[])` -> IValidatedEditOperation.
IValidatedEditOperation editOp(int sl, int sc, int el, int ec, List<String>? lines) {
  final String text = lines == null ? '' : lines.join('\n');
  final int eolCount = lines == null ? 0 : lines.length - 1;
  return IValidatedEditOperation(
    sortIndex: 0, identifier: null,
    range: Range(sl, sc, el, ec), rangeOffset: 0, rangeLength: 0,
    text: text, eolCount: eolCount,
    firstLineLength: lines == null ? 0 : lines[0].length,
    lastLineLength: lines == null || lines.isEmpty ? 0 : lines[lines.length - 1].length,
    forceMoveMarkers: false, isAutoWhitespaceEdit: false,
  );
}

/// 1:1: one case: name, editOp inputs, official EXPECTED inverse ranges.
class InverseEditsCase {
  const InverseEditsCase(this.name, this.ops, this.expected);
  final String name;
  final List<List<Object?>> ops; // [sl, sc, el, ec, lines-or-null]
  final List<List<int>> expected;
}

/// 1:1: `assertInverseEdits(ops, expected)` — computes real inverse ranges.
List<List<int>> computeInverseFingerprint(List<IValidatedEditOperation> ops) =>
    PieceTreeTextBuffer.getInverseEditRanges(ops)
        .map((Range r) => <int>[
              r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn
            ])
        .toList();

/// 18 official cases from the _getInverseEditRanges suite.
final List<InverseEditsCase> inverseEditsCases = <InverseEditsCase>[
  InverseEditsCase('single insert',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello']]],
    <List<int>>[[1, 1, 1, 6]]),
  InverseEditsCase('Bug 19872: Undo is funky',
    <List<Object?>>[<Object?>[2, 1, 2, 2, ['']], <Object?>[3, 1, 4, 2, ['']]],
    <List<int>>[[2, 1, 2, 1], [3, 1, 3, 1]]),
  InverseEditsCase('two single unrelated inserts',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello']], <Object?>[2, 1, 2, 1, ['world']]],
    <List<int>>[[1, 1, 1, 6], [2, 1, 2, 6]]),
  InverseEditsCase('two single inserts 1',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello']], <Object?>[1, 2, 1, 2, ['world']]],
    <List<int>>[[1, 1, 1, 6], [1, 7, 1, 12]]),
  InverseEditsCase('two single inserts 2',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello']], <Object?>[1, 4, 1, 4, ['world']]],
    <List<int>>[[1, 1, 1, 6], [1, 9, 1, 14]]),
  InverseEditsCase('multiline insert',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello', 'world']]],
    <List<int>>[[1, 1, 2, 6]]),
  InverseEditsCase('two unrelated multiline inserts',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello', 'world']], <Object?>[2, 1, 2, 1, ['how', 'are', 'you?']]],
    <List<int>>[[1, 1, 2, 6], [3, 1, 5, 5]]),
  InverseEditsCase('two multiline inserts 1',
    <List<Object?>>[<Object?>[1, 1, 1, 1, ['hello', 'world']], <Object?>[1, 2, 1, 2, ['how', 'are', 'you?']]],
    <List<int>>[[1, 1, 2, 6], [2, 7, 4, 5]]),
  InverseEditsCase('single delete',
    <List<Object?>>[<Object?>[1, 1, 1, 6, null]],
    <List<int>>[[1, 1, 1, 1]]),
  InverseEditsCase('two single unrelated deletes',
    <List<Object?>>[<Object?>[1, 1, 1, 6, null], <Object?>[2, 1, 2, 6, null]],
    <List<int>>[[1, 1, 1, 1], [2, 1, 2, 1]]),
  InverseEditsCase('two single deletes 1',
    <List<Object?>>[<Object?>[1, 1, 1, 6, null], <Object?>[1, 7, 1, 12, null]],
    <List<int>>[[1, 1, 1, 1], [1, 2, 1, 2]]),
  InverseEditsCase('two single deletes 2',
    <List<Object?>>[<Object?>[1, 1, 1, 6, null], <Object?>[1, 9, 1, 14, null]],
    <List<int>>[[1, 1, 1, 1], [1, 4, 1, 4]]),
  InverseEditsCase('multiline delete',
    <List<Object?>>[<Object?>[1, 1, 2, 6, null]],
    <List<int>>[[1, 1, 1, 1]]),
  InverseEditsCase('two unrelated multiline deletes',
    <List<Object?>>[<Object?>[1, 1, 2, 6, null], <Object?>[3, 1, 5, 5, null]],
    <List<int>>[[1, 1, 1, 1], [2, 1, 2, 1]]),
  InverseEditsCase('two multiline deletes 1',
    <List<Object?>>[<Object?>[1, 1, 2, 6, null], <Object?>[2, 7, 4, 5, null]],
    <List<int>>[[1, 1, 1, 1], [1, 2, 1, 2]]),
  InverseEditsCase('single replace',
    <List<Object?>>[<Object?>[1, 1, 1, 6, ['Hello world']]],
    <List<int>>[[1, 1, 1, 12]]),
  InverseEditsCase('two replaces',
    <List<Object?>>[<Object?>[1, 1, 1, 6, ['Hello world']], <Object?>[1, 7, 1, 8, ['How are you?']]],
    <List<int>>[[1, 1, 1, 12], [1, 13, 1, 25]]),
  InverseEditsCase('many edits',
    <List<Object?>>[<Object?>[1, 2, 1, 2, ['', '  ']], <Object?>[1, 5, 1, 6, ['']], <Object?>[1, 9, 1, 9, ['', '']]],
    <List<int>>[[1, 2, 2, 3], [2, 6, 2, 6], [2, 9, 3, 1]]),
];
