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
//  * Upstream's provider registry is global; this port keeps the existing
//    language-scoped `LanguageFeatureRegistry<WorkspaceSymbolProvider>`.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/range.dart';
import 'document_symbol.dart' show symbolKindNumber;
import 'language_features.dart';
import 'navigation.dart' show MonacoLocation;

class WorkspaceSymbol {
  const WorkspaceSymbol({
    required this.name,
    required this.location,
    this.kind,
    this.containerName,
  });

  final String name;
  final String? kind;
  final String? containerName;
  final MonacoLocation location;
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

/// Upstream `WorkspaceSymbolItem`: one symbol plus the provider that produced
/// it.
class WorkspaceSymbolItem {
  const WorkspaceSymbolItem({required this.symbol, required this.provider});

  final WorkspaceSymbol symbol;
  final WorkspaceSymbolProvider provider;

  /// Whether the provider can resolve this symbol's details
  /// (upstream `provider.resolveWorkspaceSymbol`).
  bool get canResolve => provider is WorkspaceSymbolResolveProvider;
}

/// Upstream `getWorkspaceSymbols.compareItems`: the de-duplication order.
///
/// `compare(symbol.name)`, then the numeric kind, then the uri, then the range
/// (treating intersecting ranges as equal), then the provider's resolve
/// capability, then the container name.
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
  if (result == 0) {
    final Range aRange = a.symbol.location.range;
    final Range bRange = b.symbol.location.range;
    if (!Range.areIntersecting(aRange, bRange)) {
      result = Range.compareRangesUsingStarts(aRange, bRange);
    }
  }
  if (result == 0) {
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

  /// Upstream `getWorkspaceSymbols(query, token)` returning the items (symbol +
  /// provider) before the port projects them to [WorkspaceSymbol].
  Future<List<WorkspaceSymbolItem>> provideWorkspaceSymbols({
    required MonacoEditorController controller,
    required String query,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<WorkspaceSymbolProvider> providers = registry.providersFor(
      controller.languageId,
    );
    final List<List<WorkspaceSymbol>?> results = await Future.wait(
      <Future<List<WorkspaceSymbol>?>>[
        for (final WorkspaceSymbolProvider provider in providers)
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
