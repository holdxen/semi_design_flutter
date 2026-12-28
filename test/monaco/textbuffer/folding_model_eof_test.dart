// wave165 `FoldingModel` residuals: `setRegions` end-of-document semantics
// and the explicit host range list following content edits across
// `FoldingModel` and `SemiCodeEditor`.
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/foldingModel.ts:132-136`
//    (`FoldingModel.update`): `FoldingRegions.sanitizeAndMerge(newRegions,
//    foldedOrManualRanges, this._textModel.getLineCount(), selection)` — the
//    model's line count is `maxLineNumber`.
//  * `src/vs/editor/contrib/folding/browser/foldingRanges.ts:308,375-379`
//    (`sanitizeAndMerge`): a range is accepted only when
//    `useRange.endLineNumber <= maxLineNumber` (`maxLineNumber ??
//    Number.MAX_VALUE`); a range past the document end is DISCARDED, not
//    shortened (upstream `foldingRanges.test.ts:116-137` `sanitizeAndMerge1`
//    has `(90, 101)` dropped with `maxLineNumber = 100`).
//  * `src/vs/editor/contrib/folding/browser/foldingModel.ts:138-159`
//    (`updatePost`): the merged result is decorated; the decorations use
//    `NeverGrowsWhenTypingAtEdges` (`foldingDecorations.ts`) and the text
//    model tracks them, so a fold follows an edit above it and a multi-line
//    delete that leaves the end past EOF leaves a tracked range that the
//    next `update` drops through `endLineNumber > maxLineNumber`.
//  * `src/vs/editor/contrib/folding/browser/foldingModel.ts:213-236`
//    (`_currentFoldedOrManualRanges`): list B is built from the tracked
//    decoration range (`decRange.startLineNumber .. decRange.endLineNumber`);
//    the folded range's own remembered start/end is not used.
//  * `src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts:75-82`
//    (`collectSyntaxRanges`): provider ranges are filtered
//    `start > 0 && end > start && end <= nLines` before `sanitizeRanges`,
//    so a provider never reports a range past EOF; the merge's line-count
//    guard is what drops stale list-B ranges instead.
//  * `src/vs/editor/contrib/folding/browser/folding.ts:299-301,331-333`:
//    `onDidChangeModelContent` re-runs the provider (`triggerFoldingModelChanged`
//    -> `foldingModel.update(foldingRanges, toSelectedLines(selections))`);
//    the tracked model is not reset to the provider's old line numbers.
//  * `src/vs/editor/contrib/folding/browser/folding.ts:1152-1184`
//    (`FoldRangeFromSelectionAction`): a manual range is added to the
//    folding model itself (`updatePost`), so after an edit above it the
//    manual range's decoration range moves with the tracked fold.
//  * `src/vs/editor/contrib/folding/browser/indentRangeProvider.ts`:
//    `computeRanges` only collects folds of lines of the model (an
//    indentation fold of the last line cannot end past EOF).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

typedef _Expected = (
  int start,
  int end,
  bool collapsed,
  FoldingRegionSource source,
);

typedef _HostExpected = (
  int start,
  int end,
  bool collapsed,
  FoldingRegionSource source,
);

List<_Expected> _shape(List<FoldingRegion> regions) => <_Expected>[
  for (final FoldingRegion region in regions)
    (region.startLine, region.endLine, region.isCollapsed, region.source),
];

List<_HostExpected> _hostShape(WidgetTester tester) => <_HostExpected>[
  for (final FoldingRegion r in _regions(tester))
    (r.startLine, r.endLine, r.isCollapsed, r.source),
];

void _edit(
  Document doc,
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
  String text,
) {
  doc.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      Range(startLine, startColumn, endLine, endColumn),
      text,
      false,
      false,
      false,
    ),
  ]);
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

List<FoldingRegion> _regions(WidgetTester tester) =>
    _state(tester).foldingRegionsForTest;

