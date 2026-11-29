// Truth harness for batch779:
// editor/contrib/colorPicker/browser/standaloneColorPicker/standaloneColorPickerWidget.ts.
// Loads the REAL TypeScript source (transpiled) and supplies fake editor /
// participant / hover status bar / DOM / context-key / instantiation modules.
// The recorded JSON is replayed by test/monaco_batch779_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/colorPicker/browser/standaloneColorPicker/standaloneColorPickerWidget.ts');
const OUT = path.join(__dirname, 'batch779_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  const document = {
    createElement: (tag) => new FakeElement(tag),
    createDocumentFragment: () => new FakeElement('fragment'),
  };
  new Function('require', 'module', 'exports', 'document', code)(
    resolver, mod, mod.exports, document);
  return mod.exports;
}

let env;
function reset() {
  env = {
    journal: [],
    hasModel: true,
    above: true,
    position: { startLineNumber: 3, startColumn: 5 },
    colorHoverResult: null,
    layout: { height: 1000, width: 800 },
  };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (['dispose', 'event', 'fire', 'owner', 'layout', 'onClicked'].includes(k)) continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

class FakeElement {
  constructor(tag) {
    this.tag = tag;
    this.classes = [];
    this.styles = {};
    this.children = [];
    this.tabIndex = 0;
    this.listeners = {};
  }
  get classList() {
    const el = this;
    return {
      add(...cs) { for (const c of cs) if (!el.classes.includes(c)) el.classes.push(c); },
      contains(c) { return el.classes.includes(c); },
    };
  }
  get style() {
    const el = this;
    return new Proxy(el.styles, { set(t, k, v) { t[k] = v; return true; }, get(t, k) { return t[k]; } });
  }
  setAttribute(n, v) { this.attributes = this.attributes || {}; this.attributes[n] = v; }
  appendChild(c) { this.children.push(c); return c; }
  focus() { env.journal.push(['bodyFocus']); }
}

class FakeEmitter {
  constructor() { this.listeners = []; }
  get event() { const em = this; return (h) => { em.listeners.push(h); return { dispose() {} }; }; }
  fire(v) { env.journal.push(['fire', v && v.foundInEditor]); for (const h of this.listeners) h(v); }
  dispose() {}
}

class FakeMutableDisposable {
  constructor() { this.value = null; }
  clear() { env.journal.push(['mutableClear']); this.value = null; }
  dispose() {}
}

class FakeContextKey {
  constructor(name) { this.name = name; env.journal.push(['ctxCreate', name]); }
  set(v) { env.journal.push(['ctxSet', this.name, v]); }
}

// ---------------------------------------------------------------------------
// Fake editor / participant / color picker.
// ---------------------------------------------------------------------------
function makeEditor() {
  return {
    _getViewModel: () => ({ getPrimaryCursorState: () => ({ modelState: { position: env.position } }) }),
    getSelection: () => env.position,
    getSelections: () => [env.position],
    onDidChangeCursorPosition: (h) => { env.cursorHandler = h; return { dispose() {} }; },
    onMouseMove: (h) => { env.mouseHandler = h; return { dispose() {} }; },
    addContentWidget: () => env.journal.push(['addContentWidget']),
    removeContentWidget: () => env.journal.push(['removeContentWidget']),
    focus: () => env.journal.push(['editorFocus']),
    getOption: () => ({ above: env.above }),
    getLayoutInfo: () => ({ ...env.layout }),
    hasModel: () => env.hasModel,
    setSelection: (r) => env.journal.push(['setSelection', norm(r)]),
    layoutContentWidget: () => env.journal.push(['layoutContentWidget']),
  };
}

function makeColorPicker() {
  const saturationBox = { domNode: { clientWidth: 100 } };
  const domNode = { clientWidth: 300 };
  const enterButton = {
    button: { textContent: '' },
    onClicked: (h) => { env.enterHandler = h; },
  };
  const closeButton = { onClicked: (h) => { env.closeHandler = h; } };
  return {
    layout: () => env.journal.push(['pickerLayout']),
    body: { saturationBox, domNode, enterButton },
    header: {
      pickedColorNode: { style: {} },
      originalColorNode: { style: {} },
      closeButton,
    },
  };
}

function makeParticipant() {
  return {
    createColorHover: async (colorInfo, provider, registry) => {
      env.journal.push(['createColorHover', norm(colorInfo.range), norm(colorInfo.color)]);
      return env.colorHoverResult;
    },
    renderHoverParts: (context, parts) => {
      env.journal.push(['renderHoverParts', parts.length]);
      if (env.noRenderedParts) return null;
      return { colorPicker: makeColorPicker() };
    },
    updateEditorModel: (hover, selections) => {
      env.journal.push(['updateEditorModel', selections.length]);
      return { startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 2 };
    },
  };
}

const deps = [
  ['base/common/lifecycle.js', {
    Disposable: class Disposable { constructor() { this._d = []; } _register(o) { this._d.push(o); return o; } register(o) { return o; } dispose() { for (const x of this._d) if (x && x.dispose) x.dispose(); } },
    MutableDisposable: FakeMutableDisposable,
  }],
  ['hover/browser/hoverTypes.js', {}],
  ['browser/editorBrowser.js', {
    ContentWidgetPositionPreference: { ABOVE: 1, BELOW: 2 },
  }],
  ['common/model.js', { PositionAffinity: { None: 2 } }],
  ['common/core/position.js', {}],
  ['instantiation/common/instantiation.js', {}],
  ['hover/browser/contentHoverStatusBar.js', {
    EditorHoverStatusBar: class EditorHoverStatusBar { constructor() {} dispose() {} },
  }],
  ['keybinding/common/keybinding.js', {}],
  ['base/common/event.js', { Emitter: FakeEmitter }],
  ['common/config/editorOptions.js', { EditorOption: { hover: 'hover' } }],
  ['common/languages.js', {}],
  ['common/services/languageFeatures.js', {}],
  ['contextkey/common/contextkey.js', {}],
  ['common/core/range.js', {}],
  ['defaultDocumentColorProvider.js', {
    DefaultDocumentColorProvider: class DefaultDocumentColorProvider { constructor(w) { env.journal.push(['colorProvider']); } },
  }],
  ['common/services/editorWorker.js', {}],
  ['standaloneColorPickerParticipant.js', {}],
  ['base/browser/dom.js', {
    trackFocus: () => {
      const t = {
        onDidBlur: (h) => { env.blurHandler = h; return { dispose() {} }; },
        onDidFocus: (h) => { env.focusHandler = h; return { dispose() {} }; },
        dispose() {},
      };
      return t;
    },
  }],
  ['colorPickerParts/colorPickerInsertButton.js', {}],
  ['hover/browser/hover.js', {}],
];

// Instantiation service createInstance -> participant.
const instantiationService = { createInstance: () => makeParticipant() };

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) if (id.endsWith(k) || id === k) return v;
    return {};
  });
}

