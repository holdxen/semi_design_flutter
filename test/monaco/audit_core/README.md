# audit_core — MON-CORE-19 / MON-CORE-21 审计证据

上游基线：VS Code `bfbf12b35b9`（1.134.0-8734-gbfbf12b35b9）。
本仓：只读审计，**未修改 lib/、tool/porting_audit/、manifest、docs/**；写范围仅本目录。

## 结论速览

| 条目 | 初始审计时 manifest 状态（2026-12-17） | 本审计结论 | 能否转 VERIFIED |

> **2026-12-22 刷新**：wave119 已移植 structuralDiff 语言层（`StructuralDiffs.compute`/`validateStructuralDiff`/`StructuralDiffService`），E5 由 MISSING 改 PARTIAL；分类统计为 1 IMPLEMENTED / 5 PARTIAL / 1 SUBSTITUTE；`_executeStructuralDiffProvider` 命令贡献仍未移植。
|---|---|---|---|
| MON-CORE-19 Additional VS Code editor contributions | UNVERIFIED | 建议 **PARTIAL**（7 个额外贡献：1 IMPLEMENTED / 5 PARTIAL / 1 SUBSTITUTE；2026-12-22 刷新：structuralDiff 语言层 wave119 已移入 PARTIAL） | 否（structuralDiff 命令贡献未移植 + 无上游行为验收测试） |
| MON-CORE-21 Upstream editor test corpus not mapped to a feature | UNVERIFIED | 建议**保持 UNVERIFIED**；分类完成但未写逐项对照测试 | 否（无上游派生测试） |

> **2026-12-21 刷新**：上表状态是初始审计（2026-12-17）时的值；当前 manifest 已将 MON-CORE-19 与 MON-CORE-21 都记为 **PARTIAL**。`CORE21_TEST_CORPUS.json.mapping_snapshot` 记录最新 `common` 映射口径：72 个 common DIRECT 中 **37** 个已映射（files=37 / ported=3586 / skipped=103 / outOfScope=72 / dartTests=3695 / dartSkips=107），**剩余 35**。本目录的 `stats`/`files` 仍为初始审计快照（`AUDIT_CORE_SUMMARY.json.core21.stats` 与之逐字段镜像，受防漂移测试约束）；`core21.remaining_gaps` 与 `generated_at` 已同步为 2026-12-21 刷新值。

## 方法（为什么这些数字可信）

1. **归属枚举**：`src/vs/editor/contrib` 共 60 个顶层目录；用 manifest 64 个 feature 条目的 `source.files` 反查，53 个目录有 feature 归属，**7 个没有**：`editorState`、`message`、`peekView`、`quickAccess`、`structuralDiff`、`symbolIcons`、`zoneWidget`。
2. **范围吻合**：MON-CORE-19 的 `file_index` = 20 个文件（runtime 12 / style 4 / test 4），与本审计枚举的 7 个目录 **20 个文件逐项吻合**（`file_index_matches_additional_dirs=true`）。其 `source` 380 文件是全部 contrib 文件（与 MON-CORE-06/07 共享），不是本条目范围。
3. **逐项状态**：对每个额外贡献读上游源码（记录文件/行数/符号）+ 只读 grep 本仓 `lib/src/monaco` 找等价实现；证据行号写进 JSON。
4. **CORE-21 盘点**：递归枚举 `src/vs/editor/test`，与 MON-CORE-21 `source.files` 的 485 条**集合完全一致**；逐文件按 import/内容判定 kind 与可移植性桶；用 manifest 反向索引确认「是否被其它条目引用」= 0。
5. **既有对照证据**：抓取 Dart 测试注释里引用的上游 test 路径（如 `test/common/model/textModel.test.ts`）+ 同名 snake_case 命中，统计出 23 个文件已有 Dart 侧测试。
6. **防漂移**：本目录 3 个 Dart 测试断言 JSON 非空、统计自洽、引用的 lib 路径存在、上游 checkout 存在时逐文件复核。

## 文件索引

| 文件 | 内容 |
|---|---|
| `CORE19_CONTRIBUTIONS.json` | 60 目录归属表 + 7 项逐条状态、上游文件/行数/符号、Flutter 位置与证据、缺口 |
| `CORE21_TEST_CORPUS.json` | 485 文件逐项：kind/lines/可移植性/理由/impl 目录/manifest owner 候选/Dart 对照测试；按 28 个目录聚合 |
| `AUDIT_CORE_SUMMARY.json` | 两条 CORE 的统计与结论、manifest 内部不一致、**建议 manifest 文案** |
| `core19_contributions_test.dart` | MON-CORE-19 防漂移测试 |
| `core21_test_corpus_test.dart` | MON-CORE-21 防漂移测试 |
| `audit_core_summary_test.dart` | 汇总一致性 + manifest 交叉校验 + lib 路径存在性 |

## MON-CORE-19 逐项结论

| ID | 上游 contrib | 状态 | 规模 | Flutter 位置 | 已确认缺口 |
|---|---|---|---|---|---|
| MON-CORE-19-E1 | `editorState` | PARTIAL | 3 个文件 / 356 行 | `lib/src/monaco/controller/monaco_editor_controller.dart`, `lib/src/monaco/editor_view/drop_into_editor.dart`, `lib/src/monaco/language/language_features.dart` | 无通用 EditorState 快照/validate（Position/Scroll 标志未实现）；无 cancellableOperation context key；无 editor.cancelOperation(Escape) 命令；取消逻辑按调用点复制，非上游集中式实现 |
| MON-CORE-19-E2 | `message` | PARTIAL | 3 个文件 / 342 行 | `lib/src/monaco/controller/read_only_message.dart`, `lib/src/monaco/editor_view/semi_code_editor.dart`, `lib/src/monaco/controller/monaco_editor_controller.dart` | showMessage 只接受 String，不支持 IMarkdownString/链接（上游 openLinkFromMarkdown）；无 content widget 的 positionAffinity=Right 细节（用固定像素偏移近似） |
| MON-CORE-19-E3 | `peekView` | SUBSTITUTE | 2 个文件 / 383 行 | `lib/src/monaco/editor_view/semi_code_editor.dart`, `lib/src/monaco/editor_view/upstream_theme_colors.dart`, `lib/src/monaco/language/navigation.dart` | 无内嵌子编辑器 + 标题/操作栏的 PeekViewWidget；无 exclusive 管理服务；无 inReferenceSearchEditor context key；无 peek resize sash |
| MON-CORE-19-E4 | `quickAccess` | PARTIAL | 5 个文件 / 1178 行 | `lib/src/monaco/controller/goto_line.dart`, `lib/src/monaco/editor_view/semi_code_editor.dart`, `lib/src/monaco/commands/command_catalog.dart` | 无通用 QuickAccessProvider 基座（前缀路由/输入历史/next-prev/持久 storage）；gotoSymbolQuickAccess 的 `@`/`:` 前缀输入框与树形结果以自有 picker 近似；commandsQuickAccess 的 VS Code 命令服务接入不存在 |
| MON-CORE-19-E5 | `structuralDiff` | PARTIAL | 3 个文件 / 881 行 | `lib/src/monaco/language/structural_diff.dart`, `lib/src/monaco/language/language_features.dart`, `lib/monaco_editor.dart` | wave119 补 StructuralDiffs.compute/validateStructuralDiff/StructuralDiffService（41+10 tests）；仍缺 _executeStructuralDiffProvider 命令贡献、MonacoLanguageServiceSet/standalone 注册接线、worker/配置服务 |
| MON-CORE-19-E6 | `symbolIcons` | IMPLEMENTED | 2 个文件 / 199 行 | `lib/src/monaco/editor_view/upstream_theme_colors.dart` | — |
| MON-CORE-19-E7 | `zoneWidget` | PARTIAL | 2 个文件 / 601 行 | `lib/src/monaco/editor_view/view_zones.dart`, `lib/src/monaco/editor_view/monaco_editor_view.dart`, `lib/src/monaco/editor_view/semi_code_editor.dart` | 无 ZoneWidget 基类（frame/arrow/isResizeable sash/overlay widget 定位/keepEditorSelection 的统一实现）；各浮层各自手写定位与样式，易漂移 |

统计：7 项 = IMPLEMENTED 1 / PARTIAL 4 / MISSING 1 / SUBSTITUTE 1；上游共 20 文件 / 3940 行（impl 12 / style 4 / test 4）。

关键证据：
- `symbolIcons`：上游 33 个 `symbolIcon.*` 颜色键与 `lib/src/monaco/editor_view/upstream_theme_colors.dart` **33/33 全匹配**（缺 0、多 0）。
- `peekView`：16 个 `peekView*` 主题色在 Dart 全存在，但 peek 走 `_openDefinitionPicker(forcePicker:true)` / `_openReferencePicker(forcePicker:true)` 列表浮层（`semi_code_editor.dart:1387-1396`），无内嵌子编辑器。
- `message`：`MonacoMessageController`（`read_only_message.dart:33`）+ `messageVisible`（`monaco_editor_controller.dart:1599`）+ `leaveEditorMessage`（:3309）+ 浮层 `_buildMessageOverlay`（`semi_code_editor.dart:12434`，含 live region 播报）；缺口是 IMarkdownString/链接。
- `editorState`：仅按调用点复制取消语义（`monaco_editor_controller.dart:4201` 注释引用 `EditorStateCancellationTokenSource`；`drop_into_editor.dart:1585`）；无 `cancellableOperation` / `editor.cancelOperation`。
- `zoneWidget`：`view_zones.dart`（511 行）1:1 移植 IViewZone 布局；但 marker navigation / message 浮层各自手写，无 ZoneWidget 基类。
- `quickAccess`：goto-line 解析 + 零基开关、quick command/help/outline 均已实现（`goto_line.dart`、`semi_code_editor.dart:5530/5564/5599`），且已有上游派生测试；缺口是无通用 QuickAccessProvider 基座（history/prefix/next-prev）。
- `structuralDiff`：wave119 已补语言层 `lib/src/monaco/language/structural_diff.dart`（`StructuralDiffs.compute`/`validateStructuralDiff`/`StructuralDiffService`，41 条 structural_diff_test + 10 条 cancellation_token_listener_test）；仍缺 `_executeStructuralDiffProvider` 命令贡献与 MonacoLanguageServiceSet/standalone 注册接线。

## MON-CORE-21 统计（2026-12-17 初始审计快照）

485 文件 = 113 `.test.ts` + 22 helper/工具 `.ts` + 114 `__snapshots__`（58 html + 56 snap）+ 235 `node/diffing/fixtures` 语料 + 1 `node/diffing/README.md`。

可移植性桶：**DIRECT 309 / NEEDS_HARNESS 34 / N_A 142**；上游 test/suite 声明数合计 **216** / **1815**（正则近似计数，逐文件清单位于 JSON `suites`/`test_case_count`）。

目录名与当前实现目录不一致时已按当前实现归一（仓库重整）：
`common/modes→common/languages`、`common/controller→common/cursor`、`browser/viewModel→common/viewModel`、`browser/commands→common/commands`、`common/view→common/viewModel`、`model/bracketPairColorizer→model/bracketPairsTextModelPart`、`model/linesTextBuffer→model/pieceTreeTextBuffer`。

- DIRECT（可直接移植）：common 纯逻辑 72 个测试 + node 差分算法 2 个 + 235 个语料文件。
- NEEDS_HARNESS：browser/DOM 33 个 + `fixtures.test.ts` 1 个（需 Flutter widget/fs harness）。
- N_A：114 快照 + 5 GPU + 22 helper + 1 README。
- 映射到 feature/core 条目：**0 / 485**（全部只有 MON-CORE-21 机械持有）。
- 已有 Dart 对照测试的文件：23 个（11 个来自 Dart 测试注释里的显式上游 test 引用，其余 12 个仅按文件名匹配，置信度较低）；其中 235 个差分语料经 `test/monaco/diff/upstream_diff_fixtures_test.dart`（MON-CORE-10）事实上消费但 manifest 未链接。
- 归属缺口：140 个测试文件的 impl 目录（common/core、common/modes、common/viewLayout、browser/gpu、browser/viewModel 等）**没有任何 manifest 条目索引其实现文件**。

### 目录聚合（28 类，统计自 JSON）

| 目录 | 文件 | kind | 可移植性 | 上游用例数 | impl 目录被索引文件 | 候选条目 |
|---|---|---|---|---|---|---|
| `browser` | 4 | helper:3, test:1 | NEEDS_HARNESS:1, N_A:3 | 5 | 127 | MON-CORE-02, MON-CORE-06, MON-CORE-07, MON-CORE-08, MON-CORE-11, MON-CORE-12, MON-CORE-15, MON-F-06, MON-F-13 |
| `browser/commands` | 3 | test:3 | NEEDS_HARNESS:3 | 34 | 0 | — |
| `browser/config` | 4 | helper:1, test:3 | NEEDS_HARNESS:3, N_A:1 | 66 | 7 | MON-CORE-11 |
| `browser/controller` | 9 | helper:2, test:7 | NEEDS_HARNESS:7, N_A:2 | 347 | 22 | MON-CORE-12 |
| `browser/diff` | 1 | helper:1 | N_A:1 | 0 | 26 | MON-CORE-02, MON-CORE-15, MON-F-13 |
| `browser/gpu` | 6 | helper:1, test:5 | N_A:6 | 32 | 0 | — |
| `browser/services` | 2 | test:2 | NEEDS_HARNESS:2 | 27 | 1 | MON-CORE-02 |
| `browser/view` | 8 | test:8 | NEEDS_HARNESS:8 | 51 | 8 | MON-CORE-08, MON-CORE-11 |
| `browser/viewModel` | 4 | helper:1, test:3 | NEEDS_HARNESS:3, N_A:1 | 38 | 12 | MON-CORE-11 |
| `browser/widget` | 6 | test:6 | NEEDS_HARNESS:6 | 55 | 30 | MON-CORE-02, MON-CORE-15, MON-F-06, MON-F-13 |
| `common` | 2 | helper:2 | N_A:2 | 0 | 106 | MON-CORE-03, MON-CORE-04, MON-CORE-05, MON-CORE-08, MON-CORE-09, MON-CORE-10, MON-CORE-11, MON-CORE-13, MON-CORE-16 |
| `common/controller` | 1 | test:1 | DIRECT:1 | 2 | 0 | — |
| `common/core` | 12 | helper:2, test:10 | DIRECT:10, N_A:2 | 51 | 0 | — |
| `common/diff` | 1 | test:1 | DIRECT:1 | 49 | 17 | MON-CORE-10 |
| `common/languages` | 1 | test:1 | DIRECT:1 | 13 | 25 | MON-CORE-09 |
| `common/model` | 19 | helper:1, test:18 | DIRECT:18, N_A:1 | 364 | 43 | MON-CORE-03, MON-CORE-04 |
| `common/model/bracketPairColorizer` | 8 | test:8 | DIRECT:8 | 32 | 14 | MON-CORE-03 |
| `common/model/linesTextBuffer` | 2 | test:2 | DIRECT:2 | 41 | 4 | MON-CORE-03, MON-CORE-04 |
| `common/model/pieceTreeTextBuffer` | 1 | test:1 | DIRECT:1 | 87 | 4 | MON-CORE-03, MON-CORE-04 |
| `common/modes` | 5 | helper:1, test:4 | DIRECT:4, N_A:1 | 43 | 25 | MON-CORE-09 |
| `common/modes/supports` | 9 | helper:4, test:5 | DIRECT:5, N_A:4 | 49 | 9 | MON-CORE-09 |
| `common/services` | 14 | helper:3, test:11 | DIRECT:11, N_A:3 | 130 | 1 | MON-CORE-03, MON-CORE-16 |
| `common/view` | 1 | test:1 | DIRECT:1 | 3 | 12 | MON-CORE-11 |
| `common/viewLayout` | 4 | test:4 | DIRECT:4 | 155 | 0 | — |
| `common/viewLayout/__snapshots__` | 114 | snapshot:114 | N_A:114 | 0 | 0 | — |
| `common/viewModel` | 5 | test:5 | DIRECT:5 | 129 | 12 | MON-CORE-11 |
| `node/diffing` | 4 | doc:1, test:3 | DIRECT:2, NEEDS_HARNESS:1, N_A:1 | 12 | 17 | MON-CORE-10 |
| `node/diffing/fixtures` | 235 | fixture:235 | DIRECT:235 | 0 | 17 | MON-CORE-10 |

## 剩余缺口

1. **structuralDiff 命令贡献未移植**——wave119 已补语言层（PARTIAL），仍缺 `_executeStructuralDiffProvider` 命令贡献与 MonacoLanguageServiceSet/standalone 注册接线。
2. **peekView 无 PeekViewWidget**——peek 行为以列表 picker 替代，内嵌子编辑器/标题栏/操作栏/exclusive 管理/inReferenceSearchEditor 均缺失。
3. **editorState 无集中取消基座**——`cancellableOperation`、`editor.cancelOperation`(Escape) 缺失，取消逻辑按调用点复制。
4. **zoneWidget 无复用基类**——浮层定位/箭头/标题栏各自手写，已出现样式漂移。
5. **message 不支持 markdown/链接**。
6. **quickAccess 无通用 provider 基座**（history/prefix/next-prev/persist storage）。
7. **CORE-21 未写逐项对照测试**：72 个可直译 common 测试、33 个 browser 测试（需 harness）、N_A 项需确认。（2026-12-21 刷新：common 已映射 37/72、剩余 35；browser 33 个 NEEDS_HARNESS + 1 fixtures harness；完整口径见 `mapping_snapshot` / `remaining_gaps`。）
8. **manifest 计数不一致**：MON-CORE-21 `source.file_count=485` vs `file_index.files=267`；建议 lead 修正。

## 建议 manifest 文案（供 lead 更新，本审计未改 manifest）

见 `AUDIT_CORE_SUMMARY.json` 的 `recommended_manifest_text`。要点：

- MON-CORE-19 → `status: PARTIAL`，补 `MON-CORE-19-D2/D3`，`open_issues` 改为 structuralDiff/peekView/editorState/zoneWidget 四项，evidence 指向本目录 JSON。
- MON-CORE-21 → **保持 UNVERIFIED**，`differences` 更新为「485 文件已分类 + 23 个已有对照（11 显式引用 + 12 同名匹配）+ 0 个映射」，`open_issues` 收窄为「72 common 直译 / 33 browser harness / N_A 确认 / file_index 修正」，evidence 指向本目录 JSON。
- 注意：两条都**不满足 VERIFIED**；不要把 MON-CORE-21 升级为 PARTIAL（它没有产品行为，分类完成不等于行为验证）。

## 复现

```bash
flutter test test/monaco/audit_core
dart analyze test/monaco/audit_core
```

测试在检测到本地 VS Code checkout（`/Users/zhouguiqing/Documents/Code/Html/vscode`）时会逐文件复核上游路径与行数；checkout 不存在时跳过上游复核（不影响 JSON/统计一致性断言）。
