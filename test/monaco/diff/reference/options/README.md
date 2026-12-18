# 非默认 `ILinesDiffComputerOptions` 的 Upstream 运行时参照

本目录的 JSON **不是手写期望值**，也不是 Dart 输出，而是用上游真实 diff 源码在
Node 中执行采集的结果，供 Dart 移植逐字段对照。

## 为什么需要

| 选项组合 | 之前的状态 |
| --- | --- |
| 默认（`extendToSubwords: false`，`ignoreTrimWhitespace = folder 含 trimws`） | `test/monaco/diff/fixtures/*/*.expected.diff.json`（116/116，可由 `tools/verify_upstream_fixtures.mjs` 复现） |
| `extendToSubwords: true` | **一次性差分**，结果没有落盘、无法复现 |
| `ignoreTrimWhitespace: false / true`（全部 58 个 fixture） | **一次性差分**，结果没有落盘、无法复现 |

本目录把后两组（外加 `extendToSubwords: true`）的上游输出固化下来，让它们和默认
选项一样可以被 `flutter test` 持续回归。

## 采集方式（可复现）

```bash
# 1) 打包上游 HEAD 的 diff 源码（与 fixtures/README.md 完全相同的命令）
cd $HOME/Documents/Code/Html/vscode
$HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/esbuild \
  src/vs/editor/common/diff/linesDiffComputers.ts \
  --bundle --platform=node --format=esm --outfile=/tmp/vscode-diff-bundle.mjs

# 2) 采集
cd <semi_design_flutter>
UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
  node test/monaco/diff/tools/capture_option_variants.mjs
# => folders=58 variants=3 included=59 excluded=231
```

采集是确定性的（无时间戳、无随机数、不写绝对路径）：重复运行得到**逐字节相同**的
文件。已删除并重新生成验证过，sha256 一致：

| 文件 | sha256 | bytes |
| --- | --- | --- |
| `subwords.expected.diff.json` | `a58eb6dda0a98d77fb1306fb8beeca6436c31e4be0d1c7e106b8e8b1d26e4917` | 82758 |
| `trim-false.expected.diff.json` | `91ee5053b1ba3e33ee0497e5df3cf095fd9c64e4fd10170c5b9409344d92e236` | 139752 |
| `trim-true.expected.diff.json` | `c3dabc95c2556ed5f68afa75ca21ae408b3136dc34752a2981d3d968c96bb604` | 404974 |
| `index.json` | `c3950377393a5a0347c43868ff11ee3eece2154b66e9fdcf1a0a4c0204844e09` | — |

