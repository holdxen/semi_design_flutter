// batch821 truth harness — moveLinesCommand.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes testCommand /
// MoveLinesCommand / Selection / language config, records per-case input
// fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/linesOperations/test/browser/moveLinesCommand.test.ts');
const OUT = path.join(__dirname, 'batch821_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeSelection) return v.toFingerprint();
  if (v instanceof FakeLangConfig) return { kind: v.kind };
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
  toFingerprint() { return [this.sl, this.sc, this.el, this.ec]; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
}
class FakeLangConfig {
  constructor(kind) { this.kind = kind; }
}
class FakeMoveLinesCommand {
  constructor(selection, isDown, autoIndent, langConfig) {
    env.current.command = { isDown, autoIndent };
  }
}
class FakeDisposableStore {
  add(x) { return x; }
  dispose() {}
}
class FakeLanguageService {
  registerLanguage() { return { dispose() {} }; }
  dispose() {}
  _register(x) { return x; }
}

const EditorAutoIndentStrategy = { None: 0, Keep: 1, Brackets: 2, Advanced: 3, Full: 4 };

const deps = {
  'assert': { default: { deepStrictEqual() {}, strictEqual() {}, ok() {} } },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'lifecycle.js': {
    Disposable: class { _register(x) { return x; } dispose() {} },
    DisposableStore: FakeDisposableStore,
  },
  'config/editorOptions.js': { EditorAutoIndentStrategy },
  'core/selection.js': { Selection: FakeSelection },
  'core/range.js': { Range: class {} },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'languages/languageConfiguration.js': { IndentationRule: class {} },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'services/languageService.js': { LanguageService: FakeLanguageService },
  'browser/moveLinesCommand.js': { MoveLinesCommand: FakeMoveLinesCommand },
  'testLanguageConfigurationService.js': {
    TestLanguageConfigurationService: class {
      constructor() { this.kind = 'default'; }
      register(lang, config) { this.kind = JSON.stringify(config); return { dispose() {} }; }
      dispose() {}
    },
  },
  'testCommand.js': {
    testCommand(lines, languageId, selection, commandFactory, expectedLines, expectedSelection) {
      env.current.calls.push([
        'testCommand', norm(lines), languageId, norm(selection),
        norm(expectedLines), norm(expectedSelection),
      ]);
      commandFactory({}, selection);
      const call = env.current.calls[env.current.calls.length - 1];
      call.splice(4, 0, env.current.command);
      env.current.command = null;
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
  const truth = { source: 'moveLinesCommand.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], command: null };
      try { fn(); } catch (e) { env.current.calls.push(['error', e.message]); }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ calls: env.current.calls }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
