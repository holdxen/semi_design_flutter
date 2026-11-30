// batch921 — replay of tool/ts2dart/_batch921_truth.json, recorded from the
// real `ghostTextView.ts` `computeGhostTextViewData`.
//
// The Dart side drives the **real port** (`computeGhostTextViewData`) with the
// same `GhostText` / `GhostTextReplacement` shapes and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/column_range.dart'
    show ColumnRange;
import 'package:semi_design_flutter/src/monaco/editor/common/view_layout/line_decorations.dart'
    show LineDecoration;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/inline_decorations.dart'
    show InlineDecoration, InlineDecorationType;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/ghost_text.dart'
    show GhostText, GhostTextPart, GhostTextReplacement, IGhostTextLine;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/ghost_text/ghost_text_view.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch921_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeTextModel {
  _FakeTextModel(this._line);

  final String _line;

  String getLineContent(int lineNumber) => _line;
}

IGhostTextLine _ghLine(String line, [List<LineDecoration> decorations = const <LineDecoration>[]]) =>
    IGhostTextLine(line, decorations);

/// The `{ column, lines, preview }` literals the truth harness used become
/// real `GhostTextPart`s; `GhostTextPart` derives `lines` from `text`, so the
/// port needs one part per recorded multi-line entry — see [_parts].
GhostText _ghostText(int lineNumber, List<GhostTextPart> parts) =>
    GhostText(lineNumber, parts);

/// Builds the same part list as the truth harness from `(column, lines, preview)`.
/// `with-line-decorations` additionally carries one inline decoration on its
/// first line, matching the recorded `LineDecoration(1, 3, 'dec-a', Regular)`.
List<GhostTextPart> _parts(
        List<({int column, List<String> lines, bool preview})> specs,
        {String? name}) =>
    <GhostTextPart>[
      for (final ({int column, List<String> lines, bool preview}) s in specs)
        GhostTextPart(
          s.column,
          s.lines.join('\n'),
          s.preview,
          name == 'with-line-decorations'
              ? <InlineDecoration>[
                  InlineDecoration(Range(1, 1, 1, 3), 'dec-a',
                      InlineDecorationType.Regular),
                ]
              : const <InlineDecoration>[],
        ),
    ];

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch921 ghostTextView computeGhostTextViewData (truth replay)', () {
    test('computeGhostTextViewData matches truth', () {
      final List<Object?> cases = truth['cases']! as List<Object?>;
      for (final Object? raw in cases) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final _CaseSpec spec = _specs[name]!;

        // `GhostTextReplacement` derives its parts from `(columnRange, text)`
        // exactly as the source does; the recorded case used a single part.
        final Object ghostText = spec.isReplacement
            ? GhostTextReplacement(
                spec.lineNumber, spec.columnRange!, spec.parts.first.lines.join('\n'))
            : _ghostText(spec.lineNumber, _parts(spec.parts, name: name));
        final GhostTextViewData actual = computeGhostTextViewData(
          ghostText,
          _FakeTextModel(spec.text),
          'ghost-text',
        );

        // ---- inlineTexts ----
        final List<Map<String, Object?>> expectedInline =
            (c['inlineTexts']! as List<Object?>).cast<Map<String, Object?>>();
        expect(actual.inlineTexts.length, expectedInline.length,
            reason: '$name inlineTexts length');
        for (int i = 0; i < expectedInline.length; i++) {
          expect(actual.inlineTexts[i].column, expectedInline[i]['column'],
              reason: '$name inlineTexts[$i].column');
          expect(actual.inlineTexts[i].text, expectedInline[i]['text'],
              reason: '$name inlineTexts[$i].text');
          expect(actual.inlineTexts[i].preview, expectedInline[i]['preview'],
              reason: '$name inlineTexts[$i].preview');
          expect(
            actual.inlineTexts[i].lineDecorations.length,
            expectedInline[i]['lineDecorations'],
            reason: '$name inlineTexts[$i].lineDecorations',
          );
        }

        // ---- additionalLines ----
        final List<Map<String, Object?>> expectedLines =
            (c['additionalLines']! as List<Object?>).cast<Map<String, Object?>>();
        expect(actual.additionalLines.length, expectedLines.length,
            reason: '$name additionalLines length');
        for (int i = 0; i < expectedLines.length; i++) {
          expect(actual.additionalLines[i].content, expectedLines[i]['content'],
              reason: '$name additionalLines[$i].content');
          final List<Map<String, Object?>> expectedDecs =
              (expectedLines[i]['decorations']! as List<Object?>)
                  .cast<Map<String, Object?>>();
          expect(actual.additionalLines[i].decorations.length, expectedDecs.length,
              reason: '$name additionalLines[$i].decorations length');
          for (int j = 0; j < expectedDecs.length; j++) {
            final LineDecoration d = actual.additionalLines[i].decorations[j];
            expect(d.startColumn, expectedDecs[j]['start'],
                reason: '$name additionalLines[$i].decorations[$j].start');
            expect(d.endColumn, expectedDecs[j]['end'],
                reason: '$name additionalLines[$i].decorations[$j].end');
            expect(d.className, expectedDecs[j]['className'],
                reason: '$name additionalLines[$i].decorations[$j].className');
            expect(d.type, expectedDecs[j]['type'],
                reason: '$name additionalLines[$i].decorations[$j].type');
          }
        }

        // ---- hiddenRange ----
        final Object? expectedHidden = c['hiddenRange'];
        if (expectedHidden == null) {
          expect(actual.hiddenRange, isNull, reason: '$name hiddenRange');
        } else {
          final Map<String, Object?> h = expectedHidden as Map<String, Object?>;
          expect(actual.hiddenRange, isNotNull, reason: '$name hiddenRange');
          expect(actual.hiddenRange!.startColumn, h['start'],
              reason: '$name hiddenRange.start');
          expect(actual.hiddenRange!.endColumnExclusive, h['end'],
              reason: '$name hiddenRange.end');
        }

        // ---- additionalLinesOriginalSuffix ----
        final Object? expectedSuffix = c['additionalLinesOriginalSuffix'];
        if (expectedSuffix == null) {
          expect(actual.additionalLinesOriginalSuffix, isNull,
              reason: '$name additionalLinesOriginalSuffix');
        } else {
          final Map<String, Object?> s = expectedSuffix as Map<String, Object?>;
          expect(actual.additionalLinesOriginalSuffix, isNotNull,
              reason: '$name additionalLinesOriginalSuffix');
          expect(actual.additionalLinesOriginalSuffix!.lineNumber,
              s['lineNumber'],
              reason: '$name suffix.lineNumber');
          expect(actual.additionalLinesOriginalSuffix!.columnRange.startColumn,
              s['start'], reason: '$name suffix.start');
          expect(
              actual.additionalLinesOriginalSuffix!.columnRange.endColumnExclusive,
              s['end'],
              reason: '$name suffix.end');
        }
      }
    });

    test('ghostText constants match the source', () {
      expect(ghostTextClassName, 'ghost-text');
      expect(useSquigglesForWarning, isTrue);
    });

    test('GhostTextWidgetWarning.from reproduces the source shortcut', () {
      // `if (!warning) return undefined;`
      expect(GhostTextWidgetWarning.from(null), isNull);
    });
  });
}

