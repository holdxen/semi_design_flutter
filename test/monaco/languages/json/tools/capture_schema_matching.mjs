#!/usr/bin/env node
// Captures canonical upstream JSON completion/hover behavior for schema
// *matching* combinators in `JSONDocument.getMatchingSchemas`
// (`parser/jsonParser.js` validate + SchemaCollector).
//
// Upstream: `vscode-json-languageservice@5.3.11` from the Monaco checkout's
// `node_modules` (the package behind Monaco's JSON worker). This script calls
// `doComplete` / `doHover` directly with schemas exercising:
//
//   * `if` / `then` / `else` — the `if` subschema always contributes matches;
//     `then` contributes when `if` validates, `else` otherwise;
//   * `dependentSchemas` / legacy `dependencies` — a schema dependency only
//     contributes matches when the trigger property is present;
//   * `not` — sub-matches are inverted (ignored by completion/hover) and an
//     invalidating `not` affects best-branch selection under `anyOf`;
//   * `anyOf` / `oneOf` — upstream selects the "best" branch by validation
//     result metrics (merging equal/no-problem branches), instead of a plain
//     union of all branches.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_matching.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_matching.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Fixtures write a `|` marker for the
// cursor; `text` and 1-based `position` are stored without the marker. All
// coordinates in the reference are 1-based (Monaco/Flutter convention);
// upstream LSP coordinates are 0-based and shifted by +1.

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
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_json_schema_matching_reference.json',
);

const J = (...lines) => lines.join('\n');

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
// Schema sets.
// ---------------------------------------------------------------------------
// Separate sets keep each combinator under test from interfering with the
// others (in particular, a top-level `if` in one schema would otherwise be
// combined with unrelated `anyOf` branches through the shared root object).

// `if`/`then`/`else`. `ifOnly` is declared only inside `if`: upstream merges
// the `if` subschema's matching schemas unconditionally, so it must appear in
// both branches; `then`/`else` only contribute when their condition holds.
const conditionalSchema = {
  type: 'object',
  properties: {
    kind: {
      type: 'string',
      enum: ['person', 'company'],
      enumDescriptions: ['A person', 'A company'],
      description: 'Record kind',
    },
    name: { type: 'string', description: 'Common name' },
  },
  required: ['kind'],
  if: {
    properties: {
      kind: { const: 'person' },
      ifOnly: { type: 'string', description: 'Declared in if' },
    },
    required: ['kind'],
  },
  then: {
    properties: {
      personOnly: {
        type: 'string',
        enum: ['alice', 'bob'],
        enumDescriptions: ['Alice person', 'Bob person'],
        description: 'Person-only field',
        default: 'alice',
      },
      nickname: { type: 'string', description: 'Nickname' },
    },
    required: ['personOnly'],
  },
  else: {
    properties: {
      companyOnly: {
        type: 'string',
        enum: ['acme', 'globex'],
        description: 'Company-only field',
      },
      taxId: { type: 'string', description: 'Tax id' },
    },
    required: ['companyOnly'],
  },
};

// `dependentSchemas` (trigger present => dependent schema matches) and legacy
// `dependencies` (schema form).
const dependentSchema = {
  type: 'object',
  properties: {
    paymentMethod: {
      type: 'string',
      enum: ['card', 'cash'],
      description: 'Payment method',
    },
    billingAddress: { type: 'string', description: 'Billing address' },
    note: { type: 'string', description: 'Note' },
  },
  dependentSchemas: {
    paymentMethod: {
      properties: {
        cardNumber: {
          type: 'string',
          description: 'Card number',
          default: '4242',
        },
        cardholder: {
          type: 'string',
          description: 'Cardholder name',
          enum: ['alice', 'bob'],
        },
      },
      required: ['cardNumber'],
    },
    cardNumber: {
      properties: {
        cvv: { type: 'string', description: 'CVV' },
      },
    },
  },
  dependencies: {
    billingAddress: {
      properties: {
        zip: { type: 'string', description: 'ZIP code' },
      },
    },
  },
};

// `not`: its matching schemas are inverted (ignored by completion/hover).
// `shared` would describe as "Shadowed by not" if inverted matches leaked;
// `forbidden`/`inner` must not be suggested.
const notSchema = {
  type: 'object',
  properties: {
    allowed: { type: 'string', description: 'Allowed field' },
    shared: { type: 'string', description: 'Positive shared' },
  },
  not: {
    properties: {
      forbidden: { type: 'string', description: 'Forbidden field' },
      shared: { type: 'string', description: 'Shadowed by not' },
      inner: { type: 'string', description: 'Inside not' },
    },
    required: ['forbidden'],
  },
};

