// batch827 truth harness — getBracketPairsInRange.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes AnnotatedDocument /
// model.bracketPairs / tokenization / assert, records per-case input fingerprint
// + official EXPECTED bracket-pair JSON (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/bracketPairColorizer/getBracketPairsInRange.test.ts');
const OUT = path.join(__dirname, 'batch827_truth.json');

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
  static fromPositions(a, b) { return new FakeRange(a.lineNumber, a.column, b.lineNumber, b.column); }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeAnnotatedDocument {
  constructor(text) {
    this.text = text;
    env.current.calls.push(['newAnnotatedDocument', text]);
  }
  range(sl, sc, el, ec) {
    const r = new FakeRange(sl, sc, el === undefined ? sl : el, ec === undefined ? sc : ec);
    env.current.calls.push(['doc.range', norm(r)]);
    return r;
  }
  position(lineNumber, column) { return new FakePosition(lineNumber, column); }
  get annotations() { return []; }
}
class FakeBracketPair {
  constructor() {}
  map() { return { toArray: () => [] }; }
  toArray() { return []; }
}
class FakeBracketPairs {
  getBracketPairsInRange(range) {
    env.current.calls.push(['getBracketPairsInRange', norm(range)]);
    return new FakeBracketPair();
  }
  getBracketsInRange(range) {
    env.current.calls.push(['getBracketsInRange', norm(range)]);
    return new FakeBracketPair();
  }
  hasUnmatchedClosingBracketAfter(position) {
    env.current.calls.push(['hasUnmatchedClosingBracketAfter', norm(position)]);
    return false;
  }
}
class FakeLineTokens {
  getLanguageId(i) { env.current.calls.push(['getLanguageId', i]); return 1; }
}
class FakeModel {
  constructor(text) {
    this.text = text;
    this.tokenization = {
      getLineTokens: (n) => { env.current.calls.push(['getLineTokens', n]); return new FakeLineTokens(); },
      forceTokenization: (n) => { env.current.calls.push(['forceTokenization', n]); },
    };
    this.bracketPairs = new FakeBracketPairs();
    env.current.calls.push(['createTextModelWithBrackets', text]);
  }
  setValue(v) { env.current.calls.push(['setValue', v]); this.text = v; }
  getFullModelRange() { env.current.calls.push(['getFullModelRange']); return new FakeRange(1, 1, 1, this.text.length + 1); }
  getLineCount() { return this.text.split('\n').length; }
  getLineContent(n) { return this.text.split('\n')[n - 1] || ''; }
  dispose() {}
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': {
    DisposableStore: class { add(x) { return x; } dispose() {} },
    disposeOnReturn: (fn) => { const store = { add(x) { return x; } }; fn(store); },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'encodedTokenAttributes.js': {
    StandardTokenType: { Other: 0, Comment: 1, String: 2, RegEx: 3 },
    MetadataConsts: { LANGUAGEID_OFFSET: 5, TOKEN_TYPE_OFFSET: 8, FOREGROUND_OFFSET: 15 },
  },
  'languages.js': { TokenizationRegistry: { register: () => ({ dispose() {} }) } },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService' },
  'tokenizer.test.js': {
    AnnotatedDocument: FakeAnnotatedDocument,
    bracketPairToJSON: (pair) => ({ level: pair && pair.level, range: '', openRange: '', closeRange: '' }),
    TokenizedDocument: class { constructor() {} getTokenizationSupport() { return {}; } getText() { return ''; } },
    TokenInfo: class {},
  },
  'testTextModel.js': {
    createModelServices: () => ({
      get() {
        return {
          registerLanguage() { return { dispose() {} }; },
          register() { return { dispose() {} }; },
          languageIdCodec: { encodeLanguageId: () => 1 },
        };
      },
    }),
    instantiateTextModel: (services, text) => new FakeModel(text),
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
  const truth = { source: 'getBracketPairsInRange.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
