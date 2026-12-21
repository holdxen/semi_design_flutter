#!/usr/bin/env node
// Captures canonical upstream JSON Schema validation diagnostics for the Dart
// JSON language core tests.
//
// Upstream: `vscode-json-languageservice@5.3.11`
//   * JSONValidation.doValidation (services/jsonValidation.js) resolves the
//     document's schema and, when `schema.errors.length === 0` and
//     `schemaValidation !== ignore`, runs JSONDocument.validate
//     (parser/jsonParser.js `validate`).
//   * JSONSchemaService.getSchemaForResource (services/jsonSchemaService.js)
//     picks a root `$schema` id first, otherwise combines matching `fileMatch`
//     associations with an `allOf`; `resolveSchemaContent` dereferences `$ref`s
//     (see capture_schema_refs.mjs) and collects resolve errors.
//   * The VS Code JSON language server / Monaco JSON worker do not pass a
//     schema request service here, so unloadable schemas report the
//     "No schema request service available" error.
//
// This script calls the same package from the Monaco checkout's
// `node_modules` (no workspace context is needed: no case uses relative
// `$schema`/`$ref` loading) and records the observed diagnostics for a focused
// set of schema validation keywords:
//
//   type, enum, const, deprecated/deprecationMessage, required,
//   properties, patternProperties, additionalProperties, propertyNames,
//   dependentRequired, dependentSchemas, dependencies (array/schema/boolean),
//   minProperties, maxProperties, items/prefixItems/additionalItems,
//   contains/minContains/maxContains, unevaluatedItems, unevaluatedProperties,
//   minItems, maxItems, uniqueItems, minimum/maximum/exclusive*,
//   multipleOf, minLength/maxLength/pattern, string `format` (color-hex,
//   date-time, date, time, email, hostname, ipv4, ipv6, uri, uri-reference),
//   allOf, anyOf, oneOf, not, if/then/else;
//   plus resolve errors (code 768), schemaRequest/schemaValidation severities,
//   schema-selected comment/trailing-comma allowances and fileMatch selection.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_schema_validation.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_schema_validation.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. All coordinates in the reference
// are 1-based (Monaco/Flutter convention); upstream LSP coordinates are
// 0-based and shifted by +1. `code` is normalized to 0 when upstream omitted
// it (the Dart port's `JsonErrorCode.undefined`), and `source` to null when
// upstream created the diagnostic without one. Every case gets a fresh deep
// clone of its schemas because upstream `resolveSchemaContent` mutates the
// registered schema objects in place.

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
  'upstream_json_schema_validation_reference.json',
);

const J = (...lines) => lines.join('\n');
const S = 'https://example.com/schema.json';
const S2 = 'https://example.com/schema2.json';
const URI = 'file:///test.json';

// Monaco `jsonDefaults` (the port's `JsonDiagnosticsOptions.json`).
const JSON_OPTIONS = {
  validate: true,
  allowComments: true,
  comments: 'error',
  trailingCommas: 'error',
  schemaValidation: null,
  schemaRequest: null,
};

const association = (schema, fileMatch = ['*.json']) => ({
  uri: S,
  fileMatch,
  schema,
});

// `extra` may override: schemas, uri, languageId, options.
const caseWith = (name, text, schema, extra = {}) => ({
  name,
  text,
  uri: extra.uri ?? URI,
  languageId: extra.languageId ?? 'json',
  options: { ...JSON_OPTIONS, ...(extra.options ?? {}) },
  schemas:
    extra.schemas ??
    (schema === null ? [] : [association(schema, extra.fileMatch)]),
});

