import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

import 'editable_diff_test_helpers.dart';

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

/// 22 lines: line 1 and line 22 changed, `same1`..`same20` unchanged on 2..21.
///
/// Upstream `UnchangedRegion.fromDiffs` with `contextLineCount == 3` and
/// `minimumLineCount == 3`: the 20-row run keeps 3 context rows at both ends and
/// hides rows 4..17 (`same4`..`same17`, model lines 5..18, 14 rows).
/// `SemiCodeEditor` folds anchor on a visible head line, so the fold is
/// `4-18` (hiding 5..18) and the band sits after line 4. The run's first row is
/// model line 2 on both sides, which is the widget-key line.
List<String> _original22() => <String>[
  'a',
  for (int i = 1; i <= 20; i++) 'same$i',
  'z',
];

List<String> _modified22() => <String>[
  'a2',
  for (int i = 1; i <= 20; i++) 'same$i',
  'z2',
];

/// Symbols relative to the hidden modified range `[5, 19)`:
/// `class A` (6..20) and `method B` (12..20) start inside and end outside;
/// `inner` (7..10) is fully inside and excluded.
List<DocumentSymbol> _symbols22() => <DocumentSymbol>[
  _symbol('class A', startLine: 6, endLine: 20, kind: 'class'),
  _symbol('inner', startLine: 7, endLine: 10, kind: 'method'),
  _symbol('method B', startLine: 12, endLine: 20, kind: 'method'),
];

/// 40 lines: line 1 and line 40 changed, `same 2`..`same 39` unchanged on 2..39.
///
/// Hidden window: rows 4..35 (`same 5`..`same 36`, 32 rows, modified range
/// `[5, 37)`); fold `4-36`, band after line 4, key line 2. The rows before the
/// fold are `a`, `same 2`, `same 3`, `same 4`.
List<String> _original41() => <String>[
  'a',
  for (int i = 2; i <= 39; i++) 'same $i',
  'z',
];

List<String> _modified41() => <String>[
  'a2',
  for (int i = 2; i <= 39; i++) 'same $i',
  'z2',
];

