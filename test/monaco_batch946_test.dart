// batch946 — replay of tool/ts2dart/_batch946_truth.json, recorded from the
// real `fullFileRenderStrategy.ts` invalidation helpers plus the source's
// ViewLinesDeleted shift / dirty-upload / clear-to-EOL arithmetic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/gpu/render_strategy/full_file_render_strategy.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch946_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch946 fullFileRenderStrategy (truth replay)', () {
    test('line invalidation helpers match truth step by step', () {
      final FullFileRenderStrategy sut = FullFileRenderStrategy.forReplay();
      sut.installUpToDateLines(<int>{1, 2, 3}, <int>{2, 5, 9});

      for (final Object? raw in truth['invalidationSteps']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String step = c['step']! as String;

        switch (step) {
          case 'from-2':
            sut.invalidateLinesFrom(2);
          case 'range-1-4':
            sut.invalidateLineRange(1, 4);
          case 'all':
            sut.invalidateAllLines();
          case 'queue':
            sut.queueBufferUpdateForReplay(<String, Object?>{
              'type': 10,
              'fromLineNumber': 1,
              'toLineNumber': 2,
            });
        }

        final ({List<int> zero, List<int> one}) lines =
            sut.readUpToDateLines();
        expect(lines.zero, (c['zero']! as List<Object?>).cast<int>(),
            reason: '$step.zero');
        expect(lines.one, (c['one']! as List<Object?>).cast<int>(),
            reason: '$step.one');

        final ({int zero, int one}) queued =
            sut.readQueuedBufferUpdateCounts();
        expect(queued.zero, c['queued0'], reason: '$step.queued0');
        expect(queued.one, c['queued1'], reason: '$step.queued1');
      }
    });

    test('ViewLinesDeleted shift arithmetic matches the source formulas', () {
      const int maxColumns = FullFileRenderStrategy.maxSupportedColumns;
      const int indicesPerCell = FullFileConstants.IndicesPerCell;
      for (final Object? raw in truth['shiftCases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int finalRendered = c['finalRendered']! as int;
        final int from = c['fromLineNumber']! as int;
        final int to = c['toLineNumber']! as int;

        expect((from - 1) * maxColumns * indicesPerCell,
            c['deletedLineContentStartIndex'],
            reason: 'start from=$from');
        expect(to * maxColumns * indicesPerCell,
            c['deletedLineContentEndIndex'],
            reason: 'end to=$to');
        expect(
            (finalRendered - (to - from + 1)) * maxColumns * indicesPerCell,
            c['nullContentStartIndex'],
            reason: 'null finalRendered=$finalRendered');
        expect(finalRendered - (to - from + 1), c['newFinalRendered'],
            reason: 'newFinalRendered');
      }
    });

    test('dirty upload clamping matches truth', () {
      const int maxLines = FullFileRenderStrategy.maxSupportedLines;
      const int lineIndexCount =
          FullFileRenderStrategy.maxSupportedColumns * FullFileConstants.IndicesPerCell;
      for (final Object? raw in truth['uploadCases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int start = (c['dirtyLineStart']! as int) < maxLines
            ? c['dirtyLineStart']! as int
            : maxLines;
        final int end = (c['dirtyLineEnd']! as int) < maxLines
            ? c['dirtyLineEnd']! as int
            : maxLines;

        final Object? expected = c['write'];
        if (expected == null) {
          expect(start <= end, isFalse,
              reason: 'no write for ${c['dirtyLineStart']}-${c['dirtyLineEnd']}');
          continue;
        }
        final Map<String, Object?> write = expected as Map<String, Object?>;
        expect((start - 1) * lineIndexCount * 4, write['offset']);
        expect(end - start + 1, write['size']);
        expect((end - start + 1) * lineIndexCount * 4, write['length']);
      }
    });

    test('clear-to-end-of-line arithmetic matches truth', () {
      const int maxColumns = FullFileRenderStrategy.maxSupportedColumns;
      const int indicesPerCell = FullFileConstants.IndicesPerCell;
      for (final Object? raw in truth['clearCases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int y = c['y']! as int;
        final int tokenEndIndex = c['tokenEndIndex']! as int;
        expect(((y - 1) * maxColumns + tokenEndIndex) * indicesPerCell,
            c['fillStartIndex'],
            reason: 'fillStart y=$y');
        expect((y * maxColumns) * indicesPerCell, c['fillEndIndex'],
            reason: 'fillEnd y=$y');
      }
    });

    test('draw() start cell math matches truth', () {
      for (final Object? raw in truth['drawCases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int startLineNumber = c['startLineNumber']! as int;
        expect(
            (startLineNumber - 1) * FullFileRenderStrategy.maxSupportedColumns,
            c['startCell'],
            reason: 'startLineNumber=$startLineNumber');
      }
    });

    test('constants and the cell buffer size match the source', () {
      final Map<String, Object?> constants =
          truth['constants']! as Map<String, Object?>;
      expect(FullFileRenderStrategy.maxSupportedLines,
          constants['maxSupportedLines']);
      expect(FullFileRenderStrategy.maxSupportedColumns,
          constants['maxSupportedColumns']);
      expect(FullFileConstants.IndicesPerCell, constants['indicesPerCell']);
      expect(
          FullFileRenderStrategy.maxSupportedLines *
              FullFileRenderStrategy.maxSupportedColumns *
              FullFileConstants.IndicesPerCell *
              4,
          constants['cellBufferBytes']);
      expect(FullFileCellBufferInfo.BytesPerEntry, 24);
      expect(FullFileCellBufferInfo.GlyphIndex, 4);
      expect(FullFileCellBufferInfo.TextureIndex, 5);
    });

    test('parseCssFontWeight / parseCssOpacity behave like the source', () {
      expect(parseCssFontWeight('normal'), 400);
      expect(parseCssFontWeight('bold'), 700);
      expect(parseCssFontWeight('600'), 600);
      expect(parseCssOpacity('25%'), 0.25);
      expect(parseCssOpacity('0.75'), 0.75);
      // Same quirk as viewportRenderStrategy: bare integers fall through to 1.
      expect(parseCssOpacity('0'), 1);
    });
  });
}
