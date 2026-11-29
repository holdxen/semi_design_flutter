// batch838 truth harness — textModelWithTokens.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextModel /
// bracketPairs / tokenization / guides / services / assert, records per-case
// model operation fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/textModelWithTokens.test.ts');
const OUT = path.join(__dirname, 'batch838_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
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
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
  toString() { return `[${this.sl},${this.sc} -> ${this.el},${this.ec}]`; }
  static compareRangesUsingStarts() { return 0; }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeLineTokens {
  getCount() { return 0; }
  getStartOffset(i) { return 0; }
  getEndOffset(i) { return 0; }
  getMetadata(i) { return 0; }
  getLanguageId(i) { return 1; }
  inflate() { return { getCount: () => 0 }; }
}
class FakeModel {
  constructor(text, languageId) {
    this.text = text; this.languageId = languageId;
    this.bracketPairs = {
      matchBracket: (pos) => {
        env.current.calls.push(['matchBracket', norm(pos)]);
        return null;
      },
      getBracketsInRange: (range) => {
        env.current.calls.push(['getBracketsInRange', norm(range)]);
        return [];
      },
      findPrevBracket: (pos) => { env.current.calls.push(['findPrevBracket', norm(pos)]); return null; },
      findNextBracket: (pos) => { env.current.calls.push(['findNextBracket', norm(pos)]); return null; },
    };
    this.tokenization = {
      getLineTokens: (n) => { env.current.calls.push(['getLineTokens', n]); return new FakeLineTokens(); },
      forceTokenization: (n) => { env.current.calls.push(['forceTokenization', n]); },
    };
    this.guides = {
      getLinesIndentGuides: (a, b) => { env.current.calls.push(['getLinesIndentGuides', a, b]); return []; },
      getActiveIndentGuide: (line, a, b) => {
        env.current.calls.push(['getActiveIndentGuide', line, a, b]);
        return { startLineNumber: 1, endLineNumber: 1, indent: 0 };
      },
    };
    env.current.calls.push(['createTextModel', text, languageId]);
  }
  getLineCount() { return this.text.split('\n').length; }
  getLineContent(n) { return this.text.split('\n')[n - 1] || ''; }
  setLanguage(id) { env.current.calls.push(['setLanguage', id]); }
  getLanguageIdAtPosition(pos) { env.current.calls.push(['getLanguageIdAtPosition', norm(pos)]); return 1; }
  updateOptions(opts) { env.current.calls.push(['updateOptions', norm(opts)]); }
  dispose() { env.current.calls.push(['modelDispose']); }
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } clear() {} dispose() {} } },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'languages.js': { TokenizationRegistry: { register: () => ({ dispose() {} }) } },
  'encodedTokenAttributes.js': {
    StandardTokenType: { Other: 0, Comment: 1, String: 2, RegEx: 3 },
    MetadataConsts: { LANGUAGEID_OFFSET: 5, TOKEN_TYPE_OFFSET: 8, FOREGROUND_OFFSET: 15 },
  },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'languages/nullTokenize.js': { NullState: {} },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'core/testLineToken.js': {
    TestLineToken: class { getForeground() { return 0; } },
    TestLineTokenFactory: { inflateArr: () => [] },
  },
  'testTextModel.js': {
    createModelServices: () => ({
      get() {
        return {
          registerLanguage() { return { dispose() {} }; },
          register() { return { dispose() {} }; },
          languageIdCodec: { encodeLanguageId: () => 1 },
          getLanguageConfiguration: () => ({
            brackets: [],
            bracketsNew: { getBracketInfo: (ch) => ({ bracketId: ch, angleBracketSide: 0 }) },
            getBracketsSupport: () => undefined,
            onDidChange: () => ({ dispose() {} }),
          }),
        };
      },
    }),
    instantiateTextModel: (services, text, languageId) => new FakeModel(text, languageId),
    createTextModel: (text, languageId) => new FakeModel(text, languageId),
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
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
  const prevSuite = currentSuite, prevSetup = setupFn, prevTeardown = teardownFn;
  currentSuite = { name, tests: [] };
  setupFn = () => {}; teardownFn = () => {};
  suites.push(currentSuite);
  fn();
  currentSuite.setupFn = setupFn; currentSuite.teardownFn = teardownFn;
  currentSuite = prevSuite; setupFn = prevSetup; teardownFn = prevTeardown;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'textModelWithTokens.test.ts', cases: [] };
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