// `anyOf` best-branch selection. Branch A requires `a`, branch B requires `b`.
// With `a` present (and not `b`) only branch A is valid and only its matches
// (including its `both` description/enum) may contribute.
const anyOfSchema = {
  type: 'object',
  properties: {
    common: { type: 'string', description: 'Common' },
    kind: { type: 'string' },
  },
  anyOf: [
    {
      properties: {
        a: { type: 'string', description: 'Branch A', enum: ['a1', 'a2'] },
        both: {
          type: 'string',
          description: 'Choice A',
          enum: ['x1', 'x2'],
        },
      },
      required: ['a'],
    },
    {
      properties: {
        b: { type: 'string', description: 'Branch B', enum: ['b1', 'b2'] },
        both: {
          type: 'string',
          description: 'Choice B',
          enum: ['y1', 'y2'],
        },
      },
      required: ['b'],
    },
  ],
};

// `anyOf` where a `not` constraint invalidates the first branch: with
// `kind: "x"` branch A is rejected by its `not` (so best-branch must pick B,
// hiding `aOnly`), while with `kind: "ok"` both branches are valid and merge.
const anyOfNotSchema = {
  type: 'object',
  properties: {
    kind: { type: 'string' },
    common: { type: 'string', description: 'Common' },
  },
  anyOf: [
    {
      properties: {
        aOnly: { type: 'string', description: 'Only from A' },
        both: { type: 'string', description: 'Choice from A' },
      },
      not: {
        properties: { kind: { const: 'x' } },
        required: ['kind'],
      },
    },
    {
      properties: {
        bOnly: { type: 'string', description: 'Only from B' },
        both: { type: 'string', description: 'Choice from B' },
      },
    },
  ],
};

// `oneOf`: at most one branch may validate. With only `a`, branch A is valid
// and branch B (missing `b`) is not; with both `a` and `b` both branches are
// valid so upstream merges their matches (the "multiple schemas" problem does
// not affect matching) while `only` still comes from the first branch.
const oneOfSchema = {
  type: 'object',
  properties: {
    common: { type: 'string', description: 'Common' },
  },
  oneOf: [
    {
      properties: {
        a: { type: 'string', description: 'Branch A' },
        only: {
          type: 'string',
          description: 'Only A',
          enum: ['a-only'],
        },
      },
      required: ['a'],
    },
    {
      properties: {
        b: { type: 'string', description: 'Branch B' },
        only: {
          type: 'string',
          description: 'Only B',
          enum: ['b-only'],
        },
      },
      required: ['b'],
    },
  ],
};

const schemaSets = {
  conditional: [
    {
      uri: 'https://example.com/schemas/conditional.json',
      fileMatch: ['*.json'],
      schema: conditionalSchema,
    },
  ],
  dependent: [
    {
      uri: 'https://example.com/schemas/dependent.json',
      fileMatch: ['*.json'],
      schema: dependentSchema,
    },
  ],
  not: [
    {
      uri: 'https://example.com/schemas/not.json',
      fileMatch: ['*.json'],
      schema: notSchema,
    },
  ],
  anyOf: [
    {
      uri: 'https://example.com/schemas/anyOf.json',
      fileMatch: ['*.json'],
      schema: anyOfSchema,
    },
  ],
  anyOfNot: [
    {
      uri: 'https://example.com/schemas/anyOfNot.json',
      fileMatch: ['*.json'],
      schema: anyOfNotSchema,
    },
  ],
  oneOf: [
    {
      uri: 'https://example.com/schemas/oneOf.json',
      fileMatch: ['*.json'],
      schema: oneOfSchema,
    },
  ],
};

const pristineSchemaSets = JSON.parse(JSON.stringify(schemaSets));

function freshSchemas(setName) {
  return JSON.parse(JSON.stringify(pristineSchemaSets[setName]));
}

