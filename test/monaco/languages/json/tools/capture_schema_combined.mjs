#!/usr/bin/env node
// Captures canonical upstream JSON Schema *combined fileMatch* resolution
// behavior for the Dart JSON language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11` from the Monaco checkout's
// `node_modules` (the package behind Monaco's JSON worker).
//   * `JSONSchemaService.getSchemaForResource` -> `createCombinedSchema`
//     (jsonSchemaService.js:531-560): several matching `fileMatch` ids become
//     one synthetic handle
//     `schemaservice://combinedSchema/<encodeURIComponent(resource)>` whose
//     content is `{allOf: [{$ref: id}, ...]}`, and `getSchemaForResource`
//     returns that handle's `getResolvedSchema()`.
//   * `resolveSchemaContent` -> `resolveRefs` / `resolveExternalLink` /
//     `mergeRef` resolve the combined *content* as the schema root: each
//     `allOf` `$ref` node is replaced by the referenced branch content (root
//     `id`/`$id` dropped, sibling keys kept, branch root `$ref`s merged),
//     resolved with the branch handle as local context. A failed branch load
//     merges an empty `{}` `UnresolvedSchema` and records the wrapped
//     `Problems loading reference` error. `ref.split('#', 2)` means a branch id
//     with a `#fragment` references the fragment-less handle plus an anchor.
//   * Derived observables captured here:
//       - `validationCases`: `doValidation` diagnostics and the request URIs
//         made during validation (LIFO traversal order, external refs, branch
//         `$ref` replacement, duplicate allOf, nested refs, failed branches,
//         draft-07 branch under the default 2020-12 combined root, and the
//         mixed inline/remote branch interleaving cases: an inline branch's
//         traversal-queued continuation starts its nested refs before a later
//         remote branch's load continuation, so e.g. earlier inline `a` +
//         later remote `b` requests `[b, a-nested, b-nested]`, depth 2 gives
//         `[b, a1, b1, a2, b2]`, and duplicate nested targets load once);
//       - `resolutionCases`: `getMatchingSchemas(doc, jsonDoc)` (the same call
//         completion/hover make) with every match's schema content, so the
//         resolved combined root / merged branch nodes are pinned;
//       - `completionCases` / `hoverCases`: `doComplete` / `doHover` across
//         two fileMatch branches;
//       - `resetCases`: `resetSchema` (= `onResourceChange`) after a combined
//         resolution: branch -> external-ref dependencies clear the branch and
//         combined handle, fragment ids reset by exact normalized id, reset
//         booleans and re-validation request order for a mixed
//         inline/remote branch pair, etc.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_combined.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_combined.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Match schemas are recorded verbatim
// in traversal order; a `{allOf: [...]}` match at the root is the resolved
// combined schema. Completions are `{items, isIncomplete}` with the fields
// compared by the Dart reference test; hovers are `{contents, range}` like the
// other reference captures (1-based lines/columns).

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
  'upstream_json_schema_combined_reference.json',
);

const P = 'file:///work/project';
const itemUri = `${P}/item.json`;

// Mirrors `workspaceContext.resolveRelativePath` in
// extensions/json-language-features/server/src/jsonServer.ts.
const workspaceContext = {
  resolveRelativePath: (relativePath, resource) => {
    const base = resource.substring(0, resource.lastIndexOf('/') + 1);
    return Utils.resolvePath(URI.parse(base), relativePath).toString();
  },
};

function freshSchemas(schemas) {
  return JSON.parse(JSON.stringify(schemas ?? []));
}

function makeService(schemas, request = {}) {
  const calls = [];
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
    schemaRequestService: async (uri) => {
      calls.push(uri);
      if (Object.prototype.hasOwnProperty.call(request, uri)) {
        return request[uri];
      }
      // Missing entries fail like a host 404 (formatted upstream as
      // `Unable to load schema from '…': HTTP 404.`).
      throw new Error('HTTP 404');
    },
  });
  service.configure({
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(schemas),
  });
  return { service, calls };
}

