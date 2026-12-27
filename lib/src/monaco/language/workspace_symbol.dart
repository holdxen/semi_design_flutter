// Workspace-symbol providers and their feature service.
//
// Port of VS Code `src/vs/workbench/contrib/search/common/search.ts`
// (commit bfbf12b35b9): `IWorkspaceSymbolProvider`, `IWorkspaceSymbol`,
// `getWorkspaceSymbols` and `WorkspaceSymbolItem`.
//
// The merge is upstream's `getWorkspaceSymbols`:
//  * every provider is asked in parallel; a provider that throws or returns
//    nothing is skipped (`onUnexpectedExternalError`) and a cancelled request
//    yields no results;
//  * the collected items are de-duplicated with `compareItems` and
//    `groupBy(all, compareItems)`, keeping the first item of every group;
//  * the result order is the comparator order (name, kind, uri, range,
//    resolve-capability, container name).
//
// Dart differences (documented per member):
//  * URIs stay plain strings and symbol kinds stay lower-case LSP names in the
//    port's `WorkspaceSymbol`; the upstream numeric `SymbolKind` comparison
//    goes through [symbolKindNumber]. A `null`/unknown kind sorts before
//    `SymbolKind.File` (upstream never has an unknown kind).
//  * `ProviderResult` maps to `Future<T?>`; a provider exception is isolated.
//  * Upstream's `WorkspaceSymbolProviderRegistry` is a plain global list
//    without selectors (`search.ts:60-83`); the port keeps its existing
//    language-scoped `LanguageFeatureRegistry<WorkspaceSymbolProvider>`, and
//    `WorkspaceSymbolService.provideAllWorkspaceSymbols` reproduces the
//    upstream query over every registered provider (the language-scoped
//    `provideWorkspaceSymbols` stays as a port-only view).
//
// The extension-host cache layer is ported from VS Code (same commit):
//  * `src/vs/workbench/api/common/extHostLanguageFeatures.ts:824-880`
//    (`NavigateTypeAdapter`): `provideWorkspaceSymbols` caches a non-empty
//    provider result under a new session id and tags each item with
//    `cacheId = [sessionId, itemIndex]`; `resolveWorkspaceSymbol` looks the
//    original symbol up in that cache before calling the provider;
//    `releaseWorkspaceSymbols` drops the session. Results that arrive after
//    cancellation are never cached, and nameless symbols are skipped.
//  * `src/vs/workbench/api/common/cache.ts` (`Cache<T>`): the session-id pool
//    starts at 1 and `delete` releases an entry.
//  * `src/vs/workbench/api/browser/mainThreadLanguageFeatures.ts:499-519`
//    (`$registerNavigateTypeSupport`): the main-thread provider keeps only
//    the latest `lastResultId` and releases it when the next call returns —
//    at most one live cache session per provider. At `bfbf12b35b9` there is
//    no max-results cap anywhere in the workspace-symbol path (neither in
//    `getWorkspaceSymbols` nor in `SymbolsQuickAccessProvider`), so the
//    "limit" modelled here is that single live session.
//  * Host wiring in this port: there is no separate main-thread registration
//    step, so [WorkspaceSymbolService] lazily wraps every provider registered
//    in [WorkspaceSymbolService.registry] in a
//    [WorkspaceSymbolCachedProvider] (or
//    [WorkspaceSymbolResolvingCachedProvider] when the provider implements
//    [WorkspaceSymbolResolveProvider]) — the functional equivalent of
//    `$registerNavigateTypeSupport`. The wrapper preserves the resolve
//    capability, so [WorkspaceSymbolItem.canResolve] and the cached resolve
//    path work through [WorkspaceSymbolItem.provider]; a provider a host has
//    already wrapped is not wrapped twice. Static providers therefore also
//    receive the single-result cache in the port (documented difference).
//
// Dart differences of the cache layer:
//  * `WorkspaceSymbol.cacheId` is the analog of the `cacheId` that upstream
//    keeps on `IWorkspaceSymbolDto` when the main thread revives it; it is
//    transport state and is ignored by [compareWorkspaceSymbolItems]. The same
//    goes for the LSP transport fields [WorkspaceSymbol.data] (opaque
//    `WorkspaceSymbol.data` echoed back on `workspaceSymbol/resolve`),
//    [WorkspaceSymbol.hasRange] (upstream `ProtocolWorkspaceSymbol.hasRange`)
//    and the symbol tags ([WorkspaceSymbol.tags], using the same lower-case
//    names as [DocumentSymbol.tags]).
//  * Upstream races the provider promise against the token and rejects with
//    a cancellation error; the port's token has no cancellation event, so the
//    post-await `isCancelled` check yields the same `{ symbols: [] }` shape.
//  * The canResolve distinction (`WorkspaceSymbolItem.canResolve`) is modelled
//    with two wrapper classes instead of an optional `resolveWorkspaceSymbol`
//    property.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/range.dart';
import 'document_symbol.dart'
    show documentSymbolTagDeprecated, symbolKindNumber;
