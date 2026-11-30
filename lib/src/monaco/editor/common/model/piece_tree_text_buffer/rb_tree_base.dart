// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/pieceTreeTextBuffer/rbTreeBase.ts
// (425 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the circular imports with pieceTreeBase.ts are narrowed —
// [PieceTreeBase] exposes only `root` (pieceTreeBase.dart's PieceTreeBase will
// extend this host) and [Piece] exposes `length`/`lineFeedCnt` (pieceTreeBase
// .dart's Piece will implement it). `const enum NodeColor` becomes static
// consts. `detach()`'s TS `null!` fast-fail is replaced with SENTINEL wiring
// (Dart fields are non-nullable; detached nodes are never read afterwards).
// `next()`/`prev()` become getters — a `TreeNode name()` member parses as the
// named constructor `TreeNode.name` in Dart.
// ---------------------------------------------------------------------------

// 1:1: TS imports Piece/PieceTreeBase from pieceTreeBase.ts; Dart supports
// the same circular import, so the real classes are used directly.
import '../pieceTreeTextBuffer/piece_tree_base.dart' show Piece, PieceTreeBase;

/// 1:1: `export class TreeNode`.
class TreeNode {
  // 1:1: TS assigns these in the constructor body; current Dart analyzers
  // require `late` for body-assigned non-nullable fields.
  late TreeNode parent;
  late TreeNode left;
  late TreeNode right;
  int color;

  // Piece
  Piece? piece;
  late int size_left; // size of the left subtree (not inorder)
  late int lf_left; // line feeds cnt in the left subtree (not in order)

  TreeNode(this.piece, this.color) {
    size_left = 0;
    lf_left = 0;
    parent = this;
    left = this;
    right = this;
  }

  // 1:1: `public next()` — getter form (a `TreeNode name()` member would
  // parse as the named constructor `TreeNode.name`).
  TreeNode get next {
    if (!identical(right, SENTINEL)) {
      return leftest(right);
    }

    TreeNode node = this;

    while (!identical(node.parent, SENTINEL)) {
      if (identical(node.parent.left, node)) {
        break;
      }

      node = node.parent;
    }

    if (identical(node.parent, SENTINEL)) {
      return SENTINEL;
    } else {
      return node.parent;
    }
  }

  // 1:1: `public prev()` — getter form, see above.
  TreeNode get prev {
    if (!identical(left, SENTINEL)) {
      return righttest(left);
    }

    TreeNode node = this;

    while (!identical(node.parent, SENTINEL)) {
      if (identical(node.parent.right, node)) {
        break;
      }

      node = node.parent;
    }

    if (identical(node.parent, SENTINEL)) {
      return SENTINEL;
    } else {
      return node.parent;
    }
  }

  void detach() {
    // 1:1: TS assigns `null!` for a fast-fail; Dart fields are non-nullable so
    // a dedicated [DETACHED] sentinel is wired instead — sibling files can
    // still tell a detached node from a root (parent === SENTINEL).
    parent = DETACHED;
    left = DETACHED;
    right = DETACHED;
  }
}

/// 1:1: `export const enum NodeColor` — TS const enum -> static const ints.
abstract class NodeColor {
  static const int Black = 0;
  static const int Red = 1;
}

final TreeNode SENTINEL = TreeNode(null, NodeColor.Black);

/// 1:1: TS `null!` after `detach()` — a marker node so callers can test
/// `node.parent === DETACHED` the way TS tests `=== null`.
final TreeNode DETACHED = TreeNode(null, NodeColor.Black);
// ignore: unnecessary_statements
final TreeNode _sentinelWiring = _wireSentinel();
TreeNode _wireSentinel() {
  SENTINEL.parent = SENTINEL;
  SENTINEL.left = SENTINEL;
  SENTINEL.right = SENTINEL;
  SENTINEL.color = NodeColor.Black;
  return SENTINEL;
}

TreeNode leftest(TreeNode node) {
  while (!identical(node.left, SENTINEL)) {
    node = node.left;
  }
  return node;
}

TreeNode righttest(TreeNode node) {
  while (!identical(node.right, SENTINEL)) {
    node = node.right;
  }
  return node;
}

int calculateSize(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return 0;
  }

  return node.size_left +
      node.piece!.length +
      calculateSize(node.right);
}

int calculateLF(TreeNode node) {
  if (identical(node, SENTINEL)) {
    return 0;
  }

  return node.lf_left + node.piece!.lineFeedCnt + calculateLF(node.right);
}

void resetSentinel() {
  SENTINEL.parent = SENTINEL;
}

void leftRotate(PieceTreeBase tree, TreeNode x) {
  final TreeNode y = x.right;

  // fix size_left
  y.size_left += x.size_left + (x.piece != null ? x.piece!.length : 0);
  y.lf_left += x.lf_left + (x.piece != null ? x.piece!.lineFeedCnt : 0);
  x.right = y.left;

  if (!identical(y.left, SENTINEL)) {
    y.left.parent = x;
  }
  y.parent = x.parent;
  if (identical(x.parent, SENTINEL)) {
    tree.root = y;
  } else if (identical(x.parent.left, x)) {
    x.parent.left = y;
  } else {
    x.parent.right = y;
  }
  y.left = x;
  x.parent = y;
}

void rightRotate(PieceTreeBase tree, TreeNode y) {
  final TreeNode x = y.left;
  y.left = x.right;
  if (!identical(x.right, SENTINEL)) {
    x.right.parent = y;
  }
  x.parent = y.parent;

  // fix size_left
  y.size_left -= x.size_left + (x.piece != null ? x.piece!.length : 0);
  y.lf_left -= x.lf_left + (x.piece != null ? x.piece!.lineFeedCnt : 0);

  if (identical(y.parent, SENTINEL)) {
    tree.root = x;
  } else if (identical(y, y.parent.right)) {
    y.parent.right = x;
  } else {
    y.parent.left = x;
  }

  x.right = y;
  y.parent = x;
}

