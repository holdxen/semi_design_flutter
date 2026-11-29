// Truth harness for batch797: editableTextModelAuto.test.ts (test-file port).
// Loads the REAL TS test body with fakes for the imported
// editableTextModelTestUtils / Range / Position / CharCode / assert. The test
// file is a vector suite: each of the 4 official cases calls
// testApplyEditsWithSyncedModels with (original, edits, expected). We record
// that exact input fingerprint per case (GENERATE_TESTS is false, so the random
// generator code is inert). Fake state is reset per case.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/model/editableTextModelAuto.test.ts');
const OUT = path.join(__dirname, 'batch797_truth.json');

let env;
function reset() { env = { calls: [] }; }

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
  constructor(a, b, c, d) {
    this.startLineNumber = a; this.startColumn = b;
    this.endLineNumber = c; this.endColumn = d;
  }
  toString() { return `[${this.startLineNumber},${this.startColumn} -> ${this.endLineNumber},${this.endColumn}]`; }
}
class Position {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
  toString() { return `(${this.lineNumber},${this.column})`; }
}

function testApplyEditsWithSyncedModels(original, edits, expected, inputEditsAreInvalid = false) {
  env.calls.push({
    original,
    edits: edits.map((e) => ({
      startLineNumber: e.range.startLineNumber,
      startColumn: e.range.startColumn,
      endLineNumber: e.range.endLineNumber,
      endColumn: e.range.endColumn,
      text: e.text,
      forceMoveMarkers: e.forceMoveMarkers || false,
    })),
    expected,
    inputEditsAreInvalid,
  });
}

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

const deps = {
  'base/common/charCode.js': { CharCode: { a: 97, z: 122 } },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({}) },
  'common/core/editOperation.js': {},
  'common/core/position.js': { Position },
  'common/core/range.js': { Range },
  'editableTextModelTestUtils.js': { testApplyEditsWithSyncedModels },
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

const truth = { source: 'editableTextModelAuto.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm(env.calls)))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
