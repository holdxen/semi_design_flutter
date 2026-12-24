// JsonLanguageService: the pure-Dart JSON/JSONC language core.
//
// Mirrors the JSON worker surface the Monaco JSON feature delegates to
// `vscode-json-languageservice` (`src/languages/features/json/jsonWorker.ts` /
// `jsonMode.ts`) for the capabilities in this slice:
//
//   validation        -> `validate` / `validateMarkers`
//                        (`validateAsync` / `validateMarkersAsync` with host
//                        schema loading)
//   formatting        -> `format`
//   range formatting  -> `formatRange`
//   document symbols  -> `documentSymbols`
//   folding ranges    -> `foldingRanges`
//   selection ranges  -> `selectionRanges`
//   document colors   -> `documentColors` (`documentColorsAsync`)
//   color presentation-> `colorPresentations`
//   completion        -> `complete` (`completeAsync`)
//   completion resolve -> `resolveCompletionItem`
//   hover             -> `hover` (`hoverAsync`)
//
// Not in this slice (see the file header of each module and the WP8 design):
// worker/isolate transport. Bundled `http://json-schema.org/...` draft
// meta-schema bodies are ported in `bundled_meta_schemas.dart` and registered
// like upstream `schemaContributions.schemas` (no host request). Completion
// contributions
// (`JSONWorkerContribution`: property/value/default collection hooks plus
// optional `resolveCompletion`) are accepted per call or as the service's
// `completionContributions` (upstream `LanguageServiceParams.contributions`);
// `completeAsync` awaits their futures and `resolveCompletionItemAsync` awaits
// a contribution's resolve hook (`json_completion.dart`). Remote/relative
// `$schema` loading, external `fileMatch` schema bodies and transitive remote
// `$ref` targets (a remote schema's relative refs resolve against its own
// absolute handle URI; `$id` is anchor-only in upstream 5.3.11) are
// implemented by `JsonSchemaResolver.resolveAsync` +
// `JsonSchemaRefResolver.resolveAsync` + `JsonSchemaCache` and exposed through
// the `*Async` methods (the executor and mode use them); see
// `json_schema.dart` / `json_schema_refs.dart` / `json_schema_request.dart`.
// Schema
// validation diagnostics are a focused subset
// (`json_schema_validation.dart`); its remaining gaps are listed there.
// Tokenization already lives in
// `lib/src/monaco/languages/json_tokenizer.dart`. Completion resolve
// (`doResolve`) is the identity unless a resolve contribution/participant is
// supplied (sync `resolveCompletionItem(item, contributions: [...])` or async
// `resolveCompletionItemAsync(item)`), matching what upstream does when no
// contributions are registered (Monaco's JSON worker registers none); see
// `json_completion.dart`.
//
// The service takes plain `String` text and returns pure-Dart value objects
// (existing `Range`/`Position`/`MarkerData`/`LanguageConfiguration` plus the
// `Json*` types in this directory). It never touches `Document`, the
// controller, Flutter or a worker, so it can run inside an isolate and be
// bound to the existing provider registries later (see
// `json_provider_bindings.dart`).
//
// Deviations from upstream (all intentional, documented in tests):
//   * `findDocumentSymbols2`'s `keybindings.json` special case is not ported.
//   * Document-symbol `resultLimit` callbacks (`onResultLimitExceeded`) and
//     folding `onRangeLimitExceeded` callbacks are not modelled; document
//     colors DO accept upstream's `resultLimit` and `onResultLimitExceeded`
//     (see `json_colors.dart`).
//   * Range formatting takes this package's 1-based `Range` and converts it to
//     offsets like the worker does from LSP 0-based ranges.
//   * Completion/hover keep the upstream-shaped core (see
//     `json_completion.dart` / `json_hover.dart`) plus documented extensions:
//     schema-less literal value templates, color hex templates, required
//     flags, and AST/schema detail lines in hover. `complete`'s
//     `includeValueTemplates`/`includeColorHexTemplates` disable the value
//     template extensions for strict upstream parity.
//   * `defaultSnippets`, `doResolve`, `preselect` and the upstream commit
//     character definitions are ported (`complete`'s
//     `supportsCommitCharacters` enables the ones 5.3.11 defines but never
//     emits).
//   * Completion kinds and documentation follow the LSP shapes: the JSON
//     item kind is the full `CompletionItemKind` enum (1..25; the service
//     itself emits only Module/Property/Value, contributions may use any) and
//     `documentation` is a `JsonMarkupContent` (`plaintext`/`markdown` +
//     `value`) rather than a flattened string. `complete`/`completeAsync`
//     take `supportsMarkdown` (default `true`, matching Monaco's JSON worker
//     `ClientCapabilities.LATEST`; `false` falls back to plain descriptions);
//     the provider binding flattens `documentation.value` for the package's
//     `String?` `CompletionItem.documentation`.
//   * Schema resolution: `$schema` ids and `fileMatch` globs select schemas;
//     relative `$schema` values resolve against the document URI before the
//     lookup/request. `JsonSchemaResolver.resolveAsync` loads relative/remote
//     `$schema` values and matched `fileMatch` associations without inline
//     content through the host `schemaRequestService` (upstream
//     `loadSchema` semantics: http(s)/file handling, `No content.`, BOM/parse
//     errors, JS-style error text, caching per requested URI, `resetSchema`).
//     External `$ref`s inside any resolved schema (including remote targets
//     loaded transitively, nested remotes, anchors/cycles and failed loads)
//     are resolved by the async resolver: relative refs use the referencing
//     schema's handle URI, load errors are wrapped as upstream `Problems
//     loading reference '...': ...`, and every target shares the cache.
//     Combined `fileMatch` branch request order follows upstream's LIFO
//     traversal and handle-promise reaction order: an earlier inline/cached
//     branch starts its nested remote refs before a later remote branch does
//     (host loads continue one microtask turn after the loader returns), and
//     concurrent refs to one target share one load; see
//     `json_schema_interleaving_test.dart`.
//     Host loads are shared across calls too: one in-flight request per final
//     request URL on the service's `JsonSchemaCache`, so two concurrent
//     `validateAsync`/`completeAsync`/`hoverAsync` calls (or two services
//     sharing the cache) ask the host once for the same remote schema, while
//     independent services/caches each load once. Loads start synchronously
//     in traversal order (not serialized) and the completion is cached.
//     `resetSchema` drops the requested URI's cached load plus every cached
//     schema that transitively depends on it (upstream
//     `parentHandle.dependencies` / `onResourceChange`); it also clears
//     inline association handles (returning `true` when only those are
//     cleared) and the bundled draft contribution ids, and clearing an inline
//     handle drops its inline content for the next async resolve. Failed
//     no-request-service loads and the synthetic
//     `schemaservice://combinedSchema/...` handles created for multi-`fileMatch`
//     documents materialize reset-able handles too (true once, then false;
//     resetting a branch clears the combined handle, resetting it leaves the
//     branches cached); see `json_schema.dart`. A pending host load counts as
//     handle content (`resetSchema` returns `true` once like upstream
//     `clearSchema()` returning `!!unresolvedSchema`); resetting or clearing
//     while it is pending invalidates that load so its late completion does
//     not repopulate the cache, while callers already awaiting it keep the old
//     result and a retry starts a fresh request; see
//     `json_schema_concurrency_test.dart`.
//     Resolved schemas are memoized per handle too (upstream
//     `SchemaHandle.getResolvedSchema()`): repeated validations reuse the
//     fully `$ref`-resolved schema without re-running `$ref` resolution or
//     reloading targets, and non-`$schema` document resources reuse
//     `getSchemaForResource`'s cached resolved future (upstream
//     `cachedSchemaForResource`) until any `resetSchema`/`resetSchemas` or a new
//     inline registration invalidates it; `resetSchema`/`resetSchemas` drop
//     the cleared handles' resolved memos too. Resetting an in-flight nested
//     `$ref` target therefore lets a pending inline/host-loaded parent keep
//     its old resolved schema and the retry reuses it without requesting the
//     invalidated target (late `parentHandle.dependencies.add(target)` after
//     the old target promise resolves); a later reset of the settled target
//     clears the parent as well. See `json_schema.dart` /
//     `json_schema_concurrency_test.dart`.
//     `JsonLanguageService` exposes this through `validateAsync`,
//     `validateMarkersAsync`, `completeAsync`, `hoverAsync`,
//     `documentColorsAsync`, `resolveSchemaAsync` and `resetSchema`/
//     `resetSchemas`; the executor/mode/provider path awaits the async
//     methods. The synchronous service methods remain the local-association
//     path (`JsonSchemaResolver.resolve`, called without a cache): they never
//     call the host callback, never consult the resolved-schema memo, and
//     report the no-service load error when content is not inline.
//     `JsonSchemaResolver.resolve(cache: ...)` itself can reuse a completed
//     `_resolvedOutcomes` memo when a caller explicitly passes a
//     `JsonSchemaCache` (wave140), but the service's sync methods keep the
//     stateless local path documented above.
//     (wave148 tried passing the per-service cache from the sync methods; two
//     existing sync-local tests conflict: `json_schema_loading_test` expects
//     `JsonDiagnosticsPublisher.validate` to report the no-service error after
//     an async load memoized the remote schema, and
//     `json_schema_bundled_test` expects sync `validate` to keep using the
//     bundled body after resetSchema cleared the contribution handle and an
//     async retry memoized the failed load. The service sync methods therefore
//     still call `resolve` without a cache.)
//     In-place `resolveSchemaContent` mutation is modelled by private
//     per-handle working copies on the cache (wave140): a recreated
//     multi-`fileMatch` combined handle re-resolves an inline branch that an
//     earlier resolution already mutated (no `$ref` left, so an in-flight-reset
//     target is not reloaded and old content persists), while caller-owned
//     association maps stay untouched. `JsonLanguageService.configure(schemas:
//     ..., diagnostics: ...)` and `JsonSchemaCache.configure(schemas)` mirror
//     upstream `configure` -> `clearExternalSchemas` + `registerExternalSchema`
//     (wave141): every external handle (cached/pending loads, resolved memos,
//     working copies, synthetic combined handles, dependency edges and inline
//     registrations) is replaced before the new settings' inline bodies are
//     registered, and the bundled contributions are restored. A changed inline
//     association body detected on per-call registration is treated as that
//     same configure with the supplied association list, so an already-resolved
//     dependent (e.g. a remote `$schema` whose `$ref` names the changed inline
//     id) re-resolves against the new content and unrelated external handles
//     are cleared too. Registering the same bodies again stays idempotent (no
//     clear, no memo dropped), and a *new* inline id only replaces its own
//     handle like upstream `registerExternalSchema` -> `addSchemaHandle` (the
//     port registers per call where upstream reconfigures once).
//     Schema `$ref`s (local JSON pointers, `$defs`, anchors, chained/recursive
//     refs, sibling merge, external absolute/relative refs to registered
//     schemas, and transitive remote `$ref`s in the async path) are resolved
//     (`json_schema_refs.dart`); the bundled json-schema.org draft-04/draft-07
//     meta-schema bodies are resolved locally without a host request
//     (`bundled_meta_schemas.dart`; `$schema` with a trailing `#` or without
//     one, `fileMatch`/`$ref` to a bundled id, inline override precedence and
//     reset semantics are documented in `json_schema.dart`).
//     Completion/hover/document-color matching follows upstream
//     `getMatchingSchemas` through the shared validation traversal (`not`
//     inversion, `if`/`then`/`else`, `dependentSchemas`, `anyOf`/`oneOf`
//     best-branch selection; see `json_schema.dart` and
//     `json_schema_validation.dart`). Several `fileMatch` schemas materialize
//     upstream `createCombinedSchema`'s `{allOf: [{$ref: id}, ...]}` handle and
//     resolve that content as the schema root; the resolved `allOf` entries are
//     the resolution's `schemas` and consumers rebuild the identical wrapper
//     (2020-12 default draft, `{}` for failed branch loads) for completion,
//     hover and colors alike. `documentColors` filters
//     those matches for `format: color`/`color-hex` string nodes like upstream
//     `findDocumentColors`, including its `resultLimit`/
//     `onResultLimitExceeded` context behavior.
//   * `validate` runs the focused schema validation subset from
//     `json_schema_validation.dart` (type/enum/required/structural/composition
//     keywords; see that file for supported keywords and remaining gaps). A
//     document `$schema` with no locally registered schema content reports the
//     upstream no-request-service load error (`validateAsync` reports the
//     host load/parse error instead). `uri` selects `fileMatch` associations
//     and is the base for relative `$schema` values; without it only a root
//     `$schema` selects a schema.