import 'language_features.dart';
import 'navigation.dart' show MonacoLocation;

class WorkspaceSymbol {
  const WorkspaceSymbol({
    required this.name,
    required this.location,
    this.kind,
    this.containerName,
    this.cacheId,
    this.tags = const <String>{},
    this.data,
    this.hasRange = true,
  });

  final String name;
  final String? kind;
  final String? containerName;
  final MonacoLocation location;

  /// `[sessionId, itemIndex]` attached to a symbol returned by
  /// [WorkspaceSymbolAdapter] (upstream `CachedSessionItem.cacheId`); null for
  /// provider results that were not cached. Transport state only.
  final List<int>? cacheId;

  /// Symbol tags (`SymbolTag`); [documentSymbolTagDeprecated] marks a
  /// deprecated symbol. The language layer uses lower-case names, mirroring
  /// [DocumentSymbol.tags] and the lower-case `kind` convention.
  final Set<String> tags;

  /// Whether the symbol carries the upstream `SymbolTag.Deprecated`.
  bool get isDeprecated => tags.contains(documentSymbolTagDeprecated);

  /// Opaque LSP `WorkspaceSymbol.data`, preserved between `workspace/symbol`
  /// and `workspaceSymbol/resolve` (upstream vscode-languageclient's
  /// `ProtocolWorkspaceSymbol.data`). Transport state only: ignored by
  /// [compareWorkspaceSymbolItems].
  final Object? data;

  /// Whether [location] carries a real range (upstream
  /// `ProtocolWorkspaceSymbol.hasRange`). LSP 3.17 allows a uri-only
  /// `WorkspaceSymbolLocation`; [MonacoLocation] requires a range, so the LSP
  /// converter synthesises `Range(1, 1, 1, 1)` and sets this flag to `false`.
  /// `workspaceSymbol/resolve` then re-encodes the location as `{uri}` only.
  /// Host-constructed symbols carry a real range and leave this `true`.
  final bool hasRange;
}

abstract interface class WorkspaceSymbolProvider {
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  );
}

/// Optional capability mirroring upstream `resolveWorkspaceSymbol?`.
abstract interface class WorkspaceSymbolResolveProvider {
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  );
}

/// Optional runtime capability probe for a [WorkspaceSymbolResolveProvider]
/// whose resolve support depends on server state.
///
/// Upstream LSP clients only define `WorkspaceSymbolProvider.resolveWorkspaceSymbol`
/// when `workspaceSymbolProvider.resolveProvider === true`
/// (vscode-languageclient `workspaceSymbol.ts`), and the port's LSP bridge
/// re-reads server capabilities on every call. A provider implementing this
/// interface advertises that it *can* resolve while
/// [supportsWorkspaceSymbolResolve] reports whether it does right now.
abstract interface class WorkspaceSymbolResolveCapability {
  bool get supportsWorkspaceSymbolResolve;
}

/// Whether [provider] supports resolve at this moment:
/// [WorkspaceSymbolResolveProvider] plus, when it exposes
/// [WorkspaceSymbolResolveCapability], an enabled runtime capability.
bool workspaceSymbolProviderCanResolve(WorkspaceSymbolProvider provider) {
  if (provider is! WorkspaceSymbolResolveProvider) return false;
  if (provider is WorkspaceSymbolResolveCapability) {
    return (provider as WorkspaceSymbolResolveCapability)
        .supportsWorkspaceSymbolResolve;
  }
  return true;
}

/// Upstream `WorkspaceSymbolItem`: one symbol plus the provider that produced
/// it.
class WorkspaceSymbolItem {
  const WorkspaceSymbolItem({required this.symbol, required this.provider});

