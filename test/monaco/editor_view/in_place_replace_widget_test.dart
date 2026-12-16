// Widget-level behaviour for `contrib/inPlaceReplace` (MON-F-29).
//
// Covers the editor end-to-end:
//   * the default `CtrlCmd+Shift+,` / `CtrlCmd+Shift+.` chords resolve through
//     the keymap and run `editor.action.inPlaceReplace.up/down` on the primary
//     selection (Linux Ctrl, macOS Cmd);
//   * the 2px `valueSetReplacement` outline is painted around the inserted
//     value and disappears after 350 ms;
//   * read-only editors do not consume the chord and do not edit;
//   * keyboard undo reverts a replacement as its own step.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  required String text,
  bool readOnly = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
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

Future<void> _pressChord(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool meta = false,
  bool shift = false,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

List<EditorDecoration> _decorations(WidgetTester tester) =>
    tester.widget<MonacoEditorView>(find.byType(MonacoEditorView)).decorations;

Iterable<EditorDecoration> _replacementHighlights(WidgetTester tester) =>
    _decorations(tester).where(
      (EditorDecoration d) =>
          d.kind == EditorDecorationKind.valueSetReplacement,
    );

void _testPlatform(
  String description,
  Future<void> Function(WidgetTester tester) body, {
  required TargetPlatform platform,
}) {
  testWidgets(description, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  _testPlatform(
    'Ctrl+Shift+. replaces with the next value and outlines it for 350 ms',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'const x = true;');
      editor.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 13)),
      ]);
      await tester.pump();

      await _pressChord(
        tester,
        LogicalKeyboardKey.period,
        ctrl: true,
        shift: true,
      );
      expect(editor.controller.value, 'const x = false;');
      expect(editor.controller.primarySelection, Selection(1, 11, 1, 16));
      final Iterable<EditorDecoration> highlights = _replacementHighlights(
        tester,
      );
      expect(highlights, hasLength(1));
      expect(highlights.single.range.startColumn, 11);
      expect(highlights.single.range.endColumn, 16);

      // Still painted just before the 350 ms timeout.
      await tester.pump(const Duration(milliseconds: 300));
      expect(_replacementHighlights(tester), hasLength(1));

      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(_replacementHighlights(tester), isEmpty);
      // No timers are left behind.
      expect(editor.controller.inPlaceReplaceHighlight, isNull);
    },
    platform: TargetPlatform.linux,
  );

  _testPlatform(
    'Ctrl+Shift+, replaces with the previous value (value-set wrap)',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'Private');
      editor.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      await _pressChord(
        tester,
        LogicalKeyboardKey.comma,
        ctrl: true,
        shift: true,
      );
      expect(editor.controller.value, 'WriteOnly');
      expect(editor.controller.primarySelection, Selection(1, 1, 1, 10));
      expect(_replacementHighlights(tester), hasLength(1));

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(_replacementHighlights(tester), isEmpty);
    },
    platform: TargetPlatform.linux,
  );

  _testPlatform('Cmd+Shift+. and Cmd+Shift+, follow the macOS keymap', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: '5');
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();

    await _pressChord(
      tester,
      LogicalKeyboardKey.period,
      meta: true,
      shift: true,
    );
    expect(editor.controller.value, '6');
    expect(_replacementHighlights(tester), hasLength(1));

    await _pressChord(
      tester,
      LogicalKeyboardKey.comma,
      meta: true,
      shift: true,
    );
    expect(editor.controller.value, '5');
    expect(_replacementHighlights(tester), hasLength(1));

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(_replacementHighlights(tester), isEmpty);
  }, platform: TargetPlatform.macOS);

  _testPlatform('a selected number is replaced as a whole and stays selected', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: '10');
    editor.controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
    await tester.pump();

    await _pressChord(
      tester,
      LogicalKeyboardKey.period,
      ctrl: true,
      shift: true,
    );
    expect(editor.controller.value, '11');
    expect(editor.controller.primarySelection, Selection(1, 1, 1, 3));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }, platform: TargetPlatform.linux);

  _testPlatform('read-only editors ignore the chord and do not edit', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'true', readOnly: true);
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();

    await _pressChord(
      tester,
      LogicalKeyboardKey.period,
      ctrl: true,
      shift: true,
    );
    expect(editor.controller.value, 'true');
    expect(_replacementHighlights(tester), isEmpty);
    expect(editor.controller.canUndo, isFalse);
  }, platform: TargetPlatform.linux);

  _testPlatform('the replacement is its own undo step', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: '1');
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();

    await _pressChord(
      tester,
      LogicalKeyboardKey.period,
      ctrl: true,
      shift: true,
    );
    expect(editor.controller.value, '2');
    await _pressChord(
      tester,
      LogicalKeyboardKey.period,
      ctrl: true,
      shift: true,
    );
    expect(editor.controller.value, '3');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    await _pressChord(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(editor.controller.value, '2');
    await _pressChord(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(editor.controller.value, '1');
  }, platform: TargetPlatform.linux);
}