async function validate(service, calls, text, uri) {
  calls.length = 0;
  const doc = TextDocument.create(uri, 'json', 1, text);
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, {});
  return {
    doc,
    jsonDoc,
    diagnostics: diagnostics.map((d) => d.message),
    requests: [...calls],
  };
}

// Mirrors the Dart port's `jsonNodePath` (key names for property values, item
// indexes for array values; property nodes have the path of their object).
function nodePath(node) {
  const out = [];
  let current = node;
  for (;;) {
    const parent = current.parent;
    if (!parent) break;
    if (parent.type === 'property' && parent.keyNode) {
      out.push(parent.keyNode.value);
    } else if (parent.type === 'array') {
      const index = parent.items.indexOf(current);
      if (index >= 0) out.push(index);
    }
    current = parent;
  }
  return out.reverse();
}

function matchToJson(match) {
  return {
    path: nodePath(match.node),
    type: match.node.type,
    inverted: !!match.inverted,
    schema: match.schema,
  };
}

// ---------------------------------------------------------------------------
// Schema sets.
// ---------------------------------------------------------------------------

// Two inline fileMatch branches: root id/$id (removed from the merged branch
// node), an anchor reference removed in the next section? no: local `$ref` to
// an anchor in `$defs`, an `allOf` sub-branch, required/properties.
const anchorBranch1 = {
  id: 'legacy-id-1',
  $id: '#anchor-1',
  type: 'object',
  required: ['a'],
  properties: {
    a: { type: 'string', description: 'A from s1' },
    c: { type: 'boolean' },
    d: { $ref: '#inner' },
  },
  allOf: [{ properties: { e: { type: 'integer' } } }],
  $defs: {
    inner: { $anchor: 'inner', type: 'string', description: 'inner s1' },
  },
};

const branch2 = {
  id: 'legacy-id-2',
  $id: 'http://example.com/s2',
  title: 'Second',
  type: 'object',
  required: ['b'],
  properties: {
    b: { type: 'number', description: 'B from s2' },
    shared: { type: 'string', description: 'shared s2' },
  },
};

const localRefBranch = {
  $ref: '#/$defs/Base',
  description: 'sibling-desc',
  required: ['c'],
  $defs: {
    Base: {
      type: 'object',
      properties: { a: { type: 'string' }, c: { type: 'number' } },
    },
  },
};
const plainBranch2 = {
  type: 'object',
  properties: { b: { type: 'number' } },
  required: ['b'],
};

const externalRefRoot = { $ref: './shared.json' };
const sharedValueSchema = {
  type: 'object',
  properties: { a: { type: 'string' } },
  required: ['a'],
  $defs: { z: { type: 'number' } },
};
const plainBranch3 = {
  type: 'object',
  properties: { b: { type: 'number' } },
  required: ['b'],
};

const duplicateAllOfBranch = {
  type: 'object',
  allOf: [
    { properties: { a: { type: 'string' } } },
    { properties: { a: { type: 'string', description: 'dup' } } },
  ],
};
const nestedRefsBranch = {
  type: 'object',
  properties: {
    a: { $ref: '#/$defs/A' },
    b: { $ref: '#/$defs/B' },
  },
  $defs: {
    A: { type: 'string' },
    B: { $ref: '#/$defs/A' },
  },
};

const inlineSingle = {
  type: 'object',
  properties: { a: { type: 'string' } },
};
const hostBranch2 = {
  type: 'object',
  properties: { b: { type: 'number' } },
};
const draft07Branch = {
  $schema: 'http://json-schema.org/draft-07/schema#',
  type: 'object',
  properties: {
    arr: {
      type: 'array',
      items: [{ type: 'string' }, { type: 'number' }],
    },
  },
};

const compBranch1 = {
  type: 'object',
  required: ['a'],
  properties: {
    a: { type: 'string', description: 'A from s1' },
    shared: { type: 'string', description: 'shared s1' },
    obj: {
      type: 'object',
      properties: { x: { type: 'string', description: 'x s1' } },
    },
  },
};
const compBranch2 = {
  type: 'object',
  required: ['b'],
  properties: {
    b: { type: 'number', description: 'B from s2' },
    shared: { type: 'number', description: 'shared s2' },
    obj: {
      type: 'object',
      properties: {
        y: { type: 'number', description: 'y s2' },
        x: { type: 'number', description: 'x s2' },
      },
    },
  },
};
const compAssociations = [
  { uri: `${P}/h1.json`, fileMatch: ['*.json'], schema: compBranch1 },
  { uri: `${P}/h2.json`, fileMatch: ['*.json'], schema: compBranch2 },
];

