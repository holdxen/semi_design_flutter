// EditableDiff hide-unchanged behaviour derived from upstream
// `diffEditorViewModel.ts` (`UnchangedRegion`) and
// `hideUnchangedRegionsFeature.ts` (`HideUnchangedRegionsFeature`,
// `CollapsedCodeOverlayWidget`):
//
//   * `contextLineCount` (default 3) lines stay visible next to every change;
//     a run touching a document edge keeps context only on the side that
//     touches the change;
//   * the middle collapses only when it holds at least `minimumLineCount`
//     (default 3) rows;
//   * the band's top/bottom strips call `showMoreAbove` / `showMoreBelow` with
//     `revealLineCount` (default 20); revealing from the bottom anchors the
//     scroll so content below the band stays put;
//   * tapping the band / `showAllUnchangedRegions` unfolds the whole run
//     (`showAll`); `collapseAllUnchangedRegions` folds it back;
//   * clicking a breadcrumb calls `showModifiedLine(line, FromBottom)`, and
//     both panes share the region state;
//   * `SemiCodeEditor` folds always keep their head line visible, so a hidden
//     window that would start at model line 1 keeps that row visible (both
//     panes trim it together). This is the one documented deviation from
//     upstream's hidden range.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

import 'editable_diff_test_helpers.dart';

