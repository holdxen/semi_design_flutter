#!/usr/bin/env node
// Captures the SCSS / LESS formatting oracle (wave153).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. `getCSSLanguageService`,
// `getSCSSLanguageService` and `getLESSLanguageService` all expose the very
// same `format` function (`services/cssFormatter.js` -> bundled
// `beautify-css.js`); formatting never consults the stylesheet AST, so the
// language-specific parsers do not matter. VS Code's css-language-features
// client registers the formatter for the whole `['css','scss','less']`
// document selector (`client/src/cssClient.ts`), and Monaco's CSS worker
// dispatches `format` to the language service selected by languageId
// (`cssWorker.ts`). SCSS / LESS formatting is therefore supported upstream
// with exactly the CSS formatting settings and beautifier.
//
// The wave153 fixtures pin the parts that are SCSS/LESS-specific in practice:
// `$variables`, `@variables`, `#{...}` / `@{...}` interpolation, nested rules,
// `@mixin`/`@include`, guards, `@at-root`, `//` line comments, detached
// rulesets and module statements, plus document and range formatting.
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_formatting.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_formatting.mjs
//
// All coordinates are 1-based. Dart never runs Node; every expectation is
// committed test data in
// `test/monaco/languages/css/reference/upstream_scss_less_formatting_reference.json`.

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
  'upstream_scss_less_formatting_reference.json'
);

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

function createService(languageId) {
  const options = { useDefaultDataProvider: true };
  if (languageId === 'scss') return ls.getSCSSLanguageService(options);
  if (languageId === 'less') return ls.getLESSLanguageService(options);
  return ls.getCSSLanguageService(options);
}

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function cleanOptions(options) {
  const out = {};
  for (const [key, value] of Object.entries(options)) {
    if (value !== undefined) out[key] = value;
  }
  return out;
}

// [name, language, text, overrides]
const FORMATTING_CASES = [
  [
    'scss_basic',
    'scss',
    '$primary:red;$gap: 8px;\n.a{color:$primary;margin:$gap;.b{padding:0}}',
    {},
  ],
  [
    'scss_nested_mixin',
    'scss',
    '@mixin card($pad: 4px){padding:$pad;.title{font-weight:bold}}\n.card{@include card(8px);&:hover{color:red}}',
    {},
  ],
  [
    'scss_interpolation',
    'scss',
    '$name: item;\n.#{$name}{#{$prop}: 1px;content:"hi #{$name}";}',
    {},
  ],
  [
    'scss_at_root_query',
    'scss',
    '.a{@at-root (without: media){.b{color:red}}@at-root .c{display:block}}',
    {},
  ],
  [
    'scss_control_flow',
    'scss',
    '@if $cond{.a{color:red}}@else{.b{color:blue}}\n@each $k,$v in $map{.#{$k}{color:$v}}',
    {},
  ],
  [
    'scss_use_forward',
    'scss',
    '@use "sass:math" as m with ($a: 1);\n@forward "theme" as t-*\n.a{width:m.$pi}',
    {},
  ],
  [
    'scss_line_comment',
    'scss',
    '// header\na {\n  // inside\n  color: red; // trailing\n}',
    {},
  ],
  [
    'scss_map_strings',
    'scss',
    '$map: (a: 1, b: "x  y; }");\n.a{font-family:"x  y";content:"a  b; c}"}',
    {},
  ],
  [
    'scss_blank_lines_preserve',
    'scss',
    '.a{color:red;\n\n\n  background:blue}\n\n\n.b{color:red}',
    {},
  ],
  [
    'scss_preserve_false',
    'scss',
    '.a{\n\n  color:red;\n}\n\n.b{color:red}',
    { preserveNewLines: false },
  ],
  [
    'scss_newline_selectors_false',
    'scss',
    '.a,.b{color:red}',
    { newlineBetweenSelectors: false },
  ],
  [
    'scss_brace_expand',
    'scss',
    '.a{color:red;.b{margin:0}}',
    { braceStyle: 'expand' },
  ],
  [
    'scss_tabs',
    'scss',
    '.a{color:red}',
    { insertSpaces: false },
  ],
  [
    'scss_insert_final_newline',
    'scss',
    '.a{color:red}',
    { insertFinalNewline: true },
  ],
  [
    'scss_crlf',
    'scss',
    '.a {\r\n  color: red;\r\n}\r\n',
    {},
  ],
  [
    'scss_whitespace_doc',
    'scss',
    '   \n\n',
    {},
  ],
  [
    'less_basic',
    'less',
    '@primary:red;@gap: 8px;\n.a{color:@primary;margin:@gap;.b{padding:0}}',
    {},
  ],
  [
    'less_mixin_guard',
    'less',
    '.mixin(@a) when (@a > 1) and (@a < 10){color:@a}\n.a{.mixin(5);&:hover{color:red}}',
    {},
  ],
  [
    'less_interpolation',
    'less',
    '@name: item;\n.@{name}{@{prop}: 1px;content:"hi @{name}";}',
    {},
  ],
  [
    'less_detached_nesting',
    'less',
    '@d:{color:red;};\n.a{@d();.b &{display:block}#ns > .mixin();}',
    {},
  ],
  [
    'less_line_comment',
    'less',
    '// header\na {\n  // inside\n  color: red; // trailing\n}',
    {},
  ],
  [
    'less_media_escape',
    'less',
    '@min768: ~"(min-width: 768px)";\n@media @min768{.a{color:red}}',
    {},
  ],
  [
    'less_blank_lines_preserve',
    'less',
    '.a{color:red;\n\n\n  background:blue}\n\n\n.b{color:red}',
    {},
  ],
  [
    'less_brace_expand',
    'less',
    '.a{color:red;.b{margin:0}}',
    { braceStyle: 'expand' },
  ],
  [
    'less_newline_rules_false',
    'less',
    '.a{color:red}.b{color:blue}',
    { newlineBetweenRules: false },
  ],
  [
    'less_whitespace_doc',
    'less',
    '   \n\n',
    {},
  ],
];

