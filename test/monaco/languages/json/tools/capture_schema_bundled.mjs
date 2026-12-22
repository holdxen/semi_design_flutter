#!/usr/bin/env node
// Captures upstream behavior for the bundled JSON Schema draft-04 / draft-07
// meta-schema bodies (`vscode-json-languageservice@5.3.11`).
//
// Upstream source:
//   * `lib/umd/services/configuration.js` / `lib/esm/services/configuration.js`
//     export `schemaContributions.schemas` with the two bundled meta-schemas
//     (keys `http://json-schema.org/draft-04/schema#` and
//     `http://json-schema.org/draft-07/schema#`; bodies 5,942 and 7,109 bytes
//     after the module's trailing description-injection loop);
//   * `jsonLanguageService.js:10,20-21`: `getLanguageService` installs them
//     with `jsonSchemaService.setSchemaContributions(schemaContributions)`;
//   * `jsonSchemaService.js:201-208` (`setSchemaContributions` →
//     `addSchemaHandle`), `:163-168` (`normalizeId`), `:240-248`
//     (`clearExternalSchemas` restoring the contribution handles).
//
// The captured fixtures pin:
//   * the exact bundled bodies and their byte lengths;
//   * draft-07 / draft-04 meta-validation of schema documents through
//     `doValidation` with a recording request service that is never called,
//     and without a request service at all;
//   * trailing `#` normalization (`draft-07/schema#` and `draft-07/schema`
//     select the same bundled handle) and the unbundled `https` id (upstream
//     only registers the http ids; `https` goes through `loadSchema`);
//   * $ref / fileMatch selection of a bundled contribution handle;
//   * resetSchema semantics (true once then false, then the host load / the
//     no-service 768 error) and configured inline content overriding the
//     bundled body under the same id;
//   * `$schema` completion (still exactly the two bundled ids, in registration
//     order) and completion/hover inside a draft meta-schema document
//     (meta-schema properties and descriptions resolved from the bundled
//     body).
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_bundled.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_bundled.mjs
//
// The Dart tests replay the committed JSON and never run Node or read the
// upstream checkout. Diagnostics use 1-based ranges
// (`[startLine, startColumn, endLine, endColumn]`) and the full
// `{range, severity, message, code, source}` record; completion/hover shapes
// match `capture_completion_hover.mjs` (`{kind, value}` markup, 1-based
// positions/ranges).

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
const { schemaContributions } = require(
  'vscode-json-languageservice/lib/umd/services/configuration.js',
);
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_json_schema_bundled_reference.json',
);

const D04 = 'http://json-schema.org/draft-04/schema#';
const D07 = 'http://json-schema.org/draft-07/schema#';
const D04_ID = 'http://json-schema.org/draft-04/schema';
const D07_ID = 'http://json-schema.org/draft-07/schema';
const HTTPS_D07 = 'https://json-schema.org/draft-07/schema';
const DEFAULT_URI = 'file:///work/project/schema.json';

// Mirrors `workspaceContext.resolveRelativePath` in
// extensions/json-language-features/server/src/jsonServer.ts (the Monaco JSON
// worker installs the same callback); used only to mirror service setup.
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

// ---------------------------------------------------------------------------
// Conversion helpers (same conventions as capture_completion_hover.mjs).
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

const completionKindNames = { 9: 'module', 10: 'property', 12: 'value' };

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
// Service fixtures.
// ---------------------------------------------------------------------------

function freshSchemas(schemas) {
  return JSON.parse(JSON.stringify(schemas ?? []));
}

function makeService(fixture, calls) {
  const params = {
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
  };
  if (fixture.requestService !== false) {
    params.schemaRequestService = async (uri) => {
      calls.push(uri);
      const request = fixture.request || {};
      if (Object.prototype.hasOwnProperty.call(request, uri)) {
        return request[uri];
      }
      // Missing entries fail like a host 404 (formatted upstream as
      // `Unable to load schema from '…': HTTP 404.`).
      throw new Error('HTTP 404');
    };
  }
  const service = ls.getLanguageService(params);
  service.configure({
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(fixture.schemas),
  });
  return service;
}

