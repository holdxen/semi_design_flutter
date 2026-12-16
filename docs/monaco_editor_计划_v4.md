# Monaco Editor for Flutter — 源码对照与实施计划 v4

> 基线：**VS Code 1.148.0 @ `bfbf12b35b9`**（`$HOME/Documents/Code/Html/vscode`）和
> **monaco-editor 0.57.0 @ `85549d05`**（`$HOME/Documents/Code/Html/monaco-editor`）。
> 本文取代 `monaco_editor_计划_v3.md` 和 `code_editor_方案_v2.md` 的路线部分：v2 的诊断仍然成立
> （不搬 DOM、不做双轨、不做 1:1 移植），v3 的范围过小，本文按实际源码体量重新拆解。
> 计划以**一名全职工程师**为估算单位，不含设计、产品等待时间。

> **执行状态（2026-12-16）**：M0 完成；M1 完成（范围决策见下）。已落地 CursorCollection、命令/控制器骨架、
> 撤销选区恢复、`MonacoEditorOptions`、公开 barrel、快捷键解析/context key/默认键位表、Flutter 键映射、
> `SemiCodeEditor` M1 骨架、`SemiCodeView` controller 只读外观、`MonacoEditorView` 双向选区同步、
> ViewModel identity 增量更新；测试 **808 passed / 118 skipped**，100k 行单行编辑的 ViewModel 更新由
> 47.09ms 降到 0.13ms（仅无折叠/无折行/单 change）。明细见 `docs/monaco_editor_baseline.md` 与
> `docs/monaco_parity/status.md`。
>
> **M1 范围决策（2026-12-16）**：M1 的增量 ViewModel 先覆盖 identity 路径（无折叠、无折行、单 change）；
> 折叠/折行/多 change 的增量投影与可变行高 ViewLayout 推迟到 M6（与 view parts 一起做），避免阻塞
> M2 输入桥。公开命令/快捷键注册扩展点按 API 文档约定在 M3 冻结。
>
> **M2 进行中 / M3 进行中（2026-12-16）**：`applyTextInput`、`EditorInputBridge`、`MonacoClipboard` seam 已落地；
> `SemiCodeEditor` 已可接受平台文本输入与 IME composition（临时 preedit 文本 + 提交合并 undo），
> 并支持 copy/cut/paste、deleteLeft/deleteRight、deleteWordLeft/deleteWordRight、基础 Tab；组合输入取消
> 已测。`LanguageConfiguration` 注册表、行注释 toggle/add/remove、回车自动缩进（`indentationRules`
> 与 `onEnterRules` 基础版）、自动闭合/跳过闭合符/成对删除/选区包裹、块注释、整行缩进/反缩进、
> 行移动/复制/删除/合并/排序/去重/反转、大小写转换、duplicateSelection/transpose 已落地；可编辑示例页
> 已加入。**M4 基本完成**：`FindController` + 查找栏 UI（匹配/替换/高亮/快捷键/查找选区范围）。
> **M5 基本完成 / M6 已开始**：多光标命令、Alt/Option+点击、smart select、键盘列选择、行尾多光标已落地；
> M6 选项批、placeholder、rulers、基础右键菜单、轻量 minimap（采样行条 + 视口滑块，可点击跳转）与
> 滚动条上的 overview-ruler 标记（当前由查找匹配驱动）与 glyph margin（线性标记点 + `glyphMarkers`
> 宿主 API）已落地；查找历史补齐，**M4 完成**；M5 的 Alt/Option+拖拽列选择也已补上；M6 的
> whitespace（空格 `·` / Tab `→`）、Ctrl/Cmd+滚轮缩放（`mouseWheelZoom`）、基于缩进的 sticky scroll
> （`stickyScroll`，最多 3 层祖先行）、简化 content widget（`MonacoContentWidget`，锚定模型位置并随滚动）
> 与 overlay widget（`MonacoOverlayWidget`，固定在视口角落）也已加入；可访问性基础（编辑区文本
> `Semantics`）、Ctrl/Cmd+G goto line 弹层、overtype 模式与拖放文本（DragTarget + dropText 命令）也已补。
> **M7 进行中 / M8 已开始**：`LanguageFeatureRegistry`、`MarkerService`（underline + overview）、hover 服务与
> hover 浮层已落地；CompletionService、SignatureHelpService、suggest 列表（含选中项文档详情）、signature help
> 浮层、snippet parser 与 snippet 插入会话（tracked range 保持占位符、Tab/Shift+Tab 跳转、suggest 中 snippet
> **M9 进行中**：formatDocument/formatSelection、Definition/Reference/Rename/CodeAction/DocumentSymbol 服务基础、
> **M10 进行中 / M11 已开始**：M10 基础渲染与 inline 交互已接入；M11 落地 `registerCommand`、`extraKeybindings`、
> `Monaco` standalone facade、语言服务示例页，并新增基础可编辑 diff（`EditableDiffEditor`：双 controller 实时
> diff + 变更行着色 + hunk 导航/采用左/右侧/全部采用/行内采用按钮；尚未实现 spacer/隐藏未变更区域）。仍待做：view zone/block decoration、真实平台
> IME 手测、扩展词/光标命令、semantic tokens 增量、inlay hint 布局占位、inline completion 回退、可编辑 diff
> 完整功能、完整公开 API 文档与发布检查。README 已增加 Monaco 模块/限制说明，新增 `monaco_editor_release_checklist.md`
> 与 public API smoke 测试；新增 `tool/monaco_ci.sh` 串行执行 monaco 测试、analyze 与 benchmark，
> 并为 benchmark 加入回归阈值断言；README 增加快速使用示例，新增 IME 手测清单；barrel 最终补齐
> `EditorDecoration`/`EditorScrollState`/`SyntaxHighlighter` 等视图扩展导出，API 文档公开扩展点已按现状校对；
> `EditableDiffEditor` 行内采用按钮、diff 选项变更刷新、插入 hunk 与折叠式隐藏未变更区域已补，CHANGELOG 已整理；CI 脚本使用
> `--no-fatal-warnings --no-fatal-infos` 以 0 errors 为门槛。测试 **991 passed / 118 skipped**。

---

## 0. 结论摘要

1. **Monaco 的编辑器核心不是"一个编辑器组件"，而是三套相对独立的系统**：
   - **编辑内核**：TextModel、TextModelPart、CursorCollection、命令/快捷键、编辑操作与撤销；
   - **视图**：ViewModel（折行/折叠投影）、ViewLayout（布局与滚动几何）、25 类 ViewPart、控制器与输入法；
   - **功能/语言平台**：60 个 contrib 模块、语言配置、27 类 provider 接口、标记/主题/模型服务。

2. **体量**：`src/vs/editor/` 非测试 TypeScript 约 **675 个文件 / 20.4 万行**，
   其中 `common/` 7.3 万行、`browser/` 4.9 万行、`contrib/` 7.4 万行、`standalone/` 0.76 万行；
   另有 8,789 行的 `monaco.d.ts` 公共 API。上游自身还有 219 个测试文件 / 8.5 万行测试。
   对 Flutter 来说，**不能按行数移植，只能按行为分层重建**。

3. **大头不在渲染，而在交互语义和语言平台**。`contrib/` 前 10 个模块（inlineCompletions、suggest、
   hover、find、gotoSymbol、folding、snippet、codeAction、stickyScroll、linesOperations）就占了
   contrib 代码的约 65%。`common/cursor`、`common/model`、`browser/controller` 这些"不起眼"的目录
   决定了编辑体验是否与 Monaco 一致。

