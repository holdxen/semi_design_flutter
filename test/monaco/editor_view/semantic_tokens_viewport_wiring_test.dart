// Upstream-derived widget tests for the semantic-token render wiring.
//
// Upstream: VS Code `bfbf12b35b9`
//   `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts`
//   (`ViewportSemanticTokensContribution`):
//     * no document-wide provider + a range provider -> the visible ranges are
//       requested and their lines are painted with the range tokens;
//     * a completed document-wide token set suppresses the range requests and
//       clears whatever the range pass applied (`SparseTokensStore.setSemanticTokens`);
//     * `onDidScrollChange` re-arms the 100ms scheduler with the new visible
//       ranges;
//     * colouring disabled (no semantic-token colours in the theme) clears the
//       partial tokens without asking the provider;
//     * a range provider's `onDidChange` cancels the outstanding requests and
//       re-runs the viewport pass;
//   and `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//   for the merge order (`tokenizationTextModelPart.getLineTokens`: grammar,
//   then document-wide semantic tokens, then partial range tokens).
//
// The font-style assertions cover the fourth leg of
// `SemanticTokenRendering.mergeIntoLine` -> `SyntaxSpan.fontStyle` ->
// `EditorLineWidget`'s `TextSpan`: a semantic token that sets only a
// foreground keeps the grammar's italic/bold bits (`addSparseTokens` masks the
// properties the semantic token did not set).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show RawTheme;

/// The semantic colour the range/document tokens resolve to.
const int _semanticColor = 0xFF4EC9B0;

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

/// A dark palette that ships a semantic-token colour, i.e. upstream's
/// `"semanticHighlighting": true` + `semanticTokenColors`.
SemiCodeTheme _semanticTheme() => SemiCodeTheme(
  colors: SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4).colors,
  semanticTokenColors: const <String, int>{'class': _semanticColor},
);

/// A dark palette without semantic-token colours: semantic colouring is
/// disabled (`isSemanticColoringEnabled(..., 'configuredByTheme')`).
SemiCodeTheme _noSemanticTheme() =>
    SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4);

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
);

/// A `DocumentRangeSemanticTokensProvider` that colours the first
/// [length] characters of every requested line, recording the ranges it saw.
class _RangeProvider
    implements
        DocumentRangeSemanticTokensProvider,
        DocumentRangeSemanticTokensChangeNotifier {
  _RangeProvider({this.length = 5});

  int length;
  final List<Range> requestedRanges = <Range>[];
  final List<void Function()> _listeners = <void Function()>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    requestedRanges.add(range);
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
          tokenType: 'class',
        ),
      );
    }
    return SemanticTokens(data: data);
  }

  @override
  MonacoDisposable Function(void Function())? get onDidChange =>
      (void Function() listener) {
        _listeners.add(listener);
        return () => _listeners.remove(listener);
      };

  void fireChanged() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }
}

/// A document-wide provider backed by a callback so a test can answer now or
/// hold the response (upstream's pending-request window).
class _DocumentProvider implements SemanticTokensProvider {
  _DocumentProvider(this._respond);

  final Future<SemanticTokens?> Function() _respond;
  int calls = 0;

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    return _respond();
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

bool _hasSemanticColor(WidgetTester tester, int lineNumber) => _spansForLine(
  tester,
  lineNumber,
).any((SyntaxSpan span) => span.foreground == _semanticColor);

TextSpan _paintedSpanForLine(WidgetTester tester, int lineNumber) {
  final EditorLineWidget row = _rowForLine(tester, lineNumber);
  final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
    find.byWidget(row),
  );
  expect(render.hasShapedText, isTrue);
  return render.debugTextSpan;
}

/// Runs the 100ms viewport scheduler and the frame its `onDidChange` asks for.
Future<void> _settleViewport(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump();
}

String _classLines(int count) =>
    List<String>.generate(count, (int i) => 'class A$i {}').join('\n');

