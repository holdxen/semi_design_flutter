// JsonLanguageMode: the registerable JSON/JSONC built-in language mode.
//
// This is the integration layer above the pure JSON core and the provider
// adapters in `json_provider_bindings.dart`:
//
//   * configuration (`JsonLanguageModeConfig`) for language id (`json`/`jsonc`),
//     diagnostics/formatting options, schema associations, marker owner,
//     symbol/folding limits, URI resolution and executor policy;
//   * request methods on a real `Document` (validate, format, range format,
//     document symbols, folding, selection ranges, colors, completion, hover)
//     that carry the
//     document version and dispatch through an injectable `JsonLanguageExecutor`
//     (see `json_executor.dart`; the default is synchronous/in-process);
//   * `register(...)` / `JsonLanguageModeRegistration.dispose()` to add/remove
//     the JSON providers from the package's existing feature registries
//     (`DocumentSymbolService`, `FoldingRangeService`, `DocumentFormattingService`,
//     `DocumentRangeFormattingService`, `SelectionRangeService`,
//     `DocumentColorService`, `CompletionService`, `HoverService`) without
//     modifying those services;
//   * diagnostics publication to `MarkerService` under `builtin:json` /
//     `builtin:jsonc` (or an explicit owner), with version/supersession guards
//     and a debounced content-listener binding mirroring upstream
//     `DiagnosticsAdapter` (500 ms default, immediate validation on bind,
//     clear markers on dispose). `publishDiagnostics` also accepts an optional
//     `languageIdResolver` so a document that switched language is skipped and
//     its old markers are cleared;
//   * `registerLanguageConfiguration(...)` wrapping the existing
//     `registerJsonLanguageConfigurations` metadata helper.
//
// Not implemented here (see the WP8-D report / design doc): a real isolate or
// worker transport (`json_executor.dart` provides the injectable seam and says
// what is missing), on-type formatting, controller wiring and UI. Host schema
// loading (relative/remote `$schema` and external `fileMatch` associations) is
// enabled by supplying `schemaRequestService` / `relativePathResolver` on
// `config.diagnosticsOptions` (or an injected `JsonLanguageService`): the
// executor path awaits `JsonLanguageService.validateAsync`/`completeAsync`/
// `hoverAsync`/`documentColorsAsync`, so `validate`, `publishDiagnostics`,
// completion, hover and colors all use it; `JsonDiagnosticsPublisher.validate`
// remains the synchronous local-only path. Transitive remote `$ref` loading
// is included in that async resolution (each remote schema's relative refs
// resolve against its own handle URI, shared cache/reset dependencies); bundled
// json-schema.org draft-04/draft-07 meta-schema bodies resolve locally without
// a host request (see `json_schema.dart` / `bundled_meta_schemas.dart`).
// Schema validation diagnostics are a focused subset in
// `json_schema_validation.dart`; this mode resolves the document URI for
// `fileMatch` associations like it does for completion/hover/colors.
// `Document` has no URI or language id, so URI and current-language information
// come from the caller (`config.uri`/`uriResolver`, `languageIdResolver`).

import 'dart:async';

import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/language_configuration.dart';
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
import 'json_language_metadata.dart';
import 'json_language_service.dart';
import 'json_provider_bindings.dart';
import 'json_selection_ranges.dart';

/// Configuration for one [JsonLanguageMode].
///
/// The defaults describe the plain `json` mode. Use [JsonLanguageModeConfig.jsonc]
/// for the VS Code `jsonc` defaults (comments ignored, trailing commas warning).
class JsonLanguageModeConfig {
  const JsonLanguageModeConfig({
    this.languageId = 'json',
    this.diagnosticsOptions,
    this.formattingOptions,
    this.schemas = const <JsonSchemaAssociation>[],
    this.completionContributions = const <JsonCompletionContribution>[],
    this.markerOwner,
    this.isBuiltin = true,
    this.symbolResultLimit,
    this.foldingRangeLimit,
    this.includeValueTemplates = true,
    this.includeColorHexTemplates = true,
    this.supportsCommitCharacters = false,
    this.uri,
    this.uriResolver,
    this.languageIdResolver,
    this.policy = const JsonExecutorPolicy(),
  });

  /// Preset for `jsonc`: language id `jsonc`, JSONC diagnostics defaults
  /// (`JsonDiagnosticsOptions.jsonc`) and a `builtin:jsonc` marker owner.
  const JsonLanguageModeConfig.jsonc({
    this.diagnosticsOptions,
    this.formattingOptions,
    this.schemas = const <JsonSchemaAssociation>[],
    this.completionContributions = const <JsonCompletionContribution>[],
    this.markerOwner,
    this.isBuiltin = true,
    this.symbolResultLimit,
    this.foldingRangeLimit,
    this.includeValueTemplates = true,
    this.includeColorHexTemplates = true,
    this.supportsCommitCharacters = false,
    this.uri,
    this.uriResolver,
    this.languageIdResolver,
    this.policy = const JsonExecutorPolicy(),
  }) : languageId = 'jsonc';

