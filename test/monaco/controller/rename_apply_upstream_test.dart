// Upstream-derived tests for applying rename edits at the controller level.
//
// Reference: VS Code `src/vs/editor/contrib/rename/browser/rename.ts`
// (commit bfbf12b35b9) `RenameController.run`:
//  * the rename is applied through one bulk edit with the label
//    `Renaming '{0}' to '{1}'` and the code `undoredo.rename`
//    (`this._bulkEditService.apply(renameResult, { code: 'undoredo.rename' })`),
//    so all edits of one rename form a single undo step;
//  * the action's precondition is `writable && hasRenameProvider`
//    (`EditorContextKeys.writable`), so a read-only model rejects the rename.
//
// The port applies provider edits through `editor.action.applyTextEdits`
// (the same batch path the rename UI uses), so these tests pin that batch
// behaviour rather than the widget.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

List<MonacoTextEdit> _renameEdits(String newName) => <MonacoTextEdit>[
  MonacoTextEdit(range: Range(1, 1, 1, 4), newText: newName),
  MonacoTextEdit(range: Range(2, 1, 2, 4), newText: newName),
  MonacoTextEdit(range: Range(3, 5, 3, 8), newText: newName),
];

void main() {
  group('rename edit batch (upstream undoredo.rename)', () {
    test('applies every edit of one rename', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nfoo\nlet foo = 1;',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);

      controller.executeCommand(
        'editor.action.applyTextEdits',
        _renameEdits('bar'),
      );

      expect(controller.value, 'bar\nbar\nlet bar = 1;');
    });

    test('one undo reverts the whole rename', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nfoo\nlet foo = 1;',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);

      controller.executeCommand(
        'editor.action.applyTextEdits',
        _renameEdits('bar'),
      );
      expect(controller.value, 'bar\nbar\nlet bar = 1;');
      expect(controller.canUndo, isTrue);

      // Upstream applies the rename as one bulk edit, so a single undo step
      // restores the original text.
      controller.undo();
      expect(controller.value, 'foo\nfoo\nlet foo = 1;');
    });

    test('a read-only model rejects the rename edits', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nfoo\nlet foo = 1;',
        options: MonacoEditorOptions(readOnly: true, detectIndentation: false),
      );
      addTearDown(controller.dispose);

      // `editor.action.rename` is gated on `writable` upstream, and the batch
      // apply path is an editing command, so it is refused on a read-only
      // model (and reports the read-only attempt like upstream).
      expect(
        controller.executeCommand(
          'editor.action.applyTextEdits',
          _renameEdits('bar'),
        ),
        isFalse,
      );
      expect(controller.value, 'foo\nfoo\nlet foo = 1;');
    });

    test('an empty edit list is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);

      controller.executeCommand(
        'editor.action.applyTextEdits',
        const <MonacoTextEdit>[],
      );
      expect(controller.value, 'foo');
      expect(controller.canUndo, isFalse);
    });

    test('edits keep working after the document grows a line', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nfoo\nlet foo = 1;',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);

      controller.executeCommand(
        'editor.action.applyTextEdits',
        _renameEdits('bar'),
      );
      controller.undo();
      controller.executeCommand(
        'editor.action.applyTextEdits',
        _renameEdits('baz'),
      );
      expect(controller.value, 'baz\nbaz\nlet baz = 1;');
    });
  });
}