// ---------------------------------------------------------------------------
// Fixtures.
// ---------------------------------------------------------------------------
const completionFixtures = [
  // --- if / then / else -----------------------------------------------------
  {
    name: 'if_then_object_keys',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "|"', '}'),
  },
  {
    name: 'if_else_object_keys',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "company",', '  "|"', '}'),
  },
  {
    name: 'if_else_when_condition_missing_keys',
    schemaSet: 'conditional',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'if_then_enum_values',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "personOnly": "|"', '}'),
  },
  {
    name: 'if_else_enum_values',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "company",', '  "companyOnly": "|"', '}'),
  },
  {
    name: 'if_then_default_value',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "personOnly": |', '}'),
  },
  // --- dependentSchemas / dependencies -------------------------------------
  {
    name: 'dependent_absent_keys',
    schemaSet: 'dependent',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'dependent_trigger_keys',
    schemaSet: 'dependent',
    raw: J('{', '  "paymentMethod": "card",', '  "|"', '}'),
  },
  {
    name: 'dependent_chained_trigger_keys',
    schemaSet: 'dependent',
    raw: J(
      '{',
      '  "paymentMethod": "card",',
      '  "cardNumber": "4242",',
      '  "|"',
      '}',
    ),
  },
  {
    name: 'dependent_legacy_dependencies_keys',
    schemaSet: 'dependent',
    raw: J('{', '  "billingAddress": "1 Main St",', '  "|"', '}'),
  },
  {
    name: 'dependent_trigger_value_enum',
    schemaSet: 'dependent',
    raw: J(
      '{',
      '  "paymentMethod": "card",',
      '  "cardholder": "|"',
      '}',
    ),
  },
  {
    name: 'dependent_trigger_absent_value_enum',
    schemaSet: 'dependent',
    raw: J('{', '  "cardholder": "|"', '}'),
  },
  // --- not ------------------------------------------------------------------
  {
    name: 'not_root_keys',
    schemaSet: 'not',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'not_forbidden_present_keys',
    schemaSet: 'not',
    raw: J('{', '  "forbidden": "x",', '  "|"', '}'),
  },
  // --- anyOf best branch ----------------------------------------------------
  {
    name: 'anyof_empty_keys',
    schemaSet: 'anyOf',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'anyof_a_present_keys',
    schemaSet: 'anyOf',
    raw: J('{', '  "a": "a1",', '  "|"', '}'),
  },
  {
    name: 'anyof_b_present_keys',
    schemaSet: 'anyOf',
    raw: J('{', '  "b": "b1",', '  "|"', '}'),
  },
  {
    name: 'anyof_a_present_value_both',
    schemaSet: 'anyOf',
    raw: J('{', '  "a": "a1",', '  "both": "|"', '}'),
  },
  {
    name: 'anyof_b_present_value_both',
    schemaSet: 'anyOf',
    raw: J('{', '  "b": "b1",', '  "both": "|"', '}'),
  },
  {
    name: 'anyof_empty_value_both',
    schemaSet: 'anyOf',
    raw: J('{', '  "both": "|"', '}'),
  },
  {
    name: 'anyof_not_kind_x_keys',
    schemaSet: 'anyOfNot',
    raw: J('{', '  "kind": "x",', '  "|"', '}'),
  },
  {
    name: 'anyof_not_kind_ok_keys',
    schemaSet: 'anyOfNot',
    raw: J('{', '  "kind": "ok",', '  "|"', '}'),
  },
  // --- oneOf ----------------------------------------------------------------
  {
    name: 'oneof_a_present_keys',
    schemaSet: 'oneOf',
    raw: J('{', '  "a": "1",', '  "|"', '}'),
  },
  {
    name: 'oneof_both_present_keys',
    schemaSet: 'oneOf',
    raw: J('{', '  "a": "1",', '  "b": "2",', '  "|"', '}'),
  },
  {
    name: 'oneof_empty_keys',
    schemaSet: 'oneOf',
    raw: J('{', '  "|"', '}'),
  },
  {
    name: 'oneof_value_only_a',
    schemaSet: 'oneOf',
    raw: J('{', '  "a": "1",', '  "only": "|"', '}'),
  },
];

