# Monaco 对拍状态（手工维护）

> 最后更新：2026-12-16（M0/M1 完成，M2 进行中；折叠/折行/多 change 增量与可变行高 ViewLayout 按决策推迟到 M6）。状态取值：`未开始` / `部分` / `已支持`。
> 自动清单见同目录的 `options.md`、`commands.md`、`contribs.md`、`view_parts.md`、`providers.md`。
> 每完成一个里程碑更新一次本表；不要用自动生成脚本覆盖本文件。
>
> **2026-12-16 上游对齐修订**：本表的“已支持/部分”与实现存在漂移（见
> `docs/monaco_upstream_appearance_behavior_diff.md`）。新的逐条 backlog 在
> `docs/monaco_parity/gaps.md`，对齐计划在 `docs/monaco_upstream_parity_plan.md`；
> 本表将在 M8 按实际代码重新校准，期间以 gaps.md 的 `verified` 状态为准。

## 编辑内核

| 领域 | 上游参考 | 当前状态 | 目标里程碑 |
|---|---|---|---|
| 文本模型、piece tree、撤销/重做 | `common/model/textModel.ts` | 已支持（controller 层撤销恢复选区） | 已有 / M1 |
| 多光标模型 CursorCollection | `common/cursor/cursorCollection.ts` | 部分（集合/移动/合并/基础增删已做；多光标交互未接） | M1 |
| 命令、快捷键、context key | `common/commands`、`browser/coreCommands.ts` | 已支持（命令表、默认键位解析、`when` 表达式、Flutter 键映射、只读拒绝；公开 `addCommand`/`addKeybindingRule` 扩展点留待 M3） | M1 |
| 控制器与公开 API | `browser/widget/codeEditor` | 已支持（`MonacoEditorController` / `MonacoEditorOptions` / `SemiCodeEditor` / `lib/monaco_editor.dart`；输入桥 M2） | M1 |
| 文本输入、IME/composition、剪贴板 | `browser/controller/editContext` | 部分（`EditorInputBridge`：焦点连接、平台输入 diff、composition 临时文本与提交合并 undo、newline、preedit 高亮；剪贴板与 delete/backspace 命令未做） | M2 |
| 剪贴板（copy/cut/paste） | `contrib/clipboard`、`browser/controller/editContext/clipboardUtils.ts` | 已支持（controller 命令 + `MonacoClipboard` seam，空选区整行复制/剪切、多光标粘贴；未做语法高亮复制） | M2 |
| 语言配置与自动缩进/括号/注释/行/词操作 | `common/languages`、`contrib/comment`、`contrib/indentation`、`contrib/linesOperations`、`contrib/wordOperations` | 部分（配置注册表；行注释；回车自动缩进 + onEnter 基础版；自动闭合/行操作未做） | M3 |
| 查找/替换 | `contrib/find` | 部分（FindController + 查找栏 UI、匹配高亮、替换/undo、Ctrl+F/F3/Esc、选区预填；查找选区范围与查找历史已支持） | M4 |
| 折叠交互与 provider | `contrib/folding` | 部分（静态折叠模型 + 渲染） | M4 |
| 多光标、smart select | `contrib/multicursor`、`common/cursor` | 部分（多光标添加/上下/匹配选择/全选匹配/Alt+点击/cursorUndo、键盘列选择、Alt+拖拽列选择、smart select 已支持；拖拽多光标细节未做） | M5 |

## 视图与交互

