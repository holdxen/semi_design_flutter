import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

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

/// Wraps a source and records every [getBreadcrumbItems] range, so tests can
/// assert which hidden range each pane queried.
class _RecordingBreadcrumbsSource implements DiffEditorBreadcrumbsSource {
  _RecordingBreadcrumbsSource(this.delegate);

  final DiffEditorBreadcrumbsSource delegate;
  final List<LineRange> queries = <LineRange>[];

  @override
  List<DiffBreadcrumbItem> getBreadcrumbItems(LineRange startRange) {
    queries.add(startRange);
    return delegate.getBreadcrumbItems(startRange);
  }

  @override
  List<DiffBreadcrumbItem> getAt(int lineNumber) => delegate.getAt(lineNumber);

  @override
  void dispose() => delegate.dispose();
}

/// 10 lines: lines 1 and 10 changed, lines 2..9 unchanged.
///
/// EditableDiff folds the whole unchanged run: line 2 is the visible fold
/// anchor, lines 3..9 are hidden (`hiddenRange == [3, 10)`).
List<String> _original10() => <String>[
  'a',
  for (int i = 1; i <= 8; i++) 'same$i',
  'z',
];

List<String> _modified10() => <String>[
  'a2',
  for (int i = 1; i <= 8; i++) 'same$i',
  'z2',
];

List<DocumentSymbol> _symbolsFor10() => <DocumentSymbol>[
  _symbol('class A', startLine: 3, endLine: 10, kind: 'class'),
  // Fully inside the hidden range: excluded.
  _symbol('inner', startLine: 4, endLine: 7, kind: 'method'),
  // Starts inside, ends at the document's last line: included.
  _symbol('method B', startLine: 6, endLine: 10, kind: 'method'),
];

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 700, height: 300, child: child),
  ),
);

