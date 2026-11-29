// Truth harness for batch780:
// editor/contrib/suggest/browser/suggestInlineCompletions.ts.
// Loads the REAL TypeScript source (transpiled) and supplies fake
// editor/model/tokenization/suggest services. The recorded JSON is replayed by
// test/monaco_batch780_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/suggest/browser/suggestInlineCompletions.ts');
const OUT = path.join(__dirname, 'batch780_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

let env;
function reset() {
  env = {
    journal: [],
    selectedSuggestionInfo: null,
    editors: [],
    quickSuggestions: { other: 'inline', comments: 'inline', strings: 'inline' },
    tokenType: 0,
    wordAtPosition: { word: 'he', startColumn: 1, endColumn: 3 },
    wordUntilPosition: { word: 'he', startColumn: 1, endColumn: 3 },
    leadingLine: 'he',
    completions: { suggestions: [], needsClipboard: false },
    suggestFilterItemKind: 'all',
    memorySelect: 0,
  };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    if (v instanceof Set) return Array.from(v).map(norm);
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (['dispose', 'resolve', 'acquire', 'release', 'provider'].includes(k)) continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

class FakeRange {
  constructor(a, b, c, d) {
    if (typeof a === 'object') {
      this.startLineNumber = a.startLineNumber; this.startColumn = a.startColumn;
      this.endLineNumber = a.endLineNumber; this.endColumn = a.endColumn;
    } else {
      this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d;
    }
  }
  static fromPositions(a, b) { return new FakeRange(a.lineNumber, a.column, b.lineNumber, b.column); }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}

class FakeDisposable { dispose() {} }
class FakeRefCountedDisposable {
  constructor(disposable) { this._d = disposable; }
  acquire() { env.journal.push(['acquire']); }
  release() { env.journal.push(['release']); }
  dispose() {}
}
class FakeSet extends Set {}

function makeModel() {
  return {
    id: 'model',
    tokenization: {
      tokenizeIfCheap: (line) => env.journal.push(['tokenizeIfCheap', line]),
      getLineTokens: () => ({
        findTokenIndexAtOffset: (o) => { env.journal.push(['findTokenIndexAtOffset', o]); return 0; },
        getStandardTokenType: (i) => env.tokenType,
      }),
    },
    getWordAtPosition: (p) => { env.journal.push(['getWordAtPosition', p.lineNumber, p.column]); return env.wordAtPosition; },
    getWordUntilPosition: (p) => { env.journal.push(['getWordUntilPosition', p.lineNumber, p.column]); return env.wordUntilPosition; },
    getValueInRange: (r) => { env.journal.push(['getValueInRange', r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn]); return env.leadingLine; },
  };
}

function makeEditor(model) {
  return {
    id: 'editor',
    getModel: () => model,
    getOption: (o) => {
      if (o === 'quickSuggestions') return env.quickSuggestions;
      if (o === 'suggest') return { showSnippets: env.showSnippets !== false };
      return {};
    },
  };
}

function makeCompletionItems() {
  return env.completions.suggestions.map((s, i) => ({
    id: 'item:' + i,
    score: s.score === undefined ? 100 : s.score,
    editStart: s.editStart || new FakeRange(1, 1, 1, 3),
    editInsertEnd: s.editInsertEnd || new FakeRange(1, 1, 1, 3),
    filterTextLow: s.label.toLowerCase(),
    labelLow: s.label.toLowerCase(),
    completion: {
      id: 'completion:' + i,
      insertText: s.insertText,
      insertTextRules: s.insertAsSnippet ? 4 : 0,
      additionalTextEdits: s.additionalTextEdits || undefined,
      command: s.command || undefined,
      action: s.action || undefined,
      resolve: () => env.journal.push(['resolve', i]),
    },
    resolve: () => env.journal.push(['resolve', i]),
  }));
}

function makeCompletionModel() {
  const items = makeCompletionItems();
  return {
    id: 'completionModel',
    items,
    lineContext: { characterCountDelta: 0 },
    getIncompleteProvider: () => new FakeSet(),
  };
}

function makeCompletions() {
  return {
    id: 'completions',
    items: makeCompletionItems(),
    disposable: new FakeDisposable(),
    needsClipboard: !!env.completions.needsClipboard,
  };
}

const deps = [
  ['base/common/cancellation.js', { CancellationToken: { None: { id: 'none' } } }],
  ['base/common/filters.js', { FuzzyScore: { Default: 0 } }],
  ['base/common/iterator.js', {
    Iterable: {
      slice: (a, s, e) => a.slice(s, e),
      concat: (a, b) => a.concat(b),
    },
  }],
  ['base/common/lifecycle.js', {
    Disposable: class Disposable { constructor() { this._store = { add: (o) => o }; } dispose() {} },
    RefCountedDisposable: FakeRefCountedDisposable,
  }],
  ['browser/editorBrowser.js', {}],
  ['browser/services/codeEditorService.js', {}],
  ['common/config/editorOptions.js', {
    EditorOption: { quickSuggestions: 'quickSuggestions', suggest: 'suggest', snippetSuggestions: 'snippetSuggestions' },
  }],
  ['common/core/editOperation.js', {}],
  ['common/core/position.js', { Position: FakePosition }],
  ['common/core/range.js', { Range: FakeRange }],
  ['common/core/wordHelper.js', {}],
  ['common/editorFeatures.js', { registerEditorFeature: () => {} }],
  ['common/languages.js', {
    CompletionItemInsertTextRule: { InsertAsSnippet: 4 },
    CompletionTriggerKind: { TriggerCharacter: 1 },
  }],
  ['common/model.js', {}],
  ['common/services/languageFeatures.js', {}],
  ['completionModel.js', {
    CompletionModel: class CompletionModel {
      constructor(items, column, lineContext) { this.items = items; this.lineContext = lineContext; }
    },
    LineContext: class LineContext { constructor(leading, delta) { this.leadingLineContent = leading; this.characterCountDelta = delta; } },
  }],
  ['suggest.js', {
    CompletionOptions: class CompletionOptions { constructor(undefinedArg, itemKind, providers) { this.itemKind = itemKind; this.providers = providers; } },
    provideSuggestionItems: async (provider, model, position, options, trigger, token) => {
      env.journal.push(['provideSuggestionItems', norm(trigger)]);
      return makeCompletions();
    },
    QuickSuggestionsOptions: {
      isAllOff: (config) => config.other === 'off' && config.comments === 'off' && config.strings === 'off',
      valueFor: (config, tokenType) => config.other,
    },
  }],
  ['suggestMemory.js', {}],
  ['suggestModel.js', {
    SuggestModel: { createSuggestFilter: () => ({ itemKind: env.suggestFilterItemKind }) },
  }],
  ['wordDistance.js', { WordDistance: { None: { id: 'none' } } }],
  ['clipboardService.js', {}],
];

// Services injected into the constructor.
const languageFeaturesService = {
  inlineCompletionsProvider: {
    register: () => { env.journal.push(['registerProvider']); return new FakeDisposable(); },
  },
  completionProvider: {
    all: () => {
      env.journal.push(['completionProviderAll']);
      return env.triggerCharacters
        ? [{ id: 'p', triggerCharacters: env.triggerCharacters }]
        : [];
    },
  },
};
const clipboardService = { readText: async () => { env.journal.push(['readText']); return ''; } };
const suggestMemoryService = {
  select: (model, position, items) => { env.journal.push(['select', items.length]); return env.memorySelect; },
};
const editorService = { listCodeEditors: () => env.editors };

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) if (id.endsWith(k) || id === k) return v;
    return {};
  });
}

