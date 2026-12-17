// `contrib/multicursor` command ids completed on top of the existing
// add/select-occurrence and insert-cursor commands.
//
// Expected behaviour comes from
// `src/vs/editor/contrib/multicursor/browser/multicursor.ts` (VS Code
// `bfbf12b35b9`):
//
//  * `InsertCursorAtEndOfLineSelected` / `InsertCursorAtTopOfLineSelected`
//    (`editor.action.addCursorsToBottom` / `...Top`): one cursor per line from
//    the primary selection's start line to the end/top of the document, spanning
//    the primary selection's columns, with the primary cursor first.
//  * `CompatChangeAll` (`editor.action.changeAll`): same body as
//    `SelectHighlightsAction` with a writable + editor-text-focus precondition.
//  * `FocusNextCursor` / `FocusPreviousCursor`: rotate the cursor-state array
//    (first→last / last→first), early-returning on a read-only cursor config,
//    after `model.pushStackElement()`.
//  * `MoveSelectionToNextFindMatchAction` /
//    `MoveSelectionToPreviousFindMatchAction`: replace the *last* selection
//    with the next/previous match (`allSelections.slice(0, -1).concat(match)`),
//    driven by `MultiCursorSession` (search text from the primary selection or
//    the word under an empty primary caret, search from the last selection's
//    end/start, `findNextMatch`/`findPreviousMatch` wrap-around).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

MonacoEditorController _controller(String text, {bool readOnly = false}) =>
    MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(readOnly: readOnly),
    );

