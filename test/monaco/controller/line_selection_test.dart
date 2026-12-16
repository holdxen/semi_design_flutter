// `contrib/lineSelection`: `expandLineSelection` (Cmd/Ctrl+L).
//
// The first test is the upstream `lineSelection.test.ts` case (VS Code commit
// bfbf12b35b9) with its mixed CRLF/LF document, emoji on the last-but-one
// line and empty line. The remaining tests follow the action's behaviour:
// expansion is per cursor, works on a read-only model, is a no-op on the last
// line / an empty document, and calls `pushStackElement` before changing
// cursors (so an open typing group is closed).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  test('upstream: expands line by line down to the end of the document', () {
    const String line1 = '    \tMy First Line\t ';
    const String line2 = '\tMy Second Line';
    const String line3 = '    Third Line\u{1F436}';
    const String line4 = '';
    const String line5 = '1';
    final String text = '$line1\r\n$line2\n$line3\n$line4\r\n$line5';

    final MonacoEditorController controller = MonacoEditorController(
      text: text,
    );
    addTearDown(controller.dispose);

    void expand() => controller.executeCommand('expandLineSelection');

    controller.setSelections(<Selection>[caret(1, 1)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.setSelections(<Selection>[caret(1, 2)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.setSelections(<Selection>[caret(1, 5)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.setSelections(<Selection>[caret(1, 19)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.setSelections(<Selection>[caret(1, 20)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.setSelections(<Selection>[caret(1, 21)]);
    expand();
    expect(controller.primarySelection, sel(1, 1, 2, 1));
    expand();
    expect(controller.primarySelection, sel(1, 1, 3, 1));
    expand();
    expect(controller.primarySelection, sel(1, 1, 4, 1));
    expand();
    expect(controller.primarySelection, sel(1, 1, 5, 1));
    expand();
    expect(controller.primarySelection, sel(1, 1, 5, line5.length + 1));
    expand();
    expect(controller.primarySelection, sel(1, 1, 5, line5.length + 1));
  });

  test('expands from the line where the selection starts and resets its '
      'anchor to column 1', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef\nghi',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[sel(1, 2, 1, 3)]);
    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(1, 1, 2, 1));

    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(1, 1, 3, 1));

    // On the last line it extends to the line's max column and then stops.
    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(1, 1, 3, 4));
    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(1, 1, 3, 4));
  });

  test('a reversed multi-line selection uses its normalized range', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef\nghi',
    );
    addTearDown(controller.dispose);
    // Anchor on line 3, active end on line 2: start line is 2, end line is 3.
    controller.setSelections(<Selection>[sel(3, 2, 2, 2)]);
    controller.executeCommand('expandLineSelection');
    // endLineNumber is 3 (the last line), so it extends to its max column.
    expect(controller.primarySelection, sel(2, 1, 3, 4));
  });

  test('selection on the last line extends to the end of that line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(2, 2)]);
    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(2, 1, 2, 4));
    controller.executeCommand('expandLineSelection');
    expect(controller.primarySelection, sel(2, 1, 2, 4));
  });

  test('each cursor expands independently on different lines', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1), caret(3, 1)]);
    controller.executeCommand('expandLineSelection');
    expect(controller.selections, <Selection>[
      sel(1, 1, 2, 1),
      sel(3, 1, 4, 1),
    ]);
  });

  test('cursors that expand to the same selection are merged', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1), caret(1, 3)]);
    controller.executeCommand('expandLineSelection');
    expect(controller.selections, <Selection>[sel(1, 1, 2, 1)]);
  });

  test('works on an empty document and creates no undo entry', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    expect(controller.executeCommand('expandLineSelection'), isTrue);
    expect(controller.selections, <Selection>[caret(1, 1)]);
    expect(controller.canUndo, isFalse);
  });

  test('works on a read-only model and creates no undo entry', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(controller.executeCommand('expandLineSelection'), isTrue);
    expect(controller.primarySelection, sel(1, 1, 2, 1));
    expect(controller.value, 'abc\ndef');
    expect(controller.canUndo, isFalse);
  });

  test(
    'closes the open typing group so later typing is a separate undo step',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.applyTextInput(
        'abcX',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(controller.value, 'abcX');
      expect(controller.primarySelection, caret(1, 5));

      controller.executeCommand('expandLineSelection');
      expect(controller.primarySelection, sel(1, 1, 1, 5));

      controller.applyTextInput(
        'Z',
        selectionAnchorOffset: 0,
        selectionExtentOffset: 1,
      );
      expect(controller.value, 'Z');

      controller.undo();
      expect(controller.value, 'abcX');
      expect(controller.primarySelection, sel(1, 1, 1, 5));
      controller.undo();
      expect(controller.value, 'abc');
      expect(controller.primarySelection, caret(1, 4));
    },
  );
}