| 领域 | 上游参考 | 当前状态 | 目标里程碑 |
|---|---|---|---|
| 增量 ViewModel / ViewLayout / 坐标转换 | `common/viewModel`、`common/viewLayout` | 部分（identity 无折叠/折行/单 change 增量；折叠/折行/多 change 仍全量重建，ViewLayout 内容尺寸仍直接由 ViewModel 行数导出） | M1 |
| 现有图层（行/选区/光标/装饰/缩进参考线等） | `browser/viewParts` | 部分 | 已有 / M6 扩展 |
| 行号栏、滚动条、当前行高亮 | `browser/viewParts/lineNumbers` 等 | 已支持 | 已有 |
| 选项体系（180 个选项） | `common/config/editorOptions.ts` | 部分（核心输入/显示/缩进/自动闭合/placeholder/rulers 已接入；其余批量迁移中） | M1 起步 / M6 批量 |
| glyph margin、overview ruler、minimap、whitespace、rulers、sticky scroll、view zone、content/overlay widget、block decoration 等 | `browser/viewParts/*` | 部分（placeholder、rulers、轻量 minimap、overview-ruler 标记、glyph margin、whitespace、sticky scroll 已支持；其余未做） | M6 |
| 右键菜单、拖放、滚轮缩放、可访问性基础 | `browser/controller`、`contrib/contextmenu`、`contrib/dnd` | 未开始 | M6 |

## 语言平台

| 领域 | 上游参考 | 当前状态 | 目标里程碑 |
|---|---|---|---|
| TextMate 分词与主题 | `textmate/`（vscode-textmate 移植） | 已支持 | 已有 |
| 多模型/标记/配置/存储/通知服务 | `common/services` | 部分（`MarkerService` owner-scoped 数据与通知；多模型/配置/存储/通知未做） | M7 |
| Provider 注册与请求调度（27 类注册接口） | `common/languages.ts`、`languageFeatureRegistry.ts` | 部分（`LanguageFeatureRegistry` + 取消令牌；feature services 未接） | M7 |
| 诊断标记渲染 | `common/services/markerDecorationsService.ts` | 部分（MarkerService 标记以 underline 装饰和滚动条 overview 标记渲染；波浪线/hover 未做） | M7 |
| Hover | `contrib/hover` | 部分（HoverService provider 优先级/异常隔离 + mouse hover 延迟浮层，基础 markdown 文本；多 provider 合并/hover 范围未做） | M7 |
| Completion / Suggest | `contrib/suggest` | 部分（CompletionService/CompletionItem/CompletionList + 多 provider 合并与异常隔离；suggest 列表（150ms 延迟、前缀过滤、sortText 排序、上下选择、Enter 提交）；选中项文档详情已做；触发字符/图标未做） | M8 |
| Snippet | `contrib/snippet` | 部分（parser + SnippetSession：tracked range、Tab/Shift+Tab 跳转、suggest 集成；变量替换已做；占位符镜像/transform 未做） | M8 |
| Signature help | `contrib/parameterHints` | 部分（SignatureHelpService/Provider + 基础浮层，Esc 关闭；参数高亮/重载切换未做） | M8 |
| 定义/引用/符号/重命名/格式化/Code Action | `contrib/gotoSymbol`、`contrib/rename`、`contrib/format`、`contrib/codeAction` | 部分（formatDocument 命令；Definition/Reference/Rename/CodeAction/DocumentSymbol 服务基础；UI 未做） | M9 |
| Semantic tokens、inlay hints、code lens、links、color、inline completions、linked editing、selection range | `contrib/semanticTokens`、`contrib/inlayHints` 等 | 未开始 | M10 |

## Diff 与公开 API

| 领域 | 上游参考 | 当前状态 | 目标里程碑 |
|---|---|---|---|
| Myers/启发式 diff 算法 | `common/diff` | 已支持 | 已有 |
| 只读 diff 编辑器 | `contrib/diffEditor` | 已支持（双栏/内联） | 已有 |
| 可编辑 diff、接受/拒绝、自动重算 | `browser/widget/diffEditor` | 未开始 | M11 |
| standalone 公共 API（模型/命令/主题/标记/分词） | `standalone/browser/standalone*.ts` | 部分（少量 Widget 参数） | M11 |
| `SemiCodeView` 保持公开 API、改为共享内核只读外观 | — | 已支持（公开 API 不变；内部改为 controller + 共享 View/键位，布局与高亮策略仍自持） | M1 |

