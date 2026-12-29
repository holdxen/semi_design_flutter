// Callers that upstream routes through `ICodeEditor.getConfiguredWordAtPosition`
// (`src/vs/editor/...`, VS Code `bfbf12b35b9`):
//
//   * `linesOperations.ts:1133` `AbstractCaseAction.run` — an empty selection
//     expands to `editor.getConfiguredWordAtPosition(cursor)` before the case
//     transform (`editor.action.transformToUppercase` and friends).
//   * `multicursor.ts:331` `MultiCursorSession.create` — an empty selection
//     expands to the configured word (`editor.action.changeAll`,
//     `addSelectionToNextFindMatch`, `moveSelectionToNextFindMatch`).
//
// The configured word is the Regular word *containing* the caret
// (`cursorWordOperations.ts:728-739`): `_findPreviousWordOnLine` /
// `_findNextWordOnLine` over the `wordSeparators` classifier, containment
// `start <= column - 1 <= end` (inclusive on both edges). The port used the
// double-click run helper `wordRangeAt` instead, which differs exactly at the
// boundaries pinned here:
//
//   * caret on the first separator/space *after* a word → configured returns
//     that word (`column - 1 == word.end`), the run helper returns the run;
//   * caret at the end of the line → configured returns the last word, the run
//     helper returns null;
//   * caret in the middle of a whitespace/separator run → configured returns
//     null, the run helper returns the run.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('transform case actions (linesOperations.ts:1133)', () {
    test('an empty selection at the end of the line transforms the word', () {
      final MonacoEditorController controller = _controller('foo bar');
      // Column 8 sits past `bar` (the line's max column): upstream's
      // inclusive `column - 1 <= word.end` still returns `bar`.
      controller.setSelections(<Selection>[caret(1, 8)]);
      controller.executeCommand('editor.action.transformToUppercase');
      expect(controller.value, 'foo BAR');
    });

    test(
      'an empty selection on the space after a word transforms that word',
      () {
        final MonacoEditorController controller = _controller('foo bar');
        // Column 4 is the space after `foo`; `_findPreviousWordOnLine` finds
        // `foo` and `3 <= word.end` holds, so `foo` is the word at the caret.
        controller.setSelections(<Selection>[caret(1, 4)]);
        controller.executeCommand('editor.action.transformToUppercase');
        expect(controller.value, 'FOO bar');
      },
    );

    test('an empty selection in the middle of a run of spaces is a no-op', () {
      final MonacoEditorController controller = _controller('foo    bar');
      // Four spaces (columns 4-7); the caret on column 6 touches neither the
      // `foo` end (3) nor the `bar` start (7) → no word → no edit.
      controller.setSelections(<Selection>[caret(1, 6)]);
      controller.executeCommand('editor.action.transformToUppercase');
      expect(controller.value, 'foo    bar');
    });
  });

  group('MultiCursorSession.create (multicursor.ts:331)', () {
    test(
      'changeAll on the space after a word selects the word occurrences',
      () {
        final MonacoEditorController controller = _controller('foo bar foo');
        controller.setSelections(<Selection>[caret(1, 4)]);
        controller.executeCommand('editor.action.changeAll');
        expect(controller.selections, <Selection>[
          Selection(1, 1, 1, 4),
          Selection(1, 9, 1, 12),
        ]);
      },
    );

    test('addSelectionToNextFindMatch selects the word at the caret end', () {
      final MonacoEditorController controller = _controller('foo bar foo bar');
      // Column 8 is the space after the first `bar` (line max column is 16).
      controller.setSelections(<Selection>[caret(1, 8)]);
      controller.executeCommand('editor.action.addSelectionToNextFindMatch');
      expect(controller.primarySelection, Selection(1, 5, 1, 8));
      controller.executeCommand('editor.action.addSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[
        Selection(1, 5, 1, 8),
        Selection(1, 13, 1, 16),
      ]);
    });

    test('moveSelectionToNextFindMatch takes the word at the caret end', () {
      final MonacoEditorController controller = _controller('foo bar foo');
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.primarySelection, Selection(1, 1, 1, 4));
    });
  });
}
