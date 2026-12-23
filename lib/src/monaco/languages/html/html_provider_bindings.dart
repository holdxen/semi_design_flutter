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
// Provider helpers included here:
//   * [DocumentSymbolProvider] / [SymbolInformationProvider] (hierarchical and
//     worker-shaped symbols);
//   * [FoldingRangeProvider], [DocumentLinkProvider];
//   * [CompletionProvider] (+ [CompletionTriggerCharacterProvider]) backed by
//     the pure `doComplete` port (trigger characters are Monaco's
//     `HTMLCompletionAdapter` list `['.', ':', '<', '"', '=', '/']`);
//   * [HoverProvider] backed by the pure `doHover` port (contents are rendered
//     to one markdown string, like `McpMonacoHover`);
//   * [DocumentFormattingProvider] and [DocumentRangeFormattingProvider] backed
//     by the pure formatter (upstream surface; the beautifier is the conservative
//     re-indenter documented in `html_formatter.dart`).
//
// Known integration gaps (documented, not part of this slice):
//   * the existing `DocumentLinkProvider` receives only the `Document` and has
//     no URI, while upstream `findDocumentLinks` needs `document.uri`;
//     [HtmlDocumentLinkProvider] takes a `documentUri` (default
//     `file:///untitled.html`) plus an optional [HtmlDocumentLinkProvider
//     uriOf] resolver so a controller can supply real URIs later;
//   * path completion is not available: [HtmlCompletionProvider] uses the
//     Monaco worker's `doComplete` (no file system provider); upstream
//     `doComplete2` + `pathCompletion.js` needs a directory reader;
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

import '../../language/completion.dart';
import '../../language/code_lens.dart' show MonacoCommand;
import '../../language/document_link.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/language_features.dart';
import '../../language/marker_service.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_completion.dart';
import 'html_document_context.dart';
import 'html_document_links.dart';
import 'html_document_symbols.dart';
import 'html_documentation.dart';
import 'html_folding.dart';
import 'html_formatter.dart';
import 'html_hover.dart';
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

/// Trigger characters of Monaco's `HTMLCompletionAdapter`
/// (`src/languages/features/html/htmlMode.ts`: `['.', ':', '<', '"', '=', '/']`).
const Set<String> htmlCompletionTriggerCharacters = <String>{
  '.',
  ':',
  '<',
  '"',
  '=',
  '/',
};

/// Maps an upstream LSP `CompletionItemKind` to this package's
/// [CompletionItemKind].
///
/// The existing interface has no `unit` kind (LSP 11), which upstream uses for
/// attribute values; those items map to [CompletionItemKind.value] (documented
/// lossy adaptation — [HtmlCompletionItem.kind] keeps the exact LSP number).
CompletionItemKind htmlCompletionItemKind(HtmlCompletionItemKind kind) {
  switch (kind) {
    case HtmlCompletionItemKind.function:
      return CompletionItemKind.function;
    case HtmlCompletionItemKind.property:
      return CompletionItemKind.property;
    case HtmlCompletionItemKind.keyword:
      return CompletionItemKind.keyword;
    case HtmlCompletionItemKind.value:
    case HtmlCompletionItemKind.unit:
      return CompletionItemKind.value;
    default:
      return CompletionItemKind.text;
  }
}

/// Adapts an [HtmlCompletionItem] to the existing [CompletionItem].
///
/// Mirrors Monaco's `CompletionAdapter.provideCompletionItems`
/// (`src/languages/features/common/lspLanguageFeatures.ts:194-226`):
/// `textEdit.newText` is the insert text; an `InsertReplaceEdit`
/// (`item.insertRange != null`) contributes the insert end while
/// `textEdit.range` is the replace range; `insertTextFormat: snippet` sets
/// `insertTextRules` to `InsertAsSnippet` with the raw template intact. The
/// item is never snippet-expanded here — the suggest accept path parses the
/// template. `additionalTextEdits` are converted from document coordinates to
/// `MonacoTextEdit`; `tags` containing `Deprecated` become
/// `CompletionItem.deprecated`; `filterText`/`sortText`/`preselect`/
/// `commitCharacters`/`detail` pass through, `command` (id/title/arguments),
/// `data` and `insertTextMode` are forwarded to the typed `CompletionItem`
/// fields, and the documentation value is used as its string value.
CompletionItem htmlToCompletionItem(HtmlCompletionItem item) {
  final bool isSnippet = item.insertTextFormat == HtmlInsertTextFormat.snippet;
  return CompletionItem(
    label: item.label,
    insertText: item.textEdit.newText,
    detail: item.detail,
    documentation: item.documentation?.value,
    kind: htmlCompletionItemKind(item.kind),
    sortText: item.sortText,
    filterText: item.filterText,
    commitCharacters: item.commitCharacters,
    range: item.textEdit.range,
    insertRange: item.insertRange,
    deprecated:
        item.tags?.contains(HtmlCompletionItemTag.deprecated) ?? false,
    preselect: item.preselect,
    insertTextRules: isSnippet
        ? CompletionItemInsertTextRule.insertAsSnippet
        : CompletionItemInsertTextRule.none,
    additionalTextEdits: <MonacoTextEdit>[
      for (final HtmlCompletionTextEdit edit in item.additionalTextEdits)
        MonacoTextEdit(range: edit.range, newText: edit.newText),
    ],
    command: item.command == null
        ? null
        : MonacoCommand(
            id: item.command!.command,
            title: item.command!.title,
            arguments: item.command!.arguments,
          ),
    data: item.data,
    insertTextMode: _htmlInsertTextModeToMonaco(item.insertTextMode),
  );
}