## M0 已完成项

- [x] 基线：测试、analyze、性能基准（`docs/monaco_editor_baseline.md`）
- [x] 对拍清单生成器（`tool/monaco_parity/extract.py`）与清单（`docs/monaco_parity/`）
- [x] IME `TextInputClient` 最小可行性 spike（Widget 测试级）
- [ ] 真实平台 IME 手测（macOS/Web 等，M2 开始前完成）
- [x] API 规格（`docs/monaco_editor_api.md`）

## M1 清单

- [x] `CursorCollection` + 移动/选区扩展/合并/基础增删（纯 Dart 单测 10 个）
- [x] `MonacoEditorController` + `MonacoEditorOptions` + 公开 barrel
- [x] 内置导航/全选/undo/redo 命令与 `executeCommand`；只读命令拒绝
- [x] controller 层撤销恢复选区（`Document` 事件携带的 resultingSelection）
- [x] 快捷键解析、context key / `when` 表达式、默认键位表、Flutter 键盘映射
- [x] `SemiCodeEditor` M1 骨架（controller-backed；文本输入在 M2）
- [x] `SemiCodeView` 改为 controller 只读外观，公开 API 不变
- [x] `MonacoEditorView` 支持 controller、键位经命令表、双向选区同步（无 controller 的旧路径保留）
- [x] `ViewModel` identity 投影增量更新（仅无折叠/无折行/单 change；已对比全量重建）
- [ ] 折叠/折行/多 change 的增量 ViewModel；ViewLayout 增量内容尺寸（**2026-12-16 决策：推迟到 M6**）
- [ ] 可选的公开命令/快捷键注册扩展点（API 文档约定 M3 冻结）

## M2 进行中

- [x] `MonacoEditorController.applyTextInput`：平台编辑值 → 最小模型编辑、选区、userInitiated
- [x] `EditorInputBridge`：焦点连接/断开、编辑值镜像、IME composition 临时文本、提交合并 undo、newline
- [x] `SemiCodeEditor` 接入输入桥与 preedit 高亮
- [x] 剪贴板 copy/cut/paste 命令（`MonacoClipboard` seam、空选区整行、多光标粘贴）
- [x] 退格/删除（deleteLeft/deleteRight，含选区删除）
- [x] 按词删除（deleteWordLeft/deleteWordRight）与基础 Tab（insertSpaces/tabSize，未做选区整行缩进）
- [x] 可编辑示例页 `example/lib/pages/code_editor.dart`
- [x] overtype（`options.overtype` / toggleOvertypeInsertMode，输入桥替换右侧字符）
- [ ] 整行删除/缩进等（归 M3）
- [ ] 真实 macOS/Web IME 手测并记录（M0 遗留；已提供示例页）
- [x] 组合输入取消/回滚的 Widget 测试
- [ ] 组合输入各平台差异矩阵

## M3 进行中

- [x] `LanguageConfiguration` 数据结构与注册表（comments/brackets/autoClosingPairs/indentationRules 声明）
- [x] 默认 dart / json / javascript / typescript 配置；支持 controller 注入自定义注册表
- [x] 行注释命令 `editor.action.commentLine` / `addCommentLine` / `removeCommentLine`（Ctrl/Cmd+/ 绑定）
- [x] 自动缩进（回车继承缩进、括号后缩进、onEnterRules 基础版；`insertNewline` 命令）
- [x] 自动闭合/跳过闭合符/成对删除/选区包裹（仅 autoClosingPairs 默认行为，未做选项开关/前置空白策略）
- [x] 块注释（editor.action.blockComment，选区包裹/解包、空选区插入空对）
- [x] 整行缩进/反缩进（indentLines/outdentLines、Tab 选区缩进、Shift+Tab outdent）
- [x] 行操作：移动/复制/删除/合并/排序/大小写/去重/反转、duplicateSelection、transpose 已支持
- [ ] 词操作与光标操作命令补齐

