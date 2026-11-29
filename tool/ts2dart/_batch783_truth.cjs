// Batch 783 truth generator: loads the REAL menuEntryActionViewItem.ts,
// fakes all service/DOM collaborators, records journal + result for the
// pure-logic + primary-action-selection paths exercised by the official tests.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(ROOT, 'platform/actions/browser/menuEntryActionViewItem.ts');

function transpile() {
  const src = fs.readFileSync(SRC, 'utf8');
  return ts.transpileModule(src, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (v instanceof RegExp) return '[RegExp]';
  const out = {};
  for (const k of Object.keys(v)) {
    if (typeof v[k] === 'function') continue;
    out[k] = norm(v[k], seen);
  }
  return out;
}

const truth = { source: 'menuEntryActionViewItem.ts', cases: [] };

function makeDeps(env) {
  class FakeDisposable {
    constructor(kind) { this.kind = kind; }
    dispose() { env.journal.push(['dispose', this.kind]); }
  }
  class FakeMutableDisposable {
    constructor() { this.value = undefined; }
  }
  class FakeDisposableStore {
    constructor() { this.items = []; }
    add(o) { this.items.push(o); return o; }
    clear() { env.journal.push(['clearDisposables']); this.items = []; }
  }
  class ActionRunner {
    onWillRun(handler) { env.journal.push(['onWillRun']); this._willRun = handler; return new FakeDisposable('willRun'); }
    onDidRun(handler) { return new FakeDisposable('didRun'); }
    run(action) { env.journal.push(['run', action && action.id]); }
  }
  class Separator {
    constructor() { this.id = 'separator'; }
    static get ID() { return 'separator'; }
    static clean(actions) {
      env.journal.push(['separatorClean', actions.map((a) => (a && a.id) || String(a))]);
      const out = [];
      for (const a of actions) {
        if (a instanceof Separator) {
          if (out.length && !(out[out.length - 1] instanceof Separator)) out.push(a);
        } else {
          out.push(a);
        }
      }
      if (out.length && out[out.length - 1] instanceof Separator) out.pop();
      return out;
    }
  }
  class SubmenuAction {
    constructor(actions) { this.actions = actions; }
  }
  class MenuItemAction {
    constructor(spec) {
      this.id = spec.id;
      this.label = spec.label ?? spec.id;
      this.enabled = spec.enabled ?? true;
      this.checked = spec.checked ?? false;
      this.alt = spec.alt ? new MenuItemAction(spec.alt) : undefined;
      this.class = spec.class;
      this.item = spec.item ?? { icon: spec.icon, toggled: spec.toggled };
    }
  }
  class SubmenuItemAction extends SubmenuAction {
    constructor(item, opts, actions) {
      super(actions);
      this.item = item;
      this.id = 'submenuitem.' + item.submenu.id;
    }
  }
  // Base classes used via `extends` / `super`.
  class BaseActionViewItem {
    constructor(action, action2) { this.action = action2 ?? action; this.element = null; }
    _register(o) { return o; }
    render() {}
    setActionContext() {}
    focus() {}
    blur() {}
    setFocusable() {}
    get actionRunner() { return this._actionRunner; }
    set actionRunner(v) { this._actionRunner = v; }
  }
  class ActionViewItem extends BaseActionViewItem {
    constructor(action, action2, options) { super(action, action2); this.options = options ?? {}; }
  }
  class SelectActionViewItem extends BaseActionViewItem {}
  class DropdownMenuActionViewItem extends BaseActionViewItem {
    constructor(action, actions, contextMenuService, options) {
      super(null, action);
      this._actions = actions;
      this.options = options;
      this.actionRunner = options && options.actionRunner;
      this.onDidChangeVisibility = { event() {} };
    }
    getActions() { return typeof this._actions === 'function' ? this._actions.getActions() : this._actions; }
  }
  const ModifierKeyEmitter = {
    getInstance: () => ({
      keyStatus: { altKey: env.altKey ?? false, shiftKey: env.shiftKey ?? false },
      event: () => new FakeDisposable('altEvent'),
      resetKeyStatus() {},
    }),
  };
  const ThemeIcon = {
    isThemeIcon: (icon) => !!(icon && icon.id),
    asClassName: (icon) => 'codicon codicon-' + icon.id,
    asClassNameArray: (icon) => ['codicon', 'codicon-' + icon.id],
  };

  return {
    'base/common/lifecycle.js': {
      Disposable: class { constructor() {} _register(o) { return o; } dispose() {} },
      DisposableStore: FakeDisposableStore,
      MutableDisposable: FakeMutableDisposable,
      toDisposable: (fn) => ({ dispose: fn }),
      combinedDisposable: (...a) => ({ dispose() {} }),
    },
    'base/common/event.js': {
      Event: { None: { event() {} } },
    },
    'base/common/actions.js': { ActionRunner, Separator, SubmenuAction },
    'base/common/types.js': { assertType: (v) => v },
    'base/common/errors.js': { NotSupportedError: class extends Error {} },
    'base/common/keybindingLabels.js': { UILabelProvider: { modifierLabels: { altKey: 'Alt' } } },
    'base/common/platform.js': { OS: 1 },
    'base/common/themables.js': { ThemeIcon },
    'base/browser/ui/actionbar/actionViewItems.js': { ActionViewItem, BaseActionViewItem, SelectActionViewItem },
    'base/browser/ui/dropdown/dropdown.js': {},
    'base/browser/ui/dropdown/dropdownActionViewItem.js': { DropdownMenuActionViewItem },
    'base/browser/ui/hover/hoverDelegate.js': {},
    'base/browser/ui/selectBox/selectBox.js': { SeparatorSelectOption: { text: 'separator' } },
    'action/common/action.js': { isICommandActionToggleInfo: (t) => !!(t && t.icon) },
    'actions/common/actions.js': { MenuItemAction, SubmenuItemAction },
    'common/actions.js': { MenuItemAction, SubmenuItemAction },
    'nls.js': { localize: (key, template, args) => {
      let s = template;
      if (Array.isArray(args)) args.forEach((a, i) => { s = s.replaceAll('{' + i + '}', String(a)); });
      return s;
    } },
    'base/browser/dom.js': {
      $: (tag) => ({ tag, classList: { add() {}, remove() {}, toggle() {} }, style: {} }),
      addDisposableListener: () => new FakeDisposable('listener'),
      append: (parent, child) => child,
      prepend: (parent, child) => child,
      EventType: { KEY_DOWN: 'keydown' },
      ModifierKeyEmitter,
    },
    'base/browser/keyboardEvent.js': { StandardKeyboardEvent: class { constructor() {} equals() { return false; } stopPropagation() {} } },
    'base/browser/cssValue.js': { asCSSUrl: (v) => 'url(' + v + ')' },
    'base/browser/ui/animations/animations.js': { captureAnimationTarget: () => ({}), triggerClickAnimation: () => {} },
    'theme/browser/defaultStyles.js': { defaultSelectBoxStyles: {} },
    'theme/common/colorRegistry.js': { asCssVariable: (v) => String(v), selectBorder: 'border' },
    'theme/common/theme.js': { isDark: () => false },
    'window/common/window.js': { hasNativeContextMenu: () => false },
    _classes: { Separator, SubmenuAction, MenuItemAction, SubmenuItemAction, ActionRunner },
  };
}

function loadModule(env) {
  const deps = makeDeps(env);
  // Separate the synthetic `_classes` key out of the resolver table.
  const resolverTable = { ...deps };
  delete resolverTable._classes;
  const resolver = (id) => {
    for (const [key, val] of Object.entries(resolverTable)) {
      if (id.endsWith(key)) return val;
    }
    return new Proxy({}, { get: () => () => {} });
  };
  const code = transpile();
  const document = { createElement: () => ({ classList: { add() {}, remove() {} }, style: {} }) };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'document', code)(resolver, mod, mod.exports, document);
  return { exports: mod.exports, classes: deps._classes };
}