List<int> _rowNumbers(WidgetTester tester) {
  final List<int> rows = tester
      .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
      .map((EditorLineWidget widget) => widget.line.lineNumber)
      .toList();
  rows.sort();
  return rows;
}

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  // Ten lines a..j: line n is the nth letter.
  const String tenLines = 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj';

  group('FoldingModel.setRegions end-of-document (upstream '
      'foldingModel.ts:132-136 + foldingRanges.ts:375-379)', () {
    late Document doc;
    late FoldingModel folds;

    setUp(() {
      doc = Document.create(tenLines);
      folds = FoldingModel(doc);
    });

    tearDown(() {
      folds.dispose();
      doc.dispose();
    });

    test('an incoming range ending past EOF is dropped, not clamped', () {
      // `sanitizeAndMerge`: `useRange.endLineNumber <= maxLineNumber`; the
      // merge is not asked to shorten the range. The 10-line document's
      // previous behaviour (clamp 3..99 to 3..10) is gone.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 11),
      ]);
      expect(folds.regions(), isEmpty);
    });

    test('an incoming range with start past EOF is dropped too', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 11, endLine: 12),
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 4, false, FoldingRegionSource.provider),
      ]);
    });

    test('end == lineCount is accepted; a straddling end one line past is '
        'dropped', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 3, endLine: 10),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (3, 10, false, FoldingRegionSource.provider),
      ]);

      // 4..11 crosses the last line: dropped instead of clamping to 4..10.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 11),
      ]);
      expect(folds.regions(), isEmpty);
    });

    test('a user-defined range past EOF is dropped, while a provider range it '
        'only crosses at EOF stays', () {
      // List B user-defined 8..12 is invalid (`end > maxLineNumber` at the
      // acceptance step, `foldingRanges.ts:375-379`). Provider 1..6 is not
      // crossed by B (B starts at 8 > 6, `foldingRanges.ts:357`) and is kept;
      // provider 5..8 starts before B and is contained by B's start? no — B
      // starts after it, lookahead `prescanB.startLineNumber > nextA.endLineNumber`
      // (8 > 8 false) sees a user-defined B whose end 12 > 8: the provider
      // range is skipped (`foldingRanges.ts:361-364`), and B is then dropped
      // by the line-count guard, so 5..8 is lost too.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 6),
        FoldingRegion(startLine: 5, endLine: 8),
        FoldingRegion(
          startLine: 8,
          endLine: 12,
          source: FoldingRegionSource.userDefined,
        ),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 6, false, FoldingRegionSource.provider),
      ]);
    });

    test('a collapsed range tracked to EOF after a multi-line delete is read '
        'inside the document and kept collapsed', () {
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 7, endLine: 10, isCollapsed: true),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (7, 10, true, FoldingRegionSource.provider),
      ]);

      // Delete text from line 8 through the end of line 10 (`Range(8,1,10,2)`
      // leaves the 8-line document a..h). The tracked decoration's end
      // offset stays inside the buffer and its read range is 7..8; the
      // decoration range never exceeds the line count (upstream
      // `getDecorationRange` -> `pieceTreeBase.getPositionAt` clamps an offset
      // at EOF the same way), so `setRegions` never sees a past-EOF B range.
      _edit(doc, 8, 1, 10, 2, '');
      expect(doc.getLineCount(), 8);
      expect(_shape(folds.regions()), <_Expected>[
        (7, 8, true, FoldingRegionSource.provider),
      ]);

      // The provider refresh carries the same span (`setRegions` keeps the
      // tracked collapsed B range); a provider range that would end past
      // EOF is still dropped by the merge (`sanitizeAndMerge`, maxLineNumber).
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 7, endLine: 8),
        FoldingRegion(startLine: 1, endLine: 99),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (7, 8, true, FoldingRegionSource.provider),
      ]);
    });

    test('a host manual range past EOF is dropped by addManualRanges without '
        'clamping', () {
      folds.addManualRanges(const <FoldingRegion>[
        FoldingRegion(startLine: 8, endLine: 12, isManual: true),
        FoldingRegion(startLine: 2, endLine: 4, isManual: true),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (2, 4, false, FoldingRegionSource.userDefined),
      ]);
    });
  });

  group('SemiCodeEditor explicit host ranges follow content edits '
      '(upstream foldingModel.ts:138-159 tracked decorations)', () {
    testWidgets('a host fold shifts down when a line is inserted above it', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 3, endLine: 6, isCollapsed: true),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_rowNumbers(tester), <int>[1, 2, 3, 7, 8]);

      // Insert a line at document start: the tracked folding decoration
      // (upstream `FoldingModel.updatePost`, NeverGrowsWhenTypingAtEdges)
      // moves 3..6 -> 4..7 and stays collapsed; the host list is not
      // re-installed at its stale lines.
      _edit(controller.model, 1, 1, 1, 1, 'header\n');
      await tester.pump();

      expect(_hostShape(tester), <_HostExpected>[
        (4, 7, true, FoldingRegionSource.provider),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 3, 4, 8, 9]);
      expect(_foldToggle(4), findsOneWidget);
    });

    testWidgets('a host fold grows with a line inserted inside it and is '
        'untouched by an insert below', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 2, endLine: 4, isCollapsed: true),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_rowNumbers(tester), <int>[1, 2, 5, 6, 7]);

      // Insert inside the fold (after line 3): the tracked range grows
      // 2..4 -> 2..5.
      _edit(controller.model, 3, 1, 3, 1, 'inside\n');
      await tester.pump();
      expect(_hostShape(tester), <_HostExpected>[
        (2, 5, true, FoldingRegionSource.provider),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 6, 7, 8]);

      // Insert below the fold (after the last line): 2..5 stays.
      _edit(controller.model, 8, 2, 8, 2, '\nbelow');
      await tester.pump();
      expect(_hostShape(tester), <_HostExpected>[
        (2, 5, true, FoldingRegionSource.provider),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 6, 7, 8, 9]);
    });

    testWidgets('a host manual fold follows an edit above it', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(
                startLine: 4,
                endLine: 6,
                isCollapsed: true,
                isManual: true,
              ),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_regions(tester).single.isManual, isTrue);

      // Upstream `FoldRangeFromSelectionAction` adds the manual range to the
      // folding model (`folding.ts:1177-1182` `updatePost`), so its tracked
      // decoration follows the edit like any fold.
      _edit(controller.model, 1, 1, 1, 1, 'header\n');
      await tester.pump();
      expect(_regions(tester).single.isManual, isTrue);
      expect(_hostShape(tester), <_HostExpected>[
        (5, 7, true, FoldingRegionSource.userDefined),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 3, 4, 5, 8, 9]);
    });

    testWidgets('an insert above an uncollapsed host fold moves it and it '
        'can still be folded at the new start line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 2, endLine: 5),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (2, 5, false, FoldingRegionSource.provider),
      ]);

      _edit(controller.model, 1, 1, 1, 1, 'header\n');
      await tester.pump();
      expect(_hostShape(tester), <_HostExpected>[
        (3, 6, false, FoldingRegionSource.provider),
      ]);
      expect(_foldToggle(2), findsNothing);
      await tester.tap(_foldToggle(3));
      await tester.pump();
      expect(_hostShape(tester), <_HostExpected>[
        (3, 6, true, FoldingRegionSource.provider),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 3, 7]);
    });
  });

  group('FoldingModel explicit host list tracking (model-only)', () {
    test('updatePost decorations follow edits like setRegions regions', () {
      final Document doc = Document.create(tenLines);
      final FoldingModel folds = FoldingModel(doc);
      addTearDown(() {
        folds.dispose();
        doc.dispose();
      });

      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 6, isCollapsed: true),
      ]);
      _edit(doc, 1, 1, 1, 1, 'header\n');
      expect(_shape(folds.regions()), <_Expected>[
        (5, 7, true, FoldingRegionSource.provider),
      ]);
      expect(folds.isCollapsed(5), isTrue);
    });

    test('a host list re-installed at its original lines after an edit is '
        'the host list, not the moved projection', () {
      final Document doc = Document.create(tenLines);
      final FoldingModel folds = FoldingModel(doc);
      addTearDown(() {
        folds.dispose();
        doc.dispose();
      });

      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 6),
      ]);
      _edit(doc, 1, 1, 1, 1, 'header\n');
      expect(_shape(folds.regions()), <_Expected>[
        (5, 7, false, FoldingRegionSource.provider),
      ]);

      // Re-installing (host rebuild / `foldingMaximumRegions` change) puts
      // the host's spans back; the moved projection is not kept.
      folds.updatePost(const <FoldingRegion>[
        FoldingRegion(startLine: 4, endLine: 6),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (4, 6, false, FoldingRegionSource.provider),
      ]);
    });
  });

  group('FoldingModel host-list provider re-merge after an edit', () {
    test('a provider refresh after an edit merges against the moved tracked '
        'fold (FoldingModel.update)', () {
      final Document doc = Document.create('a\nb\nc\nd\ne\nf');
      final FoldingModel folds = FoldingModel(doc);
      addTearDown(() {
        folds.dispose();
        doc.dispose();
      });

      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
      folds.setCollapsed(1, collapsed: true);

      // Insert above: tracked range 1..4 -> 2..5 with its collapsed flag.
      _edit(doc, 1, 1, 1, 1, 'header\n');
      expect(_shape(folds.regions()), <_Expected>[
        (2, 5, true, FoldingRegionSource.provider),
      ]);

      // Provider still reports the old 1..4; B (tracked) is 2..5 collapsed.
      // A 1..4 and B 2..5: A is accepted (2 > 4 false; starts inside 1..4 and
      // does not end past it), B 2..5 is rejected by the containment check.
      folds.setRegions(const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 4),
      ]);
      expect(_shape(folds.regions()), <_Expected>[
        (1, 4, false, FoldingRegionSource.provider),
      ]);
    });
  });

  group('SemiCodeEditor host fold with foldingRangeService', () {
    testWidgets('explicit host ranges still win over the service and follow '
        'edits', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _FixedFoldingProvider provider = _FixedFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 2)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRangeService: service,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 3, endLine: 5, isCollapsed: true),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(provider.calls, 0);
      expect(_hostShape(tester), <_HostExpected>[
        (3, 5, true, FoldingRegionSource.provider),
      ]);

      _edit(controller.model, 1, 1, 1, 1, 'header\n');
      await _settle(tester);
      expect(provider.calls, 0);
      expect(_hostShape(tester), <_HostExpected>[
        (4, 6, true, FoldingRegionSource.provider),
      ]);
      expect(_rowNumbers(tester), <int>[1, 2, 3, 4, 7, 8, 9]);
    });
  });

  group('SemiCodeEditor host maximum-regions cap after an edit', () {
    testWidgets('raising foldingMaximumRegions after a content edit '
        're-installs the moved host spans, with no stale duplicate', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: MonacoEditorOptions(foldingMaximumRegions: 1),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 2, endLine: 7),
              FoldingRegion(startLine: 3, endLine: 5, isManual: true),
            ],
          ),
        ),
      );
      await _settle(tester);
      // Cap 1 keeps provider 2..7; manual 3..5 nests inside it.
      expect(_hostShape(tester), <_HostExpected>[
        (2, 7, false, FoldingRegionSource.provider),
        (3, 5, false, FoldingRegionSource.userDefined),
      ]);

      // Insert a line at the top: the tracked fold moves to 3..8 and the
      // manual fold to 4..6.
      _edit(controller.model, 1, 1, 1, 1, 'header\n');
      await tester.pump();
      expect(_hostShape(tester), <_HostExpected>[
        (3, 8, false, FoldingRegionSource.provider),
        (4, 6, false, FoldingRegionSource.userDefined),
      ]);

      // Raise the cap: the full host list was shifted by the edit's line
      // delta, so the reinstalled provider range is 3..8 (no stale 2..7 next
      // to the moved one) and the manual range is 4..6.
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 3,
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (3, 8, false, FoldingRegionSource.provider),
        (4, 6, false, FoldingRegionSource.userDefined),
      ]);
    });

    testWidgets('a manual host range the merge rejected is not retained in '
        'the full list across a cap change', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: MonacoEditorOptions(foldingMaximumRegions: 1),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 1, endLine: 8),
              FoldingRegion(
                startLine: 1,
                endLine: 4,
                isManual: true,
                isCollapsed: true,
              ),
              // Manual 3..8 starts inside manual 1..4 and ends past it:
              // rejected by `sanitizeAndMerge`'s containment check.
              FoldingRegion(startLine: 3, endLine: 8, isManual: true),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (1, 4, true, FoldingRegionSource.userDefined),
      ]);

      // A cap change re-installs the full host list; the rejected manual
      // range is still rejected by the merge and never enters the live model.
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 5,
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (1, 4, true, FoldingRegionSource.userDefined),
      ]);
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 1,
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (1, 4, true, FoldingRegionSource.userDefined),
      ]);
    });

    testWidgets('a provider range ending past EOF in the host list is dropped '
        'by the merge, not clamped, and does not come back on a cap change', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: MonacoEditorOptions(foldingMaximumRegions: 10),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              // Provider stand-in: `sanitizeRanges` filters `end <= nLines`
              // (`collectSyntaxRanges`, `syntaxRangeProvider.ts:77-81`), so
              // 2..99 never reaches the model.
              FoldingRegion(startLine: 2, endLine: 99),
              FoldingRegion(startLine: 3, endLine: 5),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (3, 5, false, FoldingRegionSource.provider),
      ]);

      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 3,
      );
      await _settle(tester);
      expect(_hostShape(tester), <_HostExpected>[
        (3, 5, false, FoldingRegionSource.provider),
      ]);
    });
  });
}

/// A fixed provider for the host-over-provider test.
class _FixedFoldingProvider implements FoldingRangeProvider {
  _FixedFoldingProvider(this.ranges);

  final List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return ranges;
  }
}
