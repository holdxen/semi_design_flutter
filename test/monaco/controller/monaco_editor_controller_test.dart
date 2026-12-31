// Controller behaviour: value edits, cursor restoration, commands, events,
// ownership and read-only dispatch. All pure Dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('construction and ownership', () {
    test('creates a document from text', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello',
      );
      expect(controller.value, 'hello');
      expect(controller.model.getValue(), 'hello');
      expect(controller.languageId, 'plaintext');
      expect(controller.primarySelection, caret(1, 1));
      controller.dispose();
    });

    test('text and model are mutually exclusive', () {
      final Document model = Document.create('x');
      expect(
        () => MonacoEditorController(text: 'y', model: model),
        throwsA(isA<AssertionError>()),
      );
      model.dispose();
    });

    test('an external model is not disposed by the controller', () {
      final Document model = Document.create('abc');
      final MonacoEditorController controller = MonacoEditorController(
        model: model,
      );
      controller.dispose();

      // The document still works and still notifies its own listeners.
      int events = 0;
      model.addContentListener((_) => events++);
      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 1, 1, 2),
          'z',
          false,
          false,
          false,
        ),
      ]);
      expect(events, 1);
      expect(model.getValue(), 'zbc');
      model.dispose();
    });

    test('disposed controllers reject calls', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
      );
      controller.dispose();
      expect(() => controller.executeCommand('cursorRight'), throwsStateError);
      expect(
        () => controller.setSelections(<Selection>[caret(1, 1)]),
        throwsStateError,
      );
      expect(() => controller.addListener((_) {}), throwsStateError);
      // Disposing twice is harmless.
      controller.dispose();
    });
  });

  group('value setter', () {
    test('applies only the changed middle as one edit', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      final List<DocumentContentChangedEvent> events =
          <DocumentContentChangedEvent>[];
      controller.model.addContentListener(events.add);

      controller.value = 'abcXdef';

      expect(events, hasLength(1));
      expect(events.single.changes, hasLength(1));
      expect(events.single.changes.single.rangeOffset, 3);
      expect(events.single.changes.single.rangeLength, 0);
      expect(events.single.changes.single.text, 'X');
      expect(controller.value, 'abcXdef');
      controller.dispose();
    });

    test('setting the same value emits nothing', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      int events = 0;
      controller.addListener((_) => events++);
      controller.value = 'abc';
      expect(events, 0);
      controller.dispose();
    });

    test('a replacement is one undo step and restores the old selection', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      controller.setSelections(<Selection>[
        Selection(1, 2, 1, 5), // anchor 2, active 5
      ]);
      controller.value = 'abXYf';

      expect(controller.value, 'abXYf');
      // The anchor is before the replaced range and stays at column 2; the
      // active end was inside the replaced range and collapses to its start.
      expect(controller.primarySelection, Selection(1, 2, 1, 3));

      controller.undo();
      expect(controller.value, 'abcdef');
      expect(controller.primarySelection, Selection(1, 2, 1, 5));

      controller.redo();
      expect(controller.value, 'abXYf');
      expect(controller.primarySelection, Selection(1, 2, 1, 3));
      controller.dispose();
    });

    test('a multi-line replacement maps selections after the edit', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd\nef',
      );
      controller.setSelections(<Selection>[caret(3, 2)]);
      controller.value = 'ab\ncd\nXY\nef';
      expect(controller.value, 'ab\ncd\nXY\nef');
      expect(controller.primarySelection.getPosition(), const Position(4, 2));
      controller.dispose();
    });

    test('selection changes are part of the content notification', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.value = 'abc';
      expect(changes.single.content, isTrue);
      // Initial caret (1,1) is before the edit, so it stays put.
      expect(controller.primarySelection, caret(1, 1));
      controller.dispose();
    });
  });

  group('events and options', () {
    test('setSelections emits only when the set changed', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);

      controller.setSelections(<Selection>[caret(2, 3)]);
      expect(changes, hasLength(1));
      expect(changes.single.selection, isTrue);
      controller.setSelections(<Selection>[caret(2, 3)]);
      expect(changes, hasLength(1));

      // Overlapping input is normalised before comparison/emission.
      controller.setSelections(<Selection>[caret(2, 3), caret(2, 3)]);
      expect(controller.selections, hasLength(1));
      expect(changes, hasLength(1));
      controller.dispose();
    });

    test('options and language emit their own flags', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
      );
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);

      controller.options = controller.options.copyWith(fontSize: 18);
      expect(changes.last.options, isTrue);
      expect(changes.last.content, isFalse);
      controller.options = controller.options.copyWith(fontSize: 18);
      expect(changes, hasLength(1));

      controller.languageId = 'dart';
      expect(changes.last.language, isTrue);
      expect(controller.languageId, 'dart');
      controller.languageId = 'dart';
      expect(changes, hasLength(2));
      controller.dispose();
    });

    test('listeners can remove themselves during notification', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
      );
      int calls = 0;
      late void Function(MonacoEditorChange) listener;
      listener = (MonacoEditorChange change) {
        calls++;
        controller.removeListener(listener);
      };
      controller.addListener(listener);
      controller.setSelections(<Selection>[caret(1, 1), caret(1, 2)]);
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(calls, 1);
      controller.dispose();
    });
  });

  group('commands', () {
    test('moves the caret and extends with the Select variant', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      expect(controller.executeCommand('cursorRight'), isTrue);
      expect(controller.primarySelection, caret(1, 2));
      expect(controller.executeCommand('cursorRightSelect'), isTrue);
      expect(controller.primarySelection, Selection(1, 2, 1, 3));
      expect(controller.executeCommand('cursorRightSelect'), isTrue);
      expect(controller.primarySelection, Selection(1, 2, 1, 4));
      expect(controller.executeCommand('cursorRight'), isTrue);
      expect(controller.primarySelection, caret(1, 4));
      controller.dispose();
    });

    test('unknown commands return false and do not throw', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
      );
      expect(controller.executeCommand('does.not.exist'), isFalse);
      controller.dispose();
    });

    test('cursor commands close the typing undo group', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      controller.setSelections(<Selection>[caret(1, 3)]);
      // Two programmatic value edits are separate groups because the setter
      // closes each one; a cursor move must not merge future edits either.
      controller.executeCommand('editor.action.selectAll');
      controller.value = 'first';
      controller.executeCommand('cursorRight');
      controller.value = 'second';
      controller.undo();
      expect(controller.value, 'first');
      controller.undo();
      expect(controller.value, 'ab');
      controller.dispose();
    });

    test(
      'read-only allows navigation/select but blocks text-changing commands',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
        );
        controller.options = controller.options.copyWith(readOnly: true);

        expect(controller.executeCommand('cursorRight'), isTrue);
        expect(controller.primarySelection, caret(1, 2));
        expect(controller.executeCommand('editor.action.selectAll'), isTrue);
        expect(controller.primarySelection, Selection(1, 1, 1, 4));

        // No undo history yet, but the command itself must be rejected as an
        // editing command in read-only mode.
        expect(controller.executeCommand('undo'), isFalse);
        expect(controller.canUndo, isFalse);
        controller.dispose();
      },
    );

    test('page commands take viewportLines from their argument', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '1\n2\n3\n4\n5\n6',
      );
      // The argument carries the view's `viewportLines` (= floor(height /
      // lineHeight)); upstream resolves the page step as
      // `dynamicArgs.pageSize || viewModel.cursorConfig.pageSize`
      // (`coreCommands.ts:676`) with `pageSize = max(1, floor(h/lh) - 2)`
      // (`cursorCommon.ts:129`), so viewportLines 4 -> page step 2.
      controller.executeCommand('cursorPageDown', <String, Object>{
        'viewportLines': 4,
      });
      expect(controller.primarySelection.getPosition(), const Position(3, 1));
      controller.executeCommand('cursorPageDown', 1);
      expect(controller.primarySelection.getPosition(), const Position(4, 1));
      controller.dispose();
    });

    test('cursorPageUp resolves the page step from viewportLines too', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '1\n2\n3\n4\n5\n6',
      );
      // viewportLines 4 -> pageSize max(1, 4 - 2) = 2: line 1 -> 3.
      controller.executeCommand('cursorPageDown', <String, Object>{
        'viewportLines': 4,
      });
      expect(controller.primarySelection.getPosition(), const Position(3, 1));
      // viewportLines 3 -> pageSize max(1, 3 - 2) = 1: line 3 -> 2.
      controller.executeCommand('cursorPageUp', <String, Object>{
        'viewportLines': 3,
      });
      expect(controller.primarySelection.getPosition(), const Position(2, 1));
      controller.dispose();
    });
  });

  group('change origin', () {
    test('value setter is programmatic, commands are user-initiated', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.value = 'abcd';
      expect(changes.last.content, isTrue);
      expect(changes.last.userInitiated, isFalse);

      changes.clear();
      expect(controller.executeCommand('undo'), isTrue);
      expect(changes.any((MonacoEditorChange c) => c.content), isTrue);
      final MonacoEditorChange undoContent = changes.firstWhere(
        (MonacoEditorChange c) => c.content,
      );
      expect(undoContent.userInitiated, isTrue);
      controller.dispose();
    });
  });

  group('overtype mode', () {
    test('toggleOvertypeInsertMode flips the option', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      expect(controller.options.overtype, isFalse);
      expect(
        controller.executeCommand('editor.action.toggleOvertypeInsertMode'),
        isTrue,
      );
      expect(controller.options.overtype, isTrue);
      controller.executeCommand('editor.action.toggleOvertypeInsertMode');
      expect(controller.options.overtype, isFalse);
      controller.dispose();
    });
  });

  group('external model edits', () {
    test('clamps cursors when the model changes behind the controller', () {
      final Document model = Document.create('abc\nabcdef');
      final MonacoEditorController controller = MonacoEditorController(
        model: model,
      );
      controller.setSelections(<Selection>[caret(2, 5)]);
      controller.addListener((MonacoEditorChange change) {
        // Not needed; just making sure listeners are not disturbed.
      });

      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(2, 1, 2, 7),
          null,
          false,
          false,
          false,
        ),
      ]);
      expect(controller.primarySelection.getPosition(), const Position(2, 1));
      controller.dispose();
      model.dispose();
    });
  });
}
