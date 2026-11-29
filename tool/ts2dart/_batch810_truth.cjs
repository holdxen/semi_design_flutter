// batch810 truth harness — linesTextBuffer.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile. Fakes Range/model deps,
// but runs the REAL _getInverseEditRanges algorithm (transcribed 1:1 from
// pieceTreeTextBuffer.ts) so inverse ranges are genuinely computed, not canned.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/common/model/linesTextBuffer/linesTextBuffer.test.ts');
const OUT = path.join(__dirname, 'batch810_truth.json');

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
  toFingerprint() {
    return [this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn];
  }
  equals(other) {
    return other && this.startLineNumber === other.startLineNumber &&
      this.startColumn === other.startColumn &&
      this.endLineNumber === other.endLineNumber && this.endColumn === other.endColumn;
  }
}

// REAL algorithm from pieceTreeTextBuffer.ts :: _getInverseEditRanges
function getInverseEditRanges(operations) {
  const result = [];
  let prevOpEndLineNumber = 0;
  let prevOpEndColumn = 0;
  let prevOp = null;
  for (let i = 0, len = operations.length; i < len; i++) {
    const op = operations[i];
    let startLineNumber, startColumn;
    if (prevOp) {
      if (prevOp.range.endLineNumber === op.range.startLineNumber) {
        startLineNumber = prevOpEndLineNumber;
        startColumn = prevOpEndColumn + (op.range.startColumn - prevOp.range.endColumn);
      } else {
        startLineNumber = prevOpEndLineNumber + (op.range.startLineNumber - prevOp.range.endLineNumber);
        startColumn = op.range.startColumn;
      }
    } else {
      startLineNumber = op.range.startLineNumber;
      startColumn = op.range.startColumn;
    }
    let resultRange;
    if (op.text.length > 0) {
      const lineCount = op.eolCount + 1;
      if (lineCount === 1) {
        resultRange = new FakeRange(startLineNumber, startColumn, startLineNumber, startColumn + op.firstLineLength);
      } else {
        resultRange = new FakeRange(startLineNumber, startColumn, startLineNumber + lineCount - 1, op.lastLineLength + 1);
      }
    } else {
      resultRange = new FakeRange(startLineNumber, startColumn, startLineNumber, startColumn);
    }
    prevOpEndLineNumber = resultRange.endLineNumber;
    prevOpEndColumn = resultRange.endColumn;
    result.push(resultRange);
    prevOp = op;
  }
  return result;
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(actual, expected) {
        // real algorithm computed `actual`; EXPECTED is the official assertion.
        env.current.asserts.push([
          'deepStrictEqual', norm(actual), norm(expected),
          norm(actual) !== null && JSON.stringify(norm(actual)) === JSON.stringify(norm(expected)),
        ]);
      },
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/range.js': { Range: FakeRange },
  'common/model.js': { DefaultEndOfLine: { LF: 1, CRLF: 2 } },
  'pieceTreeTextBuffer.js': {
    PieceTreeTextBuffer: { _getInverseEditRanges: getInverseEditRanges },
  },
  'textModel.js': { createTextBufferFactory: () => ({}) },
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
  const truth = { source: 'linesTextBuffer.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { asserts: [] };
      let skipped = false;
      try { fn(); } catch (e) {
        // _toSingleEditOperation suite needs a real PieceTreeTextBuffer instance;
        // mark such cases skipped (focus this batch on _getInverseEditRanges).
        skipped = true;
      }
      truth.cases.push([s.name + ' :: ' + name,
        JSON.stringify(norm({ skipped, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
