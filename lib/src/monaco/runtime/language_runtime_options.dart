// Configuration for `MonacoLanguageRuntime`: workspace root, JSON schemas and
// built-in JSON options, plus the description of a language server the runtime
// should own (transport factory, root, language filter, restart policy, ...).

import '../controller/monaco_editor_controller.dart';
import '../language/marker_service.dart';
import '../languages/css/css_document_links.dart' show CssFileSystemProvider;
import '../languages/json/json.dart';
import '../lsp/lsp.dart';
import '../textbuffer/document.dart';

/// Normalises a workspace root (filesystem path or URI string) to a directory
/// URI ending in `/`, so `root.resolve('settings.json')` keeps the last path
/// segment (`file:///workspace/project/` + `settings.json` ->
/// `file:///workspace/project/settings.json`).
///
/// Returns `null` for a `null`/empty root.
Uri? normalizeWorkspaceRootUri(String? workspaceRoot) {
  if (workspaceRoot == null) return null;
  final String raw = workspaceRoot.trim();
  if (raw.isEmpty) return null;
  Uri uri;
  final Uri? parsed = Uri.tryParse(raw);
  // A single-letter "scheme" is a Windows drive letter (`C:\repo`), not a
  // URI scheme; treat it as a filesystem path.
  if (parsed != null && parsed.hasScheme && parsed.scheme.length > 1) {
    uri = parsed;
  } else {
    uri = Uri.file(raw.endsWith('/') ? raw : '$raw/');
  }
  if (!uri.path.endsWith('/')) {
    uri = uri.replace(path: '${uri.path}/');
  }
  return uri;
}

/// Options for [MonacoLanguageRuntime] (declared in
/// `monaco_language_runtime.dart`).
///
/// JSON/JSONC built-in support is enabled by default: both `json` and `jsonc`
/// modes register their providers into the runtime's
/// `MonacoLanguageServiceSet` and bind diagnostics to attached documents.
/// Language servers are attached explicitly through
/// [MonacoLanguageRuntime.addLspServer] or [MonacoLanguageRuntime.attachLspClient];
/// see [lspServers] on the runtime constructor for the declarative form.
class MonacoLanguageRuntimeOptions {
  const MonacoLanguageRuntimeOptions({
    this.workspaceRoot,
    this.schemas = const <JsonSchemaAssociation>[],
    this.enableJson = true,
    this.enableJsonc = true,
    this.jsonDiagnostics,
    this.jsoncDiagnostics,
    this.jsonFormatting,
    this.jsoncFormatting,
    this.jsonMarkerOwner,
    this.jsoncMarkerOwner,
    this.jsonPriority = 0,
    this.jsonBuiltin = true,
    this.jsoncBuiltin = true,
    this.jsonDocumentSymbolLabel,
    this.jsoncDocumentSymbolLabel,
    this.documentSymbolLabelResolver,
    this.cssPriority = 0,
    this.cssBuiltin = true,
    this.enableCssDocumentLinks = true,
    this.cssImportAliases = const <String, String>{},
    this.cssFileSystemProvider,
    this.cssWorkspaceFolders = const <String>[],
    this.lspPriority = 100,
    this.bindJsonDiagnostics = true,
    this.jsonDiagnosticsDebounce = const Duration(milliseconds: 500),
    this.uriResolver,
    this.onMarkerControllerOpened,
  });

  /// Workspace root used for:
  ///   * default document URIs (`workspaceRoot` + `documentName`);
  ///   * schema `fileMatch` resolution (via the document URI);
  ///   * the default `rootUri` sent in LSP `initialize` (a
  ///     [MonacoLspServerConfig.rootUri] overrides it).
  ///
  /// Accepts a filesystem path (`/repo`, `C:\repo`) or a URI string
  /// (`file:///repo/`). Normalised with [normalizeWorkspaceRootUri].
  final String? workspaceRoot;

  /// JSON schema associations shared by the `json` and `jsonc` modes
  /// (`JsonLanguageModeConfig.schemas`). `$schema` ids work without a document
  /// URI; `fileMatch` globs are matched against the document URI derived from
  /// [workspaceRoot] / the attach-time `documentName` or `uri`.
  final List<JsonSchemaAssociation> schemas;

