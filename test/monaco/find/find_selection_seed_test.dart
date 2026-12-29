// The find widget's search-string seed must come from the **primary** selection
// only, whatever the cursor count — the `getSelectionSearchString` contract of
// `src/vs/editor/contrib/find/browser/findController.ts` (VS Code `bfbf12b35b9`).
//
// Upstream reference:
//   * `findController.ts:43-64` `getSelectionSearchString(editor,
//     seedSearchStringFromSelection, seedSearchStringFromNonEmptySelection)`:
//     `const selection = editor.getSelection()` — the primary selection only;
//     the other cursors are never consulted. Rules: seed when the mode is
//     `'multiple'`, or when the mode is `'single'` and the selection does not
//     span lines; a collapsed caret seeds `getConfiguredWordAtPosition(...).word`
//     unless `seedSearchStringFromNonEmptySelection`; a non-empty selection
//     seeds `model.getValueInRange(selection)` while
//     `getValueLengthInRange < SEARCH_STRING_MAX_LENGTH`, else null.
//   * `findController.ts:590-592` `StartFindAction` maps
//     `editor.find.seedSearchStringFromSelection` onto
//     `'single' | 'none'` + `seedSearchStringFromNonEmptySelection =
//     option === 'selection'` and arms the global find clipboard.
//   * `findController.ts:690-692` `StartFindWithSelectionAction` (Cmd/Ctrl+E)
//     passes `'multiple'`, `seedSearchStringFromNonEmptySelection: false`.
//
// The widget used to gate the seed on `_controller.selections.length == 1`, so
// `seedSearchStringFromSelection: 'selection'` with two cursors seeded `''`
// where upstream seeds the primary selection's text (the deviation that
// `options_behavior_test.dart` pinned).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_start.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _countKey = ValueKey<String>('monaco-find-count');

typedef _Harness = ({MonacoEditorController controller, FocusNode focus});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  required String text,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 500,
          height: 240,
          child: SemiCodeEditor(controller: controller, focusNode: focus),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

String _searchText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_searchKey)).controller!.text;

int _countTotal(WidgetTester tester) => int.parse(
  (tester.widget<Text>(find.byKey(_countKey)).data ?? '').split('/').last,
);

/// `editor.find.seedSearchStringFromSelection: 'always'` (the default) maps to
/// `seedSearchStringFromSelection: 'single'` with no non-empty-only guard.
MonacoEditorOptions _optionsWith(MonacoSeedSearchStringFromSelection mode) =>
    MonacoEditorOptions(
      find: MonacoFindOptions(seedSearchStringFromSelection: mode),
    );

/// Opens the find widget through `StartFindAction` (`actions.find`).
Future<String> _seedFromFind(
  WidgetTester tester,
  _Harness harness, {
  required List<Selection> selections,
}) async {
  harness.controller.setSelections(selections);
  await tester.pump();
  expect(harness.controller.executeCommand('actions.find'), isTrue);
  await tester.pump();
  return _searchText(tester);
}

/// Opens the find widget through `StartFindWithSelectionAction`
/// (`actions.findWithSelection`, Cmd/Ctrl+E).
Future<String> _seedFromFindWithSelection(
  WidgetTester tester,
  _Harness harness, {
  required List<Selection> selections,
}) async {
  harness.controller.setSelections(selections);
  await tester.pump();
  expect(
    harness.controller.executeCommand('actions.findWithSelection'),
    isTrue,
  );
  await tester.pump();
  return _searchText(tester);
}