4. **当前 Dart 实现**（`lib/src/monaco` 约 **3.06 万行**，`test/monaco` 55 个文件 / 基线 746 passed + 118 skipped）
   已经是一个不错的**只读查看器 + 只读 diff 查看器**：piece tree、Document 编辑/撤销、装饰、
   折叠、搜索模型、TextMate 高亮、虚拟化行渲染、选择/光标绘制、只读 diff 都有。
   但距离编辑器还差一个**编辑内核**：没有输入/IME/剪贴板，没有命令与快捷键层，没有多光标模型，
   ViewModel 在每次文档变更时整体重建，没有语言配置与 provider 平台。

5. **计划分 12 个里程碑，约 36 周（8–9 个月）**，覆盖"编辑内核 + 桌面视图 + 语言 provider 平台 +
   可编辑 diff"，**不追求与 Monaco 完全等价**（VS Code workbench、扩展宿主、内置语言服务、
   Monarch 全量语言包、GPU 渲染器等不在范围内）。若只需要"好用的可编辑代码编辑器"，
   在 M0–M5（约 14.5 周）即可交付；语言平台（M7–M10）是另一半独立价值。

---

## 1. 源码拓扑：Monaco 到底由什么组成

### 1.1 目录与体量（非测试 TS）

| 目录 | 文件 | 行数 | 职责 |
|---|---:|---:|---|
| `common/core` | 35 | 6,439 | Position/Range/Selection 等基础几何、字符分类 |
| `common/model` | 43 | 17,772 | TextModel、TextModelPart（tokenization/bracketPairs/guides）、piece tree、编辑栈、装饰、折叠、搜索、缩进推断、mirror model |
| `common/config` | 7 | 7,918 | `editorOptions.ts`：180 个编辑器选项及其描述、默认值、校验 |
| `common/cursor` | 12 | 5,686 | CursorCollection（多光标）、移动/输入/删除/单词操作、列选择 |
| `common/commands` | 5 | 777 | 光标/选区类命令的实现 |
| `common/diff` | 17 | 3,466 | Myers/LCS、行级算法、diff 计算服务 |
| `common/languages` | 20 | 4,315 | 语言配置、provider 接口、token/括号等模型类型 |
| `common/services` | 34 | 5,258 | 模型服务、语言特性服务、标记服务、配置服务、undo 参与者、资源解析、web worker 服务等 |
| `common/tokens` | 9 | 2,231 | 编码 token 属性、token 主题解析 |
| `common/viewLayout` | 7 | 3,552 | 行/列布局、滚动几何、内容尺寸 |
| `common/viewModel` | 12 | 4,745 | ViewModel、折行/折叠投影、view 行、装饰投影、minimap token 颜色 |
| `common/standalone` | 1 | 1,022 | 独立版默认配置与资源枚举 |
| `browser/controller` | 20 | 6,701 | 鼠标/指针/拖拽、editContext（textarea/native）、IME、剪贴板 |
| `browser/view` | 8 | 2,255 | 视图总装、图层调度、ViewEventHandler |
| `browser/viewParts` | 36 | 11,835 | 25 类视图部件（行、行号、光标、装饰、minimap、overview ruler、view zone 等） |
| `browser/widget` | 41 | 13,865 | CodeEditorWidget、DiffEditor、MultiDiffEditor、markdown 渲染 |
| `browser/gpu` | 23 | 4,278 | WebGPU 渲染路径（Flutter 不需要） |
| `browser/config` | 7 | 1,255 | 浏览器侧配置（字体测量、布局） |
| `browser/services` | 9 | 2,331 | 浏览器侧服务（打开编辑器、资源等） |
| `contrib` | 262 | 74,061 | 60 个功能贡献模块（find、folding、suggest、hover、snippet……） |
| `standalone` | 26 | 7,614 | monaco 公共 API、主题、Monarch、colorizer、goto line、命令面板等 |

另外需要注意：本地 `monaco-editor` 仓库在 0.57 里 `src/editor.ts` 只是转出
`monaco-editor-core`，真正的编辑器源码仍来自 VS Code 的 `src/vs/editor`；该仓库现在还用
`@vscode/monaco-lsp-client` 接入了语言客户端。因此**研究核心实现看 VS Code 仓库，研究公开 API
和发布形态看 monaco-editor 仓库**。

### 1.2 三个关键运行机制

**(a) 模型 → ViewModel → View 的事件链**

- `TextModel` 把文本变更、装饰变更、token 变更等拆成多个 `TextModelPart`，由 `textModel.ts` 组装。
- `ViewModel`（`common/viewModel/viewModelImpl.ts`）监听模型内容/装饰/配置变化，维护
  行投影（`modelLineProjection.ts`，折叠 + 折行）、`ViewModelLines` 和折行数据
  （`monospaceLineBreaksComputer.ts`），通过 `viewModelEventDispatcher.ts` 发出
  `ViewLinesChangedEvent`、`ViewDecorationsChangedEvent` 等细粒度事件。
- `View` 和各 `ViewPart` 订阅这些事件并按需失效、重绘。**不是每次按键都整体重建整个视图。**
- `CoordinatesConverter` 负责模型坐标 ↔ 视图坐标（折行、折叠、注入文本、view zone 都要求这层）。

这解释了当前 Dart 实现最大的结构性债务：`editor_view/view_model.dart` 目前"eagerly rebuild"，
在只读查看器上没问题，但每次编辑都全量重建 10 万行的投影是不可接受的。**编辑能力之前必须先有
增量 ViewModel / ViewLayout**，否则输入延迟会直接暴露。

**(b) 编辑命令 → 光标 → 模型**

- 用户输入由 `browser/controller/editContext` 转成编辑操作（type、replace、composition、paste）。
- 命令（`browser/coreCommands.ts`、`contrib/*/browser/*.ts`）读取 `CursorCollection` 状态，计算目标
  选区，调用 `model.pushEditOperations(editSource, edits, cursorStateComputer)`。
- `pushEditOperations` 负责校验、应用、合并撤销、恢复光标；`EditStack` 记录撤销/重做状态。
- 光标不是一个 `Range`：`CursorCollection` 维护任意多个光标、主光标、选区方向、列记忆、合并重叠、
  光标撤销栈。当前 Dart 侧只有单选区交互，虽然渲染层已能画多个范围。

**(c) 功能贡献模块与语言平台**

- `contrib` 的每个模块通过 `registerEditorAction` / `registerEditorCommand` / `registerModelContribution`
  注册命令、快捷键、菜单项、context key 条件、视图装饰等；默认快捷键来自 `primary` 与 keybinding 规则。
- 语言能力不在编辑器核心里实现，而是通过 `common/languages.ts` 的 provider 接口注册
  （`monaco.d.ts` 里有 27 类 provider 注册方法），由 `LanguageFeatureRegistry` / 各 feature service
  负责选择器、去抖、取消、版本校验。**Monaco 核心里没有"内置补全/悬停"实现**，只有接口和调度；
  VS Code 的 TypeScript/JSON/HTML 服务、Monaco 的语言包都是外挂的。
- 这决定了两件事：
  1. Flutter 侧要做的语言平台是**provider 基础设施 + UI 容器**，不是实现所有语言；
  2. `suggest`、`hover`、`snippet`、`codeAction` 这些 contrib 虽然彼此独立，但共享模型服务、
     配置服务、存储服务、通知服务和一个"轻量列表/浮层"组件库，底座不先建会反复返工。

### 1.3 Monaco 功能体量分布（contrib，非测试）

