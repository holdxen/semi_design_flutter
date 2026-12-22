#!/usr/bin/env node
// Captures canonical upstream JSON Schema URI-normalization and handle-reset
// behavior for the Dart JSON language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11` + `vscode-uri@3.0.8`
//   * `jsonSchemaService.js` `normalizeId(id)` =
//       URI.parse(id).toString(true)          (raw id on parse error)
//     and `normalizeResourceForMatching(resource)` =
//       URI.parse(resource).with({fragment:null, query:null}).toString(true)
//     (`URI.parse`/`toString(skipEncoding)` live in vscode-uri `lib/umd/uri.js`).
//   * `JSONSchemaService.onResourceChange(uri)` is exposed as
//     `JSONLanguageService.resetSchema(uri)` (`jsonLanguageService.js:58`):
//     it walks `handle.uri === uri || handle.dependencies.has(curr)` and
//     returns `hasChanges = !!handle.unresolvedSchema`; inline association
//     schemas (`configure({schemas})` → `registerExternalSchema` →
//     `addSchemaHandle(id, schema)`) and the bundled draft contributions have
//     `unresolvedSchema` from the start, so clearing them returns `true`.
//   * `workspaceContext.resolveRelativePath` (VS Code json server / Monaco
//     JSON worker) =
//     `Utils.resolvePath(URI.parse(resource.substring(0, lastIndexOf('/')+1)),
//      relativePath).toString()`; `Utils.resolvePath` treats `relativePath`
//     as a literal POSIX path (no query/fragment parsing, dot-segment
//     collapse, standard percent-encoding before the final `normalizeId`).
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_uri_reset.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_uri_reset.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Diagnostics are recorded as their
// message strings (the schema-resolution contract these fixtures pin); request
// URIs are recorded in call order.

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
  'upstream_json_schema_uri_reset_reference.json',
);

const P = 'file:///work/project';
const configUri = `${P}/config.json`;
const itemUri = `${P}/item.json`;

// Mirrors `workspaceContext.resolveRelativePath` in
// extensions/json-language-features/server/src/jsonServer.ts.
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

// The two formula functions from `jsonSchemaService.js` (not exported there).
function normalizeId(id) {
  try {
    return URI.parse(id).toString(true);
  } catch (e) {
    return id;
  }
}

function normalizeResourceForMatching(resource) {
  try {
    return URI.parse(resource).with({ fragment: null, query: null }).toString(true);
  } catch (e) {
    return resource;
  }
}

function freshSchemas(schemas) {
  return JSON.parse(JSON.stringify(schemas ?? []));
}