Widget _host(Widget child, {double width = 900, double height = 900}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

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

/// 40 lines: line 1 and line 40 changed, `same1`..`same38` unchanged on 2..39.
///
/// Upstream `UnchangedRegion.fromDiffs` with default context/minimum 3 hides
/// model lines 5..36 (`same4`..`same35`, 32 rows): fold `4-36`, band after
/// line 4, run key line 2 on both panes.
List<String> _unchanged38() => <String>[for (int i = 1; i <= 38; i++) 'same$i'];

List<String> _original40() => <String>['a', ..._unchanged38(), 'z'];

List<String> _modified40() => <String>['a2', ..._unchanged38(), 'z2'];

/// 120 lines: line 1 and line 120 changed, `same2`..`same119` unchanged on
/// 2..119. Hidden rows are lines 5..116 (112 rows): fold `4-116`.
List<String> _original120() => <String>[
  'a',
  for (int i = 2; i <= 119; i++) 'same$i',
  'z',
];

List<String> _modified120() => <String>[
  'a2',
  for (int i = 2; i <= 119; i++) 'same$i',
  'z2',
];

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

  testWidgets(
    'band view zones stay aligned and reveal from the top keeping context',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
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
        ),
      );
      await tester.pump();

      // Both panes render the same 32-row hidden window as one `diffCollapsed`
      // view zone anchored after line 4 (`showInHiddenAreas`, `capture`).
      expect(find.text('32 hidden lines'), findsNWidgets(2));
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
      final ViewLayout originalLayout = editableDiffLayoutAt(tester, 0);
      final ViewLayout modifiedLayout = editableDiffLayoutAt(tester, 1);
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
      expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-36']);
      expect(editableDiffVisibleRowTexts(tester), isNot(contains('same4')));
      expect(editableDiffVisibleRowTexts(tester), contains('same3'));
      expect(editableDiffVisibleRowTexts(tester), contains('same36'));

      // Top strip: reveals 20 lines, keeps the hidden middle collapsed, and keeps
      // the bottom context intact.
      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-above-original-2'),
        ),
      );
      await tester.pump();
      expect(find.text('12 hidden lines'), findsNWidgets(2));
      List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, contains('same23'));
      expect(rows, isNot(contains('same24')));
      expect(rows, isNot(contains('same35')));
      expect(rows, contains('same36'));
      expect(rows, contains('same38'));
      // Fold head moves to line 24 (`same23`); the hidden range is lines 25..36.
      expect(editableDiffFoldRanges(tester, 0), <String>['24-36']);
      expect(editableDiffFoldRanges(tester, 1), <String>['24-36']);
      expect(
        editableDiffLayoutAt(
          tester,
          0,
        ).resolvedZones.single.spec.afterModelLine,
        24,
      );
      expect(
        editableDiffLayoutAt(tester, 0).resolvedZones.single.top,
        editableDiffLayoutAt(tester, 1).resolvedZones.single.top,
      );

      // Revealing the rest consumes the window and removes the band.
      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-above-original-2'),
        ),
      );
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      expect(find.byType(SemiCodeEditor), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), isEmpty);
      expect(editableDiffFoldRanges(tester, 1), isEmpty);
      expect(editableDiffLayoutAt(tester, 0).resolvedZones, isEmpty);
      rows = editableDiffVisibleRowTexts(tester);
      expect(rows, contains('same24'));
      expect(rows, contains('same35'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'bottom strip reveals from the bottom and anchors the scroll below the region',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      // 120 lines with changes at line 5 and line 100: run 1 hides rows 8..95
      // (lines 9..76, 88 rows, fold `8-96`); run 2 at the end hides rows
      // 103..119 (lines 104..120, 17 rows, fold `103-120`).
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
        ),
      );
      await tester.pump();
      final double lh = editableDiffLayoutAt(tester, 0).defaultLineHeight;
      expect(find.text('88 hidden lines'), findsNWidgets(2));
      expect(find.text('17 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['8-96', '103-120']);
      expect(editableDiffFoldRanges(tester, 1), <String>['8-96', '103-120']);
      expect(scroll.scrollTop, 0);

      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-below-original-6'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The 20 bottom rows of the first region are revealed; the end region is
      // untouched. Hidden rows are 8..75 => lines 9..76 (68 rows).
      expect(editableDiffFoldRanges(tester, 0), <String>['8-76', '103-120']);
      expect(editableDiffFoldRanges(tester, 1), <String>['8-76', '103-120']);
      // Rows were inserted below the band, so the shared offset moved down by
      // the 20 inserted rows to keep the content below steady.
      expect(scroll.scrollTop, closeTo(20 * lh, 0.01));
      // Both panes resolve their zones to the same content positions.
      expect(
        editableDiffLayoutAt(
          tester,
          0,
        ).resolvedZones.map((ResolvedViewZone z) => z.top).toList(),
        editableDiffLayoutAt(
          tester,
          1,
        ).resolvedZones.map((ResolvedViewZone z) => z.top).toList(),
      );
      final List<String> rows = editableDiffVisibleRowTexts(tester);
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
    await useTallDiffSurface(tester);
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
      ),
    );
    await tester.pump();

    // The band is a capture zone: tapping it must not move the caret.
    await tapInDiffBand(
      tester,
      viewport: 0,
      finder: find.text('32 hidden lines').first,
    );
    await tester.pump();
    expect(original.primarySelection.getPosition(), const Position(2, 1));
    expect(find.textContaining('hidden lines'), findsNothing);
    expect(editableDiffFoldRanges(tester, 0), isEmpty);
    expect(editableDiffFoldRanges(tester, 1), isEmpty);
    expect(editableDiffVisibleRowTexts(tester), contains('same4'));
    expect(editableDiffLayoutAt(tester, 0).resolvedZones, isEmpty);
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
        final List<FoldingRegion> originalFolds = editableDiffEditors(
          tester,
        )[0].collapsedRegions;
        // Both panes fold the same row window; only the anchors may shift.
        expect(
          editableDiffEditors(tester)[1].collapsedRegions.length,
          originalFolds.length,
        );
        return originalFolds;
      }

      // Nothing changed: upstream's single full-document region is dropped by
      // HideUnchangedRegions, so the document stays fully visible.
      expect(await pump('a\nb\nc\nd\ne\nf', 'a\nb\nc\nd\ne\nf'), isEmpty);

      // Everything changed: nothing to collapse.
      expect(await pump('a\nb\nc', 'x\ny\nz'), isEmpty);

      // Change at the end: hidden rows are lines 5..21 (17 rows), fold `4-21`.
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
        tailFolds
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['4-21'],
      );
      expect(find.text('17 hidden lines'), findsNWidgets(2));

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
        headFolds
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['1-17'],
      );
      // 16 rows are hidden (lines 2..17); line 1 and context lines 18..20 stay.
      expect(find.text('16 hidden lines'), findsNWidgets(2));
      expect(editableDiffVisibleRowTexts(tester), contains('same1'));
      expect(editableDiffVisibleRowTexts(tester), isNot(contains('same2')));
      expect(editableDiffVisibleRowTexts(tester), contains('same18'));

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
      expect(find.textContaining('hidden lines'), findsNothing);
      final List<FoldingRegion> twoRows = await pump(
        ten,
        tenModified,
        minimumLineCount: 2,
      );
      expect(
        twoRows
            .map((FoldingRegion r) => '${r.startLine}-${r.endLine}')
            .toList(),
        <String>['4-6'],
      );
      expect(find.text('2 hidden lines'), findsNWidgets(2));

      // contextLineCount 0 on a 22-line doc with changes at both ends: the
      // hidden middle grows to lines 2..21 (20 rows), fold `1-21`.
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
      expect(find.text('20 hidden lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clicking a breadcrumb reveals the hidden line from the bottom on both panes',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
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
          // Starts inside [5, 117) at modified line 100 and ends past it.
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
        ),
      );
      await tester.pump();

      expect(find.text('112 hidden lines'), findsNWidgets(2));
      expect(find.text('deepFeature'), findsNWidgets(2));
      expect(find.text('inner'), findsNothing);
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 117)),
        isTrue,
      );

      await tapInDiffBand(
        tester,
        viewport: 1,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-breadcrumb-modified-2-0'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Reveal from the bottom up to line 100: 17 rows become visible below the
      // band, leaving lines 5..99 (95 rows) hidden on both panes.
      expect(find.text('95 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['4-99']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-99']);
      final List<SemiCodeEditor> editors = editableDiffEditors(tester);
      // Upstream's breadcrumb handler only calls `showModifiedLine`; no reveal
      // / scroll target is set, so both panes stay on the current hunk (line
      // 1) rather than jumping to line 100.
      expect(editors[0].revealLine, 1);
      expect(editors[1].revealLine, 1);
      // The target line is now an ordinary visible row below the band.
      final List<String> rows = editableDiffVisibleRowTexts(tester);
      expect(rows, contains('same100'));
      expect(rows, isNot(contains('same99')));
      expect(rows, contains('same119'));
      // Line 100 is visible, so the symbol leaves the trail; the band and its
      // shrunken label stay.
      expect(find.text('deepFeature'), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>('editable-diff-unchanged-band-original-2'),
        ),
        findsOneWidget,
      );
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
      await useTallDiffSurface(tester);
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
        ),
      );
      await tester.pump();

      // Rows: change a/D1/D2, unchanged rows 1..24, change z. Hidden rows are
      // 6..23 => original lines 7..24 (fold `6-24`) and modified lines 5..22
      // (fold `4-22`), 18 rows each.
      expect(editableDiffFoldRanges(tester, 0), <String>['6-24']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-22']);
      // Both panes query the modified hidden range [5, 23).
      expect(source.queries, isNotEmpty);
      expect(
        source.queries.every((LineRange range) => range == LineRange(5, 23)),
        isTrue,
      );
      // The folds anchor on different model lines (original after line 6,
      // modified after line 4, because the modified side first spends two rows
      // on the deleted-line spacers), yet both bands land on the same view row:
      // the two panes stay aligned.
      final ResolvedViewZone originalBand = editableDiffLayoutAt(tester, 0)
          .resolvedZones
          .where((ResolvedViewZone z) => z.kind == ViewZoneKind.diffCollapsed)
          .single;
      final ResolvedViewZone modifiedBand = editableDiffLayoutAt(tester, 1)
          .resolvedZones
          .where((ResolvedViewZone z) => z.kind == ViewZoneKind.diffCollapsed)
          .single;
      expect(originalBand.spec.afterModelLine, 6);
      expect(modifiedBand.spec.afterModelLine, 4);
      expect(originalBand.top, modifiedBand.top);
      expect(find.text('18 hidden lines'), findsNWidgets(2));
      expect(find.text('Shifted'), findsNWidgets(2));
      // Run key lines: original `u1` = line 4, modified `u1` = line 2.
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
          height: 360,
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
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);
      expect(scroll.scrollTop, greaterThan(0));

      // Shift+F7 goes back exactly one hunk.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f7);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f7);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // Alt+F5 / Alt+Shift+F5 mirror the workbench next/previous-change
      // keybindings.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // `diffEditor.revert` reverts every hunk intersecting the modified
      // selection (bottom-up) in a single edit, restoring the original text.
      modified.setSelections(<Selection>[Selection(4, 1, 61, 1)]);
      expect(modified.executeCommand('diffEditor.revert'), isTrue);
      await tester.pump();
      expect(modified.value, original.value);
      expect(find.text('无差异'), findsOneWidget);
      // The original controller does not own the revert command.
      expect(original.executeCommand('diffEditor.revert'), isFalse);

      // Undo/redo restore and re-apply the edit through the toolbar buttons;
      // because the multi-hunk revert was one edit, one undo brings back both
      // changed lines.
      expect(modified.canUndo, isTrue);
      await tester.tap(
        find.byKey(const ValueKey<String>('editable-diff-undo')),
      );
      await tester.pump();
      expect(modified.value, modifiedLines.join('\n'));
      await tester.tap(
        find.byKey(const ValueKey<String>('editable-diff-redo')),
      );
      await tester.pump();
      expect(modified.value, original.value);

      // Restore a diff for the navigation-command assertions.
      modified.value = modifiedLines.join('\n');
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);
      expect(
        original.executeCommand('workbench.action.compareEditor.nextChange'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);
      expect(
        original.executeCommand(
          'workbench.action.compareEditor.previousChange',
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapse/show-all commands and the hide toggle drive the shared regions',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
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
        ),
      );
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      // The toggle is view-only, so it works on either (read-write) controller.
      expect(modified.readOnly, isFalse);
      expect(
        original.executeCommand('diffEditor.toggleCollapseUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));

      // showAllUnchangedRegions unfolds every run without turning the option off.
      expect(
        modified.executeCommand('diffEditor.showAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      expect(editableDiffFoldRanges(tester, 0), isEmpty);
      expect(editableDiffFoldRanges(tester, 1), isEmpty);
      expect(editableDiffVisibleRowTexts(tester), contains('same4'));

      // collapseAllUnchangedRegions folds them again.
      expect(
        modified.executeCommand('diffEditor.collapseAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));

      // A top reveal followed by collapseAll resets the partial reveal too.
      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-above-original-2'),
        ),
      );
      await tester.pump();
      expect(find.text('12 hidden lines'), findsNWidgets(2));
      expect(
        modified.executeCommand('diffEditor.collapseAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('revealLineCount controls each partial step', (
    WidgetTester tester,
  ) async {
    await useTallDiffSurface(tester);
    final MonacoEditorController original = MonacoEditorController(
      text: _original40().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified40().join('\n'),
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
          hideUnchangedRegions: true,
          revealLineCount: 5,
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    final double lh = editableDiffLayoutAt(tester, 0).defaultLineHeight;
    expect(find.text('32 hidden lines'), findsNWidgets(2));

    // First top step reveals 5 rows: hidden rows 9..35 => lines 10..36.
    await tapInDiffBand(
      tester,
      viewport: 0,
      finder: find.byKey(
        const ValueKey<String>('editable-diff-reveal-above-original-2'),
      ),
    );
    await tester.pump();
    expect(find.text('27 hidden lines'), findsNWidgets(2));
    expect(editableDiffFoldRanges(tester, 0), <String>['9-36']);
    expect(editableDiffFoldRanges(tester, 1), <String>['9-36']);
    List<String> rows = editableDiffVisibleRowTexts(tester);
    expect(rows, contains('same8'));
    expect(rows, isNot(contains('same9')));

    // Second top step reveals 5 more: hidden rows 14..35 => lines 15..36.
    await tapInDiffBand(
      tester,
      viewport: 0,
      finder: find.byKey(
        const ValueKey<String>('editable-diff-reveal-above-original-2'),
      ),
    );
    await tester.pump();
    expect(find.text('22 hidden lines'), findsNWidgets(2));
    expect(editableDiffFoldRanges(tester, 0), <String>['14-36']);
    expect(editableDiffFoldRanges(tester, 1), <String>['14-36']);

    // A bottom step reveals 5 rows below the band and anchors the scroll:
    // hidden rows 14..30 => lines 15..31 (17 rows).
    await tapInDiffBand(
      tester,
      viewport: 0,
      finder: find.byKey(
        const ValueKey<String>('editable-diff-reveal-below-original-2'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('17 hidden lines'), findsNWidgets(2));
    expect(editableDiffFoldRanges(tester, 0), <String>['14-31']);
    expect(scroll.scrollTop, closeTo(5 * lh, 0.01));
    rows = editableDiffVisibleRowTexts(tester);
    expect(rows, contains('same31'));
    expect(rows, isNot(contains('same30')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('diffTheme overrides the themed diff palette', (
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
              const ValueKey<String>('editable-diff-unchanged-band-original-2'),
            ),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (bandBox.decoration as BoxDecoration).color,
      const Color(0xFF010203),
    );
    final Text label = tester.widget<Text>(find.text('32 hidden lines').first);
    expect(label.style?.color, const Color(0xFF040506));
    // The pane divider and the hunk bar border share the same diff palette.
    expect(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is Container &&
            widget.color == const Color(0xFF0D0E0F) &&
            widget.constraints == const BoxConstraints.tightFor(width: 1),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
