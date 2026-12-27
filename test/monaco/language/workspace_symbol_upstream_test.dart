// Upstream-derived tests for workspace symbols (MON-F-25).
//
// Reference: VS Code `src/vs/workbench/contrib/search/common/search.ts`
// (commit bfbf12b35b9): `IWorkspaceSymbol`, `IWorkspaceSymbolProvider`,
// `WorkspaceSymbolItem`, `getWorkspaceSymbols` (`compareItems` + `groupBy`)
// and its `resolveWorkspaceSymbol?` capability.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Symbols implements WorkspaceSymbolProvider {
  _Symbols(this.symbols, {this.throws = false});

  final List<WorkspaceSymbol>? symbols;
  final bool throws;
  int calls = 0;
  String? lastQuery;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    calls++;
    lastQuery = query;
    if (throws) throw StateError('workspace symbols failed');
    return symbols;
  }
}

class _ResolvingSymbols extends _Symbols
    implements WorkspaceSymbolResolveProvider {
  _ResolvingSymbols(super.symbols);

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async => symbol;
}

WorkspaceSymbol symbol(
  String name, {
  String? kind,
  String? containerName,
  String? uri = 'file:///a.dart',
  int sl = 1,
  int sc = 1,
  int el = 1,
  int ec = 4,
  bool hasRange = true,
}) => WorkspaceSymbol(
  name: name,
  kind: kind,
  containerName: containerName,
  location: MonacoLocation(uri: uri, range: Range(sl, sc, el, ec)),
  hasRange: hasRange,
);

WorkspaceSymbolItem item(
  WorkspaceSymbol value, {
  WorkspaceSymbolProvider? provider,
}) => WorkspaceSymbolItem(
  symbol: value,
  provider: provider ?? _Symbols(const <WorkspaceSymbol>[]),
);

MonacoEditorController _controller() =>
    MonacoEditorController(text: 'foo', languageId: 'dart');

