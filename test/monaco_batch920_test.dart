// batch920 — replay of tool/ts2dart/_batch920_truth.json, recorded from the
// real `inlineEditsView.ts` module-level helpers (`_growEdits` driving
// `growEditsToEntireWord` / `growEditsUntilWhitespace`, the diff predicates and
// `createEmptyViewData`).
//
// The Dart side drives the **real port** and compares against the recording.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/text/abstract_text.dart'
    show StringText;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch920_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// The truth harness's `mkDetailed(...)` shape: a `DetailedLineRangeMapping`
/// with only the three fields the predicates read.
DetailedLineRangeMapping _mkDetailed(
  int oSl,
  int oEl,
  int mSl,
  int mEl,
  List<RangeMapping> inner,
) =>
    DetailedLineRangeMapping(
      LineRange(oSl, oEl),
      LineRange(mSl, mEl),
      inner,
    );

RangeMapping _mkRangeMapping(int oSl, int oSc, int oEl, int oEc, int mSl, int mSc,
        int mEl, int mEc) =>
    RangeMapping(Range(oSl, oSc, oEl, oEc), Range(mSl, mSc, mEl, mEc));

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch920 inlineEditsView helpers (truth replay)', () {
    test('createEmptyViewData matches truth', () {
      final Map<String, Object?> expected =
          truth['createEmptyViewData']! as Map<String, Object?>;
      final dynamic data = createEmptyViewData();
      expect(data.cursorColumnDistance, expected['cursorColumnDistance']);
      expect(data.cursorLineDistance, expected['cursorLineDistance']);
      expect(data.lineCountOriginal, expected['lineCountOriginal']);
      expect(data.lineCountModified, expected['lineCountModified']);
      expect(data.characterCountOriginal, expected['characterCountOriginal']);
      expect(data.characterCountModified, expected['characterCountModified']);
      expect(data.disjointReplacements, expected['disjointReplacements']);
      expect(data.sameShapeReplacements, expected['sameShapeReplacements']);
    });

    test('growEdits matches truth', () {
      final List<Object?> cases = truth['grow']! as List<Object?>;
      final Map<String, (String, List<TextReplacement> Function(String))>
          builders = <String, (String, List<TextReplacement> Function(String))>{
        'grow-to-word-both-sides': (
          'const fooBar = baz;',
          (String text) => <TextReplacement>[
                TextReplacement(Range(1, 8, 1, 10), 'qux'),
              ],
        ),
        'grow-until-whitespace': (
          'const fooBar = baz;',
          (String text) => <TextReplacement>[
                TextReplacement(Range(1, 8, 1, 10), 'qux'),
              ],
        ),
        'touching-merges': (
          'aaa bbb',
          (String text) => <TextReplacement>[
                TextReplacement(Range(1, 2, 1, 2), 'x'),
                TextReplacement(Range(1, 3, 1, 3), 'y'),
              ],
        ),
        'insertion-empty-range': (
          'abc def',
          (String text) => <TextReplacement>[
                TextReplacement(Range(1, 5, 1, 5), 'Z'),
              ],
        ),
      };

      for (final Object? raw in cases) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (String, List<TextReplacement> Function(String)) entry =
            builders[name]!;
        final StringText text = StringText(entry.$1);
        final List<TextReplacement> input = entry.$2(entry.$1);

        // The truth used `growEditsToEntireWord` for the word cases and
        // `growEditsUntilWhitespace` otherwise.
        final bool isWord =
            name == 'grow-to-word-both-sides' || name == 'touching-merges';
        final List<TextReplacement> actual = isWord
            ? growEditsToEntireWord(input, text)
            : growEditsUntilWhitespace(input, text);

        final List<Map<String, Object?>> expected =
            (c['result']! as List<Object?>).cast<Map<String, Object?>>();
        expect(actual.length, expected.length, reason: name);
        for (int i = 0; i < expected.length; i++) {
          expect(actual[i].text, expected[i]['text'], reason: '$name[$i].text');
          expect(actual[i].range.startLineNumber, expected[i]['sl'],
              reason: '$name[$i].sl');
          expect(actual[i].range.startColumn, expected[i]['sc'],
              reason: '$name[$i].sc');
          expect(actual[i].range.endLineNumber, expected[i]['el'],
              reason: '$name[$i].el');
          expect(actual[i].range.endColumn, expected[i]['ec'],
              reason: '$name[$i].ec');
        }
      }
    });

    test('isSingleLineInsertion matches truth', () {
      final Map<String, List<DetailedLineRangeMapping>> cases =
          <String, List<DetailedLineRangeMapping>>{
        'one-word-insert': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 2, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
          ]),
        ],
        'replace-not-insert': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 2, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 8, 1, 5, 1, 8),
          ]),
        ],
        'multi-line-insert': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 3, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 5, 1, 5, 2, 1),
          ]),
        ],
        'empty': <DetailedLineRangeMapping>[],
      };
      final Map<String, Object?> predicates =
          truth['predicates']! as Map<String, Object?>;
      for (final Object? raw in predicates['isSingleLineInsertion']!
          as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(isSingleLineInsertion(cases[name]!), c['value'],
            reason: name);
      }
    });

    test('isSingleMultiLineInsertion matches truth', () {
      final Map<String, List<DetailedLineRangeMapping>> cases =
          <String, List<DetailedLineRangeMapping>>{
        'multi-line-insert': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 3, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 5, 1, 5, 2, 1),
          ]),
        ],
        'single-line': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 2, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
          ]),
        ],
        'two-inner': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 2, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
            _mkRangeMapping(1, 9, 1, 9, 1, 9, 1, 10),
          ]),
        ],
        'not-empty-original': <DetailedLineRangeMapping>[
          _mkDetailed(1, 2, 1, 3, <RangeMapping>[
            _mkRangeMapping(1, 5, 1, 6, 1, 5, 2, 1),
          ]),
        ],
      };
      final Map<String, Object?> predicates =
          truth['predicates']! as Map<String, Object?>;
      for (final Object? raw in predicates['isSingleMultiLineInsertion']!
          as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(isSingleMultiLineInsertion(cases[name]!), c['value'],
            reason: name);
      }
    });

    test('isSingleLineInsertionAfterPosition matches truth', () {
      final Map<String, (Position?, List<DetailedLineRangeMapping>)> cases =
          <String, (Position?, List<DetailedLineRangeMapping>)>{
        'insert-before-cursor': (
          Position(1, 20),
          <DetailedLineRangeMapping>[
            _mkDetailed(1, 2, 1, 2, <RangeMapping>[
              _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
            ]),
          ],
        ),
        'insert-after-cursor': (
          Position(1, 3),
          <DetailedLineRangeMapping>[
            _mkDetailed(1, 2, 1, 2, <RangeMapping>[
              _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
            ]),
          ],
        ),
        'null-position': (
          null,
          <DetailedLineRangeMapping>[
            _mkDetailed(1, 2, 1, 2, <RangeMapping>[
              _mkRangeMapping(1, 5, 1, 5, 1, 5, 1, 8),
            ]),
          ],
        ),
      };
      final Map<String, Object?> predicates =
          truth['predicates']! as Map<String, Object?>;
      for (final Object? raw in predicates['isSingleLineInsertionAfterPosition']!
          as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (Position?, List<DetailedLineRangeMapping>) entry = cases[name]!;
        expect(
          isSingleLineInsertionAfterPosition(entry.$2, entry.$1),
          c['value'],
          reason: name,
        );
      }
    });
  });
}
