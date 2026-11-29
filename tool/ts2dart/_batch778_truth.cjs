// Truth harness for batch778: base/browser/ui/button/button.ts.
// Loads the REAL TypeScript source (transpiled) and supplies fake DOM /
// Emitter / hover / gesture / focus-tracker / markdown / theme modules.
// Every case starts from a fresh `env`. The recorded JSON is replayed
// verbatim by test/monaco_batch778_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'base/browser/ui/button/button.ts');
const OUT = path.join(__dirname, 'batch778_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  const document = { createElement: (tag) => new FakeElement(tag) };
  new Function('require', 'module', 'exports', 'document', 'MouseEvent', code)(
    resolver, mod, mod.exports, document, FakeMouseEvent);
  return mod.exports;
}

let env;
function reset() {
  env = { journal: [] };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.id === 'string') return v.id;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (['dispose', 'event', 'fire', 'owner', 'element', 'update'].includes(k)) continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

class FakeMouseEvent {
  constructor(type) { this.type = type; }
  preventDefault() {}
  stopPropagation() {}
}

// ---------------------------------------------------------------------------
// Fake DOM.
// ---------------------------------------------------------------------------
class FakeElement {
  constructor(tag) {
    this.tag = tag;
    this.classes = [];
    this.attributes = {};
    this._styles = {};
    this.tabIndex = 0;
    this.children = [];
    this.listeners = {};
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
      contains(c) { return el.classes.includes(c); },
      get value() { return el.classes.join(' '); },
      set value(v) { el.classes = String(v).split(/\s+/).filter(Boolean); },
      [Symbol.iterator]() { return el.classes[Symbol.iterator](); },
    };
  }
  get style() {
    const el = this;
    return new Proxy(el._styles, {
      get(t, k) { return t[k]; },
      set(t, k, v) { t[k] = v; return true; },
    });
  }
  setAttribute(n, v) { this.attributes[n] = String(v); }
  getAttribute(n) { return Object.prototype.hasOwnProperty.call(this.attributes, n) ? this.attributes[n] : null; }
  appendChild(c) { this.children.push(c); return c; }
  append(...cs) { this.children.push(...cs); }
  remove() {}
  focus() { env.journal.push(['focus']); }
  blur() { env.journal.push(['blur']); }
  dispatchEvent(ev) {
    const hs = this.listeners[ev.type] || [];
    for (const h of hs) h(ev);
  }
  addEventListener(type, h) {
    (this.listeners[type] = this.listeners[type] || []).push(h);
    return { dispose() {} };
  }
  querySelector() { return null; }
}

function descEl(el) {
  if (!el) return null;
  return {
    tag: el.tag,
    classes: el.classes,
    attributes: norm(el.attributes),
    styles: norm(el._styles),
    tabIndex: el.tabIndex,
    textContent: el.textContent,
  };
}

class FakeEmitter {
  constructor(name) { this.name = name; this.listeners = []; }
  get event() {
    const em = this;
    return (handler) => { em.listeners.push(handler); return { dispose() {} }; };
  }
  fire(v) { for (const h of this.listeners) h(v); }
  dispose() {}
}

class FakeFocusTracker {
  constructor() { this.focusHandlers = []; this.blurHandlers = []; }
  get onDidFocus() { const t = this; return (h) => { t.focusHandlers.push(h); return { dispose() {} }; }; }
  get onDidBlur() { const t = this; return (h) => { t.blurHandlers.push(h); return { dispose() {} }; }; }
  focus() { for (const h of this.focusHandlers) h(); }
  blur() { for (const h of this.blurHandlers) h(); }
}

// ---------------------------------------------------------------------------
// Fake modules.
// ---------------------------------------------------------------------------
let lastFocusTracker;
const domDeps = {
  $: (selector) => new FakeElement(selector),
  addDisposableListener: (el, type, handler) => {
    el.addEventListener(type, handler);
    return { dispose() {} };
  },
  EventHelper: { stop: (e) => { env.journal.push(['eventStop']); } },
  EventType: { CLICK: 'click', KEY_DOWN: 'keydown', MOUSE_OVER: 'mouseover', MOUSE_OUT: 'mouseout' },
  isActiveElement: () => false,
  reset: (el, ...children) => { el.children = [...children]; },
  trackFocus: () => { lastFocusTracker = new FakeFocusTracker(); return lastFocusTracker; },
};

