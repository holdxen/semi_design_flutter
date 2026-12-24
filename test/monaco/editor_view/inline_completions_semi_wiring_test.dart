// Upstream-derived host-wiring tests for the F-32 provider details in
// `SemiCodeEditor` (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `model/inlineCompletionsModel.ts:528-546`: `_inlineSuggestionItems`
//     filters with `completion.isVisible(this.textModel, cursorPosition)`;
//     `:581-587` counts the visible items.
//   * `model/inlineCompletionsModel.ts:575-577`: `activeCommands` is the
//     selected item's source list `commands` (`InlineCompletions.commands`);
//     `:754-756`: `warning` is the selected item's `warning`.
//   * `model/inlineCompletionsSource.ts:165-174`: `UpdateRequest.satisfies` —
//     a cached explicit request answers both explicit and automatic incoming
//     requests at the same position / version / providers; a cached automatic
//     request does not answer an explicit one (`fetch` refetches); an
//     identical in-flight request is joined.
//   * `model/inlineSuggestionItem.ts:117`: the provider `warning` comes from
//     the selected item; a remainder re-derived after typing / partial accept
//     copies it from the provider item (`withEdit`).
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:283-308`: provider commands
//     become extra dropdown actions executed with their arguments; the warning
//     node renders the message.
//
// Host wiring under test: `_requestInlineCompletion` builds the
// `InlineCompletionUpdateRequest` from the primary position, trigger kind,
// model version and provider set; the satisfies guard runs before
// `_inlineRequest` / the token are touched; only visible candidates are stored,
// cycled and counted; `_inlineCompletionCommands` / `_inlineCompletionLastRequest`
// are stored and cleared; `_syncInlineHintsModel` calls
// `updateSelectionDetails(item:, listCommands:)` on every state write; derived
// remainders drop the list commands and copy the warning.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_completions_hints_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _ghostKey = ValueKey<String>('monaco-inline-completion');

const InlineCompletionWarning _warning = InlineCompletionWarning(
  message: 'No inline completions available.',
);

const InlineCompletionWarning _otherWarning = InlineCompletionWarning(
  message: 'This completion looks suspicious.',
);

const InlineCompletionCommand _listCommand = InlineCompletionCommand(
  id: 'inline.provider.explain',
  title: 'Explain This',
  tooltip: 'Ask the provider to explain',
  arguments: <Object?>[42, 'x'],
);

/// Answers [answer] with a full [InlineCompletionList] (items + list-level
/// commands) per trigger kind, recording every request.
class _InlineListProvider
    implements InlineCompletionProvider, InlineCompletionContextProvider {
  _InlineListProvider(this.answer);

  final InlineCompletionList Function(InlineCompletionTriggerKind kind) answer;
  final List<InlineCompletionTriggerKind> triggerKinds =
      <InlineCompletionTriggerKind>[];

  int get calls => triggerKinds.length;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) => provideInlineCompletionsWithContext(
    model,
    position,
    const InlineCompletionContext(),
    token,
  );

  @override
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  ) async {
    triggerKinds.add(context.triggerKind);
    return answer(context.triggerKind);
  }
}

_InlineListProvider _always(InlineCompletionList Function() list) =>
    _InlineListProvider((InlineCompletionTriggerKind _) => list());

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 800, height: 220, child: child),
    ),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<({MonacoEditorController controller, _InlineListProvider provider})>
_mount(
  WidgetTester tester, {
  required String text,
  required _InlineListProvider provider,
  Position? caret,
  MonacoInlineSuggestShowToolbar showToolbar =
      MonacoInlineSuggestShowToolbar.always,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: MonacoEditorOptions(
      inlineSuggest: MonacoInlineSuggestOptions(showToolbar: showToolbar),
    ),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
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
  controller.setSelections(<Selection>[
    Selection.collapsed(
      caret ?? Position(1, text.split('\n').first.length + 1),
    ),
  ]);
  await tester.pump();
  return (controller: controller, provider: provider);
}

Future<void> _trigger(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger),
    isTrue,
  );
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

Future<void> _showNext(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext),
    isTrue,
  );
  await _settle(tester);
}

Finder _action(String id) => find.byKey(InlineSuggestionHintsKeys.action(id));

String? _ghostText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_ghostKey)).data;

String _countLabel(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(InlineSuggestionHintsKeys.count)).data!;

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

InlineCompletionsHintsModel _model(WidgetTester tester) =>
    _state(tester).inlineHintsModelForTest;

/// Points the mouse at [position] via a real hover event.
Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  await tester.sendEventToBinding(
    TestPointer(1, PointerDeviceKind.mouse).hover(position),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _hoverGhost(WidgetTester tester) =>
    _hoverAt(tester, tester.getCenter(find.byKey(_ghostKey)));

void main() {
  group('visible candidate filtering (inlineCompletionsModel.ts:528-546)', () {
    testWidgets(
      'hidden candidates are filtered out of the list and the counter; '
      'cycling wraps the visible ones only',
      (WidgetTester tester) async {
        // Range [1,1)-[1,4) covers the typed "foo":
        //  * "foobar"/"foobaz" extend the model text -> visible;
        //  * "foo" over "foo" leaves an empty remainder after removing the
        //    common prefix -> hidden;
        //  * "fizz" does not extend the text before the cursor -> hidden.
        final _InlineListProvider provider = _always(
          () => InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(
                insertText: 'foobar',
                range: Range(1, 1, 1, 4),
              ),
              MonacoInlineCompletion(
                insertText: 'foo',
                range: Range(1, 1, 1, 4),
              ),
              MonacoInlineCompletion(
                insertText: 'fizz',
                range: Range(1, 1, 1, 4),
              ),
              MonacoInlineCompletion(
                insertText: 'foobaz',
                range: Range(1, 1, 1, 4),
              ),
            ],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'foo', provider: provider);
        await _trigger(tester, env.controller);

        expect(_ghostText(tester), 'foobar');
        final InlineCompletionsHintsModel model = _model(tester);
        // Four raw candidates, only two visible: 1/2, not 1/4.
        expect(model.suggestionItemCount, 2);
        expect(model.availableSuggestionCountLabel, '1/2');
        expect(_countLabel(tester), '1/2');

        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'foobaz');
        expect(model.suggestionItemCount, 2);
        expect(model.availableSuggestionCountLabel, '2/2');
        expect(model.selectedSuggestionIndex, 1);

        // Wraps over the two visible items only.
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'foobar');
        expect(model.availableSuggestionCountLabel, '1/2');
        expect(model.selectedSuggestionIndex, 0);

        // The hidden candidates were never selected; the list is cached.
        expect(env.provider.calls, 1);
      },
    );

    testWidgets(
      'an answer with only hidden candidates leaves no ghost and drops the '
      'cached list',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => InlineCompletionList(
            items: <MonacoInlineCompletion>[
              // Nothing left after the common prefix: hidden.
              MonacoInlineCompletion(
                insertText: 'foo',
                range: Range(1, 1, 1, 4),
              ),
            ],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'foo', provider: provider);
        expect(
          env.controller.executeCommand(
            MonacoViewCommands.inlineSuggestTrigger,
          ),
          isTrue,
        );
        await _settle(tester);
        expect(find.byKey(_ghostKey), findsNothing);
        final InlineCompletionsHintsModel model = _model(tester);
        expect(model.suggestionItemCount, 0);
        expect(model.suggestionCount, isNull);
        expect(model.warning, isNull);
        expect(model.extraCommands, isEmpty);

        // The cached list was dropped: the next trigger asks the providers
        // again (it is not answered by the empty previous request).
        expect(
          env.controller.executeCommand(
            MonacoViewCommands.inlineSuggestTrigger,
          ),
          isTrue,
        );
        await _settle(tester);
        expect(env.provider.calls, 2);
        expect(find.byKey(_ghostKey), findsNothing);
      },
    );
  });

  group('list-level commands (activeCommands: source list commands)', () {
    testWidgets(
      'list commands become active commands: shown in the more menu and '
      'executed with their arguments through the editor command registry',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'alpha'),
              MonacoInlineCompletion(insertText: 'beta'),
            ],
            commands: <InlineCompletionCommand>[_listCommand],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'a', provider: provider);
        final List<Object?> executed = <Object?>[];
        env.controller.registerCommand(
          'inline.provider.explain',
          (Object? argument) => executed.add(argument),
        );
        await _trigger(tester, env.controller);

        final InlineCompletionsHintsModel model = _model(tester);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);
        expect(
          model.secondaryActions
              .singleWhere(
                (InlineSuggestHintAction action) =>
                    action.kind == InlineSuggestHintActionKind.extra,
              )
              .id,
          'inline.provider.explain',
        );

        await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
        await _settle(tester);
        final Finder extra = _action('inline.provider.explain');
        expect(extra, findsOneWidget);
        expect(find.text('Explain This'), findsOneWidget);
        await tester.tap(extra);
        await _settle(tester);

        expect(executed, <Object?>[
          <Object?>[42, 'x'],
        ]);
        expect(model.dropDownVisible, isFalse);

        // The list stays the command source for every selected candidate
        // (activeCommands reads the selected item's source list).
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'beta');
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);
      },
    );
  });

  group('UpdateRequest.satisfies cache (inlineCompletionsSource.ts:165-174)', () {
    testWidgets(
      'onHover explicit trigger reuses a cached satisfying explicit list: no '
      'refetch and the selected index is preserved',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'alpha'),
              MonacoInlineCompletion(insertText: 'beta'),
            ],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(
          tester,
          text: 'he',
          provider: provider,
          showToolbar: MonacoInlineSuggestShowToolbar.onHover,
        );
        await _trigger(tester, env.controller);
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'beta');
        expect(_model(tester).selectedSuggestionIndex, 1);
        expect(env.provider.calls, 1);
        expect(env.provider.triggerKinds, <InlineCompletionTriggerKind>[
          InlineCompletionTriggerKind.explicit,
        ]);

        // Hover rendering calls `model.triggerExplicitly()` unconditionally
        // (`hoverParticipant.ts:128-140`), but the cached explicit request
        // satisfies the new explicit request (same position, version,
        // providers): fetch returns immediately, the list and selected index
        // stay untouched.
        await _hoverGhost(tester);
        await _settle(tester);
        expect(env.provider.calls, 1);
        expect(env.provider.triggerKinds, <InlineCompletionTriggerKind>[
          InlineCompletionTriggerKind.explicit,
        ]);
        expect(_ghostText(tester), 'beta');
        expect(_model(tester).selectedSuggestionIndex, 1);
        expect(_countLabel(tester), '2/2');
        expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      },
    );

    testWidgets('a cached automatic list does not satisfy an explicit request: '
        'providers are refetched and the explicit list starts at index 0', (
      WidgetTester tester,
    ) async {
      final _InlineListProvider provider = _InlineListProvider((
        InlineCompletionTriggerKind kind,
      ) {
        return InlineCompletionList(
          items: <MonacoInlineCompletion>[
            for (final String text
                in kind == InlineCompletionTriggerKind.automatic
                    ? <String>['one', 'two']
                    : <String>['uno', 'dos'])
              MonacoInlineCompletion(insertText: text),
          ],
        );
      });
      final ({MonacoEditorController controller, _InlineListProvider provider})
      env = await _mount(tester, text: 'x', provider: provider);

      // Type "xy": the automatic request (150 ms debounce) answers with
      // "one"/"two". The always toolbar then triggers explicit because
      // `lastTriggerKind` is Automatic; the cached automatic request fails
      // `satisfies` for the explicit incoming request -> refetch with
      // Explicit, new list starts at index 0.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'xy',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await _settle(tester);

      expect(env.provider.triggerKinds, <InlineCompletionTriggerKind>[
        InlineCompletionTriggerKind.automatic,
        InlineCompletionTriggerKind.explicit,
      ]);
      expect(_ghostText(tester), 'uno');
      expect(_model(tester).selectedSuggestionIndex, 0);
      expect(_countLabel(tester), '1/2');
    });

    testWidgets(
      'a cached explicit list answers a later automatic request at the same '
      'position/version: no refetch and the selected index is kept',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'alpha'),
              MonacoInlineCompletion(insertText: 'beta'),
            ],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'he', provider: provider);
        await _trigger(tester, env.controller);
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'beta');
        expect(env.provider.calls, 1);

        // `other.context.triggerKind === Automatic` is true and the cached
        // request is Explicit: `target?.request?.satisfies(request)` accepts
        // the automatic incoming request without asking the providers.
        await _state(tester).requestInlineCompletionForTest();
        await _settle(tester);
        expect(env.provider.calls, 1);
        expect(env.provider.triggerKinds, <InlineCompletionTriggerKind>[
          InlineCompletionTriggerKind.explicit,
        ]);
        expect(_ghostText(tester), 'beta');
        expect(_model(tester).selectedSuggestionIndex, 1);
        expect(_countLabel(tester), '2/2');

        // The guard runs before `++_inlineRequest`: an in-flight explicit
        // request is not cancelled/superseded by the automatic call above.
        // (A new explicit request at the same state is likewise answered from
        // the cache.)
        await _state(tester).requestInlineCompletionForTest(explicit: true);
        await _settle(tester);
        expect(env.provider.calls, 1);
        expect(_ghostText(tester), 'beta');
      },
    );

    testWidgets(
      'a fresh model version invalidates the cached explicit list: the next '
      'explicit trigger refetches',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _InlineListProvider((
          InlineCompletionTriggerKind kind,
        ) {
          return InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(
                insertText: kind == InlineCompletionTriggerKind.automatic
                    ? ' world'
                    : ' there',
              ),
            ],
          );
        });
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'hell', provider: provider);
        await _trigger(tester, env.controller);
        expect(_ghostText(tester), ' there');
        expect(env.provider.calls, 1);

        // Typing invalidates the list (`versionId` differs); consume the ghost
        // through the automatic path then trigger explicitly again.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'hello',
            selection: TextSelection.collapsed(offset: 5),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        await _settle(tester);
        expect(env.provider.calls, 1);

        await _trigger(tester, env.controller);
        expect(env.provider.calls, 2);
        expect(
          env.provider.triggerKinds.last,
          InlineCompletionTriggerKind.explicit,
        );
        expect(_ghostText(tester), ' there');
      },
    );
  });

  group('derived remainders (typing / partial accept)', () {
    testWidgets(
      'typing part of a warned ghost copies the warning to the remainder and '
      'drops the list commands',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: ' world', warning: _warning),
            ],
            commands: <InlineCompletionCommand>[_listCommand],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'hello', provider: provider);
        await _trigger(tester, env.controller);
        final InlineCompletionsHintsModel model = _model(tester);
        expect(_ghostText(tester), ' world');
        expect(model.warning, _warning);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);

        // Type the leading space: consumed from the ghost -> remainder "world".
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'hello ',
            selection: TextSelection.collapsed(offset: 6),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        await _settle(tester);

        expect(env.controller.value, 'hello ');
        expect(_ghostText(tester), 'world');
        // `withEdit` re-derives the item from the same provider source: the
        // warning is copied. The candidate list is no longer current, so the
        // list-level commands are dropped.
        expect(model.warning, _warning);
        expect(model.extraCommands, isEmpty);
        expect(env.provider.calls, 1);
      },
    );

    testWidgets(
      'partial accept (acceptNextWord) copies the warning to the remainder and '
      'drops the list commands',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'foo bar', warning: _warning),
            ],
            commands: <InlineCompletionCommand>[_listCommand],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'x', provider: provider);
        await _trigger(tester, env.controller);
        final InlineCompletionsHintsModel model = _model(tester);
        expect(_ghostText(tester), 'foo bar');
        expect(model.warning, _warning);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);

        expect(
          env.controller.executeCommand(
            MonacoViewCommands.inlineSuggestAcceptNextWord,
          ),
          isTrue,
        );
        await _settle(tester);

        expect(env.controller.value, 'xfoo');
        expect(_ghostText(tester), ' bar');
        expect(model.warning, _warning);
        expect(model.extraCommands, isEmpty);
        expect(env.provider.calls, 1);
      },
    );
  });

  group('selection details in the hints model (updateSelectionDetails)', () {
    testWidgets(
      'warning follows the selected candidate while list commands stay; hide '
      'clears both',
      (WidgetTester tester) async {
        final _InlineListProvider provider = _always(
          () => const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'alpha', warning: _warning),
              MonacoInlineCompletion(insertText: 'beta'),
            ],
            commands: <InlineCompletionCommand>[_listCommand],
          ),
        );
        final ({
          MonacoEditorController controller,
          _InlineListProvider provider,
        })
        env = await _mount(tester, text: 'he', provider: provider);
        await _trigger(tester, env.controller);
        final InlineCompletionsHintsModel model = _model(tester);
        expect(model.warning, _warning);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);
        expect(find.byKey(InlineSuggestionHintsKeys.warning), findsOneWidget);
        expect(find.text('No inline completions available.'), findsOneWidget);

        // Selecting the plain candidate: warning cleared, list commands stay
        // (activeCommands comes from the source list, not the item).
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'beta');
        expect(model.selectedSuggestionIndex, 1);
        expect(model.warning, isNull);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);
        expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);
        expect(_countLabel(tester), '2/2');

        // Back to the warned candidate: the warning is restored.
        await _showNext(tester, env.controller);
        expect(_ghostText(tester), 'alpha');
        expect(model.warning, _warning);
        expect(model.extraCommands, const <InlineCompletionCommand>[
          _listCommand,
        ]);
        expect(find.byKey(InlineSuggestionHintsKeys.warning), findsOneWidget);

        // No selected candidate after hide: both provider-derived values clear.
        expect(
          env.controller.executeCommand(MonacoViewCommands.inlineSuggestHide),
          isTrue,
        );
        await _settle(tester);
        expect(model.warning, isNull);
        expect(model.extraCommands, isEmpty);
        expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);
        expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
        expect(model.secondaryActions, hasLength(2));
      },
    );

    testWidgets('one state write (showNext) syncs the anchor, count, warning and commands '
        'together in a single editor sync', (WidgetTester tester) async {
      final _InlineListProvider provider = _always(
        () => const InlineCompletionList(
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'alpha', warning: _warning),
            MonacoInlineCompletion(insertText: 'beta', warning: _otherWarning),
            MonacoInlineCompletion(insertText: 'gamma'),
          ],
          commands: <InlineCompletionCommand>[_listCommand],
        ),
      );
      final ({MonacoEditorController controller, _InlineListProvider provider})
      env = await _mount(tester, text: 'he', provider: provider);
      await _trigger(tester, env.controller);
      final InlineCompletionsHintsModel model = _model(tester);
      expect(model.warning, _warning);
      expect(model.extraCommands, const <InlineCompletionCommand>[
        _listCommand,
      ]);
      expect(_countLabel(tester), '1/3');

      // Selecting the next candidate is one state write; `_syncInlineHintsModel`
      // feeds the anchor, counts and selection details in that same sync.
      expect(
        env.controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext),
        isTrue,
      );
      await tester.pump();

      expect(_ghostText(tester), 'beta');
      expect(model.position, const InlineHintPosition(1, 3));
      expect(model.selectedSuggestionIndex, 1);
      expect(model.availableSuggestionCountLabel, '2/3');
      expect(model.warning, _otherWarning);
      expect(model.extraCommands, const <InlineCompletionCommand>[
        _listCommand,
      ]);
      expect(env.provider.calls, 1);

      // A warning change must not schedule another provider request.
      await _settle(tester);
      expect(env.provider.calls, 1);
    });
  });
}
