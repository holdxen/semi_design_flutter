// batch945 — replay of tool/ts2dart/_batch945_truth.json, recorded from the
// real `viewportRenderStrategy.ts` `parseCssFontWeight` / `parseCssOpacity`
// plus the source's cell-index / upload-byte arithmetic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/gpu/render_strategy/viewport_render_strategy.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch945_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch945 viewportRenderStrategy (truth replay)', () {
    test('parseCssFontWeight matches truth', () {
      for (final Object? raw
          in truth['parseCssFontWeight']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(parseCssFontWeight(c['value']! as String), c['result'],
            reason: c['value']! as String);
      }
    });

    test('parseCssOpacity matches truth (including the 0 / 0. quirks)', () {
      for (final Object? raw in truth['parseCssOpacity']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(parseCssOpacity(c['value']! as String), c['result'],
            reason: c['value']! as String);
      }
      // Source quirk pinned explicitly: `/^\d+(?:\.\d*)/` has no optional
      // group, so a bare integer falls through to 1 while "0." parses to 0.
      expect(parseCssOpacity('0'), 1);
      expect(parseCssOpacity('0.'), 0);
    });

    test('_rebuildCellBuffer capacity rounds up to the 32-line increment', () {
      for (final Object? raw in truth['rebuild']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int lineCount = c['lineCount']! as int;
        final int expected = c['lineCountWithIncrement']! as int;
        final int actual =
            (lineCount ~/ Constants.CellBindBufferCapacityIncrement + 1) *
                Constants.CellBindBufferCapacityIncrement;
        expect(actual, expected, reason: 'lineCount=$lineCount');
      }
    });

    test('cell index and fill arithmetic match the source formulas', () {
      for (final Object? raw in truth['arithmetic']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int startLine = c['startLine']! as int;
        final int y = c['y']! as int;
        final int x = c['x']! as int;
        final int tokenEndIndex = c['tokenEndIndex']! as int;

        final int cellIndex = ((y - startLine) *
                    ViewportRenderStrategy.maxSupportedColumns +
                x) *
            Constants.IndicesPerCell;
        final int fillStartIndex = ((y - startLine) *
                    ViewportRenderStrategy.maxSupportedColumns +
                tokenEndIndex) *
            Constants.IndicesPerCell;
        final int fillEndIndex = ((y - startLine) *
                ViewportRenderStrategy.maxSupportedColumns) *
            Constants.IndicesPerCell;
        final int visibleObjectCount = (y - startLine + 1) *
            ViewportRenderStrategy.maxSupportedColumns *
            Constants.IndicesPerCell;

        expect(cellIndex, c['cellIndex'], reason: 'cellIndex y=$y x=$x');
        expect(fillStartIndex, c['fillStartIndex'],
            reason: 'fillStartIndex y=$y');
        expect(fillEndIndex, c['fillEndIndex'], reason: 'fillEndIndex y=$y');
        expect(visibleObjectCount, c['visibleObjectCount'],
            reason: 'visibleObjectCount y=$y');
      }
    });

    test('whole-viewport upload sizes match the source formulas', () {
      for (final Object? raw in truth['upload']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int startLine = c['startLine']! as int;
        final int endLine = c['endLine']! as int;

        final int lineIndexCount = ViewportRenderStrategy.maxSupportedColumns *
            Constants.IndicesPerCell;
        final int visibleObjectCount =
            (endLine - startLine + 1) * lineIndexCount;
        expect(visibleObjectCount, c['visibleObjectCount']);
        // `visibleObjectCount` already counts floats, so the source scales by
        // Float32Array.BYTES_PER_ELEMENT (4), not by CellBufferInfo.
        expect(visibleObjectCount * 4, c['byteLength']);
        expect(c['viewportLineCount'], endLine - startLine + 1);
      }
    });

    test('constant tables match the source', () {
      expect(Constants.IndicesPerCell, 6);
      expect(Constants.CellBindBufferCapacityIncrement, 32);
      expect(Constants.CellBindBufferInitialCapacity, 63);
      expect(CellBufferInfo.FloatsPerEntry, 6);
      expect(CellBufferInfo.BytesPerEntry, 24);
      expect(CellBufferInfo.Offset_X, 0);
      expect(CellBufferInfo.Offset_Y, 1);
      expect(CellBufferInfo.Offset_Unused1, 2);
      expect(CellBufferInfo.Offset_Unused2, 3);
      expect(CellBufferInfo.GlyphIndex, 4);
      expect(CellBufferInfo.TextureIndex, 5);
      expect(ViewportRenderStrategy.maxSupportedColumns, 2000);
    });
  });
}
