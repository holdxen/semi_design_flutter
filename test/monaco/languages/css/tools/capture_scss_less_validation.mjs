#!/usr/bin/env node
// Captures the upstream `doValidation` oracle for SCSS / LESS.
//
// Upstream: Monaco 0.57.0 (`src/languages/features/css`) drives
// `vscode-css-languageservice@6.2.14` from the Monaco checkout's
// `node_modules`. The worker picks `getSCSSLanguageService` /
// `getLESSLanguageService` by `languageId` and configures the same
// `cssDefaults.options` (validate + lint) as for CSS. All three services
// share one `CSSValidation` implementation:
//
//   doValidation(document, stylesheet)
//     -> ParseErrorCollector.entries(stylesheet)  // parser AST markers
//     -> LintVisitor.entries(stylesheet, document, lint, cssDataManager)
//
// So SCSS/LESS diagnostics differ from CSS only through what their parsers
// accept/reject and through `document.languageId` (the diagnostic `source`).
// This script records the exact upstream diagnostics for a fixture list of
// SCSS/LESS documents (valid syntax, lint rules, parser errors, line
// comments and URL values). Dart tests never run Node; they compare the
// pure-Dart port against this captured data.
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_validation.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_validation.mjs
//
// Coordinates are 1-based (upstream LSP ranges are 0-based and shifted +1).
// Diagnostic codes are upstream string codes. `covered` marks fixtures the
// Dart port claims parity for; `covered:false` fixtures document known
// deviations (see the `note`) and must NOT match upstream yet.

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const ls = require('vscode-css-languageservice');
const cssServicePkg = require('vscode-css-languageservice/package.json');
const checkoutPkg = require(path.join(checkout, 'package.json'));
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_scss_less_validation_reference.json'
);

// Monaco `cssDefaults.options.lint` (src/languages/features/css/register.ts,
// Monaco 0.57). `unknownAtRules` keeps the lintRules default (`warning`).
const LINT_OPTIONS = {
  compatibleVendorPrefixes: 'ignore',
  vendorPrefix: 'warning',
  duplicateProperties: 'warning',
  emptyRules: 'warning',
  importStatement: 'ignore',
  boxModel: 'ignore',
  universalSelector: 'ignore',
  zeroUnits: 'ignore',
  fontFaceProperties: 'warning',
  hexColorLength: 'error',
  argumentsInColorFunction: 'error',
  unknownProperties: 'warning',
  ieHack: 'ignore',
  unknownVendorSpecificProperties: 'ignore',
  propertyIgnoredDueToDisplay: 'warning',
  important: 'ignore',
  float: 'ignore',
  idSelector: 'ignore',
};

// Mirrors Monaco's CSS worker: the SCSS/LESS service is selected by
// languageId and configured with the shared CSS validation settings.
function createService(languageId) {
  const options = { useDefaultDataProvider: true };
  const service =
    languageId === 'scss'
      ? ls.getSCSSLanguageService(options)
      : ls.getLESSLanguageService(options);
  service.configure({
    validate: true,
    lint: LINT_OPTIONS,
    data: { useDefaultDataProvider: true },
  });
  return service;
}

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function severityName(sev) {
  switch (sev) {
    case 1:
      return 'error';
    case 2:
      return 'warning';
    case 3:
      return 'info';
    case 4:
      return 'hint';
    default:
      throw new Error(`unexpected DiagnosticSeverity ${sev}`);
  }
}

