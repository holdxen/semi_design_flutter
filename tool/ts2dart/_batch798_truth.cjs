// Truth harness for batch798: modelEditOperation.test.ts (test-file port).
// Loads the REAL TS test body with fake TextModel / Range / createTextModel /
// assert. The fake TextModel implements line-based single-edit application
// with inverse-edit computation so the real `assertSingleEditOp` round-trip
// produces the official editedLines/assertion payloads.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/model/modelEditOperation.test.ts');
const OUT = path.join(__dirname, 'batch798_truth.json');

let env;
function reset() { env = { asserts: [], applyEdits: [] }; }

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

class Range {
  constructor(sl, sc, el, ec) {
    this.startLineNumber = sl; this.startColumn = sc;
    this.endLineNumber = el; this.endColumn = ec;
  }
  toString() { return `[${this.startLineNumber},${this.startColumn} -> ${this.endLineNumber},${this.endColumn}]`; }
}

// --- fake TextModel with line-based edit + inverse -------------------------

class FakeTextModel {
  constructor(text) {
    // Normalize CRLF/CR to LF for line storage (getValue is not used by tests).
    this.lines = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
  }
  getLineCount() { return this.lines.length; }
  getLineContent(n) { return this.lines[n - 1] ?? ''; }

  // offset helpers: absolute char offset of (line,col) in the joined text.
  _abs(line, col) {
    let off = 0;
    for (let i = 0; i < line - 1; i++) off += this.lines[i].length + 1;
    return off + (col - 1);
  }
  _split(s) { return s.split('\n'); }

  applyEdits(edits, computeInverse) {
    env.applyEdits.push(norm(edits));
    const inverses = [];
    // Apply each edit (single edit in these tests) on the joined text.
    for (const edit of edits) {
      const text = this.lines.join('\n');
      let s0 = this._abs(edit.range.startLineNumber, edit.range.startColumn);
      let e0 = this._abs(edit.range.endLineNumber, edit.range.endColumn);
      const start = Math.min(s0, e0);
      const end = Math.max(s0, e0);
      const oldText = text.substring(start, end);
      this.lines = this._split(text.substring(0, start) + (edit.text || '') + text.substring(end));
      // inverse: replace the inserted text region with the original text.
      const newLen = (edit.text || '').length;
      const invStartLine = edit.range.startLineNumber;
      const invStartCol = edit.range.startColumn;
      // compute end position of inserted region in the new text
      let pos = start, line = 1, col = 1;
      const joined = this.lines.join('\n');
      // locate start line/col from offset `start`
      for (let i = 0; i < start; i++) {
        if (joined[i] === '\n') { line++; col = 1; } else col++;
      }
      const invEndOff = start + newLen;
      let el = line, ec = col;
      for (let i = start; i < invEndOff && i < joined.length; i++) {
        if (joined[i] === '\n') { el++; ec = 1; } else ec++;
      }
      inverses.push({
        range: new Range(line, col, el, ec),
        text: oldText,
        forceMoveMarkers: edit.forceMoveMarkers || false,
      });
    }
    return inverses;
  }
  dispose() {}
}

const assert = {
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', norm(actual), norm(expected)]); },
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }
let setupFn = () => {}, teardownFn = () => {};
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }

const deps = {
  'assert': { default: assert, ...assert },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({}) },
  'common/core/editOperation.js': {},
  'common/core/range.js': { Range },
  'common/model/textModel.js': { TextModel: class {} },
  'testTextModel.js': { createTextModel: (text) => new FakeTextModel(text) },
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};

const mod = { exports: {} };
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

const truth = { source: 'modelEditOperation.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  setupFn();
  try { fn(); } finally { teardownFn(); }
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({
    asserts: env.asserts,
    applyEdits: env.applyEdits,
  })))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
