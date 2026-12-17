// Upstream-derived tests for the diff editor data API
// (`lib/src/monaco/diff/editor/diff_editor_api.dart`).
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `diffEditorWidget.ts` `toLineChanges(state)` — legacy zero-line
//     insertion/deletion convention, `endLineNumberExclusive - 1` for
//     replacements, and `charChanges = undefined` for insertions/deletions;
//   * `diffEditorWidget.ts` `getDiffComputationResult()` — `changes` +
//     `changes2` + `identical` + `quitEarly`;
//   * `editorWebWorker.ts` `_modelsAreIdentical` — `identical` is byte-wise
//     equality and requires an empty change list;
//   * `diffEditorOptions.ts` `showMoves` — `experimental.showMoves &&
//     renderSideBySide`, consumed as `computeMoves` by
//     `diffEditorViewModel.ts`; `DiffState.movedTexts` carries the result.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_api.dart';

void main() {
  group('toLineChanges (upstream toLineChanges)', () {
    test('insertion uses the zero-line convention and drops char changes', () {
      // Original lines: a, b. Modified lines: a, x, b.
      // The diff inserts one line after "a": original [2,2), modified [2,3).
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        <String>['a', 'b'],
        <String>['a', 'x', 'b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );

      final List<ILineChange> changes = toLineChanges(diff.changes);
      expect(changes, hasLength(1));
      expect(changes.single.originalStartLineNumber, 1);
      expect(changes.single.originalEndLineNumber, 0);
      expect(changes.single.modifiedStartLineNumber, 2);
      expect(changes.single.modifiedEndLineNumber, 2);
      expect(changes.single.charChanges, isNull);
    });

    test('deletion uses the zero-line convention and drops char changes', () {
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        <String>['a', 'x', 'b'],
        <String>['a', 'b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );

      final List<ILineChange> changes = toLineChanges(diff.changes);
      expect(changes, hasLength(1));
      expect(changes.single.originalStartLineNumber, 2);
      expect(changes.single.originalEndLineNumber, 2);
      expect(changes.single.modifiedStartLineNumber, 1);
      expect(changes.single.modifiedEndLineNumber, 0);
      expect(changes.single.charChanges, isNull);
    });

    test('replacement maps the exclusive end to an inclusive line', () {
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        <String>['a', 'b'],
        <String>['a', 'c'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );

      final List<ILineChange> changes = toLineChanges(diff.changes);
      expect(changes, hasLength(1));
      final ILineChange change = changes.single;
      expect(change.originalStartLineNumber, 2);
      expect(change.originalEndLineNumber, 2);
      expect(change.modifiedStartLineNumber, 2);
      expect(change.modifiedEndLineNumber, 2);
      // "b" -> "c": one character replacement on line 2.
      final List<ICharChange> charChanges = change.charChanges!;
      expect(charChanges, hasLength(1));
      expect(charChanges.single.originalStartLineNumber, 2);
      expect(charChanges.single.originalStartColumn, 1);
      expect(charChanges.single.originalEndLineNumber, 2);
      expect(charChanges.single.originalEndColumn, 2);
      expect(charChanges.single.modifiedStartLineNumber, 2);
      expect(charChanges.single.modifiedStartColumn, 1);
      expect(charChanges.single.modifiedEndLineNumber, 2);
      expect(charChanges.single.modifiedEndColumn, 2);
    });

    test('identical documents produce no line changes', () {
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        <String>['a', 'b'],
        <String>['a', 'b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(toLineChanges(diff.changes), isEmpty);
    });
  });

  group('DiffComputationResult.fromLinesDiff', () {
    test('maps changes / changes2 / identical / quitEarly / moves', () {
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        <String>['a', 'b'],
        <String>['a', 'c'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      final DiffComputationResult result = DiffComputationResult.fromLinesDiff(
        diff,
        identical: false,
      );
      expect(result.changes, hasLength(1));
      expect(result.changes2, same(diff.changes));
      expect(result.identical, isFalse);
      expect(result.quitEarly, isFalse);
      expect(result.moves, isEmpty);
    });

    test('identical is only reported for an empty change list', () {
      final LinesDiff noChanges = DefaultLinesDiffComputer().computeDiff(
        <String>['a'],
        <String>['a '],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(noChanges.changes, isEmpty);
      // Upstream `_modelsAreIdentical` is byte-wise, so whitespace differences
      // can produce an empty change list while identical stays false.
      expect(
        DiffComputationResult.fromLinesDiff(
          noChanges,
          identical: false,
        ).identical,
        isFalse,
      );
      // A reported identical diff can never carry changes.
      expect(
        DiffComputationResult.fromLinesDiff(
          noChanges,
          identical: true,
        ).identical,
        isTrue,
      );
      final LinesDiff withChanges = DefaultLinesDiffComputer().computeDiff(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(
        DiffComputationResult.fromLinesDiff(
          withChanges,
          identical: true,
        ).identical,
        isFalse,
      );
    });

    test('quitEarly forwards the diff computer timeout', () {
      // Synthetic LinesDiff: `fromLinesDiff` must forward hitTimeout; the real
      // timeout path is covered in the standalone API test.
      final LinesDiff timedOut = LinesDiff(
        const <DetailedLineRangeMapping>[],
        const <MovedText>[],
        true,
      );
      expect(
        DiffComputationResult.fromLinesDiff(
          timedOut,
          identical: false,
        ).quitEarly,
        isTrue,
      );
    });
  });
}
