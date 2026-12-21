// Diagnostics options, diagnostic records and marker conversion for JSON/JSONC.
//
// Mirrors the relevant parts of `vscode-json-languageservice`:
//   * `DiagnosticsOptions` (`allowComments`, `comments`, `trailingCommas`,
//     `validate`) and the document-level `LanguageSettings`
//     (`schemaValidation`, `schemaRequest`) — see `jsonLanguageTypes.d.ts` in
//     the upstream package and `jsonValidation.js`.
//   * `ErrorCode` numeric values (`jsonLanguageTypes.js`), which the Monaco
//     diagnostics adapter turns into string marker codes.
//   * Diagnostic ranges are 1-based (Monaco/Flutter coordinates); upstream LSP
//     ranges are 0-based and shifted by one.
//
// Defaults:
//   * `JsonDiagnosticsOptions.json`  = Monaco `jsonDefaults`: comments are
//     errors, trailing commas are errors (see
//     `monaco-editor/src/languages/features/json/register.ts`).
//   * `JsonDiagnosticsOptions.jsonc` = VS Code json-language-features server
//     defaults for `jsonc`: comments ignored, trailing commas warnings (see
//     `extensions/json-language-features/server/src/jsonServer.ts`).
//   * `schemaValidation` / `schemaRequest` are `null` by default, which the
//     validation path treats as upstream's warning severity for schema
//     validation and schema load/resolve problems.
//   * `schemaRequestService` / `relativePathResolver` are the host hook for
//     remote/relative `$schema` loading (upstream `SchemaRequestService` +
//     `WorkspaceContextService.resolveRelativePath`). They are consumed by
//     `JsonLanguageService`'s async entry points and the executor/mode path;
//     see `json_schema_request.dart`. A service-level callback passed to the
//     `JsonLanguageService` constructor takes precedence over this default,
//     and a non-null per-call `validate` override takes precedence over both.
//
// Pure Dart: only depends on `Range` and the pure marker types.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import 'json_schema_request.dart';

/// Upstream `SeverityLevel` for the configurable diagnostic categories.
enum JsonSeverity { error, warning, ignore }

/// Diagnostic configuration, mirroring upstream `DiagnosticsOptions`.
///
/// [allowComments] only applies when [comments] is `null` (upstream: the
/// explicit `comments` setting overrides `allowComments`).
class JsonDiagnosticsOptions {
  const JsonDiagnosticsOptions({
    this.validate = true,
    this.allowComments = true,
    this.comments,
    this.trailingCommas,
    this.schemaValidation,
    this.schemaRequest,
    this.schemaRequestService,
    this.relativePathResolver,
  });

  /// Whether validation runs at all.
  final bool validate;

  /// Whether comments are tolerated *unless* [comments] is set.
  final bool allowComments;

  /// Severity reported for comments; `null` means "use [allowComments]".
  final JsonSeverity? comments;

  /// Severity reported for trailing commas; `null` means error.
  final JsonSeverity? trailingCommas;

  /// Severity reported for schema validation problems (upstream
  /// `LanguageSettings.schemaValidation`); `null` means warning. `ignore`
  /// skips semantic schema validation entirely (syntax/policy diagnostics still
  /// run).
  final JsonSeverity? schemaValidation;

  /// Severity reported for problems loading/resolving the document schema
  /// (upstream `LanguageSettings.schemaRequest`); `null` means warning.
  /// `ignore` suppresses schema resolve diagnostics (schema validation is then
  /// skipped, like upstream `schema.errors.length` taking precedence).
  final JsonSeverity? schemaRequest;

  /// Host callback that loads remote/relative schemas (upstream
  /// `LanguageServiceParams.schemaRequestService` / `SchemaRequestService`).
  ///
  /// Only the async JSON entry points (`JsonLanguageService.validateAsync`,
  /// `validateMarkersAsync`, `completeAsync`, `hoverAsync`,
  /// `documentColorsAsync`, `resolveSchemaAsync`) and the executor/mode path
  /// can await a request. `null` means "no schema request service": documents
  /// whose `$schema` (or matched `fileMatch` association without inline
  /// content) cannot be resolved locally report upstream's
  /// `Unable to load schema from '…'. No schema request service available`
  /// error. The synchronous entry points never call it.
  final JsonSchemaRequestService? schemaRequestService;

  /// Resolver for relative `$schema` values against the document URI (and for
  /// relative `$ref`s inside loaded schemas), mirroring upstream
  /// `WorkspaceContextService.resolveRelativePath`. `null` uses
  /// [resolveJsonSchemaRelativePath] (the VS Code JSON server / Monaco worker
  /// implementation).
  final JsonSchemaRelativePathResolver? relativePathResolver;

