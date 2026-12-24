// Upstream-derived tests for the workspace-symbol cache layer (MON-F-49).
//
// Reference: VS Code (commit bfbf12b35b9)
//  * `src/vs/workbench/api/common/extHostLanguageFeatures.ts:824-880`
//    (`NavigateTypeAdapter`),
//  * `src/vs/workbench/api/common/cache.ts` (`Cache<T>`),
//  * `src/vs/workbench/api/browser/mainThreadLanguageFeatures.ts:499-519`
//    (`$registerNavigateTypeSupport`, the single `lastResultId`),
//  * `src/vs/workbench/api/test/browser/extHostWorkspaceSymbols.test.ts`
//    ("does not resolve workspace symbols returned after cancellation",
//     "resolves active workspace symbols until release").
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart'
    show documentSymbolTagDeprecated;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

WorkspaceSymbol symbol(
  String name, {
  String? kind = 'function',
  String? containerName,
  String uri = 'file:///symbols/example.ts',
  int line = 1,
  int column = 1,
}) => WorkspaceSymbol(
  name: name,
  kind: kind,
  containerName: containerName,
  location: MonacoLocation(
    uri: uri,
    range: Range(line, column, line, column + 1),
  ),
);

class _StaticProvider implements WorkspaceSymbolProvider {
  _StaticProvider(this.symbols);

  final List<WorkspaceSymbol>? symbols;
  int provideCalls = 0;
  String? lastQuery;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    provideCalls++;
    lastQuery = query;
    return symbols;
  }
}

class _ThrowingProvider implements WorkspaceSymbolProvider {
  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    throw StateError('workspace symbols failed');
  }
}

class _DeferredResolvingProvider
    implements WorkspaceSymbolProvider, WorkspaceSymbolResolveProvider {
  final Completer<List<WorkspaceSymbol>?> completer =
      Completer<List<WorkspaceSymbol>?>();
  final List<WorkspaceSymbol> resolvedInputs = <WorkspaceSymbol>[];
  int provideCalls = 0;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) {
    provideCalls++;
    return completer.future;
  }

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    resolvedInputs.add(symbol);
    return symbol;
  }
}

class _ResolvingProvider
    implements WorkspaceSymbolProvider, WorkspaceSymbolResolveProvider {
  _ResolvingProvider(this.symbols, {this.resolve});

  List<WorkspaceSymbol>? symbols;
  final WorkspaceSymbol? Function(WorkspaceSymbol symbol)? resolve;
  final List<WorkspaceSymbol> resolvedInputs = <WorkspaceSymbol>[];
  int provideCalls = 0;
  int resolveCalls = 0;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    provideCalls++;
    return symbols;
  }

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    resolveCalls++;
    resolvedInputs.add(symbol);
    if (resolve != null) return resolve!(symbol);
    return symbol;
  }
}

/// A resolve-capable provider whose resolve support is a runtime capability
/// (the port's model for an LSP server advertising
/// `workspaceSymbolProvider.resolveProvider`).
class _ConditionalResolvingProvider
    implements
        WorkspaceSymbolProvider,
        WorkspaceSymbolResolveProvider,
        WorkspaceSymbolResolveCapability {
  _ConditionalResolvingProvider(this.symbols);

  List<WorkspaceSymbol>? symbols;
  bool enabled = false;
  int provideCalls = 0;
  int resolveCalls = 0;

  @override
  bool get supportsWorkspaceSymbolResolve => enabled;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    provideCalls++;
    return symbols;
  }

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    resolveCalls++;
    return WorkspaceSymbol(
      name: '${symbol.name}!',
      kind: symbol.kind,
      containerName: symbol.containerName,
      location: symbol.location,
      tags: symbol.tags,
      data: symbol.data,
      hasRange: symbol.hasRange,
    );
  }
}

CancellationToken _token() => CancellationTokenSource().token;

