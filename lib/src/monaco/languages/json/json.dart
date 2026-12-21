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
//   json_schema.dart              schema resolution + matching subset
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
// absolute/relative references to locally registered schemas) is ported in
// `json_schema_refs.dart` and applied by `JsonSchemaResolver.resolve` before
// completion/hover/colors matching and validation. Schema validation
// diagnostics are a focused subset in `json_schema_validation.dart`
// (type/enum/const/required/object/array/number/string/composition keywords
// plus resolve errors and schema-selected comment/trailing-comma allowances;
// supported keywords and remaining gaps are documented there).
// Completion/hover schema *matching* shares that validation traversal with a
// schema collector (`JsonSchemaMatcher` -> `JsonSchemaValidator.matchingSchemas`,
// mirroring upstream `JSONDocument.getMatchingSchemas`), so `not` inversion,
// `if`/`then`/`else`, `dependentSchemas`/`dependencies` and `anyOf`/`oneOf`
// best-branch selection match upstream; document colors keep a separate
// focused traversal (see `json_colors.dart`). Not in this slice: remote schema
// loading (an external `$ref` must point at a registered schema), relative
// `$schema` resolution, `unevaluatedProperties`/`unevaluatedItems`/`contains`/
// `format` validation and 769 warnings, completion collection contributions,
// tokenization (existing `json_tokenizer.dart`), a real worker/isolate
// transport (`json_executor.dart` only defines the executor seam), on-type
// formatting and controller/UI wiring. Completion/hover deviations and
// extensions are documented in `json_completion.dart` / `json_hover.dart`;
// completion resolve (`doResolve`) is included (identity unless resolve
// contributions are registered, as in Monaco's configuration).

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
export 'json_schema_refs.dart';
export 'json_schema_validation.dart';
export 'json_selection_ranges.dart';
export 'json_text_document.dart';
export 'json_utils.dart';
