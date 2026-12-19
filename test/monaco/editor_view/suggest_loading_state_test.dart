// `SuggestWidget.State.Loading` (`suggestWidget.ts:57`): `showTriggered(auto,
// delay)` (`:540-550`) arms the loading state only for an *explicit* trigger
// (`_isAuto == false`), and `showSuggestions` clears it when the first model
// arrives. While loading the widget body is `Loading...` (`:107`,
// `:488-495`). This pins the port's loading overlay for an explicit
// `editor.action.triggerSuggest` whose provider answers late.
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

/// A provider whose answer a test completes by hand.
class _PendingCompletionProvider implements CompletionProvider {
  final Completer<CompletionList?> completer = Completer<CompletionList?>();

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) => completer.future;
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

Finder get _loading => find.byKey(
  const ValueKey<String>('monaco-suggest-loading'),
);

void main() {
  testWidgets('an explicit trigger shows Loading... until the provider answers', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(
      text: 'a',
      options: MonacoEditorOptions(quickSuggestionsDelay: 100),
    );
    addTearDown(controller.dispose);
    final provider = _PendingCompletionProvider();
    final service = CompletionService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, completionService: service)),
    );
    await tester.pump();
    controller.setSelections(<Selection>[Selection.collapsed(const Position(1, 2))]);
    await tester.pump();

    // Explicit trigger (`auto == false`): `showTriggered` arms the loading
    // state after the delay.
    expect(controller.executeCommand(MonacoViewCommands.triggerSuggest), isTrue);
    await tester.pump();
    expect(_loading, findsNothing, reason: 'not yet: the delay has not elapsed');
    await tester.pump(const Duration(milliseconds: 150));
    expect(_loading, findsOneWidget, reason: 'Loading... while the provider runs');
    expect(find.text('Loading...'), findsOneWidget);

    // `showSuggestions` clears the loading state once the model arrives.
    provider.completer.complete(
      CompletionList(items: <CompletionItem>[CompletionItem(label: 'alpha')]),
    );
    await tester.pump();
    await tester.pump();
    expect(_loading, findsNothing);
  });
}
