// batch820 truth harness — indentation.test.ts (pure data suites only)
// Handles the 10 testIndentationToSpaces/TabsCommand cases via fake testCommand;
// the 42 withTestCodeEditor interactive cases are skipped.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/indentation/test/browser/indentation.test.ts');
const OUT = path.join(__dirname, 'batch820_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeSelection) return v.toFingerprint();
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
class FakeCommand {
  constructor(kind, selection, tabSize) {
    this.kind = kind; this.tabSize = tabSize;
    env.current.command = { kind, tabSize };
  }
}

const deps = {
  'assert': { default: { deepStrictEqual() {}, strictEqual() {}, ok() {} } },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/selection.js': { Selection: FakeSelection },
  'core/range.js': { Range: class {} },
  'editorCommon.js': { ICommand: class {} },
  'encodedTokenAttributes.js': { ColorId: {}, MetadataConsts: { FOREGROUND_OFFSET: 15 } },
  'languages.js': { EncodedTokenizationResult: class {}, TokenizationRegistry: { register: () => ({ dispose() {} }) } },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'instantiationServiceMock.js': { TestInstantiationService: class {} },
  'testTextModel.js': { createTextModel: () => ({ dispose() {}, getLineCount: () => 1, tokenization: { forceTokenization() {} } }) },
  'browser/indentation.js': {
    IndentationToSpacesCommand: class extends FakeCommand { constructor(sel, tabSize) { super('spaces', sel, tabSize); } },
    IndentationToTabsCommand: class extends FakeCommand { constructor(sel, tabSize) { super('tabs', sel, tabSize); } },
  },

  // indentation.test.ts imports testCommand from ../../test/browser/testCommand.js
  'test/browser/testCommand.js': {
    testCommand(lines, languageId, selection, commandFactory, expectedLines, expectedSelection) {
      env.current.calls.push([
        'testCommand', norm(lines), languageId, norm(selection),
        norm(expectedLines), norm(expectedSelection),
      ]);
      // Execute the factory so the command constructor records kind/tabSize.
      commandFactory({}, selection);
      env.current.calls[env.current.calls.length - 1].splice(4, 0, env.current.command);
      env.current.command = null;
    },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} }, IDisposable: class {}, Disposable: class {} },
  'network.js': { Schemas: {} },
  'observable.js': { observableValue: () => ({}) },
  'configuration/testConfigurationService.js': { TestConfigurationService: class {} },
  'theme/test/common/testThemeService.js': { TestThemeService: class {}, TestColorTheme: class {} },
  'theme/common/themeService.js': { ColorScheme: { DARK: 1 } },
  'nullTokenize.js': { NullState: class {} },
  'testCodeEditor.js': { withTestCodeEditor: (text, opts, cb) => {} },
  'indentationRules.js': { testIndentationRules: {} },
  'onEnterRules.js': { testOnEnterRules: {} },
  'cursorTypeOperations.js': {},
  'bracketRules.js': { testBracketRules: {} },
  'autoClosingPairsRules.js': { testAutoClosingPairsRules: {} },
  'services/languageService.js': { LanguageService: class {} },
  'serviceCollection.js': { ServiceCollection: class {} },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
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
test.skip = (name, fn) => { currentSuite.tests.push([name, fn, true]); };
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

const PURE_SUITES = new Set([
  'Change Indentation to Spaces - TypeScript/Javascript',
  'Change Indentation to Tabs -  TypeScript/Javascript',
]);

function main() {
  const truth = { source: 'indentation.test.ts', cases: [] };
  for (const s of suites) {
    const isPure = PURE_SUITES.has(s.name);
    for (const [name, fn, explicitlySkipped] of s.tests) {
      env.current = { calls: [], command: null };
      let skipped = !isPure || !!explicitlySkipped;
      if (isPure) {
        try { fn(); } catch (e) { env.current.calls.push(['error', e.message]); }
      }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ skipped, calls: env.current.calls }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
