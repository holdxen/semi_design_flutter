// Port of vscode-textbuffer `src/vs/editor/common/model/pieceTreeTextBuffer/rbTreeBase.ts`.
//
// 1:1 port of the red-black tree the piece tree is built on. Every rotation,
// metadata update and delete fixup is the same algorithm, in the same order, with
// the same naming.
//
// Dart differences:
//  * TS initialises `parent/left/right` to the node itself and compares against
//    the module-level `SENTINEL`. Dart cannot have a `null!` node, so the fields
//    are `late` and every node starts pointing at [sentinel]; comparisons use
//    `identical(node, sentinel)` exactly where TS writes `node === SENTINEL`.
//  * `NodeColor` is a `const enum` in TS → `abstract final class` of ints here.
//  * `detach()` sets the links to `null` in TS; the Dart port points them back at
//    [sentinel] so the `late` fields stay non-null (a detached node is never
//    traversed again, so either choice is equivalent in behaviour).

import 'piece_tree_base.dart';
import 'piece_tree_types.dart';

/// 1:1: `export const enum NodeColor`.
abstract final class NodeColor {
  static const int black = 0;
  static const int red = 1;
}

/// 1:1: `export class TreeNode`.
class TreeNode {
  /// 1:1: the TS constructor sets `parent/left/right = this`. The port leaves
  /// them null until the node is linked, because referencing [sentinel] here
  /// would recurse while the sentinel itself is being constructed (Dart
  /// initialises top-level finals lazily on first read).
  TreeNode(this.piece, this.color)
      : size_left = 0,
        lf_left = 0;

  TreeNode? _parent;
  TreeNode? _left;
  TreeNode? _right;

  TreeNode get parent => _parent!;
  set parent(TreeNode value) => _parent = value;

  TreeNode get left => _left!;
  set left(TreeNode value) => _left = value;

  TreeNode get right => _right!;
  set right(TreeNode value) => _right = value;

  /// Whether this node has been linked yet.
  bool get isLinked => _parent != null;

  int color;

  // Piece
  Piece piece;

  /// Size of the left subtree (not in-order).
  int size_left;

  /// Line-feed count in the left subtree (not in-order).
  int lf_left;

  /// 1:1: `next()` — the in-order successor.
  TreeNode next() {
    if (!identical(right, sentinel)) {
      return leftest(right);
    }

    TreeNode node = this;
    while (!identical(node.parent, sentinel)) {
      if (identical(node.parent.left, node)) break;
      node = node.parent;
    }

    if (identical(node.parent, sentinel)) return sentinel;
    return node.parent;
  }

  /// 1:1: `prev()` — the in-order predecessor.
  TreeNode prev() {
    if (!identical(left, sentinel)) {
      return rightmost(left);
    }

    TreeNode node = this;
    while (!identical(node.parent, sentinel)) {
      if (identical(node.parent.right, node)) break;
      node = node.parent;
    }

    if (identical(node.parent, sentinel)) return sentinel;
    return node.parent;
  }

  /// 1:1: `detach()`.
  void detach() {
    parent = sentinel;
    left = sentinel;
    right = sentinel;
  }
}

/// 1:1: `export const SENTINEL`.
///
/// TS creates it with `new TreeNode(null!, Black)` and then points its three
/// links at itself. Dart cannot pass a null piece, so the node is built with an
/// empty [Piece] and its links are repaired once it exists.
final TreeNode sentinel = _createSentinel();

TreeNode _createSentinel() {
  final TreeNode node = TreeNode(Piece.empty(), NodeColor.black);
  node
    .._parent = node
    .._left = node
    .._right = node;
  return node;
}

/// 1:1: `export function leftest(node)`.
TreeNode leftest(TreeNode node) {
  while (!identical(node.left, sentinel)) {
    node = node.left;
  }
  return node;
}

/// 1:1: `export function righttest(node)` (sic — the TS name has the typo).
TreeNode rightmost(TreeNode node) {
  while (!identical(node.right, sentinel)) {
    node = node.right;
  }
  return node;
}

int calculateSize(TreeNode node) {
  if (identical(node, sentinel)) return 0;
  return node.size_left + node.piece.length + calculateSize(node.right);
}

int calculateLF(TreeNode node) {
  if (identical(node, sentinel)) return 0;
  return node.lf_left + node.piece.lineFeedCnt + calculateLF(node.right);
}

