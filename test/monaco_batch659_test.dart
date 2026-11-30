// 1:1 replay of intervalTree.ts: insertion, interval search, acceptReplace
// stickiness moves, filters, resolveNode, post-order walks, metadata bits.
// Truth: tool/ts2dart/_batch659_truth.cjs -> batch659_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show TrackedRangeStickiness;
import 'package:semi_design_flutter/src/monaco/editor/common/model/interval_tree.dart'
    show
        ClassName,
        DETACHED,
        getNodeColor,
        intervalCompare,
        IntervalNode,
        IntervalTree,
        ModelDecorationOptions,
        NodeColor,
        SENTINEL;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch659_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Opts implements ModelDecorationOptions {
  _Opts({
    this.className,
    this.glyphMarginClassName,
    this.stickiness = TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    this.collapseOnReplaceEdit = false,
    this.affectsFont,
  });
  @override
  final String? className;
  @override
  final String? glyphMarginClassName;
  @override
  final int stickiness;
  @override
  final bool collapseOnReplaceEdit;
  @override
  final bool? affectsFont;
}

class _TreeNodes {
  _TreeNodes(this.tree, this.nodes);
  final IntervalTree tree;
  final List<IntervalNode> nodes;
}

_TreeNodes _mkTree(List<List<Object>> ranges) {
  final IntervalTree tree = IntervalTree();
  final List<IntervalNode> nodes = <IntervalNode>[];
  for (final List<Object> r in ranges) {
    final IntervalNode n =
        IntervalNode(r[2] as String, r[0] as int, r[1] as int);
    n.setOptions(_Opts());
    tree.insert(n);
    nodes.add(n);
  }
  return _TreeNodes(tree, nodes);
}

String _dump(IntervalTree tree, List<IntervalNode> nodes) {
  return jsonEncode(nodes.map((IntervalNode n) {
    tree.resolveNode(n, 1);
    return <Object?>[n.cachedAbsoluteStart, n.cachedAbsoluteEnd, n.id];
  }).toList());
}

