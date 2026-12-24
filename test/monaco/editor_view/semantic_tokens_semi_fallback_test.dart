// Upstream-derived widget tests for `SemiCodeEditor`'s semantic-token service
// wiring (wave150).
//
// Upstream: VS Code `bfbf12b35b9`
//   * `standalone/browser/standaloneEditor.ts` / `ILanguageFeaturesService`:
//     the document-wide and document-range semantic-token provider registries
//     are global editor services. `Monaco` owns `semanticTokens` /
//     `rangeSemanticTokens` (wave149) and every editor it creates consumes
//     them, so the widget falls back to those services when no explicit
//     `semanticTokensService:` / `rangeSemanticTokensService:` is supplied.
//     A widget-supplied service is the host's override and wins.
//   * `contrib/semanticTokens/browser/documentSemanticTokens.ts` (the
//     document-wide provider) and `viewportSemanticTokens.ts` (the range
//     provider): `tokenizationTextModelPart.getLineTokens` merges grammar,
//     then the document-wide tokens, then the partial range tokens.
//   * `common/viewModel/viewModelImpl.ts:635-647` +
//     `common/viewLayout/linesLayout.ts:613-732`: `_tokenizeViewportNow`
//     requests `getVisibleRangesPlusViewportAboveBelow()` — the
//     completely-visible band expanded by `max(20, round(height/lineHeight))`
//     view lines above and below, clamped and split around hidden areas — not
//     the one-row-overscan visible ranges.
//   * `common/services/semanticTokensStylingService.ts`: the styling of each
//     range result comes from the provider that answered it
//     (`getStyling(provider)` -> `provider.getLegend()`), not from the
//     driver's construction-time legend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';

const int _classColor = 0xFF4EC9B0;
const int _functionColor = 0xFFFF0000;

const SemanticTokensLegend _classLegend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
);
const SemanticTokensLegend _functionLegend = SemanticTokensLegend(
  tokenTypes: <String>['function'],
);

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

/// The theme ships semantic-token colours for both legends
/// (`"semanticHighlighting": true` + `semanticTokenColors`).
SemiCodeTheme _semanticTheme() => SemiCodeTheme(
  colors: SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4).colors,
  semanticTokenColors: const <String, int>{
    'class': _classColor,
    'function': _functionColor,
  },
);

String _classLines(int count) =>
    List<String>.generate(count, (int i) => 'class A$i {}').join('\n');

/// A `DocumentRangeSemanticTokensProvider` that paints the first [length]
/// characters of every requested line with its own legend's [tokenType].
class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  _RangeProvider({
    required this.legend,
    required this.tokenType,
    this.length = 5,
    this.respond = true,
  });

  @override
  final SemanticTokensLegend legend;
  final String tokenType;
  final int length;

  /// When false the provider answers `null` (so a later top-group provider
  /// wins the range and its own legend styles the result).
  final bool respond;

  final List<Range> requestedRanges = <Range>[];

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    requestedRanges.add(range);
    if (!respond) return null;
    final List<SemanticToken> data = <SemanticToken>[];
    for (
      int line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      final String text = model.getLineContent(line);
      if (text.isEmpty) continue;
      data.add(
        SemanticToken(
          line: line - 1,
          character: 0,
          length: text.length < length ? text.length : length,
          tokenType: tokenType,
        ),
      );
    }
    return SemanticTokens(data: data);
  }
}

/// A document-wide provider painting the first [length] characters of the
/// first line with its own legend's [tokenType].
class _DocumentProvider implements SemanticTokensProvider {
  _DocumentProvider({
    required this.legend,
    required this.tokenType,
  });

  @override
  final SemanticTokensLegend legend;
  final String tokenType;
  int calls = 0;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return SemanticTokens(
      data: <SemanticToken>[
        SemanticToken(
          line: 0,
          character: 0,
          length: 5,
          tokenType: tokenType,
        ),
      ],
    );
  }
}

