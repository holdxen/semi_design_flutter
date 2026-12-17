// Bindings from the pure HTML language core to the package's existing
// provider/service interfaces.
//
// This is the integration seam for a later worker/UI task: the HTML logic stays
// text-in/value-out in `html_language_service.dart` (zero Flutter / controller
// imports and isolate-safe), while this file adapts its results to
// `DocumentSymbolProvider`, `SymbolInformationProvider`, `FoldingRangeProvider`,
// `DocumentLinkProvider`, `MarkerService` and debounced diagnostics.
//
// Provider outcomes (same convention as `css_provider_bindings.dart`):
//   * cancellation (`token.isCancelled`) -> `null` (pre- and post-call);
//   * document changed while a request was in flight ->
//     [HtmlRequestStaleException] (feature services isolate provider failures
//     and keep no stale result);
//   * provider errors propagate to the feature services.
//
// Known integration gaps (documented, not part of this slice):
//   * the existing `DocumentLinkProvider` receives only the `Document` and has
//     no URI, while upstream `findDocumentLinks` needs `document.uri`;
//     [HtmlDocumentLinkProvider] takes a `documentUri` (default
//     `file:///untitled.html`) plus an optional [HtmlDocumentLinkProvider
//     uriOf] resolver so a controller can supply real URIs later;
//   * no formatting provider is registered (upstream HTML formatting is
//     js-beautify and is not ported in this slice);
//   * document colors are not provided (upstream HTML has no color provider);
//   * `HtmlDiagnosticsPublisher` is the synchronous publish step; the optional
//     [HtmlDiagnosticsBinding] adds a 500 ms debounce like upstream's
//     `DiagnosticsAdapter`.
//
// The upstream HTML worker returns flat `findDocumentSymbols` symbols;
// [HtmlDocumentSymbolProvider] returns the hierarchical
// `findDocumentSymbols2` tree and [HtmlSymbolInformationProvider] keeps the
// worker's flat shape.

import 'dart:async';

import '../../language/document_link.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/language_features.dart';
import '../../language/marker_service.dart';
import '../../textbuffer/document.dart';
import 'html_document_context.dart';
import 'html_document_links.dart';
import 'html_document_symbols.dart';
import 'html_folding.dart';
import 'html_language_service.dart';
import 'html_validation.dart';

/// Thrown when a `Document` changes between the start and end of an HTML
/// request.
class HtmlRequestStaleException implements Exception {
  const HtmlRequestStaleException({
    required this.requestedVersion,
    required this.currentVersion,
  });

  final int requestedVersion;
  final int currentVersion;

  @override
  String toString() =>
      'HtmlRequestStaleException(requested $requestedVersion, current '
      '$currentVersion)';
}

// ---------------------------------------------------------------------------
// Conversions.
// ---------------------------------------------------------------------------

/// Adapts `HtmlDocumentSymbol` to the existing [DocumentSymbol] type.
DocumentSymbol htmlToDocumentSymbol(HtmlDocumentSymbol symbol) {
  return DocumentSymbol(
    name: symbol.name,
    kind: symbol.kind.kindName,
    range: symbol.range,
    selectionRange: symbol.selectionRange,
    children: <DocumentSymbol>[
      for (final HtmlDocumentSymbol child in symbol.children)
        htmlToDocumentSymbol(child),
    ],
  );
}

/// Adapts `HtmlSymbolInformation` to the existing [SymbolInformation] type
/// (upstream container name preserved, `''` stays `''`).
SymbolInformation htmlToSymbolInformation(HtmlSymbolInformation symbol) {
  return SymbolInformation(
    name: symbol.name,
    kind: symbol.kind.kindName,
    range: symbol.range,
    containerName: symbol.containerName,
  );
}

/// Adapts `HtmlFoldingRange` to the existing [MonacoFoldingRange].
MonacoFoldingRange htmlToMonacoFoldingRange(HtmlFoldingRange range) {
  FoldingRangeKind? kind;
  switch (range.kind) {
    case HtmlFoldingRangeKind.comment:
      kind = FoldingRangeKind.comment;
    case HtmlFoldingRangeKind.region:
      kind = FoldingRangeKind.region;
    case null:
      kind = null;
  }
  return MonacoFoldingRange(
    startLine: range.startLine,
    endLine: range.endLine,
    kind: kind,
  );
}

