// Upstream-derived tests for the `FoldingModel` residuals left after
// wave152/wave153:
//
//  * `update(newRegions, selection)` selection blocking
//    (`contrib/folding/browser/foldingModel.ts:132-136,213-236` +
//    `foldingRanges.ts:301-398`);
//  * collapse-state memento `getMemento`/`applyMemento`
//    (`foldingModel.ts:238-292`, `folding.ts:191-223`);
//  * `removeManualRanges` (`foldingModel.ts:100-131`) — the five fixtures are
//    the upstream `foldingModel.test.ts:877-1005` cases.
//
// The checksum values are the upstream `base/common/hash.ts` `hash(... ) %
// 1000000` results for the two lines `start + 1` and `end` of the fixture
// document (verified against `node` with the pinned VS Code hash function).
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

void _edit(
  Document doc,
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
  String text,
) {
  doc.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      Range(startLine, startColumn, endLine, endColumn),
      text,
      false,
      false,
      false,
    ),
  ]);
}

void main() {
  // Ten lines a..j: line n is the nth letter. `FoldingLineMemento` checksums
  // in these tests are over `lineContent(start + 1) + lineContent(end)`.
  const String tenLines = 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj';

  group('setRegions selection blocking (upstream FoldingModel.update '
      'selection)', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create(tenLines);
      folds = FoldingModel(doc);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('a selection inside an unchanged collapsed range expands it', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      // `_currentFoldedOrManualRanges(selection)` checks
      // `startsInside(start + 1, end)`; an unchanged span keeps B's
      // (now uncollapsed) state, unlike the pure helper without selection.
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)],
        selectionStartLines: const <int>[3],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ]);

      folds.setCollapsed(2, collapsed: true);
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)],
        selectionStartLines: const <int>[4],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ], reason: 'the end line is inside the hidden area start+1..end');
    });

    test('a selection on the head line or after the fold does not block an '
        'unchanged range', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      for (final int line in <int>[1, 2, 5, 6]) {
        folds.setRegions(
          const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)],
          selectionStartLines: <int>[line],
        );
        expect(
          _shape(folds.regions()),
          <_Expected>[(2, 4, true, FoldingRegionSource.provider, null)],
          reason:
              'line $line is outside start+1..end and the span is unchanged',
        );
      }
    });

    test('a changed span is blocked by a selection in start+1..end+1', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      // Provider moves the end to 6; selection line 7 is the inclusive end+1.
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 6)],
        selectionStartLines: const <int>[7],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, false, FoldingRegionSource.provider, null),
      ]);

      // Same selection in the old hidden area also uncollapses B first.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 6)],
        selectionStartLines: const <int>[4],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, false, FoldingRegionSource.provider, null),
      ]);

      // 8 is outside start+1..end+1 (3..7): the changed span stays collapsed.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 6)],
        selectionStartLines: const <int>[8],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 6, true, FoldingRegionSource.provider, null),
      ]);
    });

    test('multiple selection start lines: any inside the hidden area blocks', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      // Only each selection's start line is consulted; 1 and 9 are outside.
      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)],
        selectionStartLines: const <int>[1, 9],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.provider, null),
      ]);

      folds.setRegions(
        const <FoldingRegion>[FoldingRegion(startLine: 2, endLine: 4)],
        selectionStartLines: const <int>[1, 3, 9],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('a collapsed manual range is also expanded by a selection inside it', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5, isManual: true),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setRegions(
        const <FoldingRegion>[],
        selectionStartLines: const <int>[4],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 5, false, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('a collapsed range omitted by the provider stays when a selection '
        'uncollapses it, otherwise it becomes recovered', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);
      // Selection line 5 is outside start+1..end, so B stays collapsed and the
      // omitted range becomes recovered.
      folds.setRegions(
        const <FoldingRegion>[],
        selectionStartLines: const <int>[5],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.recovered, null),
      ]);

      // A selection inside the recovered range's hidden area (start+1..end)
      // uncollapses B; it stays recovered because its source is not provider.
      folds.setRegions(
        const <FoldingRegion>[],
        selectionStartLines: const <int>[3],
      );
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.recovered, null),
      ]);
    });

    test('selection blocking agrees with the upstream deleted-lines fixture', () {
      // `foldingModel.test.ts:243-281` `delete`: toggle the 6..8 fold, delete
      // lines 6..9 partially, then update with the selection on line 7.
      final Document lines = Document.create(
        'function foo() {\n'
        '  switch (x) {\n'
        '    case 1:\n'
        '      //hello1\n'
        '      break;\n'
        '    case 2:\n'
        '      //hello2\n'
        '      break;\n'
        '    case 3:\n'
        '      //hello3\n'
        '      break;\n'
        '  }\n'
        '}',
      );
      final FoldingModel model = FoldingModel(lines);
      addTearDown(() {
        model.dispose();
        lines.dispose();
      });
      model.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 12),
        FoldingRegion(startLine: 2, endLine: 11),
        FoldingRegion(startLine: 3, endLine: 5),
        FoldingRegion(startLine: 6, endLine: 8),
        FoldingRegion(startLine: 9, endLine: 11),
      ]);
      model.setCollapsed(6, collapsed: true);

      // Delete the four lines 6..9 (the tracked 6..8 fold collapses to the
      // start line; the provider then reports the post-delete 6..8 range).
      _edit(lines, 6, 1, 10, 1, '');
      expect(lines.getLineCount(), 9);

      model.setRegions(
        const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 9),
          FoldingRegion(startLine: 2, endLine: 8),
          FoldingRegion(startLine: 3, endLine: 5),
          FoldingRegion(startLine: 6, endLine: 8),
        ],
        selectionStartLines: const <int>[7],
      );
      expect(_shape(model.regions()), <_Expected>[
        (1, 9, false, FoldingRegionSource.provider, null),
        (2, 8, false, FoldingRegionSource.provider, null),
        (3, 5, false, FoldingRegionSource.provider, null),
        (6, 8, false, FoldingRegionSource.provider, null),
      ], reason: 'selection on line 7 expands the 6..8 fold after the edit');
    });
  });

  group('getMemento/applyMemento (upstream foldingModel.ts memento)', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create(tenLines);
      folds = FoldingModel(doc);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('getMemento is null when nothing is collapsed or manual', () {
      expect(folds.getMemento(), isNull);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      expect(folds.getMemento(), isNull,
          reason: 'an expanded provider range is not part of the memento');
    });

    test('getMemento lists collapsed and manual ranges with upstream checksums', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(
          startLine: 2,
          endLine: 4,
          kind: FoldingRegionKind.comment,
        ),
        FoldingRegion(startLine: 5, endLine: 7),
        FoldingRegion(startLine: 8, endLine: 10, isManual: true),
      ]);
      folds.setCollapsed(5, collapsed: true);

      final List<FoldingLineMemento>? memento = folds.getMemento();
      expect(memento, const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 5,
          endLine: 7,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
          checksum: 593002,
        ),
        FoldingLineMemento(
          startLine: 8,
          endLine: 10,
          isCollapsed: false,
          source: FoldingRegionSource.userDefined,
          checksum: 593098,
        ),
      ]);
      expect(memento!.first, memento.first);
      expect(memento.first.hashCode, memento.first.hashCode);
      expect(memento.first, isNot(memento.last));
      expect(memento.first.toString(), contains('checksum: 593002'));
    });

    test('getMemento includes a collapsed provider range and keeps order', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setCollapsed(5, collapsed: true);
      final List<FoldingLineMemento>? memento = folds.getMemento();
      expect(memento, const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 2,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
          checksum: 592906,
        ),
        FoldingLineMemento(
          startLine: 5,
          endLine: 7,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
          checksum: 593002,
        ),
      ]);
    });

    test('applyMemento restores collapsed provider and manual ranges into a '
        'fresh provider model', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(
          startLine: 2,
          endLine: 4,
          kind: FoldingRegionKind.comment,
        ),
        FoldingRegion(
          startLine: 5,
          endLine: 7,
          kind: FoldingRegionKind.imports,
        ),
        FoldingRegion(startLine: 8, endLine: 10),
      ]);

      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 2,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
          checksum: 592906,
        ),
        FoldingLineMemento(
          startLine: 8,
          endLine: 10,
          isCollapsed: false,
          source: FoldingRegionSource.userDefined,
          checksum: 593098,
        ),
      ]);

      expect(_shape(folds.regions()), <_Expected>[
        (
          2,
          4,
          true,
          FoldingRegionSource.provider,
          FoldingRegionKind.comment,
        ),
        (
          5,
          7,
          false,
          FoldingRegionSource.provider,
          FoldingRegionKind.imports,
        ),
        (8, 10, false, FoldingRegionSource.userDefined, null),
      ], reason: 'A keeps kind; a same-start user-defined B wins without kind');
    });

    test('a full memento round trip survives a fresh model', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7),
        FoldingRegion(startLine: 8, endLine: 10, isManual: true),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setCollapsed(8, collapsed: true);
      final List<FoldingLineMemento>? saved = folds.getMemento();
      expect(saved, hasLength(2),
          reason: 'the uncollapsed provider range 5..7 is not saved');

      final FoldingModel restored = FoldingModel(doc);
      addTearDown(restored.dispose);
      restored.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7),
        FoldingRegion(startLine: 8, endLine: 10),
      ]);
      restored.applyMemento(saved!);
      expect(_shape(restored.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.provider, null),
        (5, 7, false, FoldingRegionSource.provider, null),
        (8, 10, true, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('applyMemento defaults isCollapsed to true and source to provider, '
        'and skips invalid or out-of-document entries', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7),
        FoldingRegion(startLine: 8, endLine: 10),
      ]);
      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(startLine: 1, endLine: 1),
        FoldingLineMemento(startLine: 0, endLine: 3),
        FoldingLineMemento(startLine: 2, endLine: 99),
        FoldingLineMemento(startLine: 2, endLine: 4),
        FoldingLineMemento(startLine: 5, endLine: 7, isCollapsed: false),
        FoldingLineMemento(
          startLine: 8,
          endLine: 10,
          isCollapsed: true,
          source: FoldingRegionSource.userDefined,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.provider, null),
        (5, 7, false, FoldingRegionSource.provider, null),
        (8, 10, true, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('checksum absent or zero restores regardless of the current content', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7),
      ]);
      _edit(doc, 1, 1, 1, 1, 'changed\n');
      // The doc now starts with "changed"; checksums would not match a saved
      // value, but absent/zero checksums are not verified (upstream
      // `if (!range.checksum || ...)`).
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 5),
        FoldingRegion(startLine: 6, endLine: 8),
      ]);
      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(startLine: 3, endLine: 5),
        FoldingLineMemento(
          startLine: 6,
          endLine: 8,
          isCollapsed: false,
          source: FoldingRegionSource.userDefined,
          checksum: 0,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (3, 5, true, FoldingRegionSource.provider, null),
        (6, 8, false, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('a negative JS hash remainder stays negative like upstream `%`', () {
      final Document negativeDoc = Document.create('x\nAA\nfoo');
      addTearDown(negativeDoc.dispose);
      final FoldingModel negative = FoldingModel(negativeDoc);
      addTearDown(negative.dispose);
      negative.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
      ]);
      negative.setCollapsed(1, collapsed: true);
      final List<FoldingLineMemento>? memento = negative.getMemento();
      expect(
        memento!.single.checksum,
        -504995,
        reason:
            'hash("AA" + "foo") = -43504995; JS -43504995 % 1000000 = -504995',
      );
      // A negative checksum is truthy and must round-trip.
      negative.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
      ]);
      negative.applyMemento(memento);
      expect(_shape(negative.regions()), <_Expected>[
        (1, 3, true, FoldingRegionSource.provider, null),
      ]);
    });

    test('checksum is over lines start+1 and end: a middle-line edit still '
        'restores, an endpoint edit does not', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      folds.setCollapsed(2, collapsed: true);
      final List<FoldingLineMemento>? memento = folds.getMemento();
      expect(memento!.single.checksum, 592907);
      folds.dispose();

      // Edit line 4 (neither start+1=3 nor end=5): checksum is unchanged.
      final Document middleDoc = Document.create(tenLines);
      addTearDown(middleDoc.dispose);
      _edit(middleDoc, 4, 1, 4, 2, 'X');
      final FoldingModel middle = FoldingModel(middleDoc);
      addTearDown(middle.dispose);
      middle.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      middle.applyMemento(memento);
      expect(_shape(middle.regions()), <_Expected>[
        (2, 5, true, FoldingRegionSource.provider, null),
      ]);

      // Edit line 3 (start+1): checksum mismatches, so the fold is not restored.
      final Document endpointDoc = Document.create(tenLines);
      addTearDown(endpointDoc.dispose);
      _edit(endpointDoc, 3, 1, 3, 2, 'X');
      final FoldingModel endpoint = FoldingModel(endpointDoc);
      addTearDown(endpoint.dispose);
      endpoint.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      endpoint.applyMemento(memento);
      expect(_shape(endpoint.regions()), <_Expected>[
        (2, 5, false, FoldingRegionSource.provider, null),
      ]);

      // An explicit wrong checksum is skipped the same way.
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 2,
          endLine: 5,
          isCollapsed: true,
          checksum: 12345,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 5, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('applyMemento merges user-defined wins and recovers provider entries '
        'missing from the current model', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 10),
        FoldingRegion(startLine: 2, endLine: 5),
      ]);
      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 3,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.userDefined,
        ),
        FoldingLineMemento(
          startLine: 7,
          endLine: 8,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 10, false, FoldingRegionSource.provider, null),
        (2, 5, false, FoldingRegionSource.provider, null),
        (3, 4, true, FoldingRegionSource.userDefined, null),
        (7, 8, true, FoldingRegionSource.recovered, null),
      ]);
    });

    test('applyMemento with no restorable entries keeps current regions and '
        'their collapse state', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);

      folds.applyMemento(const <FoldingLineMemento>[]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.provider, null),
      ]);

      folds.applyMemento(const <FoldingLineMemento>[
        FoldingLineMemento(
          startLine: 2,
          endLine: 4,
          isCollapsed: false,
          checksum: 12345,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.provider, null),
      ], reason: 'the mismatched entry is dropped; A keeps its collapsed flag');
    });
  });

  group('removeManualRanges (upstream foldingModel.test.ts fixtures)', () {
    late Document doc;
    late FoldingModel folds;

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('cursor on manual range removes innermost only', () {
      doc = Document.create(
        'class A {\n'
        '  void foo() {\n'
        '    if (true) {\n'
        '      return;\n'
        '    }\n'
        '  }\n'
        '}',
      );
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 6),
        FoldingRegion(startLine: 2, endLine: 5, isManual: true),
        FoldingRegion(startLine: 3, endLine: 4, isManual: true),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 6, false, FoldingRegionSource.provider, null),
        (2, 5, false, FoldingRegionSource.userDefined, null),
        (3, 4, false, FoldingRegionSource.userDefined, null),
      ]);

      folds.removeManualRanges(<Range>[Range(4, 1, 4, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 6, false, FoldingRegionSource.provider, null),
        (2, 5, false, FoldingRegionSource.userDefined, null),
      ]);

      folds.removeManualRanges(<Range>[Range(3, 1, 3, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 6, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('cursor skips provider ranges to remove nearest manual range', () {
      doc = Document.create('class A {\n  void foo() {\n    return;\n  }\n}');
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 5, isManual: true),
        FoldingRegion(startLine: 2, endLine: 4),
      ]);

      folds.removeManualRanges(<Range>[Range(3, 1, 3, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('cursor not on manual range removes all manual ranges', () {
      doc = Document.create(
        '// header\nclass A {\n  void foo() {\n  }\n}\n// footer',
      );
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 3, endLine: 4, isManual: true),
      ]);

      // A non-empty single-line selection outside the manual range preserves it.
      folds.removeManualRanges(<Range>[Range(6, 1, 6, 2)]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
        (3, 4, false, FoldingRegionSource.userDefined, null),
      ]);

      // A collapsed cursor at line 6 is outside every range -> removeAll.
      folds.removeManualRanges(<Range>[Range(6, 1, 6, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('single-line selection removes all intersecting manual ranges', () {
      doc = Document.create(
        'class A {\n'
        '  void foo() {\n'
        '    if (true) {\n'
        '      return;\n'
        '    }\n'
        '  }\n'
        '}',
      );
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 6),
        FoldingRegion(startLine: 2, endLine: 5, isManual: true),
        FoldingRegion(startLine: 3, endLine: 4, isManual: true),
      ]);

      folds.removeManualRanges(<Range>[Range(4, 1, 4, 2)]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 6, false, FoldingRegionSource.provider, null),
      ]);
    });

    test('selection range removes intersecting manual ranges', () {
      doc = Document.create(
        'class A {\n  void foo() {\n  }\n  void bar() {\n  }\n}',
      );
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 5),
        FoldingRegion(startLine: 2, endLine: 3, isManual: true),
        FoldingRegion(startLine: 4, endLine: 5, isManual: true),
      ]);

      folds.removeManualRanges(<Range>[Range(2, 1, 3, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 5, false, FoldingRegionSource.provider, null),
        (4, 5, false, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('non-provider recovered ranges are removable like upstream '
        'source !== provider', () {
      // A collapsed provider range omitted by a refresh becomes recovered.
      folds = FoldingModel(doc = Document.create(tenLines));
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      folds.setCollapsed(2, collapsed: true);
      folds.setRegions(const <FoldingRegion>[]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, true, FoldingRegionSource.recovered, null),
      ]);

      // Collapsed cursor at line 3: the innermost range is recovered (not
      // provider), so `removeManualRanges` removes it (upstream keeps only
      // `source === provider`).
      folds.removeManualRanges(<Range>[Range(3, 1, 3, 1)]);
      expect(folds.regions(), isEmpty);
    });

    test('a collapsed cursor on a provider range with no manual ancestor '
        'removes all manual ranges and keeps provider collapse state', () {
      folds = FoldingModel(doc = Document.create(tenLines));
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 10),
        FoldingRegion(startLine: 2, endLine: 8, isManual: true),
      ]);
      folds.setCollapsed(1, collapsed: true);
      folds.setCollapsed(2, collapsed: true);

      // Line 1 is inside the provider range only: findRange -> provider ->
      // parent -1 -> removeAll.
      folds.removeManualRanges(<Range>[Range(1, 1, 1, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 10, true, FoldingRegionSource.provider, null),
      ]);
    });

    test('no selections leaves the current regions untouched', () {
      folds = FoldingModel(doc = Document.create(tenLines));
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
        FoldingRegion(startLine: 5, endLine: 7, isManual: true),
      ]);
      folds.setCollapsed(5, collapsed: true);

      folds.removeManualRanges(<Range>[]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.provider, null),
        (5, 7, true, FoldingRegionSource.userDefined, null),
      ]);
    });

    test('removeManualRanges reads tracked positions after edits', () {
      folds = FoldingModel(doc = Document.create(tenLines));
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 5),
        FoldingRegion(startLine: 3, endLine: 4, isManual: true),
      ]);
      // Insert a line at the top: the provider range moves to 3..6 and the
      // manual one to 4..5.
      _edit(doc, 1, 1, 1, 1, 'header\n');
      expect(_shape(folds.regions()), <_Expected>[
        (3, 6, false, FoldingRegionSource.provider, null),
        (4, 5, false, FoldingRegionSource.userDefined, null),
      ]);

      // The cursor on tracked line 4 hits the shifted manual range and removes
      // it; the provider range stays at its shifted position.
      folds.removeManualRanges(<Range>[Range(4, 1, 4, 1)]);
      expect(_shape(folds.regions()), <_Expected>[
        (3, 6, false, FoldingRegionSource.provider, null),
      ]);
    });
  });
}
