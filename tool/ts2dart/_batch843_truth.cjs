// batch843 truth harness — editor/test/common/model/pieceTreeTextBuffer/
//   pieceTreeTextBuffer.test.ts
//
// Executes the REAL official test file against the REAL PieceTreeTextBuffer
// implementation (model.ts / textModelSearch.ts / textChange.ts are stubbed to
// the few runtime symbols the buffer needs). Every top-level public buffer/tree
// method call is recorded as [target, method, args, result]; a top-level call
// suppresses recording of the nested calls it makes internally (depth guard),
// so the Dart replay re-invokes only the test-visible API.
//
// Skipped suites (documented): `random is unsupervised` (uses Math.random),
// `snapshot`+`chunk based search` (search internals / TextModel snapshots),
// `search offset cache`. Only deterministic, buffer-API-only suites are kept.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts';

function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}

const modelStub = {
  DefaultEndOfLine: { LF: 1, CRLF: 2 },
  EndOfLinePreference: { TextDefined: 0, LF: 1, CRLF: 2 },
  FindMatch: class { constructor(range, matches, captureMatches) { this.range = range; this.matches = matches; } },
  ApplyEditsResult: class {},
  SearchData: class {},
};
const STUBS = {
  'editor/common/model.ts': modelStub,
  'editor/common/model/textModelSearch.ts': {
    Searcher: class {},
    createFindMatch: () => ({}),
    isValidMatch: (_m) => true,
  },
  'editor/common/core/textChange.ts': { TextChange: class {} },
  'editor/test/common/testTextModel.ts': { createTextModel: () => { throw new Error('createTextModel unused (skipped suite)'); } },
  'base/test/common/utils.ts': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; }, dispose() {} }) },
};
const cache = new Map();
function load(rel) {
  if (STUBS[rel]) return STUBS[rel];
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020, experimentalDecorators: true },
    fileName: rel,
  }).outputText;
  const req = (id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id);
  new Function('require', 'module', 'exports', code)(req, mod, mod.exports);
  return mod.exports;
}

const { PieceTreeTextBuffer } = load('editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.ts');
const { PieceTreeBase } = load('editor/common/model/pieceTreeTextBuffer/pieceTreeBase.ts');
const builderMod = load('editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.ts');
const { Position } = load('editor/common/core/position.ts');
const { Range } = load('editor/common/core/range.ts');

// ---------------------------------------------------------------------------
// Recording infrastructure.
// ---------------------------------------------------------------------------
const objId = new WeakMap();
let idSeq = 0;
let depth = 0;
let current = null;
const nodeAssert = require('assert');
const assertFn = function (value, message) { return nodeAssert(value, message); };
assertFn.ok = nodeAssert.ok;
assertFn.equal = nodeAssert.equal;
assertFn.notEqual = nodeAssert.notEqual;
assertFn.strictEqual = nodeAssert.strictEqual;
assertFn.notStrictEqual = nodeAssert.notStrictEqual;
assertFn.deepStrictEqual = nodeAssert.deepStrictEqual;
assertFn.notDeepStrictEqual = nodeAssert.notDeepStrictEqual;
assertFn.throws = nodeAssert.throws;
assertFn.doesNotThrow = nodeAssert.doesNotThrow;
const assert = { default: assertFn };
assert.ok = nodeAssert.ok;
assert.strictEqual = nodeAssert.strictEqual;
assert.deepStrictEqual = nodeAssert.deepStrictEqual;
assert.equal = nodeAssert.equal;

