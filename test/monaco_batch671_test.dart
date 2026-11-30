// 1:1 replay of the official concat23Trees.test.ts fixtures: Clone, Empty
// List, Same Height Lists and the three Different Height Lists permutations.
// The real TS tree is snapshotted by tool/ts2dart/_batch671_truth.cjs; this
// test rebuilds the same fixtures in Dart and compares the merged tree, the
// reference tree and the official `equals` verdict.
// Truth: tool/ts2dart/_batch671_truth.cjs -> batch671_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show AstNode, ListAstNode, TextAstNode;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/concat23_trees.dart'
    show concat23Trees;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show toLength;
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/bracket_pair_colorizer/concat23_trees.test.dart'
    as official show equals, runAll;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch671_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

Map<String, Object?> snap(AstNode? node) => node == null
    ? <String, Object?>{}
    : <String, Object?>{
        'kind': node.kind,
        'length': node.length,
        'childrenLength': node.childrenLength,
        'listHeight': node.listHeight,
        'missing': node.missingOpeningBracketIds.items,
        'children': node.children.map(snap).toList(),
      };

ListAstNode _treeFromTexts() => ListAstNode.create(<AstNode>[
      TextAstNode(toLength(1, 1)).deepClone(),
      TextAstNode(toLength(1, 1)).deepClone(),
    ]);

Map<String, Object?> _merge(List<AstNode> lists) {
  final AstNode node = (concat23Trees(
            lists.map((AstNode l) => l.deepClone()).toList(),
          ) ??
          ListAstNode.create(<AstNode>[]))
      .flattenLists();
  final AstNode reference = ListAstNode.create(lists).flattenLists();
  return <String, Object?>{
    'equals': official.equals(node, reference),
    'merged': snap(node),
    'reference': snap(reference),
  };
}

void main() {
  test('official suite assertions (translated 1:1)', () {
    official.runAll();
  });

  test('clone', () {
    final ListAstNode tree = ListAstNode.create(<AstNode>[
      TextAstNode(toLength(1, 1)),
      TextAstNode(toLength(1, 1)),
    ]);
    final AstNode clone = tree.deepClone();
    expect(<String, Object?>{
      'equals': official.equals(tree, clone),
      'tree': snap(tree),
      'clone': snap(clone),
    }, equals(_t['clone']));
  });

  test('empty list', () {
    expect(_merge(<AstNode>[]), equals(_t['merge:empty']));
  });

  test('same height lists', () {
    final AstNode tree = _treeFromTexts();
    expect(
        _merge(<AstNode>[
          tree.deepClone(),
          tree.deepClone(),
          tree.deepClone(),
          tree.deepClone(),
          tree.deepClone(),
        ]),
        equals(_t['merge:sameHeight']));
  });

  test('different height lists 1 / 2 / 3', () {
    final AstNode tree1 = _treeFromTexts();
    final AstNode tree2 =
        ListAstNode.create(<AstNode>[tree1.deepClone(), tree1.deepClone()]);
    expect(_merge(<AstNode>[tree1, tree2]), equals(_t['merge:diff1']));
    expect(_merge(<AstNode>[tree2, tree1]), equals(_t['merge:diff2']));
    expect(_merge(<AstNode>[tree2, tree1, tree1, tree2, tree2]),
        equals(_t['merge:diff3']));
  });
}
