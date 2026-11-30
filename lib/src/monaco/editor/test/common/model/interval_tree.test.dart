// Generated 1:1 from intervalTree.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show TrackedRangeStickiness;
import '../../../common/model/interval_tree.dart'
    show
        IntervalNode,
        IntervalTree,
        NodeColor,
        SENTINEL,
        getNodeColor,
        intervalCompare,
        nodeAcceptEdit,
        setNodeStickiness;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) =>
    (records[currentCase] ??= <Object?>[]).add(entry);
// ignore: unused_element
void _check(Object? a, Object? b) =>
    _add(<Object?>['eq', a.toString(), b.toString()]);
// ignore: unused_element
void _checkNeq(Object? a, Object? b) =>
    _add(<Object?>['neq', a.toString(), b.toString()]);
// ignore: unused_element
void _checkOk(Object? a) => _add(<Object?>['ok', a.toString(), 'true']);
Object? _norm(Object? v) {
  if (v is Iterable) return v.map(_norm).toList();
  if (v is Map) {
    return v.map((k, value) => MapEntry<String, Object?>(k as String, _norm(value)));
  }
  if (v is Interval) return <Object?>[v.start, v.end];
  return v;
}
void _checkJson(Object? a, Object? b) =>
    _add(<Object?>['json', jsonEncode(_norm(a)), jsonEncode(_norm(b))]);

void _assert(bool condition, String message) {
  if (!condition) throw StateError(message);
}

class Interval {
  Interval(this.start, this.end);
  int start;
  int end;
}

class Oracle {
  final List<Interval> intervals = <Interval>[];
  Interval insert(Interval interval) {
    intervals.add(interval);
    intervals.sort((Interval a, Interval b) => a.start == b.start
        ? a.end - b.end
        : a.start - b.start);
    return interval;
  }
  void delete(Interval interval) {
    for (int i = 0; i < intervals.length; i++) {
      if (identical(intervals[i], interval)) {
        intervals.removeAt(i);
        return;
      }
    }
  }
  List<Interval> search(Interval interval) {
    final List<Interval> result = <Interval>[];
    for (final Interval int in intervals) {
      if (int.start <= interval.end && int.end >= interval.start) result.add(int);
    }
    return result;
  }
}

class TestState {
  final Oracle _oracle = Oracle();
  final IntervalTree _tree = IntervalTree();
  int _lastNodeId = -1;
  final List<IntervalNode?> _treeNodes = <IntervalNode?>[];
  final List<Interval?> _oracleNodes = <Interval?>[];

  void acceptOp(Map<String, Object?> op) {
    final String type = op['type'] as String;
    if (type == 'insert') {
      final int nodeId = ++_lastNodeId;
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      _setTreeNode(nodeId, IntervalNode('', begin, end));
      _tree.insert(_treeNodes[nodeId]!);
      _setOracleNode(nodeId, _oracle.insert(Interval(begin, end)));
    } else if (type == 'delete') {
      final int id = op['id'] as int;
      _tree.delete(_treeNodes[id]!);
      _oracle.delete(_oracleNodes[id]!);
      _treeNodes[id] = null;
      _oracleNodes[id] = null;
    } else if (type == 'change') {
      final int id = op['id'] as int;
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      _tree.delete(_treeNodes[id]!);
      _treeNodes[id]!.reset(0, begin, end, Range(0, 0, 0, 0));
      _tree.insert(_treeNodes[id]!);
      _oracle.delete(_oracleNodes[id]!);
      _oracleNodes[id]!.start = begin;
      _oracleNodes[id]!.end = end;
      _oracle.insert(_oracleNodes[id]!);
    } else {
      final int begin = op['begin'] as int;
      final int end = op['end'] as int;
      final List<IntervalNode> nodes =
          _tree.intervalSearch(begin, end, 0, false, false, 0, false);
      final List<Interval> actual = nodes
          .map((IntervalNode n) =>
              Interval(n.cachedAbsoluteStart, n.cachedAbsoluteEnd))
          .toList();
      final List<Interval> expected = _oracle.search(Interval(begin, end));
      _checkJson(actual, expected);
      return;
    }
    _assertTreeInvariants(_tree);
    final List<Interval> actual = _tree
        .getAllInOrder()
        .map((IntervalNode n) =>
            Interval(n.cachedAbsoluteStart, n.cachedAbsoluteEnd))
        .toList();
    _checkJson(actual, _oracle.intervals);
  }

