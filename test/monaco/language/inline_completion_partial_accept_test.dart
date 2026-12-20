// Upstream-derived unit tests for the chunk boundaries of partially
// accepting an inline suggestion (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/browser/model/inlineCompletionsModel.ts`):
//
// ```
// // acceptNextWord (:1021-1046)
// const wordRegExp = new RegExp(config.wordDefinition.source, ...);
// const m1 = text.match(wordRegExp);
// let acceptUntilIndexExclusive = 0;
// if (m1 && m1.index !== undefined) {
//   if (m1.index === 0) {
//     acceptUntilIndexExclusive = m1[0].length;
//   } else {
//     acceptUntilIndexExclusive = m1.index;
//   }
// } else {
//   acceptUntilIndexExclusive = text.length;
// }
//
// const wsRegExp = /\s+/g;
// const m2 = wsRegExp.exec(text);
// if (m2 && m2.index !== undefined) {
//   if (m2.index + m2[0].length < acceptUntilIndexExclusive) {
//     acceptUntilIndexExclusive = m2.index + m2[0].length;
//   }
// }
// return acceptUntilIndexExclusive;
// // acceptNextLine (:1048-1054)
// const m = text.match(/\n/);
// if (m && m.index !== undefined) { return m.index + 1; }
// return text.length;
// ```
//
// The default word definition is `DEFAULT_WORD_REGEXP`
// (`src/vs/editor/common/core/wordHelper.ts:50`, `createWordRegExp()`), the
// one a language without a `wordPattern` gets
// (`ensureValidWordDefinition`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart'
    show defaultWordPattern;
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';

/// The chunks `acceptNextWord` yields for [text]: the exclusive end index of
/// every step until the whole ghost text is consumed.
List<String> _wordChunks(String text, {String? wordPattern}) {
  final List<String> chunks = <String>[];
  String rest = text;
  while (rest.isNotEmpty) {
    final int end = inlineCompletionNextWordEnd(rest, wordPattern: wordPattern);
    chunks.add(rest.substring(0, end));
    rest = rest.substring(end);
  }
  return chunks;
}

List<String> _lineChunks(String text) {
  final List<String> chunks = <String>[];
  String rest = text;
  while (rest.isNotEmpty) {
    final int end = inlineCompletionNextLineEnd(rest);
    chunks.add(rest.substring(0, end));
    rest = rest.substring(end);
  }
  return chunks;
}

void main() {
  group('inlineCompletionNextWordEnd (acceptNextWord)', () {
    test('a leading word is accepted whole', () {
      // `inlineCompletions.test.ts` "when accepting word by word":
      // `f[oo bar]` + `acceptNextWord()` -> `foo[ bar]`.
      expect(inlineCompletionNextWordEnd('oo bar'), 2);
      expect(inlineCompletionNextWordEnd('foo'), 3);
    });

    test('leading whitespace is accepted on its own first', () {
      // `m1.index !== 0` -> the index of the first word; the whitespace run
      // ends exactly there, so the second rule does not shorten it.
      expect(inlineCompletionNextWordEnd(' foo bar'), 1);
      expect(inlineCompletionNextWordEnd('  foo bar'), 2);
      expect(inlineCompletionNextWordEnd('\n\tfoo'), 2);
      expect(_wordChunks(' foo bar'), <String>[' ', 'foo', ' ', 'bar']);
    });

    test('a whitespace run before the first word wins', () {
      // First word at index 2, but the whitespace run `[0, 1)` ends earlier:
      // `m2.index + m2[0].length < acceptUntilIndexExclusive`.
      expect(inlineCompletionNextWordEnd(' (foo)'), 1);
      expect(_wordChunks(' (foo)'), <String>[' ', '(', 'foo', ')']);
    });

    test('non-word characters before a word are one chunk', () {
      expect(inlineCompletionNextWordEnd('(foo)'), 1);
      // `).` both precede `bar`, so `m1.index` covers them together.
      expect(inlineCompletionNextWordEnd(').bar'), 2);
      expect(_wordChunks('(foo).bar'), <String>['(', 'foo', ').', 'bar']);
      expect(_wordChunks('a.b c'), <String>['a', '.', 'b', ' ', 'c']);
    });

    test('numbers follow the default word definition', () {
      // `createWordRegExp()`'s first alternative `(-?\d*\.\d\w*)` keeps a
      // signed decimal together.
      expect(_wordChunks('-3.14 x'), <String>['-3.14', ' ', 'x']);
      expect(_wordChunks('123 45'), <String>['123', ' ', '45']);
    });

    test('text without a word is accepted at once', () {
      // `else { acceptUntilIndexExclusive = text.length; }`.
      expect(inlineCompletionNextWordEnd('()()'), 4);
      expect(inlineCompletionNextWordEnd('...'), 3);
      expect(inlineCompletionNextWordEnd(''), 0);
    });

    test("the language's wordPattern decides what a word is", () {
      // `getLanguageConfiguration(langId).wordDefinition` instead of the
      // default: `#` joins the word.
      expect(
        inlineCompletionNextWordEnd('#foo bar', wordPattern: r'[\w#]+'),
        4,
      );
      expect(_wordChunks('#foo bar', wordPattern: r'[\w#]+'), <String>[
        '#foo',
        ' ',
        'bar',
      ]);
      // The default splits `#` off as a non-word chunk.
      expect(_wordChunks('#foo bar'), <String>['#', 'foo', ' ', 'bar']);
    });

    test('an empty or invalid pattern uses the default word definition', () {
      expect(
        inlineCompletionNextWordEnd(' foo', wordPattern: ''),
        inlineCompletionNextWordEnd(' foo'),
      );
      expect(inlineCompletionNextWordEnd(' foo', wordPattern: '('), 1);
      expect(defaultWordPattern, isNotEmpty);
    });
  });

  group('inlineCompletionNextLineEnd (acceptNextLine)', () {
    test('up to and including the first newline', () {
      expect(inlineCompletionNextLineEnd('foo\nbar'), 4);
      expect(_lineChunks('a\nbb\nccc'), <String>['a\n', 'bb\n', 'ccc']);
      expect(_lineChunks('a\n\nb'), <String>['a\n', '\n', 'b']);
    });

    test('text without a newline is accepted at once', () {
      expect(inlineCompletionNextLineEnd('foo bar'), 7);
      expect(inlineCompletionNextLineEnd('a\r\nb'), 3);
    });
  });
}
