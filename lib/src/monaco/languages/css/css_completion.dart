// CSS completion.
//
// Port of `vscode-css-languageservice@6.2.14`'s CSS completion
// (`lib/umd/services/cssCompletion.js`, the service Monaco 0.57's CSS worker
// calls): property names in declarations, value enums + restriction-driven
// proposals (color, position, repeat, line style, line width, geometry box,
// box, image, timing function, basic shape), CSS-wide keywords/functions, units,
// pseudo-class/pseudo-element selector completions, existing class selectors,
// HTML5/SVG element names, and top-level at-directives.
//
// CSS custom properties (upstream `getVariableProposals` /
// `getVariableProposalsForCSSVarFunction`):
//   * declaration values always get the document's `--name` declarations
//     appended as `kind: variable` (or `color` when the declaration value is a
//     color string), `sortText: 'z'`, textEdit replacing the current value
//     node with `var(--name)`;
//   * the first argument of a lower-case `var()` (and the whole `var()` body
//     when it has no argument nodes) gets *all* declared custom properties,
//     then `--name` identifiers referenced anywhere else in the document that
//     have no declaration (no documentation, no sortText). Declared items carry
//     the declaration's value text as plain documentation (limited to 140
//     characters + `…`), a `kind: variable`/`color` and a textEdit that
//     replaces `itemDefaults.editRange` with the bare name;
//   * proposals are not prefix-filtered server-side (upstream returns every
//     variable regardless of `currentWord`; the client filters);
//   * duplicate declarations are deduplicated by name, first declaration in
//     document order wins; custom properties are document-global (no rule
//     nesting/scope like SCSS variables);
//   * a custom-property *declaration name* (`--name:` at property position) is
//     not a variable proposal: upstream only returns the regular CSS property
//     list there (see `getPropertyProposals`).
//
// CSS `@supports` condition completion (upstream `getCompletionsForSupports` /
// `getCompletionsForSupportsCondition`, `doComplete` dispatch L147-151):
//   * `@supports (|)` (and `and`/`or` operands, `not (...)` and nested
//     parenthesized groups as upstream attaches them) proposes the property
//     list with a null declaration (`name: $0;`, retrigger command);
//   * a parenthesized condition holding a declaration completes the property
//     before/at the colon and the declaration value after it, using the same
//     declaration-value rules as regular declarations (value enums, colors,
//     units, CSS-wide keywords, `var()` proposals, collected values/colors,
//     document custom-property symbols);
//   * upstream parses nested parenthesized conditions without attaching them
//     as children (`_parseSupportsConditionInParens` discards the parsed
//     condition), so an offset inside `@supports ((display: |))` still
//     proposes the property list from the outer group; the Dart completion
//     tree mirrors that attached shape;
//   * upstream's declaration/value/color collectors also visit declarations
//     inside `@supports` conditions (condition declarations register custom
//     properties document-globally and contribute collected values/colors);
//   * an offset at the condition's `{` follows the upstream declarations /
//     stylesheet fallback (empty, or the top-level at-rule/selector list when
//     reached after the block) and an offset after a closed condition before
//     the block still routes through the last declaration child.
//
// `@media` feature completion: vscode-css-languageservice 6.2.14 has no
// media-feature proposals (`cssCompletion.js` never inspects `MediaFeature`).
// Offsets inside `@media` preludes (`@media (|)`, `@media (min-|)`,
// `@media screen and (|)`, feature values or range syntax) fall through to the
// top-level at-rule/selector list, `@media` bodies complete declarations
// normally, and a nested `@media` inside an enclosing block is empty (the
// enclosing declarations handler finalizes). Prelude `name: value` code units
// are never treated as declaration values (`@media (width: 10|)` proposes the
// top-level list, not width units).
//
// SCSS / LESS completion (`getSCSSLanguageService` / `getLESSLanguageService`,
// i.e. `scssCompletion.js` / `lessCompletion.js` over this shared engine):
// selected by `CssParseResult.language` (`CssLanguage.scss` / `.less`, set by
// `CssLanguageService(languageId: 'scss' | 'less')`; everything else is CSS).
// The SCSS/LESS completion parser lives in `css_scss_less_parser.dart`, the
// upstream tables in `css_scss_less_completion_data.dart`, and the symbol
// table follows upstream `parser/cssSymbolScope.js`:
//   * `getTermProposals`: SCSS/LESS built-in functions (`createFunctionProposals`:
//     SCSS turns each `$name` / `[$name]` into an escaped `\$name: ${n:default}`
//     snippet tab stop using `SCSSCompletion.variableDefaults`; LESS emits
//     `name($0)`), filtered by the property entry's restrictions
//     (`!f.type || restrictions.includes(f.type)`), then in-scope SCSS
//     `@function` declaration symbols via `makeTermProposal` (`name(${1:$a},
//     ...)`, detail signature, sortText `y`). Called at the end of
//     declaration-value completion (`getCompletionsForDeclarationValue`) and
//     for expressions outside a declaration (`getCompletionsForExpression`);
//   * `getColorProposals` overrides prepend SCSS/LESS color functions to the
//     base CSS color keyword/collected/function list; SCSS
//     `getCompletionsForSelector` prepends its 8 selector functions;
//   * `getVariableProposals` for `$name` / `@name`: `findSymbolsAtOffset`
//     walks from the innermost `Declarations` (or mixin/function parameter)
//     scope up to the global scope, deduplicating by name so inner scopes
//     shadow outer ones. Items are `kind: variable`/`color` (color-string
//     value), `sortText: z`, plain-text documentation = limited raw value
//     (`null` when absent, `''` when empty), textEdit range = current value
//     node or current word, insertText = the name (or `var(--name)` for
//     custom properties). Mixin/function parameters add the
//     `argument from '<mixin>'` detail. Custom properties are global symbols;
//   * upstream quirks kept: a *complete* `$col`/`@col` reference is a Variable
//     node, which `getCompletionsForExpression` skips (no items), while an
//     empty `$`/`@` leaves the declaration value missing so the declarations
//     handler proposes the full value list (or, when the offset is past the
//     last parsed node, `doComplete`'s variable-prefix fallback proposes only
//     the variable symbols when `currentWord` starts with `$`/`@`);
//   * `getCompletionsForVariableDeclaration`: after the colon of a variable
//     declaration (before its value) in-scope variables are proposed;
//   * interpolation: SCSS `#{...}` (wrapped in an Identifier, carrying an
//     Expression) in selector / property / value positions; an Expression
//     whose parent is the Interpolation proposes `getVariableProposals(null)`,
//     while a failed `#{$|}` leaves the declaration value missing (same result
//     as an empty value). LESS `@{...}` / `${...}` only exists in interpolated
//     identifiers (selectors / property names); in declaration values it is
//     not parsed into the expression, like upstream (`width: @{x}` /
//     `width: ${x}` leaves the value missing and `width: foo-@{x}` /
//     `width: foo-${x}` ends the value at `foo-`). The declarations-loop
//     missing-semicolon resync then skips the interpolation to the next `;` /
//     `}`; a `}` with no preceding `;` closes the block.
//     Completion inside `@{...}` therefore falls through to the preceding
//     declaration in the enclosing `Declarations` node: `width` value-list
//     proposals (current word `x` / zero-width as replace range), not the
//     property list. A cursor after `@{x}` (no `;`) is past the block and
//     yields the top-level list;
//   * `@mixin` / `@include` (SCSS) and `.mixin()` / `#mixin()` (LESS) register
//     Mixin symbols; `getCompletionsForMixinReference` proposes them with
//     `makeTermProposal` — offsets inside a mixin argument (`FunctionArgument`)
//     yield no items; SCSS `@extend` proposes Rule symbols (single-part
//     selectors) as `kind: function` items without sortText;
//   * SCSS `getCompletionsForDeclarationProperty` prepends `scssAtDirectives`
//     (`kind: keyword`, no textEdit, optional snippet `insertText`) and
//     selector completions (selector functions + pseudo/tag/class list) to the
//     property list; LESS prepends selector completions only. SCSS
//     `getCompletionForTopLevel` adds `scssAtDirectives` + `@use`/`@forward`
//     module loaders (markdown documentation with the `Sass documentation`
//     link, snippet insertText, no textEdit) before the CSS at-rules and
//     selectors;
//   * `@function` bodies follow upstream `_parseFunctionBodyDeclaration` (only
//     variable declarations / control flow / `@return` / warn-debug-error are
//     parsed; plain declarations are skipped), which is why `color: $|;` after
//     a variable declaration in a function body proposes the property list.
//   * `@for` / `@each` control-flow bindings (`ScopeBuilder` `NodeType.For` /
//     `NodeType.Each`): the loop variables (`@for $i`, `@each $key, $value`;
//     `CssAtRule.controlVariables`) are registered in the loop body's
//     `Declarations` scope with no value (no documentation). Nested loops
//     chain scopes (inner bindings first), inner declarations shadow the loop
//     binding, and bindings are not visible after the loop. Only a complete
//     prelude that reaches the body registers bindings (upstream only then
//     calls `_parseBody`); malformed preludes leave the tolerant body parsed
//     without bindings (see the remaining-gap note on recovery);
//   * `@use` / `@forward` string-literal import paths
//     (`SCSSCompletion.isImportPathParent` / `getCompletionForImportPath`
//     over `scssModuleBuiltIns`): the literal is a `StringLiteral` child of
//     the module statement; a cursor inside it or at its end proposes the
//     seven `sass:*` modules as `kind: module` with markdown documentation
//     (`Sass documentation` link) and a single-quoted `textEdit` replacing the
//     whole literal range including quotes (an unclosed literal is just its
//     opening quote). An offset after the literal (e.g. before `;`) falls
//     back to the top-level list. Upstream 6.2.14 has no module-member /
//     namespace completion: `@use "sass:math"; a { width: math.| }` proposes
//     the normal declaration value list (the expression ends before a
//     dangling `.` in front of `}`), while `math.|;` and a complete
//     `math.div(...)` expression yield no items;
//   * `@include name using ($a, $b: 2px) { ... }` / `@include name { ... }`
//     content blocks (`CssMixinContentDeclaration`): `using` parameters are
//     `FunctionParameter` symbols in the block `Declarations` scope (no
//     `argument from` detail), nested content blocks chain scopes, and a bare
//     block completes as declarations. `@content(...)` call arguments: a
//     zero-argument list (`@content(|)`, `@content()|`, `@content( | )`), an
//     empty positional slot and an empty `$` / `#{...}` argument all yield no
//     items (no upstream throw). A complete argument (variable / literal /
//     expression / named argument / function call at its first character)
//     crashes upstream (`func.getIdentifier is not a function`, because
//     `MixinContentReference` has no `getIdentifier`); wave151 reproduces
//     that in the port: [CssCompletion.complete] throws
//     [CssCompletionException] with the same message at the argument's
//     inclusive `[start, end]` offsets. Offsets outside arguments and inside
//     nested `Function` / `Interpolation` nodes (after their first character)
//     return normally like upstream. Wave154 closes the non-throwing
//     inside-argument completion: completion visits the argument subtree
//     kept in `CssAtRule.colorOnlyChildren` (`_nodePath`), so `#{...}`
//     interpolation offsets at/after `interpolation.start + 2` propose the
//     in-scope variables (`getCompletionsForInterpolation`), the first
//     argument of a nested `var()` proposes the declared custom properties
//     (`getCompletionsForFunctionArgument`), and non-`var` functions still
//     propose nothing — exactly upstream `doComplete`'s node walk.
//   * CSS/SCSS/LESS `@import "path"` string literals and `@import url(...)`
//     URI literals (`getCompletionForImportPath` /
//     `getCompletionForUriLiteralValue`): both handlers only forward to
//     completion participants and Monaco's CSS worker registers none, so a
//     cursor inside the literal yields an empty list (no built-in file/path
//     suggestions). `@import |;` and a cursor in the media/supports preamble
//     or after the literal fall back to the top-level list. CSS/LESS parse
//     only the first literal (no comma list); SCSS parses comma-separated
//     literals, so its second string is also an empty import path while
//     `@import "a", |;` is top-level. The CSS parser keeps its generic prelude
//     nodes for navigation and attaches the literal as a completion-only
//     `stringLiteral` child (url literals share that node type; `_nodePath`
//     is adjusted to reach it inside the prelude);
//   * SCSS `@include module.mixin` (`_parseMixinReference` module accessor):
//     the first identifier is re-purposed as a `Module` identifier
//     (`ReferenceType.Module`) and dropped from completion; the proposals are
//     the *in-scope Mixin symbols* regardless of the qualifier, replacing the
//     current word including `m.` (`m.|`, `m.f|`, `m.foo|`). `m.|` fails the
//     second identifier with `css-identifierexpected` and resyncs to the next
//     `}`/EOF while still keeping the dot inside the `MixinReference`.
//     Whitespace around the dot disables the module accessor; a second dot
//     (`m.n.|`) ends the reference before the cursor. There is no upstream
//     module/namespace membership completion (`@use ... as m` registers no
//     symbol);
//   * interpolation inside arbitrary identifiers (`foo-#{$x}`): SCSS value,
//     selector and property-name identifiers carry the `Interpolation`
//     (`Expression` -> `getVariableProposals(null)` inside `#{$x|}`, fallback
//     to the surrounding value/selector/property list for `#{$|}`); a plain
//     prefixed property such as `foo-#{$p|}: 1px` replaces only the variable
//     word. LESS selector identifiers with embedded `@{...}` / `${...}`
//     (`prefix-@{x}`, `@{x}`) are plain selector-name nodes (no
//     `Interpolation` instance, so selector completions, not variables) with
//     the whole class/name node as replace range;
//   * `%placeholder` selectors register Rule symbols whose name is the raw
//     placeholder text (`%ph`) and are proposed by `@extend` (single-part
//     selectors only, like other rules). `@extend` replaces the current word
//     (`.base`, `%ph`, `%`, or zero-width after `@extend `), not the whole
//     `@extend ...` statement, and placeholder-position `%ph|` yields the
//     normal selector list (placeholders are not suggested as selectors).
//
// SCSS/LESS remaining gaps (documented deviations from upstream):
//   * validation/diagnostics are only a contained slice for SCSS/LESS (the
//     shared CSS validation pipeline plus the syntax errors captured in
//     `upstream_scss_less_validation_reference.json`; see
//     `css_diagnostics.dart`), and formatting for `languageId` scss/less
//     still runs the CSS surface (or is not claimed). Symbols/folding
//     (wave140), colors/selection (wave141), hover (wave142,
//     `css_hover.dart` / `upstream_scss_less_hover_reference.json`: all 303
//     cases covered after wave147; wave151 verified the upstream
//     `PseudoSelector` hover data branch is unreachable dead code) and
//     navigation (wave143, `css_navigation.dart` /
//     `upstream_scss_less_navigation_reference.json`: 37 fixtures / 3,446
//     positions, all covered after wave147) are ported; symbols/folding
//     (wave154: 56 covered symbol cases + 30 folding cases, no deviations)
//     and colors/selection (wave154: 219 color + 64 selection cases) are
//     ported; wave154 also closes the `@at-root` comma selector-list symbol
//     split and the invalid multi-condition `@at-root` header recovery
//     cascade (placeholder `[CurlyR]` / body `[CurlyR, SemiColon]` resyncs);
//   * the SCSS/LESS parser is completion-oriented, not a full port. Wave137
//     ported the value-term grammar, `!important` / `!default` / `!global`,
//     SCSS module members, maps and named lines, and the
//     `_tryParseRuleset(true)` dispatch; wave138 ported malformed
//     interpolation cascades in property and selector names, statements
//     starting at `!`, parameter-default `!default` / `!global` recovery and
//     `@include` argument priority; wave139 added LESS detached rulesets,
//     lookups (`@map[a]`), guards in mixin declarations and selectors, the
//     mixin-declaration `!default` fallback, unknown-at-rule delimiter scans,
//     SCSS `@if`/`@for`/`@each`/`@while` prelude recovery + `@else` chains,
//     unary `not` value terms, `@content(...)` argument markers and LESS
//     backtick escapes — see `css_diagnostics.dart`; LESS selector /
//     property-name interpolation
//     (including `foo-@{x}` and `@{x}-bar` property identifiers), and
//     `@{...}` / `${...}` in declaration values / embedded in value
//     identifiers, are modelled: the expression ends before the
//     interpolation and the block's missing-semicolon resync skips it
//     (`css-semicolonexpected` is reported at the opener), so completion
//     inside yields the preceding declaration's value list; a bare `${...}`
//     variable declaration value fails with `css-varvalueexpected` and
//     consumes to EOF, yielding no items);
//     `@content(...)` arguments are parsed for validation markers (and
//     argument subtrees for document colors) but kept as the tolerant
//     `CssAtRule` shape (no `FunctionArgument` children) for selection /
//     navigation. Completion models the upstream TypeError from the same
//     arguments: empty argument lists / empty `$` / `#{}` arguments are
//     captured in `scssCompletion` as empty lists, and wave151 makes a
//     complete argument throw `CssCompletionException('func.getIdentifier is
//     not a function')` at the argument's inclusive range (the two captured
//     crashed calls stay in `scssCompletionThrows`; a wave151 parity group in
//     the SCSS/LESS completion tests covers more argument shapes/offsets).
//     Wave154 ports the non-throwing inside-argument completion by visiting
//     those captured argument subtrees in `_nodePath`: interpolation
//     variables at `#{...}` offsets past the opener, and `var()` custom
//     properties in the first argument of a content-argument `var()` (see
//     `css_scss_less_wave154_completion_test.dart`).
//     CSS/SCSS/LESS `@import` path completion is participant-only
//     upstream (empty list); no file system/import addon completion exists in
//     the port either. Malformed control-flow prelude recovery and control
//     blocks nested directly in `@function` bodies now follow the upstream
//     parser (`_parseBody` resyncs and `_parseFunctionBodyDeclaration`; see
//     `css_diagnostics.dart`); the captured completion parity (4240 SCSS/LESS
//     + 408 = 4648; five completion files 4695) is unchanged. SCSS/LESS `//`
//     line comments are lexed and skipped by the parser
//     (`CssScanner(lineComments: true)`) for validation; completion around
//     them is captured in the reference (`wave134`): a cursor on the line
//     after a line comment completes the enclosing declarations/selector
//     list, a value cursor before a hanging `//` comment proposes the value
//     list, and a cursor inside a trailing comment falls back to the
//     property/top-level list, matching upstream. `var()` first-argument
//     proposals inside scss/less still use the CSS custom-property collector.
//
// Upstream references (vscode-css-languageservice 6.2.14, in the Monaco
// checkout's node_modules): `services/scssCompletion.js` `SCSSCompletion`
// (`createFunctionProposals`, `getTermProposals`, `getColorProposals`,
// `getCompletionsForSelector`, `getCompletionsForDeclarationProperty`,
// `getCompletionForAtDirectives`, `getCompletionForTopLevel`,
// `getCompletionsForExtendsReference`, `variableDefaults`, `builtInFuncs`,
// `colorProposals`, `selectorFuncs`, `scssAtDirectives`, `scssModuleLoaders`,
// `scssModuleBuiltIns`, `isImportPathParent`, `getCompletionForImportPath`);
// `services/lessCompletion.js` `LESSCompletion`
// (`createFunctionProposals`, `getTermProposals`, `getColorProposals`,
// `getCompletionsForDeclarationProperty`, `builtInProposals`,
// `colorProposals`); `parser/scssParser.js` (`_parseVariableDeclaration`,
// `_parseInterpolation`, `_parseMixinDeclaration`, `_parseMixinReference`,
// `_parseMixinContentDeclaration`, `_parseForStatement`, `_parseEachStatement`,
// `_parseFunctionDeclaration`, `_parseExtends`, `_parseFunctionArgument`,
// `_parseFunctionBodyDeclaration`, `_parseUse`, `_parseForward`,
// `_parseModuleMember`), `parser/lessParser.js`
// (`_parseVariableDeclaration`, `_parseInterpolation`,
// `_parsePropertyIdentifier`, `_tryParseMixinDeclaration`,
// `_tryParseMixinReference`), `parser/scssScanner.js`, `parser/lessScanner.js`,
// `parser/cssSymbolScope.js` (`ScopeBuilder.visitNode` `NodeType.For` /
// `NodeType.Each` / `FunctionParameter`, `Symbols.findSymbolsAtOffset`),
// and Monaco `src/languages/features/css/cssWorker.ts` (languageId →
// getSCSSLanguageService/getLESSLanguageService/getCSSLanguageService).
//
// Upstream references (vscode-css-languageservice 6.2.14, in the Monaco
// checkout's node_modules): `services/cssCompletion.js` `doComplete` (78),
// `getVariableProposals` (407, called at 345), `getVariableProposalsForCSSVarFunction`
// (431), `getCompletionsForFunctionArgument` (831), `VariableCollector` (1046);
// `getCompletionsForDeclarationValue` (278), `getCompletionsForStylesheet`
// (644), `getCompletionsForDeclarations` (768), `getCompletionsForSupports`
// (909), `getCompletionsForSupportsCondition` (889);
// `parser/cssParser.js` `_parseSupports` (841), `_parseSupportsCondition`
// (860), `_parseSupportsConditionInParens` (883), `_tryToParseDeclaration`
// (575), `_parseDeclaration` (416); `parser/cssNodes.js` `SupportsCondition`
// (1024), `MediaFeature` (1015), `getNodeAtOffset`/`getNodePath` (150);
// `parser/cssSymbolScope.js` `ScopeBuilder.visitCustomPropertyDeclarationNode`
// (190) and `Symbols.findSymbolsAtOffset` (207); `languageFacts/colors.js`
// `isColorString` (342); `utils/strings.js` `getLimitedString` (87).
//
// Upstream data comes from `css_completion_data.dart` (generated from the
// default `webCustomData` provider + `languageFacts`) and, for SCSS/LESS,
// `css_scss_less_completion_data.dart` (generated from `scssCompletion.js` /
// `lessCompletion.js` by `tools/generate_css_scss_less_data.mjs`), so
// completion item order, documentation, `sortText` and replace ranges follow
// the upstream service (see `test/monaco/languages/css/reference/upstream_css_reference.json`
// + `tools/capture_upstream.mjs`; the `scssCompletion` / `lessCompletion`
// sections hold the SCSS/LESS oracle).
//
// Upstream item semantics kept here:
//   * property items: `textEdit` snippet `name: ` (+ `$0;` when completing a
//     fresh declaration), `kind` property, `sortText` `d_<relevance-hex>` /
//     `x_<relevance-hex>` for `-`-prefixed vendor properties, optional
//     `editor.action.triggerSuggest` command;
//   * value enum items: `sortText` `" "` (`" x"` for `-`-prefixed values),
//     snippet insert for functional values, markdown documentation;
//   * restrictions emit items in upstream order, followed by value enums,
//     CSS-wide keywords/functions and units; unit proposals use the current
//     numeric word as insert prefix and mark the list `isIncomplete` when the
//     word is empty or fully numeric;
//   * selector completions: pseudo classes/elements as `kind: function`
//     (snippet for functional pseudos, `x` sortText for vendor-prefixed),
//     HTML5/SVG tags and existing class selectors as `kind: keyword`;
//   * top-level completions: at-directives (`kind: keyword`) + selector
//     completions without HTML5/SVG tags (upstream only skips them when
//     `isNested` is true, i.e. a rule nested in a declaration block);
//   * traversal mirrors upstream: innermost-first over the smallest node
//     containing the offset, and each handled node short-circuits the walk
//     when it produced items or the offset is past its start.
//
// Documented deviations (upstream not ported):
//   * SCSS/LESS syntax in a plain `css` document is not recognized: the
//     `$name` / `@name` / interpolation / mixin / function surfaces above only
//     run when the parse result carries `CssLanguage.scss` / `.less`
//     (`CssLanguageService(languageId: 'scss' | 'less')`). The CSS mode keeps
//     only custom-property variables;
//   * `var()` second-and-later arguments never produce proposals (upstream
//     `getCompletionsForFunctionArgument` only accepts the first argument);
//     the `var()` identifier is matched case-sensitively like upstream
//     `Identifier.matches('var')`. Custom-property *sets* (`--x: { ... }`) are
//     parsed as nested rules by the Dart parser, so they do not register as
//     variable symbols here;
//   * completion participants (`onCssProperty`, `onCssPropertyValue`,
//     `onCssURILiteralValue`, ...) and `doComplete2` path completion (file
//     system provider) are out of scope;
//   * the Monaco/VS Code client capability knob
//     `completionItem.documentationFormat` is fixed to markdown (upstream
//     defaults to markdown when the client does not advertise formats);
//   * the Dart parser keeps declaration values that upstream drops (e.g.
//     invalid `#ff` hex), so value completion inside such invalid values uses
//     the value-node range instead of upstream's default replace range.
//
// Pure Dart: `CssParseResult`, `Range`, `Position`; no Flutter, no controller,
// no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_completion_data.dart';
import 'css_data.dart';
import 'css_entry_description.dart';
import 'css_formatter.dart' show CssTextEdit;
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scss_less_completion_data.dart';
import 'css_scss_less_parser.dart';
import 'css_text_document.dart';

