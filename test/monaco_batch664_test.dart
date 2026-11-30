// 1:1 replay of bracketPairsTextModelPart/bracket_pairs_tree/concat23Trees.ts:
// empty/single identities, same-height concatenation (2/3/4/5 items),
// height-halving structure, input-array mutation, immutable lists, mixed
// height binary merge (append/prepend paths) and height balancing.
// Truth: tool/ts2dart/_batch664_truth.cjs -> batch664_truth.json.
// The truth harness shares node fixtures across sections and mutates them;
// this replay mirrors the exact fixture and case order.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/text/text_length.dart'
    show TextLength;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show ClosingBracketKind, LanguageBracketsConfiguration, OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show AstNode, BracketAstNode, ListAstNode, PairAstNode, TextAstNode;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/concat23_trees.dart'
    show concat23Trees, concat23TreesOfSameHeight;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show Length, lengthToObj, toLength;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show DenseKeyProvider, SmallImmutableSet;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch664_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  final Object? casesRaw = _truth['cases'];
  if (casesRaw is List<Object?>) {
    for (final Object? raw in casesRaw) {
      final List<Object?> entry = raw as List<Object?>;
      t[entry[0] as String] = entry[1];
    }
  }
  return t;
}

final DenseKeyProvider<int> _keyProvider = DenseKeyProvider<int>();

SmallImmutableSet<int> _set(List<int> items) {
  SmallImmutableSet<int> s = SmallImmutableSet.getEmpty<int>();
  for (final int it in items) {
    s = s.add(it, _keyProvider);
  }
  return s;
}

final LanguageBracketsConfiguration _config = LanguageBracketsConfiguration(
    'ts',
    LanguageConfiguration(
      brackets: <List<String>>[
        <String>['{', '}'],
        <String>['[', ']'],
        <String>['(', ')'],
      ],
      colorizedBracketPairs: <List<String>>[
        <String>['{', '}'],
        <String>['[', ']'],
        <String>['(', ')'],
      ],
    ));

OpeningBracketKind _openKind(String text) =>
    _config.getOpeningBracketInfo(text)!;
ClosingBracketKind _closeKind(String text) =>
    _config.getClosingBracketInfo(text)!;

// Fixtures, created in the same order and sharing instances like the harness.
final BracketAstNode _openCurly =
    BracketAstNode.create(toLength(0, 1), _openKind('{'), _set(<int>[1]));
final BracketAstNode _closeCurly =
    BracketAstNode.create(toLength(0, 1), _closeKind('}'), _set(<int>[1]));
final BracketAstNode _openParen =
    BracketAstNode.create(toLength(0, 1), _openKind('('), _set(<int>[3]));
final BracketAstNode _closeParen =
    BracketAstNode.create(toLength(0, 1), _closeKind(')'), _set(<int>[3]));
final PairAstNode _p1 =
    PairAstNode.create(_openCurly, TextAstNode(toLength(1, 6)), _closeCurly);
final PairAstNode _p2 =
    PairAstNode.create(_openParen, TextAstNode(toLength(0, 3)), _closeParen);
final PairAstNode _p3 = PairAstNode.create(_openParen, null, _closeParen);
final ListAstNode _l1a = ListAstNode.create(<AstNode>[_p1, _p2]);
final ListAstNode _l1b = ListAstNode.create(<AstNode>[_p3, _p1]);
final ListAstNode _l2 = ListAstNode.create(<AstNode>[_l1a, _l1b]);

Map<String, Object?> _lenObj(Length l) {
  final TextLength obj = lengthToObj(l);
  return <String, Object?>{
    'lineCount': obj.lineCount,
    'columnCount': obj.columnCount,
  };
}

List<int> _kinds(List<AstNode> nodes) =>
    nodes.map((AstNode n) => n.kind).toList();

