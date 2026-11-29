// batch811 truth harness — modelService.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes ModelService /
// model / textBuffer / config / EditOperation / assert, and records per-case
// input fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/services/modelService.test.ts');
const OUT = path.join(__dirname, 'batch811_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return v.toFingerprint();
  if (v instanceof FakeModel) return { kind: 'model', value: v.value };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeRange {
  constructor(sl, sc, el, ec) {
    this.startLineNumber = sl; this.startColumn = sc;
    this.endLineNumber = el; this.endColumn = ec;
  }
  toFingerprint() {
    return [this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn];
  }
}
class FakeModel {
  constructor(value, uri) {
    this.value = value; this.uri = uri;
    this._options = { defaultEOL: 1 };
    this._version = 1;
  }
  getValue() { return this.value; }
  getOptions() { return this._options; }
  getVersionId() { return this._version; }
  getAlternativeVersionId() { return this._version; }
  pushEditOperations(before, edits, f) {
    env.current.calls.push(['pushEditOperations', norm(edits)]);
    this._version++;
    if (typeof f === 'function') f();
    return [];
  }
  undo() { env.current.calls.push(['undo']); return true; }
  setValue(v) { env.current.calls.push(['setValue', v]); this.value = v; this._version=1; }
  dispose() { env.current.calls.push(['modelDispose', norm(this.uri)]); }
}
class FakeTextBuffer {
  constructor(value, eol) { this.value = value; this.eol = eol; }
}

const DefaultEndOfLine = { LF: 1, CRLF: 2 };

const deps = {
  'assert': {
    default: {
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
      deepStrictEqual(actual, expected) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
    },
  },
  'charCode.js': { CharCode: { a: 97, z: 122 } },
  'platform.js': { isWindows: false },
  'uri.js': {
    URI: {
      file(p) { return { scheme: 'file', path: p }; },
      parse(p) { return { scheme: 'file', path: p }; },
    },
  },
  'core/editOperation.js': {
    EditOperation: {
      replaceMove(range, text) {
        return { operation: 'replaceMove', range: norm(range), text };
      },
    },
  },
  'core/range.js': { Range: FakeRange },
  'core/selection.js': { Selection: FakeRange },
  'core/stringBuilder.js': { StringBuilder: class { constructor(n) { this.parts = []; } appendASCIICharCode(c) { this.parts.push(String.fromCharCode(c)); } build() { return this.parts.join(''); } } },
  'model.js': { DefaultEndOfLine, ITextBuffer: {}, ITextBufferFactory: {}, ITextSnapshot: {} },
  'model/textModel.js': {
    createTextBuffer(value, eol) {
      env.current.calls.push(['createTextBuffer', norm(value), eol]);
      return { disposable: { dispose() {} }, textBuffer: new FakeTextBuffer(value, eol) };
    },
  },
  'services/modelService.js': {
    ModelService: {
      _computeEdits(model, textBuffer) {
        env.current.calls.push(['_computeEdits', model.value, norm(textBuffer.value)]);
        return [];
      },
    },
  },
  'testConfigurationService.js': {
    TestConfigurationService: class {
      setUserConfiguration(key, val, uri) {
        env.current.calls.push(['setUserConfiguration', key, norm(val), norm(uri)]);
      }
    },
  },
  'testTextModel.js': {
    createModelServices(disposables, pairs) {
      env.current.calls.push(['createModelServices', pairs ? pairs.length : 0]);
      return {
        get(token) {
          env.current.calls.push(['serviceGet', String(token)]);
          return {
            createModel(value, lang, uri) {
              env.current.calls.push(['createModel', value, norm(uri)]);
              return new FakeModel(value, uri);
            },
            getModel(uri) {
              env.current.calls.push(['getModel', norm(uri)]);
              return null;
            },
            destroyModel(uri) { env.current.calls.push(['destroyModel', norm(uri)]); },
          };
        },
      };
    },
    createTextModel(text) {
      env.current.calls.push(['createTextModel', text]);
      return new FakeModel(text, null);
    },
  },
  'services/model.js': { IModelService: 'IModelService' },
  'configuration/common/configuration.js': { IConfigurationService: 'IConfigurationService' },
  'instantiationServiceMock.js': { TestInstantiationService: class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'lifecycle.js': {
    DisposableStore: class { add(x) { return x; } dispose() {} },
    disposeOnReturn: (fn) => { const store = { add(x) { return x; }, dispose() {} }; try { fn(store); } finally { store.dispose(); } },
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
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'modelService.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { setupFn(); fn(); teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