/// Adapts `HtmlDocumentLink` to the existing [MonacoDocumentLink].
MonacoDocumentLink htmlToMonacoDocumentLink(HtmlDocumentLink link) {
  return MonacoDocumentLink(
    range: link.range,
    target: link.target,
    tooltip: link.tooltip,
  );
}

/// Converts HTML diagnostics to [MarkerData] (upstream scanner messages are
/// kept verbatim, codes are this core's stable strings, ranges stay 1-based).
List<MarkerData> htmlDiagnosticsToMarkers(List<HtmlDiagnostic> diagnostics) {
  return <MarkerData>[
    for (final HtmlDiagnostic diagnostic in diagnostics) diagnosticToMarker(diagnostic),
  ];
}

/// Converts one [HtmlDiagnostic] to [MarkerData].
MarkerData diagnosticToMarker(HtmlDiagnostic diagnostic) {
  MarkerSeverity severity;
  switch (diagnostic.severity) {
    case HtmlDiagnosticSeverity.hint:
      severity = MarkerSeverity.hint;
    case HtmlDiagnosticSeverity.info:
      severity = MarkerSeverity.info;
    case HtmlDiagnosticSeverity.warning:
      severity = MarkerSeverity.warning;
    case HtmlDiagnosticSeverity.error:
      severity = MarkerSeverity.error;
  }
  return MarkerData(
    range: diagnostic.range,
    severity: severity,
    message: diagnostic.message,
    source: diagnostic.source,
    code: diagnostic.code,
  );
}

// ---------------------------------------------------------------------------
// Providers.
// ---------------------------------------------------------------------------

/// [DocumentSymbolProvider] backed by [HtmlLanguageService] (hierarchical
/// `findDocumentSymbols2` shape).
class HtmlDocumentSymbolProvider implements DocumentSymbolProvider {
  HtmlDocumentSymbolProvider(this.service);

  final HtmlLanguageService service;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<HtmlDocumentSymbol> symbols = service.documentSymbols(
      model.getValue(),
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <DocumentSymbol>[
      for (final HtmlDocumentSymbol symbol in symbols)
        htmlToDocumentSymbol(symbol),
    ];
  }
}

/// Legacy flat [SymbolInformationProvider] matching the upstream HTML worker's
/// `findDocumentSymbols` output.
class HtmlSymbolInformationProvider implements SymbolInformationProvider {
  HtmlSymbolInformationProvider(this.service);

  final HtmlLanguageService service;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<HtmlSymbolInformation> symbols = service.symbolInformations(
      model.getValue(),
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <SymbolInformation>[
      for (final HtmlSymbolInformation symbol in symbols)
        htmlToSymbolInformation(symbol),
    ];
  }
}

/// [FoldingRangeProvider] backed by [HtmlLanguageService].
class HtmlFoldingRangeProvider implements FoldingRangeProvider {
  HtmlFoldingRangeProvider(this.service, {this.rangeLimit});

  final HtmlLanguageService service;
  final int? rangeLimit;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<HtmlFoldingRange> ranges = service.foldingRanges(
      model.getValue(),
      rangeLimit: rangeLimit,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoFoldingRange>[
      for (final HtmlFoldingRange range in ranges)
        htmlToMonacoFoldingRange(range),
    ];
  }
}

/// [DocumentLinkProvider] backed by [HtmlLanguageService].
class HtmlDocumentLinkProvider implements DocumentLinkProvider {
  HtmlDocumentLinkProvider(
    this.service, {
    this.documentUri = 'file:///untitled.html',
    this.uriOf,
    this.context,
  });

  final HtmlLanguageService service;

  /// URI used when [uriOf] is not set (upstream `document.uri`).
  final String documentUri;

  /// Optional resolver from a [Document] to its URI; when it returns `null`
  /// [documentUri] is used.
  final String? Function(Document model)? uriOf;

