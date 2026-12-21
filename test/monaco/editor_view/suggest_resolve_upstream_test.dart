// Upstream-derived tests for `resolveCompletionItem` end-to-end in the
// suggest layer (MON-F-56, wave 120).
//
// Reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `contrib/suggest/browser/suggest.ts:123-161`: `CompletionItem.resolve`
//    caches the provider promise (`_resolveCache`), calls
//    `provider.resolveCompletionItem(this.completion, token)` and overlays the
//    value with `Object.assign`; only cancellation resets the cache, other
//    errors leave it in place;
//  * `suggestWidget.ts:414-452`: when focus enters a new row, the previous
//    `_currentSuggestionDetails` resolve is cancelled, the new item is
//    resolved, and after completion the row is re-rendered with
//    `this._list.splice(index, 1, [item])`; `showSuggestions` cancels the
//    current resolve (`:557-558`);
//  * `suggestController.ts:184-212`: `onDidFocus` publishes
//    `suggestionCanResolve` as `Boolean(item.provider.resolveCompletionItem)
//    || Boolean(item.completion.documentation) || detail !== label`;
//  * `suggestController.ts:337-434`: initial `additionalTextEdits` are applied
//    synchronously before the insert; when the item is unresolved at accept
//    time and the provider declares `resolveCompletionItem`, the main insert
//    runs immediately, a document listener records the earliest change end
//    (flush cancels), and the resolved `additionalTextEdits` are applied
//    afterwards unless an edit starts after that change end
//    (`Position.isBefore(position, edit.start)`); a new accept cancels the
//    pending task (`:511`).
//  * `suggestController.test.ts`: "use additionalTextEdits sync when
//    possible", "resolve additionalTextEdits async when needed" (+ typing /
//    conflict / cancel cases).
//
// Known deviation (documented in `_applyLateSuggestAdditionalEdits`): upstream
// suppresses the accept's trailing undo stop while a resolve is pending, so
// without intervening typing the late edits join the accept's undo element
// ("single undo stop"). The port closes the accept undo group immediately, so
// late edits form a later undo element.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      // Wide enough for the 420px suggest panel plus its 220px details pane.
      child: SizedBox(width: 760, height: 240, child: child),
    ),
  ),
);

Finder get _suggestWidget => find.byKey(ValueKey<String>('monaco-suggest'));
Finder get _details => find.byKey(ValueKey<String>('monaco-suggest-details'));
Finder get _showMore =>
    find.byKey(ValueKey<String>('monaco-suggest-status-right-0'));

typedef _ResolveCallback = Future<CompletionItem?> Function(
  CompletionItem item,
  CancellationToken token,
);

class _ResolvingProvider
    implements CompletionProvider, CompletionItemResolveProvider {
  _ResolvingProvider(this.items, this.onResolve);

  final List<CompletionItem> items;
  final _ResolveCallback onResolve;

  int resolveCalls = 0;
  final List<CompletionItem> resolveInputs = <CompletionItem>[];

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);

  @override
  Future<CompletionItem?> resolveCompletionItem(
    Document model,
    CompletionItem item,
    CancellationToken token,
  ) {
    resolveCalls++;
    resolveInputs.add(item);
    return onResolve(item, token);
  }
}

