import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/language/auto_closing.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';

const List<CharacterPair> _pairs = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair("'", "'"),
  CharacterPair('"', '"'),
];

/// [line] is the content before typing, [caret] the 0-based offset in it.
///
/// [shouldAutoCloseBefore] defaults to the `CursorConfiguration` predicates
/// for [mode] (`_getShouldAutoClose`, `cursorCommon.ts:203-219`): `always` /
/// `never`, the `' '` / `'\t'` `beforeWhitespace` predicate and the upstream
/// built-in `languageDefined` sets (`characterPair.ts:10-12`).
bool _check(
  CharacterPair pair,
  String line,
  int caret, {
  MonacoAutoClosingBehavior mode = MonacoAutoClosingBehavior.languageDefined,
  String after = '',
  bool Function(String ch)? shouldAutoCloseBefore,
  String wordSeparators = '`~!@#\$%^&*()-=+[{]}\\|;:\'",.<>/?',
  bool checkBracketBalance = true,
}) {
  final bool forQuotes = isQuote(
    pair.open.isEmpty ? '' : pair.open.substring(pair.open.length - 1),
  );
  return shouldAutoClosePair(
    pair: pair,
    lineContent: line,
    caretOffsetInLine: caret,
    pairs: _pairs,
    mode: mode,
    shouldAutoCloseBefore:
        shouldAutoCloseBefore ??
        switch (mode) {
          MonacoAutoClosingBehavior.always => (String _) => true,
          MonacoAutoClosingBehavior.never => (String _) => false,
          MonacoAutoClosingBehavior.beforeWhitespace => (
            String ch,
          ) => ch == ' ' || ch == '\t',
          MonacoAutoClosingBehavior.languageDefined =>
            (String ch) =>
                (forQuotes
                        ? kAutoCloseBeforeLanguageDefinedQuotes
                        : kAutoCloseBeforeLanguageDefinedBrackets)
                    .contains(ch),
        },
    wordSeparators: wordSeparators,
    textAfterCaret: line.substring(caret) + after,
    checkBracketBalance: checkBracketBalance,
  );
}

void main() {
  group('shouldAutoClosePair', () {
    test('closes a quote after whitespace and at the start of the line', () {
      expect(_check(const CharacterPair("'", "'"), '', 0), isTrue);
      expect(_check(const CharacterPair("'", "'"), ' ', 1), isTrue);
    });

    test('does not close a quote after a word character', () {
      expect(_check(const CharacterPair("'", "'"), 'don', 3), isFalse);
      expect(_check(const CharacterPair('"', '"'), 'don', 3), isFalse);
    });

    test('always mode ignores the word-character guard', () {
      expect(
        _check(
          const CharacterPair("'", "'"),
          'don',
          3,
          mode: MonacoAutoClosingBehavior.always,
        ),
        isTrue,
      );
    });

    test('requires an allowed character after the caret', () {
      expect(_check(const CharacterPair('(', ')'), 'ab', 1), isFalse);
      expect(_check(const CharacterPair('(', ')'), 'a b', 1), isTrue);
      expect(_check(const CharacterPair('(', ')'), 'a]', 1), isTrue);
    });

    test('declines when an unmatched closer follows the caret', () {
      expect(
        _check(
          const CharacterPair('(', ')'),
          'a)',
          1,
        ),
        isFalse,
      );
      expect(
        _check(
          const CharacterPair('(', ')'),
          'a',
          1,
          after: '\nfoo()',
        ),
        isTrue,
      );
    });

    test('never mode never inserts', () {
      expect(
        _check(
          const CharacterPair('(', ')'),
          ' ',
          1,
          mode: MonacoAutoClosingBehavior.never,
        ),
        isFalse,
      );
    });

    test('beforeWhitespace only applies before whitespace', () {
      expect(
        _check(
          const CharacterPair('(', ')'),
          'ab',
          1,
          mode: MonacoAutoClosingBehavior.beforeWhitespace,
        ),
        isFalse,
      );
      expect(
        _check(
          const CharacterPair('(', ')'),
          'a b',
          1,
          mode: MonacoAutoClosingBehavior.beforeWhitespace,
        ),
        isTrue,
      );
    });

    test('language autoCloseBefore is applied through the supplied predicate', () {
      bool languageDefined(String ch) => 'xy'.contains(ch);

      // The configured set replaces the built-in default sets for brackets
      // and quotes (`characterPair.ts:34-35`).
      expect(
        _check(
          const CharacterPair('(', ')'),
          'ax',
          1,
          shouldAutoCloseBefore: languageDefined,
        ),
        isTrue,
      );
      expect(
        _check(
          const CharacterPair('(', ')'),
          'a]',
          1,
          shouldAutoCloseBefore: languageDefined,
        ),
        isFalse,
      );
      expect(
        _check(
          const CharacterPair("'", "'"),
          'x',
          0,
          shouldAutoCloseBefore: languageDefined,
        ),
        isTrue,
      );
      expect(
        _check(
          const CharacterPair("'", "'"),
          ']',
          0,
          shouldAutoCloseBefore: languageDefined,
        ),
        isFalse,
      );
      // The same `languageDefined` set backs the comment predicate
      // (`CursorConfiguration.shouldAutoCloseBefore.comment`); a block-comment
      // pair has `checkBracketBalance == false`.
      expect(
        _check(
          const CharacterPair('/*', '*/'),
          '/x',
          1,
          shouldAutoCloseBefore: languageDefined,
          checkBracketBalance: false,
        ),
        isTrue,
      );
      expect(
        _check(
          const CharacterPair('/*', '*/'),
          '/]',
          1,
          shouldAutoCloseBefore: languageDefined,
          checkBracketBalance: false,
        ),
        isFalse,
      );
    });

    test('beforeText is tested against the line before the caret plus ch', () {
      const CharacterPair bracket = CharacterPair(
        '[',
        ']',
        beforeText: r'^foo\[',
      );
      expect(_check(bracket, 'foo', 3), isTrue);
      // `^foo\[` does not match a prefix with leading text.
      expect(_check(bracket, 'xfoo', 4), isFalse);
      // The current prefix plus the typed character must match.
      expect(_check(bracket, 'foo', 2), isFalse);
      // No beforeText configured: always matches.
      expect(_check(const CharacterPair('[', ']'), 'xfoo', 4), isTrue);
    });

    test('wordSeparators drive the quote guard', () {
      const CharacterPair quote = CharacterPair("'", "'");
      expect(_check(quote, 'don', 3), isFalse);
      // With `n` at the end of the line being a separator, the quote may
      // auto-close. This is the option `CursorConfiguration.wordSeparators`
      // holds.
      expect(_check(quote, 'don', 3, wordSeparators: 'n'), isTrue);
      // Upstream only guards `'` and `"`, not backticks
      // (`cursorTypeEditOperations.ts:289-297`).
      expect(_check(const CharacterPair('`', '`'), 'don', 3), isTrue);
    });

    test(
      'checkBracketBalance skips the unmatched-closer guard for comments',
      () {
        const CharacterPair comment = CharacterPair('/*', '*/');
        expect(_check(comment, 'a', 1, after: '*/'), isFalse);
        // A block-comment pair is not a bracket (`shouldCheckBracketBalance`
        // is false upstream); the unmatched `*/` does not veto auto-closing.
        expect(
          _check(comment, 'a', 1, after: '*/', checkBracketBalance: false),
          isTrue,
        );
      },
    );
  });
}
