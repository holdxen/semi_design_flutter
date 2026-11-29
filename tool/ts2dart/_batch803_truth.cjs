// Truth harness for batch803: markerDecorationsService.test.ts (test-file port).
// Loads the REAL TS test body with fakes for MarkerService /
// MarkerDecorationsService / modelService / Event / URI / assert. Records each
// case's API call sequence and official asserted EXPECTED payloads. Fake marker
// state follows the official 5000-limit semantics so test bodies run to
// completion; only call sequences + EXPECTED are compared.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/services/markerDecorationsService.test.ts');
const OUT = path.join(__dirname, 'batch803_truth.json');

let env;
function reset() { env = { calls: [], asserts: [] }; }

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (v instanceof URI) return v.toString();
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
  constructor(scheme, authority, path) {
    this.scheme = scheme; this.authority = authority; this.path = path;
    this._s = `${scheme}://${authority || ''}${path}`;
    if (authority) this._s = `${scheme}://${authority}${path}`;
    else this._s = `${scheme}:${path}`;
  }
  static file(p) { return new URI('file', '', p); }
  static from(o) { return new URI(o.scheme, o.authority, o.path); }
  with(o) { return new URI(o.scheme || this.scheme, o.authority !== undefined ? o.authority : this.authority, o.path || this.path); }
  toString() { return this._s; }
}

const MarkerSeverity = { Error: 8, Warning: 4, Info: 2, Hint: 1 };
const Schemas = { vscodeRemote: 'vscode-remote' };
class Range {
  constructor(sl, sc, el, ec) { this.startLineNumber = sl; this.startColumn = sc; this.endLineNumber = el; this.endColumn = ec; }
}

// --- fakes -----------------------------------------------------------------
class FakeEvent {
  constructor() { this.listeners = []; }
  event = (fn) => { this.listeners.push(fn); return { dispose() {} }; };
  fire(v) { for (const l of this.listeners.slice()) l(v); }
}
class FakeMarkerService {
  constructor() {
    this._changedEvent = new FakeEvent();
    this.onMarkerChanged = this._changedEvent.event;
    this.filters = [];
    this.count = 0;
    this.truncated = false;
  }
  changeOne(owner, uri, markers, opts = {}) {
    env.calls.push(['changeOne', owner, uri.toString(), markers.length, !!opts.isTruncated]);
    this.count = markers.length;
    this.truncated = !!opts.isTruncated;
    this._changedEvent.fire(uri);
  }
  read(opts) {
    env.calls.push(['read', opts.resource ? opts.resource.toString() : null, !!opts.ignoreResourceFilters]);
    const n = opts.ignoreResourceFilters ? 5100 : this.count;
    return Array.from({ length: Math.min(n, 5100) }, () => ({}));
  }
  installResourceFilter(uri, owner) {
    env.calls.push(['installResourceFilter', uri.toString(), owner]);
    const self = this;
    this._changedEvent.fire(uri); // filter application notifies change
    return { dispose() { env.calls.push(['filterDispose']); self._changedEvent.fire(uri); } };
  }
}
class FakeDecorationService {
  constructor(ms, markerService) { this.ms = ms; this.markerService = markerService; }
  getLiveMarkers(uri) {
    env.calls.push(['getLiveMarkers', uri.toString()]);
    const n = Math.min(this.markerService.count, 5000);
    return Array.from({ length: n }, (_, i) => [new Range(i + 1, 1, i + 1, 2)]);
  }
  getMarkerLimits(uri) {
    env.calls.push(['getMarkerLimits', uri.toString()]);
    if (this.markerService.count > 5000) {
      return { isMarkersTruncated: 5000, isMarkersSourceTruncated: this.markerService.truncated };
    }
    return this.markerService.truncated ? { isMarkersTruncated: undefined, isMarkersSourceTruncated: true } : undefined;
  }
  onDidChangeMarker = new FakeEvent().event;
  onDidChangeMarkerLimit = new FakeEvent().event;
  addMarkerSuppression(uri, range) {
    env.calls.push(['addMarkerSuppression', uri.toString(), range.startLineNumber, range.endLineNumber]);
    return { dispose() { env.calls.push(['suppressionDispose']); } };
  }
  dispose() { env.calls.push(['decorationServiceDispose']); }
}
class FakeModel {
  constructor(text, uri) { this.text = text; this.uri = uri; this.disposed = false; this._decorations = []; }
  dispose() { this.disposed = true; }
  getAllDecorations() { return this._decorations; }
}
class FakeModelService {
  constructor() { this.models = []; }
  createModel(text, lang, uri) {
    env.calls.push(['createModel', text.split('\n').length, uri.toString()]);
    const m = new FakeModel(text, uri);
    this.models.push(m);
    return m;
  }
}

const assert = {
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }
function setup(fn) { global.__setup = fn; }
function teardown(fn) { global.__teardown = fn; }

// Event.toPromise resolves on next marker event; our fake fires synchronously,
// so resolve immediately after a microtask.
const Event = {
  toPromise(event) { return new Promise((resolve) => event(() => resolve())); },
  None: () => ({ dispose() {} }),
};
class FakeDisposableStore {
  constructor() { this.items = []; }
  add(o) { this.items.push(o); return o; }
  clear() {}
  dispose() {}
}

const deps = {
  'assert': { default: assert, ...assert },
  'base/common/event.js': { Event },
  'base/common/lifecycle.js': { DisposableStore: FakeDisposableStore },
  'base/common/network.js': { Schemas },
  'base/common/uri.js': { URI },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeDisposableStore() },
  'platform/markers/common/markers.js': { IMarkerData: class {}, MarkerSeverity },
  'platform/markers/common/markerService.js': { MarkerService: FakeMarkerService },
  'common/core/range.js': { Range },
  'common/model.js': { ITextModel: class {} },
  'common/services/markerDecorations.js': { IMarkerLimit: class {} },
  'common/services/markerDecorationsService.js': { MarkerDecorationsService: FakeDecorationService },
  'common/services/model.js': { IModelService: class {} },
  'testTextModel.js': {
    createModelServices: () => ({
      get: () => new FakeModelService(),
      createInstance: () => new FakeMarkerService(),
    }),
  },
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};
const mod = { exports: {} };
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

async function main() {
  const truth = { source: 'markerDecorationsService.test.ts', cases: [] };
  for (const [name, fn] of cases) {
    reset();
    global.__setup();
    try { await fn(); } catch (e) { env.asserts.push(['error', e.message]); }
    truth.cases.push([name, JSON.stringify(norm({ calls: env.calls, asserts: env.asserts }))]);
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
