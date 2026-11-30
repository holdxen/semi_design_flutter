// 1:1 replay of bracketPairsTree/brackets.ts.
// Truth: tool/ts2dart/_batch635_truth.cjs -> batch635_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart'
    show LanguageAgnosticBracketTokens;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show DenseKeyProvider;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart'
    show TokenKind;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/test_language_configuration_service.dart'
    show TestLanguageConfigurationService;

const String _languageId = 'testMode1';
const List<List<String>> _brackets = <List<String>>[
  <String>['{', '}'],
  <String>['[', ']'],
  <String>['(', ')'],
  <String>['begin', 'end'],
  <String>['case', 'endcase'],
  <String>['casez', 'endcase'],
  <String>['\\left(', '\\right)'],
  <String>['\\left(', '\\right.'],
  <String>['\\left.', '\\right)'],
  <String>['\\left[', '\\right]'],
  <String>['\\left[', '\\right.'],
  <String>['\\left.', '\\right]'],
];

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch635_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();

List<Object?> _c(int i) => (_cases[i] as List).cast<Object?>();

LanguageAgnosticBracketTokens _create(DenseKeyProvider<String> provider,
        TestLanguageConfigurationService service) =>
    LanguageAgnosticBracketTokens(
        provider, (String l) => service.getLanguageConfiguration(l));

void main() {
  final DenseKeyProvider<String> provider = DenseKeyProvider<String>();
  final TestLanguageConfigurationService service =
      TestLanguageConfigurationService();
  service.registerConfiguration(
      _languageId, LanguageConfiguration(brackets: _brackets));
  final LanguageAgnosticBracketTokens brackets = _create(provider, service);

  group('brackets.ts (1:1 truth replay)', () {
    for (int i = 0; i < 17; i++) {
      final List<Object?> c = _c(i);
      test('token ${c[0]}', () {
        final Object? token = brackets.getToken(c[0] as String, _languageId);
        final String kind = token == null
            ? 'null'
            : <int, String>{
                TokenKind.Text: 'Text',
                TokenKind.OpeningBracket: 'OpeningBracket',
                TokenKind.ClosingBracket: 'ClosingBracket',
              }[(token as dynamic).kind as int]!;
        final List<String> ids = token == null
            ? <String>[]
            : provider.reverseLookupSet((token as dynamic).bracketIds);
        final Object? actual = <Object?>[
          c[0],
          kind,
          token == null ? null : (token as dynamic).length,
          token == null ? null : (token as dynamic).bracketId,
          ids
              .map((String x) => x.replaceFirst('$_languageId:::', ''))
              .toList()
            ..sort(),
        ];
        final String e = jsonEncode(c);
        final String a = jsonEncode(actual);
        assert(a == e, 'expected $e, got $a');
      });
    }

    test('didLanguageChange', () {
      final LanguageAgnosticBracketTokens fresh = _create(provider, service);
      final bool before = fresh.didLanguageChange(_languageId);
      fresh.getToken('{', _languageId);
      final bool after = fresh.didLanguageChange(_languageId);
      assert(jsonEncode(<Object?>[before, after]) ==
          jsonEncode(<Object?>[_c(17)[1], _c(18)[1]]));
    });

    test('regExpStr', () {
      final String actual =
          brackets.getSingleLanguageBracketTokens(_languageId).getRegExpStr()!;
      assert(actual == _c(19)[1], 'expected ${_c(19)[1]}, got $actual');
    });

    for (int i = 0; i < 6; i++) {
      final List<Object?> c = _c(20 + i);
      test('findClosing ${c[1]}', () {
        final Object? token = brackets.getToken(c[1] as String, _languageId);
        final String? actual = token == null
            ? null
            : brackets
                .getSingleLanguageBracketTokens(_languageId)
                .findClosingTokenText((token as dynamic).bracketIds);
        assert(actual == c[2], 'expected ${c[2]}, got $actual');
      });
    }
  });
}
