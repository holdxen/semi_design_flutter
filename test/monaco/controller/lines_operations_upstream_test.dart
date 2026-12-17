// Upstream-derived tests for the `linesOperations` contrib (MON-F-37).
//
// Expected values are transcribed from VS Code's
// `src/vs/editor/contrib/linesOperations/test/browser/`
// (`linesOperations.test.ts`, `copyLinesCommand.test.ts`,
// `moveLinesCommand.test.ts`, `sortLinesCommand.test.ts`) at
// HEAD bfbf12b35b9. They intentionally assert the Upstream behaviour rather
// than the current Dart implementation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection s(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) => s(line, column, line, column);

void expectSelections(
  MonacoEditorController controller,
  List<Selection> expected,
) {
  final List<Selection> actual = controller.selections;
  expect(actual.length, expected.length, reason: 'selection count');
  for (int i = 0; i < expected.length; i++) {
    expect(
      actual[i].equalsSelection(expected[i]),
      isTrue,
      reason:
          'selection[$i] expected '
          '[${expected[i].selectionStartLineNumber},${expected[i].selectionStartColumn}'
          ' -> ${expected[i].positionLineNumber},${expected[i].positionColumn}] '
          'got [${actual[i].selectionStartLineNumber},${actual[i].selectionStartColumn}'
          ' -> ${actual[i].positionLineNumber},${actual[i].positionColumn}]',
    );
  }
}

