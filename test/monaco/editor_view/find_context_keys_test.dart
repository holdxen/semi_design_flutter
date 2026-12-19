// Find contribution context keys.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/contrib/find/browser/findModel.ts`:
//       - `CONTEXT_FIND_WIDGET_VISIBLE = 'findWidgetVisible'`
//       - `CONTEXT_FIND_INPUT_FOCUSED = 'findInputFocussed'` (upstream keeps the
//         "Focussed" spelling for `when` clauses)
//       - `CONTEXT_REPLACE_INPUT_FOCUSED = 'replaceInputFocussed'`
//       - `CONTEXT_FIND_WIDGET_FOCUSED = 'findWidgetFocused'`
//   * `src/vs/editor/contrib/find/browser/findController.ts`: the visible key
//     is set when the find state is revealed and reset when the widget is
//     hidden (`_onStateChanged`).
//   * `src/vs/editor/contrib/find/browser/findWidget.ts`: the two input focus
//     trackers set their key on focus/blur, and `dom.trackFocus(this._domNode)`
//     keeps `findWidgetFocused` true while *any* element in the widget has
//     focus.
//
// The editor publishes these keys through its key context; tests read the same
// values from `SemiCodeEditorStateOf.findContextKeysForTest`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _replaceKey = ValueKey<String>('monaco-find-replace');
const ValueKey<String> _toggleReplaceKey = ValueKey<String>(
  'monaco-find-toggle-replace',
);

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar foo',
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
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

Future<void> _openFind(WidgetTester tester, _Harness harness) async {
  expect(harness.controller.executeCommand('actions.find'), isTrue);
  // The find widget requests focus for its input in a post-frame callback.
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('findWidgetVisible follows opening and closing the find widget', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isFalse,
    );

    await _openFind(tester, harness);
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isTrue,
    );

    expect(harness.controller.executeCommand('closeFindWidget'), isTrue);
    await tester.pump();
    expect(find.byKey(_searchKey), findsNothing);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isFalse,
    );
  });

  testWidgets('findInputFocussed tracks focus of the find input', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isFalse,
    );

    await _openFind(tester, harness);
    // Opening the widget focuses its input (`FindWidget` `_focusFindInput`).
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isTrue,
    );

    // Moving focus back to the editor blurs the find input.
    harness.focus.requestFocus();
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isFalse,
    );

    // Re-focusing the input sets the key again.
    await tester.showKeyboard(find.byKey(_searchKey));
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isTrue,
    );

    // Closing the widget drops the key.
    expect(harness.controller.executeCommand('closeFindWidget'), isTrue);
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isFalse,
    );
  });

  testWidgets('replaceInputFocussed tracks focus and replace-row visibility', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    expect(
      harness.state.findContextKeysForTest()['replaceInputFocussed'],
      isFalse,
    );

    // `editor.action.startFindReplaceAction` focuses the replace input.
    expect(
      harness.controller.executeCommand('editor.action.startFindReplaceAction'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_replaceKey), findsOneWidget);
    final Map<String, bool> keys = harness.state.findContextKeysForTest();
    expect(keys['replaceInputFocussed'], isTrue);
    expect(keys['findInputFocussed'], isFalse);

    // Moving focus to the find input blurs the replace input.
    await tester.showKeyboard(find.byKey(_searchKey));
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['replaceInputFocussed'],
      isFalse,
    );

    // Focusing the replace input again sets the key.
    await tester.showKeyboard(find.byKey(_replaceKey));
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['replaceInputFocussed'],
      isTrue,
    );

    // Collapsing the replace row removes the focused input from the tree.
    await tester.tap(find.byKey(_toggleReplaceKey));
    await tester.pump();
    expect(find.byKey(_replaceKey), findsNothing);
    expect(
      harness.state.findContextKeysForTest()['replaceInputFocussed'],
      isFalse,
    );
  });

  testWidgets('findWidgetFocused tracks focus anywhere inside the widget', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    expect(
      harness.state.findContextKeysForTest()['findWidgetFocused'],
      isFalse,
    );

    // The find input is part of the widget, so the widget key follows it.
    await _openFind(tester, harness);
    expect(
      harness.state.findContextKeysForTest()['findWidgetFocused'],
      isTrue,
    );

    // Editor focus is outside the find widget.
    harness.focus.requestFocus();
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findWidgetFocused'],
      isFalse,
    );

    // The replace input is also part of the widget.
    expect(
      harness.controller.executeCommand('editor.action.startFindReplaceAction'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findWidgetFocused'],
      isTrue,
    );

    // Closing the widget clears the key.
    expect(harness.controller.executeCommand('closeFindWidget'), isTrue);
    await tester.pump();
    expect(
      harness.state.findContextKeysForTest()['findWidgetFocused'],
      isFalse,
    );
  });
}
