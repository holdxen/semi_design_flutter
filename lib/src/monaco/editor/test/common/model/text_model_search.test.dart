// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/textModelSearch.test.ts
// @bfbf12b (core cases)
//
// Scope note: `createTextModel` (testTextModel.ts, pending) is replaced by
// [TestTextModel], a line-based model double implementing ITextModelForSearch
// with LF/CRLF EOL and exact offset<->position conversions.
// ---------------------------------------------------------------------------

import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/word_character_classifier.dart'
    show getMapForWordSeparators;
import '../../../common/core/word_helper.dart' show USUAL_WORD_SEPARATORS;
import '../../../common/model.dart'
    show EndOfLinePreference, FindMatch, SearchData;
import '../../../common/model/text_model_search.dart'
    show
        ITextModelForSearch,
        SearchParams,
        TextModelSearch,
        isMultilineRegexSource;

class TestTextModel implements ITextModelForSearch {
  TestTextModel(String text, {String eol = '\n'})
      : _lines = text
            .split('\n')
            .map((String l) => l.endsWith('\r') ? l.substring(0, l.length - 1) : l)
            .toList(),
        _eol = eol;

  final List<String> _lines;
  String _eol;

  void setEol(String eol) => _eol = eol;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;

  @override
  String getEOL() => _eol;

  Range getFullModelRange() =>
      Range(1, 1, getLineCount(), getLineMaxColumn(getLineCount()));

  @override
  int getOffsetAt(Position position) {
    int offset = 0;
    for (int i = 1; i < position.lineNumber; i++) {
      offset += _lines[i - 1].length + _eol.length;
    }
    return offset + (position.column - 1);
  }

  @override
  Position getPositionAt(int offset) {
    int remaining = offset;
    for (int i = 0; i < _lines.length; i++) {
      final int lineLen = _lines[i].length;
      if (remaining <= lineLen) {
        return Position(i + 1, remaining + 1);
      }
      remaining -= lineLen + _eol.length;
    }
    // Past end: clamp to last line max column
    return Position(_lines.length, _lines.last.length + 1);
  }

  @override
  String getValueInRange(Range range, [int? eol]) {
    // Source uses EndOfLinePreference.LF for multiline search: join with \n.
    final String sep = (eol == EndOfLinePreference.LF) ? '\n' : _eol;
    if (range.startLineNumber == range.endLineNumber) {
      return _lines[range.startLineNumber - 1].substring(
          range.startColumn - 1, range.endColumn - 1);
    }
    final StringBuffer sb = StringBuffer();
    sb.write(_lines[range.startLineNumber - 1].substring(range.startColumn - 1));
    for (int i = range.startLineNumber + 1; i < range.endLineNumber; i++) {
      sb.write(sep);
      sb.write(_lines[i - 1]);
    }
    sb.write(sep);
    sb.write(_lines[range.endLineNumber - 1].substring(0, range.endColumn - 1));
    return sb.toString();
  }
}

