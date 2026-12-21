#!/usr/bin/env node
// Captures canonical upstream JSON Schema loading behavior for the Dart JSON
// language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11`
//   * `JSONSchemaService.loadSchema` (services/jsonSchemaService.js:275-312)
//     fetches schema text through `schemaRequestService`, applies the
//     `http://json-schema.org/` -> https rewrite, handles missing content,
//     UTF-8 BOM and `jsonc-parser.parse` errors, and formats rejected requests
//     by stripping an `Error: ` prefix and a trailing period.
//   * `getSchemaFromProperty` (:508-521) resolves relative `$schema` values
//     through `workspaceContext.resolveRelativePath`; `getSchemaForResource`
//     (:539-561) picks the root `$schema` handle first, otherwise the
//     `fileMatch` associations (combined through `{allOf: [...]}` when several
//     match). `resolveSchemaContent`/`resolveExternalLink` dereference refs and
//     wrap combined load failures as `Problems loading reference '...': ...`.
//   * Caching lives in `SchemaHandle.unresolvedSchema/resolvedSchema`, one
//     handle per normalized schema URI; `resetSchema(uri)` maps to
//     `onResourceChange(uri)`.
//
// The VS Code JSON language server configures `getLanguageService` with the
// same `workspaceContext.resolveRelativePath` used by the Dart port
// (`extensions/json-language-features/server/src/jsonServer.ts:66-70,
// 116-118,152-154`), and Monaco's JSON worker installs an equivalent
// `resolvePath` (`src/languages/features/json/jsonWorker.ts`).
//
// Each fixture carries a `request` map of the schema texts the fake host
// returns (or throws for). The Dart tests replay the same fake host and
// compare the captured diagnostics / completion / hover / color results and
// the requested URI sequence.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_loading.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_loading.mjs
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
  'upstream_json_schema_loading_reference.json',
);

const J = (...lines) => lines.join('\n');

// Mirrors `workspaceContext` in
// `extensions/json-language-features/server/src/jsonServer.ts`. The Dart port's
// default `resolveJsonSchemaRelativePath` implements the same rule.
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

// ---------------------------------------------------------------------------
// Fixture schemas / request responses.
// ---------------------------------------------------------------------------
const mainSchema = {
  type: 'object',
  properties: {
    a: { type: 'number', description: 'A number' },
    name: {
      type: 'string',
      description: 'The person name',
      default: 'Bob',
    },
    age: { type: 'integer', description: 'Age in years' },
    email: { type: 'string', description: 'Email address' },
    person: {
      type: 'object',
      description: 'A person record',
      properties: {
        name: { type: 'string', description: 'The person name' },
        age: { type: 'integer', description: 'Age in years' },
      },
      required: ['name'],
    },
    color: { type: 'string', format: 'color', description: 'A color' },
  },
  required: ['name'],
};
const mainSchemaText = JSON.stringify(mainSchema);
const sharedSchema = {
  type: 'object',
  properties: {
    b: { type: 'string', description: 'Shared b' },
    person: {
      type: 'object',
      properties: {
        nick: { type: 'string', description: 'Nickname' },
      },
    },
  },
};
const sharedSchemaText = JSON.stringify(sharedSchema);

const project = 'file:///work/project';
const configUri = `${project}/config.json`;
const mainUri = `${project}/schema.json`;
const sharedUri = 'file:///work/shared/schema.json';

// ---------------------------------------------------------------------------
// Coordinate helpers (same shapes as the other JSON capture scripts).
// ---------------------------------------------------------------------------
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

// ---------------------------------------------------------------------------
// Fake schema request service.
// ---------------------------------------------------------------------------
// `request[uri]` is `{ content }`, `{ throwString: 'HTTP 404' }`,
// `{ throwError: 'HTTP 500.' }` (a JS Error, whose toString has the
// `Error: ` prefix upstream strips) or `{ throwObject: '...' }` (an object
// whose toString returns the raw text).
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

// ---------------------------------------------------------------------------
// Validation fixtures.
// ---------------------------------------------------------------------------
const rootSchemaRequest = { [mainUri]: { content: mainSchemaText } };
const sharedSchemaRequest = { [sharedUri]: { content: sharedSchemaText } };

