// Upstream-derived tests for `FoldingRegions.sanitizeAndMerge`
// (`src/vs/editor/contrib/folding/browser/foldingRanges.ts:301-398` at HEAD
// bfbf12b35b9) and for wiring it into `FoldingModel.setRegions`
// (`foldingModel.ts:132-136,213-226`: `update` ->
// `FoldingRegions.sanitizeAndMerge` -> `fromFoldRanges`).
//
// The first four fixtures are the upstream `foldingRanges.test.ts`
// `sanitizeAndMerge1..4` cases. The port's `FoldingRegionKind` is the typed
// equivalent of upstream `FoldRange.type`; each fixture picks kinds from
// `comment`/`imports`/`region` to check that the chosen range's kind survives
// the merge (upstream uses arbitrary strings like 'A'/'C1').
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

typedef _Expected = (
  int start,
  int end,
  bool collapsed,
  FoldingRegionSource source,
  FoldingRegionKind? kind,
);

FoldingRegion _f(
  int start,
  int end, {
  bool collapsed = false,
  FoldingRegionSource source = FoldingRegionSource.provider,
  FoldingRegionKind? kind,
}) => FoldingRegion(
  startLine: start,
  endLine: end,
  isCollapsed: collapsed,
  source: source,
  kind: kind,
);

List<_Expected> _shape(List<FoldingRegion> regions) => <_Expected>[
  for (final FoldingRegion region in regions)
    (
      region.startLine,
      region.endLine,
      region.isCollapsed,
      region.source,
      region.kind,
    ),
];

