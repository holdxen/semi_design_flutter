// Truth harness for batch793: languageService.test.ts (test-file port).
// Loads the REAL TS test body with fakes for LanguageService / URI /
// createModelServices / lifecycle / assert / mocha. Records each test's API
// call journal (selection factory calls, subscriptions, setLanguages, model
// lifecycle) and the official asserted EXPECTED payloads. Fake-produced
// `counts`/`events` values are not compared — only the call sequence and the
// asserted EXPECTED constants (mirrors the batch790 test-file pattern).
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/services/languageService.test.ts');
const OUT = path.join(__dirname, 'batch793_truth.json');

function transpile() {
  return ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

let cases = [];
let setupFn = null, teardownFn = null;
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }

let env;
function reset() { env = { calls: [], asserts: [] }; }

function uriStr(uri) { return uri && uri.__uri !== undefined ? uri.__uri : String(uri); }

class FakeEmitter {
  constructor(owner) { this.owner = owner; this._size = 0; this.listeners = []; }
  event = (listener) => {
    this._size++;
    this.listeners.push(listener);
    const self = this;
    let disposed = false;
    return {
      dispose() {
        if (disposed) return;
        disposed = true;
        self._size--;
        const i = self.listeners.indexOf(listener);
        if (i >= 0) self.listeners.splice(i, 1);
      },
    };
  };
  fire(value) { for (const l of this.listeners.slice()) l(value); }
}

class FakeSelection {
  constructor(ls, id) { this.ls = ls; this.languageId = id; this._subs = []; }
  get onDidChange() {
    const self = this;
    return (listener) => {
      env.calls.push(['sub', self.languageId]);
      const d = self.ls._onDidChange.event(listener);
      self._subs.push(d);
      return d;
    };
  }
}

class FakeLanguageService {
  static instanceCount = 0;
  constructor() {
    FakeLanguageService.instanceCount++;
    this._onDidChange = new FakeEmitter(this);
    this.selections = [];
    const self = this;
    this._registry = { setDynamicLanguages: (langs) => self._applyLanguages(langs) };
  }
  _make(id) { const s = new FakeSelection(this, id); this.selections.push(s); return s; }
  createById(id) { env.calls.push(['createById', id]); return this._make(id); }
  createByMimeType(mime) { env.calls.push(['createByMimeType', mime]); return this._make(mime); }
  createByFilepathOrFirstLine(uri, firstLine) {
    env.calls.push(['createByFilepath', uriStr(uri), firstLine === undefined ? null : firstLine]);
    return this._make(uriStr(uri));
  }
  setLanguages(languages) { this._applyLanguages(languages); }
  _applyLanguages(languages) {
    env.calls.push(['setLanguages', languages.map((l) => l.id)]);
    for (const s of this.selections) {
      const match = languages.find((l) => l.id === s.languageId || l.id === 'testLanguageSelection');
      s.languageId = match ? match.id : 'plaintext';
      s.ls._onDidChange.fire(s.languageId);
    }
  }
  dispose() { FakeLanguageService.instanceCount--; env.calls.push(['lsDispose']); }
}

class TestLanguageService extends FakeLanguageService {}

class FakeURI {
  constructor(s) { this.__uri = s; }
  static parse(s) { return new FakeURI(s); }
  toString() { return this.__uri; }
}

class FakeDisposableStore {
  constructor() { this.items = []; }
  add(o) { this.items.push(o); return o; }
  dispose() { for (const x of this.items) if (x && x.dispose) x.dispose(); this.items = []; }
}
class FakeMutableDisposable {
  constructor() { this._value = null; }
  set value(v) { this._value = v; env.calls.push(['mutableSet']); }
  get value() { return this._value; }
  clear() { if (this._value) this._value.dispose(); this._value = null; env.calls.push(['mutableClear']); }
  dispose() { this.clear(); }
}

const IModelService = { __token: 'IModelService' };
const ILanguageService = { __token: 'ILanguageService' };

function createModelServices() {
  let modelSeq = 0;
  const modelService = {
    createModel(text, selection, uri) {
      env.calls.push(['createModel', uriStr(uri)]);
      return {
        __id: ++modelSeq,
        dispose() { env.calls.push(['disposeModel', uriStr(uri)]); },
      };
    },
    getModels() { return []; },
  };
  return { get: (id) => (id === ILanguageService ? new FakeLanguageService() : modelService) };
}

const assert = {
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
  ok() { env.asserts.push(['ok', 'EXPECTED']); },
};

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (typeof v[k] === 'function') continue;
      out[k] = norm(v[k], seen);
    }
    return out;
  }
  return String(v);
}

function loadModule() {
  const deps = {
    'assert': { default: assert, ...assert },
    'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeDisposableStore() },
    'base/common/lifecycle.js': { DisposableStore: FakeDisposableStore, MutableDisposable: FakeMutableDisposable },
    'base/common/uri.js': { URI: FakeURI },
    'languages/language.js': { ILanguageService, ILanguageExtensionPoint: {} },
    'languages/modesRegistry.js': { PLAINTEXT_LANGUAGE_ID: 'plaintext' },
    'services/model.js': { IModelService },
    'services/languageService.js': { LanguageService: FakeLanguageService },
    'testTextModel.js': { createModelServices },
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return {};
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
    transpile())(resolver, mod, mod.exports, suite, test, setup, teardown);
  return mod.exports;
}

loadModule();
const truth = { source: 'languageService.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  // setup/teardown are suite-level leak hooks; omitted (as in batch790/787).
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({ calls: env.calls, asserts: env.asserts })))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
