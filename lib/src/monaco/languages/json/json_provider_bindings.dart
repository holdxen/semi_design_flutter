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
// Validation, document colors, completion and hover use the executor's async
// service path, so a host `JsonSchemaRequestService` (set on
// `JsonDiagnosticsOptions` or the `JsonLanguageService` constructor, or carried
// by a per-request `JsonDiagnosticsOptions`) loads relative/remote `$schema`
// and external `fileMatch` schemas with upstream load/cache semantics.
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
//   * `JsonDiagnosticsPublisher.validate` is the synchronous publish step (it
//     cannot await host schema requests; `validateAsync` is the async
//     alternative). The executor/mode path uses `validateAsync`;
//     `JsonLanguageMode` adds version-guarded/async publication and the
//     debounced content-listener binding (upstream `DiagnosticsAdapter`'s
//     500 ms timer).
//   * Formatting options are supplied when the provider is constructed
//     (`JsonLanguageMode` passes the config/service defaults); the existing
//     provider interfaces do not receive editor options per call.
//   * The package's `CompletionItem.documentation` is `String?`, so the
//     JSON item's `JsonMarkupContent` is flattened to `value` by
//     [jsonCompletionItemToCompletionItem] (the suggest pane renders the
//     string as markdown regardless); the JSON item itself keeps the
//     `plaintext`/`markdown` kind for LSP-faithful consumers.

import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/code_lens.dart' show MonacoCommand;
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

/// Expands snippet placeholders into plain text.
///
/// Legacy helper for callers that explicitly want literal text; the provider
/// binding no longer uses it: [jsonCompletionItemToCompletionItem] keeps the
/// raw snippet template and marks `insertTextRules` with
/// `CompletionItemInsertTextRule.insertAsSnippet` for
/// `insertTextFormat: snippet` (like Monaco's `CompletionAdapter`), so the
/// accept path expands it. `$1`/`${1:...}`/`$0` placeholders disappear or
/// become their default text, and snippet escapes (`\\`, `\$`, `\}`) are
/// unescaped.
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
///
/// Covers all 25 LSP `CompletionItemKind` values (`Text = 1` ..
/// `TypeParameter = 25`) of [JsonCompletionItemKind]; upstream's own JSON
/// completion emits only `module`, `property` and `value`, but contributions
/// may supply any LSP kind. The package enum has a different declaration
/// order and extra non-LSP kinds (`customcolor`, `user`, `issue`, `tool`), so
/// the mapping is explicit.
CompletionItemKind jsonCompletionItemKindToMonaco(JsonCompletionItemKind kind) {
  switch (kind) {
    case JsonCompletionItemKind.text:
      return CompletionItemKind.text;
    case JsonCompletionItemKind.method:
      return CompletionItemKind.method;
    case JsonCompletionItemKind.function:
      return CompletionItemKind.function;
    case JsonCompletionItemKind.constructor:
      return CompletionItemKind.constructor;
    case JsonCompletionItemKind.field:
      return CompletionItemKind.field;
    case JsonCompletionItemKind.variable:
      return CompletionItemKind.variable;
    case JsonCompletionItemKind.class_:
      return CompletionItemKind.class_;
    case JsonCompletionItemKind.interface:
      return CompletionItemKind.interface;
    case JsonCompletionItemKind.module:
      return CompletionItemKind.module;
    case JsonCompletionItemKind.property:
      return CompletionItemKind.property;
    case JsonCompletionItemKind.unit:
      return CompletionItemKind.unit;
    case JsonCompletionItemKind.value:
      return CompletionItemKind.value;
    case JsonCompletionItemKind.enum_:
      return CompletionItemKind.enum_;
    case JsonCompletionItemKind.keyword:
      return CompletionItemKind.keyword;
    case JsonCompletionItemKind.snippet:
      return CompletionItemKind.snippet;
    case JsonCompletionItemKind.color:
      return CompletionItemKind.color;
    case JsonCompletionItemKind.file:
      return CompletionItemKind.file;
    case JsonCompletionItemKind.reference:
      return CompletionItemKind.reference;
    case JsonCompletionItemKind.folder:
      return CompletionItemKind.folder;
    case JsonCompletionItemKind.enumMember:
      return CompletionItemKind.enumMember;
    case JsonCompletionItemKind.constant:
      return CompletionItemKind.constant;
    case JsonCompletionItemKind.struct:
      return CompletionItemKind.struct;
    case JsonCompletionItemKind.event:
      return CompletionItemKind.event;
    case JsonCompletionItemKind.operator:
      return CompletionItemKind.operator;
    case JsonCompletionItemKind.typeParameter:
      return CompletionItemKind.typeParameter;
  }
}

