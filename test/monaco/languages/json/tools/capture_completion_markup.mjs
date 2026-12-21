#!/usr/bin/env node
// Captures canonical upstream JSON completion documentation-markup and
// completion-kind behavior for the Dart JSON completion tests.
//
// Upstream: monaco-editor 0.57.0 (`src/languages/features/json/jsonWorker.ts`,
// which constructs `vscode-json-languageservice` with
// `clientCapabilities: ClientCapabilities.LATEST`) drives
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` from the Monaco
// checkout's `node_modules`. This script calls that implementation directly and
// writes the observed results to
// `../reference/upstream_json_completion_markup_reference.json`.
//
// Usage (from anywhere):
//   node test/monaco/languages/json/tools/capture_completion_markup.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_completion_markup.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. Fixtures write a `|` marker for the
// cursor; `text` and 1-based `position` are stored in the reference without the
// marker. All coordinates in the reference are 1-based (Monaco/Flutter
// convention); upstream LSP coordinates are 0-based and shifted by +1.
//
// What is captured:
//   * `capabilities`: the same schema/positions completed with
//     `ClientCapabilities.LATEST` (`documentationFormat` includes markdown) and
//     with a client whose `documentationFormat` is `['plaintext']` only.
//     Covers schema property `description` / `markdownDescription` fallbacks,
//     `propertyNames` enum descriptions, `enum` / `const` descriptions
//     (`enumDescriptions`, `markdownEnumDescriptions`, empty markdown entry),
//     `defaultSnippets` description precedence, and the schema-less `''`
//     documentation placeholders. Upstream sends bare strings for plain
//     descriptions and `{kind:'markdown', value}` objects from `fromMarkup`;
//     output normalizes both to `{kind, value}` (`normalizeMarkup`), plus
//     `stringForm` on the contribution suggestions so the Dart test can build
//     the same string-vs-object distinction that upstream's collector
//     truthiness sees.
//   * `contributions`: a contribution adds every LSP `CompletionItemKind`
//     (1..25) and exercises the collector's duplicate-label merge of
//     documentation / detail (`jsonCompletion.js:98-104`), including clearing
//     an existing empty-string documentation/detail when a later duplicate
//     omits it and preserving a truthy empty `MarkupContent` object.
//
// Regenerate after changing schemas/fixtures and commit the JSON snapshot.

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const pkg = require('vscode-json-languageservice/package.json');
const ls = require('vscode-json-languageservice');
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_json_completion_markup_reference.json',
);

// `|` marks the cursor; returns the marker-free text and 1-based position.
function cursorFixture(raw) {
  const lines = raw.split('\n');
  let line = 0;
  let character = 0;
  for (let i = 0; i < lines.length; i++) {
    const index = lines[i].indexOf('|');
    if (index !== -1) {
      line = i;
      character = index;
      lines[i] = lines[i].slice(0, index) + lines[i].slice(index + 1);
      break;
    }
  }
  return {
    text: lines.join('\n'),
    position: [line + 1, character + 1],
  };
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

function resultItemToJson(item) {
  return {
    label: item.label,
    kind: item.kind ?? null,
    documentation: normalizeMarkup(item.documentation),
    detail: item.detail ?? null,
    labelDetails: item.labelDetails
      ? {
          description: item.labelDetails.description ?? null,
          detail: item.labelDetails.detail ?? null,
        }
      : null,
    sortText: item.sortText ?? null,
    filterText: item.filterText ?? null,
    insertTextFormat: item.insertTextFormat === 2 ? 'snippet' : 'plain',
    textEditNewText: item.textEdit ? item.textEdit.newText : null,
  };
}

const PLAINTEXT_CAPABILITIES = {
  textDocument: {
    completion: {
      completionItem: {
        documentationFormat: ['plaintext'],
        commitCharactersSupport: false,
        labelDetailsSupport: true,
      },
    },
  },
};

const markupSchema = {
  type: 'object',
  properties: {
    md: {
      type: 'string',
      markdownDescription: '**md prop**',
      description: 'md plain desc',
    },
    mdOnly: { type: 'string', markdownDescription: '**only md**' },
    plain: { type: 'string', description: 'plain desc' },
    emptyDesc: { type: 'string', description: '' },
    enm: {
      type: 'string',
      enum: ['a', 'b', 'c'],
      markdownDescription: '**md enum base**',
      description: 'enum plain base',
      markdownEnumDescriptions: ['**A**', '**C**'],
      enumDescriptions: ['plain A', 'plain B', 'plain C'],
    },
    enmEmptyMd: {
      type: 'string',
      enum: ['x', 'y'],
      markdownEnumDescriptions: ['', '**Y**'],
      enumDescriptions: ['plain X', 'plain Y'],
    },
    enmNoMd: {
      type: 'string',
      enum: ['p', 'q'],
      enumDescriptions: ['plain P', 'plain Q'],
    },
    cs: {
      type: 'string',
      const: 'x',
      markdownDescription: '**const md**',
      description: 'const plain',
    },
    csNone: { type: 'string', const: 'y' },
    snip: {
      type: 'string',
      defaultSnippets: [
        {
          label: 'snip',
          markdownDescription: '**snip md**',
          description: 'snip plain',
          body: { s: 1 },
        },
        { label: 'snipDescOnly', description: 'snip desc', body: { s: 2 } },
        {
          label: 'snipMdOnly',
          markdownDescription: '**snip md only**',
          body: { s: 3 },
        },
      ],
    },
  },
  propertyNames: {
    markdownDescription: '**pn md**',
    description: 'pn plain',
    enum: ['n1', 'n2'],
    markdownEnumDescriptions: ['**N1**'],
    enumDescriptions: ['pN1', 'pN2'],
  },
};

const schemas = [
  {
    uri: 'http://example.com/markup.json',
    fileMatch: ['*.json'],
    schema: markupSchema,
  },
];

const capabilityFixtures = [
  {
    name: 'property_docs',
    raw: '{\n  "|"\n}',
  },
  {
    name: 'enum_docs',
    raw: '{"enm": "|"}',
  },
  {
    name: 'enum_empty_markdown_entry',
    raw: '{"enmEmptyMd": "|"}',
  },
  {
    name: 'enum_plain_descriptions',
    raw: '{"enmNoMd": "|"}',
  },
  {
    name: 'const_docs',
    raw: '{"cs": "|"}',
  },
  {
    name: 'const_without_description',
    raw: '{"csNone": "|"}',
  },
  {
    name: 'default_snippets_docs',
    raw: '{"snip": "|"}',
  },
];

function configureService(service) {
  service.configure({ validate: false, schemas });
}

async function runCompletion(service, fixture, cursorText, position) {
  const doc = TextDocument.create(
    'file:///test.json',
    'json',
    1,
    cursorText,
  );
  const jsonDoc = service.parseJSONDocument(doc);
  const result = await service.doComplete(doc, lspPosition(position), jsonDoc);
  return {
    name: fixture.name,
    text: cursorText,
    position,
    items: (result?.items ?? []).map(resultItemToJson),
  };
}

const capabilityCases = [];
for (const capability of ['latest', 'plaintextOnly']) {
  const caps =
    capability === 'latest' ? ls.ClientCapabilities.LATEST : PLAINTEXT_CAPABILITIES;
  const service = ls.getLanguageService({ clientCapabilities: caps });
  configureService(service);
  for (const fixture of capabilityFixtures) {
    const { text, position } = cursorFixture(fixture.raw);
    const result = await runCompletion(service, fixture, text, position);
    capabilityCases.push({
      name: `${fixture.name}__${capability}`,
      capability,
      text,
      position,
      items: result.items,
    });
  }
}

// ---------------------------------------------------------------------------
// Contributions: all LSP CompletionItemKind values + collector merge cases.
// ---------------------------------------------------------------------------
function suggestionKind(label, kind, insertText, extra = {}) {
  return { label, kind, insertText, ...extra };
}

const suggestionFixtures = [];
for (let kind = 1; kind <= 25; kind++) {
  suggestionFixtures.push(suggestionKind(`kind-${kind}`, kind, 'k'));
}
suggestionFixtures.push(
  suggestionKind('hero', 20, 'hero', {
    documentation: { kind: 'markdown', value: '**hero markdown**' },
    detail: 'hd',
  }),
  suggestionKind('hero', 1, 'hero2', {
    documentation: 'second plain',
    detail: 'hd2',
  }),
  suggestionKind('emptyfirst', 13, 'ef'),
  suggestionKind('emptyfirst', 14, 'ef2', {
    documentation: { kind: 'markdown', value: '**later md**' },
  }),
  suggestionKind('docfirst', 25, 'df', {
    documentation: { kind: 'plaintext', value: '' },
  }),
  suggestionKind('docfirst', 3, 'df2'),
  suggestionKind('clear-empty-string', 1, 'ce', { documentation: '' }),
  suggestionKind('clear-empty-string', 2, 'ce2'),
  suggestionKind('clear-detail-string', 1, 'cd', { detail: '' }),
  suggestionKind('clear-detail-string', 2, 'cd2'),
  suggestionKind('markdown-empty-object', 1, 'me', {
    documentation: { kind: 'markdown', value: '' },
  }),
  suggestionKind('markdown-empty-object', 2, 'me2'),
  suggestionKind('labeldetails-first-wins', 1, 'lf', {
    labelDetails: { description: 'first ld' },
  }),
  suggestionKind('labeldetails-first-wins', 2, 'lf2', {
    labelDetails: { description: 'second ld' },
  }),
  suggestionKind('labeldetails-missing-first', 1, 'lm'),
  suggestionKind('labeldetails-missing-first', 2, 'lm2', {
    labelDetails: { description: 'filled ld' },
  }),
);

// Normalized suggestions with a `stringForm` flag (true when the contribution
// supplied a bare string, false for a MarkupContent object / absent value).
function capturedSuggestion(s) {
  const doc = s.documentation;
  return {
    label: s.label,
    kind: s.kind,
    insertText: s.insertText,
    documentation: normalizeMarkup(doc),
    documentationStringForm:
      doc === undefined || doc === null ? null : typeof doc === 'string',
    detail: s.detail ?? null,
    labelDetails: s.labelDetails ?? null,
  };
}

function buildContribution() {
  return {
    getInfoContribution() {
      return Promise.resolve([]);
    },
    collectPropertyCompletions(uri, location, currentWord, addValue, isLast, collector) {
      for (const s of suggestionFixtures) {
        const suggestion = {
          label: s.label,
          kind: s.kind,
          insertText: s.insertText,
        };
        if (s.documentation !== undefined) {
          suggestion.documentation = s.documentation;
        }
        if (s.detail !== undefined) suggestion.detail = s.detail;
        if (s.labelDetails !== undefined) {
          suggestion.labelDetails = s.labelDetails;
        }
        collector.add(suggestion);
      }
    },
    collectValueCompletions() {},
    collectDefaultCompletions() {},
  };
}

const contribService = ls.getLanguageService({
  clientCapabilities: ls.ClientCapabilities.LATEST,
  contributions: [buildContribution()],
});
contribService.configure({ validate: false });
const contribCursor = cursorFixture('{|}');
const contribDoc = TextDocument.create(
  'file:///test.json',
  'json',
  1,
  contribCursor.text,
);
const contribJsonDoc = contribService.parseJSONDocument(contribDoc);
const contribResult = await contribService.doComplete(
  contribDoc,
  lspPosition(contribCursor.position),
  contribJsonDoc,
);
const contributionCase = {
  name: 'all_kinds_and_merge',
  text: contribCursor.text,
  position: contribCursor.position,
  suggestions: suggestionFixtures.map(capturedSuggestion),
  items: (contribResult?.items ?? []).map(resultItemToJson),
};

const out = {
  meta: {
    upstream: `vscode-json-languageservice@${pkg.version}`,
    monaco: 'monaco-editor 0.57.0 src/languages/features/json/jsonWorker.ts (ClientCapabilities.LATEST)',
    generatedBy: 'test/monaco/languages/json/tools/capture_completion_markup.mjs',
    generatedAt: new Date().toISOString(),
    notes: [
      'Documentation is normalized to {kind, value} (plain strings become {kind: "plaintext", value}) or null when upstream left it undefined; suggestions also record documentationStringForm so the collector string-vs-object truthiness can be reproduced.',
      'Completion kinds stay numeric LSP values 1..25 (the JSON service itself emits only 9/10/12; the contribution captures all 25).',
      'Capability cases run with ClientCapabilities.LATEST (markdown documentation enabled) and with documentationFormat ["plaintext"] only.',
      'Coordinates are 1-based; the `|` cursor marker is not stored in text.',
    ],
  },
  schemas,
  capabilities: capabilityCases,
  contributions: [contributionCase],
};

fs.writeFileSync(outFile, JSON.stringify(out, null, 2) + '\n');
console.log(`wrote ${path.relative(process.cwd(), outFile)}`);
console.log(`capability cases: ${capabilityCases.length}`);
console.log(`contribution case items: ${contributionCase.items.length}`);