void main() {
  group('sanitizeAndMergeFoldingRegions (upstream foldingRanges.test.ts)', () {
    test('sanitizeAndMerge1: invalid, duplicate-start and crossing drops', () {
      final List<FoldingRegion> regionSet1 = <FoldingRegion>[
        _f(0, 100, kind: FoldingRegionKind.region), // invalid start (0)
        _f(1, 100, kind: FoldingRegionKind.comment), // valid A
        _f(1, 100, kind: FoldingRegionKind.imports), // duplicate start
        _f(10, 10, kind: FoldingRegionKind.region), // empty range
        _f(20, 80, kind: FoldingRegionKind.region), // valid C1
        _f(22, 80, collapsed: true, kind: FoldingRegionKind.comment), // D1
        _f(90, 101, kind: FoldingRegionKind.imports), // past maxLineNumber
      ];
      final List<FoldingRegion> regionSet2 = <FoldingRegion>[
        _f(20, 80, collapsed: true), // merges with C1
        _f(18, 80, collapsed: true), // out of order
        _f(21, 81, collapsed: true), // overlaps C1 and crosses it
        _f(
          22,
          80,
          collapsed: true,
          kind: FoldingRegionKind.imports,
        ), // merges with D1
      ];
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        regionSet1,
        regionSet2,
        maxLineNumber: 100,
      );
      expect(_shape(result), <_Expected>[
        (
          1,
          100,
          false,
          FoldingRegionSource.provider,
          FoldingRegionKind.comment,
        ),
        (20, 80, true, FoldingRegionSource.provider, FoldingRegionKind.region),
        (22, 80, true, FoldingRegionSource.provider, FoldingRegionKind.comment),
      ]);
      // Pure: the inputs are not mutated (upstream writes collapsed/source
      // onto the chosen range object).
      expect(regionSet1[4].isCollapsed, isFalse);
      expect(regionSet2[0].isCollapsed, isTrue);
      expect(regionSet2[0].source, FoldingRegionSource.provider);
    });

    test('sanitizeAndMerge2: user-defined ranges win overlaps, folded B is '
        'recovered', () {
      final List<FoldingRegion> regionSet1 = <FoldingRegion>[
        _f(1, 100, kind: FoldingRegionKind.region), // a1
        _f(2, 100, kind: FoldingRegionKind.imports), // a2
        _f(3, 19, kind: FoldingRegionKind.comment), // a3
        _f(20, 71, kind: FoldingRegionKind.region), // a4, overlaps b3
        _f(21, 29, kind: FoldingRegionKind.imports), // a5
        _f(81, 91, kind: FoldingRegionKind.comment), // a6, overlaps b4
      ];
      final List<FoldingRegion> regionSet2 = <FoldingRegion>[
        _f(
          30,
          39,
          collapsed: true,
          kind: FoldingRegionKind.comment,
        ), // b1 -> recovered
        _f(
          40,
          49,
          collapsed: true,
          source: FoldingRegionSource.userDefined,
          kind: FoldingRegionKind.imports,
        ), // b2
        _f(
          50,
          100,
          collapsed: true,
          source: FoldingRegionSource.userDefined,
          kind: FoldingRegionKind.region,
        ), // b3
        _f(
          80,
          90,
          collapsed: true,
          source: FoldingRegionSource.userDefined,
          kind: FoldingRegionKind.comment,
        ), // b4
        _f(
          92,
          100,
          collapsed: true,
          source: FoldingRegionSource.userDefined,
          kind: FoldingRegionKind.imports,
        ), // b5
      ];
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        regionSet1,
        regionSet2,
        maxLineNumber: 100,
      );
      expect(_shape(result), <_Expected>[
        (1, 100, false, FoldingRegionSource.provider, FoldingRegionKind.region),
        (
          2,
          100,
          false,
          FoldingRegionSource.provider,
          FoldingRegionKind.imports,
        ),
        (3, 19, false, FoldingRegionSource.provider, FoldingRegionKind.comment),
        (
          21,
          29,
          false,
          FoldingRegionSource.provider,
          FoldingRegionKind.imports,
        ),
        (
          30,
          39,
          true,
          FoldingRegionSource.recovered,
          FoldingRegionKind.comment,
        ),
        (
          40,
          49,
          true,
          FoldingRegionSource.userDefined,
          FoldingRegionKind.imports,
        ),
        (
          50,
          100,
          true,
          FoldingRegionSource.userDefined,
          FoldingRegionKind.region,
        ),
        (
          80,
          90,
          true,
          FoldingRegionSource.userDefined,
          FoldingRegionKind.comment,
        ),
        (
          92,
          100,
          true,
          FoldingRegionSource.userDefined,
          FoldingRegionKind.imports,
        ),
      ]);
      // The provider ranges crossed by a user-defined range are dropped.
      expect(result.any((FoldingRegion r) => r.startLine == 20), isFalse);
      expect(result.any((FoldingRegion r) => r.startLine == 81), isFalse);
    });

    test('sanitizeAndMerge3: same start keeps A unless B is user-defined', () {
      final List<FoldingRegion> regionSet1 = <FoldingRegion>[
        _f(1, 100, kind: FoldingRegionKind.region), // a1
        _f(10, 29, kind: FoldingRegionKind.imports), // a2 matches b1
        _f(
          35,
          39,
          collapsed: true,
          source: FoldingRegionSource.recovered,
          kind: FoldingRegionKind.comment,
        ), // a3
      ];
      final List<FoldingRegion> regionSet2 = <FoldingRegion>[
        _f(
          10,
          29,
          collapsed: true,
          source: FoldingRegionSource.recovered,
          kind: FoldingRegionKind.region,
        ), // b1
        _f(
          20,
          28,
          collapsed: true,
          source: FoldingRegionSource.provider,
          kind: FoldingRegionKind.comment,
        ), // b2 -> recovered
        _f(
          30,
          39,
          collapsed: true,
          source: FoldingRegionSource.recovered,
          kind: FoldingRegionKind.region,
        ), // b3
      ];
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        regionSet1,
        regionSet2,
        maxLineNumber: 100,
      );
      expect(_shape(result), <_Expected>[
        (1, 100, false, FoldingRegionSource.provider, FoldingRegionKind.region),
        (10, 29, true, FoldingRegionSource.provider, FoldingRegionKind.imports),
        (
          20,
          28,
          true,
          FoldingRegionSource.recovered,
          FoldingRegionKind.comment,
        ),
        (30, 39, true, FoldingRegionSource.recovered, FoldingRegionKind.region),
        (
          35,
          39,
          true,
          FoldingRegionSource.recovered,
          FoldingRegionKind.comment,
        ),
      ]);
    });

    test('sanitizeAndMerge4: folded provider ranges without an A entry are '
        'recovered', () {
      final List<FoldingRegion> regionSet1 = <FoldingRegion>[
        _f(1, 100, kind: FoldingRegionKind.region),
      ];
      final List<FoldingRegion> regionSet2 = <FoldingRegion>[
        _f(20, 28, collapsed: true, kind: FoldingRegionKind.comment),
        _f(30, 38, collapsed: true, kind: FoldingRegionKind.imports),
      ];
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        regionSet1,
        regionSet2,
        maxLineNumber: 100,
      );
      expect(_shape(result), <_Expected>[
        (1, 100, false, FoldingRegionSource.provider, FoldingRegionKind.region),
        (
          20,
          28,
          true,
          FoldingRegionSource.recovered,
          FoldingRegionKind.comment,
        ),
        (
          30,
          38,
          true,
          FoldingRegionSource.recovered,
          FoldingRegionKind.imports,
        ),
      ]);
    });

    test('maxLineNumber drops ranges ending past the model', () {
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        <FoldingRegion>[_f(1, 5), _f(6, 12)],
        <FoldingRegion>[_f(8, 10, collapsed: true)],
        maxLineNumber: 10,
      );
      expect(_shape(result), <_Expected>[
        (1, 5, false, FoldingRegionSource.provider, null),
        // B is within maxLineNumber and has no crossing A entry: upstream
        // keeps the collapsed range as recovered.
        (8, 10, true, FoldingRegionSource.recovered, null),
      ]);
    });

    test('selection blocks a changed collapsed span but an unchanged span '
        'stays collapsed', () {
      final List<FoldingRegion> provider = <FoldingRegion>[_f(1, 10)];
      final List<FoldingRegion> folded = <FoldingRegion>[
        _f(1, 9, collapsed: true),
      ];
      // No selection: the changed span stays collapsed (upstream
      // `!selection?.startsInside(...)`).
      expect(
        _shape(
          sanitizeAndMergeFoldingRegions(provider, folded, maxLineNumber: 10),
        ),
        <_Expected>[(1, 10, true, FoldingRegionSource.provider, null)],
      );
      // Selection inside the hidden area (start+1 .. end+1): uncollapse.
      expect(
        _shape(
          sanitizeAndMergeFoldingRegions(
            provider,
            folded,
            maxLineNumber: 10,
            selectionStartLines: const <int>[5],
          ),
        ),
        <_Expected>[(1, 10, false, FoldingRegionSource.provider, null)],
      );
      // Selection after `end + 1` does not block it (`startsInside(start + 1,
      // end + 1)` is inclusive, so 12 is the first line outside).
      expect(
        _shape(
          sanitizeAndMergeFoldingRegions(
            provider,
            folded,
            maxLineNumber: 10,
            selectionStartLines: const <int>[12],
          ),
        ),
        <_Expected>[(1, 10, true, FoldingRegionSource.provider, null)],
      );
      // Same span: the selection does not unfold an unchanged range.
      expect(
        _shape(
          sanitizeAndMergeFoldingRegions(
            <FoldingRegion>[_f(1, 9)],
            folded,
            maxLineNumber: 10,
            selectionStartLines: const <int>[5],
          ),
        ),
        <_Expected>[(1, 9, true, FoldingRegionSource.provider, null)],
      );
    });

    test('a user-defined B range wins even when contained in A', () {
      // A = (1,10), B = (3,5) userDefined: A is accepted first, then the
      // contained user range is accepted inside it. A crossing user range
      // would have skipped A instead.
      final List<FoldingRegion> result = sanitizeAndMergeFoldingRegions(
        <FoldingRegion>[_f(1, 10)],
        <FoldingRegion>[_f(3, 5, source: FoldingRegionSource.userDefined)],
        maxLineNumber: 10,
      );
      expect(_shape(result), <_Expected>[
        (1, 10, false, FoldingRegionSource.provider, null),
        (3, 5, false, FoldingRegionSource.userDefined, null),
      ]);
    });
  });

  group('FoldingModel.setRegions -> sanitizeAndMerge wiring', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create('a\nb\nc\nd\ne\nf\ng\nh\ni\nj');
      folds = FoldingModel(doc);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('sanitizes provider input: duplicate start and crossing ranges are '
        'dropped, out-of-order input is sorted', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 9),
        FoldingRegion(startLine: 6, endLine: 10),
        FoldingRegion(startLine: 4, endLine: 4),
        FoldingRegion(startLine: 2, endLine: 8),
        FoldingRegion(
          startLine: 1,
          endLine: 10,
          kind: FoldingRegionKind.comment,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 10, false, FoldingRegionSource.provider, FoldingRegionKind.comment),
        (2, 8, false, FoldingRegionSource.provider, null),
      ], reason: 'sorted start; duplicate (1,9) and crossing (6,10) dropped');
    });

    test('a previously collapsed fold stays collapsed when the provider '
        'changes its span but keeps its start line', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 6),
      ]);
      expect(
        _shape(folds.regions()),
        <_Expected>[(2, 6, true, FoldingRegionSource.provider, null)],
        reason:
            'upstream sanitizeAndMerge keeps the new span, B collapsed state',
      );
    });

    test('a collapsed range omitted by the provider survives as recovered', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 6, endLine: 8),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.recovered, null),
        (6, 8, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('a user-defined range wins over overlapping provider ranges and '
        'survives later refreshes', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 6, isManual: true),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, false, FoldingRegionSource.userDefined, null),
      ]);

      // Same start as the manual range: B wins. (1,3) crosses the manual
      // range, so the provider lookahead skips it too.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, false, FoldingRegionSource.userDefined, null),
      ]);

      // A later provider refresh with a disjoint range keeps the manual fold
      // even though it is not collapsed.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 7, endLine: 9),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, false, FoldingRegionSource.userDefined, null),
        (7, 9, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('regions() preserves kind and origin across a provider re-declaration', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(
          startLine: 1,
          endLine: 4,
          kind: FoldingRegionKind.comment,
        ),
        FoldingRegion(
          startLine: 5,
          endLine: 8,
          isCollapsed: true,
          kind: FoldingRegionKind.imports,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 4, false, FoldingRegionSource.provider, FoldingRegionKind.comment),
        (5, 8, true, FoldingRegionSource.provider, FoldingRegionKind.imports),
      ]);

      // Provider refresh: the second range loses its `isCollapsed` flag in the
      // new list, but the current folded state keeps it collapsed, and both
      // kinds come from the fresh provider ranges.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(
          startLine: 1,
          endLine: 4,
          kind: FoldingRegionKind.comment,
        ),
        FoldingRegion(
          startLine: 5,
          endLine: 8,
          kind: FoldingRegionKind.imports,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 4, false, FoldingRegionSource.provider, FoldingRegionKind.comment),
        (5, 8, true, FoldingRegionSource.provider, FoldingRegionKind.imports),
      ]);
    });

    test('an empty provider list keeps collapsed and manual ranges (upstream '
        'update FoldingRegions([]))', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 6, endLine: 8, isManual: true),
      ]);
      folds.setCollapsed(2, collapsed: true);

      folds.setRegions(const <FoldingRegion>[]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.recovered, null),
        (6, 8, false, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('a stale incoming range past EOF is dropped, not clamped (upstream '
        'sanitizeAndMerge maxLineNumber)', () {
      // Upstream `FoldingModel.update` passes `getLineCount()`
      // (`foldingModel.ts:132-136`) into `sanitizeAndMerge`, whose acceptance
      // test rejects `endLineNumber > maxLineNumber`
      // (`foldingRanges.ts:375-379`); the range is not shortened.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 99),
      ]);
      expect(folds.regions(), isEmpty);

      // A range that ends exactly at the last line is valid.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 10),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (3, 10, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('a stale incoming range with start past EOF is dropped too', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 11, endLine: 99),
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ]);
    });

    test(
      'tracked edits still move sanitized ranges and keep collapse/recovered '
      'state',
      () {
        folds.setRegions(const <FoldingRegion>[
          FoldingRegion(startLine: 2, endLine: 4),
          FoldingRegion(startLine: 6, endLine: 8),
        ]);
        folds.setCollapsed(2, collapsed: true);
        folds.setCollapsed(6, collapsed: true);
        expect(folds.collapsedRegions(), hasLength(2));

        // Insert a line above the first range: both ranges shift down.
        doc.applyEdits(<ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(1, 1, 1, 1),
            'header\n',
            false,
            false,
            false,
          ),
        ]);
        expect(_shape(folds.regions()), <_Expected>[
          (3, 5, true, FoldingRegionSource.provider, null),
          (7, 9, true, FoldingRegionSource.provider, null),
        ]);
        expect(
          folds.collapsedRegions().map(
            (FoldingRegion region) => (region.startLine, region.endLine),
          ),
          <(int, int)>[(3, 5), (7, 9)],
        );
      },
    );
  });
}
