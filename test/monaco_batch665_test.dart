// 1:1 replay of bracketPairsTextModelPart/bracket_pairs_tree/tokenizer.ts:
// FastTokenizer token streams (brackets + newlines + no-bracket fallback),
// peek/skip semantics, TextBufferTokenizer over a fake ITokenizerSource
// (plain lines, bracket metadata, multi-line text heuristics, skip,
// per-language bracket lookup). Truth:
// tool/ts2dart/_batch665_truth.cjs -> batch665_truth.json.
// The source's TextBufferTokenizer.read() consumes the peeked token without
// clearing `peeked`; the replay mirrors the parser's peek-before-read usage
// and records the stale-replay behavior as bounded truth cases.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show NotSupportedError;
import 'package:semi_design_flutter/src/monaco/editor/common/encoded_token_attributes.dart'
    show ITokenPresentation, MetadataConsts, TokenMetadata;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show
        ClosingBracketKind,
        LanguageBracketsConfiguration,
        OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show BracketAstNode;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart'
    show BracketTokens, LanguageAgnosticBracketTokens;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show Length, lengthToObj, toLength;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show DenseKeyProvider, SmallImmutableSet, identityKeyProvider;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart'
    show
        FastTokenizer,
        ITokenizerSource,
        ITokenizerTokenization,
        OpeningBracketId,
        TextBufferTokenizer,
        Token,
        TokenKind;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, IViewLineTokens;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/test_language_configuration_service.dart'
    show TestLanguageConfigurationService;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch665_truth.json').readAsStringSync())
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

final DenseKeyProvider<String> _dp = DenseKeyProvider<String>();

OpeningBracketId _openId(String text) => _dp.getKey('ts:::$text');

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

// Manual bracket token map mirroring the harness (real bracket kinds, real
// BracketAstNode, dense numeric ids with the identity key provider).
final BracketTokens _bracketTokens = _buildBracketTokens();

BracketTokens _buildBracketTokens() {
  final Map<String, Token> map = <String, Token>{};
  const List<List<String>> pairs = <List<String>>[
    <String>['{', '}'],
    <String>['[', ']'],
    <String>['(', ')'],
  ];
  for (final List<String> pair in pairs) {
    final String open = pair[0];
    final String close = pair[1];
    final OpeningBracketId openId = _openId(open);
    final Length openLen = toLength(0, open.length);
    final SmallImmutableSet<OpeningBracketId> openSet =
        SmallImmutableSet.getEmpty<OpeningBracketId>()
            .add(openId, identityKeyProvider);
    map[open] = Token(openLen, TokenKind.OpeningBracket, openId, openSet,
        BracketAstNode.create(openLen, _openKind(open), openSet));
    final Length closeLen = toLength(0, close.length);
    final SmallImmutableSet<OpeningBracketId> closeSet =
        SmallImmutableSet.getEmpty<OpeningBracketId>()
            .add(openId, identityKeyProvider);
    map[close] = Token(closeLen, TokenKind.ClosingBracket, openId, closeSet,
        BracketAstNode.create(closeLen, _closeKind(close), closeSet));
  }
  return BracketTokens(map);
}

Map<String, Object?> _lenObj(Length l) {
  final obj = lengthToObj(l);
  return <String, Object?>{
    'lineCount': obj.lineCount,
    'columnCount': obj.columnCount,
  };
}

List<String> _revIds(SmallImmutableSet<OpeningBracketId> set) {
  final List<String> ids = _dp.reverseLookupSet(set)
      .map((String s) => s.replaceFirst('ts:::', ''))
      .toList()
    ..sort();
  return ids;
}

Map<String, Object?>? _tokenOut(Token? t) {
  if (t == null) {
    return null;
  }
  return <String, Object?>{
    'kind': t.kind,
    'length': _lenObj(t.length),
    'bracketId': t.bracketId < 0
        ? -1
        : _dp.reverseLookup(t.bracketId)!.replaceFirst('ts:::', ''),
    'ids': _revIds(t.bracketIds),
    'astNode': t.astNode == null
        ? null
        : <String, Object?>{
            'kind': t.astNode!.kind,
            'length': _lenObj(t.astNode!.length),
          },
  };
}

class _TokDef {
  const _TokDef(this.text, this.metadata, [this.languageId = 'ts']);
  final String text;
  final int metadata;
  final String languageId;
}

class _ViewLineTokensFake implements IViewLineTokens {
  _ViewLineTokensFake(this.defs) {
    int acc = 0;
    for (final _TokDef d in defs) {
      _offsets.add(acc);
      acc += d.text.length;
    }
  }

  final List<_TokDef> defs;
  final List<int> _offsets = <int>[];

  @override
  ILanguageIdCodec get languageIdCodec => throw UnimplementedError();