async function validate(service, text, uri = DEFAULT_URI) {
  const doc = TextDocument.create(uri, 'json', 1, text);
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, {});
  return diagnostics.map(diagnosticToJson);
}

async function runDiagnosticCase(fixture) {
  const calls = [];
  const service = makeService(fixture, calls);
  const diagnostics = await validate(
    service,
    fixture.text,
    fixture.uri || DEFAULT_URI,
  );
  return {
    name: fixture.name,
    text: fixture.text,
    uri: fixture.uri || DEFAULT_URI,
    requestService: fixture.requestService !== false,
    schemas: fixture.schemas ?? [],
    requests: calls,
    diagnostics,
  };
}

async function runSequenceCase(fixture) {
  const calls = [];
  const service = makeService(fixture, calls);
  const steps = [];
  let requestCursor = 0;
  for (const step of fixture.steps) {
    if (step.op === 'validate') {
      const diagnostics = await validate(
        service,
        step.text,
        step.uri || fixture.uri || DEFAULT_URI,
      );
      steps.push({
        op: 'validate',
        text: step.text,
        uri: step.uri || fixture.uri || DEFAULT_URI,
        requests: calls.slice(requestCursor),
        diagnostics,
      });
      requestCursor = calls.length;
    } else if (step.op === 'resetSchema') {
      const result = service.resetSchema(step.uri);
      steps.push({
        op: 'resetSchema',
        uri: step.uri,
        requests: calls.slice(requestCursor),
        result,
      });
      requestCursor = calls.length;
    } else {
      throw new Error(`unknown sequence op: ${step.op}`);
    }
  }
  return {
    name: fixture.name,
    uri: fixture.uri || DEFAULT_URI,
    requestService: fixture.requestService !== false,
    schemas: fixture.schemas ?? [],
    request: fixture.request || {},
    steps,
  };
}

// ---------------------------------------------------------------------------
// 1. Bundled bodies (exact schemaContributions.schemas entries).
// ---------------------------------------------------------------------------

const d04Body = schemaContributions.schemas[D04];
const d07Body = schemaContributions.schemas[D07];
const d04Text = JSON.stringify(d04Body);
const d07Text = JSON.stringify(d07Body);
if (d04Text.length !== 5942) {
  throw new Error(`draft-04 body changed: ${d04Text.length} chars`);
}
if (d07Text.length !== 7109) {
  throw new Error(`draft-07 body changed: ${d07Text.length} chars`);
}
// IMPORTANT: upstream `resolveSchemaContent` mutates the contribution schema
// bodies in place (merging `$ref`s and creating circular structures) the first
// time a draft doc is validated. Snapshot the pristine bodies now so the
// reference records the original `schemaContributions.schemas` entries rather
// than the resolved handles.
const schemaBodies = {
  [D04_ID]: {
    key: D04,
    bytes: Buffer.byteLength(d04Text, 'utf8'),
    json: JSON.parse(d04Text),
  },
  [D07_ID]: {
    key: D07,
    bytes: Buffer.byteLength(d07Text, 'utf8'),
    json: JSON.parse(d07Text),
  },
};

// ---------------------------------------------------------------------------
// 2. Diagnostic fixtures (draft-04 / draft-07 meta-validation).
// ---------------------------------------------------------------------------

const validSchemaDoc = (draft) =>
  `{"$schema":"${draft}","type":"object","properties":{"a":{"type":"string"}}}`;

