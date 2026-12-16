# Upstream diff fixtures（MON-CORE-10 验收语料）

本目录是 VS Code / Monaco 上游 diff fixtures 的原样拷贝：

- 来源仓库：`/Users/zhouguiqing/Documents/Code/Html/vscode`（VS Code）
- 来源路径：`src/vs/editor/test/node/diffing/fixtures/`
- 版本：`bfbf12b35b9`（2026-11-21，version `1.148.0`）
- 拷贝内容：每个 fixture 目录的 `1.*`、`2.*`、`advanced.expected.diff.json`、
  `legacy.expected.diff.json` 共 4 个文件（共 58 个目录 / 232 个文件）。
  `*.human.diff.json` 未拷贝（仅供人工阅读，不参与断言）。

## 预期来源

- `advanced.expected.diff.json`：上游 `DefaultLinesDiffComputer` 的输出。
- `legacy.expected.diff.json`：上游 `LegacyLinesDiffComputer` 的输出。

两者均为上游 `fixtures.test.ts` 运行时写入的期望文件；本仓库的 Dart 测试
`test/monaco/diff/upstream_diff_fixtures_test.dart` 复刻 `fixtures.test.ts` 的序列化
格式并深比较，不使用 Dart 实现自身输出作为预期。

另外，在本地用上游 HEAD 源码（esbuild 打包后 Node 运行）重算全部 58 个 fixture ×
2 个算法，并与这两个 expected 文件做 `assert.deepStrictEqual`：116/116 一致
（仅 `issue-214049/advanced.expected.diff.json` 存在 JSON key 顺序差异，内容一致）。
复现方式：

```bash
# 打包上游当前 diff 源码（esbuild 来自 monaco-editor checkout）
cd /Users/zhouguiqing/Documents/Code/Html/vscode
/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/.bin/esbuild \
  src/vs/editor/common/diff/linesDiffComputers.ts \
  --bundle --platform=node --format=esm --outfile=/tmp/vscode-diff-bundle.mjs

# 重算 fixture 并与 expected 深比较
cd <semi_design_flutter>
UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
  node test/monaco/diff/tools/verify_upstream_fixtures.mjs
# => folders=58 comparisons=116 mismatches=0
```

本目录 232 个数据文件与上游对应文件逐字节一致（sha256 校验）。

## 与上游 `fixtures.test.ts` 的对应

| 上游行为 | Dart 测试 |
|---|---|
| `readFixture`（CRLF/CR → LF，按 `\n` split） | `_readFixture` / `_Fixture` |
| `getDiffs` / `formatRange`（行尾 ` EOL`） | `_getDiffs` / `_formatRange` |
| `moves` 为空时省略该字段 | `_serialize` 中 `if (moves.isNotEmpty)` |
| `ignoreTrimWhitespace = folder 含 trimws` | `_Fixture.ignoreTrimWhitespace` |
| `RangeMapping.assertSorted` | `_getDiffs` 内断言 |
| `assertDiffCorrectness`（advanced 且未忽略 trim） | `_applyInnerChanges` 重建 modified |
| `maxComputationTimeMs: Number.MAX_SAFE_INTEGER`、`computeMoves: true` | 测试 options |

注意：上游 `fixtures.test.ts` 中「全部算法在全部 fixture 上有效」用例会列出已知的
`ignoreTrimWhitespace=true` 内置缺陷（`invalid-diff-bug`、`invalid-diff-trimws`）；
本 Dart 测试按上游 `assertDiffCorrectness` 的约定，仅对 `ignoreTrimWhitespace == false`
执行重建校验，而对这两个 trimws 语料仍做精确输出比对（与上游 expected 一致）。