import 'dart:async';

import '../../language/marker_service.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_colors.dart';
import 'json_completion.dart';
import 'json_diagnostics.dart';
import 'json_document_symbols.dart';
import 'json_folding.dart';
import 'json_formatter.dart';
import 'json_hover.dart';
import 'json_language_metadata.dart';
import 'json_parser.dart';
import 'json_schema.dart';
import 'json_schema_request.dart';
import 'json_schema_validation.dart';
import 'json_selection_ranges.dart';
import 'json_text_document.dart';

class JsonLanguageService {
  JsonLanguageService({
    this.languageId = 'json',
    JsonDiagnosticsOptions? diagnostics,
    this.schemas = const <JsonSchemaAssociation>[],
    this.completionContributions = const <JsonCompletionContribution>[],
    this.formattingOptions = const JsonFormattingOptions(),
    this.schemaRequestService,
    this.relativePathResolver,
    JsonSchemaCache? schemaCache,
  }) : diagnosticsOptions =
           diagnostics ??
           (languageId == 'jsonc'
               ? JsonDiagnosticsOptions.jsonc
               : JsonDiagnosticsOptions.json),
       _schemaCache = schemaCache ?? JsonSchemaCache() {
    // Configuration registers a handle for every inline `schema` association
    // (upstream `configure({ schemas })` → `registerExternalSchema`), so
    // `resetSchema` reports the inline handle as cleared even before any
    // validation has run.
    _schemaCache.registerInlineSchemaAssociations(schemas);
  }

