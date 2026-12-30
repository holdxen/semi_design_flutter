// Upstream-derived tests for the *debounced* suggest-memory persist
// (`SuggestMemoryService._persistSoon`, MON-F-56 `suggest`).
//
// Reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `contrib/suggest/browser/suggestMemory.ts:232,241` — the service owns
//    `private readonly _persistSoon: RunOnceScheduler;` and the constructor
//    does `this._persistSoon = new RunOnceScheduler(() => this._saveState(), 500)`.
//  * `:242-246` — `this._disposables.add(_storageService.onWillSaveState(e => {
//    if (e.reason === WillSaveStateReason.SHUTDOWN) { this._saveState(); } }));`
//    the only save outside `memorize`'s debounce and the mode switch.
//  * `:248-252` — `dispose(): void { this._disposables.dispose();
//    this._persistSoon.dispose(); }`. `RunOnceScheduler.dispose()` is
//    `cancel(); this.runner = null;` (`base/common/async.ts:1206-1210`), so
//    **dispose drops a pending debounced save instead of flushing it**, and
//    `dispose()` itself never calls `_saveState()`.
//  * `:254-257` — `memorize(...) { this._withStrategy(...).memorize(...);
//    this._persistSoon.schedule(); }`.
//  * `base/common/async.ts:1227-1231` — `schedule(delay) { this.cancel();
//    this.timeoutToken = setTimeout(this.timeoutHandler, delay); }`: every
//    `memorize()` re-arms the single 500 ms timer, so a burst of accepts
//    persists exactly once, 500 ms after the *last* accept.
//  * `:264-284` — `_withStrategy()` saves the outgoing strategy on a mode
//    switch (`this._saveState()`) and `fromJSON`s the incoming one.
//  * `:286-297` — `_saveState()` stores `JSON.stringify(this._strategy)` under
//    `suggest/memories/<mode>` with `StorageScope.PROFILE` when
//    `editor.suggest.shareSuggestSelections` is on, else `StorageScope.WORKSPACE`.
//
// The port has no `IStorageService`: `SemiCodeEditor.onSuggestMemorySave/Load`
// is the host seam and `semi_code_editor.dart:7675-7682` makes the widget's
// `dispose()` the port's shutdown point (it already flushes the batched
// `_commandHistory.save()` there). One widget dispose therefore models *both*
// upstream end-of-life events at once: it cancels the pending timer (upstream
// `dispose()`) and performs the single SHUTDOWN save (upstream
// `onWillSaveState(SHUTDOWN) -> _saveState()`), which is why a dispose both
// saves and stops any queued debounced save.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/suggest_memory_codec.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

typedef _Saved = ({String key, String json});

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

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

/// The two-item list `suggest_context_keys_upstream_test.dart` uses: identical
/// labels tie on score (so both rows sit in the top-score group) and the kind
/// tie-break puts `method` (0) at row 0 and `text` (18) at row 1, where the
/// `preselect` marker lives.
List<CompletionItem> get _tieItems => const <CompletionItem>[
  CompletionItem(
    label: 'al',
    insertText: 'al',
    kind: CompletionItemKind.text,
    preselect: true,
  ),
  CompletionItem(
    label: 'al',
    insertText: 'al',
    kind: CompletionItemKind.method,
  ),
];

Future<
  ({MonacoEditorController controller, FocusNode focus, List<_Saved> saved})
>
_mount(
  WidgetTester tester, {
  required List<CompletionItem> items,
  String text = 'a',
  MonacoEditorOptions? options,
  String? Function(String key)? load,
}) async {
  final List<_Saved> saved = <_Saved>[];
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: (options ?? MonacoEditorOptions()).copyWith(
      // Only the registered test provider contributes items.
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
    ),
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
        onSuggestMemorySave: (String key, String json) {
          saved.add((key: key, json: json));
        },
        onSuggestMemoryLoad: load,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus, saved: saved);
}