Widget _host(Widget child, {double width = 900, double height = 360}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('without a provider the band shows a label but no trail', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original22().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified22().join('\n'),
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

    // Both panes fold the shared upstream hidden window.
    expect(editableDiffFoldRanges(tester, 0), <String>['4-18']);
    expect(editableDiffFoldRanges(tester, 1), <String>['4-18']);
    final List<String> rows = editableDiffVisibleRowTexts(tester);
    expect(rows, contains('same1'));
    expect(rows, contains('same3'));
    expect(rows, isNot(contains('same4')));
    expect(rows, isNot(contains('same17')));
    expect(rows, contains('same18'));
    // The band label is rendered even without breadcrumbs; only the trail is
    // omitted (upstream: the collapsed overlay always shows "N hidden lines").
    expect(find.text('14 hidden lines'), findsNWidgets(2));
    expect(_breadcrumbKeys(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a symbol provider renders breadcrumbs in the collapsed band', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original22().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified22().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final Document modifiedModel = modified.model;
    final _FakeSymbolProvider provider = _FakeSymbolProvider(
      (Document document) => _symbols22(),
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

    // Hidden modified range [5, 19) => 14 hidden lines, on both panes.
    expect(find.text('14 hidden lines'), findsNWidgets(2));
    expect(find.text('class A'), findsNWidgets(2));
    expect(find.text('method B'), findsNWidgets(2));
    expect(find.text('inner'), findsNothing);
    // Keys anchor on the run's first unchanged line (2), matching the old
    // whole-run contract and staying stable across partial reveals.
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
    // Descending range length: class A (14) before method B (8).
    expect(
      tester.getTopLeft(find.text('class A').first).dx,
      lessThan(tester.getTopLeft(find.text('method B').first).dx),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clicking a breadcrumb reveals its hidden line from the bottom on both panes',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Starts at modified line 10, inside [5, 19), ends outside.
          _symbol('deepFeature', startLine: 10, endLine: 20, kind: 'class'),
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
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(find.text('deepFeature'), findsNWidgets(2));
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 19)),
        isTrue,
      );

      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Upstream `UnchangedRegion.showModifiedLine(10, FromBottom)`: reveal rows
      // 10..18 (9 rows) on both panes, leaving lines 5..9 (5 rows) hidden. The
      // region is shared, so the original pane does not unfold independently.
      expect(editableDiffFoldRanges(tester, 0), <String>['4-9']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-9']);
      expect(find.text('5 hidden lines'), findsNWidgets(2));
      final List<SemiCodeEditor> editors = editableDiffEditors(tester);
      // Upstream `CollapsedCodeOverlayWidget` only calls
      // `ensureModifiedLineIsVisible` (which changes hidden areas); it never
      // scrolls. Neither pane receives a new reveal target: both stay on the
      // current hunk's start (line 1), not on the breadcrumb's line 10.
      expect(editors[0].revealLine, 1);
      expect(editors[1].revealLine, 1);
      final List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, isNot(contains('same4')));
      expect(rows, isNot(contains('same8')));
      // The target line (model line 10) is now an ordinary visible row.
      expect(rows, contains('same9'));
      expect(rows, contains('same18'));
      // Line 10 is no longer hidden, so the symbol no longer starts inside the
      // hidden window: the band keeps its label but loses the trail.
      expect(_breadcrumbKeys(), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-unchanged-band-original-2'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-unchanged-band-modified-2'),
        ),
        findsOneWidget,
      );
      // The next breadcrumb query uses the shrunken modified hidden range.
      expect(
        source.queries.every(
          (LineRange range) =>
              range == LineRange(5, 19) || range == LineRange(5, 10),
        ),
        isTrue,
      );
      expect(source.queries.last, LineRange(5, 10));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a deep breadcrumb reveals its hidden line from the bottom and keeps the band anchored',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _original41().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified41().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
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
          height: 900,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(scroll.scrollTop, 0);
      // Hidden rows are model lines 5..36 (32 rows) => `[5, 37)`.
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);
      final double bandTopBefore =
          editableDiffLayoutAt(tester, 0).resolvedZones.single.top -
          scroll.scrollTop;

      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Revealing from the bottom to line 20 leaves rows 4..18 hidden (model
      // lines 5..19, 15 rows) and inserts the revealed rows *below* the band,
      // so the band itself stays anchored at the same screen offset.
      expect(find.text('15 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['4-19']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-19']);
      final List<SemiCodeEditor> editors = editableDiffEditors(tester);
      // Like upstream, the click only shrinks the hidden areas: no reveal /
      // scroll target is set on either pane (both remain on the current hunk).
      expect(editors[0].revealLine, 1);
      expect(editors[1].revealLine, 1);
      final List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, contains('same 4'));
      expect(rows, isNot(contains('same 5')));
      expect(rows, isNot(contains('same 19')));
      expect(rows, contains('same 20'));
      expect(rows, contains('same 36'));
      expect(rows, contains('same 39'));
      // Upstream's `ensureModifiedLineIsVisible` only changes hidden areas; the
      // target ends up directly below the band, so the scroll offset and the
      // band's content position stay put.
      expect(scroll.scrollTop, 0);
      expect(
        editableDiffLayoutAt(tester, 0).resolvedZones.single.top,
        bandTopBefore,
      );
      // Line 20 is now visible, so the symbol leaves the breadcrumb trail.
      expect(_breadcrumbKeys(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a document-symbol service feeds the breadcrumbs', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original22().join('\n'),
      languageId: 'test',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified22().join('\n'),
      languageId: 'test',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    final LanguageFeatureRegistry<DocumentSymbolProvider> registry =
        LanguageFeatureRegistry<DocumentSymbolProvider>();
    registry.register(
      selector: const LanguageSelector.language('test'),
      provider: _FakeSymbolProvider((Document document) => _symbols22()),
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

    expect(find.text('14 hidden lines'), findsNWidgets(2));
    expect(find.text('class A'), findsNWidgets(2));
    expect(find.text('method B'), findsNWidgets(2));
    expect(find.text('inner'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty provider result and provider failure keep the label but show no trail',
    (WidgetTester tester) async {
      Future<void> pumpProvider(_FakeSymbolProvider provider) async {
        final MonacoEditorController original = MonacoEditorController(
          text: _original22().join('\n'),
        );
        final MonacoEditorController modified = MonacoEditorController(
          text: _modified22().join('\n'),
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
        expect(editableDiffVisibleRowTexts(tester), isNot(contains('same4')));
        expect(find.text('14 hidden lines'), findsNWidgets(2));
        expect(find.text('class A'), findsNothing);
        expect(_breadcrumbKeys(), findsNothing);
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
    },
  );

  testWidgets('aligned preview forwards the breadcrumb provider', (
    WidgetTester tester,
  ) async {
    // 30 lines: lines 1 and 30 changed, 28 unchanged rows. Hidden rows are
    // lines 5..26 (22 rows, modified range `[5, 27)`).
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

    // The aligned preview embeds `SemiDiffEditor`; keep the host above the
    // default 900px inline breakpoint so it renders side by side (two bands).
    await useTallDiffSurface(tester);
    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          symbolProvider: provider,
        ),
        width: 1000,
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
    expect(find.text('22 hidden lines'), findsNWidgets(2));
    expect(find.text('method bar'), findsNWidgets(2));
    expect(find.text('method qux'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bubble breadcrumbs render symbol kind codicons and degrade when unmapped',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            _symbol('class A', startLine: 6, endLine: 20, kind: 'class'),
            _symbol('mystery', startLine: 7, endLine: 20, kind: 'mystery'),
            _symbol('no kind', startLine: 8, endLine: 20),
            _symbol('method B', startLine: 10, endLine: 20, kind: 'method'),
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

      // Four items, ordered by range length: class A (14), mystery (13),
      // no kind (12), method B (10).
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
      // to hidden range [7, 11) while the original fold hides [5, 9). Both
      // ranges hold 4 rows: rows 6..9 of the 14 aligned rows, i.e. `u4`..`u7`.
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
          // Inside modified [7, 11) only: included by the original pane too.
          _symbol('ModifiedOnly', startLine: 10, endLine: 14, kind: 'class'),
          // Inside original [5, 9) only: upstream never queries the original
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

      // Folds keep their per-side anchors: hidden rows are original lines
      // 5..8 (`u4`..`u7`) and modified lines 7..10 (`u4`..`u7`).
      expect(editableDiffFoldRanges(tester, 0), <String>['4-8']);
      expect(editableDiffFoldRanges(tester, 1), <String>['6-10']);
      // Both panes queried the modified hidden range [7, 11), never [5, 9).
      expect(source.queries, isNotEmpty);
      expect(source.queries.length, greaterThanOrEqualTo(2));
      expect(
        source.queries.every((LineRange range) => range == LineRange(7, 11)),
        isTrue,
      );
      expect(find.text('4 hidden lines'), findsNWidgets(2));
      expect(find.text('ModifiedOnly'), findsNWidgets(2));
      expect(find.text('OriginalOnly'), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-modified-4-0'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping an original-pane breadcrumb reveals the modified hidden line without scrolling',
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
            // Modified line 10 (`u7`) maps to original line 8 (`u7`).
            _symbol('ModifiedOnly', startLine: 10, endLine: 14, kind: 'class'),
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
      final List<SemiCodeEditor> before = editableDiffEditors(tester);
      final int? originalRevealBefore = before[0].revealLine;
      final int? modifiedRevealBefore = before[1].revealLine;

      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Upstream `ensureModifiedLineIsVisible(10, FromBottom)` reveals row 9 on
      // both panes (shared `UnchangedRegion`): the original fold hides lines
      // 5..7 and the modified fold hides lines 7..9.
      expect(editableDiffFoldRanges(tester, 0), <String>['4-7']);
      expect(editableDiffFoldRanges(tester, 1), <String>['6-9']);
      expect(find.text('3 hidden lines'), findsNWidgets(2));
      final List<SemiCodeEditor> editors = editableDiffEditors(tester);
      // Upstream's original-pane overlay calls the same
      // `ensureModifiedLineIsVisible(item.startLineNumber, FromBottom)` as the
      // modified pane; it does not map the line to original coordinates and
      // does not scroll. Both panes therefore keep their previous reveal
      // target instead of jumping to original line 8 / modified line 10.
      expect(editors[0].revealLine, originalRevealBefore);
      expect(editors[1].revealLine, modifiedRevealBefore);
      expect(editors[0].revealLine, isNot(8));
      expect(editors[1].revealLine, isNot(10));
      final List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, isNot(contains('u4')));
      expect(rows, isNot(contains('u6')));
      expect(rows, contains('u7'));
      expect(rows, contains('u9'));
      // `u7` is now visible, so it no longer starts inside the hidden window.
      expect(find.text('ModifiedOnly'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a deletion before the run shifts the folds but both panes query the modified hidden range',
    (WidgetTester tester) async {
      // Deleting two lines shifts the modified fold to [5, 9) while the
      // original fold hides [7, 11): rows 6..9 (`u4`..`u7`) on both sides.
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
          // Starts at modified line 5 (`u4`, inside [5, 9)) and ends outside.
          // A query against the original range [7, 11) would exclude it from
          // the original pane.
          _symbol('Shifted', startLine: 5, endLine: 12, kind: 'class'),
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

      expect(editableDiffFoldRanges(tester, 0), <String>['6-10']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-8']);
      expect(source.queries, isNotEmpty);
      expect(source.queries.length, greaterThanOrEqualTo(2));
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 9)),
        isTrue,
      );
      expect(find.text('4 hidden lines'), findsNWidgets(2));
      expect(find.text('Shifted'), findsNWidgets(2));
      // Original run key line is `u1` = line 4; modified run key line = line 2.
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-4-0'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-modified-2-0'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'breadcrumbs omit symbols that do not start inside the hidden window',
    (WidgetTester tester) async {
      // Under the upstream row-aligned model every fold has a paired modified
      // hidden range, so the old "original fold without a paired modified fold"
      // scenario cannot arise: an unchanged row pairs one original line with one
      // modified line and both panes fold the same rows. The "no trail" invariant
      // that remains is upstream `getBreadcrumbItems`: only symbols that start
      // inside the hidden range and end outside it are shown.
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Starts in the visible context line 2: excluded.
          _symbol('startsInContext', startLine: 2, endLine: 20, kind: 'class'),
          // Starts at line 4 (context): excluded.
          _symbol('startsAtFoldHead', startLine: 4, endLine: 20, kind: 'class'),
          // Starts inside [5, 19) but also ends inside: excluded.
          _symbol('endsInside', startLine: 6, endLine: 10, kind: 'method'),
          // Ends exactly on the last hidden line (18 is inside [5, 19)).
          _symbol(
            'endsAtLastHidden',
            startLine: 7,
            endLine: 18,
            kind: 'method',
          ),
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

      // The band and its label stay; only the trail is empty. The query proves
      // the filtering happens against the hidden modified range [5, 19).
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(_breadcrumbKeys(), findsNothing);
      expect(find.text('startsInContext'), findsNothing);
      expect(find.text('startsAtFoldHead'), findsNothing);
      expect(find.text('endsInside'), findsNothing);
      expect(find.text('endsAtLastHidden'), findsNothing);
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 19)),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'multiple runs: both panes query each run\'s modified hidden range in order',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      // Replaces the old "runs pair by gap index" case: with row-aligned shared
      // regions both panes always fold the same rows, so the pair is inherent.
      // The invariant that still needs covering is that with several runs and
      // shifted line numbers, each original-pane band queries the modified
      // hidden range of *its own* run, not another run's range.
      // Inserting two lines before the first run shifts every modified fold by
      // two relative to the original fold; the second run sits after a change,
      // so both hidden windows still have the same length (6 rows).
      final MonacoEditorController original = MonacoEditorController(
        text: <String>[
          'a',
          for (int i = 1; i <= 12; i++) 'u$i',
          'B',
          for (int i = 1; i <= 12; i++) 'v$i',
          'z',
        ].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>[
          'a2',
          'x',
          'y',
          for (int i = 1; i <= 12; i++) 'u$i',
          'B2',
          for (int i = 1; i <= 12; i++) 'v$i',
          'z2',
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
          height: 900,
        ),
      );
      await tester.pump();

      // Run 1 hides rows 6..11: original lines 5..10, modified lines 7..12.
      // Run 2 hides rows 19..24: original lines 18..23, modified lines 20..25.
      expect(editableDiffFoldRanges(tester, 0), <String>['4-10', '17-23']);
      expect(editableDiffFoldRanges(tester, 1), <String>['6-12', '19-25']);
      expect(find.text('6 hidden lines'), findsNWidgets(4));
      // Each pane queries every run's modified hidden range; only those two
      // ranges are ever queried (a band rebuild may repeat a query).
      expect(source.queries.toSet(), <LineRange>{
        LineRange(7, 13),
        LineRange(20, 26),
      });
      for (final LineRange range in <LineRange>[
        LineRange(7, 13),
        LineRange(20, 26),
      ]) {
        expect(
          source.queries.where((LineRange query) => query == range).length,
          greaterThanOrEqualTo(2),
          reason: 'both panes must query the modified hidden range $range',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'breadcrumb trail renders inside the band row below the anchor line',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(_symbols22());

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

      final ViewLayout layout = editableDiffLayoutAt(tester, 0);
      final ResolvedViewZone band = layout.resolvedZones.single;
      // Anchor line 4 (`same3`) stays a normal visible row; the band is the
      // placeholder row right after it (`afterModelLine: 4`). The trail is
      // drawn inside that row, so it cannot cover the first 220px of the anchor
      // line the way the old content-widget "bubble" anchored at the fold's
      // first visible line did.
      expect(band.spec.afterModelLine, 4);
      expect(
        band.top,
        closeTo(layout.lineTop(4) + layout.lineHeightFor(4), 0.01),
      );
      expect(layout.lineTop(5), closeTo(band.top + band.height, 0.01));

      final Finder trail = find.byKey(
        const ValueKey<String>('editable-diff-breadcrumb-original-2-0'),
      );
      expect(trail, findsOneWidget);
      // The trail lives inside the `diffCollapsed` view-zone slot, not inside a
      // text row and not in a content widget anchored at the anchor line.
      expect(
        find.ancestor(of: trail, matching: find.byType(EditorViewZoneSlot)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: trail, matching: find.byType(EditorLineWidget)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leading hidden run trims line 1 and breadcrumbs query the trimmed range',
    (WidgetTester tester) async {
      // 20 unchanged lines followed by one changed line: the run touches the
      // document start, so upstream hides from line 1. `SemiCodeEditor` folds
      // keep their head line visible, so the Editable region trims line 1 and
      // hides lines 2..17 (upstream `getHiddenModifiedRange` starts at 1).
      final MonacoEditorController original = MonacoEditorController(
        text: <String>[
          for (int i = 1; i <= 20; i++) 'same$i',
          'z',
        ].join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: <String>[
          for (int i = 1; i <= 20; i++) 'same$i',
          'z2',
        ].join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Visible line 1: not hidden, so it is not a breadcrumb.
          _symbol('lineOne', startLine: 1, endLine: 21, kind: 'class'),
          // First hidden line after the trim: starts inside [2, 18).
          _symbol('lineTwo', startLine: 2, endLine: 21, kind: 'method'),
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

      expect(editableDiffFoldRanges(tester, 0), <String>['1-17']);
      expect(editableDiffFoldRanges(tester, 1), <String>['1-17']);
      expect(find.text('16 hidden lines'), findsNWidgets(2));
      final List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, contains('same1'));
      expect(rows, isNot(contains('same2')));
      expect(rows, contains('same18'));
      // Both panes query the modified hidden range [2, 18).
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(2, 18)),
        isTrue,
      );
      expect(find.text('lineTwo'), findsNWidgets(2));
      expect(find.text('lineOne'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a breadcrumb click reveals the hidden line without scrolling either pane',
    (WidgetTester tester) async {
      // 30 changed rows, 60 unchanged rows, one changed row. The unchanged run
      // sits at rows 31..90; context 3 hides rows 34..87 (`u4`..`u57`, model
      // lines 34..87 on both sides), so the band is anchored after line 33 and
      // occupies view row 34.
      final String original = <String>[
        for (int i = 0; i < 30; i++) 'orig$i',
        for (int i = 1; i <= 60; i++) 'u$i',
        'z',
      ].join('\n');
      final String modified = <String>[
        for (int i = 0; i < 30; i++) 'mod$i',
        for (int i = 1; i <= 60; i++) 'u$i',
        'z2',
      ].join('\n');
      final MonacoEditorController originalController = MonacoEditorController(
        text: original,
      );
      final MonacoEditorController modifiedController =
          MonacoEditorController(text: modified);
      addTearDown(originalController.dispose);
      addTearDown(modifiedController.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final DocumentSymbolBreadcrumbsSource source =
          DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
            // Modified line 35 (`u5`) starts inside [34, 88) and ends outside.
            _symbol('deep', startLine: 35, endLine: 92, kind: 'class'),
          ]);
      Widget build(double height) => _host(
        EditableDiffEditor(
          originalController: originalController,
          modifiedController: modifiedController,
          hideUnchangedRegions: true,
          scrollState: scroll,
          breadcrumbsSource: source,
        ),
        height: height,
      );

      // Measure the row height and the pane's top offset (the hunk bar) on a
      // tall surface, then shrink the host so the band is visible at the very
      // bottom while the row directly below it is outside the viewport.
      await tester.binding.setSurfaceSize(const Size(1100, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(build(1400));
      await tester.pump();
      final double lineHeight = editableDiffLayoutAt(
        tester,
        0,
      ).defaultLineHeight;
      final double paneTop = tester.getRect(find.byType(SemiCodeEditor).first).top;
      const int bandRowIndex = 33;
      final double bandTop = bandRowIndex * lineHeight;
      await tester.pumpWidget(build(paneTop + bandTop + lineHeight * 0.75));
      await tester.pump();

      expect(scroll.scrollTop, 0);
      expect(find.text('54 hidden lines'), findsNWidgets(2));
      expect(find.text('deep'), findsNWidgets(2));
      final List<SemiCodeEditor> before = editableDiffEditors(tester);
      expect(before[0].revealLine, 1);
      expect(before[1].revealLine, 1);

      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-original-31-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // `k = 35 - 34 = 1`: only `u4` (line 34) stays hidden and `u5` appears
      // directly below the band. Upstream only changes the hidden areas: no
      // reveal target is set, so neither pane scrolls down by the revealed row
      // (the previous implementation set both panes' `revealLine` to 35, which
      // scrolled the original pane too).
      expect(find.text('54 hidden lines'), findsNothing);
      expect(find.text('1 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['33-34']);
      expect(editableDiffFoldRanges(tester, 1), <String>['33-34']);
      final List<SemiCodeEditor> after = editableDiffEditors(tester);
      expect(after[0].revealLine, 1);
      expect(after[1].revealLine, 1);
      expect(scroll.scrollTop, 0);
      expect(tester.takeException(), isNull);
    },
  );

  group('global breadcrumb source factory (setBreadcrumbsSourceFactory)', () {
    tearDown(() => setBreadcrumbsSourceFactory(null));

    testWidgets('factory receives the modified controller model and language', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
        languageId: 'test',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      int calls = 0;
      Document? receivedDocument;
      String? receivedLanguageId;
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        calls++;
        receivedDocument = document;
        receivedLanguageId = languageId;
        return DocumentSymbolBreadcrumbsSource(_symbols22());
      });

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
      await tester.pump();
      await tester.pump();

      // Upstream builds `_modifiedOutlineSource` from the modified model, not
      // from a copy (and never from the original model).
      expect(calls, 1);
      expect(receivedDocument, same(modified.model));
      expect(receivedLanguageId, 'test');
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(find.text('class A'), findsNWidgets(2));
      expect(find.text('method B'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('registering / clearing the factory refreshes a mounted editor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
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
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(_breadcrumbKeys(), findsNothing);

      // Upstream's `_breadcrumbsSourceFactory` is observable: a factory set
      // after the editor mounted re-creates its source.
      setBreadcrumbsSourceFactory(
        (Document document, String languageId) =>
            DocumentSymbolBreadcrumbsSource(_symbols22()),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('class A'), findsNWidgets(2));
      expect(find.text('method B'), findsNWidgets(2));

      setBreadcrumbsSourceFactory(null);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('class A'), findsNothing);
      expect(_breadcrumbKeys(), findsNothing);
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a per-widget provider takes precedence over the global factory', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      int factoryCalls = 0;
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        factoryCalls++;
        return DocumentSymbolBreadcrumbsSource(_symbols22());
      });
      final _FakeSymbolProvider provider = _FakeSymbolProvider(
        (Document document) => <DocumentSymbol>[
          _symbol('ProviderOnly', startLine: 6, endLine: 20, kind: 'class'),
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
      await tester.pump();
      await tester.pump();

      expect(factoryCalls, 0);
      expect(find.text('ProviderOnly'), findsNWidgets(2));
      expect(find.text('class A'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing the modified language re-queries the factory', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _original22().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified22().join('\n'),
        languageId: 'plaintext',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final List<String> languages = <String>[];
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        languages.add(languageId);
        return DocumentSymbolBreadcrumbsSource(_symbols22());
      });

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
      await tester.pump();
      await tester.pump();
      expect(languages, <String>['plaintext']);
      expect(find.text('class A'), findsNWidgets(2));

      modified.languageId = 'test';
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(languages, <String>['plaintext', 'test']);
      // A language switch does not change the diff itself: the band, trail and
      // hidden window stay untouched while the source is re-resolved.
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      expect(find.text('class A'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}

/// Every breadcrumb widget key, regardless of side / anchor line / index.
Finder _breadcrumbKeys() => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(
        'editable-diff-breadcrumb-',
      ),
);
