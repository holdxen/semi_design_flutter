#!/usr/bin/env node
// Captures canonical upstream JSON completion/hover/document-color behavior
// for schema *matching* combinators in `JSONDocument.getMatchingSchemas`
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
//   * `unevaluatedProperties` / `unevaluatedItems` — the unevaluated schema's
//     matches drive hover (and value context) for keys/items upstream leaves
//     unprocessed; `false` contributes no match;
//   * `contains` — item validation passes `NoOpSchemaCollector`, so it never
//     contributes item matches (hover contents stay empty); `contains` only
//     marks items processed for `unevaluatedItems` from draft 2020-12 on
//     (2019-09 still matches them through `unevaluatedItems`).
//   * document colors — `findDocumentColors` (`services/jsonDocumentSymbols.js`)
//     runs the same `doc.getMatchingSchemas(schema.schema)` traversal and keeps
//     non-inverted string matches whose schema has `format: "color"` /
//     `"color-hex"`, reporting the whole string node range once per offset.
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

// `unevaluatedProperties`: keys not processed by `properties`, `allOf`,
// `patternProperties`, `additionalProperties`, ... are validated against the
// `unevaluatedProperties` schema, whose matches drive hover and value
// completion for catch-all keys. Keys covered by an `allOf` branch keep that
// branch's schema only.
const unevaluatedPropertiesSchema = {
  type: 'object',
  properties: {
    known: { type: 'number', description: 'Known field' },
    listed: {
      type: 'string',
      description: 'Listed field',
      enum: ['l1', 'l2'],
    },
  },
  allOf: [
    {
      properties: {
        fromAllOf: {
          type: 'string',
          description: 'From allOf',
          enum: ['a1', 'a2'],
        },
      },
    },
  ],
  unevaluatedProperties: {
    type: 'string',
    description: 'Catch-all field',
    enum: ['x', 'y'],
    enumDescriptions: ['X choice', 'Y choice'],
  },
};

// `unevaluatedItems`: items past `prefixItems` are validated against the
// `unevaluatedItems` schema, whose matches drive hover and value completion
// (upstream passes the collector through, jsonParser.js:736).
const unevaluatedItemsSchema = {
  type: 'array',
  prefixItems: [
    {
      type: 'number',
      description: 'First item',
    },
  ],
  unevaluatedItems: {
    type: 'string',
    description: 'Rest item',
    enum: ['aa', 'bb'],
    enumDescriptions: ['AA choice', 'BB choice'],
  },
};

// `contains`: upstream validates each item with `NoOpSchemaCollector`
// (jsonParser.js:697), so item matches from `contains` never reach completion
// or hover. The first item still gets its `prefixItems` match.
const containsOnlySchema = {
  type: 'array',
  prefixItems: [
    {
      type: 'string',
      description: 'First item',
      enum: ['first'],
    },
  ],
  contains: {
    type: 'string',
    description: 'Contains only',
    enum: ['a', 'b'],
    enumDescriptions: ['A choice', 'B choice'],
  },
};

// Draft-dependent processed-item tracking for `unevaluatedItems`: index 0 is
// processed by `items` (2019-09) / `prefixItems` (2020-12); index 1 is left to
// `unevaluatedItems`. Under 2019-09 `contains` does not mark matching items
// processed, so index 1 is additionally validated (and matched) by
// `unevaluatedItems` (contributing `u1` to value completion); under 2020-12
// `contains` marks the matching index 1 processed, so only the positional
// schema matches.
const unevaluatedItemsDraft2019Schema = {
  $schema: 'https://json-schema.org/draft/2019-09/schema',
  type: 'array',
  items: [
    {
      type: 'string',
      description: 'Positional item',
      enum: ['p1'],
    },
  ],
  contains: { type: 'string' },
  unevaluatedItems: {
    type: 'string',
    description: 'Unevaluated 2019 item',
    enum: ['u1'],
  },
};

const unevaluatedItemsDraft2020Schema = {
  $schema: 'https://json-schema.org/draft/2020-12/schema',
  type: 'array',
  prefixItems: [
    {
      type: 'string',
      description: 'Positional item',
      enum: ['p1'],
    },
  ],
  contains: { type: 'string' },
  unevaluatedItems: {
    type: 'string',
    description: 'Unevaluated 2020 item',
    enum: ['u1'],
  },
};

const colorString = { type: 'string', format: 'color' };
const colorHexString = { type: 'string', format: 'color-hex' };

