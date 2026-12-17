// Upstream-derived acceptance tests for the Dart `TextModel` wrapper.
//
// Expectations come from the frozen VS Code HEAD runtime capture
// `reference/upstream_text_model_reference.json`, produced by
// `reference/capture_upstream_text_model.mts` (real `TextModel` loaded through
// `src/vs/editor/test/common/testTextModel.ts`). No expectation in this file is
// generated from the Dart implementation.
//
// Ported Upstream cases (see reference README for the full mapping):
//  * `textModel.test.ts`: `TextModelData.fromString`, `getValueLengthInRange`
//    (`different EOL`), `validatePosition` (incl. surrogate pairs and floats),
//    `validateRange`, `modifyPosition`, `normalizeIndentation 1/2`,
//    `getLineFirst/LastNonWhitespaceColumn`, `#50471 getValueInRange with
//    invalid range`, `#71480 validatePosition/validateRange handle floats`,
//    `#119632 invalid range`, `TextModel.mightContainRTL`,
//    `TextModel.createSnapshot` (empty/BOM/regular/large).
//  * `textModelSearch.test.ts`: Simple/Case-sensitive/Whole-words find,
//    boundary regexes (`^`, `$`, `.*`, `^$`), multiline find 1-4, capturing
//    matches, `\n` matching CRLF, scoped searches and `findNext/PreviousMatch`.
//
// Dart type-level limits: `Position`/`Range` store `int`, so Upstream's NaN and
// fractional inputs cannot be passed here. The capture records those Upstream
// results under `unrepresentable`; the tests below assert they are documented
// rather than silently dropped.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart'
    show DecorationSpec;
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart'
    show DecorationOptionsLike;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show EndOfLinePreference, FindMatch, ITextSnapshot;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic> _loadReference() => jsonDecode(
        File('test/monaco/textbuffer/reference/upstream_text_model_reference.json')
            .readAsStringSync()) as Map<String, dynamic>;

int _eolPreference(String name) => switch (name) {
      'lf' => EndOfLinePreference.lf,
      'crlf' => EndOfLinePreference.crlf,
      _ => EndOfLinePreference.textDefined,
    };

Position _position(List<dynamic> p) => Position(p[0] as int, p[1] as int);

Range _range(List<dynamic> r) =>
    Range(r[0] as int, r[1] as int, r[2] as int, r[3] as int);

List<int> _rangeValues(FindMatch match) => <int>[
      match.range.startLineNumber,
      match.range.startColumn,
      match.range.endLineNumber,
      match.range.endColumn,
    ];

void _expectMatch(FindMatch? actual, dynamic expected, String reason) {
  if (expected == null) {
    expect(actual, isNull, reason: reason);
    return;
  }
  expect(actual, isNotNull, reason: reason);
  final Map<String, dynamic> e = expected as Map<String, dynamic>;
  expect(_rangeValues(actual!), e['range'], reason: '$reason: range');
  expect(actual.matches, e['matches'], reason: '$reason: captures');
}

void _expectMatches(
    List<FindMatch> actual, List<dynamic> expected, String reason) {
  expect(actual, hasLength(expected.length), reason: '$reason: match count');
  for (int i = 0; i < expected.length; i++) {
    _expectMatch(actual[i], expected[i], '$reason[$i]');
  }
}

List<String?> _readSnapshot(ITextSnapshot snapshot) {
  final List<String?> reads = <String?>[];
  String? chunk = snapshot.read();
  while (chunk != null) {
    reads.add(chunk);
    chunk = snapshot.read();
  }
  reads.add(null);
  return reads;
}