  /// `json` or `jsonc` (unknown ids fall back to the `json` metadata/diagnostics
  /// defaults while keeping the id as the diagnostics source, matching
  /// [JsonLanguageService]).
  final String languageId;

  /// Per-request diagnostics options; `null` uses the service's defaults.
  ///
  /// Host schema loading is enabled by setting
  /// [JsonDiagnosticsOptions.schemaRequestService] (and optionally
  /// [JsonDiagnosticsOptions.relativePathResolver]) here, or by injecting a
  /// [JsonLanguageService] constructed with those hooks.
  final JsonDiagnosticsOptions? diagnosticsOptions;

  /// Per-request formatting options; `null` uses the service's defaults.
  final JsonFormattingOptions? formattingOptions;

  /// Schema associations used for document colors, completion, hover and
  /// validation. Applied when the mode constructs its own
  /// [JsonLanguageService]; with an injected service the service's schemas are
  /// used instead (providing both is an error).
  final List<JsonSchemaAssociation> schemas;

  /// Completion participants (upstream `LanguageServiceParams.contributions`,
  /// `JSONWorkerContribution`) applied when the mode constructs its own
  /// [JsonLanguageService]. With an injected service the service's
  /// `completionContributions` are used instead.
  final List<JsonCompletionContribution> completionContributions;

  /// MarkerService owner; defaults to `builtin:<languageId>`.
  final String? markerOwner;

  /// Whether the providers registered by [JsonLanguageMode.register] carry
  /// the builtin selector flag (`LanguageFilter.isBuiltin`,
  /// `languageSelector.ts:20-24`), the counterpart of the extension host's
  /// `isBuiltin: extension?.isBuiltin` when it serializes document selectors
  /// (`extHostTypeConverters.ts:190-206`, `extHostLanguageFeatures.ts:2243-2245`).
  ///
  /// Upstream `json` and `jsonc` are served by the builtin
  /// `json-language-features` extension, so the default is `true`; its
  /// providers therefore sort after non-builtin providers of the same
  /// priority even when registered later (`languageFeatureRegistry.ts:217-223`).
  /// Upstream has no per-provider opt-out: the flag comes from the extension
  /// metadata. The port exposes it at the mode level so a host reusing this
  /// mode to model a non-builtin extension can pass `false` (the selector and
  /// registration then behave like an ordinary non-builtin provider).
  final bool isBuiltin;

  /// Mirrors upstream `context.resultLimit` for document symbols.
  final int? symbolResultLimit;

  /// Mirrors upstream `context.rangeLimit` for folding.
  final int? foldingRangeLimit;

  /// Extension switch for schema-less completion literal value templates
  /// (`true`/`false`/`null`/`""`/`0`/`{}`/`[]`); see `json_completion.dart`.
  final bool includeValueTemplates;

  /// Extension switch for color hex completion templates (`#RRGGBB`,
  /// `#RRGGBBAA`); see `json_completion.dart`.
  final bool includeColorHexTemplates;

  /// Enables upstream's commit-character definitions on completion items;
  /// off by default because 5.3.11 hardcodes the corresponding capability
  /// flag off (see `json_completion.dart`).
  final bool supportsCommitCharacters;

  /// Fixed document URI for `fileMatch` schema resolution (colors, completion,
  /// hover and validation); `$schema` works without one.
  final String? uri;

  /// Computes the document URI from the model when a fixed [uri] is not enough.
  final String? Function(Document model)? uriResolver;

  /// Optional resolver for the document's current language id.
  ///
  /// `Document` carries no language id; hosts that can change a model's
  /// language should supply this so diagnostics are not published for a
  /// document that no longer belongs to this mode (upstream checks
  /// `model.getLanguageId() === languageId` before `setModelMarkers`). When
  /// `null`, documents passed to this mode are assumed to have [languageId].
  final String? Function(Document model)? languageIdResolver;

  /// Timeout and cancellation-poll policy applied to every request.
  final JsonExecutorPolicy policy;

  /// Registration metadata for [languageId] (`json` or `jsonc`).
  JsonLanguageDefinition get definition =>
      languageId == 'jsonc' ? jsoncLanguage : jsonLanguage;

  /// Language configuration for [languageId].
  LanguageConfiguration get languageConfiguration => definition.configuration;

  /// Diagnostics defaults for [languageId] when the mode constructs the service.
  JsonDiagnosticsOptions get defaultDiagnosticsOptions =>
      diagnosticsOptions ?? definition.diagnosticsOptions;

  /// Formatting defaults when the mode constructs the service.
  JsonFormattingOptions get defaultFormattingOptions =>
      formattingOptions ?? const JsonFormattingOptions();

  /// Effective marker owner: [markerOwner] or `builtin:<languageId>`.
  String get effectiveMarkerOwner => markerOwner ?? 'builtin:$languageId';
}