const validationFixtures = [
  {
    name: 'relative_dot_schema_loaded',
    text: J(
      '{',
      '  "$schema": "./schema.json",',
      '  "a": "x",',
      '  "name": "Bob"',
      '}',
    ),
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'relative_parent_schema_loaded',
    text: '{"$schema": "../shared/schema.json", "b": 1}',
    uri: configUri,
    request: sharedSchemaRequest,
  },
  {
    name: 'relative_bare_schema_loaded',
    text: '{"$schema": "schema.json", "a": "x"}',
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'relative_absolute_path_loaded',
    text: '{"$schema": "/root-schema.json", "r": "x"}',
    uri: configUri,
    request: {
      'file:///root-schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: { r: { type: 'number' } },
        }),
      },
    },
  },
  {
    name: 'http_schema_loaded',
    text: '{"$schema": "http://example.com/schema.json", "d": 1}',
    uri: configUri,
    request: {
      'http://example.com/schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: { d: { type: 'boolean' } },
        }),
      },
    },
  },
  {
    name: 'https_schema_loaded',
    text: '{"$schema": "https://example.com/schema.json", "c": 1}',
    uri: configUri,
    request: {
      'https://example.com/schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: { c: { type: 'boolean' } },
        }),
      },
    },
  },
  {
    name: 'json_schema_org_http_rewritten_to_https',
    text: '{"$schema": "http://json-schema.org/custom-schema.json", "e": 1}',
    uri: configUri,
    request: {
      'https://json-schema.org/custom-schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: { e: { type: 'boolean' } },
        }),
      },
    },
  },
  {
    name: 'relative_schema_matches_inline_association_without_request',
    text: '{"$schema": "./inline-schema.json", "a": "x"}',
    uri: configUri,
    request: {},
    schemas: [
      {
        uri: `${project}/inline-schema.json`,
        fileMatch: [],
        schema: {
          type: 'object',
          properties: { a: { type: 'number' } },
        },
      },
    ],
  },
  {
    name: 'relative_schema_matches_registered_handle_without_content',
    text: '{"$schema": "./schema.json", "a": "x"}',
    uri: configUri,
    request: rootSchemaRequest,
    schemas: [{ uri: mainUri, fileMatch: [], schema: null }],
  },
  {
    name: 'file_schema_uri_not_found_displayed_as_path',
    text: '{"$schema": "file:///schemas/missing.json", "a": 1}',
    uri: configUri,
    request: {
      'file:///schemas/missing.json': { throwString: 'HTTP 404' },
    },
  },
  {
    name: 'request_throws_string',
    text: '{"$schema": "./fail.json", "a": 1}',
    uri: configUri,
    request: { [`${project}/fail.json`]: { throwString: 'HTTP 404' } },
  },
  {
    name: 'request_throws_js_error_with_trailing_period',
    text: '{"$schema": "./fail.json", "a": 1}',
    uri: configUri,
    request: { [`${project}/fail.json`]: { throwError: 'HTTP 500.' } },
  },
  {
    name: 'request_throws_raw_object_text',
    text: '{"$schema": "./fail.json", "a": 1}',
    uri: configUri,
    request: {
      [`${project}/fail.json`]: { throwObject: 'HTTP 503.' },
    },
  },
  {
    name: 'request_returns_null_content',
    text: '{"$schema": "./null.json", "a": 1}',
    uri: configUri,
    request: { [`${project}/null.json`]: { content: null } },
  },
  {
    name: 'request_returns_empty_content',
    text: '{"$schema": "./empty.json", "a": 1}',
    uri: configUri,
    request: { [`${project}/empty.json`]: { content: '' } },
  },
  {
    name: 'no_request_service_relative_schema',
    text: '{"$schema": "./schema.json", "a": 1}',
    uri: configUri,
    noRequestService: true,
  },
  {
    name: 'no_request_service_absolute_file_schema',
    text: '{"$schema": "file:///schemas/missing.json", "a": 1}',
    uri: configUri,
    noRequestService: true,
  },
  {
    name: 'loaded_schema_parse_error_eof_after_comma',
    text: '{"$schema": "./bad.json", "a": 1}',
    uri: configUri,
    request: { [`${project}/bad.json`]: { content: '{"type": "object",' } },
  },
  {
    name: 'loaded_schema_parse_error_trailing_comma',
    text: '{"$schema": "./bad.json", "a": 1}',
    uri: configUri,
    request: {
      [`${project}/bad.json`]: {
        content: '{"type":"object","properties":{"t":{"type":"number"}},}',
      },
    },
  },
  {
    name: 'loaded_schema_parse_error_missing_value',
    text: '{"$schema": "./bad.json", "a": 1}',
    uri: configUri,
    request: {
      [`${project}/bad.json`]: {
        content: '{"type":"object","properties":{"p":{"type":"string"}},"broken":}',
      },
    },
  },
  {
    name: 'loaded_schema_bom_error',
    text: '{"$schema": "./bom.json", "z": "x"}',
    uri: configUri,
    request: {
      [`${project}/bom.json`]: {
        content:
          '\uFEFF{"type":"object","properties":{"z":{"type":"number"}}}',
      },
    },
  },
  {
    name: 'loaded_schema_with_internal_ref',
    text: '{"$schema": "./schema.json", "a": "x"}',
    uri: configUri,
    request: {
      [mainUri]: {
        content: JSON.stringify({
          type: 'object',
          properties: {
            a: { $ref: '#/definitions/num' },
          },
          definitions: { num: { type: 'number', description: 'A ref number' } },
        }),
      },
    },
  },
  {
    name: 'schema_request_ignore_suppresses_load_error',
    text: '{"$schema": "./missing.json", "a": 1}',
    uri: configUri,
    request: {
      [`${project}/missing.json`]: { throwString: 'HTTP 404' },
    },
    options: { schemaRequest: 'ignore' },
  },
  {
    name: 'loaded_schema_validation_error_severity',
    text: '{"$schema": "./schema.json", "a": "x"}',
    uri: configUri,
    request: rootSchemaRequest,
    options: { schemaValidation: 'error' },
  },
  {
    name: 'filematch_single_missing_no_service',
    text: '{"a": 1}',
    uri: `${project}/a.json`,
    noRequestService: true,
    schemas: [{ uri: `${project}/missing-fm.json`, fileMatch: ['*.json'] }],
  },
  {
    name: 'filematch_single_fetched',
    text: '{"a": "x"}',
    uri: `${project}/a.json`,
    request: { [mainUri]: { content: mainSchemaText } },
    schemas: [{ uri: mainUri, fileMatch: ['*.json'] }],
  },
  {
    name: 'filematch_two_one_missing_no_service',
    text: '{"a": 1}',
    uri: `${project}/a.json`,
    noRequestService: true,
    schemas: [
      {
        uri: `${project}/inline-fm.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'number' } } },
      },
      { uri: `${project}/missing-fm.json`, fileMatch: ['*.json'] },
    ],
  },
  {
    name: 'filematch_two_both_missing_no_service',
    text: '{"a": 1}',
    uri: `${project}/a.json`,
    noRequestService: true,
    schemas: [
      { uri: `${project}/missing-fm-1.json`, fileMatch: ['*.json'] },
      { uri: `${project}/missing-fm-2.json`, fileMatch: ['*.json'] },
    ],
  },
  {
    name: 'filematch_two_one_fetched_one_inline',
    text: '{"a": "x", "b": 1}',
    uri: `${project}/a.json`,
    request: { [sharedUri]: { content: sharedSchemaText } },
    schemas: [
      {
        uri: `${project}/inline-fm.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'number' } } },
      },
      { uri: sharedUri, fileMatch: ['*.json'] },
    ],
  },
];