const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal.slice(), result: JSON.parse(JSON.stringify(norm(value))) }]);
}

function makeWidget(mod, opts = {}) {
  const editor = makeEditor();
  const visible = new FakeContextKey('visible');
  const focused = new FakeContextKey('focused');
  env.colorHoverResult = opts.colorHoverResult === undefined
    ? { colorHover: { id: 'hover' }, foundInEditor: false }
    : opts.colorHoverResult;
  const w = new mod.StandaloneColorPickerWidget(
    editor, visible, focused, instantiationService,
    { id: 'keybinding' }, { colorProvider: { id: 'registry' } },
    { id: 'worker' }, { id: 'hoverService' });
  return { w, editor, visible, focused };
}

(async () => {
  await run('construct_id_dom', async (mod) => {
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    return {
      id: w.getId(),
      allowEditorOverflow: w.allowEditorOverflow,
      domTag: w.getDomNode().tag,
      journal: env.journal,
    };
  });

  await run('get_position_above', async (mod) => {
    env.above = true;
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    env.journal.length = 0;
    const pos = w.getPosition();
    return { pos: norm(pos), journal: env.journal };
  });

  await run('get_position_below', async (mod) => {
    env.above = false;
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    env.journal.length = 0;
    return { pos: norm(w.getPosition()) };
  });

  await run('get_position_no_position', async (mod) => {
    env.position = null;
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    return { pos: norm(w.getPosition()) };
  });

  await run('hide', async (mod) => {
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    env.journal.length = 0;
    w.hide();
    return { journal: env.journal };
  });

  await run('focus', async (mod) => {
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    env.journal.length = 0;
    w.focus();
    return { journal: env.journal };
  });

  await run('update_editor', async (mod) => {
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r)); // triggers _render -> _colorHover set
    env.journal.length = 0;
    w.updateEditor();
    return { journal: env.journal };
  });

  await run('compute_async_no_model', async (mod) => {
    const { w } = makeWidget(mod);
    await new Promise((r) => setImmediate(r));
    env.hasModel = false;
    env.journal.length = 0;
    const r = await w._computeAsync(env.position || { startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 2 });
    return { result: norm(r), journal: env.journal };
  });

  await run('render_found_in_editor', async (mod) => {
    const { w } = makeWidget(mod, { colorHoverResult: { colorHover: { id: 'hover' }, foundInEditor: true } });
    await new Promise((r) => setImmediate(r));
    return { journal: env.journal };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
