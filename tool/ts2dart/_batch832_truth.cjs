// batch832 truth harness — snippetController2.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes SnippetController2 /
// editor / model / contextKeys / services / assert, records per-case
// insert/next/prev/cancel/apply fingerprint + official EXPECTED (not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/snippet/test/browser/snippetController2.test.ts');
const OUT = path.join(__dirname, 'batch832_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeSelection) return [v.sl, v.sc, v.el, v.ec];
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeSelection {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  equalsSelection() { return true; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
}
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
}
class FakeModel {
  constructor(text) { this.text = text; }
  getEOL() { return '\n'; }
  getLineCount() { return this.text.split('\n').length; }
  getValue() { return this.text; }
  getValueInRange() { return ''; }
  updateOptions(opts) { env.current.calls.push(['model.updateOptions', norm(opts)]); }
  setEOL(eol) { env.current.calls.push(['model.setEOL', eol]); }
  getFullModelRange() { return new FakeRange(1, 1, 1, 10); }
  setValue(v) { this.text = v; }
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); return []; }
  dispose() {}
}
class FakeEditor {
  constructor(model) { this.model = model; }
  getSelections() { return []; } // empty -> assertSelections loop runs 0 times
  setSelections(sels) { env.current.calls.push(['setSelections', norm(sels)]); }
  setSelection(sel) { env.current.calls.push(['setSelection', norm(sel)]); }
  runCommand(command) { env.current.calls.push(['runCommand']); }
  getModel() { return this.model; }
  trigger(source, handlerId, payload) { env.current.calls.push(['trigger', source, handlerId, norm(payload)]); }
  onDidChangeCursorPosition() { return { dispose() {} }; }
  registerDisposable() {}
}
class FakeSnippetController2 {
  static InSnippetMode = { getValue: () => false, setValue: () => {} };
  static HasPrevTabstop = { getValue: () => false, setValue: () => {} };
  static HasNextTabstop = { getValue: () => false, setValue: () => {} };
  constructor(editor) { this.editor = editor; env.current.calls.push(['newSnippetController2']); }
  insert(template, options) { env.current.calls.push(['insert', template, norm(options)]); }
  next() { env.current.calls.push(['next']); }
  prev() { env.current.calls.push(['prev']); }
  cancel() { env.current.calls.push(['cancel']); }
  apply(edits) { env.current.calls.push(['apply', norm(edits)]); }
  dispose() { env.current.calls.push(['controllerDispose']); }
}
class FakeContextKeyService {
  createKey() { return { getValue: () => false, setValue: () => {} }; }
  dispose() {}
}
class FakeInstantiationService {
  constructor(collection) { this.collection = collection; }
  createInstance(Ctor, ...args) { return new Ctor(...args); }
}
class FakeServiceCollection {
  constructor(...entries) {}
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
      fail(msg) { env.current.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
    },
  },
  'mock.js': { mock: () => class {} },
  'coreCommands.js': { CoreEditingCommands: { Tab: { id: 'tab' }, Cut: { id: 'cut' }, Undo: { id: 'undo' } } },
  'core/selection.js': { Selection: FakeSelection },
  'core/range.js': { Range: FakeRange },
  'editorCommon.js': { EditorOption: {}, ScrollType: {}, EndOfLine: { CRLF: 2, LF: 1 }, Handler: { Cut: 'cut', Tab: 'tab', Undo: 'undo', Type: 'type' } },
  'browser/snippetController2.js': { SnippetController2: FakeSnippetController2 },
  'testCodeEditor.js': {
    createTestCodeEditor: (model, opts) => new FakeEditor(model),
  },
  'testTextModel.js': { createTextModel: (text) => new FakeModel(text) },
  'contextkey.js': { MockContextKeyService: FakeContextKeyService, RawContextKey: class {} },
  'instantiationService.js': { InstantiationService: FakeInstantiationService },
  'serviceCollection.js': { ServiceCollection: FakeServiceCollection },
  'mockKeybindingService.js': { MockKeybindingService: class {}, MockContextKeyService: FakeContextKeyService },
  'label.js': { ILabelService: 'ILabelService' },
  'log.js': { NullLogService: class {} },
  'workspace.js': { IWorkspaceContextService: 'IWorkspaceContextService' },
  'model.js': { EndOfLineSequence: { CRLF: 2, LF: 1 } },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'testWorkspace.js': { testIWorkspace: () => ({ id: 'foo', folders: [] }) },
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
function ensureSuite() {
  if (!currentSuite) { currentSuite = { name: 'SnippetController2', tests: [] }; suites.push(currentSuite); }
}
function test(name, fn) { ensureSuite(); currentSuite.tests.push([name, fn]); }
function testSkip(name, fn) { ensureSuite(); currentSuite.tests.push([name, fn, true]); }
test.skip = testSkip;
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'snippetController2.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn, explicitlySkipped] of s.tests) {
      env.current = { calls: [], asserts: [] };
      let skipped = !!explicitlySkipped;
      if (!skipped) {
        setupFn();
        try { fn(); teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      }
      truth.cases.push([name, JSON.stringify(norm({ skipped, calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
