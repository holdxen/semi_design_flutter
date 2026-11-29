// Truth harness for batch796: editableTextModelTestUtils.ts (utility port).
// Loads the REAL TS source (transpiled) with fake TextModel / MirrorTextModel /
// createTextModel / assert. The real helper functions are invoked; their
// line-mapping traversal, edit/inverse round-trip and mirror checks are
// recorded (assert counts + values) as the truth payload.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/model/editableTextModelTestUtils.ts');
const OUT = path.join(__dirname, 'batch796_truth.json');

function load() {
  const mod = { exports: {} };
  const deps = {
    'assert': { default: assert, ...assert },
    'common/core/editOperation.js': {},
    'common/core/position.js': {
      Position: class {
        constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
        toString() { return `(${this.lineNumber},${this.column})`; }
      },
    },
    'common/model.js': {
      EndOfLinePreference: { TextDefined: 0, LF: 1, CRLF: 2 },
      EndOfLineSequence: { LF: 0, CRLF: 1 },
    },
    'common/model/mirrorTextModel.js': { MirrorTextModel: FakeMirrorModel },
    'common/model/textModel.js': { TextModel: class {} },
    'common/textModelEvents.js': {},
    'testTextModel.js': { createTextModel: (text) => new FakeTextModel(text) },
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return {};
  };
  const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

let env;
function reset() { env = { asserts: [], warns: [], info: [] }; }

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

const assert = {
  strictEqual(actual, expected, msg) { env.asserts.push(['strictEqual', norm(actual), norm(expected), msg || null]); },
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]); },
};

// --- fake TextModel with standard \r\n-aware line mapping ------------------

function toPos(text, offset) {
  let line = 1, column = 1, prevCR = false;
  for (let i = 0; i <= offset && i <= text.length; i++) {
    if (i === offset) {
      return { lineNumber: line, column: column + (prevCR ? -1 : 0),
        toString() { return `(${this.lineNumber},${this.column})`; } };
    }
    const ch = text.charAt(i);
    if (ch === '\n') { line++; column = 1; } else { column++; }
    prevCR = ch === '\r';
  }
  return { lineNumber: line, column, toString() { return `(${this.lineNumber},${this.column})`; } };
}
function toOffset(text, pos) {
  let line = 1, column = 1, offset = 0, prevCR = false;
  while (offset <= text.length) {
    const cur = { lineNumber: line, column: column + (prevCR ? -1 : 0) };
    if (cur.lineNumber === pos.lineNumber && cur.column === pos.column) {
      return offset + (prevCR ? -1 : 0);
    }
    if (offset === text.length) break;
    const ch = text.charAt(offset);
    if (ch === '\n') { line++; column = 1; } else { column++; }
    prevCR = ch === '\r';
    offset++;
  }
  return -1;
}

class FakeTextModel {
  constructor(text) {
    this.text = text;
    this.versionId = 1;
    this.listeners = [];
    this.eol = 0; // LF
  }
  getValue(eol) {
    if (eol === 2) return this.text.replace(/\r?\n/g, '\r\n');
    if (eol === 1) return this.text.replace(/\r\n/g, '\n');
    return this.text;
  }
  getPositionAt(offset) { return toPos(this.text, offset); }
  getOffsetAt(position) { return toOffset(this.text, position); }
  setEOL(eol) { this.eol = eol; }
  getLinesContent() { return this.getValue(1).split('\n'); }
  getEOL() { return this.eol === 0 ? '\n' : '\r\n'; }
  getVersionId() { return this.versionId; }
  onDidChangeContent(fn) { this.listeners.push(fn); return { dispose() {} }; }
  applyEdits(edits, computeInverse) {
    env.info.push(['applyEdits', edits.map((e) => norm(e)), computeInverse]);
    this.versionId++;
    // Return identity inverse edits computed from the operation inputs.
    return edits.map((e) => ({ range: e.range, text: e.text, forceMoveMarkers: e.forceMoveMarkers || false }));
  }
  dispose() {}
}

class FakeMirrorModel {
  constructor(parent, lines, eol, versionId) {
    this.text = lines.join(eol);
    this.version = versionId;
  }
  getText() { return this.text; }
  onEvents(e) { this.version = e.versionId; this.text = e.text !== undefined ? e.text : this.text; }
  dispose() {}
}

const mod = load();
const truth = { source: 'editableTextModelTestUtils.ts', cases: [] };

// Case 1: assertSyncedModels on text with mixed line endings.
reset();
mod.assertSyncedModels('a\r\nb\nc', (model, assertMirrorModels) => {
  assertMirrorModels();
});
truth.cases.push(['assertSyncedModels', JSON.parse(JSON.stringify(norm({
  assertCount: env.asserts.length,
  asserts: env.asserts,
  warns: env.warns,
}))) ]);

// Case 2: testApplyEditsWithSyncedModels round-trip.
reset();
const rangeA = { startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 2 };
mod.testApplyEditsWithSyncedModels(
  ['abc', 'def'],
  [{ range: rangeA, text: 'X', forceMoveMarkers: true }],
  ['Xbc', 'def'],
);
truth.cases.push(['testApplyEdits', JSON.parse(JSON.stringify(norm({
  assertCount: env.asserts.length,
  applyEdits: env.info,
  asserts: env.asserts,
}))) ]);

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
