// batch830 truth harness — observableCodeEditor.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes editor /
// observableCodeEditor / derivedHandleChanges / withTestCodeEditor / assert,
// records per-case editor operations + official EXPECTED log entries.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/widget/observableCodeEditor.test.ts');
const OUT = path.join(__dirname, 'batch830_truth.json');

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
class FakeEditor {
  constructor() { this.handlers = []; }
  setPosition(pos, source) { env.current.calls.push(['setPosition', norm(pos), source]); }
  trigger(source, handlerId, payload) {
    env.current.calls.push(['trigger', source, handlerId, norm(payload)]);
  }
  onDidChangeModelContent(cb) { this.handlers.push(cb); return { dispose() {} }; }
}
class FakeObservableCodeEditor {
  constructor(editor) {
    this.editor = editor;
    this.selections = {};
    this.versionId = {};
    this.onDidType = {};
  }
  forceUpdate() { env.current.calls.push(['forceUpdate']); }
}
class FakeDerived {
  recomputeInitiallyAndOnChange(disposables) {
    env.current.calls.push(['recomputeInitially']);
  }
  get() { env.current.calls.push(['derived.get']); return ''; }
}

const deps = {
  'assert': {
    deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
    strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
    ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} } },
  'observable.js': {
    derivedHandleChanges: (opts, compute) => new FakeDerived(),
    IObservable: class {},
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'browser/observableCodeEditor.js': {
    observableCodeEditor: (editor) => new FakeObservableCodeEditor(editor),
    ObservableCodeEditor: class {},
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: class { constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; } toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; } } },
  'testCodeEditor.js': {
    withTestCodeEditor: (text, opts, cb) => {
      const editor = new FakeEditor();
      const viewModel = {};
      cb(editor, viewModel);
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
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

function main() {
  const truth = { source: 'observableCodeEditor.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
