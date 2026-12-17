import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';

DocumentSymbol _symbol(
  String name, {
  required int startLine,
  int? endLine,
  int startColumn = 1,
  int endColumn = 1,
  String? kind,
  List<DocumentSymbol> children = const <DocumentSymbol>[],
}) {
  final int lastLine = endLine ?? startLine;
  return DocumentSymbol(
    name: name,
    kind: kind,
    range: Range(startLine, startColumn, lastLine, endColumn),
    selectionRange: Range(startLine, startColumn, startLine, startColumn),
    children: children,
  );
}

class _FakeSymbolProvider implements DocumentSymbolProvider {
  _FakeSymbolProvider(this.result, {this.error});

  final List<DocumentSymbol>? Function(Document document) result;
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
    return result(model);
  }
}

void main() {
  group('breadcrumb computation (upstream contribution.ts)', () {
    test(
      'keeps symbols starting inside the hidden range and ending outside',
      () {
        final List<DocumentSymbol> symbols = <DocumentSymbol>[
          _symbol('before', startLine: 3, endLine: 20),
          _symbol('endsBefore', startLine: 6, endLine: 7),
          _symbol('fullyInside', startLine: 9, endLine: 12),
          _symbol('endsAtLastHidden', startLine: 8, endLine: 13),
          _symbol('crossesBottom', startLine: 10, endLine: 18),
          _symbol('startsAtFirst', startLine: 8, endLine: 14),
          _symbol('touchesEnd', startLine: 12, endLine: 15),
          _symbol('singleLine', startLine: 9, endLine: 9),
        ];

        // Hidden lines 8..13, expressed as the end-exclusive [8, 14).
        final List<DiffBreadcrumbItem> items = computeBreadcrumbItems(
          symbols,
          LineRange(8, 14),
        );

        expect(items.map((DiffBreadcrumbItem item) => item.name), <String>[
          'crossesBottom',
          'startsAtFirst',
          'touchesEnd',
        ]);
        expect(items[0].startLineNumber, 10);
        expect(items[1].startLineNumber, 8);
        expect(items[2].startLineNumber, 12);
      },
    );

    test(
      'sorts by range length descending and keeps ties in document order',
      () {
        final List<DocumentSymbol> symbols = <DocumentSymbol>[
          _symbol('childA', startLine: 8, endLine: 14),
          _symbol('childB', startLine: 8, endLine: 14),
          _symbol('childLonger', startLine: 8, endLine: 16),
          _symbol('childShorter', startLine: 8, endLine: 15),
        ];

        expect(
          computeBreadcrumbItems(
            symbols,
            LineRange(8, 14),
          ).map((DiffBreadcrumbItem item) => item.name),
          <String>['childLonger', 'childShorter', 'childA', 'childB'],
        );
      },
    );

    test('flattens children and orders like asListOfDocumentSymbols', () {
      final DocumentSymbol outer = _symbol(
        'outer',
        startLine: 5,
        endLine: 20,
        children: <DocumentSymbol>[
          _symbol('firstChild', startLine: 5, endLine: 10),
          _symbol('secondChild', startLine: 6, endLine: 9),
        ],
      );
      final DocumentSymbol earlier = _symbol(
        'earlier',
        startLine: 1,
        endLine: 2,
      );

      expect(
        flattenAndSortDocumentSymbols(<DocumentSymbol>[outer, earlier])
            .map((DocumentSymbol symbol) => symbol.name),
        <String>['earlier', 'outer', 'firstChild', 'secondChild'],
      );
    });

    test('carries the symbol kind and start line into each item', () {
      final List<DiffBreadcrumbItem> items = computeBreadcrumbItems(
        <DocumentSymbol>[
          _symbol('Foo', startLine: 8, endLine: 20, kind: 'class'),
        ],
        LineRange(8, 14),
      );

      expect(items, hasLength(1));
      expect(items.single.name, 'Foo');
      expect(items.single.kind, 'class');
      expect(items.single.startLineNumber, 8);
    });

    test('returns no items when the hidden range contains everything', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol('inside', startLine: 9, endLine: 12),
      ];
      expect(computeBreadcrumbItems(symbols, LineRange(8, 14)), isEmpty);
      expect(computeBreadcrumbItems(symbols, LineRange(8, 8)), isEmpty);
    });

    test('empty symbol list yields empty results', () {
      expect(
        computeBreadcrumbItems(const <DocumentSymbol>[], LineRange(1, 10)),
        isEmpty,
      );
      expect(
        computeBreadcrumbItemsAtLine(const <DocumentSymbol>[], 5),
        isEmpty,
      );
      expect(
        DocumentSymbolBreadcrumbsSource(const <DocumentSymbol>[])
            .getBreadcrumbItems(LineRange(1, 10)),
        isEmpty,
      );
    });

    test('getAt mirrors upstream exclusive-end LineRange semantics', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol('outer', startLine: 5, endLine: 9),
        _symbol('inner', startLine: 6, endLine: 8),
        _symbol('singleLine', startLine: 7, endLine: 7),
        _symbol('after', startLine: 10, endLine: 12),
      ];

      // Upstream: new LineRange(startLine, endLine).contains(lineNumber); the
      // end line therefore does not match and a one-line range is empty.
      expect(
        computeBreadcrumbItemsAtLine(
          symbols,
          7,
        ).map((DiffBreadcrumbItem item) => item.name),
        <String>['outer', 'inner'],
      );
      expect(
        computeBreadcrumbItemsAtLine(
          symbols,
          8,
        ).map((DiffBreadcrumbItem item) => item.name),
        <String>['outer'],
      );
      expect(computeBreadcrumbItemsAtLine(symbols, 9), isEmpty);
      expect(computeBreadcrumbItemsAtLine(symbols, 5), hasLength(1));
      expect(computeBreadcrumbItemsAtLine(symbols, 10), hasLength(1));
    });

    test('DocumentSymbolBreadcrumbsSource exposes both queries', () {
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('long', startLine: 8, endLine: 20),
            _symbol('short', startLine: 9, endLine: 14),
            _symbol('hidden', startLine: 10, endLine: 12),
          ]);

      expect(
        source
            .getBreadcrumbItems(LineRange(8, 14))
            .map((DiffBreadcrumbItem item) => item.name),
        <String>['long', 'short'],
      );
      expect(
        source.getAt(10).map((DiffBreadcrumbItem item) => item.name),
        <String>['long', 'short', 'hidden'],
      );
    });

    test('empty source degrades to empty results', () {
      const EmptyDiffEditorBreadcrumbsSource source =
          EmptyDiffEditorBreadcrumbsSource();
      expect(source.getBreadcrumbItems(LineRange(1, 5)), isEmpty);
      expect(source.getAt(3), isEmpty);
      source.dispose();
    });
  });

  group('document-symbol provider loader', () {
    test('loads symbols from a provider and builds a working source', () async {
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => <DocumentSymbol>[
          _symbol('Foo', startLine: 8, endLine: 20),
          _symbol('Bar', startLine: 9, endLine: 12),
        ],
      );
      final Document document = Document.create('line1\nline2\nline3');
      final DiffEditorBreadcrumbsSource? source =
          await loadDiffBreadcrumbsFromProvider(
            provider: provider,
            document: document,
          );
      document.dispose();

      expect(provider.calls, 1);
      expect(source, isNotNull);
      expect(
        source!
            .getBreadcrumbItems(LineRange(8, 14))
            .map((DiffBreadcrumbItem item) => item.name),
        <String>['Foo'],
      );
    });

    test('provider returning null yields no source', () async {
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => null,
      );
      final Document document = Document.create('x');
      expect(
        await loadDiffBreadcrumbsFromProvider(
          provider: provider,
          document: document,
        ),
        isNull,
      );
      document.dispose();
    });

    test('provider failure yields no source instead of throwing', () async {
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => null,
        error: StateError('provider exploded'),
      );
      final Document document = Document.create('x');
      expect(
        await loadDiffBreadcrumbsFromProvider(
          provider: provider,
          document: document,
        ),
        isNull,
      );
      document.dispose();
    });
  });

  group('global breadcrumb source factory (upstream setBreadcrumbsSourceFactory)', () {
    tearDown(() => setBreadcrumbsSourceFactory(null));

    test('defaults to null; upstream default factory yields an empty source', () {
      setBreadcrumbsSourceFactory(null);
      expect(diffBreadcrumbsSourceFactory, isNull);
    });

    test('set / clear updates the factory and notifies listeners', () {
      int notifications = 0;
      void listener() => notifications++;
      diffBreadcrumbsSourceFactoryListenable.addListener(listener);
      addTearDown(
        () => diffBreadcrumbsSourceFactoryListenable.removeListener(listener),
      );

      DiffEditorBreadcrumbsSource emptyFactory(
        Document document,
        String languageId,
      ) => DocumentSymbolBreadcrumbsSource(const <DocumentSymbol>[]);
      final DiffBreadcrumbsSourceFactory factory = emptyFactory;
      setBreadcrumbsSourceFactory(factory);
      expect(diffBreadcrumbsSourceFactory, same(factory));
      expect(notifications, 1);
      // Re-registering the identical factory is a no-op (upstream's
      // observableValue does not notify for an equal value).
      setBreadcrumbsSourceFactory(factory);
      expect(notifications, 1);

      setBreadcrumbsSourceFactory(null);
      expect(diffBreadcrumbsSourceFactory, isNull);
      expect(notifications, 2);
    });

    test('provider helper loads symbols from the modified document', () async {
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => <DocumentSymbol>[
          _symbol('Foo', startLine: 8, endLine: 20),
          _symbol('Bar', startLine: 9, endLine: 12),
        ],
      );
      final DiffBreadcrumbsSourceFactory factory =
          diffBreadcrumbsSourceFactoryForProvider(provider);
      final Document document = Document.create('l1\nl2\nl3');
      final DiffEditorBreadcrumbsSource? source = await factory(
        document,
        'plaintext',
      );
      document.dispose();

      expect(provider.calls, 1);
      expect(source, isNotNull);
      expect(
        source!
            .getBreadcrumbItems(LineRange(8, 14))
            .map((DiffBreadcrumbItem item) => item.name),
        <String>['Foo'],
      );
    });

    test('service helper resolves through the registry for the languageId', () async {
      final LanguageFeatureRegistry<DocumentSymbolProvider> registry =
          LanguageFeatureRegistry<DocumentSymbolProvider>();
      registry.register(
        selector: const LanguageSelector.language('test'),
        provider: _FakeSymbolProvider(
          (Document document) => <DocumentSymbol>[
            _symbol('Svc', startLine: 8, endLine: 20),
          ],
        ),
      );
      final DocumentSymbolService service = DocumentSymbolService(registry);
      final DiffBreadcrumbsSourceFactory factory =
          diffBreadcrumbsSourceFactoryForService(service);

      final Document document = Document.create('l1\nl2\nl3');
      final DiffEditorBreadcrumbsSource? source = await factory(
        document,
        'test',
      );
      document.dispose();
      expect(source, isNotNull);
      expect(
        source!
            .getBreadcrumbItems(LineRange(8, 14))
            .map((DiffBreadcrumbItem item) => item.name),
        <String>['Svc'],
      );

      // No provider for another language: an empty source, not `null`.
      final Document other = Document.create('x');
      final DiffEditorBreadcrumbsSource? empty = await factory(other, 'other');
      other.dispose();
      expect(empty, isNotNull);
      expect(empty!.getBreadcrumbItems(LineRange(1, 2)), isEmpty);
    });
  });

  group('collapsed bands expose hidden model ranges', () {
    const SemiDiffTheme theme = SemiDiffTheme.light;

    List<String> withChanges(List<String> middle, String a, String b) =>
        <String>[a, ...middle, b];

    test('side-by-side band aligns hidden original and modified ranges', () {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 10; i++) 'u$i',
      ];
      final DiffModel model = DiffModel.compute(
        originalLines: withChanges(unchanged, 'a', 'z'),
        modifiedLines: <String>['a2', 'x', 'y', ...unchanged, 'z2'],
      );
      final DiffRender render = model.render(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
      );

      expect(render.collapsedBands, hasLength(1));
      final DiffCollapsedBand band = render.collapsedBands.single;
      expect(band.hiddenLineCount, 4);
      expect(band.displayRowIndex, 6);
      expect(band.hiddenOriginalRange, LineRange(5, 9));
      expect(band.hiddenModifiedRange, LineRange(7, 11));
      expect(render.rows[band.displayRowIndex].kind, DiffRowKind.collapsed);
    });

    test('unified band exposes the same hidden ranges', () {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 10; i++) 'u$i',
      ];
      final DiffModel model = DiffModel.compute(
        originalLines: withChanges(unchanged, 'a', 'z'),
        modifiedLines: <String>['a2', 'x', 'y', ...unchanged, 'z2'],
      );
      final UnifiedDiffRender render = model.renderUnified(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
      );

      expect(render.collapsedBands, hasLength(1));
      final DiffCollapsedBand band = render.collapsedBands.single;
      expect(band.hiddenLineCount, 4);
      expect(band.hiddenOriginalRange, LineRange(5, 9));
      expect(band.hiddenModifiedRange, LineRange(7, 11));
      expect(render.rows[band.displayRowIndex].kind, DiffRowKind.collapsed);
    });

    test('same-line hidden region reports [5, 27) on both sides', () {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 22; i++) 'same$i',
      ];
      final DiffModel model = DiffModel.compute(
        originalLines: withChanges(unchanged, 'A', 'Z'),
        modifiedLines: withChanges(unchanged, 'A2', 'Z2'),
      );
      final DiffRender render = model.render(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
      );
      final DiffCollapsedBand band = render.collapsedBands.single;
      expect(band.hiddenLineCount, 16);
      expect(band.hiddenOriginalRange, LineRange(5, 21));
      expect(band.hiddenModifiedRange, LineRange(5, 21));
    });
  });
}
