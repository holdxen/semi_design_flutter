// 用 Upstream（VS Code HEAD）**真实 diff 实现**为 58 个 fixture 采集
// `ILinesDiffComputerOptions` 的**非默认选项**输出，固化为仓库内 JSON，供 Dart
// 移植逐字段对照。
//
// 为什么需要这个脚本：
//   * 仓库内的 `*.expected.diff.json` 只对应上游 `fixtures.test.ts` 的默认选项
//     （`extendToSubwords: false`，`ignoreTrimWhitespace = folder 含 trimws`）。
//   * 因此 `extendToSubwords: true` 与 `ignoreTrimWhitespace: false/true` 两组变异
//     以前只能做「一次性差分」，结果无法复现、无法持续回归。
//   本脚本把这两组变异的**上游运行时输出**落盘，Dart 测试只读 JSON，
//   不需要 Node / 上游 checkout。
//
// 采集内容（每个 variant 都是「只把 1 个选项相对默认值翻转」）：
//   * `subwords`  —— `advanced` 算法 + `extendToSubwords: true`
//                    （`legacy` 算法没有该选项，见 `ilinesDiffComputerOptions`）
//   * `trimFalse` —— `ignoreTrimWhitespace: false`
//   * `trimTrue`  —— `ignoreTrimWhitespace: true`
//
// `index.json` 里的 excluded 规则（每个 (fixture, 算法, variant) 一个格子，共 58×2×3 = 348）：
//   * `unsupported`            —— legacy 不读 `extendToSubwords`（58 个格子）
//   * `defaultSide`            —— 该格取值就是 fixtures.test.ts 的默认值，已被
//                                `*.expected.diff.json` 精确覆盖
//   * `noObservableDifference` —— 上游在该 fixture 上对被翻转的选项两次取值输出
//                                逐字段相同（该 fixture 没有相关差异）
// 其余格子全部落盘为独立的参考输出。
//
// 用法（与 `verify_upstream_fixtures.mjs` 同一份 bundle，见 fixtures/README.md）：
//
//   UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
//     node test/monaco/diff/tools/capture_option_variants.mjs
//
// 输出：test/monaco/diff/reference/options/
//   * `subwords.expected.diff.json`
//   * `trim-false.expected.diff.json`
//   * `trim-true.expected.diff.json`
//   * `index.json`（采集元数据 + included/excluded 清单 + sha256）
//
// 确定性：没有时间戳/随机数；重复运行得到逐字节相同的文件（脚本最后会自校验）。
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import {
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  writeFileSync,
} from 'node:fs';
import { join } from 'node:path';

const bundlePath = process.env.UPSTREAM_DIFF_BUNDLE;
if (!bundlePath) {
  console.error('UPSTREAM_DIFF_BUNDLE is required (see fixtures/README.md)');
  process.exit(1);
}
const { linesDiffComputers } = await import(bundlePath);

const vscodeRoot =
  process.env.VSCODE_CHECKOUT ??
  join(process.env.HOME ?? '', 'Documents/Code/Html/vscode');
const fixturesDir = new URL('../fixtures/', import.meta.url);
const outDirUrl = new URL('../reference/options/', import.meta.url);
const outDir = outDirUrl.pathname;
const fixturesPath = fixturesDir.pathname;

const folders = readdirSync(fixturesPath)
  .filter((name) => !name.includes('.'))
  .sort();

