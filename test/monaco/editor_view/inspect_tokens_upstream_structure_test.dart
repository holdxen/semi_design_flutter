// Upstream structure of the token inspector overlay.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/standalone/browser/inspectTokens/inspectTokens.ts:206-241`
//     — `InspectTokensWidget._compute` resets the content widget to:
//       `h2.tm-token` (`renderTokenText(tokenText)` + `span.tm-token-length`
//       `${len} char|chars`), `hr.tokens-inspect-separator`,
//       `table.tm-metadata-table` with the rows `language`, `token type`,
//       `font style`, `foreground`, `background` (values `-?-` when no token is
//       under the caret), `hr.tokens-inspect-separator`, then
//       `span.tm-token-type` with `tokens1[token1Index].type` (the raw scope
//       name) when a token exists. The widget only ever shows the single token
//       at the cursor position: there is no whole-line token list and no token
//       range row.
//   * `inspectTokens.ts:179-197` — the active token is the last one whose
//     `offset <= position.column - 1`, computed on `position.column`.
//   * `inspectTokens.css:6-46` — the widget is the hover widget (padding 10px,
//     `editorHoverWidget.foreground/background/border`), `tm-token-length` is
//     60% font size floated right and `tm-metadata-value` is monospace,
//     right-aligned.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _widgetKey = ValueKey<String>(
  'monaco-tokens-inspect-widget',
);
const ValueKey<String> _tokenKey = ValueKey<String>(
  'monaco-tokens-inspect-token',
);
const ValueKey<String> _lengthKey = ValueKey<String>(
  'monaco-tokens-inspect-token-length',
);
const ValueKey<String> _scopeKey = ValueKey<String>(
  'monaco-tokens-inspect-token-type-scope',
);

