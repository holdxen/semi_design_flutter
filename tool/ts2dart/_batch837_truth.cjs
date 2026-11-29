// batch837 truth harness — modelDecorations.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextModel /
// decorations / editOperation / Range / Position / assert, records per-case
// model operation fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/modelDecorations.test.ts');
const OUT = path.join(__dirname, 'batch837_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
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
  static compareRangesUsingStarts(a, b) { return 0; }
  static isIRange(r) { return !!r; }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeModel {
  constructor(text) {
    this.text = text;
    env.current.calls.push(['createTextModel', text]);
  }
  getAllDecorations() { env.current.calls.push(['getAllDecorations']); return []; }
  getLineDecorations(n) {
    env.current.calls.push(['getLineDecorations', n]);
    return [{ options: { className: 'myType' }, range: new FakeRange(1, 1, 1, 1), id: 'id1' }];
  }
  getDecorationsInRange(r) { env.current.calls.push(['getDecorationsInRange', norm(r)]); return []; }
  getDecorationOptions(id) { env.current.calls.push(['getDecorationOptions', id]); return { after: { widthInEm: undefined } }; }
  getDecorationRange(id) { env.current.calls.push(['getDecorationRange', id]); return new FakeRange(1, 1, 1, 1); }
  changeDecorations(cb) {
    env.current.calls.push(['changeDecorations']);
    const accessor = {
      addDecoration: (range, options) => { env.current.calls.push(['addDecoration', norm(range), norm(options)]); return 'id1'; },
      changeDecoration: (id, range) => { env.current.calls.push(['changeDecoration', id, norm(range)]); },
      changeDecorationOptions: (id, options) => { env.current.calls.push(['changeDecorationOptions', id, norm(options)]); },
      removeDecoration: (id) => { env.current.calls.push(['removeDecoration', id]); },
      deltaDecorations: (oldIds, newDecorations) => { env.current.calls.push(['accessor.deltaDecorations', norm(oldIds), norm(newDecorations)]); return newDecorations.map((_, i) => 'id' + i); },
    };
    return cb(accessor);
  }
  deltaDecorations(oldIds, newDecorations) {
    env.current.calls.push(['deltaDecorations', norm(oldIds), norm(newDecorations)]);
    return newDecorations.map((_, i) => 'id' + i);
  }
  removeAllDecorationsWithOwnerId(ownerId) { env.current.calls.push(['removeAllDecorationsWithOwnerId', ownerId]); }
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); }
  setEOL(eol) { env.current.calls.push(['setEOL', eol]); }
  onDidChangeDecorations(cb) { env.current.calls.push(['onDidChangeDecorations']); return { dispose() {} }; }
  dispose() { env.current.calls.push(['modelDispose']); }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/editOperation.js': {
    EditOperation: {
      insert(pos, text) { return { kind: 'insert', position: norm(pos), text }; },
      replace(range, text) { return { kind: 'replace', range: norm(range), text }; },
      delete(range) { return { kind: 'delete', range: norm(range) }; },
    },
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'model.js': {
    EndOfLineSequence: { CRLF: 2, LF: 1 },
    TrackedRangeStickiness: { AlwaysGrowsWhenTypingAtEdges: 0, NeverGrowsWhenTypingAtEdges: 1, GrowsOnlyWhenTypingBefore: 2, GrowsOnlyWhenTypingAfter: 3 },
  },
  'testTextModel.js': { createTextModel: (text) => new FakeModel(text) },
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
let suitePath = [];
function suite(name, fn) {
  const prevSuite = currentSuite, prevSetup = setupFn, prevTeardown = teardownFn, prevPath = suitePath;
  suitePath = [...prevPath, name];
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
  currentSuite = prevSuite; setupFn = prevSetup; teardownFn = prevTeardown; suitePath = prevPath;
}
function test(name, fn) { currentSuite.tests.push([name, fn, suitePath.join(' :: ')]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'modelDecorations.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn, path] of s.tests) {
      env.current = { calls: [], asserts: [] };
      s.setupFn();
      try { fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([path + ' :: ' + name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