async function captureValidationCase(fixture) {
  const calls = [];
  const service = createService(fixture, calls);
  const settings = settingsFor(fixture);
  service.configure(settings);
  const doc = TextDocument.create(fixture.uri, 'json', 1, fixture.text);
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, settings);
  return {
    name: fixture.name,
    text: fixture.text,
    uri: fixture.uri,
    schemas: freshSchemas(fixture.schemas),
    request: fixture.request ?? {},
    noRequestService: fixture.noRequestService === true,
    options: fixture.options ?? {},
    requests: calls,
    diagnostics: diagnostics.map((d) => ({
      range: rangeFromLsp(d.range),
      severity: severityName(d.severity),
      message: d.message,
      code: typeof d.code === 'number' ? d.code : 0,
      source: d.source ?? null,
    })),
  };
}

// ---------------------------------------------------------------------------
// Cache fixtures (one service configured once; repeated validations).
// ---------------------------------------------------------------------------
async function captureCache() {
  const out = [];

  {
    const calls = [];
    const service = createService({ request: rootSchemaRequest }, calls);
    service.configure(settingsFor({}));
    const text = '{"$schema": "./schema.json", "a": "x"}';
    const docA = TextDocument.create(configUri, 'json', 1, text);
    const docB = TextDocument.create(
      `${project}/other.json`,
      'json',
      1,
      text,
    );
    const validate = async (doc) => {
      const jsonDoc = service.parseJSONDocument(doc);
      return service.doValidation(doc, jsonDoc, {});
    };
    await validate(docA);
    await validate(docA);
    await validate(docB);
    const afterThree = [...calls];
    const resetResult = service.resetSchema(mainUri);
    await validate(docA);
    const afterReset = [...calls];
    out.push({
      name: 'root_schema_load_cached_per_uri',
      text,
      uri: configUri,
      otherUri: `${project}/other.json`,
      request: rootSchemaRequest,
      schemas: [],
      requestsAfterThreeValidations: afterThree,
      resetResult,
      requestsAfterResetValidation: afterReset,
    });
  }

  {
    const calls = [];
    const badUri = `${project}/bad.json`;
    const service = createService(
      { request: { [badUri]: { throwError: 'HTTP 500' } } },
      calls,
    );
    service.configure(settingsFor({}));
    const doc = TextDocument.create(
      `${project}/bad-client.json`,
      'json',
      1,
      '{"$schema": "./bad.json"}',
    );
    const validate = async () => {
      const jsonDoc = service.parseJSONDocument(doc);
      return service.doValidation(doc, jsonDoc, {});
    };
    const first = await validate();
    const second = await validate();
    out.push({
      name: 'failed_load_cached_per_uri',
      text: '{"$schema": "./bad.json"}',
      uri: `${project}/bad-client.json`,
      request: { [badUri]: { throwError: 'HTTP 500' } },
      schemas: [],
      requests: calls,
      firstDiagnostic: first[0]?.message ?? null,
      secondDiagnostic: second[0]?.message ?? null,
    });
  }

  {
    const calls = [];
    const fmUri = `${project}/fm-schema.json`;
    const fixture = {
      request: { [fmUri]: { content: mainSchemaText } },
      schemas: [{ uri: fmUri, fileMatch: ['fm.json'] }],
    };
    const service = createService(fixture, calls);
    service.configure(settingsFor(fixture));
    const doc = TextDocument.create(
      `${project}/fm.json`,
      'json',
      1,
      '{"a": "x"}',
    );
    const validate = async () => {
      const jsonDoc = service.parseJSONDocument(doc);
      return service.doValidation(doc, jsonDoc, {});
    };
    await validate();
    await validate();
    const afterTwo = [...calls];
    const resetResult = service.resetSchema(fmUri);
    await validate();
    out.push({
      name: 'filematch_external_schema_cached',
      text: '{"a": "x"}',
      uri: `${project}/fm.json`,
      request: fixture.request,
      schemas: fixture.schemas,
      requestsAfterTwoValidations: afterTwo,
      resetResult,
      requestsAfterResetValidation: [...calls],
    });
  }

  {
    const calls = [];
    const service = createService({ request: rootSchemaRequest }, calls);
    service.configure(settingsFor({}));
    const doc = TextDocument.create(
      configUri,
      'json',
      1,
      '{"$schema": "./schema.json"}',
    );
    await (async () => {
      const jsonDoc = service.parseJSONDocument(doc);
      await service.doValidation(doc, jsonDoc, {});
    })();
    const unknownReset = service.resetSchema(
      'file:///work/project/not-requested.json',
    );
    out.push({
      name: 'reset_unknown_uri_returns_false',
      text: '{"$schema": "./schema.json"}',
      uri: configUri,
      request: rootSchemaRequest,
      schemas: [],
      resetResult: unknownReset,
    });
  }

  return out;
}

