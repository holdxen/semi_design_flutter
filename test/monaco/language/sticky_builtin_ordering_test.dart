// Upstream-derived tests for builtin selector de-prioritisation in the sticky
// scroll outline provider order.
//
// `stickyScrollModelProvider.ts` builds its `OutlineModel` from
// `registry.ordered(textModel)` (the single `documentSymbolProvider` registry),
// so the group ids (`root/provider_<index>`), group order and the group
// selected by coverage follow `languageFeatureRegistry.ts:210-232`
// `_compareByScoreAndTime`: selector score descending, non-builtin before
// builtin, then later registration first. The port models that merged order in
// `DocumentSymbolService.orderedOutlineProviders`; this file checks the
// consumer end of the new builtin step.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DocumentSymbol _symbol(String name, int startLine, int endLine) =>
    DocumentSymbol(
      name: name,
      kind: 'function',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 6),
      children: const <DocumentSymbol>[],
    );

class _SymbolProvider implements DocumentSymbolProvider {
  _SymbolProvider(this.tag, this.symbols);

  final String tag;
  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

class _LegacySymbolProvider implements SymbolInformationProvider {
  _LegacySymbolProvider(this.tag, this.infos);

  final String tag;
  final List<SymbolInformation> infos;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async => infos;
}

CancellationToken _newToken() => (CancellationTokenSource()..token).token;

void main() {
  group('sticky outline groups builtin ordering', () {
    test(
      'builtin hierarchical providers are de-prioritised in groups, ids and '
      'coverage selection',
      () async {
        final DocumentSymbolService service = DocumentSymbolService();
        // Non-builtin registered first, builtin later: without the builtin
        // step the later builtin provider would be provider_0.
        service.registerDocumentSymbolProvider(
          _SymbolProvider('nonBuiltin', <DocumentSymbol>[
            _symbol('nonBuiltin', 1, 5), // 4 lines
          ]),
          selector: const LanguageSelector.language('dart'),
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('builtin', <DocumentSymbol>[
            _symbol('builtin', 1, 20), // 19 lines
          ]),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'x\n' * 30,
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        final StickyModelFromOutlineProvider provider =
            StickyModelFromOutlineProvider(
              service: service,
              controller: controller,
            );

        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
          'root/provider_0',
          'root/provider_1',
        ]);
        expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 1]);
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['nonBuiltin', 'builtin'],
        );

        // Coverage selection is by range sum, independent of builtin: the
        // builtin group wins but carries its builtin-deprioritised index 1.
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model!.outlineProviderId, 'root/provider_1');
        expect(model.element!.children.single.range!.endLineNumber, 20);
      },
    );

    test(
      'builtin legacy provider is de-prioritised against a non-builtin '
      'hierarchical provider',
      () async {
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          _SymbolProvider('nonBuiltin', <DocumentSymbol>[
            _symbol('nonBuiltin', 1, 5), // 4 lines
          ]),
          selector: const LanguageSelector.language('dart'),
        );
        // Legacy flat provider registered later and marked builtin.
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacyBuiltin', <SymbolInformation>[
            SymbolInformation(name: 'legacyBuiltin', range: Range(1, 1, 25, 1)),
          ]),
          selector: const LanguageSelector.language('dart'),
          isBuiltin: true,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'x\n' * 30,
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        final StickyModelFromOutlineProvider provider =
            StickyModelFromOutlineProvider(
              service: service,
              controller: controller,
            );

        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
          'root/provider_0',
          'root/provider_1',
        ]);
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['nonBuiltin', 'legacyBuiltin'],
        );
        // The legacy group sums 24 > 4 and is selected by its merged index.
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model!.outlineProviderId, 'root/provider_1');
        expect(model.element!.children.single.range!.endLineNumber, 25);
      },
    );

    test(
      'priority precedes builtin and a builtin provider follows an earlier '
      'non-builtin one at the same priority',
      () async {
        final DocumentSymbolService service = DocumentSymbolService();
        // Registration order: A builtin p5, B non-builtin p5, D non-builtin
        // p0, C builtin p0.
        service.registerDocumentSymbolProvider(
          _SymbolProvider('A', <DocumentSymbol>[_symbol('A', 1, 4)]),
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          priority: 5,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('B', <DocumentSymbol>[_symbol('B', 1, 4)]),
          selector: const LanguageSelector.language('dart'),
          priority: 5,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('D', <DocumentSymbol>[_symbol('D', 1, 4)]),
          selector: const LanguageSelector.language('dart'),
          priority: 0,
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('C', <DocumentSymbol>[_symbol('C', 1, 4)]),
          selector: const LanguageSelector.language('dart'),
          priority: 0,
          isBuiltin: true,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'x\n' * 10,
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        final StickyModelFromOutlineProvider provider =
            StickyModelFromOutlineProvider(
              service: service,
              controller: controller,
            );

        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        // p5: non-builtin B before builtin A. p0: non-builtin D before builtin
        // C (C was registered later yet is de-prioritised).
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['B', 'A', 'D', 'C'],
        );
        expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
          'root/provider_0',
          'root/provider_1',
          'root/provider_2',
          'root/provider_3',
        ]);
        expect(groups.map((StickyOutlineGroup g) => g.order), <int>[
          0,
          1,
          2,
          3,
        ]);
      },
    );
  });
}