const diagnosticFixtures = [
  // --- draft-07: valid docs are accepted against the bundled meta-schema ---
  {
    name: 'draft07_valid_schema_document',
    text: validSchemaDoc(D07),
  },
  {
    name: 'draft07_bare_meta_schema',
    text: `{"$schema":"${D07}"}`,
  },
  {
    name: 'draft07_unknown_keyword_allowed',
    text: `{"$schema":"${D07}","foo":1}`,
  },
  {
    name: 'draft07_required_empty_array_valid',
    text: `{"$schema":"${D07}","required":[]}`,
  },
  // --- draft-07: meta-schema violations ---
  {
    name: 'draft07_invalid_type_number',
    text: `{"$schema":"${D07}","type":123}`,
  },
  {
    name: 'draft07_invalid_type_name',
    text: `{"$schema":"${D07}","type":"bogus"}`,
  },
  {
    name: 'draft07_invalid_type_array_item',
    text: `{"$schema":"${D07}","type":[123]}`,
  },
  {
    name: 'draft07_required_not_array',
    text: `{"$schema":"${D07}","required":"foo"}`,
  },
  {
    name: 'draft07_required_duplicate_items',
    text: `{"$schema":"${D07}","required":["a","a"]}`,
  },
  {
    name: 'draft07_properties_not_object',
    text: `{"$schema":"${D07}","properties":[]}`,
  },
  {
    name: 'draft07_additionalProperties_type_number',
    text: `{"$schema":"${D07}","additionalProperties":123}`,
  },
  // --- draft-07: recursive `#` refs validate nested schemas ---
  {
    name: 'draft07_nested_property_invalid_type',
    text: `{"$schema":"${D07}","properties":{"a":{"type":123}}}`,
  },
  {
    name: 'draft07_nested_items_invalid_type',
    text: `{"$schema":"${D07}","items":{"type":"bogus"}}`,
  },
  {
    name: 'draft07_nested_allOf_invalid_type',
    text: `{"$schema":"${D07}","allOf":[{"type":123}]}`,
  },
  {
    name: 'draft07_nested_definitions_required_not_array',
    text: `{"$schema":"${D07}","definitions":{"a":{"required":"x"}}}`,
  },
  // --- trailing # normalization and unbundled https ---
  {
    name: 'draft07_schema_id_without_hash_selects_bundle',
    text: `{"$schema":"${D07_ID}","type":123}`,
  },
  {
    name: 'draft07_https_schema_id_loads_from_host',
    text: `{"$schema":"${HTTPS_D07}#","type":123}`,
  },
  {
    name: 'draft07_https_schema_id_without_request_service',
    text: `{"$schema":"${HTTPS_D07}#","type":123}`,
    requestService: false,
  },
  // --- no request service needed for the bundled http ids ---
  {
    name: 'draft07_no_request_service_valid',
    text: validSchemaDoc(D07),
    requestService: false,
  },
  {
    name: 'draft07_no_request_service_invalid',
    text: `{"$schema":"${D07}","type":123}`,
    requestService: false,
  },
  // --- fileMatch / $ref to a bundled contribution handle ---
  {
    name: 'draft07_fileMatch_bundled_id_without_inline_schema',
    text: '{"type":123}',
    schemas: [{ uri: D07, fileMatch: ['schema.json'] }],
  },
  {
    name: 'draft07_fileMatch_schema_ref_to_bundled_id',
    text: '{"type":123}',
    schemas: [
      {
        uri: 'file:///work/project/custom.json',
        fileMatch: ['schema.json'],
        schema: { $ref: D07 },
      },
    ],
  },
  // --- draft-04: valid docs and meta-schema violations ---
  {
    name: 'draft04_valid_schema_document',
    text: validSchemaDoc(D04),
  },
  {
    name: 'draft04_unknown_keyword_allowed',
    text: `{"$schema":"${D04}","foo":1}`,
  },
  {
    name: 'draft04_invalid_type_number',
    text: `{"$schema":"${D04}","type":123}`,
  },
  {
    name: 'draft04_invalid_type_name',
    text: `{"$schema":"${D04}","type":"bogus"}`,
  },
  {
    name: 'draft04_required_not_array',
    text: `{"$schema":"${D04}","required":"foo"}`,
  },
  {
    name: 'draft04_required_empty_array',
    text: `{"$schema":"${D04}","required":[]}`,
  },
  {
    name: 'draft04_required_duplicate_items',
    text: `{"$schema":"${D04}","required":["a","a"]}`,
  },
  {
    name: 'draft04_id_type_number',
    text: `{"$schema":"${D04}","id":123}`,
  },
  {
    name: 'draft04_dependencies_value_number',
    text: `{"$schema":"${D04}","dependencies":{"a":123}}`,
  },
  {
    name: 'draft04_additionalProperties_type_number',
    text: `{"$schema":"${D04}","additionalProperties":123}`,
  },
  {
    name: 'draft04_nested_property_invalid_type',
    text: `{"$schema":"${D04}","properties":{"a":{"type":123}}}`,
  },
  {
    name: 'draft04_schema_id_without_hash_selects_bundle',
    text: `{"$schema":"${D04_ID}","type":123}`,
  },
  {
    name: 'draft04_no_request_service_valid',
    text: validSchemaDoc(D04),
    requestService: false,
  },
  {
    name: 'draft04_no_request_service_invalid',
    text: `{"$schema":"${D04}","type":123}`,
    requestService: false,
  },
];

