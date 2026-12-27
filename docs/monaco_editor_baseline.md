# Monaco Editor — M0 基线记录（2026-12-16 快照；当前状态见文首）

> **当前状态（2026-12-27，wave160 后；验证记录）**：`flutter test test/monaco` =
> **23068 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave160.log`）；
> options 注册表 **190 spec = 180 editor（82 implemented / 17 partial / 81 explicitException）
> + 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 88 implemented / 19 partial / 83 explicitException**；
> 独立审计 **86 条（84 行为项 + 2 support 库存项）：29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE /
> 2 NOT_APPLICABLE / 0 MISSING / 0 UNVERIFIED**（`PORTING_MONACO_MANIFEST.json` /
> `docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry **36 verified / 42 partial /
> 0 open**（`tool/monaco_parity/gaps_report.py`）。
>
> 本文其余测试计数、analyze 计数与性能数字均为 **M0/M1/M9 的 2026-12-16 历史快照**（标题已标注），
> 不代表当前数字；当前能力/残余以 `docs/monaco_parity/status.md`、`docs/monaco_parity/phase2_backlog.md`、
> `docs/monaco_upstream_remaining_diff.md` 与独立审计为准。

## 环境

- 工作区：`semi_design_flutter`
- Flutter 3.47.7（stable，framework `abaf9c5237`），Dart 3.13.5
- 机器：macOS arm64，10 核
- 上游源码：VS Code 1.148.0 @ `bfbf12b35b9`，monaco-editor 0.57.0 @ `85549d055d7`

## 现有测试与静态检查基线（M0，2026-12-16 快照）

| 命令 | 结果 |
|---|---|
| `flutter test test/monaco` | **746 passed，118 skipped，0 failed**（约 10s） |
| `flutter analyze lib/src/monaco test/monaco` | **0 errors，0 warnings，82 infos** |
| `flutter test benchmark/monaco_benchmark_test.dart` | 2 个基准测试通过 |

> 118 个 skipped 主要来自 `textmate/` 的 86 例回放语料：语料文件不在仓库内时按设计跳过，
> 不是回归。后续改动这些测试时必须保持"缺语料跳过、有语料全过"的语义。

## 性能基线（debug/JIT，100,000 行生成文档）

运行：`flutter test benchmark/monaco_benchmark_test.dart --reporter expanded`

| 指标 | 中位数 |
|---|---:|
| `Document.create`（100k 行） | 10.02 ms |
| `Document.applyEdits`（单行插入，无 ViewModel） | 0.07 ms |
| `ViewModel` 构造（100k 行，恒等投影） | 19.91 ms |
| 单行编辑触发 eager `ViewModel` 重建 | **47.09 ms** |

结论：

- 模型层编辑很快，**瓶颈在 ViewModel 全量重建**：一次按键约 47ms，已经超过 60fps 的 16.7ms 预算。
  M1 的增量 ViewModel 是编辑能力的前置条件，不是可选项。
- 初始阈值（M1 完成时按同一基准复测）：单行编辑 + ViewModel 增量失效应显著低于 5ms；
  `Document.applyEdits` 不应退化到 1ms 以上。具体数字在 M1 实现后按差异修订。
- 本基准是 debug JIT 结果，仅用于相对回归；发布性能在 profile/release 下另测。

## 源码对拍清单

已生成 `docs/monaco_parity/`（由 `tool/monaco_parity/extract.py` 从本地源码提取）：

| 清单 | 数量 |
|---|---:|
| `EditorOptions` 选项 | 180 |
| `editor.*` / `cursorMove*` 命令 ID | 126 |
| 注册的编辑器 action | 102 |
| contrib 模块 | 60 |
| view parts | 25 |
| 语言 provider 注册方法 | 27 |
| standalone 导出 | 38 |
| 非测试编辑器源码 | 675 文件 / 204,306 行 |

手工维护的支持状态见 `docs/monaco_parity/status.md`。

## IME 可行性验证（M0 spike）

`test/monaco/editor_view/ime_spike_test.dart` 已实现最小 `TextInputClient` 试验：

- 焦点 → `TextInput.attach` → `show`，失焦 → `close` 的连接生命周期；
- `TextEditingValue` 的 composing 区间（`'ni'`）被接收并保存，随后提交（`'你'`）后
  composing 清空；
- Widget 测试全部通过。

**尚未验证**：真实 macOS/Web/Windows/Linux 输入法下的拼音候选、组合中途取消、Web 与桌面平台的
TextInput 差异。这部分必须在 M2 开始前用真实 `flutter run` 手测并记录，不能仅凭测试绑定的假 IME
下结论。试验代码不是最终 bridge，M2 会以"编辑值 ↔ 文档 diff"的正规实现替换。

## 下一步

继续 M1 剩余项（见 `docs/monaco_parity/status.md`）。

## M1 中途复测（2026-12-16 快照，增量 identity 路径落地后）

同一 benchmark 文件、同一环境，在 `ViewModel` 加入 identity 投影的增量更新后复测：

| 指标 | M0 基线 | M1 中途 | 变化 |
|---|---:|---:|---:|
| `Document.create`（100k 行） | 10.02 ms | 10.55 ms | 持平（噪声） |
| `Document.applyEdits`（单行插入） | 0.07 ms | 0.09 ms | 持平（噪声） |
| `ViewModel` 构造（100k 行） | 19.91 ms | 17.92 ms | 持平（噪声） |
| 单行编辑触发 `ViewModel` 更新 | **47.09 ms**（全量重建） | **0.13 ms**（增量） | 约 360× |