const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal.slice(), result: JSON.parse(JSON.stringify(norm(value))) }]);
}

function makeProvider(mod) {
  return new mod.SuggestInlineCompletions(
    languageFeaturesService, clipboardService, suggestMemoryService, editorService);
}
function makeContext() {
  return {
    triggerKind: 0,
    selectedSuggestionInfo: env.selectedSuggestionInfo,
    includeInlineCompletions: true,
    includeInlineEdits: false,
    requestUuid: 'uuid',
    requestIssuedDateTime: 0,
    earliestShownDateTime: 0,
  };
}
const TOKEN = { id: 'token' };

(async () => {
  await run('selected_suggestion_info', async (mod) => {
    const p = makeProvider(mod);
    env.selectedSuggestionInfo = { source: 'editor' };
    const r = await p.provideInlineCompletions(makeModel(), new FakePosition(1, 3), makeContext(), TOKEN);
    return { result: r === undefined ? 'undefined' : 'defined' };
  });

  await run('no_editor', async (mod) => {
    const p = makeProvider(mod);
    env.editors = [];
    const r = await p.provideInlineCompletions(makeModel(), new FakePosition(1, 3), makeContext(), TOKEN);
    return { result: r === undefined ? 'undefined' : 'defined' };
  });

  await run('quick_suggestions_off', async (mod) => {
    const p = makeProvider(mod);
    env.quickSuggestions = { other: 'off', comments: 'off', strings: 'off' };
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    return { result: r === undefined ? 'undefined' : 'defined' };
  });

  await run('token_type_not_inline', async (mod) => {
    const p = makeProvider(mod);
    env.quickSuggestions = { other: 'off', comments: 'off', strings: 'off' };
    env.tokenType = 1;
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    return { result: r === undefined ? 'undefined' : 'defined' };
  });

  await run('inside_word', async (mod) => {
    const p = makeProvider(mod);
    const model = makeModel();
    env.editors = [makeEditor(model)];
    env.wordAtPosition = { word: 'he', startColumn: 1, endColumn: 3 };
    // position column=2, word.endColumn=3 -> inside word
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 2), makeContext(), TOKEN);
    return { result: r === undefined ? 'undefined' : 'defined' };
  });

  await run('valid_three_items', async (mod) => {
    const p = makeProvider(mod);
    env.completions.suggestions = [
      { insertText: 'hello', label: 'hello' },
      { insertText: 'hell', label: 'hell' },
      { insertText: 'hey', label: 'hey' },
    ];
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    const items = r ? r.items : [];
    return { count: items.length, labels: items.map((i) => i.filterText), journal: env.journal };
  });

  await run('zero_score_skipped', async (mod) => {
    const p = makeProvider(mod);
    env.completions.suggestions = [
      { insertText: 'hello', label: 'hello', score: 100 },
      { insertText: 'none', label: 'none', score: 0 },
    ];
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    const items = r ? r.items : [];
    return { count: items.length, labels: items.map((i) => i.filterText) };
  });

  await run('insert_as_snippet', async (mod) => {
    const p = makeProvider(mod);
    env.completions.suggestions = [
      { insertText: 'hello(${1})', label: 'hello', insertAsSnippet: true },
    ];
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    const items = r ? r.items : [];
    return { count: items.length, insertText: items[0] ? norm(items[0].insertText) : null };
  });

  await run('dispose_inline_completions', async (mod) => {
    const p = makeProvider(mod);
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    env.journal.length = 0;
    if (r) p.disposeInlineCompletions(r);
    return { journal: env.journal };
  });

  await run('handle_item_did_show', async (mod) => {
    const p = makeProvider(mod);
    env.completions.suggestions = [{ insertText: 'hello', label: 'hello' }];
    const model = makeModel();
    env.editors = [makeEditor(model)];
    const r = await p.provideInlineCompletions(model, new FakePosition(1, 3), makeContext(), TOKEN);
    const items = r ? r.items : [];
    env.journal.length = 0;
    if (items.length) p.handleItemDidShow(r, items[0]);
    return { journal: env.journal };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
