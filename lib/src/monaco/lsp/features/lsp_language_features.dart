// LSP → existing Dart language-provider bridge.
//
// One [LspLanguageFeatures] instance wraps a running [LspClient] and exposes
// provider objects that implement the `language/` interfaces:
//
//   completion          textDocument/completion        (+ trigger characters)
//   hover               textDocument/hover
//   definition          textDocument/definition
//   declaration         textDocument/declaration
//   implementation      textDocument/implementation
//   typeDefinition      textDocument/typeDefinition
//   references          textDocument/references
//   rename              textDocument/rename + prepareRename
//   documentSymbols     textDocument/documentSymbol
//   foldingRanges       textDocument/foldingRange
//   formatting          textDocument/formatting
//   rangeFormatting     textDocument/rangeFormatting
//   codeActions         textDocument/codeAction
//   signatureHelp       textDocument/signatureHelp
//   documentHighlight   textDocument/documentHighlight
//   selectionRange      textDocument/selectionRange
//   documentLinks       textDocument/documentLink
//   onTypeFormatting    textDocument/onTypeFormatting
//   codeLenses          textDocument/codeLens + codeLens/resolve (+ refresh)
//   inlayHints          textDocument/inlayHint + inlayHint/resolve (+ refresh)
//   semanticTokens      textDocument/semanticTokens/{full,full/delta,range}
//   documentColors      textDocument/documentColor + colorPresentation
//   linkedEditing       textDocument/linkedEditingRange
//   workspaceSymbols    workspace/symbol + workspaceSymbol/resolve
//   executeCommand      workspace/executeCommand (basic LspCommandPolicy)
//   pull diagnostics    textDocument/diagnostic
//
// Resolve methods (`completionItem/resolve`, `codeAction/resolve`,
// `codeLens/resolve`, `inlayHint/resolve`, `documentLink/resolve`,
// `workspaceSymbol/resolve`) are available on the matching providers and are
// gated on the server's `resolveProvider` flag. The new adapter types (with
// `data`/`raw` JSON) live
// in `lsp_language_types.dart`; the extended providers are in
// `lsp_extended_providers.dart` (a part of this library).
//
// Registration is separate (`lsp_language_feature_binding.dart`): the binding
// registers these providers into the existing `*Service.registry` objects only
// while the client is `running` (after `initialize` succeeded).
//
// Outcome contract of every provider method:
//  * client not running (never started, failed, restarting, stopped) → `null`;
//    no request is sent;
//  * document not tracked by the client (URI unresolved) → `null`; no request;
//  * language token already cancelled → `null`; no request;
//  * token cancelled while the request is in flight → `$/cancelRequest` is sent
//    immediately and the call resolves to `null`;
//  * server answers `-32800` (request cancelled) → `null`;
//  * document changed while the request was in flight (stale response) →
//    `null`; the result is dropped;
//  * server returns JSON `null` → `null` (except `prepareRename`, where `null`
//    means "fall back to default behaviour", also exposed as `null`);
//  * server returns an empty array → an empty result (`[]`, `CompletionList`
//    with no items, …), except hover/signatureHelp where an empty payload has
//    no content and becomes `null`;
//  * server error response, timeout, connection loss while in flight, or an
//    unconvertible response → [LspFeatureException] wrapping the cause. The
//    existing feature services catch provider exceptions, so this simply means
//    "this provider has no result" to a service.
//
// URI mapping: a [Document] has no URI, so the bridge resolves one through
// `uriResolver` (host-supplied) and then through `LspClient.documents` (the
// tracked `TextDocumentEntry` whose `document` is identical to the model).
// Untracked models therefore produce `null`. Versions are kept in sync by
// `TextDocumentSynchronizer` (`didOpen`/`didChange`); LSP position requests do
// not carry a version, so the bridge additionally captures
// `Document.getVersionId()` before the request and drops responses that arrive
// after the document changed. `documentChanges` versions in workspace edits are
// preserved on [LspWorkspaceTextEdit.version].
//
// The existing `CancellationToken` is poll-only (no listener hook), so the
// bridge polls `token.isCancelled` every [LspLanguageFeatureOptions.cancellationPollInterval]
// and forwards cancellation to `LspCancellationToken` → `$/cancelRequest`.

import 'dart:async';

import '../../language/code_action.dart';
import '../../language/code_lens.dart';
import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/document_highlight.dart';
import '../../language/document_link.dart';
import '../../language/document_range_semantic_tokens.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/inlay_hint.dart';
import '../../language/language_features.dart';
import '../../language/linked_editing.dart';
import '../../language/navigation.dart';
import '../../language/on_type_formatting.dart';
import '../../language/rename.dart';
import '../../language/selection_range.dart';
import '../../language/semantic_tokens.dart';
import '../../language/signature_help.dart';
import '../../language/workspace_symbol.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import '../lsp_cancellation.dart';
import '../lsp_client.dart';
import '../lsp_command_policy.dart';
import '../lsp_converters.dart';
import '../lsp_errors.dart';
import '../lsp_refresh.dart';
import '../text_document_registry.dart';
import 'lsp_language_converters.dart';
import 'lsp_language_types.dart';

part 'lsp_extended_providers.dart';

/// Options for [LspLanguageFeatures].
class LspLanguageFeatureOptions {
  const LspLanguageFeatureOptions({
    this.formattingOptions = const MonacoFormattingOptions(),
    this.formattingOptionsFor,
    this.requestTimeout,
    this.cancellationPollInterval = const Duration(milliseconds: 2),
    this.codeActionTriggerKind = 1,
    this.allowedLocalCommands = const <String>{},
    this.localCommandHandler,
  });

  /// Options sent with `textDocument/formatting` and
  /// `textDocument/rangeFormatting` when [formattingOptionsFor] is unset. The
  /// existing document/range formatting provider interfaces do not receive
  /// editor options per call. (`textDocument/onTypeFormatting` takes its
  /// options from the [OnTypeFormattingEditProvider] method argument.)
  final MonacoFormattingOptions formattingOptions;