void _eq(Object? actual, Object? expected, String msg) {
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

bool _matchEq(FindMatch a, FindMatch b) =>
    a.range.startLineNumber == b.range.startLineNumber &&
    a.range.startColumn == b.range.startColumn &&
    a.range.endLineNumber == b.range.endLineNumber &&
    a.range.endColumn == b.range.endColumn &&
    _listEq(a.matches, b.matches);

bool _listEq(List<String>? a, List<String>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _assertFindMatchesModel(
    TestTextModel model, SearchParams params, List<FindMatch> expected) {
  final List<FindMatch> actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), false, 1000);
  assert(actual.length == expected.length,
      'findMatches length (eol=${model.getEOL().codeUnits}): expected ${expected.length}, got ${actual.length}; actual=${actual.map((m) => '${m.range.startLineNumber}:${m.range.startColumn}').join(',')}');
  for (int i = 0; i < expected.length; i++) {
    assert(_matchEq(actual[i], expected[i]),
        'findMatches[$i]: exp(${expected[i].range.startLineNumber},${expected[i].range.startColumn},${expected[i].range.endLineNumber},${expected[i].range.endColumn}) got(${actual[i].range.startLineNumber},${actual[i].range.startColumn},${actual[i].range.endLineNumber},${actual[i].range.endColumn})');
  }

  // findNextMatch from (1,1)
  FindMatch? match =
      TextModelSearch.findNextMatch(model, params, Position(1, 1), false);
  assert(match != null && _matchEq(match!, expected.first),
      'findNextMatch from 1,1: expected ${expected.first}, got $match');
  for (final FindMatch expectedMatch in expected) {
    match = TextModelSearch.findNextMatch(
        model, params, expectedMatch.range.getStartPosition(), false);
    assert(match != null && _matchEq(match!, expectedMatch),
        'findNextMatch ${expectedMatch.range.getStartPosition()}');
  }

  // findPreviousMatch from end
  Position startPos = Position(model.getLineCount(),
      model.getLineMaxColumn(model.getLineCount()));
  match = TextModelSearch.findPreviousMatch(model, params, startPos, false);
  assert(match != null && _matchEq(match!, expected.last),
      'findPrevMatch from end: expected ${expected.last}, got $match');
  for (final FindMatch expectedMatch in expected) {
    match = TextModelSearch.findPreviousMatch(
        model, params, expectedMatch.range.getEndPosition(), false);
    assert(match != null && _matchEq(match!, expectedMatch),
        'findPrevMatch ${expectedMatch.range.getEndPosition()}');
  }
}

void _assertFindMatches(
    String text,
    String searchString,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    List<List<int>> expected) {
  final List<FindMatch> expectedMatches = expected
      .map((List<int> e) =>
          FindMatch(Range(e[0], e[1], e[2], e[3]), null))
      .toList();
  final SearchParams params =
      SearchParams(searchString, isRegex, matchCase, wordSeparators);

  _assertFindMatchesModel(TestTextModel(text), params, expectedMatches);
  // CRLF variant
  final TestTextModel model2 = TestTextModel(text, eol: '\r\n');
  _assertFindMatchesModel(model2, params, expectedMatches);
}

const List<String> regularText = <String>[
  'This is some foo - bar text which contains foo and bar - as in Barcelona.',
  "Now it begins a word fooBar and now it is caps Foo-isn't this great?",
  "And here's a dull line with nothing interesting in it",
  'It is also interesting if it\'s part of a word like amazingFooBar',
  'Again nothing interesting here',
];

final _usualWordSeparators =
    getMapForWordSeparators(USUAL_WORD_SEPARATORS, <String>[]);

/// 1:1: `test('Simple find')`
void testSimpleFind() {
  _assertFindMatches(regularText.join('\n'), 'foo', false, false, null, <List<int>>[
    <int>[1, 14, 1, 17],
    <int>[1, 44, 1, 47],
    <int>[2, 22, 2, 25],
    <int>[2, 48, 2, 51],
    <int>[4, 59, 4, 62],
  ]);
}

/// 1:1: `test('Case sensitive find')`
void testCaseSensitiveFind() {
  _assertFindMatches(regularText.join('\n'), 'foo', false, true, null, <List<int>>[
    <int>[1, 14, 1, 17],
    <int>[1, 44, 1, 47],
    <int>[2, 22, 2, 25],
  ]);
}

/// 1:1: `test('Whole words find')`
void testWholeWordsFind() {
  _assertFindMatches(regularText.join('\n'), 'foo', false, false,
      USUAL_WORD_SEPARATORS, <List<int>>[
    <int>[1, 14, 1, 17],
    <int>[1, 44, 1, 47],
    <int>[2, 48, 2, 51],
  ]);
}

/// 1:1: `test('/^/ find')`
void testCaretFind() {
  _assertFindMatches(regularText.join('\n'), '^', true, false, null, <List<int>>[
    <int>[1, 1, 1, 1],
    <int>[2, 1, 2, 1],
    <int>[3, 1, 3, 1],
    <int>[4, 1, 4, 1],
    <int>[5, 1, 5, 1],
  ]);
}

/// 1:1: `test('/$/ find')`
void testDollarFind() {
  _assertFindMatches(regularText.join('\n'), '\$', true, false, null, <List<int>>[
    <int>[1, 74, 1, 74],
    <int>[2, 69, 2, 69],
    <int>[3, 54, 3, 54],
    <int>[4, 65, 4, 65],
    <int>[5, 31, 5, 31],
  ]);
}

