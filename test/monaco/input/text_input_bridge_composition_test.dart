// Composition (`isDoingComposition`) tests through the input-bridge seam:
// an IME composition edit must not run the typing interceptors upstream
// excludes from composition, while ordinary typing (flag `false`) keeps
// running them byte-for-byte.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:578` —
//     `TypeOperations.typeWithInterceptors(!!this._compositionState, ...)`,
//     so the flag is set exactly while a composition is active.
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:165-197` —
//     the flag is passed to `EnterOperation` (`:167`),
//     `AutoIndentOperation` (`:172`), `AutoClosingOpenCharTypeOperation`
//     (`:182`), `SurroundSelectionOperation` (`:187`),
//     `InterceptorElectricCharOperation` (`:192`) and
//     `SimpleCharacterTypeOperation` (`:197`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:32`
//     (`AutoIndentOperation` early-return), `:157`
//     (`AutoClosingOpenCharTypeOperation` early-return — but note
//     `compositionEndWithInterceptors` calls it with
//     `chIsAlreadyTyped: true, isDoingComposition: false`
//     (`cursorTypeOperations.ts:152-154`), so auto-closing *survives* the
//     composition commit), `:492` (`InterceptorElectricCharOperation`
//     early-return) and `:561` (`SimpleCharacterTypeOperation` picks
//     `ReplaceOvertypeCommand` only when `!isDoingComposition`).
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:75-163` —
//     `compositionEndWithInterceptors` has no Enter/auto-indent/electric
//     step; the committed text simply stays as the composition left it.
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4291` — the
//     electric re-indent oracle (typing `}` on an indented empty line).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:575-595`
//     (`EnterOperation._enter`) — the ordinary-Enter oracle used by the
//     `receiveAction(TextInputAction.newline)` regression below.
//
// The fixtures mirror wave180's `text_input_bridge_electric_test.dart`
// (electric-character language) and `auto_indent_cursor_configuration_test`
// (autoIndent=full + `dart` indentation rules).

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const LanguageConfiguration _electricCharConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  electricCharacterSupport: ElectricCharacterSupport(
    docComment: DocComment(open: '/**', close: ' */'),
  ),
);

LanguageConfigurationRegistry _registry() =>
    LanguageConfigurationRegistry()
      ..register('electricCharLanguage', _electricCharConfiguration);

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

MonacoEditorController _electricController() => MonacoEditorController(
  text: '  if (a) {\n',
  languageId: 'electricCharLanguage',
  languageConfigurations: _registry(),
  options: MonacoEditorOptions(detectIndentation: false),
);

MonacoEditorController _autoIndentController() => MonacoEditorController(
  text: 'if (x) {\n        ',
  languageId: 'dart',
  options: MonacoEditorOptions(
    detectIndentation: false,
    autoIndent: MonacoAutoIndent.full,
  ),
);

