// A `'\n'` delivered as TEXT through the platform seam (`applyTextInput`)
// must run upstream's Enter path instead of inserting a literal newline.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:564-588` — `Cursor.type` runs
//     `TypeOperations.typeWithInterceptors(!!this._compositionState, ...)`
//     per character when `source === 'keyboard'` (`:567,578`) and
//     `typeWithoutInterceptors` otherwise (`:580-585`); `Cursor.paste`
//     (`:609-615`) never runs an interceptor. The port's keyboard-typing
//     signal on the text seam is `captureOvertyping` (its doc comment: the
//     flag exists because programmatic callers are *not* a keyboard `_type`).
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:165-168` —
//     `typeWithInterceptors` tries `EnterOperation.getEdits` FIRST; only an
//     `undefined` return lets AutoIndent / auto-closing / surround / electric
//     / `SimpleCharacterTypeOperation` see the character.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:573-587` —
//     `EnterOperation.getEdits` gates on `!isDoingComposition && ch === '\n'`
//     (`:576`) and returns `EditOperationResult(TypingOther, commands,
//     { shouldPushStackElementBefore: true, shouldPushStackElementAfter:
//     false })` (`:579-585`); `_enter` (`:589-666`) is the same routine the
//     port's `editor.action.insertNewline` action runs.
//   * The rest of the chain can never fire for `'\n'` while Enter did not:
//     `AutoIndentOperation` is `!isDoingComposition && _isAutoIndentType`
//     (`:31-32`), `AutoClosingOpenCharTypeOperation` is `!isDoingComposition`
//     (`:157`), `SurroundSelectionOperation` is `!isDoingComposition` and
//     needs a `surroundingPairs[ch]` (`:431-436`), and
//     `InterceptorElectricCharOperation` needs `config.electricChars[ch]`
//     (`:492-493`) — a newline is neither an electric char nor a surrounding
//     pair. With `isDoingComposition: true` Enter itself declines (`:576`),
//     so the composition `'\n'` falls through to
//     `SimpleCharacterTypeOperation` (`cursorTypeOperations.ts:197`) and
//     stays the plain insert the port produced before this wave.
//
// Every Enter case below pins the TEXT route against the ACTION route
// (`editor.action.insertNewline` → `_insertNewline`) — the two must produce
// the same document, the same selections and the same undo grouping.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// `    if (x) {` + caret at (1,13): the `EnterOperation._enter` oracle
/// fixture of `auto_indent_cursor_configuration_test.dart:90-99` (dart
/// language configuration, `tabSize: 4`, `insertSpaces: true`).
MonacoEditorController _oracleController({
  required MonacoAutoIndent autoIndent,
}) => MonacoEditorController(
  text: '    if (x) {',
  languageId: 'dart',
  options: MonacoEditorOptions(
    detectIndentation: false,
    tabSize: 4,
    insertSpaces: true,
    autoIndent: autoIndent,
  ),
);

/// The platform's naive view of "the user typed Enter at (1,13)": a raw
/// `'\n'` inserted at the caret, selection right behind it.
const String _oraclePlatformText = '    if (x) {\n';
const int _oraclePlatformCaret = 13;

