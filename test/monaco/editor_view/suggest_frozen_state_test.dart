// `SuggestWidget.State.Frozen` (`suggestWidget.ts:61`, `:513-523`, `:564-566`)
// + `suggestModel.ts:818-826`: after typing filters every item out of a
// *manually* triggered session the widget freezes the previous completion model
// (the old list stays visible) instead of cancelling; an automatic trigger
// cancels instead (`suggestModel.ts:827-831`). This pins the port's frozen
// state.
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

/// Answers one item for the empty prefix and nothing otherwise, so typing
/// filters everything out.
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
        CompletionItem(label: 'alpha'),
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

Finder get _list => find.byKey(const ValueKey<String>('monaco-suggest'));

void main() {
  testWidgets('typing past a manual session freezes the previous list', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(quickSuggestionsDelay: 10),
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

    // Manual trigger with an empty prefix: one item.
    expect(controller.executeCommand(MonacoViewCommands.triggerSuggest), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();
    expect(_list, findsOneWidget);

    final state = tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
    expect(state.suggestWidgetFrozenForTest, isFalse);

    // Type a character: the provider now answers with nothing, so the model is
    // empty. A *manual* session freezes instead of hiding.
    controller.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
    controller.applyTextInput(
      'x',
      selectionAnchorOffset: 1,
      selectionExtentOffset: 1,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();

    expect(state.suggestWidgetFrozenForTest, isTrue);
    // The previous list is still on screen (`State.Frozen` keeps the model).
    expect(_list, findsOneWidget);
  });
}