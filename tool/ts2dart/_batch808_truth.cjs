// batch808 truth harness — textToHtmlTokenizer.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes tokenizer/lifecycle/
// registry/model services, and records per-case input fingerprint + official EXPECTED HTML.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/modes/textToHtmlTokenizer.test.ts');
const OUT = path.join(__dirname, 'batch808_truth.json');

const FOREGROUND_OFFSET = 15;
const FONT_STYLE_OFFSET = 11;
const FontStyle = { NotSet: -1, None: 0, Italic: 1, Bold: 2, Underline: 4, Strikethrough: 8 };
const MetadataConsts = { FOREGROUND_OFFSET, FONT_STYLE_OFFSET };

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeLineToken) return [v.endIndex, v.metadata];
  if (v instanceof FakeLineTokens) return v.tokens.map((t) => norm(t));
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

class FakeLineToken {
  constructor(endIndex, metadata) { this.endIndex = endIndex; this.metadata = metadata >>> 0; }
}
class FakeLineTokens {
  constructor(tokens) { this.tokens = tokens; }
}
class FakeDisposable {
  constructor() {}
  _register(x) { return x; }
  dispose() {}
}
class FakeStore extends FakeDisposable {
  constructor() { super(); this.items = []; }
  add(x) { this.items.push(x); return x; }
}

const deps = {
  'assert': {
    default: {
      strictEqual(actual, expected) {
        env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]);
      },
    },
  },
  'lifecycle.js': { Disposable: FakeDisposable, DisposableStore: FakeStore },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeStore() },
  'encodedTokenAttributes.js': { ColorId: {}, FontStyle, MetadataConsts },
  'languages.js': {
    TokenizationRegistry: {
      get(id) { env.current.calls.push(['registryGet', id]); return { fakeSupport: true }; },
      register(id, support) { env.current.calls.push(['registryRegister', id]); return new FakeDisposable(); },
    },
  },
  'languages/language.js': { ILanguageService: 'ILanguageService' },
  'textToHtmlTokenizer.js': {
    _tokenizeToString(text, codec, support) {
      env.current.calls.push(['_tokenizeToString', text]);
      return 'PLACEHOLDER';
    },
    tokenizeLineToHTML(text, lineTokens, colorMap, startOffset, endOffset, tabSize, insertSpaces) {
      env.current.calls.push([
        'tokenizeLineToHTML',
        text,
        norm(lineTokens),
        norm(colorMap),
        startOffset,
        endOffset,
        tabSize,
        insertSpaces,
      ]);
      return 'PLACEHOLDER';
    },
  },
  'services/languagesRegistry.js': { LanguageIdCodec: class {} },
  'testLineToken.js': {
    TestLineToken: FakeLineToken,
    TestLineTokenFactory: class {},
    TestLineTokens: FakeLineTokens,
  },
  'testTextModel.js': {
    createModelServices(disposables) {
      env.current.calls.push(['createModelServices']);
      return {
        createInstance(Ctor) {
          env.current.calls.push(['createInstance', 'Mode']);
          return new Ctor({ registerLanguage(id) { return new FakeDisposable(); } });
        },
      };
    },
  },
  'instantiationServiceMock.js': { TestInstantiationService: class {} },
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
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'textToHtmlTokenizer.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { setupFn(); fn(); teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