class _PlainProvider implements CompletionProvider {
  _PlainProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

typedef _Harness = ({
  MonacoEditorController controller,
  SemiCodeEditorStateOf state,
  CompletionService service,
  _ResolvingProvider provider,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required List<CompletionItem> items,
  required _ResolveCallback onResolve,
  required String text,
  required Selection selection,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options:
        options ??
        MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
          readOnly: false,
          quickSuggestions: false,
          suggest: MonacoSuggestOptions(
            showStatusBar: true,
            matchOnWordStartOnly: false,
          ),
        ),
  );
  controller.setSelections(<Selection>[selection]);
  final CompletionService service = CompletionService();
  final _ResolvingProvider provider = _ResolvingProvider(items, onResolve);
  service.registry.register(
    selector: LanguageSelector.language('plaintext'),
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
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
    service: service,
    provider: provider,
  );
}

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation, so
/// `selectionMode` never suppresses the focused row.
Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _accept(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

Future<void> _arrow(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

void main() {
  // ----------------------------------------------------------- lazy resolve --
  testWidgets(
    'focus resolves lazily, updates the item and makes resolved details expandable',
    (WidgetTester tester) async {
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(Position(1, 2)),
        items: <CompletionItem>[
          // detail == label and no documentation: without a provider resolver
          // `CanResolve` would be false (`suggestController.ts:212`).
          CompletionItem(
            label: 'alpha',
            insertText: 'a',
            detail: 'alpha',
            range: Range(1, 1, 1, 2),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) =>
            completer.future,
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);

      // The focus resolve starts immediately. Upstream `CanResolve` reads
      // `Boolean(item.provider.resolveCompletionItem)` even before the promise
      // settles.
      expect(harness.provider.resolveCalls, 1);
      expect(
        harness.service.canResolveCompletionItem(
          harness.state.suggestFocusedItemForTest()!,
        ),
        isTrue,
      );
      expect(
        harness.state.suggestContextKeysForTest()['suggestionCanResolve'],
        isTrue,
      );
      expect(harness.state.suggestFocusedItemForTest()!.detail, 'alpha');
      expect(harness.state.suggestFocusedItemForTest()!.documentation, isNull);

      // Before resolution the item cannot expand (`canExpandCompletionItem`),
      // so "Show More" exists through `CanResolve` but toggling is a no-op.
      expect(_showMore, findsOneWidget);
      await tester.tap(_showMore);
      await tester.pump();
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
        isFalse,
      );

      completer.complete(
        CompletionItem(
          label: 'ignored',
          insertText: 'RESOLVED',
          detail: 'resolved detail',
          documentation: 'resolved docs',
        ),
      );
      await tester.pump();
      await tester.pump();

      final CompletionItem resolved = harness.state
          .suggestFocusedItemForTest()!;
      expect(resolved.label, 'alpha');
      expect(resolved.insertText, 'RESOLVED');
      expect(resolved.detail, 'resolved detail');
      expect(resolved.documentation, 'resolved docs');
      expect(harness.provider.resolveCalls, 1);
      // The merged replacement keeps its provider link, so `CanResolve` stays
      // true after the resolve.
      expect(
        harness.state.suggestContextKeysForTest()['suggestionCanResolve'],
        isTrue,
      );

      // The rebuilt row is now expandable: Show More opens the details pane.
      await tester.tap(_showMore);
      await tester.pump();
      expect(_details, findsOneWidget);
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
        isTrue,
      );

      // Accepting uses the resolved insertText.
      await _accept(tester);
      expect(harness.controller.value, 'RESOLVED');
    },
  );

  testWidgets('a completed resolve is cached across focus changes', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      text: 'a',
      selection: Selection.collapsed(Position(1, 2)),
      items: <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'a', detail: 'alpha'),
      ],
      onResolve: (CompletionItem item, CancellationToken token) async =>
          CompletionItem(
            label: 'alpha',
            insertText: 'a',
            detail: 'resolved detail',
            documentation: 'resolved docs',
          ),
    );
    await _triggerSuggest(tester);
    await tester.pump();
    await tester.pump();
    expect(harness.provider.resolveCalls, 1);
    expect(
      harness.state.suggestFocusedItemForTest()!.detail,
      'resolved detail',
    );

    // A one-row list wraps onto itself; no new focus event means no second
    // resolve (`_resolveCache` is already settled).
    await _arrow(tester, LogicalKeyboardKey.arrowDown);
    await _arrow(tester, LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(harness.provider.resolveCalls, 1);
    expect(
      harness.state.suggestFocusedItemForTest()!.detail,
      'resolved detail',
    );
  });

  testWidgets(
    'moving focus away cancels the in-flight resolve and refocusing retries',
    (WidgetTester tester) async {
      final List<Completer<CompletionItem?>> pending =
          <Completer<CompletionItem?>>[];
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(label: 'alpha', insertText: 'a', detail: 'alpha'),
          CompletionItem(label: 'beta', insertText: 'b', detail: 'beta'),
        ],
        onResolve: (CompletionItem item, CancellationToken token) {
          final Completer<CompletionItem?> completer =
              Completer<CompletionItem?>();
          pending.add(completer);
          return completer.future;
        },
      );
      await _triggerSuggest(tester);
      expect(harness.provider.resolveCalls, 1);
      expect(harness.provider.resolveInputs.last.label, 'alpha');

      // Focus beta: alpha's `_currentSuggestionDetails` is cancelled, beta
      // starts its own resolve.
      await _arrow(tester, LogicalKeyboardKey.arrowDown);
      expect(harness.provider.resolveCalls, 2);
      expect(harness.provider.resolveInputs.last.label, 'beta');

      // Back to alpha: its cache was reset by the cancellation, so the
      // provider is asked again (`suggest.ts:143-146`).
      await _arrow(tester, LogicalKeyboardKey.arrowUp);
      expect(harness.provider.resolveCalls, 3);
      expect(harness.provider.resolveInputs.last.label, 'alpha');

      // The late value of the cancelled first attempt is still written onto
      // the item upstream (`Object.assign` is not cancelled), and the fresh
      // attempt's value lands last.
      pending[0].complete(
        CompletionItem(label: 'alpha', insertText: 'a', detail: 'stale alpha'),
      );
      await tester.pump();
      pending[2].complete(
        CompletionItem(label: 'alpha', insertText: 'a', detail: 'fresh alpha'),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.state.suggestFocusedItemForTest()!.detail, 'fresh alpha');
      expect(harness.provider.resolveCalls, 3);
    },
  );

  testWidgets('a failed resolve is cached and not retried', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      text: 'a',
      selection: Selection.collapsed(Position(1, 2)),
      items: <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'a', detail: 'alpha'),
        CompletionItem(label: 'beta', insertText: 'b', detail: 'beta'),
      ],
      onResolve: (CompletionItem item, CancellationToken token) async {
        if (item.label == 'alpha') throw StateError('resolve failed');
        return CompletionItem(label: item.label, detail: 'beta detail');
      },
    );
    await _triggerSuggest(tester);
    await tester.pump();
    await tester.pump();
    expect(harness.provider.resolveCalls, 1);
    // Non-cancellation errors leave the item unresolved but keep the cached
    // attempt (`suggest.ts:151-157`).
    expect(harness.state.suggestFocusedItemForTest()!.detail, 'alpha');

    await _arrow(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(harness.provider.resolveCalls, 2);
    expect(harness.state.suggestFocusedItemForTest()!.detail, 'beta detail');
    await _arrow(tester, LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.pump();
    expect(harness.provider.resolveCalls, 2);
    expect(harness.state.suggestFocusedItemForTest()!.detail, 'alpha');
  });

  // -------------------------------------------------- resolved edits: sync --
  testWidgets(
    'resolved additionalTextEdits apply with the insert when the focus resolve finished before accept',
    (WidgetTester tester) async {
      // Upstream `suggestController.test.ts` "use additionalTextEdits sync
      // when possible".
      final _Harness harness = await _mount(
        tester,
        text: 'hello\nhallo',
        selection: Selection.collapsed(Position(2, 6)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'let',
            insertText: 'hello',
            filterText: 'hallo',
            detail: 'let',
            range: Range(2, 6, 2, 6),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) async =>
            CompletionItem(
              label: 'let',
              insertText: 'hello',
              detail: 'resolved',
              additionalTextEdits: <MonacoTextEdit>[
                MonacoTextEdit(
                  range: Range(1, 1, 1, 1),
                  newText: 'I came sync',
                ),
              ],
            ),
      );
      await _triggerSuggest(tester);
      await tester.pump();
      await tester.pump();
      expect(
        harness.state.suggestFocusedItemForTest()!.additionalTextEdits,
        hasLength(1),
      );

      await _accept(tester);
      expect(harness.controller.value, 'I came synchello\nhallohello');

      // `additionalTextEdits` + main insert are one batch: one undo reverts
      // both (`suggestController.ts:337-377, 445-447`).
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'hello\nhallo');
    },
  );

  // ------------------------------------------------- resolved edits: async --
  testWidgets(
    'late resolved additionalTextEdits apply after accept and map the caret',
    (WidgetTester tester) async {
      // Upstream `suggestController.test.ts` "resolve additionalTextEdits
      // async when needed".
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _Harness harness = await _mount(
        tester,
        text: 'hello\nhallo',
        selection: Selection.collapsed(Position(2, 6)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'let',
            insertText: 'hello',
            filterText: 'hallo',
            detail: 'let',
            range: Range(2, 6, 2, 6),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) =>
            completer.future,
      );
      await _triggerSuggest(tester);
      expect(harness.provider.resolveCalls, 1);

      // Accept while the focus resolve is still in flight: the insert
      // happens synchronously.
      await _accept(tester);
      expect(harness.controller.value, 'hello\nhallohello');
      expect(harness.provider.resolveCalls, 1);
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(2, 11)),
      );

      completer.complete(
        CompletionItem(
          label: 'let',
          insertText: 'hello',
          detail: 'resolved',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 1, 1, 1), newText: 'I came late'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'I came latehello\nhallohello');
      // The edits map every cursor (`executeEdits` / `replaceMove`).
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(2, 11)),
      );

      // Deviation from upstream's "single undo stop": the port closes the
      // accept undo group before the late edits arrive, so they form a later
      // undo element.
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'hello\nhallohello');
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'hello\nhallo');
    },
  );

  testWidgets(
    'typing before the resolve finishes: edits before the typed position still apply',
    (WidgetTester tester) async {
      // Upstream `suggestController.test.ts` "resolve additionalTextEdits
      // async when needed (typing)".
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _Harness harness = await _mount(
        tester,
        text: 'hello\nhallo',
        selection: Selection.collapsed(Position(2, 6)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'let',
            insertText: 'hello',
            filterText: 'hallo',
            detail: 'let',
            range: Range(2, 6, 2, 6),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) =>
            completer.future,
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(harness.controller.value, 'hello\nhallohello');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(2, 11)),
      );

      // Type at the caret before the resolve completes.
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'hello\nhallohelloTYPING',
          selection: TextSelection.collapsed(offset: 22),
          composing: TextRange.empty,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'hello\nhallohelloTYPING');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(2, 17)),
      );

      completer.complete(
        CompletionItem(
          label: 'let',
          insertText: 'hello',
          detail: 'resolved',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 1, 1, 1), newText: 'I came late'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'I came latehello\nhallohelloTYPING');
      // Line 1's insertion only shifts offsets; the line-2 caret is unchanged.
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(2, 17)),
      );
    },
  );

  testWidgets(
    'typing before the resolve finishes: an edit after the typed position is skipped',
    (WidgetTester tester) async {
      // Upstream `suggestController.test.ts` "resolve additionalTextEdits
      // async when needed (conflict)".
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _Harness harness = await _mount(
        tester,
        text: 'hello\nhallo',
        selection: Selection.collapsed(Position(2, 6)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'let',
            insertText: 'hello',
            filterText: 'hallo',
            detail: 'let',
            range: Range(2, 6, 2, 6),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) =>
            completer.future,
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(harness.controller.value, 'hello\nhallohello');

      // Type at line 1 column 1: the earliest change end is (1,1).
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(Position(1, 1)),
      ]);
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'TYPINGhello\nhallohello',
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange.empty,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'TYPINGhello\nhallohello');

      // The edit starts at (1,2), after the earliest change end (1,1):
      // `Position.isBefore(position, edit.start)` rejects it.
      completer.complete(
        CompletionItem(
          label: 'let',
          insertText: 'hello',
          detail: 'resolved',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 2, 1, 2), newText: 'I came late'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'TYPINGhello\nhallohello');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(1, 7)),
      );
    },
  );

  testWidgets(
    'accepting another suggestion cancels the pending late-edit task',
    (WidgetTester tester) async {
      // Upstream `suggestController.test.ts` "resolve additionalTextEdits
      // async when needed (cancel)": `acceptNextSuggestion` cancels the
      // previous `cts` (`suggestController.ts:511`).
      final List<Completer<CompletionItem?>> pending =
          <Completer<CompletionItem?>>[];
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'A',
            detail: 'alpha',
            range: Range(1, 1, 1, 2),
          ),
          CompletionItem(
            label: 'beta',
            insertText: 'B',
            detail: 'beta',
            range: Range(1, 1, 1, 2),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) {
          final Completer<CompletionItem?> completer =
              Completer<CompletionItem?>();
          pending.add(completer);
          return completer.future;
        },
      );
      await _triggerSuggest(tester);
      expect(harness.provider.resolveCalls, 1);

      // Accept alpha while unresolved; its late edits are pending.
      await _accept(tester);
      expect(harness.controller.value, 'A');

      // A new suggest session and a second accept.
      await _triggerSuggest(tester);
      await _arrow(tester, LogicalKeyboardKey.arrowDown);
      expect(harness.provider.resolveCalls, 3);
      await _accept(tester);
      expect(harness.controller.value, 'B');

      // Completing the first accept's resolve must not apply its edits: the
      // second accept cancelled the pending task.
      pending[0].complete(
        CompletionItem(
          label: 'alpha',
          insertText: 'A',
          detail: 'resolved alpha',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 3, 1, 3), newText: '!'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'B');

      // The current accept's resolve with no additional edits leaves the
      // text alone as well.
      pending[2].complete(
        CompletionItem(label: 'beta', insertText: 'B', detail: 'resolved beta'),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, 'B');
    },
  );

  // ----------------------------------------------- unfocused accept resolve --
  testWidgets(
    'accepting an unfocused suggestion starts the resolve at accept time',
    (WidgetTester tester) async {
      // `selectionMode: never` leaves `_suggestIndex == -1` on an automatic
      // trigger, so no `widget.onDidFocus` fires before Tab accepts the first
      // item. `suggestController._insertSuggestion` then enters its
      // `else if (!isResolved)` branch and calls `item.resolve(cts.token)`.
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _Harness harness = await _mount(
        tester,
        text: '',
        selection: Selection.collapsed(Position(1, 1)),
        options: MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
          readOnly: false,
          suggest: MonacoSuggestOptions(
            selectionMode: MonacoSuggestSelectionMode.never,
            matchOnWordStartOnly: false,
          ),
        ),
        items: <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'A',
            detail: 'alpha',
            range: Range(1, 1, 1, 2),
          ),
        ],
        onResolve: (CompletionItem item, CancellationToken token) =>
            completer.future,
      );
      // Type `a`: the quick-suggest trigger shows the list without focusing a
      // row (`selectionMode: never`).
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'a',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.empty,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(harness.state.suggestFocusedItemForTest(), isNull);
      // No focused item -> `onDidFocus` never ran -> no resolve yet.
      expect(harness.provider.resolveCalls, 0);

      // Tab accepts the first item even without a focused row.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(harness.controller.value, 'A');
      expect(harness.provider.resolveCalls, 1);

      completer.complete(
        CompletionItem(
          label: 'alpha',
          insertText: 'A',
          detail: 'resolved',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 1, 1, 1), newText: '!'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(harness.controller.value, '!A');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(1, 3)),
      );
    },
  );

  // ------------------------------------------------------- non-resolvable --
  testWidgets(
    'a plain provider item is not resolved on focus and never triggers async edits',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
        options: MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
          readOnly: false,
          quickSuggestions: false,
        ),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(Position(1, 2)),
      ]);
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: LanguageSelector.language('plaintext'),
        provider: _PlainProvider(<CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'A',
            detail: 'alpha',
            range: Range(1, 1, 1, 2),
          ),
        ]),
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
      await _triggerSuggest(tester);

      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );
      expect(state.suggestFocusedItemForTest()!.detail, 'alpha');
      // detail == label, no documentation, no resolver capability: CanResolve
      // stays false (`suggestController.ts:212`).
      expect(
        state.suggestContextKeysForTest()['suggestionCanResolve'],
        isFalse,
      );
      await _accept(tester);
      await tester.pump();
      expect(controller.value, 'A');
    },
  );
}
