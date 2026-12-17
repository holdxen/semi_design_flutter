// Document-symbol providers and the service that merges them.
//
// Upstream contract (`contrib/documentSymbols` + `common/languages.ts`):
//  * a provider returns a tree of `DocumentSymbol` (range, selectionRange,
//    kind, tags, optional detail/containerName and children); the outline keeps
//    the tree and only sorts top-level symbols by range start;
//  * providers are consulted in priority order, failures are isolated, and
//    results that arrive after cancellation are dropped;
//  * legacy flat `SymbolInformation` results (location + containerName) are
//    normalised into the same tree.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

/// Symbol tags (upstream `SymbolTag`). The repo represents symbol kinds as
/// lower-case LSP names (`function`, `class`, ...); tags follow the same
/// convention (`deprecated`).
const String documentSymbolTagDeprecated = 'deprecated';

class DocumentSymbol {
  const DocumentSymbol({
    required this.name,
    required this.range,
    required this.selectionRange,
    this.detail,
    this.kind,
    this.containerName,
    this.tags = const <String>{},
    this.children = const <DocumentSymbol>[],
  });

  final String name;
  final String? detail;
  final String? kind;

  /// Full range of the symbol (including its body).
  final Range range;

  /// Range used when the symbol is selected/revealed.
  final Range selectionRange;

  /// Name of the containing symbol (upstream optional `containerName`).
  final String? containerName;

  /// Symbol tags; [documentSymbolTagDeprecated] marks a deprecated symbol.
  final Set<String> tags;

  final List<DocumentSymbol> children;

  /// Whether the symbol carries the upstream `SymbolTag.Deprecated`.
  bool get isDeprecated => tags.contains(documentSymbolTagDeprecated);

  @override
  String toString() =>
      'DocumentSymbol($name${kind == null ? '' : ', $kind'}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, '
      '${children.length} children)';
}

/// Legacy flat symbol (upstream `SymbolInformation` / LSP `SymbolInformation`):
/// a name, kind, tags and a single location range plus an optional container
/// name. [DocumentSymbolService] normalises these into a [DocumentSymbol] tree.
class SymbolInformation {
  const SymbolInformation({
    required this.name,
    required this.range,
    this.kind,
    this.containerName,
    this.tags = const <String>{},
  });

  final String name;
  final String? kind;

  /// Location range (`location.range` in LSP).
  final Range range;

  /// Name of the containing symbol, if any.
  final String? containerName;

  final Set<String> tags;

  bool get isDeprecated => tags.contains(documentSymbolTagDeprecated);

  @override
  String toString() =>
      'SymbolInformation($name${kind == null ? '' : ', $kind'}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}'
      '${containerName == null ? '' : ', in $containerName'})';
}

abstract interface class DocumentSymbolProvider {
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  );
}

/// Legacy provider shape that returns flat [SymbolInformation] entries.
abstract interface class SymbolInformationProvider {
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  );
}

class DocumentSymbolService {
  DocumentSymbolService([
    LanguageFeatureRegistry<DocumentSymbolProvider>? registry,
    LanguageFeatureRegistry<SymbolInformationProvider>?
    symbolInformationRegistry,
  ]) : registry = registry ?? LanguageFeatureRegistry<DocumentSymbolProvider>(),
       symbolInformationRegistry =
           symbolInformationRegistry ??
           LanguageFeatureRegistry<SymbolInformationProvider>();

  final LanguageFeatureRegistry<DocumentSymbolProvider> registry;

  /// Registry for legacy [SymbolInformation] providers. Their results are
  /// merged with the hierarchical providers and normalised into a tree.
  final LanguageFeatureRegistry<SymbolInformationProvider>
  symbolInformationRegistry;

