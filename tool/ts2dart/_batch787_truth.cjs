// Truth harness for batch787:
// editor/test/browser/viewModel/viewModelDecorations.test.ts.
// Loads the REAL TypeScript test body (transpiled) with fake testViewModel /
// Range / InlineDecoration / assert / mocha. Records each case's input spec,
// decoration calls and asserted expectations as a fingerprint of the test body.
// Replayed verbatim by test/monaco_batch787_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/browser/viewModel/viewModelDecorations.test.ts');
const OUT = path.join(__dirname, 'batch787_truth.json');

function transpile() {
  return ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

let env;
function reset() {
  env = {
    text: null,
    opts: null,
    decorations: [],
    asserts: [],
    queryViewport: [],
    queryRenderLines: [],
    lineContents: [],
  };
}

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

class FakeRange {
  constructor(a, b, c, d) {
    this.startLineNumber = a; this.startColumn = b;
    this.endLineNumber = c; this.endColumn = d;
  }
}
class FakeInlineDecoration {
  constructor(range, className, type) {
    this.range = range; this.inlineClassName = className; this.type = type;
  }
}
const InlineDecorationType = { Regular: 0, Before: 1, After: 2, RegularAffectingLetterSpacing: 3, WidthOnly: 4 };

// Fake viewModel: getLineContent returns wrapped lines; decoration queries
// return sentinel arrays so the test body records its asserted expectations.
function makeViewModel() {
  return {
    getLineContent(line) {
      const wrapped = ['hello world, ', 'this is a ', 'buffer that ', 'will be ', 'wrapped'];
      const v = env.text && env.text.length === 1 && env.text[0] === '' ? '' : wrapped[line - 1];
      env.lineContents.push([line, v]);
      return v;
    },
    getLineMinColumn() { return 1; },
    getLineMaxColumn(line) {
      const wrapped = ['hello world, ', 'this is a ', 'buffer that ', 'will be ', 'wrapped'];
      return (wrapped[line - 1] || '').length + 1;
    },
    getDecorationsInViewport(range) {
      env.queryViewport.push(norm(range));
      // Return the class names of all decorations for the fingerprint.
      return env.decorations.map((d) => ({ options: { className: d.opts.className, beforeContentClassName: d.opts.beforeContentClassName } }));
    },
    getViewportViewLineRenderingData(range, lineNumber) {
      env.queryRenderLines.push([norm(range), lineNumber]);
      // Return a sentinel InlineDecoration list derived from the decorations.
      const list = env.decorations.map((d) => new FakeInlineDecoration(
        d.range, 'i-' + (d.opts.className || ''), InlineDecorationType.Regular));
      return { inlineDecorations: list };
    },
    dispose() {},
  };
}

function fakeTestViewModel(text, opts, callback) {
  env.text = text;
  env.opts = opts;
  const model = {
    changeDecorations(fn) {
      const accessor = {
        addDecoration(range, opts) {
          env.decorations.push({ range: norm(range), opts: norm(opts) });
        },
      };
      fn(accessor);
    },
    dispose() {},
  };
  callback(makeViewModel(), model, { options: opts, dispose() {} });
}

const assert = {
  strictEqual(actual, expected) {
    env.asserts.push(['strictEqual', norm(actual), norm(expected)]);
  },
  deepStrictEqual(actual, expected) {
    env.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]);
  },
  ok(value) { env.asserts.push(['ok', !!value]); },
};

function loadModule() {
  const deps = {
    'assert': { default: assert, ...assert },
    'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => {} },
    'common/config/editorOptions.js': {},
    'common/core/range.js': { Range: FakeRange },
    'testViewModel.js': { testViewModel: fakeTestViewModel },
    'common/viewModel/inlineDecorations.js': {
      InlineDecoration: FakeInlineDecoration,
      InlineDecorationType,
    },
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return {};
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', 'assert', transpile())(
    resolver, mod, mod.exports, suite, test, assert);
}

const truth = { source: 'viewModelDecorations.test.ts', cases: [] };
loadModule();

for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, {
    journal: [],
    result: JSON.parse(JSON.stringify(norm({
      text: env.text,
      opts: env.opts,
      decorations: env.decorations,
      lineContents: env.lineContents,
      queries: { viewport: env.queryViewport, renderLines: env.queryRenderLines },
    }))),
  }]);
}

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