  /// Register the `json` built-in mode (providers + diagnostics). Default
  /// `true`.
  final bool enableJson;

  /// Register the `jsonc` built-in mode (providers + diagnostics). Default
  /// `true`.
  final bool enableJsonc;

  /// Diagnostics options for the `json` mode; `null` uses the mode defaults
  /// (`JsonDiagnosticsOptions.json`: comments and trailing commas are errors).
  final JsonDiagnosticsOptions? jsonDiagnostics;

  /// Diagnostics options for the `jsonc` mode; `null` uses the mode defaults
  /// (`JsonDiagnosticsOptions.jsonc`: comments ignored, trailing commas warn).
  final JsonDiagnosticsOptions? jsoncDiagnostics;

  /// Formatting options for the `json` mode; `null` uses the JSON defaults
  /// (`tabSize: 4`, `insertSpaces: true`).
  ///
  /// Deviation: these are the options used by the JSON formatting providers for
  /// every request. The existing formatting provider interfaces do not receive
  /// per-request editor options, so `controller.options.tabSize` /
  /// `insertSpaces` are not forwarded automatically.
  final JsonFormattingOptions? jsonFormatting;

  /// Formatting options for the `jsonc` mode.
  final JsonFormattingOptions? jsoncFormatting;

  /// Marker owner for the `json` mode; `null` uses `builtin:json`.
  final String? jsonMarkerOwner;

  /// Marker owner for the `jsonc` mode; `null` uses `builtin:jsonc`.
  final String? jsoncMarkerOwner;

  /// Registration priority for the built-in JSON providers (design default
  /// `0`; LSP providers register at [lspPriority] = `100` and win).
  final int jsonPriority;

  /// Whether the built-in `json` providers carry the builtin selector flag
  /// (`LanguageFilter.isBuiltin`, `languageSelector.ts:20-24`).
  ///
  /// Upstream's `json-language-features` is a builtin extension, so the
  /// extension host stamps `isBuiltin: extension?.isBuiltin` into every
  /// document selector it registers (`extHostTypeConverters.ts:190-206`,
  /// `extHostLanguageFeatures.ts:2243-2245`) and equal-priority non-builtin
  /// JSON providers sort ahead of it (`languageFeatureRegistry.ts:217-223`).
  /// The runtime's in-process JSON mode stands in for that builtin extension,
  /// so the default is `true`.
  ///
  /// Upstream has no per-provider opt-out: the flag comes from extension
  /// metadata. The port exposes this host-level flag so a host reusing the
  /// mode to model a non-builtin JSON extension can pass `false`.
  final bool jsonBuiltin;

  /// Whether the built-in `jsonc` providers carry the builtin selector flag.
  /// `json` and `jsonc` come from the same upstream builtin extension
  /// (`json-language-features`), so this defaults to `true` like
  /// [jsonBuiltin].
  final bool jsoncBuiltin;

  /// Host-supplied outline label for the built-in `json` document-symbol
  /// provider, i.e. the port's `(metadata.label) || _extLabel(extension)`
  /// result of the `json-language-features` extension
  /// (`extHostLanguageFeatures.ts:2314-2319`).
  ///
  /// Upstream has no built-in labelled JSON provider: the symbols come from
  /// `vscode-json-language-server` through `vscode-languageclient`, so the
  /// label is the localized `%displayName%` of the `json-language-features`
  /// extension ("JSON Language Features" in English), which this port cannot
  /// reproduce stably on its own. `null` (default) keeps the provider
  /// label-less, so outline groups use `'Unknown Outline Provider'`; a host
  /// that knows the extension label passes it here (an empty string is kept,
  /// like `DocumentSymbolProvider.displayName` at `outlineModel.ts:204`).
  /// The label is stored on the mode's document-symbol provider and reaches
  /// the registration, exactly like `mainThreadLanguageFeatures.ts:179-185`.
  final String? jsonDocumentSymbolLabel;

