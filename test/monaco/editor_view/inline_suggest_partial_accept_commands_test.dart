// Upstream-derived behaviour tests for partially accepting an inline
// suggestion and for the inline suggestion editor actions (VS Code
// `bfbf12b35b9`, `src/vs/editor/contrib/inlineCompletions/browser/`):
//
// * `model/inlineCompletionsModel.ts` `acceptNextWord` / `acceptNextLine` /
//   `_acceptNext` (`:1021-1120`): the ghost text is accepted in the chunks
//   `inlineCompletionNextWordEnd` / `inlineCompletionNextLineEnd` return, and
//   a chunk that reaches the end of the ghost text accepts the whole
//   suggestion.
// * `controller/commands.ts` + `controller/commandIds.ts`:
//   `editor.action.inlineSuggest.trigger` (precondition `writable`),
//   `.accept` / `.acceptNextWord` / `.acceptNextLine` (`writable &&
//   inlineSuggestionVisible`), `.hide` (`inlineSuggestionVisible`);
//   `AcceptNextWordOfInlineCompletion` is bound to CtrlCmd+Right.
// * `model/inlineCompletionsSource.ts:206-211`: `shouldDebounce =
//   updateOngoing || (withDebounce && triggerKind === Automatic)`, so only
//   automatic triggers wait.
// * `test/browser/inlineCompletions.test.ts` "when accepting word by word":
//   `f[oo bar]` + `acceptNextWord()` -> `foo[ bar]`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Answers a single inline suggestion with [text].
class _GhostProvider implements InlineCompletionProvider {
  const _GhostProvider(this.text);

  final String text;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => InlineCompletionList(
    items: <MonacoInlineCompletion>[MonacoInlineCompletion(insertText: text)],
  );
}

const ValueKey<String> _ghostKey = ValueKey<String>('monaco-inline-completion');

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

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
}

String? _ghostText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_ghostKey)).data;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required String text,
  required String ghost,
  String languageId = 'plaintext',
  LanguageConfigurationRegistry? languageConfigurations,
  bool readOnly = false,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: languageConfigurations,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: LanguageSelector.language(languageId),
      provider: _GhostProvider(ghost),
    );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        inlineCompletionService: service,
        extraKeybindings: extraKeybindings,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The ghost text is anchored at the caret, which starts on line 1 column 1;
  // put it at the end of the text like typing would.
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(1, text.length + 1)),
  ]);
  await tester.pump();
  return controller;
}

/// Types [typed] after the existing text and lets the automatic trigger
/// (debounced upstream and here) show the ghost.
Future<void> _typeAndShowGhost(WidgetTester tester, String typed) async {
  final String text = typed;
  _input(tester, text);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
  expect(find.byKey(_ghostKey), findsOneWidget);
}