function norm(v) {
  if (v === null || v === undefined) return null;
  const t = typeof v;
  if (t === 'number' || t === 'string' || t === 'boolean') return v;
  if (v instanceof Position) return ['P', v.lineNumber, v.column];
  if (v instanceof Range) return ['R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
  if (Array.isArray(v)) return v.map(norm);
  if (t === 'object') {
    if ('startLineNumber' in v) return ['R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
    if ('lineNumber' in v && 'column' in v) return ['P', v.lineNumber, v.column];
    return String(v);
  }
  return v;
}

const WRAP = [
  'insert', 'delete', 'getLinesRawContent', 'getLineRawContent', 'getPositionAt',
  'getOffsetAt', 'getLineCount', 'getLineContent', 'getLinesContent', 'getLineCharCode',
  'getValueInRange', 'getNearestChunk', 'getEOL', 'getLineLength',
];
function wrapProto(proto, kind) {
  for (const name of WRAP) {
    const orig = proto[name];
    if (typeof orig !== 'function') continue;
    proto[name] = function (...args) {
      if (depth > 0) return orig.apply(this, args);
      const id = objId.get(this);
      if (id === undefined) return orig.apply(this, args);
      depth++;
      let result;
      try { result = orig.apply(this, args); } finally { depth--; }
      current.events.push([kind, id, name, args.map(norm), norm(result)]);
      return result;
    };
  }
}
wrapProto(PieceTreeTextBuffer.prototype, 'b');
wrapProto(PieceTreeBase.prototype, 't');

// Record buffer construction (capture original chunks + normalizeEOL + defaultEOL).
const origAccept = builderMod.PieceTreeTextBufferBuilder.prototype.acceptChunk;
builderMod.PieceTreeTextBufferBuilder.prototype.acceptChunk = function (chunk) {
  (this.__chunks || (this.__chunks = [])).push(chunk);
  return origAccept.call(this, chunk);
};
const origFinish = builderMod.PieceTreeTextBufferBuilder.prototype.finish;
builderMod.PieceTreeTextBufferBuilder.prototype.finish = function (normalizeEOL) {
  const chunks = (this.__chunks || []).slice();
  const factory = origFinish.call(this, normalizeEOL);
  const origC = factory.create.bind(factory);
  factory.create = function (defaultEOL) {
    const res = origC(defaultEOL);
    const textBuffer = res.textBuffer;
    const tree = textBuffer.getPieceTree();
    const eol = tree.getEOL();
    const idB = ++idSeq;
    const idT = ++idSeq;
    objId.set(textBuffer, idB);
    objId.set(tree, idT);
    current.events.push(['new', idB, idT, chunks, normalizeEOL, defaultEOL, eol]);
    return res;
  };
  return factory;
};

// ---------------------------------------------------------------------------
// suite / test registry.
// ---------------------------------------------------------------------------
const SKIP_SUITES = new Set([
  'Editor ViewModel - SplitLinesCollection_x', // (not used)
  'random is unsupervised',
  'snapshot',
  'chunk based search',
  'search offset cache',
]);
const suites = [];
const stack = [];
function suite(name, fn) { stack.push(name); const s = { name, tests: [] }; suites.push(s); fn(); stack.pop(); }
function test(name, fn) { suites[suites.length - 1].tests.push([name, fn, stack.slice()]); }
function setup() {}
function teardown() {}

// ---------------------------------------------------------------------------
// Main.
// ---------------------------------------------------------------------------
const code = ts.transpileModule(fs.readFileSync(ROOT + SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020, experimentalDecorators: true },
}).outputText;
const mod = { exports: {} };
const resolver = (spec) => {
  if (spec === 'assert') return assert;
  const rel = resolveRel(SRC, spec);
  return load(rel);
};
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

const truth = { source: 'pieceTreeTextBuffer.test.ts', cases: [], skipped: [] };
let calls = 0;
for (const s of suites) {
  if (SKIP_SUITES.has(s.name)) {
    for (const [name] of s.tests) truth.skipped.push(s.name + ' :: ' + name);
    continue;
  }
  for (const [name, fn, stk] of s.tests) {
    const fullName = stk.concat([name]).join(' :: ');
    current = { events: [] };
    try {
      fn();
    } catch (e) {
      console.error('FAILED', fullName, '\n', e && e.stack || e);
      process.exit(1);
    }
    truth.cases.push([fullName, current.events]);
    calls += current.events.length;
  }
}

fs.writeFileSync(path.join(__dirname, 'batch843_truth.json'), JSON.stringify(truth) + '\n');
console.log('cases:', truth.cases.length, 'events:', calls, 'skipped:', truth.skipped.length,
  'skippedSuites:', [...SKIP_SUITES].filter((x) => x !== 'Editor ViewModel - SplitLinesCollection_x').join(', '));