  void _setTreeNode(int id, IntervalNode? node) {
    while (_treeNodes.length <= id) _treeNodes.add(null);
    _treeNodes[id] = node;
  }

  void _setOracleNode(int id, Interval? interval) {
    while (_oracleNodes.length <= id) _oracleNodes.add(null);
    _oracleNodes[id] = interval;
  }

  int getExistingNodeId(int index) {
    int currIndex = -1;
    for (int i = 0; i < _treeNodes.length; i++) {
      if (_treeNodes[i] == null) continue;
      currIndex++;
      if (currIndex == index) return i;
    }
    throw StateError('unexpected');
  }
}

void _testIntervalTree(List<Object?> ops) {
  final TestState state = TestState();
  for (final Object? op in ops) state.acceptOp(op as Map<String, Object?>);
}

// ignore: unused_element
void _printTree(IntervalTree tree, IntervalNode n, String indent, int delta,
    List<String> out) {
  out.add('$indent[${getNodeColor(n) == NodeColor.Red ? 'R' : 'B'},${n.delta}, '
      '${n.start}->${n.end}, ${n.maxEnd}] : '
      '{${delta + n.start}->${delta + n.end}}, '
      'maxEnd: ${n.maxEnd + delta}\n');
  if (!identical(n.left, SENTINEL)) {
    _printTree(tree, n.left, '$indent    ', delta, out);
  } else {
    out.add('$indent    NIL\n');
  }
  if (!identical(n.right, SENTINEL)) {
    _printTree(tree, n.right, '$indent    ', delta + n.delta, out);
  } else {
    out.add('$indent    NIL\n');
  }
}

int _depth(IntervalNode? n) {
  n ??= SENTINEL;
  if (identical(n, SENTINEL)) return 1;
  _assert(_depth(n.left) == _depth(n.right), 'depth');
  return (getNodeColor(n) == NodeColor.Black ? 1 : 0) + _depth(n.left);
}

void _assertValidNode(IntervalNode n, int delta) {
  if (identical(n, SENTINEL)) return;
  final IntervalNode l = n.left;
  final IntervalNode r = n.right;
  if (getNodeColor(n) == NodeColor.Red) {
    _assert(getNodeColor(l) == NodeColor.Black, 'red left');
    _assert(getNodeColor(r) == NodeColor.Black, 'red right');
  }
  int expectedMaxEnd = n.end;
  if (!identical(l, SENTINEL)) {
    _assert(intervalCompare(
            l.start + delta, l.end + delta, n.start + delta, n.end + delta) <=
        0, 'left order');
    expectedMaxEnd = _max(expectedMaxEnd, l.maxEnd);
  }
  if (!identical(r, SENTINEL)) {
    _assert(intervalCompare(n.start + delta, n.end + delta,
            r.start + delta + n.delta, r.end + delta + n.delta) <= 0,
        'right order');
    expectedMaxEnd = _max(expectedMaxEnd, r.maxEnd + n.delta);
  }
  _assert(n.maxEnd == expectedMaxEnd, 'maxEnd');
  _assertValidNode(l, delta);
  _assertValidNode(r, delta + n.delta);
}

void _assertValidTree(IntervalTree tree) {
  if (identical(tree.root, SENTINEL)) return;
  _assert(getNodeColor(tree.root) == NodeColor.Black, 'root black');
  _assert(_depth(tree.root.left) == _depth(tree.root.right), 'depth');
  _assertValidNode(tree.root, 0);
}

