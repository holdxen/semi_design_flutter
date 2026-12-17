// Behaviour matrix for the ported search layer.
//
// Covers the three things search has to get right: what counts as a match
// (case, regex, whole word), where a match lands (offsets, CRLF compensation),
// and how the scan advances (zero-length matches must not loop).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_model_search.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/word_character_classifier.dart';

PieceTreeTextBuffer bufferOf(String text) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
    ..acceptChunk(text);
  return builder.finish().create(DefaultEndOfLine.lf).textBuffer;
}

String fmt(List<FindMatch> matches) => matches
    .map((FindMatch m) =>
        '${m.range.startLineNumber}:${m.range.startColumn}'
        '-${m.range.endLineNumber}:${m.range.endColumn}')
    .join(' ');

List<FindMatch> findAll(PieceTreeTextBuffer b,
    {required String query,
    bool regex = false,
    bool matchCase = false,
    bool wholeWord = false}) {
  final SearchParams params = SearchParams(
    query,
    regex,
    matchCase,
    wholeWord ? usualWordSeparators : null,
  );
  final int lastLine = b.getLineCount();
  return TextModelSearch.findMatches(
    b,
    params,
    Range(1, 1, lastLine, b.getLineMaxColumn(lastLine)),
    false,
    limitFindCount,
  );
}