/// Adapts a `JsonCompletionItem` to the existing [CompletionItem].
///
/// Mirrors Monaco's `CompletionAdapter.provideCompletionItems`
/// (`src/languages/features/common/lspLanguageFeatures.ts:194-226`):
/// `textEdit.newText` is the insert text; an `InsertReplaceEdit`
/// (`item.insertRange != null`) contributes the insert end while
/// `textEdit.range` is the replace range; `insertTextFormat: snippet` sets
/// `insertTextRules` to `CompletionItemInsertTextRule.insertAsSnippet` with the
/// raw template intact (the suggest accept path expands it; nothing is
/// pre-expanded here). `additionalTextEdits` are converted to
/// `MonacoTextEdit`, and `tags` containing `deprecated`, `preselect`,
/// `commitCharacters`, `filterText` and documentation are forwarded.
/// Documentation is flattened from the JSON item's LSP-shaped
/// [JsonMarkupContent] to `documentation.value` because the package's
/// `CompletionItem.documentation` is `String?` (the suggest pane renders it
/// with `parseMonacoMarkdown` regardless; the markup kind stays on the JSON
/// item for LSP-faithful consumers).
///
/// `command` (the `triggerSuggest` command or a contribution-provided
/// command), `data` and `insertTextMode` are forwarded too. Monaco's
/// `CompletionAdapter.toCommand` (`lspLanguageFeatures.ts:385-388`) only
/// keeps the `editor.action.triggerSuggest` command, but VS Code's extension
/// host conversion (`extHostLanguageFeatures.ts:1326-1344`,
/// `mainThreadLanguageFeatures.ts:582-597`) keeps any command id/arguments;
/// the port's binding keeps the full typed command so a contribution's
/// command can be dispatched after accept and the retrigger command reaches
/// `suggestController`'s post-accept branch.
///
/// Other differences from the pure item:
///   * required properties (extension) get a `0_<label>` sort key so they sort
///     before optional properties unless the schema sets `suggestSortText`;
///   * `labelDetails` is surfaced through `detail`, which the suggest widget
///     shows next to the label;
///   * the JSON completion computer leaves `commitCharacters`/`preselect`
///     empty/false by default, matching upstream, and fills the commit
///     characters only when the caller opts in.
CompletionItem jsonCompletionItemToCompletionItem(JsonCompletionItem item) {
  final bool isSnippet = item.insertTextFormat == JsonInsertTextFormat.snippet;
  return CompletionItem(
    label: item.label,
    insertText: item.textEdit.newText,
    detail: item.labelDetails?.description ?? item.detail,
    documentation: item.documentation?.value,
    kind: jsonCompletionItemKindToMonaco(item.kind),
    sortText: item.sortText ?? (item.isRequired ? '0_${item.label}' : null),
    filterText: item.filterText,
    commitCharacters: item.commitCharacters,
    range: item.textEdit.range,
    insertRange: item.insertRange,
    deprecated: item.tags?.contains(JsonCompletionItemTag.deprecated) ?? false,
    preselect: item.preselect,
    insertTextRules: isSnippet
        ? CompletionItemInsertTextRule.insertAsSnippet
        : CompletionItemInsertTextRule.none,
    additionalTextEdits: <MonacoTextEdit>[
      for (final JsonTextEdit edit in item.additionalTextEdits)
        jsonToMonacoTextEdit(edit),
    ],
    command: item.command == null
        ? null
        : MonacoCommand(
            id: item.command!.command,
            title: item.command!.title,
            arguments: item.command!.arguments ?? const <Object?>[],
          ),
    data: item.data,
    insertTextMode: _jsonInsertTextModeToMonaco(item.insertTextMode),
  );
}