void _assertTreeInvariants(IntervalTree tree) {
  _assert(getNodeColor(SENTINEL) == NodeColor.Black, 'sentinel black');
  _assert(identical(SENTINEL.parent, SENTINEL), 'sentinel parent');
  _assert(identical(SENTINEL.left, SENTINEL), 'sentinel left');
  _assert(identical(SENTINEL.right, SENTINEL), 'sentinel right');
  _assert(SENTINEL.start == 0 && SENTINEL.end == 0 && SENTINEL.delta == 0,
      'sentinel values');
  _assert(identical(tree.root.parent, SENTINEL), 'root parent');
  _assertValidTree(tree);
}

int _max(int a, int b) => a > b ? a : b;

IntervalTree _createCormenTree() {
  final IntervalTree tree = IntervalTree();
  const List<List<int>> data = <List<int>>[
    <int>[16, 21], <int>[8, 9], <int>[25, 30], <int>[5, 8], <int>[15, 23],
    <int>[17, 19], <int>[26, 26], <int>[0, 3], <int>[6, 10], <int>[19, 20],
  ];
  for (final List<int> entry in data) {
    tree.insert(IntervalNode('', entry[0], entry[1]));
  }
  return tree;
}

final IntervalTree _cormenTree = _createCormenTree();

void _assertIntervalSearch(int start, int end, List<Object?> expected) {
  final List<IntervalNode> nodes =
      _cormenTree.intervalSearch(start, end, 0, false, false, 0, false);
  final List<Interval> actual = nodes
      .map((IntervalNode n) => Interval(n.cachedAbsoluteStart, n.cachedAbsoluteEnd))
      .toList();
  _checkJson(actual, expected);
}

void _assertNodeAcceptEdit(
  String msg,
  int nodeStart,
  int nodeEnd,
  int nodeStickiness,
  int start,
  int end,
  int textLength,
  bool forceMoveMarkers,
  int expectedNodeStart,
  int expectedNodeEnd,
) {
  final IntervalNode node = IntervalNode('', nodeStart, nodeEnd);
  setNodeStickiness(node, nodeStickiness);
  nodeAcceptEdit(node, start, end, textLength, forceMoveMarkers);
  _checkJson(<Object?>[node.start, node.end],
      <Object?>[expectedNodeStart, expectedNodeEnd]);
}

void test_00() {
  currentCase = 'IntervalTree 1 :: generated :: gen01';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 28, 'end': 35}, <String, Object?>{'type': 'insert', 'begin': 52, 'end': 54}, <String, Object?>{'type': 'insert', 'begin': 63, 'end': 69}]);
}

void test_01() {
  currentCase = 'IntervalTree 1 :: generated :: gen02';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 80, 'end': 89}, <String, Object?>{'type': 'insert', 'begin': 92, 'end': 100}, <String, Object?>{'type': 'insert', 'begin': 99, 'end': 99}]);
}

void test_02() {
  currentCase = 'IntervalTree 1 :: generated :: gen03';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 89, 'end': 96}, <String, Object?>{'type': 'insert', 'begin': 71, 'end': 74}, <String, Object?>{'type': 'delete', 'id': 1}]);
}

void test_03() {
  currentCase = 'IntervalTree 1 :: generated :: gen04';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 44, 'end': 46}, <String, Object?>{'type': 'insert', 'begin': 85, 'end': 88}, <String, Object?>{'type': 'delete', 'id': 0}]);
}

void test_04() {
  currentCase = 'IntervalTree 1 :: generated :: gen05';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 82, 'end': 90}, <String, Object?>{'type': 'insert', 'begin': 69, 'end': 73}, <String, Object?>{'type': 'delete', 'id': 0}, <String, Object?>{'type': 'delete', 'id': 1}]);
}

void test_05() {
  currentCase = 'IntervalTree 1 :: generated :: gen06';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 41, 'end': 63}, <String, Object?>{'type': 'insert', 'begin': 98, 'end': 98}, <String, Object?>{'type': 'insert', 'begin': 47, 'end': 51}, <String, Object?>{'type': 'delete', 'id': 2}]);
}

void test_06() {
  currentCase = 'IntervalTree 1 :: generated :: gen07';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 24, 'end': 26}, <String, Object?>{'type': 'insert', 'begin': 11, 'end': 28}, <String, Object?>{'type': 'insert', 'begin': 27, 'end': 30}, <String, Object?>{'type': 'insert', 'begin': 80, 'end': 85}, <String, Object?>{'type': 'delete', 'id': 1}]);
}

