// batch905 truth harness — editor/contrib/inlineCompletions/browser/model/
// inlineCompletionsModel.ts
//
// Executes the REAL TypeScript sources for:
//   * `getSecondaryEdits(textModel, positions, primaryTextRepl)` — extracted
//     verbatim from the real inlineCompletionsModel.ts (function slice),
//     driving the REAL TextModelText / TextEdit / StringReplacement /
//     OffsetRange / Range modules.
//   * `VersionIdChangeReason` enum values (read from the real module slice).
//
// The Dart test `test/monaco_batch905_test.dart` replays the same cases against
// the port and compares the normalized results embedded below.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const MODEL = 'editor/contrib/inlineCompletions/browser/model/inlineCompletionsModel.ts';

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
  const req = (id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id);
  new Function('require', 'module', 'exports', code)(req, mod, mod.exports);
  return mod.exports;
}

const full = fs.readFileSync(ROOT + MODEL, 'utf8');
const enumStart = full.indexOf('export enum VersionIdChangeReason');
const enumEnd = full.indexOf('export function getSecondaryEdits');
const fnStart = enumEnd;
const fnEnd = full.indexOf('class FadeoutDecoration');

const snippet = `
require('../../../../common/core/text/positionToOffset.js');
const { TextModelText } = require('../../../../common/model/textModelText.js');
const { TextEdit, TextReplacement } = require('../../../../common/core/edits/textEdit.js');
const { StringReplacement } = require('../../../../common/core/edits/stringEdit.js');
const { OffsetRange } = require('../../../../common/core/ranges/offsetRange.js');
const { Range } = require('../../../../common/core/range.js');
const { Position } = require('../../../../common/core/position.js');
const { isDefined } = require('../../../../../base/common/types.js');

${full.slice(enumStart, enumEnd)}
${full.slice(fnStart, fnEnd)}
module.exports = { VersionIdChangeReason, getSecondaryEdits };
`;

const mod = { exports: {} };
const code = ts.transpileModule(snippet, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  fileName: MODEL,
}).outputText;
new Function('require', 'module', 'exports', code)((id) => id.startsWith('.') ? load(resolveRel(MODEL, id)) : require(id), mod, mod.exports);

const { VersionIdChangeReason, getSecondaryEdits } = mod.exports;
const { Position } = load('editor/common/core/position.ts');
const { Range } = load('editor/common/core/range.ts');
const { TextReplacement } = load('editor/common/core/edits/textEdit.ts');

class FakeModel {
  constructor(text) { this.text = text; this.lines = text.split('\n'); }
  getValueInRange(range) {
    if (range.startLineNumber === range.endLineNumber) {
      return this.lines[range.startLineNumber - 1].slice(range.startColumn - 1, range.endColumn - 1);
    }
    const out = [this.lines[range.startLineNumber - 1].slice(range.startColumn - 1)];
    for (let l = range.startLineNumber + 1; l < range.endLineNumber; l++) out.push(this.lines[l - 1]);
    out.push(this.lines[range.endLineNumber - 1].slice(0, range.endColumn - 1));
    return out.join('\n');
  }
  getLineLength(n) { return (this.lines[n - 1] ?? '').length; }
  getLineCount() { return this.lines.length; }
}

function pos(l, c) { return new Position(l, c); }
function normalize(list) {
  return list.map(r => r == null ? null : {
    startLineNumber: r.range.startLineNumber,
    startColumn: r.range.startColumn,
    endLineNumber: r.range.endLineNumber,
    endColumn: r.range.endColumn,
    text: r.text,
  });
}

const cases = [
  {
    name: 'single cursor returns no secondary edits',
    text: 'foo foo\nfoo foo\nzzz',
    positions: [pos(1, 1)],
    primary: new TextReplacement(new Range(1, 1, 1, 4), 'BAR'),
  },
  {
    name: 'identical context at second cursor yields replacement',
    text: 'foo foo\nfoo foo\nzzz',
    positions: [pos(1, 1), pos(2, 1)],
    primary: new TextReplacement(new Range(1, 1, 1, 4), 'BAR'),
  },
  {
    name: 'differing context filters the secondary edit',
    text: 'foo foo\nqux foo',
    positions: [pos(1, 1), pos(2, 1)],
    primary: new TextReplacement(new Range(1, 1, 1, 4), 'BAR'),
  },
  {
    name: 'three cursors: two matching one differing',
    text: 'ab ab\nab ab\nxx ab',
    positions: [pos(1, 1), pos(2, 1), pos(3, 4)],
    primary: new TextReplacement(new Range(1, 1, 1, 3), 'ZZ'),
  },
  {
    name: 'common prefix is stripped before matching',
    text: 'preX post\npreX post',
    positions: [pos(1, 1), pos(2, 1)],
    primary: new TextReplacement(new Range(1, 1, 1, 5), 'preY'),
  },
];

const modelCache = new Map();
function modelFor(text) {
  if (!modelCache.has(text)) modelCache.set(text, new FakeModel(text));
  return modelCache.get(text);
}

const out = {
  enum: {
    Undo: VersionIdChangeReason.Undo,
    Redo: VersionIdChangeReason.Redo,
    AcceptWord: VersionIdChangeReason.AcceptWord,
    Other: VersionIdChangeReason.Other,
  },
  cases: cases.map(c => ({
    name: c.name,
    text: c.text,
    positions: c.positions.map(p => [p.lineNumber, p.column]),
    primary: {
      startLineNumber: c.primary.range.startLineNumber,
      startColumn: c.primary.range.startColumn,
      endLineNumber: c.primary.range.endLineNumber,
      endColumn: c.primary.range.endColumn,
      text: c.primary.text,
    },
    result: normalize(getSecondaryEdits(modelFor(c.text), c.positions, c.primary)),
  })),
};

fs.writeFileSync(path.join(__dirname, '_batch905_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
