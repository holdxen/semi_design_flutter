// Widget integration tests for the wave169 `SemiCodeEditor` list-level
// `suppressSuggestions` wiring (reported `semi_code_editor.dart` hunks).
//
// REQUIRES lead's wave169 `semi_code_editor.dart` hunks (tracked by
// `wave169_report.md`):
//   * `_inlineCompletionListSuppressSuggestions` field + assignments/resets,
//   * `_inlineSuggestionContextKeys()` publishing
//     `'inlineSuggestionSuppressSuggestions'` via
//     `InlineSuggestionSuggestGate.resolveSuppressSuggestionsContextKey`,
//   * `_suggestSuppressedByInline()` delegating to
//     `InlineSuggestionSuggestGate.canShowQuickSuggest` (shared by the
//     quick-suggest and trigger-character branches of `_scheduleSuggest`).
//
// Upstream sources (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/common/languages.ts:935` — `InlineCompletions.suppressSuggestions`.
//   * `src/vs/editor/contrib/inlineCompletions/browser/controller/inlineCompletionContextKeys.ts:12,16`.
//   * `src/vs/editor/contrib/inlineCompletions/browser/controller/inlineCompletionsController.ts:388-392,399-403`.
//   * `src/vs/editor/contrib/suggest/browser/suggestModel.ts:110-132,250,439`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const ValueKey<String> _ghostKey = ValueKey<String>('monaco-inline-completion');
const ValueKey<String> _suggestKey = ValueKey<String>('monaco-suggest');

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 260, child: child),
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

Finder get _ghost => find.byKey(_ghostKey);
Finder get _suggest => find.byKey(_suggestKey);

class _CompletionProvider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  _CompletionProvider({this.triggerCharacters = const <String>{}});

  @override
  final Set<String> triggerCharacters;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[
      CompletionItem(label: 'alpha', insertText: 'alpha'),
      CompletionItem(label: 'member', insertText: 'member'),
      CompletionItem(label: 'abcd', insertText: 'abcd'),
    ],
  );
}

class _InlineListProvider implements InlineCompletionProvider {
  _InlineListProvider(this.buildList);
  final InlineCompletionList Function() buildList;
  int calls = 0;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return buildList();
  }
}

Future<({MonacoEditorController controller, SemiCodeEditorStateOf state})>
_mount(
  WidgetTester tester, {
  required InlineCompletionList Function() inlineList,
  required bool optionSuppressSuggestions,
  Object? quickSuggestions = const <String, Object?>{'other': 'on'},
  bool suggestOnTriggerCharacters = true,
}) async {
  final CompletionService completions = CompletionService();
  completions.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _CompletionProvider(triggerCharacters: <String>{'.'}),
  );
  final InlineCompletionService inline = InlineCompletionService();
  inline.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _InlineListProvider(inlineList),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    languageId: 'plaintext',
    options: MonacoEditorOptions(
      quickSuggestions: quickSuggestions,
      quickSuggestionsDelay: 0,
      suggestOnTriggerCharacters: suggestOnTriggerCharacters,
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      inlineSuggest: MonacoInlineSuggestOptions(
        suppressSuggestions: optionSuppressSuggestions,
        showToolbar: MonacoInlineSuggestShowToolbar.never,
      ),
    ),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: completions,
        inlineCompletionService: inline,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

Future<void> _showGhost(
  WidgetTester tester,
  SemiCodeEditorStateOf state,
) async {
  await state.requestInlineCompletionForTest(explicit: true);
  await tester.pump();
  await tester.pump();
  expect(_ghost, findsOneWidget);
}

Map<String, Object?> _inlineKeys(SemiCodeEditorStateOf state) =>
    state.inlineSuggestionContextKeysForTest();