// ---------------------------------------------------------------------------
// 1. Validation cases: diagnostics + request order.
// ---------------------------------------------------------------------------
const validationCases = [
  {
    name: 'combined_two_inline_branches_validate_both',
    schemas: [
      { uri: `${P}/s1.json`, fileMatch: ['*.json'], schema: anchorBranch1 },
      { uri: `${P}/s2.json`, fileMatch: ['*.json'], schema: branch2 },
    ],
    request: {},
    text: '{"a":1,"d":2,"e":"x","b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_root_local_ref_siblings',
    schemas: [
      { uri: `${P}/b1.json`, fileMatch: ['*.json'], schema: localRefBranch },
      { uri: `${P}/b2.json`, fileMatch: ['*.json'], schema: plainBranch2 },
    ],
    request: {},
    text: '{"a":1,"c":"x","b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_root_external_relative_ref',
    schemas: [
      { uri: `${P}/c1.json`, fileMatch: ['*.json'], schema: externalRefRoot },
      { uri: `${P}/c2.json`, fileMatch: ['*.json'], schema: plainBranch3 },
      { uri: `${P}/shared.json`, fileMatch: [], schema: sharedValueSchema },
    ],
    request: {},
    text: '{"a":1,"b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_duplicate_allof_and_nested_refs',
    schemas: [
      { uri: `${P}/d1.json`, fileMatch: ['*.json'], schema: duplicateAllOfBranch },
      { uri: `${P}/d2.json`, fileMatch: ['*.json'], schema: nestedRefsBranch },
    ],
    request: {},
    text: '{"a":1,"b":2}',
    uri: itemUri,
  },
  {
    name: 'combined_missing_branch_keeps_empty_allof_entry',
    schemas: [
      { uri: `${P}/missing.json`, fileMatch: ['*.json'] },
      { uri: `${P}/e2.json`, fileMatch: ['*.json'], schema: inlineSingle },
    ],
    request: {},
    text: '{"a":1}',
    uri: itemUri,
  },
  {
    name: 'combined_draft07_branch_with_missing_branch_uses_default_draft',
    schemas: [
      { uri: `${P}/d7.json`, fileMatch: ['*.json'] },
      { uri: `${P}/missing-branch.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/d7.json`]: JSON.stringify(draft07Branch),
    },
    text: '{"arr":[2,"s"]}',
    uri: itemUri,
  },
  {
    name: 'combined_fragment_filematch_id_splits_ref',
    schemas: [
      {
        uri: `${P}/frag-assoc.json#frag`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { type: 'string' } },
        },
      },
      {
        uri: `${P}/normal.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
        },
      },
    ],
    request: {},
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_refs_another_branch_id',
    schemas: [
      { uri: `${P}/x1.json`, fileMatch: ['*.json'], schema: { $ref: `${P}/x2.json` } },
      {
        uri: `${P}/x2.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
          required: ['b'],
        },
      },
    ],
    request: {},
    text: '{"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_duplicate_association_id_last_registration_wins',
    schemas: [
      {
        uri: `${P}/dup.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'string' } } },
      },
      {
        uri: `${P}/other.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { b: { type: 'string' } } },
      },
      {
        uri: `${P}/dup.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'number' } } },
      },
    ],
    request: {},
    text: '{"a":"x","b":1}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_both_remote_with_nested_refs',
    schemas: [
      { uri: `${P}/r1.json`, fileMatch: ['*.json'] },
      { uri: `${P}/r2.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/r1.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: `${P}/r1-nested.json` } },
      }),
      [`${P}/r2.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/r2-nested.json` } },
      }),
      [`${P}/r1-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/r2-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_both_inline_with_nested_refs',
    schemas: [
      {
        uri: `${P}/i1.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/i1-nested.json` } },
        },
      },
      {
        uri: `${P}/i2.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { $ref: `${P}/i2-nested.json` } },
        },
      },
    ],
    request: {
      [`${P}/i1-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/i2-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  // Mixed inline/remote branch scheduling. Upstream `resolveExternalLink`
  // attaches its `.then` to the referenced handle's `unresolvedSchema`
  // promise: an inline branch's handle promise is already resolved, so its
  // continuation is queued during `resolveRefs` traversal, while a loading
  // remote branch's continuation is queued only after `loadSchema`'s
  // `requestService(url).then(...)` settles. The request order therefore
  // interleaves traversal order (LIFO over `allOf`) with load completion
  // order: an earlier inline branch's nested refs start before a later
  // remote branch's nested refs. `inline_then_remote` is the residual fixed
  // in wave137; `remote_then_inline` is the symmetric case; the depth-2,
  // duplicate/same-target, multi-nested, single-fileMatch and missing-branch
  // cases pin the same scheduling rule around it.
  {
    name: 'combined_request_order_inline_then_remote_with_nested_refs',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a-nested.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b-nested.json` } },
      }),
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_remote_then_inline_with_nested_refs',
    schemas: [
      { uri: `${P}/a.json`, fileMatch: ['*.json'] },
      {
        uri: `${P}/b.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { $ref: `${P}/b-nested.json` } },
        },
      },
    ],
    request: {
      [`${P}/a.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: `${P}/a-nested.json` } },
      }),
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_then_remote_nested_depth2',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a1.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a1.json`]: JSON.stringify({
        type: 'object',
        properties: { a2: { $ref: `${P}/a2.json` } },
      }),
      [`${P}/a2.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b1.json` } },
      }),
      [`${P}/b1.json`]: JSON.stringify({
        type: 'object',
        properties: { b2: { $ref: `${P}/b2.json` } },
      }),
      [`${P}/b2.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":{"a2":1},"b":{"b2":"x"}}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_remote_then_inline_nested_depth2',
    schemas: [
      { uri: `${P}/a.json`, fileMatch: ['*.json'] },
      {
        uri: `${P}/b.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { $ref: `${P}/b1.json` } },
        },
      },
    ],
    request: {
      [`${P}/a.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: `${P}/a1.json` } },
      }),
      [`${P}/a1.json`]: JSON.stringify({
        type: 'object',
        properties: { a2: { $ref: `${P}/a2.json` } },
      }),
      [`${P}/a2.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b1.json`]: JSON.stringify({
        type: 'object',
        properties: { b2: { $ref: `${P}/b2.json` } },
      }),
      [`${P}/b2.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":{"a2":1},"b":{"b2":"x"}}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_both_remote_nested_depth2',
    schemas: [
      { uri: `${P}/a.json`, fileMatch: ['*.json'] },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: `${P}/a1.json` } },
      }),
      [`${P}/a1.json`]: JSON.stringify({
        type: 'object',
        properties: { a2: { $ref: `${P}/a2.json` } },
      }),
      [`${P}/a2.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b1.json` } },
      }),
      [`${P}/b1.json`]: JSON.stringify({
        type: 'object',
        properties: { b2: { $ref: `${P}/b2.json` } },
      }),
      [`${P}/b2.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":{"a2":1},"b":{"b2":"x"}}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_duplicate_nested_remote_refs',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/shared-nested.json` } },
        },
      },
      {
        uri: `${P}/b.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { $ref: `${P}/shared-nested.json` } },
        },
      },
    ],
    request: {
      [`${P}/shared-nested.json`]: JSON.stringify({ type: 'string' }),
    },
    text: '{"a":1,"b":2}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_then_remote_same_nested_ref',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/shared-nested.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/shared-nested.json` } },
      }),
      [`${P}/shared-nested.json`]: JSON.stringify({ type: 'string' }),
    },
    text: '{"a":1,"b":2}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_two_nested_then_remote',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: {
            a: { $ref: `${P}/a1.json` },
            c: { $ref: `${P}/a2.json` },
          },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a1.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/a2.json`]: JSON.stringify({ type: 'number' }),
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b1.json` } },
      }),
      [`${P}/b1.json`]: JSON.stringify({ type: 'boolean' }),
    },
    text: '{"a":1,"c":"x","b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_single_inline_with_nested_remote',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a-nested.json` } },
        },
      },
    ],
    request: {
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
    },
    text: '{"a":1}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_single_remote_with_nested_remote',
    schemas: [{ uri: `${P}/b.json`, fileMatch: ['*.json'] }],
    request: {
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b-nested.json` } },
      }),
      [`${P}/b-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_then_missing_remote',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a-nested.json` } },
        },
      },
      { uri: `${P}/missing.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
    },
    text: '{"a":1}',
    uri: itemUri,
  },
];

// ---------------------------------------------------------------------------
// 2. Resolution cases: `getMatchingSchemas` (resolved roots / merged branches).
// ---------------------------------------------------------------------------
const resolutionCases = [
  {
    name: 'combined_two_inline_branches_resolved_root',
    schemas: [
      { uri: `${P}/s1.json`, fileMatch: ['*.json'], schema: anchorBranch1 },
      { uri: `${P}/s2.json`, fileMatch: ['*.json'], schema: branch2 },
    ],
    request: {},
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_root_local_ref_merge',
    schemas: [
      { uri: `${P}/b1.json`, fileMatch: ['*.json'], schema: localRefBranch },
      { uri: `${P}/b2.json`, fileMatch: ['*.json'], schema: plainBranch2 },
    ],
    request: {},
    text: '{"a":1,"c":"x","b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_root_external_ref_merge',
    schemas: [
      { uri: `${P}/c1.json`, fileMatch: ['*.json'], schema: externalRefRoot },
      { uri: `${P}/c2.json`, fileMatch: ['*.json'], schema: plainBranch3 },
      { uri: `${P}/shared.json`, fileMatch: [], schema: sharedValueSchema },
    ],
    request: {},
    text: '{"a":1,"b":"y"}',
    uri: itemUri,
  },
  {
    name: 'combined_duplicate_allof_and_nested_refs_resolved',
    schemas: [
      { uri: `${P}/d1.json`, fileMatch: ['*.json'], schema: duplicateAllOfBranch },
      { uri: `${P}/d2.json`, fileMatch: ['*.json'], schema: nestedRefsBranch },
    ],
    request: {},
    text: '{"a":1,"b":2}',
    uri: itemUri,
  },
  {
    name: 'combined_missing_branch_empty_entry_resolved',
    schemas: [
      { uri: `${P}/missing.json`, fileMatch: ['*.json'] },
      { uri: `${P}/e2.json`, fileMatch: ['*.json'], schema: inlineSingle },
    ],
    request: {},
    text: '{"a":1}',
    uri: itemUri,
  },
  {
    name: 'combined_fragment_filematch_id_resolved',
    schemas: [
      {
        uri: `${P}/frag-assoc.json#frag`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { type: 'string' } },
        },
      },
      {
        uri: `${P}/normal.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
        },
      },
    ],
    request: {},
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_draft07_branch_missing_branch_resolved',
    schemas: [
      { uri: `${P}/d7.json`, fileMatch: ['*.json'] },
      { uri: `${P}/missing-branch.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/d7.json`]: JSON.stringify(draft07Branch),
    },
    text: '{"arr":[2,"s"]}',
    uri: itemUri,
  },
  {
    name: 'combined_duplicate_association_id_resolved',
    schemas: [
      {
        uri: `${P}/dup.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'string' } } },
      },
      {
        uri: `${P}/other.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { b: { type: 'string' } } },
      },
      {
        uri: `${P}/dup.json`,
        fileMatch: ['*.json'],
        schema: { type: 'object', properties: { a: { type: 'number' } } },
      },
    ],
    request: {},
    text: '{"a":"x","b":1}',
    uri: itemUri,
  },
  {
    name: 'combined_branch_refs_another_branch_resolved',
    schemas: [
      { uri: `${P}/x1.json`, fileMatch: ['*.json'], schema: { $ref: `${P}/x2.json` } },
      {
        uri: `${P}/x2.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
          required: ['b'],
        },
      },
    ],
    request: {},
    text: '{"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_then_remote_resolved',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a-nested.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b-nested.json` } },
      }),
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":1,"b":"x"}',
    uri: itemUri,
  },
  {
    name: 'combined_request_order_inline_then_remote_nested_depth2_resolved',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a1.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a1.json`]: JSON.stringify({
        type: 'object',
        properties: { a2: { $ref: `${P}/a2.json` } },
      }),
      [`${P}/a2.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b1.json` } },
      }),
      [`${P}/b1.json`]: JSON.stringify({
        type: 'object',
        properties: { b2: { $ref: `${P}/b2.json` } },
      }),
      [`${P}/b2.json`]: JSON.stringify({ type: 'number' }),
    },
    text: '{"a":{"a2":1},"b":{"b2":"x"}}',
    uri: itemUri,
  },
];

