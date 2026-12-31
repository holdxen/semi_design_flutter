// Upstream-derived undo-grouping tests for the push flags the input bridge
// hands to `applyTextInput` for a composition commit and for the typing
// interceptors the bridge pre-adjusts the text for (wave184 G1/G2/G3).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:354-395`
//     (`_executeEditOperation`) — `:355-357` returns early for a `null`
//     result (no push at all), `:361` pushes the element *before* the command
//     batch, `:389` pushes *after* it and sits outside `if (result)`.
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:75-163` —
//     `compositionEndWithInterceptors` is the commit's producer chain:
//     `CompositionSurroundSelectionCommand` `:147-148`,
//     `AutoClosingOvertypeWithInterceptorsOperation`
//     (`cursorTypeEditOperations.ts:145-147`),
//     `AutoClosingOpenCharTypeOperation` (`chIsAlreadyTyped: true`)
//     `:152-154`, and the final `CompositionEndOvertypeOperation` fallback
//     `:159-162` that returns `null` in insert mode
//     (`cursorTypeEditOperations.ts:415-419`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts` — the flags of
//     those producers: `:176-177` auto-closing open char (`true`/`false`),
//     `:445-446` `SurroundSelectionOperation` (`true`/`true`), `:809-810`
//     `CompositionOperation` (preedit, `shouldPushStackElementBetween` /
//     `false`), `:422-423` `CompositionEndOvertypeOperation` (`true`/`false`).
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:5937-6273` — the
//     upstream `Undo stops` suite: grouping is asserted by counting how many
//     `Undo` calls restore the document.
//
// The fixtures mirror `text_input_bridge_composition_test.dart` (same
// `_input` platform helper, `dart` language for the auto-closing pairs).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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

/// Sends a platform value the way the IME does: [composing] set while the
/// preedit is active, cleared on the committing value.
void _input(
  WidgetTester tester,
  String text, {
  int? caret,
  TextRange? composing,
}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: composing ?? TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller({String text = '', String languageId = 'dart'}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: MonacoEditorOptions(detectIndentation: false),
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group(
    'plain composition commit — compositionEndWithInterceptors returns null '
    '(cursorTypeOperations.ts:159-162, cursor.ts:355-357)',
    () {
      testWidgets(
        'the commit pushes nothing, so it and the keystroke after it undo '
        'with the typing that preceded them',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller();
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          // Ordinary typing opens one undo element.
          _input(tester, 'ab', caret: 2);
          await tester.pump();
          expect(controller.value, 'ab');

          // Preedit `x` is staged in the input layer, the model is untouched.
          _input(
            tester,
            'abx',
            caret: 3,
            composing: const TextRange(start: 2, end: 3),
          );
          await tester.pump();
          expect(controller.value, 'ab');

          // Commit: no interceptor matches, so upstream's producer chain ends
          // in `CompositionEndOvertypeOperation.getEdits` → `null`
          // (`cursorTypeEditOperations.ts:415-419`) and
          // `_executeEditOperation(null)` pushes nothing (`cursor.ts:355-357`).
          _input(tester, 'abx', caret: 3);
          await tester.pump();
          expect(controller.value, 'abx');

          // The next keystroke joins the same element
          // (`SimpleCharacterTypeOperation` `:838-839`: the previous operation
          // is `TypingOther`, so `shouldPushStackElementBetween` is false).
          _input(tester, 'abxy', caret: 4);
          await tester.pump();
          expect(controller.value, 'abxy');

          controller.undo();
          expect(
            controller.value,
            '',
            reason:
                'a plain commit must not close the group '
                '(`shouldPushStackElementAfter: false`, `cursor.ts:389`), so '
                'typing, commit and keystroke are one undo step',
          );
        },
      );
    },
  );

  group(
    'composition surround — CompositionSurroundSelectionCommand '
    '(cursorTypeOperations.ts:147-148: Before true, After false)',
    () {
      testWidgets(
        'the commit splits from the typing before it and leaves its element '
        'open for the keystroke after it',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller(text: 'ab');
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          // Ordinary typing opens one undo element.
          _input(tester, 'abc', caret: 3);
          await tester.pump();
          expect(controller.value, 'abc');

          // Select the whole line, then commit `(` over it: the platform
          // replaces the selection with the committed character.
          controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
          _input(
            tester,
            '(abc)',
            caret: 1,
            composing: const TextRange(start: 0, end: 1),
          );
          await tester.pump();
          expect(controller.value, 'abc');
          _input(tester, '(abc)', caret: 1);
          await tester.pump();
          expect(controller.value, '(abc)');

          // The keystroke after the commit replaces the surrounded selection
          // the surround left behind.
          _input(tester, '(x)', caret: 2);
          await tester.pump();
          expect(controller.value, '(x)');

          controller.undo();
          expect(
            controller.value,
            'abc',
            reason:
                '`shouldPushStackElementBefore: true` (`cursor.ts:361`) split '
                'the surround from the typing, and `shouldPushStackElementAfter:'
                ' false` (`cursor.ts:389`) left the surround element open, so '
                'the keystroke undoes with it',
          );
          controller.undo();
          expect(controller.value, 'ab');
        },
      );
    },
  );

  group(
    'composition auto-close commit — AutoClosingOpenCharTypeOperation '
    '(cursorTypeEditOperations.ts:176-177: Before true, After false)',
    () {
      testWidgets(
        'the commit opens its own element and the keystroke after it joins '
        'that element',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller();
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          _input(tester, 'ab', caret: 2);
          await tester.pump();
          expect(controller.value, 'ab');

          // Preedit `(` staged, model untouched.
          _input(
            tester,
            'ab(',
            caret: 3,
            composing: const TextRange(start: 2, end: 3),
          );
          await tester.pump();
          expect(controller.value, 'ab');

          // Commit: `compositionEndWithInterceptors` runs
          // `AutoClosingOpenCharTypeOperation` with `chIsAlreadyTyped: true`
          // (`cursorTypeOperations.ts:152-154`), which returns
          // `shouldPushStackElementBefore: true,
          // shouldPushStackElementAfter: false` (`:176-177`).
          _input(tester, 'ab(', caret: 3);
          await tester.pump();
          expect(controller.value, 'ab()');

          // The caret sits between the auto-closed pair, so the keystroke
          // lands there.
          _input(tester, 'ab(y)', caret: 4);
          await tester.pump();
          expect(controller.value, 'ab(y)');

          controller.undo();
          expect(
            controller.value,
            'ab',
            reason:
                'the auto-closing commit closed the typing element before it '
                '(`cursor.ts:361`) and left its own element open '
                '(`cursor.ts:389`), so the keystroke that follows undoes with '
                'the pair',
          );
          controller.undo();
          expect(controller.value, '');
        },
      );
    },
  );

  group(
    'typing auto-close — AutoClosingOpenCharTypeOperation '
    '(cursorTypeEditOperations.ts:176-177: Before true, After false)',
    () {
      testWidgets(
        'typing an opening pair after ordinary typing opens its own undo '
        'element',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller();
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          _input(tester, 'ab', caret: 2);
          await tester.pump();
          expect(controller.value, 'ab');

          // The bridge pre-adjusts `(` into `()` before `applyTextInput`, so
          // the flags have to travel with the adjustment.
          _input(tester, 'ab(', caret: 3);
          await tester.pump();
          expect(controller.value, 'ab()');

          controller.undo();
          expect(
            controller.value,
            'ab',
            reason:
                '`shouldPushStackElementBefore: true` (`cursor.ts:361`) must '
                'close the typing element before the auto-closed pair, so the '
                'pair undoes on its own',
          );
          controller.undo();
          expect(controller.value, '');
        },
      );
    },
  );

  group(
    'typing surround — SurroundSelectionOperation '
    '(cursorTypeEditOperations.ts:445-446: Before true, After true)',
    () {
      testWidgets(
        'the surround is its own undo step in both directions',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller(text: 'ab');
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
          _input(tester, '(ab)', caret: 1);
          await tester.pump();
          expect(controller.value, '(ab)');

          // The surround leaves the inner text selected
          // (`SurroundSelectionCommand.computeCursorState`), so this keystroke
          // replaces it.
          _input(tester, '(x)', caret: 2);
          await tester.pump();
          expect(controller.value, '(x)');

          controller.undo();
          expect(
            controller.value,
            '(ab)',
            reason:
                '`shouldPushStackElementAfter: true` (`cursor.ts:389`) closes '
                'the surround element, so the following keystroke is a '
                'separate undo step',
          );
          controller.undo();
          expect(controller.value, 'ab');
        },
      );
    },
  );

  group(
    'composition skip-over — AutoClosingOvertypeWithInterceptorsOperation '
    '(cursorTypeEditOperations.ts:145-147: Before true, After false)',
    () {
      testWidgets(
        'the caret-only commit still splits the element open before it',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller();
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          await _pumpEditor(tester, controller, focus);

          // Auto-close `(` so the editor records an auto-closed `)` with the
          // caret directly before it (`noteAutoClosedPair`).
          _input(tester, '(', caret: 1);
          await tester.pump();
          expect(controller.value, '()');

          // Preedit `)` is staged, model untouched.
          _input(
            tester,
            '())',
            caret: 2,
            composing: const TextRange(start: 1, end: 2),
          );
          await tester.pump();
          expect(controller.value, '()');

          // Commit: the closing token is doubled, the port drops the platform's
          // copy — upstream deletes it
          // (`AutoClosingOvertypeWithInterceptorsOperation`,
          // `cursorTypeEditOperations.ts:139-152`). The text does not change,
          // but the producer's `shouldPushStackElementBefore: true` still runs
          // (`cursor.ts:361`).
          _input(tester, '())', caret: 2);
          await tester.pump();
          expect(controller.value, '()');

          _input(tester, '()y', caret: 3);
          await tester.pump();
          expect(controller.value, '()y');

          controller.undo();
          expect(
            controller.value,
            '()',
            reason:
                'the skip-over commit closed the element the auto-closed pair '
                'opened, so the keystroke after it undoes alone',
          );
          controller.undo();
          expect(controller.value, '');
        },
      );
    },
  );
}