void main() {
  group('CtrlCmd+Right (editor.action.inlineSuggest.acceptNextWord)', () {
    testWidgets('accepts leading whitespace first, then one word at a time', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        ghost: ' foo bar',
      );
      await _typeAndShowGhost(tester, 'hello');
      expect(_ghostText(tester), ' foo bar');

      // `" foo bar"`: the first word starts at index 1, so only the
      // whitespace run in front of it is accepted.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'hello ');
      expect(_ghostText(tester), 'foo bar');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'hello foo');
      expect(_ghostText(tester), ' bar');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'hello foo ');
      expect(_ghostText(tester), 'bar');

      // The last chunk reaches the end of the ghost text: `this.accept(editor)`.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'hello foo bar');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('a word at the start is accepted in one step', (
      WidgetTester tester,
    ) async {
      // `inlineCompletions.test.ts` "when accepting word by word":
      // `f[oo bar]` -> `foo[ bar]`.
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'f',
        ghost: 'oo bar',
      );
      controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await tester.pump();
      await tester.pump();
      expect(_ghostText(tester), 'oo bar');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'foo');
      expect(_ghostText(tester), ' bar');
    });

    testWidgets('non-word characters in front of a word are one chunk', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: '(foo).bar',
      );
      await _typeAndShowGhost(tester, 'xy');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy(');
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy(foo');
      // `).` both precede `bar`.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy(foo).');
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy(foo).bar');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('ghost text without a word is accepted at once', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: '()()',
      );
      await _typeAndShowGhost(tester, 'xy');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy()()');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets("the language's wordPattern decides the chunks", (
      WidgetTester tester,
    ) async {
      // `getLanguageConfiguration(langId).wordDefinition`: with `#` as a word
      // character `#foo` is one word; the default definition splits it off.
      final LanguageConfigurationRegistry configurations =
          LanguageConfigurationRegistry()..register(
            'hashlang',
            const LanguageConfiguration(wordPattern: r'[\w#]+'),
          );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: '#foo bar',
        languageId: 'hashlang',
        languageConfigurations: configurations,
      );
      await _typeAndShowGhost(tester, 'xy');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xy#foo');
      expect(_ghostText(tester), ' bar');
    });
  });

  group('editor.action.inlineSuggest.acceptNextLine', () {
    testWidgets('accepts through the first newline, line by line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: 'a\nb\nc',
      );
      await _typeAndShowGhost(tester, 'xy');

      expect(
        controller.executeCommand(
          MonacoViewCommands.inlineSuggestAcceptNextLine,
        ),
        isTrue,
      );
      await tester.pump();
      expect(controller.value, 'xya\n');
      expect(_ghostText(tester), 'b\nc');

      controller.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextLine);
      await tester.pump();
      expect(controller.value, 'xya\nb\n');
      expect(_ghostText(tester), 'c');

      // No newline left: `text.length`, which is a full accept.
      controller.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextLine);
      await tester.pump();
      expect(controller.value, 'xya\nb\nc');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('a single-line ghost text is accepted at once', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: ' foo bar',
      );
      await _typeAndShowGhost(tester, 'xy');

      controller.executeCommand(MonacoViewCommands.inlineSuggestAcceptNextLine);
      await tester.pump();
      expect(controller.value, 'xy foo bar');
      expect(find.byKey(_ghostKey), findsNothing);
    });
  });

  group('inline suggestion editor actions', () {
    testWidgets('trigger, accept and hide are reachable as commands', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        ghost: 'o world',
      );
      expect(find.byKey(_ghostKey), findsNothing);

      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(_ghostText(tester), 'o world');

      controller.executeCommand(MonacoViewCommands.inlineSuggestHide);
      await tester.pump();
      expect(find.byKey(_ghostKey), findsNothing);
      expect(controller.value, 'hell');

      controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await tester.pump();
      await tester.pump();
      expect(_ghostText(tester), 'o world');

      controller.executeCommand(MonacoViewCommands.inlineSuggestAccept);
      await tester.pump();
      expect(controller.value, 'hello world');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('an explicit trigger is not debounced', (
      WidgetTester tester,
    ) async {
      // `shouldDebounce = updateOngoing || (withDebounce && triggerKind ===
      // Automatic)`: two frames without advancing the clock are enough.
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        ghost: 'o',
      );
      controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
      await tester.pump();
      await tester.pump();
      expect(_ghostText(tester), 'o');
    });

    testWidgets('the editing actions need a writable editor', (
      WidgetTester tester,
    ) async {
      // `precondition: ContextKeyExpr.and(EditorContextKeys.writable, ...)`.
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        ghost: 'o',
        readOnly: true,
      );
      for (final String id in <String>[
        MonacoViewCommands.inlineSuggestTrigger,
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
        MonacoViewCommands.inlineSuggestAcceptNextLine,
      ]) {
        expect(controller.executeCommand(id), isFalse, reason: id);
      }
      // `hide` only needs a visible suggestion, which a read-only editor
      // never shows; it stays registered.
      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestHide),
        isTrue,
      );
      expect(controller.value, 'hell');
    });

    testWidgets('a host keybinding reaches the registered action', (
      WidgetTester tester,
    ) async {
      // Upstream binds no chord to `acceptNextLine` (`kbOpts: { weight }`
      // only); a host rule supplies one.
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        ghost: 'a\nb',
        extraKeybindings: <KeybindingRule>[
          KeybindingRule(
            EditorKeyChord(EditorKey.f8, ctrl: true, alt: true),
            MonacoViewCommands.inlineSuggestAcceptNextLine,
          ),
        ],
      );
      await _typeAndShowGhost(tester, 'xy');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.value, 'xya\n');
      expect(_ghostText(tester), 'b');
    });
  });

  test('the actions carry their upstream metadata', () {
    expect(
      MonacoViewCommands.inlineSuggestTrigger,
      'editor.action.inlineSuggest.trigger',
    );
    // `inlineSuggestCommitId` (`controller/commandIds.ts:6`).
    expect(
      MonacoViewCommands.inlineSuggestAccept,
      'editor.action.inlineSuggest.commit',
    );
    expect(
      MonacoViewCommands.inlineSuggestAcceptNextWord,
      'editor.action.inlineSuggest.acceptNextWord',
    );
    expect(
      MonacoViewCommands.inlineSuggestAcceptNextLine,
      'editor.action.inlineSuggest.acceptNextLine',
    );
    expect(
      MonacoViewCommands.inlineSuggestHide,
      'editor.action.inlineSuggest.hide',
    );
    for (final String id in <String>[
      MonacoViewCommands.inlineSuggestTrigger,
      MonacoViewCommands.inlineSuggestAccept,
      MonacoViewCommands.inlineSuggestAcceptNextWord,
      MonacoViewCommands.inlineSuggestAcceptNextLine,
      MonacoViewCommands.inlineSuggestHide,
    ]) {
      expect(MonacoViewCommands.allIds, contains(id));
      expect(
        MonacoCommandCatalog.builtIn.metadataFor(id),
        isNotNull,
        reason: id,
      );
    }
    final MonacoCommandMetadata word = MonacoCommandCatalog.builtIn.metadataFor(
      MonacoViewCommands.inlineSuggestAcceptNextWord,
    )!;
    expect(word.title, '接受内联建议的下一个词');
    expect(word.category, '编辑');
    expect(
      word.aliases,
      containsAll(<String>[
        'Accept Next Word Of Inline Suggestion',
        'Accept Word',
      ]),
    );
    expect(
      MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.inlineSuggestAcceptNextLine)!
          .aliases,
      containsAll(<String>[
        'Accept Next Line Of Inline Suggestion',
        'Accept Line',
      ]),
    );
  });
}
