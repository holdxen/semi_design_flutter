// View zones (WP3 P3) — behaviour tests.
//
// Covers the model/layout core required by WP3-C:
//   * ViewZoneSpec: anchor/height/ordinal rules, before/after convenience
//     constructors, equality vs geometry;
//   * ViewZoneController: lifecycle (construct/set/addOrUpdate/remove/clear) with
//     revision + notification semantics;
//   * ViewLayout.forRowCount: zone ordering, top/contentHeight, zone hit
//     testing, scroll/reveal, minWidth and zero-height zones;
//   * ViewLayout.compute: folding/hidden-area rules (`showInHiddenAreas`,
//     zone-before visibility), wrapped `afterColumn` with affinity, before/after
//     anchors, folded content height and `zonesInViewport`;
//   * relayout detection for zone changes and zone viewport entry;
//   * the empty-zone O(1) fast path and unchanged fixed-height behaviour.
//
// Upstream semantics referenced inline: `viewZones.ts` `_computeWhitespaceProps`
// / `_getZoneOrdinal`, `linesLayout.ts` offset/whitespace queries.
import 'package:flutter/widgets.dart' show SizedBox;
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

ViewModel _viewModel(Document doc) {
  final TextModel model = TextModel.wrap(doc);
  final ViewModel viewModel = ViewModel(model);
  addTearDown(() {
    viewModel.dispose();
    model.dispose();
  });
  return viewModel;
}

ViewLayout _rowLayout(
  int viewLineCount, {
  double scrollTop = 0,
  double viewportHeight = 200,
  List<ViewZoneSpec> zones = const <ViewZoneSpec>[],
  ViewZoneController? controller,
  LineHeightsManager? lineHeights,
  EditorLineMetrics metrics = _metrics,
}) => ViewLayout.forRowCount(
  metrics: metrics,
  viewLineCount: viewLineCount,
  scrollTop: scrollTop,
  viewportHeight: viewportHeight,
  viewZones: zones,
  viewZoneController: controller,
  lineHeights: lineHeights,
);

ViewLayout _computedLayout(
  ViewModel vm, {
  double scrollTop = 0,
  double viewportHeight = 200,
  List<ViewZoneSpec> zones = const <ViewZoneSpec>[],
  ViewZoneController? controller,
  LineHeightsManager? lineHeights,
  EditorLineMetrics metrics = _metrics,
}) => ViewLayout.compute(
  metrics: metrics,
  viewModel: vm,
  scrollTop: scrollTop,
  viewportHeight: viewportHeight,
  viewZones: zones,
  viewZoneController: controller,
  lineHeights: lineHeights,
);