// ---------------------------------------------------------------------------
// 3. Completion / hover cases across two fileMatch branches.
// ---------------------------------------------------------------------------
const completionCases = [
  {
    name: 'combined_root_properties',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "|"\n}',
  },
  {
    name: 'combined_nested_object_properties',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "obj": {\n    "|"\n  }\n}',
  },
  {
    name: 'combined_root_properties_with_missing_branch',
    schemas: [
      { uri: `${P}/h1.json`, fileMatch: ['*.json'], schema: compBranch1 },
      { uri: `${P}/missing.json`, fileMatch: ['*.json'] },
    ],
    request: {},
    raw: '{\n  "|"\n}',
  },
];

const hoverCases = [
  {
    name: 'combined_hover_shared_property_value_first_branch_wins',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "shared": "s|",\n  "b": "x"\n}',
  },
  {
    name: 'combined_hover_shared_property_key_first_branch_wins',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "sha|red": "s",\n  "b": "x"\n}',
  },
  {
    name: 'combined_hover_second_branch_property_value',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "shared": "s",\n  "b": "x|"\n}',
  },
  {
    name: 'combined_hover_second_branch_property_key',
    schemas: compAssociations,
    request: {},
    raw: '{\n  "shared": "s",\n  "b|": "x"\n}',
  },
  {
    name: 'combined_hover_inline_branch_with_missing_branch',
    schemas: [
      { uri: `${P}/h1.json`, fileMatch: ['*.json'], schema: compBranch1 },
      { uri: `${P}/missing.json`, fileMatch: ['*.json'] },
    ],
    request: {},
    raw: '{\n  "a|": "x"\n}',
  },
];