// ---------------------------------------------------------------------------
// Multiple `fileMatch` schemas. Upstream `JSONSchemaService.createCombinedSchema`
// (`services/jsonSchemaService.js`: several `getSchemaURIsForResource` results
// become `{allOf: schemaIds.map(id => ({$ref: id}))}`) hands completion, hover
// and `findDocumentColors` ONE resolved schema: the synthetic allOf root. That
// wrapper has no `$schema`, so `getSchemaDraft` falls back to 2020-12 and the
// branches' own draft declarations no longer select the array-item keywords.
// A single matched schema is returned unchanged and keeps its own draft.
// ---------------------------------------------------------------------------

// Draft-07 array-form `items` + `additionalItems` whose item schemas are
// objects. Alone (draft-07) the item object nodes are matched, so completion
// inside them offers `properties` keys/enums and hover shows their
// descriptions. Combined with a second `fileMatch` schema the 2020-12 wrapper
// ignores array-form `items`/`additionalItems`, so the item objects are not
// matched at all and those proposals/hover descriptions disappear.
const combinedDraft07ItemsSchema = {
  $schema: 'http://json-schema.org/draft-07/schema#',
  type: 'object',
  properties: {
    headers: {
      type: 'array',
      items: [
        {
          type: 'object',
          properties: {
            name: {
              type: 'string',
              description: 'Draft-07 header name',
              enum: ['accept'],
              enumDescriptions: ['Accept header'],
            },
            value: { type: 'string', description: 'Draft-07 header value' },
          },
          required: ['name'],
        },
      ],
      additionalItems: {
        type: 'object',
        properties: {
          fallback: {
            type: 'string',
            description: 'Draft-07 additional fallback',
            enum: ['fb'],
          },
        },
      },
    },
    kind: { type: 'string', description: 'Draft-07 kind' },
  },
};

const combinedDraft07ItemsDummySchema = {
  type: 'object',
  properties: {
    other: { type: 'string', description: 'Other field' },
  },
};

// Draft-07 array-form `items` + `additionalItems` + `unevaluatedItems` on a
// root array. Alone (draft-07) index 0 is matched by `items[0]` and the rest by
// `additionalItems`, so `unevaluatedItems` contributes nothing. Combined with
// another schema, the 2020-12 wrapper ignores array-form `items` and leaves
// every item unprocessed, so `unevaluatedItems` matches every item instead.
const combinedDraft07UnevaluatedItemsSchema = {
  $schema: 'http://json-schema.org/draft-07/schema#',
  type: 'array',
  items: [
    {
      type: 'string',
      description: 'Draft-07 positional item',
      enum: ['p1'],
    },
  ],
  additionalItems: {
    type: 'string',
    description: 'Draft-07 additional item',
    enum: ['a1'],
  },
  unevaluatedItems: {
    type: 'string',
    description: 'Unevaluated rest item',
    enum: ['u1'],
  },
};

const combinedDraft07UnevaluatedItemsDummySchema = { type: 'array' };

// Two independent schema branches, each with its own `anyOf`/`oneOf` branch
// selection and `dependentSchemas` trigger. Combined through the allOf wrapper
// the per-branch best-branch selection / dependency matches must be unchanged
// (each branch still runs its own `ValidationResult`).
const combinedCombinatorsASchema = {
  type: 'object',
  properties: {
    kind: { type: 'string' },
    both: { type: 'string', description: 'Root both from A' },
  },
  anyOf: [
    {
      properties: {
        a: { type: 'string', description: 'A branch', enum: ['a1'] },
        both: { type: 'string', description: 'Choice A', enum: ['xa'] },
      },
      required: ['a'],
    },
    {
      properties: {
        b: { type: 'string', description: 'B branch', enum: ['b1'] },
        both: { type: 'string', description: 'Choice B', enum: ['xb'] },
      },
      required: ['b'],
    },
  ],
  dependentSchemas: {
    kind: {
      properties: {
        dep: {
          type: 'string',
          description: 'Dependent from A',
          enum: ['d1'],
        },
      },
    },
  },
};

const combinedCombinatorsBSchema = {
  type: 'object',
  properties: {
    other: { type: 'string', description: 'Other field' },
  },
  oneOf: [
    {
      properties: {
        c: { type: 'string', description: 'C branch', enum: ['c1'] },
        shared: {
          type: 'string',
          description: 'Shared C',
          enum: ['sc'],
        },
      },
      required: ['c'],
    },
    {
      properties: {
        d: { type: 'string', description: 'D branch', enum: ['d1'] },
        shared: {
          type: 'string',
          description: 'Shared D',
          enum: ['sd'],
        },
      },
      required: ['d'],
    },
  ],
};