void rbDelete(PieceTreeBase tree, TreeNode z) {
  TreeNode x;
  TreeNode y;

  if (identical(z.left, SENTINEL)) {
    y = z;
    x = y.right;
  } else if (identical(z.right, SENTINEL)) {
    y = z;
    x = y.left;
  } else {
    y = leftest(z.right);
    x = y.right;
  }

  if (identical(y, tree.root)) {
    tree.root = x;

    // if x is null, we are removing the only node
    x.color = NodeColor.Black;
    z.detach();
    resetSentinel();
    tree.root.parent = SENTINEL;

    return;
  }

  final bool yWasRed = (y.color == NodeColor.Red);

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

    if (!identical(y.left, SENTINEL)) {
      y.left.parent = y;
    }
    if (!identical(y.right, SENTINEL)) {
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
      final int lf_delta = newLFLeft - x.parent.lf_left;
      x.parent.size_left = newSizeLeft;
      x.parent.lf_left = newLFLeft;
      updateTreeMetadata(tree, x.parent, delta, lf_delta);
    }
  }

  recomputeTreeMetadata(tree, x.parent);

  if (yWasRed) {
    resetSentinel();
    return;
  }

  // RB-DELETE-FIXUP
  TreeNode w;
  while (!identical(x, tree.root) && x.color == NodeColor.Black) {
    if (identical(x, x.parent.left)) {
      w = x.parent.right;

      if (w.color == NodeColor.Red) {
        w.color = NodeColor.Black;
        x.parent.color = NodeColor.Red;
        leftRotate(tree, x.parent);
        w = x.parent.right;
      }

      if (w.left.color == NodeColor.Black && w.right.color == NodeColor.Black) {
        w.color = NodeColor.Red;
        x = x.parent;
      } else {
        if (w.right.color == NodeColor.Black) {
          w.left.color = NodeColor.Black;
          w.color = NodeColor.Red;
          rightRotate(tree, w);
          w = x.parent.right;
        }

        w.color = x.parent.color;
        x.parent.color = NodeColor.Black;
        w.right.color = NodeColor.Black;
        leftRotate(tree, x.parent);
        x = tree.root;
      }
    } else {
      w = x.parent.left;

      if (w.color == NodeColor.Red) {
        w.color = NodeColor.Black;
        x.parent.color = NodeColor.Red;
        rightRotate(tree, x.parent);
        w = x.parent.left;
      }

      if (w.left.color == NodeColor.Black && w.right.color == NodeColor.Black) {
        w.color = NodeColor.Red;
        x = x.parent;
      } else {
        if (w.left.color == NodeColor.Black) {
          w.right.color = NodeColor.Black;
          w.color = NodeColor.Red;
          leftRotate(tree, w);
          w = x.parent.left;
        }

        w.color = x.parent.color;
        x.parent.color = NodeColor.Black;
        w.left.color = NodeColor.Black;
        rightRotate(tree, x.parent);
        x = tree.root;
      }
    }
  }
  x.color = NodeColor.Black;
  resetSentinel();
}

void fixInsert(PieceTreeBase tree, TreeNode x) {
  recomputeTreeMetadata(tree, x);

  while (!identical(x, tree.root) && x.parent.color == NodeColor.Red) {
    if (identical(x.parent, x.parent.parent.left)) {
      final TreeNode y = x.parent.parent.right;

      if (y.color == NodeColor.Red) {
        x.parent.color = NodeColor.Black;
        y.color = NodeColor.Black;
        x.parent.parent.color = NodeColor.Red;
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.right)) {
          x = x.parent;
          leftRotate(tree, x);
        }

        x.parent.color = NodeColor.Black;
        x.parent.parent.color = NodeColor.Red;
        rightRotate(tree, x.parent.parent);
      }
    } else {
      final TreeNode y = x.parent.parent.left;

      if (y.color == NodeColor.Red) {
        x.parent.color = NodeColor.Black;
        y.color = NodeColor.Black;
        x.parent.parent.color = NodeColor.Red;
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.left)) {
          x = x.parent;
          rightRotate(tree, x);
        }
        x.parent.color = NodeColor.Black;
        x.parent.parent.color = NodeColor.Red;
        leftRotate(tree, x.parent.parent);
      }
    }
  }

  tree.root.color = NodeColor.Black;
}

void updateTreeMetadata(
    PieceTreeBase tree, TreeNode x, int delta, int lineFeedCntDelta) {
  // node length change or line feed count change
  while (!identical(x, tree.root) && !identical(x, SENTINEL)) {
    if (identical(x.parent.left, x)) {
      x.parent.size_left += delta;
      x.parent.lf_left += lineFeedCntDelta;
    }

    x = x.parent;
  }
}

void recomputeTreeMetadata(PieceTreeBase tree, TreeNode x) {
  int delta = 0;
  int lf_delta = 0;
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
  lf_delta = calculateLF(x.left) - x.lf_left;
  x.size_left += delta;
  x.lf_left += lf_delta;

  // go upwards till root. O(logN)
  while (!identical(x, tree.root) && (delta != 0 || lf_delta != 0)) {
    if (identical(x.parent.left, x)) {
      x.parent.size_left += delta;
      x.parent.lf_left += lf_delta;
    }

    x = x.parent;
  }
}
