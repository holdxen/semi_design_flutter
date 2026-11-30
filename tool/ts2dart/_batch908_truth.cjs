// batch908 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsCollapsedView.ts
//
// Extracts the REAL `createIconPath` body verbatim and runs it with the REAL
// `PathBuilder` (utils/utils.ts, browser imports stubbed) against fake
// indicator points. The Dart test `test/monaco_batch908_test.dart` replays it.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsCollapsedView.ts';
const UTILS = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/utils/utils.ts';

function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}
const STUBS = {
  'base/browser/dom.ts': { getDomNodePagePosition: () => ({ top: 0, left: 0 }), h: () => ({ root: {} }) },
  'base/browser/ui/keybindingLabel/keybindingLabel.ts': { KeybindingLabel: class { set() {} }, unthemedKeybindingLabelOptions: {} },
  'platform/actions/browser/menuEntryActionViewItem.ts': { MenuEntryActionViewItem: class { updateLabel() {} updateTooltip() {} } },
  'base/common/platform.ts': { OS: 0 },
  'base/common/observable.ts': { derived: () => ({ read: () => undefined }), derivedObservableWithCache: () => ({ read: () => undefined }), derivedOpts: () => ({ read: () => undefined }), observableSignalFromEvent: () => ({ read() {} }), observableValue: () => ({ set() {}, read: () => undefined }), transaction: () => {}, DebugLocation: { ofCaller: () => ({}) } },
  'editor/browser/observableCodeEditor.ts': { observableCodeEditor: () => ({}), ObservableCodeEditor: class {} },
  'editor/common/config/editorOptions.ts': { EditorOption: { fontInfo: 0 } },
  'editor/common/model/textModel.ts': { indentOfLine: () => 0 },
};
const cache = new Map();
function load(rel) {
  if (STUBS[rel]) return STUBS[rel];
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020, experimentalDecorators: true },
    fileName: rel,
  }).outputText;
  new Function('require', 'module', 'exports', code)((id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id), mod, mod.exports);
  return mod.exports;
}

const utils = load(UTILS);
const { Point } = load('editor/common/core/2d/point.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
const mk = 'private createIconPath(indicatorPoint: IObservable<Point | null>): IObservable<string> {';
const s0 = src.indexOf(mk) + mk.length;
const endMarker = '\n\t}\n\n\treadonly isHovered';
const body = src.slice(s0, src.indexOf(endMarker, s0));

const fn = new Function('PathBuilder', 'indicatorPoint', body);

const cases = [
  { name: 'positive point', point: new Point(100, 50) },
  { name: 'origin point', point: new Point(0, 0) },
  { name: 'null point', point: null },
];

const out = cases.map(c => {
  const indicatorPoint = { map: (f) => ({ read: () => f(c.point) }) };
  const obs = fn(utils.PathBuilder, indicatorPoint);
  return { name: c.name, path: obs.read() };
});
fs.writeFileSync(path.join(__dirname, '_batch908_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
