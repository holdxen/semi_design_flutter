// Diagnostics options, diagnostic records and marker conversion for CSS.
//
// Mirrors the relevant parts of `vscode-css-languageservice` (the package
// Monaco 0.57's CSS worker drives):
//   * `LanguageSettings` / `Options` from Monaco
//     `src/languages/features/css/register.ts` (`validate` + `lint` rule
//     severities; defaults are `cssDefaults.options`).
//   * Parse-error and lint rule ids/messages from `parser/cssErrors.js` and
//     `services/lintRules.js`; codes are upstream strings such as
//     `css-rcurlyexpected` and `emptyRules` (Monaco keeps string codes in
//     marker data, unlike the numeric JSON codes).
//   * All diagnostics use `source: 'css'` and 1-based ranges (upstream LSP
//     ranges are 0-based and shifted by one).
//
// Implemented coverage (see `css_parser.dart` / `css_scss_less_parser.dart` /
// `css_language_service.dart`):
//   * CSS parse errors: unclosed `{`/`}`/`[`/`(`/string/comment, missing
//     `:`/`;`, missing value, missing `{`, unexpected tokens/at-rules,
//     `@media` without query, stray closing delimiters;
//   * SCSS/LESS boundary errors (contained subset, captured from the upstream
//     SCSS/LESS parsers in `reference/upstream_scss_less_validation_reference.json`):
//     declaration/`$var`/LESS `@var` missing `:` or value, unclosed rule or
//     at-rule/mixin/function block, stray `}` and missing `{`, missing
//     `@mixin`/`@function` name / `(` / body, parameter default missing value,
//     and the SCSS `@for`/`@each`/`@if`/`@while` prelude errors
//     (`css-varnameexpected`, `scss-fromexpected`, `scss-throughexpected`,
//     `css-expressionexpected`);
//   * lint rules: `emptyRules`, `duplicateProperties`, `unknownProperties`,
//     `unknownAtRules`, `unknownVendorSpecificProperties` (default ignore).
//     `unknownAtRules` / `unknownProperties` follow the upstream SCSS/LESS
//     parsers' recognizers: SCSS control/mixin/module directives, LESS
//     `@plugin`/`@import-once`, `@return` inside `@function`, `@else` after
//     `@if`, declarations without a value, and interpolated property names are
//     not reported as unknown. `source` is the document language id
//     (`css`/`scss`/`less`) as upstream does.
//
// Parse-error deviations (captured from vscode-css-languageservice@6.2.14 in
// `test/monaco/languages/css/reference/upstream_css_reference.json` and the
// SCSS/LESS reference): the Dart parser reports its own recovery ids for
// unterminated blocks (`css-rcurlyexpected` vs upstream `css-semicolonexpected`),
// omits upstream's extra `css-semicolonexpected` for a missing colon, and
// reports unclosed string/comment diagnostics that upstream does not. Lint
// rules, formatting, document symbols, folding, document colors and color
// presentations match upstream on the captured cases.
//
// SCSS/LESS validation is a contained slice, not a port of the full upstream
// SCSS/LESS parsers: the wave128 completion parser models variables/mixins/
// functions/interpolation/control at-rules tolerantly, and only emits the
// errors listed above. Remaining deviations (missing-semicolon recovery and
// its cascade, malformed interpolation recovery, `@include` without a name,
// unclosed function parentheses, function bodies containing declarations,
// `@use`/`@forward`/`@plugin` prelude validation, invalid hex values, and the
// inherited unclosed string/comment lexical extensions) are recorded per
// fixture in `upstream_scss_less_validation_reference.json` (`covered: false`
// with a `note`) and asserted as known deviations by
// `css_scss_less_validation_test.dart`.
//
// Not implemented (documented deviations; options exist so callers can see
// the upstream defaults, but these rules never emit diagnostics):
//   `compatibleVendorPrefixes`, `vendorPrefix`, `importStatement`, `boxModel`,
//   `universalSelector`, `zeroUnits`, `fontFaceProperties`, `hexColorLength`,
//   `argumentsInColorFunction`, `ieHack`, `propertyIgnoredDueToDisplay`,
//   `important`, `float`, `idSelector`.
//
// Pure Dart: only `Range` and the pure marker types.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';