// ---------------------------------------------------------------------------
// 4. Reset cases after a combined resolution.
// ---------------------------------------------------------------------------
const resetCases = [
  {
    name: 'combined_reset_external_ref_clears_branch_and_combined',
    schemas: [
      {
        uri: `${P}/fm-ref-branch.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: './leaf.json' } },
        },
      },
      {
        uri: `${P}/fm-plain-branch.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
        },
      },
      {
        uri: `${P}/leaf.json`,
        fileMatch: [],
        schema: { type: 'string' },
      },
    ],
    request: {
      [`${P}/fm-ref-branch.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { type: 'number' } },
      }),
      [`${P}/leaf.json`]: JSON.stringify({ type: 'boolean' }),
    },
    steps: [
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/leaf.json` },
      { op: 'resetSchema', uri: `${P}/leaf.json` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/fm-ref-branch.json` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/fm-plain-branch.json` },
      { op: 'resetSchema', uri: `${P}/fm-plain-branch.json` },
    ],
  },
  {
    name: 'combined_reset_fragment_filematch_ids',
    schemas: [
      {
        uri: `${P}/frag-assoc.json#frag`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { type: 'string' } },
        },
      },
      {
        uri: `${P}/normal.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'number' } },
        },
      },
    ],
    request: {},
    steps: [
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/frag-assoc.json#frag` },
      { op: 'resetSchema', uri: `${P}/frag-assoc.json#frag` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/frag-assoc.json` },
      { op: 'resetSchema', uri: `${P}/frag-assoc.json` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
    ],
  },
  {
    // Mixed inline (earlier) + remote (later) branch reset counts: after the
    // first resolution resetting both nested targets clears the inline branch
    // and the host branch (plus the combined handle), so the next validation
    // re-requests both branch roots (`b`, `a`) and then their nested targets
    // (`b-nested`, `a-nested`, in load-completion order); resetting the
    // remote branch's nested target clears that branch again while the cached
    // inline branch is left alone.
    name: 'combined_reset_mixed_inline_remote_branch_sequence',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { a: { $ref: `${P}/a-nested.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    request: {
      [`${P}/a.json`]: JSON.stringify({
        type: 'object',
        properties: { a: { $ref: `${P}/a-nested.json` } },
      }),
      [`${P}/b.json`]: JSON.stringify({
        type: 'object',
        properties: { b: { $ref: `${P}/b-nested.json` } },
      }),
      [`${P}/a-nested.json`]: JSON.stringify({ type: 'string' }),
      [`${P}/b-nested.json`]: JSON.stringify({ type: 'number' }),
    },
    steps: [
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/a-nested.json` },
      { op: 'resetSchema', uri: `${P}/b-nested.json` },
      { op: 'resetSchema', uri: `${P}/a.json` },
      { op: 'resetSchema', uri: `${P}/b.json` },
      { op: 'resetSchema', uri: `${P}/a-nested.json` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/b-nested.json` },
      { op: 'validate', text: '{"a":1,"b":"x"}', uri: itemUri },
    ],
  },
];

