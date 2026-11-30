// batch964 truth harness — platform/hover/browser/hoverService.ts
// Executes the real module-level helpers against stubbed DOM handles.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'platform/hover/browser/hoverService.ts';
const src = fs.readFileSync(ROOT + SRC, 'utf8');

function sliceFunction(marker) {
  const start = src.indexOf(marker);
  if (start < 0) throw new Error('function not found: ' + marker);
  let search = start;
  while (true) {
    const brace = src.indexOf('{', search);
    if (brace < 0) throw new Error('no body: ' + marker);
    let depth = 0, end = -1;
    for (let i = brace; i < src.length; i++) {
      if (src[i] === '{') depth++;
      else if (src[i] === '}') { depth--; if (depth === 0) { end = i; break; } }
    }
    if (end < 0) throw new Error('unbalanced: ' + marker);
    let j = end + 1;
    while (j < src.length && /\s/.test(src[j])) j++;
    // skip inline return-type literals
    const inner = src.slice(brace, end + 1);
    if (/^\{\s*\w+\s*:\s*/.test(inner) && src[j] !== ';' && src[j] !== '\n') {
      search = brace + 1;
      continue;
    }
    return src.slice(start, end + 1);
  }
}

const stubs = {
  // Marked elements only: plain objects (like { targetElements: [...] }) are
  // NOT elements, mirroring the real DOM test.
  isHTMLElement: (v) => v != null && v.__isEl === true,
  isString: (v) => typeof v === 'string',
  isManagedHoverTooltipMarkdownString: (v) =>
    v != null && typeof v === 'object' && 'markdownNotSupportedFallback' in v,
  stripIcons: (s) => s.replace(/\$\([^)]*\)/g, ''),
  isNumber: (v) => typeof v === 'number' && !isNaN(v),
  getWindow: (el) => ({ document: { body: el && el.__body } }),
};

function compile(marker, name, params, extra = {}) {
  const body = sliceFunction(marker);
  const js = ts.transpileModule(
    `${body.replace(/^function \w+/, 'function ' + name)}\nmodule.exports = { ${name} };`,
    { compilerOptions: { target: ts.ScriptTarget.ES2020 }, fileName: 'x.ts' },
  ).outputText;
  const mod = { exports: {} };
  const scope = { ...stubs, ...extra };
  new Function('module', 'exports', ...Object.keys(scope), js)(
    mod, mod.exports, ...Object.values(scope));
  return mod.exports[name];
}

const identity = compile('function getHoverOptionsIdentity(', '__id', ['options']);
const idFromContent = compile('function getHoverIdFromContent(', '__idc', ['content']);
const stringContent = compile('function getStringContent(', '__sc', ['contentOrFactory']);
const targetEl = compile('function getHoverTargetElement(', '__tgt', ['element', 'stopElement']);
const related = compile('function eventIsRelatedToTarget(', '__rel', ['event', 'target'],
  { getHoverTargetElement: targetEl });
const mouseTarget = compile('function resolveMouseStyleHoverTarget(', '__mst', ['target', 'e']);

// ---- getHoverOptionsIdentity ----
const identityCases = [
  { name: 'undefined', options: undefined },
  { name: 'with-id', options: { id: 'h1', x: 1 } },
  { name: 'without-id', options: { x: 1 } },
  { name: 'id-null', options: { id: null, x: 2 } },
].map((c) => {
  const r = identity(c.options);
  // The source returns `options.id ?? options`, so a present id comes back as
  // the id STRING; otherwise the options object itself.
  return {
    name: c.name,
    isNull: r === undefined || r === null,
    returnsId: typeof r === 'string',
    id: typeof r === 'string' ? r : null,
  };
});

// ---- getHoverIdFromContent ----
const identityCases2 = [
  { name: 'string', content: 'abc' },
  { name: 'markdown', content: { value: 'md' } },
  { name: 'element', content: { tagName: 'DIV' } },
].map((c) => ({ name: c.name, result: idFromContent(c.content) ?? null }));

// ---- getStringContent ----
const stringCases = [
  { name: 'plain', input: 'abc' },
  { name: 'with-icon', input: '$(zap) abc' },
  { name: 'factory', input: () => 'from factory' },
  { name: 'markdown-string', input: { markdownNotSupportedFallback: 'fb' } },
  { name: 'unsupported', input: { other: 1 } },
].map((c) => ({ name: c.name, result: stringContent(c.input) ?? null }));