/// Upstream lint rule severity (`'ignore' | 'warning' | 'error'`).
enum CssLintSeverity { ignore, warning, error }

/// Upstream lint rule configuration (`Options.lint` in Monaco's CSS feature).
///
/// Defaults are Monaco's `cssDefaults.options.lint` (2026-12 baseline of the
/// local Monaco 0.57 checkout): duplicate/empty/unknown rules warn,
/// `hexColorLength`/`argumentsInColorFunction` are errors, the rest ignore.
class CssLintOptions {
  const CssLintOptions({
    this.compatibleVendorPrefixes = CssLintSeverity.ignore,
    this.vendorPrefix = CssLintSeverity.warning,
    this.duplicateProperties = CssLintSeverity.warning,
    this.emptyRules = CssLintSeverity.warning,
    this.importStatement = CssLintSeverity.ignore,
    this.boxModel = CssLintSeverity.ignore,
    this.universalSelector = CssLintSeverity.ignore,
    this.zeroUnits = CssLintSeverity.ignore,
    this.fontFaceProperties = CssLintSeverity.warning,
    this.hexColorLength = CssLintSeverity.error,
    this.argumentsInColorFunction = CssLintSeverity.error,
    this.unknownProperties = CssLintSeverity.warning,
    this.unknownAtRules = CssLintSeverity.warning,
    this.ieHack = CssLintSeverity.ignore,
    this.unknownVendorSpecificProperties = CssLintSeverity.ignore,
    this.propertyIgnoredDueToDisplay = CssLintSeverity.warning,
    this.important = CssLintSeverity.ignore,
    this.float = CssLintSeverity.ignore,
    this.idSelector = CssLintSeverity.ignore,
  });

  final CssLintSeverity compatibleVendorPrefixes;
  final CssLintSeverity vendorPrefix;
  final CssLintSeverity duplicateProperties;
  final CssLintSeverity emptyRules;
  final CssLintSeverity importStatement;
  final CssLintSeverity boxModel;
  final CssLintSeverity universalSelector;
  final CssLintSeverity zeroUnits;
  final CssLintSeverity fontFaceProperties;
  final CssLintSeverity hexColorLength;
  final CssLintSeverity argumentsInColorFunction;
  final CssLintSeverity unknownProperties;
  final CssLintSeverity unknownAtRules;
  final CssLintSeverity ieHack;
  final CssLintSeverity unknownVendorSpecificProperties;
  final CssLintSeverity propertyIgnoredDueToDisplay;
  final CssLintSeverity important;
  final CssLintSeverity float;
  final CssLintSeverity idSelector;

  /// All rules ignored.
  static const CssLintOptions none = CssLintOptions(
    compatibleVendorPrefixes: CssLintSeverity.ignore,
    vendorPrefix: CssLintSeverity.ignore,
    duplicateProperties: CssLintSeverity.ignore,
    emptyRules: CssLintSeverity.ignore,
    importStatement: CssLintSeverity.ignore,
    boxModel: CssLintSeverity.ignore,
    universalSelector: CssLintSeverity.ignore,
    zeroUnits: CssLintSeverity.ignore,
    fontFaceProperties: CssLintSeverity.ignore,
    hexColorLength: CssLintSeverity.ignore,
    argumentsInColorFunction: CssLintSeverity.ignore,
    unknownProperties: CssLintSeverity.ignore,
    unknownAtRules: CssLintSeverity.ignore,
    ieHack: CssLintSeverity.ignore,
    unknownVendorSpecificProperties: CssLintSeverity.ignore,
    propertyIgnoredDueToDisplay: CssLintSeverity.ignore,
    important: CssLintSeverity.ignore,
    float: CssLintSeverity.ignore,
    idSelector: CssLintSeverity.ignore,
  );
}