## M4 进行中

- [x] `FindController`：复用 TextModelSearch，大小写/全词/正则、上/下一个、循环查找
- [x] 替换当前 / 替换全部（捕获组展开，单步 undo）
- [x] 内容变化自动重算匹配
- [x] 查找栏 UI（输入、计数、选项、上/下、替换控件）
- [x] 匹配高亮（全部/当前）与滚动定位
- [x] 选区预填
- [x] 快捷键（Ctrl/Cmd+F、H、F3、Esc）接入
- [x] 查找选区范围（查找栏“选区”开关）
- [x] 查找历史（最多 20 条，查找栏“历史”按钮循环）

## M5 进行中

- [x] `editor.action.insertCursorAbove` / `insertCursorBelow`
- [x] `editor.action.addSelectionToNextFindMatch` / `addSelectionToPreviousFindMatch`
- [x] `editor.action.selectHighlights`
- [x] `cursorUndo` / `cursorRedo`（多光标选择命令历史）
- [x] Alt/Option+点击添加光标
- [x] 键盘列选择（cursorColumnSelectUp/Down/PageUp/PageDown）
- [x] 行尾多光标（insertCursorAtEndOfEachLineSelected）
- [x] Alt/Option+拖拽列选择（每行同一列范围内建立选区）
- [x] smart select（word → 行 → 含换行行 → 文档；shrink 依据操作历史）
- [ ] 多光标列记忆/重叠合并的边界完善

## M6 进行中

- [x] 选项：autoIndent / autoClosingBrackets / placeholder / rulers
- [x] placeholder 文本（空文档时显示）
- [x] 垂直 rulers（按列绘制，随水平滚动）
- [x] 轻量 minimap（采样行条 + 视口滑块 + 点击跳转）
- [x] overview-ruler 标记（滚动条轨道上的查找匹配标记）
- [x] glyph margin（`EditorGlyphMargin` + `glyphMarkers`）
- [x] whitespace（空格/Tab 可见字符）
- [x] sticky scroll（缩进祖先行，最多 3 行）
- [x] content widget（简化：模型位置锚定、随滚动）
- [x] overlay widget（视口对齐 + 偏移）
- [x] goto line（Ctrl/Cmd+G，行号输入与滚动定位）
- [ ] view zone / block decoration
- [x] 基础右键菜单（撤销/重做/剪切/复制/粘贴/全选）
- [x] Ctrl/Cmd+滚轮缩放（mouseWheelZoom）
- [x] 拖放文本（DragTarget 接收 String 并插入当前选区）
- [ ] 右键菜单完整项/自定义
- [x] 可访问性基础（编辑区 Semantics value/textField/multiline/readOnly）

## M7 进行中

- [x] `LanguageFeatureRegistry`（按 languageId/正则选择、优先级、注册注销）
- [x] `CancellationToken` / `CancellationTokenSource`
- [x] `MarkerService`（按 model/owner 存储、替换、移除、严重级别过滤、变更通知）
- [x] Hover feature service + 浮层（300ms 延迟，纯文本）
- [ ] 其他 feature service（completion/diagnostics/…）
- [x] 标记的 underline + 滚动条 overview 渲染
- [ ] 波浪线样式与 hover 集成
- [ ] 多模型/配置/存储/通知服务

## M8 进行中