  /// Language id used as the diagnostics source (`json` or `jsonc`).
  final String languageId;

  /// Default diagnostics options; per-call overrides can be passed to
  /// [validate]. [configure] can replace these defaults (upstream
  /// `LanguageService.configure(settings)` -> `JSONValidation.configure`).
  JsonDiagnosticsOptions diagnosticsOptions;

  /// Schema associations used by all schema-aware features (colors, completion,
  /// hover and validation). [configure] replaces this list (upstream
  /// `LanguageService.configure(settings)` -> `settings.schemas`).
  List<JsonSchemaAssociation> schemas;

  /// Completion participants (upstream `LanguageServiceParams.contributions`
  /// / `JSONWorkerContribution`), used by [complete] / [completeAsync] and
  /// [resolveCompletionItemAsync] when a call does not pass its own
  /// `contributions` list. Empty by default, matching Monaco's JSON worker
  /// (which registers none).
  final List<JsonCompletionContribution> completionContributions;

  /// Default formatting options.
  final JsonFormattingOptions formattingOptions;

  /// Optional service-level host callback for remote/relative `$schema`
  /// loading (upstream `LanguageServiceParams.schemaRequestService`).
  ///
  /// Takes precedence over `diagnosticsOptions.schemaRequestService`; a
  /// non-null per-call `validate` option takes precedence over both. Only the
  /// async entry points and the executor/mode path can await it.
  final JsonSchemaRequestService? schemaRequestService;