  /// Per-document formatting options; when set, overrides
  /// [formattingOptions] (for example to read live editor options).
  final MonacoFormattingOptions Function(Document model)? formattingOptionsFor;

  /// Per-request timeout; `null` uses the client's `defaultRequestTimeout`.
  final Duration? requestTimeout;

  /// How often the poll-only [CancellationToken] is checked and forwarded to
  /// `$/cancelRequest`.
  final Duration cancellationPollInterval;

  /// `CodeActionTriggerKind` sent in the `textDocument/codeAction` context
  /// (`1` Invoked, `2` Automatic). The existing [CodeActionProvider] interface
  /// has no context argument.
  final int codeActionTriggerKind;

  /// Extra local editor commands that the host allows a language server to
  /// trigger, in addition to [LspCommandPolicy.defaultAllowedLocalCommands].
  /// Commands advertised in `executeCommandProvider.commands` are always sent
  /// back to the server and never executed locally.
  final Set<String> allowedLocalCommands;

  /// Host handler for policy-allowed local commands (for example
  /// `editor.action.triggerSuggest`). When `null`, local commands are allowed
  /// by policy but have no effect (they are never sent to the server).
  final FutureOr<Object?> Function(String command, List<Object?> arguments)?
  localCommandHandler;
}

/// The bridge between one [LspClient] and the repo's language-provider types.
///
/// Create it once per client; it is safe to call providers before `start()`
/// (they return `null` until the client is running) and across reconnects
/// (capabilities are re-read from the client on every call).
class LspLanguageFeatures {
  LspLanguageFeatures({
    required this.client,
    this.options = const LspLanguageFeatureOptions(),
    this.uriResolver,
    this.documentSymbolDisplayName,
  });

  final LspClient client;
  final LspLanguageFeatureOptions options;

  /// Host-supplied URI resolution; consulted before the tracked document
  /// registry. Returning `null`/empty falls back to the registry.
  final String? Function(Document model)? uriResolver;

  /// Host-supplied outline label for [documentSymbols], i.e. the port's half
  /// of upstream `DocumentSymbolProvider.displayName`
  /// (`editor/common/languages.ts:1766-1772`).
  ///
  /// Upstream's label comes from the extension flow
  /// (`extHostLanguageFeatures.ts:2314-2319`
  /// `(metadata && metadata.label) || _extLabel(extension)`), not from the LSP
  /// protocol: `textDocument/documentSymbol` and the `initialize`
  /// `documentSymbolProvider` capability carry no label, and the
  /// `vscode-languageclient` middleware only filters results. The port's
  /// [LspDocumentSymbolProvider] therefore has no label source of its own and
  /// this option stays optional:
  ///
  ///  * `null` (default): the provider exposes no `displayName`, so outline
  ///    groups registered through [LspLanguageFeatureBinding] keep the
  ///    `'Unknown Outline Provider'` fallback unless the host passes a
  ///    registration label to `LspLanguageFeatureBinding.documentSymbolLabel`;
  ///  * a string: [LspDocumentSymbolProvider.displayName] reports it (an empty
  ///    string is kept verbatim, like upstream's non-null labels).
  final String? documentSymbolDisplayName;

  /// Completion provider (also advertises server trigger characters).
  late final LspCompletionProvider completion = LspCompletionProvider(this);

  /// Hover provider.
  late final LspHoverProvider hover = LspHoverProvider(this);

  /// Go-to-definition provider.
  late final LspDefinitionProvider definition = LspDefinitionProvider(this);

  /// Go-to-declaration provider.
  late final LspDeclarationProvider declaration = LspDeclarationProvider(this);

  /// Go-to-implementation provider.
  late final LspImplementationProvider implementation =
      LspImplementationProvider(this);

  /// Go-to-type-definition provider.
  late final LspTypeDefinitionProvider typeDefinition =
      LspTypeDefinitionProvider(this);

  /// Find-references provider.
  late final LspReferencesProvider references = LspReferencesProvider(this);

  /// Rename provider (also prepares renames when the server advertises
  /// `renameProvider.prepareProvider`).
  late final LspRenameProvider rename = LspRenameProvider(this);

  /// Document-symbol provider (see [documentSymbolDisplayName] for its label).
  late final LspDocumentSymbolProvider documentSymbols =
      LspDocumentSymbolProvider(this);

  /// Folding-range provider.
  late final LspFoldingRangeProvider foldingRanges = LspFoldingRangeProvider(
    this,
  );

  /// Document-formatting provider.
  late final LspFormattingProvider formatting = LspFormattingProvider(this);

  /// Range-formatting provider.
  late final LspRangeFormattingProvider rangeFormatting =
      LspRangeFormattingProvider(this);

  /// Code-action provider.
  late final LspCodeActionProvider codeActions = LspCodeActionProvider(this);

  /// Signature-help provider.
  late final LspSignatureHelpProvider signatureHelp = LspSignatureHelpProvider(
    this,
  );

  /// Document-highlight provider.
  late final LspDocumentHighlightProvider documentHighlight =
      LspDocumentHighlightProvider(this);

  /// Selection-range provider.
  late final LspSelectionRangeProvider selectionRange =
      LspSelectionRangeProvider(this);

  /// Document-link provider.
  late final LspDocumentLinkProvider documentLinks = LspDocumentLinkProvider(
    this,
  );

  /// On-type-formatting provider.
  late final LspOnTypeFormattingProvider onTypeFormatting =
      LspOnTypeFormattingProvider(this);

  /// Code-lens provider (also resolves lenses and emits refresh events).
  late final LspCodeLensProvider codeLenses = LspCodeLensProvider(this);

  /// Inlay-hint provider (also resolves hints).
  late final LspInlayHintProvider inlayHints = LspInlayHintProvider(this);

  /// Semantic-tokens provider (full, delta and range requests).
  late final LspSemanticTokensProvider semanticTokens =
      LspSemanticTokensProvider(this);

  /// Document-color provider (also requests color presentations).
  late final LspDocumentColorProvider documentColors = LspDocumentColorProvider(
    this,
  );

