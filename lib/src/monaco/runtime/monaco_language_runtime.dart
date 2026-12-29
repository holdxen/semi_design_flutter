// MonacoLanguageRuntime: the bridge between language features (built-in
// JSON/JSONC modes and LSP providers) and the editor controller/services.
//
// What it wires
// -------------
//   * Builds (or adopts) one `MonacoLanguageServiceSet` containing every
//     existing feature service plus the shared `MarkerService`.
//   * Creates the `json` / `jsonc` `JsonLanguageMode`s, registers their
//     providers into those services at priority 0 (JSON default-on, opt-out
//     with `enableJson` / `enableJsonc`), and binds diagnostics to attached
//     documents (initial validation, debounced content validation, clear on
//     language change / detach / dispose).
//   * Owns LSP servers (`addLspServer`) or adopts existing clients
//     (`attachLspClient`): builds `LspLanguageFeatures` +
//     `LspLanguageFeatureBinding` (priority 100), tracks/untracks attached
//     documents automatically (including language changes and optional
//     per-client `languageIds` filter), routes `publishDiagnostics` into the
//     shared `MarkerService` under `lsp:<id>`, and follows client lifecycle
//     (running -> providers registered; shutdown/failure/restart -> removed /
//     re-registered).
//   * Manages multiple controllers/models: each attached controller gets a
//     stable URI (workspace root + `documentName`, explicit `uri`, or
//     `inmemory://model/<n>`), its own JSON diagnostics binding, and its own
//     LSP document entry. `dispose()` cleans everything up.
//   * Knows models that exist without a controller too ([registerModel]): the
//     runtime equivalent of upstream `IModelService` holding text models by
//     resource URI while no editor is open. Registered models take part in
//     multi-file marker lists under their resource URI and the default marker
//     opener can create + attach a controller for them on demand (upstream
//     `MarkerController.navigate` -> `ICodeEditorService.openCodeEditor`,
//     `gotoError.ts:155-166`). The port has no editor view in this layer, so
//     the "opened" editor is a headless controller; `options.
//     onMarkerControllerOpened` lets a UI host show it / reveal NearTop.
//
// Builtin selector flag (`LanguageFilter.isBuiltin`): the JSON/JSONC modes and
// the CSS/SCSS/LESS document-link providers stand in for VS Code's builtin
// `json-language-features` / `css-language-features` extensions, so they
// register with the flag on (`options.jsonBuiltin` / `jsoncBuiltin` /
// `cssBuiltin`, default `true`). Explicitly attached LSP servers are not
// builtin extensions unless the host opts in with
// `MonacoLspServerConfig.isBuiltin` / `attachLspClient(..., isBuiltin: true)`.
// Equal-priority non-builtin providers sort ahead of builtin ones
// (`languageFeatureRegistry.ts:217-223`); priority still wins first.
//
// Controller wiring boundary
// --------------------------
// `MonacoEditorController` only accepts `formattingService`,
// `rangeFormattingService` and `markerService` at construction; the other
// services (completion, hover, document symbols, folding, selection ranges,
// document colors, navigation, ...) are standalone services called with the
// controller. `MonacoEditorController` has no post-construction setter for the
// formatting services, so:
//
//   * Preferred (one line): `final controller = runtime.createController(
//       text: ..., languageId: 'json', documentName: 'settings.json');`
//     which wires `runtime.services.formatting` / `rangeFormatting` and
//     `runtime.markerService` into the controller and attaches it. It also
//     forwards the resolved model URI (`documentUri`) and the normalised
//     workspace root (`workspaceFolder`) plus optional snippet host inputs
//     (`workspaceName`, `timezoneName`, `clock`, `random`, `readClipboardText`).
//   * Existing controller: build it with the runtime's services
//     (`formattingService: services.formatting, ...`) and call
//     `runtime.attachTo(controller)`; or call the top-level `attachTo(controller)`
//     when only diagnostics/tracking/LSP/provider services are needed
//     (`attachTo` auto-adopts the controller's existing `MarkerService`, or
//     installs the runtime's when the controller has none; formatting commands
//     then still need the controller to have been built with the runtime's
//     formatting services).
//   * UI/SemiCodeEditor: pass `runtime.services` (or the formatting/range
//     formatting/marker services) to the controller it creates and call
//     `runtime.attachTo(controller)` / `attachTo(controller, ...)`; read
//     completion/hover/symbols/folding/colors from `runtime.services` or
//     `binding.runtime.services`. For a widget-owned controller, pass the
//     runtime-resolved host inputs (`documentName`/`documentUri`/
//     `workspaceFolder`/`workspaceName`/`timezoneName`/`readClipboardText`)
//     to `SemiCodeEditor`; an existing controller keeps its constructor-time
//     host inputs when `attachTo` only resolves its binding URI.
//
// Deviations from existing services (documented in the task report too):
//   * JSON formatting options are the runtime's `jsonFormatting` /
//     `jsoncFormatting` configuration, not the live controller options
//     (`DocumentFormattingProvider` receives no options).
//   * The controller's marker navigation sees runtime markers only when it
//     uses `runtime.markerService` (guaranteed by `createController`; for an
//     existing controller `attachTo` installs it when the controller had none
//     and otherwise leaves the host's service alone).
//   * LSP diagnostics reach `MarkerService` for clients the runtime created
//     (`addLspServer`); an external client passed to `attachLspClient` must
//     have been constructed with `runtime.markerService` for the same effect.

import 'dart:math' as math;

import '../controller/clipboard.dart';
import '../controller/editor_options.dart';
import '../controller/marker_navigation.dart';
import '../controller/monaco_editor_controller.dart';
import '../controller/unusual_line_terminators.dart';
import '../commands/structural_diff_command.dart';
import '../diff/document_diff_provider_impl.dart';
import '../language/document_highlight.dart';
import '../language/language_configuration.dart';
import '../language/linked_editing.dart';
import '../language/marker_service.dart';
import '../language/rename.dart';
import '../language/structural_diff.dart';
import '../languages/css/css_document_links.dart' show CssFileSystemProvider;
import '../languages/json/json_bindings.dart';
import '../lsp/lsp.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/selection.dart';
import 'css_document_links_runtime.dart';
import 'language_runtime_options.dart';
import 'language_runtime_services.dart';
import 'lsp_runtime_bridge.dart';

