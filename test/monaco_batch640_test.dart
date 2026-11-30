// 1:1 replay of textModelBracketPairs.ts.
// Truth: tool/ts2dart/_batch640_truth.cjs -> batch640_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show
        ClosingBracketKind,
        LanguageBracketsConfiguration,
        OpeningBracketKind;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_bracket_pairs.dart'
    show
        BracketInfo,
        BracketPairInfo,
        BracketPairWithMinIndentationInfo,
        PairAstNodeForBracketInfo,
        BracketAstNodeInfoForBracketPairs;

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch640_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();
List<Object?> _c(int i) => (_cases[i] as List).cast<Object?>();

final LanguageBracketsConfiguration _config =
    LanguageBracketsConfiguration('x', LanguageConfiguration());
final OpeningBracketKind _open =
    OpeningBracketKind(_config, '{', <ClosingBracketKind>{});
final ClosingBracketKind _close =
    ClosingBracketKind(_config, '}', <OpeningBracketKind>{}, <OpeningBracketKind>{});

void main() {
  final Range r1 = Range(1, 1, 1, 2);
  final Range r2 = Range(1, 5, 1, 6);
  final Range r3 = Range(2, 1, 2, 2);
  final PairAstNodeForBracketInfo node = PairAstNodeForBracketInfo(
    BracketAstNodeInfoForBracketPairs(_open),
    BracketAstNodeInfoForBracketPairs(_close),
  );

  group('textModelBracketPairs.ts (1:1 truth replay)', () {
    test('bracketInfo', () {
      final BracketInfo bi = BracketInfo(r1, 0, 0, false);
      expect(
          jsonEncode(<Object?>[
            bi.range.toString(),
            bi.nestingLevel,
            bi.nestingLevelOfEqualBracketType,
            bi.isInvalid,
          ]),
          jsonEncode(_c(0)[1]));
    });
    test('pairInfo', () {
      final BracketPairInfo bpi = BracketPairInfo(r2, r1, r3, 1, 2, node);
      expect(
          jsonEncode(<Object?>[
            bpi.range.toString(),
            bpi.openingBracketRange.toString(),
            bpi.closingBracketRange.toString(),
            bpi.nestingLevel,
            bpi.nestingLevelOfEqualBracketType,
            bpi.openingBracketInfo.bracketText,
            bpi.closingBracketInfo!.bracketText,
          ]),
          jsonEncode(_c(1)[1]));
    });
    test('pairInfoNoClose', () {
      final BracketPairInfo bpi = BracketPairInfo(
          r2, r1, null, 0, 1, PairAstNodeForBracketInfo(BracketAstNodeInfoForBracketPairs(_open)));
      expect(jsonEncode(<Object?>[bpi.closingBracketRange, bpi.closingBracketInfo]),
          jsonEncode(_c(2)[1]));
    });
    test('withMin', () {
      final BracketPairWithMinIndentationInfo w =
          BracketPairWithMinIndentationInfo(r2, r1, r3, 3, 4, node, 7);
      expect(
          jsonEncode(<Object?>[
            w.range.toString(),
            w.nestingLevel,
            w.nestingLevelOfEqualBracketType,
            w.minVisibleColumnIndentation,
            w.openingBracketInfo.bracketText,
          ]),
          jsonEncode(_c(3)[1]));
    });
  });
}
