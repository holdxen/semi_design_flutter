// JSON / JSONC built-in language core (WP8-C, first slice).
//
// Pure-Dart language features for `json` and `jsonc`, independent of the
// controller, UI and worker:
//
//   json_language_metadata.dart   registration metadata + LanguageConfiguration
//   json_scanner.dart             JSONC scanner (jsonc-parser port)
//   json_parser.dart              AST + syntax diagnostics (jsonParser port)
//   json_diagnostics.dart         options, diagnostic records, error codes
//   json_formatter.dart           document/range formatting (jsonc-parser format)
//   json_document_symbols.dart    hierarchical document symbols
//   json_folding.dart             folding ranges (comments/regions/containers)
//   json_selection_ranges.dart    selection-range chains
//   json_colors.dart              schema-matched document colors + presentations
//   json_completion.dart          completion (schema + schema-less, JSONC)
//   json_hover.dart               hover (schema + AST type/key/value/path)
//   bundled_meta_schemas.dart     bundled draft-04/draft-07 meta-schema bodies
//   json_schema.dart              schema resolution + matching subset
//   json_schema_request.dart      host schema request seam + relative URI resolution
//   json_schema_refs.dart         schema `$ref` resolution (JSON pointers,
//                                 anchors, external absolute/relative refs)
//   json_schema_validation.dart   schema validation diagnostics (focused
//                                 keyword subset; see the module header)
//   json_utils.dart               AST path/equality/JSON-stringify helpers
//   json_language_service.dart    facade over the above (text in, values out)
//   json_provider_bindings.dart   adapters to the existing provider interfaces
//                                 and MarkerService
//   json_executor.dart            request/executor seam (sync default, injectable
//                                 async executor, timeout/cancellation policy;
//                                 no real isolate yet)
//
// This barrel is pure Dart (no `package:flutter`, no controller, no
// `Document`): the parser, formatter, symbols, folding, selection and colors
// operate on plain `String` text and 1-based `Range`/`Position` values.
// `json_provider_bindings.dart` is the integration seam that adapts results to
// the existing provider types, `json_executor.dart` is the request/executor
// seam, and `json_language_mode.dart` is the registerable mode
// (`JsonLanguageMode`) built on both; import `json_bindings.dart` explicitly so
// the pure core stays isolate-safe without Flutter/Document.
//
// Upstream baseline: Monaco 0.57.0 `src/languages/features/json` +
// `vscode-json-languageservice@5.3.11` / `jsonc-parser`, VS Code JSON
// contribution metadata. Canonical expectations captured from that
// implementation live in
// `test/monaco/languages/json/reference/upstream_json_reference.json`
// (regenerate with `test/monaco/languages/json/tools/capture_upstream.mjs`).
//
// Schema `$ref` resolution (local JSON pointers, `$defs`, `$anchor`/`$id`
// anchors, chained/recursive references, sibling-keyword merge and external
// absolute/relative references, including transitive remote schemas) is
// ported in `json_schema_refs.dart` and applied by `JsonSchemaResolver`
// before completion/hover/colors matching and validation. Host schema loading
// for remote/relative `$schema` values, external `fileMatch` associations and
// transitive remote `$ref` targets is ported in `json_schema_request.dart` +
// `JsonSchemaResolver.resolveAsync` (`JsonSchemaRefResolver.resolveAsync`):
// `JsonDiagnosticsOptions.schemaRequestService` (or the `JsonLanguageService`
// constructor) supplies a `Future<String?> Function(String uri)` callback,
// relative `$schema` values resolve against the document URI before the
// request, a remote schema's own relative `$ref`s resolve against that
// schema's absolute handle URI (upstream 5.3.11 ignores `$id` as a base and
// only uses `$id: '#anchor'` as an anchor), nested remotes/cycles/errors
// follow upstream `resolveExternalLink`, file URIs display as paths in load
// errors, and loads are cached per requested URI including transitive targets
// (`resetSchema` also invalidates transitive dependents). Schema ids are
// canonicalized like upstream `normalizeId` (`vscode-uri`
// `URI.parse(id).toString(true)`: scheme case kept, host lowercased, percent
// escapes decoded, `#`/`?` re-encoded in path/query, dot segments untouched,
// query/fragment part of the handle key), `fileMatch` resources use
// `normalizeResourceForMatching`, and relative paths use the literal-path
// `Utils.resolvePath` semantics. `resetSchema` tracks inline association
// handles too: clearing an inline-only handle returns `true`, removes its
// inline content (the next async resolve loads it from the host) and clears
// transitive dependents. `JsonLanguageService.configure(schemas: ...,
// diagnostics: ...)` / `JsonSchemaCache.configure(schemas)` mirror upstream
// `LanguageService.configure`: clear every external handle
// (`clearExternalSchemas`) before re-registering the new settings' inline
// bodies, so resolved/loading dependents and unrelated external handles are
// reloaded; a changed inline body supplied to `registerInlineSchemaAssociations`
// is treated the same way, while unchanged bodies stay idempotent. The
// synchronous
// service entry points cannot
// await a request; `validateAsync` / `completeAsync` / `hoverAsync` /
// `documentColorsAsync` (and the executor/mode/provider path) use it, and the
// sync entry points keep the local-association behavior (external `$ref`s
// must point at registered schemas there). Schema validation
// diagnostics are a focused subset in `json_schema_validation.dart`
// (type/enum/const/required/object/array/number/string/composition keywords
// plus resolve errors and schema-selected comment/trailing-comma allowances;
// supported keywords and remaining gaps are documented there). Schema
// roots using draft-03 report the upstream "Draft-03 schemas are not
// supported." error (code 768, skipping semantic validation), and unsupported
// meta-schema features (`$recursiveRef`, `$dynamicRef`, plus
// `$recursiveAnchor`/`$dynamicAnchor` when an anchor `$ref` triggers anchor
// collection) report the upstream code 769 warning before semantic validation
// (see `json_schema_validation.dart` / `json_schema_refs.dart`).
// Completion/hover/document-color schema *matching* shares that validation
// traversal with a schema collector (`JsonSchemaMatcher` ->
// `JsonSchemaValidator.matchingSchemas`, mirroring upstream
// `JSONDocument.getMatchingSchemas`), so `not` inversion, `if`/`then`/`else`,
// `dependentSchemas`/`dependencies` and `anyOf`/`oneOf` best-branch selection,
// `unevaluatedProperties`/`unevaluatedItems` schema matches and `contains`'s
// no-op item matching (no item matches collected) match upstream; document
// colors filter the same matches for `format: color`/`color-hex` string nodes
// (see `json_colors.dart`). Bundled `http://json-schema.org/draft-04/schema#`
// and `draft-07/schema#` meta-schema bodies are ported verbatim in
// `bundled_meta_schemas.dart` and resolved like upstream
// `schemaContributions.schemas` (no host request; reset/override semantics in
// `json_schema.dart`). Not in this slice: tokenization (existing
// `json_tokenizer.dart`), a real worker/isolate transport (`json_executor.dart`
// only defines the executor seam), on-type formatting and controller/UI wiring. Completion/hover deviations and
// extensions are documented in `json_completion.dart` / `json_hover.dart`;
// completion contributions are included ([JsonCompletionContribution]:
// property/value/default collection hooks with upstream `uri`/`location`/
// `currentWord`/`addValue`/`isLast`/`propertyKey` arguments and a
// [JsonCompletionCollector], awaited by `completeAsync`), and completion
// resolve (`doResolve`) is included (identity unless resolve contributions are
// registered, as in Monaco's configuration). Completion items carry the full
// LSP `CompletionItemKind` range (1..25; built-in JSON emits Module/Property/
// Value, contributions can use any) and LSP `MarkupContent`-shaped
// `documentation` (`plaintext`/`markdown` + `value`; schema
// `markdownDescription`/`markdownEnumDescriptions` become markdown when
// `supportsMarkdown` is true, the default matching Monaco's JSON worker
// `ClientCapabilities.LATEST`); the provider binding flattens
// `documentation.value` onto the package's `String?` completion documentation.

export 'bundled_meta_schemas.dart';
export 'json_colors.dart';
export 'json_completion.dart';
export 'json_diagnostics.dart';
export 'json_document_symbols.dart';
export 'json_folding.dart';
export 'json_formatter.dart';
export 'json_hover.dart';
export 'json_language_metadata.dart';
export 'json_language_service.dart';
export 'json_parser.dart';
export 'json_scanner.dart';
export 'json_schema.dart';
export 'json_schema_request.dart';
export 'json_schema_refs.dart';
export 'json_schema_validation.dart';
export 'json_selection_ranges.dart';
export 'json_text_document.dart';
export 'json_utils.dart';
