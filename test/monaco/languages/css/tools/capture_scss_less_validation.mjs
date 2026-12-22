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

  // -- LESS parser errors --------------------------------------------------
  ['less_missing_colon', 'less', 'a { color red; }', true],
  ['less_missing_value', 'less', 'a { color: ; }', true],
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

  // -- known deviations: syntax error recovery / cascade shape -------------
  ['scss_missing_semicolon_top_level', 'scss', '$c: red\na { color: $c; }', false, "upstream emits css-semicolonexpected + css-ruleorselectorexpected + css-lcurlyexpected; the completion parser has no top-level missing-semicolon recovery (mirrors the CSS slice's documented missing-semicolon deviation)"],
  ['less_missing_semicolon_top_level', 'less', '@c: red\na { color: @c; }', false, "upstream emits css-semicolonexpected + css-ruleorselectorexpected + css-lcurlyexpected; the completion parser has no top-level missing-semicolon recovery"],
  ['scss_missing_semicolon_in_block', 'scss', 'a { color: red\n  background: blue; }', false, "upstream emits css-ruleorselectorexpected + css-semicolonexpected (at `background`); the port's completion parser accepts the value/next declaration without these errors"],
  ['less_missing_semicolon_in_block', 'less', 'a { color: red\n  background: blue; }', false, "upstream emits css-ruleorselectorexpected + css-semicolonexpected (at `background`); the port's completion parser accepts the value/next declaration without these errors"],
  ['scss_bad_interpolation', 'scss', 'a { color: #{$}; }', false, "upstream emits css-ruleorselectorexpected + css-expressionexpected; the completion parser treats the incomplete interpolation tolerantly and emits neither"],
  ['scss_unclosed_interpolation', 'scss', 'a { color: #{$c; }', false, "upstream emits css-rcurlyexpected at `;`; the completion parser's interpolation recovery emits no error"],
  ['scss_unhash_interpolation', 'scss', 'a { color: { $c }; }', false, "upstream emits css-rcurlyexpected at `{`; the port's completion parser emits no error"],
  ['scss_bad_variable_name', 'scss', '$1bad: red;', true],
  ['scss_include_missing_name', 'scss', 'a { @include ; }', false, "upstream emits css-semicolonexpected at EOF then css-identifierexpected at `;`; the port emits no error for the empty include"],
  ['scss_include_missing_name_top_level', 'scss', '@include ;', false, "upstream emits css-identifierexpected at `;`; the port emits no error"],
  ['scss_unclosed_paren', 'scss', 'a { color: rgb(1, 2; }', false, "upstream SCSS emits css-rparentexpected at `;`; the completion parser's function argument scanner stops at `;` silently"],
  ['less_unclosed_paren', 'less', 'a { color: rgb(1, 2; }', false, "upstream LESS emits css-expressionexpected at `}`; the completion parser's function argument scanner stops at `;` silently"],
  ['scss_function_body_declaration', 'scss', '@function f() { color: red; }', false, "upstream emits css-ruleorselectorexpected + css-rcurlyexpected (function bodies reject declarations); the port's function body parser skips unknown tokens silently"],
  ['scss_unclosed_string', 'scss', 'a { content: "hi; }', false, "port keeps the CSS slice's css-unclosedstring lexical extension; upstream emits css-semicolonexpected at EOF instead"],
  ['less_unclosed_string', 'less', 'a { content: "hi; }', false, "port keeps the CSS slice's css-unclosedstring lexical extension; upstream emits css-semicolonexpected at EOF instead"],
  ['scss_unclosed_block_comment', 'scss', 'a { color: red; } /* hi', false, "port keeps the CSS slice's css-unclosedcomment lexical extension; upstream tolerates the unclosed comment silently"],
  ['scss_invalid_hex_value', 'scss', 'a { color: #12; }', false, "upstream emits css-ruleorselectorexpected + css-propertyvalueexpected; the port's SCSS value parser accepts the hash and emits none"],
  ['less_bad_interpolation', 'less', 'a { color: @{ }; }', false, "upstream emits css-ruleorselectorexpected + css-propertyvalueexpected; the port emits no value error and no rule error"],
  ['scss_nested_property_syntax', 'scss', 'a { font: { family: serif; } }', false, "upstream parses SCSS nested properties; the completion parser treats it as a nested ruleset / does not model nested property declarations"],
  ['scss_modifier_bad_keyword', 'scss', '@use "x" foo;', false, "upstream emits css-unknownkeyword; the completion parser has no @use prelude error reporting yet"],
  ['scss_use_with_bad_variable', 'scss', '@use "x" with ($x: );', false, "upstream emits css-varvalueexpected for the module configuration; the completion parser has no @use with(...) validation yet"],
  ['scss_forward_bad_visibility', 'scss', '@forward "x" show;', false, "upstream emits css-identifierexpected for the empty show/hide list; the completion parser has no @forward visibility validation yet"],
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
