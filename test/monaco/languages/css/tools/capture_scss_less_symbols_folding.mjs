#!/usr/bin/env node
// Captures the upstream document-symbols and folding-range oracle for
// SCSS / LESS (plus CSS sanity fixtures).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. The CSS worker picks
// `getSCSSLanguageService` / `getLESSLanguageService` by `languageId`:
//
//   findDocumentSymbols2(document, stylesheet)   (hierarchical DocumentSymbol)
//   findDocumentSymbols(document, stylesheet)    (flat SymbolInformation)
//   getFoldingRanges(document, context)
//
// Symbols are collected by `services/cssNavigation.js` `collectDocumentSymbols`:
//
//   RuleSet selector   -> Class (5)
//   VariableDeclaration-> Variable (13)   name = $var / @var, selection = variable
//   MixinDeclaration   -> Method (6)      body = declarations
//   FunctionDeclaration-> Function (12)   body = declarations
//   Keyframe           -> Class (5)       name = "@keyframes <name>"
//   FontFace           -> Class (5)       name = "@font-face"
//   Media              -> Module (2)      name = "@media <medialist>"
//   SCSS @at-root      -> Class (5)       upstream parses it as a RuleSet
//
// The SCSS/LESS parsers only create FontFace/Keyframe where their
// `_parseRuleSetDeclaration` / `_parseMixInBodyDeclaration` / stylesheet
// statement paths allow it:
//
//   * SCSS: `_parseRuleSetDeclaration` has `_parseFontFace()` and
//     `_parseKeyframe()`, so nested `@font-face` / `@keyframes` are symbols;
//   * LESS: `_parseRuleSetDeclaration` has `_parseKeyframe()` but not
//     `_parseFontFace()` (`@font-face` directly inside a ruleset is an
//     UnknownAtRule and produces no symbol), while `_parseMixInBodyDeclaration`
//     has both;
//   * CSS: CSS `@font-face` / `@keyframes` directly inside a ruleset are
//     UnknownAtRule and produce no symbol (top-level / media / supports /
//     layer / container bodies do).
//
// Folding comes from `services/cssFolding.js`: `getFoldingRanges` picks the
// SCSS / LESS scanner by `document.languageId`. Braces (`{` and the SCSS
// interpolation `#{` scanner token) fold; block comments fold as `comment`;
// `#region` / `#endregion` block comments fold as `region`; SCSS/LESS also
// treat `// #region` / `// #endregion` line comments as region markers.
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_symbols_folding.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_symbols_folding.mjs
//
// All coordinates are 1-based (upstream LSP ranges are 0-based and shifted
// +1). `covered: true` cases are exact-parity expectations for the Dart port.
// `covered: false` is still understood by the test (a documented deviation
// with a `note`), but since wave151 every captured symbol / folding case is
// `covered: true`: the three keyframes parser-level deviations recorded in
// wave140 (`@keyframes #{$name}`, malformed `@keyframes;` and CSS
// `@keyframes { ... }` resync) were closed by porting upstream
// `_parseKeyframe` identifier + `[CurlyR]` resync / `_parseBody` recovery.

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
  'upstream_scss_less_symbols_folding_reference.json'
);

function createService(languageId) {
  const options = { useDefaultDataProvider: true };
  if (languageId === 'scss') return ls.getSCSSLanguageService(options);
  if (languageId === 'less') return ls.getLESSLanguageService(options);
  return ls.getCSSLanguageService(options);
}

function createDocument(text, languageId) {
  return TextDocument.create(`file:///test.${languageId}`, languageId, 1, text);
}

function rangeFromLsp(range) {
  return [
    range.start.line + 1,
    range.start.character + 1,
    range.end.line + 1,
    range.end.character + 1,
  ];
}

function symbolToJson(symbol) {
  const range = symbol.range ?? symbol.location?.range;
  const out = {
    name: symbol.name,
    kind: symbol.kind,
    range: rangeFromLsp(range),
  };
  if (symbol.selectionRange) {
    out.selectionRange = rangeFromLsp(symbol.selectionRange);
  }
  if (symbol.children) {
    out.children = symbol.children.map(symbolToJson);
  }
  return out;
}