/// 1:1: `test('multiline find 1')`
void testMultilineFind1() {
  _assertFindMatches('a\nb\nc', r'a\nb', true, false, null, <List<int>>[
    <int>[1, 1, 2, 2],
  ]);
}

/// 1:1: `test('multiline find 2')`
void testMultilineFind2() {
  _assertFindMatches('a\nb\na\nb', r'a\nb', true, false, null, <List<int>>[
    <int>[1, 1, 2, 2],
    <int>[3, 1, 4, 2],
  ]);
}

/// 1:1: `test('isMultilineRegexSource')`
void testIsMultilineRegexSource() {
  _eq(isMultilineRegexSource(''), false, 'empty');
  _eq(isMultilineRegexSource('abc'), false, 'plain');
  _eq(isMultilineRegexSource('a\nb'), true, 'newline');
  _eq(isMultilineRegexSource(r'a\nb'), true, r'\n');
  _eq(isMultilineRegexSource(r'a\rb'), true, r'\r');
  _eq(isMultilineRegexSource(r'a\Wb'), true, r'\W');
  _eq(isMultilineRegexSource(r'a\\b'), false, 'escaped backslash');
}

/// 1:1: `test('parseSearchRequest invalid')`
void testParseInvalid() {
  _eq(SearchParams('', false, false, null).parseSearchRequest(), null, 'empty');
  _eq(SearchParams('(', true, false, null).parseSearchRequest(), null, 'bad regex');
}

/// 1:1: `test('parseSearchRequest non regex')`
void testParseNonRegex() {
  final SearchData? data = SearchParams('foo', false, false, null).parseSearchRequest();
  assert(data != null);
  _eq(data!.simpleSearch, null, 'simpleSearch (matchCase=false)');
  _eq(data.wordSeparators, null, 'wordSeparators');
}

/// 1:1: `test('parseSearchRequest regex')`
void testParseRegex() {
  final SearchData? data = SearchParams(r'f.o', true, false, null).parseSearchRequest();
  assert(data != null);
  _eq(data!.simpleSearch, null, 'simpleSearch for regex');
}


/// 1:1: `test('findMatches with capturing matches')`
void testFindMatchesCapturing() {
  final TestTextModel model = TestTextModel('one line line\ntwo line\nthree');
  final SearchParams params = SearchParams(r'(l(in)e)', true, false, null);
  final List<FindMatch> actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 100);
  assert(actual.length == 3, 'len: $actual');
  final List<List<int>> ranges = <List<int>>[
    <int>[1, 5, 1, 9],
    <int>[1, 10, 1, 14],
    <int>[2, 5, 2, 9],
  ];
  for (int i = 0; i < 3; i++) {
    assert(_rangeEq(actual[i].range, ranges[i]),
        'range[$i]: ${actual[i].range} vs $ranges');
    assert(_listEq(actual[i].matches, <String>['line', 'line', 'in']),
        'matches[$i]: ${actual[i].matches}');
  }
}

/// 1:1: `test('findMatches multiline with capturing matches')`
void testFindMatchesMultilineCapturing() {
  final TestTextModel model = TestTextModel('one line line\ntwo line\nthree');
  final SearchParams params = SearchParams(r'(l(in)e)\n', true, false, null);
  final List<FindMatch> actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 100);
  assert(actual.length == 2, 'len: $actual');
  assert(_rangeEq(actual[0].range, <int>[1, 10, 2, 1]), 'range0: ${actual[0].range}');
  assert(_rangeEq(actual[1].range, <int>[2, 5, 3, 1]), 'range1: ${actual[1].range}');
  assert(_listEq(actual[0].matches, <String>['line\n', 'line', 'in']),
      'matches0: ${actual[0].matches}');
}

/// 1:1: `test('findNextMatch with capturing matches')`
void testFindNextCapturing() {
  final TestTextModel model = TestTextModel('one line line\ntwo line\nthree');
  final SearchParams params = SearchParams(r'(l(in)e)', true, false, null);
  final FindMatch? actual =
      TextModelSearch.findNextMatch(model, params, Position(1, 1), true);
  assert(actual != null);
  final FindMatch found = actual!;
  assert(_rangeEq(found.range, <int>[1, 5, 1, 9]), 'range: ${found.range}');
  assert(_listEq(found.matches, <String>['line', 'line', 'in']),
      'matches: ${found.matches}');
}

