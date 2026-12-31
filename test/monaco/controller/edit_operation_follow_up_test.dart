// Upstream-derived tests for `EditOperationResult.followUp` and the single
// upstream producer of it, `typeAndAutoCloseWithUndoStop` (wave185, gap G4).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:414` — `EditOperationResult.
//     followUp: ((selections) => EditOperationResult | null) | undefined`
//     (opts `:422`, assignment `:429`).
//   * `src/vs/editor/common/cursor/cursor.ts:354-395`
//     (`CursorsController._executeEditOperation`) — `:361` Before push,
//     `:389` After push (outside `if (result)`), and `:393-394`
//     `if (result && opResult.followUp) { this._executeEditOperation(
//     opResult.followUp(this.getSelections()), editReason); }`: the follow-up
//     runs *after* the After push, with the *post-edit* selections, and its own
//     result recurses through the same function.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:166-169` —
//     `_runAutoClosingOpenCharType` routes to `typeAndAutoCloseWithUndoStop`
//     when `!chIsAlreadyTyped && autoClosingPair.open.length > ch.length`.
//   * `:185-201` — `typeAndAutoCloseWithUndoStop`, the *only* upstream
//     `followUp` producer: `:187-189` the result carries
//     `shouldPushStackElementBefore: true, shouldPushStackElementAfter: true`;
//     `:191-198` the `canAutoClose` guards (version id moved by exactly one
//     edit, selection count, caret-only, `ch` still before every caret);
//     `:198-200` the follow-up's own result is `false`/`false` with **no**
//     further `followUp`, so the recursion is exactly one level deep.
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4768` — undo
//     grouping oracle (multi-cursor).
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4839` — undo
//     grouping oracle with auto-indentation (`AutoIndentOperation` →
//     `cursorTypeEditOperations.ts:86-99` delegating to
//     `typeAndAutoCloseWithUndoStop` at `:99`).
//   * `:4795`, `:4817` — the reentrancy guards the version-id check
//     exists for.
//
// Fixture: the upstream `autoClosingLanguage`
// (`cursor.test.ts:1250-1264`) narrowed to the
// `{ open: 'begin', close: 'end' }`
// pair the oracles type, and `autoClosingWithIndentRulesLanguage`
// (`cursor.test.ts:4842-4848`) for `:4839`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/edit_operation_result.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart'
    show DocumentContentChangedEvent;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Upstream `autoClosingLanguage` (`cursor.test.ts:1255-1264`) narrowed to
/// the pair the two oracles use.
const LanguageConfiguration _autoClosingConfiguration = LanguageConfiguration(
  autoClosingPairs: <CharacterPair>[CharacterPair('begin', 'end')],
);

MonacoEditorController _controller({
  required String text,
  LanguageConfiguration configuration = _autoClosingConfiguration,
  String languageId = 'autoClosingLanguage',
  MonacoAutoIndent autoIndent = MonacoAutoIndent.none,
}) {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
    ..register(languageId, configuration);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options: MonacoEditorOptions(
      detectIndentation: false,
      autoIndent: autoIndent,
    ),
  );
  addTearDown(controller.dispose);
  return controller;
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

List<String> _selectionStrings(MonacoEditorController controller) =>
    controller.selections.map((Selection s) => s.toString()).toList();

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

void _input(WidgetTester tester, String text, {int? caretOffset}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caretOffset ?? text.length),
    ),
  );
}

