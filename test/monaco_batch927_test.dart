// batch927 — replay of tool/ts2dart/_batch927_truth.json, recorded from the
// real `treeSitterTree.ts` `rangesEqual` / `rangesIntersect` / `_setRanges` /
// `_constrainRanges`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tree_sitter/tree_sitter_tree.dart'
    show
        RangeChange,
        TreeSitterPoint,
        TreeSitterRange,
        TreeSitterParser,
        TreeSitterTreeModel,
        rangesEqual,
        rangesIntersect;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch927_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

TreeSitterRange _mkRange(
        int startRow, int startCol, int endRow, int endCol, int startIndex, int endIndex) =>
    TreeSitterRange(
      startIndex,
      endIndex,
      TreeSitterPoint(startRow, startCol),
      TreeSitterPoint(endRow, endCol),
    );

/// A stand-in [TreeSitterTreeModel] whose only meaningful state is `_ranges`.
/// The source's `_setRanges` / `_constrainRanges` read nothing else.
TreeSitterTreeModel _model() => TreeSitterTreeModel(
      'plaintext',
      null,
      _NoopParser(),
      null,
      textModel: _NoopTextModel(),
      logService: _NoopLog(),
      telemetryService: _NoopTelemetry(),
    );

class _NoopParser implements TreeSitterParser {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoopTextModel {
  int getVersionId() => 0;
  Range getFullModelRange() => Range(1, 1, 1, 1);
  int getValueLength() => 0;
  Object getTextBuffer() => _NoopTextBuffer();
}

class _NoopTextBuffer {
  String? getNearestChunk(int index) => null;
}

class _NoopLog {
  void debug(Object? message, [Object? error]) {}
}

class _NoopTelemetry {
  void publicLog2(String name, Map<String, Object?> data) {}
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch927 treeSitterTree (truth replay)', () {
    test('rangesEqual matches truth', () {
      final Map<String, (TreeSitterRange, TreeSitterRange)> cases =
          <String, (TreeSitterRange, TreeSitterRange)>{
        'identical': (
          _mkRange(0, 0, 0, 5, 0, 5),
          _mkRange(0, 0, 0, 5, 0, 5)
        ),
        'different-end': (
          _mkRange(0, 0, 0, 5, 0, 5),
          _mkRange(0, 0, 0, 6, 0, 6)
        ),
        'different-row': (
          _mkRange(0, 0, 1, 0, 0, 10),
          _mkRange(0, 0, 2, 0, 0, 10)
        ),
        'same-pos-diff-index': (
          _mkRange(0, 0, 0, 5, 0, 5),
          _mkRange(0, 0, 0, 5, 0, 9)
        ),
      };
      for (final Object? raw in truth['equal']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(rangesEqual(cases[name]!.$1, cases[name]!.$2), c['value'],
            reason: name);
      }
    });

    test('rangesIntersect matches truth', () {
      final Map<String, (TreeSitterRange, TreeSitterRange)> cases =
          <String, (TreeSitterRange, TreeSitterRange)>{
        'overlap': (_mkRange(0, 0, 0, 5, 0, 5), _mkRange(0, 0, 0, 8, 3, 8)),
        'touching-end': (_mkRange(0, 0, 0, 5, 0, 5), _mkRange(0, 0, 0, 8, 5, 8)),
        'disjoint': (_mkRange(0, 0, 0, 5, 0, 5), _mkRange(0, 0, 0, 8, 6, 8)),
        'contained': (
          _mkRange(0, 0, 0, 10, 0, 10),
          _mkRange(0, 0, 0, 4, 2, 4)
        ),
      };
      for (final Object? raw in truth['intersect']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(rangesIntersect(cases[name]!.$1, cases[name]!.$2), c['value'],
            reason: name);
      }
    });

    test('_setRanges unknown-range computation matches truth', () {
      final Map<String, (List<TreeSitterRange>?, List<TreeSitterRange>)> cases =
          <String, (List<TreeSitterRange>?, List<TreeSitterRange>)>{
        'no-existing': (
          null,
          <TreeSitterRange>[
            _mkRange(0, 0, 0, 5, 0, 5),
            _mkRange(1, 0, 1, 3, 6, 9),
          ]
        ),
        'all-covered': (
          <TreeSitterRange>[_mkRange(0, 0, 0, 10, 0, 10)],
          <TreeSitterRange>[_mkRange(0, 0, 0, 5, 0, 5)]
        ),
        'partial-new': (
          <TreeSitterRange>[_mkRange(0, 0, 0, 5, 0, 5)],
          <TreeSitterRange>[
            _mkRange(0, 0, 0, 5, 0, 5),
            _mkRange(1, 0, 1, 3, 10, 13),
          ]
        ),
      };
      for (final Object? raw in truth['setRanges']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (List<TreeSitterRange>?, List<TreeSitterRange>) entry = cases[name]!;
        final TreeSitterTreeModel model = _model();
        model.rangesForTest = entry.$1;
        final List<TreeSitterRange> unknown = model.setRangesForTest(entry.$2);
        final int expectedCount = (c['unknown']! as List<Object?>).length;
        expect(unknown.length, expectedCount, reason: '$name unknown count');
        // `this._ranges = newRanges` always.
        expect(model.ranges, entry.$2, reason: '$name ranges replaced');
      }
    });

    test('_constrainRanges matches truth', () {
      final Map<String, (List<TreeSitterRange>?, List<RangeChange>)> cases =
          <String, (List<TreeSitterRange>?, List<RangeChange>)>{
        'no-ranges': (
          null,
          <RangeChange>[RangeChange(Range(1, 1, 1, 5), 0, 4)]
        ),
        'covers-range': (
          <TreeSitterRange>[_mkRange(0, 2, 0, 6, 2, 6)],
          <RangeChange>[RangeChange(Range(1, 1, 1, 10), 0, 9)]
        ),
        'change-before-range': (
          <TreeSitterRange>[_mkRange(0, 10, 0, 20, 10, 20)],
          <RangeChange>[RangeChange(Range(1, 1, 1, 5), 0, 4)]
        ),
        'change-after-range': (
          <TreeSitterRange>[_mkRange(0, 0, 0, 5, 0, 5)],
          <RangeChange>[RangeChange(Range(1, 10, 1, 15), 9, 14)]
        ),
      };
      for (final Object? raw in truth['constrain']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (List<TreeSitterRange>?, List<RangeChange>) entry = cases[name]!;
        final TreeSitterTreeModel model = _model();
        model.rangesForTest = entry.$1;
        final List<RangeChange> result =
            model.constrainRangesForTest(entry.$2);
        final List<Map<String, Object?>> expected =
            (c['result']! as List<Object?>).cast<Map<String, Object?>>();
        expect(result.length, expected.length, reason: '$name length');
        for (int i = 0; i < expected.length; i++) {
          expect(result[i].newRange.startLineNumber, expected[i]['sl'],
              reason: '$name[$i].sl');
          expect(result[i].newRange.startColumn, expected[i]['sc'],
              reason: '$name[$i].sc');
          expect(result[i].newRange.endLineNumber, expected[i]['el'],
              reason: '$name[$i].el');
          expect(result[i].newRange.endColumn, expected[i]['ec'],
              reason: '$name[$i].ec');
          expect(result[i].newRangeStartOffset, expected[i]['start'],
              reason: '$name[$i].start');
          expect(result[i].newRangeEndOffset, expected[i]['end'],
              reason: '$name[$i].end');
        }
      }
    });
  });
}
