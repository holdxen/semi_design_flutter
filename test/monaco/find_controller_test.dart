// Find/replace controller behaviour over the existing TextModelSearch port.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  scopeTests();

  test('findNext selects matches and wraps around', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'foo Foo bar foo');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'foo'));
    expect(find.matchCount, 3);
    expect(find.findNext(), isTrue);
    expect(find.currentIndex, 0);
    expect(editor.primarySelection, Selection(1, 1, 1, 4));
    expect(find.findNext(), isTrue);
    expect(find.currentIndex, 1);
    expect(editor.primarySelection, Selection(1, 5, 1, 8));
    expect(find.findNext(), isTrue);
    expect(find.currentIndex, 2);
    expect(find.findNext(), isTrue);
    expect(find.currentIndex, 0);
    expect(find.findPrevious(), isTrue);
    expect(find.currentIndex, 2);
  });

  test('matchCase and wholeWord filter matches', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'foo Foo foobar foo');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'foo', matchCase: true));
    expect(find.matchCount, 3);
    find.updateOptions(const FindOptions(
      searchString: 'foo',
      matchCase: true,
      wholeWord: true,
    ));
    expect(find.matchCount, 2);
    find.updateOptions(const FindOptions(searchString: 'foo', wholeWord: true));
    expect(find.matchCount, 3);
  });

  test('regex matches support capture groups in replacement', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'a1 a2');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(
      searchString: r'a(\d)',
      replaceString: r'b$1',
      regex: true,
    ));
    expect(find.matchCount, 2);
    expect(find.replaceAll(), 2);
    expect(editor.value, 'b1 b2');
    editor.undo();
    expect(editor.value, 'a1 a2');
  });

  test('replace replaces the current match and advances to the next one', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'a a a');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'a', replaceString: 'b'));
    find.findNext();
    find.findNext(); // select the second match
    expect(find.replace(), isTrue);
    expect(editor.value, 'a b a');
    expect(find.currentIndex, 1);
    expect(editor.primarySelection, Selection(1, 5, 1, 6));

    editor.undo();
    expect(editor.value, 'a a a');
  });

  test('replaceAll replaces every match in one undo step', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'a a a');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'a', replaceString: 'b'));
    expect(find.replaceAll(), 3);
    expect(editor.value, 'b b b');
    expect(find.matchCount, 0);
    editor.undo();
    expect(editor.value, 'a a a');
  });

  test('content changes refresh matches and empty search clears them', () async {
    final MonacoEditorController editor = MonacoEditorController(text: 'one two');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'two'));
    expect(find.matchCount, 1);
    // Content changes are debounced 100ms (`_updateDecorationsScheduler`,
    // `findModel.ts:105-111,133`).
    editor.value = 'two two';
    expect(find.matchCount, 1); // still the old matches before the debounce
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(find.matchCount, 2);

    find.updateOptions(const FindOptions(searchString: ''));
    expect(find.matchCount, 0);
    expect(find.findNext(), isFalse);
    expect(find.findNext(), isFalse);
  });

  test('disposed find controller stops listening', () {
    final MonacoEditorController editor = MonacoEditorController(text: 'a');
    final FindController find = FindController(
      editor,
      options: const FindOptions(searchString: 'a'),
    );
    find.dispose();
    editor.applyTextInput(
      'aa',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(find.matchCount, 1);
    editor.dispose();
  });
}

// Find-in-selection scope.
void scopeTests() {
  test('search scope limits matching to the selection range', () {
    final MonacoEditorController editor =
        MonacoEditorController(text: 'foo foo foo');
    final FindController find = FindController(editor);
    addTearDown(() { find.dispose(); editor.dispose(); });

    find.updateOptions(const FindOptions(searchString: 'foo'));
    expect(find.matchCount, 3);
    find.setSearchScope(Range(1, 1, 1, 8));
    expect(find.matchCount, 2);
    expect(find.findNext(), isTrue);
    expect(editor.primarySelection, Selection(1, 1, 1, 4));
    find.setSearchScope(null);
    expect(find.matchCount, 3);
  });
}