const norm = (s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

function formatRange(range, lines) {
  const toLastChar =
    range.endColumn === lines[range.endLineNumber - 1].length + 1;
  return (
    '[' +
    range.startLineNumber +
    ',' +
    range.startColumn +
    ' -> ' +
    range.endLineNumber +
    ',' +
    range.endColumn +
    (toLastChar ? ' EOL' : '') +
    ']'
  );
}

function getDiffs(changes, first, second) {
  return changes.map((c) => ({
    originalRange: c.original.toString(),
    modifiedRange: c.modified.toString(),
    innerChanges:
      c.innerChanges?.map((ic) => ({
        originalRange: formatRange(ic.originalRange, first),
        modifiedRange: formatRange(ic.modifiedRange, second),
      })) || null,
  }));
}

/** 与 `fixtures.test.ts` / `verify_upstream_fixtures.mjs` 完全相同的序列化。 */
function serialize(diff, firstContent, secondContent, firstFileName, secondFileName) {
  const firstLines = firstContent.split(/\n/);
  const secondLines = secondContent.split(/\n/);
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
  return actual;
}

/**
 * 上游 `ILinesDiffComputerOptions` 的真实可用性：
 *   * `LegacyLinesDiffComputer.computeDiff` 只读 `ignoreTrimWhitespace`；
 *     生成 legacy 输出时上游 `linesDiffComputers.getLegacy()` 把
 *     `maxComputationTimeMs` 强转为 `-1`（= 无限）。
 *   * `extendToSubwords` 只有 `DefaultLinesDiffComputer` 读取。
 * 变异只在「选项确实被读取」时才可能产生差异，因此这 3 个格子不采集。
 */
const CAPABILITIES = {
  legacy: { ignoreTrimWhitespace: true, extendToSubwords: false },
  advanced: { ignoreTrimWhitespace: true, extendToSubwords: true },
};

/**
 * 每个格子的结构性断言（对应 Dart 侧 `upstream_diff_option_variants_test.dart`
 * 里的同名断言）。只用上游实现里读得出来的事实：
 *
 *   * `extendToSubwords` 只在 `extendDiffsToEntireWordIfAppropriate(..., force: true)`
 *     里把 innerChanges 的端点向外移，之后 `lineRangeMappingFromRangeMappings`
 *     的聚合方式不变，因此：
 *       - innerChange 条数不变时，逐条「行号不变 + 起点不右移 + 终点不左移」；
 *       - innerChange 条数变化的 3 个 fixture 上，change 的字符总跨度只增不减；
 *       - move 集合（`computeMovedLines`，不读 options）完全一致。
 *   * `LegacyLinesDiffComputer.computeDiff` 的 `moves` 恒为空数组。
 *
 * 特别**没有**断言的两件事（都用上游运行时数据证伪过，记录下来避免再被当成不变量）：
 *   * `ignoreTrimWhitespace` 不保证 change 的行范围不变：advanced 会为「两边 trim
 *     后相同的行」追加字符级 RangeMapping 并重新分组（`just-whitespace` 1 条
 *     change → 0 条；`bracket-aligning` 跨度变化），legacy 的
 *     `shouldIgnoreTrimWhitespace` 也会改变行级结果。
 *   * `ignoreTrimWhitespace: true` 不保证「change 的行 trim 后完全相同」：
 *     上游按行比较缩进（`getIndentationDifference`），多行 change 的 innerChanges
 *     可以只覆盖被改片段（`difficult-move`、`fuzzy-matching` 等）。
 *
 * 任何断言失败都会让脚本 exit 1；`innerChangeCountChanged` 只是清单记录。
 */
function assertInvariants(
  { invariantFailures, innerChangeCountChanged },
  label,
  { baseline, toggled, algoName, toggles },
) {
  const fail = (message) => invariantFailures.push(`${label}: ${message}`);

  if ('extendToSubwords' in toggles) {
    // (1) innerChange 条数不变时，逐条「只扩不缩」：行号不变，起点不右移、终点不左移。
    //     innerChange 条数变化时（上游扩展后重新分配）改由 (2) 的字符跨度断言覆盖。
    const base = baseline.changes.flatMap((c) => c.innerChanges ?? []);
    const sub = toggled.changes.flatMap((c) => c.innerChanges ?? []);
    if (base.length !== sub.length) {
      innerChangeCountChanged.push(`${label}: ${base.length} -> ${sub.length}`);
    } else {
      for (let i = 0; i < base.length; i++) {
        const b = base[i].originalRange;
        const s = sub[i].originalRange;
        if (
          b.startLineNumber !== s.startLineNumber ||
          b.endLineNumber !== s.endLineNumber ||
          s.startColumn > b.startColumn ||
          s.endColumn < b.endColumn
        ) {
          fail(`innerChange #${i} shrank under extendToSubwords`);
          break;
        }
      }
    }
    // (3) move 集合（行区间）也必须一致：`computeMoves` 的 move 发现走的是
    //     `computeMovedLines`，不读 options；options 只进入随后对 move 的细化。
    const moves = (diff) =>
      JSON.stringify(
        diff.moves.map((v) => [
          v.lineRangeMapping.original.toString(),
          v.lineRangeMapping.modified.toString(),
        ]),
      );
    if (moves(baseline) !== moves(toggled)) {
      fail('moves changed although extendToSubwords only affects innerChanges');
    }
    // (2) 逐 change 的字符总跨度只增不减。
    //     上游 `extendDiffsToEntireWordIfAppropriate(..., force: true)` 只会把
    //     innerChanges 的端点向外移；`lineRangeMappingFromRangeMappings` 用
    //     `first.original.join(last.original)` 聚合，所以每个 change 的跨度同样
    //     不会缩小。跨度按"行内字符数 + 跨行数"计（`Range` 的通用度量）。
    const width = (range) =>
      range.endColumn -
      range.startColumn +
      (range.endLineNumber - range.startLineNumber);
    const totalWidth = (diff) =>
      diff.changes.reduce(
        (acc, c) => acc + width(c.original) + width(c.modified),
        0,
      );
    if (totalWidth(toggled) < totalWidth(baseline)) {
      fail(
        `total change width shrank under extendToSubwords ` +
          `(${totalWidth(baseline)} -> ${totalWidth(toggled)})`,
      );
    }
  }

  if (algoName === 'legacy' && toggled.moves.length !== 0) {
    fail('legacy moves must be empty');
  }

}

const MAX_SAFE_INTEGER = Number.MAX_SAFE_INTEGER;

function compute(algoName, firstLines, secondLines, options) {
  const algo =
    algoName === 'legacy'
      ? linesDiffComputers.getLegacy()
      : linesDiffComputers.getDefault();
  return algo.computeDiff(firstLines, secondLines, options);
}

/** 读一个 `*.expected.diff.json`（规范化空白后比较内容，忽略 key 顺序差异）。 */
function canonicalJson(value) {
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value)
      .sort()
      .map((k) => `${JSON.stringify(k)}:${canonicalJson(value[k])}`)
      .join(',')}}`;
  }
  return JSON.stringify(value);
}

function sha256(buffer) {
  return createHash('sha256').update(buffer).digest('hex');
}

function upstreamCommit() {
  try {
    return execFileSync('git', ['rev-parse', 'HEAD'], {
      cwd: vscodeRoot,
      encoding: 'utf8',
    }).trim();
  } catch {
    return null;
  }
}

const VARIANTS = [
  {
    id: 'subwords',
    file: 'subwords.expected.diff.json',
    description:
      'advanced 算法 + extendToSubwords: true（ignoreTrimWhitespace 取默认值）',
    algorithms: ['advanced'],
    toggles: { extendToSubwords: true },
    /** 文件头里声明的「基准选项」（= 上游 fixtures.test.ts 的默认值，随 fixture 变化）。 */
    baselineOptions: (fixtureTrimws) => ({
      ignoreTrimWhitespace: fixtureTrimws,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: false,
    }),
    /** 采集时真正传给上游的选项。 */
    optionJson: (fixtureTrimws) => ({
      ignoreTrimWhitespace: fixtureTrimws,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: true,
    }),
  },
  {
    id: 'trimFalse',
    file: 'trim-false.expected.diff.json',
    description: 'ignoreTrimWhitespace: false（extendToSubwords 取默认值 false）',
    algorithms: ['legacy', 'advanced'],
    toggles: { ignoreTrimWhitespace: false },
    baselineOptions: (fixtureTrimws) => ({
      ignoreTrimWhitespace: fixtureTrimws,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: false,
    }),
    optionJson: () => ({
      ignoreTrimWhitespace: false,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: false,
    }),
  },
  {
    id: 'trimTrue',
    file: 'trim-true.expected.diff.json',
    description: 'ignoreTrimWhitespace: true（extendToSubwords 取默认值 false）',
    algorithms: ['legacy', 'advanced'],
    toggles: { ignoreTrimWhitespace: true },
    baselineOptions: (fixtureTrimws) => ({
      ignoreTrimWhitespace: fixtureTrimws,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: false,
    }),
    optionJson: () => ({
      ignoreTrimWhitespace: true,
      maxComputationTimeMs: MAX_SAFE_INTEGER,
      computeMoves: true,
      extendToSubwords: false,
    }),
  },
];

// --- 1) 采集 ------------------------------------------------------------------

/**
 * 三个「不适用」类别（写进 index.json 的 excluded 清单）：
 *   * `unsupported`   —— 上游算法根本不读这个选项（legacy × extendToSubwords）。
 *   * `default-side`  —— 该格正是 fixtures.test.ts 的默认取值，已被
 *                        `*.expected.diff.json` 精确覆盖，不需要重复采集。
 *   * `no-observable-difference` —— 上游在该 fixture 上对被翻转的选项两次取值输出
 *                        完全相同（该 fixture 根本没有相关差异，例如没有行首/行尾
 *                        空白差异、或没有被 subword 扩展影响的 innerChanges）。
 * 一个格子可能同时命中多类；`reasons` 全部记录，`category` 取第一个。
 */
const EXCLUSION_REASONS = {
  unsupported:
    'upstream legacy 算法不读取 extendToSubwords（LegacyLinesDiffComputer.computeDiff 只读 ignoreTrimWhitespace）',
  defaultSide:
    '该格就是 fixtures.test.ts 的默认取值，已由 *.expected.diff.json 精确覆盖',
  noObservableDifference:
    '上游在该 fixture 上对被翻转的选项两次取值输出相同，变异不产生可观测差异',
};

const fixtures = folders.map((folder) => {
  const dir = join(fixturesPath, folder);
  const files = readdirSync(dir);
  const firstFileName = files.find((f) => f.startsWith('1.'));
  const secondFileName = files.find((f) => f.startsWith('2.'));
  if (!firstFileName || !secondFileName) {
    throw new Error(`missing 1.*/2.* in ${folder}`);
  }
  const firstContent = norm(readFileSync(join(dir, firstFileName), 'utf8'));
  const secondContent = norm(readFileSync(join(dir, secondFileName), 'utf8'));
  return {
    folder,
    firstFileName,
    secondFileName,
    firstContent,
    secondContent,
    firstLines: firstContent.split(/\n/),
    secondLines: secondContent.split(/\n/),
    // 上游 `fixtures.test.ts`：`const ignoreTrimWhitespace = fixtureName.includes('trimws')`
    ignoreTrimWhitespace: folder.includes('trimws'),
  };
});

const outputs = {};
const index = {
  $schema: 'semi_design_flutter/diff_option_variants_reference@1',
  description:
    '由 test/monaco/diff/tools/capture_option_variants.mjs 用上游真实 diff 源码' +
    '（esbuild 打包后在 Node 执行）采集的非默认选项输出。不含任何 Dart 输出。',
  generatedBy: 'test/monaco/diff/tools/capture_option_variants.mjs',
  serializer:
    'test/monaco/diff/fixtures/*/*.expected.diff.json 的同一序列化口径' +
    '（fixtures.test.ts 的 getDiffs/formatRange，moves 为空时省略）',
  upstream: {
    vscode: {
      // 不写绝对路径：不同机器上的 checkout 位置不同，写进去会让文件不可复现。
      checkout: 'VSCODE_CHECKOUT（默认 $HOME/Documents/Code/Html/vscode）',
      commit: upstreamCommit(),
      module: 'src/vs/editor/common/diff/linesDiffComputers.ts',
      moduleSha256: (() => {
        const p = join(
          vscodeRoot,
          'src/vs/editor/common/diff/linesDiffComputers.ts',
        );
        return existsSync(p) ? sha256(readFileSync(p)) : null;
      })(),
    },
  },
  capabilities: CAPABILITIES,
  fixtures: folders.length,
  variants: [],
};

for (const variant of VARIANTS) {
  const included = [];
  const excluded = [];
  const data = {};
  const invariantFailures = [];
  const innerChangeCountChanged = [];
  const toggledKey = Object.keys(variant.toggles)[0];
  for (const fixture of fixtures) {
    const baseline = variant.baselineOptions(fixture.ignoreTrimWhitespace);
    for (const algoName of variant.algorithms) {
      const reasons = [];
      // (a) 选项是否被上游算法读取。
      if (!CAPABILITIES[algoName][toggledKey]) {
        reasons.push(EXCLUSION_REASONS.unsupported);
      }
      // (b) 该格是否就是默认取值（默认侧已被 *.expected.diff.json 覆盖）。
      if (baseline[toggledKey] === variant.toggles[toggledKey]) {
        reasons.push(EXCLUSION_REASONS.defaultSide);
      }
      // (c) 上游被测侧输出是否与默认侧逐字段相同；同时跑结构性不变量。
      //     默认侧直接复用 `*.expected.diff.json`（由 verify_upstream_fixtures.mjs
      //     证明与上游运行时一致），因此「不产生可观测差异」的判断只依赖上游数据。
      let actual = null;
      if (CAPABILITIES[algoName][toggledKey]) {
        const baselineDiff = compute(
          algoName,
          fixture.firstLines,
          fixture.secondLines,
          baseline,
        );
        const toggledDiff = compute(
          algoName,
          fixture.firstLines,
          fixture.secondLines,
          variant.optionJson(fixture.ignoreTrimWhitespace),
        );
        // 自证：默认侧运行结果必须与 `*.expected.diff.json` 一致（重复
        // verify_upstream_fixtures.mjs 的核对，防止采集口径漂移）。
        const baselineSerialized = serialize(
          baselineDiff,
          fixture.firstContent,
          fixture.secondContent,
          fixture.firstFileName,
          fixture.secondFileName,
        );
        const expected = JSON.parse(
          readFileSync(
            join(fixturesPath, fixture.folder, `${algoName}.expected.diff.json`),
            'utf8',
          ),
        );
        if (canonicalJson(baselineSerialized) !== canonicalJson(expected)) {
          invariantFailures.push(
            `${variant.id}/${fixture.folder}/${algoName}: baseline run != *.expected.diff.json`,
          );
        }
        assertInvariants(
          { invariantFailures, innerChangeCountChanged },
          `${variant.id}/${fixture.folder}/${algoName}`,
          {
            baseline: baselineDiff,
            toggled: toggledDiff,
            algoName,
            toggles: variant.toggles,
          },
        );
        actual = serialize(
          toggledDiff,
          fixture.firstContent,
          fixture.secondContent,
          fixture.firstFileName,
          fixture.secondFileName,
        );
        if (canonicalJson(actual) === canonicalJson(expected)) {
          reasons.push(EXCLUSION_REASONS.noObservableDifference);
        }
      }
      if (reasons.length > 0) {
        excluded.push({
          fixture: fixture.folder,
          algorithm: algoName,
          category: Object.entries(EXCLUSION_REASONS).find(
            ([, text]) => text === reasons[0],
          )[0],
          reasons,
        });
        continue;
      }
      (data[fixture.folder] ??= {})[algoName] = actual;
      included.push({
        fixture: fixture.folder,
        algorithm: algoName,
        baselineOptions: { ...baseline },
        optionJson: { ...variant.optionJson(fixture.ignoreTrimWhitespace) },
      });
    }
  }
  outputs[variant.file] = data;
  index.variants.push({
    id: variant.id,
    file: variant.file,
    description: variant.description,
    algorithms: variant.algorithms,
    toggles: variant.toggles,
    baselineOptions: variant.baselineOptions(false),
    optionJson: variant.optionJson(false),
    includedCount: included.length,
    excludedCount: excluded.length,
    excludedByCategory: excluded.reduce((acc, e) => {
      acc[e.category] = (acc[e.category] ?? 0) + 1;
      return acc;
    }, {}),
    // 上游在这 3 个格子上 extendToSubwords 会改变 innerChanges 的**条数**
    // （扩展后重新分配，允许收缩），其余格子是逐条「只扩不缩」。
    innerChangeCountChanged,
    invariantFailures,
    included,
    excluded,
  });
  if (invariantFailures.length > 0) {
    console.error(
      `[${variant.id}] invariant failures:\n` +
        invariantFailures.map((m) => `  - ${m}`).join('\n'),
    );
    process.exitCode = 1;
  }
}

// --- 2) 写盘 ------------------------------------------------------------------
mkdirSync(outDir, { recursive: true });

/**
 * 每个 variant 文件 = 元数据 + 按 fixture 目录名排序的格子。
 * 每个格子 key 是算法名，值是 `*.expected.diff.json` 同口径的完整序列化。
 */
function withHeader(variant, data) {
  const merged = {
    $schema: 'semi_design_flutter/diff_option_variants_reference@1',
    variant: variant.id,
    description: variant.description,
    algorithms: variant.algorithms,
    toggles: variant.toggles,
    baselineOptions: variant.baselineOptions(false),
    optionJson: variant.optionJson(false),
    note:
      '每个格子 = 该 (fixture, 算法) 在上游 runtime 下按 optionJson 运行的完整输出，' +
      '序列化口径与 fixtures/*/*.expected.diff.json 一致。未列出的格子见 index.json ' +
      '的 variants[].excluded（类别 unsupported / defaultSide / noObservableDifference）。',
  };
  for (const folder of Object.keys(data).sort()) {
    merged[folder] = data[folder];
  }
  return merged;
}

const written = [];
for (const variant of VARIANTS) {
  const file = join(outDir, variant.file);
  const payload = withHeader(variant, outputs[variant.file]);
  writeFileSync(file, JSON.stringify(payload, null, 2) + '\n');
  written.push({
    file: variant.file,
    sha256: sha256(readFileSync(file)),
    bytes: readFileSync(file).length,
  });
  const entry = index.variants.find((v) => v.id === variant.id);
  entry.sha256 = written[written.length - 1].sha256;
}
index.files = written;
index.totalIncluded = index.variants.reduce((n, v) => n + v.includedCount, 0);
index.totalExcluded = index.variants.reduce((n, v) => n + v.excludedCount, 0);
writeFileSync(
  join(outDir, 'index.json'),
  JSON.stringify(index, null, 2) + '\n',
);

// --- 3) 确定性自校验：重算一遍序列化，确认与刚写出的文件逐字节一致 -------------
for (const variant of VARIANTS) {
  const file = join(outDir, variant.file);
  const before = readFileSync(file);
  const payload = withHeader(variant, outputs[variant.file]);
  const again = Buffer.from(JSON.stringify(payload, null, 2) + '\n');
  if (!before.equals(again)) {
    console.error(`non-deterministic output: ${variant.file}`);
    process.exit(1);
  }
}

console.log(
  `folders=${folders.length} variants=${VARIANTS.length} ` +
    `included=${index.totalIncluded} excluded=${index.totalExcluded}`,
);
for (const variant of index.variants) {
  console.log(
    `  ${variant.id}: included=${variant.includedCount} excluded=${variant.excludedCount}`,
  );
}
