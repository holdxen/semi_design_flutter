// batch812 truth harness — textAreaState.test.ts (main TextAreaState suite)
// Loads the REAL TS test body (bfbf12b) and the REAL transpiled
// textAreaEditContextState.ts, fakes only strings/Range/etc deps, and records the
// genuine TextAreaState / ITypeData results. The 3 SimplePagedScreenReaderStrategy
// cases are skipped (heavy screenReaderUtils deps).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/controller/textAreaState.test.ts');
const OUT = path.join(__dirname, 'batch812_truth.json');

let env = { cases: [], current: null, inPagedSuite: false };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

// --- Real strings helpers (transcribed 1:1 from base/common/strings.ts) ---
function commonPrefixLength(a, b) {
  const len = Math.min(a.length, b.length);
  let i = 0;
  for (; i < len; i++) { if (a.charCodeAt(i) !== b.charCodeAt(i)) return i; }
  return len;
}
function commonSuffixLength(a, b) {
  const len = Math.min(a.length, b.length);
  let i = 0;
  const aLast = a.length - 1, bLast = b.length - 1;
  for (; i < len; i++) { if (a.charCodeAt(aLast - i) !== b.charCodeAt(bLast - i)) return i; }
  return len;
}

class FakeRange {
  constructor(sl, sc, el, ec) {
    this.startLineNumber = sl; this.startColumn = sc;
    this.endLineNumber = el; this.endColumn = ec;
  }
  static equalsRange(a, b) {
    if (!a && !b) return true;
    if (!a || !b) return false;
    return a.startLineNumber === b.startLineNumber &&
      a.startColumn === b.startColumn && a.endLineNumber === b.endLineNumber &&
      a.endColumn === b.endColumn;
  }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeDisposable {
  _register(x) { return x; }
  dispose() {}
}

// --- Transpile the REAL textAreaEditContextState.ts ---
const SUT = path.join(VS, 'editor/browser/controller/editContext/textArea/textAreaEditContextState.ts');
const sutCode = ts.transpileModule(fs.readFileSync(SUT, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;

const sutDeps = {
  'strings.js': { commonPrefixLength, commonSuffixLength },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'core/selection.js': { SelectionDirection: { LTR: 0, RTL: 1 } },
  'screenReaderUtils.js': {},
};
function sutResolver(id) {
  for (const [suffix, value] of Object.entries(sutDeps)) {
    if (id.endsWith(suffix)) return value;
  }
  throw new Error('SUT unresolved dep: ' + id);
}
const sutMod = { exports: {} };
new Function('require', 'module', 'exports', sutCode)(sutResolver, sutMod, sutMod.exports);
const TextAreaState = sutMod.exports.TextAreaState;

// --- Load the real test body with faked deps, but TextAreaState = real SUT ---
const deps = {
  'assert': {
    default: {
      ok(value, msg) { env.current.asserts.push(['ok', value ? true : 'falsy', norm(msg)]); },
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', norm(actual), norm(expected)]); },
      deepStrictEqual(actual, expected) { env.current.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]); },
    },
  },
  'lifecycle.js': { Disposable: FakeDisposable },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/range.js': { Range: FakeRange },
  'core/selection.js': { Selection: FakeRange, SelectionDirection: { LTR: 0, RTL: 1 } },
  'editContext/textArea/textAreaEditContextState.js': { TextAreaState },
  'editContext/screenReaderUtils.js': {
    SimplePagedScreenReaderStrategy: class {
      fromEditorSelection() { return {}; }
    },
  },
  'testTextModel.js': { createTextModel: () => ({ dispose() {} }) },
  '__sut': { TextAreaState },
};

function resolver(id) {
  if (id === 'assert') return deps['assert'];
  for (const [suffix, value] of Object.entries(deps)) {
    if (suffix !== 'assert' && id.endsWith(suffix)) return value;
  }
  throw new Error('test unresolved dep: ' + id);
}

const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;

const suites = [];
let currentSuite = null;
function suite(name, fn) {
  const prev = currentSuite;
  currentSuite = { name, tests: [] };
  suites.push(currentSuite);
  env.inPagedSuite = name.includes('Paged');
  fn();
  currentSuite = prev;
  env.inPagedSuite = false;
}
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

function main() {
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      const isPaged = s.name.includes('Paged');
      env.current = { asserts: [] };
      let skipped = false;
      if (!isPaged) {
        try { fn(); } catch (e) { env.current.asserts.push(['error', null, e.message]); }
      } else {
        skipped = true;
      }
      env.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ skipped, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify({ source: 'textAreaState.test.ts', cases: env.cases }, null, 2) + '\n');
  console.log('wrote', OUT, env.cases.length, 'cases');
}
main();
