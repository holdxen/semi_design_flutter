// `FoldingController.getRangeProvider` always keeps the indentation fallback.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/folding.ts:280-292`
//    (`getRangeProvider`): `this.rangeProvider = indentRangeProvider; //
//    fallback`; `auto` uses a `SyntaxRangeProvider(..., fallbackRangeProvider =
//    indentRangeProvider)` only when at least one provider matches, otherwise
//    the indentation provider itself.
//  * `folding.ts:289` and `syntaxRangeProvider.ts:48-61`: an all-null provider
//    result falls back to indentation.
//  * `folding.ts:62-89` (`FoldingController.onModelChanged`): registering no
//    service at all does not disable folding; the editor still computes
//    indentation folds.
//  * Sticky scroll (`stickyScrollModelProvider.ts:386-417`): its syntax
//    folding candidate is built with `fallbackRangeProvider = undefined`, so
//    indentation folds are NOT a valid syntax folding source; the candidate is
//    INVALID and the sticky chain uses its own indentation candidate.
//
// The port used to make computed folds opt-in: `_computedFoldingSourceEnabled`
// was only true with a `FoldingRangeService` or the explicit `indentation`
// strategy, so a plain editor (no service, `auto`) had no folds at all. Now
// the absence of an explicit host list always enables the computed path:
// matching providers when a service is supplied, the indentation fallback
// otherwise. An explicit host list still wins on both the normal model and the
// sticky folding candidate.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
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

List<EditorLine> _rows(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .map((EditorLineWidget widget) => widget.line)
    .toList();

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

const String _indentedText = 'def a():\n    b = 1\n    c = 2\nd = 3';

class _CountingFoldingProvider implements FoldingRangeProvider {
  _CountingFoldingProvider(this.ranges);

  List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (token.isCancelled) return null;
    return ranges;
  }
}

