// Bridge-delivered auto-closing-pair delete: the platform backspace seam in
// `EditorInputBridge._autoClose` (`newCaret < oldStart && oldStart == oldEnd`)
// must carry upstream's *unconditional* Before push and the `DeletingLeft`
// operation type that travels with it.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursorDeleteOperations.ts:151-164` —
//     `_runAutoClosingPairDelete` returns `[true, commands]` at `:163`; the
//     flag's value there is `true`, not the conditional
//     `prev !== DeletingLeft` of `:172`.
//   * `src/vs/editor/common/cursor/cursorDeleteOperations.ts:166-169` —
//     `deleteLeft` returns that pair *before* it ever consults `prev`, so a
//     pair delete pushes before its batch whatever the previous operation
//     type or the open group is.
//   * `src/vs/editor/browser/coreCommands.ts:2063-2068` — `DeleteLeft` runs
//     `if (shouldPushStackElementBefore) editor.pushUndoStop()`, then the
//     batch, then `viewModel.setPrevEditOperationType(
//     EditOperationType.DeletingLeft)` — unconditionally, pair path or not.
//   * The controller-side pair branch was closed by wave188 (report §3(b));
//     this file pins the input-bridge seam, whose record still carried
//     `stackPush: null` (wave188 report §6, item 1) and no operation type
//     (wave189 report §6, item 1).
//
// The fixture mirrors `text_input_bridge_undo_flags_test.dart` (same `_input`
// platform helper, `dart` language for the auto-closing pairs).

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

/// Sends a platform value the way the IME does: the whole new document with
/// the caret at [caret].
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

/// The `(())` fixture with `autoClosingDelete: 'always'`, pumped and focused,
/// caret parked between the inner pair.
Future<MonacoEditorController> _pairDeleteFixture(
  WidgetTester tester,
) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '(())',
    languageId: 'dart',
    options: MonacoEditorOptions(
      detectIndentation: false,
      // `isAutoClosingPairDelete` with `autoClosingDelete: 'always'`
      // (`cursorDeleteOperations.ts:75-137`) accepts a pair the user typed
      // themselves; the port mirrors that in `canDeleteAutoClosingPair`.
      extraOptions: const <String, Object?>{'autoClosingDelete': 'always'},
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await _pumpEditor(tester, controller, focus);
  controller.setSelections(<Selection>[caret(1, 3)]);
  return controller;
}

/// One genuine bridge pair delete: a backspace removes a single character
/// (the `(` at offset 1), so the platform reports `())` with the caret at 1;
/// the bridge's `newCaret < oldStart` branch recognises the pair and removes
/// both characters (`(())` -> `()`).
Future<void> _backspacePair(WidgetTester tester) async {
  _input(tester, '())', caret: 1);
  await tester.pump();
}

void main() {
  group(
    'bridge pair delete — `_runAutoClosingPairDelete` returns `[true, …]` '
    '(cursorDeleteOperations.ts:151-164, :167-169)',
    () {
      testWidgets(
        'consecutive bridge-delivered pair deletes are separate undo steps',
        (WidgetTester tester) async {
          final MonacoEditorController controller =
              await _pairDeleteFixture(tester);

          await _backspacePair(tester);
          expect(controller.value, '()');
          expect(controller.primarySelection, caret(1, 2));

          // Second bridge pair delete: the backspace reports `)`, the pair
          // branch removes both characters (`()` -> ``).
          _input(tester, ')', caret: 0);
          await tester.pump();
          expect(controller.value, '');
          expect(controller.primarySelection, caret(1, 1));

          controller.undo();
          expect(
            controller.value,
            '()',
            reason: 'consecutive pair deletes are separate undo steps '
                'upstream: `_runAutoClosingPairDelete` returns `true` at '
                'cursorDeleteOperations.ts:163 and `deleteLeft` returns it '
                'before the `prev !== DeletingLeft` consult of :172, so the '
                'bridge seam must push before its batch unconditionally',
          );
          controller.undo();
          expect(controller.value, '(())');
        },
      );

      testWidgets(
        'a bridge-delivered pair delete records DeletingLeft '
        '(coreCommands.ts:2063-2068)',
        (WidgetTester tester) async {
          final MonacoEditorController controller =
              await _pairDeleteFixture(tester);

          await _backspacePair(tester);
          expect(controller.value, '()');

          // `coreCommands.ts:2068` records `DeletingLeft` right after the
          // batch — the pair path is a batch like any other, so the bridge's
          // `EditOperationResult` has to carry the type with the push.
          expect(
            controller.getPrevEditOperationType(),
            EditOperationType.deletingLeft,
            reason: 'a bridge-delivered pair delete records DeletingLeft: '
                'DeleteLeft runs editor.executeCommands and then '
                'setPrevEditOperationType(DeletingLeft) unconditionally '
                '(coreCommands.ts:2063-2068)',
          );
        },
      );
    },
  );
}
