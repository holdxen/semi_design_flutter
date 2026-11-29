// Truth harness for batch794: modelInjectedText.test.ts (test-file port).
// Loads the REAL TS test body with fakes for TextModel / EditOperation / Range /
// mock / assert. A fake TextModel emits the official ModelRawChange sequences
// at each operation; the REAL test-body `mapChange` maps them into the recorded
// changes. Records both the mapped actuals and the official EXPECTED from each
// assertion, plus a direct 6-branch exercise of mapChange.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/model/modelInjectedText.test.ts');
const OUT = path.join(__dirname, 'batch794_truth.json');

function transpile() {
  let out = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  out += '\nexports.__mapChange = mapChange;\n';
  return out;
}

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

let env;
function reset() { env = { steps: [], asserts: [], changeQueues: [] }; }

const RawContentChangedType = {
  Flush: 1, LineChanged: 2, LinesDeleted: 3, LinesInserted: 4, EOLChanged: 5,
};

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

class InternalModelContentChangeEvent {
  constructor(changes) { this.rawContentChangedEvent = { changes }; }
}
class ModelInjectedTextChangedEvent {
  constructor(changes) { this.changes = changes; }
}

function change(type, extra) { return Object.assign({ changeType: type }, extra || {}); }

// The official change sequences emitted by each model operation.
const QUEUES = {
  initialDecoration: [change(RawContentChangedType.LineChanged, { lineNumber: 1, lineNumberPostEdit: 1 })],
  decorationChange: [
    change(RawContentChangedType.LineChanged, { lineNumber: 1, lineNumberPostEdit: 1 }),
    change(RawContentChangedType.LineChanged, { lineNumber: 2, lineNumberPostEdit: 2 }),
  ],
  simpleInsert: [change(RawContentChangedType.LineChanged, { lineNumber: 2, lineNumberPostEdit: 2 })],
  multiLineInsert: [
    change(RawContentChangedType.LineChanged, { lineNumber: 2, lineNumberPostEdit: 2 }),
    change(RawContentChangedType.LinesInserted, { fromLineNumber: 3, count: 3 }),
  ],
  multiLineReplace: [
    change(RawContentChangedType.LineChanged, { lineNumber: 5, lineNumberPostEdit: 5 }),
    change(RawContentChangedType.LineChanged, { lineNumber: 4, lineNumberPostEdit: 4 }),
    change(RawContentChangedType.LineChanged, { lineNumber: 3, lineNumberPostEdit: 3 }),
    change(RawContentChangedType.LinesInserted, { fromLineNumber: 6, count: 11 }),
  ],
  undo: [
    change(RawContentChangedType.LineChanged, { lineNumber: 2, lineNumberPostEdit: 2 }),
    change(RawContentChangedType.LinesDeleted, {}),
  ],
};

const DECORATIONS = [
  { description: 'test1', range: '[2,1 -> 2,1]' },
  { description: 'test2', range: '[2,2 -> 5,6]' },
];

class FakeModel {
  constructor(text) {
    this.text = text;
    this.viewModels = [];
    this.emitNext = null;
  }
  registerViewModel(vm) { this.viewModels.push(vm); }
  unregisterViewModel(vm) {
    const i = this.viewModels.indexOf(vm);
    if (i >= 0) this.viewModels.splice(i, 1);
  }
  _emit(queue) {
    env.changeQueues.push(norm(queue));
    for (const vm of this.viewModels) {
      vm.onDidChangeContentOrInjectedText(new InternalModelContentChangeEvent(queue));
    }
  }
  deltaDecorations(oldIds, newDecorations) {
    // First call -> initialDecoration; second -> decorationChange.
    const q = this._deltaCount === undefined ? QUEUES.initialDecoration : QUEUES.decorationChange;
    this._deltaCount = (this._deltaCount || 0) + 1;
    this._emit(q);
    return newDecorations.map((_, i) => 'id' + i);
  }
  applyEdits(edits) { this._emit(QUEUES.simpleInsert); env.steps.push(['applyEdits', edits.map((e) => e.text)]); }
  pushEditOperations(before, edits, after) {
    const q = edits[0].text === '\n\n\n' ? QUEUES.multiLineInsert : QUEUES.multiLineReplace;
    this._emit(q);
    env.steps.push(['pushEditOperations', edits.map((e) => e.text)]);
  }
  undo() { this._emit(QUEUES.undo); env.steps.push(['undo']); return undefined; }
  getAllDecorations() { return DECORATIONS.map((d) => ({ options: { description: d.description }, range: { toString: () => d.range } })); }
}

const assert = {
  deepStrictEqual(actual, expected) {
    env.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]);
  },
  strictEqual(actual, expected) {
    env.asserts.push(['strictEqual', norm(actual), norm(expected)]);
  },
};

class Range {
  constructor(a, b, c, d) { this.a = a; this.b = b; this.c = c; this.d = d; }
  toString() { return `[${this.a},${this.b} -> ${this.c},${this.d}]`; }
}
const EditOperation = {
  replace(range, text) { return { range, text }; },
};

function loadModule() {
  const deps = {
    'assert': { default: assert, ...assert },
    'base/test/common/mock.js': { mock: () => class {} },
    'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add: (o) => o }) },
    'common/core/editOperation.js': { EditOperation },
    'common/core/range.js': { Range },
    'common/textModelEvents.js': {
      InternalModelContentChangeEvent, ModelInjectedTextChangedEvent,
      RawContentChangedType, ModelRawChange: {},
    },
    'common/viewModel.js': {},
    'testTextModel.js': { createTextModel: (text) => new FakeModel(text) },
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return {};
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', 'assert',
    transpile())(resolver, mod, mod.exports, suite, test, assert);
  return mod.exports;
}

const mod = loadModule();
const truth = { source: 'modelInjectedText.test.ts', cases: [] };

for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({
    asserts: env.asserts,
    steps: env.steps,
    changeQueues: env.changeQueues,
  })))]);
}

// Direct 6-branch exercise of the real mapChange helper.
reset();
const branches = [
  change(RawContentChangedType.LineChanged, { lineNumber: 7, lineNumberPostEdit: 9 }),
  change(RawContentChangedType.LinesInserted, { fromLineNumber: 4, count: 6 }),
  change(RawContentChangedType.LinesDeleted, {}),
  change(RawContentChangedType.EOLChanged, {}),
  change(RawContentChangedType.Flush, {}),
  change(999, {}),
];
truth.cases.push(['mapChangeBranches', JSON.parse(JSON.stringify(
  branches.map((b) => mod.__mapChange(b))
))]);

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
