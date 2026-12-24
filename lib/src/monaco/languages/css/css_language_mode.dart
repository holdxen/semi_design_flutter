// Language modes for the CSS language core.
//
// Upstream `vscode-css-languageservice` exposes three language services that
// share the CSS data/validation/formatting tables but use different
// parsers/completions (`getCSSLanguageService` / `getSCSSLanguageService` /
// `getLESSLanguageService`, selected by Monaco's CSS worker from the model's
// languageId).
//
// This port models the completion/parser slice of that split:
//   * [css]: the CSS parser and CSS completion (the original ported surface);
//   * [scss]: `$name` variables, `#{...}` interpolation, `@mixin`/`@include`,
//     `@function`, `@extend`, SCSS built-in/color/selector functions,
//     `scssAtDirectives`, `scssModuleLoaders`;
//   * [less]: `@name` variables, `@{...}`/`${...}` interpolation in
//     selectors/property names, `.mixin()`/`#mixin()` declarations and
//     references, LESS built-in/color functions.
//
// Completion, a contained validation slice, document symbols (hierarchical
// and flat), folding ranges, document colors and a contained slice of
// selection ranges are claimed for SCSS/LESS (see `css_scss_less_parser.dart`,
// `css_completion.dart`, `css_diagnostics.dart`, `css_document_symbols.dart`,
// `css_folding.dart`, `css_colors.dart`, `css_selection_ranges.dart`; wave140
// oracle: `upstream_scss_less_symbols_folding_reference.json`; wave141 oracle:
// `upstream_scss_less_selection_colors_reference.json`). Hover is claimed for
// SCSS/LESS since wave142 (`upstream_scss_less_hover_reference.json`);
// navigation is claimed for SCSS/LESS since wave143
// (`upstream_scss_less_navigation_reference.json`: 37 fixtures / 3,446
// positions, all covered parity after wave147). Formatting is shared by all
// three: upstream `getCSSLanguageService` / `getSCSSLanguageService` /
// `getLESSLanguageService` expose the same AST-independent `format`, and
// `CssLanguageService.format` / `formatRange` run it for every language id;
// wave153 captures SCSS/LESS formatting in
// `upstream_scss_less_formatting_reference.json`.

/// The language flavour of a [CssParseResult] / completion request.
enum CssLanguage { css, scss, less }
