// Upstream-derived tests for builtin selector de-prioritisation in the two
// registry-driven consumers that do not re-sort providers themselves:
//
//   * `DocumentColorService.provideColors` walks `registry.providersFor`
//     reversed (upstream `_findColorData`: `colorProviderRegistry
//     .ordered(model)` reversed);
//   * `DocumentHighlightService.provideHighlights` walks
//     `registry.providersFor` in order (upstream
//     `getOccurrencesAtPosition` / `occurrencesHighlightFromAllProviders`).
//
// Both therefore inherit `_compareByScoreAndTime`
// (`languageFeatureRegistry.ts:210-232`): score/priority descending,
// non-builtin before builtin, then later registration first.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _ColorProvider implements DocumentColorProvider {
  _ColorProvider(this.tag, this.color);

  final String tag;
  final MonacoColor color;
  int calls = 0;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoColorInformation>[
      MonacoColorInformation(range: Range(1, 1, 1, 4), color: color),
    ];
  }

  @override
  String toString() => tag;
}

class _HighlightProvider implements DocumentHighlightProvider {
  _HighlightProvider(this.tag, this.highlights, this.calls);

  final String tag;
  final List<DocumentHighlight>? highlights;
  final List<String> calls;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls.add(tag);
    return highlights;
  }
}

void main() {
  group('DocumentColorService builtin ordering', () {
    test(
      'builtin color providers sit lower in ordered() and are therefore '
      'queried earlier by the reversed _findColorData loop',
      () async {
        final DocumentColorService service = DocumentColorService();
        final _ColorProvider nonBuiltin = _ColorProvider(
          'non-builtin-early',
          const MonacoColor(0xFFFF0000),
        );
        final _ColorProvider builtin = _ColorProvider(
          'builtin-late',
          const MonacoColor(0xFF0000FF),
        );
        // Equal priority: non-builtin first even though the builtin provider
        // was registered later (without the builtin step it would be first).
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: nonBuiltin,
          priority: 5,
        );
        service.registry.register(
          selector: const LanguageSelector.language('css', isBuiltin: true),
          provider: builtin,
          priority: 5,
        );
        expect(service.registry.providersFor('css'), <DocumentColorProvider>[
          nonBuiltin,
          builtin,
        ]);
        final MonacoEditorController controller = MonacoEditorController(
          text: '#ff0000',
          languageId: 'css',
        );
        addTearDown(controller.dispose);

        final List<MonacoColorInformation> colors = await service
            .provideColors(controller: controller);
        // Reversed ordered(): builtin (lower) is asked first, then the
        // non-builtin provider; the results keep that loop order.
        expect(colors.map((MonacoColorInformation c) => c.color.argb), <int>[
          0xFF0000FF,
          0xFFFF0000,
        ]);
        expect(
          colors.map((MonacoColorInformation c) => c.provider).toList(),
          <DocumentColorProvider>[builtin, nonBuiltin],
        );
        expect(nonBuiltin.calls, 1);
        expect(builtin.calls, 1);
      },
    );
  });

  group('DocumentHighlightService builtin ordering', () {
    test(
      'default mode returns the first non-null provider of the '
      'builtin-deprioritised order',
      () async {
        final DocumentHighlightService service = DocumentHighlightService();
        final List<String> calls = <String>[];
        final _HighlightProvider nonBuiltin = _HighlightProvider(
          'non-builtin-early',
          <DocumentHighlight>[
            DocumentHighlight(
              range: Range(1, 1, 1, 4),
              kind: DocumentHighlightKind.write,
            ),
          ],
          calls,
        );
        final _HighlightProvider builtin = _HighlightProvider(
          'builtin-late',
          <DocumentHighlight>[DocumentHighlight(range: Range(2, 1, 2, 4))],
          calls,
        );
        // Equal priority: non-builtin earlier, builtin registered later. The
        // builtin step keeps the non-builtin provider first, so the later
        // builtin provider is not asked in default mode.
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: nonBuiltin,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: builtin,
        );
        final List<DocumentHighlightProvider> ordered = service.registry
            .providersFor('dart');
        // The constructor's default textual fallback (-1000) is not builtin
        // and follows both custom providers.
        expect(ordered.take(2).toList(), <DocumentHighlightProvider>[
          nonBuiltin,
          builtin,
        ]);
        expect(
          ordered.last,
          isA<DefaultTextualDocumentHighlightProvider>(),
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar\nfoo',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final List<DocumentHighlight> highlights = await service
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
            );
        expect(calls, <String>['non-builtin-early']);
        expect(highlights.single.range, Range(1, 1, 1, 4));
        expect(highlights.single.kind, DocumentHighlightKind.write);
      },
    );

    test(
      'merge mode asks non-builtin providers before builtin ones',
      () async {
        final DocumentHighlightService service = DocumentHighlightService();
        final List<String> calls = <String>[];
        final _HighlightProvider nonBuiltin = _HighlightProvider(
          'non-builtin-early',
          <DocumentHighlight>[DocumentHighlight(range: Range(1, 1, 1, 4))],
          calls,
        );
        final _HighlightProvider builtin = _HighlightProvider(
          'builtin-late',
          <DocumentHighlight>[DocumentHighlight(range: Range(2, 1, 2, 4))],
          calls,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: nonBuiltin,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: builtin,
          isBuiltin: true,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar\nfoo',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final List<DocumentHighlight> highlights = await service
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
              mergeProviders: true,
            );
        expect(calls, <String>['non-builtin-early', 'builtin-late']);
        expect(highlights.map((DocumentHighlight h) => h.range), <Range>[
          Range(1, 1, 1, 4),
          Range(2, 1, 2, 4),
        ]);
      },
    );
  });
}