/// Upstream `CSSCompletion` crashes when completion reaches a
/// `FunctionArgument` of a SCSS `@content(...)` call:
/// `doComplete` / `getCompletionsForExpression` call
/// `getCompletionsForFunctionArgument(arg, func)` where `func` is the
/// `MixinContentReference` node's parent (after `Node.getParent()` skips the
/// `Nodelist` argument wrapper), and `MixinContentReference` has no
/// `getIdentifier()` method (`MixinReference` does). JavaScript throws
/// `TypeError: func.getIdentifier is not a function`; this exception carries
/// the same message so Dart callers of [CssCompletion.complete] observe the
/// same failure the Monaco CSS worker hits (wave151 ported the crash instead
/// of silently returning an empty list).
///
/// Empty argument lists / empty positional slots / an empty `$` or `#{...}`
/// argument do not create a `FunctionArgument`, so they still return an empty
/// list without throwing. Inside a `@content(...)` argument, upstream returns
/// early when a nested `Function` (offset past its name) or `Interpolation`
/// (offset past its `#`) handles the cursor first; this port mirrors those
/// conditions too (see `_throwIfScssContentArgumentCrashes`), and wave154
/// makes those non-throwing early-return offsets propose what upstream
/// proposes (interpolation variables / `var()` custom properties) by
/// visiting the captured argument subtree in `_nodePath`.
class CssCompletionException implements Exception {
  const CssCompletionException(this.message);

  final String message;

  @override
  String toString() => 'CssCompletionException: $message';
}

/// LSP `CompletionItemKind` values emitted by the CSS service.
enum CssCompletionItemKind {
  text(1),
  method(2),
  function(3),
  constructor(4),
  field(5),
  variable(6),
  classDefinition(7),
  interface(8),
  module(9),
  property(10),
  unit(11),
  value(12),
  enumValue(13),
  keyword(14),
  snippet(15),
  color(16),
  file(17),
  reference(18),
  folder(19),
  enumMember(20),
  constant(21),
  struct(22),
  event(23),
  operator(24),
  typeParameter(25);

  const CssCompletionItemKind(this.lspValue);

  final int lspValue;
}

/// LSP `InsertTextFormat` (upstream only emits snippet format explicitly).
enum CssInsertTextFormat {
  plainText(1),
  snippet(2);

  const CssInsertTextFormat(this.lspValue);

  final int lspValue;
}

/// LSP `CompletionItemTag`.
enum CssCompletionItemTag {
  deprecated(1);

  const CssCompletionItemTag(this.lspValue);

  final int lspValue;
}

/// LSP `InsertTextMode` (`CompletionItem.insertTextMode`, LSP 3.16):
/// `asIs = 1`, `adjustIndentation = 2`. The CSS service never emits it today;
/// the type mirrors the LSP `CompletionItem` shape like the other fields.
enum CssInsertTextMode {
  asIs(1),
  adjustIndentation(2);

  const CssInsertTextMode(this.lspValue);

  final int lspValue;
}

