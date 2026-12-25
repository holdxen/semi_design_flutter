// SCSS / LESS completion parser and AST extensions.
//
// `vscode-css-languageservice@6.2.14` ships three services over a shared
// completion engine (`cssCompletion.js`):
//
//   * `getCSSLanguageService`  -> `CSSParser`  + `CSSCompletion`
//   * `getSCSSLanguageService` -> `SCSSParser` + `SCSSCompletion`
//   * `getLESSLanguageService` -> `LESSParser` + `LESSCompletion`
//
// Monaco's CSS worker picks one by languageId (`css`, `scss`, `less`) and
// configures the same settings. `css_completion.dart` already ports the shared
// engine; this file adds the completion-facing slice of the SCSS/LESS parsers
// so the same handlers (node path, `getVariableProposals`, `getTermProposals`,
// `getCompletionsForInterpolation`, `getCompletionsForMixinReference`,
// `getCompletionsForVariableDeclaration`, `getCompletionsForExtendsReference`,
// scss/less property/selector/top-level wrappers) can run against SCSS/LESS
// documents.
//
// It is deliberately NOT a full SCSS/LESS parser port. The constructs modelled
// here are exactly those completion dispatches on or ranges depend on:
//
//   * SCSS `$name: value` variable declarations (`VariableDeclaration` with
//     `colonOffset` / `semicolonOffset` / expression), `$name` references
//     (`Variable`), `#{...}` interpolation (`Interpolation` inside an
//     `Identifier`, carrying an `Expression`), `@mixin name(params) { body }`,
//     `@include name(args)` (`MixinReference` with `FunctionArgument`
//     children), `@include name using ($a, $b: 2px) { body }` / `@include
//     name { body }` content blocks (`CssMixinContentDeclaration` with
//     `FunctionParameter` children and a `Declarations` body), `@function
//     name(params) { body }` (`FunctionDeclaration`), `@extend selector`
//     (`ExtendsReference`), `%placeholder` / `&` selector pieces,
//     `@for $i ... { body }` / `@each $key, $value in ... { body }` (the
//     `controlVariables` live on the `CssAtRule` and are kept out of
//     `children`), `@use "path"` / `@forward "path"` (`CssStringLiteral` child
//     for import-path completion), and other `@`-prefixed control/at rules
//     parsed as tolerant blocks;
//   * LESS `@name: value` variable declarations, `@name` references,
//     `@{name}` / `${name}` interpolation in selectors / property names,
//     `.mixin(params) {}` / `#mixin(params) {}` declarations and
//     `.mixin(args)` / `#mixin(args)` references;
//   * shared rulesets / declarations / expressions / functions (`CssRuleSet`,
//     `CssDeclarations`, `CssDeclaration`, `CssValueExpression`, `CssFunction`,
//     `CssTerm`, ...) using the same node shapes/completion ranges as the CSS
//     parser (`css_parser.dart`).
//
// Scopes mirror `parser/cssSymbolScope.js`: a global scope plus one scope per
// `Declarations` node (and mixin/function/content parameter scopes), rule
// symbols for single-part selectors, variable symbols for variable
// declarations/parameters, `@for`/`@each` loop bindings (registered in the
// loop body's `Declarations` scope with no value) and custom properties.
// Completion builds that scope table in `css_completion.dart`.
//
// Notable upstream quirks reproduced here (they drive the completion oracle):
//   * a *complete* `$var` / `@var` reference is a `Variable` node, so
//     `getCompletionsForExpression` returns no items (it only continues for
//     `NumericValue`/`Identifier` children); only an *empty* `$` / `@` falls
//     back to declaration-value proposals (or the variable-prefix fallback
//     after the last parsed node);
//   * an unterminated `#{$}` interpolation in declaration value position
//     yields a two-character `#{` identifier, so the declaration keeps its
//     `value` ending before the cursor; in property position the same
//     `#{` identifier is the property and the declaration re-syncs to the
//     following `:`. The interpolation's own errors follow upstream
//     (`css-expressionexpected` at `$` when neither an expression nor a
//     nesting selector parses and `}` is missing; `css-rcurlyexpected` at the
//     current token when an expression parsed but `}` is missing); the
//     declarations-loop missing-semicolon marker on the same token is
//     deduplicated and the resync consumes the interpolation's `}`;
//   * LESS `@{...}` interpolation only exists in interpolated identifiers
//     (selectors/property names); in declaration values the declaration ends
//     at the colon and completion falls back to declaration-value proposals;
//   * `@mixin` parameters are `FunctionParameter` nodes whose symbol value is
//     the raw default-value text (or absent when there is none).
//   * `@include ... using (...)` parameters are `FunctionParameter` nodes in
//     the content block's `Declarations` scope; a bare `@include name { ... }`
//     block is still a declarations scope even without parameters.
//   * parenthesized SCSS values (`(a: 1, b: 2)` maps) keep their `:`, `,` and
//     `)` inside the expression text, so the variable symbol value matches
//     upstream; `@for` / `@each` bindings are only attached when the prelude
//     is complete enough that upstream reaches `_parseBody`.
//   * upstream `_parseModuleMember` leaves a dangling `.` in front of `}` out
//     of the expression (`a { width: math. }` has Expression `math`), so
//     completion after `math.|` / `foo.|` starts from the declaration value
//     list; before `;` (`math.|;`) the dot stays and yields no items.
//   * `@import` / `@import-once` literals: the first string or `url(...)`
//     literal is an `Import` child (`CssStringLiteral`; url spans through its
//     closing paren) so completion inside yields the upstream empty list
//     (participant-only `getCompletionForImportPath` /
//     `getCompletionForUriLiteralValue`); SCSS parses comma-separated literals
//     and attaches each, CSS/LESS only the first. The media query tail stays in
//     the at-rule span so a cursor there falls back to the top-level list;
//   * SCSS `@include module.mixin`: the first identifier is the module
//     qualifier (dropped), the second is the `MixinReference` identifier;
//     `m.|` emits `css-identifierexpected` at the token after the dot and
//     resyncs to the next `}` (or EOF) while the dot stays inside the
//     reference; whitespace around the dot disables the module accessor;
//   * SCSS identifiers with interpolation (`foo-#{$p}` property names and
//     `foo-#{$x}` values/selectors) and `%placeholder` selectors as a single
//     selector node covering `%name` (so selector completion ranges cover the
//     whole placeholder and rule-symbol registration yields `%name`).
//
// `@content(...)` arguments keep the tolerant `CssAtRule` shape with no
// `FunctionArgument` children; they are parsed into `colorOnlyChildren` (plus
// validation markers) with their `parent` linked to the at-rule so completion
// can walk the subtree. Wave151 ports the upstream crash shape from those
// arguments: a complete argument throws `CssCompletionException` with
// upstream's `func.getIdentifier is not a function` message at the argument's
// inclusive range (`scssCompletionThrows` holds the two captured calls).
// Wave154 closes the non-throwing inside-argument completion (interpolation
// variables / `var()` custom properties) by visiting `colorOnlyChildren`
// from `CssCompletion._nodePath`; see `css_completion.dart`.
// Wave140 ports SCSS/LESS
// symbols/folding, and wave141 ports document colors plus a contained
// selection-range slice (parameter-list `Nodelist` wrapper, LESS `.mixin`
// inner identifier); the color-only subtrees (parameter defaults, named
// argument values, `@content` arguments and `@media`/`@container`/`@supports`
// prelude values) are stored in `CssNode.colorOnlyChildren` so they do not
// disturb the selection / completion spine. Wave153 models the remaining
// upstream AST nodes directly: selector-level `LessGuard` nodes are attached
// to their selector children (like mixin declaration guards), module
// `with (...)` configuration entries are `Nodelist > ModuleConfiguration >
// (value, Variable)` children of `@use`/`@forward`, `show`/`hide` lists are
// `ForwardVisibility` nodes, `@include module.mixin` carries the upstream
// `Module` child (range quirk included), and `@at-root` trailing selectors
// are parsed as a real selector list (`#{...}` interpolation, pseudo,
// combinator and comma cases). Wave154 parses SCSS `@at-root` through a
// dedicated rule-set-shaped path: the query placeholder is parsed with
// upstream `_parseSelectorPlaceholder`'s single `(with|without: <ident>)`
// grammar, and a multi-condition header follows upstream `_parseRuleset` /
// `_parseBody` recovery (`css-rparentexpected` + `[CurlyR]` resync on the
// comma form; body `css-lcurlyexpected` + `[CurlyR, SemiColon]` resync on the
// `and` form, leaving the trailing `}` tokens to the Stylesheet). The
// selector wrappers are attached per comma-separated selector so the document
// symbols emit one Class per selector. Formatting is shared by CSS/SCSS/LESS (the
// upstream `format` function is parser-independent); hover is ported in wave142
// and navigation in wave143 on top of this AST (`css_hover.dart` /
// `css_selector_printing.dart`, `css_navigation_ast.dart` /
// `css_navigation.dart`; the walks tolerate the port-specific
// shapes, and the at-rule prelude scan skips `#{...}`/`@{...}` interpolation
// braces so `@media #{$q} { ... }` inside a rule keeps its block/children). Wave139
// models LESS detached rulesets (`@d: { ... }`, anonymous
// `.(@a)`/`#(@a)` parameter lists, mixin arguments and parameter defaults),
// lookups (`@map[a]`, `@map[a][b]`, `@map[]`), guards in mixin declarations
// and selectors, the mixin-declaration `!default` fallback, unknown-at-rule
// delimiter scans, SCSS `@if`/`@for`/`@each`/`@while` prelude recovery
// (`@else` chains included), unary `not` value terms, `@content(...)` argument
// markers and LESS backtick escaped JavaScript; malformed control-flow
// preludes follow upstream `_parseBody` resyncs and control statements inside
// `@function` bodies follow the function-body statement grammar. LESS `@{...}`
// and `${...}` in declaration values match upstream's completion shape: the
// expression ends before the
// interpolation (`width: foo-` / valueless `width:`) and the declarations-loop
// missing-semicolon resync skips the interpolation to the next `;` / `}` (a
// `}` with no preceding `;` closes the block). The missing-semicolon
// `css-semicolonexpected` diagnostic is emitted at the interpolation opener
// and, like upstream, listed after a Stylesheet-level
// `css-ruleorselectorexpected` because markers are collected pre-order.
// Generic declaration-terminator recovery mirrors upstream `_parseDeclarations`
// (`_needsSemicolonAfter` + `resync([SemiColon, CurlyR])`): a Declaration,
// VariableDeclaration, `@include`/`@extend`, `Import`, `@return`, `@content` or
// `@warn`/`@debug`/`@error` statement not followed by `;` reports
// `css-semicolonexpected` at the current token and skips to (and consumes) the
// next `;` or `}`. `a { color: red\n background: blue; }` therefore parses the
// value as `red background` (a bare `:` cannot start a term), reports the
// missing semicolon at `:`, consumes `: blue;`, and leaves the closing `}` to
// the Stylesheet's `css-ruleorselectorexpected`; a missing semicolon before
// `}` consumes that `}` as the resync stop (the block node text then ends with
// `}`, matching upstream `declarations.endsWith('}')` for completion), and at
// EOF it reports only `css-semicolonexpected`.
// A top-level variable declaration without `;` reports
// `css-semicolonexpected` on the Stylesheet; a variable declaration with no
// value consumes the rest of the document to EOF (upstream `resync([], [])`).
// In the LESS top-level missing-semicolon cascade (`@c: red\na { color: @c; }`)
// the recovery ruleset's `css-lcurlyexpected` resync consumes `: @c;` including
// at-keyword tokens, so `@c` stays a variable reference (no `UnknownAtRule`
// node and no `unknownAtRules` lint). Remaining value-continuation gaps are
// closed by wave137: the value parser mirrors upstream `_parseExpr` /
// `_parseBinaryExpr` / `_parseTerm` / `_parseTermExpression` instead of
// accepting arbitrary `other` tokens.
//   * Next-line nested selectors: `_looksLikeNestedRule()` now runs a
//     speculative `_parseSelectorList(nested: true)` and succeeds only when
//     `{` follows (upstream `_tryParseRuleset(true)`). `color: red\n .b {`
//     fails the selector parse at the declaration colon, so the declaration
//     path runs; the value stops at `.`/`&` (LESS)/etc. and
//     `_parseDeclarations` reports `css-semicolonexpected` at the selector
//     token, resyncs through the selector body's `;` and leaves the stray
//     `}` to the Stylesheet (`css-ruleorselectorexpected`). A tight
//     `color:red\n .b {` IS a valid pseudo-class selector and stays a nested
//     ruleset.
//   * SCSS `&` is a `_parseNestingSelector` value term: `&-b {` / `& {` /
//     `&.b` become declarations with `_parseNestedProperties()` attached
//     after the expression (upstream `_parseDeclaration` checks `peek(CurlyL)`
//     after `_parseExpr`), while `&:hover` ends the value after `&` (the
//     missing-semicolon marker lands on `:`). LESS has no `&` term.
//   * SCSS at-keywords cannot start a value term, so `color: red\n @warn 1;`
//     (any `@extend`/`@include`/`@import`/`@return`/`@media`/control/mixin/
//     function/at-rule statement) ends the expression at the at-keyword and
//     reports `css-semicolonexpected` at its span. LESS `@name` is a
//     `_parseVariable` term, so the same continuation is consumed
//     (`@media (...)` yields `css-rparentexpected` at the feature colon).
//   * The term grammar covers functions/`url()` (raw mode), identifiers,
//     strings, numbers, hex colours (SCSS rejects invalid hashes, LESS
//     tolerates them through `_tryParseMixinReference(false)`), SCSS module
//     members (`math.div(...)`, `math.$pi`; failures consume `module.` and
//     emit `css-idorvarexpected`), variables, nesting selectors, `#{...}`
//     interpolation, LESS `~` escapes and `.mixin(...)`/`#ns > .mixin()`
//     references, `( ... )` operations (SCSS `_parseListElement` maps /
//     `css-expressionexpected`; base/LESS `css-rparentexpected`), and `[...]`
//     named grid lines (`css-lbracketexpected`). Operators are `/ * + - =`
//     plus SCSS `> < >= <= == != % and or` and LESS `> < >= <=`; a missing
//     right term reports `css-termexpected` at the current token.
//   * `_parsePrio` (`!important`) is attached after a declaration value and
//     after LESS variable values; SCSS variable declarations loop
//     `!important` (`_tryParsePrio`) and bare `!default` / `!global`, with any
//     other flag keyword reporting `css-unknownkeyword` at the token after
//     `!`. A `!` not followed by `important` is still consumed (non-try
//     `_parsePrio`).
//   * `_parseDeclaration`'s missing-value path no longer consumes the token:
//     it emits `css-propertyvalueexpected` and returns; the enclosing
//     declarations loop attempts the deduplicated `css-semicolonexpected`
//     and resyncs `[SemiColon, CurlyR]`, consuming the stop (`a { color:
//     .b; }` leaves the closing `}` to the Stylesheet; `a { color: ; width:
//     1px; }` keeps the next declaration). LESS `@plugin` preludes follow
//     `_parsePlugin` (string literal + `;` required; unknown in a block).
//   * Wave138 mirrors the upstream declaration-loop boundaries: a statement
//     parser returning null (`!` cannot start a declaration or nested
//     ruleset) ENDS the loop at that token; the block then reports
//     `css-rcurlyexpected` there and resyncs `[CurlyR, SemiColon]` consuming
//     the stop (`a { color: red; !important; }` -> rcurly at `!`, then the
//     Stylesheet's rule error at `}`; `a { font: { ... } !important; }` has
//     the same cascade because a nested-property declaration needs no `;`).
//     Leading `;` inside a block is not an empty statement. Block-level
//     markers are inserted at the block's error base so the pre-order listing
//     puts the `Declarations` marker before child-node markers (e.g.
//     `a { foo-#{$}: 1px; }`: Stylesheet rule error, declarations
//     `css-semicolonexpected` at `1px`, then the interpolation's
//     `css-expressionexpected` at `$`).
//   * `_parseDeclaration`'s missing-colon path mirrors
//     `finish(node, ColonExpected, [Colon], [SemiColon])`: the marker lands
//     on the current token (deduplicated) and the resync consumes up to and
//     including the next `:`, leaving a `;` in place. `}` is not a stop, so a
//     malformed SCSS property interpolation (`foo-#{$}`) skips its leftover
//     `$}` and consumes the declaration colon. The same resync handles
//     malformed LESS `@{}` / `${}` property and selector interpolations
//     (`_parseInterpolation` reports `css-identifierexpected` at the current
//     token; `_parsePropertyIdentifier` accepts interpolated ident segments
//     such as `foo-@{x}` / `@{x}-bar`).
//   * SCSS `_parseParameterDeclaration` has no priority suffix: a default
//     value ends before `!`, so `@function f($x: 1px !default)` /
//     `@mixin m($x: 1px !default)` report `css-rparentexpected` at `!` and
//     resync `[CurlyR]` (consuming the body's closing brace; the body is not
//     parsed). `_parseFunctionArgument` (`@include m($x: 1px !default)`) DOES
//     run non-try `_parsePrio`, consuming `!` and leaving the flag ident for
//     the mixin reference's `css-rparentexpected`; `!important` is valid.
//     LESS `_parseMixinArgument` has no priority suffix.
//   * A selector list that fails after a `,` reports `css-selectorexpected`
//     on the Ruleset node at the current token and `_parseRuleSet` returns
//     immediately (no missing-`{` resync), letting the Stylesheet parse the
//     following `$var: value` declaration.
// Remaining gaps after wave139: the `@content` complete-argument upstream
// TypeError (completion; wave151 now reproduces the throw in
// `CssCompletionException`; completion items inside complete arguments remain
// unported). Wave140 covers
// SCSS/LESS symbols/folding; wave141 covers SCSS/LESS document colors (full
// captured parity) and a contained selection-range slice, with the remaining
// selection AST gaps captured as `covered:false` deviations in
// `upstream_scss_less_selection_colors_reference.json` (wave150 closed the
// last ten: SCSS control statements, map/list entries and named-argument
// wrappers, SCSS/LESS media preludes, LESS namespaces, guards, detached
// mixin references and lookups — all 62 selection and 217 color fixtures are
// now covered parity; wave153 adds the six exotic-form selection fixtures).
// Wave142 ports SCSS/LESS hover over this AST
// (`upstream_scss_less_hover_reference.json`: 303 cases, all covered parity
// after wave147; wave151 verified the upstream PseudoSelector hover data
// branch is unreachable dead code). Wave143 ports SCSS/LESS navigation over
// this AST (`upstream_scss_less_navigation_reference.json`: 37 fixtures /
// 3,446 positions, all covered parity after wave147 closed the LESS
// block-level `&:extend(...)` deviation); formatting is the shared
// parser-independent CSS formatter (wave153 oracle:
// `upstream_scss_less_formatting_reference.json`). Wave151
// ports upstream keyframes identifier parsing + missing-identifier recovery
// for symbols/navigation (52 covered symbol cases, no symbol/folding
// deviations remain). See `css_diagnostics.dart` for the validation gap
// notes.
//
// Validation (contained slice, see `css_diagnostics.dart`): the parser scans
// with `CssScanner(lineComments: true)` (SCSS/LESS `//` comments are skipped,
// except inside `url(...)`). Unlike `CssParser` it reports no scanner
// `scanIssues`: upstream SCSS/LESS scanners silently tolerate an unclosed
// string (`BadString` ends at newline/EOF -> `css-semicolonexpected` at EOF
// from the declarations loop) and an unclosed block comment (silent); the
// `css-unclosedstring`/`css-unclosedcomment` extensions are CSS-only.
// Wave136 added the upstream-shaped errors for `@include` without a name,
// unclosed function parentheses, declarations inside `@function` bodies,
// SCSS nested properties (`Declaration.nestedProperties`) and the
// `@use`/`@forward` prelude (`css-unknownkeyword`, `css-idorwildcardexpected`,
// `css-idorvarexpected`, `css-wildcardexpected`, `css-varvalueexpected`,
// `css-varnameexpected`). Wave139 added `css-conditionexpected`,
// `css-rbracketexpected`, the LESS guard/detached/lookup/`!default` fallback
// markers, the unknown-at-rule delimiter-depth markers
// (`css-rparentexpected`/`css-lcurlyexpected`/`css-rcurlyexpected`/
// `css-lparentexpected`/`css-lbracketexpected`), SCSS `@if`/`@for`/`@each`/
// `@while` prelude recovery + `@else` chains, unary `not` value terms,
// `@content(...)` argument markers and LESS backtick escape markers
// (`EscapedJavaScript` accepted; `~` with an unclosed backtick reports
// `css-termexpected` at its start). All parse errors — existing
// (`css-colonexpected`, `css-propertyvalueexpected`, `css-varvalueexpected`,
// `css-rcurlyexpected`, `css-lcurlyexpected`, `css-lparentexpected`,
// `css-identifierexpected`, `css-varnameexpected`, `scss-fromexpected`,
// `scss-throughexpected`, `css-expressionexpected`, `css-semicolonexpected`,
// `css-stringliteralexpected`, `css-uriorstringexpected`,
// `css-unknownkeyword`, `css-idorwildcardexpected`, `css-idorvarexpected`,
// `css-wildcardexpected`, `css-rparentexpected`, `css-termexpected`,
// `css-lbracketexpected`) — are exposed through
// `CssParseResult.parseErrors` for `CssValidator`. Wave137 additionally
// models the upstream expression grammar / priority / missing-value recovery
// described above. The AST/recovery remains
// completion-oriented; gaps are listed per fixture in
// `reference/upstream_scss_less_validation_reference.json`.
//
// Pure Dart: offsets, `CssTextDocument`, local AST types.

import 'css_diagnostics.dart';
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_text_document.dart';

/// `Identifier` (upstream `NodeType.Identifier`): an identifier, possibly
/// wrapped around an interpolation (SCSS selector/value/property `#{...}` or
/// LESS interpolated ident).
class CssIdentifier extends CssNode {
  CssIdentifier(int start, int end, [this.name = ''])
    : super(CssNodeType.identifier, start, end);

  final String name;
}

/// `Variable` (upstream `NodeType.VariableName`): the full reference text
/// including its prefix (`$name` / `@name`).
class CssVariable extends CssNode {
  CssVariable(int start, int end, this.name)
    : super(CssNodeType.variable, start, end);

  final String name;
}

/// SCSS/LESS `$name: value` / `@name: value` declaration.
class CssVariableDeclaration extends CssNode {
  CssVariableDeclaration(
    int start,
    int end, {
    required this.variable,
    this.value,
    this.detachedRuleSet,
    this.needsSemicolon = true,
    this.colonOffset,
    this.semicolonOffset,
  }) : super(CssNodeType.variableDeclaration, start, end);

  final CssVariable variable;
  final CssValueExpression? value;

  /// LESS detached-ruleset value (`@d: { ... }`): upstream stores a
  /// `BodyDeclaration` child as the variable's `value`; the port keeps the
  /// `Declarations` body directly (it is the only child the separately
  /// skipped generic `BodyDeclaration` wrapper would contain).
  final CssDeclarations? detachedRuleSet;

  /// Upstream `VariableDeclaration.needsSemicolon` (default `true`; `false`
  /// for a detached-ruleset value).
  final bool needsSemicolon;

  final int? colonOffset;
  final int? semicolonOffset;

  String get name => variable.name;
}

/// SCSS `#{ ... }` interpolation node (upstream `Interpolation` instance).
/// LESS interpolation is a plain identifier node (upstream only creates a
/// generic `Node` with `NodeType.Interpolation`, which `doComplete` does not
/// match with `instanceof nodes.Interpolation`).
class CssInterpolation extends CssNode {
  CssInterpolation(int start, int end)
    : super(CssNodeType.interpolation, start, end);
}

/// SCSS/LESS mixin / function parameter (`FunctionParameter`).
class CssFunctionParameter extends CssNode {
  CssFunctionParameter(
    int start,
    int end, {
    required this.name,
    this.variable,
    this.defaultValueText,
  }) : super(CssNodeType.functionParameter, start, end);

  /// Parameter name as upstream `getName()` returns it (`$a` / `@color`).
  final String name;
  final CssVariable? variable;

  /// Raw default-value text, or `null` when the parameter has no default
  /// (upstream `symbol.value` is then `undefined`).
  final String? defaultValueText;
}

/// SCSS `@mixin name(params) { ... }` or LESS `.name(params) { ... }`.
class CssMixinDeclaration extends CssNode {
  CssMixinDeclaration(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
  }) : super(CssNodeType.mixinDeclaration, start, end);

  final String name;
  final CssIdentifier? identifier;
  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;
}

/// SCSS `@function name(params) { ... }`.
class CssFunctionDeclaration extends CssNode {
  CssFunctionDeclaration(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
  }) : super(CssNodeType.functionDeclaration, start, end);

  final String name;
  final CssIdentifier? identifier;
  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;
}

/// `FunctionArgument` inside a mixin reference argument list. Upstream's
/// `doComplete` dispatches `FunctionArgument` before the enclosing
/// `MixinReference`, which is why offsets inside `@include foo($a|)` /
/// `.mixin(@color|)` produce no items.
class CssFunctionArgument extends CssNode {
  CssFunctionArgument(int start, int end)
    : super(CssNodeType.functionArgument, start, end);
}

/// SCSS `@include name(args)` or LESS `.name(args)` / `#name(args)`.
class CssMixinReference extends CssNode {
  CssMixinReference(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.arguments,
    this.namespaces = const <CssIdentifier>[],
  }) : super(CssNodeType.mixinReference, start, end);

  final String name;
  final CssIdentifier? identifier;

  /// Argument list with [CssFunctionArgument] children (only when a
  /// parenthesis pair was parsed).
  final CssArguments? arguments;

  /// LESS namespace chain identifiers (`#ns` in `#ns > .mixin()`), in source
  /// order. Upstream `MixinReference.getNamespaces()` is a `Nodelist` holding
  /// them before the final identifier; the reference itself spans the whole
  /// chain.
  final List<CssIdentifier> namespaces;
}

/// SCSS `@include foo using ($a, $b: 2px) { ... }` / `@include foo { ... }`
/// content block (upstream `MixinContentDeclaration`). Upstream parses the
/// optional `using (...)` parameters as `FunctionParameter` nodes and the
/// `{ ... }` body as `Declarations`; `ScopeBuilder.visitFunctionParameterNode`
/// puts the parameters in the body `Declarations` scope (no
/// `argument from '<mixin>'` detail, because the parent is not a
/// `MixinDeclaration`). A plain `@content;` inside a mixin is not this node.
class CssMixinContentDeclaration extends CssNode {
  CssMixinContentDeclaration(
    int start,
    int end, {
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
    this.hasUsing = false,
  }) : super(CssNodeType.mixinContentDeclaration, start, end);

  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;

  /// Whether the block was introduced by `using (...)`. Upstream does not
  /// expose this on the node; it is kept for tests/diagnostics only.
  final bool hasUsing;
}

/// SCSS `@extend selector` (upstream `ExtendsReference`).
class CssExtendsReference extends CssNode {
  CssExtendsReference(int start, int end)
    : super(CssNodeType.extendsReference, start, end);
}

/// `StringLiteral` child of an SCSS `@use` / `@forward` statement or an
/// `@import` / `@import-once` literal (CSS `@import` uses the same node type
/// for its string and `url(...)` import path). Completion dispatches
/// `getCompletionForImportPath` when the cursor is inside it
/// (`isImportPathParent` includes `Use`, `Forward` and `Import`); module
/// statements propose the `sass:*` modules, while import paths are
/// participant-only upstream and yield an empty list in Monaco's worker.
class CssStringLiteral extends CssNode {
  CssStringLiteral(int start, int end)
    : super(CssNodeType.stringLiteral, start, end);
}

/// Completion-facing SCSS/LESS parser over `CssScanner`.
class CssScssLessParser {
  CssScssLessParser(this.text, this.language) : document = CssTextDocument(text);

  final String text;
  final CssLanguage language;
  final CssTextDocument document;

  late List<CssToken> _tokens;
  int _index = 0;
  int _lastEnd = 0;
  CssToken? _prevToken;
  final List<CssParseError> _errors = <CssParseError>[];
  /// Errors upstream attaches to the `Stylesheet` node itself
  /// (`css-ruleorselectorexpected`, `css-semicolonexpected` for a missing
  /// top-level statement terminator). `ParseErrorCollector` walks the AST
  /// pre-order, so these are collected before any marker on a child node even
  /// when they were emitted during/after parsing that child;
  /// [CssParseResult.parseErrors] therefore lists them first.
  final List<CssParseError> _rootErrors = <CssParseError>[];
  final Set<int> _errorTokens = <int>{};
  /// Index in [_errors] where the current `Declarations` node's own markers
  /// belong. Upstream `ParseErrorCollector` walks the AST pre-order, so a
  /// block-level marker (`css-semicolonexpected`, `css-rcurlyexpected` on the
  /// `Declarations` node) is listed before markers emitted on its children
  /// even though the port only learns about it after parsing the child
  /// (`a { foo-#{$}: 1px; }`: root rule error, declarations semicolon marker,
  /// then the interpolation's expression marker). Pushing the current error
  /// count on entry and inserting block-level markers there reproduces that
  /// order; nested blocks insert at their own (later) base.
  final List<int> _blockErrorBases = <int>[];
  /// Whether the most recent `_parseSelectorList` failed on a selector after
  /// a `,` (`css-selectorexpected`). Upstream `_parseRuleset` returns
  /// immediately from that marker (without the missing-`{` resync), so the
  /// Stylesheet can parse the following token as the next statement.
  bool _selectorListErrored = false;
  /// Whether the declaration block currently being parsed belongs to a style
  /// rule set or mixin body (upstream `_parseRuleSetDeclaration` context).
  /// At-rule bodies use `_parseStylesheetStatement` in the SCSS/LESS parser,
  /// where `@use`/`@forward` (SCSS) and `@plugin` (LESS) are valid; inside
  /// rule/mixin bodies they fall through to the unknown-at-rule handler.
  bool _inStyleRuleBody = false;
  /// Whether control statements (`@if`/`@for`/`@each`/`@while`) are being
  /// parsed as a statement of an SCSS `@function` body: upstream binds
  /// `_parseFunctionBodyDeclaration` as the block's statement parser there
  /// (plain declarations are rejected), while the Stylesheet/rule-set contexts
  /// use `_parseRuleSetDeclaration`.
  bool _inScssFunctionBody = false;
  /// Whether the declaration block currently being parsed is the direct body
  /// of a `@keyframes`/`@-webkit-keyframes` at-rule. Upstream parses that body
  /// with `_parseKeyframeSelector` (ident or `Percentage`, optional comma
  /// list, then a `Declarations` body), so percentage selectors such as
  /// `50% { ... }` / `0%, 100% { ... }` are statements there. The SCSS/LESS
  /// parser otherwise models keyframe selectors with `from`/`to` as regular
  /// nested RuleSets; `_parseKeyframeSelectorRuleSet` handles only the
  /// percentage form that the selector parser cannot represent as a normal
  /// selector. It is reset for nested declaration blocks.
  bool _inKeyframesBody = false;
  /// Nesting depth of `_parseDeclarations` blocks. A variable declaration
  /// with a missing value consumes the rest of the document to EOF (upstream
  /// `resync([], [])`); inside a declaration block the enclosing
  /// `css-semicolonexpected` marker is collected before the declaration's
  /// own `css-varvalueexpected` marker (upstream pre-order), so
  /// `_finishVariableDeclaration` emits the block-level marker first.
  int _declarationDepth = 0;

  bool get _isScss => language == CssLanguage.scss;
  bool get _isLess => language == CssLanguage.less;

  CssParseResult parse() {
    final CssScanner scanner = CssScanner(
      text,
      lineComments: true,
      lessEscapes: _isLess,
    );
    final List<CssToken> allTokens = scanner.tokenize(includeComments: true);
    _tokens = allTokens
        .where((CssToken t) => t.type != CssTokenType.comment)
        .toList(growable: false);
    _index = 0;
    _lastEnd = 0;
    _prevToken = null;
    _errors.clear();
    _rootErrors.clear();
    _errorTokens.clear();
    final CssStylesheet sheet = _parseStylesheet();
    if (sheet.children.isEmpty) {
      sheet.start = text.length;
      sheet.end = text.length;
    }
    return CssParseResult(
      text: text,
      document: document,
      stylesheet: sheet,
      tokens: _tokens,
      allTokens: allTokens,
      comments: allTokens
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList(growable: false),
      // Upstream SCSS/LESS scanners silently tolerate an unclosed string
      // (`BadString` token ending at the newline/EOF) and an unclosed block
      // comment; the `css-unclosedstring` / `css-unclosedcomment` lexical
      // extensions only exist on the CSS slice (`CssParser`). Keeping the
      // scanner's issues here would (a) add a diagnostic upstream never
      // reports and (b) suppress the parse errors the upstream parser does
      // report (`a { content: "hi; }` -> `css-semicolonexpected` at EOF).
      scanIssues: const <CssScanIssue>[],
      parseErrors: <CssParseError>[..._rootErrors, ..._errors],
      language: language,
    );
  }

  // -------------------------------------------------------------------------
  // Token helpers.
  // -------------------------------------------------------------------------

  CssToken get _current => _tokens[_index];

  /// Token at absolute index [i] (clamped to the EOF token).
  CssToken _tokenAt(int i) {
    if (i >= _tokens.length) return _tokens.last;
    if (i < 0) return _tokens.first;
    return _tokens[i];
  }

  /// Records an upstream-shaped parse error at [token] (offset range is the
  /// token's range; the EOF token collapses to an empty range at document
  /// end, matching upstream markers at EOF). Errors on the same token start
  /// are deduplicated like upstream `markError` (`lastErrorToken`).
  void _emitError(
    String code,
    CssToken token, {
    String? message,
    int? end,
  }) {
    if (_errorTokens.contains(token.start)) return;
    _errorTokens.add(token.start);
    _addError(
      _errors,
      code,
      token,
      message: message,
      end: end,
    );
  }

  /// [CssStylesheet]-level error (see [_rootErrors]): same per-token
  /// deduplication as [_emitError], but listed before child-node errors.
  void _emitRootError(String code, CssToken token, {String? message}) {
    if (_errorTokens.contains(token.start)) return;
    _errorTokens.add(token.start);
    _addError(
      _rootErrors,
      code,
      token,
      message: message,
    );
  }

