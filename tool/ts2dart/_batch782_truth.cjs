// Truth harness for batch782:
// editor/contrib/parameterHints/browser/parameterHintsWidget.ts.
// Loads the REAL TypeScript source (transpiled) and supplies fake DOM /
// editor / context-key / markdown / scrollable / aria modules.
// The recorded JSON is replayed by test/monaco_batch782_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/parameterHints/browser/parameterHintsWidget.ts');
const OUT = path.join(__dirname, 'batch782_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  const document = { createElement: (tag) => new FakeElement(tag) };
  new Function('require', 'module', 'exports', 'document', code)(
    resolver, mod, mod.exports, document);
  return mod.exports;
}

let env;
function reset() {
  env = {
    journal: [],
    fontInfo: { fontSize: 14, lineHeight: 19, fontFamily: 'monospace' },
    layout: { height: 1000 },
    position: { lineNumber: 3, column: 5 },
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
      if (['dispose', 'event', 'fire', 'onClicked'].includes(k)) continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

class FakeElement {
  constructor(selector) {
    this.selector = selector;
    this.classes = [];
    this.styles = {};
    this.props = {};
    this.children = [];
    this.tabIndex = 0;
    this.textContent = '';
  }
  get classList() {
    const el = this;
    return {
      add(...cs) { for (const c of cs) if (!el.classes.includes(c)) el.classes.push(c); },
      remove(...cs) { for (const c of cs) { const i = el.classes.indexOf(c); if (i >= 0) el.classes.splice(i, 1); } },
      toggle(c, force) {
        const has = el.classes.includes(c);
        if (force === undefined ? !has : force) { if (!has) el.classes.push(c); }
        else { const i = el.classes.indexOf(c); if (i >= 0) el.classes.splice(i, 1); }
      },
    };
  }
  get style() {
    const el = this;
    return new Proxy(el.styles, {
      set(t, k, v) { t[k] = v; return true; },
      get(t, k) {
        if (k === 'setProperty') return (n, v) => { t[n] = v; };
        if (k === 'removeProperty') return (n) => { delete t[n]; };
        return t[k];
      },
    });
  }
  set innerText(v) { this.props.innerText = v; }
  get innerText() { return this.props.innerText; }
  set className(v) { this.classes = String(v).split(/\s+/).filter(Boolean); }
  get className() { return this.classes.join(' '); }
  appendChild(c) { this.children.push(c); return c; }
  getElementsByClassName(c) { return this.children.filter((x) => x.classes.includes(c)); }
}

class FakeDisposable { constructor(n) { this.n = n; } dispose() {} }
class FakeStore {
  constructor() { this.items = []; }
  add(o) { this.items.push(o); return o; }
  clear() { env.journal.push(['storeClear']); this.items = []; }
  dispose() {}
}
class FakeContextKey {
  constructor(name) { this.name = name; }
  set(v) { env.journal.push(['ctxSet', this.name, v]); }
  reset() { env.journal.push(['ctxReset', this.name]); }
}
class FakeEvent {
  constructor() { this.handlers = []; }
  filter() { return this; }
  call(h) { this.handlers.push(h); return new FakeDisposable('event'); }
}

function makeEditor() {
  return {
    addContentWidget: () => env.journal.push(['addContentWidget']),
    layoutContentWidget: () => env.journal.push(['layoutContentWidget']),
    onDidChangeCursorSelection: () => new FakeEvent(),
    onDidChangeConfiguration: () => new FakeEvent(),
    onDidLayoutChange: () => new FakeEvent(),
    getOption: (o) => {
      if (o === 'fontInfo') return env.fontInfo;
      return env.position;
    },
    getPosition: () => env.position,
    getLayoutInfo: () => ({ ...env.layout }),
    focus: () => env.journal.push(['editorFocus']),
  };
}

function makeModel() {
  return {
    next: () => env.journal.push(['modelNext']),
    previous: () => env.journal.push(['modelPrevious']),
  };
}

const contextKeyService = { id: 'ctx' };
const markdownRendererService = {
  render: (markdown) => {
    env.journal.push(['renderMarkdown']);
    return { element: new FakeElement('.rendered'), dispose() {} };
  },
};

const deps = [
  ['base/browser/dom.js', {
    $: (s) => new FakeElement(s),
    append: (p, c) => { p.appendChild(c); return c; },
    addDisposableListener: (el, type, h) => new FakeDisposable('listener'),
    EventHelper: { stop: () => env.journal.push(['eventStop']) },
    setProperty: (el, n, v) => { el.styles[n] = v; },
  }],
  ['base/browser/ui/aria/aria.js', { alert: (m) => env.journal.push(['alert', m]) }],
  ['base/browser/ui/scrollbar/scrollableElement.js', {
    DomScrollableElement: class DomScrollableElement {
      constructor(el, opts) { this.el = el; }
      getDomNode() { return this.el; }
      scanDomNode() { env.journal.push(['scanDomNode']); }
      dispose() {}
    },
  }],
  ['base/common/codicons.js', { Codicon: { chevronDown: { id: 'chevronDown' }, chevronUp: { id: 'chevronUp' } } }],
  ['base/common/event.js', { Event: { chain: (a, b) => (h) => new FakeDisposable('chain') } }],
  ['base/common/htmlContent.js', {}],
  ['base/common/lifecycle.js', {
    Disposable: class Disposable { constructor() { this._d = []; } _register(o) { this._d.push(o); return o; } register(o) { this._d.push(o); return o; } dispose() {} },
    DisposableStore: FakeStore,
  }],
  ['base/common/strings.js', { escapeRegExpCharacters: (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') }],
  ['base/common/types.js', { assertReturnsDefined: (v) => v }],
  ['browser/editorBrowser.js', { ContentWidgetPositionPreference: { ABOVE: 1, BELOW: 2 } }],
  ['browser/editorMarkdownSanitizer.js', { getEditorMarkdownSanitizerConfig: () => ({}) }],
  ['common/config/editorOptions.js', { EditorOption: { fontInfo: 'fontInfo' } }],
  ['common/config/fontInfo.js', { EDITOR_FONT_DEFAULTS: { fontFamily: 'monospace' } }],
  ['common/languages.js', {}],
  ['platform/markdown/browser/markdownRenderer.js', {}],
  ['base/browser/markdownRenderer.js', {}],
  ['parameterHintsModel.js', { ParameterHintsModel: class ParameterHintsModel {} }],
  ['provideSignatureHelp.js', {
    Context: {
      Visible: { bindTo: () => new FakeContextKey('visible') },
      MultipleSignatures: { bindTo: () => new FakeContextKey('multiple') },
    },
  }],
  ['nls.js', { localize: (k, m, ...a) => { let out = m; a.forEach((v, i) => { out = out.replace('{' + i + '}', String(v)); }); return out; } }],
  ['platform/contextkey/common/contextkey.js', {}],
  ['platform/theme/common/colorRegistry.js', { listHighlightForeground: 'highlight', registerColor: () => {} }],
  ['platform/theme/common/iconRegistry.js', { registerIcon: (id) => ({ id }) }],
  ['base/common/themables.js', { ThemeIcon: { asCSSSelector: (icon) => '.codicon-' + icon.id } }],
];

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

function makeWidget(mod) {
  return new mod.ParameterHintsWidget(makeEditor(), makeModel(), contextKeyService, markdownRendererService);
}

function signature(label, params, opts = {}) {
  return {
    label,
    parameters: params,
    documentation: opts.documentation,
    activeParameter: opts.activeParameter,
  };
}

function hints(signatures, activeSignature = 0, activeParameter = 0) {
  return { signatures, activeSignature, activeParameter };
}

(async () => {
  await run('show_hide_state', async (mod) => {
    const w = makeWidget(mod);
    const result = { id: w.getId(), initialVisible: w.visible };
    w.show();
    result.afterShow = w.visible;
    result.positionAfterShow = norm(w.getPosition());
    w.hide();
    result.afterHide = w.visible;
    result.positionAfterHide = norm(w.getPosition());
    return { result, journal: env.journal };
  });

  await run('get_position_visible', async (mod) => {
    const w = makeWidget(mod);
    w.show();
    env.journal.length = 0;
    return { pos: norm(w.getPosition()) };
  });

  await run('render_no_params', async (mod) => {
    const w = makeWidget(mod);
    w.show();
    w.render(hints([signature('foo()', [])], 0, 0));
    return { announced: w.announcedLabel, journal: env.journal };
  });

  await run('render_string_params', async (mod) => {
    const w = makeWidget(mod);
    w.show();
    const s = signature('foo(a, b)', [
      { label: 'a', documentation: 'first param' },
      { label: 'b', documentation: 'second param' },
    ], { documentation: 'function doc' });
    w.render(hints([s], 0, 1));
    return { announced: w.announcedLabel, journal: env.journal };
  });

  await run('render_multiple_signatures', async (mod) => {
    const w = makeWidget(mod);
    w.show();
    const s1 = signature('f(a)', [{ label: 'a' }]);
    const s2 = signature('f(a, b)', [{ label: 'a' }, { label: 'b' }]);
    w.render(hints([s1, s2], 1, 1));
    const el = w.domNodes && w.domNodes.overloads;
    return { overloads: el ? el.textContent : null, journal: env.journal };
  });

  await run('announce_once', async (mod) => {
    const w = makeWidget(mod);
    w.show();
    const s = signature('f(a)', [{ label: 'a', documentation: 'doc' }]);
    w.render(hints([s], 0, 0));
    env.journal.length = 0;
    w.render(hints([s], 0, 0));
    return { announced: w.announcedLabel, journal: env.journal };
  });

  await run('get_offsets_range_label', async (mod) => {
    const w = makeWidget(mod);
    const s = signature('foo(bar, baz)', [{ label: [4, 7] }, { label: [9, 12] }]);
    return { offsets: w.getParameterLabelOffsets(s, 1) };
  });

  await run('get_offsets_regex', async (mod) => {
    const w = makeWidget(mod);
    const s = signature('foo(bar, baz)', [{ label: 'bar' }, { label: 'baz' }]);
    return { offsets: [w.getParameterLabelOffsets(s, 0), w.getParameterLabelOffsets(s, 1)] };
  });

  await run('has_docs', async (mod) => {
    const w = makeWidget(mod);
    const withDoc = signature('f(a)', [{ label: 'a', documentation: 'doc' }]);
    const withoutDoc = signature('f(a)', [{ label: 'a' }]);
    return {
      withParamDoc: w.hasDocs(withDoc, withDoc.parameters[0]),
      withoutDoc: w.hasDocs(withoutDoc, withoutDoc.parameters[0]),
      sigDoc: w.hasDocs(signature('f', [], { documentation: 'sig' }), null),
    };
  });

  await run('next_previous', async (mod) => {
    const w = makeWidget(mod);
    env.journal.length = 0;
    w.next();
    w.previous();
    return { journal: env.journal };
  });

  await run('update_font_and_maxheight', async (mod) => {
    const w = makeWidget(mod);
    w.getDomNode();
    env.journal.length = 0;
    const el = w.getDomNode();
    return { styles: norm(el.styles), journal: env.journal };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