function makeService(fixture) {
  const calls = [];
  const params = {
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
  };
  if (!fixture.noRequestService) {
    params.schemaRequestService = async (uri) => {
      calls.push(uri);
      const request = fixture.request || {};
      if (Object.prototype.hasOwnProperty.call(request, uri)) {
        const value = request[uri];
        if (value && typeof value === 'object' && 'throw' in value) {
          throw new Error(value.throw);
        }
        return value;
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
  return { service, calls };
}

async function validate(service, text, uri) {
  const doc = TextDocument.create(uri, 'json', 1, text);
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, {});
  return diagnostics.map((d) => d.message);
}

// ---------------------------------------------------------------------------
// 1. normalizeId / normalizeResourceForMatching formula tables.
// ---------------------------------------------------------------------------
const normalizeCases = [
  // scheme / authority case: scheme case is PRESERVED, host is lowercased
  'HTTP://EXAMPLE.COM/Path',
  'http://Example.Com/Path',
  'HTTPS://Example.COM:8080/A/B',
  'http://example.com',
  'http://example.com:8080',
  'https://example.com?x=1',
  'file://host',
  'foo://host',
  'http:foo',
  'schemaservice://combinedSchema',
  'http://user:Pass@Example.COM/Path',
  'http://user@Example.COM:8080/Path',
  'file://Server/Share/Path.JSON',
  'FILE://LOCALHOST/C:/Schema.json',
  'file:///C:/Users/Test/My%20Schema.json',
  'file:///c:/Users/Test/My%20Schema.json',
  // percent-decoding in the path/query, minimal re-encoding of # / ?
  'file:///work/a%20b/c%2Fd.json',
  'http://example.com/a%2Fb/c.json',
  'http://example.com/a%41b.json',
  'http://example.com/a%23b%3Fc.json',
  'http://example.com/a%25b.json',
  'http://example.com/a%7Eb.json',
  'http://example.com/a%5Cb.json',
  'http://example.com/a%2fb',
  'http://example.com/Path%20with%20space/File.json',
  'http://example.com/a%C3%A9.json',
  'http://example.com/a%C3',
  'http://example.com/a%4G',
  'http://example.com/a%41%ZZ',
  'HTTP://example.com/%48%45%4c%4c%4f?q=%57#%46',
  // dot segments are NOT collapsed (literal or percent-encoded)
  'http://example.com/a/../b.json',
  'http://example.com/./a/b.json',
  'http://example.com/a/%2E%2E/b.json',
  'http://example.com/a/b/..',
  'http://example.com/a/b/',
  // query: preserved, canonical percent-decoding, only #/? re-encoded
  'http://EXAMPLE.com/Path?Key=Value&Enc=%2F%20%41',
  'http://example.com/Path?q=a b',
  'http://example.com/Path?q=a%23b',
  'http://example.com/Path?q=a?b',
  'http://example.com/Path?',
  'http://example.com/Path?q=1#',
  // fragment: kept (percent-decoded, raw), trailing empty # dropped
  'http://example.com/Path#Frag%20Ment',
  'http://example.com/Path#Frag#More',
  'http://example.com/Path#A%23B',
  'http://example.com/Path#a?b',
  'http://example.com/Path#',
  'http://example.com/Path##',
  'http://json-schema.org/draft-07/schema#',
  'http://json-schema.org/draft-07/schema',
  // relative / scheme-less inputs get the implicit file scheme
  'foo/bar.json',
  './a.json',
  '../a.json',
  'a.json',
  '/abs/path.json',
  'C:\\foo\\bar.json',
  '//host/path.json',
  // non-hierarchical schemes / unknown authority
  'urn:example:Animal:Ferret%20Nose',
  'foo:bar#baz',
  'schemaservice://combinedSchema/a%2Fb',
  'schemaservice://combinedSchema/http%3A%2F%2Fexample.com%2Fa',
  'vscode-json-languageservice://schemas/x.json',
  // invalid URIs: normalizeId returns the raw input (catch branch)
  ' http://example.com/a ',
  'http://exa mple.com/a',
  '',
];

const resourceCases = [
  'file:///work/project/item.json',
  'file:///work/project/item.json?v=1#x',
  'HTTP://Example.COM/a%20b/Item.JSON?q=1#f',
  'file:///work/My%20Docs/../item.json#/foo',
  'item.json?v=1',
  'file:///C:/Item.json',
  'http://example.com/a%2Fb',
  'http://example.com/a/../item.json?x=1#y',
  'file:///work/%E2%9C%93/item.json#frag',
  ' http://example.com/a ',
];

// ---------------------------------------------------------------------------
// 2. relative path resolution (literal POSIX path + encoded URI + normalizeId).
// ---------------------------------------------------------------------------
const relativeInputs = [
  './schema.json',
  '../shared/schema.json',
  'schema.json',
  '/root-schema.json',
  'a/./b/../c.json',
  './schema.json?x=1',
  './schema.json#frag',
  'my schema.json',
  'Schema%20A.json',
  './a%2Fb.json',
  './a%41.json',
  '//host/path.json',
  './x/../y.json',
  '../x.json',
  './a/b/',
  './.hidden.json',
  './a//b.json',
  './caf%C3%A9.json',
  './café.json',
  '',
];
const relativeCases = [];
for (const resource of [
  'file:///work/project/config.json',
  'http://example.com/dir/a.json',
]) {
  for (const relativePath of relativeInputs) {
    let resolved;
    try {
      resolved = workspaceContext.resolveRelativePath(relativePath, resource);
    } catch (e) {
      resolved = `ERR:${e.message}`;
    }
    relativeCases.push({
      relativePath,
      resource,
      resolved,
      normalized: resolved.startsWith('ERR:') ? resolved : normalizeId(resolved),
    });
  }
}

// ---------------------------------------------------------------------------
// 3. Inline-schema selection / request behavior under URI normalization.
// ---------------------------------------------------------------------------
const declineSchemaText = JSON.stringify({
  type: 'object',
  properties: { a: { type: 'number' } },
  required: ['a'],
});
const declineSchema = JSON.parse(declineSchemaText);

const resolutionCases = [
  {
    name: 'inline_matches_uppercase_scheme_host_percent_space',
    schemas: [
      {
        uri: 'HTTP://Example.COM/Schema%20A.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"HTTP://Example.COM/Schema%20A.json","a":"x"}',
  },
  {
    name: 'inline_matches_host_case_and_percent_decoded_space',
    schemas: [
      {
        uri: 'HTTP://Example.COM/Schema%20A.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"HTTP://example.com/Schema A.json","a":"x"}',
  },
  {
    name: 'inline_scheme_case_is_significant',
    schemas: [
      {
        uri: 'HTTP://Example.COM/Schema%20A.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/Schema A.json","a":"x"}',
  },
  {
    name: 'inline_matches_relative_after_percent_decoding',
    schemas: [
      {
        uri: 'file:///work/project/schema%41.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./schemaA.json","a":"x"}',
  },
  {
    name: 'inline_matches_percent_encoded_slash',
    schemas: [
      {
        uri: 'http://example.com/a%2Fb.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/a/b.json","a":"x"}',
  },
  {
    name: 'inline_dot_segments_literal_match',
    schemas: [
      {
        uri: 'http://example.com/a/../b.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/a/../b.json","a":"x"}',
  },
  {
    name: 'inline_dot_segments_are_not_resolved',
    schemas: [
      {
        uri: 'http://example.com/a/../b.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/b.json","a":"x"}',
  },
  {
    name: 'inline_percent_encoded_dots_canonicalize',
    schemas: [
      {
        uri: 'http://example.com/a/%2E%2E/b.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/a/../b.json","a":"x"}',
  },
  {
    name: 'inline_query_is_part_of_handle_key',
    schemas: [
      {
        uri: 'http://example.com/schema.json?v=1',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://EXAMPLE.COM/schema.json?v=1","a":"x"}',
  },
  {
    name: 'inline_query_uppercase_scheme_is_distinct',
    schemas: [
      {
        uri: 'http://example.com/schema.json?v=1',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"HTTP://EXAMPLE.COM/schema.json?v=1","a":"x"}',
  },
  {
    name: 'inline_query_mismatch_loads',
    schemas: [
      {
        uri: 'http://example.com/schema.json?v=1',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/schema.json?v=2","a":"x"}',
  },
  {
    name: 'inline_fragment_is_part_of_handle_key',
    schemas: [
      {
        uri: 'http://example.com/frag.json#frag',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/frag.json#frag","a":"x"}',
  },
  {
    name: 'inline_fragment_mismatch_loads',
    schemas: [
      {
        uri: 'http://example.com/frag.json#frag',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/frag.json","a":"x"}',
  },
  {
    name: 'inline_trailing_hash_is_dropped_on_association',
    schemas: [
      {
        uri: 'http://example.com/trail.json#',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/trail.json","a":"x"}',
  },
  {
    name: 'inline_trailing_hash_is_dropped_on_schema_value',
    schemas: [
      {
        uri: 'http://example.com/trail.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"http://example.com/trail.json#","a":"x"}',
  },
  {
    name: 'inline_file_drive_letter_case_insensitive',
    schemas: [
      {
        uri: 'file:///C:/Schemas/Item.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"file:///c:/Schemas/Item.json","a":"x"}',
  },
  {
    name: 'inline_file_authority_case_insensitive',
    schemas: [
      {
        uri: 'file://Server/Share/Item.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"file://server/Share/Item.json","a":"x"}',
  },
  {
    name: 'relative_schema_query_becomes_path_escape',
    schemas: [],
    request: {
      'file:///work/project/schema.json%3Fx=1': declineSchemaText,
    },
    text: '{"$schema":"./schema.json?x=1","a":"x"}',
  },
  {
    name: 'relative_schema_query_does_not_match_query_association',
    schemas: [
      {
        uri: 'file:///work/project/schema.json?x=1',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./schema.json?x=1","a":"x"}',
  },
  {
    name: 'relative_schema_fragment_does_not_match_fragment_association',
    schemas: [
      {
        uri: 'file:///work/project/schema.json#frag',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./schema.json#frag","a":"x"}',
  },
  {
    name: 'absolute_schema_fragment_matches_fragment_association',
    schemas: [
      {
        uri: 'file:///work/project/schema.json#frag',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"file:///work/project/schema.json#frag","a":"x"}',
  },
  {
    name: 'relative_schema_percent_encoding_is_not_double_decoded',
    schemas: [
      {
        uri: 'file:///work/project/Schema%20A.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./Schema%20A.json","a":"x"}',
  },
  {
    name: 'relative_schema_literal_space_matches_percent_association',
    schemas: [
      {
        uri: 'file:///work/project/Schema%20A.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./Schema A.json","a":"x"}',
  },
  {
    name: 'relative_schema_dot_segments_collapse',
    schemas: [
      {
        uri: 'file:///work/project/schema.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"./a/../schema.json","a":"x"}',
  },
  {
    name: 'absolute_schema_dot_segments_are_not_collapsed',
    schemas: [
      {
        uri: 'file:///work/project/schema.json',
        schema: declineSchema,
      },
    ],
    text: '{"$schema":"file:///work/project/a/../schema.json","a":"x"}',
  },
  {
    name: 'external_ref_to_fragment_handle_base_loads_and_fails',
    schemas: [
      {
        uri: 'http://example.com/root.json',
        schema: {
          type: 'object',
          properties: {
            x: { $ref: 'http://example.com/frag.json#frag' },
          },
        },
      },
      {
        uri: 'http://example.com/frag.json#frag',
        schema: {
          definitions: { leaf: { type: 'number' } },
        },
      },
    ],
    text: '{"$schema":"http://example.com/root.json","x":1}',
  },
  {
    name: 'external_ref_to_other_query_handle_loads_and_fails',
    schemas: [
      {
        uri: 'http://example.com/root.json',
        schema: {
          type: 'object',
          properties: {
            x: { $ref: 'http://example.com/schema.json?v=2' },
          },
        },
      },
      {
        uri: 'http://example.com/schema.json?v=1',
        schema: { type: 'object', properties: { x: { type: 'string' } } },
      },
    ],
    text: '{"$schema":"http://example.com/root.json","x":"s"}',
  },
  {
    name: 'external_ref_host_case_matches_inline_leaf_handle',
    schemas: [
      {
        uri: 'http://example.com/root.json',
        schema: {
          type: 'object',
          properties: { x: { $ref: 'http://EXAMPLE.COM/leaf.json' } },
        },
      },
      {
        uri: 'http://example.com/leaf.json',
        schema: { type: 'number' },
      },
    ],
    text: '{"$schema":"http://example.com/root.json","x":"s"}',
  },
  {
    name: 'external_ref_scheme_case_is_a_distinct_handle',
    schemas: [
      {
        uri: 'http://example.com/root.json',
        schema: {
          type: 'object',
          properties: { x: { $ref: 'HTTP://example.com/leaf.json' } },
        },
      },
      {
        uri: 'http://example.com/leaf.json',
        schema: { type: 'number' },
      },
    ],
    text: '{"$schema":"http://example.com/root.json","x":"s"}',
  },
  {
    name: 'external_ref_query_matches_inline_leaf_handle',
    schemas: [
      {
        uri: 'http://example.com/root.json',
        schema: {
          type: 'object',
          properties: { x: { $ref: 'http://example.com/leaf.json?v=1' } },
        },
      },
      {
        uri: 'http://example.com/leaf.json?v=1',
        schema: { type: 'number' },
      },
    ],
    text: '{"$schema":"http://example.com/root.json","x":"s"}',
  },
  {
    name: 'relative_ref_query_becomes_path_escape',
    schemas: [],
    request: {
      'file:///work/project/root.json': JSON.stringify({
        type: 'object',
        properties: { x: { $ref: 'b.json?v=1' } },
      }),
      'file:///work/project/b.json%3Fv=1': JSON.stringify({
        type: 'number',
      }),
    },
    text: '{"$schema":"./root.json","x":"s"}',
  },
  {
    name: 'relative_ref_percent_name_is_not_double_decoded',
    schemas: [],
    request: {
      'file:///work/project/root.json': JSON.stringify({
        type: 'object',
        properties: { x: { $ref: 'Schema%20A.json' } },
      }),
      'file:///work/project/Schema%20A.json': JSON.stringify({
        type: 'number',
      }),
    },
    text: '{"$schema":"./root.json","x":"s"}',
  },
  {
    name: 'relative_ref_literal_space_name_requests_decoded_space',
    schemas: [],
    request: {
      'file:///work/project/root.json': JSON.stringify({
        type: 'object',
        properties: { x: { $ref: 'Schema A.json' } },
      }),
      'file:///work/project/Schema A.json': JSON.stringify({
        type: 'number',
      }),
    },
    text: '{"$schema":"./root.json","x":"s"}',
  },
  {
    name: 'filematch_resource_percent_and_query_normalize',
    schemas: [
      {
        uri: 'file:///work/project/fm-schema.json',
        fileMatch: ['*.json'],
        schema: declineSchema,
      },
    ],
    text: '{"a":"x"}',
    uri: 'file:///work/My%20Docs/item.json?v=1#frag',
  },
  {
    name: 'filematch_resource_host_case_and_scheme_case',
    schemas: [
      {
        uri: 'http://example.com/fm-schema.json',
        fileMatch: ['*.json'],
        schema: declineSchema,
      },
    ],
    text: '{"a":"x"}',
    uri: 'HTTP://EXAMPLE.COM/item.json?v=1',
  },
  {
    name: 'filematch_combined_two_branches_validate_and_load',
    schemas: [
      { uri: `${P}/fm-schema-1.json`, fileMatch: ['*.json'] },
      { uri: `${P}/fm-schema-2.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/fm-schema-1.json`]: JSON.stringify({
        type: 'object',
        required: ['a'],
        properties: { a: { type: 'string' } },
      }),
      [`${P}/fm-schema-2.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { type: 'number' } },
      }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'filematch_combined_branches_with_external_refs',
    schemas: [
      { uri: `${P}/fm-ref-1.json`, fileMatch: ['*.json'] },
      { uri: `${P}/fm-ref-2.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/fm-ref-1.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: 'shared-value.json' } },
      }),
      [`${P}/fm-ref-2.json`]: JSON.stringify({
        type: 'object',
        required: ['b'],
        properties: { b: { type: 'number' } },
      }),
      [`${P}/shared-value.json`]: JSON.stringify({ type: 'string' }),
    },
    text: '{"a":1}',
    uri: itemUri,
  },
];

// ---------------------------------------------------------------------------
// 4. Handle reset sequences (`resetSchema` = upstream `onResourceChange`).
// ---------------------------------------------------------------------------
const inlineUri = `${P}/inline-schema.json`;
const neverMatchedUri = `${P}/never-matched.json`;
const inlineAssociation = {
  uri: inlineUri,
  fileMatch: ['item.json'],
  schema: declineSchema,
};

const sequenceCases = [
  {
    name: 'inline_only_reset_is_true_then_reloads_from_host',
    schemas: [inlineAssociation],
    request: { [inlineUri]: declineSchemaText },
    steps: [
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: inlineUri },
      { op: 'resetSchema', uri: inlineUri },
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: inlineUri },
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
    ],
  },
  {
    name: 'configured_inline_handle_resets_before_any_validation',
    schemas: [inlineAssociation],
    request: { [inlineUri]: declineSchemaText },
    steps: [
      { op: 'resetSchema', uri: inlineUri },
      { op: 'resetSchema', uri: inlineUri },
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
    ],
  },
  {
    name: 'never_matched_inline_association_is_still_a_handle',
    schemas: [
      inlineAssociation,
      {
        uri: neverMatchedUri,
        fileMatch: ['*.txt'],
        schema: declineSchema,
      },
    ],
    request: {},
    steps: [
      { op: 'resetSchema', uri: neverMatchedUri },
      { op: 'resetSchema', uri: neverMatchedUri },
      { op: 'validate', text: '{"a":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: inlineUri },
    ],
  },
  {
    name: 'reset_uri_normalization_equivalence',
    schemas: [
      { uri: 'HTTP://Example.COM/Schema%20A.json', schema: declineSchema },
    ],
    request: {},
    steps: [
      // different scheme case: no handle match
      { op: 'resetSchema', uri: 'http://example.com/Schema A.json' },
      // host case + percent encoding: matches the uppercase-scheme handle
      { op: 'resetSchema', uri: 'HTTP://example.com/Schema A.json' },
      { op: 'resetSchema', uri: 'HTTP://example.com/Schema%20A.json' },
    ],
  },
  {
    name: 'reset_inline_fragment_query_handle_keys',
    schemas: [
      { uri: 'http://example.com/frag.json#frag', schema: declineSchema },
      { uri: 'http://example.com/q.json?v=1', schema: declineSchema },
    ],
    request: {},
    steps: [
      { op: 'resetSchema', uri: 'HTTP://EXAMPLE.COM/frag.json#frag' },
      { op: 'resetSchema', uri: 'http://example.com/frag.json' },
      { op: 'resetSchema', uri: 'http://example.com/frag.json#frag' },
      { op: 'resetSchema', uri: 'http://example.com/frag.json#frag' },
      { op: 'resetSchema', uri: 'http://example.com/q.json?v=2' },
      { op: 'resetSchema', uri: 'http://example.com/q.json?v=1' },
    ],
  },
  {
    name: 'reset_draft_contribution_and_unknown_handles',
    schemas: [],
    request: {},
    steps: [
      { op: 'resetSchema', uri: 'http://json-schema.org/draft-04/schema' },
      { op: 'resetSchema', uri: 'http://json-schema.org/draft-04/schema' },
      { op: 'resetSchema', uri: 'http://json-schema.org/draft-07/schema#' },
      { op: 'resetSchema', uri: 'http://json-schema.org/draft-04/schema#' },
      { op: 'resetSchema', uri: 'file:///no/handle.json' },
      { op: 'resetSchema', uri: '' },
    ],
  },
  {
    name: 'reset_loaded_handle_by_normalized_equivalence',
    schemas: [],
    request: {
      'HTTP://example.com/Schema A.json': declineSchemaText,
    },
    steps: [
      {
        op: 'validate',
        text: '{"$schema":"HTTP://Example.COM/Schema%20A.json","a":"x"}',
        uri: configUri,
      },
      {
        op: 'resetSchema',
        uri: 'http://example.com/Schema A.json',
      },
      {
        op: 'resetSchema',
        uri: 'HTTP://Example.COM/Schema%20A.json',
      },
      {
        op: 'validate',
        text: '{"$schema":"HTTP://Example.COM/Schema%20A.json","a":"x"}',
        uri: configUri,
      },
      { op: 'resetSchema', uri: 'HTTP://example.com/Schema A.json' },
      { op: 'resetSchema', uri: 'HTTP://example.com/Schema A.json' },
    ],
  },
];

// Reset dependency graph with an inline root: A (inline) -> B -> C; both
// remote schemas are loaded from the host.
const A = `${P}/schemas/a.json`;
const B = `${P}/schemas/nested/b.json`;
const C = `${P}/schemas/c.json`;
const aText = JSON.stringify({
  type: 'object',
  required: ['a'],
  properties: { a: { $ref: 'nested/b.json#/definitions/thing' } },
});
const bText = JSON.stringify({
  definitions: {
    thing: { $ref: '../c.json#/definitions/num' },
  },
});
const cText = JSON.stringify({
  definitions: { num: { type: 'number' } },
});
sequenceCases.push({
  name: 'reset_dependencies_with_inline_root_clears_transitively',
  schemas: [{ uri: A, schema: JSON.parse(aText) }],
  request: { [A]: aText, [B]: bText, [C]: cText },
  steps: [
    { op: 'validate', text: '{"$schema":"./schemas/a.json","a":"x"}', uri: configUri },
    { op: 'validate', text: '{"$schema":"./schemas/a.json","a":"x"}', uri: configUri },
    { op: 'resetSchema', uri: C },
    { op: 'validate', text: '{"$schema":"./schemas/a.json","a":"x"}', uri: configUri },
    { op: 'resetSchema', uri: B },
    { op: 'validate', text: '{"$schema":"./schemas/a.json","a":"x"}', uri: configUri },
    { op: 'resetSchema', uri: A },
    { op: 'validate', text: '{"$schema":"./schemas/a.json","a":"x"}', uri: configUri },
    { op: 'resetSchema', uri: A },
    { op: 'resetSchema', uri: `${P}/schemas/unknown.json` },
  ],
});

// Failed loads without a request service still materialize the upstream
// `SchemaHandle`: `loadSchema` resolves `new UnresolvedSchema({}, [error])`
// into `handle.unresolvedSchema`, so `onResourceChange` reports `true` once
// and the next validation loads again (still reporting the no-service error).
// The same holds for a `$ref` target handle (`resolveExternalLink` calls
// `getOrAddSchemaHandle(uri)` → `getUnresolvedSchema()` → `loadSchema`) and
// the failed target clears the inline parent that depends on it.
const fm1Uri = `${P}/fm-1.json`;
const fm2Uri = `${P}/fm-2.json`;
const inlineRootUri = `${P}/root.json`;
const missingLeafUri = `${P}/missing-leaf.json`;
sequenceCases.push(
  {
    name: 'no_request_service_root_failure_handle_reset',
    schemas: [],
    noRequestService: true,
    request: {},
    steps: [
      { op: 'validate', text: '{"$schema":"./missing.json"}', uri: configUri },
      { op: 'resetSchema', uri: `${P}/missing.json` },
      { op: 'resetSchema', uri: `${P}/missing.json` },
      { op: 'validate', text: '{"$schema":"./missing.json"}', uri: configUri },
      { op: 'resetSchema', uri: `${P}/missing.json` },
      { op: 'resetSchema', uri: `${P}/missing.json` },
    ],
  },
  {
    name: 'no_request_service_filematch_failure_handle_reset',
    schemas: [{ uri: fm1Uri, fileMatch: ['*.json'] }],
    noRequestService: true,
    request: {},
    steps: [
      { op: 'validate', text: '{"a":1}', uri: itemUri },
      { op: 'resetSchema', uri: fm1Uri },
      { op: 'resetSchema', uri: fm1Uri },
      { op: 'validate', text: '{"a":1}', uri: itemUri },
      { op: 'resetSchema', uri: fm1Uri },
    ],
  },
  {
    name: 'no_request_service_multi_filematch_resets_branches',
    schemas: [
      { uri: fm1Uri, fileMatch: ['*.json'] },
      { uri: fm2Uri, fileMatch: ['*.json'] },
    ],
    noRequestService: true,
    request: {},
    steps: [
      { op: 'validate', text: '{"a":1}', uri: itemUri },
      { op: 'resetSchema', uri: fm2Uri },
      { op: 'resetSchema', uri: fm2Uri },
      { op: 'resetSchema', uri: fm1Uri },
      { op: 'resetSchema', uri: fm1Uri },
      { op: 'validate', text: '{"a":1}', uri: itemUri },
      { op: 'resetSchema', uri: fm1Uri },
      { op: 'resetSchema', uri: fm2Uri },
    ],
  },
  {
    name: 'no_request_service_ref_failure_handle_reset',
    schemas: [
      {
        uri: inlineRootUri,
        schema: {
          type: 'object',
          properties: { x: { $ref: './missing-leaf.json' } },
        },
      },
    ],
    noRequestService: true,
    request: {},
    steps: [
      {
        op: 'validate',
        text: '{"$schema":"./root.json","x":"s"}',
        uri: configUri,
      },
      { op: 'resetSchema', uri: missingLeafUri },
      { op: 'resetSchema', uri: missingLeafUri },
      {
        op: 'validate',
        text: '{"$schema":"./root.json","x":"s"}',
        uri: configUri,
      },
      { op: 'resetSchema', uri: inlineRootUri },
      { op: 'resetSchema', uri: inlineRootUri },
    ],
  },
);

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------
async function captureResolutionCase(fixture) {
  const { service, calls } = makeService(fixture);
  const diagnostics = await validate(
    service,
    fixture.text,
    fixture.uri ?? configUri,
  );
  return {
    name: fixture.name,
    schemas: freshSchemas(fixture.schemas),
    request: fixture.request ?? {},
    text: fixture.text,
    uri: fixture.uri ?? configUri,
    requests: [...calls],
    diagnostics,
  };
}

async function captureSequenceCase(fixture) {
  const { service, calls } = makeService(fixture);
  const steps = [];
  for (const step of fixture.steps) {
    calls.length = 0;
    if (step.op === 'validate') {
      const diagnostics = await validate(service, step.text, step.uri);
      steps.push({
        ...step,
        requests: [...calls],
        diagnostics,
      });
    } else if (step.op === 'resetSchema') {
      steps.push({
        ...step,
        requests: [...calls],
        result: service.resetSchema(step.uri),
      });
    } else {
      throw new Error(`unknown step op: ${step.op}`);
    }
  }
  return {
    name: fixture.name,
    noRequestService: fixture.noRequestService === true,
    schemas: freshSchemas(fixture.schemas),
    request: fixture.request ?? {},
    steps,
  };
}

async function main() {
  const result = {
    upstream: 'vscode-json-languageservice@5.3.11 + vscode-uri@3.0.8',
    description:
      'Upstream oracle for JSON Schema URI normalization (normalizeId / normalizeResourceForMatching / workspaceContext.resolveRelativePath) and resetSchema (JSONSchemaService.onResourceChange) handle clearing, including inline association handles and dependency clearing.',
    notes: [
      'normalizeCases record URI.parse(id).toString(true) — the exact expression in jsonSchemaService.js normalizeId — or the raw id when URI.parse throws (leading-space / invalid scheme inputs). Scheme case is preserved, the host is lowercased, path/query are percent-decoded once and re-emit only # and ? encoded, fragments are emitted raw, trailing empty # is dropped, dot segments are NOT collapsed.',
      'resourceCases record URI.parse(resource).with({fragment: null, query: null}).toString(true) — normalizeResourceForMatching, used for document URI fileMatch matching.',
      'relativeCases record workspaceContext.resolveRelativePath(relativePath, resource): Utils.resolvePath(URI.parse(base), relativePath).toString() followed by normalizeId. relativePath is a literal POSIX path: ? and # become %3F/%23, a literal %XX is double-encoded once and survives normalizeId as a canonical %XX, dot segments collapse before normalization.',
      'resolutionCases validate one document; requests lists schemaRequestService calls in order; diagnostics are the upstream message strings (missing request entries throw HTTP 404).',
      'sequenceCases replay one configured service; each step records the requests it made, and either diagnostics (validate) or the boolean resetSchema result. resetSchema maps to upstream JSONSchemaService.onResourceChange(uri), which clears handles whose uri equals the normalized argument or whose dependencies transitively include it; handles with unresolvedSchema (loaded or inline association content, and the bundled draft-04/draft-07 contribution schemas) make it return true. Clearing an inline handle removes its content, so the next validation loads that URI through schemaRequestService.',
    ],
    normalizeCases: normalizeCases.map((id) => ({
      id,
      normalized: normalizeId(id),
    })),
    resourceCases: resourceCases.map((uri) => ({
      uri,
      normalized: normalizeResourceForMatching(uri),
    })),
    relativeCases,
    resolutionCases: [],
    sequenceCases: [],
  };

  for (const fixture of resolutionCases) {
    result.resolutionCases.push(await captureResolutionCase(fixture));
  }
  for (const fixture of sequenceCases) {
    result.sequenceCases.push(await captureSequenceCase(fixture));
  }

  fs.writeFileSync(outFile, `${JSON.stringify(result, null, 2)}\n`);
  console.log(
    `captured ${result.normalizeCases.length} normalize, ${result.resourceCases.length} resource, ${result.relativeCases.length} relative, ${result.resolutionCases.length} resolution, ${result.sequenceCases.length} sequence cases -> ${outFile}`,
  );
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
