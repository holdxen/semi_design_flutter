// batch917 truth harness — inlineSuggestionsView.ts: countPrefixRepeats + getGhostTextTopOffset
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineSuggestionsView.ts';
const src = fs.readFileSync(ROOT + SRC, 'utf8');
function slice(marker){const s0=src.indexOf(marker)+marker.length;return src.slice(s0,src.indexOf('\n}',s0));}
const countFn = new Function('str','prefix', slice('function countPrefixRepeats(str: string, prefix: string): number {'));
let gtBody = slice('function getGhostTextTopOffset(inlineCompletion: InlineCompletionItem, editor: ICodeEditor): number {').replace(/!\)/g,')').replace(/\n\t/g,'\n');
const gtFn = new Function('inlineCompletion','editor','countPrefixRepeats', gtBody);

const countOut = [
  { str: '\n\n\nx', prefix: '\n' },
  { str: 'abc', prefix: '' },
  { str: 'xyz', prefix: 'a' },
  { str: 'aaa', prefix: 'a' },
].map(c => ({ ...c, result: countFn(c.str, c.prefix) }));

function fake(repl, lineHeight) {
  const editor = { getModel: () => ({ getEOL: () => '\n' }), getLineHeightForPosition: () => lineHeight };
  const inlineCompletion = { getSingleTextEdit: () => repl };
  return gtFn(inlineCompletion, editor, countFn);
}
const gtOut = [
  { name: 'leading EOLs, empty range', repl: { text: '\n\nfoo', range: { isEmpty: () => true, getStartPosition: () => ({}) } }, lineHeight: 18 },
  { name: 'no leading EOL', repl: { text: 'foo', range: { isEmpty: () => true, getStartPosition: () => ({}) } }, lineHeight: 18 },
  { name: 'non-empty range', repl: { text: '\nfoo', range: { isEmpty: () => false, getStartPosition: () => ({}) } }, lineHeight: 20 },
].map(c => ({ name: c.name, result: fake(c.repl, c.lineHeight) }));

const out = { count: countOut, ghostTopOffset: gtOut };
fs.writeFileSync(path.join(__dirname,'_batch917_truth.json'), JSON.stringify(out,null,2)+'\n');
console.log(JSON.stringify(out,null,2));