function run(name, fn) {
  const env = { journal: [], altKey: false, shiftKey: false };
  const loaded = loadModule(env);
  const value = fn(loaded.exports, loaded.classes, env);
  const snapshot = JSON.parse(JSON.stringify(norm(value)));
  truth.cases.push([name, { journal: env.journal.slice(), result: snapshot }]);
}

// ---- Cases -----------------------------------------------------------------

run('flat_context_navigation_primary', (mod) => {
  const groups = [
    ['navigation', [{ id: 'nav1' }, { id: 'nav2' }]],
    ['1_edit', [{ id: 'edit1' }]],
  ];
  const flat = mod.getFlatContextMenuActions(groups);
  return { ids: flat.map((x) => (x && x.id) || '[separator]') };
});

run('context_primary_secondary', (mod) => {
  const groups = [
    ['navigation', [{ id: 'nav' }]],
    ['1_edit', [{ id: 'edit' }]],
    ['2_other', [{ id: 'other' }]],
  ];
  const r = mod.getContextMenuActions(groups);
  return {
    primary: r.primary.map((x) => (x && x.id) || '[separator]'),
    secondary: r.secondary.map((x) => (x && x.id) || '[separator]'),
  };
});

run('flat_context_custom_primary_group', (mod) => {
  const groups = [
    ['navigation', [{ id: 'nav' }]],
    ['foo', [{ id: 'foo1' }]],
  ];
  const flat = mod.getFlatContextMenuActions(groups, 'foo');
  return { ids: flat.map((x) => (x && x.id) || '[separator]') };
});

