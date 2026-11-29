// batch834 truth harness — smartSelect.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes modelService /
// provideSelectionRanges / registry / Position / Range / URI / assert,
// records per-case input fingerprint + official EXPECTED range strings.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/smartSelect/test/browser/smartSelect.test.ts');
const OUT = path.join(__dirname, 'batch834_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
}
class FakeModel {
  constructor(text, languageSelector, uri) {
    this.text = text;
    env.current.calls.push(['createModel', text, norm(uri)]);
  }
  getPositionAt(offset) { return new FakePosition(1, offset + 1); }
  getValue() { return this.text; }
  dispose() {}
}
class FakeModelService {
  createModel(text, selector, uri) { return new FakeModel(text, selector, uri); }
  destroyModel(uri) { env.current.calls.push(['destroyModel', norm(uri)]); }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'cancellation.js': { CancellationToken: { None: {} } },
  'event.js': { Event: { None: {} } },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} } },
  'uri.js': {
    URI: {
      file: (p) => ({ toString: () => 'file://' + p }),
      parse: (p) => ({ toString: () => p }),
    },
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'services/model.js': { IModelService: 'IModelService' },
  'bracketSelections.js': {
    BracketSelectionRangeProvider: Object.assign(class {
      async provideSelectionRanges(model, positions, token) {
        env.current.calls.push(['bracketProvider.provideSelectionRanges', norm(model.text), norm(positions)]);
        return [[]];
      }
    }, { _maxDuration: 100 }),
  },
  'smartSelect.js': {
    provideSelectionRanges: async (providers, model, positions, options, token) => {
      env.current.calls.push(['provideSelectionRanges', norm(positions), norm(options)]);
      return [[new FakeRange(1, 1, 1, 1)]];
    },
  },
  'wordSelections.js': {
    WordSelectionRangeProvider: class {
      async provideSelectionRanges(model, positions, token) {
        env.current.calls.push(['wordProvider.provideSelectionRanges', norm(model.text), norm(positions)]);
        return [[]];
      }
    },
  },
  'testTextModel.js': {
    createModelServices: () => ({
      get() {
        return {
          createModel: (text, selector, uri) => new FakeModel(text, selector, uri),
          destroyModel: (uri) => env.current.calls.push(['destroyModel', norm(uri)]),
          registerLanguage() { return { dispose() {} }; },
          register() { return { dispose() {} }; },
        };
      },
    }),
  },
  'modes/supports/onEnterRules.js': { javascriptOnEnterRules: [] },
  'languageFeatureRegistry.js': {
    LanguageFeatureRegistry: class { register() { return { dispose() {} }; } },
  },
  'languages/language.js': { ILanguageService: 'ILanguageService', StaticLanguageSelector: class {} },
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
let suiteSetupFn = () => {}, suiteTeardownFn = () => {};
function suite(name, fn) {
  const prev = { setupFn, teardownFn, suiteSetupFn, suiteTeardownFn };
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {}; suiteSetupFn = () => {}; suiteTeardownFn = () => {};
  suites.push(currentSuite);
  fn();
  Object.assign(currentSuite, { setupFn, teardownFn, suiteSetupFn, suiteTeardownFn });
  Object.assign({ setupFn, teardownFn, suiteSetupFn, suiteTeardownFn }, prev);
  setupFn = prev.setupFn; teardownFn = prev.teardownFn;
  suiteSetupFn = prev.suiteSetupFn; suiteTeardownFn = prev.suiteTeardownFn;
  currentSuite = null;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
function suiteSetup(fn) { suiteSetupFn = fn; }
function suiteTeardown(fn) { suiteTeardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown', 'suiteSetup', 'suiteTeardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown, suiteSetup, suiteTeardown);

async function main() {
  const truth = { source: 'smartSelect.test.ts', cases: [] };
  for (const s of suites) {
    s.suiteSetupFn();
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      s.setupFn();
      try { await fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
    s.suiteTeardownFn();
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
