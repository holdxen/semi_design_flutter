// 1:1 replay of bracketPairsTextModelPart/bracketPairsImpl.ts:
// BracketPairsTextModelPart over a fake TextModel. Covers the AST path
// (brackets/pairs/minIndentation, matchUp/matchBracket/enclosing/prev/next,
// unmatched check), onDidChange fire accounting and config-change handling,
// the oversized-document empty result, and the legacy bracket-matching
// fallback (match up/bracket/enclosing/prev/next). Truth:
// tool/ts2dart/_batch668_truth.cjs -> batch668_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show LanguageConfigurationServiceChangeEvent, ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show BracketKindBase;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_impl.dart'
    show
        BracketPairsLanguageConfigurationService,
        BracketPairsTextModel,
        BracketPairsTextModelPart,
        IModelLanguageChangedEvent,
        IModelOptionsChangedEvent;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show IEditorOptionsForAst;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/bracket_pairs_tree.dart'
    show BracketPairsTreeTokenization;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_bracket_pairs.dart'
    show BracketInfo, BracketPairWithMinIndentationInfo, IFoundBracket;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, IViewLineTokens, LineTokens;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch668_truth.json').readAsStringSync())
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

class _FakeLanguageService implements BracketPairsLanguageConfigurationService {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _resolved;
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => languageId == 'ts' ? 1 : 2;
  @override
  String decodeLanguageId(int languageId) => languageId == 1 ? 'ts' : 'other';
}

final _Codec _codec = _Codec();

class _Options implements IEditorOptionsForAst {
  @override
  int get tabSize => 4;
}

class _Marker implements IModelOptionsChangedEvent, IModelLanguageChangedEvent {}

class _FakeTokenization implements BracketPairsTreeTokenization {
  _FakeTokenization(this._model);
  final _FakeTextModel _model;
  @override
  bool get hasTokens => false;
  @override
  int get backgroundTokenizationState => 2;
  @override
  bool hasAccurateTokensForLine(int lineNumber) => true;
  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      LineTokens.createFromTextAndMetadata(
          <({String text, int metadata})>[
            (text: _model.lines[lineNumber - 1], metadata: 1)
          ],
          _codec);
}

class _FakeTextModel implements BracketPairsTextModel {
  _FakeTextModel(String value, {int? valueLength})
      : lines = value.split('\n'),
        _valueLengthOverride = valueLength {
    tokenization = _FakeTokenization(this);
  }

  List<String> lines;
  final int? _valueLengthOverride;
  @override
  late final _FakeTokenization tokenization;

  @override
  String getValue() => lines.join('\n');
  void setValue(String value) => lines = value.split('\n');

  @override
  int getValueLength() =>
      _valueLengthOverride ?? getValue().length;

  @override
  int getLineCount() => lines.length;

  @override
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;

  @override
  String getLanguageId() => 'ts';

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'ts';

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

  @override
  Position validatePosition(IPosition p) {
    final int line =
        p.lineNumber < 1 ? 1 : (p.lineNumber > lines.length ? lines.length : p.lineNumber);
    final int maxCol = lines[line - 1].length + 1;
    final int col = p.column < 1 ? 1 : (p.column > maxCol ? maxCol : p.column);
    return Position(line, col);
  }

  @override
  String getValueInRange(Range r) {
    if (r.startLineNumber == r.endLineNumber) {
      return lines[r.startLineNumber - 1]
          .substring(r.startColumn - 1, r.endColumn - 1);
    }
    final List<String> parts = <String>[
      lines[r.startLineNumber - 1].substring(r.startColumn - 1)
    ];
    for (int l = r.startLineNumber + 1; l < r.endLineNumber; l++) {
      parts.add(lines[l - 1]);
    }
    parts.add(lines[r.endLineNumber - 1].substring(0, r.endColumn - 1));
    return parts.join('\n');
  }
}

Range _fullRange(_FakeTextModel m) => Range(
    1, 1, m.getLineCount(), m.getLineLength(m.getLineCount()) + 1);

List<Object?>? _rangeOut(Range? r) => r == null
    ? null
    : <Object?>[r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];

List<Map<String, Object?>> _bracketsOut(List<BracketInfo> list) => list
    .map((BracketInfo b) => <String, Object?>{
          'range': _rangeOut(b.range),
          'nestingLevel': b.nestingLevel,
          'nestingLevelOfEqualBracketType': b.nestingLevelOfEqualBracketType,
          'isInvalid': b.isInvalid,
        })
    .toList();

List<Map<String, Object?>> _pairsOut(
        List<BracketPairWithMinIndentationInfo> list) =>
    list
        .map((BracketPairWithMinIndentationInfo p) => <String, Object?>{
              'range': _rangeOut(p.range),
              'opening': _rangeOut(p.openingBracketRange),
              'closing': _rangeOut(p.closingBracketRange),
              'nestingLevel': p.nestingLevel,
              'nestingLevelOfEqualBracketType':
                  p.nestingLevelOfEqualBracketType,
              'min': p.minVisibleColumnIndentation,
            })
        .toList();

