// batch823 truth harness — editorWebWorker.test.ts (pure logic cases only)
// 3 ICommonModel cases (offsetAt/positionAt/validatePosition) are transcribed;
// the 24 async/sinon/diff cases are skipped.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/services/editorWebWorker.test.ts');
const OUT = path.join(__dirname, 'batch823_truth.json');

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
class FakeModel {
  constructor(lines, eol) { this.lines = lines; this.eol = eol; }
  offsetAt(pos) { env.current.calls.push(['offsetAt', norm(pos)]); return 0; }
  positionAt(offset) {
    env.current.calls.push(['positionAt', offset]);
    return { lineNumber: 1, column: 1 };
  }
  get uri() { return { toString: () => 'test:file' }; }
}
class FakeWorker {
  constructor() { this._models = new Map(); }
  _getModel(uri) { return this._models.get(uri) || new FakeModel([], '\n'); }
  $acceptNewModel(data) {
    this._models.set(data.url, new FakeModel(data.lines, data.EOL));
  }
  $acceptModelChanged() {}
  $computeMoreMinimalEdits() { return Promise.resolve([]); }
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'errors.js': {
    CancellationError: class {},
    errorHandler: {},
    setUnexpectedErrorHandler: () => {},
  },
  'lifecycle.js': { toDisposable: (fn) => ({ dispose: fn }) },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/position.js': { Position: class {} },
  'core/range.js': { Range: class {}, IRange: class {} },
  'languages.js': { TextEdit: class {} },
  'async.js': { DeferredPromise: class {} },
  'cancellation.js': { CancellationToken: class {} },
  // The test file defines WorkerWithModels extends EditorWorker; fake the base.
  'services/editorWebWorker.js': {
    EditorWorker: FakeWorker,
  },
  'sinon': { stub: () => ({ returns() {}, callsFake() {}, throws() {} }) },
  'timeTravelScheduler.js': { runWithFakedTimers: async (opts, fn) => await fn() },
  'model.js': { DefaultEndOfLine: { LF: 1, CRLF: 2 } },
  'diff/defaultLinesDiffComputer/defaultLinesDiffComputer.js': { DefaultLinesDiffComputer: class { computeDiff() { return { hitTimeout: false }; } } },
  'core/edits/stringEdit.js': { StringEdit: class {} },
  'diff/linesDiffComputer.js': { LinesDiff: class { constructor() {} } },
  'diff/linesDiffWithFallback.js': { LinesDiffWithFallback: class {} },
  'testTextModel.js': { createTextModel: () => ({ dispose() {} }) },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  if (id === 'sinon') return deps['sinon'];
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
function test(name, fn) {
  if (!currentSuite) { currentSuite = { name: 'EditorWebWorker', tests: [], setupFn: () => {}, teardownFn: () => {} }; suites.push(currentSuite); }
  currentSuite.tests.push([name, fn]);
}
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

const PURE_CASES = new Set([
  'ICommonModel#offsetAt',
  'ICommonModel#positionAt',
  'ICommonModel#validatePosition, issue #15882',
]);

async function main() {
  const truth = { source: 'editorWebWorker.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      const isPure = PURE_CASES.has(name);
      env.current = { calls: [], asserts: [] };
      let skipped = !isPure;
      if (isPure) {
        s.setupFn();
        try { await fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      }
      truth.cases.push([name, JSON.stringify(norm({ skipped, calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => { console.error('MAIN ERR', e && e.stack || e); });