// ---------------------------------------------------------------------------
// Capture helpers (completion/hover normalization mirrors the other scripts).
// ---------------------------------------------------------------------------
function rangeFromLsp(r) {
  return [r.start.line + 1, r.start.character + 1, r.end.line + 1, r.end.character + 1];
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

async function main() {
  const validation = [];
  for (const fixture of validationCases) {
    const { service, calls } = makeService(fixture.schemas, fixture.request);
    const result = await validate(
      service,
      calls,
      fixture.text,
      fixture.uri ?? itemUri,
    );
    validation.push({
      name: fixture.name,
      schemas: fixture.schemas,
      request: fixture.request,
      text: fixture.text,
      uri: fixture.uri ?? itemUri,
      diagnostics: result.diagnostics,
      requests: result.requests,
    });
  }

  const resolution = [];
  for (const fixture of resolutionCases) {
    const { service, calls } = makeService(fixture.schemas, fixture.request);
    const result = await validate(
      service,
      calls,
      fixture.text,
      fixture.uri ?? itemUri,
    );
    const matches = await service.getMatchingSchemas(result.doc, result.jsonDoc);
    resolution.push({
      name: fixture.name,
      schemas: fixture.schemas,
      request: fixture.request,
      text: fixture.text,
      uri: fixture.uri ?? itemUri,
      diagnostics: result.diagnostics,
      requests: result.requests,
      matches: matches.map(matchToJson),
    });
  }

  const completion = [];
  for (const fixture of completionCases) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = itemUri;
    const { service } = makeService(fixture.schemas, fixture.request);
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc, {});
    completion.push({
      name: fixture.name,
      schemas: fixture.schemas,
      request: fixture.request,
      text,
      position,
      uri,
      languageId: 'json',
      result: {
        isIncomplete: result.isIncomplete,
        items: result.items.map(completionItemToJson),
      },
    });
  }

  const hover = [];
  for (const fixture of hoverCases) {
    const { text, position } = cursorFixture(fixture.raw);
    const uri = itemUri;
    const { service } = makeService(fixture.schemas, fixture.request);
    const doc = TextDocument.create(uri, 'json', 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doHover(doc, lspPosition(position), jsonDoc);
    hover.push({
      name: fixture.name,
      schemas: fixture.schemas,
      request: fixture.request,
      text,
      position,
      uri,
      languageId: 'json',
      hover: result
        ? {
            contents: result.contents.map(normalizeMarkup),
            range: rangeFromLsp(result.range),
          }
        : null,
    });
  }

  const reset = [];
  for (const fixture of resetCases) {
    const { service, calls } = makeService(fixture.schemas, fixture.request);
    const steps = [];
    for (const step of fixture.steps) {
      calls.length = 0;
      if (step.op === 'validate') {
        const result = await validate(service, calls, step.text, step.uri);
        steps.push({
          ...step,
          requests: result.requests,
          diagnostics: result.diagnostics,
        });
      } else if (step.op === 'resetSchema') {
        const result = service.resetSchema(step.uri);
        steps.push({ ...step, requests: [...calls], result });
      } else {
        throw new Error(`unknown sequence step: ${step.op}`);
      }
    }
    reset.push({
      name: fixture.name,
      schemas: fixture.schemas,
      request: fixture.request,
      steps,
    });
  }

  const reference = {
    meta: {
      schema: 'monaco-json-schema-combined-reference/v1',
      capturedWith:
        'vscode-json-languageservice@5.3.11 + vscode-uri@3.0.8 (from monaco-editor node_modules)',
      monacoCheckout:
        'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
      monacoCommit: '85549d05',
      jsonLanguageServiceVersion: require('vscode-json-languageservice/package.json').version,
      captureScript:
        'test/monaco/languages/json/tools/capture_schema_combined.mjs',
      coordinates:
        '1-based lines and columns; positions are [line, column]; ranges are [startLine, startColumn, endLine, endColumn]',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST and the JSON server workspaceContext.resolveRelativePath implementation from extensions/json-language-features/server/src/jsonServer.ts; missing host responses fail as HTTP 404.',
        'A multi-fileMatch document resolves JSONSchemaService.createCombinedSchema content {allOf: [{$ref: id}, ...]} as the schema root (getSchemaForResource returns that handle\'s getResolvedSchema()). resolveRefs walks allOf last-first; resolveExternalLink deletes $ref, merges the branch content (root id/$id dropped), then resolves the merged subtree with the branch handle as context. The resolved allOf entries are the branch nodes; a failed load leaves {}.',
        'Request interleaving for mixed inline/remote branches: resolveExternalLink attaches its .then to the referenced handle\'s unresolvedSchema promise. An inline handle\'s promise is already resolved, so its continuation (and the nested loads it starts) is queued during traversal, while a host branch\'s handle is loadSchema(uri) = requestService(url).then(...), so its continuation is queued after that load settles. Hence an earlier inline branch\'s nested refs start before a later remote branch\'s nested refs (combined_request_order_inline_then_remote_with_nested_refs: [b root, a-nested, b-nested]); depth 2 gives [b, a1, b1, a2, b2]; both-remote/both-inline follow load-completion/traversal order; duplicate refs to one target share one load. This is the upstream oracle for the Dart microtask scheduling in json_schema_refs.dart.',
        'getMatchingSchemas(doc, jsonDoc) is the exact call completion/hover make; every match schema is recorded verbatim, path = jsonNodePath (property keys / array indexes), type = JSONNode type, inverted = the SchemaMatch inverted flag. The last root match is the combined {allOf: [...]} schema.',
        'A fileMatch schema id containing #fragment is split by ref.split("#", 2) in the combined $ref, so it references the fragment-less handle plus an anchor: upstream loads the fragment-less URI from the host (404 here) and records the anchor error; it does not use the inline fragment-handle content.',
        'Duplicate configured association ids: upstream registerExternalSchema replaces the schemasById handle, so the last registration is what resolveExternalLink gets for the combined branch id and for any $ref to that id (the combined resolution uses the last schema, while getAssociatedSchemas still yields the id once).',
        'resetSchema = JSONSchemaService.onResourceChange(uri): it clears handles whose normalized uri equals the argument and handles whose dependencies transitively include it. The combined handle is a dependent of each branch target recorded while resolving the combined root (branch target = normalized $ref URI part), so resetting a leaf ref target clears the inline branch that referenced it and the combined handle; resetting a branch clears the combined handle.',
      ],
    },
    validationCases: validation,
    resolutionCases: resolution,
    completionCases: completion,
    hoverCases: hover,
    resetCases: reset,
  };

  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  console.log(`wrote ${path.relative(process.cwd(), outFile)}`);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