  /// Linked-editing-range provider.
  late final LspLinkedEditingProvider linkedEditing = LspLinkedEditingProvider(
    this,
  );

  /// Workspace-symbol provider (also resolves symbols when the server
  /// advertises `workspaceSymbolProvider.resolveProvider: true`).
  late final LspWorkspaceSymbolProvider workspaceSymbols =
      LspWorkspaceSymbolProvider(this);

  // ---------------------------------------------------------------------------
  // Server refresh events
  // ---------------------------------------------------------------------------

  Stream<void> _refreshStream(LspServerRefreshKind kind) => client
      .onServerRefresh
      .where((LspServerRefreshKind event) => event == kind)
      .map<void>((LspServerRefreshKind _) {});

  /// Emits when the server requests `workspace/codeLens/refresh`.
  ///
  /// The client has already answered the request with `null`; hosts should
  /// re-query [codeLenses] (for example through `CodeLensService`).
  late final Stream<void> onDidChangeCodeLens = _refreshStream(
    LspServerRefreshKind.codeLens,
  );

  /// Emits when the server requests `workspace/inlayHint/refresh`.
  late final Stream<void> onDidChangeInlayHints = _refreshStream(
    LspServerRefreshKind.inlayHint,
  );

  /// Emits when the server requests `workspace/semanticTokens/refresh`.
  late final Stream<void> onDidChangeSemanticTokens = _refreshStream(
    LspServerRefreshKind.semanticTokens,
  );

  /// Emits when the server requests `workspace/diagnostic/refresh`.
  late final Stream<void> onDidChangeDiagnostics = _refreshStream(
    LspServerRefreshKind.diagnostics,
  );

  // ---------------------------------------------------------------------------
  // Document / capability mapping
  // ---------------------------------------------------------------------------

  /// Resolves the LSP URI for [model]: [uriResolver] first, then the client's
  /// tracked document registry (matching the live [Document] instance).
  ///
  /// Returns `null` when the model is not tracked, in which case providers
  /// return `null` without sending a request.
  String? uriForDocument(Document model) {
    final String? resolved = uriResolver?.call(model);
    if (resolved != null && resolved.isNotEmpty) return resolved;
    for (final TextDocumentEntry entry in client.documents.entries) {
      if (identical(entry.document, model)) return entry.uri;
    }
    return null;
  }

  /// Whether the server advertised [feature]'s capability in the last
  /// successful `initialize` and the client is currently running.
  ///
  /// A capability value of `null` or `false` means unsupported; any object
  /// (for example `{prepareProvider: true}` or `{triggerCharacters: ['.']}`)
  /// or `true` means supported.
  bool supports(LspLanguageFeature feature) {
    if (!client.isRunning) return false;
    final Map<String, Object?>? raw = client.serverCapabilities?.raw;
    if (raw == null) return false;
    final Object? capability = raw[feature.capabilityKey];
    return capability != null && capability != false;
  }

  /// Whether the server advertised `renameProvider.prepareProvider: true`.
  /// `prepareRename` returns `null` without sending a request otherwise.
  bool get supportsPrepareRename {
    if (!client.isRunning) return false;
    final Object? capability = client.serverCapabilities?.raw['renameProvider'];
    return capability is Map && capability['prepareProvider'] == true;
  }

  Map<String, Object?>? _capabilityMap(String key) {
    if (!client.isRunning) return null;
    final Object? capability = client.serverCapabilities?.raw[key];
    return capability is Map ? Map<String, Object?>.from(capability) : null;
  }