/// 1:1: `test('findPreviousMatch with capturing matches')`
void testFindPreviousCapturing() {
  final TestTextModel model = TestTextModel('one line line\ntwo line\nthree');
  final SearchParams params = SearchParams(r'(l(in)e)', true, false, null);
  final FindMatch? actual =
      TextModelSearch.findPreviousMatch(model, params, Position(1, 1), true);
  assert(actual != null);
  assert(_rangeEq(actual!.range, <int>[2, 5, 2, 9]), 'range: ${actual!.range}');
}

bool _rangeEq(Range r, List<int> e) =>
    r.startLineNumber == e[0] &&
    r.startColumn == e[1] &&
    r.endLineNumber == e[2] &&
    r.endColumn == e[3];


/// 1:1: helper for findNextMatch sequences
void _nextSeq(String text, String search, bool isRegex,
    List<List<int>> expectedRanges, List<Position> startPositions) {
  final TestTextModel model = TestTextModel(text);
  final SearchParams params = SearchParams(search, isRegex, false, null);
  for (int i = 0; i < expectedRanges.length; i++) {
    final FindMatch? actual = TextModelSearch.findNextMatch(
        model, params, startPositions[i], false);
    assert(actual != null, 'seq[$i] null');
    assert(_rangeEq(actual!.range, expectedRanges[i]),
        'seq[$i]: exp $expectedRanges got ${actual.range}');
  }
}

/// 1:1: `test('/.*/ find')`
void testDotStarFind() {
  _assertFindMatches(regularText.join('\n'), '.*', true, false, null, <List<int>>[
    <int>[1, 1, 1, 74],
    <int>[2, 1, 2, 69],
    <int>[3, 1, 3, 54],
    <int>[4, 1, 4, 65],
    <int>[5, 1, 5, 31],
  ]);
}

/// 1:1: `test('/^$/ find')`
void testEmptyLineFind() {
  _assertFindMatches(<String>[
    'This is some foo - bar text which contains foo and bar - as in Barcelona.',
    '',
    "And here's a dull line with nothing interesting in it",
    '',
    'Again nothing interesting here',
  ].join('\n'), r'^$', true, false, null, <List<int>>[
    <int>[2, 1, 2, 1],
    <int>[4, 1, 4, 1],
  ]);
}

/// 1:1: `test('multiline find 1..4')`
void testMultilineFindVariants() {
  final List<String> lines = <String>[
    'Just some text text',
    'Just some text text',
    'some text again',
    'again some text',
  ];
  _assertFindMatches(lines.join('\n'), r'text\n', true, false, null, <List<int>>[
    <int>[1, 16, 2, 1],
    <int>[2, 16, 3, 1],
  ]);
  _assertFindMatches(lines.join('\n'), r'text\nJust', true, false, null, <List<int>>[
    <int>[1, 16, 2, 5],
  ]);
  _assertFindMatches(lines.join('\n'), r'\nagain', true, false, null, <List<int>>[
    <int>[3, 16, 4, 6],
  ]);
  _assertFindMatches(lines.join('\n'), r'.*\nJust.*\n', true, false, null,
      <List<int>>[<int>[1, 1, 3, 1]]);
}

/// 1:1: `test('multiline find with line beginning regex')`
void testMultilineBeginningRegex() {
  _assertFindMatches(<String>['if', 'else', '', 'if', 'else'].join('\n'),
      r'^if\nelse', true, false, null, <List<int>>[
    <int>[1, 1, 2, 5],
    <int>[4, 1, 5, 5],
  ]);
}

/// 1:1: `test('matching empty lines using boundary expression')`
void testEmptyLinesBoundary() {
  _assertFindMatches(
      <String>['if', '', 'else', '  ', 'if', ' ', 'else'].join('\n'),
      r'^\s*$\n', true, false, null, <List<int>>[
    <int>[2, 1, 3, 1],
    <int>[4, 1, 5, 1],
    <int>[6, 1, 7, 1],
  ]);
}

