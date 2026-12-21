// Bindings from the pure JSON language core to the package's existing
// provider/service interfaces.
//
// This is the integration seam for a later worker/UI task: the JSON logic
// stays text-in/value-out in `json_language_service.dart` (zero Flutter /
// controller imports and isolate-safe), while this file adapts its results to
// `DocumentSymbolProvider`, `FoldingRangeProvider`, `DocumentFormattingProvider`,
// `DocumentRangeFormattingProvider`, `SelectionRangeProvider`,
// `DocumentColorProvider`, `CompletionProvider`, `HoverProvider` and
// `MarkerService`.
//
// Provider methods are async because the existing interfaces are async. By
// default they dispatch through [SynchronousJsonLanguageExecutor] (the JSON
// work runs in the caller's isolate); pass an async [JsonLanguageExecutor] to
// run through a future worker/isolate without changing the provider contract.
//
// Provider outcomes:
//   * cancellation (`token.isCancelled`) -> `null`, like the other providers in
//     this package;
//   * document changed while an async request was in flight ->
//     [JsonRequestStaleException] (the existing feature services catch and
//     ignore provider failures, so services simply keep no stale result);
//   * timeout -> [JsonRequestTimeoutException], executor errors propagate
//     unchanged. The existing feature services catch provider failures and
//     continue with the next provider.
//
// Known integration gaps (not in this slice):
//   * `Document` has no URI, so `JsonDocumentColorProvider` (and the
//     completion/hover providers) need a fixed `uri` or a `uriResolver` (the
//     future runtime should pass the model URI) for `fileMatch` schema
//     associations to resolve; `$schema` works without a URI.
//     `JsonDiagnosticsPublisher` takes an optional fixed `uri` for the same
//     purpose; `JsonLanguageMode` resolves it from
//     `config.uriResolver(model) ?? config.uri`.
//   * `JsonDiagnosticsPublisher` is the synchronous publish step;
//     `JsonLanguageMode` adds version-guarded/async publication and the
//     debounced content-listener binding (upstream `DiagnosticsAdapter`'s
//     500 ms timer).
//   * Formatting options are supplied when the provider is constructed
//     (`JsonLanguageMode` passes the config/service defaults); the existing
//     provider interfaces do not receive editor options per call.

import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/language_features.dart';
import '../../language/marker_service.dart';
import '../../language/selection_range.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_colors.dart';
import 'json_completion.dart';
import 'json_diagnostics.dart';
import 'json_document_symbols.dart';
import 'json_executor.dart';
import 'json_folding.dart';
import 'json_formatter.dart';
import 'json_hover.dart';
import 'json_language_service.dart';
import 'json_selection_ranges.dart';

/// Adapts `JsonDocumentSymbol` to the existing [DocumentSymbol] type.
DocumentSymbol jsonToDocumentSymbol(JsonDocumentSymbol symbol) {
  return DocumentSymbol(
    name: symbol.name,
    detail: symbol.detail,
    // Existing symbols in this package use lowercase kind names
    // ('function', 'class', 'method'); JSON reuses the upstream SymbolKind
    // names lowercased ('module', 'string', 'number', 'array', 'boolean',
    // 'variable').
    kind: symbol.kind.name,
    range: symbol.range,
    selectionRange: symbol.selectionRange,
    children: <DocumentSymbol>[
      for (final JsonDocumentSymbol child in symbol.children)
        jsonToDocumentSymbol(child),
    ],
  );
}

/// Adapts `JsonFoldingRange` to the existing [MonacoFoldingRange].
///
/// Upstream JSON `object`/`array` folding kinds are not Monaco
/// `FoldingRangeKind`s, so those become `null` (the upstream adapter does the
/// same); `comment` and `region` are preserved.
MonacoFoldingRange jsonToMonacoFoldingRange(JsonFoldingRange range) {
  FoldingRangeKind? kind;
  switch (range.kind) {
    case JsonFoldingRangeKind.comment:
      kind = FoldingRangeKind.comment;
    case JsonFoldingRangeKind.region:
      kind = FoldingRangeKind.region;
    case JsonFoldingRangeKind.object:
    case JsonFoldingRangeKind.array:
    case null:
      kind = null;
  }
  return MonacoFoldingRange(
    startLine: range.startLine,
    endLine: range.endLine,
    kind: kind,
  );
}

/// Adapts `JsonTextEdit` to the existing [MonacoTextEdit].
MonacoTextEdit jsonToMonacoTextEdit(JsonTextEdit edit) {
  return MonacoTextEdit(range: edit.range, newText: edit.newText);
}

/// Adapts a `JsonSelectionRange` chain (innermost first) to the existing
/// [SelectionRange] type, preserving innermost-to-outermost order.
List<SelectionRange> jsonToSelectionRanges(JsonSelectionRange range) {
  final List<SelectionRange> result = <SelectionRange>[];
  JsonSelectionRange? current = range;
  while (current != null) {
    result.add(SelectionRange(range: current.range));
    current = current.parent;
  }
  return result;
}

