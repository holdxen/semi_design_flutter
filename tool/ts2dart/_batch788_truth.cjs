// Truth harness for batch788: editor/contrib/hover/browser/markdownHoverParticipant.ts.
// Loads the REAL TypeScript source (transpiled) with fakes for the DOM /
// service / hover modules, and records computeSync / isValidForHoverAnchor /
// createLoadingMessage / supportsVerbosityAction results.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/hover/browser/markdownHoverParticipant.ts');
const OUT = path.join(__dirname, 'batch788_truth.json');

function transpile() {
  return ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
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
  getStartPosition() { return { lineNumber: this.startLineNumber, column: this.startColumn }; }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}

const truth = { source: 'markdownHoverParticipant.ts', cases: [] };

function makeDeps(env) {
  const HoverAnchorType = { Range: 0, Mouse: 1 };
  const HoverVerbosityAction = { Increase: 0, Decrease: 1 };
  const TreeVisibility = {};
  class MarkdownString {
    constructor() { this.value = ''; }
    appendText(t) { this.value += t; return this; }
  }
  const isEmptyMarkdownString = (m) => {
    if (!m) return true;
    const v = Array.isArray(m) ? m.map((x) => x.value || '').join('') : (m.value || '');
    return v.length === 0;
  };
  const asArray = (x) => Array.isArray(x) ? x : [x];
  return {
    'base/browser/dom.js': {
      $: () => fakeElement(),
      getDomNodePagePosition: () => ({ left: 0, top: 0, width: 0, height: 0 }),
    },
    'base/common/arrays.js': {
      asArray,
      compareBy: () => (a, b) => a - b,
      numberComparator: (a, b) => a - b,
    },
    'base/common/cancellation.js': {
      CancellationToken: {},
      CancellationTokenSource: class { constructor() { this.token = {}; } dispose() {} cancel() {} },
    },
    'base/common/htmlContent.js': {
      MarkdownString,
      isEmptyMarkdownString,
      isMarkdownString: (x) => !!(x && typeof x.value === 'string'),
    },
    'base/common/lifecycle.js': {
      DisposableStore: class { add(o) { return o; } dispose() {} clear() {} },
      toDisposable: (fn) => ({ dispose: fn }),
    },
    'base/common/errors.js': { onUnexpectedExternalError: () => {} },
    'base/common/event.js': { Event: { None: () => () => ({ dispose() {} }) } },
    'base/common/async.js': {
      AsyncIterableProducer: { EMPTY: (async function* () {})() },
    },
    'base/common/codicons.js': { Codicon: { addSmall: { id: 'add-small' }, removeSmall: { id: 'remove-small' } } },
    'base/common/themables.js': { ThemeIcon: { isThemeIcon: () => false, asClassNameArray: () => [] } },
    'base/common/keyCodes.js': { KeyCode: { ArrowUp: 1, ArrowDown: 2 } },
    'nls.js': {
      localize: (key, template, args) => {
        let s = typeof template === 'string' ? template : template.message;
        const list = Array.isArray(args) ? args : (args === undefined ? [] : [args]);
        list.forEach((a, i) => { s = s.replaceAll('{' + i + '}', String(a)); });
        return s;
      },
    },
    'hoverTypes.js': {
      HoverAnchorType,
      HoverRangeAnchor: {},
      IEditorHoverParticipant: {},
      RenderedHoverParts: class {},
      IRenderedHoverPart: {},
    },
    'hoverActionIds.js': {
      DECREASE_HOVER_VERBOSITY_ACTION_ID: 'editor.hover.decreaseVerbosity',
      INCREASE_HOVER_VERBOSITY_ACTION_ID: 'editor.hover.increaseVerbosity',
      HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID: 'editor.action.hideLongLineWarningHover',
    },
    'common/languages.js': {
      HoverVerbosityAction,
    },
    'common/config/editorOptions.js': { EditorOption: { stopRenderingLineAfter: 'stopRenderingLineAfter', hover: 'hover' } },
    'common/core/position.js': { Position: FakePosition },
    'common/core/range.js': { Range: FakeRange },
    'common/model.js': {},
    'common/services/languageFeatures.js': {},
    'common/languageFeatureRegistry.js': { LanguageFeatureRegistry: class {} },
    'getHover.js': { getHoverProviderResultsAsAsyncIterable: async function* () {} },
    'hoverOperation.js': { HoverStartSource: {} },
    'base/browser/ui/hover/hoverWidget.js': {
      ClickAction: {}, HoverPosition: {}, KeyDownAction: {},
    },
    'base/common/scrollable.js': { ScrollEvent: class {} },
    'platform/markdown/browser/markdownRenderer.js': {},
    'platform/theme/common/iconRegistry.js': { registerIcon: (id) => ({ id }) },
    'platform/configuration/common/configuration.js': {},
    'platform/keybinding/common/keybinding.js': {},
    'platform/hover/browser/hover.js': {},
    'platform/commands/common/commands.js': {},
  };
}

