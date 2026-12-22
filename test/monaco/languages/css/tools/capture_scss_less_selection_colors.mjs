#!/usr/bin/env node
// Captures the upstream document-colors and selection-range oracle for
// SCSS / LESS (plus CSS sanity and documented residual cases, wave141).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. The CSS worker picks
// `getCSSLanguageService` / `getSCSSLanguageService` /
// `getLESSLanguageService` by `languageId`, and the language-specific parser
// (CSSParser / SCSSParser / LESSParser) is the only difference for these two
// features:
//
//   findDocumentColors(document, stylesheet)
//     `services/cssNavigation.js` walks the AST pre-order and calls
//     `languageFacts/colors.js` `getColorValue(node)`:
//       * HexColorValue -> `#RGB/#RGBA/#RRGGBB/#RRGGBBAA` with valid hex
//         digits (no parent check);
//       * Function -> rgb/rgba/hsl/hsla/hwb (case-sensitive) from its args;
//       * Identifier -> only when its parent is a Term, and not when the
//         Term's BinaryExpression is a `ListEntry.key` (SCSS map keys);
//         so unquoted attribute-selector values, LESS guard conditions and
//         `@supports` declaration values are colors, while media-feature
//         value identifiers and selector/property names are not;
//       * LESS lookup identifiers (`@map[red]`) are Identifier under a plain
//         Node, never a Term.
//     Value subtrees that feed colors include SCSS/LESS function/mixin
//     parameter defaults (`$a: red`), named mixin/function arguments
//     (`@include foo($a: green)`), LESS guards (`when (@a = red)`),
//     SCSS `@use`/`@forward ... with ($x: red)`, `@content(red)`, and the
//     `@media` / `@container` / `@supports` preludes:
//       * media/container feature values are `MediaFeature` children:
//         direct identifiers are not colors, but hex values, color
//         functions, parenthesized values (`(color: (red))`) and function
//         arguments (`rgb(red, 0, 0)`) are;
//       * `@supports (color: red)` parses a real Declaration -> Expression,
//         so named colors are reported; a nested `((color: red))` condition
//         is parsed but discarded upstream and reports nothing.
//   getColorPresentations(document, stylesheet, color, range)
//     four labels in order: rgb/rgba, hex (with an alpha hex digit when
//     translucent), hsl/hsla, hwb.
//   getSelectionRanges(document, positions, stylesheet)
//     `services/cssSelectionRange.js` walks `findChildAtOffset(offset, true)`
//     to the root, skips nodes equal to their parent's range, adds the
//     "inside the braces" step for Declarations, and collapses positions
//     outside any node. The chain shape is therefore entirely determined by
//     the parser AST (Nodelist parameter wrappers, operators, map/list
//     entries, control statements, preludes, ...).
//
// The port implements document colors for SCSS/LESS (wave141) on top of
// `css_scss_less_parser.dart`; selection ranges are covered for the
// constructs whose AST matches upstream (parameter-list `Nodelist` wrappers
// and LESS `.mixin` inner identifiers were added in wave141; the remaining
// parser-shape gaps are captured as `covered:false` documented deviations and
// asserted to still differ in
// `css_scss_less_selection_colors_upstream_test.dart`).
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_selection_colors.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_selection_colors.mjs
//
// All coordinates are 1-based (upstream LSP ranges are 0-based and shifted
// +1). Dart never runs Node; every expectation here is committed test data.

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
  'upstream_scss_less_selection_colors_reference.json'
);

function createService(languageId) {
  const options = { useDefaultDataProvider: true };
  if (languageId === 'scss') return ls.getSCSSLanguageService(options);
  if (languageId === 'less') return ls.getLESSLanguageService(options);
  return ls.getCSSLanguageService(options);
}

function range1(range) {
  return [
    range.start.line + 1,
    range.start.character + 1,
    range.end.line + 1,
    range.end.character + 1,
  ];
}

function positionsFor(text) {
  const lines = text.split(/\r?\n/);
  const positions = [];
  for (let li = 0; li < lines.length; li++) {
    for (let col = 1; col <= lines[li].length + 1; col++) {
      positions.push([li + 1, col]);
    }
  }
  return positions;
}