  final WorkspaceSymbol symbol;
  final WorkspaceSymbolProvider provider;

  /// Whether the provider can resolve this symbol's details
  /// (upstream `provider.resolveWorkspaceSymbol`).
  bool get canResolve => workspaceSymbolProviderCanResolve(provider);
}

/// Upstream `Cache<T>` (`workbench/api/common/cache.ts`).
///
/// One adapter owns one cache, so upstream's composite `Cache.get(pid, id)`
/// key becomes [get]'s explicit session id and item index.
class WorkspaceSymbolCache {
  final Map<int, List<WorkspaceSymbol>> _sessions =
      <int, List<WorkspaceSymbol>>{};
  int _idPool = 1;

  /// Upstream `Cache.add(item)`: stores [symbols] under a fresh session id
  /// (the pool starts at 1 and ids are not reused after [delete]).
  int add(List<WorkspaceSymbol> symbols) {
    final int id = _idPool++;
    _sessions[id] = symbols;
    return id;
  }

  /// Upstream `Cache.get(sessionId, itemId)`.
  WorkspaceSymbol? get(int sessionId, int itemId) {
    final List<WorkspaceSymbol>? symbols = _sessions[sessionId];
    if (symbols == null || itemId < 0 || itemId >= symbols.length) {
      return null;
    }
    return symbols[itemId];
  }

  /// Upstream `Cache.delete(id)`.
  void delete(int sessionId) {
    _sessions.remove(sessionId);
  }

  /// Number of live sessions (the upstream class has no accessor; exposed for
  /// host diagnostics and tests).
  int get sessionCount => _sessions.length;
}

/// Upstream `IWorkspaceSymbolsDto` (`CachedSession<{ symbols: ... }>`).
///
/// [cacheId] is null when the provider produced no cacheable result (null or
/// empty result, cancelled request). Every symbol in [symbols] carries its
/// `[sessionId, itemIndex]` tag in [WorkspaceSymbol.cacheId].
class WorkspaceSymbolsDto {
  const WorkspaceSymbolsDto({
    this.cacheId,
    this.symbols = const <WorkspaceSymbol>[],
  });

  final int? cacheId;
  final List<WorkspaceSymbol> symbols;
}

/// Port of the extension-host `NavigateTypeAdapter`
/// (`extHostLanguageFeatures.ts:824-880`).
///
/// Wraps one [WorkspaceSymbolProvider] with its [WorkspaceSymbolCache].
/// [provideWorkspaceSymbols] returns the DTO the main thread revives;
/// [resolveWorkspaceSymbol] forwards a cached symbol to
/// [WorkspaceSymbolResolveProvider.resolveWorkspaceSymbol] and merges the
/// resolved fields over the cached symbol; [releaseWorkspaceSymbols] drops a
/// session when the main-thread wrapper replaces it.
class WorkspaceSymbolAdapter {
  WorkspaceSymbolAdapter(
    this.provider, {
    WorkspaceSymbolCache? cache,
    this.warnings,
  }) : _cache = cache ?? WorkspaceSymbolCache();

  final WorkspaceSymbolProvider provider;
  final WorkspaceSymbolCache _cache;

  /// Sink for `INVALID SymbolInformation` warnings (upstream
  /// `ILogService.warn`); null discards them.
  final List<String>? warnings;

  WorkspaceSymbolCache get cache => _cache;

  /// Upstream `NavigateTypeAdapter.provideWorkspaceSymbols`.
  ///
  /// Provider failures propagate (upstream `_withAdapter` logs and rethrows,
  /// so `getWorkspaceSymbols` can isolate the failing provider). A null,
  /// empty, or cancelled result returns an empty DTO without a cache entry.
  Future<WorkspaceSymbolsDto> provideWorkspaceSymbols(
    String search,
    CancellationToken token,
  ) async {
    final List<WorkspaceSymbol>? value = await provider.provideWorkspaceSymbols(
      search,
      token,
    );
    // Canceled requests cannot release their cache entries, so discard late
    // provider results before caching them (upstream 836-839).
    if (value == null || value.isEmpty || token.isCancelled) {
      return const WorkspaceSymbolsDto();
    }
    final int sessionId = _cache.add(value);
    final List<WorkspaceSymbol> symbols = <WorkspaceSymbol>[];
    for (int i = 0; i < value.length; i++) {
      final WorkspaceSymbol item = value[i];
      if (item.name.isEmpty) {
        warnings?.add('INVALID SymbolInformation: $item');
        continue;
      }
      symbols.add(
        WorkspaceSymbol(
          name: item.name,
          kind: item.kind,
          containerName: item.containerName,
          location: item.location,
          cacheId: <int>[sessionId, i],
          tags: item.tags,
          data: item.data,
          hasRange: item.hasRange,
        ),
      );
    }
    return WorkspaceSymbolsDto(cacheId: sessionId, symbols: symbols);
  }