/// Owns the language wiring for one or more editor controllers.
///
/// See the file header for the full wiring/ownership model. A runtime is
/// disposed with [dispose]; attached controllers are not disposed by the
/// runtime (the host still owns them), except controllers the runtime itself
/// created in the default marker opener for a registered model — those are
/// runtime-owned and disposed by [detach] / [dispose].
class MonacoLanguageRuntime {
  MonacoLanguageRuntime({
    this.options = const MonacoLanguageRuntimeOptions(),
    MonacoLanguageServiceSet? services,
    List<MonacoLspServerConfig> lspServers = const <MonacoLspServerConfig>[],
  }) : services = services ?? MonacoLanguageServiceSet(),
       _workspaceRootUri = normalizeWorkspaceRootUri(options.workspaceRoot) {
    // Upstream `_extLabel(extension)` counterpart for document-symbol
    // providers registered without a `DocumentSymbolProviderMetadata.label`.
    // The runtime owns no extension manifest, so the host supplies the hook
    // through [MonacoLanguageRuntimeOptions.documentSymbolLabelResolver]; an
    // adopted service that already has its own resolver keeps it.
    final String? Function(Object provider)? labelResolver =
        options.documentSymbolLabelResolver;
    if (labelResolver != null &&
        this.services.documentSymbols.labelResolver == null) {
      this.services.documentSymbols.labelResolver = labelResolver;
    }
    if (options.enableJson) {
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(
          languageId: 'json',
          diagnosticsOptions: options.jsonDiagnostics,
          formattingOptions: options.jsonFormatting,
          schemas: options.schemas,
          markerOwner: options.jsonMarkerOwner,
          isBuiltin: options.jsonBuiltin,
          uriResolver: _jsonUriResolver,
          languageIdResolver: _jsonLanguageIdResolver,
        ),
        markers: this.services.markerService,
      );
      _jsonMode = mode;
      // Upstream stores the resolved `(metadata.label) || _extLabel(extension)`
      // on the registered provider (`mainThreadLanguageFeatures.ts:179-185`);
      // the host-supplied label is that extension label (JSON/JSONC both come
      // from `json-language-features`). Setting `displayName` also keeps an
      // explicitly empty label verbatim instead of treating it as a missing
      // metadata label.
      if (options.jsonDocumentSymbolLabel != null) {
        mode.documentSymbolProvider.displayName =
            options.jsonDocumentSymbolLabel;
      }
      _jsonRegistration = mode.register(
        documentSymbols: this.services.documentSymbols,
        foldingRanges: this.services.foldingRanges,
        formatting: this.services.formatting,
        rangeFormatting: this.services.rangeFormatting,
        selectionRanges: this.services.selectionRange,
        documentColors: this.services.documentColors,
        completion: this.services.completion,
        hover: this.services.hover,
        priority: options.jsonPriority,
      );
    }
    if (options.enableJsonc) {
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig.jsonc(
          diagnosticsOptions: options.jsoncDiagnostics,
          formattingOptions: options.jsoncFormatting,
          schemas: options.schemas,
          markerOwner: options.jsoncMarkerOwner,
          isBuiltin: options.jsoncBuiltin,
          uriResolver: _jsonUriResolver,
          languageIdResolver: _jsonLanguageIdResolver,
        ),
        markers: this.services.markerService,
      );
      _jsoncMode = mode;
      if (options.jsoncDocumentSymbolLabel != null) {
        mode.documentSymbolProvider.displayName =
            options.jsoncDocumentSymbolLabel;
      }
      _jsoncRegistration = mode.register(
        documentSymbols: this.services.documentSymbols,
        foldingRanges: this.services.foldingRanges,
        formatting: this.services.formatting,
        rangeFormatting: this.services.rangeFormatting,
        selectionRanges: this.services.selectionRange,
        documentColors: this.services.documentColors,
        completion: this.services.completion,
        hover: this.services.hover,
        priority: options.jsonPriority,
      );
    }
    if (options.enableCssDocumentLinks) {
      _cssDocumentLinks = CssDocumentLinksRuntimeBinding(
        documentLinks: this.services.documentLinks,
        uriOf: uriForModel,
        workspaceFolders: _cssWorkspaceFolders(),
        importAliases: options.cssImportAliases,
        fileSystemProvider: options.cssFileSystemProvider,
        priority: options.cssPriority,
        isBuiltin: options.cssBuiltin,
      );
    }
    for (final MonacoLspServerConfig config in lspServers) {
      addLspServer(config);
    }
  }

  /// Runtime configuration (workspace root, schemas, JSON switches, priorities,
  /// diagnostics debounce, URI resolver).
  final MonacoLanguageRuntimeOptions options;

  /// The feature services the runtime registers providers into. Share this
  /// object with the controller (see [createController]) and the UI.
  final MonacoLanguageServiceSet services;

  final Uri? _workspaceRootUri;
  final Map<MonacoEditorController, MonacoLanguageRuntimeBinding>
  _byController = <MonacoEditorController, MonacoLanguageRuntimeBinding>{};
  final Map<Document, MonacoLanguageRuntimeBinding> _byModel =
      <Document, MonacoLanguageRuntimeBinding>{};
  final Map<String, MonacoLanguageRuntimeBinding> _byUriKey =
      <String, MonacoLanguageRuntimeBinding>{};

  /// Models that exist in the runtime's model registry without a controller
  /// (upstream `IModelService` models with no open editor). Insertion order is
  /// registration order.
  final Map<Document, _RegisteredModel> _registeredModels =
      <Document, _RegisteredModel>{};

  /// Explicit model→URI bindings for models the runtime neither attaches nor
  /// registers with [registerModel] (see [registerModelUri]).
  final Map<Document, String> _modelUris = <Document, String>{};

  /// The runtime's shared text-diff computer for
  /// `_executeStructuralDiffProvider` (the port's `IEditorWorkerService`
  /// stand-in), created with the first attached controller and disposed with
  /// the runtime.
  DocumentDiffProvider? _structuralDiffProvider;

  /// Built-in CSS/SCSS/LESS document-link providers, or `null` when
  /// `options.enableCssDocumentLinks` is `false`.
  CssDocumentLinksRuntimeBinding? _cssDocumentLinks;

  /// Controllers the runtime created in the default marker opener for a
  /// registered model. The runtime owns them: [detach] and [dispose] dispose
  /// them (host-created controllers are never disposed by the runtime).
  final Set<MonacoEditorController> _openerControllers =
      <MonacoEditorController>{};
  // Attached document -> current language id. A detached document maps to `''`
  // so an in-flight JSON validation sees a language mismatch and drops its
  // result instead of republishing markers after detach.
  final Map<Document, String> _languages = <Document, String>{};
  final List<MonacoLspClientHandle> _lspHandles = <MonacoLspClientHandle>[];
  JsonLanguageMode? _jsonMode;
  JsonLanguageMode? _jsoncMode;
  JsonLanguageModeRegistration? _jsonRegistration;
  JsonLanguageModeRegistration? _jsoncRegistration;
  int _nextDocumentId = 0;
  bool _disposed = false;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// Shared diagnostics service (JSON `builtin:*` and LSP `lsp:*` owners).
  MarkerService get markerService => services.markerService;

  /// Structural-diff provider registry (upstream
  /// `ILanguageFeaturesService.structuralDiffProvider`, reached through
  /// `runtime.services.structuralDiff` as well). The runtime does not register
  /// a provider itself; a host or extension layer calls
  /// `registerProvider` and then
  /// `structuralDiff.compute(structuralDiffTextDiffComputer(...), ...)`.
  StructuralDiffService get structuralDiff => services.structuralDiff;

  /// Built-in CSS/SCSS/LESS document-link providers registered in
  /// `services.documentLinks`, or `null` when `options.enableCssDocumentLinks`
  /// is `false`. Exposes the per-language services/providers and the
  /// [CssDocumentLinksRuntimeBinding.configure] / `dispose` hooks.
  CssDocumentLinksRuntimeBinding? get cssDocumentLinks => _cssDocumentLinks;

  /// Normalised workspace root URI, or `null` when no root is configured.
  Uri? get workspaceRootUri => _workspaceRootUri;

  /// Built-in `json` mode, or `null` when `enableJson` is `false`.
  JsonLanguageMode? get jsonMode => _jsonMode;

  /// Built-in `jsonc` mode, or `null` when `enableJsonc` is `false`.
  JsonLanguageMode? get jsoncMode => _jsoncMode;

  /// Enabled built-in JSON modes in registration order (`json`, `jsonc`).
  List<JsonLanguageMode> get jsonModes => <JsonLanguageMode>[
    ?_jsonMode,
    ?_jsoncMode,
  ];

  /// All currently attached controller bindings.
  List<MonacoLanguageRuntimeBinding> get bindings =>
      List<MonacoLanguageRuntimeBinding>.unmodifiable(_byController.values);

  /// All currently attached controllers.
  List<MonacoEditorController> get attachedControllers =>
      List<MonacoEditorController>.unmodifiable(_byController.keys);

  /// Models of all currently attached controllers.
  List<Document> get attachedModels =>
      List<Document>.unmodifiable(_byModel.keys);

  /// Attached server handles in registration order.
  List<MonacoLspClientHandle> get lspClients =>
      List<MonacoLspClientHandle>.unmodifiable(_lspHandles);

  /// The LSP client handle with [id], or `null`.
  MonacoLspClientHandle? lspClient(String id) {
    for (final MonacoLspClientHandle handle in _lspHandles) {
      if (handle.id == id) return handle;
    }
    return null;
  }

  /// Binding for [controller], or `null` when it is not attached.
  MonacoLanguageRuntimeBinding? bindingFor(MonacoEditorController controller) =>
      _byController[controller];

  /// Binding owning [model], or `null` when it is not attached.
  MonacoLanguageRuntimeBinding? bindingForModel(Document model) =>
      _byModel[model];

  /// URI assigned to [model] by this runtime, or `null` when the runtime has
  /// no URI for it.
  ///
  /// Resolution order:
  ///   1. the attached controller binding ([attachTo] / [createController]);
  ///   2. a [registerModel] registration;
  ///   3. an explicit [registerModelUri] / [setModelUri] binding;
  ///   4. `options.uriResolver` (called with a `null` document name, like
  ///      `_jsonUriResolver` and the marker resource name resolver).
  ///
  /// A disposed model has no URI: its explicit/registration mappings are
  /// dropped lazily and `null` is returned (an attached binding stays in
  /// `attachedModels` until [detach], but the disposed model no longer
  /// resolves). This is the resolver the built-in `CssDocumentLinkProvider`s
  /// use as `uriOf` (`runtime.cssDocumentLinks`); when it returns `null` the
  /// provider falls back to `file:///untitled.<languageId>` (upstream always
  /// has `document.uri`; see `CssDocumentLinkProvider`).
  String? uriForModel(Document model) {
    if (model.isDisposed) {
      _dropDisposedModelMappings(model);
      return null;
    }
    final MonacoLanguageRuntimeBinding? binding = _byModel[model];
    if (binding != null) return binding.uri;
    final _RegisteredModel? registered = _registeredModels[model];
    if (registered != null) return registered.uri;
    final String? explicit = _modelUris[model];
    if (explicit != null) return explicit;
    final String? fromResolver = options.uriResolver?.call(model, null);
    if (fromResolver != null && fromResolver.trim().isNotEmpty) {
      return fromResolver.trim();
    }
    return null;
  }

  /// URI assigned to [controller] while attached, or `null`.
  String? uriForController(MonacoEditorController controller) =>
      _byController[controller]?.uri;

  /// Documents registered with [registerModel] that still have no attached
  /// controller, in registration order.
  /// Disposed models are pruned lazily.
  List<Document> get registeredModels {
    _registeredModels.removeWhere(
      (Document model, _RegisteredModel registration) => model.isDisposed,
    );
    return List<Document>.unmodifiable(_registeredModels.keys);
  }

  /// URI assigned to [model] by [registerModel], or `null` when [model] is not
  /// registered (an attached model's URI is [uriForModel]).
  String? uriForRegisteredModel(Document model) {
    if (model.isDisposed) {
      _dropDisposedModelMappings(model);
      return null;
    }
    return _registeredModels[model]?.uri;
  }

  /// Records an explicit URI for [model] in the runtime's model→URI registry,
  /// for models the runtime neither attaches nor registers with
  /// [registerModel] (for example a `Document` used with a detached controller
  /// or a link provider).
  ///
  /// [uriForModel] consults the mapping after attached/registered assignments
  /// and before `options.uriResolver`; [attachTo] / [createController] /
  /// [registerModel] also use it when they resolve [model]'s URI (the mapping
  /// is then consumed by that binding/registration).
  ///
  /// Throws [ArgumentError] when [uri] is empty, [StateError] when the runtime
  /// is disposed, [model] is disposed, [model] is already attached to this
  /// runtime or registered with [registerModel], or another model already uses
  /// [uri] (case-insensitive, like the runtime's other URI guards).
  String registerModelUri(Document model, String uri) {
    _checkNotDisposed();
    if (model.isDisposed) {
      _dropDisposedModelMappings(model);
      throw StateError('Document model is disposed.');
    }
    final String resolvedUri = uri.trim();
    if (resolvedUri.isEmpty) {
      throw ArgumentError.value(uri, 'uri', 'must not be empty');
    }
    if (_byModel.containsKey(model)) {
      throw StateError(
        'Document model is already attached to this runtime; its URI is '
        'assigned by attachTo / createController.',
      );
    }
    if (_registeredModels.containsKey(model)) {
      throw StateError(
        'Document model is already registered with registerModel; its URI is '
        'the registration URI.',
      );
    }
    _assertUriUnused(resolvedUri, except: model);
    _modelUris[model] = resolvedUri;
    return resolvedUri;
  }

  /// Sets ([uri] non-null) or clears ([uri] `null`) the explicit model→URI
  /// binding for [model] and returns the stored URI (`null` when cleared).
  /// Convenience around [registerModelUri] / [unregisterModelUri].
  String? setModelUri(Document model, String? uri) {
    if (uri == null) {
      unregisterModelUri(model);
      return null;
    }
    return registerModelUri(model, uri);
  }

  /// Removes an explicit [registerModelUri] mapping for [model]; returns
  /// whether one was present. Attached/registered URI assignments are not
  /// affected. Safe after [dispose].
  bool unregisterModelUri(Document model) => _modelUris.remove(model) != null;

  void _assertUriUnused(String uri, {Document? except}) {
    final String uriKey = uri.toLowerCase();
    void check(String trackedUri, Document owner) {
      if (identical(owner, except)) return;
      if (trackedUri.toLowerCase() == uriKey) {
        throw StateError('URI "$uri" is already tracked by this runtime.');
      }
    }

    for (final MapEntry<Document, MonacoLanguageRuntimeBinding> entry
        in _byModel.entries) {
      check(entry.value.uri, entry.key);
    }
    for (final MapEntry<Document, _RegisteredModel> entry
        in _registeredModels.entries) {
      check(entry.value.uri, entry.key);
    }
    for (final MapEntry<Document, String> entry in _modelUris.entries) {
      check(entry.value, entry.key);
    }
  }

  void _dropDisposedModelMappings(Document model) {
    if (!model.isDisposed) return;
    _modelUris.remove(model);
    _registeredModels.remove(model);
  }

  /// Registers [model] as a runtime-known document without a controller and
  /// returns its resolved URI.
  ///
  /// This is the port's equivalent of a model existing in upstream
  /// `IModelService` while no editor is open: the model has a resource URI
  /// (and a language), is named in multi-file marker lists under that URI
  /// (`marker.resource.toString()` ordering, `markerNavigationService.ts:52-60`),
  /// and the default marker opener can create + attach a controller for it on
  /// demand (`gotoError.ts:155-166`'s `openCodeEditor`).
  ///
  /// The URI is resolved like [attachTo]'s: explicit [uri], an existing
  /// registration, an explicit [registerModelUri] mapping, `options.uriResolver`,
  /// then [documentName] (workspace root / absolute path /
  /// `inmemory://model/<name>`), else `inmemory://model/<n>`. Registered
  /// documents are *not* LSP-tracked or
  /// JSON-validated until a controller is attached (the default opener's
  /// on-demand controller attaches with the registered language, at which
  /// point both bindings are made).
  ///
  /// Re-registering the same model replaces its registration (language,
  /// [documentName]); unless an explicit [uri] is passed it keeps the already
  /// registered URI, which is the model's resource identity. Throws
  /// [StateError] when the runtime is disposed, [model] already has an
  /// attached controller, or another attached/registered document already uses
  /// the resolved URI.
  String registerModel(
    Document model, {
    String? uri,
    String? documentName,
    String languageId = 'plaintext',
  }) {
    _checkNotDisposed();
    if (_byModel.containsKey(model)) {
      throw StateError('Document model is already attached to this runtime.');
    }
    final String resolvedUri = _resolveUri(model, documentName, uri);
    final String uriKey = resolvedUri.toLowerCase();
    if (_byUriKey.containsKey(uriKey)) {
      throw StateError(
        'URI "$resolvedUri" is already tracked by this runtime.',
      );
    }
    for (final MapEntry<Document, _RegisteredModel> entry
        in _registeredModels.entries) {
      if (identical(entry.key, model)) continue;
      if (entry.value.uri.toLowerCase() == uriKey) {
        throw StateError(
          'URI "$resolvedUri" is already tracked by this runtime.',
        );
      }
    }
    _assertUriUnused(resolvedUri, except: model);
    _registeredModels[model] = _RegisteredModel(
      model: model,
      uri: resolvedUri,
      languageId: languageId,
      documentName: documentName,
    );
    // The explicit model URI (if any) is now the registration's identity.
    _modelUris.remove(model);
    return resolvedUri;
  }

  /// Removes [model]'s registration (see [registerModel]); returns whether it
  /// was registered. An attached controller is not affected. Also drops an
  /// explicit [registerModelUri] mapping for [model] (cleanup for a model that
  /// was never registered returns `false`).
  bool unregisterModel(Document model) {
    final bool removed = _registeredModels.remove(model) != null;
    _modelUris.remove(model);
    return removed;
  }

  /// Models a runtime-created multi-file marker list spans: attached models
  /// followed by registered controller-less models, deduplicated by identity.
  List<Object> _markerModels() {
    final List<Object> models = <Object>[
      ...attachedModels,
      for (final Document model in registeredModels)
        if (!_byModel.containsKey(model)) model,
    ];
    return models;
  }

  // ---------------------------------------------------------------------------
  // Controller attachment
  // ---------------------------------------------------------------------------

  /// Creates a `MonacoEditorController` wired with the runtime's formatting /
  /// range-formatting services and marker service, then attaches it.
  ///
  /// This is the one-line UI wiring for a controller the runtime should own
  /// configuration for: `editor.action.formatDocument` /
  /// `editor.action.formatSelection` use the runtime's (JSON or LSP)
  /// formatting providers, marker navigation reads the runtime's markers, and
  /// the model is tracked for JSON diagnostics and LSP document sync.
  ///
  /// `markerModelsProvider` defaults to the runtime's attached models plus
  /// models registered with [registerModel] so multi-file marker navigation
  /// (`nextInFiles`/`prevInFiles`) spans every controller attached to this
  /// runtime and every registered controller-less document. Multi-file lists
  /// are ordered by the URI assigned to each model (upstream
  /// `marker.resource.toString()` ordering). When neither
  /// `onOpenMarkerDocument` nor `onOpenMarkerEditor` is given,
  /// `onOpenMarkerEditor` defaults to the runtime's marker opener: a marker of
  /// another attached model opens that controller; a marker of a registered
  /// model without a controller creates and attaches one (a headless editor —
  /// no Flutter view; see `options.onMarkerControllerOpened`) and continues
  /// `navigate(next, multiFile)` there (upstream `gotoError.ts:149-168`); pass
  /// a custom opener to replace it, or a legacy `onOpenMarkerDocument` callback
  /// to keep the host-driven hand-off.
  ///
  /// The controller's host identity mirrors the runtime. `documentUri` is the
  /// URI [attachTo] resolves for the model (explicit [uri], a [registerModel]
  /// registration, `options.uriResolver`, or the `options.workspaceRoot` +
  /// [documentName] / `inmemory://model/<n>` fallback) and `workspaceFolder` is
  /// the normalised [workspaceRootUri], so the built-in snippet variables
  /// (`TM_FILEPATH`, `TM_DIRECTORY`, `RELATIVE_FILEPATH`, `WORKSPACE_NAME`,
  /// `WORKSPACE_FOLDER`, ...) resolve against the same workspace/document the
  /// JSON `fileMatch` schemas and LSP `rootUri` see. [workspaceName] (a
  /// multi-root `.code-workspace` name), [timezoneName]
  /// (`CURRENT_TIMEZONE_NAME`), [clock] / [random] (deterministic
  /// `CURRENT_*` / `RANDOM` / `UUID`) and [readClipboardText] (`CLIPBOARD`)
  /// are forwarded as the controller's optional host inputs.
  MonacoEditorController createController({
    String? text,
    Document? model,
    String languageId = 'plaintext',
    MonacoEditorOptions? options,
    String? documentName,
    String? uri,
    MonacoClipboard? clipboard,
    String? workspaceName,
    String? timezoneName,
    DateTime Function()? clock,
    math.Random? random,
    String? Function()? readClipboardText,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentHighlightService? documentHighlightService,
    LinkedEditingRangeService? linkedEditingRangeService,
    RenameService? renameService,
    MarkerSortOrder markerNavigationOrder = MarkerSortOrder.severity,
    Iterable<Object> Function()? markerModelsProvider,
    void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
    MarkerEditorOpener? onOpenMarkerEditor,
    UnusualLineTerminatorsConfirmationService?
    unusualLineTerminatorsConfirmationService,
    void Function(UnusualLineTerminatorsPrompt prompt)?
    onUnusualLineTerminatorsPrompt,
  }) {
    _checkNotDisposed();
    // Resolve the model URI once, exactly like `attachTo` would: the
    // controller takes its host identity at construction (there is no
    // post-construction setter), so the URI must be known before the
    // controller exists. Passing the result as `attachTo`'s explicit URI
    // keeps the binding URI and `controller.documentUri` identical and leaves
    // the `inmemory://model/<n>` counter advancing once per new model.
    //
    // A `uriResolver` callback receives the model; when the controller is
    // created from `text` alone that model does not exist yet, so the resolver
    // gets a probe document with the same text, disposed right after the
    // resolution. (The controller's own model has identical content and the
    // resolved URI is passed explicitly to `attachTo`, so the resolver runs
    // once.) An identity-based resolver cannot identify a text-created model
    // it has never seen; pass `model:` instead when it needs the real object.
    Document? probe;
    Document? resolverModel = model;
    if (resolverModel == null && this.options.uriResolver != null) {
      probe = resolverModel = Document.create(text ?? '');
    }
    final String resolvedUri;
    try {
      resolvedUri = _resolveUri(resolverModel, documentName, uri);
    } finally {
      probe?.dispose();
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      model: model,
      languageId: languageId,
      options: options,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: services.formatting,
      rangeFormattingService: services.rangeFormatting,
      documentHighlightService: documentHighlightService,
      linkedEditingRangeService: linkedEditingRangeService,
      renameService: renameService,
      documentName: documentName,
      documentUri: resolvedUri,
      workspaceFolder: _workspaceRootUri?.toString(),
      workspaceName: workspaceName,
      timezoneName: timezoneName,
      clock: clock,
      random: random,
      readClipboardText: readClipboardText,
      markerService: services.markerService,
      markerNavigationOrder: markerNavigationOrder,
      markerModelsProvider: markerModelsProvider ?? _markerModels,
      onOpenMarkerDocument: onOpenMarkerDocument,
      onOpenMarkerEditor: onOpenMarkerEditor,
      unusualLineTerminatorsConfirmationService:
          unusualLineTerminatorsConfirmationService,
      onUnusualLineTerminatorsPrompt: onUnusualLineTerminatorsPrompt,
    );
    attachTo(controller, documentName: documentName, uri: resolvedUri);
    return controller;
  }

  /// Attaches [controller]'s model to this runtime and returns its binding.
  ///
  /// Effects:
  ///   * assigns a URI (explicit [uri], then `options.uriResolver`, then
  ///     workspace root + [documentName] or the controller's document name,
  ///     else `inmemory://model/<n>`; a model with a [registerModel] entry
  ///     keeps that registration's URI);
  ///   * installs [markerService] on the controller when it has none (so
  ///     marker navigation sees JSON/LSP diagnostics) and installs the model's
  ///     URI as the marker resource name, so multi-file marker lists sort by
  ///     resource URI (`MarkerList.resourceNameProvider`);
  ///   * binds JSON/JSONC diagnostics for the current language (when enabled
  ///     and `bindJsonDiagnostics` is on);
  ///   * tracks the document in every attached LSP client that accepts its
  ///     language.
  ///
  /// Attaching a model that was registered with [registerModel] removes its
  /// controller-less registration (the binding's URI takes over).
  ///
  /// Throws [StateError] when the runtime is disposed, the controller/model is
  /// already attached, or another attached document already uses the resolved
  /// URI.
  ///
  /// A controller's host identity (`documentUri`, `workspaceFolder`,
  /// `workspaceName`, `timezoneName`, `clock`, `random`, `readClipboardText`)
  /// is fixed at construction: attaching an existing controller resolves the
  /// binding URI (available as `binding.uri`) but does not rewrite those
  /// fields. Use [createController] (or construct the controller with the
  /// host inputs) when snippet variables need the runtime's URI/workspace.
  MonacoLanguageRuntimeBinding attachTo(
    MonacoEditorController controller, {
    String? documentName,
    String? uri,
  }) {
    _checkNotDisposed();
    if (_byController.containsKey(controller)) {
      throw StateError(
        'MonacoEditorController is already attached to this runtime.',
      );
    }
    if (_byModel.containsKey(controller.model)) {
      throw StateError('Document model is already attached to this runtime.');
    }
    final String? resolvedName = documentName ?? _documentNameFor(controller);
    final String resolvedUri = _resolveUri(controller.model, resolvedName, uri);
    final String uriKey = resolvedUri.toLowerCase();
    if (_byUriKey.containsKey(uriKey)) {
      throw StateError(
        'URI "$resolvedUri" is already tracked by this runtime.',
      );
    }
    _assertUriUnused(resolvedUri, except: controller.model);
    final MonacoLanguageRuntimeBinding binding = MonacoLanguageRuntimeBinding._(
      runtime: this,
      controller: controller,
      model: controller.model,
      uri: resolvedUri,
      documentName: resolvedName,
    );
    void listener(MonacoEditorChange change) {
      if (change.language) _handleLanguageChange(binding);
    }

    binding._listener = listener;
    // Throws when the controller is disposed; do this before mutating runtime
    // state so a failed attach leaves the runtime untouched.
    controller.addListener(listener);
    try {
      if (controller.markerService == null) {
        controller.attachMarkerService(services.markerService);
        binding._installedMarkerService = true;
      }
      // `smartSelect.ts` queries every `SelectionRangeProvider` registered for
      // the model; the runtime owns the shared service, so it must also be the
      // one the controller's expand/shrink uses (otherwise LSP/JSON/CSS
      // providers never participate and only the built-in word/bracket
      // fallbacks would run).
      controller.attachSelectionRangeService(services.selectionRange);
      // Cross-resource marker navigation: resolve the controller bound to the
      // target model (upstream `openCodeEditor` + `MarkerController.get`).
      // A host-supplied opener is kept; a legacy `onOpenMarkerDocument`-only
      // host keeps its old notification-only, host-driven hand-off.
      if (controller.onOpenMarkerDocument == null) {
        controller.onOpenMarkerEditor ??= (Object model, MarkerData marker) =>
            _openMarkerEditorFor(controller, model, marker);
      }
    } catch (_) {
      controller.removeListener(listener);
      binding._listener = null;
      rethrow;
    }
    _byController[controller] = binding;
    _byModel[controller.model] = binding;
    _byUriKey[uriKey] = binding;
    _registeredModels.remove(controller.model);
    _modelUris.remove(controller.model);
    _languages[controller.model] = controller.languageId;
    // Multi-file marker lists are sorted by `resource.toString()` upstream
    // (`compareMarker`, `markerNavigationService.ts:52-60`) and `_initIdx`
    // binary-searches `model.uri.toString()` (`:122-135`). Expose the URI this
    // runtime assigned to each attached model as its marker resource name; a
    // resolver a host already installed is kept.
    controller.markerNavigationController.resourceNameProvider ??=
        _markerResourceName;
    _bindJsonDiagnostics(binding);
    _syncLspTracking(binding);
    // `structuralDiff.contribution.ts:17-40`: the handler of
    // `_executeStructuralDiffProvider` reads its services from the command's
    // `ServicesAccessor`; in the port that is this runtime (the
    // `services.structuralDiff` provider registry, the model URI registry,
    // the `DocumentDiffProvider` worker substitute and the
    // `diffEditor.maxComputationTime` reader). Install the runtime-backed
    // command like the marker service above and restore the controller's own
    // command in `_detachBinding`.
    final StructuralDiffCommand previousStructuralDiffCommand =
        controller.structuralDiffCommand;
    controller.structuralDiffCommand = StructuralDiffCommand(
      service: services.structuralDiff,
      resolveModel: _resolveStructuralDiffReference,
      textDiffComputer: structuralDiffTextDiffComputer(
        _structuralDiffProvider ??= DocumentDiffProvider(),
      ),
      maxComputationTimeSetting: () => controller.options.optionValue(
        'diffEditor.maxComputationTime',
      ),
    );
    binding._previousStructuralDiffCommand = previousStructuralDiffCommand;
    binding._installedStructuralDiffCommand = true;
    return binding;
  }

  /// `ITextModelService.createModelReference(resource)` for
  /// `_executeStructuralDiffProvider`: resolves a URI this runtime knows — an
  /// attached binding's URI or a [registerModel] registration — to a temporary
  /// reference over its model and language.
  ///
  /// The reference holds no count (the port's `Document` has none), so
  /// releasing it never touches these registries: the command cannot leak a
  /// model into or out of the runtime's model registry.
  StructuralDiffModelReference? _resolveStructuralDiffReference(Uri resource) {
    if (_disposed) return null;
    final String key = resource.toString().toLowerCase();
    final MonacoLanguageRuntimeBinding? binding = _byUriKey[key];
    if (binding != null) {
      return StructuralDiffModelReference(
        StructuralDiffModel(
          id: binding.uri,
          document: binding.model,
          languageId: binding.languageId,
        ),
      );
    }
    for (final _RegisteredModel registered in _registeredModels.values) {
      if (registered.model.isDisposed) continue;
      if (registered.uri.toLowerCase() != key) continue;
      return StructuralDiffModelReference(
        StructuralDiffModel(
          id: registered.uri,
          document: registered.model,
          languageId: registered.languageId,
        ),
      );
    }
    return null;
  }

  /// Resource name resolver for marker navigation
  /// (`MarkerResourceNameProvider`): the URI this runtime assigned to [model]
  /// (upstream `marker.resource.toString()` / `textModel.uri.toString()`).
  ///
  /// An attached model uses its binding URI; a model registered with
  /// [registerModel] uses its registration URI; any other model falls back to
  /// `options.uriResolver` (the same resolver `_jsonUriResolver` consults for
  /// documents the runtime does not manage). Null keeps the provider order.
  String? _markerResourceName(Object model) {
    final MonacoLanguageRuntimeBinding? binding = _byModel[model];
    if (binding != null) return binding.uri;
    if (model is! Document) return null;
    final _RegisteredModel? registered = _registeredModels[model];
    if (registered != null) return registered.uri;
    final String? fromResolver = options.uriResolver?.call(model, null);
    if (fromResolver != null && fromResolver.trim().isNotEmpty) {
      return fromResolver.trim();
    }
    return null;
  }

  /// Default `onOpenMarkerEditor` for controllers attached to this runtime,
  /// bound to the initiating [source] controller.
  ///
  /// Mirrors upstream `MarkerController.navigate`'s
  /// `ICodeEditorService.openCodeEditor({resource, options: {pinned: false,
  /// revealIfOpened: true, selectionRevealType: NearTop, selection: marker}},
  /// this._editor)` (`gotoError.ts:155-161`):
  ///   * an attached controller for [model] is activated: its selection is
  ///     collapsed onto [marker]'s start and its marker controller returned so
  ///     the caller can `close()` and `navigate(next, multiFile)` it;
  ///   * a model registered with [registerModel] that has no attached
  ///     controller is "opened": the runtime creates and attaches a controller
  ///     for it (same marker sort order / models provider as [source]),
  ///     collapses its selection onto [marker]'s start, calls
  ///     `options.onMarkerControllerOpened`, and returns its marker
  ///     controller. The runtime owns no Flutter view, so that host hook is how
  ///     a UI shows the opened editor; upstream's `selectionRevealType:
  ///     NearTop` is the host's to perform as well (the runtime cannot scroll
  ///     a view it does not own);
  ///   * otherwise (no attached controller, no registration — or a disposed
  ///     attached controller) returns null, leaving the hand-off to the host,
  ///     like upstream's `if (otherEditor)` being false (`gotoError.ts:163`).
  MarkerNavigationController? _openMarkerEditorFor(
    MonacoEditorController source,
    Object model,
    MarkerData marker,
  ) {
    final MonacoLanguageRuntimeBinding? binding = _byModel[model];
    MonacoEditorController? controller;
    bool created = false;
    if (binding != null && binding._attached) {
      controller = binding.controller;
    } else if (binding == null && model is Document) {
      controller = _createMarkerOpenerController(source, model);
      created = controller != null;
    }
    if (controller == null) return null;
    final Position start = marker.range.getStartPosition();
    try {
      controller.setSelections(<Selection>[Selection.collapsed(start)]);
    } on StateError {
      // The controller was disposed without detaching: no editor to activate.
      return null;
    }
    if (created) {
      options.onMarkerControllerOpened?.call(controller, marker);
    }
    return controller.markerNavigationController;
  }

  /// Creates and attaches the on-demand controller for a registered model
  /// ([registerModel]) when the default marker opener has to open an editor
  /// for it. The controller uses the registration's URI and language plus
  /// [source]'s marker sort order and models provider, so its multi-file marker
  /// list matches the source's (upstream every `MarkerController` gets its list
  /// from the shared `IMarkerNavigationService` with the global
  /// `problems.sortOrder`). It also inherits the source's host inputs
  /// (clipboard service, synchronous clipboard snapshot, workspace name,
  /// timezone, clock and RNG) so the opened headless editor resolves snippet
  /// variables like the editor that navigated to it; its URI and workspace
  /// folder come from the registration and the runtime's workspace root.
  ///
  /// Returns null when [model] is not registered (or the runtime is disposed).
  /// The controller is added to `_openerControllers`: it is runtime-owned and
  /// disposed by [detach] / [dispose].
  MonacoEditorController? _createMarkerOpenerController(
    MonacoEditorController source,
    Document model,
  ) {
    final _RegisteredModel? registered = _registeredModels[model];
    if (registered == null || _disposed) return null;
    final MonacoEditorController controller = createController(
      model: model,
      languageId: registered.languageId,
      documentName: registered.documentName,
      uri: registered.uri,
      clipboard: source.clipboard,
      workspaceName: source.workspaceName,
      timezoneName: source.timezoneName,
      clock: source.clock,
      random: source.random,
      readClipboardText: source.readClipboardText,
      markerNavigationOrder: source.markerNavigationOrder,
      markerModelsProvider: source.markerModelsProvider,
    );
    _openerControllers.add(controller);
    return controller;
  }

  /// Detaches [controller]: removes the language listener, cancels JSON
  /// diagnostics and clears their markers, sends `didClose` for the document in
  /// every LSP client tracking it (clearing `lsp:*` markers), and drops the
  /// URI mapping. Safe to call twice, after [dispose], or for an unknown
  /// controller (no-op).
  ///
  /// A controller the runtime created in the default marker opener for a
  /// registered model is runtime-owned: detaching it also disposes it. Host
  /// controllers are never disposed here.
  void detach(MonacoEditorController controller) {
    final MonacoLanguageRuntimeBinding? binding = _byController[controller];
    if (binding == null) return;
    final bool openerOwned = _openerControllers.remove(controller);
    _detachBinding(binding);
    if (openerOwned) controller.dispose();
  }

  // ---------------------------------------------------------------------------
  // LSP servers
  // ---------------------------------------------------------------------------

  /// Creates and attaches a runtime-owned LSP client from [config].
  ///
  /// The client is constructed with [markerService] so pushed diagnostics are
  /// written under `lsp:<id>`; `rootUri` defaults to [workspaceRootUri];
  /// providers register into [services] at `options.lspPriority` while the
  /// client is running. Already-attached documents passing `languageIds` are
  /// tracked immediately. Start it with [startLsp] / [MonacoLspClientHandle.start].
  ///
  /// [MonacoLspServerConfig.documentSymbolLabel] becomes the document-symbol
  /// provider's `displayName` and registration label (upstream
  /// `(metadata.label) || _extLabel(extension)`,
  /// `mainThreadLanguageFeatures.ts:179-185`); a null label falls back to
  /// [MonacoLanguageRuntimeOptions.documentSymbolLabelResolver] when set, then
  /// to `'Unknown Outline Provider'`.
  MonacoLspClientHandle addLspServer(MonacoLspServerConfig config) {
    _checkNotDisposed();
    if (lspClient(config.id) != null) {
      throw ArgumentError.value(
        config.id,
        'config.id',
        'an LSP client with this id is already attached',
      );
    }
    final LspClient client = LspClient(
      id: config.id,
      createTransport: config.createTransport,
      options: LspClientOptions(
        rootUri: config.rootUri ?? _workspaceRootUri,
        initializationOptions: config.initializationOptions,
        clientName: config.clientName,
        clientVersion: config.clientVersion,
      ),
      restartPolicy: config.restartPolicy,
      markerService: services.markerService,
      initializeTimeout: config.initializeTimeout,
      shutdownTimeout: config.shutdownTimeout,
      defaultRequestTimeout: config.defaultRequestTimeout,
      logger: config.logger,
      onDiagnostics: config.onDiagnostics,
      onShowMessage: config.onShowMessage,
      configurationProvider: config.configurationProvider,
    );
    return _attachLspClient(
      client: client,
      languageIds: config.languageIds,
      ownsClient: true,
      featureOptions: config.featureOptions,
      documentSymbolLabel: config.documentSymbolLabel,
      isBuiltin: config.isBuiltin,
    );
  }

  /// Attaches an externally created [client] to this runtime and returns its
  /// handle. The runtime does not dispose the client unless [ownsClient] is
  /// `true`.
  ///
  /// Diagnostics note: `LspClient` binds `publishDiagnostics` to the
  /// `MarkerService` passed at construction. For LSP diagnostics to reach
  /// [markerService], construct the client with `markerService: runtime.markerService`
  /// (or let [addLspServer] do it). Provider registration, document tracking
  /// and lifecycle follow the same path either way.
  ///
  /// [documentSymbolLabel] is this client's host-supplied outline label (the
  /// same value [MonacoLspServerConfig.documentSymbolLabel] carries): it
  /// becomes `LspLanguageFeatures.documentSymbolDisplayName` and the
  /// registration label. `null` leaves the provider label-less unless
  /// [MonacoLanguageRuntimeOptions.documentSymbolLabelResolver] resolves an
  /// extension label at outline time.
  ///
  /// [isBuiltin] marks the attached server's extension as builtin (the
  /// counterpart of [MonacoLspServerConfig.isBuiltin]): its providers are then
  /// de-prioritised against equal-priority non-builtin providers. The default
  /// is `false`; an explicitly attached client is not a builtin extension
  /// unless the host says so.
  MonacoLspClientHandle attachLspClient(
    LspClient client, {
    Set<String>? languageIds,
    bool ownsClient = false,
    LspLanguageFeatureOptions featureOptions =
        const LspLanguageFeatureOptions(),
    String? documentSymbolLabel,
    bool isBuiltin = false,
  }) {
    _checkNotDisposed();
    if (_lspHandles.any(
      (MonacoLspClientHandle handle) => identical(handle.client, client),
    )) {
      throw ArgumentError('LSP client "${client.id}" is already attached.');
    }
    if (lspClient(client.id) != null) {
      throw ArgumentError.value(
        client.id,
        'client.id',
        'an LSP client with this id is already attached',
      );
    }
    return _attachLspClient(
      client: client,
      languageIds: languageIds,
      ownsClient: ownsClient,
      featureOptions: featureOptions,
      documentSymbolLabel: documentSymbolLabel,
      isBuiltin: isBuiltin,
    );
  }

  /// Starts every attached LSP client, or only the one with [id].
  Future<void> startLsp({String? id}) async {
    _checkNotDisposed();
    if (id != null) {
      final MonacoLspClientHandle? handle = lspClient(id);
      if (handle == null) {
        throw ArgumentError.value(id, 'id', 'unknown LSP client id');
      }
      await handle.start();
      return;
    }
    for (final MonacoLspClientHandle handle in List<MonacoLspClientHandle>.of(
      _lspHandles,
    )) {
      await handle.start();
    }
  }

  /// Restarts the LSP client with [id] (graceful shutdown + fresh connection;
  /// tracked documents are re-opened on the new connection).
  Future<void> restartLsp(String id) async {
    _checkNotDisposed();
    final MonacoLspClientHandle? handle = lspClient(id);
    if (handle == null) {
      throw ArgumentError.value(id, 'id', 'unknown LSP client id');
    }
    await handle.restart();
  }

  /// Detaches and (when owned) disposes the LSP client with [id]; tracked
  /// documents are untracked first (`didClose` + marker cleanup).
  Future<void> removeLspClient(String id) async {
    final MonacoLspClientHandle? handle = lspClient(id);
    if (handle == null) return;
    for (final MonacoLanguageRuntimeBinding binding
        in List<MonacoLanguageRuntimeBinding>.of(_byModel.values)) {
      if (handle.hasDocument(binding.uri)) handle.untrack(binding.uri);
    }
    _lspHandles.remove(handle);
    await handle.dispose();
  }

  /// Reconfigures the built-in CSS/SCSS/LESS document-link providers
  /// (runtime-level counterpart of upstream
  /// `CssLanguageService.configure({ importAliases })` plus a replacement
  /// `fileSystemProvider`; the port rebuilds because `CssLanguageService`
  /// keeps those settings at construction time).
  ///
  /// Passing `null` leaves a setting unchanged; pass
  /// `clearFileSystemProvider: true` to drop the current file system provider.
  /// [workspaceFolders] entries are normalized with
  /// [normalizeWorkspaceRootUri] like `options.cssWorkspaceFolders`.
  ///
  /// Throws [StateError] when the runtime is disposed or when
  /// `options.enableCssDocumentLinks` is `false`.
  void configureCssDocumentLinks({
    Map<String, String>? importAliases,
    CssFileSystemProvider? fileSystemProvider,
    bool clearFileSystemProvider = false,
    List<String>? workspaceFolders,
  }) {
    _checkNotDisposed();
    final CssDocumentLinksRuntimeBinding? binding = _cssDocumentLinks;
    if (binding == null) {
      throw StateError(
        'CSS document links are disabled (enableCssDocumentLinks: false).',
      );
    }
    binding.configure(
      importAliases: importAliases,
      fileSystemProvider: fileSystemProvider,
      clearFileSystemProvider: clearFileSystemProvider,
      workspaceFolders: workspaceFolders == null
          ? null
          : _normalizeWorkspaceFolders(workspaceFolders),
    );
  }

  /// Detaches all bindings and servers, unregisters JSON/LSP/CSS
  /// document-link providers, clears the model URI registry and markers, shuts
  /// down runtime-owned LSP clients and disposes the JSON modes. Attached
  /// controllers are not disposed, except controllers the runtime itself
  /// created in the default marker opener for a registered model (which are
  /// runtime-owned and disposed here); the model registry is cleared. Calling
  /// it twice is harmless; after it the runtime must not be reused.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final MonacoLanguageRuntimeBinding binding
        in List<MonacoLanguageRuntimeBinding>.of(_byController.values)) {
      _detachBinding(binding);
    }
    final List<MonacoEditorController> openerControllers =
        List<MonacoEditorController>.of(_openerControllers);
    _openerControllers.clear();
    for (final MonacoEditorController controller in openerControllers) {
      controller.dispose();
    }
    _registeredModels.clear();
    _modelUris.clear();
    _structuralDiffProvider?.dispose();
    _structuralDiffProvider = null;
    final List<MonacoLspClientHandle> handles = List<MonacoLspClientHandle>.of(
      _lspHandles,
    );
    _lspHandles.clear();
    for (final MonacoLspClientHandle handle in handles) {
      await handle.dispose();
    }
    _jsonRegistration?.dispose();
    _jsonRegistration = null;
    _jsoncRegistration?.dispose();
    _jsoncRegistration = null;
    _jsonMode?.dispose();
    _jsoncMode?.dispose();
    _cssDocumentLinks?.dispose();
    _cssDocumentLinks = null;
    _languages.clear();
  }

  // ---------------------------------------------------------------------------
  // Internal: attachment state
  // ---------------------------------------------------------------------------

  void _checkNotDisposed() {
    if (_disposed) {
      throw StateError('MonacoLanguageRuntime has been disposed.');
    }
  }

  String? _documentNameFor(MonacoEditorController controller) {
    final String base = controller.documentBaseName;
    if (base.isEmpty || base == 'Untitled') return null;
    return base;
  }

  List<String> _normalizeWorkspaceFolders(Iterable<String> folders) {
    final List<String> normalized = <String>[];
    for (final String raw in folders) {
      final Uri? uri = normalizeWorkspaceRootUri(raw);
      if (uri != null) normalized.add(uri.toString());
    }
    return normalized;
  }

  List<String> _cssWorkspaceFolders() {
    final List<String> configured = _normalizeWorkspaceFolders(
      options.cssWorkspaceFolders,
    );
    if (configured.isNotEmpty) return configured;
    final Uri? root = _workspaceRootUri;
    return root == null ? const <String>[] : <String>[root.toString()];
  }

  String _resolveUri(
    Document? model,
    String? documentName,
    String? explicitUri,
  ) {
    final String? fixed = explicitUri?.trim();
    if (fixed != null && fixed.isNotEmpty) return fixed;
    // A model registered as existing without a controller keeps its resource
    // identity when it is attached later (upstream text models stay in
    // `IModelService` under their URI across editor open/close).
    final _RegisteredModel? registered = model == null
        ? null
        : _registeredModels[model];
    if (registered != null) return registered.uri;
    // An explicit model→URI binding (`registerModelUri` / `setModelUri`) is
    // the model's identity until it is consumed by the attach/registration
    // below.
    final String? explicit = model == null ? null : _modelUris[model];
    if (explicit != null) return explicit;
    final String? fromResolver = model == null
        ? null
        : options.uriResolver?.call(model, documentName);
    if (fromResolver != null && fromResolver.trim().isNotEmpty) {
      return fromResolver.trim();
    }
    final String? name = documentName?.trim();
    if (name != null && name.isNotEmpty) {
      final Uri? parsed = Uri.tryParse(name);
      if (parsed != null && parsed.hasScheme && parsed.scheme.length > 1) {
        return name;
      }
      final bool absolutePath =
          name.startsWith('/') ||
          name.startsWith(r'\') ||
          RegExp(r'^[A-Za-z]:[\\/]').hasMatch(name);
      if (absolutePath) return Uri.file(name).toString();
      final Uri? root = _workspaceRootUri;
      if (root != null) return root.resolve(name).toString();
      return Uri(scheme: 'inmemory', host: 'model', path: '/$name').toString();
    }
    return 'inmemory://model/${++_nextDocumentId}';
  }

  void _handleLanguageChange(MonacoLanguageRuntimeBinding binding) {
    if (!binding._attached) return;
    _languages[binding.model] = binding.controller.languageId;
    _bindJsonDiagnostics(binding);
    _syncLspTracking(binding);
  }

  void _bindJsonDiagnostics(MonacoLanguageRuntimeBinding binding) {
    final JsonLanguageMode? mode = _modeForLanguage(
      binding.controller.languageId,
    );
    if (identical(binding._boundJsonMode, mode) &&
        binding._jsonDiagnostics != null) {
      return;
    }
    if (binding._jsonDiagnostics != null) {
      binding._jsonDiagnostics!.dispose();
      binding._jsonDiagnostics = null;
      binding._boundJsonMode = null;
    }
    if (mode != null && options.bindJsonDiagnostics) {
      binding._boundJsonMode = mode;
      binding._jsonDiagnostics = mode.bindDiagnostics(
        binding.model,
        debounce: options.jsonDiagnosticsDebounce,
      );
    }
  }

  void _syncLspTracking(MonacoLanguageRuntimeBinding binding) {
    final String languageId = binding.controller.languageId;
    for (final MonacoLspClientHandle handle in List<MonacoLspClientHandle>.of(
      _lspHandles,
    )) {
      final bool shouldTrack = handle.tracksLanguage(languageId);
      final bool tracked = handle.hasDocument(binding.uri);
      if (shouldTrack && !tracked) {
        handle.track(binding.uri, languageId, binding.model);
      } else if (!shouldTrack && tracked) {
        handle.untrack(binding.uri);
      } else if (shouldTrack && tracked) {
        handle.setLanguageId(binding.uri, languageId);
      }
    }
  }

  void _detachBinding(MonacoLanguageRuntimeBinding binding) {
    if (!binding._attached) return;
    binding._attached = false;
    final void Function(MonacoEditorChange)? listener = binding._listener;
    binding._listener = null;
    if (listener != null) binding.controller.removeListener(listener);
    final JsonDocumentDiagnosticsHandle? handle = binding._jsonDiagnostics;
    binding._jsonDiagnostics = null;
    binding._boundJsonMode = null;
    handle?.dispose();
    _languages[binding.model] = '';
    for (final MonacoLspClientHandle lsp in List<MonacoLspClientHandle>.of(
      _lspHandles,
    )) {
      if (lsp.hasDocument(binding.uri)) lsp.untrack(binding.uri);
    }
    _byController.remove(binding.controller);
    _byModel.remove(binding.model);
    _byUriKey.remove(binding.uri.toLowerCase());
    if (binding._installedMarkerService) {
      binding._installedMarkerService = false;
      if (identical(binding.controller.markerService, services.markerService)) {
        try {
          binding.controller.attachMarkerService(null);
        } on StateError {
          // Controller already disposed; nothing to restore.
        }
      }
    }
    if (binding._installedStructuralDiffCommand) {
      binding._installedStructuralDiffCommand = false;
      final StructuralDiffCommand? previous =
          binding._previousStructuralDiffCommand;
      binding._previousStructuralDiffCommand = null;
      // Like the marker service, the controller keeps whatever command object
      // it had; a disposed controller simply drops the reference.
      if (previous != null) {
        binding.controller.structuralDiffCommand = previous;
      }
    }
  }

  JsonLanguageMode? _modeForLanguage(String languageId) {
    if (languageId == 'json') return _jsonMode;
    if (languageId == 'jsonc') return _jsoncMode;
    return null;
  }

  String? _jsonLanguageIdResolver(Document model) => _languages[model];

  String? _jsonUriResolver(Document model) {
    final MonacoLanguageRuntimeBinding? binding = _byModel[model];
    if (binding != null) return binding.uri;
    final String? fromResolver = options.uriResolver?.call(model, null);
    if (fromResolver != null && fromResolver.trim().isNotEmpty) {
      return fromResolver.trim();
    }
    return null;
  }

  MonacoLspClientHandle _attachLspClient({
    required LspClient client,
    required Set<String>? languageIds,
    required bool ownsClient,
    required LspLanguageFeatureOptions featureOptions,
    String? documentSymbolLabel,
    bool isBuiltin = false,
  }) {
    final LspLanguageFeatures features = LspLanguageFeatures(
      client: client,
      options: featureOptions,
      documentSymbolDisplayName: documentSymbolLabel,
    );
    final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
      features: features,
      services: services.toLspServiceSet(),
      priority: options.lspPriority,
      isBuiltin: isBuiltin,
    );
    final MonacoLspClientHandle handle = MonacoLspClientHandle(
      id: client.id,
      client: client,
      features: features,
      binding: binding,
      languageIds: languageIds == null
          ? null
          : Set<String>.unmodifiable(languageIds),
      ownsClient: ownsClient,
    );
    _lspHandles.add(handle);
    binding.attach();
    for (final MonacoLanguageRuntimeBinding document
        in List<MonacoLanguageRuntimeBinding>.of(_byModel.values)) {
      _syncLspTracking(document);
    }
    return handle;
  }
}

