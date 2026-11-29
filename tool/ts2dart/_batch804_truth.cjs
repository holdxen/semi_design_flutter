// batch804 truth harness — indentationLineProcessor.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes the SUT + editor/model,
// and records the API-call fingerprint + official EXPECTED per case (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/indentation/test/browser/indentationLineProcessor.test.ts');
const OUT = path.join(__dirname, 'batch804_truth.json');

const env = { calls: [], asserts: [] };
function reset() { env.calls.length = 0; env.asserts.length = 0; }
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (v instanceof FakeRange) return [v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

class FakeRange {
  constructor(sl, sc, el, ec) {
    this.startLineNumber = sl; this.startColumn = sc;
    this.endLineNumber = el; this.endColumn = ec;
  }
  getStartPosition() { return { lineNumber: this.startLineNumber, column: this.startColumn }; }
  getEndPosition() { return { lineNumber: this.endLineNumber, column: this.endColumn }; }
  isEmpty() { return this.startLineNumber === this.endLineNumber && this.startColumn === this.endColumn; }
}
class FakeDisposable { dispose() {} }
class FakeStore {
  constructor() { this.items = []; }
  add(x) { this.items.push(x); return x; }
}
class FakeModel {
  constructor(text, languageId) {
    this.text = text;
    this.lines = text.split('\n');
    this.languageId = languageId;
    this.tokenization = { forceTokenization() {}, getLineTokens() { return {}; } };
  }
  getLineContent(n) { return this.lines[n - 1] || ''; }
  getLineMaxColumn(n) { return (this.lines[n - 1] || '').length + 1; }
}
class FakeProcessedContext {
  constructor() {
    const mk = () => ({ getLineContent: () => 'PLACEHOLDER' });
    this.beforeRangeProcessedTokens = mk();
    this.afterRangeProcessedTokens = mk();
    this.previousLineProcessedTokens = mk();
  }
}
class FakeIndentationContextProcessor {
  constructor(model, langConfigService) {
    env.calls.push(['newIndentationContextProcessor', model.languageId]);
    this.model = model;
  }
  getProcessedTokenContextAroundRange(range) {
    env.calls.push(['getProcessedTokenContextAroundRange', norm(range)]);
    return new FakeProcessedContext();
  }
}
class FakeProcessedIndentRulesSupport {
  constructor(model, indentRulesSupport, langConfigService) {
    env.calls.push(['newProcessedIndentRulesSupport', model.languageId]);
  }
  shouldIncrease(n, newIndentation) { env.calls.push(['shouldIncrease', n, norm(newIndentation)]); return false; }
  shouldDecrease(n, newIndentation) { env.calls.push(['shouldDecrease', n, norm(newIndentation)]); return false; }
  shouldIgnore(n, newIndentation) { env.calls.push(['shouldIgnore', n, norm(newIndentation)]); return false; }
  shouldIndentNextLine(n, newIndentation) { env.calls.push(['shouldIndentNextLine', n, norm(newIndentation)]); return false; }
}

const ILanguageConfigurationService = 'ILanguageConfigurationService';
const ILanguageService = 'ILanguageService';
const Language = { TypeScript: 'typescript', JavaScript: 'javascript' };
const langConfigService = {
  getLanguageConfiguration(languageId) {
    env.calls.push(['getLanguageConfiguration', languageId]);
    return { indentRulesSupport: { shouldIncrease() {}, shouldDecrease() {}, shouldIndentNextLine() {} } };
  },
};
const instantiationService = { get(token) { env.calls.push(['instGet', token]); return langConfigService; } };

const deps = {
  'assert': {
    default: {
      strictEqual(actual, expected) { env.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
      fail(msg) { env.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
    },
    strictEqual(actual, expected) { env.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
    fail(msg) { env.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeStore() },
  'encodedTokenAttributes.js': { StandardTokenType: { Other: 0, Comment: 1, String: 2, RegEx: 3 } },
  'languageConfigurationRegistry.js': { ILanguageConfigurationService },
  'indentationLineProcessor.js': {
    IndentationContextProcessor: FakeIndentationContextProcessor,
    ProcessedIndentRulesSupport: FakeProcessedIndentRulesSupport,
  },
  'indentation.test.js': {
    Language,
    StandardTokenTypeData: {},
    registerLanguage(languageService, languageId) { env.calls.push(['registerLanguage', languageId]); return new FakeDisposable(); },
    registerLanguageConfiguration(service, languageId) { env.calls.push(['registerLanguageConfiguration', languageId]); return new FakeDisposable(); },
    registerTokenizationSupport(instService, tokens, languageId) {
      env.calls.push(['registerTokenizationSupport', languageId,
        tokens.map((line) => line.map((t) => [t.startIndex, t.standardTokenType]))]);
      return new FakeDisposable();
    },
  },
  'testCodeEditor.js': {
    withTestCodeEditor(model, opts, callback) {
      env.calls.push(['withTestCodeEditor', norm(opts)]);
      callback({}, {}, instantiationService);
    },
  },
  'testTextModel.js': {
    createTextModel(text, languageId, opts) {
      env.calls.push(['createTextModel', text.split('\n'), languageId, norm(opts)]);
      return new FakeModel(text, languageId);
    },
  },
  'core/range.js': { Range: FakeRange },
  'serviceCollection.js': { ServiceCollection: class { constructor(...pairs) { env.calls.push(['newServiceCollection', pairs.length]); } } },
  'languageService.js': { LanguageService: class {} },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
  'languages/language.js': { ILanguageService },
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
function suite(name, fn) { currentSuite = { name, setup: null, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function setup(fn) { currentSuite.setup = fn; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, () => {});

async function main() {
  const truth = { source: 'indentationLineProcessor.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      reset();
      if (s.setup) s.setup();
      try { await fn(); } catch (e) { env.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.calls, asserts: env.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