/// Completion documentation: upstream returns a `MarkupContent` (markdown)
/// object for data-entry documentation and a plain string for language-fact
/// tables (colors, CSS-wide keywords/functions copy).
class CssCompletionDocumentation {
  const CssCompletionDocumentation.markdown(this.value) : isMarkdown = true;
  const CssCompletionDocumentation.plainText(this.value) : isMarkdown = false;

  final String value;
  final bool isMarkdown;
}

/// Upstream retrigger command (`editor.action.triggerSuggest`).
class CssCompletionCommand {
  const CssCompletionCommand({
    required this.title,
    required this.command,
    this.arguments = const <Object?>[],
  });

  final String title;
  final String command;
  final List<Object?> arguments;
}

/// One CSS completion item. The required fields match what the upstream
/// service emits today; the optional LSP `CompletionItem` fields
/// (`filterText`, `insertRange`, `preselect`, `commitCharacters`,
/// `additionalTextEdits`, `command`, `data`, `insertTextMode`) mirror
/// `vscode-languageserver-types`
/// `CompletionItem` so the provider binding can forward all of them (Monaco
/// `CompletionAdapter.provideCompletionItems` maps the same set:
/// `src/languages/features/common/lspLanguageFeatures.ts:194-226`).
class CssCompletionItem {
  const CssCompletionItem({
    required this.label,
    required this.kind,
    this.textEdit,
    this.insertText,
    this.insertTextFormat,
    this.sortText,
    this.documentation,
    this.detail,
    this.command,
    this.tags,
    this.filterText,
    this.insertRange,
    this.preselect = false,
    this.commitCharacters = const <String>[],
    this.additionalTextEdits = const <CssTextEdit>[],
    this.data,
    this.insertTextMode,
  });

  final String label;
  final CssCompletionItemKind kind;

  /// LSP `CompletionItem.textEdit` (`{range, newText}`). Upstream omits it for
  /// items that only carry a snippet [insertText] (SCSS at-directives and
  /// `@use` / `@forward` module loaders).
  final CssTextEdit? textEdit;

  /// LSP `CompletionItem.insertText`; upstream sets it (with
  /// `insertTextFormat: snippet`, no `textEdit`) for SCSS at-directives and
  /// module loaders. `null` when the item relies on [textEdit].
  final String? insertText;

  final CssInsertTextFormat? insertTextFormat;
  final String? sortText;
  final CssCompletionDocumentation? documentation;
  final String? detail;
  final CssCompletionCommand? command;

  /// `null` = upstream omitted `tags`; empty list = upstream emitted `tags: []`.
  final List<CssCompletionItemTag>? tags;

  /// LSP `CompletionItem.filterText` (upstream CSS completion does not emit
  /// it today; the binding still forwards it when present).
  final String? filterText;

  /// LSP `CompletionItem.textEdit` as `InsertReplaceEdit`
  /// (`{insert, replace, newText}`): [textEdit] then carries the *replace*
  /// range and this is the *insert* range. `null` for the plain
  /// `{range, newText}` `TextEdit` shape (insert and replace coincide).
  final Range? insertRange;

  /// LSP `CompletionItem.preselect`.
  final bool preselect;

  /// LSP `CompletionItem.commitCharacters`.
  final List<String> commitCharacters;

  /// LSP `CompletionItem.additionalTextEdits` in document coordinates (the
  /// binding converts them to `MonacoTextEdit` on accept).
  final List<CssTextEdit> additionalTextEdits;

  /// LSP `CompletionItem.data` (opaque provider payload).
  final Object? data;

  /// LSP `CompletionItem.insertTextMode`.
  final CssInsertTextMode? insertTextMode;

  @override
  String toString() => 'CssCompletionItem($label, ${kind.lspValue})';
}

/// Upstream `CompletionList.itemDefaults` (always an `editRange`).
class CssCompletionItemDefaults {
  const CssCompletionItemDefaults({required this.editRange});

  final Range editRange;
}

class CssCompletionList {
  const CssCompletionList({
    required this.items,
    required this.isIncomplete,
    required this.itemDefaults,
  });

  final List<CssCompletionItem> items;
  final bool isIncomplete;
  final CssCompletionItemDefaults itemDefaults;
}

/// Document settings upstream reads per completion request.
class CssCompletionOptions {
  const CssCompletionOptions({
    this.triggerPropertyValueCompletion = true,
    this.completePropertyWithSemicolon = true,
  });

  final bool triggerPropertyValueCompletion;
  final bool completePropertyWithSemicolon;
}

/// CSS completion service (upstream `CSSCompletion.doComplete`).
class CssCompletion {
  CssCompletion({this.options = const CssCompletionOptions()});

  final CssCompletionOptions options;

  /// Completes at [position] in [parsed].
  CssCompletionList complete(CssParseResult parsed, Position position) {
    return _CssCompletionRun(parsed, position, options).run();
  }
}

const CssCompletionCommand _retriggerCommand = CssCompletionCommand(
  title: 'Suggest',
  command: 'editor.action.triggerSuggest',
);

/// SortTexts (upstream `SortTexts`).
const String _sortEnum = ' ';
const String _sortNormal = 'd';
const String _sortVendorPrefixed = 'x';
const String _sortVariable = 'z';

/// Upstream `getCurrentWord` stop characters.
const String _wordStopCharacters = ' \t\n\r":{[()]},*>+';

/// Upstream `moveCursorInsideParenthesis`: `steps()` -> `steps($1)`.
String _moveCursorInsideParenthesis(String text) {
  if (text.endsWith('()')) {
    return '${text.substring(0, text.length - 1)}\$1)';
  }
  return text;
}

/// Upstream `isDeprecated`: nonstandard/obsolete data entries.
bool _isDeprecatedEntry(CssDataEntry? entry) {
  final String? status = entry?.status;
  return status == 'nonstandard' || status == 'obsolete';
}

/// Upstream `HexColorValue` acceptance for color collection.
final RegExp _hexColorPattern = RegExp(
  r'^#([0-9A-Fa-f]{3}){1,2}$|^#([0-9A-Fa-f]{4}){1,2}$',
);

final RegExp _colorFunctionPattern = RegExp(
  r'^(rgb|rgba|hsl|hsla|hwb)$',
  caseSensitive: false,
);

/// Upstream `colors.js` `isColorString`: hex colors, named colors and the two
/// color keywords (case-insensitive), used to emit `kind: color` for custom
/// property completions whose value is a color string.
final RegExp _colorStringPattern = RegExp(
  '^(${cssNamedColors.keys.join('|')}|currentColor|transparent)\$',
  caseSensitive: false,
);

/// Upstream `strings.getLimitedString`: values shorter than 140 code units are
/// kept as written; longer values are cut to 140 plus a horizontal ellipsis.
String _limitedString(String str) {
  if (str.isEmpty) return '';
  if (str.length < 140) return str;
  return '${str.substring(0, 140)}\u2026';
}

bool _isColorString(String value) =>
    _hexColorPattern.hasMatch(value) || _colorStringPattern.hasMatch(value);

/// One CSS custom-property symbol (upstream `Symbol` with
/// `ReferenceType.Variable`, CSS subset): the declared name and the raw text of
/// its declaration value (`''` when the declaration has no value).
class _CssVariableSymbol {
  const _CssVariableSymbol(this.name, this.value);

  final String name;
  final String value;
}

/// Symbol reference types (upstream `cssSymbolScope.js` `ReferenceType`).
enum _CssReferenceType { mixin, rule, variable, function }

/// One scope symbol (upstream `Symbol`): declared name, raw value text (or
/// `null` when the declaration/parameter has no value), declaring node and
/// type. The node type drives the `argument from '<mixin>'` detail.
class _CssSymbol {
  const _CssSymbol(this.name, this.value, this.node, this.type);

  final String name;
  final String? value;
  final CssNode node;
  final _CssReferenceType type;
}

/// One lexical scope (upstream `Scope`): an offset/length span with symbols and
/// nested child scopes. `findInScope` mirrors upstream's binary-search
/// `findFirst` over child scopes, including its inclusive right boundary.
class _CssSymbolScope {
  _CssSymbolScope(this.offset, this.length);

  final int offset;
  final int length;
  _CssSymbolScope? parent;
  final List<_CssSymbolScope> children = <_CssSymbolScope>[];
  final List<_CssSymbol> symbols = <_CssSymbol>[];

  int get end => offset + length;

  void addChild(_CssSymbolScope child) {
    children.add(child);
    child.parent = this;
  }

  _CssSymbolScope? findScope(int targetOffset, int targetLength) {
    if ((offset <= targetOffset && end > targetOffset + targetLength) ||
        (offset == targetOffset && length == targetLength)) {
      return findInScope(targetOffset, targetLength);
    }
    return null;
  }

  _CssSymbolScope findInScope(int targetOffset, int targetLength) {
    final int targetEnd = targetOffset + targetLength;
    // Upstream `findFirst(children, s => s.offset > end)`: index of the first
    // child whose start is greater than the target end (or children.length).
    int idx = 0;
    while (idx < children.length && !(children[idx].offset > targetEnd)) {
      idx++;
    }
    if (idx == 0) return this;
    final _CssSymbolScope res = children[idx - 1];
    if (res.offset <= targetOffset &&
        res.offset + res.length >= targetOffset + targetLength) {
      return res.findInScope(targetOffset, targetLength);
    }
    return this;
  }
}

/// Builds the SCSS/LESS symbol table following upstream
/// `cssSymbolScope.js` `ScopeBuilder`:
///
///   * global scope + one scope per `Declarations` node;
///   * `VariableDeclaration` → Variable symbol in the scope containing the
///     declaration (value = raw expression text, or `null`);
///   * `MixinDeclaration` / `FunctionDeclaration` → Mixin / Function symbol in
///     the enclosing scope;
///   * `FunctionParameter` → Variable symbol in a child scope for the body's
///     `Declarations` (value = raw default text or `null`);
///   * `RuleSet` → Rule symbols for single-part selectors;
///   * custom-property declarations → Variable symbol in the global scope
///     (added without position check, like upstream `addCSSVariable`).
/// Upstream `Node.getParent()` skips `Nodelist` wrappers; the parameter-list
/// wrapper the SCSS/LESS parser adds for selection-range parity is
/// transparent here as well.
CssNode? _nonNodelistParent(CssNode node) {
  CssNode? parent = node.parent;
  while (parent != null && parent.type == CssNodeType.nodelist) {
    parent = parent.parent;
  }
  return parent;
}

/// Upstream `_tryParseCustomPropertyDeclaration` parses a custom-property
/// value as an `Expression` (`node.setValue`) only when the expression is
/// followed by `;` or EOF. With a closing `}` instead (no semicolon) it falls
/// back to `_parseCustomPropertyValue`, attaching a plain `Node` child (not a
/// `value`): the completion node path has no `Expression` node there, the
/// declaration does not match `findParent(NodeType.Declaration)` and the
/// symbol's value is `''` (`getValue()` is undefined).
///
/// The port parser has no separate `CustomPropertyDeclaration` node, so the
/// fallback is recognised from the AST: custom-property declaration with a
/// parsed value, no recorded semicolon, and a `}` as the next non-whitespace
/// character after the value/priority (EOF means the expression parse
/// succeeded).
bool _isCustomPropertyValueFallback(CssDeclaration declaration, String text) {
  if (!declaration.property.name.startsWith('--')) return false;
  final CssValueExpression? value = declaration.value;
  if (value == null) return false;
  if (declaration.semicolonOffset != null) return false;
  final CssPriority? priority = declaration.priority;
  int index = priority != null && priority.end > value.end
      ? priority.end
      : value.end;
  while (index < text.length) {
    final int c = text.codeUnitAt(index);
    if (c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0x0c) {
      index++;
      continue;
    }
    // Upstream `peekOne(stopTokens, SemiColon, EOF)` failed: the block closes.
    return c == 0x7d /* } */;
  }
  return false;
}

class _CssScopeBuilder {
  _CssScopeBuilder(this.global, this.text);

  final _CssSymbolScope global;
  final String text;

  void _addSymbol(
    CssNode node,
    String name,
    String? value,
    _CssReferenceType type,
  ) {
    final _CssSymbolScope? current =
        global.findScope(node.start, node.end - node.start);
    current?.symbols.add(_CssSymbol(name, value, node, type));
  }

  _CssSymbolScope? _addScope(CssNode node) {
    final int length = node.end - node.start;
    final _CssSymbolScope? current = global.findScope(node.start, length);
    if (current != null &&
        (current.offset != node.start || current.length != length)) {
      final _CssSymbolScope newScope = _CssSymbolScope(node.start, length);
      current.addChild(newScope);
      return newScope;
    }
    return current;
  }

  void _addSymbolToChildScope(
    CssNode? scopeNode,
    CssNode node,
    String name,
    String? value,
    _CssReferenceType type,
  ) {
    if (scopeNode == null) return;
    final _CssSymbolScope? current = _addScope(scopeNode);
    current?.symbols.add(_CssSymbol(name, value, node, type));
  }