const colorFixtures = [
 {
  "name": "scss_var_colors",
  "language": "scss",
  "text": "$c1: #fff;\n$c2: red;\n$c3: rgb(1, 2, 3);\n$c4: rgba(1, 2, 3, .5);\n$c5: hsl(120, 100%, 50%);\n$c6: (a: red, b: #00ff00);\n$c7: red !default;\n$c8: 1px solid blue;\n",
  "covered": true
 },
 {
  "name": "scss_map_keys",
  "language": "scss",
  "text": "$m: (red: 1, #fff: 2, blue: #000);\n",
  "covered": true
 },
 {
  "name": "scss_mixin_args",
  "language": "scss",
  "text": "@mixin foo($a) { color: $a; }\n@include foo(red);\n@include foo(#ff0000);\n@include foo(rgb(1, 2, 3));\n",
  "covered": true
 },
 {
  "name": "scss_control",
  "language": "scss",
  "text": "@if red == #fff { .a { color: red; } }\n@each $c in red, blue, #fff { .x { color: $c; } }\n@for $i from 1 through 3 { .y { color: #abc; } }\n",
  "covered": true
 },
 {
  "name": "scss_interp_colors",
  "language": "scss",
  "text": ".#{\"red\"} { color: red; }\n.a { #{\"color\"}: #fff; content: \"#fff red\"; }\n$x: #{red};\n",
  "covered": true
 },
 {
  "name": "scss_named_contexts",
  "language": "scss",
  "text": ".red { color: red; }\n#blue { color: #blue; }\n.red .green { color: currentColor; }\n@keyframes red { from { color: red; } }\n@media (color: red) { .a { color: red; } }\n",
  "covered": true
 },
 {
  "name": "scss_comments_strings",
  "language": "scss",
  "text": "// color: #fff\n/* red #fff rgb(1,2,3) */\n.a {\n  content: \"red #fff\";\n  color: red; // #fff\n}\n",
  "covered": true
 },
 {
  "name": "scss_url",
  "language": "scss",
  "text": "a {\n  background: url(#fff);\n  background: url(red);\n  fill: url(\"#abc\");\n}\n",
  "covered": true
 },
 {
  "name": "scss_functions",
  "language": "scss",
  "text": "a {\n  color: darken(red, 10%);\n  color: lighten(#fff, 10%);\n  color: rgba(red, .5);\n  color: mix(red, blue, 50%);\n  color: rgb(1, 2, 3, 4);\n}\n",
  "covered": true
 },
 {
  "name": "scss_extend",
  "language": "scss",
  "text": "%red { color: red; }\n.a { @extend %red; }\n.b { @extend .blue; }\n",
  "covered": true
 },
 {
  "name": "less_var_colors",
  "language": "less",
  "text": "@c1: #fff;\n@c2: red;\n@c3: rgb(1, 2, 3);\n@c4: rgba(1, 2, 3, .5);\n@c5: hsl(120, 100%, 50%);\n@c6: red !important;\n@c7: 1px solid blue;\n",
  "covered": true
 },
 {
  "name": "less_mixin_args",
  "language": "less",
  "text": ".mixin(@a) { color: @a; }\n.a { .mixin(red); .mixin(#ff0000); .mixin(rgb(1, 2, 3)); }\n",
  "covered": true
 },
 {
  "name": "less_named_contexts",
  "language": "less",
  "text": ".red { color: red; }\n#blue { color: #blue; }\n@media (color: red) { .a { color: red; } }\n@keyframes red { from { color: red; } }\n",
  "covered": true
 },
 {
  "name": "less_comments_strings",
  "language": "less",
  "text": "// color: #fff\n/* red #fff rgb(1,2,3) */\n.a {\n  content: \"red #fff\";\n  color: red; // #fff\n}\n",
  "covered": true
 },
 {
  "name": "less_url",
  "language": "less",
  "text": "a {\n  background: url(#fff);\n  background: url(red);\n  fill: url(\"#abc\");\n}\n",
  "covered": true
 },
 {
  "name": "less_functions",
  "language": "less",
  "text": "a {\n  color: darken(red, 10%);\n  color: lighten(#fff, 10%);\n  color: fade(red, 50%);\n  color: rgba(1, 2, 3, .5);\n  color: rgb(1, 2, 3, 4);\n}\n",
  "covered": true
 },
 {
  "name": "less_detached_guard",
  "language": "less",
  "text": "@d: { color: #fff; background: red; };\n.mixin(@a) when (@a = red) { color: blue; }\n@map: { a: #123; b: green; };\n.a { width: @map[a]; color: @d[color]; }\n",
  "covered": true
 },
 {
  "name": "less_interp",
  "language": "less",
  "text": "@name: red;\n.@{name} { color: @name; }\n.a { content: \"@{name}\"; background: url(@{name}); }\n",
  "covered": true
 },
 {
  "name": "css_colors_check",
  "language": "css",
  "text": "a { color: red; background: #fff; border: 1px solid rgb(1, 2, 3); }\n.a { --x: #abc; }\n",
  "covered": true
 },
 {
  "name": "scss_module_with",
  "language": "scss",
  "text": "@use \"sass:color\" with ($primary: red, $accent: #fff);\n@forward \"theme\" with ($bg: blue, $fg: #000);\n",
  "covered": true
 },
 {
  "name": "scss_use_as",
  "language": "scss",
  "text": "@use \"sass:color\" as c;\n.a { color: c.adjust(red, $lightness: 10%); }\n",
  "covered": true
 },
 {
  "name": "scss_atroot_query",
  "language": "scss",
  "text": ".a { @at-root (without: red) { .b { color: blue; } } }\n",
  "covered": true
 },
 {
  "name": "scss_content_args",
  "language": "scss",
  "text": "@mixin m { @content(red); }\n@include m using ($x) { color: blue; }\n",
  "covered": true
 },
 {
  "name": "scss_each_map",
  "language": "scss",
  "text": "@each $k, $v in (red: #fff, blue: green) { .x { color: $v; } }\n@each $c in (red, blue) { .y { color: $c; } }\n",
  "covered": true
 },
 {
  "name": "scss_while",
  "language": "scss",
  "text": "$i: 0;\n@while $i < red { $i: 1; }\n",
  "covered": true
 },
 {
  "name": "scss_interp",
  "language": "scss",
  "text": ".#{red} { color: blue; }\n$v: #{green};\n.a { #{\"x\": red} }\n",
  "covered": true
 },
 {
  "name": "scss_fn_named_args",
  "language": "scss",
  "text": "@function f($a: red, $b: #fff) { @return $a; }\n.x { color: f($a: green, $b: blue); }\n",
  "covered": true
 },
 {
  "name": "scss_mixin_arg_maps",
  "language": "scss",
  "text": "@include foo((red: 1, a: blue), (green: #fff));\n",
  "covered": true
 },
 {
  "name": "less_guard_iscolor",
  "language": "less",
  "text": ".m(@a) when (iscolor(red)) and (@a = blue) { color: green; }\n.n(@a) when (default()) { color: #abc; }\n",
  "covered": true
 },
 {
  "name": "less_lookup_map_literal",
  "language": "less",
  "text": "@c: (red: #fff, blue: green);\n@d: (red);\n.e { color: @c[red]; }\n",
  "covered": true
 },
 {
  "name": "less_import_opts",
  "language": "less",
  "text": "@import (red) \"x\";\n@import (reference, inline) \"y\";\n.a { color: red; }\n",
  "covered": true
 },
 {
  "name": "less_plugin_args",
  "language": "less",
  "text": "@plugin (red) \"x\";\n.a { color: blue; }\n",
  "covered": true
 },
 {
  "name": "less_content",
  "language": "less",
  "text": ".m() { .x { color: red; } }\n.a { .m(); }\n",
  "covered": true
 },
 {
  "name": "less_escaped",
  "language": "less",
  "text": "@x: ~\"red\";\n@y: e(\"blue\");\n.a { filter: e(%(\"%d\", 1)); color: green; }\n",
  "covered": true
 },
 {
  "name": "less_detached_param",
  "language": "less",
  "text": ".m(@x: { color: red; }) { color: blue; }\n.a { .m(); }\n",
  "covered": true
 },
 {
  "name": "less_named_args",
  "language": "less",
  "text": ".m(@a: red; @b: #fff) { color: @a; }\n.a { .m(@b: green; @a: blue); }\n",
  "covered": true
 },
 {
  "name": "less_mixin_guard_sel",
  "language": "less",
  "text": ".a when (@x = red), (@y = blue) { color: green; }\n",
  "covered": true
 },
 {
  "name": "css_supports_media",
  "language": "css",
  "text": "@supports (color: red) { .x { color: green; } }\n@media (color: blue) { .y { color: #fff; } }\n@keyframes red { from { color: red; } }\n",
  "covered": true
 },
 {
  "name": "css_map_like",
  "language": "css",
  "text": ".a { color: (red: 1); background: (blue); }\n@supports (color: (red: 1)) { .b { color: green; } }\n",
  "covered": false,
  "note": "CSS parser recovery for a colon inside a parenthesized value differs (`color: (red: 1); background: (blue)`): upstream stops the Expression at the failed Operation and recovers `background` as a selector; the port keeps parsing declarations and reports `blue` as an extra color."
 },
 {
  "name": "scss_attr_selector",
  "language": "scss",
  "text": "[data-x=\"red\"] { color: red; }\na[href=red] { color: blue; }\n",
  "covered": true
 },
 {
  "name": "scss_selector_pseudo",
  "language": "scss",
  "text": ":not(red) { color: blue; }\n:a:hover { color: red; }\n",
  "covered": true
 },
 {
  "name": "less_selector_guard_media",
  "language": "less",
  "text": "@media screen and (color: red) { .a { color: blue; } }\n.b when (@x = green) { color: red; }\n",
  "covered": true
 },
 {
  "name": "scss_vars",
  "language": "scss",
  "text": "$c1: #fff;\n$c2: red;\n$c3: rgb(1, 2, 3);\n$c4: rgba(1, 2, 3, .5);\n$c5: hsl(120, 100%, 50%);\n$c6: (a: red, b: #00ff00);\n$c7: red !default;\n$c8: 1px solid blue;\n$c9: #abc #def;\n$c10: transparent;\n$c11: currentColor;\n",
  "covered": true
 },
 {
  "name": "scss_return_debug",
  "language": "scss",
  "text": "@function f() { @return red; }\n@function g() { @return #fff; }\n@debug red;\n@warn \"red\";\n@error #123;\n@function h() { @return(rgb(1, 2, 3)); }\n",
  "covered": true
 },
 {
  "name": "scss_comments_strings_url",
  "language": "scss",
  "text": "// color: #fff\n/* red #fff rgb(1,2,3) */\n.a {\n  content: \"red #fff\";\n  color: red; // #fff\n  background: url(#fff);\n  background: url(red);\n  fill: url(\"#abc\");\n  grid-template-areas: \"a #111 b\";\n}\n",
  "covered": true
 },
 {
  "name": "scss_maps_nested",
  "language": "scss",
  "text": "$a: (x: red, y: (z: blue));\n$b: (red blue: 1);\n$c: (#fff #000: 2);\n$d: (red solid: 1);\n$e: (a: 1px red);\n",
  "covered": true
 },
 {
  "name": "scss_module",
  "language": "scss",
  "text": "@use \"sass:color\";\na { color: color.adjust(red, $lightness: 10%); color: color.mix(red, blue); }\n",
  "covered": true
 },
 {
  "name": "scss_placeholder_extend",
  "language": "scss",
  "text": "%base { color: red; }\n.a { @extend %base; }\n.b { @extend .red; }\n.c { @extend #fff; }\n",
  "covered": true
 },
 {
  "name": "less_vars",
  "language": "less",
  "text": "@c1: #fff;\n@c2: red;\n@c3: rgb(1, 2, 3);\n@c4: rgba(1, 2, 3, .5);\n@c5: hsl(120, 100%, 50%);\n@c6: red !important;\n@c7: 1px solid blue;\n@c8: transparent;\n@c9: currentColor;\n",
  "covered": true
 },
 {
  "name": "less_guards",
  "language": "less",
  "text": ".mixin(@a) when (@a = red) { color: blue; }\n.m2(@a) when (red = @a) { color: #fff; }\n.m3(@a) when (@a = red), (@a = green) { color: #abc; }\n.m4(@a) when (iscolor(red)) { color: red; }\n.m5(@a) when not (@a = red) { color: blue; }\n.m6(@a) when (default()) { color: #123; }\n.a { .mixin(1); }\n",
  "covered": true
 },
 {
  "name": "less_comments_strings_url",
  "language": "less",
  "text": "// color: #fff\n/* red #fff rgb(1,2,3) */\n.a {\n  content: \"red #fff\";\n  color: red; // #fff\n  background: url(#fff);\n  background: url(red);\n  fill: url(\"#abc\");\n}\n",
  "covered": true
 },
 {
  "name": "less_lookup",
  "language": "less",
  "text": "@map: { red: #fff; blue: green; };\n@list: red green blue;\n.a { color: @map[red]; background: @map[blue]; border-color: @list[1]; }\n",
  "covered": true
 },
 {
  "name": "less_detached",
  "language": "less",
  "text": "@d: { color: red; background: #fff; };\n.b { color: blue; }\n@d2: { .c { color: green; } };\n",
  "covered": true
 },
 {
  "name": "less_import_plugin",
  "language": "less",
  "text": "@import (reference) \"red.less\";\n@plugin \"red-plugin\";\n.a { color: red; }\n",
  "covered": true
 },
 {
  "name": "less_misc",
  "language": "less",
  "text": "@x: ~\"red\";\n@y: e(\"red\");\n@z: (red);\n.w when (@x = red) { color: blue; }\n@supports (color: red) { .a { color: green; } }\n.guard(@a) when (@a > 1) and (@a < 10) { color: #abc; }\n",
  "covered": true
 },
 {
  "name": "media_attr_00_css",
  "language": "css",
  "text": "@media (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_00_scss",
  "language": "scss",
  "text": "@media (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_00_less",
  "language": "less",
  "text": "@media (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_01_css",
  "language": "css",
  "text": "@media (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_01_scss",
  "language": "scss",
  "text": "@media (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_01_less",
  "language": "less",
  "text": "@media (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_02_css",
  "language": "css",
  "text": "@media (color: #fff red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_02_scss",
  "language": "scss",
  "text": "@media (color: #fff red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_02_less",
  "language": "less",
  "text": "@media (color: #fff red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_03_css",
  "language": "css",
  "text": "@media (red: 1) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_03_scss",
  "language": "scss",
  "text": "@media (red: 1) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_03_less",
  "language": "less",
  "text": "@media (red: 1) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_04_css",
  "language": "css",
  "text": "@media (color = #fff) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model media-feature range forms (`(color = #fff)`); upstream reports the hex value, the port reports only the body declaration color."
 },
 {
  "name": "media_attr_04_scss",
  "language": "scss",
  "text": "@media (color = #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_04_less",
  "language": "less",
  "text": "@media (color = #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_05_css",
  "language": "css",
  "text": "@media (#fff = color) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model media-feature range forms (`(#fff = color)`); upstream reports the hex value, the port reports only the body declaration color."
 },
 {
  "name": "media_attr_05_scss",
  "language": "scss",
  "text": "@media (#fff = color) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_05_less",
  "language": "less",
  "text": "@media (#fff = color) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_06_css",
  "language": "css",
  "text": "@media (width > 100px) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_06_scss",
  "language": "scss",
  "text": "@media (width > 100px) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_06_less",
  "language": "less",
  "text": "@media (width > 100px) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_07_css",
  "language": "css",
  "text": "@media (color: hsl(120, 100%, 50%)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_07_scss",
  "language": "scss",
  "text": "@media (color: hsl(120, 100%, 50%)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_07_less",
  "language": "less",
  "text": "@media (color: hsl(120, 100%, 50%)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_08_css",
  "language": "css",
  "text": "@media (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_08_scss",
  "language": "scss",
  "text": "@media (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_08_less",
  "language": "less",
  "text": "@media (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_09_css",
  "language": "css",
  "text": "@media (not (color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_09_scss",
  "language": "scss",
  "text": "@media (not (color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_09_less",
  "language": "less",
  "text": "@media (not (color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_10_css",
  "language": "css",
  "text": "@media ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_10_scss",
  "language": "scss",
  "text": "@media ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_10_less",
  "language": "less",
  "text": "@media ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_11_css",
  "language": "css",
  "text": "@media ((color: (red))) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model nested media conditions (`((color: (red)))`); upstream reports the nested value color, the port only the body color."
 },
 {
  "name": "media_attr_11_scss",
  "language": "scss",
  "text": "@media ((color: (red))) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_11_less",
  "language": "less",
  "text": "@media ((color: (red))) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_12_css",
  "language": "css",
  "text": "@media (not (color: #fff)) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model nested media conditions (`(not (color: #fff))`); upstream reports the nested hex color, the port only the body color."
 },
 {
  "name": "media_attr_12_scss",
  "language": "scss",
  "text": "@media (not (color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_12_less",
  "language": "less",
  "text": "@media (not (color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_13_css",
  "language": "css",
  "text": "@media ((color: #fff)) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model nested media conditions (`((color: #fff))`); upstream reports the nested hex color, the port only the body color."
 },
 {
  "name": "media_attr_13_scss",
  "language": "scss",
  "text": "@media ((color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_13_less",
  "language": "less",
  "text": "@media ((color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_14_css",
  "language": "css",
  "text": "@media ((color: rgb(red, 0, 0))) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model nested media conditions (`((color: rgb(red, 0, 0)))`); upstream reports the function argument color, the port only the body color."
 },
 {
  "name": "media_attr_14_scss",
  "language": "scss",
  "text": "@media ((color: rgb(red, 0, 0))) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_14_less",
  "language": "less",
  "text": "@media ((color: rgb(red, 0, 0))) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_15_css",
  "language": "css",
  "text": "@media (color: red) or (color: blue) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_15_scss",
  "language": "scss",
  "text": "@media (color: red) or (color: blue) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_15_less",
  "language": "less",
  "text": "@media (color: red) or (color: blue) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_16_css",
  "language": "css",
  "text": "@media ((color: red) and (width > 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_16_scss",
  "language": "scss",
  "text": "@media ((color: red) and (width > 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_16_less",
  "language": "less",
  "text": "@media ((color: red) and (width > 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_17_css",
  "language": "css",
  "text": "@media (color: red) and (not (color: #fff)) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser does not model nested media conditions (`(not (color: #fff))` after `and`); upstream reports the nested hex color, the port only the body color."
 },
 {
  "name": "media_attr_17_scss",
  "language": "scss",
  "text": "@media (color: red) and (not (color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_17_less",
  "language": "less",
  "text": "@media (color: red) and (not (color: #fff)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_18_css",
  "language": "css",
  "text": "@media (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_18_scss",
  "language": "scss",
  "text": "@media (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_18_less",
  "language": "less",
  "text": "@media (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_19_css",
  "language": "css",
  "text": "@media (color: #fff) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_19_scss",
  "language": "scss",
  "text": "@media (color: #fff) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_19_less",
  "language": "less",
  "text": "@media (color: #fff) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_20_css",
  "language": "css",
  "text": "@media (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_20_scss",
  "language": "scss",
  "text": "@media (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_20_less",
  "language": "less",
  "text": "@media (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_21_css",
  "language": "css",
  "text": "@container (color: #fff) { .a { color: red; } }",
  "covered": false,
  "note": "CSS parser keeps the `@container` prelude as flat prelude terms (no MediaFeature/value nodes); upstream reports the container feature hex color, the port does not."
 },
 {
  "name": "media_attr_21_scss",
  "language": "scss",
  "text": "@container (color: #fff) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_21_less",
  "language": "less",
  "text": "@container (color: #fff) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_22_css",
  "language": "css",
  "text": "@container (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": false,
  "note": "CSS parser keeps the `@container` prelude as flat prelude terms; upstream reports the container feature color function, the port does not."
 },
 {
  "name": "media_attr_22_scss",
  "language": "scss",
  "text": "@container (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_22_less",
  "language": "less",
  "text": "@container (color: rgb(1, 2, 3)) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_23_css",
  "language": "css",
  "text": "@container (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_23_scss",
  "language": "scss",
  "text": "@container (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_23_less",
  "language": "less",
  "text": "@container (color: red) { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_24_css",
  "language": "css",
  "text": "@container (color: (red)) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser keeps the `@container` prelude as flat prelude terms; upstream reports the parenthesized container value color, the port does not."
 },
 {
  "name": "media_attr_24_scss",
  "language": "scss",
  "text": "@container (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_24_less",
  "language": "less",
  "text": "@container (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_25_css",
  "language": "css",
  "text": "@container (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": false,
  "note": "CSS parser keeps the `@container` prelude as flat prelude terms; upstream reports the container function argument color, the port does not."
 },
 {
  "name": "media_attr_25_scss",
  "language": "scss",
  "text": "@container (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_25_less",
  "language": "less",
  "text": "@container (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_26_css",
  "language": "css",
  "text": "@layer red { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_26_scss",
  "language": "scss",
  "text": "@layer red { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_26_less",
  "language": "less",
  "text": "@layer red { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_27_css",
  "language": "css",
  "text": "@layer #fff { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_27_scss",
  "language": "scss",
  "text": "@layer #fff { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_27_less",
  "language": "less",
  "text": "@layer #fff { .a { color: red; } }",
  "covered": true
 },
 {
  "name": "media_attr_28_css",
  "language": "css",
  "text": "@supports (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_28_scss",
  "language": "scss",
  "text": "@supports (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_28_less",
  "language": "less",
  "text": "@supports (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_29_css",
  "language": "css",
  "text": "@supports (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_29_scss",
  "language": "scss",
  "text": "@supports (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_29_less",
  "language": "less",
  "text": "@supports (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_30_css",
  "language": "css",
  "text": "@supports (color: rgb(1, 2, 3)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_30_scss",
  "language": "scss",
  "text": "@supports (color: rgb(1, 2, 3)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_30_less",
  "language": "less",
  "text": "@supports (color: rgb(1, 2, 3)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_31_css",
  "language": "css",
  "text": "@supports (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_31_scss",
  "language": "scss",
  "text": "@supports (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_31_less",
  "language": "less",
  "text": "@supports (color: (red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_32_css",
  "language": "css",
  "text": "@supports (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_32_scss",
  "language": "scss",
  "text": "@supports (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_32_less",
  "language": "less",
  "text": "@supports (color: rgb(red, 0, 0)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_33_css",
  "language": "css",
  "text": "@supports (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_33_scss",
  "language": "scss",
  "text": "@supports (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_33_less",
  "language": "less",
  "text": "@supports (color: red) and (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_34_css",
  "language": "css",
  "text": "@supports ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_34_scss",
  "language": "scss",
  "text": "@supports ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_34_less",
  "language": "less",
  "text": "@supports ((color: red)) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_35_css",
  "language": "css",
  "text": "@supports not (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_35_scss",
  "language": "scss",
  "text": "@supports not (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_35_less",
  "language": "less",
  "text": "@supports not (color: red) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_36_css",
  "language": "css",
  "text": "@supports (color: red) or (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_36_scss",
  "language": "scss",
  "text": "@supports (color: red) or (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_36_less",
  "language": "less",
  "text": "@supports (color: red) or (color: #fff) { .a { color: blue; } }",
  "covered": true
 },
 {
  "name": "media_attr_37_css",
  "language": "css",
  "text": "[href=red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_37_scss",
  "language": "scss",
  "text": "[href=red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_37_less",
  "language": "less",
  "text": "[href=red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_38_css",
  "language": "css",
  "text": "[href=\"red\"] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_38_scss",
  "language": "scss",
  "text": "[href=\"red\"] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_38_less",
  "language": "less",
  "text": "[href=\"red\"] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_39_css",
  "language": "css",
  "text": "[href='red'] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_39_scss",
  "language": "scss",
  "text": "[href='red'] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_39_less",
  "language": "less",
  "text": "[href='red'] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_40_css",
  "language": "css",
  "text": "[href=red i] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_40_scss",
  "language": "scss",
  "text": "[href=red i] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_40_less",
  "language": "less",
  "text": "[href=red i] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_41_css",
  "language": "css",
  "text": "[href=#fff] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_41_scss",
  "language": "scss",
  "text": "[href=#fff] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_41_less",
  "language": "less",
  "text": "[href=#fff] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_42_css",
  "language": "css",
  "text": "[href=rgb(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_42_scss",
  "language": "scss",
  "text": "[href=rgb(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_42_less",
  "language": "less",
  "text": "[href=rgb(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_43_css",
  "language": "css",
  "text": "[href=RED] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_43_scss",
  "language": "scss",
  "text": "[href=RED] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_43_less",
  "language": "less",
  "text": "[href=RED] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_44_css",
  "language": "css",
  "text": "[href=none] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_44_scss",
  "language": "scss",
  "text": "[href=none] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_44_less",
  "language": "less",
  "text": "[href=none] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_45_css",
  "language": "css",
  "text": "[href=transparent] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_45_scss",
  "language": "scss",
  "text": "[href=transparent] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_45_less",
  "language": "less",
  "text": "[href=transparent] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_46_css",
  "language": "css",
  "text": "[href=currentColor] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_46_scss",
  "language": "scss",
  "text": "[href=currentColor] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_46_less",
  "language": "less",
  "text": "[href=currentColor] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_47_css",
  "language": "css",
  "text": "[data-x=red]:hover { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_47_scss",
  "language": "scss",
  "text": "[data-x=red]:hover { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_47_less",
  "language": "less",
  "text": "[data-x=red]:hover { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_48_css",
  "language": "css",
  "text": "[href = red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_48_scss",
  "language": "scss",
  "text": "[href = red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_48_less",
  "language": "less",
  "text": "[href = red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_49_css",
  "language": "css",
  "text": "[href=#GGG] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_49_scss",
  "language": "scss",
  "text": "[href=#GGG] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_49_less",
  "language": "less",
  "text": "[href=#GGG] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_50_css",
  "language": "css",
  "text": "[href=#12] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_50_scss",
  "language": "scss",
  "text": "[href=#12] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_50_less",
  "language": "less",
  "text": "[href=#12] { color: blue; }",
  "covered": false,
  "note": "invalid attribute-selector hash recovery differs (`[href=#GGG] { color: blue; }`): upstream fails the attribute selector and loses the following declaration, the port parses the rule normally and reports the body color (color detection itself agrees)."
 },
 {
  "name": "media_attr_51_css",
  "language": "css",
  "text": "[href=rgb(300,0,0)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_51_scss",
  "language": "scss",
  "text": "[href=rgb(300,0,0)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_51_less",
  "language": "less",
  "text": "[href=rgb(300,0,0)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_52_css",
  "language": "css",
  "text": "[href=RgB(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_52_scss",
  "language": "scss",
  "text": "[href=RgB(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_52_less",
  "language": "less",
  "text": "[href=RgB(1,2,3)] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_53_css",
  "language": "css",
  "text": "[data-x=\"red\"] { color: red; }\na[href=red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_53_scss",
  "language": "scss",
  "text": "[data-x=\"red\"] { color: red; }\na[href=red] { color: blue; }",
  "covered": true
 },
 {
  "name": "media_attr_53_less",
  "language": "less",
  "text": "[data-x=\"red\"] { color: red; }\na[href=red] { color: blue; }",
  "covered": true
 }
];

