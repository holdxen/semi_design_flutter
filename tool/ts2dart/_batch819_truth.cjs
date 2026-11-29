// batch819 truth harness — wordDistance.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes WordDistance /
// services / model / editor / assert, records call fingerprint + official EXPECTED.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/suggest/test/browser/wordDistance.test.ts');
const OUT = path.join(__dirname, 'batch819_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeCompletionItem) return { label: v.label };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeCompletionItem {
  constructor(position, suggestion, container, provider) {
    this.completion = suggestion;
    this.label = suggestion.label;
  }
}
class FakeWordDistance {
  static async create(service, editor) {
    env.current.calls.push(['WordDistance.create']);
    return new FakeWordDistance();
  }
  distance(pos, completion) {
    env.current.calls.push(['distance', completion.label]);
    // Placeholder values satisfying d1 > d2 === d3 (official assertions).
    if (completion.label === 'a') return 3;
    if (completion.label === 'aa') return 2;
    return 2;
  }
}
class FakeDisposableStore {
  constructor() { this.items = []; }
  clear() { this.items = []; }
  add(x) { this.items.push(x); return x; }
}

const deps = {
  'assert': {
    default: {
      ok(value, msg) { env.current.asserts.push(['ok', 'EXPECTED', true, norm(msg)]); },
    },
  },
  'event.js': { Event: { None: Symbol('none') } },
  'lifecycle.js': { DisposableStore: FakeDisposableStore },
  'uri.js': { URI: { parse: (s) => ({ toString: () => s }) } },
  'mock.js': { mock: () => class {} },
  'core/position.js': { IPosition: class {} },
  'core/range.js': { IRange: class {} },
  'core/wordHelper.js': { DEFAULT_WORD_REGEXP: { source: '\\w+', flags: 'g' } },
  'languages.js': { CompletionItem: class {}, CompletionList: class {} },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'services/editorWebWorker.js': { EditorWorker: class { $acceptNewModel() {} $acceptModelChanged() {} $computeWordRanges() { return Promise.resolve(null); } } },
  'services/editorWorkerService.js': { EditorWorkerService: class { constructor() {} } },
  'services/model.js': { IModelService: 'IModelService' },
  'services/textResourceConfiguration.js': { ITextResourceConfigurationService: 'ITextResourceConfigurationService' },
  'browser/suggest.js': { CompletionItem: FakeCompletionItem },
  'browser/wordDistance.js': { WordDistance: FakeWordDistance },
  'testCodeEditor.js': {
    createCodeEditorServices: () => ({
      get() { return { registerLanguage() { return { dispose() {} }; }, register() { return { dispose() {} }; } }; },
      createInstance() { return { updateOptions() {}, setPosition() {} }; },
    }),
    instantiateTestCodeEditor: () => ({ updateOptions() {}, setPosition() {}, dispose() {} }),
  },
  'testTextModel.js': {
    instantiateTextModel: () => ({
      uri: { toString: () => 'test:///some.path' },
      getLinesContent: () => [],
      getEOL: () => '\n',
      getVersionId: () => 1,
      onDidChangeContent: () => ({ dispose() {} }),
      dispose() {},
    }),
  },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
  'log.js': { NullLogService: class {} },
  'services/languageFeaturesService.js': { LanguageFeaturesService: class {} },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  for (const [suffix, value] of Object.entries(deps)) {
    if (suffix !== 'assert' && id.endsWith(suffix)) return value;
  }
  throw new Error('unresolved dep: ' + id);
}

const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const suites = [];
let currentSuite = null;
let setupFn = () => {}, teardownFn = () => {};
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

async function main() {
  const truth = { source: 'wordDistance.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { await setupFn(); await fn(); await teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