/// Maps the HTML item's LSP `InsertTextMode` to the suggest layer enum.
CompletionItemInsertTextMode? _htmlInsertTextModeToMonaco(
  HtmlInsertTextMode? mode,
) {
  switch (mode) {
    case null:
      return null;
    case HtmlInsertTextMode.asIs:
      return CompletionItemInsertTextMode.asIs;
    case HtmlInsertTextMode.adjustIndentation:
      return CompletionItemInsertTextMode.adjustIndentation;
  }
}

/// Adapts an [HtmlHover] to the existing [MonacoHover] (one contents string).
MonacoHover htmlToMonacoHover(HtmlHover hover) {
  return MonacoHover(
    contents: hover.toMarkdownString(),
    range: hover.range,
  );
}

/// Adapts an [HtmlFormatEdit] to the existing [MonacoTextEdit].
MonacoTextEdit htmlToMonacoTextEdit(HtmlFormatEdit edit) {
  return MonacoTextEdit(range: edit.range, newText: edit.newText);
}

// ---------------------------------------------------------------------------
// Providers.
// ---------------------------------------------------------------------------

/// [DocumentSymbolProvider] backed by [HtmlLanguageService] (hierarchical
/// `findDocumentSymbols2` shape).
///
/// [displayName] is the port's `DocumentSymbolProvider.displayName`
/// (`editor/common/languages.ts:1766`) exposed structurally (read by
/// `documentSymbolProviderDisplayName`). Upstream has no built-in HTML
/// document-symbol provider with a label of its own: HTML symbols come from the
/// `vscode-html-language-server` through `vscode-languageclient`, whose
/// extension-host label is the localized `html-language-features` extension
/// display name (`extHostLanguageFeatures.ts:2316`
/// `(metadata.label) || _extLabel(extension)`), which this port cannot
/// reproduce stably. The field therefore defaults to null and a host may pass
/// the label it registered with via the registration
/// (`LanguageFeatureRegistry.register(label:)`); with no label the outline
/// group falls back to `'Unknown Outline Provider'`.
class HtmlDocumentSymbolProvider implements DocumentSymbolProvider {
  HtmlDocumentSymbolProvider(this.service, {this.displayName});

  final HtmlLanguageService service;

  /// Upstream optional `DocumentSymbolProvider.displayName`; null by default
  /// (see the class comment).
  String? displayName;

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
///
/// [displayName] is the same optional structural label as
/// [HtmlDocumentSymbolProvider.displayName]: upstream normalises flat
/// `SymbolInformation[]` into `DocumentSymbol[]` in the extension host and has
/// no separate labelled legacy registration, so it defaults to null and a host
/// supplies it through the registration label.
class HtmlSymbolInformationProvider implements SymbolInformationProvider {
  HtmlSymbolInformationProvider(this.service, {this.displayName});

  final HtmlLanguageService service;

  /// Upstream optional `DocumentSymbolProvider.displayName`; null by default.
  String? displayName;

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

/// [CompletionProvider] backed by [HtmlLanguageService] (pure `doComplete`
/// port; the Monaco worker path, so no path completion).
///
/// The provider implements [CompletionTriggerCharacterProvider] with Monaco's
/// HTML trigger characters ([htmlCompletionTriggerCharacters]).
class HtmlCompletionProvider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  HtmlCompletionProvider(
    this.service, {
    this.options = const HtmlCompletionOptions(),
  });

  final HtmlLanguageService service;
  final HtmlCompletionOptions options;

  @override
  Set<String> get triggerCharacters => htmlCompletionTriggerCharacters;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final HtmlCompletionList completion = service.completion(
      model.getValue(),
      position,
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return CompletionList(
      items: <CompletionItem>[
        for (final HtmlCompletionItem item in completion.items)
          htmlToCompletionItem(item),
      ],
      isIncomplete: completion.isIncomplete,
    );
  }
}

/// [HoverProvider] backed by [HtmlLanguageService] (pure `doHover` port).
class HtmlHoverProvider implements HoverProvider {
  HtmlHoverProvider(
    this.service, {
    this.options = const HtmlDocumentationOptions(),
  });

  final HtmlLanguageService service;
  final HtmlDocumentationOptions options;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final HtmlHover? hover = service.hover(
      model.getValue(),
      position,
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    if (hover == null) return null;
    return htmlToMonacoHover(hover);
  }
}

/// [DocumentFormattingProvider] backed by [HtmlLanguageService].
///
/// The upstream surface (`registerDocumentFormattingEditProvider` for
/// `languageId === 'html'`); the beautifier is the conservative re-indenter
/// documented in `html_formatter.dart`.
class HtmlFormattingProvider implements DocumentFormattingProvider {
  HtmlFormattingProvider(
    this.service, {
    this.options = const HtmlFormatOptions(),
  });

  final HtmlLanguageService service;
  final HtmlFormatOptions options;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<HtmlFormatEdit> edits =
        service.format(model.getValue(), options: options);
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoTextEdit>[
      for (final HtmlFormatEdit edit in edits) htmlToMonacoTextEdit(edit),
    ];
  }
}

/// [DocumentRangeFormattingProvider] backed by [HtmlLanguageService].
class HtmlRangeFormattingProvider implements DocumentRangeFormattingProvider {
  HtmlRangeFormattingProvider(
    this.service, {
    this.options = const HtmlFormatOptions(),
  });

  final HtmlLanguageService service;
  final HtmlFormatOptions options;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<HtmlFormatEdit> edits = service.format(
      model.getValue(),
      range: range,
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw HtmlRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoTextEdit>[
      for (final HtmlFormatEdit edit in edits) htmlToMonacoTextEdit(edit),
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
