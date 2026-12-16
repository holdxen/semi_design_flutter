// Widget-level behaviour of the token inspector (`editor.action.inspectTokens`,
// MON-F-35).
//
// Upstream `standalone/browser/inspectTokens/inspectTokens.ts` opens a content
// widget anchored at the caret when the action runs. The Dart port keeps the
// debug overlay readable: the token under the caret as a heading with its
// character count, the metadata table (language, token type, font style,
// foreground, background), the token range, and the full list of tokens on the
// current line. Escape, the close button, a language change and a model
// (controller) switch close the inspector; moving the caret recomputes it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _widgetKey = ValueKey<String>(
  'monaco-tokens-inspect-widget',
);
const ValueKey<String> _closeKey = ValueKey<String>(
  'monaco-tokens-inspect-close',
);
const ValueKey<String> _emptyKey = ValueKey<String>(
  'monaco-tokens-inspect-empty',
);

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  required String text,
  String languageId = 'json',
  bool readOnly = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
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
          height: 360,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.vs,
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

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

Future<void> _open(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(controller.executeCommand('editor.action.inspectTokens'), isTrue);
  await tester.pump();
}

void main() {
  const String json = '{\n  "name": true\n}';

  testWidgets('opens the overlay for the token under the caret with metadata', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 12)),
    ]);
    await tester.pump();

    expect(find.byKey(_widgetKey), findsNothing);
    await _open(tester, editor.controller);
    expect(editor.controller.inspectTokensVisible, isTrue);
    expect(find.byKey(_widgetKey), findsOneWidget);

    // Heading: token text and its character count.
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), 'true');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-length'), '4 chars');
    // Metadata table (upstream rows + the range requested for the port).
    expect(_textOf(tester, 'monaco-tokens-inspect-language'), 'json');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-type'), 'Other');
    expect(_textOf(tester, 'monaco-tokens-inspect-font-style'), '---');
    expect(_textOf(tester, 'monaco-tokens-inspect-foreground'), '#000000');
    expect(_textOf(tester, 'monaco-tokens-inspect-background'), '#fffffe');
    expect(_textOf(tester, 'monaco-tokens-inspect-range'), '2:11-2:15');
    expect(find.text('language'), findsOneWidget);
    expect(find.text('token type'), findsOneWidget);
    expect(find.text('font style'), findsOneWidget);
    expect(find.text('foreground'), findsOneWidget);
    expect(find.text('background'), findsOneWidget);

    // The whole line is listed: text visualisation, type, language, style and
    // range per token.
    expect(
      _textOf(tester, 'monaco-tokens-inspect-list-title'),
      '第 2 行 Token（5）',
    );
    expect(
      _textOf(tester, 'monaco-tokens-inspect-row-0-text'),
      '··',
      reason: 'leading spaces are visualised as ·',
    );
    expect(_textOf(tester, 'monaco-tokens-inspect-row-0-type'), 'Other');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-1-text'), '"name"');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-1-type'), 'String');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-1-range'), '3-9');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-1-language'), 'json');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-1-font'), '---');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-4-text'), 'true');
    expect(_textOf(tester, 'monaco-tokens-inspect-row-4-type'), 'Other');
  });

  testWidgets('moving the caret recomputes the active token and range', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 12)),
    ]);
    await tester.pump();
    await _open(tester, editor.controller);
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), 'true');

    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 4)),
    ]);
    await tester.pump();
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), '"name"');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-length'), '6 chars');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-type'), 'String');
    expect(_textOf(tester, 'monaco-tokens-inspect-range'), '2:3-2:9');
  });

  testWidgets('Escape closes the inspector and keeps the cursor', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 12)),
    ]);
    await tester.pump();
    await _open(tester, editor.controller);
    expect(find.byKey(_widgetKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isFalse);
    expect(find.byKey(_widgetKey), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
    expect(
      editor.controller.primarySelection,
      Selection.collapsed(const Position(2, 12)),
    );
  });

  testWidgets('Escape closes a topmost quick command before the inspector', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    await _open(tester, editor.controller);
    expect(find.byKey(_widgetKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command')),
      findsOneWidget,
    );
    expect(editor.controller.inspectTokensVisible, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command')),
      findsNothing,
    );
    expect(editor.controller.inspectTokensVisible, isTrue);
    expect(find.byKey(_widgetKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isFalse);
    expect(find.byKey(_widgetKey), findsNothing);
  });

  testWidgets('the close button closes the inspector', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    await _open(tester, editor.controller);
    expect(find.byKey(_widgetKey), findsOneWidget);

    await tester.tap(find.byKey(_closeKey));
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isFalse);
    expect(find.byKey(_widgetKey), findsNothing);
  });

  testWidgets('a language change closes the inspector', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    await _open(tester, editor.controller);
    expect(find.byKey(_widgetKey), findsOneWidget);

    editor.controller.languageId = 'plaintext';
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isFalse);
    expect(find.byKey(_widgetKey), findsNothing);
  });

  testWidgets('replacing the controller (model switch) closes the inspector', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController first = MonacoEditorController(
      text: json,
      languageId: 'json',
    );
    final MonacoEditorController second = MonacoEditorController(
      text: 'true',
      languageId: 'json',
    );
    final FocusNode focus = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    addTearDown(focus.dispose);

    Widget host(MonacoEditorController controller) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 360,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.vs,
          ),
        ),
      ),
    );

    await tester.pumpWidget(host(first));
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await _open(tester, first);
    expect(find.byKey(_widgetKey), findsOneWidget);

    await tester.pumpWidget(host(second));
    await tester.pump();
    expect(first.inspectTokensVisible, isFalse);
    expect(second.inspectTokensVisible, isFalse);
    expect(find.byKey(_widgetKey), findsNothing);

    // The new controller can open its own inspector.
    await _open(tester, second);
    expect(find.byKey(_widgetKey), findsOneWidget);
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), 'true');
    expect(_textOf(tester, 'monaco-tokens-inspect-language'), 'json');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_widgetKey), findsNothing);
  });

  testWidgets('works on a read-only editor and via the command', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'true',
          languageId: 'json',
          readOnly: true,
        );
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    await _open(tester, editor.controller);
    expect(find.byKey(_widgetKey), findsOneWidget);
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), 'true');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-type'), 'Other');
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('languages without a tokenizer use the nullTokenize fallback', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'void main() {}', languageId: 'dart');
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _open(tester, editor.controller);
    // Spaces are visualised as · in the heading and the token row.
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), 'void·main()·{}');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-length'), '14 chars');
    expect(_textOf(tester, 'monaco-tokens-inspect-language'), 'dart');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-type'), 'Other');
    expect(_textOf(tester, 'monaco-tokens-inspect-range'), '1:1-1:15');
    expect(
      _textOf(tester, 'monaco-tokens-inspect-list-title'),
      '第 1 行 Token（1）',
    );
    expect(
      _textOf(tester, 'monaco-tokens-inspect-row-0-text'),
      'void·main()·{}',
    );
  });

  testWidgets('an empty line with no tokens shows the empty state', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: '{\n\n}');
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 1)),
    ]);
    await tester.pump();
    await _open(tester, editor.controller);
    expect(_textOf(tester, 'monaco-tokens-inspect-token'), '');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-length'), '0 chars');
    expect(_textOf(tester, 'monaco-tokens-inspect-token-type'), '-?-');
    expect(_textOf(tester, 'monaco-tokens-inspect-font-style'), '-?-');
    expect(_textOf(tester, 'monaco-tokens-inspect-foreground'), '-?-');
    expect(_textOf(tester, 'monaco-tokens-inspect-background'), '-?-');
    expect(_textOf(tester, 'monaco-tokens-inspect-range'), '-?-');
    expect(find.byKey(_emptyKey), findsOneWidget);
    expect(find.text('无 Token'), findsOneWidget);
    expect(
      _textOf(tester, 'monaco-tokens-inspect-list-title'),
      '第 2 行 Token（0）',
    );
  });

  testWidgets('quick command lists and runs the inspect tokens command', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: json);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pump();
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-quick-command-input')),
      '检查 Token',
    );
    await tester.pump();
    expect(
      find.byKey(
        const ValueKey<String>(
          'monaco-quick-command-item-editor.action.inspectTokens',
        ),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isTrue);
    expect(find.byKey(_widgetKey), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_widgetKey), findsNothing);
  });
}