  /// Monaco `jsonDefaults` (allowComments=true, comments=error,
  /// trailingCommas=error).
  static const JsonDiagnosticsOptions json = JsonDiagnosticsOptions(
    allowComments: true,
    comments: JsonSeverity.error,
    trailingCommas: JsonSeverity.error,
  );

  /// VS Code `jsonc` server defaults (comments ignored, trailing commas
  /// warnings). `allowComments: true` keeps the raw parser lenient; the
  /// explicit `comments: ignore` is what actually suppresses comment errors.
  static const JsonDiagnosticsOptions jsonc = JsonDiagnosticsOptions(
    allowComments: true,
    comments: JsonSeverity.ignore,
    trailingCommas: JsonSeverity.warning,
  );

  static const Object _unset = Object();

  JsonDiagnosticsOptions copyWith({
    bool? validate,
    bool? allowComments,
    Object? comments = _unset,
    Object? trailingCommas = _unset,
    Object? schemaValidation = _unset,
    Object? schemaRequest = _unset,
    Object? schemaRequestService = _unset,
    Object? relativePathResolver = _unset,
  }) {
    return JsonDiagnosticsOptions(
      validate: validate ?? this.validate,
      allowComments: allowComments ?? this.allowComments,
      comments: identical(comments, _unset)
          ? this.comments
          : comments as JsonSeverity?,
      trailingCommas: identical(trailingCommas, _unset)
          ? this.trailingCommas
          : trailingCommas as JsonSeverity?,
      schemaValidation: identical(schemaValidation, _unset)
          ? this.schemaValidation
          : schemaValidation as JsonSeverity?,
      schemaRequest: identical(schemaRequest, _unset)
          ? this.schemaRequest
          : schemaRequest as JsonSeverity?,
      schemaRequestService: identical(schemaRequestService, _unset)
          ? this.schemaRequestService
          : schemaRequestService as JsonSchemaRequestService?,
      relativePathResolver: identical(relativePathResolver, _unset)
          ? this.relativePathResolver
          : relativePathResolver as JsonSchemaRelativePathResolver?,
    );
  }
}

/// Upstream `ErrorCode` numeric values used by the JSON service.
abstract final class JsonErrorCode {
  static const int undefined = 0;

  // Schema validation errors (upstream `ErrorCode`).
  static const int enumValueMismatch = 1;
  static const int deprecated = 2;

  // Scanner errors.
  static const int unexpectedEndOfComment = 257;
  static const int unexpectedEndOfString = 258;
  static const int unexpectedEndOfNumber = 259;
  static const int invalidUnicode = 260;
  static const int invalidEscapeCharacter = 261;
  static const int invalidCharacter = 262;

  // Parser errors.
  static const int propertyExpected = 513;
  static const int commaExpected = 514;
  static const int colonExpected = 515;
  static const int valueExpected = 516;
  static const int commaOrCloseBracketExpected = 517;
  static const int commaOrCloseBraceExpected = 518;
  static const int trailingComma = 519;
  static const int duplicateKey = 520;
  static const int commentNotPermitted = 521;
  static const int propertyKeysMustBeDoublequoted = 528;

  // Schema load/resolve and unsupported-feature errors.
  static const int schemaResolveError = 768;
  static const int schemaUnsupportedFeature = 769;
}

/// One validation problem, mirroring upstream `jsonService.Diagnostic` with the
/// coordinates converted to this package's 1-based [Range].
class JsonDiagnostic {
  const JsonDiagnostic({
    required this.range,
    required this.severity,
    required this.message,
    required this.code,
    this.source,
  });

  final Range range;
  final MarkerSeverity severity;
  final String message;

  /// Upstream numeric `ErrorCode`; `0` is the upstream `Undefined` code.
  final int code;

  /// Upstream `Diagnostic.source`. Syntax errors carry the document language
  /// id (`json`/`jsonc`); comment errors and duplicate-key warnings are created
  /// without a source upstream, so they stay `null` here too.
  final String? source;

  JsonDiagnostic copyWith({MarkerSeverity? severity, String? source}) {
    return JsonDiagnostic(
      range: range,
      severity: severity ?? this.severity,
      message: message,
      code: code,
      source: source ?? this.source,
    );
  }

  /// Converts to [MarkerData] the way Monaco's `DiagnosticsAdapter` does:
  /// numeric codes become strings, the range stays 1-based, and [source] is
  /// passed through.
  MarkerData toMarkerData() {
    return MarkerData(
      range: range,
      severity: severity,
      message: message,
      source: source,
      code: '$code',
    );
  }

  @override
  String toString() =>
      'JsonDiagnostic(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, ${severity.name}, '
      'code $code, "$message")';
}
