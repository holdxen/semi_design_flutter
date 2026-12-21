// Adapter types for the LSP → language-provider bridge.
//
// The existing provider interfaces in `lib/src/monaco/language/` predate LSP
// support and cannot represent every LSP payload field (snippet flags,
// additional text edits, workspace edits keyed by URI, command arguments, …).
// The bridge always maps a response to the existing provider types and
// additionally exposes these richer types so hosts can opt into the fields the
// existing types drop. Nothing under `language/` is modified.

import '../../language/code_action.dart';
import '../../language/code_lens.dart';
import '../../language/completion.dart';
import '../../language/document_link.dart';
import '../../language/formatting.dart';
import '../../language/inlay_hint.dart';
import '../../language/semantic_tokens.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import '../diagnostics/lsp_diagnostics.dart';
import '../lsp_command_policy.dart';
import '../lsp_errors.dart';
import '../text_document_registry.dart' show normalizeLspUri;

/// One LSP provider feature handled by [LspLanguageFeatures].
///
/// [capabilityKey] is the key under `InitializeResult.capabilities` that must
/// be present (and not `false`) for the binding to register the feature;
/// [requestMethod] is the LSP method the providers send.
enum LspLanguageFeature {
  completion('completionProvider', 'textDocument/completion'),
  hover('hoverProvider', 'textDocument/hover'),
  definition('definitionProvider', 'textDocument/definition'),
  declaration('declarationProvider', 'textDocument/declaration'),
  implementation('implementationProvider', 'textDocument/implementation'),
  typeDefinition('typeDefinitionProvider', 'textDocument/typeDefinition'),
  references('referencesProvider', 'textDocument/references'),
  rename('renameProvider', 'textDocument/rename'),
  documentSymbol('documentSymbolProvider', 'textDocument/documentSymbol'),
  foldingRange('foldingRangeProvider', 'textDocument/foldingRange'),
  formatting('documentFormattingProvider', 'textDocument/formatting'),
  rangeFormatting(
    'documentRangeFormattingProvider',
    'textDocument/rangeFormatting',
  ),
  codeAction('codeActionProvider', 'textDocument/codeAction'),
  signatureHelp('signatureHelpProvider', 'textDocument/signatureHelp'),
  documentHighlight(
    'documentHighlightProvider',
    'textDocument/documentHighlight',
  ),
  selectionRange('selectionRangeProvider', 'textDocument/selectionRange'),
  documentLink('documentLinkProvider', 'textDocument/documentLink'),
  onTypeFormatting(
    'documentOnTypeFormattingProvider',
    'textDocument/onTypeFormatting',
  ),
  codeLens('codeLensProvider', 'textDocument/codeLens'),
  inlayHint('inlayHintProvider', 'textDocument/inlayHint'),
  semanticTokens('semanticTokensProvider', 'textDocument/semanticTokens/full'),
  documentColor('colorProvider', 'textDocument/documentColor'),
  linkedEditing(
    'linkedEditingRangeProvider',
    'textDocument/linkedEditingRange',
  ),
  workspaceSymbol('workspaceSymbolProvider', 'workspace/symbol'),
  executeCommand('executeCommandProvider', 'workspace/executeCommand'),
  pullDiagnostics('diagnosticProvider', 'textDocument/diagnostic');

  const LspLanguageFeature(this.capabilityKey, this.requestMethod);

  /// Server capability key under `InitializeResult.capabilities`.
  final String capabilityKey;

  /// LSP request method sent by this feature's providers.
  final String requestMethod;
}

/// Raised by a bridge provider when the server request fails or its response
/// cannot be converted.
///
/// Provider outcomes:
///  * client not running, document not tracked, local/server cancellation and
///    stale documents produce `null` (no result, never an exception);
///  * server error responses, timeouts, connection loss and malformed
///    responses throw this exception, wrapping the original cause.
///
/// The existing feature services swallow provider exceptions, so an exception
/// here simply means "this provider has no result"; callers that invoke a
/// provider directly can inspect [cause] / [errorCode].
class LspFeatureException extends LspException {
  LspFeatureException({required this.method, required this.cause})
    : super('LSP request "$method" failed: $cause');

  /// LSP request method that failed (for example `textDocument/hover`).
  final String method;

  /// The underlying failure: an [LspException] from the client/connection or
  /// a [FormatException] from response conversion.
  final Object cause;

