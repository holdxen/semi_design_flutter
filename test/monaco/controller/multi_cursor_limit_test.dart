// `multiCursorLimit`: the single upstream consumer is `Cursor.setStates`
// (`src/vs/editor/common/cursor/cursor.ts:122-128`), fed by
// `EditorIntOption multiCursorLimit, 'multiCursorLimit', 10000, 1, 100000`
// (`src/vs/editor/common/config/editorOptions.ts:6662-6663`) through
// `CursorConfiguration.multiCursorLimit` (`cursorCommon.ts:69`, recreated on
// the option change `cursorCommon.ts:94`).
//
// Oracles:
//  * `cursor.ts:122-128` — a state array longer than the limit is sliced to
//    its FIRST `limit` entries *before* `CursorCollection.setStates` /
//    `normalize` run, and `reachedMaxCursorCount` is reported.
//  * `src/vs/editor/test/browser/widget/codeEditorWidget.test.ts:118-141` —
//    `multiCursorLimit: 1` + `editor.setSelections([s1, s2])` leaves the
//    editor at the limited cursor count (the warning prompt is the widget's
//    reaction to `reachedMaxCursorCount`, not part of the cursor layer).
//  * `src/vs/editor/contrib/multicursor/browser/multicursor.ts:206-231`
//    (`editor.action.addCursorsToBottom`/`...Top`) and `:79-86`
//    (`InsertCursorAbove`) build a whole new state array and hand it to
//    `setSelections` / `setCursorStates`, so both flow through the same
//    truncation; `cursorMoveCommands.ts:18-46` builds the add-cursor array.
//
// The port's `CursorCollection` keeps the order it is handed: its
// `_normalize` (`cursor_collection.dart:252-317`) only merges, it never
// re-sorts, so "the FIRST `limit`" is the head of the caller's list — the
// same head-truncation upstream applies to its own array.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller(
  String text, {
  int? multiCursorLimit,
}) => MonacoEditorController(
  text: text,
  options: MonacoEditorOptions(
    extraOptions: multiCursorLimit == null
        ? const <String, Object?>{}
        : <String, Object?>{'multiCursorLimit': multiCursorLimit},
  ),
);

/// Five lines, one caret per line — the `addCursorsToBottom` fixture.
const String _fiveLines = 'aaaa\nbbbb\ncccc\ndddd\neeee';

void main() {
  group('multiCursorLimit', () {
    test(
      'setSelections keeps the first `limit` states (cursor.ts:122-128)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 3,
        );
        addTearDown(controller.dispose);

        controller.setSelections(<Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
          caret(4, 1),
          caret(5, 1),
        ]);

        expect(controller.selections, <Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
        ]);
      },
    );

    test('truncation runs before normalize/merge (cursor.ts:126-134)', () {
      // The first two selections overlap, so they collapse to one cursor.
      // Upstream slices FIRST (`states.slice(0, limit)`) and only then runs
      // `CursorCollection.normalize`, so a normalize-then-slice port would
      // keep 2 cursors instead of 1.
      final MonacoEditorController controller = _controller(
        _fiveLines,
        multiCursorLimit: 2,
      );
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 2, 1, 3),
        caret(4, 1),
        caret(5, 1),
      ]);

      expect(controller.selections, hasLength(1));
      expect(controller.selections.single, Selection(1, 1, 1, 4));
    });

    test('a cursor set exactly at the limit is byte-identical', () {
      final MonacoEditorController controller = _controller(
        _fiveLines,
        multiCursorLimit: 3,
      );
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);

      expect(controller.selections, <Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
    });

    test('the default 10000 limit leaves a large cursor set untouched', () {
      final MonacoEditorController controller = _controller(_fiveLines);
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
        caret(5, 1),
      ]);

      expect(controller.selections, <Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
        caret(5, 1),
      ]);
    });

    test(
      'multiCursorLimit: 1 keeps only the first selection '
      '(codeEditorWidget.test.ts:118-141)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 1,
        );
        addTearDown(controller.dispose);

        controller.setSelections(<Selection>[caret(3, 2), caret(4, 2)]);

        expect(controller.selections, <Selection>[caret(3, 2)]);
      },
    );

    test(
      'editor.action.addCursorsToBottom truncates in document order '
      '(multicursor.ts:206-231)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 3,
        );
        addTearDown(controller.dispose);

        controller.setSelections(<Selection>[caret(1, 1)]);
        controller.executeCommand('editor.action.addCursorsToBottom');

        expect(controller.selections, <Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
        ]);
      },
    );

    test(
      'editor.action.addCursorsToTop truncates from the primary line down '
      '(multicursor.ts:246-271)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 2,
        );
        addTearDown(controller.dispose);

        controller.setSelections(<Selection>[caret(4, 1)]);
        controller.executeCommand('editor.action.addCursorsToTop');

        expect(controller.selections, <Selection>[caret(4, 1), caret(3, 1)]);
      },
    );

    test(
      'insertCursorAbove stops once the limit is reached '
      '(multicursor.ts:79-86 + cursor.ts:122-128)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 2,
        );
        addTearDown(controller.dispose);

        controller.setSelections(<Selection>[caret(5, 1)]);
        controller.executeCommand('editor.action.insertCursorAbove');
        expect(controller.selections, <Selection>[caret(5, 1), caret(4, 1)]);

        // At the limit the freshly built state array is sliced back down to
        // the existing cursors, so nothing is added and nothing is emitted.
        controller.executeCommand('editor.action.insertCursorAbove');
        expect(controller.selections, <Selection>[caret(5, 1), caret(4, 1)]);
      },
    );

    test('a live option change applies to the next cursor set', () {
      final MonacoEditorController controller = _controller(_fiveLines);
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(controller.selections, hasLength(4));

      controller.options = MonacoEditorOptions(
        extraOptions: const <String, Object?>{'multiCursorLimit': 2},
      );
      expect(controller.cursorConfiguration.multiCursorLimit, 2);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(controller.selections, <Selection>[caret(1, 1), caret(2, 1)]);

      // Raising the limit again stops truncating immediately.
      controller.options = MonacoEditorOptions(
        extraOptions: const <String, Object?>{'multiCursorLimit': 5},
      );
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(controller.selections, hasLength(4));
    });

    test('selectHighlights truncates the match list to the limit', () {
      final MonacoEditorController controller = _controller(
        'foo foo foo foo',
        multiCursorLimit: 2,
      );
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.selectHighlights');

      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 5, 1, 8),
      ]);
    });
  });
}