// ---------------------------------------------------------------------------
// 3. Sequences: resetSchema / override / caching.
// ---------------------------------------------------------------------------

const sequenceFixtures = [
  {
    name: 'draft07_reset_clears_bundle_then_host_loads_and_caches',
    request: {
      [HTTPS_D07]: '{"type":"object","required":["x"]}',
    },
    steps: [
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
      { op: 'resetSchema', uri: D07 },
      { op: 'resetSchema', uri: D07_ID },
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
    ],
  },
  {
    name: 'draft04_reset_without_request_service_reports_768',
    requestService: false,
    steps: [
      {
        op: 'validate',
        text: `{"$schema":"${D04}","type":123}`,
      },
      { op: 'resetSchema', uri: D04 },
      {
        op: 'validate',
        text: `{"$schema":"${D04}","type":123}`,
      },
    ],
  },
  {
    name: 'draft07_reset_keeps_draft04_bundle',
    requestService: false,
    steps: [
      { op: 'resetSchema', uri: D07_ID },
      {
        op: 'validate',
        text: `{"$schema":"${D04}","type":123}`,
      },
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
      { op: 'resetSchema', uri: D04 },
    ],
  },
  {
    name: 'configured_inline_override_beats_bundle_and_reset_loads_host',
    schemas: [
      { uri: D07, schema: { type: 'object', required: ['foo'] } },
    ],
    request: {
      [HTTPS_D07]: '{"type":"object","required":["x"]}',
    },
    steps: [
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
      { op: 'resetSchema', uri: D07 },
      { op: 'resetSchema', uri: D07_ID },
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
    ],
  },
  {
    name: 'configured_inline_override_without_hash_beats_bundle',
    schemas: [
      { uri: D07_ID, schema: { type: 'object', required: ['foo'] } },
    ],
    steps: [
      {
        op: 'validate',
        text: `{"$schema":"${D07}","type":123}`,
      },
      { op: 'resetSchema', uri: D07 },
    ],
  },
];

// ---------------------------------------------------------------------------
// 4. Completion fixtures (cursor marker `|`).
// ---------------------------------------------------------------------------

const completionFixtures = [
  {
    name: 'dollar_schema_completion_two_bundled_ids',
    raw: '{"$schema": "|"}',
  },
  {
    name: 'dollar_schema_completion_with_existing_value',
    raw: '{"$schema":"http|',
  },
  {
    name: 'draft07_meta_schema_property_completion',
    raw: `{"$schema":"${D07}","ty|`,
  },
  {
    name: 'draft04_meta_schema_property_completion',
    raw: `{"$schema":"${D04}","ty|`,
  },
  {
    name: 'draft07_nested_meta_schema_property_completion',
    raw: `{"$schema":"${D07}","properties":{"a":{"ty|`,
  },
];