  /// JSON-RPC error code when [cause] is an [LspResponseError].
  int? get errorCode =>
      cause is LspResponseError ? (cause as LspResponseError).code : null;
}

/// An LSP `Command`: `{title, command, arguments?}`.
class LspCommand {
  const LspCommand({
    required this.command,
    required this.title,
    this.arguments = const <Object?>[],
  });

  final String command;
  final String title;
  final List<Object?> arguments;
}

/// One text edit from an LSP `WorkspaceEdit`, including its target URI.
///
/// [version] is the optional `TextDocumentEdit.textDocument.version` from
/// `documentChanges`; it is `null` for edits carried in `changes`.
class LspWorkspaceTextEdit {
  const LspWorkspaceTextEdit({
    required this.uri,
    required this.range,
    required this.newText,
    this.version,
  });

  final String uri;
  final Range range;
  final String newText;
  final int? version;
}

/// A parsed LSP `WorkspaceEdit` that keeps the URI of every text edit.
///
/// The existing [MonacoTextEdit] has no URI and the existing [CodeAction] /
/// rename interfaces only accept edits for the current document; this type is
/// the lossless representation. `CreateFile` / `RenameFile` / `DeleteFile`
/// resource operations in `documentChanges` are not applied and are counted in
/// [unsupportedResourceOperations].
class LspWorkspaceEdit {
  const LspWorkspaceEdit({
    this.edits = const <LspWorkspaceTextEdit>[],
    this.unsupportedResourceOperations = 0,
  });

  final List<LspWorkspaceTextEdit> edits;

  /// Number of `documentChanges` entries that were file resource operations
  /// (create/rename/delete) and therefore could not be turned into text edits.
  final int unsupportedResourceOperations;

  bool get isEmpty => edits.isEmpty;

  /// URIs touched by [edits], in first-seen order (original spelling).
  List<String> get uris {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    for (final LspWorkspaceTextEdit edit in edits) {
      if (seen.add(normalizeLspUri(edit.uri))) result.add(edit.uri);
    }
    return result;
  }

  /// Edits targeting [uri] (case-insensitive lookup, matching the document
  /// registry). Original URI spellings are kept in the returned edits.
  List<LspWorkspaceTextEdit> editsForUri(String? uri) {
    if (uri == null || uri.isEmpty) return const <LspWorkspaceTextEdit>[];
    final String key = normalizeLspUri(uri);
    return <LspWorkspaceTextEdit>[
      for (final LspWorkspaceTextEdit edit in edits)
        if (normalizeLspUri(edit.uri) == key) edit,
    ];
  }

  /// [uri]'s edits projected to the existing [MonacoTextEdit] type.
  List<MonacoTextEdit> textEditsForUri(String? uri) => <MonacoTextEdit>[
    for (final LspWorkspaceTextEdit edit in editsForUri(uri))
      MonacoTextEdit(range: edit.range, newText: edit.newText),
  ];
}

/// A completion item carrying the LSP fields that need conversion before the
/// suggest layer can use them.
///
/// [toCompletionItem] is the projection used by [LspCompletionProvider];
/// [range] is the replacement range (the `textEdit` range, the `replace` range
/// of an `InsertReplaceEdit`, or the deprecated `CompletionItem.range`).
class LspCompletionItem {
  const LspCompletionItem({
    required this.label,
    required this.insertText,
    this.kind = CompletionItemKind.text,
    this.detail,
    this.documentation,
    this.isSnippet = false,
    this.sortText,
    this.filterText,
    this.commitCharacters = const <String>[],
    this.range,
    this.insertRange,
    this.replaceRange,
    this.additionalTextEdits = const <MonacoTextEdit>[],
    this.command,
    this.preselect = false,
    this.tags = const <int>[],
    this.data,
    this.insertTextMode,
    this.raw,
  });

  final String label;

  /// The `textEdit.newText` / `insertText` string, falling back to [label].
  /// When [isSnippet] is true this is the raw snippet template (LSP
  /// `insertTextFormat: 2`), not its expanded plain text; [toCompletionItem]
  /// carries it through with the `InsertAsSnippet` rule so the suggest accept
  /// path expands placeholders exactly like the extension host conversion
  /// (`extHostLanguageFeatures.ts`: a `SnippetString` becomes
  /// `SnippetString.value` + `CompletionItemInsertTextRule.InsertAsSnippet`).
  final String insertText;

