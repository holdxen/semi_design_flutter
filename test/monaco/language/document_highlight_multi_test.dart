// Multi-document occurrence highlighting (`occurrencesHighlight: 'multiFile'`).
//
// Upstream `getOccurrencesAcrossMultipleModels` (wordHighlighter.ts) asks the
// `multiDocumentHighlightProvider` registry in priority order and accepts the
// first non-null result (an empty map is a valid answer that stops the search).
// The other models are filtered by the provider's selector score. Upstream's
// `TextualMultiDocumentHighlightFeature` registers the built-in
// `TextualDocumentHighlightProvider` in both provider registries; its
// `provideMultiDocumentHighlights` returns one map entry per model (empty lists
// included).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _MultiProvider implements MultiDocumentHighlightProvider {
  _MultiProvider(this.result);

  final Map<Document, List<DocumentHighlight>>? result;
  int calls = 0;
  List<Document>? lastOtherModels;

  @override
  Future<Map<Document, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  ) async {
    calls++;
    lastOtherModels = otherModels;
    return result;
  }
}

MonacoEditorController _controller(String text, {String languageId = 'dart'}) =>
    MonacoEditorController(text: text, languageId: languageId);

void main() {
  group('default textual multi-document provider', () {
    test('highlights the word in the primary and the other models', () async {
      final MonacoEditorController primary = _controller('foo bar');
      final MonacoEditorController second = _controller('foo baz foo');
      final MonacoEditorController third = _controller('bar baz');
      addTearDown(primary.dispose);
      addTearDown(second.dispose);
      addTearDown(third.dispose);

      final DocumentHighlightService service = DocumentHighlightService();
      final Map<Document, List<DocumentHighlight>> result = await service
          .provideMultiModelHighlights(
            controller: primary,
            position: const Position(1, 2),
            otherControllers: <MonacoEditorController>[second, third],
          );

      expect(result, hasLength(3));
      expect(
        result[primary.model]!.map((DocumentHighlight h) => h.range),
        <Range>[Range(1, 1, 1, 4)],
      );
      expect(
        result[second.model]!.map((DocumentHighlight h) => h.range),
        <Range>[Range(1, 1, 1, 4), Range(1, 9, 1, 12)],
      );
      // Upstream `result.set(model.uri, highlights)` is unconditional: a model
      // without occurrences still gets an (empty) entry.
      expect(result[third.model], isEmpty);
      expect(
        result[primary.model]!.map((DocumentHighlight h) => h.kind),
        everyElement(DocumentHighlightKind.text),
      );
    });

    test(
      'returns an empty map when the position is not inside a word',
      () async {
        final MonacoEditorController primary = _controller('foo  bar');
        final MonacoEditorController second = _controller('foo baz');
        addTearDown(primary.dispose);
        addTearDown(second.dispose);

        final DocumentHighlightService service = DocumentHighlightService();
        final Map<Document, List<DocumentHighlight>> result = await service
            .provideMultiModelHighlights(
              controller: primary,
              position: const Position(1, 5),
              otherControllers: <MonacoEditorController>[second],
            );
        expect(result, isEmpty);
      },
    );
  });

  group('provider ordering', () {
    test('the first non-null multi-document provider wins', () async {
      final MonacoEditorController primary = _controller('foo bar');
      final MonacoEditorController other = _controller('foo baz');
      addTearDown(primary.dispose);
      addTearDown(other.dispose);

      final Map<Document, List<DocumentHighlight>> customResult =
          <Document, List<DocumentHighlight>>{
            primary.model: <DocumentHighlight>[
              DocumentHighlight(
                range: Range(1, 1, 1, 4),
                kind: DocumentHighlightKind.write,
              ),
            ],
          };
      final _MultiProvider custom = _MultiProvider(customResult);
      final DocumentHighlightService service = DocumentHighlightService();
      service.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: custom,
        priority: 10,
      );

      final Map<Document, List<DocumentHighlight>> result = await service
          .provideMultiModelHighlights(
            controller: primary,
            position: const Position(1, 2),
            otherControllers: <MonacoEditorController>[other],
          );

      expect(custom.calls, 1);
      expect(identical(result, customResult), isTrue);
      expect(custom.lastOtherModels, <Document>[other.model]);
      expect(result[primary.model]!.single.kind, DocumentHighlightKind.write);
    });

    test(
      'a null answer falls through to the built-in textual provider',
      () async {
        final MonacoEditorController primary = _controller('foo bar');
        final MonacoEditorController other = _controller('foo baz');
        addTearDown(primary.dispose);
        addTearDown(other.dispose);

        final _MultiProvider custom = _MultiProvider(null);
        final DocumentHighlightService service = DocumentHighlightService();
        service.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: custom,
          priority: 10,
        );

        final Map<Document, List<DocumentHighlight>> result = await service
            .provideMultiModelHighlights(
              controller: primary,
              position: const Position(1, 2),
              otherControllers: <MonacoEditorController>[other],
            );

        expect(
          custom.calls,
          1,
          reason: 'a null answer does not stop the search',
        );
        expect(custom.lastOtherModels, <Document>[other.model]);
        expect(
          result[primary.model]!.map((DocumentHighlight h) => h.range),
          <Range>[Range(1, 1, 1, 4)],
        );
        expect(
          result[other.model]!.map((DocumentHighlight h) => h.range),
          <Range>[Range(1, 1, 1, 4)],
        );
      },
    );

    test('an empty map is a valid answer and stops the search', () async {
      final MonacoEditorController primary = _controller('foo bar');
      final _MultiProvider higher = _MultiProvider(
        <Document, List<DocumentHighlight>>{},
      );
      final _MultiProvider lower = _MultiProvider(
        <Document, List<DocumentHighlight>>{
          primary.model: <DocumentHighlight>[
            DocumentHighlight(range: Range(1, 1, 1, 4)),
          ],
        },
      );
      addTearDown(primary.dispose);

      final DocumentHighlightService service = DocumentHighlightService();
      service.multiDocumentRegistry.register(
        // Upstream registers the textual multi-document provider with the
        // wildcard selector `'*'` (`textualHighlightProvider.ts:86-87`). A
        // `pattern` filter scores against the candidate's *path*, so with no
        // `documentUri` on this controller it scores 0 and the registration
        // would be dropped from the candidate-ordered list.
        selector: const LanguageSelector.language('*'),
        provider: higher,
        priority: 20,
      );
      service.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('*'),
        provider: lower,
        priority: 10,
      );

      final Map<Document, List<DocumentHighlight>> result = await service
          .provideMultiModelHighlights(
            controller: primary,
            position: const Position(1, 2),
            otherControllers: const <MonacoEditorController>[],
          );

      expect(higher.calls, 1);
      expect(lower.calls, 0);
      expect(result, isEmpty);
    });

    test('other models are filtered by the provider selector', () async {
      final MonacoEditorController primary = _controller('foo bar');
      final MonacoEditorController dartOther = _controller('foo baz');
      final MonacoEditorController jsonOther = _controller(
        'foo baz',
        languageId: 'json',
      );
      addTearDown(primary.dispose);
      addTearDown(dartOther.dispose);
      addTearDown(jsonOther.dispose);

      final _MultiProvider custom = _MultiProvider(
        <Document, List<DocumentHighlight>>{},
      );
      final DocumentHighlightService service = DocumentHighlightService();
      service.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: custom,
        priority: 10,
      );

      await service.provideMultiModelHighlights(
        controller: primary,
        position: const Position(1, 2),
        otherControllers: <MonacoEditorController>[dartOther, jsonOther],
      );

      // Upstream `score(provider.selector, otherModel.uri, otherModel.
      // getLanguageId(), ...) > 0`: only the dart model is handed to the
      // provider.
      expect(custom.lastOtherModels, <Document>[dartOther.model]);
    });
  });
}
