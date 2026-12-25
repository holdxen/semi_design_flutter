// Upstream-derived tests for array (`LanguageSelector.any`) selectors.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languageSelector.ts:10-27`
//     (`LanguageFilter.isBuiltin`, `LanguageSelector` =
//      `string | LanguageFilter | ReadonlyArray<string | LanguageFilter>`);
//     `score(array)` is the maximum over its filters (`:29-43`), so a selector
//     matches when any filter scores > 0;
//   * `src/vs/editor/common/languageFeatureRegistry.ts:234-244`
//     (`isBuiltinSelector`: a string is false, an array uses
//      `selector.some(isBuiltinSelector)`, a filter uses
//      `Boolean(selector.isBuiltin)`);
//   * `src/vs/workbench/api/common/extHostTypeConverters.ts:188-206`
//     (`DocumentSelector.from`: each array element is converted and gets
//      `isBuiltin: extension?.isBuiltin`, so every filter of an array carries
//      the extension flag);
//   * `src/vs/editor/common/languageFeatureRegistry.ts:210-232`
//     (`_compareByScoreAndTime`: score descending, non-builtin before builtin,
//      then later registration first).
//
// The port's `LanguageSelector.any([...])` models the array arm; the
// `language`/`pattern` constructors model the string/filter arms. A registry
// registration with an array selector is one entry: it matches a language id
// when any filter matches and its effective builtin flag is `some` over the
// filters' flags OR the registration-level `register(isBuiltin:)` flag.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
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
  _SymbolProvider(this.tag, {this.symbols});

  final String tag;
  final List<DocumentSymbol>? symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols ?? <DocumentSymbol>[_symbol(tag)];
}

class _LegacySymbolProvider implements SymbolInformationProvider {
  _LegacySymbolProvider(this.tag);

  final String tag;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async => <SymbolInformation>[
    SymbolInformation(name: tag, range: Range(1, 1, 2, 1)),
  ];
}

String _tag(OutlineProviderEntry entry) {
  final Object provider = entry.provider;
  if (provider is _SymbolProvider) return provider.tag;
  return (provider as _LegacySymbolProvider).tag;
}

class _NullStructuralDiffProvider implements StructuralDiffProvider {
  _NullStructuralDiffProvider(this.tag, this.calls);

  final String tag;
  final List<String> calls;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) async {
    calls.add(tag);
    return null;
  }
}

Future<DocumentDiff?> _identicalTextDiff(
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
  IDocumentDiffProviderOptions options,
  CancellationToken token,
) async => const DocumentDiff(
  identical: true,
  quitEarly: false,
  changes: <DetailedLineRangeMapping>[],
  moves: <MovedText>[],
);