Map<String, Object?>? _foundOut(IFoundBracket? f) {
  if (f == null) return null;
  final BracketKindBase info = f.bracketInfo as BracketKindBase;
  return <String, Object?>{
    'range': _rangeOut(f.range),
    'text': info.bracketText,
    'lang': info.languageId,
  };
}

List<Object?>? _pairListOut(List<Range>? r) =>
    r?.map((Range x) => _rangeOut(x)).toList();

void main() {
  test('AST path: queries, events and config changes', () {
    final _FakeTextModel model = _FakeTextModel('{a}');
    final BracketPairsTextModelPart part =
        BracketPairsTextModelPart(model, _FakeLanguageService());
    int fired = 0;
    part.onDidChange((dynamic _) {
      fired++;
    });

    expect(_bracketsOut(part.getBracketsInRange(_fullRange(model)).toArray()),
        equals(_t['ast:bracketsInitial']));
    expect(fired, equals(_t['ast:firedAfterCreate']));
    expect(
        _pairsOut(part
            .getBracketPairsInRange(_fullRange(model))
            .toArray()
            .cast<BracketPairWithMinIndentationInfo>()),
        equals(_t['ast:pairs']));
    expect(
        _pairsOut(part
            .getBracketPairsInRangeWithMinIndentation(_fullRange(model))
            .toArray()),
        equals(_t['ast:pairsMin']));
    expect(_rangeOut(part.findMatchingBracketUp('}', Position(1, 2))),
        equals(_t['ast:matchUpClose']));
    expect(_rangeOut(part.findMatchingBracketUp('x', Position(1, 2))),
        equals(_t['ast:matchUpUnknown']));
    expect(_pairListOut(part.matchBracket(Position(1, 1))),
        equals(_t['ast:matchBracketOpening']));
    expect(_pairListOut(part.matchBracket(Position(1, 2))),
        equals(_t['ast:matchBracketInside']));
    expect(_pairListOut(part.findEnclosingBrackets(Position(1, 2))),
        equals(_t['ast:enclosing']));
    expect(_foundOut(part.findPrevBracket(Position(1, 2))),
        equals(_t['ast:prevBracket']));
    expect(_foundOut(part.findNextBracket(Position(1, 2))),
        equals(_t['ast:nextBracket']));
    expect(part.hasUnmatchedClosingBracketAfter(Position(1, 1), '{'),
        equals(_t['ast:unmatchedFalse']));

    final int before = fired;
    part.handleDidChangeOptions(_Marker());
    expect(fired - before, equals(_t['ast:firedOptions']));
    part.handleDidChangeLanguage(_Marker());
    expect(fired - before, equals(_t['ast:firedLanguage']));
    final int f2 = fired;
    part.handleLanguageConfigurationServiceChange(
        LanguageConfigurationServiceChangeEvent(null));
    expect(fired - f2, equals(_t['ast:firedConfigNull']));
    final int f3 = fired;
    part.handleLanguageConfigurationServiceChange(
        LanguageConfigurationServiceChangeEvent('json'));
    expect(fired - f3, equals(_t['ast:firedConfigOther']));
    final int f4 = fired;
    part.handleLanguageConfigurationServiceChange(
        LanguageConfigurationServiceChangeEvent('ts'));
    expect(fired - f4, equals(_t['ast:firedConfigTs']));
  });

  test('oversized document disables AST bracket results', () {
    final _FakeTextModel model =
        _FakeTextModel('{a}', valueLength: 50000 * 100 + 1);
    final BracketPairsTextModelPart part =
        BracketPairsTextModelPart(model, _FakeLanguageService());
    expect(_bracketsOut(part.getBracketsInRange(_fullRange(model)).toArray()),
        equals(_t['big:brackets']));
    expect(
        _pairsOut(part
            .getBracketPairsInRange(_fullRange(model))
            .toArray()
            .cast<BracketPairWithMinIndentationInfo>()),
        equals(_t['big:pairs']));
  });

  test('legacy bracket matching fallback', () {
    final _FakeTextModel model =
        _FakeTextModel('{[x]}', valueLength: 50000 * 100 + 1);
    final BracketPairsTextModelPart part =
        BracketPairsTextModelPart(model, _FakeLanguageService());
    expect(_rangeOut(part.findMatchingBracketUp('}', Position(1, 3))),
        equals(_t['legacy:matchUpClose']));
    expect(_pairListOut(part.matchBracket(Position(1, 3))),
        equals(_t['legacy:matchBracketInside']));
    expect(_pairListOut(part.findEnclosingBrackets(Position(1, 3))),
        equals(_t['legacy:enclosing']));
    expect(_foundOut(part.findPrevBracket(Position(1, 4))),
        equals(_t['legacy:prevBracket']));
    expect(_foundOut(part.findNextBracket(Position(1, 2))),
        equals(_t['legacy:nextBracket']));
  });
}