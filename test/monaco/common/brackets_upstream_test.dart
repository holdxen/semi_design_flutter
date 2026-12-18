// Upstream: `src/vs/editor/test/common/model/bracketPairColorizer/brackets.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/textbuffer/bracket_tokens.dart`
// (`BracketTokens` / `LanguageAgnosticBracketTokens`, ported from
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/brackets.ts`).
//
// Every expected entry (text, length, kind, bracketId, bracketIds) is copied
// verbatim from the upstream `bracketsExpected` table, and the upstream helper
// `tokenToObject(brackets.getToken(x.text, languageId), x.text)` is reproduced
// as [_tokenToObject] so both the lookup *and* the resulting token shape are
// asserted.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * Upstream registers the language through `TestLanguageConfigurationService`
//    (`languageConfigService.register(languageId, { brackets })`); the Dart port
//    hands the same `brackets` list to
//    `BracketTokens.createFromConfiguration(configuration, languageId)` through
//    the `LanguageAgnosticBracketTokens(getLanguageConfiguration)` constructor,
//    which is the same "lookup by language id, cached per language" surface the
//    upstream constructor takes.
//  * Upstream `DenseKeyProvider<string>` + `SmallImmutableSet` produce numeric
//    ids that are converted back with `getKey`/`getImmutableSet`; the Dart port
//    keeps the provider strings as ids directly, so `bracketId` / `bracketIds`
//    below are the same `` `${languageId}:::${bracketText}` `` values.
//  * Upstream `Length` for a bracket is `toLength(0, text.length)`; the Dart
//    `BracketToken.length` is that column count.
//  * Upstream `TokenKind.ClosingBracket/OpeningBracket/Text` ->
//    `BracketTokenKind.closingBracket/openingBracket/text`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/bracket_tokens.dart';

/// Upstream `tokenToObject(token, text)` — also covers `token === undefined`.
Object? _tokenToObject(BracketToken? token, String text) {
  if (token == null) return null;
  return <String, Object?>{
    'text': text,
    'length': token.length,
    'bracketId': token.bracketId,
    'bracketIds': token.bracketIds,
    'kind': switch (token.kind) {
      BracketTokenKind.closingBracket => 'ClosingBracket',
      BracketTokenKind.openingBracket => 'OpeningBracket',
      BracketTokenKind.text => 'Text',
    },
  };
}

void main() {
  // ---------------------------------------------------------------------------
  // Upstream: suite('Bracket Pair Colorizer - Brackets')
  // ---------------------------------------------------------------------------

  test('Basic', () {
    const String languageId = 'testMode1';

    // Upstream `languageConfigService.register(languageId, { brackets: [...] })`.
    const LanguageConfiguration configuration = LanguageConfiguration(
      brackets: <CharacterPair>[
        CharacterPair('{', '}'), CharacterPair('[', ']'), CharacterPair('(', ')'),
        // Verilog
        CharacterPair('begin', 'end'),
        CharacterPair('case', 'endcase'),
        CharacterPair('casez', 'endcase'),
        // LaTeX Parentheses
        CharacterPair('\\left(', '\\right)'),
        CharacterPair('\\left(', '\\right.'),
        CharacterPair('\\left.', '\\right)'),
        // LaTeX Brackets
        CharacterPair('\\left[', '\\right]'),
        CharacterPair('\\left[', '\\right.'),
        CharacterPair('\\left.', '\\right]'),
      ],
    );

    final LanguageAgnosticBracketTokens brackets = LanguageAgnosticBracketTokens(
      (String languageId) => configuration,
    );

    // Upstream helpers `getKey(x)` / `getImmutableSet([...])`.
    String getKey(String value) => '$languageId:::$value';
    List<String> getImmutableSet(List<String> elements) =>
        <String>[for (final String x in elements) '$languageId:::$x'];

    final List<Map<String, Object?>> bracketsExpected = <Map<String, Object?>>[
      <String, Object?>{
        'text': '{',
        'length': 1,
        'kind': 'OpeningBracket',
        'bracketId': getKey('{'),
        'bracketIds': getImmutableSet(<String>['{']),
      },
      <String, Object?>{
        'text': '[',
        'length': 1,
        'kind': 'OpeningBracket',
        'bracketId': getKey('['),
        'bracketIds': getImmutableSet(<String>['[']),
      },
      <String, Object?>{
        'text': '(',
        'length': 1,
        'kind': 'OpeningBracket',
        'bracketId': getKey('('),
        'bracketIds': getImmutableSet(<String>['(']),
      },
      <String, Object?>{
        'text': 'begin',
        'length': 5,
        'kind': 'OpeningBracket',
        'bracketId': getKey('begin'),
        'bracketIds': getImmutableSet(<String>['begin']),
      },
      <String, Object?>{
        'text': 'case',
        'length': 4,
        'kind': 'OpeningBracket',
        'bracketId': getKey('case'),
        'bracketIds': getImmutableSet(<String>['case']),
      },
      <String, Object?>{
        'text': 'casez',
        'length': 5,
        'kind': 'OpeningBracket',
        'bracketId': getKey('casez'),
        'bracketIds': getImmutableSet(<String>['casez']),
      },
      <String, Object?>{
        'text': '\\left(',
        'length': 6,
        'kind': 'OpeningBracket',
        'bracketId': getKey('\\left('),
        'bracketIds': getImmutableSet(<String>['\\left(']),
      },
      <String, Object?>{
        'text': '\\left.',
        'length': 6,
        'kind': 'OpeningBracket',
        'bracketId': getKey('\\left.'),
        'bracketIds': getImmutableSet(<String>['\\left.']),
      },
      <String, Object?>{
        'text': '\\left[',
        'length': 6,
        'kind': 'OpeningBracket',
        'bracketId': getKey('\\left['),
        'bracketIds': getImmutableSet(<String>['\\left[']),
      },

      <String, Object?>{
        'text': '}',
        'length': 1,
        'kind': 'ClosingBracket',
        'bracketId': getKey('{'),
        'bracketIds': getImmutableSet(<String>['{']),
      },
      <String, Object?>{
        'text': ']',
        'length': 1,
        'kind': 'ClosingBracket',
        'bracketId': getKey('['),
        'bracketIds': getImmutableSet(<String>['[']),
      },
      <String, Object?>{
        'text': ')',
        'length': 1,
        'kind': 'ClosingBracket',
        'bracketId': getKey('('),
        'bracketIds': getImmutableSet(<String>['(']),
      },
      <String, Object?>{
        'text': 'end',
        'length': 3,
        'kind': 'ClosingBracket',
        'bracketId': getKey('begin'),
        'bracketIds': getImmutableSet(<String>['begin']),
      },
      <String, Object?>{
        'text': 'endcase',
        'length': 7,
        'kind': 'ClosingBracket',
        'bracketId': getKey('case'),
        'bracketIds': getImmutableSet(<String>['case', 'casez']),
      },
      <String, Object?>{
        'text': '\\right)',
        'length': 7,
        'kind': 'ClosingBracket',
        'bracketId': getKey('\\left('),
        'bracketIds': getImmutableSet(<String>['\\left(', '\\left.']),
      },
      <String, Object?>{
        'text': '\\right.',
        'length': 7,
        'kind': 'ClosingBracket',
        'bracketId': getKey('\\left('),
        'bracketIds': getImmutableSet(<String>['\\left(', '\\left[']),
      },
      <String, Object?>{
        'text': '\\right]',
        'length': 7,
        'kind': 'ClosingBracket',
        'bracketId': getKey('\\left['),
        'bracketIds': getImmutableSet(<String>['\\left[', '\\left.']),
      },
    ];

    final List<Object?> bracketsActual = <Object?>[
      for (final Map<String, Object?> expected in bracketsExpected)
        _tokenToObject(
          brackets.getToken(expected['text']! as String, languageId),
          expected['text']! as String,
        ),
    ];

    expect(bracketsActual, bracketsExpected);
  });
}
