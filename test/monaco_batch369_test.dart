import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/folding_ranges.test.dart'
    as folding_ranges;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    as fr;

void main() {
  group('foldingRanges.ts (1:1 translated mocha suites)', () {
    test('test max folding regions', folding_ranges.testMaxFoldingRegions);
    test('findRange', folding_ranges.testFindRange);
    test('setCollapsed', folding_ranges.testSetCollapsed);
    test('sanitizeAndMerge1', folding_ranges.testSanitizeAndMerge1);
    test('sanitizeAndMerge2', folding_ranges.testSanitizeAndMerge2);
    test('sanitizeAndMerge3', folding_ranges.testSanitizeAndMerge3);
    test('sanitizeAndMerge4', folding_ranges.testSanitizeAndMerge4);
  });

  group('foldingRanges.ts direct behaviour', () {
    test('BitField-independent: setCollapsed / isCollapsed over 500 regions', () {
      final starts = List<int>.generate(500, (i) => i + 1);
      final ends = List<int>.generate(500, (i) => 1000 - i);
      final r = fr.FoldingRegions(
        fr.toUint32List(starts),
        fr.toUint32List(ends),
      );
      expect(r.length, 500);
      for (int i = 0; i < 500; i++) {
        r.setCollapsed(i, i % 3 == 0);
      }
      for (int i = 0; i < 500; i++) {
        expect(r.isCollapsed(i), i % 3 == 0, reason: 'index $i');
      }
    });

    test('getStartLineNumber / getEndLineNumber round-trip', () {
      final r = fr.FoldingRegions(
        fr.toUint32List(<int>[1, 3, 5]),
        fr.toUint32List(<int>[2, 12, 10]),
      );
      expect(r.getStartLineNumber(0), 1);
      expect(r.getEndLineNumber(0), 2);
      expect(r.getStartLineNumber(1), 3);
      expect(r.getEndLineNumber(1), 12);
      expect(r.getStartLineNumber(2), 5);
      expect(r.getEndLineNumber(2), 10);
    });

    test('findRange honours parent chain (source findRange case, region model '
        'built directly)', () {
      // Regions equivalent to computeRanges(model, false, markers) output for
      // the source 'findRange' fixture: [1,2] [3,12] [4,11] [5,6] [9,10].
      final r = fr.FoldingRegions(
        fr.toUint32List(<int>[1, 3, 4, 5, 9]),
        fr.toUint32List(<int>[2, 12, 11, 6, 10]),
      );
      const List<int> expected = <int>[0, 0, 1, 2, 3, 3, 2, 2, 4, 4, 2, 1, -1];
      for (int line = 1; line <= 13; line++) {
        expect(r.findRange(line), expected[line - 1], reason: 'line $line');
      }
    });

    test('getParentIndex matches nesting', () {
      final r = fr.FoldingRegions(
        fr.toUint32List(<int>[1, 3, 4, 5, 9]),
        fr.toUint32List(<int>[2, 12, 11, 6, 10]),
      );
      expect(r.getParentIndex(0), -1);
      expect(r.getParentIndex(1), -1);
      expect(r.getParentIndex(2), 1);
      expect(r.getParentIndex(3), 2);
      expect(r.getParentIndex(4), 2);
    });

    test('toString uses source abbreviation and collapse marker', () {
      final r = fr.FoldingRegions(
        fr.toUint32List(<int>[1, 3]),
        fr.toUint32List(<int>[2, 4]),
      );
      r.setCollapsed(1, true);
      expect(r.toString(), '[ -] 1/2, [ +] 3/4');
    });

    test('fromFoldRanges round-trips collapse + source + type presence', () {
      final ranges = <fr.FoldRange>[
        fr.FoldRange(
            startLineNumber: 1,
            endLineNumber: 5,
            type: 'A',
            isCollapsed: true,
            source: fr.FoldSource.userDefined),
        fr.FoldRange(
            startLineNumber: 2,
            endLineNumber: 4,
            type: null,
            isCollapsed: false,
            source: fr.FoldSource.provider),
      ];
      final r = fr.FoldingRegions.fromFoldRanges(ranges);
      expect(r.length, 2);
      expect(r.hasTypes(), true);
      expect(r.getType(0), 'A');
      expect(r.getType(1), null);
      expect(r.isCollapsed(0), true);
      expect(r.getSource(0), fr.FoldSource.userDefined);
      expect(r.getSource(1), fr.FoldSource.provider);
    });

    test('fromFoldRanges drops types entirely when none is truthy', () {
      final ranges = <fr.FoldRange>[
        fr.FoldRange(
            startLineNumber: 1,
            endLineNumber: 5,
            type: null,
            isCollapsed: false,
            source: fr.FoldSource.provider),
        fr.FoldRange(
            startLineNumber: 2,
            endLineNumber: 4,
            type: '',
            isCollapsed: false,
            source: fr.FoldSource.provider),
      ];
      final r = fr.FoldingRegions.fromFoldRanges(ranges);
      expect(r.hasTypes(), false, reason: "JS falsy '' must not count as type");
    });

    test('setCollapsedAllOfType only touches matching types', () {
      final r = fr.FoldingRegions.fromFoldRanges(<fr.FoldRange>[
        fr.FoldRange(
            startLineNumber: 1,
            endLineNumber: 9,
            type: 'x',
            isCollapsed: false,
            source: fr.FoldSource.provider),
        fr.FoldRange(
            startLineNumber: 2,
            endLineNumber: 3,
            type: 'y',
            isCollapsed: false,
            source: fr.FoldSource.provider),
        fr.FoldRange(
            startLineNumber: 4,
            endLineNumber: 5,
            type: 'x',
            isCollapsed: false,
            source: fr.FoldSource.provider),
      ]);
      expect(r.setCollapsedAllOfType('x', true), true);
      expect(r.isCollapsed(0), true);
      expect(r.isCollapsed(1), false);
      expect(r.isCollapsed(2), true);
      expect(r.setCollapsedAllOfType('zzz', true), false);
    });

    test('constructor rejects length mismatch and over-limit sizes', () {
      expect(
        () => fr.FoldingRegions(fr.toUint32List(<int>[1]), fr.toUint32List(<int>[])),
        throwsA(isA<Exception>()),
      );
      // MAX_FOLDING_REGIONS + 1 entries must be rejected (source test uses
      // exactly MAX_FOLDING_REGIONS, which is accepted).
      expect(
        () => fr.FoldingRegions(
          fr.toUint32List(List<int>.filled(fr.MAX_FOLDING_REGIONS + 1, 1)),
          fr.toUint32List(List<int>.filled(fr.MAX_FOLDING_REGIONS + 1, 2)),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('FoldingRegion accessors and contains/hides helpers', () {
      final r = fr.FoldingRegions(
        fr.toUint32List(<int>[1, 3]),
        fr.toUint32List(<int>[2, 12]),
      );
      final region = r.toRegion(1);
      expect(region.startLineNumber, 3);
      expect(region.endLineNumber, 12);
      expect(region.regionIndex, 1);
      expect(region.parentIndex, -1);
      expect(region.isCollapsed, false);
      expect(region.containsLine(3), true);
      expect(region.containsLine(12), true);
      expect(region.containsLine(13), false);
      expect(region.hidesLine(3), false);
      expect(region.hidesLine(4), true);
      expect(region.hidesLine(13), false);
      expect(region.containedBy(fr.ILineRange(startLineNumber: 1, endLineNumber: 20)), true);
      expect(region.containedBy(fr.ILineRange(startLineNumber: 4, endLineNumber: 20)), false);
    });

    test('sanitizeAndMerge accepts a FoldingRegions instance for either side', () {
      final a = fr.FoldingRegions(
        fr.toUint32List(<int>[1]),
        fr.toUint32List(<int>[100]),
      );
      final b = fr.FoldingRegions(
        fr.toUint32List(<int>[20]),
        fr.toUint32List(<int>[28]),
      );
      b.setCollapsed(0, true);
      final result = fr.FoldingRegions.sanitizeAndMerge(a, b, 100);
      expect(result.length, 2);
      expect(result[0].startLineNumber, 1);
      expect(result[1].startLineNumber, 20);
      expect(result[1].isCollapsed, true);
      // recovered: came from B with provider source but collapsed.
      expect(result[1].source, fr.FoldSource.recovered);
    });
  });
}