  /// Whether the server advertised `codeLensProvider.resolveProvider: true`.
  bool get supportsCodeLensResolve =>
      supports(LspLanguageFeature.codeLens) &&
      _capabilityMap('codeLensProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `inlayHintProvider.resolveProvider: true`.
  bool get supportsInlayHintResolve =>
      supports(LspLanguageFeature.inlayHint) &&
      _capabilityMap('inlayHintProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `completionProvider.resolveProvider: true`.
  bool get supportsCompletionResolve =>
      supports(LspLanguageFeature.completion) &&
      _capabilityMap('completionProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `codeActionProvider.resolveProvider: true`.
  bool get supportsCodeActionResolve =>
      supports(LspLanguageFeature.codeAction) &&
      _capabilityMap('codeActionProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `documentLinkProvider.resolveProvider:
  /// true`.
  bool get supportsDocumentLinkResolve =>
      supports(LspLanguageFeature.documentLink) &&
      _capabilityMap('documentLinkProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `workspaceSymbolProvider.resolveProvider:
  /// true` (LSP 3.17 `WorkspaceSymbolOptions`; a boolean capability advertises
  /// no resolve support).
  bool get supportsWorkspaceSymbolResolve =>
      supports(LspLanguageFeature.workspaceSymbol) &&
      _capabilityMap('workspaceSymbolProvider')?['resolveProvider'] == true;

  /// Whether the server advertised `semanticTokensProvider.full`
  /// (`true` or `{delta: true}`).
  bool get supportsSemanticTokensFull {
    if (!supports(LspLanguageFeature.semanticTokens)) return false;
    final Object? full = _capabilityMap('semanticTokensProvider')?['full'];
    return full != null && full != false;
  }

  /// Whether the server advertised `semanticTokensProvider.full.delta: true`.
  bool get supportsSemanticTokensDelta {
    if (!supportsSemanticTokensFull) return false;
    final Object? full = _capabilityMap('semanticTokensProvider')?['full'];
    return full is Map && full['delta'] == true;
  }

  /// Whether the server advertised `semanticTokensProvider.range`
  /// (`true` or an options object).
  bool get supportsSemanticTokensRange {
    if (!supports(LspLanguageFeature.semanticTokens)) return false;
    final Object? range = _capabilityMap('semanticTokensProvider')?['range'];
    return range != null && range != false;
  }

  /// Token legend from `semanticTokensProvider.legend` (empty when absent).
  SemanticTokensLegend get semanticTokensLegend =>
      lspSemanticTokensLegendFromCapabilities(client.serverCapabilities?.raw);

  /// Whether the server advertised pull diagnostics (`diagnosticProvider`).
  bool get supportsPullDiagnostics =>
      supports(LspLanguageFeature.pullDiagnostics);

  /// Commands declared in `executeCommandProvider.commands`.
  Set<String> get executeCommandCommands {
    final Object? raw = _capabilityMap('executeCommandProvider')?['commands'];
    if (raw is! List) return const <String>{};
    return <String>{
      for (final Object? command in raw)
        if (command is String && command.isNotEmpty) command,
    };
  }

  /// Command policy for the current server capabilities and
  /// [LspLanguageFeatureOptions.allowedLocalCommands].
  LspCommandPolicy get commandPolicy => LspCommandPolicy.fromCapabilities(
    client.serverCapabilities?.raw,
    localCommands: options.allowedLocalCommands,
  );

  /// `completionProvider.triggerCharacters` from the server capabilities.
  Set<String> get completionTriggerCharacters {
    final Object? capability =
        client.serverCapabilities?.raw['completionProvider'];
    if (capability is! Map) return const <String>{};
    final Object? triggerCharacters = capability['triggerCharacters'];
    if (triggerCharacters is! List) return const <String>{};
    return <String>{
      for (final Object? entry in triggerCharacters)
        if (entry is String && entry.isNotEmpty) entry,
    };
  }

  /// Trigger characters from `documentOnTypeFormattingProvider`
  /// (`firstTriggerCharacter` + `moreTriggerCharacter`).
  List<String> get onTypeFormattingTriggerCharacters {
    final Object? capability =
        client.serverCapabilities?.raw['documentOnTypeFormattingProvider'];
    if (capability is! Map) return const <String>[];
    final List<String> result = <String>[];
    final Object? first = capability['firstTriggerCharacter'];
    if (first is String && first.isNotEmpty) result.add(first);
    final Object? more = capability['moreTriggerCharacter'];
    if (more is List) {
      for (final Object? entry in more) {
        if (entry is String && entry.isNotEmpty && !result.contains(entry)) {
          result.add(entry);
        }
      }
    }
    return result;
  }

  /// Formatting options sent for [model].
  MonacoFormattingOptions formattingOptionsFor(Document model) =>
      options.formattingOptionsFor?.call(model) ?? options.formattingOptions;

  // ---------------------------------------------------------------------------
  // Request plumbing
  // ---------------------------------------------------------------------------

  /// Runs one provider request and converts its result.
  ///
  /// [decode] is called only for a non-null server result; returning `null`
  /// from it means "no result". See the file header for the full outcome
  /// contract.
  Future<T?> _send<T>({
    required LspLanguageFeature feature,
    required Document model,
    required CancellationToken token,
    required Map<String, Object?> Function(String uri) params,
    required T? Function(Object? result) decode,
    String? method,
  }) async {
    if (token.isCancelled || !client.isRunning) return null;
    final String? uri = uriForDocument(model);
    if (uri == null) return null;
    final int version = model.getVersionId();
    final String requestMethod = method ?? feature.requestMethod;

    final LspCancellationTokenSource cancellation =
        LspCancellationTokenSource();
    final Timer poll = Timer.periodic(options.cancellationPollInterval, (_) {
      if (token.isCancelled) cancellation.cancel();
    });
    final Object? result;
    try {
      result = await client.request(
        requestMethod,
        params: params(uri),
        timeout: options.requestTimeout,
        cancellationToken: cancellation.token,
      );
    } on LspRequestCancelled {
      // Local cancellation or server `-32800`: no result, not an error.
      return null;
    } on LspException catch (error) {
      throw _featureError(requestMethod, error);
    } catch (error) {
      throw _featureError(requestMethod, error);
    } finally {
      poll.cancel();
      cancellation.dispose();
    }

    if (token.isCancelled) return null;
    if (model.getVersionId() != version) return null;
    try {
      return decode(result);
    } catch (error) {
      throw _featureError(requestMethod, error);
    }
  }

  /// Runs one request that is not bound to a tracked document
  /// (`workspace/symbol`, `workspace/executeCommand`).
  ///
  /// Same lifecycle/cancellation/error contract as [_send]. When [model] is
  /// supplied, the response is dropped if the document changed while the
  /// request was in flight.
  Future<T?> _sendRaw<T>({
    required String method,
    required CancellationToken token,
    required Object? params,
    required T? Function(Object? result) decode,
    Document? model,
  }) async {
    if (token.isCancelled || !client.isRunning) return null;
    final int? version = model?.getVersionId();
    final LspCancellationTokenSource cancellation =
        LspCancellationTokenSource();
    final Timer poll = Timer.periodic(options.cancellationPollInterval, (_) {
      if (token.isCancelled) cancellation.cancel();
    });
    final Object? result;
    try {
      result = await client.request(
        method,
        params: params,
        timeout: options.requestTimeout,
        cancellationToken: cancellation.token,
      );
    } on LspRequestCancelled {
      return null;
    } on LspException catch (error) {
      throw _featureError(method, error);
    } catch (error) {
      throw _featureError(method, error);
    } finally {
      poll.cancel();
      cancellation.dispose();
    }
    if (token.isCancelled) return null;
    if (model != null && model.getVersionId() != version) return null;
    try {
      return decode(result);
    } catch (error) {
      throw _featureError(method, error);
    }
  }

  // ---------------------------------------------------------------------------
  // Pull diagnostics (`textDocument/diagnostic`)
  // ---------------------------------------------------------------------------

  /// Sends `textDocument/diagnostic` for [model].
  ///
  /// Returns `null` when the client is not running, the document is not
  /// tracked, the server did not advertise `diagnosticProvider`, or the token
  /// was cancelled; server errors/malformed payloads throw
  /// [LspFeatureException] (same contract as the providers). Pass
  /// [previousResultId] from the last `full` report to let the server answer
  /// `unchanged`.
  Future<LspPullDiagnosticsResult?> pullDiagnostics(
    Document model,
    CancellationToken token, {
    String? previousResultId,
  }) {
    if (!supportsPullDiagnostics) {
      return Future<LspPullDiagnosticsResult?>.value();
    }
    return _send<LspPullDiagnosticsResult>(
      feature: LspLanguageFeature.pullDiagnostics,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'previousResultId': ?previousResultId,
      },
      decode: lspPullDiagnosticsResultFromJson,
    );
  }

  // ---------------------------------------------------------------------------
  // Commands (`workspace/executeCommand` + local allowlist)
  // ---------------------------------------------------------------------------

  /// Executes a server-provided [command] under [commandPolicy].
  ///
  ///  * a command in `executeCommandProvider.commands` is sent via
  ///    `workspace/executeCommand` with `{command, arguments?}`;
  ///  * a command in [LspLanguageFeatureOptions.allowedLocalCommands] (or the
  ///    default local allowlist) is handed to
  ///    [LspLanguageFeatureOptions.localCommandHandler] and never reaches the
  ///    server;
  ///  * anything else is rejected without a request.
  ///
  /// Server failures are returned as [LspCommandExecution.error] instead of
  /// throwing, so a broken command never crashes the editor. Local-handler
  /// failures are reported the same way.
  Future<LspCommandExecution> executeCommand(
    String command, {
    List<Object?> arguments = const <Object?>[],
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? CancellationTokenSource().token;
    if (effectiveToken.isCancelled) {
      return LspCommandExecution(
        kind: LspCommandKind.rejected,
        command: command,
      );
    }
    final LspResolvedCommand resolved = commandPolicy.resolve(
      command,
      arguments: arguments,
    );
    if (resolved.kind == LspCommandKind.rejected) {
      return LspCommandExecution(
        kind: LspCommandKind.rejected,
        command: command,
      );
    }
    if (resolved.kind == LspCommandKind.local) {
      final FutureOr<Object?> Function(String, List<Object?>)? handler =
          options.localCommandHandler;
      if (handler == null) {
        return LspCommandExecution(
          kind: LspCommandKind.local,
          command: command,
        );
      }
      try {
        final Object? result = await handler(
          resolved.command,
          resolved.arguments,
        );
        return LspCommandExecution(
          kind: LspCommandKind.local,
          command: command,
          result: result,
        );
      } catch (error) {
        return LspCommandExecution(
          kind: LspCommandKind.local,
          command: command,
          error: _featureError('local command "$command"', error),
        );
      }
    }
    // Server command: only send when the client is running.
    if (!client.isRunning) {
      return LspCommandExecution(
        kind: LspCommandKind.rejected,
        command: command,
      );
    }
    final Map<String, Object?> params = <String, Object?>{
      'command': resolved.command,
      if (resolved.arguments.isNotEmpty) 'arguments': resolved.arguments,
    };
    try {
      final Object? result = await _sendRaw<Object?>(
        method: LspLanguageFeature.executeCommand.requestMethod,
        token: effectiveToken,
        params: params,
        decode: (Object? value) => value,
      );
      if (effectiveToken.isCancelled) {
        return LspCommandExecution(
          kind: LspCommandKind.rejected,
          command: command,
        );
      }
      return LspCommandExecution(
        kind: LspCommandKind.server,
        command: command,
        result: result,
      );
    } on LspFeatureException catch (error) {
      if (effectiveToken.isCancelled) {
        return LspCommandExecution(
          kind: LspCommandKind.rejected,
          command: command,
        );
      }
      return LspCommandExecution(
        kind: LspCommandKind.server,
        command: command,
        error: error,
      );
    }
  }
}

LspFeatureException _featureError(String method, Object cause) =>
    LspFeatureException(method: method, cause: cause);

Map<String, Object?> _textDocument(String uri) => <String, Object?>{'uri': uri};

Map<String, Object?> _textDocumentPosition(String uri, Position position) =>
    <String, Object?>{
      'textDocument': _textDocument(uri),
      'position': monacoPositionToLspPosition(position).toJson(),
    };

// ---------------------------------------------------------------------------
// Completion
// ---------------------------------------------------------------------------

/// [CompletionProvider] backed by `textDocument/completion`.
///
/// Implements [CompletionTriggerCharacterProvider] with the server's advertised
/// `triggerCharacters`. `provideCompletion` returns the richer
/// [LspCompletionResult] (snippet flag, insert/replace ranges, additional
/// edits, command); `provideCompletionItems` projects it to the existing
/// [CompletionList].
///
/// The existing interface carries no completion context, so no `context` object
/// is sent in the request (matching upstream, which only sends `context` when a
/// trigger character is present).
class LspCompletionProvider
    implements
        CompletionProvider,
        CompletionTriggerCharacterProvider,
        CompletionItemResolveProvider {
  LspCompletionProvider(this._features);

  final LspLanguageFeatures _features;

  /// Rich server items (`data`/`raw`) for the [CompletionItem] projections
  /// handed to the suggest layer, so `completionItem/resolve` can echo the
  /// original JSON back. An [Expando] is a weak identity map: items dropped
  /// from the suggest list do not keep the source JSON alive.
  final Expando<LspCompletionItem> _sourceByCompletionItem =
      Expando<LspCompletionItem>('lspCompletionItemSource');

  @override
  Set<String> get triggerCharacters => _features.completionTriggerCharacters;

  /// Whether the server advertised `completionProvider.resolveProvider`.
  bool get supportsResolve => _features.supportsCompletionResolve;

  /// `completionItem/resolve` for a previously returned rich [LspCompletionItem].
  ///
  /// Sends the item's original JSON (including `data`) and overlays the
  /// server's resolved fields on it, so resolved documentation/detail/
  /// additional edits survive even when the server echoes only a subset.
  /// Returns `null` when the client is not running, the document is not
  /// tracked, the server did not advertise resolve support, or the token was
  /// cancelled; errors/malformed responses throw [LspFeatureException].
  Future<LspCompletionItem?> resolveCompletionItemDetailed(
    Document model,
    LspCompletionItem item,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<LspCompletionItem?>.value();
    final Map<String, Object?> params = lspCompletionItemToJson(item);
    return _features._send<LspCompletionItem>(
      feature: LspLanguageFeature.completion,
      method: 'completionItem/resolve',
      model: model,
      token: token,
      params: (String _) => params,
      decode: (Object? result) => result == null
          ? null
          : lspCompletionItemFromJson(
              lspMergeResolveJson(params, result, 'CompletionItem'),
            ),
    );
  }

  /// [CompletionItemResolveProvider.resolveCompletionItem]: resolves a
  /// [CompletionItem] projection produced by [provideCompletionItems].
  ///
  /// The original [LspCompletionItem] (with its `data`/`raw` JSON) is looked
  /// up through the identity link recorded at provide time; a projection not
  /// coming from this provider falls back to reconstructing the LSP item from
  /// the port's fields. The server answer is overlaid on the original JSON
  /// (`lspMergeResolveJson`) and projected with
  /// [LspCompletionItem.toCompletionItem], which keeps snippet rules,
  /// `additionalTextEdits`, insert/replace ranges and tags.
  @override
  Future<CompletionItem?> resolveCompletionItem(
    Document model,
    CompletionItem item,
    CancellationToken token,
  ) async {
    final LspCompletionItem? resolved = await resolveCompletionItemDetailed(
      model,
      _sourceByCompletionItem[item] ??
          lspCompletionItemFromCompletionItem(item),
      token,
    );
    if (resolved == null) return null;
    final CompletionItem projected = resolved.toCompletionItem();
    _sourceByCompletionItem[projected] = resolved;
    return projected;
  }

  /// Rich completion result, or `null` when unavailable/cancelled/stale.
  Future<LspCompletionResult?> provideCompletion(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    return _features._send<LspCompletionResult>(
      feature: LspLanguageFeature.completion,
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: (Object? result) =>
          result == null ? null : lspCompletionResultFromJson(result),
    );
  }

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final LspCompletionResult? result = await provideCompletion(
      model,
      position,
      token,
    );
    if (result == null) return null;
    final List<CompletionItem> items = <CompletionItem>[];
    for (final LspCompletionItem source in result.items) {
      final CompletionItem projected = source.toCompletionItem();
      _sourceByCompletionItem[projected] = source;
      items.add(projected);
    }
    return CompletionList(items: items, isIncomplete: result.isIncomplete);
  }
}

// ---------------------------------------------------------------------------
// Hover
// ---------------------------------------------------------------------------

/// [HoverProvider] backed by `textDocument/hover`.
class LspHoverProvider implements HoverProvider {
  LspHoverProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    return _features._send<MonacoHover>(
      feature: LspLanguageFeature.hover,
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: lspHoverFromJson,
    );
  }
}

// ---------------------------------------------------------------------------
// Definition / declaration / implementation / type definition / references
// ---------------------------------------------------------------------------

Future<List<MonacoLocation>?> _provideLocations(
  LspLanguageFeatures features,
  LspLanguageFeature feature,
  Document model,
  Position position,
  CancellationToken token,
) {
  return features._send<List<MonacoLocation>>(
    feature: feature,
    model: model,
    token: token,
    params: (String uri) => _textDocumentPosition(uri, position),
    decode: lspLocationsFromJson,
  );
}

/// [DefinitionProvider] backed by `textDocument/definition`.
class LspDefinitionProvider implements DefinitionProvider {
  LspDefinitionProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) => _provideLocations(
    _features,
    LspLanguageFeature.definition,
    model,
    position,
    token,
  );
}

/// [DeclarationProvider] backed by `textDocument/declaration`.
class LspDeclarationProvider implements DeclarationProvider {
  LspDeclarationProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) => _provideLocations(
    _features,
    LspLanguageFeature.declaration,
    model,
    position,
    token,
  );
}

/// [ImplementationProvider] backed by `textDocument/implementation`.
class LspImplementationProvider implements ImplementationProvider {
  LspImplementationProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  ) => _provideLocations(
    _features,
    LspLanguageFeature.implementation,
    model,
    position,
    token,
  );
}

