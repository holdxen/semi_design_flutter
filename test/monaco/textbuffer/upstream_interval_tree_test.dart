// Upstream-derived acceptance tests for the interval tree (decorations).
//
// Ported from VS Code HEAD
// `src/vs/editor/test/common/model/intervalTree.test.ts`:
//  * "IntervalTree 1" generated cases (`gen01`..`gen18`, `force delta overflow`):
//    the expected sequence is the Upstream Oracle (intervals sorted by start/end),
//    and every step asserts the Upstream tree invariants and in-order contents.
//  * "IntervalTree 1 / searching" Cormen interval-tree search expectations.
//  * "IntervalTree 2 / nodeAcceptEdit": the complete 208-row stickiness matrix
//    copied verbatim from the Upstream test source.
//
// No expectation is derived from the Dart implementation: the generated cases
// follow the Upstream test's own Oracle, and the matrix/Cormen tables are copied
// from the Upstream test file.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart';

class _Interval {
  _Interval(this.start, this.end);
  int start;
  int end;
}

class _TestState {
  final IntervalTree tree = IntervalTree();
  final List<IntervalNode?> treeNodes = <IntervalNode?>[];
  final List<_Interval?> oracleNodes = <_Interval?>[];
  final List<_Interval> oracle = <_Interval>[];
  int lastNodeId = -1;

  void _oracleInsert(_Interval interval) {
    oracle.add(interval);
    oracle.sort((_Interval a, _Interval b) =>
        a.start == b.start ? a.end - b.end : a.start - b.start);
  }

  void _oracleDelete(_Interval interval) {
    for (int i = 0; i < oracle.length; i++) {
      if (identical(oracle[i], interval)) {
        oracle.removeAt(i);
        return;
      }
    }
  }

  void acceptOp(Map<String, Object> op) {
    final String type = op['type'] as String;
    if (type == 'insert') {
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      lastNodeId++;
      final IntervalNode node = IntervalNode('', begin, end);
      tree.insert(node);
      treeNodes.add(node);
      final _Interval interval = _Interval(begin, end);
      oracleNodes.add(interval);
      _oracleInsert(interval);
    } else if (type == 'delete') {
      final int id = op['id'] as int;
      tree.delete(treeNodes[id]!);
      _oracleDelete(oracleNodes[id]!);
      treeNodes[id] = null;
      oracleNodes[id] = null;
    } else if (type == 'change') {
      final int id = op['id'] as int;
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      tree.delete(treeNodes[id]!);
      treeNodes[id]!.reset(0, begin, end, null);
      tree.insert(treeNodes[id]!);
      _oracleDelete(oracleNodes[id]!);
      oracleNodes[id]!.start = begin;
      oracleNodes[id]!.end = end;
      _oracleInsert(oracleNodes[id]!);
    } else {
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      final List<IntervalNode> actualNodes =
          tree.intervalSearch(begin, end, 0, false, false, 0, false);
      final List<List<int>> actual = actualNodes
          .map((IntervalNode n) =>
              <int>[n.cachedAbsoluteStart, n.cachedAbsoluteEnd])
          .toList();
      final List<List<int>> expected = oracle
          .where((_Interval i) => i.start <= end && i.end >= begin)
          .map((_Interval i) => <int>[i.start, i.end])
          .toList();
      expect(actual, expected,
          reason: 'intervalSearch($begin, $end) order and results');
      return;
    }

    expectIntervalTreeInvariants(tree);
    final List<List<int>> actual = tree
        .getAllInOrder()
        .map((IntervalNode n) =>
            <int>[n.cachedAbsoluteStart, n.cachedAbsoluteEnd])
        .toList();
    final List<List<int>> expected =
        oracle.map((_Interval i) => <int>[i.start, i.end]).toList();
    expect(actual, expected, reason: 'getAllInOrder after $op');
  }
}

void _runOps(List<Map<String, Object>> ops) {
  final _TestState state = _TestState();
  for (final Map<String, Object> op in ops) {
    state.acceptOp(op);
  }
}

// ---------------------------------------------------------------------------
// Port of Upstream `assertTreeInvariants`.
// ---------------------------------------------------------------------------

int _depth(IntervalNode n) {
  if (identical(n, intervalSentinel)) return 1;
  expect(_depth(n.left), _depth(n.right), reason: 'red-black depth');
  return (getNodeColor(n) == IntervalNodeColor.black ? 1 : 0) + _depth(n.left);
}

