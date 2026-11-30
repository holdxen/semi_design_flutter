// 1:1 replay of fixBrackets.ts.
// Truth: tool/ts2dart/_batch637_truth.cjs -> batch637_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart'
    show LanguageAgnosticBracketTokens;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart'
    show DenseKeyProvider;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/fix_brackets.dart'
    show
        AstNodeKind,
        FixAstNode,
        IViewLineTokensForFix,
        ILanguageConfigurationServiceForFix,
        fixBracketsInLine,
        parseDocumentForFix;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/test_language_configuration_service.dart'
    show TestLanguageConfigurationService;

const String _languageId = 'x';

class _Tokens implements IViewLineTokensForFix {
  @override
  String getLineContent() => 'abcdef';
}

class _Service implements ILanguageConfigurationServiceForFix {
  _Service(this._inner);
  final TestLanguageConfigurationService _inner;
  @override
  getLanguageConfiguration(String languageId) =>
      _inner.getLanguageConfiguration(languageId);
}

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch637_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();

List<Object?> _c(int i) => (_cases[i] as List).cast<Object?>();

FixAstNode _node(int kind, int length,
        {FixAstNode? openingBracket,
        FixAstNode? child,
        FixAstNode? closingBracket,
        List<FixAstNode> children = const <FixAstNode>[],
        String? languageId,
        Object? bracketIds}) =>
    FixAstNode(kind, length,
        openingBracket: openingBracket,
        child: child,
        closingBracket: closingBracket,
        children: children,
        languageId: languageId,
        bracketIds: bracketIds);

void main() {
  final TestLanguageConfigurationService inner = TestLanguageConfigurationService();
  inner.registerConfiguration(
      _languageId,
      LanguageConfiguration(
          brackets: <List<String>>[<String>['[', '>']]));
  final DenseKeyProvider<String> provider = DenseKeyProvider<String>();
  final Object bracketIds = LanguageAgnosticBracketTokens(
      provider, (String l) => inner.getLanguageConfiguration(l))
      .getToken('[', _languageId)!
      .bracketIds;

  final _Service service = _Service(inner);
  final _Tokens tokens = _Tokens();

  group('fixBrackets.ts (1:1 truth replay)', () {
    for (int i = 0; i < _cases.length; i++) {
      test('${_c(i)[0]}', () {
        late final FixAstNode ast;
        switch (_c(i)[0]) {
          case 'empty':
            ast = _node(AstNodeKind.List, 0, children: <FixAstNode>[]);
            break;
          case 'text':
            ast = _node(AstNodeKind.List, 6,
                children: <FixAstNode>[_node(AstNodeKind.Text, 6)]);
            break;
          case 'list':
            ast = _node(AstNodeKind.List, 6,
                children: <FixAstNode>[
                  _node(AstNodeKind.Text, 2),
                  _node(AstNodeKind.Text, 4),
                ]);
            break;
          case 'unexpected':
            ast = _node(AstNodeKind.List, 6,
                children: <FixAstNode>[
                  _node(AstNodeKind.UnexpectedClosingBracket, 1),
                  _node(AstNodeKind.Text, 5),
                ]);
            break;
          case 'pair':
            ast = _node(AstNodeKind.List, 6,
                children: <FixAstNode>[
                  _node(AstNodeKind.Pair, 6,
                      openingBracket: _node(AstNodeKind.Bracket, 1,
                          languageId: _languageId, bracketIds: bracketIds),
                      child: _node(AstNodeKind.Text, 4),
                      closingBracket: _node(AstNodeKind.Bracket, 1)),
                ]);
            break;
          case 'pairMissingClose':
            ast = _node(AstNodeKind.List, 5,
                children: <FixAstNode>[
                  _node(AstNodeKind.Pair, 5,
                      openingBracket: _node(AstNodeKind.Bracket, 1,
                          languageId: _languageId, bracketIds: bracketIds),
                      child: _node(AstNodeKind.Text, 4)),
                ]);
            break;
          default:
            throw StateError('unknown case');
        }
        parseDocumentForFix =
            (Object tokenizer, List<Object> openingBrackets, Object? context, bool isInvalid) => ast;
        final String actual = fixBracketsInLine(tokens, service);
        expect(actual, _c(i)[1]);
      });
    }
  });
}
