// batch931 truth harness — find/findController.ts
// `getSelectionSearchString(editor, seed, nonEmpty)` executed verbatim against a
// fake editor, plus the `CommonFindController` toggle state transitions
// (toggleCaseSensitive / toggleWholeWords / toggleRegex / togglePreserveCase /
// setSearchString with the regex-escape branch), bound to a fake `this` over the
// real `FindReplaceState`.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';

function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}
const cache = new Map();
function load(rel) {
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
    fileName: rel,
  }).outputText;
  new Function('require', 'module', 'exports', code)(
    (id) => (id.startsWith('.') ? load(resolveRel(rel, id)) : require(id)),
    mod,
    mod.exports,
  );
  return mod.exports;
}

const { Range } = load('editor/common/core/range.ts');
const { Selection } = load('editor/common/core/selection.ts');
const { FindReplaceState } = load('editor/contrib/find/browser/findState.ts');
const strings = load('base/common/strings.ts');

const SRC = 'editor/contrib/find/browser/findController.ts';
const src = fs.readFileSync(ROOT + SRC, 'utf8');

// ---- getSelectionSearchString (module function, verbatim) ----
const fnSrc = src.slice(
  src.indexOf('export function getSelectionSearchString'),
  src.indexOf('\n}', src.indexOf('export function getSelectionSearchString')) + 2,
);
const fnJs = ts.transpileModule(
  `${fnSrc.replace(/^export /, '')}\nmodule.exports.__f = getSelectionSearchString;`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 }, fileName: 'x.ts' },
).outputText;
const fnMod = { exports: {} };
new Function('module', 'exports', 'SEARCH_STRING_MAX_LENGTH', fnJs)(
  fnMod,
  fnMod.exports,
  524288,
);
const getSelectionSearchString = fnMod.exports.__f;

function fakeEditor({
  hasModel = true,
  selection,
  wordAtPosition = null,
  valueInRange = '',
  valueLengthInRange = 0,
} = {}) {
  return {
    hasModel: () => hasModel,
    getSelection: () => selection,
    getConfiguredWordAtPosition: () => wordAtPosition,
    getModel: () => ({
      getValueLengthInRange: () => valueLengthInRange,
      getValueInRange: () => valueInRange,
    }),
  };
}

const sel = (sl, sc, el, ec) => new Selection(sl, sc, el, ec);

