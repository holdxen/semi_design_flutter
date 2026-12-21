#!/usr/bin/env node
// Captures canonical upstream JSON schema `$ref` resolution behavior for the
// Dart JSON language core tests.
//
// Upstream: the VS Code JSON language server
// (`extensions/json-language-features/server/src/jsonServer.ts`) configures
// `vscode-json-languageservice@5.3.11` with a `workspaceContext.resolveRelativePath`
// callback:
//
//   resolveRelativePath: (relativePath, resource) => {
//     const base = resource.substring(0, resource.lastIndexOf('/') + 1);
//     return Utils.resolvePath(URI.parse(base), relativePath).toString();
//   }
//
// and then calls `JSONSchemaService.resolveSchemaContent` (jsonSchemaService.js),
// which dereferences schema `$ref`s in place before completion / hover /
// document colors run. This script calls the same package from the Monaco
// checkout's `node_modules`, with the same `workspaceContext`, and records the
// observed results.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_refs.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_refs.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Fixtures write a `|` marker for the
// cursor; `text` and 1-based `position` are stored without the marker. All
// coordinates in the reference are 1-based (Monaco/Flutter convention);
// upstream LSP coordinates are 0-based and shifted by +1.
//
// Sections:
//   * `completion` — doComplete results with schemas whose property/item
//     definitions are reached through local `$ref` pointers, `$defs`, anchors,
//     sibling keywords, `allOf`, external absolute `$ref`s and relative `$ref`s.
//   * `hover` — doHover results on keys/values whose schema info comes from a
//     `$ref` target (title/description/enum description).
//   * `colors` — findDocumentColors results for `format: color` / `color-hex`
//     reached through `$ref`s.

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
const { URI, Utils } = require('vscode-uri');
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_json_schema_ref_reference.json',
);

const J = (...lines) => lines.join('\n');

// Mirrors `workspaceContext` in
// `extensions/json-language-features/server/src/jsonServer.ts`.
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

// ---------------------------------------------------------------------------
// Coordinate / cursor helpers.
// ---------------------------------------------------------------------------
function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function cursorFixture(raw) {
  const index = raw.indexOf('|');
  if (index < 0) throw new Error(`fixture has no cursor marker: ${raw}`);
  if (raw.indexOf('|', index + 1) >= 0) {
    throw new Error(`fixture has more than one cursor marker: ${raw}`);
  }
  const text = raw.slice(0, index) + raw.slice(index + 1);
  const before = raw.slice(0, index);
  const lines = before.split('\n');
  const line = lines.length - 1;
  const character = lines[lines.length - 1].length;
  return { text, position: [line + 1, character + 1] };
}

function lspPosition([line, column]) {
  return { line: line - 1, character: column - 1 };
}

function normalizeMarkup(markup) {
  if (markup === undefined || markup === null) return null;
  if (typeof markup === 'string') {
    return { kind: 'plaintext', value: markup };
  }
  return { kind: markup.kind, value: markup.value };
}

const completionKindNames = {
  9: 'module',
  10: 'property',
  12: 'value',
};

function completionKindName(kind) {
  const name = completionKindNames[kind];
  if (!name) throw new Error(`unexpected CompletionItemKind ${kind}`);
  return name;
}

function completionItemToJson(item) {
  return {
    label: item.label,
    kind: completionKindName(item.kind),
    insertTextFormat: item.insertTextFormat === 2 ? 'snippet' : 'plain',
    insertText: item.insertText ?? null,
    filterText: item.filterText ?? null,
    sortText: item.sortText ?? null,
    detail: item.detail ?? null,
    labelDetails: item.labelDetails
      ? {
          description: item.labelDetails.description ?? null,
          detail: item.labelDetails.detail ?? null,
        }
      : null,
    documentation: normalizeMarkup(item.documentation),
    textEdit: item.textEdit
      ? {
          range: rangeFromLsp(item.textEdit.range),
          newText: item.textEdit.newText,
        }
      : null,
    command: item.command
      ? { title: item.command.title, command: item.command.command }
      : null,
    commitCharacters: item.commitCharacters ?? null,
  };
}