void _assertValidNode(IntervalNode n, int delta) {
  if (identical(n, intervalSentinel)) return;
  final IntervalNode l = n.left;
  final IntervalNode r = n.right;

  if (getNodeColor(n) == IntervalNodeColor.red) {
    expect(getNodeColor(l), IntervalNodeColor.black);
    expect(getNodeColor(r), IntervalNodeColor.black);
  }

  int expectedMaxEnd = n.end;
  if (!identical(l, intervalSentinel)) {
    expect(
        intervalCompare(l.start + delta, l.end + delta, n.start + delta,
            n.end + delta) <=
            0,
        isTrue,
        reason: 'left interval ordering');
    expectedMaxEnd = max(expectedMaxEnd, l.maxEnd);
  }
  if (!identical(r, intervalSentinel)) {
    expect(
        intervalCompare(n.start + delta, n.end + delta, r.start + delta + n.delta,
                r.end + delta + n.delta) <=
            0,
        isTrue,
        reason: 'right interval ordering');
    expectedMaxEnd = max(expectedMaxEnd, r.maxEnd + n.delta);
  }
  expect(n.maxEnd, expectedMaxEnd, reason: 'maxEnd');

  _assertValidNode(l, delta);
  _assertValidNode(r, delta + n.delta);
}

void expectIntervalTreeInvariants(IntervalTree t) {
  expect(getNodeColor(intervalSentinel), IntervalNodeColor.black);
  expect(identical(intervalSentinel.parent, intervalSentinel), isTrue);
  expect(identical(intervalSentinel.left, intervalSentinel), isTrue);
  expect(identical(intervalSentinel.right, intervalSentinel), isTrue);
  expect(intervalSentinel.start, 0);
  expect(intervalSentinel.end, 0);
  expect(intervalSentinel.delta, 0);
  expect(identical(t.root.parent, intervalSentinel), isTrue);
  if (identical(t.root, intervalSentinel)) return;
  expect(getNodeColor(t.root), IntervalNodeColor.black);
  expect(_depth(t.root.left), _depth(t.root.right));
  _assertValidNode(t.root, 0);
}

