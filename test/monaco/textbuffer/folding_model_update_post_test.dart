// wave158 `FoldingModel` helpers the semi production wiring needs:
// upstream `FoldingModel.updatePost` (`foldingModel.ts:138-159`) and the
// user-defined list B merge (`folding.ts:1124-1168`), plus the model's
// decoration owner id actually owning the tracked ranges.
//
//  * `updatePost` installs a complete region set (the explicit host list's
//    capped provider ranges) without merging/recovering against the previous
//    set; it keeps same-level crossings from `sanitizeRanges` and normalizes
//    duplicates; a range outside the document is clamped so the decoration
//    range stays legal (upstream producers already filter `end <= nLines`,
//    `syntaxRangeProvider.ts:77-81`).
//  * `addManualRanges` is `sanitizeAndMerge(regions(), manual, lineCount)`:
//    manual ranges are always `FoldSource.userDefined`, win an equal start and
//    a crossing past a provider range, keep a containing provider range,
//    ranges outside the document are dropped by the merge (`end > lineCount`,
//    `foldingRanges.ts:375-379`), and `isCollapsed` is kept.
//  * `_installRegions` adds the tracked decorations with `FoldingModel.ownerId`,
//    so `removeDecorationsWithOwnerId` / `dispose` really drop the previous
//    set (a leaked owner-0 decoration tree would accumulate on every refresh).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart'
    show ModelDecoration;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

List<(int, int)> _spans(FoldingModel folds) =>
    folds.regions().map((FoldingRegion r) => (r.startLine, r.endLine)).toList();