  final CompletionItemKind kind;
  final String? detail;
  final String? documentation;

  /// Whether the server sent `insertTextFormat: 2` (snippet); mapped to
  /// [CompletionItemInsertTextRule.insertAsSnippet] by [toCompletionItem].
  final bool isSnippet;

  final String? sortText;
  final String? filterText;
  final List<String> commitCharacters;

  /// Replacement range: `textEdit.range`, `textEdit.replace`, or the deprecated
  /// `CompletionItem.range`.
  final Range? range;

  /// For `InsertReplaceEdit`: the range used while filtering/inserting.
  final Range? insertRange;

  /// For `InsertReplaceEdit`: the range replaced on accept.
  final Range? replaceRange;

  final List<MonacoTextEdit> additionalTextEdits;
  final LspCommand? command;

  /// LSP `preselect`; mapped to [CompletionItem.preselect] by
  /// [toCompletionItem].
  final bool preselect;

  /// LSP `CompletionItemTag` values (`1` deprecated).
  final List<int> tags;

  /// Opaque `CompletionItem.data` preserved for `completionItem/resolve`.
  final Object? data;

  /// LSP `CompletionItem.insertTextMode` (`1` = asIs, `2` =
  /// adjustIndentation), mapped to the suggest layer enum by
  /// [toCompletionItem]. VS Code's core completion item has no such field and
  /// Monaco's `CompletionAdapter` ignores it, so it is carried as typed
  /// metadata only.
  final CompletionItemInsertTextMode? insertTextMode;

  /// The original JSON object received from the server, if this item was
  /// parsed from a response. `completionItem/resolve` sends it back verbatim
  /// so server-side `data` and default fields survive the round trip; `null`
  /// for host-constructed items.
  final Map<String, Object?>? raw;

  /// Projection to the suggest provider type:
  ///  * `insertTextFormat: 2` (snippet) becomes
  ///    [CompletionItemInsertTextRule.insertAsSnippet] with the raw template
  ///    in [CompletionItem.insertText] (`extHostTypeConverters.ts`
  ///    `CompletionItem.to` -> `SnippetString` ->
  ///    `extHostLanguageFeatures.ts:1354-1358`);
  ///  * `additionalTextEdits` become [CompletionItem.additionalTextEdits]
  ///    (`extHostTypeConverters.ts:1364-1366`);
  ///  * the separate `InsertReplaceEdit` ranges become
  ///    [CompletionItem.range] / [CompletionItem.insertRange];
  ///  * `preselect` and `tags` (`1` = Deprecated) are preserved.
  ///  * `command` becomes the shared `MonacoCommand` (the VS Code extension
  ///    host conversion keeps id/arguments for every command:
  ///    `extHostLanguageFeatures.ts:1326-1344`,
  ///    `mainThreadLanguageFeatures.ts:582-597`), and `data` /
  ///    `insertTextMode` are carried on the typed [CompletionItem] fields.
  ///    `raw` stays on this type only (it is the JSON sent back by
  ///    `completionItem/resolve`).
  CompletionItem toCompletionItem() => CompletionItem(
    label: label,
    insertText: insertText,
    detail: detail,
    documentation: documentation,
    kind: kind,
    sortText: sortText,
    filterText: filterText,
    commitCharacters: commitCharacters,
    range: range,
    insertRange: insertRange,
    deprecated: tags.contains(1),
    preselect: preselect,
    insertTextRules: isSnippet
        ? CompletionItemInsertTextRule.insertAsSnippet
        : CompletionItemInsertTextRule.none,
    additionalTextEdits: additionalTextEdits,
    command: command == null
        ? null
        : MonacoCommand(
            id: command!.command,
            title: command!.title,
            arguments: command!.arguments,
          ),
    data: data,
    insertTextMode: insertTextMode,
  );
}