  @override
  bool equals(Object? other) => throw UnimplementedError();

  @override
  int getCount() => defs.length;

  @override
  int getStandardTokenType(int tokenIndex) => throw UnimplementedError();

  @override
  int getForeground(int tokenIndex) => throw UnimplementedError();

  @override
  int getEndOffset(int tokenIndex) =>
      _offsets[tokenIndex] + defs[tokenIndex].text.length;

  @override
  String getClassName(int tokenIndex) => throw UnimplementedError();

  @override
  String getInlineStyle(int tokenIndex, List<String> colorMap) =>
      throw UnimplementedError();

  @override
  ITokenPresentation getPresentation(int tokenIndex) =>
      throw UnimplementedError();

  @override
  int findTokenIndexAtOffset(int offset) {
    int r = 0;
    for (int i = 0; i < _offsets.length; i++) {
      if (_offsets[i] <= offset) {
        r = i;
      }
    }
    return r;
  }

  @override
  String getLineContent() => defs.map((_TokDef d) => d.text).join();

  @override
  int getMetadata(int tokenIndex) => defs[tokenIndex].metadata;

  @override
  String getLanguageId(int tokenIndex) => defs[tokenIndex].languageId;

  @override
  String getTokenText(int tokenIndex) => defs[tokenIndex].text;

  @override
  void forEach(void Function(int tokenIndex) callback) =>
      throw UnimplementedError();
}

class _TokenizationFake implements ITokenizerTokenization {
  _TokenizationFake(this.source);
  final _Source source;

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      _ViewLineTokensFake(source.lineDefs[lineNumber - 1]);
}

class _Source implements ITokenizerSource {
  _Source(this.lineDefs);
  final List<List<_TokDef>> lineDefs;

  @override
  String getValue() => lineDefs
      .map((List<_TokDef> defs) => defs.map((_TokDef d) => d.text).join())
      .join('\n');

  @override
  int getLineCount() => lineDefs.length;

  @override
  int getLineLength(int lineNumber) => lineDefs[lineNumber - 1]
      .fold<int>(0, (int a, _TokDef d) => a + d.text.length);

  @override
  ITokenizerTokenization get tokenization => _TokenizationFake(this);
}