void main() {
  late Document doc;
  late FoldingModel folds;

  setUp(() {
    doc = Document.create('a\nb\nc\nd\ne\nf\ng\nh');
    folds = FoldingModel(doc);
  });

  tearDown(() {
    folds.dispose();
    doc.dispose();
  });

  group('updatePost (upstream foldingModel.ts:138-159)', () {
    test('installs a fresh region set without merging or recovering the previous one', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
      folds.setCollapsed(1, collapsed: true);
      expect(folds.isCollapsed(1), isTrue);

      // A host re-install: the old collapsed 1..4 is not list B, so it is
      // neither kept nor recovered; the new set replaces it.
      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 5, endLine: 6),
      ]);
      expect(_spans(folds), <(int, int)>[(5, 6)]);
      expect(folds.regions().single.isCollapsed, isFalse);
      expect(folds.regions().single.source, FoldingRegionSource.provider);
    });

    test(
      'keeps same-level crossings (sanitizeRanges output) unlike setRegions',
      () {
        folds.updatePost(const <FoldingRegion>[
          FoldingRegion(startLine: 3, endLine: 7),
          FoldingRegion(startLine: 1, endLine: 5),
          FoldingRegion(startLine: 6, endLine: 8),
        ]);
        expect(
          _spans(folds),
          <(int, int)>[(1, 5), (3, 7), (6, 8)],
          reason:
              'a host list is the already-sanitized provider result: `sanitizeRanges` '
              'keeps a crossing at its level and `updatePost` must not drop it',
        );

        // The same crossing through `setRegions` (the merge) is rejected by
        // `sanitizeAndMerge`'s containment check.
        folds.setRegions(const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 5),
          FoldingRegion(startLine: 3, endLine: 7),
          FoldingRegion(startLine: 6, endLine: 8),
        ]);
        expect(_spans(folds), <(int, int)>[(1, 5), (6, 8)]);
      },
    );

    test('equal starts keep the outer range; updatePost clamps out-of-document '
        'ranges so the decoration range stays legal', () {
      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
        FoldingRegion(startLine: 1, endLine: 6),
      ]);
      expect(_spans(folds), <(int, int)>[(1, 6)]);

      // 8-line document: 0..3 clamps to 1..3, 8..12 clamps to 8..8 and is no
      // longer foldable, 4..9 clamps to 4..8; 2..2 hides nothing.
      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 9),
        FoldingRegion(startLine: 2, endLine: 2),
        FoldingRegion(startLine: 8, endLine: 12),
        FoldingRegion(startLine: 0, endLine: 3),
      ]);
      expect(_spans(folds), <(int, int)>[(1, 3), (4, 8)]);
    });

    test('installed regions stay tracked across edits like setRegions', () {
      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4, isCollapsed: true),
      ]);
      _edit(doc, 1, 1, 1, 1, 'header\n');
      expect(_spans(folds), <(int, int)>[(3, 5)]);
      expect(folds.isCollapsed(3), isTrue);
    });
  });

  group('addManualRanges (upstream FoldRangeFromSelectionAction)', () {
    test(
      'manual is userDefined list B: wins an equal start and a crossing',
      () {
        folds.setRegions(const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 8),
          FoldingRegion(startLine: 2, endLine: 7),
        ]);
        folds.addManualRanges(const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 4, isCollapsed: true),
          FoldingRegion(startLine: 3, endLine: 8),
        ]);
        // The manual 1..4 wins the equal start with 1..8; 3..8 crosses 1..4 so
        // the merge rejects it, and the provider 2..7 is discarded by 3..8's
        // user-defined lookahead.
        expect(
          folds
              .regions()
              .map(
                (FoldingRegion r) =>
                    (r.startLine, r.endLine, r.source, r.isCollapsed),
              )
              .toList(),
          <(int, int, FoldingRegionSource, bool)>[
            (1, 4, FoldingRegionSource.userDefined, true),
          ],
        );
      },
    );

    test('a manual range contained in a provider range keeps both', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 8),
      ]);
      folds.addManualRanges(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 5, isCollapsed: true),
      ]);
      expect(_spans(folds), <(int, int)>[(1, 8), (3, 5)]);
      expect(folds.regions().first.source, FoldingRegionSource.provider);
      expect(folds.regions().last.source, FoldingRegionSource.userDefined);
      expect(folds.regions().last.isCollapsed, isTrue);
    });

    test(
      'provider-sourced input becomes userDefined and collapse state is kept',
      () {
        folds.setRegions(const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 2),
        ]);
        folds.addManualRanges(const <FoldingRegion>[
          FoldingRegion(startLine: 4, endLine: 6, isCollapsed: true),
        ]);
        expect(
          folds
              .regions()
              .map((FoldingRegion r) => (r.startLine, r.source, r.isCollapsed))
              .toList(),
          <(int, FoldingRegionSource, bool)>[
            (1, FoldingRegionSource.provider, false),
            (4, FoldingRegionSource.userDefined, true),
          ],
        );
      },
    );

    test('manual ranges outside the document are dropped, not clamped', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 2),
      ]);
      folds.addManualRanges(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 9),
        FoldingRegion(startLine: 0, endLine: 2),
        FoldingRegion(startLine: 5, endLine: 5),
      ]);
      expect(_spans(folds), <(int, int)>[(1, 2)]);
    });
  });

  group('tracked decoration ownership', () {
    test('folding decorations carry FoldingModel.ownerId and are replaced/removed', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
      expect(
        doc.getAllDecorations(FoldingModel.ownerId),
        hasLength(1),
        reason:
            'the decoration must carry FoldingModel.ownerId: a fold decoration '
            'added with the default owner id would never be removed by '
            '`removeDecorationsWithOwnerId(FoldingModel.ownerId)` and would '
            'accumulate on every refresh',
      );
      final String firstId = doc
          .getAllDecorations(FoldingModel.ownerId)
          .single
          .id;

      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
        FoldingRegion(startLine: 5, endLine: 6),
      ]);
      expect(doc.getAllDecorations(FoldingModel.ownerId), hasLength(2));
      expect(
        doc
            .getAllDecorations(FoldingModel.ownerId)
            .any((ModelDecoration d) => d.id == firstId),
        isFalse,
        reason: 'the previous decoration was replaced, not orphaned',
      );

      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
      expect(doc.getAllDecorations(FoldingModel.ownerId), hasLength(1));

      folds.dispose();
      expect(doc.getAllDecorations(FoldingModel.ownerId), isEmpty);
    });
  });
}
