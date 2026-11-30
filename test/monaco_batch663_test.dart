// 1:1 replay of bracketPairsTextModelPart/bracket_pairs_tree/ast.ts: leaf
// nodes (text/bracket/invalid), pair composition and canBeReused semantics,
// list create/create23, 2-3 tree mutations, immutability throws,
// computeMinIndentation caching, flattenLists and deepClone.
// Truth: tool/ts2dart/_batch663_truth.cjs -> batch663_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show BugIndicatingError;
import 'package:semi_design_flutter/src/monaco/editor/common/core/text/text_length.dart'
    show TextLength;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show ClosingBracketKind, LanguageBracketsConfiguration, OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show
        AstNode,
        AstNodeKind,
        BracketAstNode,
        IEditorOptionsForAst,
        ITextModelForAst,
        InvalidBracketAstNode,
        ListAstNode,
        PairAstNode,
        TextAstNode,
        TwoThreeListAstNode;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show Length, lengthToObj, lengthZero, toLength;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show DenseKeyProvider, SmallImmutableSet;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch663_truth.json').readAsStringSync())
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

const List<String> _content = <String>[
  'const a = 1;',
  '\t\tif (x) {',
  '\t\t\tbody;',
  '',
  '  end;',
];

class _Options implements IEditorOptionsForAst {
  @override
  int get tabSize => 4;
}

class _Model implements ITextModelForAst {
  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line =
        lineNumber >= 1 && lineNumber <= _content.length
            ? _content[lineNumber - 1]
            : '';
    final int idx = line.indexOf(RegExp(r'\S'));
    return idx >= 0 ? idx + 1 : 0;
  }

  @override
  String getLineContent(int lineNumber) {
    if (lineNumber < 1 || lineNumber > _content.length) {
      return '';
    }
    return _content[lineNumber - 1];
  }

  @override
  IEditorOptionsForAst getOptions() => _Options();
}

final _Model _model = _Model();
final DenseKeyProvider<int> _keyProvider = DenseKeyProvider<int>();
final SmallImmutableSet<int> _empty = SmallImmutableSet.getEmpty<int>();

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

// Shared fixtures mirroring the truth harness (same instances reused across
// sections, as the harness does).
final BracketAstNode _openCurly =
    BracketAstNode.create(toLength(0, 1), _openKind('{'), _set(<int>[1]));
final BracketAstNode _closeCurly =
    BracketAstNode.create(toLength(0, 1), _closeKind('}'), _set(<int>[1]));
final BracketAstNode _openParen =
    BracketAstNode.create(toLength(0, 1), _openKind('('), _set(<int>[3]));
final TextAstNode _bodyText = TextAstNode(toLength(3, 6));
final PairAstNode _pairClosed =
    PairAstNode.create(_openCurly, _bodyText, _closeCurly);
final PairAstNode _pairUnclosed =
    PairAstNode.create(_openCurly, _bodyText, null);
