// batch840 truth harness — wordOperations.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes EditorCommand /
// editor / model / wordTestUtils / services / assert, records per-case command
// operation fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/wordOperations/test/browser/wordOperations.test.ts');
const OUT = path.join(__dirname, 'batch840_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
  if (v instanceof FakeSelection) return [v.sl, v.sc, v.el, v.ec];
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
  static compare() { return 0; }
}
class FakeSelection {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
  equalsSelection() { return true; }
  equals(other) { return true; }
  get type() { return 0; }
}
class FakeModel {
  constructor(text) { this.text = text; env.current.calls.push(['createModel', norm(text)]); }
  getValue() { env.current.calls.push(['getValue']); return String(this.text).replace(/\|/g, ''); }
  getLineContent(n) { return String(this.text).split('\n')[n - 1] || ''; }
  getLineCount() { return String(this.text).split('\n').length; }
  dispose() {}
}
class FakeEditor {
  constructor(model) { this.model = model; }
  getModel() { return this.model; }
  setPosition(pos) { env.current.calls.push(['setPosition', norm(pos)]); }
  setSelections(sels) { env.current.calls.push(['setSelections', norm(sels)]); }
  getSelections() { return []; } // empty -> selection assertions loop 0 times
  getSelection() { return new FakeSelection(1, 1, 1, 1); }
  getPosition() { const s = this.getSelection(); return new FakePosition(s.el, s.ec); }
  setSelection(sel) { env.current.calls.push(['setSelection', norm(sel)]); }
  getValue() { return this.model.getValue(); }
  trigger(source, handlerId, payload) { env.current.calls.push(['trigger', source, handlerId, norm(payload)]); }
  pushUndoStop() { env.current.calls.push(['pushUndoStop']); }
  runCommand(command, payload) { env.current.calls.push(['runCommand', norm(payload)]); if (command && typeof command.run === 'function') command.run(null, this, payload); }
  executeEdits(source, edits) { env.current.calls.push(['executeEdits', source, norm(edits)]); }
  dispose() {}
}
class FakeInstantiationService {
  invokeFunction(cb) { return cb({}); }
  get() {
    return {
      registerLanguage() { return { dispose() {} }; },
      register() { return { dispose() {} }; },
      getLanguageConfiguration: () => ({ brackets: [], getBracketsSupport: () => undefined }),
    };
  }
}
function makeCommand(name) {
  return class {
    runEditorCommand(accessor, editor, payload) {
      env.current.calls.push(['runEditorCommand', name, norm(payload)]);
    }
    run(accessor, editor, payload) {
      env.current.calls.push(['run', name, norm(payload)]);
    }
  };
}
const COMMAND_NAMES = [
  'CursorWordStartLeft', 'CursorWordEndLeft', 'CursorWordLeft',
  'CursorWordStartLeftSelect', 'CursorWordEndLeftSelect', 'CursorWordLeftSelect',
  'CursorWordStartRight', 'CursorWordEndRight', 'CursorWordRight',
  'CursorWordStartRightSelect', 'CursorWordEndRightSelect', 'CursorWordRightSelect',
  'CursorWordAccessibilityLeft', 'CursorWordAccessibilityLeftSelect',
  'CursorWordAccessibilityRight', 'CursorWordAccessibilityRightSelect',
  'DeleteWordLeft', 'DeleteWordStartLeft', 'DeleteWordEndLeft',
  'DeleteWordRight', 'DeleteWordStartRight', 'DeleteWordEndRight',
  'DeleteInsideWord',
];

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} } },
  'platform.js': { isFirefox: false },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'coreCommands.js': { CoreNavigationCommands: {}, CoreEditingCommands: {} },
  'core/position.js': { Position: FakePosition },
  'core/selection.js': { Selection: FakeSelection },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'browser/wordOperations.js': Object.fromEntries(COMMAND_NAMES.map((n) => [n, makeCommand(n)])),
  'wordTestUtils.js': {
    deserializePipePositions: (text) => {
      env.current.calls.push(['deserializePipePositions', text]);
      return [text.replace(/\|/g, ''), []];
    },
    serializePipePositions: (text, positions) => {
      env.current.calls.push(['serializePipePositions', text, norm(positions)]);
      return text;
    },
    testRepeatedActionAndExtractPositions: (text, initialPosition, action, record, stopCondition, options) => {
      env.current.calls.push(['testRepeatedActionAndExtractPositions', text, norm(initialPosition), norm(options)]);
      const editor = new FakeEditor(new FakeModel(text));
      editor.setPosition(initialPosition);
      action(editor);
      const stop = record(editor);
      return [stop];
    },
  },
  'testCodeEditor.js': {
    createTestCodeEditor: (model) => new FakeEditor(model),
    createCodeEditorServices: () => new FakeInstantiationService(),
    withTestCodeEditor: (text, opts, cb) => {
      const editor = new FakeEditor(new FakeModel(text));
      const viewModel = { type: (t) => { env.current.calls.push(['viewModel.type', t]); } };
      cb(editor, viewModel);
    },
    instantiateTestCodeEditor: (services, model) => new FakeEditor(model),
  },
  'testTextModel.js': {
    createTextModel: (text) => new FakeModel(text),
    instantiateTextModel: (services, text) => new FakeModel(text),
  },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  if (id.endsWith('wordOperations.js')) return deps['browser/wordOperations.js'];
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
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'wordOperations.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      s.setupFn();
      try { fn(); s.teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
