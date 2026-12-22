#!/usr/bin/env node
// Captures canonical upstream JSON Schema *handle concurrency* behavior for
// the Dart JSON language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11` from the Monaco checkout's
// `node_modules` (the package behind Monaco's JSON worker).
//   * `JSONSchemaService.schemasById` keeps one `SchemaHandle` per normalized
//     id; `SchemaHandle.getUnresolvedSchema()` memoizes `loadSchema(uri)` in
//     the handle's `unresolvedSchema` promise (`jsonSchemaService.js:75-79`),
//     and `getResolvedSchema()` memoizes `resolvedSchema`
//     (`jsonSchemaService.js:81-88`). Two concurrent validations / completions
//     / hovers that select the same remote URI therefore await the same
//     promise and the host `requestService` is called once.
//   * `JSONSchemaService.onResourceChange(uri)` (`resetSchema`) walks handles
//     whose normalized `uri` equals the argument or whose `dependencies`
//     transitively contain it and calls `clearSchema()`
//     (`jsonSchemaService.js:89-96,177-200`): `hasChanges = !!this.unresolvedSchema`
//     (true while a host load is pending, false once cleared/never loaded),
//     then sets `resolvedSchema`/`unresolvedSchema`/`dependencies`/`anchors`
//     to undefined/empty. The handle stays in `schemasById`; a later
//     `getUnresolvedSchema()` starts a fresh `loadSchema` request. The old
//     in-flight promise is not stored back into the cleared handle, so its
//     late completion does not repopulate the handle, while callers already
//     awaiting it still receive the old result. `configure()` re-runs
//     `clearExternalSchemas()` (`jsonSchemaService.js:241-250`), replacing the
//     map with fresh handles; an in-flight load on a replaced handle likewise
//     does not resurface and the next validation reloads.
//   * Loads are not serialized: the first validation starts its request
//     synchronously (before any await), the second concurrent request starts
//     while the first is still pending, and same-target callers share it.
//     Combined `fileMatch` branch order stays the upstream LIFO promise order
//     captured in `upstream_json_schema_combined_reference.json`.
//   * `getResolvedSchema()` memoizes the resolved-schema promise per handle and
//     `getSchemaForResource` caches the last non-`$schema` resolved promise in
//     `cachedSchemaForResource` (cleared by every `onResourceChange`, by
//     `registerExternalSchema` and by `clearExternalSchemas`). A completed
//     handle therefore reuses its fully `$ref`-resolved schema (no target
//     re-request) until the handle or a dependency is reset. Because
//     `resolveExternalLink` adds `parentHandle.dependencies.add(target)` only
//     when the target's `unresolvedSchema` promise resolves, resetting an
//     in-flight nested target does not clear a pending parent; the old target
//     completion caches the parent's old resolved schema and the retry reuses
//     it without reloading the target (captured for an inline `fileMatch`
//     parent and a host-loaded `$schema` parent). Once the parent settled, the
//     late dependency edge lets a later target reset clear the parent as well.
//
// This script drives the language service with a *deferred* request service:
// `completeRequest`/`failRequest` steps settle one pending host promise, and
// `resetSchema`/`clearSchemas` steps run while a load is pending. Every step
// records the requests started since the previous step, so the reference pins
// exact request counts/order, reset booleans and diagnostics for:
//   * two concurrent validations of one remote schema on one service (same
//     resource, same `$schema` on different resources, mixed inline/remote
//     combined branches, two different root schemas sharing one nested target);
//   * reset while pending: old caller keeps the old result, stale completion
//     does not repopulate the cache (retry issues a fresh request and uses the
//     new content), retry started before the old completion, reset of one
//     pending branch leaving the other branch's handle cached, in-flight error,
//     and `configure()`/clearExternalSchemas during a pending load;
//   * independent services have independent caches (each loads once, a reset
//     in one does not invalidate the other);
//   * nested in-flight target reset: an inline `fileMatch` parent and a
//     host-loaded `$schema` parent reuse their old resolved schema on the retry
//     with no target request, then a post-settle target reset clears the parent
//     and the next resolution reloads both with the new target content;
//   * (wave140) combined nested in-flight reset: a recreated multi-`fileMatch`
//     combined handle re-resolves the inline branch whose nested `$ref` was
//     already replaced by upstream's in-place `resolveSchemaContent` mutation,
//     so the invalidated target is not reloaded and the old content persists;
//     a later target reset clears the branch+combined handle and reloads both
//     (the remote branch handle stays cached);
//   * (wave141) `configure(settings)` always runs `clearExternalSchemas()`
//     (`jsonSchemaService.js` 240-250) before `registerExternalSchema`
//     (`228-237`): every external handle — cached and pending loads, resolved
//     memos, combined handles, dependencies and inline registrations — is
//     replaced and the new settings' inline bodies are registered as fresh
//     handles. A `configure` op supplies a new settings `schemas` list
//     (unlike `clearSchemas`, which reconfigures with the same settings).
//     Captured: a changed inline body whose remote `$schema` `$ref` dependent
//     reloads and resolves against the new content; an unrelated external
//     `fileMatch` handle is cleared by configure (a later validation requests
//     it again and uses the new host content); a multi-`fileMatch` combined
//     handle plus its remote branch and resolved memo are cleared by configure
//     even when the inline body is unchanged.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_concurrency.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_concurrency.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Dart replays each scenario's steps
// against `JsonLanguageService` (`json_schema_concurrency_test.dart`).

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
  'upstream_json_schema_concurrency_reference.json',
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

