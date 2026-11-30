// 1:1 replay of bracketPairsTextModelPart/bracket_pairs_tree/
// bracketPairsTree.ts: fresh FastTokenizer construction, tokenized
// (completed/in-progress) construction, bracket lists (all/colorized),
// bracket-pair lists with/without min indentation, first-bracket lookups,
// unmatched-closing checks, didLanguageChange, background-tokenization state
// transitions, token-range events, and lazily-flushed content changes.
// Truth: tool/ts2dart/_batch667_truth.cjs -> batch667_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show
        BracketKindBase,
        ClosingBracketKind,
        LanguageBracketsConfiguration,
        OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show IEditorOptionsForAst;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/bracket_pairs_tree.dart'
    show
        BracketPairsTree,
        BracketPairsTreeTextModel,
        BracketPairsTreeTokenization,
        IModelContentChangedEventForBracketPairs,
        IModelTokensChangedEventForBracketPairs;
import 'package:semi_design_flutter/src/monaco/editor/common/model/mirror_text_model.dart'
    show IModelContentChange;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_bracket_pairs.dart'
    show
        BracketInfo,
        BracketPairWithMinIndentationInfo,
        IFoundBracket;
import 'package:semi_design_flutter/src/monaco/editor/common/tokenization_text_model_part.dart'
    show BackgroundTokenizationState;
import 'package:semi_design_flutter/src/monaco/editor/common/encoded_token_attributes.dart'
    show ITokenPresentation;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, IViewLineTokens;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch667_truth.json').readAsStringSync())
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

const int _balanced = 0x00000400;

final LanguageBracketsConfiguration _cfg = LanguageBracketsConfiguration(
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
  ),
);
final ResolvedLanguageConfiguration _resolved = ResolvedLanguageConfiguration(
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
  ),
);

class _TokDef {
  const _TokDef(this.text, this.metadata);
  final String text;
  final int metadata;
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
  String getLanguageId(int tokenIndex) => 'ts';

  @override
  String getTokenText(int tokenIndex) => defs[tokenIndex].text;

  @override
  void forEach(void Function(int tokenIndex) callback) =>
      throw UnimplementedError();
}

_ViewLineTokensFake _lineTokens(String line) {
  final List<_TokDef> defs = <_TokDef>[];
  for (final String ch in line.split('')) {
    final int meta = '{}[]()'.contains(ch) ? _balanced : 0;
    if (defs.isNotEmpty && defs.last.metadata == meta) {
      final _TokDef last = defs.removeLast();
      defs.add(_TokDef(last.text + ch, meta));
    } else {
      defs.add(_TokDef(ch, meta));
    }
  }
  return _ViewLineTokensFake(defs);
}

class _Options implements IEditorOptionsForAst {
  @override
  int get tabSize => 4;
}

class _FakeTokenization implements BracketPairsTreeTokenization {
  _FakeTokenization(this._model, this.hasTokens,
      this.backgroundTokenizationState, this._accurate);

  final _FakeTextModel _model;
  @override
  final bool hasTokens;
  @override
  int backgroundTokenizationState;
  final bool _accurate;

  @override
  bool hasAccurateTokensForLine(int lineNumber) => _accurate;

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      _lineTokens(_model.lines[lineNumber - 1]);
}

class _FakeTextModel implements BracketPairsTreeTextModel {
  _FakeTextModel(
    String value, {
    bool hasTokens = false,
    int backgroundTokenizationState = BackgroundTokenizationState.InProgress,
    bool accurate = true,
  }) : lines = value.split('\n') {
    this.tokenization = _FakeTokenization(
        this, hasTokens, backgroundTokenizationState, accurate);
  }

  List<String> lines;
  final String languageId = 'ts';

  @override
  late final _FakeTokenization tokenization;

  @override
  String getValue() => lines.join('\n');

  void setValue(String value) {
    lines = value.split('\n');
  }

  @override
  int getLineCount() => lines.length;

  @override
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;

  @override
  String getLanguageId() => languageId;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line = lines[lineNumber - 1];
    int i = 0;
    while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
      i++;
    }
    return i == line.length ? 0 : i + 1;
  }

  @override
  IEditorOptionsForAst getOptions() => _Options();
}

class _ContentChange implements IModelContentChange {
  _ContentChange(this.range, this.text);
  @override
  final Range range;
  @override
  int get rangeOffset => 0;
  @override
  int get rangeLength => 0;
  @override
  final String text;
}