// [name, language, text, covered?, note?]
const VALIDATION_CASES = [
  // -- valid SCSS ---------------------------------------------------------
  ['scss_valid_variables', 'scss', '$color: red;\n$width: 10px;\na { color: $color; width: $width; }', true],
  ['scss_valid_nesting', 'scss', 'a { color: red; &:hover { color: blue; } .b { color: green; } }', true],
  ['scss_valid_mixin', 'scss', '@mixin rounded($r: 4px) { border-radius: $r; }\n.a { @include rounded(8px); }', true],
  ['scss_valid_interpolation', 'scss', '$name: foo;\n.a-#{$name} { color: red; }', true],
  ['scss_valid_function', 'scss', '@function double($n) { @return $n * 2; }\na { width: double(5px); }', true],
  ['scss_valid_control_flow', 'scss', '@for $i from 1 through 3 { .col-#{$i} { width: $i * 10px; } }\n@each $name, $color in (a: red, b: blue) { .#{$name} { color: $color; } }\n@if $dark { a { color: white; } } @else if $light { a { color: black; } } @else { a { color: gray; } }', true],
  ['scss_valid_use_forward', 'scss', '@use "sass:math";\n@forward "src/list";\na { width: math.div(10px, 2); }', true],
  ['scss_valid_line_comment', 'scss', '// a comment\na { color: red; }', true],
  ['scss_valid_line_comment_in_block', 'scss', 'a {\n  // comment\n  color: red;\n}', true],
  ['scss_valid_trailing_line_comment', 'scss', 'a { color: red; } // trailing', true],
  ['scss_valid_url_slashes', 'scss', 'a { background: url(http://x/y.png); }', true],
  ['scss_valid_spaced_url_slashes', 'scss', 'a { background: url( http://x/y.png ); }', true],
  ['scss_valid_quoted_url_slashes', 'scss', 'a { background: url("http://x/y.png"); }', true],
  ['scss_valid_extend_nested', 'scss', 'a { @extend .b; }', true],
  ['scss_valid_warn_debug_error', 'scss', '@warn "x";\n@debug 1;\n@error "x";', true],
  ['scss_valid_content', 'scss', '@mixin m { @content; }\na { @include m; }', true],
  ['scss_valid_at_root', 'scss', 'a { @at-root .b { color: red; } }', true],
  ['scss_atroot_invalid_multi_without', 'scss', '@at-root (without: media, supports) { .a { color: red; } }\n', true],
  ['scss_atroot_invalid_multi_and', 'scss', '@at-root (with: rule) and (without: media) { .a { color: red; } }\n', true],
  ['scss_valid_comment_only', 'scss', '// just a comment', true],
  ['scss_valid_nested_property_variable', 'scss', '$c: red; a { color: $c; }', true],

  // -- valid LESS ---------------------------------------------------------
  ['less_valid_variables', 'less', '@color: red;\n@width: 10px;\na { color: @color; width: @width; }', true],
  ['less_valid_nesting', 'less', 'a { color: red; &:hover { color: blue; } .b { color: green; } }', true],
  ['less_valid_mixin', 'less', '.rounded(@r: 4px) { border-radius: @r; }\n.a { .rounded(8px); }', true],
  ['less_valid_interpolation', 'less', '@name: foo;\n.@{name} { color: red; }', true],
  ['less_valid_plugin', 'less', '@plugin "plugin";', true],
  ['less_valid_import_once', 'less', '@import-once "base.less";', true],
  ['less_valid_line_comment', 'less', '// a comment\na { color: red; }', true],
  ['less_valid_line_comment_in_block', 'less', 'a {\n  // comment\n  color: red;\n}', true],
  ['less_valid_url_slashes', 'less', 'a { background: url(http://x/y.png); }', true],
  ['less_valid_quoted_url_slashes', 'less', 'a { background: url("http://x/y.png"); }', true],

  // -- lint: same rules as CSS, source = languageId ------------------------
  ['scss_unknown_property', 'scss', '$c: red;\na { colr: $c; }', true],
  ['scss_unknown_at_rule', 'scss', '@foo { a { color: red; } }', true],
  ['scss_unknown_at_rule_document', 'scss', '@document { a { color: red; } }', true],
  ['scss_empty_rule', 'scss', 'a { }', true],
  ['scss_duplicate_properties', 'scss', '$c: red; a { color: $c; color: $c; }', true],
  ['scss_unknown_property_after_comment', 'scss', 'a {\n  // comment\n  colr: red;\n}', true],
  ['scss_interpolated_property_no_lint', 'scss', 'a { #{$p}: red; }', true],
  ['scss_comment_only_rule_not_empty', 'scss', 'a { // comment\n}', true],
  ['scss_variable_only_rule_not_empty', 'scss', 'a { $x: 1; }', true],
  ['scss_vendor_property_ignored_default', 'scss', 'a { -moz-colr: red; }', true],
  ['scss_nested_use_in_rule_unknown', 'scss', 'a { @use "x"; }', true],
  ['scss_nested_forward_in_mixin_unknown', 'scss', '@mixin m { @forward "y"; }', true],
  ['scss_use_inside_media_valid', 'scss', '@media screen { @use "x"; }', true],
  ['scss_return_inside_rule_unknown', 'scss', 'a { @return 1; }', true],
  ['scss_content_inside_rule_valid', 'scss', 'a { @content; }', true],
  ['scss_extend_inside_mixin_valid', 'scss', '@mixin m { @extend .b; }', true],
  ['scss_else_inside_rule_after_if_valid', 'scss', 'a { @if \$x { color: red; } @else { color: blue; } }', true],
  ['less_unknown_property', 'less', '@c: red;\na { colr: @c; }', true],
  ['less_unknown_at_rule', 'less', '@foo { a { color: red; } }', true],
  ['less_unknown_at_rule_document', 'less', '@document { a { color: red; } }', true],
  ['less_empty_rule', 'less', 'a { }', true],
  ['less_duplicate_properties', 'less', '@c: red; a { color: @c; color: @c; }', true],
  ['less_unknown_property_after_comment', 'less', 'a {\n  // comment\n  colr: red;\n}', true],
  ['less_variable_only_rule_not_empty', 'less', 'a { @x: 1; }', true],
  ['less_interpolated_property_no_lint', 'less', '@name: foo;\na { @{name}: red; }', true],
  ['less_plugin_inside_media_valid', 'less', '@media screen { @plugin "x"; }', true],
  ['less_nested_plugin_in_rule_unknown', 'less', 'a { @plugin "x"; }', true],
  ['less_plugin_inside_mixin_unknown', 'less', '.m(@x) { @plugin "p"; }', true],
  ['less_import_once_inside_rule_valid', 'less', 'a { @import-once "x"; }', true],
  ['less_dollar_interpolated_property_no_lint', 'less', '@name: foo;\na { \${name}: red; }', true],

  // -- SCSS parser errors --------------------------------------------------
  ['scss_missing_colon', 'scss', 'a { color red; }', true],
  ['scss_missing_value', 'scss', 'a { color: ; }', true],
  ['scss_missing_value_before_brace', 'scss', 'a { color: }', true],
  ['scss_interpolated_property_missing_value', 'scss', 'a { #{$p}: ; }', true],
  ['scss_variable_missing_value', 'scss', '$color: ;', true],
  ['scss_variable_missing_colon', 'scss', '$color red;', true],
  ['scss_variable_without_value', 'scss', '$color;', true],
  ['scss_unclosed_rule', 'scss', 'a { color: red;', true],
  ['scss_unclosed_media', 'scss', '@media screen { a { color: red; }', true],
  ['scss_unclosed_mixin', 'scss', '@mixin foo { color: red;', true],
  ['scss_unclosed_function', 'scss', '@function foo() { @return 1;', true],
  ['scss_stray_close', 'scss', 'a { color: red; } }', true],
  ['scss_stray_close_only', 'scss', '}', true],
  ['scss_missing_brace_semicolon', 'scss', 'a;', true],
  ['scss_missing_brace_eof', 'scss', 'a', true],
  ['scss_missing_brace_close', 'scss', 'a }', true],
  ['scss_mixin_missing_name', 'scss', '@mixin { color: red; }', true],
  ['scss_mixin_missing_body', 'scss', '@mixin foo;', true],
  ['scss_function_missing_name', 'scss', '@function { color: red; }', true],
  ['scss_function_missing_paren', 'scss', '@function foo;', true],
  ['scss_mixin_param_missing_default', 'scss', '@mixin f($x: ) { }', true],
  ['scss_function_param_missing_default', 'scss', '@function f($x: ) { @return $x; }', true],
  ['scss_for_missing_from', 'scss', '@for $i 1 through 3 { }', true],
  ['scss_for_missing_through', 'scss', '@for $i from 1 { }', true],
  ['scss_for_missing_variable', 'scss', '@for 1 { }', true],
  ['scss_each_missing_in', 'scss', '@each $x { }', true],
  ['scss_each_missing_variable', 'scss', '@each 1 { }', true],
  ['scss_if_missing_condition', 'scss', '@if { }', true],
  ['scss_while_missing_condition', 'scss', '@while { }', true],
  ['scss_if_missing_body', 'scss', '@if $x;', true],
  ['scss_for_missing_body', 'scss', '@for $i from 1 to 3;', true],
  ['scss_while_missing_body', 'scss', '@while $x;', true],
  ['scss_for_missing_from_expr', 'scss', '@for $i from { }', true],
  ['scss_for_missing_to_expr', 'scss', '@for $i from 1 to { }', true],
  ['scss_each_missing_in_expr', 'scss', '@each $x in { }', true],
  ['scss_top_level_return_unknown', 'scss', '@return 1;', true],
  ['scss_top_level_else_unknown', 'scss', '@else { a { color: red; } }', true],
  ['scss_top_level_extend_unknown', 'scss', '@extend .b;', true],
  ['scss_mixin_body_only_scss_content', 'scss', '@mixin m { color: red; }', true],
  ['scss_for_without_through_valid', 'scss', '@for $i from 1 to 3 { a { width: $i; } }', true],
  ['scss_use_missing_string', 'scss', '@use;', true],
  ['scss_use_missing_string_arg', 'scss', '@use x;', true],
  ['scss_forward_missing_string', 'scss', '@forward;', true],
  ['scss_forward_missing_string_arg', 'scss', '@forward x;', true],
  ['scss_missing_semicolon_top_level', 'scss', '$c: red\na { color: $c; }', true],

  // -- LESS parser errors --------------------------------------------------
  ['less_missing_colon', 'less', 'a { color red; }', true],
  ['less_missing_value', 'less', 'a { color: ; }', true],
  ['less_bad_interpolation', 'less', 'a { color: @{ }; }', true],
  ['less_invalid_hex_tolerated', 'less', 'a { color: #12; }', true],
  ['less_variable_missing_value', 'less', '@color: ;', true],
  ['less_variable_no_colon_unknown_at_rule', 'less', '@color red;', true],
  ['less_variable_without_value_unknown_at_rule', 'less', '@color;', true],
  ['less_unclosed_rule', 'less', 'a { color: red;', true],
  ['less_unclosed_media', 'less', '@media screen { a { color: red; }', true],
  ['less_unclosed_mixin', 'less', '.foo() { color: red;', true],
  ['less_stray_close', 'less', 'a { color: red; } }', true],
  ['less_stray_close_only', 'less', '}', true],
  ['less_missing_brace_semicolon', 'less', 'a;', true],
  ['less_missing_brace_eof', 'less', 'a', true],
  ['less_missing_brace_close', 'less', 'a }', true],
  ['less_unknown_mixin_at_rule', 'less', '@mixin x;', true],
  ['less_plugin_missing_semicolon', 'less', '@plugin "x"', true],
  ['less_plugin_missing_string', 'less', '@plugin x;', true],
  ['less_plugin_missing_string_arg', 'less', '@plugin { }', true],
  ['less_import_once_missing_string', 'less', '@import-once x;', true],
  ['less_unknown_mixin_rule_set_valid', 'less', 'a { .mixin(1); }', true],

  // -- wave134: LESS interpolation in declaration / variable values ---------
  // Upstream `_parseDeclarations`: a Declaration / VariableDeclaration needs
  // `;`; when the next token is not `;` (a LESS `@x: foo-@{x}` / `foo-${x}`
  // value ends before the interpolation) `finish(node, SemiColonExpected,
  // [SemiColon, CurlyR])` reports `css-semicolonexpected` at the interpolation
  // opener and skips to the next `;`/`}`. The parser markers are collected
  // pre-order, so the Stylesheet's stray-`}` `css-ruleorselectorexpected`
  // comes first, then the `Declarations` / `VariableDeclaration` /
  // `Ruleset` errors in child order.
  ['less_missing_semicolon_interpolation_named', 'less', '@x: foo; a { width: foo-@{x} }', true],
  ['less_missing_semicolon_interpolation_named_semicolon', 'less', '@x: foo; a { width: foo-@{x}; }', true],
  ['less_missing_semicolon_interpolation_named_then_declaration', 'less', '@x: foo; a { width: foo-@{x} color: red; }', true],
  ['less_interpolation_value_bare', 'less', '@x: foo; a { width: @{x} }', true],
  ['less_interpolation_value_bare_semicolon', 'less', '@x: foo; a { width: @{x}; }', true],
  ['less_dollar_interpolation_value_bare', 'less', '@x: foo; a { width: ${x} }', true],
  ['less_dollar_interpolation_value_bare_semicolon', 'less', '@x: foo; a { width: ${x}; }', true],
  ['less_dollar_interpolation_value_named', 'less', '@x: foo; a { width: foo-${x} }', true],
  ['less_dollar_interpolation_value_named_semicolon', 'less', '@x: foo; a { width: foo-${x}; }', true],
  ['less_missing_semicolon_interpolation_named_nested', 'less', 'a { @y: foo-@{bar}; }', true],
  ['less_dollar_interpolation_nested_var_decl_named', 'less', 'a { @y: foo-${bar}; }', true],
  ['less_dollar_interpolation_nested_var_decl_bare', 'less', 'a { @y: ${bar}; }', true],
  ['less_at_interpolation_var_decl_named', 'less', '@x: foo-@{bar};', true],
  ['less_dollar_interpolation_var_decl_named', 'less', '@x: foo-${bar};', true],
  ['less_dollar_interpolation_var_decl_named_followed', 'less', '@x: foo-${bar}; a { color: red; }', true],
  ['less_dollar_interpolation_var_decl_then_ruleset', 'less', '@x: foo-${bar} a { color: red; }', true],
  ['less_dollar_interpolation_var_decl_bare', 'less', '@x: ${foo};', true],
  ['less_dollar_interpolation_var_decl_bare_followed', 'less', '@x: ${foo}; a { color: red; }', true],
  ['less_dollar_interpolation_var_decl_bare_after_declaration', 'less', '@x: foo; @y: ${x};', true],
  ['less_dollar_interpolation_var_decl_named_after_declaration', 'less', '@x: foo; @y: foo-${bar};', true],

  // -- wave135: generic in-block missing-semicolon recovery ----------------
  // Upstream `cssParser._parseDeclarations` breaks on `}` before the
  // semicolon check, otherwise reports `css-semicolonexpected` at the
  // current token for a `_needsSemicolonAfter` statement and
  // `resync([SemiColon, CurlyR])` (both stop tokens consumed). For
  // `a { color: red\n  background: blue; }` the value expression consumes
  // `red background` (a colon cannot start a term), the marker is at the
  // `:` of `background`, the resync consumes `: blue;`, the rule ends at
  // `;` and the Stylesheet's recovery reports `css-ruleorselectorexpected`
  // at the leftover `}` (collected pre-order before the Declarations
  // marker). The port implements the same generic check for the node
  // shapes it produces (`_needsSemicolonAfter`) instead of the wave134
  // LESS-interpolation-only guard.
  ['scss_missing_semicolon_in_block', 'scss', 'a { color: red\n  background: blue; }', true],
  ['less_missing_semicolon_in_block', 'less', 'a { color: red\n  background: blue; }', true],
  ['scss_missing_semicolon_in_block_no_trailing_semicolon', 'scss', 'a { color: red\n  background: blue }', true],
  ['less_missing_semicolon_in_block_no_trailing_semicolon', 'less', 'a { color: red\n  background: blue }', true],
  ['scss_missing_semicolon_in_block_followed_by_rule', 'scss', 'a { color: red\n  background: blue }\nb { color: red; }', true],
  ['less_missing_semicolon_in_block_followed_by_rule', 'less', 'a { color: red\n  background: blue }\nb { color: red; }', true],
  ['scss_missing_semicolon_in_block_then_rule', 'scss', 'a { color: red\n  background: blue; }\nb { color: red; }', true],
  ['less_missing_semicolon_in_block_then_rule', 'less', 'a { color: red\n  background: blue; }\nb { color: red; }', true],
  ['scss_missing_semicolon_in_block_eof', 'scss', 'a { color: red', true],
  ['less_missing_semicolon_in_block_eof', 'less', 'a { color: red', true],
  ['scss_missing_semicolon_variable_then_declaration', 'scss', 'a { $x: 1\n  color: red; }', true],
  ['less_missing_semicolon_variable_then_declaration', 'less', 'a { @y: 1\n  color: red; }', true],
  ['scss_missing_semicolon_include_then_declaration', 'scss', 'a { @include m\n  color: red; }', true],
  ['scss_missing_semicolon_then_ruleset_recovery', 'scss', 'a { color: red\n  background: blue; color: green; }', true],
  // LESS top-level missing semicolon: the variable value consumes `red a`
  // (a colon-less ident is a value term), the Stylesheet marker is at `{`,
  // then the recovery ruleset starting at `color` reports
  // `css-lcurlyexpected` at `:` and resyncs `[CurlyR, SemiColon]` through
  // `@c;`. `@c` therefore stays a variable reference (never an
  // `UnknownAtRule` → no `unknownAtRules` lint) and the Stylesheet's stray
  // `}` reports `css-ruleorselectorexpected`. Pre-order collection puts
  // the two Stylesheet markers before the Ruleset's `{ expected`.
  ['less_missing_semicolon_top_level', 'less', '@c: red\na { color: @c; }', true],
  ['less_missing_semicolon_top_level_followed_by_rule', 'less', '@c: red\na { color: @c; }\nb { color: blue; }', true],

  // -- wave135: malformed / unclosed SCSS interpolation recovery ------------
  // Upstream `scssParser._parseInterpolation`: an expression parsed but the
  // closing `}` missing finishes the Interpolation with
  // `css-rcurlyexpected` at the current token (`#{$c; }` at `;`); neither an
  // expression nor a nesting selector parsed and the current token is not
  // `}` finishes with `css-expressionexpected` there (`#{$}` at `$`; the
  // declarations-loop missing-semicolon marker on the same token is
  // deduplicated via `lastErrorToken`, and the resync consumes the
  // interpolation's `}` as its stop token). An empty `#{}` and a correctly
  // closed interpolation are valid.
  ['scss_bad_interpolation', 'scss', 'a { color: #{$}; }', true],
  ['scss_unclosed_interpolation', 'scss', 'a { color: #{$c; }', true],
  ['scss_bad_interpolation_before_rule', 'scss', 'a { color: #{$}; } b { color: red; }', true],
  ['scss_bad_interpolation_identifier_value', 'scss', 'a { color: foo-#{$}; }', true],
  ['scss_bad_interpolation_semicolon', 'scss', 'a { color: #{$; }', true],
  ['scss_unclosed_interpolation_eof', 'scss', 'a { color: #{$c', true],
  ['scss_unclosed_interpolation_then_declaration', 'scss', 'a { color: #{$c; }\n background: blue; }', true],
  ['scss_unclosed_interpolation_rule_eof', 'scss', 'a { color: #{$c }', true],
  ['scss_empty_interpolation_valid', 'scss', 'a { color: #{}; }', true],
  ['scss_closed_interpolation_valid', 'scss', 'a { color: #{$c } }', true],

  // -- wave135: SCSS invalid hex color values -------------------------------
  // Upstream `_parseHexColor` accepts only `#` + 3/4/6/8 hex digits. LESS has
  // a mixin-reference fallback for any `#name` and therefore tolerates `#12`;
  // SCSS fails the expression: at value start -> `css-propertyvalueexpected`
  // at the hash, then the declarations-loop missing-semicolon resync skips
  // `#12;` (the marker on the same hash token is deduplicated) and the
  // Stylesheet reports the remaining `}`; after a valid value ->
  // `css-semicolonexpected` at the hash plus the stray-`}` rule error.
  // Without `;` the `}` is consumed as the resync stop and, at EOF, only
  // `css-propertyvalueexpected` is reported. `url(#12)` is a URI literal.
  ['scss_invalid_hex_value', 'scss', 'a { color: #12; }', true],
  ['scss_invalid_hex_value_after_valid', 'scss', 'a { color: #fff #12; }', true],
  ['scss_invalid_hex_value_short_hex', 'scss', 'a { color: #ff; }', true],
  ['scss_invalid_hex_value_five_digits', 'scss', 'a { color: #12345; }', true],
  ['scss_invalid_hex_value_non_hex', 'scss', 'a { color: #ggg; }', true],
  ['scss_invalid_hex_value_before_close', 'scss', 'a { color: #12 }', true],
  ['scss_invalid_hex_value_eof', 'scss', 'a { color: #12', true],
  ['scss_invalid_hex_value_then_declaration', 'scss', 'a { color: #12\n background: blue; }', true],
  ['scss_valid_hex_three', 'scss', 'a { color: #abc; }', true],
  ['scss_valid_hex_eight', 'scss', 'a { color: #12345678; }', true],
  ['scss_valid_hex_in_url', 'scss', 'a { background: url(#12); }', true],
  ['less_invalid_hex_value_after_valid', 'less', 'a { color: #fff #12; }', true],
  ['less_invalid_hex_value_short_hex', 'less', 'a { color: #ff; }', true],
  ['less_invalid_hex_value_non_hex', 'less', 'a { color: #ggg; }', true],

  // -- wave136: @include missing name / malformed module accessor ----------
  // Upstream `_parseMixinReference`: an identifier is required after
  // `@include`; `_parseIdent` failure -> `finish(node, IdentifierExpected,
  // [CurlyR])` marks `css-identifierexpected` at the current token and
  // `resync([CurlyR])` consumes the first `}` (or runs to EOF; `;` is not a
  // stop). Inside a declaration block the parent `Declarations` node then
  // reports `css-semicolonexpected` at the token after that `}` unless it is
  // another `}` or a `;` (markers are collected pre-order, so the block
  // marker precedes the node's identifier marker). At stylesheet level there
  // is no block marker; a leftover `;` is consumed by the stylesheet loop.
  // `@include m.;` is the same failure after the module-accessor dot.
  ['scss_include_missing_name', 'scss', 'a { @include ; }', true],
  ['scss_include_missing_name_top_level', 'scss', '@include ;', true],
  ['scss_include_missing_name_then_declaration', 'scss', 'a { @include ; color: red; }', true],
  ['scss_include_missing_name_then_rule', 'scss', 'a { @include ; }\nb { color: red; }', true],
  ['scss_include_missing_name_eof', 'scss', 'a { @include', true],
  ['scss_include_missing_name_before_brace', 'scss', 'a { @include }', true],
  ['scss_include_missing_name_empty_cursor', 'scss', 'a { @include  }', true],
  ['scss_include_module_missing_identifier', 'scss', 'a { @include m.; }', true],
  ['scss_include_module_missing_identifier_then_declaration', 'scss', 'a { @include m.; color: red; }', true],

  // -- wave136: unclosed function parentheses -------------------------------
  // SCSS `_parseFunction`: after the arguments, a missing `)` finishes the
  // Function with `css-rparentexpected` at the current token (no resync);
  // nested unclosed parenthesised expressions deduplicate on the same token.
  // LESS `_parseFunction` accepts `,`/`;` between `_parseMixinArgument`s and
  // returns `css-expressionexpected` at a token that cannot start an argument
  // after a separator (`rgb(1, 2; }` -> at `}`); a plain missing `)` still
  // reports `css-rparentexpected`. `url(...)` literals report the same missing
  // `)` marker.
  ['scss_unclosed_paren', 'scss', 'a { color: rgb(1, 2; }', true],
  ['scss_unclosed_paren_before_close', 'scss', 'a { color: rgb(1, 2 }', true],
  ['scss_unclosed_paren_eof', 'scss', 'a { color: rgb(1, 2', true],
  ['scss_unclosed_paren_nested_paren', 'scss', 'a { color: calc(1 + (2; }', true],
  ['scss_unclosed_paren_missing_arg_after_comma', 'scss', 'a { color: rgb(1, ; }', true],
  ['less_unclosed_paren', 'less', 'a { color: rgb(1, 2; }', true],
  ['less_unclosed_paren_before_close', 'less', 'a { color: rgb(1, 2 }', true],
  ['less_unclosed_paren_eof', 'less', 'a { color: rgb(1, 2', true],
  ['less_function_semicolon_arguments', 'less', 'a { color: rgb(1, 2; 3) }', true],

  // -- wave136: function bodies reject plain declarations -------------------
  // Upstream `_parseFunctionBodyDeclaration` only accepts variable
  // declarations, `@return`, `@warn`/`@debug`/`@error` and control statements.
  // A plain declaration leaves the body `_parseDeclarations` without a child:
  // `!accept(CurlyR)` reports `css-rcurlyexpected` at that token and resyncs
  // `[CurlyR, SemiColon]` (consuming the stop), so the stylesheet then sees
  // the leftover `}` and reports `css-ruleorselectorexpected` first
  // (pre-order). A function-body statement without `;` reports
  // `css-semicolonexpected`; a `@function` body with only variables /
  // `@return` / `@warn` is valid (`$x: 1` before `}` needs no semicolon).
  ['scss_function_body_declaration', 'scss', '@function f() { color: red; }', true],
  ['scss_function_body_declaration_no_semicolon', 'scss', '@function f() { color: red }', true],
  ['scss_function_body_declaration_then_rule', 'scss', '@function f() { color: red; }\nb { color: blue; }', true],
  ['scss_function_body_non_function_at_rule', 'scss', '@function f() { @mixin x; }', true],
  ['scss_function_body_missing_semicolon', 'scss', '@function f() { $x: 1 color: red; }', true],
  ['scss_function_body_variable_missing_colon', 'scss', '@function f() { $x 1; }', true],
  ['scss_function_body_variable_missing_colon_no_semicolon', 'scss', '@function f() { $x 1 }', true],
  ['scss_function_body_valid_variable', 'scss', '@function f() { $x: 1 }\nb { color: red; }', true],
  ['scss_function_body_warn_and_return', 'scss', '@function f() { @warn 1; @return 2; }', true],

  // -- wave136: SCSS nested properties --------------------------------------
  // Upstream `_parseDeclaration`: after the colon, `_parseExpr()` at `{` yields
  // nothing and `if (peek(CurlyL)) setNestedProperties(_parseNestedProperties())`
  // parses the block with `_parseDeclaration` only (no variables/rulesets).
  // A nested-property declaration has no value and `_needsSemicolonAfter` is
  // false; nested child declarations are not checked by the enclosing rule's
  // `unknownProperties` lint (they sit under `NestedProperties`).
  // `font: { family: serif; }` is valid; an invalid child like `$c` ends the
  // declaration block with `css-rcurlyexpected` at the variable (`$c` is one
  // VariableName token upstream) and resync consumes the `}`.
  ['scss_nested_property_syntax', 'scss', 'a { font: { family: serif; } }', true],
  ['scss_nested_properties_then_semicolon', 'scss', 'a { font: { family: serif; }; }', true],
  ['scss_unhash_interpolation', 'scss', 'a { color: { $c }; }', true],
  ['scss_nested_property_unhash_without_semicolon', 'scss', 'a { color: { $c } }', true],
  ['scss_nested_properties_multiple', 'scss', 'a { font: { weight: bold; family: serif; } }', true],
  ['scss_nested_properties_then_declaration', 'scss', 'a { font: { family: serif; } color: red; }', true],
  ['scss_nested_properties_nested', 'scss', 'a { font: { family: { x: y; } } }', true],
  ['scss_nested_properties_missing_semicolon', 'scss', 'a { font: { family: serif } }', true],
  ['scss_nested_properties_empty_block', 'scss', 'a { font: { } }', true],
  ['scss_nested_properties_leading_semicolon', 'scss', 'a { font: { ; family: serif; } }', true],

  // -- wave136: SCSS @use / @forward prelude validation ---------------------
  // Upstream `_parseUse`: after the module string, only `as <ident|*>`,
  // `with (...)`, `;` and EOF are accepted. An unexpected keyword finishes
  // `Use` with `css-unknownkeyword` at that token; the stylesheet then treats
  // the leftover tokens as a selector list and reports `css-lcurlyexpected`
  // at the following `;`. `as` without an identifier/wildcard is
  // `css-idorwildcardexpected`. `with (...)` parses `_parseModuleConfig
  // Declaration` (`$var: expr`): a missing value is `css-varvalueexpected` at
  // the current token and resyncs before `,` / `)`, then `)` and `;` are
  // accepted (`@use "x" with ($x: 1);` is valid).
  // Upstream `_parseForward`: `as <ident>*` (`css-identifierexpected` for the
  // missing ident, `css-wildcardexpected` for `*` separated/absent),
  // `with (...)` (same config validation), or `hide`/`show` followed by at
  // least one variable/ident (`css-idorvarexpected` at `;` when empty).
  ['scss_modifier_bad_keyword', 'scss', '@use "x" foo;', true],
  ['scss_use_bad_keyword_with_trailing', 'scss', '@use "x" foo bar;', true],
  ['scss_use_as_missing_identifier', 'scss', '@use "x" as;', true],
  ['scss_use_with_bad_variable', 'scss', '@use "x" with ($x: );', true],
  ['scss_use_with_bad_variable_multiple', 'scss', '@use "x" with ($x: 1, $y: );', true],
  ['scss_use_with_bad_variable_then_rule', 'scss', '@use "x" with ($x: ); a { color: red; }', true],
  ['scss_use_with_valid_variable', 'scss', '@use "x" with ($x: 1);', true],
  ['scss_use_with_as_and_bad_variable', 'scss', '@use "x" as m with ($x: );', true],
  ['scss_use_with_empty', 'scss', '@use "x" with ( );', true],
  ['scss_use_missing_string', 'scss', '@use x;', true],
  ['scss_use_as_module', 'scss', '@use "x" as m;', true],
  ['scss_forward_bad_visibility', 'scss', '@forward "x" show;', true],
  ['scss_forward_bad_visibility_hide', 'scss', '@forward "x" hide;', true],
  ['scss_forward_visibility_valid_ident', 'scss', '@forward "x" hide a;', true],
  ['scss_forward_visibility_valid_list', 'scss', '@forward "x" show a, b;', true],
  ['scss_forward_visibility_valid_variable', 'scss', '@forward "x" show $a;', true],
  ['scss_forward_bad_visibility_then_rule', 'scss', '@forward "x" show; a { color: red; }', true],
  ['scss_forward_as_missing_identifier', 'scss', '@forward "x" as;', true],
  ['scss_forward_as_wildcard', 'scss', '@forward "x" as m*;', true],
  ['scss_forward_as_wildcard_whitespace', 'scss', '@forward "x" as m *;', true],
  ['scss_forward_bad_keyword', 'scss', '@forward "x" foo;', true],
  ['scss_forward_with_bad_variable', 'scss', '@forward "x" with ($x: );', true],

  // -- wave136: unclosed string / comment follow upstream scanner tolerance --
  // Upstream's SCSS/LESS scanners silently return a `BadString` token ending
  // at the newline/EOF and skip an unclosed block comment; the port's
  // `css-unclosedstring` / `css-unclosedcomment` lexical extensions are CSS
  // slice-only. `a { content: "hi; }` therefore reports only the
  // declarations-loop `css-semicolonexpected` at EOF, and an unclosed trailing
  // comment produces no diagnostics.
  ['scss_unclosed_string', 'scss', 'a { content: "hi; }', true],
  ['less_unclosed_string', 'less', 'a { content: "hi; }', true],
  ['scss_unclosed_block_comment', 'scss', 'a { color: red; } /* hi', true],
  ['less_unclosed_block_comment', 'less', 'a { color: red; } /* hi', true],

  // -- wave137: non-term value continuation — next-line nested selectors ----
  // Upstream `_parseRuleSetDeclaration` = `_tryParseRuleset(true) || _parseDeclaration()`:
  // the selector parser fails at the declaration colon (`: red` has whitespace
  // after the colon, so it is not a pseudo-class), the value expression stops
  // at the selector token (`.`/`&` in LESS/`#`/`[`/`>`/`*`/`%` cannot start a
  // term) and `_parseDeclarations` reports `css-semicolonexpected` at that
  // token, resyncs `[SemiColon, CurlyR]` through the selector body and leaves
  // the stray `}` to the Stylesheet (`css-ruleorselectorexpected`). SCSS `&`
  // IS a term (`_parseNestingSelector`): `&-b {` / `& {` / `&.b` stay valid
  // nested properties and `&:hover` ends at `:` (after `&`), while SCSS
  // `[attr] {` is valid nested properties (`color: red [attr]` value +
  // nested block) and LESS `[attr] {` ends at `[`. `>` after a value is an
  // operator with a missing right term (`css-termexpected`). A tight
  // `color:red\n .b {` selector is valid (no whitespace after the colon).
  ['scss_value_next_selector_class', 'scss', 'a { color: red\n  .b { color: blue; } }', true],
  ['less_value_next_selector_class', 'less', 'a { color: red\n  .b { color: blue; } }', true],
  ['scss_value_next_selector_amp', 'scss', 'a { color: red\n  &:hover { color: blue; } }', true],
  ['less_value_next_selector_amp', 'less', 'a { color: red\n  &:hover { color: blue; } }', true],
  ['scss_value_next_selector_amp_suffix', 'scss', 'a { color: red\n  &-b { color: blue; } }', true],
  ['less_value_next_selector_amp_suffix', 'less', 'a { color: red\n  &-b { color: blue; } }', true],
  ['scss_value_next_selector_compound', 'scss', 'a { color: red\n  .b:hover { color: blue; } }', true],
  ['less_value_next_selector_compound', 'less', 'a { color: red\n  .b:hover { color: blue; } }', true],
  ['scss_value_next_selector_attr', 'scss', 'a { color: red\n  [attr] { color: blue; } }', true],
  ['less_value_next_selector_attr', 'less', 'a { color: red\n  [attr] { color: blue; } }', true],
  ['scss_value_next_selector_hash', 'scss', 'a { color: red\n  #id { color: blue; } }', true],
  ['less_value_next_selector_hash', 'less', 'a { color: red\n  #id { color: blue; } }', true],
  ['scss_value_next_selector_pseudo_element', 'scss', 'a { color: red\n  ::before { color: blue; } }', true],
  ['less_value_next_selector_pseudo_element', 'less', 'a { color: red\n  ::before { color: blue; } }', true],
  ['scss_value_next_selector_child', 'scss', 'a { color: red\n  > .b { color: blue; } }', true],
  ['less_value_next_selector_child', 'less', 'a { color: red\n  > .b { color: blue; } }', true],
  ['scss_value_next_selector_comma', 'scss', 'a { color: red\n  .b, .c { color: blue; } }', true],
  ['less_value_next_selector_comma', 'less', 'a { color: red\n  .b, .c { color: blue; } }', true],
  ['scss_value_tight_colon_selector', 'scss', 'a { color:red\n .b { color: blue; } }', true],
  ['less_value_tight_colon_selector', 'less', 'a { color:red\n .b { color: blue; } }', true],
  ['scss_value_tight_colon_amp', 'scss', 'a { color:red\n &:hover { color: blue; } }', true],
  ['less_value_tight_colon_amp', 'less', 'a { color:red\n &:hover { color: blue; } }', true],
  ['scss_value_next_selector_amp_space', 'scss', 'a { color: red\n  & .b { color: blue; } }', true],
  ['less_value_next_selector_amp_space', 'less', 'a { color: red\n  & .b { color: blue; } }', true],
  ['scss_value_next_selector_amp_alone', 'scss', 'a { color: red\n  & { color: blue; } }', true],
  ['less_value_next_selector_amp_alone', 'less', 'a { color: red\n  & { color: blue; } }', true],
  ['scss_value_next_selector_amp_class', 'scss', 'a { color: red\n  &.b { color: blue; } }', true],
  ['less_value_next_selector_amp_class', 'less', 'a { color: red\n  &.b { color: blue; } }', true],
  ['scss_value_next_selector_amp_hash', 'scss', 'a { color: red\n  &#id { color: blue; } }', true],
  ['scss_value_next_selector_url', 'scss', 'a { color: red\n  url(x) { color: blue; } }', true],
  ['less_value_next_selector_url', 'less', 'a { color: red\n  url(x) { color: blue; } }', true],
  ['scss_value_next_selector_star', 'scss', 'a { color: red\n  * { color: blue; } }', true],
  ['less_value_next_selector_star', 'less', 'a { color: red\n  * { color: blue; } }', true],
  ['scss_value_next_selector_placeholder', 'scss', 'a { color: red\n  %ph { color: blue; } }', true],

  // -- wave137: SCSS next-line at-keywords end the value ----------------------
  // An at-keyword cannot start an upstream value term (SCSS `_parseVariable`
  // is `$name` only), so `color: red\n @warn 1;` ends the expression at
  // `@warn`; the declarations loop reports `css-semicolonexpected` at the
  // at-keyword span, resyncs through its `;` (or `}`) and leaves the stray
  // `}` to the Stylesheet. This holds for every at-rule shape that
  // `_parseRuleSetDeclaration` would parse as a statement (`@extend`,
  // `@include`, `@import`, `@return`, `@content`, `@warn`/`@debug`/`@error`,
  // `@media`, control flow, `@mixin`/`@function`, nested at-rules). LESS is
  // different: `@name` is a `_parseVariable` value term, so the same
  // `@import`/`@warn`/`@include`/`@media` continuation is consumed as value
  // terms (`@media (...)` yields `css-rparentexpected` at `:`).
  ['scss_value_next_extend', 'scss', 'a { color: red\n  @extend .b; }', true],
  ['scss_value_next_extend_optional', 'scss', 'a { color: red\n  @extend .b !optional; }', true],
  ['scss_value_next_warn', 'scss', 'a { color: red\n  @warn 1; }', true],
  ['scss_value_next_debug', 'scss', 'a { color: red\n  @debug 1; }', true],
  ['scss_value_next_import', 'scss', 'a { color: red\n  @import "x"; }', true],
  ['scss_value_next_include', 'scss', 'a { color: red\n  @include m; }', true],
  ['scss_value_next_include_args', 'scss', 'a { color: red\n  @include m(1px, $x: 2); }', true],
  ['scss_value_next_return', 'scss', 'a { color: red\n  @return 1; }', true],
  ['scss_value_next_media', 'scss', 'a { color: red\n  @media (min-width: 1px) { color: blue; } }', true],
  ['scss_value_next_media_nested_rule', 'scss', 'a { color: red\n  @media screen and (min-width: 1px) { .b { color: blue; } } }', true],
  ['scss_value_next_if', 'scss', 'a { color: red\n  @if $x { color: blue; } }', true],
  ['scss_value_next_for', 'scss', 'a { color: red\n  @for $i from 1 to 2 { color: blue; } }', true],
  ['scss_value_next_each', 'scss', 'a { color: red\n  @each $x in a, b { color: blue; } }', true],
  ['scss_value_next_while', 'scss', 'a { color: red\n  @while $x { color: blue; } }', true],
  ['scss_value_next_mixin', 'scss', 'a { color: red\n  @mixin m { color: blue; } }', true],
  ['scss_value_next_function', 'scss', 'a { color: red\n  @function f() { @return 1; } }', true],
  ['scss_value_next_supports', 'scss', 'a { color: red\n  @supports (display: grid) { color: blue; } }', true],
  ['scss_value_next_keyframes', 'scss', 'a { color: red\n  @keyframes k { from { color: blue; } } }', true],
  ['scss_value_next_font_face', 'scss', 'a { color: red\n  @font-face { font-family: x; } }', true],
  ['scss_value_next_content', 'scss', 'a { color: red\n  @content; }', true],
  ['scss_value_next_error', 'scss', 'a { color: red\n  @error 1; }', true],
  ['scss_value_next_use', 'scss', 'a { color: red\n  @use "x"; }', true],
  ['scss_value_next_forward', 'scss', 'a { color: red\n  @forward "x"; }', true],
  ['scss_value_next_at_root', 'scss', 'a { color: red\n  @at-root .b { color: blue; } }', true],

  // -- wave137: upstream value-term grammar (operators, parentheses, maps, ---
  // named lines, module members, escapes, return expressions) -------------
  // `_parseBinaryExpr` = `Term (Operator Term)*`; operators are `/ * + -` and
  // `=` in base CSS, plus `> < >= <= == != % and or` in SCSS and `> < >= <=`
  // in LESS (two-character operators are one scanner token upstream, split
  // here). Missing right term -> `css-termexpected` at the current token.
  // SCSS `_parseOperation` parses `_parseListElement` entries (`key: value`
  // maps, optional commas) and reports `css-expressionexpected` when a `:`
  // key has no value; base/LESS `_parseOperation` is `( expr )` with
  // `css-rparentexpected` on a missing `)`. `_parseNamedLine` is `[ident*]`
  // (`css-lbracketexpected`). SCSS `_parseModuleMember` requires `module.`
  // followed by `$var`/`function(...)`; a failure consumes `module.` and marks
  // `css-idorvarexpected` at the next token (whitespace after the dot restores
  // and keeps just the identifier). LESS `_parseEscaped` is `~` + string
  // (`~1px` -> `css-termexpected` at `1px`). SCSS return expressions follow
  // the operator set (including `>=`, `==`, `!=`), and LESS guards accept
  // comparison operators.
  ['scss_value_next_selector_interp', 'scss', 'a { color: red\n  .b-#{$x} { color: blue; } }', true],

  // -- wave137: SCSS next-line at-keywords end the value ----------------------
  // An at-keyword cannot start an upstream value term (SCSS `_parseVariable`
  // is `$name` only), so `color: red\n @warn 1;` ends the expression at
  // `@warn`; the declarations loop reports `css-semicolonexpected` at the
  // at-keyword span, resyncs through its `;` (or `}`) and leaves the stray
  // `}` to the Stylesheet. This holds for every at-rule shape that
  // `_parseRuleSetDeclaration` would parse as a statement (`@extend`,
  // `@include`, `@import`, `@return`, `@content`, `@warn`/`@debug`/`@error`,
  // `@media`, control flow, `@mixin`/`@function`, nested at-rules). LESS is
  // different: `@name` is a `_parseVariable` value term, so the same
  // `@import`/`@warn`/`@include`/`@media` continuation is consumed as value
  // terms (`@media (...)` yields `css-rparentexpected` at `:`).
  ['less_value_next_extend', 'less', 'a { color: red\n  @extend .b; }', true],
  ['less_value_next_warn', 'less', 'a { color: red\n  @warn 1; }', true],
  ['less_value_next_debug', 'less', 'a { color: red\n  @debug 1; }', true],
  ['less_value_next_import', 'less', 'a { color: red\n  @import "x"; }', true],
  ['less_value_next_include', 'less', 'a { color: red\n  @include m; }', true],
  ['less_value_next_return', 'less', 'a { color: red\n  @return 1; }', true],
  ['less_value_next_media', 'less', 'a { color: red\n  @media (min-width: 1px) { color: blue; } }', true],
  ['less_value_next_media_then_declaration', 'less', 'a { color: red\n  @media (min-width: 1px) { color: blue; }\n  background: green; }', true],
  ['less_value_next_supports', 'less', 'a { color: red\n  @supports (display: grid) { color: blue; } }', true],
  ['less_value_next_plugin', 'less', 'a { color: red\n  @plugin "x"; }', true],
  ['less_value_next_simple_media', 'less', 'a { color: red\n  @media screen { color: blue; } }', true],
  ['scss_value_next_media_then_declaration', 'scss', 'a { color: red\n  @media (min-width: 1px) { color: blue; }\n  background: green; }', true],

  // -- wave137: LESS @plugin prelude ------------------------------------------
  // `_parsePlugin`: a string literal and a terminating `;` are required;
  // missing string -> `css-stringliteralexpected` at the current token, no
  // resync; trailing tokens after the string leave `;` missing ->
  // `css-semicolonexpected` at the next token and a Stylesheet ruleset error
  // `css-lcurlyexpected` at `;`. Outside a style rule body `@plugin` is a
  // known at-rule (`_parsePlugin`); inside a block it falls through to the
  // unknown at-rule handler -> `unknownAtRules` lint (both languages).
  ['less_plugin_top_valid', 'less', '@plugin "x";', true],
  ['less_plugin_top_trailing', 'less', '@plugin "x" foo;', true],
  ['less_plugin_top_missing_string', 'less', '@plugin;', true],
  ['less_plugin_top_missing_semicolon', 'less', '@plugin "x"', true],
  ['less_plugin_block_unknown', 'less', 'a { @plugin "x"; color: red; }', true],
  ['scss_plugin_block_unknown', 'scss', 'a { @plugin "x"; }', true],

  // -- wave137: LESS invalid hash / mixin-reference value terms ---------------
  // `_tryParseMixinReference(false)` after the base terms: `.name` / `#name`
  // (namespace-chained with `>` regardless of whitespace) followed by
  // arguments is a value term; without arguments it only succeeds when the
  // next token is `;`, `}` or EOF. So `#id;` / `.b;` continue the value but
  // `#id {` ends it (`css-semicolonexpected` at the hash) and `#id {` in a
  // selector continuation matches SCSS. Invalid `#name` hashes are not
  // hex colours but still tolerate `#12;` / `#ff;` through this fallback.
  ['less_value_next_hash_mixin', 'less', 'a { color: red\n  #id; }', true],
  ['less_value_next_dot_mixin', 'less', 'a { color: red\n  .b; }', true],

  // -- wave137: SCSS next-line at-keywords end the value ----------------------
  // An at-keyword cannot start an upstream value term (SCSS `_parseVariable`
  // is `$name` only), so `color: red\n @warn 1;` ends the expression at
  // `@warn`; the declarations loop reports `css-semicolonexpected` at the
  // at-keyword span, resyncs through its `;` (or `}`) and leaves the stray
  // `}` to the Stylesheet. This holds for every at-rule shape that
  // `_parseRuleSetDeclaration` would parse as a statement (`@extend`,
  // `@include`, `@import`, `@return`, `@content`, `@warn`/`@debug`/`@error`,
  // `@media`, control flow, `@mixin`/`@function`, nested at-rules). LESS is
  // different: `@name` is a `_parseVariable` value term, so the same
  // `@import`/`@warn`/`@include`/`@media` continuation is consumed as value
  // terms (`@media (...)` yields `css-rparentexpected` at `:`).
  ['less_value_next_mixin_namespace', 'less', 'a { color: red\n  #ns > .mixin(); }', true],

  // -- wave137: LESS invalid hash / mixin-reference value terms ---------------
  // `_tryParseMixinReference(false)` after the base terms: `.name` / `#name`
  // (namespace-chained with `>` regardless of whitespace) followed by
  // arguments is a value term; without arguments it only succeeds when the
  // next token is `;`, `}` or EOF. So `#id;` / `.b;` continue the value but
  // `#id {` ends it (`css-semicolonexpected` at the hash) and `#id {` in a
  // selector continuation matches SCSS. Invalid `#name` hashes are not
  // hex colours but still tolerate `#12;` / `#ff;` through this fallback.
  ['less_value_mixin_args', 'less', 'a { width: .mixin(1px); }', true],
  ['less_value_mixin_bare', 'less', 'a { width: .mixin; }', true],
  ['less_value_hash_short', 'less', 'a { color: #ff; }', true],
  ['less_value_hash_after_valid', 'less', 'a { color: #fff #12; }', true],

  // -- wave137: !important / SCSS !default !global value suffixes ------------
  // `_parseDeclaration` adds `_parsePrio()` (`!important`) after the
  // expression (non-try: a `!` not followed by `important` is consumed and
  // yields no node, so the missing-semicolon recovery reports at the next
  // token). SCSS `_parseVariableDeclaration` loops `!important`
  // (`_tryParsePrio`) and bare `!default` / `!global` (no node, `!` consumed);
  // any other `!` keyword -> `css-unknownkeyword` at the token after `!`,
  // no resync, and the statement returns without consuming `;`. LESS
  // `_parseVariableDeclaration` has one non-try `_parsePrio()` after the
  // value (`!default` is not a LESS flag).
  ['scss_value_important', 'scss', 'a { color: red !important; }', true],
  ['less_value_important', 'less', 'a { color: red !important; }', true],
  ['scss_value_important_space', 'scss', 'a { color: red ! important; }', true],
  ['less_value_important_space', 'less', 'a { color: red ! important; }', true],
  ['scss_value_important_no_semicolon', 'scss', 'a { color: red !important }', true],
  ['scss_value_important_then_declaration', 'scss', 'a { color: red !important; width: 1px; }', true],
  ['less_value_important_then_declaration', 'less', 'a { color: red !important; width: 1px; }', true],
  ['scss_value_bang_unknown', 'scss', 'a { color: red !foo; }', true],
  ['less_value_bang_unknown', 'less', 'a { color: red !foo; }', true],
  ['scss_value_bang_only', 'scss', 'a { color: red !; }', true],
  ['less_value_bang_only', 'less', 'a { color: red !; }', true],
  ['scss_var_important', 'scss', '$x: 1 !important;', true],
  ['scss_var_default', 'scss', '$x: 1 !default;', true],
  ['scss_var_global', 'scss', '$x: 1 !global;', true],
  ['scss_var_default_global', 'scss', '$x: 1 !default !global;', true],
  ['scss_var_important_default', 'scss', '$x: 1 !important !default;', true],
  ['scss_var_flag_unknown', 'scss', '$x: 1 !foo;', true],
  ['scss_var_bang_only', 'scss', '$x: 1 !;', true],
  ['scss_var_default_in_block', 'scss', 'a { $x: 1 !default; color: $x; }', true],
  ['less_var_important', 'less', '@x: 1 !important;', true],
  ['less_var_important_in_block', 'less', 'a { @x: 1 !important; color: red; }', true],
  ['less_var_bang_unknown', 'less', '@x: 1 !foo;', true],
  ['less_var_default', 'less', '@x: 1 !default;', true],

  // -- wave137: missing property value follows _parseDeclaration exactly -----
  // A failed value expression reports `css-propertyvalueexpected` at the
  // current token and `_parseDeclaration` returns WITHOUT consuming it. The
  // declarations loop then sees the declaration without `;`, tries
  // `css-semicolonexpected` at the same token (deduplicated by
  // `lastErrorToken`), resyncs `[SemiColon, CurlyR]` (consuming the stop) and
  // returns early — so `a { color: .b; }` leaves the closing `}` to the
  // Stylesheet (`css-ruleorselectorexpected`) and `a { color: ; width: 1px; }`
  // consumes the `;` in the loop's accept path and keeps the next declaration.
  // The same path handles an SCSS `~"1px"` (`~` is not an SCSS term) and a
  // LESS bare `&`/`@`/`!` start.
  ['scss_missing_value_next_selector', 'scss', 'a { color: .b; }', true],
  ['scss_missing_value_tilde', 'scss', 'a { color: ~"1px"; }', true],
  ['scss_missing_value_semicolon_only', 'scss', 'a { color: ; }', true],
  ['scss_missing_value_before_next_declaration', 'scss', 'a { color: ; width: 1px; }', true],
  ['scss_missing_value_close', 'scss', 'a { color: }', true],
  ['scss_missing_value_eof', 'scss', 'a { color:', true],
  ['scss_missing_value_extra_semicolon', 'scss', 'a { color: ; ; width: 1px; }', true],

  // -- wave137: !important / SCSS !default !global value suffixes ------------
  // `_parseDeclaration` adds `_parsePrio()` (`!important`) after the
  // expression (non-try: a `!` not followed by `important` is consumed and
  // yields no node, so the missing-semicolon recovery reports at the next
  // token). SCSS `_parseVariableDeclaration` loops `!important`
  // (`_tryParsePrio`) and bare `!default` / `!global` (no node, `!` consumed);
  // any other `!` keyword -> `css-unknownkeyword` at the token after `!`,
  // no resync, and the statement returns without consuming `;`. LESS
  // `_parseVariableDeclaration` has one non-try `_parsePrio()` after the
  // value (`!default` is not a LESS flag).
  ['scss_missing_value_bang', 'scss', 'a { color: !; }', true],

  // -- wave137: missing property value follows _parseDeclaration exactly -----
  // A failed value expression reports `css-propertyvalueexpected` at the
  // current token and `_parseDeclaration` returns WITHOUT consuming it. The
  // declarations loop then sees the declaration without `;`, tries
  // `css-semicolonexpected` at the same token (deduplicated by
  // `lastErrorToken`), resyncs `[SemiColon, CurlyR]` (consuming the stop) and
  // returns early — so `a { color: .b; }` leaves the closing `}` to the
  // Stylesheet (`css-ruleorselectorexpected`) and `a { color: ; width: 1px; }`
  // consumes the `;` in the loop's accept path and keeps the next declaration.
  // The same path handles an SCSS `~"1px"` (`~` is not an SCSS term) and a
  // LESS bare `&`/`@`/`!` start.
  ['less_missing_value_amp', 'less', 'a { color: &; }', true],
  ['less_missing_value_semicolon_only', 'less', 'a { color: ; }', true],
  ['less_missing_value_before_next_declaration', 'less', 'a { color: ; width: 1px; }', true],
  ['less_missing_value_eof', 'less', 'a { color:', true],
  ['less_missing_value_extra_semicolon', 'less', 'a { color: ; ; width: 1px; }', true],
  ['less_missing_value_at', 'less', 'a { color: @; }', true],

  // -- wave137: !important / SCSS !default !global value suffixes ------------
  // `_parseDeclaration` adds `_parsePrio()` (`!important`) after the
  // expression (non-try: a `!` not followed by `important` is consumed and
  // yields no node, so the missing-semicolon recovery reports at the next
  // token). SCSS `_parseVariableDeclaration` loops `!important`
  // (`_tryParsePrio`) and bare `!default` / `!global` (no node, `!` consumed);
  // any other `!` keyword -> `css-unknownkeyword` at the token after `!`,
  // no resync, and the statement returns without consuming `;`. LESS
  // `_parseVariableDeclaration` has one non-try `_parsePrio()` after the
  // value (`!default` is not a LESS flag).
  ['less_missing_value_bang', 'less', 'a { color: !; }', true],

  // -- wave137: variable-declaration values end at the same non-terms --------
  // SCSS `$x: red\n .b {` / `@warn 1;` / `&:hover {` and LESS
  // `@x: red\n .b {` / `&:hover {` / `@media (...)` follow the same
  // expression-termination rules; a top-level variable declaration without
  // `;` reports `css-semicolonexpected` on the Stylesheet at the next token.
  ['scss_value_variable_then_selector', 'scss', 'a { $x: red\n  .b { color: blue; } }', true],
  ['scss_value_variable_then_warn', 'scss', 'a { $x: red\n  @warn 1; }', true],
  ['scss_value_variable_then_amp', 'scss', 'a { $x: red\n  &:hover { color: blue; } }', true],
  ['less_value_variable_then_media', 'less', 'a { @x: red\n  @media (min-width: 1px) { color: blue; } }', true],
  ['less_value_variable_then_dot', 'less', 'a { @x: red\n  .b { color: blue; } }', true],
  ['less_value_variable_then_amp', 'less', 'a { @x: red\n  &:hover { color: blue; } }', true],
  ['scss_top_variable_then_warn', 'scss', '$x: red\n@warn 1;', true],
  ['scss_top_variable_then_selector', 'scss', '$x: red\n.b { color: blue; }', true],
  ['less_top_variable_then_media', 'less', '@x: red\n@media (min-width: 1px) { color: blue; }', true],
  ['less_top_variable_then_selector', 'less', '@x: red\n.b { color: blue; }', true],

  // -- wave137: upstream value-term grammar (operators, parentheses, maps, ---
  // named lines, module members, escapes, return expressions) -------------
  // `_parseBinaryExpr` = `Term (Operator Term)*`; operators are `/ * + -` and
  // `=` in base CSS, plus `> < >= <= == != % and or` in SCSS and `> < >= <=`
  // in LESS (two-character operators are one scanner token upstream, split
  // here). Missing right term -> `css-termexpected` at the current token.
  // SCSS `_parseOperation` parses `_parseListElement` entries (`key: value`
  // maps, optional commas) and reports `css-expressionexpected` when a `:`
  // key has no value; base/LESS `_parseOperation` is `( expr )` with
  // `css-rparentexpected` on a missing `)`. `_parseNamedLine` is `[ident*]`
  // (`css-lbracketexpected`). SCSS `_parseModuleMember` requires `module.`
  // followed by `$var`/`function(...)`; a failure consumes `module.` and marks
  // `css-idorvarexpected` at the next token (whitespace after the dot restores
  // and keeps just the identifier). LESS `_parseEscaped` is `~` + string
  // (`~1px` -> `css-termexpected` at `1px`). SCSS return expressions follow
  // the operator set (including `>=`, `==`, `!=`), and LESS guards accept
  // comparison operators.
  ['scss_value_mul', 'scss', 'a { width: 10px * 2; }', true],
  ['less_value_mul', 'less', 'a { width: 10px * 2; }', true],
  ['scss_value_div', 'scss', 'a { width: 10px / 2; }', true],
  ['less_value_div', 'less', 'a { width: 10px / 2; }', true],
  ['scss_value_plus', 'scss', 'a { width: 10px + 2px; }', true],
  ['less_value_plus', 'less', 'a { width: 10px + 2px; }', true],
  ['scss_value_minus', 'scss', 'a { width: 10px - 2px; }', true],
  ['less_value_minus', 'less', 'a { width: 10px - 2px; }', true],
  ['scss_value_operator_missing', 'scss', 'a { width: 10px + ; }', true],
  ['less_value_operator_missing', 'less', 'a { width: 10px + ; }', true],
  ['scss_value_map', 'scss', '$map: (a: 1, b: 2);', true],
  ['scss_value_map_trailing', 'scss', '$map: (a: 1, b: 2,);', true],
  ['scss_value_map_missing_value', 'scss', '$map: (a: );', true],
  ['scss_value_paren_list', 'scss', '$x: (1, 2, 3);', true],
  ['scss_value_paren_group', 'scss', 'a { width: (10px + 2px); }', true],
  ['less_value_paren_group', 'less', 'a { width: (10px + 2px); }', true],
  ['scss_value_grid_named_line', 'scss', 'a { grid-template-columns: [a] 1fr [b]; }', true],
  ['less_value_grid_named_line', 'less', 'a { grid-template-columns: [a] 1fr [b]; }', true],
  ['scss_value_grid_named_line_unclosed', 'scss', 'a { grid-template-columns: [a; }', true],
  ['less_value_grid_named_line_unclosed', 'less', 'a { grid-template-columns: [a; }', true],
  ['scss_value_module_function', 'scss', '@use "sass:math"; a { width: math.div(10px, 2); }', true],
  ['scss_value_module_variable', 'scss', '@use "sass:math"; a { width: math.$pi; }', true],
  ['scss_value_module_missing_member', 'scss', 'a { width: math.; }', true],
  ['scss_value_module_ident_follow', 'scss', 'a { width: math.foo; }', true],
  ['less_value_escaped_string', 'less', 'a { width: ~"1px"; }', true],
  ['less_value_escaped_missing_string', 'less', 'a { width: ~1px; }', true],
  ['scss_value_return_ge', 'scss', '@function f() { @return $x >= 2; }', true],
  ['scss_value_return_eq', 'scss', '@function f() { @return $x == 2; }', true],
  ['scss_value_return_ne', 'scss', '@function f() { @return $x != 2; }', true],
  ['less_value_guard_compare', 'less', '.m(@x) when (@x > 1) { width: @x; }', true],
  ['scss_value_unclosed_paren', 'scss', 'a { width: (1 + 2; }', true],
  ['less_value_unclosed_paren', 'less', 'a { width: (1 + 2; }', true],
  ['scss_value_media_paren', 'scss', 'a { width: (min-width: 1px); }', true],

  // -- wave138: malformed interpolation cascades and `!` recovery ------------
  // Upstream SCSS `_parseIdent` accepts interpolation segments in property
  // names (`a { foo-#{$x}: 1px; }` is valid). When the interpolation's
  // expression fails at `$`, `_parseInterpolation` reports
  // `css-expressionexpected` there and leaves the remaining `$}` tokens
  // unconsumed; `_parseDeclaration` then reports `css-colonexpected` at the
  // same token (deduplicated by `lastErrorToken`) and `resync([Colon],
  // [SemiColon])` skips the stray `}` to consume the declaration colon. The
  // declarations loop sees the value token with no `;` and reports
  // `css-semicolonexpected` there, resyncing `[SemiColon, CurlyR]` and
  // consuming the `;`; the Stylesheet then reports
  // `css-ruleorselectorexpected` at the closing `}`. Markers are collected
  // pre-order: Stylesheet marker first, then the Declarations marker, then
  // the child interpolation marker.
  ['scss_prop_interp_malformed', 'scss', 'a { foo-#{$}: 1px; }', true],
  ['scss_prop_interp_malformed_spaced', 'scss', 'a { foo-#{ $ }: 1px; }', true],
  ['scss_prop_interp_malformed_colon_space', 'scss', 'a { foo-#{$} : 1px; }', true],
  ['scss_prop_interp_malformed_bare', 'scss', 'a { #{$}: 1px; }', true],
  ['scss_prop_interp_malformed_bare_red', 'scss', 'a { #{$}: red; }', true],
  ['scss_prop_interp_missing_expr', 'scss', 'a { foo-#{: 1px; }', true],
  ['scss_prop_interp_malformed_unclosed', 'scss', 'a { foo-#{$; }', true],
  ['scss_prop_interp_valid_named', 'scss', 'a { foo-#{$x}: 1px; }', true],
  ['scss_prop_interp_valid_bare', 'scss', 'a { #{$x}: red; }', true],
  // LESS `_parseInterpolation` (`@{name}` / `${name}`): a missing identifier
  // reports `css-identifierexpected` at the current token and `_parseDeclaration`
  // then reports/deduplicates `css-colonexpected` there, resyncs across the
  // stray `}` to the colon, and the declarations loop reports
  // `css-semicolonexpected` at the value token. LESS `_parsePropertyIdentifier`
  // / `_parseSelectorIdent` accept interpolated identifiers (`foo-@{x}`,
  // `@{x}-bar`) through `_acceptInterpolatedIdent`; malformed embedded
  // interpolations cascade the same way and a malformed selector leaves the
  // interpolation's `}` to the Ruleset's left-curly dedup/resync.
  ['less_prop_interp_malformed', 'less', 'a { @{}: red; }', true],
  ['less_prop_interp_malformed_ident', 'less', 'a { foo-@{}: red; }', true],
  ['less_prop_interp_malformed_dollar', 'less', 'a { ${}: red; }', true],
  ['less_prop_interp_malformed_ident_dollar', 'less', 'a { foo-${}: red; }', true],
  ['less_prop_interp_missing_ident', 'less', 'a { @{: red; }', true],
  ['less_prop_interp_valid', 'less', 'a { @{x}: red; }', true],
  ['less_prop_interp_valid_embedded', 'less', 'a { foo-@{x}: red; }', true],
  ['less_prop_interp_valid_tail', 'less', 'a { foo-@{x}-bar: red; }', true],
  ['less_prop_interp_valid_lead_tail', 'less', 'a { @{x}-bar: red; }', true],
  ['less_prop_interp_valid_dollar', 'less', 'a { ${x}: red; }', true],
  ['less_prop_interp_valid_embedded_dollar', 'less', 'a { foo-${x}: red; }', true],
  ['less_selector_interp_malformed', 'less', '@{} { color: red; }', true],
  ['less_selector_interp_malformed_ident', 'less', 'foo-@{} { color: red; }', true],
  ['less_selector_interp_malformed_second', 'less', 'a, @{} { color: red; }', true],
  ['less_selector_interp_malformed_spaced', 'less', '@{ } { color: red; }', true],
  ['less_top_interp_malformed_colon', 'less', '@{}: red;', true],
  ['less_prop_interp_malformed_then_decl', 'less', 'a { @{}: red; color: blue; }', true],
  ['less_prop_interp_malformed_semicolon_only', 'less', 'a { @{}; }', true],
  ['less_prop_interp_malformed_close', 'less', 'a { @{} }', true],
  ['less_prop_interp_malformed_spaced_close', 'less', 'a { @{ } }', true],
  ['less_prop_interp_malformed_after_decl', 'less', 'a { color: red; @{} }', true],
  ['less_prop_interp_malformed_value', 'less', 'a { @{}: @{x}; }', true],
  // Statements starting at `!` cannot begin a declaration or nested ruleset:
  // upstream `_parseDeclarations` ends its loop at the token and finishes the
  // block with `css-rcurlyexpected` there, resyncing `[CurlyR, SemiColon]`
  // (consuming the first `}` or `;`). The Stylesheet then reports
  // `css-ruleorselectorexpected` at the leftover `}`. An SCSS declaration
  // with nested properties needs no trailing semicolon, so
  // `font: { ... } !important;` follows the same cascade. Leading `;` inside
  // a block is not an empty statement (upstream only accepts empty statements
  // after a declaration).
  ['scss_bang_statement', 'scss', 'a { color: red; !important; }', true],
  ['less_bang_statement', 'less', 'a { color: red; !important; }', true],
  ['scss_bang_statement_unknown_flag', 'scss', 'a { color: red; !foo; }', true],
  ['less_bang_statement_unknown_flag', 'less', 'a { color: red; !foo; }', true],
  ['scss_bang_statement_default_flag', 'scss', 'a { color: red; !default; }', true],
  ['scss_bang_statement_after_important', 'scss', 'a { color: red !important; !foo; }', true],
  ['scss_bang_statement_bare', 'scss', 'a { color: red; ! }', true],
  ['less_bang_statement_bare', 'less', 'a { color: red; ! }', true],
  ['scss_bang_first_statement', 'scss', 'a { !important; }', true],
  ['less_bang_first_statement', 'less', 'a { !important; }', true],
  ['scss_bang_only_statement', 'scss', 'a { ! }', true],
  ['less_bang_only_statement', 'less', 'a { ! }', true],
  ['scss_nested_prop_bang_statement', 'scss', 'a { font: { family: serif; } !important; }', true],
  ['scss_nested_prop_bang_no_semicolon', 'scss', 'a { font: { family: serif; } !important }', true],
  ['scss_nested_prop_bang_after_decl', 'scss', 'a { color: red; font: { family: serif; } !important }', true],
  ['scss_nested_prop_bang_then_decl', 'scss', 'a { font: { family: serif; } !important; color: red; }', true],
  ['scss_leading_semicolon', 'scss', 'a { ; color: red; }', true],
  ['less_leading_semicolon', 'less', 'a { ; color: red; }', true],
  ['scss_leading_semicolon_only', 'scss', 'a { ; }', true],
  ['less_leading_semicolon_only', 'less', 'a { ; }', true],
  ['scss_leading_double_semicolon_only', 'scss', 'a { ;; }', true],
  ['less_leading_double_semicolon_only', 'less', 'a { ;; }', true],
  ['scss_leading_semicolon_then_decl', 'scss', 'a { ;; color: red; }', true],
  // SCSS parameter defaults (`_parseParameterDeclaration`) parse only
  // `_parseExpr(true)` — no priority suffix. `@function`/`@mixin` then report
  // `css-rparentexpected` at the `!` and resync `[CurlyR]` (consuming the
  // body's closing brace; the body is never parsed). `_parseFunctionArgument`
  // (`@include m($x: 1px !default)`) DOES run non-try `_parsePrio`, consuming
  // `!` and leaving the flag ident to the mixin reference's
  // `css-rparentexpected`; `!important` is a valid argument suffix.
  ['scss_function_param_default_flag', 'scss', '@function f($x: 1px !default) { }', true],
  ['scss_function_param_default_flag_body', 'scss', '@function f($x: 1px !default) { @return $x; }', true],
  ['scss_mixin_param_default_flag', 'scss', '@mixin m($x: 1px !default) { }', true],
  ['scss_mixin_param_global_flag', 'scss', '@mixin m($x: 1px !global) { }', true],
  ['scss_mixin_param_default_flag_body', 'scss', '@mixin m($x: 1px !default) { @extend .b; }', true],
  ['scss_function_param_important_flag', 'scss', '@function f($x: 1px !important) { }', true],
  ['scss_function_param_unknown_flag', 'scss', '@function f($x: 1px !foo) { }', true],
  ['scss_function_param_missing_paren', 'scss', '@function f($x: 1px { }', true],
  ['scss_function_param_missing_paren_body', 'scss', '@function f($x: 1px { @return $x; }', true],
  ['scss_function_param_second_default_flag', 'scss', '@function f($x: 1px, $y: 2px !default) { }', true],
  ['scss_function_param_first_flag_then_second', 'scss', '@function f($x: 1px !default, $y: 2px) { }', true],
  ['scss_function_param_valid', 'scss', '@function f($x: 1px) { }', true],
  ['scss_include_arg_important', 'scss', '@include m($x: 1px !important);', true],
  ['scss_include_arg_default', 'scss', '@include m($x: 1px !default);', true],
  ['scss_include_arg_global', 'scss', '@include m($x: 1px !global);', true],
  ['scss_include_arg_unknown_flag', 'scss', '@include m($x: 1px !foo);', true],
  ['scss_include_arg_default_in_rule', 'scss', 'a { @include m($x: 1px !default); }', true],
  ['scss_include_arg_default_in_rule_no_semi', 'scss', 'a { @include m($x: 1px !default) }', true],
  // With a second argument after the malformed one, the mixin reference
  // returns a Ruleset for `default,` whose selector list reports
  // `css-selectorexpected` at the `$y` VariableName token (no resync). The
  // Stylesheet then parses `$y: 2px` as a top-level variable declaration and
  // reports `css-semicolonexpected` at the leftover `)` (before the child
  // markers in pre-order).
  ['scss_include_arg_default_then_second', 'scss', '@include m($x: 1px !default, $y: 2px);', true],
  // A selector list failing after `,` returns immediately with
  // `css-selectorexpected` on the Ruleset (marker on the `{` token, which
  // dedups the Stylesheet's rule error there); the following `color: red;`
  // then reports `css-lcurlyexpected` at `:` and the Stylesheet reports the
  // leftover `}`.
  ['scss_selector_comma_missing', 'scss', 'a, { color: red; }', true],
  ['less_selector_comma_missing', 'less', 'a, { color: red; }', true],
  // -- wave139: LESS detached rulesets / lookups, guards, mixin `!default`
  // fallback, unknown at-rule delimiter scans, SCSS control-flow preludes,
  // unary `not`, LESS backtick escapes and `@content` arguments -------------
  //
  // LESS detached ruleset values (`@d: { ... }`; upstream `_parseDetachedRuleSet`):
  // the value is a `BodyDeclaration` parsed with `_parseRuleSetDeclaration`, so
  // `needsSemicolon=false`, the body accepts rulesets/mixins/variables, and the
  // anonymous-mixin form `.(@a) { ... }` / `#(@a) { ... }` is allowed. A lookup
  // `@map[a]` / `@map[a][b]` / `@map[]` is part of the variable term
  // (`_addLookupChildren`); a malformed lookup restores the variable, failing the
  // value at `@map` with `css-propertyvalueexpected` and a declarations-loop
  // resync that stops at the `;` (`@map[a; }` also leaves the Stylesheet `}`).
  // Detached rulesets are also accepted as LESS mixin arguments and parameter
  // defaults.
  ['less_detached_semicolon', 'less', '@detached: { color: red; };', true],
  ['less_detached_no_semicolon', 'less', '@detached: { color: red; }', true],
  ['less_detached_empty', 'less', '@detached: { };', true],
  ['less_detached_empty_no_semicolon', 'less', '@d: {}', true],
  ['less_detached_mixin_call', 'less', '@d: { .m(); };', true],
  ['less_detached_mixin_call_no_semicolon', 'less', '@d: { .m(); }', true],
  ['less_detached_rule', 'less', '@d: { .a { color: red; } };', true],
  ['less_detached_variable', 'less', '@d: { @x: 1; };', true],
  ['less_detached_anonymous_mixin', 'less', '@d: .(@a) { color: @a; };', true],
  ['less_detached_anonymous_hash', 'less', '@d: #(@a) { color: @a; };', true],
  ['less_detached_in_rule', 'less', 'a { @d: { color: red; }; }', true],
  ['less_detached_followed_by_rule', 'less', '@d: { color: red; }\na { color: blue; }', true],
  ['less_detached_bad_anonymous_params', 'less', '@d: .(@a !default) { };', true],
  ['less_lookup_map_value', 'less', '@map: { a: 1; }; a { width: @map[a]; }', true],
  ['less_lookup_map_double', 'less', '@map: { a: 1; }; a { width: @map[a][b]; }', true],
  ['less_lookup_map_empty_brackets', 'less', '@map: { a: 1; }; a { width: @map[]; }', true],
  ['less_lookup_property_key', 'less', '@d: { color: red; }; a { width: @d[color]; }', true],
  ['less_lookup_direct_unclosed', 'less', '@map: { a: 1; }; a { width: @map[a; }', true],
  ['less_lookup_direct', 'less', 'a { width: @map[a]; }', true],
  ['less_lookup_scalar', 'less', '@x: 1; a { width: @x[a]; }', true],
  ['less_lookup_at_key', 'less', '@map: { a: 1; }; a { color: @map[@x]; }', true],
  // LESS guards (`_parseGuard` / `_parseGuardCondition`): `when (...)` after mixin
  // parameters and inside selectors (`_parseSelector` adds the guard child, breaks
  // only when `{` follows, and otherwise restores the mark while keeping any guard
  // markers). Missing `)` reports `css-rparentexpected` (deduplicated with the
  // operator `css-termexpected`), a missing condition `css-conditionexpected`,
  // `not` without `(` `css-lparentexpected`; `when ()` is valid.
  ['less_guard_missing_rparen', 'less', '.m(@x) when (@x > { color: @x; }', true],
  ['less_guard_missing_condition', 'less', '.m(@x) when { width: @x; }', true],
  ['less_guard_and_condition', 'less', '.m(@x) when (@x > 1) and (@x < 5) { width: @x; }', true],
  ['less_guard_not_condition', 'less', '.m(@x) when not (@x > 1) { width: @x; }', true],
  ['less_guard_ge_condition', 'less', '.m(@x) when (@x >= 1) { width: @x; }', true],
  ['less_guard_comma_conditions', 'less', '.m(@x) when (@x > 1), (@x < 0) { width: @x; }', true],
  ['less_guard_missing_body', 'less', '.m(@x) when (@x > 1);', true],
  ['less_guard_not_bare', 'less', '.m(@x) when not { width: @x; }', true],
  ['less_guard_empty_parens', 'less', '.m(@x) when () { width: @x; }', true],
  ['less_guard_trailing_and', 'less', '.m(@x) when (@x > 1) and { width: @x; }', true],
  ['less_selector_guard_valid', 'less', 'a when (@x > 1) { color: red; }', true],
  ['less_selector_guard_missing_rparen', 'less', 'a when (@x > { color: red; }', true],
  ['less_selector_guard_missing_condition', 'less', 'a when { color: red; }', true],
  // LESS mixin declaration `!default` fallback: parameter defaults use
  // `_parseExpr(true)` only, so `!default` / `!important` leaves `)` missing;
  // `_tryParseMixinDeclaration` restores and returns null, `_tryParseMixinReference`
  // reports `css-rparentexpected` at `!` without resyncing, and the Stylesheet
  // recovers from the flag ident: `!` is consumed (its rule error deduplicated),
  // `default) { ... }` parses as a recovery ruleset whose missing `{` reports
  // `css-lcurlyexpected` at `)` and resyncs `[CurlyR, SemiColon]`.
  ['less_mixin_param_default_flag', 'less', '.m(@x: 1px !default) { }', true],
  ['less_mixin_param_important_flag', 'less', '.m(@x: 1px !important) { }', true],
  ['less_mixin_param_default_flag_body', 'less', '.m(@x: 1px !default) { color: red; }', true],
  ['less_mixin_hash_default_flag', 'less', '#m(@x: 1px !default) { }', true],
  ['less_mixin_param_global_flag', 'less', '.m(@x: 1px !global) { }', true],
  ['less_mixin_param_foo_flag', 'less', '.m(@x: 1px !foo) { }', true],
  ['less_mixin_param_default_then_second', 'less', '.m(@x: 1px !default, @y: 2px) { }', true],
  ['less_mixin_param_second_default_flag', 'less', '.m(@x: 1px, @y: 2px !default) { }', true],
  ['less_mixin_ref_default_arg', 'less', '.m(@x: 1px !default);', true],
  ['less_mixin_ref_important_arg', 'less', '.m(@x: 1px !important);', true],
  ['less_mixin_call_guard_default', 'less', '.m(@x: 1px !default) when (@x > 1) { }', true],
  // Unknown at-rule delimiter scans (`_parseUnknownAtRule`): curly/paren/bracket
  // depths report `css-rparentexpected` / `css-lbracketexpected` /
  // `css-rcurlyexpected` at the token after the closing block or at EOF, and
  // `css-lparentexpected` / `css-rbracketexpected` for unmatched closers. The
  // balanced cases keep the tolerant block AST (unknownAtRules lint only).
  ['less_unknown_at_paren_block', 'less', '@m(@x: 1px { }', true],
  ['less_unknown_at_paren_block_foo', 'less', '@foo(@x: 1px { }', true],
  ['less_unknown_at_unclosed_paren_eof', 'less', '@foo(bar', true],
  ['less_unknown_at_unclosed_paren_semicolon', 'less', '@foo(bar;', true],
  ['less_unknown_at_unclosed_bracket_eof', 'less', '@foo[bar', true],
  ['less_unknown_at_unclosed_curly_eof', 'less', '@foo { a { color: red; }', true],
  ['less_unknown_at_unclosed_paren_in_block', 'less', '@foo { a( }', true],
  ['less_unknown_at_stray_paren', 'less', '@foo(bar));', true],
  ['less_unknown_at_balanced_block', 'less', '@foo(bar) { a { color: red; } }', true],
  ['less_unknown_at_statement', 'less', '@foo(bar);', true],
  ['less_unknown_at_unmatched_bracket', 'less', '@foo[bar] ]', true],
  ['scss_unknown_at_unclosed_paren_eof', 'scss', '@foo(bar', true],
  ['scss_unknown_at_paren_block', 'scss', '@m(@x: 1px { }', true],
  // SCSS malformed control-flow preludes: `@if` parses its condition with
  // `_parseExpr(true)`; a missing condition finishes the IfStatement at the error
  // token (no block) so the Stylesheet/Declarations recovery reports the ruleset
  // cascade; a parsed condition followed by no `{` reports `css-lcurlyexpected` at
  // the current token and resyncs `[CurlyR, SemiColon]`. `@while` parses a single
  // `_parseBinaryExpr()` and resyncs `[CurlyR]` on a missing expression.
  ['scss_if_missing_condition_cascade', 'scss', '@if { color: red; }', true],
  ['scss_if_condition_stops_at_colon', 'scss', '@if $x color: red; }', true],
  ['scss_if_not_valid', 'scss', '@if not $x { color: red; }', true],
  ['scss_if_and_valid', 'scss', '@if $x and $y { color: red; }', true],
  ['scss_if_function_condition', 'scss', '@if index($list, $x) { color: red; }', true],
  ['scss_if_comparison_condition', 'scss', '@if $x == 1 { color: red; }', true],
  ['scss_if_missing_condition_rule_body', 'scss', '@if { a { color: red; } }', true],
  ['scss_if_missing_body_then_rule', 'scss', '@if $x; a { color: red; }', true],
  ['scss_if_not_missing_condition', 'scss', '@if not { color: red; }', true],
  ['less_escaped_js_value', 'less', 'a { width: `1px`; }', true],
  ['less_escaped_js_tilde', 'less', 'a { width: ~`1px`; }', true],
  ['less_escaped_js_tilde_unclosed', 'less', 'a { width: ~`1px; }', true],
  ['less_escaped_js_value_unclosed', 'less', 'a { width: `1px; }', true],
  // SCSS unary `not` value term (`_parseUnaryOperator`): consumed without
  // restoring on a missing term (`a { color: not; }` -> property value expected at
  // `;`; `@if not { }` -> expression expected at `{`).
  ['less_escaped_js_semicolon', 'less', 'a { width: `1px`; color: red; }', true],
  ['less_tilde_e_function', 'less', 'a { width: ~e("1px"); }', true],
  ['scss_content_followed_by_decl', 'scss', '@mixin m { @content; color: red; }', true],
  // LESS backtick escaped JavaScript (`LESSScanner.escapedJavaScript`): closed
  // literals are `EscapedJavaScript` terms (also after `~`); an unclosed literal is
  // `BadEscapedJavaScript`, accepted as a bare term but `~` reports
  // `css-termexpected` at its start before the bad token continues the value.
  ['scss_content_arg_followed_by_decl', 'scss', '@mixin m { @content(1); color: red; }', true],
  ['scss_content_top_followed_by_rule', 'scss', '@content; a { color: red; }', true],
  ['scss_content_unclosed_paren', 'scss', '@mixin m { @content(1; }', true],
  ['scss_content_bad_comma', 'scss', '@mixin m { @content(,); }', true],
  ['scss_content_bad_second_arg', 'scss', '@mixin m { @content(1, ;); }', true],
  ['scss_content_missing_semicolon', 'scss', '@mixin m { @content color: red; }', true],
  // SCSS `@content` arguments (`_parseMixinContent`): the trailing `;` is left to
  // the declarations/stylesheet loop (so a following declaration has no missing-
  // semicolon cascade), an argument failing after a comma reports
  // `css-expressionexpected`, and a missing `)` reports `css-rparentexpected` at
  // the current token; the port keeps the tolerant CssAtRule shape for completion.
  ['scss_content_block_after', 'scss', '@mixin m { @content { color: red; } }', true],
  ['scss_content_wrong_semi', 'scss', '@mixin m { @content, ; }', true],
  ['scss_value_not_bare', 'scss', 'a { color: not; }', true],
  ['scss_value_not_red', 'scss', 'a { color: not red; }', true],
  ['scss_while_not_missing_condition', 'scss', '@while not { color: red; }', true],
  ['scss_if_not_paren_valid', 'scss', '@if not ($x) { color: red; }', true],
  ['less_escaped_js_arg', 'less', '.m(`1px`);', true],
  ['less_escaped_js_tilde_arg', 'less', '.m(~`1px`);', true],
  ['less_escaped_js_var', 'less', '@x: `1px`; a { width: @x; }', true],
  // Extra valid / edge control-flow and guard shapes (else chains, `@if` comma
  // list, `@while` binary-expression stopping, selector guards that continue as
  // descendant selectors, detached ruleset arguments / nested / parameter defaults).
  ['if_else_valid', 'scss', '@if $x { a { color: red; } } @else { b { color: blue; } }', true],
  ['if_elseif_valid', 'scss', '@if $x { a { color: red; } } @else if $y { b { color: blue; } }', true],
  ['while_two_terms', 'scss', '@while $x y { color: red; }', true],
  ['while_two_terms_semi', 'scss', '@while $x y;', true],
  ['if_comma', 'scss', '@if $x, $y { color: red; }', true],
  ['less_guard_selector_then', 'less', 'a when (@x > 1) b { color: red; }', true],
  ['less_guard_selector_when_b', 'less', 'a when b { color: red; }', true],
  ['less_detached_mixin_arg', 'less', '.mixin({ color: red; });', true],
  ['less_detached_mixin_arg_named', 'less', '.mixin(@x: { color: red; });', true],
  ['less_detached_param', 'less', '.m(@x: { color: red; }) { color: red; }', true],
  ['less_detached_nested', 'less', '@d: { .m() { color: red; } };', true],
  ['less_guard_or', 'less', '.m(@x) when (@x > 1) or (@x < 0) { width: @x; }', true],  // Wave139 follow-up residuals closed after the first fixture batch:
  // `@warn` / `@debug` / `@error` parse an optional `_parseExpr()` and leave
  // the terminator to the enclosing loop (`@warn (1;` -> `css-rparentexpected`
  // at `;`; `@warn 1\n@debug 2;` -> Stylesheet `css-semicolonexpected` at
  // `@debug`); LESS variable names may carry a lookup (`@map[a]: 1;`);
  // `@for` / `@each` / `@if` / `@while` inside `@function` bodies follow the
  // function-body statement grammar (plain declarations are rejected);
  // `@else` / `@else if` chains are consumed by the IfStatement (a malformed
  // `@else $y;` leaves `$y` to become a variable declaration missing `:`);
  // `@for` missing `from` / extra prelude tokens / unary `not` expressions
  // resync `[CurlyR]` and leave the stray outer `}` to the Stylesheet.
  ['warn_unclosed_paren', 'scss', '@warn (1;', true],
  ['debug_unclosed_paren', 'scss', '@debug (;', true],
  ['error_unclosed_paren', 'scss', '@error (1;', true],
  ['warn_missing_semicolon_next', 'scss', '@warn 1\n@debug 2;', true],
  ['less_variable_name_lookup_decl', 'less', '@map[a]: 1;', true],
  ['less_param_default_lookup', 'less', '.m(@x: @map[a]) { }', true],
  ['less_guard_selector_value', 'less', 'a when (@x > 1) { width: @x; }', true],
  ['less_detached_anonymous_mixin_call', 'less', '@d: .(@a) { .m(@a); };', true],
  ['less_lookup_chained_maps', 'less', '@m: { a: { b: 1; }; }; a { width: @m[a][b]; }', true],
  ['less_lookup_interpolated_key', 'less', '@m: { a: 1; }; a { width: @m[@{x}]; }', true],
  ['scss_for_in_function_body', 'scss', '@function f() { @for $i from 1 through 2 { $x: 1px; } @return 1; }', true],
  ['scss_each_in_function_body', 'scss', '@function f() { @each $i in a, b { @warn $i; } @return 1; }', true],
  ['scss_else_after_if_bad_body', 'scss', '@if $x { } @else $y;', true],
  ['scss_else_if_missing_condition', 'scss', '@if $x { } @else if { }', true],
  ['scss_else_in_function', 'scss', '@function f() { @if $x { @return 1; } @else { @return 2; } }', true],
  ['scss_else_chain_then_rule', 'scss', '@if $x { a { color: red; } } @else b { color: blue; }', true],
  ['scss_if_in_function_declaration', 'scss', '@function f() { @if $x { color: red; } }', true],
  ['scss_while_in_function_declaration', 'scss', '@function f() { @while $x { color: red; } }', true],
  ['scss_for_missing_from_body', 'scss', '@for $i 1 through 3 { a { color: $i; } }', true],
  ['scss_for_extra_token_body', 'scss', '@for $i from 1 through 3 x { }', true],
  ['scss_for_not_expression', 'scss', '@for $i from not { }', true],
  ['scss_each_missing_in_body', 'scss', '@each $x a { color: red; }', true],
  ['scss_if_in_function_body_variable', 'scss', '@function f() { @if $x { $y: 1px; @return $y; } }', true],
  ['scss_else_if_in_function', 'scss', '@function f() { @if $x { @return 1; } @else if $y { @return 2; } @else { @return 3; } }', true],
  ['scss_while_in_function_body_variable', 'scss', '@function f() { @while $x { $y: 1px; } @return 1; }', true],
];


