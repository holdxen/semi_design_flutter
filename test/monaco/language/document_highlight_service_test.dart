import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _HighlightProvider implements DocumentHighlightProvider {
  _HighlightProvider(this.highlights, {this.onCall, this.throwError = false});

  final List<DocumentHighlight>? highlights;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;
  Position? lastPosition;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    lastPosition = position;
    onCall?.call(token);
    if (throwError) throw StateError('highlight failed');
    return highlights;
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'foo bar\nfoo', languageId: languageId);

void main() {
  group('DocumentHighlightService', () {
    test(
      'default mode returns the first non-null provider result only',
      () async {
        final DocumentHighlightService service = DocumentHighlightService();
        final _HighlightProvider high = _HighlightProvider(<DocumentHighlight>[
          DocumentHighlight(
            range: Range(1, 1, 1, 4),
            kind: DocumentHighlightKind.write,
          ),
        ]);
        final _HighlightProvider low = _HighlightProvider(<DocumentHighlight>[
          DocumentHighlight(range: Range(2, 1, 2, 4)),
        ]);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: low,
        );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
        // Candidate-path scale: `_effectiveScore` compares an explicit
        // priority against the upstream selector score (10 for an exact
        // `language`), so a "higher priority" registration must exceed 10 —
        // `priority: 5` now ranks *after* a default registration (the
        // semantics waves176/177 blessed in
        // `completion_candidate_selector_test.dart`).
        priority: 99,
      );
        final MonacoEditorController controller = _controller();
        final List<DocumentHighlight> highlights = await service
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
            );
        expect(highlights.single.range, Range(1, 1, 1, 4));
        expect(highlights.single.kind, DocumentHighlightKind.write);
        // Upstream default (`occurrencesHighlightFromAllProviders: false`)
        // stops at the first non-null provider.
        expect(low.calls, 0);
        controller.dispose();
      },
    );

    test('an empty list from a higher-priority provider is a valid answer and '
        'stops the search', () async {
      final DocumentHighlightService service = DocumentHighlightService();
      final _HighlightProvider low = _HighlightProvider(<DocumentHighlight>[
        DocumentHighlight(range: Range(2, 1, 2, 4)),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: low,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(const <DocumentHighlight>[]),
        // Must exceed the selector score (10) to stay the higher-priority
        // provider on the candidate path; see the note above.
        priority: 99,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideHighlights(
          controller: controller,
          position: const Position(1, 2),
        ),
        isEmpty,
      );
      expect(low.calls, 0);
      controller.dispose();
    });

    test('null and failing providers fall through to the next provider in '
        'default mode', () async {
      final DocumentHighlightService service = DocumentHighlightService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(null, throwError: true),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(null),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(<DocumentHighlight>[
          DocumentHighlight(range: Range(2, 1, 2, 4)),
        ]),
      );
      final MonacoEditorController controller = _controller();
      final List<DocumentHighlight> highlights = await service
          .provideHighlights(
            controller: controller,
            position: const Position(1, 2),
          );
      expect(highlights.single.range, Range(2, 1, 2, 4));
      controller.dispose();
    });

    test(
      'mergeProviders merges providers in priority order and deduplicates by '
      'range',
      () async {
        final DocumentHighlightService service = DocumentHighlightService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _HighlightProvider(<DocumentHighlight>[
            DocumentHighlight(
              range: Range(1, 1, 1, 4),
              kind: DocumentHighlightKind.write,
            ),
            DocumentHighlight(range: Range(1, 5, 1, 8)),
          ]),
          priority: 5,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _HighlightProvider(<DocumentHighlight>[
            // Same range as the higher-priority provider: dropped, so the
            // higher-priority kind wins (upstream `mergeHighlights`).
            DocumentHighlight(
              range: Range(1, 1, 1, 4),
              kind: DocumentHighlightKind.read,
            ),
            DocumentHighlight(range: Range(2, 1, 2, 4)),
          ]),
          priority: 1,
        );
        final MonacoEditorController controller = _controller();
        final List<DocumentHighlight> highlights = await service
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
              mergeProviders: true,
            );
        expect(
          highlights.map((DocumentHighlight highlight) => highlight.range),
          <Range>[Range(1, 1, 1, 4), Range(1, 5, 1, 8), Range(2, 1, 2, 4)],
        );
        expect(highlights.first.kind, DocumentHighlightKind.write);
        expect(highlights[1].kind, DocumentHighlightKind.text);
        expect(highlights.last.kind, DocumentHighlightKind.text);
        controller.dispose();
      },
    );

    test('skips failing providers and providers for other languages', () async {
      final DocumentHighlightService service = DocumentHighlightService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(null, throwError: true),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _HighlightProvider(<DocumentHighlight>[
          DocumentHighlight(range: Range(1, 1, 1, 4)),
        ]),
        priority: 99,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(<DocumentHighlight>[
          DocumentHighlight(range: Range(2, 1, 2, 4)),
        ]),
      );
      final MonacoEditorController controller = _controller();
      final List<DocumentHighlight> highlights = await service
          .provideHighlights(
            controller: controller,
            position: const Position(1, 2),
          );
      expect(highlights.single.range, Range(2, 1, 2, 4));
      controller.dispose();
    });

    test('null and empty provider results yield an empty list', () async {
      final DocumentHighlightService service = DocumentHighlightService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(null),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _HighlightProvider(const <DocumentHighlight>[]),
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideHighlights(
          controller: controller,
          position: const Position(1, 2),
        ),
        isEmpty,
      );
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final DocumentHighlightService service = DocumentHighlightService();
        final _HighlightProvider provider = _HighlightProvider(
          <DocumentHighlight>[DocumentHighlight(range: Range(1, 1, 1, 4))],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.provideHighlights(
            controller: controller,
            position: const Position(1, 2),
            token: cancelled.token,
          ),
          isEmpty,
        );
        expect(provider.calls, 0);

        // Cancelling while the first provider works drops its result and
        // stops the remaining providers (both default and merge modes).
        for (final bool mergeProviders in <bool>[false, true]) {
          final DocumentHighlightService cancelling =
              DocumentHighlightService();
          final CancellationTokenSource source = CancellationTokenSource();
          final _HighlightProvider fallback = _HighlightProvider(
            <DocumentHighlight>[DocumentHighlight(range: Range(2, 1, 2, 4))],
          );
          cancelling.registry.register(
            selector: const LanguageSelector.language('dart'),
            provider: _HighlightProvider(<DocumentHighlight>[
              DocumentHighlight(range: Range(1, 1, 1, 4)),
            ], onCall: (CancellationToken token) => source.cancel()),
            // Must exceed the selector score (10) so this provider is the
            // one that runs first and cancels the token; `priority: 2` ranks
            // after the default registration on the candidate path.
            priority: 99,
          );
          cancelling.registry.register(
            selector: const LanguageSelector.language('dart'),
            provider: fallback,
          );
          expect(
            await cancelling.provideHighlights(
              controller: controller,
              position: const Position(1, 2),
              mergeProviders: mergeProviders,
              token: source.token,
            ),
            isEmpty,
          );
          expect(fallback.calls, 0);
        }
        controller.dispose();
      },
    );
  });
}