/// Reconstructs the rich [LspCompletionItem] from a suggest-layer
/// [CompletionItem] projection when the original server item is not at hand
/// (e.g. an item restored from suggest memory instead of returned by
/// [LspCompletionProvider.provideCompletionItems]).
///
/// The typed `command`, `data` and `insertTextMode` are reconstructed from the
/// suggest item; `raw` (the original server JSON) still cannot be, so a server
/// that relies on raw fields for `completionItem/resolve` needs the item
/// returned by the provider; the port keeps that identity link in an `Expando`
/// for exactly this reason.
LspCompletionItem lspCompletionItemFromCompletionItem(CompletionItem item) {
  return LspCompletionItem(
    label: item.label,
    insertText: item.insertText ?? item.label,
    kind: item.kind,
    detail: item.detail,
    documentation: item.documentation,
    isSnippet: item.insertAsSnippet,
    sortText: item.sortText,
    filterText: item.filterText,
    commitCharacters: item.commitCharacters,
    range: item.range,
    insertRange: item.insertRange,
    replaceRange: item.insertRange ?? item.range,
    additionalTextEdits: item.additionalTextEdits,
    command: item.command == null
        ? null
        : LspCommand(
            command: item.command!.id,
            title: item.command!.title,
            arguments: item.command!.arguments,
          ),
    data: item.data,
    insertTextMode: item.insertTextMode,
    preselect: item.preselect,
    tags: item.deprecated ? const <int>[1] : const <int>[],
  );
}

/// Rich completion result; see [LspCompletionItem].
class LspCompletionResult {
  const LspCompletionResult({required this.items, this.isIncomplete = false});

  final List<LspCompletionItem> items;
  final bool isIncomplete;

  /// Projection to the existing [CompletionList].
  CompletionList toCompletionList() => CompletionList(
    items: <CompletionItem>[
      for (final LspCompletionItem item in items) item.toCompletionItem(),
    ],
    isIncomplete: isIncomplete,
  );
}

/// A code action with its full workspace edit and command.
///
/// The existing [CodeAction] carries only edits for the current document (no
/// URI) and a command id (no arguments); [toCodeAction] is the projection used
/// by [LspCodeActionProvider].
class LspCodeAction {
  const LspCodeAction({
    required this.title,
    this.kind,
    this.edit,
    this.command,
    this.disabledReason,
    this.isPreferred = false,
    this.data,
    this.raw,
  });

  final String title;
  final String? kind;
  final LspWorkspaceEdit? edit;
  final LspCommand? command;

  /// `CodeAction.disabled.reason`; when non-null the existing [CodeAction] is
  /// projected as disabled with this reason.
  final String? disabledReason;

  final bool isPreferred;

  /// Opaque `CodeAction.data` preserved for `codeAction/resolve`.
  final Object? data;

  /// The original JSON object received from the server, if this action was
  /// parsed from a response. `codeAction/resolve` sends it back verbatim.
  final Map<String, Object?>? raw;

  /// Projection to the existing [CodeAction]: only [documentUri]'s text edits
  /// survive, and the command is reduced to its id. The richer fields remain
  /// available on this object.
  CodeAction toCodeAction(String? documentUri) => CodeAction(
    title: title,
    kind: kind,
    edit: edit?.textEditsForUri(documentUri) ?? const <MonacoTextEdit>[],
    disabled: disabledReason,
    isPreferred: isPreferred,
    command: command?.command,
  );
}

// ---------------------------------------------------------------------------
// Code lens
// ---------------------------------------------------------------------------

/// One LSP `CodeLens` with its `data` (unresolved) and the original JSON.
///
/// [toMonacoCodeLens] projects it to the existing [MonacoCodeLens] /
/// [MonacoCommand] types. A lens without `command` maps to a null command and
/// is resolved later through `codeLens/resolve` (when the server advertised
/// `codeLensProvider.resolveProvider: true`).
class LspCodeLens {
  const LspCodeLens({required this.range, this.command, this.data, this.raw});

  /// Monaco 1-based range.
  final Range range;

  final LspCommand? command;

  /// Opaque `CodeLens.data` echoed back to `codeLens/resolve`.
  final Object? data;

  /// Original JSON object when parsed from a response; `codeLens/resolve`
  /// sends it back verbatim.
  final Map<String, Object?>? raw;

  MonacoCodeLens toMonacoCodeLens() => MonacoCodeLens(
    range: range,
    command: command == null
        ? null
        : MonacoCommand(
            id: command!.command,
            title: command!.title,
            arguments: command!.arguments,
          ),
  );
}

// ---------------------------------------------------------------------------
// Inlay hints
// ---------------------------------------------------------------------------