function capture() {
  const result = [];
  for (const entry of VALIDATION_CASES) {
    const [name, languageId, text, covered, note] = entry;
    const service = createService(languageId);
    const doc = TextDocument.create(
      `file:///test.${languageId}`,
      languageId,
      1,
      text
    );
    const stylesheet = service.parseStylesheet(doc);
    const diagnostics = service.doValidation(doc, stylesheet);
    const item = {
      name,
      language: languageId,
      text,
      covered,
      diagnostics: diagnostics.map((d) => ({
        range: rangeFromLsp(d.range),
        severity: severityName(d.severity),
        message: d.message,
        code: d.code,
        source: d.source ?? null,
      })),
    };
    if (note) item.note = note;
    result.push(item);
  }
  return result;
}

const cases = capture();
const reference = {
  meta: {
    capturedWith:
      `vscode-css-languageservice@${cssServicePkg.version} (from monaco-editor ${checkoutPkg.version} node_modules)`,
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    monacoCommit: '85549d05',
    cssLanguageServiceVersion: cssServicePkg.version,
    api:
      'getSCSSLanguageService / getLESSLanguageService: parseStylesheet(doc) then doValidation(doc, stylesheet), configured like Monaco CSSWorker (validate:true, cssDefaults.options.lint, languageId scss/less)',
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
    captureScript:
      'test/monaco/languages/css/tools/capture_scss_less_validation.mjs',
    notes: [
      'All three upstream services share one CSSValidation pipeline: ParseErrorCollector entries (parser markers) first, then LintVisitor entries. SCSS/LESS differ only through their parsers and document.languageId (diagnostic source).',
      'covered:true fixtures are exact-parity expectations for the Dart port; covered:false fixtures record upstream behavior the port does not reproduce yet (note explains the deviation) and the Dart test asserts the port still differs.',
      'wave136 closed the last 13 recorded deviations (missing @include names, unclosed function parentheses, declarations in @function bodies, SCSS nested properties, @use/@forward preludes and the SCSS/LESS unclosed string/comment lexical extensions) and added 49 recovery fixtures: 248/248 cases were covered:true.',
      'wave137 closed the non-term value-continuation residual (next-line nested selectors misclassified by the old flat-{ scan; next-line SCSS at-keywords swallowed by the tolerant value parser; LESS invalid-hash/mixin-reference terms; @plugin prelude; !important / !default / !global suffixes; missing-value resync) by porting the upstream expression grammar (`_parseExpr`/`_parseBinaryExpr`/`_parseTerm`/`_parseTermExpression`/`_parseOperation`/`_parsePrio`) and `_tryParseRuleset(true)` dispatch. It added 165 fixtures; 413/413 cases were covered:true.',
      'wave138 closed the malformed interpolation error cascades (SCSS property names and LESS property/selector names: expression/identifier marker on the child, declarations-loop semicolonexpected at the value, Stylesheet rule error at the leftover `}` — collected pre-order), statements starting at `!` (`_parseDeclarations` ends at the token, reports `css-rcurlyexpected` and resyncs `[CurlyR, SemiColon]`, including SCSS nested-property declarations that need no semicolon and leading `;` empty-statement handling), and `!default`/`!global` in parameter defaults (`_parseParameterDeclaration` has no priority suffix: `css-rparentexpected` at `!` plus `[CurlyR]` resync; `_parseFunctionArgument` consumes `!` via non-try `_parsePrio`, so `@include m($x: 1px !default)` reports at the flag ident and `!important` is valid). It added 75 fixtures; covered:true grew from 413 to 488.',
      'wave139 closed the 10 remaining broad-probe divergences and the adjacent non-oracle parser gaps: '
      + 'LESS detached ruleset variable values (`@d: { ... }` with a declarations body, `needsSemicolon=false`, '
      + 'anonymous-mixin parameter lists, mixin arguments and mixin parameter defaults), lookups (`@map[a]`, '
      + '`@map[a][b]`, `@map[]`; a malformed chain restores the variable and fails the value), guards in mixin '
      + 'declarations and selectors (`when`/`not`/`and`/comma conditions; missing `)`/condition markers; guard '
      + 'markers persist when `{` does not follow), the mixin-declaration `!default`/`!important` fallback to a '
      + 'mixin reference plus the recovery-ruleset cascade, unknown-at-rule delimiter-depth scans '
      + '(`_parseUnknownAtRule`), SCSS `@if`/`@for`/`@each`/`@while` prelude parsing with `[CurlyR]`/`[CurlyR, '
      + 'SemiColon]` resyncs and `@else` chains, unary `not` value terms, LESS backtick escaped JavaScript '
      + '(`EscapedJavaScript`/`BadEscapedJavaScript`) and `@content(...)` argument markers (the terminator is '
      + 'left to the enclosing loop). It added 126 fixtures; covered:true grew from 488 to 614.',
      'wave154 adds the two invalid multi-condition `@at-root` header recovery cascades: '
      + '`@at-root (without: media, supports)` reports `css-lcurlyexpected` at the final `}` then '
      + '`css-rparentexpected` at the `,` (the RuleSet marker is collected before its placeholder child), '
      + 'and `@at-root (with: rule) and (without: media)` reports the Stylesheet '
      + '`css-ruleorselectorexpected` at the first stray `}` before the RuleSet `css-lcurlyexpected` at the '
      + 'second `(` (body resync consumes the `.a` `;`); 616/616 cases covered:true.',
      'The upstream SCSS/LESS parsers share the CSS data/lint tables. README/plan: `CSSValidation.doValidation` receives the already-parsed stylesheet; `getSCSSLanguageService`/`getLESSLanguageService` differ only by parser + completion/navigation.',
    ],
  },
  cases,
};
fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
const covered = cases.filter((c) => c.covered).length;
console.log(
  `wrote ${path.relative(process.cwd(), outFile)}: ${cases.length} cases ` +
    `(${covered} covered, ${cases.length - covered} documented deviations)`
);
