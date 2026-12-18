# MON-CORE-10 Upstream 语料验收记录

本文件记录 `lib/src/monaco/diff/`（diff 算法，不含 `diff/editor/` UI）对 Upstream
测试语料的移植、参考来源、发现/修复的真实差异与剩余缺口。

## 参考来源

- VS Code checkout：`/Users/zhouguiqing/Documents/Code/Html/vscode`，HEAD `bfbf12b35b9`（2026-11-21，1.148.0）
- `src/vs/editor/test/common/diff/diffComputer.test.ts`（legacy `DiffComputer` 49 个用例）
- `src/vs/editor/test/node/diffing/defaultLinesDiffComputer.test.ts`（16 个用例）
- `src/vs/editor/test/node/diffing/fixtures/`（58 个 fixture × legacy/advanced expected）
- `src/vs/base/test/common/diff/diff.test.ts`（`LcsDiff` / `stringDiff`，此前已部分移植，本次补齐）
- `test/monaco/diff/reference/large-myers/advanced.expected.diff.json`：由 Upstream HEAD
  源码（esbuild 打包后 Node 运行）生成的大文档参照，见该目录 README 与
  `test/monaco/diff/tools/generate_large_reference.mjs`。

所有预期都来自上述 Upstream 源码字面量或运行时产物，没有使用 Dart 当前输出作为预期。

## 移植与测试

| 测试文件 | 用例数 | 对应 Upstream |
|---|---:|---|
| `upstream_diff_computer_test.dart` | 49 | `diffComputer.test.ts` 全部用例（含 line/char edits 重建不变量） |
| `upstream_default_lines_diff_computer_test.dart` | 16 | `defaultLinesDiffComputer.test.ts` 全部用例 |
| `upstream_diff_fixtures_test.dart` | 117 | `fixtures.test.ts` 语料：58 fixture ×（advanced + legacy）+ 1 语料完整性检查 |
| `upstream_large_document_test.dart` | 3 | 新增大文档（两侧合计 1800 行 > 1700，走 Myers 行对齐分支）对照 Upstream 运行时参照 |
| `lcs_diff_test.dart`（增强） | 27 | 补齐 `diff.test.ts` 的 `stringPower` 2..5 次重复与 continue-processing 谓词精确断言 |

新增/增强上游对照用例共 185 个（49 + 16 + 117 + 3）；`test/monaco/diff` 合计 330 passed。

## 发现并修复的真实差异

1. **`LcsDiff._concatenateChanges` 返回定长列表，导致 `_prettifyChanges` 抛异常**
   - 现象：移植 58 个 legacy fixtures 后，22 个用例在 `_prettifyChanges` 执行
     `changes.removeAt(...)` 时抛出 `Unsupported operation: Cannot remove from a
     fixed-length list`。
   - 根因：Upstream `diff.ts` 使用 `new Array<DiffChange>(n)`（可增长）；Dart 移植用
     `List<DiffChange>.filled(n, left.first)`，默认 `growable: false`。
   - 修复：`lib/src/monaco/diff/lcs_diff.dart` 两处改为
     `List<DiffChange>.filled(..., growable: true)`。
   - 回归：修复后 116/116 fixture 精确比对通过（修复前 94 passed / 22 failed）。

2. **`DefaultLinesDiffComputer` 缺少超时注入点**
   - Upstream `defaultLinesDiffComputer.test.ts` 用 `sinon.stub(DateTimeout.prototype,
     'isValid').returns(false)` 验证超时信号会传递到 `computeDiffWithRawChanges` 的
     `hitTimeout` 与 rawChanges。
   - Dart 无法 patch 实例方法；在 `DefaultLinesDiffComputer` 增加可选构造参数
     `timeoutFactory` 作为测试 seam（默认走原 `DateTimeout`，生产行为不变），对应
     用例得以按上游语义移植并通过。

## 额外验证

- 用 Upstream HEAD 源码（esbuild 打包 `linesDiffComputers.ts` 后 Node 运行）重算全部
  58 个 fixture × 2 个算法，与仓库内 expected JSON 做 `assert.deepStrictEqual`：
  116/116 一致（`issue-214049/advanced.expected.diff.json` 仅 JSON key 顺序不同，内容一致）。