function foldingRangeToJson(range) {
  return {
    startLine: range.startLine + 1,
    endLine: range.endLine + 1,
    kind: range.kind ?? null,
  };
}

const SYMBOL_CASES = [
  // -------------------------------------------------------------------------
  // CSS sanity: top-level symbols (rules, media, keyframes, font-face) and
  // the nested-at-rule context rule that the CSS parser uses.
  // -------------------------------------------------------------------------
  {
    name: 'css_top_level_symbols',
    language: 'css',
    text: `body, html {
  margin: 0;
  padding: 0;
}

.card {
  color: red;
  .title { font-weight: bold; }
}

@media screen and (min-width: 600px) {
  .card { display: flex; }
}

@keyframes fade {
  from { opacity: 0; }
  to { opacity: 1; }
}

@font-face {
  font-family: "Custom";
  src: url("custom.woff2");
}
`,
  },
  {
    name: 'css_media_comments_and_empty_prelude',
    language: 'css',
    text: `@media /*x*/ screen and (min-width: 10px) {
  .a { color: red; }
}

@media /*only*/ {
  .b { color: red; }
}

@media screen /*tail*/ {
  .c { color: red; }
}

@keyframes /*c*/ fade {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'css_nested_at_rules',
    language: 'css',
    text: `.x {
  @media screen { .m { color: red; } }
  @supports (display: grid) { .s { display: grid; } }
  @font-face { font-family: F; }
  @keyframes fade { from { opacity: 0; } }
  @layer x { .l { color: red; } }
  @container (min-width: 10px) { .c { color: red; } }
}
`,
  },
  {
    name: 'css_non_symbol_containers',
    language: 'css',
    text: `@supports (display: grid) {
  .s { display: grid; }
}

@layer base {
  .l { color: red; }
}

@container (min-width: 10px) {
  .c { color: red; }
}

@page :first {
  margin: 1cm;
}
`,
  },
  {
    name: 'css_empty_media',
    language: 'css',
    text: `@media {
  a { color: red; }
}
`,
  },

  // -------------------------------------------------------------------------
  // SCSS
  // -------------------------------------------------------------------------
  {
    name: 'scss_top_level_variables',
    language: 'scss',
    text: `$color: red;
$size: 12px !default;
$list: 1, 2, 3;
$map: (a: 1, b: 2);
$computed: $size * 2;
$nested: (
  key: value,
  other: 2px
);
`,
  },
  {
    name: 'scss_mixin_and_function',
    language: 'scss',
    text: `@mixin button($color: blue, $size: 1rem) {
  $local: darken($color, 10%);
  color: $color;
  font-size: $size;

  &:hover {
    color: darken($color, 20%);
  }
}

@mixin plain {
  display: block;
}

@function double($value) {
  $result: $value * 2;
  @return $result;
}

@function no-args() {
  @return 1;
}
`,
  },
  {
    name: 'scss_rules_and_nesting',
    language: 'scss',
    text: `body, html {
  margin: 0;
  padding: 0;
}

.card {
  $gap: 8px;
  padding: $gap;

  &__title {
    font-weight: bold;
  }

  &:hover, &:focus {
    outline: 2px solid blue;
  }

  > .child {
    color: red;
  }
}

%placeholder {
  color: red;
}

#main [data-x="y"] {
  color: blue;
}

@media screen and (min-width: 600px), print {
  .card { display: flex; }
}
`,
  },
  {
    name: 'scss_media_queries',
    language: 'scss',
    text: `@media screen {
  .a { color: red; }

  @media (min-width: 600px) {
    .b { color: red; }
  }
}

@media print {
  .c { color: black; }
}
`,
  },
  {
    name: 'scss_keyframes_fontface',
    language: 'scss',
    text: `@keyframes fade {
  from { opacity: 0; }
  50% { opacity: 0.5; }
  to { opacity: 1; }
}

@-webkit-keyframes spin {
  to { transform: rotate(360deg); }
}

@font-face {
  font-family: "Custom";
  src: url("custom.woff2");
}
`,
  },
  {
    name: 'scss_keyframes_variable_children',
    language: 'scss',
    text: `@keyframes pulse {
  $start: 0.5;
  from {
    $inner: 1;
    opacity: $start;
  }
  to { opacity: 1; }
}
`,
  },
  {
    name: 'scss_keyframes_percentage_lists',
    language: 'scss',
    text: `@keyframes slide {
  0%, 100% { transform: translateX(0); }
  50%, 75% {
    $mid: 10px;
    transform: translateX($mid);
  }
  from, 20% { opacity: 0; }
  to { opacity: 1; }
}
`,
  },
  {
    name: 'scss_interpolation_selectors_and_media',
    language: 'scss',
    text: `.item-#{$i} {
  color: red;
}