  /// Host-supplied outline label for the built-in `jsonc` document-symbol
  /// provider. `json` and `jsonc` are contributed by the same upstream
  /// extension, so hosts normally pass the same label as
  /// [jsonDocumentSymbolLabel]; it is a separate field because the runtime
  /// configures two independent modes. `null` (default) keeps the provider
  /// label-less (`'Unknown Outline Provider'` fallback); an empty string is
  /// kept.
  final String? jsoncDocumentSymbolLabel;

  /// Host-supplied extension-label hook for document-symbol providers
  /// registered without a `DocumentSymbolProviderMetadata.label`, i.e. the
  /// port's `_extLabel(extension)` counterpart
  /// (`extHostLanguageFeatures.ts:2304-2310`, `displayName || name`).
  ///
  /// The port has no `IExtensionDescription`; the runtime is not tied to one
  /// extension, so the host supplies the label per provider object (for
  /// example returning "Dart Language Features" for an LSP provider that the
  /// runtime registered). The hook is installed as
  /// `DocumentSymbolService.labelResolver` on [MonacoLanguageServiceSet]; an
  /// already-configured resolver on an adopted service is kept.
  ///
  /// Resolution order follows `documentSymbolProviderLabel`:
  /// non-empty registration/metadata label, then this extension label
  /// (returned verbatim, including an empty string), then the provider's
  /// structural `displayName`, then `'Unknown Outline Provider'`.
  final String? Function(Object provider)? documentSymbolLabelResolver;

  /// Registration priority for the built-in CSS/SCSS/LESS document-link
  /// providers (design default `0`; LSP providers register at [lspPriority] =
  /// `100` and win overlapping links).
  final int cssPriority;

  /// Whether the built-in CSS/SCSS/LESS document-link providers carry the
  /// builtin selector flag (`LanguageFilter.isBuiltin`,
  /// `languageSelector.ts:20-24`).
  ///
  /// Upstream's `css-language-features` is a builtin extension, so the
  /// extension host stamps `isBuiltin: extension?.isBuiltin` into its document
  /// selectors (`extHostTypeConverters.ts:190-206`,
  /// `extHostLanguageFeatures.ts:2243-2245`); equal-priority non-builtin
  /// document-link providers sort ahead of them
  /// (`languageFeatureRegistry.ts:217-223`). The default is `true`. Upstream
  /// has no per-provider opt-out: the flag comes from extension metadata. The
  /// port exposes this host-level flag so a host reusing these providers to
  /// model a non-builtin CSS extension can pass `false`.
  final bool cssBuiltin;

  /// Register the built-in `css` / `scss` / `less` document-link providers
  /// (`CssDocumentLinkProvider` through `CssDocumentLinksRuntimeBinding`)
  /// into the runtime's `services.documentLinks` registry. Default `true`.
  ///
  /// This is the port's host wiring of VS Code CSS server
  /// `connection.onDocumentLinks` (`cssServer.ts:261-271`): each provider
  /// resolves its document URI through `MonacoLanguageRuntime.uriForModel`
  /// (`uriOf`), uses the workspace folders below for `/`-rooted references
  /// (`CssWorkspaceDocumentContext`), and runs the async
  /// `findDocumentLinks2` path (SCSS path variations, `sass:` drop,
  /// `node_modules` resolution, `importAliases`). When `false` no CSS
  /// document-link providers are registered; a host can still register
  /// `CssDocumentLinkProvider` manually.
  final bool enableCssDocumentLinks;

  /// Upstream CSS `configure({ importAliases })` settings
  /// (`vscode-css-languageservice` `LanguageSettings.importAliases`) passed to
  /// every built-in CSS/SCSS/LESS document-link service.
  ///
  /// Because `CssLanguageService` keeps its alias map at construction time,
  /// hosts change it later through `MonacoLanguageRuntime.
  /// configureCssDocumentLinks(importAliases: ...)` (which rebuilds and
  /// re-registers the link providers).
  final Map<String, String> cssImportAliases;