  /// `Declarations`-node-level error: inserted at the current block's base in
  /// [_errors] so pre-order collection sees it before child-node markers.
  void _emitBlockError(String code, CssToken token, {String? message}) {
    if (_errorTokens.contains(token.start)) return;
    _errorTokens.add(token.start);
    final CssParseError error = CssParseError(
      start: token.start,
      end: token.end,
      code: code,
      message: message ?? cssParseErrorMessages[code] ?? code,
    );
    if (_blockErrorBases.isNotEmpty) {
      final int at =
          _blockErrorBases.last.clamp(0, _errors.length);
      _errors.insert(at, error);
      _blockErrorBases[_blockErrorBases.length - 1] = at + 1;
    } else {
      _errors.add(error);
    }
  }

  /// A marker on the enclosing at-root node (the port's `CssAtRule` stand-in
  /// for upstream's `RuleSet`): inserted at [at] so pre-order collection lists
  /// it before markers emitted by its selector children (the at-root
  /// placeholder's `css-rparentexpected` comes after the RuleSet's own
  /// `css-lcurlyexpected`).
  void _emitErrorAt(String code, CssToken token, int at) {
    if (_errorTokens.contains(token.start)) return;
    _errorTokens.add(token.start);
    final CssParseError error = CssParseError(
      start: token.start,
      end: token.end,
      code: code,
      message: cssParseErrorMessages[code] ?? code,
    );
    _errors.insert(at.clamp(0, _errors.length), error);
  }

  void _addError(
    List<CssParseError> errors,
    String code,
    CssToken token, {
    String? message,
    int? end,
  }) {
    errors.add(
      CssParseError(
        start: token.start,
        end: end ?? token.end,
        code: code,
        message: message ?? cssParseErrorMessages[code] ?? code,
      ),
    );
  }

  /// Upstream `finish(node, error, [CurlyR])`: consume through the next `}`
  /// (inclusive), or EOF.
  void _resyncToCurlyR() {
    while (!_atEnd) {
      final CssToken token = _advance();
      if (token.type == CssTokenType.curlyR) break;
    }
  }

  bool get _atEnd => _current.type == CssTokenType.eof;

  CssToken _peek([int offset = 0]) {
    final int i = _index + offset;
    if (i >= _tokens.length) return _tokens.last;
    if (i < 0) return _tokens.first;
    return _tokens[i];
  }

  CssToken _advance() {
    final CssToken token = _current;
    if (token.type != CssTokenType.eof) {
      _prevToken = token;
      _index++;
      if (token.end > _lastEnd) _lastEnd = token.end;
    }
    return token;
  }

  List<Object?> _markState() => <Object?>[_index, _lastEnd, _prevToken];

  void _restoreState(List<Object?> state) {
    _index = state[0] as int;
    _lastEnd = state[1] as int;
    _prevToken = state[2] as CssToken?;
  }

  /// Full parser snapshot used by speculative/backtracking constructs that may
  /// discard nodes they built: upstream attaches parse markers to those nodes,
  /// so a restored (`_tryParseMixinDeclaration` / selector guard) attempt has
  /// to roll back the recorded errors as well as the token position.
  List<Object?> _snapshotAll() => <Object?>[
        _index,
        _lastEnd,
        _prevToken,
        List<CssParseError>.of(_errors),
        List<CssParseError>.of(_rootErrors),
        List<int>.of(_errorTokens),
        List<int>.of(_blockErrorBases),
        _inStyleRuleBody,
        _declarationDepth,
        _selectorListErrored,
      ];

  void _restoreAll(List<Object?> state) {
    _index = state[0] as int;
    _lastEnd = state[1] as int;
    _prevToken = state[2] as CssToken?;
    _errors
      ..clear()
      ..addAll(state[3] as List<CssParseError>);
    _rootErrors
      ..clear()
      ..addAll(state[4] as List<CssParseError>);
    _errorTokens
      ..clear()
      ..addAll(state[5] as List<int>);
    _blockErrorBases
      ..clear()
      ..addAll(state[6] as List<int>);
    _inStyleRuleBody = state[7] as bool;
    _declarationDepth = state[8] as int;
    _selectorListErrored = state[9] as bool;
  }

  bool _contiguous(int i) => _tokens[i + 1].start == _tokens[i].end;

  /// Whether the token at [i] opens an SCSS `#{` / LESS `@{` or `${`
  /// interpolation (prefix and `{` adjacent).
  bool _isInterpolationStartAt(int i) {
    if (i + 1 >= _tokens.length) return false;
    final CssToken t = _tokens[i];
    final CssToken n = _tokens[i + 1];
    if (n.type != CssTokenType.curlyL || n.start != t.end) return false;
    if (_isScss) {
      return t.type == CssTokenType.delimiter && t.text == '#';
    }
    if (_isLess) {
      return (t.type == CssTokenType.delimiter && t.text == '@') ||
          t.type == CssTokenType.dollar;
    }
    return false;
  }

  bool _isInterpolationStart() => _isInterpolationStartAt(_index);

  bool _isScssVariableStart() =>
      _isScss &&
      _current.type == CssTokenType.dollar &&
      _peek(1).type == CssTokenType.ident &&
      _peek(1).start == _current.end;

  bool _isScssVariableStartAt(int i) {
    if (!_isScss) return false;
    final CssToken dollar = _tokenAt(i);
    final CssToken name = _tokenAt(i + 1);
    return dollar.type == CssTokenType.dollar &&
        name.type == CssTokenType.ident &&
        name.start == dollar.end;
  }

  bool _isLessVariableReferenceStart() {
    if (!_isLess) return false;
    if (_current.type == CssTokenType.atKeyword) return true;
    return _current.type == CssTokenType.dollar &&
        _peek(1).type == CssTokenType.ident &&
        _peek(1).start == _current.end;
  }

  // -------------------------------------------------------------------------
  // Stylesheet / statements.
  // -------------------------------------------------------------------------

  CssStylesheet _parseStylesheet() {
    final CssStylesheet sheet = CssStylesheet(text.length, text.length);
    // Upstream `_parseStylesheet` keeps a single `inRecovery` flag: after an
    // unexpected top-level token it reports `css-ruleorselectorexpected`
    // once and then consumes following junk tokens without new diagnostics
    // until a statement parses again.
    bool inRecovery = false;
    // Upstream `finish(Stylesheet)` uses `prevToken`, which only advances for
    // tokens consumed by a parsed statement or the statement-loop semicolons
    // (recovery `resync` scans tokens without touching `prevToken`). Track the
    // end after each successful statement (plus its consumed `;`) so a
    // trailing statement semicolon is included while recovery junk is not.
    int lastStatementEnd = -1;
    while (!_atEnd) {
      if (_current.type == CssTokenType.semicolon) {
        // Empty statements between rules are tolerated without diagnostics.
        // Upstream's `while (accept(SemiColon))` also clears `inRecovery`.
        _advance();
        inRecovery = false;
        continue;
      }
      final int before = _index;
      final CssNode? statement = _parseStatement(topLevel: true);
      if (statement != null) {
        sheet.addChild(statement);
        // Upstream `_parseStylesheet` applies `_needsSemicolonAfter` to every
        // statement. The port's shared generic at-rule parser (`@warn` /
        // `@return` / `@import` / unknown at-rules) consumes its own `;` and
        // any trailing prelude tokens, so only statements whose parsers leave
        // the terminator in place (variable declarations, mixin references
        // without content, and the dedicated `@content` / `@warn` / `@debug` /
        // `@error` handlers) can report the missing `;` here without false
        // positives.
        if (((statement is CssVariableDeclaration &&
                    statement.needsSemicolon) ||
                (statement is CssMixinReference &&
                    _needsSemicolonAfter(statement)) ||
                (statement is CssAtRule &&
                    (statement.lowerName == 'content' ||
                        statement.lowerName == 'warn' ||
                        statement.lowerName == 'debug' ||
                        statement.lowerName == 'error'))) &&
            !_atEnd &&
            _current.type != CssTokenType.semicolon) {
          // Upstream `_parseStylesheet`: a top-level statement whose
          // `_needsSemicolonAfter` is true (a `$var` / `@var` declaration,
          // `@include`/`@extend`, `@import`, `@content`/`@return`/debug
          // statement, or a LESS mixin reference) and that is not followed by
          // `;` marks `css-semicolonexpected` on
          // the Stylesheet node at the current token. There is no resync:
          // the following token starts the next stylesheet statement (for
          // `@x: foo-${bar};` the leftover `${bar}` is parsed as a selector
          // and reports `css-lcurlyexpected` at `;`, matching upstream).
          _emitRootError(CssErrorCode.semiColonExpected, _current);
        }
        int statementEnd = statement.end;
        if (statement is CssAtRule && statement.semicolonOffset != null) {
          statementEnd = laterEnd(
            statementEnd,
            statement.semicolonOffset! + 1,
          );
        }
        final int semiEnd = _consumeSemicolons();
        if (semiEnd > statementEnd) statementEnd = semiEnd;
        lastStatementEnd = statementEnd;
        inRecovery = false;
      } else if (_index == before) {
        // Upstream `_parseStylesheet` recovery: unexpected top-level token
        // (e.g. a stray `}`) reports `css-ruleorselectorexpected` once at the
        // token and consumes it; later junk tokens stay silent until a
        // statement parses again.
        if (!inRecovery) {
          _emitRootError(CssErrorCode.ruleOrSelectorExpected, _current);
          inRecovery = true;
        }
        // Upstream's recovery `consumeToken()` advances `prevToken`, which is
        // what `finish(Stylesheet)` uses for the stylesheet end: trailing
        // recovery junk (e.g. the two stray `}` after a failed `@at-root`
        // body) is inside the Stylesheet range, so selection chains include
        // it as the outermost range.
        final CssToken consumed = _advance();
        if (consumed.end > lastStatementEnd) lastStatementEnd = consumed.end;
      }
      if (_index == before) {
        final CssToken consumed = _advance();
        if (consumed.end > lastStatementEnd) lastStatementEnd = consumed.end;
      }
    }
    if (sheet.children.isNotEmpty) {
      sheet.start = sheet.children.first.start;
      sheet.end = lastStatementEnd > sheet.start
          ? lastStatementEnd
          : sheet.children.last.end;
    }
    return sheet;
  }

  int _consumeSemicolons() {
    int end = -1;
    while (_current.type == CssTokenType.semicolon) {
      end = _advance().end;
    }
    return end;
  }

  CssNode? _parseStatement({required bool topLevel}) {
    if (_isScss) {
      if (_current.type == CssTokenType.atKeyword) {
        return _parseScssAtStatement(topLevel: topLevel);
      }
      if (_current.type == CssTokenType.dollar) {
        if (_isScssVariableStart()) {
          final CssVariableDeclaration? declaration =
              _parseScssVariableDeclaration();
          if (declaration != null) return declaration;
        }
        if (topLevel) return null;
        return _parseScssBlockStatement();
      }
      if (topLevel) return _parseRuleSet(nested: false);
      return _parseScssBlockStatement();
    }
    return _parseLessStatement(topLevel: topLevel);
  }

  CssNode? _parseScssBlockStatement() {
    if (_inKeyframesBody && _hasKeyframeSelectorPercentage()) {
      final CssRuleSet? keyframeSelector = _parseKeyframeSelectorRuleSet();
      if (keyframeSelector != null) return keyframeSelector;
    }
    if (_current.type == CssTokenType.atKeyword) {
      return _parseScssAtStatement(topLevel: false);
    }
    if (_isScssVariableStart()) {
      final CssVariableDeclaration? declaration =
          _parseScssVariableDeclaration();
      if (declaration != null) return declaration;
    }
    if (_isScssNestedPropertyStart()) {
      // Upstream `_parseRuleSetDeclaration`: `_tryParseRuleset(true)` fails on
      // `font: {` (a pseudo-class needs a name after `:`), then
      // `_parseDeclaration` parses the property, the colon and
      // `_parseNestedProperties()`. Route it to the declaration parser so the
      // body is a nested-property declaration block, not a nested ruleset.
      return _parseDeclaration();
    }
    if (_looksLikeNestedRule()) return _parseRuleSet(nested: true);
    return _parseDeclaration();
  }

  /// True at `ident : {` (SCSS nested properties, upstream
  /// `Declaration.nestedProperties`). A selector pseudo-class (`a:hover {`)
  /// has an identifier between `:` and `{` and keeps the ruleset path.
  bool _isScssNestedPropertyStart() {
    if (!_isScss) return false;
    if (_current.type != CssTokenType.ident) return false;
    final CssToken colon = _peek(1);
    if (colon.type != CssTokenType.colon) return false;
    return _peek(2).type == CssTokenType.curlyL;
  }

  CssNode? _parseScssAtStatement({required bool topLevel}) {
    final String lower = _current.text.substring(1).toLowerCase();
    switch (lower) {
      case 'mixin':
        return _parseMixinDeclaration(isScss: true);
      case 'function':
        return _parseScssFunctionDeclaration();
      case 'include':
        return _parseScssMixinReference();
      case 'import':
        return _parseScssImport();
      case 'extend':
        // Upstream: `@extend` is a rule-set declaration; at stylesheet level
        // it falls through to the unknown-at-rule handler (linted as
        // `unknownAtRules`).
        if (topLevel) return _parseGenericAtRule();
        return _parseExtendsReference();
      case 'use':
      case 'forward':
        if (_inStyleRuleBody) return _parseGenericAtRule();
        return _parseScssModuleStatement();
      case 'for':
        return _parseScssForStatement();
      case 'each':
        return _parseScssEachStatement();
      case 'if':
        return _parseScssIfStatement();
      case 'while':
        return _parseScssWhileStatement();
      case 'content':
        return _parseScssMixinContentReference();
      case 'warn':
      case 'debug':
      case 'error':
        return _parseScssWarnAndDebug();
      case 'at-root':
        return _parseScssAtRoot();
      default:
        return _parseGenericAtRule();
    }
  }

