import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('IndentGuidesLayer.indentLevels', () {
    test('counts leading spaces/tabs', () {
      expect(IndentGuidesLayer.indentLevels('', 4), 0);
      expect(IndentGuidesLayer.indentLevels('x', 4), 0);
      expect(IndentGuidesLayer.indentLevels('    x', 4), 1);
      expect(IndentGuidesLayer.indentLevels('        x', 4), 2);
      expect(IndentGuidesLayer.indentLevels('\t\tx', 4), 2);
      expect(IndentGuidesLayer.indentLevels('  x', 4), 0); // partial
    });
  });

  group('Decorations', () {
    test('setDecorations stores + notifies', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'a\nb\nc');
      int notifications = 0;
      c.addListener(() => notifications++);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 2,
          endLine: 2,
          wholeLineBackground: Color(0x1100FF00),
          overviewRuler: Color(0xFF00FF00),
        ),
      ]);

      expect(notifications, 1);
      expect(c.decorations.length, 1);
      expect(c.decorations.single.isWholeLine, isTrue);
      c.dispose();
    });

    testWidgets('decoration + indent guide + overview ruler paint safely',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: '    indented\nplain\n        double',
        options: const MonacoEditorOptions(
          fontSize: 14,
          showIndentGuides: true,
          showOverviewRuler: true,
        ),
      );
      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 1,
          endLine: 1,
          wholeLineBackground: Color(0x110000FF),
          overviewRuler: Color(0xFF3366FF),
        ),
        const MonacoDecoration(
          startLine: 2,
          startColumn: 1,
          endLine: 2,
          endColumn: 4,
          inlineBackground: Color(0x22FF0000),
        ),
      ]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 240,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      expect(find.byType(MonacoEditor), findsOneWidget);
      expect(tester.takeException(), isNull);

      c.setDecorations(const <MonacoDecoration>[]);
      await tester.pump();
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });
}