const hoverFixtures = [
  // --- if / then / else -----------------------------------------------------
  {
    name: 'if_then_person_only_key_hover',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "pe|rsonOnly": "alice"', '}'),
  },
  {
    name: 'if_then_person_only_key_hover_when_else',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "company",', '  "pe|rsonOnly": "alice"', '}'),
  },
  {
    name: 'if_else_company_only_key_hover',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "company",', '  "com|panyOnly": "acme"', '}'),
  },
  {
    name: 'if_else_company_only_key_hover_when_then',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "com|panyOnly": "acme"', '}'),
  },
  {
    name: 'if_only_key_hover_when_condition_false',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "company",', '  "if|Only": "x"', '}'),
  },
  {
    name: 'if_only_key_hover_when_condition_true',
    schemaSet: 'conditional',
    raw: J('{', '  "kind": "person",', '  "if|Only": "x"', '}'),
  },
  // --- dependentSchemas / dependencies -------------------------------------
  {
    name: 'dependent_trigger_key_hover',
    schemaSet: 'dependent',
    raw: J('{', '  "paymentMethod": "card",', '  "card|holder": "alice"', '}'),
  },
  {
    name: 'dependent_absent_key_hover',
    schemaSet: 'dependent',
    raw: J('{', '  "card|holder": "alice"', '}'),
  },
  {
    name: 'dependent_chained_key_hover',
    schemaSet: 'dependent',
    raw: J(
      '{',
      '  "paymentMethod": "card",',
      '  "cardNumber": "4242",',
      '  "c|vv": "123"',
      '}',
    ),
  },
  {
    name: 'dependent_legacy_dependencies_key_hover',
    schemaSet: 'dependent',
    raw: J('{', '  "billingAddress": "1 Main St",', '  "z|ip": "12345"', '}'),
  },
  // --- not ------------------------------------------------------------------
  {
    name: 'not_shared_key_hover',
    schemaSet: 'not',
    raw: J('{', '  "sh|ared": "x"', '}'),
  },
  {
    name: 'not_forbidden_key_hover',
    schemaSet: 'not',
    raw: J('{', '  "for|bidden": "x"', '}'),
  },
  // --- anyOf best branch ----------------------------------------------------
  {
    name: 'anyof_a_present_both_key_hover',
    schemaSet: 'anyOf',
    raw: J('{', '  "a": "a1",', '  "b|oth": "x1"', '}'),
  },
  {
    name: 'anyof_b_present_both_key_hover',
    schemaSet: 'anyOf',
    raw: J('{', '  "b": "b1",', '  "b|oth": "y1"', '}'),
  },
  {
    name: 'anyof_empty_both_key_hover',
    schemaSet: 'anyOf',
    raw: J('{', '  "b|oth": "x1"', '}'),
  },
  {
    name: 'anyof_not_kind_x_aonly_key_hover',
    schemaSet: 'anyOfNot',
    raw: J('{', '  "kind": "x",', '  "a|Only": "1"', '}'),
  },
  {
    name: 'anyof_not_kind_ok_aonly_key_hover',
    schemaSet: 'anyOfNot',
    raw: J('{', '  "kind": "ok",', '  "a|Only": "1"', '}'),
  },
  // --- oneOf ----------------------------------------------------------------
  {
    name: 'oneof_a_present_only_key_hover',
    schemaSet: 'oneOf',
    raw: J('{', '  "a": "1",', '  "o|nly": "a-only"', '}'),
  },
  {
    name: 'oneof_both_present_only_key_hover',
    schemaSet: 'oneOf',
    raw: J('{', '  "a": "1",', '  "b": "2",', '  "o|nly": "a-only"', '}'),
  },
];

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------
function createService(setName) {
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
  });
  service.configure({
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(setName),
  });
  return service;
}

async function captureCompletion() {
  const out = [];
  for (const fixture of completionFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = 'file:///test.json';
    const service = createService(fixture.schemaSet);
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(
      doc,
      lspPosition(position),
      jsonDoc,
    );
    out.push({
      name: fixture.name,
      schemaSet: fixture.schemaSet,
      text,
      position,
      uri,
      languageId: 'json',
      schemas: freshSchemas(fixture.schemaSet),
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
    const service = createService(fixture.schemaSet);
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const hover = await service.doHover(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      schemaSet: fixture.schemaSet,
      text,
      position,
      uri,
      languageId: 'json',
      schemas: freshSchemas(fixture.schemaSet),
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

async function main() {
  const completion = await captureCompletion();
  const hover = await captureHover();
  const reference = {
    meta: {
      schema: 'monaco-json-schema-matching-reference/v1',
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
        'test/monaco/languages/json/tools/capture_schema_matching.mjs',
      notes: [
        'Fixtures use one schema association per set (uri under https://example.com/schemas/, fileMatch *.json) so each schema combinator is isolated from the others.',
        'Upstream completion/hover call JSONDocument.getMatchingSchemas(schema.schema, focusOffset), i.e. the full validate() traversal with a SchemaCollector. `if` always contributes matches, `then`/`else` only when the condition validates, `dependentSchemas`/`dependencies` only when the trigger property is present, `not` matches are inverted and filtered out by completion/hover, and `anyOf`/`oneOf` select the best branch by ValidationResult metrics (merging equally valid or equally invalid branches).',
        'Hover contents are normalized to {kind, value}; plain strings become {kind: "plaintext", value}. Hover on an object key is evaluated at its value node, with the hover range still covering the key (upstream jsonHover.js).',
        'Documentation is normalized to {kind, value}; plain strings become {kind: "plaintext", value}.',
      ],
    },
    completion,
    hover,
  };
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  const items = completion.reduce((n, c) => n + c.result.items.length, 0);
  console.log(
    `wrote ${outFile}: ${completion.length} completion cases (${items} items), ` +
      `${hover.length} hover cases`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
