// Upstream-derived tests for feeding the hints toolbar from the provider API
// (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `model/inlineCompletionsModel.ts:575-577`:
//     `activeCommands = selectedInlineCompletion?.source.inlineSuggestions.commands ?? []`
//     — list-level `InlineCompletions.commands`.
//   * `model/inlineCompletionsModel.ts:754-756`:
//     `warning = inlineCompletionState?.inlineSuggestion?.warning`
//     — the selected item's `InlineCompletion.warning`
//     (`model/inlineSuggestionItem.ts:117`).
//   * `model/inlineCompletionsModel.ts:528-546`: the visible candidates filter
//     (`inlineCompletionIsVisible.ts`); `:581-587` count over visible items.
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:283-308`: provider
//     `activeCommands` become extra dropdown actions after a separator; the
//     warning node renders the message.
//
// The host (SemiCodeEditor) does not call the new helpers yet — these tests
// exercise the model-level wiring the host can adopt:
//   `updateSelectionDetails(item:, listCommands:)` +
//   `inlineCompletionVisibleItems(...)` + `InlineCompletionService.
//   provideCompletionsList`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_completions_hints_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const InlineGhostTextHintAnchor _anchor = InlineGhostTextHintAnchor(
  lineNumber: 1,
  firstColumn: 4,
);

const InlineCompletionWarning _warning = InlineCompletionWarning(
  message: 'No inline completions available.',
);

const InlineCompletionCommand _listCommand = InlineCompletionCommand(
  id: 'inline.provider.explain',
  title: 'Explain This',
  tooltip: 'Ask the provider to explain',
  arguments: <Object?>[42, 'x'],
);

final MonacoInlineCompletion _warnedItem = MonacoInlineCompletion(
  insertText: 'foobaz',
  range: Range(1, 1, 1, 4),
  warning: _warning,
);

final MonacoInlineCompletion _plainItem = MonacoInlineCompletion(
  insertText: 'foobar',
  range: Range(1, 1, 1, 4),
);

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 700, height: 380, child: child),
  ),
);

/// Owns the model's timer subscriptions for the lifetime of the mounted test
/// tree (the test binding unmounts the tree before checking for pending
/// timers, so dispose the model there).
class _ModelOwner extends StatefulWidget {
  const _ModelOwner({required this.model, required this.child});

  final InlineCompletionsHintsModel model;
  final Widget child;

  @override
  State<_ModelOwner> createState() => _ModelOwnerState();
}

class _ModelOwnerState extends State<_ModelOwner> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

InlineCompletionsHintsModel _model({
  MonacoInlineSuggestShowToolbar showToolbar =
      MonacoInlineSuggestShowToolbar.always,
  InlineSuggestHintsCommandHandler? onExecuteCommand,
  void Function()? onRelayout,
}) {
  return InlineCompletionsHintsModel(
    showToolbar: showToolbar,
    onExecuteCommand: onExecuteCommand,
    onRelayout: onRelayout,
  );
}

Future<void> _mount(
  WidgetTester tester,
  InlineCompletionsHintsModel model,
) async {
  await tester.pumpWidget(
    _host(
      _ModelOwner(
        model: model,
        child: InlineCompletionsHintsWidget(model: model),
      ),
    ),
  );
}

void _showAlwaysToolbar(InlineCompletionsHintsModel model, {int count = 1}) {
  model.updateGhostText(_anchor);
  model.updateCompletions(
    lastTriggerKind: InlineCompletionTriggerKind.explicit,
    itemCount: count,
    selectedIndex: 0,
  );
}

class _Provider implements InlineCompletionProvider {
  _Provider(this.list);
  final InlineCompletionList list;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => list;
}

