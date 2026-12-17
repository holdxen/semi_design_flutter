// Selection anchor (`contrib/anchorSelect/browser/anchorSelect.ts`).
//
// The anchor is a model tracked range with
// `TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges` and the class
// `selection-anchor`, so content edits move it like a cursor and the context
// key `selectionAnchorSet` follows its presence.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _controller({
  String text = 'abc\ndef',
  MonacoEditorOptions? options,
}) => MonacoEditorController(text: text, options: options);

List<IntervalNode> _anchorDecorations(MonacoEditorController controller) =>
    controller.model
        .getDecorationsInRange(controller.model.getFullModelRange())
        .whereType<IntervalNode>()
        .where(
          (IntervalNode node) => node.options.className == 'selection-anchor',
        )
        .toList();

void main() {
  group('setSelectionAnchor', () {
    test('remembers the primary cursor and sets selectionAnchorSet', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      expect(controller.selectionAnchor, isNull);
      expect(controller.selectionAnchorSet, isFalse);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();

      expect(controller.selectionAnchor, const Position(1, 2));
      expect(controller.selectionAnchorSet, isTrue);
      final List<IntervalNode> nodes = _anchorDecorations(controller);
      expect(nodes, hasLength(1));
      expect(
        nodes.single.options.stickiness,
        TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
        reason: 'upstream uses NeverGrowsWhenTypingAtEdges',
      );
      expect(
        controller.model.getDecorationRange(nodes.single.id),
        Range(1, 2, 1, 2),
        reason: 'the anchor is a collapsed decoration at the cursor',
      );
    });

    test('uses the primary cursor active end, not the selection start', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        // Reversed selection 1:1 -> 1:3: active end is 1:1.
        Selection(1, 3, 1, 1),
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(controller.selectionAnchor, const Position(1, 1));
    });

    test('replaces an existing anchor without adding a second decoration', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 3)),
      ]);
      controller.setSelectionAnchor();
      expect(controller.selectionAnchor, const Position(2, 3));
      expect(_anchorDecorations(controller), hasLength(1));
    });

    test('emits a decorations change', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.setSelectionAnchor();
      expect(
        changes.any((MonacoEditorChange change) => change.decorations),
        isTrue,
      );
      expect(
        changes.any(
          (MonacoEditorChange change) => change.selection || change.content,
        ),
        isFalse,
        reason: 'setting an anchor does not move the cursor or edit text',
      );
    });
  });

  group('goToSelectionAnchor', () {
    test('collapses the cursor onto the anchor and keeps the anchor', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[Selection(2, 1, 2, 3)]);
      controller.goToSelectionAnchor();
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );
      // Upstream goToSelectionAnchor does not cancel the anchor.
      expect(controller.selectionAnchorSet, isTrue);
      expect(controller.selectionAnchor, const Position(1, 2));
    });

    test('replaces multiple cursors with the anchor cursor', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.goToSelectionAnchor();
      expect(controller.selections, hasLength(1));
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );
    });

    test('does nothing without an anchor', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.goToSelectionAnchor();
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
      expect(controller.selectionAnchorSet, isFalse);
    });
  });

  group('selectFromAnchorToCursor', () {
    test('selects from the anchor to the cursor in both directions', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.selectFromAnchorToCursor();

      expect(controller.primarySelection, Selection(1, 2, 2, 2));
      expect(
        controller.primarySelection.getStartPosition(),
        const Position(1, 2),
      );
      expect(controller.primarySelection.getPosition(), const Position(2, 2));
      expect(controller.selectionAnchorSet, isFalse);
      expect(_anchorDecorations(controller), isEmpty);
    });

    test('keeps the anchor as the selection anchor when the cursor is before '
        'it (reversed selection)', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 3)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.selectFromAnchorToCursor();

      // Like Selection.fromPositions(anchor, cursor): selectionStart is the
      // anchor (2:3), position is the cursor (1:2), so the range is 1:2-2:3.
      expect(controller.primarySelection, Selection(2, 3, 1, 2));
      expect(
        controller.primarySelection.getStartPosition(),
        const Position(2, 3),
      );
      expect(controller.primarySelection.getPosition(), const Position(1, 2));
      expect(controller.selectionAnchorSet, isFalse);
    });

    test('does nothing without an anchor and keeps the current selection', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 2)]);
      controller.selectFromAnchorToCursor();
      expect(controller.primarySelection, Selection(1, 1, 1, 2));
    });
  });

  group('cancelSelectionAnchor', () {
    test('removes the decoration and resets the context key', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.cancelSelectionAnchor();

      expect(controller.selectionAnchor, isNull);
      expect(controller.selectionAnchorSet, isFalse);
      expect(_anchorDecorations(controller), isEmpty);
      expect(
        changes.any((MonacoEditorChange change) => change.decorations),
        isTrue,
      );
    });

    test('is a no-op without an anchor', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.cancelSelectionAnchor();
      expect(changes, isEmpty);
    });
  });

  group('content changes', () {
    test('an insertion before the anchor shifts it', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'Xabc\ndef';
      expect(controller.selectionAnchor, const Position(1, 3));
      expect(controller.selectionAnchorSet, isTrue);
    });

    test('typing at the anchor moves it after the inserted text, like a '
        'cursor (NeverGrowsWhenTypingAtEdges)', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'aXbc\ndef';
      // Upstream interval-tree semantics: a collapsed
      // NeverGrowsWhenTypingAtEdges decoration at the insertion point moves
      // to the end of the inserted text (offset 1 + 1 => column 3).
      expect(controller.selectionAnchor, const Position(1, 3));
    });

    test('an edit after the anchor leaves it in place', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'abcX\ndef';
      expect(controller.selectionAnchor, const Position(1, 2));
    });

    test('deleting text before the anchor shifts it left', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'bc\ndef';
      // Removing 'a' at offset 0 shifts the anchor at offset 2 to offset 1.
      expect(controller.selectionAnchor, const Position(1, 2));
    });

    test('a multi-line insertion before the anchor maps across lines', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'abc\nX\ndef';
      expect(controller.selectionAnchor, const Position(3, 2));
    });

    test('undo restores both text and anchor position', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = 'aXbc\ndef';
      expect(controller.selectionAnchor, const Position(1, 3));
      controller.undo();
      expect(controller.value, 'abc\ndef');
      expect(controller.selectionAnchor, const Position(1, 2));
    });

    test('deleting the whole document collapses the anchor to 1:1 and keeps '
        'it set', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      controller.value = '';
      expect(controller.selectionAnchor, const Position(1, 1));
      expect(controller.selectionAnchorSet, isTrue);
    });
  });

  group('commands and read-only', () {
    test('all four commands run through executeCommand', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);

      expect(
        controller.executeCommand('editor.action.setSelectionAnchor'),
        isTrue,
      );
      expect(controller.selectionAnchorSet, isTrue);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      expect(
        controller.executeCommand('editor.action.goToSelectionAnchor'),
        isTrue,
      );
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      expect(
        controller.executeCommand('editor.action.selectFromAnchorToCursor'),
        isTrue,
      );
      expect(controller.primarySelection, Selection(1, 2, 2, 2));
      expect(controller.selectionAnchorSet, isFalse);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      controller.executeCommand('editor.action.setSelectionAnchor');
      expect(
        controller.executeCommand('editor.action.cancelSelectionAnchor'),
        isTrue,
      );
      expect(controller.selectionAnchorSet, isFalse);
    });

    test(
      'commands are available on a read-only model and do not edit text',
      () {
        final MonacoEditorController controller = _controller(
          options: MonacoEditorOptions(readOnly: true),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);

        expect(
          controller.executeCommand('editor.action.setSelectionAnchor'),
          isTrue,
        );
        expect(controller.selectionAnchorSet, isTrue);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 2)),
        ]);
        expect(
          controller.executeCommand('editor.action.goToSelectionAnchor'),
          isTrue,
        );
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 2)),
        );

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 2)),
        ]);
        expect(
          controller.executeCommand('editor.action.selectFromAnchorToCursor'),
          isTrue,
        );
        expect(controller.primarySelection, Selection(1, 2, 2, 2));
        expect(controller.selectionAnchorSet, isFalse);
        expect(controller.value, 'abc\ndef');
      },
    );

    test('dispose removes the tracked decoration from an external model', () {
      final Document model = Document.create('abc\ndef');
      addTearDown(model.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        model: model,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(
        model
            .getDecorationsInRange(model.getFullModelRange())
            .whereType<IntervalNode>()
            .where(
              (IntervalNode node) =>
                  node.options.className == 'selection-anchor',
            ),
        hasLength(1),
      );
      controller.dispose();
      expect(
        model
            .getDecorationsInRange(model.getFullModelRange())
            .whereType<IntervalNode>()
            .where(
              (IntervalNode node) =>
                  node.options.className == 'selection-anchor',
            ),
        isEmpty,
      );
    });
  });

  group('accessibility announcements (aria.alert)', () {
    test('setting the anchor announces "Anchor set at line:column"', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      final List<String> announcements = <String>[];
      controller.addAnnouncementListener(announcements.add);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(announcements, <String>['Anchor set at 2:2']);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      controller.goToSelectionAnchor();
      expect(announcements, <String>['Anchor set at 2:2', 'Anchor at 2:2']);
    });

    test('removed listeners stop receiving announcements', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<String> announcements = <String>[];
      void listener(String message) => announcements.add(message);
      controller.addAnnouncementListener(listener);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(announcements, hasLength(1));
      controller.removeAnnouncementListener(listener);
      controller.goToSelectionAnchor();
      expect(announcements, hasLength(1));
    });

    test('non-anchor commands do not announce', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<String> announcements = <String>[];
      controller.addAnnouncementListener(announcements.add);
      controller.executeCommand('cursorRight');
      controller.executeCommand('editor.action.selectAll');
      expect(announcements, isEmpty);
    });
  });

  group('setModel (onDidChangeModel contract)', () {
    test('switches document, resets cursor and anchor, emits model flag', () {
      final MonacoEditorController controller = _controller(text: 'abc\ndef');
      addTearDown(controller.dispose);
      final Document next = Document.create('one\ntwo\nthree');
      addTearDown(next.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(controller.selectionAnchorSet, isTrue);

      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.setModel(next);

      expect(identical(controller.model, next), isTrue);
      expect(controller.value, 'one\ntwo\nthree');
      expect(controller.selectionAnchorSet, isFalse);
      expect(controller.selectionAnchor, isNull);
      expect(controller.primarySelection, Selection.collapsed(const Position(1, 1)));
      final MonacoEditorChange change = changes.lastWhere(
        (MonacoEditorChange c) => c.model,
      );
      expect(change.content, isTrue);
      expect(change.selection, isTrue);
      expect(change.decorations, isTrue);
    });

    test('removes the old anchor decoration from the replaced model', () {
      final Document old = Document.create('abc\ndef');
      addTearDown(old.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        model: old,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      expect(_anchorDecorations(controller), hasLength(1));
      final Document next = Document.create('x');
      addTearDown(next.dispose);
      controller.setModel(next);
      final List<IntervalNode> oldNodes = old
          .getDecorationsInRange(old.getFullModelRange())
          .whereType<IntervalNode>()
          .where(
            (IntervalNode node) => node.options.className == 'selection-anchor',
          )
          .toList();
      expect(oldNodes, isEmpty);
    });

    test('the new model is caller-owned and its content listener is live', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      final Document next = Document.create('x\ny');
      controller.setModel(next);
      // The external model is still usable after the controller is disposed.
      controller.value = 'x\ny\nz';
      expect(next.getValue(), 'x\ny\nz');
      expect(controller.model.getLineCount(), 3);
      controller.dispose();
      expect(next.getValue(), 'x\ny\nz');
      next.dispose();
    });

    test('switching to the same model is a no-op; languageId updates', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      addTearDown(controller.dispose);
      final Document current = controller.model;
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.setModel(current);
      expect(changes, isEmpty);

      final Document next = Document.create('dart');
      addTearDown(next.dispose);
      controller.setModel(next, languageId: 'dart');
      expect(controller.languageId, 'dart');
      expect(
        changes.any((MonacoEditorChange c) => c.model && c.language),
        isTrue,
      );
    });
  });
}
