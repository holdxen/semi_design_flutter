// Upstream-derived widget behaviour tests for the six remaining inline
// suggestion command ids (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
// * `controller/commands.ts`:
//   - `ToggleInlineCompletionShowCollapsed` (`toggleShowCollapsedId`):
//     precondition true; flips `editor.inlineSuggest.edits.showCollapsed`.
//     `InlineCompletionsModel.showCollapsed` is false for ghost text, so the
//     ghost rendering is untouched (the port has no inline edits).
//   - `ToggleAlwaysShowInlineSuggestionToolbar`
//     (`editor.action.inlineSuggest.toggleAlwaysShowToolbar`): flips
//     `editor.inlineSuggest.showToolbar` between `'always'` and `'onHover'`.
//   - `JumpToNextInlineEdit` (`jumpToNextInlineEditId`) and
//     `AcceptInlineCompletionAlternativeAction`
//     (`inlineSuggestCommitAlternativeActionId`): preconditions
//     `inlineEditVisible` / `inlineSuggestionAlternativeActionVisible &&
//     inlineEditVisible`; both act on inline-edit (NES) state only
//     (`InlineCompletionsModel.jump()` / `.accept(editor, true)`), which the
//     port does not have, so they are explicit no-ops that never accept or
//     cycle the ghost text.
//   - `DevExtractReproSample` (`editor.action.inlineSuggest.dev.extractRepro`):
//     precondition `inlineEditVisible || inlineSuggestionVisible`;
//     `InlineCompletionsModel.extractReproSample` +
//     `splitLines(JSON.stringify({ inlineCompletion }, null, 4))` wrapped in
//     `// <json> ... // </json>` and written to the clipboard as
//     `${documentValue}\n\n// <json>\n...\n// </json>\n`.
// * `model/renameSymbolProcessor.ts:436`: `renameSymbolCommandId` is an
//   internal `(source, renameRunnable)` command; the port has no runnable or
//   workspace-edit service, so it is registered with its upstream id and is
//   an explicit no-op.
import 'dart:convert' show JsonEncoder, jsonDecode;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _FixedProvider implements InlineCompletionProvider {
  _FixedProvider(this.items);

  final List<MonacoInlineCompletion> items;
  int calls = 0;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return InlineCompletionList(items: items);
  }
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

String? _ghostText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_ghostKey)).data;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

typedef _Mounted = ({
  MonacoEditorController controller,
  SemiCodeEditorStateOf state,
  _FixedProvider provider,
});

Future<_Mounted> _mount(
  WidgetTester tester, {
  required String text,
  required List<MonacoInlineCompletion> items,
  bool readOnly = false,
  MonacoInlineSuggestOptions? inlineSuggest,
  Map<String, Object?> extraOptions = const <String, Object?>{},
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: MonacoEditorOptions(
      readOnly: readOnly,
      inlineSuggest: inlineSuggest ?? MonacoInlineSuggestOptions.defaults,
      extraOptions: extraOptions,
    ),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final _FixedProvider provider = _FixedProvider(items);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: LanguageSelector.language('plaintext'),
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
  // Put the caret at the end of the text, like typing would.
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(1, text.length + 1)),
  ]);
  await tester.pump();
  final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
    find.byType(SemiCodeEditor),
  );
  return (controller: controller, state: state, provider: provider);
}