final PairAstNode _pairNoChild =
    PairAstNode.create(_openCurly, null, _closeCurly);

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
    expect(_t.length, 146, reason: 'truth case count changed');
  });

  test('text + bracket leaf nodes', () {
    final TextAstNode textNode = TextAstNode(lengthZero);
    expect(textNode.kind, _t['text:kind']);
    expect(textNode.kind, AstNodeKind.Text);
    expect(textNode.childrenLength, _t['text:childrenLength']);
    expect(textNode.getChild(0), _t['text:child']);
    expect(textNode.children.length, _t['text:childrenLen']);
    expect(textNode.listHeight, _t['text:listHeight']);
    expect(textNode.missingOpeningBracketIds.items, _t['text:missing']);
    expect(textNode.canBeReused(_set(<int>[1, 2])), _t['text:canBeReused']);
    expect(identical(textNode.flattenLists(), textNode),
        _t['text:flattenSame']);
    expect(identical(textNode.deepClone(), textNode), _t['text:deepCloneSame']);
    expect(_lenObj(textNode.length), _t['text:lengthZero']);

    expect(_openCurly.kind, _t['bracket:kind']);
    expect(_openCurly.text, _t['bracket:text']);
    expect(_openCurly.languageId, _t['bracket:languageId']);
    expect(_openCurly.missingOpeningBracketIds.items, _t['bracket:missing']);
    expect(_openCurly.canBeReused(_empty), _t['bracket:canBeReused']);
    expect(_openCurly.computeMinIndentation(toLength(0, 0), _model),
        _t['bracket:minIndent']);
    expect(_openParen.text, _t['bracket:parenText']);
  });

  test('pair nodes: composition + canBeReused', () {
    expect(_pairClosed.kind, _t['pair:kind']);
    expect(_lenObj(_pairClosed.length), _t['pair:lengthObj']);
    expect(_pairClosed.childrenLength, _t['pair:childrenLength']);
    expect(_kinds(_pairClosed.children), _t['pair:childrenKinds']);
    expect(_pairClosed.missingOpeningBracketIds.items, _t['pair:missing']);
    expect(_pairClosed.canBeReused(_empty), _t['pair:canBeReusedEmpty']);
    expect(_pairClosed.canBeReused(_set(<int>[1])),
        _t['pair:canBeReusedIntersect']);
    expect(_pairClosed.canBeReused(_set(<int>[9])),
        _t['pair:canBeReusedNonIntersect']);
    expect(_pairClosed.computeMinIndentation(toLength(0, 0), _model),
        _t['pair:minIndent']);
    expect(_pairClosed.computeMinIndentation(toLength(1, 2), _model),
        _t['pair:minIndentAfterOpen']);
    expect(_pairClosed.getChild(2)!.kind, _t['pair:getChild2Kind']);
    expect(_pairClosed.listHeight, _t['pair:listHeight']);

    expect(_pairUnclosed.canBeReused(_empty), _t['pair:unclosedCanBeReused']);
    expect(_lenObj(_pairUnclosed.length), _t['pair:unclosedLengthObj']);
    expect(_kinds(_pairUnclosed.children), _t['pair:unclosedChildrenKinds']);

    expect(_lenObj(_pairNoChild.length), _t['pair:noChildLengthObj']);
    expect(_pairNoChild.missingOpeningBracketIds.items,
        _t['pair:noChildMissing']);
    expect(_kinds(_pairNoChild.children), _t['pair:noChildChildrenKinds']);
    expect(_pairNoChild.computeMinIndentation(toLength(0, 0), _model),
        _t['pair:noChildMinIndent']);
  });

  test('invalid bracket + list composition', () {
    final InvalidBracketAstNode invalid =
        InvalidBracketAstNode(_set(<int>[1, 2]), toLength(0, 1));
    expect(invalid.kind, _t['invalid:kind']);
    expect(invalid.missingOpeningBracketIds.items, _t['invalid:missing']);
    expect(invalid.canBeReused(_set(<int>[3])),
        _t['invalid:canBeReusedNoIntersect']);
    expect(invalid.canBeReused(_set(<int>[2, 3])),
        _t['invalid:canBeReusedIntersect']);
    expect(invalid.listHeight, _t['invalid:listHeight']);
    expect(invalid.computeMinIndentation(toLength(0, 0), _model),
        _t['invalid:minIndent']);

    final ListAstNode list =
        ListAstNode.create(<AstNode>[_pairClosed, _pairUnclosed]);
    expect(list.kind, _t['list:kind']);
    expect(list.listHeight, _t['list:listHeight']);
    expect(list.childrenLength, _t['list:childrenLength']);
    expect(_lenObj(list.length), _t['list:lengthObj']);
    expect(list.missingOpeningBracketIds.items, _t['list:missing']);
    expect(list.canBeReused(_empty), _t['list:canBeReusedEmptySet']);
    expect(list.canBeReused(_set(<int>[1])), _t['list:canBeReusedIntersect']);

    final ListAstNode l23 =
        ListAstNode.create23(_pairClosed, _pairNoChild, null);
    expect(l23.childrenLength, _t['l23:childrenLength']);
    expect(l23.listHeight, _t['l23:listHeight']);
    expect(_lenObj(l23.length), _t['l23:lengthObj']);
    final ListAstNode l23full =
        ListAstNode.create23(_pairClosed, _pairNoChild, _pairClosed);
    expect(l23full.childrenLength, _t['l23full:childrenLength']);
    expect(l23full.missingOpeningBracketIds.items, _t['l23full:missing']);
    expect(_lenObj(l23full.length), _t['l23full:lengthObj']);

    final ListAstNode listImmutable =
        ListAstNode.create(<AstNode>[_pairClosed, _pairNoChild],
            immutable: true);
    final ListAstNode l23Immutable =
        ListAstNode.create23(_pairClosed, _pairNoChild, null, immutable: true);
    expect(listImmutable.childrenLength, _t['list:immutableChildrenLength']);
    expect(l23Immutable.listHeight, _t['l23:immutableHeight']);
  });

  test('canBeReused descent + 2-3 tree mutations', () {
    final ListAstNode nested =
        ListAstNode.create(<AstNode>[ListAstNode.create(<AstNode>[_pairUnclosed])]);
    expect(nested.listHeight, _t['nested:height']);
    expect(nested.canBeReused(_empty), _t['nested:canBeReusedEmpty']);
    expect(nested.canBeReused(_set(<int>[1])),
        _t['nested:canBeReusedIntersect']);

    final ListAstNode nestedClosed =
        ListAstNode.create(<AstNode>[ListAstNode.create(<AstNode>[_pairClosed])]);
    expect(nestedClosed.canBeReused(_empty),
        _t['nestedClosed:canBeReusedEmpty']);
    expect(nestedClosed.canBeReused(_set(<int>[1])),
        _t['nestedClosed:canBeReusedIntersect']);
    expect(nestedClosed.canBeReused(_set(<int>[9])),
        _t['nestedClosed:canBeReusedOther']);

    final ListAstNode mut =
        ListAstNode.create23(_pairClosed, _pairNoChild, null);
    expect(_lenObj(mut.length), _t['mut:beforeAppendLength']);
    mut.appendChildOfSameHeight(_pairUnclosed);
    expect(mut.childrenLength, _t['mut:afterAppendChildren']);
    expect(_lenObj(mut.length), _t['mut:afterAppendLength']);
    expect(mut.missingOpeningBracketIds.items, _t['mut:afterAppendMissing']);
    expect((mut as TwoThreeListAstNode).item3!.kind,
        _t['mut:afterAppendItem3Kind']);
    final AstNode? unappended = mut.unappendChild();
    expect(unappended?.kind, _t['mut:unappendChildKind']);
    expect(mut.childrenLength, _t['mut:afterUnappendChildren']);
    expect(_lenObj(mut.length), _t['mut:afterUnappendLength']);

    mut.prependChildOfSameHeight(_pairUnclosed);
    expect(mut.getChild(0)!.kind, _t['mut:afterPrependFirstKind']);
    expect(_lenObj(mut.length), _t['mut:afterPrependLength']);
    final AstNode? unprepended = mut.unprependChild();
    expect(unprepended?.kind, _t['mut:unprependKind']);
    expect(mut.childrenLength, _t['mut:afterUnprependChildren']);
    expect(mut.getChild(0)!.kind, _t['mut:firstItemAfterUnprepend']);

    final ListAstNode mut2 =
        ListAstNode.create23(_pairClosed, _pairNoChild, null);
    expect(identical(mut2.makeFirstElementMutable(), mut2.getChild(0)),
        _t['mut:firstMutableSame']);
    expect(identical(mut2.makeLastElementMutable(), mut2.getChild(1)),
        _t['mut:lastMutableSame']);

    mut.appendChildOfSameHeight(_pairUnclosed);
    expect(mut.childrenLength, _t['mut:nowFull']);
    expect(() => mut.appendChildOfSameHeight(_pairUnclosed), throwsStateError);
    expect(() => mut.prependChildOfSameHeight(_pairUnclosed),
        throwsStateError);

    final ListAstNode mut3 =
        ListAstNode.create23(_pairClosed, _pairNoChild, null);
    expect(() => mut3.unappendChild(), throwsStateError);
    expect(() => mut3.unprependChild(), throwsStateError);
    expect(() => mut3.getChild(5), throwsStateError);
    expect(() => mut3.setChild(7, _pairClosed), throwsStateError);
    expect(() => _pairClosed.getChild(9), throwsStateError);

    final ListAstNode tallerList = ListAstNode.create(<AstNode>[_pairClosed]);
    expect(() => ListAstNode.create23(tallerList, _pairNoChild, null),
        throwsStateError);

    final ListAstNode emptyNested =
        ListAstNode.create(<AstNode>[ListAstNode.create(<AstNode>[])]);
    expect(() => emptyNested.canBeReused(_empty),
        throwsA(isA<BugIndicatingError>()));
  });

  test('immutability + toMutable', () {
    final ListAstNode listImmutable =
        ListAstNode.create(<AstNode>[_pairClosed, _pairNoChild],
            immutable: true);
    expect(() => listImmutable.appendChildOfSameHeight(_pairClosed),
        throwsStateError);
    expect(() => listImmutable.prependChildOfSameHeight(_pairClosed),
        throwsStateError);
    expect(() => listImmutable.handleChildrenChanged(), throwsStateError);
    expect(() => listImmutable.makeFirstElementMutable(), throwsStateError);
    expect(() => listImmutable.makeLastElementMutable(), throwsStateError);

    final ListAstNode l23Immutable =
        ListAstNode.create23(_pairClosed, _pairNoChild, null, immutable: true);
    final ListAstNode mutVersion = l23Immutable.toMutable();
    expect(!identical(mutVersion, l23Immutable), _t['imm:toMutableDifferent']);
    expect(mutVersion.childrenLength, _t['imm:toMutableChildren']);
    expect(mutVersion.listHeight, _t['imm:toMutableHeight']);
    expect(_lenObj(mutVersion.length), _t['imm:toMutableLength']);
    expect(mutVersion.getChild(0)!.kind, _t['imm:toMutableChildKind']);

    final ListAstNode immArrMut = listImmutable.toMutable();
    expect(!identical(immArrMut, listImmutable),
        _t['imm:arrToMutableDifferent']);
    expect(immArrMut.childrenLength, _t['imm:arrToMutableChildren']);
    expect(immArrMut.listHeight, _t['imm:arrToMutableHeight']);
  });

  test('computeMinIndentation + caching', () {
    final TextAstNode textCover = TextAstNode(toLength(1, 7));
    final PairAstNode cachedPair =
        PairAstNode.create(_openCurly, textCover, _closeCurly);
    final int v1 = cachedPair.computeMinIndentation(toLength(0, 0), _model);
    expect(v1, _t['cache:v1']);
    final int v2 = cachedPair.computeMinIndentation(toLength(0, 0), _model);
    expect(v2, _t['cache:v2']);
    expect(v1 == v2, _t['cache:v2same']);

    final TextAstNode directText = TextAstNode(toLength(2, 6));
    expect(directText.computeMinIndentation(toLength(1, 0), _model),
        _t['cache:directTabs']);
    expect(
        TextAstNode(toLength(0, 11))
            .computeMinIndentation(toLength(1, 0), _model),
        _t['cache:directLine2Only']);
    expect(
        TextAstNode(toLength(1, 6))
            .computeMinIndentation(toLength(1, 0), _model),
        _t['cache:midColumnSkip']);
    expect(
        TextAstNode(toLength(0, 5))
            .computeMinIndentation(toLength(3, 0), _model),
        _t['cache:blankMax']);

    final ListAstNode cachedList = ListAstNode.create(<AstNode>[
      TextAstNode(toLength(1, 8)),
      TextAstNode(toLength(0, 6)),
    ]);
    expect(cachedList.computeMinIndentation(toLength(1, 0), _model),
        _t['cache:listV1']);
    expect(cachedList.computeMinIndentation(toLength(1, 0), _model),
        _t['cache:listV1Again']);
    cachedList.appendChildOfSameHeight(TextAstNode(toLength(0, 1)));
    cachedList.unappendChild();
    expect(cachedList.computeMinIndentation(toLength(1, 0), _model),
        _t['cache:listAfterChange']);
  });

  test('flattenLists + deepClone', () {
    final ListAstNode nested =
        ListAstNode.create(<AstNode>[ListAstNode.create(<AstNode>[_pairUnclosed])]);
    final ListAstNode flat = nested.flattenLists();
    expect(flat.kind, _t['flat:kind']);
    expect(flat.listHeight, _t['flat:height']);
    expect(flat.childrenLength, _t['flat:childrenLength']);
    expect(_lenObj(flat.length), _t['flat:length']);
    expect(flat.getChild(0)!.kind, _t['flat:childKind']);

    final AstNode flatOfFlatBase =
        ListAstNode.create(<AstNode>[nested, _pairClosed]).flattenLists();
    final ListAstNode flatOfFlat = flatOfFlatBase as ListAstNode;
    expect(flatOfFlat.childrenLength, _t['flat:flatChildren']);
    expect(_lenObj(flatOfFlat.length), _t['flat:flatLength']);
    expect(flatOfFlat.getChild(1)!.kind, _t['flat:flatChild2Kind']);

    final TextAstNode textNode = TextAstNode(lengthZero);
    expect(identical(textNode.flattenLists(), textNode), _t['flat:textSame']);
    final AstNode pairFlatten = _pairClosed.flattenLists();
    expect(pairFlatten.kind, _t['flat:pairFlattenKind']);
    expect(_lenObj((pairFlatten as PairAstNode).length),
        _t['flat:pairFlattenLength']);

    final ListAstNode clone = nested.deepClone() as ListAstNode;
    expect(!identical(clone, nested), _t['clone:different']);
    expect(clone.kind, _t['clone:kind']);
    expect(_lenObj(clone.length), _t['clone:length']);
    expect(clone.listHeight, _t['clone:height']);
    expect(clone.getChild(0)!.kind, _t['clone:childKind']);
    expect(clone.getChild(0)!.getChild(0)!.kind, _t['clone:grandchildKind']);
    expect(
        identical(clone.getChild(0)!.getChild(0),
            nested.getChild(0)!.getChild(0)),
        !(_t['clone:grandchildDifferent'] as bool));

    final PairAstNode pairClone = _pairClosed.deepClone();
    expect(_lenObj(pairClone.length), _t['clone:pairLength']);
    expect(pairClone.openingBracket.kind, _t['clone:pairOpenBracketKind']);
    expect(identical(pairClone.child, _pairClosed.child),
        !(_t['clone:pairChildDifferent'] as bool));
    expect(_lenObj(pairClone.child!.length), _t['clone:pairChildLength']);
    expect(pairClone.missingOpeningBracketIds.items, _t['clone:pairMissing']);

    final ListAstNode listClone =
        ListAstNode.create23(_pairClosed, _pairNoChild, _pairClosed)
            .deepClone() as ListAstNode;
    expect(listClone.childrenLength, _t['clone:l23Children']);
    expect(listClone.listHeight, _t['clone:l23Height']);
    expect(_lenObj(listClone.length), _t['clone:l23Length']);

    final ListAstNode listImmutableArr = ListAstNode.create(
        <AstNode>[_pairClosed, _pairNoChild], immutable: true);
    final ListAstNode arrClone =
        listImmutableArr.deepClone() as ListAstNode;
    expect(arrClone.childrenLength, _t['clone:arrChildren']);
    expect(!identical(arrClone, listImmutableArr), _t['clone:arrDifferent']);
  });

  test('unprependChild rotation', () {
    final ListAstNode rot =
        ListAstNode.create23(_pairClosed, _pairNoChild, _pairUnclosed);
    expect(rot.getChild(0)!.kind, _t['rot:beforeFirst']);
    expect(rot.getChild(1)!.kind, _t['rot:beforeSecond']);
    final AstNode? rotOut = rot.unprependChild();
    expect(rotOut!.kind, _t['rot:outKind']);
    expect(rot.getChild(0)!.kind, _t['rot:afterFirst']);
    expect(rot.getChild(1)!.kind, _t['rot:afterSecond']);
    expect(rot.childrenLength, _t['rot:afterChildren']);
    expect(_lenObj(rot.length), _t['rot:afterLength']);
  });
}