  /// Merges all matching providers (hierarchical first, then legacy
  /// [SymbolInformation] providers), skipping providers that throw or return
  /// `null`/empty lists and dropping results that arrive after cancellation.
  ///
  /// Top-level symbols are ordered by range start like upstream
  /// `OutlineModel.getTopLevelSymbols`; each provider keeps its own child
  /// order. A `SymbolInformation` list is nested by `containerName`.
  Future<List<DocumentSymbol>> provideSymbols({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentSymbol> result = <DocumentSymbol>[];
    for (final DocumentSymbolProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<DocumentSymbol>? symbols =
            await provider.provideDocumentSymbols(
          controller.model,
          effectiveToken,
        );
        if (symbols != null && !effectiveToken.isCancelled) {
          result.addAll(symbols);
        }
      } catch (_) {
        continue;
      }
    }
    for (final SymbolInformationProvider provider
        in symbolInformationRegistry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<SymbolInformation>? symbols =
            await provider.provideSymbolInformation(
          controller.model,
          effectiveToken,
        );
        if (symbols != null &&
            symbols.isNotEmpty &&
            !effectiveToken.isCancelled) {
          result.addAll(_treeFromSymbolInformation(symbols));
        }
      } catch (_) {
        continue;
      }
    }
    _stableSortTopLevelByRange(result);
    return result;
  }

  /// Converts a flat `SymbolInformation` list into a [DocumentSymbol] tree.
  ///
  /// A symbol becomes a child of the symbol named by its `containerName`.
  /// `containerName` may be a full path (`A/B`) or just the immediate parent's
  /// name; unmatched containers leave the symbol at the root. Ranges become
  /// both `range` and `selectionRange` because legacy entries carry one
  /// location. Children are stored in input order.
  static List<DocumentSymbol> _treeFromSymbolInformation(
    List<SymbolInformation> infos,
  ) {
    final List<DocumentSymbol> symbols = <DocumentSymbol>[];
    final Map<SymbolInformation, DocumentSymbol> byInfo =
        <SymbolInformation, DocumentSymbol>{};
    final Map<DocumentSymbol, String?> containerOf =
        <DocumentSymbol, String?>{};
    final Map<String, List<DocumentSymbol>> byName =
        <String, List<DocumentSymbol>>{};
    for (final SymbolInformation info in infos) {
      final DocumentSymbol symbol = DocumentSymbol(
        name: info.name,
        kind: info.kind,
        containerName: info.containerName,
        tags: info.tags,
        range: info.range,
        selectionRange: info.range,
        children: <DocumentSymbol>[],
      );
      symbols.add(symbol);
      byInfo[info] = symbol;
      containerOf[symbol] = info.containerName;
      byName.putIfAbsent(info.name, () => <DocumentSymbol>[]).add(symbol);
    }

    final Map<DocumentSymbol, DocumentSymbol> parentOf =
        <DocumentSymbol, DocumentSymbol>{};
    final Map<String, DocumentSymbol> byPath = <String, DocumentSymbol>{};
    final Map<DocumentSymbol, String> pathOf = <DocumentSymbol, String>{};

    final Set<DocumentSymbol> resolving = <DocumentSymbol>{};
    String pathFor(DocumentSymbol symbol) {
      final String? known = pathOf[symbol];
      if (known != null) return known;
      if (!resolving.add(symbol)) return symbol.name;
      final DocumentSymbol? parent = parentOf[symbol];
      final String? container = parent != null
          ? pathFor(parent)
          : containerOf[symbol];
      final String path = (container != null && container.isNotEmpty)
          ? '$container/${symbol.name}'
          : symbol.name;
      resolving.remove(symbol);
      pathOf[symbol] = path;
      byPath[path] = symbol;
      return path;
    }

    final List<DocumentSymbol> roots = <DocumentSymbol>[];
    for (final SymbolInformation info in infos) {
      final DocumentSymbol symbol = byInfo[info]!;
      final String? container = info.containerName;
      DocumentSymbol? parent;
      if (container != null && container.isNotEmpty) {
        parent = byPath[container];
        if (parent == null && byName.containsKey(container)) {
          parent = byName[container]!.last;
        }
        if (parent == null) {
          final String lastSegment =
              container.split('/').where((String p) => p.isNotEmpty).last;
          parent = byName[lastSegment]?.last;
        }
      }
      if (parent != null && parent != symbol) {
        parentOf[symbol] = parent;
        parent.children.add(symbol);
      } else {
        roots.add(symbol);
      }
      pathFor(symbol);
    }
    return roots;
  }

  /// Upstream `getTopLevelSymbols` sorts roots by range start with
  /// `Range.compareRangesUsingStarts`; Dart's `List.sort` is not stable, so
  /// keep insertion order for equal starts explicitly.
  static void _stableSortTopLevelByRange(List<DocumentSymbol> symbols) {
    final List<int> order = List<int>.generate(symbols.length, (int i) => i)
      ..sort((int a, int b) {
        final DocumentSymbol first = symbols[a];
        final DocumentSymbol second = symbols[b];
        int compare = first.range.startLineNumber.compareTo(
          second.range.startLineNumber,
        );
        if (compare == 0) {
          compare = first.range.startColumn.compareTo(
            second.range.startColumn,
          );
        }
        if (compare == 0) {
          compare = first.range.endLineNumber.compareTo(
            second.range.endLineNumber,
          );
        }
        if (compare == 0) {
          compare = first.range.endColumn.compareTo(second.range.endColumn);
        }
        return compare != 0 ? compare : a.compareTo(b);
      });
    final List<DocumentSymbol> sorted = <DocumentSymbol>[
      for (final int index in order) symbols[index],
    ];
    symbols
      ..clear()
      ..addAll(sorted);
  }
}