List<String> _visibleRowTexts(WidgetTester tester) => <String>[
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  ))
    row.line.text,
];

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('without a provider the fold shows no breadcrumb label', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original10().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified10().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();

    final List<String> rows = _visibleRowTexts(tester);
    expect(rows, contains('same1'));
    expect(rows, isNot(contains('same2')));
    expect(rows, isNot(contains('same8')));
    expect(find.textContaining('unchanged lines'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'editable-diff-breadcrumb-',
            ),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a symbol provider renders breadcrumbs at the fold anchor', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original10().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified10().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final Document modifiedModel = modified.model;
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbolsFor10(),
    );

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(provider.calls, 1);
    expect(provider.lastDocument, same(modifiedModel));

    // Hidden lines are 3..9 => 7 hidden lines; both runs have the same range.
    expect(find.text('7 unchanged lines'), findsNWidgets(2));
    expect(find.text('class A'), findsNWidgets(2));
    expect(find.text('method B'), findsNWidgets(2));
    expect(find.text('inner'), findsNothing);
    expect(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-modified-2-1'),
      ),
      findsOneWidget,
    );
    // Descending range length: class A (7) before method B (4).
    expect(
      tester.getTopLeft(find.text('class A').first).dx,
      lessThan(tester.getTopLeft(find.text('method B').first).dx),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('clicking a breadcrumb expands only its pane', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original10().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified10().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbolsFor10(),
    );

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(_visibleRowTexts(tester), isNot(contains('same2')));
    expect(find.text('class A'), findsNWidgets(2));

    await tester.tap(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
      ),
    );
    await tester.pump();
    await tester.pump();

    final List<String> rows = _visibleRowTexts(tester);
    // The original pane unfolded lines 3..9; the modified pane stayed folded.
    expect(rows.where((String text) => text == 'same2'), hasLength(1));
    expect(rows, contains('same8'));
    expect(find.text('class A'), findsOneWidget);
    expect(find.text('7 unchanged lines'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-modified-2-0'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a deep breadcrumb expands and reveals its hidden line', (
    WidgetTester tester,
  ) async {
    final List<String> unchanged = <String>[
      for (int i = 2; i <= 39; i++) 'same $i',
    ];
    final MonacoEditorController original = MonacoEditorController(
      text: <String>['a', ...unchanged, 'z'].join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: <String>['a2', ...unchanged, 'z2'].join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final EditorScrollState scroll = EditorScrollState();
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => <DocumentSymbol>[
        _symbol('deepFeature', startLine: 20, endLine: 45, kind: 'class'),
      ],
    );

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          scrollState: scroll,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(scroll.scrollTop, 0);
    // Fold anchor line 2, hidden lines 3..39 => 37 hidden lines.
    expect(find.text('37 unchanged lines'), findsNWidgets(2));

    await tester.tap(
      find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('37 unchanged lines'), findsOneWidget);
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a document-symbol service feeds the breadcrumbs', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original10().join('\n'),
      languageId: 'test',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified10().join('\n'),
      languageId: 'test',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final LanguageFeatureRegistry<DocumentSymbolProvider> registry =
        LanguageFeatureRegistry<DocumentSymbolProvider>();
    registry.register(
      selector: const LanguageSelector.language('test'),
      provider: _FakeSymbolProvider((Document document) => _symbolsFor10()),
    );
    final DocumentSymbolService service = DocumentSymbolService(registry);

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          symbolService: service,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('class A'), findsNWidgets(2));
    expect(find.text('method B'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty provider result and provider failure show no trail', (
    WidgetTester tester,
  ) async {
    Future<void> pumpProvider(_FakeSymbolProvider provider) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original10().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified10().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            symbolProvider: provider,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_visibleRowTexts(tester), isNot(contains('same2')));
      expect(find.text('class A'), findsNothing);
      expect(find.textContaining('unchanged lines'), findsNothing);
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

  testWidgets('aligned preview forwards the breadcrumb provider', (
    WidgetTester tester,
  ) async {
    final List<String> unchanged = <String>[
      for (int i = 2; i <= 29; i++) 'same $i',
    ];
    final MonacoEditorController original = MonacoEditorController(
      text: <String>['a', ...unchanged, 'z'].join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: <String>['a2', ...unchanged, 'z2'].join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => <DocumentSymbol>[
        _symbol('method bar', startLine: 6, endLine: 28, kind: 'method'),
        _symbol('method qux', startLine: 10, endLine: 27, kind: 'method'),
      ],
    );

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-toggle-aligned')),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(SemiDiffEditor), findsOneWidget);
    expect(find.text('22 unchanged lines'), findsNWidgets(2));
    expect(find.text('method bar'), findsNWidgets(2));
    expect(find.text('method qux'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bubble breadcrumbs render symbol kind codicons and degrade when unmapped',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original10().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified10().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('class A', startLine: 3, endLine: 10, kind: 'class'),
            _symbol('mystery', startLine: 4, endLine: 10, kind: 'mystery'),
            _symbol('no kind', startLine: 5, endLine: 10),
            _symbol('method B', startLine: 6, endLine: 10, kind: 'method'),
          ]);

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      // Four items, ordered by range length: class A (7), mystery (6),
      // no kind (5), method B (4).
      for (final String side in <String>['original', 'modified']) {
        expect(
          find.byKey(ValueKey<String>('editable-diff-breadcrumb-$side-2-0')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('editable-diff-breadcrumb-$side-2-3')),
          findsOneWidget,
        );
        final CodiconIcon classIcon = tester.widget<CodiconIcon>(
          find.byKey(
            ValueKey<String>('editable-diff-breadcrumb-icon-$side-2-0'),
          ),
        );
        expect(classIcon.icon, Codicon.byName('symbol-class'));
        final CodiconIcon methodIcon = tester.widget<CodiconIcon>(
          find.byKey(
            ValueKey<String>('editable-diff-breadcrumb-icon-$side-2-3'),
          ),
        );
        expect(methodIcon.icon, Codicon.byName('symbol-method'));
        // Unknown kind and missing kind keep the text label but no icon.
        expect(
          find.byKey(
            ValueKey<String>('editable-diff-breadcrumb-icon-$side-2-1'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(
            ValueKey<String>('editable-diff-breadcrumb-icon-$side-2-2'),
          ),
          findsNothing,
        );
      }
      expect(find.text('mystery'), findsNWidgets(2));
      expect(find.text('no kind'), findsNWidgets(2));
      // Upstream draws a chevron-right codicon between items: 3 per bubble.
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
    'the original pane queries the paired modified hidden range, like upstream',
    (WidgetTester tester) async {
      // Inserting two lines before the unchanged run shifts the modified fold
      // to hidden range [5, 14) while the original fold hides [3, 12).
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 10; i++) 'u$i',
      ];
      final MonacoEditorController original = MonacoEditorController(
        text: <String>['a', ...unchanged, 'z'].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>['a2', 'x', 'y', ...unchanged, 'z2'].join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Inside modified [5, 14) only: included by the original pane too.
          _symbol('ModifiedOnly', startLine: 13, endLine: 14, kind: 'class'),
          // Inside original [3, 12) only: upstream never queries the original
          // range against the modified outline, so this must not appear.
          _symbol('OriginalOnly', startLine: 4, endLine: 14, kind: 'method'),
        ]),
      );

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      // The independent folds really do hide different ranges.
      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['2-11'],
      );
      expect(
        editors[1].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['4-13'],
      );

      // Both panes queried the modified hidden range [5, 14), never [3, 12).
      expect(source.queries, <LineRange>[LineRange(5, 14), LineRange(5, 14)]);
      expect(find.text('9 unchanged lines'), findsNWidgets(2));
      expect(find.text('ModifiedOnly'), findsNWidgets(2));
      expect(find.text('OriginalOnly'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping an original-pane breadcrumb maps the modified line to original',
    (WidgetTester tester) async {
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 10; i++) 'u$i',
      ];
      final MonacoEditorController original = MonacoEditorController(
        text: <String>['a', ...unchanged, 'z'].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>['a2', 'x', 'y', ...unchanged, 'z2'].join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('ModifiedOnly', startLine: 13, endLine: 14, kind: 'class'),
          ]);

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('ModifiedOnly'), findsNWidgets(2));

      await tester.tap(
        find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      // Only the original pane unfolded; the modified pane stays folded.
      expect(editors[0].collapsedRegions, isEmpty);
      expect(editors[1].collapsedRegions, hasLength(1));
      // Modified line 13 (u10) maps back to original line 11 (u10), the last
      // line hidden by the original fold [3, 12).
      expect(editors[0].revealLine, 11);
      expect(find.text('ModifiedOnly'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a deletion before the run also makes the original pane query the modified range',
    (WidgetTester tester) async {
      // Deleting two lines shifts the modified fold to [3, 12) while the
      // original fold hides [5, 14).
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 10; i++) 'u$i',
      ];
      final MonacoEditorController original = MonacoEditorController(
        text: <String>['a', 'D1', 'D2', ...unchanged, 'z'].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>['a2', ...unchanged, 'z2'].join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Starts at modified line 3 (inside [3, 12)) and ends at 12: included
          // on both panes. The old original-range query [5, 14) would have
          // excluded it from the original pane.
          _symbol('Shifted', startLine: 3, endLine: 12, kind: 'class'),
        ]),
      );

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['4-13'],
      );
      expect(
        editors[1].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['2-11'],
      );
      expect(source.queries, <LineRange>[LineRange(3, 12), LineRange(3, 12)]);
      expect(find.text('Shifted'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an original fold without a paired modified fold shows no trail',
    (WidgetTester tester) async {
      // Deleting the last line leaves the original fold [1-2] (hiding line 2)
      // while the zero-length modified change marks the modified anchor as
      // "changed", so the modified side has no fold at all.
      final MonacoEditorController original = MonacoEditorController(
        text: 'x\na\nb',
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: 'x\na',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          _symbol('class A', startLine: 2, endLine: 3, kind: 'class'),
        ]),
      );

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['1-2'],
      );
      expect(editors[1].collapsedRegions, isEmpty);
      // No modified hidden range exists to query; degrade instead of falling
      // back to the original range.
      expect(source.queries, isEmpty);
      expect(find.textContaining('unchanged lines'), findsNothing);
      expect(find.text('class A'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'runs pair by gap index when only one side has a fold in the middle',
    (WidgetTester tester) async {
      // A deletion, then a short run, then a later longer run: the original
      // side has folds [1-3], [5-6], [8-10]; the modified side only [1-3],
      // [7-9]. The later original run must still pair with the later modified
      // run rather than shifting by one.
      final MonacoEditorController original = MonacoEditorController(
        text: <String>[
          'x',
          'u',
          'v',
          'D1',
          'a',
          'b',
          'Z',
          'p',
          'q',
          'r',
          'y',
        ].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>[
          'x',
          'u',
          'v',
          'a',
          'b',
          'Z2',
          'p',
          'q',
          'r',
          'y2',
        ].join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        const EmptyDiffEditorBreadcrumbsSource(),
      );

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            breadcrumbsSource: source,
          ),
        ),
      );
      await tester.pump();

      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['1-3', '5-6', '8-10'],
      );
      expect(
        editors[1].collapsedRegions
            .map(
              (FoldingRegion region) => '${region.startLine}-${region.endLine}',
            )
            .toList(),
        <String>['1-3', '7-9'],
      );
      // Original gap 0 -> modified gap 0 ([2,4)); original gap 1 has no
      // modified fold; original gap 2 -> modified gap 1 ([8,10)).
      expect(source.queries, <LineRange>[
        LineRange(2, 4),
        LineRange(8, 10),
        LineRange(2, 4),
        LineRange(8, 10),
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
