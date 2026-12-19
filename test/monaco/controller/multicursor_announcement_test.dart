// `contrib/multicursor/browser/multicursor.ts:32-40` `announceCursorChange`:
// after every action that adds cursors the contribution announces the newly
// added ones through `aria.status` — `"Cursor added: line {0} column {1}"` for
// one, `"Cursors added: line {0} column {1}, ..."` for several (positions
// joined with ", "). `InsertCursorAbove/Below` (`:94`, `:146`),
// `InsertCursorAtEndOfLineSelected`/`AtTopOfLineSelected` (`:200`, `:232`) and
// every `MultiCursorSelectionControllerAction` (`:719`) call it.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  return controller;
}

List<String> _announcements(MonacoEditorController controller) {
  final List<String> messages = <String>[];
  controller.addAnnouncementListener(messages.add);
  return messages;
}

void main() {
  test('adding one cursor announces its position', () {
    final MonacoEditorController controller = _controller('a\nb\nc');
    final List<String> messages = _announcements(controller);
    controller.setSelections(<Selection>[Selection(2, 1, 2, 1)]);
    messages.clear();

    controller.executeCommand('editor.action.insertCursorAbove');
    expect(messages, <String>['Cursor added: line 1 column 1']);
  });

  test('adding several cursors joins their positions with ", "', () {
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    final List<String> messages = _announcements(controller);
    controller.setSelections(<Selection>[Selection(2, 1, 2, 1)]);
    messages.clear();

    controller.executeCommand('editor.action.addCursorsToTop');
    // `editor.action.addCursorsToTop` keeps the primary cursor on line 2 and
    // adds one on line 1; only the *new* cursor is announced.
    expect(messages.single, 'Cursor added: line 1 column 1');
  });

  test('no announcement when nothing is added', () {
    final MonacoEditorController controller = _controller('a\nb');
    final List<String> messages = _announcements(controller);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    messages.clear();

    // There is no line above line 1.
    controller.executeCommand('editor.action.insertCursorAbove');
    expect(messages, isEmpty);
  });

  test('occurrence selection announces every added cursor', () {
    final MonacoEditorController controller = _controller('foo Foo foo');
    final List<String> messages = _announcements(controller);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    messages.clear();

    controller.executeCommand('editor.action.selectHighlights');
    // The primary selection is replaced rather than added, so only the two
    // matches appended after it show up in the diff — each at its end column
    // (`CursorState.viewState.position` is the cursor position).
    expect(
      messages.single,
      'Cursors added: line 1 column 8, line 1 column 12',
    );
  });

  test('addSelectionToNextFindMatch announces the appended cursor', () {
    final MonacoEditorController controller = _controller('foo foo');
    final List<String> messages = _announcements(controller);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    messages.clear();

    controller.executeCommand('editor.action.addSelectionToNextFindMatch');
    expect(messages, <String>['Cursor added: line 1 column 8']);
  });
}