const deps = [
  ['contextmenu.js', {}],
  ['dom.js', domDeps],
  ['keyboardEvent.js', {
    StandardKeyboardEvent: class StandardKeyboardEvent {
      constructor(e) { this.e = e; }
      equals(k) { return this.e.keyCode === k; }
    },
  }],
  ['markdownRenderer.js', {
    renderMarkdown: () => ({ element: { querySelector: () => null }, dispose() {} }),
    renderAsPlaintext: (v) => typeof v === 'string' ? v : (v.value || ''),
  }],
  ['touch.js', { Gesture: { addTarget: () => ({ dispose() {} }) }, EventType: { Tap: 'tap' } }],
  ['hover/hoverDelegateFactory.js', {
    createInstantHoverDelegate: () => ({ id: 'instant' }),
    getDefaultHoverDelegate: () => ({ id: 'default' }),
  }],
  ['hover/hoverDelegate.js', {}],
  ['hover/hover.js', {}],
  ['hover/hoverDelegate2.js', {
    getBaseLayerHoverDelegate: () => ({
      setupManagedHover: () => ({ update: (t) => env.journal.push(['hoverUpdate', t]), dispose() {} }),
    }),
  }],
  ['iconLabel/iconLabels.js', { renderLabelWithIcons: (s) => [s] }],
  ['common/actions.js', {
    toAction: (o) => ({ ...o, label: o.label }),
  }],
  ['common/codicons.js', { Codicon: { dropDownButton: { id: 'dropDownButton' } } }],
  ['common/color.js', { Color: { white: { toString: () => '#ffffff' } } }],
  ['common/event.js', { Emitter: FakeEmitter, Event: {} }],
  ['common/htmlContent.js', {
    isMarkdownString: (o) => !!(o && o.__markdown),
    markdownStringEqual: (a, b) => a === b,
  }],
  ['common/keyCodes.js', { KeyCode: { Enter: 3, Space: 10, Escape: 9, UpArrow: 16, DownArrow: 18, LeftArrow: 15, RightArrow: 17 } }],
  ['common/lifecycle.js', {
    Disposable: class Disposable { constructor() { this._d = []; } _register(o) { this._d.push(o); return o; } register(o) { this._d.push(o); return o; } dispose() { for (const x of this._d) if (x.dispose) x.dispose(); } },
    DisposableStore: class DisposableStore { constructor() { this._d = []; } add(o) { this._d.push(o); return o; } clear() { this._d = []; } dispose() { for (const x of this._d) if (x.dispose) x.dispose(); this._d = []; } },
  }],
  ['common/themables.js', { ThemeIcon: { asClassNameArray: (icon) => ['codicon', 'codicon-' + (icon.id || 'x')] } }],
  ['nls.js', { localize: (k, m, ...a) => m }],
  ['dropdown/dropdown.js', {}],
  ['domSanitize.js', { safeSetInnerHtml: () => {} }],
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
  const snapshot = JSON.parse(JSON.stringify(norm(value)));
  truth.cases.push([name, { journal: env.journal.slice(), result: snapshot }]);
}

function makeButton(mod, extra = {}) {
  const container = new FakeElement('div');
  const button = new mod.Button(container, {
    ...mod.unthemedButtonStyles,
    buttonBackground: 'red',
    buttonHoverBackground: 'blue',
    ...extra,
  });
  return { container, button };
}