  /// Upstream `NavigateTypeAdapter.resolveWorkspaceSymbol`.
  ///
  /// Returns [symbol] unchanged when the provider has no resolve capability
  /// (including a [WorkspaceSymbolResolveCapability] that is currently
  /// disabled) or when the symbol carries no cache id. The provider is always
  /// called with the cached original symbol (so its `data`/`tags`/`hasRange`
  /// are the server's, not a caller copy's). A cache miss returns null
  /// (upstream `undefined`). A null resolve result also returns null, so
  /// callers fall back to the unresolved symbol (upstream
  /// `symbolsQuickAccess.ts:256` `resolveWorkspaceSymbol(...) || symbol`).
  /// On success the resolved symbol's fields overwrite the cached symbol's
  /// fields (upstream `mixin(destination, source, true)`) and the original
  /// cache id is kept; `data` is only overwritten by a non-null resolved
  /// value, mirroring upstream `WorkspaceSymbol.from` not carrying `data`.
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    if (!workspaceSymbolProviderCanResolve(provider)) return symbol;
    final WorkspaceSymbolResolveProvider resolver =
        provider as WorkspaceSymbolResolveProvider;
    final List<int>? cacheId = symbol.cacheId;
    if (cacheId == null) return symbol;
    final WorkspaceSymbol? item = cacheId.length == 2
        ? _cache.get(cacheId[0], cacheId[1])
        : null;
    if (item == null) return null;
    final WorkspaceSymbol? value = await resolver.resolveWorkspaceSymbol(
      item,
      token,
    );
    if (value == null) return null;
    return WorkspaceSymbol(
      name: value.name,
      kind: value.kind,
      containerName: value.containerName,
      location: value.location,
      cacheId: cacheId,
      tags: value.tags,
      // Upstream `WorkspaceSymbol.from` has no `data` key, so a resolved
      // result never clears the cached symbol's opaque data.
      data: value.data ?? item.data,
      hasRange: value.hasRange,
    );
  }

  /// Upstream `NavigateTypeAdapter.releaseWorkspaceSymbols(id)`.
  void releaseWorkspaceSymbols(int id) {
    _cache.delete(id);
  }
}

/// Port of the main-thread `$registerNavigateTypeSupport` provider wrapper
/// (`mainThreadLanguageFeatures.ts:499-519`).
///
/// Upstream keeps the id of the latest provider result in `lastResultId` and
/// releases that cache entry when the next call returns, so at most one
/// cached session is alive per provider. This wrapper is the provider a host
/// registers in [WorkspaceSymbolService.registry] in place of the raw
/// extension provider; static (non-extension-host) providers are registered
/// directly, like upstream.
class WorkspaceSymbolCachedProvider implements WorkspaceSymbolProvider {
  WorkspaceSymbolCachedProvider(this.provider, {WorkspaceSymbolCache? cache})
    : adapter = WorkspaceSymbolAdapter(provider, cache: cache);

  final WorkspaceSymbolProvider provider;
  final WorkspaceSymbolAdapter adapter;
  int? _lastResultId;

  /// Upstream `lastResultId`: the session id of the latest non-empty result.
  int? get lastResultId => _lastResultId;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    final WorkspaceSymbolsDto result = await adapter.provideWorkspaceSymbols(
      query,
      token,
    );
    final int? previous = _lastResultId;
    if (previous != null) adapter.releaseWorkspaceSymbols(previous);
    _lastResultId = result.cacheId;
    return result.symbols;
  }
}