/// Handle returned by `MonacoLanguageRuntime.attachTo` / `attachTo`.
///
/// Owns the per-controller attachment state: URI, JSON diagnostics binding,
/// LSP tracking (through the runtime) and the language-change listener. Call
/// [detach] (or `runtime.detach(controller)`) when the controller is removed.
class MonacoLanguageRuntimeBinding {
  MonacoLanguageRuntimeBinding._({
    required this.runtime,
    required this.controller,
    required this.model,
    required this.uri,
    required this.documentName,
  });

  /// The owning runtime.
  final MonacoLanguageRuntime runtime;

  /// The attached controller. The runtime never disposes it.
  final MonacoEditorController controller;

  /// The controller's model.
  final Document model;

  /// URI assigned to this document (used for LSP tracking and schema
  /// `fileMatch` resolution).
  final String uri;

  /// Document name used to derive [uri] (`null` when unnamed).
  final String? documentName;

  bool _attached = true;
  bool _installedMarkerService = false;

  /// The controller's own `_executeStructuralDiffProvider` command, saved when
  /// [MonacoLanguageRuntime.attachTo] installs the runtime-backed one (see
  /// `_installedStructuralDiffCommand`) and restored on detach.
  StructuralDiffCommand? _previousStructuralDiffCommand;
  bool _installedStructuralDiffCommand = false;
  void Function(MonacoEditorChange)? _listener;
  JsonDocumentDiagnosticsHandle? _jsonDiagnostics;
  JsonLanguageMode? _boundJsonMode;

