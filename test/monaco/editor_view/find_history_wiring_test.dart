// Wiring of the standalone `HistoryInputBox` (`editor_view/history_input_box.dart`,
// `find/history_input_box_model.dart`) into `SemiCodeEditor`'s find/replace
// bar — wave146 F-18 residual.
//
// Upstream references (`bfbf12b35b9`):
//   * `findWidget.ts:988-1026` — `findSearchHistoryConfig === 'workspace'`
//     passes `FindWidgetSearchHistory.getOrCreate(storageService)`, everything
//     else `new Set([])`; same for `replaceHistory` /
//     `ReplaceWidgetHistory.getOrCreate`; the inputs are `ContextScopedFindInput`
//     / `ContextScopedReplaceInput` (`HistoryInputBox` subclasses).
//   * `findWidget.ts:444-455` — `_updateHistory` calls `addToHistory()` on the
//     find/replace input boxes (dedupe / move to newest).
//   * `findWidget.ts:1004-1013` — regex validation closure fed to the find
//     `HistoryInputBox`.
//   * `contextScopedHistoryWidget.ts:105-145` — Up/Down (`history.showPrevious`
//     / `history.showNext`) recall; Enter submits (`inputBox.ts:768-772,805-821`).
//   * `findWidgetSearchHistory.ts` / `replaceWidgetHistory.ts` — workspace
//     storage keys `workbench.find.history` / `workbench.replace.history`.
//
// The dropdown list, its history button and keyboard highlight are the
// port-only presentation documented in `history_input_box.dart`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/history_input_box.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/find/history_input_box_model.dart';

const ValueKey<String> _findFieldKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _replaceFieldKey = ValueKey<String>(
  'monaco-find-replace',
);
const ValueKey<String> _findHistoryButtonKey = ValueKey<String>(
  'monaco-find-history',
);
const ValueKey<String> _findHistoryDropdownKey = ValueKey<String>(
  'monaco-find-history-dropdown',
);
const ValueKey<String> _replaceHistoryButtonKey = ValueKey<String>(
  'monaco-find-replace-history',
);
const ValueKey<String> _replaceHistoryDropdownKey = ValueKey<String>(
  'monaco-find-replace-history-dropdown',
);
const String _findEntryPrefix = 'monaco-find-history-entry-';
const String _replaceEntryPrefix = 'monaco-find-replace-history-entry-';

typedef _Harness = ({MonacoEditorController controller, FocusNode focus});

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(width: 560, height: 520, child: child),
  ),
);

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar foo baz',
  MonacoEditorOptions? options,
  String? Function(String key)? onHistoryLoad,
  void Function(String key, String value)? onHistoryStore,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        onHistoryLoad: onHistoryLoad,
        onHistoryStore: onHistoryStore,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _openFind(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(controller.executeCommand('actions.find'), isTrue);
  await tester.pump();
  await tester.pump();
}

Future<void> _submitFind(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(_findFieldKey), text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

String _findFieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_findFieldKey)).controller!.text;

String _replaceFieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_replaceFieldKey)).controller!.text;

String? _entryText(WidgetTester tester, String prefix, int index) {
  final Finder entry = find.byKey(ValueKey<String>('$prefix$index'));
  return tester.widget<Text>(
    find.descendant(of: entry, matching: find.byType(Text)),
  ).data;
}

Future<void> _openFindHistory(WidgetTester tester) async {
  await tester.tap(find.byKey(_findHistoryButtonKey));
  await tester.pump();
}

Future<void> _openReplaceHistory(WidgetTester tester) async {
  await tester.tap(find.byKey(_replaceHistoryButtonKey));
  await tester.pump();
}

/// `TextInputAction.done` blurs the field (Flutter's submit contract), so a
/// history key test has to focus the input again before pressing Up/Down.
Future<void> _focusFindField(WidgetTester tester) async {
  await tester.tap(find.byKey(_findFieldKey));
  await tester.pump();
}

