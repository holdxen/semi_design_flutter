import 'package:flutter/services.dart' show SystemMouseCursors;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 800, height: 400, child: child),
    ),
  ),
);

String _text(List<String> lines) => lines.join('\n');

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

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
    final List<DiffPane> panes = tester
        .widgetList<DiffPane>(find.byType(DiffPane))
        .toList();
    expect(panes, hasLength(2));

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views, hasLength(2));
    expect(identical(views[0].scrollState, scroll), isTrue);
    expect(identical(views[1].scrollState, scroll), isTrue);
    expect(
      views[0].document.getLineCount(),
      views[1].document.getLineCount(),
      reason: 'both panes render the same number of display rows',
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
    expect(views[0].document.getLineCount(), 3);
    expect(views[1].document.getLineCount(), 3);
    // The original's middle display row is the empty alignment spacer.
    expect(views[0].document.getLineContent(2), '');
    expect(views[1].document.getLineContent(2), 'b');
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
    final Finder labels = find.text('16 unchanged lines');
    expect(labels, findsNWidgets(2));

    final Finder originalChevron = find.byKey(
      const ValueKey<String>('diff-unchanged-chevron-original'),
    );
    final Finder modifiedChevron = find.byKey(
      const ValueKey<String>('diff-unchanged-chevron-modified'),
    );
    expect(originalChevron, findsOneWidget);
    expect(modifiedChevron, findsOneWidget);
    // The chevron is painted in a square the same height as the label and
    // shares its centre, instead of relying on the '⌄' glyph's baseline.
    expect(tester.getSize(originalChevron), const Size(12, 12));
    expect(
      tester.getCenter(originalChevron).dy,
      tester.getCenter(labels.first).dy,
    );
    expect(
      tester.getCenter(modifiedChevron).dy,
      tester.getCenter(labels.last).dy,
    );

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
    expect(originalBand.left, 0);
    expect(modifiedBand.left, greaterThan(0));
    expect(
      originalBand.right,
      lessThanOrEqualTo(modifiedBand.left),
      reason: 'each band stays inside its own pane',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(labels.first);
    await tester.pump();

    expect(find.textContaining('unchanged lines'), findsNothing);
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
            of: find.byType(DiffPane).first,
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

    expect(find.byType(DiffPane), findsOneWidget);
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
}
