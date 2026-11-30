// batch914 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsSideBySideView.ts
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsSideBySideView.ts';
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
  new Function('require', 'module', 'exports', code)((id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id), mod, mod.exports);
  return mod.exports;
}
const { Rect } = load('editor/common/core/2d/rect.ts');
const { LineRange } = load('editor/common/core/ranges/lineRange.ts');
const src = fs.readFileSync(ROOT + SRC, 'utf8');

// fitsInsideViewport
const fk = 'static fitsInsideViewport(editor: ICodeEditor, textModel: ITextModel, edit: InlineEditWithChanges, reader: IReader): boolean {';
const fs0 = src.indexOf(fk) + fk.length;
const fitsBody = src.slice(fs0, src.indexOf('\n\t}', fs0));
const fitsFn = new Function('editor', 'textModel', 'edit', 'reader', 'observableCodeEditor', 'maxContentWidthInRange', 'getContentRenderWidth', 'ORIGINAL_END_PADDING', 'MODIFIED_END_PADDING', 'BORDER_WIDTH', fitsBody);

function fakeEditor(editorWidth, vbar) {
  return {
    getLayoutInfo: () => ({ verticalScrollbarWidth: vbar }),
    getLayoutInfo_: null,
  };
}
function obsCodeEditor(editorWidth, contentLeft) {
  return { layoutInfoWidth: { read: () => editorWidth }, layoutInfoContentLeft: { read: () => contentLeft }, layoutInfoMinimap: { read: () => ({ minimapLeft: 0, minimapWidth: 0 }) } };
}
function fitsCase(c) {
  const edit = { displayRange: new LineRange(1, 3), lineEdit: { newLines: c.newLines } };
  return fitsFn(fakeEditor(c.editorWidth, c.vbar), {}, edit, {}, () => obsCodeEditor(c.editorWidth, c.contentLeft), () => c.maxOriginal, (line) => line.length * 8, 20, 14, 1);
}
const fitsOut = [
  { name: 'fits', editorWidth: 1000, contentLeft: 100, vbar: 10, maxOriginal: 100, newLines: ['ab', 'cde'] },
  { name: 'does not fit', editorWidth: 200, contentLeft: 100, vbar: 10, maxOriginal: 100, newLines: ['ab', 'cde'] },
].map(c => ({ name: c.name, fits: fitsCase(c) }));

// _previewEditorLayoutInfo
const lk = 'this._previewEditorLayoutInfo = derived(this, (reader) => {';
const ls0 = src.indexOf(lk) + lk.length;
const lEnd = src.indexOf('\n\t\t});', ls0);
let body = src.slice(ls0, lEnd)
  .replace(/this\._editorMaxContentWidthInRange/g, 'editorMaxContentWidthInRangeObs')
  .replace(/this\._editorObs/g, 'editorObs')
  .replace(/this\._previewEditorWidth/g, 'previewContentWidthObs')
  .replace(/this\._previewEditorObs/g, 'previewEditorObs')
  .replace(/this\._editor/g, 'editor')
  .replace(/this\._edit/g, 'editObs')
  .replace(/this\._cursorPosIfTouchesEdit/g, 'cursorPosIfTouchesEditObs')
  .replace(/this\._originalVerticalStartPosition/g, 'originalVerticalStartObs')
  .replace(/this\._originalVerticalEndPosition/g, 'originalVerticalEndObs')
  .replace(/this\._uiState/g, 'uiStateObs')
  .replace(/editorDomContentRect/g, 'editorDomContentRectObs')
  .replace(/getWindow\(/g, 'getWindowStub(')
  .replace(/getOffsetForPos\(/g, 'getOffsetForPosFn(')
  .replace(/\)!/g, ')');
const layoutFn = new Function('reader', 'editorObs', 'editor', 'previewContentWidthObs', 'editorMaxContentWidthInRangeObs', 'cursorPosIfTouchesEditObs', 'originalVerticalStartObs', 'originalVerticalEndObs', 'previewEditorObs', 'editObs', 'uiStateObs', 'editorDomContentRectObs', 'getWindowStub', 'getOffsetForPosFn', 'Rect', 'ORIGINAL_END_PADDING', 'MODIFIED_END_PADDING', 'HORIZONTAL_PADDING', 'VERTICAL_PADDING', 'BORDER_WIDTH', body);

function rect(r) { return { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height }; }
function layoutCase(c) {
  const editor = { getContainerDomNode: () => null, getTopForLineNumber: (l) => c.topFor[l] ?? 0, getBottomForLineNumber: (l) => c.bottomFor[l] ?? 0 };
  const editorObs = { scrollLeft: { read: () => c.scrollLeft }, layoutInfo: { read: () => c.layoutInfo }, scrollTop: { read: () => 0 } };
  const r = layoutFn({}, editorObs, editor,
    { read: () => c.previewContentWidth }, { read: () => c.editorMaxContentWidth }, { read: () => null },
    { read: () => c.vStart }, { read: () => c.vEnd }, { observeLineHeightsForLineRange: () => ({ read: () => c.heights }) },
    { read: () => ({ originalLineRange: new LineRange(1, 2), modifiedLineRange: new LineRange(1, 2), lineEdit: {} }) },
    { read: () => ({ newTextLineCount: 1, editorType: 'textEditor' }) },
    { read: () => ({ left: 0, right: 1000 }) },
    () => ({ innerWidth: c.innerWidth }), () => 0,
    Rect, 20, 12, 0, 0, 1);
  return {
    name: c.name,
    codeRect: rect(r.codeRect), editRect: rect(r.editRect),
    isInsertion: r.isInsertion, maxContentWidth: r.maxContentWidth,
    shouldShowShadow: r.shouldShowShadow, desiredPreviewEditorScrollLeft: r.desiredPreviewEditorScrollLeft,
    previewEditorWidth: r.previewEditorWidth, codeScrollLeft: r.codeScrollLeft, contentLeft: r.contentLeft,
  };
}
const layoutOut = [{
  name: 'basic', scrollLeft: 0, previewContentWidth: 120, editorMaxContentWidth: 300, vStart: 20, vEnd: 50,
  heights: [18], topFor: {}, bottomFor: {}, innerWidth: 1200,
  layoutInfo: { contentWidth: 800, verticalScrollbarWidth: 10, contentLeft: 100, width: 1000, height: 600 },
}].map(layoutCase);

const out = { fits: fitsOut, layout: layoutOut };
fs.writeFileSync(path.join(__dirname, '_batch914_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
