#!/usr/bin/env node
// Captures canonical upstream JSON Schema *transitive remote `$ref`* behavior
// for the Dart JSON language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11`
//   * `JSONSchemaService.resolveSchemaContent` -> `resolveExternalLink`
//     (services/jsonSchemaService.js:368-383): a remote schema referenced by
//     `$ref` is fetched through `getOrAddSchemaHandle(uri).getUnresolvedSchema()`
//     (`loadSchema`), its referenced section is merged, and `resolveRefs` is
//     called with the *referenced* handle as parent. Relative `$ref`s inside
//     that schema therefore resolve against the referenced schema's handle URI
//     (the absolute URL it was requested/registered under), never against the
//     original document URI and not against `$id` (only `$id: '#anchor'` is an
//     anchor; relative refs ignore `$id` as a base in 5.3.11).
//   * `resolveSchemaContent` starts external links in LIFO `traverseNodes`
//     order and awaits `Promise.all(openPromises)`; nested external links in a
//     merged subtree are started once the target load settles. The `requests`
//     arrays below lock that order for the fake host.
//   * `handle.dependencies.add(uri)` + `onResourceChange(uri)` walks dependents
//     transitively: with `A -> B -> C`, resetting B re-requests A and B but
//     keeps C cached, while resetting C clears A, B and C.
//   * Only the referenced fragment's merged subtree is traversed:
//     `B#/definitions/used` does not load a remote referenced by another
//     section of B.
//   * Cycles through properties (`A -> B -> A`) and root-level `$ref` cycles
//     terminate in upstream (the port keeps its `_maxLinkDepth` guard for
//     pathological shapes).
//
// Each fixture carries a `request` map of the schema texts the fake host
// returns (or throws for). The Dart tests replay the same fake host and compare
// diagnostics / completion / hover / color results, the requested URI sequence
// and the reset results.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_transitive.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_transitive.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. All coordinates are 1-based
// (Monaco/Flutter convention); upstream LSP coordinates are 0-based and
// shifted by +1.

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
  'upstream_json_schema_transitive_reference.json',
);

const J = (...lines) => lines.join('\n');

// Mirrors `workspaceContext` in
// `extensions/json-language-features/server/src/jsonServer.ts` (and the Dart
// port's default `resolveJsonSchemaRelativePath`).
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

const P = 'file:///work/project';
const S = `${P}/schemas`;
const A = `${S}/a.json`;
const B = `${S}/b.json`;
const NESTED_B = `${S}/nested/b.json`;
const C = `${S}/c.json`;
const ABS_A = 'https://example.com/schemas/a.json';
const ABS_B = 'https://example.com/schemas/b.json';
const ABS_C = 'https://other.example.com/lib/c.json';
const configUri = `${P}/config.json`;

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function severityName(severity) {
  switch (severity) {
    case 1:
      return 'error';
    case 2:
      return 'warning';
    case 3:
      return 'info';
    case 4:
      return 'hint';
    default:
      return String(severity);
  }
}

function normalizeMarkup(markup) {
  if (markup === undefined || markup === null) return null;
  if (typeof markup === 'string') {
    return { kind: 'plaintext', value: markup };
  }
  return { kind: markup.kind, value: markup.value };
}

