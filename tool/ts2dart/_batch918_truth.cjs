// batch918 truth harness — inlineEditsLongDistanceHint.ts pure helpers
const fs=require('fs'),path=require('path');
const ts=require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT='/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC='editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/longDistanceHint/inlineEditsLongDistanceHint.ts';
function resolveRel(from,spec){if(!spec.startsWith('.'))return spec;let rel=path.posix.normalize(path.posix.join(path.posix.dirname(from),spec));if(rel.endsWith('.js'))rel=rel.slice(0,-3)+'.ts';return rel;}
const cache=new Map();
function load(rel){if(cache.has(rel))return cache.get(rel).exports;const mod={exports:{}};cache.set(rel,mod);const code=ts.transpileModule(fs.readFileSync(ROOT+rel,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020},fileName:rel}).outputText;new Function('require','module','exports',code)((id)=>id.startsWith('.')?load(resolveRel(rel,id)):require(id),mod,mod.exports);return mod.exports;}
const {OffsetRange}=load('editor/common/core/ranges/offsetRange.ts');
const {Point}=load('editor/common/core/2d/point.ts');
const {Rect}=load('editor/common/core/2d/rect.ts');
const {Size2D}=load('editor/common/core/2d/size.ts');
const src=fs.readFileSync(ROOT+SRC,'utf8');
function slice(marker,ends){const s0=src.indexOf(marker)+marker.length;return src.slice(s0,src.indexOf(ends,s0));}
const lenBody=slice('function lengthsToOffsetRanges(lengths: number[], initialOffset = 0): OffsetRange[] {','\n}').replace(/: OffsetRange\[\]/g,'');
const lenFn=new Function('lengths','initialOffset','OffsetRange',lenBody);
const stackBody=slice("function stackSizesDown(at: Point, sizes: Size2D[], alignment: 'left' | 'right' = 'left'): Rect[] {",'\n}').replace(/\n\t/g,'\n').replace(/: Rect\[\]/g,'');
const stackFn=new Function('at','sizes','alignment','Rect',stackBody);
const revBody=slice('export function scrollToReveal(currentScrollPosition: number, windowWidth: number, contentRangeToReveal: OffsetRange): { newScrollPosition: number } {','\n}');
const revFn=new Function('currentScrollPosition','windowWidth','contentRangeToReveal','OffsetRange',revBody);

const ranges=(list)=>list.map(r=>({start:r.start,endExclusive:r.endExclusive}));
const lenOut=[
  {lengths:[10,20,5],offset:0},
  {lengths:[1,1],offset:100},
].map(c=>({...c,result:ranges(lenFn(c.lengths,c.offset,OffsetRange))}));
const rects=(list)=>list.map(r=>({left:r.left,top:r.top,width:r.width,height:r.height}));
const stackOut=[
  {name:'left',align:'left'},
  {name:'right',align:'right'},
].map(c=>({name:c.name,result:rects(stackFn(new Point(10,20),[new Size2D(5,10),new Size2D(8,20)],c.align,Rect))}));
const revOut=[
  {name:'visible contains',cur:0,win:100,range:[20,50]},
  {name:'wider than window',cur:0,win:100,range:[10,200]},
  {name:'beyond right',cur:0,win:100,range:[80,150]},
  {name:'before left',cur:50,win:100,range:[20,40]},
].map(c=>({name:c.name,result:revFn(c.cur,c.win,new OffsetRange(c.range[0],c.range[1]),OffsetRange).newScrollPosition}));
const out={lengths:lenOut,stack:stackOut,scrollToReveal:revOut};
fs.writeFileSync(path.join(__dirname,'_batch918_truth.json'),JSON.stringify(out,null,2)+'\n');
console.log(JSON.stringify(out,null,2));
