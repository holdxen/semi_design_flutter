# TS→Dart 移植验证（port_verify）

`tool/ts2dart/port_verify.cjs` 是移植的**验证闸门骨架**，用于在 CI / 提交前检查：

1. **账本完整性**：`lib/src/monaco/PORT_PROGRESS.md` 每一行的 Dart 目标是否存在（pending 行允许暂缺）。
2. **上游源锚定 + 漂移**：对照上游源码哈希锁（`docs/port-results/upstream_hashes.json`），检测文件新增/删除/修改。
   - 上游根依次尝试：vscode `src/vs`，再回退 monaco-editor `src`。
3. **truth / replay 结果**：扫描 `docs/port-results/batch*.json`，检查 `analyze`、`replay` 是否失败（兼容历史多种 JSON 结构）。
4. **tested 无记录**：账本标记 `tested` 但 `docs/port-results` 没有对应记录（警告）。
5. **未入账 Dart 文件**：`lib/src/monaco/**` 中不在账本里的 Dart 文件（警告）。

## 用法

```bash
NODE=/Applications/CodeArts.app/Contents/Resources/bin/runtimes/node-arm64/bin/node

# 1) 首次 / 上游有意升级后，重建哈希锁
$NODE tool/ts2dart/port_verify.cjs --update-lock

# 2) 日常验证 / CI 闸门（有问题返回非 0）
$NODE tool/ts2dart/port_verify.cjs --strict

# 机器可读
$NODE tool/ts2dart/port_verify.cjs --strict --json
```

可选参数：

- `--upstream <dir>` / `--upstream2 <dir>`：上游根目录（也可用环境变量 `VSCodeSrc` / `MonacoSrc`）。
- `--ledger <file>`、`--results <dir>`、`--lock <file>`：覆盖默认路径。
- `--list-uncovered`：列出未入账的 Dart 文件（最多 50 个）。

## 当前基线（示例输出）

```
ledger rows        : 1693 (tested 1630, pending 63, other 0)
missing Dart targets: 0 (pending missing 63)
upstream present   : 1660 / 1693 (missing 32)
truth batches      : 152 (1873 cases, 0 failing, 8 pre-existing regression warnings)
tested w/o record  : 1478
uncovered Dart     : 11
result             : OK (with warnings)
```

说明：

- 32 个上游源不在两个上游根中（项目自定义 `adapters/Lsp*` 等），属于**已知缺失**。
- 1478 个 tested 行没有 `docs/port-results` 记录，是因为早期批次在该目录约定之前完成；可逐步补录。
- 8 个批次记录的是**全仓回归中既有的无关失败**（非本批失败），脚本仅警告。

## CI 建议

```yaml
- run: dart analyze
- run: flutter test
- run: node tool/ts2dart/port_verify.cjs --strict
```

上游升级流程：

1. 更新上游 checkout 到目标 commit；
2. 重新移植差异文件；
3. `--update-lock` 更新哈希锁（提交该文件）；
4. `--strict` 全绿后再合并。

## 全量结构对比（已落地）

`tool/ts2dart/port_compare.cjs` 逐文件对比上游 TS 与 Dart 移植体的声明/成员/签名/
常量值（Dart 侧用 `tool/ts2dart/dart_decls.dart` + `package:analyzer` AST），详情见
[`docs/port_compare.md`](port_compare.md)。

- 报告：`docs/port-results/port_compare.json`
- `--strict`：仅在 `const-value`（常量值漂移）或解析异常时失败；
- `--fail-on-new`：相对已提交报告出现**新增**发现即失败（增量回归闸门）。
- 本轮已修复：`SEARCH_STRING_MAX_LENGTH` 512→524288、`charCode.dart` 补齐 187
  个 Unicode combining 常量。

## JS 语义对拍（已落地）

- 生成器：`tool/ts2dart/_js_semantics_truth.cjs`（Node 直接计算真实 JS 行为）
- 对拍测试：`test/monaco_flutter_js_semantics_test.dart`
- 覆盖：`clamp` / `rot` / `formatTokenCount` / `count` / `truncate` / `truncateMiddle` /
  `ltrim` / `rtrim` / `trim` / `splitLines` / `splitLinesIncludeSeparators` /
  `firstNonWhitespaceIndex` / `getLeadingWhitespace` / `lastNonWhitespaceIndex` /
  `getIndentationLength` / `escape` / `escapeRegExpCharacters` /
  `convertSimple2RegExpPattern` / `joinStrings`。

扩展：`arrays`（range/binarySearch2/move/distinct/uniqueFilter/sum/commonPrefixLength/isFalsyOrEmpty）、`map`（getOrSet/mapToString/setToString/mapsStrictEqualIgnoreOrder）、`collections`（equalSets/intersection）也已对拍（`test/monaco_flutter_js_semantics_collections_test.dart`）。

**diff 模块对拍**（已完成）：`tool/ts2dart/_js_semantics_diff_truth.cjs` 用 TS
`transpileModule` 直接加载上游 `base/common/diff/diff.ts`，产出
`docs/port-results/js_semantics_diff.json`，由
`test/monaco_flutter_js_semantics_diff_test.dart` 对拍：

- `stringDiff(original, modified, pretty)`：空串/纯插入/纯删除/替换/重复后缀/
  多段变更/换行文本/`pretty=true` 合并差异/代理对（`CodePointDiffSequence` 偏移）；
- `computeLevenshteinDistance`：短串与 >32 字符的长串位并行路径、代理对、对称性；
- `LcsDiff`：数值序列（`Int32List`）与 `StringDiffSequence`，含 `quitEarly`。

```bash
node tool/ts2dart/_js_semantics_diff_truth.cjs   # 重新生成真值
flutter test test/monaco_flutter_js_semantics_diff_test.dart
```

**已抓到并修复的真实 bug**：Dart `String.split(RegExp)` 不保留捕获组，而 JS `split`
会保留；`splitLinesIncludeSeparators` 依赖 JS 语义，已改为 `allMatches` 手工拼装。

```bash
flutter test test/monaco_flutter_js_semantics_test.dart
```