  void visit(CssNode node) {
    switch (node.type) {
      case CssNodeType.variableDeclaration:
        final CssVariableDeclaration declaration =
            node as CssVariableDeclaration;
        final CssValueExpression? valueNode = declaration.value;
        _addSymbol(
          node,
          declaration.name,
          valueNode == null
              ? null
              : text.substring(valueNode.start, valueNode.end),
          _CssReferenceType.variable,
        );
        break;
      case CssNodeType.mixinDeclaration:
        final CssMixinDeclaration declaration = node as CssMixinDeclaration;
        _addSymbol(node, declaration.name, null, _CssReferenceType.mixin);
        break;
      case CssNodeType.functionDeclaration:
        final CssFunctionDeclaration declaration =
            node as CssFunctionDeclaration;
        _addSymbol(node, declaration.name, null, _CssReferenceType.function);
        break;
      case CssNodeType.functionParameter:
        final CssFunctionParameter parameter = node as CssFunctionParameter;
        // Upstream `visitFunctionParameterNode` uses
        // `node.getParent().getDeclarations()`; `Node.getParent()` skips
        // `Nodelist` wrappers, so the port resolves the owner through the
        // parameter-list wrapper added for selection-range parity.
        final CssNode? parent = _nonNodelistParent(node);
        CssDeclarations? scopeNode;
        if (parent is CssMixinDeclaration) {
          scopeNode = parent.declarations;
        } else if (parent is CssFunctionDeclaration) {
          scopeNode = parent.declarations;
        } else if (parent is CssMixinContentDeclaration) {
          // Upstream `visitFunctionParameterNode` uses
          // `node.getParent().getDeclarations()`, which is the content block
          // for `@include foo using ($a) { ... }`; parameters are added to
          // that `Declarations` scope before its body statements.
          scopeNode = parent.declarations;
        }
        _addSymbolToChildScope(
          scopeNode,
          node,
          parameter.name,
          parameter.defaultValueText,
          _CssReferenceType.variable,
        );
        break;
      case CssNodeType.declarations:
        _addScope(node);
        break;
      case CssNodeType.ruleSet:
        final CssRuleSet rule = node as CssRuleSet;
        final _CssSymbolScope? current =
            global.findScope(rule.start, rule.end - rule.start);
        final CssSelectorList? selectors = rule.selectorList;
        if (current != null && selectors != null) {
          for (final CssSelector selector in selectors.selectors) {
            if (selector.children.length != 1) continue;
            final CssNode child = selector.children.first;
            if (child.start >= text.length || child.end > text.length) continue;
            current.symbols.add(
              _CssSymbol(
                text.substring(child.start, child.end),
                null,
                selector,
                _CssReferenceType.rule,
              ),
            );
          }
        }
        break;
      case CssNodeType.declaration:
        final CssDeclaration declaration = node as CssDeclaration;
        if (declaration.property.name.startsWith('--')) {
          final CssValueExpression? valueNode = declaration.value;
          final String value =
              valueNode == null ||
                  _isCustomPropertyValueFallback(declaration, text)
              ? ''
              : text.substring(valueNode.start, valueNode.end);
          // Upstream `addCSSVariable` adds to the global scope unconditionally.
          global.symbols.add(
            _CssSymbol(
              declaration.property.name,
              value,
              declaration.property,
              _CssReferenceType.variable,
            ),
          );
        }
        break;
      case CssNodeType.atRule:
        // Upstream `cssSymbolScope.js` `ScopeBuilder.visitNode`:
        //   * `NodeType.For`: `forNode.variable` is added to the body
        //     `Declarations` scope (value `undefined`, i.e. no documentation);
        //   * `NodeType.Each`: every variable in `eachNode.getVariables()` is
        //     added to the body `Declarations` scope, in declaration order.
        // The SCSS parser stores those bindings on `CssAtRule.controlVariables`
        // (kept out of `children`); `_addSymbolToChildScope` creates/reuses the
        // same body scope the `Declarations` visit later resolves to.
        final CssAtRule atRule = node as CssAtRule;
        final CssDeclarations? block = atRule.block;
        if (block != null) {
          for (final CssNode binding in atRule.controlVariables) {
            if (binding is CssVariable) {
              _addSymbolToChildScope(
                block,
                binding,
                binding.name,
                null,
                _CssReferenceType.variable,
              );
            }
          }
        }
        break;
      default:
        break;
    }
    for (final CssNode child in node.children) {
      visit(child);
    }
  }
}

class _CssCompletionRun {
  _CssCompletionRun(this.parsed, this.position, this.options);

  final CssParseResult parsed;
  final Position position;
  final CssCompletionOptions options;

  late final CssTextDocument document = parsed.document;
  late final int offset = document.offsetAt(position);
  late final Range itemDefaultsEditRange = Range(
    position.lineNumber,
    position.column - _currentWord(parsed.text, offset).length,
    position.lineNumber,
    position.column,
  );
  late final List<CssCompletionItem> items = <CssCompletionItem>[];
  late String currentWord = _currentWord(parsed.text, offset);
  late Range defaultReplaceRange = itemDefaultsEditRange;
  bool isIncomplete = false;

  /// Language flavour of the parse tree (CSS unless the document was parsed
  /// by the SCSS/LESS completion parser).
  CssLanguage get _language => parsed.language;
  bool get _isScss => _language == CssLanguage.scss;
  bool get _isLess => _language == CssLanguage.less;
  bool get _isScssOrLess => _isScss || _isLess;

  /// Upstream `CSSCompletion.variablePrefix`: `'$'` for SCSS, `'@'` for LESS,
  /// `null` for plain CSS.
  String? get _variablePrefix => _isScss
      ? r'$'
      : _isLess
      ? '@'
      : null;

  static String _currentWord(String text, int wordOffset) {
    int i = wordOffset - 1;
    while (i >= 0 &&
        !_wordStopCharacters.contains(text.substring(i, i + 1))) {
      i--;
    }
    return text.substring(i + 1, wordOffset);
  }

  CssCompletionList run() {
    _throwIfScssContentArgumentCrashes();
    final List<CssNode> nodePath = _supportsConditionPath(
      _nodePath(parsed.stylesheet, offset),
    );
    final List<CssNode> importAdjustedPath = _importPathNodePath(nodePath);
    for (int i = importAdjustedPath.length - 1; i >= 0; i--) {
      final CssNode node = importAdjustedPath[i];
      // At-rule preludes (`@media` queries/features, generic preludes) are
      // not declarations upstream; their ident/number nodes are unhandled and
      // the walk falls through to the enclosing at-rule/stylesheet. The shared
      // parser does parse media-feature `name: value` pairs into declarations,
      // so skip those prelude nodes here instead of completing them as
      // declaration values (`@media (width: 10|)` must propose the top-level
      // list, not width units).
      if (_isInAtRulePrelude(node)) continue;
      // Upstream fallback custom-property values are plain `Node`s, not
      // `Expression`s: none of the expression/term/function handlers fire on
      // their contents; the walk falls through to the declaration value
      // completion.
      if (_isInsideFallbackCustomPropertyValue(node)) continue;
      bool handled = true;
      switch (node.type) {
        case CssNodeType.property:
          _getCompletionsForDeclarationProperty(
            node.parent is CssDeclaration
                ? node.parent as CssDeclaration
                : null,
          );
          break;
        case CssNodeType.value:
          _getCompletionsForExpression(node as CssValueExpression);
          break;
        case CssNodeType.selector:
          _getCompletionsForSelector(_enclosingRuleSet(node));
          break;
        case CssNodeType.function:
          _getCompletionsForFunctionArgument(node as CssFunction);
          break;
        case CssNodeType.declarations:
          _getCompletionsForDeclarations(node as CssDeclarations);
          break;
        case CssNodeType.ruleSet:
          _getCompletionsForRuleSet(node as CssRuleSet);
          break;
        case CssNodeType.supportsCondition:
          _getCompletionsForSupportsCondition(node as CssSupportsCondition);
          break;
        case CssNodeType.interpolation:
          // SCSS `#{...}` Interpolation nodes. (LESS interpolation is a plain
          // identifier node upstream and never reaches this handler.)
          _getCompletionsForInterpolation(node);
          break;
        case CssNodeType.variableDeclaration:
          _getCompletionsForVariableDeclaration(
            node as CssVariableDeclaration,
          );
          break;
        case CssNodeType.mixinReference:
          _getCompletionsForMixinReference(node as CssMixinReference);
          break;
        case CssNodeType.extendsReference:
          // Upstream passes the `SimpleSelector` under the cursor (or `null`
          // when the selector is missing/complete), never the whole
          // `ExtendsReference`: the replace range is the current word
          // (`.base`, `%ph`, `%` or zero-width after `@extend `), not the
          // whole `@extend ...` statement. The SCSS/LESS parser does not keep
          // selector children on `ExtendsReference`, so use the default word
          // range; rule symbols are position-independent.
          _getCompletionsForExtendsReference(null);
          break;
        case CssNodeType.stringLiteral:
          // SCSS `@use` / `@forward` import path (`getCompletionForImportPath`
          // when the cursor is inside the literal or at its end).
          handled = _getCompletionForImportPath(node);
          break;
        case CssNodeType.functionArgument:
          // Upstream `getCompletionsForFunctionArgument(node, node.getParent())`:
          // arguments of mixin references are not `var()` functions, so no
          // items are produced and the walk finishes at the argument node.
          break;
        case CssNodeType.atRule:
          if (node is CssAtRule && node.kind == CssAtRuleKind.supports) {
            _getCompletionsForSupports(node);
          } else if (node is CssAtRule &&
              _isScss &&
              node.lowerName == 'at-root' &&
              offset <= _atRootPreludeEnd(node)) {
            // Upstream parses `@at-root ...` as a RuleSet whose selector is a
            // `SelectorPlaceholder` + trailing selectors. The node path at
            // header offsets reaches a `SimpleSelector`, whose completion
            // handler calls `getCompletionsForSelector(parentRuleSet,
            // parentRuleSet.isNested())`. The port keeps a tolerant
            // `CssAtRule` (non-selector synthetic nodes for hover), so
            // dispatch the selector list here for offsets inside the header.
            _getCompletionsForSelector(
              null,
              isNestedOverride: node.parent is CssDeclarations,
            );
          } else {
            handled = false;
          }
          break;
        default:
          if (node.parent == null) {
            _getCompletionForTopLevel();
          } else {
            handled = false;
          }
      }
      if (!handled) continue;
      if (items.isNotEmpty || offset > node.start) return _finalize();
    }
    _getCompletionsForStylesheet();
    // Upstream `doComplete` tail: after the stylesheet fallback, a still-empty
    // result proposes variable symbols when the typed word starts with the
    // language's variable prefix (`$` for SCSS, `@` for LESS). This is what
    // makes `$color: red; $size: $|` (offset past the last parsed node) list
    // the document's variables.
    if (items.isEmpty && _variablePrefix != null &&
        currentWord.startsWith(_variablePrefix!)) {
      _getVariableProposals(null);
    }
    return _finalize();
  }

  /// Wave151: upstream's `@content(...)` TypeError.
  ///
  /// [CssScssLessParser] keeps `@content(...)` arguments in
  /// `CssAtRule.colorOnlyChildren` (no `FunctionArgument` children) so
  /// selection / navigation / colors keep the captured shape. Completion
  /// still has to reproduce upstream `doComplete`'s node walk for them:
  ///
  /// * the upstream node path at an offset inside a `FunctionArgument`
  ///   includes `Expression` / `FunctionArgument` children of
  ///   `MixinContentReference`; `getCompletionsForFunctionArgument(arg,
  ///   func)` reads `func.getIdentifier()`, and `MixinContentReference` has
  ///   no such method -> `TypeError: func.getIdentifier is not a function`;
  /// * upstream `getNodeAtOffset` includes nodes whose `end` equals the
  ///   offset, so the inclusive range `[start, end]` of each parsed argument
  ///   is the crash zone (e.g. `@content(1|)` / `@content($x|)` at the closing
  ///   `)`).
  /// * before reaching the argument node, upstream handles some inner nodes
  ///   first and returns when `offset > node.offset` even with zero items:
  ///   a `Function` (`rgb(...)`, `var(...)`, `calc(...)`) at an offset after
  ///   its name, and an `Interpolation` (`#{...}`) at an offset after its `#`.
  ///   Those offsets return normally (empty list or interpolation variables)
  ///   instead of crashing; at the function name's / interpolation's first
  ///   character the walk continues and crashes.
  ///
  /// Empty argument lists / empty slots / bare `$` or `#{` create no
  /// `CssFunctionArgument`, and offsets outside all arguments (`(`, `,`, `;`,
  /// after `)`) are unaffected.
  void _throwIfScssContentArgumentCrashes() {
    if (!_isScss) return;
    for (final CssAtRule atRule in _contentAtRules(parsed.stylesheet)) {
      for (final CssNode child in atRule.colorOnlyChildren) {
        if (child is! CssFunctionArgument) continue;
        if (offset < child.start || offset > child.end) continue;
        if (_hasContentEarlyReturn(child, offset)) continue;
        throw const CssCompletionException(
          'func.getIdentifier is not a function',
        );
      }
    }
  }

  Iterable<CssAtRule> _contentAtRules(CssNode root) sync* {
    if (root is CssAtRule && root.lowerName == 'content') yield root;
    for (final CssNode child in root.children) {
      yield* _contentAtRules(child);
    }
  }

  /// Whether an inner upstream-handled node inside a `@content(...)`
  /// argument short-circuits the node walk before the crashing
  /// `Expression` / `FunctionArgument` ancestor. `Function` / `Interpolation`
  /// nodes are scanned recursively (named-argument value subtrees live in
  /// `colorOnlyChildren`).
  bool _hasContentEarlyReturn(CssNode argument, int offset) {
    if (argument is CssFunction &&
        argument.start < offset &&
        offset <= argument.end) {
      return true;
    }
    if (argument is CssInterpolation &&
        argument.start < offset &&
        offset <= argument.end) {
      return true;
    }
    for (final CssNode child in argument.children) {
      if (_hasContentEarlyReturn(child, offset)) return true;
    }
    for (final CssNode child in argument.colorOnlyChildren) {
      if (_hasContentEarlyReturn(child, offset)) return true;
    }
    return false;
  }

  CssCompletionList _finalize() {
    return CssCompletionList(
      items: items,
      isIncomplete: isIncomplete,
      itemDefaults: CssCompletionItemDefaults(editRange: itemDefaultsEditRange),
    );
  }

  // -------------------------------------------------------------------------
  // Traversal handlers.
  // -------------------------------------------------------------------------

  void _getCompletionForTopLevel() {
    if (_isScss) {
      // SCSS `getCompletionForTopLevel`: scssAtDirectives, then module
      // loaders, then the CSS at-directives/selector list.
      _getCompletionForScssAtDirectives();
      for (final CssScssModule loader in cssScssModuleLoaders) {
        _addScssModuleItem(loader);
      }
    }
    for (final CssDataEntry entry in cssAtDirectiveEntries) {
      items.add(
        CssCompletionItem(
          label: entry.name,
          textEdit: CssTextEdit(
            range: _completionRange(null),
            newText: entry.name,
          ),
          documentation: _entryDocumentation(entry),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          kind: CssCompletionItemKind.keyword,
        ),
      );
    }
    _getCompletionsForSelector(null);
  }

