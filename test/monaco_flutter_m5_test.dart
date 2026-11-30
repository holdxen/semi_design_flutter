import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('SimpleRegexHighlighter', () {
    const SimpleRegexHighlighter h = SimpleRegexHighlighter();

    test('detects keyword / number / string / comment', () {
      const String line = 'final int x = 42; String s = "hi"; // note';
      final List<MonacoToken> tokens = h.tokenizeLine(line);
      final Set<MonacoTokenType> types =
          tokens.map((MonacoToken t) => t.type).toSet();
      expect(types.contains(MonacoTokenType.keyword), isTrue);
      expect(types.contains(MonacoTokenType.number), isTrue);
      expect(types.contains(MonacoTokenType.comment), isTrue);
      expect(types.contains(MonacoTokenType.string), isTrue);
    });

    test('token offsets slice the line correctly', () {
      const String line = 'return 7';
      final List<MonacoToken> tokens = h.tokenizeLine(line);
      final MonacoToken kw = tokens.firstWhere(
          (MonacoToken t) => t.type == MonacoTokenType.keyword);
      expect(line.substring(kw.start, kw.end), 'return');
      final MonacoToken num = tokens.firstWhere(
          (MonacoToken t) => t.type == MonacoTokenType.number);
      expect(line.substring(num.start, num.end), '7');
    });

    test('plain line → no tokens', () {
      expect(h.tokenizeLine('just words here'), isEmpty);
    });
  });

  group('Highlighter + ghost text state', () {
    test('controller stores highlighter/ghost and notifies', () {
      final MonacoEditorController c = MonacoEditorController(text: 'x');
      int notifications = 0;
      c.addListener(() => notifications++);

      c.setHighlighter(const SimpleRegexHighlighter());
      expect(c.highlighter, isNotNull);
      c.setGhostText('// completion');
      expect(c.ghostText, '// completion');
      expect(notifications, 2);

      c.setGhostText(null);
      expect(c.ghostText, isNull);
      c.dispose();
    });
  });

  group('M5 rendering', () {
    testWidgets('highlighted text + ghost text paint safely',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'final int value = 42;\n// comment\nString name = "hi";',
        options: const MonacoEditorOptions(fontSize: 14),
      );
      c.setHighlighter(const SimpleRegexHighlighter());
      c.setGhostText(' // inline suggestion');
      c.setCursor(const MonacoPosition(1, 1));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 300,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      expect(find.byType(MonacoEditor), findsOneWidget);
      expect(tester.takeException(), isNull);

      c.setGhostText(null);
      await tester.pump();
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });
}
