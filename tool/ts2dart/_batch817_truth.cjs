// batch817 truth harness — textureAtlas.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes TextureAtlas /
// rasterizer / canvas / assert, records per-case getGlyph fingerprint + official
// EXPECTED (pages.length / throws). Actual results not compared.
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/gpu/atlas/textureAtlas.test.ts');
const OUT = path.join(__dirname, 'batch817_truth.json');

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

class FakeTextureAtlas {
  constructor(...args) {
    env.current.calls.push(['newTextureAtlas', norm(args[0]), args[1] ? 'customAllocator' : null]);
    this.pageSize = args[0];
    this.pages = [{}];
    this._glyphCount = 0;
  }
  getGlyph(rasterizer, chars, tokenMetadata, charMetadata, x) {
    rasterizer.rasterizeGlyph(chars, tokenMetadata, charMetadata, []);
    const dims = rasterizer.nextGlyphDimensions;
    this._glyphCount++;
    env.current.calls.push([
      'getGlyph',
      chars,
      tokenMetadata,
      charMetadata,
      x,
      dims,
      this._glyphCount,
      this.pages.length,
    ]);
    // Simulate page overflow so the test's `pages.length` reads are meaningful.
    if (this._glyphCount % 4 === 0) this.pages.push({});
    return {
      pageIndex: 0, x: 0, y: 0, w: dims[0], h: dims[1],
      originOffsetX: 0, originOffsetY: 0,
    };
  }
  dispose() {}
}

const deps = {
  'assert': {
    strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
    throws(fn, msg) {
      // Test body asserts that fn throws; official EXPECTED is `true`.
      env.current.asserts.push(['throws', 'EXPECTED', true, norm(msg)]);
    },
    fail(msg) { env.current.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
    ok(value) { env.current.asserts.push(['ok', 'EXPECTED', value ? true : 'falsy']); },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'gpuUtils.js': { ensureNonNullable: (v) => v },
  'raster.js': {},
  'gpu/atlas/textureAtlas.js': { TextureAtlas: FakeTextureAtlas },
  'testCodeEditor.js': {
    createCodeEditorServices: () => ({
      createInstance(Ctor, ...args) { return new Ctor(...args); },
    }),
  },
  'testUtil.js': {
    assertIsValidGlyph(glyph, atlasOrSource) {
      env.current.calls.push(['assertIsValidGlyph', glyph ? norm([glyph.w, glyph.h]) : null]);
    },
  },
  'gpu/atlas/textureAtlasSlabAllocator.js': { TextureAtlasSlabAllocator: class { constructor(...args) {} } },
  'gpu/css/decorationStyleCache.js': { DecorationStyleCache: class {} },
  'instantiation.js': {},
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
let setupFn = () => {}, suiteSetupFn = () => {};
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function suiteSetup(fn) { suiteSetupFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'suiteSetup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, suiteSetup, () => {});

// globals used by the real TestGlyphRasterizer
global.ImageData = class {
  constructor(w, h) { this.width = w; this.height = h; this.data = new Uint8ClampedArray(w * h * 4); }
};
global.OffscreenCanvas = class {
  constructor(w, h) { this.width = w; this.height = h; }
  getContext() {
    return {
      putImageData() {},
      getImageData(x, y, w, h) { return { data: new Uint8ClampedArray(w * h * 4).fill(0xFF) }; },
    };
  }
};

function main() {
  const truth = { source: 'textureAtlas.test.ts', cases: [] };
  for (const s of suites) {
    suiteSetupFn();
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      setupFn();
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
