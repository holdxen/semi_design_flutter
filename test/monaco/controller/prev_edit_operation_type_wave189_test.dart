// wave189 G7 tail (b)+(c): when `cursor.ts:386` records the prev operation
// type for an edit that changes no text, and the `executeCommand` /
// `executeCommands` / `cut` producers that record `EditOperationType.Other`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:354-396` —
//     `_executeEditOperation`: `:355-357` returns for a `null` result,
//     `:361` pushes Before, `:365` runs `CommandExecutor.executeCommands`,
//     `:366-387` records `_prevEditOperationType = opResult.type` **inside
//     `if (result)`** and `:389` pushes After outside it.
//   * `src/vs/editor/common/cursor/cursor.ts:787-796` — `result` is null
//     exactly when the batch produced no edit operation (empty `commands`,
//     every operation a no-op at `:918-921`, or the loser-cursor guard).
//     A caret-only *move* therefore leaves the field alone.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:130-134` /
//     `:143-147` — the skip-over producers (`AutoClosingOvertypeOperation`,
//     `AutoClosingOvertypeWithInterceptorsOperation`) build a real
//     `ReplaceCommand` over the doubled close token and return type
//     `TypingOther` (`:132`, `:145`), so upstream *does* record the type
//     even though the document ends up unchanged. The port drops the
//     platform's copy instead, which is what made its text identical.
//   * `src/vs/editor/common/cursor/cursor.ts:617-622` +
//     `cursorDeleteOperations.ts:291-293` — `Cursor.cut` runs
//     `DeleteOperations.cut`, whose result is `EditOperationType.Other` with
//     `Before: true` / `After: true`.
//   * `src/vs/editor/common/cursor/cursor.ts:624-646` —
//     `Cursor.executeCommand` (`:630`) and `Cursor.executeCommands`
//     (`:641`) wrap their batch in
//     `new EditOperationResult(EditOperationType.Other, …, {false, false})`.
//   * `src/vs/editor/contrib/linesOperations/browser/linesOperations.ts:73`
//     — `editor.executeCommands(this.id, commands)` is the route every
//     lines-operation action takes.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus,
) async {
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(WidgetTester tester, String text, {required int caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('G7 (b): a caret-only edit records the type upstream records', () {
    testWidgets(
      'a skip-over records TypingOther (cursor.ts:386 + '
      'cursorTypeEditOperations.ts:132/:145)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
          languageId: 'dart',
          options: MonacoEditorOptions(
            detectIndentation: false,
            // `isAutoClosingOvertype` accepts any single close token in the
            // `'always'` mode (`cursorTypeEditOperations.ts:1048-1080`), so
            // the skip-over below does not depend on the tracked
            // auto-closed ranges surviving the two inserts before it.
            autoClosingOvertype: MonacoAutoClosingOvertype.always,
          ),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        await _pumpEditor(tester, controller, focus);

        // `(` auto-closes: `Before: true`, `After: false`
        // (`cursorTypeEditOperations.ts:176-177`).
        _input(tester, '(', caret: 1);
        await tester.pump();
        expect(controller.value, '()');
        // `a` merges into the open typing element and records `TypingOther`.
        _input(tester, '(a)', caret: 2);
        await tester.pump();
        expect(controller.value, '(a)');
        // First space after `TypingOther` is `TypingFirstSpace`
        // (`cursorTypeEditOperations.ts:1015-1020`) and splits the element
        // (`:1031-1033`), exactly like `cursor.test.ts:6128-6156`.
        _input(tester, '(a )', caret: 3);
        await tester.pump();
        expect(controller.value, '(a )');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingFirstSpace,
        );

        // The caret sits in front of the existing `)`, so the platform's `)`
        // is a skip-over: the port drops the platform's copy and applies no
        // text change at all.
        _input(tester, '(a ))', caret: 4);
        await tester.pump();
        expect(controller.value, '(a )');
        expect(controller.primarySelection, caret(1, 5));

        // Upstream's `AutoClosingOvertypeOperation` returned a real
        // `ReplaceCommand` (`cursorTypeEditOperations.ts:130`) with type
        // `TypingOther` (`:132`), so `cursor.ts:386` records it inside
        // `if (result)` even though the document did not change.
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
          reason: 'a caret-only skip-over is still an executed edit '
              'operation upstream (cursor.ts:365-386), so the type it '
              'declares is recorded',
        );

        // Observable consequence: with `TypingOther` the space below is a
        // `TypingFirstSpace` (`getTypingOperation`, :1015-1020) and
        // `normalizeOperationType('TypingOther') !== 'space'`
        // (`:1031-1033`) splits the element. A stale `TypingFirstSpace`
        // would instead hit the `previous === TypingFirstSpace → false`
        // branch of `:1027` and merge.
        _input(tester, '(a ) ', caret: 5);
        await tester.pump();
        expect(controller.value, '(a ) ');

        controller.undo();
        expect(
          controller.value,
          '(a )',
          reason: 'the space after the skip-over is its own undo step '
              'upstream: shouldPushStackElementBetween(TypingOther, '
              'TypingFirstSpace) is true '
              '(cursorTypeEditOperations.ts:1031-1033)',
        );
        controller.undo();
        expect(controller.value, '(a)');
        controller.undo();
        expect(controller.value, '');
      },
    );
  });

  group('G7 (c): non-paste producers record Other', () {
    test('cut records Other (cursor.ts:617-622 → cursorDeleteOperations.ts'
        ':291-293)', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'Xabcdef',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      controller.setSelections(<Selection>[Selection(1, 1, 1, 8)]);
      expect(
        controller.executeCommand('editor.action.clipboardCutAction'),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.value, '');

      // `Cursor.cut` (`cursor.ts:617-622`) runs `DeleteOperations.cut`,
      // which returns `EditOperationType.Other` (`cursorDeleteOperations
      // .ts:291-293`); `cursor.ts:386` records it for the batch.
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
        reason: 'cut is the `EditOperationType.Other` producer of '
            'cursorDeleteOperations.ts:291-293, recorded at cursor.ts:386',
      );
    });

    test('an editor.executeCommands-family action records Other '
        '(cursor.ts:637-646)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'Xab\ncd',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      controller.setSelections(<Selection>[caret(1, 4)]);
      expect(controller.executeCommand('editor.action.joinLines'), isTrue);
      expect(controller.value, 'Xab cd');

      // `editor.executeCommands(id, commands)` (`linesOperations.ts:73`) is
      // `Cursor.executeCommands` (`cursor.ts:637-646`), which builds
      // `new EditOperationResult(EditOperationType.Other, commands, {false,
      // false})`; `cursor.ts:386` records `Other` for it.
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
        reason: 'an editor.executeCommands-family action records Other at '
            'cursor.ts:641 + :386',
      );
    });
  });
}