@media (min-width: $breakpoint) {
  .grid-#{$cols} { display: grid; }
}

.multi, .other-#{$n} {
  color: blue;
}
`,
  },
  {
    name: 'scss_at_root_variants',
    language: 'scss',
    text: `@at-root {
  .a { color: red; }
  $v: 1;
}

@at-root (without: media) {
  .b { color: red; }
}

@at-root (with: rule) {
  @media screen { .c { color: red; } }
}

.a {
  @at-root {
    .d { color: red; }
  }
}
`,
  },
  {
    name: 'scss_at_root_comma_symbols',
    language: 'scss',
    text: `@at-root .a, .b { color: red; }
`,
  },
  {
    name: 'scss_at_root_comma_symbols_with_children',
    language: 'scss',
    text: `@at-root .a, .b { .c { color: red; } $v: 1; }
`,
  },
  {
    name: 'scss_at_root_invalid_multi_without',
    language: 'scss',
    text: `@at-root (without: media, supports) { .a { color: red; } }
`,
  },
  {
    name: 'scss_at_root_invalid_multi_and',
    language: 'scss',
    text: `@at-root (with: rule) and (without: media) { .a { color: red; } }
`,
  },
  {
    name: 'scss_non_symbol_at_rules',
    language: 'scss',
    text: `@supports (display: grid) {
  .s { display: grid; }
  $sv: 1;
}

@layer base {
  .l { color: red; }
}

@container (min-width: 10px) {
  .c { color: red; }
}

@page :first {
  margin: 1cm;
}

@if $cond {
  .if-rule { color: red; }
  $iv: 2;
}

@for $i from 1 through 2 {
  .for-#{$i} { width: $i; }
}

@each $k in a, b {
  .each-#{$k} { color: red; }
}

@while $cond {
  .while-rule { color: red; }
}

@use "sass:math";
@forward "foo";
@import "bar";

.mixin-user {
  @include button(red);
  @extend %placeholder;
}
`,
  },
  {
    name: 'scss_nested_mixin_and_media',
    language: 'scss',
    text: `.outer {
  @mixin nested($a) {
    $v: 1px;
    color: $a;
  }
  color: red;
}

@media screen {
  @mixin in-media { color: red; }
}
`,
  },
  {
    name: 'scss_nested_at_rules',
    language: 'scss',
    text: `.x {
  @media screen { .m { color: red; } }
  @supports (display: grid) { .s { display: grid; } }
  @font-face { font-family: F; }
  @keyframes fade { from { opacity: 0; } }
  @layer x { .l { color: red; } }
  @container (min-width: 10px) { .c { color: red; } }
}
`,
  },
  {
    name: 'scss_media_comments_and_empty_prelude',
    language: 'scss',
    text: `@media /*x*/ screen and (min-width: 10px) {
  .a { color: red; }
}

@media /*only*/ {
  .b { color: red; }
}

@media screen /*tail*/ {
  .c { color: red; }
}

@media {
  .d { color: red; }
}

