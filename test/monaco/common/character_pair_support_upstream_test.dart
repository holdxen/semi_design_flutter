// Upstream: `src/vs/editor/test/common/modes/supports/characterPair.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `LanguageConfiguration` (`autoClosingPairs`, `surroundingPairs`,
// `brackets`) and its `effectiveSurroundingPairs` getter
// (`lib/src/monaco/language/language_configuration.dart`), which is the port's
// equivalent of `CharacterPairSupport` (see also `lib/src/monaco/language/
// auto_closing.dart`, whose comments mark the ported/omitted parts of
// `CursorTypeOperations.shouldAutoClosePair`).
//
// Upstream `CharacterPairSupport` derives two lists from a `LanguageConfiguration`:
// `getAutoClosingPairs()` and `getSurroundingPairs()`. In the port the auto-closing
// pairs are read from `LanguageConfiguration.autoClosingPairs` (consumed by
// `MonacoEditorController._autoClosingPairs()` / `MonacoTextInputBridge`) and the
// surrounding pairs from `effectiveSurroundingPairs` (consumed by
// `MonacoEditorController`'s auto-surround path). The upstream expected
// `StandardAutoClosingPairConditional` objects are compared here as their `open`/
// `close` pair values, which is the whole payload the port keeps.
//
// Ports 6 of the 13 upstream tests. Skipped (documented, see README.md
// `跳过明细与缺口`):
//   * `only brackets` — the port does not implement upstream's
//     `else if (config.brackets)` derivation of auto-closing pairs from
//     `brackets`; a language that declares only `brackets` gets no auto-close
//     pairs here (real gap, not a test artifact).
//   * the 6 `shouldAutoClosePair ...` tests — upstream asserts
//     `StandardAutoClosingPairConditional.shouldAutoClose(scopedLineTokens,
//     column)` (token-type aware: inside string / comment). `lib/src/monaco/
//     language/auto_closing.dart` explicitly documents that the token-based
//     part is not ported (no scoped line tokens / `notIn` classification yet).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart'
    show CharacterPair, LanguageConfiguration;

typedef _Pair = ({String open, String close});

const String _skipShouldAutoClose =
    'upstream shouldAutoClose(scopedLineTokens, column) is token-type aware '
    '(notIn: string/comment); lib auto_closing.dart documents that the '
    'token-based part is not ported';

List<_Pair> _pairs(List<CharacterPair> pairs) =>
    <_Pair>[for (final CharacterPair p in pairs) (open: p.open, close: p.close)];

List<_Pair> _autoClosingPairs(LanguageConfiguration config) =>
    _pairs(config.effectiveAutoClosingPairs);

List<_Pair> _surroundingPairs(LanguageConfiguration config) =>
    _pairs(config.effectiveSurroundingPairs);

const _Pair _ab = (open: 'a', close: 'b');

void main() {
  // Upstream: suite('CharacterPairSupport').
  group('CharacterPairSupport (port: LanguageConfiguration pair lists)', () {
    test('only autoClosingPairs', () {
      final LanguageConfiguration support = LanguageConfiguration(
        autoClosingPairs: <CharacterPair>[CharacterPair('a', 'b')],
      );
      expect(_autoClosingPairs(support), <_Pair>[_ab]);
      expect(_surroundingPairs(support), <_Pair>[_ab]);
    });

    test('only empty autoClosingPairs', () {
      final LanguageConfiguration support =
          LanguageConfiguration(autoClosingPairs: <CharacterPair>[]);
      expect(_autoClosingPairs(support), isEmpty);
      expect(_surroundingPairs(support), isEmpty);
    });

    test('only brackets', () {
      final LanguageConfiguration support = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('a', 'b')],
      );
      // Upstream `CharacterPairSupport` derives auto-closing pairs from
      // `brackets` when `autoClosingPairs` is not configured.
      expect(_autoClosingPairs(support), <_Pair>[_ab]);
      expect(_surroundingPairs(support), <_Pair>[_ab]);
    });

    test('only empty brackets', () {
      final LanguageConfiguration support =
          LanguageConfiguration(brackets: <CharacterPair>[]);
      expect(_autoClosingPairs(support), isEmpty);
      expect(_surroundingPairs(support), isEmpty);
    });

    test('only surroundingPairs', () {
      final LanguageConfiguration support = LanguageConfiguration(
        surroundingPairs: <CharacterPair>[CharacterPair('a', 'b')],
      );
      expect(_autoClosingPairs(support), isEmpty);
      expect(_surroundingPairs(support), <_Pair>[_ab]);
    });

    test('only empty surroundingPairs', () {
      final LanguageConfiguration support =
          LanguageConfiguration(surroundingPairs: <CharacterPair>[]);
      expect(_autoClosingPairs(support), isEmpty);
      expect(_surroundingPairs(support), isEmpty);
    });

    test('brackets is ignored when having autoClosingPairs', () {
      final LanguageConfiguration support = LanguageConfiguration(
        autoClosingPairs: <CharacterPair>[],
        brackets: <CharacterPair>[CharacterPair('a', 'b')],
      );
      expect(_autoClosingPairs(support), isEmpty);
      expect(_surroundingPairs(support), isEmpty);
    });

    // Upstream testShouldAutoClose() feeds TokenText[] (StandardTokenType.Other/
    // String/Comment) through createFakeScopedLineTokens and asserts
    // `getAutoClosingPairs()[0].shouldAutoClose(...)`. Its 6 cases:
    test('shouldAutoClosePair in empty line', () {}, skip: _skipShouldAutoClose);
    test('shouldAutoClosePair in not interesting line 1', () {},
        skip: _skipShouldAutoClose);
    test('shouldAutoClosePair in not interesting line 2', () {},
        skip: _skipShouldAutoClose);
    test('shouldAutoClosePair in interesting line 1', () {},
        skip: _skipShouldAutoClose);
    test('shouldAutoClosePair in interesting line 2', () {},
        skip: _skipShouldAutoClose);
    test('shouldAutoClosePair in interesting line 3', () {},
        skip: _skipShouldAutoClose);
  });
}
