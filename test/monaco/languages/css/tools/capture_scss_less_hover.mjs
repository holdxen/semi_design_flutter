#!/usr/bin/env node
// Captures the upstream hover oracle for SCSS / LESS (plus CSS sanity and
// documented residual cases, wave142).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. All three language services share one
// `CSSHover` (`services/cssHover.js`):
//
//   doHover(document, position, stylesheet, settings)
//     walks `getNodePath(stylesheet, offset)` top-down (shortest containing
//     node, then parents) and switches on the parser node:
//       * `Media`       -> remembers `{isMedia: true, text: /@media[^{]+/}`
//                          for nested selector hovers;
//       * `Selector`    -> `SelectorPrinting.selectorToMarkedString` (HTML
//                          skeleton + specificity), range = selector, break;
//       * `SimpleSelector` -> same via `simpleSelectorToMarkedString` unless
//                          its text starts with `@` (sass `@at-root`); break;
//       * `Declaration` -> `getFullPropertyName()` lookup in the CSS data
//                          provider (nested SCSS properties concatenate the
//                          parent declaration name, so the parent hover wins);
//                          range = declaration;
//       * `UnknownAtRule` -> `getText()` is the at-keyword only (upstream
//                          leaves the node unfinalised), looked up in the
//                          at-directive data; range = at-keyword;
//       * `NodeType.PseudoSelector` -> pseudo class/element data doc; range =
//                          pseudo node. DEAD CODE in 6.2.14: PseudoSelector
//                          nodes only exist below a SimpleSelector (and
//                          normally a Selector); CSSHover handles and breaks
//                          on those first, so selector printing always wins
//                          (wave151 proven by a full-position sweep of the
//                          pseudo probes and all 835 captured cases after
//                          wave158 added the invalid multi-condition @at-root
//                          and malformed query sweeps).
//     SCSS/LESS differ only through the parser AST built by `SCSSParser` /
//     `LESSParser`: nesting selectors (`&`), placeholders (`%ph`),
//     interpolation (`#{...}`, `@{...}`), `@at-root` rules, `@extend`
//     targets, detached rulesets, mixin/function/control statements, nested
//     properties and LESS guards.
//
// The port implements a contained wave142 slice in `css_hover.dart` /
// `css_selector_printing.dart` over `css_scss_less_parser.dart`; every case
// asserts exact upstream parity (contents + range). Wave147 closed the last
// four parser-shape deviations (multiple selector interpolations,
// `$a[#{$k}="x"]` attribute selectors, `&-#{$x}` suffix interpolation).
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_hover.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_hover.mjs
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
  'upstream_scss_less_hover_reference.json'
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

function hoverContentsToJson(contents) {
  if (typeof contents === 'string') return contents;
  if (Array.isArray(contents)) {
    return contents.map((entry) =>
      typeof entry === 'string'
        ? entry
        : { language: entry.language, value: entry.value }
    );
  }
  return { kind: contents.kind, value: contents.value };
}

/** 1-based position at the first char of `needle` inside the
 * `contextOccurrence`-th `context`, plus `delta`. */
function at(text, context, needle = '', contextOccurrence = 1, delta = 0) {
  let contextIndex = -1;
  for (let i = 0; i < contextOccurrence; i++) {
    contextIndex = text.indexOf(context, contextIndex + 1);
    if (contextIndex < 0) throw new Error(`context not found: ${context}`);
  }
  let offset;
  if (!needle) {
    offset = contextIndex + delta;
  } else {
    const needleIndex = context.indexOf(needle);
    if (needleIndex < 0) {
      throw new Error(`needle not found in context: ${needle} / ${context}`);
    }
    offset = contextIndex + needleIndex + delta;
  }
  const before = text.slice(0, offset);
  const line = before.split('\n').length;
  const column = offset - before.lastIndexOf('\n');
  return [line, column];
}

/** Probes at every offset `0..text.length` inclusive, named `p0`..`pN`. The
 * whole document is the context and its suffix from the offset is the needle
 * (unique for a single-line document ending in one newline); the last probe
 * is the position after the trailing newline. */
function everyOffsetProbes(text) {
  const probes = [];
  for (let offset = 0; offset < text.length; offset++) {
    probes.push([`p${offset}`, text, text.slice(offset), 1, 0]);
  }
  probes.push([`p${text.length}`, text, '', 1, text.length]);
  return probes;
}

// ---------------------------------------------------------------------------
// Fixtures. Each probe is [case-name-suffix, context, needle?, contextOcc?, delta?]:
// the 1-based position is the first char of `needle` inside the
// `contextOcc`-th occurrence of `context`, plus `delta` (needle defaults to
// the context start).
// ---------------------------------------------------------------------------
const FIXTURES = [];

function fixture(name, language, text, probes, opts = {}) {
  FIXTURES.push({ name, language, text, probes, ...opts });
}