  /// Optional upstream CSS `fileSystemProvider`
  /// (`LanguageServiceOptions.fileSystemProvider`, `stat`-only) used by the
  /// built-in document-link services' `findDocumentLinks2` probes. `null`
  /// (default) mirrors upstream without a provider: every `fileExists` probe
  /// is false, so SCSS path variations and `node_modules` resolution are
  /// skipped. Can be replaced later through
  /// `MonacoLanguageRuntime.configureCssDocumentLinks(fileSystemProvider: ...)`
  /// or cleared with `clearFileSystemProvider: true`.
  final CssFileSystemProvider? cssFileSystemProvider;

  /// Workspace folder URIs passed to `CssWorkspaceDocumentContext` for
  /// `/`-rooted CSS reference resolution (upstream `initialize` params
  /// `workspaceFolders`, `cssServer.ts:55-85`).
  ///
  /// Entries may be directory URIs (`file:///repo/`) or filesystem paths;
  /// each is normalized with [normalizeWorkspaceRootUri] to a directory URI
  /// ending in `/`. When empty or omitted, the runtime's normalized
  /// [workspaceRoot] is used as the single workspace folder (and when no
  /// workspace root is configured there are no workspace folders).
  final List<String> cssWorkspaceFolders;

  /// Registration priority for LSP providers (design default `100`).
  final int lspPriority;

  /// Whether attached documents with language `json` / `jsonc` get automatic
  /// diagnostics (upstream `DiagnosticsAdapter`): validate on attach, debounce
  /// content changes, clear on language change / detach. When `false`, the
  /// JSON providers are still registered; hosts can call
  /// `runtime.jsonMode.publishDiagnostics(...)` themselves.
  final bool bindJsonDiagnostics;

  /// Debounce applied to JSON diagnostics after content changes (upstream
  /// default 500 ms; the initial validation on attach is immediate).
  final Duration jsonDiagnosticsDebounce;

  /// Host URI resolver, consulted before the default workspace-root /
  /// `documentName` derivation. Receives the model and the attach-time
  /// `documentName` (`null` for service calls on documents the runtime does
  /// not manage, and for multi-file marker resource naming of an unattached,
  /// unregistered document). Returning `null`/empty falls back to the default
  /// derivation.
  final String? Function(Document model, String? documentName)? uriResolver;

  /// Called when the runtime's default marker opener creates a controller for
  /// a registered, controller-less marker model (see
  /// `MonacoLanguageRuntime.registerModel`).
  ///
  /// Upstream `MarkerController.navigate` asks
  /// `ICodeEditorService.openCodeEditor` to open an editor for the marker's
  /// resource (`gotoError.ts:155-166`) and then navigates the returned
  /// editor's marker controller. The runtime has no Flutter view, so it can
  /// only create and attach the target `MonacoEditorController`; a UI host
  /// that wants the marker popup on screen uses this callback to build a
  /// `SemiCodeEditor` for [controller] (and may reveal the marker near the
  /// top of its viewport here — upstream passes
  /// `selectionRevealType: NearTop` to `openCodeEditor`, which the runtime
  /// cannot do itself). The target selection is already collapsed onto the
  /// marker start when the callback runs; the marker popup state is set
  /// right after this callback returns. Called once per created controller,
  /// never for an already-attached controller.
  final void Function(MonacoEditorController controller, MarkerData marker)?
  onMarkerControllerOpened;
}

/// Description of one LSP server owned by the runtime.
///
/// [MonacoLanguageRuntime.addLspServer] creates the [LspClient] with the
/// runtime's [MarkerService] injected (so `textDocument/publishDiagnostics`
/// lands under `lsp:<id>`) and the workspace root as the default `rootUri`,
/// builds `LspLanguageFeatures` + `LspLanguageFeatureBinding`, and tracks
/// attached documents that pass [languageIds].
class MonacoLspServerConfig {
  const MonacoLspServerConfig({
    required this.id,
    required this.createTransport,
    this.languageIds,
    this.rootUri,
    this.initializationOptions,
    this.clientName = 'semi_design_flutter',
    this.clientVersion,
    this.documentSymbolLabel,
    this.isBuiltin = false,
    this.restartPolicy = const LspRestartPolicy(),
    this.initializeTimeout = const Duration(seconds: 15),
    this.shutdownTimeout = const Duration(seconds: 2),
    this.defaultRequestTimeout = const Duration(seconds: 10),
    this.featureOptions = const LspLanguageFeatureOptions(),
    this.onDiagnostics,
    this.onShowMessage,
    this.configurationProvider,
    this.logger,
  });