| 模块 | 行数 | 说明 |
|---|---:|---|
| inlineCompletions | 16,277 | 内联建议（ghost text）与接受/拒绝逻辑 |
| suggest | 5,661 | 补全列表、过滤排序、提交、详情 |
| hover | 5,007 | 悬停内容、多个 provider 合并、悬停窗口 |
| find | 4,807 | 查找/替换控制器、查找栏、选项、历史 |
| gotoSymbol | 3,354 | 定义/声明/实现/引用、符号、peek |
| folding | 3,112 | 折叠 provider、隐藏区域、折叠控件与装饰 |
| snippet | 2,846 | snippet 解析、tab stop、占位符、变量、变换 |
| codeAction | 2,557 | 快速修复、代码操作、lightbulb、菜单 |
| stickyScroll | 2,106 | 粘性滚动行 |
| linesOperations | 2,045 | 行级编辑命令（移动/复制/排序/大小写……） |
| colorPicker | 2,036 | 颜色装饰与拾色器 |
| dropOrPasteInto | 1,738 | 拖放/粘贴到编辑器 |
| rename | 1,607 | 重命名输入与编辑应用 |
| inlayHints | 1,290 | 内联提示 |
| wordHighlighter | 1,222 | 选中词高亮 |
| multicursor | 1,215 | 多光标交互 |
| codelens | 1,164 | CodeLens |
| gotoError | 1,041 | 错误导航 |
| quickAccess | 1,039 | 命令面板/快速输入 |
| unicodeHighlighter | 986 | 不可见/易混淆字符高亮 |

结论：**"能编辑"和"接近 Monaco 的编辑体验"之间差着一个 7.4 万行的 contrib 层**，
而其中最大的几个（inlineCompletions、suggest、hover、codeAction、snippet）都依赖语言平台与浮层组件。

### 1.4 公共 API 面

`standalone` 暴露的核心 API 包括：`create`、`createDiffEditor`、`createMultiFileDiffEditor`、
`createModel`/`getModel`/`getModels`、`setModelLanguage`、标记 API（owner、severity、tags、事件）、
`defineTheme`/`setTheme`、`tokenize`/`colorize`、`registerCommand`、`addEditorAction`、
`addKeybindingRule(s)`、editor opener / link opener、web worker 创建等。编辑器实例自身还有模型切换、
选区/光标读写、装饰、滚动、命令触发、动作、内容/选区/焦点事件、各种 provider 注册等。
`monaco.d.ts` 8,789 行的 API 说明这层本身就是一个需要设计的 SDK，而不是组件的附属品。

### 1.5 可移植性分类

| Monaco 部分 | Flutter 策略 |
|---|---|
| `common/core`、`common/model`、`common/cursor`、`common/commands`、`common/diff`、`common/languages` 的算法与规则 | 移植/改写为纯 Dart（已开始的 textbuffer、textmate、diff 路线正确） |
| `common/viewModel`、`common/viewLayout` 的坐标/投影/布局算法 | 借鉴并重写为增量数据结构；不要照搬 DOM 生命周期 |
| `browser/controller` 的鼠标/输入/IME/剪贴板 | 用 Flutter 指针、`TextInputClient`、`Clipboard` 重写；DOM editContext 不可用 |
| `browser/viewParts` | 用 `RenderBox` / `CustomPainter` / Overlay 重新实现（当前 layers 的路子对） |
| `browser/widget`、`standalone` | 重新设计成 Flutter Controller + Widget + 独立 API 层 |
| `browser/gpu` | 跳过，交给 Flutter/Impeller |
| `contrib` 中与宿主 UI 强绑定的部分（peek、quick input、widget 定位） | 按需重建轻量版本；先建共享浮层组件 |
| VS Code workbench、扩展宿主、内置语言服务（TS/JSON/CSS/HTML worker）、remote | **不在范围** |

---

## 2. 当前 Dart 实现审计

### 2.1 已有资产

- **textbuffer**：piece tree、`Document`（编辑、undo/redo、装饰、折叠、搜索）、区间树、word classifier、
  `TextChange` 压缩、EOL 处理；有较完整的单测。
- **textmate**：vscode-textmate 9.4.0 移植、Oniguruma 后端、语法/主题/registry、86 例回放语料；
  语法高亮与 token 主题已可用。
- **editor_view**：虚拟化行渲染、行缓存、行号栏、滚动状态、拖选、自动滚屏、光标闪烁、选择渲染、
  折行（按列）、折叠渲染、括号对着色、缩进参考线、当前行、滚动条、内置主题、语法高亮接入。
- **diff**：diff 算法（Myers + 启发式）与只读 `SemiDiffEditor`（双栏/内联、概览标尺、隐藏未改动区域）。
- **测试**：55 个测试文件 / 基线 746 passed + 118 skipped；`textmate` 有上游回放语料。

### 2.2 模块级差距

| Monaco 模块 | Dart 现状 | 缺口 |
|---|---|---|
| geometry / core | Position/Range/Selection 基础类型 | 缺统一的坐标转换层；grapheme/组合字符边界要系统化测试 |
| model | `Document` + piece tree + undo + decorations + folding + search | 缺 TextModelPart 拆分（token/bracketPairs/guides）；缺语言配置、标记、编辑来源、注入文本、缩进推断、mirror model、多模型服务 |
| cursor | 单选区交互 + 列记忆 + 多选区绘制 | 缺 CursorCollection 多光标模型、删除/输入/单词命令、选区保持与光标撤销 |
| commands / keybinding | 键位判断硬编码在 `monaco_editor_view.dart` | 无命令 ID 表、命令注册、context key、when 条件、快捷键解析、动作/菜单 |
| options | `SemiCodeView` 约 20 个字段 | Monaco 有 180 个选项；缺集中定义、校验、语言级覆盖、批量迁移 |
| viewModel / viewLayout | eager 全量重建 + 按列折行 + 滚动几何 | 缺增量投影、按测量宽度折行、投影数据、view zone、动态行高、细粒度失效事件 |
| viewParts | 7 个自绘 layer + gutter + scrollbar | 缺 glyph margin、line decorations、overview ruler、minimap、whitespace、rulers、sticky scroll、view zones、content/overlay widgets、block decorations、scroll decoration、word wrap indicator、bracket match、placeholder 等 |
| controller / input | 鼠标选择、拖动、键盘导航、焦点 | 无 `TextInputClient`、IME/composition、剪贴板、拖放、右键菜单、输入法候选定位 |
| language config | 无 | 注释、括号对、自动闭合、缩进规则、onEnter 规则、word pattern 全部要建 |
| contrib 功能 | 静态折叠展示、括号着色、双击/三击选区、只读 diff | 缺 find UI、多光标、自动缩进、括号补全、注释切换、行操作、词高亮、goto line、smart select、snippet、suggest、hover 等 |
| 语言平台 | 只有 TextMate 分词 | 无 provider 注册表、模型服务、标记服务、配置服务、存储/通知服务、任何 provider 的 UI |
| standalone API | 少量 Widget 构造参数 | 无模型/命令/动作/主题注册/分词/标记等对外 API；无控制器 |
| diff | 只读双栏/内联 | 无可编辑 diff、无变更接受/拒绝、无编辑后的自动重算 |

### 2.3 当前实现里不能直接铺开编辑的五个结构性问题

1. **`ViewModel` 全量重建**：`view_model.dart` 注释明确写着 eager rebuild。编辑必须在 M1 改成增量。
2. **单光标模型**：`MonacoEditorView` 的交互只维护一个 selection；`selections` 列表是渲染层输入。
3. **光标状态与 Widget 耦合**：导航、点选逻辑在 Widget 的 `State` 里，无法被命令、插件、测试复用。
4. **`Document` 的 undo 只恢复文本**：Monaco 的撤销恢复选区；当前 `applyUndo` 只应用文本变更，
   编辑入口接入后会出现"撤销后光标乱跳"。
5. **没有语言配置与 provider 调度**：任何自动缩进/括号补全/注释/补全都依赖它们，不能靠 if 判断堆。

---

## 3. 范围定义：做哪一层 Monaco

Monaco 全量等价不是 8–9 个月的项目。以下是明确的分层交付边界。

