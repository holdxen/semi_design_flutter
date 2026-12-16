import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

ViewLayout _layoutAt(WidgetTester tester, int viewport) {
  final dynamic state = tester.state(find.byType(EditorViewport).at(viewport));
  return state.debugLayout as ViewLayout;
}

List<String> _visibleRowTexts(WidgetTester tester) => <String>[
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  ))
    row.line.text,
];

Widget _host(Widget child, {double width = 700, double height = 360}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );



/// Enlarges the test surface so tall documents materialise every row.
Future<void> _useTallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(800, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Taps a widget inside a `diffCollapsed` view zone at its painted position.
///
/// `EditorLinesViewport` paints zone children at `offsetY` without a render
/// transform, so `getRect` (and therefore `tester.tap`) reports the paint
/// origin instead of the on-screen position. The zone's `top` from `ViewLayout`
/// is authoritative, so tests translate the child's local offset through it.
Future<void> _tapZoneChild(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) async {
  final ViewLayout layout = _layoutAt(tester, viewport);
  final Rect vp = tester.getRect(find.byType(EditorViewport).at(viewport));
  final Rect r = tester.getRect(finder);
  final ResolvedViewZone zone = layout.resolvedZones.firstWhere(
    (ResolvedViewZone z) => z.kind == ViewZoneKind.diffCollapsed,
  );
  await tester.tapAt(
    Offset(
      r.center.dx,
      vp.top + zone.top - layout.scrollTop + (r.center.dy - vp.top),
    ),
  );
}

DocumentSymbol _symbol(
  String name, {
  required int startLine,
  required int endLine,
  String? kind,
}) => DocumentSymbol(
  name: name,
  kind: kind,
  range: Range(startLine, 1, endLine, 1),
  selectionRange: Range(startLine, 1, startLine, 1),
);

/// 40 lines: line 1 and line 40 changed, lines 2..39 unchanged.
///
/// With the default context of 3 the hidden window is lines 5..36
/// (`hiddenMainRange == [5, 37)`, 32 rows); both panes hide the same rows.
List<String> _unchanged38() => <String>[
  for (int i = 1; i <= 38; i++) 'same$i',
];

List<String> _original40() => <String>['a', ..._unchanged38(), 'z'];

List<String> _modified40() => <String>['a2', ..._unchanged38(), 'z2'];

/// 120 lines: line 1 and line 120 changed, lines 2..119 unchanged. Hidden
/// window is lines 5..116 (112 rows).
List<String> _unchanged118() => <String>[
  for (int i = 2; i <= 119; i++) 'same$i',
];

List<String> _original120() => <String>['a', ..._unchanged118(), 'z'];

List<String> _modified120() => <String>['a2', ..._unchanged118(), 'z2'];

class _FakeSymbolProvider implements DocumentSymbolProvider {
  _FakeSymbolProvider(this.build);

  final List<DocumentSymbol>? Function(Document document) build;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => build(model);
}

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

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('band view zones stay aligned and reveal from the top keeping context', (
    WidgetTester tester,
  ) async {
    await _useTallSurface(tester);
    final MonacoEditorController original = MonacoEditorController(
      text: _original40().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified40().join('\n'),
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
        height: 900,
      ),
    );
    await tester.pump();

    // Both panes render the same 32-line hidden window as one diffCollapsed
    // view zone anchored after line 4 (`showInHiddenAreas`, `capture`).
    expect(find.text('32 unchanged lines'), findsNWidgets(2));
    final ViewLayout originalLayout = _layoutAt(tester, 0);
    final ViewLayout modifiedLayout = _layoutAt(tester, 1);
    final double lh = originalLayout.defaultLineHeight;
    expect(modifiedLayout.defaultLineHeight, lh);
    final ResolvedViewZone originalBand = originalLayout.resolvedZones.single;
    final ResolvedViewZone modifiedBand = modifiedLayout.resolvedZones.single;
    expect(originalBand.id, 'diffBand:original:1');
    expect(modifiedBand.id, 'diffBand:modified:1');
    expect(originalBand.spec.kind, ViewZoneKind.diffCollapsed);
    expect(originalBand.spec.hitPolicy, ViewZoneHitPolicy.capture);
    expect(originalBand.spec.showInHiddenAreas, isTrue);
    expect(originalBand.spec.afterModelLine, 4);
    expect(modifiedBand.spec.afterModelLine, 4);
    expect(originalBand.height, lh);
    expect(modifiedBand.height, lh);
    expect(originalBand.top, modifiedBand.top);

    // Context above and below the hidden run stays visible.
    expect(_visibleRowTexts(tester), isNot(contains('same4')));
    expect(_visibleRowTexts(tester), contains('same3'));
    expect(_visibleRowTexts(tester), contains('same36'));

    // Top strip: reveals 20 lines, keeps the hidden middle collapsed, and keeps
    // the bottom context intact.
    await _tapZoneChild(
      tester,
      viewport: 0,
      finder: find.byKey(
        const ValueKey<String>('editable-diff-reveal-above-original-1'),
      ),
    );
    await tester.pump();
    expect(find.text('12 unchanged lines'), findsNWidgets(2));
    List<String> rows = _visibleRowTexts(tester);
    expect(rows, contains('same23'));
    expect(rows, isNot(contains('same24')));
    expect(rows, isNot(contains('same35')));
    expect(rows, contains('same36'));
    expect(rows, contains('same38'));
    final List<SemiCodeEditor> editors = tester
        .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
        .toList();
    // Fold head moves to line 24 (same23); the hidden range is lines 25..36.
    expect(
      editors[0].collapsedRegions
          .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
          .toList(),
      <String>['24-36'],
    );
    expect(
      editors[1].collapsedRegions
          .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
          .toList(),
      <String>['24-36'],
    );
    expect(_layoutAt(tester, 0).resolvedZones.single.spec.afterModelLine, 24);
    expect(
      _layoutAt(tester, 0).resolvedZones.single.top,
      _layoutAt(tester, 1).resolvedZones.single.top,
    );

    // Revealing the rest consumes the window and removes the band.
    await _tapZoneChild(
      tester,
      viewport: 0,
      finder: find.byKey(
        const ValueKey<String>('editable-diff-reveal-above-original-1'),
      ),
    );
    await tester.pump();
    expect(find.textContaining('unchanged lines'), findsNothing);
    expect(find.byType(SemiCodeEditor), findsNWidgets(2));
    expect(
      tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .every((SemiCodeEditor e) => e.collapsedRegions.isEmpty),
      isTrue,
    );
    rows = _visibleRowTexts(tester);
    expect(rows, contains('same24'));
    expect(rows, contains('same35'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bottom strip reveals from the bottom and anchors the scroll below the region',
    (WidgetTester tester) async {
      // 120 lines with changes at line 5 and line 100: region 1 hides rows
      // 8..95 (lines 9..76, 88 rows), region 2 (at the end) hides lines 104..120.
      final List<String> originalLines = <String>[
        for (int i = 1; i <= 120; i++) 'line $i',
      ];
      final List<String> modifiedLines = List<String>.of(originalLines)
        ..[4] = 'line five changed'
        ..[99] = 'line hundred changed';
      final MonacoEditorController original = MonacoEditorController(
        text: originalLines.join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: modifiedLines.join('\n'),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            scrollState: scroll,
          ),
          height: 300,
        ),
      );
      await tester.pump();
      final double lh = _layoutAt(tester, 0).defaultLineHeight;
      expect(find.text('88 unchanged lines'), findsNWidgets(2));
      expect(find.text('17 unchanged lines'), findsNWidgets(2));
      expect(scroll.scrollTop, 0);

      await _tapZoneChild(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-below-original-5'),
        ),
      );
      await tester.pump();
      await tester.pump();

      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      // The 20 bottom rows of the first region are revealed; the end region is
      // untouched.
      expect(
        editors[0].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['8-76', '103-120'],
      );
      expect(
        editors[1].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['8-76', '103-120'],
      );
      // Rows were inserted below the band, so the shared offset moved down by
      // the 20 inserted rows to keep the content below steady.
      expect(scroll.scrollTop, closeTo(20 * lh, 0.01));
      final List<String> rows = _visibleRowTexts(tester);
      expect(rows, contains('line 88'));
      expect(rows, contains('line hundred changed'));
      expect(rows, isNot(contains('line 9')));
      expect(rows, isNot(contains('line 50')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping the band unfolds the run and does not move the caret', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original40().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified40().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    await _useTallSurface(tester);
    original.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 1)),
    ]);

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
        ),
        height: 900,
      ),
    );
    await tester.pump();

    // The band is a capture zone: tapping it must not move the caret.
    await _tapZoneChild(
      tester,
      viewport: 0,
      finder: find.text('32 unchanged lines').first,
    );
    await tester.pump();
    expect(original.primarySelection.getPosition(), const Position(2, 1));
    expect(find.textContaining('unchanged lines'), findsNothing);
    expect(
      tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .every((SemiCodeEditor e) => e.collapsedRegions.isEmpty),
      isTrue,
    );
    expect(_visibleRowTexts(tester), contains('same4'));
    expect(_layoutAt(tester, 0).resolvedZones, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'context, minimum and leading-line handling follow UnchangedRegion.fromDiffs',
    (WidgetTester tester) async {
      Future<List<FoldingRegion>> pump(
        String originalText,
        String modifiedText, {
        int contextLineCount = 3,
        int minimumLineCount = 3,
      }) async {
        final MonacoEditorController original = MonacoEditorController(
          text: originalText,
        );
        final MonacoEditorController modified = MonacoEditorController(
          text: modifiedText,
        );
        addTearDown(original.dispose);
        addTearDown(modified.dispose);
        await tester.pumpWidget(
          _host(
            EditableDiffEditor(
              originalController: original,
              modifiedController: modified,
              hideUnchangedRegions: true,
              contextLineCount: contextLineCount,
              minimumLineCount: minimumLineCount,
            ),
          ),
        );
        await tester.pump();
        return tester
            .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
            .first
            .collapsedRegions;
      }

      // Nothing changed: never collapse everything.
      expect(await pump('a\nb\nc\nd\ne\nf', 'a\nb\nc\nd\ne\nf'), isEmpty);

      // Everything changed: nothing to collapse.
      expect(await pump('a\nb\nc', 'x\ny\nz'), isEmpty);

      // Change at the end: hidden window is [5, 21) for a 21-line change at 1.
      final String tail = <String>[
        'a',
        for (int i = 1; i <= 20; i++) 'same$i',
      ].join('\n');
      final String tailModified = <String>[
        'a2',
        for (int i = 1; i <= 20; i++) 'same$i',
      ].join('\n');
      final List<FoldingRegion> tailFolds = await pump(tail, tailModified);
      expect(
        tailFolds.map((FoldingRegion r) => '${r.startLine}-${r.endLine}').toList(),
        <String>['4-21'],
      );
      expect(find.text('17 unchanged lines'), findsNWidgets(2));

      // Change at the start: upstream hides from line 1, but a fold anchors on
      // a visible head line, so the first hidden row is trimmed on both panes.
      final String head = <String>[
        for (int i = 1; i <= 20; i++) 'same$i',
        'z',
      ].join('\n');
      final String headModified = <String>[
        for (int i = 1; i <= 20; i++) 'same$i',
        'z2',
      ].join('\n');
      final List<FoldingRegion> headFolds = await pump(head, headModified);
      expect(
        headFolds.map((FoldingRegion r) => '${r.startLine}-${r.endLine}').toList(),
        <String>['1-17'],
      );
      // 16 rows are hidden (lines 2..17); the context lines 18..20 stay.
      expect(find.text('16 unchanged lines'), findsNWidgets(2));
      expect(_visibleRowTexts(tester), contains('same1'));
      expect(_visibleRowTexts(tester), isNot(contains('same2')));
      expect(_visibleRowTexts(tester), contains('same18'));

      // minimumLineCount: 10-line doc, changes at both ends => 2 hidden rows.
      final String ten = <String>[
        'a',
        for (int i = 1; i <= 8; i++) 'same$i',
        'z',
      ].join('\n');
      final String tenModified = <String>[
        'a2',
        for (int i = 1; i <= 8; i++) 'same$i',
        'z2',
      ].join('\n');
      expect(await pump(ten, tenModified), isEmpty);
      final List<FoldingRegion> twoRows = await pump(
        ten,
        tenModified,
        minimumLineCount: 2,
      );
      expect(
        twoRows.map((FoldingRegion r) => '${r.startLine}-${r.endLine}').toList(),
        <String>['4-6'],
      );
      expect(find.text('2 unchanged lines'), findsNWidgets(2));

      // contextLineCount 0 on a 22-line doc with changes at both ends.
      final List<String> twentyTwo = <String>[
        'a',
        for (int i = 1; i <= 20; i++) 'same$i',
        'z',
      ];
      final List<String> twentyTwoModified = <String>[
        'a2',
        for (int i = 1; i <= 20; i++) 'same$i',
        'z2',
      ];
      final List<FoldingRegion> noContext = await pump(
        twentyTwo.join('\n'),
        twentyTwoModified.join('\n'),
        contextLineCount: 0,
      );
      expect(
        noContext
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['1-21'],
      );
      expect(find.text('20 unchanged lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clicking a breadcrumb reveals the hidden line from the bottom on both panes',
    (WidgetTester tester) async {
      await _useTallSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _original120().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified120().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final _RecordingBreadcrumbsSource source = _RecordingBreadcrumbsSource(
        DocumentSymbolBreadcrumbsSource(<DocumentSymbol>[
          // Starts inside [5, 117) at line 100 and ends past it: included.
          _symbol('deepFeature', startLine: 100, endLine: 120, kind: 'class'),
          // Fully inside: excluded.
          _symbol('inner', startLine: 20, endLine: 40, kind: 'method'),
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
          height: 900,
        ),
      );
      await tester.pump();

      expect(find.text('112 unchanged lines'), findsNWidgets(2));
      expect(find.text('deepFeature'), findsNWidgets(2));
      expect(find.text('inner'), findsNothing);
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 117)),
        isTrue,
      );

      final ViewLayout bl = _layoutAt(tester, 1);
      final Rect bvp = tester.getRect(find.byType(EditorViewport).at(1));
      final Rect br = tester.getRect(find.byKey(const ValueKey<String>('editable-diff-breadcrumb-modified-1-0')));
      // ignore: avoid_print
      print('DBG bcRect=$br vp=$bvp zone=${bl.resolvedZones} scroll=${bl.scrollTop}');
      await _tapZoneChild(
        tester,
        viewport: 1,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-modified-1-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Reveal from the bottom up to line 100: 17 rows become visible below the
      // band, leaving rows 5..99 (95 lines) hidden on both panes.
      expect(find.text('95 unchanged lines'), findsNWidgets(2));
      expect(find.text('deepFeature'), findsNWidgets(2));
      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['4-99'],
      );
      expect(
        editors[1].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['4-99'],
      );
      expect(editors[0].revealLine, 100);
      expect(editors[1].revealLine, 100);
      // The target line is now an ordinary visible row.
      final List<String> rows = _visibleRowTexts(tester);
      expect(rows, contains('same100'));
      expect(rows, isNot(contains('same99')));
      expect(rows, contains('same119'));
      // The next breadcrumb query uses the shrunken hidden range [5, 100).
      expect(source.queries.last, LineRange(5, 100));
      expect(
        source.queries.every(
          (LineRange range) =>
              range == LineRange(5, 117) || range == LineRange(5, 100),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a deletion before the run keeps paired folds and queries the modified range',
    (WidgetTester tester) async {
      await _useTallSurface(tester);
      final List<String> unchanged = <String>[
        for (int i = 1; i <= 24; i++) 'u$i',
      ];
      // Two lines deleted before the run: original lines shift by 2.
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
          _symbol('Shifted', startLine: 8, endLine: 26, kind: 'class'),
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
          height: 700,
        ),
      );
      await tester.pump();

      // Rows: change a/D1/D2, unchanged rows 1..24, change z. Hidden rows are
      // 6..23 => original lines 7..24 and modified lines 5..22 (18 rows).
      final List<SemiCodeEditor> editors = tester
          .widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .toList();
      expect(
        editors[0].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['6-24'],
      );
      expect(
        editors[1].collapsedRegions
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['4-22'],
      );
      // Both panes query the modified hidden range [5, 23).
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 23)),
        isTrue,
      );
      expect(find.text('18 unchanged lines'), findsNWidgets(2));
      expect(find.text('Shifted'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hunk navigation and diff commands step once per key press and can revert',
    (WidgetTester tester) async {
      final List<String> originalLines = <String>[
        for (int i = 1; i <= 80; i++) 'line $i',
      ];
      final List<String> modifiedLines = List<String>.of(originalLines)
        ..[4] = 'line five changed'
        ..[59] = 'line sixty changed';
      final MonacoEditorController original = MonacoEditorController(
        text: originalLines.join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: modifiedLines.join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            scrollState: scroll,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // Focus the modified editor, then send a full F7 press: Flutter delivers
      // both key-down and key-up, and only key-down may advance the hunk.
      await tester.tap(find.byType(MonacoEditorView).last);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f7);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f7);
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);
      expect(scroll.scrollTop, greaterThan(0));

      // Shift+F7 goes back exactly one hunk.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f7);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f7);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // Alt+F5 / Alt+Shift+F5 mirror the workbench next/previous-change
      // keybindings.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // `diffEditor.revert` reverts every hunk intersecting the modified
      // selection (bottom-up), restoring the original text.
      modified.setSelections(<Selection>[
        Selection(4, 1, 61, 1),
      ]);
      expect(modified.executeCommand('diffEditor.revert'), isTrue);
      await tester.pump();
      expect(modified.value, original.value);
      // The original controller does not own the revert command.
      expect(original.executeCommand('diffEditor.revert'), isFalse);

      // Undo/redo restore and re-apply the edit through the toolbar buttons.
      expect(modified.canUndo, isTrue);
      await tester.tap(find.byKey(const ValueKey<String>('editable-diff-undo')));
      await tester.pump();
      expect(modified.value, modifiedLines.join('\n'));
      await tester.tap(find.byKey(const ValueKey<String>('editable-diff-redo')));
      await tester.pump();
      expect(modified.value, original.value);

      // Navigation commands run on either controller.
      expect(
        original.executeCommand('workbench.action.compareEditor.nextChange'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);
      expect(
        original.executeCommand('workbench.action.compareEditor.previousChange'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapse/show-all commands and the hide toggle drive the shared regions',
    (WidgetTester tester) async {
      await _useTallSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _original40().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified40().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);

      await tester.pumpWidget(
        _host(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
          height: 900,
        ),
      );
      await tester.pump();
      // The toggle is view-only, so it works on either (read-only) controller.
      expect(modified.readOnly, isFalse);
      expect(
        original.executeCommand('diffEditor.toggleCollapseUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 unchanged lines'), findsNWidgets(2));

      // showAllUnchangedRegions unfolds every run without turning the option off.
      expect(
        modified.executeCommand('diffEditor.showAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.textContaining('unchanged lines'), findsNothing);
      expect(_visibleRowTexts(tester), contains('same4'));

      // collapseAllUnchangedRegions folds them again.
      expect(
        modified.executeCommand('diffEditor.collapseAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 unchanged lines'), findsNWidgets(2));

      // A top reveal followed by collapseAll resets the partial reveal too.
      await _tapZoneChild(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-above-original-1'),
        ),
      );
      await tester.pump();
      expect(find.text('12 unchanged lines'), findsNWidgets(2));
      expect(
        modified.executeCommand('diffEditor.collapseAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 unchanged lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('diffTheme overrides the theme-resolved diff palette', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: _original40().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified40().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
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
      overviewInserted: Color(0xFF070809),
      overviewRemoved: Color(0xFF0A0B0C),
      border: Color(0xFF0D0E0F),
    );

    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
          diffTheme: custom,
        ),
      ),
    );
    await tester.pump();

    // The band uses the explicit diffTheme, not the editor theme's fallback.
    final DecoratedBox bandBox = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('editable-diff-unchanged-band-original-1'),
            ),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (bandBox.decoration as BoxDecoration).color,
      const Color(0xFF010203),
    );
    final Text label = tester.widget<Text>(find.text('32 unchanged lines').first);
    expect(label.style?.color, const Color(0xFF040506));
    expect(tester.takeException(), isNull);
  });
}
