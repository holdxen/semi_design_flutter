import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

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
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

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

    expect(find.text('22 unchanged lines'), findsNWidgets(2));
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

  testWidgets('tapping a breadcrumb expands the hidden region', (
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

    expect(find.text('22 unchanged lines'), findsNWidgets(2));
    await tester.tap(
      find.byKey(const ValueKey<String>('diff-breadcrumb-modified-1-0')),
    );
    await tester.pump();

    expect(find.text('22 unchanged lines'), findsNothing);
    expect(find.text('method bar'), findsNothing);
    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views[0].document.getLineCount(), 30);
    expect(views[1].document.getLineCount(), 30);
    expect(views[1].document.getLineContent(6), 'same 6');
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

    expect(find.text('4 unchanged lines'), findsNWidgets(2));
    expect(find.text('InModified'), findsNWidgets(2));
    expect(find.text('OriginalOnly'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a deep breadcrumb expands and reveals its hidden line', (
    WidgetTester tester,
  ) async {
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
    expect(find.text('112 unchanged lines'), findsNWidgets(2));

    await tester.tap(
      find.byKey(const ValueKey<String>('diff-breadcrumb-modified-1-0')),
    );
    await tester.pump();
    // Post-frame reveal runs after the expanded layout is measured.
    await tester.pump();
    await tester.pump();

    expect(find.text('112 unchanged lines'), findsNothing);
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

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
      expect(find.text('22 unchanged lines'), findsNWidgets(2));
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

    expect(find.text('22 unchanged lines'), findsOneWidget);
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
      expect(find.text('22 unchanged lines'), findsNWidgets(2));
      expect(find.text('method bar'), findsNWidgets(2));
      expect(find.text('method deep'), findsNWidgets(2));

      // Reveal 5 lines from the top: the hidden range becomes [10, 27), so the
      // symbol starting at 6 is no longer hidden and drops out of the trail.
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-1')),
      );
      await tester.pump();
      expect(find.text('17 unchanged lines'), findsNWidgets(2));
      expect(find.text('method bar'), findsNothing);
      expect(find.text('method deep'), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey<String>('diff-breadcrumb-icon-original-1-0')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
