# Upstream 运行时参照：大文档（Myers 分支）

`1.txt` / `2.txt` 是确定性生成的 900 行 / 898 行文本（文件末尾带换行，按上游
`split(/\n/)` 计为 901 / 899 行，两侧合计 1800 行 > 1700），包含：

- 顶部插入 3 行；
- 删除 5 行；
- 替换 5 行；
- 移动 10 行块；
- 3 行行尾字符级变更。

合并行数 > 1700 使上游 `DefaultLinesDiffComputer` 的行对齐走 Myers 分支（否则走
DP），且大块字符级细化也走 Myers 分支。

`advanced.expected.diff.json` 由上游 HEAD 源码（`bfbf12b35b9`）真实运行产生：

```bash
# 1) 用 monaco-editor 仓库里的 esbuild 打包 VS Code 当前 diff 源码
cd /Users/zhouguiqing/Documents/Code/Html/vscode
/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/.bin/esbuild \
  src/vs/editor/common/diff/linesDiffComputers.ts \
  --bundle --platform=node --format=esm --outfile=/tmp/vscode-diff-bundle.mjs

# 2) 生成参照（预期来自上游运行时，不是 Dart 输出）
cd <semi_design_flutter>
UPSTREAM_DIFF_BUNDLE=/tmp/vscode-diff-bundle.mjs \
  node test/monaco/diff/tools/generate_large_reference.mjs
```

选项：`ignoreTrimWhitespace: false`、`computeMoves: true`、`maxComputationTimeMs: 0`。
生成时同时验证了 `maxComputationTimeMs = Number.MAX_SAFE_INTEGER` 的输出逐字段相同，
且 `hitTimeout == false`（上游运行约 6ms）。

Dart 侧对照测试：`test/monaco/diff/upstream_large_document_test.dart`。
