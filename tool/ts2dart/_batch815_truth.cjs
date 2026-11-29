// batch815 truth harness — model.line.test.ts
// getIndentLevel suite: REAL computeIndentLevel algorithm (actual==EXPECTED).
// ModelLinesTokens suite: real TS test body + faked TextModel/tokenization, records
//   API-call fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/model.line.test.ts');
const OUT = path.join(__dirname, 'batch815_truth.json');

const CharCode = { Space: 32, Tab: 9 };
function computeIndentLevel(line, tabSize) {
  let indent = 0, i = 0;
  const len = line.length;
  while (i < len) {
    const ch = line.charCodeAt(i);
    if (ch === CharCode.Space) indent++;
    else if (ch === CharCode.Tab) indent = indent - indent % tabSize + tabSize;
    else break;
    i++;
  }
  if (i === len) return -1;
  return indent;
}

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return v.toFingerprint();
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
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
  toFingerprint() { return [this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn]; }
}
class FakeToken {
  constructor(startOffset, color) { this.startOffset = startOffset; this.color = color; }
  static toTokens(tokens) {
    if (tokens === null) return null;
    const result = new Uint32Array(tokens.length << 1);
    for (let i = 0; i < tokens.length; i++) {
      result[i << 1] = tokens[i].startOffset;
      result[(i << 1) + 1] = (tokens[i].color << 15) >>> 0;
    }
    return result;
  }
}
class FakeLineTokens {
  constructor(lineContent) { this._lineContent = lineContent; }
  getLineContent() { return this._lineContent; }
  inflate() {
    const self = this;
    return {
      getCount: () => 0,
      getEndOffset: (i) => 0,
      getClassName: (i) => '',
    };
  }
  static convertToEndOffset(tokens, len) { /* no-op for fake */ }
}
class FakeModel {
  constructor(text) {
    this._text = text;
    this._lines = text.split('\n');
  }
  getLineMaxColumn(n) { return (this._lines[n - 1] || '').length + 1; }
  getLineContent(n) { return this._lines[n - 1] || ''; }
  onBeforeAttached() { env.current.calls.push(['onBeforeAttached']); }
  tokenization = { getLineTokens: (n) => { env.current.calls.push(['getLineTokens', n]); return new FakeLineTokens(this.getLineContent(n)); } };
  applyEdits(edits) { env.current.calls.push(['applyEdits', norm(edits)]); }
  dispose() { env.current.calls.push(['modelDispose']); }
}

const deps = {
  'assert': {
    default: {
      strictEqual(actual, expected, msg) {
        env.current.asserts.push(['strictEqual', norm(actual), norm(expected), norm(msg)]);
      },
      deepStrictEqual(actual, expected) {
        env.current.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]);
      },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/range.js': { Range: FakeRange },
  'encodedTokenAttributes.js': { MetadataConsts: { FOREGROUND_OFFSET: 15 } },
  'languages.js': {
    TokenizationRegistry: { register: (id, s) => { env.current.calls.push(['registryRegister', id]); return { dispose() {} }; } },
    EncodedTokenizationResult: class {},
  },
  'model.js': { ITextModel: {} },
  'model/utils.js': { computeIndentLevel },
  'tokens/contiguousMultilineTokensBuilder.js': {
    ContiguousMultilineTokensBuilder: class { add() {} finalize() { return []; } },
  },
  'tokens/lineTokens.js': { LineTokens: FakeLineTokens },
  'core/testLineToken.js': {
    TestLineToken: class {},
    TestLineTokenFactory: { inflateArr: (arr) => [] },
  },
  'testTextModel.js': {
    createTextModel(text, languageId) {
      env.current.calls.push(['createTextModel', text, languageId]);
      return new FakeModel(text);
    },
  },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  // Most-specific suffix first: both 'utils.js' and 'model/utils.js' exist.
  if (id.endsWith('model/utils.js')) return deps['model/utils.js'];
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
  const truth = { source: 'model.line.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
