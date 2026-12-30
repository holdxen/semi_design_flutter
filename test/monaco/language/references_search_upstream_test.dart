// Upstream-derived tests for the reference-search service layer
// (MON-F-25 / MON-F-49).
//
// Reference: VS Code `src/vs/editor/contrib/gotoSymbol/browser/goToSymbol.ts`
// (commit bfbf12b35b9): `shouldIncludeLocationLink`, `getReferencesAtPosition`
// (compact mode) and the `_sortedAndDeduped` command path built on
// `ReferencesModel`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _References implements ReferenceProvider {
  _References({required this.withDeclaration, this.withoutDeclaration});

  final List<MonacoLocation> withDeclaration;
  final List<MonacoLocation>? withoutDeclaration;
  final List<bool> calls = <bool>[];
  Position? lastPosition;

  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async {
    calls.add(includeDeclaration);
    lastPosition = position;
    if (!includeDeclaration) return withoutDeclaration;
    return withDeclaration;
  }
}

class _FailingReferences implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => throw StateError('references failed');
}

MonacoLocation location(String? uri, int sl, int sc, int el, int ec) =>
    MonacoLocation(range: Range(sl, sc, el, ec), uri: uri);

MonacoEditorController _controller() =>
    MonacoEditorController(text: 'foo\nfoo', languageId: 'dart');

