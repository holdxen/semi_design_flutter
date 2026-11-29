// batch833 truth harness — stickyScroll.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes editor / provider /
// services / fakedTimers / assert, records per-case provider operations +
// official EXPECTED StickyLineCandidate[] (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/stickyScroll/test/browser/stickyScroll.test.ts');
const OUT = path.join(__dirname, 'batch833_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeStickyLineCandidate) return [v.lineNumber, v.endLineNumber, v.startIndex, v.endIndex];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeStickyLineCandidate {
  constructor(lineNumber, endLineNumber, startIndex, endIndex) {
    this.lineNumber = lineNumber; this.endLineNumber = endLineNumber;
    this.startIndex = startIndex; this.endIndex = endIndex;
  }
}
class FakeModel {
  constructor(text) { this.text = text; }
  dispose() {}
  getLineCount() { return this.text.split('\n').length; }
}
class FakeEditor {
  getModel() { return new FakeModel(''); }
  onDidScrollChange() { return { dispose() {} }; }
  getScrollTop() { return 0; }
  setScrollTop(v) { env.current.calls.push(['setScrollTop', v]); }
  setHiddenAreas(areas) { env.current.calls.push(['setHiddenAreas', norm(areas)]); }
  registerAndInstantiateContribution(id, Ctor) {
    env.current.calls.push(['registerContribution', id]);
    return new FakeStickyScrollController();
  }
  getLayoutInfo() { return {}; }
  getOption() { return 0; }
  getTopForLineNumber() { return 0; }
  getVisibleRanges() { return []; }
  dispose() {}
}
class FakeStickyLineCandidateProvider {
  constructor(editor, languageService, languageConfigurationService) {
    env.current.calls.push(['newStickyLineCandidateProvider']);
  }
  async update() { env.current.calls.push(['provider.update']); }
  getCandidateStickyLinesIntersecting(range) {
    env.current.calls.push(['getCandidateStickyLinesIntersecting', norm(range)]);
    return [];
  }
  dispose() { env.current.calls.push(['providerDispose']); }
}
class FakeDisposableStore {
  clear() {} add(x) { return x; } dispose() {}
}
class FakeInstantiationService {
  get() { return { documentSymbolProvider: { register: () => ({ dispose() {} }) } }; }
}

class FakeStickyScrollController {
  constructor() {
    this.stickyScrollCandidateProvider = new FakeStickyLineCandidateProvider();
  }
  findScrollWidgetState() {
    env.current.calls.push(['findScrollWidgetState']);
    return { startLineNumbers: [] };
  }
  dispose() { env.current.calls.push(['controllerDispose']); }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'testCodeEditor.js': {
    withAsyncTestCodeEditor: async (model, opts, cb) => {
      await cb(new FakeEditor(), {}, new FakeInstantiationService());
    },
  },
  'stickyScrollController.js': {
    StickyLineCandidateProvider: FakeStickyLineCandidateProvider,
    StickyScrollController: Object.assign(class {}, { ID: 'stickyScroll' }),
  },
  'serviceCollection.js': { ServiceCollection: class { constructor(...entries) {} } },
  'languageFeatures.js': { ILanguageFeaturesService: 'ILanguageFeaturesService' },
  'testTextModel.js': { createTextModel: (text) => new FakeModel(text) },
  'languageFeaturesService.js': { LanguageFeaturesService: class {} },
  'languages.js': {},
  'stickyScrollProvider.js': { StickyLineCandidate: FakeStickyLineCandidate, StickyLineCandidateProvider: FakeStickyLineCandidateProvider },
  'editorOptions.js': { EditorOption: { lineHeight: 19 }, RenderLineNumbersType: {} },
  'log.js': { NullLogService: class {} },
  'contextView.js': { IContextMenuService: 'IContextMenuService' },
  'mock.js': { mock: () => class {} },
  'languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'languageFeatureDebounce.js': { LanguageFeatureDebounceService: class {} },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
  'descriptors.js': { SyncDescriptor: class {} },
  'timeTravelScheduler.js': { runWithFakedTimers: async (opts, fn) => await fn() },
  'environment.js': { IEnvironmentService: 'IEnvironmentService' },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'lifecycle.js': { DisposableStore: FakeDisposableStore },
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
function suite(name, fn) {
  const prevSetup = setupFn, prevTeardown = teardownFn;
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
  setupFn = prevSetup; teardownFn = prevTeardown;
  currentSuite = null;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

async function main() {
  const truth = { source: 'stickyScroll.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      s.setupFn();
      try { await fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
