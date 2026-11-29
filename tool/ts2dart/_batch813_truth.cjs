// batch813 truth harness — compressedVirtualizedScrollLayout.test.ts
// Real transpiled TS layout.ts + offsetRange.ts; runs the 4 pure-function cases
// and skips the 7 CompressedVirtualizedScrollView DOM cases.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const TEST = path.join(VS, 'editor/test/browser/widget/compressedVirtualizedScrollLayout.test.ts');
const LAYOUT = path.join(VS, 'editor/browser/widget/multiDiffEditor/compressedVirtualizedScrollLayout.ts');
const OFFSET = path.join(VS, 'editor/common/core/ranges/offsetRange.ts');
const OUT = path.join(__dirname, 'batch813_truth.json');

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v && typeof v.toString === 'function' && v.constructor && v.constructor.name === 'OffsetRange') return v.toString();
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class BugIndicatingError extends Error {}

function load(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}
const errors = { BugIndicatingError };
const offsetMod = load(OFFSET, (id) => {
  if (id.endsWith('errors.js')) return errors;
  throw new Error('offset dep: ' + id);
});
const layoutMod = load(LAYOUT, (id) => {
  if (id.endsWith('errors.js')) return errors;
  if (id.endsWith('offsetRange.js')) return offsetMod;
  throw new Error('layout dep: ' + id);
});

// deterministic LCG used by both truth and replay for the 2000-iteration case
class LCG {
  constructor(seed) { this.s = seed >>> 0; }
  next() { this.s = (Math.imul(this.s, 1664525) + 1013904223) >>> 0; return this.s; }
  nextIntRange(start, endExclusive) { return start + this.next() % (endExclusive - start); }
}

const env = { cases: [], current: null, paged: false };
const deps = {
  'assert': {
    default: {
      deepStrictEqual(actual, expected) {
        env.current.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]);
      },
    },
  },
  'lifecycle.js': { toDisposable: (fn) => ({ dispose: fn }) },
  'dom.js': { Dimension: class {} },
  'async.js': { timeout: () => Promise.resolve() },
  'observable.js': { constObservable: (v) => v, observableValue: () => ({ get() {}, set() {} }), transaction: (fn) => fn() },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'ranges/offsetRange.js': offsetMod,
  'compressedVirtualizedScrollLayout.js': layoutMod,
  'compressedVirtualizedScrollView.js': { CompressedVirtualizedScrollView: class {} },
  'random.js': { Random: { create: (seed) => new LCG(seed) } },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  if (id.endsWith('random.js')) return { Random: { create: (seed) => new LCG(seed) } };
  for (const [suffix, value] of Object.entries(deps)) {
    if (suffix !== 'assert' && id.endsWith(suffix)) return value;
  }
  throw new Error('test dep: ' + id);
}

const code = ts.transpileModule(fs.readFileSync(TEST, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const suites = [];
let currentSuite = null;
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

const PURE_CASES = new Set([
  'describes mixed-height content in complete and rendered coordinates',
  'conserves vertical displacement',
  'keeps transient scroll slack outside logical item ranges',
  'maps a revisioned viewport anchor through simultaneous size edits',
]);

function main() {
  const truth = { source: 'compressedVirtualizedScrollLayout.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      const isPure = PURE_CASES.has(name);
      env.current = { asserts: [] };
      let skipped = !isPure;
      if (isPure) {
        try { fn(); } catch (e) { env.current.asserts.push(['error', null, e.message]); }
      }
      truth.cases.push([name, JSON.stringify(norm({ skipped, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