LanguageAgnosticBracketTokens _langBrackets() {
  final TestLanguageConfigurationService service =
      TestLanguageConfigurationService();
  service.registerConfiguration(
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
  return LanguageAgnosticBracketTokens(
      // The harness fake returns the same configuration for any language.
      _dp, (String l) => service.getLanguageConfiguration('ts'));
}

List<Map<String, Object?>?> _drain(TextBufferTokenizer tk) {
  final List<Map<String, Object?>?> stream = <Map<String, Object?>?>[];
  Token? t = tk.read();
  while (t != null) {
    stream.add(_tokenOut(t));
    t = tk.read();
  }
  return stream;
}

/// Parser-style drain: peek() refreshes, read() consumes (the source's
/// read() leaves `peeked` set, so bare reads would replay it).
List<Map<String, Object?>?> _drainPeekFirst(TextBufferTokenizer tk) {
  final List<Map<String, Object?>?> rest = <Map<String, Object?>?>[];
  for (int i = 0; i < 50; i++) {
    final Token? t = tk.peek();
    if (t == null) {
      break;
    }
    rest.add(_tokenOut(t));
    tk.read();
  }
  return rest;
}

void main() {
  setUp(() {
    expect(_t.length, 32, reason: 'truth case count changed');
  });

  test('FastTokenizer token stream', () {
    final FastTokenizer ft = FastTokenizer('{a\n(b)\nc}', _bracketTokens);
    final List<Map<String, Object?>?> stream = <Map<String, Object?>?>[];
    Token? t = ft.read();
    while (t != null) {
      stream.add(_tokenOut(t));
      t = ft.read();
    }
    expect(stream, _t['fast:stream']);
    expect(_lenObj(ft.length), _t['fast:length']);
    expect(_lenObj(ft.offset), _t['fast:offsetZero']);
    expect(ft.getText(), _t['fast:text']);
    expect(_tokenOut(ft.read()), _t['fast:readPastEnd']);
    expect(() => ft.skip(toLength(0, 1)), throwsA(isA<NotSupportedError>()));
  });

  test('FastTokenizer peek + no-bracket fallback', () {
    final FastTokenizer ft = FastTokenizer('{x}', _bracketTokens);
    final Token? p1 = ft.peek();
    final Token? p2 = ft.peek();
    final Token? r = ft.read();
    expect(identical(p1, p2) && identical(p1, r), _t['fast:peekSame']);
    expect(_tokenOut(p1), _t['fast:peekToken']);
    expect(_tokenOut(ft.peek()), _t['fast:peekPastEnd']);

    final FastTokenizer plain =
        FastTokenizer('plain\ntext', BracketTokens(<String, Token>{}));
    final List<Map<String, Object?>?> stream = <Map<String, Object?>?>[];
    Token? t = plain.read();
    while (t != null) {
      stream.add(_tokenOut(t));
      t = plain.read();
    }
    expect(stream, _t['fast:nobrackets:stream']);
    expect(_lenObj(plain.length), _t['fast:nobrackets:length']);
  });

  test('TextBufferTokenizer plain lines', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[const _TokDef('const a = 1;', 0)],
    ]);
    final TextBufferTokenizer tk =
        TextBufferTokenizer(src, _langBrackets());
    expect(_drain(tk), _t['tbt:plain:stream']);
    expect(_lenObj(tk.length), _t['tbt:plain:length']);
    expect(tk.getText(), _t['tbt:plain:text']);
  });

  test('TextBufferTokenizer bracket + peek + stale replay', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[
        const _TokDef('{', MetadataConsts.balancedBracketsMask),
        const _TokDef('a', 0),
        const _TokDef('}', MetadataConsts.balancedBracketsMask),
      ],
    ]);
    final TextBufferTokenizer tk = TextBufferTokenizer(src, _langBrackets());
    final Token? first = tk.read();
    expect(_tokenOut(first), _t['tbt:bracket:first']);
    expect(_lenObj(tk.offset), _t['tbt:bracket:offsetAfterFirst']);
    final Token? p = tk.peek();
    expect(_tokenOut(p), _t['tbt:bracket:peek']);
    expect(identical(tk.peek(), p), _t['tbt:bracket:peekTwice']);
    final Token? second = tk.read();
    expect(_tokenOut(second), _t['tbt:bracket:second']);
    expect(identical(second, p), _t['tbt:bracket:secondSameAsPeek']);
    final Token? stale = tk.read();
    expect(_tokenOut(stale), _t['tbt:bracket:staleRead']);
    expect(identical(stale, second), _t['tbt:bracket:staleSameAsSecond']);
    final Token? p2 = tk.peek();
    expect(_tokenOut(p2), _t['tbt:bracket:peekAfter']);
    final Token? third = tk.read();
    expect(_tokenOut(third), _t['tbt:bracket:third']);
    expect(_drainPeekFirst(tk), _t['tbt:bracket:rest']);
  });

  test('TextBufferTokenizer text before bracket', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[
        const _TokDef('xy', 0),
        const _TokDef('{', MetadataConsts.balancedBracketsMask),
        const _TokDef('yz', 0),
        const _TokDef('}', MetadataConsts.balancedBracketsMask),
      ],
    ]);
    final TextBufferTokenizer tk = TextBufferTokenizer(src, _langBrackets());
    expect(_drain(tk), _t['tbt:textbefore:stream']);
  });

  test('TextBufferTokenizer multi-line text heuristic', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[const _TokDef('const a', 0)],
      <_TokDef>[const _TokDef('let b', 0)],
      <_TokDef>[
        const _TokDef('{', MetadataConsts.balancedBracketsMask),
        const _TokDef('}', MetadataConsts.balancedBracketsMask),
      ],
    ]);
    final TextBufferTokenizer tk = TextBufferTokenizer(src, _langBrackets());
    expect(_drain(tk), _t['tbt:multiline:stream']);
  });

  test('TextBufferTokenizer skip + setPosition', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[
        const _TokDef('{', MetadataConsts.balancedBracketsMask),
        const _TokDef('abcdef', 0),
        const _TokDef('}', MetadataConsts.balancedBracketsMask),
      ],
    ]);
    final TextBufferTokenizer tk = TextBufferTokenizer(src, _langBrackets());
    tk.skip(toLength(0, 2));
    expect(_lenObj(tk.offset), _t['tbt:skip:offset']);
    expect(_drain(tk), _t['tbt:skip:stream']);
  });

  test('TextBufferTokenizer other language lookup', () {
    final _Source src = _Source(<List<_TokDef>>[
      <_TokDef>[
        const _TokDef('{', MetadataConsts.balancedBracketsMask, 'json'),
      ],
    ]);
    final TextBufferTokenizer tk = TextBufferTokenizer(src, _langBrackets());
    expect(_drain(tk), _t['tbt:otherlang:stream']);
  });

  test('metadata constants', () {
    expect(TokenMetadata.getTokenType(MetadataConsts.balancedBracketsMask),
        _t['meta:tokenTypeOfBalanced']);
    expect(
        TokenMetadata.containsBalancedBrackets(
            MetadataConsts.balancedBracketsMask),
        _t['meta:containsBalanced']);
  });
}
