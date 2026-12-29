// Find-start seeding with the *configured* word at the caret plus the two
// remaining find-seed guards (wave175 report §7):
//
//   * `findController.ts:54` `getSelectionSearchString` seeds
//     `editor.getConfiguredWordAtPosition(...).word`, so the seed follows the
//     `wordSeparators` option (the model-level `model.getWordAtPosition`
//     regex does not read that option).
//   * `findController.ts:341` `'multiple'` seeds only when
//     `!opts.updateSearchScope`.
//   * `findController.ts:690-692` `StartFindWithSelectionAction` (Cmd/Ctrl+E)
//     passes `seedSearchStringFromGlobalClipboard: false`, so the widget never
//     falls back to the shared find clipboard for that action.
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

MonacoEditorController _editor(String text, {MonacoEditorOptions? options}) {
  final MonacoEditorController editor = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: options,
  );
  addTearDown(editor.dispose);
  return editor;
}

void main() {
  setUp(() {
    findTextClipboard.clear();
    SemiCodeEditor.resetFindHistoryForTesting();
  });

  group(
    'word seed honours the wordSeparators option (findController.ts:54)',
    () {
      test('default separators keep `_foo` together', () {
        final MonacoEditorController editor = _editor('_foo bar');
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
        expect(getSelectionSearchString(editor), '_foo');
      });

      test('a custom `_` separator splits `_foo` into `_` + `foo`', () {
        final MonacoEditorController editor = _editor(
          '_foo bar',
          options: MonacoEditorOptions(wordSeparators: '_'),
        );
        // The caret sits on `f`: the Regular word containing it is `foo`.
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
        expect(getSelectionSearchString(editor), 'foo');
        // The caret sits on the separator itself → no Regular word → no seed.
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        expect(getSelectionSearchString(editor), isNull);
        // The caret sits on `o` — still `foo`, never `_foo`.
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 4)),
        ]);
        expect(getSelectionSearchString(editor), 'foo');
      });

      testWidgets('the widget seeds the configured word (actions.find)', (
        WidgetTester tester,
      ) async {
        final _Harness harness = await _pumpEditor(
          tester,
          text: '_foo bar',
          options: MonacoEditorOptions(wordSeparators: '_'),
        );
        harness.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
        await tester.pump();
        expect(harness.controller.executeCommand('actions.find'), isTrue);
        await tester.pump();
        expect(_searchText(tester), 'foo');
      });
    },
  );

  group(
    "'multiple' seeds only without updateSearchScope (findController.ts:341)",
    () {
      test('updateSearchScope: true suppresses the selection seed', () {
        final MonacoEditorController editor = _editor('foo bar');
        editor.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        final FindController find = FindController(editor);
        addTearDown(find.dispose);
        find.startFind(
          const FindStartOptions(
            seed: FindStartSeedOptions.withSelection,
            updateSearchScope: true,
          ),
        );
        expect(find.options.searchString, '');
        // The scope itself is still taken from the selection.
        expect(find.searchScopes, isNotNull);
        expect(find.searchScopes!.length, 1);
        expect(find.searchScopes!.single.startColumn, 1);
        expect(find.searchScopes!.single.endColumn, 4);
      });

      test('updateSearchScope: false still seeds the selection', () {
        final MonacoEditorController editor = _editor('foo bar');
        editor.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        final FindController find = FindController(editor);
        addTearDown(find.dispose);
        find.startFind(
          const FindStartOptions(seed: FindStartSeedOptions.withSelection),
        );
        expect(find.options.searchString, 'foo');
      });

      test("'single' seeds even with updateSearchScope: true", () {
        final MonacoEditorController editor = _editor('foo bar');
        editor.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        final FindController find = FindController(editor);
        addTearDown(find.dispose);
        find.startFind(
          const FindStartOptions(
            seed: FindStartSeedOptions(),
            updateSearchScope: true,
          ),
        );
        expect(find.options.searchString, 'foo');
      });

      testWidgets(
        "Cmd/Ctrl+E with autoFindInSelection 'always' does not seed",
        (WidgetTester tester) async {
          final _Harness harness = await _pumpEditor(
            tester,
            text: 'foo bar',
            options: MonacoEditorOptions(
              find: MonacoFindOptions(
                autoFindInSelection: MonacoAutoFindInSelection.always,
              ),
            ),
          );
          harness.controller.setSelections(<Selection>[
            Selection.collapsed(const Position(1, 2)),
          ]);
          await tester.pump();
          expect(
            harness.controller.executeCommand('actions.findWithSelection'),
            isTrue,
          );
          await tester.pump();
          // `opts.updateSearchScope` is true (`autoFindInSelection: 'always'`
          // ORs in before the seed block), so the `'multiple'` branch is
          // skipped and no non-empty selection exists to scope either.
          expect(_searchText(tester), '');
        },
      );
    },
  );

  group('Cmd/Ctrl+E never reads the global clipboard (findController.ts:690-692)', () {
    testWidgets("StartFindAction with 'never' does fall back to it", (
      WidgetTester tester,
    ) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo bar',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(harness.controller.executeCommand('actions.find'), isTrue);
      await tester.pump();
      expect(_searchText(tester), 'baz');
    });

    testWidgets('StartFindWithSelectionAction keeps the search string empty', (
      WidgetTester tester,
    ) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'foo    bar',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(globalFindClipboard: true),
        ),
      );
      // The caret parks in the middle of the four-space run (columns 4-7):
      // neither `foo` (end 3) nor `bar` (start 7) contains `column - 1 = 5`,
      // so `getConfiguredWordAtPosition` is null and — unlike a plain find
      // start — Cmd/Ctrl+E must not fall back to the shared clipboard.
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await tester.pump();
      expect(
        harness.controller.executeCommand('actions.findWithSelection'),
        isTrue,
      );
      await tester.pump();
      expect(_searchText(tester), '');
    });
  });
}
