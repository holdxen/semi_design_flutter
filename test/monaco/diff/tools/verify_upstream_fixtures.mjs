// 用 Upstream（VS Code HEAD）真实实现重算本仓库的 58 个 diff fixtures，
// 并与 `*.expected.diff.json` 深比较，作为「expected 确实来自 Upstream 运行时」的证据。
//
// 前置：先按 `test/monaco/diff/fixtures/README.md` 用 esbuild 打包上游
// `src/vs/editor/common/diff/linesDiffComputers.ts`，再运行：
//
//   UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
//     node test/monaco/diff/tools/verify_upstream_fixtures.mjs
import assert from 'node:assert';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const bundlePath = process.env.UPSTREAM_DIFF_BUNDLE;
if (!bundlePath) {
  console.error('UPSTREAM_DIFF_BUNDLE is required (see fixtures/README.md)');
  process.exit(1);
}
const { linesDiffComputers } = await import(bundlePath);

const root = new URL('../fixtures/', import.meta.url).pathname;
const folders = readdirSync(root).filter((name) => !name.includes('.')).sort();
const norm = (s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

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

const mismatches = [];
for (const folder of folders) {
  const dir = join(root, folder);
  const files = readdirSync(dir);
  const firstFileName = files.find((f) => f.startsWith('1.'));
  const secondFileName = files.find((f) => f.startsWith('2.'));
  const firstContent = norm(readFileSync(join(dir, firstFileName), 'utf8'));
  const secondContent = norm(readFileSync(join(dir, secondFileName), 'utf8'));
  const firstLines = firstContent.split(/\n/);
  const secondLines = secondContent.split(/\n/);
  for (const algoName of ['legacy', 'advanced']) {
    const algo = algoName === 'legacy' ? linesDiffComputers.getLegacy() : linesDiffComputers.getDefault();
    const diff = algo.computeDiff(firstLines, secondLines, {
      ignoreTrimWhitespace: folder.includes('trimws'),
      maxComputationTimeMs: Number.MAX_SAFE_INTEGER,
      computeMoves: true,
    });
    const actual = {
      original: { content: firstContent, fileName: `./${firstFileName}` },
      modified: { content: secondContent, fileName: `./${secondFileName}` },
      diffs: getDiffs(diff.changes, firstLines, secondLines),
      moves: diff.moves.map((v) => ({
        originalRange: v.lineRangeMapping.original.toString(),
        modifiedRange: v.lineRangeMapping.modified.toString(),
        changes: getDiffs(v.changes, firstLines, secondLines),
      })),
    };
    if (actual.moves.length === 0) delete actual.moves;
    const expected = JSON.parse(readFileSync(join(dir, `${algoName}.expected.diff.json`), 'utf8'));
    try {
      assert.deepStrictEqual(actual, expected);
    } catch {
      mismatches.push(`${folder}-${algoName}`);
    }
  }
}

console.log(`folders=${folders.length} comparisons=${folders.length * 2} mismatches=${mismatches.length}`);
if (mismatches.length) {
  console.log(mismatches.join('\n'));
  process.exit(1);
}
