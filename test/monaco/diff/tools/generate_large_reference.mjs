// 用 Upstream（VS Code HEAD）真实 diff 实现生成大文档参照输出。
//
// 前置：先按 `test/monaco/diff/reference/large-myers/README.md` 用 esbuild 打包
// 上游 `src/vs/editor/common/diff/linesDiffComputers.ts`，并通过环境变量传入：
//
//   UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
//     node test/monaco/diff/tools/generate_large_reference.mjs
//
// 输出：test/monaco/diff/reference/large-myers/advanced.expected.diff.json
import { readFileSync, writeFileSync } from 'node:fs';

const bundlePath = process.env.UPSTREAM_DIFF_BUNDLE;
if (!bundlePath) {
  console.error('UPSTREAM_DIFF_BUNDLE is required (see README.md)');
  process.exit(1);
}
const { linesDiffComputers } = await import(bundlePath);

const dir = new URL('../reference/large-myers/', import.meta.url);
const norm = (s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
const c1 = norm(readFileSync(new URL('1.txt', dir), 'utf8'));
const c2 = norm(readFileSync(new URL('2.txt', dir), 'utf8'));
const lines1 = c1.split(/\n/);
const lines2 = c2.split(/\n/);

function formatRange(range, lines) {
  const toLastChar = range.endColumn === lines[range.endLineNumber - 1].length + 1;
  return '[' + range.startLineNumber + ',' + range.startColumn + ' -> ' +
    range.endLineNumber + ',' + range.endColumn + (toLastChar ? ' EOL' : '') + ']';
}

function getDiffs(changes, first, second) {
  return changes.map((c) => ({
    originalRange: c.original.toString(),
    modifiedRange: c.modified.toString(),
    innerChanges: c.innerChanges?.map((ic) => ({
      originalRange: formatRange(ic.originalRange, first),
      modifiedRange: formatRange(ic.modifiedRange, second),
    })) || null,
  }));
}

const algorithm = linesDiffComputers.getDefault();
const options = { ignoreTrimWhitespace: false, maxComputationTimeMs: 0, computeMoves: true };

function serialize(diff) {
  return {
    diffs: getDiffs(diff.changes, lines1, lines2),
    moves: diff.moves.map((v) => ({
      originalRange: v.lineRangeMapping.original.toString(),
      modifiedRange: v.lineRangeMapping.modified.toString(),
      changes: getDiffs(v.changes, lines1, lines2),
    })),
  };
}

const t0 = Date.now();
const diff = algorithm.computeDiff(lines1, lines2, options);
const elapsedMs = Date.now() - t0;
const output = serialize(diff);

// 与 fixtures 测试同样使用 `Number.MAX_SAFE_INTEGER` 的“不超时”路径结果应一致。
const maxSafe = algorithm.computeDiff(lines1, lines2, { ...options, maxComputationTimeMs: Number.MAX_SAFE_INTEGER });
if (diff.hitTimeout || maxSafe.hitTimeout || JSON.stringify(serialize(maxSafe)) !== JSON.stringify(output)) {
  throw new Error('maxComputationTimeMs=0 and MAX_SAFE_INTEGER produced different results');
}

writeFileSync(new URL('advanced.expected.diff.json', dir), JSON.stringify(output, null, '\t') + '\n');
console.log(`lines=${lines1.length}+${lines2.length} changes=${diff.changes.length} moves=${diff.moves.length} hitTimeout=${diff.hitTimeout} elapsedMs=${elapsedMs}`);