void main() {
  final Map<String, dynamic> reference = _loadReference();

  test('reference provenance is pinned to VS Code HEAD', () {
    final Map<String, dynamic> meta =
        reference['meta'] as Map<String, dynamic>;
    expect(meta['upstreamRepo'], 'microsoft/vscode');
    expect(meta['upstreamCommit'], isNotEmpty);
    expect(meta['upstreamVersion'], isNotEmpty);
    expect(
      (meta['upstreamTestFiles'] as Map<String, dynamic>).keys,
      containsAll(<String>[
        'src/vs/editor/test/common/model/textModel.test.ts',
        'src/vs/editor/test/common/model/textModelSearch.test.ts',
      ]),
    );
  });

  group('TextModelData.fromString', () {
    test('EOL, lines, value, BOM and flags match Upstream', () {
      for (final dynamic entry in reference['dataCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final String text = c['text'] as String;
        final TextModel model = TextModel.createFromString(text);
        expect(model.getEOL(), c['eol'], reason: 'EOL for ${jsonEncode(text)}');
        final List<dynamic> expectedLines = c['lines'] as List<dynamic>;
        expect(model.getLineCount(), expectedLines.length);
        for (int i = 0; i < expectedLines.length; i++) {
          expect(model.getLineContent(i + 1), expectedLines[i],
              reason: 'line ${i + 1} for ${jsonEncode(text)}');
        }
        expect(model.getLinesContent(), expectedLines);
        expect(model.getValue(), c['value']);
        expect(model.getValue(EndOfLinePreference.textDefined, true),
            c['valuePreserveBOM']);
        expect(model.getValueLength(), (c['value'] as String).length);
        expect(
            model.getValueLength(EndOfLinePreference.textDefined, true),
            (c['valuePreserveBOM'] as String).length);
        expect(model.mightContainRTL(), c['containsRTL']);
        expect(model.mightContainNonBasicASCII(), !(c['isBasicASCII'] as bool));
        model.dispose();
      }
    });
  });

  group('getValueInRange / getValueLengthInRange / getCharacterCountInRange',
      () {
    test('validated ranges match Upstream for CRLF and LF documents', () {
      for (final dynamic entry in reference['valueCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final String text = c['text'] as String;
        final TextModel model = TextModel.createFromString(text);
        expect(model.getEOL(), c['eol'], reason: 'EOL for ${jsonEncode(text)}');
        for (final dynamic rowEntry in c['results'] as List<dynamic>) {
          final Map<String, dynamic> row = rowEntry as Map<String, dynamic>;
          final Range range = _range(row['range'] as List<dynamic>);
          final int eol = _eolPreference(row['eol'] as String);
          final String reason = 'range ${row['range']} eol=${row['eol']} '
              'on ${jsonEncode(text)}';
          expect(model.getValueLengthInRange(range, eol), row['length'],
              reason: 'getValueLengthInRange $reason');
          expect(model.getValueInRange(range, eol), row['value'],
              reason: 'getValueInRange $reason');
          expect(model.getCharacterCountInRange(range, eol),
              row['characterCount'],
              reason: 'getCharacterCountInRange $reason');
          // Full-model queries also cover `getValue(eol)` / `getValueLength(eol)`.
          if (range.startLineNumber == 1 &&
              range.startColumn == 1 &&
              range.endLineNumber == 1000 &&
              range.endColumn == 1000) {
            expect(model.getValue(eol), row['value'],
                reason: 'getValue(${row['eol']}) on ${jsonEncode(text)}');
            expect(model.getValueLength(eol), row['length'],
                reason: 'getValueLength(${row['eol']}) on ${jsonEncode(text)}');
          }
        }
        model.dispose();
      }
    });

    test('out-of-document and surrogate-splitting ranges are clamped/expanded',
        () {
      for (final dynamic entry
          in reference['invalidRangeCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['text'] as String);
        for (final dynamic rowEntry in c['rows'] as List<dynamic>) {
          final Map<String, dynamic> row = rowEntry as Map<String, dynamic>;
          final Range range = _range(row['range'] as List<dynamic>);
          final String reason = 'range ${row['range']} on ${c['text']}';
          expect(model.getValueInRange(range), row['value'],
              reason: 'getValueInRange $reason');
          expect(model.getValueLengthInRange(range), row['length'],
              reason: 'getValueLengthInRange $reason');
          expect(model.getCharacterCountInRange(range), row['characterCount'],
              reason: 'getCharacterCountInRange $reason');
        }
        model.dispose();
      }
    });

    test('character count treats surrogate pairs as one character', () {
      for (final dynamic entry
          in reference['characterCountCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['text'] as String);
        expect(model.getEOL(), c['eol']);
        for (final dynamic rowEntry in c['results'] as List<dynamic>) {
          final Map<String, dynamic> row = rowEntry as Map<String, dynamic>;
          final Range range = _range(row['range'] as List<dynamic>);
          final int eol = _eolPreference(row['eol'] as String);
          final String reason = 'range ${row['range']} eol=${row['eol']} '
              'on ${jsonEncode(c['text'])}';
          expect(model.getCharacterCountInRange(range, eol),
              row['characterCount'],
              reason: 'getCharacterCountInRange $reason');
          expect(model.getValueInRange(range, eol), row['value'],
              reason: 'getValueInRange $reason');
        }
        model.dispose();
      }
    });
  });

  group('line reads', () {
    test('getLineFirst/LastNonWhitespaceColumn matches Upstream', () {
      final Map<String, dynamic> c =
          reference['lineWhitespaceCases'] as Map<String, dynamic>;
      final TextModel first =
          TextModel.createFromString(c['firstText'] as String);
      final List<dynamic> expectedFirst = c['first'] as List<dynamic>;
      expect(first.getLineCount(), expectedFirst.length);
      for (int i = 0; i < expectedFirst.length; i++) {
        expect(first.getLineFirstNonWhitespaceColumn(i + 1), expectedFirst[i],
            reason: 'getLineFirstNonWhitespaceColumn(${i + 1})');
      }
      first.dispose();

      final TextModel last =
          TextModel.createFromString(c['lastText'] as String);
      final List<dynamic> expectedLast = c['last'] as List<dynamic>;
      expect(last.getLineCount(), expectedLast.length);
      for (int i = 0; i < expectedLast.length; i++) {
        expect(last.getLineLastNonWhitespaceColumn(i + 1), expectedLast[i],
            reason: 'getLineLastNonWhitespaceColumn(${i + 1})');
      }
      last.dispose();
    });

    test('getLineMinColumn is 1 and getLineMaxColumn is length + 1', () {
      final TextModel model = TextModel.createFromString('abc\n\nlonger');
      expect(model.getLineMinColumn(1), 1);
      expect(model.getLineMinColumn(2), 1);
      expect(model.getLineMaxColumn(1), 4);
      expect(model.getLineMaxColumn(2), 1);
      expect(model.getLineMaxColumn(3), 7);
      model.dispose();
    });
  });

  group('validatePosition', () {
    test('matches Upstream for clamped, negative and surrogate positions', () {
      final Map<String, dynamic> section =
          reference['validatePositionCases'] as Map<String, dynamic>;
      for (final dynamic entry in section['cases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final Position actual = model
            .validatePosition(_position(c['position'] as List<dynamic>));
        expect(<int>[actual.lineNumber, actual.column], c['expected'],
            reason: 'validatePosition(${c['position']}) on '
                '${jsonEncode(c['text'])}');
        model.dispose();
      }
    });

    test('documents Upstream NaN/fractional cases that int-typed Dart cannot pass',
        () {
      final List<dynamic> unrepresentable =
          (reference['validatePositionCases'] as Map<String, dynamic>)['unrepresentable']
              as List<dynamic>;
      expect(unrepresentable, isNotEmpty);
      for (final dynamic entry in unrepresentable) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        expect(c['kind'], 'validatePosition');
        expect(c['reason'], contains('int'));
        expect(c['expected'], hasLength(2));
      }
    });
  });

  group('validateRange / isValidRange', () {
    test('matches Upstream for clamping and surrogate-pair expansion', () {
      final Map<String, dynamic> section =
          reference['validateRangeCases'] as Map<String, dynamic>;
      for (final dynamic entry in section['cases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final Range actual =
            model.validateRange(_range(c['range'] as List<dynamic>));
        expect(
          <int>[
            actual.startLineNumber,
            actual.startColumn,
            actual.endLineNumber,
            actual.endColumn,
          ],
          c['expected'],
          reason: 'validateRange(${c['range']}) on ${jsonEncode(c['text'])}',
        );
        model.dispose();
      }
    });

    test('documents Upstream fractional validateRange cases (unrepresentable in Dart)',
        () {
      final List<dynamic> unrepresentable =
          (reference['validateRangeCases'] as Map<String, dynamic>)['unrepresentable']
              as List<dynamic>;
      expect(unrepresentable, hasLength(2));
      for (final dynamic entry in unrepresentable) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        expect(c['kind'], 'validateRange');
        expect(c['reason'], contains('int'));
        expect(c['expected'], hasLength(4));
      }
    });

    test('isValidRange flags ranges that split surrogate pairs or leave bounds',
        () {
      final TextModel model = TextModel.createFromString('a📚b');
      expect(model.isValidRange(Range(1, 1, 1, 2)), isTrue);
      expect(model.isValidRange(Range(1, 1, 1, 3)), isFalse);
      expect(model.isValidRange(Range(1, 1, 1, 5)), isTrue);
      expect(model.isValidRange(Range(0, 0, 0, 1)), isFalse);
      expect(model.isValidRange(Range(2, 1, 2, 1)), isFalse);
      model.dispose();
    });
  });

  group('modifyPosition', () {
    test('matches Upstream for positive, negative and clamped offsets', () {
      for (final dynamic entry in reference['modifyPositionCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final Position actual = model.modifyPosition(
          _position(c['position'] as List<dynamic>),
          c['offset'] as int,
        );
        expect(<int>[actual.lineNumber, actual.column], c['expected'],
            reason: 'modifyPosition(${c['position']}, ${c['offset']})');
        model.dispose();
      }
    });
  });

  group('normalizeIndentation', () {
    test('matches Upstream for insertSpaces false and default options', () {
      for (final dynamic entry
          in reference['normalizeIndentationCases'] as List<dynamic>) {
        final Map<String, dynamic> set = entry as Map<String, dynamic>;
        final Map<String, dynamic> options =
            set['options'] as Map<String, dynamic>;
        final bool insertSpaces = options['insertSpaces'] as bool? ?? true;
        final int indentSize = options['indentSize'] as int? ?? 4;
        final TextModel model = TextModel.createFromString(
          '',
          insertSpaces: insertSpaces,
          indentSize: indentSize,
        );
        expect(model.insertSpaces, insertSpaces);
        expect(model.indentSize, indentSize);
        for (final dynamic caseEntry in set['cases'] as List<dynamic>) {
          final Map<String, dynamic> c = caseEntry as Map<String, dynamic>;
          expect(
            model.normalizeIndentation(c['input'] as String),
            c['expected'],
            reason: '${set['name']}: input=${jsonEncode(c['input'])}',
          );
        }
        model.dispose();
      }
    });
  });

  group('mightContainRTL', () {
    test('matches Upstream and setValue resets the flag', () {
      for (final dynamic entry in reference['rtlCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final TextModel model = TextModel.createFromString(c['initial'] as String);
        expect(model.mightContainRTL(), c['initialRtl'],
            reason: '${c['name']}: initial');
        if (c['value'] != null) {
          model.setValue(c['value'] as String);
          expect(model.mightContainRTL(), c['afterRtl'],
              reason: '${c['name']}: after setValue');
        }
        model.dispose();
      }
    });
  });

  group('setValue', () {
    final List<dynamic> cases = reference['setValueCases'] as List<dynamic>;
    Map<String, dynamic> caseByName(String name) =>
        cases.firstWhere(
          (dynamic e) => (e as Map<String, dynamic>)['name'] == name,
        ) as Map<String, dynamic>;

    test('replaces text, re-detects EOL, clears decorations/history, emits flush',
        () {
      final Map<String, dynamic> c = caseByName(
          'setValue switches EOL, flushes, clears decorations and undo history');
      final Map<String, dynamic> expected =
          c['expected'] as Map<String, dynamic>;
      final TextModel model = TextModel.createFromString(c['initial'] as String);
      final List<TextModelContentChangedEvent> events =
          <TextModelContentChangedEvent>[];
      model.attach();
      model.onDidChangeContent(events.add);

      final List<String> decorationIds = model.deltaDecorations(
        <String>[],
        <DecorationSpec>[
          DecorationSpec(
            range: Range(1, 1, 1, 2),
            options: const DecorationOptionsLike(),
          ),
        ],
      );
      expect(model.getDecorationRange(decorationIds.first), isNotNull);

      model.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
              null, Range(1, 1, 1, 2), 'Z', false, false, false),
        ],
        null,
      );
      expect(model.getVersionId(), c['versionBefore']);
      expect(model.canUndo, c['canUndoBefore']);
      events.clear();

      model.setValue(c['value'] as String);

      expect(model.getVersionId(), expected['versionId']);
      expect(model.getEOL(), expected['eol']);
      expect(model.getValue(), expected['value']);
      expect(model.getLinesContent(), expected['lines']);
      expect(model.canUndo, expected['canUndo']);
      expect(model.canRedo, expected['canRedo']);
      expect(model.getDecorationRange(decorationIds.first), isNull,
          reason: 'old decoration ids must be dropped by setValue');
      expect(
          model.document.getDecorationsInRange(model.getFullModelRange()),
          isEmpty,
          reason: 'setValue destroys all decorations');

      final Map<String, dynamic> expectedEvent =
          expected['event'] as Map<String, dynamic>;
      final List<dynamic> expectedChanges =
          expectedEvent['changes'] as List<dynamic>;
      expect(events, hasLength(1));
      final TextModelContentChangedEvent event = events.single;
      expect(event.isFlush, expectedEvent['isFlush']);
      expect(event.isUndoing, expectedEvent['isUndoing']);
      expect(event.isRedoing, expectedEvent['isRedoing']);
      expect(event.versionId, expectedEvent['versionId']);
      expect(event.changes, hasLength(expectedChanges.length));
      final Map<String, dynamic> expectedChange =
          expectedChanges.single as Map<String, dynamic>;
      final DocumentContentChange change = event.changes.single;
      expect(<int>[
        change.range.startLineNumber,
        change.range.startColumn,
        change.range.endLineNumber,
        change.range.endColumn,
      ], expectedChange['range']);
      expect(change.rangeOffset, expectedChange['rangeOffset']);
      expect(change.rangeLength, expectedChange['rangeLength']);
      expect(change.text, expectedChange['text']);
      model.dispose();
    });

    test('detects the BOM of the replacement text', () {
      final Map<String, dynamic> c =
          caseByName('setValue detects BOM of the replacement text');
      final Map<String, dynamic> expected =
          c['expected'] as Map<String, dynamic>;
      final TextModel model = TextModel.createFromString(c['initial'] as String);
      model.setValue(c['value'] as String);
      expect(model.getValue(), expected['value']);
      expect(model.getValue(EndOfLinePreference.textDefined, true),
          expected['valuePreserveBOM']);
      expect(model.getLineContent(1), expected['lineContent']);
      expect(model.getVersionId(), expected['versionId']);
      expect(_readSnapshot(model.createSnapshot(true)),
          expected['snapshotReads']);
      model.dispose();
    });

    test('accepts an ITextSnapshot like Upstream setValue', () {
      final Map<String, dynamic> c =
          caseByName('setValue accepts an ITextSnapshot');
      final Map<String, dynamic> expected =
          c['expected'] as Map<String, dynamic>;
      final TextModel model = TextModel.createFromString(c['initial'] as String);
      final ITextSnapshot snapshot = model.createSnapshot();
      model.setValue('replaced');
      model.setValue(snapshot);
      expect(model.getValue(), expected['value']);
      expect(model.getLinesContent(), expected['lines']);
      model.dispose();
    });
  });

  group('createSnapshot', () {
    for (final dynamic entry in reference['snapshotCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('${c['name']} matches Upstream TextModelSnapshot', () {
        final TextModel model = TextModel.createFromString(c['text'] as String);
        for (final dynamic editEntry in c['edits'] as List<dynamic>) {
          final Map<String, dynamic> edit = editEntry as Map<String, dynamic>;
          model.applyEdits(<ValidAnnotatedEditOperation>[
            ValidAnnotatedEditOperation(
              null,
              _range(edit['range'] as List<dynamic>),
              edit['text'] as String,
              false,
              false,
              false,
            ),
          ]);
        }
        final ITextSnapshot snapshot =
            model.createSnapshot(c['preserveBOM'] as bool);
        expect(_readSnapshot(snapshot), c['reads']);
        // A snapshot is single-pass: reading after the end keeps returning null.
        expect(snapshot.read(), isNull);
        model.dispose();
      });
    }
  });

  group('findMatches', () {
    for (final dynamic entry in reference['findMatchesCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('${c['name']} matches Upstream', () {
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final Object? rawScope = c['searchScope'];
        final Object? scope = rawScope == null
            ? null
            : (rawScope as List<dynamic>)
                .map((dynamic r) => _range(r as List<dynamic>))
                .toList();
        final List<FindMatch> actual = model.findMatches(
          c['searchString'] as String,
          scope,
          c['isRegex'] as bool,
          c['matchCase'] as bool,
          c['wordSeparators'] as String?,
          c['captureMatches'] as bool,
          c['limitResultCount'] as int? ?? 999,
        );
        _expectMatches(
            actual, c['expected'] as List<dynamic>, c['name'] as String);
        model.dispose();
      });
    }
  });

  group('findNextMatch / findPreviousMatch', () {
    for (final dynamic entry
        in reference['findNextPrevCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('${c['name']} matches Upstream', () {
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final Position start = _position(c['start'] as List<dynamic>);
        final String? wordSeparators = c['wordSeparators'] as String?;
        final FindMatch? next = model.findNextMatch(
          c['searchString'] as String,
          start,
          c['isRegex'] as bool,
          c['matchCase'] as bool,
          wordSeparators,
          c['captureMatches'] as bool,
        );
        final FindMatch? previous = model.findPreviousMatch(
          c['searchString'] as String,
          start,
          c['isRegex'] as bool,
          c['matchCase'] as bool,
          wordSeparators,
          c['captureMatches'] as bool,
        );
        _expectMatch(next, c['expectedNext'], '${c['name']}: next');
        _expectMatch(previous, c['expectedPrevious'], '${c['name']}: previous');
        model.dispose();
      });
    }
  });
}
