import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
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
  return controller;
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  LogicalKeyboardKey? secondModifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (secondModifier != null) await tester.sendKeyDownEvent(secondModifier);
  await tester.sendKeyEvent(key);
  if (secondModifier != null) await tester.sendKeyUpEvent(secondModifier);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('macOS uses Cmd+F for find and Cmd+Alt+F for replace', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await _pumpEditor(tester, text: 'foo bar foo');

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyF,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      secondModifier: LogicalKeyboardKey.altLeft,
      key: LogicalKeyboardKey.keyF,
    );
    final TextField replace = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-find-replace')),
    );
    expect(replace.focusNode?.hasFocus, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS Ctrl+G goes to line and Cmd+G does not open it', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await _pumpEditor(tester, text: 'one\ntwo\nthree');

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.metaLeft,
      key: LogicalKeyboardKey.keyG,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
      findsNothing,
    );

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.controlLeft,
      key: LogicalKeyboardKey.keyG,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS Ctrl+H deletes left instead of opening find', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abc',
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    await tester.pump();

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.controlLeft,
      key: LogicalKeyboardKey.keyH,
    );
    expect(controller.value, 'ab');
    expect(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      findsNothing,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Windows Ctrl+H starts replace and Ctrl+G goes to line', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await _pumpEditor(tester, text: 'one\ntwo');

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.controlLeft,
      key: LogicalKeyboardKey.keyH,
    );
    final TextField replace = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-find-replace')),
    );
    expect(replace.focusNode?.hasFocus, isTrue);
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
      findsNothing,
    );

    await _sendChord(
      tester,
      modifier: LogicalKeyboardKey.controlLeft,
      key: LogicalKeyboardKey.keyG,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
