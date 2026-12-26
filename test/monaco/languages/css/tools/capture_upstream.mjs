#!/usr/bin/env node
// Captures canonical upstream CSS language-feature behavior for the Dart CSS
// language core tests.
//
// Upstream: Monaco 0.57.0 (`src/languages/features/css`) drives
// `vscode-css-languageservice@6.2.14` from the Monaco checkout's
// `node_modules`. This script calls that implementation directly (the same
// package the CSS worker uses) and writes the observed results to
// `../reference/upstream_css_reference.json`.
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_upstream.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_upstream.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. All coordinates in the reference
// are 1-based (Monaco/Flutter convention); upstream LSP coordinates are
// 0-based and are shifted by +1 when captured. Diagnostic codes are upstream
// string codes (`css-rcurlyexpected`, `emptyRules`, ...).
//
// The capture intentionally records only cases the Dart core claims:
//   * validation parity cases (upstream diagnostics, including lint defaults
//     from `cssDefaults.options`); lexical extensions and recovery cascades
//     are covered by Dart tests with documented expectations instead;
//   * formatting with Monaco's `cssDefaults.options.format` + editor
//     tabSize/insertSpaces;
//   * hierarchical (`findDocumentSymbols2`) and flat (`findDocumentSymbols`)
//     symbols;
//   * folding ranges (with and without `rangeLimit`);
//   * selection ranges for the supported AST constructs;
//   * document colors + color presentations;
//   * completion lists (structure + documentation samples) and hover results
//     (markdown/marked-string contents + range).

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
  'upstream_css_reference.json'
);

// Monaco `cssDefaults.options.lint` (src/languages/features/css/register.ts,
// Monaco 0.57). `unknownAtRules` is not listed there and therefore keeps the
// lintRules default (`warning`).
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

const FORMAT_DEFAULTS = {
  tabSize: 2,
  insertSpaces: true,
  newlineBetweenSelectors: true,
  newlineBetweenRules: true,
  spaceAroundSelectorSeparator: false,
  braceStyle: 'collapse',
  maxPreserveNewLines: undefined,
  preserveNewLines: true,
};

// Mirrors Monaco's CSS worker (`src/languages/features/css/cssWorker.ts`):
// the worker picks `getSCSSLanguageService` / `getLESSLanguageService` /
// `getCSSLanguageService` by languageId and configures the same language
// settings on the resulting facade. SCSS/LESS therefore share the CSS data
// and lint/format settings but use their own parser/completion.
function createLanguageService(languageId = 'css') {
  const options = { useDefaultDataProvider: true };
  const service =
    languageId === 'scss'
      ? ls.getSCSSLanguageService(options)
      : languageId === 'less'
        ? ls.getLESSLanguageService(options)
        : ls.getCSSLanguageService(options);
  service.configure({
    validate: true,
    lint: LINT_OPTIONS,
    data: { useDefaultDataProvider: true },
    format: {
      newlineBetweenSelectors: true,
      newlineBetweenRules: true,
      spaceAroundSelectorSeparator: false,
      braceStyle: 'collapse',
      maxPreserveNewLines: undefined,
      preserveNewLines: true,
    },
  });
  return service;
}

function createService() {
  return createLanguageService('css');
}