// ---------------------------------------------------------------------------
// Fixture schemas.
// ---------------------------------------------------------------------------
// The main schema is associated with `*.json`; its definitions are reached
// through `$ref`s. `shared.json` is registered (no `fileMatch`) only so the
// external references from `main.json` can resolve.
const sharedSchema = {
  definitions: {
    shared: {
      type: 'object',
      description: 'Shared object',
      properties: {
        id: { type: 'string', description: 'Shared id' },
        url: { type: 'string', format: 'uri', description: 'Shared url' },
        // A local `$ref` inside the external schema resolves against the
        // external schema's root (not the referencing document's schema).
        inner: { $ref: '#/definitions/inner' },
      },
      required: ['id'],
    },
    inner: { type: 'string', description: 'Shared inner', default: 'inner' },
    color: { type: 'string', format: 'color' },
  },
  properties: {
    top: { type: 'string', description: 'Top-level shared prop' },
  },
};

const mainSchema = {
  definitions: {
    person: {
      type: 'object',
      title: 'Person',
      description: 'A person record',
      properties: {
        name: { type: 'string', description: 'The person name', default: 'Bob' },
        age: { type: 'integer', description: 'Age in years' },
        email: { type: 'string', description: 'Email address' },
      },
      required: ['name'],
    },
    address: {
      type: 'object',
      description: 'Address',
      properties: {
        street: { type: 'string', description: 'Street' },
        city: { $ref: '#/definitions/city' },
      },
    },
    city: { type: 'string', description: 'City name', default: 'Springfield' },
    colors: {
      type: 'object',
      description: 'Palette',
      properties: {
        primary: {
          type: 'string',
          format: 'color',
          description: 'Primary color',
        },
        accent: { $ref: '#/definitions/colorHex' },
      },
    },
    colorHex: { type: 'string', format: 'color-hex', description: 'Hex color' },
    anchored: {
      $anchor: 'personAnchor',
      type: 'object',
      description: 'Anchored person',
      properties: { nick: { type: 'string', description: 'Nickname' } },
    },
    idAnchored: {
      $id: '#personIdAnchor',
      type: 'object',
      description: 'Id anchored',
      properties: { handle: { type: 'string', description: 'Handle' } },
    },
  },
  $defs: {
    tags: {
      type: 'array',
      description: 'Tag list',
      items: { type: 'string', enum: ['red', 'green', 'blue'] },
    },
  },
  properties: {
    owner: { $ref: '#/definitions/person' },
    maintainers: {
      type: 'array',
      description: 'Maintainer list',
      items: { $ref: '#/definitions/person' },
    },
    tags: { $ref: '#/$defs/tags' },
    palette: { $ref: '#/definitions/colors' },
    withTitle: {
      allOf: [
        { $ref: '#/definitions/person' },
        { title: 'Named person', description: 'AllOf merge' },
      ],
    },
    withSibling: {
      $ref: '#/definitions/person',
      description: 'Sibling description',
    },
    address: { $ref: '#/definitions/address' },
    anchorRef: { $ref: '#personAnchor' },
    idAnchorRef: { $ref: '#personIdAnchor' },
    extRef: { $ref: 'https://example.com/schemas/shared.json#/definitions/shared' },
    relRef: { $ref: './shared.json#/definitions/shared' },
    relWhole: { $ref: 'shared.json' },
    extColor: { $ref: 'https://example.com/schemas/shared.json#/definitions/color' },
    unresolved: { $ref: '#/definitions/missing' },
  },
};

const schemaRefAssociations = [
  {
    uri: 'https://example.com/schemas/main.json',
    fileMatch: ['*.json'],
    schema: mainSchema,
  },
  {
    uri: 'https://example.com/schemas/shared.json',
    fileMatch: [],
    schema: sharedSchema,
  },
];

