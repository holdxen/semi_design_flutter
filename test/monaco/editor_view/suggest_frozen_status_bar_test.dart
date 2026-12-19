// `SuggestWidget.getLayoutInfo` (`suggestWidget.ts:943-945`) contributes one
// item height for the status bar unless the widget is `State.Empty` or
// `State.Loading`; `State.Frozen` keeps the status bar because it renders the
// list, not a message (`:513-523`). `toggleDetails` (`:727-741`) additionally
// accepts `State.Frozen` for expanding. This pins both.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _AlphaOnlyProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final String line = model.getLineContent(position.lineNumber);
    final String prefix = line.substring(0, position.column - 1);
    if (prefix.isEmpty) {
      return const CompletionList(items: <CompletionItem>[
        CompletionItem(label: 'alpha', detail: 'a detail'),
      ]);
    }
    return const CompletionList(items: <CompletionItem>[]);
  }
}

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

void main() {
  testWidgets('the status bar stays in the frozen state', (WidgetTester tester) async {
    final controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(
        quickSuggestionsDelay: 10,
        suggest: const MonacoSuggestOptions(showStatusBar: true),
      ),
    );
    addTearDown(controller.dispose);
    final service = CompletionService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _AlphaOnlyProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, completionService: service)),
    );
    await tester.pump();
    controller.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
    await tester.pump();

    controller.executeCommand(MonacoViewCommands.triggerSuggest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();

    // A focused suggestion exists, so the status bar is rendered now.
    final Finder statusBar = find.byKey(
      const ValueKey<String>('monaco-suggest-status-bar'),
    );
    expect(statusBar, findsOneWidget);

    // Type to filter everything out: the manual session freezes and keeps the
    // list (and therefore the status bar — `State.Frozen` is not Empty/Loading).
    controller.applyTextInput(
      'x',
      selectionAnchorOffset: 1,
      selectionExtentOffset: 1,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();

    final state = tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
    expect(state.suggestWidgetFrozenForTest, isTrue);
    expect(statusBar, findsOneWidget, reason: 'Frozen keeps the status bar');
  });

  testWidgets('toggleDetails expands the frozen list', (WidgetTester tester) async {
    final controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(
        quickSuggestionsDelay: 10,
        suggest: const MonacoSuggestOptions(showStatusBar: true),
      ),
    );
    addTearDown(controller.dispose);
    final service = CompletionService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _AlphaOnlyProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, completionService: service)),
    );
    await tester.pump();
    controller.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
    await tester.pump();

    controller.executeCommand(MonacoViewCommands.triggerSuggest);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();

    controller.applyTextInput(
      'x',
      selectionAnchorOffset: 1,
      selectionExtentOffset: 1,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();

    final state = tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
    expect(state.suggestWidgetFrozenForTest, isTrue);

    // `SuggestWidget.toggleDetails` (`suggestWidget.ts:727-741`) accepts
    // `State.Frozen` as an expandable state: the focused (still frozen) item
    // can show its details, and a second toggle hides them again.
    const ValueKey<String> detailsKey = ValueKey<String>(
      'monaco-suggest-details',
    );
    expect(find.byKey(detailsKey), findsNothing);
    expect(
      controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(detailsKey), findsOneWidget);
    expect(
      controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(detailsKey), findsNothing);
  });
}