@keyframes /*c*/ fade {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_media_without_block',
    language: 'scss',
    text: `@media screen;
.a { color: red; }
`,
  },
  {
    name: 'scss_top_level_media_and_keyframes_with_comments',
    language: 'scss',
    text: `@media print {
  // a line comment in the media body
  .print { color: black; }
}

@keyframes fade /* between */ {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_single_line_rules',
    language: 'scss',
    text: `a { color: red; }
b { color: blue; }
`,
  },

  // -------------------------------------------------------------------------
  // LESS
  // -------------------------------------------------------------------------
  {
    name: 'less_top_level_variables',
    language: 'less',
    text: `@color: red;
@size: 12px;
@var-with-dash: 3;
@computed: @size * 2;
@list: 1, 2, 3;
@font-stack: "Helvetica", Arial, sans-serif;
`,
  },
  {
    name: 'less_lookup_variables',
    language: 'less',
    text: `@map[a]: 1;
@map[a][b]: 2;
@map[foo]: 4;
@after: 5;
`,
  },
  {
    name: 'less_detached_ruleset_variable',
    language: 'less',
    text: `@detached: {
  color: red;
  @inside: 1;
};

@after: 2;
`,
  },
  {
    name: 'less_mixins_and_namespaces',
    language: 'less',
    text: `.mixin(@a: 1px) {
  color: @a;
}

.mixin(@a; @b: 2px) {
  width: @a;
}

#ns {
  .m(@x) {
    width: @x;
  }
}

.outer {
  .inner(@x) {
    width: @x;
  }
}

.anon(@a: 1px) {
  color: @a;
}
`,
  },
  {
    name: 'less_mixin_and_selector_guards',
    language: 'less',
    text: `.m(@a: 1px) when (@a > 0) {
  color: @a;
}

.guarded when (@color = red) {
  color: blue;
}

.m(@a) when (@a > 0), (@a < -10) {
  width: @a;
}
`,
  },
  {
    name: 'less_rules_and_nesting',
    language: 'less',
    text: `.a, .b {
  @local: 1px;
  color: @color;

  .nested {
    width: 2px;
  }

  &:hover {
    color: blue;
  }

  @media screen {
    color: red;
  }
}
`,
  },
  {
    name: 'less_media_queries',
    language: 'less',
    text: `@media {
  .a { color: red; }
}

@media /*x*/ screen and (min-width: 10px) {
  .b { color: red; }
}

@media print {
  .c { color: black; }

  @media (orientation: landscape) {
    .d { color: blue; }
  }
}
`,
  },
  {
    name: 'less_keyframes_and_fontface',
    language: 'less',
    text: `@keyframes fade {
  from { opacity: 0; }
  50% { opacity: 0.5; }
  to { opacity: 1; }
}

@-webkit-keyframes spin {
  to { transform: rotate(360deg); }
}

@font-face {
  font-family: "Custom";
  src: url("custom.woff2");
}
`,
  },
  {
    name: 'less_keyframes_variable_name',
    language: 'less',
    text: `@name: fade;