/// The resolve-capable variant of [WorkspaceSymbolCachedProvider].
///
/// Upstream only defines the main-thread provider's `resolveWorkspaceSymbol`
/// when the extension host registered a resolve-capable provider
/// (`$registerNavigateTypeSupport(handle, supportsResolve)`), which is also
/// what [WorkspaceSymbolItem.canResolve] reads.
class WorkspaceSymbolResolvingCachedProvider
    extends WorkspaceSymbolCachedProvider
    implements
        WorkspaceSymbolResolveProvider,
        WorkspaceSymbolResolveCapability {
  WorkspaceSymbolResolvingCachedProvider(super.provider, {super.cache});

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) => adapter.resolveWorkspaceSymbol(symbol, token);

  @override
  bool get supportsWorkspaceSymbolResolve =>
      workspaceSymbolProviderCanResolve(provider);
}

/// Upstream `getWorkspaceSymbols.compareItems`: the de-duplication order.
///
/// `compare(symbol.name)`, then the numeric kind, then the uri, then the range
/// (treating intersecting ranges as equal), then the provider's resolve
/// capability, then the container name.
///
/// The resolve tie-break is upstream's `else if`: it only applies when at
/// least one of the two locations has no range (`a.symbol.location.range`
/// truthiness in `search.ts:121-129`). When both range-carrying locations
/// intersect, the comparison stays equal and falls through to the container
/// name; it does not compare the provider resolve capability. The port's
/// [MonacoLocation.range] is non-nullable, so "has a range" is
/// [WorkspaceSymbol.hasRange] (an LSP 3.17 uri-only location sets it false and
/// stores a synthetic `Range(1, 1, 1, 1)`).
int compareWorkspaceSymbolItems(WorkspaceSymbolItem a, WorkspaceSymbolItem b) {
  int result = a.symbol.name.compareTo(b.symbol.name);
  if (result == 0) {
    result = _kindNumber(a.symbol.kind) - _kindNumber(b.symbol.kind);
  }
  if (result == 0) {
    result = (a.symbol.location.uri ?? '').compareTo(
      b.symbol.location.uri ?? '',
    );
  }
  if (result == 0 && a.symbol.hasRange && b.symbol.hasRange) {
    // Intersecting ranges compare equal and skip the resolve tie-break.
    final Range aRange = a.symbol.location.range;
    final Range bRange = b.symbol.location.range;
    if (!Range.areIntersecting(aRange, bRange)) {
      result = Range.compareRangesUsingStarts(aRange, bRange);
    }
  } else if (result == 0) {
    // Upstream's `else if (a.provider.resolveWorkspaceSymbol && !b....)`:
    // reached only when a location range is missing.
    if (a.canResolve && !b.canResolve) {
      result = -1;
    } else if (!a.canResolve && b.canResolve) {
      result = 1;
    }
  }
  if (result == 0) {
    result = (a.symbol.containerName ?? '').compareTo(
      b.symbol.containerName ?? '',
    );
  }
  return result;
}

int _kindNumber(String? kind) => symbolKindNumber(kind) ?? -1;

/// Upstream `groupBy(data, compare)` followed by `group[0]`: sorts (stably) and
/// keeps the first item of every equal-comparing group.
List<WorkspaceSymbolItem> groupAndDedupeWorkspaceSymbols(
  List<WorkspaceSymbolItem> items,
) {
  if (items.isEmpty) return const <WorkspaceSymbolItem>[];
  final List<int> order = List<int>.generate(items.length, (int i) => i)
    ..sort((int a, int b) {
      final int result = compareWorkspaceSymbolItems(items[a], items[b]);
      return result != 0 ? result : a.compareTo(b);
    });
  final List<WorkspaceSymbolItem> sorted = <WorkspaceSymbolItem>[
    for (final int index in order) items[index],
  ];
  final List<WorkspaceSymbolItem> result = <WorkspaceSymbolItem>[];
  for (final WorkspaceSymbolItem item in sorted) {
    if (result.isEmpty || compareWorkspaceSymbolItems(result.last, item) != 0) {
      result.add(item);
    }
  }
  return result;
}