  void _getCompletionsForStylesheet() {
    if (parsed.stylesheet.children.isEmpty) {
      _getCompletionForTopLevel();
      return;
    }
    CssNode? node;
    for (int i = parsed.stylesheet.children.length - 1; i >= 0; i--) {
      final CssNode child = parsed.stylesheet.children[i];
      if (child.start <= offset) {
        node = child;
        break;
      }
    }
    if (node == null) {
      _getCompletionForTopLevel();
      return;
    }
    if (node is CssRuleSet) {
      _getCompletionsForRuleSet(node);
      return;
    }
    if (node is CssAtRule && node.kind == CssAtRuleKind.supports) {
      // Upstream `getCompletionsForStylesheet` → `getCompletionsForSupports`
      // for a `@supports` node that is the last child before the offset.
      _getCompletionsForSupports(node);
      return;
    }
    if (node is CssAtRule &&
        parsed.language == CssLanguage.scss &&
        node.lowerName == 'at-root') {
      // Upstream's SCSS `@at-root` is a RuleSet, not an at-rule: when it is
      // the Stylesheet's last child before the offset,
      // `getCompletionsForStylesheet` → `getCompletionsForRuleSet` applies.
      // With a closed body and the cursor after it, the top-level list is
      // proposed (including the at-root's own selector classes); without
      // declarations (invalid multi-condition headers swallow/never parse a
      // body) or before the `{`, selector completion is proposed; inside the
      // body, declarations completion.
      final CssDeclarations? block = node.block;
      if (block != null) {
        final bool isAfter = block.closed && offset >= block.end;
        if (isAfter) {
          _getCompletionForTopLevel();
          return;
        }
        final bool isInSelectors = offset <= block.start;
        if (isInSelectors) {
          _getCompletionsForSelector(null, isNestedOverride: false);
          return;
        }
        _getCompletionsForDeclarations(block);
        return;
      }
      _getCompletionsForSelector(null, isNestedOverride: false);
      return;
    }
    // Other at-rules (media/keyframes/font-face/...) contribute nothing here
    // (upstream returns an empty list after an at-rule statement/block).
  }

  void _getCompletionsForRuleSet(CssRuleSet ruleSet) {
    final CssDeclarations? declarations = ruleSet.declarations;
    final bool isAfter =
        declarations != null &&
        declarations.closed &&
        offset >= declarations.end;
    if (isAfter) {
      _getCompletionForTopLevel();
      return;
    }
    final bool isInSelectors =
        declarations == null || offset <= declarations.start;
    if (isInSelectors) {
      _getCompletionsForSelector(ruleSet);
      return;
    }
    _getCompletionsForDeclarations(declarations);
  }

