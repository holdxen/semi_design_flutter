// batch825 truth harness — tokensStore.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextModel /
// tokenization / SparseTokensStore / etc., records per-case API-call fingerprint
// + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/tokensStore.test.ts');
const OUT = path.join(__dirname, 'batch825_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (v instanceof FakeLineTokens) return { lineTokens: true, text: v.text };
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
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeLineTokens {
  constructor(tokens, text, codec) { this.tokens = tokens; this.text = text; this.codec = codec; }
  getCount() { return 0; }
  getStartOffset(i) { return 0; }
  getEndOffset(i) { return 0; }
  getMetadata(i) { return 0; }
  withInserted() { return new FakeLineTokens(new Uint32Array(0), this.text, this.codec); }
  getLineContent() { return this.text; }
}
class FakeTokenization {
  constructor() { this.lineTokens = new FakeLineTokens(new Uint32Array(0), '', null); }
  setSemanticTokens(tokens, append) { env.current.calls.push(['setSemanticTokens', norm(tokens), append]); }
  getLineTokens(n) { env.current.calls.push(['getLineTokens', n]); return this.lineTokens; }
}
class FakeModel {
  constructor(text, languageId, opts, uri) {
    this.text = text; this.languageId = languageId; this.uri = uri;
    this.tokenization = new FakeTokenization();
    env.current.calls.push(['createTextModel', text, norm(uri)]);
  }
  getLineCount() { return this.text.split('\n').length; }
  getLineContent(n) { return this.text.split('\n')[n - 1] || ''; }
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); }
  getWordAtPosition(pos) { env.current.calls.push(['getWordAtPosition', norm(pos)]); return null; }
  dispose() { env.current.calls.push(['modelDispose']); }
}
class FakeSparseMultilineTokens {
  static create(baseLine, tokens) { return new FakeSparseMultilineTokens(baseLine, tokens); }
  constructor(baseLine, tokens) { this.baseLine = baseLine; this.tokens = tokens; }
  isEmpty() { return true; }
  getRange() { return new FakeRange(1, 1, 1, 1); }
}
class FakeSparseTokensStore {
  constructor() { env.current.calls.push(['newSparseTokensStore']); }
  set(pieces, append) { env.current.calls.push(['store.set', norm(pieces), append]); }
  setPartial(range, pieces) { env.current.calls.push(['store.setPartial', norm(range), norm(pieces)]); }
  addSparseTokens(lineNumber, lineTokens) { env.current.calls.push(['store.addSparseTokens', lineNumber, norm(lineTokens)]); return lineTokens; }
  acceptEdit(range, text, eolCount) { env.current.calls.push(['store.acceptEdit', norm(range), text, eolCount]); }
  isEmpty() { env.current.calls.push(['store.isEmpty']); return true; }
}

const MetadataConsts = {
  FOREGROUND_OFFSET: 15, SEMANTIC_USE_FOREGROUND: 1 << 24,
  LANGUAGEID_OFFSET: 5, FONT_STYLE_OFFSET: 11,
};
const TokenMetadata = {
  getForeground: (m) => (m & (0xFF << MetadataConsts.FOREGROUND_OFFSET)) >>> MetadataConsts.FOREGROUND_OFFSET,
};

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} }, Disposable: class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'encodedTokenAttributes.js': { ColorId: {}, FontStyle: {}, MetadataConsts, TokenMetadata },
  'languages/languageConfigurationRegistry.js': { ILanguageConfigurationService: 'ILanguageConfigurationService', LanguageConfigurationService: class {} },
  'services/languagesRegistry.js': { LanguageIdCodec: class {} },
  'tokens/lineTokens.js': { LineTokens: FakeLineTokens },
  'tokens/sparseMultilineTokens.js': { SparseMultilineTokens: FakeSparseMultilineTokens },
  'tokens/sparseTokensStore.js': { SparseTokensStore: FakeSparseTokensStore },
  'testTextModel.js': {
    createTextModel(text, languageId, opts, uri) { return new FakeModel(text, languageId, opts, uri); },
    instantiateTextModel(services, text, languageId) { return new FakeModel(text, languageId); },
    createModelServices() {
      return {
        get() { return { registerLanguage() { return { dispose() {} }; }, register() { return { dispose() {} }; }, languageIdCodec: { encodeLanguageId: (x) => 1 } }; },
        createInstance(Ctor, ...args) { return new Ctor(...args); },
      };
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
  const truth = { source: 'tokensStore.test.ts', cases: [] };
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
