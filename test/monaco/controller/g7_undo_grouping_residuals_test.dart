// G7 tail: three undo-grouping residuals on the delete/typing paths that the
// wave187 `prevEditOperationType` port documented but did not close
// (wave187 report §6, items 1-3).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursorDeleteOperations.ts`
//       - `deleteLeft` `:166-190`: the pair-delete early return
//         `:167-169` → `_runAutoClosingPairDelete` `:151-164` returns
//         `[true, commands]` at `:163` (unconditional Before push);
//         otherwise `shouldPushStackElementBefore = (prev !==
//         DeletingLeft)` `:172` and the cross-line force
//         `deleteRange.startLineNumber !== deleteRange.endLineNumber` →
//         `true` `:183-185`.
//       - `deleteRight` `:20-41`: `prev !== DeletingRight` `:22` and the
//         same cross-line force `:34-36`.
//   * `src/vs/editor/browser/coreCommands.ts:2063-2068` / `:2087-2092` —
//     the command path pushes before the batch and sets
//     `DeletingLeft`/`DeletingRight` after it.
//   * `src/vs/editor/common/cursor/cursorCommon.ts:34-41` — the enum incl.
//     `TypingFirstSpace = 5`, `TypingConsecutiveSpace = 6`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts`
//       - `getTypingOperation` `:1011-1020`: a typed `' '` is
//         `TypingConsecutiveSpace` after `TypingFirstSpace`/
//         `TypingConsecutiveSpace`, `TypingFirstSpace` otherwise;
//       - `shouldPushStackElementBetween` `:1022-1034`: the
//         `previousTypingOperation === TypingFirstSpace` branch `:1027`
//         returns `false` (`abc |d` has no undo stop);
//       - consumers `:133` (`AutoClosingOvertypeOperation`), `:567`
//         (`SimpleCharacterTypeOperation`), `:809` (`CompositionOperation`),
//         `:838` (`TypeWithoutInterceptorsOperation`).
//   * `src/vs/editor/test/browser/controller/cursor.test.ts` — the
//     `Undo stops` suite: `inserts undo stop when typing space`
//     `:6128-6156`, `there is a single undo stop for consecutive
//     whitespaces` `:6207-6239`, `there is no undo stop after a single
//     whitespace` `:6241-6273` pin the space-grouping truth table used
//     below. (The cross-line/pair cases have no dedicated upstream test;
//     they are pinned from the flag table above.)

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// Types [ch] at the primary caret exactly like the input bridge does: the
/// whole text with the character inserted at the collapsed selection
/// (same helper shape as `edit_stack_push_flags_test.dart`).
void _type(MonacoEditorController controller, String ch) {
  final Selection selection = controller.primarySelection;
  final int start = controller.model.getOffsetAt(
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = controller.model.getOffsetAt(
    selection.endLineNumber,
    selection.endColumn,
  );
  final String text = controller.value;
  final String newText = text.substring(0, start) + ch + text.substring(end);
  final int caretOffset = start + ch.length;
  controller.applyTextInput(
    newText,
    selectionAnchorOffset: caretOffset,
    selectionExtentOffset: caretOffset,
  );
}

void main() {
  group(
    'G7 tail (a): cross-line delete force '
    '(cursorDeleteOperations.ts:172 + :183-185, :22 + :34-36)',
    () {
      test(
        'a line-start deleteLeft splits from the same-line delete run',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'x\ny\nz',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(3, 1)]);

          // Cross-line already, but `prev` is `Other`, so the gated
          // `prev !== DeletingLeft` push fires either way (no-op on a fresh
          // stack) and the run's element opens here.
          controller.executeCommand('deleteLeft');
          expect(controller.value, 'x\nyz');

          // Same-line delete with `prev == DeletingLeft`: merged upstream
          // (`cursorDeleteOperations.ts:172` → false) and in the port.
          controller.executeCommand('deleteLeft');
          expect(controller.value, 'x\nz');

          // The caret sits at the line start again: the range spans lines,
          // so upstream forces `shouldPushStackElementBefore = true` even
          // though `prev === DeletingLeft` (`:183-185`).
          controller.executeCommand('deleteLeft');
          expect(controller.value, 'xz');

          controller.undo();
          expect(
            controller.value,
            'x\nz',
            reason: 'the cross-line deleteLeft must be its own undo step: '
                'the force at cursorDeleteOperations.ts:183-185 pushes even '
                'when prev === DeletingLeft',
          );
          controller.undo();
          expect(controller.value, 'x\ny\nz');
        },
      );

      test(
        'a line-end deleteRight splits from the same-line delete run',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'x\ny\nz',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(1, 1)]);

          // Same-line delete with `prev == Other`: the gated push opens the
          // run's element.
          controller.executeCommand('deleteRight');
          expect(controller.value, '\ny\nz');

          // The range spans the line break, so the force at `:34-36` pushes
          // even though `prev === DeletingRight`.
          controller.executeCommand('deleteRight');
          expect(controller.value, 'y\nz');

          controller.undo();
          expect(
            controller.value,
            '\ny\nz',
            reason: 'the cross-line deleteRight must be its own undo step: '
                'cursorDeleteOperations.ts:34-36 forces the push regardless '
                'of prev === DeletingRight',
          );
          controller.undo();
          expect(controller.value, 'x\ny\nz');
        },
      );

      test(
        'a line-spanning selection delete splits from the delete run',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'ab\ncd',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(2, 3)]);

          // Same-line delete with `prev == DeletingLeft` after this: the run
          // element opens.
          controller.executeCommand('deleteLeft');
          expect(controller.value, 'ab\nc');

          // A non-empty selection spanning both lines: upstream returns the
          // selection as the delete range (`getDeleteLeftRange`, `:194-196`)
          // and the cross-line force applies to it (`:183-185`).
          controller.setSelections(<Selection>[Selection(1, 1, 2, 2)]);
          controller.executeCommand('deleteLeft');
          expect(controller.value, '');

          controller.undo();
          expect(
            controller.value,
            'ab\nc',
            reason: 'a line-spanning selection delete must be its own undo '
                'step (cursorDeleteOperations.ts:183-185)',
          );
          controller.undo();
          expect(controller.value, 'ab\ncd');
        },
      );
    },
  );

  group(
    'G7 tail (b): pair-delete unconditional push '
    '(cursorDeleteOperations.ts:163)',
    () {
      test(
        'consecutive auto-closing-pair deletes are separate undo steps',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: '(())',
            languageId: 'dart',
            options: MonacoEditorOptions(
              detectIndentation: false,
              // Upstream `isAutoClosingPairDelete` with `autoClosingDelete:
              // 'always'` (`cursorDeleteOperations.ts:75-137`) accepts a
              // pair the user typed themselves; the port mirrors that in
              // `canDeleteAutoClosingPair`.
              extraOptions: const <String, Object?>{'autoClosingDelete': 'always'},
            ),
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(1, 3)]);

          // Pair delete: `_runAutoClosingPairDelete` returns `true`
          // unconditionally (`cursorDeleteOperations.ts:163`), so this is
          // its own undo step even on a fresh stack.
          controller.executeCommand('deleteLeft');
          expect(controller.value, '()');
          expect(controller.primarySelection, caret(1, 2));
          expect(
            controller.getPrevEditOperationType(),
            EditOperationType.deletingLeft,
          );

          // The second pair delete must split again: upstream ignores
          // `prev === DeletingLeft` on the pair path (`:167-169` returns
          // before the `prev` consult at `:172`).
          controller.executeCommand('deleteLeft');
          expect(controller.value, '');
          expect(controller.primarySelection, caret(1, 1));

          controller.undo();
          expect(
            controller.value,
            '()',
            reason: 'consecutive pair deletes are separate undo steps '
                'upstream: _runAutoClosingPairDelete pushes unconditionally '
                '(cursorDeleteOperations.ts:163)',
          );
          controller.undo();
          expect(controller.value, '(())');
        },
      );
    },
  );

  group(
    'G7 tail (c): TypingFirstSpace grouping '
    '(cursorTypeEditOperations.ts:1011-1034)',
    () {
      test(
        'inserts undo stop when typing space (cursor.test.ts:6128-6156)',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'A  line',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(1, 3)]);

          for (final String ch in 'first'.split('')) {
            _type(controller, ch);
          }
          expect(controller.value, 'A first line');

          // First space after `TypingOther`: `normalizeOperationType`
          // differs (`'space'` vs `TypingOther`) → push (`:1031-1033`).
          _type(controller, ' ');
          expect(controller.value, 'A first  line');

          // `previousTypingOperation === TypingFirstSpace` → no push
          // (`:1027`), so `and` merges with the space.
          for (final String ch in 'and'.split('')) {
            _type(controller, ch);
          }
          expect(controller.value, 'A first and line');

          // Back to `TypingOther` after `and`: the next space pushes again.
          _type(controller, ' ');
          expect(controller.value, 'A first and  line');

          for (final String ch in 'interesting'.split('')) {
            _type(controller, ch);
          }
          expect(controller.value, 'A first and interesting line');
          expect(controller.primarySelection, caret(1, 24));

          controller.undo();
          expect(
            controller.value,
            'A first and line',
            reason: 'the second typed space starts its own undo element '
                '(cursor.test.ts:6145-6148)',
          );
          controller.undo();
          expect(
            controller.value,
            'A first line',
            reason: 'the first typed space splits `first` from ` and` '
                '(cursor.test.ts:6151-6154)',
          );
          controller.undo();
          expect(controller.value, 'A  line');
        },
      );

      test(
        'there is a single undo stop for consecutive whitespaces '
        '(cursor.test.ts:6207-6239)',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: '',
          );
          addTearDown(controller.dispose);

          for (final String ch in <String>['a', 'b', ' ', ' ', 'c', 'd']) {
            _type(controller, ch);
          }
          expect(controller.value, 'ab  cd');

          controller.undo();
          expect(
            controller.value,
            'ab  ',
            reason: 'after two spaces the next non-space pushes: '
                'normalizeOperationType(TypingConsecutiveSpace) is '
                "'space' != TypingOther (cursor.test.ts:6227-6231)",
          );
          controller.undo();
          expect(
            controller.value,
            'ab',
            reason: 'the first space pushed before itself, the second merged '
                'into it (cursorTypeEditOperations.ts:1027)',
          );
          controller.undo();
          expect(controller.value, '');
        },
      );

      test(
        'there is no undo stop after a single whitespace '
        '(cursor.test.ts:6241-6273)',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: '',
          );
          addTearDown(controller.dispose);

          for (final String ch in <String>['a', 'b', ' ', 'c', 'd']) {
            _type(controller, ch);
          }
          expect(controller.value, 'ab cd');

          controller.undo();
          expect(
            controller.value,
            'ab',
            reason: 'no undo stop between a single space and the text after '
                'it: previousTypingOperation === TypingFirstSpace returns '
                'false (cursorTypeEditOperations.ts:1027, cursor.test.ts:'
                '6263-6267)',
          );
          controller.undo();
          expect(controller.value, '');
        },
      );
    },
  );
}