run('actionbar_primary_separators', (mod) => {
  const groups = [
    ['navigation', [{ id: 'a' }, { id: 'b' }]],
    ['1_edit', [{ id: 'c' }]],
  ];
  const r = mod.getActionBarActions(groups, undefined, undefined, true);
  return {
    primary: r.primary.map((x) => (x && x.id) || '[separator]'),
    secondary: r.secondary.map((x) => (x && x.id) || '[separator]'),
  };
});

run('flat_actionbar_inline_submenu', (mod, classes) => {
  const { SubmenuAction, Separator } = classes;
  const sub = new SubmenuAction([{ id: 's1' }, { id: 's2' }]);
  const groups = [
    ['navigation', [sub, { id: 'a' }]],
  ];
  const flat = mod.getFlatActionBarActions(
    groups,
    undefined,
    (action, group, size) => action === sub && size > 0,
    false,
  );
  return { ids: flat.map((x) => (x && x.id) || '[separator]') };
});

run('fill_actionbar_no_inline', (mod, classes) => {
  const { SubmenuAction } = classes;
  const sub = new SubmenuAction([{ id: 's1' }, { id: 's2' }]);
  const groups = [['navigation', [sub, { id: 'a' }]]];
  const target = { primary: [], secondary: [] };
  mod.fillInActionBarActions(groups, target);
  return {
    primary: target.primary.map((x) => (x instanceof SubmenuAction ? '[submenu]' : x.id)),
    secondary: target.secondary.map((x) => (x && x.id) || '[separator]'),
  };
});

// DropdownWithDefaultActionViewItem: default action selection from persisted id.
// We construct the Dropdown through the real class using a stub command service.
run('dropdown_default_first_action', (mod, classes, env) => {
  const { SubmenuItemAction, MenuItemAction } = classes;
  const first = new MenuItemAction({ id: 'first', title: 'first', toggled: { icon: 'check' } });
  const second = new MenuItemAction({ id: 'second', title: 'second' });
  const submenu = new SubmenuItemAction({ submenu: { id: 'test.menu' }, title: 'Run', isSplitButton: {} }, undefined, [first, second]);
  const storage = { data: {}, get(k) { return this.data[k]; }, store(k, v) { this.data[k] = v; } };
  const insta = { createInstance(t, a) { return { action: a, render() {} }; } };
  const cmd = { onDidExecuteCommand: () => ({ dispose() {} }) };
  const item = new mod.DropdownWithDefaultActionViewItem(
    submenu,
    { togglePrimaryAction: true },
    { lookupKeybinding: () => undefined },
    {},
    {},
    {},
    insta,
    storage,
    cmd,
  );
  return { defaultActionId: item._defaultAction && item._defaultAction.action && item._defaultAction.action.id };
});

run('dropdown_persisted_known_action', (mod, classes, env) => {
  const { SubmenuItemAction, MenuItemAction } = classes;
  const first = new MenuItemAction({ id: 'first', title: 'first', toggled: { icon: 'check' } });
  const second = new MenuItemAction({ id: 'second', title: 'second' });
  const submenu = new SubmenuItemAction({ submenu: { id: 'test.menu' }, title: 'Run', isSplitButton: {} }, undefined, [first, second]);
  const storage = { data: { 'test.menu_lastActionId': 'second' }, get(k) { return this.data[k]; }, store(k, v) { this.data[k] = v; } };
  const insta = { createInstance(t, a) { return { action: a, render() {} }; } };
  const cmd = { onDidExecuteCommand: () => ({ dispose() {} }) };
  const item = new mod.DropdownWithDefaultActionViewItem(
    submenu, { togglePrimaryAction: true },
    { lookupKeybinding: () => undefined }, {}, {}, {}, insta, storage, cmd,
  );
  return { defaultActionId: item._defaultAction && item._defaultAction.action && item._defaultAction.action.id };
});

