import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('Folding model', () {
    test('collapse hides inner lines; expand restores', () {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(10, (int i) => 'line${i + 1}').join('\n'),
      );
      expect(c.visibleLines.length, 10);

      c.setFoldingRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
        FoldingRegion(startLine: 7, endLine: 9),
      ]);
      c.collapse(2);
      c.collapse(7);

      expect(c.visibleLines, <int>[1, 2, 6, 7, 10]);
      expect(c.isFolded(2), isTrue);
      expect(c.isFoldStart(2), isTrue);
      expect(c.isFoldStart(3), isFalse);

      c.toggleFold(2); // expand 2
      expect(c.isFolded(2), isFalse);
      expect(c.visibleLines, <int>[1, 2, 3, 4, 5, 6, 7, 10]);

      c.expandAll();
      expect(c.visibleLines.length, 10);
      c.dispose();
    });

    test('setFoldingRegions keeps only valid collapsed starts', () {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(6, (int i) => 'l$i').join('\n'),
      );
      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)]);
      c.collapse(2);
      expect(c.isFolded(2), isTrue);
      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 5, endLine: 6)]);
      expect(c.isFolded(2), isFalse); // dropped, no longer a region
      c.dispose();
    });
  });

  group('Folding rendering', () {
    testWidgets('fold shrinks visible rows; expand restores',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(20, (int i) => 'line${i + 1}').join('\n'),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 300,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      final RenderMonacoEditor ro =
          tester.allRenderObjects.whereType<RenderMonacoEditor>().first;
      expect(ro.visibleRowCount, 20);

      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 10)]);
      c.collapse(2);
      await tester.pump();

      expect(ro.visibleRowCount, 12); // 1,2,11..20
      expect(ro.visibleDocumentLines.contains(5), isFalse);
      expect(ro.visibleDocumentLines.contains(11), isTrue);

      c.expandAll();
      await tester.pump();
      expect(ro.visibleRowCount, 20);
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });
}
