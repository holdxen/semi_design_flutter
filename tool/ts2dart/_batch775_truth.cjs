// Truth harness for batch775: editor/contrib/suggest/test/browser/suggest.test.ts.
// Loads the REAL TypeScript test body (transpiled by TypeScript) and supplies
// fake modules for lifecycle / uri / position / range / text model / languages /
// suggest (provider registry, options, provideSuggestionItems, comparators) /
// test model / language feature registry / assert / mocha globals.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
// The recorded JSON is replayed verbatim by test/monaco_batch775_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/suggest/test/browser/suggest.test.ts');
const OUT = path.join(__dirname, 'batch775_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
    },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'setup', 'teardown', 'test', code)(
    resolver, mod, mod.exports, suite, setup, teardown, test,
  );
  return mod.exports;
}

// ---------------------------------------------------------------------------
// Mocha globals: collect the real suite's setup / teardown / test bodies.
// ---------------------------------------------------------------------------
let suiteFns = [];
let setupFns = [];
let teardownFns = [];
let cases = [];
let leakChecks = 0;

function suite(name, fn) {
  suiteFns.push([name, fn]);
  fn(); // mocha evaluates the suite body at definition time
}
function setup(fn) {
  setupFns.push(fn);
}
function teardown(fn) {
  teardownFns.push(fn);
}
function test(name, fn) {
  cases.push([name, fn]);
}

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    asserts: [],
    registrations: [],
    disposedModels: 0,
    disposedRegistrations: 0,
    disposableDisposals: 0,
    leakChecks: 0,
  };
}

/** Recursive normalizer applied to every recorded value. */
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.id === 'string') return v.id;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'dispose' || k === 'provider' || k === 'completion') continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

function recordAssert(kind, actual) {
  env.asserts.push([kind, JSON.stringify(norm(actual))]);
}

// `assert` module: record the actual value of every official assert call.
const assertModule = {
  strictEqual(actual, expected) {
    recordAssert('strictEqual', actual);
    if (actual !== expected) {
      throw new Error('strictEqual failed: ' + JSON.stringify(actual) + ' !== ' + JSON.stringify(expected));
    }
  },
  ok(value) {
    recordAssert('ok', value);
    if (!value) throw new Error('ok failed');
  },
};
assertModule.default = assertModule;

// ---------------------------------------------------------------------------
// Fake value objects.
// ---------------------------------------------------------------------------
class FakeURI {
  constructor(scheme, path) {
    this.scheme = scheme;
    this.path = path;
  }
  static parse(value) {
    const at = value.indexOf(':');
    return new FakeURI(value.slice(0, at), value.slice(at + 1));
  }
}

class FakePosition {
  constructor(lineNumber, column) {
    this.lineNumber = lineNumber;
    this.column = column;
  }
  clone() {
    return new FakePosition(this.lineNumber, this.column);
  }
}

class FakeRange {
  constructor(startLineNumber, startColumn, endLineNumber, endColumn) {
    this.startLineNumber = startLineNumber;
    this.startColumn = startColumn;
    this.endLineNumber = endLineNumber;
    this.endColumn = endColumn;
  }
  static fromPositions(one, two) {
    if (!two) two = one;
    return new FakeRange(one.lineNumber, one.column, two.lineNumber, two.column);
  }
  spansMultipleLines() {
    return this.startLineNumber !== this.endLineNumber;
  }
}

const CompletionItemKind = {
  Method: 0, Function: 1, Constructor: 2, Field: 3, Variable: 4, Class: 5,
  Struct: 6, Interface: 7, Module: 8, Property: 9, Event: 10, Operator: 11,
  Unit: 12, Value: 13, Constant: 14, Enum: 15, EnumMember: 16, Keyword: 17,
  Text: 18, Color: 19, File: 20, Reference: 21, Customcolor: 22, Folder: 23,
  TypeParameter: 24, User: 25, Issue: 26, Tool: 27, Snippet: 28,
};

const SnippetSortOrder = { Top: 0, Inline: 1, Bottom: 2 };

