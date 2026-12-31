// Upstream-derived tests for the process-wide clipboard metadata manager
// (wave189, gap (a): `InMemoryClipboardMetadataManager.INSTANCE`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/browser/controller/editContext/clipboardUtils.ts:83-104`
//     — `InMemoryClipboardMetadataManager.INSTANCE`: a process-wide singleton
//     holding ONE `{ lastCopiedValue, data }` slot. `set` (`:92-94`)
//     overwrites it with the text just written to the clipboard; `get`
//     (`:96-103`) returns the metadata only when the pasted text matches the
//     stored one exactly (`:97`) and clears the slot on a mismatch (`:101`).
//   * `:17-30,37-44` — every copy/cut records `ClipboardStoredMetadata`
//     (`isFromEmptySelection`, `isBlock`, `multicursorText`, …) under the
//     copied text; `:310` reads it back when a paste has no serialized
//     `vscode-editor-data` flavour.
//   * `src/vs/editor/test/browser/controller/columnSelectionPaste.test.ts`
//     — oracles: "changing the selection clears rectangular identity"
//     (`:633`), "in-memory clipboard fallback retains rectangular identity
//     only for matching text" (`:641`), "pastes a copied rectangle into
//     another editor using serialized metadata" (`:657`).
//
// The port has no `vscode-editor-data` clipboard flavour (documented
// residual), so the in-memory manager is the ONLY metadata channel — the
// same fallback path `columnSelectionPaste.test.ts:641` pins upstream.
// Before this wave the metadata lived on the controller instance
// (`_lastClipboardText` / `_lastClipboardIsBlock` / …), so a copy in editor A
// was invisible to a paste in editor B.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart'
    show visibleColumnFromColumn;
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Selection _sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

List<String> _lines(String text) => text.split(RegExp(r'\r\n|\r|\n'));

/// Column-selects every line of [source] on [c] and copies it, so the
/// clipboard carries a rectangular selection's metadata (`isBlock: true` plus
/// one `multicursorText` entry per row).
///
/// Mirrors `selectColumn(viewModel, …)` + `copy(viewModel)` of
/// `columnSelectionPaste.test.ts:620-660`: the anchor is the caret,
/// `cursorColumnSelectDown` walks the rows and `cursorColumnSelectRight`
/// stops at the widest line end.
Future<void> _copyRectangle(
  MonacoEditorController c,
  String source,
  MonacoEditorOptions options,
) async {
  final List<String> rows = _lines(source);
  int widest = 0;
  for (final String row in rows) {
    widest = math.max(
      widest,
      visibleColumnFromColumn(row, row.length + 1, options.tabSize),
    );
  }
  c.setSelections(<Selection>[_caret(1, 1)]);
  for (int i = 1; i < rows.length; i++) {
    c.executeCommand('cursorColumnSelectDown');
  }
  for (int i = 0; i < widest; i++) {
    c.executeCommand('cursorColumnSelectRight');
  }
  c.executeCommand('editor.action.clipboardCopyAction');
  await _settle();
}