void main() {
  group('electric character (InterceptorElectricCharOperation)', () {
    testWidgets(
      'a committed electric `}` is inserted plainly, never re-indented '
      '(cursorTypeEditOperations.ts:492, cursor.test.ts:4291)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _electricController();
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 1)]);
        await _pumpEditor(tester, controller, focus);

        // Preedit: the single-cursor composition is staged in the input
        // layer, the model is untouched.
        _input(
          tester,
          '  if (a) {\n}',
          caret: 12,
          composing: const TextRange(start: 11, end: 12),
        );
        await tester.pump();
        expect(controller.value, '  if (a) {\n');

        // Commit: `isDoingComposition` reaches `applyTextInput`, so the
        // electric interceptor is skipped exactly like upstream's
        // `if (!isDoingComposition && ...)` guard (`:492`) and the
        // `compositionEndWithInterceptors` path (`cursorTypeOperations.ts:
        // 75-163`) that has no electric step at all. The `}` lands where the
        // caret is; the line keeps its two spaces.
        _input(tester, '  if (a) {\n}', caret: 12);
        await tester.pump();

        expect(controller.value, '  if (a) {\n}');
        expect(controller.primarySelection.getPosition(), const Position(2, 2));
      },
    );

    testWidgets(
      'ordinary typing of the same `}` still re-indents '
      '(cursor.test.ts:4291, flag=false)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _electricController();
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 1)]);
        await _pumpEditor(tester, controller, focus);

        _input(tester, '  if (a) {\n}', caret: 12);
        await tester.pump();

        expect(controller.value, '  if (a) {\n  }');
        expect(controller.primarySelection.getPosition(), const Position(2, 4));
      },
    );
  });

  group('auto-indent on type (AutoIndentOperation)', () {
    testWidgets(
      'a committed composition character skips AutoIndentOperation '
      '(cursorTypeEditOperations.ts:32)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _autoIndentController();
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 9)]);
        await _pumpEditor(tester, controller, focus);

        // Preedit: staged, model untouched (`if (x) {` + 8 spaces).
        _input(
          tester,
          'if (x) {\n        }',
          caret: 18,
          composing: const TextRange(start: 17, end: 18),
        );
        await tester.pump();
        expect(controller.value, 'if (x) {\n        ');

        // Commit: upstream `getIndentActionForType` (`autoIndent.ts:360-407`)
        // is only reachable through `AutoIndentOperation.getEdits`, which
        // early-returns while composing (`:32`); `compositionEndWithInterceptors`
        // never auto-indents either. The plain insert keeps the 8 spaces.
        _input(tester, 'if (x) {\n        }', caret: 18);
        await tester.pump();

        expect(controller.value, 'if (x) {\n        }');
        expect(controller.primarySelection.getPosition(), const Position(2, 10));
      },
    );

    testWidgets(
      'ordinary typing of the same character still auto-indents '
      '(autoIndent=full, flag=false)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _autoIndentController();
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(2, 9)]);
        await _pumpEditor(tester, controller, focus);

        _input(tester, 'if (x) {\n        }', caret: 18);
        await tester.pump();

        // Same oracle as `auto_indent_cursor_configuration_test.dart:241-242`
        // (`AutoIndentOperation` unindents the 8 spaces to the inherited
        // 4-space level of `if (x) {`).
        expect(controller.value, 'if (x) {\n    }');
        expect(controller.primarySelection.getPosition(), const Position(2, 6));
      },
    );
  });

  group('auto-closing survives the composition flag', () {
    testWidgets(
      'a composition commit of `(` still auto-closes while ordinary typing '
      'auto-closes too (compositionEndWithInterceptors, '
      'cursorTypeOperations.ts:152-154)',
      (WidgetTester tester) async {
        final MonacoEditorController typing = MonacoEditorController(
          text: '',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode typingFocus = FocusNode();
        addTearDown(typing.dispose);
        addTearDown(typingFocus.dispose);
        await _pumpEditor(tester, typing, typingFocus);

        // Ordinary typing (flag=false) keeps the bridge's auto-closing step.
        _input(tester, '(', caret: 1);
        await tester.pump();
        expect(typing.value, '()');
        expect(typing.primarySelection, caret(1, 2));

        final MonacoEditorController composing = MonacoEditorController(
          text: '',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode composingFocus = FocusNode();
        addTearDown(composing.dispose);
        addTearDown(composingFocus.dispose);
        await _pumpEditor(tester, composing, composingFocus);

        // The commit carries `isDoingComposition: true` yet still auto-closes:
        // the flag only gates the typing interceptors, while the composition
        // commit runs the auto-closing step upstream performs inside
        // `compositionEndWithInterceptors` (`chIsAlreadyTyped: true`).
        _input(
          tester,
          '(',
          caret: 1,
          composing: const TextRange(start: 0, end: 1),
        );
        await tester.pump();
        expect(composing.value, '');
        _input(tester, '(', caret: 1);
        await tester.pump();
        expect(composing.value, '()');
        expect(composing.primarySelection, caret(1, 2));
      },
    );
  });

  group('ordinary Enter path is unchanged', () {
    testWidgets(
      'receiveAction(newline) still runs editor.action.insertNewline with '
      'auto-indent (EnterOperation._enter, flag never involved)',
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

        await tester.testTextInput.receiveAction(TextInputAction.newline);
        await tester.pump();

        // `EnterOperation._enter` (`cursorTypeEditOperations.ts:575-595`)
        // with `autoIndent: advanced` (the option default): the line matches
        // `increaseIndentPattern`, so the newline inherits a shifted indent —
        // the same oracle `auto_indent_cursor_configuration_test.dart:97-106`
        // pins for `if (x) {`. The composition flag does not touch the
        // `performAction` → `editor.action.insertNewline` path.
        expect(controller.value, 'if (a) {\n    ');
        expect(controller.primarySelection, caret(2, 5));
      },
    );
  });
}
