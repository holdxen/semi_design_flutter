// Upstream: `src/vs/editor/test/common/services/findSectionHeaders.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/editor_view/section_headers.dart`
// (`findSectionHeaders`, `FindSectionHeaderOptions`, `SectionHeader`,
// `SectionHeaderFinderTarget`) — the 1:1 port of
// `src/vs/editor/common/services/findSectionHeaders.ts`.
//
// Every expectation below is copied from the upstream `assert.*` calls; none was
// derived from the Dart implementation.
//
// Dart name mapping (same members, different spellings):
//   * `ISectionHeaderFinderTarget` -> `SectionHeaderFinderTarget`
//   * `foldingRules: { markers: { start, end } }` -> `foldingMarkers:`
//     (`SectionHeaderFoldingMarkers`)
//   * the upstream test class `TestSectionHeaderFinderTarget` is rebuilt below.
//
// All 20 upstream `test(...)` cases are ported (none skipped).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';

/// Port of upstream `TestSectionHeaderFinderTarget`.
class _TestSectionHeaderFinderTarget implements SectionHeaderFinderTarget {
  _TestSectionHeaderFinderTarget(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

const String _multiLineRegex = r'^\/\/ =+\n^\/\/ (?<label>[^\n]+?)\n^\/\/ =+$';

FindSectionHeaderOptions _markOptions(String regex,
        {String? blockCommentStartToken, String? blockCommentEndToken}) =>
    FindSectionHeaderOptions(
      findRegionSectionHeaders: false,
      findMarkSectionHeaders: true,
      markSectionHeaderRegex: regex,
      blockCommentStartToken: blockCommentStartToken,
      blockCommentEndToken: blockCommentEndToken,
    );

List<Map<String, Object>> _triples(List<SectionHeader> headers) => headers
    .map((SectionHeader h) => <String, Object>{
          'line': h.range.startLineNumber,
          'text': h.text,
          'hasSeparatorLine': h.hasSeparatorLine,
        })
    .toList();

void main() {
  group('FindSectionHeaders (upstream common/services/findSectionHeaders.test.ts)',
      () {
    test('finds simple section headers', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        'regular line',
        'MARK: My Section',
        'another line',
        'MARK: Another Section',
        'last line',
      ]);

      final FindSectionHeaderOptions options =
          _markOptions(r'MARK:\s*(?<label>.*)$');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'My Section');
      expect(headers[0].range.startLineNumber, 2);
      expect(headers[0].range.endLineNumber, 2);

      expect(headers[1].text, 'Another Section');
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 4);
    });

    test('finds section headers with separators', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        'regular line',
        'MARK: -My Section',
        'another line',
        'MARK: - Another Section',
        'last line',
      ]);

      final FindSectionHeaderOptions options =
          _markOptions(r'MARK:\s*(?<separator>-?)\s*(?<label>.*)$');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'My Section');
      expect(headers[0].hasSeparatorLine, true);

      expect(headers[1].text, 'Another Section');
      expect(headers[1].hasSeparatorLine, true);
    });

    test('finds multi-line section headers with separators', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        'regular line',
        '// ==========',
        '// My Section',
        '// ==========',
        'code...',
        '// ==========',
        '// Another Section',
        '// ==========',
        'more code...',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'^\/\/ =+\n^\/\/ (?<label>[^\n]+?)\n^\/\/ =+$');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'My Section');
      expect(headers[0].range.startLineNumber, 2);
      expect(headers[0].range.endLineNumber, 4);

      expect(headers[1].text, 'Another Section');
      expect(headers[1].range.startLineNumber, 6);
      expect(headers[1].range.endLineNumber, 8);
    });

    test('handles overlapping multi-line section headers correctly', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==========',
        '// Section 1',
        '// ==========',
        '// ==========', // This line starts another header
        '// Section 2',
        '// ==========',
      ]);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);

      expect(headers[1].text, 'Section 2');
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 6);
    });

    test('section headers must be in comments when specified', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==========',
        '// Section 1', // This one is in a comment
        '// ==========',
        '==========', // This one isn't
        'Section 2',
        '==========',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'^(?:\/\/ )?=+\n^(?:\/\/ )?(?<label>[^\n]+?)\n^(?:\/\/ )?=+$');

      // Both patterns match, but the second one should be filtered out by the
      // token check (done by the caller through
      // `filterSectionHeadersInComments`).
      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers[0].shouldBeInComments, true);
    });

    test('handles section headers at chunk boundaries', () {
      // Create enough lines to ensure we cross chunk boundaries.
      final List<String> lines = <String>[
        for (int i = 0; i < 150; i++) 'line $i',
      ];

      // Add headers near the chunk boundary (chunk size is 100).
      lines[97] = '// ==========';
      lines[98] = '// Section 1';
      lines[99] = '// ==========';
      lines[100] = '// ==========';
      lines[101] = '// Section 2';
      lines[102] = '// ==========';

      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(lines);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 98);
      expect(headers[0].range.endLineNumber, 100);

      expect(headers[1].text, 'Section 2');
      expect(headers[1].range.startLineNumber, 101);
      expect(headers[1].range.endLineNumber, 103);
    });

    test('handles empty regex gracefully without infinite loop', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        'line 1',
        'line 2',
        'line 3',
      ]);

      // Empty string that would cause an infinite loop upstream.
      final FindSectionHeaderOptions options = _markOptions('');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 0,
          reason: 'Should return no headers for empty regex');
    });

    test('handles whitespace-only regex gracefully without infinite loop', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        'line 1',
        'line 2',
        'line 3',
      ]);

      // Whitespace that would cause an infinite loop upstream.
      final FindSectionHeaderOptions options = _markOptions('   ');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 0,
          reason: 'Should return no headers for whitespace-only regex');
    });

    test('correctly advances past matches without infinite loop', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==========',
        '// Section 1',
        '// ==========',
        'some code',
        '// ==========',
        '// Section 2',
        '// ==========',
        'more code',
        '// ==========',
        '// Section 3',
        '// ==========',
      ]);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 3, reason: 'Should find all three section headers');
      expect(headers[0].text, 'Section 1');
      expect(headers[1].text, 'Section 2');
      expect(headers[2].text, 'Section 3');
    });

    test('handles consecutive section headers correctly', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==========',
        '// Section 1',
        '// ==========',
        // This line is both the end of Section 1 and start of Section 2.
        '// ==========',
        '// Section 2',
        '// ==========',
      ]);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2, reason: 'Should find both section headers');
      expect(headers[0].text, 'Section 1');
      expect(headers[1].text, 'Section 2');
    });

    test('handles nested separators correctly', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==============',
        '// Major Section',
        '// ==============',
        '',
        '// ----------',
        '// Subsection',
        '// ----------',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'^\/\/ [-=]+\n^\/\/ (?<label>[^\n]+?)\n^\/\/ [-=]+$');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2, reason: 'Should find both section headers');
      expect(headers[0].text, 'Major Section');
      expect(headers[1].text, 'Subsection');
    });

    test('handles section headers at chunk boundaries correctly', () {
      final List<String> lines = <String>[];
      // Fill up to near the chunk boundary (chunk size is 100).
      for (int i = 0; i < 97; i++) {
        lines.add('line $i');
      }

      // Add a section header that would cross the chunk boundary.
      lines.add('// =========='); // line 97
      lines.add('// Section 1'); // line 98
      lines.add('// =========='); // line 99
      lines.add('// =========='); // line 100 (chunk boundary)
      lines.add('// Section 2'); // line 101
      lines.add('// =========='); // line 102

      // Add more content after.
      for (int i = 103; i < 150; i++) {
        lines.add('line $i');
      }

      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(lines);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2,
          reason: 'Should find both section headers across chunk boundary');

      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 98);
      expect(headers[0].range.endLineNumber, 100);

      expect(headers[1].text, 'Section 2');
      expect(headers[1].range.startLineNumber, 101);
      expect(headers[1].range.endLineNumber, 103);
    });

    test('handles overlapping section headers without duplicates', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ==========', // Line 1
        '// Section 1', // Line 2 - This is part of first header
        '// ==========', // Line 3 - This is the end of first
        '// Section 2', // Line 4 - This is not a header
        '// ==========', // Line 5
        '// ==========', // Line 6 - Start of second header
        '// Section 3', // Line 7
        '// ===========', // Line 8
      ]);

      final FindSectionHeaderOptions options = _markOptions(_multiLineRegex);

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 2);

      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);

      expect(headers[1].text, 'Section 3');
      expect(headers[1].range.startLineNumber, 6);
      expect(headers[1].range.endLineNumber, 8);
    });

    test('handles partially overlapping multiline section headers correctly',
        () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '// ================', // Line 1
        '// Major Section 1', // Line 2
        '// ================', // Line 3
        '// --------', // Line 4 - Start of subsection overlapping line 3
        '// Subsection 1.1', // Line 5
        '// --------', // Line 6
        '// ================', // Line 7
        '// Major Section 2', // Line 8
        '// ================', // Line 9
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'^\/\/ [-=]+\n^\/\/ (?<label>[^\n]+?)\n^\/\/ [-=]+$');

      final List<SectionHeader> headers = findSectionHeaders(model, options);
      expect(headers.length, 3);

      expect(headers[0].text, 'Major Section 1');
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);

      expect(headers[1].text, 'Subsection 1.1');
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 6);

      expect(headers[2].text, 'Major Section 2');
      expect(headers[2].range.startLineNumber, 7);
      expect(headers[2].range.endLineNumber, 9);
    });

    test('strips the block comment end token from mark section header labels',
        () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '<!-- MARK: Html Section -->',
        '/* MARK: - C Section */',
        '<!-- MARK: Spaced Section   -->   ',
        '<!-- MARK: -->',
        '<!-- MARK: - -->',
        '// MARK: Line Comment Section */ trailing',
        '// MARK: Regex /foo.*/',
        '/* closed */ // MARK: After Closed Comment */',
      ]);

      const String regex = r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$';
      final FindSectionHeaderOptions options = _markOptions(regex,
          blockCommentStartToken: '<!--', blockCommentEndToken: '-->');
      final FindSectionHeaderOptions cOptions = _markOptions(regex,
          blockCommentStartToken: '/*', blockCommentEndToken: '*/');

      final List<Map<String, Object>> htmlHeaders = _triples(
          findSectionHeaders(model, options));
      final List<Map<String, Object>> cHeaders =
          _triples(findSectionHeaders(model, cOptions));

      expect(<String, Object>{
        'htmlHeaders': htmlHeaders,
        'cHeaders': cHeaders,
      }, <String, Object>{
        'htmlHeaders': <Map<String, Object>>[
          <String, Object>{
            'line': 1,
            'text': 'Html Section',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 2,
            'text': 'C Section */',
            'hasSeparatorLine': true
          },
          <String, Object>{
            'line': 3,
            'text': 'Spaced Section',
            'hasSeparatorLine': false
          },
          <String, Object>{'line': 5, 'text': '', 'hasSeparatorLine': true},
          <String, Object>{
            'line': 6,
            'text': 'Line Comment Section */ trailing',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 7,
            'text': 'Regex /foo.*/',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 8,
            'text': 'After Closed Comment */',
            'hasSeparatorLine': false
          },
        ],
        'cHeaders': <Map<String, Object>>[
          <String, Object>{
            'line': 1,
            'text': 'Html Section -->',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 2,
            'text': 'C Section',
            'hasSeparatorLine': true
          },
          <String, Object>{
            'line': 3,
            'text': 'Spaced Section   -->   ',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 4,
            'text': '->',
            'hasSeparatorLine': true
          },
          <String, Object>{
            'line': 5,
            'text': '-->',
            'hasSeparatorLine': true
          },
          <String, Object>{
            'line': 6,
            'text': 'Line Comment Section */ trailing',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 7,
            'text': 'Regex /foo.*/',
            'hasSeparatorLine': false
          },
          <String, Object>{
            'line': 8,
            'text': 'After Closed Comment */',
            'hasSeparatorLine': false
          },
        ],
      });
    });

    test(
        'keeps the separator when the block comment end token is split across '
        'the separator and the label', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '<!-- MARK: - -->',
        '<!-- MARK: -->',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'\bMARK:\s*(?<separator>[- ]*)\s*(?<label>.*)$',
          blockCommentStartToken: '<!--', blockCommentEndToken: '-->');

      expect(_triples(findSectionHeaders(model, options)), <Map<String, Object>>[
        <String, Object>{'line': 1, 'text': '', 'hasSeparatorLine': true},
      ]);
    });

    test('determines the block comment context from the captured text', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '<!-- MARK: Section -->',
        '<!-- MARK: - -> -->',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'^<!--\s*MARK:\s*(?<label>.*)$',
          blockCommentStartToken: '<!--', blockCommentEndToken: '-->');
      final FindSectionHeaderOptions nonContiguousOptions = _markOptions(
          r'\bMARK:\s*(?<separator>-?)\s*(?<label>.*?)\s*-->$',
          blockCommentStartToken: '<!--', blockCommentEndToken: '-->');

      List<Map<String, Object>> pairs(List<SectionHeader> headers) => headers
          .map((SectionHeader h) => <String, Object>{
                'text': h.text,
                'hasSeparatorLine': h.hasSeparatorLine,
              })
          .toList();

      expect(<String, Object>{
        'commentStartInRegex': pairs(findSectionHeaders(model, options)),
        'nonContiguousCaptures':
            pairs(findSectionHeaders(model, nonContiguousOptions)),
      }, <String, Object>{
        'commentStartInRegex': <Map<String, Object>>[
          <String, Object>{'text': 'Section', 'hasSeparatorLine': false},
          <String, Object>{'text': '- ->', 'hasSeparatorLine': false},
        ],
        'nonContiguousCaptures': <Map<String, Object>>[
          <String, Object>{'text': 'Section', 'hasSeparatorLine': false},
          <String, Object>{'text': '->', 'hasSeparatorLine': true},
        ],
      });
    });

    test('supports identical block comment start and end tokens', () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '""" MARK: Doc Section """',
        '"""closed""" # MARK: Quote """',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$',
          blockCommentStartToken: '"""', blockCommentEndToken: '"""');

      expect(
          findSectionHeaders(model, options)
              .map((SectionHeader h) => h.text)
              .toList(),
          <String>['Doc Section', 'Quote """']);
    });

    test('keeps mark section header labels without block comment tokens unchanged',
        () {
      final _TestSectionHeaderFinderTarget model =
          _TestSectionHeaderFinderTarget(<String>[
        '<!-- MARK: Html Section -->',
      ]);

      final FindSectionHeaderOptions options = _markOptions(
          r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$');
      final FindSectionHeaderOptions customRegexOptions = _markOptions(
          r'\bMARK:\s*(?<label>\w+ \w+)',
          blockCommentStartToken: '<!--', blockCommentEndToken: '-->');

      List<String> texts(List<SectionHeader> headers) =>
          headers.map((SectionHeader h) => h.text).toList();

      expect(<String, Object>{
        'withoutTokens': texts(findSectionHeaders(model, options)),
        'customRegex': texts(findSectionHeaders(model, customRegexOptions)),
      }, <String, Object>{
        'withoutTokens': <String>['Html Section -->'],
        'customRegex': <String>['Html Section'],
      });
    });

    test(
        'takes region section header labels from the `label` group of the '
        'folding start marker', () {
      List<Map<String, Object>> findRegionHeaders(
          List<String> lines, String start) {
        final FindSectionHeaderOptions options = FindSectionHeaderOptions(
          findRegionSectionHeaders: true,
          findMarkSectionHeaders: false,
          markSectionHeaderRegex: '',
          foldingMarkers: SectionHeaderFoldingMarkers(start: RegExp(start)),
        );
        return findSectionHeaders(_TestSectionHeaderFinderTarget(lines), options)
            .map((SectionHeader h) => <String, Object>{
                  'text': h.text,
                  'line': h.range.startLineNumber,
                  'startColumn': h.range.startColumn,
                  'endColumn': h.range.endColumn,
                })
            .toList();
      }

      expect(<String, Object>{
        'html': findRegionHeaders(<String>[
          '<!-- #region Html Section -->',
          '<!-- #region -->',
          '  <!--#region Indented-->',
        ], r'^\s*<!--\s*#?region\b\s*(?<label>.*?)\s*-->'),
        'css': findRegionHeaders(<String>[
          '/* #region Css Section */',
          '/* #region */',
        ], r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/'),
        'typescript': findRegionHeaders(<String>[
          '// #region Ts Section',
          '// #region',
        ], r'^\s*//\s*#?region\b'),
      }, <String, Object>{
        'html': <Map<String, Object>>[
          <String, Object>{
            'text': 'Html Section',
            'line': 1,
            'startColumn': 14,
            'endColumn': 26
          },
          <String, Object>{
            'text': 'Indented',
            'line': 3,
            'startColumn': 15,
            'endColumn': 23
          },
        ],
        'css': <Map<String, Object>>[
          <String, Object>{
            'text': 'Css Section',
            'line': 1,
            'startColumn': 12,
            'endColumn': 23
          },
        ],
        'typescript': <Map<String, Object>>[
          <String, Object>{
            'text': 'Ts Section',
            'line': 1,
            'startColumn': 11,
            'endColumn': 22
          },
        ],
      });
    });
  });
}