MonacoEditorController editor(
  String text, {
  List<Selection>? selections,
  MonacoEditorOptions? options,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  if (selections != null) controller.setSelections(selections);
  return controller;
}

void main() {
  group('sortLines (sortLinesCommand.test.ts + linesOperations.test.ts)', () {
    const String fiveLines =
        'first\nsecond line\nthird line\nfourth line\nfifth';

    test('should sort selected lines in ascending order', () {
      final MonacoEditorController c = editor(
        'omicron\nbeta\nalpha',
        selections: <Selection>[s(1, 1, 3, 5)],
      );
      expect(c.executeCommand('editor.action.sortLinesAscending'), isTrue);
      expect(c.value, 'alpha\nbeta\nomicron');
      expectSelections(c, <Selection>[s(1, 1, 3, 7)]);
      c.dispose();
    });

    test('should sort lines in ascending order with no selection', () {
      final MonacoEditorController c = editor('omicron\nbeta\nalpha');
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'alpha\nbeta\nomicron');
      c.dispose();
    });

    test('should sort multiple selections in ascending order', () {
      final MonacoEditorController c = editor(
        'omicron\nbeta\nalpha\n\nomicron\nbeta\nalpha',
        selections: <Selection>[s(1, 1, 3, 5), s(5, 1, 7, 5)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'alpha\nbeta\nomicron\n\nalpha\nbeta\nomicron');
      expectSelections(c, <Selection>[s(1, 1, 3, 7), s(5, 1, 7, 7)]);
      c.dispose();
    });

    test('applies to whole document when selection is single line', () {
      final MonacoEditorController c = editor(
        'omicron\nbeta\nalpha',
        selections: <Selection>[s(2, 1, 2, 4)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'alpha\nbeta\nomicron');
      c.dispose();
    });

    test('should sort selected lines in descending order', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nomicron',
        selections: <Selection>[s(1, 1, 3, 7)],
      );
      expect(c.executeCommand('editor.action.sortLinesDescending'), isTrue);
      expect(c.value, 'omicron\nbeta\nalpha');
      expectSelections(c, <Selection>[s(1, 1, 3, 5)]);
      c.dispose();
    });

    test('should sort multiple selections in descending order', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nomicron\n\nalpha\nbeta\nomicron',
        selections: <Selection>[s(1, 1, 3, 7), s(5, 1, 7, 7)],
      );
      c.executeCommand('editor.action.sortLinesDescending');
      expect(c.value, 'omicron\nbeta\nalpha\n\nomicron\nbeta\nalpha');
      expectSelections(c, <Selection>[s(1, 1, 3, 5), s(5, 1, 7, 5)]);
      c.dispose();
    });

    test('no-op unless at least two lines are selected', () {
      // Selection 1:3 -> 2:1 only covers line 1 (end column 1 excludes line 2).
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 3, 2, 1)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, fiveLines);
      expectSelections(c, <Selection>[s(1, 3, 2, 1)]);
      c.dispose();
    });

    test('sorting two lines ascending tracks the selection offsets', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(3, 3, 4, 2)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(
        c.value,
        'first\nsecond line\nfourth line\nthird line\nfifth',
      );
      expectSelections(c, <Selection>[s(3, 3, 4, 1)]);
      c.dispose();
    });

    test('sorting first 4 lines ascending', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 1, 5, 1)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(
        c.value,
        'first\nfourth line\nsecond line\nthird line\nfifth',
      );
      expectSelections(c, <Selection>[s(1, 1, 5, 1)]);
      c.dispose();
    });

    test('sorting all lines ascending', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 1, 5, 6)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(
        c.value,
        'fifth\nfirst\nfourth line\nsecond line\nthird line',
      );
      expectSelections(c, <Selection>[s(1, 1, 5, 11)]);
      c.dispose();
    });

    test('sorting first 4 lines descending', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 1, 5, 1)],
      );
      c.executeCommand('editor.action.sortLinesDescending');
      expect(
        c.value,
        'third line\nsecond line\nfourth line\nfirst\nfifth',
      );
      expectSelections(c, <Selection>[s(1, 1, 5, 1)]);
      c.dispose();
    });

    test('sorting all lines descending', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 1, 5, 6)],
      );
      c.executeCommand('editor.action.sortLinesDescending');
      expect(
        c.value,
        'third line\nsecond line\nfourth line\nfirst\nfifth',
      );
      expectSelections(c, <Selection>[s(1, 1, 5, 6)]);
      c.dispose();
    });

    test('already sorted lines are a no-op and keep the selection', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nomicron',
        selections: <Selection>[s(1, 1, 3, 5)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'alpha\nbeta\nomicron');
      expectSelections(c, <Selection>[s(1, 1, 3, 5)]);
      c.dispose();
    });
  });

  group('copyLines (copyLinesCommand.test.ts)', () {
    const String fiveLines =
        'first\nsecond line\nthird line\nfourth line\nfifth';

    test('copy first line down', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 3, 1, 1)],
      );
      c.executeCommand('editor.action.copyLinesDownAction');
      expect(
        c.value,
        'first\nfirst\nsecond line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(2, 3, 2, 1)]);
      c.dispose();
    });

    test('copy first line up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 3, 1, 1)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nfirst\nsecond line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(1, 3, 1, 1)]);
      c.dispose();
    });

    test('copy last line down', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(5, 3, 5, 1)],
      );
      c.executeCommand('editor.action.copyLinesDownAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfourth line\nfifth\nfifth',
      );
      expectSelections(c, <Selection>[s(6, 3, 6, 1)]);
      c.dispose();
    });

    test('copy last line up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(5, 3, 5, 1)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfourth line\nfifth\nfifth',
      );
      expectSelections(c, <Selection>[s(5, 3, 5, 1)]);
      c.dispose();
    });

    test('issue #1322: copy line up keeps the caret', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(3, 11, 3, 11)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(3, 11, 3, 11)]);
      c.dispose();
    });

    test('issue #1322: copy last line up keeps the caret', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(5, 6, 5, 6)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfourth line\nfifth\nfifth',
      );
      expectSelections(c, <Selection>[s(5, 6, 5, 6)]);
      c.dispose();
    });

    test('copy many lines up keeps the reversed selection', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(4, 3, 2, 1)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfourth line\n'
        'second line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(4, 3, 2, 1)]);
      c.dispose();
    });

    test('ignore empty selection (full-line selection ending at column 1)', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(2, 1, 1, 1)],
      );
      c.executeCommand('editor.action.copyLinesUpAction');
      expect(
        c.value,
        'first\nfirst\nsecond line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(2, 1, 1, 1)]);
      c.dispose();
    });

    test('copy down with multiple cursors shifts every cursor', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 3, 1, 1), s(3, 2, 3, 2)],
      );
      c.executeCommand('editor.action.copyLinesDownAction');
      expect(
        c.value,
        'first\nfirst\nsecond line\nthird line\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(2, 3, 2, 1), s(5, 2, 5, 2)]);
      c.dispose();
    });
  });

  group('duplicateSelection (copyLinesCommand.test.ts)', () {
    const String fiveLines =
        'first\nsecond line\nthird line\nfourth line\nfifth';

    test('empty selections duplicate every cursor line', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(2, 2, 2, 2), s(3, 2, 3, 2)],
      );
      c.executeCommand('editor.action.duplicateSelection');
      expect(
        c.value,
        'first\nsecond line\nsecond line\nthird line\nthird line\n'
        'fourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(3, 2, 3, 2), s(5, 2, 5, 2)]);
      c.dispose();
    });

    test('with selections duplicates the selected text and selects the copy',
        () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(2, 1, 2, 4), s(3, 1, 3, 4)],
      );
      c.executeCommand('editor.action.duplicateSelection');
      expect(
        c.value,
        'first\nsecsecond line\nthithird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(2, 4, 2, 7), s(3, 4, 3, 7)]);
      c.dispose();
    });

    test('single empty selection copies the line down like the copy action',
        () {
      final MonacoEditorController c = editor(
        'abc',
        selections: <Selection>[caret(1, 2)],
      );
      c.executeCommand('editor.action.duplicateSelection');
      expect(c.value, 'abc\nabc');
      expectSelections(c, <Selection>[caret(2, 2)]);
      c.dispose();
    });
  });

  group('moveLines (moveLinesCommand.test.ts)', () {
    const String fiveLines =
        'first\nsecond line\nthird line\nfourth line\nfifth';

    test('move first up / last down disabled', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(c.value, fiveLines);
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.setSelections(<Selection>[caret(5, 1)]);
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, fiveLines);
      expectSelections(c, <Selection>[caret(5, 1)]);
      c.dispose();
    });

    test('move first line down', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(1, 4, 1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        'second line\nfirst\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(2, 4, 2, 1)]);
      c.dispose();
    });

    test('move 2nd line up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        'second line\nfirst\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });

    test('issue #1322a: move 2nd line up keeps the caret column', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(2, 12)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        'second line\nfirst\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[caret(1, 12)]);
      c.dispose();
    });

    test('issue #1322b: move last line up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(5, 6)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfifth\nfourth line',
      );
      expectSelections(c, <Selection>[caret(4, 6)]);
      c.dispose();
    });

    test('issue #1322c: move last line selected up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(5, 6, 5, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfifth\nfourth line',
      );
      expectSelections(c, <Selection>[s(4, 6, 4, 1)]);
      c.dispose();
    });

    test('move last line up', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(5, 1)],
      );
      c.executeCommand('editor.action.moveLinesUpAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfifth\nfourth line',
      );
      expectSelections(c, <Selection>[caret(4, 1)]);
      c.dispose();
    });

    test('move 4th line down', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[caret(4, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        'first\nsecond line\nthird line\nfifth\nfourth line',
      );
      expectSelections(c, <Selection>[caret(5, 1)]);
      c.dispose();
    });

    test('move multiple lines down keeps the reversed selection', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(4, 4, 2, 2)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        'first\nfifth\nsecond line\nthird line\nfourth line',
      );
      expectSelections(c, <Selection>[s(5, 4, 3, 2)]);
      c.dispose();
    });

    test('invisible selection is ignored (ends at column 1)', () {
      final MonacoEditorController c = editor(
        fiveLines,
        selections: <Selection>[s(2, 1, 1, 1)],
      );
      c.executeCommand('editor.action.moveLinesDownAction');
      expect(
        c.value,
        'second line\nfirst\nthird line\nfourth line\nfifth',
      );
      expectSelections(c, <Selection>[s(3, 1, 2, 1)]);
      c.dispose();
    });
  });

  group('deleteLines (linesOperations.test.ts)', () {
    const List<String> text = <String>[
      'first',
      'second line',
      'third line',
      'fourth line',
      'fifth',
    ];
    final String joined = text.join('\n');

    void runDelete(
      List<Selection> initial,
      List<String> expectedLines,
      List<Selection> expectedSelections,
    ) {
      final MonacoEditorController c = editor(
        joined,
        selections: initial,
      );
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, expectedLines.join('\n'));
      expectSelections(c, expectedSelections);
      c.dispose();
    }

    test('empty selection in middle of lines', () {
      runDelete(
        <Selection>[caret(2, 3)],
        <String>['first', 'third line', 'fourth line', 'fifth'],
        <Selection>[caret(2, 3)],
      );
    });

    test('empty selection at top of lines', () {
      runDelete(
        <Selection>[caret(1, 5)],
        <String>['second line', 'third line', 'fourth line', 'fifth'],
        <Selection>[caret(1, 5)],
      );
    });

    test('empty selection at end of lines', () {
      runDelete(
        <Selection>[caret(5, 2)],
        <String>['first', 'second line', 'third line', 'fourth line'],
        <Selection>[caret(4, 2)],
      );
    });

    test('with selection in middle of lines', () {
      runDelete(
        <Selection>[s(3, 3, 2, 2)],
        <String>['first', 'fourth line', 'fifth'],
        <Selection>[caret(2, 2)],
      );
    });

    test('with selection at top of lines', () {
      runDelete(
        <Selection>[s(1, 4, 1, 5)],
        <String>['second line', 'third line', 'fourth line', 'fifth'],
        <Selection>[caret(1, 5)],
      );
    });

    test('with selection at end of lines', () {
      runDelete(
        <Selection>[s(5, 1, 5, 2)],
        <String>['first', 'second line', 'third line', 'fourth line'],
        <Selection>[caret(4, 2)],
      );
    });

    test('with full line selection in middle of lines', () {
      runDelete(
        <Selection>[s(4, 1, 2, 1)],
        <String>['first', 'fourth line', 'fifth'],
        <Selection>[caret(2, 1)],
      );
    });

    test('with full line selection at top of lines', () {
      runDelete(
        <Selection>[s(2, 1, 1, 5)],
        <String>['second line', 'third line', 'fourth line', 'fifth'],
        <Selection>[caret(1, 5)],
      );
    });

    test('with full line selection at end of lines', () {
      runDelete(
        <Selection>[s(4, 1, 5, 2)],
        <String>['first', 'second line', 'third line'],
        <Selection>[caret(3, 2)],
      );
    });

    test('issue #62112: multiple cursors on the same line', () {
      const String source = 'a\nfoo boo\ntoo\nc';
      final MonacoEditorController c = editor(
        source,
        selections: <Selection>[caret(2, 4), caret(2, 8), caret(3, 4)],
      );
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, 'a\nc');
      c.dispose();
    });

    test('multicursor 1', () {
      const List<String> lines = <String>[
        'class P {',
        '',
        '    getA() {',
        '        if (true) {',
        '            return "a";',
        '        }',
        '    }',
        '',
        '    getB() {',
        '        if (true) {',
        '            return "b";',
        '        }',
        '    }',
        '',
        '    getC() {',
        '        if (true) {',
        '            return "c";',
        '        }',
        '    }',
        '}',
      ];
      final List<String> expected = <String>[
        'class P {',
        '',
        '    getA() {',
        '            return "a";',
        '        }',
        '    }',
        '',
        '    getB() {',
        '            return "b";',
        '        }',
        '    }',
        '',
        '    getC() {',
        '            return "c";',
        '        }',
        '    }',
        '}',
      ];
      final MonacoEditorController c = editor(
        lines.join('\n'),
        selections: <Selection>[
          s(4, 1, 5, 1),
          s(10, 1, 11, 1),
          s(16, 1, 17, 1),
        ],
      );
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, expected.join('\n'));
      expectSelections(c, <Selection>[caret(4, 1), caret(9, 1), caret(14, 1)]);
      c.dispose();
    });

    test('empty model is a no-op', () {
      final MonacoEditorController c = editor(
        '',
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, '');
      expectSelections(c, <Selection>[caret(1, 1)]);
      c.dispose();
    });
  });

  group('removeDuplicateLines (linesOperations.test.ts)', () {
    test('should remove duplicate lines within selection', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nbeta\nbeta\nalpha\nomicron',
        selections: <Selection>[s(1, 3, 6, 4)],
      );
      c.executeCommand('editor.action.removeDuplicateLines');
      expect(c.value, 'alpha\nbeta\nomicron');
      expectSelections(c, <Selection>[s(1, 1, 3, 8)]);
      c.dispose();
    });

    test('should remove duplicate lines with no selection', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nbeta\nbeta\nalpha\nomicron',
      );
      c.executeCommand('editor.action.removeDuplicateLines');
      expect(c.value, 'alpha\nbeta\nomicron');
      expect(c.selections.single.startLineNumber, 1);
      expect(c.selections.single.startColumn, 1);
      c.dispose();
    });

    test('should remove duplicate lines in multiple selections', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nbeta\nomicron\n\nalpha\nalpha\nbeta',
        selections: <Selection>[s(1, 2, 4, 3), s(6, 2, 8, 3)],
      );
      c.executeCommand('editor.action.removeDuplicateLines');
      expect(c.value, 'alpha\nbeta\nomicron\n\nalpha\nbeta');
      expectSelections(c, <Selection>[s(1, 1, 3, 8), s(5, 1, 6, 5)]);
      c.dispose();
    });

    test('applies to whole document when selection is single line', () {
      final MonacoEditorController c = editor(
        'alpha\nbeta\nalpha\nomicron',
        selections: <Selection>[s(2, 1, 2, 2)],
      );
      c.executeCommand('editor.action.removeDuplicateLines');
      expect(c.value, 'alpha\nbeta\nomicron');
      c.dispose();
    });

    test('empty document is a no-op', () {
      final MonacoEditorController c = editor(
        '',
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.removeDuplicateLines');
      expect(c.value, '');
      c.dispose();
    });
  });

  group('reverseLines (linesOperations.test.ts)', () {
    test('reverses lines', () {
      final MonacoEditorController c = editor('alice\nbob\ncharlie');
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'charlie\nbob\nalice');
      c.dispose();
    });

    test('excludes empty last line', () {
      final MonacoEditorController c = editor('alice\nbob\ncharlie\n');
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'charlie\nbob\nalice\n');
      c.dispose();
    });

    test('updates cursor', () {
      final MonacoEditorController c = editor(
        'alice\nbob\ncharlie',
        selections: <Selection>[caret(3, 3)],
      );
      c.executeCommand('editor.action.reverseLines');
      expectSelections(c, <Selection>[caret(1, 3)]);
      c.dispose();
    });

    test('preserves cursor on empty last line', () {
      final MonacoEditorController c = editor(
        'alice\nbob\ncharlie\n',
        selections: <Selection>[caret(4, 1)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'charlie\nbob\nalice\n');
      expectSelections(c, <Selection>[caret(4, 1)]);
      c.dispose();
    });

    test('preserves selected text when selections do not span lines', () {
      final MonacoEditorController c = editor(
        'alice\nbob\ncharlie\n',
        selections: <Selection>[s(1, 1, 1, 3), s(2, 1, 2, 4), s(3, 1, 3, 5)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(
        c.selections
            .map(
              (Selection selection) => c.model.getValueInRange(
                Range(
                  selection.startLineNumber,
                  selection.startColumn,
                  selection.endLineNumber,
                  selection.endColumn,
                ),
              ),
            )
            .toList(),
        <String>['al', 'bob', 'char'],
      );
      c.dispose();
    });

    test('reverses lines within selection', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3\nline4\nline5',
        selections: <Selection>[s(2, 1, 4, 6)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line1\nline4\nline3\nline2\nline5');
      c.dispose();
    });

    test('reverses lines within partial selection', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3\nline4\nline5',
        selections: <Selection>[s(2, 3, 4, 3)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line1\nline4\nline3\nline2\nline5');
      c.dispose();
    });

    test('reverses lines with multiple selections', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3\nline4\nline5\nline6',
        selections: <Selection>[s(1, 1, 2, 6), s(4, 1, 5, 6)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line2\nline1\nline3\nline5\nline4\nline6');
      c.dispose();
    });

    test('updates selection positions after reversal', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3\nline4',
        selections: <Selection>[s(1, 2, 3, 3)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line3\nline2\nline1\nline4');
      final Selection selection = c.selections.single;
      expect(selection.startLineNumber, 1);
      expect(selection.startColumn, 3);
      expect(selection.endLineNumber, 3);
      expect(selection.endColumn, 2);
      c.dispose();
    });

    test('applies to whole document when selection is single line', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3',
        selections: <Selection>[s(2, 1, 2, 6)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line3\nline2\nline1');
      c.dispose();
    });

    test('excludes end line when selection ends at column 1', () {
      final MonacoEditorController c = editor(
        'line1\nline2\nline3\nline4\nline5',
        selections: <Selection>[s(2, 1, 4, 1)],
      );
      c.executeCommand('editor.action.reverseLines');
      expect(c.value, 'line1\nline3\nline2\nline4\nline5');
      c.dispose();
    });
  });

  group('joinLines (linesOperations.test.ts)', () {
    test('joins lines and inserts a space when necessary', () {
      // The Upstream test mutates the same document across five joins.
      final MonacoEditorController c = editor(
        <String>[
          'hello',
          'world',
          'hello ',
          'world',
          'hello\t\t',
          '\tworld',
          'hello   ',
          '\tworld',
          '',
          '',
          'hello world',
        ].join('\n'),
      );

      c.setSelections(<Selection>[s(1, 2, 1, 2)]);
      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(1), 'hello world');
      expectSelections(c, <Selection>[caret(1, 6)]);

      c.setSelections(<Selection>[s(2, 2, 2, 2)]);
      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(2), 'hello world');
      expectSelections(c, <Selection>[caret(2, 7)]);

      c.setSelections(<Selection>[s(3, 2, 3, 2)]);
      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(3), 'hello world');
      expectSelections(c, <Selection>[caret(3, 7)]);

      c.setSelections(<Selection>[s(4, 2, 5, 3)]);
      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(4), 'hello world');
      expectSelections(c, <Selection>[s(4, 2, 4, 8)]);

      c.setSelections(<Selection>[s(5, 1, 7, 3)]);
      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(5), 'hello world');
      expectSelections(c, <Selection>[s(5, 1, 5, 3)]);
      c.dispose();
    });

    test('#50471 join lines at the end of document', () {
      final MonacoEditorController c = editor(
        'hello\nworld',
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.joinLines');
      expect(c.value, 'hello\nworld');
      expectSelections(c, <Selection>[caret(2, 6)]);
      c.dispose();
    });

    test('should work in multi cursor mode', () {
      final MonacoEditorController c = editor(
        <String>[
          'hello',
          'world',
          'hello ',
          'world',
          'hello\t\t',
          '\tworld',
          'hello   ',
          '\tworld',
          '',
          '',
          'hello world',
        ].join('\n'),
        selections: <Selection>[
          s(5, 2, 5, 2),
          s(1, 2, 1, 2),
          s(3, 2, 4, 2),
          s(5, 4, 6, 3),
          s(7, 5, 8, 4),
          s(10, 1, 10, 1),
        ],
      );
      c.executeCommand('editor.action.joinLines');
      expect(
        c.value,
        <String>[
          'hello world',
          'hello world',
          'hello world',
          'hello world',
          '',
          'hello world',
        ].join('\n'),
      );
      expectSelections(c, <Selection>[
        s(3, 4, 3, 8),
        s(1, 6, 1, 6),
        s(2, 2, 2, 8),
        s(4, 5, 4, 9),
        s(6, 1, 6, 1),
      ]);
      c.dispose();
    });

    test('should push undo stop', () {
      final MonacoEditorController c = editor(
        'hello\nworld',
        selections: <Selection>[caret(1, 6)],
      );
      c.applyTextInput(
        'hello my dear\nworld',
        selectionAnchorOffset: 13,
        selectionExtentOffset: 13,
      );
      expect(c.model.getLineContent(1), 'hello my dear');
      expectSelections(c, <Selection>[caret(1, 14)]);

      c.executeCommand('editor.action.joinLines');
      expect(c.model.getLineContent(1), 'hello my dear world');
      expectSelections(c, <Selection>[caret(1, 14)]);

      c.undo();
      expect(c.model.getLineContent(1), 'hello my dear');
      expectSelections(c, <Selection>[caret(1, 14)]);
      c.dispose();
    });
  });

  group('indent/outdent (linesOperations.test.ts)', () {
    test('Bug 18276: indenting with tabs moves the caret and inserts one tab',
        () {
      final MonacoEditorController c = editor(
        'function baz() {',
        selections: <Selection>[caret(1, 2)],
        options: MonacoEditorOptions(insertSpaces: false),
      );
      c.executeCommand('editor.action.indentLines');
      expect(c.model.getLineContent(1), '\tfunction baz() {');
      expectSelections(c, <Selection>[caret(1, 3)]);
      c.dispose();
    });

    test('issue #80736: caret at column 1 is not moved over the added tab', () {
      final MonacoEditorController c = editor(
        'Some text',
        selections: <Selection>[caret(1, 1)],
        options: MonacoEditorOptions(insertSpaces: false),
      );
      c.executeCommand('editor.action.indentLines');
      expect(c.model.getLineContent(1), '\tSome text');
      expectSelections(c, <Selection>[caret(1, 2)]);
      c.dispose();
    });

    test('indenting on an empty line moves the caret past the spaces', () {
      final MonacoEditorController c = editor(
        '',
        selections: <Selection>[caret(1, 1)],
      );
      c.executeCommand('editor.action.indentLines');
      expect(c.model.getLineContent(1), '    ');
      expectSelections(c, <Selection>[caret(1, 5)]);
      c.dispose();
    });
  });

  group('transpose (linesOperations.test.ts)', () {
    test('transpose around the cursor, at line ends and at the document end',
        () {
      final MonacoEditorController c = editor('hello world\n\n\n   ');

      c.setSelections(<Selection>[caret(1, 1)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(1), 'hello world');
      expectSelections(c, <Selection>[caret(1, 2)]);

      c.setSelections(<Selection>[caret(1, 6)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(1), 'hell oworld');
      expectSelections(c, <Selection>[caret(1, 7)]);

      c.setSelections(<Selection>[caret(1, 12)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(1), 'hell oworl');
      expectSelections(c, <Selection>[caret(2, 2)]);

      c.setSelections(<Selection>[caret(3, 1)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(3), '');
      expectSelections(c, <Selection>[caret(4, 1)]);

      c.setSelections(<Selection>[caret(4, 2)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(4), '   ');
      expectSelections(c, <Selection>[caret(4, 3)]);
      c.dispose();
    });

    test('fix #16633: transpose at empty lines and end of document', () {
      final MonacoEditorController c = editor(
        '\n\nhello\nworld\n\nhello world\n\nhello world',
      );

      c.setSelections(<Selection>[caret(1, 1)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(2), '');
      expectSelections(c, <Selection>[caret(2, 1)]);

      c.setSelections(<Selection>[caret(3, 6)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(4), 'oworld');
      expectSelections(c, <Selection>[caret(4, 2)]);

      c.setSelections(<Selection>[caret(6, 12)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(7), 'd');
      expectSelections(c, <Selection>[caret(7, 2)]);

      c.setSelections(<Selection>[caret(8, 12)]);
      c.executeCommand('editor.action.transpose');
      expect(c.model.getLineContent(8), 'hello world');
      expectSelections(c, <Selection>[caret(8, 12)]);
      c.dispose();
    });
  });

  group('undo stops', () {
    test('line operations are separate undo steps from preceding typing', () {
      final MonacoEditorController c = editor('foo\nbar');
      c.setSelections(<Selection>[caret(1, 4)]);
      c.applyTextInput(
        'fooX\nbar',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(c.value, 'fooX\nbar');

      c.executeCommand('editor.action.moveLinesDownAction');
      expect(c.value, 'bar\nfooX');
      c.undo();
      expect(c.value, 'fooX\nbar');
      c.undo();
      expect(c.value, 'foo\nbar');
      c.dispose();
    });

    test('consecutive deleteLines calls undo one line at a time', () {
      final MonacoEditorController c = editor(
        'a\nb\nc',
        selections: <Selection>[caret(2, 1)],
      );
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, 'a\nc');
      c.setSelections(<Selection>[caret(2, 1)]);
      c.executeCommand('editor.action.deleteLines');
      expect(c.value, 'a');
      c.undo();
      expect(c.value, 'a\nc');
      c.undo();
      expect(c.value, 'a\nb\nc');
      c.dispose();
    });

    test('read-only blocks all line operations', () {
      final MonacoEditorController c = editor(
        'a\nb',
        selections: <Selection>[caret(1, 1)],
        options: MonacoEditorOptions(readOnly: true),
      );
      expect(c.executeCommand('editor.action.sortLinesAscending'), isFalse);
      expect(c.executeCommand('editor.action.deleteLines'), isFalse);
      expect(c.executeCommand('editor.action.joinLines'), isFalse);
      expect(c.executeCommand('editor.action.transformToUppercase'), isFalse);
      expect(c.value, 'a\nb');
      c.dispose();
    });
  });
}