// Draft-07 color schemas under the multi-`fileMatch` wrapper. `items` items
// are objects holding color strings, so a draft-07 single-schema match finds
// both the `items[0]` color and the `additionalItems` color; the combined
// 2020-12 wrapper ignores array-form `items`/`additionalItems` and finds none.
const combinedDraft07ItemsColorsSchema = {
  $schema: 'http://json-schema.org/draft-07/schema#',
  type: 'object',
  properties: {
    headers: {
      type: 'array',
      items: [
        {
          type: 'object',
          properties: { color: colorString },
        },
      ],
      additionalItems: {
        type: 'object',
        properties: { extra: colorHexString },
      },
    },
  },
};

// Root draft-07 color array with `unevaluatedItems`: alone only `items[0]`
// matches (additionalItems === false consumes the rest without a match); the
// combined 2020-12 wrapper drops array-form items and matches every item with
// `unevaluatedItems`.
const combinedDraft07UnevaluatedItemsColorsSchema = {
  $schema: 'http://json-schema.org/draft-07/schema#',
  type: 'array',
  items: [colorString],
  additionalItems: false,
  unevaluatedItems: colorHexString,
};

// ---------------------------------------------------------------------------
// Document color schemas. Each combinator gets its own set so these fixtures
// stay isolated and the completion/hover sets above remain unchanged.
// `findDocumentColors` uses the same matching traversal and only filters
// non-inverted string matches whose schema has `format: color`/`color-hex`.
// ---------------------------------------------------------------------------
const conditionalColorsSchema = {
  type: 'object',
  properties: {
    kind: { type: 'string' },
    root: colorString,
  },
  if: {
    properties: {
      kind: { const: 'person' },
      ifOnly: colorHexString,
    },
  },
  then: {
    properties: {
      thenOnly: colorString,
      root: colorString,
    },
  },
  else: {
    properties: {
      elseOnly: colorString,
      root: colorString,
    },
  },
};

const dependentColorsSchema = {
  type: 'object',
  properties: {
    paymentMethod: { type: 'string' },
    billing: { type: 'string' },
  },
  dependentSchemas: {
    paymentMethod: {
      properties: {
        cardColor: colorString,
      },
    },
  },
  dependencies: {
    billing: {
      properties: {
        zipColor: colorHexString,
      },
    },
  },
};

const notColorsSchema = {
  type: 'object',
  properties: {
    allowed: colorString,
    shared: colorString,
  },
  not: {
    properties: {
      forbidden: colorString,
      inner: colorHexString,
      shared: colorString,
    },
    required: ['forbidden'],
  },
};

const anyOfColorsSchema = {
  type: 'object',
  properties: {
    common: colorString,
  },
  anyOf: [
    {
      properties: {
        a: { type: 'string' },
        aColor: colorString,
        both: colorString,
      },
      required: ['a'],
    },
    {
      properties: {
        b: { type: 'string' },
        bColor: colorString,
        both: colorString,
      },
      required: ['b'],
    },
  ],
};

const oneOfColorsSchema = {
  type: 'object',
  properties: {
    common: colorString,
  },
  oneOf: [
    {
      properties: {
        a: { type: 'string' },
        aColor: colorString,
        only: colorString,
      },
      required: ['a'],
    },
    {
      properties: {
        b: { type: 'string' },
        bColor: colorString,
        only: colorString,
      },
      required: ['b'],
    },
  ],
};

const unevaluatedPropertiesColorsSchema = {
  type: 'object',
  properties: {
    known: colorString,
  },
  allOf: [
    {
      properties: {
        fromAllOf: colorString,
      },
    },
  ],
  unevaluatedProperties: colorHexString,
};

const unevaluatedPropertiesFalseColorsSchema = {
  type: 'object',
  properties: {
    known: colorString,
  },
  unevaluatedProperties: false,
};

const unevaluatedItemsColorsSchema = {
  type: 'array',
  prefixItems: [{ type: 'number' }],
  unevaluatedItems: colorString,
};

const containsColorsSchema = {
  type: 'array',
  items: { type: 'string' },
  contains: colorString,
};

const itemsDraft2019ColorsSchema = {
  $schema: 'https://json-schema.org/draft/2019-09/schema',
  type: 'array',
  items: [colorString],
};

const combinedDraft2019ColorsDummySchema = { type: 'array' };

const combinedObjectColorsASchema = {
  type: 'object',
  properties: { a: colorString },
};