void main() {
  group('InlineCompletionsHintsModel.updateSelectionDetails', () {
    test('feeds warning from the selected item and extra commands from the '
        'source list (activeCommands)', () {
      final InlineCompletionsHintsModel model = _model();
      expect(model.warning, isNull);
      expect(model.extraCommands, isEmpty);
      expect(model.secondaryActions, hasLength(2));

      model.updateSelectionDetails(
        item: _warnedItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(model.warning, _warning);
      expect(model.extraCommands, const <InlineCompletionCommand>[
        _listCommand,
      ]);
      final List<InlineSuggestHintAction> secondary = model.secondaryActions;
      // Accept Line, Always Show Toolbar, separator, provider command.
      expect(secondary, hasLength(4));
      expect(secondary[2].isSeparator, isTrue);
      expect(secondary[3].kind, InlineSuggestHintActionKind.extra);
      expect(secondary[3].id, 'inline.provider.explain');
      expect(secondary[3].label, 'Explain This');
      expect(secondary[3].tooltip, 'Ask the provider to explain');
      expect(secondary[3].arguments, <Object?>[42, 'x']);

      // Switching the selected candidate: the warning follows the item while
      // the list-level commands stay (activeCommands comes from the list).
      model.updateSelectionDetails(
        item: _plainItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(model.warning, isNull);
      expect(model.extraCommands, const <InlineCompletionCommand>[
        _listCommand,
      ]);

      // No selected completion clears both (selected?.source... ?? [] and
      // inlineSuggestion?.warning -> undefined).
      model.updateSelectionDetails(
        item: null,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(model.warning, isNull);
      expect(model.extraCommands, isEmpty);
      expect(model.secondaryActions, hasLength(2));
      model.dispose();
    });

    test('onRelayout fires when the warning changes through '
        'updateSelectionDetails', () {
      int relayouts = 0;
      final InlineCompletionsHintsModel model = _model(
        onRelayout: () => relayouts++,
      );
      expect(relayouts, 1); // construction autorun
      model.updateSelectionDetails(
        item: _warnedItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(relayouts, 2);
      // Same warning value again: no relayout.
      model.updateSelectionDetails(
        item: _warnedItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(relayouts, 2);
      // Warning removed: another relayout.
      model.updateSelectionDetails(
        item: _plainItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(relayouts, 3);
      model.dispose();
    });

    test('list commands never feed extra commands without a selected item', () {
      final InlineCompletionsHintsModel model = _model();
      model.updateSelectionDetails(
        item: null,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      expect(model.extraCommands, isEmpty);
      expect(model.secondaryActions, hasLength(2));
      model.dispose();
    });
  });

  group('provider -> service -> visible filter -> hints model', () {
    test('count uses visible candidates; item warning and list commands reach '
        'the hints model', () async {
      final InlineCompletionList providerList = InlineCompletionList(
        items: <MonacoInlineCompletion>[
          MonacoInlineCompletion(
            insertText: 'foobaz',
            range: Range(1, 1, 1, 4),
            warning: _warning,
          ),
          // "foo" over "foo" leaves nothing after removing the common prefix:
          // upstream's isVisible filter hides it.
          MonacoInlineCompletion(insertText: 'foo', range: Range(1, 1, 1, 4)),
        ],
        commands: <InlineCompletionCommand>[_listCommand],
      );
      final InlineCompletionService service = InlineCompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(providerList),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
      );
      const Position cursor = Position(1, 4);

      final InlineCompletionList? list = await service.provideCompletionsList(
        controller: controller,
        position: cursor,
      );
      expect(list, same(providerList));
      expect(list!.items.length, 2);

      final List<MonacoInlineCompletion> visible = inlineCompletionVisibleItems(
        list.items,
        controller.model,
        cursor,
      );
      expect(visible, hasLength(1));
      expect(visible.single.insertText, 'foobaz');

      final InlineCompletionsHintsModel model = _model();
      _showAlwaysToolbar(model, count: visible.length);
      model.updateSelectionDetails(
        item: visible.single,
        listCommands: list.commands,
      );
      // `inlineCompletionsCount = lastTriggerKind === Explicit ? visible
      // items.length : undefined`: 1/1, not 1/2.
      expect(model.suggestionItemCount, 1);
      expect(model.suggestionCount, 1);
      expect(model.availableSuggestionCountLabel, '1/1');
      expect(model.warning, _warning);
      expect(model.extraCommands, hasLength(1));
      expect(model.extraCommands.single.id, 'inline.provider.explain');
      model.dispose();
      controller.dispose();
    });
  });

  group('widget rendering from provider-derived details', () {
    testWidgets('warning message and provider command render from '
        'updateSelectionDetails and the command executes with its arguments', (
      WidgetTester tester,
    ) async {
      final List<({String id, List<Object?> arguments})> calls =
          <({String id, List<Object?> arguments})>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add((id: id, arguments: arguments));
        },
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);

      model.updateSelectionDetails(
        item: _warnedItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.warning), findsOneWidget);
      expect(find.text('No inline completions available.'), findsOneWidget);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      final Finder extra = find.byKey(
        InlineSuggestionHintsKeys.action('inline.provider.explain'),
      );
      expect(extra, findsOneWidget);
      await tester.tap(extra);
      await tester.pump();
      expect(calls, hasLength(1));
      expect(calls.single.id, 'inline.provider.explain');
      expect(calls.single.arguments, <Object?>[42, 'x']);
      // Running an action closes the dropdown.
      expect(model.dropDownVisible, isFalse);

      // Selecting a candidate without a warning removes the warning node while
      // the list-level command stays available.
      model.updateSelectionDetails(
        item: _plainItem,
        listCommands: const <InlineCompletionCommand>[_listCommand],
      );
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);
      expect(model.extraCommands, hasLength(1));
    });
  });
}
