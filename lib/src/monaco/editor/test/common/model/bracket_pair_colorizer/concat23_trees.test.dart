// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/bracket_pair_colorizer/
// concat23Trees.test.ts. Translated 1:1. The six mocha cases become Dart
// functions carrying the exact `assert.ok` checks.
// `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness hook and
// is intentionally omitted here (the outer runner performs that check).
// ---------------------------------------------------------------------------

import '../../../../common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show AstNode, AstNodeKind, ListAstNode, TextAstNode;
import '../../../../common/model/bracket_pairs_text_model_part/bracket_pairs_tree/concat23_trees.dart'
    show concat23Trees;
import '../../../../common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show toLength;

/// 1:1: the suite-local `equals(node1, node2)` helper.
bool equals(AstNode node1, AstNode node2) {
  if (node1.length != node2.length) {
    return false;
  }
  if (node1.children.length != node2.children.length) {
    return false;
  }
  for (int i = 0; i < node1.children.length; i++) {
    if (!equals(node1.children[i], node2.children[i])) {
      return false;
    }
  }
  if (!node1.missingOpeningBracketIds.equals(node2.missingOpeningBracketIds)) {
    return false;
  }
  if (node1.kind == AstNodeKind.Pair && node2.kind == AstNodeKind.Pair) {
    return true;
  } else if (node1.kind == node2.kind) {
    return true;
  }
  return false;
}

/// 1:1: the suite-local `testMerge(lists)` helper.
void testMerge(List<AstNode> lists) {
  final AstNode node = (concat23Trees(
            lists.map((AstNode l) => l.deepClone()).toList(),
          ) ??
          ListAstNode.create(<AstNode>[]))
      .flattenLists();
  // This trivial merge does not maintain the (2,3) tree invariant.
  final AstNode referenceNode = ListAstNode.create(lists).flattenLists();
  assert(equals(node, referenceNode), 'merge23Trees failed');
}

/// 1:1: `test('Clone')`.
void testClone() {
  final ListAstNode tree = ListAstNode.create(<AstNode>[
    TextAstNode(toLength(1, 1)),
    TextAstNode(toLength(1, 1)),
  ]);
  assert(equals(tree, tree.deepClone()));
}

/// 1:1: `test('Empty List')`.
void testEmptyList() => testMerge(<AstNode>[]);

/// 1:1: `test('Same Height Lists')`.
void testSameHeightLists() {
  final TextAstNode textNode = TextAstNode(toLength(1, 1));
  final ListAstNode tree =
      ListAstNode.create(<AstNode>[textNode.deepClone(), textNode.deepClone()]);
  testMerge(<AstNode>[
    tree.deepClone(),
    tree.deepClone(),
    tree.deepClone(),
    tree.deepClone(),
    tree.deepClone(),
  ]);
}

/// 1:1: `test('Different Height Lists 1')`.
void testDifferentHeightLists1() {
  final TextAstNode textNode = TextAstNode(toLength(1, 1));
  final ListAstNode tree1 =
      ListAstNode.create(<AstNode>[textNode.deepClone(), textNode.deepClone()]);
  final ListAstNode tree2 =
      ListAstNode.create(<AstNode>[tree1.deepClone(), tree1.deepClone()]);
  testMerge(<AstNode>[tree1, tree2]);
}

/// 1:1: `test('Different Height Lists 2')`.
void testDifferentHeightLists2() {
  final TextAstNode textNode = TextAstNode(toLength(1, 1));
  final ListAstNode tree1 =
      ListAstNode.create(<AstNode>[textNode.deepClone(), textNode.deepClone()]);
  final ListAstNode tree2 =
      ListAstNode.create(<AstNode>[tree1.deepClone(), tree1.deepClone()]);
  testMerge(<AstNode>[tree2, tree1]);
}

/// 1:1: `test('Different Height Lists 3')`.
void testDifferentHeightLists3() {
  final TextAstNode textNode = TextAstNode(toLength(1, 1));
  final ListAstNode tree1 =
      ListAstNode.create(<AstNode>[textNode.deepClone(), textNode.deepClone()]);
  final ListAstNode tree2 =
      ListAstNode.create(<AstNode>[tree1.deepClone(), tree1.deepClone()]);
  testMerge(<AstNode>[tree2, tree1, tree1, tree2, tree2]);
}

void runAll() {
  testClone();
  testEmptyList();
  testSameHeightLists();
  testDifferentHeightLists1();
  testDifferentHeightLists2();
  testDifferentHeightLists3();
}
