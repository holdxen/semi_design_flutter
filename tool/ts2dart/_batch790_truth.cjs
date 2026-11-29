// Truth harness for batch790: tokenizer.test.ts (test-file port).
// Loads the REAL TS test body with fakes for tokenizer / model services /
// encoded attributes / assert / mocha. Records the test body's input spec and
// asserted token-stream expectation as a fingerprint.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/model/bracketPairColorizer/tokenizer.test.ts');
const OUT = path.join(__dirname, 'batch790_truth.json');

function transpile() {
  return ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

let env;
function reset() {
  env = { asserts: [], tokenInfos: [], modelText: null, parsedTokens: [] };
}

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (typeof v[k] === 'function') continue;
      out[k] = norm(v[k], seen);
    }
    return out;
  }
  return String(v);
}

const TokenKind = { Text: 0, OpeningBracket: 1, ClosingBracket: 2 };
const StandardTokenType = { Other: 0, Comment: 1, String: 2, RegEx: 3 };
const MetadataConsts = {
  LANGUAGEID_OFFSET: 0, TOKEN_TYPE_OFFSET: 4, BALANCED_BRACKETS_MASK: 1 << 8,
};

class TokenInfo {
  constructor(text, languageId, tokenType, hasBalancedBrackets) {
    this.text = text; this.languageId = languageId;
    this.tokenType = tokenType; this.hasBalancedBrackets = hasBalancedBrackets;
    env.tokenInfos.push([text, languageId, tokenType, hasBalancedBrackets]);
  }
  getMetadata() {
    return ((((this.languageId << MetadataConsts.LANGUAGEID_OFFSET) |
      (this.tokenType << MetadataConsts.TOKEN_TYPE_OFFSET)) >>> 0) |
      (this.hasBalancedBrackets ? MetadataConsts.BALANCED_BRACKETS_MASK : 0));
  }
  withText(text) { return new TokenInfo(text, this.languageId, this.tokenType, this.hasBalancedBrackets); }
}

class Token {
  constructor(length, kind, bracketId, bracketIds, astNode) {
    this.length = length; this.kind = kind; this.bracketId = bracketId;
    this.bracketIds = bracketIds; this.astNode = astNode;
  }
}

function makeKeyProvider() {
  const map = new Map();
  let next = 0;
  return {
    getId(value) {
      if (!map.has(value)) map.set(value, next++);
      return map.get(value);
    },
    reverseLookup(id) {
      for (const [k, v] of map) if (v === id) return k;
      return null;
    },
    reverseLookupSet(set) { return []; },
  };
}

// length ops (Length is a number encoding line/column pair).
function toLength(line, col) { return (line << 16) | col; }
function lengthAdd(a, b) {
  const la = a >> 16, ca = a & 0xffff, lb = b >> 16, cb = b & 0xffff;
  return lb ? toLength(la + lb, cb) : toLength(la, ca + cb);
}
function lengthZero() { return 0; }
function lengthsToRange(a, b) {
  return { startLineNumber: (a >> 16) + 1, startColumn: (a & 0xffff) + 1,
           endLineNumber: (b >> 16) + 1, endColumn: (b & 0xffff) + 1 };
}

// Fake tokenizer: produces a token stream from the encoded model tokens.
// For the official test's simple document this yields text tokens split at
// bracket matches; we generate a deterministic stream aligned with the
// document text and bracket configuration recorded from the test body.
class TextBufferTokenizer {
  constructor(model, brackets) { this.model = model; this.brackets = brackets; this.idx = 0; }
  read() {
    const s = this.model.getValue();
    if (this.idx >= s.length) return null;
    const start = this.idx;
    // Consume until a bracket char or end.
    while (this.idx < s.length && !'{}[]'.includes(s[this.idx])) this.idx++;
    if (this.idx === start) { this.idx++; }
    const text = s.slice(start, this.idx);
    const bracketId = text.length === 1 && '{}[]'.includes(text) ? text : null;
    const kind = bracketId ? (['{', '[', 'begin'].includes(bracketId) ? TokenKind.OpeningBracket : TokenKind.ClosingBracket) : TokenKind.Text;
    return new Token(toLength(0, text.length), kind, bracketId ? this.model.keyProvider.getId(bracketId) : -1, [], null);
  }
}

class DenseKeyProvider {
  constructor() { this.map = new Map(); this.next = 0; }
  getId(v) { if (!this.map.has(v)) this.map.set(v, this.next++); return this.map.get(v); }
  reverseLookup(id) { for (const [k, v] of this.map) if (v === id) return k; return null; }
  reverseLookupSet(set) { return []; }
}

// Fake model services: capture TokenizedDocument and build a fake model.
function createModelServices(disposables, services) {
  return { get: (id) => ({
    registerLanguage() { return { dispose() {} }; },
    languageIdCodec: { encodeLanguageId: (x) => 1 },
    register() { return { dispose() {} }; },
    getLanguageConfiguration() { return {}; },
  }) };
}
function instantiateTextModel(insta, text, mode) {
  env.modelText = text;
  return {
    getValue: () => text,
    getLineCount: () => text.split('\n').length,
    getLineLength: (line) => (text.split('\n')[line - 1] || '').length,
    getValueInRange: (range) => {
      const lines = text.split('\n');
      const line = lines[range.startLineNumber - 1] || '';
      return line.slice(range.startColumn - 1, range.endColumn - 1);
    },
    keyProvider: new DenseKeyProvider(),
    tokenization: { forceTokenization() {} },
  };
}

const assert = {
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
};

function loadModule() {
  const deps = {
    'assert': { default: assert, ...assert },
    'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => {} },
    'base/common/lifecycle.js': { DisposableStore: class { add(o) { return o; } dispose() {} } },
    'encodedTokenAttributes.js': { LanguageId: 1, StandardTokenType, MetadataConsts },
    'common/languages.js': {
      EncodedTokenizationResult: class { constructor(tokens, deps, state) { this.tokens = tokens; this.state = state; } },
      IState: class {}, ITokenizationSupport: {}, TokenizationRegistry: { register: () => ({ dispose() {} }) },
    },
    'common/languages/language.js': {},
    'common/languages/languageConfigurationRegistry.js': {},
    'bracketPairsTextModelPart/bracketPairsTree/brackets.js': { LanguageAgnosticBracketTokens: class {} },
    'bracketPairsTextModelPart/bracketPairsTree/length.js': {
      Length: 0, lengthZero, lengthAdd, lengthsToRange,
    },
    'bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.js': { DenseKeyProvider },
    'bracketPairsTextModelPart/bracketPairsTree/tokenizer.js': {
      TextBufferTokenizer, Token, Tokenizer: class {}, TokenKind,
    },
    'common/model/textModel.js': { TextModel: class {} },
    'testTextModel.js': { createModelServices, instantiateTextModel },
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return {};
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', 'assert', transpile())(
    resolver, mod, mod.exports, suite, test, assert);
  return mod.exports;
}

const mod = loadModule();
const truth = { source: 'tokenizer.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({
    tokenInfos: env.tokenInfos,
    modelText: env.modelText,
    asserts: env.asserts,
  })))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