void resetSentinel() {
  sentinel.parent = sentinel;
}

/// 1:1: `export function leftRotate(tree, x)`.
void leftRotate(PieceTreeBase tree, TreeNode x) {
  final TreeNode y = x.right;

  // fix size_left
  y.size_left += x.size_left + x.piece.length;
  y.lf_left += x.lf_left + x.piece.lineFeedCnt;
  x.right = y.left;

  if (!identical(y.left, sentinel)) {
    y.left.parent = x;
  }
  y.parent = x.parent;
  if (identical(x.parent, sentinel)) {
    tree.root = y;
  } else if (identical(x.parent.left, x)) {
    x.parent.left = y;
  } else {
    x.parent.right = y;
  }
  y.left = x;
  x.parent = y;
}

/// 1:1: `export function rightRotate(tree, y)`.
void rightRotate(PieceTreeBase tree, TreeNode y) {
  final TreeNode x = y.left;
  y.left = x.right;
  if (!identical(x.right, sentinel)) {
    x.right.parent = y;
  }
  x.parent = y.parent;

  // fix size_left
  y.size_left -= x.size_left + x.piece.length;
  y.lf_left -= x.lf_left + x.piece.lineFeedCnt;

  if (identical(y.parent, sentinel)) {
    tree.root = x;
  } else if (identical(y, y.parent.right)) {
    y.parent.right = x;
  } else {
    y.parent.left = x;
  }

  x.right = y;
  y.parent = x;
}

/// 1:1: `export function rbDelete(tree, z)`.
void rbDelete(PieceTreeBase tree, TreeNode z) {
  TreeNode x;
  TreeNode y;

  if (identical(z.left, sentinel)) {
    y = z;
    x = y.right;
  } else if (identical(z.right, sentinel)) {
    y = z;
    x = y.left;
  } else {
    y = leftest(z.right);
    x = y.right;
  }

  if (identical(y, tree.root)) {
    tree.root = x;

    // if x is null, we are removing the only node
    x.color = NodeColor.black;
    z.detach();
    resetSentinel();
    tree.root.parent = sentinel;

    return;
  }

  final bool yWasRed = (y.color == NodeColor.red);

  if (identical(y, y.parent.left)) {
    y.parent.left = x;
  } else {
    y.parent.right = x;
  }

  if (identical(y, z)) {
    x.parent = y.parent;
    recomputeTreeMetadata(tree, x);
  } else {
    if (identical(y.parent, z)) {
      x.parent = y;
    } else {
      x.parent = y.parent;
    }

    // as we make changes to x's hierarchy, update size_left of subtree first
    recomputeTreeMetadata(tree, x);

    y.left = z.left;
    y.right = z.right;
    y.parent = z.parent;
    y.color = z.color;

    if (identical(z, tree.root)) {
      tree.root = y;
    } else {
      if (identical(z, z.parent.left)) {
        z.parent.left = y;
      } else {
        z.parent.right = y;
      }
    }

    if (!identical(y.left, sentinel)) {
      y.left.parent = y;
    }
    if (!identical(y.right, sentinel)) {
      y.right.parent = y;
    }
    // update metadata
    // we replace z with y, so in this sub tree, the length change is z.item.length
    y.size_left = z.size_left;
    y.lf_left = z.lf_left;
    recomputeTreeMetadata(tree, y);
  }

  z.detach();

  if (identical(x.parent.left, x)) {
    final int newSizeLeft = calculateSize(x);
    final int newLFLeft = calculateLF(x);
    if (newSizeLeft != x.parent.size_left || newLFLeft != x.parent.lf_left) {
      final int delta = newSizeLeft - x.parent.size_left;
      final int lfDelta = newLFLeft - x.parent.lf_left;
      x.parent.size_left = newSizeLeft;
      x.parent.lf_left = newLFLeft;
      updateTreeMetadata(tree, x.parent, delta, lfDelta);
    }
  }

  recomputeTreeMetadata(tree, x.parent);

  if (yWasRed) {
    resetSentinel();
    return;
  }

  // RB-DELETE-FIXUP
  TreeNode w;
  while (!identical(x, tree.root) && x.color == NodeColor.black) {
    if (identical(x, x.parent.left)) {
      w = x.parent.right;

      if (w.color == NodeColor.red) {
        w.color = NodeColor.black;
        x.parent.color = NodeColor.red;
        leftRotate(tree, x.parent);
        w = x.parent.right;
      }

      if (w.left.color == NodeColor.black &&
          w.right.color == NodeColor.black) {
        w.color = NodeColor.red;
        x = x.parent;
      } else {
        if (w.right.color == NodeColor.black) {
          w.left.color = NodeColor.black;
          w.color = NodeColor.red;
          rightRotate(tree, w);
          w = x.parent.right;
        }

        w.color = x.parent.color;
        x.parent.color = NodeColor.black;
        w.right.color = NodeColor.black;
        leftRotate(tree, x.parent);
        x = tree.root;
      }
    } else {
      w = x.parent.left;

      if (w.color == NodeColor.red) {
        w.color = NodeColor.black;
        x.parent.color = NodeColor.red;
        rightRotate(tree, x.parent);
        w = x.parent.left;
      }

      if (w.left.color == NodeColor.black &&
          w.right.color == NodeColor.black) {
        w.color = NodeColor.red;
        x = x.parent;
      } else {
        if (w.left.color == NodeColor.black) {
          w.right.color = NodeColor.black;
          w.color = NodeColor.red;
          leftRotate(tree, w);
          w = x.parent.left;
        }

        w.color = x.parent.color;
        x.parent.color = NodeColor.black;
        w.left.color = NodeColor.black;
        rightRotate(tree, x.parent);
        x = tree.root;
      }
    }
  }
  x.color = NodeColor.black;
  resetSentinel();
}