function lspPosition([line, column]) {
  return { line: line - 1, character: column - 1 };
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

// `request[uri]` is `{ content }`, `{ throwString: 'HTTP 404' }`,
// `{ throwError: 'HTTP 500.' }` or `{ throwObject: '...' }`.
function makeRequestService(requestMap, calls) {
  return async (uri) => {
    calls.push(uri);
    const entry = requestMap ? requestMap[uri] : undefined;
    if (!entry) throw new Error(`unexpected schema request: ${uri}`);
    if ('throwString' in entry) throw entry.throwString;
    if ('throwError' in entry) throw new Error(entry.throwError);
    if ('throwObject' in entry) {
      const text = entry.throwObject;
      throw {
        toString() {
          return text;
        },
      };
    }
    return entry.content;
  };
}

function freshSchemas(schemas) {
  return JSON.parse(JSON.stringify(schemas ?? []));
}

function createService(fixture, calls) {
  const params = {
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
  };
  if (!fixture.noRequestService) {
    params.schemaRequestService = makeRequestService(fixture.request, calls);
  }
  return ls.getLanguageService(params);
}

function settingsFor(fixture) {
  const options = fixture.options || {};
  const settings = {
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(fixture.schemas),
  };
  for (const key of [
    'comments',
    'trailingCommas',
    'schemaValidation',
    'schemaRequest',
  ]) {
    if (options[key] !== null && options[key] !== undefined) {
      settings[key] = options[key];
    }
  }
  return settings;
}

function diagnosticToJson(d) {
  return {
    range: rangeFromLsp(d.range),
    severity: severityName(d.severity),
    message: d.message,
    code: typeof d.code === 'number' ? d.code : 0,
    source: d.source ?? null,
  };
}

// ---------------------------------------------------------------------------
// Shared transitive fixtures.
// ---------------------------------------------------------------------------

// A (whole-schema ref) -> nested/b.json -> ../c.json#/definitions/leaf.
const chainRequest = {
  [A]: {
    content: JSON.stringify({
      type: 'object',
      properties: { x: { $ref: 'nested/b.json' } },
    }),
  },
  [NESTED_B]: {
    content: JSON.stringify({
      type: 'object',
      properties: { thing: { $ref: '../c.json#/definitions/leaf' } },
    }),
  },
  [C]: {
    content: JSON.stringify({
      definitions: {
        leaf: { type: 'string', description: 'Leaf from C' },
      },
    }),
  },
};

// A -> nested/b.json#/definitions/root -> ../c.json#/definitions/thing,
// where C supplies object properties / enum descriptions.
const thingRequest = {
  [A]: {
    content: JSON.stringify({
      type: 'object',
      properties: {
        x: { $ref: 'nested/b.json#/definitions/root' },
      },
    }),
  },
  [NESTED_B]: {
    content: JSON.stringify({
      definitions: {
        root: {
          type: 'object',
          properties: { thing: { $ref: '../c.json#/definitions/thing' } },
        },
      },
    }),
  },
  [C]: {
    content: JSON.stringify({
      definitions: {
        thing: {
          type: 'object',
          description: 'Thing from C',
          properties: {
            leaf: { type: 'string', description: 'Leaf from C' },
            mode: {
              type: 'string',
              enum: ['alpha', 'beta'],
              enumDescriptions: ['Alpha mode', 'Beta mode'],
              description: 'Mode from C',
            },
          },
        },
      },
    }),
  },
};

// ---------------------------------------------------------------------------
// Validation fixtures.
// ---------------------------------------------------------------------------
const validationFixtures = [
  {
    name: 'transitive_relative_chain_whole_schema',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    request: chainRequest,
  },
  {
    name: 'transitive_relative_chain_fragment',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    request: thingRequest,
  },
  {
    name: 'transitive_absolute_url_ref',
    text: JSON.stringify({
      $schema: 'https://example.com/schemas/a.json',
      x: { value: 'no' },
    }),
    uri: configUri,
    request: {
      [ABS_A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: './b.json#/definitions/root' } },
        }),
      },
      [ABS_B]: {
        content: JSON.stringify({
          definitions: {
            root: {
              type: 'object',
              properties: {
                value: {
                  $ref: 'https://other.example.com/lib/c.json#/definitions/leaf',
                },
              },
            },
          },
        }),
      },
      [ABS_C]: {
        content: JSON.stringify({
          definitions: {
            leaf: { type: 'boolean', description: 'Boolean from C' },
          },
        }),
      },
    },
  },
  {
    name: 'transitive_sibling_requests_follow_lifo_traversal',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      first: { b1: 1, b2: 'x' },
      second: 2,
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            first: { $ref: 'b.json#/definitions/leaf1' },
            second: { $ref: 'c.json#/definitions/leaf2' },
          },
        }),
      },
      [B]: {
        content: JSON.stringify({
          definitions: {
            leaf1: {
              type: 'object',
              properties: {
                b1: { $ref: 'd.json#/definitions/d' },
                b2: { $ref: 'e.json#/definitions/e' },
              },
            },
          },
        }),
      },
      [C]: {
        content: JSON.stringify({
          definitions: { leaf2: { type: 'string' } },
        }),
      },
      [S + '/d.json']: {
        content: JSON.stringify({ definitions: { d: { type: 'string' } } }),
      },
      [S + '/e.json']: {
        content: JSON.stringify({ definitions: { e: { type: 'number' } } }),
      },
    },
  },
  {
    name: 'transitive_b_id_is_anchor_only_not_base',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content: JSON.stringify({
          $id: 'https://example.org/base/b.json',
          type: 'object',
          properties: {
            thing: { $ref: '../c.json#/definitions/leaf' },
          },
        }),
      },
      // B's handle URI is file:///work/project/schemas/b.json, so `../c.json`
      // resolves to file:///work/project/c.json (NOT the $id base
      // https://example.org/c.json).
      [`${P}/c.json`]: {
        content: JSON.stringify({
          definitions: { leaf: { type: 'string' } },
        }),
      },
      'https://example.org/c.json': {
        content: JSON.stringify({
          definitions: { leaf: { type: 'boolean' } },
        }),
      },
    },
  },
  {
    name: 'transitive_property_cycle_a_b_a',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { kind: 1 },
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            back: { $ref: 'a.json#/properties/x' },
            kind: { type: 'string' },
          },
        }),
      },
    },
  },
  {
    name: 'transitive_root_cycle_a_b',
    text: JSON.stringify({ $schema: './schemas/a.json', x: 1 }),
    uri: configUri,
    request: {
      [A]: { content: JSON.stringify({ $ref: 'b.json' }) },
      [B]: { content: JSON.stringify({ $ref: 'a.json' }) },
    },
  },
  {
    name: 'transitive_nested_missing_remote',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            thing: { $ref: 'c.json#/definitions/leaf' },
          },
        }),
      },
      [C]: { throwString: 'HTTP 404' },
    },
  },
  {
    name: 'transitive_remote_b_load_failure',
    text: JSON.stringify({ $schema: './schemas/a.json', x: 1 }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: { throwString: 'HTTP 404' },
    },
  },
  {
    name: 'transitive_fragment_scope_skips_other_sections',
    text: JSON.stringify({ $schema: './schemas/a.json', x: 'nope' }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            x: { $ref: 'b.json#/definitions/used' },
          },
        }),
      },
      [B]: {
        content: JSON.stringify({
          definitions: {
            used: { type: 'number' },
            other: {
              type: 'object',
              properties: { y: { $ref: 'c.json' } },
            },
          },
        }),
      },
    },
  },
  {
    name: 'transitive_inline_root_association_loads_relative_remote',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    schemas: [
      {
        uri: A,
        fileMatch: [],
        schema: {
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        },
      },
    ],
    request: {
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: { thing: { type: 'string' } },
        }),
      },
    },
  },
  {
    name: 'transitive_inline_root_association_no_request_service',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: 1,
    }),
    uri: configUri,
    noRequestService: true,
    schemas: [
      {
        uri: A,
        fileMatch: [],
        schema: {
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        },
      },
    ],
  },
  {
    name: 'filematch_transitive_relative_chain',
    text: JSON.stringify({ x: { thing: 123 } }),
    uri: `${P}/fm.json`,
    schemas: [{ uri: A, fileMatch: ['*.json'] }],
    request: chainRequest,
  },
  {
    name: 'transitive_partial_b_parse_error_still_loads_nested',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { thing: 123 },
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content:
          '{"type":"object","properties":{"thing":{"$ref":"c.json#/definitions/leaf"}},}',
      },
      [C]: {
        content: JSON.stringify({
          definitions: { leaf: { type: 'string' } },
        }),
      },
    },
  },
  {
    name: 'transitive_repeated_ref_same_target_requested_once',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      p1: 1,
      p2: 2,
    }),
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            p1: { $ref: 'b.json#/definitions/leaf' },
            p2: { $ref: 'b.json#/definitions/leaf' },
          },
        }),
      },
      [B]: {
        content: JSON.stringify({
          definitions: { leaf: { type: 'string' } },
        }),
      },
    },
  },
  {
    name: 'filematch_two_branches_transitive_request_order',
    text: JSON.stringify({ x: { bx: 1 }, y: { cy: 'no' } }),
    uri: `${P}/fm.json`,
    schemas: [
      { uri: A, fileMatch: ['*.json'] },
      { uri: `${S}/d.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: { bx: { type: 'string' } },
        }),
      },
      [`${S}/d.json`]: {
        content: JSON.stringify({
          type: 'object',
          properties: { y: { $ref: 'c.json' } },
        }),
      },
      [C]: {
        content: JSON.stringify({
          type: 'object',
          properties: { cy: { type: 'number' } },
        }),
      },
    },
  },
  {
    name: 'transitive_root_parse_error_still_loads_nested',
    text: JSON.stringify({
      $schema: './schemas/a.json',
      x: { bx: 1 },
    }),
    uri: configUri,
    request: {
      [A]: {
        content:
          '{"type":"object","properties":{"x":{"$ref":"b.json"}},}',
      },
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: { bx: { type: 'string' } },
        }),
      },
    },
  },
];

function captureValidation(fixture) {
  const calls = [];
  const service = createService(fixture, calls);
  const settings = settingsFor(fixture);
  service.configure(settings);
  const doc = TextDocument.create(fixture.uri, 'json', 1, fixture.text);
  const jsonDoc = service.parseJSONDocument(doc);
  return service.doValidation(doc, jsonDoc, settings).then((diagnostics) => ({
    ...fixture,
    schemas: freshSchemas(fixture.schemas),
    request: fixture.request ?? {},
    noRequestService: fixture.noRequestService === true,
    options: fixture.options ?? {},
    requests: calls,
    diagnostics: diagnostics.map(diagnosticToJson),
  }));
}

// ---------------------------------------------------------------------------
// Cache fixtures: one service, `steps` replayed in order. Each step records
// the requests made during it and its result (diagnostics or reset boolean).
// ---------------------------------------------------------------------------
async function captureCache() {
  const out = [];
  const validate = async (service, step) => {
    const doc = TextDocument.create(step.uri, 'json', 1, step.text);
    const jsonDoc = service.parseJSONDocument(doc);
    return service.doValidation(doc, jsonDoc, {});
  };
  async function runSequence(fixture, request) {
    const calls = [];
    const service = createService({ request }, calls);
    service.configure(settingsFor(fixture));
    const steps = [];
    for (const step of fixture.steps) {
      calls.length = 0;
      if (step.op === 'validate') {
        const diagnostics = await validate(service, step);
        steps.push({
          ...step,
          requests: [...calls],
          diagnostics: diagnostics.map(diagnosticToJson),
        });
      } else if (step.op === 'resetSchema') {
        steps.push({
          ...step,
          requests: [...calls],
          result: service.resetSchema(step.uri),
        });
      } else {
        throw new Error(`unknown cache step ${step.op}`);
      }
    }
    out.push({
      ...fixture,
      request,
      schemas: freshSchemas(fixture.schemas),
      steps,
    });
  }

  const textA = JSON.stringify({
    $schema: './schemas/a.json',
    x: { thing: 123 },
  });
  await runSequence(
    {
      name: 'transitive_cache_hits_and_reset_dependencies',
      steps: [
        { op: 'validate', text: textA, uri: configUri },
        { op: 'validate', text: textA, uri: configUri },
        {
          op: 'validate',
          text: '{"$schema":"./schemas/nested/b.json","thing":123}',
          uri: configUri,
        },
        { op: 'resetSchema', uri: NESTED_B },
        { op: 'validate', text: textA, uri: configUri },
        { op: 'resetSchema', uri: C },
        { op: 'validate', text: textA, uri: configUri },
        {
          op: 'resetSchema',
          uri: 'file:///work/project/schemas/not-loaded.json',
        },
      ],
    },
    chainRequest,
  );

  const failedC = {
    ...chainRequest,
    [C]: { throwString: 'HTTP 404' },
  };
  await runSequence(
    {
      name: 'transitive_load_failure_cached',
      steps: [
        { op: 'validate', text: textA, uri: configUri },
        { op: 'validate', text: textA, uri: configUri },
      ],
    },
    failedC,
  );
  return out;
}

// ---------------------------------------------------------------------------
// Completion / hover / colors fixtures.
// ---------------------------------------------------------------------------
const completionFixtures = [
  {
    name: 'transitive_completion_from_c_property_in_b',
    raw: '{"$schema":"./schemas/a.json","x":{"|"}}',
    uri: configUri,
    request: thingRequest,
  },
  {
    name: 'transitive_completion_thing_keys_from_c',
    raw: '{"$schema":"./schemas/a.json","x":{"thing":{"|"}}}',
    uri: configUri,
    request: thingRequest,
  },
  {
    name: 'transitive_completion_enum_values_from_c',
    raw: '{"$schema":"./schemas/a.json","x":{"thing":{"mode":"|"}}}',
    uri: configUri,
    request: thingRequest,
  },
  {
    name: 'filematch_transitive_completion_from_c',
    raw: '{"x":{"thing":{"|"}}}',
    uri: `${P}/fm.json`,
    schemas: [{ uri: A, fileMatch: ['*.json'] }],
    request: thingRequest,
  },
];

const hoverFixtures = [
  {
    name: 'transitive_hover_property_from_c',
    raw: '{"$schema":"./schemas/a.json","x":{"thing":{"le|af":"v"}}}',
    uri: configUri,
    request: thingRequest,
  },
  {
    name: 'transitive_hover_enum_value_from_c',
    raw: '{"$schema":"./schemas/a.json","x":{"thing":{"mode":"al|pha"}}}',
    uri: configUri,
    request: thingRequest,
  },
];

const colorFixtures = [
  {
    name: 'transitive_color_from_c',
    text: '{"$schema":"./schemas/a.json","x":{"color":"#ff0000"}}',
    uri: configUri,
    request: {
      [A]: {
        content: JSON.stringify({
          type: 'object',
          properties: { x: { $ref: 'b.json' } },
        }),
      },
      [B]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            color: { $ref: 'c.json#/definitions/color' },
          },
        }),
      },
      [C]: {
        content: JSON.stringify({
          definitions: {
            color: {
              type: 'string',
              format: 'color',
              description: 'Color from C',
            },
          },
        }),
      },
    },
  },
];

async function captureCompletion() {
  const out = [];
  for (const fixture of completionFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const calls = [];
    const service = createService(fixture, calls);
    service.configure(settingsFor(fixture));
    const doc = TextDocument.create(fixture.uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri: fixture.uri,
      languageId: 'json',
      schemas: freshSchemas(fixture.schemas),
      request: fixture.request ?? {},
      noRequestService: fixture.noRequestService === true,
      requests: calls,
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
    const calls = [];
    const service = createService(fixture, calls);
    service.configure(settingsFor(fixture));
    const doc = TextDocument.create(fixture.uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const hover = await service.doHover(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri: fixture.uri,
      languageId: 'json',
      schemas: freshSchemas(fixture.schemas),
      request: fixture.request ?? {},
      noRequestService: fixture.noRequestService === true,
      requests: calls,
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
    const calls = [];
    const service = createService(fixture, calls);
    service.configure(settingsFor(fixture));
    const doc = TextDocument.create(fixture.uri, 'json', 1, fixture.text);
    const jsonDoc = service.parseJSONDocument(doc);
    const colors = await service.findDocumentColors(doc, jsonDoc);
    out.push({
      name: fixture.name,
      text: fixture.text,
      uri: fixture.uri,
      schemas: freshSchemas(fixture.schemas),
      request: fixture.request ?? {},
      noRequestService: fixture.noRequestService === true,
      requests: calls,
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
  const validation = [];
  for (const fixture of validationFixtures) {
    validation.push(await captureValidation(fixture));
  }
  const cache = await captureCache();
  const completion = await captureCompletion();
  const hover = await captureHover();
  const colors = await captureColors();
  const reference = {
    meta: {
      schema: 'monaco-json-schema-transitive-reference/v1',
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
        'test/monaco/languages/json/tools/capture_schema_transitive.mjs',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST, the JSON server workspaceContext.resolveRelativePath implementation from extensions/json-language-features/server/src/jsonServer.ts, and a fake schemaRequestService that returns or throws the per-fixture request map entries.',
        '`requests` records the URI sequence passed to schemaRequestService. For a transitive remote, nested requests are started in LIFO traversal order and awaited like upstream Promise.all(openPromises).',
        'The `$id` fixture documents that 5.3.11 ignores `$id` as a base for relative `$ref`s: only the handle URI (the absolute URL the schema was requested/registered under) is used, and `$id`/`id` values starting with `#` are anchors.',
        'Cycles (`A -> B -> A` through properties and at the root) terminate upstream; the Dart port keeps its `_maxLinkDepth` guard for pathological recursive shapes.',
        'Cache steps use one configured language service; each step records the requests made during that step. resetSchema maps to upstream JSONSchemaService.onResourceChange(uri), which clears dependents transitively.',
        'Validation diagnostics only carry the first schema resolve error (upstream JSONValidation reports one SchemaResolveError with the first resolveError); the Dart unit tests additionally assert the complete resolveErrors list.',
      ],
    },
    validation,
    cache,
    completion,
    hover,
    colors,
  };
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  console.log(
    `wrote ${outFile}: ${validation.length} validation cases, ` +
      `${cache.length} cache cases, ${completion.length} completion cases, ` +
      `${hover.length} hover cases, ${colors.length} color cases`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