// Upstream `JSONSchemaService.resolveSchemaContent` mutates the registered
// schema objects in place (deletes `$ref` and merges the target's keys). Keep
// a pristine snapshot for the reference data and hand every capture call a
// fresh deep clone so one fixture's resolution cannot leak into another or
// into the recorded fixture.
const pristineSchemaRefAssociations = JSON.parse(
  JSON.stringify(schemaRefAssociations),
);

function freshSchemas() {
  return JSON.parse(JSON.stringify(pristineSchemaRefAssociations));
}

// ---------------------------------------------------------------------------
// Fixtures.
// ---------------------------------------------------------------------------
const completionFixtures = [
  {
    name: 'ref_root_keys',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'ref_owner_keys',
    raw: J('{', '  "owner": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_owner_key_prefix',
    raw: J('{', '  "owner": {', '    "na|"', '  }', '}'),
  },
  {
    name: 'ref_maintainers_item_keys',
    raw: J('{', '  "maintainers": [', '    {', '      "|"', '    }', '  ]', '}'),
  },
  {
    name: 'ref_tags_values',
    raw: J('{', '  "tags": ["|"]', '}'),
  },
  {
    name: 'ref_palette_keys',
    raw: J('{', '  "palette": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_with_title_keys',
    raw: J('{', '  "withTitle": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_with_sibling_keys',
    raw: J('{', '  "withSibling": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_address_keys',
    raw: J('{', '  "address": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_address_city_default_value',
    raw: J('{', '  "address": {', '    "city": "|"', '  }', '}'),
  },
  {
    name: 'ref_anchor_keys',
    raw: J('{', '  "anchorRef": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_id_anchor_keys',
    raw: J('{', '  "idAnchorRef": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_external_keys',
    raw: J('{', '  "extRef": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_relative_keys',
    raw: J('{', '  "relRef": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_relative_whole_keys',
    raw: J('{', '  "relWhole": {', '    "|"', '  }', '}'),
  },
  {
    name: 'ref_unresolved_keys',
    raw: J('{', '  "unresolved": {', '    "|"', '  }', '}'),
  },
];

const hoverFixtures = [
  {
    name: 'ref_root_key_owner',
    raw: J('{', '  "ow|ner": {', '    "name": "x"', '  }', '}'),
  },
  {
    name: 'ref_owner_name_key',
    raw: J('{', '  "owner": {', '    "na|me": "x"', '  }', '}'),
  },
  {
    name: 'ref_address_street_key',
    raw: J('{', '  "address": {', '    "str|eet": "x"', '  }', '}'),
  },
  {
    name: 'ref_address_city_key',
    raw: J('{', '  "address": {', '    "ci|ty": "x"', '  }', '}'),
  },
  {
    name: 'ref_anchor_nick_key',
    raw: J('{', '  "anchorRef": {', '    "ni|ck": "x"', '  }', '}'),
  },
  {
    name: 'ref_id_anchor_handle_key',
    raw: J('{', '  "idAnchorRef": {', '    "han|dle": "x"', '  }', '}'),
  },
  {
    name: 'ref_external_id_key',
    raw: J('{', '  "extRef": {', '    "i|d": "x"', '  }', '}'),
  },
  {
    name: 'ref_relative_id_key',
    raw: J('{', '  "relRef": {', '    "i|d": "x"', '  }', '}'),
  },
  {
    name: 'ref_external_inner_key',
    raw: J('{', '  "extRef": {', '    "in|ner": "x"', '  }', '}'),
  },
  {
    name: 'ref_with_title_name_key',
    raw: J('{', '  "withTitle": {', '    "na|me": "x"', '  }', '}'),
  },
  {
    name: 'ref_with_sibling_name_key',
    raw: J('{', '  "withSibling": {', '    "na|me": "x"', '  }', '}'),
  },
  {
    name: 'ref_tags_value_red',
    raw: J('{', '  "tags": ["r|ed"]', '}'),
  },
];

const colorFixtures = [
  {
    name: 'ref_colors_direct_and_chained',
    text: J(
      '{',
      '  "palette": { "primary": "#ff0000", "accent": "#00ff00" },',
      '  "extColor": "#0000ff"',
      '}',
    ),
  },
];

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------
function createService() {
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
  });
  service.configure({
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(),
  });
  return service;
}

async function captureCompletion() {
  const out = [];
  for (const fixture of completionFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = 'file:///test.json';
    const service = createService();
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId: 'json',
      schemas: pristineSchemaRefAssociations,
      result: {
        isIncomplete: result.isIncomplete,
        items: result.items.map(completionItemToJson),
      },
    });
  }
  return out;
}

async function captureHover() {
  const out = [];
  for (const fixture of hoverFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = 'file:///test.json';
    const service = createService();
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const hover = await service.doHover(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId: 'json',
      schemas: pristineSchemaRefAssociations,
      hover: hover
        ? {
            contents: hover.contents.map(normalizeMarkup),
            range: rangeFromLsp(hover.range),
          }
        : null,
    });
  }
  return out;
}

async function captureColors() {
  const out = [];
  for (const fixture of colorFixtures) {
    const uri = 'file:///test.json';
    const service = createService();
    const doc = TextDocument.create(uri, 'json', 1, fixture.text);
    const jsonDoc = service.parseJSONDocument(doc);
    const colors = await service.findDocumentColors(doc, jsonDoc);
    out.push({
      name: fixture.name,
      text: fixture.text,
      uri,
      schemas: pristineSchemaRefAssociations,
      colors: colors.map((info) => ({
        range: rangeFromLsp(info.range),
        red: info.color.red,
        green: info.color.green,
        blue: info.color.blue,
        alpha: info.color.alpha,
      })),
    });
  }
  return out;
}

async function main() {
  const completion = await captureCompletion();
  const hover = await captureHover();
  const colors = await captureColors();
  const reference = {
    meta: {
      schema: 'monaco-json-schema-ref-reference/v1',
      capturedWith:
        'vscode-json-languageservice@5.3.11 + jsonc-parser (from monaco-editor node_modules)',
      monacoCheckout:
        'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
      monacoCommit: '85549d05',
      jsoncParserVersion: require('jsonc-parser/package.json').version,
      jsonLanguageServiceVersion: require('vscode-json-languageservice/package.json')
        .version,
      coordinates:
        '1-based lines and columns; positions are [line, column]; ranges are [startLine, startColumn, endLine, endColumn]',
      captureScript:
        'test/monaco/languages/json/tools/capture_schema_refs.mjs',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST and the JSON server workspaceContext.resolveRelativePath implementation from extensions/json-language-features/server/src/jsonServer.ts.',
        'main.json is associated with *.json; shared.json is registered with no fileMatch so external references can resolve. Upstream resolves $ref in place in JSONSchemaService.resolveSchemaContent (local JSON pointers, $defs, anchors, $id anchors, sibling keyword merge, external absolute and relative references) before completion, hover and document colors run. shared.json itself uses a local $ref (inner) reached through the external reference, which upstream resolves against the external schema root.',
        'The unresolved fixture (#/definitions/missing) yields no schema properties in upstream completion; schema $ref resolution errors are not part of this reference (schema diagnostics are not implemented in the Dart port).',
        'Documentation is normalized to {kind, value}; plain strings become {kind: "plaintext", value}.',
      ],
    },
    completion,
    hover,
    colors,
  };
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  const items = completion.reduce((n, c) => n + c.result.items.length, 0);
  console.log(
    `wrote ${outFile}: ${completion.length} completion cases (${items} items), ` +
      `${hover.length} hover cases, ${colors.length} color cases`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
