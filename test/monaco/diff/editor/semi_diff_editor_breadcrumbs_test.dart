import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

/// Rows one pane projects: visible model lines (`ViewModel.viewLineCount`, after
/// `ViewModel.setHiddenAreas`) plus the collapsed-band placeholder rows and the
/// alignment spacer rows (`PlaceholderViewZone` / `createFakeLinesDiv` upstream).
int _projectedRows(WidgetTester tester, int pane) {
  final MonacoEditorView view = tester
      .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
      .elementAt(pane);
  final DiffEditorPane widget = tester
      .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
      .elementAt(pane);
  final int bandRows = widget.projection.bands
      .where((DiffBandZone zone) => zone.band.hiddenLineCount > 0)
      .length;
  final int spacerRows = widget.projection.spacers
      .map(
        (DiffSpacerZone zone) =>
            (zone.heightPx / view.metrics.lineHeight).round(),
      )
      .fold<int>(0, (int sum, int rows) => sum + rows);
  return (view.viewModel?.viewLineCount ?? view.document.getLineCount()) +
      bandRows +
      spacerRows;
}

/// Content of one *view* row of a pane's inner editor (model line projected by
/// `ViewModel`, hidden areas excluded).
String _viewContent(WidgetTester tester, int pane, int viewRow) {
  final MonacoEditorView view = tester
      .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
      .elementAt(pane);
  return view.viewModel!.getLine(viewRow).content;
}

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

DocumentSymbol _symbol(
  String name, {
  required int startLine,
  required int endLine,
  String? kind,
}) {
  return DocumentSymbol(
    name: name,
    kind: kind,
    range: Range(startLine, 1, endLine, 1),
    selectionRange: Range(startLine, 1, startLine, 1),
  );
}

class _FakeSymbolProvider implements DocumentSymbolProvider {
  _FakeSymbolProvider(this.build, {this.error});

  final List<DocumentSymbol>? Function(Document document) build;
  final Object? error;
  int calls = 0;
  Document? lastDocument;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    lastDocument = model;
    if (error != null) throw error!;
    return build(model);
  }
}

/// 30 lines: line 1 and line 30 changed, lines 2..29 unchanged.
///
/// With the default context of 3, the band hides modified lines 5..26
/// (`hiddenModifiedRange == [5, 27)`, 22 lines).
List<String> _unchanged30() => <String>[
  for (int i = 2; i <= 29; i++) 'same $i',
];

List<String> _original30() => <String>['a', ..._unchanged30(), 'z'];
List<String> _modified30() => <String>['a2', ..._unchanged30(), 'z2'];

List<DocumentSymbol> _symbolsFor30() => <DocumentSymbol>[
  // Starts before the hidden range: excluded.
  _symbol('class Foo', startLine: 3, endLine: 20, kind: 'class'),
  // Starts at line 6 (inside [5,27)) and ends at line 28 (outside): included.
  _symbol('method bar', startLine: 6, endLine: 28, kind: 'method'),
  // Fully inside the hidden range: excluded.
  _symbol('method baz', startLine: 8, endLine: 15, kind: 'method'),
  // Starts at line 10, ends at the exclusive boundary 27: included.
  _symbol('method qux', startLine: 10, endLine: 27, kind: 'method'),
];

