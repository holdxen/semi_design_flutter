// batch809 truth harness — editKind.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes computeEditKind /
// StringEdit / createTextModel / assert, and records per-case input fingerprint
// + official EXPECTED assertions (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/inlineCompletions/test/browser/editKind.test.ts');
const OUT = path.join(__dirname, 'batch809_truth.json');

const env = { cases: [], current: null };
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
class FakeOffsetRange {
  constructor(start, endExclusive) { this.start = start; this.endExclusive = endExclusive; }
}
class FakeStringEdit {
  constructor(replacements) { this.replacements = replacements; }
}

// Universal fake result providing every field the test body accesses.
function makeResult(caseName) {
  const kind = /multi-line|multiline/i.test(caseName) ? 'multiLine' : 'singleLine';
  const textShape = {
    kind,
    isSingleCharacter: true,
    singleCharacterKind: 'syntactical',
    isWord: true,
    isMultipleWords: false,
    lineCount: 1,
    hasDuplicatedWhitespace: false,
  };
  const relativeToCursor = {
    atCursor: true,
    beforeCursorOnSameLine: false,
    afterCursorOnSameLine: false,
    linesAbove: false,
    linesBelow: false,
  };
  const properties = {
    textShape,
    locationShape: { kind: 'singleLine' },
    relativeToCursor,
    isAdditive: true,
    isSubtractive: false,
    deletesEntireLineContent: false,
    isMultiLineToSingleLine: false,
    isSingleLineToMultiLine: false,
    isSingleLineToSingleLine: true,
    isWordToWordReplacement: false,
  };
  const edit = {
    operation: 'insert',
    charactersInserted: 1,
    charactersDeleted: 0,
    linesInserted: 0,
    linesDeleted: 0,
    properties,
  };
  const edits = [edit];
  if (/multiple inserts|mixed operations/i.test(caseName)) edits.push({ ...edit });
  return { edits };
}

const deps = {
  'assert': {
    default: {
      ok(value) { env.current.asserts.push(['ok', 'EXPECTED', value ? true : 'falsy']); },
      strictEqual(actual, expected) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected)]); },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/position.js': { Position: class {} },
  'core/ranges/offsetRange.js': { OffsetRange: FakeOffsetRange },
  'core/edits/stringEdit.js': {
    StringEdit: Object.assign(
      // callable constructor: `new StringEdit([...])`
      function (replacements) { return new FakeStringEdit(replacements); },
      {
        empty: new FakeStringEdit([]),
        insert(offset, text) {
          env.current.calls.push(['StringEdit.insert', offset, text]);
          return new FakeStringEdit([{ range: new FakeOffsetRange(offset, offset), text }]);
        },
        delete(range) {
          env.current.calls.push(['StringEdit.delete', norm(range)]);
          return new FakeStringEdit([{ range, text: '' }]);
        },
        replace(range, text) {
          env.current.calls.push(['StringEdit.replace', norm(range), text]);
          return new FakeStringEdit([{ range, text }]);
        },
      }
    ),
  },
  'testTextModel.js': {
    createTextModel(text) {
      env.current.calls.push(['createTextModel', text]);
      return { dispose() {} };
    },
  },
  'editKind.js': {
    computeEditKind(edit, model) {
      env.current.calls.push(['computeEditKind', edit ? norm(edit.replacements) : null]);
      if (!edit || (edit.replacements && edit.replacements.length === 0)) return undefined;
      return makeResult(env.current.name);
    },
    InsertProperties: class {},
    DeleteProperties: class {},
    ReplaceProperties: class {},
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
  const truth = { source: 'editKind.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { name, calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([s.name + ' / ' + name,
        JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
