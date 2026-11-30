import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextRange, TextSelection;
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('MonacoEditorController editing', () {
    test('insertText at caret and replace selection', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ac');
      c.setCursor(const MonacoPosition(1, 2)); // between a and c
      c.insertText('b');
      expect(c.text, 'abc');
      expect(c.selection.active, const MonacoPosition(1, 3));

      // Replace selection "b" with "XY".
      c.setSelection(const MonacoSelection(
        MonacoPosition(1, 2),
        MonacoPosition(1, 3),
      ));
      c.replaceSelection('XY');
      expect(c.text, 'aXYc');
      c.dispose();
    });

    test('deleteBackward joins lines; deleteForward removes rune', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncd');
      c.setCursor(const MonacoPosition(2, 1));
      c.deleteBackward();
      expect(c.text, 'abcd');

      c.setCursor(const MonacoPosition(1, 1));
      c.deleteForward();
      expect(c.text, 'bcd');
      c.dispose();
    });

    test('readOnly ignores edits', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'abc',
        options: const MonacoEditorOptions(readOnly: true),
      );
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('Z');
      c.deleteBackward();
      expect(c.text, 'abc');
      expect(c.canUndo, isFalse);
      c.dispose();
    });

    test('offsetAt / positionAt round-trip across lines', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncde');
      expect(c.offsetAt(const MonacoPosition(1, 1)), 0);
      expect(c.offsetAt(const MonacoPosition(2, 1)), 3);
      expect(c.offsetAt(const MonacoPosition(2, 3)), 5);
      expect(c.positionAt(0), const MonacoPosition(1, 1));
      expect(c.positionAt(3), const MonacoPosition(2, 1));
      expect(c.positionAt(5), const MonacoPosition(2, 3));
      c.dispose();
    });

    test('selectAll selects whole document', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab\ncde');
      c.selectAll();
      expect(c.selectionOffsets.start, 0);
      expect(c.selectionOffsets.end, 6);
      expect(c.selectedText, 'ab\ncde');
      c.dispose();
    });
  });

  group('undo / redo', () {
    test('undo restores, redo reapplies', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      c.insertText('abc');
      expect(c.text, 'abc');
      expect(c.canUndo, isTrue);

      c.undo();
      expect(c.text, '');
      expect(c.canRedo, isTrue);

      c.redo();
      expect(c.text, 'abc');
      c.dispose();
    });

    test('composition coalesces into a single undo step', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      c.beginComposition();
      c.insertText('n');
      c.insertText('i'); // still composing
      c.endComposition();
      expect(c.text, 'ni');

      c.undo();
      expect(c.text, '', reason: 'whole composition undone as one step');
      c.dispose();
    });

    test('setText clears history', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a');
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('b');
      expect(c.canUndo, isTrue);
      c.setText('reset');
      expect(c.canUndo, isFalse);
      expect(c.canRedo, isFalse);
      c.dispose();
    });
  });

  group('computeEditingValueDiff', () {
    TextEditingValue value(String text, {int caret = 0, TextRange? composing}) {
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret),
        composing: composing ?? TextRange.empty,
      );
    }

    test('insertion', () {
      final EditingValueDiff d = computeEditingValueDiff(
        'abc',
        value('abXc', caret: 3),
      );
      expect(d.start, 2);
      expect(d.end, 2);
      expect(d.replacement, 'X');
      expect(d.apply('abc'), 'abXc');
    });

    test('deletion', () {
      final EditingValueDiff d = computeEditingValueDiff('abc', value('ac'));
      expect(d.start, 1);
      expect(d.end, 2);
      expect(d.replacement, '');
      expect(d.apply('abc'), 'ac');
    });

    test('replacement + no-op', () {
      final EditingValueDiff d =
          computeEditingValueDiff('abc', value('aZZc', caret: 3));
      expect(d.apply('abc'), 'aZZc');

      final EditingValueDiff noop = computeEditingValueDiff('abc', value('abc'));
      expect(noop.isEmpty, isTrue);
    });

    test('carries composing range', () {
      final EditingValueDiff d = computeEditingValueDiff(
        'a',
        value('ani', caret: 3, composing: const TextRange(start: 1, end: 3)),
      );
      expect(d.isComposing, isTrue);
      expect(d.composing.start, 1);
      expect(d.composing.end, 3);
    });
  });

  group('ImeCompositionState', () {
    test('tracks composing range', () {
      final ImeCompositionState s = ImeCompositionState();
      expect(s.isComposing, isFalse);

      final bool active = s.updateFrom(TextEditingValue(
        text: 'ni',
        selection: const TextSelection.collapsed(offset: 2),
        composing: const TextRange(start: 0, end: 2),
      ));
      expect(active, isTrue);
      expect(s.isComposing, isTrue);

      s.updateFrom(const TextEditingValue(
        text: '你',
        selection: TextSelection.collapsed(offset: 1),
      ));
      expect(s.isComposing, isFalse);

      s.reset();
      expect(s.composingRange, TextRange.empty);
    });
  });

  group('MonacoTextInputBridge', () {
    test('updateEditingValue applies a minimal diff', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ac');
      c.setCursor(const MonacoPosition(1, 2));
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);

      b.updateEditingValue(const TextEditingValue(
        text: 'abc',
        selection: TextSelection.collapsed(offset: 2),
      ));
      expect(c.text, 'abc');
      expect(c.selection.active, const MonacoPosition(1, 3));
      c.dispose();
    });

    test('selection-only update moves caret', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abcdef');
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);
      b.updateEditingValue(const TextEditingValue(
        text: 'abcdef',
        selection: TextSelection.collapsed(offset: 4),
      ));
      expect(c.text, 'abcdef');
      expect(c.selection.active, const MonacoPosition(1, 5));
      c.dispose();
    });

    test('composition coalesces into one undo step', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);

      b.updateEditingValue(const TextEditingValue(
        text: 'n',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ));
      b.updateEditingValue(const TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ));
      expect(c.text, 'ni');

      // Commit: composing collapses, text becomes the committed glyph.
      b.updateEditingValue(const TextEditingValue(
        text: '你',
        selection: TextSelection.collapsed(offset: 1),
      ));
      expect(c.text, '你');

      c.undo();
      expect(c.text, '', reason: 'whole preedit+commit undone together');
      c.dispose();
    });

    test('performAction newline inserts a line break', () {
      final MonacoEditorController c = MonacoEditorController(text: 'ab');
      c.setCursor(const MonacoPosition(1, 3));
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);
      b.performAction(TextInputAction.newline);
      expect(c.text, 'ab\n');
      c.dispose();
    });

    test('readOnly ignores platform edits', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'abc',
        options: const MonacoEditorOptions(readOnly: true),
      );
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);
      b.updateEditingValue(const TextEditingValue(
        text: 'abcd',
        selection: TextSelection.collapsed(offset: 4),
      ));
      expect(c.text, 'abc');
      c.dispose();
    });
  });

  group('MonacoEditor widget (M2)', () {
    testWidgets('focus + arrow keys navigate the caret',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(text: 'abc');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      await tester.tap(find.byType(MonacoEditor));
      await tester.pump(const Duration(milliseconds: 500));

      c.setCursor(const MonacoPosition(1, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(c.selection.active, const MonacoPosition(1, 2));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      c.dispose();
    });

    testWidgets('tap sets caret, drag selects text',
        (WidgetTester tester) async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'hello world');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      final RenderMonacoEditor ro =
          tester.allRenderObjects.whereType<RenderMonacoEditor>().first;
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditor));
      final double pad = c.options.padding;
      final double gx = pad + ro.gutterWidth;
      final double midY = pad + ro.lineHeight * 0.5;

      await tester.tapAt(origin + Offset(gx, midY));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.selection.active.lineNumber, 1);
      expect(c.selection.active.column, 1);

      final Offset start = origin + Offset(gx, midY);
      await tester.dragFrom(start, Offset(ro.charWidth * 6, 0));
      await tester.pump(const Duration(milliseconds: 500));

      final ({int start, int end}) range = c.selectionOffsets;
      expect(range.end, greaterThan(range.start));
      expect(range.end - range.start, greaterThan(2));
      expect(c.selection.isEmpty, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      c.dispose();
    });

    testWidgets('caret moves on pointer-down (before tap-up)',
        (WidgetTester tester) async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'abcdef');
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
      final Offset click = origin +
          Offset(pad + ro.gutterWidth + ro.charWidth * 3, pad + ro.lineHeight * 0.5);

      final TestGesture g = await tester.startGesture(click);
      await tester.pump();
      expect(c.selection.active.column, 4); // immediate, no 300ms delay
      await g.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.selection.active.column, 4); // delayed tap doesn't move elsewhere

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      c.dispose();
    });
  });
}