function settingsFor(schemas) {
  return {
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas: freshSchemas(schemas),
  };
}

// One language service with a controllable host callback: every request is
// recorded synchronously and left pending until a completeRequest/failRequest
// step settles the first matching pending promise.
function makeDeferredService(schemas) {
  const calls = [];
  const pending = [];
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
    workspaceContext,
    schemaRequestService: (uri) => {
      calls.push(uri);
      return new Promise((resolve, reject) => {
        pending.push({ uri, resolve, reject, settled: false });
      });
    },
  });
  const settings = settingsFor(schemas);
  service.configure(settings);
  return { service, calls, pending, settings };
}

// Lets every queued promise reaction and nested load of the current step run
// before the next step records requests/calls.
async function flush() {
  await new Promise((resolve) => setImmediate(resolve));
  await new Promise((resolve) => setImmediate(resolve));
}

async function runScenario(fixture) {
  const services = fixture.services ?? [fixture.schemas ?? []];
  const built = services.map((schemas) => makeDeferredService(schemas));
  const lastCalls = built.map(() => 0);
  const handles = new Map();
  const steps = [];

  function takeRequests() {
    const out = [];
    for (let i = 0; i < built.length; i++) {
      const fresh = built[i].calls.slice(lastCalls[i]);
      lastCalls[i] = built[i].calls.length;
      for (const uri of fresh) out.push({ service: i, uri });
    }
    return out;
  }

  for (const step of fixture.steps) {
    const serviceIndex = step.service ?? 0;
    const target = built[serviceIndex];
    if (!target) throw new Error(`unknown service ${serviceIndex}`);
    if (step.op === 'startValidate') {
      const id = step.id;
      if (handles.has(id)) throw new Error(`duplicate validation id ${id}`);
      const doc = TextDocument.create(step.uri, 'json', 1, step.text);
      const jsonDoc = target.service.parseJSONDocument(doc);
      const promise = target.service
        .doValidation(doc, jsonDoc, {})
        .then((diagnostics) => ({
          diagnostics: diagnostics.map((d) => d.message),
        }));
      handles.set(id, promise);
      await flush();
      steps.push({ ...step, requests: takeRequests() });
    } else if (step.op === 'awaitValidate') {
      const promise = handles.get(step.id);
      if (!promise) throw new Error(`unknown validation id ${step.id}`);
      const result = await promise;
      await flush();
      steps.push({
        ...step,
        diagnostics: result.diagnostics,
        requests: takeRequests(),
      });
      handles.delete(step.id);
    } else if (step.op === 'resetSchema') {
      const result = target.service.resetSchema(step.uri);
      await flush();
      steps.push({ ...step, result, requests: takeRequests() });
    } else if (step.op === 'clearSchemas') {
      target.service.configure(target.settings);
      await flush();
      steps.push({ ...step, requests: takeRequests() });
    } else if (step.op === 'configure') {
      target.settings = settingsFor(step.schemas ?? []);
      target.service.configure(target.settings);
      await flush();
      steps.push({ ...step, requests: takeRequests() });
    } else if (step.op === 'completeRequest' || step.op === 'failRequest') {
      const entry = target.pending.find(
        (p) => !p.settled && p.uri === step.uri,
      );
      if (!entry) throw new Error(`no pending request for ${step.uri}`);
      entry.settled = true;
      if (step.op === 'completeRequest') {
        entry.resolve(step.content);
      } else {
        entry.reject(new Error(step.error ?? 'HTTP 500'));
      }
      await flush();
      steps.push({ ...step, requests: takeRequests() });
    } else {
      throw new Error(`unknown sequence step: ${step.op}`);
    }
  }

  for (const id of handles.keys()) {
    throw new Error(`validation ${id} was never awaited`);
  }
  for (let i = 0; i < built.length; i++) {
    const lingering = built[i].pending.filter((p) => !p.settled);
    if (lingering.length > 0) {
      throw new Error(
        `unsettled host request(s) in ${fixture.name}: ${lingering
          .map((p) => p.uri)
          .join(', ')}`,
      );
    }
  }

  return {
    name: fixture.name,
    services,
    steps,
  };
}