/// Outcome of one [JsonLanguageMode.publishDiagnostics] call.
enum JsonDiagnosticsPublishStatus {
  /// Markers were written to the [MarkerService] (possibly an empty list,
  /// which clears this mode's owner).
  published,

  /// The document changed, or a newer validation superseded this one; markers
  /// were left untouched.
  stale,

  /// The request was cancelled; markers were left untouched.
  cancelled,

  /// The request exceeded the configured executor timeout; markers were left
  /// untouched.
  timedOut,

  /// The executor or validation failed; markers were left untouched.
  failed,

  /// The document's current language id no longer matches this mode; this
  /// mode's markers were cleared and no validation ran.
  languageMismatch,
}

/// Result of [JsonLanguageMode.publishDiagnostics].
class JsonDiagnosticsPublishResult {
  const JsonDiagnosticsPublishResult({
    required this.status,
    required this.documentVersion,
    this.markers = const <MarkerData>[],
    this.error,
  });

  final JsonDiagnosticsPublishStatus status;

  /// `Document.getVersionId()` of the text that was validated.
  final int documentVersion;

  /// Markers published by this call; empty unless [status] is
  /// [JsonDiagnosticsPublishStatus.published].
  final List<MarkerData> markers;

  /// Cancellation/timeout/executor error for the non-published statuses.
  final Object? error;

  /// Whether markers were written.
  bool get published => status == JsonDiagnosticsPublishStatus.published;

  @override
  String toString() =>
      'JsonDiagnosticsPublishResult(${status.name}, v$documentVersion, '
      '${markers.length} markers${error == null ? '' : ', error: $error'})';
}

/// The registerable JSON/JSONC language mode.
///
/// Create one mode per language id (`json` or `jsonc`). Register providers into
/// the existing feature services with [register], bind diagnostics to documents
/// with [bindDiagnostics], or call the request methods directly.
class JsonLanguageMode {
  factory JsonLanguageMode({
    JsonLanguageModeConfig config = const JsonLanguageModeConfig(),
    JsonLanguageService? service,
    JsonLanguageExecutor? executor,
    required MarkerService markers,
  }) {
    if (service != null && service.languageId != config.languageId) {
      throw ArgumentError.value(
        config.languageId,
        'config.languageId',
        'must match the injected JsonLanguageService language id '
            '"${service.languageId}"',
      );
    }
    if (service != null && config.schemas.isNotEmpty) {
      throw ArgumentError(
        'config.schemas cannot be combined with an injected JsonLanguageService; '
        'configure the schemas on the service instead',
      );
    }
    final JsonLanguageService resolvedService =
        service ??
        JsonLanguageService(
          languageId: config.languageId,
          diagnostics: config.diagnosticsOptions,
          schemas: config.schemas,
          completionContributions: config.completionContributions,
          formattingOptions: config.defaultFormattingOptions,
        );
    return JsonLanguageMode._(
      config: config,
      service: resolvedService,
      executor: executor ?? SynchronousJsonLanguageExecutor(resolvedService),
      markers: markers,
    );
  }

  JsonLanguageMode._({
    required this.config,
    required this.service,
    required this.executor,
    required this.markers,
  }) : languageId = config.languageId,
       definition = config.languageId == 'jsonc' ? jsoncLanguage : jsonLanguage,
       _diagnosticsSequence = Expando<int>('jsonDiagnosticsSequence') {
    _runner = JsonLanguageExecutorRunner(
      executor: executor,
      policy: config.policy,
    );
    documentSymbolProvider = JsonDocumentSymbolProvider(
      service,
      resultLimit: config.symbolResultLimit,
      executor: executor,
      policy: config.policy,
    );
    foldingRangeProvider = JsonFoldingRangeProvider(
      service,
      rangeLimit: config.foldingRangeLimit,
      executor: executor,
      policy: config.policy,
    );
    formattingProvider = JsonFormattingProvider(
      service,
      options: formattingOptions,
      executor: executor,
      policy: config.policy,
    );
    rangeFormattingProvider = JsonRangeFormattingProvider(
      service,
      options: formattingOptions,
      executor: executor,
      policy: config.policy,
    );
    selectionRangeProvider = JsonSelectionRangeProvider(
      service,
      executor: executor,
      policy: config.policy,
    );
    documentColorProvider = JsonDocumentColorProvider(
      service,
      uri: config.uri,
      uriResolver: config.uriResolver,
      executor: executor,
      policy: config.policy,
    );
    completionProvider = JsonCompletionProvider(
      service,
      uri: config.uri,
      uriResolver: config.uriResolver,
      includeValueTemplates: config.includeValueTemplates,
      includeColorHexTemplates: config.includeColorHexTemplates,
      supportsCommitCharacters: config.supportsCommitCharacters,
      executor: executor,
      policy: config.policy,
    );
    hoverProvider = JsonHoverProvider(
      service,
      uri: config.uri,
      uriResolver: config.uriResolver,
      executor: executor,
      policy: config.policy,
    );
  }

