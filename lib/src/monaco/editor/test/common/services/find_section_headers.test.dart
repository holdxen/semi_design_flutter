// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/findSectionHeaders.test.ts
// @bfbf12b — mark-header cases (no block-comment/indices group positions).
// The 5 block-comment cases depend on JS `match.indices.groups` (RegExp `d`
// flag) positions, which Dart RegExp cannot expose exactly; they are tracked
// as a follow-up (see PORT progress notes). 
// ---------------------------------------------------------------------------

import '../../../common/services/find_section_headers.dart'
    show
        FindSectionHeaderOptions,
        ISectionHeaderFinderTarget,
        SectionHeader,
        findSectionHeaders;

class TestTarget implements ISectionHeaderFinderTarget {
  TestTarget(this.lines);
  final List<String> lines;
  @override
  int getLineCount() => lines.length;
  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

class _Header {
  _Header(this.text, this.startLine, this.endLine, [this.hasSeparator = false]);
  final String text;
  final int startLine;
  final int endLine;
  final bool hasSeparator;
}

void _assertHeaders(List<String> lines, String regex, List<_Header> expected,
    [String msg = '']) {
  final List<SectionHeader> headers = findSectionHeaders(
    TestTarget(lines),
    FindSectionHeaderOptions(
      findRegionSectionHeaders: false,
      findMarkSectionHeaders: true,
      markSectionHeaderRegex: regex,
    ),
  );
  final List<String> actual = headers
      .map((SectionHeader h) =>
          '${h.text}|${h.range.startLineNumber}|${h.range.endLineNumber}|${h.hasSeparatorLine}')
      .toList();
  final List<String> exp = expected
      .map((_Header h) =>
          '${h.text}|${h.startLine}|${h.endLine}|${h.hasSeparator}')
      .toList();
  assert(_listEq(actual, exp),
      '$msg: expected $exp, got $actual');
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `test('finds simple section headers')`
void testSimple() => _assertHeaders(
    <String>[
      'regular line',
      'MARK: My Section',
      'another line',
      'MARK: Another Section',
      'last line'
    ],
    r'MARK:\s*(?<label>.*)$',
    <_Header>[
      _Header('My Section', 2, 2),
      _Header('Another Section', 4, 4),
    ],
    'simple');

/// 1:1: `test('finds section headers with separators')`
void testSeparators() => _assertHeaders(
    <String>[
      'regular line',
      'MARK: -My Section',
      'another line',
      'MARK: - Another Section',
      'last line'
    ],
    r'MARK:\s*(?<separator>-?)\s*(?<label>.*)$',
    <_Header>[
      _Header('My Section', 2, 2, true),
      _Header('Another Section', 4, 4, true),
    ],
    'separators');

/// 1:1: `test('finds multi-line section headers with separators')`
void testMultiLine() => _assertHeaders(
    <String>[
      'regular line',
      '// ==========',
      '// My Section',
      '// ==========',
      'code...',
      '// ==========',
      '// Another Section',
      '// ==========',
      'more code...'
    ],
    r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
    <_Header>[
      _Header('My Section', 2, 4),
      _Header('Another Section', 6, 8),
    ],
    'multiline');

/// 1:1: `test('handles empty regex gracefully without infinite loop')`
void testEmptyRegex() => _assertHeaders(
    <String>['regular line', 'MARK: My Section'],
    '',
    <_Header>[],
    'empty regex');

/// 1:1: `test('handles whitespace-only regex gracefully without infinite loop')`
void testWhitespaceRegex() => _assertHeaders(
    <String>['regular line', 'MARK: My Section'],
    '   ',
    <_Header>[],
    'whitespace regex');

/// 1:1: `test('section headers must be in comments when specified')`
void testMustBeInComments() {
  final List<SectionHeader> headers = findSectionHeaders(
    TestTarget(<String>[
      '// ==========',
      '// Section 1',
      '// ==========',
      '==========',
      'Section 2',
      '=========='
    ]),
    FindSectionHeaderOptions(
      findRegionSectionHeaders: false,
      findMarkSectionHeaders: true,
      markSectionHeaderRegex:
          r'^(?:// )?=+\n^(?:// )?(?<label>[^\n]+?)\n^(?:// )?=+$',
    ),
  );
  assert(headers.isNotEmpty && headers.first.shouldBeInComments,
      'first header should be in comments');
}

void runAll() {
  testSimple();
  testSeparators();
  testMultiLine();
  testEmptyRegex();
  testWhitespaceRegex();
  testMustBeInComments();
}