上游：VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`（`linesDiffComputers.ts`
sha256 `3de1ab72…`，记录在 `index.json`）。

## 三个 variant

每个 variant 都只把**一个**选项相对 `fixtures.test.ts` 的默认值翻转：

| variant | 文件 | 算法 | 采集选项 |
| --- | --- | --- | --- |
| `subwords` | `subwords.expected.diff.json` | `advanced` | `extendToSubwords: true` |
| `trimFalse` | `trim-false.expected.diff.json` | `legacy` + `advanced` | `ignoreTrimWhitespace: false` |
| `trimTrue` | `trim-true.expected.diff.json` | `legacy` + `advanced` | `ignoreTrimWhitespace: true` |

公共选项：`maxComputationTimeMs = Number.MAX_SAFE_INTEGER`、`computeMoves: true`。
`legacy` × `extendToSubwords` 不存在（上游 `LegacyLinesDiffComputer.computeDiff`
根本不读该选项）。

格子序列化口径与 `fixtures/*/*.expected.diff.json` **完全相同**（`fixtures.test.ts`
的 `getDiffs` / `formatRange`，`moves` 为空时省略该字段），因此两边的 JSON 可以直接
对照。

## excluded 清单

58 个 fixture × 2 个算法 × 3 个 variant = 348 个格子，其中 59 个被采集，231 个被排除。
排除原因（每个格子可同时命中多条，`index.json` 的 `reasons` 全部记录）：

| 类别 | 数量 | 含义 |
| --- | ---: | --- |
| `unsupported` | 58 | legacy 不读 `extendToSubwords` |
| `defaultSide` | 116 | 该格取值就是默认值，已被 `*.expected.diff.json` 精确覆盖 |
| `noObservableDifference` | 115 | 上游在该 fixture 上对被翻转的选项两次取值输出逐字段相同 |

按 variant：

| variant | included | excluded | 其中 `noObservableDifference` |
| --- | ---: | ---: | --- |
| `subwords` | 6 | 52 | 52 |
| `trimFalse` | 2 | 114 | 2 |
| `trimTrue` | 51 | 65 | 61 |

### `subwords`：只有 6/58 个 fixture 产生差异

`method-splitting`、`noisy-move1`、`random-match-2`、`ts-example2-ts`、
`ts-fragmented-eager-diffing`、`word-shared-letters`。
其余 52 个 fixture 的 `innerChanges` 完全不受子词扩展影响（上游 `fixtures.test.ts`
的语料不是为 subword 模式设计的），因此这些格子在 `extendToSubwords: true` 下与
`*.expected.diff.json` 逐字段相同 —— 这也让 subword 模式的全量 58 个 fixture 都得到了
覆盖（6 个新参照 + 52 个由既有 expected 覆盖）。

### `trimFalse`：只有 2 个格子

`trimws` fixture 的默认值本来就是 `true`，所以 `trimFalse` 只在 `invalid-diff-trimws`
（`*.expected.diff.json` 是 `ignoreTrimWhitespace: true` 那侧）上产生新输出。
另一个 trimws fixture `issue-202147-trimws` 在两种取值下输出相同（见 `trim-false` 的
`noObservableDifference`），由既有 expected 覆盖。

### `trimTrue`：51 个格子

除 4 个「默认值就是 `true`」的格子（`invalid-diff-trimws` / `issue-202147-trimws` ×
2 算法）和 61 个「trim 前后输出相同」的格子外，其余全部落盘。

## 结构性断言（采集时执行，失败即 exit 1）

脚本对每个被采集的格子都跑一遍，Dart 侧测试重复同一组断言：

- `extendToSubwords` 下：`innerChange` 条数不变时逐条「行号不变 + 起点不右移 +
  终点不左移」；条数变化的 3 个格子（`noisy-move1`、`random-match-2`、
  `word-shared-letters`）改断言 change 的字符总跨度只增不减；`moves` 集合完全一致。
- `legacy` 的 `moves` 恒为空。
- 每个 variant 的默认侧运行结果必须与 `*.expected.diff.json` 逐字段一致
  （防止采集口径漂移）。

### 被上游数据证伪、**没有**写成断言的「伪不变量」

- 「`ignoreTrimWhitespace` 不改变 change 的行范围」：不成立。`advanced` 会为「两边
  trim 后相同的行」追加字符级 `RangeMapping` 并重新分组（`just-whitespace` 1 条
  change → `true` 时 0 条），`legacy` 的 `shouldIgnoreTrimWhitespace` 也改变行级结果。
- 「`ignoreTrimWhitespace: true` 时每条 change 的行 trim 后完全相等」：不成立。上游按行
  比较缩进（`getIndentationDifference`），多行 change 的 `innerChanges` 可以只覆盖被改
  片段（`difficult-move`、`fuzzy-matching`、`indentation` 等）。
- 「`ignoreTrimWhitespace: false` 的 change 数 >= `true`」：不成立，两个方向都会变。
  实测（`legacy` / `advanced` 一致）：
  `just-whitespace` 1 → 0、`noisy-move1` 14/13 → 12、`ts-confusing-2` 7 → 6（变少）；
  `issue-131091` 2 → 3、`issue-185779` 1/1 → 2/2、`false-positive-move` 1/2 → 3、
  `sorted-offsets` 1 → 2（变多）。

Dart 测试 `option semantics` 分组里用断言把这两条「不是单调的 / 不是不变」钉住
（`trimWhitespace change counts move in both directions`），防止后人把它们当不变量
写进实现或断言。

## 计数口径

| 量 | 值 |
| --- | ---: |
| fixture × 算法 × variant 格子数 | 58 × (1 + 2 + 2) = 290 |
| 落盘的参考格子（included） | 59 |
| excluded 格子 | 231（`unsupported` 58 + `defaultSide` 112 + `noObservableDifference` 61） |
| 每个 variant 的默认侧自检（必须等于 `*.expected.diff.json`） | 58（subwords）/ 116 / 116 |
| Dart 新增用例 | 69（4 组级 + 59 逐格子 + 6 语义/不变量） |

## 使用方

| 测试 | 作用 |
| --- | --- |
| `test/monaco/diff/upstream_diff_option_variants_test.dart` | 逐字段对照本目录 JSON + 结构性断言；不需要 Node 或上游 checkout |
| `test/monaco/diff/upstream_diff_fixtures_test.dart` | 默认选项（既有 117 用例） |
