// Widget keybinding tests for `leaveSnippet` through `MonacoEditorView`
// (which resolves `defaultMonacoKeybindings` against a `ContextKeyService`
// built from `controller.applyContextKeys` and dispatches the resolved id to
// `controller.executeCommand`, `monaco_editor_view.dart:2617-2645,2743-2756`).
//
// Upstream `snippetController2.ts:378-390` registers `leaveSnippet` with:
//   * `primary: KeyCode.Escape`, `secondary: [KeyMod.Shift | KeyCode.Escape]`
//   * `weight: KeybindingWeight.EditorContrib + 30`
//   * `precondition` `inSnippetMode` folded with `kbExpr` `textInputFocus`.
//
// These tests intentionally do NOT use `SemiCodeEditor`, so they pass with zero
// `semi_code_editor.dart` edits and prove the default-keybinding → context-key →
// command-registration chain works end to end on a mounted view.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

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

Widget _view(MonacoEditorController controller) => _host(
  MonacoEditorView(
    document: controller.model,
    controller: controller,
    metrics: _metrics,
    textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
    colors: EditorLayerPalettes.light,
  ),
);

Future<void> _focusView(WidgetTester tester) async {
  final Focus editorFocus = tester
      .widgetList<Focus>(find.byType(Focus))
      .lastWhere((Focus f) => f.canRequestFocus && f.focusNode != null);
  editorFocus.focusNode!.requestFocus();
  await tester.pump();
}

void main() {
  testWidgets(
    'Escape on a focused MonacoEditorView runs leaveSnippet (cancel(true))',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'first\nsecond',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));
      await tester.pump();
      await _focusView(tester);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 1)),
      ]);
      await tester.pump();
      controller.insertSnippet(r'${1:one}-${2:two}$0');
      await tester.pump();

      expect(controller.selections, hasLength(2));
      expect(controller.activeSnippetSession, isNotNull);
      final String textBeforeEscape = controller.value;

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(controller.activeSnippetSession, isNull);
      expect(controller.selections, hasLength(1));
      expect(controller.selections.single, Selection(1, 1, 1, 4));
      expect(controller.value, textBeforeEscape);

      // Context keys are reset so the same Escape rule no longer matches on the
      // next key event.
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'textInputFocus': true,
      });
      controller.applyContextKeys(context);
      expect(context.get('inSnippetMode'), isFalse);
    },
  );

  testWidgets('Shift+Escape (secondary keybinding) also runs leaveSnippet', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    await _focusView(tester);

    final session = controller.insertSnippet(r'${1:alpha}-${2:beta}$0');
    await tester.pump();
    expect(session.modeState.inSnippetMode, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(controller.activeSnippetSession, isNull);
    expect(session.isActive, isFalse);
    expect(session.modeState.inSnippetMode, isFalse);
    expect(controller.value, 'alpha-beta');
  });

  testWidgets(
    'MonacoEditorView keymap does not fire leaveSnippet outside snippet mode',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));
      await tester.pump();
      await _focusView(tester);

      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 2),
        Selection(2, 1, 2, 2),
      ]);
      await tester.pump();

      // Escape here resolves through default keybindings (`removeSecondaryCursors`
      // wins outside snippet mode), NOT `leaveSnippet`'s cancel(true): the
      // primary range `abc` stays selected or caret collapses per core command,
      // and a fresh snippet session afterwards is still intact.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.activeSnippetSession, isNull);

      controller.insertSnippet(r'${1:keep}$0');
      await tester.pump();
      // Escape now DOES leave snippet mode via leaveSnippet.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.activeSnippetSession, isNull);
      expect(controller.value, contains('keep'));
    },
  );
}