class _ContentChangedEvent implements IModelContentChangedEventForBracketPairs {
  _ContentChangedEvent(this.changes);
  @override
  final List<IModelContentChange> changes;
}

class _TokensChangedEvent implements IModelTokensChangedEventForBracketPairs {
  _TokensChangedEvent(this.ranges);
  @override
  final List<({int fromLineNumber, int toLineNumber})> ranges;
}

List<Object?> _rangeOut(Range r) => <Object?>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
    ];

List<Map<String, Object?>> _bracketsOut(List<BracketInfo> list) =>
    list.map((BracketInfo b) {
      return <String, Object?>{
        'range': _rangeOut(b.range),
        'nestingLevel': b.nestingLevel,
        'nestingLevelOfEqualBracketType': b.nestingLevelOfEqualBracketType,
        'isInvalid': b.isInvalid,
      };
    }).toList();

List<Map<String, Object?>> _pairsOut(
        List<BracketPairWithMinIndentationInfo> list) =>
    list.map((BracketPairWithMinIndentationInfo p) {
      return <String, Object?>{
        'range': _rangeOut(p.range),
        'opening': _rangeOut(p.openingBracketRange),
        'closing':
            p.closingBracketRange == null ? null : _rangeOut(p.closingBracketRange!),
        'nestingLevel': p.nestingLevel,
        'nestingLevelOfEqualBracketType': p.nestingLevelOfEqualBracketType,
        'min': p.minVisibleColumnIndentation,
      };
    }).toList();

Map<String, Object?>? _foundOut(IFoundBracket? f) {
  if (f == null) return null;
  final BracketKindBase info = f.bracketInfo as BracketKindBase;
  return <String, Object?>{
    'range': _rangeOut(f.range),
    'text': info.bracketText,
    'lang': info.languageId,
  };
}

Range _fullRange(_FakeTextModel model) => Range(1, 1, model.getLineCount(),
    model.getLineLength(model.getLineCount()) + 1);

BracketPairsTree _newTree(_FakeTextModel model) =>
    BracketPairsTree(model, (String languageId) => _resolved);

