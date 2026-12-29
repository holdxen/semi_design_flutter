# Monaco 编辑器发布检查清单（M9 / 0.1.0；2026-12-16 快照 + 2026-12-28 当前计数）

> **当前状态（2026-12-29，wave173 后；验证记录）**：`flutter test test/monaco` = **24194 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave173.log`）；options **190 spec = 97 implemented / 15 partial / 78 explicitException**（180 editor 91/13/76 + 7 model 4/1/2 + 2 standalone 1/1/0 + 1 config-schema 1/0/0）；独立审计 **86 条：29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE**（`docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry **36 verified / 42 partial / 0 open**（`gaps_report.py`）。
> 下方“已验证/发布前”清单与 2026-12-16 的测试基线、analyze 计数为 **M9 发布候选快照（历史）**；本轮（wave173）复跑了 `test/monaco` 全量日志、`flutter analyze`（exit 0；0 errors；12 warnings / 270 infos，均为既有，非致命；wave173 无新增、净减 1 条既有 hover info）、options/parity 报告（180/180、91/13/76、0 diff，parity 0/24）、`test/monaco/parity` 与 `audit_core`/`audit_support`（重生成 manifest 后 106 项全过），以及 LSP 目录（单独复跑 312，wave173 无变更）；CSS 基线 7587（hover 918 / completion 5024）含于全量内且无 CSS 改动；全仓 `flutter test`、`tool/monaco_ci.sh` 与 benchmark 未复跑。
>
> 更新：2026-12-16（M9 基线快照）；选项计数于 2026-12-25 按当前注册表同步（wave154 新增 config-schema `editor.stablePeek`）；2026-12-27–29（wave158–wave172）复核测试/分析/CSS/LSP/options/parity 计数。
> 测试基线（2026-12-16 快照）：`flutter test` 全仓 **4484 passed / 118 skipped / 0 failed**；`flutter test test/monaco` **1123 passed / 118 skipped**；`flutter analyze lib/src/monaco test/monaco` **0 errors / 0 warnings**（158 infos）。
> 选项（当前，2026-12-29 复核）：180/180 key 默认值 0 diff（91 implemented / 13 partial / 76 explicit exceptions；另有 7 个模型/派生 spec：4 implemented / 1 partial / 2 explicit exceptions、2 个 standalone spec：1 implemented / 1 partial / 0 exceptions 与 1 个 config-schema spec：1 implemented / 0 partial / 0 exceptions，合计 190 spec：97 / 15 / 78，见 `docs/monaco_parity/options_matrix.md`）。
> Gaps（旧 78 条 registry）：36 verified / 42 partial / 0 in_progress / 0 open（`docs/monaco_parity/gaps.md` / `gaps_report.py`；2026-12-16 快照曾为 78 verified / 0 open）。
> 上游漂移：`check_drift.py`（2026-12-27 复核）显示 VS Code `bfbf12b35b9` / monaco `85549d055d7` 与 manifest 一致。

## 已验证

- [x] 全量单测/Widget 测试（Monaco 与全仓）与静态分析
- [x] `bash tool/monaco_ci.sh`（test / options report / analyze / benchmark / example analyze / gaps）
- [x] 基准：`benchmark/monaco_benchmark_test.dart` 与 `benchmark/monaco_interaction_benchmark_test.dart` 阈值通过，数字记录在 `docs/monaco_editor_baseline.md` M9 节
- [x] 选项注册表/矩阵/默认值自动对比（`options_report.dart`）
- [x] standalone facade 38 导出与 API smoke（`standalone_api_test.dart`、`public_api_test.dart`）
- [x] 对拍文档：`docs/monaco_editor_api.md`、`docs/monaco_editor_migration.md`、`docs/monaco_parity/status.md`、`docs/monaco_parity/drift.md`
- [x] CHANGELOG / README / 迁移指南 / 版本号（`pubspec.yaml` → `0.1.0`）
- [x] 上游漂移机制：版本固定 + 检查脚本 + 升级流程
- [x] 之前已完成的平台构建：example web（`--no-tree-shake-icons`）与 macOS debug 构建通过（M11 记录）

## 发布前仍需人工/外部环境

- [ ] 真实 macOS / Windows / Linux / Web / Android / iOS 设备矩阵与 IME 手测（清单 `docs/monaco_editor_ime_checklist.md`；**当前环境无真机/人工输入条件，未执行**）——需要人工签字，不能用 widget 测试替代
- [ ] profile/release 模式下的 100k 大文件逐键输入延迟复测（当前 debug 33ms；见 baseline M9 说明）
- [ ] 默认 Web 构建的 icon tree-shaking 兼容（历史已知：`CupertinoIcons` codepoint 缺失，需 `--no-tree-shake-icons`）
- [ ] 真实设备上的高对比度/字体回退/DPI 1–3/系统快捷键冲突检查

## 已知例外（随发布说明保留）

- 80 个选项为显式例外（存值/`extraOptions`；190 = 180 editor + 7 model + 2 standalone + 1 config-schema，见 `options_matrix.md`）。
- 颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、可编辑 diff（组件已移除）、触摸长按/选区手柄、LSP adapter 未实现。
- 默认键位仅核心子集，未与 379 条快照做全量 diff。
- `createWebWorker` / `colorizeElement` 显式抛 `UnsupportedError`。

## 复现命令

```sh
flutter test
flutter test test/monaco
flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco
flutter test tool/monaco_parity/options_report.dart
bash tool/monaco_ci.sh
python3 tool/monaco_parity/check_drift.py
python3 tool/monaco_parity/gaps_report.py
flutter test benchmark/monaco_benchmark_test.dart --reporter expanded
flutter test benchmark/monaco_interaction_benchmark_test.dart --reporter expanded
```

## 结论

**发布候选 0.1.0 的自动化门槛全部通过**（2026-12-16 M9 记录；2026-12-29 复核确认 `test/monaco` 24194/137（wave173 日志）、options 190=97/15/78、flutter analyze exit 0 与旧 gaps 36/42，其余门禁沿用 M9 记录）；真实设备矩阵与 IME 人工验证尚未执行，按计划 §8 列为发布前必须人工完成的例外项。是否在未完成真机签字前对外发布由发布负责人决定。
