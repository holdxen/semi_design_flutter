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

/// Resolves the outline label a document-symbol provider is registered with,
/// the port counterpart of upstream
/// `extHostLanguageFeatures.registerDocumentSymbolProvider`
/// (`extHostLanguageFeatures.ts:2314-2319`):
///
/// ```ts
/// const displayName = (metadata && metadata.label) || ExtHostLanguageFeatures._extLabel(extension);
/// this._proxy.$registerDocumentSymbolProvider(handle, selector, displayName);
/// ```
///
/// The extension flow always resolves a label (metadata label, else the
/// extension's `displayName || name`), so upstream only reaches
/// `OutlineModel.create`'s `provider.displayName ?? 'Unknown Outline
/// Provider'` fallback (`contrib/documentSymbols/browser/outlineModel.ts:204`)
/// when the provider object itself carries no `displayName` — for example a
/// provider registered through `monaco.languages.registerDocumentSymbolProvider`
/// (which has no metadata parameter,
/// `standalone/browser/standaloneLanguages.ts:515`).
///
/// The port has no `IExtensionDescription`, so the extension half of the
/// resolution is the caller's job (pass it through
/// [LanguageFeatureRegistry.register]'s `label` or
/// [DocumentSymbolService.labelResolver]). This helper implements the `||`
/// chain over what is available:
///
///  * [registrationLabel] wins when it is non-empty (`||` semantics: an empty
///    metadata label falls through to the extension label upstream);
///  * else [extensionLabel] when supplied (returned verbatim, including an
///    empty string — upstream does not coalesce falsy extension labels here);
///  * else the provider's structural `displayName`
///    ([documentSymbolProviderDisplayName]), empty string included (upstream
///    only coalesces null/undefined at `outlineModel.ts:204`);
///  * else null: callers apply the `'Unknown Outline Provider'` fallback.
String? documentSymbolProviderLabel({
  required Object provider,
  String? registrationLabel,
  String? extensionLabel,
}) {
  if (registrationLabel != null && registrationLabel.isNotEmpty) {
    return registrationLabel;
  }
  if (extensionLabel != null) return extensionLabel;
  return documentSymbolProviderDisplayName(provider);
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
/// non-builtin before builtin, then later [registrationOrder] first
/// (`languageFeatureRegistry.ts:210-232` `_compareByScoreAndTime`: score
/// descending, builtin de-prioritised, time descending). [isBuiltin] mirrors
/// upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) and the
/// registration/selector `isBuiltin` flag in
/// [LanguageFeatureRegistry.register]: a single filter's flag, or the `some`
/// over the filters of a [LanguageSelector.any] array selector, OR the
/// registration-level flag. Matching likewise accepts array selectors (any
/// filter matches the model's language id).
class OutlineProviderEntry {
  const OutlineProviderEntry({
    required this.provider,
    required this.isLegacy,
    required this.index,
    required this.priority,
    required this.registrationOrder,
    this.isBuiltin = false,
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

  /// Whether the provider came from a builtin extension / was registered with
  /// the builtin flag. Upstream `isBuiltinSelector` reads this from the
  /// selector (`languageFeatureRegistry.ts:234-244`); the port carries the
  /// effective flag (selector or registration level) through the merge.
  final bool isBuiltin;

  /// Upstream `DocumentSymbolProvider.displayName`, resolved through
  /// [documentSymbolProviderLabel]: the registration label
  /// (`DocumentSymbolProviderMetadata.label` counterpart) when one was passed,
  /// else the provider's structural `displayName`. Null when neither exists
  /// (callers apply the `'Unknown Outline Provider'` fallback).
  final String? displayName;

  @override
  String toString() =>
      'OutlineProviderEntry(${isLegacy ? 'legacy' : 'hierarchical'} '
      '#$index, priority $priority, order $registrationOrder'
      '${isBuiltin ? ', builtin' : ''}'
      '${displayName == null ? '' : ', $displayName'})';
}

typedef _OutlineProviderCandidate = ({
  Object provider,
  bool isLegacy,
  int priority,
  int registrationOrder,
  bool isBuiltin,
  String? displayName,
});

class DocumentSymbolService {
  DocumentSymbolService([
    LanguageFeatureRegistry<DocumentSymbolProvider>? registry,
    LanguageFeatureRegistry<SymbolInformationProvider>?
    symbolInformationRegistry,
    this.labelResolver,
  ]) : registry = registry ?? LanguageFeatureRegistry<DocumentSymbolProvider>(),
       symbolInformationRegistry =
           symbolInformationRegistry ??
           LanguageFeatureRegistry<SymbolInformationProvider>();

  final LanguageFeatureRegistry<DocumentSymbolProvider> registry;

  /// Registry for legacy [SymbolInformation] providers. Their results are
  /// merged with the hierarchical providers and normalised into a tree.
  final LanguageFeatureRegistry<SymbolInformationProvider>
  symbolInformationRegistry;

  /// Resolves the extension/manifest label upstream uses when a provider is
  /// registered without a `DocumentSymbolProviderMetadata.label`, i.e. the
  /// `_extLabel(extension)` half of
  /// `extHostLanguageFeatures.ts:2316`
  /// (`(metadata && metadata.label) || _extLabel(extension)`).
  ///
  /// The port's service is not bound to one extension, so the host supplies
  /// this hook; it receives the provider object and returns the label to use
  /// (for example the extension's `displayName || name`). It is only consulted
  /// for providers registered without a registration label; a null return
  /// falls through to the provider's structural `displayName`.
  ///
  /// Mutable so a runtime that adopts a pre-built service can install its own
  /// host hook when the service has none (`MonacoLanguageServiceSet` /
  /// `MonacoLanguageRuntimeOptions.documentSymbolLabelResolver`); a resolver
  /// already set on the adopted service is kept.
  String? Function(Object provider)? labelResolver;

  /// Registers a hierarchical [DocumentSymbolProvider] with an optional
  /// upstream `DocumentSymbolProviderMetadata.label`
  /// (`vscode.d.ts:3654-3660`), the extension-flow registration counterpart.
  ///
  /// [label] semantics follow [documentSymbolProviderLabel]: it wins over the
  /// provider's structural `displayName` and is kept verbatim; an empty label
  /// falls through to [labelResolver]/`displayName`, like upstream's `||`.
  ///
  /// [selector] accepts a single filter or a [LanguageSelector.any] array
  /// selector; the provider matches a language when any filter matches and is
  /// listed once per registration. [isBuiltin] matches
  /// [LanguageFeatureRegistry.register]'s parameter and is OR'ed with
  /// [LanguageSelector.isBuiltin] (for an array, any filter's flag); builtin
  /// providers lose equal-priority ordering to non-builtin ones in
  /// [orderedOutlineProviders].
  MonacoDisposable registerDocumentSymbolProvider(
    DocumentSymbolProvider provider, {
    required LanguageSelector selector,
    int priority = 0,
    String? label,
    bool isBuiltin = false,
  }) => registry.register(
    selector: selector,
    provider: provider,
    priority: priority,
    label: label,
    isBuiltin: isBuiltin,
  );

  /// Registers a legacy flat [SymbolInformationProvider]; [selector], [label]
  /// and [isBuiltin] have the same semantics as
  /// [registerDocumentSymbolProvider], including array selectors.
  ///
  /// Upstream has no legacy registry (the extension host normalises flat
  /// `SymbolInformation[]` into `DocumentSymbol[]` before registration), so
  /// the label and [isBuiltin] are stored in the same way as for hierarchical
  /// providers.
  MonacoDisposable registerSymbolInformationProvider(
    SymbolInformationProvider provider, {
    required LanguageSelector selector,
    int priority = 0,
    String? label,
    bool isBuiltin = false,
  }) => symbolInformationRegistry.register(
    selector: selector,
    provider: provider,
    priority: priority,
    label: label,
    isBuiltin: isBuiltin,
  );

  /// The single ordered outline provider list upstream's
  /// `OutlineModel.create` reads from `documentSymbolProvider.ordered(model)`.
  /// A provider registered with a [LanguageSelector.any] array selector is
  /// included when any of its filters matches [languageId] (once), and its
  /// [OutlineProviderEntry.isBuiltin] is the selector's `some` flag OR the
  /// registration flag.
  ///
  /// Both port registries are merged by priority descending; for equal
  /// priorities, non-builtin providers precede builtin ones and then later
  /// registration comes first (`_compareByScoreAndTime`: score, builtin
  /// de-prioritisation, time). The shared [LanguageFeatureRegistry]
  /// registration clock makes those times comparable across the two
  /// registries, so a legacy provider and a hierarchical provider can
  /// interleave exactly like providers in upstream's one registry.
  /// [OutlineProviderEntry.index] is assigned after sorting, matching
  /// upstream's provider index (used for `root/provider_<index>` and
  /// `OutlineGroup.order`); [OutlineProviderEntry.displayName] is resolved
  /// through [documentSymbolProviderLabel] (registration label, else
  /// [labelResolver], else the provider's structural `displayName`).
  ///
  /// Legacy language-id-only selection, kept byte-compatible for existing
  /// callers and tests; production paths use
  /// [orderedOutlineProvidersForCandidate].
  List<OutlineProviderEntry> orderedOutlineProviders(String languageId) =>
      _orderedOutlineProviders(
        registry.orderedEntriesFor(languageId),
        symbolInformationRegistry.orderedEntriesFor(languageId),
      );

  /// Candidate-scored counterpart of [orderedOutlineProviders]: the port
  /// counterpart of upstream's `registry.ordered(textModel)` read by
  /// `OutlineModelService.getOrCreate` (`outlineModel.ts:440-441`) and
  /// `OutlineModel.create`. Each registry scores its registrations against
  /// [LanguageFeatureCandidate] (`languageFeatureRegistry.ts:171-189`), so a
  /// `pattern` / `globPattern` / `scheme` / `isSynchronized` constraint that
  /// does not match this document drops the provider, and the exclusive
  /// selector takeover applies; the merge order below is unchanged.
  List<OutlineProviderEntry> orderedOutlineProvidersForCandidate(
    LanguageFeatureCandidate candidate,
  ) => _orderedOutlineProviders(
    registry.orderedEntriesForCandidate(candidate),
    symbolInformationRegistry.orderedEntriesForCandidate(candidate),
  );

  /// Merges the two port registries' already-ordered entries into the single
  /// upstream provider list (shared by the language-id-only and the
  /// candidate-scored entry points above).
  List<OutlineProviderEntry> _orderedOutlineProviders(
    List<LanguageFeatureEntry<DocumentSymbolProvider>> hierarchical,
    List<LanguageFeatureEntry<SymbolInformationProvider>> legacy,
  ) {
    final List<_OutlineProviderCandidate> merged = <_OutlineProviderCandidate>[
      for (final LanguageFeatureEntry<DocumentSymbolProvider> entry
          in hierarchical)
        (
          provider: entry.provider,
          isLegacy: false,
          priority: entry.priority,
          registrationOrder: entry.registrationOrder,
          isBuiltin: entry.isBuiltin,
          displayName: _labelFor(entry.provider, entry.label),
        ),
      for (final LanguageFeatureEntry<SymbolInformationProvider> entry
          in legacy)
        (
          provider: entry.provider,
          isLegacy: true,
          priority: entry.priority,
          registrationOrder: entry.registrationOrder,
          isBuiltin: entry.isBuiltin,
          displayName: _labelFor(entry.provider, entry.label),
        ),
    ];
    merged.sort((_OutlineProviderCandidate a, _OutlineProviderCandidate b) {
      final int byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      // De-prioritize built-in providers (`languageFeatureRegistry.ts:217-223`).
      if (a.isBuiltin && !b.isBuiltin) return 1;
      if (!a.isBuiltin && b.isBuiltin) return -1;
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
          isBuiltin: merged[i].isBuiltin,
          displayName: merged[i].displayName,
        ),
    ];
  }

  /// Resolves the upstream label for one registration: the
  /// `(metadata.label) || _extLabel(extension)` equivalent of
  /// `extHostLanguageFeatures.ts:2316`, falling back to `provider.displayName`.
  String? _labelFor(Object provider, String? registrationLabel) =>
      documentSymbolProviderLabel(
        provider: provider,
        registrationLabel: registrationLabel,
        extensionLabel: labelResolver?.call(provider),
      );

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
    // Upstream `OutlineModelService.getOrCreate` reads
    // `documentSymbolProvider.ordered(textModel)` (`outlineModel.ts:440-441`),
    // i.e. candidate-scored selection for this document.
    for (final OutlineProviderEntry entry
        in orderedOutlineProvidersForCandidate(
          controller.languageFeatureCandidate,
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
