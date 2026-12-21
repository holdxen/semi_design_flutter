// JsonLanguageService: the pure-Dart JSON/JSONC language core.
//
// Mirrors the JSON worker surface the Monaco JSON feature delegates to
// `vscode-json-languageservice` (`src/languages/features/json/jsonWorker.ts` /
// `jsonMode.ts`) for the capabilities in this slice:
//
//   validation        -> `validate` / `validateMarkers`
//   formatting        -> `format`
//   range formatting  -> `formatRange`
//   document symbols  -> `documentSymbols`
//   folding ranges    -> `foldingRanges`
//   selection ranges  -> `selectionRanges`
//   document colors   -> `documentColors`
//   color presentation-> `colorPresentations`
//   completion        -> `complete`
//   completion resolve -> `resolveCompletionItem`
//   hover             -> `hover`
//
// Not in this slice (see the file header of each module and the WP8 design):
// remote schema loading (schema `$ref`s are resolved against locally
// registered associations; see `json_schema_refs.dart`), relative `$schema`
// resolution, completion collection contributions, and worker/isolate
// transport. Schema validation diagnostics are a focused subset
// (`json_schema_validation.dart`); its remaining gaps are listed there.
// Tokenization already lives in
// `lib/src/monaco/languages/json_tokenizer.dart`. Completion resolve
// (`doResolve`) is the identity unless a resolve contribution is supplied,
// matching what upstream does when no contributions are registered (Monaco's
// JSON worker registers none); see `json_completion.dart`.
//
// The service takes plain `String` text and returns pure-Dart value objects
// (existing `Range`/`Position`/`MarkerData`/`LanguageConfiguration` plus the
// `Json*` types in this directory). It never touches `Document`, the
// controller, Flutter or a worker, so it can run inside an isolate and be
// bound to the existing provider registries later (see
// `json_provider_bindings.dart`).
//
// Deviations from upstream (all intentional, documented in tests):
//   * Documented schema support for `documentColors` is a color-matching
//     subset (no `not`/`if`/`then`/`else`/`dependentSchemas`/`anyOf`/`oneOf`/
//     `unevaluatedProperties` matching); schema `$ref`s are resolved by the
//     shared `JsonSchemaResolver`.
//   * `findDocumentSymbols2`'s `keybindings.json` special case is not ported.
//   * `resultLimit` callbacks (`onResultLimitExceeded`) and folding
//     `onRangeLimitExceeded` callbacks are not modelled.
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
//   * Schema resolution is local-only: `$schema` ids and `fileMatch` globs
//     against a URI (no remote loading or relative `$schema` resolution);
//     schema `$ref`s (local JSON pointers, `$defs`, anchors, chained/recursive
//     refs, sibling merge, external absolute/relative refs to registered
//     schemas) are resolved (`json_schema_refs.dart`); completion/hover
//     matching follows upstream `getMatchingSchemas` through the shared
//     validation traversal (`not` inversion, `if`/`then`/`else`,
//     `dependentSchemas`, `anyOf`/`oneOf` best-branch selection; see
//     `json_schema.dart` and `json_schema_validation.dart`), while
//     `documentColors` keeps its own focused traversal.
//   * `validate` runs the focused schema validation subset from
//     `json_schema_validation.dart` (type/enum/required/structural/composition
//     keywords; see that file for supported keywords and remaining gaps). A
//     document `$schema` with no locally registered schema content reports the
//     upstream no-request-service load error. `uri` selects `fileMatch`
//     associations; without it only a root `$schema` selects a schema.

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
import 'json_schema_validation.dart';
import 'json_selection_ranges.dart';
import 'json_text_document.dart';

class JsonLanguageService {
  JsonLanguageService({
    this.languageId = 'json',
    JsonDiagnosticsOptions? diagnostics,
    this.schemas = const <JsonSchemaAssociation>[],
    this.formattingOptions = const JsonFormattingOptions(),
  }) : diagnosticsOptions =
           diagnostics ??
           (languageId == 'jsonc'
               ? JsonDiagnosticsOptions.jsonc
               : JsonDiagnosticsOptions.json);

  /// Language id used as the diagnostics source (`json` or `jsonc`).
  final String languageId;

  /// Default diagnostics options; per-call overrides can be passed to
  /// [validate].
  final JsonDiagnosticsOptions diagnosticsOptions;

  /// Schema associations used by [documentColors].
  final List<JsonSchemaAssociation> schemas;

  /// Default formatting options.
  final JsonFormattingOptions formattingOptions;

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
  /// schema load error (`SchemaResolveError`, code 768) at the `$schema` value
  /// or root start, or otherwise the semantic validation problems from
  /// [JsonSchemaValidator] (default severity warning). These are followed by
  /// parser errors (with duplicate-key warnings and configurable
  /// trailing-comma severity) and comment errors when comments are not
  /// ignored. A schema's `allowComments` / `allowTrailingCommas` (or the
  /// deprecated `allowsTrailingCommas`) suppresses the respective diagnostics.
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

    final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
      document: jsonDocument,
      uri: uri,
      schemas: schemas,
    );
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
      } else if (schemaValidationSeverity != null &&
          resolution.schemas.isNotEmpty) {
        for (final JsonDiagnostic problem in JsonSchemaValidator.validate(
          document: document,
          jsonDocument: jsonDocument,
          schemas: resolution.schemas,
          severity: schemaValidationSeverity,
        )) {
          addProblem(problem);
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
  List<JsonColorInformation> documentColors(String text, {String? uri}) {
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
  JsonCompletionList complete(
    String text,
    Position position, {
    String? uri,
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
  }) {
    return JsonCompletionComputer.complete(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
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