| 层级 | 内容 | 对应里程碑 | 是否本轮目标 |
|---|---|---|---|
| **T0 编辑内核** | 可编辑、IME、剪贴板、undo、核心快捷键、自动缩进/括号/注释、行/词操作、find/replace、折叠、多光标、选区智能 | M0–M5 | 是（最低可用里程碑） |
| **T1 视图与交互完备** | 增量 ViewModel/Layout、全部关键 ViewPart、view zone/内容/浮层 Widget、minimap、sticky scroll、选项体系、右键菜单、拖放、可访问性基础 | M6 | 是（推荐） |
| **T2 语言平台** | 模型/标记/配置/存储/通知服务、provider 注册与调度、27 类 provider 的接口与 UI 容器（诊断、hover、补全、签名、导航、重命名、格式化、code action、符号、semantic tokens、inlay hints、code lens、links、color、inline completions、linked editing、selection range） | M7–M10 | 是（可独立决策） |
| **T3 可编辑 diff 与对外 API** | 可编辑 diff、接受/拒绝、独立 API 层、文档/示例、硬化 | M11 | 是（收尾） |
| **不做** | VS Code workbench、扩展宿主、终端/文件树/设置 UI、远程开发；内置语言服务实现（TS/JSON/CSS/HTML worker）；Monarch 全量语言包；`browser/gpu`；移动端触控优化；完整屏幕阅读器模式 | — | 否 |

**语言平台的可选性**：T2 是独立的价值层。如果团队只需要"编辑 + 高亮 + find + diff"，
可以停在 M6 并跳过 M7–M10；如果以 LSP 应用为目标，T2 必须做，且 LSP 适配器（把 LSP client 结果
适配到 provider 接口）建议作为 M10 之后的独立 2–3 周工作，而不是塞进编辑器核心。

---

## 4. 目标架构

### 4.1 新增/演进后的目录

保持在 `lib/src/monaco/` 内，不做大爆炸式迁移；新增模块与现有目录并列：

```text
lib/src/monaco/
  textbuffer/          # 已有：piece tree、Document、undo、装饰、折叠、搜索
                       # 演进：TextModelPart、语言配置、标记、编辑事务、多模型服务
  controller/          # 新增：EditorController、CursorCollection、选区/编辑操作
  commands/            # 新增：命令注册表、快捷键解析、context key、when 表达式
  input/               # 新增：TextInputBridge（TextInputClient）、IME、剪贴板
  editor_view/         # 已有：ViewModel/Layout、图层、Widget、主题、高亮
                       # 演进：增量 ViewModel/Layout、坐标转换、view parts 化
  language/            # 新增：provider 注册表、模型/标记/配置/存储服务、各特性调度与 UI
  standalone/          # 新增：公开 API 门面、模型服务、主题/命令/分词 API、文档模型
  diff/                # 已有：diff 算法与只读 diff；演进：可编辑 diff
```

### 4.2 依赖方向（必须无环）

```text
standalone ──> language ──> controller ──> textbuffer/model
     │              │              │
     │              └──> editor_view (浮层/定位辅助)
     └──> editor_view ──> controller
              │
              └──> input (Flutter: TextInputClient/Clipboard)
```

规则：

1. **`textbuffer/`、`controller/`、`commands/` 不 import Flutter**（纯 Dart，可在普通 `test()` 里跑）。
2. `input/` 是唯一直接依赖 Flutter 输入/剪贴板 API 的编辑模块；它对 controller 暴露"文本/选区/
   composition 变更"的接口。
3. `editor_view/` 只能通过 controller 读写编辑状态；**任何 UI 层都不得直接调用 `Document.applyEdits`**。
4. `language/` 的 provider 计算应可脱离 UI；需要浮层/装饰时通过回调或注册 UI 组件接入。
5. 只读 `SemiCodeView` 与可编辑编辑器共享同一条模型 → 视图管道，不另造第二条实现。
6. 每个用户可见行为有稳定的命令 ID（尽量与 Monaco `editor.action.*` 同名）；快捷键只是命令的映射。

### 4.3 关键设计决策

**(1) 控制器 API（P0 定稿）**

- `MonacoEditorController`（暂定名）：拥有或引用 `Document`、`CursorCollection`、`EditorOptions`、
  命令执行入口；暴露 `executeCommand(id, args)`、`addCommand`/`addAction`、选区读写、`revealPosition`、
  `addDecoration`、变更通知、`dispose`。
- Widget：`SemiCodeEditor`（可编辑）与现有 `SemiCodeView`（只读）并列；只读视图复用同一渲染/模型层。
- 受控/非受控语义参照 Flutter `TextEditingController`：外部可传 `controller`，组件不擅自 dispose
  外部对象；`text` 参数与 controller 互斥或明确优先级。
- 新增独立导出 barrel `lib/monaco_editor.dart`（公开 API），主 barrel 暂时保留只读组件导出避免破坏现有代码。

**(2) 光标与选区**

- `CursorCollection` 替代单一选区：`primary`、多个 `CursorState`（selection + 方向 + 列记忆）、
  合并/规范化、选区保持（编辑后由 command 的 cursor state computer 计算）。
- 保留现有 `Range`/`Selection` 作为存储类型；在 controller 层暴露稳定的选区 API，避免 Widget 直接操作。
- 坐标：模型行 1-based、列 1-based UTF-16 code unit（与 Monaco 一致）；视图坐标独立；只有
  `CoordinatesConverter` 跨越两者。CJK/emoji/组合字符/制表符早期就纳入测试矩阵。

**(3) 命令 / 快捷键 / context key**

- 命令表：内置命令 ID 与实现；`registerCommand`、`addEditorAction`、`addKeybindingRule(s)`；
- 快捷键解析：平台修饰键（CtrlCmd、WinCtrl 等）、多键序列、when 表达式求值；
- context key：`editorTextFocus`、`editorHasSelection`、`editorReadOnly`、`editorLangId`、
  `findWidgetVisible`、`suggestWidgetVisible` 等；
- 首批默认键位从 Monaco 的 `browser/coreCommands.ts` 与各 contrib 的 `primary` 规则提取，
  不凭记忆手写。

**(4) 选项**

- `EditorOptions` 不可变、强类型、带默认值与校验；支持语言/资源级覆盖（继承 Monaco 的
  `TextResourceConfigurationService` 思路，但只做本产品需要的维度）。
- 分三批开放：批 1 输入/光标/显示（M1–M6），批 2 查找/折叠/多光标/语言 UI（M4–M8），
  批 3 语言特性开关（M7–M10）。未实现的选项不假装存在，文档列出支持表。

**(5) 增量视图**

- M1 引入 `ViewModelLines` 与行投影（折叠 + 折行分段），编辑时只更新受影响行/投影；
  `LinesLayout` 用前缀和计算行高、`contentSize`、滚动偏移；轴/列双向换算；
- 图层改为事件驱动：模型 → ViewModel 事件 → 受影响的 layer 标记失效并局部重绘；
- 折行宽度：先在等宽字体假设下按列计算，再在 M6 支持按实际测量宽度折行；字体/字形测量统一走
  `EditorLineMetrics`，禁止在 layer 里各自估算字符宽度。

**(6) 语言平台**

- `LanguageFeatureRegistry`：按语言 id/模式选择 provider；每个 feature service 管理请求生命周期
  （去抖、取消令牌、文档版本校验、过期结果丢弃、provider 异常隔离）。
- 服务底座：`TextModelService`（多模型/URI/语言关联/释放）、`MarkerService`、配置服务、
  存储服务（查找历史/建议记忆）、通知服务、打开器（跳转外部文件）。
- UI 共享组件：`QuickInput`/列表、锚定到行/列的浮层、markdown 渲染、滚动条等，在 M7 前作为
  共用基础，不让 suggest/hover/rename 各自重复造。
