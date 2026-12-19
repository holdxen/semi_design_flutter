// `editor.find.autoFindInSelection` wiring in the find widget.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/common/config/editorOptions.ts` (`EditorFind`):
//     `autoFindInSelection: 'never' | 'always' | 'multiline'`, default `'never'`;
//   * `src/vs/editor/contrib/find/browser/findController.ts`
//     (`FindController._start`): 'always' requests a search-scope update,
//     'never' does not, and 'multiline' only when
//     `selection.startLineNumber !== selection.endLineNumber`;
//   * `src/vs/editor/contrib/find/browser/findController.ts`
//     (`CommonFindController._start`): the scope update sets
//     `searchScope = currentSelections` only when some selection is non-empty.
//
// The widget's find-in-selection toggle is driven by that scope, so the match
// counter shows the restricted count while `autoFindInSelection` applies.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _countKey = ValueKey<String>('monaco-find-count');

Future<MonacoEditorController> _pumpEditor(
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
  return controller;
}

Future<void> _openFind(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

String _countText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_countKey)).data ?? '';

/// The total half of the `current/total` match counter: the value the scope
/// selection changes, independent of where the current match lands.
int _countTotal(WidgetTester tester) =>
    int.parse(_countText(tester).split('/').last);

void main() {
  testWidgets('autoFindInSelection "never" (default) keeps the full scope', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'foo bar\nfoo baz',
    );
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // The search is seeded from the selection ('foo') but the whole document is
    // searched: two matches.
    expect(_countTotal(tester), 2);
    expect(
      tester.widget<TextField>(find.byKey(_searchKey)).controller!.text,
      'foo',
    );
  });

  testWidgets('autoFindInSelection "always" restricts the search to the '
      'selection', (WidgetTester tester) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'foo bar\nfoo baz',
      options: MonacoEditorOptions(
        find: const MonacoFindOptions(
          autoFindInSelection: MonacoAutoFindInSelection.always,
        ),
      ),
    );
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // The scope is the selection, so only its match is reported.
    expect(_countText(tester), '1/1');
  });

  testWidgets('autoFindInSelection "multiline" needs a multi-line selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'foo\nfoo\nfoo',
      options: MonacoEditorOptions(
        find: const MonacoFindOptions(
          autoFindInSelection: MonacoAutoFindInSelection.multiline,
        ),
      ),
    );
    controller.setSelections(<Selection>[Selection(1, 1, 2, 4)]);
    await tester.pump();
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // A multi-line selection cannot seed a single-line search field, so type
    // the search string; the scope (lines 1-2) reports two matches instead of
    // the document's three.
    await tester.enterText(find.byKey(_searchKey), 'foo');
    await tester.pump();
    expect(_countText(tester), '1/2');
  });

  testWidgets('autoFindInSelection "multiline" ignores a single-line '
      'selection', (WidgetTester tester) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'foo\nfoo\nfoo',
      options: MonacoEditorOptions(
        find: const MonacoFindOptions(
          autoFindInSelection: MonacoAutoFindInSelection.multiline,
        ),
      ),
    );
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // No scope: the seeded 'foo' matches all three lines.
    expect(_countTotal(tester), 3);
  });

  testWidgets('a regex find escapes the seeded selection text (issue #6149)', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'var x = (3 * 5)\nvar y = (3 * 5)',
    );
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // `toggleFindRegex` leaves the find state in regex mode; the widget stays
    // open so close it to reach the StartFindAction path again.
    expect(controller.executeCommand('toggleFindRegex'), isTrue);
    await tester.pump();
    expect(controller.executeCommand('closeFindWidget'), isTrue);
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 9, 1, 13)]);
    await tester.pump();
    expect(controller.executeCommand('actions.find'), isTrue);
    await _openFind(tester);
    // `_start` escapes the seeded literal `(3 *` for the regex engine.
    expect(
      tester.widget<TextField>(find.byKey(_searchKey)).controller!.text,
      r'\(3 \*',
    );
    // The escaped literal matches both lines.
    expect(_countTotal(tester), 2);
  });
}