// ---------------------------------------------------------------------------
// Completion / hover / colors fixtures.
// ---------------------------------------------------------------------------
const completionFixtures = [
  {
    name: 'loaded_relative_schema_root_keys',
    raw: J(
      '{',
      '  "$schema": "./schema.json",',
      '  "|"',
      '}',
    ),
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'loaded_parent_schema_nested_keys',
    raw: J(
      '{',
      '  "$schema": "../shared/schema.json",',
      '  "person": {',
      '    "|"',
      '  }',
      '}',
    ),
    uri: configUri,
    request: sharedSchemaRequest,
  },
  {
    name: 'loaded_http_schema_value_enum',
    raw: J(
      '{',
      '  "$schema": "http://example.com/enum-schema.json",',
      '  "mode": "|"',
      '}',
    ),
    uri: configUri,
    request: {
      'http://example.com/enum-schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: {
            mode: {
              type: 'string',
              enum: ['fast', 'slow'],
              enumDescriptions: ['Fast mode', 'Slow mode'],
              description: 'Mode',
            },
          },
        }),
      },
    },
  },
];

const hoverFixtures = [
  {
    name: 'loaded_relative_schema_key_hover',
    raw: J(
      '{',
      '  "$schema": "./schema.json",',
      '  "na|me": "Bob"',
      '}',
    ),
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'loaded_relative_schema_value_hover',
    raw: J(
      '{',
      '  "$schema": "./schema.json",',
      '  "name": "B|ob"',
      '}',
    ),
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'loaded_http_schema_enum_value_hover',
    raw: J(
      '{',
      '  "$schema": "http://example.com/enum-schema.json",',
      '  "mode": "f|ast"',
      '}',
    ),
    uri: configUri,
    request: {
      'http://example.com/enum-schema.json': {
        content: JSON.stringify({
          type: 'object',
          properties: {
            mode: {
              type: 'string',
              enum: ['fast', 'slow'],
              enumDescriptions: ['Fast mode', 'Slow mode'],
              description: 'Mode',
            },
          },
        }),
      },
    },
  },
];

