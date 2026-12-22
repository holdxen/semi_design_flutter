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

/// Normalises a Dart symbol kind (lower-case LSP name, or `enumMember` /
/// `enum-member` / `typeParameter`) to the lower-case key used by the quick
/// outline kind maps.
String _symbolKindKey(String? kind) {
  if (kind == null) return '';
  return kind.trim().replaceAll('-', '').replaceAll('_', '').toLowerCase();
}

/// Upstream `SymbolKinds.toIcon(kind)`: the codicon name for a document symbol
/// kind (`symbol-method`, `symbol-class`, ...), or null for an unknown kind
/// (callers fall back to `symbol-property`).
String? symbolKindIconName(String? kind) {
  switch (_symbolKindKey(kind)) {
    case 'file':
      return 'symbol-file';
    case 'module':
      return 'symbol-module';
    case 'namespace':
    case 'package':
      return 'symbol-namespace';
    case 'class':
      return 'symbol-class';
    case 'method':
      return 'symbol-method';
    case 'property':
      return 'symbol-property';
    case 'field':
      return 'symbol-field';
    case 'constructor':
      return 'symbol-constructor';
    case 'enum':
      return 'symbol-enum';
    case 'interface':
      return 'symbol-interface';
    case 'function':
      return 'symbol-function';
    case 'variable':
      return 'symbol-variable';
    case 'constant':
      return 'symbol-constant';
    case 'string':
      return 'symbol-string';
    case 'number':
      return 'symbol-number';
    case 'boolean':
      return 'symbol-boolean';
    case 'array':
      return 'symbol-array';
    case 'object':
      return 'symbol-object';
    case 'key':
      return 'symbol-key';
    case 'null':
      return 'symbol-null';
    case 'enummember':
      return 'symbol-enum-member';
    case 'struct':
      return 'symbol-struct';
    case 'event':
      return 'symbol-event';
    case 'operator':
      return 'symbol-operator';
    case 'typeparameter':
      return 'symbol-type-parameter';
    default:
      return null;
  }
}

/// Upstream `SymbolKind` numeric value (`common/languages.ts`):
/// `File = 0`, `Module = 1`, … `TypeParameter = 25`. Returns `null` for an
/// unknown or absent kind.
///
/// The port keeps kinds as lower-case LSP names; this mapping is what
/// consumers that compare or group by upstream's numeric kind need (for
/// example the workspace-symbol de-duplication order).
int? symbolKindNumber(String? kind) {
  switch (_symbolKindKey(kind)) {
    case 'file':
      return 0;
    case 'module':
      return 1;
    case 'namespace':
      return 2;
    case 'package':
      return 3;
    case 'class':
      return 4;
    case 'method':
      return 5;
    case 'property':
      return 6;
    case 'field':
      return 7;
    case 'constructor':
      return 8;
    case 'enum':
      return 9;
    case 'interface':
      return 10;
    case 'function':
      return 11;
    case 'variable':
      return 12;
    case 'constant':
      return 13;
    case 'string':
      return 14;
    case 'number':
      return 15;
    case 'boolean':
      return 16;
    case 'array':
      return 17;
    case 'object':
      return 18;
    case 'key':
      return 19;
    case 'null':
      return 20;
    case 'enummember':
      return 21;
    case 'struct':
      return 22;
    case 'event':
      return 23;
    case 'operator':
      return 24;
    case 'typeparameter':
      return 25;
    default:
      return null;
  }
}

/// Upstream `symbolKindNames[kind]` (singular, lower-case): used for the
/// accessible label `"name (kind)"`.
String symbolKindDisplayName(String? kind) {
  switch (_symbolKindKey(kind)) {
    case 'array':
      return 'array';
    case 'boolean':
      return 'boolean';
    case 'class':
      return 'class';
    case 'constant':
      return 'constant';
    case 'constructor':
      return 'constructor';
    case 'enum':
      return 'enumeration';
    case 'enummember':
      return 'enumeration member';
    case 'event':
      return 'event';
    case 'field':
      return 'field';
    case 'file':
      return 'file';
    case 'function':
      return 'function';
    case 'interface':
      return 'interface';
    case 'key':
      return 'key';
    case 'method':
      return 'method';
    case 'module':
      return 'module';
    case 'namespace':
      return 'namespace';
    case 'null':
      return 'null';
    case 'number':
      return 'number';
    case 'object':
      return 'object';
    case 'operator':
      return 'operator';
    case 'package':
      return 'package';
    case 'property':
      return 'property';
    case 'string':
      return 'string';
    case 'struct':
      return 'struct';
    case 'typeparameter':
      return 'type parameter';
    case 'variable':
      return 'variable';
    default:
      return 'property';
  }
}

