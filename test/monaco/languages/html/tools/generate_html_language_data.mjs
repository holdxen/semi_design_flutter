#!/usr/bin/env node
// Generates `lib/src/monaco/languages/html/html_language_data.dart` from the
// upstream data captured in
// `test/monaco/languages/html/reference/upstream_html_reference.json`.
//
// The captured `data.tags` / `data.globalAttributes` / `data.valueSets` /
// `data.entities` sections are the default `@vscode/web-custom-data` provider
// contents (`lib/umd/languageFacts/data/webCustomData.js`) and the
// `htmlEntities` table, captured by `capture_upstream.mjs`. Generating the
// Dart table from that reference (instead of re-reading the upstream modules)
// keeps the committed data, the oracle reference and the Dart implementation
// byte-for-byte identical: a mismatch fails the generated-data test.
//
// Usage (from anywhere):
//   node test/monaco/languages/html/tools/generate_html_language_data.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_upstream.mjs  (first)
//   node .../generate_html_language_data.mjs
//
// The generated file is committed as source (pure Dart const data, no imports
// of `dart:convert`), so tests and the app never run Node.

import { fileURLToPath } from 'node:url';
import fs from 'node:fs';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const referenceFile = path.join(
  here,
  '..',
  'reference',
  'upstream_html_reference.json'
);
const outFile = path.join(
  here,
  '..',
  '..',
  '..',
  '..',
  '..',
  'lib',
  'src',
  'monaco',
  'languages',
  'html',
  'html_language_data.dart'
);

const reference = JSON.parse(fs.readFileSync(referenceFile, 'utf8'));
const data = reference.data;
if (!data.tags) {
  throw new Error(
    'reference has no data.tags; run capture_upstream.mjs (v2) first'
  );
}

// ---------------------------------------------------------------------------
// Dart literal writers.
// ---------------------------------------------------------------------------

const indent = (level) => '  '.repeat(level);

// Escapes a raw string into one or more adjacent Dart string literals. Adjacent
// string literals are concatenated at compile time, so long markdown stays
// readable without breaking the const context.
function dartString(value, level = 0) {
  if (value.length === 0) return "''";
  const chunks = [];
  let current = '';
  const flush = () => {
    chunks.push(current);
    current = '';
  };
  for (const ch of value) {
    const escaped = escapeChar(ch);
    if (current.length > 0 && current.length + escaped.length > 72) {
      flush();
    }
    current += escaped;
  }
  if (current.length) flush();
  if (chunks.length === 1) return `'${chunks[0]}'`;
  const pad = indent(level + 1);
  return chunks.map((chunk) => `'${chunk}'`).join(`\n${pad}`);
}

function escapeChar(ch) {
  switch (ch) {
    case '\\':
      return '\\\\';
    case "'":
      return "\\'";
    case '$':
      return '\\$';
    case '\n':
      return '\\n';
    case '\r':
      return '\\r';
    case '\t':
      return '\\t';
    default: {
      const code = ch.codePointAt(0);
      if (code < 0x20) return `\\u{${code.toString(16)}}`;
      return ch;
    }
  }
}

function markupLiteral(description, level) {
  if (description == null) return 'null';
  const kind = description.kind ?? 'markdown';
  return `HtmlMarkupContent(\n${indent(level + 1)}${dartString(
    kind,
    level + 1
  )},\n${indent(level + 1)}${dartString(description.value, level + 1)},\n${indent(
    level
  )})`;
}

function referencesLiteral(references, level) {
  if (!references || references.length === 0) return 'const <HtmlDataReference>[]';
  const entries = references.map(
    (reference) =>
      `${indent(level + 1)}HtmlDataReference(${dartString(
        reference.name,
        level + 1
      )}, ${dartString(reference.url, level + 1)})`
  );
  return `<HtmlDataReference>[\n${entries.join(',\n')},\n${indent(level)}]`;
}

function namedLiteral(factory, positional, named, level) {
  if (named.length === 0) return `${indent(level)}${factory}(${positional})`;
  const body = named
    .map((entry) => `${indent(level + 1)}${entry}`)
    .join(',\n');
  return `${indent(level)}${factory}(${positional},\n${body},\n${indent(level)})`;
}

function valueLiteral(value, level) {
  const named = [];
  if (value.description != null) {
    named.push(`description: ${markupLiteral(value.description, level + 1)}`);
  }
  if (value.references && value.references.length) {
    named.push(`references: ${referencesLiteral(value.references, level + 1)}`);
  }
  return namedLiteral(
    'HtmlAttributeValueData',
    dartString(value.name, level),
    named,
    level
  );
}