  final JsonLanguageModeConfig config;
  final String languageId;
  final JsonLanguageDefinition definition;
  final JsonLanguageService service;
  final JsonLanguageExecutor executor;
  final MarkerService markers;

  late final JsonLanguageExecutorRunner _runner;
  late final JsonDocumentSymbolProvider documentSymbolProvider;
  late final JsonFoldingRangeProvider foldingRangeProvider;
  late final JsonFormattingProvider formattingProvider;
  late final JsonRangeFormattingProvider rangeFormattingProvider;
  late final JsonSelectionRangeProvider selectionRangeProvider;
  late final JsonDocumentColorProvider documentColorProvider;
  late final JsonCompletionProvider completionProvider;
  late final JsonHoverProvider hoverProvider;

  final Expando<int> _diagnosticsSequence;
  final Set<JsonLanguageModeRegistration> _registrations =
      <JsonLanguageModeRegistration>{};
  final Map<Document, JsonDocumentDiagnosticsHandle> _bindings =
      <Document, JsonDocumentDiagnosticsHandle>{};
  bool _disposed = false;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// Whether this mode serves [languageId] (`json` or `jsonc`).
  bool handlesLanguageId(String languageId) => languageId == this.languageId;

  /// Diagnostics options used by [validate]/[publishDiagnostics] when no
  /// per-call override is given.
  JsonDiagnosticsOptions get diagnosticsOptions =>
      config.diagnosticsOptions ?? service.diagnosticsOptions;

  /// Formatting options used by [format]/[formatRange] and the formatting
  /// providers.
  JsonFormattingOptions get formattingOptions =>
      config.formattingOptions ?? service.formattingOptions;

  /// Schema associations used for colors (from the service).
  List<JsonSchemaAssociation> get schemas => service.schemas;

  /// Language configuration for [languageId] (editing commands use this).
  LanguageConfiguration get languageConfiguration => definition.configuration;

  /// MarkerService owner: `builtin:json`, `builtin:jsonc` or explicit override.
  String get markerOwner => config.markerOwner ?? 'builtin:$languageId';

  /// Executor timeout/cancellation policy.
  JsonExecutorPolicy get policy => config.policy;

  /// Number of live provider registrations created by [register].
  int get registrationCount => _registrations.length;

  /// Whether any provider registration is currently active.
  bool get hasRegistrations => _registrations.isNotEmpty;

  // -------------------------------------------------------------------------
  // Language configuration/metadata.
  // -------------------------------------------------------------------------

  /// Registers this language family's [LanguageConfiguration] in [registry]
  /// via the existing [registerJsonLanguageConfigurations] helper.
  ///
  /// `LanguageConfigurationRegistry` has no removal API, so unregistration only
  /// stops future registrations; it cannot restore a previous configuration.
  void registerLanguageConfiguration(
    LanguageConfigurationRegistry registry, {
    bool includeJsonc = true,
  }) {
    registerJsonLanguageConfigurations(registry, includeJsonc: includeJsonc);
  }

  // -------------------------------------------------------------------------
  // Provider registration.
  // -------------------------------------------------------------------------

