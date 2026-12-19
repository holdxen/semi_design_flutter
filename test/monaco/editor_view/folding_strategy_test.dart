// `editor.foldingStrategy`, derived from upstream
// `src/vs/editor/contrib/folding/browser/folding.ts`
// (`FoldingController._useFoldingProviders`, `getRangeProvider`,
// `onFoldingStrategyChanged`).
//
//  * `auto`      — `_useFoldingProviders` is true: registered
//                  `FoldingRangeProvider`s are queried, and `IndentRangeProvider`
//                  is the fallback when none matches.
//  * indentation — `_useFoldingProviders` is false: `IndentRangeProvider` is
//                  used and providers are never queried.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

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

class _Harness {
  _Harness(
    this.tester, {
    String text = _indentedText,
    MonacoEditorOptions? options,
  }) : controller = MonacoEditorController(
         text: text,
         languageId: 'plaintext',
         options: options,
       ),
       service = FoldingRangeService();

  final WidgetTester tester;
  final MonacoEditorController controller;
  final FoldingRangeService service;

  Future<void> pump() async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRangeService: service,
        ),
      ),
    );
    await _settle(tester);
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  testWidgets('the indentation strategy never queries providers', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(
        foldingStrategy: MonacoFoldingStrategy.indentation,
      ),
    );
    final _CountingFoldingProvider provider = _CountingFoldingProvider(
      <MonacoFoldingRange>[const MonacoFoldingRange(startLine: 2, endLine: 3)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(
      provider.calls,
      0,
      reason:
          'upstream `_useFoldingProviders` is false for `indentation`: '
          '`IndentRangeProvider` computes the ranges',
    );
    expect(
      _foldToggle(1),
      findsOneWidget,
      reason: '`    b = 1` / `    c = 2` fold under `def a():` (line 1)',
    );
    expect(_foldToggle(2), findsNothing);
  });

  testWidgets('auto falls back to indentation when no provider matches', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump();

    expect(
      harness.service.registry.providersFor('plaintext'),
      isEmpty,
      reason: 'the service exists but registers no provider for this language',
    );
    expect(
      _foldToggle(1),
      findsOneWidget,
      reason:
          'upstream `getRangeProvider` falls back to `IndentRangeProvider` '
          'when no provider matches',
    );
  });

  testWidgets('auto prefers a matching provider over the fallback', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _CountingFoldingProvider provider = _CountingFoldingProvider(
      <MonacoFoldingRange>[const MonacoFoldingRange(startLine: 2, endLine: 3)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(provider.calls, 1);
    expect(_foldToggle(2), findsOneWidget, reason: 'the provider range wins');
    expect(
      _foldToggle(1),
      findsNothing,
      reason: 'the indentation fallback is not used while a provider answers',
    );
  });

  testWidgets('switching to indentation re-selects the range provider', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _CountingFoldingProvider provider = _CountingFoldingProvider(
      <MonacoFoldingRange>[const MonacoFoldingRange(startLine: 2, endLine: 3)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(_foldToggle(2), findsOneWidget);
    expect(provider.calls, 1);

    harness.controller.options = harness.controller.options.copyWith(
      foldingStrategy: MonacoFoldingStrategy.indentation,
    );
    await _settle(tester);

    expect(
      _foldToggle(1),
      findsOneWidget,
      reason: 'upstream `onFoldingStrategyChanged` recomputes the folding model',
    );
    expect(_foldToggle(2), findsNothing);
    expect(provider.calls, 1, reason: 'providers are not re-queried');
  });

  testWidgets('content changes recompute the indentation folds', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(
        foldingStrategy: MonacoFoldingStrategy.indentation,
      ),
    );
    await harness.pump();
    expect(_foldToggle(1), findsOneWidget);

    // `onDidChangeModelContent` -> `triggerFoldingModelChanged`: nothing is
    // indented any more, so the indentation provider reports no ranges.
    harness.controller.value = 'a\nb\nc\nd';
    await _settle(tester);
    expect(_foldToggle(1), findsNothing);
    expect(
      tester.widgetList(find.byType(EditorLineWidget)).length,
      4,
      reason: 'no fold hides any line',
    );
  });
}