/// 1:1: `export function fixInsert(tree, x)`.
void fixInsert(PieceTreeBase tree, TreeNode x) {
  recomputeTreeMetadata(tree, x);

  while (!identical(x, tree.root) && x.parent.color == NodeColor.red) {
    if (identical(x.parent, x.parent.parent.left)) {
      final TreeNode y = x.parent.parent.right;

      if (y.color == NodeColor.red) {
        x.parent.color = NodeColor.black;
        y.color = NodeColor.black;
        x.parent.parent.color = NodeColor.red;
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.right)) {
          x = x.parent;
          leftRotate(tree, x);
        }

        x.parent.color = NodeColor.black;
        x.parent.parent.color = NodeColor.red;
        rightRotate(tree, x.parent.parent);
      }
    } else {
      final TreeNode y = x.parent.parent.left;

      if (y.color == NodeColor.red) {
        x.parent.color = NodeColor.black;
        y.color = NodeColor.black;
        x.parent.parent.color = NodeColor.red;
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.left)) {
          x = x.parent;
          rightRotate(tree, x);
        }
        x.parent.color = NodeColor.black;
        x.parent.parent.color = NodeColor.red;
        leftRotate(tree, x.parent.parent);
      }
    }
  }

  tree.root.color = NodeColor.black;
}

/// 1:1: `export function updateTreeMetadata(tree, x, delta, lineFeedCntDelta)`.
void updateTreeMetadata(
    PieceTreeBase tree, TreeNode x, int delta, int lineFeedCntDelta) {
  // node length change or line feed count change
  while (!identical(x, tree.root) && !identical(x, sentinel)) {
    if (identical(x.parent.left, x)) {
      x.parent.size_left += delta;
      x.parent.lf_left += lineFeedCntDelta;
    }

    x = x.parent;
  }
}

/// 1:1: `export function recomputeTreeMetadata(tree, x)`.
void recomputeTreeMetadata(PieceTreeBase tree, TreeNode x) {
  int delta = 0;
  int lfDelta = 0;
  if (identical(x, tree.root)) {
    return;
  }

  // go upwards till the node whose left subtree is changed.
  while (!identical(x, tree.root) && identical(x, x.parent.right)) {
    x = x.parent;
  }

  if (identical(x, tree.root)) {
    // well, it means we add a node to the end (inorder)
    return;
  }

  // x is the node whose right subtree is changed.
  x = x.parent;

  delta = calculateSize(x.left) - x.size_left;
  lfDelta = calculateLF(x.left) - x.lf_left;
  x.size_left += delta;
  x.lf_left += lfDelta;

  // go upwards till root. O(logN)
  while (!identical(x, tree.root) && (delta != 0 || lfDelta != 0)) {
    if (identical(x.parent.left, x)) {
      x.parent.size_left += delta;
      x.parent.lf_left += lfDelta;
    }

    x = x.parent;
  }
}
