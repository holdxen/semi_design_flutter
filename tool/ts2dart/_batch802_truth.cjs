// Truth harness for batch802: standaloneServices.test.ts (test-file port).
// Loads the REAL TS test body with fakes for services / InMemoryTextModelService
// / model / URI / assert. The 5 InMemoryTextModelService cases run against a
// fake implementing reference-counted model lifecycle; recorded are the API
// call sequences and the official asserted EXPECTED payloads. The 1
// StandaloneKeybindingService case (DOM services) is skipped.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/standalone/test/browser/standaloneServices.test.ts');
const OUT = path.join(__dirname, 'batch802_truth.json');

let env;
function reset() { env = { calls: [], asserts: [] }; }

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (v instanceof FakeModel) return 'model:' + v.value;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) if (typeof v[k] !== 'function') out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

class URI {
  constructor(scheme, path) { this.scheme = scheme; this.path = path; this._s = `${scheme}:${path}`; }
  static parse(s) { const i = s.indexOf(':'); return new URI(s.slice(0, i), s.slice(i + 1)); }
  toString() { return this._s; }
}

// --- fake model with reference-counted dispose -----------------------------
class FakeModel {
  constructor(value, uri) {
    this.value = value; this.uri = uri; this._disposed = false;
    this.refs = 0;
  }
  getValue() { return this.value; }
  isDisposed() { return this._disposed; }
  dispose() { env.calls.push(['modelDispose', this.uri ? this.uri.toString() : 'synthetic']); this._disposed = true; }
}
class FakeModelService {
  constructor() { this.models = []; this.addListeners = []; }
  createModel(value, language, resource) {
    const uri = resource || URI.parse('inmemory:/external');
    const m = new FakeModel(value, uri);
    this.models.push(m);
    env.calls.push(['createModel', value]);
    for (const l of this.addListeners) l(m);
    return m;
  }
  getModel(uri) { return this.models.find((m) => m.uri && m.uri.toString() === uri.toString()); }
  onModelAdded(fn) { this.addListeners.push(fn); return { dispose() {} }; }
}

class FakeResolver {
  constructor(modelService) { this.ms = modelService; this.models = new Map(); }
  async createSyntheticDocument(value) {
    env.calls.push(['createSyntheticDocument', value]);
    const m = new FakeModel(value, URI.parse(`inmemory:/synthetic/${this.models.size}`));
    this.models.set(m.uri.toString(), { model: m, refs: 1 });
    return {
      object: { textEditorModel: m },
      dispose: () => this._release(m.uri.toString()),
    };
  }
  async createModelReference(uri) {
    env.calls.push(['createModelReference', uri.toString()]);
    const entry = this.models.get(uri.toString());
    if (!entry) {
      const m = this.ms.getModel(uri);
      if (!m) throw new Error('Model not found');
      this.models.set(uri.toString(), { model: m, refs: 0 });
    }
    const e = this.models.get(uri.toString());
    e.refs++;
    return {
      object: { textEditorModel: e.model },
      dispose: () => this._release(uri.toString()),
    };
  }
  _release(key) {
    const e = this.models.get(key);
    if (!e) return;
    e.refs--;
    env.calls.push(['refDispose', key, e.refs]);
    if (e.refs <= 0) {
      this.models.delete(key);
      e.model.dispose();
    }
  }
}

const assert = {
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
  ok() { env.asserts.push(['ok']); },
  async rejects(promise, regex) {
    let rejected = false;
    try { await promise; } catch (e) { rejected = /Model not found/.test(e.message); }
    env.asserts.push(['rejects', 'EXPECTED', rejected]);
  },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

const IModelService = { token: 'IModelService' };
class FakeServices {
  constructor() { this.ms = new FakeModelService(); }
  createInstance() { return new FakeResolver(this.ms); }
  get(token) { return this.ms; }
}
class FakeDisposableStore {
  add(o) { return o; }
  dispose() {}
}

const deps = {
  'assert': { default: assert, ...assert },
  'base/common/keyCodes.js': { KeyCode: { F9: 1 } },
  'base/common/lifecycle.js': { DisposableStore: FakeDisposableStore, IReference: class {} },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeDisposableStore() },
  'browser/standaloneCodeEditorService.js': { StandaloneCodeEditorService: class {} },
  'browser/standaloneServices.js': {
    StandaloneCommandService: class {}, StandaloneConfigurationService: class {},
    StandaloneKeybindingService: class {}, StandaloneNotificationService: class {},
  },
  'common/services/inMemoryTextModelService.js': { InMemoryTextModelService: class {} },
  'common/services/resolverService.js': { IResolvedTextEditorModel: class {} },
  'base/common/uri.js': { URI },
  'browser/standaloneThemeService.js': { StandaloneThemeService: class {} },
  'platform/contextkey/browser/contextKeyService.js': { ContextKeyService: class {} },
  'platform/instantiation/common/instantiationService.js': { InstantiationService: class {} },
  'platform/instantiation/common/serviceCollection.js': { ServiceCollection: class {} },
  'platform/keybinding/common/keybinding.js': { IKeyboardEvent: class {} },
  'platform/log/common/log.js': { NullLogService: class {} },
  'platform/telemetry/common/telemetryUtils.js': { NullTelemetryService: class {} },
  'test/common/testTextModel.js': { createModelServices: () => new FakeServices() },
  'common/services/model.js': { IModelService },
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};
const mod = { exports: {} };
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
new Function('require', 'module', 'exports', 'suite', 'test',
  code)(resolver, mod, mod.exports, suite, test);

async function main() {
  const truth = { source: 'standaloneServices.test.ts', cases: [] };
  for (const [name, fn] of cases) {
    reset();
    if (name.includes('issue microsoft/monaco-editor#167')) {
      truth.cases.push([name, JSON.stringify({ skipped: true, asserts: [] })]);
      continue;
    }
    try {
      await fn();
    } catch (e) { /* assert.rejects handles expected errors */ }
    truth.cases.push([name, JSON.stringify(norm({ calls: env.calls, asserts: env.asserts }))]);
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