// --- CSS sanity (shared hover path; mirrors the CSS hover reference) --------
fixture('css_property_selector_media', 'css', 'a {\n  color: red;\n}\n@media screen {\n  .foo { color: blue; }\n}\n', [
  ['property', '  color: red;', 'color'],
  ['value', '  color: red;', 'red'],
  ['selector', '  .foo { color: blue; }', '.foo'],
  ['media_selector', '@media screen', 'screen'],
]);
fixture('css_at_rules', 'css', '@counter-style foo {}\n@font-feature-values bar {}\n@foo {}\n@keyframes k {\n  from { opacity: 0; }\n}\n', [
  ['counter_style', '@counter-style foo {}', 'counter-style'],
  ['font_feature_values', '@font-feature-values bar {}', 'font-feature-values'],
  ['unknown_at_rule', '@foo {}', 'foo'],
  ['keyframes_selector', '  from { opacity: 0; }', 'from'],
]);
fixture('css_nested_selector', 'css', '.a {\n  & > .b { color: red; }\n  .c & { color: blue; }\n}\n', [
  ['amp_child', '  & > .b { color: red; }', '&'],
  ['parent_then_amp', '  .c & { color: blue; }', '.c'],
]);

// --- SCSS variables ---------------------------------------------------------
fixture('scss_variable', 'scss', '$primary: #336699;\na {\n  color: $primary;\n}\n', [
  ['declaration', '$primary: #336699', '$primary'],
  ['value', '$primary: #336699', '336699'],
  ['reference', '  color: $primary;', '$primary'],
  ['reference_last_char', '  color: $primary;', '$primary', 1, 7],
  ['reference_end_semicolon', '  color: $primary;', '$primary', 1, 8],
  ['property', '  color: $primary;', 'color'],
]);
fixture('scss_variable_default', 'scss', '$x: 1px !default;\na {\n  width: $x;\n}\n', [
  ['decl', '$x: 1px', '$x'],
  ['default', '!default', 'default'],
  ['ref', '  width: $x;', '$x'],
]);
fixture('scss_variable_in_expression', 'scss', '$gap: 4px;\na {\n  margin: $gap * 2 $gap;\n}\n', [
  ['first', 'margin: $gap * 2', '$gap'],
  ['second', ' * 2 $gap;', '$gap'],
  ['whole_decl', 'margin:', 'margin'],
]);
fixture('scss_custom_property_var', 'scss', ':root {\n  --main-color: #336699;\n}\na {\n  color: var(--main-color);\n}\n', [
  ['custom_decl', '  --main-color: #336699;', '--main-color'],
  ['custom_decl_value', '  --main-color: #336699;', '336699'],
  ['custom_decl_after', '  --main-color: #336699;', '--main-color', 1, 25],
  ['var_call', 'color: var(--main-color);', 'var'],
  ['var_arg', 'color: var(--main-color);', '--main-color'],
]);
fixture('scss_map', 'scss', '$colors: (\n  primary: red,\n  secondary: blue,\n);\na {\n  color: map-get($colors, primary);\n}\n', [
  ['map_decl', '$colors: (', '$colors'],
  ['map_key', '  primary: red,', 'primary'],
  ['map_value', '  primary: red,', 'red'],
  ['map_get', 'map-get($colors', 'map-get'],
  ['map_get_arg', 'map-get($colors', '$colors'],
  ['map_get_key_arg', ', primary);', 'primary'],
]);

// --- SCSS nested properties ------------------------------------------------
fixture('scss_nested_properties', 'scss', 'a {\n  font: {\n    family: serif;\n    size: 12px;\n  }\n}\n', [
  ['outer', '  font: {', 'font'],
  ['nested_family', '    family: serif;', 'family'],
  ['nested_size', '    size: 12px;', 'size'],
  ['nested_value', '    family: serif;', 'serif'],
]);
fixture('scss_nested_properties_deep', 'scss', 'a {\n  border: {\n    top: {\n      color: red;\n    }\n  }\n}\n', [
  ['outer', '  border: {', 'border'],
  ['nested_top', '    top: {', 'top'],
  ['nested_color', '      color: red;', 'color'],
]);
fixture('scss_nested_properties_in_media', 'scss', '@media screen {\n  a {\n    font: {\n      family: serif;\n    }\n  }\n}\n', [
  ['outer', '    font: {', 'font'],
  ['nested', '      family: serif;', 'family'],
]);