/// Puts the caret back after the word `a` and opens the list, reusing the
/// automatic quick-suggest open when it already happened.
Future<void> _openSuggest(WidgetTester tester) async {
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
  if (_suggestWidget.evaluate().isNotEmpty) return;
  // `TriggerSuggestAction` (Ctrl + Space): an explicit `State.Manual` session.
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _accept(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

/// Unmounts the editor under test (its `dispose()` is the port's shutdown
/// point) so no timer outlives the assertion.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(_host(const SizedBox.shrink()));
  await tester.pump();
}

void main() {
  // `suggestMemory.ts:254-257` + `RunOnceScheduler` (`async.ts:1227-1231`):
  // `memorize()` only *schedules* the persist; nothing is written until the
  // 500 ms debounce elapses.
  testWidgets('an accept persists once, 500ms later and not before', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    harness = await _mount(
      tester,
      items: const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.function,
        ),
      ],
    );
    await _openSuggest(tester);
    expect(_suggestWidget, findsOneWidget);

    await _accept(tester);
    expect(harness.controller.value, 'alpha');

    // Not immediate (`_persistSoon` is still armed).
    expect(harness.saved, isEmpty);
    await tester.pump(const Duration(milliseconds: 499));
    expect(harness.saved, isEmpty);

    // One millisecond past the boundary the RunOnce scheduler fires.
    await tester.pump(const Duration(milliseconds: 2));
    expect(harness.saved, hasLength(1));
    final _Saved only = harness.saved.single;
    expect(only.key, 'workspace:first');
    final List<dynamic> decoded = jsonDecode(only.json) as List<dynamic>;
    expect(decoded, hasLength(1));
    final Map<String, dynamic> entry = Map<String, dynamic>.from(
      decoded.first as Map<dynamic, dynamic>,
    );
    expect(entry['key'], endsWith('/alpha'));
    final ({int touch, CompletionItemKind kind, String insertText}) record =
        decodeSuggestMemoryEntry(entry);
    expect(record.insertText, 'alpha');
    expect(record.touch, greaterThanOrEqualTo(0));

    await _unmount(tester);
  });

  // `RunOnceScheduler.schedule()` = `cancel()` + `setTimeout(...)`
  // (`async.ts:1227-1231`): a second accept re-arms the one timer, so a burst
  // persists a single time, 500 ms after the last accept.
  testWidgets('a burst of accepts re-schedules and saves exactly once', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    harness = await _mount(
      tester,
      items: const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.function,
        ),
      ],
    );

    await _openSuggest(tester);
    await _accept(tester);
    expect(harness.controller.value, 'alpha');
    expect(harness.saved, isEmpty);

    // Well inside the first 500 ms window.
    await tester.pump(const Duration(milliseconds: 350));
    expect(harness.saved, isEmpty);

    // Second accept while the first timer is still armed (its due time is
    // < 500 ms away, so this lands before it would have fired).
    await _openSuggest(tester);
    await _accept(tester);
    expect(harness.saved, isEmpty);

    // 450 ms after the *second* accept: the first timer's due time (500 ms
    // after accept #1) is already in the past, so a non-re-scheduled
    // scheduler would have written by now.
    await tester.pump(const Duration(milliseconds: 450));
    expect(harness.saved, isEmpty);

    // Past the re-armed due time: exactly one write for the whole burst.
    await tester.pump(const Duration(milliseconds: 200));
    expect(harness.saved, hasLength(1));
    expect(harness.saved.single.key, 'workspace:first');

    await _unmount(tester);
  });

  // `suggestMemory.ts:286-297`: `_saveState()` picks `StorageScope.PROFILE`
  // iff `editor.suggest.shareSuggestSelections` is on.
  testWidgets('the debounced save honours shareSuggestSelections (profile)', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    harness = await _mount(
      tester,
      options: MonacoEditorOptions(
        suggest: const MonacoSuggestOptions(shareSuggestSelections: true),
      ),
      items: const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.function,
        ),
      ],
    );
    await _openSuggest(tester);
    await _accept(tester);
    expect(harness.saved, isEmpty);

    await tester.pump(const Duration(milliseconds: 499));
    expect(harness.saved, isEmpty);
    await tester.pump(const Duration(milliseconds: 2));
    expect(harness.saved, hasLength(1));
    expect(harness.saved.single.key, 'profile:first');
    expect(
      harness.saved.single.json,
      contains('"key":"${harness.controller.languageId}/alpha"'),
    );

    await _unmount(tester);
  });

  // `suggestMemory.ts:264-284` `_withStrategy`: a mode switch stores the
  // outgoing strategy and starts from the incoming one — the port's
  // `replace: true` clears the maps, so the memorized row is forgotten.
  testWidgets('a strategy switch still saves the old mode and replaces it', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    harness = await _mount(
      tester,
      items: _tieItems,
      options: MonacoEditorOptions(
        suggestSelection: MonacoSuggestSelection.first,
      ),
    );

    // `first` -> `_preselectedIndex` -> the `preselect` row (row 1, `text`).
    await _openSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(tester.getSemantics(_suggestItem(1)), isSemantics(isSelected: true));

    // Move to row 0 (`method`) and accept it: memory = `al`/`method`.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(tester.getSemantics(_suggestItem(0)), isSemantics(isSelected: true));
    await _accept(tester);
    expect(harness.controller.value, 'al');

    // `editor.suggestSelection` -> `recentlyUsed`.
    harness.controller.options = harness.controller.options.copyWith(
      suggestSelection: MonacoSuggestSelection.recentlyUsed,
    );
    await tester.pump();

    // Opening the list saves the outgoing strategy synchronously
    // (`_withStrategy` -> `this._saveState()`) and then replaces the maps.
    // The accept's debounced write is still queued — `_persistSoon` is a
    // RunOnce scheduler, so this switch save is the only one so far.
    await _openSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(harness.saved, hasLength(1));
    expect(harness.saved.single.key, 'workspace:first');
    expect(
      harness.saved.single.json,
      contains('"kind":${CompletionItemKind.method.index}'),
    );

    // The memorized `method` row is gone: `recentlyUsed` finds no memory and
    // falls back to `_preselectedIndex` -> the `preselect` row (row 1). If the
    // switch had not replaced the maps, row 0 (`method`) would win instead.
    expect(tester.getSemantics(_suggestItem(1)), isSemantics(isSelected: true));
    expect(
      tester.getSemantics(_suggestItem(0)),
      isSemantics(isSelected: false),
    );

    // Accepting under the new mode re-arms `_persistSoon`, so the next write
    // lands 500 ms later under the *new* mode key.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await _accept(tester);
    await tester.pump(const Duration(milliseconds: 501));
    expect(harness.saved, hasLength(2));
    expect(harness.saved[1].key, 'workspace:recentlyUsed');

    await _unmount(tester);
  });

  // `suggestMemory.ts:248-252` `dispose()` disposes `_persistSoon`, and
  // `RunOnceScheduler.dispose()` is `cancel()` (`async.ts:1206-1210`) — it does
  // NOT flush. The port's widget `dispose()` is also its shutdown point
  // (`semi_code_editor.dart:7675-7682`), so it models
  // `onWillSaveState(SHUTDOWN) -> _saveState()`: exactly one write, and the
  // queued debounced write is dropped rather than fired afterwards.
  testWidgets('dispose saves once and drops the queued debounced save', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    harness = await _mount(
      tester,
      items: const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.function,
        ),
      ],
    );
    await _openSuggest(tester);
    await _accept(tester);
    expect(harness.controller.value, 'alpha');

    // The debounced save is still queued.
    await tester.pump(const Duration(milliseconds: 100));
    expect(harness.saved, isEmpty);

    // Widget dispose = the port's shutdown point: one save, carrying the
    // memorized record.
    await _unmount(tester);
    expect(harness.saved, hasLength(1));
    expect(harness.saved.single.key, 'workspace:first');
    expect(harness.saved.single.json, contains('/alpha'));

    // The cancelled RunOnce scheduler never fires late: still one write.
    await tester.pump(const Duration(milliseconds: 600));
    expect(harness.saved, hasLength(1));
  });

  // `suggestMemory.ts:264-284` (`fromJSON` on the loaded strategy): the JSON
  // written by the debounced persist is what the next session reads back, and
  // it changes which row `Memory.select` preselects.
  testWidgets('the persisted memory round-trips into the next widget', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      List<_Saved> saved,
    })
    first = await _mount(
      tester,
      items: _tieItems,
      options: MonacoEditorOptions(
        suggestSelection: MonacoSuggestSelection.recentlyUsed,
      ),
    );
    await _openSuggest(tester);
    expect(tester.getSemantics(_suggestItem(1)), isSemantics(isSelected: true));
    // Accept the non-preselect row (`method`), row 0.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(tester.getSemantics(_suggestItem(0)), isSemantics(isSelected: true));
    await _accept(tester);

    await tester.pump(const Duration(milliseconds: 501));
    expect(first.saved, hasLength(1));
    final _Saved persisted = first.saved.single;
    expect(persisted.key, 'workspace:recentlyUsed');
    await _unmount(tester);

    // Fresh widget, same options, host storage replayed from `persisted`.
    await _mount(
      tester,
      items: _tieItems,
      options: MonacoEditorOptions(
        suggestSelection: MonacoSuggestSelection.recentlyUsed,
      ),
      load: (String key) => key == persisted.key ? persisted.json : null,
    );
    await _openSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    // Loaded memory selects the accepted `method` row (row 0) instead of the
    // `preselect` row (row 1) an empty memory would pick.
    expect(tester.getSemantics(_suggestItem(0)), isSemantics(isSelected: true));
    expect(
      tester.getSemantics(_suggestItem(1)),
      isSemantics(isSelected: false),
    );
    await _unmount(tester);

    // Control: without host storage the fresh widget falls back to `preselect`.
    await _mount(
      tester,
      items: _tieItems,
      options: MonacoEditorOptions(
        suggestSelection: MonacoSuggestSelection.recentlyUsed,
      ),
      load: (String key) => null,
    );
    await _openSuggest(tester);
    expect(tester.getSemantics(_suggestItem(1)), isSemantics(isSelected: true));
    expect(
      tester.getSemantics(_suggestItem(0)),
      isSemantics(isSelected: false),
    );
    await _unmount(tester);
  });
}
