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
//     `css-expressionexpected`), plus wave136's `@include` missing name
//     (`css-identifierexpected` + block `css-semicolonexpected`),
//     unclosed function parentheses (`css-rparentexpected` /
//     LESS `css-expressionexpected`), `@function`-body declarations
//     (`css-rcurlyexpected` + Stylesheet `css-ruleorselectorexpected`),
//     SCSS nested properties and `@use`/`@forward` prelude errors
//     (`css-unknownkeyword`, `css-idorwildcardexpected`,
//     `css-idorvarexpected`, `css-wildcardexpected`,
//     `css-varvalueexpected`, `css-varnameexpected`);
//   * wave137 value-continuation / term-grammar errors: next-line nested
//     selectors and SCSS at-keywords end the value (`css-semicolonexpected`
//     at the selector/at-keyword token) while the declarations-loop resync
//     leaves the stop's `}` to the Stylesheet (`css-ruleorselectorexpected`
//     first); LESS `@media (...)` is a variable + parenthesised value
//     (`css-rparentexpected` at the feature colon); operators with a missing
//     right term (`css-termexpected`); SCSS map/list values
//     (`css-expressionexpected`); named grid lines (`css-lbracketexpected`);
//     SCSS module-member failures (`css-idorvarexpected`); missing-value
//     declarations (`css-propertyvalueexpected` at the token, no consuming
//     resync in `_parseDeclaration`); `!important` / SCSS `!default` /
//     `!global` suffixes (unknown flags -> `css-unknownkeyword`);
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
// SCSS/LESS reference): the Dart parser omits upstream's extra
// `css-semicolonexpected` for a missing colon, the CSS parser reports missing
// semicolons between declarations at the next property as an extension, and it
// reports unclosed string/comment diagnostics that upstream does not. Lint
// rules, formatting, document symbols, folding, document colors and color
// presentations match upstream on the captured cases.
//
// SCSS/LESS validation is a contained slice, not a port of the full upstream
// SCSS/LESS parsers: the wave128 completion parser models variables/mixins/
// functions/interpolation/control at-rules tolerantly, and only emits the
// errors listed above. Wave134 closed the LESS interpolation missing-semicolon
// path (`@x: foo; a { width: foo-@{x} }` reports `css-ruleorselectorexpected`
// then `css-semicolonexpected`), the `${...}` declaration/variable-value
// recovery (including the missing-variable-value resync to EOF), and top-level
// SCSS missing-semicolon recovery. Wave135 generalised the declarations-loop
// recovery to upstream `_needsSemicolonAfter` + `resync([SemiColon, CurlyR])`:
// a declaration, variable declaration or `@include` without `;` reports
// `css-semicolonexpected` at the current token and consumes the next `;` or
// `}` (so `a { color: red\n background: blue; }` matches upstream exactly,
// including the `red background` value and the Stylesheet's trailing
// `css-ruleorselectorexpected`). The LESS top-level cascade
// (`@c: red\na { color: @c; }`) now keeps `@c` inside the recovery ruleset's
// `: @c;` resync span, so it is a variable reference, not an `UnknownAtRule`
// (no `unknownAtRules` lint), and value-position malformed/unclosed SCSS
// interpolation recovery matches upstream (`#{$}` reports
// `css-expressionexpected` at `$` before the Stylesheet's stray-`}` rule
// error; `#{$c; }` reports `css-rcurlyexpected` at `;`; empty `#{}` stays
// valid). Invalid SCSS hex values (`#12`, `#ff`, `#12345`, `#ggg`) now fail
// the value expression like upstream's `_parseHexColor` regexp:
// `css-propertyvalueexpected` at the hash, then the declarations-loop
// missing-semicolon resync (consume `#12;`) and the Stylesheet's stray-`}`
// rule error; after a valid value the marker is `css-semicolonexpected` at
// the hash; at EOF / before `}` only `css-propertyvalueexpected` is
// reported. LESS keeps tolerating `#12` as its mixin-reference term and
// `url(#12)` is a URI literal. Wave136 closed the last 13 recorded deviations:
//   * `@include` without a name (and `@include m.` with no second identifier):
//     `css-identifierexpected` at the current token + `resync([CurlyR])`
//     (first `}` consumed; `;` is not a stop), with the parent block's
//     `css-semicolonexpected` marker listed first (pre-order, including when
//     it falls at EOF);
//   * unclosed function parentheses: SCSS `css-rparentexpected` at the
//     current token; LESS accepts `,`/`;` argument separators and reports
//     `css-expressionexpected` at a token that cannot start an argument;
//   * `@function` bodies reject plain declarations: `css-rcurlyexpected` at
//     that token, `resync([CurlyR, SemiColon])`, so the Stylesheet's leftover
//     `}` `css-ruleorselectorexpected` is listed first; function-body
//     statements (`$var`, `@return`, `@warn`/`@debug`/`@error`, control flow)
//     follow `_needsSemicolonAfter`;
//   * SCSS nested properties (`font: { family: serif; }`) are modelled as
//     `Declaration.nestedProperties` (no value, no required semicolon, nested
//     declarations not checked by `unknownProperties`; an invalid child like
//     `color: { $c }` ends the nested block with `css-rcurlyexpected` at the
//     variable's combined `$name` range);
//   * `@use`/`@forward` preludes: unknown keywords, `as` identifier/wildcard,
//     `with (...)` module-configuration values (`css-varvalueexpected`,
//     `css-varnameexpected`) and `show`/`hide` visibility lists
//     (`css-idorvarexpected`);
//   * SCSS/LESS no longer report the CSS slice's `css-unclosedstring` /
//     `css-unclosedcomment` lexical extensions: an unclosed string reports the
//     declarations-loop `css-semicolonexpected` at EOF and an unclosed trailing
//     block comment is silent, like upstream's scanners.
//
// The SCSS/LESS reference is now 614/614 `covered: true` (wave139 added 126
// fixtures; wave138 added 75); the deviations group in
// `css_scss_less_validation_test.dart` stays for future `covered: false`
// captures. Wave137 closed the non-term
// value-continuation residual: the value parser mirrors upstream
// `_parseExpr` / `_parseBinaryExpr` / `_parseTerm` / `_parseTermExpression`
// (SCSS module members, `$variables`, `&` nesting selectors and `#{...}`
// interpolation; LESS `@name` variables, `~` escapes and mixin references;
// functions/identifiers/strings/numbers/hex colours, parenthesised
// operations and named grid lines), `_parsePrio` (`!important`, SCSS
// `!default` / `!global`), SCSS `_parseOperation`'s `_parseListElement` maps,
// `_parseModuleMember` and `_tryParseRuleset(true)` dispatch. Wave138 closed
// the malformed interpolation error cascades (SCSS `a { foo-#{$}: 1px; }` /
// `a { #{$}: 1px; }`; LESS `a { @{}: red; }`, `a { foo-@{}: red; }`,
// `@{} { color: red; }` and `foo-@{} { ... }`): `_parseInterpolation` /
// `_parseInterpolation` markers, the missing-colon resync across `$}`/`}`,
// the declarations-loop `css-semicolonexpected` at the value token and the
// Stylesheet's leftover-`}` rule error, listed pre-order; LESS interpolated
// property identifiers (`foo-@{x}` / `@{x}-bar` / `$${x}`) are valid
// declarations. It also closed statements starting at `!`
// (`_parseDeclarations` ends at a null statement, reports
// `css-rcurlyexpected` and resyncs `[CurlyR, SemiColon]`; nested-property
// declarations need no `;`; leading `;` is not an empty statement),
// `!default` / `!global` / `!important` in SCSS parameter defaults
// (`_parseParameterDeclaration` has no priority suffix: `css-rparentexpected`
// at `!` + `[CurlyR]` resync, body not parsed) and `@include` arguments
// (`_parseFunctionArgument` consumes `!` via non-try `_parsePrio`;
// `!important` is valid; other flags report at the flag ident; a
// multi-argument `!default` cascade yields `css-selectorexpected` at the
// second `$var`, then parses it as a top-level variable declaration with
// `css-semicolonexpected` at the leftover `)`). A selector list failing
// after `,` reports `css-selectorexpected` on the Ruleset and returns
// immediately. Wave139 closed the 10 remaining broad-probe divergences and the
// adjacent non-oracle gaps: LESS detached ruleset values (`@d: { ... }`,
// `needsSemicolon=false`, anonymous-mixin parameter lists, mixin arguments and
// parameter defaults), lookups (`@map[a]`, `@map[a][b]`, `@map[]`), guards in
// mixin declarations / selectors (`when`/`not`/`and`/comma; missing `)` or
// condition markers, with guard markers kept when `{` does not follow), the
// mixin-declaration `!default`/`!important` fallback to a mixin reference plus
// the recovery-ruleset cascade, unknown-at-rule delimiter-depth scans
// (`@m(@x: 1px { }`, `@foo[bar`, `@foo(bar));`, `@foo { a( }`), SCSS
// `@if`/`@for`/`@each`/`@while` prelude parsing (`_parseExpr(true)` /
// `_parseBinaryExpr()` / `_parseBody` resync `[CurlyR]`/`[CurlyR, SemiColon]`,
// `@else if`/`@else` chains, function-body control grammar), unary `not` value
// terms, LESS backtick escaped JavaScript (`EscapedJavaScript` /
// `BadEscapedJavaScript`) and `@content(...)` argument markers. The
// `~e("1px")` / `e("1px")` / `~"1px"` escape forms are covered too.
// Remaining parser gaps not in the validation oracle: the `@content(...)`
// complete-argument upstream TypeError is a completion quirk; wave151
// reproduces it by throwing `CssCompletionException` with upstream's message
// (validation markers for `@content(...)` arguments are already ported).
// Wave140 covers SCSS/LESS
// symbols/folding; wave141 covers document colors and a contained selection
// slice (see `upstream_scss_less_selection_colors_reference.json`); wave142
// ports SCSS/LESS hover (`upstream_scss_less_hover_reference.json`); wave143
// ports SCSS/LESS navigation (`upstream_scss_less_navigation_reference.json`:
// 37 fixtures / 3,446 positions, all covered after wave147); formatting runs
// the shared parser-independent CSS formatter for all three languages;
// completion-only residuals are listed in
// `css_completion.dart`.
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
  static const String leftSquareBracketExpected = 'css-rbracketexpected';
  static const String rightSquareBracketExpected = 'css-lbracketexpected';
  static const String rightParenthesisExpected = 'css-rparentexpected';
  static const String conditionExpected = 'css-conditionexpected';
  static const String mediaQueryExpected = 'css-mediaqueryexpected';
  static const String selectorExpected = 'css-selectorexpected';
  static const String unknownAtRule = 'css-unknownatrule';
  static const String identifierExpected = 'css-identifierexpected';
  static const String variableNameExpected = 'css-varnameexpected';
  static const String variableValueExpected = 'css-varvalueexpected';
  static const String expressionExpected = 'css-expressionexpected';
  static const String termExpected = 'css-termexpected';
  static const String unknownKeyword = 'css-unknownkeyword';
  static const String identifierOrWildcardExpected =
      'css-idorwildcardexpected';
  static const String identifierOrVariableExpected = 'css-idorvarexpected';
  static const String wildcardExpected = 'css-wildcardexpected';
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