  void _getCompletionsForDeclarations(CssDeclarations? declarations) {
    if (declarations == null || offset == declarations.start) return;
    final CssNode? node = _findFirstChildBeforeOffset(declarations);
    if (node == null) {
      _getCompletionsForDeclarationProperty(null);
      return;
    }
    if (node is CssVariableDeclaration) {
      // SCSS/LESS variable declarations are `AbstractDeclaration`s upstream,
      // so the declarations handler treats them like declarations: before/at
      // the colon it proposes properties; after a completed `;` it proposes
      // the next property (except directly after the semicolon).
      final CssVariableDeclaration declaration = node;
      final int? colon = declaration.colonOffset;
      if (colon == null || offset <= colon) {
        // `getCompletionsForDeclarationProperty(declaration, result)`:
        // a variable declaration has no `property` field upstream; the
        // generic handler only reads `getProperty()` when building property
        // item ranges, which is null for VariableDeclaration. Recreate that
        // by passing the declaration into a property-proposal variant with a
        // null property node.
        _getCompletionsForDeclarationProperty(
          declaration,
          variableDeclaration: true,
        );
        return;
      }
      final int? semicolon = declaration.semicolonOffset;
      if (semicolon != null && semicolon < offset) {
        if (offset == semicolon + 1) return;
        _getCompletionsForDeclarationProperty(null);
        return;
      }
      // Not reachable for parsed variable declarations (their `value` is
      // handled through node-path dispatch), but keep the upstream fallthrough
      // semantics: no items.
      return;
    }
    if (node is CssDeclaration) {
      final CssDeclaration declaration = node;
      final int? colon = declaration.colonOffset;
      if (colon == null || offset <= colon) {
        _getCompletionsForDeclarationProperty(declaration);
        return;
      }
      final int? semicolon = declaration.semicolonOffset;
      if (semicolon != null && semicolon < offset) {
        // Upstream Bug 15421: don't show new properties right after a
        // semicolon.
        if (offset == semicolon + 1) return;
        _getCompletionsForDeclarationProperty(null);
        return;
      }
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    if (node is CssExtendsReference) {
      _getCompletionsForExtendsReference(null);
      return;
    }
    if (node is CssRuleSet) {
      _getCompletionsForDeclarationProperty(null);
      return;
    }
    if (currentWord.isNotEmpty && currentWord.codeUnitAt(0) == 0x40 /* @ */) {
      _getCompletionsForDeclarationProperty(null);
      return;
    }
    // Otherwise the empty result.
  }

  // -------------------------------------------------------------------------
  // `@supports` condition proposals.
  // -------------------------------------------------------------------------

  /// Upstream `getCompletionsForSupports`: inside the condition (offsets up to
  /// the block's `{`) delegate to the child `SupportsCondition`;
  /// inside/after the body upstream calls `getCompletionForTopLevel`.
  void _getCompletionsForSupports(CssAtRule supports) {
    final CssDeclarations? declarations = supports.block;
    final bool inInCondition =
        declarations == null || offset <= declarations.start;
    if (inInCondition) {
      // Upstream `supports.findFirstChildBeforeOffset(offset)`: the Supports
      // children are `[SupportsCondition, Declarations]`; a block starting at
      // or before the offset wins (and is not a SupportsCondition).
      if (declarations != null && declarations.start <= offset) return;
      final CssSupportsCondition? condition = supports.supportsCondition;
      if (condition != null && condition.start <= offset) {
        _getCompletionsForSupportsCondition(condition);
      }
      return;
    }
    _getCompletionForTopLevel();
  }

  /// Upstream `getCompletionsForSupportsCondition`:
  ///   * a declaration child completes properties before/at the colon and
  ///     values after it (even when the cursor is past the closing `)`);
  ///   * a nested `SupportsCondition` child recurses;
  ///   * otherwise an offset strictly inside `( ... )` (or after the open
  ///     paren while the group is unclosed) proposes properties with a null
  ///     declaration.
  void _getCompletionsForSupportsCondition(CssSupportsCondition condition) {
    final CssNode? child = _findFirstChildBeforeOffset(condition);
    if (child != null) {
      if (child is CssDeclaration) {
        final int? colon = child.colonOffset;
        if (colon == null || offset <= colon) {
          _getCompletionsForDeclarationProperty(child);
        } else {
          _getCompletionsForDeclarationValue(child);
        }
        return;
      }
      if (child is CssSupportsCondition) {
        _getCompletionsForSupportsCondition(child);
        return;
      }
    }
    final int? lParent = condition.lParent;
    final int? rParent = condition.rParent;
    if (lParent != null &&
        offset > lParent &&
        (rParent == null || offset <= rParent)) {
      _getCompletionsForDeclarationProperty(null);
    }
  }

  void _getCompletionsForExpression(CssValueExpression expression) {
    final CssNode? parent = expression.parent;
    // Upstream `doComplete` dispatches an `Expression` whose parent is an
    // `Interpolation` to `getVariableProposals(null)` (SCSS `#{$...}`); LESS
    // interpolations contain identifiers, not expressions.
    if (parent is CssInterpolation) {
      _getVariableProposals(null);
      return;
    }
    if (parent is CssFunctionArgument) {
      // `getCompletionsForExpression` → `getCompletionsForFunctionArgument(
      // parent, parent.getParent())`: mixin-reference arguments are not
      // `var()` calls, so this yields no items.
      return;
    }
    CssDeclaration? declaration;
    if (parent is CssDeclaration) {
      final CssDeclaration parentDeclaration = parent;
      if (!parentDeclaration.property.name.startsWith('--')) {
        declaration = parentDeclaration;
      } else {
        // Upstream `expression.findParent(nodes.NodeType.Declaration)` matches
        // the exact `Declaration` node type, which a
        // `CustomPropertyDeclaration` is not. Walk past it for an enclosing
        // real declaration (SCSS nested properties, e.g.
        // `.x { font: { --a: red; } }` finds `font`).
        CssNode? current = parentDeclaration.parent;
        while (current != null) {
          if (current is CssDeclaration &&
              !current.property.name.startsWith('--')) {
            declaration = current;
            break;
          }
          current = current.parent;
        }
      }
    }
    if (declaration == null) {
      // Upstream: expression outside a Declaration (including a custom
      // property's own `Expression`, since `CustomPropertyDeclaration` is not
      // a `Declaration` node type) → `getTermProposals(undefined, null,
      // result)`. For SCSS/LESS this proposes the language's built-in
      // functions and in-scope `@function` declarations; plain CSS adds
      // nothing (and the walk then falls through to the declaration value
      // completion when the offset equals the expression start).
      if (_isScssOrLess) _getTermProposals(null, null);
      return;
    }
    final CssNode? node = expression.findChildAtOffset(offset);
    if (node == null) {
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    if (node is CssTerm &&
        (node.kind == CssTermKind.identifier ||
            node.kind == CssTermKind.number)) {
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    // Upstream only continues for `NumericValue`/`Identifier` children;
    // other children (variables, strings, hex colors, functions,
    // interpolations) leave the result empty.
  }

  // -------------------------------------------------------------------------
  // Property proposals.
  // -------------------------------------------------------------------------

  /// Upstream `getCompletionsForDeclarationProperty`: dispatches to the
  /// SCSS/LESS wrappers (SCSS at-directives + selector functions; LESS
  /// selector completions) and then proposes the CSS property list.
  void _getCompletionsForDeclarationProperty(CssNode? declaration,
      {bool variableDeclaration = false}) {
    if (_isScss) {
      _getCompletionForScssAtDirectives();
      _getCompletionsForSelector(null, isNestedOverride: true);
    } else if (_isLess) {
      _getCompletionsForSelector(null, isNestedOverride: true);
    }
    if (declaration is CssDeclaration) {
      _getPropertyProposalsCore(
        hasDeclaration: true,
        property: declaration.property,
        colonOffset: declaration.colonOffset,
        semicolonOffset: declaration.semicolonOffset,
      );
    } else if (declaration is CssVariableDeclaration) {
      // A SCSS/LESS VariableDeclaration is an AbstractDeclaration with a
      // colon/semicolon but no `property`: upstream `getProperty()` is
      // undefined, so the edit range falls back to the default replace range
      // and `completePropertyWithSemicolon` triggers when the cursor is at
      // or past that (always-true) range end.
      _getPropertyProposalsCore(
        hasDeclaration: true,
        property: null,
        colonOffset: declaration.colonOffset,
        semicolonOffset: declaration.semicolonOffset,
      );
    } else {
      _getPropertyProposalsCore(
        hasDeclaration: false,
        property: null,
        colonOffset: null,
        semicolonOffset: null,
      );
    }
  }

  void _getPropertyProposals(CssDeclaration? declaration) {
    _getPropertyProposalsCore(
      hasDeclaration: declaration != null,
      property: declaration?.property,
      colonOffset: declaration?.colonOffset,
      semicolonOffset: declaration?.semicolonOffset,
    );
  }

  /// Upstream `getPropertyProposals`: the sorted CSS property list with
  /// `textEdit` snippets and retrigger commands.
  void _getPropertyProposalsCore({
    required bool hasDeclaration,
    CssNode? property,
    int? colonOffset,
    int? semicolonOffset,
  }) {
    for (final CssDataEntry entry in cssPropertyEntries) {
      Range range;
      String insertText;
      bool retrigger = false;
      if (hasDeclaration) {
        range = _completionRange(property);
        insertText = entry.name;
        if (colonOffset == null) {
          insertText += ': ';
          retrigger = true;
        }
      } else {
        range = _completionRange(null);
        insertText = '${entry.name}: ';
        retrigger = true;
      }
      // Empty `.selector { | }` case.
      if (!hasDeclaration && options.completePropertyWithSemicolon) {
        insertText += r'$0;';
      }
      // Cases such as `.selector { p; }` or `.selector { p:; }`.
      if (hasDeclaration && semicolonOffset == null) {
        if (options.completePropertyWithSemicolon &&
            offset >=
                document.offsetAt(
                  Position(range.endLineNumber, range.endColumn),
                )) {
          insertText += r'$0;';
        }
      }
      final int relevance = entry.relevance == null
          ? 50
          : entry.relevance!.clamp(0, 99);
      final String sortTextSuffix = (255 - relevance).toRadixString(16);
      final String sortTextPrefix = entry.name.startsWith('-')
          ? _sortVendorPrefixed
          : _sortNormal;
      if (entry.restrictions.isEmpty) retrigger = false;
      final bool withCommand =
          options.triggerPropertyValueCompletion && retrigger;
      items.add(
        CssCompletionItem(
          label: entry.name,
          documentation: _entryDocumentation(entry),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          textEdit: CssTextEdit(range: range, newText: insertText),
          insertTextFormat: CssInsertTextFormat.snippet,
          kind: CssCompletionItemKind.property,
          sortText: '$sortTextPrefix' '_$sortTextSuffix',
          command: withCommand ? _retriggerCommand : null,
        ),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Declaration value proposals.
  // -------------------------------------------------------------------------

  /// Upstream `getCompletionsForFunctionArgument` with `arg == null` (the
  /// function node itself) and with the first-argument match for `var()`.
  ///
  /// The Dart parser has no `FunctionArgument` node, so the "is this the first
  /// argument" decision is made from the argument list's text: every offset
  /// from the opening `(` through the end of the first argument expression
  /// (last node before the first top-level comma) accepts variable proposals.
  /// A `var()` with no argument nodes accepts them anywhere inside the
  /// function, matching upstream `!func.getArguments().hasChildren()`.
  void _getCompletionsForFunctionArgument(CssFunction func) {
    if (func.name != 'var') return;
    final CssArguments? arguments = func.arguments;
    if (arguments == null) return;
    if (arguments.children.isEmpty) {
      _getVariableProposalsForCSSVarFunction();
      return;
    }
    final int firstArgumentEnd = _firstArgumentEnd(arguments);
    if (offset >= arguments.start && offset <= firstArgumentEnd) {
      _getVariableProposalsForCSSVarFunction();
    }
  }

  /// End offset of the first argument expression (the last node before the
  /// first top-level comma). Whitespace before the comma is not part of the
  /// argument, so a cursor there gets no proposals (like upstream).
  int _firstArgumentEnd(CssArguments arguments) {
    final String text = parsed.text;
    final int end = arguments.end.clamp(0, text.length);
    int comma = -1;
    int parenDepth = 0;
    int bracketDepth = 0;
    // Quotes only matter for commas inside strings; track them so a string
    // argument's comma is not treated as an argument separator.
    String? quote;
    for (int i = arguments.start.clamp(0, text.length); i < end; i++) {
      final String char = text.substring(i, i + 1);
      if (quote != null) {
        if (char == '\\') {
          i++;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
      } else if (char == '(') {
        parenDepth++;
      } else if (char == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (char == '[') {
        bracketDepth++;
      } else if (char == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (char == ',' &&
          parenDepth == 0 &&
          bracketDepth == 0) {
        comma = i;
        break;
      }
    }
    int result = arguments.start;
    for (final CssNode child in arguments.children) {
      if (comma != -1 && child.start >= comma) continue;
      if (child.end > result) result = child.end;
    }
    return result;
  }

  void _getCompletionsForDeclarationValue(CssDeclaration declaration) {
    final String propertyName = declaration.property.name;
    final CssDataEntry? entry = _propertyByName(propertyName);
    // Upstream fallback custom-property declarations have no `value`
    // (`getValue()` is undefined), so the replace range falls back to the
    // current word and `collectValues` is not seeded from the declaration's
    // own text.
    CssNode? existingNode =
        _isCustomPropertyValueFallback(declaration, parsed.text)
        ? null
        : declaration.value;
    while (existingNode != null && existingNode.children.isNotEmpty) {
      final CssNode? child = _findChildAtOffset(existingNode, offset);
      if (child == null) break;
      existingNode = child;
    }
    if (entry != null) {
      for (final String restriction in entry.restrictions) {
        switch (restriction) {
          case 'color':
            _getColorProposals(existingNode);
            break;
          case 'position':
            _getKeywordProposals(existingNode, cssPositionKeywords);
            break;
          case 'repeat':
            _getKeywordProposals(existingNode, cssRepeatStyleKeywords);
            break;
          case 'line-style':
            _getKeywordProposals(existingNode, cssLineStyleKeywords);
            break;
          case 'line-width':
            _getLineWidthProposals(existingNode);
            break;
          case 'geometry-box':
            _getKeywordProposals(existingNode, cssGeometryBoxKeywords);
            break;
          case 'box':
            _getKeywordProposals(existingNode, cssBoxKeywords);
            break;
          case 'image':
            _getFunctionProposals(existingNode, cssImageFunctions);
            break;
          case 'timing-function':
            _getFunctionProposals(existingNode, cssTransitionTimingFunctions);
            break;
          case 'shape':
            _getFunctionProposals(existingNode, cssBasicShapeFunctions);
            break;
          default:
            break;
        }
      }
      _getValueEnumProposals(entry, existingNode);
      _getCssWideKeywordProposals(existingNode);
      _getUnitProposals(entry, existingNode);
    } else {
      final List<String> existingValues = _collectValues(
        declaration,
        propertyName,
      );
      for (final String value in existingValues) {
        items.add(
          CssCompletionItem(
            label: value,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: value,
            ),
            kind: CssCompletionItemKind.value,
          ),
        );
      }
    }
    // Upstream `getVariableProposals(existingNode, result)` then
    // `getTermProposals(entry, existingNode, result)` (SCSS/LESS built-ins,
    // color/selector functions where applicable, and user function symbols).
    _getVariableProposals(existingNode);
    _getTermProposals(entry, existingNode);
  }

  /// Whether [node] lies inside the value expression of a custom-property
  /// declaration that upstream parses with the plain-`Node` fallback
  /// (`_isCustomPropertyValueFallback`). Such nodes must not dispatch the
  /// expression handlers: upstream only reaches the `Declarations` handler.
  bool _isInsideFallbackCustomPropertyValue(CssNode node) {
    CssNode? current = node;
    while (current != null) {
      if (current is CssValueExpression) {
        final CssNode? parent = current.parent;
        return parent is CssDeclaration &&
            _isCustomPropertyValueFallback(parent, parsed.text);
      }
      current = current.parent;
    }
    return false;
  }

  // -------------------------------------------------------------------------
  // Custom-property variable proposals.
  // -------------------------------------------------------------------------

  /// Upstream `getVariableProposals`: custom-property symbols proposed for a
  /// declaration value as `var(--name)` (the prefix check upstream applies to
  /// `--` symbols is always true for CSS custom properties).
  void _getVariableProposals(CssNode? existingNode) {
    if (_isScssOrLess) {
      _getScopedVariableProposals(existingNode);
      return;
    }
    for (final _CssVariableSymbol symbol in _customPropertySymbols()) {
      final String value = symbol.value.isEmpty
          ? symbol.value
          : _limitedString(symbol.value);
      items.add(
        CssCompletionItem(
          label: symbol.name,
          documentation: CssCompletionDocumentation.plainText(value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: 'var(${symbol.name})',
          ),
          kind: _isColorString(value)
              ? CssCompletionItemKind.color
              : CssCompletionItemKind.variable,
          sortText: _sortVariable,
        ),
      );
    }
  }

  /// Upstream `getVariableProposalsForCSSVarFunction`: declared custom
  /// properties in document order, then referenced-only `--name` identifiers
  /// (both deduplicated by name, first occurrence wins). The textEdit replaces
  /// the current word / `itemDefaults.editRange` with the bare name and no
  /// `sortText` is emitted.
  void _getVariableProposalsForCSSVarFunction() {
    final Set<String> allReferencedVariables = <String>{};
    _visitStylesheet((CssNode node) {
      String? name;
      if (node is CssProperty && node.name.startsWith('--')) {
        name = node.name;
      } else if (node is CssTerm &&
          node.kind == CssTermKind.identifier &&
          node.value.startsWith('--')) {
        name = node.value;
      } else if (node.type == CssNodeType.tagSelector ||
          node.type == CssNodeType.identifier) {
        // Upstream `VariableCollector` collects every `Identifier` whose
        // `isCustomProperty` flag is set, i.e. every identifier token that
        // starts with `--` — not only declared property names / value terms.
        // SCSS parses a top-level `--a: red;` as a RuleSet whose selector is
        // an ElementName/Identifier (`--a`), and `. --a` / `--a:hover`
        // selectors carry the same flag; those are "referenced-only"
        // custom properties proposed by `var()` alongside declarations.
        final String nodeText = parsed.text.substring(node.start, node.end);
        if (nodeText.startsWith('--')) name = nodeText;
      }
      if (name != null && (offset < node.start || node.end < offset)) {
        allReferencedVariables.add(name);
      }
    });

    for (final _CssVariableSymbol symbol in _customPropertySymbols()) {
      if (!symbol.name.startsWith('--')) continue;
      final String value = symbol.value.isEmpty
          ? symbol.value
          : _limitedString(symbol.value);
      items.add(
        CssCompletionItem(
          label: symbol.name,
          documentation: CssCompletionDocumentation.plainText(value),
          textEdit: CssTextEdit(
            range: _completionRange(null),
            newText: symbol.name,
          ),
          kind: _isColorString(value)
              ? CssCompletionItemKind.color
              : CssCompletionItemKind.variable,
        ),
      );
      allReferencedVariables.remove(symbol.name);
    }
    for (final String name in allReferencedVariables) {
      if (!name.startsWith('--')) continue;
      items.add(
        CssCompletionItem(
          label: name,
          textEdit: CssTextEdit(
            range: _completionRange(null),
            newText: name,
          ),
          kind: CssCompletionItemKind.variable,
        ),
      );
    }
  }

  /// Upstream `ScopeBuilder.visitCustomPropertyDeclarationNode`: every
  /// `--name` declaration registers a Variable symbol in the global scope,
  /// `findSymbolsAtOffset` deduplicates by name keeping the first declaration.
  List<_CssVariableSymbol> _customPropertySymbols() {
    final List<_CssVariableSymbol> symbols = <_CssVariableSymbol>[];
    final Set<String> names = <String>{};
    _visitStylesheet((CssNode node) {
      if (node is! CssDeclaration) return;
      final String name = node.property.name;
      if (!name.startsWith('--') || !names.add(name)) return;
      final CssValueExpression? valueNode = node.value;
      final String value =
          valueNode == null || _isCustomPropertyValueFallback(node, parsed.text)
          ? ''
          : parsed.text.substring(valueNode.start, valueNode.end);
      symbols.add(_CssVariableSymbol(name, value));
    });
    return symbols;
  }

  void _getValueEnumProposals(CssDataEntry entry, CssNode? existingNode) {
    if (entry.values.isEmpty) return;
    for (final CssValueData value in entry.values) {
      String insertString = value.name;
      CssInsertTextFormat? insertTextFormat;
      if (insertString.endsWith(')')) {
        final int from = insertString.lastIndexOf('(');
        if (from != -1) {
          insertString =
              '${insertString.substring(0, from + 1)}\$1'
              '${insertString.substring(from + 1)}';
          insertTextFormat = CssInsertTextFormat.snippet;
        }
      }
      String sortText = _sortEnum;
      if (value.name.startsWith('-')) {
        sortText += _sortVendorPrefixed;
      }
      final String documentation = cssValueMarkdownDescription(value);
      items.add(
        CssCompletionItem(
          label: value.name,
          documentation: documentation.isEmpty
              ? null
              : CssCompletionDocumentation.markdown(documentation),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertString,
          ),
          sortText: sortText,
          kind: CssCompletionItemKind.value,
          insertTextFormat: insertTextFormat,
        ),
      );
    }
  }

  void _getCssWideKeywordProposals(CssNode? existingNode) {
    for (final MapEntry<String, String> keyword in cssWideKeywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
    for (final MapEntry<String, String> function in cssWideFunctions.entries) {
      final String insertText = _moveCursorInsideParenthesis(function.key);
      items.add(
        CssCompletionItem(
          label: function.key,
          documentation: function.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          kind: CssCompletionItemKind.function,
          insertTextFormat: CssInsertTextFormat.snippet,
          command: function.key.startsWith('var') ? _retriggerCommand : null,
        ),
      );
    }
  }

  void _getUnitProposals(CssDataEntry entry, CssNode? existingNode) {
    String baseWord = '0';
    if (currentWord.isNotEmpty) {
      final RegExpMatch? match = RegExp(
        r'^-?\d[\.\d+]*',
      ).firstMatch(currentWord);
      if (match != null) {
        baseWord = match.group(0)!;
        isIncomplete = baseWord.length == currentWord.length;
      }
    } else {
      isIncomplete = true;
    }
    if (existingNode != null &&
        existingNode.parent?.type == CssNodeType.term &&
        existingNode.parent is CssTerm &&
        (existingNode.parent as CssTerm).kind != CssTermKind.other) {
      // Include the unary operator when the matched node sits inside a Term.
      // (`other` terms with children are the parser's LESS lookup wrappers
      // `@map[a]`: upstream keeps the lookup identifier as the matched node,
      // so its replace range must stay the identifier, not the whole lookup.)
      existingNode = existingNode.parent;
    }
    for (final String restriction in entry.restrictions) {
      final List<String>? units = cssUnits[restriction];
      if (units == null) continue;
      for (final String unit in units) {
        final String insertText = '$baseWord$unit';
        items.add(
          CssCompletionItem(
            label: insertText,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: insertText,
            ),
            kind: CssCompletionItemKind.unit,
          ),
        );
      }
    }
  }

  void _getColorProposals(CssNode? existingNode) {
    // SCSS/LESS `getColorProposals` overrides prepend their color functions
    // before the base CSS color keyword/collected/function proposals.
    if (_isScss) {
      for (final CssScssFunctionProposal proposal in cssScssColorProposals) {
        _addScssFunctionProposal(proposal, existingNode, sortToEnd: false);
      }
    } else if (_isLess) {
      for (final CssLessFunctionProposal proposal in cssLessColorProposals) {
        _addLessFunctionProposal(proposal, existingNode, sortToEnd: false);
      }
    }
    for (final CssValueData color in cssNamedColorEntries) {
      items.add(
        CssCompletionItem(
          label: color.name,
          documentation: color.description == null
              ? null
              : CssCompletionDocumentation.plainText(color.description!),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: color.name,
          ),
          kind: CssCompletionItemKind.color,
        ),
      );
    }
    for (final MapEntry<String, String> keyword in cssColorKeywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
    for (final String color in _collectColorValues()) {
      items.add(
        CssCompletionItem(
          label: color,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: color,
          ),
          kind: CssCompletionItemKind.color,
        ),
      );
    }
    for (final CssColorFunction function in cssColorFunctions) {
      items.add(
        CssCompletionItem(
          label: function.label,
          detail: function.func,
          documentation: function.description.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.description),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: function.insertText,
          ),
          insertTextFormat: CssInsertTextFormat.snippet,
          kind: CssCompletionItemKind.function,
        ),
      );
    }
  }

  void _getKeywordProposals(
    CssNode? existingNode,
    Map<String, String> keywords,
  ) {
    for (final MapEntry<String, String> keyword in keywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
  }

  void _getLineWidthProposals(CssNode? existingNode) {
    for (final String width in cssLineWidthKeywords) {
      items.add(
        CssCompletionItem(
          label: width,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: width,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
  }

  void _getFunctionProposals(
    CssNode? existingNode,
    Map<String, String> functions,
  ) {
    for (final MapEntry<String, String> function in functions.entries) {
      final String insertText = _moveCursorInsideParenthesis(function.key);
      items.add(
        CssCompletionItem(
          label: function.key,
          documentation: function.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          kind: CssCompletionItemKind.function,
          insertTextFormat: function.key == insertText
              ? null
              : CssInsertTextFormat.snippet,
        ),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Selector proposals.
  // -------------------------------------------------------------------------

  void _getCompletionsForSelector(CssRuleSet? ruleSet,
      {bool? isNestedOverride}) {
    // SCSS `getCompletionsForSelector` override: selector functions are
    // proposed (sortText `z`) before the pseudo/tag/class proposals.
    if (_isScss) {
      for (final CssScssFunctionProposal proposal in cssScssSelectorFunctions) {
        _addScssFunctionProposal(proposal, null, sortToEnd: true);
      }
    }
    final CssNode? existingNode = _findSelectorNodeInPath();
    if (existingNode == null &&
        _hasCharacterAtPosition(offset - currentWord.length - 1, ':')) {
      // After the ':' of a pseudo selector no node is generated for just ':'.
      currentWord = ':$currentWord';
      defaultReplaceRange = Range(
        position.lineNumber,
        position.column - currentWord.length,
        position.lineNumber,
        position.column,
      );
      if (_hasCharacterAtPosition(offset - currentWord.length - 1, ':')) {
        currentWord = ':$currentWord'; // for '::'
        defaultReplaceRange = Range(
          position.lineNumber,
          position.column - currentWord.length,
          position.lineNumber,
          position.column,
        );
      }
    }
    final bool isNested = isNestedOverride ??
        (ruleSet != null && ruleSet.parent is CssDeclarations);
    for (final CssDataEntry entry in cssPseudoClassEntries) {
      final String insertText = _moveCursorInsideParenthesis(entry.name);
      items.add(
        CssCompletionItem(
          label: entry.name,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          documentation: _entryDocumentation(entry),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          kind: CssCompletionItemKind.function,
          insertTextFormat: entry.name == insertText
              ? null
              : CssInsertTextFormat.snippet,
          sortText: entry.name.startsWith(':-') ? _sortVendorPrefixed : null,
        ),
      );
    }
    for (final CssDataEntry entry in cssPseudoElementEntries) {
      final String insertText = _moveCursorInsideParenthesis(entry.name);
      items.add(
        CssCompletionItem(
          label: entry.name,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          documentation: _entryDocumentation(entry),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          kind: CssCompletionItemKind.function,
          insertTextFormat: entry.name == insertText
              ? null
              : CssInsertTextFormat.snippet,
          sortText: entry.name.startsWith('::-') ? _sortVendorPrefixed : null,
        ),
      );
    }
    if (!isNested) {
      for (final String tag in cssHtml5Tags) {
        items.add(
          CssCompletionItem(
            label: tag,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: tag,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
      for (final String element in cssSvgElements) {
        items.add(
          CssCompletionItem(
            label: element,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: element,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
    }
    final Set<String> visited = <String>{currentWord};
    for (final String selector in _collectClassSelectors()) {
      if (visited.add(selector)) {
        items.add(
          CssCompletionItem(
            label: selector,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: selector,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
    }
    if (ruleSet != null && isNested) {
      // Nested rules: upstream also offers property proposals from the
      // selector position (`getCompletionsForSelector(..., isNested)` tail).
      // The declaration-property wrapper calls this method with a null
      // ruleSet and `isNested: true`; it adds the property list itself after
      // the selector proposals, so do not duplicate it here.
      _getPropertyProposals(null);
    }
  }

  // -------------------------------------------------------------------------
  // SCSS / LESS term, mixin, variable and interpolation proposals.
  // -------------------------------------------------------------------------

  void _getCompletionForScssAtDirectives() {
    for (final CssScssAtDirective directive in cssScssAtDirectives) {
      items.add(
        CssCompletionItem(
          label: directive.label,
          kind: CssCompletionItemKind.keyword,
          insertText: directive.insertText,
          insertTextFormat: directive.isSnippet
              ? CssInsertTextFormat.snippet
              : null,
          documentation: CssCompletionDocumentation.plainText(
            directive.documentation,
          ),
        ),
      );
    }
  }

  void _addScssModuleItem(CssScssModule module) {
    items.add(
      CssCompletionItem(
        label: module.label,
        kind: CssCompletionItemKind.keyword,
        insertText: module.insertText,
        insertTextFormat:
            module.isSnippet ? CssInsertTextFormat.snippet : null,
        documentation: CssCompletionDocumentation.markdown(
          module.documentation,
        ),
      ),
    );
  }

  /// Upstream SCSS `createFunctionProposals`: the raw `func` signature gets
  /// every `$name` (optionally bracketed) turned into an escaped
  /// `\$name: ${n:default}` tab stop, one placeholder per parameter.
  String _scssFunctionInsertText(String func) {
    int counter = 1;
    return func.replaceAllMapped(RegExp(r'\[?(\$\w+)\]?'), (Match match) {
      final String name = match.group(1)!;
      final String defaultValue = cssScssVariableDefaults[name] ?? '';
      final StringBuffer placeholder = StringBuffer('\\');
      placeholder.write(name);
      placeholder.write(': \$');
      placeholder.write('{');
      placeholder.write(counter++);
      placeholder.write(':');
      placeholder.write(defaultValue);
      placeholder.write('}');
      return placeholder.toString();
    });
  }

  void _addScssFunctionProposal(
    CssScssFunctionProposal proposal,
    CssNode? existingNode, {
    required bool sortToEnd,
  }) {
    final int open = proposal.func.indexOf('(');
    final String label =
        open < 0 ? proposal.func : proposal.func.substring(0, open);
    final String? description = proposal.description;
    items.add(
      CssCompletionItem(
        label: label,
        detail: proposal.func,
        documentation: description == null
            ? null
            : CssCompletionDocumentation.plainText(description),
        textEdit: CssTextEdit(
          range: _completionRange(existingNode),
          newText: _scssFunctionInsertText(proposal.func),
        ),
        insertTextFormat: CssInsertTextFormat.snippet,
        kind: CssCompletionItemKind.function,
        sortText: sortToEnd ? _sortVariable : null,
      ),
    );
  }

  /// Upstream LESS `createFunctionProposals`: `name($0)` snippet, `example`
  /// as detail and the optional description as plain documentation.
  void _addLessFunctionProposal(
    CssLessFunctionProposal proposal,
    CssNode? existingNode, {
    required bool sortToEnd,
  }) {
    final String? description = proposal.description;
    items.add(
      CssCompletionItem(
        label: proposal.name,
        detail: proposal.example,
        documentation: description == null
            ? null
            : CssCompletionDocumentation.plainText(description),
        textEdit: CssTextEdit(
          range: _completionRange(existingNode),
          newText: '${proposal.name}(\$0)',
        ),
        insertTextFormat: CssInsertTextFormat.snippet,
        kind: CssCompletionItemKind.function,
        sortText: sortToEnd ? _sortVariable : null,
      ),
    );
  }

  /// Upstream `getTermProposals(entry, existingNode, result)`: the language's
  /// built-in functions (filtered by the property entry's restrictions), then
  /// in-scope `@function` declaration symbols via `makeTermProposal`.
  void _getTermProposals(CssDataEntry? entry, CssNode? existingNode) {
    if (_isScss) {
      for (final CssScssFunctionProposal proposal in cssScssBuiltInFunctions) {
        if (!_termTypeAllowed(proposal.type, entry)) continue;
        _addScssFunctionProposal(proposal, existingNode, sortToEnd: true);
      }
    } else if (_isLess) {
      for (final CssLessFunctionProposal proposal in cssLessBuiltInFunctions) {
        if (!_termTypeAllowed(proposal.type, entry)) continue;
        _addLessFunctionProposal(proposal, existingNode, sortToEnd: true);
      }
    }
    // Base `CSSCompletion.getTermProposals`: FunctionDeclaration symbols in
    // scope (`@function` exists in SCSS only).
    if (!_isScss) return;
    for (final _CssSymbol symbol
        in _findSymbolsAtOffset(offset, _CssReferenceType.function)) {
      final CssNode node = symbol.node;
      if (node is CssFunctionDeclaration) {
        items.add(_makeTermProposal(symbol, node.parameters, existingNode));
      }
    }
  }

  /// Upstream `getTermProposals` type filter:
  /// `!f.type || !entry.restrictions || entry.restrictions.indexOf(f.type) !== -1`.
  bool _termTypeAllowed(String? type, CssDataEntry? entry) {
    if (type == null) return true;
    if (entry == null) return true;
    return entry.restrictions.contains(type);
  }

  /// Upstream `makeTermProposal`: a function/mixin call snippet whose tab stops
  /// are the parameter names (`foo(${1:$a}, ${2:$b})`), detail signature and
  /// sortText `y` (`SortTexts.Term`).
  CssCompletionItem _makeTermProposal(
    _CssSymbol symbol,
    List<CssFunctionParameter> parameters,
    CssNode? existingNode,
  ) {
    final List<String> params = <String>[
      for (final CssFunctionParameter parameter in parameters) parameter.name,
    ];
    final StringBuffer insert = StringBuffer('${symbol.name}(');
    for (int i = 0; i < params.length; i++) {
      if (i > 0) insert.write(', ');
      insert.write('\${${i + 1}:${params[i]}}');
    }
    insert.write(')');
    return CssCompletionItem(
      label: symbol.name,
      detail: '${symbol.name}(${params.join(', ')})',
      textEdit: CssTextEdit(
        range: _completionRange(existingNode),
        newText: insert.toString(),
      ),
      insertTextFormat: CssInsertTextFormat.snippet,
      kind: CssCompletionItemKind.function,
      sortText: 'y',
    );
  }

  /// Upstream `getCompletionsForInterpolation` (SCSS `#{...}` only): once the
  /// cursor passed the two-character interpolation opener, variable symbols
  /// are proposed.
  void _getCompletionsForInterpolation(CssNode node) {
    if (offset >= node.start + 2) {
      _getVariableProposals(null);
    }
  }

  /// Upstream `getCompletionsForVariableDeclaration`: after the colon of a
  /// `$name: ...` / `@name: ...` declaration only variable symbols are
  /// proposed (no built-in functions).
  void _getCompletionsForVariableDeclaration(
    CssVariableDeclaration declaration,
  ) {
    final int? colon = declaration.colonOffset;
    if (offset != 0 && colon != null && offset > colon) {
      _getVariableProposals(declaration.value);
    }
  }

  /// Upstream `getCompletionsForMixinReference`: in-scope
  /// `MixinDeclaration` symbols as `makeTermProposal` snippets (sortText `y`).
  void _getCompletionsForMixinReference(CssMixinReference reference) {
    for (final _CssSymbol symbol
        in _findSymbolsAtOffset(offset, _CssReferenceType.mixin)) {
      final CssNode node = symbol.node;
      if (node is CssMixinDeclaration) {
        items.add(_makeTermProposal(symbol, node.parameters, null));
      }
    }
  }

  /// Upstream SCSS `getCompletionsForExtendsReference`: in-scope Rule symbols
  /// (single-part selectors) as `kind: function` items without a sortText.
  void _getCompletionsForExtendsReference(CssNode? existingNode) {
    if (!_isScss) return;
    for (final _CssSymbol symbol
        in _findSymbolsAtOffset(offset, _CssReferenceType.rule)) {
      items.add(
        CssCompletionItem(
          label: symbol.name,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: symbol.name,
          ),
          kind: CssCompletionItemKind.function,
        ),
      );
    }
  }

  /// Upstream `SCSSCompletion.getCompletionForImportPath` for a `Use` /
  /// `Forward` string literal (`isImportPathParent` includes those node
  /// types): propose the seven `sass:*` built-in modules as `kind: module`
  /// items with a single-quoted `textEdit` that replaces the whole literal
  /// node range (including its quotes).
  ///
  /// CSS `@import`, SCSS `@import` and LESS `@import` / `@import-once` string
  /// literals (plus the `url(...)` `URILiteral` form, which the CSS/SCSS/LESS
  /// parsers surface as the same `CssNodeType.stringLiteral` import-path
  /// child) hit upstream `isImportPathParent(Import)` /
  /// `getCompletionsForUriLiteralValue`. Both only forward to completion
  /// participants, and Monaco's CSS worker registers none, so upstream
  /// returns an empty list: no built-in file/path/module suggestions exist
  /// for `@import`. Return `true` so the `StringLiteral` branch short-circuits
  /// the walk instead of falling through to the top-level at-rule list.
  bool _getCompletionForImportPath(CssNode importPathNode) {
    final CssNode? parent = importPathNode.parent;
    if (parent is CssAtRule) {
      if (parent.lowerName == 'use' || parent.lowerName == 'forward') {
        for (final CssScssModule module in cssScssModuleBuiltIns) {
          items.add(
            CssCompletionItem(
              label: module.label,
              documentation: CssCompletionDocumentation.markdown(
                module.documentation,
              ),
              textEdit: CssTextEdit(
                range: _completionRange(importPathNode),
                newText: "'${module.label}'",
              ),
              kind: CssCompletionItemKind.module,
            ),
          );
        }
        return true;
      }
      if (parent.lowerName == 'import' || parent.lowerName == 'import-once') {
        return true;
      }
    }
    return false;
  }

  /// Upstream `getVariableProposals` under SCSS/LESS: `findSymbolsAtOffset`
  /// walks from the innermost scope up to the global one, deduplicating by
  /// name (inner scopes shadow outer ones). Custom properties keep the
  /// `var(--name)` insertText; `--` values that are color strings report
  /// `kind: color`; mixin/function parameters carry the
  /// `argument from '<mixin>'` detail.
  void _getScopedVariableProposals(CssNode? existingNode) {
    final List<_CssSymbol> symbols =
        _findSymbolsAtOffset(offset, _CssReferenceType.variable);
    for (final _CssSymbol symbol in symbols) {
      final String insertText = symbol.name.startsWith('--')
          ? 'var(${symbol.name})'
          : symbol.name;
      String? documentationValue;
      final String? rawValue = symbol.value;
      if (rawValue == null) {
        documentationValue = null;
      } else if (rawValue.isEmpty) {
        documentationValue = '';
      } else {
        documentationValue = _limitedString(rawValue);
      }
      String? detail;
      final CssNode node = symbol.node;
      // `Node.getParent()` upstream skips `Nodelist` wrappers; the
      // parameter-list wrapper added for selection parity is transparent
      // here too.
      final CssNode? owner = _nonNodelistParent(node);
      if (node is CssFunctionParameter && owner is CssMixinDeclaration) {
        detail = "argument from '${owner.name}'";
      }
      items.add(
        CssCompletionItem(
          label: symbol.name,
          detail: detail,
          documentation: documentationValue == null
              ? null
              : CssCompletionDocumentation.plainText(documentationValue),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          kind:
              documentationValue != null &&
                  _isColorString(documentationValue)
              ? CssCompletionItemKind.color
              : CssCompletionItemKind.variable,
          sortText: _sortVariable,
        ),
      );
    }
  }

  /// Lazy SCSS/LESS symbol table for this completion run.
  late final _CssSymbolScope _symbolRoot = _buildSymbolRoot();

  _CssSymbolScope _buildSymbolRoot() {
    final _CssSymbolScope root = _CssSymbolScope(0, 0x7fffffff);
    _CssScopeBuilder(root, parsed.text).visit(parsed.stylesheet);
    return root;
  }

  List<_CssSymbol> _findSymbolsAtOffset(
    int targetOffset,
    _CssReferenceType type,
  ) {
    final List<_CssSymbol> result = <_CssSymbol>[];
    final Set<String> names = <String>{};
    _CssSymbolScope? scope = _symbolRoot.findScope(targetOffset, 0);
    while (scope != null) {
      for (final _CssSymbol symbol in scope.symbols) {
        if (symbol.type == type && names.add(symbol.name)) {
          result.add(symbol);
        }
      }
      scope = scope.parent;
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // Helpers.
  // -------------------------------------------------------------------------

  Range _completionRange(CssNode? existingNode) {
    if (existingNode != null &&
        existingNode.start <= offset &&
        offset <= existingNode.end) {
      final Position start = document.positionAt(existingNode.start);
      final Position end = document.positionAt(existingNode.end);
      if (start.lineNumber == end.lineNumber) {
        return Range(
          start.lineNumber,
          start.column,
          end.lineNumber,
          end.column,
        );
      }
    }
    return defaultReplaceRange;
  }

  bool _hasCharacterAtPosition(int checkOffset, String character) {
    return checkOffset >= 0 &&
        checkOffset < parsed.text.length &&
        parsed.text.substring(checkOffset, checkOffset + 1) == character;
  }

  CssDataEntry? _propertyByName(String name) {
    for (final CssDataEntry entry in cssPropertyEntries) {
      if (entry.name == name) return entry;
    }
    return null;
  }

  CssNode? _findFirstChildBeforeOffset(CssNode parent) {
    for (int i = parent.children.length - 1; i >= 0; i--) {
      final CssNode child = parent.children[i];
      if (child.start <= offset) return child;
    }
    return null;
  }

  CssNode? _findChildAtOffset(CssNode parent, int targetOffset) {
    final CssNode? child = _findFirstChildBeforeOffset(parent);
    if (child != null && child.end >= targetOffset) return child;
    return null;
  }

  CssNode? _findSelectorNodeInPath() {
    final List<CssNode> path = _nodePath(parsed.stylesheet, offset);
    for (int i = path.length - 1; i >= 0; i--) {
      final CssNode node = path[i];
      switch (node.type) {
        case CssNodeType.pseudoSelector:
        case CssNodeType.idSelector:
        case CssNodeType.classSelector:
          return node;
        case CssNodeType.tagSelector:
          if (!_isInternalNameNode(node)) return node;
          break;
        default:
          break;
      }
    }
    return null;
  }

  /// End offset of the SCSS `@at-root` header (the at-rule prelude with
  /// trailing whitespace before the body `{` excluded).
  int _atRootPreludeEnd(CssAtRule atRule) {
    final String text = parsed.text;
    int end = atRule.block?.start ?? atRule.end;
    if (end > text.length) end = text.length;
    while (end > atRule.start) {
      final int c = text.codeUnitAt(end - 1);
      if (c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0x0c) {
        end--;
      } else {
        break;
      }
    }
    return end;
  }

  bool _isInternalNameNode(CssNode node) {
    final CssNodeType? parentType = node.parent?.type;
    return parentType == CssNodeType.classSelector ||
        parentType == CssNodeType.idSelector ||
        parentType == CssNodeType.pseudoSelector ||
        parentType == CssNodeType.attributeSelector;
  }

  /// Whether [node] belongs to an at-rule prelude subtree (`prelude`,
  /// `mediaQueryList`, `mediaQuery`, `mediaFeature`, `preludeTerm`), i.e. it
  /// sits before the at-rule's block and is not a declaration in the upstream
  /// AST. `@supports` condition nodes are not prelude nodes: completion swaps
  /// in the upstream-shaped `CssSupportsCondition` path for those.
  bool _isInAtRulePrelude(CssNode node) {
    CssNode? current = node;
    while (current != null) {
      if (current is CssAtRule) return false;
      switch (current.type) {
        case CssNodeType.prelude:
        case CssNodeType.preludeTerm:
        case CssNodeType.mediaQueryList:
        case CssNodeType.mediaQuery:
        case CssNodeType.mediaFeature:
          return true;
        default:
          break;
      }
      current = current.parent;
    }
    return false;
  }

  CssRuleSet? _enclosingRuleSet(CssNode node) {
    CssNode? current = node.parent;
    while (current != null) {
      if (current is CssRuleSet) return current;
      current = current.parent;
    }
    return null;
  }

  /// Upstream `collectValues`: other declarations with the same (case
  /// sensitive) property name contribute their identifier/number/hex values.
  List<String> _collectValues(
    CssDeclaration declaration,
    String propertyName,
  ) {
    final Set<String> entries = <String>{};
    _visitStylesheet((CssNode node) {
      if (node is CssDeclaration &&
          !identical(node, declaration) &&
          node.property.name == propertyName) {
        // Upstream's fallback custom-property declaration has no `value`
        // (`getValue()` undefined), so its text never contributes to
        // `collectValues` of another declaration with the same name.
        if (_isCustomPropertyValueFallback(node, parsed.text)) return;
        final CssValueExpression? value = node.value;
        if (value != null) {
          value.walk((CssNode valueNode) {
            if (valueNode is CssTerm) {
              if (valueNode.kind == CssTermKind.identifier ||
                  valueNode.kind == CssTermKind.number ||
                  valueNode.kind == CssTermKind.hash) {
                entries.add(valueNode.value);
              }
            }
          });
        }
      }
    });
    return entries.toList(growable: false);
  }

  /// Upstream `ColorValueCollector`: hex colors and rgb/rgba/hsl/hsla/hwb
  /// function calls before/after the request offset.
  List<String> _collectColorValues() {
    final Set<String> entries = <String>{};
    _visitStylesheet((CssNode node) {
      String? text;
      if (node is CssTerm && node.kind == CssTermKind.hash) {
        if (_hexColorPattern.hasMatch(node.value)) text = node.value;
      } else if (node is CssFunction &&
          _colorFunctionPattern.hasMatch(node.name)) {
        text = parsed.text.substring(node.start, node.end);
      }
      if (text == null) return;
      if (offset < node.start || node.end < offset) {
        entries.add(text);
      }
    });
    return entries.toList(growable: false);
  }

  /// Upstream `styleSheet.accept` collecting `SimpleSelector`s starting with
  /// `.` (the walk does not descend into selector compounds twice).
  List<String> _collectClassSelectors() {
    final Set<String> selectors = <String>{};
    void visit(CssNode node) {
      if (node is CssSelector) {
        for (final CssNode child in node.children) {
          if (child.type == CssNodeType.combinator) continue;
          final int start = child.start;
          final int end = child.end;
          if (end <= parsed.text.length && start < end) {
            final String text = parsed.text.substring(start, end);
            if (text.startsWith('.')) selectors.add(text);
          }
        }
        return;
      }
      if (node is CssAtRule &&
          _isScss &&
          node.lowerName == 'at-root') {
        // Upstream's at-root header is a RuleSet selector: its trailing
        // `SimpleSelector` children contribute `.class...` labels to the
        // selector completion list (e.g. `@at-root .a-#{$x}` proposes
        // `.a-#{$x}`; `@at-root .a, .b` proposes `.a` and `.b`).
        List<CssNode> wrappers = <CssNode>[];
        for (final CssNode child in node.children) {
          if (child.type == CssNodeType.nodelist) {
            wrappers.addAll(
              child.children.where(
                (CssNode c) => c.type == CssNodeType.compoundSelector,
              ),
            );
            if (wrappers.isNotEmpty) break;
          }
        }
        if (wrappers.isEmpty) {
          wrappers.addAll(
            node.children.where(
              (CssNode c) => c.type == CssNodeType.compoundSelector,
            ),
          );
        }
        for (final CssNode wrapper in wrappers) {
          for (final CssNode part in wrapper.children) {
            if (part.type == CssNodeType.preludeTerm ||
                part.type == CssNodeType.combinator) {
              continue;
            }
            final String text = parsed.text.substring(part.start, part.end);
            if (text.startsWith('.')) selectors.add(text);
          }
        }
      }
      for (final CssNode child in node.children) {
        visit(child);
      }
    }

    visit(parsed.stylesheet);
    return selectors.toList(growable: false);
  }

  /// Walks the stylesheet in upstream AST order, including the completion-only
  /// `@supports` condition trees (upstream these are children of the Supports
  /// node: condition first, then the body's declarations). The shared parser's
  /// prelude nodes are skipped for `@supports` at-rules so a condition
  /// declaration is not visited twice.
  void _visitStylesheet(void Function(CssNode node) visit) {
    void walk(CssNode node) {
      visit(node);
      if (node is CssAtRule && node.kind == CssAtRuleKind.supports) {
        final CssSupportsCondition? condition = node.supportsCondition;
        if (condition != null) walk(condition);
        for (final CssNode child in node.children) {
          if (identical(child, node.prelude)) continue;
          walk(child);
        }
        return;
      }
      for (final CssNode child in node.children) {
        walk(child);
      }
    }

    walk(parsed.stylesheet);
  }

  List<CssNode> _nodePath(CssNode root, int targetOffset) {
    CssNode? candidate;
    void visit(CssNode node) {
      if (node.start <= targetOffset && targetOffset <= node.end) {
        final int length = node.end - node.start;
        if (candidate == null ||
            length <= candidate!.end - candidate!.start) {
          candidate = node;
        }
        for (final CssNode child in node.children) {
          visit(child);
        }
        // SCSS `@content(...)` arguments are kept out of `children` so
        // selection ranges / document colors keep the captured shape, but
        // upstream's completion node path does reach the argument subtree
        // (`Expression` / `FunctionArgument` / `Function` / `Interpolation`):
        // after the crash check, the non-throwing offsets propose
        // interpolation variables / `var()` custom properties there.
        if (node is CssAtRule && node.lowerName == 'content') {
          for (final CssNode child in node.colorOnlyChildren) {
            visit(child);
          }
        }
      }
    }

    visit(root);
    final List<CssNode> path = <CssNode>[];
    CssNode? current = candidate;
    while (current != null) {
      path.insert(0, current);
      current = current.parent;
    }
    return path;
  }

  /// CSS `@import` keeps the generic at-rule prelude (`prelude` -> `term`
  /// children, used by navigation) alongside the import-path
  /// `StringLiteral` child. The prelude's inner argument term is shorter than
  /// the literal span, so it wins `_nodePath`, is skipped as a prelude node,
  /// and completion would fall back to the top-level list. Upstream's
  /// `URILiteral` has its own argument child and dispatches the literal
  /// handler. When the offset lies inside an `@import` literal child, replace
  /// the prelude segment with `[.., atRule, literal]` so the import-path
  /// handler short-circuits to the upstream empty list.
  List<CssNode> _importPathNodePath(List<CssNode> nodePath) {
    CssAtRule? importRule;
    int importIndex = -1;
    for (int i = nodePath.length - 1; i >= 0; i--) {
      final CssNode node = nodePath[i];
      if (node is CssAtRule &&
          (node.lowerName == 'import' || node.lowerName == 'import-once')) {
        importRule = node;
        importIndex = i;
        break;
      }
    }
    if (importRule == null) return nodePath;
    CssNode? literal;
    for (final CssNode child in importRule.children) {
      if (child.type == CssNodeType.stringLiteral &&
          child.start <= offset &&
          offset <= child.end) {
        literal = child;
        break;
      }
    }
    if (literal == null) return nodePath;
    final List<CssNode> result = nodePath.sublist(0, importIndex + 1);
    result.add(literal);
    return result;
  }

  /// Replaces the generic prelude subtree below an enclosing `@supports`
  /// at-rule with its upstream-shaped `CssSupportsCondition` path when the
  /// offset is inside the at-rule's condition (before its block's `{`).
  ///
  /// The shared parser keeps a selection/navigation-friendly prelude
  /// (`prelude` → `mediaFeature` → `declaration`) while completion needs the
  /// upstream node chain (`SupportsCondition` groups and its declarations,
  /// which exist even for empty values and carry full expression/function
  /// children). Nodes outside the supports condition keep the generic path.
  List<CssNode> _supportsConditionPath(List<CssNode> nodePath) {
    CssAtRule? supports;
    int supportsIndex = -1;
    for (int i = nodePath.length - 1; i >= 0; i--) {
      final CssNode node = nodePath[i];
      if (node is CssAtRule && node.kind == CssAtRuleKind.supports) {
        supports = node;
        supportsIndex = i;
        break;
      }
    }
    if (supports == null) return nodePath;
    final CssDeclarations? block = supports.block;
    if (block != null && offset >= block.start) return nodePath;
    final CssSupportsCondition? condition = supports.supportsCondition;
    if (condition == null) return nodePath;
    final List<CssNode> result = nodePath.sublist(0, supportsIndex + 1);
    result.addAll(_nodePath(condition, offset));
    return result;
  }

  CssCompletionDocumentation? _entryDocumentation(CssDataEntry entry) {
    final String markdown = cssEntryMarkdownDescription(entry);
    if (markdown.isEmpty) return null;
    return CssCompletionDocumentation.markdown(markdown);
  }
}