void main() {
  group('intervalTree.ts (1:1 truth replay)', () {
    test('insert + intervalSearch overlap / touch', () {
      final _TreeNodes t1 =
          _mkTree(<List<Object>>[[0, 5, 'a'], [10, 15, 'b'], [20, 25, 'c'], [30, 40, 'd']]);
      expect(jsonEncode(t1.tree
              .intervalSearch(4, 12, 0, false, false, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['search:overlap']);
      expect(jsonEncode(t1.tree
              .intervalSearch(6, 9, 0, false, false, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['search:none']);
      expect(jsonEncode(t1.tree
              .intervalSearch(15, 16, 0, false, false, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['search:touchStart']);
      expect(jsonEncode(
          t1.tree.getAllInOrder().map((IntervalNode n) => n.id).toList()),
          _t['search:all']);
    });

    test('search filters (owner/validation/font/margin) + collect by owner',
        () {
      final IntervalTree t2 = IntervalTree();
      void mk2(String id, int start, int end, _Opts opts, int ownerId) {
        final IntervalNode n = IntervalNode(id, start, end);
        n.setOptions(opts);
        n.ownerId = ownerId;
        t2.insert(n);
      }

      mk2('err', 0, 10,
          _Opts(className: ClassName.EditorErrorDecoration), 1);
      mk2('plain', 0, 10, _Opts(), 2);
      mk2('margin', 0, 10, _Opts(glyphMarginClassName: 'gm'), 1);
      mk2('font', 0, 10, _Opts(affectsFont: true), 3);
      expect(jsonEncode(t2
              .search(1, false, false, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['filter:owner']);
      expect(jsonEncode(t2
              .search(0, true, false, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['filter:outValidation']);
      expect(jsonEncode(t2
              .search(0, false, true, 1, false)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['filter:font']);
      expect(jsonEncode(t2
              .search(0, false, false, 1, true)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['filter:onlyMargin']);
      expect(jsonEncode(t2
              .collectNodesFromOwner(1)
              .map((IntervalNode n) => n.id)
              .toList()),
          _t['filter:collectOwner']);
    });

    test('stickiness + acceptReplace moves + collapse', () {
      final IntervalTree t3 = IntervalTree();
      final IntervalNode nNever = IntervalNode('never', 10, 20);
      nNever.setOptions(_Opts(
          stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges));
      final IntervalNode nAlways = IntervalNode('always', 30, 40);
      nAlways.setOptions(_Opts(
          stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges));
      final IntervalNode nCollapse = IntervalNode('collapse', 50, 60);
      nCollapse.setOptions(_Opts(
          stickiness: TrackedRangeStickiness.GrowsOnlyWhenTypingBefore,
          collapseOnReplaceEdit: true));
      t3.insert(nNever);
      t3.insert(nAlways);
      t3.insert(nCollapse);
      t3.acceptReplace(12, 3, 2, false);
      expect(_dump(t3, <IntervalNode>[nNever, nAlways, nCollapse]),
          _t['replace:moves']);
      t3.acceptReplace(5, 2, 5, true);
      expect(_dump(t3, <IntervalNode>[nNever, nAlways, nCollapse]),
          _t['replace:forceMove']);
      t3.acceptReplace(48, 14, 1, false);
      expect(_dump(t3, <IntervalNode>[nNever, nAlways, nCollapse]),
          _t['replace:collapse']);
    });

    test('delete nodes + post-order walk', () {
      final _TreeNodes t4 =
          _mkTree(<List<Object>>[[0, 5, 'a'], [10, 15, 'b'], [20, 25, 'c']]);
      t4.tree.delete(t4.nodes[1]);
      expect(jsonEncode(
          t4.tree.getAllInOrder().map((IntervalNode n) => n.id).toList()),
          _t['delete:remaining']);
      expect(jsonEncode(
          t4.tree.collectNodesPostOrder().map((IntervalNode n) => n.id).toList()),
          _t['delete:postOrder']);
    });

    test('large delta normalization across 40 nodes', () {
      final IntervalTree t5 = IntervalTree();
      for (int i = 0; i < 40; i++) {
        final IntervalNode n =
            IntervalNode('n$i', i * 10, i * 10 + 5);
        n.setOptions(_Opts());
        t5.insert(n);
      }
      t5.acceptReplace(0, 0, 100000, false);
      final List<IntervalNode> all = t5.getAllInOrder();
      expect(all.length, _t['large:count']);
      t5.resolveNode(all[0], 1);
      expect(all[0].cachedAbsoluteStart, _t['large:firstStart']);
      t5.resolveNode(all[all.length - 1], 1);
      expect(all[all.length - 1].cachedAbsoluteStart, _t['large:lastStart']);
      expect(jsonEncode(
          all.map((IntervalNode n) => n.id).toList().sublist(0, 3)),
          _t['large:inOrder']);
    });

    test('intervalCompare', () {
      expect(intervalCompare(10, 20, 10, 5), _t['cmp:sameStart']);
      expect(intervalCompare(10, 20, 30, 5), _t['cmp:startDiff']);
    });

    test('setOptions metadata bits', () {
      final IntervalNode n7 = IntervalNode('m', 0, 1);
      n7.setOptions(_Opts(
        className: ClassName.EditorErrorDecoration,
        glyphMarginClassName: 'g',
        stickiness: TrackedRangeStickiness.GrowsOnlyWhenTypingAfter,
        collapseOnReplaceEdit: true,
        affectsFont: true,
      ));
      expect(n7.metadata & 4 != 0 ? 1 : 0, _t['meta:validation']);
      expect((n7.metadata & 64) != 0, _t['meta:margin']);
      expect((n7.metadata & 24) >> 3, _t['meta:stickiness']);
      expect((n7.metadata & 32) != 0, _t['meta:collapse']);
      expect((n7.metadata & 128) != 0, _t['meta:font']);
    });

    test('SENTINEL/DETACHED wiring and node color init', () {
      expect(identical(SENTINEL.parent, SENTINEL), isTrue);
      expect(getNodeColor(SENTINEL), NodeColor.Black);
      final IntervalNode z = IntervalNode('z', 0, 1);
      expect(getNodeColor(z), NodeColor.Red);
      z.detach();
      expect(identical(z.parent, DETACHED), isTrue);
    });
  });
}
