// Upstream-derived tests for `editor.overtypeOnPaste` (wave134, MON-F-51).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/config/editorOptions.ts:6695-6698` —
//     `editor.overtypeOnPaste` boolean, default `true`:
//     "Controls whether pasting should overtype."
//   * `src/vs/editor/common/cursorCommon.ts:82,106,146,183-185` —
//     `CursorConfiguration.overtypeOnPaste` and `inputMode`
//     (`InputMode.getInputMode()`, `'insert' | 'overtype'`);
//     `shouldRecreate` includes `EditorOption.overtypeOnPaste`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:711-800` —
//     `PasteOperation.getEdits` (`_blockPaste`, `_distributedPaste`,
//     `_simplePaste`): when `config.overtypeOnPaste && config.inputMode ===
//     'overtype'` the command is `ReplaceOvertypeCommand`, otherwise
//     `ReplaceCommand`. The paste-on-new-line branch always uses
//     `ReplaceCommandThatPreservesSelection`.
//   * `src/vs/editor/common/commands/replaceCommand.ts:35-77,214-238` —
//     `ReplaceOvertypeCommand.getEditOperations`: the replaced range ends
//     `text.length - 1` characters past a non-empty selection's end
//     (`text.length` past a caret), computed by
//     `addPositiveOffsetToModelPosition` and clamped to the selection's last
//     line; `computeCursorState` puts the caret at the inverse edit range's end
//     (`start + text.length` in the resulting document).
//   * `src/vs/editor/common/inputMode.ts` — `InputMode.setInputMode`;
//     `editorConfiguration.ts:100,132` refreshes the editor configuration on
//     `onDidChangeInputMode`. The port models the insert/overtype toggle as
//     `MonacoEditorOptions.overtype` (flipped by
//     `editor.action.toggleOvertypeInsertMode`) and caches it in the
//     `CursorConfiguration` snapshot as `inputMode`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// Drives the real clipboard paste path with `overtypeOnPaste` passed through
/// `extraOptions` (the option is stored in the extra-options map, like the
/// upstream `editor.overtypeOnPaste` setting).
Future<MonacoEditorController> _paste(
  String text, {
  required String clipboardText,
  required List<Selection> selections,
  bool overtype = false,
  bool overtypeOnPaste = true,
  bool detectIndentation = false,
}) async {
  final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(clipboardText);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      detectIndentation: detectIndentation,
      tabSize: 4,
      insertSpaces: true,
      overtype: overtype,
      extraOptions: <String, Object?>{'overtypeOnPaste': overtypeOnPaste},
    ),
    clipboard: clipboard,
  );
  addTearDown(controller.dispose);
  controller.setSelections(selections);
  expect(
    controller.executeCommand('editor.action.clipboardPasteAction'),
    isTrue,
  );
  await _settle();
  return controller;
}