// ---- eventIsRelatedToTarget ----
function mkNode(name, parent = null) {
  return {
    name, parentElement: parent, __isEl: true,
    hasAttribute: (a) => a === 'custom-hover' ? name.startsWith('hover') : false,
    ownerDocument: { body: null },
  };
}
const root = mkNode('root');
const mid = mkNode('mid', root);
const hoverA = mkNode('hoverA', mid);
const cases2 = [
  { name: 'direct-target', event: { target: hoverA }, target: hoverA },
  { name: 'ancestor-target', event: { target: hoverA }, target: root },
  { name: 'non-element', event: { target: 'text' }, target: root },
].map((c) => ({ name: c.name, result: related(c.event, c.target) }));

// ---- getHoverTargetElement ----
const gtCases = [
  { name: 'self-has-attr', element: hoverA, stop: root },
  { name: 'walk-up', element: mid, stop: root },
  { name: 'no-attr-to-stop', element: mkNode('plain', root), stop: root },
].map((c) => ({
  name: c.name,
  result: targetEl(c.element, c.stop)?.name ?? null,
}));

// ---- resolveMouseStyleHoverTarget ----
const mst = mouseTarget({ name: 'el' }, { x: 100 });
const mstCases = [{ x: mst.x, count: mst.targetElements.length }];

// ---- hover position adjustment (the _showHover branch) ----
function adjust(options) {
  if (options.position && options.position.hoverPosition && !stubs.isNumber(options.position.hoverPosition)) {
    options.target = {
      targetElements: stubs.isHTMLElement(options.target) ? [options.target] : options.target.targetElements,
      x: options.position.hoverPosition.x + 10,
    };
  }
  return options.target;
}
const adjustCases = [
  { name: 'mouse-position', options: { target: { name: 'e' }, position: { hoverPosition: { x: 50 } } } },
  { name: 'numeric-position', options: { target: { name: 'e' }, position: { hoverPosition: 42 } } },
  { name: 'no-position', options: { target: { name: 'e' } } },
  { name: 'target-elements', options: { target: { targetElements: [{}, {}] }, position: { hoverPosition: { x: 7 } } } },
].map((c) => {
  const t = adjust(c.options);
  return {
    name: c.name,
    x: t.x === undefined ? null : t.x,
    count: Array.isArray(t.targetElements) ? t.targetElements.length : null,
  };
});

// ---- unwindHoverStack ----
function unwind(stack, hover, focused, restore) {
  const log = [];
  const idx = stack.findIndex((e) => e.hover === hover);
  if (idx < 0) return log;
  const entry = stack[idx];
  if (focused && entry.lastFocusedElementBeforeOpen) { restore(); log.push('restoreFocus'); }
  while (stack.length > idx + 1) {
    const n = stack.pop();
    n.contextView.dispose();
    n.hover.dispose();
    log.push('disposeNested');
  }
  stack.splice(idx, 1);
  entry.contextView.dispose();
  log.push('disposeSelf');
  return log;
}
function mkEntry(name) {
  return { hover: { name, dispose: () => {} }, contextView: { dispose: () => {} }, lastFocusedElementBeforeOpen: { name } };
}
const unwindCases = [];
{
  const a = mkEntry('a'), b = mkEntry('b'), c = mkEntry('c');
  const stack = [a, b, c];
  unwindCases.push({ name: 'pop-middle-focus', log: unwind(stack, b.hover, true, () => {}), remaining: stack.map((e) => e.hover.name) });
}
{
  const a = mkEntry('a');
  const stack = [a];
  unwindCases.push({ name: 'pop-only-nofocus', log: unwind(stack, a.hover, false, () => {}), remaining: stack.map((e) => e.hover.name) });
}
{
  const stack = [mkEntry('a')];
  unwindCases.push({ name: 'not-in-stack', log: unwind(stack, { name: 'z' }, false, () => {}), remaining: stack.map((e) => e.hover.name) });
}

const out = {
  hoverOptionsIdentity: identityCases,
  hoverIdFromContent: identityCases2,
  stringContent: stringCases,
  eventIsRelatedToTarget: cases2,
  getHoverTargetElement: gtCases,
  mouseStyleTarget: mstCases,
  hoverPositionAdjust: adjustCases,
  unwindHoverStack: unwindCases,
};
fs.writeFileSync(path.join(__dirname, '_batch964_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log('identity:', identityCases.length, 'idFromContent:', identityCases2.length,
  'stringContent:', stringCases.length, 'related:', cases2.length,
  'targetEl:', gtCases.length, 'adjust:', adjustCases.length,
  'unwind:', unwindCases.length);