  /// Registers the JSON providers in the supplied feature services.
  ///
  /// Any subset of services may be passed; omitted services are left untouched.
  /// Each registration is added under `LanguageSelector.language(languageId)`
  /// with [priority] (default `0`, so an LSP provider registered at priority
  /// `100` wins, matching the WP8 design), marked builtin according to
  /// [JsonLanguageModeConfig.isBuiltin] (default `true`, from upstream's
  /// builtin `json-language-features` extension). Dispose the returned
  /// registration (or call [dispose] on the mode) to unregister. The
  /// `completion` and `hover` parameters wire the JSON completion/hover
  /// providers into the existing `CompletionService` / `HoverService`.
  ///
  /// Calling [register] more than once adds independent registrations; each
  /// handle removes only its own entries.
  ///
  /// [documentSymbolLabel] is the outline label stored on the document-symbol
  /// registration (the port's `DocumentSymbolProviderMetadata.label` /
  /// `DocumentSymbolProvider.displayName` counterpart). It defaults to the
  /// provider's own `JsonDocumentSymbolProvider.displayName`, which is null
  /// unless a host set it: upstream's built-in JSON symbols come from the
  /// `vscode-json-language-server` through `vscode-languageclient`, whose
  /// extension-host label is the localized `json-language-features` extension
  /// display name, so this port has no stable built-in label to reproduce
  /// (see `JsonDocumentSymbolProvider.displayName`). With no label, outline
  /// groups fall back to `'Unknown Outline Provider'`, exactly like upstream
  /// does for a provider without `displayName`.
  JsonLanguageModeRegistration register({
    DocumentSymbolService? documentSymbols,
    FoldingRangeService? foldingRanges,
    DocumentFormattingService? formatting,
    DocumentRangeFormattingService? rangeFormatting,
    SelectionRangeService? selectionRanges,
    DocumentColorService? documentColors,
    CompletionService? completion,
    HoverService? hover,
    int priority = 0,
    String? documentSymbolLabel,
  }) {
    if (_disposed) {
      throw StateError('JsonLanguageMode is disposed');
    }
    final LanguageSelector languageSelector = LanguageSelector.language(
      languageId,
      isBuiltin: config.isBuiltin,
    );
    final List<MonacoDisposable> disposables = <MonacoDisposable>[];
    if (documentSymbols != null) {
      disposables.add(
        documentSymbols.registerDocumentSymbolProvider(
          documentSymbolProvider,
          selector: languageSelector,
          priority: priority,
          label: documentSymbolLabel ?? documentSymbolProvider.displayName,
        ),
      );
    }
    if (foldingRanges != null) {
      disposables.add(
        foldingRanges.registry.register(
          selector: languageSelector,
          provider: foldingRangeProvider,
          priority: priority,
        ),
      );
    }
    if (formatting != null) {
      disposables.add(
        formatting.registry.register(
          selector: languageSelector,
          provider: formattingProvider,
          priority: priority,
        ),
      );
    }
    if (rangeFormatting != null) {
      disposables.add(
        rangeFormatting.registry.register(
          selector: languageSelector,
          provider: rangeFormattingProvider,
          priority: priority,
        ),
      );
    }
    if (selectionRanges != null) {
      disposables.add(
        selectionRanges.registry.register(
          selector: languageSelector,
          provider: selectionRangeProvider,
          priority: priority,
        ),
      );
    }
    if (documentColors != null) {
      disposables.add(
        documentColors.registry.register(
          selector: languageSelector,
          provider: documentColorProvider,
          priority: priority,
        ),
      );
    }
    if (completion != null) {
      disposables.add(
        completion.registry.register(
          selector: languageSelector,
          provider: completionProvider,
          priority: priority,
        ),
      );
    }
    if (hover != null) {
      disposables.add(
        hover.registry.register(
          selector: languageSelector,
          provider: hoverProvider,
          priority: priority,
        ),
      );
    }
    final JsonLanguageModeRegistration registration =
        JsonLanguageModeRegistration._(
          disposables,
          onDispose: (JsonLanguageModeRegistration disposed) {
            _registrations.remove(disposed);
          },
        );
    _registrations.add(registration);
    return registration;
  }

  // -------------------------------------------------------------------------
  // Requests on a real Document.
  // -------------------------------------------------------------------------

