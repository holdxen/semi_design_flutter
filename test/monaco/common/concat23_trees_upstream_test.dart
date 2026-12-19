// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/test/common/model/bracketPairColorizer/concat23Trees.test.ts`
// (suite `Bracket Pair Colorizer - mergeItems`, 6 `test(...)` cases, 0 skips).
//
// All six cases are copied assertion-for-assertion; only the imports differ
// (`AstNode`/`AstNodeKind`/`ListAstNode`/`TextAstNode` live in
// `lib/src/monaco/textbuffer/ast.dart`, `concat23Trees` in
// `concat23_trees.dart`, `toLength` in `length.dart` in the port).
//
// The helper `equals` is declared before its first use (`Clone`) because Dart
// rejects `referenced_before_declaration` for local functions; upstream
// declares it after `Clone`. The helper bodies and all assertions are
// unchanged.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/ast.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/concat23_trees.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/length.dart';

void main() {
  group('Bracket Pair Colorizer - mergeItems', () {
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

      if (!node1.missingOpeningBracketIds.equals(
        node2.missingOpeningBracketIds,
      )) {
        return false;
      }

      if (node1.kind == AstNodeKind.pair && node2.kind == AstNodeKind.pair) {
        return true;
      } else if (node1.kind == node2.kind) {
        return true;
      }

      return false;
    }

    test('Clone', () {
      final ListAstNode tree = ListAstNode.create(<AstNode>[
        TextAstNode(toLength(1, 1)),
        TextAstNode(toLength(1, 1)),
      ]);

      expect(equals(tree, tree.deepClone()), isTrue);
    });

    void testMerge(List<AstNode> lists) {
      final AstNode node =
          (concat23Trees(lists.map((AstNode l) => l.deepClone()).toList()) ??
                  ListAstNode.create(<AstNode>[]))
              .flattenLists();
      // This trivial merge does not maintain the (2,3) tree invariant.
      final AstNode referenceNode = ListAstNode.create(lists).flattenLists();

      expect(
        equals(node, referenceNode),
        isTrue,
        reason: 'merge23Trees failed',
      );
    }

    test('Empty List', () {
      testMerge(<AstNode>[]);
    });

    test('Same Height Lists', () {
      final TextAstNode textNode = TextAstNode(toLength(1, 1));
      final ListAstNode tree = ListAstNode.create(<AstNode>[
        textNode.deepClone(),
        textNode.deepClone(),
      ]);
      testMerge(<AstNode>[
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
        tree.deepClone(),
      ]);
    });

    test('Different Height Lists 1', () {
      final TextAstNode textNode = TextAstNode(toLength(1, 1));
      final ListAstNode tree1 = ListAstNode.create(<AstNode>[
        textNode.deepClone(),
        textNode.deepClone(),
      ]);
      final ListAstNode tree2 = ListAstNode.create(<AstNode>[
        tree1.deepClone(),
        tree1.deepClone(),
      ]);

      testMerge(<AstNode>[tree1, tree2]);
    });

    test('Different Height Lists 2', () {
      final TextAstNode textNode = TextAstNode(toLength(1, 1));
      final ListAstNode tree1 = ListAstNode.create(<AstNode>[
        textNode.deepClone(),
        textNode.deepClone(),
      ]);
      final ListAstNode tree2 = ListAstNode.create(<AstNode>[
        tree1.deepClone(),
        tree1.deepClone(),
      ]);

      testMerge(<AstNode>[tree2, tree1]);
    });

    test('Different Height Lists 3', () {
      final TextAstNode textNode = TextAstNode(toLength(1, 1));
      final ListAstNode tree1 = ListAstNode.create(<AstNode>[
        textNode.deepClone(),
        textNode.deepClone(),
      ]);
      final ListAstNode tree2 = ListAstNode.create(<AstNode>[
        tree1.deepClone(),
        tree1.deepClone(),
      ]);

      testMerge(<AstNode>[tree2, tree1, tree1, tree2, tree2]);
    });
  });
}
