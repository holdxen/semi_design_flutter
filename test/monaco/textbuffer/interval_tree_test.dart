// Behaviour matrix for the interval tree.
//
// The tree exists to answer one question correctly: after an arbitrary text edit,
// where did each decoration's range move? The cases below are the rules from
// `nodeAcceptEdit` plus the delta-normalization that keeps the tree consistent.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

int _nextNodeId = 0;

IntervalNode node(int start, int end,
        {int ownerId = 0,
        int stickiness = TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges}) =>
    IntervalNode('d${_nextNodeId++}', start, end)
      ..ownerId = ownerId
      ..setOptions(DecorationOptionsLike(stickiness: stickiness));

/// Resolves every node in order and returns `start-end` strings.
List<String> resolved(IntervalTree tree) => tree
    .getAllInOrder()
    .map((IntervalNode n) => '${n.cachedAbsoluteStart}-${n.cachedAbsoluteEnd}')
    .toList();

void main() {
  group('insert / search', () {
    test('an empty tree has no nodes', () {
      final IntervalTree t = IntervalTree();
      expect(t.search(), isEmpty);
      expect(t.intervalSearch(0, 100), isEmpty);
    });

    test('inserted nodes are found by search', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5))
        ..insert(node(10, 15));
      expect(t.search(), hasLength(2));
    });

    test('intervalSearch only returns overlapping nodes', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5))
        ..insert(node(10, 15))
        ..insert(node(20, 25));

      final List<IntervalNode> hits = t.intervalSearch(8, 12);
      expect(hits, hasLength(1));
      t.resolveNode(hits.single, 1);
      expect(hits.single.cachedAbsoluteStart, 10);
    });

    test('owner filtering', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5, ownerId: 1))
        ..insert(node(10, 15, ownerId: 2));

      expect(t.search(1), hasLength(1));
      expect(t.collectNodesFromOwner(2), hasLength(1));
    });

    test('nodes keep insertion order by start', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(20, 25))
        ..insert(node(0, 5))
        ..insert(node(10, 15));
      expect(resolved(t), <String>['0-5', '10-15', '20-25']);
    });
  });

  group('edits — insert before', () {
    test('a node after an insertion shifts right', () {
      final IntervalTree t = IntervalTree()..insert(node(10, 15));
      t.acceptReplace(0, 0, 3, false); // insert 3 chars at 0
      expect(resolved(t), <String>['13-18']);
    });

    test('a node before an insertion is untouched', () {
      final IntervalTree t = IntervalTree()..insert(node(0, 5));
      t.acceptReplace(10, 0, 3, false);
      expect(resolved(t), <String>['0-5']);
    });

    test('several nodes shift together', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5))
        ..insert(node(10, 15))
        ..insert(node(20, 25));
      t.acceptReplace(7, 0, 4, false);
      expect(resolved(t), <String>['0-5', '14-19', '24-29']);
    });
  });

  group('edits — insert inside', () {
    test('AlwaysGrows expands the node', () {
      final IntervalTree t = IntervalTree()..insert(node(5, 10));
      t.acceptReplace(7, 0, 3, false);
      expect(resolved(t), <String>['5-13']);
    });

    test('an insertion strictly inside still grows a NeverGrows range', () {
      // NeverGrows only affects the *edges*: the markers do not move when text
      // is typed exactly at them. An insertion in the middle is spanned by both
      // ends, so the range widens.
      final IntervalTree t = IntervalTree()
        ..insert(node(5, 10,
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges));
      t.acceptReplace(7, 0, 3, false);
      expect(resolved(t), <String>['5-13']);
    });

    test('NeverGrows pushes the start when text is typed at its edge', () {
      // NeverGrows means neither edge sticks to the previous character, so an
      // insertion exactly at the start pushes the whole range right instead of
      // being absorbed by it.
      final IntervalTree t = IntervalTree()
        ..insert(node(5, 10,
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges));
      t.acceptReplace(5, 0, 2, false);
      expect(resolved(t), <String>['7-12']);
    });

    test('an insertion exactly at the start edge is defined by the edge rule',
        () {
      final IntervalTree grows = IntervalTree()..insert(node(5, 10));
      grows.acceptReplace(5, 0, 2, false);
      expect(resolved(grows), <String>['5-12'],
          reason: 'AlwaysGrows keeps the start and grows the end');
    });
  });

  group('edits — delete', () {
    test('deleting before a node shifts it left', () {
      final IntervalTree t = IntervalTree()..insert(node(10, 15));
      t.acceptReplace(0, 3, 0, false);
      expect(resolved(t), <String>['7-12']);
    });

    test('deleting a whole node collapses it', () {
      final IntervalTree t = IntervalTree()..insert(node(5, 10));
      t.acceptReplace(5, 5, 0, false);
      expect(resolved(t), <String>['5-5']);
    });

    test('deleting after a node leaves it alone', () {
      final IntervalTree t = IntervalTree()..insert(node(0, 5));
      t.acceptReplace(10, 3, 0, false);
      expect(resolved(t), <String>['0-5']);
    });

    test('a node spanning the whole edit is trimmed', () {
      final IntervalTree t = IntervalTree()..insert(node(0, 20));
      t.acceptReplace(5, 10, 0, false);
      expect(resolved(t), <String>['0-10']);
    });
  });

  group('edits — replace', () {
    test('a replacement of equal length keeps offsets stable', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5))
        ..insert(node(10, 15));
      t.acceptReplace(7, 2, 2, false);
      expect(resolved(t), <String>['0-5', '10-15']);
    });

    test('a shorter replacement shrinks the gap', () {
      final IntervalTree t = IntervalTree()..insert(node(10, 15));
      t.acceptReplace(0, 5, 2, false);
      expect(resolved(t), <String>['7-12']);
    });
  });

  group('many nodes', () {
    test('a large tree stays consistent through repeated edits', () {
      final IntervalTree t = IntervalTree();
      for (int i = 0; i < 50; i++) {
        t.insert(node(i * 10, i * 10 + 5));
      }

      // Insert 3 characters at the very start; every node shifts by 3.
      t.acceptReplace(0, 0, 3, false);

      final List<IntervalNode> all = t.getAllInOrder();
      expect(all, hasLength(50));

      // Node 0 starts exactly at the insertion point. With AlwaysGrows its
      // start does not move, so the range absorbs the inserted text (0-8);
      // every later node shifts by 3.
      expect(all[0].cachedAbsoluteStart, 0);
      expect(all[0].cachedAbsoluteEnd, 8);
      for (int i = 1; i < 50; i++) {
        expect(all[i].cachedAbsoluteStart, i * 10 + 3,
            reason: 'node $i start');
        expect(all[i].cachedAbsoluteEnd, i * 10 + 8,
            reason: 'node $i end');
      }
    });

    test('deleting a middle node keeps the others ordered', () {
      final IntervalTree t = IntervalTree()
        ..insert(node(0, 5))
        ..insert(node(10, 15))
        ..insert(node(20, 25));

      final IntervalNode middle = t.getAllInOrder()[1];
      t.delete(middle);

      expect(resolved(t), <String>['0-5', '20-25']);
    });
  });

  group('metadata', () {
    test('stickiness round-trips through the packed metadata', () {
      for (final int s in <int>[
        TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
        TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
        TrackedRangeStickiness.growsOnlyWhenTypingBefore,
        TrackedRangeStickiness.growsOnlyWhenTypingAfter,
      ]) {
        final IntervalNode n = node(0, 5, stickiness: s);
        expect(getNodeStickiness(n), s);
      }
    });

    test('validation decorations are flagged from the class name', () {
      final IntervalNode error = IntervalNode('e', 0, 5)
        ..setOptions(const DecorationOptionsLike(
            className: DecorationClassName.editorErrorDecoration));
      expect(getNodeIsForValidation(error), isTrue);

      final IntervalNode plain = IntervalNode('p', 0, 5)
        ..setOptions(const DecorationOptionsLike(className: 'my-class'));
      expect(getNodeIsForValidation(plain), isFalse);
    });

    test('glyph-margin and font flags', () {
      final IntervalNode n = IntervalNode('n', 0, 5)
        ..setOptions(const DecorationOptionsLike(
            glyphMarginClassName: 'g', affectsFont: true));
      expect(getNodeIsInGlyphMargin(n), isTrue);
      expect(getNodeAffectsFont(n), isTrue);
    });
  });
}
