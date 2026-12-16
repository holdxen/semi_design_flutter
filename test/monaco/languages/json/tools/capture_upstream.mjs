#!/usr/bin/env node
// Captures canonical upstream JSON/JSONC language-feature behavior for the Dart
// JSON language core tests.
//
// Upstream: monaco-editor 0.57.0 (`src/languages/features/json`) drives
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` from the Monaco
// checkout's `node_modules`. This script calls that implementation directly
// (the same package the JSON worker uses) and writes the observed results to
// `../reference/upstream_json_reference.json`.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_upstream.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_upstream.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. All coordinates in the reference are
// 1-based (Monaco/Flutter convention); upstream LSP coordinates are 0-based and
// are shifted by +1 when captured. Diagnostics keep their upstream numeric
// code, message, source, and severity (`error`/`warning`).

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const ls = require('vscode-json-languageservice');
const jsoncParser = require('jsonc-parser');
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(here, '..', 'reference', 'upstream_json_reference.json');

const J = (...lines) => lines.join('\n');
const CRLF = (...lines) => lines.join('\r\n');

// ---------------------------------------------------------------------------
// Coordinate helpers (LSP 0-based -> reference 1-based)
// ---------------------------------------------------------------------------
function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}
function posToLsp([line, column]) {
  return { line: line - 1, character: column - 1 };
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

// ---------------------------------------------------------------------------
// Validation / diagnostics
// ---------------------------------------------------------------------------
const JSON_OPTIONS = {
  validate: true,
  allowComments: true,
  comments: 'error',
  trailingCommas: 'error',
};
const JSONC_OPTIONS = {
  validate: true,
  allowComments: true,
  comments: 'ignore',
  trailingCommas: 'warning',
};

function settingsFor(options) {
  const settings = {
    validate: options.validate,
    allowComments: options.allowComments,
    schemas: [],
  };
  if (options.comments !== null && options.comments !== undefined) {
    settings.comments = options.comments;
  }
  if (options.trailingCommas !== null && options.trailingCommas !== undefined) {
    settings.trailingCommas = options.trailingCommas;
  }
  return settings;
}

async function validateCase(name, text, languageId, options) {
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
  });
  const settings = settingsFor(options);
  service.configure(settings);
  const doc = TextDocument.create('file:///test.json', languageId, 1, text);
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, settings);
  return {
    name,
    text,
    languageId,
    options: {
      validate: options.validate,
      allowComments: options.allowComments,
      comments: options.comments ?? null,
      trailingCommas: options.trailingCommas ?? null,
    },
    diagnostics: diagnostics.map((d) => ({
      range: rangeFromLsp(d.range),
      severity: severityName(d.severity),
      message: d.message,
      code: typeof d.code === 'number' ? d.code : 0,
      source: d.source ?? null,
    })),
  };
}

const validationFixtures = {
  valid_object: '{"name": "demo", "version": 1, "ok": true, "nil": null}',
  valid_nested: J(
    '{',
    '  "a": {',
    '    "b": [',
    '      1,',
    '      {',
    '        "c": 2',
    '      }',
    '    ]',
    '  }',
    '}',
  ),
  valid_scalar_number: '42',
  valid_scalar_string: '"hello"',
  valid_top_array: '[1, "two", true, null, [], {}]',
  valid_empty_object: '{}',
  valid_empty_array: '[]',
  empty: '',
  whitespace_only: '  \n\t\n',
  value_expected: '{"a": }',
  missing_comma_object: '{"a": 1 "b": 2}',
  missing_comma_array: '[1 2]',
  missing_colon: '{"a" 1}',
  unterminated_object: '{"a": 1',
  unterminated_array: '[1, 2',
  unterminated_string: '{"a": "x}',
  trailing_comma_object: '{"a": 1,}',
  trailing_comma_array: '[1, 2, ]',
  comment_line: J('// hi', '{"a": 1}'),
  comment_block: '/* c */ {"a": 1}',
  comment_trailing: '{"a": 1} // tail',
  comment_in_array: '[1, /* c */ 2]',
  duplicate_keys: '{"a": 1, "a": 2}',
  duplicate_key_comment: '{"//": 1, "//": 2}',
  invalid_escape: '{"a": "x\\q"}',
  invalid_unicode: '{"a": "x\\u12"}',
  control_char: '{"a": "x\u0001y"}',
  trailing_garbage: '{"a":1} x',
  empty_key: '{"": 1}',
  double_comma_array: '[1,,2]',
  double_comma_object: '{"a":1,,"b":2}',
  single_quoted_key: "{'a': 1}",
  unquoted_key: '{a: 1}',
  unclosed_block_comment: '{"a":1} /* x',
  bad_number_dot: '{"a": 1.}',
  minus_only: '{"a": -}',
  leading_zero: '{"a": 01}',
  root_comma: '{"a":1},',
  crlf_trailing_comma: CRLF('{', '  "a": 1,', '  "b": [2, 3,]', '}'),
  emoji_before_error: '{"😀": 1 "b": 2}',
  multiline_error_positions: J(
    '{',
    '  "a": 1,',
    '  "b": [2, 3,]',
    '}',
  ),
};

const specialValidationCases = [
  [
    'allow_comments_false',
    J('// hi', '{"a": 1}'),
    'json',
    {
      validate: true,
      allowComments: false,
      comments: null,
      trailingCommas: 'error',
    },
  ],
  [
    'comments_warning',
    J('// hi', '{"a": 1}'),
    'json',
    {
      validate: true,
      allowComments: true,
      comments: 'warning',
      trailingCommas: 'error',
    },
  ],
  [
    'comments_ignore',
    J('// hi', '{"a": 1}'),
    'json',
    {
      validate: true,
      allowComments: true,
      comments: 'ignore',
      trailingCommas: 'error',
    },
  ],
  [
    'trailing_commas_ignore',
    '{"a": 1,}',
    'json',
    {
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'ignore',
    },
  ],
  [
    'trailing_commas_warning',
    '{"a": 1,}',
    'json',
    {
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'warning',
    },
  ],
  [
    'validate_false',
    '{"a": }',
    'json',
    {
      validate: false,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
    },
  ],
];

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------
function encodeEdits(text, edits) {
  const doc = TextDocument.create('file:///x', 'json', 1, text);
  const withOffsets = edits.map((e) => ({
    range: rangeFromLsp(e.range),
    newText: e.newText,
    start: doc.offsetAt(e.range.start),
    end: doc.offsetAt(e.range.end),
  }));
  let out = text;
  for (const e of [...withOffsets].sort((a, b) => b.start - a.start)) {
    out = out.slice(0, e.start) + e.newText + out.slice(e.end);
  }
  return {
    edits: withOffsets.map(({ range, newText }) => ({ range, newText })),
    result: out,
  };
}

const formatFixtures = [
  {
    name: 'compact_default',
    text: '{"a":1,"b":[2,3],"c":{"d":"x"}}',
    options: { tabSize: 4, insertSpaces: true },
  },
  {
    name: 'compact_two_spaces',
    text: '{"a":1,"b":[2,3],"c":{"d":"x"}}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'messy_two_spaces',
    text: J(
      '{',
      ' "a" : 1,',
      '    "b": [ 1,2, 3 ],',
      ' "empty": {},',
      ' "arr": []',
      '}',
    ),
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'comments_two_spaces',
    text: J(
      '{',
      '// lead',
      '"a": 1, /* inline */',
      '"b": [1, 2] // tail',
      '}',
    ),
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'strings_preserved',
    text: '{"quote": "a,b:c { [ ] }", "escaped": "x\\"y", "unicode": "\\u00e9", "url": "http://x/y"}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'key_order_preserved',
    text: '{"z":1,"a":2,"m":3}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'crlf_preserved',
    text: CRLF('{', '"a":1,', '"b":[1,2]', '}'),
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'tabs_when_insert_spaces_false',
    text: '{"a":1,"b":[2,3]}',
    options: { tabSize: 4, insertSpaces: false },
  },
  {
    name: 'tab4',
    text: '{"a":1,"b":[2,3]}',
    options: { tabSize: 4, insertSpaces: true },
  },
  {
    name: 'empty',
    text: '',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'whitespace_only',
    text: '   ',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'empty_object',
    text: '{}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'empty_array',
    text: '[]',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'unclosed_container',
    text: '{"a": [1, 2',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'invalid_token_partial',
    text: '{"a": }',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'insert_final_newline',
    text: '{"a":1}',
    options: { tabSize: 2, insertSpaces: true, insertFinalNewline: true },
  },
  {
    name: 'insert_final_newline_already',
    text: '{"a":1}\n',
    options: { tabSize: 2, insertSpaces: true, insertFinalNewline: true },
  },
  {
    name: 'keep_lines',
    text: '{"a":1,\n"b":[2,3]}',
    options: { tabSize: 2, insertSpaces: true, keepLines: true },
  },
  {
    name: 'trailing_comma_kept',
    text: '{"a": 1, "b": [2, 3,]}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'allman_braces',
    text: '{\n"a":\n{\n"b":\n[\n1\n]\n}\n}',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'range_basic',
    text: J('{', '"a":1,', '"b":{"c":2}', '}'),
    range: [2, 1, 3, 10],
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'range_indented',
    text: J('{', '  "a": {', '    "b": 1,', '    "c": [1, 2]', '  }', '}'),
    range: [3, 1, 4, 16],
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'range_single_line',
    text: J('{', '"a":1,', '"b":2', '}'),
    range: [2, 1, 2, 5],
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'range_partial_invalid',
    text: J('{', '  "a": {', '    "b": ', '  }', '}'),
    range: [2, 1, 4, 4],
    options: { tabSize: 2, insertSpaces: true },
  },
];

function captureFormatting() {
  const out = [];
  for (const fixture of formatFixtures) {
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({ schemas: [] });
    const doc = TextDocument.create('file:///test.json', 'json', 1, fixture.text);
    let range = null;
    if (fixture.range) {
      const [sl, sc, el, ec] = fixture.range;
      range = {
        start: { line: sl - 1, character: sc - 1 },
        end: { line: el - 1, character: ec - 1 },
      };
    }
    const edits = service.format(doc, range, fixture.options);
    const encoded = encodeEdits(fixture.text, edits);
    out.push({
      name: fixture.name,
      text: fixture.text,
      range: fixture.range ?? null,
      options: {
        tabSize: fixture.options.tabSize,
        insertSpaces: fixture.options.insertSpaces,
        insertFinalNewline: fixture.options.insertFinalNewline === true,
        keepLines: fixture.options.keepLines === true,
      },
      edits: encoded.edits,
      result: encoded.result,
    });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Document symbols
// ---------------------------------------------------------------------------
const SYMBOL_KIND_NAMES = {
  [ls.SymbolKind.Module]: 'module',
  [ls.SymbolKind.String]: 'string',
  [ls.SymbolKind.Number]: 'number',
  [ls.SymbolKind.Array]: 'array',
  [ls.SymbolKind.Boolean]: 'boolean',
  [ls.SymbolKind.Variable]: 'variable',
};

function symbolToJson(s) {
  return {
    name: s.name,
    detail: s.detail ?? null,
    kind: SYMBOL_KIND_NAMES[s.kind] ?? String(s.kind),
    range: rangeFromLsp(s.range),
    selectionRange: rangeFromLsp(s.selectionRange),
    children: (s.children ?? []).map(symbolToJson),
  };
}

const symbolFixtures = {
  nested: J(
    '{',
    '  "name": "demo",',
    '  "version": 1,',
    '  "ok": true,',
    '  "nil": null,',
    '  "emptyObj": {},',
    '  "emptyArr": [],',
    '  "nested": {',
    '    "child": "v",',
    '    "list": [',
    '      {"id": 1},',
    '      2,',
    '      [3, 4]',
    '    ]',
    '  },',
    '  "arr": ["a", "b"],',
    '  "": "empty key",',
    '  "space key": 1,',
    '  "multi\\nline": 2',
    '}',
  ),
  root_array: '[{"a": 1}, 2, "x", null, [1], {}]',
  scalar_number: '42',
  scalar_string: '"hello"',
  empty: '',
  empty_object: '{}',
  empty_array: '[]',
  invalid_value: '{"a": 1, "b": }',
  comments: J('// c', '{', '  /*', '   * block', '   */', '  "a": 1', '}'),
  unicode_key: '{"😀": 1, "café": 2}',
  decimal_values: '{"int": 1, "oneDotZero": 1.0, "exp": 1e2, "neg": -2.5}',
};

function captureSymbols() {
  const out = [];
  for (const [name, text] of Object.entries(symbolFixtures)) {
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({ schemas: [] });
    const doc = TextDocument.create('file:///test.json', 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const symbols = service.findDocumentSymbols2(doc, jsonDoc);
    out.push({ name, text, symbols: symbols.map(symbolToJson) });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Folding ranges
// ---------------------------------------------------------------------------
function foldingToJson(f) {
  return {
    startLine: f.startLine + 1,
    endLine: f.endLine + 1,
    kind: f.kind ?? null,
  };
}

const foldingFixtures = [
  { name: 'multiline_object', text: J('{', '  "a": 1', '}') },
  { name: 'one_line', text: '{"a":1}' },
  { name: 'two_line', text: J('{', '"a":1}') },
  {
    name: 'nested',
    text: J(
      '{',
      '  "a": [',
      '    1,',
      '    2',
      '  ],',
      '  "b": {',
      '    "c": 1',
      '  }',
      '}',
    ),
  },
  {
    name: 'block_comment',
    text: J('{', '  /*', '   * c', '   */', '  "a": 1', '}'),
  },
  {
    name: 'block_comment_one_line',
    text: J('{', '  /* c */', '  "a": 1', '}'),
  },
  {
    name: 'unclosed_block_comment',
    text: J('{', '  /* c', '  "a": 1', '}'),
  },
  {
    name: 'unclosed_block_comment_continues',
    text: J('/* start', ' * line', ' * end */', '{"a": 1}'),
  },
  {
    name: 'line_comments_do_not_fold',
    text: J('{', '  // one', '  // two', '  "a": 1', '}'),
  },
  {
    name: 'regions',
    text: J('// #region A', '{', '  "a": 1', '}', '// #endregion A'),
  },
  {
    name: 'regions_without_hash',
    text: J('// region B', '{', '  "a": 1', '}', '// endregion B'),
  },
  {
    name: 'region_nested_in_object',
    text: J(
      '{',
      '  // #region inner',
      '  "a": 1,',
      '  // #endregion inner',
      '  "b": 2',
      '}',
    ),
  },
  {
    name: 'inner_two_line',
    text: J('{', '  "a": [', '    1', '  ]', '}'),
  },
  { name: 'empty', text: '' },
  { name: 'empty_object_multiline', text: J('{', '}') },
  { name: 'crlf', text: CRLF('{', '  "a": [', '    1', '  ]', '}') },
  {
    name: 'deep_nesting',
    text: J(
      '{',
      '  "a": {',
      '    "b": {',
      '      "c": [',
      '        1',
      '      ]',
      '    }',
      '  }',
      '}',
    ),
  },
  {
    name: 'range_limit_2',
    text: J(
      '{',
      '  "a": {',
      '    "b": {',
      '      "c": [',
      '        1',
      '      ]',
      '    }',
      '  }',
      '}',
    ),
    rangeLimit: 2,
  },
];

function captureFolding() {
  const out = [];
  for (const fixture of foldingFixtures) {
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({ schemas: [] });
    const doc = TextDocument.create('file:///test.json', 'json', 1, fixture.text);
    const context =
      fixture.rangeLimit === undefined ? undefined : { rangeLimit: fixture.rangeLimit };
    const ranges = service.getFoldingRanges(doc, context);
    out.push({
      name: fixture.name,
      text: fixture.text,
      rangeLimit: fixture.rangeLimit ?? null,
      ranges: ranges.map(foldingToJson),
    });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Selection ranges
// ---------------------------------------------------------------------------
function chainToJson(root) {
  const out = [];
  let current = root;
  while (current) {
    out.push(rangeFromLsp(current.range));
    current = current.parent;
  }
  return out;
}

const selectionFixtures = [
  {
    name: 'nested',
    text: J(
      '{',
      '  "a": {',
      '    "b": [1, 2, 3],',
      '    "c": "hello"',
      '  }',
      '}',
    ),
    positions: [
      [3, 13],
      [3, 11],
      [2, 1],
      [4, 8],
    ],
  },
  {
    name: 'array',
    text: '[1, 2, {"x": true}]',
    positions: [
      [1, 2],
      [1, 10],
      [1, 1],
      [1, 20],
    ],
  },
  {
    name: 'scalar_string',
    text: '"hello"',
    positions: [
      [1, 1],
      [1, 4],
      [1, 7],
      [1, 8],
    ],
  },
  {
    name: 'scalar_number',
    text: '42',
    positions: [
      [1, 1],
      [1, 2],
      [1, 3],
    ],
  },
  { name: 'empty', text: '', positions: [[1, 1]] },
  {
    name: 'comments',
    text: J('{', '  "a": 1 // c', '}'),
    positions: [
      [2, 3],
      [2, 10],
      [1, 1],
    ],
  },
  {
    name: 'root_object_boundaries',
    text: '{"a": 1}',
    positions: [
      [1, 1],
      [1, 2],
      [1, 8],
      [1, 9],
    ],
  },
  {
    name: 'whitespace_only',
    text: '   ',
    positions: [
      [1, 1],
      [1, 3],
      [1, 4],
    ],
  },
];

function captureSelection() {
  const out = [];
  for (const fixture of selectionFixtures) {
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({ schemas: [] });
    const doc = TextDocument.create('file:///test.json', 'json', 1, fixture.text);
    const jsonDoc = service.parseJSONDocument(doc);
    const positions = fixture.positions.map(posToLsp);
    const ranges = service.getSelectionRanges(doc, positions, jsonDoc);
    out.push({
      name: fixture.name,
      text: fixture.text,
      positions: fixture.positions,
      chains: ranges.map(chainToJson),
    });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Document colors + color presentations
// ---------------------------------------------------------------------------
const colorSchema = {
  type: 'object',
  properties: {
    color: { type: 'string', format: 'color' },
    bg: { type: 'string', format: 'color-hex' },
    name: { type: 'string' },
    nested: {
      type: 'object',
      properties: { c: { type: 'string', format: 'color' } },
    },
    list: {
      type: 'array',
      items: {
        type: 'object',
        properties: { tint: { type: 'string', format: 'color' } },
      },
    },
    anyColor: { type: 'string', format: 'color' },
    extra: { type: 'string', format: 'color' },
  },
  patternProperties: {
    '^col': { type: 'string', format: 'color' },
  },
  allOf: [{ properties: { fromAllOf: { type: 'string', format: 'color' } } }],
};

const colorText = J(
  '{',
  '  "color": "#fff",',
  '  "bg": "#11223344",',
  '  "name": "#ff0000",',
  '  "nested": { "c": "#ABCDEF" },',
  '  "list": [ { "tint": "#abc" }, { "tint": "red" }, { "tint": "#12" } ],',
  '  "anyColor": "#GGGGGG",',
  '  "extra": "#abcd",',
  '  "fromAllOf": "#12345678",',
  '  "colPattern": "#1234",',
  '  "colOther": "rgb(1, 2, 3)",',
  '  "short": "#12",',
  '  "notString": 123',
  '}',
);

const colorFixtures = [
  {
    name: 'no_schema',
    text: colorText,
    uri: 'file:///test.json',
    schemas: [],
  },
  {
    name: 'file_match',
    text: colorText,
    uri: 'file:///test.json',
    schemas: [
      {
        uri: 'http://example.com/color-schema.json',
        fileMatch: ['*.json'],
        schema: colorSchema,
      },
    ],
  },
  {
    name: 'file_match_excluded',
    text: colorText,
    uri: 'file:///test.json',
    schemas: [
      {
        uri: 'http://example.com/color-schema.json',
        fileMatch: ['*.json', '!test.json'],
        schema: colorSchema,
      },
    ],
  },
  {
    name: 'file_match_other_file',
    text: colorText,
    uri: 'file:///other.json',
    schemas: [
      {
        uri: 'http://example.com/color-schema.json',
        fileMatch: ['*.json', '!test.json'],
        schema: colorSchema,
      },
    ],
  },
  {
    name: 'dollar_schema',
    text: J(
      '{',
      '  "$schema": "http://example.com/color-schema.json",',
      '  "color": "#abc",',
      '  "bg": "#abcdef12"',
      '}',
    ),
    uri: 'file:///untitled.json',
    schemas: [
      {
        uri: 'http://example.com/color-schema.json',
        fileMatch: [],
        schema: colorSchema,
      },
    ],
  },
  {
    name: 'dollar_schema_unknown',
    text: '{"$schema": "http://example.com/missing.json", "color": "#abc"}',
    uri: 'file:///untitled.json',
    schemas: [],
  },
];

async function captureColors() {
  const out = [];
  for (const fixture of colorFixtures) {
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
      schemas: fixture.schemas,
    });
    const doc = TextDocument.create(fixture.uri, 'json', 1, fixture.text);
    const jsonDoc = service.parseJSONDocument(doc);
    const colors = await service.findDocumentColors(doc, jsonDoc);
    const presentations = colors.map((info) => {
      const pres = service.getColorPresentations(
        doc,
        jsonDoc,
        info.color,
        info.range,
      );
      return {
        label: pres[0].label,
        newText: pres[0].textEdit.newText,
        range: rangeFromLsp(pres[0].textEdit.range),
      };
    });
    out.push({
      name: fixture.name,
      text: fixture.text,
      uri: fixture.uri,
      schemas: fixture.schemas,
      colors: colors.map((c) => ({
        range: rangeFromLsp(c.range),
        red: c.color.red,
        green: c.color.green,
        blue: c.color.blue,
        alpha: c.color.alpha,
      })),
      presentations,
    });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Assemble
// ---------------------------------------------------------------------------
async function main() {
  const validation = [];
  for (const [name, text] of Object.entries(validationFixtures)) {
    validation.push(await validateCase(`${name}@json`, text, 'json', JSON_OPTIONS));
    validation.push(await validateCase(`${name}@jsonc`, text, 'jsonc', JSONC_OPTIONS));
  }
  for (const [name, text, languageId, options] of specialValidationCases) {
    validation.push(await validateCase(name, text, languageId, options));
  }

  const reference = {
    meta: {
      schema: 'monaco-json-language-reference/v1',
      capturedWith:
        'vscode-json-languageservice@5.3.11 + jsonc-parser (from monaco-editor node_modules)',
      monacoCheckout:
        'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
      monacoCommit: '85549d05',
      jsoncParserVersion: require('jsonc-parser/package.json').version,
      jsonLanguageServiceVersion: require('vscode-json-languageservice/package.json').version,
      coordinates: '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
      captureScript: 'test/monaco/languages/json/tools/capture_upstream.mjs',
      notes: [
        'Diagnostics keep upstream numeric code, message, source (null when upstream omitted it) and severity (error/warning).',
        'JSON options are Monaco jsonDefaults: comments=error, trailingCommas=error. JSONC options are VS Code jsonc server defaults: comments=ignore, trailingCommas=warning.',
        'Folding ranges keep upstream raw kinds: object, array, comment, region; lines are 1-based inclusive.',
        'Symbol kinds are the upstream LSP SymbolKind names lowercased (module/string/number/array/boolean/variable).',
        'Color schema support is upstream vscode-json-languageservice schema matching with format=color/color-hex.',
      ],
    },
    validation,
    formatting: captureFormatting(),
    symbols: captureSymbols(),
    folding: captureFolding(),
    selection: captureSelection(),
    colors: await captureColors(),
  };

  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  console.log(
    `wrote ${outFile}: ${validation.length} validation cases, ` +
      `${reference.formatting.length} formatting cases, ` +
      `${reference.symbols.length} symbol cases, ` +
      `${reference.folding.length} folding cases, ` +
      `${reference.selection.length} selection cases, ` +
      `${reference.colors.length} color cases`,
  );
}

await main();