void main() {
  group('WorkspaceSymbolCache (upstream Cache<T>)', () {
    test('starts the session id pool at 1 and resolves [sessionId, index]', () {
      final WorkspaceSymbolCache cache = WorkspaceSymbolCache();
      final List<WorkspaceSymbol> first = <WorkspaceSymbol>[
        symbol('a'),
        symbol('b'),
      ];
      final List<WorkspaceSymbol> second = <WorkspaceSymbol>[symbol('c')];

      expect(cache.add(first), 1);
      expect(cache.add(second), 2);
      expect(identical(cache.get(1, 0), first[0]), isTrue);
      expect(identical(cache.get(1, 1), first[1]), isTrue);
      expect(identical(cache.get(2, 0), second[0]), isTrue);
      expect(cache.get(1, 2), isNull);
      expect(cache.get(1, -1), isNull);
      expect(cache.get(3, 0), isNull);
      expect(cache.sessionCount, 2);
    });

    test('delete releases a session and ids are never reused', () {
      final WorkspaceSymbolCache cache = WorkspaceSymbolCache();
      final int first = cache.add(<WorkspaceSymbol>[symbol('a')]);
      cache.delete(first);
      expect(cache.get(first, 0), isNull);
      expect(cache.sessionCount, 0);
      expect(cache.add(<WorkspaceSymbol>[symbol('b')]), 2);
      expect(cache.sessionCount, 1);
    });
  });

  group('WorkspaceSymbolAdapter (upstream NavigateTypeAdapter)', () {
    test('does not cache or resolve workspace symbols after cancellation', () async {
      // Upstream `extHostWorkspaceSymbols.test.ts` "does not resolve workspace
      // symbols returned after cancellation".
      final _DeferredResolvingProvider provider = _DeferredResolvingProvider();
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
      final CancellationTokenSource cancellation = CancellationTokenSource();

      final Future<WorkspaceSymbolsDto> request = adapter
          .provideWorkspaceSymbols('late', cancellation.token);
      cancellation.cancel();
      provider.completer.complete(<WorkspaceSymbol>[
        symbol('late', kind: 'function'),
      ]);
      final WorkspaceSymbolsDto result = await request;

      expect(provider.provideCalls, 1);
      expect(result.cacheId, isNull);
      expect(result.symbols, isEmpty);
      expect(adapter.cache.sessionCount, 0);

      // Probe the entry that would exist if the late result had been cached.
      final WorkspaceSymbol? probed = await adapter.resolveWorkspaceSymbol(
        WorkspaceSymbol(
          name: 'late',
          kind: 'function',
          location: symbol('late').location,
          cacheId: const <int>[1, 0],
        ),
        _token(),
      );
      expect(probed, isNull);
      expect(provider.resolvedInputs, isEmpty);
    });

    test(
      'caches a non-empty result and tags items with [sessionId, index]',
      () async {
        final _ResolvingProvider provider = _ResolvingProvider(
          <WorkspaceSymbol>[symbol('a'), symbol('b')],
        );
        final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);

        final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
          'q',
          _token(),
        );

        expect(provider.provideCalls, 1);
        expect(dto.cacheId, 1);
        expect(dto.symbols.map((WorkspaceSymbol value) => value.name), <String>[
          'a',
          'b',
        ]);
        expect(dto.symbols[0].cacheId, <int>[1, 0]);
        expect(dto.symbols[1].cacheId, <int>[1, 1]);
        expect(adapter.cache.sessionCount, 1);
      },
    );

    test(
      'null and empty results return an empty DTO without a cache entry',
      () async {
        for (final List<WorkspaceSymbol>? value in <List<WorkspaceSymbol>?>[
          null,
          const <WorkspaceSymbol>[],
        ]) {
          final _StaticProvider provider = _StaticProvider(value);
          final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(
            provider,
          );

          final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
            'q',
            _token(),
          );

          expect(provider.provideCalls, 1);
          expect(dto.cacheId, isNull);
          expect(dto.symbols, isEmpty);
          expect(adapter.cache.sessionCount, 0);
        }
      },
    );

    test(
      'nameless symbols are skipped but cache indices follow provider order',
      () async {
        final _ResolvingProvider provider = _ResolvingProvider(
          <WorkspaceSymbol>[symbol(''), symbol('ok')],
        );
        final List<String> warnings = <String>[];
        final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(
          provider,
          warnings: warnings,
        );

        final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
          'q',
          _token(),
        );

        expect(dto.cacheId, 1);
        expect(dto.symbols.single.name, 'ok');
        expect(dto.symbols.single.cacheId, <int>[1, 1]);
        expect(warnings, hasLength(1));
        expect(warnings.single, contains('INVALID SymbolInformation'));
        // The raw provider result stays in the cache at its original index.
        expect(adapter.cache.get(1, 0)!.name, '');
        expect(adapter.cache.get(1, 1)!.name, 'ok');
      },
    );

    test('a provider failure propagates and leaves the cache empty', () async {
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(
        _ThrowingProvider(),
      );
      await expectLater(
        adapter.provideWorkspaceSymbols('q', _token()),
        throwsStateError,
      );
      expect(adapter.cache.sessionCount, 0);
    });
  });

  group('WorkspaceSymbolAdapter.resolveWorkspaceSymbol', () {
    test('resolves active workspace symbols until release', () async {
      // Upstream `extHostWorkspaceSymbols.test.ts` "resolves active workspace
      // symbols until release".
      final WorkspaceSymbol active = symbol('active', kind: 'function');
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        active,
      ]);
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);

      final WorkspaceSymbolsDto result = await adapter.provideWorkspaceSymbols(
        'active',
        _token(),
      );
      expect(result.cacheId, isNotNull);
      final WorkspaceSymbol item = result.symbols.single;

      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        item,
        _token(),
      );
      expect(provider.resolvedInputs, contains(active));
      expect(resolved!.name, 'active');
      expect(resolved.cacheId, <int>[result.cacheId!, 0]);

      adapter.releaseWorkspaceSymbols(result.cacheId!);
      expect(await adapter.resolveWorkspaceSymbol(item, _token()), isNull);
      expect(provider.resolveCalls, 1);
    });

    test('merges resolved fields over the cached symbol and keeps the cache id', () async {
      final WorkspaceSymbol original = symbol(
        'original',
        kind: 'function',
        containerName: 'origContainer',
      );
      final _ResolvingProvider provider = _ResolvingProvider(
        <WorkspaceSymbol>[original],
        resolve: (WorkspaceSymbol value) => symbol(
          'resolved',
          kind: 'class',
          containerName: null,
          uri: 'file:///other.ts',
          line: 7,
          column: 2,
        ),
      );
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);

      final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
        'q',
        _token(),
      );
      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        dto.symbols.single,
        _token(),
      );

      // Upstream `mixin(symbol, WorkspaceSymbol.from(value), true)`: every key
      // of the converted result overwrites the revived symbol, and the
      // transport `cacheId` is preserved because the converted object has no
      // such key.
      expect(resolved!.name, 'resolved');
      expect(resolved.kind, 'class');
      expect(resolved.containerName, isNull);
      expect(resolved.location.uri, 'file:///other.ts');
      expect(resolved.location.range.startLineNumber, 7);
      expect(resolved.location.range.startColumn, 2);
      expect(resolved.cacheId, dto.symbols.single.cacheId);
    });

    test(
      'returns the symbol unchanged without a resolve-capable provider',
      () async {
        final _StaticProvider provider = _StaticProvider(<WorkspaceSymbol>[
          symbol('plain'),
        ]);
        final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
        final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
          'q',
          _token(),
        );

        final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
          dto.symbols.single,
          _token(),
        );
        expect(resolved!.name, 'plain');
        expect(resolved.cacheId, <int>[1, 0]);
      },
    );

    test('returns the symbol unchanged when it carries no cache id', () async {
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        symbol('cached'),
      ]);
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
      await adapter.provideWorkspaceSymbols('q', _token());

      final WorkspaceSymbol direct = symbol('direct');
      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        direct,
        _token(),
      );
      expect(resolved, same(direct));
      expect(provider.resolveCalls, 0);
    });

    test('a cache miss returns null without calling the provider', () async {
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        symbol('cached'),
      ]);
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
      await adapter.provideWorkspaceSymbols('q', _token());

      for (final List<int> cacheId in <List<int>>[
        <int>[99, 0],
        <int>[1, 5],
        <int>[1],
      ]) {
        final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
          WorkspaceSymbol(
            name: 'cached',
            location: symbol('cached').location,
            cacheId: cacheId,
          ),
          _token(),
        );
        expect(resolved, isNull, reason: 'cacheId=$cacheId');
      }
      expect(provider.resolveCalls, 0);
    });

    test('a null resolve result yields null so callers fall back', () async {
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        symbol('cached'),
      ], resolve: (WorkspaceSymbol value) => null);
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
      final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
        'q',
        _token(),
      );

      expect(
        await adapter.resolveWorkspaceSymbol(dto.symbols.single, _token()),
        isNull,
      );
      expect(provider.resolveCalls, 1);
    });
  });

  group('WorkspaceSymbolCachedProvider (upstream mainThread lastResultId)', () {
    test('keeps only the latest cached session per provider', () async {
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        symbol('first'),
      ]);
      final WorkspaceSymbolResolvingCachedProvider cached =
          WorkspaceSymbolResolvingCachedProvider(provider);

      final List<WorkspaceSymbol>? first = await cached.provideWorkspaceSymbols(
        'first',
        _token(),
      );
      expect(cached.lastResultId, 1);
      final WorkspaceSymbol firstSymbol = first!.single;
      expect(firstSymbol.cacheId, <int>[1, 0]);
      expect(
        (await cached.resolveWorkspaceSymbol(firstSymbol, _token()))!.name,
        'first',
      );
      expect(provider.resolveCalls, 1);

      provider.symbols = <WorkspaceSymbol>[symbol('second')];
      final List<WorkspaceSymbol>? second = await cached
          .provideWorkspaceSymbols('second', _token());
      expect(cached.lastResultId, 2);
      expect(cached.adapter.cache.sessionCount, 1);
      expect(provider.resolveCalls, 1);

      // The previous session was released when the new result arrived.
      expect(
        await cached.resolveWorkspaceSymbol(firstSymbol, _token()),
        isNull,
      );
      expect(provider.resolveCalls, 1);

      final WorkspaceSymbol? fresh = await cached.resolveWorkspaceSymbol(
        second!.single,
        _token(),
      );
      expect(fresh!.name, 'second');
      expect(fresh.cacheId, <int>[2, 0]);
      expect(provider.resolveCalls, 2);
    });

    test('an empty next result releases the previous session and clears lastResultId', () async {
      final _ResolvingProvider provider = _ResolvingProvider(<WorkspaceSymbol>[
        symbol('only'),
      ]);
      final WorkspaceSymbolResolvingCachedProvider cached =
          WorkspaceSymbolResolvingCachedProvider(provider);
      final List<WorkspaceSymbol>? first = await cached.provideWorkspaceSymbols(
        'q',
        _token(),
      );
      expect(cached.lastResultId, 1);

      provider.symbols = const <WorkspaceSymbol>[];
      final List<WorkspaceSymbol>? second = await cached
          .provideWorkspaceSymbols('q', _token());

      expect(second, isEmpty);
      expect(cached.lastResultId, isNull);
      expect(cached.adapter.cache.sessionCount, 0);
      expect(
        await cached.resolveWorkspaceSymbol(first!.single, _token()),
        isNull,
      );
    });

    test(
      'a cancelled request releases the previous session without caching',
      () async {
        final _ResolvingProvider provider = _ResolvingProvider(
          <WorkspaceSymbol>[symbol('first')],
        );
        final WorkspaceSymbolResolvingCachedProvider cached =
            WorkspaceSymbolResolvingCachedProvider(provider);
        final List<WorkspaceSymbol>? first = await cached
            .provideWorkspaceSymbols('first', _token());
        expect(cached.lastResultId, 1);

        provider.symbols = <WorkspaceSymbol>[symbol('late')];
        final CancellationTokenSource cancellation = CancellationTokenSource();
        final Future<List<WorkspaceSymbol>?> request = cached
            .provideWorkspaceSymbols('late', cancellation.token);
        cancellation.cancel();
        final List<WorkspaceSymbol>? second = await request;

        expect(second, isEmpty);
        expect(cached.lastResultId, isNull);
        expect(cached.adapter.cache.sessionCount, 0);
        expect(
          await cached.resolveWorkspaceSymbol(first!.single, _token()),
          isNull,
        );
      },
    );

    test('only a resolve-capable raw provider yields a resolver wrapper', () {
      final WorkspaceSymbolCachedProvider plain = WorkspaceSymbolCachedProvider(
        _StaticProvider(<WorkspaceSymbol>[symbol('x')]),
      );
      expect(plain, isNot(isA<WorkspaceSymbolResolveProvider>()));
      expect(
        WorkspaceSymbolItem(symbol: symbol('x'), provider: plain).canResolve,
        isFalse,
      );

      final WorkspaceSymbolResolvingCachedProvider resolving =
          WorkspaceSymbolResolvingCachedProvider(
            _ResolvingProvider(<WorkspaceSymbol>[symbol('x')]),
          );
      expect(resolving, isA<WorkspaceSymbolResolveProvider>());
      expect(
        WorkspaceSymbolItem(
          symbol: symbol('x'),
          provider: resolving,
        ).canResolve,
        isTrue,
      );
    });

    test(
      'flows through WorkspaceSymbolService sorting, dedupe and resolve',
      () async {
        final _ResolvingProvider raw = _ResolvingProvider(
          <WorkspaceSymbol>[
            symbol('b', uri: 'file:///b.dart'),
            symbol('a', uri: 'file:///a.dart'),
          ],
          resolve: (WorkspaceSymbol value) => WorkspaceSymbol(
            name: '${value.name}!',
            kind: value.kind,
            containerName: value.containerName,
            location: value.location,
          ),
        );
        final WorkspaceSymbolCachedProvider provider =
            WorkspaceSymbolResolvingCachedProvider(raw);
        final WorkspaceSymbolService service = WorkspaceSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final List<WorkspaceSymbolItem> items = await service
            .provideWorkspaceSymbols(controller: controller, query: '');
        expect(
          items.map((WorkspaceSymbolItem entry) => entry.symbol.name),
          <String>['a', 'b'],
        );
        final WorkspaceSymbolItem a = items.first;
        expect(a.canResolve, isTrue);
        // Provider order is b then a; the cache index follows that order.
        expect(a.symbol.cacheId, <int>[1, 1]);
        final WorkspaceSymbolResolveProvider resolver =
            a.provider as WorkspaceSymbolResolveProvider;
        final WorkspaceSymbol? resolved = await resolver.resolveWorkspaceSymbol(
          a.symbol,
          _token(),
        );
        expect(resolved!.name, 'a!');
        expect(resolved.cacheId, <int>[1, 1]);

        // The next query replaces (releases) the previous cached session.
        await service.provideSymbols(controller: controller, query: '');
        expect(
          await resolver.resolveWorkspaceSymbol(a.symbol, _token()),
          isNull,
        );
        expect(raw.resolveCalls, 1);
      },
    );

    test('WorkspaceSymbolService wraps raw providers on first use (mainThread '
        'registration wrapper)', () async {
      final _ResolvingProvider raw = _ResolvingProvider(
        <WorkspaceSymbol>[symbol('raw')],
        resolve: (WorkspaceSymbol value) => WorkspaceSymbol(
          name: '${value.name}!',
          kind: value.kind,
          containerName: value.containerName,
          location: value.location,
        ),
      );
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: raw,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);

      final List<WorkspaceSymbolItem> firstItems = await service
          .provideWorkspaceSymbols(controller: controller, query: '');
      final WorkspaceSymbolItem first = firstItems.single;
      expect(first.provider, isA<WorkspaceSymbolCachedProvider>());
      expect(first.provider, isNot(same(raw)));
      expect(first.canResolve, isTrue);
      expect(first.symbol.cacheId, <int>[1, 0]);
      final WorkspaceSymbolResolveProvider resolver =
          first.provider as WorkspaceSymbolResolveProvider;
      expect(
        (await resolver.resolveWorkspaceSymbol(first.symbol, _token()))!.name,
        'raw!',
      );

      final List<WorkspaceSymbolItem> secondItems = await service
          .provideWorkspaceSymbols(controller: controller, query: '');
      final WorkspaceSymbolItem second = secondItems.single;
      expect(identical(second.provider, first.provider), isTrue);
      expect(second.symbol.cacheId, <int>[2, 0]);
      // Query 2 released the single previous session (lastResultId).
      expect(
        await resolver.resolveWorkspaceSymbol(first.symbol, _token()),
        isNull,
      );
      expect(
        (await resolver.resolveWorkspaceSymbol(second.symbol, _token()))!.name,
        'raw!',
      );
      expect(raw.resolveCalls, 2);

      // Already-wrapped providers are not wrapped a second time.
      final _ResolvingProvider wrappedRaw = _ResolvingProvider(
        <WorkspaceSymbol>[symbol('wrapped')],
      );
      final WorkspaceSymbolCachedProvider own =
          WorkspaceSymbolResolvingCachedProvider(wrappedRaw);
      final WorkspaceSymbolService secondService = WorkspaceSymbolService();
      secondService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: own,
      );
      final WorkspaceSymbolItem wrappedItem =
          (await secondService.provideWorkspaceSymbols(
            controller: controller,
            query: '',
          )).single;
      expect(identical(wrappedItem.provider, own), isTrue);
    });

    test(
      'WorkspaceSymbolService keeps non-resolving wraps non-resolving',
      () async {
        final _StaticProvider raw = _StaticProvider(<WorkspaceSymbol>[
          symbol('plain'),
        ]);
        final WorkspaceSymbolService service = WorkspaceSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: raw,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final WorkspaceSymbolItem item = (await service.provideWorkspaceSymbols(
          controller: controller,
          query: '',
        )).single;
        expect(item.provider, isA<WorkspaceSymbolCachedProvider>());
        expect(item.provider, isNot(isA<WorkspaceSymbolResolveProvider>()));
        expect(item.canResolve, isFalse);
        expect(item.symbol.cacheId, <int>[1, 0]);
      },
    );
  });

  group('WorkspaceSymbol transport fields and runtime resolve capability', () {
    test('adapter caches tags/data/hasRange and merges the resolved fields '
        'over the cached symbol', () async {
      final WorkspaceSymbol original = WorkspaceSymbol(
        name: 'original',
        kind: 'function',
        containerName: 'OrigContainer',
        location: MonacoLocation(
          uri: 'file:///original.dart',
          range: Range(1, 1, 1, 5),
        ),
        tags: const <String>{documentSymbolTagDeprecated},
        data: <String, Object?>{'id': 7},
      );
      final _ResolvingProvider provider = _ResolvingProvider(
        <WorkspaceSymbol>[original],
        resolve: (WorkspaceSymbol value) => WorkspaceSymbol(
          name: 'resolved',
          kind: 'class',
          location: MonacoLocation(
            uri: 'file:///resolved.dart',
            range: Range(2, 2, 2, 4),
          ),
          hasRange: false,
        ),
      );
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);

      final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
        'q',
        _token(),
      );
      final WorkspaceSymbol cachedCopy = dto.symbols.single;
      expect(cachedCopy.cacheId, <int>[1, 0]);
      expect(cachedCopy.tags, <String>{documentSymbolTagDeprecated});
      expect(cachedCopy.isDeprecated, isTrue);
      expect(cachedCopy.data, <String, Object?>{'id': 7});
      expect(cachedCopy.hasRange, isTrue);
      // The cached original keeps its fields too.
      final WorkspaceSymbol fromCache = adapter.cache.get(1, 0)!;
      expect(fromCache.tags, <String>{documentSymbolTagDeprecated});
      expect(fromCache.data, <String, Object?>{'id': 7});

      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        cachedCopy,
        _token(),
      );
      expect(provider.resolveCalls, 1);
      expect(resolved!.name, 'resolved');
      expect(resolved.kind, 'class');
      expect(resolved.containerName, isNull);
      expect(resolved.location.uri, 'file:///resolved.dart');
      expect(resolved.location.range, Range(2, 2, 2, 4));
      // Resolved fields overwrite; the cache id survives.
      expect(resolved.cacheId, <int>[1, 0]);
      expect(resolved.tags, isEmpty);
      expect(resolved.isDeprecated, isFalse);
      expect(resolved.hasRange, isFalse);
      // Upstream `WorkspaceSymbol.from` has no `data` key: the cached data
      // survives a resolved value that carries none.
      expect(resolved.data, <String, Object?>{'id': 7});
    });

    test('a cached uri-only symbol keeps hasRange=false; resolved fields '
        'overwrite it', () async {
      final WorkspaceSymbol uriOnly = WorkspaceSymbol(
        name: 'uriOnly',
        kind: 'class',
        location: MonacoLocation(
          uri: 'file:///only.dart',
          range: Range(1, 1, 1, 1),
        ),
        data: 'opaque',
        hasRange: false,
      );
      final _ResolvingProvider provider = _ResolvingProvider(
        <WorkspaceSymbol>[uriOnly],
        resolve: (WorkspaceSymbol value) => WorkspaceSymbol(
          name: value.name,
          kind: value.kind,
          location: MonacoLocation(
            uri: 'file:///only.dart',
            range: Range(3, 3, 3, 9),
          ),
          data: 'resolved-data',
        ),
      );
      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);

      final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
        'q',
        _token(),
      );
      expect(dto.symbols.single.hasRange, isFalse);
      expect(dto.symbols.single.data, 'opaque');

      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        dto.symbols.single,
        _token(),
      );
      expect(resolved!.hasRange, isTrue);
      expect(resolved.location.range, Range(3, 3, 3, 9));
      // A non-null resolved data overwrites the cached one.
      expect(resolved.data, 'resolved-data');
      expect(resolved.cacheId, <int>[1, 0]);
    });

    test(
      'runtime resolve capability gates canResolve and adapter resolve',
      () async {
        final _ConditionalResolvingProvider provider =
            _ConditionalResolvingProvider(<WorkspaceSymbol>[
              symbol('conditional'),
            ]);
        final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(provider);
        expect(
          WorkspaceSymbolItem(
            symbol: symbol('probe'),
            provider: provider,
          ).canResolve,
          isFalse,
        );

        final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
          'q',
          _token(),
        );
        // Capability disabled: upstream returns the symbol unchanged (the
        // provider has no resolve method) without calling it.
        final WorkspaceSymbol unchanged = (await adapter.resolveWorkspaceSymbol(
          dto.symbols.single,
          _token(),
        ))!;
        expect(unchanged, same(dto.symbols.single));
        expect(provider.resolveCalls, 0);

        provider.enabled = true;
        expect(
          WorkspaceSymbolItem(
            symbol: symbol('probe'),
            provider: provider,
          ).canResolve,
          isTrue,
        );
        final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
          dto.symbols.single,
          _token(),
        );
        expect(provider.resolveCalls, 1);
        expect(resolved!.name, 'conditional!');
        expect(resolved.cacheId, <int>[1, 0]);
        expect(adapter.cache.sessionCount, 1);
      },
    );

    test('WorkspaceSymbolResolvingCachedProvider reflects the raw provider '
        'runtime capability', () async {
      final _ConditionalResolvingProvider provider =
          _ConditionalResolvingProvider(<WorkspaceSymbol>[
            symbol('conditional'),
          ]);
      final WorkspaceSymbolResolvingCachedProvider cached =
          WorkspaceSymbolResolvingCachedProvider(provider);
      expect(cached.supportsWorkspaceSymbolResolve, isFalse);
      expect(
        WorkspaceSymbolItem(
          symbol: symbol('probe'),
          provider: cached,
        ).canResolve,
        isFalse,
      );
      final WorkspaceSymbol first = (await cached.provideWorkspaceSymbols(
        'q',
        _token(),
      ))!.single;
      expect(await cached.resolveWorkspaceSymbol(first, _token()), same(first));
      expect(provider.resolveCalls, 0);

      provider.enabled = true;
      expect(cached.supportsWorkspaceSymbolResolve, isTrue);
      expect(
        WorkspaceSymbolItem(
          symbol: symbol('probe'),
          provider: cached,
        ).canResolve,
        isTrue,
      );
      final WorkspaceSymbol? resolved = await cached.resolveWorkspaceSymbol(
        first,
        _token(),
      );
      expect(provider.resolveCalls, 1);
      expect(resolved!.name, 'conditional!');
      expect(resolved.cacheId, <int>[1, 0]);
    });

    test('WorkspaceSymbolService wraps a capability-aware resolver once and '
        'follows its state across queries', () async {
      final _ConditionalResolvingProvider raw = _ConditionalResolvingProvider(
        <WorkspaceSymbol>[symbol('conditional')],
      );
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: raw,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);

      final WorkspaceSymbolItem first = (await service.provideWorkspaceSymbols(
        controller: controller,
        query: 'q',
      )).single;
      expect(first.provider, isA<WorkspaceSymbolResolvingCachedProvider>());
      expect(first.canResolve, isFalse);
      expect(
        await (first.provider as WorkspaceSymbolResolveProvider)
            .resolveWorkspaceSymbol(first.symbol, _token()),
        same(first.symbol),
      );
      expect(raw.resolveCalls, 0);

      raw.enabled = true;
      final WorkspaceSymbolItem second = (await service.provideWorkspaceSymbols(
        controller: controller,
        query: 'q',
      )).single;
      expect(identical(second.provider, first.provider), isTrue);
      expect(second.canResolve, isTrue);
      expect(second.symbol.cacheId, <int>[2, 0]);
      final WorkspaceSymbol? resolved =
          await (second.provider as WorkspaceSymbolResolveProvider)
              .resolveWorkspaceSymbol(second.symbol, _token());
      expect(raw.resolveCalls, 1);
      expect(resolved!.name, 'conditional!');
      expect(resolved.cacheId, <int>[2, 0]);
      // The previous session was released by the second query.
      expect(
        await (second.provider as WorkspaceSymbolResolveProvider)
            .resolveWorkspaceSymbol(first.symbol, _token()),
        isNull,
      );
      expect(raw.resolveCalls, 1);
    });
  });
}