// --- SCSS mixins / functions / control --------------------------------------
fixture('scss_mixin', 'scss', '@mixin rounded($r: 4px) {\n  border-radius: $r;\n}\n.card {\n  @include rounded(8px);\n}\n', [
  ['mixin_name', '@mixin rounded', 'rounded'],
  ['mixin_param', '$r: 4px', '$r'],
  ['mixin_body_decl', '  border-radius: $r;', 'border-radius'],
  ['mixin_body_var', '  border-radius: $r;', '$r'],
  ['include_name', '@include rounded', 'rounded'],
  ['include_arg', 'rounded(8px)', '8px'],
  ['include_at', '@include rounded', '@include'],
]);
fixture('scss_mixin_content', 'scss', '@mixin wrap($gap: 2px) {\n  padding: $gap;\n  @content;\n}\n.a {\n  @include wrap(4px) {\n    color: red;\n  }\n}\n', [
  ['content', '@content;', '@content'],
  ['content_block_decl', '    color: red;', 'color'],
  ['include_block_selector', '.a {', '.a'],
]);
fixture('scss_function', 'scss', '@function double($n) {\n  @return $n * 2;\n}\na {\n  width: double(10px);\n}\n', [
  ['function_name', '@function double', 'double'],
  ['param', '($n)', '$n'],
  ['return', '@return $n', '@return'],
  ['return_var', '@return $n', '$n'],
  ['call', 'double(10px)', 'double'],
  ['decl', '  width: double(10px);', 'width'],
]);
fixture('scss_if_else', 'scss', '$dark: true;\n.a {\n  @if $dark {\n    color: white;\n  } @else {\n    color: black;\n  }\n}\n', [
  ['if', '  @if $dark {', '@if'],
  ['if_var', '  @if $dark {', '$dark'],
  ['then_decl', '    color: white;', 'color'],
  ['else', '} @else {', '@else'],
  ['else_decl', '    color: black;', 'color'],
]);
fixture('scss_for_each', 'scss', '@for $i from 1 through 3 {\n  .item-#{$i} {\n    width: $i * 2px;\n  }\n}\n@each $k, $v in (a: 1, b: 2) {\n  .#{$k} {\n    z-index: $v;\n  }\n}\n', [
  ['for', '@for $i', '@for'],
  ['for_var', '@for $i', '$i'],
  ['for_sel_interp', '.item-#{$i}', '#{$i}'],
  ['for_decl', '    width: $i * 2px;', 'width'],
  ['each', '@each $k', '@each'],
  ['each_sel_interp', '  .#{$k} {', '#{$k}'],
  ['each_value', '    z-index: $v;', 'z-index'],
]);
fixture('scss_while', 'scss', '$i: 1;\n@while $i < 4 {\n  .w-#{$i} {\n    width: $i * 2px;\n  }\n  $i: $i + 1;\n}\n', [
  ['while', '@while $i', '@while'],
  ['while_sel', '.w-#{$i}', '.w-'],
  ['while_decl', '    width: $i * 2px;', 'width'],
  ['var_assign', '  $i: $i + 1;', '+'],
]);
fixture('scss_use_forward', 'scss', '@use "sass:math";\n@use "colors" as c;\n@forward "theme";\n.a {\n  color: c.$primary;\n}\n', [
  ['use', '@use "sass:math"', '@use'],
  ['use_path', '"sass:math"', 'math'],
  ['forward', '@forward "theme"', '@forward'],
  ['module_member', 'color: c.$primary;', '$primary'],
  ['declaration', 'color: c.$primary;', 'color'],
]);
fixture('scss_debug_warn_error', 'scss', '@debug "x";\n@warn "y";\n@error "z";\na {\n  color: red;\n}\n', [
  ['debug', '@debug "x"', '@debug'],
  ['warn', '@warn "y"', '@warn'],
  ['error', '@error "z"', '@error'],
  ['decl', '  color: red;', 'color'],
]);
fixture('scss_line_comment', 'scss', '// $primary: red;\n/* color: blue */\na {\n  // color: green;\n  color: red;\n}\n', [
  ['line_comment', '// $primary: red;', '$primary'],
  ['block_comment', '/* color: blue */', 'color'],
  ['inner_line_comment', '  // color: green;', 'color'],
  ['decl', '  color: red;', 'color'],
]);

