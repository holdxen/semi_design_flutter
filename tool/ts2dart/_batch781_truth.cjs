// Truth harness for batch781:
// editor/contrib/wordPartOperations/test/browser/wordPartOperations.test.ts.
// Loads the REAL TypeScript test body (transpiled) and supplies fake modules
// for wordTestUtils / wordPartOperations commands / services / assert / mocha.
// Every case starts from a fresh `env`. The recorded JSON is replayed verbatim
// by test/monaco_batch781_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/wordPartOperations/test/browser/wordPartOperations.test.ts');
const OUT = path.join(__dirname, 'batch781_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', code)(
    resolver, mod, mod.exports, suite, test);
  return mod.exports;
}

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

let env;
function reset() {
  env = { asserts: [], lastDeserialized: null };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k]);
    return out;
  }
  return String(v);
}

class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
  equals(o) { return o.lineNumber === this.lineNumber && o.column === this.column; }
}

// The official test asserts `actual === EXPECTED` where actual is produced by
// testRepeatedActionAndExtractPositions over the pipe-stripped text. We fake
// wordTestUtils with real pipe serialization: deserialize records text+stops,
// testRepeatedAction returns those recorded stops, serialize rebuilds them.
function deserializePipePositions(text) {
  const out = [];
  let plain = '';
  for (const ch of text) {
    if (ch === '|') out.push(new FakePosition(1, plain.length + 1));
    else plain += ch;
  }
  env.lastDeserialized = { text: plain, positions: out };
  return [plain, out];
}

function serializePipePositions(text, positions) {
  const cols = positions.filter((p) => p.lineNumber === 1).map((p) => p.column).sort((a, b) => a - b);
  let out = '';
  for (let i = 0; i < text.length; i++) {
    if (cols.includes(i + 1)) out += '|';
    out += text[i];
  }
  if (cols.includes(text.length + 1)) out += '|';
  return out;
}

function testRepeatedActionAndExtractPositions(text, start, action, getPosition, stopCondition, options) {
  // Return the positions recorded by the matching deserialize call.
  const recorded = env.lastDeserialized;
  return recorded ? recorded.positions : [];
}

const assertModule = {
  deepStrictEqual(actual, expected) {
    env.asserts.push(['deepStrictEqual', JSON.stringify(norm(actual)), JSON.stringify(norm(expected))]);
  },
  ok(value) { env.asserts.push(['ok', !!value]); },
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', JSON.stringify(norm(actual)), JSON.stringify(norm(expected))]); },
};
assertModule.default = assertModule;

const wordTestUtils = {
  deserializePipePositions,
  serializePipePositions,
  testRepeatedActionAndExtractPositions,
};

class StaticServiceAccessor {
  withService() { return this; }
}

const deps = [
  ['base/test/common/utils.js', { ensureNoDisposablesAreLeakedInTestSuite: () => {} }],
  ['browser/editorBrowser.js', {}],
  ['browser/editorExtensions.js', { EditorCommand: class EditorCommand {} }],
  ['common/core/position.js', { Position: FakePosition }],
  ['common/languages/languageConfigurationRegistry.js', {}],
  ['wordOperations/test/browser/wordTestUtils.js', wordTestUtils],
  ['browser/wordPartOperations.js', {
    DeleteWordPartLeft: class DeleteWordPartLeft {},
    DeleteWordPartRight: class DeleteWordPartRight {},
    CursorWordPartLeft: class CursorWordPartLeft {},
    CursorWordPartLeftSelect: class CursorWordPartLeftSelect {},
    CursorWordPartRight: class CursorWordPartRight {},
    CursorWordPartRightSelect: class CursorWordPartRightSelect {},
  }],
  ['./utils.js', { StaticServiceAccessor }],
  ['test/common/modes/testLanguageConfigurationService.js', {
    TestLanguageConfigurationService: class TestLanguageConfigurationService {},
  }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    if (id === 'assert') return assertModule;
    for (const [k, v] of deps) if (id.endsWith(k) || id === k) return v;
    return {};
  });
}

(async () => {
  const mod = loadModule();
  const truth = { cases: [] };
  for (const [name, fn] of cases) {
    reset();
    fn();
    truth.cases.push([name, { asserts: env.asserts }]);
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
