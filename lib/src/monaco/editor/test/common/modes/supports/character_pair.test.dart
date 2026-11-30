// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/supports/characterPair.test.ts
// @bfbf12b (127 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../common/encoded_token_attributes.dart' show StandardTokenType;
import '../../../../common/languages/supports/character_pair.dart'
    show
        CharacterPairSupport,
        IAutoClosingPair,
        IAutoClosingPairConditional,
        LanguageConfiguration;
import '../../modes_test_utils.dart' show TokenText, createFakeScopedLineTokens;

void assertEq(Object? actual, Object? expected) {
  if (actual != expected) {
    throw StateError('mismatch: $actual != $expected');
  }
}

void assertPairs(List<Object?> actual, List<Object?> expected) {
  if (actual.length != expected.length) {
    throw StateError('mismatch: $actual != $expected');
  }
  for (int i = 0; i < actual.length; i++) {
    final Object? a = actual[i];
    final Object? e = expected[i];
    if (a is! IAutoClosingPair || e is! IAutoClosingPair) {
      throw StateError('mismatch: $actual != $expected');
    }
    assertEq(a.open, e.open);
    assertEq(a.close, e.close);
  }
}

void runAll() {
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(open: 'a', close: 'b'),
        ],
      ),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[
      IAutoClosingPairConditional(open: 'a', close: 'b')
    ]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[
      IAutoClosingPairConditional(open: 'a', close: 'b')
    ]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(autoClosingPairs: <IAutoClosingPairConditional>[]),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(brackets: <List<String>>[
        <String>['a', 'b']
      ]),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[
      IAutoClosingPairConditional(open: 'a', close: 'b')
    ]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[
      IAutoClosingPairConditional(open: 'a', close: 'b')
    ]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(brackets: <List<String>>[]),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(surroundingPairs: <IAutoClosingPair>[
        IAutoClosingPair('a', 'b'),
      ]),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[
      IAutoClosingPair('a', 'b')
    ]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(surroundingPairs: <IAutoClosingPair>[]),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[]);
  }
  {
    final CharacterPairSupport characaterPairSupport = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[],
        brackets: <List<String>>[
          <String>['a', 'b']
        ],
      ),
    );
    assertPairs(characaterPairSupport.getAutoClosingPairs(), <Object?>[]);
    assertPairs(characaterPairSupport.getSurroundingPairs(), <Object?>[]);
  }

  bool testShouldAutoClose(
      CharacterPairSupport characterPairSupport, List<TokenText> line, int column) {
    final Object autoClosingPair =
        characterPairSupport.getAutoClosingPairs()[0];
    return (autoClosingPair as dynamic)
        .shouldAutoClose(createFakeScopedLineTokens(line), column) as bool;
  }

  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(
              open: '{', close: '}', notIn: <String>['string', 'comment']),
        ],
      ),
    );
    assertEq(
        testShouldAutoClose(sup, <TokenText>[], 1), true);
  }
  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(
              open: '{', close: '}', notIn: <String>['string', 'comment']),
        ],
      ),
    );
    assertEq(
        testShouldAutoClose(sup, <TokenText>[
          TokenText('do', StandardTokenType.other)
        ], 3),
        true);
  }
  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(open: '{', close: '}'),
        ],
      ),
    );
    assertEq(
        testShouldAutoClose(sup, <TokenText>[
          TokenText('do', StandardTokenType.string)
        ], 3),
        true);
  }
  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(
              open: '{', close: '}', notIn: <String>['string', 'comment']),
        ],
      ),
    );
    final List<TokenText> tokenText = <TokenText>[
      TokenText('"a"', StandardTokenType.string)
    ];
    assertEq(testShouldAutoClose(sup, tokenText, 1), false);
    assertEq(testShouldAutoClose(sup, tokenText, 2), false);
    assertEq(testShouldAutoClose(sup, tokenText, 3), false);
    assertEq(testShouldAutoClose(sup, tokenText, 4), false);
  }
  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(
              open: '{', close: '}', notIn: <String>['string', 'comment']),
        ],
      ),
    );
    final List<TokenText> tokenText = <TokenText>[
      TokenText('x=', StandardTokenType.other),
      TokenText('"a"', StandardTokenType.string),
      TokenText(';', StandardTokenType.other),
    ];
    assertEq(testShouldAutoClose(sup, tokenText, 1), true);
    assertEq(testShouldAutoClose(sup, tokenText, 2), true);
    assertEq(testShouldAutoClose(sup, tokenText, 3), true);
    assertEq(testShouldAutoClose(sup, tokenText, 4), false);
    assertEq(testShouldAutoClose(sup, tokenText, 5), false);
    assertEq(testShouldAutoClose(sup, tokenText, 6), false);
    assertEq(testShouldAutoClose(sup, tokenText, 7), true);
  }
  {
    final CharacterPairSupport sup = CharacterPairSupport(
      LanguageConfiguration(
        autoClosingPairs: <IAutoClosingPairConditional>[
          IAutoClosingPairConditional(
              open: '{', close: '}', notIn: <String>['string', 'comment']),
        ],
      ),
    );
    final List<TokenText> tokenText = <TokenText>[
      TokenText(' ', StandardTokenType.other),
      TokenText('//a', StandardTokenType.comment),
    ];
    assertEq(testShouldAutoClose(sup, tokenText, 1), true);
    assertEq(testShouldAutoClose(sup, tokenText, 2), true);
    assertEq(testShouldAutoClose(sup, tokenText, 3), false);
    assertEq(testShouldAutoClose(sup, tokenText, 4), false);
    assertEq(testShouldAutoClose(sup, tokenText, 5), false);
  }
}