void main() {
  testWidgets('no service and auto strategy falls back to indentation', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller)),
    );
    await _settle(tester);

    expect(
      _state(tester).foldingRegionsForTest
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(1, 3)],
      reason:
          'upstream `getRangeProvider` falls back to `IndentRangeProvider` '
          'even when the host supplies no folding service',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(2), findsNothing);
    expect(
      _state(tester).stickyFoldingSourceForTest.isPresent,
      isFalse,
      reason:
          'the indentation fallback is not a sticky syntax folding source; '
          'the sticky candidate stays INVALID and its own indentation '
          'candidate applies',
    );

    // The fold is live: the gutter control hides lines 2..3.
    await tester.tap(_foldToggle(1));
    await tester.pump();
    expect(_rows(tester).map((EditorLine r) => r.lineNumber), <int>[1, 4]);
  });

  testWidgets('editing recomputes the no-service indentation folds', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller)),
    );
    await _settle(tester);
    expect(_foldToggle(1), findsOneWidget);

    controller.value = 'a\nb\nc\nd';
    await _settle(tester);
    expect(_state(tester).foldingRegionsForTest, isEmpty);
    expect(_foldToggle(1), findsNothing);
    expect(_rows(tester), hasLength(4));
  });

  testWidgets('indentation strategy works without a service too', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
      options: MonacoEditorOptions(
        foldingStrategy: MonacoFoldingStrategy.indentation,
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller)),
    );
    await _settle(tester);
    expect(_foldToggle(1), findsOneWidget);
    expect(_state(tester).stickyFoldingSourceForTest.isPresent, isFalse);
  });

  testWidgets('a matching provider still wins over the no-service fallback', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    final FoldingRangeService service = FoldingRangeService();
    final _CountingFoldingProvider provider = _CountingFoldingProvider(
      <MonacoFoldingRange>[const MonacoFoldingRange(startLine: 2, endLine: 3)],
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
    await _settle(tester);

    expect(provider.calls, 1);
    expect(
      _state(tester).foldingRegionsForTest
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(2, 3)],
      reason: 'the provider range overrides the indentation fallback',
    );
    expect(_foldToggle(1), findsNothing);
    expect(_foldToggle(2), findsOneWidget);
    expect(
      _state(tester).stickyFoldingSourceForTest.isPresent,
      isTrue,
      reason: 'a provider array is a valid sticky syntax folding source',
    );
  });

  testWidgets('no service and no matching provider leave sticky source absent', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    final FoldingRangeService service = FoldingRangeService();
    final _CountingFoldingProvider provider = _CountingFoldingProvider(
      <MonacoFoldingRange>[const MonacoFoldingRange(startLine: 2, endLine: 3)],
    );
    // A provider for another language does not match `plaintext`.
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRangeService: service),
      ),
    );
    await _settle(tester);

    expect(provider.calls, 0);
    expect(_foldToggle(1), findsOneWidget);
    expect(_state(tester).stickyFoldingSourceForTest.isPresent, isFalse);
  });

  testWidgets(
    'the provider sticky source is capped by foldingMaximumRegions and stays valid',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng',
        options: MonacoEditorOptions(foldingMaximumRegions: 2),
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _CountingFoldingProvider provider = _CountingFoldingProvider(
        <MonacoFoldingRange>[
          const MonacoFoldingRange(startLine: 1, endLine: 2),
          const MonacoFoldingRange(startLine: 3, endLine: 4),
          const MonacoFoldingRange(startLine: 5, endLine: 6),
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
      await _settle(tester);
      expect(provider.calls, 1);
      List<int> starts(StickyFoldingSource source) =>
          source.regions!.map((FoldingRegion r) => r.startLine).toList();
      expect(
        starts(_state(tester).stickyFoldingSourceForTest),
        <int>[1, 3],
        reason:
            'upstream sticky `SyntaxRangeProvider` uses the editor '
            '`RangesLimitReporter`, so `sanitizeRanges` caps its sticky model',
      );
      expect(
        _state(tester).foldingRegionsForTest
            .map((FoldingRegion r) => r.startLine)
            .toList(),
        <int>[1, 3],
      );

      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 0,
      );
      await _settle(tester);
      final StickyFoldingSource empty = _state(
        tester,
      ).stickyFoldingSourceForTest;
      expect(
        empty.isPresent,
        isTrue,
        reason:
            'a provider array remains a VALID sticky folding source even when '
            'the cap drops every range',
      );
      expect(empty.regions, isEmpty);
      expect(_state(tester).foldingRegionsForTest, isEmpty);

      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 4,
      );
      await _settle(tester);
      expect(
        provider.calls,
        3,
        reason:
            'each `foldingMaximumRegions` change re-runs the provider model '
            'like upstream `onModelChanged`; the capped cache cannot restore '
            'the dropped ranges',
      );
      expect(
        starts(_state(tester).stickyFoldingSourceForTest),
        <int>[1, 3, 5],
        reason: 'raising the cap restores the sticky source via recompute',
      );
    },
  );

  testWidgets('explicit host ranges still win over the no-service fallback', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 2, endLine: 3),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _state(tester).foldingRegionsForTest
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(2, 3)],
    );
    expect(_foldToggle(1), findsNothing);
    expect(_foldToggle(2), findsOneWidget);
    expect(_state(tester).stickyFoldingSourceForTest.isPresent, isTrue);
  });

  testWidgets('dropping the host list re-enables the indentation fallback', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _indentedText,
    );
    addTearDown(controller.dispose);
    Future<void> pump({List<FoldingRegion>? foldingRegions}) async {
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: foldingRegions,
          ),
        ),
      );
      await _settle(tester);
    }

    await pump(
      foldingRegions: const <FoldingRegion>[
        FoldingRegion(startLine: 2, endLine: 3),
      ],
    );
    expect(_state(tester).foldingRegionsForTest, hasLength(1));
    expect(_state(tester).stickyFoldingSourceForTest.isPresent, isTrue);

    await pump();
    expect(
      _state(tester).foldingRegionsForTest
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(1, 3)],
      reason: 'removing the explicit host list selects the computed source',
    );
    expect(_state(tester).stickyFoldingSourceForTest.isPresent, isFalse);
  });
}
