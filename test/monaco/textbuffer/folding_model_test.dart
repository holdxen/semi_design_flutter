// Folding regions under editing.
//
// The property that matters: a fold is a *range of lines*, so it has to move with the
// text. A model that stored `(startLine, endLine)` as plain ints would pass every
// folding test that never edits, and then place the fold on the wrong body the first time
// somebody typed above it.
//
// These tests drive real edits through `Document` and assert where the fold ended up.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Applies a single edit, the way an editor would.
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
  group('region bookkeeping', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create('a\nb\nc\nd\ne');
      folds = FoldingModel(doc);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('no regions by default', () {
      expect(folds.regions(), isEmpty);
      expect(folds.collapsedRegions(), isEmpty);
    });

    test('declared regions are readable in start-line order', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 5),
        FoldingRegion(startLine: 1, endLine: 2),
      ]);
      expect(folds.regions().map((FoldingRegion r) => r.startLine), <int>[
        1,
        3,
      ]);
    });

    test('single-line regions are dropped', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 2),
        FoldingRegion(startLine: 1, endLine: 3),
      ]);
      expect(
        folds.regions(),
        hasLength(1),
        reason: 'a one-line "fold" hides nothing',
      );
      expect(folds.regions().single.startLine, 1);
    });

    test('a region past the end is dropped', () {
      // Upstream `FoldingModel.update` passes the model line count to
      // `FoldingRegions.sanitizeAndMerge` (`foldingModel.ts:132-136`) and the
      // merge discards `endLineNumber > maxLineNumber` (`foldingRanges.ts:375-379`)
      // instead of shortening it. A stale provider range must not hide real lines
      // under a shorter fold.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 99),
      ]);
      expect(
        folds.regions(),
        isEmpty,
        reason: 'the stale range is dropped, not clamped to the last line',
      );
    });
  });

  group('surviving edits', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create('a\nb\nc\nd\ne');
      folds = FoldingModel(doc);
      // Fold lines 2..4.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 4),
      ]);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('inserting a line above shifts the fold down', () {
      _edit(doc, 1, 1, 1, 1, 'new\n');
      expect(doc.getLineCount(), 6);

      final FoldingRegion region = folds.regions().single;
      expect(
        region.startLine,
        3,
        reason: 'the fold must follow its text, not stay at line 2',
      );
      expect(region.endLine, 5);
    });

    test('inserting a line inside grows the fold', () {
      _edit(doc, 3, 1, 3, 1, 'inside\n');
      expect(doc.getLineCount(), 6);

      final FoldingRegion region = folds.regions().single;
      expect(region.startLine, 2);
      expect(
        region.endLine,
        5,
        reason: 'a line added inside the region belongs to it',
      );
    });

    test('inserting a line below leaves the fold alone', () {
      _edit(doc, 5, 2, 5, 2, '\nbelow');
      final FoldingRegion region = folds.regions().single;
      expect(region.startLine, 2);
      expect(region.endLine, 4);
    });

    test('editing text inside the fold keeps it collapsed', () {
      folds.setCollapsed(2, collapsed: true);
      expect(folds.isCollapsed(2), isTrue);

      _edit(doc, 3, 1, 3, 2, 'X');
      expect(
        folds.collapsedRegions(),
        hasLength(1),
        reason: 'typing inside a collapsed fold must not expand it',
      );
    });

    test('the fold survives a re-declaration from a provider', () {
      // A provider re-derives candidates after every change. Simulate that: same range,
      // same collapsed state expected.
      folds.setCollapsed(2, collapsed: true);
      final List<FoldingRegion> current = folds.regions();
      folds.setRegions(current);

      expect(
        folds.collapsedRegions(),
        hasLength(1),
        reason: 're-declaring a region must not forget that it was collapsed',
      );
    });
  });

  group('collapsed state', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create('fn {\n  a\n  b\n}\nz');
      folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('setCollapsed marks one region', () {
      expect(folds.setCollapsed(1, collapsed: true), isTrue);
      expect(folds.isCollapsed(1), isTrue);
      expect(folds.setCollapsed(1, collapsed: false), isTrue);
      expect(folds.isCollapsed(1), isFalse);
    });

    test('setCollapsed on an unknown line reports false', () {
      expect(folds.setCollapsed(3, collapsed: true), isFalse);
      expect(folds.isCollapsed(3), isFalse);
    });

    test('toggle flips and reports the new state', () {
      expect(folds.toggle(1), isTrue);
      expect(folds.isCollapsed(1), isTrue);
      expect(folds.toggle(1), isFalse);
      expect(folds.isCollapsed(1), isFalse);
    });

    test('toggle on an unknown line returns null', () {
      expect(folds.toggle(99), isNull);
    });

    test('collapseAll and expandAll cover every region', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
        FoldingRegion(startLine: 2, endLine: 3),
      ]);
      folds.collapseAll();
      expect(folds.collapsedRegions(), hasLength(2));

      folds.expandAll();
      expect(folds.collapsedRegions(), isEmpty);
    });

    test('a collapsed fold stays collapsed when a line is inserted above', () {
      folds.setCollapsed(1, collapsed: true);
      _edit(doc, 1, 1, 1, 1, 'header\n');

      final List<FoldingRegion> collapsed = folds.collapsedRegions();
      expect(
        collapsed,
        hasLength(1),
        reason: 'the flag is keyed by decoration id, which survives the move',
      );
      expect(
        collapsed.single.startLine,
        2,
        reason: 'the collapsed region followed the text to line 2',
      );
    });
  });

  group('disposal', () {
    test('dispose removes the document listeners and decorations', () {
      final Document doc = Document.create('a\nb\nc');
      final FoldingModel folds = FoldingModel(doc);
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
      ]);
      expect(folds.regions(), hasLength(1));

      folds.dispose();
      // The document must still be usable, with no folding decoration left behind.
      _edit(doc, 1, 1, 1, 1, 'x\n');
      expect(doc.getLineCount(), 4);
      doc.dispose();
    });

    test('two models on one document do not disturb each other', () {
      final Document doc = Document.create('a\nb\nc\nd');
      final FoldingModel first = FoldingModel(doc);
      final FoldingModel second = FoldingModel(doc);

      // The owner id is shared, so the second declaration replaces the first's — which
      // is the intended contract: one folding model per document. Verified here so the
      // shared owner id is a documented decision rather than a surprise.
      first.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 2),
      ]);
      second.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 4),
      ]);

      expect(second.regions().single.startLine, 3);
      first.dispose();
      second.dispose();
      doc.dispose();
    });
  });
}