void main() {
  group('plain search', () {
    test('finds every occurrence on one line', () {
      final PieceTreeTextBuffer b = bufferOf('foo bar foo');
      expect(fmt(findAll(b, query: 'foo')), '1:1-1:4 1:9-1:12');
    });

    test('finds occurrences across lines', () {
      final PieceTreeTextBuffer b = bufferOf('foo\nbar\nfoo');
      expect(fmt(findAll(b, query: 'foo')), '1:1-1:4 3:1-3:4');
    });

    test('no match yields an empty list', () {
      expect(findAll(bufferOf('abc'), query: 'xyz'), isEmpty);
    });

    test('an empty query yields no matches', () {
      expect(findAll(bufferOf('abc'), query: ''), isEmpty);
    });

    test('case-insensitive by default, case-sensitive on request', () {
      final PieceTreeTextBuffer b = bufferOf('Foo foo FOO');
      expect(findAll(b, query: 'foo'), hasLength(3));
      expect(findAll(b, query: 'foo', matchCase: true), hasLength(1));
    });

    test('adjacent occurrences are all reported', () {
      final PieceTreeTextBuffer b = bufferOf('aaaa');
      // 'aa' at 0 and 2 (the searcher must advance past each match).
      expect(findAll(b, query: 'aa'), hasLength(2));
    });
  });

  group('whole-word search', () {
    test('filters partial hits', () {
      final PieceTreeTextBuffer b = bufferOf('cat category cat');
      expect(findAll(b, query: 'cat'), hasLength(3));
      expect(fmt(findAll(b, query: 'cat', wholeWord: true)),
          '1:1-1:4 1:14-1:17');
    });

    test('a word at the very start and end is matched', () {
      final PieceTreeTextBuffer b = bufferOf('cat');
      expect(findAll(b, query: 'cat', wholeWord: true), hasLength(1));
    });

    test('a hit next to a line break counts as a word', () {
      final PieceTreeTextBuffer b = bufferOf('cat\ndog');
      expect(findAll(b, query: 'cat', wholeWord: true), hasLength(1));
    });

    test('a hyphen is a separator, so both halves are whole words', () {
      // `-` is in `usualWordSeparators`, so `known` has boundaries on both
      // sides and *is* a whole word here.
      final PieceTreeTextBuffer b = bufferOf('well-known');
      expect(findAll(b, query: 'known', wholeWord: true), hasLength(1));
      expect(findAll(b, query: 'ell', wholeWord: true), isEmpty,
          reason: 'ell has regular characters on both sides');
    });
  });

  group('regex search', () {
    test('digit runs', () {
      final PieceTreeTextBuffer b = bufferOf('id1 id22 id333');
      final List<FindMatch> matches = findAll(b, query: r'id\d+', regex: true);
      expect(matches, hasLength(3));
      expect(matches.map((FindMatch m) => m.range.endColumn - m.range.startColumn),
          <int>[3, 4, 5]);
    });

    test('an invalid regex yields no matches instead of throwing', () {
      expect(() => findAll(bufferOf('abc'), query: '(', regex: true),
          returnsNormally);
      expect(findAll(bufferOf('abc'), query: '(', regex: true), isEmpty);
    });

    test('capture groups are exposed when requested', () {
      final PieceTreeTextBuffer b = bufferOf('key=value');
      final List<FindMatch> matches = TextModelSearch.findMatches(
        b,
        const SearchParams(r'(\w+)=(\w+)', true, false, null),
        Range(1, 1, 1, 10),
        true,
        limitFindCount,
      );
      expect(matches, hasLength(1));
      expect(matches.single.matches, <String>['key=value', 'key', 'value']);
    });

    test('multiline regex spans lines', () {
      final PieceTreeTextBuffer b = bufferOf('aaa\nbbb\nccc');
      final List<FindMatch> matches =
          findAll(b, query: r'aaa\nbbb', regex: true);
      expect(matches, hasLength(1));
      expect(matches.single.range.startLineNumber, 1);
      expect(matches.single.range.endLineNumber, 2);
    });

    test('multiline regex compensates offsets on a CRLF document', () {
      final PieceTreeTextBuffer b = bufferOf('aaa\r\nbbb');
      final List<FindMatch> matches =
          findAll(b, query: r'aaa\nbbb', regex: true);
      expect(matches, hasLength(1));
      expect(matches.single.range.startColumn, 1);
      expect(matches.single.range.endLineNumber, 2);
      expect(matches.single.range.endColumn, 4);
    });

    test('a zero-length pattern does not loop forever', () {
      final PieceTreeTextBuffer b = bufferOf('abc');
      // `a*` matches empty at every position; the searcher must advance.
      final List<FindMatch> matches = findAll(b, query: r'a*', regex: true);
      expect(matches, isNotEmpty);
      expect(matches.length, lessThan(100));
    });

    test('anchors and word boundaries keep whole-line context', () {
      // Upstream expectations captured from the real TextModel runtime
      // (`upstream_text_model_reference.json`: "line-start anchored regex keeps
      // line context" and "word boundary regex keeps preceding context").
      // A substring-based scan would let `^` match at the cursor and `\b` match
      // after a word character.
      final PieceTreeTextBuffer anchored = bufferOf('abc\ndef\nabc');
      expect(fmt(findAll(anchored, query: r'^a', regex: true)),
          '1:1-1:2 3:1-3:2');

      final PieceTreeTextBuffer boundary = bufferOf('xabc abc\nabc');
      expect(fmt(findAll(boundary, query: r'\babc', regex: true)),
          '1:6-1:9 2:1-2:4');
    });
  });

  group('findNextMatch', () {
    test('finds the next hit after the caret', () {
      final PieceTreeTextBuffer b = bufferOf('foo foo foo');
      final FindMatch? m = TextModelSearch.findNextMatch(
        b,
        const SearchParams('foo', false, false, null),
        const Position(1, 2),
        false,
      );
      expect(m, isNotNull);
      expect(m!.range.startColumn, 5);
    });

    test('wraps to the top when past the last hit', () {
      final PieceTreeTextBuffer b = bufferOf('foo foo');
      final FindMatch? m = TextModelSearch.findNextMatch(
        b,
        const SearchParams('foo', false, false, null),
        const Position(1, 8),
        false,
      );
      expect(m, isNotNull);
      expect(m!.range.startColumn, 1, reason: 'wrapped around');
    });

    test('returns null when there is no hit at all', () {
      final FindMatch? m = TextModelSearch.findNextMatch(
        bufferOf('abc'),
        const SearchParams('zzz', false, false, null),
        const Position(1, 1),
        false,
      );
      expect(m, isNull);
    });

    test('scans later lines', () {
      final PieceTreeTextBuffer b = bufferOf('aaa\nbbb\nccc');
      final FindMatch? m = TextModelSearch.findNextMatch(
        b,
        const SearchParams('ccc', false, false, null),
        const Position(1, 1),
        false,
      );
      expect(m, isNotNull);
      expect(m!.range.startLineNumber, 3);
    });
  });

  group('findPreviousMatch', () {
    test('finds the hit before the caret', () {
      final PieceTreeTextBuffer b = bufferOf('foo foo foo');
      final FindMatch? m = TextModelSearch.findPreviousMatch(
        b,
        const SearchParams('foo', false, false, null),
        const Position(1, 12),
        false,
      );
      expect(m, isNotNull);
      expect(m!.range.startColumn, 9);
    });

    test('wraps to the bottom when before the first hit', () {
      final PieceTreeTextBuffer b = bufferOf('foo\nfoo');
      final FindMatch? m = TextModelSearch.findPreviousMatch(
        b,
        const SearchParams('foo', false, false, null),
        const Position(1, 1),
        false,
      );
      expect(m, isNotNull);
      expect(m!.range.startLineNumber, 2, reason: 'wrapped around');
    });
  });

  group('limits', () {
    test('stops at limitResultCount', () {
      final PieceTreeTextBuffer b = bufferOf('a' * 50);
      final List<FindMatch> matches = TextModelSearch.findMatches(
        b,
        const SearchParams('a', false, false, null),
        Range(1, 1, 1, 51),
        false,
        5,
      );
      expect(matches, hasLength(5));
    });
  });

  group('search data compilation', () {
    test('an empty query does not compile', () {
      expect(const SearchParams('', false, false, null).parseSearchRequest(),
          isNull);
    });

    test('a plain query gets a simple-search fast path', () {
      final SearchData? data =
          const SearchParams('foo', false, true, null).parseSearchRequest();
      expect(data, isNotNull);
      expect(data!.simpleSearch, 'foo');
    });

    test('a case-insensitive query loses the fast path when casing matters', () {
      final SearchData? data =
          const SearchParams('foo', false, false, null).parseSearchRequest();
      expect(data, isNotNull);
      expect(data!.simpleSearch, isNull,
          reason: 'case-insensitive matching cannot use indexOf');
    });

    test('a multiline query is detected', () {
      expect(isMultilineRegexSource('a\nb'), isTrue);
      expect(isMultilineRegexSource(r'a\nb'), isTrue);
      expect(isMultilineRegexSource('ab'), isFalse);
    });
  });

  group('word classifier', () {
    test('separators, whitespace and regular characters', () {
      final WordCharacterClassifier c =
          getMapForWordSeparators(usualWordSeparators);
      expect(c.get(' '.codeUnitAt(0)), WordCharacterClass.whitespace);
      expect(c.get('\t'.codeUnitAt(0)), WordCharacterClass.whitespace);
      expect(c.get('(' .codeUnitAt(0)), WordCharacterClass.wordSeparator);
      expect(c.get('a'.codeUnitAt(0)), WordCharacterClass.regular);
      expect(c.get('5'.codeUnitAt(0)), WordCharacterClass.regular);
    });

    test('the classifier is cached per separator set', () {
      expect(identical(getMapForWordSeparators('ab'), getMapForWordSeparators('ab')),
          isTrue);
    });
  });
}
