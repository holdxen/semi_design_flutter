import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_overview_ruler.dart';

Widget _host(Widget child, {double height = 400}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: height, child: child),
    ),
  ),
);

String _text(List<String> lines) => lines.join('\n');

/// Rows a pane projects: the visible model lines (`ViewModel.viewLineCount`,
///
/// after `ViewModel.setHiddenAreas`) plus one placeholder row per actually
/// collapsed region (`PlaceholderViewZone` upstream). This is the upstream
/// equivalent of the old display-document `getLineCount()`.
int _projectedRows(WidgetTester tester, int pane) {
  final MonacoEditorView view = tester
      .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
      .elementAt(pane);
  final DiffEditorPane widget = tester
      .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
      .elementAt(pane);
  final int bands = widget.projection.bands
      .where((DiffBandZone zone) => zone.band.hiddenLineCount > 0)
      .length;
  return (view.viewModel?.viewLineCount ?? view.document.getLineCount()) +
      bands;
}

/// Content of one *view* row of a pane's inner editor.
String _viewContent(WidgetTester tester, int pane, int viewRow) {
  final MonacoEditorView view = tester
      .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
      .elementAt(pane);
  return view.viewModel!.getLine(viewRow).content;
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // Wider than the default 800px test surface so the diff stays above
    // `renderSideBySideInlineBreakpoint` (900) and renders side by side.
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 800);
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

  for (final bool split in <bool>[true, false]) {
    testWidgets(
      'clips the ${split ? 'split' : 'inline'} viewport below the diff counter',
      (WidgetTester tester) async {
        final List<String> original = List<String>.generate(
          100,
          (int i) => 'line $i',
        );
        final List<String> modified = List<String>.of(original)
          ..[50] = 'changed';
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text(original),
              modifiedText: _text(modified),
              renderSideBySide: split,
              useInlineViewWhenSpaceIsLimited: false,
              scrollState: scroll,
            ),
          ),
        );
        await tester.pump();
        final Finder nav = find.byKey(
          const ValueKey<String>('diff-navigation-bar'),
        );
        expect(find.text('差异 0/1'), findsOneWidget);
        final double navBottom = tester.getRect(nav).bottom;
        final Finder gutter = find.byKey(
          ValueKey<String>('diff-gutter-${split ? 'modified' : 'unified'}'),
        );
        DiffEditorGutterPainter gutterPainter() =>
            tester.widget<CustomPaint>(gutter).painter!
                as DiffEditorGutterPainter;
        scroll.scrollBy(dy: gutterPainter().metrics.lineHeight - 1);
        await tester.pump();
        expect(
          gutterPainter().lastPaintedTexts.any((text) => text.offset.dy < 0),
          isTrue,
        );

        final Finder viewportClips = find.ancestor(
          of: gutter,
          matching: find.byType(ClipRect),
        );
        expect(
          tester.elementList(viewportClips).any((Element element) {
            final ClipRect clip = element.widget as ClipRect;
            final RenderBox box = element.renderObject! as RenderBox;
            return clip.clipBehavior != Clip.none &&
                box.localToGlobal(Offset.zero).dy == navBottom;
          }),
          isTrue,
        );
      },
    );

    testWidgets(
      'overview slider scrolls the ${split ? 'split' : 'inline'} diff',
      (WidgetTester tester) async {
        final List<String> original = List<String>.generate(
          200,
          (i) => 'line $i',
        );
        final List<String> modified = List<String>.of(original)
          ..[100] = 'changed';
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text(original),
              modifiedText: _text(modified),
              renderSideBySide: split,
              useInlineViewWhenSpaceIsLimited: false,
              scrollState: scroll,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(DiffEditorPane), findsNWidgets(split ? 2 : 1));
        final Finder overview = find.byKey(
          const ValueKey('diff-overview-ruler'),
        );
        final MouseRegion cursorRegion = tester.widget<MouseRegion>(
          find.ancestor(of: overview, matching: find.byType(MouseRegion)).first,
        );
        expect(cursorRegion.cursor, SystemMouseCursors.basic);
        final Rect ruler = tester.getRect(overview);
        final DiffOverviewPainter painter =
            tester.widget<CustomPaint>(overview).painter!
                as DiffOverviewPainter;
        final Rect slider = DiffOverviewPainter.sliderRect(
          size: ruler.size,
          contentHeight: painter.contentHeight,
          viewportHeight: painter.viewportHeight,
          scrollTop: painter.scrollTop,
        );
        expect(slider, isNot(Rect.zero));
        final double travel = ruler.height - slider.height;
        final Offset start = ruler.topLeft + slider.center;
        final TestGesture drag = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        expect(scroll.scrollTop, 0);
        await drag.moveBy(Offset(0, travel / 2));
        expect(scroll.scrollTop, closeTo(scroll.maxScrollTop / 2, 0.001));
        await tester.pump();
        await drag.moveTo(start + Offset(0, travel + 100));
        expect(scroll.scrollTop, scroll.maxScrollTop);
        await drag.moveTo(start);
        expect(scroll.scrollTop, 0);
        await drag.up();
        await tester.pump();

        await tester.tapAt(ruler.center, kind: PointerDeviceKind.mouse);
        expect(scroll.scrollTop, closeTo(scroll.maxScrollTop / 2, 0.001));
        final double beforeWheel = scroll.scrollTop;
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: ruler.center,
            scrollDelta: const Offset(0, 60),
          ),
        );
        expect(scroll.scrollTop, greaterThan(beforeWheel));
      },
    );
  }

  testWidgets('renders two aligned panes sharing one scroll state', (
    WidgetTester tester,
  ) async {
    final List<String> original = <String>[
      for (int i = 0; i < 120; i++) 'original line $i',
    ];
    final List<String> modified = <String>[
      for (int i = 0; i < 120; i++)
        i == 60 ? 'changed line 60' : 'original line $i',
    ];
    final EditorScrollState scroll = EditorScrollState();

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    // 1:1: `DiffEditorWidget` renders two inner editors (`DiffEditorPane`); the
    // inline layout renders one of them over the modified model document.
    final List<DiffEditorPane> panes = tester
        .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
        .toList();
    expect(panes, hasLength(2));

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views, hasLength(2));
    expect(identical(views[0].scrollState, scroll), isTrue);
    expect(identical(views[1].scrollState, scroll), isTrue);
    expect(
      views[0].viewModel!.viewLineCount,
      views[1].viewModel!.viewLineCount,
      reason: 'both inner editors project the same number of rows',
    );

    scroll.scrollBy(dy: 80);
    await tester.pump();
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an insertion aligns with a spacer row', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(originalText: 'a\nc', modifiedText: 'a\nb\nc'),
      ),
    );
    await tester.pump();

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    // The inner editors render the real model documents: 2 original lines and
    // 3 modified lines, no synthetic empty spacer line.
    expect(views[0].document.getLineCount(), 2);
    expect(views[1].document.getLineCount(), 3);
    expect(views[1].document.getLineContent(2), 'b');
    // Alignment comes from the original pane's alignment view zone (upstream
    // `createFakeLinesDiv`): one row of missing height anchored after line 1.
    final List<ViewZoneSpec> zones = views[0].viewZoneController!.zones;
    expect(zones, hasLength(1));
    expect(zones.single.kind, ViewZoneKind.diffSpacer);
    expect(zones.single.afterModelLine, 1);
    expect(zones.single.heightInPx, views[0].metrics.lineHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the unchanged-region band expands on tap', (
    WidgetTester tester,
  ) async {
    final List<String> original = <String>[
      'A',
      for (int i = 0; i < 22; i++) 'same',
      'Z',
    ];
    final List<String> modified = <String>[
      'A2',
      for (int i = 0; i < 22; i++) 'same',
      'Z2',
    ];

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();

    // Monaco adds the unchanged-region widget to *each* editor at the same
    // vertical position; it is not one band spanning both views.
    final Finder labels = find.text('16 hidden lines');
    expect(labels, findsNWidgets(2));

    final Finder originalUnfold = find.byKey(
      const ValueKey<String>('diff-unchanged-unfold-original'),
    );
    final Finder modifiedUnfold = find.byKey(
      const ValueKey<String>('diff-unchanged-unfold-modified'),
    );
    for (final (Finder icon, Finder label) in <(Finder, Finder)>[
      (originalUnfold, labels.first),
      (modifiedUnfold, labels.last),
    ]) {
      expect(tester.getSize(icon), const Size(16, 16));
      expect(tester.getRect(icon).right, lessThan(tester.getRect(label).left));
      expect(tester.getCenter(icon).dy, tester.getCenter(label).dy);
      expect(tester.widget<Text>(label).style!.fontSize, 13);
    }

    final Rect originalBand = tester.getRect(
      find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
    );
    final Rect modifiedBand = tester.getRect(
      find.byKey(const ValueKey<String>('diff-unchanged-band-modified')),
    );
    expect(
      originalBand.top,
      modifiedBand.top,
      reason: 'both sides show the band at the same position',
    );
    expect(originalBand.height, 24);
    final Container classicBand = tester.widget<Container>(
      find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
    );
    expect((classicBand.decoration! as BoxDecoration).border, isNull);
    expect(originalBand.left, 0);
    expect(modifiedBand.left, greaterThan(0));
    expect(
      originalBand.right,
      lessThanOrEqualTo(modifiedBand.left),
      reason: 'each band stays inside its own pane',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(labels.first);
    // The label binds double click ("Double click to unfold"), so a single
    // tap resolves once Flutter's double-tap timeout expires.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.textContaining('hidden lines'), findsNothing);
    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views[0].document.getLineCount(), 24);
    expect(views[1].document.getLineCount(), 24);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the unchanged-region band shows the click cursor', (
    WidgetTester tester,
  ) async {
    final List<String> original = <String>[
      'A',
      for (int i = 0; i < 22; i++) 'same',
      'Z',
    ];
    final List<String> modified = <String>[
      'A2',
      for (int i = 0; i < 22; i++) 'same',
      'Z2',
    ];

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();

    final MouseRegion band = tester
        .widgetList<MouseRegion>(
          find.ancestor(
            of: find.byKey(
              const ValueKey<String>('diff-unchanged-band-original'),
            ),
            matching: find.byType(MouseRegion),
          ),
        )
        .first;
    expect(
      band.cursor,
      SystemMouseCursors.click,
      reason: 'the expand target shows the pointing-hand cursor, not the text cursor',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'text props and readOnly/originalEditable reach the inner editors',
    (WidgetTester tester) async {
      // 1:1: `DiffEditorEditors._adjustOptionsForLeftHandSide` /
      // `_adjustOptionsForRightHandSide`: the inner editors' readOnly is
      // `!originalEditable` (original) and the editor `readOnly` (modified).
      // The text-based widget keeps the read-only viewer defaults.
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(originalText: 'a\nc', modifiedText: 'a\nb\nc'),
        ),
      );
      await tester.pump();
      List<DiffEditorPane> panes = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .toList();
      expect(panes, hasLength(2));
      expect(panes[0].controller.readOnly, isTrue);
      expect(panes[1].controller.readOnly, isTrue);
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(views[0].document.getLineCount(), 2);
      expect(views[1].document.getLineCount(), 3);

      // A props text update reaches the inner editors' documents.
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nX\nY',
            modifiedText: 'a\nX\nY\nZ',
          ),
        ),
      );
      await tester.pump();
      expect(views[0].document.getLineCount(), 3);
      expect(views[0].document.getLineContent(3), 'Y');
      expect(views[1].document.getLineCount(), 4);
      expect(views[1].document.getLineContent(4), 'Z');

      // `originalEditable: true` + `readOnly: false` make both panes writable.
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            originalEditable: true,
            readOnly: false,
          ),
        ),
      );
      await tester.pump();
      panes = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .toList();
      expect(panes[0].controller.readOnly, isFalse);
      expect(panes[1].controller.readOnly, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('draws the overview ruler', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(originalText: 'a\nb\nc', modifiedText: 'a\nB\nc'),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('diff-overview-ruler')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the whole surface uses the text-input cursor', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(const SemiDiffEditor(originalText: 'a\nb', modifiedText: 'a\nB')),
    );
    await tester.pump();

    final List<MouseRegion> outer = tester
        .widgetList<MouseRegion>(
          find.ancestor(
            of: find.byType(DiffEditorPane).first,
            matching: find.byType(MouseRegion),
          ),
        )
        .toList();
    expect(outer, isNotEmpty);
    expect(
      outer.any((MouseRegion r) => r.cursor == SystemMouseCursors.text),
      isTrue,
      reason: 'gutters, bands and the overview ruler inherit the text cursor',
    );
  });

  testWidgets('clicking a pane focuses it and only that pane shows a caret', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(const SemiDiffEditor(originalText: 'a\nb', modifiedText: 'a\nB')),
    );
    await tester.pump();

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();

    bool focusedFor(MonacoEditorView view) {
      final List<EditorLayerStackView> stacks = tester
          .widgetList<EditorLayerStackView>(find.byType(EditorLayerStackView))
          .toList();
      return stacks.any(
        (EditorLayerStackView s) =>
            identical(s.document, view.document) && s.focused,
      );
    }

    expect(
      focusedFor(views[0]) || focusedFor(views[1]),
      isFalse,
      reason: 'nothing is focused before the user clicks',
    );

    await tester.tap(find.byType(MonacoEditorView).first);
    await tester.pump();
    expect(focusedFor(views[0]), isTrue);
    expect(focusedFor(views[1]), isFalse);

    await tester.tap(find.byType(MonacoEditorView).last);
    await tester.pump();
    expect(
      focusedFor(views[0]),
      isFalse,
      reason: 'the previous pane rebuilds when focus leaves it',
    );
    expect(focusedFor(views[1]), isTrue);
  });

  testWidgets('overlay layers are clipped to the pane content box', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(
          originalText: 'a long line that can scroll horizontally 1234567890',
          modifiedText: 'a long line that can scroll horizontally 1234567890!',
        ),
      ),
    );
    await tester.pump();

    // The selection and caret stacks paint outside their bounds when the view is
    // scrolled horizontally; the clip stops them from covering the gutter.
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('editor-underlays')).first,
        matching: find.byType(ClipRect),
      ),
      findsWidgets,
    );
  });

  testWidgets('renders a single inline pane when renderSideBySide is false', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(
          originalText: 'a\nc',
          modifiedText: 'a\nb\nc',
          renderSideBySide: false,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(DiffEditorPane), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.document.getLineCount(), 3);
    expect(view.document.getLineContent(2), 'b');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a diff pane gives the bottom-right corner to the vertical bar', (
    WidgetTester tester,
  ) async {
    final List<String> longLines = <String>[
      for (int i = 0; i < 200; i++) '${'x' * 400} $i',
    ];
    final EditorScrollState scroll = EditorScrollState();

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(longLines),
          modifiedText: _text(<String>[
            for (int i = 0; i < 200; i++)
              i == 100 ? 'CHANGED ${'y' * 400}' : longLines[i],
          ]),
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final Finder vertical = find.byKey(
      const ValueKey<String>('diff-vertical-scrollbar-original'),
    );
    final Finder horizontal = find.byKey(
      const ValueKey<String>('diff-horizontal-scrollbar-original'),
    );
    expect(vertical, findsOneWidget);
    expect(horizontal, findsOneWidget);

    final Rect v = tester.getRect(vertical);
    final Rect h = tester.getRect(horizontal);
    // Vertical spans the pane's full height; the horizontal bar ends where the
    // vertical begins, so the bottom-right corner belongs to the vertical bar.
    expect(v.bottom, closeTo(h.bottom, 0.5));
    expect(h.right, closeTo(v.left, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'band top/bottom strips partially reveal context while staying aligned',
    (WidgetTester tester) async {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 40; i++) 'u$i',
      ];
      final EditorScrollState scroll = EditorScrollState();
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(<String>['A', ...unchanged, 'Z']),
            modifiedText: _text(<String>['A2', ...unchanged, 'Z2']),
            hideUnchangedRegions: true,
            scrollState: scroll,
          ),
          height: 900,
        ),
      );
      await tester.pump();

      // 1 change + 3 context + band + 3 context + 1 change.
      expect(find.text('34 hidden lines'), findsNWidgets(2));
      expect(_projectedRows(tester, 0), 9);
      expect(_projectedRows(tester, 1), 9);

      // Clicking the top strip reveals 20 lines (default revealLineCount) above
      // the band; the remaining 14 stay hidden and the context below is intact.
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-1')),
      );
      await tester.pump();
      expect(find.text('34 hidden lines'), findsNothing);
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(_projectedRows(tester, 0), 29);
      expect(_projectedRows(tester, 1), 29);
      expect(
        _viewContent(tester, 0, 2),
        'u1',
        reason: 'top context before the hidden run is kept',
      );
      expect(_viewContent(tester, 0, 8), 'u7');
      // View row 25 is the first context row after the band; the old renderer's
      // display row 26 included the band row itself.
      expect(
        _viewContent(tester, 0, 25),
        'u38',
        reason: 'bottom context after the band is kept',
      );
      expect(_viewContent(tester, 1, 8), 'u7');
      final Rect originalBand = tester.getRect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
      );
      final Rect modifiedBand = tester.getRect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-modified')),
      );
      expect(originalBand.top, modifiedBand.top);
      expect(scroll.scrollTop, 0);

      // The bottom strip consumes the remaining 14 lines and unfolds fully.
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-below-original-1')),
      );
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      expect(_projectedRows(tester, 0), 42);
      expect(_projectedRows(tester, 1), 42);
      // `_runWithLowerScrollAnchor`: revealing below keeps content below the
      // region steady by scrolling down by the number of inserted rows.
      expect(scroll.scrollTop, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revealLineCount controls each partial step and the band still unfolds all',
    (WidgetTester tester) async {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 40; i++) 'u$i',
      ];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(<String>['A', ...unchanged, 'Z']),
            modifiedText: _text(<String>['A2', ...unchanged, 'Z2']),
            hideUnchangedRegions: true,
            revealLineCount: 5,
          ),
          height: 900,
        ),
      );
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-1')),
      );
      await tester.pump();
      expect(find.text('29 hidden lines'), findsNWidgets(2));
      expect(_projectedRows(tester, 0), 14);

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-1')),
      );
      await tester.pump();
      expect(find.text('24 hidden lines'), findsNWidgets(2));
      expect(_projectedRows(tester, 0), 19);

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-below-original-1')),
      );
      await tester.pump();
      expect(find.text('19 hidden lines'), findsNWidgets(2));
      expect(_projectedRows(tester, 0), 24);

      // The centre of the band keeps the existing unfold-everything behavior.
      await tester.tap(find.text('19 hidden lines').first);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      expect(_projectedRows(tester, 0), 42);
      expect(_projectedRows(tester, 1), 42);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unified rendering supports partial top/bottom reveal', (
    WidgetTester tester,
  ) async {
    final List<String> unchanged = <String>[
      for (int i = 1; i <= 40; i++) 'u$i',
    ];
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(<String>['A', ...unchanged, 'Z']),
          modifiedText: _text(<String>['A2', ...unchanged, 'Z2']),
          hideUnchangedRegions: true,
          renderSideBySide: false,
        ),
        height: 900,
      ),
    );
    await tester.pump();

    // The inline layout renders the real modified document (42 lines) with the
    // hidden unchanged region removed (`setHiddenAreas`) and one band view zone:
    // 42 - 34 visible rows + 1 band.
    expect(find.text('34 hidden lines'), findsOneWidget);
    expect(_projectedRows(tester, 0), 9);

    await tester.tap(
      find.byKey(const ValueKey<String>('diff-reveal-above-unified-1')),
    );
    await tester.pump();
    expect(find.text('14 hidden lines'), findsOneWidget);
    expect(_projectedRows(tester, 0), 29);

    await tester.tap(
      find.byKey(const ValueKey<String>('diff-reveal-below-unified-1')),
    );
    await tester.pump();
    expect(find.textContaining('hidden lines'), findsNothing);
    expect(_projectedRows(tester, 0), 42);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bands, labels and overview ruler follow the resolved diff theme',
    (WidgetTester tester) async {
      final List<String> original = <String>[
        'A',
        for (int i = 0; i < 22; i++) 'same',
        'Z',
      ];
      final List<String> modified = <String>[
        'A2',
        for (int i = 0; i < 22; i++) 'same',
        'Z2',
      ];
      Future<void> pump({
        SemiCodeTheme? theme,
        SemiDiffTheme? diffTheme,
      }) async {
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text(original),
              modifiedText: _text(modified),
              hideUnchangedRegions: true,
              theme: theme ?? SemiCodeTheme.vs,
              diffTheme: diffTheme,
            ),
          ),
        );
        await tester.pump();
      }

      Color bandColor(String side) {
        final Container container = tester.widget<Container>(
          find.byKey(ValueKey<String>('diff-unchanged-band-$side')),
        );
        return (container.decoration! as BoxDecoration).color!;
      }

      Color labelColor() =>
          tester.widget<Text>(find.text('16 hidden lines').first).style!.color!;

      DiffOverviewRuler ruler() =>
          tester.widget<DiffOverviewRuler>(find.byType(DiffOverviewRuler));

      // Default `vs`: resolved upstream defaults — sideBar.background for the
      // band, `foreground` (#616161) for the label, and overview marks derived
      // from the inserted/removed text colours (alpha * 2).
      await pump();
      expect(bandColor('original'), const Color(0xFFF3F3F3));
      expect(bandColor('modified'), const Color(0xFFF3F3F3));
      expect(labelColor(), const Color(0xFF616161));
      expect(ruler().theme.overviewInserted, const Color(0x809CCC2C));
      expect(ruler().theme.overviewRemoved, const Color(0x66FF0000));

      // `vs-dark`: #252526 band, #CCCCCC label.
      await pump(theme: SemiCodeTheme.vsDark);
      expect(bandColor('original'), const Color(0xFF252526));
      expect(labelColor(), const Color(0xFFCCCCCC));
      expect(ruler().theme.overviewInserted, const Color(0x669CCC2C));
      expect(ruler().theme.overviewRemoved, const Color(0x66FF0000));

      // An explicit diffTheme wins over the editor theme's resolved colours.
      const SemiDiffTheme custom = SemiDiffTheme(
        insertedLine: Color(0x11000001),
        removedLine: Color(0x11000002),
        insertedText: Color(0x11000003),
        removedText: Color(0x11000004),
        diagonalFill: Color(0x11000005),
        gutterInserted: Color(0x11000006),
        gutterRemoved: Color(0x11000007),
        unchangedRegionBackground: Color(0xFF010203),
        unchangedRegionForeground: Color(0xFF040506),
        unchangedRegionShadow: Color(0xFF040506),
        overviewInserted: Color(0xFF070809),
        overviewRemoved: Color(0xFF0A0B0C),
        border: Color(0xFF0D0E0F),
      );
      await pump(theme: SemiCodeTheme.vsDark, diffTheme: custom);
      expect(bandColor('original'), const Color(0xFF010203));
      expect(labelColor(), const Color(0xFF040506));
      expect(ruler().theme.overviewInserted, const Color(0xFF070809));
      expect(ruler().theme.overviewRemoved, const Color(0xFF0A0B0C));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('HC themes paint diffEditor.*TextBorder outlines', (
    WidgetTester tester,
  ) async {
    Future<void> pump(SemiCodeTheme theme) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'foo bar',
            modifiedText: 'foo baz',
            theme: theme,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
    }

    List<MonacoEditorView> views() => tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();

    List<EditorDecoration> borders(MonacoEditorView view) => view.decorations
        .where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.bracketMatch,
        )
        .toList();

    // vs has no text-border colours: the line/inline decorations only.
    await pump(SemiCodeTheme.vs);
    expect(borders(views()[0]), isEmpty);
    expect(borders(views()[1]), isEmpty);

    // hc-black resolves diffEditor.removedTextBorder (#FF008F) and
    // diffEditor.insertedTextBorder (#33FF2E).
    await pump(SemiCodeTheme.hcBlack);
    final List<EditorDecoration> originalBorders = borders(views()[0]);
    final List<EditorDecoration> modifiedBorders = borders(views()[1]);
    expect(originalBorders, isNotEmpty);
    expect(modifiedBorders, isNotEmpty);
    expect(
      originalBorders.every(
        (EditorDecoration d) => d.borderColor == const Color(0xFFFF008F),
      ),
      isTrue,
    );
    expect(
      modifiedBorders.every(
        (EditorDecoration d) => d.borderColor == const Color(0xFF33FF2E),
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
