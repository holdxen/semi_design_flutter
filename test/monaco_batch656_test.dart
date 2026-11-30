// 1:1 replay of pieceTreeTextBuffer/rbTreeBase.ts red-black tree invariants.
// Truth: tool/ts2dart/_batch656_truth.cjs -> batch656_truth.json.
// `detach` is replayed with the documented Dart adaptation (SENTINEL wiring
// instead of TS `null!`), so detach:parentIsSentinel is asserted as true.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart'
    show BufferCursor, Piece, PieceTreeBase, StringBuffer;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/rb_tree_base.dart'
    show
        DETACHED,
        fixInsert,
        leftRotate,
        leftest,
        NodeColor,
        rbDelete,
        rightRotate,
        righttest,
        recomputeTreeMetadata,
        resetSentinel,
        SENTINEL,
        TreeNode,
        updateTreeMetadata;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch656_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

Piece _mkPiece(int length, int lineFeedCnt) =>
    // 1:1: a real Piece with a zero-window content of the requested shape.
    Piece(0, BufferCursor(0, 0), BufferCursor(0, 0), lineFeedCnt, length);

PieceTreeBase _mkHost() {
  // 1:1: the TS harness stub was `{ root: SENTINEL }`; an empty tree matches.
  return PieceTreeBase(<StringBuffer>[], '\n', true);
}

/// mirrors pieceTreeBase.ts's right-append insert.
void _bstAppend(PieceTreeBase tree, TreeNode node) {
  if (identical(tree.root, SENTINEL)) {
    tree.root = node;
    node.parent = SENTINEL;
    node.left = SENTINEL;
    node.right = SENTINEL;
    node.color = NodeColor.Black;
    return;
  }
  TreeNode cur = tree.root;
  while (!identical(cur.right, SENTINEL)) {
    cur = cur.right;
  }
  cur.right = node;
  node.parent = cur;
  node.left = SENTINEL;
  node.right = SENTINEL;
  node.color = NodeColor.Red;
  fixInsert(tree, node);
}

List<int> _inorder(TreeNode node, List<int> acc) {
  if (identical(node, SENTINEL)) {
    return acc;
  }
  _inorder(node.left, acc);
  acc.add(node.piece?.length ?? 0);
  _inorder(node.right, acc);
  return acc;
}

int _subtreeSize(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return 0;
  }
  return (node.piece?.length ?? 0) +
      _subtreeSize(node.left) +
      _subtreeSize(node.right);
}

int _subtreeLF(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return 0;
  }
  return (node.piece?.lineFeedCnt ?? 0) +
      _subtreeLF(node.left) +
      _subtreeLF(node.right);
}

int _height(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return 0;
  }
  return 1 +
      (_height(node.left) > _height(node.right)
          ? _height(node.left)
          : _height(node.right));
}

bool _sizeLeftOk(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return true;
  }
  return node.size_left == _subtreeSize(node.left) &&
      node.lf_left == _subtreeLF(node.left) &&
      _sizeLeftOk(node.left) &&
      _sizeLeftOk(node.right);
}

bool _noRedRed(TreeNode node, int parentColor) {
  if (identical(node, SENTINEL)) {
    return true;
  }
  if (node.color == NodeColor.Red && parentColor == NodeColor.Red) {
    return false;
  }
  return _noRedRed(node.left, node.color) &&
      _noRedRed(node.right, node.color);
}

String _snapshot(PieceTreeBase tree) {
  return jsonEncode(<Object?>[
    _inorder(tree.root, <int>[]),
    _height(tree.root),
    tree.root.color,
    _sizeLeftOk(tree.root),
    _noRedRed(tree.root, NodeColor.Black),
  ]);
}