/// 1:1: `test('matching lines starting with A and ending with B')`
void testStartAEndB() {
  _assertFindMatches(<String>['a if b', 'a', 'ab', 'eb'].join('\n'),
      r'^a.*b$', true, false, null, <List<int>>[
    <int>[1, 1, 1, 7],
    <int>[3, 1, 3, 3],
  ]);
}

/// 1:1: `test('multiline find with line ending regex')`
void testMultilineEndingRegex() {
  _assertFindMatches(
      <String>['if', 'else', '', 'if', 'elseif', 'else'].join('\n'),
      r'if\nelse$', true, false, null, <List<int>>[
    <int>[1, 1, 2, 5],
    <int>[5, 5, 6, 5],
  ]);
}

/// 1:1: `test('issue #4836 - ^.*$')`
void testIssue4836() {
  _assertFindMatches(
      <String>[
        'Just some text text',
        '',
        'some text again',
        '',
        'again some text',
      ].join('\n'),
      r'^.*$', true, false, null, <List<int>>[
    <int>[1, 1, 1, 20],
    <int>[2, 1, 2, 1],
    <int>[3, 1, 3, 16],
    <int>[4, 1, 4, 1],
    <int>[5, 1, 5, 16],
  ]);
}

/// 1:1: `test('multiline find for non-regex string')`
void testMultilineNonRegex() {
  _assertFindMatches(
      <String>[
        'Just some text text',
        'some text text',
        'some text again',
        'again some text',
        'but not some',
      ].join('\n'),
      'text\nsome', false, false, null, <List<int>>[
    <int>[1, 16, 2, 5],
    <int>[2, 11, 3, 5],
  ]);
}

/// 1:1: `test('issue #3623: ... not latin characters')`
void testIssue3623() {
  _assertFindMatches(<String>['я', 'компилятор', 'обфускация', ':я-я'].join('\n'),
      'я', false, false, USUAL_WORD_SEPARATORS, <List<int>>[
    <int>[1, 1, 1, 2],
    <int>[4, 2, 4, 3],
    <int>[4, 4, 4, 5],
  ]);
}

/// 1:1: `test('issue #27459: Match whole words regression')`
void testIssue27459() {
  _assertFindMatches(
      <String>[
        'this._register(this._textAreaInput.onKeyDown((e: IKeyboardEvent) => {',
        '\tthis._viewController.emitKeyDown(e);',
        '}));',
      ].join('\n'),
      '((e: ', false, false, USUAL_WORD_SEPARATORS, <List<int>>[
    <int>[1, 45, 1, 50],
  ]);
}

/// 1:1: `test('issue #27594: Search results disappear')`
void testIssue27594() {
  _assertFindMatches(<String>['this.server.listen(0);'].join('\n'),
      'listen(', false, false, USUAL_WORD_SEPARATORS, <List<int>>[
    <int>[1, 13, 1, 20],
  ]);
}

/// 1:1: `test('findNextMatch without regex')`
void testFindNextNoRegex() {
  final TestTextModel model = TestTextModel('line line one\nline two\nthree');
  final SearchParams params = SearchParams('line', false, false, null);
  final List<List<int>> ranges = <List<int>>[
    <int>[1, 1, 1, 5],
    <int>[1, 6, 1, 10],
    <int>[1, 6, 1, 10],
    <int>[2, 1, 2, 5],
    <int>[1, 1, 1, 5],
  ];
  final List<Position> starts = <Position>[
    Position(1, 1),
    Position(1, 5),
    Position(1, 3),
    Position(1, 10),
    Position(2, 5),
  ];
  _nextSeqFromModel(model, params, ranges, starts);
}

void _nextSeqFromModel(TestTextModel model, SearchParams params,
    List<List<int>> ranges, List<Position> starts) {
  for (int i = 0; i < ranges.length; i++) {
    final FindMatch? actual =
        TextModelSearch.findNextMatch(model, params, starts[i], false);
    assert(actual != null, 'seq[$i] null');
    assert(_rangeEq(actual!.range, ranges[i]),
        'seq[$i]: exp $ranges got ${actual.range}');
  }
}

