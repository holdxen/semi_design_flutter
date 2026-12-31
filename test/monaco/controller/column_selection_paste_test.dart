// Upstream-derived tests for block / column-selection paste (wave187, G6).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/test/browser/controller/columnSelectionPaste.test.ts`
//     — the oracle suite (`Column selection paste`); every case below cites
//     the test it mirrors by name.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:711-733` —
//     `PasteOperation.getEdits` routing (`distributeBlockToCursor = isBlock &&
//     config.multiCursorPaste === 'spread' && selections.length === 1`, `:712`)
//     and `_blockPaste` (`:725-733`).
//   * `src/vs/editor/common/commands/columnSelectionPasteCommand.ts:13-74` —
//     the command under test: `_padTextToBlockWidth` (`:55-68`), the per-row
//     edit loop (`:22-53`), `computeCursorState` (`:70-73`).
//   * `src/vs/editor/browser/controller/editContext/clipboardUtils.ts:41-68`
//     — `isBlock = viewModel.getCursorColumnSelectData().isReal` (`:49`), the
//     only upstream source of the flag.
//   * `src/vs/editor/common/cursor/cursor.ts:609-614` — `paste(..., isBlock)`
//     → `TypeOperations.paste` (`cursorTypeOperations.ts:60-62`).
//
// Harness difference: the upstream suite injects
// `{ text, pasteOnNewLine: false, multicursorText: splitLines(text), isBlock:
// true }` straight into `Handler.Paste` (`columnSelectionPaste.test.ts:35-44`).
// The port's `_paste()` reads those fields back from the clipboard metadata
// `_copy` wrote — since wave189 in upstream's global
// `InMemoryClipboardMetadataManager` (`clipboardUtils.ts:83-104`), so each
// case below copies a real rectangle with the `cursorColumnSelect*` core
// commands (`coreCommands.ts:413-580`) and then pastes it.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/column_selection_paste_command.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart'
    show visibleColumnFromColumn;
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/support/clipboard_metadata_manager.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Selection _sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

List<String> _lines(String text) => text.split(RegExp(r'\r\n|\r|\n'));

/// The suite's block (`columnSelectionPaste.test.ts:29`).
const String _block = 'A\nBC\nD';

/// Copies [source] as a rectangular selection (so the clipboard carries
/// upstream's `isBlock: true` metadata), swaps the document to [text], sets
/// [selections] and pastes.
///
/// Mirrors `assertPaste` (`columnSelectionPaste.test.ts:46-61`), which runs
/// `withTestCodeEditor(text, …)` + `paste(editor, …)` in one editor.
///
/// [pasteOptions] is applied after the copy and before the paste: the copy's
/// per-line column-select states run through `Cursor.setStates` upstream as
/// well (`coreCommands.ts:426` → `cursor.ts:124-127`), so a low
/// `multiCursorLimit` in force during the copy would truncate the copied
/// rectangle itself. The upstream oracle never copies — it injects the
/// payload straight into `Handler.Paste`
/// (`columnSelectionPaste.test.ts:35-44`) — and [pasteOptions] reproduces
/// that split: payload first, limit in force for the paste.
Future<MonacoEditorController> _pasteRectangle({
  required String source,
  required String text,
  required List<Selection> selections,
  MonacoEditorOptions? options,
  MonacoEditorOptions? pasteOptions,
}) async {
  final MonacoEditorOptions resolved = options ?? MonacoEditorOptions();
  final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
  final MonacoEditorController controller = MonacoEditorController(
    text: source,
    clipboard: clipboard,
    options: resolved,
  );
  addTearDown(controller.dispose);

  // Column-select the whole of every line of `source`
  // (`CoreNavigationCommands.ColumnSelect`, `coreCommands.ts:413-580`): the
  // anchor is the caret, `cursorColumnSelectDown` walks the rows and
  // `cursorColumnSelectRight` stops at the widest line end, so every row
  // copies whole (shorter rows hit the line-end fallback of
  // `ColumnSelection.columnSelect`, `cursorColumnSelection.ts:55-66`).
  final List<String> rows = _lines(source);
  int widest = 0;
  for (final String row in rows) {
    widest = math.max(
      widest,
      visibleColumnFromColumn(row, row.length + 1, resolved.tabSize),
    );
  }
  controller.setSelections(<Selection>[_caret(1, 1)]);
  for (int i = 1; i < rows.length; i++) {
    controller.executeCommand('cursorColumnSelectDown');
  }
  for (int i = 0; i < widest; i++) {
    controller.executeCommand('cursorColumnSelectRight');
  }
  controller.executeCommand('editor.action.clipboardCopyAction');
  await _settle();

  if (pasteOptions != null) controller.options = pasteOptions;

  controller.value = text;
  controller.setSelections(selections);
  controller.executeCommand('editor.action.clipboardPasteAction');
  await _settle();
  return controller;
}