void main() {
  group('ViewZoneSpec — anchors, heights, ordinals', () {
    test(
      'effectiveOrdinal mirrors upstream ordinal ?? afterColumn ?? 10000',
      () {
        const ViewZoneSpec plain = ViewZoneSpec(id: 'plain', afterModelLine: 3);
        const ViewZoneSpec withColumn = ViewZoneSpec(
          id: 'col',
          afterModelLine: 3,
          afterColumn: 7,
        );
        const ViewZoneSpec withOrdinal = ViewZoneSpec(
          id: 'ord',
          afterModelLine: 3,
          afterColumn: 7,
          ordinal: 42,
        );
        expect(plain.effectiveOrdinal, 10000);
        expect(withColumn.effectiveOrdinal, 7);
        expect(withOrdinal.effectiveOrdinal, 42);
      },
    );

    test('beforeLine/afterLine convenience constructors', () {
      final ViewZoneSpec before = ViewZoneSpec.beforeLine(
        3,
        id: 'lens',
        heightInPx: 22,
        kind: ViewZoneKind.codeLens,
        hitPolicy: ViewZoneHitPolicy.capture,
      );
      expect(before.afterModelLine, 2);
      expect(before.afterColumn, isNull);
      expect(before.ordinal, ViewZoneSpec.beforeLineOrdinal);
      expect(before.effectiveOrdinal, ViewZoneSpec.beforeLineOrdinal);
      expect(before.kind, ViewZoneKind.codeLens);
      expect(before.hitPolicy, ViewZoneHitPolicy.capture);

      final ViewZoneSpec firstLine = ViewZoneSpec.beforeLine(
        1,
        id: 'header',
        heightInLines: 2,
      );
      expect(firstLine.afterModelLine, 0, reason: 'before the first line');
      expect(firstLine.afterColumn, isNull);

      final ViewZoneSpec after = ViewZoneSpec.afterLine(
        3,
        id: 'spacer',
        heightInPx: 10,
        showInHiddenAreas: true,
      );
      expect(after.afterModelLine, 3);
      expect(after.afterColumn, isNull);
      expect(after.ordinal, isNull);
      expect(after.effectiveOrdinal, 10000);
      expect(after.showInHiddenAreas, isTrue);

      final ViewZoneSpec zero = ViewZoneSpec.afterLine(-4, id: 'clamped');
      expect(zero.afterModelLine, 0);
    });

    test(
      'heightFor: px wins, then lines x default, then default; truncated',
      () {
        const ViewZoneSpec px = ViewZoneSpec(
          id: 'px',
          afterModelLine: 1,
          heightInPx: 22.9,
          heightInLines: 3,
        );
        const ViewZoneSpec lines = ViewZoneSpec(
          id: 'lines',
          afterModelLine: 1,
          heightInLines: 2,
        );
        const ViewZoneSpec fallback = ViewZoneSpec(
          id: 'fallback',
          afterModelLine: 1,
        );
        const ViewZoneSpec zero = ViewZoneSpec(
          id: 'zero',
          afterModelLine: 1,
          heightInPx: 0,
        );
        const ViewZoneSpec tiny = ViewZoneSpec(
          id: 'tiny',
          afterModelLine: 1,
          heightInPx: 0.5,
        );
        expect(px.heightFor(20), 22);
        expect(lines.heightFor(20), 40);
        expect(fallback.heightFor(20), 20);
        expect(zero.heightFor(20), 0);
        expect(tiny.heightFor(20), 0);
      },
    );

    test('copyWith, geometry equality and builder identity', () {
      const ViewZoneSpec base = ViewZoneSpec(
        id: 'z',
        afterModelLine: 4,
        heightInPx: 10,
      );
      final ViewZoneSpec taller = base.copyWith(heightInPx: 20);
      expect(base.sameGeometry(taller), isFalse);
      expect(taller.id, 'z');
      expect(taller.heightInPx, 20);

      const ViewZoneSpec same = ViewZoneSpec(
        id: 'z',
        afterModelLine: 4,
        heightInPx: 10,
      );
      expect(base, same);
      expect(base.hashCode, same.hashCode);
      expect(base.sameGeometry(same), isTrue);

      // A builder does not change geometry, but does change widget identity.
      final ViewZoneSpec builtA = base.copyWith(
        builder: (_) => const SizedBox(),
      );
      final ViewZoneSpec builtB = base.copyWith(
        builder: (_) => const SizedBox(),
      );
      expect(builtA.sameGeometry(base), isTrue);
      expect(builtA == base, isFalse);
      expect(builtA == builtB, isFalse);
      expect(builtA == builtA, isTrue);
      // A builder-only change still triggers a controller revision bump, so the
      // widget layer rebuilds, while layout compares geometry separately.
      expect(builtA.sameGeometry(builtB), isTrue);
    });

    test('assertions reject invalid specs', () {
      expect(
        () => ViewZoneSpec(id: '', afterModelLine: 1),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewZoneSpec(id: 'z', afterModelLine: -1),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewZoneSpec(id: 'z', afterModelLine: 1, afterColumn: 0),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewZoneSpec(id: 'z', afterModelLine: 1, heightInPx: -1),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewZoneSpec(id: 'z', afterModelLine: 1, heightInLines: -1),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('ViewZoneController — lifecycle', () {
    test('construct, setZones, addOrUpdate, remove, clear and revisions', () {
      final ViewZoneController controller = ViewZoneController();
      addTearDown(controller.dispose);
      int notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.isEmpty, isTrue);
      expect(controller.length, 0);
      expect(controller.revision, 0);
      expect(controller.zones, isEmpty);

      const ViewZoneSpec a = ViewZoneSpec(
        id: 'a',
        afterModelLine: 1,
        heightInPx: 10,
      );
      const ViewZoneSpec b = ViewZoneSpec(
        id: 'b',
        afterModelLine: 2,
        heightInPx: 20,
      );
      controller.addOrUpdate(a);
      expect(controller.revision, 1);
      expect(controller.length, 1);
      expect(notifications, 1);
      expect(controller.zoneById('a'), a);
      expect(controller.zoneById('missing'), isNull);

      // Equal spec -> no notification, no revision bump.
      controller.addOrUpdate(a);
      expect(controller.revision, 1);
      expect(notifications, 1);

      controller.addOrUpdate(b);
      expect(controller.revision, 2);
      expect(controller.zones.map((ViewZoneSpec z) => z.id), <String>[
        'a',
        'b',
      ]);

      // Updating in place keeps the order.
      final ViewZoneSpec aTaller = a.copyWith(heightInPx: 15);
      controller.addOrUpdate(aTaller);
      expect(controller.revision, 3);
      expect(controller.zones.map((ViewZoneSpec z) => z.id), <String>[
        'a',
        'b',
      ]);
      expect(controller.zoneById('a')!.heightInPx, 15);
      expect(notifications, 3);

      // setZones with the same content is a no-op.
      controller.setZones(<ViewZoneSpec>[aTaller, b]);
      expect(controller.revision, 3);
      expect(notifications, 3);

      controller.setZones(<ViewZoneSpec>[b]);
      expect(controller.revision, 4);
      expect(controller.length, 1);
      expect(notifications, 4);

      expect(controller.remove('missing'), isFalse);
      expect(controller.revision, 4);
      expect(notifications, 4);

      expect(controller.remove('b'), isTrue);
      expect(controller.isEmpty, isTrue);
      expect(controller.revision, 5);
      expect(notifications, 5);

      controller.clear();
      expect(controller.revision, 5, reason: 'clearing empty is a no-op');
      expect(notifications, 5);

      controller.setZones(<ViewZoneSpec>[a, b]);
      expect(controller.revision, 6);
      controller.clear();
      expect(controller.revision, 7);
      expect(controller.isEmpty, isTrue);
      expect(notifications, 7);
    });

    test('constructor with zones starts at revision 1', () {
      const ViewZoneSpec a = ViewZoneSpec(
        id: 'a',
        afterModelLine: 1,
        heightInPx: 10,
      );
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[a],
      );
      addTearDown(controller.dispose);
      expect(controller.revision, 1);
      expect(controller.length, 1);
      expect(controller.zones.single, a);
    });

    test('rejects duplicate and empty ids; zones are unmodifiable', () {
      final ViewZoneController controller = ViewZoneController();
      addTearDown(controller.dispose);
      const ViewZoneSpec a = ViewZoneSpec(
        id: 'a',
        afterModelLine: 1,
        heightInPx: 10,
      );
      expect(
        () => controller.setZones(<ViewZoneSpec>[a, a]),
        throwsA(isA<ArgumentError>()),
      );
      expect(controller.isEmpty, isTrue);
      // An empty id is rejected by ViewZoneSpec's own assertion in debug builds
      // (and by the controller when assertions are stripped).
      expect(
        () => ViewZoneSpec(id: '', afterModelLine: 1),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewZoneController(zones: <ViewZoneSpec>[a, a]),
        throwsA(isA<ArgumentError>()),
      );

      controller.setZones(<ViewZoneSpec>[a]);
      expect(() => controller.zones.add(a), throwsUnsupportedError);
      expect(controller.length, 1);
    });
  });

  group('ViewLayout.forRowCount — zones with identity projection', () {
    test('zone before the first line and zone after a line', () {
      final ViewLayout layout = _rowLayout(
        5,
        zones: <ViewZoneSpec>[
          ViewZoneSpec.beforeLine(1, id: 'top', heightInPx: 30),
          const ViewZoneSpec(id: 'after2', afterModelLine: 2, heightInPx: 40),
        ],
      );

      // top [0,30); rows 1..2 [30,70); after2 [70,110); rows 3..5 [110,170).
      expect(layout.lineTop(1), 30);
      expect(layout.lineBottom(1), 50);
      expect(layout.lineTop(2), 50);
      expect(layout.lineBottom(2), 70);
      expect(layout.lineTop(3), 110);
      expect(layout.lineBottom(3), 130);
      expect(layout.lineTop(5), 150);
      expect(layout.lineBottom(5), 170);
      expect(layout.contentHeight, 170);
      expect(layout.maxScrollTop, 0, reason: 'content shorter than viewport');

      expect(
        layout.lineTopExcludingAdjacentZone(1),
        0,
        reason: 'excludes the zone anchored after line 0',
      );
      expect(layout.lineTopExcludingAdjacentZone(3), 70);
      expect(layout.lineTopExcludingAdjacentZone(2), 50);
      expect(layout.lineBottomIncludingAdjacentZone(2), 110);
      expect(layout.lineBottomIncludingAdjacentZone(5), 170);

      expect(layout.resolvedZones.map((ResolvedViewZone z) => z.id), <String>[
        'top',
        'after2',
      ]);
      expect(layout.resolvedZones[0].top, 0);
      expect(layout.resolvedZones[1].top, 70);
      expect(layout.hasVisibleZones, isTrue);
    });

    test('locateContentY and lineAtContentY distinguish zones from lines', () {
      final ViewLayout layout = _rowLayout(
        5,
        viewportHeight: 100,
        zones: <ViewZoneSpec>[
          ViewZoneSpec.beforeLine(1, id: 'top', heightInPx: 30),
          const ViewZoneSpec(id: 'after2', afterModelLine: 2, heightInPx: 40),
        ],
      );

      final ({
        int? viewLine,
        ResolvedViewZone? zone,
        bool inPadding,
        double top,
        double height,
      })
      topHit = layout.locateContentY(10);
      expect(topHit.viewLine, isNull);
      expect(topHit.zone!.id, 'top');
      expect(topHit.inPadding, isFalse);
      expect(topHit.top, 0);
      expect(topHit.height, 30);
      expect(
        layout.lineAtContentY(10),
        1,
        reason: 'nearest line for a zone before line 1',
      );
      expect(layout.lineNumberAtContentY(10), 1);

      final ({
        int? viewLine,
        ResolvedViewZone? zone,
        bool inPadding,
        double top,
        double height,
      })
      zoneHit = layout.locateContentY(70);
      expect(zoneHit.zone!.id, 'after2');
      expect(zoneHit.viewLine, isNull);
      expect(zoneHit.top, 70);
      expect(zoneHit.height, 40);
      expect(layout.lineAtContentY(70), 2);
      expect(layout.lineAtContentY(109.9), 2);
      expect(layout.lineNumberAtContentY(109.9), 2);

      // Line bands around the zones.
      expect(layout.locateContentY(30).viewLine, 1);
      expect(layout.locateContentY(30).zone, isNull);
      expect(layout.locateContentY(49.9).viewLine, 1);
      expect(layout.locateContentY(50).viewLine, 2);
      expect(layout.locateContentY(69.9).viewLine, 2);
      expect(layout.locateContentY(110).viewLine, 3);
      expect(layout.locateContentY(130).viewLine, 4);
      expect(layout.locateContentY(170).inPadding, isTrue);
      expect(layout.lineAtContentY(170), isNull);
      expect(layout.locateContentY(169.9).viewLine, 5);
    });

    test(
      'multiple zones at one anchor order by ordinal, then declaration order',
      () {
        final ViewLayout layout = _rowLayout(
          20,
          zones: const <ViewZoneSpec>[
            ViewZoneSpec(
              id: 'A',
              afterModelLine: 2,
              ordinal: 5,
              heightInPx: 10,
            ),
            ViewZoneSpec(
              id: 'B',
              afterModelLine: 2,
              ordinal: 1,
              heightInPx: 15,
            ),
            ViewZoneSpec(
              id: 'C',
              afterModelLine: 2,
              ordinal: 5,
              heightInPx: 20,
            ),
          ],
        );

        expect(layout.resolvedZones.map((ResolvedViewZone z) => z.id), <String>[
          'B',
          'A',
          'C',
        ]);
        final List<ResolvedViewZone> zones = layout.resolvedZones;
        // Row 2 ends at 40; B [40,55), A [55,65), C [65,85).
        expect(zones[0].top, 40);
        expect(zones[1].top, 55);
        expect(zones[2].top, 65);
        expect(layout.lineTop(3), 85);
        expect(layout.contentHeight, 20 * 20 + 15 + 10 + 20);

        expect(layout.locateContentY(40).zone!.id, 'B');
        expect(layout.locateContentY(54.9).zone!.id, 'B');
        expect(layout.locateContentY(55).zone!.id, 'A');
        expect(layout.locateContentY(65).zone!.id, 'C');
        expect(layout.locateContentY(84.9).zone!.id, 'C');
        expect(layout.locateContentY(85).viewLine, 3);
      },
    );

    test('ordinal defaults to afterColumn and beforeLine sorts last', () {
      final ViewLayout layout = _rowLayout(
        20,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'default', afterModelLine: 2, heightInPx: 10),
          ViewZoneSpec(
            id: 'ord5',
            afterModelLine: 2,
            ordinal: 5,
            heightInPx: 10,
          ),
          ViewZoneSpec(
            id: 'col3',
            afterModelLine: 2,
            afterColumn: 3,
            heightInPx: 10,
          ),
        ],
      );
      expect(layout.resolvedZones.map((ResolvedViewZone z) => z.id), <String>[
        'col3',
        'ord5',
        'default',
      ]);

      final ViewLayout withBefore = _rowLayout(
        20,
        zones: <ViewZoneSpec>[
          ViewZoneSpec.beforeLine(3, id: 'lens', heightInPx: 10),
          const ViewZoneSpec(id: 'spacer', afterModelLine: 2, heightInPx: 10),
        ],
      );
      // Both anchor after line 2 (beforeLine(3) -> afterModelLine 2); the lens
      // uses the large "as close to line 3 as possible" ordinal.
      expect(
        withBefore.resolvedZones.map((ResolvedViewZone z) => z.id),
        <String>['spacer', 'lens'],
      );
      expect(withBefore.resolvedZones[0].top, 40);
      expect(withBefore.resolvedZones[1].top, 50);
      expect(withBefore.lineTop(3), 60);
    });

    test('height precedence, zero-height zones and minWidth', () {
      final ViewLayout layout = _rowLayout(
        5,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'px',
            afterModelLine: 0,
            heightInPx: 22.9,
            minWidthInPx: 120,
          ),
          ViewZoneSpec(id: 'lines', afterModelLine: 1, heightInLines: 2),
          ViewZoneSpec(
            id: 'both',
            afterModelLine: 2,
            heightInPx: 15,
            heightInLines: 3,
            minWidthInPx: 300,
          ),
          ViewZoneSpec(id: 'fallback', afterModelLine: 3),
          ViewZoneSpec(
            id: 'zero',
            afterModelLine: 4,
            heightInPx: 0,
            minWidthInPx: 50,
          ),
        ],
      );

      // px 22; lines 40; both 15; fallback 20; zero 0.
      expect(
        layout.resolvedZones.map((ResolvedViewZone z) => z.height),
        <double>[22, 40, 15, 20, 0],
      );
      expect(layout.resolvedZones[4].isVisible, isFalse);
      expect(layout.resolvedZones[4].inHiddenArea, isFalse);

      // Rows: 0..22 (line 1), 22..42, zone 42..82, line 2 82..102,
      // zone 102..117, line 3 117..137, zone 137..157, line 4 157..177,
      // line 5 177..197.
      expect(layout.lineTop(1), 22);
      expect(layout.lineTop(2), 82);
      expect(layout.lineTop(3), 117);
      expect(layout.lineTop(4), 157);
      expect(layout.lineTop(5), 177);
      expect(layout.contentHeight, 197);

      expect(layout.minZoneWidth, 300);
      expect(layout.hasVisibleZones, isTrue);

      // The zero-height zone is not rendered/hit and does not shift anything.
      expect(layout.zonesInViewport.map((ResolvedViewZone z) => z.id), <String>[
        'px',
        'lines',
        'both',
        'fallback',
      ]);
      expect(layout.locateContentY(197).inPadding, isTrue);
    });

    test('a zero-height zone alone does not leave the fast path behaviour', () {
      final ViewLayout layout = _rowLayout(
        10,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'hidden', afterModelLine: 5, heightInPx: 0),
        ],
      );
      expect(layout.lineTop(6), 100);
      expect(layout.contentHeight, 200);
      expect(layout.visibleRowRange, (startLineNumber: 1, endLineNumber: 10));
      expect(layout.locateContentY(100).viewLine, 6);
      expect(layout.locateContentY(100).zone, isNull);
      expect(layout.zonesInViewport, isEmpty);
      expect(layout.resolvedZones.length, 1);
      expect(layout.resolvedZones.single.afterViewLine, 5);
    });

    test(
      'contentHeightFor accounts for zones anchored at or before the line',
      () {
        final ViewLayout layout = _rowLayout(
          5,
          zones: <ViewZoneSpec>[
            ViewZoneSpec.beforeLine(1, id: 'top', heightInPx: 30),
            const ViewZoneSpec(id: 'tail', afterModelLine: 5, heightInPx: 40),
          ],
        );
        expect(layout.contentHeight, 5 * 20 + 30 + 40);
        expect(layout.contentHeightFor(5), layout.contentHeight);
        expect(
          layout.contentHeightFor(3),
          3 * 20 + 30,
          reason: 'tail is anchored after line 5, so not included at 3 lines',
        );
      },
    );
  });

  group('ViewLayout — zone scroll, viewport and reveal', () {
    ViewLayout layout({double scrollTop = 0, double viewportHeight = 200}) =>
        _rowLayout(
          50,
          scrollTop: scrollTop,
          viewportHeight: viewportHeight,
          zones: const <ViewZoneSpec>[
            ViewZoneSpec(id: 'after10', afterModelLine: 10, heightInPx: 40),
          ],
        );

    test(
      'visible band pulls the first line below the zone and stops before it',
      () {
        // Rows 1..10 at 0..200, zone [200,240), rows 11..50 from 240.
        final ViewLayout atTop = layout();
        expect(atTop.contentHeight, 50 * 20 + 40);
        expect(atTop.firstVisibleLine, 1);
        expect(atTop.lastVisibleLine, 10);
        expect(
          atTop.zonesInViewport,
          isEmpty,
          reason: 'zone starts at viewport bottom',
        );

        final ViewLayout mid = layout(scrollTop: 50);
        expect(mid.firstVisibleLine, 3);
        expect(mid.lastVisibleLine, 11);
        expect(
          mid.viewportData.top,
          -10,
          reason: 'line 3 top 40 minus scroll 50',
        );
        expect(mid.viewportData.bottom, 210);
        expect(mid.zonesInViewport.map((ResolvedViewZone z) => z.id), <String>[
          'after10',
        ]);
        expect(mid.viewportData.zonesInViewport.single.top, 200);

        final ViewLayout inZone = layout(scrollTop: 200);
        expect(inZone.firstVisibleLine, 11);
        expect(inZone.lastVisibleLine, 18);
        expect(inZone.viewportData.top, 40);
        expect(inZone.viewportData.bottom, 200);
        expect(inZone.zonesInViewport.single.id, 'after10');

        final ViewLayout lower = layout(scrollTop: 220, viewportHeight: 100);
        expect(lower.firstVisibleLine, 11);
        expect(lower.lastVisibleLine, 14);
        expect(lower.viewportData.top, 20);
        expect(lower.viewportData.bottom, 100);
        expect(lower.zonesInViewport.single.id, 'after10');
      },
    );

    test('reveal offsets include zones above and between lines', () {
      final ViewLayout atTop = layout();
      // Line 11 top is 240, bottom 260; viewport 200 -> scroll to 60.
      expect(atTop.scrollOffsetToRevealLine(11), 60);
      // Line 10 bottom is 200: exactly at the viewport bottom, already visible.
      expect(atTop.scrollOffsetToRevealLine(10), isNull);
      expect(atTop.scrollOffsetToRevealLine(12), 80);
      expect(atTop.scrollOffsetForLineTop(11), 240);
      expect(atTop.scrollOffsetToRevealRange(10, 11), 60);
      expect(atTop.scrollOffsetToRevealRange(10, 10), isNull);
      expect(atTop.scrollOffsetToRevealRange(11, 12), 80);

      final ViewLayout scrolled = layout(scrollTop: 100);
      // Line 11 [240, 260) is inside [100, 300): no scroll.
      expect(scrolled.scrollOffsetToRevealLine(11), isNull);
      // Line 20 is below: top 240 + 9*20 = 420, bottom 440 -> 240.
      expect(scrolled.scrollOffsetToRevealLine(20), 240);
      // Reveal upward to line 3: top 40.
      expect(scrolled.scrollOffsetToRevealLine(3), 40);
    });

    test(
      'zones below the last line count in contentHeight and hit testing',
      () {
        final ViewLayout tail = _rowLayout(
          5,
          viewportHeight: 120,
          zones: const <ViewZoneSpec>[
            ViewZoneSpec(id: 'tail', afterModelLine: 5, heightInPx: 40),
          ],
        );
        expect(tail.contentHeight, 140);
        expect(tail.maxScrollTop, 20);
        expect(tail.lineTop(5), 80);
        expect(tail.lineBottom(5), 100);
        expect(tail.locateContentY(100).zone!.id, 'tail');
        expect(tail.locateContentY(139.9).zone!.id, 'tail');
        expect(tail.lineAtContentY(110), 5);
        expect(tail.locateContentY(140).inPadding, isTrue);
        expect(tail.lineAtContentY(140), isNull);
        expect(tail.zonesInViewport.single.id, 'tail');
      },
    );

    test('padding composes with zones', () {
      final ViewLayout padded = _rowLayout(
        5,
        metrics: _paddedMetrics,
        viewportHeight: 100,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'after1', afterModelLine: 1, heightInPx: 10),
        ],
      );
      // paddingTop 10; line1 [10,30); zone [30,40); line2 [40,60)...
      expect(padded.lineTop(1), 10);
      expect(padded.lineBottom(1), 30);
      expect(padded.lineTop(2), 40);
      expect(padded.contentHeight, 10 + 5 * 20 + 10 + 6);
      expect(padded.locateContentY(35).zone!.id, 'after1');
      expect(padded.lineAtContentY(35), 1);
      expect(padded.locateContentY(9.9).inPadding, isTrue);
      expect(padded.lineAtContentY(9.9), isNull);
    });
  });

  group('ViewLayout.compute — folding, hidden areas and wrapping', () {
    ViewModel foldedViewModel() {
      final Document doc = _doc(50);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      // View lines: 1..9, 10 (fold head for model 10..40), 11..20 (m41..m50).
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 10, endLine: 40),
      ]);
      expect(vm.viewLineCount, 20);
      return vm;
    }

    test('zone inside a hidden area is suppressed unless showInHiddenAreas', () {
      final ViewModel vm = foldedViewModel();

      // Anchor: model line 20 (hidden). The following model position (21,1) is
      // also hidden, so the zone is hidden; it maps to the fold head's last row.
      final ViewLayout hidden = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'hidden', afterModelLine: 20, heightInPx: 30),
        ],
      );
      final ResolvedViewZone hz = hidden.resolvedZones.single;
      expect(hz.afterViewLine, 10);
      expect(hz.top, 200);
      expect(hz.height, 0);
      expect(hz.inHiddenArea, isTrue);
      expect(hidden.contentHeight, 400);
      expect(hidden.hasVisibleZones, isFalse);
      expect(hidden.zonesInViewport, isEmpty);
      expect(hidden.lineTop(11), 200);
      expect(hidden.locateContentY(205).viewLine, 11);

      final ViewLayout shown = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'hidden',
            afterModelLine: 20,
            heightInPx: 30,
            showInHiddenAreas: true,
          ),
        ],
      );
      final ResolvedViewZone sz = shown.resolvedZones.single;
      expect(sz.afterViewLine, 10);
      expect(sz.top, 200);
      expect(sz.height, 30);
      expect(sz.inHiddenArea, isFalse);
      expect(shown.contentHeight, 430);
      expect(shown.lineTop(11), 230);
      expect(shown.locateContentY(200).zone!.id, 'hidden');
      expect(shown.lineAtContentY(200), 10, reason: 'nearest line = anchor');
      expect(
        shown.zonesInViewport,
        isEmpty,
        reason: 'viewport [0,200) ends at zone',
      );

      final ViewLayout scrolled = _computedLayout(
        vm,
        scrollTop: 200,
        viewportHeight: 100,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'hidden',
            afterModelLine: 20,
            heightInPx: 30,
            showInHiddenAreas: true,
          ),
        ],
      );
      expect(scrolled.zonesInViewport.single.id, 'hidden');
      expect(scrolled.firstVisibleLine, 11);
    });

    test('zone after the last hidden line is visible (following position visible)', () {
      final ViewModel vm = foldedViewModel();
      // Anchor model 40 (last hidden line, before visible model 41). Upstream
      // checks the position immediately after the zone: (41, 1) is visible, so
      // the zone shows even without showInHiddenAreas, attached after the fold
      // head's last row.
      final ViewLayout layout = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'end-of-hidden', afterModelLine: 40, heightInPx: 30),
        ],
      );
      final ResolvedViewZone zone = layout.resolvedZones.single;
      expect(zone.inHiddenArea, isFalse);
      expect(zone.afterViewLine, 10);
      expect(zone.top, 200);
      expect(zone.height, 30);
      expect(layout.lineTop(11), 230);
      expect(layout.contentHeight, 430);
    });

    test('zone anchored after the fold head is hidden by the body', () {
      final ViewModel vm = foldedViewModel();
      // Anchor model 10 (fold head), end of line. The position right after it is
      // model 11, which is hidden -> suppressed by default.
      final ViewLayout hidden = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'after-head', afterModelLine: 10, heightInPx: 30),
        ],
      );
      expect(hidden.resolvedZones.single.inHiddenArea, isTrue);
      expect(hidden.resolvedZones.single.height, 0);
      expect(hidden.contentHeight, 400);

      final ViewLayout shown = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'after-head',
            afterModelLine: 10,
            heightInPx: 30,
            showInHiddenAreas: true,
          ),
        ],
      );
      expect(shown.resolvedZones.single.afterViewLine, 10);
      expect(shown.resolvedZones.single.top, 200);
      expect(shown.resolvedZones.single.height, 30);
      expect(shown.contentHeight, 430);
    });

    test('zone before the fold inserts above the fold head', () {
      final ViewModel vm = foldedViewModel();
      final ViewLayout layout = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'before-fold', afterModelLine: 9, heightInPx: 30),
        ],
      );
      final ResolvedViewZone zone = layout.resolvedZones.single;
      expect(zone.inHiddenArea, isFalse);
      expect(zone.afterViewLine, 9);
      expect(zone.top, 180);
      expect(layout.lineTop(10), 210);
      expect(layout.lineTop(11), 230);
      expect(layout.contentHeight, 430);
    });

    test('beforeLine afterLine: lens on hidden lines follows upstream rules', () {
      final ViewModel vm = foldedViewModel();
      final ViewLayout layout = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          // CodeLens on model line 10 (fold head): anchored after model line 9,
          // following position is line 10 -> visible.
          ViewZoneSpec(
            id: 'lens-10',
            afterModelLine: 9,
            heightInPx: 22,
            ordinal: ViewZoneSpec.beforeLineOrdinal,
          ),
          // CodeLens on hidden model line 11: anchored after fold head 10;
          // following position is hidden -> suppressed.
          ViewZoneSpec(
            id: 'lens-11',
            afterModelLine: 10,
            heightInPx: 22,
            ordinal: ViewZoneSpec.beforeLineOrdinal,
          ),
          // CodeLens on model line 41: anchored after hidden model line 40;
          // following position is visible -> shown after the fold head.
          ViewZoneSpec(
            id: 'lens-41',
            afterModelLine: 40,
            heightInPx: 22,
            ordinal: ViewZoneSpec.beforeLineOrdinal,
          ),
        ],
      );
      expect(layout.resolvedZones.map((ResolvedViewZone z) => z.id), <String>[
        'lens-10',
        'lens-11',
        'lens-41',
      ]);
      final Map<String, ResolvedViewZone> byId = <String, ResolvedViewZone>{
        for (final ResolvedViewZone z in layout.resolvedZones) z.id: z,
      };
      expect(byId['lens-10']!.afterViewLine, 9);
      expect(byId['lens-10']!.height, 22);
      expect(byId['lens-10']!.top, 180);
      expect(byId['lens-11']!.afterViewLine, 10);
      expect(byId['lens-11']!.height, 0);
      expect(byId['lens-11']!.inHiddenArea, isTrue);
      expect(byId['lens-41']!.afterViewLine, 10);
      expect(byId['lens-41']!.height, 22);
      expect(byId['lens-41']!.inHiddenArea, isFalse);

      // lens-10 [180,202); line 10 starts at 202; lens-41 [222,244).
      expect(layout.lineTop(10), 202);
      expect(byId['lens-41']!.top, 222);
      expect(layout.lineTop(11), 244);
      expect(layout.contentHeight, 400 + 22 + 22);
    });

    test(
      'beforeLine(41) convenience constructor matches the upstream anchor',
      () {
        final ViewModel vm = foldedViewModel();
        final ViewLayout layout = _computedLayout(
          vm,
          zones: <ViewZoneSpec>[
            ViewZoneSpec.beforeLine(41, id: 'lens', heightInPx: 22),
          ],
        );
        final ResolvedViewZone zone = layout.resolvedZones.single;
        expect(zone.spec.afterModelLine, 40);
        expect(zone.afterViewLine, 10);
        expect(zone.top, 200);
        expect(zone.height, 22);
        expect(layout.lineTop(11), 222);
      },
    );

    test(
      'mixed policy at one hidden anchor: spacer shows, lens is suppressed',
      () {
        final ViewModel vm = foldedViewModel();
        final ViewLayout layout = _computedLayout(
          vm,
          zones: const <ViewZoneSpec>[
            ViewZoneSpec(
              id: 'lens',
              afterModelLine: 20,
              heightInPx: 22,
              kind: ViewZoneKind.codeLens,
              hitPolicy: ViewZoneHitPolicy.capture,
            ),
            ViewZoneSpec(
              id: 'spacer',
              afterModelLine: 20,
              heightInPx: 50,
              kind: ViewZoneKind.diffSpacer,
              hitPolicy: ViewZoneHitPolicy.capture,
              showInHiddenAreas: true,
            ),
          ],
        );
        final Map<String, ResolvedViewZone> byId = <String, ResolvedViewZone>{
          for (final ResolvedViewZone z in layout.resolvedZones) z.id: z,
        };
        expect(byId['lens']!.height, 0);
        expect(byId['lens']!.inHiddenArea, isTrue);
        expect(byId['spacer']!.height, 50);
        expect(byId['spacer']!.top, 200);
        expect(layout.contentHeight, 450);
        expect(layout.lineTop(11), 250);
      },
    );

    test('zone after the last model line (and beyond the count) clamps', () {
      final ViewModel vm = foldedViewModel();
      final ViewLayout last = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'tail', afterModelLine: 50, heightInPx: 30),
        ],
      );
      expect(last.resolvedZones.single.afterViewLine, 20);
      expect(last.resolvedZones.single.top, 400);
      expect(last.contentHeight, 430);

      final ViewLayout beyond = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'beyond', afterModelLine: 9999, heightInPx: 30),
        ],
      );
      expect(beyond.resolvedZones.single.afterViewLine, 20);
      expect(beyond.resolvedZones.single.top, 400);
      expect(beyond.contentHeight, 430);
    });

    test('wrapped afterColumn picks the row by affinity', () {
      final Document doc = Document.create('abcdefghij\nxy');
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      vm.setWrapColumn(5);
      // Rows: 1 = "abcde" (m1), 2 = "fghij" (m1), 3 = "xy" (m2).
      expect(vm.viewLineCount, 3);
      expect(vm.getLine(1).endColumn, 5);
      expect(vm.getLine(2).startColumn, 6);

      ViewLayout build(ViewZoneSpec zone) =>
          _computedLayout(vm, zones: <ViewZoneSpec>[zone]);

      // End of model line 1 -> last wrapped row (row 2).
      final ResolvedViewZone endOfLine = build(
        const ViewZoneSpec(id: 'end', afterModelLine: 1, heightInPx: 30),
      ).resolvedZones.single;
      expect(endOfLine.afterViewLine, 2);
      expect(endOfLine.top, 40);
      expect(endOfLine.inHiddenArea, isFalse);

      // Column 3 is inside row 1.
      final ResolvedViewZone row1 = build(
        const ViewZoneSpec(
          id: 'row1',
          afterModelLine: 1,
          afterColumn: 3,
          heightInPx: 30,
        ),
      ).resolvedZones.single;
      expect(row1.afterViewLine, 1);
      expect(row1.top, 20);
      expect(row1.inHiddenArea, isFalse);

      // Column 6 is the wrap boundary: left -> row 1, right -> row 2.
      final ResolvedViewZone leftBoundary = build(
        const ViewZoneSpec(
          id: 'left',
          afterModelLine: 1,
          afterColumn: 6,
          heightInPx: 30,
        ),
      ).resolvedZones.single;
      expect(leftBoundary.afterViewLine, 1);
      expect(leftBoundary.top, 20);

      final ResolvedViewZone rightBoundary = build(
        const ViewZoneSpec(
          id: 'right',
          afterModelLine: 1,
          afterColumn: 6,
          affinity: PositionAffinity.right,
          heightInPx: 30,
        ),
      ).resolvedZones.single;
      expect(rightBoundary.afterViewLine, 2);
      expect(rightBoundary.top, 40);
      expect(
        build(
          const ViewZoneSpec(
            id: 'right',
            afterModelLine: 1,
            afterColumn: 6,
            affinity: PositionAffinity.right,
            heightInPx: 30,
          ),
        ).contentHeight,
        40 + 30 + 20,
      );

      // Column in row 2 (e.g. 8) and max column both select row 2.
      for (final int column in <int>[8, 11]) {
        final ResolvedViewZone z = build(
          ViewZoneSpec(
            id: 'row2',
            afterModelLine: 1,
            afterColumn: column,
            heightInPx: 30,
          ),
        ).resolvedZones.single;
        expect(z.afterViewLine, 2, reason: 'afterColumn $column');
        expect(z.top, 40);
      }

      // A zone after the last model line attaches after view line 3.
      final ResolvedViewZone tail = build(
        const ViewZoneSpec(id: 'tail', afterModelLine: 2, heightInPx: 30),
      ).resolvedZones.single;
      expect(tail.afterViewLine, 3);
      expect(tail.top, 60);
    });

    test('zone afterColumn on a hidden wrapped line is hidden unless shown', () {
      final Document doc = Document.create(
        'abcdefghij\nline2\nline3\nline4\nline5\nline6',
      );
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      vm.setWrapColumn(5);
      // Row 1 m1 "abcde", row 2 m1 "fghij", rows 3..7 m2..m6.
      // Collapse m2..m4 (rows 3..5); hidden lines map to row 2 (m1's last row).
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 4),
      ]);
      expect(
        vm.viewLineCount,
        5,
        reason: 'row1/row2 = m1, row3 = m2 head, row4 = m5, row5 = m6',
      );
      expect(vm.getLine(2).modelLineNumber, 1);
      expect(vm.getLine(3).modelLineNumber, 2);
      expect(vm.getLine(4).modelLineNumber, 5);

      final ViewLayout hidden = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'inside-fold',
            afterModelLine: 3,
            afterColumn: 2,
            heightInPx: 30,
          ),
        ],
      );
      final ResolvedViewZone hz = hidden.resolvedZones.single;
      expect(hz.afterViewLine, 3, reason: 'maps to nearest visible line (m2)');
      expect(hz.inHiddenArea, isTrue);
      expect(hz.height, 0);
      expect(hidden.contentHeight, 5 * 20);

      final ViewLayout shown = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'inside-fold',
            afterModelLine: 3,
            afterColumn: 2,
            heightInPx: 30,
            showInHiddenAreas: true,
          ),
        ],
      );
      expect(shown.resolvedZones.single.afterViewLine, 3);
      expect(shown.resolvedZones.single.height, 30);
      expect(shown.contentHeight, 5 * 20 + 30);
    });

    test(
      'custom line heights and zones compose; zone tops use resolved lines',
      () {
        final Document doc = _doc(10);
        addTearDown(doc.dispose);
        final ViewModel vm = _viewModel(doc);
        final LineHeightsManager heights =
            LineHeightsManager(defaultLineHeight: 20)
              ..apply(<EditorLineHeightDecoration>[
                EditorLineHeightDecoration(
                  id: 'line2',
                  range: Range(2, 1, 2, 1 << 20),
                  multiplier: 2.0,
                ),
              ], vm);
        final ViewLayout layout = _computedLayout(
          vm,
          lineHeights: heights,
          zones: const <ViewZoneSpec>[
            ViewZoneSpec(id: 'after2', afterModelLine: 2, heightInPx: 30),
            ViewZoneSpec(id: 'after4', afterModelLine: 4, heightInPx: 10),
          ],
        );

        // Tops: l1 0..20, l2 20..60, zone [60,90), l3 90..110, l4 110..130,
        // zone [130,140), l5 140..160.
        expect(layout.lineHeightFor(2), 40);
        expect(layout.lineTop(2), 20);
        expect(layout.lineBottom(2), 60);
        expect(layout.resolvedZones[0].top, 60);
        expect(layout.lineTop(3), 90);
        expect(layout.resolvedZones[1].top, 130);
        expect(layout.lineTop(5), 140);
        expect(layout.contentHeight, 9 * 20 + 40 + 30 + 10);
        expect(layout.locateContentY(70).zone!.id, 'after2');
        expect(layout.locateContentY(135).zone!.id, 'after4');
        expect(layout.lineAtContentY(135), 4);
      },
    );

    test('folded visible band and viewport data include zone offsets', () {
      final ViewModel vm = foldedViewModel();
      final ViewLayout layout = _computedLayout(
        vm,
        scrollTop: 190,
        viewportHeight: 100,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'spacer',
            afterModelLine: 20,
            heightInPx: 30,
            showInHiddenAreas: true,
          ),
        ],
      );
      // Zone [200,230); rows: fold head 10 [180,200), row 11 [230,250),
      // row 12 [250,270), row 13 [270,290), row 14 [290,310)...
      // viewport [190, 290): first = line 10 (bottom 200 > 190);
      // last = line 13 (topAfter(13) = lineTop(14) = 290 >= 290).
      expect(layout.firstVisibleLine, 10);
      expect(layout.lastVisibleLine, 13);
      expect(layout.viewportData.top, 180 - 190);
      expect(layout.viewportData.bottom, 290 - 190);
      expect(layout.zonesInViewport.single.id, 'spacer');
      expect(layout.lineTop(11), 230);
    });
  });

  group('ViewLayout — relayout detection for zones', () {
    test('controller revision and geometry changes trigger relayout', () {
      final Document doc = _doc(20);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final ViewZoneController controller = ViewZoneController(
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'z', afterModelLine: 5, heightInPx: 30),
        ],
      );
      addTearDown(controller.dispose);

      ViewLayout build() => _computedLayout(vm, controller: controller);

      final ViewLayout first = build();
      expect(build().needsRelayoutComparedTo(first), isFalse);

      controller.addOrUpdate(
        const ViewZoneSpec(id: 'z', afterModelLine: 5, heightInPx: 50),
      );
      final ViewLayout changed = build();
      expect(changed.needsRelayoutComparedTo(first), isTrue);
      expect(build().needsRelayoutComparedTo(changed), isFalse);

      controller.remove('z');
      final ViewLayout removed = build();
      expect(removed.needsRelayoutComparedTo(changed), isTrue);
      expect(removed.zonesRevision, 3);
      expect(removed.resolvedZones, isEmpty);
    });

    test('builder-only change bumps revision and is detected', () {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[
          ViewZoneSpec(
            id: 'z',
            afterModelLine: 3,
            heightInPx: 20,
            builder: (_) => const SizedBox(),
          ),
        ],
      );
      addTearDown(controller.dispose);

      final ViewLayout first = _computedLayout(vm, controller: controller);
      controller.addOrUpdate(
        ViewZoneSpec(
          id: 'z',
          afterModelLine: 3,
          heightInPx: 20,
          builder: (_) => const SizedBox(),
        ),
      );
      final ViewLayout second = _computedLayout(vm, controller: controller);
      expect(second.needsRelayoutComparedTo(first), isTrue);
    });

    test('raw zone lists compare resolved geometry', () {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      const ViewZoneSpec a = ViewZoneSpec(
        id: 'a',
        afterModelLine: 3,
        heightInPx: 20,
      );
      const ViewZoneSpec aChanged = ViewZoneSpec(
        id: 'a',
        afterModelLine: 3,
        heightInPx: 25,
      );
      final ViewLayout first = _computedLayout(
        vm,
        zones: const <ViewZoneSpec>[a],
      );
      expect(
        _computedLayout(
          vm,
          zones: const <ViewZoneSpec>[a],
        ).needsRelayoutComparedTo(first),
        isFalse,
      );
      expect(
        _computedLayout(
          vm,
          zones: const <ViewZoneSpec>[aChanged],
        ).needsRelayoutComparedTo(first),
        isTrue,
      );
    });

    test('a zone entering/leaving the viewport triggers relayout', () {
      final Document doc = _doc(50);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      const ViewZoneSpec zone = ViewZoneSpec(
        id: 'after10',
        afterModelLine: 10,
        heightInPx: 40,
      );
      ViewLayout build(double scrollTop) => _computedLayout(
        vm,
        scrollTop: scrollTop,
        viewportHeight: 200,
        zones: const <ViewZoneSpec>[zone],
      );

      final ViewLayout top = build(0);
      // Scrolling 10px keeps the same line window but brings the zone at 200
      // into the 200px viewport band [10, 210).
      final ViewLayout enters = build(10);
      expect(enters.visibleRowRange, top.visibleRowRange);
      expect(top.zonesInViewport, isEmpty);
      expect(enters.zonesInViewport.single.id, 'after10');
      expect(enters.needsRelayoutComparedTo(top), isTrue);

      // Scrolling a few pixels with the same zone set does not relayout.
      final ViewLayout a = build(10);
      final ViewLayout b = build(14);
      expect(b.zonesInViewport.single.id, 'after10');
      expect(b.needsRelayoutComparedTo(a), isFalse);
    });

    test('rebuilding the projection with the same row count triggers relayout', () {
      final Document doc = _doc(20);
      addTearDown(doc.dispose);
      final ViewModel vm = _viewModel(doc);
      // Fold 5..10 hides body lines 6..10 (5 lines) -> 15 rows.
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 5, endLine: 10),
      ]);
      final ViewLayout first = _computedLayout(vm);
      expect(first.viewLineCount, 15);

      // Fold 12..17 also hides 5 lines -> still 15 rows, but the projection is
      // rebuilt (new ViewLine objects). Layout must not reuse the old mapping.
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 12, endLine: 17),
      ]);
      final ViewLayout second = _computedLayout(vm);
      expect(second.viewLineCount, 15);
      expect(second.needsRelayoutComparedTo(first), isTrue);

      // No projection change -> no relayout.
      expect(_computedLayout(vm).needsRelayoutComparedTo(second), isFalse);
    });
  });

  group('ViewLayout — empty-zone fast path and compatibility', () {
    test('no zones behaves exactly like the fixed-height layout', () {
      final ViewLayout layout = _rowLayout(
        1000,
        scrollTop: 1000,
        viewportHeight: 200,
      );
      expect(layout.hasVisibleZones, isFalse);
      expect(layout.resolvedZones, isEmpty);
      expect(layout.zonesInViewport, isEmpty);
      expect(layout.viewportData.zonesInViewport, isEmpty);
      expect(layout.minZoneWidth, 0);
      expect(layout.firstVisibleLine, 51);
      expect(layout.lastVisibleLine, 60);
      expect(layout.lineTop(51), 1000);
      expect(layout.contentHeight, 20000);
      final hit = layout.locateContentY(1000);
      expect(hit.viewLine, 51);
      expect(hit.zone, isNull);
      expect(hit.inPadding, isFalse);
    });

    test('an empty zone controller keeps the O(1) fast path', () {
      final ViewZoneController controller = ViewZoneController();
      addTearDown(controller.dispose);
      final Stopwatch stopwatch = Stopwatch()..start();
      ViewLayout? last;
      for (int i = 0; i < 2000; i++) {
        last = ViewLayout.forRowCount(
          metrics: _metrics,
          viewLineCount: 100000,
          scrollTop: i * 7.0,
          viewportHeight: 600,
          overscanRows: 2,
          viewZoneController: controller,
        );
        expect(last.window_.builtCount, lessThanOrEqualTo(40));
      }
      stopwatch.stop();
      expect(last, isNotNull);
      expect(last!.lineTop(50000), 49999 * 20.0);
      expect(last.contentHeight, 2000000);
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(2000),
        reason: 'empty zones must not add per-frame work on 100k lines',
      );
    });

    test('forRowCount zone anchors clamp to the view-line count', () {
      final ViewLayout layout = _rowLayout(
        3,
        viewportHeight: 100,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'beyond', afterModelLine: 99, heightInPx: 10),
        ],
      );
      expect(layout.resolvedZones.single.afterViewLine, 3);
      expect(layout.resolvedZones.single.top, 60);
      expect(layout.contentHeight, 70);
    });

    test('empty view line count with a before-first zone', () {
      final ViewLayout empty = _rowLayout(
        0,
        viewportHeight: 100,
        zones: const <ViewZoneSpec>[
          ViewZoneSpec(id: 'top', afterModelLine: 0, heightInPx: 30),
        ],
      );
      expect(empty.contentHeight, 30);
      expect(empty.locateContentY(10).zone!.id, 'top');
      expect(empty.lineAtContentY(10), isNull);
      expect(empty.window_.builtCount, 0);
    });
  });
}
