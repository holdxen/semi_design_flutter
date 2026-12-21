// `compactMode`, inline `hideOriginalLineNumbers`, `renderIndicators`,
// `accessibilityVerbose` and the compact disclosure keyboard semantics.
//
// Upstream references:
//   * `diffEditorOptions.ts`: `renderSideBySide` / `renderSideBySideInAutomaticMode`
//     (`compactMode && shouldRenderInlineViewInSmartMode`), `inlineViewHideOriginalLineNumbers
//     = hideOriginalLineNumbers || compactMode`;
//   * `diffEditorViewModel.ts` `isSimpleDiff`: every mapping is a pure
//     insertion or deletion;
//   * `hideUnchangedRegionsFeature.ts`: `compactMode` skips the first and last
//     overlays, but still hides their lines, and renders the inner runs with
//     `CompactCollapsedCodeOverlayWidget` (a non-interactive "N hidden lines"
//     overlay, no disclosure toggle / breadcrumbs / strips); the compact
//     disclosure variant (`variant: 'compact'`, exposed here as
//     `persistentCollapseControl`) makes the centre a focusable
//     `role=button` with `aria-expanded` (`Show N hidden lines` /
//     `Collapse unchanged lines`) and the breadcrumbs focusable buttons;
//   * `diffEditorDecorations.ts`: `renderIndicators` selects the `WithIndicator`
//     line-decoration variants; `false` removes the +/- markers;
//   * `diffEditorEditors.ts` `_updateAriaLabel`: `accessibilityVerbose` appends
//     the accessibility-help navigation tip.

import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_data.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';

const SemiDiffEditor _simpleDiff = SemiDiffEditor(
  originalText: 'a\nc',
  modifiedText: 'a\nb\nc',
);

Widget _host(Widget child, {double width = 800, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// The margin painter of a side-by-side inner editor (`DiffEditorPane`), whose
/// numbers come from the projected `ViewModel` (model lines, hidden rows absent)
/// instead of display-document rows.
DiffEditorGutterPainter _editorGutter(WidgetTester tester, String side) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(ValueKey<String>('diff-gutter-$side')),
  );
  return paint.painter! as DiffEditorGutterPainter;
}

SemanticsData _semanticsOf(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).getSemanticsData();

/// The projected row count of the single inline pane: the visible rows of the
/// real modified document (`setHiddenAreas` removes the collapsed runs) plus one
/// placeholder view zone per band — the same total the display-document renderer
/// had (one collapsed row + one row per visible line).
int _projectedRows(WidgetTester tester) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  final DiffEditorPane pane = tester.widget<DiffEditorPane>(
    find.byType(DiffEditorPane),
  );
  final int bands = pane.projection.bands
      .where((DiffBandZone zone) => zone.band.hiddenLineCount > 0)
      .length;
  return (view.viewModel?.viewLineCount ?? view.document.getLineCount()) +
      bands;
}

// 40 lines: line 1 and line 40 changed; `same4`..`same35` hide as one run of
// 32 rows (same corpus as diff_band_interaction_test.dart).
List<String> _original40() => <String>[
  'a',
  for (int i = 1; i <= 38; i++) 'same$i',
  'z',
];

List<String> _modified40() => <String>[
  'a2',
  for (int i = 1; i <= 38; i++) 'same$i',
  'z2',
];

// 60 unchanged lines with insertions before lines 10, 35 and 55. Upstream
// `UnchangedRegion.fromDiffs` (context 3, minimum 3) yields four collapsible
// runs hiding 6, 19, 14 and 3 rows; compact mode skips the first and the last
// (the 6-row and 3-row runs) and renders the two inner runs compactly.
List<String> _compactOriginal() => <String>[
  for (int i = 1; i <= 60; i++) 'line$i',
];

List<String> _compactModified() => <String>[
  for (int i = 1; i <= 60; i++) ...<String>[
    if (i == 10) 'inserted A',
    if (i == 35) 'inserted B',
    if (i == 55) 'inserted C',
    'line$i',
  ],
];

/// One symbol starting inside the hidden modified range [5, 37).
class _FakeBreadcrumbs implements DiffEditorBreadcrumbsSource {
  @override
  List<DiffBreadcrumbItem> getBreadcrumbItems(
    LineRange startRange,
  ) => const <DiffBreadcrumbItem>[
    DiffBreadcrumbItem(name: 'method bar', startLineNumber: 25, kind: 'method'),
  ];

