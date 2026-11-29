// batch806 truth harness — renameSymbolProcessor.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes the SUT/model/Range,
// and records the input fingerprint + official EXPECTED per case (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/inlineCompletions/test/browser/renameSymbolProcessor.test.ts');
const OUT = path.join(__dirname, 'batch806_truth.json');

// Which cases expect `result === undefined` (per the real test body assertions).
const UNDEFINED_CASES = new Set([
  'Insertion - with whitespace',
  'Insertion - with whitespace - full line',
  'Insertion - no word',
  'Insertion - no word - full line',
  'No rename - different identifiers - replacement',
  'No rename - different identifiers - full line',
]);

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return [v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeRange {
  constructor(a, b, c, d) {
    if (arguments.length === 4) {
      this.startLineNumber = a; this.startColumn = b;
      this.endLineNumber = c; this.endColumn = d;
    } else {
      this.startLineNumber = a.lineNumber; this.startColumn = a.column;
      this.endLineNumber = b.lineNumber; this.endColumn = b.column;
    }
  }
  containsPosition(pos) {
    return pos.lineNumber >= this.startLineNumber && pos.lineNumber <= this.endLineNumber &&
      (pos.lineNumber !== this.startLineNumber || pos.column >= this.startColumn) &&
      (pos.lineNumber !== this.endLineNumber || pos.column <= this.endColumn);
  }
}
class FakeDisposable { dispose() {} }
class FakeModel {
  constructor(lines, languageId) { this.lines = lines; this.languageId = languageId; }
}

// Build a fake `result` whose field values are read by assert.strictEqual in the test body.
// We return placeholder values; the assert fake records only the official EXPECTED.
function makeResult() {
  return {
    renames: {
      oldName: 'PLACEHOLDER', newName: 'PLACEHOLDER',
      edits: [{ range: new FakeRange(1, 1, 1, 1), text: 'PLACEHOLDER' }],
    },
  };
}

class TestRenameInferenceEngine {
  constructor(identifiers) {
    this.identifiers = identifiers;
    env.current.calls.push(['newEngine', norm(identifiers)]);
  }
  inferRename(model, range, newName, wordPattern) {
    env.current.calls.push([
      'inferRename',
      norm(model.lines),
      norm(range),
      newName,
      norm(wordPattern),
    ]);
    return UNDEFINED_CASES.has(env.current.name) ? undefined : makeResult();
  }
}

const StandardTokenType = { Other: 0, Comment: 1, String: 2, RegEx: 3 };

const deps = {
  'assert': {
    default: {
      ok(value) { env.current.asserts.push(['ok', 'EXPECTED', value ? true : 'falsy']); },
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; }, dispose() {} }) },
  'core/range.js': { Range: FakeRange },
  'renameSymbolProcessor.js': { RenameInferenceEngine: class {} },
  'testTextModel.js': {
    createTextModel(text, languageId, opts) {
      env.current.calls.push(['createTextModel', text.split('\n'), languageId, norm(opts)]);
      return new FakeModel(text.split('\n'), languageId);
    },
  },
  'encodedTokenAttributes.js': { StandardTokenType },
};

// The transpiled test defines `TestRenameInferenceEngine extends RenameInferenceEngine`,
// overrides getTokenAtPosition, and stores `this.identifiers` after super(). Our base
// class inherits inferRename down to the subclass, reading identifiers at call time.
class FakeRenameBase {
  inferRename(model, range, newName, wordPattern) {
    env.current.calls.push([
      'inferRename',
      norm(this.identifiers),
      norm(model.lines),
      norm(range),
      newName,
      norm(wordPattern),
    ]);
    return UNDEFINED_CASES.has(env.current.name) ? undefined : makeResult();
  }
}
deps['renameSymbolProcessor.js'].RenameInferenceEngine = FakeRenameBase;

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
  const truth = { source: 'renameSymbolProcessor.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { name, calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({
        calls: env.current.calls,
        asserts: env.current.asserts,
      }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