- 大文档参照可重复生成：重复运行 `generate_large_reference.mjs` 输出哈希一致；
  `maxComputationTimeMs` 为 `0` 与 `MAX_SAFE_INTEGER` 时输出一致且 `hitTimeout=false`。
- **选项变体已落盘为可复现参考**（`reference/options/`，由
  `tools/capture_option_variants.mjs` 从上游运行时采集，`upstream_diff_option_variants_test.dart`
  69 条用例逐字段比对）：
  - `extendToSubwords: true`：58 个 fixture 中只有 **6 个**产生差异
    （`method-splitting`、`noisy-move1`、`random-match-2`、`ts-example2-ts`、
    `ts-fragmented-eager-diffing`、`word-shared-letters`），其余 52 个与默认输出等价
    （已由 `*.expected.diff.json` 精确覆盖）；legacy 算法不读该选项，故 legacy 侧 58 格标为
    `unsupported`。
  - `ignoreTrimWhitespace: false`：**2 格**（`invalid-diff-trimws` 的 legacy+advanced）；
    `true`：51 格。
  - 原记录的「58/58 一致」是一次性差分，且其中隐含的若干「不变量」式结论经实测**不成立**；下列
    「不变量」为**假**，已用断言钉住其非单调性：`ignoreTrimWhitespace=false` 的 change 数
    并不总 >= `true`（`issue-131091` 2→3、`issue-185779` 1→2、`false-positive-move` 1/2→3、
    `sorted-offsets` 1→2 变多；`just-whitespace` 1→0、`ts-confusing-2` 7→6 变少）。

## 覆盖范围

- 空 / 相同 / 插入 / 删除 / 替换 / 移动块：`diffComputer.test.ts` + 58 fixtures
  （`move-1`、`difficult-move`、`noisy-move1`、`false-positive-move`）+ 大文档。
- 字符级变更：49 个 legacy 用例 + fixtures `innerChanges` + `defaultLinesDiffComputer`
  rawChanges 用例。
- `trimWhitespace`：legacy `ignore trim whitespace`、`issue-202147-trimws`、
  `invalid-diff-trimws`、`defaultLinesDiffComputer` 的 trim 行为。
- 非超时路径：fixtures 使用 `maxComputationTimeMs = MAX_SAFE_INTEGER`；大文档另测 `0`。
- 超时路径：注入 `isValid() == false`（等价上游 stub）覆盖 `hitTimeout` 传递与重建。
- 大文档 / Myers 分支：`large-myers`（901+899 行 > 1700），同时覆盖大切片字符级 Myers 分支。

## 剩余缺口

- **真实墙钟超时**（`DateTimeout` 基于 `DateTime.now()` 的实际超时触发）未做确定性断言；
  只覆盖了等价 stub 的超时分支。`maxComputationTimeMs` 极小时的真实结果依赖机器速度。
- **`verifyLinesDiff`**（上游 `src/vs/editor/common/diff/verifyLinesDiff.ts` 与
  `verifyLinesDiff.test.ts`）未移植到 Dart；本仓库用 fixture/大文档的
  innerChanges 重建校验近似覆盖 advanced 的有效性检查。
- **known trimws 内置缺陷**：上游 `fixtures.test.ts` 记录 `invalid-diff-bug` /
  `invalid-diff-trimws` 在 `ignoreTrimWhitespace=true` 时严格重建为 invalid；
  本仓库按上游 `assertDiffCorrectness` 约定仅对 `ignoreTrimWhitespace=false` 做重建
  断言，对 trimws 输入做精确输出比对。
- **`extendToSubwords: true`**：现由 `reference/options/subwords.expected.diff.json`
  （6 个有差异的 fixture）持续回归覆盖；其余 52 个 fixture 在 subword 模式下与默认输出等价，
  由默认 expected 覆盖，不再需要单独持久化。
- 外部实现（`@vscode/diff` TS/WASM、`ExternalLinesDiffComputer`、`LinesDiffWithFallback`）
  不属于当前 Dart diff 算法范围。