void main() {
  testWidgets(
    'list suppressSuggestions: false overrides editor option suppressSuggestions: true',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: false,
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(mounted.controller.value, '');
      Map<String, Object?> keys = _inlineKeys(mounted.state);
      expect(keys[InlineCompletionContextKeys.inlineSuggestionVisible], true);
      expect(keys.containsKey('inlineSuggestionSuppressSuggestions'), isTrue);
      expect(keys['inlineSuggestionSuppressSuggestions'], isFalse);

      // Typing 'a' triggers quick suggest while ghost 'bc' remains; explicit
      // list false wins over option true (`suggestModel.ts:116-118`).
      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'list suppressSuggestions: true suppresses quick suggest with option false and survives remainder',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: false,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: true,
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        true,
      );

      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(_suggest, findsNothing);
      // Ghost remainder 'bc' stays visible and keeps source list's true flag.
      expect(_ghost, findsOneWidget);
      expect(tester.widget<Text>(_ghost).data, 'bc');
      final Map<String, Object?> keys = _inlineKeys(mounted.state);
      expect(keys[InlineCompletionContextKeys.inlineSuggestionVisible], true);
      expect(keys['inlineSuggestionSuppressSuggestions'], true);
    },
  );

  testWidgets(
    'omitted list suppressSuggestions publishes null context key; option true suppresses',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
        ),
      );
      await _showGhost(tester, mounted.state);
      final Map<String, Object?> keys = _inlineKeys(mounted.state);
      expect(keys.containsKey('inlineSuggestionSuppressSuggestions'), isTrue);
      expect(keys['inlineSuggestionSuppressSuggestions'], isNull);

      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsNothing);
    },
  );

  testWidgets(
    'omitted list suppressSuggestions publishes null context key; option false allows',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: false,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        isNull,
      );

      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'production gate reads list suppressSuggestions, not legacy item suppressSuggestions',
    (WidgetTester tester) async {
      // Upstream item `InlineCompletion` has no `suppressSuggestions` (only
      // `languages.ts:935` on `InlineCompletions`): even a legacy item field
      // of `true` must not override an omitted list value (`null` -> option
      // `false` allows quick suggest).
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: false,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(
              insertText: 'abc',
              suppressSuggestions: true, // legacy item field
            ),
          ],
          // list suppressSuggestions intentionally omitted (null)
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        isNull,
      );

      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'Escape hide clears suppress context key and inlineSuggestionVisible bypasses option true',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: true,
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        true,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_ghost, findsNothing);
      final Map<String, Object?> hiddenKeys = _inlineKeys(mounted.state);
      expect(
        hiddenKeys[InlineCompletionContextKeys.inlineSuggestionVisible],
        false,
      );
      expect(hiddenKeys['inlineSuggestionSuppressSuggestions'], isNull);

      // With no inline suggestion visible, `canShowQuickSuggest` returns true
      // before reading the suppress context key OR editor option `true`.
      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'fully consumed ghost (suggestion null) allows suggest despite option true',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: true,
        ),
      );
      await _showGhost(tester, mounted.state);

      // Typing the full ghost consumes the entire suggestion into null.
      _input(tester, 'abc', caret: 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(_suggest, findsNothing);

      // Suggestion is now null even though the source list metadata field has
      // not been refetched yet: `inlineSuggestionVisible: false` must allow
      // automatic quick suggest on the next keystroke.
      expect(
        _inlineKeys(
          mounted.state,
        )[InlineCompletionContextKeys.inlineSuggestionVisible],
        false,
      );
      _input(tester, 'abcd', caret: 4);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'cycling within one source list keeps its suppressSuggestions context key',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
            MonacoInlineCompletion(insertText: 'xyz'),
          ],
          suppressSuggestions: false,
        ),
      );
      await _showGhost(tester, mounted.state);
      expect(tester.widget<Text>(_ghost).data, 'abc');
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        false,
      );

      expect(
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestShowNext,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(tester.widget<Text>(_ghost).data, 'xyz');
      expect(
        _inlineKeys(mounted.state)['inlineSuggestionSuppressSuggestions'],
        false,
      );
    },
  );

  testWidgets(
    'trigger-character gate: list suppressSuggestions: false overrides option true',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: true,
        quickSuggestions: 'off', // isolate canShowSuggestOnTriggerCharacters
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: false,
        ),
      );
      await _showGhost(tester, mounted.state);
      _input(tester, '.', caret: 1);
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsOneWidget);
    },
  );

  testWidgets(
    'trigger-character gate: list suppressSuggestions: true suppresses with option false',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, SemiCodeEditorStateOf state})
      mounted = await _mount(
        tester,
        optionSuppressSuggestions: false,
        quickSuggestions: 'off',
        inlineList: () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'abc'),
          ],
          suppressSuggestions: true,
        ),
      );
      await _showGhost(tester, mounted.state);
      _input(tester, '.', caret: 1);
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(_suggest, findsNothing);
    },
  );
}
