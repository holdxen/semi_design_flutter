import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('MonacoThemeBridge', () {
    test('light theme maps background/foreground', () {
      final MonacoTheme t = MonacoThemeBridge.light();
      expect(t.background, const Color(0xFFFFFFFE)); // vs editorBackground #FFFFFE
      expect(t.foreground, const Color(0xFF000000));
    });

    test('dark theme has dark background + token colors', () {
      final MonacoTheme t = MonacoThemeBridge.dark();
      expect(t.background, isNot(const Color(0xFFFFFFFE)));
      expect(t.tokenColors.containsKey('keyword'), isTrue);
      expect(t.tokenColors.containsKey('comment'), isTrue);
      // tokenKeyword should come from the theme rule, not the fallback.
      expect(t.tokenKeyword, t.tokenColors['keyword']);
    });

    test('token color overrides reach TextLayer resolution scope', () {
      final MonacoTheme t = MonacoThemeBridge.light();
      final Color kw = t.tokenColors['keyword']!;
      expect(kw, const Color(0xFF0000FF)); // vs keyword = 0000FF
    });
  });

  group('Monaco layout options', () {
    test('gutterWidthFor honours lineNumbersMinChars + decorations', () {
      const MonacoEditorOptions o = MonacoEditorOptions();
      // 3 min chars * 8 + 10 decorations = 34 (digits <= 3)
      expect(o.gutterWidthFor(8, 1), 34);
      // digits 5 > min 3 → 5*8 + 10 = 50
      expect(o.gutterWidthFor(8, 5), 50);
    });

    test('glyph margin adds width; hidden line numbers drop digit width', () {
      const MonacoEditorOptions o = MonacoEditorOptions(
        glyphMargin: true,
        showLineNumbers: false,
      );
      // 0 digits + 10 decorations + 20 glyph = 30
      expect(o.gutterWidthFor(8, 9), 30);
    });

    test('letterSpacing flows into textStyle', () {
      const MonacoEditorOptions o = MonacoEditorOptions(letterSpacing: 1.25);
      expect(o.textStyle.letterSpacing, 1.25);
    });
  });

  group('V1b tokenizer scopes + font', () {
    test('ScopeRegexHighlighter emits Monaco-like scopes', () {
      const ScopeRegexHighlighter h = ScopeRegexHighlighter();
      final List<MonacoToken> toks = h.tokenizeLine('final int x = 1; // c');
      final Set<String?> scopes =
          toks.map((MonacoToken t) => t.scope).toSet();
      expect(scopes.contains('keyword'), isTrue); // final
      expect(scopes.contains('type'), isTrue); // int
      expect(scopes.contains('variable'), isTrue); // x
      expect(scopes.contains('operator'), isTrue); // =
      expect(scopes.contains('number'), isTrue); // 1
      expect(scopes.contains('comment'), isTrue); // // c
    });

    test('FunctionSyntaxHighlighter adapts an external tokenizer', () {
      final FunctionSyntaxHighlighter f = FunctionSyntaxHighlighter(
        (String line) => <MonacoToken>[
          const MonacoToken(0, 3, MonacoTokenType.keyword, scope: 'keyword'),
        ],
      );
      expect(f.tokenizeLine('abc').single.scope, 'keyword');
    });

    test('theme provides type/variable token colors', () {
      final MonacoTheme t = MonacoThemeBridge.light();
      expect(t.tokenColors['type'], isNotNull);
      expect(t.tokenColors['variable'], isNotNull);
    });

    test('fontFamilyFallback is a Monaco-like stack', () {
      const MonacoEditorOptions o = MonacoEditorOptions();
      expect(o.textStyle.fontFamilyFallback, isNotNull);
      expect(o.textStyle.fontFamilyFallback!.contains('Menlo'), isTrue);
    });
  });

  group('V2 visual details', () {
    test('sensible defaults', () {
      const MonacoEditorOptions o = MonacoEditorOptions();
      expect(o.roundedSelection, isTrue);
      expect(o.showCurrentLineBorder, isTrue);
      expect(o.renderWhitespace, isFalse);
      expect(o.cursorBlinking, isTrue);
    });

    testWidgets('whitespace + rounded selection paint safely',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: '  a\tb\n    indented',
        options: const MonacoEditorOptions(renderWhitespace: true),
      );
      c.setSelection(const MonacoSelection(
        MonacoPosition(1, 1),
        MonacoPosition(1, 4),
      ));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });

  group('MonarchHighlighter (ported lexer)', () {
    test('produces real scopes for Dart-ish code', () {
      final MonarchHighlighter h = MonarchHighlighter();
      final List<MonacoToken> toks =
          h.tokenizeLine('final int x = 1; // note');
      final Set<String?> scopes = toks.map((MonacoToken t) => t.scope).toSet();
      expect(scopes.contains('keyword'), isTrue); // final
      expect(scopes.contains('type'), isTrue); // int
      expect(scopes.contains('number'), isTrue); // 1
      expect(scopes.contains('comment'), isTrue); // // note
      expect(scopes.contains('variable'), isTrue); // x
    });
  });

  group('Minimap token rendering', () {
    testWidgets('token-coloured minimap paints safely', (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'final int x = 1;\nString s = "hi";\n// comment\nfor (;;) {}',
        options: const MonacoEditorOptions(fontSize: 14, showMinimap: true),
      );
      c.setHighlighter(MonarchHighlighter());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });

  group('Semi popover overlays', () {
    testWidgets('suggest + hover render inside SemiPopover',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(text: 'x');
      c.setCursor(const MonacoPosition(1, 1));
      c.setHover(const HoverInfo(line: 1, column: 1, text: 'int variable'));
      c.showSuggestions(const <SuggestItem>[
        SuggestItem(label: 'final', insertText: 'final '),
        SuggestItem(label: 'for', insertText: 'for'),
      ], line: 1, column: 1);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 240,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('final'), findsWidgets);
      expect(find.text('int variable'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('Monarch JS/TS definitions', () {
    test('JavaScript scopes', () {
      final MonarchHighlighter h =
          MonarchHighlighter(languageId: 'javascript');
      final Set<String?> scopes =
          h.tokenizeLine('const x = 1; // note').map((MonacoToken t) => t.scope).toSet();
      expect(scopes.contains('keyword'), isTrue); // const
      expect(scopes.contains('number'), isTrue);
      expect(scopes.contains('comment'), isTrue);
      expect(scopes.contains('variable'), isTrue); // x
    });

    test('TypeScript scopes include types', () {
      final MonarchHighlighter h =
          MonarchHighlighter(languageId: 'typescript');
      final Set<String?> scopes = h
          .tokenizeLine('interface A { x: string }')
          .map((MonacoToken t) => t.scope)
          .toSet();
      expect(scopes.contains('keyword'), isTrue); // interface
      expect(scopes.contains('type'), isTrue); // string
    });
  });
}