EditorLineWidget _rowForLine(WidgetTester tester, int lineNumber) {
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  )) {
    if (row.line.lineNumber == lineNumber) return row;
  }
  fail('no EditorLineWidget row for model line $lineNumber');
}

List<SyntaxSpan> _spansForLine(WidgetTester tester, int lineNumber) =>
    _rowForLine(tester, lineNumber).line.spans;

bool _hasSemanticColor(WidgetTester tester, int lineNumber, int color) =>
    _spansForLine(
      tester,
      lineNumber,
    ).any((SyntaxSpan span) => span.foreground == color);

/// Runs the 100ms viewport scheduler and the frame its `onDidChange` asks for.
Future<void> _settleViewport(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump();
}

/// Runs the document-wide driver's initial fetch + debounce.
Future<void> _settleDocument(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets(
    'widget falls back to Monaco.rangeSemanticTokens when no range service '
    'is supplied',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final _RangeProvider provider = _RangeProvider(
        legend: _classLegend,
        tokenType: 'class',
      );
      monaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: _classLines(3),
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(provider.requestedRanges, isNotEmpty);
      expect(_hasSemanticColor(tester, 1, _classColor), isTrue);
      expect(_hasSemanticColor(tester, 2, _classColor), isTrue);
      // A 3-line document is clamped to the model's line count.
      expect(provider.requestedRanges.single.startLineNumber, 1);
      expect(provider.requestedRanges.single.endLineNumber, 3);
    },
  );

  testWidgets(
    'standalone Monaco paints its range tokens through SemiCodeEditor '
    '(facade fallback, no widget service)',
    (WidgetTester tester) async {
      // The wave149 facade half: providers registered on the `Monaco`
      // instance's range service must paint through a widget handed only that
      // instance (`SemiCodeEditor(monaco: monaco)`), with both
      // `rangeSemanticTokensService:` and `semanticTokensService:` left null.
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final _RangeProvider provider = _RangeProvider(
        legend: _classLegend,
        tokenType: 'class',
        length: 5,
      );
      monaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: 'class A {}\nclass B {}',
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(provider.requestedRanges, isNotEmpty);
      final List<SyntaxSpan> spans = _spansForLine(tester, 1);
      expect(spans.first.foreground, _classColor);
      expect(spans.first.end, 5);
    },
  );

  testWidgets(
    'widget falls back to Monaco.semanticTokens for document-wide tokens',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final _DocumentProvider provider = _DocumentProvider(
        legend: _classLegend,
        tokenType: 'class',
      );
      monaco.semanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: _classLines(3),
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleDocument(tester);

      expect(provider.calls, greaterThan(0));
      expect(_hasSemanticColor(tester, 1, _classColor), isTrue);
      // The document-wide provider only paints line 1.
      expect(_hasSemanticColor(tester, 2, _classColor), isFalse);
    },
  );

  testWidgets('a widget-supplied document service wins over the Monaco facade '
      'fallback', (WidgetTester tester) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final _DocumentProvider facadeProvider = _DocumentProvider(
      legend: _functionLegend,
      tokenType: 'function',
    );
    monaco.semanticTokens.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: facadeProvider,
    );
    final SemanticTokensService widgetService = SemanticTokensService();
    final _DocumentProvider widgetProvider = _DocumentProvider(
      legend: _classLegend,
      tokenType: 'class',
    );
    widgetService.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: widgetProvider,
    );
    final MonacoEditorController controller = monaco.createEditor(
      text: _classLines(3),
      languageId: 'dart',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          monaco: monaco,
          semanticTokensService: widgetService,
          theme: _semanticTheme(),
        ),
      ),
    );
    await _settleDocument(tester);

    expect(widgetProvider.calls, greaterThan(0));
    expect(facadeProvider.calls, 0);
    expect(_hasSemanticColor(tester, 1, _classColor), isTrue);
    expect(_hasSemanticColor(tester, 1, _functionColor), isFalse);
  });

  testWidgets('a widget-supplied range service wins over the Monaco facade '
      'fallback', (WidgetTester tester) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final _RangeProvider facadeProvider = _RangeProvider(
      legend: _functionLegend,
      tokenType: 'function',
    );
    monaco.rangeSemanticTokens.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: facadeProvider,
    );
    final DocumentRangeSemanticTokensService widgetService =
        DocumentRangeSemanticTokensService();
    final _RangeProvider widgetProvider = _RangeProvider(
      legend: _classLegend,
      tokenType: 'class',
    );
    widgetService.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: widgetProvider,
    );
    final MonacoEditorController controller = monaco.createEditor(
      text: _classLines(3),
      languageId: 'dart',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          monaco: monaco,
          rangeSemanticTokensService: widgetService,
          theme: _semanticTheme(),
        ),
      ),
    );
    await _settleViewport(tester);

    expect(widgetProvider.requestedRanges, isNotEmpty);
    expect(facadeProvider.requestedRanges, isEmpty);
    expect(_hasSemanticColor(tester, 1, _classColor), isTrue);
    expect(_hasSemanticColor(tester, 1, _functionColor), isFalse);
  });

  testWidgets(
    'the viewport range request is getVisibleRangesPlusViewportAboveBelow '
    '(completely-visible band +- max(20, round(height / lineHeight)))',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final _RangeProvider provider = _RangeProvider(
        legend: _classLegend,
        tokenType: 'class',
      );
      monaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = monaco.createEditor(
        // 80 lines; the 240px viewport at lineHeight 20 shows 12 lines.
        text: _classLines(80),
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      // Upstream `_tokenizeViewportNow` asks for
      // `getVisibleRangesPlusViewportAboveBelow()`, NOT the one-row-overscan
      // `visibleRanges`: 12 visible lines + 20 lines above and below.
      expect(provider.requestedRanges, hasLength(1));
      expect(provider.requestedRanges.single.startLineNumber, 1);
      expect(provider.requestedRanges.single.endLineNumber, 32);
      expect(_hasSemanticColor(tester, 12, _classColor), isTrue);
    },
  );

  testWidgets(
    'a winning range provider with a different legend is styled with its own '
    'legend, not the construction legend',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      // The construction legend comes from `legendFor` -> the highest-priority
      // first provider (`class`, green). That provider answers null here, so
      // the second provider (`function`, red) wins the range. Its tokens carry
      // `provider.getLegend()` (`SemanticTokens.legend`), so
      // `getStyling(provider)` upstream styles them with the `function` rule.
      final _RangeProvider first = _RangeProvider(
        legend: _classLegend,
        tokenType: 'class',
        respond: false,
      );
      final _RangeProvider second = _RangeProvider(
        legend: _functionLegend,
        tokenType: 'function',
      );
      monaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: first,
      );
      monaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: second,
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: 'class A {}',
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(first.requestedRanges, isNotEmpty);
      expect(second.requestedRanges, isNotEmpty);
      final List<SyntaxSpan> spans = _spansForLine(tester, 1);
      expect(spans.first.foreground, _functionColor);
      expect(spans.first.foreground, isNot(_classColor));
      expect(spans.first.end, 5);
    },
  );

  testWidgets(
    'swapping the Monaco facade re-syncs the semantic drivers to the new '
    'facade services',
    (WidgetTester tester) async {
      final Monaco firstMonaco = Monaco();
      final Monaco secondMonaco = Monaco();
      addTearDown(firstMonaco.dispose);
      addTearDown(secondMonaco.dispose);
      firstMonaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider(legend: _classLegend, tokenType: 'class'),
      );
      secondMonaco.rangeSemanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider(
          legend: _functionLegend,
          tokenType: 'function',
        ),
      );
      final MonacoEditorController controller = secondMonaco.createEditor(
        text: 'class A {}',
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: firstMonaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);
      expect(_spansForLine(tester, 1).first.foreground, _classColor);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: secondMonaco,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);
      expect(_spansForLine(tester, 1).first.foreground, _functionColor);
    },
  );
}