void main() {
  group(
    'cursor.test.ts:4768 — undo after multi-character autoclose first removes '
    'only the auto-closed characters',
    () {
      test('multi-cursor type `n` completes `begin` in two undo steps', () {
        final MonacoEditorController controller = _controller(
          text: 'begi begi',
        );
        controller.setSelections(<Selection>[caret(1, 5), caret(1, 10)]);
        // The platform mirrors the *primary* cursor only: its value carries
        // the keystroke at the first caret and the controller distributes it.
        controller.applyTextInput(
          'begin begi',
          selectionAnchorOffset: 5,
          selectionExtentOffset: 5,
        );
        expect(controller.value, 'beginend beginend');
        expect(_selectionStrings(controller), <String>[
          '[1,6 -> 1,6]',
          '[1,15 -> 1,15]',
        ]);

        controller.undo();
        expect(
          controller.value,
          'begin begin',
          reason:
              'the `followUp` (`cursorTypeEditOperations.ts:190-200`) is its '
              'own edit after `cursor.ts:389` closed the typing element, so '
              'the first Undo removes only the auto-closed characters',
        );
        expect(_selectionStrings(controller), <String>[
          '[1,6 -> 1,6]',
          '[1,12 -> 1,12]',
        ]);

        controller.undo();
        expect(controller.value, 'begi begi');
        expect(_selectionStrings(controller), <String>[
          '[1,5 -> 1,5]',
          '[1,10 -> 1,10]',
        ]);
      });
    },
  );

  group(
    'cursor.test.ts:4839 — undo after multi-character autoclose with '
    'auto-indentation first removes only the auto-closed characters',
    () {
      testWidgets(
        'the re-indent and the typed `n` undo together, `end` alone',
        (WidgetTester tester) async {
          final MonacoEditorController controller = _controller(
            text: '\tfoo\n\tbegi',
            configuration: const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[CharacterPair('begin', 'end')],
              indentationRules: IndentationRules(
                increaseIndentPattern: r'^\s*procedure\b',
                decreaseIndentPattern: r'^\s*begin\b',
              ),
            ),
            languageId: 'autoClosingWithIndentRulesLanguage',
            autoIndent: MonacoAutoIndent.full,
          );
          final FocusNode focus = FocusNode();
          addTearDown(focus.dispose);
          controller.setSelections(<Selection>[caret(2, 6)]);
          await _pumpEditor(tester, controller, focus);

          // The platform mirrors the primary cursor: typing `n` at (2,6)
          // leaves the value `\tfoo\n\tbegin` with the caret at offset 11.
          _input(tester, '\tfoo\n\tbegin', caretOffset: 11);
          await tester.pump();
          expect(
            controller.value,
            '\tfoo\nbeginend',
            reason:
                'the outdent of `AutoIndentOperation` (`cursorTypeEditOperations'
                '.ts:86-99`) and the typed `n` form the command batch that '
                '`typeAndAutoCloseWithUndoStop` (`:99`) wraps with Before/After '
                'pushes; `end` is its followUp',
          );
          expect(controller.primarySelection, caret(2, 6));

          controller.undo();
          expect(controller.value, '\tfoo\nbegin');
          expect(controller.primarySelection, caret(2, 6));

          controller.undo();
          expect(controller.value, '\tfoo\n\tbegi');
          expect(controller.primarySelection, caret(2, 6));
        },
      );
    },
  );

  group('the seam defaults to no followUp', () {
    test('the default null followUp leaves every call site unchanged', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
        editOperationResult: const EditOperationResult(
          shouldPushStackElementAfter: true,
        ),
      );
      expect(controller.value, 'abcd');
      controller.applyTextInput(
        'abcde',
        selectionAnchorOffset: 5,
        selectionExtentOffset: 5,
      );
      expect(controller.value, 'abcde');
      controller.undo();
      expect(controller.value, 'abcd');
      controller.undo();
      expect(controller.value, 'abc');
    });
  });

  group('the single-cursor producer (input bridge `_autoClose`)', () {
    testWidgets(
      'typing the last character of a multi-character opener undoes in two '
      'steps',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller(text: 'begi');
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 5)]);
        await _pumpEditor(tester, controller, focus);

        _input(tester, 'begin', caretOffset: 5);
        await tester.pump();
        expect(controller.value, 'beginend');
        expect(controller.primarySelection, caret(1, 6));
        expect(tester.testTextInput.editingState?['text'], 'beginend');

        controller.undo();
        expect(controller.value, 'begin');
        expect(controller.primarySelection, caret(1, 6));
        controller.undo();
        expect(controller.value, 'begi');
        expect(controller.primarySelection, caret(1, 5));
      },
    );

    testWidgets(
      'the version-id guard drops the follow-up after a reentrant edit '
      '(cursor.test.ts:4817)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller(text: 'begi');
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 5)]);
        await _pumpEditor(tester, controller, focus);

        bool isFirst = true;
        void reentrant(DocumentContentChangedEvent _) {
          if (!isFirst) return;
          isFirst = false;
          controller.model.applyEdits(<ValidAnnotatedEditOperation>[
            ValidAnnotatedEditOperation(
              null,
              Range(1, 1, 1, 1),
              'begin\n',
              false,
              false,
              false,
            ),
          ]);
        }

        controller.model.addContentListener(reentrant);
        addTearDown(
          () => controller.model.removeContentListener(reentrant),
        );

        _input(tester, 'begin', caretOffset: 5);
        await tester.pump();
        expect(
          controller.value,
          'begin\nbegin',
          reason:
              '`model.getVersionId() === expectedVersionId` '
              '(`cursorTypeEditOperations.ts:191-192`) fails after the '
              'reentrant edit, so no orphan `end` is inserted',
        );
      },
    );
  });
}