/// [TypeDefinitionProvider] backed by `textDocument/typeDefinition`.
class LspTypeDefinitionProvider implements TypeDefinitionProvider {
  LspTypeDefinitionProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoLocation>?> provideTypeDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) => _provideLocations(
    _features,
    LspLanguageFeature.typeDefinition,
    model,
    position,
    token,
  );
}

/// [ReferenceProvider] backed by `textDocument/references`.
class LspReferencesProvider implements ReferenceProvider {
  LspReferencesProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) {
    return _features._send<List<MonacoLocation>>(
      feature: LspLanguageFeature.references,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        ..._textDocumentPosition(uri, position),
        'context': <String, Object?>{'includeDeclaration': includeDeclaration},
      },
      decode: lspLocationsFromJson,
    );
  }
}

// ---------------------------------------------------------------------------
// Rename
// ---------------------------------------------------------------------------

/// [RenameProvider] (and [RenamePrepareProvider]) backed by
/// `textDocument/rename` / `textDocument/prepareRename`.
///
/// The existing [RenameProvider] returns `List<MonacoTextEdit>` without URIs;
/// `provideRenameEdits` therefore returns only the edits targeting the current
/// document (case-insensitive URI match). Cross-file renames must use
/// `provideRenameWorkspaceEdit`, which keeps every URI and
/// [LspWorkspaceTextEdit.version].
class LspRenameProvider implements RenameProvider, RenamePrepareProvider {
  LspRenameProvider(this._features);

