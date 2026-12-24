# Monaco 对拍状态

> **审计警示（2026-12-16 范围决定；计数 2026-12-24 复核）：** 本页是里程碑自评，**不是独立移植审计结论**。
> 独立的阶段 1 审计见仓库根目录 `PORTING_AUDIT.md` 与
> `PORTING_MONACO_MANIFEST.json` / `docs/porting_audit/monaco_summary.md`：Monaco 专项 86 条（84 行为项 + 2 support 库存项）中
> **29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE / 0 MISSING / 0 UNVERIFIED / 0 STUB / 0 BLOCKED**
> （84 条行为项为 52 PARTIAL；support 两项 `MON-SUP-01/02` 已由初始 UNVERIFIED 转为 PARTIAL，计入 54 PARTIAL）；已有 find 38、options 20、keybindings 20、diff 15、
> tokenization 15 场景及 caret/line/wordPart 等 Upstream 行为测试，但多数条目仍以回归测试为主。
> 下文的“完成”不得再用于对外声明完整移植。
> 2026-12-16 用户确认：不要求 JS API 形状兼容；功能/行为等价仍是验收要求。

> 最后更新：2026-12-24（wave148 文档同步：选项 189 spec = 87/19/83（minimap/stickyScroll 仍 partial）、`test/monaco` 21338 passed / 137 skipped（wave148 全量日志 `docs/porting_audit/runs/2026-12-24-monaco-tests-after-wave148.log`）、审计 86 条 29/54/1/2、旧 gaps 78 条 36/42；M0–M7 完成、M8 部分仍为 2026-12-16 自评；自动清单见 `options.md`/`commands.md`/`contribs.md`/`view_parts.md`/`providers.md`/`standalone_api.md`）。
> 剩余差异见 `docs/monaco_upstream_remaining_diff.md`（2026-12-16 复核，95 条 + 3 条低置信项）与 `docs/monaco_parity/phase2_backlog.md`（逐条 WP / 状态 / 证据）；旧 backlog 见 `docs/monaco_parity/gaps.md`（78 条，当前 **36 verified / 42 partial / 0 in_progress / 0 open**，另有 2 条在本轮输入修正后复核关闭）。
> 上游基线：VS Code `bfbf12b35b9`（1.148.0）/ monaco-editor `85549d05`（0.57.0）。

## 里程碑

| 里程碑 | 状态 | 证据 |
|---|---|---|
| M0 基线/清单/参考快照 | 完成 | `reference/`、`tool/monaco_parity/`、baseline 测试 |
| M1 主题与默认外观 | 完成 | G-1.x verified；`reference_defaults_test`、主题测试 |
| M2 完整主题系统 | 完成 | 4 主题、431 色表、`MonacoThemes.defineTheme/setTheme` |
| M3 几何/字体/滚动 | 完成 | 字宽/行高/gutter/滚动条/minimap/缩进参考线/wrap/rulers/zoom |
| M4 编辑行为 | 完成 | 自动闭合/缩进、多光标、剪贴板、IME preedit、snippet、注释/行操作 |
| M5 命令/键位/上下文 | 完成 | KeyChord、默认核心键位、列选、Alt+点击、when 上下文与只读 |
| M6 鼠标/滚动/触摸/焦点 | 完成 | 触摸滚动、按下即定位、拖放、边缘自动滚动、滚轮、minimap、ruler、滚动通知 |
| M7 浮层/语言 UI | 完成 | Find、Suggest、Picker、Code Action/Rename、Hover/Signature、InlineCompletion、Diff、折叠/颜色/链接、a11y、InlayHint/CodeLens（含 §8 例外） |
| M8 选项与公开 API | 部分 | 注册表 189 spec（180 editor：82 implemented / 17 partial / 81 explicit exceptions；7 model：4 / 1 / 2；2 standalone：1 / 1 / 0；合计 87 / 19 / 83）、值域/zoom/tabSize、readOnly/aria、standalone facade 38 导出、options 0 diff、API smoke；待：G-7.2/7.5 与 Phase 2 WP7（O1–O12）收尾 |
| M9 回归/性能/发布 | 部分 | 全量测试/CI/benchmark/options 0 diff/漂移检查/发布材料已完成；真实设备矩阵与 IME 手测未执行（人工项） |

## 能力状态（按实际代码）

