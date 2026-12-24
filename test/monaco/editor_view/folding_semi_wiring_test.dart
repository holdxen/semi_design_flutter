// wave152 SemiCodeEditor folding wiring: the live `editor.foldingMaximumRegions`
// reaches the upstream collectors; the semi layer does not re-limit.
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/folding.ts:155-163`:
//    `editor.foldingMaximumRegions` (and folding / foldingStrategy) changes
//    call `onModelChanged`, which disposes the `rangeProvider` and rebuilds
//    the folding model, so the provider is queried again and the indentation
//    collector is re-run with the new limit.
//  * `src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts`:
//    `collectSyntaxRanges` -> `sanitizeRanges(rangeData, foldingRangesLimit)`
//    sorts by start/rank, dedupes equal starts, sanitizes crossings and
//    truncates inside its `RangesCollector` (`:125-168`). The syntax provider
//    reads the limit from the editor's `RangesLimitReporter`.
//  * `src/vs/editor/contrib/folding/browser/indentRangeProvider.ts`:
//    `IndentRangeProvider` is constructed with the same limit reporter, so
//    `computeRanges` (`computeIndentRanges` in the port) truncates with the
//    indentation histogram *while collecting* — its selection differs from
//    the port's old post-hoc `limitFoldingRanges` tree-nesting approximation.
//  * `src/vs/editor/contrib/folding/browser/foldingRanges.ts:301-392`:
//    `FoldingRegions.sanitizeAndMerge` merges the provider ranges with the
//    user-defined (`isManual`) ranges: a manual range wins at an equal start
//    and discards a provider range it crosses past; manual ranges sit outside
//    the provider `foldingMaximumRegions` cap.
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts:
//    313-320,402-407`: the sticky folding candidate's `SyntaxRangeProvider`
//    gets the same editor limit reporter, so its source is the same capped
//    `FoldingRegions` set (an array stays PRESENT even when the cap drops
//    everything).
//
// The port used to pass the default limit to `computeIndentRanges` /
// `provideFoldingRangesOrNull` and then re-limit with `limitFoldingRanges`
// (and re-truncate cached ranges on option changes, which could not restore
// ranges when the cap was raised). These tests pin the corrected wiring.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_folding_source.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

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

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

List<FoldingRegion> _foldModel(WidgetTester tester) =>
    _state(tester).foldingRegionsForTest;

List<(int, int)> _spans(WidgetTester tester) =>
    _foldModel(tester)
        .map((FoldingRegion r) => (r.startLine, r.endLine))
        .toList();

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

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

/// Records the `foldingMaximumRegions` the editor passes to
/// `FoldingRangeService.provideFoldingRangesOrNull` (upstream: the syntax
/// provider's `RangesLimitReporter.limit`).
class _RecordingFoldingService extends FoldingRangeService {
  int calls = 0;
  int? lastLimit;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRangesOrNull({
    required MonacoEditorController controller,
    CancellationToken? token,
    int foldingMaximumRegions = maxFoldingRegionsDefault,
  }) {
    calls++;
    lastLimit = foldingMaximumRegions;
    return super.provideFoldingRangesOrNull(
      controller: controller,
      token: token,
      foldingMaximumRegions: foldingMaximumRegions,
    );
  }
}

/// 4 lines whose two indentation folds (1..2 at indent 2, 3..4 at indent 1)
/// are both level 0: the upstream indent collector's histogram keeps the
/// shallower-indent `3..4` with limit 1, while the port's former post-hoc
/// tree-nesting `limitFoldingRanges` kept the first range `1..2`.
const String _indentLimitText = '  x\n   x\n x\n  x';