增量路径的边界（重要，避免误读）：

- 只在**无折叠、无折行、事件只有一个 change** 时走 identity 增量；行内编辑、换行插入/删除、
  undo/redo 都已对比过"与全量重建结果一致"（`view_model_incremental_test.dart`）。
- 有折叠、有折行或多 change 的事件仍然全量重建；M6 之前要把这些情况也做成增量，否则大文件在
  折行/折叠状态下输入仍会回到 47ms 量级。
- 当前 `ViewModel` 的 100k 行构造仍约 18ms，打开大文件时一次性成本可接受；后续可再优化。

测试基线更新（加入 cursor/controller/incremental 测试后）：

- `flutter test test/monaco`：**995 passed，118 skipped，0 failed**（加入 custom command readOnly 测试后）。
- `flutter analyze lib/src/monaco test/monaco`：**0 errors，0 warnings，82 infos**（tests 中 3 个未使用 import 已清理）。

## Benchmark 阈值（M11 加入）

`benchmark/monaco_benchmark_test.dart` 现在对 100k 行结果做宽松断言：

- `document_create_100k` < 1000 ms
- `document_edit_100k` < 100 ms
- `view_model_rebuild_after_edit_100k` < 5 ms（保护 identity 增量路径；全量重建会显著超过）
- `view_model_build_100k` < 3000 ms

本地近期结果：create ~10 ms、edit ~0.09 ms、identity 更新 ~0.15 ms、build ~18 ms。

## M9 复测（2026-12-16 快照，发布候选 0.1.0）

环境同上（macOS arm64，Flutter stable，debug/JIT）。

### 全量验证

| 命令 | 结果 |
|---|---|
| `flutter test`（全仓） | **4484 passed / 118 skipped / 0 failed**（约 65s） |
| `flutter test test/monaco` | **1123 passed / 118 skipped / 0 failed** |
| `flutter analyze lib/src/monaco test/monaco` | **0 errors / 0 warnings**（158 infos，均为历史风格 info） |
| `bash tool/monaco_ci.sh` | exit 0（test / options report / analyze / benchmark / example analyze / gaps） |
| `flutter test tool/monaco_parity/options_report.dart` | 180/180 keys，默认值 0 diff（82 implemented / 17 partial / 81 explicit exceptions；另有 7 个模型/派生 spec：4 implemented / 1 partial / 2 explicit exceptions、2 个 standalone spec：1 implemented / 1 partial / 0 exceptions 与 1 个 config-schema spec：1 implemented / 0 partial / 0 exceptions（wave154 `stablePeek`），合计 190 spec：88 / 19 / 83。计数按 2026-12-25 当前注册表同步；本表其余数字仍为 2026-12-16 M9 基线快照） |
| `python3 tool/monaco_parity/check_drift.py` | VS Code `bfbf12b35b9` / monaco-editor `85549d055d7` 均 OK |
| `python3 tool/monaco_parity/gaps_report.py` | 78 verified / 0 open / P0 0（2026-12-16 快照；当前为 36 verified / 42 partial / 0 open，见文首） |

### 模型基准（`benchmark/monaco_benchmark_test.dart`，100k 行）

| 指标 | M0 基线 | M9 复测 |
|---|---:|---:|
| `Document.create` | 10.02 ms | 10.53 ms |
| `Document.applyEdits`（单行） | 0.07 ms | 0.07 ms |
| 单行编辑后 ViewModel 更新（identity 增量） | 47.09 ms（全量） | 0.17 ms |
| `ViewModel` 构造（100k 行） | 19.91 ms | 17.63 ms |

### 交互基准（`benchmark/monaco_interaction_benchmark_test.dart`，100k 行/debug JIT）

| 指标 | 中位数 | 阈值 |
|---|---:|---:|
| `find_100k_match`（首次查找 `value99997`） | 21.03 ms | < 1000 ms |
| `suggest_service_1000_items`（服务层返回 1000 项） | 0.09 ms | < 100 ms |
| `scroll_window_100k`（行窗口计算 40 次） | < 0.001 ms | < 5 ms |
| `theme_switch`（内置主题切换 100 次） | < 0.001 ms | < 10 ms |
| `input_apply_100k`（100k 文档整串输入路径） | 33.19 ms | < 500 ms |

说明与门槛判读：

- `input_apply_100k` 走 `TextInput` 提供的整串文本 → 最小 diff → 文档/ViewModel 更新；33ms 主要来自 100k 字符串拷贝与 diff，**超出 60fps 单帧预算**。这是 debug/JIT 结果；profile/release 下未测。若对 100k 大文件逐键延迟有硬要求，后续应改为增量输入变更或平台增量编辑，不应视作已达标。
- `find_100k_match` 为首次全文档正则/字面搜索（约 21ms），可接受但打字触发 `findOnType` 时会产生同量级开销。
- `suggest_service_1000_items` 只测 provider/service 调用，不包含编辑器的过滤/排序/布局；`scroll_window_100k` 为纯窗口计算，不含绘制。
- 真实设备（macOS/Windows/Linux/Web/Android/iOS）矩阵与 IME 手测**未执行**：当前环境无可用真机/浏览器人工输入条件；相关清单见 `docs/monaco_editor_ime_checklist.md`，发布前需要人工签字，不能以 widget 测试替代。
