// `SuggestWidget.State.Empty` (`suggestWidget.ts:57-59`): `showSuggestions`
// enters it when the model has no visible items and the trigger was explicit
// (`isAuto == false`; an automatic trigger hides instead, `:573-577`). The
// widget then shows `No suggestions.` (`NO_SUGGESTIONS_MESSAGE`, `:108`,
// `:498-506`). This pins the port's empty state for an explicit trigger whose
// provider answers with no items.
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

class _EmptyCompletionProvider implements CompletionProvider {
  _EmptyCompletionProvider(this.delay);

  final Duration delay;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    await Future<void>.delayed(delay);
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

Finder get _empty => find.byKey(
  const ValueKey<String>('monaco-suggest-empty'),
);

void main() {
  testWidgets('an explicit trigger with no items shows No suggestions.', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(
      text: 'a',
      options: MonacoEditorOptions(quickSuggestionsDelay: 10),
    );
    addTearDown(controller.dispose);
    final service = CompletionService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _EmptyCompletionProvider(const Duration(milliseconds: 30)),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, completionService: service)),
    );
    await tester.pump();
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();

    expect(
      controller.executeCommand(MonacoViewCommands.triggerSuggest),
      isTrue,
    );
    await tester.pump();
    // Let the provider answer with no items.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(_empty, findsOneWidget);
    expect(find.text('No suggestions.'), findsOneWidget);
  });
}