class FakeCompletionOptions {
  constructor(
    snippetSortOrder = SnippetSortOrder.Bottom,
    kindFilter = new Set(),
    providerFilter = new Set(),
    providerItemsToReuse = new Map(),
    showDeprecated = true,
  ) {
    this.snippetSortOrder = snippetSortOrder === undefined ? SnippetSortOrder.Bottom : snippetSortOrder;
    this.kindFilter = kindFilter === undefined ? new Set() : kindFilter;
    this.providerFilter = providerFilter === undefined ? new Set() : providerFilter;
    this.providerItemsToReuse = providerItemsToReuse === undefined ? new Map() : providerItemsToReuse;
    this.showDeprecated = showDeprecated;
  }
}

class FakeTextModel {
  constructor(value, languageId, options, uri) {
    this.value = value;
    this.languageId = languageId;
    this.options = options;
    this.uri = uri;
    this.disposed = false;
  }
  getWordAtPosition(position) {
    const lines = this.value.split('\n');
    const line = lines[position.lineNumber - 1];
    if (!line) return null;
    return { word: line, startColumn: 1, endColumn: line.length + 1 };
  }
  dispose() {
    this.disposed = true;
    env.disposedModels++;
  }
}

function selectorMatches(selector, uri) {
  if (selector.scheme && selector.scheme !== uri.scheme) return false;
  if (!selector.pattern) return true;
  const pattern = selector.pattern;
  if (pattern.indexOf('*') < 0) return pattern === uri.path;
  const re = new RegExp('^' + pattern.split('*').map((s) => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '$');
  return re.test(uri.path);
}

class FakeLanguageFeatureRegistry {
  constructor() {
    this.registrations = [];
  }
  register(selector, provider) {
    const registration = {
      selector,
      provider,
      disposed: false,
      dispose() {
        this.disposed = true;
        env.disposedRegistrations++;
      },
    };
    this.registrations.push(registration);
    return registration;
  }
  orderedGroups(model) {
    const matches = this.registrations
      .filter((r) => !r.disposed && selectorMatches(r.selector, model.uri))
      .map((r) => r.provider);
    return matches.length > 0 ? [matches] : [];
  }
}

class FakeDisposableStore {
  dispose() {
    env.disposableDisposals++;
  }
}

function labelOf(completion) {
  return typeof completion.label === 'string' ? completion.label : completion.label.label;
}

function invalidRange(range, position) {
  if (range.insert && range.replace) {
    return range.insert.spansMultipleLines()
      || range.replace.spansMultipleLines()
      || range.insert.startLineNumber !== position.lineNumber
      || range.replace.startLineNumber !== position.lineNumber
      || range.insert.startColumn !== range.replace.startColumn;
  }
  return range.spansMultipleLines() || range.startLineNumber !== position.lineNumber;
}

function defaultComparator(a, b) {
  if (a.sortTextLow && b.sortTextLow) {
    if (a.sortTextLow < b.sortTextLow) return -1;
    if (a.sortTextLow > b.sortTextLow) return 1;
  }
  if (a.textLabel < b.textLabel) return -1;
  if (a.textLabel > b.textLabel) return 1;
  return a.completion.kind - b.completion.kind;
}

function snippetUpComparator(a, b) {
  if (a.completion.kind !== b.completion.kind) {
    if (a.completion.kind === CompletionItemKind.Snippet) return -1;
    if (b.completion.kind === CompletionItemKind.Snippet) return 1;
  }
  return defaultComparator(a, b);
}

function snippetDownComparator(a, b) {
  if (a.completion.kind !== b.completion.kind) {
    if (a.completion.kind === CompletionItemKind.Snippet) return 1;
    if (b.completion.kind === CompletionItemKind.Snippet) return -1;
  }
  return defaultComparator(a, b);
}

function comparatorFor(snippetSortOrder) {
  if (snippetSortOrder === SnippetSortOrder.Top) return snippetUpComparator;
  if (snippetSortOrder === SnippetSortOrder.Bottom) return snippetDownComparator;
  return defaultComparator;
}

async function provideSuggestionItems(
  registry,
  model,
  position,
  options = new FakeCompletionOptions(),
  context = { triggerKind: 0 },
  token = { isCancellationRequested: false },
) {
  position = position.clone();
  const word = model.getWordAtPosition(position);
  const defaultReplaceRange = word
    ? new FakeRange(position.lineNumber, word.startColumn, position.lineNumber, word.endColumn)
    : FakeRange.fromPositions(position);
  const defaultRange = {
    replace: defaultReplaceRange,
    insert: new FakeRange(
      defaultReplaceRange.startLineNumber,
      defaultReplaceRange.startColumn,
      position.lineNumber,
      position.column,
    ),
  };

  const result = [];
  const disposable = new FakeDisposableStore();
  for (const group of registry.orderedGroups(model)) {
    for (const provider of group) {
      if (options.providerFilter.size > 0 && !options.providerFilter.has(provider)) continue;
      const list = await provider.provideCompletionItems(model, position, context, token);
      if (!list) continue;
      for (const suggestion of list.suggestions) {
        if (options.kindFilter.has(suggestion.kind)) continue;
        const range = suggestion.range || defaultRange;
        const sortText = suggestion.sortText || labelOf(suggestion);
        const textLabel = labelOf(suggestion);
        result.push({
          completion: suggestion,
          provider,
          sortTextLow: sortText.toLowerCase(),
          textLabel,
          isInvalid: !textLabel || invalidRange(range, position),
        });
      }
    }
  }
  result.sort(comparatorFor(options.snippetSortOrder));
  return { items: result, disposable };
}

function createTextModel(value, languageId, options, uri) {
  return new FakeTextModel(value, languageId, options, uri);
}

// ---------------------------------------------------------------------------
// Fake modules, addressed by the import suffixes used by the real test file.
// ---------------------------------------------------------------------------
const modules = [
  ['base/common/lifecycle.js', {}],
  ['base/common/uri.js', { URI: FakeURI }],
  ['common/core/position.js', { Position: FakePosition }],
  ['common/core/range.js', { Range: FakeRange }],
  ['common/model/textModel.js', { TextModel: FakeTextModel }],
  ['common/languages.js', { CompletionItemKind }],
  ['browser/suggest.js', {
    CompletionOptions: FakeCompletionOptions,
    provideSuggestionItems,
    SnippetSortOrder,
  }],
  ['test/common/testTextModel.js', { createTextModel }],
  ['common/languageFeatureRegistry.js', { LanguageFeatureRegistry: FakeLanguageFeatureRegistry }],
  ['base/test/common/utils.js', { ensureNoDisposablesAreLeakedInTestSuite() { leakChecks++; } }],
  ['assert', assertModule],
];

function resolver(id) {
  for (const [suffix, value] of modules) {
    if (id === suffix || id.endsWith('/' + suffix)) return value;
  }
  return {};
}

// ---------------------------------------------------------------------------
// Run the real suite bodies, one case per fresh fake environment.
// ---------------------------------------------------------------------------
async function runCase(name, fn) {
  reset();
  for (const setupFn of setupFns) setupFn();
  await new Promise((resolve, reject) => {
    let settled = false;
    const done = (error) => {
      if (settled) return;
      settled = true;
      if (error) reject(error);
      else resolve();
    };
    try {
      const returned = fn(done);
      if (returned && typeof returned.then === 'function') {
        returned.then(() => done(), done);
      } else if (fn.length === 0) {
        done();
      }
    } catch (error) {
      done(error);
    }
  });
  for (const teardownFn of teardownFns) teardownFn();
  return { asserts: env.asserts };
}

(async () => {
  transpile(SRC, resolver);
  if (suiteFns.length !== 1 || cases.length === 0) {
    throw new Error('failed to load the official suite');
  }
  const truth = { cases: [] };
  for (const [name, fn] of cases) {
    truth.cases.push([name, await runCase(name, fn)]);
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
  console.log('assertions:', truth.cases.reduce((n, c) => n + c[1].asserts.length, 0));
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