void main() {
  setUp(() {
    expect(_t.length, 70, reason: 'truth case count changed');
  });

  test('trivial cases', () {
    expect(concat23Trees(<AstNode>[]), _t['empty:null']);
    final TextAstNode single = TextAstNode(toLength(0, 4));
    expect(identical(concat23Trees(<AstNode>[single]), single),
        _t['single:sameIdentity']);
    expect(identical(concat23TreesOfSameHeight(<AstNode>[single]), single),
        _t['sameHeight:single']);
    expect(concat23TreesOfSameHeight(<AstNode>[]), _t['sameHeight:empty']);
  });

  test('same-height concatenation', () {
    final AstNode? two = concat23Trees(<AstNode>[_p1, _p3]);
    expect(two!.kind, _t['two:kind']);
    expect(two.listHeight, _t['two:height']);
    expect(two.childrenLength, _t['two:childrenLength']);
    expect(_lenObj(two.length), _t['two:length']);
    expect(_kinds(two.children), _t['two:childKinds']);

    final AstNode? three = concat23Trees(<AstNode>[_p1, _p3, _p2]);
    expect(three!.kind, _t['three:kind']);
    expect(three.listHeight, _t['three:height']);
    expect(three.childrenLength, _t['three:childrenLength']);
    expect(_lenObj(three.length), _t['three:length']);

    // 5 items: halving produces an h2 root with two h1 children.
    final List<AstNode> fiveItems = <AstNode>[_p1, _p3, _p2, _p1, _p3];
    final AstNode? five = concat23Trees(fiveItems);
    expect(five!.kind, _t['five:kind']);
    expect(five.listHeight, _t['five:height']);
    expect(five.childrenLength, _t['five:childrenLength']);
    expect(_lenObj(five.length), _t['five:length']);
    expect(five.getChild(0)!.listHeight, _t['five:child1Height']);
    expect(five.getChild(0)!.childrenLength, _t['five:child1Children']);
    expect(five.getChild(1)!.listHeight, _t['five:child2Height']);
    expect(five.getChild(1)!.childrenLength, _t['five:child2Children']);
    // The harness computes this sum with raw length addition.
    expect(
        _lenObj(fiveItems.fold<Length>(
            0, (Length acc, AstNode n) => acc + n.length)),
        _t['five:sumCheck']);

    // concat23Trees mutates the input array: items[0] becomes a List.
    final List<AstNode> mutateItems = <AstNode>[_p1, _p3, _p2, _p3];
    final AstNode? mutated = concat23Trees(mutateItems);
    expect(mutated!.kind, _t['mutate:rootKind']);
    expect(mutateItems[0].kind, _t['mutate:items0Kind']);
    expect(mutateItems[1].kind, _t['mutate:items1Kind']);
    expect(mutated.listHeight, _t['mutate:rootHeight']);

    final List<AstNode> fourItems = <AstNode>[_p1, _p3, _p2, _p3];
    final AstNode? four = concat23TreesOfSameHeight(fourItems);
    expect(four!.listHeight, _t['sameHeight:fourHeight']);
    expect(four.childrenLength, _t['sameHeight:fourChildren']);
    expect(_lenObj(four.length), _t['sameHeight:fourLength']);
  });

  test('same-height immutable lists', () {
    final ListAstNode r =
        concat23TreesOfSameHeight(<AstNode>[_p1, _p3, _p2], true)
            as ListAstNode;
    expect(r.listHeight, _t['immutable:height']);
    expect(r.childrenLength, _t['immutable:children']);
    expect(() => r.appendChildOfSameHeight(_p1), throwsStateError);

    final ListAstNode r2 =
        concat23TreesOfSameHeight(<AstNode>[_p1, _p3], true) as ListAstNode;
    final ListAstNode mutable = r2.toMutable();
    expect(!identical(mutable, r2), _t['immutable2:toMutableDifferent']);
    expect(mutable.childrenLength, _t['immutable2:toMutableChildren']);
    mutable.appendChildOfSameHeight(_p1);
    expect(mutable.childrenLength, _t['immutable2:afterMutableAppend']);
    expect(r2.childrenLength, _t['immutable2:originalUnchanged']);
  });

  test('mixed heights: binary merge + append path', () {
    final AstNode? mixed =
        concat23Trees(<AstNode>[_l1a, _p1, _p3, _p2]);
    expect(mixed!.kind, _t['mixed:kind']);
    expect(mixed.listHeight, _t['mixed:height']);
    expect(mixed.childrenLength, _t['mixed:childrenLength']);
    expect(_lenObj(mixed.length), _t['mixed:length']);
    expect(
        _lenObj(_l1a.length + _p1.length + _p3.length + _p2.length),
        _t['mixed:expectedSum']);
    expect(mixed.getChild(0)!.listHeight, _t['mixed:child0Height']);
    expect(mixed.getChild(1)!.listHeight, _t['mixed:child1Height']);
  });

  test('prepend path: [h0, h2]', () {
    final AstNode? prepended = concat23Trees(<AstNode>[_p1, _l2]);
    expect(prepended!.kind, _t['prepend:kind']);
    expect(prepended.listHeight, _t['prepend:height']);
    expect(prepended.childrenLength, _t['prepend:childrenLength']);
    expect(_lenObj(prepended.length), _t['prepend:length']);
    expect(_lenObj(_p1.length + _l2.length), _t['prepend:expectedSum']);
    expect(prepended.getChild(0)!.childrenLength, _t['prepend:child0Children']);
    expect(prepended.getChild(1)!.listHeight, _t['prepend:child1Height']);
  });

  test('append with immutable h2 root', () {
    final ListAstNode l2imm =
        ListAstNode.create(<AstNode>[_l1a, _l1b], immutable: true);
    final AstNode? appended = concat23Trees(<AstNode>[l2imm, _p1]);
    expect(appended!.kind, _t['appendImm:kind']);
    expect(appended.listHeight, _t['appendImm:height']);
    expect(_lenObj(appended.length), _t['appendImm:length']);
    expect(_lenObj(_l2.length + _p1.length), _t['appendImm:expectedSum']);
    expect(l2imm.childrenLength, _t['appendImm:originalUnchanged']);
    expect(!identical(appended, l2imm), _t['appendImm:rootDifferent']);
    expect(
        !identical(appended.getChild(0), l2imm.getChild(0)),
        _t['appendImm:descendantDiffers']);
  });

  test('h1 + h1 merge + three-way height balancing', () {
    final AstNode? balanced =
        concat23Trees(<AstNode>[_l1a, _l1b, _p3, _p2]);
    expect(balanced!.kind, _t['balance:kind']);
    expect(balanced.listHeight, _t['balance:height']);
    expect(balanced.childrenLength, _t['balance:childrenLength']);
    expect(_lenObj(balanced.length), _t['balance:length']);
    expect(
        _lenObj(_l1a.length + _l1b.length + _p3.length + _p2.length),
        _t['balance:expectedSum']);
    expect(balanced.getChild(0)!.listHeight, _t['balance:child0Height']);
    expect(balanced.getChild(1)!.listHeight, _t['balance:child1Height']);
    expect(balanced.getChild(1)!.childrenLength, _t['balance:child1Children']);
  });

  test('single-pair append into h1 list', () {
    final AstNode? shallow = concat23Trees(<AstNode>[_l1a, _p3]);
    expect(shallow!.kind, _t['appendShallow:kind']);
    expect(shallow.listHeight, _t['appendShallow:height']);
    expect(shallow.childrenLength, _t['appendShallow:childrenLength']);
    expect(_lenObj(shallow.length), _t['appendShallow:length']);
    expect(shallow.getChild(2)?.kind, _t['appendShallow:child2Kind']);
  });
}