const fixtures = [
  // --- type ----------------------------------------------------------------
  caseWith(
    'type_property_mismatch',
    '{"a": "x"}',
    {
      type: 'object',
      properties: { a: { type: 'number' } },
    },
  ),
  caseWith(
    'type_nested_property_mismatch',
    '{"user": {"name": 1}}',
    {
      type: 'object',
      properties: {
        user: {
          type: 'object',
          properties: { name: { type: 'string' } },
        },
      },
    },
  ),
  caseWith('type_union_mismatch', 'true', { type: ['string', 'number'] }),
  caseWith('type_integer_accepts_whole_number', '1', { type: 'integer' }),
  caseWith('type_integer_rejects_decimal', '1.5', { type: 'integer' }),
  caseWith('type_object_expected_for_array', '[]', { type: 'object' }),
  caseWith('type_null_accepted', 'null', { type: 'null' }),
  caseWith('type_string_error_message_override', '"x"', {
    type: 'number',
    errorMessage: 'Custom message',
  }),
  caseWith('type_array_of_types_error_message_override', 'true', {
    type: ['string', 'number'],
    errorMessage: 'Custom union message',
  }),

  // --- enum / const --------------------------------------------------------
  caseWith('enum_mismatch_strings', '"c"', { enum: ['a', 'b'] }),
  caseWith('enum_mismatch_numbers', '3', { enum: [1, 2] }),
  caseWith('enum_match_object_key_order', '{"a": 1, "b": 2}', {
    enum: [{ b: 2, a: 1 }],
  }),
  caseWith('enum_error_message_override', '"c"', {
    enum: ['a', 'b'],
    errorMessage: 'Pick a or b',
  }),
  caseWith('const_mismatch_number', '41', { const: 42 }),
  caseWith('const_mismatch_string', '"x"', { const: 'y' }),
  caseWith('const_match_object_key_order', '{"a": 1, "b": 2}', {
    const: { b: 2, a: 1 },
  }),
  caseWith('deprecated_default_message', '{"old": 1}', {
    properties: { old: { deprecated: true } },
  }),
  caseWith('deprecated_custom_message', '{"old": 1}', {
    properties: { old: { deprecationMessage: 'Do not use old' } },
  }),
  caseWith('deprecated_root_scalar', '"x"', { deprecated: true }),

  // --- object keywords -----------------------------------------------------
  caseWith('required_root_missing', '{}', {
    type: 'object',
    required: ['name', 'age'],
  }),
  caseWith('required_nested_reported_at_parent_key', '{"user": {"name": "x"}}', {
    type: 'object',
    properties: {
      user: { type: 'object', required: ['age'] },
    },
  }),
  caseWith('required_present_with_null_value', '{"name": null}', {
    required: ['name'],
  }),
  caseWith('properties_false_disallows_property', '{"a": 1}', {
    properties: { a: false },
  }),
  caseWith('properties_true_allows_property', '{"a": 1}', {
    properties: { a: true },
  }),
  caseWith('additionalProperties_false', '{"a": 1, "b": 2}', {
    type: 'object',
    properties: { a: {} },
    additionalProperties: false,
  }),
  caseWith('additionalProperties_schema', '{"a": 1, "b": "x"}', {
    properties: { a: {} },
    additionalProperties: { type: 'number' },
  }),
  caseWith('patternProperties_schema', '{"x-a": 1}', {
    patternProperties: { '^x-': { type: 'string' } },
  }),
  caseWith(
    'patternProperties_precedes_additionalProperties',
    '{"x-a": 1, "other": 2}',
    {
      patternProperties: { '^x-': { type: 'string' } },
      additionalProperties: false,
    },
  ),
  caseWith('propertyNames_pattern', '{"Bad": 1}', {
    propertyNames: { pattern: '^[a-z]+$' },
  }),
  caseWith('propertyNames_enum', '{"a": 1, "c": 2}', {
    propertyNames: { enum: ['a', 'b'] },
  }),
  caseWith('minProperties_and_maxProperties', '{"a": 1, "b": 2}', {
    minProperties: 3,
    maxProperties: 1,
  }),

  // --- array keywords ------------------------------------------------------
  caseWith('items_schema_mismatch', '[1, "ok"]', {
    items: { type: 'string' },
  }),
  caseWith('items_schema_nested_properties', '[{"name": 1}]', {
    items: { type: 'object', properties: { name: { type: 'string' } } },
  }),
  caseWith('prefixItems_mismatch', '["a", "b"]', {
    prefixItems: [{ type: 'string' }, { type: 'number' }],
  }),
  caseWith('prefixItems_items_false_too_many', '["a", 1, true]', {
    prefixItems: [{ type: 'string' }, { type: 'number' }],
    items: false,
  }),
  caseWith('items_false_without_prefix', '[1]', { items: false }),
  caseWith(
    'items_array_draft7_by_position',
    '[1]',
    {
      $schema: 'http://json-schema.org/draft-07/schema#',
      items: [{ type: 'string' }],
    },
  ),
  caseWith('items_array_default_draft_ignored', '[1]', {
    items: [{ type: 'string' }],
  }),
  caseWith(
    'items_array_draft7_additionalItems_schema',
    '["a", 1]',
    {
      $schema: 'http://json-schema.org/draft-07/schema#',
      items: [{ type: 'string' }],
      additionalItems: { type: 'string' },
    },
  ),
  caseWith(
    'items_array_draft7_additionalItems_false',
    '["a", 1, 2]',
    {
      $schema: 'http://json-schema.org/draft-07/schema#',
      items: [{ type: 'string' }],
      additionalItems: false,
    },
  ),
  caseWith('array_minItems_maxItems_uniqueItems', '[1, 1, 1]', {
    minItems: 5,
    maxItems: 2,
    uniqueItems: true,
  }),
  caseWith('array_uniqueItems_deep_equality', '[{"a": 1}, {"a": 1}]', {
    uniqueItems: true,
  }),

  // --- numbers -------------------------------------------------------------
  caseWith('number_multipleOf_minimum_maximum', '5', {
    minimum: 10,
    maximum: 3,
    multipleOf: 2,
  }),
  caseWith('number_exclusiveMinimum_exclusiveMaximum', '5', {
    exclusiveMinimum: 5,
    exclusiveMaximum: 5,
  }),
  caseWith('number_legacy_boolean_exclusive_bounds', '5', {
    minimum: 5,
    exclusiveMinimum: true,
    maximum: 5,
    exclusiveMaximum: true,
  }),
  caseWith('number_multipleOf_decimal_ok', '0.3', { multipleOf: 0.1 }),
  caseWith('number_multipleOf_decimal_mismatch', '0.35', {
    multipleOf: 0.1,
  }),

  // --- strings -------------------------------------------------------------
  caseWith('string_minLength_maxLength_pattern', '"ab"', {
    minLength: 5,
    maxLength: 1,
    pattern: '^x',
  }),
  caseWith('string_pattern_invalid_treated_as_mismatch', '"ab"', {
    pattern: '(',
  }),
  caseWith('string_minLength_counts_code_points', '"😀"', {
    minLength: 1,
    maxLength: 1,
  }),
  caseWith('string_patternErrorMessage_override', '"ab"', {
    pattern: '^x',
    patternErrorMessage: 'Must start with x',
  }),

  // --- string format (jsonParser.js `_validateStringNode` `format`) --------
  // 5.3.11 validates exactly `color-hex`, `date-time`, `date`, `time`,
  // `email`, `hostname`, `ipv4`, `ipv6` (regex table `formats`) plus the
  // special-cased `uri` / `uri-reference`; any other format string (including
  // `color`, which only drives colors/completion, and newer formats such as
  // `duration`) is ignored. A format problem uses
  // `patternErrorMessage || errorMessage || <format message>`.
  caseWith(
    'string_format_color_hex_valid_variants',
    JSON.stringify(['#fff', '#FFFF', '#abcdef', '#ABCDEF12']),
    { type: 'array', items: { type: 'string', format: 'color-hex' } },
  ),
  caseWith(
    'string_format_color_hex_invalid_variants',
    JSON.stringify(['#ff', '#ggg', '#12345', '']),
    { type: 'array', items: { type: 'string', format: 'color-hex' } },
  ),
  caseWith(
    'string_format_date_time_valid_variants',
    JSON.stringify([
      '1985-04-12T23:20:50.52Z',
      '1985-04-12t23:20:50z',
      '1996-12-19T16:39:57-08:00',
      '1990-12-31T23:59:60Z',
      '1937-01-01T12:00:27.87+00:20',
    ]),
    { type: 'array', items: { type: 'string', format: 'date-time' } },
  ),
  caseWith(
    'string_format_date_time_invalid_variants',
    JSON.stringify([
      '198a-04-12T23:20:50.52Z',
      '1985-04-12',
      '1985-04-12 23:20:50Z',
      '2020-01-01T24:00:00Z',
      '2020-01-01T00:00:00',
      '',
    ]),
    { type: 'array', items: { type: 'string', format: 'date-time' } },
  ),
  caseWith(
    'string_format_date_valid_variants',
    JSON.stringify(['1937-01-01', '2020-02-29']),
    { type: 'array', items: { type: 'string', format: 'date' } },
  ),
  caseWith(
    'string_format_date_invalid_variants',
    JSON.stringify(['23:20:50.52Z', '2020-1-1', '2020-13-01', '2020-01-32', '']),
    { type: 'array', items: { type: 'string', format: 'date' } },
  ),
  caseWith(
    'string_format_time_valid_variants',
    JSON.stringify(['23:20:50.52Z', '00:00:00+01:00', '23:59:60Z']),
    { type: 'array', items: { type: 'string', format: 'time' } },
  ),
  caseWith(
    'string_format_time_invalid_variants',
    JSON.stringify([
      '198a-04-12T23:20:50.52Z',
      '24:00:00Z',
      '23:20:50',
      '1:02:03Z',
      '',
    ]),
    { type: 'array', items: { type: 'string', format: 'time' } },
  ),
  caseWith(
    'string_format_email_valid_variants',
    JSON.stringify([
      'foo@bar.com',
      'a.b+tag@sub.example.co',
      '"quoted"@example.com',
      'a@[127.0.0.1]',
    ]),
    { type: 'array', items: { type: 'string', format: 'email' } },
  ),
  caseWith(
    'string_format_email_invalid_variants',
    JSON.stringify([
      'foo',
      'foo bar@example.com',
      '@example.com',
      'foo@bar',
      '',
    ]),
    { type: 'array', items: { type: 'string', format: 'email' } },
  ),
  caseWith(
    'string_format_hostname_valid_variants',
    JSON.stringify([
      'code.visualstudio.com',
      'localhost',
      'EXAMPLE.COM',
      'example.com.',
      'a-b.c-d',
    ]),
    { type: 'array', items: { type: 'string', format: 'hostname' } },
  ),
  caseWith(
    'string_format_hostname_invalid_variants',
    JSON.stringify(['foo/bar', '-bad.com', 'bad-.com', 'a..b', '']),
    { type: 'array', items: { type: 'string', format: 'hostname' } },
  ),
  caseWith(
    'string_format_hostname_label_too_long',
    JSON.stringify('b'.repeat(64) + '.example.com'),
    { type: 'string', format: 'hostname' },
  ),
  caseWith(
    'string_format_ipv4_valid_variants',
    JSON.stringify(['127.0.0.1', '0.0.0.0', '255.255.255.255']),
    { type: 'array', items: { type: 'string', format: 'ipv4' } },
  ),
  caseWith(
    'string_format_ipv4_invalid_variants',
    JSON.stringify(['256.1.1.1', '1.2.3', '01.2.3.4', '1.2.3.4.5', '']),
    { type: 'array', items: { type: 'string', format: 'ipv4' } },
  ),
  caseWith(
    'string_format_ipv6_valid_variants',
    JSON.stringify([
      '::1',
      '2001:db8::1',
      '1916:0:0:0:0:F00:1:81AE',
      '::ffff:192.168.1.1',
    ]),
    { type: 'array', items: { type: 'string', format: 'ipv6' } },
  ),
  caseWith(
    'string_format_ipv6_invalid_variants',
    JSON.stringify(['127.0.0.1', 'fe80::1%eth0', '2001:db8:::1', '']),
    { type: 'array', items: { type: 'string', format: 'ipv6' } },
  ),
  caseWith(
    'string_format_uri_valid_variants',
    JSON.stringify([
      'http://foo/bar',
      'https://example.com/a?b#c',
      'urn:isbn:123',
      'mailto:a@b.co',
    ]),
    { type: 'array', items: { type: 'string', format: 'uri' } },
  ),
  caseWith(
    'string_format_uri_invalid_variants',
    JSON.stringify(['', '//foo/bar', '/relative/path', 'example.com']),
    { type: 'array', items: { type: 'string', format: 'uri' } },
  ),
  // 5.3.11 only checks the generic URI grammar plus (for `uri`) a scheme;
  // whitespace and backslashes are not rejected (newer upstream versions
  // added that check, this reference pins the 5.3.11 behavior).
  caseWith(
    'string_format_uri_reference_valid_variants',
    JSON.stringify([
      '//foo/bar',
      '../foo/bar.json#/a%20b',
      '?q=1',
      '#frag',
      'example.com',
      'foo bar',
      '\\\\server\\share\\file.txt',
    ]),
    { type: 'array', items: { type: 'string', format: 'uri-reference' } },
  ),
  caseWith(
    'string_format_uri_reference_invalid_variants',
    JSON.stringify(['']),
    { type: 'array', items: { type: 'string', format: 'uri-reference' } },
  ),
  // Only the 5.3.11 `formats` table keys and uri/uri-reference are checked.
  caseWith(
    'string_format_unknown_and_newer_formats_ignored',
    JSON.stringify(['whatever', '']),
    { type: 'array', items: { type: 'string', format: 'duration' } },
  ),
  caseWith(
    'string_format_color_is_not_validated_by_the_parser',
    JSON.stringify(['whatever', '']),
    { type: 'array', items: { type: 'string', format: 'color' } },
  ),
  caseWith('string_format_non_string_value_ignored', '"ab"', {
    format: 42,
  }),
  caseWith(
    'string_format_applies_only_to_string_nodes_with_type_mismatch',
    '"bad"',
    { type: 'number', format: 'email' },
  ),
  caseWith(
    'string_format_property_type_mismatch_has_no_format_check',
    '{"a": 123, "b": "bad"}',
    {
      properties: {
        a: { type: 'string', format: 'email' },
        b: { type: 'string', format: 'ipv4' },
      },
    },
  ),

  // Overrides: `patternErrorMessage || errorMessage || <format message>`.
  caseWith('string_format_errorMessage_override', '"ab"', {
    type: 'string',
    format: 'email',
    errorMessage: 'Bad email',
  }),
  caseWith('string_format_patternErrorMessage_override', '"ab"', {
    type: 'string',
    format: 'email',
    patternErrorMessage: 'Format pattern message',
  }),
  caseWith(
    'string_format_empty_patternErrorMessage_falls_back_to_errorMessage',
    '"ab"',
    {
      type: 'string',
      format: 'email',
      patternErrorMessage: '',
      errorMessage: 'Common message',
    },
  ),
  caseWith('string_format_uri_errorMessage_override_empty_value', '""', {
    type: 'string',
    format: 'uri',
    errorMessage: 'Bad uri',
  }),
  caseWith('string_format_uri_patternErrorMessage_override', '"/relative"', {
    type: 'string',
    format: 'uri',
    patternErrorMessage: 'URI pattern message',
  }),
  // `format` problems follow `minLength` / `maxLength` / `pattern`.
  caseWith('string_format_after_length_and_pattern_problems', '"ab"', {
    minLength: 5,
    maxLength: 1,
    pattern: '^x',
    format: 'email',
  }),
  caseWith('string_format_pattern_and_format_both_reported', '"ab"', {
    pattern: '^x',
    format: 'email',
  }),
  // `doValidation` drops problems sharing range start + message, so a shared
  // `errorMessage` collapses the pattern and format problems into one.
  caseWith('string_format_pattern_and_format_errorMessage_deduped', '"ab"', {
    pattern: '^x',
    format: 'email',
    errorMessage: 'Common message',
  }),
  caseWith(
    'string_format_pattern_and_format_patternErrorMessage_deduped',
    '"ab"',
    {
      pattern: '^x',
      format: 'email',
      patternErrorMessage: 'Pattern only',
      errorMessage: 'Common message',
    },
  ),
  caseWith(
    'string_format_allOf_reports_each_failing_branch',
    '"bad"',
    { allOf: [{ format: 'email' }, { format: 'ipv4' }] },
  ),
  caseWith(
    'string_format_allOf_best_matching_branch_declares_hostname',
    '"bad"',
    { allOf: [{ format: 'email' }, { format: 'hostname' }] },
  ),
  caseWith(
    'string_format_propertyNames_validates_key_with_format',
    '{"abc": 1}',
    { propertyNames: { type: 'string', format: 'email' } },
  ),
  caseWith(
    'string_format_propertyNames_valid_key',
    '{"a@b.co": 1}',
    { propertyNames: { type: 'string', format: 'email' } },
  ),
  caseWith(
    'string_format_resolved_through_ref',
    '{"a": "bad"}',
    {
      definitions: { email: { type: 'string', format: 'email' } },
      properties: { a: { $ref: '#/definitions/email' } },
    },
  ),
  // Format validation follows `schemaValidation` like any schema problem:
  // default/warning -> warning, error -> error, ignore / validate:false -> off.
  caseWith(
    'string_format_schemaValidation_error',
    '"bad"',
    { type: 'string', format: 'email' },
    { options: { schemaValidation: 'error' } },
  ),
  caseWith(
    'string_format_schemaValidation_warning',
    '"bad"',
    { type: 'string', format: 'email' },
    { options: { schemaValidation: 'warning' } },
  ),
  caseWith(
    'string_format_schemaValidation_ignore',
    '"bad"',
    { type: 'string', format: 'email' },
    { options: { schemaValidation: 'ignore' } },
  ),
  caseWith(
    'string_format_validate_false',
    '"bad"',
    { type: 'string', format: 'email' },
    { options: { validate: false } },
  ),

  // --- composition ---------------------------------------------------------
  caseWith('allOf_merges_problems', '"x"', {
    allOf: [{ type: 'number' }, { minLength: 5 }],
  }),
  caseWith('allOf_duplicate_problem_deduped', '"x"', {
    allOf: [{ type: 'number' }, { type: 'number' }],
  }),
  caseWith('anyOf_reports_best_branch', '"ab"', {
    anyOf: [{ type: 'string', minLength: 5 }, { type: 'number' }],
  }),
  caseWith('anyOf_valid_branch', '"abc"', {
    anyOf: [{ type: 'string', minLength: 2 }, { type: 'number' }],
  }),
  caseWith('anyOf_merges_enum_values', '"c"', {
    anyOf: [{ enum: ['a'] }, { enum: ['b'] }, { enum: ['d'] }],
  }),
  caseWith('oneOf_no_match', '"ab"', {
    oneOf: [{ type: 'string', minLength: 5 }, { type: 'number' }],
  }),
  caseWith('oneOf_multiple_match', '5', {
    oneOf: [{ type: 'number' }, { minimum: 0 }],
  }),
  caseWith('oneOf_exact_one_match', '5', {
    oneOf: [{ type: 'number' }, { type: 'string' }],
  }),
  caseWith('oneOf_merges_enum_values', '"c"', {
    oneOf: [{ enum: ['a'] }, { enum: ['b'] }],
  }),
  caseWith('not_mismatch', '"x"', { not: { type: 'string' } }),
  caseWith('not_match', '1', { not: { type: 'string' } }),
  caseWith('if_then_requires', '{"kind": "a"}', {
    if: { properties: { kind: { const: 'a' } } },
    then: { required: ['x'] },
    else: { required: ['y'] },
  }),
  caseWith('if_else_requires', '{"kind": "b"}', {
    if: { properties: { kind: { const: 'a' } } },
    then: { required: ['x'] },
    else: { required: ['y'] },
  }),
  caseWith('if_else_satisfied', '{"kind": "b", "y": 1}', {
    if: { properties: { kind: { const: 'a' } } },
    then: { required: ['x'] },
    else: { required: ['y'] },
  }),
  caseWith('if_only_never_reports', '{"kind": "b"}', {
    if: { properties: { kind: { const: 'a' } } },
  }),
  caseWith('if_then_branch_problems', '{"kind": "a", "x": "bad"}', {
    if: { properties: { kind: { const: 'a' } } },
    then: { properties: { x: { type: 'number' } } },
  }),
  caseWith('allOf_anyOf_nested', '{"kind": "a", "items": [1, "x"]}', {
    properties: {
      kind: {
        allOf: [
          { type: 'string' },
          { anyOf: [{ enum: ['a'] }, { enum: ['b'] }] },
        ],
      },
      items: {
        items: { anyOf: [{ type: 'string' }, { type: 'number', minimum: 5 }] },
      },
    },
  }),

  // --- fileMatch / root $schema selection ----------------------------------
  caseWith('fileMatch_validation', '{"y": 1}', { required: ['x'] }, {
    uri: 'file:///project/foo.json',
  }),
  caseWith('fileMatch_no_match', '{"y": 1}', { required: ['x'] }, {
    uri: 'file:///project/foo.txt',
  }),
  caseWith(
    'fileMatch_two_schemas_combine_as_allOf',
    '{"y": 1}',
    null,
    {
      schemas: [
        association({ required: ['x'] }),
        {
          uri: S2,
          fileMatch: ['*.json'],
          schema: { properties: { y: { type: 'string' } } },
        },
      ],
    },
  ),
  caseWith(
    'root_dollar_schema_schema_precedence',
    '{"$schema": "https://example.com/schema.json", "x": "bad"}',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: [],
          schema: { properties: { x: { type: 'number' } } },
        },
        {
          uri: S2,
          fileMatch: ['*.json'],
          schema: { required: ['z'] },
        },
      ],
    },
  ),
  caseWith(
    'unknown_dollar_schema_load_error',
    '{"$schema": "http://example.com/missing.json", "a": 1}',
    null,
    { schemas: [] },
  ),
  caseWith(
    'unknown_dollar_schema_load_error_request_ignore',
    '{"$schema": "http://example.com/missing.json", "a": 1}',
    null,
    { schemas: [], options: { schemaRequest: 'ignore' } },
  ),
  caseWith(
    'unknown_dollar_schema_load_error_request_error',
    '{"$schema": "http://example.com/missing.json", "a": 1}',
    null,
    { schemas: [], options: { schemaRequest: 'error' } },
  ),
  caseWith(
    'root_schema_resolve_error_reported_at_root_start',
    '{"a": 1}',
    {
      $ref: '#/definitions/missing',
    },
  ),
  caseWith(
    'root_schema_resolve_error_reported_at_first_dollar_schema_value',
    '{"$schema": "https://example.com/schema.json", "a": 1}',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: [],
          schema: {
            $ref: '#/definitions/missing',
            properties: { a: { type: 'string' } },
          },
        },
      ],
    },
  ),
  caseWith(
    'root_schema_resolve_error_request_ignore',
    '{"a": 1}',
    {
      $ref: '#/definitions/missing',
    },
    { options: { schemaRequest: 'ignore' } },
  ),

  // --- schema draft selection for combined fileMatch schemas ---------------
  caseWith(
    'fileMatch_two_draft7_schemas_use_default_draft',
    '[1]',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: {
            $schema: 'http://json-schema.org/draft-07/schema#',
            items: [{ type: 'string' }],
          },
        },
        {
          uri: S2,
          fileMatch: ['*.json'],
          schema: {
            $schema: 'http://json-schema.org/draft-07/schema#',
            items: [{ type: 'string' }],
          },
        },
      ],
    },
  ),

  // --- pattern regex flavor -------------------------------------------------
  caseWith('string_pattern_case_insensitive_prefix_matches', '"X"', {
    pattern: '(?i)^x',
  }),
  caseWith('string_pattern_case_insensitive_prefix_mismatch', '"Y"', {
    pattern: '(?i)^x',
  }),

  // --- unknown file: $schema displays the filesystem path -------------------
  caseWith(
    'unknown_file_dollar_schema_load_error_display_path',
    '{"$schema": "file:///schemas/missing.json", "a": 1}',
    null,
    { schemas: [] },
  ),

  // --- combined fileMatch schemas: first boolean schema allowance wins ------
  caseWith(
    'fileMatch_first_allowComments_true_wins',
    J('{', '  // c', '  "a": 1', '}'),
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: { allowComments: true, type: 'object' },
        },
        {
          uri: S2,
          fileMatch: ['*.json'],
          schema: { allowComments: false, type: 'object' },
        },
      ],
    },
  ),
  caseWith(
    'fileMatch_first_allowComments_false_wins',
    J('{', '  // c', '  "a": 1', '}'),
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: { allowComments: false, type: 'object' },
        },
        {
          uri: S2,
          fileMatch: ['*.json'],
          schema: { allowComments: true, type: 'object' },
        },
      ],
    },
  ),

  // --- severities and schema document settings -----------------------------
  caseWith(
    'schemaValidation_ignore_skips_semantics_keeps_syntax',
    '{"y": 1,}',
    { required: ['x'] },
    { options: { schemaValidation: 'ignore', trailingCommas: 'error' } },
  ),
  caseWith(
    'schemaValidation_error_severity',
    '{"y": 1}',
    { required: ['x'] },
    { options: { schemaValidation: 'error' } },
  ),
  caseWith(
    'schema_allows_comments_and_trailing_commas',
    J('{', '  // c', '  "a": 1,', '}'),
    { allowComments: true, allowTrailingCommas: true, type: 'object' },
    { options: { comments: 'error', trailingCommas: 'error' } },
  ),
  caseWith(
    'schema_allows_comments_and_trailing_commas_via_allOf',
    J('{', '  // c', '  "a": 1,', '}'),
    {
      allOf: [{ allowComments: true, allowTrailingCommas: true }],
      type: 'object',
    },
    { options: { comments: 'error', trailingCommas: 'error' } },
  ),
  caseWith(
    'schema_deprecated_allowsTrailingCommas_spelling',
    J('{', '  // c', '  "a": 1,', '}'),
    { allowsTrailingCommas: true, type: 'object' },
    { options: { comments: 'error', trailingCommas: 'error' } },
  ),
  caseWith(
    'schema_does_not_allow_comments_or_trailing_commas',
    J('{', '  // c', '  "a": 1,', '}'),
    { type: 'object' },
    { options: { comments: 'error', trailingCommas: 'error' } },
  ),
  caseWith(
    'semantic_problems_precede_syntax_errors',
    '{"y": 1,}',
    { properties: { y: { type: 'string' } }, required: ['x'] },
    { options: { trailingCommas: 'error' } },
  ),
  caseWith(
    'syntax_error_and_semantic_problems_together',
    J('{', '  "y": 1,', '  "x": "bad"', '}'),
    {
      properties: { x: { type: 'number' } },
      required: ['z'],
    },
  ),

  // --- property dependencies ------------------------------------------------
  //
  // Mirrors `src/test/parser.test.ts` "dependencies with array /
  // dependentRequired" and "dependencies with schema / dependentSchemas"
  // (vscode-json-languageservice@5.3.11) and the three keyword blocks in
  // `_validateObjectNode` (jsonParser.js:926-951) + its
  // `_validatePropertyDependencies` helper (jsonParser.js:961-983).
  caseWith(
    'dependentRequired_legacy_dependencies_satisfied',
    '{"a":true, "b":42}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: { a: ['b'] },
    },
  ),
  caseWith(
    'dependentRequired_legacy_dependencies_not_triggered',
    '{}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: { a: ['b'] },
    },
  ),
  caseWith(
    'dependentRequired_legacy_dependencies_missing',
    '{"a":true}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: { a: ['b'] },
    },
  ),
  caseWith(
    'dependentRequired_reports_each_missing_in_list_order',
    '{"a": true}',
    {
      type: 'object',
      dependentRequired: {
        a: ['b', 'c'],
      },
    },
  ),
  caseWith(
    'dependentRequired_property_present_with_null_value',
    '{"credit_card": null}',
    {
      type: 'object',
      dependentRequired: {
        credit_card: ['billing_address'],
      },
    },
  ),
  caseWith(
    'dependentRequired_credit_card_satisfied',
    J(
      '{',
      '  "name": "John Doe",',
      '  "credit_card": 5555555555555555,',
      '  "billing_address": "555 Debtor\'s Lane"',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
        billing_address: { type: 'string' },
      },
      required: ['name'],
      dependentRequired: {
        credit_card: ['billing_address'],
      },
    },
  ),
  caseWith(
    'dependentRequired_credit_card_missing_billing_address',
    J(
      '{',
      '  "name": "John Doe",',
      '  "credit_card": 5555555555555555',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
        billing_address: { type: 'string' },
      },
      required: ['name'],
      dependentRequired: {
        credit_card: ['billing_address'],
      },
    },
  ),
  caseWith(
    'dependentRequired_credit_card_not_triggered',
    J(
      '{',
      '  "name": "John Doe",',
      '  "billing_address": "555 Debtor\'s Lane"',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
        billing_address: { type: 'string' },
      },
      required: ['name'],
      dependentRequired: {
        credit_card: ['billing_address'],
      },
    },
  ),
  caseWith(
    'dependentRequired_non_array_dependency_ignored',
    '{"a": true}',
    {
      type: 'object',
      dependentRequired: {
        a: { required: ['b'] },
      },
    },
  ),
  caseWith(
    'dependentRequired_nested_object_dependency_reported_on_object_node',
    '{"user": {"a": 1}}',
    {
      type: 'object',
      properties: {
        user: {
          type: 'object',
          dependentRequired: {
            a: ['b'],
          },
        },
      },
    },
  ),
  caseWith(
    'dependencies_legacy_schema_satisfied',
    '{"a":true, "b":42}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: {
        a: {
          properties: {
            b: { type: 'integer' },
          },
        },
      },
    },
  ),
  caseWith(
    'dependencies_legacy_schema_not_triggered_empty_object',
    '{}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: {
        a: {
          properties: {
            b: { type: 'integer' },
          },
        },
      },
    },
  ),
  caseWith(
    'dependencies_legacy_schema_not_triggered_other_properties',
    '{"a":true}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: {
        a: {
          properties: {
            b: { type: 'integer' },
          },
        },
      },
    },
  ),
  caseWith(
    'dependencies_legacy_schema_violation',
    '{"a":true, "b": "string"}',
    {
      type: 'object',
      properties: { a: { type: 'boolean' } },
      dependencies: {
        a: {
          properties: {
            b: { type: 'integer' },
          },
        },
      },
    },
  ),
  caseWith(
    'dependentSchemas_credit_card_satisfied',
    J(
      '{',
      '  "name": "John Doe",',
      '  "credit_card": 5555555555555555,',
      '  "billing_address": "555 Debtor\'s Lane"',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
      },
      required: ['name'],
      dependentSchemas: {
        credit_card: {
          properties: {
            billing_address: { type: 'string' },
          },
          required: ['billing_address'],
        },
      },
    },
  ),
  caseWith(
    'dependentSchemas_credit_card_missing_required',
    J(
      '{',
      '  "name": "John Doe",',
      '  "credit_card": 5555555555555555',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
      },
      required: ['name'],
      dependentSchemas: {
        credit_card: {
          properties: {
            billing_address: { type: 'string' },
          },
          required: ['billing_address'],
        },
      },
    },
  ),
  caseWith(
    'dependentSchemas_credit_card_not_triggered',
    J(
      '{',
      '  "name": "John Doe",',
      '  "billing_address": "555 Debtor\'s Lane"',
      '}',
    ),
    {
      type: 'object',
      properties: {
        name: { type: 'string' },
        credit_card: { type: 'number' },
      },
      required: ['name'],
      dependentSchemas: {
        credit_card: {
          properties: {
            billing_address: { type: 'string' },
          },
          required: ['billing_address'],
        },
      },
    },
  ),
  caseWith(
    'dependentSchemas_array_value_ignored',
    '{"a": 1}',
    {
      type: 'object',
      dependentSchemas: {
        a: ['b'],
      },
    },
  ),
  caseWith(
    'dependentSchemas_boolean_value_ignored',
    '{"a": 1}',
    {
      type: 'object',
      dependentSchemas: {
        a: false,
      },
    },
  ),
  caseWith(
    'dependencies_boolean_false_rejects_when_present',
    '{"a": 1}',
    {
      type: 'object',
      dependencies: {
        a: false,
      },
    },
  ),
  caseWith(
    'dependencies_boolean_false_not_triggered',
    '{}',
    {
      type: 'object',
      dependencies: {
        a: false,
      },
    },
  ),
  caseWith(
    'dependencies_boolean_true_accepts',
    '{"a": 1}',
    {
      type: 'object',
      dependencies: {
        a: true,
      },
    },
  ),
  caseWith(
    'dependencies_mixed_array_and_schema_reported_in_key_order',
    '{"a": 1, "b": 2}',
    {
      type: 'object',
      dependencies: {
        a: ['c'],
        b: {
          required: ['c'],
        },
      },
    },
  ),
  caseWith(
    'dependencies_schema_merges_processed_properties_and_validates',
    '{"a": 1, "b": "x"}',
    {
      type: 'object',
      dependencies: {
        a: {
          properties: {
            b: { type: 'number' },
            c: { type: 'string' },
          },
        },
      },
    },
  ),
  // `_validatePropertyDependencies` also feeds the `ValidationResult` match
  // metrics (`propertiesValueMatches++` for a present required property;
  // `mergePropertyMatch` for a schema dependency), which `testAlternatives`
  // uses to pick the best anyOf branch (jsonParser.js:208-223, 368-416).
  // Branch A comes first so a tie would report "Missing property \"d\".";
  // the dependency bump makes the second branch strictly better and reports
  // "Missing property \"c\"" instead.
  caseWith(
    'anyOf_dependentRequired_satisfied_bump_selects_best_branch',
    '{"a": 1, "b": 2}',
    {
      anyOf: [
        {
          properties: { a: { type: 'number' } },
          required: ['d'],
        },
        {
          properties: { a: { type: 'number' } },
          dependentRequired: {
            a: ['b'],
          },
          required: ['c'],
        },
      ],
    },
  ),
  caseWith(
    'anyOf_dependency_schema_match_bump_selects_best_branch',
    '{"a": 1, "b": 2}',
    {
      anyOf: [
        {
          properties: { a: { type: 'number' } },
          required: ['d'],
        },
        {
          properties: { a: { type: 'number' } },
          dependencies: {
            a: {
              properties: { b: { type: 'number' } },
            },
          },
          required: ['c'],
        },
      ],
    },
  ),

  // --- contains / minContains / maxContains --------------------------------
  // Upstream `_validateArrayNode` (jsonParser.js:691-723): every item is
  // validated against `contains` with a no-op collector and problem-free
  // items count; an empty count reports the default message unless a numeric
  // `minContains` is present; numeric `minContains`/`maxContains` compare
  // against the count. Message text keeps upstream's "contraint" typo.
  caseWith('contains_item_present', '[1, 2, 3]', {
    type: 'array',
    contains: { type: 'number', const: 3 },
  }),
  caseWith('contains_item_absent', '[1, 2, 5]', {
    type: 'array',
    contains: { type: 'number', const: 3 },
  }),
  caseWith('contains_nested_object_match', '[{"a": 1}, {"a": "x"}]', {
    type: 'array',
    contains: {
      type: 'object',
      properties: { a: { type: 'string' } },
      required: ['a'],
    },
  }),
  caseWith('contains_boolean_true_accepts', '[1, "a"]', {
    type: 'array',
    contains: true,
  }),
  caseWith('contains_boolean_true_empty_array', '[]', {
    type: 'array',
    contains: true,
  }),
  caseWith('contains_boolean_false_rejects', '[1]', {
    type: 'array',
    contains: false,
  }),
  caseWith('contains_boolean_false_empty_array', '[]', {
    type: 'array',
    contains: false,
  }),
  caseWith('minContains_maxContains_valid', '["1", 2, 3]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1,
    maxContains: 3,
  }),
  caseWith('minContains_too_few', '[1, 2, 3]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1,
    maxContains: 3,
  }),
  caseWith('minContains_three_valid', '["1", "2", "3", 4]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1,
    maxContains: 3,
  }),
  caseWith('maxContains_too_many', '["1", "2", "3", "4"]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1,
    maxContains: 3,
  }),
  caseWith('minContains_zero_suppresses_default', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 0,
    maxContains: 1,
  }),
  caseWith('minContains_zero_one_match', '[1, "1"]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 0,
    maxContains: 1,
  }),
  caseWith('maxContains_zero_one_match', '["1"]', {
    type: 'array',
    contains: { type: 'string' },
    maxContains: 0,
  }),
  caseWith('minContains_zero_two_matches_exceed_max', '[1, "1", "2"]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 0,
    maxContains: 1,
  }),
  caseWith('maxContains_only_without_minContains_no_match', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    maxContains: 1,
  }),
  caseWith('minContains_absent_no_match_reports_too_few', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1,
  }),
  caseWith('minContains_fractional_message', '["a", 1]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 1.5,
  }),
  caseWith('contains_too_few_and_too_many_order', '["a", "b"]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 3,
    maxContains: 1,
  }),
  caseWith('contains_errorMessage_override_too_few', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: 2,
    errorMessage: 'Custom contains failure.',
  }),
  caseWith('contains_errorMessage_override_max', '["a", "b"]', {
    type: 'array',
    contains: { type: 'string' },
    maxContains: 1,
    errorMessage: 'Custom contains failure.',
  }),
  caseWith('contains_errorMessage_override_default', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    errorMessage: 'Custom contains failure.',
  }),
  caseWith('minContains_without_contains_ignored', '[1]', {
    minContains: 2,
    maxContains: 0,
  }),
  caseWith('contains_nonNumeric_minContains_uses_default', '[1]', {
    type: 'array',
    contains: { type: 'string' },
    minContains: '2',
  }),
  caseWith(
    'contains_ref_schema',
    '["a", 1]',
    {
      $defs: { nonNegative: { type: 'number', minimum: 0 } },
      type: 'array',
      contains: { $ref: '#/$defs/nonNegative' },
    },
  ),
  caseWith(
    'contains_ref_schema_no_match',
    '["a", -1]',
    {
      $defs: { nonNegative: { type: 'number', minimum: 0 } },
      type: 'array',
      contains: { $ref: '#/$defs/nonNegative' },
    },
  ),
  caseWith('contains_true_marks_all_items_2020_12', '[1, 2]', {
    contains: true,
    unevaluatedItems: false,
  }),
  caseWith(
    'contains_marks_matching_items_2020_12_unevaluated',
    '["a", 1]',
    {
      contains: { type: 'string' },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_no_matches_2020_12_unevaluated_reports_both',
    '[1]',
    {
      contains: { type: 'string' },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_in_allOf_marks_processed_2020_12',
    '[1, "a"]',
    {
      allOf: [{ contains: { type: 'number' } }],
      unevaluatedItems: false,
    },
  ),
  // The same shape under draft 2019-09: `contains` does not mark processed
  // items (jsonParser.js:700), so all three strings are unevaluated for
  // `unevaluatedItems` even though contains matches them.
  caseWith(
    'contains_draft2019_items_unevaluated_third_item',
    '["Hello", "Hello", "1"]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      type: 'array',
      items: [{ type: 'string' }, { type: 'string' }],
      contains: { type: 'string', minLength: 3 },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_draft2019_items_unevaluated_all_match_still_error',
    '["Hello", "Hello", "Hello"]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      type: 'array',
      items: [{ type: 'string' }, { type: 'string' }],
      contains: { type: 'string', minLength: 3 },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_draft2020_prefixItems_unevaluated_third_item',
    '["Hello", "Hello", "1"]',
    {
      $schema: 'https://json-schema.org/draft/2020-12/schema',
      type: 'array',
      prefixItems: [{ type: 'string' }, { type: 'string' }],
      contains: { type: 'string', minLength: 3 },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_draft2020_prefixItems_unevaluated_all_match_ok',
    '["Hello", "Hello", "Hello"]',
    {
      $schema: 'https://json-schema.org/draft/2020-12/schema',
      type: 'array',
      prefixItems: [{ type: 'string' }, { type: 'string' }],
      contains: { type: 'string', minLength: 3 },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_draft2020_prefixItems_unevaluated_later_match_ok',
    '["Hello", "Hello", "1", "Hello"]',
    {
      $schema: 'https://json-schema.org/draft/2020-12/schema',
      type: 'array',
      prefixItems: [{ type: 'string' }, { type: 'string' }],
      contains: { type: 'string', minLength: 3 },
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'contains_unevaluatedItems_nested_property_array',
    '{"tags": ["a", 1]}',
    {
      properties: {
        tags: {
          type: 'array',
          contains: { type: 'string' },
          unevaluatedItems: false,
        },
      },
    },
  ),

  // --- unevaluatedItems -----------------------------------------------------
  // Upstream `_validateArrayNode` (jsonParser.js:724-743): items not in
  // `processedProperties` are rejected (false) or validated against the
  // schema (other values, including true); every item then marks processed and
  // bumps `propertiesValueMatches` for anyOf/oneOf branch metrics.
  caseWith(
    'unevaluatedItems_draft2019_items_array_ok',
    '[1, true]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      type: 'array',
      items: [{ type: 'integer' }, { type: 'boolean' }],
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'unevaluatedItems_draft2019_items_array_extra',
    '[1, true, "string", 42]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      type: 'array',
      items: [{ type: 'integer' }, { type: 'boolean' }],
      unevaluatedItems: false,
    },
  ),
  caseWith('unevaluatedItems_false_no_items_schema', '[1, 2]', {
    unevaluatedItems: false,
  }),
  caseWith('unevaluatedItems_true_accepts_all', '[1, "a"]', {
    unevaluatedItems: true,
  }),
  caseWith('unevaluatedItems_false_prefixItems_processed', '[1, "a", true]', {
    prefixItems: [{ type: 'integer' }, { type: 'string' }],
    unevaluatedItems: false,
  }),
  caseWith(
    'unevaluatedItems_schema_validates_remaining',
    '[1, "a", 2]',
    {
      prefixItems: [{ type: 'integer' }],
      unevaluatedItems: { type: 'string' },
    },
  ),
  caseWith(
    'unevaluatedItems_schema_validates_remaining_all_ok',
    '[1, "a", "b"]',
    {
      prefixItems: [{ type: 'integer' }],
      unevaluatedItems: { type: 'string' },
    },
  ),
  caseWith('unevaluatedItems_items_schema_marks_even_invalid', '[1, "a"]', {
    type: 'array',
    items: { type: 'number' },
    unevaluatedItems: false,
  }),
  caseWith(
    'unevaluatedItems_draft7_additionalItems_false_marks_processed',
    '[1, "a"]',
    {
      $schema: 'http://json-schema.org/draft-07/schema#',
      items: [{ type: 'integer' }],
      additionalItems: false,
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'unevaluatedItems_anyOf_best_branch_draft2019_two',
    '[1, 1]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      anyOf: [
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'integer' }],
        },
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'boolean' }, { type: 'boolean' }],
        },
      ],
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'unevaluatedItems_anyOf_best_branch_draft2019_bools',
    '[1, true, true]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      anyOf: [
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'integer' }],
        },
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'boolean' }, { type: 'boolean' }],
        },
      ],
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'unevaluatedItems_anyOf_best_branch_draft2019_extra',
    '[1, true, true, true, "Hello"]',
    {
      $schema: 'https://json-schema.org/draft/2019-09/schema',
      anyOf: [
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'integer' }],
        },
        {
          type: 'array',
          items: [{ type: 'integer' }, { type: 'boolean' }, { type: 'boolean' }],
        },
      ],
      unevaluatedItems: false,
    },
  ),
  caseWith(
    'unevaluatedItems_ref_schema',
    '[1, "a", 2]',
    {
      $defs: { rest: { type: 'string' } },
      prefixItems: [{ type: 'integer' }],
      unevaluatedItems: { $ref: '#/$defs/rest' },
    },
  ),

  // --- unevaluatedProperties ------------------------------------------------
  // Upstream `_validateObjectNode` (jsonParser.js:885-909): only properties
  // left in `unprocessedProperties` and absent from
  // `validationResult.processedProperties` (fed by properties,
  // patternProperties, additionalProperties, allOf, the selected anyOf/oneOf
  // branch, if, and schema dependencies) are considered. `false` rejects the
  // key; `true` accepts silently; other values validate the value.
  caseWith('unevaluatedProperties_false_known_only', '{"prop1": 42}', {
    properties: { prop1: { type: 'number' } },
    unevaluatedProperties: false,
  }),
  caseWith(
    'unevaluatedProperties_false_extra_key',
    '{"prop1": 42, "prop2": true}',
    {
      properties: { prop1: { type: 'number' } },
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_schema_validates_extra_value',
    '{"prop1": true, "prop2": true}',
    {
      properties: { prop1: { type: 'number' } },
      unevaluatedProperties: { type: 'number' },
    },
  ),
  caseWith(
    'unevaluatedProperties_schema_valid_extra_value',
    '{"prop1": true, "prop2": 3}',
    {
      properties: { prop1: { type: 'number' } },
      unevaluatedProperties: { type: 'number' },
    },
  ),
  caseWith(
    'unevaluatedProperties_allOf_marks_processed_ok',
    '{"prop1": 23, "prop2": 42}',
    {
      allOf: [
        { properties: { prop1: { type: 'number' } } },
        { properties: { prop2: { type: 'number' } } },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_allOf_marks_processed_extra',
    '{"prop3": true}',
    {
      allOf: [
        { properties: { prop1: { type: 'number' } } },
        { properties: { prop2: { type: 'number' } } },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_anyOf_merges_valid_branches',
    '{"prop1": 12, "prop2": 23, "x": true, "y": 23}',
    {
      anyOf: [
        {
          properties: { prop1: { type: 'number' } },
          patternProperties: { '^x': { type: 'boolean' } },
        },
        { properties: { prop2: { type: 'number' } } },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_oneOf_additionalProperties_processed',
    '{"prop1": 12, "prop3": true}',
    {
      oneOf: [
        {
          properties: { prop1: { type: 'number' } },
          additionalProperties: { type: 'boolean' },
        },
        {
          properties: { prop2: { type: 'number' } },
          required: ['prop2'],
        },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_oneOf_vehicle_ok',
    '{"pontoons": 1}',
    {
      title: 'Vehicle',
      type: 'object',
      oneOf: [
        {
          title: 'Car',
          required: ['wheels', 'headlights'],
          properties: { wheels: {}, headlights: {} },
        },
        {
          title: 'Boat',
          required: ['pontoons'],
          properties: { pontoons: {} },
        },
        {
          title: 'Plane',
          required: ['wings'],
          properties: { wings: {} },
        },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_oneOf_vehicle_extra',
    '{"pontoons": 1, "wheels": 2}',
    {
      title: 'Vehicle',
      type: 'object',
      oneOf: [
        {
          title: 'Car',
          required: ['wheels', 'headlights'],
          properties: { wheels: {}, headlights: {} },
        },
        {
          title: 'Boat',
          required: ['pontoons'],
          properties: { pontoons: {} },
        },
        {
          title: 'Plane',
          required: ['wings'],
          properties: { wings: {} },
        },
      ],
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_if_then_processed',
    '{"prop1": 12, "prop2": true}',
    {
      if: {
        properties: { prop1: { type: 'number' } },
      },
      then: {
        required: ['prop2'],
        properties: { prop2: { type: 'boolean' } },
      },
      else: {
        required: ['prop3'],
        properties: { prop3: { type: 'boolean' } },
      },
      unevaluatedProperties: false,
    },
  ),
  // `if` merges its processed properties unconditionally, even when the
  // condition fails; the failing `if` problems themselves are discarded and
  // only the `else` branch is validated.
  caseWith(
    'unevaluatedProperties_if_failed_processed_and_else_ok',
    '{"prop1": "oops", "prop3": true}',
    {
      if: {
        properties: { prop1: { type: 'number' } },
      },
      then: {
        required: ['prop2'],
        properties: { prop2: { type: 'boolean' } },
      },
      else: {
        required: ['prop3'],
        properties: { prop3: { type: 'boolean' } },
      },
      unevaluatedProperties: false,
    },
  ),
  caseWith('unevaluatedProperties_true_accepts', '{"a": 1}', {
    unevaluatedProperties: true,
  }),
  caseWith('unevaluatedProperties_false_empty_object', '{}', {
    unevaluatedProperties: false,
  }),
  caseWith(
    'unevaluatedProperties_errorMessage_override',
    '{"a": 1}',
    {
      unevaluatedProperties: false,
      errorMessage: 'No extras allowed.',
    },
  ),
  caseWith(
    'unevaluatedProperties_schema_nested_object',
    '{"a": {"x": 1, "y": 2}}',
    {
      properties: {
        a: {
          properties: { x: { type: 'number' } },
          unevaluatedProperties: false,
        },
      },
    },
  ),
  caseWith(
    'unevaluatedProperties_ref_schema',
    '{"a": 1, "b": 2}',
    {
      $defs: { str: { type: 'string' } },
      properties: { a: { type: 'number' } },
      unevaluatedProperties: { $ref: '#/$defs/str' },
    },
  ),
  caseWith(
    'unevaluatedProperties_patternProperties_processed',
    '{"a": 1, "x1": "s", "z": 2}',
    {
      patternProperties: { '^x': { type: 'string' } },
      unevaluatedProperties: false,
    },
  ),
  // Upstream's schema-dependency branch merges through `mergePropertyMatch`,
  // which does NOT copy `processedProperties` (jsonParser.js:208-223); so the
  // keys the dependency validated are still unevaluated at the root.
  caseWith(
    'unevaluatedProperties_dependency_schema_does_not_mark_processed',
    '{"a": 1, "b": "x"}',
    {
      dependencies: {
        a: { properties: { b: { type: 'string' } } },
      },
      unevaluatedProperties: false,
    },
  ),
  caseWith(
    'unevaluatedProperties_required_does_not_mark_processed',
    '{"a": 1}',
    {
      required: ['a'],
      unevaluatedProperties: false,
    },
  ),
  // `properties` marks the key processed before rejecting it, so
  // `unevaluatedProperties: false` does not report the same key twice.
  caseWith(
    'unevaluatedProperties_properties_false_not_double_reported',
    '{"a": 1}',
    {
      properties: { a: false },
      unevaluatedProperties: false,
    },
  ),
  // `additionalProperties: true` still marks every remaining key processed
  // (propertyProcessed runs before the boolean check).
  caseWith(
    'unevaluatedProperties_additionalProperties_true_marks_processed',
    '{"a": 1}',
    {
      additionalProperties: true,
      unevaluatedProperties: false,
    },
  ),
  // Match metrics: `unevaluatedItems` increments `propertiesValueMatches` once
  // per item, so with both oneOf branches invalid the second branch wins the
  // ValidationResult comparison (jsonParser.js:740-741).
  caseWith(
    'oneOf_unevaluatedItems_value_matches_selects_branch',
    '["x"]',
    {
      oneOf: [
        {
          type: 'array',
          items: { type: 'number', errorMessage: 'branch A error' },
        },
        {
          type: 'array',
          unevaluatedItems: { type: 'number', errorMessage: 'branch B error' },
        },
      ],
    },
  ),
  // Match metrics: properties validated through an `unevaluatedProperties`
  // schema go through `mergePropertyMatch` (`propertiesMatches++`), so the
  // branch with two such merges wins over the one that only has `false`.
  caseWith(
    'anyOf_unevaluatedProperties_properties_matches_selects_branch',
    '{"a": "x", "b": 1}',
    {
      anyOf: [
        {
          properties: { a: { type: 'number' } },
          required: ['z'],
          unevaluatedProperties: false,
        },
        {
          properties: { a: { type: 'number' } },
          required: ['z'],
          unevaluatedProperties: { type: 'number' },
        },
      ],
    },
  ),

  // --- unsupported meta-schema features (code 769) -------------------------
  // Upstream `resolveSchemaContent` records `$recursiveRef` / `$dynamicRef`
  // while `resolveRefs` traverses and joins them into ONE warning (insertion
  // order of the feature Set, i.e. LIFO node traversal order). Validation
  // reports that warning at the document `$schema` value (first root property)
  // or root start with the `schemaRequest` severity before semantic problems.
  caseWith(
    'unsupported_dynamicRef_warning',
    '{"a": 1}',
    {
      type: 'object',
      properties: { a: { $dynamicRef: '#x' } },
    },
  ),
  caseWith(
    'unsupported_recursiveRef_warning',
    '{"a": 1}',
    {
      type: 'object',
      properties: { a: { $recursiveRef: '#' } },
    },
  ),
  caseWith(
    'unsupported_recursiveRef_and_dynamicRef_same_node',
    '{"a": 1}',
    {
      type: 'object',
      properties: { a: { $recursiveRef: '#', $dynamicRef: '#x' } },
    },
  ),
  // properties entries are pushed in key order and popped LIFO by upstream
  // `traverseNodes`, so `b` ($recursiveRef) is visited before `a` ($dynamicRef).
  caseWith(
    'unsupported_warning_lifo_properties_order',
    '{"a": 1, "b": 2}',
    {
      type: 'object',
      properties: {
        a: { $dynamicRef: '#x' },
        b: { $recursiveRef: '#' },
      },
    },
  ),
  // `properties` children are pushed before array children, so `anyOf` is
  // popped and visited before the root's properties subtree.
  caseWith(
    'unsupported_warning_lifo_anyOf_before_properties',
    '{"a": 1}',
    {
      type: 'object',
      properties: { a: { $dynamicRef: '#x' } },
      anyOf: [{ properties: { a: { $recursiveRef: '#' } } }],
    },
  ),
  // `$dynamicAnchor` / `$recursiveAnchor` are only recorded by `collectAnchors`,
  // which upstream runs lazily when a non-pointer anchor `$ref` needs it.
  caseWith(
    'unsupported_dynamicAnchor_only_with_anchor_ref',
    '{"a": 1}',
    {
      type: 'object',
      $anchor: 'foo',
      $dynamicAnchor: 'x',
      properties: { a: { $ref: '#foo' } },
    },
  ),
  caseWith(
    'unsupported_recursiveAnchor_elsewhere_triggered_by_anchor_ref',
    '{"a": 1}',
    {
      properties: { a: { $ref: '#foo' } },
      definitions: {
        d: { $anchor: 'foo', $recursiveAnchor: true, type: 'number' },
      },
    },
  ),
  // No anchor `$ref`: anchors are never collected, so no warning even though
  // `$recursiveAnchor` is present.
  caseWith(
    'unsupported_recursiveAnchor_without_anchor_ref_no_warning',
    '{"a": 1}',
    {
      type: 'object',
      $recursiveAnchor: true,
      properties: { a: { type: 'number' } },
    },
  ),
  // A pointer `$ref` does not call `collectAnchors`, so `$dynamicAnchor` in
  // the referenced definition is not warned about.
  caseWith(
    'unsupported_pointer_ref_does_not_collect_dynamicAnchor',
    '{"a": 1}',
    {
      $defs: { d: { $dynamicAnchor: 'foo', type: 'number' } },
      properties: { a: { $ref: '#/$defs/d' } },
    },
  ),
  caseWith(
    'unsupported_warning_at_dollar_schema_value',
    '{"$schema": "https://example.com/schema.json", "a": 1}',
    {
      type: 'object',
      properties: { a: { $dynamicRef: '#x' } },
    },
  ),
  caseWith(
    'unsupported_warning_dollar_schema_not_first_property_at_root',
    '{"a": 1, "$schema": "https://example.com/schema.json"}',
    {
      type: 'object',
      properties: { a: { $dynamicRef: '#x' } },
    },
  ),
  // Warning + semantic problem ordering, and syntax diagnostics after both.
  caseWith(
    'unsupported_warning_before_semantic_problem_and_syntax',
    '{"a": "s",}',
    {
      type: 'object',
      properties: { a: { $dynamicRef: '#x', type: 'number' } },
    },
  ),
  // The warning uses the schemaRequest severity (default warning): error
  // escalates it, ignore drops it while semantic validation still runs.
  caseWith(
    'unsupported_warning_schemaRequest_error',
    '{"a": 1}',
    { type: 'object', properties: { a: { $dynamicRef: '#x' } } },
    { options: { schemaRequest: 'error' } },
  ),
  caseWith(
    'unsupported_warning_schemaRequest_ignore',
    '{"a": "s"}',
    { type: 'object', properties: { a: { $dynamicRef: '#x', type: 'number' } } },
    { options: { schemaRequest: 'ignore' } },
  ),
  // schemaValidation: ignore skips the warnings loop too (`else if
  // (schemaValidation)` in upstream jsonValidation.js).
  caseWith(
    'unsupported_warning_schemaValidation_ignore',
    '{"a": "s"}',
    { type: 'object', properties: { a: { $dynamicRef: '#x', type: 'number' } } },
    { options: { schemaValidation: 'ignore' } },
  ),
  // Resolve errors take precedence over warnings: the warning is not reported
  // (and semantic validation is skipped).
  caseWith(
    'unsupported_warning_suppressed_by_resolve_error',
    '{"a": 1}',
    { $dynamicRef: '#x', $ref: '#/definitions/missing' },
  ),
  // `$ref` to a registered external schema: upstream merges the target and
  // keeps traversing it, so its `$dynamicRef` is warned about.
  caseWith(
    'unsupported_warning_from_external_ref_schema',
    '{"a": 1}',
    null,
    {
      schemas: [
        { uri: S, fileMatch: ['*.json'], schema: { $ref: 'https://example.com/schema2.json' } },
        {
          uri: 'https://example.com/schema2.json',
          fileMatch: [],
          schema: {
            $dynamicRef: '#x',
            type: 'object',
            properties: { a: { type: 'number' } },
          },
        },
      ],
    },
  ),
  // Combined fileMatch schemas share ONE warning (the Set is per
  // `resolveSchemaContent` call over the synthetic `{allOf: [...]}` root),
  // with branches visited last-first.
  caseWith(
    'unsupported_warning_combined_fileMatch_pooled_order',
    '{"a": 1}',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: { type: 'object', properties: { a: { $recursiveRef: '#' } } },
        },
        {
          uri: 'https://example.com/schema2.json',
          fileMatch: ['*.json'],
          schema: { type: 'object', properties: { a: { $dynamicRef: '#x' } } },
        },
      ],
    },
  ),

  // --- draft-03 schemas (code 768, "not supported") ------------------------
  // `resolveSchemaContent` normalizes the schema root's own `$schema` and
  // rejects draft-03 before resolving `$ref`s, returning an empty schema with
  // only this error. Both the `#` and non-`#` draft-03 ids are normalized to
  // the same value; semantic validation is skipped.
  caseWith(
    'draft03_error_without_hash',
    '{"a": 1}',
    { $schema: 'http://json-schema.org/draft-03/schema', type: 'string' },
  ),
  caseWith(
    'draft03_error_with_hash',
    '{"a": 1}',
    {
      $schema: 'http://json-schema.org/draft-03/schema#',
      required: ['x'],
    },
  ),
  caseWith(
    'draft03_error_at_dollar_schema_value',
    '{"$schema": "https://example.com/schema.json", "a": 1}',
    {
      $schema: 'http://json-schema.org/draft-03/schema#',
      type: 'object',
    },
  ),
  caseWith(
    'draft03_error_schemaRequest_error',
    '{"a": 1}',
    { $schema: 'http://json-schema.org/draft-03/schema', type: 'string' },
    { options: { schemaRequest: 'error' } },
  ),
  caseWith(
    'draft03_error_schemaRequest_ignore',
    '{"a": 1}',
    { $schema: 'http://json-schema.org/draft-03/schema', type: 'string' },
    { options: { schemaRequest: 'ignore' } },
  ),
  // The draft-03 early return happens before ref resolution: a broken `$ref`
  // does not replace the draft-03 error.
  caseWith(
    'draft03_error_skips_ref_resolution_errors',
    '{"a": 1}',
    {
      $schema: 'http://json-schema.org/draft-03/schema#',
      $ref: '#/definitions/missing',
    },
  ),
  // Unlike a single root, a draft-03 branch of a combined `fileMatch`
  // resolution is NOT rejected: upstream only checks the synthetic
  // `{allOf: [...]}` root's own `$schema`. The other branch still validates.
  caseWith(
    'draft03_branch_in_combined_fileMatch_not_rejected',
    '{"a": 1}',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: { $schema: 'http://json-schema.org/draft-03/schema#', type: 'object' },
        },
        {
          uri: 'https://example.com/schema2.json',
          fileMatch: ['*.json'],
          schema: { type: 'object', properties: { a: { type: 'number' } } },
        },
      ],
    },
  ),
  caseWith(
    'draft03_branch_in_combined_fileMatch_other_branch_validates',
    '{"a": "s"}',
    null,
    {
      schemas: [
        {
          uri: S,
          fileMatch: ['*.json'],
          schema: { $schema: 'http://json-schema.org/draft-03/schema#', type: 'object' },
        },
        {
          uri: 'https://example.com/schema2.json',
          fileMatch: ['*.json'],
          schema: { type: 'object', properties: { a: { type: 'number' } } },
        },
      ],
    },
  ),
  // Draft-03 reached through an external `$ref` is merged into the node
  // without `resolveSchemaContent` ever seeing it as a root, so it is not
  // rejected (the merged `type` still validates the document).
  caseWith(
    'draft03_external_ref_schema_not_rejected',
    '{"a": 1}',
    null,
    {
      schemas: [
        { uri: S, fileMatch: ['*.json'], schema: { $ref: 'https://example.com/schema2.json' } },
        {
          uri: 'https://example.com/schema2.json',
          fileMatch: [],
          schema: {
            $schema: 'http://json-schema.org/draft-03/schema#',
            type: 'string',
          },
        },
      ],
    },
  ),
];

// ---------------------------------------------------------------------------
// Capture.
// ---------------------------------------------------------------------------

async function captureCase(fixture) {
  const options = fixture.options;
  const settings = {
    validate: options.validate,
    allowComments: options.allowComments,
    schemas: JSON.parse(JSON.stringify(fixture.schemas)),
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
  const service = ls.getLanguageService({
    clientCapabilities: ls.ClientCapabilities.LATEST,
  });
  service.configure(settings);
  const doc = TextDocument.create(
    fixture.uri,
    fixture.languageId,
    1,
    fixture.text,
  );
  const jsonDoc = service.parseJSONDocument(doc);
  const diagnostics = await service.doValidation(doc, jsonDoc, settings);
  return {
    ...fixture,
    diagnostics: diagnostics.map((d) => ({
      range: rangeFromLsp(d.range),
      severity: severityName(d.severity),
      message: d.message,
      code: typeof d.code === 'number' ? d.code : 0,
      source: d.source ?? null,
    })),
  };
}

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

const cases = [];
for (const fixture of fixtures) {
  cases.push(await captureCase(fixture));
}

const reference = {
  meta: {
    schema: 'monaco-json-schema-validation-reference/v1',
    capturedWith:
      'vscode-json-languageservice@5.3.11 (from monaco-editor node_modules)',
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    jsonLanguageServiceVersion: require('vscode-json-languageservice/package.json')
      .version,
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
    captureScript:
      'test/monaco/languages/json/tools/capture_schema_validation.mjs',
    notes: [
      'Each case is validated with a fresh vscode-json-languageservice instance for the recorded json languageId, document uri, diagnostics options and json.schemas associations (deep-cloned per case because upstream mutates schemas while resolving $refs).',
      'No schema request service is configured (matching the Monaco JSON worker / VS Code server without network loading), so unloadable schemas report "No schema request service available" with code 768.',
      'Diagnostics keep upstream numeric code (0 when upstream omitted it), message, severity (error/warning) and source (null when upstream omitted it); schema-derived diagnostics have no source upstream.',
      'Default schema severity is warning (schemaValidation/schemaRequest unset); schemaRequest/schemaValidation severity levels map error->error, warning->warning, ignore->suppressed.',
      'Deprecated/deprecationMessage diagnostics are always warnings with code 2.',
      'The schema root $schema draft id selects draft-07 array-form items vs the default 2020-12 prefixItems/items behavior, matching JSONDocument.validate getSchemaDraft.',
      'String format validation covers the vscode-json-languageservice 5.3.11 jsonParser.js formats table (color-hex, date-time, date, time, email, hostname, ipv4, ipv6) plus the special-cased uri/uri-reference grammar check; other format names (color, duration, ...) are ignored and uri/uri-reference accept whitespace and backslashes in 5.3.11.',
      'Unsupported meta-schema features ($recursiveRef, $dynamicRef, and $recursiveAnchor/$dynamicAnchor when an anchor $ref triggers collectAnchors) produce ONE code 769 warning per resolved schema with message "The schema uses meta-schema features (...) that are not yet supported by the validator.", at the document $schema value (first root property) or root start, using the schemaRequest severity; semantic validation still runs. Combined fileMatch branches pool their features into one warning in LIFO branch order.',
      'A resolved schema root whose own $schema normalizes to http://json-schema.org/draft-03/schema produces the code 768 error "Draft-03 schemas are not supported." before any $ref resolution and skips semantic validation; a draft-03 branch of a combined fileMatch resolution or a draft-03 schema reached via an external $ref is NOT rejected (upstream only checks the resolved root/synthetic combined root).',
    ],
  },
  cases,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
console.log(`wrote ${cases.length} cases to ${outFile}`);
