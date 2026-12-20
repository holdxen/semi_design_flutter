// Upstream-derived behaviour tests for cycling through the candidates of an
// inline suggestion (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
// * `model/inlineCompletionsModel.ts:873-887`:
//
//   ```
//   private async _deltaSelectedInlineCompletionIndex(delta: 1 | -1) {
//       await this.triggerExplicitly();
//       const completions = this._inlineCompletionItems.get() || [];
//       if (completions.length > 0) {
//           const newIdx = (this.selectedInlineCompletionIndex.get() + delta + completions.length) % completions.length;
//           this._selectedInlineCompletionId.set(completions[newIdx].semanticId, undefined);
//       } else {
//           this._selectedInlineCompletionId.set(undefined, undefined);
//       }
//   }
//   ```
//
// * `controller/commands.ts` `ShowNextInlineSuggestionAction` /
//   `ShowPreviousInlineSuggestionAction`: ids
//   `editor.action.inlineSuggest.showNext` / `.showPrevious`, precondition
//   `writable && inlineSuggestionVisible` (an `EditorAction`'s precondition is
//   folded into its keybinding's `when` clause), Alt+] / Alt+[, weight 100.
// * `model/inlineCompletionsSource.ts:577-584` `UpdateRequest.satisfies`:
//   an explicit request is answered from the cached list only when that list
//   was itself fetched explicitly (`other Automatic || this Explicit`) for the
//   same position and model version; `:171-175` joins an update whose request
//   satisfies the new one instead of starting another.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Answers [answer] for the document text and trigger kind of each request,
/// records every request and can hold its answers behind [gate] to simulate
/// provider latency.
class _RecordingProvider
    implements InlineCompletionProvider, InlineCompletionContextProvider {
  _RecordingProvider(this.answer);

  final _Answer answer;

  final List<InlineCompletionTriggerKind> triggerKinds =
      <InlineCompletionTriggerKind>[];
  final List<String> documents = <String>[];
  Completer<void>? gate;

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
    final Completer<void>? pending = gate;
    if (pending != null) await pending.future;
    triggerKinds.add(context.triggerKind);
    documents.add(model.getValue());
    return InlineCompletionList(
      items: <MonacoInlineCompletion>[
        for (final String text in answer(model.getValue(), context.triggerKind))
          MonacoInlineCompletion(insertText: text),
      ],
    );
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

Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required String text,
  required _RecordingProvider provider,
  String languageId = 'plaintext',
  bool readOnly = false,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: LanguageSelector.language(languageId),
      provider: provider,
    );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        inlineCompletionService: service,
        extraKeybindings: extraKeybindings,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The ghost text is anchored at the caret, which starts on line 1 column 1;
  // put it at the end of the text like typing would.
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(1, text.length + 1)),
  ]);
  await tester.pump();
  return controller;
}

/// Types [text] (replacing the whole value) with the caret at its end.
Future<void> _type(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: TextRange.empty,
    ),
  );
  await _settle(tester);
}

/// Types [text] and lets the automatic trigger (debounced upstream and here)
/// show the ghost.
Future<void> _typeAndShowGhost(WidgetTester tester, String text) async {
  await _type(tester, text);
  await tester.pump(const Duration(milliseconds: 200));
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

/// Shows the first candidate through the explicit trigger action.
Future<void> _trigger(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

Future<void> _altKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await _settle(tester);
}

Future<void> _ctrlAltKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester);
}

Future<void> _ctrlKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester);
}

typedef _Answer = List<String> Function(
  String text,
  InlineCompletionTriggerKind kind,
);

_Answer _always(List<String> items) =>
    (String text, InlineCompletionTriggerKind kind) => items;