- provider 接口按 Monaco 的 27 类覆盖，但首版只实现有 UI/调度意义的部分；剩余接口注册即存表，
  在后续 milestone 接入。

**(7) 可编辑 diff**

- 两个 `Document` + 两个 controller；维护行映射（复用现有 diff 算法）；未改动区域折叠/同步滚动；
- 接受/拒绝块 = 在两侧应用编辑并重算；编辑后按去抖重算 diff，保持光标与未改动区域稳定。

**(8) 现有 `SemiCodeView` 与只读路径的处理**

`SemiCodeView` 是已有的公开组件（被 example 和下游使用），**不删除、不重写、不另起第二套引擎**。
它的定位保持为"面向静态展示的只读代码查看器"，与可编辑的 `SemiCodeEditor` 并列；内部改成共享内核
的一个薄外观（facade）：

1. **公开 API 冻结**：`SemiCodeView` 的构造函数参数、`SemiCodeTheme`、`onCaretChanged` /
   `onSelectionChanged`、`highlighter` / `foldingModel` / `scrollState` 的所有权语义保持不变；
   现有 `lib/semi_design_flutter.dart` 的导出不变，已有 monaco 测试（746 passed / 118 skipped）
   与金图作为回归网。
2. **内部改为共享管道**：M1 抽出内部 `EditorSurface`（渲染/滚动/选区/光标的通用装配）后，
   `SemiCodeView` 只负责把 `text` / `languageId` / 旧字段映射成 controller + `EditorOptions`，
   自身 State 里的 caret、`ViewModel`、`Document` 生命周期逻辑全部移入共享层；`_SemiCodeViewState`
   从现在的 500 行左右收缩为参数映射与少量展示逻辑。
3. **只读由 controller 保证，而不是由 Widget 假装**：controller 以只读模式运行，编辑类命令在
   命令调度层被拒绝，UI 不弹输入法；导航、选择、复制等只读命令保留。这样后续共享代码不会让
   查看器意外获得编辑能力，diff 查看器也能复用同一约束。
4. **文本更新不再销毁重建**：`SemiCodeView(text: ...)` 变化时，内部对现有 `Document` 应用 diff
   并保留装饰、折叠、高亮缓存（按受影响行失效），替代现在的 dispose + `Document.create`。
   对外可观察语义（光标 clamp、外部 `initialCaret` 重新播种、投影设置变更）保持不变；同时支持
   controller 模式，让宿主可以直接拥有模型和撤销历史。
5. **参数与选项共存**：旧具名字段继续生效，作为 `EditorOptions` 的语法糖；新选项走新增的
   `options` 或 controller。`text` 与外部 controller 互斥，优先级写入文档。M6 新 ViewPart / 新选项
   默认关闭或保持 SemiCodeView 当前行为，避免"升级依赖后外观突然变了"。
6. **不急着标记废弃**：本轮不 `@Deprecated` 任何 `SemiCodeView` 成员。完成 M6 后再评估是否把
   `SemiCodeView` 文档化为 `SemiCodeEditor(readOnly: true)` 的语法糖；即使那时也建议保留这个类，
   因为"给一段文本只读展示"是独立且常用的简单 API。若未来决定合并，需给出参数迁移表并至少保留
   一个 minor 版本的双轨导出，不允许直接删除。
7. **只读 diff 同样处理**：`SemiDiffEditor` 的只读路径复用共享 surface，后续 M11 的可编辑 diff
   在同一个 diff 框架上加编辑与接受/拒绝，不另造一套 diff 查看器。

---

## 5. 里程碑与工作包

> 工期为单人全职估算，含测试；每个里程碑结束必须 `analyze` + `test` 绿、示例可演示。
> 大小按"一周 5 个工作日"计，建议再留 15–20% 风险缓冲。

### M0 — 对拍、基准与决策（1 周）

- **WP0.1 对拍清单**：新增 `tool/monaco_parity/` 脚本，从本地 VS Code 源码提取并生成
  `docs/monaco_parity/`：180 个 option key、126 个命令 ID（含 102 个已注册编辑器 action）、
  60 个 contrib 模块、25 个 viewPart、27 类 provider 注册接口、默认快捷键表。生成结果入库，
  CI 不需要本地源码。
- **WP0.2 性能基准**：10k/100k/1M 行文档的打开、滚动、分词、查找、首帧；预留输入延迟基准入口。
  统计 `lib/src/monaco` 与上游模块的覆盖率看板（按功能项，不按行数）。基线写入 `docs/monaco_editor_baseline.md`；
  阈值在 M0 实测后锁定，后续 CI 防回退。
- **WP0.3 IME 可行性 spike**：在 example 写最小 `TextInputClient` 试验页，验证 macOS 与 Web 的
  拼音组合、候选、提交/取消、选区和硬件键盘事件；记录各平台差异，决定是否需要平台插件或降级路径。
- **WP0.4 API 规格**：写 `docs/monaco_editor_api.md`：`MonacoEditorController` / `SemiCodeEditor` /
  `SemiCodeView`、模型所有权、dispose、受控/非受控、事件、命令与扩展点、导出策略；评审后冻结。
- **WP0.5 测试基础设施**：可实现假 IME/假文本输入连接的 Widget 测试工具、记录画布/金图基础设施、
  平台修饰键矩阵 helper。
- **验收**：对拍清单可重现；基准可一键跑；spike 结论明确；API 文档评审通过。

### M1 — 编辑内核骨架与增量视图（3 周）

- **WP1.1 CursorCollection**：参照 `common/cursor/cursorCollection.ts`、`cursor.ts`，实现多光标开集、
  主光标、方向、列记忆、规范化、重叠合并、读选区；先做单测，不接 UI。
- **WP1.2 命令与快捷键基础设施**：命令注册表、ID 常量、`EditorCommand`、参数与返回值、
  context key 服务、快捷键解析（含 when 表达式）、平台默认键位；首批接入现有导航键与全选/复制粘贴
  占位命令。
- **WP1.3 EditorController**：模型/光标/选项/命令/焦点/滚动通知的唯一状态入口；一次性编辑事务；
  `executeCommand`；控制器级事件；`dispose` 语义。纯 Dart，可无 Widget 测试。
- **WP1.4 模型编辑事务**：完善 `Document.pushEditOperations` 的编辑器契约——编辑来源、选区计算、
  撤销分组、版本号、装饰/折叠更新；**撤销/重做恢复选区**（现有只 restore text）。
- **WP1.5 增量 ViewModel / ViewLayout**：替换 eager 重建。实现行投影（折叠/折行）、`ViewModelLines`、
  行高前缀和（`LinesLayout`）、内容尺寸、滚动偏移、模型↔视图坐标转换；编辑只失效受影响区间。
  现有 `view_layout.dart`/`view_model.dart` 重构，保持只读路径行为。
- **WP1.6 Widget 接入**：`MonacoEditorView` 改由 controller 驱动，移除 `State` 内的光标/键位逻辑；
  现有层继续渲染，但通过事件失效。抽出内部 `EditorSurface`；`SemiCodeView` 变成只读 controller
  的薄外观，公开 API 不变。
- **源码参考**：`common/cursor/*`、`common/viewModel/*`、`common/viewLayout/*`、`browser/coreCommands.ts`、
  `common/viewModelEventDispatcher.ts`、`common/model/textModel.ts`。
- **验收**：现有 monaco 测试保持全绿；controller 单测覆盖光标/命令/撤销；100k 行按一次键不再全量重建
  （基准验证）；旧键位行为不回归。

### M2 — 输入、IME、剪贴板、基础编辑（3 周）

- **WP2.1 TextInputBridge**：`TextInputClient` 实现与连接生命周期（获得/失去焦点、关闭、错误）；
  `updateEditingValue` → 与模型镜像比较 → 生成编辑；`setEditingState`/选区同步；配置禁用自动更正/
  拼写建议；获取 caret rect 供候选框定位。