/// One LSP `InlayHint` with the fields [MonacoInlayHint] cannot carry.
///
/// Note the padding default: LSP omits `paddingLeft`/`paddingRight` (meaning
/// `false`) while [MonacoInlayHint] defaults both to `true`; the converter
/// therefore always sets them explicitly from the wire values.
class LspInlayHint {
  const LspInlayHint({
    required this.position,
    required this.label,
    this.kind = InlayHintKind.other,
    this.paddingLeft = false,
    this.paddingRight = false,
    this.tooltip,
    this.textEdits = const <MonacoTextEdit>[],
    this.data,
    this.raw,
  });

  /// Monaco 1-based position.
  final Position position;

  /// Label text. For `InlayHintLabelPart[]` the part values are concatenated
  /// (part `location`/`command`/`tooltip` are not represented by
  /// [MonacoInlayHint]); the rich object keeps only the joined string.
  final String label;

  final InlayHintKind kind;
  final bool paddingLeft;
  final bool paddingRight;

  /// `string | MarkupContent` reduced to its text.
  final String? tooltip;

  /// `InlayHint.textEdits`; not represented by [MonacoInlayHint].
  final List<MonacoTextEdit> textEdits;

  /// Opaque `InlayHint.data` echoed back to `inlayHint/resolve`.
  final Object? data;

  /// Original JSON object when parsed from a response; `inlayHint/resolve`
  /// sends it back verbatim.
  final Map<String, Object?>? raw;

  MonacoInlayHint toMonacoInlayHint() => MonacoInlayHint(
    position: position,
    label: label,
    kind: kind,
    paddingLeft: paddingLeft,
    paddingRight: paddingRight,
  );
}

// ---------------------------------------------------------------------------
// Semantic tokens
// ---------------------------------------------------------------------------

/// One edit from a `SemanticTokensDelta` (`{start, deleteCount, data?}`).
///
/// [start] and [deleteCount] index the previous `data` integer array (not the
/// decoded token list); [data] is `null` for a pure deletion.
class LspSemanticTokensEdit {
  const LspSemanticTokensEdit({
    required this.start,
    required this.deleteCount,
    this.data,
  });

  final int start;
  final int deleteCount;
  final List<int>? data;
}

/// The result of a semantic-tokens request, decoded into [SemanticToken]s.
///
/// [rawData] is the flat integer array (after applying [edits] for a delta);
/// [edits] is non-empty only when the server answered with a delta. Token
/// positions are 0-based (line, UTF-16 character) per LSP and [SemanticToken],
/// so no +1 shift is applied; token types/modifiers are mapped through the
/// server's `semanticTokensProvider.legend`.
///
/// [toSemanticTokens] keeps [resultId] and [rawData]: upstream `SemanticTokens`
/// is `{ resultId?: string; data: Uint32Array }` (`languages.ts:2542`,
/// Monaco `editor.api.d.ts:8582`), and Monaco's LSP client returns that shape
/// unchanged for full and delta results (`LspSemanticTokensFeature.ts`).
class LspSemanticTokensResult {
  const LspSemanticTokensResult({
    required this.tokens,
    this.resultId,
    this.rawData = const <int>[],
    this.edits = const <LspSemanticTokensEdit>[],
  });

  final List<SemanticToken> tokens;

  /// Server `resultId`; `null` when the server omitted it (delta disabled for
  /// the next request).
  final String? resultId;

  final List<int> rawData;
  final List<LspSemanticTokensEdit> edits;

  bool get isDelta => edits.isNotEmpty;

  /// Projects to the port's [SemanticTokens].
  ///
  /// [SemanticTokens.data] stays the decoded token list; [SemanticTokens.rawData]
  /// keeps [rawData] (the delta-encoded array, already merged when the server
  /// answered with a delta) and [SemanticTokens.resultId] keeps [resultId].
  /// Callers such as `SemanticTokensService` use `resultId` for their
  /// `lastResultId` handshake and `releaseDocumentSemanticTokens`, and
  /// `rawData` is the array a `SemanticTokensEdits` response is applied to.
  SemanticTokens toSemanticTokens() =>
      SemanticTokens(data: tokens, resultId: resultId, rawData: rawData);
}

// ---------------------------------------------------------------------------
// Document color presentations
// ---------------------------------------------------------------------------