void main() {
  group('InMemoryClipboardMetadataManager (clipboardUtils.ts:83-104)', () {
    test(
      'copy in one editor keeps isBlock for a paste in another '
      '(columnSelectionPaste.test.ts:657)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorOptions options = MonacoEditorOptions();
        final MonacoEditorController source = MonacoEditorController(
          text: 'AA\nBB\nCC',
          clipboard: clipboard,
          options: options,
        );
        addTearDown(source.dispose);
        await _copyRectangle(source, 'AA\nBB\nCC', options);

        final MonacoEditorController target = MonacoEditorController(
          text: 'left--right\nleft--right\nleft--right',
          clipboard: clipboard,
          options: MonacoEditorOptions(),
        );
        addTearDown(target.dispose);
        target.setSelections(<Selection>[_caret(1, 5)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        // `columnSelectionPaste.test.ts:666-670`: the target editor pastes
        // the rectangle because the metadata travelled with the clipboard
        // text, even though the target never copied anything.
        expect(target.value.split('\n'), <String>[
          'leftAA--right',
          'leftBB--right',
          'leftCC--right',
        ]);
      },
    );

    test(
      'copy in one editor keeps multicursorText for a paste in another',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorController source = MonacoEditorController(
          text: 'one\ntwo',
          clipboard: clipboard,
        );
        addTearDown(source.dispose);
        source.setSelections(<Selection>[
          _sel(1, 1, 1, 4),
          _sel(2, 1, 2, 4),
        ]);
        source.executeCommand('editor.action.clipboardCopyAction');
        await _settle();

        // `multiCursorPaste: 'full'` without metadata pastes the whole text
        // at every cursor (`columnSelectionPaste.test.ts:296-304`), so the
        // per-row distribution below can only come from `multicursorText`
        // (`cursorTypeEditOperations.ts:738-740`, checked before the
        // spread/full gate).
        final MonacoEditorController target = MonacoEditorController(
          text: 'xx\nyy',
          clipboard: clipboard,
          options: MonacoEditorOptions(
            multiCursorPaste: MonacoMultiCursorPaste.full,
          ),
        );
        addTearDown(target.dispose);
        target.setSelections(<Selection>[_caret(1, 2), _caret(2, 2)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        expect(target.value.split('\n'), <String>['xonex', 'ytwoy']);
      },
    );

    test(
      'metadata matches only the exact copied text and a mismatch clears it '
      '(columnSelectionPaste.test.ts:641)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorOptions options = MonacoEditorOptions();
        final MonacoEditorController source = MonacoEditorController(
          text: 'AA\nBB\nCC',
          clipboard: clipboard,
          options: options,
        );
        addTearDown(source.dispose);
        await _copyRectangle(source, 'AA\nBB\nCC', options);

        final MonacoEditorController target = MonacoEditorController(
          text: 'left--right\nleft--right\nleft--right',
          clipboard: clipboard,
          options: MonacoEditorOptions(),
        );
        addTearDown(target.dispose);

        // Matching text → the in-memory fallback supplies `isBlock`.
        target.setSelections(<Selection>[_caret(1, 5)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();
        expect(target.value.split('\n'), <String>[
          'leftAA--right',
          'leftBB--right',
          'leftCC--right',
        ]);

        // `columnSelectionPaste.test.ts:653`: an external write of different
        // text must not match — and per `clipboardUtils.ts:101` the mismatch
        // CLEARS the stored slot.
        await clipboard.writeText('external');
        target.value = 'yy';
        target.setSelections(<Selection>[_caret(1, 2)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();
        expect(target.value.split('\n'), <String>['yexternaly']);

        // The slot was cleared by the mismatch, so pasting the ORIGINAL
        // rectangle text again has no metadata either: a plain multiline
        // paste instead of a block paste.
        await clipboard.writeText('AA\nBB\nCC');
        target.value = 'yy';
        target.setSelections(<Selection>[_caret(1, 2)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();
        expect(target.value.split('\n'), <String>['yAA', 'BB', 'CCy']);
      },
    );

    test(
      'changing the selection clears rectangular identity '
      '(columnSelectionPaste.test.ts:633)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorOptions options = MonacoEditorOptions();
        final MonacoEditorController source = MonacoEditorController(
          text: 'AA\nBB\nCC',
          clipboard: clipboard,
          options: options,
        );
        addTearDown(source.dispose);
        await _copyRectangle(source, 'AA\nBB\nCC', options);

        // An ordinary selection change forgets the rectangle (`_emit`
        // clears `_columnSelectData`, `cursor.ts:134`), so the re-copy
        // carries `isBlock: false`.
        source.setSelections(<Selection>[_sel(1, 1, 1, 3)]);
        source.executeCommand('editor.action.clipboardCopyAction');
        await _settle();

        final MonacoEditorController target = MonacoEditorController(
          text: 'left--right\nleft--right\nleft--right',
          clipboard: clipboard,
          options: MonacoEditorOptions(),
        );
        addTearDown(target.dispose);
        target.setSelections(<Selection>[_caret(1, 5)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        expect(target.value.split('\n'), <String>[
          'leftAA--right',
          'left--right',
          'left--right',
        ]);
      },
    );
  });
}
