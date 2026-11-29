// batch814 truth harness — tokenStore.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TokenStore/nodes/
// TextModel/assert, and records per-case API-call fingerprint + official EXPECTED
// (actual not compared). Verification target: test body 1:1.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/tokenStore.test.ts');
const OUT = path.join(__dirname, 'batch814_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeNode) return { kind: v.kind, length: v.length, token: v.token };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
// Universal node: any depth of children access returns a node-like object.
class FakeNode {
  constructor(kind, length, token) {
    this.kind = kind; this.length = length; this.token = token;
    const self = this;
    this._children = [];
    this.children = new Proxy(this._children, {
      get(target, prop) {
        if (prop === 'length') return target.length;
        if (typeof prop === 'string' && /^\d+$/.test(prop)) {
          const idx = Number(prop);
          while (target.length <= idx) target.push(new FakeNode('list', 1, 0));
          return target[idx];
        }
        return Reflect.get(target, prop);
      },
    });
  }
}
class FakeTokenStore {
  constructor(textModel) {
    this.length = textModel.getValueLength();
    this.root = new FakeNode('leaf', this.length, 0);
    env.current.calls.push(['newTokenStore', this.length]);
  }
  buildStore(tokens, quality) {
    env.current.calls.push(['buildStore', norm(tokens), quality]);
    this.root = new FakeNode('list', tokens.reduce((s, t) => s + t.length, 0), 0);
  }
  update(offset, tokens, quality) {
    env.current.calls.push(['update', offset, norm(tokens), quality]);
  }
  delete(offset, length) {
    env.current.calls.push(['delete', offset, length]);
  }
  getTokensInRange(start, end) {
    env.current.calls.push(['getTokensInRange', start, end]);
    return [];
  }
}

const TokenQuality = { None: 0, ViewportGuess: 1, EditGuess: 2, Accurate: 3 };
const deps = {
  'assert': {
    default: {
      ok(value) { env.current.asserts.push(['ok', 'EXPECTED', value ? true : 'falsy']); },
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
      deepStrictEqual(actual, expected) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'tokenStore.js': {
    TokenStore: FakeTokenStore,
    LeafNode: FakeNode,
    ListNode: FakeNode,
    TokenQuality,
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
  const truth = { source: 'tokenStore.test.ts', cases: [] };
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