void main() {
  group('LanguageSelector.any array form', () {
    test('matches a language id when any filter matches', () {
      final LanguageSelector selector = LanguageSelector.any(<LanguageSelector>[
        const LanguageSelector.language('dart'),
        LanguageSelector.pattern(RegExp(r'^json')),
      ]);
      expect(selector.isArray, isTrue);
      expect(selector.languageId, isNull);
      expect(selector.pattern, isNull);
      expect(selector.selectors, hasLength(2));
      expect(selector.matches('dart'), isTrue);
      expect(selector.matches('dart-extra'), isFalse);
      expect(selector.matches('json'), isTrue);
      expect(selector.matches('jsonc'), isTrue);
      expect(selector.matches('rust'), isFalse);
    });

    test('single filters are not arrays and keep exact/pattern matching', () {
      const LanguageSelector byLanguage = LanguageSelector.language('dart');
      final LanguageSelector byPattern = LanguageSelector.pattern(
        RegExp(r'^dart'),
      );
      expect(byLanguage.isArray, isFalse);
      expect(byLanguage.selectors, isNull);
      expect(byLanguage.matches('dart'), isTrue);
      expect(byLanguage.matches('dart-extra'), isFalse);
      expect(byPattern.isArray, isFalse);
      expect(byPattern.selectors, isNull);
      expect(byPattern.matches('dart'), isTrue);
      expect(byPattern.matches('dart-extra'), isTrue);
    });

    test('effective isBuiltin is the some over the filters', () {
      final LanguageSelector allPlain = LanguageSelector.any(<LanguageSelector>[
        const LanguageSelector.language('dart'),
        LanguageSelector.pattern(RegExp(r'^json')),
      ]);
      expect(allPlain.isBuiltin, isFalse);

      final LanguageSelector oneBuiltin = LanguageSelector.any(
        <LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^json'), isBuiltin: true),
        ],
      );
      expect(oneBuiltin.isBuiltin, isTrue);
      // The flag never participates in matching; matching is still any-filter.
      expect(oneBuiltin.matches('dart'), isTrue);
      expect(oneBuiltin.matches('jsonc'), isTrue);
      expect(oneBuiltin.matches('rust'), isFalse);
    });

    test('empty array matches nothing and is not builtin', () {
      const LanguageSelector empty = LanguageSelector.any(<LanguageSelector>[]);
      expect(empty.isArray, isTrue);
      expect(empty.selectors, isEmpty);
      expect(empty.isBuiltin, isFalse);
      expect(empty.matches('dart'), isFalse);
      expect(empty.matches(''), isFalse);
    });
  });

  group('LanguageFeatureRegistry array selectors', () {
    test('one registration matches any filter and is listed once', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^json')),
        ]),
        provider: 'array',
        priority: 3,
      );
      registry.register(
        selector: const LanguageSelector.language('rust'),
        provider: 'plain',
      );
      expect(registry.length, 2);
      expect(registry.providersFor('dart'), <String>['array']);
      expect(registry.providersFor('json'), <String>['array']);
      expect(registry.providersFor('jsonc'), <String>['array']);
      expect(registry.providersFor('rust'), <String>['plain']);
      expect(registry.providersFor('python'), isEmpty);
      expect(registry.hasProvidersFor('dart'), isTrue);
      expect(registry.hasProvidersFor('jsonc'), isTrue);
      expect(registry.hasProvidersFor('python'), isFalse);
      expect(
        registry
            .orderedEntriesFor('dart')
            .map((LanguageFeatureEntry<String> e) => e.provider),
        <String>['array'],
      );
    });

    test('several matching filters of one array still yield one entry', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
        provider: 'array',
      );
      expect(registry.providersFor('dart'), <String>['array']);
      expect(registry.orderedEntriesFor('dart'), hasLength(1));
      expect(registry.highestPriorityGroupFor('dart'), <String>['array']);
      expect(registry.topPriorityProvidersFor('dart'), <String>['array']);
    });

    test('empty array selector matches no language', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.any(<LanguageSelector>[]),
        provider: 'empty-array',
      );
      expect(registry.length, 1);
      expect(registry.providersFor('dart'), isEmpty);
      expect(registry.providersFor(''), isEmpty);
      expect(registry.hasProvidersFor('dart'), isFalse);
      expect(registry.orderedEntriesFor('dart'), isEmpty);
      expect(registry.highestPriorityGroupFor('dart'), isEmpty);
      expect(registry.topPriorityProvidersFor('dart'), isEmpty);
    });

    test('per-filter builtin OR: an array with any builtin filter is '
        'de-prioritised, as is register(isBuiltin:) on a plain array', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      // Registration order:
      // 1 plain non-builtin array (early),
      // 2 builtin-filter array (early),
      // 3 plain non-builtin single (late),
      // 4 registration-flag-builtin array (late),
      // 5 builtin single (latest).
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
        provider: 'non-builtin-array-early',
        priority: 5,
      );
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart'), isBuiltin: true),
        ]),
        provider: 'builtin-filter-array-early',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'non-builtin-single-late',
        priority: 5,
      );
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
        provider: 'register-flag-array-late',
        priority: 5,
        isBuiltin: true,
      );
      registry.register(
        selector: const LanguageSelector.language('dart', isBuiltin: true),
        provider: 'builtin-single-latest',
        priority: 5,
      );

      final List<LanguageFeatureEntry<String>> entries = registry
          .orderedEntriesFor('dart');
      expect(
        entries.map((LanguageFeatureEntry<String> e) => e.provider),
        <String>[
          // Non-builtin class, later registration first.
          'non-builtin-single-late',
          'non-builtin-array-early',
          // Builtin class (one builtin filter or registration flag), later
          // registration first.
          'builtin-single-latest',
          'register-flag-array-late',
          'builtin-filter-array-early',
        ],
      );
      expect(
        <String, bool>{
          for (final LanguageFeatureEntry<String> e in entries)
            e.provider: e.isBuiltin,
        },
        <String, bool>{
          'non-builtin-single-late': false,
          'non-builtin-array-early': false,
          'builtin-single-latest': true,
          'register-flag-array-late': true,
          'builtin-filter-array-early': true,
        },
      );
      // `orderedGroups` buckets by score alone; builtin only reorders
      // members inside the p5 bucket.
      expect(registry.highestPriorityGroupFor('dart'), <String>[
        'non-builtin-single-late',
        'non-builtin-array-early',
        'builtin-single-latest',
        'register-flag-array-late',
        'builtin-filter-array-early',
      ]);
    });

    test(
      'priority precedes the builtin step and registration order breaks ties '
      'for array registrations',
      () {
        final LanguageFeatureRegistry<String> registry =
            LanguageFeatureRegistry<String>();
        // Registration order: low-array p3, high-early p5, high-array-late
        // p5, builtin-array p5, high-late p5.
        registry.register(
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^dart')),
          ]),
          provider: 'low-array',
          priority: 3,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'high-early',
          priority: 5,
        );
        registry.register(
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^dart')),
          ]),
          provider: 'high-array-late',
          priority: 5,
        );
        registry.register(
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^dart'), isBuiltin: true),
          ]),
          provider: 'builtin-array',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'high-late',
          priority: 5,
        );
        expect(registry.providersFor('dart'), <String>[
          'high-late',
          'high-array-late',
          'high-early',
          'builtin-array',
          'low-array',
        ]);
        // `dart-extra` only matches the pattern filters of the three arrays:
        // p5 non-builtin array, p5 builtin array, then the p3 array even
        // though it was registered first.
        expect(registry.providersFor('dart-extra'), <String>[
          'high-array-late',
          'builtin-array',
          'low-array',
        ]);
        expect(registry.providersFor('json'), isEmpty);
      },
    );

    test('array selector isBuiltin is OR-able with the registration-level flag '
        'and survives disposal', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      final MonacoDisposable builtinArray = registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart'), isBuiltin: true),
        ]),
        provider: 'builtin-array',
      );
      final MonacoDisposable plainArrayFlag = registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
        provider: 'register-flag-array',
        isBuiltin: true,
      );
      final MonacoDisposable nonBuiltinArray = registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
        provider: 'non-builtin-array',
      );
      expect(
        registry.orderedEntriesFor('dart').map((e) => e.provider),
        <String>['non-builtin-array', 'register-flag-array', 'builtin-array'],
      );
      expect(registry.orderedEntriesFor('dart').map((e) => e.isBuiltin), <bool>[
        false,
        true,
        true,
      ]);
      nonBuiltinArray();
      expect(registry.providersFor('dart'), <String>[
        'register-flag-array',
        'builtin-array',
      ]);
      plainArrayFlag();
      builtinArray();
      expect(registry.providersFor('dart'), isEmpty);
    });
  });

  group('DocumentSymbolService array selectors', () {
    test(
      'register helpers accept array selectors; collection and outline order '
      'match any filter',
      () async {
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          _SymbolProvider('dart-or-json'),
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^json')),
          ]),
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-dart-or-js'),
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            const LanguageSelector.language('javascript'),
          ]),
        );
        service.registerDocumentSymbolProvider(
          _SymbolProvider('rust-only'),
          selector: const LanguageSelector.language('rust'),
        );

        // Equal priority: later registration first among non-builtin entries.
        expect(service.orderedOutlineProviders('dart').map(_tag), <String>[
          'legacy-dart-or-js',
          'dart-or-json',
        ]);
        expect(
          service
              .orderedOutlineProviders('dart')
              .map((OutlineProviderEntry e) => e.index),
          <int>[0, 1],
        );
        expect(service.orderedOutlineProviders('jsonc').map(_tag), <String>[
          'dart-or-json',
        ]);
        expect(
          service.orderedOutlineProviders('javascript').map(_tag),
          <String>['legacy-dart-or-js'],
        );
        expect(service.orderedOutlineProviders('rust').map(_tag), <String>[
          'rust-only',
        ]);
        expect(service.orderedOutlineProviders('python'), isEmpty);

        final MonacoEditorController controller = MonacoEditorController(
          text: 'x\n' * 10,
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        final List<DocumentSymbol> symbols = await service.provideSymbols(
          controller: controller,
          token: (CancellationTokenSource()..token).token,
        );
        expect(symbols.map((DocumentSymbol s) => s.name), <String>[
          'legacy-dart-or-js',
          'dart-or-json',
        ]);
      },
    );

    test('array per-filter builtin some carries into outline order and sticky '
        'outline groups', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      // Non-builtin array registered first, builtin array registered later:
      // without the `some` builtin step the later builtin provider would be
      // provider_0.
      service.registerDocumentSymbolProvider(
        _SymbolProvider(
          'nonBuiltinArray',
          symbols: <DocumentSymbol>[_symbol('nonBuiltinArray', endLine: 5)],
        ),
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart')),
        ]),
      );
      service.registerDocumentSymbolProvider(
        _SymbolProvider(
          'builtinArray',
          symbols: <DocumentSymbol>[_symbol('builtinArray', endLine: 20)],
        ),
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          LanguageSelector.pattern(RegExp(r'^dart'), isBuiltin: true),
        ]),
      );

      final List<OutlineProviderEntry> entries = service
          .orderedOutlineProviders('dart');
      expect(entries.map((OutlineProviderEntry e) => e.index), <int>[0, 1]);
      expect(entries.map(_tag), <String>['nonBuiltinArray', 'builtinArray']);
      expect(entries.map((OutlineProviderEntry e) => e.isBuiltin), <bool>[
        false,
        true,
      ]);
      // The same order applies when only the pattern filter matches.
      expect(
        service
            .orderedOutlineProviders('dart-extra')
            .map((OutlineProviderEntry e) => e.isBuiltin),
        <bool>[false, true],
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
          .computeOutlineGroups((CancellationTokenSource()..token).token);
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
      ]);
      expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 1]);
      expect(
        groups.map((StickyOutlineGroup g) => g.symbols.single.name),
        <String>['nonBuiltinArray', 'builtinArray'],
      );
    });

    test(
      'legacy array selector matches any filter and carries builtin some',
      () {
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-non-builtin-array'),
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            const LanguageSelector.language('javascript'),
          ]),
        );
        service.registerSymbolInformationProvider(
          _LegacySymbolProvider('legacy-builtin-array'),
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            const LanguageSelector.language('javascript', isBuiltin: true),
          ]),
        );
        final List<OutlineProviderEntry> entries = service
            .orderedOutlineProviders('javascript');
        expect(entries.map(_tag), <String>[
          'legacy-non-builtin-array',
          'legacy-builtin-array',
        ]);
        expect(entries.map((OutlineProviderEntry e) => e.isBuiltin), <bool>[
          false,
          true,
        ]);
        expect(service.orderedOutlineProviders('dart'), hasLength(2));
        expect(service.orderedOutlineProviders('rust'), isEmpty);
      },
    );
  });

  group('StructuralDiffService array selectors', () {
    test('registerProvider accepts array selectors; compute walks matching '
        'providers with per-filter builtin ordering', () async {
      final List<String> calls = <String>[];
      final StructuralDiffService service = StructuralDiffService();
      // Registration order: non-builtin array early, builtin array late,
      // other-language array.
      service.registerProvider(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('modified-language'),
          LanguageSelector.pattern(RegExp(r'^modified')),
        ]),
        provider: _NullStructuralDiffProvider('non-builtin-array-early', calls),
        priority: 5,
      );
      service.registerProvider(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('modified-language'),
          LanguageSelector.pattern(RegExp(r'^modified'), isBuiltin: true),
        ]),
        provider: _NullStructuralDiffProvider('builtin-array-late', calls),
        priority: 5,
      );
      service.registerProvider(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('other-language'),
        ]),
        provider: _NullStructuralDiffProvider('other-only', calls),
        priority: 99,
      );

      final List<LanguageFeatureEntry<StructuralDiffProvider>> entries = service
          .registry
          .orderedEntriesFor('modified-language');
      expect(
        entries.map(
          (LanguageFeatureEntry<StructuralDiffProvider> e) =>
              (e.provider as _NullStructuralDiffProvider).tag,
        ),
        <String>['non-builtin-array-early', 'builtin-array-late'],
      );
      expect(
        entries.map(
          (LanguageFeatureEntry<StructuralDiffProvider> e) => e.isBuiltin,
        ),
        <bool>[false, true],
      );
      // Pattern filter: both arrays match `modified-extra` too, builtin
      // de-prioritised.
      expect(
        service.registry
            .providersFor('modified-extra')
            .map((p) => (p as _NullStructuralDiffProvider).tag),
        <String>['non-builtin-array-early', 'builtin-array-late'],
      );
      expect(
        service.registry
            .providersFor('other-language')
            .map((p) => (p as _NullStructuralDiffProvider).tag),
        <String>['other-only'],
      );

      final Document originalDocument = Document.create('x\n');
      final Document modifiedDocument = Document.create('x\n');
      addTearDown(originalDocument.dispose);
      addTearDown(modifiedDocument.dispose);
      final StructuralDiffModel original = StructuralDiffModel(
        id: 'original:/file.ts',
        document: originalDocument,
        languageId: 'original-language',
      );
      final StructuralDiffModel modified = StructuralDiffModel(
        id: 'modified:/file.ts',
        document: modifiedDocument,
        languageId: 'modified-language',
      );
      final StructuralDiffResult? result = await service.compute(
        _identicalTextDiff,
        null,
        original,
        modified,
        (CancellationTokenSource()..token).token,
      );
      expect(result, isNull);
      expect(calls, <String>['non-builtin-array-early', 'builtin-array-late']);
    });

    test(
      'register-level isBuiltin is OR-ed onto a non-builtin array selector',
      () {
        final StructuralDiffService service = StructuralDiffService();
        service.registerProvider(
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^dart')),
          ]),
          provider: _NullStructuralDiffProvider(
            'registered-builtin',
            <String>[],
          ),
          isBuiltin: true,
        );
        service.registerProvider(
          selector: LanguageSelector.any(<LanguageSelector>[
            const LanguageSelector.language('dart'),
            LanguageSelector.pattern(RegExp(r'^dart')),
          ]),
          provider: _NullStructuralDiffProvider('plain-array', <String>[]),
        );
        final List<LanguageFeatureEntry<StructuralDiffProvider>> entries =
            service.registry.orderedEntriesFor('dart');
        expect(
          entries.map(
            (LanguageFeatureEntry<StructuralDiffProvider> e) =>
                (e.provider as _NullStructuralDiffProvider).tag,
          ),
          <String>['plain-array', 'registered-builtin'],
        );
        expect(
          entries.map(
            (LanguageFeatureEntry<StructuralDiffProvider> e) => e.isBuiltin,
          ),
          <bool>[false, true],
        );
        expect(service.registry.providersFor('dart-extra'), hasLength(2));
        expect(service.registry.providersFor('rust'), isEmpty);
      },
    );
  });
}
