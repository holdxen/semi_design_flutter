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
//   * document colors + color presentations.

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

function createService() {
  const service = ls.getCSSLanguageService({ useDefaultDataProvider: true });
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

function createDocument(text) {
  return TextDocument.create('file:///test.css', 'css', 1, text);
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
    schema: 'monaco-css-language-reference/v1',
    capturedWith:
      `vscode-css-languageservice@${cssServicePkg.version} (from monaco-editor ${checkoutPkg.version} node_modules)`,
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    monacoCommit: '85549d05',
    cssLanguageServiceVersion: cssServicePkg.version,
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
    captureScript: 'test/monaco/languages/css/tools/capture_upstream.mjs',
    notes: [
      'Validation uses Monaco cssDefaults.options.lint; diagnostic codes are upstream string codes (css-rcurlyexpected, emptyRules, ...).',
      'Formatting uses Monaco cssDefaults.options.format plus tabSize=2/insertSpaces=true unless the case overrides them.',
      'Hierarchical symbols come from findDocumentSymbols2; flat symbols from findDocumentSymbols (what the CSS worker returns).',
      'Folding range lines are 1-based inclusive; kinds are comment/region or null.',
      'Selection chains are innermost-to-outermost 1-based ranges.',
      'Colors include source range, 0..1 RGBA channels and upstream getColorPresentations output.',
      'Lexical extensions (unclosed comment/string), missing-semicolon diagnostics and invalid-value diagnostics are intentionally not in this upstream reference; Dart tests cover them with documented expectations.',
    ],
  },
  validation: captureValidation(),
  formatting: captureFormatting(),
  rangeFormatting: captureRangeFormatting(),
  symbols: captureSymbols(),
  folding: captureFolding(),
  selection: captureSelection(),
  colors: captureColors(),
};

fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
const counts = {
  validation: reference.validation.length,
  formatting: reference.formatting.length,
  rangeFormatting: reference.rangeFormatting.length,
  symbols: reference.symbols.length,
  folding: reference.folding.length,
  selection: reference.selection.length,
  colors: reference.colors.length,
};
console.log(`wrote ${outFile}`, counts);
