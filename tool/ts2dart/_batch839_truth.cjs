// batch839 truth harness — diffComputer.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes DiffComputer /
// Range / model / assert, records per-case assertDiff input + official EXPECTED.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/diff/diffComputer.test.ts');
const OUT = path.join(__dirname, 'batch839_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
  static fromPositions(a, b) { return new FakeRange(a.lineNumber, a.column, b.lineNumber, b.column); }
  static lift(r) { return new FakeRange(r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn); }
}
class FakeDiffComputer {
  constructor(originalLines, modifiedLines, options) {
    env.current.calls.push(['newDiffComputer', norm(originalLines), norm(modifiedLines), norm(options)]);
  }
  computeDiff() { return { changes: [] }; }
}
class FakeModel {
  constructor() {}
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); return []; }
  getValue() { return ''; }
  getLineCount() { return 1; }
  getLineContent(n) { return ''; }
  getValueInRange(r) { return ''; }
  getPositionAt(offset) { return { lineNumber: 1, column: offset + 1 }; }
  dispose() {}
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'uint.js': { Constants: { MAX_SAFE_INT: Number.MAX_SAFE_INTEGER } },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/range.js': { Range: FakeRange },
  'diff/legacyLinesDiffComputer.js': { DiffComputer: FakeDiffComputer },
  'testTextModel.js': { createTextModel: (text) => new FakeModel() },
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
  const prevSuite = currentSuite, prevSetup = setupFn, prevTeardown = teardownFn;
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
  currentSuite = prevSuite; setupFn = prevSetup; teardownFn = prevTeardown;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'diffComputer.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      s.setupFn();
      try { fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