void main() {
  group('rbTreeBase.ts (1:1 truth replay)', () {
    test('sequential append + fixInsert keeps RB invariants', () {
      final PieceTreeBase tree = _mkHost();
      final List<TreeNode> nodes = <TreeNode>[];
      for (int i = 0; i < 7; i++) {
        final TreeNode node = TreeNode(_mkPiece(10 + i, i % 3), NodeColor.Red);
        nodes.add(node);
        _bstAppend(tree, node);
        expect(_snapshot(tree), _t['insert:$i'], reason: 'insert step $i');
      }
      expect(jsonEncode(nodes.map((TreeNode n) => n.size_left).toList()),
          _t['insert:sizeLeftChain']);
      expect(jsonEncode(nodes.map((TreeNode n) => n.lf_left).toList()),
          _t['insert:lfLeftChain']);
    });

    test('next/prev chain covers the whole tree', () {
      final PieceTreeBase tree = _mkHost();
      for (int i = 0; i < 7; i++) {
        _bstAppend(tree, TreeNode(_mkPiece(10 + i, i % 3), NodeColor.Red));
      }
      final List<int> nextChain = <int>[];
      TreeNode cur = leftest(tree.root);
      while (!identical(cur, SENTINEL)) {
        nextChain.add(cur.piece!.length);
        cur = cur.next;
      }
      expect(jsonEncode(nextChain), _t['chain:next']);
      final List<int> prevChain = <int>[];
      cur = righttest(tree.root);
      while (!identical(cur, SENTINEL)) {
        prevChain.add(cur.piece!.length);
        cur = cur.prev;
      }
      expect(jsonEncode(prevChain), _t['chain:prev']);
    });

    test('rbDelete handles every position until empty', () {
      final PieceTreeBase t2 = _mkHost();
      final List<TreeNode> n2 = <TreeNode>[];
      for (int i = 0; i < 6; i++) {
        final TreeNode node = TreeNode(_mkPiece(5 + i, i), NodeColor.Red);
        n2.add(node);
        _bstAppend(t2, node);
      }
      const List<int> delOrder = <int>[1, 4, 0, 2, 3, 5];
      for (int step = 0; step < delOrder.length; step++) {
        rbDelete(t2, n2[delOrder[step]]);
        expect(_snapshot(t2), _t['delete:$step'], reason: 'delete step $step');
      }
      expect(identical(t2.root, SENTINEL), _t['delete:emptyRootIsSentinel']);
    });

    test('manual rotations propagate size_left/lf_left', () {
      final PieceTreeBase t3 = _mkHost();
      final TreeNode a = TreeNode(_mkPiece(10, 1), NodeColor.Black);
      final TreeNode b = TreeNode(_mkPiece(20, 2), NodeColor.Black);
      final TreeNode c = TreeNode(_mkPiece(30, 3), NodeColor.Black);
      t3.root = a;
      a.parent = SENTINEL;
      a.left = SENTINEL;
      a.left.parent = a;
      a.right = b;
      b.parent = a;
      b.left = SENTINEL;
      b.left.parent = b;
      b.right = c;
      c.parent = b;
      c.left = SENTINEL;
      c.left.parent = c;
      c.right = SENTINEL;
      c.right.parent = c;
      a.size_left = 0;
      a.lf_left = 0;
      b.size_left = 0;
      b.lf_left = 0;
      leftRotate(t3, a);
      expect(jsonEncode(<Object?>[
        identical(t3.root, b), a.size_left, a.lf_left, b.size_left, b.lf_left,
        _inorder(t3.root, <int>[]),
      ]), _t['rotate:leftAfter']);
      rightRotate(t3, b);
      expect(jsonEncode(<Object?>[
        identical(t3.root, a), a.size_left, a.lf_left, b.size_left, b.lf_left,
        _inorder(t3.root, <int>[]),
      ]), _t['rotate:rightAfter']);
    });

    test('updateTreeMetadata propagates delta to left ancestors', () {
      final PieceTreeBase t5 = _mkHost();
      final List<TreeNode> n5 = <TreeNode>[];
      for (int i = 0; i < 5; i++) {
        final TreeNode node = TreeNode(_mkPiece(10, 1), NodeColor.Red);
        n5.add(node);
        _bstAppend(t5, node);
      }
      updateTreeMetadata(t5, n5[4], 7, 2);
      expect(jsonEncode(n5.map((TreeNode n) => n.size_left).toList()),
          _t['updateMeta:sizes']);
      expect(jsonEncode(n5.map((TreeNode n) => n.lf_left).toList()),
          _t['updateMeta:lfs']);
      expect(_sizeLeftOk(t5.root), _t['updateMeta:invariant']);
    });

    test('recomputeTreeMetadata restores corrupted ancestor metadata', () {
      final PieceTreeBase t6 = _mkHost();
      final List<TreeNode> n6 = <TreeNode>[];
      for (int i = 0; i < 7; i++) {
        final TreeNode node = TreeNode(_mkPiece(10, 1), NodeColor.Red);
        n6.add(node);
        _bstAppend(t6, node);
      }
      final TreeNode leftmost = leftest(t6.root);
      final int rootBefore = t6.root.size_left;
      t6.root.size_left = 12345; // corrupt
      recomputeTreeMetadata(t6, leftmost);
      expect(t6.root.size_left == rootBefore, _t['recompute:restored']);
      expect(_sizeLeftOk(t6.root), _t['recompute:invariant']);
    });

    test('detach wires the DETACHED marker (TS null! adaptation)', () {
      final TreeNode z = TreeNode(_mkPiece(1, 0), NodeColor.Red);
      z.detach();
      resetSentinel();
      // 1:1: TS sets `null!`; Dart wires a dedicated DETACHED sentinel so
      // sibling files can distinguish a detached node from a root.
      expect(identical(z.parent, DETACHED) &&
          identical(z.left, DETACHED) &&
          identical(z.right, DETACHED), isTrue);
    });
  });
}