/// Adapts `JsonColor` (0..1 channels) to [MonacoColor] (8-bit ARGB).
MonacoColor jsonToMonacoColor(JsonColor color) {
  return MonacoColor.fromRgba(
    red: color.red256,
    green: color.green256,
    blue: color.blue256,
    alpha: color.alpha,
  );
}

/// Adapts `JsonColorInformation` to the existing [MonacoColorInformation].
MonacoColorInformation jsonToMonacoColorInformation(
  JsonColorInformation information,
) {
  return MonacoColorInformation(
    range: information.range,
    color: jsonToMonacoColor(information.color),
  );
}

/// Converts JSON [diagnostics] to markers the way Monaco's diagnostics adapter
/// does: numeric codes become strings, ranges stay 1-based and [source] is
/// passed through.
List<MarkerData> jsonDiagnosticsToMarkers(List<JsonDiagnostic> diagnostics) {
  return <MarkerData>[
    for (final JsonDiagnostic diagnostic in diagnostics)
      diagnostic.toMarkerData(),
  ];
}

/// Expands the snippet placeholders upstream JSON completion emits into plain
/// text for the package's existing `CompletionItem` (which has no
/// `insertTextFormat`/snippet session flag): `$1`/`${1:...}`/`$0` placeholders
/// disappear or become their default text, and snippet escapes (`\\`, `\$`,
/// `\}`) are unescaped.
String jsonSnippetToPlainText(String snippet) {
  final StringBuffer buffer = StringBuffer();
  int i = 0;
  while (i < snippet.length) {
    final String ch = snippet[i];
    if (ch == r'\' && i + 1 < snippet.length) {
      buffer.write(snippet[i + 1]);
      i += 2;
      continue;
    }
    if (ch == r'$' && i + 1 < snippet.length) {
      if (snippet[i + 1] == '{') {
        int depth = 1;
        int j = i + 2;
        int colon = -1;
        while (j < snippet.length && depth > 0) {
          final String c = snippet[j];
          if (c == r'\' && j + 1 < snippet.length) {
            j += 2;
            continue;
          }
          if (c == '{') {
            depth++;
          } else if (c == '}') {
            depth--;
            if (depth == 0) break;
          } else if (c == ':' && depth == 1 && colon < 0) {
            colon = j;
          }
          j++;
        }
        if (depth == 0) {
          if (colon >= 0) {
            buffer.write(
              jsonSnippetToPlainText(snippet.substring(colon + 1, j)),
            );
          }
          i = j + 1;
          continue;
        }
      } else {
        int j = i + 1;
        while (j < snippet.length && _snippetVariableChar(snippet[j])) {
          j++;
        }
        if (j > i + 1) {
          i = j;
          continue;
        }
      }
    }
    buffer.write(ch);
    i++;
  }
  return buffer.toString();
}

bool _snippetVariableChar(String ch) {
  final int code = ch.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      code == 0x5F;
}

/// Maps a JSON completion kind to the existing [CompletionItemKind].
CompletionItemKind jsonCompletionItemKindToMonaco(JsonCompletionItemKind kind) {
  switch (kind) {
    case JsonCompletionItemKind.property:
      return CompletionItemKind.property;
    case JsonCompletionItemKind.module:
      return CompletionItemKind.module;
    case JsonCompletionItemKind.value:
      return CompletionItemKind.value;
  }
}

/// Adapts a `JsonCompletionItem` to the existing [CompletionItem].
///
/// Differences from the pure item (dictated by the existing type):
///   * snippet insert text is expanded to plain text (`$1`/`${1:...}`);
///   * upstream's `triggerSuggest` command has no field and is dropped;
///   * required properties (extension) get a `0_<label>` sort key so they sort
///     before optional properties unless the schema sets `suggestSortText`;
///   * `labelDetails` is surfaced through `detail`, which the suggest widget
///     shows next to the label;
///   * `commitCharacters`/`preselect` are forwarded as-is (the JSON completion
///     computer leaves them empty/false by default, matching upstream, and
///     fills the commit characters only when the caller opts in).
CompletionItem jsonCompletionItemToCompletionItem(JsonCompletionItem item) {
  return CompletionItem(
    label: item.label,
    insertText: jsonSnippetToPlainText(item.insertText),
    detail: item.labelDetails?.description ?? item.detail,
    documentation: item.documentation,
    kind: jsonCompletionItemKindToMonaco(item.kind),
    sortText: item.sortText ?? (item.isRequired ? '0_${item.label}' : null),
    filterText: item.filterText,
    commitCharacters: item.commitCharacters,
    preselect: item.preselect,
    range: item.textEdit.range,
  );
}