void main() {
  test('fresh model without tokens: queries + background state', () {
    final _FakeTextModel model = _FakeTextModel('{\n  [\n    x\n  ]\n}');
    final BracketPairsTree tree = _newTree(model);
    final Range full = _fullRange(model);

    expect(_bracketsOut(tree.getBracketsInRange(full, false).toArray()),
        equals(_t['fresh:bracketsAll']));
    expect(_bracketsOut(tree.getBracketsInRange(full, true).toArray()),
        equals(_t['fresh:bracketsColorized']));
    expect(_pairsOut(tree.getBracketPairsInRange(full, false).toArray()),
        equals(_t['fresh:pairs']));
    expect(_pairsOut(tree.getBracketPairsInRange(full, true).toArray()),
        equals(_t['fresh:pairsMinIndent']));
    expect(_foundOut(tree.getFirstBracketAfter(Position(2, 1))),
        equals(_t['fresh:firstAfter']));
    expect(_foundOut(tree.getFirstBracketBefore(Position(3, 5))),
        equals(_t['fresh:firstBefore']));
    expect(_foundOut(tree.getFirstBracketBefore(Position(1, 1))),
        equals(_t['fresh:firstBeforeStart']));
    expect(_foundOut(tree.getFirstBracketAfter(Position(5, 2))),
        equals(_t['fresh:firstAfterEnd']));

    int fired = 0;
    tree.onDidChange((dynamic _) {
      fired++;
    });
    tree.handleDidChangeBackgroundTokenizationState();
    expect(fired, equals(_t['fresh:backgroundInProgressFired']));
    model.tokenization.backgroundTokenizationState =
        BackgroundTokenizationState.Completed;
    tree.handleDidChangeBackgroundTokenizationState();
    tree.handleDidChangeBackgroundTokenizationState();
    expect(fired, equals(_t['fresh:backgroundCompletedFired']));
    expect(_bracketsOut(tree.getBracketsInRange(full, false).toArray()),
        equals(_t['fresh:bracketsAfterCompleted']));
  });

  test('unmatched closing bracket checks', () {
    final _FakeTextModel model = _FakeTextModel('a}b');
    final BracketPairsTree tree = _newTree(model);
    final OpeningBracketKind open = _cfg.getOpeningBracketInfo('{')!;
    expect(tree.hasUnmatchedClosingBracketAfter(Position(1, 1), open),
        equals(_t['unmatched:true']));
    expect(tree.hasUnmatchedClosingBracketAfter(Position(1, 4), open),
        equals(_t['unmatched:beforeCloser']));
    final _FakeTextModel inaccurateModel = _FakeTextModel('a}b', accurate: false);
    final BracketPairsTree inaccurateTree = _newTree(inaccurateModel);
    expect(
        inaccurateTree.hasUnmatchedClosingBracketAfter(
            Position(1, 1), open),
        equals(_t['unmatched:inaccurate']));
    final OpeningBracketKind missing =
        OpeningBracketKind(_cfg, 'x', <ClosingBracketKind>{});
    expect(tree.hasUnmatchedClosingBracketAfter(Position(1, 1), missing),
        equals(_t['unmatched:missingToken']));
  });

  test('tokenized model already completed', () {
    final _FakeTextModel model =
        _FakeTextModel('{a}', hasTokens: true, backgroundTokenizationState:
            BackgroundTokenizationState.Completed);
    final BracketPairsTree tree = _newTree(model);
    final Range full = _fullRange(model);
    expect(_bracketsOut(tree.getBracketsInRange(full, false).toArray()),
        equals(_t['completed:brackets']));
    expect(_pairsOut(tree.getBracketPairsInRange(full, true).toArray()),
        equals(_t['completed:pairs']));
    expect(_foundOut(tree.getFirstBracketAfter(Position(1, 2))),
        equals(_t['completed:firstAfter']));
  });

  test('tokenized model still tokenizing fires on completion', () {
    final _FakeTextModel model = _FakeTextModel('()',
        hasTokens: true,
        backgroundTokenizationState: BackgroundTokenizationState.InProgress);
    final BracketPairsTree tree = _newTree(model);
    int fired = 0;
    tree.onDidChange((dynamic _) {
      fired++;
    });
    expect(_bracketsOut(tree.getBracketsInRange(_fullRange(model), false).toArray()),
        equals(_t['inprogress:brackets']));
    model.tokenization.backgroundTokenizationState =
        BackgroundTokenizationState.Completed;
    tree.handleDidChangeBackgroundTokenizationState();
    tree.handleDidChangeBackgroundTokenizationState();
    expect(fired, equals(_t['inprogress:fired']));
  });

  test('language change bookkeeping', () {
    final _FakeTextModel model = _FakeTextModel('{}');
    final BracketPairsTree tree = _newTree(model);
    expect(tree.didLanguageChange('ts'), equals(_t['lang:before']));
    tree.getBracketsInRange(_fullRange(model), false).toArray();
    expect(tree.didLanguageChange('ts'), equals(_t['lang:afterUse']));
    expect(tree.didLanguageChange('json'), equals(_t['lang:other']));
  });

  test('token range event on a completed model', () {
    final _FakeTextModel model = _FakeTextModel('{a}',
        hasTokens: true,
        backgroundTokenizationState: BackgroundTokenizationState.Completed);
    final BracketPairsTree tree = _newTree(model);
    int fired = 0;
    tree.onDidChange((dynamic _) {
      fired++;
    });
    tree.handleDidChangeTokens(_TokensChangedEvent(
        <({int fromLineNumber, int toLineNumber})>[
      (fromLineNumber: 1, toLineNumber: 1)
    ]));
    expect(fired, equals(_t['tokens:fired']));
    expect(_bracketsOut(tree.getBracketsInRange(_fullRange(model), false).toArray()),
        equals(_t['tokens:brackets']));
  });

  test('content change is lazily queued and flushed by a query', () {
    final _FakeTextModel model = _FakeTextModel('a',
        hasTokens: true,
        backgroundTokenizationState: BackgroundTokenizationState.Completed);
    final BracketPairsTree tree = _newTree(model);
    expect(_bracketsOut(tree.getBracketsInRange(_fullRange(model), false).toArray()),
        equals(_t['content:before']));
    model.setValue('{a');
    tree.handleContentChanged(_ContentChangedEvent(<IModelContentChange>[
      _ContentChange(Range(1, 1, 1, 1), '{')
    ]));
    expect(_bracketsOut(tree.getBracketsInRange(_fullRange(model), false).toArray()),
        equals(_t['content:after']));
    expect(_pairsOut(tree.getBracketPairsInRange(_fullRange(model), false).toArray()),
        equals(_t['content:pairs']));
  });
}