  final LspLanguageFeatures _features;

  /// Rich rename result: the full [LspWorkspaceEdit] across all documents.
  Future<LspWorkspaceEdit?> provideRenameWorkspaceEdit(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) {
    return _features._send<LspWorkspaceEdit>(
      feature: LspLanguageFeature.rename,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        ..._textDocumentPosition(uri, position),
        'newName': newName,
      },
      decode: (Object? result) =>
          result == null ? null : lspWorkspaceEditFromJson(result),
    );
  }

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    final LspWorkspaceEdit? edit = await provideRenameWorkspaceEdit(
      model,
      position,
      newName,
      token,
    );
    if (edit == null) return null;
    final String? uri = _features.uriForDocument(model);
    if (uri == null) return null;
    return edit.textEditsForUri(uri);
  }

  /// `textDocument/prepareRename`.
  ///
  /// Only sent when the server advertised `renameProvider.prepareProvider:
  /// true` (upstream only defines `resolveRenameLocation` in that case);
  /// otherwise returns `null` without a request. Result mapping is documented
  /// on [lspRenamePrepareResultFromJson].
  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    if (!_features.supportsPrepareRename) {
      return Future<RenamePrepareResult?>.value();
    }
    return _features._send<RenamePrepareResult>(
      feature: LspLanguageFeature.rename,
      method: 'textDocument/prepareRename',
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: lspRenamePrepareResultFromJson,
    );
  }
}