| 领域 | 状态 | 说明 / 已知例外 |
|---|---|---|
| 文本模型/piece tree/undo | 已支持 | 最小 diff、undo 分组/恢复选区 |
| 多光标/列选/smart select | 部分 | Alt/Ctrl 修饰键可配；列选按 model column（像素列/view 行语义待对齐，M2）；触摸长按/手柄未实现 |
| 输入桥/IME/clipboard | 部分 | 单光标 IME preedit 暂存；多光标 composition 即时分发；真实设备矩阵未跑 |
| 命令/键位/context key | 部分 | 核心键位/KeyChord/when 完整子集；379 条全量快照与 F1/F5 等留待后续校准；部分快捷键仍硬编码、extraKeybindings 无法覆盖默认（K3/K4） |
| 编辑行为 | 部分 | 自动闭合/缩进/overtype/surround、注释、行/词操作、snippet（子集）；E1 已修，E2–E15 并行收尾（引号保护、缩进规则、grapheme、命令末尾 undo stop 等见 backlog）；拖放指示缺失（M6） |
| 查找/替换 | 部分 | 419 宽/替换折叠/Ctrl+H、Alt+Enter 全选、Enter/全部替换、多选区范围、独立历史、无结果红色；find 选项/历史下拉缺口（U1）、选项快捷键未做 |
| Suggest | 部分 | 虚拟列表/上下翻转/详情侧栏/range/commit/filterText/Enter 策略/触发字符；过滤仍是前缀匹配非 fuzzy（U2）；部分 suggest.* 选项为显式例外 |
| Hover/Signature | 部分 | hover 多 provider/翻转/延迟关闭；SignatureHelp 不可交互（U9）；hover Markdown 仅行内格式、诊断/range 未接（U3） |
| Picker/Code Action/Rename | 部分 | 单结果直达/过滤/空态/分组/disabled/preferred/command；Rename 固定顶部、无预览/按钮（U4）；Quick Pick 非 fuzzy（U5）；无 peek |
| 浮层可访问性 | 部分 | 按钮/菜单/行语义与焦点环、输入框 focusBorder；列表 Tab 逐项焦点未做 |
| InlayHint | 已支持（有例外） | 注入行文本占位/列映射/主题色；折行续行不注入 |
| CodeLens | 已支持（有例外） | resolveCodeLens；顶部 lens 条展示，未实现按行 view zone |
| 文档颜色/链接 | 部分 | 色块+下划线、链接 tooltip/悬停高亮；取色器为 §8 例外 |
| InlineCompletion | 部分 | range/filterText/部分接受；多候选循环（Alt+]/Alt+[，`inline_suggest_cycle_test.dart`）与 showToolbar 提示工具栏（always/onHover/never、Accept/Accept Word/Accept Line、更多操作下拉与 blur gating，`inline_completions_hints_wiring_test.dart` 19）已接线；仍未接 provider warning/commands 与 `isVisible` 过滤，无 NES inline-edit/`showCollapsed`，ghost text 不参与折行/行高（U10）；IME 组合输入未单独覆盖 |
| Diff | 部分 | 只读 SemiDiffEditor 完整；可编辑 diff 组件已按维护者决定移除（上游无对应组件，上游用 `readOnly`/`originalEditable` 选项）；此后只维护 SemiDiffEditor |
| 折叠/括号 | 部分 | gutter 折叠控件、宿主 `foldingRegions`；无内置折叠 provider；括号匹配高亮/彩虹着色 |
| 选项体系 | 部分 | 180 editor key：82 implemented、17 partial、81 explicit exceptions；另 7 model key：4 implemented、1 partial、2 exceptions；2 standalone key：1 implemented、1 partial、0 exceptions；合计 189 spec：87 / 19 / 83；generator 已产出 standalone specs（`build_options_reference.py`）；窄化实现与剩余差距在 `options_matrix.md` 标注（复核 O5） |
| 公开 API / standalone | 部分 | barrel、controller、widgets、语言服务、38 导出 facade、API smoke；facade 与 widget/controller 连通性、Editor/Model 命令式 API 缺口（O1–O3）；`createWebWorker`/`colorizeElement` 显式 UnsupportedError |

## 已知限制与 §8 例外

- 颜色取色器未实现（仅色块/下划线）；折叠区域由宿主 `foldingRegions` 提供。
- CodeLens 以顶部 lens 条展示，不实现按行 `CodeLensViewZone`；InlayHint 折行续行不注入。
- 触摸长按/选区手柄未实现（pen 按鼠标选择，原“pen 选字未实现”已过时）；真实设备 IME 矩阵未执行。
- 默认键位仅核心子集，未与 379 条快照做全量 diff；F1/F5 等占位键位待补。
- 83 个选项为显式例外（189 = 180 editor + 7 model + 2 standalone；87 implemented / 19 partial / 83 explicitException），不静默忽略；可通过 `extraOptions` 存取并在 `optionValue`/矩阵中查看。逐条残余与验收证据见 `phase2_backlog.md`。
