// Minimap section headers (`contrib/sectionHeaders/browser/sectionHeaders.ts`,
// `common/services/findSectionHeaders.ts`).
//
// Ported from `src/vs/editor/test/common/services/findSectionHeaders.test.ts`
// plus the minimap integration: language-configuration resolution, comment
// filtering via real tokenizers, label layout/stacking and painter wiring.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 1:1: the upstream test's `TestSectionHeaderFinderTarget`.
class _Lines implements SectionHeaderFinderTarget {
  _Lines(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

SectionHeaderFinderTarget _target(List<String> lines) => _Lines(lines);

const FindSectionHeaderOptions _markOnly = FindSectionHeaderOptions(
  findRegionSectionHeaders: false,
  findMarkSectionHeaders: true,
  markSectionHeaderRegex: r'MARK:\s*(?<label>.*)$',
);

String _lineKey(SectionHeader header) =>
    '${header.range.startLineNumber}:'
    '${header.range.startColumn}-${header.range.endLineNumber}:'
    '${header.range.endColumn}';

List<String> _texts(List<SectionHeader> headers) =>
    headers.map((SectionHeader h) => h.text).toList();

Document _document(List<String> lines) => Document.create(lines.join('\n'));

SectionHeader _header(
  int line, {
  String text = 'Header',
  bool separator = false,
  bool inComments = false,
  int startColumn = 1,
}) => SectionHeader(
  range: Range(line, startColumn, line, startColumn + text.length),
  text: text,
  hasSeparatorLine: separator,
  shouldBeInComments: inComments,
);

MinimapPainter _painter({
  List<SectionHeader> headers = const <SectionHeader>[],
  double fontSize = kMinimapSectionHeaderFontSize,
  double letterSpacing = kMinimapSectionHeaderLetterSpacing,
  double scrollTop = 0,
  double height = 200,
  Document? document,
}) {
  final Document doc = document ?? Document.create('line');
  return MinimapPainter(
    document: doc,
    colors: SemiCodeTheme.vs.colors,
    width: 84,
    height: height,
    versionId: doc.getVersionId(),
    scrollTop: scrollTop,
    maxScrollTop: 0,
    contentHeight: 0,
    viewportHeight: height,
    lineHeight: 20,
    sectionHeaders: headers,
    sectionHeaderFontSize: fontSize,
    sectionHeaderLetterSpacing: letterSpacing,
  );
}

void main() {
  group('findSectionHeaders (upstream parity)', () {
    test('finds simple section headers', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          'regular line',
          'MARK: My Section',
          'another line',
          'MARK: Another Section',
          'last line',
        ]),
        _markOnly,
      );
      expect(headers, hasLength(2));
      expect(headers[0].text, 'My Section');
      expect(_lineKey(headers[0]), '2:1-2:17');
      expect(headers[0].shouldBeInComments, isTrue);
      expect(headers[1].text, 'Another Section');
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 4);
    });

    test('finds section headers with separators', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          'regular line',
          'MARK: -My Section',
          'another line',
          'MARK: - Another Section',
          'last line',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'MARK:\s*(?<separator>-?)\s*(?<label>.*)$',
        ),
      );
      expect(_texts(headers), <String>['My Section', 'Another Section']);
      expect(headers[0].hasSeparatorLine, isTrue);
      expect(headers[1].hasSeparatorLine, isTrue);
    });

    test('finds multi-line section headers with separators', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          'regular line',
          '// ==========',
          '// My Section',
          '// ==========',
          'code...',
          '// ==========',
          '// Another Section',
          '// ==========',
          'more code...',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(headers, hasLength(2));
      expect(headers[0].text, 'My Section');
      expect(headers[0].range.startLineNumber, 2);
      expect(headers[0].range.endLineNumber, 4);
      expect(headers[1].text, 'Another Section');
      expect(headers[1].range.startLineNumber, 6);
      expect(headers[1].range.endLineNumber, 8);
    });

    test('handles overlapping multi-line section headers correctly', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '// ==========',
          '// Section 1',
          '// ==========',
          '// ==========',
          '// Section 2',
          '// ==========',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(headers, hasLength(2));
      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);
      expect(headers[1].text, 'Section 2');
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 6);
    });

    test('marks header occurrences inside comments and filters by tokens', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '// ==========',
          '// Section 1',
          '// ==========',
          '==========',
          'Section 2',
          '==========',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'^(?:// )?=+\n^(?:// )?(?<label>[^\n]+?)\n^(?:// )?=+$',
        ),
      );
      expect(headers, hasLength(2));
      expect(headers[0].shouldBeInComments, isTrue);
      expect(headers[1].shouldBeInComments, isTrue);
      // The detector keeps only the occurrence that starts in a comment.
      final List<SectionHeader> kept = filterSectionHeadersInComments(
        headers,
        (int line, int column) => line <= 3,
      );
      expect(kept, hasLength(1));
      expect(kept.single.text, 'Section 1');
    });

    test('handles section headers at chunk boundaries', () {
      final List<String> lines = <String>[
        for (int i = 0; i < 150; i++) 'line $i',
      ];
      lines[97] = '// ==========';
      lines[98] = '// Section 1';
      lines[99] = '// ==========';
      lines[100] = '// ==========';
      lines[101] = '// Section 2';
      lines[102] = '// ==========';

      final List<SectionHeader> headers = findSectionHeaders(
        _target(lines),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(headers, hasLength(2));
      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 98);
      expect(headers[0].range.endLineNumber, 100);
      expect(headers[1].text, 'Section 2');
      expect(headers[1].range.startLineNumber, 101);
      expect(headers[1].range.endLineNumber, 103);
    });

    test('empty and whitespace-only regexes return no headers', () {
      final List<String> lines = <String>['line 1', 'line 2', 'line 3'];
      expect(
        findSectionHeaders(
          _target(lines),
          const FindSectionHeaderOptions(
            findMarkSectionHeaders: true,
            markSectionHeaderRegex: '',
          ),
        ),
        isEmpty,
      );
      expect(
        findSectionHeaders(
          _target(lines),
          const FindSectionHeaderOptions(
            findMarkSectionHeaders: true,
            markSectionHeaderRegex: '   ',
          ),
        ),
        isEmpty,
      );
    });

    test('invalid regex returns no headers instead of throwing', () {
      expect(
        findSectionHeaders(
          _target(<String>['MARK: x']),
          const FindSectionHeaderOptions(
            findMarkSectionHeaders: true,
            markSectionHeaderRegex: 'MARK: (unclosed',
          ),
        ),
        isEmpty,
      );
    });

    test('advances past matches and handles consecutive headers', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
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
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(_texts(headers), <String>['Section 1', 'Section 2', 'Section 3']);

      final List<SectionHeader> consecutive = findSectionHeaders(
        _target(<String>[
          '// ==========',
          '// Section 1',
          '// ==========',
          '// ==========',
          '// Section 2',
          '// ==========',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(_texts(consecutive), <String>['Section 1', 'Section 2']);
    });

    test('handles nested separators', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '// ==============',
          '// Major Section',
          '// ==============',
          '',
          '// ----------',
          '// Subsection',
          '// ----------',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'^// [-=]+\n^// (?<label>[^\n]+?)\n^// [-=]+$',
        ),
      );
      expect(_texts(headers), <String>['Major Section', 'Subsection']);
    });

    test('handles overlapping section headers without duplicates', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '// ==========',
          '// Section 1',
          '// ==========',
          '// Section 2',
          '// ==========',
          '// ==========',
          '// Section 3',
          '// ===========',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'^// =+\n^// (?<label>[^\n]+?)\n^// =+$',
        ),
      );
      expect(headers, hasLength(2));
      expect(headers[0].text, 'Section 1');
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);
      expect(headers[1].text, 'Section 3');
      expect(headers[1].range.startLineNumber, 6);
      expect(headers[1].range.endLineNumber, 8);
    });

    test('handles partially overlapping multiline section headers', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '// ================',
          '// Major Section 1',
          '// ================',
          '// --------',
          '// Subsection 1.1',
          '// --------',
          '// ================',
          '// Major Section 2',
          '// ================',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'^// [-=]+\n^// (?<label>[^\n]+?)\n^// [-=]+$',
        ),
      );
      expect(_texts(headers), <String>[
        'Major Section 1',
        'Subsection 1.1',
        'Major Section 2',
      ]);
      expect(headers[0].range.startLineNumber, 1);
      expect(headers[0].range.endLineNumber, 3);
      expect(headers[1].range.startLineNumber, 4);
      expect(headers[1].range.endLineNumber, 6);
      expect(headers[2].range.startLineNumber, 7);
      expect(headers[2].range.endLineNumber, 9);
    });

    test('strips the block comment end token from mark labels', () {
      final List<String> lines = <String>[
        '<!-- MARK: Html Section -->',
        '/* MARK: - C Section */',
        '<!-- MARK: Spaced Section   -->   ',
        '<!-- MARK: -->',
        '<!-- MARK: - -->',
        '// MARK: Line Comment Section */ trailing',
        '// MARK: Regex /foo.*/',
        '/* closed */ // MARK: After Closed Comment */',
      ];
      const FindSectionHeaderOptions base = FindSectionHeaderOptions(
        findMarkSectionHeaders: true,
        markSectionHeaderRegex: r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$',
        blockCommentStartToken: '<!--',
        blockCommentEndToken: '-->',
      );
      const FindSectionHeaderOptions cOptions = FindSectionHeaderOptions(
        findMarkSectionHeaders: true,
        markSectionHeaderRegex: r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$',
        blockCommentStartToken: '/*',
        blockCommentEndToken: '*/',
      );

      List<Map<String, Object?>> rows(FindSectionHeaderOptions options) => [
        for (final SectionHeader header in findSectionHeaders(
          _target(lines),
          options,
        ))
          <String, Object?>{
            'line': header.range.startLineNumber,
            'text': header.text,
            'hasSeparatorLine': header.hasSeparatorLine,
          },
      ];

      expect(rows(base), <Map<String, Object?>>[
        <String, Object?>{
          'line': 1,
          'text': 'Html Section',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 2,
          'text': 'C Section */',
          'hasSeparatorLine': true,
        },
        <String, Object?>{
          'line': 3,
          'text': 'Spaced Section',
          'hasSeparatorLine': false,
        },
        <String, Object?>{'line': 5, 'text': '', 'hasSeparatorLine': true},
        <String, Object?>{
          'line': 6,
          'text': 'Line Comment Section */ trailing',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 7,
          'text': 'Regex /foo.*/',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 8,
          'text': 'After Closed Comment */',
          'hasSeparatorLine': false,
        },
      ]);
      expect(rows(cOptions), <Map<String, Object?>>[
        <String, Object?>{
          'line': 1,
          'text': 'Html Section -->',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 2,
          'text': 'C Section',
          'hasSeparatorLine': true,
        },
        <String, Object?>{
          'line': 3,
          'text': 'Spaced Section   -->   ',
          'hasSeparatorLine': false,
        },
        <String, Object?>{'line': 4, 'text': '->', 'hasSeparatorLine': true},
        <String, Object?>{'line': 5, 'text': '-->', 'hasSeparatorLine': true},
        <String, Object?>{
          'line': 6,
          'text': 'Line Comment Section */ trailing',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 7,
          'text': 'Regex /foo.*/',
          'hasSeparatorLine': false,
        },
        <String, Object?>{
          'line': 8,
          'text': 'After Closed Comment */',
          'hasSeparatorLine': false,
        },
      ]);
    });

    test('keeps the separator when the comment end token is split', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>['<!-- MARK: - -->', '<!-- MARK: -->']),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'\bMARK:\s*(?<separator>[- ]*)\s*(?<label>.*)$',
          blockCommentStartToken: '<!--',
          blockCommentEndToken: '-->',
        ),
      );
      expect(
        headers
            .map(
              (SectionHeader h) => <String, Object?>{
                'line': h.range.startLineNumber,
                'text': h.text,
                'hasSeparatorLine': h.hasSeparatorLine,
              },
            )
            .toList(),
        <Map<String, Object?>>[
          <String, Object?>{'line': 1, 'text': '', 'hasSeparatorLine': true},
        ],
      );
    });

    test('determines the block comment context from the captured text', () {
      final List<String> lines = <String>[
        '<!-- MARK: Section -->',
        '<!-- MARK: - -> -->',
      ];
      const FindSectionHeaderOptions commentStartInRegex =
          FindSectionHeaderOptions(
            findMarkSectionHeaders: true,
            markSectionHeaderRegex: r'^<!--\s*MARK:\s*(?<label>.*)$',
            blockCommentStartToken: '<!--',
            blockCommentEndToken: '-->',
          );
      const FindSectionHeaderOptions nonContiguousCaptures =
          FindSectionHeaderOptions(
            findMarkSectionHeaders: true,
            markSectionHeaderRegex:
                r'\bMARK:\s*(?<separator>-?)\s*(?<label>.*?)\s*-->$',
            blockCommentStartToken: '<!--',
            blockCommentEndToken: '-->',
          );

      List<Map<String, Object?>> rows(FindSectionHeaderOptions options) => [
        for (final SectionHeader h in findSectionHeaders(
          _target(lines),
          options,
        ))
          <String, Object?>{
            'text': h.text,
            'hasSeparatorLine': h.hasSeparatorLine,
          },
      ];

      expect(rows(commentStartInRegex), <Map<String, Object?>>[
        <String, Object?>{'text': 'Section', 'hasSeparatorLine': false},
        <String, Object?>{'text': '- ->', 'hasSeparatorLine': false},
      ]);
      expect(rows(nonContiguousCaptures), <Map<String, Object?>>[
        <String, Object?>{'text': 'Section', 'hasSeparatorLine': false},
        <String, Object?>{'text': '->', 'hasSeparatorLine': true},
      ]);
    });

    test('supports identical block comment start and end tokens', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>[
          '""" MARK: Doc Section """',
          '"""closed""" # MARK: Quote """',
        ]),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$',
          blockCommentStartToken: '"""',
          blockCommentEndToken: '"""',
        ),
      );
      expect(_texts(headers), <String>['Doc Section', 'Quote """']);
    });

    test('keeps labels unchanged when no block comment tokens are given', () {
      final List<String> lines = <String>['<!-- MARK: Html Section -->'];
      final List<SectionHeader> withoutTokens = findSectionHeaders(
        _target(lines),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex:
              r'\bMARK:\s*(?<separator>\-?)\s*(?<label>.*)$',
        ),
      );
      final List<SectionHeader> customRegex = findSectionHeaders(
        _target(lines),
        const FindSectionHeaderOptions(
          findMarkSectionHeaders: true,
          markSectionHeaderRegex: r'\bMARK:\s*(?<label>\w+ \w+)',
          blockCommentStartToken: '<!--',
          blockCommentEndToken: '-->',
        ),
      );
      expect(_texts(withoutTokens), <String>['Html Section -->']);
      expect(_texts(customRegex), <String>['Html Section']);
    });

    test('no config / region disabled yields no region headers', () {
      final List<SectionHeader> headers = findSectionHeaders(
        _target(<String>['// #region Section']),
        const FindSectionHeaderOptions(
          findRegionSectionHeaders: true,
          findMarkSectionHeaders: false,
          markSectionHeaderRegex: '',
        ),
      );
      expect(headers, isEmpty);
    });

    test('takes region labels from the folding start marker label group', () {
      List<Map<String, Object?>> regionHeaders(
        List<String> lines,
        String start,
      ) => [
        for (final SectionHeader h in findSectionHeaders(
          _target(lines),
          FindSectionHeaderOptions(
            findRegionSectionHeaders: true,
            findMarkSectionHeaders: false,
            markSectionHeaderRegex: '',
            foldingMarkers: SectionHeaderFoldingMarkers(start: RegExp(start)),
          ),
        ))
          <String, Object?>{
            'text': h.text,
            'line': h.range.startLineNumber,
            'startColumn': h.range.startColumn,
            'endColumn': h.range.endColumn,
          },
      ];

      expect(
        regionHeaders(<String>[
          '<!-- #region Html Section -->',
          '<!-- #region -->',
          '  <!--#region Indented-->',
        ], r'^\s*<!--\s*#?region\b\s*(?<label>.*?)\s*-->'),
        <Map<String, Object?>>[
          <String, Object?>{
            'text': 'Html Section',
            'line': 1,
            'startColumn': 14,
            'endColumn': 26,
          },
          <String, Object?>{
            'text': 'Indented',
            'line': 3,
            'startColumn': 15,
            'endColumn': 23,
          },
        ],
      );
      expect(
        regionHeaders(<String>[
          '/* #region Css Section */',
          '/* #region */',
        ], r'^\s*/\*\s*#region\b\s*(?<label>.*?)\s*\*/'),
        <Map<String, Object?>>[
          <String, Object?>{
            'text': 'Css Section',
            'line': 1,
            'startColumn': 12,
            'endColumn': 23,
          },
        ],
      );
      expect(
        regionHeaders(<String>[
          '// #region Ts Section',
          '// #region',
        ], r'^\s*//\s*#?region\b'),
        <Map<String, Object?>>[
          <String, Object?>{
            'text': 'Ts Section',
            'line': 1,
            'startColumn': 11,
            'endColumn': 22,
          },
        ],
      );
    });
  });

  group('minimap section headers', () {
    test('foldingRules.markers.start from the language configuration wins over '
        'the built-in region pattern (sectionHeaders.ts:109-117)', () {
      // Upstream `createOptions` reads
      // `languageConfigurationService.getLanguageConfiguration(languageId)
      // .foldingRules`, and `collectRegionHeaders` uses
      // `foldingRules.markers.start` (`findSectionHeaders.ts:63-80`).
      const LanguageConfiguration custom = LanguageConfiguration(
        comments: CommentRule(
          lineComment: '//',
          blockComment: BlockCommentConfig(start: '/*', end: '*/'),
        ),
        foldingRules: FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*//\s*CUSTOM-REGION\b',
            end: r'^\s*//\s*CUSTOM-ENDREGION\b',
          ),
        ),
      );
      final SectionHeaderLanguageConfig config = sectionHeaderLanguageConfigFor(
        'typescript',
        languageConfiguration: custom,
      );
      expect(config.foldingMarkers, isNotNull);
      expect(config.foldingMarkers!.start.pattern, r'^\s*//\s*CUSTOM-REGION\b');

      final Document document = _document(<String>[
        '// #region Builtin',
        '// CUSTOM-REGION Custom',
        'x',
        '// CUSTOM-ENDREGION',
      ]);
      addTearDown(document.dispose);
      final List<SectionHeader> headers = findMinimapSectionHeaders(
        document,
        languageId: 'typescript',
        minimapOptions: const <String, Object?>{
          'showRegionSectionHeaders': true,
          'showMarkSectionHeaders': false,
        },
        languageConfiguration: custom,
      );
      // Only the configured marker matches; the built-in `#region` pattern
      // is not used when the configuration declares its own markers.
      expect(headers.length, 1);
      expect(headers.single.range.startLineNumber, 2);
      expect(headers.single.text, 'Custom');
    });

    test(
      'an explicit foldingMarkers argument still overrides the configuration '
      '(and the configuration overrides the built-in map)',
      () {
        const LanguageConfiguration custom = LanguageConfiguration(
          comments: CommentRule(lineComment: '//'),
          foldingRules: FoldingRules(
            markers: FoldingMarkers(
              start: r'^\s*//\s*CFG\b',
              end: r'^\s*//\s*ENDCFG\b',
            ),
          ),
        );
        final SectionHeaderLanguageConfig withArgument =
            sectionHeaderLanguageConfigFor(
              'typescript',
              languageConfiguration: custom,
              foldingMarkers: SectionHeaderFoldingMarkers(
                start: RegExp(r'^\s*//\s*ARG\b'),
              ),
            );
        expect(withArgument.foldingMarkers!.start.pattern, r'^\s*//\s*ARG\b');

        // Without a configuration the built-in per-language pattern applies.
        final SectionHeaderLanguageConfig builtin =
            sectionHeaderLanguageConfigFor('typescript');
        expect(builtin.foldingMarkers, isNotNull);

        // A configuration without markers falls back to the built-in map too.
        const LanguageConfiguration noMarkers = LanguageConfiguration(
          comments: CommentRule(lineComment: '//'),
        );
        expect(
          sectionHeaderLanguageConfigFor(
            'typescript',
            languageConfiguration: noMarkers,
          ).foldingMarkers!.start.pattern,
          builtin.foldingMarkers!.start.pattern,
        );
      },
    );

    test('resolves language options for known and unknown languages', () {
      final FindSectionHeaderOptions? ts = sectionHeaderOptionsFor(
        language: sectionHeaderLanguageConfigFor('typescript'),
        minimapOptions: const <String, Object?>{
          'showRegionSectionHeaders': false,
          'showMarkSectionHeaders': true,
          'markSectionHeaderRegex': r'CUSTOM:\s*(?<label>.*)$',
        },
      );
      expect(ts, isNotNull);
      expect(ts!.findRegionSectionHeaders, isFalse);
      expect(ts.findMarkSectionHeaders, isTrue);
      expect(ts.markSectionHeaderRegex, r'CUSTOM:\s*(?<label>.*)$');
      expect(ts.foldingMarkers, isNotNull);

      expect(
        sectionHeaderOptionsFor(
          language: sectionHeaderLanguageConfigFor('plaintext'),
        ),
        isNull,
      );
    });

    test('finds region + mark headers and filters mark headers by token', () {
      final Document document = _document(<String>[
        '// #region Intro',
        '// MARK: Details',
        'const s = "MARK: Not a comment";',
        '// #region Outro',
      ]);
      addTearDown(document.dispose);

      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registerBuiltinTokenizers(registry);
      final SectionHeaderCommentChecker? isInComment =
          createTokenizationCommentChecker(
            registry: registry,
            languageId: 'typescript',
            text: document.getValue(),
          );
      expect(isInComment, isNotNull);
      expect(isInComment!(2, 4), isTrue);
      expect(isInComment(3, 18), isFalse);

      final List<SectionHeader> unfiltered = findMinimapSectionHeaders(
        document,
        languageId: 'typescript',
      );
      // Upstream concatenates region headers before mark headers.
      expect(_texts(unfiltered), <String>[
        'Intro',
        'Outro',
        'Details',
        'Not a comment";',
      ]);

      final List<SectionHeader> filtered = findMinimapSectionHeaders(
        document,
        languageId: 'typescript',
        isInComment: isInComment,
      );
      expect(_texts(filtered), <String>['Intro', 'Outro', 'Details']);
      expect(filtered.first.shouldBeInComments, isFalse);
      expect(filtered[2].shouldBeInComments, isTrue);
      expect(filtered[2].range.startLineNumber, 2);
    });

    test('an unregistered language drops mark headers (upstream Other token)',
        () {
      final Document document = _document(<String>[
        '// #region Intro',
        '// MARK: Details',
        '// #region Outro',
      ]);
      addTearDown(document.dispose);

      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registerBuiltinTokenizers(registry);
      // `dart` has a comment language configuration (so both kinds of header
      // are found) but no tokenizer is registered for it.
      expect(registry.supportFor('dart'), isNull);

      final SectionHeaderCommentChecker? isInComment =
          createTokenizationCommentChecker(
            registry: registry,
            languageId: 'dart',
            text: document.getValue(),
          );
      expect(isInComment, isNotNull);
      // Upstream `SectionHeaderDetector.updateDecorations` asks the model's
      // tokenization, which upstream `safeTokenize` always satisfies: an
      // unregistered language yields `nullTokenizeEncoded`, i.e. one `text`
      // (`StandardTokenType.Other`) token per line. `Other` is not `Comment`,
      // so the mark header is filtered out — there is no "no tokenizer, keep
      // the headers" branch (the old nullable checker was a port deviation).
      expect(isInComment!(2, 4), isFalse);

      final List<SectionHeader> filtered = findMinimapSectionHeaders(
        document,
        languageId: 'dart',
        isInComment: isInComment,
      );
      // Region headers (`shouldBeInComments: false`) pass through unchanged.
      expect(_texts(filtered), <String>['Intro', 'Outro']);
    });

    test('honours showRegionSectionHeaders / showMarkSectionHeaders', () {
      final Document document = _document(<String>[
        '// #region Intro',
        '// MARK: Details',
        '// #region Outro',
      ]);
      addTearDown(document.dispose);

      expect(
        _texts(
          findMinimapSectionHeaders(
            document,
            languageId: 'typescript',
            minimapOptions: const <String, Object?>{
              'showRegionSectionHeaders': false,
            },
          ),
        ),
        <String>['Details'],
      );
      expect(
        _texts(
          findMinimapSectionHeaders(
            document,
            languageId: 'typescript',
            minimapOptions: const <String, Object?>{
              'showMarkSectionHeaders': false,
            },
          ),
        ),
        <String>['Intro', 'Outro'],
      );
      expect(
        findMinimapSectionHeaders(
          document,
          languageId: 'typescript',
          minimapOptions: const <String, Object?>{
            'showRegionSectionHeaders': false,
            'showMarkSectionHeaders': false,
          },
        ),
        isEmpty,
      );
    });

    test('strips block comment closers while computing mark headers', () {
      final Document document = _document(<String>[
        '/* MARK: - Block Section */',
        '/* #region */',
      ]);
      addTearDown(document.dispose);
      final List<SectionHeader> headers = findMinimapSectionHeaders(
        document,
        languageId: 'typescript',
      );
      expect(_texts(headers), <String>['Block Section']);
      expect(headers.single.hasSeparatorLine, isTrue);
    });

    test('returns no headers for a language without comments or markers', () {
      final Document document = _document(<String>[
        'MARK: Text',
        '// #region Text',
      ]);
      addTearDown(document.dispose);
      expect(
        findMinimapSectionHeaders(document, languageId: 'plaintext'),
        isEmpty,
      );
      // Dart has a language config but no built-in tokenizer; region/mark
      // headers are still computed (the host decides how to filter comments).
      expect(
        _texts(findMinimapSectionHeaders(document, languageId: 'dart')),
        <String>['Text', 'Text'],
      );
    });
  });

  group('minimap render layout', () {
    test('positions labels by line and stacks nearby headers', () {
      final List<SectionHeader> headers = <SectionHeader>[
        _header(1, text: 'Intro'),
        _header(2, text: 'Nested'),
        _header(5, text: 'Later', separator: true),
        _header(100, text: 'Offscreen'),
      ];
      final List<MinimapSectionHeaderLayout> layout =
          layoutMinimapSectionHeaders(
            headers,
            scrollTop: 0,
            lineHeight: 20,
            height: 100,
          );
      expect(layout, hasLength(3));
      // Line 1 -> y 0; line 2 (y 2) is pushed below line 1's 13.5px fill;
      // line 5 (y 8) is pushed below line 2's fill as well.
      expect(layout[0].backgroundFillY, 0);
      expect(layout[1].backgroundFillY, closeTo(13.5, 0.001));
      expect(layout[2].backgroundFillY, closeTo(27.0, 0.001));
      expect(layout[2].hasSeparatorLine, isTrue);
      expect(layout[2].header.text, 'Later');
    });

    test(
      'drops headers with neither text nor separator and follows scroll',
      () {
        final List<SectionHeader> headers = <SectionHeader>[
          _header(1, text: ''),
          _header(2, text: '', separator: true),
          _header(30, text: 'Visible'),
          _header(51, text: 'Below'),
        ];
        // scrollTop 200 with lineHeight 20 -> 20 minimap px.
        final List<MinimapSectionHeaderLayout> layout =
            layoutMinimapSectionHeaders(
              headers,
              scrollTop: 200,
              lineHeight: 20,
              height: 100,
            );
        // Line 1 has no text and no separator: dropped.
        // Line 2's separator: y = 2 - 20 = -18, still within the glyph room.
        expect(layout, hasLength(3));
        expect(layout[0].header.range.startLineNumber, 2);
        expect(layout[0].backgroundFillY, closeTo(-18, 0.001));
        expect(layout[0].hasSeparatorLine, isTrue);
        // Line 30 -> y = 58 - 20 = 38; line 51 -> y = 100 - 20 = 80.
        expect(layout[1].header.range.startLineNumber, 30);
        expect(layout[1].backgroundFillY, closeTo(38, 0.001));
        expect(layout[2].header.range.startLineNumber, 51);
        expect(layout[2].backgroundFillY, closeTo(80, 0.001));
      },
    );

    test('fits long labels with a middle ellipsis', () {
      double measure(String text) => text.length * 10.0;
      expect(
        fitMinimapSectionHeaderText(
          'Short',
          maxWidth: 100,
          measureWidth: measure,
        ),
        'Short',
      );
      expect(
        fitMinimapSectionHeaderText('', maxWidth: 100, measureWidth: measure),
        '',
      );
      // 11 chars = 110px > 100px; ellipsis = 10px;
      // maxCharCount = floor(90/10) - 1 = 8; half = 4, tail = 4 -> "Hell…orld".
      expect(
        fitMinimapSectionHeaderText(
          'Hello World',
          maxWidth: 100,
          measureWidth: measure,
        ),
        'Hell…orld',
      );
      // Whitespace before the split point moves the kept prefix left.
      // 7 chars = 70px; maxCharCount = floor(40/10) - 1 = 3; half = 2 ->
      // text[1] is a space, so half moves to 1; tail = 2 -> "a…ef".
      expect(
        fitMinimapSectionHeaderText(
          'a bcdef',
          maxWidth: 50,
          measureWidth: measure,
        ),
        'a…ef',
      );
      // Too narrow for any character: just the ellipsis.
      expect(
        fitMinimapSectionHeaderText(
          'abcdef',
          maxWidth: 20,
          measureWidth: measure,
        ),
        '…',
      );
    });

    test('painter repaints when section headers or their style change', () {
      final Document document = Document.create('line');
      addTearDown(document.dispose);
      final MinimapPainter base = _painter(
        document: document,
        headers: <SectionHeader>[_header(1, text: 'A')],
      );
      final MinimapPainter same = _painter(
        document: document,
        headers: <SectionHeader>[_header(1, text: 'A')],
      );
      expect(base.shouldRepaint(same), isFalse);
      expect(
        base.shouldRepaint(
          _painter(
            document: document,
            headers: <SectionHeader>[_header(1, text: 'B')],
          ),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          _painter(
            document: document,
            headers: <SectionHeader>[_header(1, text: 'A')],
            fontSize: 12,
          ),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          _painter(
            document: document,
            headers: <SectionHeader>[_header(1, text: 'A')],
            letterSpacing: 2,
          ),
        ),
        isTrue,
      );
    });

    testWidgets('EditorMinimap passes section headers to the painter', (
      WidgetTester tester,
    ) async {
      final Document document = _document(<String>[
        for (int i = 1; i <= 100; i++) 'line $i',
      ]);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(document.dispose);
      addTearDown(scroll.dispose);
      scroll.applyMetrics(
        contentWidth: 500,
        contentHeight: 2000,
        viewportWidth: 500,
        viewportHeight: 200,
      );
      final List<SectionHeader> headers = <SectionHeader>[
        _header(1, text: 'Intro'),
        _header(2, text: 'Nested', separator: true),
        _header(60, text: 'Later'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 84,
            height: 200,
            child: EditorMinimap(
              document: document,
              scroll: scroll,
              colors: SemiCodeTheme.vs.colors,
              lineHeight: 20,
              sectionHeaders: headers,
              sectionHeaderFontSize: 11,
              sectionHeaderLetterSpacing: 2,
            ),
          ),
        ),
      );
      await tester.pump();

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('monaco-minimap')),
      );
      expect(paint.painter, isA<MinimapPainter>());
      final MinimapPainter painter = paint.painter! as MinimapPainter;
      expect(painter.sectionHeaders, same(headers));
      expect(painter.sectionHeaderFontSize, 11);
      expect(painter.sectionHeaderLetterSpacing, 2);
      expect(tester.takeException(), isNull);

      // Paint directly: labels, separator lines and empty labels must not throw
      // when there is no text style context from a widget.
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      painter.paint(canvas, const Size(84, 200));
      recorder.endRecording().dispose();
      expect(tester.takeException(), isNull);
    });
  });
}
