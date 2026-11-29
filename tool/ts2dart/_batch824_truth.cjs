// batch824 truth harness — model.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextModel /
// EditOperation / Position / Range / tokenization / assert, records per-case
// API-call fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/model.test.ts');
const OUT = path.join(__dirname, 'batch824_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
  if (v instanceof FakeRange) return [v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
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
class FakeRange {
  constructor(sl, sc, el, ec) {
    this.startLineNumber = sl; this.startColumn = sc;
    this.endLineNumber = el; this.endColumn = ec;
  }
}
class FakeTextModel {
  constructor(text) {
    this.text = text;
    env.current.calls.push(['createTextModel', text]);
  }
  applyEdits(edits) {
    env.current.calls.push(['applyEdits', norm(edits)]);
    return edits.map(() => ({ range: new FakeRange(1, 1, 1, 2) }));
  }
  getValue() { env.current.calls.push(['getValue']); return this.text; }
  getLineCount() { env.current.calls.push(['getLineCount']); return 5; }
  getLineContent(n) { env.current.calls.push(['getLineContent', n]); return ''; }
  getValueInRange(range) { env.current.calls.push(['getValueInRange', norm(range)]); return ''; }
  getValueLengthInRange(range) { env.current.calls.push(['getValueLengthInRange', norm(range)]); return 0; }
  getWordAtPosition(pos) {
    env.current.calls.push(['getWordAtPosition', norm(pos)]);
    return { word: '', startColumn: 1, endColumn: 1 };
  }
  setValue(v) { env.current.calls.push(['setValue', v]); }
  registerViewModel(x) { env.current.calls.push(['registerViewModel', norm(x)]); return { dispose() {} }; }
  unregisterViewModel() { env.current.calls.push(['unregisterViewModel']); }
  dispose() { env.current.calls.push(['modelDispose']); }
}

const LINE1 = 'My First Line';
const LINE2 = '\t\tMy Second Line';
const LINE3 = '    Third Line';
const LINE4 = '';
const LINE5 = '1';

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      fail(msg) { env.current.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': {
    Disposable: class { _register(x) { return x; } dispose() {} },
    DisposableStore: class { add(x) { return x; } clear() {} dispose() {} },
    dispose: (arr) => { for (const x of arr) x.dispose(); },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/editOperation.js': {
    EditOperation: {
      insert(pos, text) { return { kind: 'insert', position: norm(pos), text }; },
      delete(range) { return { kind: 'delete', range: norm(range) }; },
      replace(range, text) { return { kind: 'replace', range: norm(range), text }; },
      replaceMove(range, text) { return { kind: 'replaceMove', range: norm(range), text }; },
    },
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'encodedTokenAttributes.js': {
    MetadataConsts: { FOREGROUND_OFFSET: 15, LANGUAGEID_OFFSET: 5, FONT_STYLE_OFFSET: 11 },
    FontStyle: { NotSet: -1, None: 0, Italic: 1, Bold: 2, Underline: 4, Strikethrough: 8 },
  },
  'languages.js': {
    TokenizationRegistry: { register: () => ({ dispose() {} }) },
    EncodedTokenizationResult: class {},
    NullState: null,
  },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'languages/nullTokenize.js': { NullState: {} },
  'textModelEvents.js': {
    ModelDecorationOptions: {},
    ModelRawLineChanged: class { constructor(change) { this.change = change; } },
    ModelRawFlush: class {},
    ModelRawContentChanged: class {},
    ModelRawContentChangedEvent: class { constructor(e) { this.changes = e; this.eol = 0; this.versionId = 1; this.isFlush = false; } },
    ModelRawLinesInserted: class { constructor(d) { Object.assign(this, d || {}); } },
    ModelRawLinesDeleted: class { constructor(d) { Object.assign(this, d || {}); } },
  },
  'testTextModel.js': {
    createTextModel(text, languageId, opts) { return new FakeTextModel(text); },
    instantiateTextModel(services, text, languageId) { return new FakeTextModel(text); },
    createModelServices() {
      return {
        get() { return { registerLanguage() { return { dispose() {} }; }, register() { return { dispose() {} }; }, languageIdCodec: { encodeLanguageId: (x) => 1 } }; },
        createInstance(Ctor, ...args) {
          // OuterMode/InnerMode use decorator injection; return a placeholder
          // carrying languageId so the test body's assertions can run.
          return { languageId: Ctor.name === 'OuterMode' ? 'outerMode' : 'innerMode', dispose() {} };
        },
      };
    },
  },
  'mock.js': { mock: () => class {} },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  for (const [suffix, value] of Object.entries(deps)) {
    if (suffix !== 'assert' && id.endsWith(suffix)) return value;
  }
  throw new Error('unresolved dep: ' + id);
}

// The TS test body uses module-level LINE1..LINE5 constants in setup; provide them
// by prepending declarations (they are imported from a fixtures file in the real test).
let code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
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
  if (!currentSuite) { currentSuite = { name: 'Editor Model - Model', tests: [], setupFn: () => {}, teardownFn: () => {} }; suites.push(currentSuite); }
  currentSuite.tests.push([name, fn]);
}
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'model.test.ts', cases: [] };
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