const combinedObjectColorsBSchema = {
  type: 'object',
  properties: { b: colorHexString },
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
  unevaluatedProperties: [
    {
      uri: 'https://example.com/schemas/unevaluatedProperties.json',
      fileMatch: ['*.json'],
      schema: unevaluatedPropertiesSchema,
    },
  ],
  unevaluatedItems: [
    {
      uri: 'https://example.com/schemas/unevaluatedItems.json',
      fileMatch: ['*.json'],
      schema: unevaluatedItemsSchema,
    },
  ],
  containsOnly: [
    {
      uri: 'https://example.com/schemas/containsOnly.json',
      fileMatch: ['*.json'],
      schema: containsOnlySchema,
    },
  ],
  unevaluatedItemsDraft2019: [
    {
      uri: 'https://example.com/schemas/unevaluatedItemsDraft2019.json',
      fileMatch: ['*.json'],
      schema: unevaluatedItemsDraft2019Schema,
    },
  ],
  unevaluatedItemsDraft2020: [
    {
      uri: 'https://example.com/schemas/unevaluatedItemsDraft2020.json',
      fileMatch: ['*.json'],
      schema: unevaluatedItemsDraft2020Schema,
    },
  ],
  conditionalColors: [
    {
      uri: 'https://example.com/schemas/conditionalColors.json',
      fileMatch: ['*.json'],
      schema: conditionalColorsSchema,
    },
  ],
  dependentColors: [
    {
      uri: 'https://example.com/schemas/dependentColors.json',
      fileMatch: ['*.json'],
      schema: dependentColorsSchema,
    },
  ],
  notColors: [
    {
      uri: 'https://example.com/schemas/notColors.json',
      fileMatch: ['*.json'],
      schema: notColorsSchema,
    },
  ],
  anyOfColors: [
    {
      uri: 'https://example.com/schemas/anyOfColors.json',
      fileMatch: ['*.json'],
      schema: anyOfColorsSchema,
    },
  ],
  oneOfColors: [
    {
      uri: 'https://example.com/schemas/oneOfColors.json',
      fileMatch: ['*.json'],
      schema: oneOfColorsSchema,
    },
  ],
  unevaluatedPropertiesColors: [
    {
      uri: 'https://example.com/schemas/unevaluatedPropertiesColors.json',
      fileMatch: ['*.json'],
      schema: unevaluatedPropertiesColorsSchema,
    },
  ],
  unevaluatedPropertiesFalseColors: [
    {
      uri: 'https://example.com/schemas/unevaluatedPropertiesFalseColors.json',
      fileMatch: ['*.json'],
      schema: unevaluatedPropertiesFalseColorsSchema,
    },
  ],
  unevaluatedItemsColors: [
    {
      uri: 'https://example.com/schemas/unevaluatedItemsColors.json',
      fileMatch: ['*.json'],
      schema: unevaluatedItemsColorsSchema,
    },
  ],
  containsColors: [
    {
      uri: 'https://example.com/schemas/containsColors.json',
      fileMatch: ['*.json'],
      schema: containsColorsSchema,
    },
  ],
  itemsDraft2019Colors: [
    {
      uri: 'https://example.com/schemas/itemsDraft2019Colors.json',
      fileMatch: ['*.json'],
      schema: itemsDraft2019ColorsSchema,
    },
  ],
  combinedDraft2019Colors: [
    {
      uri: 'https://example.com/schemas/itemsDraft2019Colors.json',
      fileMatch: ['*.json'],
      schema: itemsDraft2019ColorsSchema,
    },
    {
      uri: 'https://example.com/schemas/combinedDraft2019Dummy.json',
      fileMatch: ['*.json'],
      schema: combinedDraft2019ColorsDummySchema,
    },
  ],
  combinedObjectColors: [
    {
      uri: 'https://example.com/schemas/combinedObjectA.json',
      fileMatch: ['*.json'],
      schema: combinedObjectColorsASchema,
    },
    {
      uri: 'https://example.com/schemas/combinedObjectB.json',
      fileMatch: ['*.json'],
      schema: combinedObjectColorsBSchema,
    },
  ],
  // --- several fileMatch schemas: upstream's synthetic allOf root ----------
  combinedDraft07Items: [
    {
      uri: 'https://example.com/schemas/combinedDraft07Items.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07ItemsSchema,
    },
    {
      uri: 'https://example.com/schemas/combinedDraft07ItemsDummy.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07ItemsDummySchema,
    },
  ],
  combinedDraft07UnevaluatedItems: [
    {
      uri:
        'https://example.com/schemas/combinedDraft07UnevaluatedItems.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07UnevaluatedItemsSchema,
    },
    {
      uri:
        'https://example.com/schemas/combinedDraft07UnevaluatedItemsDummy.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07UnevaluatedItemsDummySchema,
    },
  ],
  combinedCombinators: [
    {
      uri: 'https://example.com/schemas/combinedCombinatorsA.json',
      fileMatch: ['*.json'],
      schema: combinedCombinatorsASchema,
    },
    {
      uri: 'https://example.com/schemas/combinedCombinatorsB.json',
      fileMatch: ['*.json'],
      schema: combinedCombinatorsBSchema,
    },
  ],
  combinedDraft07ItemsColors: [
    {
      uri: 'https://example.com/schemas/combinedDraft07ItemsColors.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07ItemsColorsSchema,
    },
    {
      uri: 'https://example.com/schemas/combinedDraft07ItemsColorsDummy.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07ItemsDummySchema,
    },
  ],
  combinedDraft07UnevaluatedItemsColors: [
    {
      uri:
        'https://example.com/schemas/combinedDraft07UnevaluatedItemsColors.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07UnevaluatedItemsColorsSchema,
    },
    {
      uri:
        'https://example.com/schemas/combinedDraft07UnevaluatedItemsColorsDummy.json',
      fileMatch: ['*.json'],
      schema: combinedDraft07UnevaluatedItemsDummySchema,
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
  // --- unevaluatedProperties / unevaluatedItems / contains -----------------
  {
    name: 'unevaluated_properties_extra_value_enum',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "extra": "|"', '}'),
  },
  {
    name: 'unevaluated_properties_known_value_enum',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "listed": "|"', '}'),
  },
  {
    name: 'unevaluated_properties_from_allOf_value_enum',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "fromAllOf": "|"', '}'),
  },
  {
    name: 'unevaluated_items_rest_value_enum',
    schemaSet: 'unevaluatedItems',
    raw: J('[5, "|"]'),
  },
  {
    name: 'contains_only_second_item_value_enum',
    schemaSet: 'containsOnly',
    raw: J('["first", "|"]'),
  },
  {
    name: 'contains_only_first_item_value_enum',
    schemaSet: 'containsOnly',
    raw: J('["|", "a"]'),
  },
  // 2019-09: contains does not mark the item processed, so `unevaluatedItems`
  // additionally matches it and contributes `u1`.
  {
    name: 'unevaluated_items_draft2019_contains_not_processed_enum',
    schemaSet: 'unevaluatedItemsDraft2019',
    raw: J('["p1", "|"]'),
  },
  // 2020-12: contains marks the item processed, so only `items`/`prefixItems`
  // contributes `p1`.
  {
    name: 'unevaluated_items_draft2020_contains_processed_enum',
    schemaSet: 'unevaluatedItemsDraft2020',
    raw: J('["p1", "|"]'),
  },
  // --- several fileMatch schemas: upstream synthetic allOf wrapper ---------
  // Draft-07 array-form `items` object: a single matched schema matches the
  // item object and offers its `properties` keys; the combined wrapper uses
  // the 2020-12 default, drops array-form items, and the item object gets no
  // schema property proposals.
  {
    name: 'combined_file_match_draft07_item_object_keys',
    schemaSet: 'combinedDraft07Items',
    raw: J('{', '  "headers": [', '    {', '      "|"', '    }', '  ]', '}'),
  },
  {
    name: 'combined_file_match_draft07_item_object_value_enum',
    schemaSet: 'combinedDraft07Items',
    raw: J('{', '  "headers": [', '    {', '      "name": "|"', '    }', '  ]', '}'),
  },
  // Draft-07 `additionalItems` object at index 1: matched alone, not under
  // the 2020-12 wrapper.
  {
    name: 'combined_file_match_draft07_additional_item_object_keys',
    schemaSet: 'combinedDraft07Items',
    raw: J(
      '{',
      '  "headers": [',
      '    {"name": "accept"},',
      '    {',
      '      "|"',
      '    }',
      '  ]',
      '}',
    ),
  },
  // `anyOf`/`oneOf`/`dependentSchemas` in independent branches stay selected
  // per branch when combined: branch A's `a` selects `both` -> `xa`; branch
  // B's `c` selects `shared` -> `sc`; the `kind` trigger enables `dep`.
  {
    name: 'combined_file_match_combinators_value_enums',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "both": "|"',
      '}',
    ),
  },
  {
    name: 'combined_file_match_combinators_oneof_value_enum',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "shared": "|"',
      '}',
    ),
  },
  {
    name: 'combined_file_match_combinators_dependent_value_enum',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "dep": "|"',
      '}',
    ),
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
  // --- unevaluatedProperties / unevaluatedItems / contains -----------------
  {
    name: 'unevaluated_properties_extra_key_hover',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "ex|tra": "x"', '}'),
  },
  {
    name: 'unevaluated_properties_known_key_hover',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "kn|own": 1', '}'),
  },
  {
    name: 'unevaluated_properties_from_allOf_key_hover',
    schemaSet: 'unevaluatedProperties',
    raw: J('{', '  "from|AllOf": "a1"', '}'),
  },
  {
    name: 'unevaluated_items_rest_item_hover',
    schemaSet: 'unevaluatedItems',
    raw: J('[5, "|bb"]'),
  },
  {
    name: 'unevaluated_items_first_item_hover',
    schemaSet: 'unevaluatedItems',
    raw: J('[|5, "bb"]'),
  },
  {
    name: 'contains_only_second_item_hover',
    schemaSet: 'containsOnly',
    raw: J('["first", "|a"]'),
  },
  {
    name: 'contains_only_first_item_hover',
    schemaSet: 'containsOnly',
    raw: J('["|first", "a"]'),
  },
  // 2019-09: the second item is not processed by `contains`, so the
  // `unevaluatedItems` schema matches it and supplies its hover description.
  {
    name: 'unevaluated_items_draft2019_second_item_hover',
    schemaSet: 'unevaluatedItemsDraft2019',
    raw: J('["p1", "|u1"]'),
  },
  // 2020-12: `contains` marks the matching second item processed, so it has
  // no `unevaluatedItems` match (hover contents are empty).
  {
    name: 'unevaluated_items_draft2020_second_item_hover',
    schemaSet: 'unevaluatedItemsDraft2020',
    raw: J('["p1", "|u1"]'),
  },
  // --- several fileMatch schemas: upstream synthetic allOf wrapper ---------
  // Draft-07 array-form `items` object: alone the item object node is matched
  // (`Draft-07 header name`); under the 2020-12 combined wrapper it is not.
  {
    name: 'combined_file_match_draft07_item_key_hover',
    schemaSet: 'combinedDraft07Items',
    raw: J(
      '{',
      '  "headers": [',
      '    {',
      '      "na|me": "accept"',
      '    }',
      '  ]',
      '}',
    ),
  },
  {
    name: 'combined_file_match_draft07_item_value_hover',
    schemaSet: 'combinedDraft07Items',
    raw: J(
      '{',
      '  "headers": [',
      '    {',
      '      "name": "ac|cept"',
      '    }',
      '  ]',
      '}',
    ),
  },
  // Draft-07 `additionalItems` object at index 1 is matched alone, not under
  // the combined 2020-12 wrapper.
  {
    name: 'combined_file_match_draft07_additional_item_key_hover',
    schemaSet: 'combinedDraft07Items',
    raw: J(
      '{',
      '  "headers": [',
      '    {"name": "accept"},',
      '    {',
      '      "fall|back": "fb"',
      '    }',
      '  ]',
      '}',
    ),
  },
  // Root draft-07 array: alone the second item is matched by `additionalItems`
  // (`Draft-07 additional item`); under the 2020-12 combined wrapper array-form
  // `items` are ignored and `unevaluatedItems` matches every item
  // (`Unevaluated rest item`).
  {
    name: 'combined_file_match_draft07_unevaluated_first_item_hover',
    schemaSet: 'combinedDraft07UnevaluatedItems',
    raw: J('["|p1", "a1"]'),
  },
  {
    name: 'combined_file_match_draft07_unevaluated_second_item_hover',
    schemaSet: 'combinedDraft07UnevaluatedItems',
    raw: J('["p1", "|a1"]'),
  },
  // `anyOf`/`oneOf`/`dependentSchemas` across independent branches: hover
  // picks the selected branch descriptions (`Choice A`, `Shared C`) and the
  // trigger-enabled dependency (`Dependent from A`).
  {
    name: 'combined_file_match_combinators_anyof_hover',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "both": "|xa"',
      '}',
    ),
  },
  {
    name: 'combined_file_match_combinators_oneof_hover',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "sh|ared": "sc"',
      '}',
    ),
  },
  {
    name: 'combined_file_match_combinators_dependent_hover',
    schemaSet: 'combinedCombinators',
    raw: J(
      '{',
      '  "a": "a1",',
      '  "c": "c1",',
      '  "kind": "x",',
      '  "de|p": "d1"',
      '}',
    ),
  },
];

