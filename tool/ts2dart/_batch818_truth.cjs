// batch818 truth harness — model.modes.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextModel /
// tokenization / registry / EditOperation / assert, records per-case call
// fingerprint + official EXPECTED tokenization lines (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/model.modes.test.ts');
const OUT = path.join(__dirname, 'batch818_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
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
class FakeState {
  constructor(prevLineContent) { this.prevLineContent = prevLineContent; }
  clone() { return new FakeState(this.prevLineContent); }
  equals(other) { return other instanceof FakeState && other.prevLineContent === this.prevLineContent; }
}
const NullState = new FakeState('');

function makeTokenizationSupport(mode) {
  return {
    getInitialState: () => new FakeState(''),
    tokenizeEncoded: (line, hasEOL, state) => {
      env.current.calledFor.push(mode === 1 ? line.charAt(0) : line);
      state.prevLineContent = line;
      return { tokens: new Uint32Array(0), endOffsets: [], state };
    },
  };
}
class FakeModel {
  constructor(text, languageId) {
    this.text = text; this.languageId = languageId;
    this.tokenization = {
      forceTokenization: (n) => { env.current.calls.push(['forceTokenization', n]); },
    };
  }
  getLineCount() { return this.text.split(/\r?\n/).length; }
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); }
  dispose() { env.current.calls.push(['modelDispose']); }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(actual, expected) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'lifecycle.js': { IDisposable: class {}, Disposable: class {} },
  'core/editOperation.js': {
    EditOperation: {
      insert(position, text) { return { kind: 'insert', position: norm(position), text }; },
      delete(range) { return { kind: 'delete', range: norm(range) }; },
    },
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: class {} },
  'languages.js': {
    TokenizationRegistry: {
      register(id, support) { env.current.calls.push(['register', id]); return { dispose() {} }; },
    },
    EncodedTokenizationResult: class {},
  },
  'languages/nullTokenize.js': { NullState },
  'model/textModel.js': { TextModel: FakeModel },
  'testTextModel.js': {
    createTextModel(text, languageId) {
      env.current.calls.push(['createTextModel', text, languageId]);
      // choose tokenization mode by language id
      const mode = languageId === 'modelModeTest1' ? 1 : 2;
      // patch the registered support's tokenizeEncoded via a shared calledFor buffer
      return new FakeModel(text, languageId);
    },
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
function suite(name, fn) {
  const prevSetup = setupFn, prevTeardown = teardownFn;
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn;
  currentSuite.teardownFn = teardownFn;
  setupFn = prevSetup; teardownFn = prevTeardown;
  currentSuite = null;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'model.modes.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [], calledFor: [] };
      s.setupFn();
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      s.teardownFn();
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
