import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('Multi-cursor controller', () {
    test('addCursorBelow adds a secondary caret', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(1, 2));
      c.addCursorBelow();
      expect(c.selectionCount, 2);
      expect(c.hasMultipleSelections, isTrue);
      // Adding the same caret again is a no-op.
      c.addCursorBelow();
      expect(c.selectionCount, 2);
      c.dispose();
    });

    test('insertText applies at every caret', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(1, 2)); // after 'a'
      c.addCursorBelow(); // (2,2) after 'c'
      c.insertText('X');
      expect(c.text, 'aXb\ncXd');
      expect(c.selectionCount, 2);
      c.dispose();
    });

    test('deleteBackward deletes at every caret', () {
      final MonacoEditorController c = MonacoEditorController(text: 'aXb\ncXd');
      c.setCursor(const MonacoPosition(1, 3)); // after X
      c.addCursorBelow(); // (2,3) after X
      c.deleteBackward();
      expect(c.text, 'ab\ncd');
      c.dispose();
    });

    test('replaceRange insertion (platform-style) fans out to all carets', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(1, 2));
      c.addCursorBelow();
      c.replaceRange(1, 1, 'Z'); // pure insertion at primary offset
      expect(c.text, 'aZb\ncZd');
      c.dispose();
    });

    test('multi-cursor edit is a single undo step', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(1, 2));
      c.addCursorBelow();
      c.insertText('X');
      expect(c.text, 'aXb\ncXd');
      c.undo();
      expect(c.text, 'ab\ncd');
      expect(c.selectionCount, 2, reason: 'selection set restored too');
      c.dispose();
    });

    test('selectAll clears secondary cursors', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(1, 2));
      c.addCursorBelow();
      expect(c.hasMultipleSelections, isTrue);
      c.selectAll();
      expect(c.hasMultipleSelections, isFalse);
      c.dispose();
    });
  });

  group('Multi-cursor rendering', () {
    testWidgets('paints multiple carets without errors',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(text: 'aa\nbb');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      await tester.pump();

      expect(c.selectionCount, 2);
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });
}
