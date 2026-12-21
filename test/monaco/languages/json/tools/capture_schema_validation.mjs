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
//   minItems, maxItems, uniqueItems, minimum/maximum/exclusive*,
//   multipleOf, minLength/maxLength/pattern, allOf, anyOf, oneOf, not,
//   if/then/else;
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
    ],
  },
  cases,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
console.log(`wrote ${cases.length} cases to ${outFile}`);
