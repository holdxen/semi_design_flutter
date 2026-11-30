import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('ViewportCoordinates', () {
    test('positionToViewport / viewportToPosition round-trip', () {
      final ViewportCoordinates coords = ViewportCoordinates(
        charWidth: 8,
        lineHeight: 16,
        gutterWidth: 40,
        padding: 4,
        lineCount: 10,
      );

      expect(coords.positionToViewport(1, 1), const Offset(44, 4));
      expect(coords.positionToViewport(2, 3), const Offset(60, 20));

      final ({int lineNumber, int column}) p =
          coords.viewportToPosition(const Offset(60, 20));
      expect(p.lineNumber, 2);
      expect(p.column, 3);
    });

    test('viewportToPosition clamps', () {
      final ViewportCoordinates coords = ViewportCoordinates(
        charWidth: 8,
        lineHeight: 16,
        lineCount: 3,
      );
      final ({int lineNumber, int column}) p =
          coords.viewportToPosition(const Offset(-100, -100));
      expect(p.lineNumber, 1);
      expect(p.column, 1);
    });

    test('contentSize respects viewport width', () {
      final ViewportCoordinates coords = ViewportCoordinates(
        charWidth: 8,
        lineHeight: 16,
        lineCount: 10,
        padding: 4,
      );
      expect(coords.contentSize(10, viewportWidth: 1000).width, 1000);
      expect(coords.contentSize(10, viewportWidth: 50).width, 88);
    });
  });

  group('MonacoEditorController', () {
    test('line accessors and widestLineLength', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'abc\ndefgh\nx');
      expect(c.lineCount, 3);
      expect(c.lineAt(1), 'abc');
      expect(c.lineLength(2), 5);
      expect(c.widestLineLength, 5);
      c.dispose();
    });

    test('setText notifies and re-clamps selection', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'abc\ndef');
      int notifications = 0;
      c.addListener(() => notifications++);

      c.setCursor(const MonacoPosition(2, 4));
      expect(c.selection.active, const MonacoPosition(2, 4));

      c.setText('x');
      expect(notifications, 2);
      expect(c.lineCount, 1);
      expect(c.selection.active.lineNumber, 1);
      expect(c.selection.active.column, 2); // clamped to lineLength+1
      c.dispose();
    });

    test('empty text has a single empty line', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      expect(c.lineCount, 1);
      expect(c.lineAt(1), '');
      c.dispose();
    });
  });

  group('MonacoEditor widget (M0)', () {
    testWidgets('renders and repaints when the controller changes',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'hello\nworld!',
        options: const MonacoEditorOptions(fontSize: 14),
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 400, height: 200, child: MonacoEditor(controller: c)),
        ),
      ));

      expect(find.byType(MonacoEditor), findsOneWidget);
      expect(
        tester.allRenderObjects.whereType<RenderMonacoEditor>(),
        isNotEmpty,
        reason: 'M1 renders through a virtualized RenderMonacoEditor',
      );

      c.setText('a\nb\nc\nd');
      c.setCursor(const MonacoPosition(2, 2));
      await tester.pump();

      expect(c.lineCount, 4);
      expect(find.byType(MonacoEditor), findsOneWidget);
      expect(tester.takeException(), isNull);

      c.dispose();
    });
  });
}
