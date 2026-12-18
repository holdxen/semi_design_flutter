#!/usr/bin/env node
// Captures canonical upstream JSON/JSONC completion and hover behavior for the
// Dart JSON language core tests.
//
// Upstream: monaco-editor 0.57.0 (`src/languages/features/json`) drives
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` from the Monaco
// checkout's `node_modules`. This script calls that implementation directly
// (the same package the JSON worker uses) and writes the observed results to
// `../reference/upstream_json_completion_hover_reference.json`.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_completion_hover.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_completion_hover.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Fixtures write a `|` marker for the
// cursor; `text` and 1-based `position` are stored in the reference without the
// marker. All coordinates in the reference are 1-based (Monaco/Flutter
// convention); upstream LSP coordinates are 0-based and shifted by +1.
//
// Notes on the captured shape:
//   * Marks are normalized to `{kind, value}` (`plaintext` for plain strings)
//     or `null` when upstream left documentation undefined.
//   * `labelDetails`, `sortText`, `detail`, `filterText` are captured when set.
//   * `command` is captured verbatim (upstream uses it for triggerSuggest).
//   * `insertTextFormat` is `snippet` when upstream sent InsertTextFormat.Snippet.
//   * Hover contents are normalized the same way as completion documentation.
//
// Residual completion sections (`defaultSnippets`, `resolve`,
// `commitCharacters`) are captured into a separate versioned reference file
// (`../reference/upstream_json_completion_residual_reference.json`) so the
// established `.../v1` reference stays byte-identical. The commit-character
// section also records the upstream source definitions that are present in
// `jsonCompletion.js` but unreachable (the module hardcodes
// `supportsCommitCharacters = false`), because the package never emits
// `commitCharacters` in its completion results.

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
  'upstream_json_completion_hover_reference.json',
);
const residualOutFile = path.join(
  here,
  '..',
  'reference',
  'upstream_json_completion_residual_reference.json',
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
// Fixture schemas.
// ---------------------------------------------------------------------------
const demoSchema = {
  type: 'object',
  title: 'Demo config',
  description: 'A demo schema',
  properties: {
    name: {
      type: 'string',
      description: 'The name',
      default: 'demo',
    },
    age: {
      type: 'integer',
      description: 'Age in years',
      default: 30,
    },
    role: {
      type: 'string',
      description: 'Role',
      enum: ['admin', 'user'],
      enumDescriptions: ['Administrator', 'Regular user'],
    },
    tier: {
      type: 'string',
      enum: ['free', 'pro'],
      markdownEnumDescriptions: ['**Free** tier', '**Pro** tier'],
    },
    kind: {
      type: 'string',
      const: 'fixed',
      description: 'Fixed kind',
    },
    active: {
      type: 'boolean',
      description: 'Is active',
    },
    nil: {
      type: 'null',
      description: 'Nothing',
    },
    ratio: {
      type: 'number',
    },
    aliases: {
      type: 'string',
      default: 'main',
      examples: ['a', 'b'],
    },
    tags: {
      type: 'array',
      description: 'Tags',
      uniqueItems: true,
      items: {
        type: 'string',
        enum: ['red', 'green'],
        enumDescriptions: ['Red color', 'Green color'],
      },
    },
    meta: {
      type: 'object',
      description: 'Meta',
      properties: {
        x: { type: 'number', description: 'X coord' },
        y: { type: 'number', default: 0 },
      },
      required: ['x'],
    },
    pick: {
      description: 'Pick one',
      enum: [{ a: 1 }, [1, 2], 'str', 42, true, null],
    },
    dyn: {
      type: 'object',
      properties: {
        fixed: { type: 'string' },
      },
      patternProperties: {
        '^x-': { type: 'boolean' },
        '^n': { type: 'number', default: 7 },
      },
      additionalProperties: { type: 'string', enum: ['auto'] },
    },
    markdown: {
      type: 'string',
      markdownDescription: 'Use **markdown** here',
    },
    color: {
      type: 'string',
      format: 'color',
      description: 'A color',
    },
    hidden: {
      type: 'string',
      doNotSuggest: true,
    },
    old: {
      type: 'string',
      deprecationMessage: 'Use name instead',
    },
  },
  required: ['name', 'age'],
  propertyNames: {
    enum: [
      'name',
      'age',
      'role',
      'tier',
      'kind',
      'active',
      'nil',
      'ratio',
      'aliases',
      'tags',
      'meta',
      'pick',
      'dyn',
      'markdown',
      'color',
      'extra',
    ],
  },
};

const arraySchema = {
  type: 'object',
  title: 'Array config',
  description: 'Array demo',
  properties: {
    items: {
      type: 'array',
      description: 'Items',
      items: {
        type: 'object',
        properties: {
          id: { type: 'integer', description: 'Item id' },
          label: {
            type: 'string',
            description: 'Item label',
            default: 'x',
          },
        },
        required: ['id'],
        additionalProperties: false,
      },
    },
    pair: {
      type: 'array',
      description: 'Pair',
      prefixItems: [
        { type: 'string', description: 'First' },
        { type: 'boolean', description: 'Second' },
      ],
      items: { type: 'number' },
    },
    matrix: {
      type: 'array',
      items: {
        type: 'array',
        items: {
          type: 'string',
          enum: ['a', 'b'],
          enumDescriptions: ['A item', 'B item'],
        },
      },
    },
  },
};

const arrayFormItemsSchema = {
  type: 'object',
  properties: {
    tuple: {
      type: 'array',
      items: [
        { type: 'string', description: 'First item', default: 'one' },
        { type: 'boolean', description: 'Second item' },
      ],
    },
  },
};

const requiredOnlySchema = {
  type: 'object',
  properties: {
    present: { type: 'string' },
  },
  required: ['present', 'missing'],
};

const demoAssoc = [
  {
    uri: 'http://example.com/schema.json',
    fileMatch: ['*.json'],
    schema: demoSchema,
  },
];
const arrayAssoc = [
  {
    uri: 'http://example.com/array-schema.json',
    fileMatch: ['*.json'],
    schema: arraySchema,
  },
];
const arrayFormAssoc = [
  {
    uri: 'http://example.com/array-form-schema.json',
    fileMatch: ['*.json'],
    schema: arrayFormItemsSchema,
  },
];
const requiredOnlyAssoc = [
  {
    uri: 'http://example.com/required-only-schema.json',
    fileMatch: ['*.json'],
    schema: requiredOnlySchema,
  },
];

// ---------------------------------------------------------------------------
// Completion fixtures.
// ---------------------------------------------------------------------------

// Schema-less completion: `{a|}` (unquoted word), comments, similar objects,
// similar values, arrays and empty documents.
const completionFixtures = [
  // ---- no schema ----------------------------------------------------------
  {
    name: 'no_schema_empty_document',
    raw: '|',
  },
  {
    name: 'no_schema_empty_object_key',
    raw: '{|}',
  },
  {
    name: 'no_schema_object_key_typed',
    raw: J('{', '  "na|"', '}'),
  },
  {
    name: 'no_schema_object_key_after_existing',
    raw: J('{', '  "a": 1,', '  "|"', '}'),
  },
  {
    name: 'no_schema_nested_object_key',
    raw: J('{', '  "a": {', '    "|"', '  }', '}'),
  },
  {
    name: 'no_schema_similar_object_in_array_key',
    raw: '[{"x": 1, "y": 2}, {"|"}]',
  },
  {
    name: 'no_schema_similar_object_same_key',
    raw: '{"a": {"x": 1}, "b": {"|"}}',
  },
  {
    name: 'no_schema_similar_value_in_array',
    raw: '[{"x": 1}, {"x": |}]',
  },
  {
    name: 'no_schema_similar_bool_complement_in_array',
    raw: '[true, |]',
  },
  {
    name: 'no_schema_similar_bool_in_array',
    raw: '[true, false, |]',
  },
  {
    name: 'no_schema_similar_bool_same_key',
    raw: '{"a": true, "b": {"a": |}}',
  },
  {
    name: 'no_schema_string_in_array',
    raw: '["x", "|"]',
  },
  {
    name: 'no_schema_value_after_colon',
    raw: '{"a": |}',
  },
  {
    name: 'no_schema_value_after_colon_newline',
    raw: J('{', '  "a": |', '}'),
  },
  {
    name: 'no_schema_whitespace_after_comma',
    raw: J('{', '  "a": 1,', '  |', '}'),
  },
  {
    name: 'no_schema_after_root_object',
    raw: '{"a": 1}|',
  },
  {
    name: 'no_schema_in_line_comment',
    raw: J('{', '  // com|ment', '  "a": 1', '}'),
  },
  {
    name: 'no_schema_in_block_comment',
    raw: J('{', '  /* com|ment */', '  "a": 1', '}'),
  },
  {
    name: 'no_schema_jsonc_comment_after_comma',
    raw: J('{', '  "a": 1, // com|ment', '  "b": 2', '}'),
  },
  {
    name: 'no_schema_syntax_error_double_comma',
    raw: J('{', '  "a": 1,,', '  "|"', '}'),
  },
  {
    name: 'no_schema_syntax_error_missing_value',
    raw: J('{', '  "a": |,', '  "b": 2', '}'),
  },
  {
    name: 'no_schema_unquoted_property_word',
    raw: '{a|}',
  },
  {
    name: 'no_schema_empty_array',
    raw: '[|]',
  },
  {
    name: 'no_schema_array_element_position',
    raw: '[1, |]',
  },
  {
    name: 'no_schema_value_string_with_prefix',
    raw: '{"a": "he|"}',
  },
  {
    name: 'no_schema_key_with_colon_typed',
    raw: '{"na|me": }',
  },
  {
    name: 'no_schema_string_in_object_value',
    raw: '{"a": "|"}',
  },
  // ---- schema -------------------------------------------------------------
  {
    name: 'schema_empty_object_key',
    raw: J('{', '  "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_prefix',
    raw: J('{', '  "na|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_existing_key_filtered',
    raw: J('{', '  "name": "x",', '  "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_existing_required_key_filtered',
    raw: J('{', '  "name": "x",', '  "age": 3,', '  "|"', '}'),
    schemas: demoAssoc,
    schemasLabel: 'demoAssoc',
  },
  {
    name: 'schema_nested_meta_key',
    raw: J('{', '  "meta": {', '    "|"', '  }', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_nested_meta_existing_key',
    raw: J('{', '  "meta": {"x": 1, |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_nested_dyn_key',
    raw: J('{', '  "dyn": {', '    "|"', '  }', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_default',
    raw: J('{', '  "age": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_default_examples',
    raw: J('{', '  "aliases": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_enum',
    raw: J('{', '  "role": "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_enum_markdown',
    raw: J('{', '  "tier": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_const',
    raw: J('{', '  "kind": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_boolean',
    raw: J('{', '  "active": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_boolean_in_string',
    raw: '{"active": "|"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_null',
    raw: J('{', '  "nil": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_null_in_string',
    raw: '{"nil": "|"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_number_no_suggestions',
    raw: J('{', '  "ratio": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_array_filler',
    raw: J('{', '  "tags": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_object_filler',
    raw: J('{', '  "meta": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_array_item_enum',
    raw: J('{', '  "tags": ["|"]', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_array_unique_items',
    raw: J('{', '  "tags": ["red", |]', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_enum_in_object',
    raw: J('{', '  "pick": |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_pattern_property_boolean',
    raw: J('{', '  "dyn": {"x-i": |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_pattern_property_default',
    raw: J('{', '  "dyn": {"n": |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_additional_property_enum',
    raw: J('{', '  "dyn": {"other": |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_nested_meta_y_default',
    raw: J('{', '  "meta": {"y": |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_nested_meta_x_no_suggestions',
    raw: J('{', '  "meta": {"x": |}', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_string_property_template',
    raw: '{"markdown": |}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_dollar_schema_value',
    raw: J('{', '  "$schema": "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_dollar_schema_value_typed',
    raw: '{"$schema": "ht|"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_dollar_schema_key_already_present',
    raw: J(
      '{',
      '  "$schema": "http://example.com/schema.json",',
      '  "|"',
      '}',
    ),
    schemas: demoAssoc,
  },
  {
    name: 'schema_dollar_schema_unknown_falls_back',
    raw: J(
      '{',
      '  "$schema": "http://example.com/missing.json",',
      '  "|"',
      '}',
    ),
    schemas: demoAssoc,
  },
  {
    name: 'schema_file_match_other_uri',
    raw: J('{', '  "|"', '}'),
    schemas: demoAssoc,
    uri: 'file:///other.txt',
  },
  {
    name: 'schema_dollar_schema_empty_falls_back_to_file_match',
    raw: J('{', '  "$schema": "",', '  "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'no_schema_dollar_schema_empty_value_position',
    raw: J('{', '  "$schema": "",', '  "a": |', '}'),
  },
  {
    name: 'schema_jsonc_comment_before_key',
    raw: J('{', '  // comment', '  "|"', '}'),
    schemas: demoAssoc,
    languageId: 'jsonc',
  },
  {
    name: 'schema_in_line_comment',
    raw: J('{', '  // com|ment', '  "name": "x"', '}'),
    schemas: demoAssoc,
    languageId: 'jsonc',
  },
  {
    name: 'schema_syntax_error_double_comma',
    raw: J('{', '  "name": "x",,', '  "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_deprecated_and_hidden_filtered',
    raw: J('{', '  "|"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_empty_document',
    raw: '|',
    schemas: demoAssoc,
  },
  {
    name: 'schema_root_key_after_colon_typed_key',
    raw: '{"na|me": }',
    schemas: demoAssoc,
  },
  {
    name: 'schema_array_items_key',
    raw: J('{', '  "items": [', '    {', '      "|"', '    }', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_existing_key',
    raw: J('{', '  "items": [', '    {"id": 1, "|"}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_value_default',
    raw: J('{', '  "items": [', '    {"id": 1, "label": |}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_second_object_key',
    raw: J('{', '  "items": [', '    {"id": 1},', '    {"|": 2}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_additional_property',
    raw: J('{', '  "items": [', '    {"id": 1, "extra": |}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_form_items_first',
    raw: J('{', '  "tuple": [|]', '}'),
    schemas: arrayFormAssoc,
  },
  {
    name: 'schema_array_form_items_second',
    raw: J('{', '  "tuple": ["one", |]', '}'),
    schemas: arrayFormAssoc,
  },
  {
    name: 'schema_required_only_missing_not_suggested',
    raw: J('{', '  "|"', '}'),
    schemas: requiredOnlyAssoc,
  },
];

// ---------------------------------------------------------------------------
// Hover fixtures.
// ---------------------------------------------------------------------------
const hoverFixtures = [
  // ---- no schema (upstream returns null; the Dart port adds AST info) ------
  {
    name: 'no_schema_key',
    raw: '{"na|me": "x"}',
  },
  {
    name: 'no_schema_value_string',
    raw: '{"name": "de|mo"}',
  },
  {
    name: 'no_schema_value_number',
    raw: '{"age": 3|0}',
  },
  {
    name: 'no_schema_value_boolean',
    raw: '{"active": tr|ue}',
  },
  {
    name: 'no_schema_value_null',
    raw: '{"nil": nu|ll}',
  },
  {
    name: 'no_schema_key_of_object',
    raw: '{"me|ta": {"x": 1}}',
  },
  {
    name: 'no_schema_array_item',
    raw: '{"a": [1, |2]}',
  },
  {
    name: 'no_schema_root_brace',
    raw: '{|}',
  },
  {
    name: 'no_schema_empty_document',
    raw: '|',
  },
  {
    name: 'no_schema_whitespace_before_close',
    raw: '{"a": 1, |}',
  },
  {
    name: 'no_schema_whitespace_between_lines',
    raw: J('{', '  "a": 1,', '  |', '}'),
  },
  {
    name: 'no_schema_line_comment',
    raw: J('{', '  // co|mment', '  "a": 1', '}'),
  },
  // ---- schema -------------------------------------------------------------
  {
    name: 'schema_key_name',
    raw: '{"na|me": "x"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_name',
    raw: '{"name": "de|mo"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_role_admin',
    raw: '{"ro|le": "admin"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_role_admin',
    raw: '{"role": "ad|min"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_role_user',
    raw: '{"role": "us|er"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_tier_markdown',
    raw: '{"ti|er": "free"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_kind_const',
    raw: '{"ki|nd": "fixed"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_kind_const',
    raw: '{"kind": "fi|xed"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_age',
    raw: '{"a|ge": 30}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_ratio_no_description',
    raw: '{"ra|tio": 1}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_ratio_no_description',
    raw: '{"ratio": 1|2}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_markdown',
    raw: '{"mar|kdown": "x"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_missing_value_after_colon',
    raw: '{"name": |}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_missing_value',
    raw: '{"na|me": }',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_before_close_brace',
    raw: '{"name": "x"|}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_active',
    raw: '{"act|ive": true}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_nil',
    raw: '{"n|il": null}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_meta',
    raw: '{"me|ta": {"x": 1}}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_meta_x',
    raw: '{"meta": {"x|": 1}}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_meta_x',
    raw: '{"meta": {"x": 1|2}}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_key_tags',
    raw: '{"ta|gs": ["red"]}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_value_tags_item',
    raw: '{"tags": ["re|d"]}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_root_brace',
    raw: '{|}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_whitespace_before_close',
    raw: '{"name": "x", |}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_whitespace_between_lines',
    raw: J('{', '  "name": "x",', '  |', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_line_comment_hover',
    raw: J('{', '  // co|mment', '  "name": "x"', '}'),
    schemas: demoAssoc,
  },
  {
    name: 'schema_unknown_property_key',
    raw: '{"un|known": 1}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_unknown_dollar_schema',
    raw: '{"$schema": "http://example.com/missing.json", "na|me": "x"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_dollar_schema_empty_falls_back_to_file_match',
    raw: '{"$schema": "", "na|me": "x"}',
    schemas: demoAssoc,
  },
  {
    name: 'schema_file_match_other_uri',
    raw: '{"na|me": "x"}',
    schemas: demoAssoc,
    uri: 'file:///other.txt',
  },
  {
    name: 'schema_dollar_schema_assoc',
    raw: '{"$schema": "http://example.com/schema.json", "na|me": "x"}',
    schemas: [
      {
        uri: 'http://example.com/schema.json',
        fileMatch: [],
        schema: demoSchema,
      },
    ],
  },
  {
    name: 'schema_array_items_key',
    raw: J('{', '  "items": [', '    {"id": 1, "la|bel": "x"}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_id_key',
    raw: J('{', '  "items": [', '    {"i|d": 1}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_array_items_additional_property_hover',
    raw: J('{', '  "items": [', '    {"id": 1, "ex|tra": 2}', '  ]', '}'),
    schemas: arrayAssoc,
  },
  {
    name: 'schema_prefix_item_first',
    raw: '{"pair": ["a|", true]}',
    schemas: arrayAssoc,
  },
  {
    name: 'schema_prefix_item_second',
    raw: '{"pair": ["a", tr|ue]}',
    schemas: arrayAssoc,
  },
  {
    name: 'schema_matrix_item',
    raw: '{"matrix": [["a|"]]}',
    schemas: arrayAssoc,
  },
];

// ---------------------------------------------------------------------------
// Residual completion fixtures (`defaultSnippets`, resolve,
// commitCharacters).
// ---------------------------------------------------------------------------

// A schema exercising every upstream `defaultSnippets` shape:
//   * root `defaultSnippets` (object body, no label, scalar body, array body,
//     bodyText);
//   * property `defaultSnippets` with object/array/scalar bodies, `^`-prefixed
//     caret strings, `bodyText`, label/description/markdownDescription, empty
//     description, duplicate labels and `$1`/`${1:x}` placeholders;
//   * array `items` `defaultSnippets` (the `arrayDepth` wrapping path);
//   * properties without `defaultSnippets`, a snippet without `body`, and a
//     snippet mixed with `default`/`examples`.
const snippetSchema = {
  type: 'object',
  title: 'Snippet demo',
  description: 'Default snippets demo',
  defaultSnippets: [
    {
      label: 'Scaffold',
      description: 'Full scaffold',
      body: { name: 'demo', meta: { version: 1 } },
    },
    { body: { noLabel: true } },
    { label: 'Scalar body', body: 42 },
    { label: 'Root array body', body: [1, 2] },
    { label: 'Root body text', bodyText: 'line1\nline2' },
  ],
  properties: {
    hero: {
      type: 'object',
      description: 'Hero object',
      defaultSnippets: [
        {
          label: 'Empty hero',
          description: 'A hero with defaults',
          body: { name: 'Batman', age: 30 },
        },
        { label: 'Hero with powers', body: { name: 'Spiderman', powers: ['web', 'climb'] } },
      ],
    },
    unnamed: {
      type: 'object',
      defaultSnippets: [{ body: { name: 'Nameless' } }],
    },
    single: {
      type: 'object',
      defaultSnippets: [{ body: { a: 1, b: 'two' } }],
    },
    caret: {
      type: 'object',
      defaultSnippets: [
        { label: 'Caret object', body: { '^key': '^value', list: ['^item', 2] } },
      ],
    },
    caretString: {
      type: 'string',
      defaultSnippets: [{ label: 'Caret string', body: '^hello' }],
    },
    caretStringNoLabel: { type: 'string', defaultSnippets: [{ body: '^aaa' }] },
    lists: {
      type: 'array',
      defaultSnippets: [
        { label: 'List of two', body: [1, 2] },
        { label: 'Nested list', body: [[1], [2]] },
      ],
    },
    bodyText: {
      type: 'object',
      defaultSnippets: [{ label: 'Body text', bodyText: '{\n\t"a": 1\n}' }],
    },
    withDesc: {
      type: 'string',
      description: 'property description',
      markdownDescription: '**property markdown**',
      defaultSnippets: [{ label: 'Snippet label', description: 'snippet desc', body: 'x' }],
    },
    withMarkdown: {
      type: 'object',
      defaultSnippets: [{ label: 'Markdown', markdownDescription: '**bold** snippet', body: { m: 1 } }],
    },
    emptyDescription: {
      type: 'object',
      defaultSnippets: [{ label: 'Empty description', description: '', body: { e: 1 } }],
    },
    duplicateLabels: {
      type: 'object',
      defaultSnippets: [
        { label: 'Dup', body: { first: 1 } },
        { label: 'Dup', description: 'later documentation', body: { second: 2 } },
      ],
    },
    placeholders: {
      type: 'object',
      defaultSnippets: [{ label: 'Placeholder', body: { a: '$1', b: '${1:x}' } }],
    },
    emptyBody: {
      type: 'object',
      defaultSnippets: [{ label: 'Empty body', body: {} }],
    },
    zeroBody: { type: 'number', defaultSnippets: [{ label: 'Zero', body: 0 }] },
    falseBody: { type: 'boolean', defaultSnippets: [{ label: 'False', body: false }] },
    nullBody: { type: 'object', defaultSnippets: [{ label: 'Null body', body: null }] },
    noSnippets: { type: 'string', description: 'No snippets here' },
    missingBody: { type: 'string', defaultSnippets: [{ label: 'No body' }] },
    choice: {
      type: 'string',
      description: 'Pick one',
      enum: ['one', 'two'],
      enumDescriptions: ['First choice', 'Second choice'],
    },
    arrItems: {
      type: 'array',
      items: {
        type: 'object',
        defaultSnippets: [
          { label: 'Wrapped', body: { id: 1 } },
          { label: 'Wrapped caret', body: { id: '^2' } },
        ],
      },
    },
    arrItemsBodyText: {
      type: 'array',
      items: {
        type: 'object',
        defaultSnippets: [{ label: 'Wrapped text', bodyText: '{\n  "id": 1\n}' }],
      },
    },
    arrItemsMulti: {
      type: 'array',
      items: {
        type: 'object',
        defaultSnippets: [
          { label: 'A', body: { a: 1 } },
          { label: 'B', body: { b: 2 } },
        ],
      },
    },
    mixed: {
      type: 'object',
      default: { preset: true },
      examples: [{ ex: 1 }],
      defaultSnippets: [{ label: 'Mixed snippet', body: { mixed: true } }],
    },
    sorted: {
      type: 'string',
      description: 'Has suggestSortText',
      suggestSortText: '0_sorted',
      defaultSnippets: [{ label: 'Sorted snippet', body: 'sorted' }],
    },
  },
  required: ['hero'],
};

const snippetAssoc = [
  {
    uri: 'http://example.com/snippet-schema.json',
    fileMatch: ['*.json'],
    schema: snippetSchema,
  },
];

// Completion fixtures whose expected values exercise `defaultSnippets`.
const defaultSnippetFixtures = [
  // ---- root schema `defaultSnippets` (value proposals, arrayDepth 0) ------
  {
    name: 'default_snippets_root_empty_document',
    raw: '|',
    schemas: snippetAssoc,
  },
  // ---- property `defaultSnippets` in value position ----------------------
  {
    name: 'default_snippets_value_object_bodies',
    raw: '{"hero": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_object_no_label',
    raw: '{"unnamed": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_single_body',
    raw: '{"single": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_caret_body',
    raw: '{"caret": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_caret_string',
    raw: '{"caretString": "|"}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_caret_string_no_label',
    raw: '{"caretStringNoLabel": "|"}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_array_bodies',
    raw: '{"lists": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_body_text',
    raw: '{"bodyText": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_description_precedence',
    raw: '{"withDesc": "|"}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_markdown_description',
    raw: '{"withMarkdown": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_empty_description',
    raw: '{"emptyDescription": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_duplicate_labels',
    raw: '{"duplicateLabels": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_placeholders',
    raw: '{"placeholders": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_empty_body',
    raw: '{"emptyBody": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_scalar_bodies',
    raw: '{"zeroBody": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_false_body',
    raw: '{"falseBody": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_null_body',
    raw: '{"nullBody": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_value_mixed_default_examples_snippets',
    raw: '{"mixed": |}',
    schemas: snippetAssoc,
  },
  // ---- boundaries --------------------------------------------------------
  {
    name: 'default_snippets_absent_no_value_proposals',
    raw: '{"noSnippets": "|"}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_missing_body_is_skipped',
    raw: '{"missingBody": |}',
    schemas: snippetAssoc,
  },
  // ---- arrayDepth wrapping (snippets live on `items`) --------------------
  {
    name: 'default_snippets_items_wrap_object_body',
    raw: '{"arrItems": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_items_wrap_body_text',
    raw: '{"arrItemsBodyText": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_items_multiple',
    raw: '{"arrItemsMulti": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'default_snippets_items_element_position',
    raw: '{"arrItems": [|]}',
    schemas: snippetAssoc,
  },
  // ---- key insertion (`getInsertTextForProperty` defaultSnippets rules) --
  {
    name: 'default_snippets_key_single_body_inlined',
    raw: '{"|',
    schemas: snippetAssoc,
  },
  // ---- sortText / filterText on snippet items ----------------------------
  {
    name: 'default_snippets_suggest_sort_text',
    raw: '{"sorted": "|"}',
    schemas: snippetAssoc,
  },
];

// Fixtures completed and then resolved via upstream `doResolve`. Upstream's
// `JSONCompletion.doResolve` walks the registered completion contributions in
// reverse order; Monaco's JSON worker registers none (`jsonWorker.ts` builds
// the service without `contributions`), so the resolved item is the very same
// object and no documentation is added.
const resolveFixtures = [
  {
    name: 'resolve_property_with_documentation',
    raw: '{"hero": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'resolve_snippet_without_documentation',
    raw: '{"unnamed": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'resolve_enum_value',
    raw: '{"choice": "|"}',
    schemas: snippetAssoc,
  },
  {
    name: 'resolve_default_and_snippet_values',
    raw: '{"mixed": |}',
    schemas: snippetAssoc,
  },
  {
    name: 'resolve_schema_less_key',
    raw: '{"na|"',
  },
  {
    name: 'resolve_contribution_adds_documentation',
    raw: '{"unnamed": |}',
    schemas: snippetAssoc,
    contributions: 'addDocumentation',
  },
  {
    name: 'resolve_contribution_defers_when_it_returns_nothing',
    raw: '{"hero": |}',
    schemas: snippetAssoc,
    contributions: 'defer',
  },
];

// Completion contributions used by the resolve fixtures. Upstream
// `JSONCompletion.doResolve` asks each contribution's `resolveCompletion(item)`
// for a resolver Thenable; returning a Promise short-circuits, returning
// undefined defers to the earlier contributions (and finally to the original
// item). Monaco passes no contributions, so these only exercise the documented
// extension point.
// The completion collector calls `collectPropertyCompletions`/
// `collectValueCompletions` on every registered contribution, so the fixtures
// implement both (returning nothing) besides `resolveCompletion`.
const noopCompletionContribution = {
  collectPropertyCompletions: () => undefined,
  collectValueCompletions: () => undefined,
};
const resolveContributions = {
  addDocumentation: [
    {
      ...noopCompletionContribution,
      resolveCompletion: (item) =>
        Promise.resolve({ ...item, documentation: 'Resolved documentation' }),
    },
  ],
  defer: [
    {
      ...noopCompletionContribution,
      resolveCompletion: () => undefined,
    },
  ],
};

// The upstream package defines commit characters but never applies them:
// `jsonCompletion.js` hardcodes `supportsCommitCharacters = false` at the
// collector call site. These observations prove the completion results never
// carry `commitCharacters`, even when the client advertises
// `commitCharactersSupport`. `sourceDefinitions` records the constants that
// exist in the installed package (dead code in 5.3.11).
const commitCharacterFixtures = [
  {
    name: 'commit_characters_latest_property',
    raw: '{"|',
    schemas: snippetAssoc,
    capabilities: 'latest',
  },
  {
    name: 'commit_characters_latest_value',
    raw: '{"hero": |}',
    schemas: snippetAssoc,
    capabilities: 'latest',
  },
  {
    name: 'commit_characters_support_property',
    raw: '{"|',
    schemas: snippetAssoc,
    capabilities: 'commitCharactersSupport',
  },
  {
    name: 'commit_characters_support_value',
    raw: '{"hero": |}',
    schemas: snippetAssoc,
    capabilities: 'commitCharactersSupport',
  },
];

// Completion result serializer for the residual sections: unlike the v1
// reference it records `preselect` and keeps `commitCharacters` explicit.
function residualItemToJson(item) {
  return {
    label: item.label,
    kind: completionKindName(item.kind),
    insertTextFormat: item.insertTextFormat === 2 ? 'snippet' : 'plain',
    insertText: item.insertText ?? null,
    filterText: item.filterText ?? null,
    sortText: item.sortText ?? null,
    preselect: item.preselect ?? false,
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
// Capture.
// ---------------------------------------------------------------------------
async function captureCompletion() {
  const out = [];
  for (const fixture of completionFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const schemas = fixture.schemas ?? [];
    const uri = fixture.uri ?? 'file:///test.json';
    const languageId = fixture.languageId ?? 'json';
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
      schemas,
    });
    const doc = TextDocument.create(uri, languageId, 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId,
      schemas,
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
    const schemas = fixture.schemas ?? [];
    const uri = fixture.uri ?? 'file:///test.json';
    const languageId = fixture.languageId ?? 'json';
    const service = ls.getLanguageService({
      clientCapabilities: ls.ClientCapabilities.LATEST,
    });
    service.configure({
      validate: true,
      allowComments: true,
      comments: 'error',
      trailingCommas: 'error',
      schemas,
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
      schemas,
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

function createService(clientCapabilities, contributions = undefined) {
  return ls.getLanguageService({ clientCapabilities, contributions });
}

function configureService(service, schemas) {
  service.configure({
    validate: true,
    allowComments: true,
    comments: 'error',
    trailingCommas: 'error',
    schemas,
  });
}

async function captureDefaultSnippets() {
  const out = [];
  for (const fixture of defaultSnippetFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const schemas = fixture.schemas ?? [];
    const uri = fixture.uri ?? 'file:///test.json';
    const languageId = fixture.languageId ?? 'json';
    const service = createService(ls.ClientCapabilities.LATEST);
    configureService(service, schemas);
    const doc = TextDocument.create(uri, languageId, 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId,
      schemas,
      result: {
        isIncomplete: result.isIncomplete,
        items: result.items.map(residualItemToJson),
      },
    });
  }
  return out;
}

async function captureResolve() {
  const out = [];
  for (const fixture of resolveFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const schemas = fixture.schemas ?? [];
    const uri = fixture.uri ?? 'file:///test.json';
    const languageId = fixture.languageId ?? 'json';
    const contributions = fixture.contributions
      ? resolveContributions[fixture.contributions]
      : undefined;
    if (fixture.contributions && !contributions) {
      throw new Error(`unknown resolve contribution: ${fixture.contributions}`);
    }
    const service = createService(ls.ClientCapabilities.LATEST, contributions);
    configureService(service, schemas);
    const doc = TextDocument.create(uri, languageId, 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    const items = [];
    for (const item of result.items) {
      const resolved = await service.doResolve(item);
      items.push({
        item: residualItemToJson(item),
        resolved: residualItemToJson(resolved),
        changed: JSON.stringify(resolved) !== JSON.stringify(item),
      });
    }
    out.push({
      name: fixture.name,
      text,
      position,
      uri,
      languageId,
      schemas,
      contributions: fixture.contributions ?? null,
      items,
    });
  }
  return out;
}

// The explicit capability object mirrors the shape read by
// `doesSupportsCommitCharacters` (`textDocument.completion.completionItem
// .commitCharactersSupport`); `documentationFormat`/`labelDetailsSupport`
// keep the other completion features at the LATEST behavior.
function commitCharacterCapabilities(name) {
  if (name === 'latest') return ls.ClientCapabilities.LATEST;
  if (name === 'commitCharactersSupport') {
    return {
      textDocument: {
        completion: {
          completionItem: {
            documentationFormat: ['markdown', 'plaintext'],
            commitCharactersSupport: true,
            labelDetailsSupport: true,
          },
        },
      },
    };
  }
  throw new Error(`unknown capability fixture: ${name}`);
}