/// Pastes [clipboardText] with no clipboard metadata (`multicursorText`,
/// `isBlock`) available — the upstream suite's
/// `payload: { multicursorText: null }` / `isBlock: undefined` variants.
///
/// Since wave189 the metadata lives in the process-wide
/// `InMemoryClipboardMetadataManager.INSTANCE`, so a fresh controller alone
/// no longer guarantees its absence: the singleton is cleared first, the way
/// the upstream suite's teardown does (`columnSelectionPaste.test.ts:31-33`,
/// `INSTANCE.get('')`).
Future<MonacoEditorController> _pasteWithoutMetadata({
  required String clipboardText,
  required String text,
  required List<Selection> selections,
  MonacoEditorOptions? options,
}) async {
  InMemoryClipboardMetadataManager.INSTANCE.get('');
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    clipboard: MemoryMonacoClipboard(clipboardText),
    options: options ?? MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  controller.setSelections(selections);
  controller.executeCommand('editor.action.clipboardPasteAction');
  await _settle();
  return controller;
}

/// Applies [command] to [model] exactly the way the controller applies an
/// `_EditPlan` batch (`_applyUserEditPlans` → `Document.applyEdits`) and
/// returns the resulting text plus the post-edit caret from
/// `ColumnSelectionPasteCommand.computeCursorState`.
({String value, Position caret}) _applyBlockPaste(
  Document model,
  ColumnSelectionPasteCommand command,
) {
  final List<ColumnPasteEditOperation> operations = command
      .getEditOperations(model);
  final int caretOffset = command.computeCursorState(model, operations);
  model.applyEdits(<ValidAnnotatedEditOperation>[
    for (final ColumnPasteEditOperation operation in operations)
      ValidAnnotatedEditOperation(
        null,
        Range(
          model.getPositionAt(operation.startOffset).lineNumber,
          model.getPositionAt(operation.startOffset).column,
          model.getPositionAt(operation.endOffset).lineNumber,
          model.getPositionAt(operation.endOffset).column,
        ),
        operation.text,
        false,
        false,
        false,
      ),
  ]);
  return (value: model.getValue(), caret: model.getPositionAt(caretOffset));
}