/// One LSP `ColorPresentation` (`{label, textEdit?, additionalTextEdits?}`).
///
/// The existing `language/color.dart` has no color-presentation provider
/// interface, so this adapter type is the only representation;
/// [LspDocumentColorProvider.provideColorPresentations] returns it.
class LspColorPresentation {
  const LspColorPresentation({
    required this.label,
    this.textEdit,
    this.additionalTextEdits = const <MonacoTextEdit>[],
  });

  final String label;
  final MonacoTextEdit? textEdit;
  final List<MonacoTextEdit> additionalTextEdits;
}

// ---------------------------------------------------------------------------
// Document links
// ---------------------------------------------------------------------------

/// One LSP `DocumentLink` with its `data` and original JSON.
///
/// [toMonacoDocumentLink] projects to the existing [MonacoDocumentLink], which
/// drops `data` (needed for `documentLink/resolve`).
class LspDocumentLink {
  const LspDocumentLink({
    required this.range,
    this.target,
    this.tooltip,
    this.data,
    this.raw,
  });

  final Range range;
  final String? target;
  final String? tooltip;

  /// Opaque `DocumentLink.data` echoed back to `documentLink/resolve`.
  final Object? data;

  /// Original JSON object when parsed from a response.
  final Map<String, Object?>? raw;

  MonacoDocumentLink toMonacoDocumentLink() =>
      MonacoDocumentLink(range: range, target: target, tooltip: tooltip);
}

// ---------------------------------------------------------------------------
// Pull diagnostics
// ---------------------------------------------------------------------------

/// `kind` of a `textDocument/diagnostic` report.
enum LspDocumentDiagnosticReportKind {
  full('full'),
  unchanged('unchanged');

  const LspDocumentDiagnosticReportKind(this.wire);

  final String wire;

  static LspDocumentDiagnosticReportKind fromWire(Object? value) {
    if (value is String) {
      for (final LspDocumentDiagnosticReportKind kind in values) {
        if (kind.wire == value) return kind;
      }
    }
    throw FormatException(
      'LSP DocumentDiagnosticReport.kind must be "full" or "unchanged", '
      'got $value',
    );
  }
}

/// A related document report embedded in a pull-diagnostics result
/// (`relatedDocuments[uri]`).
class LspRelatedDocumentDiagnostics {
  const LspRelatedDocumentDiagnostics({
    required this.uri,
    required this.kind,
    this.resultId,
    this.items = const <LspDiagnostic>[],
  });

  final String uri;
  final LspDocumentDiagnosticReportKind kind;
  final String? resultId;

  /// Empty for an `unchanged` report.
  final List<LspDiagnostic> items;
}

/// Parsed `textDocument/diagnostic` result (`DocumentDiagnosticReport`).
///
/// A `full` report carries [items] (0-based LSP ranges); an `unchanged` report
/// carries only [resultId]. [relatedDocuments] preserves the optional
/// `relatedDocuments` map keyed by URI.
class LspPullDiagnosticsResult {
  const LspPullDiagnosticsResult({
    required this.kind,
    this.resultId,
    this.items = const <LspDiagnostic>[],
    this.relatedDocuments = const <String, LspRelatedDocumentDiagnostics>{},
  });

  final LspDocumentDiagnosticReportKind kind;
  final String? resultId;
  final List<LspDiagnostic> items;
  final Map<String, LspRelatedDocumentDiagnostics> relatedDocuments;

  bool get isUnchanged => kind == LspDocumentDiagnosticReportKind.unchanged;
}

// ---------------------------------------------------------------------------
// Command execution
// ---------------------------------------------------------------------------

/// Outcome of [LspLanguageFeatures.executeCommand].
///
/// [kind] is the policy decision (server, local, rejected). Server commands
/// are sent via `workspace/executeCommand`; local commands go to the host's
/// [LspLanguageFeatureOptions.localCommandHandler] and never reach the server.
/// Failed server requests are reported through [error] instead of throwing, so
/// a broken command never crashes the editor (design §5.7).
class LspCommandExecution {
  const LspCommandExecution({
    required this.kind,
    required this.command,
    this.result,
    this.error,
  });

  final LspCommandKind kind;
  final String command;
  final Object? result;
  final LspFeatureException? error;

  /// Whether the policy allowed the command and it finished without error.
  /// A local command with no handler is "allowed" but has no effect.
  bool get executed => kind != LspCommandKind.rejected && error == null;

  /// Whether a `workspace/executeCommand` request was sent.
  bool get sentToServer => kind == LspCommandKind.server && error == null;
}
