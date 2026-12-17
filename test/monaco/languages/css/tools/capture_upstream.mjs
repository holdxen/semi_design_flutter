#!/usr/bin/env node
// Captures canonical CSS language-service expectations from
// vscode-css-languageservice@6.2.14 (the package Monaco 0.57's CSS worker
// delegates to) for the cases asserted in
// `test/monaco/languages/css/css_language_service_test.dart`.
//
// The generated JSON is committed; Dart tests never run Node.
//
// Usage:
//   node test/monaco/languages/css/tools/capture_upstream.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_upstream.mjs

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const {
  getCSSLanguageService,
  TextDocument,
} = require('vscode-css-languageservice');
const pkg = require('vscode-css-languageservice/package.json');

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_css_reference.json',
);

const ls = getCSSLanguageService();
const settings = {
  validate: true,
  lint: {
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
  },
  useDefaultDataProvider: true,
};
ls.configure(settings);

function doc(text) {
  return TextDocument.create('file:///test.css', 'css', 1, text);
}

function simplifyDiagnostics(list) {
  return list.map((d) => ({
    code: d.code,
    severity: d.severity,
    message: d.message,
    range: {
      startLine: d.range.start.line + 1,
      startColumn: d.range.start.character + 1,
      endLine: d.range.end.line + 1,
      endColumn: d.range.end.character + 1,
    },
  }));
}

function validate(text, extraSettings) {
  const d = doc(text);
  const stylesheet = ls.parseStylesheet(d);
  return simplifyDiagnostics(ls.doValidation(d, stylesheet, extraSettings));
}

function format(text, range) {
  const d = doc(text);
  const edits = ls.format(d, range ?? undefined, {
    tabSize: 4,
    insertSpaces: true,
    newline: '\n',
  });
  return edits.map((e) => ({
    text: e.newText,
    range: {
      startLine: e.range.start.line + 1,
      startColumn: e.range.start.character + 1,
      endLine: e.range.end.line + 1,
      endColumn: e.range.end.character + 1,
    },
  }));
}

function symbols(text) {
  const d = doc(text);
  const stylesheet = ls.parseStylesheet(d);
  return ls.findDocumentSymbols2(d, stylesheet).map((s) => ({
    name: s.name,
    kind: s.kind,
    children: (s.children ?? []).map((c) => ({ name: c.name, kind: c.kind })),
  }));
}

function flatSymbols(text) {
  const d = doc(text);
  const stylesheet = ls.parseStylesheet(d);
  return ls.findDocumentSymbols(d, stylesheet).map((s) => ({
    name: s.name,
    kind: s.kind,
  }));
}

function folding(text) {
  const d = doc(text);
  return ls.getFoldingRanges(d).map((r) => ({
    startLine: r.startLine + 1,
    endLine: r.endLine + 1,
    kind: r.kind ?? null,
  }));
}

function colors(text) {
  const d = doc(text);
  const stylesheet = ls.parseStylesheet(d);
  return ls.findDocumentColors(d, stylesheet).map((c) => ({
    range: {
      startLine: c.range.start.line + 1,
      startColumn: c.range.start.character + 1,
      endLine: c.range.end.line + 1,
      endColumn: c.range.end.character + 1,
    },
    color: c.color,
  }));
}

function presentations(color, range) {
  const d = doc('a { color: red; }');
  const stylesheet = ls.parseStylesheet(d);
  return ls
    .getColorPresentations(d, stylesheet, color, range)
    .map((p) => ({ label: p.label, newText: p.textEdit.newText }));
}

const reference = {
  upstream: {
    package: 'vscode-css-languageservice',
    version: pkg.version,
    monacoCheckout: checkout,
  },
  capturedAt: new Date().toISOString(),
  validation: {
    missingCloseBrace: validate('a { color: red'),
    missingColon: validate('a { color red }'),
    unclosedString: validate('a { content: "abc; }'),
    unclosedComment: validate('a { } /* open'),
    valid: validate('a { color: red; }'),
    emptyRule: validate('a {}'),
    unknownProperty: validate('a { colr: red; }'),
    unknownAtRule: validate('@foo {}'),
    duplicateProperty: validate('a { color: red; color: blue; }'),
    knownAtRule: validate('@media screen { a { display: block; } }'),
    emptyRuleAsError: validate('a {}', {
      ...settings,
      lint: { ...settings.lint, emptyRules: 'error' },
    }),
    hexColorLength: validate('a { color: #ff00; }'),
  },
  formatting: {
    singleLine: format('a{color:red}'),
    multiLine: format('a {\ncolor:red;\n}'),
    alreadyFormatted: format('a {\n    color: red;\n}'),
    rangeLine2: format('a{\ncolor:red\n}', {
      start: { line: 1, character: 0 },
      end: { line: 1, character: 10 },
    }),
  },
  symbols: {
    hierarchical: symbols('a { color: red; }\n@media screen { b { color: blue } }'),
    flat: flatSymbols('a { color: red; }\n@media screen { b { color: blue } }'),
    empty: symbols(''),
  },
  folding: {
    block: folding('a {\n  color: red;\n}'),
    comment: folding('/* c\n comment */\na { color: red; }'),
    region: folding('/* #region */\na { color: red; }\n/* #endregion */'),
    singleLine: folding('a { color: red; }'),
  },
  colors: {
    hexAndRgb: colors('a { color: #ff0000; background: rgb(0, 128, 0); }'),
    named: colors('a { color: red; }'),
  },
  presentations: presentations(
    { red: 1, green: 0, blue: 0, alpha: 1 },
    {
      start: { line: 0, character: 0 },
      end: { line: 0, character: 7 },
    },
  ),
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
console.log(`wrote ${outFile}`);