void main() {
  group('next / previous wrap around the candidates', () {
    testWidgets('Alt+] cycles forward and wraps to the first one', (
      WidgetTester tester,
    ) async {
      // `(0 + 1 + 3) % 3`, `(1 + 1 + 3) % 3`, `(2 + 1 + 3) % 3`.
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta', 'gamma']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);
      expect(_ghostText(tester), 'alpha');

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'beta');
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'gamma');
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'alpha');
      expect(controller.value, 'hell');
    });

    testWidgets('Alt+[ cycles backward and wraps to the last one', (
      WidgetTester tester,
    ) async {
      // `(0 - 1 + 3) % 3`, `(2 - 1 + 3) % 3`, `(1 - 1 + 3) % 3`.
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta', 'gamma']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);

      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(_ghostText(tester), 'gamma');
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(_ghostText(tester), 'beta');
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(_ghostText(tester), 'alpha');
    });

    testWidgets('a single candidate stays selected', (
      WidgetTester tester,
    ) async {
      // `(0 + 1 + 1) % 1` and `(0 - 1 + 1) % 1` both land on the only item.
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['only']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'only');
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(_ghostText(tester), 'only');
      expect(provider.calls, 1);
    });

    testWidgets('Tab accepts the selected candidate', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta', 'gamma']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'gamma');

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(controller.value, 'hellgamma');
      expect(find.byKey(_ghostKey), findsNothing);
    });
  });

  group('UpdateRequest.satisfies', () {
    testWidgets('an explicitly fetched list is not requested again', (
      WidgetTester tester,
    ) async {
      // `this.context.triggerKind === Explicit` for the same position and
      // version: `triggerExplicitly` resolves from the cache.
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta', 'gamma']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(provider.calls, 1);
      expect(provider.triggerKinds, <InlineCompletionTriggerKind>[
        InlineCompletionTriggerKind.explicit,
      ]);
    });

    testWidgets('an automatic ghost is requested again, explicitly', (
      WidgetTester tester,
    ) async {
      // `other.context.triggerKind === Automatic || this.context.triggerKind
      // === Explicit` is false for an automatic list: the providers are asked
      // with the explicit trigger kind, and the new list starts at index 0
      // before the delta is applied.
      final _RecordingProvider provider = _RecordingProvider(
        (String text, InlineCompletionTriggerKind kind) =>
            kind == InlineCompletionTriggerKind.automatic
            ? <String>['one', 'two', 'three']
            : <String>['uno', 'dos', 'tres'],
      );
      await _mount(tester, text: 'x', provider: provider);
      await _typeAndShowGhost(tester, 'xy');
      expect(_ghostText(tester), 'one');
      expect(provider.triggerKinds, <InlineCompletionTriggerKind>[
        InlineCompletionTriggerKind.automatic,
      ]);

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 2);
      expect(provider.triggerKinds.last, InlineCompletionTriggerKind.explicit);
      expect(provider.documents.last, 'xy');
      expect(_ghostText(tester), 'dos');

      // The list is now explicit: the next press is answered from it.
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 2);
      expect(_ghostText(tester), 'tres');
    });

    testWidgets('typing part of the ghost text invalidates the list', (
      WidgetTester tester,
    ) async {
      // The model version changed (`this.versionId === other.versionId` is
      // false), so the request goes to the providers again.
      final _RecordingProvider provider = _RecordingProvider(
        (String text, InlineCompletionTriggerKind kind) => text == 'hell'
            ? <String>['o world', 'o there']
            : <String>[' world', ' there'],
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'o there');
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(_ghostText(tester), 'o world');

      await _type(tester, 'hello');
      expect(_ghostText(tester), ' world');
      expect(provider.calls, 1);

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 2);
      expect(provider.documents, <String>['hell', 'hello']);
      expect(_ghostText(tester), ' there');
    });

    testWidgets('a partial accept invalidates the list', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        (String text, InlineCompletionTriggerKind kind) => text == 'x'
            ? <String>['foo bar', 'fizz']
            : <String>[' bar', ' again'],
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        provider: provider,
      );
      await _trigger(tester, controller);
      expect(_ghostText(tester), 'foo bar');

      await _ctrlKey(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.value, 'xfoo');
      expect(_ghostText(tester), ' bar');
      expect(provider.calls, 1);

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 2);
      expect(provider.documents, <String>['x', 'xfoo']);
      expect(_ghostText(tester), ' again');
    });

    testWidgets('a press while the request is in flight joins it', (
      WidgetTester tester,
    ) async {
      // `_updateOperation.value?.request.satisfies(request)`: the second
      // `next()` awaits the same update instead of starting another, and
      // both apply their delta once it resolved.
      final _RecordingProvider provider = _RecordingProvider(
        (String text, InlineCompletionTriggerKind kind) =>
            kind == InlineCompletionTriggerKind.automatic
            ? <String>['one', 'two', 'three']
            : <String>['uno', 'dos', 'tres'],
      );
      await _mount(tester, text: 'x', provider: provider);
      await _typeAndShowGhost(tester, 'xy');

      provider.gate = Completer<void>();
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 1);
      expect(_ghostText(tester), 'one');

      provider.gate!.complete();
      await _settle(tester);
      expect(provider.calls, 2);
      expect(_ghostText(tester), 'tres');
    });

    testWidgets('an empty explicit answer drops the suggestion', (
      WidgetTester tester,
    ) async {
      // `else { this._selectedInlineCompletionId.set(undefined, undefined); }`
      // over `completions.length === 0`: nothing is left to show.
      final _RecordingProvider provider = _RecordingProvider(
        (String text, InlineCompletionTriggerKind kind) =>
            kind == InlineCompletionTriggerKind.automatic
            ? <String>['one']
            : <String>[],
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'x',
        provider: provider,
      );
      await _typeAndShowGhost(tester, 'xy');
      expect(_ghostText(tester), 'one');

      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(provider.calls, 2);
      expect(find.byKey(_ghostKey), findsNothing);
      expect(controller.value, 'xy');
    });
  });

  group('precondition writable && inlineSuggestionVisible', () {
    testWidgets('Alt+] / Alt+[ are only bound while a suggestion shows', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );

      // The precondition is the keybinding's `when` clause: with no visible
      // suggestion the chord is not the action's and reaches nobody.
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      await _altKey(tester, LogicalKeyboardKey.bracketLeft);
      expect(provider.calls, 0);
      expect(find.byKey(_ghostKey), findsNothing);

      await _trigger(tester, controller);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'beta');
    });

    testWidgets('the actions do nothing without a suggestion', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      // The action stays registered (the command exists); its precondition
      // keeps it from triggering or requesting anything.
      controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext);
      controller.executeCommand(MonacoViewCommands.inlineSuggestShowPrevious);
      await _settle(tester);
      expect(provider.calls, 0);
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('hiding the suggestion disables the actions again', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);
      await _altKey(tester, LogicalKeyboardKey.bracketRight);
      expect(_ghostText(tester), 'beta');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext);
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      expect(provider.calls, 1);
    });

    testWidgets('the actions need a writable editor', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
        readOnly: true,
      );
      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext),
        isFalse,
      );
      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestShowPrevious),
        isFalse,
      );
      expect(provider.calls, 0);
    });

    testWidgets('the actions are reachable as commands', (
      WidgetTester tester,
    ) async {
      final _RecordingProvider provider = _RecordingProvider(
        _always(<String>['alpha', 'beta', 'gamma']),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        text: 'hell',
        provider: provider,
      );
      await _trigger(tester, controller);

      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext),
        isTrue,
      );
      await _settle(tester);
      expect(_ghostText(tester), 'beta');
      expect(
        controller.executeCommand(MonacoViewCommands.inlineSuggestShowPrevious),
        isTrue,
      );
      await _settle(tester);
      expect(_ghostText(tester), 'alpha');
    });
  });

  testWidgets('a host keybinding reaches the registered action', (
    WidgetTester tester,
  ) async {
    // The default chord lives in the keybinding table, so a host rule can
    // replace or add one like for any other action.
    final _RecordingProvider provider = _RecordingProvider(
      _always(<String>['alpha', 'beta']),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      text: 'hell',
      provider: provider,
      extraKeybindings: <KeybindingRule>[
        KeybindingRule(
          EditorKeyChord(EditorKey.keyN, ctrl: true, alt: true),
          MonacoViewCommands.inlineSuggestShowNext,
        ),
      ],
    );
    await _trigger(tester, controller);

    await _ctrlAltKey(tester, LogicalKeyboardKey.keyN);
    expect(_ghostText(tester), 'beta');
  });

  test('the default keybindings carry the upstream chords and when clause', () {
    for (final MonacoOperatingSystem os in <MonacoOperatingSystem>[
      MonacoOperatingSystem.mac,
      MonacoOperatingSystem.linux,
      MonacoOperatingSystem.windows,
    ]) {
      final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
      KeybindingRule ruleFor(String commandId) => rules.singleWhere(
        (KeybindingRule rule) => rule.commandId == commandId,
      );
      final KeybindingRule next = ruleFor(
        MonacoViewCommands.inlineSuggestShowNext,
      );
      final KeybindingRule previous = ruleFor(
        MonacoViewCommands.inlineSuggestShowPrevious,
      );
      // `primary: KeyMod.Alt | KeyCode.BracketRight` / `BracketLeft`,
      // `weight: 100`.
      expect(next.chord, EditorKeyChord(EditorKey.bracketRight, alt: true));
      expect(previous.chord, EditorKeyChord(EditorKey.bracketLeft, alt: true));
      expect(next.weight, 1100);
      expect(previous.weight, 1100);
      // `ContextKeyExpr.and(EditorContextKeys.writable,
      // InlineCompletionContextKeys.inlineSuggestionVisible)`.
      expect(
        next.when,
        'editorTextFocus && writable && inlineSuggestionVisible',
      );
      expect(previous.when, next.when);
    }

    final KeybindingResolver resolver = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
    );
    ContextKeyService context({required bool visible, bool writable = true}) =>
        ContextKeyService(<String, Object?>{
          'editorTextFocus': true,
          'writable': writable,
          'inlineSuggestionVisible': visible,
        });
    expect(
      resolver.resolve(
        EditorKeyChord(EditorKey.bracketRight, alt: true),
        context(visible: true),
      ),
      MonacoViewCommands.inlineSuggestShowNext,
    );
    expect(
      resolver.resolve(
        EditorKeyChord(EditorKey.bracketLeft, alt: true),
        context(visible: true),
      ),
      MonacoViewCommands.inlineSuggestShowPrevious,
    );
    expect(
      resolver.resolve(
        EditorKeyChord(EditorKey.bracketRight, alt: true),
        context(visible: false),
      ),
      isNull,
    );
    expect(
      resolver.resolve(
        EditorKeyChord(EditorKey.bracketLeft, alt: true),
        context(visible: true, writable: false),
      ),
      isNull,
    );
  });

  test('the actions carry their upstream metadata', () {
    expect(
      MonacoViewCommands.inlineSuggestShowNext,
      'editor.action.inlineSuggest.showNext',
    );
    expect(
      MonacoViewCommands.inlineSuggestShowPrevious,
      'editor.action.inlineSuggest.showPrevious',
    );
    expect(
      MonacoViewCommands.inlineSuggestAccept,
      'editor.action.inlineSuggest.commit',
      reason: '`inlineSuggestCommitId` (`controller/commandIds.ts:6`)',
    );
    for (final String id in <String>[
      MonacoViewCommands.inlineSuggestShowNext,
      MonacoViewCommands.inlineSuggestShowPrevious,
    ]) {
      expect(MonacoViewCommands.allIds, contains(id));
      expect(
        MonacoCommandCatalog.builtIn.metadataFor(id),
        isNotNull,
        reason: id,
      );
    }
    final MonacoCommandMetadata next = MonacoCommandCatalog.builtIn.metadataFor(
      MonacoViewCommands.inlineSuggestShowNext,
    )!;
    expect(next.title, '显示下一个内联建议');
    expect(next.category, '编辑');
    expect(next.aliases, contains('Show Next Inline Suggestion'));
    final MonacoCommandMetadata previous = MonacoCommandCatalog.builtIn
        .metadataFor(MonacoViewCommands.inlineSuggestShowPrevious)!;
    expect(previous.title, '显示上一个内联建议');
    expect(previous.aliases, contains('Show Previous Inline Suggestion'));
  });
}
