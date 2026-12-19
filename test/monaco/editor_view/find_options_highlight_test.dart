// `contrib/multicursor` `MultiCursorSession._getNextMatch/_getPreviousMatch`
// call `_highlightFindOptions()` (`multicursor.ts:394,445,462`), which is a
// no-op unless the session uses the Find widget's options
// (`usesFindOptions === selectedTextMatchMode === 'findOptions'`, :471-475).
// The call reaches `CommonFindController.highlightFindOptions`
// (`findController.ts:525-532`): with the find bar hidden it shows the
// `FindOptionsWidget` for 2000ms (`findOptionsWidget.ts:147-156`).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _widget = ValueKey<String>('monaco-find-options-widget');

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  MonacoSelectedTextMatchMode mode = MonacoSelectedTextMatchMode.findOptions,
  String text = 'foo Foo',
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(selectedTextMatchMode: mode),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(controller: controller),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
  await tester.pump();
  return controller;
}

void main() {
  testWidgets('findOptions shows the find options widget for 2s', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(tester);
    expect(find.byKey(_widget), findsNothing);

    controller.executeCommand('editor.action.addSelectionToNextFindMatch');
    await tester.pump();
    expect(find.byKey(_widget), findsOneWidget);
    // The three toggles upstream renders come with it.
    expect(
      find.byKey(const ValueKey<String>('monaco-find-options-case')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-find-options-whole-word')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-find-options-regex')),
      findsOneWidget,
    );

    // `FindOptionsWidget._hideSoon` runs after 2000ms.
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.byKey(_widget), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(_widget), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('toggling the widget changes the occurrence search options', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(tester);
    controller.executeCommand('editor.action.selectHighlights');
    await tester.pump();
    expect(find.byKey(_widget), findsOneWidget);

    // The widget writes the same state the find bar writes
    // (`this._state.change({ matchCase: ... }, false)`); the occurrence
    // search then honours it, as `getSelectionSearchOptions` reads
    // `findState.matchCase` for the `findOptions` mode.
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-find-options-case')),
    );
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    // `findOptions` mode reads the Find widget's state, which the overlay
    // toggle just changed: only the case-exact `foo` matches now.
    controller.executeCommand('editor.action.selectHighlights');
    await tester.pump();
    expect(controller.selections, hasLength(1));
    expect(controller.selections.single.startColumn, 1);
    expect(controller.selections.single.endColumn, 4);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('caseSensitive/caseInsensitive sessions do not show it', (
    WidgetTester tester,
  ) async {
    for (final MonacoSelectedTextMatchMode mode
        in <MonacoSelectedTextMatchMode>[
          MonacoSelectedTextMatchMode.caseSensitive,
          MonacoSelectedTextMatchMode.caseInsensitive,
        ]) {
      final MonacoEditorController controller = await _pump(tester, mode: mode);
      controller.executeCommand('editor.action.addSelectionToNextFindMatch');
      await tester.pump();
      // `usesFindOptions` is false, so `_highlightFindOptions` returns early.
      expect(find.byKey(_widget), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
