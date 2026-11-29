// batch826 truth harness — viewController.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes ViewController /
// ViewModel / services / assert, records per-case input fingerprint + official
// EXPECTED selected text (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/view/viewController.test.ts');
const OUT = path.join(__dirname, 'batch826_truth.json');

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
class FakeModel {
  constructor(text) {
    this.text = text;
    this.tokenization = { forceTokenization: () => {} };
  }
  getValueInRange(range) { env.current.calls.push(['getValueInRange', norm(range)]); return ''; }
  dispose() {}
}
class FakeViewModel {
  constructor(text, tokens) {
    this.model = new FakeModel(text);
    this._text = text;
    this._tokens = tokens;
    env.current.calls.push(['newViewModel', text, norm(tokens)]);
  }
  getSelections() { return [{ startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 1 }]; }
  dispose() {}
  coordinatesConverter = {};
}
class FakeViewController {
  constructor(configuration, viewModel, events, handlers) {
    this.viewModel = viewModel;
  }
  dispatchMouse(args) {
    env.current.calls.push(['dispatchMouse', norm(args.position), args.mouseDownCount]);
  }
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      notStrictEqual(a, b, msg) { env.current.asserts.push(['notStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} }, Disposable: class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'testThemeService.js': { TestThemeService: class {} },
  'coreCommands.js': { NavigationCommandRevealType: { None: 0, Minimal: 1, PreventScroll: 2 } },
  'browser/view/viewController.js': { ViewController: FakeViewController },
  'browser/view/viewUserInputEvents.js': { ViewUserInputEvents: class { constructor() {} } },
  'core/position.js': { Position: FakePosition },
  'encodedTokenAttributes.js': {
    StandardTokenType: { Other: 0, Comment: 1, String: 2, RegEx: 3 },
    MetadataConsts: { LANGUAGEID_OFFSET: 5, TOKEN_TYPE_OFFSET: 8, FOREGROUND_OFFSET: 15, FONT_STYLE_OFFSET: 11 },
  },
  'languages.js': { TokenizationRegistry: { register: () => ({ dispose() {} }) } },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'languages/nullTokenize.js': { NullState: {} },
  'viewModel/monospaceLineBreaksComputer.js': { MonospaceLineBreaksComputerFactory: { create: () => ({}) } },
  'viewModel/viewModelImpl.js': { ViewModel: FakeViewModel },
  'testTextModel.js': {
    createTextModel: () => ({ dispose() {} }),
    instantiateTextModel: (services, text) => new FakeModel(text),
  },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
  'config/testConfiguration.js': { TestConfiguration: class { constructor(opts) { this.options = opts; } } },
  'testCodeEditor.js': {
    withTestCodeEditor: () => {},
    createCodeEditorServices: () => ({
      get() {
        return {
          registerLanguage() { return { dispose() {} }; },
          register() { return { dispose() {} }; },
          languageIdCodec: { encodeLanguageId: () => 1 },
        };
      },
    }),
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
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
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
  const truth = { source: 'viewController.test.ts', cases: [] };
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
