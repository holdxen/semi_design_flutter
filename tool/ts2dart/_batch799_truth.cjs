// Truth harness for batch799: minimapLayout.test.ts (test-file port).
// Loads the REAL TS test body with fake MinimapLayout / LinesLayout /
// CustomLineHeightData / assert. Records each case's setup/config fingerprint
// and the official asserted EXPECTED payloads. The fake LinesLayout returns
// small deterministic values so scrollDown loops stay bounded; only the test
// body's configuration calls and asserted EXPECTED are compared.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/browser/view/minimapLayout.test.ts');
const OUT = path.join(__dirname, 'batch799_truth.json');

let env;
function reset() { env = { calls: [], asserts: [] }; }

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) if (typeof v[k] !== 'function') out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}

class FakeCustomLineHeightData {
  constructor(owner, start, end, lineHeight) {
    this.owner = owner; this.startLineNumber = start;
    this.endLineNumber = end; this.lineHeight = lineHeight;
  }
}

class FakeLinesLayout {
  constructor(lineCount, lineHeight, paddingTop, paddingBottom, custom) {
    this.cfg = { lineCount, lineHeight, paddingTop, paddingBottom, custom: custom.map((c) => [c.owner, c.startLineNumber, c.endLineNumber, c.lineHeight]) };
    env.calls.push(['newLinesLayout', this.cfg]);
    this.zones = [];
  }
  changeWhitespace(callback) {
    const self = this;
    callback({
      insertWhitespace(after, min, height, id) {
        self.zones.push([after, height]);
        env.calls.push(['insertWhitespace', after, height]);
      },
    });
  }
  getLinesTotalHeight() { return 420; } // viewportHeight(400)+20 -> 3 scroll steps
  getLinesViewportData(a, b) { env.calls.push(['viewport', a, b]); return { startLineNumber: 1, endLineNumber: 20 }; }
  getVerticalOffsetForLineNumber(n) { return n * 20; }
  getLineHeightForLineNumber(n) { return 20; }
  getWhitespaceViewportData(a, b) { return []; }
}

class FakeMinimapLayout {
  constructor(data) { Object.assign(this, data); }
  static create(options, startLine, endLine, verticalOffset, lineHeightAtStart, viewportHeight, hasZones, lineCount, modelLineCount, scrollTop, scrollHeight, prev) {
    env.calls.push(['create', startLine, endLine, !!hasZones, scrollTop, scrollHeight, !!prev]);
    return new FakeMinimapLayout({ startLineNumber: 1, topPaddingLineCount: 0, sliderTop: 0, sliderHeight: 100, scrollTop });
  }
  static getZoneFreeScrollPosition(linesLayout, lineCount, lineHeight, paddingTop, startLine, viewportHeight, scrollTop, scrollHeight) {
    env.calls.push(['getZoneFree', startLine, scrollTop, scrollHeight]);
    return { scrollTop, scrollHeight };
  }
  static getScrollTopFromZoneFreeScrollTop(linesLayout, lineCount, lineHeight, paddingTop, viewportHeight, zoneFree, scrollHeight) {
    env.calls.push(['getScrollTopFrom', zoneFree, scrollHeight]);
    return zoneFree;
  }
}

const assert = {
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', 'EXPECTED', norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

const deps = {
  'assert': { default: assert, ...assert },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({}) },
  'viewParts/minimap/minimap.js': { MinimapLayout: FakeMinimapLayout },
  'common/viewLayout/lineHeights.js': { CustomLineHeightData: FakeCustomLineHeightData },
  'common/viewLayout/linesLayout.js': { LinesLayout: FakeLinesLayout },
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};
const mod = { exports: {} };
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
new Function('require', 'module', 'exports', 'suite', 'test',
  code)(resolver, mod, mod.exports, suite, test);

const truth = { source: 'minimapLayout.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  fn();
  truth.cases.push([name, JSON.parse(JSON.stringify(norm({ calls: env.calls, asserts: env.asserts })))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