/// Upstream `NLS_SYMBOL_KIND_CACHE[kind]` group title without the count
/// placeholder (`properties`, `functions`, ...). This is also the sort key of
/// `compareByKindAndScore` (`kindA.localeCompare(kindB)` compares these
/// localized labels, not the raw enum names).
String symbolKindGroupLabel(String? kind) {
  switch (_symbolKindKey(kind)) {
    case 'array':
      return 'arrays';
    case 'boolean':
      return 'booleans';
    case 'class':
      return 'classes';
    case 'constant':
      return 'constants';
    case 'constructor':
      return 'constructors';
    case 'enum':
      return 'enumerations';
    case 'enummember':
      return 'enumeration members';
    case 'event':
      return 'events';
    case 'field':
      return 'fields';
    case 'file':
      return 'files';
    case 'function':
      return 'functions';
    case 'interface':
      return 'interfaces';
    case 'key':
      return 'keys';
    case 'method':
      return 'methods';
    case 'module':
      return 'modules';
    case 'namespace':
      return 'namespaces';
    case 'null':
      return 'nulls';
    case 'number':
      return 'numbers';
    case 'object':
      return 'objects';
    case 'operator':
      return 'operators';
    case 'package':
      return 'packages';
    case 'property':
      return 'properties';
    case 'string':
      return 'strings';
    case 'struct':
      return 'structs';
    case 'typeparameter':
      return 'type parameters';
    case 'variable':
      return 'variables';
    default:
      return 'properties';
  }
}

/// Upstream `format(NLS_SYMBOL_KIND_CACHE[kind], count)` — e.g.
/// `methods (2)`; unknown kinds fall back to `properties (N)`.
String symbolKindGroupTitle(String? kind, int count) =>
    '${symbolKindGroupLabel(kind)} ($count)';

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

/// Reads upstream `DocumentSymbolProvider.displayName?: string`
/// (`editor/common/languages.ts:1766-1772`).
///
/// The port's [DocumentSymbolProvider] and [SymbolInformationProvider]
/// interfaces do not declare the optional property (adding a member to them
/// would break every implementer), so a provider exposes it structurally with
/// a `String? get displayName` getter (a non-nullable `String get displayName`
/// works too). Returns null when the provider exposes no label, letting
/// `OutlineModel.create`'s `provider.displayName ?? 'Unknown Outline
/// Provider'` fallback apply. An empty string is returned unchanged: upstream
/// only coalesces null/undefined, not falsy strings.
String? documentSymbolProviderDisplayName(Object provider) {
  Object? value;
  try {
    value = (provider as dynamic).displayName;
  } on NoSuchMethodError {
    return null;
  }
  return value is String ? value : null;
}

/// One provider in the merged outline provider list that corresponds to
/// upstream `documentSymbolProvider.ordered(model)`.
///
/// Upstream 1.148 has a single
/// `LanguageFeatureRegistry<DocumentSymbolProvider>`
/// (`editor/common/languages.ts:1766-1776`): flat `SymbolInformation[]`
/// results from extensions are normalised to `DocumentSymbol[]` by the
/// extension-host adapter before registration, so every provider is
/// hierarchical there. The port keeps legacy [SymbolInformationProvider]s in a
/// second registry; [DocumentSymbolService.orderedOutlineProviders] merges both
/// registries into one list using the same ordering semantics as upstream:
/// higher [priority] (selector score counterpart) first, equal priorities
/// later [registrationOrder] first (`languageFeatureRegistry.ts:206-227`; the
/// port has no `isBuiltin` selector flag, so upstream's builtin
/// de-prioritisation step has no counterpart).
class OutlineProviderEntry {
  const OutlineProviderEntry({
    required this.provider,
    required this.isLegacy,
    required this.index,
    required this.priority,
    required this.registrationOrder,
    this.displayName,
  });

  /// The [DocumentSymbolProvider] when [isLegacy] is false, or the
  /// [SymbolInformationProvider] when it is true.
  final Object provider;