  /// Optional service-level relative path resolver (upstream
  /// `WorkspaceContextService.resolveRelativePath`); `null` falls back to
  /// `diagnosticsOptions.relativePathResolver` and then
  /// [resolveJsonSchemaRelativePath].
  final JsonSchemaRelativePathResolver? relativePathResolver;

  final JsonSchemaCache _schemaCache;

  /// Per-service schema handle cache: one host load per requested URI and one
  /// memoized fully `$ref`-resolved schema per handle (plus
  /// `cachedSchemaForResource`) until [resetSchema]/[resetSchemas].
  JsonSchemaCache get schemaCache => _schemaCache;

  /// Drops the handle for [uri] and for every schema handle that transitively
  /// depends on it (upstream `JSONSchemaService.onResourceChange` walking
  /// `parentHandle.dependencies`); returns whether any handle with content
  /// (a cached host load, a materialized no-request-service load failure, an
  /// inline association schema, or the synthetic combined-schema handle
  /// created for several matched `fileMatch` schemas) was cleared.
  ///
  /// Clearing an inline association handle removes its inline content (like
  /// upstream `clearSchema()` clearing `unresolvedSchema`), so a later async
  /// resolution loads that URI from the host callback. The synthetic id
  /// `schemaservice://combinedSchema/<encodeURIComponent(resource)>` is reset
  /// by passing that id (or its normalized spelling); its branch handles stay
  /// cached, while resetting a branch also clears the combined handle. Every
  /// cleared handle's memoized resolved schema is dropped too (and its
  /// `cachedSchemaForResource` entry invalidated), so the next resolution
  /// re-runs `$ref` resolution, like upstream `clearSchema()` dropping
  /// `resolvedSchema`.
  bool resetSchema(String uri) => _schemaCache.resetSchema(uri);

  /// Drops every cached host schema load and resets inline-handle state to the
  /// configured [schemas] (inline associations are registered again).
  void resetSchemas() {
    _schemaCache.configure(schemas);
  }

  /// Upstream `LanguageService.configure(settings)`: always runs
  /// `JSONSchemaService.clearExternalSchemas()` first, then registers every
  /// `settings.schemas` entry through `registerExternalSchema`, and configures
  /// the validation defaults (`JSONValidation.configure`).
  ///
  /// Replaces the configured [schemas] with [schemas] (empty by default, so
  /// `configure()` without arguments clears every external schema and keeps
  /// only the bundled draft contributions, like upstream with no `schemas`
  /// setting). [diagnostics], when non-null, replaces the default
  /// [diagnosticsOptions] (pass a full `JsonDiagnosticsOptions` to mirror
  /// upstream's `validate`/`allowComments`/`comments` settings). An omitted or
  /// null [diagnostics] still runs upstream `JSONValidation.configure`: it
  /// resets `validate` and `allowComments` to their upstream defaults (both
  /// `true`, like Monaco's `jsonDefaults` / the `JSONValidation` field
  /// defaults), instead of keeping a prior `validate: false` /
  /// `allowComments: false`; the remaining options of the current
  /// [diagnosticsOptions] (explicit `comments`/`trailingCommas`/
  /// `schemaValidation`/`schemaRequest` severities and hosting callbacks) are
  /// left untouched, so `configure({schemas})` keeps matching upstream's
  /// per-document settings while resetting the two validation switches.
  ///
  /// Every external handle is replaced before the inline bodies are registered:
  /// cached and pending host loads, resolved-schema memos, mutated working
  /// copies, synthetic combined handles, dependency edges,
  /// `cachedSchemaForResource` and prior inline registrations are dropped (late
  /// completions only reach callers already awaiting them), and the bundled
  /// contributions are restored. A remote `$schema` that `$ref`s an inline (or
  /// remote) schema is therefore loaded and resolved again and sees the new
  /// content, and an unrelated external handle is cleared like upstream. Unlike
  /// this explicit reconfigure, [registerInlineSchemaAssociations]-style
  /// per-call registration stays idempotent for unchanged bodies and only acts
  /// as `configure` when a registered inline body changes.
  void configure({
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    JsonDiagnosticsOptions? diagnostics,
  }) {
    this.schemas = List<JsonSchemaAssociation>.of(schemas);
    diagnosticsOptions =
        diagnostics ??
        diagnosticsOptions.copyWith(validate: true, allowComments: true);
    _schemaCache.configure(this.schemas);
  }

  JsonSchemaRequestService? _requestServiceFor(
    JsonDiagnosticsOptions? options,
  ) {
    return options?.schemaRequestService ??
        schemaRequestService ??
        diagnosticsOptions.schemaRequestService;
  }

  JsonSchemaRelativePathResolver _relativePathResolverFor(
    JsonDiagnosticsOptions? options,
  ) {
    return options?.relativePathResolver ??
        relativePathResolver ??
        diagnosticsOptions.relativePathResolver ??
        resolveJsonSchemaRelativePath;
  }

