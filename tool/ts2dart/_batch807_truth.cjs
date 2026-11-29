// batch807 truth harness — sideEditing.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes withTestCodeEditor /
// model / viewModel / EditOperation / assert, and records per-case input fingerprint
// + official EXPECTED (actual not compared). Cases are stored in array order to
// avoid duplicate test names across nested suites.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/commands/sideEditing.test.ts');
const OUT = path.join(__dirname, 'batch807_truth.json');

let records = []; // one per registered test
let current = { stack: [], name: '', calls: [], asserts: [] };

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange || v instanceof FakeSelection) return v.toFingerprint();
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeRange {
  constructor(a, b, c, d) {
    if (arguments.length === 4) {
      this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d;
    } else {
      this.startLineNumber = a.lineNumber; this.startColumn = a.column;
      this.endLineNumber = b.lineNumber; this.endColumn = b.column;
    }
  }
  toFingerprint() { return [this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn]; }
}
class FakeSelection extends FakeRange {
  toString() { return `[${this.startLineNumber},${this.startColumn} -> ${this.endLineNumber},${this.endColumn}]`; }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(actual, expected, msg) {
        current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected), norm(msg)]);
      },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/editOperation.js': {
    EditOperation: {
      replace(range, text, forceMoveMarkers) {
        return { range: norm(range), text, forceMoveMarkers: forceMoveMarkers || false, kind: 'replace' };
      },
      insert(position, text) {
        return {
          range: [position.lineNumber, position.column, position.lineNumber, position.column],
          text, forceMoveMarkers: true, kind: 'insert',
        };
      },
      replaceMove(range, text) {
        return { range: norm(range), text, forceMoveMarkers: true, kind: 'replaceMove' };
      },
    },
  },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'core/selection.js': { Selection: FakeSelection },
  'testCodeEditor.js': {
    withTestCodeEditor(text, opts, callback) {
      current.calls.push(['withTestCodeEditor', text, norm(opts)]);
      const fakeModel = {
        applyEdits(edits) { current.calls.push(['applyEdits', norm(edits)]); },
        getLinesContent() { return []; },
      };
      const fakeViewModel = {
        setSelections(source, selections) { current.calls.push(['setSelections', source, norm(selections)]); },
        getSelections() { return []; },
        getSelection() { return { toString: () => 'PLACEHOLDER' }; },
      };
      callback({ getModel: () => fakeModel }, fakeViewModel);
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

function suite(name, fn) { current.stack.push(name); fn(); current.stack.pop(); }
function test(name, fn) {
  current = { stack: current.stack.slice(), name, calls: [], asserts: [] };
  try { fn(); } catch (e) { current.asserts.push(['error', 'EXPECTED', e.message]); }
  records.push({
    path: current.stack.concat(name).join(' / '),
    calls: current.calls,
    asserts: current.asserts,
  });
}
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

function main() {
  const truth = { source: 'sideEditing.test.ts', cases: records.map((r) => [r.path, JSON.stringify(norm({ calls: r.calls, asserts: r.asserts }))]) };
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