@keyframes @name {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'less_keyframes_variable_children',
    language: 'less',
    text: `@keyframes fade {
  from {
    @v: 1;
    opacity: 0;
  }
  to { opacity: 1; }
}
`,
  },
  {
    name: 'less_keyframes_percentage_lists',
    language: 'less',
    text: `@keyframes slide {
  0%, 100% { transform: translateX(0); }
  50%, 75% {
    @mid: 10px;
    transform: translateX(@mid);
  }
  from, 20% { opacity: 0; }
  to { opacity: 1; }
}
`,
  },
  {
    name: 'less_non_symbol_at_rules',
    language: 'less',
    text: `@supports (display: grid) {
  .s { display: grid; }
  @sv: 1;
}

@layer base {
  .l { color: red; }
}

@container (min-width: 10px) {
  .c { color: red; }
}

@plugin "my-plugin";
@import "foo";
@import (css) "bar";
`,
  },
  {
    name: 'less_nested_at_rules',
    language: 'less',
    text: `.x {
  @media screen { .m { color: red; } }
  @supports (display: grid) { .s { display: grid; } }
  @font-face { font-family: F; }
  @keyframes fade { from { opacity: 0; } }
  @layer x { .l { color: red; } }
  @container (min-width: 10px) { .c { color: red; } }
}
`,
  },
  {
    name: 'less_mixin_references_are_not_symbols',
    language: 'less',
    text: `@color: red;

.mixin();
.mixin(@color);
#ns > .mixin();

.a {
  .mixin();
  .nested {
    color: @color;
  }
}
`,
  },
  {
    name: 'less_media_comments_and_prelude',
    language: 'less',
    text: `@media /*x*/ screen and (min-width: 10px) {
  .a { color: red; }
}
@media /*only*/ {
  .b { color: red; }
}
@media screen /*tail*/ {
  .c { color: red; }
}
@keyframes /*c*/ fade {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'less_media_without_block',
    language: 'less',
    text: `@media screen;
.a { color: red; }
`,
  },
  {
    name: 'less_single_line_rules',
    language: 'less',
    text: `.a { color: red; }
.b { color: blue; }
`,
  },

  // -------------------------------------------------------------------------
  // Wave151: keyframes identifiers and missing-identifier recovery.
  // The first three cases were wave140's documented deviations; the port now
  // matches upstream for all of them:
  //   * SCSS `_parseIdent` keyframe identifier: `#{...}` interpolation is part
  //     of the identifier span (`@keyframes #{$name}` symbol name + selection);
  //   * a missing `_parseKeyframeIdent` fails with `css-identifierexpected`
  //     at the first token after the at-keyword and resyncs `[CurlyR]`
  //     token-by-token (no brace nesting), consuming the first `}` — so
  //     `@keyframes;` spans the following ruleset and CSS `@keyframes { ... }`
  //     ends at the first keyframe selector's `}`, leaving the outer `}` to
  //     stylesheet recovery;
  //   * a parsed identifier must be followed by `{`, else
  //     `css-lcurlyexpected` + `[CurlyR, SemiColon]` resync.
  // All cases are exact-parity fixtures (`covered: true`).
  // -------------------------------------------------------------------------
  {
    name: 'scss_keyframes_interpolation_name',
    language: 'scss',
    text: `$name: fade;
@keyframes #{$name} {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_keyframes_without_identifier_recovery',
    language: 'scss',
    text: `@keyframes;
.b { color: red; }
`,
  },
  {
    name: 'css_keyframes_without_identifier_recovery',
    language: 'css',
    text: `@keyframes {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_keyframes_interpolation_prefix',
    language: 'scss',
    text: `$name: fade;
@keyframes spin-#{$name} {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_keyframes_interpolation_multiple',
    language: 'scss',
    text: `$a: x; $b: y;
@keyframes #{$a}-#{$b} {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_keyframes_without_identifier_block',
    language: 'scss',
    text: `@keyframes {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'scss_keyframes_without_identifier_nested',
    language: 'scss',
    text: `@keyframes;
.b { .c { color: red; } }
`,
  },
  {
    name: 'scss_keyframes_without_identifier_two_rules',
    language: 'scss',
    text: `@keyframes;
.b { color: red; }
.c { color: blue; }
`,
  },
  {
    name: 'less_keyframes_without_identifier_recovery',
    language: 'less',
    text: `@keyframes;
.b { color: red; }
`,
  },
  {
    name: 'less_keyframes_without_identifier_block',
    language: 'less',
    text: `@keyframes {
  from { opacity: 0; }
}
`,
  },
  {
    name: 'css_keyframes_without_identifier_semi',
    language: 'css',
    text: `@keyframes;
.b { color: red; }
`,
  },
  {
    name: 'css_keyframes_without_identifier_two_rules',
    language: 'css',
    text: `@keyframes {
  from { opacity: 0; }
  to { opacity: 1; }
}
.c { color: red; }
`,
  },
  {
    name: 'less_page_at_rule_variable_path',
    language: 'less',
    text: `@page :first {
  margin: 1cm;
}
`,
  },
  {
    name: 'less_dollar_variable_in_mixin_body',
    language: 'less',
    text: `.outer {
  .inner(@x) {
    $v: 1px;
    width: @x;
  }
}
`,
  },
];

const FOLDING_CASES = [
  // -------------------------------------------------------------------------
  // CSS sanity
  // -------------------------------------------------------------------------
  {
    name: 'css_blocks_comments_regions',
    language: 'css',
    text: `/* #region A */
.a {
  /* one
     two */
  color: red;
}
/* #endregion */
`,
  },
  {
    name: 'css_line_region_markers_ignored',
    language: 'css',
    text: `// #region A
.a {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'css_empty_media',
    language: 'css',
    text: `@media {
}
`,
  },

  // -------------------------------------------------------------------------
  // SCSS
  // -------------------------------------------------------------------------
  {
    name: 'scss_line_region_basic',
    language: 'scss',
    text: `// #region A
.a {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'scss_line_region_with_description',
    language: 'scss',
    text: `// #region A -- description
.a {
  color: red;
}
// #endregion trailing
`,
  },
  {
    name: 'scss_line_region_mixed_markers',
    language: 'scss',
    text: `// #region A
.a {
  color: red;
}
/* #endregion */

/* #region B */
.b {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'scss_nested_line_regions',
    language: 'scss',
    text: `// #region outer
.a {
  // #region inner
  color: red;
  // #endregion
}
// #endregion
`,
  },
  {
    name: 'scss_region_inside_rule',
    language: 'scss',
    text: `.a {
  // #region start
  color: red;
  // #endregion
}
`,
  },
  {
    name: 'scss_region_malformed_marker',
    language: 'scss',
    text: `// #regionA
.a {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'scss_region_across_rules',
    language: 'scss',
    text: `// #region group
.a {
  color: red;
}
.b {
  color: blue;
}
// #endregion
`,
  },
  {
    name: 'scss_multiline_interpolation',
    language: 'scss',
    text: `$x: 1px;
.item-#{
  $x
} {
  color: red;
}
`,
  },
  {
    name: 'scss_inline_interpolation',
    language: 'scss',
    text: `.item-#{$i} {
  color: red;
}
`,
  },
  {
    name: 'scss_line_and_block_comments',
    language: 'scss',
    text: `// one line
/*
 multi
 line
*/
.a {
  // inside
  color: red;
}
`,
  },
  {
    name: 'scss_braces_in_strings_and_comments',
    language: 'scss',
    text: `.a {
  content: "}";
  /* } */
  color: red;
}
`,
  },
  {
    name: 'scss_limit_1',
    language: 'scss',
    rangeLimit: 1,
    text: `// #region A
.a {
  color: red;
}
// #endregion
.b {
  color: blue;
}
`,
  },
  {
    name: 'scss_limit_2',
    language: 'scss',
    rangeLimit: 2,
    text: `// #region A
.a {
  color: red;
}
// #endregion
.b {
  color: blue;
}
`,
  },
  {
    name: 'scss_crlf_line_region',
    language: 'scss',
    text: '// #region A\r\n.a {\r\n  color: red;\r\n}\r\n// #endregion\r\n',
  },
  {
    name: 'scss_multiline_block_region_marker',
    language: 'scss',
    text: `/* #region A
still inside marker */
.a {
  color: red;
}
/* #endregion */
`,
  },

  // -------------------------------------------------------------------------
  // LESS
  // -------------------------------------------------------------------------
  {
    name: 'less_line_region_basic',
    language: 'less',
    text: `// #region A
.a {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'less_line_region_mixed_markers',
    language: 'less',
    text: `// #region A
.a {
  color: red;
}
/* #endregion */

/* #region B */
.b {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'less_nested_line_regions',
    language: 'less',
    text: `// #region outer
.a {
  // #region inner
  color: red;
  // #endregion
}
// #endregion
`,
  },
  {
    name: 'less_region_inside_rule',
    language: 'less',
    text: `.a {
  // #region start
  color: red;
  // #endregion
}
`,
  },
  {
    name: 'less_region_malformed_marker',
    language: 'less',
    text: `// #regionA
.a {
  color: red;
}
// #endregion
`,
  },
  {
    name: 'less_region_across_rules',
    language: 'less',
    text: `// #region group
.a {
  color: red;
}
.b {
  color: blue;
}
// #endregion
`,
  },
  {
    name: 'less_at_interpolation_multiline',
    language: 'less',
    text: `@p: red;
.x-@{
  @p
} {
  color: red;
}
`,
  },
  {
    name: 'less_at_interpolation_inline',
    language: 'less',
    text: `.x-@{p} {
  color: red;
}
`,
  },
  {
    name: 'less_line_and_block_comments',
    language: 'less',
    text: `// one line
/*
 multi
 line
*/
.a {
  // inside
  color: red;
}
`,
  },
  {
    name: 'less_limit_1',
    language: 'less',
    rangeLimit: 1,
    text: `// #region A
.a {
  color: red;
}
// #endregion
.b {
  color: blue;
}
`,
  },
  {
    name: 'less_limit_2',
    language: 'less',
    rangeLimit: 2,
    text: `// #region A
.a {
  color: red;
}
// #endregion
.b {
  color: blue;
}
`,
  },
  {
    name: 'less_crlf_line_region',
    language: 'less',
    text: '// #region A\r\n.a {\r\n  color: red;\r\n}\r\n// #endregion\r\n',
  },
];

function captureSymbols() {
  return SYMBOL_CASES.map((entry) => {
    const service = createService(entry.language);
    const doc = createDocument(entry.text, entry.language);
    const stylesheet = service.parseStylesheet(doc);
    const result = {
      name: entry.name,
      language: entry.language,
      text: entry.text,
      covered: entry.covered !== false,
      hierarchical: service.findDocumentSymbols2(doc, stylesheet).map(symbolToJson),
      flat: service.findDocumentSymbols(doc, stylesheet).map(symbolToJson),
    };
    if (entry.note) result.note = entry.note;
    return result;
  });
}

function captureFolding() {
  return FOLDING_CASES.map((entry) => {
    const service = createService(entry.language);
    const doc = createDocument(entry.text, entry.language);
    const ranges = service.getFoldingRanges(
      doc,
      entry.rangeLimit == null ? undefined : { rangeLimit: entry.rangeLimit }
    );
    return {
      name: entry.name,
      language: entry.language,
      text: entry.text,
      rangeLimit: entry.rangeLimit ?? null,
      covered: true,
      ranges: ranges.map(foldingRangeToJson),
    };
  });
}

const reference = {
  meta: {
    capturedWith:
      `vscode-css-languageservice@${cssServicePkg.version} ` +
      `(from monaco-editor ${checkoutPkg.version} node_modules)`,
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    monacoCommit: '85549d05',
    cssLanguageServiceVersion: cssServicePkg.version,
    api:
      'getSCSSLanguageService / getLESSLanguageService / getCSSLanguageService: ' +
      'parseStylesheet(doc) then findDocumentSymbols2 / findDocumentSymbols; ' +
      'getFoldingRanges(doc, rangeLimit ? {rangeLimit} : undefined)',
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]; ' +
      'folding lines are 1-based inclusive',
    captureScript:
      'test/monaco/languages/css/tools/capture_scss_less_symbols_folding.mjs',
    notes: [
      'Symbols come from services/cssNavigation.js collectDocumentSymbols: RuleSet selectors -> Class(5), VariableDeclaration -> Variable(13), MixinDeclaration -> Method(6), FunctionDeclaration -> Function(12), Keyframe -> Class(5) named "@keyframes <name>", FontFace -> Class(5) named "@font-face", Media -> Module(2) named "@media <medialist>"; SCSS "@at-root" is parsed as a RuleSet by upstream and becomes a Class symbol whose selector text includes the optional query.',
      'The parser context decides whether @font-face / @keyframes are symbol nodes: CSS turns both directly inside a ruleset into UnknownAtRule (no symbol); LESS keeps @keyframes in a ruleset (symbol) but turns @font-face there into UnknownAtRule; SCSS allows both in rulesets; @font-face directly in a LESS mixin body is a FontFace. @keyframes keyframe selectors (from/to/50%) are not RuleSets upstream and produce no child symbols; SCSS/LESS variables inside a keyframes body are children of the keyframes symbol.',
      'SCSS/LESS @media symbols use the upstream Medialist text: leading/trailing comments and whitespace are excluded from the name and selection range; an empty prelude still yields "@media " with selection at the "{" (or ";" when there is no block).',
      'LESS lookup variable declarations (@map[a]: value;) expose upstream Variable.getName()/getText() ranges that stop before the final "]": name and selection range are "@map[a" / "@map[a][b".',
      'Folding uses services/cssFolding.js and the SCSS/LESS scanners: braces, SCSS "InterpolationFunction" (#{), block comments, /* #region */ markers, and (SCSS/LESS only) "// #region" / "// #endregion" line-comment markers; CSS does not treat "//" as a comment. Range limiting, sort order and overlap removal match upstream.',
      'covered:true fixtures are exact-parity expectations for the Dart port; covered:false fixtures would record known parser-level deviations with a note (the Dart test asserts the port still differs). Wave151 promoted the last three symbol deviations to covered:true, so every captured symbol and folding case is exact parity now.',
      'wave140 implements the SCSS/LESS document-symbols + folding-range surface over the existing css_scss_less_parser AST, including keyframe percentage selectors (50% / 0%, 100%, comma lists) for SCSS/LESS symbols and the // #region / // #endregion folding markers. LESS @page :first and a $variable inside a LESS mixin body now match upstream via the variable/mixin symbol collectors; they are covered parity cases.',
      'wave151 closes the wave140 keyframes parser-level deviations by porting upstream cssParser._parseKeyframe/SCSSParser._parseKeyframeIdent/LESSParser._parseKeyframeIdent: SCSS identifiers include interpolation pieces (`@keyframes #{$name}`, `spin-#{$name}`, `#{$a}-#{$b}`) as one symbol name/selection range; a missing identifier reports css-identifierexpected at the first token after the at-keyword and resyncs [CurlyR] token-by-token consuming the first `}`, so `@keyframes;` spans the following ruleset and `@keyframes { ... }` ends at the first keyframe selector `}` (leaving the outer `}` to stylesheet recovery); a parsed identifier must be followed by `{` or css-lcurlyexpected is reported and [CurlyR, SemiColon] resynced. The capture now covers those shapes plus additional SCSS/LESS/CSS recovery variants; all symbol and folding cases are covered:true.',
      'wave154 adds the SCSS `@at-root` comma selector-list symbols (`@at-root .a, .b` -> Class symbols `@at-root .a` and `.b`, ranges from each selector start to the rule end; nested symbols attach to the last selector like upstream `collectDocumentSymbols`) and the two invalid multi-condition `@at-root` recovery symbol cases: `@at-root (without: media, supports)` emits one Class named through the placeholder-resynced `}` (`@at-root (without: media, supports) { .a { color: red; }`), and `@at-root (with: rule) and (without: media)` emits `@at-root (with: rule) and` ending at the resynced `;`. All symbol and folding cases remain covered:true.',
    ],
  },
  symbolCases: captureSymbols(),
  foldingCases: captureFolding(),
};

fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
const symbolCovered = reference.symbolCases.filter((c) => c.covered).length;
const foldingCovered = reference.foldingCases.filter((c) => c.covered).length;
console.log(
  `wrote ${path.relative(process.cwd(), outFile)}: ` +
    `${reference.symbolCases.length} symbol cases (${symbolCovered} covered, ` +
    `${reference.symbolCases.length - symbolCovered} documented deviations), ` +
    `${reference.foldingCases.length} folding cases (${foldingCovered} covered)`
);
