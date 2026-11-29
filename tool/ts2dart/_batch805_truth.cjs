// batch805 truth harness — copyLinesCommand.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes testCommand /
// withTestCodeEditor / CopyLinesCommand / DuplicateSelectionAction, and records
// the input fingerprint + official EXPECTED per case (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/linesOperations/test/browser/copyLinesCommand.test.ts');
const OUT = path.join(__dirname, 'batch805_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeSelection) return [v.selectionStartLineNumber, v.selectionStartColumn, v.positionLineNumber, v.positionColumn];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeSelection {
  constructor(a, b, c, d) {
    if (arguments.length === 4) {
      this.selectionStartLineNumber = a; this.selectionStartColumn = b;
      this.positionLineNumber = c; this.positionColumn = d;
    } else {
      this.selectionStartLineNumber = a.startLineNumber; this.selectionStartColumn = a.startColumn;
      this.positionLineNumber = b.lineNumber; this.positionColumn = b.column;
    }
  }
  toString() { return `[${this.selectionStartLineNumber},${this.selectionStartColumn} -> ${this.positionLineNumber},${this.positionColumn}]`; }
}
class FakeDisposable { dispose() {} }

const deps = {
  'assert': {
    default: {
      deepStrictEqual(actual, expected) {
        env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]);
      },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => new FakeDisposable() },
  'core/selection.js': { Selection: FakeSelection },
  'copyLinesCommand.js': {
    CopyLinesCommand: class {
      constructor(selection, copyDown) {
        env.current.calls.push(['newCopyLinesCommand', norm(selection), copyDown]);
      }
    },
  },
  'linesOperations.js': {
    DuplicateSelectionAction: class {
      run(accessor, editor, args) { env.current.calls.push(['duplicateSelectionRun']); }
    },
  },
  'testCodeEditor.js': {
    withTestCodeEditor(text, opts, callback) {
      env.current.calls.push(['withTestCodeEditor', norm(text), norm(opts)]);
      const fakeEditor = {
        setSelections(selections) { env.current.calls.push(['setSelections', norm(selections)]); },
        getSelections() { return env.current._selections || []; },
        getValue() { return ''; },
      };
      // capture selections for the fake editor's getSelections
      const origSet = fakeEditor.setSelections;
      fakeEditor.setSelections = (selections) => {
        env.current._selections = selections;
        origSet(selections);
      };
      callback(fakeEditor, {}, {});
    },
  },
  'testCommand.js': {
    testCommand(lines, languageId, selection, commandFactory, expectedLines, expectedSelection) {
      const sel = new FakeSelection(selection.selectionStartLineNumber, selection.selectionStartColumn,
        selection.positionLineNumber, selection.positionColumn);
      // invoke the factory to record CopyLinesCommand construction
      commandFactory({}, sel);
      env.current.calls.push(['testCommand', norm(lines), norm(languageId), norm(selection)]);
      env.current.asserts.push(['expectedLines', 'EXPECTED', norm(expectedLines)]);
      env.current.asserts.push(['expectedSelection', 'EXPECTED', norm(expectedSelection)]);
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

const suites = [];
let currentSuite = null;
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

function main() {
  const truth = { source: 'copyLinesCommand.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [], _selections: [] };
      fn();
      truth.cases.push([name, JSON.stringify(norm({
        suite: s.name,
        calls: env.current.calls,
        asserts: env.current.asserts,
      }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