String _text(List<String> lines) => lines.join('\n');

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

  testWidgets('without a provider the band shows only its label', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('22 hidden lines'), findsNWidgets(2));
    expect(find.textContaining('method'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'diff-breadcrumb-',
            ),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a symbol provider renders hidden-region breadcrumbs', (
    WidgetTester tester,
  ) async {
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbolsFor30(),
    );
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          languageId: 'test',
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(provider.calls, 1);
    expect(provider.lastDocument, isNotNull);
    expect(provider.lastDocument!.getLineCount(), 30);
    expect(provider.lastDocument!.getLineContent(5), 'same 5');

    // Both panes show the band with the same trail.
    expect(find.text('method bar'), findsNWidgets(2));
    expect(find.text('method qux'), findsNWidgets(2));
    expect(find.text('class Foo'), findsNothing);
    expect(find.text('method baz'), findsNothing);

    // Descending range length: bar (22) before qux (17) inside a pane.
    expect(
      tester.getTopLeft(find.text('method bar').first).dx,
      lessThan(tester.getTopLeft(find.text('method qux').first).dx),
    );
    // The original pane also shows the band at the same vertical position.
    expect(
      tester.getTopLeft(find.text('method bar').first).dy,
      tester.getTopLeft(find.text('method bar').last).dy,
    );
    expect(
      find.byKey(const ValueKey<String>('diff-breadcrumb-original-1-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('diff-breadcrumb-modified-1-1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a breadcrumb reveals the hidden line from the bottom', (
    WidgetTester tester,
  ) async {
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbolsFor30(),
    );
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('22 hidden lines'), findsNWidgets(2));
    await tester.tap(
      find.byKey(const ValueKey<String>('diff-breadcrumb-modified-1-0')),
    );
    await tester.pump();

    // Upstream `showModifiedLine(..., FromBottom)`: the symbol starts at line 6,
    // the first hidden line is 5, so 21 of the 22 hidden rows become visible and
    // only line 5 stays hidden. The band stays (1 unchanged line) instead of
    // unfolding the whole run.
    expect(find.text('22 hidden lines'), findsNothing);
    expect(find.text('1 hidden lines'), findsNWidgets(2));
    expect(find.text('method bar'), findsNothing);
    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    // The panes keep rendering the 30-line model documents; the projection is
    // 4 context rows, the band placeholder and rows 5..29 (line 6..30).
    expect(views[0].document.getLineCount(), 30);
    expect(views[1].document.getLineCount(), 30);
    expect(_projectedRows(tester, 0), 30);
    expect(_projectedRows(tester, 1), 30);
    // Line 5 stays hidden (`ViewModel.setHiddenAreas`), so the projection has
    // no row for it (upstream hides the whole range, head line included).
    expect(views[1].viewModel!.hiddenAreas, contains(5));
    expect(_viewContent(tester, 1, 5), 'same 6');
    expect(_viewContent(tester, 0, 5), 'same 6');
    expect(tester.takeException(), isNull);
  });

  testWidgets('both panes query the modified hidden range, like upstream', (
    WidgetTester tester,
  ) async {
    // Inserting two lines before the unchanged run shifts the modified hidden
    // range to [7, 11) while the original one is [5, 9).
    final List<String> unchanged = <String>[
      for (int i = 1; i <= 10; i++) 'u$i',
    ];
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => <DocumentSymbol>[
        // Inside the modified hidden range [7,11): included on both panes.
        _symbol('InModified', startLine: 8, endLine: 15, kind: 'class'),
        // Only inside the original hidden range [5,9): upstream asks the
        // modified range, so this must not appear on the original pane.
        _symbol('OriginalOnly', startLine: 6, endLine: 15, kind: 'method'),
      ],
    );
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(<String>['a', ...unchanged, 'z']),
          modifiedText: _text(<String>['a2', 'x', 'y', ...unchanged, 'z2']),
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('4 hidden lines'), findsNWidgets(2));
    expect(find.text('InModified'), findsNWidgets(2));
    expect(find.text('OriginalOnly'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tapping a deep breadcrumb reveals just enough rows and shows the line',
    (WidgetTester tester) async {
      final List<String> unchanged = <String>[
        for (int i = 2; i <= 119; i++) 'same $i',
      ];
      final List<String> original = <String>['a', ...unchanged, 'z'];
      final List<String> modified = <String>['a2', ...unchanged, 'z2'];
      final EditorScrollState scroll = EditorScrollState();
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => <DocumentSymbol>[
          _symbol('deepFeature', startLine: 100, endLine: 120, kind: 'class'),
        ],
      );

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(original),
            modifiedText: _text(modified),
            hideUnchangedRegions: true,
            scrollState: scroll,
            symbolProvider: provider,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(scroll.scrollTop, 0);
      // Hidden rows: lines 5..116 -> 112 hidden lines.
      expect(find.text('112 hidden lines'), findsNWidgets(2));

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-breadcrumb-modified-1-0')),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Hidden window is [5, 117) (112 rows). `deepFeature` starts at line 100:
      // rows 100..116 (17 rows) are revealed, rows 5..99 (95 rows) stay hidden.
      expect(find.text('112 hidden lines'), findsNothing);
      expect(find.text('95 hidden lines'), findsNWidgets(2));
      // 4 context rows + the band placeholder + rows 99..119: target line 100
      // is view row 5.
      expect(_projectedRows(tester, 0), 26);
      expect(_projectedRows(tester, 1), 26);
      expect(_viewContent(tester, 0, 5), 'same 100');
      expect(_viewContent(tester, 1, 5), 'same 100');
      // Upstream only changes the hidden areas here; the revealed line sits
      // right below the band, already inside the viewport, so the shared scroll
      // offset stays put.
      expect(scroll.scrollTop, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping an original-pane breadcrumb uses the modified hidden line, like upstream',
    (WidgetTester tester) async {
      // Deleting two lines before the run shifts the modified hidden range:
      // rows 6..23 are original lines 7..24 and modified lines 5..22.
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 24; i++) 'u$i',
      ];
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            // Starts inside the modified hidden range [5, 23) at line 8 and
            // ends past it.
            _symbol('Shifted', startLine: 8, endLine: 26, kind: 'class'),
          ]);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(<String>['a', 'D1', 'D2', ...unchanged, 'z']),
            modifiedText: _text(<String>['a2', ...unchanged, 'z2']),
            hideUnchangedRegions: true,
            scrollState: scroll,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('18 hidden lines'), findsNWidgets(2));
      expect(find.text('Shifted'), findsNWidgets(2));

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-breadcrumb-original-3-0')),
      );
      await tester.pump();

      // Upstream's original-pane overlay calls the same
      // `ensureModifiedLineIsVisible(item.startLineNumber, FromBottom)` as the
      // modified pane: it uses the modified line 8, not a mapped original line,
      // and it never scrolls. Modified line 8 is u7 at row 9 in the aligned
      // rows; revealing from the bottom leaves rows 6..8 hidden (3 rows), so
      // the original fold is lines 7..9 ([6, 9)) and the modified fold is lines
      // 5..7 ([4, 7)).
      expect(find.text('3 hidden lines'), findsNWidgets(2));
      expect(scroll.scrollTop, 0);
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      // 6 rows before the band + band + rows 9..27.
      expect(_projectedRows(tester, 0), 26);
      expect(_projectedRows(tester, 1), 26);
      // The two deleted lines pad the modified pane with a 2-line alignment
      // spacer view zone (`createFakeLinesDiv` upstream), so u7 lands on the
      // same physical row on both panes: original view row 7 (no spacers) and
      // modified view row 5 plus the 2 spacer rows.
      final List<ViewZoneSpec> spacers = views[1].viewZoneController!.zones
          .where((ViewZoneSpec zone) => zone.kind == ViewZoneKind.diffSpacer)
          .toList();
      expect(spacers, hasLength(1));
      expect(spacers.single.heightInPx, 2 * views[1].metrics.lineHeight);
      expect(_viewContent(tester, 0, 7), 'u7');
      expect(_viewContent(tester, 1, 5), 'u7');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a directly supplied source works without a provider', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolBreadcrumbsSource source =
        DocumentSymbolBreadcrumbsSource(_symbolsFor30());
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          hideUnchangedRegions: true,
          breadcrumbsSource: source,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('method bar'), findsNWidgets(2));
    expect(find.text('method qux'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a document-symbol service feeds the breadcrumbs', (
    WidgetTester tester,
  ) async {
    final LanguageFeatureRegistry<DocumentSymbolProvider> registry =
        LanguageFeatureRegistry<DocumentSymbolProvider>();
    registry.register(
      selector: const LanguageSelector.language('test'),
      provider: _FakeSymbolProvider((Document document) => _symbolsFor30()),
    );
    final DocumentSymbolService service = DocumentSymbolService(registry);

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          languageId: 'test',
          hideUnchangedRegions: true,
          symbolService: service,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('method bar'), findsNWidgets(2));
    expect(find.text('method qux'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty provider result and provider failure show no trail', (
    WidgetTester tester,
  ) async {
    Future<void> pumpProvider(_FakeSymbolProvider provider) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            hideUnchangedRegions: true,
            symbolProvider: provider,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('22 hidden lines'), findsNWidgets(2));
      expect(find.text('method bar'), findsNothing);
      expect(tester.takeException(), isNull);
    }

    await pumpProvider(_FakeSymbolProvider((Document document) => null));
    await pumpProvider(
      _FakeSymbolProvider((Document document) => const <DocumentSymbol>[]),
    );
    await pumpProvider(
      _FakeSymbolProvider(
        (Document document) => null,
        error: StateError('symbol provider failed'),
      ),
    );
  });

  testWidgets('unified rendering shows the breadcrumb trail once', (
    WidgetTester tester,
  ) async {
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbolsFor30(),
    );
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(_original30()),
          modifiedText: _text(_modified30()),
          hideUnchangedRegions: true,
          renderSideBySide: false,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('22 hidden lines'), findsOneWidget);
    expect(find.text('method bar'), findsOneWidget);
    expect(find.text('method qux'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-breadcrumb-unified-2-0')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'band breadcrumbs render symbol kind codicons and degrade when unmapped',
    (WidgetTester tester) async {
      // All four start inside the hidden modified range [5, 27) and end
      // outside it, so all four appear on both bands.
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('knownClass', startLine: 6, endLine: 29, kind: 'class'),
            _symbol('unknownKind', startLine: 7, endLine: 28, kind: 'mystery'),
            _symbol('knownMethod', startLine: 10, endLine: 27, kind: 'method'),
            _symbol('noKind', startLine: 11, endLine: 27),
          ]);

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      for (final String side in <String>['original', 'modified']) {
        // Ordered by range length: class (23), mystery (21), method (17),
        // no kind (16).
        final CodiconIcon classIcon = tester.widget<CodiconIcon>(
          find.byKey(ValueKey<String>('diff-breadcrumb-icon-$side-1-0')),
        );
        expect(classIcon.icon, Codicon.byName('symbol-class'));
        final CodiconIcon methodIcon = tester.widget<CodiconIcon>(
          find.byKey(ValueKey<String>('diff-breadcrumb-icon-$side-1-2')),
        );
        expect(methodIcon.icon, Codicon.byName('symbol-method'));
        // Unknown kind and missing kind keep the text label but no icon.
        expect(
          find.byKey(ValueKey<String>('diff-breadcrumb-icon-$side-1-1')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey<String>('diff-breadcrumb-icon-$side-1-3')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey<String>('diff-breadcrumb-$side-1-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('diff-breadcrumb-$side-1-3')),
          findsOneWidget,
        );
      }
      expect(find.text('unknownKind'), findsNWidgets(2));
      expect(find.text('noKind'), findsNWidgets(2));
      // Upstream draws a chevron-right codicon between items: 3 per band.
      expect(
        find.byWidgetPredicate(
          (Widget widget) =>
              widget is CodiconIcon &&
              widget.icon == Codicon.byName('chevron-right'),
        ),
        findsNWidgets(6),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a partial reveal shrinks the band and its breadcrumb query range',
    (WidgetTester tester) async {
      // Hidden range is [5, 27): bar starts at 6, deep starts at 12.
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('method bar', startLine: 6, endLine: 28, kind: 'method'),
            _symbol('method deep', startLine: 12, endLine: 28, kind: 'method'),
          ]);

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            hideUnchangedRegions: true,
            revealLineCount: 5,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('22 hidden lines'), findsNWidgets(2));
      expect(find.text('method bar'), findsNWidgets(2));
      expect(find.text('method deep'), findsNWidgets(2));

      // Reveal 5 lines from the top: the hidden range becomes [10, 27), so the
      // symbol starting at 6 is no longer hidden and drops out of the trail.
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-1')),
      );
      await tester.pump();
      expect(find.text('17 hidden lines'), findsNWidgets(2));
      expect(find.text('method bar'), findsNothing);
      expect(find.text('method deep'), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey<String>('diff-breadcrumb-icon-original-1-0')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a breadcrumb click never scrolls, even at the viewport bottom edge',
    (WidgetTester tester) async {
      // 30 changed rows, then 60 unchanged rows, then one changed row: the
      // unchanged run sits at rows 31..90. Context 3 keeps rows 31..33 and
      // 88..90 visible, so hidden rows are 34..87 (`u4`..`u57`) and the band is
      // display row 34. The hidden modified range is [34, 88).
      final List<String> original = <String>[
        for (int i = 0; i < 30; i++) 'orig$i',
        for (int i = 1; i <= 60; i++) 'u$i',
        'z',
      ];
      final List<String> modified = <String>[
        for (int i = 0; i < 30; i++) 'mod$i',
        for (int i = 1; i <= 60; i++) 'u$i',
        'z2',
      ];
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            // Modified line 35 (`u5`) starts inside [34, 88) and ends outside.
            _symbol('deep', startLine: 35, endLine: 92, kind: 'class'),
          ]);

      Widget build(double height) => _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          hideUnchangedRegions: true,
          scrollState: scroll,
          breadcrumbsSource: source,
        ),
        height: height,
      );

      // Measure the row height and the pane's top offset (the navigation bar)
      // on a tall surface, then shrink the host so the band is visible at the
      // very bottom while the row directly below it is outside the viewport.
      await tester.pumpWidget(build(1200));
      await tester.pump();
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView).first,
      );
      final double lineHeight = view.metrics.lineHeight;
      final double paneTop = tester
          .getRect(find.byType(MonacoEditorView).first)
          .top;
      const int bandRowIndex = 33;
      final double bandTop = bandRowIndex * lineHeight;
      await tester.pumpWidget(build(paneTop + bandTop + lineHeight * 0.75));
      await tester.pump();

      expect(scroll.scrollTop, 0);
      expect(find.text('54 hidden lines'), findsNWidgets(2));
      expect(find.text('deep'), findsNWidgets(2));

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-breadcrumb-original-30-0')),
      );
      await tester.pump();
      await tester.pump();

      // `k = 35 - 34 = 1`: only the first hidden row (`u4`) stays hidden, so
      // `u5` is revealed directly below the band. Upstream only changes hidden
      // areas; a reveal-into-view implementation would scroll down by roughly
      // one row here, while the shared offset must stay 0.
      expect(find.text('54 hidden lines'), findsNothing);
      expect(find.text('1 hidden lines'), findsNWidgets(2));
      expect(scroll.scrollTop, 0);
      expect(tester.takeException(), isNull);
    },
  );

  group('global breadcrumb source factory (setBreadcrumbsSourceFactory)', () {
    tearDown(() => setBreadcrumbsSourceFactory(null));

    testWidgets('factory supplies the breadcrumbs when no per-widget source', (
      WidgetTester tester,
    ) async {
      int calls = 0;
      Document? receivedDocument;
      String? receivedLanguageId;
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        calls++;
        receivedDocument = document;
        receivedLanguageId = languageId;
        return DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          _symbol('method factory', startLine: 6, endLine: 28, kind: 'method'),
        ]);
      });

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            languageId: 'test',
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(calls, 1);
      expect(receivedDocument, isNotNull);
      expect(receivedDocument!.getLineCount(), 30);
      expect(receivedLanguageId, 'test');
      expect(find.text('method factory'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('clearing the factory removes the trail after re-resolve', (
      WidgetTester tester,
    ) async {
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        return DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          _symbol('method factory', startLine: 6, endLine: 28, kind: 'method'),
        ]);
      });

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            languageId: 'test',
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('method factory'), findsNWidgets(2));

      setBreadcrumbsSourceFactory(null);
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('method factory'), findsNothing);
      expect(find.text('22 hidden lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a per-widget source takes precedence over the global factory',
      (WidgetTester tester) async {
        int calls = 0;
        setBreadcrumbsSourceFactory((Document document, String languageId) {
          calls++;
          return DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol(
              'method factory',
              startLine: 6,
              endLine: 28,
              kind: 'method',
            ),
          ]);
        });
        final DocumentSymbolBreadcrumbsSource explicit =
            DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
              _symbol(
                'method explicit',
                startLine: 6,
                endLine: 28,
                kind: 'method',
              ),
            ]);

        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text(_original30()),
              modifiedText: _text(_modified30()),
              languageId: 'test',
              hideUnchangedRegions: true,
              breadcrumbsSource: explicit,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(calls, 0);
        expect(find.text('method explicit'), findsNWidgets(2));
        expect(find.text('method factory'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('registering the factory after mount refreshes the editor', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text(_original30()),
            modifiedText: _text(_modified30()),
            languageId: 'test',
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('22 hidden lines'), findsNWidgets(2));
      expect(find.text('method factory'), findsNothing);

      // Upstream's `_breadcrumbsSourceFactory` is observable: registering it
      // after the editor mounted re-creates the source.
      setBreadcrumbsSourceFactory(
        (Document document, String languageId) =>
            DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
              _symbol(
                'method factory',
                startLine: 6,
                endLine: 28,
                kind: 'method',
              ),
            ]),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('method factory'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a per-widget provider takes precedence over the global factory',
      (WidgetTester tester) async {
        int factoryCalls = 0;
        setBreadcrumbsSourceFactory((Document document, String languageId) {
          factoryCalls++;
          return DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol(
              'method factory',
              startLine: 6,
              endLine: 28,
              kind: 'method',
            ),
          ]);
        });
        final _FakeSymbolProvider provider = _FakeSymbolProvider(
          (Document document) => <DocumentSymbol>[
            _symbol(
              'method provider',
              startLine: 6,
              endLine: 28,
              kind: 'method',
            ),
          ],
        );

        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text(_original30()),
              modifiedText: _text(_modified30()),
              languageId: 'test',
              hideUnchangedRegions: true,
              symbolProvider: provider,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(factoryCalls, 0);
        expect(find.text('method provider'), findsNWidgets(2));
        expect(find.text('method factory'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