  @override
  List<DiffBreadcrumbItem> getAt(int lineNumber) =>
      const <DiffBreadcrumbItem>[];

  @override
  void dispose() {}
}

/// A pane of either layout: the side-by-side editor panes are real inner editors
/// (`DiffEditorPane`), the inline/unified layout still uses the display-document
/// `DiffPane`.
Finder _panes() => find.byWidgetPredicate(
  (Widget widget) => widget is DiffPane || widget is DiffEditorPane,
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 1000);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  group('compactMode', () {
    testWidgets('a simple diff renders inline at any width, not side by side', (
      WidgetTester tester,
    ) async {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);

      // 1000 > 900, but a pure insertion is a simple diff -> inline.
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _simpleDiff.originalText,
            modifiedText: _simpleDiff.modifiedText,
            compactMode: true,
            layoutController: layout,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_panes(), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsOneWidget,
      );
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
      // Not a temporary inline layout: it is the compact smart-mode choice.
      expect(layout.temporaryInlineMode, isFalse);

      // Turning compact mode off restores the width rule (side by side).
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _simpleDiff.originalText,
            modifiedText: _simpleDiff.modifiedText,
            layoutController: layout,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_panes(), findsNWidgets(2));
      expect(layout.renderSideBySide, isTrue);
      expect(layout.renderSideBySideInAutomaticMode, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a replacement diff is not simple and keeps side by side', (
      WidgetTester tester,
    ) async {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);

      const SemiDiffEditor editor = SemiDiffEditor(
        originalText: 'a\nc',
        modifiedText: 'b\nc',
        compactMode: true,
      );
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: editor.originalText,
            modifiedText: editor.modifiedText,
            compactMode: true,
            layoutController: layout,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_panes(), findsNWidgets(2));
      expect(layout.simpleDiff, isFalse);
      expect(layout.renderSideBySide, isTrue);
      expect(layout.renderSideBySideInAutomaticMode, isTrue);

      // The normal width fallback still applies to a non-simple diff.
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: editor.originalText,
            modifiedText: editor.modifiedText,
            compactMode: true,
            layoutController: layout,
          ),
          width: 800,
        ),
      );
      await tester.pump();
      expect(_panes(), findsOneWidget);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'compact mode hides all four runs but draws only the inner overlays',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _compactOriginal().join('\n'),
              modifiedText: _compactModified().join('\n'),
              compactMode: true,
              hideUnchangedRegions: true,
            ),
            width: 1000,
            height: 900,
          ),
        );
        await tester.pump();

        // Simple diff -> forced inline at width 1000.
        expect(_panes(), findsOneWidget);
        // 63 - (6 + 19 + 14 + 3) = 21 visible rows, plus 2 overlays.
        expect(_projectedRows(tester), 23);
        expect(tester.widget<DiffEditorPane>(_panes()).projection.hiddenRanges,
            hasLength(4));
        expect(find.text('19 hidden lines'), findsOneWidget);
        expect(find.text('14 hidden lines'), findsOneWidget);
        final Finder label = find.text('19 hidden lines');
        final Finder compactBand = find.byKey(
          const ValueKey<String>('diff-unchanged-band-unified'),
        ).first;
        expect(tester.getSize(compactBand).height, 11);
        expect(tester.widget<Text>(label).style!.fontSize, 11);
        expect(tester.widget<Text>(label).style!.color, const Color(0xFF919191));
        expect(tester.getRect(label).left - tester.getRect(compactBand).left, 24);

        expect(find.text('6 hidden lines'), findsNothing);
        expect(find.text('3 hidden lines'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('diff-unchanged-band-unified')),
          findsNWidgets(2),
        );
        // Compact overlays have no controls: no chevron, no reveal strips, no
        // disclosure focus target, no breadcrumbs.
        expect(
          find.byKey(const ValueKey<String>('diff-unchanged-unfold-unified')),
          findsNothing,
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('diff-reveal-'),
          ),
          findsNothing,
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'diff-unchanged-disclosure-',
                ),
          ),
          findsNothing,
        );

        // Tapping a compact overlay does not expand it (upstream
        // `CompactCollapsedCodeOverlayWidget` has no interaction handlers).
        await tester.tap(find.text('19 hidden lines'), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(find.text('19 hidden lines'), findsOneWidget);
        expect(_projectedRows(tester), 23);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('without compactMode all four runs collapse with controls', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _compactOriginal().join('\n'),
            modifiedText: _compactModified().join('\n'),
            hideUnchangedRegions: true,
          ),
          width: 800,
          height: 900,
        ),
      );
      await tester.pump();
      // Inline at 800 (<= 900); all four runs collapse: 63 - 42 hidden rows =
      // 21 visible model rows, plus one band zone per run -> 25 projected rows.
      expect(_panes(), findsOneWidget);
      expect(_projectedRows(tester), 25);
      for (final String label in <String>[
        '6 hidden lines',
        '19 hidden lines',
        '14 hidden lines',
        '3 hidden lines',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-unified')),
        findsNWidgets(4),
      );
      expect(
        find.byKey(const ValueKey<String>('diff-unchanged-unfold-unified')),
        findsNWidgets(4),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('hideOriginalLineNumbers (inline view)', () {
    const String original = 'a\nold\nc';
    const String modified = 'a\nc';

    testWidgets('removed rows hide their original line numbers in inline view', (
      WidgetTester tester,
    ) async {
      // The option alone (inline at 800).
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            hideOriginalLineNumbers: true,
          ),
          width: 800,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsOneWidget,
      );
      DiffEditorPane pane() =>
          tester.widget<DiffEditorPane>(find.byType(DiffEditorPane));
      // The deleted row (`old`, original line 2) is a deleted-code view zone on
      // the real modified document (two lines: `a`, `c`).
      expect(pane().projection.deletedCodeZones, hasLength(1));
      expect(
        tester
            .widget<MonacoEditorView>(find.byType(MonacoEditorView))
            .document
            .getLineCount(),
        2,
      );
      // `inlineViewHideOriginalLineNumbers`: the zone keeps the original line
      // numbers but the `.inline-deleted-margin-view-zone` does not paint them.
      expect(
        pane().projection.deletedCodeZones.single.hideOriginalLineNumbers,
        isTrue,
      );
      expect(
        pane().projection.deletedCodeZones.single.zone.originalLineNumbers,
        <int>[2],
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
        findsNothing,
      );
      // `inlineViewHideOriginalLineNumbers` also drops the narrow original
      // line-number strip (`originalWidth = 0`, `diffEditorWidget.ts:174-175`).
      expect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
        findsNothing,
      );

      // compactMode implies the same hiding.
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            compactMode: true,
          ),
          width: 800,
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .projection
            .deletedCodeZones
            .single
            .hideOriginalLineNumbers,
        isTrue,
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
        findsNothing,
      );

      // Default: the removed row shows its original line number (2) in the
      // deleted-code margin, while the pane's own gutter numbers the modified
      // model lines (1, 2); the narrow original strip is present beside the
      // modified gutter (originalWidth > 0).
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(originalText: original, modifiedText: modified),
          width: 800,
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .projection
            .deletedCodeZones
            .single
            .hideOriginalLineNumbers,
        isFalse,
      );
      final Text number = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
      );
      expect(number.data, '2');
      expect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('side-by-side keeps the original pane line numbers', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            hideOriginalLineNumbers: true,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_panes(), findsNWidgets(2));
      // `inlineViewHideOriginalLineNumbers` only affects the inline layout.
      // 1:1 upstream: the margin numbers are the *model* lines the inner editor
      // projects; the modified pane's missing row is an alignment spacer view
      // zone (no zero line number in a document anymore).
      List<int> modelLines(String side) {
        final ViewModel viewModel = _editorGutter(tester, side).viewModel;
        return <int>[
          for (int row = 1; row <= viewModel.viewLineCount; row++)
            viewModel.getLine(row).modelLineNumber,
        ];
      }

      expect(modelLines('original'), <int>[1, 2, 3]);
      // The modified model has two lines; the removed line is padded by a
      // one-line alignment spacer view zone (`createFakeLinesDiv` upstream),
      // whose row has no line number.
      expect(modelLines('modified'), <int>[1, 2]);
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(
        views[1].viewZoneController!.zones.single.kind,
        ViewZoneKind.diffSpacer,
      );
      expect(
        views[1].viewZoneController!.zones.single.heightInPx,
        views[1].metrics.lineHeight,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('renderIndicators', () {
    testWidgets('true (default) draws markers, false drops them per pane', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(originalText: 'a\nc', modifiedText: 'a\nb\nc'),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_panes(), findsNWidgets(2));
      expect(_editorGutter(tester, 'original').renderIndicators, isTrue);
      expect(_editorGutter(tester, 'modified').renderIndicators, isTrue);

      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            renderIndicators: false,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      expect(_editorGutter(tester, 'original').renderIndicators, isFalse);
      expect(_editorGutter(tester, 'modified').renderIndicators, isFalse);
      // The projection still carries the change (the inserted model line is in
      // `signLines`), so the sign gating is the only difference.
      expect(_editorGutter(tester, 'modified').signLines, contains(2));
      expect(_editorGutter(tester, 'original').signLines, isEmpty);

      // Inline layout passes the flag to the modified inner editor's gutter too.
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            renderIndicators: false,
            compactMode: true,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      final DiffEditorGutterPainter unified = _editorGutter(tester, 'unified');
      expect(unified.renderIndicators, isFalse);
      // `diffEditorDecorations.ts` only gates the sign, not the change itself: the
      // inserted model line is still in the projection's `signLines`.
      expect(unified.signLines, contains(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('accessibilityVerbose', () {
    testWidgets('appends the upstream navigation tip to the semantic label', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();

      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            semanticLabel: 'Compare',
          ),
        ),
      );
      await tester.pump();
      // The root semantic label is merged with the navigation bar text
      // (`差异 0/1`), so compare the first line.
      expect(
        _semanticsOf(
          tester,
          find.byType(SemiDiffEditor),
        ).label.split('\n').first,
        'Compare',
      );

      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            semanticLabel: 'Compare',
            accessibilityVerbose: true,
          ),
        ),
      );
      await tester.pump();
      expect(
        _semanticsOf(
          tester,
          find.byType(SemiDiffEditor),
        ).label.split('\n').first,
        'Compare use Alt+F1 to open the accessibility help.',
      );
      handle.dispose();
      expect(tester.takeException(), isNull);
    });
  });

  group('temporaryInlineMode (widget smooth resize)', () {
    testWidgets(
      'a pointer-driven resize across the breakpoint stays inline until reset',
      (WidgetTester tester) async {
        final DiffEditorLayoutController layout = DiffEditorLayoutController();
        addTearDown(layout.dispose);
        final SemiDiffEditor editor = SemiDiffEditor(
          originalText: _simpleDiff.originalText,
          modifiedText: _simpleDiff.modifiedText,
          layoutController: layout,
        );

        // Start below the breakpoint: width-based inline.
        await tester.pumpWidget(_host(editor, width: 700));
        await tester.pump();
        expect(_panes(), findsOneWidget);
        expect(layout.temporaryInlineMode, isFalse);
        expect(layout.renderSideBySideInAutomaticMode, isFalse);

        // Hold a pointer down anywhere (like dragging a sash) and resize to
        // 1000: the smooth resize started at 700 and crossed the breakpoint.
        final TestGesture gesture = await tester.startGesture(
          const Offset(1150, 950),
        );
        await tester.pump();
        await tester.pumpWidget(_host(editor, width: 1000));
        await tester.pump();

        expect(_panes(), findsOneWidget);
        expect(layout.temporaryInlineMode, isTrue);
        expect(layout.renderSideBySideInAutomaticMode, isTrue);
        expect(layout.renderSideBySide, isFalse);

        // Releasing the pointer ends the smooth resize but does not drop the
        // temporary layout (upstream `finishSmoothResize` only clears tracking).
        await gesture.up();
        await tester.pump();
        expect(_panes(), findsOneWidget);
        expect(layout.temporaryInlineMode, isTrue);

        // `resetWidthBasedLayout()` returns to automatic layout -> side by side.
        layout.resetWidthBasedLayout();
        await tester.pump();
        expect(_panes(), findsNWidgets(2));
        expect(layout.temporaryInlineMode, isFalse);
        expect(layout.renderSideBySide, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a one-shot (programmatic) resize above the breakpoint flips', (
      WidgetTester tester,
    ) async {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);
      final SemiDiffEditor editor = SemiDiffEditor(
        originalText: _simpleDiff.originalText,
        modifiedText: _simpleDiff.modifiedText,
        layoutController: layout,
      );

      await tester.pumpWidget(_host(editor, width: 700));
      await tester.pump();
      expect(_panes(), findsOneWidget);

      // No pointer down, one resize event: not a smooth resize.
      await tester.pumpWidget(_host(editor, width: 1000));
      await tester.pump();
      expect(_panes(), findsNWidgets(2));
      expect(layout.temporaryInlineMode, isFalse);
      expect(layout.renderSideBySide, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'repeated window resizes within 200 ms count as a smooth resize',
      (WidgetTester tester) async {
        final DiffEditorLayoutController layout = DiffEditorLayoutController();
        addTearDown(layout.dispose);
        final SemiDiffEditor editor = SemiDiffEditor(
          originalText: _simpleDiff.originalText,
          modifiedText: _simpleDiff.modifiedText,
          layoutController: layout,
        );

        // Full-screen host so window metrics changes drive the diff width.
        Widget fullScreen() => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(
              size: tester.view.physicalSize / tester.view.devicePixelRatio,
            ),
            child: editor,
          ),
        );

        tester.view.physicalSize = const Size(700, 600);
        await tester.pumpWidget(fullScreen());
        await tester.pump();
        expect(_panes(), findsOneWidget);
        expect(layout.temporaryInlineMode, isFalse);

        // First window resize event (700 -> 750): not smooth yet.
        tester.view.physicalSize = const Size(750, 600);
        await tester.pump();
        await tester.pump();
        expect(_panes(), findsOneWidget);

        // Second event within 200 ms (750 -> 1000): smooth resize started at
        // 700, crossed the breakpoint -> temporary inline.
        tester.view.physicalSize = const Size(1000, 600);
        await tester.pump();
        await tester.pump();
        expect(_panes(), findsOneWidget);
        expect(layout.temporaryInlineMode, isTrue);
        expect(layout.renderSideBySideInAutomaticMode, isTrue);

        layout.resetWidthBasedLayout();
        await tester.pump();
        expect(_panes(), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('compact disclosure keyboard target (persistentCollapseControl)', () {
    testWidgets(
      'SemiDiffEditor: focusable toggle, aria-expanded and retained focus',
      (WidgetTester tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();

        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _original40().join('\n'),
              modifiedText: _modified40().join('\n'),
              hideUnchangedRegions: true,
              persistentCollapseControl: true,
              useInlineViewWhenSpaceIsLimited: false,
            ),
            width: 800,
            height: 900,
          ),
        );
        await tester.pump();
        expect(find.text('32 hidden lines'), findsNWidgets(2));

        // Collapsed: button, aria-expanded=false, label "Show N hidden lines".
        final SemanticsData collapsed = _semanticsOf(
          tester,
          find.text('32 hidden lines').first,
        );
        expect(collapsed.label, 'Show 32 hidden lines');
        expect(collapsed.flagsCollection.isButton, isTrue);
        expect(collapsed.flagsCollection.isExpanded, Tristate.isFalse);

        // The disclosure is a real focus target; keyboard focus stays on it
        // across expand/collapse.
        final Focus disclosure = tester.widget<Focus>(
          find.byKey(
            const ValueKey<String>('diff-unchanged-disclosure-original'),
          ),
        );
        final FocusNode node = disclosure.focusNode!;
        node.requestFocus();
        await tester.pump();
        expect(node.hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        expect(find.textContaining('hidden lines'), findsNothing);
        expect(find.text('Collapse unchanged lines'), findsNWidgets(2));
        expect(node.hasFocus, isTrue);
        expect(tester.binding.focusManager.primaryFocus, same(node));

        final SemanticsData expanded = _semanticsOf(
          tester,
          find.text('Collapse unchanged lines').first,
        );
        expect(expanded.label, 'Collapse unchanged lines');
        expect(expanded.flagsCollection.isButton, isTrue);
        expect(expanded.flagsCollection.isExpanded, Tristate.isTrue);

        // Space toggles too, back to collapsed, and keeps focus.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        await tester.pump();
        expect(find.text('32 hidden lines'), findsNWidgets(2));
        expect(node.hasFocus, isTrue);
        expect(
          _semanticsOf(
            tester,
            find.text('32 hidden lines').first,
          ).flagsCollection.isExpanded,
          Tristate.isFalse,
        );

        // A pointer tap on the disclosure also focuses it and expands.
        await tester.tap(
          find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        await tester.pump();
        expect(find.text('Collapse unchanged lines'), findsNWidgets(2));
        expect(node.hasFocus, isTrue);
        handle.dispose();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'compact disclosure breadcrumbs are focusable buttons (Enter reveals)',
      (WidgetTester tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _original40().join('\n'),
              modifiedText: _modified40().join('\n'),
              hideUnchangedRegions: true,
              persistentCollapseControl: true,
              useInlineViewWhenSpaceIsLimited: false,
              breadcrumbsSource: _FakeBreadcrumbs(),
            ),
            width: 800,
            height: 900,
          ),
        );
        await tester.pump();
        expect(find.text('32 hidden lines'), findsNWidgets(2));
        expect(find.text('method bar'), findsNWidgets(2));

        // Upstream compact variant: `aria-label="Go to {name}"`, role button.
        final SemanticsData data = _semanticsOf(
          tester,
          find.text('method bar').first,
        );
        expect(data.label, 'Go to method bar');
        expect(data.flagsCollection.isButton, isTrue);

        // Enter on the focused breadcrumb reveals from the bottom
        // (`showModifiedLine` with `RevealPreference.FromBottom`): the hidden
        // window shrinks from 32 to 20 lines (lines up to the target shown).
        final Focus breadcrumb = tester.widget<Focus>(
          find.byKey(
            const ValueKey<String>('diff-breadcrumb-focus-original-1-0'),
          ),
        );
        breadcrumb.focusNode!.requestFocus();
        await tester.pump();
        expect(breadcrumb.focusNode!.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        expect(find.text('20 hidden lines'), findsNWidgets(2));
        expect(find.text('32 hidden lines'), findsNothing);
        handle.dispose();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'compact-control band paints the line-number-control fold/unfold icon',
      (WidgetTester tester) async {
        // Upstream `hideUnchangedRegionsFeature.ts:319,352-353,388`
        // (`CollapsedCodeOverlayWidget`, compact-control variant): the centre
        // row's `.first` holds `span.line-number-control` at
        // `lineNumbersLeft` / `lineNumbersWidth`, rendering `$(fold)` when the
        // run is fully revealed and `$(unfold)` otherwise.
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _original40().join('\n'),
              modifiedText: _modified40().join('\n'),
              hideUnchangedRegions: true,
              persistentCollapseControl: true,
              useInlineViewWhenSpaceIsLimited: false,
            ),
            width: 800,
            height: 900,
          ),
        );
        await tester.pump();
        expect(find.text('32 hidden lines'), findsNWidgets(2));
        for (final String side in <String>['original', 'modified']) {
          expect(
            find.byKey(
              ValueKey<String>('diff-unchanged-line-number-control-$side'),
            ),
            findsOneWidget,
          );
        }
        // The control sits in the line-number gutter of the original pane.
        final Rect band = tester.getRect(
          find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
        );
        final Rect control = tester.getRect(
          find.byKey(
            const ValueKey<String>(
              'diff-unchanged-line-number-control-original',
            ),
          ),
        );
        expect(control.top, greaterThanOrEqualTo(band.top));
        expect(control.bottom, lessThanOrEqualTo(band.bottom));
        expect(control.left, greaterThanOrEqualTo(band.left));
        expect(control.right, lessThanOrEqualTo(band.left + 80));

        IconData? controlIcon() => tester.widget<CodiconIcon>(
          find.byKey(const ValueKey<String>(
            'diff-unchanged-line-number-control-original',
          )),
        ).icon;
        expect(controlIcon(), Codicon.unfold);
        expect(band.height, 24);
        expect(band.left, 10);
        final Container center = tester.widget<Container>(
          find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
        );
        final BoxDecoration decoration = center.decoration! as BoxDecoration;
        expect(decoration.color, Colors.transparent);
        expect(decoration.borderRadius, BorderRadius.circular(6));
        expect(tester.widget<Text>(find.text('32 hidden lines').first).style!.fontSize, 11);

        final TestGesture mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: band.center);
        await tester.pump();
        final Container hovered = tester.widget<Container>(
          find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
        );
        expect((hovered.decoration! as BoxDecoration).color, const Color(0xFFF0F0F0));
        await mouse.removePointer();
        await tester.pump();

        await tester.tap(find.text('32 hidden lines').first);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(find.text('Collapse unchanged lines'), findsNWidgets(2));
        expect(controlIcon(), Codicon.fold);
        await tester.tap(find.text('Collapse unchanged lines').first);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(find.text('32 hidden lines'), findsNWidgets(2));
        expect(controlIcon(), Codicon.unfold);
        expect(tester.takeException(), isNull);

        // Without the compact-control variant (compactMode overlay) there is
        // no control at all.
        await tester.pumpWidget(
          _host(
            const SemiDiffEditor(
              originalText: 'a\nb\nc',
              modifiedText: 'a\nc',
              compactMode: true,
            ),
            width: 800,
          ),
        );
        await tester.pump();
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-unchanged-line-number-control-unified',
            ),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
