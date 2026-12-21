// Upstream-derived tests for `CompletionItem.command` post-accept execution
// (MON-F-56, wave 125).
//
// Reference: VS Code `bfbf12b35b9` (1.148.0) and Monaco 0.57
// `src/languages/features/common/lspLanguageFeatures.ts`.
//  * `editor/common/languages.ts:634` `CompletionItem.command?: Command`;
//    `:2225-2230` `Command { id, title, tooltip?, arguments? }`.
//  * `contrib/suggest/browser/suggestController.ts:436-457`: the insert runs
//    first (snippet controller + `pushUndoStop`), then
//  * `:459-463`: `item.completion.command.id === TriggerSuggestAction.id`
//    (`editor.action.triggerSuggest`, `:798`) re-triggers the suggest model
//    with `{ auto: true, retrigger: true }` — it is NOT dispatched to the
//    command service;
//  * `:464-471`: every other command runs through
//    `commandService.executeCommand(id, ...arguments)` after the insert.
//  * Monaco `CompletionAdapter.toCommand` (`lspLanguageFeatures.ts:385-388`)
//    preserves `{ id, title, arguments }` for `editor.action.triggerSuggest`;
//    the port's adapters keep the full typed command so generic commands from
//    JSON contributions / LSP also reach this path.
//
// The retrigger uses the automatic (`auto: true`) request: an empty result
// hides the widget instead of showing the manual `No suggestions` empty state
// (`suggestModel.ts` / `suggestWidget.ts` State.Empty vs State.Hidden).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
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

/// A provider that answers each request from a script and records the request
/// count/positions, so a retrigger after accept is observable.
class _ScriptedProvider implements CompletionProvider {
  _ScriptedProvider(this.responses);

  final CompletionList? Function(int request) responses;
  int requests = 0;
  final List<Position> positions = <Position>[];

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    positions.add(position);
    final int index = requests++;
    return responses(index);
  }
}

/// A provider that adds a post-accept command from `resolveCompletionItem`.
class _ResolvingProvider
    implements CompletionProvider, CompletionItemResolveProvider {
  int resolveCalls = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    return CompletionList(
      items: <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'A',
          kind: CompletionItemKind.value,
          range: Range(1, 1, 1, 2),
        ),
      ],
    );
  }

  @override
  Future<CompletionItem?> resolveCompletionItem(
    Document model,
    CompletionItem item,
    CancellationToken token,
  ) async {
    resolveCalls++;
    return CompletionItem(
      label: item.label,
      command: const MonacoCommand(
        id: 'test.resolved.cmd',
        title: 'Resolved command',
      ),
    );
  }
}

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
  _ScriptedProvider provider,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required String text,
  required Selection selection,
  required CompletionList? Function(int request) responses,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
    ),
  );
  controller.setSelections(<Selection>[selection]);
  final _ScriptedProvider provider = _ScriptedProvider(responses);
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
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
    provider: provider,
  );
}

Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _acceptAndSettle(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
  // The retrigger request/response and the rebuild are asynchronous.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
  await tester.pump();
}

CompletionItem _item({
  required String label,
  required String insertText,
  Range? range,
  int insertTextRules = CompletionItemInsertTextRule.none,
  List<MonacoTextEdit> additionalTextEdits = const <MonacoTextEdit>[],
  MonacoCommand? command,
}) {
  return CompletionItem(
    label: label,
    insertText: insertText,
    kind: CompletionItemKind.value,
    range: range,
    insertTextRules: insertTextRules,
    additionalTextEdits: additionalTextEdits,
    command: command,
  );
}

const MonacoCommand _triggerSuggestCommand = MonacoCommand(
  id: 'editor.action.triggerSuggest',
  title: 'Suggest',
);

