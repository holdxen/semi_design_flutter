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

  group('Fold chevron hit testing', () {
    testWidgets('click chevron toggles fold (editable)', (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(8, (int i) => 'line${i + 1}').join('\n'),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 5)]);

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
      final double lh = ro.lineHeight;
      final Offset chevron = origin +
          Offset(pad + ro.decorationsLeft + GutterLayer.foldIconWidth / 2,
              pad + lh * 1.5);

      expect(ro.visibleRowCount, 8);
      await tester.tapAt(chevron);
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.isFolded(2), isTrue);
      expect(ro.visibleRowCount, 5); // hides 3..5

      await tester.tapAt(chevron);
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.isFolded(2), isFalse);
      expect(ro.visibleRowCount, 8);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      c.dispose();
    });

    testWidgets('chevron works in readOnly and line-number area does not fold',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(6, (int i) => 'l$i').join('\n'),
        options: const MonacoEditorOptions(fontSize: 14, readOnly: true),
      );
      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 1, endLine: 3)]);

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
      final double lh = ro.lineHeight;
      final double gutter = ro.gutterWidth;

      // Line-number area (outside the chevron zone) must NOT fold.
      await tester.tapAt(origin +
          Offset(pad + ro.lineNumbersLeft + ro.lineNumbersWidth / 2,
              pad + lh * 0.5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.isFolded(1), isFalse);

      // Chevron toggles even though the editor is readOnly.
      await tester.tapAt(origin +
          Offset(pad + ro.decorationsLeft + GutterLayer.foldIconWidth / 2,
              pad + lh * 0.5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.isFolded(1), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      c.dispose();
    });
  });

  group('Fold latency', () {
    testWidgets('fold toggles on pointer-down (before tap-up)',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(8, (int i) => 'l$i').join('\n'),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      c.setFoldingRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)]);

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
      final Offset chevron = origin +
          Offset(pad + ro.decorationsLeft + GutterLayer.foldIconWidth / 2,
              pad + ro.lineHeight * 1.5);

      final TestGesture g = await tester.startGesture(chevron);
      await tester.pump();
      // Immediate: no double-tap arbitration wait.
      expect(c.isFolded(2), isTrue);

      await g.up();
      await tester.pump(const Duration(milliseconds: 500));
      // The delayed tap must not toggle again.
      expect(c.isFolded(2), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      c.dispose();
    });
  });
}