// --- SCSS selectors ---------------------------------------------------------
fixture('scss_nested_selectors', 'scss', '.a {\n  .b { color: red; }\n  > .c { color: blue; }\n  + .d { color: green; }\n  ~ .e { color: yellow; }\n}\n', [
  ['nested_descendant', '  .b { color: red; }', '.b'],
  ['nested_child', '  > .c { color: blue; }', '.c'],
  ['nested_sibling', '  + .d { color: green; }', '.d'],
  ['nested_general', '  ~ .e { color: yellow; }', '.e'],
]);
fixture('scss_ampersand_forms', 'scss', '.block {\n  &:hover { color: red; }\n  &.is-active { color: blue; }\n  & > .child { color: green; }\n  & + .next { color: gray; }\n  .parent & { color: black; }\n  &__elem { color: white; }\n  &--modifier { color: pink; }\n}\n', [
  ['pseudo', '  &:hover', '&'],
  ['class', '  &.is-active', '&'],
  ['child', '  & > .child', '&'],
  ['sibling', '  & + .next', '&'],
  ['parent_then_amp', '  .parent &', '.parent'],
  ['suffix_elem', '  &__elem', '&'],
  ['suffix_modifier', '  &--modifier', '&'],
]);
fixture('scss_deep_nested', 'scss', 'a {\n  b {\n    & c {\n      color: red;\n    }\n  }\n}\n', [
  ['outer', 'a {\n  b {', 'a'],
  ['middle', '  b {', 'b'],
  ['inner', '    & c {', '&'],
]);
fixture('scss_parent_list', 'scss', 'a, b {\n  & c { color: red; }\n}\n', [
  ['parent', 'a, b {', 'a'],
  ['inner', '  & c { color: red; }', '&'],
]);
fixture('scss_placeholder', 'scss', '%ph {\n  color: red;\n}\n.a {\n  @extend %ph;\n}\n', [
  ['placeholder', '%ph {', '%ph'],
  ['placeholder_decl', '  color: red;', 'color'],
  ['extend_target', '@extend %ph', '%ph'],
  ['extend_at', '@extend %ph', '@extend'],
]);
fixture('scss_selector_interpolation', 'scss', '$name: foo;\n.#{$name} {\n  color: red;\n}\n.#{$name}-suffix {\n  color: blue;\n}\n#{$name} {\n  color: green;\n}\n', [
  ['class_interp', '.#{$name} {', '#{$name}'],
  ['class_interp_dot', '.#{$name} {', '.'],
  ['class_interp_suffix', '.#{$name}-suffix', '#{$name}'],
  ['tag_interp', '#{$name} {\n  color: green;', '{$name}'],
  ['decl', '  color: red;', 'color'],
]);
fixture('scss_selector_interpolation_list', 'scss', '$a: x;\n$b: y;\n.#{$a}-#{$b} {\n  color: red;\n}\n', [
  ['two_interps', '.#{$a}-#{$b}', '$a'],
  ['two_interps_second', '.#{$a}-#{$b}', '$b'],
]);
fixture('scss_attr_interpolation', 'scss', '$k: href;\n$a[#{$k}="x"] {\n  color: red;\n}\n', [
  ['attr', '#{$k}="x"]', '{$k}'],
  ['attr_name', '$a[#{$k}', '$a'],
]);
fixture('scss_at_root_selector', 'scss', '.foo {\n  @at-root .bar { color: red; }\n}\n', [
  ['at_root', '@at-root .bar', '@at-root'],
  ['bar', '@at-root .bar', '.bar'],
  ['decl', '@at-root .bar { color: red; }', 'color'],
]);
fixture('scss_at_root_query', 'scss', '.foo {\n  @at-root (without: media) {\n    .bar { color: red; }\n  }\n}\n', [
  ['at_root', '@at-root (without', '@at-root'],
  ['query', 'without: media', 'media'],
  ['bar', '    .bar {', '.bar'],
  ['decl', '    .bar { color: red; }', 'color'],
]);
fixture('scss_at_root_nested_rules', 'scss', '.foo {\n  .bar {\n    @at-root .baz { color: red; }\n  }\n}\n', [
  ['baz', '@at-root .baz', '.baz'],
]);
fixture('scss_media_interpolation', 'scss', '$bp: 600px;\n@media (min-width: #{$bp}) {\n  .a { color: red; }\n}\n', [
  ['media_at', '@media', '@media'],
  ['media_interp', 'min-width: #{$bp}', '$bp'],
  ['media_selector', '  .a { color: red; }', '.a'],
  ['media_decl', '  .a { color: red; }', 'color'],
]);
fixture('scss_media_nested_interp', 'scss', '$q: screen;\n.a {\n  @media #{$q} {\n    .b { color: red; }\n  }\n}\n', [
  ['media', '@media #{$q}', '@media'],
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('scss_supports', 'scss', '@supports (display: grid) {\n  .a {\n    display: grid;\n  }\n}\n', [
  ['supports', '@supports', '@supports'],
  ['condition_prop', 'display: grid)', 'display'],
  ['selector', '  .a {', '.a'],
  ['decl', '    display: grid;', 'display'],
]);
fixture('scss_font_face', 'scss', '@font-face {\n  font-family: "X";\n  src: url(x.woff2);\n  font-display: swap;\n}\n', [
  ['font_face', '@font-face', '@font-face'],
  ['family', '  font-family: "X";', 'font-family'],
  ['src', '  src: url(x.woff2);', 'src'],
  ['display', '  font-display: swap;', 'font-display'],
]);
fixture('scss_keyframes', 'scss', '@keyframes fade {\n  from { opacity: 0; }\n  50% { opacity: .5; }\n  to { opacity: 1; }\n}\n', [
  ['keyframes', '@keyframes fade', '@keyframes'],
  ['from', '  from { opacity: 0; }', 'from'],
  ['half', '  50% { opacity: .5; }', '50%'],
  ['decl', '  from { opacity: 0; }', 'opacity'],
]);
fixture('scss_page_container', 'scss', '@page :first {\n  margin: 1cm;\n}\n@container (min-width: 10px) {\n  .a { color: red; }\n}\n', [
  ['page', '@page :first', '@page'],
  ['page_margin', '  margin: 1cm;', 'margin'],
  ['container', '@container (min-width: 10px)', '@container'],
  ['container_selector', '  .a { color: red; }', '.a'],
]);
fixture('scss_import', 'scss', '@import "theme";\n.a { color: red; }\n', [
  ['import', '@import "theme"', '@import'],
  ['import_path', '@import "theme"', 'theme'],
  ['decl', '.a { color: red; }', 'color'],
]);
fixture('scss_interp_property', 'scss', '$p: color;\na {\n  #{$p}: red;\n}\n', [
  ['interp', '#{$p}: red', '$p'],
  ['prop', '#{$p}: red', '{'],
  ['value', ': red;', 'red'],
]);
fixture('scss_builtin_function_value', 'scss', 'a {\n  width: calc(100% - 10px);\n  color: rgba(0, 0, 0, .5);\n  background: linear-gradient(to right, red, blue);\n}\n', [
  ['calc', 'calc(100%', 'calc'],
  ['calc_number', '10px);', '10px'],
  ['rgba', 'rgba(0, 0, 0, .5)', 'rgba'],
  ['rgba_arg', 'rgba(0, 0, 0, .5)', '.5'],
  ['gradient', 'linear-gradient(to right', 'linear-gradient'],
  ['gradient_color', 'red, blue', 'red'],
]);
fixture('scss_extends_class', 'scss', '.base {\n  color: red;\n}\n.a {\n  @extend .base;\n}\n', [
  ['extend_target', '@extend .base', '.base'],
  ['extend_at', '@extend .base', '@extend'],
  ['base', '.base {', '.base'],
]);
fixture('scss_nested_rule_decl_value_selectors', 'scss', '.a {\n  color: red;\n  &:hover {\n    background: rgb(1, 2, 3);\n  }\n}\n', [
  ['decl', '  color: red;', 'color'],
  ['hover', '  &:hover', '&'],
  ['nested_decl', '    background: rgb(1, 2, 3);', 'background'],
  ['nested_value', '    background: rgb(1, 2, 3);', 'rgb'],
]);

// --- LESS variables / mixins / selectors -------------------------------------
fixture('less_variable', 'less', '@primary: #336699;\na {\n  color: @primary;\n}\n', [
  ['declaration', '@primary: #336699', '@primary'],
  ['value', '@primary: #336699', '336699'],
  ['reference', '  color: @primary;', '@primary'],
  ['reference_last_char', '  color: @primary;', '@primary', 1, 7],
  ['reference_end_semicolon', '  color: @primary;', '@primary', 1, 8],
  ['property', '  color: @primary;', 'color'],
]);
fixture('less_variable_in_expression', 'less', '@gap: 4px;\na {\n  margin: @gap * 2 @gap;\n}\n', [
  ['first', 'margin: @gap * 2', '@gap'],
  ['second', ' * 2 @gap;', '@gap'],
]);
fixture('less_custom_property_var', 'less', ':root {\n  --main-color: #336699;\n}\na {\n  color: var(--main-color);\n}\n', [
  ['custom_decl', '  --main-color: #336699;', '--main-color'],
  ['var_call', 'color: var(--main-color);', 'var'],
]);
fixture('less_mixin_declaration', 'less', '.rounded(@r: 4px) {\n  border-radius: @r;\n}\n.card {\n  .rounded(8px);\n}\n', [
  ['mixin_name', '.rounded(@r', 'rounded'],
  ['mixin_param', '@r: 4px', '@r'],
  ['mixin_body_decl', '  border-radius: @r;', 'border-radius'],
  ['mixin_body_var', '  border-radius: @r;', '@r'],
  ['call_name', '  .rounded(8px);', 'rounded'],
  ['call_arg', '  .rounded(8px);', '8px'],
]);
fixture('less_mixin_call_in_rule', 'less', '.m(@a: 1px) {\n  margin: @a;\n}\n.a {\n  .m(2px);\n  color: red;\n}\n', [
  ['call', '  .m(2px);', '.m'],
  ['call_arg', '  .m(2px);', '2px'],
  ['decl', '  color: red;', 'color'],
]);
fixture('less_mixin_guard', 'less', '.m(@a) when (@a > 10px) {\n  width: @a;\n}\n.a {\n  .m(20px);\n}\n', [
  ['guard_when', 'when (', 'when'],
  ['guard_var', '(@a > 10px)', '@a'],
  ['guard_value', '(@a > 10px)', '10px'],
  ['body_decl', '  width: @a;', 'width'],
  ['selector', '.a {', '.a'],
]);
fixture('less_namespace', 'less', '#ns {\n  .mixin() {\n    color: red;\n  }\n}\n.a {\n  #ns > .mixin();\n}\n', [
  ['namespace', '#ns {', '#ns'],
  ['mixin', '  .mixin() {', '.mixin'],
  ['mixin_decl', '    color: red;', 'color'],
  ['call', '  #ns > .mixin();', '.mixin'],
  ['rule', '.a {', '.a'],
]);
fixture('less_nested_selectors', 'less', '.a {\n  .b { color: red; }\n  &:hover { color: blue; }\n  &.active { color: green; }\n  & > .c { color: gray; }\n  .parent & { color: black; }\n  &-suffix { color: white; }\n}\n', [
  ['nested', '  .b { color: red; }', '.b'],
  ['hover', '  &:hover', '&'],
  ['active', '  &.active', '&'],
  ['child', '  & > .c', '&'],
  ['parent_then_amp', '  .parent &', '.parent'],
  ['suffix', '  &-suffix', '&'],
]);
fixture('less_selector_interpolation', 'less', '@name: foo;\n.@{name} {\n  color: red;\n}\n.@{name}-suffix {\n  color: blue;\n}\n', [
  ['class_interp', '.@{name} {', '@{name}'],
  ['class_interp_dot', '.@{name} {', '.'],
  ['class_interp_suffix', '.@{name}-suffix', '@{name}'],
]);
fixture('less_property_interpolation', 'less', '@p: color;\na {\n  @{p}: red;\n}\n', [
  ['interp', '@{p}: red', '@{p}'],
  ['value', ': red;', 'red'],
]);
fixture('less_nested_properties', 'less', 'a {\n  font: {\n    family: serif;\n  }\n}\n', [
  ['outer', '  font: {', 'font'],
  ['nested', '    family: serif;', 'family'],
  ['nested_value', '    family: serif;', 'serif'],
]);
fixture('less_media_variable', 'less', '@phone: ~"(max-width: 600px)";\n@media @phone {\n  .a { color: red; }\n}\n', [
  ['phone_decl', '@phone:', '@phone'],
  ['media', '@media @phone', '@media'],
  ['phone_var', '@media @phone', '@phone'],
  ['selector', '  .a { color: red; }', '.a'],
  ['decl', '  .a { color: red; }', 'color'],
]);
fixture('less_supports', 'less', '@supports (display: grid) {\n  .a {\n    display: grid;\n  }\n}\n', [
  ['supports', '@supports', '@supports'],
  ['condition_prop', 'display: grid)', 'display'],
  ['selector', '  .a {', '.a'],
  ['decl', '    display: grid;', 'display'],
]);
fixture('less_font_face_keyframes', 'less', '@font-face {\n  font-family: "X";\n  src: url(x.woff2);\n}\n@keyframes fade {\n  from { opacity: 0; }\n  to { opacity: 1; }\n}\n', [
  ['font_face', '@font-face', '@font-face'],
  ['family', '  font-family: "X";', 'font-family'],
  ['src', '  src: url(x.woff2);', 'src'],
  ['keyframes', '@keyframes fade', '@keyframes'],
  ['from', '  from { opacity: 0; }', 'from'],
  ['decl', '  from { opacity: 0; }', 'opacity'],
]);
fixture('less_detached_ruleset', 'less', '@detached: {\n  color: red;\n};\n.a {\n  @detached();\n}\n', [
  ['decl_name', '@detached:', '@detached'],
  ['body_decl', '  color: red;', 'color'],
  ['body_value', '  color: red;', 'red'],
  ['call', '  @detached();', '@detached'],
  ['rule', '.a {', '.a'],
]);
fixture('less_import_plugin', 'less', '@import "theme";\n@plugin "my-plugin";\n.a { color: red; }\n', [
  ['import', '@import "theme"', '@import'],
  ['import_path', '@import "theme"', 'theme'],
  ['plugin', '@plugin "my-plugin"', '@plugin'],
  ['decl', '.a { color: red; }', 'color'],
]);
fixture('less_extend', 'less', '.base { color: red; }\n.a:extend(.base) { color: blue; }\n', [
  ['extend_rule', '.a:extend', '.a'],
  ['extend_target', 'extend(.base)', '.base'],
]);
fixture('less_lookup', 'less', '@map: {\n  primary: red;\n};\na {\n  color: @map[primary];\n}\n', [
  ['map_decl', '@map:', '@map'],
  ['map_key', '  primary: red;', 'primary'],
  ['lookup_prop', 'color: @map', 'color'],
  ['lookup_key', '@map[primary]', 'primary'],
]);
fixture('less_guards_in_selector', 'less', '.a when (@mode = dark) {\n  color: white;\n}\n', [
  ['selector', '.a when', '.a'],
  ['guard', 'when (', 'when'],
  ['guard_var', '(@mode =', '@mode'],
  ['decl', '  color: white;', 'color'],
]);
fixture('less_comment', 'less', '// @primary: red;\n/* color: blue */\na {\n  // color: green;\n  color: red;\n}\n', [
  ['line_comment', '// @primary: red;', '@primary'],
  ['block_comment', '/* color: blue */', 'color'],
  ['inner_line_comment', '  // color: green;', 'color'],
  ['decl', '  color: red;', 'color'],
]);


// --- wave142 follow-up fixtures (at-root blocks, nested at-rule parents, ...)
fixture('scss_at_root_block', 'scss', '.foo {\n  @at-root {\n    .bar { color: red; }\n  }\n}\n', [
  ['at_root', '  @at-root {', '@at-root'],
  ['bar', '    .bar { color: red; }', '.bar'],
  ['decl', '    .bar { color: red; }', 'color'],
]);
fixture('scss_nested_media_parent', 'scss', '.a {\n  @media screen {\n    .b { color: red; }\n  }\n}\n', [
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('css_nested_media_parent', 'css', '.a {\n  @media screen {\n    .b { color: red; }\n  }\n}\n', [
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('css_nested_supports_parent', 'css', '.a {\n  @supports (display: grid) {\n    .b { color: red; }\n  }\n}\n', [
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('scss_nested_supports_parent', 'scss', '.a {\n  @supports (display: grid) {\n    .b { color: red; }\n  }\n}\n', [
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('less_nested_media_parent', 'less', '.foo {\n  @media screen {\n    .b { color: red; }\n  }\n}\n', [
  ['selector', '    .b { color: red; }', '.b'],
  ['decl', '    .b { color: red; }', 'color'],
]);
fixture('css_supports_condition_declaration', 'css', '@supports (display: grid) {}\n', [
  ['display', '@supports (display: grid)', 'display'],
  ['value', '@supports (display: grid)', 'grid'],
]);
fixture('scss_supports_condition_not_and', 'scss', '@supports not (display: grid) and (color: red) {}\n', [
  ['display', 'not (display: grid)', 'display'],
  ['value', 'not (display: grid)', 'grid'],
  ['color', '(color: red)', 'color'],
  ['color_value', '(color: red)', 'red'],
]);
fixture('scss_attribute_basic', 'scss', 'a[href="x"] { color: red; }\n', [
  ['selector', 'a[href="x"]', 'href'],
]);
fixture('scss_attribute_contains', 'scss', 'a[href*="x"] { color: red; }\n', [
  ['selector', 'a[href*="x"]', 'href'],
]);
fixture('scss_attribute_no_value', 'scss', 'a[disabled] { color: red; }\n', [
  ['selector', 'a[disabled]', 'disabled'],
]);
fixture('scss_attribute_multiple', 'scss', 'a[href="x"][target="_blank"] { color: red; }\n', [
  ['selector', 'a[href="x"][target="_blank"]', 'href'],
]);
fixture('less_attribute_basic', 'less', 'a[href="x"] { color: red; }\n', [
  ['selector', 'a[href="x"]', 'href'],
]);
fixture('scss_extend_targets', 'scss', '.a { @extend .b.c:hover; }\n.a { @extend .b !optional; }\n.a { @extend div; }\n', [
  ['compound', '@extend .b.c:hover', '.b'],
  ['compound_pseudo', '@extend .b.c:hover', ':hover'],
  ['optional_target', '@extend .b !optional', '.b'],
  ['optional_keyword', '!optional', 'optional'],
  ['tag', '@extend div', 'div'],
]);
fixture('scss_keyframes_percentage', 'scss', '@keyframes f { 50% { opacity: 0; } }\n', [
  ['selector', '50% { opacity', '50%'],
  ['decl', '50% { opacity', 'opacity'],
]);
fixture('less_keyframes_percentage', 'less', '@keyframes f { 50% { opacity: 0; } }\n', [
  ['selector', '50% { opacity', '50%'],
]);
fixture('scss_selector_interp_trailing', 'scss', '$x: a;\n.foo-#{$x}-bar { color: red; }\n', [
  ['selector', '.foo-', '.foo-'],
  ['suffix', '-bar', '-bar'],
]);
fixture('less_selector_interp_trailing', 'less', '@x: a;\n.foo-@{x}-bar { color: red; }\n', [
  ['selector', '.foo-', '.foo-'],
  ['suffix', '-bar', '-bar'],
]);
fixture('scss_ampersand_suffix_interpolation', 'scss', '.block {\n  &-#{$x} { color: red; }\n}\n', [
  ['suffix_interp', '  &-#{$x}', '&-#{$x}'],
]);

// Wave153: @at-root selector variants (interpolation, query + trailing
// pseudo/combinator/descendant selectors, comma-separated selectors with
// per-selector hover ranges and gaps) and selector-level LESS guards with
// comma / and / not conditions.
fixture('wave153_at_root_selector_variants', 'scss',
  '@at-root .a-#{$x} { color: red; }\n' +
  '@at-root (with: rule) .b:hover > .c, .d .e { color: blue; }\n' +
  '@at-root .f, .g { color: green; }\n',
  [
    ['interp_at_root', '@at-root .a-#{$x}', '@at-root'],
    ['interp_class', '@at-root .a-#{$x}', '.a-#{$x}'],
    ['interp_var', '#{$x}', '$x'],
    ['query_rule', '@at-root (with: rule)', '@at-root'],
    ['query_pseudo', '@at-root (with: rule) .b:hover', '.b:hover'],
    ['child_c', '> .c', '.c'],
    ['desc_e', '.d .e', '.e'],
    ['comma_at_root', '@at-root .f, .g', '@at-root'],
    ['comma_gap', ', .g', '', 1, 1],
    ['comma_second', ', .g', '.g'],
    ['decl', 'color: blue;', 'color'],
  ]);
fixture('wave153_less_guard_selector_conditions', 'less',
  '.a when (@x), (@y) and not (@z) { color: red; }\n' +
  '.outer { .b when (@x) and (@y) { color: blue; } }\n' +
  '.l when not (@mode = dark) { color: white; }\n',
  [
    ['selector_a', '.a when', '.a'],
    ['guard_x', 'when (@x)', '@x'],
    ['guard_y', '(@y) and', '@y'],
    ['guard_not', 'not (@z)', '@z'],
    ['nested_selector', '.b when', '.b'],
    ['nested_guard', '(@x) and', '@x'],
    ['negated_guard', 'not (@mode = dark)', '@mode'],
    ['decl', 'color: red;', 'color'],
  ]);

// Wave158: invalid multi-condition `@at-root` headers (upstream error
// recovery: the placeholder swallows trailing text on the comma form, and
// the body resync ends the RuleSet selector early on the `and` form) plus
// the malformed query shapes recovered by the same
// `_parseSelectorPlaceholder` grammar. Every offset of every document is
// captured (`p0`..`pN`, inclusive), including the null positions after the
// recovered selector and the EOF position after the trailing newline.
const wave158AtRootDocs = {
  invalid_multi_comma:
    '@at-root (without: media, supports) { .a { color: red; } }\n',
  invalid_multi_and:
    '@at-root (with: rule) and (without: media) { .a { color: red; } }\n',
  query_missing_keyword:
    '@at-root (media: all) { .a { color: red; } }\n',
  query_missing_colon:
    '@at-root (without media) { .a { color: red; } }\n',
  query_missing_ident:
    '@at-root (without:) { .a { color: red; } }\n',
  query_unbalanced_paren:
    '@at-root (without: media { .a { color: red; } }\n',
  query_extra_close:
    '@at-root (with: rule)) { .a { color: red; } }\n',
  query_missing_paren:
    '@at-root without: media { .a { color: red; } }\n',
  query_colon_only:
    '@at-root (: media) { .a { color: red; } }\n',
  query_empty_parens:
    '@at-root () { .a { color: red; } }\n',
  query_trailing_comma:
    '@at-root (with: rule) .b, { color: red; }\n',
};
for (const [name, text] of Object.entries(wave158AtRootDocs)) {
  fixture(`wave158_at_root_${name}`, 'scss', text, everyOffsetProbes(text));
}

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------
const cases = [];
for (const fixture of FIXTURES) {
  const service = createService(fixture.language);
  const uri = `file:///test.${fixture.language}`;
  const document = TextDocument.create(uri, fixture.language, 1, fixture.text);
  const stylesheet = service.parseStylesheet(document);
  for (const [suffix, ...probe] of fixture.probes) {
    const [line, column] = at(fixture.text, ...probe);
    let hover = null;
    let error;
    try {
      hover = service.doHover(document, { line: line - 1, character: column - 1 }, stylesheet);
    } catch (e) {
      error = String(e && e.message ? e.message : e);
    }
    const residualProbes = fixture.residualProbes || new Set();
    const covered = fixture.covered !== false && !residualProbes.has(suffix);
    const entry = {
      name: `${fixture.name}__${suffix}`,
      language: fixture.language,
      text: fixture.text,
      position: [line, column],
      hover: hover
        ? { contents: hoverContentsToJson(hover.contents), range: range1(hover.range) }
        : null,
      covered,
    };
    if (error) entry.error = error;
    if (!covered) entry.note = fixture.note || 'documented deviation';
    cases.push(entry);
  }
}

const known = new Set();
for (const c of cases) {
  if (known.has(c.name)) throw new Error(`duplicate case name: ${c.name}`);
  known.add(c.name);
}

const reference = {
  meta: {
    cssLanguageServiceVersion: cssServicePkg.version,
    monacoVersion: checkoutPkg.version,
    api: 'getCSSLanguageService / getSCSSLanguageService / getLESSLanguageService / doHover',
    captureScript: 'tools/capture_scss_less_hover.mjs',
    notes: [
      'Captured from the shared CSSHover: SCSS/LESS differ only by parser AST (nesting selectors, placeholders, interpolation, @at-root, @extend, detached rulesets, mixins/functions/control statements, nested properties, LESS guards).',
      'wave142 covered cases: declaration/property hover (incl. SCSS nested properties whose upstream full name concatenates the parent declaration), selector printing (nesting & suffixes, placeholders, interpolation, attribute selectors, LESS :extend), SCSS @at-root selector printing (queries, trailing selectors, bare blocks, nested parent chains), @extend target hovers, @supports condition declaration hovers, at-rule data hovers, and the shared media/nested-parent selector expansion.',
      'wave147 closed the last four parser-shape deviations (multiple selector interpolations `.#{$a}-#{$b}`, `$a[#{$k}="x"]` attribute selectors, `&-#{$x}` suffix interpolation): every captured case now matches upstream, so there are no covered:false hover cases.',
      'wave151 verified the upstream `NodeType.PseudoSelector` data branch is dead code in 6.2.14: `_tryParsePseudoIdentifier` is only called from `_parsePseudo`, reached through `_parseSimpleSelectorBody` -> `_parseSimpleSelector`; SCSS `@extend` attaches that SimpleSelector directly to ExtendsReference and every other path wraps it in a Selector. `getNodePath` is top-down and CSSHover handles/breaks on Selector/SimpleSelector before the pseudo branch, so pseudo-class/element positions hover as selector printing (MarkedString[] html + specificity, selector range), never as pseudo data markdown with the pseudo node range. All 835 captured cases and a full position sweep of CSS/SCSS/LESS pseudo probes (`a:hover`, `a::before`, `&:hover`, `@extend .b.c:hover`) put a Selector/SimpleSelector before every PseudoSelector in the node path. The port therefore takes the same selector branch; no reachable hover behavior differs and the branch is intentionally not ported.',
      'wave153 adds 19 probes: `@at-root` interpolation / query+trailing pseudo, combinator and descendant selectors / comma-separated selectors with per-selector hover ranges and null gaps, and selector-level LESS guards with comma / `and` / `not` conditions (selector printing wins at every guard position).',
      'wave158 adds 532 probes (every offset of 11 single-line SCSS documents, `p0`..`pN` inclusive): the two invalid multi-condition `@at-root` headers from wave154 (`(with: rule) and (without: media)` and `(without: media, supports)`) and nine malformed query shapes recovered by the same placeholder grammar (missing/unknown keyword, missing colon, missing identifier, unbalanced paren, extra `)`, missing paren, colon-only, empty parens, trailing comma). Upstream hover is the recovered `Selector` range only: `<@at-root>` / (0,0,0) for a swallowed comma query at 0..56, `<@at-root> … <and>` / (0,0,1) at 0..25, and `null` after the selector even though the accepted rule set continues through the swallowed body. All 532 cases are covered parity after wave158.',
      'CSS sanity cases mirror the shared hover path (plus nested media/supports parent expansion and @supports condition declarations); the full 34-case CSS hover oracle remains in upstream_css_reference.json.',
    ],
  },
  cases,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 1));
console.log(`captured ${cases.length} hover cases into ${path.relative(process.cwd(), outFile)}`);
// Summary to stdout for review.
for (const c of cases) {
  const h = c.hover;
  let summary;
  if (c.error) summary = `ERROR ${c.error}`;
  else if (!h) summary = 'null';
  else if (Array.isArray(h.contents)) summary = `marked[${h.contents.map((e) => typeof e === 'string' ? 'str' : e.language).join(',')}]`;
  else if (typeof h.contents === 'string') summary = `str(${h.contents.slice(0, 40)})`;
  else summary = `md(${h.contents.value.slice(0, 40).replace(/\n/g, '\\n')})`;
  console.log(`${c.name}  @${c.position.join(':')}  range=${h ? h.range.join('-') : '-'}  ${summary}`);
}
