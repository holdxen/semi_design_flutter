// Upstream-derived widget tests for the snippet-choice suggest picker
// (MON-F-54, wave 176): the port had no `snippetChoiceCompletions` provider
// and no `showSimpleSuggestions` equivalent, so tabbing into `${1|a,b,c|}`
// showed no suggestion list.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetController2.ts:165-220` — the
//     `snippetChoiceCompletions` provider, one `CompletionItem` per option
//     (`kind: Value`, `sortText: 'a'.repeat(i + 1)`, `range:
//     activeChoice.range`, `command: jumpToNextSnippetPlaceholder`);
//   * `:261-296` `_handleChoice` — `enable()` plus
//     `queueMicrotask(() => showSimpleSuggestions(editor, provider))` when a
//     choice becomes active, `disable()` when it leaves;
//   * `contrib/suggest/browser/suggest.ts:434-438` `showSimpleSuggestions` ->
//     `SuggestController.triggerSuggest(onlyFrom: {provider}, auto: false,
//     noFilter: true)` (`suggestController.ts:598-607`): only the choice
//     provider's items reach the list;
//   * `suggestController.ts:459-471` — the accepted item's `command` runs
//     after the insert, i.e. `jumpToNextSnippetPlaceholder`
//     (`snippetController2.ts:348-357`) walks the session on;
//   * `completionModel.ts:162-230` — items are scored against the word before
//     the caret, which is why the provider prefixes every `filterText` with
//     the current choice text (`snippetController2.ts:178,188`).
//
// These tests need the `SemiCodeEditor` wiring hunks of wave176
// (`/tmp/wave176-bn-semi.diff`): the view syncs its `completionService` into
// the controller and opens its suggest widget from
// `onShowSnippetChoiceSuggestions`. Without them the picker never opens and
// every test here fails (the RED-before proof in the wave176 report).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 760, height: 320, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

/// A second provider whose item must never reach the choice list: upstream
/// `showSimpleSuggestions` passes the choice provider as `onlyFrom` and the
/// registration itself is `exclusive: true`
/// (`snippetController2.ts:211-215`).
class _OtherProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    return const CompletionList(
      items: <CompletionItem>[CompletionItem(label: 'zzz', insertText: 'zzz')],
    );
  }
}

Future<
  ({
    MonacoEditorController controller,
    FocusNode focus,
    SemiCodeEditorStateOf state,
  })
>
_mount(WidgetTester tester) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    options: MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
    ),
  );
  addTearDown(controller.dispose);
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _OtherProvider(),
  );
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

/// Flushes the `queueMicrotask(showSimpleSuggestions)` of
/// `SnippetController2._handleChoice` (`:282-287`) and the async completion
/// request it starts.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _pressTab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

void main() {
  testWidgets(
    'a choice tab stop opens the picker with one item per option in order',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        SemiCodeEditorStateOf state,
      })
      h = await _mount(tester);

      h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
      await _settle(tester);

      expect(_suggestWidget, findsOneWidget);
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsOneWidget);
      expect(find.text('three'), findsOneWidget);
      expect(
        find.text('zzz'),
        findsNothing,
        reason:
            'showSimpleSuggestions restricts the request to the choice '
            'provider (`suggest.ts:434-438`, `suggestController.ts:602`)',
      );
      // `sortText: 'a'.repeat(i + 1)` keeps the source order in the list.
      final double one = tester.getCenter(find.text('one')).dy;
      final double two = tester.getCenter(find.text('two')).dy;
      final double three = tester.getCenter(find.text('three')).dy;
      expect(one, lessThan(two));
      expect(two, lessThan(three));
      // The document still holds the first option the snippet inserted.
      expect(h.controller.value, 'one-tail');
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
      expect(h.state.suggestFocusedItemForTest()?.label, isNotNull);
    },
  );

  testWidgets(
    'accepting an option replaces the choice range and continues the snippet',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        SemiCodeEditorStateOf state,
      })
      h = await _mount(tester);

      h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
      await _settle(tester);
      expect(_suggestWidget, findsOneWidget);

      await tester.tap(find.text('two'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));

      // `range: activeChoice.range` replaced by `insertText: option`, then
      // the item's `command` walks the session on.
      expect(h.controller.value, 'two-tail');
      expect(h.controller.primarySelection, Selection(1, 5, 1, 9));
      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
      expect(_suggestWidget, findsNothing);

      final SnippetSession? session = h.controller.activeSnippetSession;
      expect(session, isNotNull);
      expect(
        session!.modeState.inSnippetMode,
        isTrue,
        reason: r'the session moved to ${2:tail}, it did not end',
      );
      expect(session.modeState.inSnippetChoice, isFalse);

      // Tab keeps working through the session to the final tab stop.
      await _pressTab(tester);
      expect(h.controller.activeSnippetSession, isNull);
      expect(h.controller.value, 'two-tail');
    },
  );

  testWidgets('a snippet without a choice never opens the picker', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      SemiCodeEditorStateOf state,
    })
    h = await _mount(tester);

    h.controller.insertSnippet(r'${1:plain}-${2:tail}$0');
    await _settle(tester);

    expect(_suggestWidget, findsNothing);
    expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
    expect(h.controller.snippetChoiceCompletionProvider, isNull);
    expect(h.controller.value, 'plain-tail');
  });

  testWidgets('leaving snippet mode unregisters the choice provider', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      SemiCodeEditorStateOf state,
    })
    h = await _mount(tester);

    h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
    await _settle(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);

    h.controller.leaveSnippet();
    await _settle(tester);

    expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
    expect(h.controller.activeSnippetSession, isNull);
    expect(h.controller.value, 'one-tail');
  });

  testWidgets('Shift+Tab from a choice walks back while the picker is open', (
    WidgetTester tester,
  ) async {
    // Upstream #236489 (`snippetController2.ts:371-377`): with a choice
    // active the suggest widget is open and would otherwise claim Shift+Tab,
    // so a higher-weight rule keeps `jumpToPrevSnippetPlaceholder`. The port
    // has no `acceptAlternativeSelectedSuggestion` command/keybinding at all,
    // so Shift+Tab must reach `_changeLineIndent`'s previous-placeholder
    // branch with the picker showing.
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      SemiCodeEditorStateOf state,
    })
    h = await _mount(tester);

    h.controller.insertSnippet(r'${1:first}-${2|one,two|}$0');
    await _settle(tester);
    expect(_suggestWidget, findsNothing, reason: 'group 0 is not a choice');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await _settle(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await _settle(tester);

    expect(h.controller.primarySelection, Selection(1, 1, 1, 6));
    expect(h.controller.value, 'first-one');
    expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
    expect(
      h.controller.activeSnippetSession!.modeState.inSnippetChoice,
      isFalse,
    );
  });
}
