// `matchFindAction(editor, next)` — the F3 / Shift+F3 navigation of
// `NextMatchFindAction` / `PreviousMatchFindAction`, ported from
// `src/vs/editor/contrib/find/browser/findController.ts` (upstream commit
// `bfbf12b35b9`).
//
// Upstream reference:
//   * `matchFindAction(editor, next)` first runs `runMatch()` on the current
//     find state; when that does not land on a match it calls
//     `controller.start({ seedSearchStringFromSelection: searchString.length
//     === 0 && option !== 'never' ? 'single' : 'none',
//     seedSearchStringFromNonEmptySelection: option === 'selection',
//     shouldFocus: NoFocusChange, ... })` and runs the match again.
//   * The find model only exists while the state is revealed
//     (`CommonFindController._onStateChanged` disposes it on hide), so with a
//     hidden widget the first `runMatch()` cannot land: F3 always reveals the
//     widget, seeds the selection/word-at-cursor search string and then
//     navigates.
//   * `findStart.ts` `getSelectionSearchString` supplies the word at the caret
//     when the selection is collapsed (`seedSearchStringFromSelection:
//     'always'`), and nothing when the option is `'never'`.
//
// The observable assertions mirror upstream's editor-observable results: the
// find widget's search string (the seeded string), the editor selection after
// the navigation and `findWidgetVisible`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar foo',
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
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

String _searchText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(_searchKey))
    .controller!
    .text;

Future<void> _pressF3(WidgetTester tester, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.f3);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  testWidgets('hidden F3 seeds the selection and reveals the widget', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    // No find widget yet; the editor holds the selection.
    expect(find.byKey(_searchKey), findsNothing);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isFalse,
    );
    harness.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    harness.focus.requestFocus();
    await tester.pump();

    await _pressF3(tester);

    // `controller.start` revealed the widget and seeded the selected text
    // (`seedSearchStringFromSelection: 'single'`).
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'foo');
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isTrue,
    );
    // `matchFindAction` then ran `moveToNextMatch()` from the selection.
    expect(
      harness.controller.primarySelection,
      Selection(1, 9, 1, 12),
    );
    // `shouldFocus: FindStartFocusAction.NoFocusChange` keeps editor focus.
    expect(harness.focus.hasFocus, isTrue);
  });

  testWidgets('hidden F3 with a collapsed caret seeds the word at the caret', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 6)),
    ]);
    harness.focus.requestFocus();
    await tester.pump();

    await _pressF3(tester);

    // `getSelectionSearchString('single')`'s word-at-cursor fallback.
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'bar');
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isTrue,
    );
    // The single `bar` match is selected.
    expect(harness.controller.primarySelection, Selection(1, 5, 1, 8));
  });

  testWidgets('hidden Shift+F3 seeds the selection and moves to the '
      'previous match', (WidgetTester tester) async {
    final _Harness harness = await _pumpEditor(tester);
    // The caret sits on the second `foo`.
    harness.controller.setSelections(<Selection>[Selection(1, 9, 1, 12)]);
    harness.focus.requestFocus();
    await tester.pump();

    await _pressF3(tester, shift: true);

    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'foo');
    expect(harness.controller.primarySelection, Selection(1, 1, 1, 4));
  });

  testWidgets('hidden F3 does not seed when the option is never', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      options: MonacoEditorOptions(
        find: MonacoFindOptions(
          seedSearchStringFromSelection: MonacoSeedSearchStringFromSelection
              .never,
        ),
      ),
    );
    harness.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    harness.focus.requestFocus();
    await tester.pump();

    await _pressF3(tester);

    // `matchFindAction` passes `seedSearchStringFromSelection: 'none'` when
    // the option is `never`: the widget is revealed, but its search string
    // stays empty and no match is navigated.
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), isEmpty);
    expect(harness.controller.primarySelection, Selection(1, 1, 1, 4));
  });

  testWidgets('F3 with a visible widget only navigates, never reseeds', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    expect(harness.controller.executeCommand('actions.find'), isTrue);
    await tester.pump();
    await tester.enterText(find.byKey(_searchKey), 'foo');
    await tester.pump();
    expect(_searchText(tester), 'foo');

    // Put the editor selection on a different word; a visible widget must not
    // seed from it (`runMatch()` lands on its own first).
    harness.controller.setSelections(<Selection>[Selection(1, 5, 1, 8)]);
    harness.focus.requestFocus();
    await tester.pump();

    await _pressF3(tester);

    expect(_searchText(tester), 'foo');
    expect(harness.controller.primarySelection, Selection(1, 9, 1, 12));
  });
}