// ---------------------------------------------------------------------------
// Document color fixtures (`findDocumentColors`).
// ---------------------------------------------------------------------------
const colorFixtures = [
  // --- if / then / else -----------------------------------------------------
  {
    name: 'colors_if_then_branch',
    schemaSet: 'conditionalColors',
    text: J(
      '{',
      '  "kind": "person",',
      '  "root": "#404040",',
      '  "ifOnly": "#101010",',
      '  "thenOnly": "#202020",',
      '  "elseOnly": "#303030"',
      '}',
    ),
  },
  {
    name: 'colors_if_else_branch',
    schemaSet: 'conditionalColors',
    text: J(
      '{',
      '  "kind": "company",',
      '  "root": "#404040",',
      '  "ifOnly": "#101010",',
      '  "thenOnly": "#202020",',
      '  "elseOnly": "#303030"',
      '}',
    ),
  },
  // --- dependentSchemas / dependencies -------------------------------------
  {
    name: 'colors_dependent_triggers_present',
    schemaSet: 'dependentColors',
    text: J(
      '{',
      '  "paymentMethod": "card",',
      '  "billing": "1 Main St",',
      '  "cardColor": "#111111",',
      '  "zipColor": "#222222"',
      '}',
    ),
  },
  {
    name: 'colors_dependent_triggers_absent',
    schemaSet: 'dependentColors',
    text: J(
      '{',
      '  "cardColor": "#111111",',
      '  "zipColor": "#222222"',
      '}',
    ),
  },
  // --- not ------------------------------------------------------------------
  {
    name: 'colors_not_forbidden_absent',
    schemaSet: 'notColors',
    text: J(
      '{',
      '  "allowed": "#111111",',
      '  "shared": "#222222",',
      '  "inner": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_not_forbidden_present',
    schemaSet: 'notColors',
    text: J(
      '{',
      '  "allowed": "#111111",',
      '  "shared": "#222222",',
      '  "forbidden": "#333333",',
      '  "inner": "#444444"',
      '}',
    ),
  },
  // --- anyOf best branch / merge -------------------------------------------
  {
    name: 'colors_anyof_a_only',
    schemaSet: 'anyOfColors',
    text: J(
      '{',
      '  "common": "#010101",',
      '  "a": "1",',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "both": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_anyof_b_only',
    schemaSet: 'anyOfColors',
    text: J(
      '{',
      '  "b": "1",',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "both": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_anyof_both_branches_valid',
    schemaSet: 'anyOfColors',
    text: J(
      '{',
      '  "a": "1",',
      '  "b": "2",',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "both": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_anyof_no_branch_valid',
    schemaSet: 'anyOfColors',
    text: J(
      '{',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "both": "#333333"',
      '}',
    ),
  },
  // --- oneOf -----------------------------------------------------------------
  {
    name: 'colors_oneof_a_only',
    schemaSet: 'oneOfColors',
    text: J(
      '{',
      '  "a": "1",',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "only": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_oneof_both_branches_valid',
    schemaSet: 'oneOfColors',
    text: J(
      '{',
      '  "a": "1",',
      '  "b": "2",',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "only": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_oneof_no_branch_valid',
    schemaSet: 'oneOfColors',
    text: J(
      '{',
      '  "aColor": "#111111",',
      '  "bColor": "#222222",',
      '  "only": "#333333"',
      '}',
    ),
  },
  // --- unevaluatedProperties / unevaluatedItems / contains ------------------
  {
    name: 'colors_unevaluated_properties',
    schemaSet: 'unevaluatedPropertiesColors',
    text: J(
      '{',
      '  "known": "#111111",',
      '  "fromAllOf": "#222222",',
      '  "extra": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_unevaluated_properties_false',
    schemaSet: 'unevaluatedPropertiesFalseColors',
    text: J(
      '{',
      '  "known": "#111111",',
      '  "extra": "#333333"',
      '}',
    ),
  },
  {
    name: 'colors_unevaluated_items',
    schemaSet: 'unevaluatedItemsColors',
    text: '[1, "#111111", "#222222"]',
  },
  {
    name: 'colors_contains_no_matches',
    schemaSet: 'containsColors',
    text: '["#111111"]',
  },
  {
    name: 'colors_draft2019_items_array',
    schemaSet: 'itemsDraft2019Colors',
    text: '["#111111"]',
  },
  // With several associated schemas upstream combines them into a synthetic
  // `{allOf: [...]}` root that has no `$schema` (2020-12 default), so the
  // draft-2019 array-form `items` above no longer contributes.
  {
    name: 'colors_combined_draft2019_uses_2020_wrapper',
    schemaSet: 'combinedDraft2019Colors',
    text: '["#111111"]',
  },
  {
    name: 'colors_combined_file_match_schemas',
    schemaSet: 'combinedObjectColors',
    text: '{"a": "#111111", "b": "#222222"}',
  },
  // --- several fileMatch schemas: upstream synthetic allOf wrapper ---------
  // Draft-07 array-form `items`/`additionalItems` color objects: a single
  // matched schema colors both strings; the combined 2020-12 wrapper ignores
  // array-form items and matches neither item object.
  {
    name: 'colors_combined_draft07_items_ignored_by_wrapper',
    schemaSet: 'combinedDraft07ItemsColors',
    text: '{"headers": [{"color": "#111111"}, {"extra": "#222222"}]}',
  },
  // Root draft-07 color array with `unevaluatedItems`: alone only index 0
  // matches `items[0]` (additionalItems === false consumes index 1); the
  // combined 2020-12 wrapper drops array-form items and matches both items
  // through `unevaluatedItems`.
  {
    name: 'colors_combined_draft07_unevaluated_items',
    schemaSet: 'combinedDraft07UnevaluatedItemsColors',
    text: '["#111111", "#222222"]',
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

async function captureColors() {
  const out = [];
  for (const fixture of colorFixtures) {
    const uri = 'file:///test.json';
    const service = createService(fixture.schemaSet);
    const doc = TextDocument.create(uri, 'json', 1, fixture.text);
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
      schemaSet: fixture.schemaSet,
      text: fixture.text,
      uri,
      languageId: 'json',
      schemas: freshSchemas(fixture.schemaSet),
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

async function main() {
  const completion = await captureCompletion();
  const hover = await captureHover();
  const colors = await captureColors();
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
        'Most fixture sets use one schema association (uri under https://example.com/schemas/, fileMatch *.json) so each schema combinator is isolated from the others. The `combined*` sets (`combinedDraft07Items`, `combinedDraft07UnevaluatedItems`, `combinedCombinators`, `combinedDraft07ItemsColors`, `combinedDraft07UnevaluatedItemsColors`) register TWO fileMatch schemas so upstream createCombinedSchema (jsonSchemaService.js: createCombinedSchema / getSchemaForResource) returns a synthetic `{allOf: [{$ref: id1}, {$ref: id2}]}` resolved root. The wrapper has no `$schema`, so getSchemaDraft falls back to 2020-12: a draft-07 branch\'s array-form `items`/`additionalItems` and its draft-dependent `unevaluatedItems`/contains processing are ignored, and every unprocessed item is matched by the branch\'s `unevaluatedItems` instead. Completion/hover consume that combined root like upstream (`doc.getMatchingSchemas(schema.schema, ...)`), so they see the same draft reset; colors already did.',
        'Upstream completion/hover call JSONDocument.getMatchingSchemas(schema.schema, focusOffset), i.e. the full validate() traversal with a SchemaCollector. `if` always contributes matches, `then`/`else` only when the condition validates, `dependentSchemas`/`dependencies` only when the trigger property is present, `not` matches are inverted and filtered out by completion/hover, and `anyOf`/`oneOf` select the best branch by ValidationResult metrics (merging equally valid or equally invalid branches).',
        '`contains` validates items with NoOpSchemaCollector, so its sub-schema matches never reach completion/hover; `unevaluatedItems`/`unevaluatedProperties` validate unprocessed values with the collector (so their schema matches do contribute, and `false` contributes none); `contains` marks matching items processed only from draft 2020-12 on.',
        'Hover contents are normalized to {kind, value}; plain strings become {kind: "plaintext", value}. Hover on an object key is evaluated at its value node, with the hover range still covering the key (upstream jsonHover.js).',
        'Documentation is normalized to {kind, value}; plain strings become {kind: "plaintext", value}.',
        'Document colors are captured from findDocumentColors: upstream calls doc.getMatchingSchemas(schema.schema) (the same full validation traversal with a SchemaCollector) and keeps matches where !s.inverted, schema.format is color/color-hex and node.type is string. The first format-matching schema per node offset wins (visitedNode); the range covers the whole string node including quotes and the value is parsed by colorFromHex.',
        'Color fixtures pin the matching consequences: if-subschema matches always contribute (then/else only for the selected branch); not matches are inverted and skipped; dependentSchemas/dependencies only contribute when their trigger property is present; anyOf/oneOf merge equally valid or equally invalid branches and otherwise keep the best branch; unevaluatedProperties/unevaluatedItems contribute matches for unprocessed keys/items and false contributes none; contains validates with NoOpSchemaCollector so it never contributes colors; draft-2019-09 array-form items contributes colors.',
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