void main() {
  group('input mode insert (upstream default)', () {
    test('overtypeOnPaste does nothing: paste replaces a selection', () async {
      // `PasteOperation._simplePaste`: `config.inputMode === 'overtype'` is
      // false, so `ReplaceCommand` replaces exactly the selection.
      final MonacoEditorController controller = await _paste(
        'hello world foo',
        clipboardText: 'XY',
        selections: <Selection>[Selection(1, 7, 1, 12)],
        overtype: false,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'hello XY foo');
      expect(controller.primarySelection, _caret(1, 9));
    });

    test('inserts at a caret', () async {
      final MonacoEditorController controller = await _paste(
        'abcdef',
        clipboardText: 'XY',
        selections: <Selection>[_caret(1, 2)],
        overtype: false,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'aXYbcdef');
      expect(controller.primarySelection, _caret(1, 4));
    });
  });

  group('overtype input mode with overtypeOnPaste: true', () {
    test('a selection mid-line consumes text.length - 1 chars after it', () async {
      // Selection "world" (columns 7..12: 5 chars) ends at offset 11; plus
      // `text.length - 1` = 1 -> offset 12, so "world " (6 chars) becomes "XY"
      // and the following "foo" stays untouched.
      final MonacoEditorController controller = await _paste(
        'hello world foo',
        clipboardText: 'XY',
        selections: <Selection>[Selection(1, 7, 1, 12)],
        overtype: true,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'hello XYfoo');
      expect(controller.primarySelection, _caret(1, 9));
    });

    test(
      'a selection at the line end is clamped to the initial end line',
      () async {
        final MonacoEditorController controller = await _paste(
          'hello world',
          clipboardText: 'XY',
          selections: <Selection>[Selection(1, 7, 1, 12)],
          overtype: true,
          overtypeOnPaste: true,
        );
        expect(controller.value, 'hello XY');
        expect(controller.primarySelection, _caret(1, 9));
      },
    );

    test('a caret overtypes the next text.length characters', () async {
      final MonacoEditorController controller = await _paste(
        'abcdef',
        clipboardText: 'XY',
        selections: <Selection>[_caret(1, 2)],
        overtype: true,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'aXYdef');
      expect(controller.primarySelection, _caret(1, 4));
    });

    test('a caret near the line end stops at the line end', () async {
      // `addPositiveOffsetToModelPosition` would run past the line, but
      // `ReplaceOvertypeCommand` clamps to the initial end line's max column.
      final MonacoEditorController controller = await _paste(
        'abcdef',
        clipboardText: 'XYZ',
        selections: <Selection>[_caret(1, 5)],
        overtype: true,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'abcdXYZ');
      expect(controller.primarySelection, _caret(1, 8));
    });

    test('a multiline paste at a caret replaces on the initial line and the '
        'caret lands after the inserted text', () async {
      final MonacoEditorController controller = await _paste(
        'abcdef\nghijkl',
        clipboardText: 'X\nY',
        selections: <Selection>[_caret(1, 2)],
        overtype: true,
        overtypeOnPaste: true,
      );
      // Caret (1,2) + 3 chars on line 1 -> replaces "bcd"; the inserted "X\nY"
      // ends at offset 4 in the result.
      expect(controller.value, 'aX\nYef\nghijkl');
      expect(controller.primarySelection, _caret(2, 2));
    });

    test('a multiline paste over a selection is clamped to the selection end '
        'line', () async {
      final MonacoEditorController controller = await _paste(
        'abc def\nghi jkl',
        clipboardText: 'X\nY',
        selections: <Selection>[Selection(1, 5, 1, 8)],
        overtype: true,
        overtypeOnPaste: true,
      );
      // Selection "def" is offsets 4..7; its end is already the line's max
      // column (offset 7), so the + (3 - 1) delta would cross the newline and
      // `ReplaceOvertypeCommand` clamps the replacement back to line 1's max
      // column: only "def" is replaced, the line break stays. The cursor is at
      // start + text.length = 7, i.e. line 2, column 2.
      expect(controller.value, 'abc X\nY\nghi jkl');
      expect(controller.primarySelection, _caret(2, 2));
    });

    test('a multiline paste over a selection overwrites to the end of the '
        'end line but never past it', () async {
      final MonacoEditorController controller = await _paste(
        'abc def ghi',
        clipboardText: 'X\nYZW',
        selections: <Selection>[Selection(1, 5, 1, 8)],
        overtype: true,
        overtypeOnPaste: true,
      );
      // The selection "def" ends at offset 7; + (5 - 1) = offset 11, the max
      // column of line 1 (after "ghi"). "def ghi" is replaced by "X\nYZW"; the
      // newline and line 2 are untouched.
      expect(controller.value, 'abc X\nYZW');
      expect(controller.primarySelection, _caret(2, 4));
    });

    test('a multiline selection is overwritten through its end', () async {
      final MonacoEditorController controller = await _paste(
        'ab\ncd\nef',
        clipboardText: 'XYZ',
        selections: <Selection>[Selection(1, 2, 3, 2)],
        overtype: true,
        overtypeOnPaste: true,
      );
      // Selection 1:2..3:2 ("b\ncd\ne") ends at (3,2); + 2 chars -> (3,3), the
      // line end. It is replaced by "XYZ": "aXYZ".
      expect(controller.value, 'aXYZ');
      expect(controller.primarySelection, _caret(1, 5));
    });

    test('multi-cursor spread paste overtypes every cursor', () async {
      // `_distributedPaste` uses `ReplaceOvertypeCommand` for each
      // distributed part, like the upstream column selection test
      // "respects overtype and pads short rows".
      final MonacoEditorController controller = await _paste(
        'ab\ncd',
        clipboardText: 'X\nY',
        selections: <Selection>[_caret(1, 2), _caret(2, 2)],
        overtype: true,
        overtypeOnPaste: true,
      );
      expect(controller.value, 'aX\ncY');
      expect(controller.selections, <Selection>[_caret(1, 3), _caret(2, 3)]);
    });
  });

  group('overtype input mode with overtypeOnPaste: false', () {
    test('a selection is replaced without consuming following text', () async {
      // `ReplaceCommand`: exactly the selection is replaced.
      final MonacoEditorController controller = await _paste(
        'hello world foo',
        clipboardText: 'XY',
        selections: <Selection>[Selection(1, 7, 1, 12)],
        overtype: true,
        overtypeOnPaste: false,
      );
      expect(controller.value, 'hello XY foo');
      expect(controller.primarySelection, _caret(1, 9));
    });

    test('a caret inserts instead of overtyping', () async {
      final MonacoEditorController controller = await _paste(
        'abcdef',
        clipboardText: 'XY',
        selections: <Selection>[_caret(1, 2)],
        overtype: true,
        overtypeOnPaste: false,
      );
      expect(controller.value, 'aXYbcdef');
      expect(controller.primarySelection, _caret(1, 4));
    });

    test('a multiline paste over a selection stays a plain replace', () async {
      final MonacoEditorController controller = await _paste(
        'abc def\nghi jkl',
        clipboardText: 'X\nY',
        selections: <Selection>[Selection(1, 5, 1, 8)],
        overtype: true,
        overtypeOnPaste: false,
      );
      expect(controller.value, 'abc X\nY\nghi jkl');
      expect(controller.primarySelection, _caret(2, 2));
    });

    test('multi-cursor spread paste inserts at every cursor', () async {
      final MonacoEditorController controller = await _paste(
        'ab\ncd',
        clipboardText: 'X\nY',
        selections: <Selection>[_caret(1, 2), _caret(2, 2)],
        overtype: true,
        overtypeOnPaste: false,
      );
      expect(controller.value, 'aXb\ncYd');
      expect(controller.selections, <Selection>[_caret(1, 3), _caret(2, 3)]);
    });
  });

  group('CursorConfiguration refresh', () {
    test('toggleOvertypeInsertMode refreshes the cached inputMode', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard('XY');
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello world foo',
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: <String, Object?>{'overtypeOnPaste': true},
        ),
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.inputMode, 'insert');
      expect(configuration.overtypeOnPaste, isTrue);

      // `InputMode.setInputMode('overtype')` -> editorConfiguration recompute
      // -> cursor configuration refresh (`editorConfiguration.ts:100,132`).
      expect(
        controller.executeCommand('editor.action.toggleOvertypeInsertMode'),
        isTrue,
      );
      expect(identical(controller.cursorConfiguration, configuration), isTrue);
      expect(configuration.inputMode, 'overtype');

      controller.setSelections(<Selection>[Selection(1, 7, 1, 12)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(controller.value, 'hello XYfoo');
      expect(controller.primarySelection, _caret(1, 9));

      controller.executeCommand('editor.action.toggleOvertypeInsertMode');
      expect(configuration.inputMode, 'insert');
    });

    test('an options change to overtypeOnPaste rebuilds the cached snapshot '
        'and gates paste', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard('XY');
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello world foo',
        options: MonacoEditorOptions(
          detectIndentation: false,
          overtype: true,
          extraOptions: <String, Object?>{'overtypeOnPaste': true},
        ),
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.inputMode, 'overtype');
      expect(configuration.overtypeOnPaste, isTrue);

      // `CursorConfiguration.shouldRecreate` includes
      // `EditorOption.overtypeOnPaste` (`cursorCommon.ts:106`).
      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{'overtypeOnPaste': false},
      );
      expect(identical(controller.cursorConfiguration, configuration), isTrue);
      expect(configuration.overtypeOnPaste, isFalse);
      expect(configuration.inputMode, 'overtype');

      controller.setSelections(<Selection>[Selection(1, 7, 1, 12)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(controller.value, 'hello XY foo');
      expect(controller.primarySelection, _caret(1, 9));
    });

    test('the effective (detected) indentation survives a toggle', () async {
      // Toggling the input mode must not reset the detected model options of
      // the cached snapshot to `options.tabSize`/`insertSpaces`.
      final MonacoEditorController controller = MonacoEditorController(
        text: '  ab\n    cd',
        languageId: 'dart',
        options: MonacoEditorOptions(tabSize: 4, insertSpaces: true),
      );
      addTearDown(controller.dispose);
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.tabSize, 2);
      expect(configuration.insertSpaces, isTrue);
      controller.executeCommand('editor.action.toggleOvertypeInsertMode');
      expect(configuration.inputMode, 'overtype');
      expect(configuration.tabSize, 2);
      expect(configuration.insertSpaces, isTrue);
      expect(configuration.indentSize, 2);
    });
  });

  group('typing overtype reads the cached inputMode', () {
    test('multi-cursor typing overtypes when the snapshot says overtype even '
        'if the raw options say insert', () {
      // `SimpleCharacterTypeOperation` chooses `ReplaceOvertypeCommand` from
      // `config.inputMode === 'overtype'`
      // (`cursorTypeEditOperations.ts:561`). Raw options: insert; cached
      // snapshot: overtype (the same divergence a test-only snapshot update
      // can create).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
        options: MonacoEditorOptions(detectIndentation: false, overtype: false),
      );
      addTearDown(controller.dispose);
      controller.cursorConfiguration.update(
        options: controller.options.copyWith(overtype: true),
      );
      expect(controller.options.overtype, isFalse);
      expect(controller.cursorConfiguration.inputMode, 'overtype');
      controller.setSelections(<Selection>[_caret(1, 2), _caret(2, 2)]);
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(controller.value, 'aX\ncX');
      expect(controller.selections, <Selection>[_caret(1, 3), _caret(2, 3)]);
    });

    test('multi-cursor typing inserts when the snapshot says insert even if '
        'the raw options say overtype', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
        options: MonacoEditorOptions(detectIndentation: false, overtype: true),
      );
      addTearDown(controller.dispose);
      controller.cursorConfiguration.update(
        options: controller.options.copyWith(overtype: false),
      );
      expect(controller.options.overtype, isTrue);
      expect(controller.cursorConfiguration.inputMode, 'insert');
      controller.setSelections(<Selection>[_caret(1, 2), _caret(2, 2)]);
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(controller.value, 'aXb\ncXd');
      expect(controller.selections, <Selection>[_caret(1, 3), _caret(2, 3)]);
    });

    test('toggleOvertypeInsertMode drives multi-cursor typing overtype', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 2), _caret(2, 2)]);
      controller.executeCommand('editor.action.toggleOvertypeInsertMode');
      expect(controller.cursorConfiguration.inputMode, 'overtype');
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(controller.value, 'aX\ncX');
      expect(controller.selections, <Selection>[_caret(1, 3), _caret(2, 3)]);
    });
  });
}