- **WP2.2 硬件键盘输入**：不经过 IME 的字符键入、死键、emoji、多键事件；与 TextInputBridge 去重，
  避免重复插入；命令键优先级。
- **WP2.3 IME 组合**：组合区间显示下划线；组合中不写入 undo（提交时合并）；组合刷新/取消/选区交互；
  平台差异（macOS、Web、Windows、Linux）在测试矩阵里逐项验证。
- **WP2.4 剪贴板**：copy/cut/paste、多选区、空选区整行复制语义、换行规范化、粘贴后光标；后续
  （M3）再做缩进保留。
- **WP2.5 基础编辑命令**：插入/替换选区、回车、退格/删除（字符/整行）、Tab、撤销/重做、全选；
  自动滚到光标、闪烁重置、只读模式；`overtype` 先留接口。
- **WP2.6 渲染与语义**：组合下划线、编辑后选择/光标同步、焦点态；最小 Semantics（文本内容与焦点）。
- **验收**：假 IME Widget 测试覆盖组合提交/取消/替换；真实 macOS 与 Web 手动矩阵通过；
  连续输入合并 undo；撤销恢复选区；剪贴板与只读模式正确；现有测试无回归。

### M3 — 语言配置与编辑行为（3 周）

- **WP3.1 LanguageConfiguration**：移植注释（行/块）、括号对、autoClosingPairs、surroundingPairs、
  缩进规则、onEnterRules、wordPattern；注册语言配置与默认配置；与 TextMate 语言注册对接。
- **WP3.2 缩进**：tabSize/insertSpaces、缩进/反缩进行、自动缩进（none/keep/brackets/advanced/full）、
  onEnterRules、粘贴保留缩进、trim trailing whitespace、insert final newline。
- **WP3.3 自动闭合**：括号/引号补全、跳过闭合符、成对删除、选中包裹、overtype、before whitespace 策略。
- **WP3.4 注释**：切换行注释、添加/移除行注释、块注释、空行处理。
- **WP3.5 行级命令**：插入行（上/下）、删除行、移动/复制行、合并行、转置、排序（升/降）、
  去重行、反转行、删除左侧/右侧、trim 行尾、大小写转换（upper/lower/title/snake/camel/pascal/kebab）、
  复制选区、删除重复行。
- **WP3.6 词级命令**：按词移动/选择/删除、按词部分（camelCase/snake_case）操作、分隔符配置。
- **WP3.7 光标操作**：上下移动/复制行、转置字符、拖动行（若 Monaco 对应行为需要）。
- **验收**：每种命令有行为测试；至少用 3 种语言配置（plaintext / dart / json）验证配置差异；
  快捷键与 Monaco 默认映射对照表逐项核对。

### M4 — 查找/替换、折叠、聚焦高亮（2.5 周）

- **WP4.1 Find 模型与语义**：查找选项（大小写、全词、正则、查找选区）、多行/零宽/捕获组、替换
  字符串；复用 `text_model_search.dart` 并补齐替换与选区范围；JS 正则语义用现有 `VscodeRegex`
  包装并测试边界。
- **WP4.2 查找栏 UI**：Monaco 风格覆盖式查找/替换控件、按钮、匹配计数、快捷键
  （Ctrl/Cmd+F、H、F3/Shift+F3、Alt+Enter 全选匹配、Esc）、从选区 seed、搜索历史（内存/存储服务）。
- **WP4.3 匹配高亮与导航**：全部匹配/当前匹配装饰、滚动到匹配、循环查找、概览标尺标记（若 M6 前
  没有概览标尺则先只做文本装饰）。
- **WP4.4 替换**：单个/全部、正则捕获组、替换后选区与 undo 分组、选区保持。
- **WP4.5 折叠**：折叠 provider（先缩进折叠，后接 TextMate/syntax 范围）、隐藏区域同步、gutter 折叠
  控件、折叠/展开/全部/按层级/递归折叠命令、折叠高亮、折叠区编辑边界、`unfoldOnClickAfterEndOfLine`。
- **WP4.6 其他高亮/导航**：括号匹配高亮与跳转、选中词高亮、goto line（Ctrl/Cmd+G）、
  不可见字符/Unicode 高亮可延后到 M6。
- **验收**：1 万命中查找无明显卡顿（基准）；正则与零宽用例；折叠区域内外编辑不越界；
  查找/折叠命令可通过命令 ID 调用。

### M5 — 多光标与选区智能（2 周）

- **WP5.1 多光标交互**：添加上/下光标、Alt/Ctrl+点击、列选择、选择下/上一个匹配、全选匹配、
  Ctrl/Cmd+D、添加选区到下一个查找匹配、光标撤销/重做、移除次级光标、拖动多光标。
- **WP5.2 多光标编辑语义**：每个光标生成编辑、重叠/相邻编辑合并规则、undo 合并、多选区剪贴板、
  选区规范化。
- **WP5.3 选区智能**：按括号/词/缩进扩展与收缩（smart select）、行选择、全选、扩展行选区；
  `selectionRangeProvider` 接口预留给 M10。
- **验收**：Monaco 多光标命令清单中的核心命令均有测试；多光标输入/删除/粘贴行为一致；
  单光标路径不回归。

### M6 — 视图与交互完备度（3 周）

- **WP6.1 选项体系**：集中 `EditorOptions`（约 50–60 个首批选项：字体/行高、tab、折行、光标、
  选区、行号、渲染空白、当前行、滚动条、滚动、鼠标滚轮、缩进、自动闭合、注释、多光标等），
  默认值/校验/语言覆盖；选项变更事件驱动重绘。
- **WP6.2 关键 ViewPart**：glyph margin、行装饰、行号模式（on/off/relative/interval/custom）、
  边距、overview ruler、rulers、whitespace、renderLineHighlight、scroll decoration、word wrap indicator、
  placeholder text、long lines、控制字符/Unicode 高亮、unusual line terminators、bracket match 指示。
- **WP6.3 扩展视图 API**：view zone、content widget、overlay widget、block decoration、注入文本、
  可变行高（按测量高度同步布局）；模型坐标到像素的 API 与滚动/可见性通知。
- **WP6.4 minimap + sticky scroll**：minimap 行/token 绘制、滑块、点击/拖动导航；sticky scroll 根据
  折叠/语法/缩进选择惰性行、浮层显示与交互。
- **WP6.5 输入周边**：右键菜单与动作菜单、拖放文本、拖入编辑器（先用纯文本，provider 延后）、
  中键行为、滚轮缩放、平滑滚动、字号缩放命令、automaticLayout。
- **WP6.6 可访问性基础**：Semantics 文本/命令/控件可被读屏发现；完整屏幕阅读器模式不在本轮。
- **验收**：金图/Widget 测试覆盖主要 view part；选项变更即时生效；10 万行滚动与编辑基准达标；
  minimap/sticky scroll 在 10 万行下可用。

### M7 — 语言平台基础 + 标记 + hover（3.5 周）

- **WP7.1 模型与基础服务**：`TextModelService`（URI/多模型/语言关联/创建释放/事件）、
  标记服务（owner、severity、tags、变更事件）、配置服务（语言/资源覆盖）、存储服务、通知服务、
  editor opener / link opener 接口；模型→标记装饰同步。
- **WP7.2 Provider 基础设施**：`LanguageFeatureRegistry`（选择器、注册/注销、优先级）、请求调度
  （去抖、取消令牌、版本校验、异常隔离、过期丢弃）、provider 接口类型定义；覆盖 27 类注册入口，
  未接入的可以先入表。
- **WP7.3 标记渲染**：波浪下划线/严重级别样式、行尾/概览标尺标记、标记 hover 文本、标记变更通知；
  与 hover/问题导航的接口。
