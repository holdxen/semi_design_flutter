// Custom line heights (WP3 P2) — behaviour tests.
//
// These pin the model-space decoration -> view-space height contract:
//   * multiplier x defaultLineHeight, rounded, floored at minimumLineHeight;
//   * overlapping decorations take the maximum;
//   * range -> view lines is folding- and wrapping-aware (hidden lines do not
//     receive heights, wrapped rows do, wrap-boundary affinity is respected);
//   * prefix sums / locate / revision;
//   * `ViewLayout` integration: lineHeightFor, lineTop/lineBottom, contentHeight,
//     locateContentY, scroll/reveal and zone heightInLines using the *default*
//     line height (not the custom one).
//
// The fixed-height fast path is pinned in `view_layout_test.dart`; here we also
// assert that an empty manager leaves it untouched.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/line_heights.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const EditorLineMetrics _paddedMetrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
  paddingTop: 10,
  paddingBottom: 6,
);

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

/// A ViewModel over a fresh document; disposed with the test.
ViewModel _viewModel(Document doc) {
  final TextModel model = TextModel.wrap(doc);
  final ViewModel viewModel = ViewModel(model);
  addTearDown(() {
    viewModel.dispose();
    model.dispose();
  });
  return viewModel;
}

EditorLineHeightDecoration _decoration(
  String id,
  int startLine,
  int endLine,
  double multiplier, {
  int startColumn = 1,
  int? endColumn,
}) {
  return EditorLineHeightDecoration(
    id: id,
    range: Range(startLine, startColumn, endLine, endColumn ?? 1 << 20),
    multiplier: multiplier,
  );
}