void main() {
  setUp(() {
    findTextClipboard.clear();
    SemiCodeEditor.resetFindHistoryForTesting();
  });

  group('getSelectionSearchString reads the primary selection only', () {
    test('multi-cursor seeding never looks at the other selections', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo bar baz',
      );
      addTearDown(editor.dispose);
      editor.setSelections(<Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 5, 1, 8),
      ]);
      expect(editor.primarySelection, Selection(1, 1, 1, 4));
      // `'single'`: the primary selection's text, not `''` and not the second
      // cursor's 'bar'.
      expect(getSelectionSearchString(editor), 'foo');
      // `'multiple'` (Cmd/Ctrl+E) reads the same primary selection.
      expect(
        getSelectionSearchString(
          editor,
          seedSearchStringFromSelection: FindSeedSearchString.multiple,
        ),
        'foo',
      );
      // `seedSearchStringFromNonEmptySelection` still gates only the *word*
      // fallback of the primary caret.
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection(1, 5, 1, 8),
      ]);
      expect(
        getSelectionSearchString(
          editor,
          seedSearchStringFromNonEmptySelection: true,
        ),
        isNull,
      );
      expect(getSelectionSearchString(editor), 'foo');
    });
  });

  group('widget: multi-cursor seeding', () {
    testWidgets('"always" seeds the primary selection with several cursors', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester, text: 'foo bar baz');
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[Selection(1, 1, 1, 4), Selection(1, 5, 1, 8)],
        ),
        'foo',
      );
    });

    testWidgets(
      '"selection" seeds the primary selection with several cursors',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'foo bar baz',
          options: _optionsWith(
            MonacoSeedSearchStringFromSelection.singleSelection,
          ),
        );
        // `editor.find.seedSearchStringFromSelection: 'selection'` still seeds
        // a non-empty primary selection — the cursor count is irrelevant
        // (`findController.ts:43-64,590-592`).
        expect(
          await _seedFromFind(
            tester,
            harness,
            selections: <Selection>[
              Selection(1, 1, 1, 4),
              Selection(1, 5, 1, 8),
            ],
          ),
          'foo',
        );
      },
    );

    testWidgets('a collapsed primary seeds the word for "always" only', (
      WidgetTester tester,
    ) async {
      final _Harness always = await _pumpEditor(tester, text: 'foo bar baz');
      // The word at the primary caret — never the secondary selection text.
      expect(
        await _seedFromFind(
          tester,
          always,
          selections: <Selection>[
            Selection.collapsed(const Position(1, 1)),
            Selection(1, 5, 1, 8),
          ],
        ),
        'foo',
      );
    });

    testWidgets('a collapsed primary seeds no word for "selection"', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar baz',
        options: _optionsWith(
          MonacoSeedSearchStringFromSelection.singleSelection,
        ),
      );
      // `seedSearchStringFromNonEmptySelection` suppresses the word fallback
      // and the secondary selection must not leak in either.
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[
            Selection.collapsed(const Position(1, 1)),
            Selection(1, 5, 1, 8),
          ],
        ),
        '',
      );
    });

    testWidgets('"never" seeds nothing with several cursors', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar baz',
        options: _optionsWith(MonacoSeedSearchStringFromSelection.never),
      );
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[Selection(1, 1, 1, 4), Selection(1, 5, 1, 8)],
        ),
        '',
      );
    });

    testWidgets('a multi-line primary never seeds in "single" mode', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester, text: 'foo\nfoo');
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[
            Selection(1, 1, 2, 4),
            Selection.collapsed(const Position(2, 4)),
          ],
        ),
        '',
      );
    });

    testWidgets('the global clipboard fallback still applies with several '
        'cursors', (WidgetTester tester) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar baz',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[
            Selection.collapsed(const Position(1, 1)),
            Selection(1, 5, 1, 8),
          ],
        ),
        'baz',
      );
    });
  });

  group('widget: StartFindWithSelectionAction (Cmd/Ctrl+E)', () {
    testWidgets('seeds the primary selection with several cursors', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar baz',
        options: _optionsWith(MonacoSeedSearchStringFromSelection.never),
      );
      // `'multiple'` ignores the option entirely (`findController.ts:690-692`).
      expect(
        await _seedFromFindWithSelection(
          tester,
          harness,
          selections: <Selection>[Selection(1, 1, 1, 4), Selection(1, 5, 1, 8)],
        ),
        'foo',
      );
    });

    testWidgets('seeds a multi-line primary selection', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester, text: 'foo\nfoo');
      // issue #47400: Cmd/Ctrl+E feeds several lines into the find widget.
      expect(
        await _seedFromFindWithSelection(
          tester,
          harness,
          selections: <Selection>[Selection(1, 1, 2, 4)],
        ),
        'foo\nfoo',
      );
    });

    testWidgets('falls back to the word at a collapsed primary caret', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar baz',
        options: _optionsWith(
          MonacoSeedSearchStringFromSelection.singleSelection,
        ),
      );
      // issue #109756: Cmd/Ctrl+E with an empty cursor still works —
      // `multiple` mode keeps the word-at-position fallback.
      expect(
        await _seedFromFindWithSelection(
          tester,
          harness,
          selections: <Selection>[
            Selection.collapsed(const Position(1, 1)),
            Selection(1, 5, 1, 8),
          ],
        ),
        'foo',
      );
    });
  });

  group('widget: search scope with several cursors', () {
    testWidgets('autoFindInSelection scopes to every non-empty selection', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo\nfoo\nfoo',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            autoFindInSelection: MonacoAutoFindInSelection.always,
          ),
        ),
      );
      // Both selections are in the scope: lines 1 and 3 report two matches,
      // the whole document would report three.
      expect(
        await _seedFromFind(
          tester,
          harness,
          selections: <Selection>[Selection(1, 1, 1, 4), Selection(3, 1, 3, 4)],
        ),
        'foo',
      );
      await tester.pump();
      expect(_countTotal(tester), 2);
    });
  });
}