// ---------------------------------------------------------------------------
// 5. Hover fixtures (cursor marker `|`).
// ---------------------------------------------------------------------------

const hoverFixtures = [
  {
    name: 'draft07_hover_type_key',
    raw: `{"$schema":"${D07}","ty|pe":"string"}`,
  },
  {
    name: 'draft07_hover_type_value',
    raw: `{"$schema":"${D07}","type":"st|ring"}`,
  },
  {
    name: 'draft04_hover_type_key',
    raw: `{"$schema":"${D04}","ty|pe":"string"}`,
  },
  {
    name: 'draft07_hover_required_key',
    raw: `{"$schema":"${D07}","req|uired":["a"]}`,
  },
  {
    name: 'draft07_hover_nested_property',
    raw: `{"$schema":"${D07}","properties":{"a":{"ty|pe":"string"}}}`,
  },
];

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------

async function captureCompletion() {
  const out = [];
  for (const fixture of completionFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = fixture.uri || DEFAULT_URI;
    const languageId = fixture.languageId || 'json';
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
      workspaceContext,
    });
    service.configure({
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
      schemas: freshSchemas(fixture.schemas),
    });
    const doc = TextDocument.create(uri, languageId, 1, text);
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
      uri,
      languageId,
      schemas: freshSchemas(fixture.schemas),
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
    const uri = fixture.uri || DEFAULT_URI;
    const languageId = fixture.languageId || 'json';
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
      workspaceContext,
    });
    service.configure({
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
      schemas: freshSchemas(fixture.schemas),
    });
    const doc = TextDocument.create(uri, languageId, 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const hover = await service.doHover(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId,
      schemas: freshSchemas(fixture.schemas),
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

// ---------------------------------------------------------------------------
// Run and write.
// ---------------------------------------------------------------------------

const diagnostics = [];
for (const fixture of diagnosticFixtures) {
  diagnostics.push(await runDiagnosticCase(fixture));
}

const sequences = [];
for (const fixture of sequenceFixtures) {
  sequences.push(await runSequenceCase(fixture));
}

const completion = await captureCompletion();
const hover = await captureHover();

const reference = {
  meta: {
    upstream: 'vscode-json-languageservice@5.3.11',
    capturedBy:
      'test/monaco/languages/json/tools/capture_schema_bundled.mjs',
    description:
      'Bundled draft-04/draft-07 meta-schema bodies and their resolution semantics, captured from upstream configuration.js / jsonSchemaService.js / jsonLanguageService.js.',
    sourceRefs: [
      'lib/esm/services/configuration.js (schemaContributions.schemas; 5,942 / 7,109-byte bodies after description injection)',
      'lib/esm/jsonLanguageService.js:10,20-21 (setSchemaContributions)',
      'lib/esm/services/jsonSchemaService.js:201-208 (setSchemaContributions/addSchemaHandle), 163-168 (normalizeId), 240-248 (clearExternalSchemas contribution restore)',
    ],
    conventions:
      'Diagnostics are full upstream records with 1-based [startLine, startColumn, endLine, endColumn] ranges. Sequence steps record the request URIs made since the previous step; resetSchema results are upstream onResourceChange booleans. Completion/hover use 1-based positions/ranges and {kind, value} markup; requests are the schemaRequestService calls observed by the recording host (missing entries throw HTTP 404).',
  },
  schemaBodies,
  diagnostics,
  sequences,
  completion,
  hover,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
console.log(
  `wrote ${path.relative(process.cwd(), outFile)}: ` +
    `${diagnostics.length} diagnostic cases, ${sequences.length} sequences, ` +
    `${completion.length} completion cases, ${hover.length} hover cases`,
);
