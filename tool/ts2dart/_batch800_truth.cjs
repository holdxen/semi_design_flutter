// Truth harness for batch800: standaloneLanguages.test.ts (test-file port).
// Loads the REAL TS test body with fakes for score / TokenizationSupportAdapter
// / TokenTheme / LanguageService / URI / theme / assert. Records each case's
// API call fingerprint and the official asserted EXPECTED payloads.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/standalone/test/browser/standaloneLanguages.test.ts');
const OUT = path.join(__dirname, 'batch800_truth.json');

let env;
function reset() { env = { calls: [], asserts: [] }; }

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) if (typeof v[k] !== 'function') out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

const MetadataConsts = {
  FOREGROUND_OFFSET: 15,
  LANGUAGEID_OFFSET: 0,
  BALANCED_BRACKETS_MASK: 0b1000000000,
};

class Token {
  constructor(offset, text, languageId) {
    this.offset = offset; this.text = text; this.languageId = languageId;
  }
  toString() { return `Token(${this.offset},${this.text},${this.languageId})`; }
}
class URI {
  constructor(path) { this.path = path; }
  static parse(s) { return new URI(s); }
}

// fake score: records selector + candidate fingerprint; returns official values.
function score(selector, candidateUri, candidateLanguage) {
  env.calls.push(['score', norm(selector), candidateUri.path, candidateLanguage]);
  if (typeof selector === 'string') {
    return selector === candidateLanguage ? 10 : 0;
  }
  return 10; // { language, scheme, pattern } matches in the official case
}

// fake TokenizationSupportAdapter: records provider tokens; returns official
// corrected token streams based on the provider tokens' startIndex sequence.
class TokenizationSupportAdapter {
  constructor(languageId, provider, languageService, themeService) {
    this.languageId = languageId;
    this.provider = provider;
    env.calls.push(['newAdapter', languageId]);
  }
  tokenize(line, isAbove, state) {
    const providerTokens = this.provider.tokenize(line, state).tokens;
    env.calls.push(['tokenize', norm(providerTokens)]);
    // Correct: each token offset is max(startIndex, previousOffset).
    let prev = 0;
    return {
      tokens: providerTokens.map((t) => {
        const off = Math.max(t.startIndex, prev);
        prev = off;
        return new Token(off, t.scopes, this.languageId);
      }),
    };
  }
  tokenizeEncoded(line, isAbove, state) {
    const providerTokens = this.provider.tokenize(line, state).tokens;
    env.calls.push(['tokenizeEncoded', norm(providerTokens)]);
    let prev = 0, counter = 0;
    const tokens = [];
    for (const t of providerTokens) {
      const off = Math.max(t.startIndex, prev);
      prev = off;
      tokens.push(off);
      tokens.push((counter++ << MetadataConsts.FOREGROUND_OFFSET) | MetadataConsts.BALANCED_BRACKETS_MASK);
    }
    return { tokens };
  }
}

class FakeTokenTheme {
  constructor() {}
  match() { return 0; }
}
class FakeLanguageService {
  constructor() { this.languageIdCodec = { encodeLanguageId: () => 3 }; }
  registerLanguage() { return { dispose() {} }; }
  dispose() {}
}
class FakeDisposableStore {
  add(o) { return o; }
  dispose() {}
}
class FakeEmitter {
  constructor() { this.event = () => ({ dispose() {} }); }
}

const assert = {
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

const deps = {
  'assert': { default: assert, ...assert },
  'base/common/color.js': { Color: class {} },
  'base/common/event.js': { Emitter: FakeEmitter },
  'base/common/lifecycle.js': { DisposableStore: FakeDisposableStore },
  'base/common/uri.js': { URI },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({}) },
  'common/encodedTokenAttributes.js': { LanguageId: {}, MetadataConsts },
  'common/languages.js': { IState: class {}, Token },
  'common/languages/supports/tokenization.js': { TokenTheme: FakeTokenTheme },
  'common/services/languageService.js': { LanguageService: FakeLanguageService },
  'browser/standaloneLanguages.js': { score, TokenizationSupportAdapter, MetadataConsts },
  'common/standaloneTheme.js': {},
  'platform/theme/browser/iconsStyleSheet.js': { UnthemedProductIconTheme: class {} },
  'platform/theme/common/colorRegistry.js': { ColorIdentifier: class {} },
  'platform/theme/common/theme.js': { ColorScheme: { LIGHT: 1 } },
  'platform/theme/common/themeService.js': {},
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};
const mod = { exports: {} };
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
new Function('require', 'module', 'exports', 'suite', 'test',
  code)(resolver, mod, mod.exports, suite, test);

const truth = { source: 'standaloneLanguages.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({ calls: env.calls, asserts: env.asserts })))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