function fakeElement() {
  return {
    classList: { add() {}, remove() {}, toggle() {} },
    style: { setProperty() {}, removeProperty() {} },
    appendChild(c) { return c; },
    addEventListener() {},
  };
}

function loadModule(env) {
  const deps = makeDeps(env);
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return new Proxy({}, { get: () => () => {} });
  };
  const document = { createElement: () => fakeElement() };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'document', transpile())(
    resolver, mod, mod.exports, document);
  return mod.exports;
}

function makeParticipant(env) {
  const mod = loadModule(env);
  const editor = {
    hasModel: () => env.hasModel,
    getModel: () => ({
      getLineMaxColumn: (line) => env.lineMaxColumn,
      getLineLength: (line) => env.lineLength,
      getLanguageIdAtPosition: () => 'plaintext',
    }),
    getOption: (opt) => {
      if (opt === 'stopRenderingLineAfter') return env.stopRenderingLineAfter;
      if (opt === 'hover') return { showLongLineWarning: env.showLongLineWarning };
      return {};
    },
  };
  const configService = { getValue: (key, opts) => key === 'editor.maxTokenizationLineLength' ? env.maxTokenizationLineLength : undefined };
  const participant = new mod.MarkdownHoverParticipant(
    editor, {}, configService, {}, {}, {}, {},
  );
  return { mod, participant };
}

function run(name, fn) {
  const env = {
    hasModel: true,
    lineMaxColumn: 100,
    lineLength: 50,
    stopRenderingLineAfter: -1,
    showLongLineWarning: true,
    maxTokenizationLineLength: 10000,
  };
  const { mod, participant } = makeParticipant(env);
  const value = fn(participant, mod, env);
  truth.cases.push([name, JSON.parse(JSON.stringify(norm(value)))]);
}

const anchor = (type, sl, sc, el, ec) => ({
  type,
  range: new FakeRange(sl, sc, el, ec),
});
const RANGE = 0;
const decoration = (sl, sc, el, ec, hoverMessage, before) => ({
  range: new FakeRange(sl, sc, el, ec),
  options: {
    hoverMessage,
    beforeContentClassName: before ? 'b' : undefined,
    hoverMessageCopyContent: before ? 'copy' : undefined,
  },
});

// 1. no model -> empty
run('no_model', (p) => {
  // Rebuild env-dependent editor is fixed at construction; use anchor type mismatch instead.
  return p.computeSync(anchor(1, 1, 1, 1, 5), []);
});

// 2. normal decorations
run('compute_sync_basic', (p) => {
  const result = p.computeSync(anchor(RANGE, 1, 3, 1, 5), [
    decoration(1, 1, 1, 2, { value: 'hover A' }, false),
    decoration(1, 2, 1, 3, { value: 'hover B' }, true),
    decoration(1, 5, 1, 6, { value: '' }, false), // empty -> filtered
  ]);
  return result.map((h) => ({
    range: [h.range.startLineNumber, h.range.startColumn, h.range.endLineNumber, h.range.endColumn],
    contents: h.contents.map((c) => c.value),
    isBeforeContent: h.isBeforeContent,
    ordinal: h.ordinal,
    copyContent: h.copyContent,
  }));
});

// 3. stop rendering warning
run('compute_sync_stop_rendering', (p, mod, env) => {
  env.stopRenderingLineAfter = 20;
  env.lineLength = 50;
  const result = p.computeSync(anchor(RANGE, 1, 25, 1, 30), []);
  return result.map((h) => ({ contents: h.contents.map((c) => c.value), ordinal: h.ordinal }));
});

// 4. max tokenization warning
run('compute_sync_max_tokenization', (p, mod, env) => {
  env.maxTokenizationLineLength = 40;
  env.lineLength = 50;
  const result = p.computeSync(anchor(RANGE, 1, 3, 1, 5), []);
  return result.map((h) => ({ contents: h.contents.map((c) => c.value), ordinal: h.ordinal }));
});

// 5. showLongLineWarning false -> no warnings
run('compute_sync_no_warning', (p, mod, env) => {
  env.showLongLineWarning = false;
  env.stopRenderingLineAfter = 20;
  env.lineLength = 50;
  const result = p.computeSync(anchor(RANGE, 1, 25, 1, 30), []);
  return result.map((h) => h.contents.map((c) => c.value));
});

// 6. isValidForHoverAnchor
run('is_valid_for_anchor', (p, mod) => {
  const h = new mod.MarkdownHover(p, new FakeRange(1, 2, 1, 8), [], false, 0);
  return {
    inside: h.isValidForHoverAnchor(anchor(RANGE, 1, 3, 1, 6)),
    outside: h.isValidForHoverAnchor(anchor(RANGE, 1, 1, 1, 10)),
    nonRange: h.isValidForHoverAnchor(anchor(1, 1, 3, 1, 6)),
  };
});

// 7. createLoadingMessage
run('create_loading_message', (p) => {
  const h = p.createLoadingMessage(anchor(RANGE, 1, 3, 1, 5));
  return { contents: h.contents.map((c) => c.value), ordinal: h.ordinal, isBeforeContent: h.isBeforeContent };
});

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