  /// Upstream `_parseUse` / `_parseForward`: the module URL must be a string
  /// literal; a failure finishes the node at the current token (the stylesheet
  /// loop then recovers on the remaining tokens, which is how `@use x;` also
  /// ends up with a `css-lcurlyexpected` at `;`).
  CssAtRule _parseScssModuleStatement() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: CssAtRuleKind.other,
    );
    if (_current.type != CssTokenType.string) {
      _emitError(CssErrorCode.stringLiteralExpected, _current);
      return atRule;
    }
    final CssToken stringToken = _advance(); // string literal
    // Upstream attaches the literal to the Use/Forward node; completion
    // dispatches `getCompletionForImportPath` on it (the cursor can be inside
    // the quotes or right at its end).
    atRule.addChild(CssStringLiteral(stringToken.start, stringToken.end));
    // Upstream `_parseUse` / `_parseForward` prelude validation. The helpers
    // return `true` when upstream finishes the node at the current error
    // token (leaving it for the stylesheet loop to recover on, e.g.
    // `@use "x" foo;` leaves `foo` to become a recovery ruleset that reports
    // `css-lcurlyexpected` at `;`).
    final String lower = name.toLowerCase();
    final bool stop = lower == 'use'
        ? _parseScssUsePrelude(atRule)
        : _parseScssForwardPrelude(atRule);
    if (stop) {
      // Upstream `finish` uses the previous token: the end of whatever the
      // prelude consumed before the error token (the string itself for
      // `@use "x" foo;`, the `as` ident for `@use "x" as;`).
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
      return atRule;
    }
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 &&
          bracket == 0 &&
          (t.type == CssTokenType.semicolon ||
              t.type == CssTokenType.curlyL ||
              t.type == CssTokenType.curlyR)) {
        break;
      }
      _advance();
    }
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  /// Upstream SCSS `_parseUse` prelude after the module string literal.
  /// Returns `true` when the node was finished at an error token and the
  /// remaining tokens must be left to the stylesheet loop.
  bool _parseScssUsePrelude(CssAtRule atRule) {
    if (_current.type == CssTokenType.semicolon || _atEnd) return false;
    final bool isAs = _current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'as';
    final bool isWith = _current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'with';
    if (!isAs && !isWith) {
      // `finish(node, UnknownKeyword)` at the unexpected token.
      _emitError(CssErrorCode.unknownKeyword, _current);
      return true;
    }
    if (isAs) {
      _advance();
      if (_current.type == CssTokenType.ident) {
        final CssToken alias = _advance();
        // Upstream `setIdentifier(this._parseIdent([Module]), 0)`: the alias
        // is attached at child index 0, before the string literal.
        _insertModuleIdentifier(
          atRule,
          CssIdentifier(alias.start, alias.end, alias.text),
        );
      } else if (_current.type == CssTokenType.star) {
        _advance();
      } else {
        // `finish(node, IdentifierOrWildcardExpected)` at the current token.
        _emitError(CssErrorCode.identifierOrWildcardExpected, _current);
        return true;
      }
    }
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'with') {
      final bool withStop = _parseScssModuleWithPrelude(atRule);
      if (withStop) return true;
    }
    if (_current.type != CssTokenType.semicolon && !_atEnd) {
      _emitError(CssErrorCode.semiColonExpected, _current);
      return true;
    }
    return false;
  }

  /// Upstream SCSS `_parseForward` prelude after the module string literal.
  bool _parseScssForwardPrelude(CssAtRule atRule) {
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'as') {
      _advance();
      if (_current.type != CssTokenType.ident) {
        _emitError(CssErrorCode.identifierExpected, _current);
        return true;
      }
      final CssToken alias = _advance();
      _insertModuleIdentifier(
        atRule,
        CssIdentifier(alias.start, alias.end, alias.text),
      );
      // Wildcard must be adjacent to the identifier (`hasWhitespace() ||
      // !acceptDelim('*')` -> WildcardExpected at the current token).
      if (_current.type != CssTokenType.star || _current.leadingWhitespace) {
        _emitError(CssErrorCode.wildcardExpected, _current);
        return true;
      }
      _advance();
    }
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'with') {
      final bool withStop = _parseScssModuleWithPrelude(atRule);
      if (withStop) return true;
    } else if (_current.type == CssTokenType.ident &&
        (_current.text.toLowerCase() == 'hide' ||
            _current.text.toLowerCase() == 'show')) {
      final CssToken keyword = _advance(); // hide / show
      final List<CssNode> members = <CssNode>[
        CssIdentifier(keyword.start, keyword.end, keyword.text),
      ];
      int listed = 0;
      while (true) {
        if (_isScssVariableStart()) {
          final CssToken dollar = _advance();
          final CssToken name = _advance();
          members.add(
            CssVariable(
              dollar.start,
              name.end,
              text.substring(dollar.start, name.end),
            ),
          );
          listed++;
        } else if (_current.type == CssTokenType.ident) {
          final CssToken name = _advance();
          members.add(CssIdentifier(name.start, name.end, name.text));
          listed++;
        } else {
          break;
        }
        if (_current.type == CssTokenType.comma) _advance();
      }
      if (listed == 0) {
        // `_parseForwardVisibility` needs more than the `show`/`hide`
        // identifier (`node.getChildren().length > 1`).
        _emitError(CssErrorCode.identifierOrVariableExpected, _current);
        return true;
      }
      // Upstream `ForwardVisibility`: `show`/`hide` identifier plus the
      // listed `$variables` / identifiers in source order.
      final CssNode visibility = CssNode(
        CssNodeType.forwardVisibility,
        keyword.start,
        members.last.end,
      );
      for (final CssNode member in members) {
        visibility.addChild(member);
      }
      atRule.addChild(visibility);
    }
    if (_current.type != CssTokenType.semicolon && !_atEnd) {
      _emitError(CssErrorCode.semiColonExpected, _current);
      return true;
    }
    return false;
  }

  /// Upstream SCSS `_parseUse` / `_parseForward` `with (...)` block:
  /// comma-separated `_parseModuleConfigDeclaration`s. Returns `true` when
  /// the node finished at an error token.
  bool _parseScssModuleWithPrelude(CssAtRule atRule) {
    _advance(); // `with`
    if (_current.type != CssTokenType.parenL) {
      // `finish(node, LeftParenthesisExpected, [ParenthesisR])`: mark the
      // error at the current token and resync to (and consume) `)`.
      _emitError(CssErrorCode.leftParentExpected, _current);
      while (!_atEnd && _current.type != CssTokenType.parenR) {
        _advance();
      }
      if (!_atEnd) _advance();
      return true;
    }
    _advance(); // `(`
    final List<CssNode> configs = <CssNode>[];
    if (!_parseScssModuleConfigDeclaration(atRule, configs)) {
      _emitError(CssErrorCode.variableNameExpected, _current);
      _attachModuleConfigurationList(atRule, configs);
      return true;
    }
    while (_current.type == CssTokenType.comma) {
      _advance();
      if (_current.type == CssTokenType.parenR) break;
      if (!_parseScssModuleConfigDeclaration(atRule, configs)) {
        _emitError(CssErrorCode.variableNameExpected, _current);
        _attachModuleConfigurationList(atRule, configs);
        return true;
      }
    }
    if (_current.type != CssTokenType.parenR) {
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
      _attachModuleConfigurationList(atRule, configs);
      return true;
    }
    _advance(); // `)`
    _attachModuleConfigurationList(atRule, configs);
    return false;
  }

  /// Attaches the upstream `Use/Forward > Nodelist > ModuleConfiguration`
  /// wrapper for the parsed configuration entries. The Nodelist spans from the
  /// first to the last configuration (same range as a single configuration,
  /// so selection skips it).
  void _attachModuleConfigurationList(CssAtRule atRule, List<CssNode> configs) {
    if (configs.isEmpty) return;
    final CssNode list = CssNode(
      CssNodeType.nodelist,
      configs.first.start,
      configs.last.end,
    );
    for (final CssNode config in configs) {
      list.addChild(config);
    }
    atRule.addChild(list);
  }

  /// Inserts the `as <alias>` identifier at upstream's child index 0 (before
  /// the module string literal). The upstream child order makes selection
  /// skip the alias (the string child is searched first by
  /// `findFirstChildBeforeOffset`), so the port mirrors both the node and the
  /// order.
  void _insertModuleIdentifier(CssAtRule atRule, CssIdentifier identifier) {
    identifier.parent = atRule;
    atRule.children.insert(0, identifier);
  }

  /// Upstream SCSS `_parseModuleConfigDeclaration`: `$var: expr [!default]`.
  /// Returns `false` when no variable starts the declaration; value/colon
  /// errors emit `css-varvalueexpected` at the current token and stop before
  /// the next `,` / `)` (upstream `resyncStopTokens`).
  bool _parseScssModuleConfigDeclaration(
    CssAtRule atRule,
    List<CssNode> configs,
  ) {
    if (!_isScssVariableStart()) return false;
    final CssToken dollar = _advance(); // `$`
    final CssToken variableName = _advance(); // name
    final int variableEnd = variableName.end;
    final CssVariable variable = CssVariable(
      dollar.start,
      variableEnd,
      text.substring(dollar.start, variableEnd),
    );
    if (_current.type != CssTokenType.colon) {
      _emitError(CssErrorCode.variableValueExpected, _current);
      final CssNode config = CssNode(
        CssNodeType.moduleConfiguration,
        dollar.start,
        _lastEnd > dollar.start ? _lastEnd : dollar.start,
      );
      config.addChild(variable);
      configs.add(config);
      while (!_atEnd &&
          _current.type != CssTokenType.comma &&
          _current.type != CssTokenType.parenR) {
        _advance();
      }
      return true;
    }
    _advance(); // `:`
    CssValueExpression? value;
    if (!(_atEnd ||
        _current.type == CssTokenType.comma ||
        _current.type == CssTokenType.parenR ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR ||
        _current.type == CssTokenType.curlyL ||
        _current.type == CssTokenType.bang)) {
      value = _parseValue(stopAtComma: true, stopAtParenR: true);
    }
    if (value == null) {
      _emitError(CssErrorCode.variableValueExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.comma &&
          _current.type != CssTokenType.parenR) {
        _advance();
      }
      return true;
    }
    // Upstream `ModuleConfiguration` children are `[value, Variable]` (the
    // value is attached at index 0 by `setValue`, then the variable). The
    // value subtree feeds document colors, selection ranges and completion.
    final CssNode config = CssNode(
      CssNodeType.moduleConfiguration,
      dollar.start,
      value.end,
    );
    config.addChild(value);
    config.addChild(variable);
    if (_current.type == CssTokenType.bang) {
      _advance();
      if (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'default' &&
          !_current.leadingWhitespace) {
        _advance();
      } else {
        _emitError(CssErrorCode.unknownKeyword, _current);
      }
      // Upstream `finish(node)` includes the consumed `!default` flag in the
      // ModuleConfiguration range (the node has no `Prio` child).
      config.end = _lastEnd > config.end ? _lastEnd : config.end;
    }
    configs.add(config);
    return true;
  }

  /// Upstream SCSS `_parseImport`: `@import` followed by a `url(...)` or string
  /// literal (`_parseURILiteral() || _parseStringLiteral()`), then SCSS-only
  /// comma-separated literals, then an optional media query list up to `;` /
  /// EOF. Each literal becomes a `CssStringLiteral` child of the `@import`
  /// at-rule so completion inside any of them reaches the import-path branch
  /// (`isImportPathParent(Import)`; participant-only upstream -> empty list).
  /// A missing literal reports `css-uriorstringexpected` and finishes the
  /// at-rule at the `@import` keyword.
  CssAtRule _parseScssImport() {
    final CssToken at = _advance();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
      lowerName: at.text.substring(1).toLowerCase(),
      kind: CssAtRuleKind.importRule,
    );
    CssStringLiteral? literal = _parseImportLiteral();
    if (literal == null) {
      _emitError(CssErrorCode.uriOrStringExpected, _current);
      // Upstream finishes the Import at `@import`; the remaining tokens are
      // consumed by stylesheet recovery. Keep them in this at-rule's span so
      // completion falls through to the top-level list like upstream (the
      // port's stylesheet root is not a node-path ancestor candidate).
      return _finishImportAtRule(atRule, at);
    }
    atRule.addChild(literal);
    while (_current.type == CssTokenType.comma) {
      _advance();
      literal = _parseImportLiteral();
      if (literal == null) {
        // Upstream `finish(node, URIOrStringExpected)` ends the Import at the
        // previous token (the comma); the stylesheet recovery sees the rest.
        _emitError(CssErrorCode.uriOrStringExpected, _current);
        return _finishImportAtRule(atRule, at);
      }
      atRule.addChild(literal);
    }
    return _finishImportAtRule(atRule, at);
  }

  /// Consumes the media query list / remaining prelude tokens of an `@import`
  /// statement up to `;`, `{`, `}`, or EOF (paren/bracket aware). The at-rule
  /// span includes the tail so a cursor there falls through to the top-level
  /// list like upstream (the tail nodes are not completion targets).
  CssAtRule _finishImportAtRule(CssAtRule atRule, CssToken at) {
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 &&
          bracket == 0 &&
          (t.type == CssTokenType.semicolon ||
              t.type == CssTokenType.curlyL ||
              t.type == CssTokenType.curlyR)) {
        break;
      }
      _advance();
    }
    final int contentEnd = laterEnd(at.end, _lastEnd);
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      // Upstream `_parseImport` / `_completeParseImport` finishes before the
      // terminator: `prevToken` is the last literal/media-query token and the
      // `;` is consumed by the stylesheet loop, so the Import range excludes
      // the semicolon (`@use`, which accepts `;` itself, keeps including it).
      atRule.end = contentEnd;
    } else {
      atRule.end = laterEnd(at.end, _lastEnd);
    }
    return atRule;
  }

  /// `_parseURILiteral() || _parseStringLiteral()` for `@import`: a `url(...)`
  /// / `url-prefix(...)` sequence spans from the identifier through the
  /// closing `)`; a string token is its own span. Both are surfaced as
  /// `CssStringLiteral` (upstream `URILiteral` uses participant-only
  /// `getCompletionForUriLiteralValue`, `StringLiteral` uses participant-only
  /// `getCompletionForImportPath`; Monaco registers no participants, so both
  /// produce the same empty list).
  CssStringLiteral? _parseImportLiteral() {
    final String lower = _current.text.toLowerCase();
    if (_current.type == CssTokenType.ident &&
        (lower == 'url' || lower == 'url-prefix') &&
        _peek(1).type == CssTokenType.parenL &&
        _peek(1).start == _current.end) {
      final CssToken url = _advance();
      _advance(); // `(`
      int depth = 1;
      int end = _lastEnd;
      while (!_atEnd) {
        final CssToken token = _current;
        if (token.type == CssTokenType.semicolon ||
            token.type == CssTokenType.curlyL ||
            token.type == CssTokenType.curlyR) {
          // Unclosed `url(`: upstream `_parseURILiteral` reports
          // `css-rparenthesisexpected` and finishes at the previous token.
          break;
        }
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            final CssToken close = _advance();
            return CssStringLiteral(url.start, close.end);
          }
        }
        end = _advance().end;
      }
      return CssStringLiteral(url.start, laterEnd(url.end, end));
    }
    if (_current.type == CssTokenType.string) {
      final CssToken string = _advance();
      return CssStringLiteral(string.start, string.end);
    }
    return null;
  }

  /// Upstream SCSS `_internalParseIfStatement` (diagnostics/body shape):
  /// consume `@if`; `_parseExpr(true)` is REQUIRED — when it fails the node is
  /// finished with `css-expressionexpected` at the current token and nothing
  /// is consumed afterwards (the error token stays for the enclosing
  /// Stylesheet/Declarations recovery: `@if { color: red; }` becomes a
  /// recovery ruleset with `css-lcurlyexpected` at `:` and the Stylesheet's
  /// `css-ruleorselectorexpected` at the leftover `}`). After a parsed
  /// condition `_parseBody` requires `{`; otherwise the block reports
  /// `css-lcurlyexpected` at the current token and resyncs `[CurlyR,
  /// SemiColon]` consuming the first stop token (`@if $x color: red; }`
  /// reports at `:` and leaves the `}` to the Stylesheet).
  CssAtRule _parseScssIfStatement() {
    final CssToken at = _advance(); // `@if`
    return _parseScssIfClause(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
    );
  }

  /// Shared body of upstream `_internalParseIfStatement`: the `@if` (or the
  /// `if` of an `@else if` chain) keyword has been consumed; [start]/[end]
  /// are its token span. A missing condition finishes the node at the error
  /// token; a missing body reports `css-lcurlyexpected` there and resyncs
  /// `[CurlyR, SemiColon]`. After a parsed body it consumes the recursive
  /// `@else if ...` / `@else { ... }` chain (upstream `acceptKeyword('@else')`
  /// consumes the keyword even when neither `if` nor `{` follows, leaving the
  /// following tokens to the caller's recovery).
  CssAtRule _parseScssIfClause({
    required int start,
    required int end,
    required String name,
  }) {
    final CssAtRule atRule = CssAtRule(
      start: start,
      end: end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: _classifyAtRule(name.toLowerCase()),
    );
    final CssValueExpression? condition = _parseValue(stopAtComma: true);
    if (condition == null) {
      _emitError(CssErrorCode.expressionExpected, _current);
      return atRule;
    }
    atRule.addChild(condition);
    atRule.end = condition.end;
    _parseScssControlBody(atRule);
    // Upstream `_internalParseIfStatement` checks `acceptKeyword('@else')`
    // after `_parseBody` even when the body failed (its resync may have
    // consumed a `;`/`}` and landed on `@else`).
    if (_current.type == CssTokenType.atKeyword &&
        _current.text.toLowerCase() == '@else') {
      _advance(); // `@else`
      if (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'if') {
        final CssToken ifToken = _advance();
        final CssAtRule elseIf = _parseScssIfClause(
          start: ifToken.start,
          end: ifToken.end,
          name: 'if',
        );
        atRule.addChild(elseIf);
        atRule.end = laterEnd(atRule.end, elseIf.end);
      } else if (_current.type == CssTokenType.curlyL) {
        final CssDeclarations elseBody =
            _inScssFunctionBody
                ? _parseFunctionBodyDeclarations()
                : _parseDeclarations(styleRuleBody: true);
        // Upstream wraps the `@else { ... }` body in an equal-range
        // `ElseStatement`; selection ranges skip that wrapper's inner step.
        elseBody.isElseStatementBody = true;
        atRule.addChild(elseBody);
        atRule.end = laterEnd(atRule.end, elseBody.end);
      } else {
        // `@else` consumed with neither `if` nor `{`: upstream returns; the
        // following tokens (e.g. `$y;`) are parsed by the enclosing recovery.
        atRule.end = laterEnd(atRule.end, _lastEnd);
      }
    }
    return atRule;
  }

  /// Upstream `_parseBody(node, parseStatement)` for SCSS control statements:
  /// requires `{`; a missing block reports `css-lcurlyexpected` at the current
  /// token and resyncs `[CurlyR, SemiColon]` (consuming the first stop token).
  /// The body uses `_parseRuleSetDeclaration`-equivalent statements, or
  /// `_parseFunctionBodyDeclaration` when the control statement sits inside an
  /// SCSS `@function` body.
  CssDeclarations? _parseScssControlBody(CssAtRule atRule) {
    if (_current.type != CssTokenType.curlyL) {
      _emitError(CssErrorCode.leftCurlyExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
      if (!_atEnd) {
        final CssToken stop = _advance();
        if (stop.type == CssTokenType.semicolon) {
          atRule.semicolonOffset = stop.start;
        }
        atRule.end = laterEnd(atRule.end, stop.end);
      } else {
        atRule.end = laterEnd(atRule.end, _lastEnd);
      }
      return null;
    }
    final CssDeclarations block = _inScssFunctionBody
        ? _parseFunctionBodyDeclarations()
        : _parseDeclarations(styleRuleBody: true);
    atRule
      ..hasBlock = true
      ..addChild(block)
      ..block = block
      ..end = block.end;
    return block;
  }

  /// Upstream `_parseBinaryExpr()` as used by `@while` / `@for` preludes:
  /// a single term/operator chain — not `_parseExpr`'s adjacent-term list.
  CssValueExpression? _parseScssBinaryExpression() {
    final int start = _current.start;
    final CssValueExpression expression = CssValueExpression(start, start);
    if (!_parseValueBinaryExprInto(expression)) return null;
    expression.end = _lastEnd > expression.start ? _lastEnd : expression.start;
    return expression;
  }

  /// Upstream SCSS `_parseWhileStatement`: `_parseBinaryExpr()`, then
  /// `_parseBody`. A missing expression finishes with
  /// `css-expressionexpected` at the current token and resyncs `[CurlyR]`
  /// (consuming the first `}`, or EOF), so the block is not parsed.
  CssAtRule _parseScssWhileStatement() {
    final CssToken at = _advance(); // `@while`
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: _classifyAtRule(name.toLowerCase()),
    );
    final CssValueExpression? condition = _parseScssBinaryExpression();
    if (condition == null) {
      _emitError(CssErrorCode.expressionExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    atRule.addChild(condition);
    atRule.end = condition.end;
    _parseScssControlBody(atRule);
    return atRule;
  }

  /// Upstream SCSS `_parseForStatement`: `@for $var from` binary-expr
  /// (`to`|`through`) binary-expr `{ body }`. Every failed prelude step finishes
  /// the node at the current token and resyncs `[CurlyR]` (consuming the first
  /// `}`, or EOF); a parsed prelude requires `{` (resync `[CurlyR,
  /// SemiColon]`). The loop variable is registered in the body scope only
  /// when `_parseBody` actually parsed a body block.
  CssAtRule _parseScssForStatement() {
    final CssToken at = _advance(); // `@for`
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: 'for',
      lowerName: 'for',
      kind: _classifyAtRule('for'),
    );
    if (!_isScssVariableAt(_index)) {
      _emitError(CssErrorCode.variableNameExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    final CssVariable variable = _scssVariableAt(_index)!;
    atRule.addChild(variable);
    _advance();
    _advance();
    atRule.end = variable.end;
    if (!_isIdentAt(_index, 'from')) {
      _emitError(CssErrorCode.scssFromExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    _advance(); // `from`
    final CssValueExpression? from = _parseScssBinaryExpression();
    if (from == null) {
      _emitError(CssErrorCode.expressionExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    atRule.addChild(from);
    atRule.end = from.end;
    if (!(_isIdentAt(_index, 'to') || _isIdentAt(_index, 'through'))) {
      _emitError(CssErrorCode.scssThroughOrToExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    _advance();
    final CssValueExpression? through = _parseScssBinaryExpression();
    if (through == null) {
      _emitError(CssErrorCode.expressionExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    atRule.addChild(through);
    atRule.end = through.end;
    final CssDeclarations? block = _parseScssControlBody(atRule);
    if (block != null) atRule.controlVariables.add(variable);
    return atRule;
  }

  /// Upstream SCSS `_parseEachStatement`: `@each $var[, $var]* in` expr
  /// `{ body }`. Missing variables / `in` / expression resync `[CurlyR]`;
  /// `_parseExpr()` (commas allowed) is the expression; a parsed prelude
  /// requires `{` (resync `[CurlyR, SemiColon]`). All bindings register in
  /// the body scope only when the body block parsed.
  CssAtRule _parseScssEachStatement() {
    final CssToken at = _advance(); // `@each`
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: 'each',
      lowerName: 'each',
      kind: _classifyAtRule('each'),
    );
    final List<CssVariable> variables = <CssVariable>[];
    bool variableFailure = false;
    if (!_isScssVariableAt(_index)) {
      variableFailure = true;
    } else {
      variables.add(_scssVariableAt(_index)!);
      _advance();
      _advance();
      atRule.end = variables.last.end;
      while (_current.type == CssTokenType.comma) {
        _advance();
        if (!_isScssVariableAt(_index)) {
          variableFailure = true;
          break;
        }
        variables.add(_scssVariableAt(_index)!);
        _advance();
        _advance();
        atRule.end = variables.last.end;
      }
    }
    if (variableFailure) {
      _emitError(CssErrorCode.variableNameExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    for (final CssVariable variable in variables) {
      atRule.addChild(variable);
    }
    if (!_isIdentAt(_index, 'in')) {
      _emitError(
        CssErrorCode.scssFromExpected,
        _current,
        message: "'in' expected",
      );
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    _advance();
    final CssValueExpression? expression = _parseValue();
    if (expression == null) {
      _emitError(CssErrorCode.expressionExpected, _current);
      _resyncToCurlyR();
      atRule.end = laterEnd(atRule.end, _lastEnd);
      return atRule;
    }
    atRule.addChild(expression);
    atRule.end = expression.end;
    final CssDeclarations? block = _parseScssControlBody(atRule);
    if (block != null) atRule.controlVariables.addAll(variables);
    return atRule;
  }

  /// Upstream SCSS `_parseMixinContent`: `@content` with an optional `(args)`
  /// list of `_parseFunctionArgument()`s. The port keeps a tolerant
  /// `CssAtRule` (no `FunctionArgument` children, arguments live in
  /// `colorOnlyChildren` for colors/completion-crash detection) and mirrors
  /// the markers: an argument that fails after a comma reports
  /// `css-expressionexpected`, a missing `)` reports
  /// `css-rparentexpected` at the current token, and the trailing `;` is left
  /// for the declaration/stylesheet loop exactly like upstream.
  CssAtRule _parseScssMixinContentReference() {
    final CssToken at = _advance(); // `@content`
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
      lowerName: 'content',
      kind: _classifyAtRule('content'),
    );
    final List<CssFunctionArgument> arguments = <CssFunctionArgument>[];
    if (_current.type == CssTokenType.parenL) {
      _advance(); // `(`
      bool hadArgument = false;
      bool argFailedAfterSeparator = false;
      if (_current.type != CssTokenType.parenR) {
        while (true) {
          final CssFunctionArgument? argument = _parseMixinArgument();
          if (argument == null) {
            if (hadArgument) argFailedAfterSeparator = true;
            break;
          }
          hadArgument = true;
          arguments.add(argument);
          if (_current.type == CssTokenType.comma) {
            _advance();
            if (_current.type == CssTokenType.parenR) break;
            continue;
          }
          break;
        }
      }
      if (argFailedAfterSeparator ||
          _current.type != CssTokenType.parenR) {
        _emitError(
          argFailedAfterSeparator
              ? CssErrorCode.expressionExpected
              : CssErrorCode.rightParenthesisExpected,
          _current,
        );
        atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
        // Upstream `@content(red)` parses the argument as a
        // `FunctionArgument` -> `Expression` child, so document colors report
        // `red` even when the closing `)` is missing. The port keeps the
        // argument subtrees out of [children] (the tolerant at-rule stays as
        // captured for selection) and exposes them for color discovery and
        // completion.
        _attachContentArguments(atRule, arguments);
        return atRule;
      }
      final CssToken close = _advance();
      atRule.end = close.end;
    }
    _attachContentArguments(atRule, arguments);
    return atRule;
  }

  /// Links the parsed `@content(...)` arguments to their at-rule while keeping
  /// them out of [children] (selection ranges and document colors read the
  /// captured shape). Completion visits the argument subtrees explicitly
  /// from the at-rule and rebuilds the ancestor chain through
  /// [CssNode.parent], so the top-level `FunctionArgument` nodes need their
  /// parent set to the `@content` at-rule.
  void _attachContentArguments(
    CssAtRule atRule,
    List<CssFunctionArgument> arguments,
  ) {
    for (final CssFunctionArgument argument in arguments) {
      argument.parent = atRule;
      atRule.colorOnlyChildren.add(argument);
    }
  }

  /// Upstream SCSS `_parseWarnAndDebug`: `@warn` / `@debug` / `@error` with an
  /// optional `_parseExpr()`. The trailing `;` is left to the declarations /
  /// Stylesheet loop (not consumed, unlike the tolerant generic at-rule
  /// scanner), so a missing `;` before the next statement is reported by the
  /// enclosing loop (`_needsSemicolonAfter` for the `Debug` node) and a
  /// malformed parenthesised expression reports `css-rparentexpected` at the
  /// current token.
  CssAtRule _parseScssWarnAndDebug() {
    final CssToken at = _advance();
    final String lower = at.text.substring(1).toLowerCase();
    final CssValueExpression? value = _parseValue();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: value?.end ?? at.end,
      name: at.text.substring(1),
      lowerName: lower,
      kind: CssAtRuleKind.other,
    );
    if (value != null) atRule.addChild(value);
    return atRule;
  }

  bool _isScssVariableAt(int i) {
    final CssToken token = _tokenAt(i);
    final CssToken next = _tokenAt(i + 1);
    return token.type == CssTokenType.dollar &&
        next.type == CssTokenType.ident &&
        next.start == token.end;
  }

  bool _isIdentAt(int i, String lowerText) {
    final CssToken token = _tokenAt(i);
    return token.type == CssTokenType.ident &&
        token.text.toLowerCase() == lowerText;
  }

  /// `CssVariable` for the SCSS variable starting at token index [i], or null.
  CssVariable? _scssVariableAt(int i) {
    if (!_isScssVariableAt(i)) return null;
    final CssToken dollar = _tokenAt(i);
    final CssToken ident = _tokenAt(i + 1);
    return CssVariable(dollar.start, ident.end, '\$${ident.text}');
  }

  CssNode? _parseLessStatement({required bool topLevel}) {
    if (!topLevel && _inKeyframesBody && _hasKeyframeSelectorPercentage()) {
      final CssRuleSet? keyframeSelector = _parseKeyframeSelectorRuleSet();
      if (keyframeSelector != null) return keyframeSelector;
    }
    if (_current.type == CssTokenType.atKeyword) {
      if (_peek(1).type == CssTokenType.colon) {
        return _parseLessVariableDeclaration();
      }
      final String lower = _current.text.substring(1).toLowerCase();
      if (lower == 'plugin' && !_inStyleRuleBody) {
        return _parseLessPluginStatement();
      }
      if (lower == 'import' || lower == 'import-once') {
        return _parseLessImport();
      }
      if (_peek(1).type == CssTokenType.bracketL) {
        // A lookup in the variable name (`@map[a]: 1;`): upstream
        // `_parseVariable(true)` still runs `_addLookupChildren`.
        final CssVariableDeclaration? lookupDeclaration =
            _parseLessLookupVariableDeclaration();
        if (lookupDeclaration != null) return lookupDeclaration;
      }
      if (!topLevel) {
        // Only `_parseRuleSetDeclaration` (block/declaration context) reaches
        // upstream LESS `_parseDetachedRuleSetMixin`; top-level `@foo(...)`
        // at-rules go through `_parseStylesheetAtStatement` as unknown rules.
        final CssNode? detachedMixin =
            _parseLessDetachedRuleSetMixinReference();
        if (detachedMixin != null) return detachedMixin;
      }
      return _parseGenericAtRule();
    }
    if (_looksLikeLessMixinDeclaration()) {
      final CssNode? declaration = _parseMixinDeclaration(isScss: false);
      if (declaration != null) return declaration;
      // Upstream `_tryParseMixinDeclaration() || _tryParseMixinReference()`:
      // a failed declaration attempt restored the mark, so the same tokens
      // are tried as a mixin reference.
    }
    final bool mixinRefStart = _isLessMixinReferenceStart();
    if (topLevel) {
      if (mixinRefStart && !_looksLikeNestedRule()) {
        final CssNode? reference = _tryParseLessMixinReference();
        if (reference != null) return reference;
      }
      return _parseRuleSet(nested: false);
    }
    if (mixinRefStart && !_looksLikeNestedRule()) {
      final CssNode? reference = _tryParseLessMixinReference();
      if (reference != null) return reference;
    }
    if (_looksLikeNestedRule()) return _parseRuleSet(nested: true);
    // LESS `_parseExtend`: a block-level `&:extend(.foo);` statement inside a
    // declarations block. `_looksLikeNestedRule()` runs first (upstream
    // `_tryParseRuleset(true)`), so `&:extend(.foo) { ... }` still becomes a
    // ruleset; without a following `{` the extend parser takes over.
    if (_isLessExtendBlockStart()) {
      final CssExtendsReference? reference = _parseLessExtendBlock();
      if (reference != null) return reference;
    }
    return _parseDeclaration();
  }

  /// Upstream LESS `_parseDetachedRuleSetMixin`: an `@name()` statement (the
  /// `@`-keyword immediately followed by `(`; a whitespace between them makes
  /// upstream restore and fall through). Upstream creates a `MixinReference`
  /// spanning `@name()` with the `VariableName` (`@name`) as its only child;
  /// a missing `)` reports `css-rparentexpected` at the current token and
  /// keeps the previous token's end.
  CssNode? _parseLessDetachedRuleSetMixinReference() {
    if (!_isLess) return null;
    if (_current.type != CssTokenType.atKeyword) return null;
    final CssToken open = _peek(1);
    if (open.type != CssTokenType.parenL || open.leadingWhitespace) {
      return null;
    }
    final CssToken at = _advance(); // `@name`
    _advance(); // `(`
    final CssVariable variable = CssVariable(at.start, at.end, at.text);
    final CssMixinReference reference = CssMixinReference(
      at.start,
      open.end,
      name: at.text,
      identifier: null,
    );
    reference.addChild(variable);
    if (_current.type == CssTokenType.parenR) {
      reference.end = _advance().end;
    } else {
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
      reference.end = _lastEnd > reference.start ? _lastEnd : open.end;
    }
    return reference;
  }

  /// Whether the current tokens start a LESS block-level `&:extend(...)`
  /// statement (`LESSParser._parseExtend`: `&` immediately followed by `:`,
  /// `extend`, `(`). Whitespace after `:` / `extend` / `(` is accepted like
  /// upstream's `acceptIdent` / `accept(ParenthesisL)`.
  bool _isLessExtendBlockStart() {
    if (!_isLess) return false;
    final CssToken amp = _tokenAt(_index);
    if (amp.type != CssTokenType.ampersand) return false;
    final CssToken colon = _tokenAt(_index + 1);
    if (colon.type != CssTokenType.colon || colon.start != amp.end) {
      return false;
    }
    final CssToken extend = _tokenAt(_index + 2);
    if (extend.type != CssTokenType.ident ||
        extend.text.toLowerCase() != 'extend') {
      return false;
    }
    return _tokenAt(_index + 3).type == CssTokenType.parenL;
  }

  /// Upstream `LESSParser._parseExtend` + `_completeExtends` at block level:
  /// `&:extend(<selector list>)` becomes an `ExtendsReference` node spanning
  /// `&` through `)`; the `;` is left for the declarations loop (upstream
  /// `_needsSemicolonAfter` is true for `ExtendsReference`).
  CssExtendsReference? _parseLessExtendBlock() {
    if (!_isLess || !_isLessExtendBlockStart()) return null;
    final CssToken amp = _advance(); // `&`
    _advance(); // `:`
    _advance(); // `extend`
    _advance(); // `(`
    final CssSelectorList? selectors = _parseSelectorList(nested: true);
    if (selectors == null) {
      _emitError(CssErrorCode.selectorExpected, _current);
      return CssExtendsReference(
        amp.start,
        _lastEnd > amp.end ? _lastEnd : amp.end,
      );
    }
    int end = _lastEnd;
    if (_current.type == CssTokenType.parenR) {
      end = _advance().end;
    } else {
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
      if (_lastEnd > end) end = _lastEnd;
    }
    return CssExtendsReference(amp.start, end);
  }

  /// Upstream LESS `_parsePlugin`: `@plugin "string";` — a string literal and a
  /// terminating `;` are required.
  CssAtRule _parseLessPluginStatement() {
    final CssToken at = _advance();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
      lowerName: at.text.substring(1).toLowerCase(),
      kind: CssAtRuleKind.other,
    );
    if (_current.type != CssTokenType.string) {
      _emitError(CssErrorCode.stringLiteralExpected, _current);
      return atRule;
    }
    final CssToken literal = _advance();
    // Upstream `_parsePlugin`: `node.addChild(_parseStringLiteral())`, so the
    // quoted literal is a `StringLiteral` child of the Plugin node.
    atRule.addChild(CssStringLiteral(literal.start, literal.end));
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      _emitError(CssErrorCode.semiColonExpected, _current);
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  /// Upstream LESS `_parseImport` for `@import` and `@import-once`: an optional
  /// `(less, css, ...)` option list, then one `url(...)` or string literal
  /// (shown up as an `Import` child for completion), then an optional media
  /// query list up to `;`/EOF. A missing literal reports
  /// `css-uriorstringexpected` and resyncs consuming through the next `;`
  /// (matching the previous `@import-once` recovery).
  CssAtRule _parseLessImport() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: CssAtRuleKind.importRule,
    );
    if (_current.type == CssTokenType.parenL) {
      // `@import (less, css) "x";`: consume the balanced option list.
      int depth = 0;
      while (!_atEnd) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) break;
        }
        if (token.type == CssTokenType.semicolon ||
            token.type == CssTokenType.curlyL ||
            token.type == CssTokenType.curlyR) {
          break;
        }
      }
    }
    final CssStringLiteral? literal = _parseImportLiteral();
    if (literal == null) {
      _emitError(CssErrorCode.uriOrStringExpected, _current);
      while (!_atEnd) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.semicolon) {
          atRule.semicolonOffset = token.start;
          atRule.end = token.end;
          break;
        }
      }
      if (_atEnd) atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
      return atRule;
    }
    atRule.addChild(literal);
    return _finishImportAtRule(atRule, at);
  }

  bool _isLessMixinReferenceStart() {
    if (!_isLess) return false;
    final CssToken t = _current;
    if (t.type == CssTokenType.dot) {
      return _peek(1).type == CssTokenType.ident &&
          _peek(1).start == t.end;
    }
    if (t.type == CssTokenType.hash) return true;
    return false;
  }

  bool _looksLikeLessMixinDeclaration() {
    if (!_isLess) return false;
    int i = _index;
    final CssToken t = _tokens[i];
    if (t.type == CssTokenType.dot) {
      if (i + 1 >= _tokens.length) return false;
      if (_tokens[i + 1].type != CssTokenType.ident ||
          _tokens[i + 1].start != t.end) {
        return false;
      }
      i += 2;
    } else if (t.type == CssTokenType.hash) {
      i += 1;
    } else {
      return false;
    }
    if (i >= _tokens.length || _tokens[i].type != CssTokenType.parenL) {
      return false;
    }
    int depth = 0;
    while (i < _tokens.length) {
      if (_tokens[i].type == CssTokenType.parenL) depth++;
      if (_tokens[i].type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) break;
      }
      if (_tokens[i].type == CssTokenType.eof) return false;
      i++;
    }
    if (i >= _tokens.length || depth != 0) return false;
    i++;
    // Optional `when (...)` guard before the body.
    while (i < _tokens.length && _tokens[i].type != CssTokenType.curlyL) {
      if (_tokens[i].type == CssTokenType.semicolon ||
          _tokens[i].type == CssTokenType.curlyR ||
          _tokens[i].type == CssTokenType.eof) {
        return false;
      }
      i++;
    }
    return i < _tokens.length && _tokens[i].type == CssTokenType.curlyL;
  }

  /// Upstream `_tryParseRuleset(true)`: attempt a nested selector list and
  /// succeed only when `{` follows it; otherwise restore the token/error
  /// state and let the caller parse a declaration (or mixin reference).
  ///
  /// The previous implementation was a flat scan for the next `{` before a
  /// `;`/`}`. That misclassified declaration continuations whose next line
  /// looks like a nested selector (`color: red\n  .b {`, `&:hover {`,
  /// `@media (...) {`): upstream's selector parser fails on the declaration
  /// colon (`: red` has whitespace after the colon so it is not a
  /// pseudo-class), `_tryParseRuleset(true)` restores, `_parseDeclaration`
  /// parses the value and `_parseDeclarations` reports
  /// `css-semicolonexpected` at the selector/at-keyword. Speculatively
  /// running the real selector parser (and discarding any markers it emits)
  /// reproduces that decision exactly.
  bool _looksLikeNestedRule() {
    final List<Object?> mark = _markState();
    final List<CssParseError> savedErrors = List<CssParseError>.of(_errors);
    final List<CssParseError> savedRootErrors =
        List<CssParseError>.of(_rootErrors);
    final List<int> savedErrorTokens = _errorTokens.toList();
    final bool savedInStyleRuleBody = _inStyleRuleBody;
    final int savedDeclarationDepth = _declarationDepth;
    try {
      final CssSelectorList? selectors = _parseSelectorList(nested: true);
      return selectors != null && _current.type == CssTokenType.curlyL;
    } finally {
      _restoreState(mark);
      _errors
        ..clear()
        ..addAll(savedErrors);
      _rootErrors
        ..clear()
        ..addAll(savedRootErrors);
      _errorTokens
        ..clear()
        ..addAll(savedErrorTokens);
      _inStyleRuleBody = savedInStyleRuleBody;
      _declarationDepth = savedDeclarationDepth;
    }
  }

  // -------------------------------------------------------------------------
  // At rules (shared tolerant handling).
  // -------------------------------------------------------------------------

  /// At-keyword names that reach the shared tolerant at-rule parser but have
  /// an upstream-dedicated parse (or a SCSS/LESS keyword whose markers are
  /// modelled elsewhere): they must not take the `_parseUnknownAtRule` path.
  static const Set<String> _knownGenericAtRules = <String>{
    'if', 'for', 'each', 'while', 'else', 'mixin', 'function', 'include',
    'use', 'forward', 'extend', 'content', 'return', 'warn', 'debug',
    'error', 'at-root', 'media', 'supports', 'keyframes',
    '-webkit-keyframes', '-moz-keyframes', '-o-keyframes',
    '-ms-keyframes', 'font-face', 'page', 'layer', 'container', 'property',
    'viewport', '-ms-viewport', '-o-viewport', 'document', '-moz-document',
    'namespace', 'charset', 'import', 'import-once', 'plugin',
  };

  bool _isUnknownAtRuleName(String lower) =>
      !_knownGenericAtRules.contains(lower);

  CssAtRule _parseGenericAtRule() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final String lower = name.toLowerCase();
    if (_isUnknownAtRuleName(lower)) {
      // Upstream `_parseUnknownAtRule` for unknown at-keywords (`@foo`,
      // `@m`, ...): delimiter depth tracking with `css-rparentexpected` /
      // `css-rcurlyexpected` / `css-rbracketexpected` markers. `null` means
      // the scan saw no error (balanced block / statement) and the tolerant
      // AST path below is used unchanged.
      final CssAtRule? unknown = _scanUnknownAtRule(at, name, lower);
      if (unknown != null) return unknown;
    }
    return _parseGenericAtRuleTolerant(at, name, lower);
  }

  /// Upstream `_parseUnknownAtRule`. Returns a finished `CssAtRule` when the
  /// scan emitted delimiter markers; when it is clean it restores the scanner
  /// state and returns null so the caller keeps the tolerant block parser
  /// (which attaches a `CssDeclarations` body for completion inside
  /// `@foo { ... }`; upstream's generic `UnknownAtRule` has no body child).
  CssAtRule? _scanUnknownAtRule(CssToken at, String name, String lower) {
    final List<Object?> mark = _snapshotAll();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: lower,
      kind: CssAtRuleKind.unknown,
    );
    int curlyLCount = 0;
    int curlyDepth = 0;
    int parensDepth = 0;
    int bracketsDepth = 0;
    bool error = false;
    while (true) {
      final CssToken token = _current;
      switch (token.type) {
        case CssTokenType.semicolon:
          if (curlyDepth == 0 && parensDepth == 0 && bracketsDepth == 0) {
            // `break done`: the `;` is left for the caller.
          } else {
            _advance();
            continue;
          }
          break;
        case CssTokenType.eof:
          if (curlyDepth > 0) {
            _emitError(CssErrorCode.rightCurlyExpected, token);
            error = true;
          } else if (bracketsDepth > 0) {
            _emitError(CssErrorCode.rightSquareBracketExpected, token);
            error = true;
          } else if (parensDepth > 0) {
            _emitError(CssErrorCode.rightParenthesisExpected, token);
            error = true;
          }
          break;
        case CssTokenType.curlyL:
          curlyLCount++;
          curlyDepth++;
          _advance();
          continue;
        case CssTokenType.curlyR:
          curlyDepth--;
          if (curlyLCount > 0 && curlyDepth == 0) {
            _advance(); // upstream consumes this `}` before checking depths
            if (bracketsDepth > 0) {
              _emitError(
                CssErrorCode.rightSquareBracketExpected,
                _current,
              );
              error = true;
            } else if (parensDepth > 0) {
              _emitError(
                CssErrorCode.rightParenthesisExpected,
                _current,
              );
              error = true;
            }
            break;
          }
          if (curlyDepth < 0) {
            if (parensDepth == 0 && bracketsDepth == 0) {
              // The property value has been terminated without a semicolon;
              // this is the last declaration in the ruleset: `break done`
              // without consuming the `}`.
            } else {
              _emitError(CssErrorCode.leftCurlyExpected, token);
              error = true;
            }
            break;
          }
          _advance();
          continue;
        case CssTokenType.parenL:
          parensDepth++;
          _advance();
          continue;
        case CssTokenType.parenR:
          parensDepth--;
          if (parensDepth < 0) {
            _emitError(CssErrorCode.leftParentExpected, token);
            error = true;
            break;
          }
          _advance();
          continue;
        case CssTokenType.bracketL:
          bracketsDepth++;
          _advance();
          continue;
        case CssTokenType.bracketR:
          bracketsDepth--;
          if (bracketsDepth < 0) {
            _emitError(CssErrorCode.leftSquareBracketExpected, token);
            error = true;
            break;
          }
          _advance();
          continue;
        default:
          _advance();
          continue;
      }
      break;
    }
    if (!error) {
      _restoreAll(mark);
      return null;
    }
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  CssAtRule _parseGenericAtRuleTolerant(
    CssToken at,
    String name,
    String lower,
  ) {
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: lower,
      kind: _classifyAtRule(lower),
    );
    if (atRule.kind == CssAtRuleKind.keyframes) {
      // Upstream `Keyframe` keeps the at-keyword as a child node after the
      // identifier (`@keyframes` token range); the port only stores the
      // identifier for symbols, so add the keyword leaf for selection ranges.
      atRule.addChild(CssNode(CssNodeType.preludeTerm, at.start, at.end));
    }
    // Upstream `Media` / `Container` / `Supports` parse their prelude into
    // `MediaFeature` / `Declaration` children; those value nodes contribute
    // document colors (`@media (color: #fff)`, `@supports (color: red)`).
    // The port's tolerant at-rule keeps the prelude unstructured (selection
    // ranges and completion stay as captured), so capture the prelude value
    // trees on the side for document-color discovery only.
    if (atRule.kind == CssAtRuleKind.media ||
        atRule.kind == CssAtRuleKind.container) {
      _captureMediaPrelude(atRule);
    } else if (atRule.kind == CssAtRuleKind.supports) {
      _captureSupportsPrelude(atRule);
    }
    final int preludeStartIndex = _index;
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      if (_isInterpolationStart()) {
        // Skip the whole `#{...}` / `@{...}` interpolation: its inner `{`
        // must not end the at-rule prelude scan (`@media #{$q} { ... }`).
        _advance(); // interpolation prefix (`#` / `@` / `$`)
        if (!_atEnd) _advance(); // `{`
        int interpolationDepth = 1;
        while (!_atEnd && interpolationDepth > 0) {
          final CssToken t = _current;
          if (t.type == CssTokenType.curlyL) {
            interpolationDepth++;
          } else if (t.type == CssTokenType.curlyR) {
            interpolationDepth--;
          }
          _advance();
        }
        continue;
      }
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if (t.type == CssTokenType.curlyL ||
            t.type == CssTokenType.semicolon ||
            t.type == CssTokenType.curlyR) {
          break;
        }
      }
      _advance();
    }
    if (atRule.kind == CssAtRuleKind.keyframes) {
      return _finishScssLessKeyframesAtRule(
        atRule,
        at,
        preludeStartIndex,
        _index,
      );
    }
    if (atRule.lowerName == 'at-root') {
      // Upstream parses `@at-root` as a RuleSet whose selector starts with an
      // `@at-root [(with|without: ...)]` SelectorPlaceholder followed by any
      // trailing selector. Keep the port's `CssAtRule` node (hover/symbols/
      // navigation read it as an at-rule) but attach selection-visible
      // nodes with the upstream ranges under non-selector node types so the
      // hover node path keeps reaching the at-rule.
      _addAtRootSelectionNodes(atRule, preludeStartIndex, _index);
    }
    if (atRule.kind == CssAtRuleKind.media) {
      final List<CssToken> preludeTokens =
          _tokens.sublist(preludeStartIndex, _index);
      if (preludeTokens.length == 1 &&
          preludeTokens.first.type == CssTokenType.atKeyword) {
        // LESS `@media @min768`: upstream `MediaQuery` wraps the
        // `VariableName` with the same range; selection sees one step before
        // the at-rule. The tolerant port keeps no prelude node otherwise.
        atRule.addChild(
          CssNode(
            CssNodeType.preludeTerm,
            preludeTokens.first.start,
            preludeTokens.first.end,
          ),
        );
      } else if (preludeTokens.isNotEmpty) {
        // Wave150: upstream SCSS/LESS `@media` builds the same
        // `Medialist > MediaQuery > (Identifier, MediaCondition >
        // MediaFeature)` prelude tree as the CSS parser. Selection ranges see
        // those node ranges; document colors keep using the side-captured
        // values (the selection nodes deliberately contain no value/function
        // nodes so the two walks do not double-report).
        _addMediaPreludeSelectionNodes(atRule, preludeTokens);
      }
    }
    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations block = _parseDeclarations(
        keyframesBody: atRule.kind == CssAtRuleKind.keyframes,
      );
      atRule.hasBlock = true;
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
    } else if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  /// Upstream SCSS/LESS `_parseKeyframe()` after the at-keyword:
  ///
  /// ```
  /// if (!node.setIdentifier(this._parseKeyframeIdent())) {
  ///     return this.finish(node, IdentifierExpected, [CurlyR]);
  /// }
  /// return this._parseBody(node, this._parseKeyframeSelector.bind(this));
  /// ```
  ///
  /// `_parseKeyframeIdent()` is SCSS `_parseIdent([Keyframe])` (Ident /
  /// `#{...}` interpolation / `-`+interpolation, continued contiguously) or
  /// LESS `_parseIdent || _parseVariable` (Ident, `@name`, `$name`). When it
  /// fails, `finish(IdentifierExpected, [CurlyR])` reports
  /// `css-identifierexpected` at the first token after the at-keyword and
  /// resyncs token-by-token to the first `}` (no brace nesting) and CONSUMES
  /// it. So `@keyframes; .b { ... }` spans `.b`'s closing brace and leaves the
  /// following stylesheet statements to parse normally, while a document with
  /// no `}` ends the node at the at-keyword (upstream `finish` uses
  /// `prevToken`, which resync does not advance at EOF).
  ///
  /// A parsed identifier must be followed by `{` (`_parseBody`); otherwise
  /// `css-lcurlyexpected` is reported at the token after the identifier and
  /// `[CurlyR, SemiColon]` is resynced (both stop tokens consumed).
  CssAtRule _finishScssLessKeyframesAtRule(
    CssAtRule atRule,
    CssToken at,
    int preludeStartIndex,
    int preludeEndIndex,
  ) {
    final ({int end, int nextIndex})? identifier =
        _scssLessKeyframesIdentifier(preludeStartIndex, preludeEndIndex);
    if (identifier == null) {
      // Rewind to the first token after the at-keyword: upstream calls
      // `_parseKeyframeIdent()` there (not at the token after the prelude).
      _index = preludeStartIndex;
      _lastEnd = at.end;
      _prevToken = at;
      // SCSS `$name` is ONE `VariableName` token upstream (`$name`), while
      // this scanner splits it into `$` + ident; a missing-identifier marker
      // therefore spans the whole `$name` like upstream.
      int? errorEnd;
      if (_isScss &&
          _current.type == CssTokenType.dollar &&
          _peek(1).type == CssTokenType.ident &&
          _peek(1).start == _current.end) {
        errorEnd = _peek(1).end;
      }
      _emitError(
        CssErrorCode.identifierExpected,
        _current,
        end: errorEnd,
      );
      while (!_atEnd && _current.type != CssTokenType.curlyR) {
        // Upstream `resync([CurlyR])` scans without updating `prevToken` or
        // `prevToken`'s end (`_lastEnd`).
        _index++;
      }
      if (!_atEnd) {
        final CssToken stop = _advance(); // consumes the first `}`
        atRule.end = stop.end;
      } else {
        atRule.end = at.end;
      }
      return atRule;
    }
    atRule.keyframeIdentifier = CssNode(
      CssNodeType.preludeTerm,
      _tokens[preludeStartIndex].start,
      identifier.end,
    );
    _index = identifier.nextIndex;
    _lastEnd = identifier.end;
    _prevToken = _tokens[_index - 1];
    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations block = _parseDeclarations(keyframesBody: true);
      atRule.hasBlock = true;
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
      return atRule;
    }
    _emitError(CssErrorCode.leftCurlyExpected, _current);
    while (!_atEnd &&
        _current.type != CssTokenType.curlyR &&
        _current.type != CssTokenType.semicolon) {
      _advance();
    }
    if (!_atEnd) {
      final CssToken stop = _advance();
      atRule.end = stop.end;
    } else {
      atRule.end = identifier.end;
    }
    return atRule;
  }

  /// Upstream keyframes identifier range (`_parseKeyframeIdent`) over the
  /// prelude tokens, or `null` when no identifier parses.
  ///
  /// * SCSS `_parseIdent`: `Ident`, `#{...}` interpolation or `-`/`--`
  ///   immediately followed by an interpolation; then contiguous (no
  ///   whitespace) `Ident`, interpolation or `[\w-]` tokens. This is what
  ///   makes `@keyframes #{$name}`, `spin-#{$name}`, `#{$a}-#{$b}` and
  ///   `fade#{$name}` one identifier whose whole span is the symbol selection
  ///   range (upstream symbol name `@keyframes <identifier text>`).
  /// * LESS `_parseIdent || _parseVariable`: one `Ident`, an `@name`
  ///   (`AtKeyword`) or a contiguous `@`/`$` + `Ident`/`AtKeyword`
  ///   (`_parseVariable`).
  ///
  /// Returns the identifier's end offset and the token index after it.
  ({int end, int nextIndex})? _scssLessKeyframesIdentifier(
    int startIndex,
    int endIndex,
  ) {
    if (startIndex >= endIndex) return null;
    final CssToken first = _tokens[startIndex];
    if (_isLess) {
      if (first.type == CssTokenType.ident ||
          first.type == CssTokenType.atKeyword) {
        return (end: first.end, nextIndex: startIndex + 1);
      }
      if ((first.type == CssTokenType.dollar ||
              (first.type == CssTokenType.delimiter &&
                  (first.text == '@' || first.text == r'$'))) &&
          startIndex + 1 < endIndex &&
          _tokens[startIndex + 1].start == first.end &&
          (_tokens[startIndex + 1].type == CssTokenType.ident ||
              _tokens[startIndex + 1].type == CssTokenType.atKeyword)) {
        final CssToken name = _tokens[startIndex + 1];
        return (end: name.end, nextIndex: startIndex + 2);
      }
      return null;
    }
    int i = startIndex;
    int? end;
    if (first.type == CssTokenType.ident) {
      end = first.end;
      i = startIndex + 1;
    } else if (_isInterpolationStartAt(startIndex)) {
      i = _interpolationEndIndex(startIndex);
      end = _tokens[i - 1].end;
    } else if (first.type == CssTokenType.delimiter && first.text == '-') {
      // Upstream `_parseIdent`'s `indentInterpolation` helper: `-` / `--`
      // followed without whitespace by an interpolation.
      int j = startIndex + 1;
      if (j < endIndex &&
          _tokens[j].start == first.end &&
          _tokens[j].type == CssTokenType.delimiter &&
          _tokens[j].text == '-') {
        j++;
      }
      if (j >= endIndex ||
          _tokens[j].start != _tokens[j - 1].end ||
          !_isInterpolationStartAt(j)) {
        return null;
      }
      i = _interpolationEndIndex(j);
      end = _tokens[i - 1].end;
    } else {
      return null;
    }
    while (i < endIndex && _tokens[i].start == end) {
      if (_isInterpolationStartAt(i)) {
        i = _interpolationEndIndex(i);
        end = _tokens[i - 1].end;
        continue;
      }
      final CssToken t = _tokens[i];
      if (t.type == CssTokenType.ident ||
          (t.text.isNotEmpty && RegExp(r'^[\w-]').hasMatch(t.text))) {
        end = t.end;
        i++;
        continue;
      }
      break;
    }
    return (end: end!, nextIndex: i);
  }

  /// Upstream SCSS parses `@at-root` through `_parseRuleset`: the selector
  /// starts with `_parseSelectorPlaceholder`, which is
  ///
  /// ```
  /// '@at-root' ['(' ('with'|'without') ':' <ident> ')']
  /// ```
  ///
  /// followed by ordinary trailing simple selectors. A multi-condition
  /// header therefore never becomes one combined query: `_parseIdent` reads
  /// only the first query value and `accept(ParenthesisR)` fails on the
  /// comma / second `(`. The resulting error cascade drives what the
  /// symbols, colors and selection ranges see:
  ///
  ///   * `@at-root (without: media, supports) { ... }`:
  ///     `css-rparentexpected` at the `,`, resync `[CurlyR]` consumes the
  ///     first `}` (so the placeholder — and the Class symbol name/selection
  ///     — swallows `{ .a { color: red; }`), then `_parseBody` sees the last
  ///     `}` instead of `{`: `css-lcurlyexpected` there and resync
  ///     `[CurlyR, SemiColon]` consumes it. One Class symbol, no body / no
  ///     colors / no child rule symbols.
  ///   * `@at-root (with: rule) and (without: media) { ... }`:
  ///     the query parses cleanly, `and` is a trailing ElementName selector,
  ///     the second `(` ends the selector list and `_parseBody` reports
  ///     `css-lcurlyexpected` at it, resyncing `[CurlyR, SemiColon]` to
  ///     consume the `.a` body's `;` (the rule set ends there). The two
  ///     trailing `}` tokens are left to the Stylesheet
  ///     (`css-ruleorselectorexpected` at the first, the second consumed
  ///     silently in recovery).
  ///
  /// Runs for every SCSS `@at-root` (top level, rule body or at-rule body).
  /// The port keeps the enclosing `CssAtRule` for hover/symbols/navigation and
  /// attaches the upstream selection-visible nodes via
  /// [_attachAtRootSelectorNodes].
  CssAtRule _parseScssAtRoot() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: _classifyAtRule(name.toLowerCase()),
    );
    // Upstream collects the RuleSet's own marker before its selector
    // children's markers; remember where this node's errors begin so the
    // body error can be inserted ahead of the placeholder's markers.
    final int atRootErrorBase = _errors.length;
    int placeholderEnd = at.end;
    CssIdentifier? queryIdentifier;
    if (_current.type == CssTokenType.parenL) {
      _advance(); // `(`
      placeholderEnd = _lastEnd;
      final String? keyword = _current.type == CssTokenType.ident
          ? _current.text.toLowerCase()
          : null;
      if (keyword == 'with' || keyword == 'without') {
        _advance();
        placeholderEnd = _lastEnd;
        if (_current.type != CssTokenType.colon) {
          // Upstream `finish(node, ColonExpected)` (no resync): the
          // placeholder ends after the keyword.
          _emitError(CssErrorCode.colonExpected, _current);
          placeholderEnd = _lastEnd;
        } else {
          _advance(); // `:`
          placeholderEnd = _lastEnd;
          final CssIdentifier? identifier = _parseScssAtRootQueryIdent();
          if (identifier == null) {
            _emitError(CssErrorCode.identifierExpected, _current);
            placeholderEnd = _lastEnd;
          } else {
            queryIdentifier = identifier;
            placeholderEnd = identifier.end;
            if (_current.type == CssTokenType.parenR) {
              placeholderEnd = _advance().end;
            } else {
              // Upstream `finish(node, RightParenthesisExpected, [CurlyR])`:
              // report at the offending token and consume through the first
              // `}` (or EOF). The placeholder end follows `prevToken`.
              _emitError(CssErrorCode.rightParenthesisExpected, _current);
              while (!_atEnd) {
                final CssToken token = _advance();
                if (token.type == CssTokenType.curlyR) break;
              }
              placeholderEnd =
                  _prevToken != null && _prevToken!.end > placeholderEnd
                  ? _prevToken!.end
                  : placeholderEnd;
            }
          }
        }
      } else {
        // Upstream `finish(node, IdentifierExpected)` (no resync): the
        // `(` stays in the placeholder; the selector loop then continues at
        // the current token.
        _emitError(CssErrorCode.identifierExpected, _current);
        placeholderEnd = _lastEnd;
      }
    }
    final CssNode placeholder = CssNode(
      CssNodeType.preludeTerm,
      atRule.start,
      placeholderEnd,
    );
    if (queryIdentifier != null) placeholder.addChild(queryIdentifier);

    // Trailing selectors after the placeholder: upstream continues the same
    // `_parseSelector` loop; the port's regular selector list parser models
    // the trailing simple selectors / comma-separated selectors. It runs
    // non-speculatively so its error markers and recovery match upstream.
    List<CssSelector> parsedSelectors = <CssSelector>[];
    if (_isSelectorStartHere()) {
      final CssSelectorList? trailing = _parseSelectorList(nested: false);
      if (trailing != null) parsedSelectors = trailing.selectors;
      if (_selectorListErrored) {
        // Upstream `_parseRuleset`: `finish(node, SelectorExpected)` returns
        // immediately after the failed selector; `prevToken` is the
        // consumed comma.
        atRule.end = _lastEnd > atRule.start ? _lastEnd : atRule.end;
        _attachAtRootSelectorNodes(
          atRule,
          placeholder,
          parsedSelectors,
          placeholderEnd,
        );
        return atRule;
      }
    }
    _attachAtRootSelectorNodes(
      atRule,
      placeholder,
      parsedSelectors,
      placeholderEnd,
    );

    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations block = _parseDeclarations();
      atRule.hasBlock = true;
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
      return atRule;
    }
    // Upstream `_parseBody` -> `finish(node, LeftCurlyExpected,
    // [CurlyR, SemiColon])`: report at the current token, then consume the
    // first `}` or `;` (resync tokens are consumed, stop tokens would not
    // be; upstream passes both as resync tokens). At EOF nothing is consumed
    // and the node ends at `prevToken`. The RuleSet marker is collected
    // before its selector children's markers (e.g. the placeholder's
    // `css-rparentexpected`), hence the insertion at [atRootErrorBase].
    _emitErrorAt(CssErrorCode.leftCurlyExpected, _current, atRootErrorBase);
    while (!_atEnd &&
        _current.type != CssTokenType.curlyR &&
        _current.type != CssTokenType.semicolon) {
      _advance();
    }
    if (!_atEnd) _advance();
    atRule.end = _lastEnd > atRule.start ? _lastEnd : atRule.end;
    return atRule;
  }

  /// The query identifier of `@at-root (with|without: <ident>)`: the
  /// upstream SCSS `_parseIdent` run (contiguous `Ident` / `#{...}`
  /// interpolation pieces). Whitespace before the first piece is allowed; a
  /// following whitespace token ends the identifier.
  CssIdentifier? _parseScssAtRootQueryIdent() {
    if (_current.type != CssTokenType.ident &&
        !_isInterpolationStart() &&
        !(_current.type == CssTokenType.delimiter &&
            _current.text == '-' &&
            _isInterpolationStartAt(_index + 1))) {
      return null;
    }
    final int start = _current.start;
    final List<CssNode> interpolations = <CssNode>[];
    bool hasContent = false;
    while (!_atEnd) {
      if (_isInterpolationStart()) {
        if (hasContent && _current.leadingWhitespace) break;
        interpolations.add(_parseScssInterpolation());
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.ident) {
        if (hasContent && _current.leadingWhitespace) break;
        _advance();
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.delimiter &&
          _current.text == '-' &&
          !_current.leadingWhitespace &&
          _isInterpolationStartAt(_index + 1)) {
        _advance();
        hasContent = true;
        continue;
      }
      break;
    }
    if (!hasContent) return null;
    final int end = _lastEnd;
    final CssIdentifier identifier = CssIdentifier(
      start,
      end,
      text.substring(start, end),
    );
    for (final CssNode interpolation in interpolations) {
      identifier.addChild(interpolation);
    }
    return identifier;
  }

  /// Attaches the selection-visible nodes for an SCSS `@at-root` rule:
  /// `nodelist > compoundSelector` per upstream `Selector` (placeholder +
  /// trailing simple selectors, comma-separated selectors as siblings), or a
  /// single `compoundSelector` wrapper when only the placeholder parsed.
  /// Hover/completion/symbol collectors keep reading the enclosing `CssAtRule`.
  void _attachAtRootSelectorNodes(
    CssAtRule atRule,
    CssNode placeholder,
    List<CssSelector> parsedSelectors,
    int placeholderEnd,
  ) {
    if (parsedSelectors.isNotEmpty) {
      final CssNode selectorList = CssNode(
        CssNodeType.nodelist,
        atRule.start,
        parsedSelectors.last.end,
      );
      for (int i = 0; i < parsedSelectors.length; i++) {
        final CssSelector parsedSelector = parsedSelectors[i];
        final int end = i == 0 && placeholderEnd > parsedSelector.end
            ? placeholderEnd
            : parsedSelector.end;
        final CssNode selector = CssNode(
          CssNodeType.compoundSelector,
          i == 0 ? atRule.start : parsedSelector.start,
          end,
        );
        if (i == 0) selector.addChild(placeholder);
        for (final CssNode child in parsedSelector.children) {
          selector.addChild(child);
        }
        selectorList.addChild(selector);
      }
      atRule.addChild(selectorList);
      return;
    }
    final CssNode wrapper = CssNode(
      CssNodeType.compoundSelector,
      atRule.start,
      placeholderEnd,
    );
    wrapper.addChild(placeholder);
    atRule.addChild(wrapper);
  }

  /// Adds upstream-shaped selection nodes for SCSS `@at-root`:
  /// `RuleSet > Selector > SimpleSelector(placeholder) + trailing
  /// SimpleSelector`. The port keeps the enclosing `CssAtRule`; the attached
  /// leaf nodes use `preludeTerm` / `compoundSelector` / `classSelector` /
  /// `tagSelector` types, which hover, completion and symbol collectors do
  /// not treat as selectors.
  void _addAtRootSelectionNodes(
    CssAtRule atRule,
    int startIndex,
    int endIndex,
  ) {
    final List<CssToken> tokens = _tokens.sublist(startIndex, endIndex);
    final int keywordEnd = atRule.start + 1 + atRule.name.length;
    int placeholderEnd = keywordEnd;
    CssNode? queryIdentifier;
    int next = 0;
    if (tokens.isNotEmpty && tokens.first.type == CssTokenType.parenL) {
      int depth = 0;
      int close = -1;
      for (int i = 0; i < tokens.length; i++) {
        if (tokens[i].type == CssTokenType.parenL) depth++;
        if (tokens[i].type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            close = i;
            break;
          }
        }
      }
      if (close >= 0) {
        placeholderEnd = tokens[close].end;
        next = close + 1;
        for (int i = 0; i < close; i++) {
          if (tokens[i].type == CssTokenType.colon &&
              i + 1 < close &&
              tokens[i + 1].type == CssTokenType.ident) {
            // Upstream's query value is a plain `Identifier` child of the
            // SelectorPlaceholder (not an ElementNameSelector), so selector
            // completion's existing-node lookup does not pick it up.
            queryIdentifier = CssNode(
              CssNodeType.identifier,
              tokens[i + 1].start,
              tokens[i + 1].end,
            );
            break;
          }
        }
      }
    }
    final List<CssToken> trailing =
        next < tokens.length ? tokens.sublist(next) : <CssToken>[];
    final CssNode placeholder = CssNode(
      CssNodeType.preludeTerm,
      atRule.start,
      placeholderEnd,
    );
    if (queryIdentifier != null) placeholder.addChild(queryIdentifier);
    // Wave153: the trailing selector is a real SCSS selector list
    // (`@at-root .a-#{$x}:hover > .b, .c`). Reuse the parser's selector
    // grammar (speculatively, rolling back marker/state changes) so the
    // synthetic nodes carry the same children as upstream
    // (`ClassSelector > Identifier > Interpolation`, pseudo, attribute,
    // combinator, comma-separated selectors). All synthetic wrappers keep
    // non-selector node types so hover keeps reaching the at-rule.
    if (trailing.isNotEmpty) {
      final List<Object?> snapshot = _snapshotAll();
      final int savedErrorCount = _errors.length;
      _index = startIndex + next;
      // Rewind the "last consumed token" cursor too: the prelude scan already
      // advanced `_lastEnd` past the trailing selector, and the selector
      // parsers use `_lastEnd` as the end of the node they just finished.
      if (_index > 0) {
        _prevToken = _tokens[_index - 1];
        _lastEnd = _prevToken!.end;
      } else {
        _prevToken = null;
        _lastEnd = 0;
      }
      final CssSelectorList? parsed = _parseSelectorList(nested: false);
      final List<CssSelector> parsedSelectors = parsed == null
          ? <CssSelector>[]
          : parsed.children.whereType<CssSelector>().toList();
      final bool clean = parsedSelectors.isNotEmpty &&
          _index == endIndex &&
          _errors.length == savedErrorCount;
      _restoreAll(snapshot);
      if (clean) {
        // Upstream `Ruleset > Nodelist` (the selector list) whose first
        // selector starts with the `@at-root` placeholder and the remaining
        // selectors are plain trailing selectors.
        final CssNode selectorList = CssNode(
          CssNodeType.nodelist,
          atRule.start,
          parsedSelectors.last.end,
        );
        for (int i = 0; i < parsedSelectors.length; i++) {
          final CssSelector parsedSelector = parsedSelectors[i];
          final CssNode selector = CssNode(
            CssNodeType.compoundSelector,
            i == 0 ? atRule.start : parsedSelector.start,
            parsedSelector.end,
          );
          if (i == 0) selector.addChild(placeholder);
          for (final CssNode child in parsedSelector.children) {
            selector.addChild(child);
          }
          selectorList.addChild(selector);
        }
        atRule.addChild(selectorList);
        return;
      }
    }
    final int wrapperEnd =
        trailing.isNotEmpty ? trailing.last.end : placeholderEnd;
    final CssNode wrapper = CssNode(
      CssNodeType.compoundSelector,
      atRule.start,
      wrapperEnd,
    );
    wrapper.addChild(placeholder);
    int k = 0;
    while (k < trailing.length) {
      final CssToken token = trailing[k];
      if (token.type == CssTokenType.dot &&
          k + 1 < trailing.length &&
          trailing[k + 1].type == CssTokenType.ident &&
          trailing[k + 1].start == token.end) {
        final CssNode cls = CssNode(
          CssNodeType.classSelector,
          token.start,
          trailing[k + 1].end,
        );
        cls.addChild(
          CssNode(
            CssNodeType.tagSelector,
            trailing[k + 1].start,
            trailing[k + 1].end,
          ),
        );
        wrapper.addChild(cls);
        k += 2;
        continue;
      }
      if (token.type == CssTokenType.hash) {
        wrapper.addChild(
          CssNode(CssNodeType.idSelector, token.start, token.end),
        );
      } else if (token.type == CssTokenType.ident ||
          token.type == CssTokenType.ampersand ||
          token.type == CssTokenType.percent ||
          token.type == CssTokenType.pipe ||
          token.type == CssTokenType.star) {
        wrapper.addChild(
          CssNode(CssNodeType.tagSelector, token.start, token.end),
        );
      }
      k++;
    }
    atRule.addChild(wrapper);
  }

  /// The token index of the first token after the current at-rule's prelude:
  /// the `{` / `;` / `}` at paren/bracket depth 0, or EOF. Does not move the
  /// parser.
  int _atRulePreludeEndIndex() {
    int i = _index;
    int paren = 0;
    int bracket = 0;
    while (i < _tokens.length) {
      final CssToken t = _tokens[i];
      if (t.type == CssTokenType.eof) return i;
      if (_isInterpolationStartAt(i)) {
        // `#{...}` / `@{...}` in the prelude: the interpolation's braces are
        // not the rule body opener (`@media #{$q} { ... }`).
        i = _interpolationEndIndex(i);
        continue;
      }
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if (t.type == CssTokenType.curlyL ||
            t.type == CssTokenType.semicolon ||
            t.type == CssTokenType.curlyR) {
          return i;
        }
      }
      i++;
    }
    return _tokens.length - 1;
  }

  /// The token index just after the interpolation starting at [i] (the
  /// prefix token; `i + 1` is the adjacent `{`), or the EOF index when the
  /// interpolation is unclosed.
  int _interpolationEndIndex(int i) {
    int depth = 0;
    int k = i + 1;
    while (k < _tokens.length) {
      final CssToken t = _tokens[k];
      if (t.type == CssTokenType.curlyL) {
        depth++;
      } else if (t.type == CssTokenType.curlyR) {
        depth--;
        if (depth == 0) return k + 1;
      } else if (t.type == CssTokenType.eof) {
        return k;
      }
      k++;
    }
    return k;
  }

  /// Captures an SCSS/LESS `@media` / `@container` prelude as the value
  /// expressions upstream builds inside its `MediaFeature` nodes. Each
  /// captured value is wrapped in a synthetic `mediaFeature` node so
  /// document-color discovery applies upstream's media-feature rules: direct
  /// feature value identifiers are `Identifier` children of `MediaFeature`
  /// (not colors), while `HexColorValue`, color `Function`s, nested
  /// parenthesized values (`(color: (red))`) and function arguments
  /// (`rgb(red, 0, 0)`) are.
  ///
  /// The port's tolerant at-rule keeps the prelude unstructured (selection
  /// ranges and completion stay as captured), so this scans the prelude
  /// tokens:
  ///   * at `ident :` (a feature declaration) the value after the colon is
  ///     parsed with `_parseValue` up to the feature's closing paren;
  ///   * for a parenthesized group without a top-level colon that contains a
  ///     range operator (`(color = #fff)`, `(width > 100px)`) the whole group
  ///     content is parsed as the feature value;
  ///   * nested parenthesized conditions are scanned recursively (the scan
  ///     simply continues inside them).
  ///
  /// Every speculative parse rolls back its token cursor, parser flags and
  /// parse-error markers, so diagnostics and the tolerant parser's recovery
  /// Builds the upstream `@media` prelude selection tree for SCSS/LESS from
  /// the prelude tokens: `MediaQueryList > MediaQuery > (Identifier,
  /// MediaCondition > MediaFeature > Identifier + value)`. Feature values are
  /// plain `other` terms (not `value`/`function` nodes), so document colors
  /// keep reporting exclusively through the side-captured prelude values.
  void _addMediaPreludeSelectionNodes(
    CssAtRule atRule,
    List<CssToken> tokens,
  ) {
    final CssNode list = CssNode(
      CssNodeType.mediaQueryList,
      tokens.first.start,
      tokens.last.end,
    );
    final List<List<CssToken>> queries = <List<CssToken>>[];
    List<CssToken> current = <CssToken>[];
    int depth = 0;
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.parenL) depth++;
      if (token.type == CssTokenType.parenR && depth > 0) depth--;
      if (depth == 0 && token.type == CssTokenType.comma) {
        if (current.isNotEmpty) queries.add(current);
        current = <CssToken>[];
        continue;
      }
      current.add(token);
    }
    if (current.isNotEmpty) queries.add(current);
    for (final List<CssToken> queryTokens in queries) {
      list.addChild(_mediaQueryNode(queryTokens));
    }
    atRule.addChild(list);
  }

  CssNode _mediaQueryNode(List<CssToken> tokens) {
    final CssNode query = CssNode(
      CssNodeType.mediaQuery,
      tokens.first.start,
      tokens.last.end,
    );
    int i = 0;
    if (tokens[i].type == CssTokenType.ident) {
      final String lower = tokens[i].text.toLowerCase();
      if (lower == 'not' || lower == 'only') {
        if (lower == 'not' &&
            i + 1 < tokens.length &&
            tokens[i + 1].type == CssTokenType.parenL) {
          final _MediaTokenGroup group = _mediaParenGroup(tokens, i + 1);
          query.addChild(
            _mediaConditionNode(
              tokens.sublist(i + 1, group.endIndex + 1),
              startOverride: tokens[i].start,
            ),
          );
          return query;
        }
        i++;
      }
    }
    if (i < tokens.length &&
        tokens[i].type == CssTokenType.ident &&
        !const <String>{'and', 'or'}.contains(tokens[i].text.toLowerCase())) {
      query.addChild(
        CssIdentifier(tokens[i].start, tokens[i].end, tokens[i].text),
      );
      i++;
    }
    while (i < tokens.length) {
      if (tokens[i].type == CssTokenType.parenL) {
        final _MediaTokenGroup group = _mediaParenGroup(tokens, i);
        query.addChild(
          _mediaConditionNode(tokens.sublist(i, group.endIndex + 1)),
        );
        i = group.endIndex + 1;
      } else {
        i++;
      }
    }
    return query;
  }

  CssNode _mediaConditionNode(
    List<CssToken> tokens, {
    int? startOverride,
  }) {
    // `tokens` starts at `(` and ends at the matching `)` (when present).
    final int start = startOverride ?? tokens.first.start;
    final int end = tokens.last.end;
    final CssNode condition = CssNode(
      CssNodeType.mediaCondition,
      start,
      end,
    );
    final bool hasClose =
        tokens.length >= 2 && tokens.last.type == CssTokenType.parenR;
    final List<CssToken> inner =
        tokens.sublist(1, hasClose ? tokens.length - 1 : tokens.length);
    int i = 0;
    while (i < inner.length) {
      if (inner[i].type == CssTokenType.ident &&
          inner[i].text.toLowerCase() == 'not' &&
          i + 1 < inner.length &&
          inner[i + 1].type == CssTokenType.parenL) {
        final _MediaTokenGroup group = _mediaParenGroup(inner, i + 1);
        condition.addChild(
          _mediaConditionNode(
            inner.sublist(i + 1, group.endIndex + 1),
            startOverride: inner[i].start,
          ),
        );
        i = group.endIndex + 1;
        continue;
      }
      if (inner[i].type == CssTokenType.parenL) {
        final _MediaTokenGroup group = _mediaParenGroup(inner, i);
        condition.addChild(
          _mediaConditionNode(inner.sublist(i, group.endIndex + 1)),
        );
        i = group.endIndex + 1;
        continue;
      }
      // Feature tokens up to the next parenthesized group / `and` / `or`.
      int j = i;
      while (j < inner.length && inner[j].type != CssTokenType.parenL) {
        if (j > i &&
            inner[j].type == CssTokenType.ident &&
            const <String>{'and', 'or'}.contains(inner[j].text.toLowerCase())) {
          break;
        }
        j++;
      }
      if (j > i) {
        condition.addChild(_mediaFeatureNode(inner.sublist(i, j)));
      }
      i = j;
      if (i < inner.length &&
          inner[i].type == CssTokenType.ident &&
          const <String>{'and', 'or'}.contains(inner[i].text.toLowerCase())) {
        i++;
      }
    }
    return condition;
  }

  CssNode _mediaFeatureNode(List<CssToken> tokens) {
    final CssNode feature = CssNode(
      CssNodeType.mediaFeature,
      tokens.first.start,
      tokens.last.end,
    );
    int sep = -1;
    int depth = 0;
    for (int i = 0; i < tokens.length; i++) {
      final CssToken token = tokens[i];
      if (token.type == CssTokenType.parenL) depth++;
      if (token.type == CssTokenType.parenR && depth > 0) depth--;
      if (depth == 0 && token.type == CssTokenType.colon) {
        sep = i;
        break;
      }
    }
    if (sep > 0) {
      final List<CssToken> name = tokens.sublist(0, sep);
      if (name.length == 1 && name.first.type == CssTokenType.ident) {
        feature.addChild(
          CssIdentifier(
            name.first.start,
            name.first.end,
            name.first.text,
          ),
        );
      } else {
        feature.addChild(
          CssTerm(
            start: name.first.start,
            end: name.last.end,
            value: text.substring(name.first.start, name.last.end),
            kind: CssTermKind.other,
          ),
        );
      }
      final List<CssToken> value = tokens.sublist(sep + 1);
      if (value.isNotEmpty) {
        feature.addChild(
          CssTerm(
            start: value.first.start,
            end: value.last.end,
            value: text.substring(value.first.start, value.last.end),
            kind: CssTermKind.other,
          ),
        );
      }
      return feature;
    }
    // Boolean feature (`(color)`) or range form: add an identifier leaf per
    // identifier token and a term for numeric/variable tokens.
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.ident) {
        feature.addChild(
          CssIdentifier(token.start, token.end, token.text),
        );
      } else if (token.type == CssTokenType.number ||
          token.type == CssTokenType.atKeyword) {
        feature.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.other,
          ),
        );
      }
    }
    return feature;
  }

  /// Index of the `)` matching the `(` at [openIndex], or `tokens.length - 1`
  /// when unbalanced.
  _MediaTokenGroup _mediaParenGroup(List<CssToken> tokens, int openIndex) {
    int depth = 0;
    for (int i = openIndex; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.parenL) depth++;
      if (tokens[i].type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) return _MediaTokenGroup(i);
      }
    }
    return _MediaTokenGroup(tokens.length - 1);
  }


  /// are unchanged.
  void _captureMediaPrelude(CssAtRule atRule) {
    final int startIndex = _index;
    final int endIndex = _atRulePreludeEndIndex();
    if (endIndex <= startIndex) return;
    final List<Object?> outer = _snapshotAll();
    int i = startIndex;
    while (i < endIndex) {
      final CssToken t = _tokens[i];
      if (t.type == CssTokenType.parenL) {
        final int close = _matchingTokenParen(i, endIndex);
        if (close < 0) {
          i++;
          continue;
        }
        bool hasTopLevelColon = false;
        bool hasTopLevelRange = false;
        int depth = 0;
        for (int k = i + 1; k < close; k++) {
          final CssToken inner = _tokens[k];
          if (inner.type == CssTokenType.parenL) depth++;
          if (inner.type == CssTokenType.parenR) {
            if (depth > 0) depth--;
            continue;
          }
          if (depth != 0) continue;
          if (inner.type == CssTokenType.colon) hasTopLevelColon = true;
          if (inner.type == CssTokenType.equals ||
              (inner.type == CssTokenType.combinator && inner.text == '>') ||
              (inner.type == CssTokenType.delimiter && inner.text == '<')) {
            hasTopLevelRange = true;
          }
        }
        if (!hasTopLevelColon && hasTopLevelRange) {
          final CssValueExpression? value = _probeValueAt(i + 1, close);
          if (value != null) {
            _addMediaPreludeValue(atRule, value);
            i = close;
            continue;
          }
        }
        i++;
        continue;
      }
      if (t.type == CssTokenType.ident &&
          i + 1 < endIndex &&
          _tokens[i + 1].type == CssTokenType.colon) {
        final int close = _closeParenAfterValue(i + 2, endIndex);
        final CssValueExpression? value = _probeValueAt(i + 2, close);
        if (value != null) {
          _addMediaPreludeValue(atRule, value);
          i = _afterProbe > i + 2 ? _afterProbe : i + 2;
          continue;
        }
        i += 2;
        continue;
      }
      i++;
    }
    _restoreAll(outer);
  }

  /// Index of the `)` matching the `(` token at [openIndex] (within the
  /// current token list), or -1 when unbalanced before [endIndex].
  int _matchingTokenParen(int openIndex, int endIndex) {
    int depth = 0;
    for (int k = openIndex; k < endIndex; k++) {
      final CssToken t = _tokens[k];
      if (t.type == CssTokenType.parenL) depth++;
      if (t.type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) return k;
      }
    }
    return -1;
  }

  /// The `)` index that closes the paren after a feature value starting at
  /// [valueIndex], or [endIndex] when the paren is missing.
  int _closeParenAfterValue(int valueIndex, int endIndex) {
    int depth = 0;
    int k = valueIndex;
    while (k < endIndex) {
      final CssToken t = _tokens[k];
      if (t.type == CssTokenType.parenL) depth++;
      if (t.type == CssTokenType.parenR) {
        if (depth == 0) return k;
        depth--;
      }
      if (depth == 0 &&
          (t.type == CssTokenType.curlyL ||
              t.type == CssTokenType.curlyR ||
              t.type == CssTokenType.semicolon ||
              t.type == CssTokenType.eof)) {
        return k;
      }
      k++;
    }
    return endIndex;
  }

  int _afterProbe = 0;

  /// Speculatively parses a value expression starting at [fromIndex] and
  /// requires it to end exactly at [limit] (exclusive). Returns null (and
  /// leaves all parser state untouched) otherwise. [limit] may be the index
  /// of the closing paren, which `_parseValue` does not consume.
  CssValueExpression? _probeValueAt(int fromIndex, int limit) {
    if (fromIndex >= limit) return null;
    final List<Object?> mark = _snapshotAll();
    _index = fromIndex;
    _lastEnd = _tokens[fromIndex].start;
    _prevToken = fromIndex > 0 ? _tokens[fromIndex - 1] : null;
    final CssValueExpression? value = _parseValue();
    final int after = _index;
    _restoreAll(mark);
    if (value == null || after != limit) return null;
    _afterProbe = after;
    return value;
  }

  void _addMediaPreludeValue(CssAtRule atRule, CssValueExpression value) {
    final CssNode feature = CssNode(
      CssNodeType.mediaFeature,
      value.start,
      value.end,
    );
    feature.addChild(value);
    atRule.colorOnlyChildren.add(feature);
  }

  /// Captures the declarations inside an SCSS/LESS `@supports` prelude
  /// (`(color: red)`, `(color: rgb(1, 2, 3))`, ...). Upstream parses each
  /// top-level parenthesized declaration as
  /// `SupportsCondition` -> `Declaration` -> `Expression` (named colors are
  /// reported there, unlike media features), while nested parenthesized
  /// conditions (`((color: red))`) are parsed but discarded and report
  /// nothing. The scan only treats a `property :` pair at paren depth 1 as a
  /// declaration; its value is parsed with `_parseValue`, and all parse
  /// errors/cursor changes are rolled back.
  void _captureSupportsPrelude(CssAtRule atRule) {
    final int startIndex = _index;
    final int endIndex = _atRulePreludeEndIndex();
    if (endIndex <= startIndex) return;
    final List<Object?> outer = _snapshotAll();
    int i = startIndex;
    int paren = 0;
    while (i < endIndex) {
      final CssToken t = _tokens[i];
      if (t.type == CssTokenType.parenL) {
        paren++;
        i++;
        continue;
      }
      if (t.type == CssTokenType.parenR) {
        if (paren > 0) paren--;
        i++;
        continue;
      }
      if (paren == 1 &&
          t.type == CssTokenType.ident &&
          i + 1 < endIndex &&
          _tokens[i + 1].type == CssTokenType.colon) {
        _index = i + 2;
        _lastEnd = _tokens[i + 1].end;
        _prevToken = _tokens[i + 1];
        final List<Object?> inner = _snapshotAll();
        final CssValueExpression? value = _parseValue();
        final int after = _index;
        _restoreAll(inner);
        if (value != null && after <= endIndex) {
          atRule.colorOnlyChildren.add(value);
          i = after > i + 2 ? after : i + 2;
          continue;
        }
        i += 2;
        continue;
      }
      i++;
    }
    _restoreAll(outer);
  }

  static CssAtRuleKind _classifyAtRule(String lower) {
    switch (lower) {
      case 'media':
        return CssAtRuleKind.media;
      case 'supports':
        return CssAtRuleKind.supports;
      case 'keyframes':
      case '-webkit-keyframes':
      case '-moz-keyframes':
      case '-o-keyframes':
      case '-ms-keyframes':
        return CssAtRuleKind.keyframes;
      case 'font-face':
        return CssAtRuleKind.fontFace;
      case 'import':
        return CssAtRuleKind.importRule;
      case 'page':
        return CssAtRuleKind.page;
      case 'layer':
        return CssAtRuleKind.layer;
      case 'container':
        return CssAtRuleKind.container;
      case 'property':
        return CssAtRuleKind.property;
      case 'viewport':
      case '-ms-viewport':
      case '-o-viewport':
        return CssAtRuleKind.viewport;
      case 'document':
      case '-moz-document':
        return CssAtRuleKind.document;
      case 'namespace':
        return CssAtRuleKind.namespace;
      case 'charset':
        return CssAtRuleKind.charset;
      default:
        return CssAtRuleKind.unknown;
    }
  }

  // -------------------------------------------------------------------------
  // Rulesets and selectors.
  // -------------------------------------------------------------------------

  CssRuleSet? _parseRuleSet({required bool nested}) {
    final CssSelectorList? selectors = _parseSelectorList(nested: nested);
    if (selectors == null) return null;
    final CssRuleSet rule = CssRuleSet(selectors.start, selectors.end);
    rule.addChild(selectors);
    rule.selectorList = selectors;
    if (_selectorListErrored) {
      // Upstream `_parseRuleset` returned from `finish(node, SelectorExpected)`
      // immediately: the current token stays for the Stylesheet (e.g. the
      // `$y: 2px` variable declaration in `@include m($x: 1px !default,
      // $y: 2px);`).
      return rule;
    }
    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations declarations = _parseDeclarations(styleRuleBody: true);
      rule.addChild(declarations);
      rule.declarations = declarations;
      rule.end = declarations.end;
      return rule;
    }
    // Missing `{`: upstream `_parseRuleset` finishes with a
    // `css-lcurlyexpected` error and re-syncs towards the next `{`/EOF.
    // Top-level rulesets consume stray tokens (e.g. the trailing `$}` of a
    // failed `#{$}` interpolation); nested ones must not swallow the
    // enclosing block's `}`.
    _emitError(CssErrorCode.leftCurlyExpected, _current);
    if (nested) {
      while (!_atEnd &&
          _current.type != CssTokenType.curlyL &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
    } else {
      // Upstream `_parseBody`: `finish(node, LeftCurlyExpected,
      // [CurlyR, SemiColon])` skips every token up to the next `}` / `;` and
      // consumes that stop token. In particular an at-keyword token is not a
      // stop: for the LESS top-level missing-semicolon cascade
      // `@c: red\na { color: @c; }` the recovery ruleset starting at `color`
      // swallows `: @c;` (so `@c` stays a variable reference and never
      // becomes an `UnknownAtRule`), and the Stylesheet then sees the stray
      // `}`.
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
      if (!_atEnd) _advance();
    }
    rule.end = _lastEnd > rule.start ? _lastEnd : rule.end;
    return rule;
  }

  bool _isSelectorStartToken(CssToken token) {
    switch (token.type) {
      case CssTokenType.ident:
      case CssTokenType.dot:
      case CssTokenType.hash:
      case CssTokenType.star:
      case CssTokenType.colon:
      case CssTokenType.ampersand:
      case CssTokenType.bracketL:
      case CssTokenType.pipe:
      case CssTokenType.combinator:
      case CssTokenType.percent:
      case CssTokenType.dollar:
        return true;
      default:
        return false;
    }
  }

  bool _isSelectorStartHere() {
    if (_isInterpolationStart()) return true;
    if (_isLess && _current.type == CssTokenType.hash) return true;
    if (_isScss && _current.type == CssTokenType.atKeyword) {
      // `@at-root` can appear as a selector placeholder; tolerant.
      return _current.text.toLowerCase() == '@at-root';
    }
    return _isSelectorStartToken(_current);
  }

  CssSelectorList? _parseSelectorList({required bool nested}) {
    _selectorListErrored = false;
    final List<CssSelector> selectors = <CssSelector>[];
    final int errorBase = _errors.length;
    final CssSelector? first = _parseSelector(nested: nested);
    if (first == null) return null;
    selectors.add(first);
    while (_current.type == CssTokenType.comma) {
      _advance();
      final CssSelector? next = _parseSelector(nested: nested);
      if (next == null) {
        // Upstream `_parseRuleset`: `while (accept(Comma)) { if
        // (!selectors.addChild(this._parseSelector(isNested))) return
        // this.finish(node, SelectorExpected); }` — the marker belongs to the
        // Ruleset node (so it precedes any selector-child markers), lands on
        // the current token and there is no resync. The SCSS scanner makes a
        // `$name` reference one `VariableName` token; the port splits it into
        // `$` + ident, so the marker spans both when adjacent.
        _selectorListErrored = true;
        final CssToken token = _current;
        final CssToken nextToken = _tokenAt(_index + 1);
        final bool variableToken = token.type == CssTokenType.dollar &&
            nextToken.type == CssTokenType.ident &&
            nextToken.start == token.end;
        final int end = variableToken ? nextToken.end : token.end;
        if (!_errorTokens.contains(token.start)) {
          _errorTokens.add(token.start);
          final CssParseError error = CssParseError(
            start: token.start,
            end: end,
            code: CssErrorCode.selectorExpected,
            message: cssParseErrorMessages[CssErrorCode.selectorExpected] ??
                CssErrorCode.selectorExpected,
          );
          _errors.insert(errorBase.clamp(0, _errors.length), error);
        }
        break;
      }
      selectors.add(next);
    }
    if (selectors.isEmpty) return null;
    final CssSelectorList list = CssSelectorList(
      selectors.first.start,
      selectors.last.end,
    );
    for (final CssSelector selector in selectors) {
      list.addChild(selector);
    }
    return list;
  }

  CssSelector? _parseSelector({required bool nested}) {
    final List<CssNode> compounds = <CssNode>[];
    bool hasContent = false;
    int? guardEnd;
    final List<CssNode> guardNodes = <CssNode>[];
    if (nested && _current.type == CssTokenType.combinator) {
      final CssToken combinator = _advance();
      compounds.add(
        CssNode(CssNodeType.combinator, combinator.start, combinator.end),
      );
    }
    while (true) {
      final CssNode? compound = _parseCompoundSelector();
      if (compound == null) break;
      compounds.add(compound);
      hasContent = true;
      if (_isLess &&
          _current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'when') {
        // Upstream LESS `_parseSelector`: after each simple selector it tries
        // `_parseGuard()` and breaks only when the guard is followed by `{`;
        // otherwise the guard attempt is restored and the selector continues
        // (so `a when (@x > 1) { ... }` is a guarded selector while
        // `a when b { ... }` is a descendant selector).
        final List<Object?> guardState = _markState();
        final CssNode? guard = _parseLessGuard();
        if (guard != null) {
          // Upstream unconditionally attaches the `LessGuard` node to the
          // selector children before testing for `{`; a failed guard attempt
          // restores only the scanner position, the node stays attached.
          guardNodes.add(guard);
        }
        if (guard != null &&
            _current.type == CssTokenType.curlyL) {
          guardEnd = _lastEnd;
          break;
        }
        // Upstream adds the guard node to the selector's children BEFORE
        // checking `peek(CurlyL)`; when the guard is not followed by `{` only
        // the scanner mark is restored, so any guard markers stay attached to
        // the selector (e.g. `a when b { ... }` reports
        // `css-conditionexpected` at `b` and then parses `when` as a
        // descendant selector).
        _restoreState(guardState);
      }
      if (_current.type == CssTokenType.combinator) {
        final CssToken combinator = _advance();
        compounds.add(
          CssNode(CssNodeType.combinator, combinator.start, combinator.end),
        );
        continue;
      }
      if (_current.leadingWhitespace && _isSelectorStartHere()) continue;
      break;
    }
    if (!hasContent || compounds.isEmpty) return null;
    int start = compounds.first.start;
    int end = compounds.last.end;
    if (guardEnd != null && guardEnd > end) end = guardEnd;
    for (final CssNode node in compounds) {
      if (node.start < start) start = node.start;
      if (node.end > end) end = node.end;
    }
    for (final CssNode guard in guardNodes) {
      if (guard.start < start) start = guard.start;
      if (guard.end > end) end = guard.end;
    }
    final CssSelector selector = CssSelector(start, end);
    for (final CssNode node in compounds) {
      selector.addChild(node);
    }
    // Upstream attaches the `LessGuard` node to the guarded selector
    // (`Selector` children); its condition expressions therefore contribute
    // document colors (`a when (@x = red)`), selection ranges and navigation.
    for (final CssNode guard in guardNodes) {
      selector.addChild(guard);
    }
    return selector;
  }

  CssNode? _parseCompoundSelector() {
    final List<CssNode> parts = <CssNode>[];
    while (true) {
      final CssToken token = _current;
      if (token.type == CssTokenType.ident ||
          token.type == CssTokenType.star ||
          token.type == CssTokenType.ampersand) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        parts.add(CssNode(CssNodeType.tagSelector, token.start, token.end));
        continue;
      }
      if (_isScss &&
          token.type == CssTokenType.delimiter &&
          token.text == '-' &&
          parts.isNotEmpty &&
          !token.leadingWhitespace &&
          _isInterpolationStartAt(_index + 1)) {
        // SCSS `_parseIdent` / `_parseNestingSelector` consume the `-` that
        // joins an interpolation segment to the previous identifier
        // (`&-#{$x}`, `.#{$a}-#{$b}`). It is a standalone Delim token only
        // when the next token is `#{` (otherwise the scanner folds it into
        // the ident token, as in `&__elem` / `.foo-#{$x}-bar`).
        _advance();
        parts.add(CssNode(CssNodeType.tagSelector, token.start, token.end));
        continue;
      }
      if (_isInterpolationStart()) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        if (_isLess) {
          // LESS `@{name}` / `${name}` is a plain `Node` (upstream
          // `LESSParser._parseInterpolation` / `SelectorInterpolation`), not an
          // `Interpolation` instance: no `getVariableProposals` dispatch.
          // Wrap it in the selector-name node so `_findSelectorNodeInPath`
          // replaces the whole `@{...}` span on selector completion (`@{|}` ->
          // selector list, not variables).
          final CssNode? interpolation = _parseLessInterpolationNode();
          if (interpolation == null) break;
          final CssNode nameNode = CssNode(
            CssNodeType.tagSelector,
            interpolation.start,
            interpolation.end,
          );
          nameNode.addChild(interpolation);
          parts.add(nameNode);
          continue;
        }
        parts.add(_parseScssValueInterpolation());
        continue;
      }
      if (token.type == CssTokenType.dot) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final int start = token.start;
        _advance();
        int end = token.end;
        CssNode? child;
        if (_isScss) {
          // Upstream SCSS `_parseClass` -> `_parseIdent`: the class name
          // (`a-#{$x}` / `#{$x}-suffix`) is one Identifier node spanning the
          // identifier segments and adjacent interpolations, wrapped in the
          // ClassSelector (`ClassSelector > Identifier > Interpolation`).
          final CssIdentifier? ident = _parseScssSelectorClassIdent();
          if (ident != null) {
            end = ident.end;
            child = ident;
          }
        }
        if (_isLess &&
            (_isInterpolationStart() ||
                (_current.type == CssTokenType.ident &&
                    _isInterpolationStartAt(_index + 1) &&
                    _tokens[_index + 1].start == _current.end))) {
          // LESS selector ident with embedded interpolation
          // (`.prefix-@{x}`): upstream `_parseClass` -> `_parseSelectorIdent`
          // -> `SelectorInterpolation`; the whole class selector is the
          // replace range and the interpolation emits no variable proposals.
          final CssIdentifier? ident = _parseLessInterpolatedSelectorIdent();
          if (ident != null) {
            end = ident.end;
            child = ident;
          }
        }
        if (_isLess && _isInterpolationStart()) {
          final CssNode? interpolation = _parseLessInterpolationNode();
          if (interpolation != null) {
            end = interpolation.end;
            child = interpolation;
          }
        }
        if (child == null &&
            _current.type == CssTokenType.ident &&
            !_current.leadingWhitespace) {
          final CssToken name = _advance();
          end = name.end;
          child = CssNode(
            CssNodeType.tagSelector,
            name.start,
            name.end,
          );
        }
        if (child == null) {
          parts.add(CssNode(CssNodeType.classSelector, start, end));
          continue;
        }
        final CssNode cls = CssNode(CssNodeType.classSelector, start, end);
        cls.addChild(child);
        parts.add(cls);
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        // Upstream `_parseHash` creates one IdentifierSelector node for the
        // whole `#name` hash token (no inner name child), so selection inside
        // the name resolves directly to the id selector span.
        parts.add(CssNode(CssNodeType.idSelector, token.start, token.end));
        continue;
      }
      if (token.type == CssTokenType.colon) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssNode? pseudo = _parsePseudoSelector();
        if (pseudo == null) break;
        parts.add(pseudo);
        continue;
      }
      if (token.type == CssTokenType.bracketL) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssNode attribute = _parseAttributeSelector();
        parts.add(attribute);
        continue;
      }
      if (token.type == CssTokenType.percent) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssToken placeholder = _advance();
        int end = placeholder.end;
        if (_current.type == CssTokenType.ident &&
            !_current.leadingWhitespace) {
          end = _advance().end;
        }
        // Upstream `_parseSelectorPlaceholder` is one `SelectorPlaceholder`
        // node covering `%placeholder` (no child for the name). A single node
        // here keeps selector completion replace ranges over the whole
        // placeholder (`%ph|` replaces `%ph`, not just `ph`).
        parts.add(CssNode(CssNodeType.tagSelector, placeholder.start, end));
        continue;
      }
      if (token.type == CssTokenType.pipe) {
        _advance();
        parts.add(CssNode(CssNodeType.tagSelector, token.start, token.end));
        continue;
      }
      break;
    }
    if (parts.isEmpty) return null;
    if (parts.length == 1) return parts.first;
    final CssNode compound = CssNode(
      CssNodeType.compoundSelector,
      parts.first.start,
      parts.last.end,
    );
    for (final CssNode part in parts) {
      compound.addChild(part);
    }
    return compound;
  }

  /// SCSS class-name identifier with embedded `#{...}` interpolations
  /// (`a-#{$x}`, `#{$name}-suffix`, `foo-#{$x}-bar`). Consumes adjacent
  /// identifier segments, `-` joiners and interpolations with no whitespace
  /// between them (upstream `_parseIdent` loop). Returns null when the token
  /// after `.` cannot start a class name.
  CssIdentifier? _parseScssSelectorClassIdent() {
    if (!_isScss || _atEnd || _current.leadingWhitespace) return null;
    if (_current.type != CssTokenType.ident && !_isInterpolationStart()) {
      return null;
    }
    final int start = _current.start;
    final List<CssNode> interpolations = <CssNode>[];
    bool hasContent = false;
    while (!_atEnd) {
      if (_isInterpolationStart()) {
        if (hasContent && _current.leadingWhitespace) break;
        interpolations.add(_parseScssInterpolation());
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.ident) {
        if (hasContent && _current.leadingWhitespace) break;
        _advance();
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.delimiter &&
          _current.text == '-' &&
          !_current.leadingWhitespace &&
          _isInterpolationStartAt(_index + 1)) {
        _advance();
        hasContent = true;
        continue;
      }
      break;
    }
    if (!hasContent) return null;
    final int end = _lastEnd;
    final CssIdentifier identifier = CssIdentifier(
      start,
      end,
      text.substring(start, end),
    );
    for (final CssNode interpolation in interpolations) {
      identifier.addChild(interpolation);
    }
    return identifier;
  }

  /// LESS interpolated selector identifier after a `.` (`prefix-@{x}` /
  /// `@{x}`): consumes adjacent ident segments and `@{...}` / `${...}`
  /// interpolations, with no whitespace between pieces (upstream
  /// `_acceptInterpolatedIdent`). The interpolation nodes are plain
  /// `CssIdentifier` wrappers (no `CssInterpolation`), so completion inside
  /// them falls through to the selector handler.
  CssIdentifier? _parseLessInterpolatedSelectorIdent() {
    if (!_isLess) return null;
    if (!(_current.type == CssTokenType.ident || _isInterpolationStart())) {
      return null;
    }
    final int start = _current.start;
    final List<CssNode> interpolations = <CssNode>[];
    bool hasContent = false;
    while (!_atEnd) {
      if (_isInterpolationStart() &&
          (hasContent ? !_current.leadingWhitespace : true)) {
        final CssNode? interpolation = _parseLessInterpolationNode();
        if (interpolation == null) break;
        interpolations.add(interpolation);
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.ident &&
          (hasContent ? !_current.leadingWhitespace : true)) {
        _advance();
        hasContent = true;
        continue;
      }
      break;
    }
    if (!hasContent) return null;
    final CssIdentifier identifier = CssIdentifier(
      start,
      _lastEnd,
      text.substring(start, _lastEnd),
    );
    for (final CssNode interpolation in interpolations) {
      identifier.addChild(interpolation);
    }
    return identifier;
  }

  CssNode? _parsePseudoSelector() {
    final CssToken colon = _current;
    if (colon.type != CssTokenType.colon) return null;
    bool isElement = false;
    int offset = 1;
    if (_peek(1).type == CssTokenType.colon && !_peek(1).leadingWhitespace) {
      isElement = true;
      offset = 2;
    }
    final CssToken name = _peek(offset);
    if (name.type != CssTokenType.ident || name.leadingWhitespace) return null;
    final int start = colon.start;
    int end = name.end;
    _advance();
    if (isElement) _advance();
    _advance();
    final CssNode pseudo = CssNode(CssNodeType.pseudoSelector, start, end);
    pseudo.addChild(CssNode(CssNodeType.tagSelector, name.start, name.end));
    if (_current.type == CssTokenType.parenL &&
        !_current.leadingWhitespace) {
      int depth = 0;
      int lastEnd = end;
      while (!_atEnd) {
        if (_current.type == CssTokenType.parenL) depth++;
        if (_current.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            lastEnd = _advance().end;
            break;
          }
        }
        if (_current.type == CssTokenType.semicolon ||
            _current.type == CssTokenType.curlyL ||
            _current.type == CssTokenType.curlyR) {
          break;
        }
        lastEnd = _advance().end;
      }
      pseudo.end = lastEnd;
    }
    return pseudo;
  }

  CssNode _parseAttributeSelector() {
    final CssToken open = _advance();
    final CssNode attribute = CssNode(
      CssNodeType.attributeSelector,
      open.start,
      open.end,
    );
    final List<CssToken> innerTokens = <CssToken>[];
    bool sawEquals = false;
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.bracketR) {
        _advance();
        attribute.end = token.end;
        break;
      }
      if (sawEquals &&
          token.type == CssTokenType.hash &&
          !_hexColorTokenPattern.hasMatch(token.text)) {
        // Upstream `_parseAttrib` parses the value as a `_parseBinaryExpr()`;
        // an invalid hash (`#GGG`, `#12`) cannot start a term, so the closing
        // `]` is missing at the hash: the attribute ends at the previous token
        // (`=`), reports `css-rbracketexpected` at the hash and leaves it for
        // the selector (`IdentifierSelector`). The rule then has no `{` at
        // the leftover `]`, so the declaration body is lost and no body color
        // is reported — exactly like upstream.
        _emitError(CssErrorCode.rightSquareBracketExpected, token);
        attribute.end = _lastEnd > open.end ? _lastEnd : open.end;
        _addAttributeSelectorChildren(attribute, innerTokens);
        return attribute;
      }
      if (_isScss && _isInterpolationStart()) {
        // SCSS `_parseAttrib` -> `_parseIdent` accepts `#{...}` as the
        // attribute name (`[#{$k}="x"]`). The interpolation's braces are not
        // the ruleset body opener/closer, so skip the whole balanced
        // interpolation before the raw attribute scan looks for `]`.
        final int interpolationEnd = _interpolationEndIndex(_index);
        while (!_atEnd && _index < interpolationEnd) {
          final CssToken interpolationToken = _advance();
          innerTokens.add(interpolationToken);
          attribute.end = interpolationToken.end;
        }
        continue;
      }
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.eof) {
        attribute.end = _lastEnd > open.end ? _lastEnd : open.end;
        break;
      }
      if (token.type == CssTokenType.equals) sawEquals = true;
      _advance();
      innerTokens.add(token);
      attribute.end = token.end;
    }
    _addAttributeSelectorChildren(attribute, innerTokens);
    return attribute;
  }

  /// Adds the upstream `AttributeSelector` children: the attribute name
  /// `Identifier`, the `Operator` (`=`, `~=`, `|=`, `^=`, `$=`, `*=`) and the
  /// `BinaryExpression` wrapping the value (the first value token through the
  /// last token before a trailing `i`/`s` case-sensitivity flag). The value
  /// node is a single span: upstream's `BinaryExpression > Term > ...` all
  /// share the value range, so selection collapses them.
  void _addAttributeSelectorChildren(
    CssNode attribute,
    List<CssToken> tokens,
  ) {
    if (tokens.isEmpty) return;
    int equalsIndex = -1;
    for (int i = 0; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.equals) {
        equalsIndex = i;
        break;
      }
    }
    int nameStart = tokens.first.start;
    int nameEnd = tokens.last.end;
    int opStart = -1;
    int opEnd = -1;
    int valueStart = -1;
    int valueEnd = -1;
    if (equalsIndex >= 0) {
      final CssToken eq = tokens[equalsIndex];
      opStart = eq.start;
      opEnd = eq.end;
      int nameLastIndex = equalsIndex - 1;
      if (equalsIndex > 0) {
        final CssToken prev = tokens[equalsIndex - 1];
        final bool pairOperator = prev.end == eq.start &&
            ((prev.type == CssTokenType.combinator && prev.text == '~') ||
                prev.type == CssTokenType.pipe ||
                prev.type == CssTokenType.caret ||
                prev.type == CssTokenType.dollar ||
                prev.type == CssTokenType.star);
        if (pairOperator) {
          opStart = prev.start;
          nameLastIndex = equalsIndex - 2;
        }
      }
      nameEnd = nameLastIndex >= 0
          ? tokens[nameLastIndex].end
          : tokens.first.start;
      int valueFirst = equalsIndex + 1;
      if (valueFirst < tokens.length) {
        int valueLast = tokens.length - 1;
        while (valueLast >= valueFirst) {
          final CssToken t = tokens[valueLast];
          final String lower = t.text.toLowerCase();
          final bool flag = t.type == CssTokenType.ident &&
              (lower == 'i' || lower == 's') &&
              valueLast > valueFirst &&
              tokens[valueLast - 1].end < t.start;
          if (!flag) break;
          valueLast--;
        }
        if (valueLast >= valueFirst) {
          valueStart = tokens[valueFirst].start;
          valueEnd = tokens[valueLast].end;
        }
      }
    }
    if (nameEnd > nameStart) {
      attribute.addChild(
        CssNode(CssNodeType.tagSelector, nameStart, nameEnd),
      );
    }
    if (opStart >= 0 && opEnd > opStart) {
      attribute.addChild(CssNode(CssNodeType.tagSelector, opStart, opEnd));
    }
    if (valueStart >= 0 && valueEnd > valueStart) {
      attribute.addChild(
        CssNode(CssNodeType.tagSelector, valueStart, valueEnd),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Declarations.
  // -------------------------------------------------------------------------

  /// Whether the current statement starts a keyframe selector containing a
  /// percentage (`50% {`, `from, 50% {`). Only called directly inside a
  /// keyframes body, so `$var: 50%;` / `@include ...` (first token `$`/`@`)
  /// are excluded; an ident declaration with a percentage value has no `{`
  /// before its `;` and is rejected by `_parseKeyframeSelectorRuleSet`.
  bool _hasKeyframeSelectorPercentage() {
    final CssToken first = _current;
    final bool firstCanStart =
        first.type == CssTokenType.ident ||
        (first.type == CssTokenType.number && first.text.endsWith('%'));
    if (!firstCanStart) return false;
    int i = _index;
    while (i < _tokens.length) {
      final CssToken token = _tokens[i];
      if (token.type == CssTokenType.curlyL) return false;
      if (token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.eof) {
        return false;
      }
      if (token.type == CssTokenType.number && token.text.endsWith('%')) {
        return true;
      }
      i++;
    }
    return false;
  }

  /// Parses an upstream `KeyframeSelector` with a percentage component as a
  /// RuleSet-shaped node (`selectorList` holds the comma-separated selector
  /// text; `declarations` is its body). Upstream creates `KeyframeSelector`
  /// nodes, which are not symbols; the symbol collector skips these RuleSets
  /// exactly like the `from`/`to` RuleSets, while still visiting variables and
  /// nested rules inside the body. Only the percentage form goes through this
  /// path; the existing `from`/`to`/`@if`/variable parsing is unchanged.
  CssRuleSet? _parseKeyframeSelectorRuleSet() {
    final List<Object?> mark = _markState();
    final int listStart = _current.start;
    final CssSelectorList selectors = CssSelectorList(listStart, listStart);
    while (true) {
      final CssToken partFirst = _current;
      bool hasContent = false;
      while (!_atEnd &&
          _current.type != CssTokenType.comma &&
          _current.type != CssTokenType.curlyL &&
          _current.type != CssTokenType.semicolon &&
          _current.type != CssTokenType.curlyR) {
        hasContent = true;
        _advance();
      }
      if (!hasContent) {
        _restoreState(mark);
        return null;
      }
      // Upstream `_parseKeyframeSelector` parses a percentage directly (no
      // child node), while `from`/`to` are `Identifier` children of the
      // `KeyframeSelector`. The port models the identifier part as a
      // `Selector`; skip the child for a percentage-only part so selection
      // inside `50%` stops at the selector rule itself.
      final String partText = text.substring(partFirst.start, _lastEnd).trim();
      final bool percentageOnly = RegExp(r'^[0-9.]+%$').hasMatch(partText);
      if (!percentageOnly) {
        selectors.addChild(CssSelector(partFirst.start, _lastEnd));
      }
      if (_current.type == CssTokenType.comma) {
        _advance();
        continue;
      }
      break;
    }
    if (_current.type != CssTokenType.curlyL) {
      _restoreState(mark);
      return null;
    }
    selectors.end = _lastEnd;
    final CssDeclarations declarations = _parseDeclarations(styleRuleBody: true);
    final CssRuleSet rule = CssRuleSet(listStart, declarations.end);
    if (selectors.children.isNotEmpty) {
      rule.addChild(selectors);
    }
    rule.selectorList = selectors;
    rule.addChild(declarations);
    rule.declarations = declarations;
    return rule;
  }

  CssDeclarations _parseDeclarations({
    bool styleRuleBody = false,
    bool keyframesBody = false,
  }) {
    final bool previousStyleRuleBody = _inStyleRuleBody;
    final bool previousInKeyframesBody = _inKeyframesBody;
    _inStyleRuleBody = styleRuleBody;
    _inKeyframesBody = keyframesBody;
    _declarationDepth++;
    _blockErrorBases.add(_errors.length);
    final CssToken open = _current; // `{`
    _advance();
    final CssDeclarations node = CssDeclarations(
      start: open.start,
      end: open.end,
      innerStart: open.end,
      innerEnd: open.end,
    );
    while (!_atEnd && _current.type != CssTokenType.curlyR) {
      // Upstream `_parseDeclarations`: `decl = parseDeclaration(); while
      // (node.addChild(decl)) { ... }`. A statement parser that returns null
      // (e.g. a `!` token that cannot start a declaration or ruleset) ENDS
      // the loop at that token — it does not skip the token and try again.
      // The block then reports `css-rcurlyexpected` there and resyncs
      // `[CurlyR, SemiColon]` (consuming the stop token). Leading semicolons
      // are therefore not empty statements here (only after a declaration
      // does upstream accept them).
      final CssNode? child = _parseStatement(topLevel: false);
      if (child == null) break;
      {
        node.addChild(child);
        final bool hadSemicolon = _current.type == CssTokenType.semicolon;
        if (!hadSemicolon && _current.type == CssTokenType.curlyR) {
          // Upstream `_parseDeclarations`: `if (peek(CurlyR)) break;` runs
          // before the missing-semicolon check, so the last declaration of a
          // block needs no `;`.
          break;
        }
        _consumeSemicolons();
        if (!hadSemicolon && _needsSemicolonAfter(child)) {
          // Upstream `_parseDeclarations`: a statement whose
          // `_needsSemicolonAfter` is true (a Declaration, a variable
          // declaration, `@include`/`@extend`, an `Import`/`Debug`/`@return`/
          // `@content` statement) that is not followed by `;` finishes the
          // enclosing `Declarations` node with `css-semicolonexpected` at the
          // current token and `resync([SemiColon, CurlyR])`: tokens are
          // skipped up to the next `;` or `}` and that stop token is
          // consumed. `_parseDeclarations` then returns immediately, so the
          // remaining tokens are parsed at the parent level.
          //
          // `a { color: red\n  background: blue; }` is the general case: the
          // value expression consumes `red background` (a colon cannot start
          // a term) and the error is reported at the `:`; the resync skips
          // `: blue` and consumes `;`, leaving the closing `}` to the
          // Stylesheet's `css-ruleorselectorexpected`. A `}` stop token is
          // also consumed here (upstream's resync consumes both stop tokens);
          // the node text then ends with `}`, so the block is treated as
          // closed by completion (`CssDeclarations.closed` mirrors upstream
          // `declarations.endsWith('}')`). In the LESS interpolation cases
          // (`width: foo-@{x} ...`) the stop token is the interpolation's
          // `}`, which is why the trailing interpolation is skipped instead
          // of becoming a second property-interpolation declaration.
          // `width: @{x}` reports `css-propertyvalueexpected` at the same
          // interpolation opener, so the deduplicated semicolon marker is
          // not added there.
          _emitBlockError(CssErrorCode.semiColonExpected, _current);
          while (!_atEnd &&
              _current.type != CssTokenType.semicolon &&
              _current.type != CssTokenType.curlyR) {
            _advance();
          }
          if (_atEnd) {
            node.innerEnd = text.length;
            node.end = text.length;
          } else {
            final CssToken stop = _advance();
            node.innerEnd = stop.start;
            node.end = stop.end;
            if (stop.type == CssTokenType.curlyR) node.closed = true;
          }
          _blockErrorBases.removeLast();
          _declarationDepth--;
          _inStyleRuleBody = previousStyleRuleBody;
          _inKeyframesBody = previousInKeyframesBody;
          return node;
        }
      }
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      // Upstream `_parseDeclarations`: `if (!this.accept(CurlyR)) return
      // this.finish(node, RightCurlyExpected, [CurlyR, SemiColon])`. The
      // marker lands on the current token (EOF collapses to an empty range
      // at document end) and the resync skips tokens up to the next `}` or
      // `;` and consumes that stop token. `a { color: red; !important; }`
      // therefore reports `css-rcurlyexpected` at `!`, consumes through
      // `;`, and leaves the closing `}` to the Stylesheet's
      // `css-ruleorselectorexpected`.
      _emitBlockError(CssErrorCode.rightCurlyExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
      if (_atEnd) {
        node.innerEnd = text.length;
        node.end = text.length;
      } else {
        final CssToken stop = _advance();
        node.innerEnd = stop.start;
        node.end = stop.end;
        if (stop.type == CssTokenType.curlyR) node.closed = true;
      }
    }
    _blockErrorBases.removeLast();
    _declarationDepth--;
    _inStyleRuleBody = previousStyleRuleBody;
    _inKeyframesBody = previousInKeyframesBody;
    return node;
  }

  /// Upstream `Parser._needsSemicolonAfter` for the node shapes this parser
  /// produces inside a `Declarations` block.
  ///
  /// True: `Declaration`, `VariableDeclaration` (`needsSemicolon` is always
  /// true here; the port has no LESS detached-ruleset value),
  /// `ExtendsReference`, `MixinReference` without a content block, `Import`
  /// (both SCSS/LESS `_parseRuleSetDeclaration` can parse `@import` inside a
  /// style rule body), `Debug` (`@warn`/`@debug`/`@error`),
  /// `MixinContentReference` (`@content`) and `@return` (`ReturnStatement`).
  /// False: rulesets, mixin/function declarations, `Use`/`Forward`,
  /// `Media`/`Supports`/`Layer`/`Container`/`Keyframe`/`Viewport`/
  /// `Namespace`, `Plugin` and unknown at-rules.
  bool _needsSemicolonAfter(CssNode node) {
    // Upstream `_needsSemicolonAfter`: `Declaration -> !node.getNestedProperties()`.
    if (node is CssDeclaration) return node.nestedProperties == null;
    if (node is CssVariableDeclaration) return node.needsSemicolon;
    if (node is CssExtendsReference) return true;
    if (node is CssMixinReference) {
      return !node.children.any(
        (CssNode child) => child is CssMixinContentDeclaration,
      );
    }
    if (node is CssAtRule) {
      if (node.kind == CssAtRuleKind.importRule) return true;
      if (_isScss) {
        switch (node.lowerName) {
          case 'return':
          case 'content':
          case 'warn':
          case 'debug':
          case 'error':
            return true;
          default:
            return false;
        }
      }
      return false;
    }
    return false;
  }

  CssProperty? _parsePropertyName() {
    final CssToken token = _current;
    if (token.type == CssTokenType.ident) {
      if (_isScss &&
          _isInterpolationStartAt(_index + 1) &&
          _tokens[_index + 1].start == token.end) {
        // SCSS `_parseIdent` accepts `#{...}` segments inside an identifier:
        // `foo-#{$p}` is one Identifier (Property child) carrying an
        // Interpolation, so completion inside the interpolation proposes
        // variables and `foo-#{$p|}:` replaces the `$p` word. This is the
        // only case where a leading ident is wrapped; a plain property ident
        // keeps the previous leaf shape.
        final CssIdentifier identifier = _parseScssInterpolatedIdentifier();
        final CssProperty property = CssProperty(
          identifier.start,
          identifier.end,
          identifier.name,
        );
        property.addChild(identifier);
        return property;
      }
      if (_isLess &&
          _isInterpolationStartAt(_index + 1) &&
          _tokens[_index + 1].start == token.end) {
        // LESS `_parsePropertyIdentifier` -> `_acceptInterpolatedIdent`:
        // `foo-@{name}` / `foo-${name}` is one Identifier containing
        // interpolations; the whole name is the declaration property.
        final CssIdentifier? identifier =
            _parseLessInterpolatedSelectorIdent();
        if (identifier != null) {
          final CssProperty property = CssProperty(
            identifier.start,
            identifier.end,
            identifier.name,
          );
          property.addChild(identifier);
          return property;
        }
      }
      _advance();
      return CssProperty(token.start, token.end, token.text);
    }
    if (_isScss && _isInterpolationStart()) {
      final int start = token.start;
      final CssInterpolation interpolation = _parseScssInterpolation();
      final int end = interpolation.end;
      final String name = text.substring(start, end);
      final CssProperty property = CssProperty(start, end, name);
      final CssIdentifier identifier = CssIdentifier(start, end, name);
      identifier.addChild(interpolation);
      property.addChild(identifier);
      return property;
    }
    if (_isLess && _isInterpolationStart()) {
      // `@{name}: ...` / `@{name}-bar: ...` — upstream `_parsePropertyIdentifier`
      // accepts an interpolated identifier prefix with adjacent ident and
      // interpolation segments (`_acceptInterpolatedIdent`).
      final CssIdentifier? identifier =
          _parseLessInterpolatedSelectorIdent();
      if (identifier == null) return null;
      final CssProperty property = CssProperty(
        identifier.start,
        identifier.end,
        identifier.name,
      );
      property.addChild(identifier);
      return property;
    }
    // IE star/underscore property hacks (`*zoom`, `_height`).
    if (token.type == CssTokenType.star ||
        (token.type == CssTokenType.delimiter && token.text == '_')) {
      final List<Object?> mark = _markState();
      _advance();
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        final CssToken name = _advance();
        return CssProperty(
          token.start,
          name.end,
          text.substring(token.start, name.end),
        );
      }
      _restoreState(mark);
    }
    return null;
  }

  /// SCSS identifier starting with an ident token and continuing with adjacent
  /// `#{...}` interpolation segments and ident segments, mirroring upstream
  /// `SCSSParser._parseIdent` (`while (accept(Ident) || addChild(indentInterpolation())
  /// || (hasContent && acceptRegexp(/^[\w-]/)))`). Whitespace ends the
  /// identifier. The leading `#{...}`-only case is handled by the existing
  /// `_parsePropertyName` interpolation branch.
  CssIdentifier _parseScssInterpolatedIdentifier() {
    final int start = _current.start;
    final List<CssNode> pieces = <CssNode>[];
    _advance(); // leading ident
    while (!_atEnd) {
      if (_isInterpolationStart() && !_current.leadingWhitespace) {
        pieces.add(_parseScssValueInterpolation());
        continue;
      }
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        _advance();
        continue;
      }
      break;
    }
    final CssIdentifier identifier = CssIdentifier(
      start,
      _lastEnd,
      text.substring(start, _lastEnd),
    );
    for (final CssNode piece in pieces) {
      identifier.addChild(piece);
    }
    return identifier;
  }

  CssDeclaration? _parseDeclaration() {
    final CssProperty? property = _parsePropertyName();
    if (property == null) return null;
    if (_current.type != CssTokenType.colon) {
      // Upstream SCSS/CSS `_parseDeclaration`: after the property parsed, a
      // missing colon reports `css-colonexpected` at the current token (the
      // `lastErrorToken` dedup suppresses it when the property's malformed
      // interpolation already errored there) and `finish(node,
      // ColonExpected, [Colon], stopTokens || [SemiColon])` resyncs by
      // scanning forward: a `:` is consumed, a `;` is left in place, EOF
      // ends the resync. `}` is NOT a stop token, so the leftover `$}` of a
      // failed SCSS interpolation (`a { foo-#{$}: 1px; }`) is skipped and
      // the declaration's `:` is consumed; the declaration is returned with
      // no value and the declarations loop then reports the missing
      // semicolon at the value, resyncs to `;`, and leaves the closing `}`
      // to the Stylesheet.
      _emitError(CssErrorCode.colonExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.colon &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
      if (_current.type == CssTokenType.colon) _advance();
      final CssDeclaration declaration = CssDeclaration(
        start: property.start,
        end: property.end,
        property: property,
      );
      declaration.addChild(property);
      return declaration;
    }
    final CssToken colon = _advance();
    CssValueExpression? value;
    CssDeclarations? nestedProperties;
    CssPriority? priority;
    if (_isScss && _current.type == CssTokenType.curlyL) {
      // Upstream SCSS `_parseDeclaration`: `_parseExpr()` at `{` yields
      // nothing, then `if (peek(CurlyL)) setNestedProperties(
      // _parseNestedProperties())`. A nested-property declaration has no
      // value and needs no trailing semicolon (`_needsSemicolonAfter` is
      // `!node.getNestedProperties()`).
      nestedProperties = _parseScssNestedProperties();
    } else if (!(_atEnd ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR ||
        _current.type == CssTokenType.curlyL ||
        _current.type == CssTokenType.bang)) {
      value = _parseValue();
      if (value != null) {
        // Upstream `_parseDeclaration`: `node.addChild(this._parsePrio())`
        // after the expression, before SCSS nested properties. A valid
        // `!important` suffix therefore does not end the value early or
        // trigger the declarations-loop missing-semicolon recovery.
        priority = _parseValuePriority();
      }
      if (value != null && _isScss && _current.type == CssTokenType.curlyL) {
        // Upstream SCSS `_parseDeclaration` parses the expression first and
        // then, whenever the next token is `{`, attaches
        // `_parseNestedProperties()` — so `color: red &-b { color: blue; }`
        // is a declaration whose value is `red &-b` plus nested properties,
        // not a nested ruleset (the SCSS value grammar parses `&-b` as a
        // nesting-selector term). `_needsSemicolonAfter` is false for a
        // declaration with nested properties, so no semicolon is required.
        nestedProperties = _parseScssNestedProperties();
      }
    }
    int? semicolonOffset;
    if (value == null && nestedProperties == null) {
      // Upstream `_parseDeclaration`: missing value reports
      // `css-propertyvalueexpected` at the current token and returns WITHOUT
      // consuming it. The enclosing declarations loop then sees the
      // `_needsSemicolonAfter(Declaration)` statement without a `;`, tries
      // `css-semicolonexpected` at the same token (deduplicated upstream by
      // `lastErrorToken`) and resyncs `[SemiColon, CurlyR]`, consuming the
      // stop token and returning early. That is why a missing value like
      // `a { color: .b; }` leaves the closing `}` to the Stylesheet
      // (`css-ruleorselectorexpected`) instead of closing the block.
      // A LESS `@{...}` at value position and an invalid SCSS `#12` hash take
      // the same path: the deduplicated resync skips their tokens.
      _emitError(CssErrorCode.propertyValueExpected, _current);
    } else if (_current.type == CssTokenType.semicolon) {
      semicolonOffset = _current.start;
    }
    final int end =
        nestedProperties?.end ?? priority?.end ?? value?.end ?? colon.end;
    final CssDeclaration declaration = CssDeclaration(
      start: property.start,
      end: end,
      property: property,
      value: value,
      nestedProperties: nestedProperties,
      colonOffset: colon.start,
      semicolonOffset: semicolonOffset,
    );
    declaration.addChild(property);
    if (value != null) declaration.addChild(value);
    if (priority != null) declaration.addChild(priority);
    if (nestedProperties != null) declaration.addChild(nestedProperties);
    return declaration;
  }

  /// Upstream SCSS `_parseNestedProperties`: `_parseBody(node,
  /// _parseDeclaration)` — a `{ ... }` block whose statements are parsed only
  /// as declarations (no variable declarations, rulesets or at-rules).
  ///
  /// Mirrors `_parseDeclarations` for that restricted statement parser:
  ///   * the closing `}` is required; at EOF (or when any token does not
  ///     start a declaration) the node is finished with
  ///     `css-rcurlyexpected` at the current token and
  ///     `resync([CurlyR, SemiColon])` (stop token consumed);
  ///   * a declaration that is not followed by `;` / `}` reports
  ///     `css-semicolonexpected` and resyncs to the next `;` / `}`.
  CssDeclarations _parseScssNestedProperties() {
    final CssToken open = _advance(); // `{`
    final CssDeclarations node = CssDeclarations(
      start: open.start,
      end: open.end,
      innerStart: open.end,
      innerEnd: open.end,
    );
    while (!_atEnd && _current.type != CssTokenType.curlyR) {
      final CssDeclaration? child = _parseDeclaration();
      if (child == null) {
        // Upstream `_parseDeclarations`: parseDeclaration null ends the loop;
        // `!accept(CurlyR)` finishes with RightCurlyExpected at the current
        // token and resyncs `[CurlyR, SemiColon]` (consuming the stop).
        // The SCSS scanner emits `$name` as one `VariableName` token, while
        // this port scans `$` and the ident separately: widen the marker to
        // the combined range (`color: { $c }` -> `$c`).
        CssToken errorToken = _current;
        if (_isScssVariableStart()) {
          final CssToken name = _peek(1);
          errorToken = CssToken(
            type: CssTokenType.ident,
            start: _current.start,
            end: name.end,
            text: text.substring(_current.start, name.end),
          );
        }
        _emitError(CssErrorCode.rightCurlyExpected, errorToken);
        while (!_atEnd &&
            _current.type != CssTokenType.curlyR &&
            _current.type != CssTokenType.semicolon) {
          _advance();
        }
        if (!_atEnd) {
          final CssToken stop = _advance();
          node.innerEnd = stop.start;
          node.end = stop.end;
          if (stop.type == CssTokenType.curlyR) node.closed = true;
        } else {
          node.innerEnd = text.length;
          node.end = text.length;
        }
        return node;
      }
      node.addChild(child);
      final bool hadSemicolon = _current.type == CssTokenType.semicolon;
      if (!hadSemicolon && _current.type == CssTokenType.curlyR) break;
      _consumeSemicolons();
      if (!hadSemicolon && _needsSemicolonAfter(child)) {
        _emitError(CssErrorCode.semiColonExpected, _current);
        while (!_atEnd &&
            _current.type != CssTokenType.semicolon &&
            _current.type != CssTokenType.curlyR) {
          _advance();
        }
        if (!_atEnd) {
          final CssToken stop = _advance();
          node.innerEnd = stop.start;
          node.end = stop.end;
          if (stop.type == CssTokenType.curlyR) node.closed = true;
        } else {
          node.innerEnd = text.length;
          node.end = text.length;
        }
        return node;
      }
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.innerEnd = text.length;
      node.end = text.length;
    }
    return node;
  }

  // -------------------------------------------------------------------------
  // SCSS / LESS variables.
  // -------------------------------------------------------------------------

  CssVariableDeclaration? _parseScssVariableDeclaration() {
    if (!_isScssVariableStart()) return null;
    final CssToken dollar = _advance();
    final CssToken ident = _advance();
    final CssVariable variable =
        CssVariable(dollar.start, ident.end, '\$${ident.text}');
    if (_current.type != CssTokenType.colon) {
      // Upstream `_parseVariableDeclaration`: colon expected at the current
      // token (the declaration node finishes before it).
      _emitError(CssErrorCode.colonExpected, _current);
      final CssVariableDeclaration declaration = CssVariableDeclaration(
        dollar.start,
        variable.end,
        variable: variable,
      );
      declaration.addChild(variable);
      return declaration;
    }
    return _finishVariableDeclaration(variable, dollar.start);
  }

  CssVariableDeclaration? _parseLessVariableDeclaration() {
    if (!_isLess) return null;
    if (_current.type != CssTokenType.atKeyword) return null;
    final CssToken at = _advance();
    final CssVariable variable = CssVariable(at.start, at.end, at.text);
    if (_current.type != CssTokenType.colon) {
      final CssVariableDeclaration declaration = CssVariableDeclaration(
        at.start,
        variable.end,
        variable: variable,
      );
      declaration.addChild(variable);
      return declaration;
    }
    return _finishVariableDeclaration(variable, at.start);
  }

  /// Upstream LESS `_parseVariableDeclaration` with a lookup in the variable
  /// name: `_parseVariable(true)` ALSO runs `_addLookupChildren` (the
  /// `insideLookup` flag only prevents recursion), so `@map[a]: 1;` is a
  /// variable declaration. The port consumes the lookup chain (the tolerant
  /// AST does not keep lookup children) and commits only when a `:` follows;
  /// otherwise it restores and the at-keyword falls through to the
  /// unknown-at-rule handler (`@map[a] 1;`).
  CssVariableDeclaration? _parseLessLookupVariableDeclaration() {
    if (!_isLess || _current.type != CssTokenType.atKeyword) return null;
    final List<Object?> mark = _snapshotAll();
    final CssToken at = _advance();
    final List<CssNode> wrappers = <CssNode>[];
    if (!_parseLessLookupChildren(wrappers: wrappers)) {
      _restoreAll(mark);
      return null;
    }
    if (_current.type != CssTokenType.colon) {
      _restoreAll(mark);
      return null;
    }
    // Upstream `Variable` covers `@map[a` (through the lookup content, before
    // `]`) with the lookup wrapper child; the declaration itself includes `]`.
    final int variableEnd = wrappers.isEmpty ? at.end : wrappers.last.end;
    final CssVariable variable = CssVariable(
      at.start,
      variableEnd,
      text.substring(at.start, variableEnd),
    );
    for (final CssNode wrapper in wrappers) {
      variable.addChild(wrapper);
    }
    return _finishVariableDeclaration(variable, at.start);
  }

  CssVariableDeclaration _finishVariableDeclaration(
    CssVariable variable,
    int start,
  ) {
    final CssToken colon = _advance();
    CssDeclarations? detachedRuleSet;
    if (_isLess) {
      // Upstream LESS `_parseVariableDeclaration`:
      //   if (node.setValue(this._parseDetachedRuleSet())) {
      //     node.needsSemicolon = false;
      //   } else if (!node.setValue(this._parseExpr())) {
      //     return this.finish(node, VariableValueExpected, [], panic);
      //   }
      detachedRuleSet = _parseLessDetachedRuleSet();
    }
    CssValueExpression? value;
    if (detachedRuleSet == null &&
        !(_atEnd ||
            _current.type == CssTokenType.semicolon ||
            _current.type == CssTokenType.curlyR ||
            _current.type == CssTokenType.curlyL ||
            _current.type == CssTokenType.bang)) {
      value = _parseValue();
    }
    int? semicolonOffset;
    if (value == null && detachedRuleSet == null) {
      // Upstream `_parseVariableDeclaration`: missing value reports
      // `css-varvalueexpected` at the current token and finishes with
      // `resync([], [])`: `finish` passes `[]`, which is truthy, so the
      // resync loop has no stop tokens and consumes the rest of the document
      // to EOF. This is why `@x: ${foo}; a { color: red; }` reports only
      // `css-varvalueexpected` at `$` and why completion after the failed
      // `${...}` falls through to the empty stylesheet/current-word result
      // (no selector list). SCSS behaves the same.
      final CssToken errorToken = _current;
      while (!_atEnd) {
        _advance();
      }
      if (_declarationDepth > 0 && errorToken.type != CssTokenType.eof) {
        // Inside a declaration block upstream's missing-semicolon finish
        // (`_parseDeclarations` -> `finish(node, SemiColonExpected, ...)`)
        // marks `css-semicolonexpected` at the EOF token on the enclosing
        // `Declarations` node. `ParseErrorCollector` is pre-order, so that
        // block-level marker precedes this declaration's own
        // `css-varvalueexpected` marker; emit it first.
        _emitError(CssErrorCode.semiColonExpected, _current);
        _emitError(CssErrorCode.variableValueExpected, errorToken);
      } else {
        _emitError(CssErrorCode.variableValueExpected, errorToken);
      }
    }
    final List<CssPriority> flags = <CssPriority>[];
    int flagsEnd = 0;
    if (value != null || detachedRuleSet != null) {
      if (_isScss) {
        // Upstream SCSS `_parseVariableDeclaration`:
        //   while (peek(Exclamation)) {
        //     if (addChild(_tryParsePrio())) {}         // `!important`
        //     else {
        //       consumeToken();                        // `!`
        //       if (!peekRegExp(Ident, /^(default|global)$/))
        //         return finish(node, UnknownKeyword); // at current token
        //       consumeToken();
        //     }
        //   }
        while (_current.type == CssTokenType.bang) {
          final CssToken bang = _advance();
          if (_current.type == CssTokenType.ident &&
              _current.text.toLowerCase() == 'important') {
            final CssToken important = _advance();
            final CssPriority prio = CssPriority(bang.start, important.end);
            flags.add(prio);
            flagsEnd = important.end;
            continue;
          }
          if (_current.type == CssTokenType.ident &&
              (_current.text.toLowerCase() == 'default' ||
                  _current.text.toLowerCase() == 'global')) {
            flagsEnd = _advance().end;
            continue;
          }
          _emitError(CssErrorCode.unknownKeyword, _current);
          flagsEnd = _lastEnd;
          break;
        }
      } else if (_current.type == CssTokenType.bang) {
        // Upstream LESS `_parseVariableDeclaration`:
        // `node.addChild(this._parsePrio())` (non-try: a `!` without
        // `important` is consumed and yields no node).
        final CssPriority? prio = _parseValuePriority();
        if (prio != null) {
          flags.add(prio);
          flagsEnd = prio.end;
        } else {
          flagsEnd = _lastEnd;
        }
      }
    }
    if (_current.type == CssTokenType.semicolon) {
      semicolonOffset = _current.start;
    }
    int end = value?.end ?? detachedRuleSet?.end ?? colon.end;
    if (flagsEnd > end) end = flagsEnd;
    final CssVariableDeclaration declaration = CssVariableDeclaration(
      start,
      end,
      variable: variable,
      value: value,
      detachedRuleSet: detachedRuleSet,
      needsSemicolon: detachedRuleSet == null,
      colonOffset: colon.start,
      semicolonOffset: semicolonOffset,
    );
    declaration.addChild(variable);
    if (value != null) declaration.addChild(value);
    if (detachedRuleSet != null) declaration.addChild(detachedRuleSet);
    for (final CssPriority prio in flags) {
      declaration.addChild(prio);
    }
    return declaration;
  }

  /// Upstream LESS `_parseDetachedRuleSet`:
  ///   optional `#`/`.` + adjacent `(...)` anonymous-mixin parameter list,
  ///   then a required `{ ... }` block parsed with `_parseDetachedRuleSetBody`
  ///   (`_tryParseKeyframeSelector() || _parseRuleSetDeclaration()`).
  ///
  /// The port's declaration block parser (`_parseDeclarations(styleRuleBody:
  /// true)`) already mirrors the LESS `_parseRuleSetDeclaration` dispatch, so
  /// the body is parsed as a normal `CssDeclarations` node. Returns null
  /// (restoring the token/error state) when the anonymous parameter list or
  /// its `)` is missing; matching upstream, a successfully consumed anonymous
  /// parameter list followed by no `{` returns null without restoring.
  CssDeclarations? _parseLessDetachedRuleSet() {
    if (!_isLess) return null;
    final List<Object?> mark = _snapshotAll();
    if (_current.type == CssTokenType.dot ||
        _current.type == CssTokenType.hash ||
        (_current.type == CssTokenType.delimiter &&
            _current.text == '#')) {
      _advance();
      if (!_current.leadingWhitespace &&
          _current.type == CssTokenType.parenL) {
        _advance(); // `(`
        if (_current.type != CssTokenType.parenR) {
          if (_parseParameter(isScss: false) != null) {
            while (true) {
              if (_current.type == CssTokenType.comma ||
                  _current.type == CssTokenType.semicolon) {
                _advance();
                if (_current.type == CssTokenType.parenR) break;
                if (_parseParameter(isScss: false) == null) {
                  // Upstream `markError(node, IdentifierExpected, [],
                  // [ParenthesisR])` on the anonymous mixin node.
                  _emitError(CssErrorCode.identifierExpected, _current);
                  while (!_atEnd &&
                      _current.type != CssTokenType.parenR) {
                    _advance();
                  }
                  break;
                }
              } else {
                break;
              }
            }
          }
        }
        if (_current.type != CssTokenType.parenR) {
          _restoreAll(mark);
          return null;
        }
        _advance(); // `)`
      } else {
        _restoreAll(mark);
        return null;
      }
    }
    if (_current.type != CssTokenType.curlyL) return null;
    return _parseDeclarations(styleRuleBody: true);
  }

  CssVariable _parseScssVariableReference() {
    final CssToken dollar = _advance();
    final CssToken ident = _advance();
    return CssVariable(dollar.start, ident.end, '\$${ident.text}');
  }

  CssVariable _parseLessVariableReference() {
    final CssToken token = _advance();
    if (token.type == CssTokenType.atKeyword) {
      return CssVariable(token.start, token.end, token.text);
    }
    // `$` + ident property reference (`$prop`).
    final CssToken ident = _advance();
    return CssVariable(token.start, ident.end, '\$${ident.text}');
  }

  // -------------------------------------------------------------------------
  // SCSS interpolation / LESS interpolation.
  // -------------------------------------------------------------------------

  /// Parses an SCSS `#{ ... }` interpolation starting at the current token.
  /// An incomplete interpolation yields a node covering up to the last token
  /// consumed by the failed attempt (e.g. `#{`).
  CssInterpolation _parseScssInterpolation() {
    final CssToken hash = _advance();
    _advance(); // `{`
    final CssInterpolation node = CssInterpolation(hash.start, _lastEnd);
    final CssValueExpression? expr = _parseValue(stopAtCurlyR: true);
    if (expr != null) node.addChild(expr);
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.end = close.end;
    } else if (expr != null) {
      // Upstream `_parseInterpolation`: an expression parsed but the closing
      // `}` is missing reports `css-rcurlyexpected` at the current token
      // (`a { color: #{$c; }` -> at `;`); the declaration then accepts the
      // `;` normally.
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.end = _prevToken?.end ?? node.start;
    } else {
      // Upstream `_parseInterpolation`: when neither an expression nor a
      // nesting selector parses and the current token is not `}` it reports
      // `css-expressionexpected` there (`a { color: #{$}; }` -> at `$`). The
      // subsequent declarations-loop missing-semicolon marker lands on the
      // same token and is deduplicated (upstream `lastErrorToken`), and the
      // resync consumes the interpolation's `}` as its stop token, so the
      // outward cascade is the Stylesheet's stray-`}` rule error.
      _emitError(CssErrorCode.expressionExpected, _current);
      node.end = _prevToken?.end ?? node.start;
    }
    return node;
  }

  /// Value-position SCSS interpolation is wrapped in an `Identifier`
  /// (`Identifier > Interpolation > Expression`), matching upstream.
  CssIdentifier _parseScssValueInterpolation() {
    final int start = _current.start;
    final CssInterpolation interpolation = _parseScssInterpolation();
    final CssIdentifier identifier =
        CssIdentifier(start, interpolation.end, text.substring(start, interpolation.end));
    identifier.addChild(interpolation);
    return identifier;
  }

  /// Parses a LESS `@{name}` / `${name}` interpolation. Upstream creates a
  /// plain node (not an `Interpolation` instance) holding an `Identifier`;
  /// the wrapper is represented here as an `Identifier` node containing the
  /// name identifier.
  CssNode? _parseLessInterpolationNode() {
    if (!_isLess || !_isInterpolationStart()) return null;
    final CssToken prefix = _advance();
    _advance(); // `{`
    final String prefixText = prefix.type == CssTokenType.dollar ? '\$' : '@';
    int end = _lastEnd;
    CssIdentifier? name;
    if (_current.type == CssTokenType.ident) {
      final CssToken ident = _advance();
      name = CssIdentifier(ident.start, ident.end, ident.text);
      end = ident.end;
    }
    if (name == null) {
      // Upstream `_parseInterpolation`: `if (!node.addChild(this._parseIdent()))
      // return this.finish(node, IdentifierExpected)` — the marker lands on
      // the current token (`}` for `@{}`, `:` for `@{:`) and is deduplicated
      // when the same token is later reported as colon/left-curly expected.
      _emitError(CssErrorCode.identifierExpected, _current);
      return CssIdentifier(prefix.start, _lastEnd, prefixText);
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      end = close.end;
    } else {
      // Upstream `_parseInterpolation`: an identifier parsed but the closing
      // `}` is missing reports `css-rcurlyexpected` at the current token.
      _emitError(CssErrorCode.rightCurlyExpected, _current);
    }
    final CssIdentifier wrapper = CssIdentifier(
      prefix.start,
      end,
      text.substring(prefix.start, end),
    );
    wrapper.addChild(name);
    return wrapper;
  }

  // -------------------------------------------------------------------------
  // Mixins / functions.
  // -------------------------------------------------------------------------

  ({List<CssFunctionParameter> parameters, bool closed, bool hasParens})
  _parseParameters({
    required bool isScss,
    bool scssDeclaration = false,
  }) {
    final List<CssFunctionParameter> parameters = <CssFunctionParameter>[];
    if (_current.type != CssTokenType.parenL) {
      // No parameter list at all (e.g. `@mixin m { ... }`): not a missing
      // `)` — SCSS mixin parentheses are optional. `@function` requires the
      // `(`, reported separately by its caller.
      return (parameters: parameters, closed: true, hasParens: false);
    }
    _advance();
    while (!_atEnd && _current.type != CssTokenType.parenR) {
      final CssFunctionParameter? parameter = _parseParameter(isScss: isScss);
      if (parameter == null) break;
      parameters.add(parameter);
      if (_current.type == CssTokenType.comma ||
          (!isScss && _current.type == CssTokenType.semicolon)) {
        _advance();
        continue;
      }
      break;
    }
    if (_current.type == CssTokenType.parenR) {
      _advance();
      return (parameters: parameters, closed: true, hasParens: true);
    }
    if (scssDeclaration) {
      // Upstream SCSS `_parseFunctionDeclaration` / `_parseMixinDeclaration`:
      // `if (!accept(ParenthesisR)) return this.finish(node,
      // RightParenthesisExpected, [CurlyR])`. A parameter default does not
      // accept a priority suffix (`_parseParameterDeclaration` only parses
      // `_parseExpr(true)`), so `@function f($x: 1px !default)` reports
      // `css-rparentexpected` at `!` and the resync consumes the next `}`
      // (the function body's closing brace) — the body is never parsed.
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
      while (!_atEnd && _current.type != CssTokenType.curlyR) {
        _advance();
      }
      if (_current.type == CssTokenType.curlyR) _advance();
    }
    return (parameters: parameters, closed: false, hasParens: true);
  }

  CssFunctionParameter? _parseParameter({required bool isScss}) {
    final int start = _current.start;
    CssVariable? variable;
    String? name;
    if (isScss) {
      if (!_isScssVariableStart()) return null;
      variable = _parseScssVariableReference();
      name = variable.name;
    } else {
      if (_current.type == CssTokenType.atKeyword) {
        final CssToken token = _advance();
        variable = CssVariable(token.start, token.end, token.text);
        name = token.text;
      } else if (_current.type == CssTokenType.dollar &&
          _peek(1).type == CssTokenType.ident &&
          _peek(1).start == _current.end) {
        variable = _parseLessVariableReference();
        name = variable.name;
      } else if (_current.type == CssTokenType.dot &&
          _peek(1).type == CssTokenType.dot &&
          _peek(2).type == CssTokenType.dot) {
        // `...` varargs parameter.
        _advance();
        _advance();
        final CssToken last = _advance();
        return CssFunctionParameter(
          start,
          last.end,
          name: '...',
        );
      } else {
        return null;
      }
    }
    int end = variable.end;
    // SCSS rest parameter `$args...`.
    if (isScss &&
        _current.type == CssTokenType.dot &&
        _peek(1).type == CssTokenType.dot &&
        _peek(2).type == CssTokenType.dot &&
        _contiguous(_index) &&
        _peek(1).start == _peek(0).end &&
        _peek(2).start == _peek(1).end) {
      _advance();
      _advance();
      final CssToken dot = _advance();
      end = dot.end;
    }
    String? defaultValueText;
    CssNode? defaultNode;
    if (_current.type == CssTokenType.colon) {
      _advance();
      CssDeclarations? detached;
      if (!isScss) {
        // Upstream LESS `_parseMixinParameter`:
        // `node.setDefaultValue(this._parseDetachedRuleSet() || this._parseExpr(true))`
        // — parameter defaults may be detached rulesets (`.m(@x: { color: red; })`).
        detached = _parseLessDetachedRuleSet();
      }
      if (detached != null) {
        defaultValueText = text.substring(detached.start, detached.end);
        end = detached.end;
        defaultNode = detached;
      } else {
        final CssValueExpression? value = _parseValue(
          stopAtComma: true,
          stopAtParenR: true,
        );
        if (value != null) {
          defaultValueText = text.substring(value.start, value.end);
          end = value.end;
          defaultNode = value;
        } else {
          // Upstream `_parseParameterDeclaration`: missing default value
          // reports `css-varvalueexpected` at the current token.
          _emitError(CssErrorCode.variableValueExpected, _current);
        }
      }
    }
    final CssFunctionParameter parameter = CssFunctionParameter(
      start,
      end,
      name: name,
      variable: variable,
      defaultValueText: defaultValueText,
    );
    parameter.addChild(variable);
    // Upstream `FunctionParameter` carries the default value as an
    // `Expression` child (`$a: red` -> Expression -> BinaryExpression ->
    // Term -> Identifier, so document colors report `red`). The port keeps
    // the default subtree out of [children] (selection ranges inside defaults
    // stay as captured; completion sees the same node path) and exposes it
    // to document-color discovery through [colorOnlyChildren].
    if (defaultNode != null) parameter.colorOnlyChildren.add(defaultNode);
    return parameter;
  }

  CssNode? _parseMixinDeclaration({required bool isScss}) {
    final List<Object?> declarationMark = _snapshotAll();
    int start;
    CssIdentifier identifier;
    if (isScss) {
      final CssToken at = _advance();
      start = at.start;
      if (_current.type != CssTokenType.ident) {
        // Upstream `_parseMixinDeclaration`: identifier expected at the
        // current token, resync consuming through the next `}` / EOF.
        _emitError(CssErrorCode.identifierExpected, _current);
        _resyncToCurlyR();
        return null;
      }
      final CssToken name = _advance();
      identifier = CssIdentifier(name.start, name.end, name.text);
    } else {
      final CssToken token = _current;
      if (token.type == CssTokenType.dot) {
        _advance();
        if (_current.type != CssTokenType.ident) return null;
        final CssToken name = _advance();
        identifier = CssIdentifier(
          token.start,
          name.end,
          text.substring(token.start, name.end),
        );
        // Upstream LESS `.mixin` is an `Identifier` (`.mixin`) containing a
        // nested `Identifier` (`mixin`) child; selection ranges inside the
        // name therefore add the inner name range (`#mixin` hash forms are a
        // single Identifier upstream and get no inner child).
        identifier.addChild(CssIdentifier(name.start, name.end, name.text));
      } else if (token.type == CssTokenType.hash) {
        _advance();
        identifier = CssIdentifier(token.start, token.end, token.text);
      } else {
        return null;
      }
      start = token.start;
    }
    final ({List<CssFunctionParameter> parameters, bool closed, bool hasParens})
    parsed = _parseParameters(isScss: isScss, scssDeclaration: isScss);
    final List<CssFunctionParameter> parameters = parsed.parameters;
    CssDeclarations? declarations;
    final List<CssValueExpression> guardValues = <CssValueExpression>[];
    final List<CssNode> guardNodes = <CssNode>[];
    if (isScss) {
      if (!parsed.closed) {
        // Upstream `_parseMixinDeclaration` returned early from the
        // `RightParenthesisExpected` resync: no body and no extra
        // left-curly marker.
      } else {
        // Skip an optional guard-like tail up to the body.
        while (_current.type != CssTokenType.curlyL &&
            !_atEnd &&
            _current.type != CssTokenType.semicolon &&
            _current.type != CssTokenType.curlyR) {
          _advance();
        }
        if (_current.type == CssTokenType.curlyL) {
          declarations = _parseDeclarations(styleRuleBody: true);
        } else {
          // Upstream `_parseBody`: missing block reports `css-lcurlyexpected`
          // at the current token (`;`, EOF, ...).
          _emitError(CssErrorCode.leftCurlyExpected, _current);
        }
      }
    } else {
      if (!parsed.closed) {
        // Upstream LESS `_tryParseMixinDeclaration`: the parameter default
        // value uses `_parseExpr(true)` only, so a `!default` / `!important`
        // tail leaves `)` missing; the declaration attempt restores its mark
        // and returns null, and `_tryParseMixinReference` then reports
        // `css-rparentexpected` at `!` (the following `default) { ... }`
        // tokens are parsed by the Stylesheet as a recovery ruleset with
        // `css-lcurlyexpected` at `)`).
        _restoreAll(declarationMark);
        return null;
      }
      // Upstream `node.setGuard(this._parseGuard())`.
      if (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'when') {
        final CssNode? guard = _parseLessGuard(guardValues);
        if (guard != null) guardNodes.add(guard);
      }
      if (_current.type != CssTokenType.curlyL) {
        // Upstream `if (!this.peek(CurlyL)) { restoreAtMark(mark); return
        // null; }` — a guard with no block discards the declaration attempt
        // (and the guard's markers).
        _restoreAll(declarationMark);
        return null;
      }
      declarations = _parseDeclarations(styleRuleBody: true);
    }
    final int end = declarations?.end ??
        (_lastEnd > identifier.end ? _lastEnd : identifier.end);
    final CssMixinDeclaration node = CssMixinDeclaration(
      start,
      end,
      name: identifier.name,
      identifier: identifier,
      parameters: parameters,
      declarations: declarations,
    );
    node.addChild(identifier);
    _addParameterList(node, parameters, hasParens: parsed.hasParens);
    // Upstream `MixinDeclaration.children`: Identifier, Nodelist(parameters),
    // LessGuard, Declarations. The guard wrapper (`when (...)` > Nodelist >
    // GuardCondition > Expression) is part of the selection tree; its value
    // expressions are ordinary children, so document colors walk them too.
    for (final CssNode guard in guardNodes) {
      node.addChild(guard);
    }
    if (guardNodes.isEmpty) node.colorOnlyChildren.addAll(guardValues);
    if (declarations != null) node.addChild(declarations);
    return node;
  }

  /// Upstream LESS `_parseGuard` / `_parseGuardCondition`: consumes a
  /// `when (...)` guard (including `and` / comma chains and `not (...)`) and
  /// emits its markers. Returns the `LessGuard` node (with its `Nodelist` of
  /// `GuardCondition` children) when the current token is the `when` keyword,
  /// or `null` otherwise. A failed condition is finished at the current token
  /// with `css-conditionexpected` and keeps the guard node (no conditions).
  /// The parsed condition expressions are also appended to [conditions]
  /// (when given) for selector-level CSS guards, which stay color-only.
  CssNode? _parseLessGuard([List<CssValueExpression>? conditions]) {
    final List<CssValueExpression> out =
        conditions ?? <CssValueExpression>[];
    if (_current.type != CssTokenType.ident ||
        _current.text.toLowerCase() != 'when') {
      return null;
    }
    final CssToken when = _advance(); // `when`
    final List<CssNode> conditionNodes = <CssNode>[];
    CssNode? condition = _parseLessGuardCondition(out, conditionNodes);
    if (condition == null) {
      _emitError(CssErrorCode.conditionExpected, _current);
      return _buildLessGuard(when, conditionNodes);
    }
    while (true) {
      if (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'and') {
        _advance();
      } else if (_current.type == CssTokenType.comma) {
        _advance();
      } else {
        break;
      }
      condition = _parseLessGuardCondition(out, conditionNodes);
      if (condition == null) {
        _emitError(CssErrorCode.conditionExpected, _current);
        return _buildLessGuard(when, conditionNodes);
      }
    }
    return _buildLessGuard(when, conditionNodes);
  }

  /// Upstream `LessGuard` children: a `Nodelist` wrapping the conditions
  /// (`when (@a > 1)` -> guard `when (...)`, list `(@a > 1)`), each
  /// `GuardCondition` holding its optional value expression.
  CssNode _buildLessGuard(CssToken when, List<CssNode> conditionNodes) {
    final int guardEnd =
        conditionNodes.isNotEmpty
            ? laterEnd(conditionNodes.last.end, _lastEnd)
            : (_lastEnd > when.end ? _lastEnd : when.end);
    final CssNode guard = CssNode(
      CssNodeType.lessGuard,
      when.start,
      guardEnd,
    );
    final CssNode list =
        conditionNodes.isEmpty
            ? CssNode(CssNodeType.nodelist, -1, -1)
            : CssNode(
              CssNodeType.nodelist,
              conditionNodes.first.start,
              conditionNodes.last.end,
            );
    for (final CssNode condition in conditionNodes) {
      list.addChild(condition);
    }
    guard.addChild(list);
    return guard;
  }

  /// Upstream `_parseGuardCondition`: `not`? `(` `_parseExpr()`? `)`.
  /// `when ()` is valid (the `_parseExpr` failure is ignored inside the
  /// parentheses); a missing `)` reports `css-rparentexpected` at the current
  /// token (deduplicated with an operator's `css-termexpected` on the same
  /// token, e.g. `when (@x > {`). Returns the `GuardCondition` node, or null
  /// when the current token starts neither `not` nor `(`.
  CssNode? _parseLessGuardCondition(
    List<CssValueExpression> out,
    List<CssNode> nodes,
  ) {
    bool negated = false;
    int start = _current.start;
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'not') {
      start = _advance().start;
      negated = true;
    }
    if (_current.type != CssTokenType.parenL) {
      if (negated) {
        _emitError(CssErrorCode.leftParentExpected, _current);
        final CssNode condition = CssNode(
          CssNodeType.guardCondition,
          start,
          _lastEnd > start ? _lastEnd : start,
        );
        nodes.add(condition);
        return condition;
      }
      return null;
    }
    final CssToken open = _advance(); // `(`
    // `_parseExpr()`; the result is optional (`if (!node.addChild(...)) {
    // // empty (?) }`). `_parseValue` emits its own operator/term markers.
    final CssValueExpression? condition = _parseValue();
    final CssNode node = CssNode(
      CssNodeType.guardCondition,
      start,
      open.end,
    );
    if (condition != null) {
      out.add(condition);
      node.addChild(condition);
    }
    if (_current.type != CssTokenType.parenR) {
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
      node.end = _lastEnd > node.start ? _lastEnd : open.end;
      nodes.add(node);
      return node;
    }
    node.end = _advance().end; // `)`
    nodes.add(node);
    return node;
  }

  /// Upstream SCSS `_parseFunctionBodyDeclaration`: a `@function` body only
  /// parses variable declarations, `@return`, `@warn`/`@debug`/`@error` and
  /// control statements — plain CSS declarations are NOT parsed there. This
  /// matters for completion: `@function f() { $z: 1px; color: $|; }` falls
  /// through to the declarations handler with `$z` as its last child and
  /// proposes the property list.
  CssDeclarations _parseFunctionBodyDeclarations() {
    final CssToken open = _advance();
    final CssDeclarations node = CssDeclarations(
      start: open.start,
      end: open.end,
      innerStart: open.end,
      innerEnd: open.end,
    );
    // Upstream `_parseFunctionDeclaration` -> `_parseBody(node,
    // _parseFunctionBodyDeclaration)` -> `_parseDeclarations`: the body is an
    // ordinary declaration block whose statement parser only accepts variable
    // declarations, `@return`, `@warn`/`@debug`/`@error` and control
    // statements. A plain declaration (`color: red;`) yields no statement, so
    // the loop ends and `!accept(CurlyR)` finishes the block with
    // `css-rcurlyexpected` at that token and `resync([CurlyR, SemiColon])`.
    // The containing stylesheet then reports the leftover tokens (e.g. the
    // trailing `}` becomes `css-ruleorselectorexpected`), and because markers
    // are collected pre-order the Stylesheet marker precedes the function
    // body marker.
    while (true) {
      if (_atEnd) {
        _emitError(CssErrorCode.rightCurlyExpected, _current);
        node.innerEnd = text.length;
        node.end = text.length;
        return node;
      }
      if (_current.type == CssTokenType.curlyR) {
        final CssToken close = _advance();
        node.innerEnd = close.start;
        node.end = close.end;
        node.closed = true;
        return node;
      }
      final CssNode? child = _parseFunctionBodyStatement();
      if (child == null) {
        _emitError(CssErrorCode.rightCurlyExpected, _current);
        while (!_atEnd &&
            _current.type != CssTokenType.curlyR &&
            _current.type != CssTokenType.semicolon) {
          _advance();
        }
        if (!_atEnd) {
          final CssToken stop = _advance();
          node.innerEnd = stop.start;
          node.end = stop.end;
          if (stop.type == CssTokenType.curlyR) node.closed = true;
        } else {
          node.innerEnd = text.length;
          node.end = text.length;
        }
        return node;
      }
      node.addChild(child);
      final bool hadSemicolon = _current.type == CssTokenType.semicolon;
      if (!hadSemicolon && _current.type == CssTokenType.curlyR) break;
      _consumeSemicolons();
      if (!hadSemicolon && _needsSemicolonAfter(child)) {
        _emitError(CssErrorCode.semiColonExpected, _current);
        while (!_atEnd &&
            _current.type != CssTokenType.semicolon &&
            _current.type != CssTokenType.curlyR) {
          _advance();
        }
        if (!_atEnd) {
          final CssToken stop = _advance();
          node.innerEnd = stop.start;
          node.end = stop.end;
          if (stop.type == CssTokenType.curlyR) node.closed = true;
        } else {
          node.innerEnd = text.length;
          node.end = text.length;
        }
        return node;
      }
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.innerEnd = text.length;
      node.end = text.length;
    }
    return node;
  }

  /// Upstream `_parseFunctionBodyDeclaration`: variable declarations,
  /// `@return`, `@warn`/`@debug`/`@error` and `@if`/`@for`/`@each`/`@while`
  /// only. Everything else returns null (the caller reports the missing `}`).
  CssNode? _parseFunctionBodyStatement() {
    if (_current.type == CssTokenType.atKeyword) {
      final String lower = _current.text.substring(1).toLowerCase();
      switch (lower) {
        case 'return':
          // Upstream `_parseReturnStatement`: expression required; the
          // trailing `;` is left for the declarations loop (unlike the
          // tolerant generic at-rule scanner, which would swallow it and
          // change the missing-`}` / missing-`;` recovery).
          final CssToken at = _advance();
          final CssValueExpression? value = _parseValue();
          if (value == null) {
            _emitError(CssErrorCode.expressionExpected, _current);
          }
          final CssAtRule returned = CssAtRule(
            start: at.start,
            end: value?.end ?? at.end,
            name: at.text.substring(1),
            lowerName: 'return',
            kind: CssAtRuleKind.other,
          );
          if (value != null) returned.addChild(value);
          return returned;
        case 'warn':
        case 'debug':
        case 'error': {
          // Upstream `_parseWarnAndDebug`: expression is optional, `;` is
          // left to the declarations loop.
          final CssToken at = _advance();
          final CssValueExpression? value = _parseValue();
          final CssAtRule debug = CssAtRule(
            start: at.start,
            end: value?.end ?? at.end,
            name: at.text.substring(1),
            lowerName: lower,
            kind: CssAtRuleKind.other,
          );
          if (value != null) debug.addChild(value);
          return debug;
        }
        case 'if':
        case 'for':
        case 'each':
        case 'while': {
          final bool saved = _inScssFunctionBody;
          _inScssFunctionBody = true;
          try {
            return _parseScssAtStatement(topLevel: false);
          } finally {
            _inScssFunctionBody = saved;
          }
        }
        default:
          return null;
      }
    }
    if (_isScssVariableStart()) return _parseScssVariableDeclaration();
    return null;
  }

  CssNode? _parseScssFunctionDeclaration() {
    final CssToken at = _advance();
    if (_current.type != CssTokenType.ident) {
      _emitError(CssErrorCode.identifierExpected, _current);
      _resyncToCurlyR();
      return null;
    }
    final CssToken name = _advance();
    final CssIdentifier identifier =
        CssIdentifier(name.start, name.end, name.text);
    if (_current.type != CssTokenType.parenL) {
      // Upstream `_parseFunctionDeclaration`: `(` expected after the name.
      _emitError(CssErrorCode.leftParentExpected, _current);
    }
    final ({List<CssFunctionParameter> parameters, bool closed, bool hasParens})
    parsed = _parseParameters(isScss: true, scssDeclaration: true);
    final List<CssFunctionParameter> parameters = parsed.parameters;
    CssDeclarations? declarations;
    if (parsed.closed) {
      while (_current.type != CssTokenType.curlyL &&
          !_atEnd &&
          _current.type != CssTokenType.semicolon &&
          _current.type != CssTokenType.curlyR) {
        _advance();
      }
      if (_current.type == CssTokenType.curlyL) {
        declarations = _parseFunctionBodyDeclarations();
      } else {
        _emitError(CssErrorCode.leftCurlyExpected, _current);
      }
    }
    final int end = declarations?.end ??
        (_lastEnd > identifier.end ? _lastEnd : identifier.end);
    final CssFunctionDeclaration node = CssFunctionDeclaration(
      at.start,
      end,
      name: name.text,
      identifier: identifier,
      parameters: parameters,
      declarations: declarations,
    );
    node.addChild(identifier);
    _addParameterList(node, parameters, hasParens: parsed.hasParens);
    if (declarations != null) node.addChild(declarations);
    return node;
  }

  CssNode? _parseScssMixinReference() {
    final CssToken at = _advance(); // `@include`
    if (_current.type != CssTokenType.ident) {
      // Upstream `_parseMixinReference`: `finish(node, IdentifierExpected,
      // [CurlyR])` — `css-identifierexpected` at the current token and
      // `resync([CurlyR])`, which consumes the first `}` (or runs to EOF;
      // a `;` is not a stop token). `@include | }` still has the cursor
      // inside the MixinReference node and proposes the mixins.
      return _finishScssMixinReferenceMissingName(
        start: at.start,
        errorToken: _current,
        fallbackEnd: at.end,
      );
    }
    final CssToken name = _advance();
    CssIdentifier identifier = CssIdentifier(name.start, name.end, name.text);
    int referenceEnd = identifier.end;
    CssNode? moduleNode;
    // Module accessor `module.mixin`: the first identifier becomes the Module
    // identifier (dropped from completion), the second is the reference's
    // identifier. Upstream requires no whitespace before or after the dot;
    // an adjacent dot with no adjacent ident is a failed `_parseIdent` ->
    // `css-identifierexpected` with a resync to the next `}` (or EOF), so the
    // dot is still inside the MixinReference and `@include m.|` proposes the
    // in-scope mixins replacing `m.`.
    if (_current.type == CssTokenType.dot && !_current.leadingWhitespace) {
      final CssToken dot = _advance();
      referenceEnd = dot.end;
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        final CssToken second = _advance();
        final CssIdentifier moduleIdentifier = identifier;
        identifier = CssIdentifier(second.start, second.end, second.text);
        referenceEnd = second.end;
        // Upstream builds the `Module` wrapper *after* consuming the second
        // identifier, so `create(nodes.Module)` captures the current token
        // (the opening `(`, `using`, `{`, `;` or EOF) as its range; the first
        // identifier is its child. Selection at that token sees the Module
        // node, which is why the port models this upstream quirk.
        final CssToken afterSecond = _current;
        moduleNode = CssNode(
          CssNodeType.module,
          afterSecond.start,
          afterSecond.end,
        );
        moduleNode.addChild(moduleIdentifier);
      } else if (!_current.leadingWhitespace) {
        // Upstream `finish(node, IdentifierExpected, [CurlyR])` after the
        // module accessor's second identifier fails: the node identifier is
        // still the first (module) ident, the error is at the current token
        // and the resync consumes the first `}`.
        return _finishScssMixinReferenceMissingName(
          start: at.start,
          errorToken: _current,
          fallbackEnd: laterEnd(at.end, referenceEnd),
          identifier: identifier,
        );
      }
      // Whitespace after the dot: the module branch is skipped without an
      // error and the reference finishes at the dot (upstream `finish(node)`
      // uses the previous token).
    }
    if (_current.type != CssTokenType.parenL) {
      // Upstream: `if (peekIdent('using') || peek(CurlyL)) setContent(...)`.
      final CssMixinContentDeclaration? content =
          _isScssContentStart() ? _parseScssMixinContentDeclaration() : null;
      final CssMixinReference ref = CssMixinReference(
        at.start,
        content?.end ?? referenceEnd,
        name: identifier.name,
        identifier: identifier,
      );
      ref.addChild(identifier);
      if (moduleNode != null) ref.addChild(moduleNode);
      if (content != null) ref.addChild(content);
      return ref;
    }
    final CssToken open = _advance();
    final CssArguments arguments = CssArguments(open.end, open.end);
    bool ok = true;
    if (_current.type != CssTokenType.parenR) {
      while (true) {
        final CssFunctionArgument? argument = _parseMixinArgument();
        if (argument == null) {
          ok = false;
          break;
        }
        arguments.addChild(argument);
        if (_current.type == CssTokenType.comma) {
          _advance();
          if (_current.type == CssTokenType.parenR) break;
          continue;
        }
        break;
      }
    }
    if (!ok || _current.type != CssTokenType.parenR) {
      // Upstream `_parseMixinReference`: an argument that fails after a comma
      // returns `finish(node, ExpressionExpected)` at the current token; a
      // missing `)` otherwise returns `finish(node, RightParenthesisExpected)`
      // there (no resync). The node keeps the arguments parsed so far.
      _emitError(
        ok
            ? CssErrorCode.rightParenthesisExpected
            : CssErrorCode.expressionExpected,
        _current,
      );
      return CssMixinReference(
        at.start,
        _prevToken?.end ?? open.end,
        name: identifier.name,
        identifier: identifier,
      );
    }
    final CssToken close = _advance();
    arguments.end = close.start;
    final CssMixinContentDeclaration? content =
        _isScssContentStart() ? _parseScssMixinContentDeclaration() : null;
    final CssMixinReference ref = CssMixinReference(
      at.start,
      content?.end ?? close.end,
      name: identifier.name,
      identifier: identifier,
      arguments: arguments,
    );
    ref.addChild(identifier);
    if (moduleNode != null) ref.addChild(moduleNode);
    ref.addChild(arguments);
    if (arguments.children.isEmpty) {
      // Upstream `getArguments()` attaches an empty `Nodelist` (-1/-1) after
      // the identifier when `@include foo()` parses no arguments; it shadows
      // the identifier in `findChildAtOffset` like the LESS reference.
      ref.addChild(CssNode(CssNodeType.nodelist, -1, -1));
    }
    if (content != null) ref.addChild(content);
    return ref;
  }

  /// Shared tail for upstream `finish(node, IdentifierExpected, [CurlyR])` in
  /// `_parseMixinReference` (missing mixin name, or missing identifier after
  /// the module-accessor dot).
  ///
  /// The error is emitted at [errorToken] and the resync consumes tokens up
  /// to and including the first `}` (or runs to EOF) — `;` is not a stop
  /// token. Inside a declaration block (`_declarationDepth > 0`) the parent
  /// `Declarations` node then reports `css-semicolonexpected` at the token
  /// after that `}` (unless it is another `}` or a `;`). Upstream markers are
  /// collected pre-order, so the block-level `css-semicolonexpected` is
  /// emitted before this node's `css-identifierexpected`; pre-emptively
  /// emitting it here also lets the declarations loop deduplicate it.
  CssMixinReference _finishScssMixinReferenceMissingName({
    required int start,
    required CssToken errorToken,
    required int fallbackEnd,
    CssIdentifier? identifier,
  }) {
    int target = _index;
    while (target < _tokens.length) {
      final CssTokenType type = _tokens[target].type;
      if (type == CssTokenType.curlyR || type == CssTokenType.eof) break;
      target++;
    }
    final bool consumesCurly = target < _tokens.length &&
        _tokens[target].type == CssTokenType.curlyR;
    final CssToken after = target + 1 < _tokens.length
        ? _tokens[target + 1]
        : _tokens.last;
    if (_declarationDepth > 0 &&
        consumesCurly &&
        after.type != CssTokenType.curlyR &&
        after.type != CssTokenType.semicolon) {
      _emitError(CssErrorCode.semiColonExpected, after);
    }
    _emitError(CssErrorCode.identifierExpected, errorToken);
    int end = fallbackEnd;
    while (!_atEnd) {
      final CssToken token = _advance();
      end = token.end;
      if (token.type == CssTokenType.curlyR) break;
    }
    return CssMixinReference(
      start,
      laterEnd(fallbackEnd, end),
      name: identifier?.name ?? '',
      identifier: identifier,
    );
  }

  /// Upstream `_parseMixinReference` tail: `using (...)` or a bare `{ ... }`
  /// block after `@include name(args)`.
  bool _isScssContentStart() =>
      _current.type == CssTokenType.curlyL ||
      (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'using');

  /// Upstream `_parseMixinContentDeclaration`: optional `using (...)` with
  /// `FunctionParameter`s (the same grammar as mixin/function parameters),
  /// then an optional `{ ... }` body parsed as declarations.
  CssMixinContentDeclaration _parseScssMixinContentDeclaration() {
    final int start = _current.start;
    bool hasUsing = false;
    bool hasUsingParens = false;
    List<CssFunctionParameter> parameters = const <CssFunctionParameter>[];
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'using') {
      hasUsing = true;
      _advance();
      if (_current.type != CssTokenType.parenL) {
        // Upstream `finish(node, LeftParenthesisExpected, [CurlyL])`.
        _emitError(CssErrorCode.leftParentExpected, _current);
        return CssMixinContentDeclaration(
          start,
          _lastEnd > start ? _lastEnd : start,
          hasUsing: hasUsing,
        );
      }
      hasUsingParens = true;
      parameters = _parseParameters(isScss: true).parameters;
    }
    CssDeclarations? declarations;
    if (_current.type == CssTokenType.curlyL) {
      declarations = _parseDeclarations(styleRuleBody: true);
    }
    final int end = declarations?.end ?? (_lastEnd > start ? _lastEnd : start);
    final CssMixinContentDeclaration content = CssMixinContentDeclaration(
      start,
      end,
      parameters: parameters,
      declarations: declarations,
      hasUsing: hasUsing,
    );
    _addParameterList(content, parameters, hasParens: hasUsingParens);
    if (declarations != null) content.addChild(declarations);
    return content;
  }

  /// Adds the upstream `Nodelist` wrapper around a non-empty parameter list.
  ///
  /// Upstream `getParameters()` attaches a `Nodelist` (`offset`/`length` stay
  /// -1 until the first parameter is added) to the declaration node; its
  /// range is the first parameter's start through the last parameter's end
  /// (the parentheses and comma/semicolon separators are not included). The
  /// selection chain for positions in or next to the parameters therefore
  /// contains the list step (`@mixin foo($a, $b: 2px)` -> `$a, $b: 2px`).
  /// An empty `()` list keeps the upstream -1/-1 (invisible) Nodelist, so no
  /// node is added here.
  void _addParameterList(
    CssNode parent,
    List<CssFunctionParameter> parameters, {
    bool hasParens = false,
  }) {
    if (parameters.isEmpty) {
      // Upstream `getParameters()` attaches an empty `Nodelist` (offset/
      // length stay -1) as soon as a `(` was accepted. That invisible wrapper
      // still takes part in `findChildAtOffset`: as the last child before the
      // body it shadows the identifier for offset-based selection ranges
      // (`.mixin() { ... }` selects the declaration, not the name). A mixin
      // declaration written without parentheses never calls `getParameters()`
      // upstream, so nothing is added then (`hasParens` false).
      if (hasParens) {
        parent.addChild(CssNode(CssNodeType.nodelist, -1, -1));
      }
      return;
    }
    final CssNode list = CssNode(
      CssNodeType.nodelist,
      parameters.first.start,
      parameters.last.end,
    );
    for (final CssFunctionParameter parameter in parameters) {
      list.addChild(parameter);
    }
    parent.addChild(list);
  }

  CssFunctionArgument? _parseMixinArgument() {
    if (_isLess) return _parseLessMixinArgument();
    final CssValueExpression? expression = _parseValue(
      stopAtComma: true,
      stopAtParenR: true,
    );
    if (expression == null) return null;
    int end = expression.end;
    // Named argument `$name: value`: the colon is part of the argument.
    CssValueExpression? namedValue;
    if (_current.type == CssTokenType.colon) {
      _advance();
      final CssValueExpression? value = _parseValue(
        stopAtComma: true,
        stopAtParenR: true,
      );
      if (value != null) {
        end = value.end;
        namedValue = value;
      }
    }
    // Upstream SCSS `_parseFunctionArgument`: after the expression,
    // `accept(Ellipsis)` then `node.addChild(this._parsePrio())` — a non-try
    // priority parse that CONSUMES a `!` even when the following ident is not
    // `important` (`!default` / `!global` / `!foo` in `@include m($x: 1px
    // !default)`). The parent then reports `css-rparentexpected` at the
    // token after `!`. LESS `_parseMixinArgument` has no priority suffix
    // (`_parseDetachedRuleSet() || _parseExpr(true)` only), so `!important` /
    // `!default` there end the argument and the missing `)` is reported at
    // `!`.
    final CssPriority? priority = _isScss ? _parseValuePriority() : null;
    if (priority != null) end = laterEnd(end, priority.end);
    final CssFunctionArgument argument =
        CssFunctionArgument(expression.start, end);
    argument.addChild(expression);
    if (priority != null) argument.addChild(priority);
    // Upstream `FunctionArgument` keeps the named value as an `Expression`
    // child (`@include foo($a: green)` -> Expression(green) + Variable($a)),
    // so document colors report `green`. The port keeps the value subtree on
    // the side (out of [children]) for document-color discovery only.
    if (namedValue != null) argument.colorOnlyChildren.add(namedValue);
    return argument;
  }

  /// Upstream LESS `_parseMixinArgument`:
  ///   `[variableName ':'] (detached ruleset | expression)`.
  /// `_parseVariable()` only consumes a value-position variable; its colon
  /// (if any) is accepted before the value. The value tries
  /// `_parseDetachedRuleSet() || _parseExpr(true)` (no priority suffix — so
  /// `!important` / `!default` leaves the argument at the expression end and
  /// the parent mixin reference reports `css-rparentexpected` at `!`).
  CssFunctionArgument? _parseLessMixinArgument() {
    final List<Object?> pos = _snapshotAll();
    CssVariable? identifier;
    if (_current.type == CssTokenType.atKeyword ||
        (_current.type == CssTokenType.dollar &&
            _peek(1).type == CssTokenType.ident &&
            _peek(1).start == _current.end)) {
      final List<Object?> variableMark = _markState();
      final CssVariable variable = _parseLessVariableReference();
      if (_current.type == CssTokenType.colon) {
        _advance();
        identifier = variable;
      } else {
        _restoreState(variableMark);
      }
    }
    CssDeclarations? detached;
    CssValueExpression? expression;
    detached = _parseLessDetachedRuleSet();
    if (detached == null) {
      expression = _parseValue(stopAtComma: true, stopAtParenR: true);
    }
    if (detached == null && expression == null) {
      _restoreAll(pos);
      return null;
    }
    final int start =
        identifier?.start ?? detached?.start ?? expression!.start;
    final int end = detached?.end ?? expression!.end;
    final CssFunctionArgument argument = CssFunctionArgument(start, end);
    if (identifier != null) argument.addChild(identifier);
    if (detached != null) {
      argument.addChild(detached);
    } else {
      argument.addChild(expression!);
    }
    return argument;
  }

  CssNode? _tryParseLessMixinReference() {
    if (!_isLess) return null;
    final List<Object?> mark = _markState();
    CssIdentifier? identifier;
    final CssToken token = _current;
    if (token.type == CssTokenType.dot) {
      _advance();
      if (_current.type != CssTokenType.ident) {
        _restoreState(mark);
        return null;
      }
      final CssToken name = _advance();
      identifier = CssIdentifier(
        token.start,
        name.end,
        text.substring(token.start, name.end),
      );
      identifier.addChild(CssIdentifier(name.start, name.end, name.text));
    } else if (token.type == CssTokenType.hash) {
      _advance();
      identifier = CssIdentifier(token.start, token.end, token.text);
    } else {
      return null;
    }
    // Namespace chain (`#ns > .mixin` / `#ns.mixin`). Upstream's
    // `MixinReference` spans the whole chain and keeps the namespace
    // identifiers in a `Nodelist` child before the argument list.
    final List<CssIdentifier> namespaceIdentifiers = <CssIdentifier>[];
    while (_current.type == CssTokenType.combinator &&
        _current.text == '>') {
      final List<Object?> namespaceMark = _markState();
      _advance();
      CssIdentifier? next;
      if (_current.type == CssTokenType.dot) {
        final CssToken dot = _advance();
        if (_current.type == CssTokenType.ident) {
          final CssToken ident = _advance();
          next = CssIdentifier(
            dot.start,
            ident.end,
            text.substring(dot.start, ident.end),
          );
          next.addChild(CssIdentifier(ident.start, ident.end, ident.text));
        }
      } else if (_current.type == CssTokenType.hash) {
        final CssToken hash = _advance();
        next = CssIdentifier(hash.start, hash.end, hash.text);
      }
      if (next == null) {
        _restoreState(namespaceMark);
        break;
      }
      namespaceIdentifiers.add(identifier!);
      identifier = next;
    }
    final CssIdentifier? resolved = identifier;
    if (resolved == null) {
      _restoreState(mark);
      return null;
    }
    final int referenceStart =
        namespaceIdentifiers.isEmpty
            ? resolved.start
            : namespaceIdentifiers.first.start;
    void addNamespaceChildren(CssMixinReference ref) {
      // Upstream `getNamespaces()` is a `Nodelist` whose range covers the
      // namespace identifiers; each namespace `Identifier` is its child.
      for (final CssIdentifier namespace in namespaceIdentifiers) {
        final CssNode list = CssNode(
          CssNodeType.nodelist,
          namespace.start,
          namespace.end,
        );
        list.addChild(namespace);
        ref.addChild(list);
      }
    }
    if (_current.type == CssTokenType.parenL) {
      final CssToken open = _advance();
      final CssArguments list = CssArguments(open.end, open.end);
      bool argFailedAfterSeparator = false;
      if (_current.type != CssTokenType.parenR) {
        while (true) {
          final CssFunctionArgument? argument = _parseMixinArgument();
          if (argument == null) {
            if (list.children.isNotEmpty) argFailedAfterSeparator = true;
            break;
          }
          list.addChild(argument);
          if (_current.type == CssTokenType.comma ||
              _current.type == CssTokenType.semicolon) {
            _advance();
            if (_current.type == CssTokenType.parenR) break;
            continue;
          }
          break;
        }
      }
      if (argFailedAfterSeparator ||
          _current.type != CssTokenType.parenR) {
        // Upstream `_tryParseMixinReference`: a first argument that cannot be
        // parsed leaves the missing `)` -> `css-rparentexpected` at the
        // current token; an argument failing after a comma/semicolon returns
        // `finish(node, ExpressionExpected)` there. No resync, and the node
        // keeps the identifier and arguments parsed so far (so the Stylesheet
        // can recover from the current token, e.g. `!` in
        // `.m(@x: 1px !default) { }`).
        _emitError(
          argFailedAfterSeparator
              ? CssErrorCode.expressionExpected
              : CssErrorCode.rightParenthesisExpected,
          _current,
        );
        final CssMixinReference failed = CssMixinReference(
          referenceStart,
          _prevToken?.end ?? open.end,
          name: resolved.name,
          identifier: resolved,
          arguments: list,
          namespaces: namespaceIdentifiers,
        );
        failed.addChild(resolved);
        addNamespaceChildren(failed);
        if (list.children.isNotEmpty) failed.addChild(list);
        return failed;
      }
      final CssToken close = _advance();
      list.end = close.start;
      final CssMixinReference ref = CssMixinReference(
        referenceStart,
        close.end,
        name: resolved.name,
        identifier: resolved,
        arguments: list,
        namespaces: namespaceIdentifiers,
      );
      ref.addChild(resolved);
      addNamespaceChildren(ref);
      ref.addChild(list);
      if (list.children.isEmpty) {
        // Upstream's empty argument `Nodelist` keeps offset/length -1 and,
        // as the reference's last child, shadows the identifier and namespace
        // children in `findChildAtOffset`: selection at every offset inside
        // `#ns > .mixin()` is the MixinReference range itself.
        ref.addChild(CssNode(CssNodeType.nodelist, -1, -1));
      }
      return ref;
    }
    // No arguments: only valid when followed by `;`, `}` or EOF.
    if (!(_atEnd ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR)) {
      _restoreState(mark);
      return null;
    }
    final CssMixinReference ref = CssMixinReference(
      referenceStart,
      resolved.end,
      name: resolved.name,
      identifier: resolved,
      namespaces: namespaceIdentifiers,
    );
    ref.addChild(resolved);
    addNamespaceChildren(ref);
    return ref;
  }

  CssNode? _parseExtendsReference() {
    final CssToken at = _advance(); // `@extend`
    int end = at.end;
    final List<CssToken> tail = <CssToken>[];
    // Parse the selector-ish tail up to `;`/`}`/EOF.
    while (!_atEnd &&
        _current.type != CssTokenType.semicolon &&
        _current.type != CssTokenType.curlyR &&
        _current.type != CssTokenType.curlyL) {
      tail.add(_current);
      end = _advance().end;
    }
    final int nodeEnd = laterEnd(at.end, end);
    final CssExtendsReference reference =
        CssExtendsReference(at.start, nodeEnd);
    // Upstream `_parseExtends`: `selectors.addChild(_parseSimpleSelector())`
    // for every comma separated target (a `Nodelist` with `-1` offsets wraps
    // them but does not participate in `findChildAtOffset`). The port keeps a
    // child node per target so selection inside `%base` / `.blue` includes the
    // target step; `!optional` is excluded.
    final List<CssToken> currentTarget = <CssToken>[];
    void addTarget() {
      if (currentTarget.isEmpty) return;
      int targetEnd = currentTarget.last.end;
      // Drop the `!optional` suffix from the target span.
      for (int i = 0; i < currentTarget.length; i++) {
        if (currentTarget[i].type == CssTokenType.bang) {
          targetEnd = i == 0 ? currentTarget.first.start : currentTarget[i - 1].end;
          break;
        }
      }
      if (targetEnd > currentTarget.first.start) {
        reference.addChild(
          CssNode(CssNodeType.tagSelector, currentTarget.first.start, targetEnd),
        );
      }
      currentTarget.clear();
    }

    for (final CssToken token in tail) {
      if (token.type == CssTokenType.comma) {
        addTarget();
      } else {
        currentTarget.add(token);
      }
    }
    addTarget();
    return reference;
  }

  int laterEnd(int a, int b) => a > b ? a : b;

  // -------------------------------------------------------------------------
  // Values / expressions.
  // -------------------------------------------------------------------------

  /// Upstream `_parsePrio`: `!important` attached to a declaration or LESS
  /// variable value. Non-try semantics: a `!` not followed by `important` is
  /// still consumed and yields null (the caller then continues at the next
  /// token, so `a { color: red !foo; }` reports the semicolon error at `foo`).
  CssPriority? _parseValuePriority() {
    if (_current.type != CssTokenType.bang) return null;
    final CssToken bang = _advance();
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'important') {
      final CssToken important = _advance();
      return CssPriority(bang.start, important.end);
    }
    return null;
  }

  CssValueExpression? _parseValue({
    bool stopAtParenR = false,
    bool stopAtCurlyR = false,
    bool stopAtComma = false,
  }) {
    // Upstream `_parseExpr(stopOnComma)`:
    //   Expression := BinaryExpr ( ','? BinaryExpr )*
    // The comma is optional before each following binary expression; when
    // `stopAtComma` is set (mixin arguments / parameter defaults / module
    // config) the expression returns before consuming it. `)` and `}` cannot
    // start a term, so `stopAtParenR` / `stopAtCurlyR` stop the expression
    // naturally (the flags stay in the signature for the callers).
    final int start = _current.start;
    final CssValueExpression expression = CssValueExpression(start, start);
    if (!_parseValueExpressionInto(expression, stopAtComma: stopAtComma)) {
      return null;
    }
    expression.end = _lastEnd > expression.start ? _lastEnd : expression.start;
    return expression;
  }

  /// Upstream `_parseExpr`: one or more `_parseBinaryExpr`s with optional
  /// commas between them. Returns false when the first binary expression
  /// cannot be parsed (the caller then reports a missing value/expression).
  bool _parseValueExpressionInto(
    CssValueExpression expression, {
    required bool stopAtComma,
  }) {
    if (!_parseValueBinaryExprInto(expression)) return false;
    while (!_atEnd) {
      if (_current.type == CssTokenType.comma) {
        if (stopAtComma) break;
        // Upstream `_parseExpr` accepts the comma between binary expressions
        // without attaching a node (comma-separated values are separate
        // `BinaryExpression` children of the `Expression`).
        _advance();
      }
      if (!_parseValueBinaryExprInto(expression)) break;
    }
    return true;
  }

  /// Upstream `_parseBinaryExpr`: `Term (Operator Term)*`. Without an
  /// operator the binary expression ends after the left term, so a token
  /// that cannot start a term (`.`, `:`, an SCSS at-keyword, a bare `&` in
  /// LESS, ...) simply ends the value. With an operator but no right term
  /// the expression finishes with `css-termexpected` at the current token
  /// and does not consume it.
  bool _parseValueBinaryExprInto(CssValueExpression expression) {
    if (!_parseValueTermInto(expression)) return false;
    final int operatorStart = _current.start;
    if (!_parseValueOperator()) return true;
    expression.addChild(
      CssTerm(
        start: operatorStart,
        end: _lastEnd,
        value: text.substring(operatorStart, _lastEnd),
        kind: CssTermKind.other,
      ),
    );
    if (!_parseValueTermInto(expression)) {
      _emitError(CssErrorCode.termExpected, _current);
      return true;
    }
    while (true) {
      final int nextOperatorStart = _current.start;
      if (!_parseValueOperator()) break;
      expression.addChild(
        CssTerm(
          start: nextOperatorStart,
          end: _lastEnd,
          value: text.substring(nextOperatorStart, _lastEnd),
          kind: CssTermKind.other,
        ),
      );
      if (!_parseValueTermInto(expression)) {
        _emitError(CssErrorCode.termExpected, _current);
        break;
      }
    }
    return true;
  }

  /// Upstream `_parseTerm`: one optional unary `+`/`-` followed by a term
  /// expression. Like upstream, a consumed unary operator is not restored
  /// when the term expression fails.
  bool _parseValueTermInto(CssValueExpression expression) {
    if (_current.type == CssTokenType.combinator && _current.text == '+') {
      final CssToken plus = _advance();
      expression.addChild(
        CssTerm(
          start: plus.start,
          end: plus.end,
          value: plus.text,
          kind: CssTermKind.other,
        ),
      );
    } else if (_current.type == CssTokenType.delimiter &&
        _current.text == '-') {
      final CssToken minus = _advance();
      expression.addChild(
        CssTerm(
          start: minus.start,
          end: minus.end,
          value: minus.text,
          kind: CssTermKind.other,
        ),
      );
    } else if (_isScss &&
        _current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'not') {
      // Upstream SCSS `_parseUnaryOperator` also accepts the `not` keyword: it
      // is consumed as the term's operator and, like `+`/`-`, is NOT restored
      // when no term expression follows (`@if not { }` -> expression expected
      // at `{`; `a { color: not; }` -> property value expected at `;`).
      final CssToken notToken = _advance();
      expression.addChild(
        CssTerm(
          start: notToken.start,
          end: notToken.end,
          value: notToken.text,
          kind: CssTermKind.identifier,
        ),
      );
    }
    return _parseValueTermExpressionInto(expression);
  }

  /// Upstream `_parseTermExpression` (base + SCSS / LESS overrides):
  ///
  ///   SCSS:  ModuleMember | Variable | NestingSelector | base
  ///   LESS:  Variable | Escaped | base | MixinReference
  ///   base:  URILiteral | UnicodeRange | Function | Ident | StringLiteral
  ///          | Numeric | HexColor | Operation | NamedLine
  ///
  /// `url(...)` / ident functions are handled by [_parseFunction] (which
  /// already implements the URI raw-argument mode). SCSS nested rules,
  /// at-keywords and LESS `.class`/`&` selectors are not terms, so a
  /// declaration value stops before them and `_parseDeclarations` reports
  /// the upstream `css-semicolonexpected` at that selector/at-keyword.
  bool _parseValueTermExpressionInto(CssValueExpression expression) {
    if (_isScss) {
      if (_parseScssModuleMemberTerm(expression)) return true;
      if (_isScssVariableStart()) {
        expression.addChild(_parseScssVariableReference());
        return true;
      }
      if (_current.type == CssTokenType.ampersand) {
        _parseScssNestingSelectorTerm(expression);
        return true;
      }
    } else if (_isLess) {
      if (_parseLessVariableTerm(expression)) return true;
      if (_current.type == CssTokenType.escapedJavaScript ||
          _current.type == CssTokenType.badEscapedJavaScript) {
        // Upstream LESS `_parseEscaped`: a backtick literal is an
        // EscapedValue term (both `EscapedJavaScript` and the unclosed
        // `BadEscapedJavaScript` token are accepted here).
        final CssToken escaped = _advance();
        expression.addChild(
          CssTerm(
            start: escaped.start,
            end: escaped.end,
            value: escaped.text,
            kind: CssTermKind.other,
          ),
        );
        return true;
      }
      if (_current.type == CssTokenType.combinator &&
          _current.text == '~') {
        return _parseLessEscapedTerm(expression);
      }
    }
    if (_isScss && _isInterpolationStart()) {
      // Upstream SCSS `_parseIdent` accepts an `#{...}` interpolation function
      // as an identifier: Identifier containing Interpolation.
      expression.addChild(_parseScssValueInterpolation());
      return true;
    }
    final CssToken token = _current;
    if (token.type == CssTokenType.ident) {
      if (_peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        expression.addChild(_parseFunction());
        return true;
      }
      _advance();
      expression.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: CssTermKind.identifier,
        ),
      );
      return true;
    }
    if (token.type == CssTokenType.number) {
      _advance();
      expression.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: CssTermKind.number,
        ),
      );
      return true;
    }
    if (token.type == CssTokenType.string) {
      _advance();
      expression.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: CssTermKind.string,
        ),
      );
      return true;
    }
    if (token.type == CssTokenType.hash) {
      if (_isInvalidScssHashToken(token)) {
        // Upstream `_parseHexColor` rejects `#12`; SCSS has no mixin-reference
        // fallback, so it cannot start a term (`css-propertyvalueexpected`
        // at value start / `css-semicolonexpected` after a valid value).
        return false;
      }
      if (!_hexColorTokenPattern.hasMatch(token.text)) {
        // LESS `_tryParseMixinReference(false)`: an invalid `#name` hash is
        // only a term when it is followed by arguments or a statement
        // boundary (`#12;`, `#id }`, `#ns>#mixin(...)`); a next-line
        // `#id {` selector restores the mark and the value ends before the
        // hash (`css-semicolonexpected` at `#id`).
        return _isLess
            ? _tryParseLessValueMixinReferenceTerm(expression)
            : false;
      }
      _advance();
      expression.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: CssTermKind.hash,
        ),
      );
      return true;
    }
    if (token.type == CssTokenType.parenL) {
      return _parseValueOperationTerm(expression);
    }
    if (token.type == CssTokenType.bracketL) {
      return _parseValueNamedLineTerm(expression);
    }
    if (_isLess) {
      return _tryParseLessValueMixinReferenceTerm(expression);
    }
    return false;
  }

  /// Upstream `_parseOperator` (base + SCSS / LESS overrides). The port's
  /// scanner splits the two-character attribute/guard operators (`>=`, `<=`,
  /// `!=`, `==`, `~=`, `*=`, `^=`, `$=`, `|=`) into single punctuation
  /// tokens; consume adjacent pairs as one operator like the upstream scanner.
  bool _parseValueOperator() {
    final CssToken token = _current;
    final CssToken next = _peek(1);
    final bool adjacent = next.start == token.end;
    bool takePair() {
      _advance();
      _advance();
      return true;
    }

    if (adjacent) {
      final bool basePair =
          (token.type == CssTokenType.combinator && token.text == '~' && next.type == CssTokenType.equals) ||
          (token.type == CssTokenType.star && next.type == CssTokenType.equals) ||
          (token.type == CssTokenType.caret && next.type == CssTokenType.equals) ||
          (token.type == CssTokenType.dollar && next.type == CssTokenType.equals) ||
          (token.type == CssTokenType.pipe && next.type == CssTokenType.equals);
      if (basePair) return takePair();
      if (_isScss &&
          ((token.type == CssTokenType.equals && next.type == CssTokenType.equals) ||
              (token.type == CssTokenType.bang && next.type == CssTokenType.equals))) {
        return takePair();
      }
      if ((_isScss || _isLess) &&
          ((token.type == CssTokenType.combinator && token.text == '>' && next.type == CssTokenType.equals) ||
              (token.type == CssTokenType.delimiter && token.text == '<' && next.type == CssTokenType.equals))) {
        return takePair();
      }
    }
    switch (token.type) {
      case CssTokenType.slash:
      case CssTokenType.star:
      case CssTokenType.equals:
        _advance();
        return true;
      case CssTokenType.percent:
        if (!_isScss) return false;
        _advance();
        return true;
      case CssTokenType.combinator:
        if (token.text == '+') {
          _advance();
          return true;
        }
        if (token.text == '>' && (_isScss || _isLess)) {
          _advance();
          return true;
        }
        return false;
      case CssTokenType.delimiter:
        if (token.text == '-') {
          _advance();
          return true;
        }
        if (token.text == '<' && (_isScss || _isLess)) {
          _advance();
          return true;
        }
        return false;
      case CssTokenType.ident:
        if (_isScss) {
          final String lower = token.text.toLowerCase();
          if (lower == 'and' || lower == 'or') {
            _advance();
            return true;
          }
        }
        return false;
      default:
        return false;
    }
  }

  /// Upstream SCSS `_parseNestingSelector`: `&` followed (without whitespace)
  /// by `-`, numbers/dimensions, identifiers or further `&` tokens. This is a
  /// value-term alternative only in SCSS; in LESS `&` cannot start a term, so
  /// a value followed by `&:hover` / `&-b` ends and reports
  /// `css-semicolonexpected` at the `:` / `-` continuation token.
  void _parseScssNestingSelectorTerm(CssValueExpression expression) {
    final CssToken amp = _advance();
    int end = amp.end;
    while (!_atEnd && !_current.leadingWhitespace) {
      final CssToken token = _current;
      if (token.type == CssTokenType.number ||
          token.type == CssTokenType.ident ||
          token.type == CssTokenType.ampersand ||
          (token.type == CssTokenType.delimiter && token.text == '-')) {
        end = _advance().end;
      } else {
        break;
      }
    }
    expression.addChild(
      CssTerm(
        start: amp.start,
        end: end,
        value: text.substring(amp.start, end),
        kind: CssTermKind.other,
      ),
    );
  }

  /// Upstream SCSS `_parseModuleMember` at term position:
  /// `module.` followed by `$variable` or `function(...)`. A failure consumes
  /// `module.` and emits `css-idorvarexpected` at the token after the dot
  /// without restoring; whitespace after the dot restores the mark (so
  /// `width: math. }` keeps just the `math` identifier and falls back to the
  /// normal declaration-value completion).
  bool _parseScssModuleMemberTerm(CssValueExpression expression) {
    if (!_isScss) return false;
    final CssToken module = _current;
    if (module.type != CssTokenType.ident) return false;
    final CssToken dot = _peek(1);
    if (dot.type != CssTokenType.dot || dot.start != module.end) return false;
    final CssToken member = _peek(2);
    if (member.leadingWhitespace) return false;
    if (member.type == CssTokenType.ident &&
        _peek(3).type == CssTokenType.parenL &&
        _peek(3).start == member.end) {
      _advance();
      expression.addChild(
        CssTerm(
          start: module.start,
          end: module.end,
          value: module.text,
          kind: CssTermKind.identifier,
        ),
      );
      _advance(); // `.`
      expression.addChild(_parseFunction());
      return true;
    }
    if (member.type == CssTokenType.dollar &&
        _isScssVariableStartAt(_index + 2)) {
      _advance();
      expression.addChild(
        CssTerm(
          start: module.start,
          end: module.end,
          value: module.text,
          kind: CssTermKind.identifier,
        ),
      );
      _advance(); // `.`
      expression.addChild(_parseScssVariableReference());
      return true;
    }
    _advance();
    expression.addChild(
      CssTerm(
        start: module.start,
        end: module.end,
        value: module.text,
        kind: CssTermKind.identifier,
      ),
    );
    _advance(); // `.`
    _emitError(CssErrorCode.identifierOrVariableExpected, _current);
    expression.addChild(
      CssTerm(
        start: dot.start,
        end: dot.end,
        value: dot.text,
        kind: CssTermKind.other,
      ),
    );
    return true;
  }

  /// Upstream LESS `_parseVariable`: `@name` (AtKeyword token), `@@name`,
  /// and the `$property` reference. Any at-keyword is a variable term in a
  /// LESS value (so a next-line `@media` / `@import` continues the value
  /// rather than ending it, matching upstream's `rparentexpected`-based
  /// recovery for `@media (...)`).
  bool _parseLessVariableTerm(CssValueExpression expression) {
    if (!_isLess) return false;
    final CssToken token = _current;
    final List<Object?> mark = _snapshotAll();
    CssVariable? variable;
    if (token.type == CssTokenType.atKeyword) {
      variable = _parseLessVariableReference();
    } else if (token.type == CssTokenType.dollar &&
        _peek(1).type == CssTokenType.ident &&
        _peek(1).start == token.end) {
      variable = _parseLessVariableReference();
    } else if (token.type == CssTokenType.delimiter &&
        token.text == '@' &&
        !_peek(1).leadingWhitespace &&
        (_peek(1).type == CssTokenType.atKeyword ||
            _peek(1).type == CssTokenType.ident)) {
      final CssToken name = _peek(1);
      _advance();
      _advance();
      variable = CssVariable(
        token.start,
        name.end,
        text.substring(token.start, name.end),
      );
    }
    if (variable == null) return false;
    if (_current.type == CssTokenType.bracketL) {
      // Upstream `_parseVariable`: `if (!insideLookup && peek(BracketL)) {
      //   if (!_addLookupChildren(node)) { restoreAtMark(mark); return null; }
      // }` — `@map[a]` / `@map[a][b]` lookups are part of the variable term;
      // a malformed lookup restores the whole variable (so
      // `width: @map[a; }` fails the value expression at `@map` with
      // `css-propertyvalueexpected` and the declarations-loop resync stops at
      // the `;`).
      final int lookupStart = _current.start;
      final List<CssNode> wrappers = <CssNode>[];
      if (!_parseLessLookupChildren(wrappers: wrappers)) {
        _restoreAll(mark);
        return false;
      }
      // Upstream AST (`@map[a]`):
      //   Term [ @map[a] ] > Variable [ @map[a ) > Node [ [a ] > Identifier a
      // The `Term` spans through the closing `]`; the `Variable` child ends
      // before it, with one lookup wrapper per `[...]` bracket pair. Completion
      // inside/after the brackets therefore sees a non-value child and yields
      // no items; a lookup identifier is an `Identifier` under a plain `Node`,
      // so a cursor inside it proposes the declaration value list.
      final int lookupEnd = _lastEnd > lookupStart ? _lastEnd : lookupStart;
      final int variableEnd = wrappers.isEmpty ? variable.end : wrappers.last.end;
      variable.end = variableEnd;
      for (final CssNode wrapper in wrappers) {
        variable.addChild(wrapper);
      }
      final CssTerm lookupTerm = CssTerm(
        start: variable.start,
        end: lookupEnd,
        value: text.substring(variable.start, lookupEnd),
        kind: CssTermKind.other,
      );
      lookupTerm.addChild(variable);
      expression.addChild(lookupTerm);
      return true;
    }
    expression.addChild(variable);
    return true;
  }

  /// Upstream LESS `_addLookupChildren`: `_parseLookupValue` (`[...]`) chain;
  /// `expectsValue` reports a trailing `[` whose lookup value failed.
  bool _parseLessLookupChildren({
    List<CssNode>? children,
    List<CssNode>? wrappers,
  }) {
    if (!_parseLessLookupValue(children: children, wrappers: wrappers)) {
      return false;
    }
    bool expectsValue = false;
    while (true) {
      if (_current.type == CssTokenType.bracketL) expectsValue = true;
      if (!_parseLessLookupValue(children: children, wrappers: wrappers)) {
        break;
      }
      expectsValue = false;
    }
    return !expectsValue;
  }

  /// Upstream LESS `_parseLookupValue`: `[` (`variable` | property identifier)?
  /// `]`. Any other content restores the mark and returns null.
  ///
  /// The parsed key node is added to [children] (flat callers) and/or wrapped
  /// in an upstream-shaped `Node` spanning `[` through the key (excluding the
  /// closing `]`), added to [wrappers].
  bool _parseLessLookupValue({
    List<CssNode>? children,
    List<CssNode>? wrappers,
  }) {
    if (_current.type != CssTokenType.bracketL) return false;
    final List<Object?> mark = _snapshotAll();
    final CssToken open = _advance(); // `[`
    bool hasValue = false;
    final List<CssNode> content = <CssNode>[];
    if (_current.type == CssTokenType.atKeyword ||
        (_current.type == CssTokenType.dollar &&
            _peek(1).type == CssTokenType.ident &&
            _peek(1).start == _current.end)) {
      content.add(_parseLessVariableReference());
      hasValue = true;
    } else if (_current.type == CssTokenType.ident) {
      final CssToken ident = _advance();
      // Upstream parses a lookup identifier (`@map[red]`) as an `Identifier`
      // under a plain `Node`, not a `Term`, so `getColorValue(Identifier)`
      // (which requires a `Term` parent) never reports it as a color. Mark
      // the port's flat identifier term accordingly.
      final CssTerm lookupIdentifier = CssTerm(
        start: ident.start,
        end: ident.end,
        value: ident.text,
        kind: CssTermKind.identifier,
      )..isLookupIdentifier = true;
      content.add(lookupIdentifier);
      hasValue = true;
    } else if (_isInterpolationStart()) {
      final CssNode? interpolation = _parseLessInterpolationNode();
      hasValue = interpolation != null;
      if (interpolation != null) content.add(interpolation);
    }
    if ((hasValue && _current.type == CssTokenType.bracketR) ||
        _current.type == CssTokenType.bracketR) {
      final int contentEnd = _lastEnd > open.end ? _lastEnd : open.end;
      _advance(); // `]`
      if (children != null) children.addAll(content);
      if (wrappers != null) {
        final CssNode wrapper = CssNode(
          CssNodeType.lookupValue,
          open.start,
          contentEnd,
        );
        for (final CssNode node in content) {
          wrapper.addChild(node);
        }
        wrappers.add(wrapper);
      }
      return true;
    }
    _restoreAll(mark);
    return false;
  }

  /// Upstream LESS `_parseEscaped`: `~` + string literal (the port scanner
  /// yields `~` and the string as separate tokens). Missing string ->
  /// `css-termexpected` at the current token.
  bool _parseLessEscapedTerm(CssValueExpression expression) {
    final CssToken tilde = _advance();
    if (_current.type == CssTokenType.string ||
        _current.type == CssTokenType.escapedJavaScript) {
      final CssToken string = _advance();
      expression.addChild(
        CssTerm(
          start: tilde.start,
          end: string.end,
          value: text.substring(tilde.start, string.end),
          kind: CssTermKind.other,
        ),
      );
      return true;
    }
    _emitError(CssErrorCode.termExpected, _current);
    expression.addChild(
      CssTerm(
        start: tilde.start,
        end: tilde.end,
        value: tilde.text,
        kind: CssTermKind.other,
      ),
    );
    return true;
  }

  /// Upstream `_parseOperation`: `(` expression `)`; SCSS uses
  /// `_parseListElement` (`key: value` map entries) inside the parentheses.
  /// The flat port AST adds the terms directly to the enclosing value
  /// expression; `(`/`)`/`,`/`:` separators stay `other` terms so the value
  /// span and child offsets match the previous tolerant parser.
  bool _parseValueOperationTerm(CssValueExpression expression) {
    if (_current.type != CssTokenType.parenL) return false;
    final CssToken open = _advance();
    if (_isScss) {
      // Parse the contents flat into a temporary expression (the same token
      // grammar / markers as before), then regroup into the upstream
      // `Operation > ListEntry > BinaryExpression(key/value)` shape. The
      // temporary wrapper keeps the outer value's spans and diagnostics
      // identical while giving selection ranges the map/list entry steps.
      final CssValueExpression flat = CssValueExpression(open.start, open.end);
      while (!_atEnd && _current.type != CssTokenType.parenR) {
        final int before = _index;
        final int beforeChildren = flat.children.length;
        if (!_parseValueBinaryExprInto(flat)) break;
        if (_current.type == CssTokenType.colon) {
          _markScssMapKeyTerms(flat, beforeChildren);
          final CssToken colon = _advance();
          flat.addChild(
            CssTerm(
              start: colon.start,
              end: colon.end,
              value: colon.text,
              kind: CssTermKind.other,
            ),
          );
          if (!_parseValueBinaryExprInto(flat)) {
            _emitError(CssErrorCode.expressionExpected, _current);
          }
        }
        if (_current.type == CssTokenType.comma) {
          final CssToken comma = _advance();
          flat.addChild(
            CssTerm(
              start: comma.start,
              end: comma.end,
              value: comma.text,
              kind: CssTermKind.other,
            ),
          );
        }
        if (_index == before) break;
      }
      CssToken? close;
      if (_current.type == CssTokenType.parenR) {
        close = _advance();
      } else {
        _emitError(CssErrorCode.rightParenthesisExpected, _current);
      }
      final int end =
          close?.end ?? (_lastEnd > open.end ? _lastEnd : open.end);
      _addScssOperation(expression, flat, open.start, end);
      return true;
    }
    expression.addChild(
      CssTerm(
        start: open.start,
        end: open.end,
        value: open.text,
        kind: CssTermKind.other,
      ),
    );
    _parseValueExpressionInto(expression, stopAtComma: false);
    if (_current.type == CssTokenType.parenR) {
      final CssToken close = _advance();
      expression.addChild(
        CssTerm(
          start: close.start,
          end: close.end,
          value: close.text,
          kind: CssTermKind.other,
        ),
      );
      return true;
    }
    _emitError(CssErrorCode.rightParenthesisExpected, _current);
    return true;
  }

  /// Regroups the flat terms of an SCSS parenthesized operation into upstream
  /// `ListEntry` nodes (`(red: 1, #fff: 2)` -> `red: 1` / `#fff: 2`) with
  /// per-entry key/value `BinaryExpression` wrappers. Comma/colon separators
  /// are structure, not children; nested parenthesized operations are already
  /// nodes in [flat], so only top-level separators split entries. The
  /// operation wrapper spans `(` through `)`.
  void _addScssOperation(
    CssValueExpression expression,
    CssValueExpression flat,
    int openStart,
    int end,
  ) {
    final CssNode operation = CssNode(
      CssNodeType.operation,
      openStart,
      end,
    );
    final List<CssNode> children = flat.children;

    void addEntry(int startIndex, int endIndex, int colonIndex) {
      if (startIndex >= endIndex) return;
      final List<CssNode> content = children.sublist(startIndex, endIndex);
      if (content.isEmpty) return;
      if (colonIndex > startIndex && colonIndex < endIndex) {
        final List<CssNode> key =
            children.sublist(startIndex, colonIndex);
        final List<CssNode> value =
            children.sublist(colonIndex + 1, endIndex);
        if (key.isEmpty) return;
        final CssNode keyNode = CssNode(
          CssNodeType.binaryExpression,
          key.first.start,
          key.last.end,
        );
        for (final CssNode node in key) {
          keyNode.addChild(node);
        }
        final CssNode entry = CssNode(
          CssNodeType.listEntry,
          key.first.start,
          value.isNotEmpty
              ? value.last.end
              : children[colonIndex].end,
        );
        entry.addChild(keyNode);
        if (value.isNotEmpty) {
          final CssNode valueNode = CssNode(
            CssNodeType.binaryExpression,
            value.first.start,
            value.last.end,
          );
          for (final CssNode node in value) {
            valueNode.addChild(node);
          }
          entry.addChild(valueNode);
        }
        operation.addChild(entry);
      } else {
        final CssNode entry = CssNode(
          CssNodeType.listEntry,
          content.first.start,
          content.last.end,
        );
        final CssNode valueNode = CssNode(
          CssNodeType.binaryExpression,
          content.first.start,
          content.last.end,
        );
        for (final CssNode node in content) {
          valueNode.addChild(node);
        }
        entry.addChild(valueNode);
        operation.addChild(entry);
      }
    }

    int entryStart = 0;
    int colonIndex = -1;
    for (int i = 0; i < children.length; i++) {
      final CssNode child = children[i];
      if (child is CssTerm && child.kind == CssTermKind.other) {
        if (child.value == ':') {
          colonIndex = i;
        } else if (child.value == ',') {
          addEntry(entryStart, i, colonIndex);
          entryStart = i + 1;
          colonIndex = -1;
        }
      }
    }
    addEntry(entryStart, children.length, colonIndex);
    expression.addChild(operation);
  }

  /// Marks the top-level identifier terms of an SCSS map entry key
  /// (`(red: 1)`), mirroring upstream `getColorValue(Identifier)`'s
  /// `ListEntry.key` check: a named color that is a map key is not reported
  /// (hex keys still are, because upstream `HexColorValue` has no parent
  /// check). Terms nested in parentheses (`((red): 1)`) or inside a
  /// function's arguments are not direct children of the key
  /// `BinaryExpression` upstream, so they are not marked here either —
  /// the paren depth tracking keeps only the key's top level.
  void _markScssMapKeyTerms(CssValueExpression expression, int fromChildIndex) {
    int parenDepth = 0;
    for (int i = fromChildIndex; i < expression.children.length; i++) {
      final CssNode child = expression.children[i];
      if (child is! CssTerm) continue;
      if (child.kind == CssTermKind.other) {
        if (child.value == '(') {
          parenDepth++;
        } else if (child.value == ')' && parenDepth > 0) {
          parenDepth--;
        }
      } else if (parenDepth == 0 && child.isIdentifier) {
        child.isMapKey = true;
      }
    }
  }

  /// Upstream `_parseNamedLine`: `[` identifier* `]` (`grid-template-columns`
  /// line names). Missing `]` -> `css-lbracketexpected` at the current token.
  bool _parseValueNamedLineTerm(CssValueExpression expression) {
    final CssToken open = _advance();
    expression.addChild(
      CssTerm(
        start: open.start,
        end: open.end,
        value: open.text,
        kind: CssTermKind.other,
      ),
    );
    while (_current.type == CssTokenType.ident) {
      final CssToken ident = _advance();
      expression.addChild(
        CssTerm(
          start: ident.start,
          end: ident.end,
          value: ident.text,
          kind: CssTermKind.identifier,
        ),
      );
    }
    if (_current.type == CssTokenType.bracketR) {
      final CssToken close = _advance();
      expression.addChild(
        CssTerm(
          start: close.start,
          end: close.end,
          value: close.text,
          kind: CssTermKind.other,
        ),
      );
      return true;
    }
    _emitError(CssErrorCode.rightSquareBracketExpected, _current);
    return true;
  }

  /// Upstream LESS `_tryParseMixinReference(false)` as a value term.
  /// `.name` / `#name` (optionally namespace-chained with `>`) followed by
  /// arguments, or without arguments only when the next token is `;`, `}` or
  /// EOF (so `color: red\n .b {` is not swallowed, while `color: red\n .b;`
  /// is a valid mixin-reference term). Lookup brackets are not modelled.
  bool _tryParseLessValueMixinReferenceTerm(CssValueExpression expression) {
    if (!_isLess) return false;
    int i = _index;
    bool matched = false;
    while (true) {
      final CssToken token = _tokenAt(i);
      if (token.type == CssTokenType.dot &&
          _tokenAt(i + 1).type == CssTokenType.ident &&
          _tokenAt(i + 1).start == token.end) {
        i += 2;
        matched = true;
      } else if (token.type == CssTokenType.hash) {
        i += 1;
        matched = true;
      } else {
        break;
      }
      final CssToken separator = _tokenAt(i);
      if (separator.type == CssTokenType.combinator &&
          separator.text == '>') {
        // Upstream `_tryParseMixinReference` accepts `>` and the next
        // identifier regardless of surrounding whitespace; only the `.`/`#`
        // and its identifier have to be adjacent.
        final CssToken next = _tokenAt(i + 1);
        if (next.type == CssTokenType.dot || next.type == CssTokenType.hash) {
          i += 1;
          continue;
        }
      }
      break;
    }
    if (!matched) return false;
    final CssToken after = _tokenAt(i);
    if (after.type == CssTokenType.parenL && !after.leadingWhitespace) {
      final int start = _current.start;
      while (_index < i) {
        _advance();
      }
      int depth = 0;
      while (!_atEnd) {
        final CssToken token = _current;
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          _advance();
          if (depth == 0) break;
          continue;
        }
        _advance();
      }
      final int end = _lastEnd;
      expression.addChild(
        CssTerm(
          start: start,
          end: end,
          value: text.substring(start, end),
          kind: CssTermKind.other,
        ),
      );
      return true;
    }
    if (!(after.type == CssTokenType.semicolon ||
        after.type == CssTokenType.curlyR ||
        after.type == CssTokenType.eof)) {
      return false;
    }
    final int start = _current.start;
    while (_index < i) {
      _advance();
    }
    final int end = _lastEnd;
    expression.addChild(
      CssTerm(
        start: start,
        end: end,
        value: text.substring(start, end),
        kind: CssTermKind.other,
      ),
    );
    return true;
  }

  /// `#` + exactly 3/4/6/8 hex digits (upstream `_parseHexColor` regexp).
  static final RegExp _hexColorTokenPattern = RegExp(
    r'^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
  );

  /// A token the upstream SCSS parser rejects as a hex color (LESS treats
  /// `#12` as a mixin reference instead, so only SCSS rejects it here).
  bool _isInvalidScssHashToken(CssToken token) =>
      _isScss &&
      token.type == CssTokenType.hash &&
      !_hexColorTokenPattern.hasMatch(token.text);

  CssFunction _parseFunction() {
    final CssToken name = _advance();
    final CssToken open = _advance();
    final CssFunction function = CssFunction(
      start: name.start,
      end: open.end,
      name: name.text,
      nameEnd: name.end,
    );
    function.addChild(
      CssTerm(
        start: name.start,
        end: name.end,
        value: name.text,
        kind: CssTermKind.identifier,
      ),
    );
    final CssArguments args = CssArguments(open.end, open.end);
    _parseFunctionArgumentsInto(args, name: name.text);
    function.arguments = args;
    function.addChild(args);
    function.end = _lastEnd > args.end ? _lastEnd : args.end;
    return function;
  }

  void _parseFunctionArgumentsInto(
    CssArguments args, {
    required String name,
  }) {
    final bool raw = name.toLowerCase() == 'url' ||
        name.toLowerCase() == 'url-prefix';
    int parenDepth = 0;
    int bracketDepth = 0;
    bool closed = false;
    bool argError = false;
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.semicolon) {
        if (!raw && _isLess && token.type == CssTokenType.semicolon) {
          // Upstream LESS `_parseFunction` uses `_parseMixinArgument` and
          // accepts both `,` and `;` between arguments. After accepting `;`,
          // a token that cannot start an argument fails with
          // `css-expressionexpected` at that token (`rgb(1, 2; }` -> at `}`);
          // a `)` closes normally.
          _advance();
          if (_current.type == CssTokenType.parenR) continue;
          if (!_canStartFunctionArgument()) {
            _emitError(CssErrorCode.expressionExpected, _current);
            argError = true;
          }
          continue;
        }
        break;
      }
      if (token.type == CssTokenType.parenR) {
        if (parenDepth == 0 && bracketDepth == 0) {
          args.end = token.start;
          final CssToken close = _advance();
          _lastEnd = close.end;
          closed = true;
          break;
        }
        parenDepth--;
        _advance();
        continue;
      }
      if (raw) {
        _advance();
        continue;
      }
      if (token.type == CssTokenType.comma) {
        // Upstream SCSS/CSS `_parseFunction`: after accepting a comma the next
        // `_parseFunctionArgument` failing reports `css-expressionexpected`
        // at that token (the following `RightParenthesisExpected` on the same
        // token is deduplicated); LESS returns `finish(node,
        // ExpressionExpected)` at the token. A `)` simply closes the call.
        _advance();
        if (_current.type == CssTokenType.parenR) continue;
        if (!_canStartFunctionArgument()) {
          _emitError(CssErrorCode.expressionExpected, _current);
          argError = true;
          break;
        }
        continue;
      }
      if (_isScss && parenDepth == 0 && bracketDepth == 0) {
        // SCSS named function-call argument (`f($a: green)`): upstream
        // `Function > Nodelist > FunctionArgument` with children
        // `[Expression(value), VariableName(key)]` (setValue inserts at index
        // 0, so the key variable is the last child and shadows the value in
        // `findChildAtOffset`: selection inside `green` is the FunctionArgument
        // range, while the key positions still select `$a`). Only consume the
        // clean form ending at a comma or `)`; anything else restores the mark
        // and keeps the tolerant scanner path.
        final CssToken prev =
            _index > 0 ? _tokens[_index - 1] : _tokens.first;
        final bool atArgStart =
            prev.type == CssTokenType.parenL ||
            prev.type == CssTokenType.comma;
        if (atArgStart && _isScssVariableStart()) {
          final List<Object?> namedMark = _snapshotAll();
          final CssVariable variable = _parseScssVariableReference();
          if (_current.type == CssTokenType.colon) {
            _advance(); // `:`
            final CssValueExpression? namedValue = _parseValue(
              stopAtComma: true,
              stopAtParenR: true,
            );
            if (namedValue != null &&
                (_current.type == CssTokenType.comma ||
                    _current.type == CssTokenType.parenR)) {
              final CssFunctionArgument argument = CssFunctionArgument(
                variable.start,
                namedValue.end,
              );
              argument.addChild(namedValue);
              argument.addChild(variable);
              args.addChild(argument);
              continue;
            }
          }
          _restoreAll(namedMark);
        }
      }
      if (token.type == CssTokenType.parenL) {
        parenDepth++;
        _advance();
        continue;
      }
      if (token.type == CssTokenType.bracketL) {
        bracketDepth++;
        _advance();
        continue;
      }
      if (token.type == CssTokenType.bracketR && bracketDepth > 0) {
        bracketDepth--;
        _advance();
        continue;
      }
      if (_isScss && _isScssVariableStart()) {
        args.addChild(_parseScssVariableReference());
        continue;
      }
      if (_isScss && _isInterpolationStart()) {
        args.addChild(_parseScssValueInterpolation());
        continue;
      }
      if (_isLess && _isLessVariableReferenceStart()) {
        args.addChild(_parseLessVariableReference());
        continue;
      }
      if (_isLess && _isInterpolationStart()) {
        final CssNode? interpolation = _parseLessInterpolationNode();
        if (interpolation != null) {
          args.addChild(interpolation);
          continue;
        }
      }
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        args.addChild(_parseFunction());
        continue;
      }
      if (token.type == CssTokenType.ident) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.number) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.number,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.string) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.string,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.hash) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.hash,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.slash ||
          token.type == CssTokenType.star ||
          token.type == CssTokenType.equals ||
          token.type == CssTokenType.combinator ||
          token.type == CssTokenType.delimiter ||
          (token.type == CssTokenType.percent && _isScss)) {
        // Upstream parses a function argument as an `Expression` whose
        // `BinaryExpression` carries `Operator` children (`calc(100% - 10px)`).
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.other,
          ),
        );
        continue;
      }
      _advance();
    }
    if (closed) return;
    if (!argError) {
      // Upstream `_parseFunction` / `_parseURILiteral`: the closing `)` is
      // required, otherwise `css-rparentexpected` at the current token (the
      // SCSS fixture `rgb(1, 2; }` reports it at `;`; without a `;` it lands
      // at `}` / EOF; raw `url(...)` literals behave the same).
      _emitError(CssErrorCode.rightParenthesisExpected, _current);
    }
    args.end = _current.start;
    _lastEnd = args.end;
  }

  /// Whether the current token can start a function argument for this
  /// language (SCSS: `_parseFunctionArgument` -> `_parseExpr(true)`; LESS:
  /// `_parseMixinArgument` -> variable/detached ruleset/`_parseExpr(true)`).
  /// Used only after a `,` / `;` separator to reproduce upstream's
  /// `css-expressionexpected` instead of silently tolerating the token.
  bool _canStartFunctionArgument() {
    if (_atEnd) return false;
    if (_isInterpolationStart()) return true;
    final CssToken token = _current;
    switch (token.type) {
      case CssTokenType.eof:
      case CssTokenType.comment:
      case CssTokenType.semicolon:
      case CssTokenType.curlyL:
      case CssTokenType.curlyR:
      case CssTokenType.comma:
      case CssTokenType.colon:
      case CssTokenType.parenR:
      case CssTokenType.bracketR:
      case CssTokenType.bang:
      case CssTokenType.equals:
      case CssTokenType.slash:
      case CssTokenType.star:
      case CssTokenType.combinator:
      case CssTokenType.pipe:
      case CssTokenType.caret:
      case CssTokenType.percent:
        return false;
      case CssTokenType.atKeyword:
        return _isLess;
      case CssTokenType.ampersand:
        return _isScss;
      case CssTokenType.hash:
        return _isLess || !_isInvalidScssHashToken(token);
      case CssTokenType.dollar:
        return _isScss ? _isScssVariableStart() : _isLessVariableReferenceStart();
      case CssTokenType.dot:
        return _isLess;
      case CssTokenType.delimiter:
        if (token.text == '-') return true;
        if (_isLess && token.text == '~') return true;
        return false;
      case CssTokenType.ident:
      case CssTokenType.string:
      case CssTokenType.number:
      case CssTokenType.escapedJavaScript:
      case CssTokenType.badEscapedJavaScript:
      case CssTokenType.parenL:
      case CssTokenType.bracketL:
        return true;
    }
  }
}

/// Matching `)` index for a media prelude parenthesis group.
class _MediaTokenGroup {
  const _MediaTokenGroup(this.endIndex);

  final int endIndex;
}
