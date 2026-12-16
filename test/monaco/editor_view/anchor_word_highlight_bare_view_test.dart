// Bare-view wiring for the `selectionAnchorSet` / `hasWordHighlights` context
// keys.
//
// `MonacoEditorView` resolves default keybindings against
// `controller.applyContextKeys` (via `_keyContext`), so the anchor and word
// highlighter default chords must work without `SemiCodeEditor`'s preview
// handler. These tests drive real key events into a controller-backed bare
// `MonacoEditorView` and read the resulting controller state.
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Future<({MonacoEditorController controller, FocusNode focus})> _pumpBareView(
  WidgetTester tester,
  String text,
) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
  );
  final FocusNode focus = FocusNode();
  addTearDown(() {
    controller.dispose();
    focus.dispose();
  });
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 480,
          height: 240,
          child: MonacoEditorView(
            document: controller.model,
            controller: controller,
            metrics: _metrics,
            textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
            colors: EditorLayerPalettes.light,
            focusNode: focus,
            selection: Range(1, 1, 1, 1),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets(
      'CtrlCmd+K CtrlCmd+B / CtrlCmd+K CtrlCmd+K use selectionAnchorSet on the '
      'bare view', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpBareView(tester, 'abc\ndef');
    final MonacoEditorController controller = editor.controller;

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyK,
    );
    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyB,
    );
    expect(controller.selectionAnchorSet, isTrue);
    expect(controller.selectionAnchor, const Position(1, 2));

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 2)),
    ]);
    await tester.pump();
    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyK,
    );
    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyK,
    );
    expect(controller.primarySelection, Selection(1, 2, 2, 2));
    expect(controller.selectionAnchorSet, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Escape cancels the anchor on the bare view via selectionAnchorSet',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpBareView(tester, 'abc\ndef');
    final MonacoEditorController controller = editor.controller;
    controller.setSelectionAnchor();
    await tester.pump();
    expect(controller.selectionAnchorSet, isTrue);

    await _sendChord(tester, key: LogicalKeyboardKey.escape);
    expect(controller.selectionAnchorSet, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('F7 / Shift+F7 navigate word highlights on the bare view via '
      'hasWordHighlights', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpBareView(tester, 'foo bar foo');
    final MonacoEditorController controller = editor.controller;
    await controller.wordHighlighter.settled;
    await tester.pump();
    expect(controller.hasWordHighlights, isTrue);

    await _sendChord(tester, key: LogicalKeyboardKey.f7);
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 9)),
    );

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.shiftLeft,
      key: LogicalKeyboardKey.f7,
    );
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