void test_07() {
  currentCase = 'IntervalTree 1 :: generated :: gen08';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 100, 'end': 100}, <String, Object?>{'type': 'insert', 'begin': 100, 'end': 100}]);
}

void test_08() {
  currentCase = 'IntervalTree 1 :: generated :: gen09';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 58, 'end': 65}, <String, Object?>{'type': 'insert', 'begin': 82, 'end': 96}, <String, Object?>{'type': 'insert', 'begin': 58, 'end': 65}]);
}

void test_09() {
  currentCase = 'IntervalTree 1 :: generated :: gen10';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 32, 'end': 40}, <String, Object?>{'type': 'insert', 'begin': 25, 'end': 29}, <String, Object?>{'type': 'insert', 'begin': 24, 'end': 32}]);
}

void test_10() {
  currentCase = 'IntervalTree 1 :: generated :: gen11';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 25, 'end': 70}, <String, Object?>{'type': 'insert', 'begin': 99, 'end': 100}, <String, Object?>{'type': 'insert', 'begin': 46, 'end': 51}, <String, Object?>{'type': 'insert', 'begin': 57, 'end': 57}, <String, Object?>{'type': 'delete', 'id': 2}]);
}

void test_11() {
  currentCase = 'IntervalTree 1 :: generated :: gen12';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 20, 'end': 26}, <String, Object?>{'type': 'insert', 'begin': 10, 'end': 18}, <String, Object?>{'type': 'insert', 'begin': 99, 'end': 99}, <String, Object?>{'type': 'insert', 'begin': 37, 'end': 59}, <String, Object?>{'type': 'delete', 'id': 2}]);
}

void test_12() {
  currentCase = 'IntervalTree 1 :: generated :: gen13';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 3, 'end': 91}, <String, Object?>{'type': 'insert', 'begin': 57, 'end': 57}, <String, Object?>{'type': 'insert', 'begin': 35, 'end': 44}, <String, Object?>{'type': 'insert', 'begin': 72, 'end': 81}, <String, Object?>{'type': 'delete', 'id': 2}]);
}

void test_13() {
  currentCase = 'IntervalTree 1 :: generated :: gen14';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 58, 'end': 61}, <String, Object?>{'type': 'insert', 'begin': 34, 'end': 35}, <String, Object?>{'type': 'insert', 'begin': 56, 'end': 62}, <String, Object?>{'type': 'insert', 'begin': 69, 'end': 78}, <String, Object?>{'type': 'delete', 'id': 0}]);
}

void test_14() {
  currentCase = 'IntervalTree 1 :: generated :: gen15';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 63, 'end': 69}, <String, Object?>{'type': 'insert', 'begin': 17, 'end': 24}, <String, Object?>{'type': 'insert', 'begin': 3, 'end': 13}, <String, Object?>{'type': 'insert', 'begin': 84, 'end': 94}, <String, Object?>{'type': 'insert', 'begin': 18, 'end': 23}, <String, Object?>{'type': 'insert', 'begin': 96, 'end': 98}, <String, Object?>{'type': 'delete', 'id': 1}]);
}

void test_15() {
  currentCase = 'IntervalTree 1 :: generated :: gen16';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 27, 'end': 27}, <String, Object?>{'type': 'insert', 'begin': 42, 'end': 87}, <String, Object?>{'type': 'insert', 'begin': 42, 'end': 49}, <String, Object?>{'type': 'insert', 'begin': 69, 'end': 71}, <String, Object?>{'type': 'insert', 'begin': 20, 'end': 27}, <String, Object?>{'type': 'insert', 'begin': 8, 'end': 9}, <String, Object?>{'type': 'insert', 'begin': 42, 'end': 49}, <String, Object?>{'type': 'delete', 'id': 1}]);
}