// ---------------------------------------------------------------------------
// Document symbols / folding ranges
// ---------------------------------------------------------------------------

/// [DocumentSymbolProvider] backed by `textDocument/documentSymbol`.
///
/// Accepts both hierarchical `DocumentSymbol[]` and flat `SymbolInformation[]`
/// responses; see [lspDocumentSymbolsFromJson] for the mapping and the
/// `SymbolInformation` URI filter.
///
/// Upstream `DocumentSymbolProvider.displayName` (`common/languages.ts:1766`
/// `displayName?: string`) is read structurally by
/// `documentSymbolProviderDisplayName`; this provider exposes it from
/// [LspLanguageFeatures.documentSymbolDisplayName] and keeps it null by
/// default, because neither `textDocument/documentSymbol` nor the `initialize`
/// `documentSymbolProvider` capability carries a label (the label is assigned
/// by the extension host, see `LspLanguageFeatures.documentSymbolDisplayName`).
class LspDocumentSymbolProvider implements DocumentSymbolProvider {
  LspDocumentSymbolProvider(this._features);

  final LspLanguageFeatures _features;

  /// Upstream `DocumentSymbolProvider.displayName`; null when the host
  /// supplied no label (`LspLanguageFeatures.documentSymbolDisplayName`), in
  /// which case outline groups fall back to `'Unknown Outline Provider'`.
  String? get displayName => _features.documentSymbolDisplayName;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) {
    final String? uri = _features.uriForDocument(model);
    return _features._send<List<DocumentSymbol>>(
      feature: LspLanguageFeature.documentSymbol,
      model: model,
      token: token,
      params: (String resolvedUri) => <String, Object?>{
        'textDocument': _textDocument(resolvedUri),
      },
      decode: (Object? result) =>
          result == null ? null : lspDocumentSymbolsFromJson(result, uri: uri),
    );
  }
}

/// [FoldingRangeProvider] backed by `textDocument/foldingRange`.
class LspFoldingRangeProvider implements FoldingRangeProvider {
  LspFoldingRangeProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) {
    return _features._send<List<MonacoFoldingRange>>(
      feature: LspLanguageFeature.foldingRange,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
      },
      decode: (Object? result) =>
          result == null ? null : lspFoldingRangesFromJson(result),
    );
  }
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

/// [DocumentFormattingProvider] backed by `textDocument/formatting`.
///
/// Options come from [LspLanguageFeatureOptions.formattingOptions] /
/// [LspLanguageFeatureOptions.formattingOptionsFor] because the existing
/// provider interface does not receive editor options.
class LspFormattingProvider implements DocumentFormattingProvider {
  LspFormattingProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) {
    return _features._send<List<MonacoTextEdit>>(
      feature: LspLanguageFeature.formatting,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'options': lspFormattingOptionsToJson(
          _features.formattingOptionsFor(model),
        ),
      },
      decode: (Object? result) =>
          result == null ? null : lspTextEditsFromJson(result),
    );
  }
}

/// [DocumentRangeFormattingProvider] backed by
/// `textDocument/rangeFormatting`.
class LspRangeFormattingProvider implements DocumentRangeFormattingProvider {
  LspRangeFormattingProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    return _features._send<List<MonacoTextEdit>>(
      feature: LspLanguageFeature.rangeFormatting,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'range': monacoRangeToLspRange(range).toJson(),
        'options': lspFormattingOptionsToJson(
          _features.formattingOptionsFor(model),
        ),
      },
      decode: (Object? result) =>
          result == null ? null : lspTextEditsFromJson(result),
    );
  }
}

/// [OnTypeFormattingEditProvider] backed by `textDocument/onTypeFormatting`.
///
/// [autoFormatTriggerCharacters] comes from the server's
/// `documentOnTypeFormattingProvider` capability (`firstTriggerCharacter` +
/// `moreTriggerCharacter`). The `options` argument of
/// [provideOnTypeFormattingEdits] is forwarded as the LSP `options` object.
class LspOnTypeFormattingProvider implements OnTypeFormattingEditProvider {
  LspOnTypeFormattingProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  List<String> get autoFormatTriggerCharacters =>
      _features.onTypeFormattingTriggerCharacters;

  @override
  Future<List<MonacoTextEdit>?> provideOnTypeFormattingEdits(
    Document model,
    Position position,
    String ch,
    MonacoFormattingOptions options,
    CancellationToken token,
  ) {
    return _features._send<List<MonacoTextEdit>>(
      feature: LspLanguageFeature.onTypeFormatting,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        ..._textDocumentPosition(uri, position),
        'ch': ch,
        'options': lspFormattingOptionsToJson(options),
      },
      decode: (Object? result) =>
          result == null ? null : lspTextEditsFromJson(result),
    );
  }
}

// ---------------------------------------------------------------------------
// Code actions
// ---------------------------------------------------------------------------

/// [CodeActionProvider] backed by `textDocument/codeAction`.
///
/// The existing interface has no diagnostics/trigger context, so the request
/// sends `context: {diagnostics: [], triggerKind: 1}` (trigger kind is
/// configurable through [LspLanguageFeatureOptions.codeActionTriggerKind]).
/// `provideCodeActionsDetailed` returns the richer [LspCodeAction] list (full
/// workspace edit + command arguments); `provideCodeActions` projects it to
/// the existing [CodeAction] type (current-document edits and command id only).
/// `data` is preserved on the rich type and echoed back by [resolveCodeAction]
/// when the server advertised `codeActionProvider.resolveProvider: true`.
class LspCodeActionProvider implements CodeActionProvider {
  LspCodeActionProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `codeActionProvider.resolveProvider`.
  bool get supportsResolve => _features.supportsCodeActionResolve;