/// 1:1: `test('findNextMatch with beginning boundary regex')`
void testFindNextBeginningBoundary() {
  final TestTextModel model = TestTextModel('line one\nline two\nthree');
  final SearchParams params = SearchParams('^line', true, false, null);
  _nextSeqFromModel(model, params, <List<int>>[
    <int>[1, 1, 1, 5],
    <int>[2, 1, 2, 5],
    <int>[2, 1, 2, 5],
    <int>[1, 1, 1, 5],
  ], <Position>[
    Position(1, 1),
    Position(1, 5),
    Position(1, 3),
    Position(2, 5),
  ]);
}

/// 1:1: `test('findNextMatch with beginning boundary regex and repetitive beginnings')`
void testFindNextRepetitiveBeginnings() {
  final TestTextModel model = TestTextModel('line line one\nline two\nthree');
  final SearchParams params = SearchParams('^line', true, false, null);
  _nextSeqFromModel(model, params, <List<int>>[
    <int>[1, 1, 1, 5],
    <int>[2, 1, 2, 5],
    <int>[2, 1, 2, 5],
    <int>[1, 1, 1, 5],
  ], <Position>[
    Position(1, 1),
    Position(1, 5),
    Position(1, 3),
    Position(2, 5),
  ]);
}

/// 1:1: `test('findNextMatch with beginning boundary multiline regex ...')`
void testFindNextMultilineBoundary() {
  final TestTextModel model =
      TestTextModel('line line one\nline two\nline three\nline four');
  final SearchParams params = SearchParams(r'^line.*\nline', true, false, null);
  _nextSeqFromModel(model, params, <List<int>>[
    <int>[1, 1, 2, 5],
    <int>[3, 1, 4, 5],
    <int>[2, 1, 3, 5],
  ], <Position>[
    Position(1, 1),
    Position(2, 5),
    Position(2, 1),
  ]);
}

/// 1:1: `test('findNextMatch with ending boundary regex')`
void testFindNextEndingBoundary() {
  final TestTextModel model = TestTextModel('one line line\ntwo line\nthree');
  final SearchParams params = SearchParams(r'line$', true, false, null);
  _nextSeqFromModel(model, params, <List<int>>[
    <int>[1, 10, 1, 14],
    <int>[1, 10, 1, 14],
    <int>[2, 5, 2, 9],
    <int>[1, 10, 1, 14],
  ], <Position>[
    Position(1, 1),
    Position(1, 4),
    Position(1, 14),
    Position(2, 9),
  ]);
}

/// 1:1: `test('\\n matches \\r\\n')`
void testNewlineMatchesCRLF() {
  final TestTextModel model = TestTextModel(
      'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni', eol: '\r\n');
  assert(model.getEOL() == '\r\n');

  SearchParams params = SearchParams(r'h\n', true, false, null);
  FindMatch? actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 1000).firstOrNull;
  assert(actual != null && _rangeEq(actual!.range, <int>[8, 1, 9, 1]),
      'h\\n: ${actual?.range}');
  assert(_listEq(actual!.matches, <String>['h\n']), 'h\\n matches');

  params = SearchParams(r'g\nh\n', true, false, null);
  actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 1000).firstOrNull;
  assert(actual != null && _rangeEq(actual!.range, <int>[7, 1, 9, 1]),
      'g\\nh\\n: ${actual?.range}');

  params = SearchParams(r'\ni', true, false, null);
  actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 1000).firstOrNull;
  assert(actual != null && _rangeEq(actual!.range, <int>[8, 2, 9, 2]),
      '\\ni: ${actual?.range}');
}

/// 1:1: `test('\\r can never be found')`
void testCRNeverFound() {
  final TestTextModel model = TestTextModel(
      'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni', eol: '\r\n');
  final SearchParams params = SearchParams(r'\r\n', true, false, null);
  final FindMatch? actual =
      TextModelSearch.findNextMatch(model, params, Position(1, 1), true);
  assert(actual == null, 'expected null, got $actual');
  assert(TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 1000).isEmpty);
}