const selectionFixtures = [
 {
  "name": "scss_vars",
  "language": "scss",
  "text": "$primary: #336699;\n.a {\n  color: $primary;\n  width: 10px + 5px;\n}\n",
  "covered": false,
  "note": "operator nodes inside SCSS expressions (`10px + 5px`) are not modelled; upstream selection includes the `+` operator child."
 },
 {
  "name": "scss_import",
  "language": "scss",
  "text": "@use \"sass:math\";\n@import \"foo\";\n$map: (a: 1, b: red);\n",
  "covered": false,
  "note": "`@import` at-rule end and stylesheet end differ: the port includes the trailing semicolon in `@import` (upstream ends before it) and ends the stylesheet at the last child instead of the last consumed token."
 },
 {
  "name": "scss_mixin",
  "language": "scss",
  "text": "@mixin foo($a, $b: 2px) {\n  color: $a;\n  margin: $b;\n}\n.a { @include foo(1px, $b: 3px); }\n",
  "covered": true
 },
 {
  "name": "scss_function",
  "language": "scss",
  "text": "@function bar($x) {\n  @return $x * 2;\n}\n.a { width: bar(5px); }\n",
  "covered": false,
  "note": "operator node inside `@return $x * 2` is not modelled (same operator deviation as CSS `calc`)."
 },
 {
  "name": "scss_if",
  "language": "scss",
  "text": "$x: 1;\n@if $x > 0 {\n  .a { color: red; }\n} @else {\n  .b { color: blue; }\n}\n",
  "covered": false,
  "note": "SCSS `@if` control-statement nodes and its condition operator (`$x > 0`) are not modelled in the selection tree."
 },
 {
  "name": "scss_for",
  "language": "scss",
  "text": "@for $i from 1 through 3 {\n  .item-#{$i} { width: 2px * $i; }\n}\n",
  "covered": false,
  "note": "SCSS `@for` statement prelude nodes (`for`/`from`/`through` expression wrappers) are not modelled."
 },
 {
  "name": "scss_each",
  "language": "scss",
  "text": "$sizes: 10px, 20px;\n@each $s in $sizes {\n  .m-#{$s} { margin: $s; }\n}\n",
  "covered": false,
  "note": "SCSS `@each` statement prelude nodes and comma-list expression wrappers are not modelled."
 },
 {
  "name": "scss_extend",
  "language": "scss",
  "text": "%base { color: red; }\n.a { @extend %base; }\n",
  "covered": false,
  "note": "`@extend` selector children (`SimpleSelector`/`Identifier` for `%base`) are not modelled; upstream chain includes the extend target."
 },
 {
  "name": "scss_keyframes",
  "language": "scss",
  "text": "@keyframes fade {\n  from { opacity: 0; }\n  50% { opacity: .5; }\n  to { opacity: 1; }\n}\n",
  "covered": false,
  "note": "the upstream `@keyframes` keyword `Node` child (the `@keyframes` token range) is not modelled."
 },
 {
  "name": "scss_nested",
  "language": "scss",
  "text": ".a {\n  font: {\n    family: serif;\n    size: 12px;\n  }\n  &:hover { color: red; }\n  .b & { color: blue; }\n}\n",
  "covered": false,
  "note": "nested property blocks (`font: { ... }`) are modelled as a single `Declarations` over the inner content range: upstream adds the `{...}` / body ranges step."
 },
 {
  "name": "scss_interp",
  "language": "scss",
  "text": ".a-#{$x} {\n  #{$prop}: 1px;\n  content: \"hi #{$name}\";\n}\n",
  "covered": false,
  "note": "SCSS selector interpolation splits the identifier differently: the port adds a `.a-` prefix node and misses the upstream `Interpolation`/`Identifier` chain."
 },
 {
  "name": "scss_content",
  "language": "scss",
  "text": "@mixin wrapper {\n  @content;\n}\n@include wrapper {\n  color: red;\n}\n",
  "covered": true
 },
 {
  "name": "scss_atroot",
  "language": "scss",
  "text": ".a {\n  @at-root .b { color: red; }\n}\n",
  "covered": false,
  "note": "upstream parses `@at-root .b { }` as a RuleSet with selector children; the port keeps a generic at-rule with no prelude/selector nodes."
 },
 {
  "name": "scss_media",
  "language": "scss",
  "text": "@media screen and (min-width: 100px) {\n  .a { color: red; }\n}\n",
  "covered": false,
  "note": "the SCSS/LESS `@media` prelude AST (`Medialist`/`MediaQuery`/`MediaCondition`/`MediaFeature`) is not modelled in the SCSS/LESS parser (the CSS parser builds it)."
 },
 {
  "name": "scss_debug",
  "language": "scss",
  "text": "@debug 1 + 2;\n@warn \"careful\";\n@error \"bad\";\n",
  "covered": false,
  "note": "SCSS/LESS stylesheet end excludes trailing semicolons (port ends at the last child), and `@debug`/`@warn`/`@error` expression/end ranges differ."
 },
 {
  "name": "scss_placeholder",
  "language": "scss",
  "text": "%foo { color: red; }\n.bar { @extend %foo; }\n",
  "covered": false,
  "note": "`@extend` selector child nodes are not modelled (same as scss_extend); the placeholder rule itself matches."
 },
 {
  "name": "scss_comment",
  "language": "scss",
  "text": "// line comment\n/* block\n   comment */\n.a {\n  color: red; // trailing\n}\n",
  "covered": true
 },
 {
  "name": "scss_calc",
  "language": "scss",
  "text": "a {\n  width: calc(100% - 10px);\n  color: rgba(1, 2, 3, .5);\n}\n",
  "covered": false,
  "note": "operator nodes inside `calc(...)` are not modelled (the documented CSS selection deviation shared by SCSS/LESS)."
 },
 {
  "name": "less_vars",
  "language": "less",
  "text": "@primary: #336699;\n.a {\n  color: @primary;\n  width: 10px + 5px;\n}\n",
  "covered": false,
  "note": "operator node inside LESS `10px + 5px` is not modelled (same operator deviation)."
 },
 {
  "name": "less_mixin",
  "language": "less",
  "text": ".mixin(@a; @b: 2px) {\n  color: @a;\n  margin: @b;\n}\n.a { .mixin(1px; 3px); }\n",
  "covered": true
 },
 {
  "name": "less_ns",
  "language": "less",
  "text": "#ns {\n  .mixin() { color: red; }\n}\n.a { #ns > .mixin(); }\n",
  "covered": false,
  "note": "namespace chain (`#ns > .mixin()`): upstream keeps a namespace `Nodelist` + `Identifier` child (`#ns`) alongside the final mixin identifier; the port models only the final identifier."
 },
 {
  "name": "less_nested",
  "language": "less",
  "text": ".a {\n  color: red;\n  .b { color: blue; }\n  &:hover { color: green; }\n}\n",
  "covered": true
 },
 {
  "name": "less_import",
  "language": "less",
  "text": "@import \"foo.less\";\n@import (reference) \"bar.less\";\n.a { color: red; }\n",
  "covered": false,
  "note": "LESS `@import` option list (`(reference)`) and at-rule end/semicolon handling differ: upstream Import ends before `;` and has the option nodes; the port includes the semicolon and has no option children."
 },
 {
  "name": "less_media",
  "language": "less",
  "text": "@media screen and (min-width: 100px) {\n  .a { color: red; }\n}\n",
  "covered": false,
  "note": "the SCSS/LESS `@media` prelude AST (`Medialist`/`MediaQuery`/`MediaCondition`/`MediaFeature`) is not modelled in the SCSS/LESS parser."
 },
 {
  "name": "less_keyframes",
  "language": "less",
  "text": "@keyframes fade {\n  from { opacity: 0; }\n  50% { opacity: .5; }\n  to { opacity: 1; }\n}\n",
  "covered": false,
  "note": "the upstream `@keyframes` keyword `Node` child and keyframe-selector structure differ from the port keyframe rule/selector nodes."
 },
 {
  "name": "less_interp",
  "language": "less",
  "text": "@name: foo;\n.@{name}-x {\n  @{prop}: 1px;\n  content: \"hi @{name}\";\n}\n",
  "covered": true
 },
 {
  "name": "less_detached",
  "language": "less",
  "text": "@d: { color: red; };\n.a { @d(); }\n",
  "covered": false,
  "note": "upstream detached rulesets add a `BodyDeclaration` wrapper (`{ ... }`) step; the port attaches `Declarations` directly with its inner-content range."
 },
 {
  "name": "less_guard",
  "language": "less",
  "text": ".mixin(@a) when (@a > 1) {\n  color: red;\n}\n.a { .mixin(2); }\n",
  "covered": false,
  "note": "LESS `LessGuard`/`GuardCondition`/`Expression`/operator nodes are not in the selection tree (guard expressions are captured for colors only); the parameter-list wrapper now matches."
 },
 {
  "name": "less_lookup",
  "language": "less",
  "text": "@map: { a: 1; b: 2; };\n.a { width: @map[a]; }\n",
  "covered": false,
  "note": "LESS lookup `Node` child (`@map[a]`) and its bracket wrapper are not modelled; the port adds an `other` term wrapper around the lookup."
 },
 {
  "name": "less_plugin",
  "language": "less",
  "text": "@plugin \"my-plugin\";\n.a { color: red; }\n",
  "covered": false,
  "note": "the `@plugin` literal node (`StringLiteral`) is not modelled; upstream chain includes the literal range."
 },
 {
  "name": "less_escape",
  "language": "less",
  "text": "@min768: ~\"(min-width: 768px)\";\n@media @min768 {\n  .a { color: red; }\n}\n",
  "covered": false,
  "note": "LESS escaped value (`~\"...\"`) and variable media prelude (`@media @min768`) structures differ from the upstream AST."
 },
 {
  "name": "less_comment",
  "language": "less",
  "text": "// line comment\n/* block\n   comment */\n.a {\n  color: red; // trailing\n}\n",
  "covered": true
 },
 {
  "name": "less_calc",
  "language": "less",
  "text": "a {\n  width: calc(100% - 10px);\n  color: rgba(1, 2, 3, .5);\n}\n",
  "covered": false,
  "note": "operator node inside `calc(...)` is not modelled (same operator deviation)."
 },
 {
  "name": "css_sanity",
  "language": "css",
  "text": "a {\n  color: red;\n  width: calc(100% - 10px);\n}\n@media screen and (min-width: 10px) { .b { color: #fff; } }\n",
  "covered": false,
  "note": "CSS parser documented deviations: `calc()` operators are not modelled; media prelude `and` is a `preludeTerm` in the port while upstream has no node for it."
 },
 {
  "name": "scss_rule_basic",
  "language": "scss",
  "text": ".a, #b > .c {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": false,
  "note": "ID selector `#b` is modelled as an id selector containing an inner name node (`b`); upstream `#id` is one SimpleSelector child with no inner node (2 positions)."
 },
 {
  "name": "scss_variable_simple",
  "language": "scss",
  "text": "$primary: #336699;\n$gutter: 8px;\n.a {\n  color: $primary;\n  margin: $gutter;\n}\n",
  "covered": true
 },
 {
  "name": "scss_function_params",
  "language": "scss",
  "text": "@function bar($x, $y: 2px) {\n  @return $x;\n}\n.a { width: bar(5px); }\n",
  "covered": true
 },
 {
  "name": "scss_include_positional",
  "language": "scss",
  "text": "@mixin foo($a) { color: $a; }\n.a { @include foo(red); }\n",
  "covered": true
 },
 {
  "name": "scss_placeholder_only",
  "language": "scss",
  "text": "%foo { color: red; }\n.bar { color: blue; }\n",
  "covered": true
 },
 {
  "name": "scss_nested_rules",
  "language": "scss",
  "text": ".a {\n  color: red;\n  .b { color: blue; }\n  &:hover { color: green; }\n}\n",
  "covered": true
 },
 {
  "name": "scss_include_using",
  "language": "scss",
  "text": "@mixin wrapper {\n  @content;\n}\n@include wrapper using ($a: 1px) {\n  color: $a;\n}\n",
  "covered": true
 },
 {
  "name": "scss_return_simple",
  "language": "scss",
  "text": "@function bar($x) {\n  @return $x;\n}\n.a { width: bar(5px); }\n",
  "covered": true
 },
 {
  "name": "scss_include_named",
  "language": "scss",
  "text": "@mixin foo($a: 1px, $b: 2px) { color: $a; }\n.a { @include foo($a: green); }\n",
  "covered": true
 },
 {
  "name": "less_rule_basic",
  "language": "less",
  "text": ".a, #b > .c {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": false,
  "note": "ID selector `#b` is modelled as an id selector containing an inner name node (`b`); upstream `#id` is one SimpleSelector child with no inner node (2 positions)."
 },
 {
  "name": "less_variable_simple",
  "language": "less",
  "text": "@primary: #336699;\n@size: 8px;\n.a {\n  color: @primary;\n  margin: @size;\n}\n",
  "covered": true
 },
 {
  "name": "css_rule_basic",
  "language": "css",
  "text": "a, .b > .c {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": true
 },
 {
  "name": "css_comment_rule",
  "language": "css",
  "text": "/* comment */\n.a { color: red; }\n",
  "covered": true
 },
 {
  "name": "scss_rule_simple",
  "language": "scss",
  "text": ".a {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": true
 },
 {
  "name": "less_rule_simple",
  "language": "less",
  "text": ".a {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": true
 },
 {
  "name": "css_rule_simple",
  "language": "css",
  "text": ".a {\n  color: red;\n  margin: 4px;\n}\n",
  "covered": true
 },
 {
  "name": "scss_selector_list",
  "language": "scss",
  "text": ".a, .b {\n  color: red;\n}\n",
  "covered": true
 },
 {
  "name": "scss_selector_desc",
  "language": "scss",
  "text": ".a .b {\n  color: red;\n}\n",
  "covered": true
 },
 {
  "name": "scss_selector_attr",
  "language": "scss",
  "text": "a[href=\"x\"]:hover {\n  color: red;\n}\n",
  "covered": false,
  "note": "attribute-selector value expression nodes (`BinaryExpression`/`Term`/`Identifier`) are not modelled; the port has only the attribute selector span."
 },
 {
  "name": "scss_map_keys",
  "language": "scss",
  "text": "$m: (red: 1, #fff: 2, blue: #000);\n",
  "covered": false,
  "note": "SCSS map entries (`ListEntry`/`BinaryExpression` wrappers) are not modelled in the port value AST; named-color map-key skipping is applied out of band."
 },
 {
  "name": "scss_fn_named_args",
  "language": "scss",
  "text": "@function f($a: red, $b: #fff) { @return $a; }\n.x { color: f($a: green, $b: blue); }\n",
  "covered": false,
  "note": "parameter default expressions are kept out of the selection tree (color-only subtrees), and named-argument value wrapping differs from the upstream `Expression`-before-`Variable` child order."
 },
 {
  "name": "scss_attr_selector",
  "language": "scss",
  "text": "[data-x=\"red\"] { color: red; }\na[href=red] { color: blue; }\n",
  "covered": false,
  "note": "attribute-selector value expression nodes (`BinaryExpression`/`Term`/`Identifier`) are not modelled; the port has only the attribute selector span."
 }
];