(async () => {
  // --- Official case: disabling a hovered button clears hover background.
  await run('disable_hovered_clears_background', async (mod) => {
    const { button } = makeButton(mod);
    const backgrounds = [button.element.style.backgroundColor];
    button.element.dispatchEvent(new FakeMouseEvent('mouseover'));
    backgrounds.push(button.element.style.backgroundColor);
    button.enabled = false;
    backgrounds.push(button.element.style.backgroundColor);
    button.element.dispatchEvent(new FakeMouseEvent('mouseout'));
    button.element.dispatchEvent(new FakeMouseEvent('mouseover'));
    backgrounds.push(button.element.style.backgroundColor);
    return { backgrounds };
  });

  // --- enabled toggling: class + aria + tabindex.
  await run('enabled_toggle', async (mod) => {
    const { button } = makeButton(mod);
    const result = {
      initial: button.enabled,
      initialClasses: button.element.classes.slice(),
      initialAria: button.element.getAttribute('aria-disabled'),
      initialTabIndex: button.element.tabIndex,
    };
    button.enabled = false;
    result.disabled = button.enabled;
    result.disabledClasses = button.element.classes.slice();
    result.disabledAria = button.element.getAttribute('aria-disabled');
    button.enabled = true;
    result.reenabled = button.enabled;
    result.reenabledClasses = button.element.classes.slice();
    result.reenabledAria = button.element.getAttribute('aria-disabled');
    result.reenabledTabIndex = button.element.tabIndex;
    button.dispose();
    return result;
  });

  // --- secondary button styles.
  await run('secondary_styles', async (mod) => {
    const container = new FakeElement('div');
    const b = new mod.Button(container, {
      ...mod.unthemedButtonStyles,
      secondary: true,
      buttonSecondaryBackground: 'green',
      buttonSecondaryHoverBackground: 'yellow',
      buttonSecondaryForeground: 'white',
      buttonSecondaryBorder: 'gray',
    });
    const result = {
      classes: b.element.classes.slice(),
      bg: b.element.style.backgroundColor,
      fg: b.element.style.color,
      border: b.element.style.border,
    };
    b.element.dispatchEvent(new FakeMouseEvent('mouseover'));
    result.hoverBg = b.element.style.backgroundColor;
    b.element.dispatchEvent(new FakeMouseEvent('mouseout'));
    result.outBg = b.element.style.backgroundColor;
    b.dispose();
    return result;
  });

  // --- checked toggling.
  await run('checked_toggle', async (mod) => {
    const { button } = makeButton(mod);
    const result = { initial: button.checked };
    button.checked = true;
    result.enabled = button.checked;
    result.classes = button.element.classes.slice();
    result.ariaPressed = button.element.getAttribute('aria-pressed');
    button.checked = false;
    result.disabled = button.checked;
    result.disabledClasses = button.element.classes.slice();
    result.disabledAriaPressed = button.element.getAttribute('aria-pressed');
    button.dispose();
    return result;
  });

  // --- focus tracker drives hover style while enabled.
  await run('focus_hover_style', async (mod) => {
    const { button } = makeButton(mod);
    const result = { initialBg: button.element.style.backgroundColor };
    lastFocusTracker.focus();
    result.focusBg = button.element.style.backgroundColor;
    lastFocusTracker.blur();
    result.blurBg = button.element.style.backgroundColor;
    button.dispose();
    return result;
  });

  // --- unthemedButtonStyles constant.
  await run('unthemed_styles', async (mod) => {
    return { styles: norm(mod.unthemedButtonStyles) };
  });

  // --- icon setter class list.
  await run('icon_setter', async (mod) => {
    const { button } = makeButton(mod);
    button.icon = { id: 'sparkle' };
    const result = { classes: button.element.classes.slice() };
    button.dispose();
    return result;
  });

  // --- setAriaLabel / setTitle.
  await run('aria_label_title', async (mod) => {
    const { button } = makeButton(mod);
    button.setAriaLabel('custom label');
    const result = { aria: button.element.getAttribute('aria-label') };
    button.setTitle('hello');
    result.journal = env.journal;
    button.dispose();
    return result;
  });

  // --- disabled option skips hover feedback.
  await run('disabled_option', async (mod) => {
    const container = new FakeElement('div');
    const b = new mod.Button(container, {
      ...mod.unthemedButtonStyles, buttonBackground: 'red', buttonHoverBackground: 'blue', disabled: true,
    });
    const result = { enabled: b.enabled, classes: b.element.classes.slice() };
    b.element.dispatchEvent(new FakeMouseEvent('mouseover'));
    result.hoverBg = b.element.style.backgroundColor;
    b.dispose();
    return result;
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
