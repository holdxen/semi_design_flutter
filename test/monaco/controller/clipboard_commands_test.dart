// Clipboard and basic character-deletion commands. The controller owns these
// so they go through the same undo/selection pipeline as keyboard input.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late MemoryMonacoClipboard clipboard;
  late MonacoEditorController controller;

  setUp(() {
    clipboard = MemoryMonacoClipboard();
  });

  tearDown(() {
    if (!_disposed(controller)) controller.dispose();
  });

  test('copy writes the selected text', () async {
    controller = MonacoEditorController(text: 'abcdef', clipboard: clipboard);
    controller.setSelections(<Selection>[sel(1, 2, 1, 5)]);
    expect(
      controller.executeCommand('editor.action.clipboardCopyAction'),
      isTrue,
    );
    await settle();
    expect(await clipboard.readText(), 'bcd');
    expect(controller.value, 'abcdef');
  });

  test(
    'copy with an empty selection copies the line including its break',
    () async {
      controller = MonacoEditorController(
        text: 'one\ntwo',
        clipboard: clipboard,
      );
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.clipboardCopyAction');
      await settle();
      expect(await clipboard.readText(), 'one\n');

      controller.setSelections(<Selection>[caret(2, 2)]);
      controller.executeCommand('editor.action.clipboardCopyAction');
      await settle();
      expect(await clipboard.readText(), 'two');
    },
  );

  test('cut deletes the selection, writes it, and is undoable', () async {
    controller = MonacoEditorController(text: 'abcdef', clipboard: clipboard);
    controller.setSelections(<Selection>[sel(1, 2, 1, 5)]);
    expect(
      controller.executeCommand('editor.action.clipboardCutAction'),
      isTrue,
    );
    await settle();
    expect(await clipboard.readText(), 'bcd');
    expect(controller.value, 'aef');
    expect(controller.primarySelection, caret(1, 2));

    controller.undo();
    expect(controller.value, 'abcdef');
    expect(controller.primarySelection, sel(1, 2, 1, 5));
  });

  test('cut with an empty selection removes the whole line', () async {
    controller = MonacoEditorController(text: 'one\ntwo', clipboard: clipboard);
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.clipboardCutAction');
    await settle();
    expect(await clipboard.readText(), 'one\n');
    expect(controller.value, 'two');
    expect(controller.primarySelection, caret(1, 1));
  });

  test('paste inserts at the caret and updates the cursor', () async {
    await clipboard.writeText('XY');
    controller = MonacoEditorController(text: 'ab', clipboard: clipboard);
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(
      controller.executeCommand('editor.action.clipboardPasteAction'),
      isTrue,
    );
    await settle();
    expect(controller.value, 'aXYb');
    expect(controller.primarySelection, caret(1, 4));
  });

  test('paste supports multiple cursors in one undo step', () async {
    await clipboard.writeText('X');
    controller = MonacoEditorController(text: 'a\nb', clipboard: clipboard);
    controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
    controller.executeCommand('editor.action.clipboardPasteAction');
    await settle();
    expect(controller.value, 'aX\nbX');
    expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);

    controller.undo();
    expect(controller.value, 'a\nb');
  });

  test('paste normalises clipboard line endings to the document EOL', () async {
    await clipboard.writeText('a\r\nb');
    controller = MonacoEditorController(text: '', clipboard: clipboard);
    controller.executeCommand('editor.action.clipboardPasteAction');
    await settle();
    expect(controller.value, 'a\nb');
  });

  test('deleteLeft and deleteRight delete characters and selections', () {
    controller = MonacoEditorController(text: 'abc');
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('deleteLeft');
    expect(controller.value, 'bc');
    expect(controller.primarySelection, caret(1, 1));

    controller.executeCommand('deleteRight');
    expect(controller.value, 'c');
    expect(controller.primarySelection, caret(1, 1));

    controller.setSelections(<Selection>[sel(1, 1, 1, 2)]);
    controller.executeCommand('deleteLeft');
    expect(controller.value, '');
  });

  test('deleteLeft at the document start is a no-op', () {
    controller = MonacoEditorController(text: 'abc');
    controller.executeCommand('deleteLeft');
    expect(controller.value, 'abc');
  });

  test('read-only blocks cut, paste and delete but allows copy', () async {
    await clipboard.writeText('X');
    controller = MonacoEditorController(
      text: 'abc',
      clipboard: clipboard,
      options: MonacoEditorOptions(readOnly: true),
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(
      controller.executeCommand('editor.action.clipboardCopyAction'),
      isTrue,
    );
    expect(
      controller.executeCommand('editor.action.clipboardCutAction'),
      isFalse,
    );
    expect(
      controller.executeCommand('editor.action.clipboardPasteAction'),
      isFalse,
    );
    expect(controller.executeCommand('deleteLeft'), isFalse);
    expect(controller.value, 'abc');
  });

  test('dropText inserts at the selection, normalises EOL and is undoable', () {
    controller = MonacoEditorController(text: 'ab');
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(
      controller.executeCommand('editor.action.dropText', 'X\r\nY'),
      isTrue,
    );
    expect(controller.value, 'aX\nYb');
    expect(controller.primarySelection, caret(2, 2));

    controller.undo();
    expect(controller.value, 'ab');
  });

  test('read-only blocks dropping text', () {
    controller = MonacoEditorController(
      text: 'ab',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.dropText', 'X'), isFalse);
    expect(controller.value, 'ab');
  });

  test('deleteWordLeft and deleteWordRight delete by word', () {
    controller = MonacoEditorController(text: 'hello world');
    controller.setSelections(<Selection>[caret(1, 12)]);
    controller.executeCommand('deleteWordLeft');
    expect(controller.value, 'hello ');
    expect(controller.primarySelection, caret(1, 7));

    controller.value = 'hello world';
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('deleteWordRight');
    expect(controller.value, ' world');

    // A non-empty selection is deleted as a selection, not a word.
    controller.value = 'one two three';
    controller.setSelections(<Selection>[sel(1, 5, 1, 9)]);
    controller.executeCommand('deleteWordLeft');
    expect(controller.value, 'one three');
  });

  test('deleteWord uses whitespace heuristics and auto-closing pairs', () {
    controller = MonacoEditorController(text: 'foo   bar');
    controller.setSelections(<Selection>[caret(1, 7)]);
    controller.executeCommand('deleteWordLeft');
    expect(controller.value, 'foobar');

    controller.value = 'foo   bar';
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('deleteWordRight');
    expect(controller.value, 'foobar');

    // autoClosingDelete defaults to `auto`: the pair was not inserted by the
    // editor, so only the character before the caret is removed.
    controller = MonacoEditorController(text: '()', languageId: 'dart');
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('deleteWordLeft');
    expect(controller.value, ')');
    expect(controller.primarySelection, caret(1, 1));
  });

  test('tab inserts spaces to the next stop or a literal tab', () {
    controller = MonacoEditorController(text: 'ab');
    controller.setSelections(<Selection>[caret(1, 3)]);
    controller.executeCommand('tab');
    expect(controller.value, 'ab  ');
    expect(controller.primarySelection, caret(1, 5));

    controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(insertSpaces: false),
    );
    controller.executeCommand('tab');
    expect(controller.value, '\t');
    expect(controller.primarySelection, caret(1, 2));

    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('tab');
    expect(controller.value, '\t\t');
  });

  test('read-only blocks word delete and tab', () {
    controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('deleteWordLeft'), isFalse);
    expect(controller.executeCommand('tab'), isFalse);
    expect(controller.value, 'abc');
  });

  test('clipboard commands are unavailable without a clipboard service', () {
    controller = MonacoEditorController(text: 'abc');
    expect(
      controller.executeCommand('editor.action.clipboardCopyAction'),
      isFalse,
    );
    expect(controller.executeCommand('deleteLeft'), isTrue);
  });

  test(
    'copying an empty selection pastes the whole line at line start',
    () async {
      controller = MonacoEditorController(
        text: 'foo\nbar',
        clipboard: clipboard,
      );
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.clipboardCopyAction');
      await settle();
      expect(clipboard.text, 'foo\n');

      controller.setSelections(<Selection>[caret(2, 2)]);
      controller.executeCommand('editor.action.clipboardPasteAction');
      await settle();
      expect(controller.value, 'foo\nfoo\nbar');
    },
  );

  test('multi-cursor paste distributes copied lines to cursors', () async {
    controller = MonacoEditorController(
      text: 'X\nY\na\nb',
      clipboard: clipboard,
    );
    controller.setSelections(<Selection>[sel(1, 1, 1, 2), sel(2, 1, 2, 2)]);
    controller.executeCommand('editor.action.clipboardCopyAction');
    await settle();
    expect(clipboard.text, 'X\nY');

    controller.setSelections(<Selection>[caret(3, 1), caret(4, 1)]);
    controller.executeCommand('editor.action.clipboardPasteAction');
    await settle();
    expect(controller.value, 'X\nY\nXa\nYb');
  });

  test(
    'spread paste distributes matching line counts without metadata',
    () async {
      clipboard = MemoryMonacoClipboard('X\nY');
      controller = MonacoEditorController(text: 'a\nb', clipboard: clipboard);
      controller.setSelections(<Selection>[caret(1, 1), caret(2, 1)]);
      controller.executeCommand('editor.action.clipboardPasteAction');
      await settle();
      expect(controller.value, 'Xa\nYb');
    },
  );
}

bool _disposed(MonacoEditorController controller) {
  try {
    controller.canUndo;
    return false;
  } on StateError {
    return true;
  }
}