const colorFixtures = [
  {
    name: 'loaded_relative_schema_color',
    text: '{"$schema": "./schema.json", "color": "#ff0000"}',
    uri: configUri,
    request: rootSchemaRequest,
  },
  {
    name: 'loaded_filematch_schema_color',
    text: '{"color": "#00ff00"}',
    uri: `${project}/colors.json`,
    request: {
      [`${project}/color-schema.json`]: {
        content: JSON.stringify({
          type: 'object',
          properties: { color: { type: 'string', format: 'color' } },
        }),
      },
    },
    schemas: [
      { uri: `${project}/color-schema.json`, fileMatch: ['*.json'], schema: null },
    ],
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
    const result = await service.doComplete(
      doc,
      lspPosition(position),
      jsonDoc,
    );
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
    validation.push(await captureValidationCase(fixture));
  }
  const cache = await captureCache();
  const completion = await captureCompletion();
  const hover = await captureHover();
  const colors = await captureColors();
  const reference = {
    meta: {
      schema: 'monaco-json-schema-loading-reference/v1',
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
        'test/monaco/languages/json/tools/capture_schema_loading.mjs',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST, the JSON server workspaceContext.resolveRelativePath implementation from extensions/json-language-features/server/src/jsonServer.ts, and a fake schemaRequestService that returns or throws the per-fixture request map entries.',
        '`requests` records the URI sequence passed to schemaRequestService, in call order.',
        'Validation options: validate=true, allowComments=true, comments=error, trailingCommas=error, schemaValidation/schemaRequest unset unless the fixture sets them.',
        'Cache fixtures configure the language service once and call doValidation repeatedly; upstream SchemaHandle caching calls loadSchema once per requested URI (failures included) until resetSchema(uri).',
        'The Dart port uses the same fake request map; error text thrown as a JS Error is stripped of its `Error: ` prefix and trailing period by upstream loadSchema.',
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