  /// Registration metadata for [languageId].
  ///
  /// Unknown ids fall back to the `json` metadata while keeping [languageId]
  /// as the diagnostics source (matching how upstream would pass a custom
  /// language id through the JSON worker).
  JsonLanguageDefinition get language =>
      languageId == 'jsonc' ? jsoncLanguage : jsonLanguage;

  // -------------------------------------------------------------------------
  // Parsing / validation.
  // -------------------------------------------------------------------------

  /// Parses [text] into the JSONC AST without applying diagnostics options.
  JsonDocument parse(String text, {bool collectComments = true}) {
    return parseJson(
      text,
      languageId: languageId,
      collectComments: collectComments,
    );
  }

  /// Validates [text], mirroring upstream `JSONWorker.doValidation`.
  ///
  /// When a schema resolves, schema diagnostics come first: the first `$ref` /
  /// schema load error (`SchemaResolveError`, code 768; including the draft-03
  /// `"Draft-03 schemas are not supported."` error) at the `$schema` value or
  /// root start, or otherwise the unsupported-feature warnings
  /// (`SchemaUnsupportedFeature`, code 769, from [JsonSchemaResolver]'s
  /// `resolveWarnings`, reported with the `schemaRequest` severity) followed by
  /// the semantic validation problems from [JsonSchemaValidator] (default
  /// severity warning). Warnings do not skip semantic validation; resolve
  /// errors do. These are followed by parser errors (with duplicate-key
  /// warnings and configurable trailing-comma severity) and comment errors when
  /// comments are not ignored. A schema's `allowComments` /
  /// `allowTrailingCommas` (or the deprecated `allowsTrailingCommas`)
  /// suppresses the respective diagnostics.
  ///
  /// [uri] selects `fileMatch` schema associations; a root `$schema` works
  /// without it. Schema semantics are documented on [JsonSchemaValidator].
  List<JsonDiagnostic> validate(
    String text, {
    JsonDiagnosticsOptions? options,
    String? uri,
  }) {
    final JsonDiagnosticsOptions effective = options ?? diagnosticsOptions;
    if (!effective.validate) return <JsonDiagnostic>[];

    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
      collectComments: true,
    );
    final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
      document: jsonDocument,
      uri: uri,
      schemas: schemas,
    );
    return _validateWithResolution(
      document,
      jsonDocument,
      resolution,
      effective,
    );
  }

  /// Async [validate] with host schema loading.
  ///
  /// Resolves a relative `$schema` against [uri], loads remote/relative
  /// `$schema`s, matched `fileMatch` associations without inline content and
  /// transitive remote `$ref` targets through the effective
  /// [JsonSchemaRequestService]
  /// ([JsonDiagnosticsOptions.schemaRequestService], overridable by the service
  /// constructor or a non-null per-call [options] callback), and caches each
  /// requested URI on this service (including transitive targets;
  /// `resetSchema` clears a URI plus its dependents, `resetSchemas` all).
  /// Concurrent calls share one in-flight load per requested URI (upstream
  /// `SchemaHandle.unresolvedSchema` promise memoization), and a reset/clear
  /// during a pending load makes its late completion cache-free so a retry
  /// reloads from the host.
  /// Diagnostics are identical to [validate] for the resolved schema.
  ///
  /// Without a request callback this matches [validate]'s local behavior
  /// (including the upstream no-service load error). The synchronous
  /// [validate] never awaits the callback; use this method or the
  /// executor/mode path for remote loading.
  Future<List<JsonDiagnostic>> validateAsync(
    String text, {
    JsonDiagnosticsOptions? options,
    String? uri,
  }) async {
    final JsonDiagnosticsOptions effective = options ?? diagnosticsOptions;
    if (!effective.validate) return <JsonDiagnostic>[];
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
      collectComments: true,
    );
    final JsonSchemaResolution resolution = await _resolveSchema(
      document: jsonDocument,
      uri: uri,
      options: options,
    );
    return _validateWithResolution(
      document,
      jsonDocument,
      resolution,
      effective,
    );
  }

  /// Resolves the schema for [text] with host loading (no validation).
  ///
  /// Mirrors upstream `JSONSchemaService.getSchemaForResource` used by
  /// validation/completion/hover; useful to inspect `$schema` resolution and
  /// `resolveErrors` directly.
  Future<JsonSchemaResolution> resolveSchemaAsync(
    String text, {
    JsonDiagnosticsOptions? options,
    String? uri,
  }) async {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
      collectComments: true,
    );
    return _resolveSchema(document: jsonDocument, uri: uri, options: options);
  }

  Future<JsonSchemaResolution> _resolveSchema({
    required JsonDocument document,
    String? uri,
    JsonDiagnosticsOptions? options,
  }) {
    return JsonSchemaResolver.resolveAsync(
      document: document,
      uri: uri,
      schemas: schemas,
      requestService: _requestServiceFor(options),
      relativePathResolver: _relativePathResolverFor(options),
      cache: _schemaCache,
    );
  }

  /// [validate] converted to [MarkerData] the way Monaco's diagnostics adapter
  /// does (numeric codes become strings).
  List<MarkerData> validateMarkers(
    String text, {
    JsonDiagnosticsOptions? options,
    String? uri,
  }) {
    return <MarkerData>[
      for (final JsonDiagnostic diagnostic in validate(
        text,
        options: options,
        uri: uri,
      ))
        diagnostic.toMarkerData(),
    ];
  }

  /// Async [validateMarkers] with host schema loading (see [validateAsync]).
  Future<List<MarkerData>> validateMarkersAsync(
    String text, {
    JsonDiagnosticsOptions? options,
    String? uri,
  }) async {
    return <MarkerData>[
      for (final JsonDiagnostic diagnostic in await validateAsync(
        text,
        options: options,
        uri: uri,
      ))
        diagnostic.toMarkerData(),
    ];
  }

  /// Shared validation body for [validate] / [validateAsync] once the schema
  /// resolution is known.
  List<JsonDiagnostic> _validateWithResolution(
    JsonTextDocument document,
    JsonDocument jsonDocument,
    JsonSchemaResolution resolution,
    JsonDiagnosticsOptions effective,
  ) {
    // Upstream: an explicit setting maps through `toDiagnosticSeverity`
    // (where `ignore` yields `undefined`); when unset, trailing commas are
    // errors.
    MarkerSeverity? trailingCommaSeverity = effective.trailingCommas != null
        ? _severityOrNull(effective.trailingCommas)
        : MarkerSeverity.error;
    MarkerSeverity? commentSeverity = effective.comments != null
        ? _severityOrNull(effective.comments)
        : (effective.allowComments ? null : MarkerSeverity.error);

    final List<JsonDiagnostic> diagnostics = <JsonDiagnostic>[];
    final Set<String> added = <String>{};
    void addProblem(JsonDiagnostic problem) {
      final String signature =
          '${problem.range.startLineNumber} ${problem.range.startColumn} '
          '${problem.message}';
      if (added.add(signature)) diagnostics.add(problem);
    }

    void addSchemaProblem(String message, int code, MarkerSeverity severity) {
      final JsonNode? astRoot = jsonDocument.root;
      if (astRoot == null) return;
      final JsonNode? firstProperty =
          astRoot.type == JsonNodeType.object && astRoot.properties.isNotEmpty
          ? astRoot.properties.first
          : null;
      final JsonNode node =
          firstProperty != null && firstProperty.keyNode?.value == r'$schema'
          ? (firstProperty.valueNode ?? firstProperty)
          : astRoot;
      final int length = node == astRoot ? 1 : node.length;
      final start = document.positionAt(node.offset);
      final end = document.positionAt(node.offset + length);
      addProblem(
        JsonDiagnostic(
          range: Range(
            start.lineNumber,
            start.column,
            end.lineNumber,
            end.column,
          ),
          severity: severity,
          message: message,
          code: code,
          // Upstream `JSONValidation` creates schema diagnostics without a
          // source.
          source: null,
        ),
      );
    }

    if (resolution.isPresent) {
      final MarkerSeverity? schemaRequestSeverity =
          effective.schemaRequest != null
          ? _severityOrNull(effective.schemaRequest)
          : MarkerSeverity.warning;
      final MarkerSeverity? schemaValidationSeverity =
          effective.schemaValidation != null
          ? _severityOrNull(effective.schemaValidation)
          : MarkerSeverity.warning;
      if (resolution.resolveErrors.isNotEmpty) {
        // Upstream: `if (schema.errors.length) addSchemaProblem(errors[0])`
        // and semantic validation is skipped entirely.
        if (schemaRequestSeverity != null) {
          addSchemaProblem(
            resolution.resolveErrors.first,
            JsonErrorCode.schemaResolveError,
            schemaRequestSeverity,
          );
        }
      } else if (schemaValidationSeverity != null) {
        // Upstream `JSONValidation.getDiagnostics`: warnings are reported as
        // `SchemaUnsupportedFeature` (code 769) with the schemaRequest severity
        // (`addSchemaProblem` no-ops when schemaRequest is ignored) before the
        // semantic validation problems, and do not skip semantic validation.
        if (schemaRequestSeverity != null) {
          for (final String warning in resolution.resolveWarnings) {
            addSchemaProblem(
              warning,
              JsonErrorCode.schemaUnsupportedFeature,
              schemaRequestSeverity,
            );
          }
        }
        if (resolution.schemas.isNotEmpty) {
          for (final JsonDiagnostic problem in JsonSchemaValidator.validate(
            document: document,
            jsonDocument: jsonDocument,
            schemas: resolution.schemas,
            severity: schemaValidationSeverity,
          )) {
            addProblem(problem);
          }
        }
      }
      // Schema-level allowances are checked even when schema validation
      // itself is ignored, like upstream getDiagnostics.
      bool? allowsComments;
      bool? allowsTrailingCommas;
      for (final Map<String, Object?> schema in resolution.schemas) {
        // Upstream stops at the first `allOf` schema that declares a boolean:
        // `schemaAllowsComments` returns it. Mirror that across combined
        // fileMatch schemas by only considering the first non-null answer.
        allowsComments ??= jsonSchemaAllowsComments(schema);
        allowsTrailingCommas ??= jsonSchemaAllowsTrailingCommas(schema);
        if (allowsComments != null && allowsTrailingCommas != null) break;
      }
      if (allowsComments == true) commentSeverity = null;
      if (allowsTrailingCommas == true) trailingCommaSeverity = null;
    }

    for (JsonDiagnostic problem in jsonDocument.syntaxErrors) {
      if (problem.code == JsonErrorCode.trailingComma) {
        if (trailingCommaSeverity == null) continue;
        problem = problem.copyWith(severity: trailingCommaSeverity);
      }
      addProblem(problem);
    }

    if (commentSeverity != null) {
      for (final Range comment in jsonDocument.comments) {
        addProblem(
          JsonDiagnostic(
            range: comment,
            severity: commentSeverity,
            message: 'Comments are not permitted in JSON.',
            code: JsonErrorCode.commentNotPermitted,
            // Upstream creates comment diagnostics without a source.
            source: null,
          ),
        );
      }
    }
    return diagnostics;
  }

  // -------------------------------------------------------------------------
  // Formatting.
  // -------------------------------------------------------------------------

  /// Formats the whole document (upstream `format(uri, null, options)`).
  List<JsonTextEdit> format(String text, {JsonFormattingOptions? options}) {
    return JsonFormatter.format(text, options: options ?? formattingOptions);
  }

  /// Formats the lines touched by [range] (upstream
  /// `format(uri, range, options)`).
  List<JsonTextEdit> formatRange(
    String text,
    Range range, {
    JsonFormattingOptions? options,
  }) {
    return JsonFormatter.formatRange(
      text,
      range,
      options: options ?? formattingOptions,
    );
  }

  // -------------------------------------------------------------------------
  // Language features.
  // -------------------------------------------------------------------------

  /// Hierarchical document symbols (upstream `findDocumentSymbols2`).
  List<JsonDocumentSymbol> documentSymbols(String text, {int? resultLimit}) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
    );
    return JsonDocumentSymbols.find(
      document,
      jsonDocument,
      resultLimit: resultLimit,
    );
  }

  /// Folding ranges with 1-based inclusive lines.
  List<JsonFoldingRange> foldingRanges(String text, {int? rangeLimit}) {
    return JsonFoldingRangeComputer.compute(text, rangeLimit: rangeLimit);
  }

  /// Selection-range chains, one per queried position (innermost first).
  List<JsonSelectionRange> selectionRanges(
    String text,
    List<Position> positions,
  ) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
    );
    return JsonSelectionRanges.find(document, positions, jsonDocument);
  }

  /// Document colors found by matching schema `format: color` / `color-hex`.
  ///
  /// Without a matching schema this returns an empty list, exactly like the
  /// upstream JSON worker with no configured schemas.
  /// Uses the shared full schema matching traversal (upstream
  /// `findDocumentColors` calls `JSONDocument.getMatchingSchemas`).
  ///
  /// [resultLimit]/[onResultLimitExceeded] mirror upstream's
  /// `findDocumentColors(document, doc, context)`; see [JsonDocumentColors.find].
  List<JsonColorInformation> documentColors(
    String text, {
    String? uri,
    int? resultLimit,
    void Function(String? uri)? onResultLimitExceeded,
  }) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
    );
    return JsonDocumentColors.find(
      document: document,
      jsonDocument: jsonDocument,
      uri: uri,
      schemas: schemas,
      resultLimit: resultLimit,
      onResultLimitExceeded: onResultLimitExceeded,
    );
  }

  /// Async [documentColors] with host schema loading (see [validateAsync]).
  Future<List<JsonColorInformation>> documentColorsAsync(
    String text, {
    String? uri,
    int? resultLimit,
    void Function(String? uri)? onResultLimitExceeded,
  }) async {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument jsonDocument = JsonParser.parse(
      document,
      languageId: languageId,
    );
    final JsonSchemaResolution resolution = await _resolveSchema(
      document: jsonDocument,
      uri: uri,
    );
    return JsonDocumentColors.find(
      document: document,
      jsonDocument: jsonDocument,
      uri: uri,
      schemas: schemas,
      resolution: resolution,
      resultLimit: resultLimit,
      onResultLimitExceeded: onResultLimitExceeded,
    );
  }

  /// Color presentations for a color/range pair.
  List<JsonColorPresentation> colorPresentations(JsonColor color, Range range) {
    return JsonDocumentColors.presentations(color, range);
  }

  /// Completion suggestions at [position] (upstream `doComplete`).
  ///
  /// [uri] resolves `fileMatch` schema associations; a root `$schema` works
  /// without it. [includeValueTemplates] and [includeColorHexTemplates] are
  /// documented JSON-core extensions over upstream (see
  /// `json_completion.dart`); pass `false` for strict upstream parity.
  ///
  /// [supportsCommitCharacters] enables the upstream commit-character
  /// definitions; it is off by default because upstream 5.3.11 hardcodes the
  /// corresponding flag off and never emits them.
  ///
  /// [supportsMarkdown] mirrors the client capability
  /// `textDocument.completion.completionItem.documentationFormat` containing
  /// `'markdown'`. It defaults to `true` because Monaco's JSON worker passes
  /// `ClientCapabilities.LATEST` (`jsonWorker.ts:38`), so schema
  /// `markdownDescription`/`markdownEnumDescriptions` become
  /// [JsonMarkupContent] with [JsonMarkupKind.markdown]; `false` makes
  /// `fromMarkup` fall back to plain `description`/`enumDescriptions` like a
  /// client without markdown support. See `json_completion.dart`.
  ///
  /// [contributions] overrides [completionContributions] for this call. A
  /// contribution that returns a `Future` cannot be awaited by this
  /// synchronous method; use [completeAsync] for those. Synchronous
  /// contributions are invoked in registration order after the built-in
  /// property/value proposals, matching upstream `jsonCompletion.js`.
  JsonCompletionList complete(
    String text,
    Position position, {
    String? uri,
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
    bool supportsMarkdown = true,
    List<JsonCompletionContribution>? contributions,
  }) {
    return JsonCompletionComputer.complete(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
      supportsMarkdown: supportsMarkdown,
      contributions: contributions ?? completionContributions,
    );
  }

  /// Async [complete] with host schema loading (see [validateAsync]).
  ///
  /// The schema is resolved (and any relative/remote `$schema` or external
  /// `fileMatch` association loaded/cached) before completion runs, so
  /// property/value proposals use the loaded schema exactly like the local
  /// [complete] path.
  ///
  /// [contributions] (default [completionContributions]) are invoked in
  /// registration order and every future they return is awaited before the
  /// filler step, mirroring upstream `Promise.all(collectionPromises)`.
  ///
  /// [supportsMarkdown] has the same meaning and default as on [complete].
  Future<JsonCompletionList> completeAsync(
    String text,
    Position position, {
    String? uri,
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
    bool supportsMarkdown = true,
    List<JsonCompletionContribution>? contributions,
  }) async {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument doc = JsonParser.parse(document, languageId: 'json');
    final JsonSchemaResolution resolution = await _resolveSchema(
      document: doc,
      uri: uri,
    );
    return JsonCompletionComputer.completeAsync(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
      supportsMarkdown: supportsMarkdown,
      resolution: resolution,
      contributions: contributions ?? completionContributions,
    );
  }

  /// Resolves a completion item (upstream `doResolve`).
  ///
  /// With no [contributions] this returns [item] unchanged, which is what
  /// upstream does in Monaco's configuration (the JSON worker registers no
  /// completion contributions); locally resolvable schema documentation is
  /// already attached by [complete]. Contributions are consulted
  /// last-registered first, matching `JSONCompletion.doResolve`.
  JsonCompletionItem resolveCompletionItem(
    JsonCompletionItem item, {
    List<JsonCompletionResolveContribution> contributions =
        const <JsonCompletionResolveContribution>[],
  }) {
    return JsonCompletionComputer.resolve(item, contributions: contributions);
  }

  /// Async resolve for [JsonCompletionContribution] participants (upstream
  /// `doResolve`, `jsonCompletion.js:33-44`), where
  /// `resolveCompletion(item)` may return a `Future`.
  ///
  /// [contributions] defaults to [completionContributions]; each
  /// contribution's `resolveCompletion` is consulted last-registered first
  /// and the first non-null result wins. Legacy synchronous
  /// [JsonCompletionResolveContribution] callbacks may also be supplied via
  /// [resolveContributions]; they are consulted last-registered first before
  /// [contributions] (so a legacy resolver wins over a collection
  /// participant). With neither list, [item] is returned unchanged.
  Future<JsonCompletionItem> resolveCompletionItemAsync(
    JsonCompletionItem item, {
    List<JsonCompletionContribution>? contributions,
    List<JsonCompletionResolveContribution> resolveContributions =
        const <JsonCompletionResolveContribution>[],
  }) async {
    for (int i = resolveContributions.length - 1; i >= 0; i--) {
      final JsonCompletionItem? resolved = resolveContributions[i](item);
      if (resolved != null) return resolved;
    }
    return JsonCompletionComputer.resolveAsync(
      item,
      contributions: contributions ?? completionContributions,
    );
  }

  /// Hover information at [position] (upstream `doHover`), extended with AST
  /// type/key/value/path and schema type/default/const/required details.
  ///
  /// [uri] resolves `fileMatch` schema associations; a root `$schema` works
  /// without it.
  JsonHover? hover(String text, Position position, {String? uri}) {
    return JsonHoverComputer.hover(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
    );
  }

  /// Async [hover] with host schema loading (see [validateAsync]).
  Future<JsonHover?> hoverAsync(
    String text,
    Position position, {
    String? uri,
  }) async {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument doc = JsonParser.parse(document, languageId: 'json');
    final JsonSchemaResolution resolution = await _resolveSchema(
      document: doc,
      uri: uri,
    );
    return JsonHoverComputer.hover(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      resolution: resolution,
    );
  }

  static MarkerSeverity? _severityOrNull(JsonSeverity? severity) {
    switch (severity) {
      case JsonSeverity.error:
        return MarkerSeverity.error;
      case JsonSeverity.warning:
        return MarkerSeverity.warning;
      case JsonSeverity.ignore:
        return null;
      case null:
        return null;
    }
  }
}
