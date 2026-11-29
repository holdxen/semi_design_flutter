// batch828 truth harness — monarch.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes compile /
// MonarchTokenizer / Token / services / assert, records per-case compile config
// + getTokens lines fingerprint + official EXPECTED Token[][] (not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/standalone/test/browser/monarch.test.ts');
const OUT = path.join(__dirname, 'batch828_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeToken) return [v.offset, v.type, v.language];
  if (v instanceof RegExp) return { regex: v.source, flags: v.flags };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeToken {
  constructor(offset, type, language) { this.offset = offset; this.type = type; this.language = language; }
}
class FakeMonarchTokenizer {
  constructor(languageService, service, languageId, compiled, configService) {
    this.languageId = languageId;
    env.current.calls.push(['newMonarchTokenizer', languageId]);
  }
  getInitialState() { return {}; }
  tokenize(line, hasEOL, state) {
    env.current.calls.push(['tokenize', line, hasEOL]);
    return { tokens: [], endState: {} };
  }
  dispose() {}
}
class FakeLanguageService {
  registerLanguage() { return { dispose() {} }; }
  dispose() {}
}
class FakeDisposableStore {
  add(x) { return x; }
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
  'lifecycle.js': { DisposableStore: FakeDisposableStore, Disposable: class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'languages.js': {
    Token: FakeToken,
    TokenizationRegistry: { register: (id, support) => { env.current.calls.push(['register', id]); return { dispose() {} }; } },
  },
  'services/languageService.js': { LanguageService: FakeLanguageService },
  'standaloneServices.js': {
    StandaloneConfigurationService: class {
      constructor(log) {}
      updateValue(key, value) { env.current.calls.push(['updateValue', key, norm(value)]); }
    },
  },
  'monarch/monarchCompile.js': {
    compile: (languageId, language) => {
      env.current.calls.push(['compile', languageId, norm(language)]);
      return { languageId };
    },
  },
  'monarch/monarchLexer.js': { MonarchTokenizer: FakeMonarchTokenizer },
  'log.js': { NullLogService: class {} },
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

async function main() {
  const truth = { source: 'monarch.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { await fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