  /// Stable client id; also the diagnostics owner (`lsp:<id>`). Must be unique
  /// within one runtime.
  final String id;

  /// Transport factory called by [LspClient] on start and on every reconnect.
  final Future<LspTransport> Function() createTransport;

  /// Language ids this server should see. When `null` (default), every
  /// attached document is tracked. When set, documents are tracked/untracked
  /// automatically as their controller language enters/leaves the set.
  final Set<String>? languageIds;

  /// `initialize` `rootUri`; `null` falls back to the runtime's workspace root
  /// (or `null` when no workspace root is configured).
  final Uri? rootUri;

  /// `initialize` `initializationOptions`; omitted when `null`.
  final Object? initializationOptions;

  final String clientName;
  final String? clientVersion;

  /// Outline label registered for this server's document-symbol provider:
  /// the port's `(metadata.label) || _extLabel(extension)` result
  /// (`extHostLanguageFeatures.ts:2314-2319`), stored on the registered
  /// provider by `mainThreadLanguageFeatures.ts:179-185`.
  ///
  /// LSP carries no label (neither `textDocument/documentSymbol` nor the
  /// `initialize` `documentSymbolProvider` capability), so the runtime cannot
  /// derive one: the host that owns the client supplies the label its
  /// extension would have. `null` (default) leaves
  /// `LspLanguageFeatures.documentSymbolDisplayName` / the binding's
  /// registration label unset, so outline groups use
  /// `'Unknown Outline Provider'` unless
  /// `MonacoLanguageRuntimeOptions.documentSymbolLabelResolver` resolves one;
  /// an empty string is kept (and falls through to that resolver/structural
  /// label like `'' || x`).
  final String? documentSymbolLabel;

  /// Whether the language server extension is builtin, i.e. the port's half of
  /// upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) as the
  /// extension host stamps it from `IExtensionDescription.isBuiltin`
  /// (`extHostTypeConverters.ts:190-206`, `extHostLanguageFeatures.ts:2243-2245`).
  ///
  /// An explicitly attached LSP server is not a builtin extension by default;
  /// a host embedding a builtin server (such as VS Code's builtin
  /// `json-language-features` / `css-language-features` /
  /// `html-language-features` servers) passes `true` so its providers are
  /// de-prioritised against equal-priority non-builtin providers
  /// (`languageFeatureRegistry.ts:217-223`). Forwarded to
  /// [LspLanguageFeatureBinding.isBuiltin].
  final bool isBuiltin;

  /// Reconnect policy for unexpected disconnects (default enabled with
  /// `[0.5s, 1s, 2s, 4s, 8s]`). Use `const LspRestartPolicy.disabled()` to
  /// make a disconnect move straight to `failed`.
  final LspRestartPolicy restartPolicy;

  final Duration initializeTimeout;
  final Duration shutdownTimeout;
  final Duration defaultRequestTimeout;

  /// Options for the `LspLanguageFeatures` bridge (per-request timeout,
  /// formatting options sent to the server, cancellation poll interval, ...).
  final LspLanguageFeatureOptions featureOptions;

  /// Forwarded to [LspClient.onDiagnostics]; marker binding still happens
  /// first (`lsp:<id>` in the runtime's marker service).
  final void Function(LspDocumentDiagnostics diagnostics)? onDiagnostics;

  /// Forwarded to [LspClient.onShowMessage].
  final void Function(LspShowMessage message)? onShowMessage;

  /// Forwarded to [LspClient.configurationProvider] (`workspace/configuration`).
  final Object? Function(String? section)? configurationProvider;

  /// Forwarded to [LspClient.logger].
  final void Function(String message)? logger;
}
