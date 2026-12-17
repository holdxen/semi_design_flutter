// Sorting behaviour for `editor.action.sortLinesAscending/Descending`.
//
// Upstream source: `src/vs/editor/contrib/linesOperations/browser/sortLinesCommand.ts`
// and `linesOperations.ts` (`AbstractSortLinesAction`).
//
// Two kinds of expectations are used:
//  * Multi-cursor / canRun / selection-tracking scenarios were captured from
//    the real Upstream action in Monaco 0.57 via the Playwright harness (the
//    same browser environment as `tool/monaco_reference/capture.mjs`).
//  * Collation-sensitive expectations (`ápple`, `Äpfel`, ligatures) are
//    captured from Node v26.11.1's `Intl.Collator('en-US')`. Upstream uses the
//    host's default locale, so on a `zh-CN` host accented letters order
//    differently (see `lib/src/monaco/language/collation.dart`). The Dart port
//    fixes the locale to the `en-US` / root ordering.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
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

MonacoEditorController editor(String text, List<Selection>? selections) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (selections != null) controller.setSelections(selections);
  return controller;
}

void main() {
  group('sortLines collation (en-US default Intl.Collator)', () {
    test('multi-line selection sorts by collation, not code units', () {
      final MonacoEditorController c = editor(
        <String>[
          'apple', 'Apple', 'APPLE', 'banana', 'Zebra', 'zebra', '_under',
          '-dash', '  spaced', '10', '2',
        ].join('\n'),
        <Selection>[s(1, 1, 11, 2)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(
        c.value,
        <String>[
          '  spaced', '_under', '-dash', '10', '2', 'apple', 'Apple', 'APPLE',
          'banana', 'zebra', 'Zebra',
        ].join('\n'),
      );
      expectSelections(c, <Selection>[s(1, 1, 11, 6)]);
      c.dispose();
    });

    test('descending is the exact reverse of the ascending order', () {
      final MonacoEditorController c = editor(
        <String>[
          'apple', 'Apple', 'APPLE', 'banana', 'Zebra', 'zebra', '_under',
          '-dash', '  spaced', '10', '2',
        ].join('\n'),
        <Selection>[s(1, 1, 11, 2)],
      );
      c.executeCommand('editor.action.sortLinesDescending');
      expect(
        c.value,
        <String>[
          'Zebra', 'zebra', 'banana', 'APPLE', 'Apple', 'apple', '2', '10',
          '-dash', '_under', '  spaced',
        ].join('\n'),
      );
      c.dispose();
    });

    test('accented lines follow the en-US secondary ordering', () {
      final MonacoEditorController c = editor(
        <String>[
          'apple', 'Apple', 'APPLE', 'ápple', 'banana', 'Äpfel', 'apfel',
        ].join('\n'),
        <Selection>[s(1, 1, 7, 6)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(
        c.value,
        <String>[
          'apfel', 'Äpfel', 'apple', 'Apple', 'APPLE', 'ápple', 'banana',
        ].join('\n'),
      );
      c.dispose();
    });

    test('lexicographic digits (numeric: false)', () {
      final MonacoEditorController c = editor(
        'a10\na2\na1',
        <Selection>[s(1, 1, 3, 3)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'a1\na10\na2');
      expectSelections(c, <Selection>[s(1, 1, 3, 3)]);
      c.dispose();
    });

    test('canonically equivalent lines keep their input order (stable sort)',
        () {
      // en-US collation: plain "e" < "é"/"e\u0301" < "è". (The host locale of
      // the captured browser was zh-CN, which orders accents differently; see
      // the file header.)
      final MonacoEditorController c = editor(
        'é\ne\u0301\nè\ne',
        <Selection>[s(1, 1, 4, 2)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'e\né\ne\u0301\nè');
      c.dispose();
    });
  });

  group('sortLines multi-cursor and canRun', () {
    test('canRun: if one selection is already sorted, the whole action is a '
        'no-op', () {
      final MonacoEditorController c = editor('a\nb\nc\nd', <Selection>[
        s(1, 1, 2, 2),
        s(3, 1, 4, 2),
      ]);
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'a\nb\nc\nd');
      expectSelections(c, <Selection>[s(1, 1, 2, 2), s(3, 1, 4, 2)]);
      c.dispose();
    });

    test('canRun: single-line selections are rejected in multi-cursor mode',
        () {
      final MonacoEditorController c = editor('c\nb\na', <Selection>[
        caret(1, 1),
        caret(3, 1),
      ]);
      // Two single-line selections: each command has startLine == endLine, so
      // `canRun` is false and nothing changes.
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'c\nb\na');
      expectSelections(c, <Selection>[caret(1, 1), caret(3, 1)]);
      c.dispose();
    });

    test('single-line selection sorts the whole document and selects it', () {
      final MonacoEditorController c = editor(
        'c\nb\na',
        <Selection>[s(2, 1, 2, 2)],
      );
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'a\nb\nc');
      expectSelections(c, <Selection>[s(1, 1, 3, 2)]);
      c.dispose();
    });

    test('overlapping selections are merged by the cursor collection', () {
      final MonacoEditorController c = editor('d\nc\nb\na', <Selection>[
        s(1, 1, 3, 2),
        s(2, 1, 4, 2),
      ]);
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'a\nb\nc\nd');
      expectSelections(c, <Selection>[s(1, 1, 4, 2)]);
      c.dispose();
    });

    test('adjacent non-overlapping selections both sort', () {
      final MonacoEditorController c = editor('d\nc\nb\na', <Selection>[
        s(1, 1, 2, 2),
        s(3, 1, 4, 2),
      ]);
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'c\nd\na\nb');
      expectSelections(c, <Selection>[s(1, 1, 2, 2), s(3, 1, 4, 2)]);
      c.dispose();
    });

    test('touching selections overlap at the command level; the later cursor '
        'loses', () {
      final MonacoEditorController c = editor('d\nc\nb', <Selection>[
        s(1, 1, 2, 2),
        s(2, 2, 3, 2),
      ]);
      c.executeCommand('editor.action.sortLinesAscending');
      expect(c.value, 'c\nd\nb');
      expectSelections(c, <Selection>[s(1, 1, 2, 2)]);
      c.dispose();
    });
  });
}