class WorkspaceSymbolService {
  WorkspaceSymbolService([
    LanguageFeatureRegistry<WorkspaceSymbolProvider>? registry,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<WorkspaceSymbolProvider>();

  final LanguageFeatureRegistry<WorkspaceSymbolProvider> registry;

  /// Port equivalent of the main-thread provider registration: one
  /// [WorkspaceSymbolCachedProvider] per registered provider, created on first
  /// query and reused so repeated queries share its single `lastResultId`
  /// cache session.
  final Map<WorkspaceSymbolProvider, WorkspaceSymbolCachedProvider>
  _cachedProviders =
      Map<WorkspaceSymbolProvider, WorkspaceSymbolCachedProvider>.identity();

  WorkspaceSymbolCachedProvider _cachedProvider(
    WorkspaceSymbolProvider provider,
  ) {
    if (provider is WorkspaceSymbolCachedProvider) return provider;
    return _cachedProviders.putIfAbsent(provider, () {
      return provider is WorkspaceSymbolResolveProvider
          ? WorkspaceSymbolResolvingCachedProvider(provider)
          : WorkspaceSymbolCachedProvider(provider);
    });
  }

  /// Upstream `getWorkspaceSymbols(query, token)` (`search.ts:89-137`) over
  /// **every** registered provider: `WorkspaceSymbolProviderRegistry.all()`
  /// has no selectors, so a workspace symbol query is global — the `#` quick
  /// access picker in an editor of one language asks the providers registered
  /// for every language. Returns the items (symbol + provider) before the port
  /// projects them to [WorkspaceSymbol], grouped and de-duplicated across
  /// providers, through the same cached-provider wrappers as
  /// [provideWorkspaceSymbols].
  Future<List<WorkspaceSymbolItem>> provideAllWorkspaceSymbols({
    required String query,
    CancellationToken? token,
  }) => _query(registry.all, query, token);

  /// The port's language-scoped view: only the providers registered for
  /// [controller]'s language are asked (upstream has no such scoping; see
  /// [provideAllWorkspaceSymbols]). Kept for callers that want it.
  Future<List<WorkspaceSymbolItem>> provideWorkspaceSymbols({
    required MonacoEditorController controller,
    required String query,
    CancellationToken? token,
  }) => _query(registry.providersFor(controller.languageId), query, token);

  Future<List<WorkspaceSymbolItem>> _query(
    List<WorkspaceSymbolProvider> registered,
    String query,
    CancellationToken? token,
  ) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<WorkspaceSymbolCachedProvider> providers =
        <WorkspaceSymbolCachedProvider>[
          for (final WorkspaceSymbolProvider provider in registered)
            _cachedProvider(provider),
        ];
    final List<List<WorkspaceSymbol>?> results = await Future.wait(
      <Future<List<WorkspaceSymbol>?>>[
        for (final WorkspaceSymbolCachedProvider provider in providers)
          _provideOrNull(provider, query, effectiveToken),
      ],
    );
    // Upstream returns [] once the token is cancelled, whatever arrived.
    if (effectiveToken.isCancelled) return const <WorkspaceSymbolItem>[];
    final List<WorkspaceSymbolItem> items = <WorkspaceSymbolItem>[];
    for (int i = 0; i < providers.length; i++) {
      final List<WorkspaceSymbol>? symbols = results[i];
      if (symbols == null) continue;
      for (final WorkspaceSymbol symbol in symbols) {
        items.add(WorkspaceSymbolItem(symbol: symbol, provider: providers[i]));
      }
    }
    return groupAndDedupeWorkspaceSymbols(items);
  }

  Future<List<WorkspaceSymbol>?> _provideOrNull(
    WorkspaceSymbolProvider provider,
    String query,
    CancellationToken token,
  ) async {
    try {
      return await provider.provideWorkspaceSymbols(query, token);
    } catch (_) {
      // Upstream reports through onUnexpectedExternalError and drops the
      // provider's results; the rest of the list is unaffected.
      return null;
    }
  }

  /// The port's existing entry point: [provideWorkspaceSymbols] projected to
  /// the symbols only. Callers that need the producing provider (for
  /// `resolveWorkspaceSymbol`) call [provideWorkspaceSymbols] instead.
  Future<List<WorkspaceSymbol>> provideSymbols({
    required MonacoEditorController controller,
    required String query,
    CancellationToken? token,
  }) async {
    final List<WorkspaceSymbolItem> items = await provideWorkspaceSymbols(
      controller: controller,
      query: query,
      token: token,
    );
    return <WorkspaceSymbol>[
      for (final WorkspaceSymbolItem item in items) item.symbol,
    ];
  }
}