async function captureCommitCharacters() {
  const out = [];
  for (const fixture of commitCharacterFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const schemas = fixture.schemas ?? [];
    const uri = fixture.uri ?? 'file:///test.json';
    const languageId = fixture.languageId ?? 'json';
    const service = createService(
      commitCharacterCapabilities(fixture.capabilities),
    );
    configureService(service, schemas);
    const doc = TextDocument.create(uri, languageId, 1, text);
    const jsonDoc = service.parseJSONDocument(doc);
    const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
    out.push({
      name: fixture.name,
      clientCapabilities: fixture.capabilities,
      text,
      position,
      uri,
      languageId,
      schemas,
      items: result.items.map(residualItemToJson),
    });
  }
  return out;
}

// Cuts through the installed package to record the commit-character constants
// and the hardcoded flag that keeps them from being applied. This is source
// evidence from the real upstream package, not behavior invented by the port.
function readCommitCharacterSource() {
  const file = path.join(
    checkout,
    'node_modules/vscode-json-languageservice/lib/esm/services/jsonCompletion.js',
  );
  const source = fs.readFileSync(file, 'utf8');
  const lines = source.split('\n');
  const findLine = (needle) => {
    const index = lines.findIndex((line) => line.includes(needle));
    if (index < 0) {
      throw new Error(`upstream source no longer contains "${needle}"`);
    }
    return { line: index + 1, text: lines[index].trim() };
  };
  const valueLine = findLine('const valueCommitCharacters');
  const propertyLine = findLine('const propertyCommitCharacters');
  const flagLine = findLine('const supportsCommitCharacters');
  const parseArray = (entry) => {
    const start = entry.text.indexOf('[');
    const end = entry.text.lastIndexOf(']');
    if (start < 0 || end < start) {
      throw new Error(`cannot parse commit characters: ${entry.text}`);
    }
    const inner = entry.text.slice(start + 1, end);
    const values = [];
    const literal = /(['"])(.*?)\1/g;
    let match;
    while ((match = literal.exec(inner)) !== null) {
      values.push(match[2]);
    }
    if (values.length === 0 && inner.trim().length > 0) {
      throw new Error(`unexpected commit character literal list: ${entry.text}`);
    }
    return values;
  };
  return {
    sourceFile:
      'node_modules/vscode-json-languageservice/lib/esm/services/jsonCompletion.js',
    sourceVersion: require('vscode-json-languageservice/package.json').version,
    definitions: {
      value: parseArray(valueLine),
      property: parseArray(propertyLine),
    },
    definitionLines: {
      value: valueLine,
      property: propertyLine,
    },
    application: {
      emitted: false,
      reason:
        'the completion collector hardcodes `const supportsCommitCharacters = false` ' +
        '(disabled upstream pending a new API), so no completion item ever receives ' +
        '`commitCharacters` in 5.3.11',
      flagLine,
      assignmentLines: lines
        .map((text, index) => ({ line: index + 1, text: text.trim() }))
        .filter((entry) => entry.text.includes('suggestion.commitCharacters')),
      clientCapabilitySurface:
        'doesSupportsCommitCharacters reads ' +
        'textDocument.completion.completionItem.commitCharactersSupport, but its body ' +
        'assigns `this.labelDetailsSupport` (upstream bug) and the call site ignores it',
    },
  };
}

async function main() {
  const completion = await captureCompletion();
  const hover = await captureHover();
  const reference = {
    meta: {
      schema: 'monaco-json-completion-hover-reference/v1',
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
        'test/monaco/languages/json/tools/capture_completion_hover.mjs',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST, so markdown documentation is enabled and default-value completions use labelDetails.',
        'Completion items are captured after upstream attaches the replacement textEdit; insertTextFormat is "snippet" whenever upstream sent Snippet.',
        'Documentation is normalized to {kind, value}; plain strings become {kind: "plaintext", value}.',
        'Hover contents are normalized the same way; range is the upstream hover range.',
        'Upstream returns null hover without a resolved schema and empty hover contents when a schema is resolved but the node has no matching title/description/enum description.',
        'Cursor fixtures use a | marker in the capture script; the marker is stripped from stored text and position is 1-based.',
        'Schemas are the complete json.schemas entries registered for each case (fileMatch matching uses the stored uri).',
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

  const defaultSnippets = await captureDefaultSnippets();
  const resolve = await captureResolve();
  const commitCharacters = await captureCommitCharacters();
  const residualReference = {
    meta: {
      schema: 'monaco-json-completion-residual-reference/v1',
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
        'test/monaco/languages/json/tools/capture_completion_hover.mjs',
      notes: [
        'Upstream is called with ClientCapabilities.LATEST unless a fixture names another capability object.',
        'defaultSnippets capture covers root schemas, property values, array items (arrayDepth wrapping), bodyText, caret (`^`) values, documentation precedence, duplicate labels and boundaries; items are captured after upstream attaches the replacement textEdit.',
        'resolve capture stores the item produced by doComplete and the item after doResolve; Monaco registers no completion contributions, so without a fixture-declared contribution doResolve is the identity function and adds no documentation. Two fixtures register a test contribution to exercise the documented extension point: one resolves documentation, one returns nothing (deferring).',
        'commitCharacters capture stores the completion items plus the upstream source definitions; 5.3.11 hardcodes supportsCommitCharacters = false, so the arrays are dead code and results never carry commitCharacters.',
        'preselect is captured explicitly; the upstream JSON completion implementation never sets it.',
        'Documentation is normalized to {kind, value}; plain strings become {kind: "plaintext", value}.',
      ],
    },
    defaultSnippets,
    resolve,
    commitCharacters: {
      observations: commitCharacters,
      source: readCommitCharacterSource(),
    },
  };
  fs.mkdirSync(path.dirname(residualOutFile), { recursive: true });
  fs.writeFileSync(residualOutFile, JSON.stringify(residualReference, null, 2) + '\n');
  const residualItems = defaultSnippets.reduce(
    (n, c) => n + c.result.items.length,
    0,
  );
  console.log(
    `wrote ${residualOutFile}: ${defaultSnippets.length} defaultSnippets cases ` +
      `(${residualItems} items), ${resolve.length} resolve cases, ` +
      `${commitCharacters.length} commitCharacters cases`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