const colorCases = [];
for (const fixture of colorFixtures) {
  const service = createService(fixture.language);
  const uri = `file:///test.${fixture.language}`;
  const document = TextDocument.create(uri, fixture.language, 1, fixture.text);
  const stylesheet = service.parseStylesheet(document);
  const colors = service
    .findDocumentColors(document, stylesheet)
    .map((info) => ({
      range: range1(info.range),
      color: info.color,
      presentations: service
        .getColorPresentations(document, stylesheet, info.color, info.range)
        .map((presentation) => ({
          label: presentation.label,
          textEdit: {
            range: range1(presentation.textEdit.range),
            newText: presentation.textEdit.newText,
          },
        })),
    }));
  const entry = {
    name: fixture.name,
    language: fixture.language,
    text: fixture.text,
    covered: fixture.covered,
    colors,
  };
  if (fixture.note !== undefined) entry.note = fixture.note;
  colorCases.push(entry);
}

const selectionCases = [];
for (const fixture of selectionFixtures) {
  const service = createService(fixture.language);
  const uri = `file:///test.${fixture.language}`;
  const document = TextDocument.create(uri, fixture.language, 1, fixture.text);
  const stylesheet = service.parseStylesheet(document);
  const positions = positionsFor(fixture.text);
  const ranges = service.getSelectionRanges(
    document,
    positions.map(([line, character]) => ({
      line: line - 1,
      character: character - 1,
    })),
    stylesheet
  );
  const chains = ranges.map((range) => {
    const chain = [];
    let current = range;
    while (current) {
      chain.push(range1(current.range));
      current = current.parent;
    }
    return chain;
  });
  const entry = {
    name: fixture.name,
    language: fixture.language,
    text: fixture.text,
    covered: fixture.covered,
    positions,
    chains,
  };
  if (fixture.note !== undefined) entry.note = fixture.note;
  selectionCases.push(entry);
}