  /// Dispatches one request through the configured executor, applying the
  /// executor timeout/cancellation policy.
  ///
  /// This is the low-level entry point and performs no document-version guard
  /// (the caller supplies the request). It throws
  /// [JsonRequestCancelledException], [JsonRequestTimeoutException] or the
  /// executor's error; the document methods below add a staleness guard and
  /// throw [JsonRequestStaleException] when the document changed while an async
  /// request was in flight.
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) {
    return _runner.run<T>(request, token: token);
  }

  Future<T> _runDocument<T>(
    JsonLanguageRequest<T> request,
    Document model, {
    CancellationToken? token,
  }) async {
    final T value = await _runner.run<T>(request, token: token);
    final int currentVersion = model.getVersionId();
    if (currentVersion != request.documentVersion) {
      throw JsonRequestStaleException(
        method: request.method,
        languageId: request.languageId,
        requestedVersion: request.documentVersion,
        currentVersion: currentVersion,
      );
    }
    return value;
  }

  /// Validates [model]'s current text; throws [JsonRequestStaleException] if
  /// the document changed before an async result arrived.
  ///
  /// [uri] selects `fileMatch` schema associations and defaults to
  /// `config.uriResolver(model) ?? config.uri`.
  Future<List<JsonDiagnostic>> validate(
    Document model, {
    CancellationToken? token,
    JsonDiagnosticsOptions? options,
    String? uri,
  }) {
    final String? resolvedUri =
        uri ?? config.uriResolver?.call(model) ?? config.uri;
    final JsonValidateRequest request = JsonValidateRequest.fromDocument(
      model,
      languageId: languageId,
      options: options ?? diagnosticsOptions,
      uri: resolvedUri,
    );
    return _runDocument(request, model, token: token);
  }

  /// Formats the whole document.
  Future<List<JsonTextEdit>> format(
    Document model, {
    CancellationToken? token,
    JsonFormattingOptions? options,
  }) {
    final JsonFormattingRequest request = JsonFormattingRequest.fromDocument(
      model,
      languageId: languageId,
      options: options ?? formattingOptions,
    );
    return _runDocument(request, model, token: token);
  }

  /// Formats the lines touched by [range].
  Future<List<JsonTextEdit>> formatRange(
    Document model,
    Range range, {
    CancellationToken? token,
    JsonFormattingOptions? options,
  }) {
    final JsonFormatRangeRequest request = JsonFormatRangeRequest.fromDocument(
      model,
      languageId: languageId,
      range: range,
      options: options ?? formattingOptions,
    );
    return _runDocument(request, model, token: token);
  }

  /// Hierarchical document symbols; [resultLimit] overrides
  /// `config.symbolResultLimit`.
  Future<List<JsonDocumentSymbol>> documentSymbols(
    Document model, {
    CancellationToken? token,
    int? resultLimit,
  }) {
    final JsonDocumentSymbolsRequest request =
        JsonDocumentSymbolsRequest.fromDocument(
          model,
          languageId: languageId,
          resultLimit: resultLimit ?? config.symbolResultLimit,
        );
    return _runDocument(request, model, token: token);
  }

  /// Folding ranges; [rangeLimit] overrides `config.foldingRangeLimit`.
  Future<List<JsonFoldingRange>> foldingRanges(
    Document model, {
    CancellationToken? token,
    int? rangeLimit,
  }) {
    final JsonFoldingRangesRequest request =
        JsonFoldingRangesRequest.fromDocument(
          model,
          languageId: languageId,
          rangeLimit: rangeLimit ?? config.foldingRangeLimit,
        );
    return _runDocument(request, model, token: token);
  }

  /// Selection-range chains, one per position in [positions].
  Future<List<JsonSelectionRange>> selectionRanges(
    Document model,
    List<Position> positions, {
    CancellationToken? token,
  }) {
    final JsonSelectionRangesRequest request =
        JsonSelectionRangesRequest.fromDocument(
          model,
          languageId: languageId,
          positions: positions,
        );
    return _runDocument(request, model, token: token);
  }

  /// Schema-matched document colors; [uri] overrides the configured URI.
  Future<List<JsonColorInformation>> documentColors(
    Document model, {
    CancellationToken? token,
    String? uri,
  }) {
    final String? resolvedUri =
        uri ?? config.uriResolver?.call(model) ?? config.uri;
    final JsonDocumentColorsRequest request =
        JsonDocumentColorsRequest.fromDocument(
          model,
          languageId: languageId,
          uri: resolvedUri,
        );
    return _runDocument(request, model, token: token);
  }

  /// Completion list at [position] (upstream `JSONWorker.doComplete`).
  ///
  /// [uri] overrides the configured URI for `fileMatch` schema resolution;
  /// [includeValueTemplates]/[includeColorHexTemplates]/
  /// [supportsCommitCharacters] override the config switches for this call.
  Future<JsonCompletionList> complete(
    Document model,
    Position position, {
    CancellationToken? token,
    String? uri,
    bool? includeValueTemplates,
    bool? includeColorHexTemplates,
    bool? supportsCommitCharacters,
  }) {
    final String? resolvedUri =
        uri ?? config.uriResolver?.call(model) ?? config.uri;
    final JsonCompletionRequest request = JsonCompletionRequest.fromDocument(
      model,
      languageId: languageId,
      position: position,
      uri: resolvedUri,
      includeValueTemplates:
          includeValueTemplates ?? config.includeValueTemplates,
      includeColorHexTemplates:
          includeColorHexTemplates ?? config.includeColorHexTemplates,
      supportsCommitCharacters:
          supportsCommitCharacters ?? config.supportsCommitCharacters,
    );
    return _runDocument(request, model, token: token);
  }

  /// Resolves a completion item (upstream `JSONWorker.doResolve`).
  ///
  /// With no [contributions] this returns [item] unchanged, matching upstream
  /// when no completion contributions are registered (Monaco registers none).
  JsonCompletionItem resolveCompletionItem(
    JsonCompletionItem item, {
    List<JsonCompletionResolveContribution> contributions =
        const <JsonCompletionResolveContribution>[],
  }) {
    return service.resolveCompletionItem(item, contributions: contributions);
  }

  /// Async resolve for [JsonCompletionContribution] participants
  /// (`resolveCompletion` may return a `Future`); see
  /// [JsonLanguageService.resolveCompletionItemAsync]. [contributions]
  /// defaults to the service's `completionContributions`.
  Future<JsonCompletionItem> resolveCompletionItemAsync(
    JsonCompletionItem item, {
    List<JsonCompletionContribution>? contributions,
    List<JsonCompletionResolveContribution> resolveContributions =
        const <JsonCompletionResolveContribution>[],
  }) {
    return service.resolveCompletionItemAsync(
      item,
      contributions: contributions,
      resolveContributions: resolveContributions,
    );
  }

  /// Hover information at [position] (upstream `JSONWorker.doHover`);
  /// `null` when nothing is hovered.
  Future<JsonHover?> hover(
    Document model,
    Position position, {
    CancellationToken? token,
    String? uri,
  }) {
    final String? resolvedUri =
        uri ?? config.uriResolver?.call(model) ?? config.uri;
    final JsonHoverRequest request = JsonHoverRequest.fromDocument(
      model,
      languageId: languageId,
      position: position,
      uri: resolvedUri,
    );
    return _runDocument(request, model, token: token);
  }

  // -------------------------------------------------------------------------
  // Diagnostics (MarkerService).
  // -------------------------------------------------------------------------

  bool _isCurrentLanguage(Document model) {
    final String? current = config.languageIdResolver?.call(model);
    return current == null || handlesLanguageId(current);
  }

  int _nextDiagnosticsSequence(Document model) {
    final int next = (_diagnosticsSequence[model] ?? 0) + 1;
    _diagnosticsSequence[model] = next;
    return next;
  }

  void _removeMarkers(Document model) {
    markers.removeAll(model, owner: markerOwner);
  }

  /// Validates [model]'s current text and replaces this mode's markers.
  ///
  /// Unlike the synchronous [JsonDiagnosticsPublisher], this runs through the
  /// mode's executor and reports stale/cancelled/timed-out/failed results
  /// instead of throwing. Markers are only written when:
  ///   * the language id resolver (when configured) still reports
  ///     [languageId];
  ///   * the document is still at the validated version; and
  ///   * no newer [publishDiagnostics] call for the same document has started
  ///     since (a newer request supersedes this one).
  ///
  /// On a language mismatch the mode's markers are cleared (upstream removes a
  /// model's markers when its language changes) and status is
  /// [JsonDiagnosticsPublishStatus.languageMismatch]. Stale/cancelled/timedOut/
  /// failed results leave existing markers untouched; an empty published result
  /// removes the owner's markers.
  Future<JsonDiagnosticsPublishResult> publishDiagnostics(
    Document model, {
    CancellationToken? token,
    JsonDiagnosticsOptions? options,
    String? uri,
  }) async {
    final int version = model.getVersionId();
    if (_disposed) {
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.cancelled,
        documentVersion: version,
        error: StateError('JsonLanguageMode is disposed'),
      );
    }
    if (!_isCurrentLanguage(model)) {
      _removeMarkers(model);
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.languageMismatch,
        documentVersion: version,
      );
    }
    final int sequence = _nextDiagnosticsSequence(model);
    final String? resolvedUri =
        uri ?? config.uriResolver?.call(model) ?? config.uri;
    final JsonValidateRequest request = JsonValidateRequest.fromDocument(
      model,
      languageId: languageId,
      options: options ?? diagnosticsOptions,
      uri: resolvedUri,
    );
    try {
      final List<JsonDiagnostic> diagnostics = await _runner.run(
        request,
        token: token,
      );
      if (_disposed) {
        return JsonDiagnosticsPublishResult(
          status: JsonDiagnosticsPublishStatus.cancelled,
          documentVersion: version,
          error: StateError('JsonLanguageMode is disposed'),
        );
      }
      if (model.getVersionId() != version ||
          _diagnosticsSequence[model] != sequence) {
        return JsonDiagnosticsPublishResult(
          status: JsonDiagnosticsPublishStatus.stale,
          documentVersion: version,
        );
      }
      if (!_isCurrentLanguage(model)) {
        _removeMarkers(model);
        return JsonDiagnosticsPublishResult(
          status: JsonDiagnosticsPublishStatus.languageMismatch,
          documentVersion: version,
        );
      }
      final List<MarkerData> data = jsonDiagnosticsToMarkers(diagnostics);
      markers.setMarkers(model, markerOwner, data);
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.published,
        documentVersion: version,
        markers: data,
      );
    } on JsonRequestCancelledException catch (error) {
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.cancelled,
        documentVersion: version,
        error: error,
      );
    } on JsonRequestTimeoutException catch (error) {
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.timedOut,
        documentVersion: version,
        error: error,
      );
    } catch (error) {
      return JsonDiagnosticsPublishResult(
        status: JsonDiagnosticsPublishStatus.failed,
        documentVersion: version,
        error: error,
      );
    }
  }

  /// Removes this mode's markers for [model] and cancels any pending/in-flight
  /// validation for a bound document.
  void clearDiagnostics(Document model) {
    _bindings[model]?.cancelPending();
    _removeMarkers(model);
  }

  /// Binds diagnostics to [model]'s content changes, mirroring upstream
  /// `DiagnosticsAdapter`:
  ///
  ///   * validates immediately on bind and publishes the markers;
  ///   * every content change cancels the pending validation and schedules a
  ///     new one after [debounce] (500 ms by default, like upstream);
  ///   * results for a superseded or older document version are dropped;
  ///   * the returned handle's [JsonDocumentDiagnosticsHandle.dispose] removes
  ///     the listener, cancels pending work and (unless [clearOnDispose] is
  ///     false) clears this mode's markers, matching upstream's
  ///     `onModelRemoved`/language-change cleanup.
  ///
  /// [model] has no language id or dispose notification; a host that changes a
  /// model's language or disposes it must dispose the returned handle itself
  /// (or configure [JsonLanguageModeConfig.languageIdResolver] for the
  /// language part). Binding a document that is already bound replaces the
  /// previous binding.
  JsonDocumentDiagnosticsHandle bindDiagnostics(
    Document model, {
    Duration debounce = const Duration(milliseconds: 500),
    bool clearOnDispose = true,
  }) {
    if (_disposed) {
      throw StateError('JsonLanguageMode is disposed');
    }
    _bindings.remove(model)?.dispose();
    final JsonDocumentDiagnosticsHandle handle =
        JsonDocumentDiagnosticsHandle._(
          this,
          model,
          clearOnDispose: clearOnDispose,
        );
    void listener(DocumentContentChangedEvent event) =>
        handle._schedule(debounce);
    handle._listener = listener;
    model.addContentListener(listener);
    _bindings[model] = handle;
    handle._initialValidation = handle._runValidation();
    return handle;
  }

  /// Unregisters all providers created by [register], disposes all diagnostics
  /// bindings (clearing their markers), and marks the mode disposed.
  ///
  /// Markers published manually with [publishDiagnostics] for documents without
  /// a binding are not tracked and remain until [clearDiagnostics] is called.
  /// Calling [dispose] twice is harmless.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final JsonLanguageModeRegistration registration
        in List<JsonLanguageModeRegistration>.of(_registrations)) {
      registration.dispose();
    }
    for (final JsonDocumentDiagnosticsHandle handle
        in List<JsonDocumentDiagnosticsHandle>.of(_bindings.values)) {
      handle.dispose();
    }
    _bindings.clear();
  }
}