class _CaseSpec {
  const _CaseSpec({
    required this.lineNumber,
    required this.parts,
    required this.text,
    this.isReplacement = false,
    this.columnRange,
  });

  final int lineNumber;
  final List<({int column, List<String> lines, bool preview})> parts;
  final String text;
  final bool isReplacement;
  final ColumnRange? columnRange;
}

/// Mirrors the six cases in `_batch921_truth.cjs`.
final Map<String, _CaseSpec> _specs = <String, _CaseSpec>{
  'single-line-part': const _CaseSpec(
    lineNumber: 1,
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 8, lines: <String>['foo'], preview: false),
    ],
    text: 'const x = 1;',
  ),
  'multi-line-part': const _CaseSpec(
    lineNumber: 1,
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 8, lines: <String>['foo', 'bar'], preview: false),
    ],
    text: 'const x = 1;',
  ),
  'two-parts-second-multiline': const _CaseSpec(
    lineNumber: 1,
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 8, lines: <String>['foo'], preview: false),
      (column: 10, lines: <String>['baz', 'qux'], preview: false),
    ],
    text: 'const x = 1;',
  ),
  'part-beyond-line-end': const _CaseSpec(
    lineNumber: 1,
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 20, lines: <String>['tail', 'more'], preview: true),
    ],
    text: 'short',
  ),
  'with-line-decorations': const _CaseSpec(
    lineNumber: 1,
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 3, lines: <String>['abc'], preview: false),
    ],
    text: 'abcdef',
  ),
  'replacement': _CaseSpec(
    lineNumber: 1,
    isReplacement: true,
    columnRange: ColumnRange(2, 5),
    parts: <({int column, List<String> lines, bool preview})>[
      (column: 2, lines: <String>['XY'], preview: false),
    ],
    text: 'abcdef',
  ),
};