function attributeLiteral(attribute, level) {
  const named = [];
  if (attribute.description != null) {
    named.push(
      `description: ${markupLiteral(attribute.description, level + 1)}`
    );
  }
  if (attribute.valueSet != null) {
    named.push(`valueSet: ${dartString(attribute.valueSet, level + 1)}`);
  }
  if (attribute.values && attribute.values.length) {
    const entries = attribute.values
      .map((value) => `${valueLiteral(value, level + 2)},\n`)
      .join('');
    named.push(
      `values: <HtmlAttributeValueData>[\n${entries}${indent(level + 1)}]`
    );
  }
  if (attribute.references && attribute.references.length) {
    named.push(
      `references: ${referencesLiteral(attribute.references, level + 1)}`
    );
  }
  return namedLiteral(
    'HtmlAttributeData',
    dartString(attribute.name, level),
    named,
    level
  );
}

function tagLiteral(tag, level) {
  const named = [];
  if (tag.void) named.push('isVoid: true');
  if (tag.description != null) {
    named.push(`description: ${markupLiteral(tag.description, level + 1)}`);
  }
  if (tag.attributes && tag.attributes.length) {
    const entries = tag.attributes
      .map((attribute) => `${attributeLiteral(attribute, level + 2)},\n`)
      .join('');
    named.push(
      `attributes: <HtmlAttributeData>[\n${entries}${indent(level + 1)}]`
    );
  }
  if (tag.references && tag.references.length) {
    named.push(`references: ${referencesLiteral(tag.references, level + 1)}`);
  }
  return namedLiteral('HtmlTagData', dartString(tag.name, level), named, level);
}

// ---------------------------------------------------------------------------
// Assemble the generated file.
// ---------------------------------------------------------------------------

const lines = [];
lines.push('// GENERATED FILE - do not edit by hand.');
lines.push('//');
lines.push('// Source: the upstream default HTML data provider');
lines.push('// (`@vscode/web-custom-data` via');
lines.push('// `vscode-html-languageservice/languageFacts/data/webCustomData.js`) and');
lines.push('// the `htmlEntities` table, captured from the Monaco 0.57 checkout into');
lines.push('// `test/monaco/languages/html/reference/upstream_html_reference.json`.');
lines.push('//');
lines.push('// Regenerate with:');
lines.push('//   node test/monaco/languages/html/tools/capture_upstream.mjs');
lines.push('//   node test/monaco/languages/html/tools/generate_html_language_data.mjs');
lines.push('//');
lines.push('// The generated table is the exact upstream content: completion/hover');
lines.push('// documentation is produced by `html_documentation.dart` from these');
lines.push('// descriptions and references, and the data test compares every entry');
lines.push('// (name/description hash/references/order) with the captured reference.');
lines.push('');
lines.push("import 'html_data.dart';");
lines.push('');
lines.push('/// Default provider tags (`HTMLDataProvider.provideTags()`, upstream order).');
lines.push('const List<HtmlTagData> htmlTags = <HtmlTagData>[');
for (const tag of data.tags) {
  lines.push(`${tagLiteral(tag, 1)},`);
}
lines.push('];');
lines.push('');
lines.push("/// Default provider global attributes (provided after each tag's own");
lines.push('/// attributes, like `HTMLDataProvider.provideAttributes`).');
lines.push('const List<HtmlAttributeData> htmlGlobalAttributes = <HtmlAttributeData>[');
for (const attribute of data.globalAttributes) {
  lines.push(`${attributeLiteral(attribute, 1)},`);
}
lines.push('];');
lines.push('');
lines.push('/// Named value sets (`valueSets` in the upstream data).');
lines.push('const List<HtmlValueSetData> htmlValueSets = <HtmlValueSetData>[');
for (const valueSet of data.valueSets) {
  lines.push(`${indent(1)}HtmlValueSetData(${dartString(valueSet.name, 1)}, <HtmlAttributeValueData>[`);
  for (const value of valueSet.values) {
    lines.push(`${valueLiteral(value, 2)},`);
  }
  lines.push(`${indent(1)}]),`);
}
lines.push('];');
lines.push('');
lines.push('/// `htmlEntities.entities` entries that end with `;` (upstream key order;');
lines.push('/// completion proposals iterate the table in this order).');
lines.push('const List<HtmlEntityData> htmlEntities = <HtmlEntityData>[');
const entities = data.entities.filter((entity) => entity.name.endsWith(';'));
for (const entity of entities) {
  lines.push(
    `${indent(1)}HtmlEntityData(${dartString(entity.name, 1)}, ${dartString(entity.char, 1)}),`
  );
}
lines.push('];');
lines.push('');

const content = lines.join('\n');
fs.writeFileSync(outFile, content);
console.log(
  `wrote ${outFile} (${(content.length / 1024).toFixed(1)} KiB): ` +
    `${data.tags.length} tags, ${data.globalAttributes.length} global attributes, ` +
    `${data.valueSets.length} value sets, ${entities.length} entities`
);
