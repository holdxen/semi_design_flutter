// CSS built-in language core (WP8-I, first slice).
//
// Pure-Dart language features for `css`, independent of the controller, UI and
// worker:
//
//   css_language_metadata.dart   registration metadata + LanguageConfiguration
//   css_scanner.dart             CSS tokenizer (comments, strings, offsets)
//   css_parser.dart              AST + parse errors (rules/selectors/at-rules)
//   css_diagnostics.dart         options, diagnostic records, codes
//   css_validator.dart           parse + lint validation
//   css_formatter.dart           document/range formatting (upstream port)
//   css_document_symbols.dart    hierarchical + flat document symbols
//   css_folding.dart             folding ranges (blocks/comments/regions)
//   css_selection_ranges.dart    selection-range chains
//   css_colors.dart              document colors + presentations
//   css_completion.dart          completion (properties/values/at-rules/
//                                pseudo selectors, SCSS/LESS terms/variables/
//                                interpolation/mixins) + item defaults
//   css_completion_data.dart     generated data-provider entries (docs, value
//                                enums, browser support, language facts)
//   css_scss_less_parser.dart    completion-oriented SCSS/LESS parser + AST
//                                nodes (variables, interpolation, mixins,
//                                functions, extends) and symbol scope shapes
//   css_scss_less_completion_data.dart
//                                generated SCSS/LESS function/at-directive data
//   css_language_mode.dart       `CssLanguage` mode (css / scss / less)
//   css_entry_description.dart   upstream markdown/plaintext documentation
//   css_hover.dart               hover (property/at-rule docs, selector markup)
//   css_navigation.dart          definitions/references/highlights/rename
//   css_navigation_ast.dart      upstream-shaped AST used by navigation
//   css_document_links.dart      document links + file-import resolution
//                                (CSS/SCSS/LESS, `toPathVariations`,
//                                `node_modules`, `importAliases`)
//   css_uri.dart                 vscode-uri / posix path subset for links
//   css_selector_printing.dart   selector element skeleton + specificity
//   css_data.dart                generated property/at-rule/color names
//   css_text_document.dart       offset <-> position helpers
//   css_language_service.dart    facade over the above (text in, values out)
//   css_provider_bindings.dart   adapters to the existing provider interfaces,
//                                MarkerService and debounced diagnostics
//   css_bindings.dart            explicit integration import
//
// This barrel is pure Dart (no `package:flutter`, no controller, no
// `Document`): the parser, formatter, symbols, folding, selection, colors,
// completion, hover and validation operate on plain `String` text and 1-based
// `Range`/`Position` values. `css_provider_bindings.dart` is the integration seam that adapts
// results to the existing provider types; import `css_bindings.dart`
// explicitly so the pure core stays isolate-safe without Flutter/Document.
//
// Upstream baseline: Monaco 0.57.0 `src/languages/features/css` +
// `src/languages/definitions/css` + `vscode-css-languageservice@6.2.14` (the
// package in the Monaco checkout's node_modules) + VS Code CSS
// `language-configuration.json`. Canonical expectations captured from that
// implementation live in
// `test/monaco/languages/css/reference/upstream_css_reference.json`
// (regenerate with `test/monaco/languages/css/tools/capture_upstream.mjs`).
//
// Not in this slice: code actions, on-type formatting,
// tokenization (existing `css_tokenizer.dart`), a real worker/isolate
// transport, controller/UI wiring, and the unimplemented lint rules listed in
// `css_diagnostics.dart`. CSS custom-property completions (`var(--name)`
// first-argument proposals and `--name` proposals appended to declaration
// values) are implemented in `css_completion.dart`.
//
// SCSS/LESS completion is implemented for `languageId` `scss` / `less`
// (`CssLanguageService(languageId: ...)`): `$name`/`@name` variables and
// scopes, `#{...}`/`@{...}` interpolation, `@mixin`/`@include`/`@function`/
// `@extend`, `.mixin()`/`#mixin()`, SCSS/LESS built-in/color/selector
// functions, SCSS at-directives/module loaders and the SCSS/LESS property/
// top-level/selector lists, `@for`/`@each` loop bindings in the body scope,
// `@use`/`@forward` string-literal import-path module builtins
// (`sass:math` …; no module-member completion exists upstream) and
// `@include ... using (...)` content-block parameters. SCSS/LESS validation is
// a contained slice over
// the same parser: upstream's shared `CSSValidation` pipeline (parse errors
// first, then lint; `source` = `scss`/`less`) with the syntax errors captured
// in `reference/upstream_scss_less_validation_reference.json` (see
// `css_diagnostics.dart` for coverage; wave139 closed the last 10 broad-probe
// residuals and all 614 captured fixtures are `covered: true`, with the
// remaining non-oracle gaps listed there). SCSS/LESS document symbols
// (`findDocumentSymbols2` + flat `findDocumentSymbols`) and folding ranges
// (`getFoldingRanges`) are ported in wave140 over the SCSS/LESS parser AST;
// the oracle is `test/monaco/languages/css/reference/
// upstream_scss_less_symbols_folding_reference.json` (52 symbol cases, all
// covered parity after wave151 closed the three keyframes parser-level
// deviations; 30 folding cases all covered). Wave141 ports SCSS/LESS document
// colors and a contained
// selection-range slice (parameter-list `Nodelist` wrappers, LESS `.mixin`
// inner identifiers; wave150 closes the remaining parser-shape deviations so
// `upstream_scss_less_selection_colors_reference.json` records 217/217 color
// cases and 62/62 selection cases as covered parity; wave153 adds SCSS
// `@at-root` interpolation / selector lists, LESS selector-level guards and
// SCSS module preludes / `@include module.mixin`).
// Wave142 ports SCSS/LESS hover over the same parser AST (`css_hover.dart`,
// `css_selector_printing.dart`; oracle
// `upstream_scss_less_hover_reference.json`: 835 cases, all covered parity
// after wave158; wave151 verified the upstream `PseudoSelector` hover data
// branch is unreachable dead code; wave158 drives invalid `@at-root` header
// hovers from the recovered selector wrapper). Wave143 ports SCSS/LESS navigation
// (`css_navigation.dart` / `css_navigation_ast.dart`; oracle
// `upstream_scss_less_navigation_reference.json`: 37 fixtures / 3,446
// positions, all covered parity after wave147 closed the LESS block-level
// `&:extend(...)` deviation). Formatting is shared with CSS: upstream's
// CSS/SCSS/LESS language services all use the same parser-independent
// `format` (`cssFormatter.js` + `beautify-css.js`), and `CssLanguageService`
// delegates to the same `CssFormatter` for every language id; wave153 pins
// `reference/upstream_scss_less_formatting_reference.json` for SCSS/LESS
// document and range formatting. `css_scss_less_parser.dart` is a
// completion-oriented parser, not a full port. See `css_completion.dart` for
// the exact completion surface and
// remaining gaps (participant-only `doComplete2` paths, completion items
// inside complete `@content(...)` arguments, the client capability knob, ...).
// Navigation deviations (custom-property sets, grid-line names, unicode
// ranges) are listed in `css_navigation.dart`.
//
// Wave145 ports document links / file import resolution
// (`css_document_links.dart`, `css_uri.dart`): CSS `url()` / `@import`; SCSS
// `@import` / `@use` / `@forward` with the `toPathVariations` probe order
// (partials, `index` / `_index`, `.scss` / `.css`), the `sass:` short-circuit
// and `~module` resolution through `node_modules`; LESS `@import` / `url()`;
// and `importAliases` fallbacks. The oracle is
// `reference/upstream_css_document_links_reference.json` (19 sync + 20 async
// fixtures, 22 path-variation cases; see `css_document_links.dart` for the
// `fileSystemProvider` / `DocumentContext` hosting contract).

export 'css_colors.dart';
export 'css_completion.dart';
export 'css_completion_data.dart';
export 'css_document_links.dart';
export 'css_language_mode.dart';
export 'css_scss_less_completion_data.dart';
export 'css_scss_less_parser.dart';
export 'css_data.dart';
export 'css_diagnostics.dart';
export 'css_document_symbols.dart';
export 'css_folding.dart';
export 'css_entry_description.dart';
export 'css_formatter.dart';
export 'css_hover.dart';
export 'css_language_metadata.dart';
export 'css_language_service.dart';
export 'css_navigation.dart';
export 'css_navigation_ast.dart';
export 'css_parser.dart';
export 'css_scanner.dart';
export 'css_selection_ranges.dart';
export 'css_selector_printing.dart';
export 'css_text_document.dart';
export 'css_uri.dart';