  /// Optional upstream `documentContext` for relative reference resolution.
  final HtmlDocumentContext? context;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final String uri = (uriOf != null ? uriOf!(model) : null) ?? documentUri;
    final List<HtmlDocumentLink> links = service.documentLinks(
      model.getValue(),
      documentUri: uri,
      context: context,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoDocumentLink>[
      for (final HtmlDocumentLink link in links)
        htmlToMonacoDocumentLink(link),
    ];
  }
}

// ---------------------------------------------------------------------------
// Diagnostics publication.
// ---------------------------------------------------------------------------

/// Publishes HTML validation results to an existing [MarkerService] under
/// `builtin:html` (or an explicit owner).
class HtmlDiagnosticsPublisher {
  HtmlDiagnosticsPublisher({
    required this.service,
    required this.markers,
    String? owner,
    this.options,
  }) : owner = owner ?? 'builtin:${service.languageId}';

  final HtmlLanguageService service;
  final MarkerService markers;
  final String owner;
  final HtmlValidationOptions? options;

  /// Validates [model]'s current text and replaces this owner's markers.
  List<MarkerData> validate(Document model) {
    final List<MarkerData> data = htmlDiagnosticsToMarkers(
      service.validate(model.getValue(), options: options),
    );
    markers.setMarkers(model, owner, data);
    return data;
  }

  /// Removes this owner's markers for [model].
  void clear(Document model) {
    markers.removeAll(model, owner: owner);
  }
}

/// Debounced diagnostics binding modelled on upstream `DiagnosticsAdapter`:
/// validates on attach and 500 ms after content changes, and clears markers
/// when detached.
class HtmlDiagnosticsBinding {
  HtmlDiagnosticsBinding({
    required this.publisher,
    this.debounce = const Duration(milliseconds: 500),
    this.validateOnAttach = true,
  });

  final HtmlDiagnosticsPublisher publisher;
  final Duration debounce;
  final bool validateOnAttach;

  final Map<Document, _HtmlDocumentBinding> _bindings =
      <Document, _HtmlDocumentBinding>{};

  /// Starts tracking [model], validating immediately when [validateOnAttach].
  void attach(Document model) {
    if (_bindings.containsKey(model)) return;
    final _HtmlDocumentBinding binding = _HtmlDocumentBinding(model);
    _bindings[model] = binding;
    binding.listener = (DocumentContentChangedEvent event) => _schedule(model);
    model.addContentListener(binding.listener!);
    if (validateOnAttach) publisher.validate(model);
  }

  /// Stops tracking [model] and clears this publisher's markers for it.
  void detach(Document model) {
    final _HtmlDocumentBinding? binding = _bindings.remove(model);
    if (binding == null) return;
    binding.timer?.cancel();
    if (binding.listener != null) {
      model.removeContentListener(binding.listener!);
    }
    publisher.clear(model);
  }

  /// Validates [model] immediately, cancelling any pending debounce.
  List<MarkerData> validateNow(Document model) {
    _bindings[model]?.timer?.cancel();
    _bindings[model]?.timer = null;
    return publisher.validate(model);
  }

  void _schedule(Document model) {
    final _HtmlDocumentBinding? binding = _bindings[model];
    if (binding == null) return;
    binding.timer?.cancel();
    binding.timer = Timer(debounce, () {
      binding.timer = null;
      if (!_bindings.containsKey(model)) return;
      publisher.validate(model);
    });
  }

  /// Detaches every tracked model and clears their markers.
  void dispose() {
    for (final Document model in _bindings.keys.toList(growable: false)) {
      detach(model);
    }
  }
}

class _HtmlDocumentBinding {
  _HtmlDocumentBinding(this.model);

  final Document model;
  Timer? timer;
  void Function(DocumentContentChangedEvent event)? listener;
}

/// Convenience factory: a link provider bound to a concrete VS Code-style
/// workspace context (folder-based `/` resolution).
HtmlDocumentLinkProvider htmlWorkspaceDocumentLinkProvider(
  HtmlLanguageService service, {
  required String documentUri,
  List<String> workspaceFolders = const <String>[],
}) {
  return HtmlDocumentLinkProvider(
    service,
    documentUri: documentUri,
    context: HtmlWorkspaceDocumentContext(
      documentUri: documentUri,
      workspaceFolders: workspaceFolders,
    ),
  );
}