  /// Whether the binding is still attached.
  bool get isAttached => _attached;

  /// Current controller language id.
  String get languageId => controller.languageId;

  /// Built-in JSON/JSONC mode serving the current language, or `null` when the
  /// language is not one of the enabled JSON modes.
  JsonLanguageMode? get jsonMode => runtime._modeForLanguage(languageId);

  /// Active JSON diagnostics binding for the current language, or `null` when
  /// none is bound (`bindJsonDiagnostics: false`, non-JSON language or
  /// detached).
  JsonDocumentDiagnosticsHandle? get jsonDiagnostics => _jsonDiagnostics;

  /// Whether automatic JSON diagnostics are bound for this document.
  bool get hasJsonDiagnostics => _jsonDiagnostics != null;

  /// Result future of the immediate validation started when the current JSON
  /// diagnostics binding was created (upstream validates on model add), or
  /// `null` when no binding is active.
  Future<JsonDiagnosticsPublishResult>? get initialJsonValidation =>
      _jsonDiagnostics?.initialValidation;

  /// Whether any attached LSP client is tracking [uri].
  bool get isLspTracked =>
      runtime._lspHandles.any((MonacoLspClientHandle h) => h.hasDocument(uri));

  /// Ids of the attached LSP clients currently tracking [uri].
  List<String> get lspClientIdsTracking => <String>[
    for (final MonacoLspClientHandle h in runtime._lspHandles)
      if (h.hasDocument(uri)) h.id,
  ];

