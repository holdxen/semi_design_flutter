import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('DiffModel', () {
    test('identical documents', () {
      final DiffModel m = DiffModel.compute('a\nb\nc', 'a\nb\nc');
      expect(m.isIdentical, isTrue);
      expect(m.added, 0);
      expect(m.removed, 0);
    });

    test('deletion', () {
      final DiffModel m = DiffModel.compute('a\nb\nc', 'a\nc');
      expect(m.removed, 1);
      expect(m.added, 0);
    });

    test('insertion', () {
      final DiffModel m = DiffModel.compute('a\nb', 'a\nb\nc');
      expect(m.added, 1);
      expect(m.removed, 0);
    });

    test('replacement counts one delete + one insert', () {
      final DiffModel m = DiffModel.compute('a\nB\nc', 'a\nX\nc');
      expect(m.removed, 1);
      expect(m.added, 1);
    });
  });

  group('DiffEditorController', () {
    test('decorates added / removed lines', () {
      final DiffEditorController c =
          DiffEditorController(original: 'a\nb\nc', modified: 'a\nc');
      expect(c.originalController.decorations.length, 1); // deleted 'b'
      expect(c.modifiedController.decorations.length, 0);

      c.setModified('a\nb\nc\nNEW');
      expect(c.modifiedController.decorations.length, 1); // added NEW
      c.dispose();
    });

    testWidgets('DiffEditor renders two editors', (WidgetTester tester) async {
      final DiffEditorController c =
          DiffEditorController(original: 'a\nb', modified: 'a\nb\nc');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 300,
            child: DiffEditor(controller: c),
          ),
        ),
      ));
      expect(find.byType(MonacoEditor), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });

  group('MultiDiffModel', () {
    test('aggregates per-file totals', () {
      final MultiDiffModel m = MultiDiffModel.compute(const <FileDiffEntry>[
        FileDiffEntry(fileName: 'a.txt', original: 'a\nb', modified: 'a'),
        FileDiffEntry(fileName: 'b.txt', original: 'a', modified: 'a\nx'),
      ]);
      expect(m.results.length, 2);
      expect(m.totalRemoved, 1);
      expect(m.totalAdded, 1);
    });

    testWidgets('MultiDiffEditor renders one DiffEditor per file',
        (WidgetTester tester) async {
      const List<FileDiffEntry> files = <FileDiffEntry>[
        FileDiffEntry(fileName: 'a.txt', original: 'a', modified: 'a\nb'),
        FileDiffEntry(fileName: 'b.txt', original: 'x\ny', modified: 'x'),
      ];
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: MultiDiffEditor(files: files),
          ),
        ),
      ));
      expect(find.byType(DiffEditor), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}