Future<MonacoEditorController> _openInspector(
  WidgetTester tester, {
  required String text,
  String languageId = 'json',
  required Position caret,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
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
  controller.setSelections(<Selection>[Selection.collapsed(caret)]);
  await tester.pump();
  expect(controller.executeCommand('editor.action.inspectTokens'), isTrue);
  await tester.pump();
  expect(find.byKey(_widgetKey), findsOneWidget);
  return controller;
}

String _textOf(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<Text>(find.byKey(key)).data!;

void main() {
  const String json = '{\n  "name": true\n}';

  testWidgets(
    'overlay order: token heading, separator, metadata table, separator, '
    'token type scope (inspectTokens.ts:206-241)',
    (WidgetTester tester) async {
      await _openInspector(tester, text: json, caret: const Position(2, 12));
      // Heading: rendered token text + its char count.
      expect(_textOf(tester, _tokenKey), 'true');
      expect(_textOf(tester, _lengthKey), '4 chars');
      // Metadata rows are appended after the heading and before the scope span.
      final double tokenTop = tester.getTopLeft(find.byKey(_tokenKey)).dy;
      final double scopeTop = tester.getTopLeft(find.byKey(_scopeKey)).dy;
      expect(scopeTop, greaterThan(tokenTop));
      for (final String key in <String>[
        'language',
        'token-type',
        'font-style',
        'foreground',
        'background',
      ]) {
        final Finder row = find.byKey(
          ValueKey<String>('monaco-tokens-inspect-$key'),
        );
        expect(row, findsOneWidget);
        final double rowTop = tester.getTopLeft(row).dy;
        expect(rowTop, greaterThan(tokenTop));
        expect(rowTop, lessThan(scopeTop));
      }
    },
  );

  testWidgets('the scope name is printed below the metadata table '
      '(tokens1[token1Index].type, inspectTokens.ts:240)', (
    WidgetTester tester,
  ) async {
    await _openInspector(tester, text: json, caret: const Position(2, 4));
    // Caret on `"name"` (cols 3..9): the JSON string scope.
    expect(_textOf(tester, _tokenKey), '"name"');
    expect(_textOf(tester, _lengthKey), '6 chars');
    expect(_textOf(tester, _scopeKey), 'string.key.json');

    await _openInspector(tester, text: json, caret: const Position(2, 12));
    expect(_textOf(tester, _scopeKey), 'keyword.json');
  });

  testWidgets('no range row and no whole-line token list are rendered '
      '(upstream has neither)', (WidgetTester tester) async {
    await _openInspector(tester, text: json, caret: const Position(2, 12));
    expect(
      find.byKey(const ValueKey<String>('monaco-tokens-inspect-range')),
      findsNothing,
    );
    expect(find.text('range'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('monaco-tokens-inspect-list-title')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-tokens-inspect-row-0')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-tokens-inspect-empty')),
      findsNothing,
    );
    // Exactly the five upstream metadata rows: no extra row exists.
    final Iterable<Text> labels = tester
        .widgetList<Text>(find.byType(Text))
        .where(
          (Text text) => const <String>{
            'language',
            'token type',
            'font style',
            'foreground',
            'background',
          }.contains(text.data),
        );
    expect(labels, hasLength(5));
  });

  testWidgets('1-character tokens use the singular `1 char` label '
      '(inspectTokens.ts:208)', (WidgetTester tester) async {
    await _openInspector(
      tester,
      text: '{}',
      languageId: 'json',
      caret: const Position(1, 1),
    );
    expect(_textOf(tester, _tokenKey), '{');
    expect(_textOf(tester, _lengthKey), '1 char');
    expect(_textOf(tester, _scopeKey), 'delimiter.bracket.json');
  });

  testWidgets('with no token at the caret every metadata value is -?- and '
      'the scope span is absent (inspectTokens.ts:212-241)', (
    WidgetTester tester,
  ) async {
    await _openInspector(tester, text: json, caret: const Position(2, 1));
    // The leading whitespace token is under the caret: spaces -> ·, length 2.
    expect(_textOf(tester, _tokenKey), '··');
    expect(_textOf(tester, _lengthKey), '2 chars');
    expect(_textOf(tester, _scopeKey), '');
    expect(
      _textOf(tester, const ValueKey<String>('monaco-tokens-inspect-language')),
      'json',
    );

    // An empty line tokenizes to nothing; upstream renders `-?-` everywhere.
    await _openInspector(tester, text: '{\n\n}', caret: const Position(2, 1));
    expect(_textOf(tester, _tokenKey), '');
    expect(_textOf(tester, _lengthKey), '0 chars');
    for (final String key in <String>[
      'language',
      'token-type',
      'font-style',
      'foreground',
      'background',
    ]) {
      expect(
        _textOf(tester, ValueKey<String>('monaco-tokens-inspect-$key')),
        '-?-',
      );
    }
    expect(find.byKey(_scopeKey), findsNothing);
  });

  testWidgets('overlay uses the hover widget palette and 10px padding '
      '(inspectTokens.css:6-17)', (WidgetTester tester) async {
    final MonacoEditorController controller = await _openInspector(
      tester,
      text: json,
      caret: const Position(2, 12),
    );
    expect(controller.inspectTokensVisible, isTrue);
    final Container box = tester.widget<Container>(find.byKey(_widgetKey));
    expect(box.padding, const EdgeInsets.all(10));
    final BoxDecoration decoration = box.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(3));
  });

  testWidgets('the length label is floated right after the token text '
      '(tm-token-length, inspectTokens.css:29-33)', (
    WidgetTester tester,
  ) async {
    await _openInspector(tester, text: json, caret: const Position(2, 12));
    final Rect tokenRect = tester.getRect(find.byKey(_tokenKey));
    final Rect lengthRect = tester.getRect(find.byKey(_lengthKey));
    expect(lengthRect.left, greaterThanOrEqualTo(tokenRect.right));
    expect(lengthRect.top, lessThan(tokenRect.bottom));
    // 60% font size of the 14px token heading (rounded to 10).
    final Text length = tester.widget<Text>(find.byKey(_lengthKey));
    expect(length.style!.fontSize, lessThan(14));
    expect(length.style!.fontWeight, FontWeight.normal);
  });

  testWidgets('Escape still closes the widget (inspectTokens.ts:50)', (
    WidgetTester tester,
  ) async {
    await _openInspector(tester, text: json, caret: const Position(2, 12));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_widgetKey), findsNothing);
  });
}
