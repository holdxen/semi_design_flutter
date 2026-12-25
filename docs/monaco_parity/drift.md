# 上游漂移机制（M9）

## 固定基线

当前对拍固定在以下上游版本（记录于 `docs/monaco_parity/reference/manifest.json`）：

| 仓库 | 路径（本机） | 固定版本 |
|---|---|---|
| VS Code | `~/Documents/Code/Html/vscode` | `bfbf12b35b9`（1.148.0） |
| monaco-editor | `~/Documents/Code/Html/monaco-editor` | `85549d055d7`（0.57.0） |

检查：`python3 tool/monaco_parity/check_drift.py`（当前两个 checkout 均 OK）。

## 升级流程（不得静默升级）

1. 先运行 `python3 tool/monaco_parity/check_drift.py` 确认本地 checkout 与 manifest 的差异。
2. 在升级同一变更中重新生成静态清单：`python3 tool/monaco_parity/extract.py`。
3. 重新捕获运行时快照：`node tool/monaco_reference/capture.mjs`（更新 `reference/defaults.json`、`keybindings.json`、`layouts`、主题、截图等）。
4. 重新生成选项参考与矩阵：`python3 tool/monaco_parity/build_options_reference.py`（现可安全运行；同时产出 2 个 standalone 与 1 个 config-schema spec，`options.json` totalCount 190，matrix totals 190=88/19/83）。
5. 运行 `flutter test test/monaco`、`flutter test tool/monaco_parity/options_report.dart`、`python3 tool/monaco_parity/gaps_report.py`。
6. 新增/变化的差异先写入 `docs/monaco_parity/gaps.md`（并决定里程碑或显式例外），再更新 manifest/计划中的版本 pin；不在同一 PR 悄悄升级。
7. 更新 `docs/monaco_upstream_appearance_behavior_diff.md` 的审计日期/条目与 `status.md`。

## 当前已知的“未全量对齐”项（非版本漂移）

- 默认键位只覆盖核心子集，未对 379 条 mac 快照做全量 diff；升级时应优先补全键位表。
- 83 个选项为显式例外（见 `options_matrix.md`；190 = 180 editor + 7 model + 2 standalone + 1 config-schema (`editor.stablePeek`)，88 implemented / 19 partial / 83 explicitException），升级时核对默认值/枚举变化并更新 `options.json`。
- 参考截图/语义快照的重新捕获需要 Playwright 环境（Node/浏览器），本机可用性见 `tool/monaco_reference/README.md`。