  /// Runs JSON validation now (cancelling the pending debounce/in-flight
  /// request) and publishes the result to the runtime's `MarkerService`.
  ///
  /// Throws [StateError] when detached or when no JSON diagnostics binding is
  /// active for the current language.
  Future<JsonDiagnosticsPublishResult> validateJsonNow() async {
    if (!_attached) {
      throw StateError('MonacoLanguageRuntimeBinding is detached.');
    }
    final JsonDocumentDiagnosticsHandle? handle = _jsonDiagnostics;
    if (handle == null) {
      throw StateError(
        'No JSON diagnostics are bound for language "$languageId".',
      );
    }
    return handle.validateNow();
  }

  /// Starts all LSP clients attached to [runtime] (convenience for the
  /// `attachTo(controller, lspServers: ...)` one-liner).
  Future<void> startLsp() => runtime.startLsp();

  /// Detaches this binding (same as `runtime.detach(controller)`). Idempotent.
  void detach() => runtime.detach(controller);
}

/// One-line runtime wiring for an existing controller:
///
/// ```dart
/// // Built-in JSON/JSONC only:
/// final binding = attachTo(controller, workspaceRoot: '/repo');
/// // With a language server:
/// final binding = attachTo(
///   controller,
///   lspServers: [MonacoLspServerConfig(id: 'dart', createTransport: ...)],
/// );
/// await binding.startLsp();
/// ```
///
/// Creates a `MonacoLanguageRuntime` and attaches [controller] to it. The
/// runtime adopts the controller's existing `MarkerService` (so marker
/// navigation sees JSON/LSP markers), or creates and installs one when the
/// controller has none. For `editor.action.formatDocument` /
/// `editor.action.formatSelection` to use the runtime's providers, construct
/// the controller with `runtime.services` (or use
/// `MonacoLanguageRuntime.createController`).
///
/// The returned binding exposes `binding.runtime` (and its `services`). Dispose
/// the runtime with `binding.runtime.dispose()` when done.
MonacoLanguageRuntimeBinding attachTo(
  MonacoEditorController controller, {
  MonacoLanguageRuntimeOptions options = const MonacoLanguageRuntimeOptions(),
  MonacoLanguageServiceSet? services,
  List<MonacoLspServerConfig> lspServers = const <MonacoLspServerConfig>[],
  String? documentName,
  String? uri,
}) {
  final MarkerService? existingMarkerService = controller.markerService;
  final MonacoLanguageServiceSet resolvedServices =
      services ??
      (existingMarkerService != null
          ? MonacoLanguageServiceSet(markerService: existingMarkerService)
          : MonacoLanguageServiceSet());
  final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
    options: options,
    services: resolvedServices,
    lspServers: lspServers,
  );
  return runtime.attachTo(controller, documentName: documentName, uri: uri);
}

/// A document the runtime knows by resource URI without an attached controller
/// (see [MonacoLanguageRuntime.registerModel]): the port's equivalent of an
/// upstream `IModelService` model that no editor currently shows.
class _RegisteredModel {
  const _RegisteredModel({
    required this.model,
    required this.uri,
    required this.languageId,
    required this.documentName,
  });

  final Document model;

  /// Resolved resource URI (`marker.resource.toString()` upstream).
  final String uri;

  /// Language the on-demand controller is created with (JSON diagnostics and
  /// LSP tracking bind to it when that controller attaches).
  final String languageId;

  /// Document name passed to the on-demand controller (`null` when the URI was
  /// given explicitly or by `uriResolver`).
  final String? documentName;
}