void main() {
  group('editor.action.addCursorsToBottom', () {
    test('adds cursors from the primary line to the last line', () {
      final MonacoEditorController controller = _controller('abcd\nef\ngh');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 2)]);
      controller.executeCommand('editor.action.addCursorsToBottom');
      expect(controller.selections, <Selection>[
        caret(2, 2),
        caret(3, 2),
      ]);
    });

    test('repeats the primary selection columns on every line', () {
      final MonacoEditorController controller = _controller('abcd\nef\ngh');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(2, 1, 2, 3)]);
      controller.executeCommand('editor.action.addCursorsToBottom');
      expect(controller.selections, <Selection>[
        sel(2, 1, 2, 3),
        sel(3, 1, 3, 3),
      ]);
    });

    test('starting on line 1 fills every line', () {
      final MonacoEditorController controller = _controller('abcd\nef\ngh');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1)]);
      controller.executeCommand('editor.action.addCursorsToBottom');
      expect(controller.selections, hasLength(3));
      expect(controller.selections.first, caret(1, 1));
      expect(controller.selections.last, caret(3, 1));
    });

    test('is allowed on a read-only model (selection change only)', () {
      final MonacoEditorController controller = _controller(
        'abcd\nef',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      expect(
        controller.executeCommand('editor.action.addCursorsToBottom'),
        isTrue,
      );
      expect(controller.selections, <Selection>[caret(1, 2), caret(2, 2)]);
    });
  });

  group('editor.action.addCursorsToTop', () {
    test('adds cursors from the primary line up to line 1', () {
      final MonacoEditorController controller = _controller('abcd\nef\ngh');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 2)]);
      controller.executeCommand('editor.action.addCursorsToTop');
      expect(controller.selections, <Selection>[
        caret(2, 2),
        caret(1, 2),
      ]);
    });

    test('adds the lines above the primary line in descending order', () {
      final MonacoEditorController controller = _controller('abcd\nef\ngh');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(3, 1)]);
      controller.executeCommand('editor.action.addCursorsToTop');
      expect(controller.selections, <Selection>[
        caret(3, 1),
        caret(2, 1),
        caret(1, 1),
      ]);
    });
  });

  group('editor.action.changeAll', () {
    test('selects every occurrence (same body as selectHighlights)', () {
      final MonacoEditorController controller = _controller('foo bar foo foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.changeAll');
      expect(controller.selections, <Selection>[
        sel(1, 1, 1, 4),
        sel(1, 9, 1, 12),
        sel(1, 13, 1, 16),
      ]);
    });

    test('selects the word under a bare caret first', () {
      final MonacoEditorController controller = _controller('foo bar foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.changeAll');
      expect(controller.selections, <Selection>[
        sel(1, 1, 1, 4),
        sel(1, 9, 1, 12),
      ]);
    });

    test('is blocked on a read-only model (`writable` precondition)', () {
      final MonacoEditorController controller = _controller(
        'foo bar foo',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
      expect(controller.executeCommand('editor.action.changeAll'), isFalse);
    });
  });

  group('editor.action.focusNextCursor / focusPreviousCursor', () {
    test('focusNextCursor rotates the primary cursor to the end', () {
      final MonacoEditorController controller = _controller('a\nb\nc');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      controller.executeCommand('editor.action.focusNextCursor');
      expect(controller.selections, <Selection>[
        caret(2, 1),
        caret(3, 1),
        caret(1, 1),
      ]);
      expect(controller.primarySelection, caret(2, 1));
    });

    test('focusPreviousCursor moves the last cursor to the front', () {
      final MonacoEditorController controller = _controller('a\nb\nc');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      controller.executeCommand('editor.action.focusPreviousCursor');
      expect(controller.selections, <Selection>[
        caret(3, 1),
        caret(1, 1),
        caret(2, 1),
      ]);
      expect(controller.primarySelection, caret(3, 1));
    });

    test('focusNextCursor with a single cursor is a no-op', () {
      final MonacoEditorController controller = _controller('a\nb');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(controller.executeCommand('editor.action.focusNextCursor'), isTrue);
      expect(controller.selections, <Selection>[caret(1, 1)]);
    });

    test('returns early on a read-only model', () {
      final MonacoEditorController controller = _controller(
        'a\nb\nc',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      expect(controller.executeCommand('editor.action.focusNextCursor'), isTrue);
      expect(controller.selections, <Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
    });
  });

  group('editor.action.moveSelectionToNextFindMatch', () {
    test('replaces the last selection with the next match', () {
      final MonacoEditorController controller = _controller(
        'foo\nbar\nfoo\nfoo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(3, 1, 3, 4)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(4, 1, 4, 4)]);
    });

    test('keeps earlier selections and moves only the last one', () {
      final MonacoEditorController controller = _controller(
        'foo bar foo baz foo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        sel(1, 1, 1, 4),
        sel(1, 9, 1, 12),
      ]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[
        sel(1, 1, 1, 4),
        sel(1, 17, 1, 20),
      ]);
    });

    test('a bare caret first selects the word under it (currentMatch)', () {
      final MonacoEditorController controller = _controller('foo bar foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(1, 9, 1, 12)]);
    });

    test('findNextMatch wraps to the top after the last match', () {
      final MonacoEditorController controller = _controller('foo bar foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 9, 1, 12)]);
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);
    });
  });

  group('editor.action.moveSelectionToPreviousFindMatch', () {
    test('replaces the last selection with the previous match', () {
      final MonacoEditorController controller = _controller(
        'foo\nbar\nfoo\nfoo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(3, 1, 3, 4)]);
      controller.executeCommand(
        'editor.action.moveSelectionToPreviousFindMatch',
      );
      expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);
    });

    test('findPreviousMatch wraps to the bottom before the first match', () {
      final MonacoEditorController controller = _controller('foo bar foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
      controller.executeCommand(
        'editor.action.moveSelectionToPreviousFindMatch',
      );
      expect(controller.selections, <Selection>[sel(1, 9, 1, 12)]);
    });
  });

  test('read-only models allow the move-selection commands', () {
    final MonacoEditorController controller = _controller(
      'foo bar foo',
      readOnly: true,
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    expect(
      controller.executeCommand('editor.action.moveSelectionToNextFindMatch'),
      isTrue,
    );
    expect(controller.selections, <Selection>[sel(1, 9, 1, 12)]);
  });

  test('the new ids are registered with command metadata', () {
    final MonacoEditorController controller = _controller('abc');
    addTearDown(controller.dispose);
    for (final String id in <String>[
      'editor.action.addCursorsToTop',
      'editor.action.addCursorsToBottom',
      'editor.action.changeAll',
      'editor.action.focusNextCursor',
      'editor.action.focusPreviousCursor',
      'editor.action.moveSelectionToNextFindMatch',
      'editor.action.moveSelectionToPreviousFindMatch',
    ]) {
      expect(controller.isCommandRegistered(id), isTrue, reason: id);
      expect(
        controller.commandMetadata.any(
          (MonacoCommandMetadata metadata) => metadata.id == id,
        ),
        isTrue,
        reason: id,
      );
    }
  });
}
