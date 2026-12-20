// Upstream-derived behaviour tests for multi-cursor inline suggestion
// acceptance (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/test/browser/inlineCompletions.test.ts`
// `suite('Multi Cursor Support')`, `getSecondaryEdits.test.ts` and
// `model/inlineCompletionsModel.ts:955-1120`):
//
// * `InlineCompletionsModel.accept`: applies the primary edit plus
//   `getSecondaryEdits(textModel, positions, primaryEdit)` for every cursor
//   (positions are all selection ends, primary first), and sets the cursors to
//   the ends of the minimal edits (`removeTextReplacementCommonSuffixPrefix` +
//   `getEndPositionsAfterApplying`).
// * `_acceptNext`: partial acceptance replaces the range from the primary
//   cursor to the computed ghost text's first part and mirrors the same edit
//   to the secondary cursors; the provider's replacement range is invalidated
//   after a partial accept (the next fetch re-derives the ghost text).
// * Range clamping: provider ranges past the line end are validated like
//   `TextModel.validateRange` (`getDefaultRange`/`MockInlineCompletionsProvider`
//   pass `new Range(1, 1, 1, 1000)` over short lines).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// The upstream `MockInlineCompletionsProvider`: answers one item and, when it
/// has no range, fills `model.getFullModelRange()` — but the suite's explicit
/// `new Range(1, 1, 1, 1000)` ranges are passed verbatim.
class _MockProvider implements InlineCompletionProvider {
  _MockProvider(this.insertText, {this.range});

  final String insertText;
  final Range? range;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => InlineCompletionList(
    items: <MonacoInlineCompletion>[
      MonacoInlineCompletion(
        insertText: insertText,
        range: range ?? Range(1, 1, 1, model.getLineMaxColumn(1)),
      ),
    ],
  );
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 240, child: child),
    ),
  ),
);

class _Editor {
  _Editor(this.controller, this.focus);
  final MonacoEditorController controller;
  final FocusNode focus;
}

Future<_Editor> _mount(
  WidgetTester tester, {
  required String text,
  required String insertText,
  Range? range,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: LanguageSelector.language('plaintext'),
      provider: _MockProvider(insertText, range: range),
    );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        inlineCompletionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return _Editor(controller, focus);
}

/// `context.keyboardType(text)`: the platform input replaces the value with
/// [text] and puts the caret at its end (the keyboard's text diff is applied
/// at the primary cursor).
void _keyboardType(WidgetTester tester, String text) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: TextRange.empty,
    ),
  );
}

Future<void> _showGhost(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  expect(
    find.byKey(const ValueKey<String>('monaco-inline-completion')),
    findsOneWidget,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  group('Multi Cursor Support (inlineCompletions.test.ts)', () {
    testWidgets('Basic', (WidgetTester tester) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console\nconsole\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1000)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(c.value, 'console.log("hello");\nconsole.log("hello");\n');
      // Cursors at the ends of the applied edits (`getEndPositionsAfterApplying`).
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 22)),
        Selection.collapsed(const Position(2, 22)),
      ]);
    });

    testWidgets('Multi Part', (WidgetTester tester) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console.log()\nconsole.log\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 12)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      // The secondary cursor's context (`console.log`) does not match the
      // primary's (`console.log()`), so only the primary edit applies.
      expect(c.value, 'console.log("hello");\nconsole.log\n');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 22)),
      ]);
    });

    testWidgets('Multi Part and Different Cursor Columns', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console.log()\nconsole.warn\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 12)),
        Selection.collapsed(const Position(2, 14)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(c.value, 'console.log("hello");\nconsole.warn\n');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 22)),
      ]);
    });

    testWidgets('Basic Partial Completion', (WidgetTester tester) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: "let a = 'some word'; ",
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'let\nlet\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1000)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      for (int i = 0; i < 2; i++) {
        c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
        await _showGhost(tester);
        c.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextWord);
        await tester.pump();
      }
      expect(c.value, 'let a\nlet a\n');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 6)),
        Selection.collapsed(const Position(2, 6)),
      ]);
    });

    testWidgets('Partial Multi-Part Completion', (WidgetTester tester) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'for (let i = 0; i < 10; i++) {',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'for ()\nfor \n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      for (int i = 0; i < 3; i++) {
        c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
        await _showGhost(tester);
        c.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextWord);
        await tester.pump();
      }
      expect(c.value, 'for (let i)\nfor \n');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 11)),
      ]);
    });

    testWidgets('Partial Mutli-Part and Different Cursor Columns Completion', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello" + " " + "world");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console.log()\nconsole.warnnnn\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 12)),
        Selection.collapsed(const Position(2, 16)),
      ]);
      await tester.pump();
      for (int i = 0; i < 4; i++) {
        c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
        await _showGhost(tester);
        c.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextWord);
        await tester.pump();
      }
      expect(c.value, 'console.log("hello" + )\nconsole.warnnnn\n');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 23)),
      ]);
    });
  });

  group('range clamping and single-cursor acceptance', () {
    testWidgets('a provider range beyond the line end is clamped', (
      WidgetTester tester,
    ) async {
      // `new Range(1, 1, 1, 1000)` over `console` replaces the line only.
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log();',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console\nnext');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1000)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(c.value, 'console.log();\nnext');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 15)),
      ]);
    });

    testWidgets('accept replaces the range and moves the cursor to the edit '
        'end (common suffix kept)', (WidgetTester tester) async {
      // Replacing `[foo]` with `foofoo` inserts the missing suffix only:
      // `removeTextReplacementCommonSuffixPrefix` strips the common prefix
      // `foo` from the replacement, so the resulting edit is a minimal insert
      // at column 4 and the cursor lands at the end of that edit (column 7).
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'foofoo',
        range: Range(1, 1, 1, 4),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'foo');
      await tester.pump();
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 4))]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(c.value, 'foofoo');
      expect(c.selections, <Selection>[
        Selection.collapsed(const Position(1, 7)),
      ]);
    });

    testWidgets('undo removes the whole multi-cursor accept as one step', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console\nconsole\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1000)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      c.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(c.value, 'console.log("hello");\nconsole.log("hello");\n');
      c.undo();
      await tester.pump();
      expect(c.value, 'console\nconsole\n');
    });

    testWidgets('Tab accepts through the keybinding table for multiple '
        'cursors', (WidgetTester tester) async {
      final _Editor editor = await _mount(
        tester,
        text: '',
        insertText: 'console.log("hello");',
        range: Range(1, 1, 1, 1000),
      );
      final MonacoEditorController c = editor.controller;
      _keyboardType(tester, 'console\nconsole\n');
      await tester.pump();
      c.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1000)),
        Selection.collapsed(const Position(2, 1000)),
      ]);
      await tester.pump();
      c.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await _showGhost(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(c.value, 'console.log("hello");\nconsole.log("hello");\n');
      expect(
        find.byKey(const ValueKey<String>('monaco-inline-completion')),
        findsNothing,
      );
    });
  });
}