void main() {
  group('LineHeightsManager — resolution and queries', () {
    test('custom height is multiplier x default, rounded and floored', () {
      final Document doc = _doc(5);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      manager.apply(<EditorLineHeightDecoration>[
        _decoration('big', 2, 2, 2.0),
        _decoration('fractional', 3, 3, 1.51),
        _decoration('tiny', 4, 4, 0.01),
      ], vm);

      expect(manager.revision, 1);
      expect(manager.hasDecorations, isTrue);
      expect(manager.hasCustomHeights, isTrue);
      expect(manager.heightForViewLine(1), 20);
      expect(manager.heightForViewLine(2), 40);
      // 1.51 * 20 = 30.2 -> round 30.
      expect(manager.heightForViewLine(3), 30);
      // 0.01 * 20 = 0.2 -> floored at minimumLineHeight (8).
      expect(manager.heightForViewLine(4), 8);
      expect(manager.heightForViewLine(5), 20);

      // Prefix sums: 20, 20+40, +30, +8, +20.
      expect(manager.offsetForViewLine(1), 0);
      expect(manager.offsetForViewLine(2), 20);
      expect(manager.offsetForViewLine(3), 60);
      expect(manager.offsetForViewLine(4), 90);
      expect(manager.offsetForViewLine(5), 98);
      expect(manager.offsetForViewLine(6), 118);

      expect(manager.locate(0), (viewLine: 1, top: 0.0, height: 20.0));
      expect(manager.locate(19.9), (viewLine: 1, top: 0.0, height: 20.0));
      expect(manager.locate(20), (viewLine: 2, top: 20.0, height: 40.0));
      expect(manager.locate(59.9), (viewLine: 2, top: 20.0, height: 40.0));
      expect(manager.locate(60), (viewLine: 3, top: 60.0, height: 30.0));
      expect(manager.locate(89.9), (viewLine: 3, top: 60.0, height: 30.0));
      expect(manager.locate(90), (viewLine: 4, top: 90.0, height: 8.0));
      expect(manager.locate(98), (viewLine: 5, top: 98.0, height: 20.0));
      expect(manager.locate(118), isNull, reason: 'past the last line');
      expect(manager.locate(-1), isNull);
    });

    test('overlapping decorations on one line take the maximum', () {
      final Document doc = _doc(3);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      manager.apply(<EditorLineHeightDecoration>[
        _decoration('small', 2, 2, 1.5),
        _decoration('larger', 2, 2, 2.5),
        _decoration('medium', 2, 2, 2.0),
      ], vm);

      expect(manager.heightForViewLine(2), 50);
      expect(manager.offsetForViewLine(3), 70);
    });

    test('a range spanning several lines decorates each of them', () {
      final Document doc = _doc(5);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      manager.apply(<EditorLineHeightDecoration>[
        _decoration('block', 2, 4, 1.5),
      ], vm);

      expect(manager.heightForViewLine(1), 20);
      expect(manager.heightForViewLine(2), 30);
      expect(manager.heightForViewLine(3), 30);
      expect(manager.heightForViewLine(4), 30);
      expect(manager.heightForViewLine(5), 20);
      expect(manager.offsetForViewLine(6), 20 + 30 * 3 + 20);
    });

    test('id lifecycle: add replaces, remove restores, clear wipes', () {
      final Document doc = _doc(4);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      expect(manager.remove('missing', viewModel: vm), isFalse);
      expect(manager.revision, 0);

      manager.add(_decoration('a', 2, 2, 2.0), vm);
      expect(manager.heightForViewLine(2), 40);
      expect(manager.revision, 1);

      // Same id + same geometry is a no-op.
      manager.add(_decoration('a', 2, 2, 2.0), vm);
      expect(manager.revision, 1);

      manager.add(_decoration('a', 2, 2, 3.0), vm);
      expect(manager.heightForViewLine(2), 60);
      expect(manager.revision, 2);
      expect(manager.decorations.length, 1);

      manager.add(_decoration('b', 3, 3, 2.0), vm);
      expect(manager.heightForViewLine(3), 40);
      expect(manager.revision, 3);

      expect(manager.remove('a', viewModel: vm), isTrue);
      expect(manager.heightForViewLine(2), 20);
      expect(manager.heightForViewLine(3), 40);
      expect(manager.revision, 4);

      manager.clear();
      expect(manager.hasDecorations, isFalse);
      expect(manager.hasCustomHeights, isFalse);
      expect(manager.heightForViewLine(3), 20);
      expect(manager.revision, 5);
      expect(manager.locate(0), isNull, reason: 'no projection bound');

      manager.clear();
      expect(manager.revision, 5, reason: 'clearing empty does not bump');
    });

    test('applying an equivalent set does not bump revision', () {
      final Document doc = _doc(4);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      manager.apply(<EditorLineHeightDecoration>[
        _decoration('a', 2, 2, 2.0),
      ], vm);
      final LineHeightsSnapshot first = manager.snapshotFor(
        20,
        vm.viewLineCount,
      );
      manager.apply(<EditorLineHeightDecoration>[
        _decoration('a', 2, 2, 2.0),
      ], vm);

      expect(manager.revision, 1);
      expect(
        identical(manager.snapshotFor(20, vm.viewLineCount), first),
        isTrue,
        reason: 'same geometry keeps the snapshot object/identity',
      );
    });

    test('defaultLineHeight fallback is used for direct manager queries', () {
      final Document doc = _doc(3);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      )..apply(<EditorLineHeightDecoration>[_decoration('a', 2, 2, 2.0)], vm);

      expect(manager.defaultLineHeight, 20);
      // A layout with a different metrics height resolves the same multipliers
      // against its own default.
      final LineHeightsSnapshot other = manager.snapshotFor(
        10,
        vm.viewLineCount,
      );
      expect(other.heightFor(2), 20);
      expect(other.offsetFor(3), 10 + 20);
      expect(
        manager.heightForViewLine(2),
        40,
        reason: 'manager default still 20',
      );
    });
  });

  group('LineHeightsManager — folding and wrapping', () {
    test('hidden fold body lines receive no height', () {
      final Document doc = _doc(20);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 5, endLine: 15),
      ]);
      // View lines: 1..4, 5 (fold head), 16..20 -> 10 rows.
      expect(vm.viewLineCount, 10);

      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );
      manager.apply(<EditorLineHeightDecoration>[
        _decoration('hidden-only', 8, 12, 2.0),
      ], vm);
      expect(manager.hasDecorations, isTrue);
      expect(
        manager.hasCustomHeights,
        isFalse,
        reason: 'range entirely inside the folded region has no visible line',
      );
      expect(manager.revision, 0);
      expect(manager.heightForViewLine(5), 20);

      // A range that starts on the fold head and continues into the hidden body
      // decorates only the visible part (the fold head).
      manager.apply(<EditorLineHeightDecoration>[
        _decoration('head-and-hidden', 5, 8, 2.0),
      ], vm);
      expect(manager.hasCustomHeights, isTrue);
      expect(manager.heightForViewLine(5), 40);
      expect(
        manager.heightForViewLine(6),
        20,
        reason: 'next visible line (m16)',
      );
      // Ten view lines total: fold head 40 + the other nine at 20.
      expect(manager.offsetForViewLine(11), 40 + 9 * 20);
    });

    test('wrapped lines get the height on every row for whole-line ranges', () {
      final Document doc = Document.create('abcdefghij\nxy');
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      vm.setWrapColumn(5);
      // Row 1: "abcde" (m1), row 2: "fghij" (m1), row 3: "xy" (m2).
      expect(vm.viewLineCount, 3);
      expect(vm.getLine(1).modelLineNumber, 1);
      expect(vm.getLine(2).modelLineNumber, 1);
      expect(vm.getLine(3).modelLineNumber, 2);

      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );
      manager.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'whole-line',
          range: Range(1, 1, 1, 11),
          multiplier: 2.0,
        ),
      ], vm);

      expect(manager.heightForViewLine(1), 40);
      expect(manager.heightForViewLine(2), 40);
      expect(manager.heightForViewLine(3), 20);
      expect(manager.offsetForViewLine(4), 40 + 40 + 20);
    });

    test('range boundaries inside a wrapped line follow start/end affinity', () {
      final Document doc = Document.create('abcdefghij\nxy');
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      vm.setWrapColumn(5);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      // (1,6)-(1,10) starts on the continuation row: only row 2 is decorated.
      manager.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'second-row',
          range: Range(1, 6, 1, 10),
          multiplier: 2.0,
        ),
      ], vm);
      expect(manager.heightForViewLine(1), 20);
      expect(manager.heightForViewLine(2), 40);
      expect(manager.heightForViewLine(3), 20);

      // (1,5)-(1,6): end column 6 is the wrap boundary and belongs to the
      // *previous* row (left affinity); start column 5 is in row 1. Only row 1.
      manager.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'boundary-left',
          range: Range(1, 5, 1, 6),
          multiplier: 2.0,
        ),
      ], vm);
      expect(manager.heightForViewLine(1), 40);
      expect(manager.heightForViewLine(2), 20);

      // (1,5)-(1,7): end column 7 is inside row 2 -> rows 1 and 2.
      manager.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'cross-boundary',
          range: Range(1, 5, 1, 7),
          multiplier: 3.0,
        ),
      ], vm);
      expect(manager.heightForViewLine(1), 60);
      expect(manager.heightForViewLine(2), 60);
      expect(manager.heightForViewLine(3), 20);
    });

    test('snapshot auto-syncs when the projection is rebuilt', () {
      final Document doc = _doc(20);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)..apply(
            <EditorLineHeightDecoration>[_decoration('line12', 12, 12, 2.0)],
            vm,
          );
      expect(manager.heightForViewLine(12), 40);
      expect(manager.revision, 1);

      // Folding lines 5..15 hides line 12; computing a layout re-resolves the
      // manager against the new projection.
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 5, endLine: 15),
      ]);
      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
        lineHeights: manager,
      );

      expect(manager.hasCustomHeights, isFalse);
      expect(layout.hasCustomLineHeights, isFalse);
      expect(layout.contentHeight, 10 * 20);
      // Unfolding rebuilds the projection again and the height returns.
      vm.setCollapsedRegions(const <FoldingRegion>[]);
      final ViewLayout restored = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
        lineHeights: manager,
      );
      expect(restored.lineHeightFor(12), 40);
      expect(restored.contentHeight, 19 * 20 + 40);
    });
  });

  group('ViewLayout — custom line heights', () {
    test('lineTop/lineBottom/contentHeight follow the custom heights', () {
      final Document doc = _doc(5);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)..apply(
            <EditorLineHeightDecoration>[_decoration('lines2-3', 2, 3, 2.0)],
            vm,
          );

      final ViewLayout layout = ViewLayout.compute(
        metrics: _paddedMetrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 100,
        lineHeights: manager,
      );

      expect(layout.defaultLineHeight, 20);
      expect(layout.hasCustomLineHeights, isTrue);
      expect(layout.lineHeightFor(1), 20);
      expect(layout.lineHeightFor(2), 40);
      expect(layout.lineHeightFor(3), 40);
      expect(layout.lineHeightFor(4), 20);

      // paddingTop 10.
      expect(layout.lineTop(1), 10);
      expect(layout.lineTop(2), 30);
      expect(layout.lineTop(3), 70);
      expect(layout.lineTop(4), 110);
      expect(layout.lineTop(5), 130);
      expect(layout.lineBottom(3), 110);
      expect(layout.contentHeight, 10 + 20 + 40 + 40 + 20 + 20 + 6);
      expect(layout.maxScrollTop, layout.contentHeight - 100);
    });

    test('content-y hit testing respects custom heights and padding', () {
      final Document doc = _doc(5);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)..apply(
            <EditorLineHeightDecoration>[_decoration('lines2-3', 2, 3, 2.0)],
            vm,
          );
      final ViewLayout layout = ViewLayout.compute(
        metrics: _paddedMetrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 100,
        lineHeights: manager,
      );

      // Row 2 spans [30, 70), row 3 [70, 110), row 4 [110, 130).
      expect(layout.locateContentY(9.9).inPadding, isTrue);
      expect(layout.lineAtContentY(9.9), isNull);

      final ({
        int? viewLine,
        ResolvedViewZone? zone,
        bool inPadding,
        double top,
        double height,
      })
      row2 = layout.locateContentY(69.9);
      expect(row2.viewLine, 2);
      expect(row2.zone, isNull);
      expect(row2.inPadding, isFalse);
      expect(row2.top, 30);
      expect(row2.height, 40);
      expect(layout.lineAtContentY(70), 3);
      expect(layout.lineAtContentY(109.9), 3);
      expect(layout.lineAtContentY(110), 4);
      // Row 5 occupies [130, 150); bottom padding starts at 150.
      expect(layout.lineAtContentY(129.9), 4);
      expect(layout.lineAtContentY(130), 5);
      final ({
        int? viewLine,
        ResolvedViewZone? zone,
        bool inPadding,
        double top,
        double height,
      })
      bottom = layout.locateContentY(150);
      expect(bottom.inPadding, isTrue);
      expect(bottom.top, 150);
      expect(bottom.height, 6);
      expect(layout.lineAtContentY(150), isNull);
    });

    test('visible band, scroll and reveal use custom heights', () {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)
            ..apply(<EditorLineHeightDecoration>[
              _decoration('line2', 2, 2, 4.0), // 80px
            ], vm);
      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 100,
        viewportHeight: 120,
        lineHeights: manager,
      );

      // Tops: l1 0, l2 20, l3 100, l4 120, l5 140, l6 160, l7 180, l8 200,
      // l9 220. Band [100, 220).
      expect(layout.lineTop(2), 20);
      expect(layout.lineTop(3), 100);
      expect(layout.firstVisibleLine, 3);
      expect(layout.lastVisibleLine, 8);
      expect(layout.visibleRowRange, (startLineNumber: 3, endLineNumber: 8));
      expect(layout.viewportData.top, 0);
      expect(layout.viewportData.bottom, 120);

      // Revealing the tall line from the top scrolls it fully into view: bottom
      // 100 - viewport 50 = 50.
      final ViewLayout topLayout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 50,
        lineHeights: manager,
      );
      expect(topLayout.scrollOffsetToRevealLine(2), 50);
      expect(topLayout.scrollOffsetToRevealLine(1), isNull);
      expect(topLayout.scrollOffsetForLineTop(3), 100);
      expect(
        topLayout.scrollOffsetToRevealRange(2, 3),
        20,
        reason: 'range [20, 120) is taller than the viewport: reveal its top',
      );
      expect(
        topLayout.scrollOffsetToRevealRange(3, 4),
        90,
        reason: 'range bottom 140 minus viewport 50',
      );
    });

    test(
      'zone heightInLines uses the default line height, not the custom one',
      () {
        final Document doc = _doc(5);
        addTearDown(doc.dispose);
        final ViewModel vm = _viewModel(doc);
        final LineHeightsManager manager =
            LineHeightsManager(defaultLineHeight: 20)
              ..apply(<EditorLineHeightDecoration>[
                _decoration('line2', 2, 2, 2.0), // 40px
              ], vm);

        final ViewLayout layout = ViewLayout.compute(
          metrics: _metrics,
          viewModel: vm,
          scrollTop: 0,
          viewportHeight: 100,
          lineHeights: manager,
          viewZones: const <ViewZoneSpec>[
            // heightInLines is multiplied by the *default* line height (20), so
            // this zone is 20px even though line 2 is 40px tall.
            ViewZoneSpec(id: 'z', afterModelLine: 2, heightInLines: 1),
          ],
        );

        final ResolvedViewZone zone = layout.resolvedZones.single;
        expect(zone.height, 20);
        expect(zone.top, layout.lineBottom(2));
        expect(layout.lineTop(3), layout.lineBottom(2) + 20);
        expect(layout.contentHeight, 20 + 40 + 20 + 20 + 20 + 20);
      },
    );

    test(
      'no decorations or empty manager keeps the fixed-height fast path',
      () {
        final Document doc = _doc(100);
        addTearDown(doc.dispose);
        final ViewModel vm = _viewModel(doc);
        final LineHeightsManager empty = LineHeightsManager(
          defaultLineHeight: 20,
        );

        final ViewLayout layout = ViewLayout.compute(
          metrics: _metrics,
          viewModel: vm,
          scrollTop: 40,
          viewportHeight: 200,
          lineHeights: empty,
        );
        expect(layout.hasCustomLineHeights, isFalse);
        expect(layout.lineHeightFor(7), 20);
        expect(layout.lineTop(7), 120);
        expect(
          layout.lineTop(7),
          ViewLayout.fixedRowTop(
            paddingTop: 0,
            lineHeight: 20,
            viewLineNumber: 7,
          ),
        );
        expect(layout.contentHeight, 2000);
        expect(layout.visibleRowRange, (startLineNumber: 3, endLineNumber: 12));
        // The manager snapshot is revision 0 and layout reports it.
        expect(layout.lineHeightsRevision, 0);
      },
    );

    test('needsRelayoutComparedTo detects a line height revision change', () {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );

      ViewLayout build() => ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 100,
        lineHeights: manager,
      );

      final ViewLayout before = build();
      manager.apply(<EditorLineHeightDecoration>[
        _decoration('line2', 2, 2, 2.0),
      ], vm);
      final ViewLayout after = build();
      expect(after.needsRelayoutComparedTo(before), isTrue);
      expect(build().needsRelayoutComparedTo(after), isFalse);
    });

    test('many custom lines stay fast to query', () {
      final Document doc = _doc(20000);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final LineHeightsManager manager = LineHeightsManager(
        defaultLineHeight: 20,
      );
      manager.apply(<EditorLineHeightDecoration>[
        _decoration('all', 1, 20000, 1.5),
      ], vm);
      expect(manager.hasCustomHeights, isTrue);

      final Stopwatch stopwatch = Stopwatch()..start();
      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 600,
        lineHeights: manager,
      );
      for (int i = 0; i < 2000; i++) {
        expect(layout.lineHeightFor(10000), 30);
        layout.lineTop(10000);
        layout.locateContentY(i * 30.0);
      }
      stopwatch.stop();
      expect(layout.contentHeight, 20000 * 30);
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(2000),
        reason: 'queries are O(log n) in the custom-line table, not O(lines)',
      );
    });
  });
}