/// 1:1: `test('Simple find using unicode escape sequences')`
void testUnicodeEscapes() {
  // Dart RegExp has no \u{XXXX} brace syntax; use the equivalent \uXXXX form.
  _assertFindMatches(regularText.join('\n'), r'\u0066\u006f\u006F', true,
      false, null, <List<int>>[
    <int>[1, 14, 1, 17],
    <int>[1, 44, 1, 47],
    <int>[2, 22, 2, 25],
    <int>[2, 48, 2, 51],
    <int>[4, 59, 4, 62],
  ]);
}

/// 1:1: `test('issue #53415. \\W should match line break.')`
void testIssue53415() {
  _assertFindMatches(<String>['text', '180702-', '180703-180704'].join('\n'),
      r'\d{6}-\W', true, false, null, <List<int>>[
    <int>[2, 1, 3, 1],
  ]);
  final List<String> lines = <String>['Just some text', '', 'Just'];
  _assertFindMatches(lines.join('\n'), r'\W', true, false, null, <List<int>>[
    <int>[1, 5, 1, 6],
    <int>[1, 10, 1, 11],
    <int>[1, 15, 2, 1],
    <int>[2, 1, 3, 1],
  ]);
  // line break is seen as one non-word character
  _assertFindMatches(<String>['Just  some text', '', 'Just'].join('\n'),
      r'\W{2}', true, false, null, <List<int>>[
    <int>[1, 5, 1, 7],
    <int>[1, 16, 3, 1],
  ]);
}

/// 1:1: `test('isMultilineRegexSource correctly identifies multiline patterns')`
void testIsMultilinePatterns() {
  for (final String p in <String>[
    r'MARK:\s*(?<label>.*)$',
    r'^// Header$',
    r'\s*[-=]+\s*',
  ]) {
    _eq(isMultilineRegexSource(p), false, 'single: $p');
  }
  for (final String p in <String>[
    r'^\/\/ =+\n^\/\/ (?<label>[^\n]+?)\n^\/\/ =+$',
    r'header\r\nfooter',
    r'start\r|\nend',
    'top\nmiddle\r\nbottom',
  ]) {
    _eq(isMultilineRegexSource(p), true, 'multi: $p');
  }
}

/// 1:1: `test('issue #74715. \\d* finds empty string and stops searching.')`
void testIssue74715() {
  final TestTextModel model = TestTextModel('10.243.30.10');
  final SearchParams params = SearchParams(r'\d*', true, false, null);
  final List<FindMatch> actual = TextModelSearch.findMatches(
      model, params, model.getFullModelRange(), true, 100);
  final List<List<int>> ranges = <List<int>>[
    <int>[1, 1, 1, 3],
    <int>[1, 3, 1, 3],
    <int>[1, 4, 1, 7],
    <int>[1, 7, 1, 7],
    <int>[1, 8, 1, 10],
    <int>[1, 10, 1, 10],
    <int>[1, 11, 1, 13],
  ];
  assert(actual.length == ranges.length, 'len ${actual.length}');
  for (int i = 0; i < ranges.length; i++) {
    assert(_rangeEq(actual[i].range, ranges[i]),
        '[$i] exp $ranges got ${actual[i].range}');
  }
}

void runAll() {
  testSimpleFind();
  testCaseSensitiveFind();
  testWholeWordsFind();
  testCaretFind();
  testDollarFind();
  testMultilineFind1();
  testMultilineFind2();
  testIsMultilineRegexSource();
  testParseInvalid();
  testParseNonRegex();
  testParseRegex();
  testFindMatchesCapturing();
  testFindMatchesMultilineCapturing();
  testFindNextCapturing();
  testFindPreviousCapturing();
  testDotStarFind();
  testEmptyLineFind();
  testMultilineFindVariants();
  testMultilineBeginningRegex();
  testEmptyLinesBoundary();
  testStartAEndB();
  testMultilineEndingRegex();
  testIssue4836();
  testMultilineNonRegex();
  testIssue3623();
  testIssue27459();
  testIssue27594();
  testFindNextNoRegex();
  testFindNextBeginningBoundary();
  testFindNextRepetitiveBeginnings();
  testFindNextMultilineBoundary();
  testFindNextEndingBoundary();
  testNewlineMatchesCRLF();
  testCRNeverFound();
  testUnicodeEscapes();
  testIssue53415();
  testIsMultilinePatterns();
  testIssue74715();
}
