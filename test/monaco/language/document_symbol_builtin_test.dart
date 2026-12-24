// Upstream-derived tests for builtin selector de-prioritisation in the
// document-symbol / outline provider list.
//
// Upstream 1.148 has one `LanguageFeatureRegistry<DocumentSymbolProvider>`
// (`editor/common/languages.ts:1766-1776`). `outlineModel.ts` reads
// `documentSymbolProvider.ordered(model)`, so its provider order is
// `languageFeatureRegistry.ts:210-232` `_compareByScoreAndTime`: selector
// score descending, then non-builtin before builtin (`isBuiltinSelector`,
// `:234-244`), then registration time descending (later first).
//
// The port keeps hierarchical and legacy `SymbolInformationProvider`
// registries side by side; `DocumentSymbolService.orderedOutlineProviders`
// merges them into that one upstream order, now including the builtin step
// carried by `OutlineProviderEntry.isBuiltin`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DocumentSymbol _symbol(String name, {int startLine = 1, int endLine = 2}) =>
    DocumentSymbol(
      name: name,
      kind: 'function',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 2),
      children: const <DocumentSymbol>[],
    );

class _SymbolProvider implements DocumentSymbolProvider {
  _SymbolProvider(this.tag, {this.calls});

  final String tag;
  final List<String>? calls;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls?.add(tag);
    return <DocumentSymbol>[_symbol(tag)];
  }
}

class _LegacySymbolProvider implements SymbolInformationProvider {
  _LegacySymbolProvider(this.tag, {this.calls});

  final String tag;
  final List<String>? calls;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async {
    calls?.add(tag);
    return <SymbolInformation>[
      SymbolInformation(name: tag, range: Range(1, 1, 2, 1)),
    ];
  }
}

String _tag(OutlineProviderEntry entry) {
  final Object provider = entry.provider;
  if (provider is _SymbolProvider) return provider.tag;
  return (provider as _LegacySymbolProvider).tag;
}

