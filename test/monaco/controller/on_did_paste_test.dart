// Upstream-derived tests for the controller-level `onDidPaste` event
// (wave189, gap (b)).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:149-150`
//     — `_onDidPaste: Emitter<editorBrowser.IPasteEvent>` and
//     `public readonly onDidPaste`.
//   * `:1207-1218` — the ONLY fire site: `_paste` captures
//     `viewModel.getSelection().getStartPosition()` before `viewModel.paste`
//     and again after it, then fires
//     `{ clipboardEvent, range: Range(start, end), languageId: mode }`,
//     gated on `source === 'keyboard'`. Every upstream paste entry passes
//     `'keyboard'`: the action (`contrib/clipboard/browser/clipboard.ts:326`)
//     and the edit-context delegate (`codeEditorWidget.ts:1932`, from
//     `textAreaEditContext.ts:305`), so the port's single `_paste()` — the
//     `editor.action.clipboardPasteAction` handler — always fires.
//   * `src/vs/editor/browser/editorBrowser.ts:548-552` — `IPasteEvent`
//     (`range`, `languageId`, `clipboardEvent?`).
//   * Consumers that read `{ range }`: `contrib/indentation/browser/
//     indentation.ts:400` (`AutoIndentOnPaste`) and
//     `contrib/format/browser/formatActions.ts:200`.
//   * Oracle: `columnSelectionPaste.test.ts:491-508` "reports pasted ranges
//     for cursors and multiline destination selections" — TWO pastes produce
//     exactly TWO events, each `{ range: Range(1, 5, 3, 7) }`: ONE event per
//     paste (never one per cursor), spanning the primary selection's start
//     before the paste to the primary selection's start after it.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart'
    show visibleColumnFromColumn;
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Selection _sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

List<String> _lines(String text) => text.split(RegExp(r'\r\n|\r|\n'));

/// Column-selects every line of [source] and copies it, so the clipboard
/// carries a rectangular selection's `isBlock` metadata
/// (`clipboardUtils.ts:41,49`) — the port's equivalent of the upstream
/// suite's `paste(editor)` helper, which injects `isBlock: true` directly
/// (`columnSelectionPaste.test.ts:35-44`).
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
  group('onDidPaste (codeEditorWidget.ts:1207-1218)', () {
    test(
      'fires once per block paste with the pasted range '
      '(columnSelectionPaste.test.ts:495)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorOptions options = MonacoEditorOptions();
        final MonacoEditorController source = MonacoEditorController(
          text: 'A\nBC\nD',
          clipboard: clipboard,
          options: options,
        );
        addTearDown(source.dispose);
        await _copyRectangle(source, 'A\nBC\nD', options);

        final MonacoEditorController target = MonacoEditorController(
          text: 'left--right\nleft--right\nleft--right',
          clipboard: clipboard,
          options: MonacoEditorOptions(),
        );
        addTearDown(target.dispose);
        final List<MonacoPasteEvent> events = <MonacoPasteEvent>[];
        target.addDidPasteListener(events.add);

        target.setSelections(<Selection>[_caret(1, 5)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        expect(target.value.split('\n'), <String>[
          'leftA --right',
          'leftBC--right',
          'leftD --right',
        ]);
        expect(events, hasLength(1));
        expect(events.single.range, Range(1, 5, 3, 7));
      },
    );

    test(
      'fires once for a multiline destination selection '
      '(columnSelectionPaste.test.ts:500-507)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorOptions options = MonacoEditorOptions();
        final MonacoEditorController source = MonacoEditorController(
          text: 'A\nBC\nD',
          clipboard: clipboard,
          options: options,
        );
        addTearDown(source.dispose);
        await _copyRectangle(source, 'A\nBC\nD', options);

        final MonacoEditorController target = MonacoEditorController(
          text: 'left--right\nleft--right\nleft--right',
          clipboard: clipboard,
          options: MonacoEditorOptions(),
        );
        addTearDown(target.dispose);
        final List<MonacoPasteEvent> events = <MonacoPasteEvent>[];
        target.addDidPasteListener(events.add);

        target.setSelections(<Selection>[_sel(1, 5, 2, 7)]);
        target.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        // The range starts at the destination selection's start and ends at
        // the primary selection's start after the paste (the block paste's
        // post-edit caret, `columnSelectionPasteCommand.ts:70-73`).
        expect(events, hasLength(1));
        expect(events.single.range, Range(1, 5, 3, 7));
      },
    );

    test(
      'fires exactly once for a multi-cursor paste, with the primary range',
      () async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'xx\nyy',
          clipboard: MemoryMonacoClipboard('A\nB'),
          options: MonacoEditorOptions(),
        );
        addTearDown(controller.dispose);
        final List<MonacoPasteEvent> events = <MonacoPasteEvent>[];
        controller.addDidPasteListener(events.add);

        controller.setSelections(<Selection>[
          _caret(1, 2),
          _caret(2, 2),
        ]);
        controller.executeCommand('editor.action.clipboardPasteAction');
        await _settle();

        expect(controller.value.split('\n'), <String>['xAx', 'yBy']);
        // ONE event for the whole paste operation: the range spans the
        // primary selection's start before → after
        // (`codeEditorWidget.ts:1211-1216` reads `viewModel.getSelection()`,
        // the primary cursor, once on each side of `viewModel.paste`).
        expect(events, hasLength(1));
        expect(events.single.range, Range(1, 2, 1, 3));
      },
    );

    test('does not fire on plain typing or value changes', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        clipboard: MemoryMonacoClipboard(),
      );
      addTearDown(controller.dispose);
      final List<MonacoPasteEvent> events = <MonacoPasteEvent>[];
      controller.addDidPasteListener(events.add);

      controller.applyTextInput(
        'abc',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      await _settle();
      controller.value = 'xy';
      await _settle();

      expect(controller.value, 'xy');
      expect(events, isEmpty);
    });

    test('does not fire when the clipboard yields no text', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        clipboard: MemoryMonacoClipboard(),
      );
      addTearDown(controller.dispose);
      final List<MonacoPasteEvent> events = <MonacoPasteEvent>[];
      controller.addDidPasteListener(events.add);

      controller.executeCommand('editor.action.clipboardPasteAction');
      await _settle();

      expect(controller.value, 'ab');
      expect(events, isEmpty);
    });
  });
}
