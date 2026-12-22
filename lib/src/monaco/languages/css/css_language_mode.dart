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
// Completion and a contained validation slice are claimed for SCSS/LESS (see
// `css_scss_less_parser.dart`, `css_completion.dart` and
// `css_diagnostics.dart`); formatting, symbols, folding, selection, colors,
// hover and navigation remain CSS-only in this slice.

/// The language flavour of a [CssParseResult] / completion request.
enum CssLanguage { css, scss, less }