void main() {
  group('DocumentSymbolService builtin ordering', () {
    test(
      'register helpers store selector- and registration-level isBuiltin on '
      'outline entries',
      () {
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          _SymbolProvider('default'),
          selector: const LanguageSelector.language('dart'),
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('param-builtin'),
          selector: const LanguageSelector.language('dart'),
          isBuiltin: true,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('selector-builtin'),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-default'),
          selector: const LanguageSelector.language('dart'),
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-param-builtin'),
          selector: const LanguageSelector.language('dart'),
          isBuiltin: true,
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-selector-builtin'),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
        );

        final List<OutlineProviderEntry> entries = service
            .orderedOutlineProviders('dart');
        expect(entries, hasLength(6));
        expect(<String, bool>{for (final e in entries) _tag(e): e.isBuiltin}, <
          String,
          bool
        >{
          'default': false,
          'param-builtin': true,
          'selector-builtin': true,
          'legacy-default': false,
          'legacy-param-builtin': true,
          'legacy-selector-builtin': true,
        });
        // Equal priority (all 0): both non-builtin providers lead (later
        // registration first: legacy-default was fourth, default first);
        // the four builtin providers follow, later registration first.
        expect(entries.map(_tag), <String>[
          'legacy-default',
          'default',
          'legacy-selector-builtin',
          'legacy-param-builtin',
          'selector-builtin',
          'param-builtin',
        ]);
        expect(entries.map((OutlineProviderEntry e) => e.isBuiltin), <bool>[
          false,
          false,
          true,
          true,
          true,
          true,
        ]);
      },
    );

    test(
      'merged hierarchy+legacy order applies score, then non-builtin before '
      'builtin, then time',
      () {
        final DocumentSymbolService service = DocumentSymbolService();
        // Shared registration clock order:
        // 1 hLow0-first, 2 hBuiltin0-second, 3 lBuiltin0-third,
        // 4 lNonBuiltin0-fourth, 5 hBuiltin5-fifth, 6 lNonBuiltin5-sixth.
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _SymbolProvider('hLow0-first'),
          priority: 0,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: _SymbolProvider('hBuiltin0-second'),
          priority: 0,
        );
        service.symbolInformationRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LegacySymbolProvider('lBuiltin0-third'),
          priority: 0,
          isBuiltin: true,
        );
        service.symbolInformationRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LegacySymbolProvider('lNonBuiltin0-fourth'),
          priority: 0,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _SymbolProvider('hBuiltin5-fifth'),
          priority: 5,
          isBuiltin: true,
        );
        service.symbolInformationRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LegacySymbolProvider('lNonBuiltin5-sixth'),
          priority: 5,
        );

        // Per-registry upstream order (score -> builtin -> later first).
        expect(
          service.registry.providersFor('dart').map((p) => (p as _SymbolProvider).tag),
          <String>['hBuiltin5-fifth', 'hLow0-first', 'hBuiltin0-second'],
        );
        expect(
          service.symbolInformationRegistry
              .providersFor('dart')
              .map((p) => (p as _LegacySymbolProvider).tag),
          <String>[
            'lNonBuiltin5-sixth',
            'lNonBuiltin0-fourth',
            'lBuiltin0-third',
          ],
        );

        final List<OutlineProviderEntry> ordered = service
            .orderedOutlineProviders('dart');
        // p5: non-builtin sixth, then builtin fifth.
        // p0: non-builtin (fourth, first in time) before builtin (third,
        // second); builtin step beats registration time (hBuiltin0-second was
        // registered before lNonBuiltin0-fourth, yet follows it).
        expect(ordered.map(_tag), <String>[
          'lNonBuiltin5-sixth',
          'hBuiltin5-fifth',
          'lNonBuiltin0-fourth',
          'hLow0-first',
          'lBuiltin0-third',
          'hBuiltin0-second',
        ]);
        expect(ordered.map((OutlineProviderEntry e) => e.index), <int>[
          0,
          1,
          2,
          3,
          4,
          5,
        ]);
        expect(ordered.map((OutlineProviderEntry e) => e.priority), <int>[
          5,
          5,
          0,
          0,
          0,
          0,
        ]);
        expect(ordered.map((OutlineProviderEntry e) => e.isLegacy), <bool>[
          true,
          false,
          true,
          false,
          true,
          false,
        ]);
        expect(ordered.map((OutlineProviderEntry e) => e.isBuiltin), <bool>[
          false,
          true,
          false,
          false,
          true,
          true,
        ]);
      },
    );

    test(
      'provideSymbols queries the merged list in builtin-deprioritised order',
      () async {
        final List<String> calls = <String>[];
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          _SymbolProvider('h-non', calls: calls),
          selector: const LanguageSelector.language('dart'),
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('h-builtin', calls: calls),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('l-builtin', calls: calls),
          selector: const LanguageSelector.language('dart'),
          isBuiltin: true,
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('l-non', calls: calls),
          selector: const LanguageSelector.language('dart'),
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'x\n' * 10,
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final List<DocumentSymbol> symbols = await service.provideSymbols(
          controller: controller,
        );
        // Non-builtin (later first: l-non fourth, h-non first), then builtin
        // (l-builtin third, h-builtin second) — upstream
        // `documentSymbolProvider.ordered(model)`.
        expect(calls, <String>['l-non', 'h-non', 'l-builtin', 'h-builtin']);
        // Same ranges: the stable top-level sort keeps the provider order.
        expect(symbols.map((DocumentSymbol s) => s.name), <String>[
          'l-non',
          'h-non',
          'l-builtin',
          'h-builtin',
        ]);
      },
    );

    test(
      'priority dominates builtin; builtin providers still keep later-first '
      'among themselves',
      () {
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          _SymbolProvider('builtin-p5-early'),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          priority: 5,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('non-builtin-p3'),
          selector: const LanguageSelector.language('dart'),
          priority: 3,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('builtin-p5-late'),
          selector: const LanguageSelector.language('dart'),
          isBuiltin: true,
          priority: 5,
        );
        final List<OutlineProviderEntry> ordered = service
            .orderedOutlineProviders('dart');
        expect(ordered.map(_tag), <String>[
          'builtin-p5-late',
          'builtin-p5-early',
          'non-builtin-p3',
        ]);
      },
    );
  });
}