/// Handle returned by [JsonLanguageMode.register].
///
/// [unregister] is an alias for [dispose]; disposing twice is harmless.
class JsonLanguageModeRegistration {
  JsonLanguageModeRegistration._(this._disposables, {required this.onDispose});

  final List<MonacoDisposable> _disposables;
  final void Function(JsonLanguageModeRegistration registration) onDispose;
  bool _disposed = false;

  /// Whether the registration has been removed.
  bool get isDisposed => _disposed;

  /// Number of provider registrations owned by this handle.
  int get providerCount => _disposables.length;

  /// Removes the registered providers from their feature registries.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final MonacoDisposable dispose in _disposables) {
      dispose();
    }
    _disposables.clear();
    onDispose(this);
  }

  /// Alias for [dispose], matching the registration/unregistration wording.
  void unregister() => dispose();
}

/// Handle returned by [JsonLanguageMode.bindDiagnostics].
///
/// Owns the document content listener, the debounce timer and the cancellation
/// token of the pending validation. Dispose it when the model is disposed or its
/// language changes.
class JsonDocumentDiagnosticsHandle {
  JsonDocumentDiagnosticsHandle._(
    this._mode,
    this.model, {
    required this.clearOnDispose,
  });

  final JsonLanguageMode _mode;
  final Document model;