void test_16() {
  currentCase = 'IntervalTree 1 :: generated :: gen17';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 21, 'end': 23}, <String, Object?>{'type': 'insert', 'begin': 83, 'end': 87}, <String, Object?>{'type': 'insert', 'begin': 56, 'end': 58}, <String, Object?>{'type': 'insert', 'begin': 1, 'end': 55}, <String, Object?>{'type': 'insert', 'begin': 56, 'end': 59}, <String, Object?>{'type': 'insert', 'begin': 58, 'end': 60}, <String, Object?>{'type': 'insert', 'begin': 56, 'end': 65}, <String, Object?>{'type': 'delete', 'id': 1}, <String, Object?>{'type': 'delete', 'id': 0}, <String, Object?>{'type': 'delete', 'id': 6}]);
}

void test_17() {
  currentCase = 'IntervalTree 1 :: generated :: gen18';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 25, 'end': 25}, <String, Object?>{'type': 'insert', 'begin': 67, 'end': 79}, <String, Object?>{'type': 'delete', 'id': 0}, <String, Object?>{'type': 'search', 'begin': 65, 'end': 75}]);
}

void test_18() {
  currentCase = 'IntervalTree 1 :: generated :: force delta overflow';
  _testIntervalTree(<Object?>[<String, Object?>{'type': 'insert', 'begin': 686081138593427, 'end': 733009856502260}, <String, Object?>{'type': 'insert', 'begin': 591031326181669, 'end': 591031326181672}, <String, Object?>{'type': 'insert', 'begin': 940037682731896, 'end': 940037682731903}, <String, Object?>{'type': 'insert', 'begin': 598413641151120, 'end': 598413641151128}, <String, Object?>{'type': 'insert', 'begin': 800564156553344, 'end': 800564156553351}, <String, Object?>{'type': 'insert', 'begin': 894198957565481, 'end': 894198957565491}]);
}

void test_19() {
  currentCase = 'IntervalTree 1 :: searching :: cormen 1->2';
  _assertIntervalSearch(1, 2, <Object?>[<Object?>[0, 3]]);
}

void test_20() {
  currentCase = 'IntervalTree 1 :: searching :: cormen 4->8';
  _assertIntervalSearch(4, 8, <Object?>[<Object?>[5, 8], <Object?>[6, 10], <Object?>[8, 9]]);
}

void test_21() {
  currentCase = 'IntervalTree 1 :: searching :: cormen 10->15';
  _assertIntervalSearch(10, 15, <Object?>[<Object?>[6, 10], <Object?>[15, 23]]);
}

void test_22() {
  currentCase = 'IntervalTree 1 :: searching :: cormen 21->25';
  _assertIntervalSearch(21, 25, <Object?>[<Object?>[15, 23], <Object?>[16, 21], <Object?>[25, 30]]);
}

void test_23() {
  currentCase = 'IntervalTree 1 :: searching :: cormen 24->24';
  _assertIntervalSearch(24, 24, <Object?>[]);
}