run('dropdown_persisted_unknown_falls_back', (mod, classes, env) => {
  const { SubmenuItemAction, MenuItemAction } = classes;
  const first = new MenuItemAction({ id: 'first', title: 'first', toggled: { icon: 'check' } });
  const second = new MenuItemAction({ id: 'second', title: 'second' });
  const submenu = new SubmenuItemAction({ submenu: { id: 'test.menu' }, title: 'Run', isSplitButton: {} }, undefined, [first, second]);
  const storage = { data: { 'test.menu_lastActionId': 'removed' }, get(k) { return this.data[k]; }, store(k, v) { this.data[k] = v; } };
  const insta = { createInstance(t, a) { return { action: a, render() {} }; } };
  const cmd = { onDidExecuteCommand: () => ({ dispose() {} }) };
  const item = new mod.DropdownWithDefaultActionViewItem(
    submenu, { togglePrimaryAction: true },
    { lookupKeybinding: () => undefined }, {}, {}, {}, insta, storage, cmd,
  );
  return { defaultActionId: item._defaultAction && item._defaultAction.action && item._defaultAction.action.id };
});

run('dropdown_no_toggle_ignores_persisted', (mod, classes, env) => {
  const { SubmenuItemAction, MenuItemAction } = classes;
  const first = new MenuItemAction({ id: 'first', title: 'first', toggled: { icon: 'check' } });
  const second = new MenuItemAction({ id: 'second', title: 'second' });
  const submenu = new SubmenuItemAction({ submenu: { id: 'test.menu' }, title: 'Run', isSplitButton: {} }, undefined, [first, second]);
  const storage = { data: { 'test.menu_lastActionId': 'second' }, get(k) { return this.data[k]; }, store(k, v) { this.data[k] = v; } };
  const insta = { createInstance(t, a) { return { action: a, render() {} }; } };
  const cmd = { onDidExecuteCommand: () => ({ dispose() {} }) };
  const item = new mod.DropdownWithDefaultActionViewItem(
    submenu, { togglePrimaryAction: false },
    { lookupKeybinding: () => undefined }, {}, {}, {}, insta, storage, cmd,
  );
  return { defaultActionId: item._defaultAction && item._defaultAction.action && item._defaultAction.action.id };
});

run('dropdown_exclude_primary_ids', (mod, classes, env) => {
  const { SubmenuItemAction, MenuItemAction } = classes;
  const first = new MenuItemAction({ id: 'first', title: 'first', toggled: { icon: 'check' } });
  const second = new MenuItemAction({ id: 'second', title: 'second' });
  const submenu = new SubmenuItemAction({ submenu: { id: 'test.menu' }, title: 'Run', isSplitButton: {} }, undefined, [first, second]);
  const storage = { data: {}, get(k) { return this.data[k]; }, store(k, v) { this.data[k] = v; } };
  const insta = { createInstance(t, a) { return { action: a, render() {} }; } };
  const cmd = { onDidExecuteCommand: () => ({ dispose() {} }) };
  const item = new mod.DropdownWithDefaultActionViewItem(
    submenu, { togglePrimaryAction: true, excludePrimaryActionFromDropdown: true },
    { lookupKeybinding: () => undefined }, {}, {}, {}, insta, storage, cmd,
  );
  const actions = item._dropdown && item._dropdown._actions;
  let ids = null;
  if (actions && typeof actions.getActions === 'function') {
    ids = actions.getActions().map((a) => (a && a.id) || String(a));
  } else if (Array.isArray(actions)) {
    ids = actions.map((a) => (a && a.id) || String(a));
  }
  return { defaultActionId: item._defaultAction && item._defaultAction.action && item._defaultAction.action.id, dropdownIds: ids };
});

console.log(JSON.stringify(truth, null, 2));
