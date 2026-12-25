# Monaco 上游差异抹平计划（Phase 2 / M10–M17）

> **已被取代（2026-12-16）：** 当前计划见根目录 `MONACO_GAP_CLOSURE_PLAN.md`。
> 本页的差异数、API 形状目标与完成口径均不是当前审计结论；用户已确认不要求 JS API 形状兼容。

> 编制日期：2026-12-16
> 依据：`docs/monaco_upstream_remaining_diff.md`（95 条剩余差异：P0 2 / P1 40 / P2 53，另有若干低置信项待实机确认）、`docs/monaco_parity/gaps.md`、`docs/monaco_parity/status.md`、`docs/monaco_upstream_parity_plan.md`
> 上游基线冻结：VS Code **1.148.0 @ `bfbf12b35b9`**，Monaco Editor **0.57.0 @ `85549d05`**
> 起始代码：HEAD `df741e8dd`
> 估算口径：1 名熟悉本模块的工程师，含单测/对拍测试，单位人日，范围约 ±25%。

## 实施进度

> **口径说明（2026-12-25 复核）：** 本节及全文的“本轮验证/完成”与 1123/1221 passed 等计数均为 **2026-12-16 起的历史执行快照**，不是当前计数。当前验证（2026-12-25，wave154 后）：`flutter test test/monaco` **22012 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-25-monaco-tests-after-wave154.log`）；选项注册表 **190 spec = 180 editor（82/17/81）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 88/19/83**；独立审计 **86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE**；旧 78 条 gap registry **36 verified / 42 partial / 0 open**。当前计划与状态见 `MONACO_GAP_CLOSURE_PLAN.md`、`docs/monaco_parity/status.md`。

- **M10 / WP0 初始基线完成（2026-12-16 快照）**：旧 gaps 78 项重新核对为 34 verified / 44 partial；新增 98 行 phase2 backlog（95 个有优先级差异 + 3 个低置信实机项）；确认 Flutter SDK 可运行，Phase 1 `test/monaco` 基线为 1123 passed / 118 skipped（2026-12-16 快照）。
- **M11 首批（2026-12-16）**：修复 C1 深层括号透明色、E1 自动闭合保护、E2–E12/E15 输入语义主路径；主题按 Monaco 0.57 standalone token rules 重设；新增 Monaco token 主题生成器、空白字符主题色、minimap 长文档滚动窗口/居中点击/拖动、sticky scroll 点击、suggest fuzzy 与组件主题色。
- **本轮追加**：关闭 G-3.2/G-3.3 两项 P0 残余；补上 Escape selection/cursor 命令；完成 shaped pointer hit testing（比例/CJK/emoji、wrap、inlay）；Hover Markdown 支持代码围栏、标题、引用、列表和可见链接 URL；连接 standalone facade 的全局命令、动态 keybindings、markers 与 model language；snippet 解析/会话扩展到嵌套 placeholder、choices、mirrors、variables 和 insertSnippet 命令；完成 block cursor 反色字形、gutter 当前行背景/边框、格式化快捷键与中键列选。
- **本轮验证（2026-12-16 快照）**：`tool/monaco_ci.sh` exit 0；`flutter test test/monaco` 1221 passed / 118 skipped；`flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco` 0 errors / 0 warnings / 159 infos；`check_drift.py` 通过，选项参考报告 0 diff。旧 gaps 当时为 36 verified / 42 partial / 0 open；O5 的 15 个窄化选项仍按 `partial` 计数，L10/L11/K5/M9 已补行为测试，snippet transform、API、view zone、Hover 定位/marker 交互、触摸手柄等仍未完成。

---

## 0. 目标与完成定义

目标：把 Phase 1 之后仍存在的 95 条外观/行为差异逐条关闭，或者明确、逐条地批准为永久例外；让"默认打开编辑器所见"和"按 Monaco 0.57 使用的行为"与上游一致。

**完成定义（任一条目必须落入下列之一才算关闭）**

1. **已修复**：代码改动 + 一个能在修复前失败、修复后通过的测试（行为测试、对拍快照或截图 golden）。只加默认值测试不算。
2. **已批准例外**：写入 `status.md` / 计划 §例外清单，写明原因、用户可见后果、影响范围和后续条件；由维护者确认。不得静默保留。

**全局验收门槛**

- `lib/src/monaco` 中不再出现"注释说已对齐、实现只做一半"的 `verified`；`gaps.md` 按复核报告 §8 重新标级（部分完成 / 未完成 / 例外），`options_matrix.md` 把 `implemented` 拆成"默认值/存取"与"行为接入"两列。
- `flutter test` 全绿，`flutter analyze` 0 error/0 warning；`tool/monaco_ci.sh` exit 0；`options_report.dart` 0 diff；`check_drift.py` 通过。
- 新增/更新的主题、几何、浮层外观有截图 golden；关键交互有行为测试；真机 IME 清单逐项签收。
- 文档同步：`monaco_editor_api.md`、`status.md`、`gaps.md`、`options_matrix.md`、CHANGELOG/迁移指南。

**永久例外（本期不做，需重新确认范围）**

- 浏览器 DOM/CSS 内部结构、无障碍树实现方式、子像素字体光栅化差异；
- VS Code workbench 专属能力（命令面板 F1、扩展宿主、任务/调试、设置 UI 等）——不属于 Monaco 编辑器；键位基准必须相应只取 Monaco 0.57 编辑器命令；
- 操作系统原生 IME 候选窗 UI、系统触控板手势底层；
- `createWebWorker`、`colorizeElement` 这类 DOM/Worker 专属 API；
- 性能与上游逐毫秒对齐（单独立项）。

---

## 1. 策略

1. **先建立可信基线，再动手**。95 条里约 10 条是低置信/需实机项，另有几条依赖"上游到底怎么表现"（token 颜色、editor-only 键位、浮层几何）。先补一个**真实 Monaco 0.57 浏览器参考采集**（无头 Chromium 跑 monaco-editor-core），把"静态猜"换成"实测值"，避免像 G-1.1 那样再次把 Monaco token 名误当 TextMate scope。
2. **先止血，再架构**。P0 与"会产生错误文本/错误撤销"的项先单独修（改动小、不依赖架构）；键位硬编码、API 不连通这类需要先改架构。
3. **按共享设施合并工作包**，避免逐条打补丁：
   - 命令/上下文/键位统一（K1–K13、O1、U1/U4/U5/U6 的入口都依赖它）；
   - 布局引擎（命中测试、折行、tab/空白、view zone 一起改）；
   - 主题键解析层（所有浮层/派生色/扩展 widget 统一走主题表，禁止 `fg.withAlpha` 兜底）。
4. **每个工作包都有对拍证据**：能从参考 JSON 断言的值不写死；视觉项用固定字体 + 固定 DPR 的 golden；交互项写"输入序列 → 期望状态"测试。
5. **先把测试谎言拆掉**：`options_registry_test` 只证明默认值；本次每个"行为接入"必须在 `options_behavior_test` 或对拍套件里有真实断言。

---

## 2. 现状基线

- 代码：`lib/src/monaco`，约 3.1 万行（`semi_code_editor.dart` 6105 行、`monaco_editor_controller.dart` 3402 行、`monaco_editor_view.dart` 2386 行是主要改动面）。
- 现有测试：`test/monaco`（2026-12-16 快照：1123 passed / 118 skipped；本次未重跑）、`benchmark/monaco_interaction_benchmark_test.dart`、`tool/monaco_parity/`。
- 剩余差异分布（详见复核报告）：

| 域 | ID 前缀 | 合计 | P0 | P1 | P2 |
|---|---|---:|---:|---:|---:|
| 主题与颜色 | C1–C12 | 12 | 1 | 4 | 7 |
| 字体/几何/布局 | L1–L14 | 14 | 0 | 4 | 10 |
| 输入与编辑 | E1–E15 | 15 | 1 | 6 | 8 |
| 键位/命令/上下文 | K1–K13 | 13 | 0 | 6 | 7 |
| 鼠标/滚动/焦点 | M1–M13 | 13 | 0 | 4 | 9 |
| 浮层与语言 UI | U1–U16 | 16 | 0 | 11 | 5 |
| 选项/API/文档 | O1–O12 | 12 | 0 | 5 | 7 |
| **合计** | | **95** | **2** | **40** | **53** |

- 旧 78 条中约 44 条只算部分修复（复核报告 §8），是全量回归的验收清单。

---

## 3. 需要先拍板的决策

| # | 决策 | 选项 | 建议 | 对计划的影响 |
|---|---|---|---|---|
| D1 | 内置 `vs` / `vs-dark` 的 token 颜色基准 | A. 以 Monaco 0.57 浏览器实测为准（含其 standalone `themes.ts` 规则在 TextMate 语法上的实际效果）；B. 保留 VS Code `light_vs`/`dark_vs`，并把 Monaco 主题作为可选 | **A**；VS Code 主题可作为命名主题保留 | 决定 WP1 工作量 ±1 人日；影响所有用户的默认代码配色 |
| D2 | 默认键位基准 | A. Monaco 0.57 standalone 实际注册的 editor 命令集合；B. VS Code workbench 全量 | **A**（workbench 命令不应进库） | 决定键位对拍快照生成方式与"缺失条数"口径 |
| D3 | 可变行高 / view zone | A. 实现（CodeLens、InlayHint 折行、Diff spacer、装饰行高都依赖它）；B. 维持固定行高 + 顶部 CodeLens 条 | **A** | 约 +5 人日，但 U7/U11 相关缺口依赖它 |
| D4 | Minimap | A. 完整字符 minimap（scale/maxColumn/renderCharacters/folding/高亮/拖动滑块/点击居中）；B. 保留轻量级，只修长文档 bug 与交互 | **A** | A 约 4 人日，B 约 1.5 人日 |
| D5 | Snippet | A. 完整（choices/mirrors/变量/transform/insertSnippet）；B. 保持子集并正式列为例外 | **A** | 约 +3 人日 |
| D6 | 公开 API 范围 | A. 按 `monaco.d.ts` 的独立编辑器常用面实现（IStandaloneCodeEditor/ITextModel/语言注册/主题/命令/键位/事件）；B. 只做 widget + controller，把差异列为例外 | **A**（否则 facade 形同虚设） | 约 7 人日；B 可省 7 人日但 Monaco 心智不可用 |
| D7 | Hover Markdown | A. 引入成熟 block parser（如 Markdown→widget）并复用现有高亮器渲染代码块；B. 自研最小 block parser；C. 保持行内格式 | **A/B 择一，不做 C** | 约 2 人日 |
| D8 | 浮层 UI 语言 | A. 英文默认（对齐 Monaco 0.57）；B. 跟随宿主 locale，默认中文 | **A** | 文案统一，约 0.5 人日 |
| D9 | 触摸长按/选区手柄 | A. 做（若移动端是目标平台）；B. 正式列为例外 | 若移动端是一等公民选 **A** | 约 +2 人日 |
| D10 | 真机 IME 验收 | 是否提供设备/人工窗口 | 必须安排，否则 E16/M14/K14 无法关闭 | 影响发布门槛 |

未拍板前，工作包按**建议选项**估算。

---

## 4. 工作包

### WP0 基线、参考采集与计分板（3 人日）

覆盖：全量低置信项确认、文档口径修正、测试基建。

- 建立 `docs/monaco_parity/reference/runtime/`：用无头 Chromium 跑 Monaco 0.57 采集
  - TextMate 示例片段在 vs / vs-dark / hc-black / hc-light 下的逐 token 颜色、字体样式；
  - **editor-only 默认键位**（按命令 ID + 平台 + when 条件）与命令清单；
  - 浮层几何（find/suggest/hover/parameterHints）非活动/活动两种尺寸与位置；
  - 光标/选区/当前行的逐像素几何（在固定字体、固定 DPR 下）。
- 把 95 条差异转成 `docs/monaco_parity/phase2_backlog.md`（机器可解析表格：ID、级别、类型、WP、状态、测试、证据），不要覆盖旧 `gaps.md`；同时按复核报告 §8 把旧 `gaps.md` 中 44 条改为"部分完成"并在 note 写明残余。
- 修正 `options_matrix.md`：状态拆成 `default-only` / `partial` / `implemented`，新增"行为断言测试"列；`scrollbar`、`bracketPairGuides`、`minimap` 等先标 `partial`。
- 搭建外观 golden 基建：随仓库固定测试字体与 DPR，`test/monaco/golden/` 目录 + 生成/比对脚本（至少覆盖 4 主题 × 3 类浮层 × 2 种折行/折叠状态）。
- 把 E16/K14/M14 等低置信项写成实机检查清单，逐条给结论。

验收：参考 JSON 入库并有生成脚本；backlog 覆盖 95 条；golden 框架能在一个已知差异（如当前括号第 4 层透明）上报红。

### WP1 主题与颜色（6 人日）— C1–C12

- C1：`bracketPalette` 过滤透明色并回退三色调色板（0.2 人日，先做）。
- C2：按 D1 对齐 token 颜色；若 D1=A，需要把 Monaco standalone 规则在 TextMate 语法上的实际匹配结果固化进主题/规则，而不是照抄 VS Code 主题文件。
- C3：语义 token 改为只改前景 + fontStyle（移除 `EditorDecoration.underline`），支持 tokenModifiers 选择器与 bold/italic。
- C4：浮层按组件读 `editorSuggestWidget.*` / `editorHoverWidget.*` / `editorWidget.border` / `menu.*`；选中项用 `selectedForeground/selectedBackground`；高对比度边框实心。
- C5：HC 主题查找匹配读 `editor.findMatchBorder`，不再回退橙色填充。
- C6：`defineTheme` 支持 `inherit`、`semanticHighlighting`、`colors['editor.foreground']` 写入 token 默认、滚动条/minimap 色保留；`tokenTheme` 在 base 上追加。
- C7：CodeLens / placeholder / ghost text / 空白字符 / gutter 折叠控件改读各自主题键。
- C8：overview ruler 标记改用 `editorOverviewRuler.*` 色；C9：unexpected bracket 色、`independentColorPoolPerBracketType`；C10：剩余色键接入或明确不适用清单；C11：HC 自动检测、未知主题回退；C12：diff 编辑器接全局主题。

验收：4 套主题的 token 色矩阵与运行时参考 0 diff；golden 覆盖 4 主题；"主题键消费清单"测试（代码中不再出现 `withAlpha` 兜底的主题色）。

### WP2 几何、字体与布局（11 人日）+ WP2b 可变行高 / view zone（5 人日）

- L1：命中测试改为基于行的实际排版（shaped run / `TextPainter.getPositionForOffset`），全角字符按双列，CJK/emoji/比例字体点击与选区正确。
- L2：折行算法改为按可视列（tab 展开、全角/CJK、`wordWrapBreakAfter/BreakBeforeCharacters`、折行宽度扣除滚动条与余量）；与 ViewModel 的 view line 映射一起改。
- L3：空白字符作为独立 span 用 `editorWhitespace.foreground`；trailing 仅非续行；tab 填充用 NBSP。
- L4：gutter 宽度随 folding / showFoldingControls 变化；`lineNumbers` 支持 on/off/relative/interval；lineNumbers:false 时折叠与 sticky 定位正确。
- L5：indent guide active 覆盖整个缩进作用域；tab 列按可视列；`bracketPairGuides` 接入（或明确例外）。
- L6：折叠控件 mouseover/gutter/always/hidden、图标/颜色/hover 状态；foldingHighlight。
- L7：按 D4 实施；若 A：字符级 minimap、scale/maxColumn/renderCharacters、折叠/折行、选中/诊断/查找高亮、滑块拖动、点击居中；同时修当前长文档采样截断 bug。
- L8：sticky scroll 去掉误加的 `IgnorePointer`，支持点击/hover、排除折叠隐藏行、defaultModel/scrollWithEditor/maxLineCount、hover 与边框。
- L9：滚动条 auto/visible/hidden 与淡出、尺寸/箭头/阴影/handleMouseWheel/alwaysConsumeMouseWheel；overview ruler 独立车道、边框、光标标记。
- L10–L13：gutter 当前行高亮、block 光标反色字形、glyph margin 交互、rulers 支持 `{column,color}` 与正确 z-order。
- L14（WP2b）：`EditorLineMetrics`/`LinesLayout` 支持 view zone 与装饰行高（最小高度、上下插入、光标/选区/命中/滚动高度换算、与 wrap/folding 组合）；CodeLens 改按行 view zone，Diff spacer、InlayHint 折行、自定义行高装饰改用它。该项单独出设计评审。

验收：`reference/layout.json` 场景（字体尺寸、padding、wrap、gutter、scrollbar、minimap）0 diff；golden 覆盖 4 主题 × 3 场景；L1 用 CJK/emoji/比例字体样本验证列映射；WP2b 有 view zone 上下插入/装饰行高/光标命中的行为测试。

### WP3 输入与编辑语义（10 人日）— E1–E15

- E1：自动闭合判定补 word 字符检查与"未配对右括号"平衡检查（P0，最先做）。
- E2/E3：`autoClosingDelete` / `autoClosingOvertype` 区分 auto-inserted；`autoSurround` 用 `surroundingPairs` 并补空白/引号拒绝。
- E4/E5/E6：Up/Down 按 selection start/end 折叠；`cursorEnd` 先到可视行末；词移动跨行、多光标禁用 WordStartFast。
- E7：`decreaseIndentPattern` 反缩进、OnEnterRule 全字段、indentOutdent、Tab 空行按语言规则。
- E8：所有编辑命令开始/结束各一次 undo stop，覆盖连续 paste/deleteLines/comment。
- E9：引入 grapheme cluster（可用 `package:characters`）替换代理对级移动/删除。
- E10/E11/E12：多光标 overtype、auto-close 优先于 overtype、`emptySelectionClipboard:false`、detectIndentation 按上游算法。
- E13：range 校验/裁剪、代理对安全、外部 model 变更映射光标（与 WP7 的 Model API 合并实施）。
- E14：按 D5 完整 snippet（parser choices/mirrors/transform/variables + `insertSnippet` 命令）。
- E15/E16：多光标 composition 策略、误匹配修复、composition 结束后的自动闭合；候选窗 setCaretRect/setComposingRect 与折行偏移（需实机）。

验收：从 VS Code cursor/type 测试抽取场景集（至少覆盖多光标、折行、tab、emoji/组合字符、自动闭合/缩进、undo）；每个 E 项至少一条失败-通过测试。

### WP4 键位、命令与上下文架构（7 人日）— K1–K13

- 先做架构：所有编辑器命令统一注册（ID、可执行条件、`when` 上下文、键位规则），`SemiCodeEditor`/`SemiCodeView`/controller/`Monaco` facade 共用同一注册表；删除所有硬编码 `(ctrl||meta)` 快捷键判断。
- 默认键位由 WP0 的 editor-only 参考生成（平台差异 + when），权重按上游（动态规则 1000）；`extraKeybindings`、`Monaco.addKeybindingRule(s)` 走同一解析器且可覆盖默认，返回 Disposable。
- K1：`cancelSelection`、`removeSecondaryCursors`；K2：find/suggest/rename/codeAction/gotoLine/quickFix 等命令 ID；K5：格式化键位；K6：把 widget 可见性接入 context key 服务。
- K8：chord 超时、失焦清理、非法第二键吞掉；K9/K10：缺项与默认 when/权重；K7：`EditorKey` 补全功能键/标点/数字/字母；K12/K13：tabFocusMode/accessibility 与查找选项键位（若做）。
- 键事件归一化：composing、物理键、小键盘、AltGr（K14）。

验收：与参考快照做自动 diff（每个平台缺失/多余/错绑 0 条，或逐条列出已批准的 Monaco 版本差异）；`executeCommand('actions.find')` 等可用；宿主规则可覆盖默认的测试；`when` 上下文测试。

### WP5 鼠标、滚动、触摸与焦点（7 人日）— M1–M13

- M1/M2：拖动状态机支持 word/line 粒度、Shift 扩展、Alt/Shift+Alt/columnSelection 的列选语义、像素列/view 行映射。
- M3/M10：链接/定义修饰键按平台与 `multiCursorModifier` 互斥；mac Ctrl+点击右键；内部拖拽复制按平台；链接 hover 仅修饰键激活。
- M4：失焦与点击外部关闭 suggest/signature/inline/rename/菜单。
- M6/M7：拖放反馈（指示、光标、状态）、启动条件、外部 drop 按指针位置与 dataTransfer 类型。
- M8/M9/M11/M12：自动滚动单轴与 elapsed、中键列选、`scrollBy` 步长、行号栏多光标修饰键。
- M13/M14：D9 决定触摸长按/手柄；触控板捏合、滚轮归一化、缩放阈值按实机校。

验收：手势测试（tap/drag/double/triple/alt/ctrl+click/drop）；自动滚动用假时钟测试；实机清单签收。

### WP6 浮层与语言 UI（15 人日）— U1–U16

- U1：find 选项/历史/`addExtraSpaceOnTop`/Preserve Case/autoFindInSelection 等。
- U2：suggest 模糊匹配（对齐上游 fuzzy scoring 或至少等价排序）、匹配高亮、statusBar、preview、show* 分类。
- U3：hover 完整 Markdown（按 D7）、诊断 marker、`hover.above` 默认、range。
- U4：rename 锚定到符号、按钮、Shift+Enter 预览、diff 预览、enablePreview。
- U5：quick pick fuzzy、图标/高亮、宽度/布局、多选/返回。
- U6：可见只读提示；U7：InlayHint tooltip/label parts/command/textEdits/resolve、全部选项、折行续行注入（依赖 WP2b）。
- U8：右键菜单按贡献项动态构建、子菜单、平台键位标签、ARIA；U9：SignatureHelp 可交互、定位翻转、主题高亮色。
- U10：inline completion 多候选/循环/Toolbar、ghost 参与折行布局、语法着色；U11：diff UI（revert/accept、hunk 导航、diffEditor 选项）。
- U12–U16：Code Action 标签/禁用语义、Go to Line 语法、matchBrackets near/always、quickSuggestions 对象类型、文案统一（D8）。

验收：每个浮层有 golden（尺寸/位置/颜色）+ 键盘/鼠标交互测试；hover/suggest/find 行为断言与上游文档语义一致。

### WP7 选项、公开 API 与文档（10 人日）— O1–O12

- O1：`Monaco` 全局注册表与 widget/controller 真正连通（命令、键位、markers、语言、主题、模型 dispose）。
- O2：`IStandaloneCodeEditor` 常用面（get/set value、selection、model、updateOptions、trigger/addAction、decorations、reveal*、visible ranges、view state、focus、content/overlay widget、layout）与细粒度 `onDid*` 事件。
- O3：Model/URI API（`Uri`、`createModel(value, language, uri)`、`getModel` 规范化、`ITextModel` 常用方法、局部 `updateOptions`、dispose 级联）。
- O4：`controller.value=` 语义二选一并写入文档（建议提供 `setValue` 语义，另保留 `openDocument` 类的最小 diff 入口）。
- O5：按"默认值/存取"与"行为接入"重写注册表口径；把仍标 implemented 的窄化选项整改或降级；`SemiCodeView` 默认与参数补齐（bracket 着色、minimap 等）。
- O6：语言注册统一入口（`Monaco.languages` 风格），补齐缺失 provider 种类或列为例外。
- O7：值域/回退规则、修正 reference 元数据（cursorWidth max、foldingMaximumRegions min、readOnlyMessage 类型）。
- O8：运行时 options 更新刷新所有依赖（输入桥、折叠、主题、布局）；O9：aria/只读语义；O11：API 形状（Disposable、命令描述符、markers 载荷、MarkerData 字段、defineTheme.inherit）；O10：文档与计数修正。

验收：API smoke 测试按 `monaco.d.ts` 清单逐项；选项矩阵 180 key ×（默认值、值域、行为）全绿或有 note；文档计数/能力与代码一致。

### WP8 回归、性能与发布（5 人日）

- 全量测试 + 新增对拍/golden；`tool/monaco_ci.sh`；benchmark 复测（含 view zone、minimap、大文件、多光标输入）。
- 真机矩阵：macOS/Windows/Linux 桌面 + iOS/Android（若支持）IME、候选窗、触控板；按 D10 执行。
- 更新发布清单、CHANGELOG、迁移指南、`status.md` 最终口径。

---

## 5. 里程碑与排期

单工程师顺序执行约 **80–95 人日（约 4–5 个月）**；两人并行约 **10–12 周**。建议按以下里程碑验收，每期结束做一次评审与 backlog 更新。

| 里程碑 | 内容 | 人日 | 结束时的可观察结果 |
|---|---|---:|---|
| M10 | WP0 基线 + C1 + E1 | 3–4 | 括号 4+ 层恢复颜色；引号自动闭合不再误插；参考采集与 golden 基建可用；计分板纠正 |
| M11 | WP1 主题 + 输入止血（E2/E4/E5/E8/E9 可先做） | 12 | 4 主题 token/浮层颜色对齐；语义 token 无下划线；HC find 正确；输入主路径语义对齐 |
| M12 | WP4 键位/命令架构 + WP3 其余输入项 | 17 | 无硬编码快捷键；默认键位对拍 0 差异；自动闭合/缩进/Tab/snippet/IME 边界完成 |
| M13 | WP2 几何/布局 + WP2b view zone | 16 | 命中/折行/空白/gutter/minimap/sticky/scrollbar 对齐；view zone 可承载 CodeLens/Inlay/Diff |
| M14 | WP6 浮层与语言 UI | 15 | find/suggest/hover/rename/picker/inlay/signature/inline/diff 对拍通过 |
| M15 | WP5 鼠标/滚动/焦点（可与 M13/M14 并行） | 7 | 手势、修饰键、拖放、失焦、自动滚动对齐；实机清单签收 |
| M16 | WP7 API/选项/文档 | 10 | facade/API 可用；options 矩阵不再虚标；文档与代码一致 |
| M17 | WP8 回归与发布 | 5 | 全量门口通过；发布清单签收 |
| 合计 | | **80–95** | 95 条全部关闭或列入批准的永久例外 |

**快速路径（如果先要 2–3 周见效）**：M10 + M11 中的 C1、C3、C4、C5、C7、E1、E4、E5、E8、E9，加 K3/K4 的局部修复（去掉硬编码、让宿主规则可覆盖），约 **15–18 人日**，可消除两个 P0 与约一半"每天都会遇到"的 P1。M12 之后再统一做键位架构。

**两人并行建议**

- 工程师 A：WP1 → WP3 → WP4 → WP7（主题、输入、命令/键位、API）。
- 工程师 B：WP2+WP2b → WP5 → WP6（布局、鼠标、浮层）。
- 交汇点：WP0 的参考采集与 golden 基建必须先出来；WP4 的命令注册表提供 U1/U4/U5/U6 的入口；WP2b 的 view zone 是 U7/U11 的前提。

---

## 6. 测试与验收矩阵

| 类别 | 手段 | 覆盖 |
|---|---|---|
| 默认值/值域 | `options_report.dart` + 修正后的 reference 元数据 | 180 key 默认值 0 diff、clamp/回退规则 |
| 行为 | 迁移/改写 VS Code 测试场景 + 本仓库既有测试 | 输入、光标、undo、snippet、键位、命令、鼠标、浮层交互 |
| 对拍快照 | 由 WP0 运行时采集生成的 JSON 断言 | token 色、editor-only 键位、布局几何、浮层尺寸/颜色 |
| 外观 | 固定字体 + 固定 DPR 的 golden | 4 主题 × 关键场景（默认/折行/折叠/选区/浮层） |
| 真机 | 手工清单 + 录屏/截图 | IME 候选窗、触控板、长按手柄、移动端滚动 |
| API | smoke 测试按 `monaco.d.ts` 清单 | Editor/Model/语言/主题/命令/markers |
| 性能 | benchmark（含新增能力后） | 大文件滚动、输入、minimap、view zone、主题切换 |

测试原则：**修复前必须能复现失败**（对拍/金标准/行为测试至少一种）；不允许用"默认值一致"替代"行为一致"；每个 `verified` 附测试名或证据文件。

---

## 7. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| 上游行为依赖浏览器 DOM/CSS 排版，Flutter 复刻易继续偏 | 几何/浮层 endlessly 对不齐 | 用 WP0 运行时采集作唯一基线；golden 把关；无法逐像素处明确记录例外 |
| 95 条范围过大、半途而废 | 投入大、价值分散 | 按里程碑交付；快速路径先拿 P0/P1 收益；每期可独立发布 |
| 架构改动（命令注册表、布局引擎）波及 6105 行 `semi_code_editor.dart` | 回归风险高 | 先补行为测试基线再改；先抽组件再迁移；分 PR 小步走 |
| 真机/人工验收条件不足 | IME、触控板类无法关闭 | D10 提前锁定设备与验收窗口；否则在发布清单标记阻塞 |
| 上游版本漂移（1.148 / 0.57 之后） | 对拍基准漂移 | 冻结 pin，`check_drift.py` 进门禁；升级另开里程碑 |
| 性能回退（view zone、minimap、suggest 模糊匹配） | 滚动/输入卡顿 | 每次 WP 后跑 benchmark，设阈值；大文件场景单测 |
| 文档继续虚标 | 后续审计重复误判 | WP0 计分板 + 验收要求"测试名/证据" + PR 模板 |

---

## 8. 交付物

- `docs/monaco_parity/phase2_backlog.md`：95 条差异的状态、WP、测试、证据。
- `docs/monaco_parity/reference/runtime/*.json`：Monaco 0.57 运行时采集。
- 更新的 `gaps.md`、`status.md`、`options_matrix.md`、`monaco_editor_api.md`、CHANGELOG/迁移指南。
- 代码、对拍/行为测试、golden 基线、benchmark 记录、真机验收清单。
- 最终状态：95 条全部"已修复/已批准例外"，复核报告中的问题全部有结论。

---

## 9. 开工前需确认

1. D1–D10 的决策（尤其 D1 主题基准、D3 view zone、D4 minimap、D6 API 范围、D9 触摸）。
2. 可用人力与期望周期（1 人还是 2 人并行、是否接受 4–5 个月全量 vs 2–3 周快速止血）。
3. 真机验收的设备/时间安排（D10）。
4. 发布节奏：按里程碑发（建议）还是一次性在 M17 后发。