function createDocument(text, languageId = 'css') {
  return TextDocument.create(
    `file:///test.${languageId}`,
    languageId,
    1,
    text
  );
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

const J = (...lines) => lines.join('\n');

// ---------------------------------------------------------------------------
// Fixtures.
// ---------------------------------------------------------------------------
const VALIDATION_CASES = [
  ['empty', ''],
  ['valid_basic', 'a { color: red; }'],
  ['valid_complex', `/* header */
@import url("base.css");
:root {
  --main-color: #ff0000;
}
body, html {
  color: #333;
  background: rgb(255, 0, 0);
}
@media screen and (min-width: 768px) {
  .card > h2 {
    font-size: 1.5rem;
  }
  @supports (display: grid) {
    .grid {
      display: grid;
    }
  }
}
@keyframes fade {
  from { opacity: 0; }
  to { opacity: 1; }
}
@font-face {
  font-family: "Demo";
  src: url(demo.woff2);
}`],
  ['valid_misc', `.a[href="x"]:hover > .b, #c::before {
  color: red !important;
  border: 1px solid #abc;
  background: linear-gradient(90deg, red, blue);
}
@page {
  margin: 1cm;
}
@layer utilities {
  .x { color: red; }
}
@container (min-width: 10px) {
  .y { color: blue; }
}
a {
  & b { color: green; }
}`],
  ['empty_rule', 'a { }'],
  ['empty_rule_multiline', 'a {\n}'],
  ['empty_rule_multiple_selectors', 'a, b { }'],
  ['unknown_property', 'a { colr: red; }'],
  ['unknown_property_uppercase', 'a { Foo: 1; }'],
  ['duplicate_property', 'a { color: red; color: blue; }'],
  ['duplicate_property_three', 'a { color: red; color: blue; background: red; color: green; }'],
  ['unknown_at_rule_block', '@foo { a { color: red; } }'],
  ['unknown_at_rule_statement', '@foo(bar);'],
  ['unclosed_brace', 'a { color: red;'],
  ['missing_colon', 'a { color red; }'],
  ['stray_close', 'a { color: red; } }'],
  ['unclosed_paren', 'a { color: rgb(1, 2; }'],
  ['unclosed_bracket', 'a[href="x" { color: red; }'],
  ['media_missing_query', '@media { a { color: red; } }'],
  ['missing_value', 'a { color: ; }'],
  ['missing_value_before_brace', 'a { color: }'],
  ['top_level_declaration', 'color: red;'],
  ['unclosed_media', '@media screen and (max-width: 600px) {\n  a { color: red; }\n'],
  ['crlf_unknown_property', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n'],
  ['media_statement_no_block', '@media screen;'],
  ['media_empty_statement', '@media;'],
  ['media_empty_eof', '@media'],
  ['font_face_no_block', '@font-face;'],
  ['keyframes_missing_name', '@keyframes {}'],
  ['empty_rule_with_comment', 'a { /* c */ }'],
  ['background_not_duplicate', 'a { background: red; background: blue; }'],
  ['duplicate_with_dash_value', 'a { color: -webkit-foo; color: red; }'],
  ['empty_media_block', '@media screen { }'],
  ['keyframes_percentage_selectors', '@keyframes x { 0%, 100% { left: 0; } 50% { left: 10px; } }'],
];

const SYMBOL_CASES = [
  ['mixed', `/* header */
@import url("base.css");
:root {
  --main-color: #ff0000;
}
body, html {
  color: #333;
}
@media screen and (min-width: 768px) {
  .card > h2 {
    font-size: 1.5rem;
  }
  @supports (display: grid) {
    .grid {
      display: grid;
    }
  }
}
@keyframes fade {
  from { opacity: 0; }
  to { opacity: 1; }
}
@font-face {
  font-family: "Demo";
  src: url(demo.woff2);
}`],
  ['multiple_selectors', 'a, b > c:hover {\n  color: red;\n}\n'],
  ['nested_rules', 'a {\n  & b {\n    color: red;\n  }\n}\n'],
  ['media_nested_supports', `@supports (display: grid) {
  .top { display: grid; }
}
@media screen {
  .a { color: red; }
  @supports (display: grid) {
    .b { display: grid; }
  }
}`],
  ['empty', ''],
  ['comment_only', '/* hi */\n'],
  ['one_line', 'a { color: red; } b { color: blue; }'],
  ['crlf', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n'],
  ['emoji_offsets', 'a { content: "😀"; color: #fff; }'],
];

const FOLDING_CASES = [
  ['basic', 'a {\n  color: red;\n}\n', null],
  ['one_line_rule', 'a { color: red; }\n', null],
  ['close_on_same_line', 'a {\n  color: red; }\n', null],
  ['nested', '@media screen {\n  a {\n    color: red;\n  }\n}\n', null],
  ['comments', '/* one\ntwo */\na { color: red; }\n', null],
  ['region', '/* #region A */\n.a { color: red; }\n/* #endregion */\n', null],
  ['region_multiline', '/* #region A\ntext */\n.a { color: red; }\n/* #endregion\nmore */\n', null],
  ['region_no_end', '/* #region A */\n.a { color: red; }\n', null],
  ['region_endline', '/* #region A */\n.a {\n  color: red;\n}\n/* #endregion */\n', null],
  ['empty', '', null],
  ['blank_lines', '\n\n', null],
  ['braces_in_string', 'a {\n  content: "}";\n}\n', null],
  ['braces_in_comment', 'a {\n  /* } */\n  color: red;\n}\n', null],
  ['close_after_decl_same_line', 'a {\n  color: red; }\nb {\n  color: blue;\n}\n', null],
  ['nested_one_line', '@media screen {\n  a { color: red; }\n}\n', null],
  ['multiple_regions', '/* #region A */\na { color: red; }\n/* #endregion */\n/* #region B */\nb { color: blue; }\n/* #endregion */\n', null],
  ['region_in_rule', 'a {\n  /* #region x */\n  color: red;\n  /* #endregion */\n}\n', null],
  ['unclosed_comment', '/* open\na { color: red; }\n', null],
  ['keyframes', '@keyframes x {\n  from {\n    opacity: 0;\n  }\n  to {\n    opacity: 1;\n  }\n}\n', null],
  ['nested_limit_2', '@media screen {\n  a {\n    color: red;\n  }\n}\n', 2],
  ['nested_limit_1', '@media screen {\n  a {\n    color: red;\n  }\n}\n', 1],
  ['crlf', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n', null],
];

const SELECTION_FIXTURE_MIXED = J(
  'body, html {',
  '  color: red;',
  '  background: rgb(10, 20, 30);',
  '}',
  '@media screen and (min-width: 768px) {',
  '  .card > h2 {',
  '    font-size: 1.5rem;',
  '  }',
  '}',
  '@keyframes fade {',
  '  from { opacity: 0; }',
  '}'
);

const SELECTION_FIXTURE_VALUES = J(
  'a {',
  '  box-shadow: 0 0 2px #abcdef;',
  '  transform: translate(10px, 20px);',
  '  color: red !important;',
  '}'
);

const SELECTION_FIXTURE_SELECTORS = J(
  'a[href="x"]:hover > .b, #c::before {',
  '  --x: 10px;',
  '  color: red !important;',
  '}'
);

const SELECTION_FIXTURE_COMMENT = J(
  '/* comment here */',
  '@media screen and (min-width: 768px) {',
  '  .a { color: red; }',
  '}'
);

const SELECTION_FIXTURE_KEYFRAMES = J(
  '@keyframes fade {',
  '  from { opacity: 0; }',
  '  50% { opacity: .5; }',
  '}'
);

const SELECTION_CASES = [
  ['mixed', SELECTION_FIXTURE_MIXED, [
    [1, 1], [1, 8], [1, 13],
    [2, 3], [2, 10],
    [3, 15], [3, 22], [3, 25],
    [4, 1],
    [5, 8],
    [6, 5], [6, 10], [6, 20],
    [7, 1],
    [10, 3], [10, 10],
  ]],
  ['values', SELECTION_FIXTURE_VALUES, [
    [2, 16], [2, 18], [2, 20], [2, 23], [2, 30],
    [3, 14], [3, 24], [3, 29], [3, 34],
    [4, 10], [4, 14],
  ]],
  ['selectors', SELECTION_FIXTURE_SELECTORS, [
    [1, 1], [1, 2], [1, 8], [1, 12], [1, 22], [1, 28],
    [2, 4], [2, 9], [2, 14],
    [3, 4], [3, 10], [3, 14], [3, 18],
  ]],
  ['comment_media', SELECTION_FIXTURE_COMMENT, [
    [1, 5], [1, 12],
    [2, 3], [2, 10], [2, 14], [2, 19], [2, 26], [2, 30], [2, 36],
    [3, 4], [3, 6],
  ]],
  ['keyframes', SELECTION_FIXTURE_KEYFRAMES, [
    [1, 14],
    [2, 3], [2, 10], [2, 17],
    [3, 3], [3, 9],
  ]],
  ['crlf', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n', [
    [2, 10], [1, 1], [4, 1],
  ]],
  ['emoji', 'a { content: "😀"; color: #fff; }', [
    [1, 28],
  ]],
];

const FORMATTING_CASES = [
  ['basic', 'a { color: red; }', {}],
  ['mixed_document', `/* header */
@import url("base.css");
:root {
  --main-color: #ff0000;
}
body, html {
  color: #333;
  background: rgb(255, 0, 0);
}
@media screen and (min-width: 768px) {
  .card > h2 {
    font-size: 1.5rem;
  }
  @supports (display: grid) {
    .grid {
      display: grid;
    }
  }
}
@keyframes fade {
  from { opacity: 0; }
  to { opacity: 1; }
}
@font-face {
  font-family: "Demo";
  src: url(demo.woff2);
}`, {}],
  ['ugly_one_liner', 'a{color:red;background:blue}b{margin:0}', {}],
  ['crlf', 'a {\r\n  color: red;\r\n}\r\n', {}],
  ['comments', 'a { /* inline */ color: red; /* after */\n  background: blue; }', {}],
  ['comment_between_rules', 'a { color: red; }\n/* between */\nb { color: blue; }', {}],
  ['line_comment', 'a {\n  // hi\n  color: red;\n}', {}],
  ['string_value', 'a { content: "a  b; c}"; }', {}],
  ['function', 'a { color: rgb(1,2,3); background: linear-gradient(90deg,red,blue); }', {}],
  ['media', '@media screen and (min-width:600px){a{color:red}}', {}],
  ['keyframes', '@keyframes x{from{left:0}to{left:10px}}', {}],
  ['nested_selector', 'a { & b { color: red; } }', {}],
  ['important', 'a { color: red !important; }', {}],
  ['empty_rule', 'a { }', {}],
  ['blank_lines', 'a {\n  color: red;\n\n\n  background: blue;\n}\n\n\nb {\n  color: red;\n}', {}],
  ['preserve_false', 'a {\n\n  color: red;\n}\n\nb { color: red; }', { preserveNewLines: false }],
  ['tabs', 'a{color:red}', { insertSpaces: false }],
  ['newline_selectors_false', 'a, b { color: red; }', { newlineBetweenSelectors: false }],
  ['newline_rules_false', 'a { color: red; } b { color: blue; }', { newlineBetweenRules: false }],
  ['space_around_selector', 'a > b + c ~ d { color: red; }', { spaceAroundSelectorSeparator: true }],
  ['brace_expand', 'a { color: red; }', { braceStyle: 'expand' }],
  ['max_preserve_1', 'a {\n  color: red;\n\n\n  background: blue;\n}\n\n\nb {\n  color: red;\n}', { maxPreserveNewLines: 1 }],
  ['trailing_newline', 'a { color: red; }\n', {}],
  ['missing_semicolon', 'a { color: red\n background: blue; }', {}],
  ['selector_attr', 'a[href="x"]:hover > .b, #c::before { color: red; }', {}],
  ['at_import', '@import url("a.css");\n@charset "utf-8";\na { color: red; }', {}],
  ['insert_final_newline', 'a { color: red; }', { insertFinalNewline: true }],
  ['whitespace_doc', '   \n\n', {}],
  ['trailing_blank_lines', 'a { color: red; }\n\n', {}],
];

const RANGE_FORMATTING_CASES = [
  ['within_rule', 'a {\n  color: red;\n  background: blue;\n}\n', [2, 3, 2, 13], {}],
  ['whole_rule', 'a {\n  color: red;\n  background: blue;\n}\n', [1, 1, 3, 19], {}],
  ['top_level_rule', 'a {\n  color: red;\n}\nb {\n  color: blue;\n}\n', [4, 1, 7, 2], {}],
];

const COLOR_CASES = [
  ['basics', `a {
  color: #fff;
  background: #ffff;
  border-color: #ff0000;
  outline-color: #ff000080;
  fill: rgb(10, 20, 30);
  stroke: rgba(10, 20, 30, 0.5);
  caret-color: hsl(120, 100%, 50%);
  accent-color: hsla(240, 100%, 50%, 25%);
  column-rule-color: hwb(120 20% 30% / 0.5);
  text-decoration-color: red;
  background-color: transparent;
  border-block-color: currentColor;
  color: none;
}`],
  ['syntax', `a {
  color: rgb(100%, 0%, 0%);
  color: rgba(255, 0, 0, 50%);
  color: rgb(255 0 0 / 50%);
  color: hsl(0.5turn, 100%, 50%);
  color: hsl(180deg, 100%, 50%);
  color: #GGGGGG;
  color: #12;
  color: rgb(300, 0, 0);
  color: RgB(1, 2, 3);
  content: "#fff";
  /* color: #000; */
}`],
  ['contexts', `a {
  border: 1px solid #abc;
  background: url(#def) #123456;
  --custom: #fedcba;
  grid-template-areas: "a #111 b";
  background-image: linear-gradient(red, blue);
}`],
  ['named_and_edges', `a {
  color: RED;
  color: #AbCdEf;
  border: 1px solid red;
  color: rgb(red, 0, 0);
  color: rgba(1,2,3);
  color: rgb(1,2,3,4);
  color: hsl(-60, 100%, 50%);
  color: #12345;
}`],
  ['crlf', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n'],
  ['emoji', 'a { content: "😀"; color: #fff; }'],
  ['non_value_contexts', `a:not(red) {
  color: red;
}
@media screen and (min-width: 1px) {
  b { color: blue; }
}
:is(red, blue) { color: #fff; }`],
];


// ---------------------------------------------------------------------------
// Completion / hover cases.
// ---------------------------------------------------------------------------
//
// Completion cases record the full item list (label, kind, textEdit,
// insertTextFormat, sortText, detail, tags, command) plus `isIncomplete` and
// `itemDefaults`. Documentation is captured in full for one canonical
// property-list case and as targeted samples for the other cases; the
// `documentationSamples` section always records the sample items' docs.
//
// `cursorCase` builds a case from text containing a `|` caret marker (removed
// from the captured document); all other cases give 1-based [line, column].
function cursorCase(name, marked, options) {
  const index = marked.indexOf('|');
  if (index === -1) throw new Error(`missing | caret in completion case ${name}`);
  const text = marked.slice(0, index) + marked.slice(index + 1);
  const before = marked.slice(0, index);
  const line = before.split('\n').length;
  const column = before.length - before.lastIndexOf('\n');
  return [name, text, [line, column], options || { docs: 'sample' }];
}

const COMPLETION_CASES = [
  // name, text, [line, column] (1-based), options
  ['property_prefix', 'a {\n  col\n}\n', [2, 6], { docs: 'sample' }],
  ['property_empty_block', 'a {  }', [1, 7], { docs: 'sample' }],
  ['property_after_semicolon', 'a {\n  color: red;\n  \n}\n', [3, 3], { docs: 'sample' }],
  ['property_in_media_block', '@media screen {\n  \n}\n', [2, 3], { docs: 'sample' }],
    ['value_display', 'a {\n  display: \n}\n', [2, 13], { docs: 'all' }],
  ['value_color', 'a {\n  color: \n}\n', [2, 10], { docs: 'all' }],
  ['value_background', 'a {\n  background: \n}\n', [2, 15], { docs: 'all' }],
  ['value_transition', 'a {\n  transition: \n}\n', [2, 15], { docs: 'all' }],
  ['value_width_number', 'a {\n  width: 10\n}\n', [2, 12], { docs: 'all' }],
  ['value_unknown_property', 'a {\n  foo: bar;\n  foo: \n}\n', [3, 8], { docs: 'all' }],
  ['selector_top_level', 'a\n', [1, 2], { docs: 'sample' }],
  ['selector_after_colon', ':ho\n', [1, 4], { docs: 'sample' }],
  ['top_level_empty', '', [1, 1], { docs: 'sample' }],
  ['top_level_at_prefix', '@med\n', [1, 5], { docs: 'sample' }],
  ['semicolon_boundary', 'a { color: red; }', [1, 16], { docs: 'sample' }],
  ['uppercase_property_value', 'a {\n  COLOR: \n}\n', [2, 10], { docs: 'sample' }],
  // CSS custom properties: `getVariableProposals` (declaration values) and
  // `getVariableProposalsForCSSVarFunction` (`var()` first argument).
  ['var_proposals_declared', 'a { --primary: red; color: var(--); }', [1, 34], { docs: 'all' }],
  ['var_proposals_prefix', 'a { --primary: red; --primary-color: blue; color: var(--primary-); }', [1, 65], { docs: 'all' }],
  ['var_proposals_no_args', 'a { --primary: red; color: var(); }', [1, 32], { docs: 'all' }],
  ['var_proposals_no_args_after_close', 'a { --primary: red; color: var(); }', [1, 33], { docs: 'all' }],
  ['var_proposals_complete_name', 'a { --primary: red; color: var(--primary); }', [1, 41], { docs: 'all' }],
  ['var_proposals_referenced_only', 'a { color: var(--foo); } b { color: var(--); }', [1, 43], { docs: 'all' }],
  ['var_proposals_declared_other_rule', ':root { --primary: red; } b { color: var(--); }', [1, 44], { docs: 'all' }],
  ['var_proposals_color_value', 'a { --c: #fff; color: var(--); }', [1, 29], { docs: 'all' }],
  ['var_proposals_empty_value', 'a { --empty: ; color: var(--); }', [1, 29], { docs: 'all' }],
  ['var_proposals_second_argument', 'a { --primary: red; --secondary: blue; color: var(--primary, --sec); }', [1, 67], { docs: 'all' }],
  ['var_proposals_whitespace_after_first_argument', 'a { --primary: red; color: var(--primary , blue); }', [1, 42], { docs: 'all' }],
  ['var_proposals_nested_second_argument', 'a { --primary: red; color: var(--primary, var(--)); }', [1, 47], { docs: 'all' }],
  ['var_proposals_duplicate_declaration', 'a { --primary: red; } b { --primary: blue; color: var(--); }', [1, 57], { docs: 'all' }],
  [
    'var_proposals_long_value',
    `a { --long: ${'a'.repeat(150)}; color: var(--); }`,
    [1, 178],
    { docs: 'all' },
  ],
  ['var_proposals_color_keywords', 'a { --t: transparent; --c: currentColor; --h: #FFF; --n: red; color: var(--); }', [1, 76], { docs: 'all' }],
  ['var_proposals_rgb_not_color', 'a { --r: rgb(1, 2, 3); color: var(--); }', [1, 37], { docs: 'all' }],
  ['var_value_plain', 'a { --primary: red; color: --; }', [1, 30], { docs: 'sample' }],
  ['var_value_empty', 'a { --primary: red; color: ; }', [1, 28], { docs: 'sample' }],
  ['var_custom_property_value', 'a { --primary: red; --pri: }', [1, 28], { docs: 'all' }],
  ['var_custom_property_name', 'a { --primary: red; --pri }', [1, 26], { docs: 'sample' }],
  // `@supports` condition completion (`getCompletionsForSupports` /
  // `getCompletionsForSupportsCondition`). Upstream 6.2.14 has no media
  // feature proposals: `@media (...)` preludes fall through to top-level
  // at-rules/selectors (see media_* cases), so those are captured verbatim.
  cursorCase('supports_empty_paren', '@supports (|) {}'),
  cursorCase('supports_property_prefix', '@supports (dis|) {}'),
  cursorCase('supports_value_empty', '@supports (display: |) {}'),
  cursorCase('supports_value_prefix', '@supports (display: gr|) {}'),
  cursorCase('supports_and_empty_paren', '@supports (display: grid) and (|) {}'),
  cursorCase('supports_and_value', '@supports (display: grid) and (color: |) {}'),
  cursorCase('supports_not_empty_paren', '@supports not (|) {}'),
  cursorCase('supports_not_value', '@supports not (display: |) {}'),
  cursorCase('supports_nested_empty_paren', '@supports ((|)) {}'),
  cursorCase('supports_nested_value', '@supports ((display: |)) {}'),
  cursorCase('supports_nested_inner_value', '@supports ((display: grid) and (|)) {}'),
  cursorCase('supports_after_condition', '@supports (display: grid) |{}'),
  cursorCase('supports_boundary_space', '@supports (display: grid)| {}'),
  cursorCase('supports_boundary_no_space', '@supports (display: grid)|{}'),
  cursorCase('supports_selector_function', '@supports selector(|) {}'),
  cursorCase('supports_unknown_property_value', '@supports (foo: |) {}'),
  cursorCase('supports_unclosed_value', '@supports (display: gr|'),
  cursorCase('supports_custom_property_value', '@supports (--x: |) {}', { docs: 'all' }),
  cursorCase('supports_var_function', 'a { --x: red; } @supports (color: var(--|)) {}', { docs: 'all' }),
  cursorCase('supports_declared_variable_value', 'a { --x: red; } @supports (display: |) {}'),
  cursorCase('supports_in_block', '@supports (display: grid) {\n  |\n}'),
  cursorCase('media_empty_paren', '@media (|) {}'),
  cursorCase('media_min_prefix', '@media (min-|) {}'),
  cursorCase('media_screen_and_empty', '@media screen and (|) {}'),
  cursorCase('media_feature_prefix', '@media screen and (width|) {}'),
  cursorCase('media_min_width_value', '@media (min-width: |) {}'),
  cursorCase('media_range_value', '@media (width >= |) {}'),
  cursorCase('media_nested_in_supports', '@supports (display: grid) { @media (|) {} }'),
  // CSS `@import` string / url literals: upstream `doComplete` dispatches
  // `getCompletionForImportPath` / `getCompletionForUriLiteralValue`, which
  // only invoke completion participants (Monaco's CSS worker registers none),
  // so the cursor inside a literal yields an empty list. CSS `_parseImport`
  // parses only the *first* literal (no comma list, unlike SCSS); a cursor in
  // the media/supports preamble or after the literal falls through to the
  // top-level list. `@import |;` (no literal) is the top-level list as well.
  cursorCase('import_string_empty', '@import "|";'),
  cursorCase('import_string_prefix', '@import "fo|";'),
  cursorCase('import_string_end', '@import "foo"|;'),
  cursorCase('import_string_unclosed', '@import "|'),
  cursorCase('import_string_after_space', '@import "a" |;'),
  cursorCase('import_media_prefix', '@import "a" scr|;'),
  cursorCase('import_no_literal', '@import |;'),
  cursorCase('import_url_quoted', '@import url("|");'),
  cursorCase('import_url_unquoted', '@import url(|);'),
  cursorCase('import_string_and_media', '@import url("a") scr|;'),
  cursorCase('import_multi_second_prefix', '@import "a", "fo|";'),
];

// Item labels whose documentation is always captured for every case.
const COMPLETION_DOC_SAMPLES = [
  'additive-symbols', 'color', 'display', 'width', 'transition',
  '-webkit-transform', '-moz-animation', 'syntax', 'inherits',
  'initial', 'inherit', 'var()', 'calc()', 'aliceblue', 'red',
  'block', 'linear-gradient()', 'repeat', 'border-box', 'ease',
  'steps()', '10px', '10%', 'steps($1)',
  '@media', '@font-face', '@charset', '-ms-viewport',
  ':hover', ':first-child', '::before', ':-moz-any()',
  'circle()', 'currentColor', 'bar',
  '--primary',
];

const COMPLETION_OPTIONS = {
  // upstream completion document settings (Monaco defaults)
  triggerPropertyValueCompletion: true,
  completePropertyWithSemicolon: true,
};

// ---------------------------------------------------------------------------
// SCSS / LESS completion cases.
// ---------------------------------------------------------------------------
//
// Captured with `getSCSSLanguageService` / `getLESSLanguageService` (what
// Monaco's CSS worker picks for languageId `scss` / `less`), configured with
// the same settings as CSS. These cover the SCSS/LESS-only completion surface
// of `cssCompletion.js` + `scssCompletion.js` / `lessCompletion.js`:
//
//   * `getTermProposals`: SCSS built-in functions (`$name` -> snippet with
//     escaped `\$name: ${n:default}` tabs), SCSS/LESS color functions
//     (`getColorProposals` override), SCSS selector functions;
//   * `getVariableProposals` for SCSS `$name` / LESS `@name` symbols
//     (scope-aware: document order, inner scopes shadow outer ones, mixin /
//     function parameters are `argument from '<name>'` details), including the
//     upstream quirk that a *complete* variable reference node yields no items
//     while an empty `$` / `@` falls through to declaration-value completion
//     (or the `doComplete` variable-prefix fallback when the offset is past the
//     last parsed node);
//   * `getCompletionsForInterpolation` / `Expression`-under-`Interpolation`:
//     `#{...}` (SCSS) and `@{...}` / `${...}` (LESS) in values, selectors and
//     property names;
//   * `@mixin` / `@include` (SCSS) and `.mixin()` / `#mixin()` (LESS) mixin
//     reference proposals (`makeTermProposal`: sortText `y`, parameter
//     snippets, detail signature) and user `@function` declaration symbols;
//   * property / top-level / selector lists under SCSS/LESS: SCSS prepends
//     `scssAtDirectives` (+ `@use` / `@forward` module loaders at top level)
//     and SCSS selector functions; LESS prepends selector completions to
//     property lists; both add color functions / built-ins.
//   * SCSS `@for` / `@each` loop bindings (`cssSymbolScope.js` `ScopeBuilder`
//     `NodeType.For` / `NodeType.Each`): the loop variables live in the body
//     `Declarations` scope (value `undefined`, so no documentation; inner
//     scopes shadow outer ones, nested loops chain scopes and the bindings are
//     not visible after the loop);
//   * SCSS `@use` / `@forward` string-literal import paths
//     (`scssCompletion.js` `isImportPathParent` / `getCompletionForImportPath`
//     over `scssModuleBuiltIns`): the seven `sass:*` modules as `kind: module`
//     with a single-quoted `textEdit` replacing the whole string literal
//     (quotes included; an unclosed string literal is just its opening quote).
//     There is no module-member / namespace completion upstream in 6.2.14:
//     `@use "sass:math"; a { width: math.| }` yields the plain declaration
//     value list.
//   * SCSS `@include ... using (...)` / `@include ... { ... }` content blocks
//     (`_parseMixinContentDeclaration`): `using` parameters are
//     `FunctionParameter` symbols in the block `Declarations` scope (no
//     `argument from` detail), nested content blocks chain scopes, and a bare
//     block still completes as declarations. `@content($|)` and
//     `@content(#{$|})` yield no items (no FunctionArgument node). A complete
//     argument reaches upstream's TypeError; the crashes are captured in
//     `scssCompletionThrows` and wave151 makes the Dart port throw
//     `CssCompletionException` with the same `func.getIdentifier is not a
//     function` message at those argument offsets.
const scssCompletionMod = require(
  path.join(
    checkout,
    'node_modules',
    'vscode-css-languageservice',
    'lib',
    'umd',
    'services',
    'scssCompletion.js'
  )
).SCSSCompletion;
const lessCompletionMod = require(
  path.join(
    checkout,
    'node_modules',
    'vscode-css-languageservice',
    'lib',
    'umd',
    'services',
    'lessCompletion.js'
  )
).LESSCompletion;

function functionLabels(proposals, key) {
  return proposals.map((p) => p[key].substr(0, p[key].indexOf('(')));
}

const SCSS_COMPLETION_DOC_SAMPLES = [
  ...COMPLETION_DOC_SAMPLES,
  ...scssCompletionMod.scssAtDirectives.map((a) => a.label),
  ...scssCompletionMod.scssModuleLoaders.map((a) => a.label),
  ...scssCompletionMod.scssModuleBuiltIns.map((a) => a.label),
  ...functionLabels(scssCompletionMod.builtInFuncs, 'func'),
  ...functionLabels(scssCompletionMod.colorProposals, 'func'),
  ...functionLabels(scssCompletionMod.selectorFuncs, 'func'),
  'foo',
  'fn',
];

const LESS_COMPLETION_DOC_SAMPLES = [
  ...COMPLETION_DOC_SAMPLES,
  ...lessCompletionMod.builtInProposals.map((a) => a.name),
  ...lessCompletionMod.colorProposals.map((a) => a.name),
  '.mixin',
  '.m',
];

const SCSS_COMPLETION_CASES = [
  // Top level / selector / property proposals.
  cursorCase('scss_top_level_empty', '|'),
  cursorCase('scss_selector_prefix', 'a|'),
  cursorCase('scss_property_empty_block', 'a { | }'),
  cursorCase('scss_property_prefix', 'a { col| }'),
  cursorCase('scss_property_after_semicolon', 'a { color: red; | }', {
    docs: 'sample',
  }),
  cursorCase('scss_nested_selector_class', 'a { .foo { | } }'),
  // Declaration values: SCSS color/built-in functions, css-wide keywords, units.
  cursorCase('scss_value_empty_color', 'a { color: | }', { docs: 'all' }),
  cursorCase('scss_value_empty_width', 'a { width: | }', { docs: 'all' }),
  cursorCase('scss_value_numeric_prefix', 'a { width: 10| }', {
    docs: 'all',
  }),
  // `$` variables: declaration values, declarations, scope, prefix quirks.
  cursorCase(
    'scss_var_value_empty_dollar',
    '$color: red; $size: 12px; a { color: $| }'
  ),
  cursorCase(
    'scss_var_value_width_dollar',
    '$color: red; $w: 10px; a { width: $| }'
  ),
  cursorCase('scss_var_declaration_value_fallback', '$color: red; $size: $|', {
    docs: 'all',
  }),
  cursorCase('scss_var_declaration_value_after_colon', '$color: red; $size: |'),
  cursorCase(
    'scss_var_value_typed_prefix',
    '$color: red; a { color: $col| }'
  ),
  cursorCase(
    'scss_var_scope_local',
    '$global: red; a { $local: blue; color: $| }'
  ),
  cursorCase(
    'scss_var_scope_other_rule',
    '$global: red; a { $local: blue; } b { color: $| }'
  ),
  cursorCase(
    'scss_var_with_custom_property',
    'a { --primary: red; color: $| }'
  ),
  cursorCase(
    'scss_var_custom_property_function',
    'a { --primary: red; color: var(--|) }'
  ),
  // Interpolation in values / selectors / property names.
  cursorCase(
    'scss_interpolation_value',
    '$c: red; a { color: #{$|}; }'
  ),
  cursorCase('scss_interpolation_selector_top', '$c: red; #{$|}'),
  cursorCase('scss_interpolation_property_empty', '$c: red; a { #{$|}: red; }'),
  cursorCase(
    'scss_interpolation_property_full',
    '$p: color; a { #{$p|}: red; }'
  ),
  // Mixins, function declarations, extends.
  cursorCase(
    'scss_mixin_include_empty',
    '@mixin foo($a, $b: 1px) { color: red; }\na { @include | }'
  ),
  cursorCase(
    'scss_mixin_include_prefix',
    '@mixin foo($a, $b: 1px) { color: red; }\na { @include f| }'
  ),
  cursorCase(
    'scss_mixin_include_args_empty',
    '@mixin foo($a, $b: 1px) { color: red; }\na { @include foo($|) }'
  ),
  cursorCase(
    'scss_mixin_include_arg_complete',
    '@mixin foo($a, $b: 1px) { color: red; }\na { @include foo($a|) }'
  ),
  cursorCase(
    'scss_mixin_parameter_value',
    '@mixin foo($a, $b: 1px) { color: $| }'
  ),
  cursorCase(
    'scss_function_term_proposals',
    '@function fn($x) { $y: 1px; @return $x; }\n$c: red;\na { width: $| }'
  ),
  cursorCase(
    'scss_function_body_skips_declarations',
    '@function fn($x, $y: 2px) { $z: 3px; color: $|; }'
  ),
  cursorCase(
    'scss_extend_selector',
    '.base { color: red; } .x { @extend | }'
  ),
  // `@for` / `@each` loop bindings: registered in the body `Declarations`
  // scope as SCSS variables (`.value` is undefined upstream).
  cursorCase(
    'scss_for_loop_variable_width',
    '@for $i from 1 through 3 { a { width: $| } }'
  ),
  cursorCase(
    'scss_for_loop_variable_color',
    '@for $i from 1 through 3 { a { color: $| } }'
  ),
  cursorCase(
    'scss_for_loop_local_variable',
    '@for $i from 1 through 3 { $x: 1px; a { width: $| } }'
  ),
  cursorCase(
    'scss_for_loop_nested_each',
    '@for $i from 1 through 3 { @each $item in a, b { a { color: $| } } }'
  ),
  cursorCase(
    'scss_each_multiple_variables',
    '@each $key, $value in (a: 1, b: 2) { a { color: $| } }'
  ),
  cursorCase(
    'scss_each_variable_map',
    '$map: (a: 1, b: 2); @each $key, $value in $map { a { color: $| } }'
  ),
  cursorCase(
    'scss_for_loop_variable_shadow',
    '$i: red; @for $i from 1 through 3 { a { color: $| } }'
  ),
  cursorCase(
    'scss_for_loop_variable_outside_scope',
    '@for $i from 1 through 3 { a { color: red; } } b { color: $| }'
  ),
  cursorCase(
    'scss_for_loop_interpolation',
    '@for $i from 1 through 3 { a { color: #{$|} } }'
  ),
  cursorCase(
    'scss_for_loop_complete_variable_reference',
    '@for $i from 1 through 3 { a { width: $i| } }'
  ),
  // `@use` / `@forward` string-literal import paths -> `scssModuleBuiltIns`
  // (seven `sass:*` modules; single-quoted textEdit over the string literal).
  cursorCase('scss_use_import_path_empty', '@use "|";'),
  cursorCase('scss_use_import_path_prefix', '@use "sa|";'),
  cursorCase('scss_use_import_path_before_closing_quote', '@use "sass:math|";'),
  cursorCase('scss_use_import_path_at_string_end', '@use "sass:math"|;'),
  cursorCase('scss_use_import_path_unclosed', '@use "|'),
  cursorCase('scss_use_import_path_single_quote', "@use '|';"),
  cursorCase('scss_forward_import_path_empty', '@forward "|";'),
  cursorCase('scss_forward_import_path_prefix', '@forward "sass:m|";'),
  cursorCase('scss_use_import_path_with_as', '@use "|" as m;'),
  cursorCase(
    'scss_use_import_path_second_statement',
    '@use "sass:math"; @use "|";'
  ),
  cursorCase('scss_use_after_string_space', '@use "sass:math" |;'),
  // No module-member / namespace completion upstream: `math.|` produces the
  // plain declaration-value proposals (upstream ends the expression before a
  // dangling `.` in front of `}`); `math.|;` keeps the failed Module node and
  // yields no items. The `@use` import itself does not change either list.
  cursorCase(
    'scss_use_module_member_value',
    '@use "sass:math"; a { width: math.| }'
  ),
  cursorCase(
    'scss_use_module_member_color',
    '@use "sass:math"; a { color: math.| }'
  ),
  cursorCase(
    'scss_use_module_member_before_semicolon',
    '@use "sass:math"; a { width: math.|; }'
  ),
  cursorCase('scss_value_dangling_dot_identifier', 'a { width: foo.| }'),
  cursorCase(
    'scss_for_loop_two_loops',
    '@for $i from 1 through 2 { a { color: red; } } @for $j from 1 through 2 { b { width: $| } }'
  ),
  cursorCase(
    'scss_for_loop_direct_declaration',
    '@for $i from 1 through 3 { color: $| }'
  ),
  // `@include name using (...)` / `@include name { ... }` content blocks
  // (`scssParser.js` `_parseMixinReference` tail ->
  // `_parseMixinContentDeclaration`): `using` parameters are
  // `FunctionParameter` symbols in the block `Declarations` scope (no
  // `argument from '<mixin>'` detail because the parent is a
  // `MixinContentDeclaration`); a bare block is still a declarations scope
  // (offset at `{` proposes the property list). `@content(...)` calls are not
  // MixinDeclaration/MixinContentReference completion targets: an empty `$`
  // argument and `#{...}` inside an argument yield no items.
  cursorCase(
    'scss_include_content_using_params',
    '@mixin foo { @content; }\na { @include foo using ($a) { color: $| } }'
  ),
  cursorCase(
    'scss_include_content_using_defaults',
    '@mixin foo { @content; }\na { @include foo using ($a, $b: 2px) { color: $| } }'
  ),
  cursorCase(
    'scss_include_content_using_block_properties',
    '@mixin foo { @content; }\na { @include foo using ($a) { | } }'
  ),
  cursorCase(
    'scss_include_content_block_value',
    '@mixin foo { @content; }\na { @include foo { color: $| } }'
  ),
  cursorCase(
    'scss_include_content_using_nested',
    '@mixin foo { @content; }\n@mixin bar { @content; }\na { @include foo using ($a) { @include bar using ($b) { color: $| } } }'
  ),
  cursorCase(
    'scss_include_content_using_global',
    '$g: red; @mixin foo { @content; }\na { @include foo using ($a: 1px) { color: $| } }'
  ),
  cursorCase(
    'scss_include_content_using_local_variable',
    '@mixin foo { @content; }\na { @include foo using ($a) { $b: 1px; color: $| } }'
  ),
  cursorCase('scss_content_call_empty_argument', '@mixin foo { @content($|); }'),
  cursorCase(
    'scss_content_call_interpolation_argument',
    '@mixin foo { @content(#{$|}); }'
  ),
  cursorCase('scss_content_call_empty_args', '@mixin foo { @content(|); }'),
  // wave133: zero-argument / empty-slot `@content(...)` calls are not a
  // `FunctionArgument` upstream, so `doComplete` returns no items (and no
  // TypeError) at every cursor position around the empty argument list. Only
  // a complete variable/literal argument hits the crashing `getIdentifier`
  // path recorded in `scssCompletionThrows`; wave151 reproduces that crash in
  // the Dart port (`CssCompletionException`), while offsets in empty argument
  // lists / empty slots keep returning empty lists.
  cursorCase('scss_content_call_empty_args_ended', '@mixin foo { @content()|; }'),
  cursorCase('scss_content_call_empty_args_whitespace', '@mixin foo { @content( | ); }'),
  cursorCase('scss_content_call_empty_slot_first', '@mixin foo { @content(|, 1); }'),
  cursorCase('scss_content_call_empty_slot_second', '@mixin foo { @content(1, |); }'),
  // wave131: `@import` string/url literals are `StringLiteral` / `URILiteral`
  // children of an `Import` node; `isImportPathParent(Import)` dispatches
  // `getCompletionForImportPath`, which is participant-only upstream (no
  // built-in items), so a cursor inside any of the literal's characters yields
  // an empty list. SCSS `_parseImport` (unlike CSS/LESS) parses a
  // comma-separated literal list: the second string is also an Import child
  // (`@import "a", "|";` -> empty), while `@import "a", |;` (no literal at the
  // cursor) falls through to the top-level list. A cursor in the media
  // preamble or after the literal is the top-level list. `@import url(...)`
  // is a `URILiteral` (participant-only `getCompletionForUriLiteralValue`).
  cursorCase('scss_import_string_empty', '@import "|";'),
  cursorCase('scss_import_string_prefix', '@import "fo|";'),
  cursorCase('scss_import_string_end', '@import "foo"|;'),
  cursorCase('scss_import_string_unclosed', '@import "|'),
  cursorCase('scss_import_second_string', '@import "a", "|";'),
  cursorCase('scss_import_second_after_comma', '@import "a", |;'),
  cursorCase('scss_import_media_prefix', '@import "a" scr|;'),
  cursorCase('scss_import_no_literal', '@import |;'),
  cursorCase('scss_import_url_quoted', '@import url("|");'),
  cursorCase('scss_import_url_unquoted', '@import url(|);'),
  // wave131: SCSS `@include module.mixin` (`_parseMixinReference` module
  // accessor). The first identifier is re-purposed as the `Module` identifier
  // (ReferenceType.Module), the second is the MixinReference identifier. No
  // module/namespace symbol completion exists: `getCompletionsForMixinReference`
  // proposes *all* in-scope Mixin symbols regardless of the module prefix,
  // replacing the current word (which includes the `m.` qualifier, and for
  // `m.|` is `m.`). `@include m.|` (dot without a second identifier) is a
  // MixinReference finishing with `css-identifierexpected` at `}`/`;`/EOF, so
  // the proposals still appear; whitespace around the dot disables the module
  // accessor (`m. |` / `m .|` yield no items), a second dot (`m.n.|`) ends the
  // reference before it, and an argument `$` gives nothing.
  cursorCase('scss_include_module_dot_empty', '@mixin foo { color: red; } a { @include m.| }'),
  cursorCase('scss_include_module_dot_prefix', '@mixin foo { color: red; } a { @include m.f| }'),
  cursorCase('scss_include_module_dot_complete', '@mixin foo { color: red; } a { @include m.foo| }'),
  cursorCase('scss_include_module_dot_two_mixins', '@mixin foo {} @mixin bar {} a { @include m.| }'),
  cursorCase('scss_include_module_dot_before_semicolon', '@mixin foo {} a { @include m.|; }'),
  cursorCase('scss_include_module_args_empty', '@mixin foo($a) { color: red; } a { @include m.foo(|); }'),
  cursorCase('scss_include_module_arg_inside', '@mixin foo($a) { color: red; } a { @include m.foo($|); }'),
  cursorCase('scss_include_module_space_after_dot', '@mixin foo {} a { @include m. | }'),
  cursorCase('scss_include_module_space_before_dot', '@mixin foo {} a { @include m .| }'),
  cursorCase('scss_include_module_double_dot', '@mixin foo {} a { @include m.n.| }'),
  // wave131: interpolation embedded in an arbitrary identifier (`foo-#{$x}`).
  // `_parseIdent` accepts `#{...}` as a segment; `doComplete` still dispatches
  // the `Interpolation` / inner `Expression` -> `getVariableProposals`, so a
  // cursor inside `#{$x|}` proposes variables and cursor inside `#{$|}` falls
  // back to the surrounding declaration value / selector / property list.
  cursorCase('scss_interp_ident_value_empty', '$x: 10px; a { width: foo-#{$|}; }'),
  cursorCase('scss_interp_ident_value_prefix', '$x: 10px; a { width: foo-#{$x|}; }'),
  cursorCase('scss_interp_ident_value_after', '$x: 10px; a { width: foo-#{$x}|; }'),
  cursorCase('scss_interp_ident_selector_empty', '$x: 10px; .foo-#{$| }'),
  cursorCase('scss_interp_ident_selector_prefix', '$x: 10px; .foo-#{$x| }'),
  cursorCase('scss_interp_ident_property_empty', '$p: red; a { foo-#{$|}: 1px; }'),
  cursorCase('scss_interp_ident_property_prefix', '$p: red; a { foo-#{$p|}: 1px; }'),
  cursorCase('scss_interp_ident_property_after', '$p: red; a { foo-#{$p}|: 1px; }'),
  cursorCase('scss_interp_ident_property_multi', '$a: 1; $b: 2; a { foo-#{$a}-#{$|}: 1px; }'),
  // wave131: `%placeholder` selectors and `@extend` rule completion. A
  // `%placeholder` single-part ruleset registers a Rule symbol whose name is
  // the raw selector text (`%ph`); `@extend` proposes every in-scope Rule
  // symbol as `kind: function` without sortText, replacing the current word
  // (not the whole `@extend` statement: `@extend %|` replaces `%`, `@extend
  // %ph|` replaces `%ph`, and a space before the cursor is a zero-width
  // replace). A selector-position `%ph|` still yields the normal selector list
  // (placeholders are not suggested as selectors, only as `@extend` targets).
  cursorCase('scss_extend_placeholder_empty', '%ph { color: red; } a { @extend | }'),
  cursorCase('scss_extend_placeholder_prefix', '%ph { color: red; } a { @extend %| }'),
  cursorCase('scss_extend_placeholder_complete', '%ph { color: red; } a { @extend %ph| }'),
  cursorCase('scss_extend_placeholder_comma', '%ph { color: red; } %two { } a { @extend %ph, | }'),
  cursorCase('scss_extend_placeholder_multi_selector', '%ph, .x { color: red; } a { @extend | }'),
  cursorCase('scss_extend_class_prefix', '.base { color: red; } .x { @extend .b| }'),
  cursorCase('scss_extend_class_complete', '.base { color: red; } .x { @extend .base| }'),
  cursorCase('scss_extend_nested_placeholder', '%ph { color: red; } a { &:hover { @extend | } }'),
  cursorCase('scss_placeholder_selector_prefix', '%ph| { color: red; }'),
  // wave134: SCSS `//` line comments. The parser scans with `lineComments:
  // true` (comments are not parser tokens), but completion still uses the raw
  // document offsets/current word: a cursor on the line after a line comment
  // completes the property/selector list as if the comment were whitespace;
  // before a hanging `//` comment in a declaration value the value list is
  // proposed; a cursor inside a line comment after a completed declaration
  // falls back to the property/selector list (the comment is skipped, so the
  // offset is past the declaration's `;`).
  cursorCase('scss_line_comment_block_prefix_after', 'a {\n  // comment\n  col|\n}'),
  cursorCase('scss_line_comment_value_before', 'a { color: | // c\n}'),
  cursorCase('scss_line_comment_inside', 'a { color: red; // |\n}'),
  // wave158: SCSS custom-property declaration values. Upstream parses a
  // `--name: value` declaration as `CustomPropertyDeclaration` (not a
  // `Declaration`), so an `Expression` child's `findParent(NodeType.Declaration)`
  // finds nothing and `getCompletionsForExpression` returns only
  // `getTermProposals(undefined, null)` — the 42 built-in functions, with no
  // `--a` variable, no value collection and no property list. The expression
  // path only exists when the value is terminated by `;` or EOF; a custom
  // property closed by the block's `}` (no semicolon) takes the
  // `_parseCustomPropertyValue` plain-`Node` fallback instead, where the
  // declaration-value completion runs: `--a` is proposed as `kind: 6`
  // (Variable) with `documentation: ''` and the current-word replace range,
  // other same-name declarations' identifiers are collected by the `else`
  // branch's `collectValues`, and the same 42 built-ins are appended.
  cursorCase('scss_custom_property_declaration_value', '.x { --a: |red; }'),
  cursorCase('scss_custom_property_declaration_value_hex', '.x { --a: #|fff; }'),
  cursorCase('scss_custom_property_declaration_value_expression', '.x { --a: 1 |+ 2; }'),
  cursorCase('scss_custom_property_declaration_value_eof', '.x { --a: |red'),
  cursorCase('scss_custom_property_declaration_value_no_semicolon', '.x { --a: |red }'),
  cursorCase(
    'scss_custom_property_declaration_value_fallback_collects_other',
    '.x { --a: |red }\n.y { --a: blue; }'
  ),
  cursorCase(
    'scss_custom_property_declaration_value_nested',
    '.x { font: { --a: |red; } }'
  ),
];

// Upstream completion calls that throw instead of returning a list. They are
// recorded separately (not as normal completion cases). `@content(...)` call
// arguments reach `getCompletionsForFunctionArgument(arg, func)` with a
// `MixinContentReference` whose `getIdentifier` does not exist upstream
// (TypeError: func.getIdentifier is not a function). Wave151 makes the Dart
// port throw `CssCompletionException` with the same message at those offsets,
// closing the previous documented deviation (empty list instead of throwing);
// `scssCompletionThrows` remains the reference for the two captured crashes.
const SCSS_COMPLETION_THROWS_CASES = [
  ['scss_content_call_complete_variable_argument', '@mixin foo($x: 1) { @content($x|); }'],
  ['scss_content_call_complete_literal_argument', '@mixin foo { @content(1|); }'],
];

const LESS_COMPLETION_CASES = [
  cursorCase('less_top_level_empty', '|'),
  cursorCase('less_selector_prefix', 'a|'),
  cursorCase('less_property_empty_block', 'a { | }'),
  cursorCase('less_property_prefix', 'a { col| }'),
  cursorCase('less_nested_selector_class', 'a { .foo { | } }'),
  cursorCase('less_value_empty_color', 'a { color: | }', { docs: 'all' }),
  cursorCase('less_value_empty_width', 'a { width: | }', { docs: 'all' }),
  cursorCase('less_value_numeric_prefix', 'a { width: 10| }', {
    docs: 'all',
  }),
  cursorCase(
    'less_var_value_empty_at',
    '@color: red; @size: 2px; a { color: @| }'
  ),
  cursorCase(
    'less_var_value_width_at',
    '@color: red; @w: 10px; a { width: @| }'
  ),
  cursorCase('less_var_declaration_value_fallback', '@color: red; @size: @|', {
    docs: 'all',
  }),
  cursorCase('less_var_declaration_value_after_colon', '@color: red; @size: |'),
  cursorCase('less_var_value_typed_prefix', '@color: red; a { color: @col| }'),
  cursorCase(
    'less_var_scope_local',
    '.a { @local: blue; color: @| }'
  ),
  cursorCase(
    'less_var_scope_other_rule',
    '@global: red; .a { @local: blue; } .b { color: @| }'
  ),
  cursorCase(
    'less_var_with_custom_property',
    'a { --primary: red; color: @| }'
  ),
  cursorCase(
    'less_interpolation_value',
    '@c: red; a { color: @{|}; }'
  ),
  cursorCase(
    'less_interpolation_selector',
    '@name: color; a { @{|}: red; }'
  ),
  cursorCase(
    'less_interpolation_property_full',
    '@name: color; a { @{name|}: red; }'
  ),
  cursorCase(
    'less_mixin_reference_empty',
    '.mixin(@color) { color: @color; }\na { .mixin(|); }'
  ),
  cursorCase(
    'less_mixin_reference_prefix',
    '.mixin(@color) { color: @color; }\na { .mix| }'
  ),
  cursorCase(
    'less_mixin_arg_complete',
    '.mixin(@color) { color: @color; }\na { .mixin(@color|); }'
  ),
  cursorCase(
    'less_mixin_parameter_value',
    '.m(@color, @size: 2px) { color: @| }'
  ),
  // wave131: LESS `@import` / `@import-once` string or url literals (the
  // `(less)` / `(css)` option list is parsed before the literal). Like CSS,
  // only the first literal is an `Import` child (no comma list), so a cursor
  // inside it (or in the `(option)` list / media preamble) yields an empty
  // list for the literal and the top-level list for the preamble.
  cursorCase('less_import_string_empty', '@import "|";'),
  cursorCase('less_import_string_prefix', '@import "fo|";'),
  cursorCase('less_import_string_end', '@import "foo"|;'),
  cursorCase('less_import_string_unclosed', '@import "|'),
  cursorCase('less_import_single_quote', "@import '|';"),
  cursorCase('less_import_option_empty', '@import (less) "|";'),
  cursorCase('less_import_option_prefix', '@import (css) "fo|";'),
  cursorCase('less_import_option_cursor', '@import (les|) "a";'),
  cursorCase('less_import_media_prefix', '@import "a" scr|;'),
  cursorCase('less_import_no_literal', '@import |;'),
  cursorCase('less_import_url_quoted', '@import url("|");'),
  cursorCase('less_import_url_unquoted', '@import url(|);'),
  cursorCase('less_import_once_string_empty', '@import-once "|";'),
  cursorCase('less_import_once_string_end', '@import-once "foo"|;'),
  cursorCase('less_import_once_url', '@import-once url("|");'),
  cursorCase('less_import_multi_second_prefix', '@import "a", "fo|";'),
  // wave131: LESS `@{...}` interpolation embedded in a selector identifier
  // (`.prefix-@{x}`, `@{x}`). Upstream parses it as `SelectorInterpolation`
  // (a plain `Node`, not `Interpolation`), so completion falls through to
  // `getCompletionsForSelector`: the replace range is the whole class /
  // selector-name node (`.prefix-@{x}` / `@{x}`), not a variable proposal.
  cursorCase('less_interp_ident_selector_prefix_empty', '@x: foo; .prefix-@{|} { color: red; }'),
  cursorCase('less_interp_ident_selector_prefix_complete', '@x: foo; .prefix-@{x|} { color: red; }'),
  cursorCase('less_interp_ident_selector_bare_empty', '@x: foo; @{|} { color: red; }'),
  cursorCase('less_interp_ident_selector_bare_complete', '@x: foo; @{x|} { color: red; }'),
  // wave133: LESS `@{...}` in declaration values. Upstream's expression parser
  // does not accept a bare `@{...}`, so `width: foo-@{x}` ends the declaration
  // value at `foo-` (`width: @{x}` leaves the value missing) and the missing
  // semicolon recovery skips the interpolation up to the next `;` / `}`.
  // Completion inside the interpolation therefore falls through to
  // `getCompletionsForDeclarations` -> `getCompletionsForDeclarationValue` for
  // the preceding declaration: the `width` value list (`83` items: `auto`,
  // `fit-content`, ... `var()`) with the current word (`x`, or zero-width
  // between `{` and `}`) as the replace range — not the property list.
  // Upstream's recovery closes the declaration block at the interpolation's
  // `}` when there is no `;` before it, so a cursor after `@{x}` (before the
  // outer `}`) is past the block and yields the top-level list.
  cursorCase('less_interp_ident_value_empty', '@x: foo; a { width: foo-@{|} }'),
  cursorCase('less_interp_ident_value_complete', '@x: foo; a { width: foo-@{x|} }'),
  cursorCase('less_interp_value_named_empty', '@x: foo; a { width: @{|} }'),
  cursorCase('less_interp_value_named_complete', '@x: foo; a { width: @{x|} }'),
  cursorCase('less_interp_ident_value_after', '@x: foo; a { width: foo-@{x} |}'),
  // wave134: LESS `${...}` ("property reference" interpolation syntax)
  // behaves exactly like `@{...}` in declaration values: the expression
  // parser stops before `$`/`@`, the missing-semicolon recovery skips the
  // interpolation to the next `;`/`}` and the cursor inside it completes the
  // preceding declaration's value list (`83` items) — and the top-level list
  // after the interpolation's `}` when there is no `;` before it.
  cursorCase('less_dollar_interp_value_ident_empty', '@x: foo; a { width: foo-${|} }'),
  cursorCase('less_dollar_interp_value_ident_complete', '@x: foo; a { width: foo-${x|} }'),
  cursorCase('less_dollar_interp_value_named_empty', '@x: foo; a { width: ${|} }'),
  cursorCase('less_dollar_interp_value_named_complete', '@x: foo; a { width: ${x|} }'),
  cursorCase('less_dollar_interp_value_after', '@x: foo; a { width: foo-${x} |}'),
  // wave134: variable-declaration value interpolation (`@y: foo-${x}` /
  // `@y: ${x}`). Upstream `_parseVariableDeclaration` accepts the `foo-`
  // value then the declarations loop's missing-semicolon recovery skips the
  // interpolation, so a cursor inside `${...}` is in a Ruleset selector
  // (`${x}` parsed as selector interpolation) and yields the selector list
  // (`356` items, `:active` first, replacing the current word `x` with the
  // `foo-${x}` whole-selector range). A bare `${x}` value fails `_parseExpr`
  // with `css-varvalueexpected` and the `resync([], [])` quirk consumes to
  // EOF, so completion falls through to an empty list (`0` items) with the
  // current word as the replace range. Inside a rule body the parser consumes
  // to EOF at the failed variable declaration and those positions yield `0`
  // items too.
  cursorCase('less_dollar_interp_var_decl_ident_empty', '@x: foo; @y: foo-${|} ;'),
  cursorCase('less_dollar_interp_var_decl_ident_complete', '@x: foo; @y: foo-${x|} ;'),
  cursorCase('less_dollar_interp_var_decl_bare_empty', '@x: foo; @y: ${|} ;'),
  cursorCase('less_dollar_interp_var_decl_bare_complete', '@x: foo; @y: ${x|} ;'),
  cursorCase('less_dollar_interp_var_decl_top_bare', '@x: ${foo|};'),
  cursorCase('less_dollar_interp_var_decl_top_ident', '@x: foo-${bar|};'),
  cursorCase('less_dollar_interp_var_decl_ident_after', '@x: foo; @y: foo-${x} |;'),
  cursorCase('less_dollar_interp_var_decl_bare_after', '@x: foo; @y: ${x} |;'),
  cursorCase('less_dollar_interp_nested_var_decl_ident_complete', '@x: foo; a { @y: foo-${x|} ; }'),
  cursorCase('less_dollar_interp_nested_var_decl_bare_complete', '@x: foo; a { @y: ${x|} ; }'),
  // wave134: LESS `//` line comments (same scanner/completion behaviour as
  // SCSS): skipped for parsing, whitespace-like for completion after the
  // comment line, a value-list cursor before a hanging `//` comment, and the
  // top-level list after a top-level line comment.
  cursorCase('less_line_comment_block_prefix_after', 'a {\n  // comment\n  col|\n}'),
  cursorCase('less_line_comment_value_before', 'a { color: | // c\n}'),
  cursorCase('less_line_comment_top_after', '// comment\n|'),
];

const HOVER_CASES = [
  // name, text, [line, column]
  ['property_text', 'a {\n  color: red;\n}\n', [2, 3]],
  ['property_value', 'a {\n  color: red;\n}\n', [2, 11]],
  ['property_important', 'a {\n  color: red !important;\n}\n', [2, 3]],
  ['property_unknown', 'a {\n  colr: red;\n}\n', [2, 3]],
  ['property_uppercase', 'a {\n  COLOR: red;\n}\n', [2, 3]],
  ['declaration_function_value', 'a {\n  color: rgb(1, 2, 3);\n}\n', [2, 12]],
  ['at_rule_counter_style', '@counter-style foo {}\n', [1, 3]],
  ['at_rule_font_feature_values', '@font-feature-values foo {}\n', [1, 3]],
  ['at_rule_unknown', '@foo {}\n', [1, 3]],
  ['at_rule_media_null', '@media screen {}\n', [1, 3]],
  ['selector_tag', 'a {}\n', [1, 2]],
  ['selector_class', '.foo {}\n', [1, 3]],
  ['selector_id', '#bar {}\n', [1, 3]],
  ['selector_compound', 'a.foo#bar {}\n', [1, 4]],
  ['selector_attribute', 'a[href="x"] {}\n', [1, 4]],
  ['selector_attribute_contains', 'a[href*="x"] {}\n', [1, 4]],
  ['selector_pseudo', 'a:hover {}\n', [1, 4]],
  ['selector_pseudo_element', 'a::before {}\n', [1, 4]],
  ['selector_descendant', 'a b {}\n', [1, 2]],
  ['selector_child', 'a > b {}\n', [1, 2]],
  ['selector_sibling', 'a + b {}\n', [1, 2]],
  ['selector_general_sibling', 'a ~ b {}\n', [1, 2]],
  ['selector_list', 'a, b {}\n', [1, 4]],
  ['selector_combinators_compound', '.a.b > .c + #d ~ e {}\n', [1, 3]],
  ['selector_nested_compound', 'a { &.foo { color: red; } }\n', [1, 6]],
  ['selector_nested_pseudo', 'a { &:hover { color: red; } }\n', [1, 6]],
  ['selector_nested_child', 'a { & > b { color: red; } }\n', [1, 7]],
  ['selector_nested_parent_then_ampersand', 'a { .b & { color: red; } }\n', [1, 7]],
  ['selector_nested_deep', 'a { b { & c { color: red; } } }\n', [1, 12]],
  ['selector_nested_parent_list', 'a, b { & c { color: red; } }\n', [1, 10]],
  ['selector_in_media', '@media screen {\n  .foo { color: red; }\n}\n', [2, 4]],
  ['selector_in_media_query', '@media screen and (min-width: 10px) {\n  .a { color: red; }\n}\n', [2, 3]],
  ['empty_declaration_null', 'a {\n  \n}\n', [2, 3]],
  ['keyframes_selector_null', '@keyframes x {\n  from { opacity: 0; }\n}\n', [2, 2]],
];


function completionDocumentationToJson(documentation) {
  if (documentation === undefined) return undefined;
  if (typeof documentation === 'string') return documentation;
  return { kind: documentation.kind, value: documentation.value };
}

function completionItemToJson(item, docsMode, docSamples) {
  const out = {
    label: item.label,
    kind: item.kind,
  };
  // SCSS at-directive items (`scssAtDirectives`) carry no textEdit upstream;
  // keep the key absent for them (all CSS items have one).
  if (item.textEdit !== undefined) {
    out.textEdit = {
      range: rangeFromLsp(item.textEdit.range),
      newText: item.textEdit.newText,
    };
  }
  if (item.insertText !== undefined) out.insertText = item.insertText;
  if (item.insertTextFormat !== undefined) {
    out.insertTextFormat = item.insertTextFormat;
  }
  if (item.sortText !== undefined) out.sortText = item.sortText;
  if (item.detail !== undefined) out.detail = item.detail;
  if (item.command !== undefined) {
    out.command = { title: item.command.title, command: item.command.command };
  }
  if (item.tags !== undefined) {
    out.tags = item.tags.map((tag) => (tag === 1 ? 'deprecated' : tag));
  }
  const documentation = completionDocumentationToJson(item.documentation);
  if (documentation !== undefined) {
    const sampled =
      docsMode === 'all' ||
      (docsMode === 'sample' && docSamples.includes(item.label));
    if (sampled) out.documentation = documentation;
  }
  return out;
}

function captureCompletionSection(cases, languageId, docSamples) {
  const result = [];
  const samples = [];
  const seenSamples = new Set();
  // One language service per section (= one Monaco CSS worker instance).
  // `SCSSCompletion`'s constructor runs `addReferencesToDocumentation` on the
  // shared `scssModuleLoaders` / `scssModuleBuiltIns` arrays, appending the
  // `[Sass documentation](…)` link to the same documentation object every
  // time a service is created. Creating a service per case would therefore
  // leak that mutation into later cases (module docs with 2, 3, … links);
  // reusing one service keeps each module item's documentation at the single
  // link the worker actually starts with. Existing outputs are unchanged
  // (`scss_top_level_empty` was already the first SCSS case).
  const service = createLanguageService(languageId);
  for (const [name, text, [line, column], options] of cases) {
    const doc = createDocument(text, languageId);
    const stylesheet = service.parseStylesheet(doc);
    const list = service.doComplete(
      doc,
      { line: line - 1, character: column - 1 },
      stylesheet,
      COMPLETION_OPTIONS
    );
    const docsMode = (options && options.docs) || 'sample';
    const items = list.items.map((item) =>
      completionItemToJson(item, docsMode, docSamples)
    );
    result.push({
      name,
      text,
      position: [line, column],
      isIncomplete: list.isIncomplete === true,
      itemDefaults: {
        editRange: rangeFromLsp(list.itemDefaults.editRange),
      },
      items,
    });
    for (const item of list.items) {
      const documentation = completionDocumentationToJson(item.documentation);
      if (
        documentation !== undefined &&
        docSamples.includes(item.label)
      ) {
        const sample = { case: name, label: item.label, documentation };
        const key = JSON.stringify(sample);
        if (!seenSamples.has(key)) {
          seenSamples.add(key);
          samples.push(sample);
        }
      }
    }
  }
  return { cases: result, documentationSamples: samples };
}

function captureCompletion() {
  return captureCompletionSection(
    COMPLETION_CASES,
    'css',
    COMPLETION_DOC_SAMPLES
  );
}

function captureScssCompletion() {
  return captureCompletionSection(
    SCSS_COMPLETION_CASES,
    'scss',
    SCSS_COMPLETION_DOC_SAMPLES
  );
}

function captureScssCompletionThrows() {
  const service = createLanguageService('scss');
  const result = [];
  for (const [name, marked] of SCSS_COMPLETION_THROWS_CASES) {
    const index = marked.indexOf('|');
    const text = marked.slice(0, index) + marked.slice(index + 1);
    const before = marked.slice(0, index);
    const line = before.split('\n').length;
    const column = index - before.lastIndexOf('\n');
    const doc = createDocument(text, 'scss');
    const stylesheet = service.parseStylesheet(doc);
    try {
      service.doComplete(
        doc,
        { line: line - 1, character: column - 1 },
        stylesheet,
        COMPLETION_OPTIONS
      );
      result.push({ name, text, position: [line, column], threw: false });
    } catch (err) {
      result.push({
        name,
        text,
        position: [line, column],
        threw: true,
        error: String((err && err.message) || err).split('\n')[0],
      });
    }
  }
  return result;
}

function captureLessCompletion() {
  return captureCompletionSection(
    LESS_COMPLETION_CASES,
    'less',
    LESS_COMPLETION_DOC_SAMPLES
  );
}

function hoverContentsToJson(contents) {
  if (Array.isArray(contents)) {
    return contents.map((entry) =>
      typeof entry === 'string'
        ? entry
        : { language: entry.language, value: entry.value }
    );
  }
  if (typeof contents === 'string') return contents;
  return { kind: contents.kind, value: contents.value };
}

function captureHover() {
  const result = [];
  for (const [name, text, [line, column]] of HOVER_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    const hover = service.doHover(doc, { line: line - 1, character: column - 1 }, stylesheet);
    result.push({
      name,
      text,
      position: [line, column],
      hover: hover
        ? {
            contents: hoverContentsToJson(hover.contents),
            range: rangeFromLsp(hover.range),
          }
        : null,
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Navigation cases (definition / references / highlights / rename).
// ---------------------------------------------------------------------------
//
// Each fixture captures one entry per 1-based position (every column of every
// line): go-to-definition range, document highlights with upstream kinds,
// references, `prepareRename` range and the `doRename` edits for the literal
// replacement RENAME_TO. Constructs the Dart port approximates (custom
// property sets, grid-line names, unicode ranges) are intentionally absent so
// every captured case is directly comparable.
const RENAME_TO = 'renamedName';

const NAVIGATION_CASES = [
  ['basic', 'a { color: red; }\nb { color: blue; }'],
  ['selectors', '.foo { color: red; }\n.foo { color: blue; }\nbar { color: green; }\n.foo.bar { color: pink; }'],
  ['tag_same_class', 'foo { color: red; }\n.foo { color: blue; }'],
  ['custom_prop', ':root { --main: #fff; --x: 1px; }\na { color: var(--main, red); width: var(--x); }'],
  ['keyframes', '@keyframes fade { from { opacity: 0; } 50% { opacity: .5; } }\na { animation: fade 1s; animation-name: fade; }'],
  ['compound', 'a.foo:hover { color: red; }\na.foo:hover { color: blue; }'],
  ['multi_compound', 'a .foo { color: red; }\n.foo { color: blue; }'],
  ['id_selector', '#bar { color: red; }\n#bar { color: blue; }\nabc #bar { color: green; }'],
  ['values', 'a { border: 1px solid #abc; width: calc(100% - 10px); content: "x" "y"; background: url(#x) no-repeat; transform: rotate(-45deg); color: red !important; }'],
  ['props', 'a { COLOR: red; color: blue; }\nb { color: red; }'],
  ['unknown_at', '@foo { color: red; }\n@foo {}'],
  ['media', '@media screen and (min-width: 1px) { .a { color: red; } }\n.a { color: blue; }'],
  ['supports', '@supports (display: grid) { .b { display: grid; } }\n.b { display: grid; }'],
  ['nested', 'a { & .b { color: red; } &:hover { color: blue; } > c { color: green; } b { c: d } }'],
  ['pseudo', ':not(.a, .b):nth-child(2n + 1) { color: red; }\n.a { color: blue; }'],
  ['attrs', 'a[href="x"]:hover > .b, #c::before { color: red; }\n.c { color: blue; } #c { color: green; }'],
  ['emoji', 'a { content: "😀"; color: #fff; }\n.😀 { color: red; }'],
  ['crlf', 'a {\r\n  color: #ffffff;\r\n  colr: red;\r\n}\r\n.b { color: blue; }'],
  ['imports', '@import url("a.css");\n@import "b.css";\na { color: red; }'],
  ['page', '@page :first { margin: 1cm; }\na { margin: 1cm; }'],
  ['layer', '@layer utilities { .x { color: red; } }\n.x { color: blue; }'],
  ['multi_rules', 'a, b { color: red; }\na { color: blue; }\nb { color: green; }'],
  ['numbers', 'a { width: 10px; margin: 10px; height: 2px; top: 10px; }'],
  ['strings', 'a { content: "x"; }\nb { content: "x"; }\nc { content: "y"; }'],
  ['comment', '/* c */ a { color: red; }\n/* between */\nb { color: blue; }'],
  ['malformed', 'a { color: red;\nb { color: blue; }'],
  ['fontface', '@font-face { font-family: "D"; src: url(d.woff2); }\n.d { font-family: "D"; }'],
  ['container', '@container (min-width: 10px) { .y { color: blue; } }\n.y { color: red; }'],
  ['supports_not', '@supports not (display: grid) { .b { display: grid; } }\n@supports (display: grid) and (not (color: red)) { .c { display: grid; } }'],
  ['media_range', '@media (color) and (min-width: 1px), screen { a { color: red; } }\n@media (400px <= width <= 700px) { b { color: blue; } }'],
  ['media_nested', '@media screen { @supports (display: grid) { .grid { display: grid; } } }'],
  ['pseudo_elements', 'a::before { content: "x"; }\n::selection { color: red; }\na { color: red; }'],
  ['attrs_variants', 'a[x=y] { color: red; }\na[x~="y"] { color: blue; }\na[x|=y] { color: green; }'],
  ['escaped', 'a { font-family: "Helvetica Neue", sans-serif; grid-area: 1 / 2; font: 12px/1.5 serif; }'],
  ['vendor', 'a { -webkit-transform: rotate(1deg); transform: rotate(1deg); }'],
  ['important', 'a { color: red !important; }'],
  ['empty_rules', 'a {}\nb { color: red; }\n'],
  ['keyframes_pct', '@keyframes x { 0%, 100% { left: 0; } 50% { left: 10px; } }'],
  ['case_props', 'a { color: red; Color: blue; COLOR: green; }'],
  ['whitespace', '  a  {  color  :  red  ;  }  \n  .b  {  color  :  blue  ;  }  '],
  ['comments_positions', 'a /* mid */ { color: red; }\n/* c */ .b { color: blue; }'],
  ['multi_at', '@media screen { a { color: red; } }\n@font-face { src: url(x); }\n@keyframes k { from { top: 0; } }\n.foo { color: blue; }'],
  ['deep_nest', 'a { b { & c { color: red; } } }\na b { color: blue; }'],
  ['at_rules_mixed', '@import url("a.css");\n@namespace svg url(http://www.w3.org/2000/svg);\n@layer base, components;\na { color: red; }'],
  ['viewport', '@viewport { width: device-width; }\n.x { width: device-width; }'],
  ['prop_rule', '@property --x { syntax: "<number>"; inherits: false; }'],
  ['empty', ''],
  ['blank', '   '],
];

function allPositions(text) {
  const positions = [];
  const lines = text.split('\n');
  for (let line = 0; line < lines.length; line++) {
    const content = lines[line].endsWith('\r')
      ? lines[line].slice(0, -1)
      : lines[line];
    for (let column = 1; column <= content.length; column++) {
      positions.push([line + 1, column]);
    }
  }
  return positions;
}

function captureNavigation() {
  const result = [];
  for (const [name, text] of NAVIGATION_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    const positions = allPositions(text);
    const cases = [];
    for (const [line, column] of positions) {
      const position = { line: line - 1, character: column - 1 };
      const definition = service.findDefinition(doc, position, stylesheet);
      const highlights = service.findDocumentHighlights(doc, position, stylesheet);
      const references = service.findReferences(doc, position, stylesheet);
      const prepare = service.prepareRename(doc, position, stylesheet);
      const rename = service.doRename(doc, position, RENAME_TO, stylesheet);
      cases.push({
        position: [line, column],
        definition: definition ? rangeFromLsp(definition.range) : null,
        highlights: highlights.map((h) => ({
          range: rangeFromLsp(h.range),
          kind: h.kind,
        })),
        references: references.map((r) => rangeFromLsp(r.range)),
        prepareRename: prepare ? rangeFromLsp(prepare) : null,
        rename: (rename.changes[doc.uri] || []).map((e) => ({
          range: rangeFromLsp(e.range),
          newText: e.newText,
        })),
      });
    }
    result.push({ name, text, positions, cases });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------
function captureValidation() {
  const result = [];
  for (const [name, text] of VALIDATION_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    const diagnostics = service.doValidation(doc, stylesheet);
    result.push({
      name,
      text,
      diagnostics: diagnostics.map((d) => ({
        range: rangeFromLsp(d.range),
        severity: severityName(d.severity),
        message: d.message,
        code: d.code,
        source: d.source ?? null,
      })),
    });
  }
  return result;
}

function captureFormatting() {
  const result = [];
  for (const [name, text, overrides] of FORMATTING_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const options = { ...FORMAT_DEFAULTS, ...overrides };
    const edits = service.format(doc, undefined, options);
    result.push({
      name,
      text,
      options: cleanOptions(options),
      edits: edits.map((e) => ({
        range: rangeFromLsp(e.range),
        newText: e.newText,
      })),
    });
  }
  return result;
}

function captureRangeFormatting() {
  const result = [];
  for (const [name, text, range, overrides] of RANGE_FORMATTING_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const options = { ...FORMAT_DEFAULTS, ...overrides };
    const lspRange = {
      start: { line: range[0] - 1, character: range[1] - 1 },
      end: { line: range[2] - 1, character: range[3] - 1 },
    };
    const edits = service.format(doc, lspRange, options);
    result.push({
      name,
      text,
      range,
      options: cleanOptions(options),
      edits: edits.map((e) => ({
        range: rangeFromLsp(e.range),
        newText: e.newText,
      })),
    });
  }
  return result;
}

function cleanOptions(options) {
  const out = {};
  for (const [key, value] of Object.entries(options)) {
    if (value !== undefined) out[key] = value;
  }
  return out;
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

function captureSymbols() {
  const result = [];
  for (const [name, text] of SYMBOL_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    result.push({
      name,
      text,
      hierarchical: service.findDocumentSymbols2(doc, stylesheet).map(symbolToJson),
      flat: service.findDocumentSymbols(doc, stylesheet).map(symbolToJson),
    });
  }
  return result;
}

function captureFolding() {
  const result = [];
  for (const [name, text, rangeLimit] of FOLDING_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const ranges = service.getFoldingRanges(
      doc,
      rangeLimit == null ? undefined : { rangeLimit }
    );
    result.push({
      name,
      text,
      rangeLimit: rangeLimit ?? null,
      ranges: ranges.map((r) => ({
        startLine: r.startLine + 1,
        endLine: r.endLine + 1,
        kind: r.kind ?? null,
      })),
    });
  }
  return result;
}

function captureSelection() {
  const result = [];
  for (const [name, text, positions] of SELECTION_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    const lspPositions = positions.map(([line, column]) => ({
      line: line - 1,
      character: column - 1,
    }));
    const ranges = service.getSelectionRanges(doc, lspPositions, stylesheet);
    result.push({
      name,
      text,
      positions,
      chains: ranges.map((range) => {
        const chain = [];
        let current = range;
        while (current) {
          chain.push(rangeFromLsp(current.range));
          current = current.parent;
        }
        return chain;
      }),
    });
  }
  return result;
}

function captureColors() {
  const result = [];
  for (const [name, text] of COLOR_CASES) {
    const service = createService();
    const doc = createDocument(text);
    const stylesheet = service.parseStylesheet(doc);
    const colors = service.findDocumentColors(doc, stylesheet);
    result.push({
      name,
      text,
      colors: colors.map((c) => ({
        range: rangeFromLsp(c.range),
        color: {
          red: c.color.red,
          green: c.color.green,
          blue: c.color.blue,
          alpha: c.color.alpha,
        },
        presentations: service
          .getColorPresentations(doc, stylesheet, c.color, c.range)
          .map((p) => ({
            label: p.label,
            textEdit: p.textEdit
              ? {
                  range: rangeFromLsp(p.textEdit.range),
                  newText: p.textEdit.newText,
                }
              : null,
          })),
      })),
    });
  }
  return result;
}

const reference = {
  meta: {
    schema: 'monaco-css-language-reference/v3',
    capturedWith:
      `vscode-css-languageservice@${cssServicePkg.version} (from monaco-editor ${checkoutPkg.version} node_modules)`,
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    monacoCommit: '85549d05',
    cssLanguageServiceVersion: cssServicePkg.version,
    scssLessServices:
      'SCSS/LESS sections captured with getSCSSLanguageService/getLESSLanguageService, configured like Monaco CSSWorker (languageId scss/less)',
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
    captureScript: 'test/monaco/languages/css/tools/capture_upstream.mjs',
    notes: [
      'Reference sections: validation, formatting, rangeFormatting, symbols, folding, selection, colors, completion (cases + documentationSamples), scssCompletion (+ scssCompletionThrows for upstream calls that throw), lessCompletion and hover.',
      'scssCompletion / lessCompletion capture doComplete under getSCSSLanguageService / getLESSLanguageService (Monaco CSSWorker languageId scss/less): getTermProposals built-in and color/selector functions (SCSS sortText z snippets with escaped \\$name tabs; LESS name($0)), scope-aware $name/@name variable proposals (inner scopes shadow outer; mixin/function parameters carry an `argument from \'<name>\'` detail), `#{}`/`@{}` interpolation in values/selectors/properties, `@include`/`.mixin()` reference proposals (makeTermProposal, sortText y), @function declaration symbols, SCSS extends rule symbols, and the SCSS/LESS property/top-level/selector lists (SCSS scssAtDirectives, scssModuleLoaders, selector functions; LESS selector completions). SCSS at-directive items omit textEdit upstream.',
      'wave130 adds: SCSS @for/@each loop bindings (ScopeBuilder NodeType.For/Each adds the loop variables to the body Declarations scope, no value/documentation; inner scopes shadow, nested loops chain, not visible after the loop); SCSS @use/@forward string-literal import paths (isImportPathParent -> getCompletionForImportPath over scssModuleBuiltIns: seven sass:* modules, kind module, single-quoted textEdit over the literal range including quotes); SCSS @include ... using (...) / { ... } content blocks (using parameters are FunctionParameter symbols in the block Declarations scope, no argument-from detail; @content($|) / @content(#{$|}) yield no items). No module-member/namespace completion exists upstream 6.2.14: `@use "sass:math"; a { width: math.| }` yields the plain declaration value list.',
      'wave131 adds: CSS/SCSS/LESS `@import "..."` string-literal and `@import url(...)` URI-literal paths. Upstream isImportPathParent(Import) dispatches getCompletionForImportPath / getCompletionForUriLiteralValue, which only call completion participants; Monaco\'s CSS worker registers none, so a cursor inside the literal yields an empty list (there is no built-in file/path completion). `@import |;` and the media/supports preamble yield the top-level list. CSS/LESS parse only the first literal (no comma list); SCSS parses comma-separated literals, so its second string is also empty while `@import "a", |;` is top-level. Also SCSS `@include module.mixin`: the module identifier is dropped from the completion proposals (only in-scope Mixin symbols are proposed, replacing the current word including `m.`); `m.|` finishes with css-identifierexpected and still proposes, whitespace around the dot disables the module accessor. Also interpolation embedded in arbitrary identifiers (`foo-#{$x}`) in SCSS value/selector/property positions, LESS selector identifiers with embedded interpolation (`.prefix-@{x}`, `@{x}`: selector list with the whole selector-name replace range, not variable proposals), `%placeholder` rule symbols proposed by `@extend` with current-word replace ranges, and `%ph|` selector position yielding the normal selector list. `scssCompletionThrows` records the two upstream calls that throw TypeError (func.getIdentifier is not a function): `@content($x|)` and `@content(1|)`. Wave151 closes the port\'s documented empty-list deviation: `CssCompletion.complete` throws `CssCompletionException` with that same message at exactly the FunctionArgument `[start, end]` offsets (end inclusive, matching `getNodeAtOffset`), leaving empty argument lists / empty slots / offsets outside arguments as non-throwing empty lists and reproducing upstream\'s early returns inside nested functions/interpolations; wave154 ports the non-throwing inside-argument completion by visiting the captured argument subtrees in the completion node path: interpolation variables at `#{...}` offsets past the opener and `var()` custom properties in the first argument of a content-argument `var()` are proposed (`css_scss_less_wave154_completion_test.dart`).',
      'wave133 adds: LESS `@{...}` in declaration values. `width: foo-@{x|}` (and the empty `foo-@{|}`) is a declaration whose value ends at `foo-` (upstream `_parseExpr` cannot parse a bare `@{...}`) followed by the declaration-block missing-semicolon resync, which skips the interpolation up to the next `;` / `}`. The cursor inside `@{...}` therefore lies in the enclosing `Declarations` node after the `width` declaration: `getCompletionsForDeclarations` picks that declaration and proposes the `width` value list (`83` items, current word `x` / zero-width as the replace range), not the property list. A bare `width: @{x|}` has a value-less declaration (`css-propertyvalueexpected`) and yields the same value list; with no `;` before `}` the interpolations closing brace closes the block, so `width: foo-@{x} |` is after the block and yields the top-level list (`374` items). SCSS `@content(...)` empty argument lists (`@content(|)`, `@content()|`, `@content( | )`, empty positional slots in `@content(|, 1)` / `@content(1, |)`) yield no items upstream with no throw; only a complete variable/literal argument throws, as recorded in `scssCompletionThrows`.',
      'wave134 adds: LESS `${...}` interpolation (the "property reference" spelling) in declaration and variable-declaration values. In a declaration value `width: foo-${x|}` / `width: ${x|}` it matches `@{...}`: the expression ends before the interpolation, the missing-semicolon recovery skips it (`css-semicolonexpected` at the opener, upstream marker order after the Stylesheet stray-`}` `css-ruleorselectorexpected`), the cursor inside proposes the `width` value list (`83` items; the top-level list after the interpolation when no `;` precedes the outer `}`). In a variable declaration `@y: foo-${x|}` the leftover `${...}` is parsed as a selector interpolation (`css-semicolonexpected` at `$` + `css-lcurlyexpected` at the trailing `;`), so a cursor inside yields the Ruleset selector list (`356` items, replacing the whole `foo-${x}` selector with the whole-selector range; itemDefaults uses the current word `x`). A bare `@y: ${x|}` variable value fails `_parseExpr` with `css-varvalueexpected` and upstream `finish(node, error, [], [])` runs `resync([], [])` to EOF, so completion yields `0` items (also inside a rule body, with `css-semicolonexpected` at EOF preceding `css-varvalueexpected` when nested). Also SCSS/LESS `//` line-comment completion: a cursor on the line after a comment completes the enclosing declarations/selector list, a value cursor before a hanging `//` comment proposes the value list, a cursor inside a trailing comment falls back to the property/top-level list, and a top-level `//` comment leaves the top-level list (`374` LESS / `396` SCSS items) — line comments are whitespace-like for completion, matching upstream.',
      'Every completion section uses one language service instance (one Monaco CSS worker). SCSSCompletion\'s constructor runs addReferencesToDocumentation on the shared scssModuleLoaders / scssModuleBuiltIns arrays, appending one more `[Sass documentation](url)` link per service construction; creating one service per case would leak that mutation into later cases (2, 3, ... links). One service per section keeps every module item at the single link the worker starts with (existing outputs are unchanged: scss_top_level_empty was already the first SCSS case).',
      'Validation uses Monaco cssDefaults.options.lint; diagnostic codes are upstream string codes (css-rcurlyexpected, emptyRules, ...).',
      'Formatting uses Monaco cssDefaults.options.format plus tabSize=2/insertSpaces=true unless the case overrides them.',
      'Hierarchical symbols come from findDocumentSymbols2; flat symbols from findDocumentSymbols (what the CSS worker returns).',
      'Folding range lines are 1-based inclusive; kinds are comment/region or null.',
      'Selection chains are innermost-to-outermost 1-based ranges.',
      'Colors include source range, 0..1 RGBA channels and upstream getColorPresentations output.',
      'Lexical extensions (unclosed comment/string), missing-semicolon diagnostics and invalid-value diagnostics are intentionally not in this upstream reference; Dart tests cover them with documented expectations.',
      'Completion uses Monaco default document settings (triggerPropertyValueCompletion and completePropertyWithSemicolon enabled); items carry upstream kind/insertTextFormat/sortText/tags/command values and all coordinates are 1-based.',
      'Completion documentation is captured in full for the canonical property_empty_block case and as COMPLETION_DOC_SAMPLES entries elsewhere (the documentationSamples section records those sample items).',
      'Completion cases named var_* capture CSS custom-property proposals from getVariableProposals (declaration values, var(--name) + sortText z) and getVariableProposalsForCSSVarFunction (var() first argument, bare --name with current-word textEdit), including ordering, deduplication, documentation limiting, color kinds and applicability boundaries.',
      'Completion cases named supports_* capture @supports condition completion from getCompletionsForSupports/getCompletionsForSupportsCondition: property proposals with a null declaration inside `( ... )`, declaration property vs value completion, and={and,or} chains, `not` negation, nested parenthesized groups (upstream parses but does not attach nested conditions, so an offset inside them still proposes properties from the outer group), declaration values inside conditions (including var() proposals), block bodies and after-condition boundaries.',
      'Completion cases named media_* capture that vscode-css-languageservice 6.2.14 has no media-feature completion: offsets inside @media preludes (`@media (|)`, `@media (min-|)`, `@media screen and (|)`, feature values/range syntax) fall through to the top-level at-rule/selector list, while block bodies complete declarations as usual and a nested @media inside an enclosing block yields an empty list.',
      'Hover contents are either {kind,value} markdown objects or MarkedString arrays ({language,value} entries and plain strings) exactly as upstream returns them.',
      'Navigation cases capture findDefinition, findDocumentHighlights (with upstream DocumentHighlightKind numbers), findReferences, prepareRename and doRename for the literal replacement RENAME_TO at every 1-based column of every line of each fixture.',
      'Navigation references are the highlight ranges (upstream derives them from findDocumentHighlights), so the declaring occurrence is always included.',
      "wave158 adds 7 SCSS custom-property declaration value cases: `--name: value;` is a `CustomPropertyDeclaration` (not `Declaration`), so an `Expression` value takes `getCompletionsForExpression` -> `expression.findParent(NodeType.Declaration) === null` -> `getTermProposals(undefined, null)` only (42 built-in functions; no `--a` variable, value collection or property list) for every offset inside the expression, including `#fff`, `10px` and `1 + 2`; the `;`/EOF termination is what keeps the value an `Expression`. Without a semicolon before the block `}`, `_parseCustomPropertyDeclaration` falls back to `_parseCustomPropertyValue` (plain `Node` child, no `value`, symbol value `''`): the declaration-value completion runs instead — `--a` as `kind: 6` Variable with `documentation: ''` and the current-word range, other same-name declarations collected (`blue`, and a fallback declaration contributes nothing), 42 built-ins; `.x { font: { --a: red; } }` walks past the custom property to the enclosing `font` `Declaration` (78 items). One adjacent parser-shape quirk remains uncovered: the empty custom property `.x { --a: ; }` (port declaration ends at `:`, no recorded semicolon; offsets 8/11/12/13 differ).",
      'Navigation fixtures intentionally exclude constructs the Dart port approximates (custom-property sets, grid-line names, unicode ranges); those deviations are documented in lib/src/monaco/languages/css/css_navigation.dart.',
    ],
  },
  validation: captureValidation(),
  formatting: captureFormatting(),
  rangeFormatting: captureRangeFormatting(),
  symbols: captureSymbols(),
  folding: captureFolding(),
  selection: captureSelection(),
  colors: captureColors(),
  completion: captureCompletion(),
  scssCompletion: captureScssCompletion(),
  scssCompletionThrows: captureScssCompletionThrows(),
  lessCompletion: captureLessCompletion(),
  hover: captureHover(),
  navigation: captureNavigation(),
};

// The navigation section is large (one entry per position); keep it readable
// by writing one compact case per line while the rest stays pretty printed.
function serializeReference(value) {
  const entries = Object.entries(value).filter(([key]) => key !== 'navigation');
  const rest = Object.fromEntries(entries);
  const pretty = JSON.stringify(rest, null, 2);
  if (!value.navigation) {
    fs.writeFileSync(outFile, pretty + '\n');
    return;
  }
  const navigation = value.navigation
    .map((entry) => {
      const cases = entry.cases
        .map((item) => `        ${JSON.stringify(item)}`)
        .join(',\n');
      return [
        '    {',
        `      "name": ${JSON.stringify(entry.name)},`,
        `      "text": ${JSON.stringify(entry.text)},`,
        `      "positions": ${JSON.stringify(entry.positions)},`,
        '      "cases": [',
        cases,
        '      ]',
        '    }',
      ].join('\n');
    })
    .join(',\n');
  const merged = pretty.replace(/\n\}$/, '');
  const output = `${merged},\n  "navigation": [\n${navigation}\n  ]\n}\n`;
  fs.writeFileSync(outFile, output);
}

serializeReference(reference);
const counts = {
  validation: reference.validation.length,
  formatting: reference.formatting.length,
  rangeFormatting: reference.rangeFormatting.length,
  symbols: reference.symbols.length,
  folding: reference.folding.length,
  selection: reference.selection.length,
  colors: reference.colors.length,
  completion: reference.completion.cases.length,
  completionDocumentationSamples: reference.completion.documentationSamples.length,
  scssCompletion: reference.scssCompletion.cases.length,
  scssCompletionDocumentationSamples:
    reference.scssCompletion.documentationSamples.length,
  scssCompletionThrows: reference.scssCompletionThrows.length,
  lessCompletion: reference.lessCompletion.cases.length,
  lessCompletionDocumentationSamples:
    reference.lessCompletion.documentationSamples.length,
  hover: reference.hover.length,
  navigation: reference.navigation.length,
  navigationPositions: reference.navigation.reduce(
    (sum, entry) => sum + entry.cases.length,
    0
  ),
};
console.log(`wrote ${outFile}`, counts);
