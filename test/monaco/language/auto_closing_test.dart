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
bool _check(
  CharacterPair pair,
  String line,
  int caret, {
  MonacoAutoClosingBehavior mode = MonacoAutoClosingBehavior.languageDefined,
  String after = '',
}) {
  return shouldAutoClosePair(
    pair: pair,
    lineContent: line,
    caretOffsetInLine: caret,
    pairs: _pairs,
    mode: mode,
    wordSeparators: '`~!@#\$%^&*()-=+[{]}\\|;:\'",.<>/?',
    textAfterCaret: line.substring(caret) + after,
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
  });
}