void main() {
  group('compareWorkspaceSymbolItems (upstream compareItems)', () {
    test('compares the symbol name first', () {
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Alpha')),
          item(symbol('beta')),
        ),
        lessThan(0),
      );
    });

    test('compares the numeric kind on equal names', () {
      // `a.symbol.kind - b.symbol.kind` with upstream's numeric SymbolKind:
      // class = 4 sorts before function = 11.
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class')),
          item(symbol('Foo', kind: 'function')),
        ),
        lessThan(0),
      );
      expect(symbolKindNumber('class'), 4);
      expect(symbolKindNumber('function'), 11);
      expect(symbolKindNumber('typeParameter'), 25);
      expect(symbolKindNumber('unknown'), isNull);
    });

    test('compares the uri on equal name and kind', () {
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class', uri: 'file:///a.dart')),
          item(symbol('Foo', kind: 'class', uri: 'file:///b.dart')),
        ),
        lessThan(0),
      );
    });

    test('compares ranges only when they do not intersect', () {
      // Intersecting ranges compare equal (upstream
      // `Range.areIntersecting` guard).
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class', sl: 1, sc: 1, el: 5, ec: 1)),
          item(symbol('Foo', kind: 'class', sl: 2, sc: 1, el: 3, ec: 1)),
        ),
        0,
      );
      // Disjoint ranges sort by start.
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class', sl: 1, sc: 1, el: 1, ec: 4)),
          item(symbol('Foo', kind: 'class', sl: 3, sc: 1, el: 3, ec: 4)),
        ),
        lessThan(0),
      );
    });

    test('a resolving provider sorts before a non-resolving one', () {
      // `search.ts:121-129`: the resolve comparison is the `else if` arm of the
      // range check, so it only runs when a location has no range. An LSP
      // 3.17 uri-only symbol (`hasRange: false`) has no `location.range`
      // upstream; a range-carrying symbol uses the range branch instead.
      final WorkspaceSymbol value = symbol(
        'Foo',
        kind: 'class',
        hasRange: false,
      );
      expect(
        compareWorkspaceSymbolItems(
          item(value, provider: _ResolvingSymbols(const <WorkspaceSymbol>[])),
          item(value),
        ),
        lessThan(0),
      );
      expect(
        compareWorkspaceSymbolItems(
          item(value),
          item(value, provider: _ResolvingSymbols(const <WorkspaceSymbol>[])),
        ),
        greaterThan(0),
      );
    });

    test('the resolve tie-break is only reached when a range is missing', () {
      // `search.ts:121-129` is `if (a.range && b.range) { ... } else if
      // (a.resolve && !b.resolve) ...`. Two intersecting ranges compare equal
      // and fall through to containerName — the resolve capability does NOT
      // break that tie.
      final WorkspaceSymbol intersecting = symbol(
        'Foo',
        kind: 'class',
        sl: 1,
        sc: 1,
        el: 5,
        ec: 1,
      );
      expect(
        compareWorkspaceSymbolItems(
          item(
            intersecting,
            provider: _ResolvingSymbols(const <WorkspaceSymbol>[]),
          ),
          item(intersecting),
        ),
        0,
      );
      // A disjoint range still decides before the resolve capability.
      expect(
        compareWorkspaceSymbolItems(
          item(
            symbol('Foo', kind: 'class', sl: 1, sc: 1, el: 1, ec: 4),
            provider: _ResolvingSymbols(const <WorkspaceSymbol>[]),
          ),
          item(symbol('Foo', kind: 'class', sl: 3, sc: 1, el: 3, ec: 4)),
        ),
        lessThan(0),
      );
      // ...and when both range-carrying locations intersect, containerName is
      // the next tie-breaker (no resolve comparison in between).
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class', containerName: 'A')),
          item(
            symbol('Foo', kind: 'class', containerName: 'B'),
            provider: _ResolvingSymbols(const <WorkspaceSymbol>[]),
          ),
        ),
        lessThan(0),
      );
      // An LSP 3.17 uri-only location (`hasRange: false`, no `location.range`
      // upstream) skips the range branch and uses the resolve tie-break.
      final WorkspaceSymbol uriOnly = symbol(
        'Foo',
        kind: 'class',
        hasRange: false,
      );
      expect(
        compareWorkspaceSymbolItems(
          item(uriOnly, provider: _ResolvingSymbols(const <WorkspaceSymbol>[])),
          item(uriOnly),
        ),
        lessThan(0),
      );
      // One side without a range is enough to reach the resolve `else if`,
      // even when the other side's synthetic range would intersect.
      expect(
        compareWorkspaceSymbolItems(
          item(uriOnly),
          item(
            symbol('Foo', kind: 'class'),
            provider: _ResolvingSymbols(const <WorkspaceSymbol>[]),
          ),
        ),
        greaterThan(0),
      );
    });

    test('intersecting ranges with resolve and non-resolve providers are '
        'grouped together (resolve does not separate equal items)', () {
      final WorkspaceSymbol value = symbol('Foo', kind: 'class');
      final List<WorkspaceSymbolItem> items = <WorkspaceSymbolItem>[
        item(value),
        item(value, provider: _ResolvingSymbols(const <WorkspaceSymbol>[])),
      ];
      // Upstream `groupBy(all, compareItems)` uses `compareItems === 0`, so
      // both items land in one group and only the first is kept.
      expect(groupAndDedupeWorkspaceSymbols(items), hasLength(1));
      expect(
        groupAndDedupeWorkspaceSymbols(items).single.provider,
        items[0].provider,
      );
    });

    test('containerName is the last tie-breaker', () {
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class', containerName: 'A')),
          item(symbol('Foo', kind: 'class', containerName: 'B')),
        ),
        lessThan(0),
      );
      expect(
        compareWorkspaceSymbolItems(
          item(symbol('Foo', kind: 'class')),
          item(symbol('Foo', kind: 'class', containerName: 'B')),
        ),
        lessThan(0),
      );
    });
  });

  group('symbolKindNumber (upstream SymbolKind enum)', () {
    test('maps every LSP kind to its upstream numeric value', () {
      // `common/languages.ts`: File = 0 … TypeParameter = 25.
      const Map<String, int> expected = <String, int>{
        'file': 0,
        'module': 1,
        'namespace': 2,
        'package': 3,
        'class': 4,
        'method': 5,
        'property': 6,
        'field': 7,
        'constructor': 8,
        'enum': 9,
        'interface': 10,
        'function': 11,
        'variable': 12,
        'constant': 13,
        'string': 14,
        'number': 15,
        'boolean': 16,
        'array': 17,
        'object': 18,
        'key': 19,
        'null': 20,
        'enumMember': 21,
        'struct': 22,
        'event': 23,
        'operator': 24,
        'typeParameter': 25,
      };
      expected.forEach((String kind, int value) {
        expect(symbolKindNumber(kind), value, reason: kind);
      });
      expect(symbolKindNumber('enum-member'), 21);
      expect(symbolKindNumber(null), isNull);
    });
  });

  group('groupAndDedupeWorkspaceSymbols (upstream groupBy)', () {
    test('sorts by the comparator and keeps the first of each group', () {
      final List<WorkspaceSymbolItem> items = <WorkspaceSymbolItem>[
        item(symbol('zeta')),
        item(symbol('alpha', kind: 'function')),
        item(symbol('alpha', kind: 'class')),
        item(symbol('alpha', kind: 'class')),
      ];
      final List<WorkspaceSymbolItem> result = groupAndDedupeWorkspaceSymbols(
        items,
      );
      expect(
        result.map((WorkspaceSymbolItem entry) => entry.symbol.name),
        <String>['alpha', 'alpha', 'zeta'],
      );
      expect(result[0].symbol.kind, 'class');
      expect(result[1].symbol.kind, 'function');
    });

    test('intersecting ranges with the same identity are de-duplicated', () {
      final List<WorkspaceSymbolItem> items = <WorkspaceSymbolItem>[
        item(symbol('Foo', kind: 'class', sl: 1, sc: 1, el: 5, ec: 1)),
        item(symbol('Foo', kind: 'class', sl: 2, sc: 1, el: 3, ec: 1)),
      ];
      expect(groupAndDedupeWorkspaceSymbols(items), hasLength(1));
    });

    test('name comparison is case-sensitive (upstream compare())', () {
      final List<WorkspaceSymbolItem> result = groupAndDedupeWorkspaceSymbols(
        <WorkspaceSymbolItem>[
          item(symbol('beta')),
          item(symbol('Beta')),
          item(symbol('Alpha')),
        ],
      );
      // `compare(a, b)` compares code units: upper-case letters sort first.
      expect(
        result.map((WorkspaceSymbolItem entry) => entry.symbol.name),
        <String>['Alpha', 'Beta', 'beta'],
      );
    });

    test('an empty item list stays empty', () {
      expect(
        groupAndDedupeWorkspaceSymbols(const <WorkspaceSymbolItem>[]),
        isEmpty,
      );
    });
  });

  group('WorkspaceSymbolService (upstream getWorkspaceSymbols)', () {
    test('merges providers, isolates failures and sorts the result', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Symbols(<WorkspaceSymbol>[
          symbol('zeta', kind: 'function', uri: 'file:///z.dart'),
          symbol('alpha', kind: 'class', uri: 'file:///a.dart'),
        ]),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<WorkspaceSymbolItem> items = await service
          .provideWorkspaceSymbols(controller: controller, query: 'a');
      expect(
        items.map((WorkspaceSymbolItem entry) => entry.symbol.name),
        <String>['alpha', 'zeta'],
      );
      expect(items.first.provider, isA<WorkspaceSymbolProvider>());
    });

    test('a failing provider is skipped and others still answer', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Symbols(null, throws: true),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Symbols(<WorkspaceSymbol>[symbol('ok', kind: 'class')]),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<WorkspaceSymbolItem> items = await service
          .provideWorkspaceSymbols(controller: controller, query: '');
      expect(items.single.symbol.name, 'ok');
    });

    test('a cancelled token yields no results', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Symbols(<WorkspaceSymbol>[symbol('late', kind: 'class')]),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource()..cancel();
      expect(
        await service.provideWorkspaceSymbols(
          controller: controller,
          query: '',
          token: cts.token,
        ),
        isEmpty,
      );
    });

    test('the query is forwarded to the providers', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      final _Symbols provider = _Symbols(<WorkspaceSymbol>[
        symbol('anything', kind: 'class'),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await service.provideSymbols(controller: controller, query: 'Foo');
      expect(provider.lastQuery, 'Foo');
    });

    test('provideSymbols projects the items to the symbols only', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Symbols(<WorkspaceSymbol>[
          symbol('b', kind: 'function', uri: 'file:///b.dart'),
          symbol('a', kind: 'class', uri: 'file:///a.dart'),
        ]),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<WorkspaceSymbol> symbols = await service.provideSymbols(
        controller: controller,
        query: '',
      );
      expect(symbols.map((WorkspaceSymbol value) => value.name), <String>[
        'a',
        'b',
      ]);
    });

    // Port-only view: upstream has no language scoping for workspace symbols
    // (`WorkspaceSymbolProviderRegistry` has no selectors); the scoped
    // `provideWorkspaceSymbols` is kept for callers that want it.
    test(
      'the language-scoped view does not query providers of other languages',
      () async {
        final WorkspaceSymbolService service = WorkspaceSymbolService();
        final _Symbols json = _Symbols(<WorkspaceSymbol>[
          symbol('jsonOnly', kind: 'class'),
        ]);
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: json,
          priority: 99,
        );
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        expect(
          await service.provideWorkspaceSymbols(
            controller: controller,
            query: '',
          ),
          isEmpty,
        );
        expect(json.calls, 0);
      },
    );
  });

  // `WorkspaceSymbolProviderRegistry` (`search.ts:60-83`) is a plain list:
  // `register(provider)` pushes and `all()` returns `_supports.slice(0)` —
  // every provider, no selector — and `getWorkspaceSymbols` (`:89-137`) asks
  // all of it. `LanguageFeatureRegistry.all` is that list for the
  // selector-scoped registry the port's service keeps, and
  // `provideAllWorkspaceSymbols` is the upstream query over it.
  group(
    'WorkspaceSymbolProviderRegistry.all (upstream selector-less list)',
    () {
      test('lists every provider in registration order, selectors ignored', () {
        final LanguageFeatureRegistry<WorkspaceSymbolProvider> registry =
            LanguageFeatureRegistry<WorkspaceSymbolProvider>();
        final _Symbols json = _Symbols(const <WorkspaceSymbol>[]);
        final _Symbols dart = _Symbols(const <WorkspaceSymbol>[]);
        final _Symbols any = _Symbols(const <WorkspaceSymbol>[]);
        registry.register(
          selector: const LanguageSelector.language('json'),
          provider: json,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: dart,
        );
        registry.register(
          selector: LanguageSelector.pattern(RegExp(r'.*')),
          provider: any,
        );
        expect(registry.all, <WorkspaceSymbolProvider>[json, dart, any]);
        // The selector-scoped view is unchanged.
        expect(registry.providersFor('dart'), <WorkspaceSymbolProvider>[
          any,
          dart,
        ]);
        expect(registry.providersFor('json'), <WorkspaceSymbolProvider>[
          any,
          json,
        ]);
        expect(registry.providersFor('plaintext'), <WorkspaceSymbolProvider>[
          any,
        ]);
        expect(registry.length, 3);
      });

      test('all() is a copy that follows unregistration', () {
        final LanguageFeatureRegistry<WorkspaceSymbolProvider> registry =
            LanguageFeatureRegistry<WorkspaceSymbolProvider>();
        final _Symbols first = _Symbols(const <WorkspaceSymbol>[]);
        final _Symbols second = _Symbols(const <WorkspaceSymbol>[]);
        registry.register(
          selector: const LanguageSelector.language('json'),
          provider: first,
        );
        final MonacoDisposable remove = registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: second,
        );
        final List<WorkspaceSymbolProvider> snapshot = registry.all;
        snapshot.clear();
        expect(registry.all, <WorkspaceSymbolProvider>[
          first,
          second,
        ], reason: '`_supports.slice(0)`: the caller gets its own list');
        remove();
        expect(registry.all, <WorkspaceSymbolProvider>[first]);
      });

      test('an empty registry lists nothing', () {
        expect(LanguageFeatureRegistry<WorkspaceSymbolProvider>().all, isEmpty);
      });
    },
  );

  group('WorkspaceSymbolService.provideAllWorkspaceSymbols (upstream '
      'getWorkspaceSymbols)', () {
    test(
      'asks every registered provider whatever language it serves',
      () async {
        final WorkspaceSymbolService service = WorkspaceSymbolService();
        final _Symbols json = _Symbols(<WorkspaceSymbol>[
          symbol('jsonOnly', kind: 'class'),
        ]);
        final _Symbols dart = _Symbols(<WorkspaceSymbol>[
          symbol('dartOnly', kind: 'class'),
        ]);
        final _Symbols failing = _Symbols(null, throws: true);
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: json,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: failing,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: dart,
        );
        final List<WorkspaceSymbolItem> items = await service
            .provideAllWorkspaceSymbols(query: 'Only');
        expect(
          items.map((WorkspaceSymbolItem entry) => entry.symbol.name),
          <String>['dartOnly', 'jsonOnly'],
        );
        expect(json.calls, 1);
        expect(dart.calls, 1);
        expect(failing.calls, 1);
        expect(json.lastQuery, 'Only');
        expect(dart.lastQuery, 'Only');
        // The items carry the main-thread cached wrappers (`$registerNavigate
        // TypeSupport`), so `resolveWorkspaceSymbol` works on accept.
        expect(
          items.every(
            (WorkspaceSymbolItem entry) =>
                entry.provider is WorkspaceSymbolCachedProvider,
          ),
          isTrue,
        );
      },
    );

    test('de-duplicates across providers, first registered provider kept', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      final _Symbols json = _Symbols(<WorkspaceSymbol>[
        symbol('dup', kind: 'class'),
      ]);
      final _Symbols dart = _Symbols(<WorkspaceSymbol>[
        symbol('dup', kind: 'class'),
        symbol('other', kind: 'class'),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: json,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dart,
      );
      final List<WorkspaceSymbolItem> items = await service
          .provideAllWorkspaceSymbols(query: '');
      expect(
        items.map((WorkspaceSymbolItem entry) => entry.symbol.name),
        <String>['dup', 'other'],
      );
      // `groupBy(all, compareItems).map(group => group[0])`: the port collects
      // in registration order, so the json provider's item is the one kept.
      expect(
        identical(
          (items.first.provider as WorkspaceSymbolCachedProvider).provider,
          json,
        ),
        isTrue,
      );
      expect(
        identical(
          items.first.provider,
          (await service.provideAllWorkspaceSymbols(query: '')).first.provider,
        ),
        isTrue,
        reason: 'one cached wrapper per registered provider',
      );
    });

    test('a cancelled token yields no results', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      final _Symbols json = _Symbols(<WorkspaceSymbol>[
        symbol('late', kind: 'class'),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: json,
      );
      final CancellationTokenSource cts = CancellationTokenSource()..cancel();
      expect(
        await service.provideAllWorkspaceSymbols(query: '', token: cts.token),
        isEmpty,
      );
    });
  });
}