// ---------------------------------------------------------------------------
// Fixtures.
// ---------------------------------------------------------------------------

const stringA = JSON.stringify({
  type: 'object',
  properties: { a: { type: 'string' } },
});
const numberA = JSON.stringify({
  type: 'object',
  properties: { a: { type: 'number' } },
});
const stringAObject = stringA;
const numberAObject = numberA;
const stringBObject = JSON.stringify({
  type: 'object',
  properties: { b: { type: 'string' } },
});
const nestedBContent = JSON.stringify({
  type: 'object',
  properties: { b: { $ref: `${P}/b-nested.json` } },
});
const rootNestedContent = JSON.stringify({
  type: 'object',
  properties: { x: { $ref: `${P}/shared.json` } },
});
const booleanSchema = JSON.stringify({ type: 'boolean' });
// An inline parent schema whose property `x` references the remote target
// `target.json`; used by the nested in-flight reset scenarios below.
const inlineParentContent = JSON.stringify({
  type: 'object',
  properties: { x: { $ref: `${P}/target.json` } },
});
const stringTargetContent = JSON.stringify({ type: 'string' });
const numberTargetContent = JSON.stringify({ type: 'number' });

const fixtures = [
  {
    name: 'concurrent_same_service_same_filematch_remote_one_request',
    schemas: [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    name: 'concurrent_same_service_dollar_schema_different_resources_one_request',
    schemas: [],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: `{"$schema":"${P}/remote.json","a":1}`,
        uri: `${P}/doc1.json`,
      },
      {
        op: 'startValidate',
        id: 'v2',
        text: `{"$schema":"${P}/remote.json","a":1}`,
        uri: `${P}/doc2.json`,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: `{"$schema":"${P}/remote.json","a":1}`,
        uri: `${P}/doc3.json`,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // Two concurrent validations of a mixed inline/remote combined doc: the
    // shared handles keep the wave137 request order [b root, a-nested,
    // b-nested] and the second call adds no request of its own.
    name: 'concurrent_mixed_inline_remote_interleaving_preserved',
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
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1,"b":"x"}',
        uri: itemUri,
      },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1,"b":"x"}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/b.json`,
        content: nestedBContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/a-nested.json`,
        content: JSON.stringify({ type: 'string' }),
      },
      {
        op: 'completeRequest',
        uri: `${P}/b-nested.json`,
        content: JSON.stringify({ type: 'number' }),
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'awaitValidate', id: 'v2' },
    ],
  },
  {
    // Two concurrent `$schema` roots for different documents; both reference
    // the same nested remote target, which is requested once when the first
    // root settles and shared by the second root's resolution.
    name: 'concurrent_two_root_schemas_shared_nested_target_one_load',
    schemas: [],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: `{"$schema":"${P}/r1.json","x":1}`,
        uri: `${P}/doc1.json`,
      },
      {
        op: 'startValidate',
        id: 'v2',
        text: `{"$schema":"${P}/r2.json","x":"y"}`,
        uri: `${P}/doc2.json`,
      },
      {
        op: 'completeRequest',
        uri: `${P}/r1.json`,
        content: rootNestedContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/r2.json`,
        content: rootNestedContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/shared.json`,
        content: booleanSchema,
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'awaitValidate', id: 'v2' },
    ],
  },
  {
    // Reset while the only root load is pending: `resetSchema` reports true
    // once (the handle has a pending unresolvedSchema promise), the late old
    // completion still resolves the old caller but does not repopulate the
    // handle (upstream clearSchema drops the promise), so the retry issues a
    // fresh request and uses the new content; the third call reuses it.
    name: 'reset_during_pending_old_completion_ignored_then_retry_reloads',
    schemas: [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'resetSchema', uri: `${P}/remote.json` },
      { op: 'resetSchema', uri: `${P}/remote.json` },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: numberA,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":"x"}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // Retry started while the reset old request is still pending: upstream
    // creates a new unresolvedSchema promise, so a second host request starts
    // immediately; old and new results reach their own callers independently.
    name: 'reset_during_pending_retry_started_before_old_completion',
    schemas: [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'resetSchema', uri: `${P}/remote.json` },
      { op: 'resetSchema', uri: `${P}/remote.json` },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":"x"}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringAObject,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: numberAObject,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // Combined two remote branches (requests start LIFO [b, a]); only `a` is
    // reset while both are pending, so its old completion is ignored and the
    // retry reloads only `a`, while `b`'s handle stays cached and is reused.
    name: 'reset_pending_branch_keeps_other_branch_and_retry_reloads_only_it',
    schemas: [
      { uri: `${P}/a.json`, fileMatch: ['*.json'] },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1,"b":2}',
        uri: itemUri,
      },
      { op: 'resetSchema', uri: `${P}/a.json` },
      { op: 'resetSchema', uri: `${P}/a.json` },
      {
        op: 'completeRequest',
        uri: `${P}/b.json`,
        content: stringBObject,
      },
      {
        op: 'completeRequest',
        uri: `${P}/a.json`,
        content: stringAObject,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1,"b":2}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/a.json`,
        content: numberAObject,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":1,"b":2}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // In-flight host error after a reset: the old caller sees the wrapped load
    // error, the failed result is not cached, and the retry loads fresh.
    name: 'error_in_flight_reset_then_retry_succeeds',
    schemas: [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'resetSchema', uri: `${P}/remote.json` },
      { op: 'failRequest', uri: `${P}/remote.json`, error: 'HTTP 500' },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // `configure()` calls `clearExternalSchemas`, replacing every handle with
    // a fresh one: a load still pending on a replaced handle resolves its old
    // caller but does not repopulate the new handle, so the retry reloads.
    name: 'clear_schemas_during_pending_old_completion_ignored_then_retry_reloads',
    schemas: [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1}',
        uri: itemUri,
      },
      { op: 'clearSchemas' },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: stringAObject,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote.json`,
        content: numberAObject,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":"x"}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    // Independent language services have independent `schemasById` maps /
    // caches: each asks the host once for its own remote schema; resetting one
    // service's handle reloads only there and leaves the other service cached.
    name: 'independent_services_have_independent_caches',
    services: [
      [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
      [{ uri: `${P}/remote.json`, fileMatch: ['*.json'] }],
    ],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        service: 0,
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'startValidate',
        id: 'v2',
        service: 1,
        text: '{"a":1}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        service: 0,
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'completeRequest',
        service: 1,
        uri: `${P}/remote.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'resetSchema',
        service: 0,
        uri: `${P}/remote.json`,
      },
      {
        op: 'startValidate',
        id: 'v3',
        service: 0,
        text: '{"a":"x"}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        service: 0,
        uri: `${P}/remote.json`,
        content: numberA,
      },
      { op: 'awaitValidate', id: 'v3' },
      {
        op: 'startValidate',
        id: 'v4',
        service: 1,
        text: '{"a":"x"}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v4' },
    ],
  },
  {
    // Wave139: upstream `SchemaHandle.getResolvedSchema()` memoizes the
    // resolved-schema promise per handle; an inline handle's
    // `parentHandle.dependencies.add(target)` runs only after the target's
    // `unresolvedSchema` promise resolves. Resetting the in-flight nested
    // `$ref` target therefore clears only the target handle (its pending
    // `unresolvedSchema` is content for `clearSchema()`), NOT the pending
    // parent while its own resolution is still waiting on the old target
    // promise. The old target completion resolves the parent with the old
    // content; the parent's `resolvedSchema` stays cached, so the retry (after
    // `onResourceChange` cleared `cachedSchemaForResource`) reuses the old
    // resolved parent WITHOUT requesting the invalidated target again.
    // Once the parent has settled, its dependency edge exists: resetting the
    // target now clears the parent (and drops its inline `unresolvedSchema`),
    // so the next resolution loads the parent from the host and reloads the
    // target: the new content is observed and cached.
    name: 'nested_inflight_target_reset_inline_parent_reuses_old_resolved',
    schemas: [
      {
        uri: `${P}/parent.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { x: { $ref: `${P}/target.json` } },
        },
      },
    ],
    steps: [
      { op: 'startValidate', id: 'v1', text: '{"x":1}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: stringTargetContent,
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'startValidate', id: 'v2', text: '{"x":1}', uri: itemUri },
      { op: 'awaitValidate', id: 'v2' },
      { op: 'startValidate', id: 'v3', text: '{"x":"s"}', uri: itemUri },
      { op: 'awaitValidate', id: 'v3' },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'startValidate', id: 'v4', text: '{"x":"s"}', uri: itemUri },
      {
        op: 'completeRequest',
        uri: `${P}/parent.json`,
        content: inlineParentContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: numberTargetContent,
      },
      { op: 'awaitValidate', id: 'v4' },
      { op: 'startValidate', id: 'v5', text: '{"x":1}', uri: itemUri },
      { op: 'awaitValidate', id: 'v5' },
    ],
  },
  {
    // Wave139: same nested in-flight reset with a host-loaded `$schema` root
    // (no `cachedSchemaForResource` involvement): the pending parent handle is
    // not cleared by the target reset, its old resolved schema is reused after
    // the old target completion, and the retry adds no request. After the
    // parent settled, the late dependency edge makes the next target reset
    // clear the parent too, so the following resolution reloads both.
    name: 'nested_inflight_target_reset_remote_parent_reuses_old_resolved',
    schemas: [],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: `{"$schema":"${P}/parent.json","x":1}`,
        uri: `${P}/doc1.json`,
      },
      {
        op: 'completeRequest',
        uri: `${P}/parent.json`,
        content: inlineParentContent,
      },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: stringTargetContent,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'startValidate',
        id: 'v2',
        text: `{"$schema":"${P}/parent.json","x":1}`,
        uri: `${P}/doc2.json`,
      },
      { op: 'awaitValidate', id: 'v2' },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      {
        op: 'startValidate',
        id: 'v3',
        text: `{"$schema":"${P}/parent.json","x":"s"}`,
        uri: `${P}/doc3.json`,
      },
      {
        op: 'completeRequest',
        uri: `${P}/parent.json`,
        content: inlineParentContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: numberTargetContent,
      },
      { op: 'awaitValidate', id: 'v3' },
      {
        op: 'startValidate',
        id: 'v4',
        text: `{"$schema":"${P}/parent.json","x":1}`,
        uri: `${P}/doc4.json`,
      },
      { op: 'awaitValidate', id: 'v4' },
    ],
  },
  {
    // Wave140: combined two-fileMatch resolution with an inline branch whose
    // nested `$ref` target is reset while the target load (and the combined
    // resolution) is pending. Upstream `resolveSchemaContent` mutates each
    // handle's `unresolvedSchema.schema` in place: the combined root's allOf
    // entry shares the inline branch's nested `properties.x` map, so the first
    // resolution deletes `$ref` and merges the old target content into the
    // branch's raw content. When the retry recreates the combined handle
    // (`resetSchema` cleared `cachedSchemaForResource` and the combined
    // handle), the recreated handle re-resolves the already-mutated inline
    // branch: `properties.x` has no `$ref` left, so the invalidated target is
    // NOT requested again and the old (string) target content is observed.
    // Because `parentHandle.dependencies.add(target)` runs only after the old
    // target promise resolves, a later target reset clears the inline branch
    // and the combined handle (true), and the next resolution reloads the
    // branch from the host and the target (new number content). The remote
    // `b.json` branch handle stays cached throughout.
    name: 'combined_nested_inflight_target_reset_reuses_mutated_inline_branch',
    schemas: [
      {
        uri: `${P}/a.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { x: { $ref: `${P}/target.json` } },
        },
      },
      { uri: `${P}/b.json`, fileMatch: ['*.json'] },
    ],
    steps: [
      { op: 'startValidate', id: 'v1', text: '{"x":1}', uri: itemUri },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: stringTargetContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/b.json`,
        content: stringBObject,
      },
      { op: 'awaitValidate', id: 'v1' },
      { op: 'startValidate', id: 'v2', text: '{"x":1}', uri: itemUri },
      { op: 'awaitValidate', id: 'v2' },
      { op: 'startValidate', id: 'v3', text: '{"x":"s"}', uri: itemUri },
      { op: 'awaitValidate', id: 'v3' },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'resetSchema', uri: `${P}/target.json` },
      { op: 'startValidate', id: 'v4', text: '{"x":"s"}', uri: itemUri },
      {
        op: 'completeRequest',
        uri: `${P}/a.json`,
        content: inlineParentContent,
      },
      {
        op: 'completeRequest',
        uri: `${P}/target.json`,
        content: numberTargetContent,
      },
      { op: 'awaitValidate', id: 'v4' },
      { op: 'startValidate', id: 'v5', text: '{"x":1}', uri: itemUri },
      { op: 'awaitValidate', id: 'v5' },
    ],
  },
  {
    name: 'configure_changed_inline_body_reloads_dependent_remote_dollar_schema',
    schemas: [
      {
        uri: `${P}/inline-a.json`,
        schema: {
          type: 'object',
          properties: { a: { type: 'string' } },
        },
      },
    ],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: `{"$schema":"${P}/remote-dep.json","a":1}`,
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote-dep.json`,
        content: JSON.stringify({ $ref: `${P}/inline-a.json` }),
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'configure',
        schemas: [
          {
            uri: `${P}/inline-a.json`,
            schema: {
              type: 'object',
              properties: { a: { type: 'number' } },
            },
          },
        ],
      },
      {
        op: 'startValidate',
        id: 'v2',
        text: `{"$schema":"${P}/remote-dep.json","a":1}`,
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/remote-dep.json`,
        content: JSON.stringify({ $ref: `${P}/inline-a.json` }),
      },
      { op: 'awaitValidate', id: 'v2' },
      {
        op: 'startValidate',
        id: 'v3',
        text: `{"$schema":"${P}/remote-dep.json","a":"s"}`,
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    name: 'configure_clears_unrelated_external_filematch_handle',
    schemas: [{ uri: `${P}/unrelated-x.json`, fileMatch: ['*.json'] }],
    steps: [
      { op: 'startValidate', id: 'v1', text: '{"a":1}', uri: itemUri },
      {
        op: 'completeRequest',
        uri: `${P}/unrelated-x.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      {
        op: 'configure',
        schemas: [{ uri: `${P}/unrelated-x.json`, fileMatch: ['*.json'] }],
      },
      { op: 'startValidate', id: 'v2', text: '{"a":1}', uri: itemUri },
      {
        op: 'completeRequest',
        uri: `${P}/unrelated-x.json`,
        content: numberA,
      },
      { op: 'awaitValidate', id: 'v2' },
      { op: 'startValidate', id: 'v3', text: '{"a":1}', uri: itemUri },
      { op: 'awaitValidate', id: 'v3' },
    ],
  },
  {
    name: 'configure_clears_combined_filematch_handles_and_resolved_memo',
    schemas: [
      { uri: `${P}/combined-a.json`, fileMatch: ['*.json'] },
      {
        uri: `${P}/combined-b.json`,
        fileMatch: ['*.json'],
        schema: {
          type: 'object',
          properties: { b: { type: 'string' } },
        },
      },
    ],
    steps: [
      {
        op: 'startValidate',
        id: 'v1',
        text: '{"a":1,"b":"x"}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/combined-a.json`,
        content: stringA,
      },
      { op: 'awaitValidate', id: 'v1' },
      // Same settings and resource: the cached resolved future is reused and
      // the remote branch handle is not requested again.
      {
        op: 'startValidate',
        id: 'v2',
        text: '{"a":1,"b":"x"}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v2' },
      // configure always clears all external handles; the inline b body is
      // unchanged but is re-registered as a fresh handle.
      {
        op: 'configure',
        schemas: [
          { uri: `${P}/combined-a.json`, fileMatch: ['*.json'] },
          {
            uri: `${P}/combined-b.json`,
            fileMatch: ['*.json'],
            schema: {
              type: 'object',
              properties: { b: { type: 'string' } },
            },
          },
        ],
      },
      {
        op: 'startValidate',
        id: 'v3',
        text: '{"a":"s","b":"x"}',
        uri: itemUri,
      },
      {
        op: 'completeRequest',
        uri: `${P}/combined-a.json`,
        content: numberA,
      },
      { op: 'awaitValidate', id: 'v3' },
      {
        op: 'startValidate',
        id: 'v4',
        text: '{"a":1,"b":"x"}',
        uri: itemUri,
      },
      { op: 'awaitValidate', id: 'v4' },
    ],
  },

];