void main() {
  testWidgets('triggerSuggest command re-triggers suggestions after accept', (
    WidgetTester tester,
  ) async {
    // `suggestController.ts:459-463`: the command is not sent to the command
    // service; `model.trigger({ auto: true, retrigger: true })` opens a new
    // suggest session at the post-insert caret. Like the JSON `"role": $1`
    // template, the accepted text ends with a space so the leading word at
    // the caret is empty and the new list (`beta`) filters in.
    final _Harness harness = await _mount(
      tester,
      text: 'a',
      selection: Selection.collapsed(const Position(1, 2)),
      responses: (int request) {
        if (request == 0) {
          return CompletionList(
            items: <CompletionItem>[
              _item(
                label: 'alpha',
                insertText: 'A ',
                range: Range(1, 1, 1, 2),
                command: _triggerSuggestCommand,
              ),
            ],
          );
        }
        return CompletionList(
          items: <CompletionItem>[
            _item(label: 'beta', insertText: 'B', range: Range(1, 3, 1, 3)),
          ],
        );
      },
    );
    expect(harness.provider.requests, 0);
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(harness.provider.requests, 1);

    await _acceptAndSettle(tester);

    expect(harness.controller.value, 'A ');
    // The retrigger ran a second provide pass at the caret after the insert.
    expect(harness.provider.requests, 2);
    expect(harness.provider.positions[1], const Position(1, 3));
    expect(_suggestWidget, findsOneWidget);
    expect(harness.state.suggestFocusedItemForTest()?.label, 'beta');

    // The retrigger is `auto: true`: accepting the second item still inserts
    // its text and closes the widget (no command on it).
    await _acceptAndSettle(tester);
    expect(harness.controller.value, 'A B');
    expect(_suggestWidget, findsNothing);
  });

  testWidgets(
    'a retrigger with no suggestions is an automatic empty result (hides)',
    (WidgetTester tester) async {
      // `model.trigger({ auto: true, retrigger: true })`: an automatic suggest
      // with no items goes to `State.Hidden`, not the manual `State.Empty`
      // (`No suggestions.`).
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(const Position(1, 2)),
        responses: (int request) {
          if (request == 0) {
            return CompletionList(
              items: <CompletionItem>[
                _item(
                  label: 'alpha',
                  insertText: 'A ',
                  range: Range(1, 1, 1, 2),
                  command: _triggerSuggestCommand,
                ),
              ],
            );
          }
          return null;
        },
      );
      await _triggerSuggest(tester);
      await _acceptAndSettle(tester);
      expect(harness.controller.value, 'A ');
      expect(harness.provider.requests, 2);
      expect(_suggestWidget, findsNothing);
      expect(harness.state.suggestFocusedItemForTest(), isNull);
    },
  );

  testWidgets('generic command runs after the insert with its arguments', (
    WidgetTester tester,
  ) async {
    // `suggestController.ts:464-471`: the command runs after the insert, so
    // the handler observes the inserted text. The port's command handlers
    // take one argument, so several arguments are passed as the list
    // (the `_executeInlayHintCommand` / `_runCodeLensCommand` convention).
    final _Harness harness = await _mount(
      tester,
      text: 'a',
      selection: Selection.collapsed(const Position(1, 2)),
      responses: (int request) => CompletionList(
        items: <CompletionItem>[
          _item(
            label: 'alpha',
            insertText: 'A',
            range: Range(1, 1, 1, 2),
            command: const MonacoCommand(
              id: 'test.completion.cmd',
              title: 'Run after accept',
              arguments: <Object?>[1, 'two'],
            ),
          ),
        ],
      ),
    );
    final List<Object?> seen = <Object?>[];
    final List<String> valueAtCommand = <String>[];
    harness.controller.registerCommand('test.completion.cmd', (
      Object? argument,
    ) {
      seen.add(argument);
      valueAtCommand.add(harness.controller.value);
    });
    await _triggerSuggest(tester);
    await _acceptAndSettle(tester);
    expect(harness.controller.value, 'A');
    expect(seen, hasLength(1));
    expect(seen.single, <Object?>[1, 'two']);
    // The insert happened before the command ran.
    expect(valueAtCommand.single, 'A');
  });

  testWidgets(
    'a single command argument is passed as-is and no arguments as null',
    (WidgetTester tester) async {
      // `executeCommand(id, ...arguments)`: one argument reaches the port's
      // single-argument handler directly; zero arguments passes null.
      Future<Object?> acceptWith(
        List<Object?> arguments, {
        required String id,
      }) async {
        final _Harness harness = await _mount(
          tester,
          text: 'a',
          selection: Selection.collapsed(const Position(1, 2)),
          responses: (int request) => CompletionList(
            items: <CompletionItem>[
              _item(
                label: 'alpha',
                insertText: 'A',
                range: Range(1, 1, 1, 2),
                command: MonacoCommand(
                  id: id,
                  title: 'Run after accept',
                  arguments: arguments,
                ),
              ),
            ],
          ),
        );
        Object? seen = 'not-called';
        harness.controller.registerCommand(id, (Object? argument) {
          seen = argument;
        });
        await _triggerSuggest(tester);
        await _acceptAndSettle(tester);
        expect(harness.controller.value, 'A');
        // Unmount before the next mount in the same test.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        return seen;
      }

      expect(await acceptWith(<Object?>[42], id: 'test.single'), 42);
      expect(await acceptWith(const <Object?>[], id: 'test.none'), isNull);
    },
  );

  testWidgets(
    'generic command runs after a snippet insert (placeholders expanded)',
    (WidgetTester tester) async {
      // `suggestController.ts:436-457`: `snippetController.insert` runs first,
      // then `:459-471` executes the command. The snippet `foo($1)` is already
      // expanded to `foo()` when the handler observes the model.
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(const Position(1, 2)),
        responses: (int request) => CompletionList(
          items: <CompletionItem>[
            _item(
              label: 'alpha',
              insertText: r'foo($1)',
              range: Range(1, 1, 1, 2),
              insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
              command: const MonacoCommand(
                id: 'test.snippet.cmd',
                title: 'Run after snippet',
              ),
            ),
          ],
        ),
      );
      final List<String> observed = <String>[];
      harness.controller.registerCommand('test.snippet.cmd', (
        Object? argument,
      ) {
        observed.add(harness.controller.value);
        expect(argument, isNull);
      });
      await _triggerSuggest(tester);
      await _acceptAndSettle(tester);
      expect(harness.controller.value, 'foo()');
      expect(observed, <String>['foo()']);
    },
  );

  testWidgets(
    'generic command runs after additionalTextEdits and the main insert',
    (WidgetTester tester) async {
      // The additional-edits path returns early from the insert choreography
      // upstream only in the sense that edits precede the insert; the command
      // still runs after both (`suggestController.ts:354-377, 459-471`).
      final _Harness harness = await _mount(
        tester,
        text: 'a b',
        selection: Selection.collapsed(const Position(1, 2)),
        responses: (int request) => CompletionList(
          items: <CompletionItem>[
            _item(
              label: 'alpha',
              insertText: 'LONG',
              range: Range(1, 1, 1, 2),
              additionalTextEdits: <MonacoTextEdit>[
                MonacoTextEdit(range: Range(1, 3, 1, 3), newText: '!'),
              ],
              command: const MonacoCommand(
                id: 'test.edits.cmd',
                title: 'Run after edits',
              ),
            ),
          ],
        ),
      );
      final List<String> observed = <String>[];
      harness.controller.registerCommand('test.edits.cmd', (Object? argument) {
        observed.add(harness.controller.value);
      });
      await _triggerSuggest(tester);
      await _acceptAndSettle(tester);
      expect(harness.controller.value, 'LONG !b');
      expect(observed, <String>['LONG !b']);
    },
  );

  testWidgets('a command added by resolveCompletionItem is used at accept', (
    WidgetTester tester,
  ) async {
    // Upstream `CompletionItem.resolve` does `Object.assign(completion,
    // value)` (`suggest.ts:147-149`), so a command supplied by the resolved
    // item replaces the initial one; the accept path then runs it.
    final _ResolvingProvider provider = _ResolvingProvider();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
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
    final List<String> observed = <String>[];
    controller.registerCommand('test.resolved.cmd', (Object? argument) {
      observed.add(controller.value);
    });
    await _triggerSuggest(tester);
    await tester.pump();
    await _acceptAndSettle(tester);
    expect(provider.resolveCalls, 1);
    expect(controller.value, 'A');
    expect(observed, <String>['A']);
  });

  testWidgets(
    'accepting a JSON property with the triggerSuggest command completes its '
    'value',
    (WidgetTester tester) async {
      // End-to-end JSON path: `jsonCompletion.js` attaches
      // `{title: 'Suggest', command: 'editor.action.triggerSuggest'}` to a
      // property whose insert text ends in `$1`; the adapter keeps it as
      // `CompletionItem.command` (`json_provider_bindings.dart`), the accept
      // path runs the insert (`"role": $1` -> `"role": `) and then re-triggers
      // suggestions (`suggestController.ts:459-463`), which asks the JSON
      // provider again at the post-insert caret and offers the enum values.
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'http://example.com/role-schema.json',
            fileMatch: const <String>['*.json'],
            schema: const <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'role': <String, Object?>{
                  'type': 'string',
                  'enum': <String>['admin', 'user'],
                },
              },
            },
          ),
        ],
      );
      final JsonCompletionProvider provider = JsonCompletionProvider(
        service,
        uri: 'file:///test.json',
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n  "ro"\n}',
        options: MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        ),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 6)),
      ]);
      final CompletionService completionService = CompletionService();
      completionService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            completionService: completionService,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );

      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      final CompletionItem? property = state.suggestFocusedItemForTest();
      expect(property?.label, 'role');
      expect(property?.command?.id, 'editor.action.triggerSuggest');

      await _acceptAndSettle(tester);

      expect(controller.value, '{\n  "role": \n}');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 11)),
      );
      // The retrigger opened the value list for the just-inserted property.
      expect(_suggestWidget, findsOneWidget);
      expect(
        state.suggestFocusedItemForTest()?.label,
        anyOf('"admin"', '"user"'),
      );
    },
  );
}