/// Resolves [item] (upstream `doResolve`) and adapts it to the existing
/// [CompletionItem]. With no [contributions] the item is unchanged, matching
/// what upstream does when no completion contributions are registered (Monaco
/// registers none for JSON).
CompletionItem jsonResolveCompletionItem(
  JsonCompletionItem item, {
  List<JsonCompletionResolveContribution> contributions =
      const <JsonCompletionResolveContribution>[],
}) {
  return jsonCompletionItemToCompletionItem(
    JsonCompletionComputer.resolve(item, contributions: contributions),
  );
}

/// Adapts a `JsonHover` to the existing [MonacoHover] (markdown contents +
/// model range).
MonacoHover jsonHoverToMonacoHover(JsonHover hover) {
  return MonacoHover(contents: hover.markdown, range: hover.range);
}

/// [DocumentSymbolProvider] backed by [JsonLanguageService].
///
/// The default [executor] is a [SynchronousJsonLanguageExecutor] over
/// [service]; pass an async executor to dispatch the request elsewhere. See
/// the file header for cancellation/staleness/error semantics.
class JsonDocumentSymbolProvider implements DocumentSymbolProvider {
  JsonDocumentSymbolProvider(
    this.service, {
    this.resultLimit,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final int? resultLimit;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final JsonDocumentSymbolsRequest request =
        JsonDocumentSymbolsRequest.fromDocument(
          model,
          languageId: service.languageId,
          resultLimit: resultLimit,
        );
    try {
      final List<JsonDocumentSymbol> symbols = await _runner.run(
        request,
        token: token,
      );
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <DocumentSymbol>[
        for (final JsonDocumentSymbol symbol in symbols)
          jsonToDocumentSymbol(symbol),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [FoldingRangeProvider] backed by [JsonLanguageService].
class JsonFoldingRangeProvider implements FoldingRangeProvider {
  JsonFoldingRangeProvider(
    this.service, {
    this.rangeLimit,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final int? rangeLimit;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final JsonFoldingRangesRequest request =
        JsonFoldingRangesRequest.fromDocument(
          model,
          languageId: service.languageId,
          rangeLimit: rangeLimit,
        );
    try {
      final List<JsonFoldingRange> ranges = await _runner.run(
        request,
        token: token,
      );
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <MonacoFoldingRange>[
        for (final JsonFoldingRange range in ranges)
          jsonToMonacoFoldingRange(range),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [DocumentFormattingProvider] backed by [JsonLanguageService].
class JsonFormattingProvider implements DocumentFormattingProvider {
  JsonFormattingProvider(
    this.service, {
    this.options,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final JsonFormattingOptions? options;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final JsonFormattingRequest request = JsonFormattingRequest.fromDocument(
      model,
      languageId: service.languageId,
      options: options ?? service.formattingOptions,
    );
    try {
      final List<JsonTextEdit> edits = await _runner.run(request, token: token);
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <MonacoTextEdit>[
        for (final JsonTextEdit edit in edits) jsonToMonacoTextEdit(edit),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [DocumentRangeFormattingProvider] backed by [JsonLanguageService].
class JsonRangeFormattingProvider implements DocumentRangeFormattingProvider {
  JsonRangeFormattingProvider(
    this.service, {
    this.options,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final JsonFormattingOptions? options;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final JsonFormatRangeRequest request = JsonFormatRangeRequest.fromDocument(
      model,
      languageId: service.languageId,
      range: range,
      options: options ?? service.formattingOptions,
    );
    try {
      final List<JsonTextEdit> edits = await _runner.run(request, token: token);
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <MonacoTextEdit>[
        for (final JsonTextEdit edit in edits) jsonToMonacoTextEdit(edit),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [SelectionRangeProvider] backed by [JsonLanguageService].
class JsonSelectionRangeProvider implements SelectionRangeProvider {
  JsonSelectionRangeProvider(
    this.service, {
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final JsonSelectionRangesRequest request =
        JsonSelectionRangesRequest.fromDocument(
          model,
          languageId: service.languageId,
          positions: positions,
        );
    try {
      final List<JsonSelectionRange> ranges = await _runner.run(
        request,
        token: token,
      );
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <List<SelectionRange>>[
        for (final JsonSelectionRange range in ranges)
          jsonToSelectionRanges(range),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [CompletionProvider] backed by [JsonLanguageService].
///
/// Implements [CompletionTriggerCharacterProvider] with Monaco JSON mode's
/// trigger characters (`' '`, `':'`, `'"'`). [uri] or [uriResolver] supplies
/// the document URI for `fileMatch` schema resolution; a root
/// `$schema` works without one.
class JsonCompletionProvider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  JsonCompletionProvider(
    this.service, {
    this.uri,
    this.uriResolver,
    this.includeValueTemplates = true,
    this.includeColorHexTemplates = true,
    this.supportsCommitCharacters = false,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final String? uri;
  final String? Function(Document model)? uriResolver;

  /// Extension switch forwarded to [JsonLanguageService.complete].
  final bool includeValueTemplates;

  /// Extension switch forwarded to [JsonLanguageService.complete].
  final bool includeColorHexTemplates;

  /// Forwards upstream's commit-character definitions to [JsonLanguageService.complete];
  /// off by default because 5.3.11 hardcodes the corresponding flag off.
  final bool supportsCommitCharacters;

  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Set<String> get triggerCharacters => jsonCompletionTriggerCharacters;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final String? resolvedUri = uriResolver?.call(model) ?? uri;
    final JsonCompletionRequest request = JsonCompletionRequest.fromDocument(
      model,
      languageId: service.languageId,
      position: position,
      uri: resolvedUri,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
    );
    try {
      final JsonCompletionList result = await _runner.run(
        request,
        token: token,
      );
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return CompletionList(
        items: <CompletionItem>[
          for (final JsonCompletionItem item in result.items)
            jsonCompletionItemToCompletionItem(item),
        ],
        isIncomplete: result.isIncomplete,
      );
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [HoverProvider] backed by [JsonLanguageService].
///
/// [uri] or [uriResolver] supplies the document URI for `fileMatch` schema
/// resolution; a root `$schema` works without one.
class JsonHoverProvider implements HoverProvider {
  JsonHoverProvider(
    this.service, {
    this.uri,
    this.uriResolver,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final String? uri;
  final String? Function(Document model)? uriResolver;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final String? resolvedUri = uriResolver?.call(model) ?? uri;
    final JsonHoverRequest request = JsonHoverRequest.fromDocument(
      model,
      languageId: service.languageId,
      position: position,
      uri: resolvedUri,
    );
    try {
      final JsonHover? hover = await _runner.run(request, token: token);
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      if (hover == null) return null;
      return jsonHoverToMonacoHover(hover);
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

/// [DocumentColorProvider] backed by [JsonLanguageService].
///
/// [uri] or [uriResolver] supplies the document URI used for schema
/// `fileMatch` resolution; when both are absent only `$schema` can resolve a
/// schema.
class JsonDocumentColorProvider implements DocumentColorProvider {
  JsonDocumentColorProvider(
    this.service, {
    this.uri,
    this.uriResolver,
    JsonLanguageExecutor? executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
  }

  final JsonLanguageService service;
  final String? uri;
  final String? Function(Document model)? uriResolver;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final String? resolvedUri = uriResolver?.call(model) ?? uri;
    final JsonDocumentColorsRequest request =
        JsonDocumentColorsRequest.fromDocument(
          model,
          languageId: service.languageId,
          uri: resolvedUri,
        );
    try {
      final List<JsonColorInformation> colors = await _runner.run(
        request,
        token: token,
      );
      if (model.getVersionId() != request.documentVersion) {
        throw _stale(request, model.getVersionId());
      }
      return <MonacoColorInformation>[
        for (final JsonColorInformation information in colors)
          jsonToMonacoColorInformation(information),
      ];
    } on JsonRequestCancelledException {
      return null;
    }
  }
}

JsonRequestStaleException _stale(
  JsonLanguageRequest<Object?> request,
  int currentVersion,
) {
  return JsonRequestStaleException(
    method: request.method,
    languageId: request.languageId,
    requestedVersion: request.documentVersion,
    currentVersion: currentVersion,
  );
}

/// Publishes JSON validation results to an existing [MarkerService] under
/// `builtin:json` / `builtin:jsonc` (or an explicit owner).
///
/// This is the synchronous publish step; `JsonLanguageMode` adds version
/// guards, an injectable async executor and the upstream 500 ms debounce /
/// content-listener binding around validation. Passing empty results removes
/// the owner's markers (upstream clears markers when a document becomes valid).
class JsonDiagnosticsPublisher {
  JsonDiagnosticsPublisher({
    required this.service,
    required this.markers,
    String? owner,
    this.options,
    this.uri,
  }) : owner = owner ?? 'builtin:${service.languageId}';

  final JsonLanguageService service;
  final MarkerService markers;
  final String owner;
  final JsonDiagnosticsOptions? options;

  /// Document URI used to select `fileMatch` schema associations; `null`
  /// leaves only a root `$schema` able to select a schema for validation.
  final String? uri;

  /// Validates [model]'s current text and replaces this owner's markers.
  List<MarkerData> validate(Document model) {
    final List<MarkerData> data = jsonDiagnosticsToMarkers(
      service.validate(model.getValue(), options: options, uri: uri),
    );
    markers.setMarkers(model, owner, data);
    return data;
  }

  /// Removes this owner's markers for [model].
  void clear(Document model) {
    markers.removeAll(model, owner: owner);
  }
}