  /// `codeAction/resolve` for a previously returned [action].
  ///
  /// Sends the action's original JSON (including `data`) and overlays the
  /// server's resolved fields (edit/command) on it. Returns `null` when
  /// unavailable/cancelled/stale or when resolve is not advertised.
  Future<LspCodeAction?> resolveCodeAction(
    Document model,
    LspCodeAction action,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<LspCodeAction?>.value();
    final Map<String, Object?> params = lspCodeActionToJson(action);
    return _features._send<LspCodeAction>(
      feature: LspLanguageFeature.codeAction,
      method: 'codeAction/resolve',
      model: model,
      token: token,
      params: (String _) => params,
      decode: (Object? result) => result == null
          ? null
          : lspCodeActionFromJson(
              lspMergeResolveJson(params, result, 'CodeAction'),
            ),
    );
  }

  /// Rich code actions, or `null` when unavailable/cancelled/stale.
  Future<List<LspCodeAction>?> provideCodeActionsDetailed(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    return _features._send<List<LspCodeAction>>(
      feature: LspLanguageFeature.codeAction,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'range': monacoRangeToLspRange(range).toJson(),
        'context': <String, Object?>{
          'diagnostics': const <Object?>[],
          'triggerKind': _features.options.codeActionTriggerKind,
        },
      },
      decode: (Object? result) =>
          result == null ? null : lspCodeActionsFromJson(result),
    );
  }

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    final List<LspCodeAction>? actions = await provideCodeActionsDetailed(
      model,
      range,
      token,
    );
    if (actions == null) return null;
    final String? uri = _features.uriForDocument(model);
    return <CodeAction>[
      for (final LspCodeAction action in actions) action.toCodeAction(uri),
    ];
  }
}

// ---------------------------------------------------------------------------
// Signature help / document highlight / selection range / document links
// ---------------------------------------------------------------------------

/// [SignatureHelpProvider] backed by `textDocument/signatureHelp`.
///
/// No `context` is sent because the existing provider interface has none.
class LspSignatureHelpProvider implements SignatureHelpProvider {
  LspSignatureHelpProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    return _features._send<SignatureHelp>(
      feature: LspLanguageFeature.signatureHelp,
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: lspSignatureHelpFromJson,
    );
  }
}

/// [DocumentHighlightProvider] backed by `textDocument/documentHighlight`.
class LspDocumentHighlightProvider implements DocumentHighlightProvider {
  LspDocumentHighlightProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    return _features._send<List<DocumentHighlight>>(
      feature: LspLanguageFeature.documentHighlight,
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: (Object? result) =>
          result == null ? null : lspDocumentHighlightsFromJson(result),
    );
  }
}

/// [SelectionRangeProvider] backed by `textDocument/selectionRange`.
///
/// All requested positions are sent in one request; the response is converted
/// to one innermost-to-outermost chain per position.
class LspSelectionRangeProvider implements SelectionRangeProvider {
  LspSelectionRangeProvider(this._features);

  final LspLanguageFeatures _features;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) {
    return _features._send<List<List<SelectionRange>>>(
      feature: LspLanguageFeature.selectionRange,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'positions': <Map<String, Object?>>[
          for (final Position position in positions)
            monacoPositionToLspPosition(position).toJson(),
        ],
      },
      decode: (Object? result) =>
          result == null ? null : lspSelectionRangesFromJson(result),
    );
  }
}

/// [DocumentLinkProvider] backed by `textDocument/documentLink`.
///
/// [provideDocumentLinks] maps to the existing [MonacoDocumentLink] (which
/// drops `data`); [provideDocumentLinksDetailed] returns the rich
/// [LspDocumentLink] list and [resolveDocumentLink] sends
/// `documentLink/resolve` with the original JSON when the server advertised
/// `documentLinkProvider.resolveProvider: true`.
class LspDocumentLinkProvider implements DocumentLinkProvider {
  LspDocumentLinkProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `documentLinkProvider.resolveProvider`.
  bool get supportsResolve => _features.supportsDocumentLinkResolve;

  /// Rich links (with `data`/`raw`), or `null` when unavailable/cancelled/
  /// stale. Requires the server's `documentLinkProvider` capability.
  Future<List<LspDocumentLink>?> provideDocumentLinksDetailed(
    Document model,
    CancellationToken token,
  ) {
    if (!_features.supports(LspLanguageFeature.documentLink)) {
      return Future<List<LspDocumentLink>?>.value();
    }
    return _features._send<List<LspDocumentLink>>(
      feature: LspLanguageFeature.documentLink,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
      },
      decode: (Object? result) =>
          result == null ? null : lspDocumentLinksDetailedFromJson(result),
    );
  }

  /// `documentLink/resolve` for a previously returned [link].
  ///
  /// Sends the link's original JSON (including `data`) and overlays the
  /// server's resolved target/tooltip. Returns `null` when unavailable/
  /// cancelled/stale or when resolve is not advertised.
  Future<LspDocumentLink?> resolveDocumentLink(
    Document model,
    LspDocumentLink link,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<LspDocumentLink?>.value();
    final Map<String, Object?> params = lspDocumentLinkToJson(link);
    return _features._send<LspDocumentLink>(
      feature: LspLanguageFeature.documentLink,
      method: 'documentLink/resolve',
      model: model,
      token: token,
      params: (String _) => params,
      decode: (Object? result) => result == null
          ? null
          : lspDocumentLinkFromJson(
              lspMergeResolveJson(params, result, 'DocumentLink'),
            ),
    );
  }

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) {
    return _features._send<List<MonacoDocumentLink>>(
      feature: LspLanguageFeature.documentLink,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
      },
      decode: (Object? result) =>
          result == null ? null : lspDocumentLinksFromJson(result),
    );
  }
}