Future<void> _showGhost(WidgetTester tester, _Mounted mounted) async {
  mounted.controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

List<String> _clipboardWrites(List<MethodCall> calls) => <String>[
  for (final MethodCall call in calls)
    if (call.method == 'Clipboard.setData')
      (call.arguments as Map<Object?, Object?>)['text']! as String,
];

/// Extracts the JSON payload from the upstream repro sample format:
/// `<document>\n\n// <json>\n// ...\n// </json>\n`.
Map<String, Object?> _decodedReproJson(String repro) {
  const String open = '// <json>\n';
  const String close = '\n// </json>\n';
  final int start = repro.indexOf(open) + open.length;
  final int end = repro.indexOf(close);
  final List<String> lines = repro.substring(start, end).split('\n').map((
    String line,
  ) {
    expect(line, startsWith('// '), reason: 'every JSON line is a comment');
    return line.substring(3);
  }).toList();
  return (jsonDecode(lines.join('\n')) as Map<String, Object?>);
}

void main() {
  final List<MethodCall> clipboardCalls = <MethodCall>[];

  setUp(() {
    clipboardCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            clipboardCalls.add(call);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('registration', () {
    testWidgets('all six ids are registered and executable while mounted', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'value = ',
        items: const <MonacoInlineCompletion>[
          MonacoInlineCompletion(insertText: '42;'),
        ],
      );
      for (final String id in <String>[
        MonacoViewCommands.inlineSuggestCommitAlternativeAction,
        MonacoViewCommands.inlineSuggestJump,
        MonacoViewCommands.inlineSuggestToggleShowCollapsed,
        MonacoViewCommands.inlineSuggestRenameSymbol,
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
        MonacoViewCommands.inlineSuggestDevExtractRepro,
      ]) {
        expect(
          mounted.controller.registeredCommandIds,
          contains(id),
          reason: id,
        );
        // Every id has a registered handler (`executeCommand` reports whether
        // a handler exists; the individual preconditions are asserted below).
        expect(mounted.controller.executeCommand(id), isTrue, reason: id);
      }
      // The metadata reaches the controller's registered command descriptors.
      expect(
        mounted.controller.commandMetadata.any(
          (MonacoCommandMetadata d) =>
              d.id == MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar &&
              d.title == '始终显示工具栏',
        ),
        isTrue,
      );
      expect(mounted.controller.value, 'value = ');
    });
  });

  group('toggleShowCollapsed', () {
    testWidgets(
      'flips editor.inlineSuggest.edits.showCollapsed and publishes its context key',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: '42;'),
          ],
          extraOptions: const <String, Object?>{'contextmenu': false},
        );
        final MonacoEditorController controller = mounted.controller;
        await _showGhost(tester, mounted);
        expect(_ghostText(tester), '42;');
        // Before the first toggle the dotted override is unset
        // (`optionValue` returns null); `_inlineEditsShowCollapsed` falls back
        // to `inlineSuggest.edits.showCollapsed`'s default (false), which the
        // published context key shows.
        expect(
          controller.options.optionValue('inlineSuggest.edits.showCollapsed'),
          isNot(true),
        );
        expect(
          mounted.state
              .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.edits.showCollapsed'],
          isFalse,
        );

        controller.executeCommand(
          MonacoViewCommands.inlineSuggestToggleShowCollapsed,
        );
        await _settle(tester);
        expect(
          controller.options.optionValue('inlineSuggest.edits.showCollapsed'),
          isTrue,
        );
        expect(
          mounted.state
              .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.edits.showCollapsed'],
          isTrue,
        );
        // The toggle merges into `extraOptions`; unrelated runtime overrides
        // survive.
        expect(controller.options.optionValue('contextmenu'), isFalse);
        // `InlineCompletionsModel.showCollapsed` is false for ghost text, so
        // the visible ghost text is untouched and no provider is re-queried.
        expect(find.byKey(_ghostKey), findsOneWidget);
        expect(_ghostText(tester), '42;');
        expect(mounted.provider.calls, 1);
        expect(controller.value, 'value = ');

        controller.executeCommand(
          MonacoViewCommands.inlineSuggestToggleShowCollapsed,
        );
        await _settle(tester);
        expect(
          controller.options.optionValue('inlineSuggest.edits.showCollapsed'),
          isFalse,
        );
        expect(
          mounted.state
              .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.edits.showCollapsed'],
          isFalse,
        );
        expect(_ghostText(tester), '42;');
      },
    );

    testWidgets(
      'precondition is true: works without a suggestion and read-only',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: '42;'),
          ],
          readOnly: true,
        );
        expect(find.byKey(_ghostKey), findsNothing);
        expect(
          mounted.controller.executeCommand(
            MonacoViewCommands.inlineSuggestToggleShowCollapsed,
          ),
          isTrue,
        );
        await _settle(tester);
        expect(
          mounted.controller.options.optionValue(
            'inlineSuggest.edits.showCollapsed',
          ),
          isTrue,
        );
        expect(mounted.controller.value, 'value = ');
      },
    );
  });

  group('toggleAlwaysShowToolbar', () {
    testWidgets('flips editor.inlineSuggest.showToolbar between onHover and always', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'value = ',
        items: const <MonacoInlineCompletion>[
          MonacoInlineCompletion(insertText: '42;'),
        ],
      );
      final MonacoEditorController controller = mounted.controller;
      await _showGhost(tester, mounted);
      expect(_ghostText(tester), '42;');
      expect(
        controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.onHover,
      );
      expect(
        (controller.options.optionValue('inlineSuggest')
            as Map<String, Object?>)['showToolbar'],
        'onHover',
      );
      expect(
        mounted.state
            .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.showToolbar'],
        'onHover',
      );

      controller.executeCommand(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      );
      await _settle(tester);
      expect(
        controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.always,
      );
      expect(
        (controller.options.optionValue('inlineSuggest')
            as Map<String, Object?>)['showToolbar'],
        'always',
      );
      expect(
        mounted.state
            .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.showToolbar'],
        'always',
      );
      // The port renders no hints toolbar yet; the ghost text and provider
      // call count are unchanged.
      expect(find.byKey(_ghostKey), findsOneWidget);
      expect(_ghostText(tester), '42;');
      expect(mounted.provider.calls, 1);

      controller.executeCommand(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      );
      await _settle(tester);
      expect(
        controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.onHover,
      );
      expect(
        mounted.state
            .inlineSuggestionContextKeysForTest()['config.editor.inlineSuggest.showToolbar'],
        'onHover',
      );
      expect(_ghostText(tester), '42;');
    });

    testWidgets('a non-always value goes to always (upstream ternary branch)', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'value = ',
        items: const <MonacoInlineCompletion>[
          MonacoInlineCompletion(insertText: '42;'),
        ],
        inlineSuggest: const MonacoInlineSuggestOptions(
          showToolbar: MonacoInlineSuggestShowToolbar.never,
        ),
      );
      expect(
        mounted.controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.never,
      );
      mounted.controller.executeCommand(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      );
      await _settle(tester);
      // `currentValue === 'always' ? 'onHover' : 'always'`.
      expect(
        mounted.controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.always,
      );
      // Undefined precondition: works on a read-only model too.
      mounted.controller.options = mounted.controller.options.copyWith(
        readOnly: true,
      );
      await _settle(tester);
      expect(
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
        ),
        isTrue,
      );
      await _settle(tester);
      expect(
        mounted.controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.onHover,
      );
    });
  });

  group('jump / commitAlternativeAction (inline-edit commands)', () {
    testWidgets(
      'jump is an explicit no-op with a visible ghost: no cursor move, no cycle',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'hell',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'alpha'),
            MonacoInlineCompletion(insertText: 'beta'),
          ],
        );
        final MonacoEditorController controller = mounted.controller;
        await _showGhost(tester, mounted);
        expect(_ghostText(tester), 'alpha');
        final Selection selection = controller.primarySelection;
        final Map<String, Object?> keys = mounted.state
            .inlineSuggestionContextKeysForTest();
        // View-published inline-edit keys are false: no NES state in the port.
        expect(keys['inlineEditVisible'], isFalse);
        expect(keys['cursorAtInlineEdit'], isFalse);
        expect(keys['tabShouldJumpToInlineEdit'], isFalse);
        expect(keys['tabShouldAcceptInlineEdit'], isFalse);
        expect(keys['inInlineEditsPreviewEditor'], isFalse);

        controller.executeCommand(MonacoViewCommands.inlineSuggestJump);
        await _settle(tester);
        // `InlineCompletionsModel.jump` only runs for inlineEditState; with
        // ghost text the action never moves the cursor, accepts, hides or
        // cycles the suggestion.
        expect(controller.value, 'hell');
        expect(controller.primarySelection, selection);
        expect(find.byKey(_ghostKey), findsOneWidget);
        expect(_ghostText(tester), 'alpha');
        expect(mounted.provider.calls, 1);
      },
    );

    testWidgets(
      'commitAlternativeAction never accepts or cycles the ghost suggestion',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'hell',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: 'alpha'),
            MonacoInlineCompletion(insertText: 'beta'),
          ],
        );
        final MonacoEditorController controller = mounted.controller;
        await _showGhost(tester, mounted);
        final Map<String, Object?> keys = mounted.state
            .inlineSuggestionContextKeysForTest();
        expect(keys['inlineSuggestionAlternativeActionVisible'], isFalse);
        expect(keys['inlineEditVisible'], isFalse);

        controller.executeCommand(
          MonacoViewCommands.inlineSuggestCommitAlternativeAction,
        );
        await _settle(tester);
        // `accept(editor, true)` runs the inline edit's `alternativeAction`
        // command (e.g. rename); a ghost completion has no alternative action
        // and the port has no inline edits, so nothing happens — in particular
        // the ghost is not accepted and the candidate list is not cycled.
        expect(controller.value, 'hell');
        expect(find.byKey(_ghostKey), findsOneWidget);
        expect(_ghostText(tester), 'alpha');
        expect(mounted.provider.calls, 1);
      },
    );

    testWidgets('Tab with a ghost suggestion still commits, not jumps', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'hell',
        items: const <MonacoInlineCompletion>[
          MonacoInlineCompletion(insertText: 'alpha'),
        ],
      );
      await _showGhost(tester, mounted);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      // `inlineEditVisible` false -> jump/commitAlternativeAction stay
      // inactive; `inlineSuggest.commit` (Tab, weight 1200) wins.
      expect(mounted.controller.value, 'hellalpha');
      expect(find.byKey(_ghostKey), findsNothing);
    });
  });

  group('renameSymbol', () {
    testWidgets(
      'is a registered explicit no-op: no rename, no document edit, no clipboard write',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'let value = 1;',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: ' // suggested'),
          ],
        );
        final MonacoEditorController controller = mounted.controller;
        await _showGhost(tester, mounted);
        final Selection selection = controller.primarySelection;

        // The upstream handler receives `(source, renameRunnable)` and returns
        // silently when no valid runnable is supplied; the port has no
        // `RenameSymbolProcessor` / workspace-edit service, so it always takes
        // that branch. It stays registered under the upstream id and is
        // executable (no precondition) without touching the document.
        expect(
          controller.executeCommand(
            MonacoViewCommands.inlineSuggestRenameSymbol,
          ),
          isTrue,
        );
        expect(
          controller.executeCommand(
            MonacoViewCommands.inlineSuggestRenameSymbol,
            <Object?>['source', null],
          ),
          isTrue,
        );
        await _settle(tester);
        expect(controller.value, 'let value = 1;');
        expect(controller.primarySelection, selection);
        expect(find.byKey(_ghostKey), findsOneWidget);
        expect(_ghostText(tester), ' // suggested');
        expect(clipboardCalls, isEmpty);
      },
    );

    testWidgets('stays a no-op on a read-only model', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'let value = 1;',
        items: const <MonacoInlineCompletion>[],
        readOnly: true,
      );
      expect(
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestRenameSymbol,
        ),
        isTrue,
      );
      await _settle(tester);
      expect(mounted.controller.value, 'let value = 1;');
    });
  });

  group('dev.extractRepro', () {
    testWidgets(
      'writes the document and indented //-commented JSON source completion to the clipboard',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: '42;'),
          ],
        );
        await _showGhost(tester, mounted);
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestDevExtractRepro,
        );
        await _settle(tester);

        final List<String> writes = _clipboardWrites(clipboardCalls);
        expect(writes, hasLength(1));
        // `JSON.stringify({ inlineCompletion: repro.inlineCompletion }, null, 4)`
        // with each line prefixed by `// `.
        const String expected =
            'value = \n'
            '\n'
            '// <json>\n'
            '// {\n'
            '//     "inlineCompletion": {\n'
            '//         "insertText": "42;"\n'
            '//     }\n'
            '// }\n'
            '// </json>\n';
        expect(writes.single, expected);
        expect(_decodedReproJson(writes.single), <String, Object?>{
          'inlineCompletion': <String, Object?>{'insertText': '42;'},
        });
        // The command only reads state: document, ghost, cursor unchanged.
        expect(mounted.controller.value, 'value = ');
        expect(find.byKey(_ghostKey), findsOneWidget);
        expect(_ghostText(tester), '42;');
        expect(mounted.provider.calls, 1);
      },
    );

    testWidgets(
      'serializes range, filterText and suppressSuggestions when set',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: <MonacoInlineCompletion>[
            MonacoInlineCompletion(
              insertText: '42;',
              range: Range(1, 9, 1, 9),
              filterText: '4',
              suppressSuggestions: true,
            ),
          ],
        );
        await _showGhost(tester, mounted);
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestDevExtractRepro,
        );
        await _settle(tester);

        final List<String> writes = _clipboardWrites(clipboardCalls);
        expect(writes, hasLength(1));
        const String expected =
            'value = \n'
            '\n'
            '// <json>\n'
            '// {\n'
            '//     "inlineCompletion": {\n'
            '//         "insertText": "42;",\n'
            '//         "range": {\n'
            '//             "startLineNumber": 1,\n'
            '//             "startColumn": 9,\n'
            '//             "endLineNumber": 1,\n'
            '//             "endColumn": 9\n'
            '//         },\n'
            '//         "filterText": "4",\n'
            '//         "suppressSuggestions": true\n'
            '//     }\n'
            '// }\n'
            '// </json>\n';
        expect(writes.single, expected);
        expect(_decodedReproJson(writes.single), <String, Object?>{
          'inlineCompletion': <String, Object?>{
            'insertText': '42;',
            'range': <String, Object?>{
              'startLineNumber': 1,
              'startColumn': 9,
              'endLineNumber': 1,
              'endColumn': 9,
            },
            'filterText': '4',
            'suppressSuggestions': true,
          },
        });
      },
    );

    testWidgets(
      'precondition inlineEditVisible || inlineSuggestionVisible: no write without a ghost',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: const <MonacoInlineCompletion>[
            MonacoInlineCompletion(insertText: '42;'),
          ],
        );
        expect(find.byKey(_ghostKey), findsNothing);
        expect(
          mounted.state
              .inlineSuggestionContextKeysForTest()['inlineSuggestionVisible'],
          isFalse,
        );
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestDevExtractRepro,
        );
        await _settle(tester);
        expect(clipboardCalls, isEmpty);
        expect(mounted.provider.calls, 0);
      },
    );

    testWidgets(
      'with an empty completion list the command stays disabled (no ghost visible)',
      (WidgetTester tester) async {
        final _Mounted mounted = await _mount(
          tester,
          text: 'value = ',
          items: const <MonacoInlineCompletion>[],
        );
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestTrigger,
        );
        await _settle(tester);
        expect(find.byKey(_ghostKey), findsNothing);
        mounted.controller.executeCommand(
          MonacoViewCommands.inlineSuggestDevExtractRepro,
        );
        await _settle(tester);
        expect(clipboardCalls, isEmpty);
      },
    );
  });

  testWidgets('the JSON encoder format matches JSON.stringify(..., null, 4)', (
    WidgetTester tester,
  ) async {
    // Guards the expected literals above against the Dart encoder's spacing.
    const Map<String, Object?> value = <String, Object?>{
      'inlineCompletion': <String, Object?>{'insertText': '42;'},
    };
    expect(
      JsonEncoder.withIndent('    ').convert(value),
      '{\n'
      '    "inlineCompletion": {\n'
      '        "insertText": "42;"\n'
      '    }\n'
      '}',
    );
  });
}