void main() {
  testWidgets(
    'range tokens colour the visible rows when no document provider exists',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: _classLines(3),
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeProvider provider = _RangeProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            rangeSemanticTokensService: service,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(provider.requestedRanges, isNotEmpty);
      expect(_hasSemanticColor(tester, 1), isTrue);
      expect(_hasSemanticColor(tester, 2), isTrue);
      final List<SyntaxSpan> spans = _spansForLine(tester, 1);
      expect(spans.first.foreground, _semanticColor);
      expect(spans.first.start, 0);
    },
  );

  testWidgets('complete document tokens suppress the range requests', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _classLines(3),
      languageId: 'dart',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    final SemanticTokensService documentService = SemanticTokensService();
    final _DocumentProvider documentProvider = _DocumentProvider(
      () async => const SemanticTokens(
        data: <SemanticToken>[
          SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
        ],
      ),
    );
    documentService.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: documentProvider,
    );
    final DocumentRangeSemanticTokensService rangeService =
        DocumentRangeSemanticTokensService();
    final _RangeProvider rangeProvider = _RangeProvider();
    final EditorScrollState scroll = EditorScrollState();
    rangeService.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: rangeProvider,
    );
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          semanticTokensService: documentService,
          rangeSemanticTokensService: rangeService,
          theme: _semanticTheme(),
        ),
      ),
    );
    // `ModelSemanticColoring`'s `REQUEST_MIN_DELAY` (300ms) is the debounce
    // the initial mount's content notification re-arms the document fetch
    // with; the viewport's 100ms timer runs first and asks for the ranges.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(documentProvider.calls, greaterThan(0));
    expect(_hasSemanticColor(tester, 1), isTrue);

    // `setSemanticTokens(tokens, isComplete: true)` makes the store complete;
    // `_tokenizeViewportNow` now returns before requesting anything.
    final int rangeRequests = rangeProvider.requestedRanges.length;
    scroll.setScrollPosition(top: 40);
    await _settleViewport(tester);
    expect(
      rangeProvider.requestedRanges,
      hasLength(rangeRequests),
      reason: 'a complete document-wide token set suppresses range requests',
    );
  });

  testWidgets('scrolling re-requests the new visible range', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      // 80 lines so the viewport-plus-20-lines-above/below range still has a
      // model start line above 1 after scrolling down.
      text: _classLines(80),
      languageId: 'dart',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    final EditorScrollState scroll = EditorScrollState();
    final DocumentRangeSemanticTokensService service =
        DocumentRangeSemanticTokensService();
    final _RangeProvider provider = _RangeProvider();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          rangeSemanticTokensService: service,
          theme: _semanticTheme(),
        ),
      ),
    );
    await _settleViewport(tester);
    expect(provider.requestedRanges, hasLength(1));
    expect(provider.requestedRanges.single.startLineNumber, 1);

    scroll.setScrollPosition(top: 800);
    await _settleViewport(tester);

    expect(provider.requestedRanges, hasLength(2));
    expect(
      provider.requestedRanges.last.startLineNumber,
      21,
      reason:
          'the 100ms scheduler must re-request the new visible range '
          '(expanded 20 lines above the first visible line 41 by '
          '`getVisibleRangesPlusViewportAboveBelow`)',
    );
    expect(provider.requestedRanges.last.endLineNumber, greaterThanOrEqualTo(41));
    expect(
      _hasSemanticColor(tester, 41),
      isTrue,
    );
  });

  testWidgets(
    'colouring disabled clears the range tokens without requesting them',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: _classLines(3),
        languageId: 'dart',
      );
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeProvider provider = _RangeProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            rangeSemanticTokensService: service,
            theme: _noSemanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(
        provider.requestedRanges,
        isEmpty,
        reason:
            '`_tokenizeViewportNow` clears and returns when colouring is off',
      );
      expect(_hasSemanticColor(tester, 1), isFalse);
    },
  );

  testWidgets(
    'a complete document-wide answer clears the partial range tokens',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: _classLines(40),
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      final EditorScrollState scroll = EditorScrollState();
      final Completer<SemanticTokens?> documentResponse =
          Completer<SemanticTokens?>();
      final SemanticTokensService documentService = SemanticTokensService();
      documentService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocumentProvider(() => documentResponse.future),
      );
      final DocumentRangeSemanticTokensService rangeService =
          DocumentRangeSemanticTokensService();
      final _RangeProvider rangeProvider = _RangeProvider();
      rangeService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: rangeProvider,
      );
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            semanticTokensService: documentService,
            rangeSemanticTokensService: rangeService,
            theme: _semanticTheme(),
          ),
        ),
      );
      // The document request is still in flight, so the viewport pass fills
      // the visible lines (`hasCompleteSemanticTokens() == false`).
      await _settleViewport(tester);
      expect(rangeProvider.requestedRanges, isNotEmpty);
      expect(_hasSemanticColor(tester, 1), isTrue);

      // A complete document-wide set lands (`setSemanticTokens(tokens, true)`):
      // it replaces the store, so the partial range tokens must go.
      documentResponse.complete(
        const SemanticTokens(
          data: <SemanticToken>[
            SemanticToken(line: 1, character: 0, length: 5, tokenType: 'class'),
          ],
        ),
      );
      // The document fetch was re-armed by the mount's content notification
      // with the 300ms debounce, so let that run before asserting.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(_hasSemanticColor(tester, 1), isFalse);
      expect(_hasSemanticColor(tester, 2), isTrue);

      // Once complete, scrolling must not re-request the visible ranges.
      final int requests = rangeProvider.requestedRanges.length;
      scroll.setScrollPosition(top: 400);
      await _settleViewport(tester);
      expect(rangeProvider.requestedRanges, hasLength(requests));
    },
  );

  testWidgets('a read-only editor still renders the range tokens', (
    WidgetTester tester,
  ) async {
    // Upstream `_tokenizeViewportNow` gates on model completeness, semantic
    // colouring and the range provider — never on `readOnly`, so a read-only
    // editor is painted like an editable one.
    final MonacoEditorController controller = MonacoEditorController(
      text: _classLines(3),
      languageId: 'dart',
      options: MonacoEditorOptions(
        fontSize: 14,
        lineHeight: 20,
        readOnly: true,
      ),
    );
    final DocumentRangeSemanticTokensService service =
        DocumentRangeSemanticTokensService();
    final _RangeProvider provider = _RangeProvider();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          rangeSemanticTokensService: service,
          theme: _semanticTheme(),
        ),
      ),
    );
    await _settleViewport(tester);

    expect(provider.requestedRanges, isNotEmpty);
    expect(_hasSemanticColor(tester, 1), isTrue);
  });

  testWidgets('a range provider onDidChange re-runs the viewport pass', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'class AAAA {}',
      languageId: 'dart',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    final DocumentRangeSemanticTokensService service =
        DocumentRangeSemanticTokensService();
    final _RangeProvider provider = _RangeProvider(length: 5);
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          rangeSemanticTokensService: service,
          theme: _semanticTheme(),
        ),
      ),
    );
    await _settleViewport(tester);
    expect(_spansForLine(tester, 1).first.end, 5);

    // Upstream: `provider.onDidChange -> _cancelAll(); schedule`.
    provider.length = 9;
    provider.fireChanged();
    await _settleViewport(tester);
    expect(_spansForLine(tester, 1).first.end, 9);
    expect(_hasSemanticColor(tester, 1), isTrue);
  });

  testWidgets(
    'semantic foreground keeps the grammar italic and bold bits on the TextSpan',
    (WidgetTester tester) async {
      final Map<String, Object?> rawGrammar = <String, Object?>{
        'scopeName': 'source.semantic-font-style-test',
        'patterns': <Object?>[
          <String, Object?>{'match': r'class', 'name': 'keyword.control'},
        ],
      };
      final RawTheme rawTheme = <String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{
              'foreground': '#d4d4d4',
              'background': '#1e1e1e',
            },
          },
          <String, Object?>{
            'scope': 'keyword.control',
            'settings': <String, Object?>{
              'foreground': '#569cd6',
              'fontStyle': 'italic bold',
            },
          },
        ],
      };
      final TextMateCodeTheme theme = TextMateCodeTheme.fromGrammar(
        rawGrammar: rawGrammar,
        rawTheme: rawTheme,
        semiTheme: _semanticTheme(),
      );
      addTearDown(theme.dispose);

      final MonacoEditorController controller = MonacoEditorController(
        text: 'class A {}',
        languageId: 'dart',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      final SemanticTokensService documentService = SemanticTokensService();
      documentService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocumentProvider(
          () async => const SemanticTokens(
            data: <SemanticToken>[
              SemanticToken(
                line: 0,
                character: 0,
                length: 5,
                tokenType: 'class',
              ),
            ],
          ),
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            semanticTokensService: documentService,
            highlighter: theme.highlighter,
            theme: _semanticTheme(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      // The semantic token set only the foreground (`useForeground`), so
      // `addSparseTokens` keeps the grammar's `italics`/`bold` metadata bits.
      expect(_spansForLine(tester, 1).first.fontStyle, 1 | 2);
      expect(_spansForLine(tester, 1).first.foreground, _semanticColor);

      final TextSpan painted = _paintedSpanForLine(tester, 1);
      final TextSpan child = painted.children!.first as TextSpan;
      expect(child.text, 'class');
      expect(child.style!.fontStyle, FontStyle.italic);
      expect(child.style!.fontWeight, FontWeight.bold);
      expect(child.style!.color, const Color(_semanticColor));
    },
  );
}