async function main() {
  const scenarios = [];
  for (const fixture of fixtures) {
    scenarios.push(await runScenario(fixture));
  }

  const reference = {
    meta: {
      schema: 'monaco-json-schema-concurrency-reference/v1',
      capturedWith:
        'vscode-json-languageservice@5.3.11 + vscode-uri@3.0.8 (from monaco-editor node_modules)',
      monacoCheckout:
        'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
      monacoCommit: '85549d05',
      jsonLanguageServiceVersion: require('vscode-json-languageservice/package.json')
        .version,
      captureScript:
        'test/monaco/languages/json/tools/capture_schema_concurrency.mjs',
      requestService:
        'Deferred: each requestService(uri) call synchronously records the URI and returns a promise settled only by a later step (completeRequest resolves with text, failRequest rejects with new Error(error)).',
      stepSemantics: [
        'startValidate starts one doValidation call (not awaited yet), then flushes microtasks/timers; the step output is the list of host requests started since the previous step.',
        'awaitValidate awaits that call, records its diagnostic messages, and flushes any remaining reactions.',
        'completeRequest/failRequest settles the first still-pending request for the given URI on the given service (service defaults to 0).',
        'resetSchema calls languageService.resetSchema(uri) (JSONSchemaService.onResourceChange) and records its boolean result.',
        'clearSchemas calls languageService.configure(sameSettings) (JSONSchemaService.clearExternalSchemas + registerExternalSchema) and records no result.',
        'configure calls languageService.configure(settings with the step schemas list) (JSONSchemaService.clearExternalSchemas + registerExternalSchema for the new settings, then JSONValidation.configure) and records the requests started after the reconfigure.',
        'requests items are {service, uri}; for single-service scenarios service is always 0 and their order is the actual host-call order.',
      ],
      notes: [
        'Each SchemaHandle memoizes getUnresolvedSchema() as its unresolvedSchema promise and getResolvedSchema() as its resolvedSchema promise; concurrent validations selecting the same remote URI share the handle and its pending promise, so the host is called once (post-completion calls reuse the resolved handle without a new request).',
        'getUnresolvedSchema() sets unresolvedSchema to the loadSchema promise before it settles, so onResourceChange(uri) during a pending load clears a handle with content: resetSchema returns true once, then false until a new load starts.',
        'onResourceChange sets resolvedSchema/unresolvedSchema to undefined and clears dependencies. The already-returned old promises still resolve their existing awaiters (the old caller sees the old schema/error), but a late completion is not stored back into the handle fields; the next getUnresolvedSchema() calls loadSchema again (fresh host request). A retry started while the old request is pending starts a second request immediately.',
        'Only handles whose normalized uri equals the reset argument or whose dependencies transitively include it are cleared; an unrelated pending branch handle stays pending and is cached normally (combined reset_pending_branch_keeps_other_branch_and_retry_reloads_only_it).',
        'clearExternalSchemas (configure) replaces schemasById with fresh handles and re-registers the configured associations; a pending promise on a replaced handle resolves its old caller but does not repopulate the new cache, so the next validation requests the schema again.',
        'configure always calls clearExternalSchemas first (jsonLanguageService.js:53-57), so every external handle is replaced even when the new settings are identical: cached host loads, resolvedSchema memos, synthetic combined-schema handles, parentHandle.dependencies edges and inline association handles all disappear, the contribution handles are restored and only the new settings inline bodies are registered. A later validation therefore requests a cleared remote handle again and resolves any remote $schema whose $ref names a changed inline id against the re-registered body; an unrelated external handle is cleared too. The port additionally treats a changed inline body detected on per-call registration as this same configure with the supplied association list, while re-registering unchanged bodies stays incremental (no clear).',
        'Independent JSONLanguageService instances own independent JSONSchemaService instances and caches; each requests the remote schema once, and a reset in one service only affects that service.',
        'Combined fileMatch request order remains the LIFO/handle-promise order from upstream_json_schema_combined_reference.json: for the mixed inline/remote fixture the two concurrent validations produce [b root, a-nested, b-nested] once, and the second validation adds no request.',
        'SchemaHandle.getResolvedSchema() memoizes the resolvedSchema promise per handle, so after a handle has resolved its fully $ref-resolved schema (including errors/warnings) a later resolution reuses it without re-running resolveSchemaContent or requesting any target again. cachedSchemaForResource caches the resolved-schema promise returned by getSchemaForResource for the last non-$schema document resource and is cleared by every onResourceChange call (even one that clears nothing), registerExternalSchema (a new inline handle) and clearExternalSchemas.',
        'The nested-in-flight reset scenarios pin the late dependency edge: resolveExternalLink adds parentHandle.dependencies.add(target) only after the target handle unresolvedSchema promise resolves. Resetting the target while both the target load and the parent resolvedSchema are pending clears only the target (true once, then false) and leaves the parent pending; the old target completion resolves the parent with the old content and caches its resolvedSchema. The retry after that reset reuses the old parent resolved schema and issues no new target request (inline parent: single fileMatch and host-loaded $schema parent both captured). Once the parent settled, its dependency on the target exists: the next target reset clears the parent too (true), and the following resolution reloads the parent (inline content was dropped / remote parent handle cleared) and then the target (new content).',
        'The combined nested-in-flight scenario pins the in-place mutation consequence: resolveSchemaContent mutates each handle unresolvedSchema.schema in place (shallow merge into the allOf branch entry shares the branch nested properties.x map). The first combined resolution replaces the inline branch properties.x $ref with the old target content and deletes $ref inside the branch raw content. After an in-flight target reset the retry recreates the synthetic combined handle (addSchemaHandle) and re-resolves its branches from the cached handles: the already-mutated inline branch has no $ref left, so the invalidated target is not requested and the old string content is still observed. The remote branch handle stays cached. A later target reset (now the dependency edge exists) clears the inline branch and combined handle; the next resolution loads the branch from the host and reloads the target with the new number content.',
      ],
    },
    scenarios,
  };

  fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
  console.log(`wrote ${path.relative(process.cwd(), outFile)}`);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
