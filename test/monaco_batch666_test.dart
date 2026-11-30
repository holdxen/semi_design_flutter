// 1:1 replay of bracketPairsTextModelPart/bracket_pairs_tree/parser.ts:
// parseDocument over fake token streams (plain text, simple/unclosed/nested
// pairs, unmatched/mismatched close brackets, multiple closure sets, empty
// input/pair), old-node cache reuse identity, the unsupported
// oldNode+createImmutableLists error, and the >300-level stack guard.
// Truth: tool/ts2dart/_batch666_truth.cjs -> batch666_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show LanguageBracketsConfiguration, OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart'
    show TextEditInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show AstNode, AstNodeKind, BracketAstNode, TextAstNode;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show Length, lengthAdd, lengthToObj, lengthZero, toLength;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/parser.dart'
    show parseDocument;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show SmallImmutableSet, identityKeyProvider;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart'
    show Token, TokenKind, Tokenizer;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch666_truth.json').readAsStringSync())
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

/// Source `BracketKind` payload; only `bracketText`/`languageId` are read by
/// the parser-produced AST/serializer.
final OpeningBracketKind _bracketInfo = LanguageBracketsConfiguration(
  'test',
  LanguageConfiguration(brackets: <List<String>>[
    <String>['(', ')']
  ]),
).getOpeningBracketInfo('(')!;

Token _mkToken(Map<String, Object?> spec) {
  final int len = spec['len']! as int;
  final Length length = toLength(0, len);
  if (spec['t'] == 'text') {
    return Token(length, TokenKind.Text, -1, SmallImmutableSet.getEmpty(),
        TextAstNode(length));
  }
  final int id = spec['id']! as int;
  final bool opening = spec['t'] == 'open';
  final List<int> closes = opening
      ? <int>[id]
      : (spec['closes'] as List<Object?>).cast<int>();
  SmallImmutableSet<int> ids = SmallImmutableSet.getEmpty();
  for (final int v in closes) {
    ids = ids.add(v, identityKeyProvider);
  }
  return Token(
    length,
    opening ? TokenKind.OpeningBracket : TokenKind.ClosingBracket,
    id,
    ids,
    BracketAstNode.create(length, _bracketInfo, ids),
  );
}

/// Fake tokenizer mirroring the parser-facing surface (`offset`/`length`/
/// `peek`/`read`/`skip`), built from the truth case's token spec.
class _FakeTokenizer implements Tokenizer {
  _FakeTokenizer(List<Object?> specs)
      : _tokens = specs
            .cast<Map<String, Object?>>()
            .map(_mkToken)
            .toList() {
    int total = 0;
    for (final Map<String, Object?> s in specs.cast<Map<String, Object?>>()) {
      total += s['len']! as int;
    }
    _length = toLength(0, total);
  }

  final List<Token> _tokens;
  int _i = 0;
  Token? _peeked;
  Length _offset = lengthZero;
  late final Length _length;

  @override
  Length get offset => _offset;

  @override
  Length get length => _length;

  @override
  Token? peek() {
    if (_peeked != null) return _peeked;
    if (_i < _tokens.length) {
      _peeked = _tokens[_i];
      return _peeked;
    }
    return null;
  }

  @override
  Token? read() {
    final Token? t = _peeked ?? (_i < _tokens.length ? _tokens[_i] : null);
    _peeked = null;
    if (t == null) return null;
    _i++;
    _offset = lengthAdd(_offset, t.length);
    return t;
  }

  @override
  String getText() => '';

  @override
  void skip(Length length) {
    int rem = lengthToObj(length).columnCount;
    _offset = toLength(0, lengthToObj(_offset).columnCount + rem);
    while (rem > 0 && _i < _tokens.length) {
      final int tl = lengthToObj(_tokens[_i].length).columnCount;
      if (tl <= rem) {
        _i++;
        rem -= tl;
      } else {
        rem = 0;
      }
    }
    _peeked = null;
  }
}

Map<String, Object?> _ser(AstNode node) {
  final len = lengthToObj(node.length);
  final Map<String, Object?> o = <String, Object?>{
    'kind': node.kind,
    'length': <String, Object?>{
      'lineCount': len.lineCount,
      'columnCount': len.columnCount,
    },
    'childrenLength': node.childrenLength,
    'missing': node.missingOpeningBracketIds.items,
  };
  if (node.kind == AstNodeKind.Bracket) {
    o['text'] = (node as BracketAstNode).bracketInfo.bracketText;
  }
  final List<AstNode> children = node.children;
  if (children.isNotEmpty) {
    o['children'] = children.map(_ser).toList();
  }
  return o;
}

void main() {
  test('empty document yields an empty ListAstNode', () {
    final Map<String, Object?> c = _t['empty']! as Map<String, Object?>;
    final AstNode ast = parseDocument(
        _FakeTokenizer(c['spec']! as List<Object?>), <TextEditInfo>[], null, false);
    expect(_ser(ast), equals(c['ast']));
  });

  test('plain text and bracket structures replay truth', () {
    for (final String name in <String>[
      'plain',
      'simplePair',
      'unclosed',
      'nested',
      'unmatchedClose',
      'siblings',
      'mismatchedInner',
      'openOnly',
      'emptyPair',
      'multiCloses',
    ]) {
      final Map<String, Object?> c = _t[name]! as Map<String, Object?>;
      final AstNode ast = parseDocument(
          _FakeTokenizer(c['spec']! as List<Object?>), <TextEditInfo>[], null,
          false);
      expect(_ser(ast), equals(c['ast']), reason: name);
    }
  });

  test('old-node cache reuses the previous AST by identity', () {
    for (final String name in <String>['reuse:sameIdentity', 'reuse:pairIdentity']) {
      final Map<String, Object?> c = _t[name]! as Map<String, Object?>;
      final List<Object?> spec = c['spec']! as List<Object?>;
      final AstNode oldAst =
          parseDocument(_FakeTokenizer(spec), <TextEditInfo>[], null, false);
      final AstNode newAst =
          parseDocument(_FakeTokenizer(spec), <TextEditInfo>[], oldAst, false);
      expect(c['reused'], isTrue, reason: name);
      expect(identical(newAst, oldAst), isTrue, reason: name);
      expect(_ser(newAst), equals(c['ast']), reason: name);
    }
  });

  test('oldNode + createImmutableLists is not supported', () {
    final AstNode oldAst = parseDocument(
        _FakeTokenizer(<Object?>[
          <String, Object?>{'t': 'text', 'len': 1}
        ]),
        <TextEditInfo>[],
        null,
        false);
    expect(
      () => parseDocument(
          _FakeTokenizer(<Object?>[
            <String, Object?>{'t': 'text', 'len': 1}
          ]),
          <TextEditInfo>[],
          oldAst,
          true),
      throwsA(predicate((Object? e) =>
          e is StateError && e.message == 'Not supported')),
    );
  });

  test('deep nesting guard turns the inner level into a text/list node', () {
    final Map<String, Object?> c = _t['deepGuard']! as Map<String, Object?>;
    final List<Object?> specs = <Object?>[];
    for (int i = 0; i < 305; i++) {
      specs.add(<String, Object?>{'t': 'open', 'id': 0, 'len': 1});
    }
    final AstNode ast = parseDocument(
        _FakeTokenizer(specs), <TextEditInfo>[], null, false);
    int depth = 0;
    AstNode? cur = ast;
    while (cur != null && cur.kind == AstNodeKind.Pair) {
      depth++;
      cur = cur.getChild(1);
    }
    expect(depth, equals(c['depth']));
    expect(cur?.kind, equals(c['innerKind']));
  });
}
