// batch841 truth harness — snippetSession.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes SnippetSession /
// editor / model / SnippetParser / services / assert, records per-case
// operation fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/snippet/test/browser/snippetSession.test.ts');
const OUT = path.join(__dirname, 'batch841_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeSelection) return [v.sl, v.sc, v.el, v.ec];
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
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeSelection {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  equalsSelection() { return true; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
}
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  equalsRange() { return true; }
  equalsSelection() { return true; }
}
class FakeModel {
  constructor(text) { this.text = text; }
  getValue() { return this.text; }
  setValue(v) { this.text = v; env.current.calls.push(['setValue', v]); }
  getEOL() { return '\n'; }
  getLineCount() { return this.text.split('\n').length; }
  getLineContent(n) { return this.text.split('\n')[n - 1] || ''; }
  getLineMaxColumn() { return 100; }
  getAllDecorations() { return []; }
  updateOptions(opts) { env.current.calls.push(['updateOptions', norm(opts)]); }
  changeDecorations(cb) {
    env.current.calls.push(['changeDecorations']);
    const accessor = {
      addDecoration: (range, options) => { env.current.calls.push(['addDecoration', norm(range)]); return 'id1'; },
      changeDecoration: (id, range) => {},
      changeDecorationOptions: (id, opts) => {},
      removeDecoration: (id) => {},
    };
    return cb(accessor);
  }
  dispose() {}
}
class FakeEditor {
  constructor(model) { this.model = model; }
  getModel() { return this.model; }
  getSelections() { return []; } // empty -> assertSelections loop 0 times
  setSelections(sels) { env.current.calls.push(['setSelections', norm(sels)]); }
  setSelection(sel) { env.current.calls.push(['setSelection', norm(sel)]); }
  getSelection() { return new FakeSelection(1, 1, 1, 1); }
  trigger(source, handlerId, payload) { env.current.calls.push(['trigger', source, handlerId, norm(payload)]); }
  executeEdits(source, edits) { env.current.calls.push(['executeEdits', source, norm(edits)]); }
  dispose() {}
}
class FakeSnippet {
  parse(input) { env.current.calls.push(['snippet.parse', input]); return { toTextmateString: () => input }; }
  toTextmateString() { return ''; }
}
class FakeSnippetSession {
  static adjustWhitespace(model, position, adjust, snippet) { env.current.calls.push(['adjustWhitespace', norm(position), adjust]); }
  static adjustSelection(model, selection, overwriteBefore, overwriteAfter) {
    env.current.calls.push(['adjustSelection', norm(selection), overwriteBefore, overwriteAfter]);
    return new FakeRange(1, 1, 1, 1);
  }
  static createEditsAndSnippetsFromEdits(model, edits, config) {
    env.current.calls.push(['createEditsAndSnippetsFromEdits', norm(edits)]);
    return {
      edits: [0, 1, 2].map(() => ({ range: new FakeRange(1, 1, 1, 1), text: '', _snippet: {} })),
      snippets: [0, 1].map(() => ({
        isTrivialSnippet: false, _snippet: { walk: (cb) => {} },
        placeholderInfo: { placeholders: [] },
        walk: (cb) => {},
      })),
    };
  }
  constructor(editor, template, variableValues, config) {
    env.current.calls.push(['newSnippetSession', template]);
  }
  insert() { env.current.calls.push(['session.insert']); }
  next() { env.current.calls.push(['session.next']); }
  prev() { env.current.calls.push(['session.prev']); }
  isAtLastPlaceholder() { env.current.calls.push(['isAtLastPlaceholder']); return false; }
  isSelectionWithinPlaceholders() { env.current.calls.push(['isSelectionWithinPlaceholders']); return false; }
  merge(other) { env.current.calls.push(['session.merge']); }
  dispose() {}
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
      doesNotThrow(fn, msg) { env.current.asserts.push(['doesNotThrow', 'EXPECTED', true, norm(msg)]); fn(); },
    },
  },
  'mock.js': { mock: () => class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'core/selection.js': { Selection: FakeSelection },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'snippetParser.js': { SnippetParser: FakeSnippet },
  'snippetSession.js': { SnippetSession: FakeSnippetSession },
  'testCodeEditor.js': { createTestCodeEditor: (model) => new FakeEditor(model) },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class { setLanguageConfiguration() {} } },
  'testTextModel.js': { createTextModel: (text) => new FakeModel(text) },
  'serviceCollection.js': { ServiceCollection: class { constructor(...entries) {} } },
  'label.js': { ILabelService: 'ILabelService' },
  'workspace.js': { IWorkspaceContextService: 'IWorkspaceContextService' },
  'testWorkspace.js': { testIWorkspace: () => ({ id: 'workspace-id', folders: [] }) },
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
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
}
function test(name, fn) {
  if (!currentSuite) { currentSuite = { name: 'SnippetSession', tests: [], setupFn: () => {}, teardownFn: () => {} }; suites.push(currentSuite); }
  currentSuite.tests.push([name, fn, setupFn, teardownFn]);
}
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'snippetSession.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn, tSetup, tTeardown] of s.tests) {
      env.current = { calls: [], asserts: [] };
      (tSetup || (() => {}))();
      try { fn(); (tTeardown || (() => {}))(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