/// Maps the JSON item's LSP `InsertTextMode` to the suggest layer enum.
CompletionItemInsertTextMode? _jsonInsertTextModeToMonaco(
  JsonInsertTextMode? mode,
) {
  switch (mode) {
    case null:
      return null;
    case JsonInsertTextMode.asIs:
      return CompletionItemInsertTextMode.asIs;
    case JsonInsertTextMode.adjustIndentation:
      return CompletionItemInsertTextMode.adjustIndentation;
  }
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

/// Async counterpart of [jsonResolveCompletionItem] for
/// [JsonCompletionContribution] participants whose `resolveCompletion` may
/// return a `Future` (upstream `JSONCompletion.doResolve`). Legacy
/// [JsonCompletionResolveContribution] callbacks are consulted last-registered
/// first before [contributions].
Future<CompletionItem> jsonResolveCompletionItemAsync(
  JsonCompletionItem item, {
  List<JsonCompletionContribution> contributions =
      const <JsonCompletionContribution>[],
  List<JsonCompletionResolveContribution> resolveContributions =
      const <JsonCompletionResolveContribution>[],
}) async {
  for (int i = resolveContributions.length - 1; i >= 0; i--) {
    final JsonCompletionItem? resolved = resolveContributions[i](item);
    if (resolved != null) return jsonCompletionItemToCompletionItem(resolved);
  }
  return jsonCompletionItemToCompletionItem(
    await JsonCompletionComputer.resolveAsync(
      item,
      contributions: contributions,
    ),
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
    String? label,
  }) {
    _runner = JsonLanguageExecutorRunner(
      executor: executor ?? SynchronousJsonLanguageExecutor(service),
      policy: policy,
    );
    displayName = label;
  }

  final JsonLanguageService service;
  final int? resultLimit;
  final JsonExecutorPolicy policy;
  late final JsonLanguageExecutorRunner _runner;

  /// Optional outline label, i.e. the port's `DocumentSymbolProvider.displayName`
  /// (`editor/common/languages.ts:1766`).
  ///
  /// Upstream has no built-in JSON document-symbol provider with a label of
  /// its own: JSON symbols come from the `vscode-json-language-server` through
  /// `vscode-languageclient`, whose document-symbol feature registers
  /// without a `DocumentSymbolProviderMetadata`, so the extension host labels
  /// it `(metadata.label) || _extLabel(extension)` =
  /// `%displayName%` of the `json-language-features` extension — a localized
  /// manifest string, not a stable label this port can reproduce (see
  /// `LspLanguageFeatures.documentSymbolDisplayName`). The provider therefore
  /// defaults to no displayName (null) and callers that know the registration
  /// context pass one via [label] or the registration
  /// (`LanguageFeatureRegistry.register(label:)`). Upstream's built-in
  /// configuration editor registers a *separate* `launch.json` provider with
  /// no label (`configuration-editing/src/configurationEditingMain.ts:151`,
  /// so that one falls back to the extension label), which has no counterpart
  /// in this port.
  ///
  /// Structurally matches upstream `DocumentSymbolProvider.displayName`, read
  /// by `documentSymbolProviderDisplayName`.
  String? displayName;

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
  ///
  /// Synchronous local-association path: it never awaits a host
  /// `JsonSchemaRequestService`; use [validateAsync] when remote/relative
  /// `$schema` loading is configured.
  List<MarkerData> validate(Document model) {
    final List<MarkerData> data = jsonDiagnosticsToMarkers(
      service.validate(model.getValue(), options: options, uri: uri),
    );
    markers.setMarkers(model, owner, data);
    return data;
  }

  /// Async [validate] using host schema loading and replacing this owner's
  /// markers. Mirrors Monaco's async diagnostics adapter (await the schema,
  /// then `setModelMarkers`).
  Future<List<MarkerData>> validateAsync(Document model) async {
    final List<MarkerData> data = jsonDiagnosticsToMarkers(
      await service.validateAsync(model.getValue(), options: options, uri: uri),
    );
    markers.setMarkers(model, owner, data);
    return data;
  }

  /// Removes this owner's markers for [model].
  void clear(Document model) {
    markers.removeAll(model, owner: owner);
  }
}