  /// Whether [provider] is a legacy flat [SymbolInformationProvider].
  final bool isLegacy;

  /// Position in the merged ordered list (0-based). Upstream
  /// `OutlineModel.create` uses this index for `root/provider_<index>` and
  /// `OutlineGroup.order`.
  final int index;

  /// Registration priority (upstream selector score counterpart).
  final int priority;

  /// Shared registration sequence (`Entry._time`); higher means registered
  /// later.
  final int registrationOrder;

  /// Upstream `DocumentSymbolProvider.displayName`; null when the provider
  /// exposes no label (callers apply the `'Unknown Outline Provider'`
  /// fallback).
  final String? displayName;

  @override
  String toString() =>
      'OutlineProviderEntry(${isLegacy ? 'legacy' : 'hierarchical'} '
      '#$index, priority $priority, order $registrationOrder'
      '${displayName == null ? '' : ', $displayName'})';
}

typedef _OutlineProviderCandidate = ({
  Object provider,
  bool isLegacy,
  int priority,
  int registrationOrder,
  String? displayName,
});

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

  /// The single ordered outline provider list upstream's
  /// `OutlineModel.create` reads from `documentSymbolProvider.ordered(model)`.
  ///
  /// Both port registries are merged by priority descending and, for equal
  /// priorities, later registration first. The shared
  /// [LanguageFeatureRegistry] registration clock makes those times
  /// comparable across the two registries, so a legacy provider and a
  /// hierarchical provider can interleave exactly like providers in upstream's
  /// one registry. [OutlineProviderEntry.index] is assigned after sorting,
  /// matching upstream's provider index (used for `root/provider_<index>` and
  /// `OutlineGroup.order`); [OutlineProviderEntry.displayName] is read
  /// structurally from each provider (`documentSymbolProviderDisplayName`).
  List<OutlineProviderEntry> orderedOutlineProviders(String languageId) {
    final List<_OutlineProviderCandidate> merged = <_OutlineProviderCandidate>[
      for (final LanguageFeatureEntry<DocumentSymbolProvider> entry
          in registry.orderedEntriesFor(languageId))
        (
          provider: entry.provider,
          isLegacy: false,
          priority: entry.priority,
          registrationOrder: entry.registrationOrder,
          displayName: documentSymbolProviderDisplayName(entry.provider),
        ),
      for (final LanguageFeatureEntry<SymbolInformationProvider> entry
          in symbolInformationRegistry.orderedEntriesFor(languageId))
        (
          provider: entry.provider,
          isLegacy: true,
          priority: entry.priority,
          registrationOrder: entry.registrationOrder,
          displayName: documentSymbolProviderDisplayName(entry.provider),
        ),
    ];
    merged.sort((_OutlineProviderCandidate a, _OutlineProviderCandidate b) {
      final int byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return b.registrationOrder.compareTo(a.registrationOrder);
    });
    return <OutlineProviderEntry>[
      for (int i = 0; i < merged.length; i++)
        OutlineProviderEntry(
          provider: merged[i].provider,
          isLegacy: merged[i].isLegacy,
          index: i,
          priority: merged[i].priority,
          registrationOrder: merged[i].registrationOrder,
          displayName: merged[i].displayName,
        ),
    ];
  }

  /// Merges all matching providers in the same single ordered list as
  /// [orderedOutlineProviders] (upstream `documentSymbolProvider.ordered`),
  /// skipping providers that throw or return `null`/empty lists and dropping
  /// results that arrive after cancellation.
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
    for (final OutlineProviderEntry entry in orderedOutlineProviders(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        if (entry.isLegacy) {
          final List<SymbolInformation>? symbols =
              await (entry.provider as SymbolInformationProvider)
                  .provideSymbolInformation(controller.model, effectiveToken);
          if (symbols != null &&
              symbols.isNotEmpty &&
              !effectiveToken.isCancelled) {
            result.addAll(_treeFromSymbolInformation(symbols));
          }
        } else {
          final List<DocumentSymbol>? symbols =
              await (entry.provider as DocumentSymbolProvider)
                  .provideDocumentSymbols(controller.model, effectiveToken);
          if (symbols != null && !effectiveToken.isCancelled) {
            result.addAll(symbols);
          }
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
          final String lastSegment = container
              .split('/')
              .where((String p) => p.isNotEmpty)
              .last;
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
          compare = first.range.startColumn.compareTo(second.range.startColumn);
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
