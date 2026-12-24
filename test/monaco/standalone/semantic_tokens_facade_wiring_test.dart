// Standalone `Monaco` facade ownership of the semantic-token services.
//
// Upstream keeps both semantic-token provider registries on the global
// language-feature service — `ILanguageFeaturesService.documentSemanticTokensProvider`
// and `.documentRangeSemanticTokensProvider` — which the standalone environment
// exposes to every editor it creates (`standaloneEditor.ts`; the registries are
// consumed by `documentSemanticTokens.ts`'s `DocumentSemanticTokensFeature` and
// `viewportSemanticTokens.ts`'s `ViewportSemanticTokensContribution`).
//
// The port's `Monaco` facade owns the service objects a widget is given
// (`semanticTokens` / `rangeSemanticTokens`); the widget wiring that would make
// `SemiCodeEditor(monaco: monaco)` fall back to them without an explicit
// `semanticTokensService:` / `rangeSemanticTokensService:` lives in
// `semi_code_editor.dart` (owned by another task in this wave). These tests pin
// the facade half: construction, injection, provider registration, and dispose
// cleanup.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart'
    show SyntaxSpan;

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
);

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

SemiCodeTheme _semanticTheme() => SemiCodeTheme(
  colors: SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4).colors,
  semanticTokenColors: const <String, int>{'class': _semanticColor},
);

/// A `DocumentRangeSemanticTokensProvider` colouring the first characters of
/// every requested line.
class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  _RangeProvider();

  @override
  SemanticTokensLegend get legend => _legend;
  final List<Range> requestedRanges = <Range>[];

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
          length: text.length < 5 ? text.length : 5,
          tokenType: 'class',
        ),
      );
    }
    return SemanticTokens(data: data);
  }
}

/// A delta-capable document-wide provider recording its released resultIds.
class _DocumentProvider implements SemanticTokensProvider {
  _DocumentProvider(this.resultId);

  final String? resultId;
  final List<String?> released = <String?>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => SemanticTokens(
    data: const <SemanticToken>[
      SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
    ],
    rawData: const <int>[0, 0, 5, 0, 0],
    resultId: resultId,
  );
}

class _DeltaDocumentProvider extends _DocumentProvider
    implements SemanticTokensDeltaProvider {
  _DeltaDocumentProvider(super.resultId);

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) => provideDocumentSemanticTokens(model, token);

  @override
  void releaseDocumentSemanticTokens(String? resultId) =>
      released.add(resultId);

  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange => null;
}

List<SyntaxSpan> _spansForLine(WidgetTester tester, int lineNumber) {
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  )) {
    if (row.line.lineNumber == lineNumber) return row.line.spans;
  }
  fail('no EditorLineWidget row for model line $lineNumber');
}

void main() {
  group('Monaco facade semantic-token services', () {
    test(
      'constructs and owns a document-wide and a document-range service',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        expect(monaco.semanticTokens, isA<SemanticTokensService>());
        expect(
          monaco.rangeSemanticTokens,
          isA<DocumentRangeSemanticTokensService>(),
        );
        // Stable instances: providers registered on the facade's services are
        // seen by every consumer handed the field.
        expect(monaco.semanticTokens, same(monaco.semanticTokens));
        expect(monaco.rangeSemanticTokens, same(monaco.rangeSemanticTokens));
        // The shared singleton exposes the same fields.
        expect(Monaco.instance.semanticTokens, isA<SemanticTokensService>());
        expect(
          Monaco.instance.rangeSemanticTokens,
          isA<DocumentRangeSemanticTokensService>(),
        );
      },
    );

    test('adopts injected services instead of constructing its own', () {
      final SemanticTokensService semanticTokens = SemanticTokensService();
      final DocumentRangeSemanticTokensService rangeSemanticTokens =
          DocumentRangeSemanticTokensService();
      final Monaco monaco = Monaco(
        semanticTokens: semanticTokens,
        rangeSemanticTokens: rangeSemanticTokens,
      );
      addTearDown(monaco.dispose);
      expect(monaco.semanticTokens, same(semanticTokens));
      expect(monaco.rangeSemanticTokens, same(rangeSemanticTokens));
    });

    test(
      'providers registered on the facade services answer its models',
      () async {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final _RangeProvider rangeProvider = _RangeProvider();
        monaco.rangeSemanticTokens.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: rangeProvider,
        );
        final _DeltaDocumentProvider documentProvider = _DeltaDocumentProvider(
          'r1',
        );
        monaco.semanticTokens.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: documentProvider,
        );
        final MonacoEditorController controller = monaco.createEditor(
          text: 'class A {}\nclass B {}',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        expect(
          monaco.rangeSemanticTokens.hasProvidersFor(controller.languageId),
          isTrue,
        );
        expect(
          await monaco.rangeSemanticTokens.legendForRange(
            controller: controller,
            range: Range(1, 1, 2, 11),
          ),
          same(_legend),
        );
        final SemanticTokens? rangeTokens = await monaco.rangeSemanticTokens
            .provideTokens(controller: controller, range: Range(1, 1, 2, 11));
        expect(rangeTokens, isNotNull);
        expect(rangeTokens!.data, hasLength(2));
        expect(rangeTokens.legend, same(_legend));
        final SemanticTokens? documentTokens = await monaco.semanticTokens
            .provideTokens(controller: controller);
        expect(documentTokens!.resultId, 'r1');
        expect(monaco.semanticTokens.lastResultId, 'r1');
      },
    );

    test('dispose releases the document service responses it holds', () async {
      final Monaco monaco = Monaco();
      final _DeltaDocumentProvider provider = _DeltaDocumentProvider('r1');
      monaco.semanticTokens.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: 'class A {}',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      await monaco.semanticTokens.provideTokens(controller: controller);
      expect(monaco.semanticTokens.hasResponseFor(controller.model), isTrue);
      monaco.dispose();
      expect(provider.released, <String?>['r1']);
      expect(monaco.semanticTokens.hasResponseFor(controller.model), isFalse);
    });
  });

  testWidgets('facade-owned range service paints range tokens when handed to '
      'SemiCodeEditor (widget fallback still pending)', (
    WidgetTester tester,
  ) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final _RangeProvider provider = _RangeProvider();
    monaco.rangeSemanticTokens.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
    final MonacoEditorController controller = monaco.createEditor(
      text: 'class A {}\nclass B {}',
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          monaco: monaco,
          // The widget still reads only its own field; the facade fallback
          // (`widget.rangeSemanticTokensService ?? _monaco.rangeSemanticTokens`)
          // is the remaining semi_code_editor wiring.
          rangeSemanticTokensService: monaco.rangeSemanticTokens,
          theme: _semanticTheme(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(provider.requestedRanges, isNotEmpty);
    final List<SyntaxSpan> spans = _spansForLine(tester, 1);
    expect(
      spans.any((SyntaxSpan span) => span.foreground == _semanticColor),
      isTrue,
    );
  });
}