/// Diagnostic configuration, mirroring Monaco's `cssDefaults.options`.
class CssDiagnosticsOptions {
  const CssDiagnosticsOptions({
    this.validate = true,
    this.lint = const CssLintOptions(),
    this.useDefaultDataProvider = true,
  });

  /// Whether validation runs at all (upstream `validate: false` -> `[]`).
  final bool validate;

  /// Lint rule severities.
  final CssLintOptions lint;

  /// Whether the default CSS data (property/at-rule/pseudo names) is consulted
  /// for `unknownProperties` / `unknownAtRules`. Custom data providers are out
  /// of scope for this slice; pass `false` to skip data-driven unknown checks.
  final bool useDefaultDataProvider;

  /// Monaco `cssDefaults.options` defaults.
  static const CssDiagnosticsOptions css = CssDiagnosticsOptions();
}

/// Upstream CSS diagnostic / parse error ids used by this implementation.
abstract final class CssErrorCode {
  // Parse errors (`parser/cssErrors.js`).
  static const String ruleOrSelectorExpected = 'css-ruleorselectorexpected';
  static const String colonExpected = 'css-colonexpected';
  static const String semiColonExpected = 'css-semicolonexpected';
  static const String propertyValueExpected = 'css-propertyvalueexpected';
  static const String leftCurlyExpected = 'css-lcurlyexpected';
  static const String rightCurlyExpected = 'css-rcurlyexpected';
  static const String rightSquareBracketExpected = 'css-lbracketexpected';
  static const String rightParenthesisExpected = 'css-rparentexpected';
  static const String mediaQueryExpected = 'css-mediaqueryexpected';
  static const String selectorExpected = 'css-selectorexpected';
  static const String unknownAtRule = 'css-unknownatrule';
  static const String identifierExpected = 'css-identifierexpected';
  static const String variableNameExpected = 'css-varnameexpected';
  static const String variableValueExpected = 'css-varvalueexpected';
  static const String expressionExpected = 'css-expressionexpected';
  static const String leftParentExpected = 'css-lparentexpected';
  static const String stringLiteralExpected = 'css-stringliteralexpected';
  static const String uriOrStringExpected = 'css-uriorstringexpected';
  static const String scssFromExpected = 'scss-fromexpected';
  static const String scssThroughOrToExpected = 'scss-throughexpected';

  // Extensions beyond upstream (`vscode-css-languageservice` silently tolerates
  // these; the task requires reporting them explicitly).
  static const String unclosedString = 'css-unclosedstring';
  static const String unclosedComment = 'css-unclosedcomment';
  static const String invalidValue = 'css-invalidvalue';

  // Lint rules (`services/lintRules.js`).
  static const String duplicateProperties = 'duplicateProperties';
  static const String emptyRules = 'emptyRules';
  static const String unknownProperties = 'unknownProperties';
  static const String unknownAtRules = 'unknownAtRules';
  static const String unknownVendorSpecificProperties =
      'unknownVendorSpecificProperties';
}

/// One CSS validation problem with this package's 1-based [Range].
class CssDiagnostic {
  const CssDiagnostic({
    required this.range,
    required this.severity,
    required this.message,
    required this.code,
    this.source = 'css',
  });

  final Range range;
  final MarkerSeverity severity;
  final String message;

  /// Upstream string code (`css-rcurlyexpected`, `emptyRules`, ...).
  final String code;

  /// Upstream `Diagnostic.source`; the CSS service sets the document language
  /// id, i.e. `css`.
  final String? source;

  /// Converts to [MarkerData] the way Monaco's diagnostics adapter does: the
  /// string code is kept as-is and the range stays 1-based.
  MarkerData toMarkerData() {
    return MarkerData(
      range: range,
      severity: severity,
      message: message,
      source: source,
      code: code,
    );
  }

  @override
  String toString() =>
      'CssDiagnostic(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, ${severity.name}, '
      '$code, "$message")';
}
