// Upstream-derived acceptance tests for the ITextModel surface that the Dart
// `TextModel` wrapper exposes.
//
// Expectations come from the frozen VS Code HEAD runtime capture
// `reference/upstream_piece_tree_reference.json`, whose `valueLengthCases` are
// replayed from `src/vs/editor/test/common/model/textModel.test.ts`
// (`getValueLengthInRange`, `getValueLengthInRange different EOL`,
// `getLineFirstNonWhitespaceColumn`, `TextModelData.fromString`).
//
// Coverage note for MON-CORE-03: the Dart TextModel wrapper intentionally does
// not implement the whole ITextModel surface. Missing API (recorded as remaining
// MON-CORE-03 gaps, not asserted here because there is nothing to call):
// `validatePosition`, `validateRange`, `modifyPosition`, `setValue`,
// `mightContainRTL`, `getLinesContent`, `getCharacterCountInRange`,
// `getLineLastNonWhitespaceColumn`, `createSnapshot`, `findMatches`,
// `normalizeIndentation`, tokenization / model services.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic> _loadReference() => jsonDecode(
        File('test/monaco/textbuffer/reference/upstream_piece_tree_reference.json')
            .readAsStringSync()) as Map<String, dynamic>;

int _eolPreference(String name) => switch (name) {
      'lf' => EndOfLinePreference.lf,
      'crlf' => EndOfLinePreference.crlf,
      _ => EndOfLinePreference.textDefined,
    };

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<dynamic> valueLengthCases =
      reference['valueLengthCases'] as List<dynamic>;

  group('TextModel.getValueLengthInRange / getValueInRange', () {
    test('matches Upstream for CRLF and LF documents across EOL preferences',
        () {
      final List<dynamic> cases = valueLengthCases
          .where((dynamic e) =>
              (e as Map<String, dynamic>)['results'] != null)
          .toList();
      expect(cases, hasLength(2));
      for (final dynamic entry in cases) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model =
            TextModel.createFromString(c['text'] as String);
        expect(model.getEOL(),
            c['text'].toString().contains('\r\n') ? '\r\n' : '\n');
        for (final dynamic rowEntry in c['results'] as List<dynamic>) {
          final Map<String, dynamic> row = rowEntry as Map<String, dynamic>;
          final List<dynamic> r = row['range'] as List<dynamic>;
          final Range range = Range(
              r[0] as int, r[1] as int, r[2] as int, r[3] as int);
          final int eol = _eolPreference(row['eol'] as String);
          expect(model.getValueLengthInRange(range, eol), row['length'],
              reason:
                  'getValueLengthInRange(${row['range']}, eol=${row['eol']}) '
                  'on ${c['text']}');
          if (row['value'] != null) {
            expect(model.getValueInRange(range, eol), row['value'],
                reason:
                    'getValueInRange(${row['range']}, eol=${row['eol']}) '
                    'on ${c['text']}');
          }
        }
        model.dispose();
      }
    });

    test('concrete CRLF regression: cross-line length and EOL passthrough', () {
      // Direct assertions for the two defects fixed in TextModel:
      //  * getValueLengthInRange did not compensate for EOL length differences;
      //  * getValueInRange ignored the requested EOL.
      final TextModel crlf =
          TextModel.createFromString('My First Line\r\nMy Second Line\r\nMy Third Line');
      expect(crlf.getValueLengthInRange(Range(1, 1, 2, 1)), 15);
      expect(crlf.getValueLengthInRange(
          Range(1, 1, 2, 1), EndOfLinePreference.lf), 14);
      expect(crlf.getValueLengthInRange(
          Range(1, 1, 2, 1), EndOfLinePreference.crlf), 15);
      expect(crlf.getValueInRange(Range(1, 1, 2, 1)), 'My First Line\r\n');
      expect(
          crlf.getValueInRange(Range(1, 1, 2, 1), EndOfLinePreference.lf),
          'My First Line\n');
      expect(
          crlf.getValueInRange(Range(1, 1, 2, 1), EndOfLinePreference.crlf),
          'My First Line\r\n');
      crlf.dispose();

      final TextModel lf =
          TextModel.createFromString('My First Line\nMy Second Line\nMy Third Line');
      expect(lf.getValueLengthInRange(Range(1, 1, 2, 1)), 14);
      expect(lf.getValueLengthInRange(
          Range(1, 1, 2, 1), EndOfLinePreference.crlf), 15);
      expect(lf.getValueInRange(Range(1, 1, 2, 1)), 'My First Line\n');
      expect(
          lf.getValueInRange(Range(1, 1, 2, 1), EndOfLinePreference.crlf),
          'My First Line\r\n');
      lf.dispose();
    });
  });

  group('TextModel reads', () {
    test('getLineFirstNonWhitespaceColumn matches Upstream', () {
      final Map<String, dynamic> c = valueLengthCases[2] as Map<String, dynamic>;
      final TextModel model =
          TextModel.createFromString(c['firstText'] as String);
      final List<int> expected =
          (c['firstNonWhitespace'] as List<dynamic>).cast<int>();
      expect(expected.length, model.getLineCount());
      for (int i = 0; i < expected.length; i++) {
        expect(model.getLineFirstNonWhitespaceColumn(i + 1), expected[i],
            reason: 'getLineFirstNonWhitespaceColumn(${i + 1})');
      }
      model.dispose();
    });

    test('TextModelData.fromString: EOL, lines and value', () {
      final Map<String, dynamic> c = valueLengthCases[3] as Map<String, dynamic>;
      for (final dynamic entry in c['dataCases'] as List<dynamic>) {
        final Map<String, dynamic> row = entry as Map<String, dynamic>;
        final TextModel model =
            TextModel.createFromString(row['text'] as String);
        expect(model.getEOL(), row['eol'], reason: 'EOL for ${row['text']}');
        final List<dynamic> expectedLines = row['lines'] as List<dynamic>;
        expect(model.getLineCount(), expectedLines.length);
        for (int i = 0; i < expectedLines.length; i++) {
          expect(model.getLineContent(i + 1), expectedLines[i],
              reason: 'line ${i + 1} for ${row['text']}');
        }
        expect(model.getValue(), expectedLines.join(model.getEOL()));
        model.dispose();
      }
    });

  });
}