- **WP7.4 Hover**：Provider 接口、Markdown 内容、异步加载态、多个 provider 合并、锚定浮层
  （优先实现不依赖 DOM 的定位：行/列 → 像素）、延迟/隐藏/滚动语义。
- **WP7.5 共享浮层/列表基础**：QuickInput/列表组件（用于 goto line 升级、symbols、命令面板）、
  锚定层、Markdown 渲染（代码块/内联代码/链接），供后续 suggest/hover/rename 共用。
- **验收**：provider 生命周期/取消/错误隔离有单测；hover 浮层在滚动、缩放、折行下定位正确；
  标记与模型编辑同步；goto line 用新 QuickInput 实现。

### M8 — 补全、签名帮助、snippet（4 周）

- **WP8.1 Snippet 引擎**：语法解析、tab stop、占位符镜像、变量（`TM_SELECTED_TEXT` 等）、
  变换（如有余力）、嵌套 snippet、转义、与 undo 合并；纯 Dart 单测。
- **WP8.2 补全模型**：provider 结果适配（insertText/range/textEdit、filterText、commitCharacters、
  sortText、preselect、incomplete）、触发字符、quick suggestions、缓存/resolve、模糊过滤排序、
  详情请求、取消与版本校验。
- **WP8.3 Suggest Widget**：列表、图标、筛选、键盘导航（上下/Enter/Tab/Esc/Ctrl+Space）、选中详情、
  可滚动、位置随光标/折行更新、aria 语义；接受后应用 snippet/textEdit。
- **WP8.4 签名帮助**：provider、触发字符、重载切换、参数高亮、锚定显示；parameter hints 作为后续可选项。
- **验收**：补全 Widget 测试覆盖键盘操作与提交；snippet 单测覆盖占位符/变量/嵌套；补全不会阻塞输入；
  未知/过期 provider 结果不污染 UI。

### M9 — 导航、重命名、格式化、Code Action、符号（3 周）

- **WP9.1 导航**：定义/声明/类型定义/实现/引用的 provider；单结果直接跳转、多结果 QuickPick；
  引用查找面板/peek 轻量版；链接 provider 的 token 化可点击链接；打开器（跳转到外部位置）。
- **WP9.2 符号**：document/workspace symbol provider、QuickPick、outline 入口（宿主可自建面板）。
- **WP9.3 重命名**：rename provider、校验/冲突处理、重命名输入框、documents edits 应用（宿主回调）、
  拒绝/错误提示。
- **WP9.4 格式化**：文档/范围/输入时格式化、formatOnType/Paste、格式化冲突选择（多个 provider）、
  编辑合并进 undo。
- **WP9.5 Code Action**：code action provider、lightbulb、动作菜单、quick fix、命令型/编辑型 action、
  组织导入/源码操作（由 provider 决定）；与诊断标记联动。
- **WP9.6 高亮/编辑辅助**：文档高亮（当前词出现位置）与重命名/引用高亮联动；in-place replace（可选）。
- **验收**：各 provider 接口有 mock 驱动测试；多结果选择、取消、过期结果不崩溃；格式化与重命名
  修改可一步撤销。

### M10 — 高级语言特性（4 周）

- **WP10.1 Semantic tokens**：document/range provider、legend、编码 token、着色与增量化。
- **WP10.2 Inlay hints**：provider、行内渲染、布局宽度/命中、开关命令。
- **WP10.3 Code lens**：provider、渲染、resolve、命令触发。
- **WP10.4 Links**：链接 provider、点击态/下划线、打开器。
- **WP10.5 Color**：color provider、装饰、拾色器（简化版 HSV/RGB/Hex）、修改回写。
- **WP10.6 Inline completions**：provider、ghost text 渲染、接受/部分接受/拒绝、触发与生命周期；
  这是单体量最大、交互最复杂的 contrib，先做可用子集。
- **WP10.7 Linked editing、selection range、document highlight、new symbol names**：按实际需求
  逐项接入；selection range 接入 M5 的 smart select。
- **WP10.8 LSP 适配器（可选，M10 之外 +2–3 周）**：LSP client 结果 → provider 接口的适配层；
  传输/进程由宿主负责；覆盖补全、hover、定义、引用、诊断、格式化、重命名、code action、符号、
  semantic tokens、inlay hints。
- **验收**：每个特性独立 demo + 测试；inline completion 不明显影响输入延迟；所有异步结果带版本校验。

### M11 — 可编辑 diff、公开 API 与收尾（4 周）

- **WP11.1 可编辑 diff**：双 controller 同步、行映射、未改动区域隐藏/展开、接受/拒绝块、内联模式、
  滚动同步、编辑后去抖重算、光标保持；diff 选项（ignoreTrimWhitespace、renderSideBySide 等）。
- **WP11.2 多文件 diff**：Monaco 有 MultiDiffEditor；本轮不做，作为后续扩展点。
- **WP11.3 独立公开 API**：`lib/monaco_editor.dart` 导出 controller/widget/模型服务/主题/命令/标记/
  分词 API；`registerCommand`、`addEditorAction`、`addKeybindingRule(s)`、`createModel` 等门面；
  所有权与 dispose 规则写入文档。
- **WP11.4 文档与示例**：example 增加可编辑 demo、find/多光标/multi-cursor、可编辑 diff、
  语言 provider mock demo；README 更新支持矩阵与已知限制。
- **WP11.5 硬化**：单元/Widget/金图/性能门槛全覆盖；异常输入与生命周期（dispose 顺序、模型切换、
  连接丢失）；内存与缓存上限；平台矩阵；changelog。
- **验收**：发布检查表全过；示例可离线运行；性能门槛进入 CI；公开 API 文档完成。

### 排期总表

| 里程碑 | 工期 | 累计 | 主要产出 |
|---|---:|---:|---|
| M0 | 1 周 | 1 | 对拍清单、基准、IME spike、API 定稿 |
| M1 | 3 周 | 4 | CursorCollection、命令层、Controller、增量 ViewModel |
| M2 | 3 周 | 7 | IME、剪贴板、基础编辑 |
| M3 | 3 周 | 10 | 语言配置、缩进、括号、注释、行/词/光标操作 |
| M4 | 2.5 周 | 12.5 | 查找替换、折叠、括号匹配、goto line |
| M5 | 2 周 | 14.5 | 多光标、smart select |
| M6 | 3 周 | 17.5 | 视图完备、minimap、sticky scroll、选项体系 |
| M7 | 3.5 周 | 21 | 模型/标记服务、provider 平台、hover |
| M8 | 4 周 | 25 | snippet、补全、签名帮助 |
| M9 | 3 周 | 28 | 导航、符号、重命名、格式化、code action |
| M10 | 4 周 | 32 | advanced providers（含 inline completions） |
| M11 | 4 周 | 36 | 可编辑 diff、公开 API、文档与硬化 |

**交付切点**：
- **M0–M4（12.5 周）** = 可用的可编辑代码编辑器（编辑、IME、find、折叠、缩进/括号/注释），不含多光标；
- **M0–M5（14.5 周）** = 推荐的最低完整编辑体验；
- **M0–M6（17.5 周）** = 桌面查看/编辑体验较完整，可先发布；
- **M0–M10（32 周）** = 加上语言 provider 平台，可接 LSP；
- **M0–M11（36 周）** = 加上可编辑 diff 与正式对外 API。

估算是工程时间，不包含调研中的平台障碍导致的等待。实际开始前建议用 M0 的 spike 重新校准 M2。

---

## 6. 测试、性能与质量策略

1. **纯逻辑单测**（占大头）：model/undo/cursor/commands/search/folding/language config/provider 调度，
   全部不依赖 Flutter。随机编辑 + undo/redo 还原原文与版本号的不变量测试；光标规范化/合并的
   property test。
