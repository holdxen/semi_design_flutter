// batch836 truth harness — ghostTextView.test.ts (font family suites only)
// 2 font-family cases transcribed; 2 async viewport cases skipped.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/inlineCompletions/test/browser/ghostTextView.test.ts');
const OUT = path.join(__dirname, 'batch836_truth.json');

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
const FAKE_STYLE = { textContent: '.ghost-text-decoration-preview { font-family: PLACEHOLDER; }' };
const fakeDocument = {
  createElement: () => ({ remove() {}, appendChild() {}, querySelector: () => null }),
  body: { appendChild() {} },
  head: {
    querySelectorAll: () => [Object.assign({}, FAKE_STYLE)], // fresh object each call
    appendChild() {},
  },
};
class FakeEditor {
  setModel() {}
  updateOptions(opts) { env.current.calls.push(['updateOptions', norm(opts)]); }
  dispose() {}
  onDidChangeModelContent() { return { dispose() {} }; }
}
class FakeInlineSuggestionsView {
  constructor(editor) { env.current.calls.push(['newInlineSuggestionsView']); }
  dispose() {}
}

global.document = fakeDocument;

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'dom.js': { getWindow: () => ({ document: fakeDocument }) },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} }, toDisposable: (fn) => ({ dispose: fn }) },
  'observable.js': { constObservable: (v) => v, observableValue: (name, v) => v },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'codeEditorWidget.js': {
    CodeEditorWidget: class {
      setModel(m) { env.current.calls.push(['setModel']); }
      updateOptions(opts) { env.current.calls.push(['updateOptions', norm(opts)]); }
      dispose() {}
    },
  },
  'fontInfo.js': { EDITOR_FONT_DEFAULTS: { fontFamily: 'Monaco, Menlo, Consolas, monospace' } },
  'textEdit.js': { TextEdit: class {}, TextReplacement: class {} },
  'core/position.js': { Position: class {} },
  'core/range.js': { Range: class {} },
  'textModelEditSource.js': {},
  'testCodeEditor.js': {
    createCodeEditorServices: () => ({
      createInstance: (Ctor, ...args) => new Ctor(...args),
    }),
    createTestCodeEditor: () => new FakeEditor(),
    withAsyncTestCodeEditor: async (text, opts, cb) => await cb(new FakeEditor(), {}, {}),
  },
  'testTextModel.js': { createTextModel: () => ({ dispose() {} }) },
  'provideInlineCompletions.js': {},
  'inlineEditsViewInterface.js': {},
  'inlineEditsInsertionView.js': { InlineEditsInsertionView: class {} },
  'inlineSuggestionsView.js': { InlineSuggestionsView: FakeInlineSuggestionsView },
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

const PURE_SUITE = 'InlineSuggestionsView font family';
async function main() {
  const truth = { source: 'ghostTextView.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      const isPure = s.name === PURE_SUITE;
      env.current = { calls: [], asserts: [] };
      let skipped = !isPure;
      if (isPure) {
        try { await fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ skipped, calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
