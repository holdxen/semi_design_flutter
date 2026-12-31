// Multi-character keyboard text must be split per grapheme cluster before the
// typing interceptor chain runs — the port's counterpart of `Cursor.type`'s
// keyboard loop.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:564-588` — for
//     `source === 'keyboard'` (`:567`) `Cursor.type` walks `text` with
//     `strings.nextCharLength(text, offset)` (`:571`) and runs
//     `TypeOperations.typeWithInterceptors(...)` ONCE PER CHARACTER inside
//     the loop (`:575`); every other source runs `typeWithoutInterceptors`
//     with the whole string (`:584`).
//   * `src/vs/base/common/strings.ts:644-647` — `nextCharLength` is a
//     `GraphemeIterator.nextGraphemeLength` (`:601-616`): the split is by
//     Unicode grapheme cluster, so surrogate pairs, combining marks and
//     emoji sequences stay one interceptor run, and GB3 keeps `CR LF` one
//     cluster too (`breakBetweenGraphemeBreakType`, `:1033-1036`, "Do not
//     break between a CR and LF").
//   * The port's keyboard entry on the platform seam is
//     `EditorInputBridge.updateEditingValue` → `controller.applyTextInput`
//     with `captureOvertyping: !wasComposing && !composingNow`
//     (`text_input_bridge.dart:442`), the flag whose doc comment already
//     equates it with `source === 'keyboard'`. The bridge therefore performs
//     the per-grapheme walk (`nextCharLength` from
//     `lib/src/monaco/textbuffer/strings.dart:46`, the port of the same
//     helper) and delivers one platform edit per cluster, so each cluster
//     flows through the bridge's auto-closing/surround/overtype interceptors
//     and `applyTextInput`'s Enter/auto-indent/electric chain exactly like a
//     separate keystroke.
//   * Non-keyboard text (`captureOvertyping: false`, `cursor.ts:580-585`)
//     keeps the whole-text insert, and so does a cluster count below two.
//
// Every multi-character expectation below is the composition of the two (or
// three) single-keystroke deliveries captured from the pre-change single-char
// paths, which this wave does not touch.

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

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller({String text = ''}) =>
    MonacoEditorController(
      text: text,
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );

void main() {
  group('keyboard multi-character text splits per grapheme cluster', () {
    testWidgets("'{\\n' typed as one keyboard edit auto-closes '{' first "
        "and runs Enter for the newline", (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      // One platform edit carrying both characters: upstream splits it into
      // `typeWithInterceptors('{')` (auto-closing → `'{}'`, caret between)
      // and `typeWithInterceptors('\n')` (Enter at (1,2)). The expectation
      // is the composition of the two single-keystroke deliveries captured
      // from the unchanged single-char paths (the `_enter` body's own text
      // for a `'{}'` line at (1,2) — identical on the action and text
      // routes); a whole-text insert would produce `'{\n'`.
      _input(tester, '{\n', caret: 2);
      await tester.pump();
      expect(controller.value, '{\n    \n}');
      expect(controller.primarySelection, caret(2, 5));

      // The two runs are two upstream operations: Enter's `Before: true`
      // (`cursorTypeEditOperations.ts:582-583`) closes the auto-closing's
      // open element (`cursor.ts:361`), so the first undo removes only the
      // Enter and the second removes the auto-closed pair.
      controller.undo();
      expect(controller.value, '{}');
      controller.undo();
      expect(controller.value, '');
    });

    testWidgets("'{😀\\n' keeps the surrogate pair one cluster and still "
        "runs Enter for the newline", (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      // Three keystrokes composed: `'{'` → auto-close `'{}'`, `'😀'` (one
      // `nextCharLength` cluster, two UTF-16 units) → `'{😀}'`, `'\n'` →
      // Enter at (1,4) → `'{😀\n}'`. Splitting the pair into lone
      // surrogates or inserting the run whole would not produce this value.
      _input(tester, '{😀\n', caret: 4);
      await tester.pump();
      expect(controller.value, '{😀\n}');
      expect(controller.primarySelection, caret(2, 1));
    });

    testWidgets("'\\r\\n' is ONE grapheme cluster (GB3), so it stays a "
        "single interceptor run and a plain insert", (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      // `strings.nextCharLength('\r\n', 0) == 2` (`strings.ts:1033-1036`:
      // GB3 does not break CR|LF), so upstream runs the chain ONCE with
      // `ch === '\r\n'` — which is not `'\n'`, matches no interceptor and
      // falls to `SimpleCharacterTypeOperation`: a plain insert. A
      // code-unit split would run Enter for the LF and add the indent.
      // The piece tree reads the stored CRLF as the document's LF EOL on
      // `getValue` (`piece_tree_base.dart:445-451`), like the lone-`'\r'`
      // pin in `enter_as_text_input_test.dart`.
      _input(tester, '\r\n', caret: 2);
      await tester.pump();
      expect(controller.value, '\n');
      expect(controller.primarySelection, caret(2, 1));
    });

    testWidgets('ordinary multi-character text without an interceptor is '
        'unchanged', (WidgetTester tester) async {
      final MonacoEditorController controller = _controller(text: 'if (x) {');
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[caret(1, 9)]);
      await _pumpEditor(tester, controller, focus);

      _input(tester, 'if (x) {xy', caret: 10);
      await tester.pump();
      expect(controller.value, 'if (x) {xy');
      expect(controller.primarySelection, caret(1, 11));
    });

    test('a non-keyboard multi-character insert keeps the whole-text insert',
        () {
      // `cursor.ts:580-585`: only `source === 'keyboard'` splits; every
      // programmatic caller passes `captureOvertyping: false`.
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.applyTextInput(
        '{\n',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
        captureOvertyping: false,
      );
      expect(controller.value, '{\n');
      expect(controller.primarySelection, caret(2, 1));
    });
  });
}