2. **行为对照用例**：从 Monaco 自身测试（219 个文件 / 8.5 万行）中挑选**语义用例**改写为 Dart 测试，
   重点是光标移动矩阵、删除/输入、选区保持、换行/缩进、多光标合并、查找边界；**不做 v1 那种
   全量 TS 真值录制**，只保留疑难行为的轻量 fixture。
3. **Widget/交互测试**：假 `TextInputClient`/IME 注入、鼠标与键盘事件、平台修饰键表、金图；
   find/suggest/hover/rename 浮层的定位与键盘用例。
4. **平台矩阵**：优先 macOS + Web；Windows/Linux 随后；每个平台验证 IME、剪贴板、修饰键、字体度量。
   测试里用可替换的平台抽象，CI 至少跑 Linux/Web（视项目 CI 条件）+ 本地 macOS 手测。
5. **性能基准与门槛**：M0 建立基准，M1 后每次里程碑跑：打开/首帧、连续输入延迟、滚动帧时间、
   分词增量、查找、内存；阈值按 M0 实测锁定，CI 慢环境用相对回归阈值或单独 job。
6. **对拍看板**：`docs/monaco_parity/` 中记录"选项/命令/provider/viewPart"支持状态，
   每个里程碑更新；避免"以为支持了其实没有"。
7. **提交前检查**：`dart analyze`、`dart format --set-exit-if-changed`、单测、示例编译；
   纯 Dart 层不得 import Flutter（可用 CI 检查）。

---

## 7. 风险与待决事项

| 风险/事项 | 影响 | 应对 |
|---|---|---|
| Flutter 各平台 IME/`TextInputClient` 行为差异 | 高 | M0 spike 先验证 macOS + Web；输入层隔离在 `input/`；必要时平台插件或回退到硬件键事件；保留真实平台手测矩阵 |
| 每次编辑重建 ViewModel | 高 | M1 作为硬性前置；性能基准与"不得全量重建"测试；不要先把编辑接到 eager 实现上 |
| 光标/撤销语义细节多 | 中高 | 复用 Monaco 测试用例做语义对照；先做 CursorCollection 单测再接 UI；编辑事务统一入口 |
| 语言平台吞掉大部分预算 | 高 | 分层 T2 独立决策；provider 底座 + 共享 UI 先行；跳过/延后 inline completions 等大模块 |
| CJK/emoji/组合字符/制表符的列与测量 | 中高 | 统一 UTF-16 列语义与坐标转换；M0–M2 建测试矩阵；折行先等宽后测量宽度 |
| 与现有只读 API 不兼容 | 中 | `SemiCodeView` 保持行为；新 controller 层逐步替换内部状态；现有 monaco 测试作为回归网 |
| 公开 API 过早冻结/反复 | 中 | M0 API 文档评审；M1 后只加不改语义；独立 barrel 导出隔离 |
| 性能优化导致实现复杂 | 中 | 先正确后优化，但增量 ViewModel 必须早做；基准 + 剖析驱动，不做猜测性优化 |
| 缺少上游语言服务 | 中 | 明确只做 provider 平台，不实现 TS/JSON 等语言服务；LSP 适配器可选 |

**开始前需要拍板的三件事**：

1. 公开入口：`SemiCodeEditor` 新 Widget + `MonacoEditorController`（推荐），还是给 `SemiCodeView` 加
   `readOnly` 开关？两者可以并存但控制器仍需要。
2. 是否把可编辑编辑器作为独立导出 barrel/独立 package，还是继续挂在主 barrel？推荐独立 barrel
   `lib/monaco_editor.dart`，主 barrel 暂保留只读导出。
3. 本轮是否包含 T2 语言平台与 M11 可编辑 diff；若只做编辑器，停在 M6，预算约 17.5 周。

---

## 8. 附录：源码阅读清单与 provider 清单

### 8.1 关键源码文件（继续深入时先读这些）

- 模型：`src/vs/editor/common/model/textModel.ts`、`common/model.ts`、`common/model/textModelParts` 相关、
  `common/model/textModelSearch.ts`、`common/model/indentationGuesser.ts`
- 光标：`common/cursor/cursorCollection.ts`、`cursorMoveCommands.ts`、`cursorTypeOperations.ts`、
  `cursorDeleteOperations.ts`、`cursorWordOperations.ts`
- 命令/键位：`browser/coreCommands.ts`、`browser/editorExtensions.ts`、`contrib/*/browser/*.ts` 的
  `registerEditorAction`/`primary`
- 选项：`common/config/editorOptions.ts`（180 项）
- 视图模型：`common/viewModel/viewModelImpl.ts`、`modelLineProjection.ts`、
  `monospaceLineBreaksComputer.ts`、`common/viewLayout/linesLayout.ts`
- 输入：`browser/controller/editContext/textArea/textAreaEditContext.ts`、
  `editContext/native/nativeEditContext.ts`、`editContext/clipboardUtils.ts`
- 视图部件：`browser/viewParts/viewLines/`、`viewCursors/`、`selections/`、`minimap/`、
  `overviewRuler/`、`lineNumbers/`、`currentLineHighlight/`、`indentGuides/`、`glyphMargin/`、
  `whitespace/`、`decorations/`、`contentWidgets/`、`overlayWidgets/`、`viewZones/`
- 语言平台：`common/languages.ts`、`common/services/languageFeaturesService.ts`、
  `common/languageFeatureRegistry.ts`、`common/services/markerDecorationsService.ts`、
  `standalone/browser/standaloneLanguages.ts`、`standalone/browser/standaloneEditor.ts`
- contrib 重点：`contrib/find/`、`contrib/folding/`、`contrib/multicursor/`、`contrib/comment/`、
  `contrib/linesOperations/`、`contrib/wordOperations/`、`contrib/snippet/`、`contrib/suggest/`、
  `contrib/hover/`、`contrib/codeAction/`、`contrib/gotoSymbol/`、`contrib/rename/`、`contrib/format/`
- 公开 API：`$HOME/Documents/Code/Html/vscode/src/vs/monaco.d.ts`（8,789 行）与
  `$HOME/Documents/Code/Html/monaco-editor/node_modules/monaco-editor-core/monaco.d.ts`

### 8.2 27 类语言 provider 注册入口

`registerTokensProvider`（两组）、`registerDocumentSemanticTokensProvider`、
`registerDocumentRangeSemanticTokensProvider`、`registerCompletionItemProvider`、
`registerHoverProvider`、`registerSignatureHelpProvider`、`registerDefinitionProvider`、
`registerDeclarationProvider`、`registerTypeDefinitionProvider`、`registerImplementationProvider`、
`registerReferenceProvider`、`registerDocumentHighlightProvider`、`registerDocumentSymbolProvider`、
`registerRenameProvider`、`registerNewSymbolNameProvider`、`registerDocumentFormattingEditProvider`、
`registerDocumentRangeFormattingEditProvider`、`registerOnTypeFormattingEditProvider`、
`registerCodeActionProvider`、`registerCodeLensProvider`、`registerColorProvider`、
`registerLinkProvider`、`registerFoldingRangeProvider`、`registerSelectionRangeProvider`、
`registerLinkedEditingRangeProvider`、`registerInlineCompletionsProvider`、`registerInlayHintsProvider`。

### 8.3 默认快捷键提取方式

- `browser/coreCommands.ts` 中的 `MOVE_*`、选择扩展、撤销/重做、复制粘贴等；
- 各 contrib 的 `KeybindingWeight` + `primary`/`secondary`/`mac`/`win`/`linux` 字段；
- `standalone` 的 `addKeybindingRule(s)` 公共接口；
- 生成一张 `commandId × platform × key` 表，作为 M1/M3 的实现清单与回归依据。