/// Two collapsed carets at the end of their lines (the multi-cursor fixture).
List<Selection> _twoCaretFixture() => <Selection>[
  Selection(1, 9, 1, 9),
  Selection(2, 9, 2, 9),
];

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus,
) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void main() {
  group(
    'newline delivered as text runs the upstream Enter path '
    '(cursorTypeEditOperations.ts:573-587)',
    () {
      test(
        'single caret: the text route produces exactly what '
        '`editor.action.insertNewline` produces, for every autoIndent '
        'strategy',
        () {
          // `EnterOperation._enter` entry text per strategy
          // (`cursorTypeEditOperations.ts:590-628`), the oracle table of
          // `auto_indent_cursor_configuration_test.dart:93-99`.
          const Map<MonacoAutoIndent, String> expected =
              <MonacoAutoIndent, String>{
                MonacoAutoIndent.none: '    if (x) {\n',
                MonacoAutoIndent.keep: '    if (x) {\n    ',
                MonacoAutoIndent.brackets: '    if (x) {\n        ',
                MonacoAutoIndent.advanced: '    if (x) {\n        ',
                MonacoAutoIndent.full: '    if (x) {\n        ',
              };
          for (final MapEntry<MonacoAutoIndent, String> entry
              in expected.entries) {
            final MonacoEditorController viaAction = _oracleController(
              autoIndent: entry.key,
            );
            final MonacoEditorController viaText = _oracleController(
              autoIndent: entry.key,
            );
            addTearDown(viaAction.dispose);
            addTearDown(viaText.dispose);

            viaAction.setSelections(<Selection>[caret(1, 13)]);
            viaAction.executeCommand('editor.action.insertNewline');
            expect(
              viaAction.value,
              entry.value,
              reason: 'action-route oracle for ${entry.key}',
            );

            viaText.setSelections(<Selection>[caret(1, 13)]);
            viaText.applyTextInput(
              _oraclePlatformText,
              selectionAnchorOffset: _oraclePlatformCaret,
              selectionExtentOffset: _oraclePlatformCaret,
            );
            expect(
              viaText.value,
              entry.value,
              reason:
                  'a `\'\\n\'` typed as text must run `EnterOperation._enter` '
                  '(${entry.key}), not insert a literal newline',
            );
            expect(
              viaText.primarySelection,
              viaAction.primarySelection,
              reason:
                  'the caret follows the Enter edit (`_enter` caretBase), '
                  'not the platform\'s naive offset behind the raw newline',
            );
          }
        },
      );

      test(
        'Enter over a selection delivered as text replaces the selection '
        'like EnterOperation._enter',
        () {
          final MonacoEditorController viaAction = MonacoEditorController(
            text: '    abcdef',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          final MonacoEditorController viaText = MonacoEditorController(
            text: '    abcdef',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          addTearDown(viaAction.dispose);
          addTearDown(viaText.dispose);

          viaAction.setSelections(<Selection>[
            Selection(1, 5, 1, 8), // "abc"
          ]);
          viaAction.executeCommand('editor.action.insertNewline');

          // The platform replaces the selection with a raw `'\n'`:
          // `    abcdef` → `    \ndef`, caret behind the newline (offset 5).
          viaText.setSelections(<Selection>[
            Selection(1, 5, 1, 8),
          ]);
          viaText.applyTextInput(
            '    \ndef',
            selectionAnchorOffset: 5,
            selectionExtentOffset: 5,
          );

          expect(
            viaText.value,
            viaAction.value,
            reason:
                '`EnterOperation._enter(config, model, false, range)` takes '
                'the whole selection range (`cursorTypeEditOperations.ts:591`)',
          );
          expect(viaText.value, '    \n    def');
          expect(viaText.primarySelection, viaAction.primarySelection);
          expect(viaText.primarySelection, caret(2, 5));
        },
      );

      test(
        'multi-cursor: every cursor gets its own Enter edit, exactly like '
        'the action route',
        () {
          final MonacoEditorController viaAction = MonacoEditorController(
            text: 'if (a) {\nif (b) {',
            languageId: 'dart',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          final MonacoEditorController viaText = MonacoEditorController(
            text: 'if (a) {\nif (b) {',
            languageId: 'dart',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          addTearDown(viaAction.dispose);
          addTearDown(viaText.dispose);

          viaAction.setSelections(_twoCaretFixture());
          viaAction.executeCommand('editor.action.insertNewline');
          expect(viaAction.value, 'if (a) {\n    \nif (b) {\n    ');

          // The platform only mirrors the primary cursor: it inserts one raw
          // `'\n'` at (1,9) and reports the caret right behind it (offset 9).
          viaText.setSelections(_twoCaretFixture());
          viaText.applyTextInput(
            'if (a) {\n\nif (b) {',
            selectionAnchorOffset: 9,
            selectionExtentOffset: 9,
          );

          expect(
            viaText.value,
            'if (a) {\n    \nif (b) {\n    ',
            reason:
                'the Enter edit must be built per cursor '
                '(`EnterOperation.getEdits` maps `_enter` over every '
                'selection, `cursorTypeEditOperations.ts:577-581`)',
          );
          expect(viaText.selections, viaAction.selections);
          expect(viaText.selections, <Selection>[caret(2, 5), caret(4, 5)]);
        },
      );

      testWidgets(
        'the input bridge delivers the platform newline as text and the '
        'editor runs Enter (end-to-end, `updateEditingValue` → '
        '`applyTextInput`)',
        (WidgetTester tester) async {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'if (a) {',
            languageId: 'dart',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          final FocusNode focus = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focus.dispose);
          controller.setSelections(<Selection>[caret(1, 9)]);
          await _pumpEditor(tester, controller, focus);

          // What a platform keyboard does on Enter: one raw `'\n'` in the
          // text delta with the caret right behind it (`_autoClose` /
          // `_adjustOvertype` both decline a newline — the bridge passes the
          // value through, `text_input_bridge.dart:396-427`).
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'if (a) {\n',
              selection: TextSelection.collapsed(offset: 9),
            ),
          );
          await tester.pump();

          // Same oracle as the `receiveAction(TextInputAction.newline)`
          // regression in `text_input_bridge_composition_test.dart:290-318`
          // (`EnterOperation._enter` with the default `autoIndent:
          // advanced`).
          expect(controller.value, 'if (a) {\n    ');
          expect(controller.primarySelection, caret(2, 5));
        },
      );
    },
  );

  group(
    'Enter push flags on the text route '
    '(cursorTypeEditOperations.ts:582-583: Before true, After false)',
    () {
      test(
        'an Enter-as-text closes the typing element before it, so the '
        'preceding keystroke undoes alone — same as the action route',
        () {
          for (final bool viaText in <bool>[true, false]) {
            final MonacoEditorController controller = MonacoEditorController(
              text: 'ab',
            );
            addTearDown(controller.dispose);
            controller.setSelections(<Selection>[caret(1, 3)]);

            controller.applyTextInput(
              'abx',
              selectionAnchorOffset: 3,
              selectionExtentOffset: 3,
            );
            expect(controller.value, 'abx');

            if (viaText) {
              controller.applyTextInput(
                'abx\n',
                selectionAnchorOffset: 4,
                selectionExtentOffset: 4,
              );
            } else {
              controller.executeCommand('editor.action.insertNewline');
            }
            expect(controller.value, 'abx\n');

            controller.undo();
            expect(
              controller.value,
              'abx',
              reason:
                  '`EnterOperation` returns `shouldPushStackElementBefore: '
                  'true` (`cursorTypeEditOperations.ts:582`) → the Enter '
                  'edit is its own undo step (route: '
                  '${viaText ? 'text' : 'action'})',
            );
            controller.undo();
            expect(controller.value, 'ab');
          }
        },
      );

      test(
        'consecutive Enter-as-text presses are separate undo steps',
        () {
          for (final bool viaText in <bool>[true, false]) {
            final MonacoEditorController controller = MonacoEditorController(
              text: 'ab',
            );
            addTearDown(controller.dispose);
            controller.setSelections(<Selection>[caret(1, 3)]);

            if (viaText) {
              controller.applyTextInput(
                'ab\n',
                selectionAnchorOffset: 3,
                selectionExtentOffset: 3,
              );
              expect(controller.value, 'ab\n');
              controller.applyTextInput(
                'ab\n\n',
                selectionAnchorOffset: 4,
                selectionExtentOffset: 4,
              );
            } else {
              controller.executeCommand('editor.action.insertNewline');
              expect(controller.value, 'ab\n');
              controller.executeCommand('editor.action.insertNewline');
            }
            expect(controller.value, 'ab\n\n');

            controller.undo();
            expect(
              controller.value,
              'ab\n',
              reason:
                  'the second Enter pushes before itself and closes the '
                  'element the first one left open (route: '
                  '${viaText ? 'text' : 'action'})',
            );
            controller.undo();
            expect(controller.value, 'ab');
          }
        },
      );

      test(
        'typing after an Enter-as-text merges with it (After: false, '
        'cursorTypeEditOperations.ts:583)',
        () {
          for (final bool viaText in <bool>[true, false]) {
            final MonacoEditorController controller = MonacoEditorController(
              text: 'ab',
            );
            addTearDown(controller.dispose);
            controller.setSelections(<Selection>[caret(1, 3)]);

            if (viaText) {
              controller.applyTextInput(
                'ab\n',
                selectionAnchorOffset: 3,
                selectionExtentOffset: 3,
              );
            } else {
              controller.executeCommand('editor.action.insertNewline');
            }
            expect(controller.value, 'ab\n');

            controller.applyTextInput(
              'ab\nx',
              selectionAnchorOffset: 4,
              selectionExtentOffset: 4,
            );
            expect(controller.value, 'ab\nx');

            controller.undo();
            expect(
              controller.value,
              'ab',
              reason:
                  'Enter leaves its element open (`After: false`), so the '
                  'next keystroke merges into it (route: '
                  '${viaText ? 'text' : 'action'})',
            );
          }
        },
      );
    },
  );

  group(
    'isDoingComposition gate (cursorTypeEditOperations.ts:576)',
    () {
      test(
        'a composition newline stays the plain insert (preedit and commit)',
        () {
          for (final List<bool> flags in <List<bool>>[
            <bool>[true, false],
            <bool>[true, true],
          ]) {
            final MonacoEditorController controller = _oracleController(
              autoIndent: MonacoAutoIndent.full,
            );
            addTearDown(controller.dispose);
            controller.setSelections(<Selection>[caret(1, 13)]);

            controller.applyTextInput(
              _oraclePlatformText,
              selectionAnchorOffset: _oraclePlatformCaret,
              selectionExtentOffset: _oraclePlatformCaret,
              isDoingComposition: flags[0],
              isCompositionCommit: flags[1],
            );
            expect(
              controller.value,
              _oraclePlatformText,
              reason:
                  '`EnterOperation.getEdits` declines while a composition is '
                  'active (`!isDoingComposition && ch === \'\\n\'`, `:576`) '
                  'and `compositionEndWithInterceptors` has no Enter step '
                  '(`cursorTypeOperations.ts:75-163`) — flags '
                  '${flags[0]}/${flags[1]}',
            );
            // The caret sits right behind the raw newline the platform
            // inserted: offset 13 = (2,1), NOT the Enter caret (2,9).
            expect(controller.primarySelection, caret(2, 1));
          }
        },
      );
    },
  );

  group('regression: everything else on the text path is unchanged', () {
    test('an ordinary single character is still a plain insert', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 3)]);
      controller.applyTextInput(
        'abx',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(controller.value, 'abx');
      expect(controller.primarySelection, caret(1, 4));
    });

    test("'\\r' is a plain character, not Enter", () {
      final MonacoEditorController controller = _oracleController(
        autoIndent: MonacoAutoIndent.full,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 13)]);
      controller.applyTextInput(
        '    if (x) {\r',
        selectionAnchorOffset: 13,
        selectionExtentOffset: 13,
      );
      // Pre-wave186 behaviour, byte-for-byte: the character goes in as typed
      // (the piece tree reads a lone CR as the document's EOL on `getValue`,
      // `piece_tree_base.dart:445-451`) and no `EnterOperation._enter` runs —
      // that would have appended the shifted indent
      // (`'    if (x) {\n        '`).
      expect(controller.value, '    if (x) {\n');
      expect(controller.primarySelection, caret(2, 1));
    });

    // wave187 re-evaluation (unchanged expectation): the per-character
    // keyboard split of `cursor.ts:569-578` lives at the platform keyboard
    // entry — `EditorInputBridge.updateEditingValue` walks the run with
    // `nextCharLength` (`keyboard_multi_char_split_test.dart`) — while this
    // direct `applyTextInput` call is the programmatic seam and keeps the
    // whole-text insert. The split is grapheme-cluster-based upstream
    // (`strings.ts:644-647`, GB3 keeps `CR LF` one cluster at `:1033-1036`),
    // so even through the keyboard path `'\r\n'` stays ONE interceptor run
    // and a plain insert — wave186 §6.2's "`'\r\n'` would become `'\r'` then
    // Enter" is re-evaluated as incorrect and pinned by the new test.
    test('multi-character text is still a plain insert', () {
      final MonacoEditorController controller = _oracleController(
        autoIndent: MonacoAutoIndent.full,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 13)]);
      controller.applyTextInput(
        '    if (x) {xy',
        selectionAnchorOffset: 15,
        selectionExtentOffset: 15,
      );
      expect(controller.value, '    if (x) {xy');
      expect(controller.primarySelection, caret(1, 15));
    });

    test(
      'a programmatic newline (captureOvertyping: false) is not Enter — '
      '`Cursor.type` runs `typeWithoutInterceptors` for a non-keyboard '
      'source (`cursor.ts:580-585`)',
      () {
        final MonacoEditorController controller = _oracleController(
          autoIndent: MonacoAutoIndent.full,
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 13)]);
        controller.applyTextInput(
          _oraclePlatformText,
          selectionAnchorOffset: _oraclePlatformCaret,
          selectionExtentOffset: _oraclePlatformCaret,
          captureOvertyping: false,
        );
        expect(controller.value, _oraclePlatformText);
        expect(controller.primarySelection, caret(2, 1));
      },
    );
  });
}