  /// Whether [dispose] clears this mode's markers for [model].
  final bool clearOnDispose;

  late final Future<JsonDiagnosticsPublishResult> _initialValidation;
  void Function(DocumentContentChangedEvent event)? _listener;
  Timer? _debounceTimer;
  CancellationTokenSource? _pending;
  bool _disposed = false;

  /// Whether the binding has been disposed.
  bool get isDisposed => _disposed;

  /// Result of the immediate validation run started when the binding was
  /// created (upstream `DiagnosticsAdapter` validates on model add).
  Future<JsonDiagnosticsPublishResult> get initialValidation =>
      _initialValidation;

  /// Cancels any pending debounce timer and in-flight request, then validates
  /// immediately. Returns the publish result; throws [StateError] after
  /// [dispose].
  Future<JsonDiagnosticsPublishResult> validateNow() async {
    if (_disposed) {
      throw StateError('JsonDocumentDiagnosticsHandle is disposed');
    }
    return _runValidation();
  }

  Future<JsonDiagnosticsPublishResult> _runValidation() {
    cancelPending();
    final CancellationTokenSource source = CancellationTokenSource();
    _pending = source;
    return _mode.publishDiagnostics(model, token: source.token).whenComplete(
      () {
        if (identical(_pending, source)) _pending = null;
      },
    );
  }

  void _schedule(Duration debounce) {
    if (_disposed) return;
    cancelPending();
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      if (_disposed) return;
      _runValidation();
    });
  }

  /// Cancels the pending debounce timer and any in-flight validation token.
  void cancelPending() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pending?.cancel();
    _pending = null;
  }

  /// Stops listening, cancels pending work and (when [clearOnDispose]) clears
  /// this mode's markers for [model]. Calling it twice is harmless.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final void Function(DocumentContentChangedEvent event)? listener =
        _listener;
    _listener = null;
    if (listener != null) model.removeContentListener(listener);
    cancelPending();
    if (identical(_mode._bindings[model], this)) {
      _mode._bindings.remove(model);
    }
    if (clearOnDispose) _mode._removeMarkers(model);
  }
}