- [x] `CompletionService` / `CompletionProvider` / `CompletionItem` / `CompletionList`
- [x] 多 provider 合并（优先级顺序）、incomplete 标记、异常隔离、取消令牌
- [x] suggest 列表基础 UI（150ms 延迟、上下选择、Enter/Tab 接受、Esc、Ctrl/Cmd+Space）
- [x] suggest 前缀过滤与 sortText 排序
- [x] suggest 选中项文档详情
- [x] suggest kind 字形标记
- [ ] suggest 触发字符与完整图标
- [x] snippet parser（$1/${1:placeholder}/嵌套/$0/转义）
- [x] snippet 插入会话（tracked range、Tab/Shift+Tab 跳转、suggest 集成）
- [x] snippet 变量替换（$NAME/${NAME:default}）
- [ ] 占位符镜像与 transform
- [x] signature help 基础浮层（输入后 100ms 查询、Esc 关闭）
- [x] signature help 活动参数高亮（按参数 label 匹配；重载切换未做）
- [ ] signature help 重载切换与键入时参数推进

## M9 进行中

- [x] `DocumentFormattingService` / `DocumentFormattingProvider` / `MonacoTextEdit`
- [x] provider 优先级、异常隔离、取消令牌
- [x] `editor.action.formatDocument` 命令接入（异步、版本校验、选区映射、undo、只读拒绝）
- [x] DefinitionService / ReferenceService / MonacoLocation 基础
- [x] DocumentSymbolService / DocumentSymbol 基础
- [x] 文档符号 picker（Ctrl/Cmd+Shift+O，上下选择、Enter 跳转）
- [x] F12 definition picker（同模型跳转）
- [x] Shift+F12 reference picker（同模型跳转、标题）
- [x] 跨模型 URI location 通过 `onOpenLocation` 回调交由宿主打开
- [x] WorkspaceSymbolService + Ctrl/Cmd+T 查询输入与 picker
- [x] RenameService / CodeActionService 基础
- [x] Ctrl/Cmd+. Code Action picker（Enter 应用 edit）
- [x] F2 rename 输入（Enter 提交/Esc 取消/应用编辑）

## M10 进行中

- [x] `SemanticTokensService` / `SemanticTokensProvider` / `SemanticTokensLegend` / `SemanticToken`（decoded）
- [ ] semantic tokens 着色/增量更新
- [x] `InlayHintService` / `InlayHintProvider` 基础
- [x] `CodeLensService` / `CodeLensProvider` 基础
- [x] `DocumentLinkService` / `DocumentLinkProvider` 基础
- [x] `DocumentColorService` / `DocumentColorProvider` 基础
- [x] `InlineCompletionService` / `InlineCompletionProvider` 基础
- [x] inline completion ghost text（Tab 接受/Esc 拒绝/Ctrl/Cmd+Right 部分接受/输入消费前缀）
- [ ] links/color 渲染与 inline completion 高级交互

## M11 进行中

- [x] controller 公共 `registerCommand`
- [x] `SemiCodeEditor.extraKeybindings` / `MonacoEditorView.extraKeybindings`
- [x] `Monaco` standalone facade：`models`、`createModel`、`createEditor`、`registerCommand`、`addEditorAction`、`addKeybindingRules`
- [x] barrel 导出 commands/keybinding/standalone
- [x] 基础可编辑 diff（EditableDiffEditor：双 controller、实时 diff、变更行着色、hunk 导航/采用左/右侧）
- [x] 隐藏未变更区域（通过 host collapsedRegions/折叠实现，简化版；工具栏可切换）
- [x] 只读对齐预览（复用 SemiDiffEditor，含 spacer 对齐）
- [ ] 编辑模式 spacer 行与行内布局优化
- [x] 语言服务示例页（example codeEditorLanguage）
- [x] 可编辑 diff 示例页（example editableDiff）
- [x] README Monaco 模块说明
- [x] 发布检查清单（docs/monaco_editor_release_checklist.md）
- [x] public API smoke 测试
- [x] CI 验证脚本 `tool/monaco_ci.sh`（test/analyze/benchmark）
- [x] benchmark 回归阈值断言
- [x] 公共 API 导出与 API 文档公开扩展点校对
- [ ] changelog 整理

- [ ] 真实 macOS/Web IME 手测（清单：docs/monaco_editor_ime_checklist.md；未验证）