void main() {
  group('block paste at a single cursor (columnSelectionPaste.test.ts)', () {
    test('inserts successive rows from a single cursor', () async {
      // `columnSelectionPaste.test.ts:63-69`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'leftBC--right',
        'leftD --right',
      ]);
      expect(c.primarySelection, _sel(3, 7, 3, 7));
    });

    test('does not create cursors or truncate at the multi-cursor limit '
        '(columnSelectionPaste.test.ts:246-253)', () async {
      // The oracle runs this exact fixture with `multiCursorLimit: 1`: the
      // block paste must still land every padded row from the one cursor,
      // and the cursor set must not be cut. Upstream reaches
      // `Cursor.setStates` only after the edits, with the single selection
      // `computeCursorState` returns (`columnSelectionPasteCommand.ts:70-73`),
      // so the incoming array has length 1 — inside the limit, so the slice
      // at `cursor.ts:124-127` never runs. The port's
      // `_paste → _blockPaste → _applyUserEditPlans` hands
      // `_setCursorStates` that same single caret. The limit is applied
      // after the copy for the harness reason documented on
      // `_pasteRectangle`: the payload is produced first, exactly as the
      // oracle injects it (`columnSelectionPaste.test.ts:35-44`).
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 1, 5)],
        pasteOptions: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'multiCursorLimit': 1},
        ),
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'leftBC--right',
        'leftD --right',
      ]);
      // The one cursor survives: no cursor was created, none was truncated.
      expect(c.selections, <Selection>[_sel(3, 7, 3, 7)]);
    });

    test('replaces a single-line selection with the first row', () async {
      // `columnSelectionPaste.test.ts:71-77`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 1, 7)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA right',
        'leftBC--right',
        'leftD --right',
      ]);
    });

    test('uses the start of a reversed selection', () async {
      // `columnSelectionPaste.test.ts:79-85`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 7, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA right',
        'leftBC--right',
        'leftD --right',
      ]);
    });

    test('replaces an equal-height continuous selection with the first row',
        () async {
      // `columnSelectionPaste.test.ts:87-93`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 3, 7)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA right',
        '    BC',
        '    D ',
      ]);
      expect(c.primarySelection, _sel(3, 7, 3, 7));
    });

    test('replaces a reversed equal-height continuous selection', () async {
      // `columnSelectionPaste.test.ts:95-101`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(3, 7, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA right',
        '    BC',
        '    D ',
      ]);
    });

    test('replaces a full-line selection including its final newline',
        () async {
      // `columnSelectionPaste.test.ts:103-109`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'first\nsecond\nthird\nunselected',
        selections: <Selection>[_sel(1, 1, 4, 1)],
      );
      expect(c.value.split('\n'), <String>['A unselected', 'BC', 'D ']);
    });

    test('preserves the suffix when a reversed selection ends at column one',
        () async {
      // `columnSelectionPaste.test.ts:111-117`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nsecond\nthird\nunselected',
        selections: <Selection>[_sel(4, 1, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA unselected',
        '    BC',
        '    D ',
      ]);
    });

    test('replaces a shorter continuous selection with the first row',
        () async {
      // `columnSelectionPaste.test.ts:119-125`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nlast',
        selections: <Selection>[_sel(1, 5, 2, 7)],
      );
      expect(c.value.split('\n'), <String>['leftA right', 'lastBC', '    D ']);
    });

    test('replaces a taller continuous selection with the first row', () async {
      // `columnSelectionPaste.test.ts:127-133`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nmiddle\nmiddle\nleft--right',
        selections: <Selection>[_sel(1, 5, 4, 7)],
      );
      expect(c.value.split('\n'), <String>['leftA right', '    BC', '    D ']);
    });

    test('pads short and empty lines to the block column', () async {
      // `columnSelectionPaste.test.ts:135-141` — the document carries a short
      // and an empty row, so rows 1/2 have to be padded up to the block
      // column instead of being inserted at column 1.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nx\n',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'x   BC',
        '    D ',
      ]);
      expect(c.primarySelection, _sel(3, 7, 3, 7));
    });

    test('appends missing rows without moving the existing suffix', () async {
      // `columnSelectionPaste.test.ts:143-149`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        '    BC',
        '    D ',
      ]);
    });

    test('appends rows when the cursor is at the end of the file', () async {
      // `columnSelectionPaste.test.ts:151-157`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>['leftA ', '    BC', '    D ']);
    });

    test('pastes into an empty document', () async {
      // `columnSelectionPaste.test.ts:159-165`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: '',
        selections: <Selection>[_sel(1, 1, 1, 1)],
      );
      expect(c.value.split('\n'), <String>['A ', 'BC', 'D ']);
    });

    test('appends empty and trailing copied rows', () async {
      // `columnSelectionPaste.test.ts:185-192`, `pastedText: 'A\n\nD\n'`.
      // The middle row is empty, which a real rectangle cannot copy as '' (an
      // empty *middle* selection copies its line break), so the command is
      // driven directly.
      final Document model = Document.create('left');
      final ({String value, Position caret}) result = _applyBlockPaste(
        model,
        ColumnSelectionPasteCommand(
          selection: _sel(1, 5, 1, 5),
          text: _lines('A\n\nD\n'),
          tabSize: 4,
        ),
      );
      expect(result.value.split('\n'), <String>[
        'leftA',
        '     ',
        '    D',
        '     ',
      ]);
    });

    test('preserves empty and trailing copied rows', () async {
      // `columnSelectionPaste.test.ts:167-174`, `pastedText: 'A\n\nD\n'`.
      final Document model = Document.create('left--right\nleft--right\n'
          'left--right\nleft--right');
      final ({String value, Position caret}) result = _applyBlockPaste(
        model,
        ColumnSelectionPasteCommand(
          selection: _sel(1, 5, 1, 5),
          text: _lines('A\n\nD\n'),
          tabSize: 4,
        ),
      );
      expect(result.value.split('\n'), <String>[
        'leftA--right',
        'left --right',
        'leftD--right',
        'left --right',
      ]);
    });

    test('aligns using visible columns across tabs and spaces', () async {
      // `columnSelectionPaste.test.ts:194-200`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: '\tleft\n    left\n  \tleft',
        selections: <Selection>[_sel(1, 2, 1, 2)],
      );
      expect(c.value.split('\n'), <String>[
        '\tA left',
        '    BCleft',
        '  \tD left',
      ]);
    });

    test('pads short lines using the configured tab size', () async {
      // `columnSelectionPaste.test.ts:202-209`, `tabSize: 8`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: '\t--left\n\t\n',
        selections: <Selection>[_sel(1, 4, 1, 4)],
        options: MonacoEditorOptions(tabSize: 8),
      );
      expect(c.value.split('\n'), <String>[
        '\t--A left',
        '\t  BC',
        '          D ',
      ]);
    });

    test('pads using visible widths of graphemes and full-width characters',
        () async {
      // `columnSelectionPaste.test.ts:211-218`, `pastedText: 'A\nB\nC\nD'`.
      final MonacoEditorController c = await _pasteRectangle(
        source: 'A\nB\nC\nD',
        text: 'left--right\ne\u0301\n\u4E2D\n\u{1F600}',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA--right',
        'e\u0301   B',
        '\u4E2D  C',
        '\u{1F600}  D',
      ]);
    });

    test('uses grapheme boundaries and full-width character columns', () async {
      // `columnSelectionPaste.test.ts:220-226`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: '\u{1F600}left\ne\u0301xleft\n\u4E2Dleft',
        selections: <Selection>[_sel(1, 3, 1, 3)],
      );
      expect(c.value.split('\n'), <String>[
        '\u{1F600}A left',
        'e\u0301xBCleft',
        '\u4E2DD left',
      ]);
    });

    test('uses successive model lines when word wrap is enabled', () async {
      // `columnSelectionPaste.test.ts:237-244` — wrap never changes which
      // *model* line a row lands on.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 1, 5)],
        options: MonacoEditorOptions(
          wordWrap: MonacoWordWrap.wordWrapColumn,
          wordWrapColumn: 6,
        ),
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'leftBC--right',
        'leftD --right',
      ]);
    });

    test('ordinary multiline copies spread into a rectangle at a single cursor',
        () async {
      // `columnSelectionPaste.test.ts:324-331` (`payload: { isBlock: true }`).
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nlast',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'lastBC',
        '    D ',
      ]);
    });

    test('missing block metadata still spreads multiline text at a single '
        'cursor', () async {
      // `columnSelectionPaste.test.ts:333-340`
      // (`payload: { isBlock: true, multicursorText: null }`): the block half
      // never consults `multicursorText`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nlast',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'lastBC',
        '    D ',
      ]);
    });

    test('respects overtype and pads short rows', () async {
      // `columnSelectionPaste.test.ts:531-540` — `overtypeOnPaste: true` with
      // the editor in overtype mode picks `ReplaceOvertypeCommand` for every
      // row (`columnSelectionPasteCommand.ts:26`).
      final MonacoEditorController c = await _pasteRectangle(
        source: 'A\nBC\nD\nE',
        text: 'left--right\nleft--right\nx\n',
        selections: <Selection>[_sel(1, 5, 1, 5)],
        options: MonacoEditorOptions(overtype: true),
      );
      expect(c.value.split('\n'), <String>[
        'leftA right',
        'leftBCright',
        'x   D ',
        '    E ',
      ]);
    });

    test('does not edit a read-only document', () async {
      // `columnSelectionPaste.test.ts:362-369`.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController c = MonacoEditorController(
        text: 'left--right',
        clipboard: clipboard,
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(c.dispose);
      c.setSelections(<Selection>[_caret(1, 1)]);
      c.executeCommand('cursorColumnSelectDown');
      c.executeCommand('cursorColumnSelectRight');
      c.executeCommand('editor.action.clipboardCopyAction');
      await _settle();
      c.setSelections(<Selection>[_sel(1, 5, 1, 5)]);
      expect(
        c.executeCommand('editor.action.clipboardPasteAction'),
        isFalse,
      );
      await _settle();
      expect(c.value, 'left--right');
    });

    test('undo and redo preserve text and the original single selection',
        () async {
      // `columnSelectionPaste.test.ts:460-476`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nx',
        selections: <Selection>[_sel(1, 7, 1, 5)],
      );
      const List<String> after = <String>['leftA right', 'x   BC', '    D '];
      expect(c.value.split('\n'), after);
      expect(c.primarySelection, _sel(3, 7, 3, 7));

      c.undo();
      expect(c.value.split('\n'), <String>['left--right', 'x']);
      expect(c.primarySelection, _sel(1, 7, 1, 5));

      c.redo();
      expect(c.value.split('\n'), after);
      expect(c.primarySelection, _sel(3, 7, 3, 7));
    });

    test('leaves the cursor after rectangular padding on an empty trailing '
        'pasted row', () async {
      // `columnSelectionPaste.test.ts:427-436`.
      final MonacoEditorController c = await _pasteRectangle(
        source: 'A\nBC\n',
        text: 'left\nleft\nleft',
        selections: <Selection>[_caret(1, 5)],
      );
      expect(c.value.split('\n'), <String>['leftA ', 'leftBC', 'left  ']);
      expect(c.primarySelection, _sel(3, 7, 3, 7));
    });

    test('every block paste is its own undo element '
        '(EditOperationResult Before/After)', () async {
      // `cursorTypeEditOperations.ts:730-731`: `_blockPaste` returns
      // `EditOperationResult(…, { shouldPushStackElementBefore: true,
      // shouldPushStackElementAfter: true })`, so consecutive block pastes are
      // separate undo steps (`cursor.ts:361` / `:389`), exactly like the
      // upstream suite's undo/redo round trips
      // (`columnSelectionPaste.test.ts:460-476`).
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nleft--right',
        selections: <Selection>[_sel(1, 5, 1, 5)],
      );
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'leftBC--right',
        '    D ',
      ]);

      c.setSelections(<Selection>[_sel(1, 5, 1, 5)]);
      c.executeCommand('editor.action.clipboardPasteAction');
      await _settle();
      expect(c.value.split('\n'), <String>[
        'leftA A --right',
        'leftBCBC--right',
        '    D D ',
      ]);

      c.undo();
      expect(c.value.split('\n'), <String>[
        'leftA --right',
        'leftBC--right',
        '    D ',
      ]);
      c.undo();
      expect(c.value.split('\n'), <String>['left--right', 'left--right']);
    });
  });

  group('block paste only fires for a spread single cursor '
      '(cursorTypeEditOperations.ts:712)', () {
    test('distributes matching cursors in document order', () async {
      // `columnSelectionPaste.test.ts:255-261`: three destinations, so the
      // `selections.length === 1` gate fails and the copy falls back to the
      // `multicursorText` half — which sorts by range start
      // (`cursorTypeEditOperations.ts:718`), so row *i* lands on the *i*-th
      // cursor in document order even though the cursor set was created
      // backwards.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'xx\nyy\nzz',
        selections: <Selection>[
          _sel(3, 2, 3, 2),
          _sel(1, 2, 1, 2),
          _sel(2, 2, 2, 2),
        ],
      );
      expect(c.value.split('\n'), <String>['xAx', 'yBCy', 'zDz']);
    });

    test('a distributed paste at the cursor limit keeps every cursor '
        '(multiCursorLimit = cursor count)', () async {
      // Same three destinations as the test above, now at exactly
      // `multiCursorLimit: 3`: the paste replaces the states 1:1
      // (`_applyUserEditPlans` builds one resulting selection per plan), so
      // the array handed to `_setCursorStates` is inside the limit and the
      // slice at `cursor.ts:124-127` never runs — paste neither creates nor
      // loses cursors when the set sits at the limit.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'xx\nyy\nzz',
        selections: <Selection>[
          _sel(3, 2, 3, 2),
          _sel(1, 2, 1, 2),
          _sel(2, 2, 2, 2),
        ],
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'multiCursorLimit': 3},
        ),
      );
      expect(c.value.split('\n'), <String>['xAx', 'yBCy', 'zDz']);
      expect(c.selections, <Selection>[
        _sel(1, 3, 1, 3),
        _sel(2, 4, 2, 4),
        _sel(3, 3, 3, 3),
      ]);
    });

    test('distributes matching non-empty selections', () async {
      // `columnSelectionPaste.test.ts:263-269`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: '[one]\n[two]\n[three]',
        selections: <Selection>[_sel(1, 2, 1, 5), _sel(2, 2, 2, 5), _sel(3, 2, 3, 7)],
      );
      expect(c.value.split('\n'), <String>['[A]', '[BC]', '[D]']);
    });

    test('repeats the whole text when multiple cursor counts differ', () async {
      // `columnSelectionPaste.test.ts:271-277`: 3 rows but 2 destinations, so
      // neither half of `_distributePasteToCursors` matches and the paste
      // degrades to `_simplePaste`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'xx\nyy\nzz',
        selections: <Selection>[_sel(1, 2, 1, 2), _sel(3, 2, 3, 2)],
      );
      expect(c.value.split('\n'), <String>['xA', 'BC', 'Dx', 'yy', 'zA', 'BC', 'Dz']);
    });

    test('retains ordinary trailing-newline handling when spreading to '
        'multiple cursors', () async {
      // `columnSelectionPaste.test.ts:287-294`: `pastedText: 'A\nB\n'` loses
      // its trailing newline before the line count is compared.
      final MonacoEditorController c = await _pasteRectangle(
        source: 'A\nB\n',
        text: 'xx\nyy',
        selections: <Selection>[_sel(1, 2, 1, 2), _sel(2, 2, 2, 2)],
      );
      expect(c.value.split('\n'), <String>['xAx', 'yBy']);
    });

    test('full mode retains single-cursor multiline pasting', () async {
      // `columnSelectionPaste.test.ts:306-313`: `multiCursorPaste: 'full'`
      // disables the block half even with `isBlock: true`.
      final MonacoEditorController c = await _pasteRectangle(
        source: _block,
        text: 'left--right\nlast',
        selections: <Selection>[_sel(1, 5, 1, 5)],
        options: MonacoEditorOptions(
          multiCursorPaste: MonacoMultiCursorPaste.full,
        ),
      );
      expect(c.value.split('\n'), <String>['leftA', 'BC', 'D--right', 'last']);
    });

    test('full mode keeps whole-text pasting when row metadata does not match '
        'the cursor count', () async {
      // `columnSelectionPaste.test.ts:296-304`
      // (`payload: { multicursorText: null }`): with no usable metadata and
      // `multiCursorPaste: 'full'` every destination gets the whole text.
      final MonacoEditorController c = await _pasteWithoutMetadata(
        clipboardText: _block,
        text: 'xx\nyy\nzz',
        selections: <Selection>[
          _sel(1, 2, 1, 2),
          _sel(2, 2, 2, 2),
          _sel(3, 2, 3, 2),
        ],
        options: MonacoEditorOptions(
          multiCursorPaste: MonacoMultiCursorPaste.full,
        ),
      );
      expect(c.value.split('\n'), <String>[
        'xA',
        'BC',
        'Dx',
        'yA',
        'BC',
        'Dy',
        'zA',
        'BC',
        'Dz',
      ]);
    });

    test('preserves ordinary spread pasting without metadata', () async {
      // `columnSelectionPaste.test.ts:342-349`
      // (`payload: { isBlock: undefined, multicursorText: null }`).
      final MonacoEditorController c = await _pasteWithoutMetadata(
        clipboardText: _block,
        text: 'xx\nyy\nzz',
        selections: <Selection>[
          _sel(1, 2, 1, 2),
          _sel(2, 2, 2, 2),
          _sel(3, 2, 3, 2),
        ],
      );
      expect(c.value.split('\n'), <String>['xAx', 'yBCy', 'zDz']);
    });

    test('responds to spread, full, and spread configuration transitions',
        () async {
      // `columnSelectionPaste.test.ts:508-529`: the same clipboard and caret
      // produce the rectangle in `spread`, the plain multiline paste in
      // `full`, and the rectangle again when the option flips back.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController c = MonacoEditorController(
        text: _block,
        clipboard: clipboard,
        options: MonacoEditorOptions(),
      );
      addTearDown(c.dispose);
      expect(c.options.multiCursorPaste, MonacoMultiCursorPaste.spread);
      c.setSelections(<Selection>[_caret(1, 1)]);
      for (int i = 1; i < _lines(_block).length; i++) {
        c.executeCommand('cursorColumnSelectDown');
      }
      for (int i = 0; i < 2; i++) {
        c.executeCommand('cursorColumnSelectRight');
      }
      c.executeCommand('editor.action.clipboardCopyAction');
      await _settle();

      Future<void> pasteAndExpect(List<String> expected) async {
        c.value = 'left\nx\n';
        c.setSelections(<Selection>[_caret(1, 5)]);
        c.executeCommand('editor.action.clipboardPasteAction');
        await _settle();
        expect(c.value.split('\n'), expected);
        c.undo();
        expect(c.value.split('\n'), <String>['left', 'x', '']);
      }

      await pasteAndExpect(<String>['leftA ', 'x   BC', '    D ']);

      c.options = c.options.copyWith(
        multiCursorPaste: MonacoMultiCursorPaste.full,
      );
      expect(c.options.multiCursorPaste, MonacoMultiCursorPaste.full);
      await pasteAndExpect(<String>['leftA', 'BC', 'D', 'x', '']);

      c.options = c.options.copyWith(
        multiCursorPaste: MonacoMultiCursorPaste.spread,
      );
      expect(c.options.multiCursorPaste, MonacoMultiCursorPaste.spread);
      await pasteAndExpect(<String>['leftA ', 'x   BC', '    D ']);
    });
  });

  group('ColumnSelectionPasteCommand (columnSelectionPasteCommand.ts:13-74)',
      () {
    test('pads every row to the widest visible column of the block', () {
      // `_padTextToBlockWidth` (`:55-68`): rows are right-padded so the block
      // is rectangular before any edit is built; `computeCursorState` then
      // lands on the end of the last edit (`:70-73`).
      final ColumnSelectionPasteCommand command = ColumnSelectionPasteCommand(
        selection: _sel(1, 5, 1, 5),
        text: <String>['A', 'BC', 'D'],
        tabSize: 4,
      );
      final List<ColumnPasteEditOperation> probe = command.getEditOperations(
        Document.create('left--right\nleft--right\nleft--right'),
      );
      expect(
        <String>[for (final ColumnPasteEditOperation op in probe) op.text],
        <String>['A ', 'BC', 'D '],
      );

      final ({String value, Position caret}) result = _applyBlockPaste(
        Document.create('left--right'),
        command,
      );
      expect(result.value.split('\n'), <String>[
        'leftA --right',
        '    BC',
        '    D ',
      ]);
      expect(result.caret, const Position(3, 7));
    });

    test('an end-of-document append carries the trailing empty row', () {
      // `columnSelectionPasteCommand.ts:30-36`: everything after the first row
      // becomes one `'\n' + padding + …` edit at the end of the last line.
      final ColumnSelectionPasteCommand command = ColumnSelectionPasteCommand(
        selection: _sel(1, 5, 1, 5),
        text: _lines('A\n\nD\n'),
        tabSize: 4,
      );
      final Document probe = Document.create('left');
      final List<ColumnPasteEditOperation> operations = command
          .getEditOperations(probe);
      expect(operations, hasLength(2));
      expect(operations.first.text, 'A');
      expect(operations.first.startOffset, probe.getOffsetAt(1, 5));
      expect(operations.last.startOffset, probe.getOffsetAt(1, 5));
      expect(operations.last.endOffset, operations.last.startOffset);
      const String padding = '    ';
      expect(
        operations.last.text,
        '\n$padding \n${padding}D\n$padding ',
      );

      final ({String value, Position caret}) result = _applyBlockPaste(
        Document.create('left'),
        command,
      );
      expect(result.value.split('\n'), <String>[
        'leftA',
        '     ',
        '    D',
        '     ',
      ]);
      expect(result.caret, const Position(4, 6));
    });

    test('overtype stretches each row range like ReplaceOvertypeCommand', () {
      // `replaceCommand.ts:56-68` through `columnSelectionPasteCommand.ts:26`.
      final Document plainModel = Document.create('left--right');
      final ColumnSelectionPasteCommand plain = ColumnSelectionPasteCommand(
        selection: _sel(1, 5, 1, 5),
        text: <String>['ABC'],
        tabSize: 4,
      );
      expect(
        plain.getEditOperations(plainModel).single.endOffset,
        plainModel.getOffsetAt(1, 5),
      );

      final Document overtypeModel = Document.create('left--right');
      final ColumnSelectionPasteCommand overtype = ColumnSelectionPasteCommand(
        selection: _sel(1, 5, 1, 5),
        text: <String>['ABC'],
        tabSize: 4,
        overtype: true,
      );
      // A caret plus `text.length` → the range runs to column 8.
      expect(
        overtype.getEditOperations(overtypeModel).single.endOffset,
        overtypeModel.getOffsetAt(1, 8),
      );
      expect(
        _applyBlockPaste(Document.create('left--right'), plain).value,
        'leftABC--right',
      );
      expect(
        _applyBlockPaste(Document.create('left--right'), overtype).value,
        'leftABCight',
      );
    });
  });
}