void test_24() {
  currentCase = 'IntervalTree 2 :: nodeAcceptEdit';
  _assertNodeAcceptEdit('A.000', 0, 0, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 0);
  _assertNodeAcceptEdit('A.001', 0, 0, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 0);
  _assertNodeAcceptEdit('A.002', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 0, false, 0, 0);
  _assertNodeAcceptEdit('A.003', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 0, false, 0, 0);
  _assertNodeAcceptEdit('A.004', 0, 0, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 0);
  _assertNodeAcceptEdit('A.005', 0, 0, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 0);
  _assertNodeAcceptEdit('A.006', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 0, true, 0, 0);
  _assertNodeAcceptEdit('A.007', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 0, true, 0, 0);
  _assertNodeAcceptEdit('A.008', 0, 0, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 1, false, 0, 1);
  _assertNodeAcceptEdit('A.009', 0, 0, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 1, false, 1, 1);
  _assertNodeAcceptEdit('A.010', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 1, false, 0, 0);
  _assertNodeAcceptEdit('A.011', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 1, false, 1, 1);
  _assertNodeAcceptEdit('A.012', 0, 0, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 1);
  _assertNodeAcceptEdit('A.013', 0, 0, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 1);
  _assertNodeAcceptEdit('A.014', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 1, true, 1, 1);
  _assertNodeAcceptEdit('A.015', 0, 0, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 1, true, 1, 1);
  _assertNodeAcceptEdit('B.000', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 5);
  _assertNodeAcceptEdit('B.001', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 0, false, 0, 5);
  _assertNodeAcceptEdit('B.002', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 0, false, 0, 5);
  _assertNodeAcceptEdit('B.003', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 0, false, 0, 5);
  _assertNodeAcceptEdit('B.004', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 5);
  _assertNodeAcceptEdit('B.005', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 0, true, 0, 5);
  _assertNodeAcceptEdit('B.006', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 0, true, 0, 5);
  _assertNodeAcceptEdit('B.007', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 0, true, 0, 5);
  _assertNodeAcceptEdit('B.008', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.009', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 1, false, 1, 6);
  _assertNodeAcceptEdit('B.010', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.011', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 1, false, 1, 6);
  _assertNodeAcceptEdit('B.012', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 6);
  _assertNodeAcceptEdit('B.013', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 0, 0, 1, true, 1, 6);
  _assertNodeAcceptEdit('B.014', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 0, 0, 1, true, 1, 6);
  _assertNodeAcceptEdit('B.015', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 0, 0, 1, true, 1, 6);
  _assertNodeAcceptEdit('B.016', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 2, 2, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.017', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 2, 2, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.018', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 2, 2, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.019', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 2, 2, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.020', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 2, 2, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.021', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 2, 2, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.022', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 2, 2, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.023', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 2, 2, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.024', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 5, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.025', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 5, 1, false, 0, 5);
  _assertNodeAcceptEdit('B.026', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 5, 1, false, 0, 5);
  _assertNodeAcceptEdit('B.027', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 5, 1, false, 0, 6);
  _assertNodeAcceptEdit('B.028', 0, 5, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 5, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.029', 0, 5, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 5, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.030', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 5, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.031', 0, 5, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 5, 1, true, 0, 6);
  _assertNodeAcceptEdit('B.032', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 5, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.033', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 5, 2, false, 6, 11);
  _assertNodeAcceptEdit('B.034', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 5, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.035', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 5, 2, false, 6, 11);
  _assertNodeAcceptEdit('B.036', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 5, 2, true, 6, 11);
  _assertNodeAcceptEdit('B.037', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 5, 2, true, 6, 11);
  _assertNodeAcceptEdit('B.038', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 5, 2, true, 6, 11);
  _assertNodeAcceptEdit('B.039', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 5, 2, true, 6, 11);
  _assertNodeAcceptEdit('B.040', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 3, 5, 1, false, 4, 9);
  _assertNodeAcceptEdit('B.041', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 3, 5, 1, false, 4, 9);
  _assertNodeAcceptEdit('B.042', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 3, 5, 1, false, 4, 9);
  _assertNodeAcceptEdit('B.043', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 3, 5, 1, false, 4, 9);
  _assertNodeAcceptEdit('B.044', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 3, 5, 1, true, 4, 9);
  _assertNodeAcceptEdit('B.045', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 3, 5, 1, true, 4, 9);
  _assertNodeAcceptEdit('B.046', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 3, 5, 1, true, 4, 9);
  _assertNodeAcceptEdit('B.047', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 3, 5, 1, true, 4, 9);
  _assertNodeAcceptEdit('B.048', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 3, false, 5, 11);
  _assertNodeAcceptEdit('B.049', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 3, false, 5, 11);
  _assertNodeAcceptEdit('B.050', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 3, false, 5, 11);
  _assertNodeAcceptEdit('B.051', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 3, false, 5, 11);
  _assertNodeAcceptEdit('B.052', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 3, true, 7, 11);
  _assertNodeAcceptEdit('B.053', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 3, true, 7, 11);
  _assertNodeAcceptEdit('B.054', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 3, true, 7, 11);
  _assertNodeAcceptEdit('B.055', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 3, true, 7, 11);
  _assertNodeAcceptEdit('B.056', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.057', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.058', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.059', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.060', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.061', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.062', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.063', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.064', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 6, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.065', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 6, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.066', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 6, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.067', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 6, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.068', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 6, 2, true, 7, 11);
  _assertNodeAcceptEdit('B.069', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 6, 2, true, 7, 11);
  _assertNodeAcceptEdit('B.070', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 6, 2, true, 7, 11);
  _assertNodeAcceptEdit('B.071', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 6, 2, true, 7, 11);
  _assertNodeAcceptEdit('B.072', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 7, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.073', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 7, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.074', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 7, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.075', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 7, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.076', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 7, 1, true, 6, 9);
  _assertNodeAcceptEdit('B.077', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 7, 1, true, 6, 9);
  _assertNodeAcceptEdit('B.078', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 7, 1, true, 6, 9);
  _assertNodeAcceptEdit('B.079', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 7, 1, true, 6, 9);
  _assertNodeAcceptEdit('B.080', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 10, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.081', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 10, 2, false, 5, 10);
  _assertNodeAcceptEdit('B.082', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 10, 2, false, 5, 10);
  _assertNodeAcceptEdit('B.083', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 10, 2, false, 5, 11);
  _assertNodeAcceptEdit('B.084', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 10, 2, true, 5, 11);
  _assertNodeAcceptEdit('B.085', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 10, 2, true, 5, 11);
  _assertNodeAcceptEdit('B.086', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 10, 2, true, 5, 11);
  _assertNodeAcceptEdit('B.087', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 10, 2, true, 5, 11);
  _assertNodeAcceptEdit('B.088', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 8, 10, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.089', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 8, 10, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.090', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 8, 10, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.091', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 8, 10, 1, false, 5, 9);
  _assertNodeAcceptEdit('B.092', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 8, 10, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.093', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 8, 10, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.094', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 8, 10, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.095', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 8, 10, 1, true, 5, 9);
  _assertNodeAcceptEdit('B.096', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.097', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.098', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.099', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.100', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 3, true, 5, 12);
  _assertNodeAcceptEdit('B.101', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 3, true, 5, 12);
  _assertNodeAcceptEdit('B.102', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 3, true, 5, 12);
  _assertNodeAcceptEdit('B.103', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 3, true, 5, 12);
  _assertNodeAcceptEdit('B.104', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.105', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.106', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.107', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.108', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 1, true, 5, 10);
  _assertNodeAcceptEdit('B.109', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 1, true, 5, 10);
  _assertNodeAcceptEdit('B.110', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 1, true, 5, 10);
  _assertNodeAcceptEdit('B.111', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 1, true, 5, 10);
  _assertNodeAcceptEdit('B.112', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.113', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.114', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.115', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 11, 3, false, 5, 10);
  _assertNodeAcceptEdit('B.116', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 11, 3, true, 5, 13);
  _assertNodeAcceptEdit('B.117', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 11, 3, true, 5, 13);
  _assertNodeAcceptEdit('B.118', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 11, 3, true, 5, 13);
  _assertNodeAcceptEdit('B.119', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 11, 3, true, 5, 13);
  _assertNodeAcceptEdit('B.120', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 12, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.121', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 12, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.122', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 12, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.123', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 12, 1, false, 5, 10);
  _assertNodeAcceptEdit('B.124', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 12, 1, true, 5, 11);
  _assertNodeAcceptEdit('B.125', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 12, 1, true, 5, 11);
  _assertNodeAcceptEdit('B.126', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 12, 1, true, 5, 11);
  _assertNodeAcceptEdit('B.127', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 12, 1, true, 5, 11);
  _assertNodeAcceptEdit('B.128', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 5, 0, false, 4, 9);
  _assertNodeAcceptEdit('B.129', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 5, 0, false, 4, 9);
  _assertNodeAcceptEdit('B.130', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 5, 0, false, 4, 9);
  _assertNodeAcceptEdit('B.131', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 5, 0, false, 4, 9);
  _assertNodeAcceptEdit('B.132', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 5, 0, true, 4, 9);
  _assertNodeAcceptEdit('B.133', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 5, 0, true, 4, 9);
  _assertNodeAcceptEdit('B.134', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 5, 0, true, 4, 9);
  _assertNodeAcceptEdit('B.135', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 5, 0, true, 4, 9);
  _assertNodeAcceptEdit('B.136', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 0, false, 4, 8);
  _assertNodeAcceptEdit('B.137', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 0, false, 4, 8);
  _assertNodeAcceptEdit('B.138', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 0, false, 4, 8);
  _assertNodeAcceptEdit('B.139', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 0, false, 4, 8);
  _assertNodeAcceptEdit('B.140', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 4, 6, 0, true, 4, 8);
  _assertNodeAcceptEdit('B.141', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 4, 6, 0, true, 4, 8);
  _assertNodeAcceptEdit('B.142', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 4, 6, 0, true, 4, 8);
  _assertNodeAcceptEdit('B.143', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 4, 6, 0, true, 4, 8);
  _assertNodeAcceptEdit('B.144', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 6, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.145', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 6, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.146', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 6, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.147', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 6, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.148', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 6, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.149', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 6, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.150', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 6, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.151', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 6, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.152', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 10, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.153', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 10, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.154', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 10, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.155', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 10, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.156', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 10, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.157', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 10, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.158', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 10, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.159', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 10, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.160', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.161', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.162', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.163', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 0, false, 5, 9);
  _assertNodeAcceptEdit('B.164', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 9, 11, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.165', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 9, 11, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.166', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 9, 11, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.167', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 9, 11, 0, true, 5, 9);
  _assertNodeAcceptEdit('B.168', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 11, 0, false, 5, 10);
  _assertNodeAcceptEdit('B.169', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 11, 0, false, 5, 10);
  _assertNodeAcceptEdit('B.170', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 11, 0, false, 5, 10);
  _assertNodeAcceptEdit('B.171', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 11, 0, false, 5, 10);
  _assertNodeAcceptEdit('B.172', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 10, 11, 0, true, 5, 10);
  _assertNodeAcceptEdit('B.173', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 10, 11, 0, true, 5, 10);
  _assertNodeAcceptEdit('B.174', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 10, 11, 0, true, 5, 10);
  _assertNodeAcceptEdit('B.175', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 10, 11, 0, true, 5, 10);
  _assertNodeAcceptEdit('B.176', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 10, 3, false, 5, 8);
  _assertNodeAcceptEdit('B.177', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 10, 3, false, 5, 8);
  _assertNodeAcceptEdit('B.178', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 10, 3, false, 5, 8);
  _assertNodeAcceptEdit('B.179', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 10, 3, false, 5, 8);
  _assertNodeAcceptEdit('B.180', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 10, 3, true, 8, 8);
  _assertNodeAcceptEdit('B.181', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 10, 3, true, 8, 8);
  _assertNodeAcceptEdit('B.182', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 10, 3, true, 8, 8);
  _assertNodeAcceptEdit('B.183', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 10, 3, true, 8, 8);
  _assertNodeAcceptEdit('B.184', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 10, 7, false, 5, 12);
  _assertNodeAcceptEdit('B.185', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 10, 7, false, 5, 10);
  _assertNodeAcceptEdit('B.186', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 10, 7, false, 5, 10);
  _assertNodeAcceptEdit('B.187', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 10, 7, false, 5, 12);
  _assertNodeAcceptEdit('B.188', 5, 10, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges, 5, 10, 7, true, 12, 12);
  _assertNodeAcceptEdit('B.189', 5, 10, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, 5, 10, 7, true, 12, 12);
  _assertNodeAcceptEdit('B.190', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingBefore, 5, 10, 7, true, 12, 12);
  _assertNodeAcceptEdit('B.191', 5, 10, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter, 5, 10, 7, true, 12, 12);
}

void runAll() {
  test_00();
  test_01();
  test_02();
  test_03();
  test_04();
  test_05();
  test_06();
  test_07();
  test_08();
  test_09();
  test_10();
  test_11();
  test_12();
  test_13();
  test_14();
  test_15();
  test_16();
  test_17();
  test_18();
  test_19();
  test_20();
  test_21();
  test_22();
  test_23();
  test_24();
}