void main() {
  setUp(SemiCodeEditor.resetFindHistoryForTesting);
  tearDown(SemiCodeEditor.resetFindHistoryForTesting);

  group('find bar history input wiring', () {
    testWidgets(
      'keeps monaco-find-search / monaco-find-replace keys and scopes the '
      'history keys per input',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(tester);
        await _openFind(tester, harness.controller);

        // Find row: the field keeps its old key; the history button/dropdown/
        // rows use the distinct find keys.
        expect(find.byKey(_findFieldKey), findsOneWidget);
        expect(find.byKey(_findHistoryButtonKey), findsOneWidget);
        expect(find.bySemanticsLabel('查找历史'), findsOneWidget);
        expect(find.text('历史'), findsOneWidget);
        expect(find.byKey(HistoryInputBox.fieldKey), findsNothing);
        expect(find.byKey(HistoryInputBox.historyButtonKey), findsNothing);

        // Replace row is collapsed until expanded; no replace history button
        // exists before that.
        expect(find.byKey(_replaceFieldKey), findsNothing);
        expect(find.byKey(_replaceHistoryButtonKey), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('monaco-find-toggle-replace')),
        );
        await tester.pump();

        expect(find.byKey(_findFieldKey), findsOneWidget);
        expect(find.byKey(_replaceFieldKey), findsOneWidget);
        expect(find.byKey(_findHistoryButtonKey), findsOneWidget);
        expect(find.byKey(_replaceHistoryButtonKey), findsOneWidget);
        expect(find.bySemanticsLabel('查找历史'), findsOneWidget);
        expect(find.bySemanticsLabel('替换历史'), findsOneWidget);
        expect(find.text('历史'), findsOneWidget);
        expect(find.text('替换历史'), findsOneWidget);
        // Two HistoryInputBox instances now share the bar, with distinct
        // default keys kept away from the old standalone defaults.
        expect(find.byType(HistoryInputBox), findsNWidgets(2));
        expect(find.byKey(HistoryInputBox.fieldKey), findsNothing);
        expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
      },
    );

    testWidgets(
      'regex validation rides on the find history model and clears on toggle',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(tester);
        await _openFind(tester, harness.controller);

        // `[` is an invalid regex only while regex mode is on.
        await tester.enterText(find.byKey(_findFieldKey), '[');
        await tester.pump();
        expect(
          find.byKey(HistoryInputBox.validationMessageKey),
          findsNothing,
        );

        await tester.tap(find.bySemanticsLabel('使用正则表达式'));
        await tester.pump();
        expect(harness.controller.findController!.options.regex, isTrue);
        expect(
          find.byKey(HistoryInputBox.validationMessageKey),
          findsOneWidget,
        );
        expect(
          harness.controller.findController!.matchCount,
          0,
          reason: 'an invalid regex reports no matches instead of throwing',
        );

        await tester.tap(find.bySemanticsLabel('使用正则表达式'));
        await tester.pump();
        expect(harness.controller.findController!.options.regex, isFalse);
        expect(
          find.byKey(HistoryInputBox.validationMessageKey),
          findsNothing,
        );
      },
    );

    testWidgets(
      'submitting records workspace history, dedupes and moves to newest',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(tester);
        await _openFind(tester, harness.controller);

        await _submitFind(tester, 'alpha');
        expect(
          SemiCodeEditor.defaultHistoryStorage.values['workbench.find.history'],
          '["alpha"]',
        );
        await _submitFind(tester, 'beta');
        expect(
          SemiCodeEditor.defaultHistoryStorage.values['workbench.find.history'],
          '["alpha","beta"]',
        );
        // Re-submitting an older term moves it to the newest position
        // (HistoryNavigator add = delete then append) instead of duplicating.
        await _submitFind(tester, 'alpha');
        expect(
          SemiCodeEditor.defaultHistoryStorage.values['workbench.find.history'],
          '["beta","alpha"]',
        );

        await _openFindHistory(tester);
        expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
        // Newest first: alpha, beta.
        expect(_entryText(tester, _findEntryPrefix, 0), 'alpha');
        expect(_entryText(tester, _findEntryPrefix, 1), 'beta');
        expect(
          find.byKey(const ValueKey<String>('monaco-find-history-entry-2')),
          findsNothing,
        );
      },
    );

    testWidgets('selecting a history entry fills the field and re-runs find', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester);
      await _openFind(tester, harness.controller);

      await _submitFind(tester, 'foo');
      await _submitFind(tester, 'bar');
      final findController = harness.controller.findController!;
      expect(findController.options.searchString, 'bar');
      expect(findController.matchCount, 1);

      await _openFindHistory(tester);
      expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
      expect(_entryText(tester, _findEntryPrefix, 0), 'bar');
      expect(_entryText(tester, _findEntryPrefix, 1), 'foo');

      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-find-history-entry-1')),
      );
      await tester.pump();

      expect(_findFieldText(tester), 'foo');
      expect(find.byKey(_findHistoryDropdownKey), findsNothing);
      expect(findController.options.searchString, 'foo');
      expect(findController.matchCount, 2);
      expect(findController.currentIndex, greaterThanOrEqualTo(0));
      expect(
        harness.controller.primarySelection.getRange(),
        findController.currentMatch!.range,
      );
      expect(find.text('1/2'), findsOneWidget);
    });

    testWidgets(
      'Up/Down recall history in the closed input, save typed text and clear '
      'past the newest entry',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'alpha beta alpha gamma',
        );
        await _openFind(tester, harness.controller);
        await _submitFind(tester, 'alpha');
        await _submitFind(tester, 'beta');

        await _focusFindField(tester);
        // The placeholder gains the upstream history hint on focus with a
        // non-empty history (the find bar's placeholder is `查找`).
        expect(
          tester
              .widget<TextField>(find.byKey(_findFieldKey))
              .decoration
              ?.hintText,
          '查找$historyHintSuffixInParens',
        );

        // The typed term equals the newest entry, so Up skips it once and
        // recalls the older `alpha`.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(_findFieldText(tester), 'alpha');
        final findController = harness.controller.findController!;
        expect(findController.options.searchString, 'alpha');
        expect(findController.matchCount, 2);
        expect(findController.currentIndex, greaterThanOrEqualTo(0));

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_findFieldText(tester), 'beta');
        expect(findController.options.searchString, 'beta');
        expect(findController.matchCount, 1);

        // Stepping past the newest entry clears the input.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_findFieldText(tester), '');
        expect(findController.options.searchString, '');
        expect(findController.matchCount, 0);
      },
    );

    testWidgets(
      'replace history records on submit and selection updates replaceString',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'foo foo foo',
        );
        // Ctrl+H opens the find+replace bar with the replace row revealed.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_replaceFieldKey), findsOneWidget);

        await tester.enterText(find.byKey(_findFieldKey), 'foo');
        await tester.pump();
        await tester.enterText(find.byKey(_replaceFieldKey), 'bar');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(
          SemiCodeEditor
              .defaultHistoryStorage
              .values['workbench.replace.history'],
          '["bar"]',
        );

        await tester.enterText(find.byKey(_replaceFieldKey), 'baz');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(
          SemiCodeEditor
              .defaultHistoryStorage
              .values['workbench.replace.history'],
          '["bar","baz"]',
        );

        // Replace terms stay out of the find history; the find terms entered
        // for the replacement are recorded independently.
        expect(
          SemiCodeEditor.defaultHistoryStorage.values['workbench.find.history'],
          '["foo"]',
        );

        final findController = harness.controller.findController!;
        // Up/Down recall works in the replace input as well: the closed
        // input walks bar <-> baz and updates the find state's replaceString.
        await tester.tap(find.byKey(_replaceFieldKey));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(_replaceFieldText(tester), 'bar');
        expect(findController.options.replaceString, 'bar');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_replaceFieldText(tester), 'baz');
        expect(findController.options.replaceString, 'baz');

        await _openReplaceHistory(tester);
        expect(find.byKey(_replaceHistoryDropdownKey), findsOneWidget);
        expect(_entryText(tester, _replaceEntryPrefix, 0), 'baz');
        expect(_entryText(tester, _replaceEntryPrefix, 1), 'bar');

        await tester.tap(
          find.byKey(
            const ValueKey<String>('monaco-find-replace-history-entry-1'),
          ),
        );
        await tester.pump();
        expect(_replaceFieldText(tester), 'bar');
        expect(findController.options.replaceString, 'bar');
        expect(find.byKey(_replaceHistoryDropdownKey), findsNothing);
      },
    );

    testWidgets('dropdown-open Escape closes only the list, closed Escape '
        'closes the find bar', (WidgetTester tester) async {
      final _Harness harness = await _pumpEditor(tester);
      await _openFind(tester, harness.controller);

      // Closed dropdown: Escape reaches the host's `onEscape` -> `_closeFind`.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_findFieldKey), findsNothing);
      expect(harness.controller.findController!.isRevealed, isFalse);

      // Reopen, record a term and open its history list.
      await _openFind(tester, harness.controller);
      await _submitFind(tester, 'foo');
      await _focusFindField(tester);
      await _openFindHistory(tester);
      expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);

      // The open list consumes Escape: the find bar stays revealed.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_findHistoryDropdownKey), findsNothing);
      expect(find.byKey(_findFieldKey), findsOneWidget);
      expect(harness.controller.findController!.isRevealed, isTrue);

      // A second Escape with the list closed closes the find bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_findFieldKey), findsNothing);
      expect(harness.controller.findController!.isRevealed, isFalse);
    });
  });

  group('history storage seam and workspace/never semantics', () {
    testWidgets(
      'host onHistoryLoad/onHistoryStore backs workspace history shared by '
      'editors',
      (WidgetTester tester) async {
        final Map<String, String> hostStore = <String, String>{};
        String? load(String key) => hostStore[key];
        void store(String key, String value) => hostStore[key] = value;

        final _Harness first = await _pumpEditor(
          tester,
          onHistoryLoad: load,
          onHistoryStore: store,
        );
        await _openFind(tester, first.controller);
        await _submitFind(tester, 'alpha');

        // The host seam receives the serialized workspace history under the
        // upstream key; the process-wide default store stays untouched.
        expect(hostStore['workbench.find.history'], '["alpha"]');
        expect(SemiCodeEditor.defaultHistoryStorage.values, isEmpty);

        // Unmount the editor so a genuinely fresh SemiCodeEditor state reads
        // the workspace history through onHistoryLoad.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        final _Harness second = await _pumpEditor(
          tester,
          text: 'alpha beta',
          onHistoryLoad: load,
          onHistoryStore: store,
        );
        await _openFind(tester, second.controller);
        await _openFindHistory(tester);
        expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
        expect(_entryText(tester, _findEntryPrefix, 0), 'alpha');

        await tester.tap(
          find.byKey(const ValueKey<String>('monaco-find-history-entry-0')),
        );
        await tester.pump();
        expect(_findFieldText(tester), 'alpha');
        expect(second.controller.findController!.options.searchString, 'alpha');
        expect(second.controller.findController!.matchCount, 1);
      },
    );

    testWidgets(
      'workspace history is shared across editors through the process-wide '
      'default storage',
      (WidgetTester tester) async {
        final _Harness first = await _pumpEditor(tester);
        await _openFind(tester, first.controller);
        await _submitFind(tester, 'alpha');
        expect(
          SemiCodeEditor.defaultHistoryStorage.values['workbench.find.history'],
          '["alpha"]',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        final _Harness second = await _pumpEditor(
          tester,
          text: 'alpha beta',
        );
        await _openFind(tester, second.controller);
        await _openFindHistory(tester);
        expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
        expect(_entryText(tester, _findEntryPrefix, 0), 'alpha');
      },
    );

    testWidgets(
      'never keeps a throwaway session history: recall works, nothing persists',
      (WidgetTester tester) async {
        final Map<String, String> hostStore = <String, String>{};
        String? load(String key) => hostStore[key];
        void store(String key, String value) => hostStore[key] = value;
        final MonacoEditorOptions neverOptions = MonacoEditorOptions(
          find: MonacoFindOptions(
            history: MonacoFindHistory.never,
            replaceHistory: MonacoFindHistory.never,
          ),
        );

        final _Harness first = await _pumpEditor(
          tester,
          options: neverOptions,
          onHistoryLoad: load,
          onHistoryStore: store,
        );
        await _openFind(tester, first.controller);
        await _submitFind(tester, 'alpha');
        await _submitFind(tester, 'beta');

        // Upstream `findWidget.ts:1016`: `'never'` passes `new Set([])` to the
        // input, so the session still records (recall/list work) but neither
        // storage seam is written.
        expect(hostStore, isEmpty);
        expect(SemiCodeEditor.defaultHistoryStorage.values, isEmpty);

        await _focusFindField(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(_findFieldText(tester), 'alpha');
        expect(
          first.controller.findController!.options.searchString,
          'alpha',
        );

        await _openFindHistory(tester);
        expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
        expect(_entryText(tester, _findEntryPrefix, 0), 'beta');
        expect(_entryText(tester, _findEntryPrefix, 1), 'alpha');

        // A fresh 'never' editor starts from an empty throwaway Set: the
        // recalled terms are not persisted across editors.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final _Harness second = await _pumpEditor(
          tester,
          text: 'alpha beta',
          options: neverOptions,
          onHistoryLoad: load,
          onHistoryStore: store,
        );
        await _openFind(tester, second.controller);
        // `actions.find` seeds from the selection at the caret; clear it so
        // opening the dropdown cannot remember that seed as a history entry.
        await tester.enterText(find.byKey(_findFieldKey), '');
        await tester.pump();
        await tester.tap(find.byKey(_findHistoryButtonKey));
        await tester.pump();
        expect(find.byKey(_findHistoryDropdownKey), findsNothing);
        expect(SemiCodeEditor.defaultHistoryStorage.values, isEmpty);
        expect(hostStore, isEmpty);
      },
    );

    testWidgets(
      'flipping editor.find.history to never stops persisting and swaps to a '
      'throwaway session Set',
      (WidgetTester tester) async {
        final Map<String, String> hostStore = <String, String>{};
        String? load(String key) => hostStore[key];
        void store(String key, String value) => hostStore[key] = value;

        final _Harness harness = await _pumpEditor(
          tester,
          onHistoryLoad: load,
          onHistoryStore: store,
        );
        await _openFind(tester, harness.controller);
        await _submitFind(tester, 'alpha');
        expect(hostStore['workbench.find.history'], '["alpha"]');

        harness.controller.options = harness.controller.options.copyWith(
          find: harness.controller.options.find.copyWith(
            history: MonacoFindHistory.never,
          ),
        );
        await tester.pump();

        await _submitFind(tester, 'beta');
        // `never` writes nothing; the workspace store keeps only `alpha`.
        expect(hostStore['workbench.find.history'], '["alpha"]');
        expect(
          SemiCodeEditor.defaultHistoryStorage.values,
          isEmpty,
          reason: 'the host seam replaced the default storage',
        );

        // The rebuilt model is the throwaway Set: only this session's `beta`
        // is listed, and it is recalled by Up.
        await _openFindHistory(tester);
        expect(find.byKey(_findHistoryDropdownKey), findsOneWidget);
        expect(_entryText(tester, _findEntryPrefix, 0), 'beta');
        expect(find.byKey(const ValueKey<String>('monaco-find-history-entry-1')),
            findsNothing);
        await tester.tap(
          find.byKey(const ValueKey<String>('monaco-find-history-entry-0')),
        );
        await tester.pump();
        expect(_findFieldText(tester), 'beta');
        expect(harness.controller.findController!.options.searchString, 'beta');
      },
    );
  });
}