void main() {
  group('shouldIncludeLocationLink', () {
    test('keeps links from the same scheme', () {
      expect(
        shouldIncludeLocationLink(
          loc: ReferenceLocation(
            uri: 'file:///b.dart',
            range: Range(1, 1, 1, 4),
          ),
          sourceUri: 'file:///a.dart',
        ),
        isTrue,
      );
    });

    test('filters internal schemes from other schemes', () {
      // Upstream filters `walkThroughSnippet`, `vscodeChatCodeBlock` and
      // `vscodeChatCodeCompareBlock` (`Schemas`).
      for (final String scheme in filteredLocationSchemes) {
        expect(
          shouldIncludeLocationLink(
            loc: ReferenceLocation(
              uri: '$scheme:///x',
              range: Range(1, 1, 1, 4),
            ),
            sourceUri: 'file:///a.dart',
          ),
          isFalse,
          reason: scheme,
        );
      }
    });

    test('keeps internal schemes when the request uses the same scheme', () {
      expect(
        shouldIncludeLocationLink(
          loc: ReferenceLocation(
            uri: 'walkThroughSnippet:///x',
            range: Range(1, 1, 1, 4),
          ),
          sourceUri: 'walkThroughSnippet:///a',
        ),
        isTrue,
      );
    });

    test('keeps everything when the source has no uri (port fallback)', () {
      expect(
        shouldIncludeLocationLink(
          loc: ReferenceLocation(
            uri: 'vscodeChatCodeBlock:///x',
            range: Range(1, 1, 1, 4),
          ),
          sourceUri: null,
        ),
        isTrue,
      );
    });
  });

  group('findReferenceLinks (upstream getReferencesAtPosition)', () {
    test('merges every matching provider in priority order', () async {
      final ReferenceService service = ReferenceService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _References(
          withDeclaration: <MonacoLocation>[
            location('file:///b.dart', 2, 1, 2, 4),
          ],
        ),
        // The walk scores selectors candidate-aware
        // (`goToSymbol.ts:77-88` → `ordered(model)`): a default registration
        // scores the selector's 10, so the explicit priorities must exceed it
        // to keep this order (`language_features.dart` `_effectiveScore`).
        priority: 100,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FailingReferences(),
        priority: 50,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _References(
          withDeclaration: <MonacoLocation>[
            location('file:///c.dart', 1, 1, 1, 4),
          ],
        ),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<ReferenceLocation> links = await service.findReferenceLinks(
        controller: controller,
        position: const Position(1, 2),
      );
      expect(links, hasLength(2));
      expect(links.map((ReferenceLocation link) => link.uri), <String>[
        'file:///b.dart',
        'file:///c.dart',
      ]);
    });

    test(
      'asks providers with includeDeclaration: true and filters schemes',
      () async {
        final ReferenceService service = ReferenceService();
        final _References provider = _References(
          withDeclaration: <MonacoLocation>[
            location(null, 1, 1, 1, 4),
            location('vscodeChatCodeBlock:///x', 1, 1, 1, 4),
            location('file:///b.dart', 2, 1, 2, 4),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final List<ReferenceLocation> links = await service.findReferenceLinks(
          controller: controller,
          position: const Position(1, 2),
          sourceUri: 'file:///a.dart',
        );
        expect(provider.calls, <bool>[true]);
        expect(links, hasLength(2));
        expect(links.map((ReferenceLocation link) => link.uri), <String>[
          '',
          'file:///b.dart',
        ]);
      },
    );

    test(
      'compacts declaration + one reference into the single reference',
      () async {
        final ReferenceService service = ReferenceService();
        final _References provider = _References(
          withDeclaration: <MonacoLocation>[
            location('file:///a.dart', 1, 1, 1, 4), // declaration
            location('file:///a.dart', 2, 1, 2, 4), // usage
          ],
          withoutDeclaration: <MonacoLocation>[
            location('file:///a.dart', 2, 1, 2, 4),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final List<ReferenceLocation> links = await service.findReferenceLinks(
          controller: controller,
          position: const Position(1, 2),
          compact: true,
        );
        // First query includes the declaration, then the compact retry asks
        // `includeDeclaration: false` and replaces the two results with the one
        // real usage.
        expect(provider.calls, <bool>[true, false]);
        expect(links, hasLength(1));
        expect(links.single.range, Range(2, 1, 2, 4));
      },
    );

    test(
      'keeps both when the compact retry is not exactly one reference',
      () async {
        final ReferenceService service = ReferenceService();
        final _References provider = _References(
          withDeclaration: <MonacoLocation>[
            location('file:///a.dart', 1, 1, 1, 4),
            location('file:///a.dart', 2, 1, 2, 4),
          ],
          withoutDeclaration: <MonacoLocation>[
            location('file:///a.dart', 2, 1, 2, 4),
            location('file:///a.dart', 3, 1, 3, 4),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final List<ReferenceLocation> links = await service.findReferenceLinks(
          controller: controller,
          position: const Position(1, 2),
          compact: true,
        );
        expect(provider.calls, <bool>[true, false]);
        expect(links, hasLength(2));
      },
    );

    test('compact is a no-op when the provider returns other counts', () async {
      final ReferenceService service = ReferenceService();
      final _References provider = _References(
        withDeclaration: <MonacoLocation>[
          location('file:///a.dart', 1, 1, 1, 4),
          location('file:///a.dart', 2, 1, 2, 4),
          location('file:///a.dart', 3, 1, 3, 4),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<ReferenceLocation> links = await service.findReferenceLinks(
        controller: controller,
        position: const Position(1, 2),
        compact: true,
      );
      expect(provider.calls, <bool>[true]);
      expect(links, hasLength(3));
    });
  });

  group('sortAndDedupeReferenceLocations (upstream _sortedAndDeduped)', () {
    test('sorts by resource then range and drops exact duplicates', () {
      final ReferenceService service = ReferenceService();
      final List<ReferenceLocation> links = <ReferenceLocation>[
        ReferenceLocation(uri: 'file:///b.dart', range: Range(3, 1, 3, 4)),
        ReferenceLocation(uri: 'file:///a.dart', range: Range(5, 1, 5, 4)),
        ReferenceLocation(uri: 'file:///a.dart', range: Range(1, 1, 1, 4)),
        ReferenceLocation(uri: 'file:///a.dart', range: Range(1, 1, 1, 4)),
      ];
      final List<ReferenceLocation> sorted = service
          .sortAndDedupeReferenceLocations(links);
      expect(sorted, hasLength(3));
      expect(
        sorted.map(
          (ReferenceLocation link) =>
              '${link.uri}@'
              '${link.range.startLineNumber}',
        ),
        <String>['file:///a.dart@1', 'file:///a.dart@5', 'file:///b.dart@3'],
      );
      // The input list is not mutated (unlike upstream's in-place `links.sort`).
      expect(links.first.range.startLineNumber, 3);
    });

    test('an empty list stays empty', () {
      expect(
        ReferenceService().sortAndDedupeReferenceLocations(
          const <ReferenceLocation>[],
        ),
        isEmpty,
      );
    });
  });
}