void main() {
  // Port of Upstream "IntervalTree 1".
  group('IntervalTree 1', () {
    group('generated', () {
    test('gen01', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 28, 'end': 35},
        {'type': 'insert', 'begin': 52, 'end': 54},
        {'type': 'insert', 'begin': 63, 'end': 69},
      ]);
    });

    test('gen02', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 80, 'end': 89},
        {'type': 'insert', 'begin': 92, 'end': 100},
        {'type': 'insert', 'begin': 99, 'end': 99},
      ]);
    });

    test('gen03', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 89, 'end': 96},
        {'type': 'insert', 'begin': 71, 'end': 74},
        {'type': 'delete', 'id': 1},
      ]);
    });

    test('gen04', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 44, 'end': 46},
        {'type': 'insert', 'begin': 85, 'end': 88},
        {'type': 'delete', 'id': 0},
      ]);
    });

    test('gen05', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 82, 'end': 90},
        {'type': 'insert', 'begin': 69, 'end': 73},
        {'type': 'delete', 'id': 0},
        {'type': 'delete', 'id': 1},
      ]);
    });

    test('gen06', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 41, 'end': 63},
        {'type': 'insert', 'begin': 98, 'end': 98},
        {'type': 'insert', 'begin': 47, 'end': 51},
        {'type': 'delete', 'id': 2},
      ]);
    });

    test('gen07', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 24, 'end': 26},
        {'type': 'insert', 'begin': 11, 'end': 28},
        {'type': 'insert', 'begin': 27, 'end': 30},
        {'type': 'insert', 'begin': 80, 'end': 85},
        {'type': 'delete', 'id': 1},
      ]);
    });

    test('gen08', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 100, 'end': 100},
        {'type': 'insert', 'begin': 100, 'end': 100},
      ]);
    });

    test('gen09', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 58, 'end': 65},
        {'type': 'insert', 'begin': 82, 'end': 96},
        {'type': 'insert', 'begin': 58, 'end': 65},
      ]);
    });

    test('gen10', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 32, 'end': 40},
        {'type': 'insert', 'begin': 25, 'end': 29},
        {'type': 'insert', 'begin': 24, 'end': 32},
      ]);
    });

    test('gen11', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 25, 'end': 70},
        {'type': 'insert', 'begin': 99, 'end': 100},
        {'type': 'insert', 'begin': 46, 'end': 51},
        {'type': 'insert', 'begin': 57, 'end': 57},
        {'type': 'delete', 'id': 2},
      ]);
    });

    test('gen12', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 20, 'end': 26},
        {'type': 'insert', 'begin': 10, 'end': 18},
        {'type': 'insert', 'begin': 99, 'end': 99},
        {'type': 'insert', 'begin': 37, 'end': 59},
        {'type': 'delete', 'id': 2},
      ]);
    });

    test('gen13', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 3, 'end': 91},
        {'type': 'insert', 'begin': 57, 'end': 57},
        {'type': 'insert', 'begin': 35, 'end': 44},
        {'type': 'insert', 'begin': 72, 'end': 81},
        {'type': 'delete', 'id': 2},
      ]);
    });

    test('gen14', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 58, 'end': 61},
        {'type': 'insert', 'begin': 34, 'end': 35},
        {'type': 'insert', 'begin': 56, 'end': 62},
        {'type': 'insert', 'begin': 69, 'end': 78},
        {'type': 'delete', 'id': 0},
      ]);
    });

    test('gen15', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 63, 'end': 69},
        {'type': 'insert', 'begin': 17, 'end': 24},
        {'type': 'insert', 'begin': 3, 'end': 13},
        {'type': 'insert', 'begin': 84, 'end': 94},
        {'type': 'insert', 'begin': 18, 'end': 23},
        {'type': 'insert', 'begin': 96, 'end': 98},
        {'type': 'delete', 'id': 1},
      ]);
    });

    test('gen16', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 27, 'end': 27},
        {'type': 'insert', 'begin': 42, 'end': 87},
        {'type': 'insert', 'begin': 42, 'end': 49},
        {'type': 'insert', 'begin': 69, 'end': 71},
        {'type': 'insert', 'begin': 20, 'end': 27},
        {'type': 'insert', 'begin': 8, 'end': 9},
        {'type': 'insert', 'begin': 42, 'end': 49},
        {'type': 'delete', 'id': 1},
      ]);
    });

    test('gen17', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 21, 'end': 23},
        {'type': 'insert', 'begin': 83, 'end': 87},
        {'type': 'insert', 'begin': 56, 'end': 58},
        {'type': 'insert', 'begin': 1, 'end': 55},
        {'type': 'insert', 'begin': 56, 'end': 59},
        {'type': 'insert', 'begin': 58, 'end': 60},
        {'type': 'insert', 'begin': 56, 'end': 65},
        {'type': 'delete', 'id': 1},
        {'type': 'delete', 'id': 0},
        {'type': 'delete', 'id': 6},
      ]);
    });

    test('gen18', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 25, 'end': 25},
        {'type': 'insert', 'begin': 67, 'end': 79},
        {'type': 'delete', 'id': 0},
        {'type': 'search', 'begin': 65, 'end': 75},
      ]);
    });

    test('force delta overflow', () {
      _runOps(<Map<String, Object>>[
        {'type': 'insert', 'begin': 686081138593427, 'end': 733009856502260},
        {'type': 'insert', 'begin': 591031326181669, 'end': 591031326181672},
        {'type': 'insert', 'begin': 940037682731896, 'end': 940037682731903},
        {'type': 'insert', 'begin': 598413641151120, 'end': 598413641151128},
        {'type': 'insert', 'begin': 800564156553344, 'end': 800564156553351},
        {'type': 'insert', 'begin': 894198957565481, 'end': 894198957565491},
      ]);
    });
    });

    group('searching', () {
      // Upstream `createCormenTree`: [16,21], [8,9], [25,30], [5,8], [15,23],
      // [17,19], [26,26], [0,3], [6,10], [19,20].
      late IntervalTree tree;
      late List<IntervalNode> nodes;

      setUp(() {
        tree = IntervalTree();
        nodes = <IntervalNode>[];
        const List<List<int>> data = <List<int>>[
      [16, 21],
      [8, 9],
      [25, 30],
      [5, 8],
      [15, 23],
      [17, 19],
      [26, 26],
      [0, 3],
      [6, 10],
      [19, 20],
        ];
        for (final List<int> interval in data) {
          final IntervalNode node = IntervalNode('', interval[0], interval[1]);
          tree.insert(node);
          nodes.add(node);
        }
      });

      void expectSearch(int start, int end, List<List<int>> expected) {
        final List<IntervalNode> found =
            tree.intervalSearch(start, end, 0, false, false, 0, false);
        final List<List<int>> actual = found
            .map((IntervalNode n) =>
                <int>[n.cachedAbsoluteStart, n.cachedAbsoluteEnd])
            .toList();
        expect(actual, expected, reason: 'intervalSearch($start, $end)');
      }

      test('cormen 1->2', () {
        expectSearch(1, 2, <List<int>>[
          <int>[0, 3],
        ]);
      });

      test('cormen 4->8', () {
        expectSearch(4, 8, <List<int>>[
          <int>[5, 8],
          <int>[6, 10],
          <int>[8, 9],
        ]);
      });

      test('cormen 10->15', () {
        expectSearch(10, 15, <List<int>>[
          <int>[6, 10],
          <int>[15, 23],
        ]);
      });

      test('cormen 21->25', () {
        expectSearch(21, 25, <List<int>>[
          <int>[15, 23],
          <int>[16, 21],
          <int>[25, 30],
        ]);
      });

      test('cormen 24->24', () {
        expectSearch(24, 24, <List<int>>[]);
      });
    });
  });

  // Port of Upstream "IntervalTree 2 / nodeAcceptEdit" (all 208 rows).
  group('IntervalTree 2', () {
    test('nodeAcceptEdit', () {
      const List<List<Object>> rows = <List<Object>>[
      ['A.000', 0, 0, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 0],
      ['A.001', 0, 0, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 0],
      ['A.002', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 0, false, 0, 0],
      ['A.003', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 0, false, 0, 0],
      ['A.004', 0, 0, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 0],
      ['A.005', 0, 0, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 0],
      ['A.006', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 0, true, 0, 0],
      ['A.007', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 0, true, 0, 0],
      ['A.008', 0, 0, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 1, false, 0, 1],
      ['A.009', 0, 0, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 1, false, 1, 1],
      ['A.010', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 1, false, 0, 0],
      ['A.011', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 1, false, 1, 1],
      ['A.012', 0, 0, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 1],
      ['A.013', 0, 0, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 1],
      ['A.014', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 1, true, 1, 1],
      ['A.015', 0, 0, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 1, true, 1, 1],
      ['B.000', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 5],
      ['B.001', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 5],
      ['B.002', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 0, false, 0, 5],
      ['B.003', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 0, false, 0, 5],
      ['B.004', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 5],
      ['B.005', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 5],
      ['B.006', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 0, true, 0, 5],
      ['B.007', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 0, true, 0, 5],
      ['B.008', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 1, false, 0, 6],
      ['B.009', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 1, false, 1, 6],
      ['B.010', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 1, false, 0, 6],
      ['B.011', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 1, false, 1, 6],
      ['B.012', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 6],
      ['B.013', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 6],
      ['B.014', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 0, 0, 1, true, 1, 6],
      ['B.015', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 0, 0, 1, true, 1, 6],
      ['B.016', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 2, 2, 1, false, 0, 6],
      ['B.017', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 2, 2, 1, false, 0, 6],
      ['B.018', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 2, 2, 1, false, 0, 6],
      ['B.019', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 2, 2, 1, false, 0, 6],
      ['B.020', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 2, 2, 1, true, 0, 6],
      ['B.021', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 2, 2, 1, true, 0, 6],
      ['B.022', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 2, 2, 1, true, 0, 6],
      ['B.023', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 2, 2, 1, true, 0, 6],
      ['B.024', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 5, 1, false, 0, 6],
      ['B.025', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 5, 1, false, 0, 5],
      ['B.026', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 5, 1, false, 0, 5],
      ['B.027', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 5, 1, false, 0, 6],
      ['B.028', 0, 5, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 5, 1, true, 0, 6],
      ['B.029', 0, 5, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 5, 1, true, 0, 6],
      ['B.030', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 5, 1, true, 0, 6],
      ['B.031', 0, 5, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 5, 1, true, 0, 6],
      ['B.032', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 5, 2, false, 5, 11],
      ['B.033', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 5, 2, false, 6, 11],
      ['B.034', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 5, 2, false, 5, 11],
      ['B.035', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 5, 2, false, 6, 11],
      ['B.036', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 5, 2, true, 6, 11],
      ['B.037', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 5, 2, true, 6, 11],
      ['B.038', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 5, 2, true, 6, 11],
      ['B.039', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 5, 2, true, 6, 11],
      ['B.040', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 3, 5, 1, false, 4, 9],
      ['B.041', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 3, 5, 1, false, 4, 9],
      ['B.042', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 3, 5, 1, false, 4, 9],
      ['B.043', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 3, 5, 1, false, 4, 9],
      ['B.044', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 3, 5, 1, true, 4, 9],
      ['B.045', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 3, 5, 1, true, 4, 9],
      ['B.046', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 3, 5, 1, true, 4, 9],
      ['B.047', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 3, 5, 1, true, 4, 9],
      ['B.048', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 3, false, 5, 11],
      ['B.049', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 3, false, 5, 11],
      ['B.050', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 3, false, 5, 11],
      ['B.051', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 3, false, 5, 11],
      ['B.052', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 3, true, 7, 11],
      ['B.053', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 3, true, 7, 11],
      ['B.054', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 3, true, 7, 11],
      ['B.055', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 3, true, 7, 11],
      ['B.056', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 1, false, 5, 9],
      ['B.057', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 1, false, 5, 9],
      ['B.058', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 1, false, 5, 9],
      ['B.059', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 1, false, 5, 9],
      ['B.060', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 1, true, 5, 9],
      ['B.061', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 1, true, 5, 9],
      ['B.062', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 1, true, 5, 9],
      ['B.063', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 1, true, 5, 9],
      ['B.064', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 6, 2, false, 5, 11],
      ['B.065', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 6, 2, false, 5, 11],
      ['B.066', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 6, 2, false, 5, 11],
      ['B.067', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 6, 2, false, 5, 11],
      ['B.068', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 6, 2, true, 7, 11],
      ['B.069', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 6, 2, true, 7, 11],
      ['B.070', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 6, 2, true, 7, 11],
      ['B.071', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 6, 2, true, 7, 11],
      ['B.072', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 7, 1, false, 5, 9],
      ['B.073', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 7, 1, false, 5, 9],
      ['B.074', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 7, 1, false, 5, 9],
      ['B.075', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 7, 1, false, 5, 9],
      ['B.076', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 7, 1, true, 6, 9],
      ['B.077', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 7, 1, true, 6, 9],
      ['B.078', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 7, 1, true, 6, 9],
      ['B.079', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 7, 1, true, 6, 9],
      ['B.080', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 10, 2, false, 5, 11],
      ['B.081', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 10, 2, false, 5, 10],
      ['B.082', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 10, 2, false, 5, 10],
      ['B.083', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 10, 2, false, 5, 11],
      ['B.084', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 10, 2, true, 5, 11],
      ['B.085', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 10, 2, true, 5, 11],
      ['B.086', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 10, 2, true, 5, 11],
      ['B.087', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 10, 2, true, 5, 11],
      ['B.088', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 8, 10, 1, false, 5, 9],
      ['B.089', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 8, 10, 1, false, 5, 9],
      ['B.090', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 8, 10, 1, false, 5, 9],
      ['B.091', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 8, 10, 1, false, 5, 9],
      ['B.092', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 8, 10, 1, true, 5, 9],
      ['B.093', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 8, 10, 1, true, 5, 9],
      ['B.094', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 8, 10, 1, true, 5, 9],
      ['B.095', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 8, 10, 1, true, 5, 9],
      ['B.096', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 3, false, 5, 10],
      ['B.097', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 3, false, 5, 10],
      ['B.098', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 3, false, 5, 10],
      ['B.099', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 3, false, 5, 10],
      ['B.100', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 3, true, 5, 12],
      ['B.101', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 3, true, 5, 12],
      ['B.102', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 3, true, 5, 12],
      ['B.103', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 3, true, 5, 12],
      ['B.104', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 1, false, 5, 10],
      ['B.105', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 1, false, 5, 10],
      ['B.106', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 1, false, 5, 10],
      ['B.107', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 1, false, 5, 10],
      ['B.108', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 1, true, 5, 10],
      ['B.109', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 1, true, 5, 10],
      ['B.110', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 1, true, 5, 10],
      ['B.111', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 1, true, 5, 10],
      ['B.112', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 11, 3, false, 5, 10],
      ['B.113', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 11, 3, false, 5, 10],
      ['B.114', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 11, 3, false, 5, 10],
      ['B.115', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 11, 3, false, 5, 10],
      ['B.116', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 11, 3, true, 5, 13],
      ['B.117', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 11, 3, true, 5, 13],
      ['B.118', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 11, 3, true, 5, 13],
      ['B.119', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 11, 3, true, 5, 13],
      ['B.120', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 12, 1, false, 5, 10],
      ['B.121', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 12, 1, false, 5, 10],
      ['B.122', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 12, 1, false, 5, 10],
      ['B.123', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 12, 1, false, 5, 10],
      ['B.124', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 12, 1, true, 5, 11],
      ['B.125', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 12, 1, true, 5, 11],
      ['B.126', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 12, 1, true, 5, 11],
      ['B.127', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 12, 1, true, 5, 11],
      ['B.128', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 5, 0, false, 4, 9],
      ['B.129', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 5, 0, false, 4, 9],
      ['B.130', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 5, 0, false, 4, 9],
      ['B.131', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 5, 0, false, 4, 9],
      ['B.132', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 5, 0, true, 4, 9],
      ['B.133', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 5, 0, true, 4, 9],
      ['B.134', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 5, 0, true, 4, 9],
      ['B.135', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 5, 0, true, 4, 9],
      ['B.136', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 0, false, 4, 8],
      ['B.137', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 0, false, 4, 8],
      ['B.138', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 0, false, 4, 8],
      ['B.139', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 0, false, 4, 8],
      ['B.140', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 4, 6, 0, true, 4, 8],
      ['B.141', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 4, 6, 0, true, 4, 8],
      ['B.142', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 4, 6, 0, true, 4, 8],
      ['B.143', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 4, 6, 0, true, 4, 8],
      ['B.144', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 6, 0, false, 5, 9],
      ['B.145', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 6, 0, false, 5, 9],
      ['B.146', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 6, 0, false, 5, 9],
      ['B.147', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 6, 0, false, 5, 9],
      ['B.148', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 6, 0, true, 5, 9],
      ['B.149', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 6, 0, true, 5, 9],
      ['B.150', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 6, 0, true, 5, 9],
      ['B.151', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 6, 0, true, 5, 9],
      ['B.152', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 10, 0, false, 5, 9],
      ['B.153', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 10, 0, false, 5, 9],
      ['B.154', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 10, 0, false, 5, 9],
      ['B.155', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 10, 0, false, 5, 9],
      ['B.156', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 10, 0, true, 5, 9],
      ['B.157', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 10, 0, true, 5, 9],
      ['B.158', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 10, 0, true, 5, 9],
      ['B.159', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 10, 0, true, 5, 9],
      ['B.160', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 0, false, 5, 9],
      ['B.161', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 0, false, 5, 9],
      ['B.162', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 0, false, 5, 9],
      ['B.163', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 0, false, 5, 9],
      ['B.164', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 9, 11, 0, true, 5, 9],
      ['B.165', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 9, 11, 0, true, 5, 9],
      ['B.166', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 9, 11, 0, true, 5, 9],
      ['B.167', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 9, 11, 0, true, 5, 9],
      ['B.168', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 11, 0, false, 5, 10],
      ['B.169', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 11, 0, false, 5, 10],
      ['B.170', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 11, 0, false, 5, 10],
      ['B.171', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 11, 0, false, 5, 10],
      ['B.172', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 10, 11, 0, true, 5, 10],
      ['B.173', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 10, 11, 0, true, 5, 10],
      ['B.174', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 10, 11, 0, true, 5, 10],
      ['B.175', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 10, 11, 0, true, 5, 10],
      ['B.176', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 10, 3, false, 5, 8],
      ['B.177', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 10, 3, false, 5, 8],
      ['B.178', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 10, 3, false, 5, 8],
      ['B.179', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 10, 3, false, 5, 8],
      ['B.180', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 10, 3, true, 8, 8],
      ['B.181', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 10, 3, true, 8, 8],
      ['B.182', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 10, 3, true, 8, 8],
      ['B.183', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 10, 3, true, 8, 8],
      ['B.184', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 10, 7, false, 5, 12],
      ['B.185', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 10, 7, false, 5, 10],
      ['B.186', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 10, 7, false, 5, 10],
      ['B.187', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 10, 7, false, 5, 12],
      ['B.188', 5, 10, TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges, 5, 10, 7, true, 12, 12],
      ['B.189', 5, 10, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges, 5, 10, 7, true, 12, 12],
      ['B.190', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingBefore, 5, 10, 7, true, 12, 12],
      ['B.191', 5, 10, TrackedRangeStickiness.growsOnlyWhenTypingAfter, 5, 10, 7, true, 12, 12],
      ];
      for (final List<Object> row in rows) {
        final String msg = row[0] as String;
        final IntervalNode node =
            IntervalNode('', row[1] as int, row[2] as int);
        setNodeStickiness(node, row[3] as int);
        nodeAcceptEdit(node, row[4] as int, row[5] as int, row[6] as int,
            row[7] as bool);
        expect(<int>[node.start, node.end], <int>[row[8] as int, row[9] as int],
            reason: 'nodeAcceptEdit $msg');
      }
    });
  });
}