// [name, language, text, range, overrides]
const RANGE_FORMATTING_CASES = [
  [
    'scss_within_rule',
    'scss',
    '.a {\n  color: $primary;\n  background: blue;\n}\n',
    [2, 3, 2, 20],
    {},
  ],
  [
    'scss_whole_rule',
    'scss',
    '.a {\n  $x: 1;\n  color: $x;\n}\n',
    [1, 1, 4, 2],
    {},
  ],
  [
    'scss_top_level_rule',
    'scss',
    '.a {\n  color: red;\n}\n.b {\n  color: blue;\n}\n',
    [4, 1, 7, 2],
    {},
  ],
  [
    'less_within_rule',
    'less',
    '.a {\n  color: @primary;\n  background: blue;\n}\n',
    [2, 3, 2, 20],
    {},
  ],
  [
    'less_whole_rule',
    'less',
    '.a {\n  @x: 1;\n  color: @x;\n}\n',
    [1, 1, 4, 2],
    {},
  ],
  [
    'less_top_level_rule',
    'less',
    '.mixin(@a) when (@a > 1) {\n  color: @a;\n}\n.a {\n  .mixin(2);\n}\n',
    [4, 1, 7, 2],
    {},
  ],
];

function captureFormatting() {
  const result = [];
  for (const [name, language, text, overrides] of FORMATTING_CASES) {
    const service = createService(language);
    const doc = TextDocument.create(
      `file:///test.${language}`,
      language,
      1,
      text
    );
    const options = { ...FORMAT_DEFAULTS, ...overrides };
    const edits = service.format(doc, undefined, options);
    result.push({
      name,
      language,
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
  for (const [name, language, text, range, overrides] of RANGE_FORMATTING_CASES) {
    const service = createService(language);
    const doc = TextDocument.create(
      `file:///test.${language}`,
      language,
      1,
      text
    );
    const options = { ...FORMAT_DEFAULTS, ...overrides };
    const lspRange = {
      start: { line: range[0] - 1, character: range[1] - 1 },
      end: { line: range[2] - 1, character: range[3] - 1 },
    };
    const edits = service.format(doc, lspRange, options);
    result.push({
      name,
      language,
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

const reference = {
  meta: {
    cssLanguageServiceVersion: cssServicePkg.version,
    monacoVersion: checkoutPkg.version,
    api:
      'getCSSLanguageService / getSCSSLanguageService / getLESSLanguageService format()',
    captureScript: 'tools/capture_scss_less_formatting.mjs',
    notes: [
      'SCSS and LESS formatting use the same upstream `format` function as CSS: `services/cssFormatter.js` + bundled `beautify-css.js`; the language service does not parse the stylesheet. SCSS/LESS-specific text (variables, interpolation, nested rules, mixins, guards, `//` comments, detached rulesets, module statements) is formatted by the CSS beautifier rules.',
      'Defaults mirror Monaco cssDefaults.options.format plus `tabSize: 2`, `insertSpaces: true` (the `format` request options); fixtures override specific options where noted.',
      'Coordinates are 1-based; each fixture carries a single whole-range edit in the format result.',
    ],
  },
  formatting: captureFormatting(),
  rangeFormatting: captureRangeFormatting(),
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 1));
console.log(
  `captured ${reference.formatting.length} scss/less formatting cases and ` +
    `${reference.rangeFormatting.length} range formatting cases`
);