void main() {
  testWidgets('host foldingRegions: equal starts keep the outer range', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf',
      options: MonacoEditorOptions(foldingMaximumRegions: 10),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 4),
            FoldingRegion(startLine: 1, endLine: 6),
            FoldingRegion(startLine: 3, endLine: 4),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _spans(tester),
      <(int, int)>[(1, 6), (3, 4)],
      reason:
          'upstream sanitizeRanges sorts equal start lines outer-first and '
          'keeps only the first range for a start line',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
  });

  testWidgets('host foldingRegions: a crossing range stays at its level', (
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
            FoldingRegion(startLine: 1, endLine: 5),
            FoldingRegion(startLine: 3, endLine: 7),
            FoldingRegion(startLine: 6, endLine: 8),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _spans(tester),
      <(int, int)>[(1, 5), (3, 7), (6, 8)],
      reason:
          'upstream sanitizeRanges keeps a range that starts inside `top` and '
          'ends past it at the current nesting level (the crossing range does '
          'not replace `top`); the following range starts after `top` ends and '
          'is a top-level sibling',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(6), findsOneWidget);
  });

  testWidgets('host foldingRegions: limit maps kept ranks back to originals', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 5, endLine: 6),
            FoldingRegion(
              startLine: 1,
              endLine: 2,
              kind: FoldingRegionKind.comment,
            ),
            FoldingRegion(
              startLine: 3,
              endLine: 4,
              kind: FoldingRegionKind.region,
            ),
            // Impossible range (past the document): dropped before the limit,
            // like `collectSyntaxRanges`' `end <= nLines` filter.
            FoldingRegion(startLine: 1, endLine: 9),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _foldModel(tester)
          .map((FoldingRegion r) => (r.startLine, r.endLine, r.kind))
          .toList(),
      <(int, int, FoldingRegionKind?)>[
        (1, 2, FoldingRegionKind.comment),
        (3, 4, FoldingRegionKind.region),
      ],
      reason:
          'sorted by start, the collector keeps rank 0 and rank 1; mapping '
          'through MonacoFoldingRange.rank returns the original host regions '
          'with their kinds, and the impossible range never consumes a slot',
    );
    expect(_foldToggle(5), findsNothing);
  });

  testWidgets('host manual ranges merge like sanitizeAndMerge', (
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
            // Provider stand-in: 1..7 is the one slot the cap allows.
            FoldingRegion(startLine: 1, endLine: 7),
            FoldingRegion(startLine: 3, endLine: 5),
            FoldingRegion(startLine: 6, endLine: 8),
            // Manual ranges sit outside the provider cap:
            //  * 1..4 has the same start as provider 1..7 (manual wins);
            //  * 3..8 crosses provider 3..5 and manual 1..4's end.
            FoldingRegion(
              startLine: 1,
              endLine: 4,
              isManual: true,
              isCollapsed: true,
            ),
            FoldingRegion(startLine: 3, endLine: 8, isManual: true),
          ],
        ),
      ),
    );
    await _settle(tester);

    // Provider list after sanitize + limit 1: only 1..7 (level 0).
    // Merge with manual [1..4, 3..8]:
    //  * manual 1..4 wins the equal start with provider 1..7;
    //  * manual 3..8 starts inside manual 1..4 and ends past it -> rejected by
    //    the containment check (upstream sanitizeAndMerge's invalid range);
    //  * provider 1..7 was already dropped at the equal start.
    expect(
      _foldModel(tester)
          .map(
            (FoldingRegion r) =>
                (r.startLine, r.endLine, r.isManual, r.isCollapsed),
          )
          .toList(),
      <(int, int, bool, bool)>[(1, 4, true, true)],
      reason:
          'manual ranges are merged after the provider cap (they do not '
          'consume its budget), win at equal starts, and the merge rejects '
          'crossings/equal starts like upstream sanitizeAndMerge',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsNothing);
  });

  testWidgets('manual contained in a provider range keeps both', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng\nh',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 8),
            FoldingRegion(startLine: 2, endLine: 7),
            FoldingRegion(startLine: 3, endLine: 5, isManual: true),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _spans(tester),
      <(int, int)>[(1, 8), (2, 7), (3, 5)],
      reason:
          'upstream sanitizeAndMerge keeps a provider range containing a '
          'user-defined range; the manual range still sits outside the cap '
          '(the cap keeps both provider levels 0 and 1)',
    );
    expect(
      _state(tester).stickyFoldingSourceForTest.regions!
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(1, 8), (2, 7), (3, 5)],
    );
  });

  testWidgets('provider path receives foldingMaximumRegions and recomputes', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    final _RecordingFoldingService service = _RecordingFoldingService();
    final _FixedFoldingProvider provider = _FixedFoldingProvider(
      const <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
        MonacoFoldingRange(startLine: 3, endLine: 4),
        MonacoFoldingRange(startLine: 5, endLine: 6),
      ],
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRangeService: service),
      ),
    );
    await _settle(tester);

    expect(service.calls, 1);
    expect(service.lastLimit, 2);
    expect(_spans(tester), <(int, int)>[(1, 2), (3, 4)]);
    List<(int, int)> cached() =>
        _state(tester).lastComputedFoldingRangesForTest
            .map((MonacoFoldingRange r) => (r.startLine, r.endLine))
            .toList();
    expect(cached(), <(int, int)>[(1, 2), (3, 4)]);

    controller.options = controller.options.copyWith(foldingMaximumRegions: 1);
    await _settle(tester);
    expect(service.calls, 2, reason: 'option change recomputes');
    expect(service.lastLimit, 1);
    expect(_spans(tester), <(int, int)>[(1, 2)]);
    expect(cached(), <(int, int)>[
      (1, 2),
    ], reason: 'the cached computed ranges are the capped collector result');

    controller.options = controller.options.copyWith(foldingMaximumRegions: 4);
    await _settle(tester);
    expect(service.calls, 3, reason: 'raising the cap recomputes');
    expect(service.lastLimit, 4);
    expect(_spans(tester), <(int, int)>[(1, 2), (3, 4), (5, 6)]);
    expect(cached(), <(int, int)>[
      (1, 2),
      (3, 4),
      (5, 6),
    ], reason: 'the recomputed cache holds the restored ranges too');
    expect(
      _spans(tester),
      <(int, int)>[(1, 2), (3, 4), (5, 6)],
      reason:
          'a raised cap restores the ranges the previous capped query dropped',
    );
    expect(_foldToggle(5), findsOneWidget);
  });

  testWidgets('indent path applies foldingMaximumRegions in the collector', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentLimitText,
      options: MonacoEditorOptions(foldingMaximumRegions: 1),
    );
    addTearDown(controller.dispose);
    // The upstream collector is the oracle: limit 1 keeps the shallower-indent
    // `3..4`, not the first same-level range.
    expect(
      computeIndentRanges(
        controller.model,
        tabSize: controller.tabSize,
        foldingRules: controller.languageConfiguration?.foldingRules,
        foldingMaximumRegions: 1,
      ).map((MonacoFoldingRange r) => (r.startLine, r.endLine)).toList(),
      <(int, int)>[(3, 4)],
    );
    expect(
      limitFoldingRanges(
        computeIndentRanges(controller.model, tabSize: controller.tabSize),
        1,
      ).map((MonacoFoldingRange r) => (r.startLine, r.endLine)).toList(),
      <(int, int)>[(1, 2)],
      reason: 'the old post-hoc tree-nesting limit selected a different range',
    );

    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await _settle(tester);
    expect(_spans(tester), <(int, int)>[(3, 4)]);
    expect(_foldToggle(1), findsNothing);
    expect(_foldToggle(3), findsOneWidget);

    controller.options = controller.options.copyWith(foldingMaximumRegions: 4);
    await _settle(tester);
    expect(_spans(tester), <(int, int)>[
      (1, 2),
      (3, 4),
    ], reason: 'raising the cap recomputes the indentation collector');
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
  });

  testWidgets('sticky provider source is the sanitized set, not re-limited', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: List<String>.generate(10, (int i) => 'l$i').join('\n'),
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    final _RecordingFoldingService service = _RecordingFoldingService();
    final _FixedFoldingProvider provider = _FixedFoldingProvider(
      const <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 10),
        MonacoFoldingRange(startLine: 3, endLine: 8),
        MonacoFoldingRange(startLine: 4, endLine: 12),
        MonacoFoldingRange(startLine: 5, endLine: 6),
      ],
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    // `collectSyntaxRanges` drops `4..12` (end > lineCount) before the
    // collector; sanitize then assigns levels 0 (1..10), 1 (3..8), 2 (5..6).
    // With limit 2 the collector keeps levels 0 and 1: `1..10`, `3..8`.
    expect(
      sanitizeFoldingRanges(
        provider.ranges,
        limit: 2,
        lineCount: controller.model.getLineCount(),
      ).map((MonacoFoldingRange r) => (r.startLine, r.endLine)).toList(),
      <(int, int)>[(1, 10), (3, 8)],
    );
    // The old semi path re-limited the raw provider array with the tree
    // approximation: `1..10` and the impossible `4..12` (levels 0/1), a
    // different set from the collector's sanitized result.
    expect(
      limitFoldingRanges(
        provider.ranges,
        2,
      ).map((MonacoFoldingRange r) => (r.startLine, r.endLine)).toList(),
      <(int, int)>[(1, 10), (4, 12)],
    );

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRangeService: service),
      ),
    );
    await _settle(tester);
    expect(service.lastLimit, 2);
    expect(_spans(tester), <(int, int)>[(1, 10), (3, 8)]);
    expect(
      _state(tester).stickyFoldingSourceForTest.regions!
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(1, 10), (3, 8)],
      reason:
          'the sticky source maps the same capped provider result directly; '
          're-applying `limitFoldingRanges` would diverge from the collector',
    );
  });

  testWidgets('provider sticky source stays valid and restores on raise', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 0),
    );
    addTearDown(controller.dispose);
    final _RecordingFoldingService service = _RecordingFoldingService();
    final _FixedFoldingProvider provider = _FixedFoldingProvider(
      const <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
        MonacoFoldingRange(startLine: 3, endLine: 4),
      ],
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRangeService: service),
      ),
    );
    await _settle(tester);

    final StickyFoldingSource empty = _state(tester).stickyFoldingSourceForTest;
    expect(service.lastLimit, 0);
    expect(empty.isPresent, isTrue);
    expect(empty.regions, isEmpty);
    expect(_foldModel(tester), isEmpty);

    controller.options = controller.options.copyWith(foldingMaximumRegions: 2);
    await _settle(tester);
    expect(service.lastLimit, 2);
    expect(
      _state(tester).stickyFoldingSourceForTest.regions!
          .map((FoldingRegion r) => r.startLine)
          .toList(),
      <int>[1, 3],
    );
    expect(
      _foldModel(tester).map((FoldingRegion r) => r.startLine).toList(),
      <int>[1, 3],
    );
  });
}
