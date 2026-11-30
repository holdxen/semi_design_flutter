import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('Performance caches', () {
    test('widestLineLength updates after content change', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nbbb');
      expect(c.widestLineLength, 3);
      c.setText('a\nbbbbb');
      expect(c.widestLineLength, 5);
      c.dispose();
    });

    test('visibleLines cache invalidates on content/fold change', () {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(10, (int i) => 'l$i').join('\n'),
      );
      final List<int> a = c.visibleLines;
      expect(identical(a, c.visibleLines), isTrue);

      c.setText(List<String>.generate(5, (int i) => 'l$i').join('\n'));
      final List<int> b = c.visibleLines;
      expect(identical(a, b), isFalse);
      expect(b.length, 5);
      c.dispose();
    });
  });

  group('Touch selection', () {
    testWidgets('long press selects the word under the pointer',
        (WidgetTester tester) async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'hello world');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 240,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      final RenderMonacoEditor ro =
          tester.allRenderObjects.whereType<RenderMonacoEditor>().first;
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditor));
      final double pad = c.options.padding;
      final double gx = pad + ro.gutterWidth;
      final Offset wordPos = origin +
          Offset(gx + ro.charWidth * 6 + 2, pad + ro.lineHeight * 0.5);

      await tester.longPressAt(wordPos);
      await tester.pump(const Duration(milliseconds: 600));

      expect(c.selectedText, 'world');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 600));
      c.dispose();
    });
  });
}