const selectionCases = [
  {
    name: 'no-model',
    editor: fakeEditor({ hasModel: false, selection: sel(1, 1, 1, 5) }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'single-line-selection',
    editor: fakeEditor({
      selection: sel(1, 1, 1, 5),
      valueInRange: 'abcd',
      valueLengthInRange: 4,
    }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'multi-line-selection-single-seed',
    editor: fakeEditor({
      selection: sel(1, 1, 2, 3),
      valueInRange: 'x',
      valueLengthInRange: 1,
    }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'multi-line-selection-multiple-seed',
    editor: fakeEditor({
      selection: sel(1, 1, 2, 3),
      valueInRange: 'xy',
      valueLengthInRange: 2,
    }),
    seed: 'multiple',
    nonEmpty: false,
  },
  {
    name: 'empty-selection-word',
    editor: fakeEditor({
      selection: sel(3, 4, 3, 4),
      wordAtPosition: { word: 'hello' },
    }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'empty-selection-word-disallowed',
    editor: fakeEditor({
      selection: sel(3, 4, 3, 4),
      wordAtPosition: { word: 'hello' },
    }),
    seed: 'single',
    nonEmpty: true,
  },
  {
    name: 'at-limit-selection',
    editor: fakeEditor({
      selection: sel(1, 1, 1, 5),
      valueInRange: 'long',
      valueLengthInRange: 524287,
    }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'too-long-selection',
    editor: fakeEditor({
      selection: sel(1, 1, 1, 5),
      valueInRange: 'long',
      valueLengthInRange: 524288,
    }),
    seed: 'single',
    nonEmpty: false,
  },
  {
    name: 'seed-none',
    editor: fakeEditor({
      selection: sel(1, 1, 1, 5),
      valueInRange: 'abcd',
      valueLengthInRange: 4,
    }),
    seed: 'none',
    nonEmpty: false,
  },
];

const selectionOut = selectionCases.map((c) => ({
  name: c.name,
  value: getSelectionSearchString(c.editor, c.seed, c.nonEmpty),
}));

// ---- toggle transitions over the real FindReplaceState ----
function extractBody(marker) {
  const start = src.indexOf(marker);
  if (start < 0) throw new Error('marker not found: ' + marker);
  let bodyStart = -1;
  for (let i = src.indexOf('{', start + marker.length - 1); i < src.length; i++) {
    if (src[i] === '{') {
      const close = src.indexOf('}', i);
      if (src.slice(close + 1).trimStart().startsWith('{')) {
        i = close;
        continue;
      }
      bodyStart = i;
      break;
    }
  }
  if (bodyStart < 0) throw new Error('body not found: ' + marker);
  let depth = 0;
  for (let i = bodyStart; i < src.length; i++) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}') {
      depth--;
      if (depth === 0) return src.slice(bodyStart, i + 1);
    }
  }
  throw new Error('unbalanced: ' + marker);
}

function compileMethod(marker, params, extra = {}) {
  const body = extractBody(marker);
  const js = ts.transpileModule(`const __f = function (${params.join(', ')}) ${body};`, {
    compilerOptions: { target: ts.ScriptTarget.ES2020 },
    fileName: 'x.ts',
  }).outputText;
  const mod = { exports: {} };
  const scope = { strings, ...extra };
  new Function('module', 'exports', ...Object.keys(scope), `${js}\nmodule.exports.__f = __f;`)(
    mod,
    mod.exports,
    ...Object.values(scope),
  );
  return mod.exports.__f;
}

const toggleCaseSensitive = compileMethod(
  'public toggleCaseSensitive(): void',
  [],
);
const toggleWholeWords = compileMethod('public toggleWholeWords(): void', []);
const toggleRegex = compileMethod('public toggleRegex(): void', []);
const togglePreserveCase = compileMethod(
  'public togglePreserveCase(): void',
  [],
);
const setSearchString = compileMethod(
  'public setSearchString(searchString: string): void',
  ['searchString'],
);

const state = new FindReplaceState();
const self = {
  _state: state,
  highlightFindOptions() {
    this._highlighted = (this._highlighted ?? 0) + 1;
  },
};

const toggleOut = [];
toggleOut.push({
  step: 'initial',
  matchCase: state.matchCase,
  wholeWord: state.wholeWord,
  isRegex: state.isRegex,
  preserveCase: state.preserveCase,
});
toggleCaseSensitive.call(self);
toggleWholeWords.call(self);
toggleRegex.call(self);
togglePreserveCase.call(self);
toggleOut.push({
  step: 'all-toggled',
  matchCase: state.matchCase,
  wholeWord: state.wholeWord,
  isRegex: state.isRegex,
  preserveCase: state.preserveCase,
  highlighted: self._highlighted,
});
toggleCaseSensitive.call(self);
toggleOut.push({
  step: 'case-back',
  matchCase: state.matchCase,
  highlighted: self._highlighted,
});

// setSearchString: regex on ⇒ escapeRegExpCharacters
const escapeOut = [];
const state2 = new FindReplaceState();
const self2 = { _state: state2 };
setSearchString.call(self2, 'a.b*c');
escapeOut.push({ isRegex: state2.isRegex, searchString: state2.searchString });
state2.change({ isRegex: true }, false);
setSearchString.call(self2, 'a.b*c');
escapeOut.push({ isRegex: state2.isRegex, searchString: state2.searchString });

const out = {
  selection: selectionOut,
  toggles: toggleOut,
  escapeRegExp: escapeOut,
};
fs.writeFileSync(path.join(__dirname, '_batch931_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
