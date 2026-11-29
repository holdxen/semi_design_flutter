// batch835 truth harness — viewportSemanticTokens.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes Barrier / Emitter /
// services / model / editor / contribution / assert, records the single case's
// call fingerprint + official EXPECTED requestCount (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/semanticTokens/test/browser/viewportSemanticTokens.test.ts');
const OUT = path.join(__dirname, 'batch835_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeBarrier {
  constructor() { this.opened = false; }
  open() { this.opened = true; env.current.calls.push(['barrier.open']); }
  async wait() { env.current.calls.push(['barrier.wait']); return true; }
}
class FakeEmitter {
  constructor() {
    this.event = () => ({ dispose() {} });
    this.listeners = [];
  }
  fire() {
    env.current.calls.push(['emitter.fire']);
    // Simulate the contribution reacting to onDidChange with a refresh request.
    if (env.current.registeredProvider) {
      env.current.registeredProvider.provideDocumentRangeSemanticTokens({}, {}, {});
    }
  }
}
class FakeDisposableStore {
  add(x) { return x; }
  clear() {}
  dispose() {}
}
class FakeTextModel {
  constructor(text, languageId) { this.text = text; this.languageId = languageId; }
  onBeforeAttached() { env.current.calls.push(['onBeforeAttached']); }
  dispose() {}
}
class FakeLanguageFeaturesService {
  constructor() {
    this.documentRangeSemanticTokensProvider = {
      register: (selector, provider) => {
        env.current.calls.push(['registerProvider', selector]);
        env.current.registeredProvider = provider;
        return { dispose() {} };
      },
    };
  }
}
class FakeViewportSemanticTokensContribution {
  constructor(editor) {
    env.current.calls.push(['newViewportSemanticTokensContribution']);
    // Initial request on construction.
    if (env.current.registeredProvider) {
      env.current.registeredProvider.provideDocumentRangeSemanticTokens({}, {}, {});
    }
  }
  dispose() {}
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'async.js': { Barrier: FakeBarrier, timeout: async (ms) => { env.current.calls.push(['timeout', ms]); } },
  'event.js': { Emitter: FakeEmitter, Event: { None: () => ({ dispose() {} }) } },
  'lifecycle.js': { DisposableStore: FakeDisposableStore, Disposable: class {} },
  'mock.js': { mock: () => class {} },
  'timeTravelScheduler.js': { runWithFakedTimers: async (opts, fn) => await fn() },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'languageFeatureDebounce.js': { LanguageFeatureDebounceService: class {} },
  'languageFeatures.js': { ILanguageFeaturesService: 'ILanguageFeaturesService' },
  'languageFeaturesService.js': { LanguageFeaturesService: FakeLanguageFeaturesService },
  'languageService.js': { LanguageService: class { registerLanguage() { return { dispose() {} }; } dispose() {} } },
  'semanticTokensStyling.js': { SemanticTokensStylingService: class {} },
  'semanticTokensStylingService.js': { ISemanticTokensStylingService: 'ISemanticTokensStylingService', SemanticTokensStylingService: class {} },
  'viewportSemanticTokens.js': { ViewportSemanticTokensContribution: FakeViewportSemanticTokensContribution },
  'configuration.js': { IConfigurationService: 'IConfigurationService' },
  'testConfigurationService.js': { TestConfigurationService: class {} },
  'log.js': { NullLogService: class {} },
  'theme.js': { ColorScheme: { DARK: 1 } },
  'themeService.js': { IThemeService: 'IThemeService' },
  'testThemeService.js': { TestThemeService: class { setTheme() {} }, TestColorTheme: class {} },
  'testTextModel.js': { createTextModel: (text, languageId) => new FakeTextModel(text, languageId) },
  'testCodeEditor.js': { createTestCodeEditor: (model, opts) => ({ dispose() {} }) },
  'serviceCollection.js': { ServiceCollection: class { constructor(...entries) {} } },
  'instantiationServiceMock.js': {
    TestInstantiationService: class {
      constructor(collection) {}
      createInstance(Ctor, ...args) { return new Ctor(...args); }
    },
  },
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
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
  currentSuite = null;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

async function main() {
  const truth = { source: 'viewportSemanticTokens.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [], registeredProvider: null };
      s.setupFn();
      try { await fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