const reference = {
  meta: {
    cssLanguageServiceVersion: cssServicePkg.version,
    monacoVersion: checkoutPkg.version,
    api: 'getCSSLanguageService / getSCSSLanguageService / getLESSLanguageService / findDocumentColors / getColorPresentations / getSelectionRanges',
    captureScript: 'tools/capture_scss_less_selection_colors.mjs',
    notes: [
      'SCSS/LESS document colors: full upstream parity for the captured fixtures, including map-key identifier suppression, parameter defaults, named arguments, guards, module `with (...)` config values, `@content(...)` args, `@media` / `@container` / `@supports` prelude values, unquoted attribute-selector values and prelude hex/function/parenthesized-value rules.',
      'Selection ranges: covered cases exercise the upstream AST shape (rules, selectors, declarations, values, SCSS/LESS variables, mixin/function parameter-list Nodelist, `@include` arguments incl. `using (...)`, nested rules, comments, @content blocks). `covered:false` cases record the remaining parser-shape gaps (operators, control statements, map/list entries, preludes, @extend targets, keyframes, nested properties, LESS guards/detached/lookup/namespace, CSS shadow/node gaps).',
      'CSS sanity cases stay covered for the wave140/earlier CSS surface (colors, attribute selectors, colon media features, @supports) and record pre-existing CSS parser deviations as `covered:false` (calc operators, media `and`, media range/nested conditions, @container prelude, colon-in-parentheses recovery, invalid attribute hash recovery).',
    ],
  },
  colorCases,
  selectionCases,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 1));
console.log(
  `captured ${colorCases.length} color cases ` +
    `(${colorCases.filter((c) => c.covered).length} covered, ` +
    `${colorCases.filter((c) => !c.covered).length} documented deviations) and ` +
    `${selectionCases.length} selection cases ` +
    `(${selectionCases.filter((c) => c.covered).length} covered, ` +
    `${selectionCases.filter((c) => !c.covered).length} documented deviations)`
);
