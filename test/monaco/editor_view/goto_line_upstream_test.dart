// Upstream-derived widget tests for goto line (MON-F-24).
//
// Reference: `contrib/quickAccess/browser/gotoLineQuickAccess.ts` (typing
// previews and reveals the target, Enter navigates, invalid input does nothing,
// Escape cancels) and its parser test.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _fieldKey = ValueKey<String>('monaco-goto-line');
const ValueKey<String> _previewKey = ValueKey<String>(
  'monaco-goto-line-preview',
);

String _previewText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_previewKey)).data ?? '';

Future<
  ({
    MonacoEditorController controller,
    FocusNode focus,
    EditorScrollState scroll,
  })
>
_pump(WidgetTester tester, {String text = 'one\ntwo\nthree'}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  final FocusNode focus = FocusNode();
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        scrollState: scroll,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus, scroll: scroll);
}

Future<void> _openGotoLine(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.controlLeft,
  ], command: LogicalKeyboardKey.keyG);
}

Future<void> _submit(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

List<EditorDecoration> _lineDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  return <EditorDecoration>[
    for (final EditorContentDecorationsLayer layer
        in stack.layers.whereType<EditorContentDecorationsLayer>())
      ...layer.decorations.where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.line,
      ),
  ];
}

void main() {
  setUp(() => GotoLinePreferences.instance.useZeroBasedOffset = false);

  testWidgets(
    'Ctrl+G opens the bar pre-filled with the current line and previews it',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester);
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      await _openGotoLine(tester);

      final Finder field = find.byKey(_fieldKey);
      expect(field, findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, '2');
      expect(_previewText(tester), '按 Enter 转到第 2 行，或输入冒号添加列号。');
      // No navigation happened yet: the selection is still at 2:2.
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
    },
  );

  testWidgets(
    'line:col, line,col and line#col jump to the requested position',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree\nfour');
      for (final (String input, Position expected) in <(String, Position)>[
        ('3:2', const Position(3, 2)),
        ('2,3', const Position(2, 3)),
        ('4#1', const Position(4, 1)),
        ('  2 : 3 ', const Position(2, 3)),
      ]) {
        await _openGotoLine(tester);
        await tester.enterText(find.byKey(_fieldKey), input);
        await tester.pump();
        await _submit(tester);
        expect(
          env.controller.primarySelection,
          Selection.collapsed(expected),
          reason: input,
        );
        expect(find.byKey(_fieldKey), findsNothing, reason: input);
      }
    },
  );

  testWidgets(
    'negative lines count from the end and out-of-range lines clamp',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree\nfour');
      for (final (String input, int line) in <(String, int)>[
        ('-1', 4),
        ('-4', 1),
        ('-100', 1),
        ('0', 1),
        ('99', 4),
      ]) {
        await _openGotoLine(tester);
        await tester.enterText(find.byKey(_fieldKey), input);
        await tester.pump();
        await _submit(tester);
        expect(
          env.controller.primarySelection,
          Selection.collapsed(Position(line, 1)),
          reason: input,
        );
      }
    },
  );

  testWidgets('visible columns map tabs back to model columns', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      EditorScrollState scroll,
    })
    env = await _pump(tester, text: '\tline 1\n\tline 2');
    await _openGotoLine(tester);
    await tester.enterText(find.byKey(_fieldKey), '1:4');
    await tester.pump();
    expect(_previewText(tester), '按 Enter 转到第 1 行第 4 列。');
    await _submit(tester);
    expect(
      env.controller.primarySelection,
      Selection.collapsed(const Position(1, 2)),
    );
  });

  testWidgets(
    'typing previews and reveals without moving the selection; Enter navigates',
    (WidgetTester tester) async {
      final String text = List<String>.generate(
        80,
        (int i) => 'line $i',
      ).join('\n');
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: text);
      await _openGotoLine(tester);
      final Selection before = env.controller.primarySelection;
      await tester.enterText(find.byKey(_fieldKey), '60:3');
      await tester.pump();
      expect(_previewText(tester), '按 Enter 转到第 60 行第 3 列。');
      // Preview revealed line 60 in the viewport but did not move the caret.
      expect(env.scroll.scrollTop, greaterThan(0));
      expect(env.controller.primarySelection, before);
      await _submit(tester);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(60, 3)),
      );
      expect(find.byKey(_fieldKey), findsNothing);
    },
  );

  testWidgets(
    'offset mode (::offset) previews and jumps using 1-based offsets',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'line 1\nline 2\nline 3');
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '::10');
      await tester.pump();
      expect(_previewText(tester), '按 Enter 转到第 2 行第 3 列。');
      await _submit(tester);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 3)),
      );
    },
  );

  testWidgets(
    'a single leading colon is the quick-access prefix (:3 = line 3)',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree');
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), ':3');
      await tester.pump();
      expect(_previewText(tester), '按 Enter 转到第 3 行，或输入冒号添加列号。');
      await _submit(tester);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(3, 1)),
      );
    },
  );

  testWidgets(
    'invalid input shows a prompt, Enter keeps the picker open and does not navigate',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree');
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), 'abc');
      await tester.pump();
      expect(_previewText(tester), '输入要转到的行号（1 至 3）。');
      await _submit(tester);
      // Upstream `onDidAccept` returns early when `item.lineNumber` is falsy.
      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
    },
  );

  testWidgets(
    'Escape closes the bar without navigating or changing the selection',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree');
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '3:2');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_fieldKey), findsNothing);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
    },
  );

  testWidgets('invalid preview does not scroll the viewport away', (
    WidgetTester tester,
  ) async {
    final String text = List<String>.generate(
      80,
      (int i) => 'line $i',
    ).join('\n');
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      EditorScrollState scroll,
    })
    env = await _pump(tester, text: text);
    await _openGotoLine(tester);
    final double before = env.scroll.scrollTop;
    await tester.enterText(find.byKey(_fieldKey), 'zzz');
    await tester.pump();
    expect(_previewText(tester), '输入要转到的行号（1 至 80）。');
    expect(env.scroll.scrollTop, before);
  });

  testWidgets(
    '::offset offers the zero-based toggle and persists gotoLine.useZeroBasedOffset',
    (WidgetTester tester) async {
      expect(GotoLinePreferences.storageKey, 'gotoLine.useZeroBasedOffset');
      expect(GotoLinePreferences.instance.useZeroBasedOffset, isFalse);
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester);
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '::5');
      await tester.pump();
      // Offset 5 is 1-based by default -> 0-based offset 4 = line 2, col 1.
      expect(_previewText(tester), '按 Enter 转到第 2 行第 1 列。');
      final Finder toggle = find.byKey(
        const ValueKey<String>('monaco-goto-line-zero-based-toggle'),
      );
      expect(toggle, findsOneWidget);
      expect(find.text('0 基偏移：关'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pump();
      expect(GotoLinePreferences.instance.useZeroBasedOffset, isTrue);
      // Offset 5 is now 0-based -> line 2, col 2.
      expect(_previewText(tester), '按 Enter 转到第 2 行第 2 列。');
      expect(find.text('0 基偏移：开'), findsOneWidget);
      await _submit(tester);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );

      // The preference persists for the next picker open (application storage).
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '::1');
      await tester.pump();
      expect(find.text('0 基偏移：开'), findsOneWidget);
      expect(_previewText(tester), '按 Enter 转到第 1 行第 2 列。');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Line input never shows the offset toggle.
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '2');
      await tester.pump();
      expect(toggle, findsNothing);
    },
  );

  testWidgets(
    'the preview highlights the target line and removes the decoration on cancel/invalid input',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: 'one\ntwo\nthree');
      expect(_lineDecorations(tester), isEmpty);
      await _openGotoLine(tester);
      await tester.enterText(find.byKey(_fieldKey), '2:2');
      await tester.pump();
      expect(_lineDecorations(tester), hasLength(1));
      expect(_lineDecorations(tester).single.range.startLineNumber, 2);
      expect(_lineDecorations(tester).single.range.endLineNumber, 2);

      // Typing again updates the highlighted line.
      await tester.enterText(find.byKey(_fieldKey), '3');
      await tester.pump();
      expect(_lineDecorations(tester).single.range.startLineNumber, 3);

      // Invalid input clears the decoration.
      await tester.enterText(find.byKey(_fieldKey), 'zzz');
      await tester.pump();
      expect(_lineDecorations(tester), isEmpty);

      // A valid preview closed with Escape also clears it.
      await tester.enterText(find.byKey(_fieldKey), '2');
      await tester.pump();
      expect(_lineDecorations(tester), hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_lineDecorations(tester), isEmpty);
      expect(env.controller.primarySelection, Selection.collapsed(const Position(1, 1)));
    },
  );
}
