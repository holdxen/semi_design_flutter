// Selection state, as arithmetic.
//
// A selection is an anchor plus a caret, and the interesting part is that it is *not*
// symmetric: `Range` normalises, so a controller built on `Range` alone cannot tell
// whether Shift+Left is growing the selection to the left or shrinking it from the right.
// These tests pin the asymmetric behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/selection_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('SelectionState', () {
    test('a collapsed selection has equal ends', () {
      const SelectionState s = SelectionState(
        anchor: Position(2, 3),
        caret: Position(2, 3),
      );
      expect(s.isEmpty, isTrue);
      expect(s.isNotEmpty, isFalse);
    });

    test('a forward selection is not reversed', () {
      const SelectionState s = SelectionState(
        anchor: Position(1, 1),
        caret: Position(3, 5),
      );
      expect(s.isReversed, isFalse);
      expect(s.start, s.anchor);
      expect(s.end, s.caret);
    });

    test('a backward selection is reversed, and start/end swap', () {
      const SelectionState s = SelectionState(
        anchor: Position(3, 5),
        caret: Position(1, 1),
      );
      expect(s.isReversed, isTrue);
      expect(s.start, s.caret);
      expect(s.end, s.anchor);
    });

    test('a same-line backward selection is reversed', () {
      const SelectionState s = SelectionState(
        anchor: Position(2, 8),
        caret: Position(2, 3),
      );
      expect(s.isReversed, isTrue);
    });

    test('the range is normalised regardless of direction', () {
      const SelectionState backward = SelectionState(
        anchor: Position(3, 5),
        caret: Position(1, 1),
      );
      expect(backward.range, Range(1, 1, 3, 5));
    });

    test('extendTo keeps the anchor', () {
      const SelectionState s = SelectionState(
        anchor: Position(1, 3),
        caret: Position(1, 3),
      );
      final SelectionState extended = s.extendTo(const Position(1, 7));
      expect(extended.anchor, const Position(1, 3));
      expect(extended.isReversed, isFalse);
    });

    test('moveTo collapses onto the new caret', () {
      const SelectionState s = SelectionState(
        anchor: Position(1, 1),
        caret: Position(1, 9),
      );
      final SelectionState moved = s.moveTo(const Position(2, 4));
      expect(moved.isEmpty, isTrue);
      expect(moved.caret, const Position(2, 4));
    });

    test('equality compares both ends', () {
      const SelectionState a = SelectionState(
        anchor: Position(1, 1),
        caret: Position(1, 5),
      );
      const SelectionState b = SelectionState(
        anchor: Position(1, 1),
        caret: Position(1, 5),
      );
      const SelectionState c = SelectionState(
        anchor: Position(1, 5),
        caret: Position(1, 1),
      );
      expect(a, b);
      expect(a, isNot(c),
          reason: 'a forward and a backward selection are different states');
    });

    test('clampTo keeps both ends inside the document', () {
      final Document doc = Document.create('ab\ncd');
      addTearDown(doc.dispose);
      const SelectionState s = SelectionState(
        anchor: Position(99, 99),
        caret: Position(-1, -1),
      );
      final SelectionState clamped = s.clampTo(doc);
      expect(clamped.end, const Position(2, 3));
      expect(clamped.start, const Position(1, 1));
    });
  });

  group('SelectionController', () {
    test('starts collapsed', () {
      final SelectionController c = SelectionController();
      expect(c.hasSelection, isFalse);
      expect(c.selectionRange, isNull);
      expect(c.caret, const Position(1, 1));
    });

    test('moveTo without extend collapses', () {
      final SelectionController c =
          SelectionController(position: const Position(1, 1));
      c.moveTo(const Position(1, 5), extend: true);
      expect(c.hasSelection, isTrue);

      c.moveTo(const Position(2, 2));
      expect(c.hasSelection, isFalse);
      expect(c.caret, const Position(2, 2));
    });

    test('moveTo with extend grows the selection', () {
      final SelectionController c =
          SelectionController(position: const Position(1, 1));
      c.moveTo(const Position(1, 4), extend: true);
      expect(c.selectionRange, Range(1, 1, 1, 4));
    });

    test('extending leftwards keeps the anchor on the right', () {
      final SelectionController c =
          SelectionController(position: const Position(1, 5));
      c.moveTo(const Position(1, 3), extend: true);

      expect(c.selection.isReversed, isTrue);
      expect(c.selection.anchor, const Position(1, 5));
      expect(c.selection.caret, const Position(1, 3));
      expect(c.selectionRange, Range(1, 3, 1, 5));
    });

    test('shrinking a leftwards selection from the right works', () {
      // This is the case a `Range`-only model gets wrong: the range is identical for
      // "grown leftwards" and "grown rightwards", so shrinking needs the anchor.
      final SelectionController c =
          SelectionController(position: const Position(1, 5));
      c.moveTo(const Position(1, 1), extend: true);
      expect(c.selectionRange, Range(1, 1, 1, 5));

      // Shift+Right moves the *caret* right, shrinking the selection.
      c.moveTo(const Position(1, 2), extend: true);
      expect(c.selectionRange, Range(1, 2, 1, 5));
      expect(c.selection.anchor, const Position(1, 5),
          reason: 'the anchor must not have moved');
    });

    test('set replaces both ends', () {
      final SelectionController c = SelectionController();
      c.set(const SelectionState(
        anchor: Position(2, 1),
        caret: Position(4, 3),
      ));
      expect(c.selectionRange, Range(2, 1, 4, 3));
    });

    test('mutators report whether anything changed', () {
      final SelectionController c =
          SelectionController(position: const Position(1, 1));
      expect(c.moveTo(const Position(1, 1)), isFalse,
          reason: 'moving to the same place is not a change');
      expect(c.moveTo(const Position(1, 2)), isTrue);
      expect(c.set(c.selection), isFalse);
    });

    test('selectAll covers the document', () {
      final Document doc = Document.create('abc\nde');
      addTearDown(doc.dispose);
      final SelectionController c = SelectionController();
      expect(c.selectAll(doc), isTrue);
      expect(c.selectionRange, Range(1, 1, 2, 3));
    });

    test('clampTo reports unchanged state when still valid', () {
      final Document doc = Document.create('abc\nde');
      addTearDown(doc.dispose);
      final SelectionController c =
          SelectionController(position: const Position(1, 2));
      expect(c.clampTo(doc), isFalse);
    });

    test('clampTo pulls an out-of-range selection in', () {
      final Document doc = Document.create('ab');
      addTearDown(doc.dispose);
      final SelectionController c =
          SelectionController(position: const Position(9, 9));
      expect(c.clampTo(doc), isTrue);
      expect(c.caret, const Position(1, 3));
    });
  });
}
