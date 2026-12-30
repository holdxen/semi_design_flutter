# Monaco 编辑器迁移指南（0.0.1 → 0.1.0）

> 适用版本：`semi_design_flutter 0.1.0`（行为变更基线 2026-12-16；当前状态与计数于 2026-12-27 同步）。本版本将 Monaco 对拍从 M0 推进到 M8，迁移动作表保留当时口径。
> 当前对拍状态见 `docs/monaco_parity/status.md`：独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry = 36 verified / 42 partial / 0 open；选项注册表 190 spec = 180 editor（85 implemented / 17 partial / 78 explicitException）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 91 / 19 / 80；公开 facade 覆盖 38 导出。
> 实现状态与已知例外见 `docs/monaco_editor_api.md` §9 与 `docs/monaco_upstream_parity_plan.md` §8。

## 1. 需要检查的破坏性/行为变更

| 领域 | 0.0.1 行为 | 0.1.0 行为 | 迁移动作 |
|---|---|---|---|
| 选项值域 | 原样保存任意值 | 构造时 clamp（`fontSize` 6..100、`lineHeight` 0..150、`letterSpacing` -5..20、`zoomLevel` -5..20、`tabSize`≥1、`wordWrapColumn`≥1、padding≥0） | 若依赖越界值，改为合法值或通过 `extraOptions` 存自定义键（仅显式例外） |
| 行高亮 | `showCurrentLine` 布尔字段 | 新增 `renderLineHighlight` 四模式；`showCurrentLine` 为派生 getter；`copyWith(showCurrentLine:)` 仍兼容 | 需要 gutter/全量高亮时改用 `renderLineHighlight` |
| 光标/折叠/查找等 | 仅 widget 参数或固定行为 | 通过 `MonacoEditorOptions` 的 `cursorStyle`/`cursorBlinking`/`cursorWidth`、`folding`/`showFoldingControls`/`foldingMaximumRegions`、`find`、`wordSeparators`、`multiCursorModifier` 等控制 | 从 widget 参数/硬编码迁移到 options；详见 `docs/monaco_parity/options_matrix.md` |
| 触摸 | 拖动=拖选 | 单指拖动=滚动；tap 在抬起时定位；鼠标/pen 仍拖选 | 移动端手势测试需按新语义更新 |
| 鼠标按下 | 等待 tap deadline 后才定位 | 指针按下当帧定位/选区；Alt/Ctrl+点击多光标（`multiCursorModifier` 可配） | 若自定义手势拦截按下事件，需注意与编辑器 Listener 的先后 |
| 滚轮 | 原始 delta；Ctrl/Meta+滚轮每事件 ±1 | 默认灵敏度 1、Alt×`fastScrollSensitivity`（默认 5）、主方向判定；Ctrl/Cmd+滚轮触控板累计、物理滚轮 ±1，并消费事件 | 若依赖原始 delta，覆盖 `mouseWheelScrollSensitivity`/`fastScrollSensitivity`/`scrollPredominantAxis` |
| 查找栏 | 查找/替换两行常显、宽 460、覆盖顶部 | 宽 419；替换行默认折叠，`Ctrl+H`（macOS `Cmd+Alt+F`）展开并聚焦；顶部让出 40/80px；无结果红色；`Alt+Enter` 全选匹配；替换 Enter/`Ctrl+Alt+Enter`；查找范围跟随所有选区；独立查找/替换历史 | 旧测试/布局若假定替换框常显或宽 460，需更新 |
| `HoverService` | 首个 provider 胜出 | 所有 provider 结果用 `---` 合并 | 若只想显示一个 provider，请在 provider 层控制，或只注册一个 |
| F12/定义/引用 | 总是打开选择器 | 单结果直接跳转；多结果打开选择器；空结果展示空态 | 更新依赖“单结果仍弹窗”的宿主流程 |
| CodeLens | 未 resolve 不显示；叠在源码行 | `CodeLensResolveProvider` 可解析 command；以顶部 lens 条展示，不遮挡源码 | 需要按行位置时等待后续 view zone；`onCodeLensCommand` 回调不变 |
| InlayHint | `Positioned` 叠字 | 注入行文本占宽（折行续行不注入）；`inlayHints.enabled/padding` 可控 | 依赖旧 `monaco-inlay-hint-*` widget key 的测试需改为检查行文本 |
| Diff 行内采用 | 按钮叠在每行第 1 列 | 按钮移到行尾；hunk 上/下一个带动滚动；新增 F7/Shift+F7；编辑态仍无 spacer | 视觉回归需更新；不要再假设按钮在第 1 列 |
| 上下文菜单 | 固定 6–7 项、不移动光标 | 右键先移动光标（不在选区内时）；动态项（转到定义/重命名）；键位标签；边缘避让；Shift+F10/菜单键；方向键/Enter/Esc | 自定义菜单项时检查与动态项的索引/顺序 |
| `keyboardEnabled:false` | 命令仍可能生效 | 完全忽略键盘命令与 fallback 光标移动 | 只读查看器不再需要额外拦截 |
| `Monaco.addEditorAction` | 返回 `void` | 返回 `MonacoSubscription`（可 `dispose` 取消命令） | 语句调用无需修改；需要取消时保存返回值 |
| `MonacoModelService.removeModel` | 仅移除 map | 触发 `onWillDisposeModel` 并交由 `Monaco.disposeModel` 释放 model | 通过 facade 管理生命周期；直接使用 service 时需自行 dispose |
| `Monaco.createWebWorker` / `colorizeElement` | 无 | 显式抛出 `UnsupportedError` | 改用 Dart isolate/自定义语言服务；DOM 着色改用 `tokenize`/`colorize` |
| `SemiCodeEditor` 只读 | `options.readOnly` | 新增 `domReadOnly`/`readOnlyMessage`/`ariaLabel`；`domReadOnly` 断开输入桥，`readOnly` 仍为命令门 | 只读展示优先使用 `readOnly`；需保留命令但禁用 DOM 输入时用 `domReadOnly` |
| 折叠 | 仅静态 `collapsedRegions` | 新增 `foldingRegions` + gutter 折叠按钮、`folding`/`showFoldingControls`/`foldingMaximumRegions`；wave158 起 Semi 自有 `FoldingModel` 绑定 controller model 管理生产折叠状态（宿主显式 `foldingRegions`/`collapsedRegions` 仍支持） | 宿主可继续传入完整折叠区域列表；仅传 `collapsedRegions` 时仍可显示已折叠区域；折叠视图状态见下方 `foldingMemento` 行 |
| Diff 滚动条尺寸（wave158） | pane 滚动条厚度固定 10，箭头用 thumb 色 | `SemiDiffEditor`/`DiffEditorPane`/`DiffPane` typed `verticalScrollbarSize`（默认 14）/`verticalSliderSize`（`null`→track）/`horizontalScrollbarSize`（默认 12）/`horizontalSliderSize`（`null`→track）；`EditorScrollbar.arrowColor` 可选（默认 thumb 色），`MonacoEditorView` 两条 bar 与 diff panes 传 `colors.foreground` | 若宿主/测试假定固定 10px 宽度，改用默认 14/12 或显式传回 `verticalScrollbarSize: 10` / `horizontalScrollbarSize: 10`；`arrowColor` 是 `EditorScrollbar` 级参数，不是 `MonacoEditorView` prop |
| 折叠视图状态（wave158） | `MonacoEditorViewState.collapsedFoldStartLines`（折叠起始行集合） | 新增 `foldingMemento`（`List<FoldingLineMemento>?`；`saveViewState` 用 `FoldingModel.getMemento()`，`restoreViewState` 用 `applyMemento` 并 reproject）；仅 `collapsedFoldStartLines` 的旧 state 仍回退兼容 | 保存/恢复视图状态优先使用 `foldingMemento`；旧 state 无须改动（fallback 保留） |

## 2. 选项迁移速查

```dart
// 0.0.1 常见写法
SemiCodeEditor(
  controller: controller,
  // 光标样式等只能通过 MonacoEditorView 参数，SemiCodeEditor 未透传
);

// 0.1.0：统一走 MonacoEditorOptions
final options = MonacoEditorOptions(
  cursorStyle: MonacoCursorStyle.block,
  cursorBlinking: MonacoCursorBlinking.smooth,
  cursorWidth: 3,
  folding: true,
  showFoldingControls: MonacoShowFoldingControls.always,
  wordSeparators: '_',
  multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
  find: const MonacoFindOptions(
    seedSearchStringFromSelection:
        MonacoSeedSearchStringFromSelection.always,
    loop: false,
  ),
);
controller.options = options;
```

- 190 个 spec（180 editor key + 7 model + 2 standalone + 1 config-schema（`editor.stablePeek`，wave154）；91 implemented / 19 partial / 80 explicitException）的默认值/状态/覆盖测试见 `docs/monaco_parity/options_matrix.md`；未接入行为的 key 为 `explicit exception`，不会静默生效。
- 未建模的显式例外可写 `extraOptions: {'smoothScrolling': true}`，通过 `options.optionValue('smoothScrolling')` 读取。
- 值域越界会被 clamp；如需诊断宿主配置，请先用 `MonacoOptionSpec`（`options_registry.dart`）校验。

## 3. 查找栏迁移

- 旧：`Ctrl+F` 后替换框直接可输入。
- 新：`Ctrl+F` 折叠替换行；`Ctrl+H` 或点击 `▸` 展开并聚焦。`Ctrl+Alt+Enter` 全部替换；`Alt+Enter` 全选匹配。
- `FindController` 新增 `loop`（默认 true）；`setSearchScope` 仍可用，多选区使用 `setSearchScopes`。

## 4. Diff 迁移

- `EditableDiffEditor` 已按维护者决定移除（上游无此组件）；上游的可编辑 diff 是 `DiffEditorWidget` + `readOnly: false` / `originalEditable: true`，移植侧目前只提供只读 `SemiDiffEditor`。维护约定：以后只更新维护 `SemiDiffEditor`；只有上游确有其他独立 diff 组件（`EmbeddedDiffEditorWidget` / `MultiDiffEditorWidget`）时才新增。
- `hideUnchangedRegions` 仍通过折叠简化实现；编辑态 spacer 行、块内联控件尚未实现（§8 C 类）。
- wave158：diff pane 滚动条厚度不再是固定 10——`SemiDiffEditor`/`DiffEditorPane`/`DiffPane` 新增 `verticalScrollbarSize`（默认 14）、`verticalSliderSize`（null→track）、`horizontalScrollbarSize`（默认 12）、`horizontalSliderSize`（null→track），箭头可选 `arrowColor`（默认 thumb 色）；新 `scrollbar` 测试见 `diff_scrollbar_size_test` 4 + `scrollbar_arrow_color_test` 2 + `monaco_editor_view_content_width_test` 6。
- wave159：工作区符号改为上游 `#` quick access（`symbolsQuickAccess.ts`）——`CtrlCmd+T`（macOS 为 Cmd+T；`Ctrl+T` 仍是 transposeLetters） / `workbench.action.showAllSymbols` / 面板行「转到工作区中的符号…」/ `?` 帮助 `#` 行 / 键入 `#query` 打开 picker；旧 ad-hoc「工作区符号」查询条（`monaco-workspace-query` 键保留在 filter 上、`monaco-location-picker` 键不再复用、`未找到符号` 改为 `没有匹配的工作区符号` 且仅非空 filter 显示）移除。宿主需 `workspaceSymbolService` 至少注册一个 provider（任意语言；wave160 起查询与上游一样问全部 provider），否则 chord 不被占用、面板/帮助无此行；打开经 `onOpenLocation`（`selection` 为 range 起点折叠，不再是整段 range）、侧面经 `onOpenLocationToSide ?? onOpenLocation`、http(s) 经 `onOpenLink ?? onOpenLocation`。
- wave166：① `editor.renderLineHighlightOnlyWhenFocus`（默认 false）现在生效：为 true 时失焦不画行高亮（内容区与 gutter）；失焦时的行高亮色取 `editor.inactiveLineHighlightBackground`（未给则同活动色）；`MonacoEditorView` 监听焦点变化重画。② snippet 会话在选区移出占位符、撤销回插入前、无占位符或到达最后一个占位符时立即取消（不再等到下一次按键）；drop/paste 会话同步；undo 到插入前会先 `pushStackElement` 再取消。③ `LanguageSelector` 支持 `scheme`/`notebookType`/`hasAccessToAllModels`/`exclusive` 与 `score(...)`；新增候选感知 registry 查询（`providersForCandidate` 等）与 `notebookInfoResolver`，exclusive selector 接管其它 provider 的评分；旧 `providersFor(languageId)` 行为不变（仍按 priority）。④ `autoIndent` 五级阶梯行为不变，仅为核对记录；默认仍是 `advanced`（VS Code desktop 默认 `full` 的差异已记录）。
- wave167：① `editor.lineDecorationsWidth` 生效：支持像素数与 `Nch` 字符串（如 `2ch`），范围 0..1000，`Nch` 随实测字宽/缩放实时换算，折叠开启时额外加 16px；gutter 宽度、装饰列与 sticky 命中自动跟随。② `LanguageSelector` 新增上游 glob / `IRelativePattern` 形式的 `pattern` 过滤（`LanguageSelector.globPattern` / `relativePattern` / `filter.globPattern`），打分命中 10、不匹配整组 0；旧 `pattern(RegExp)` 调用不受影响。③ 语言未声明括号/缩进/Enter 规则时，Enter 不再自动按默认括号缩进或拆括号，而是插入换行加当前行前导空白（上游 `_onEnterSupport == null` 语义）；显式 `brackets: []` 视为已声明但括号表为空。④ 当前行高亮边框仅在 `lineHighlightBackground` 透明或主题显式设置 `lineHighlightBorder` 时绘制（2px，高对比 1px）；`SemiCodeView` 新增 `renderLineHighlightOnlyWhenFocus` 参数。
- wave168：① `editor.rulers` 支持 `{column, color}` 对象与整数混写、升序排列、0..10000 夹取和逐尺颜色（未给色用 `editorRuler.foreground`），`rulers` 已转 `implemented`。② find 替换、diff revert、拖拽放置/移动等编程编辑不再触发 snippet overtyping 捕获/清除。③ `independentColorPoolPerBracketType: true` 时括号字符颜色按同类括号独立嵌套层级取色。④ `lineNumbers: off` 时主编辑器仍预留 `lineDecorationsWidth` 装饰列宽；`SemiCodeView` 新增 `lineDecorationsWidth` 参数替换旧固定尾 padding。
- wave169：① `unicodeHighlight` 的布尔 map 配置只接受严格布尔 `true` 值；hover 的 `Adjust settings` 在 `includeComments`/`includeStrings` 均为 true 时也正确识别注释/字符串内字符并提供对应排除项；`unicodeHighlight` 转 `implemented`。② 新增 `leaveSnippet`（清会话并把多选区收为当前主选区，文本保留）与 `acceptSnippet`（跳到末尾 `$0` 并保留各光标）命令；`leaveSnippet` 支持 Escape/Shift+Escape。③ `MonacoEditorViewStateOf` 新增 `getOffsetForColumn` 与 `getWidthOfLine`（超出可见渲染范围返回 -1）。④ inline 建议列表级 `suppressSuggestions` 支持显式 `false` 覆盖编辑器 `inlineSuggest.suppressSuggestions: true`，未指定时回退选项。
- wave170：① 块光标在没有显式 `editorCursor.background` 时按通道 RGBA 取反显示字符（与上游 `Color.opposite()` 一致），细线光标固定粗细。② `editor.showFoldingControls` 的 `never`（图标不渲染、占位与折叠底色保留）、`always`、`mouseover`（含 glyph margin 在内的整条边槽悬停及 sticky 边槽悬停）行为齐备并转 `implemented`。③ 主题设置 `scrollbar.background` 时主编辑器滚动条绘制轨道底色（默认透明不变）。④ inline hints 工具栏 `positionAffinity` 采用 `LeftOfInjectedText`，第 1 列时左对齐。
- wave171：① suggest 自动建议的匹配打分和排序与 VS Code 的 fuzzyScore 一致，`suggest.matchOnWordStartOnly` 完整生效（含 filterText 排名和标签高亮）。② 代码操作灯泡按 AI/自动修复类型显示不同图标（含 gutter 位置），单个 AI 修复动作点击即执行。③ 开启 `editor.columnSelection` 后鼠标拖拽与键盘均可按可见列做矩形选择（制表符、CJK/emoji、跨行短线跳过）。④ 链接与 inlay hint 的点击修饰键严格区分平台（macOS 上 alt-key 模式需 Cmd、其它平台需 Ctrl；切到 ctrlCmd 模式用 Alt），tooltip 提示随之变化。
- wave172：① 符号快速跳转/工作区符号的模糊打分与排序与 VS Code 一致（`scoreFuzzy2`），输入 `#` 搜索时高亮区间准确。② hover/文档渲染支持 MarkdownString flags：HTML 子集（含 `<kbd>` 样式）、`$(icon)` 主题图标、setext 标题、GitHub 风格 alert 块引用、`isTrusted` 命令链接与 `baseUri` 相对链接。③ 按住触发键再按并排修饰键点击 inlay/文档链接可在侧边打开（`onOpenLocationToSide` / 新 `onOpenLinkToSide`）。④ diff 滚动条支持主题 `scrollbar.background`，diff 内容宽度计入概览表宽度 30。
- wave173：① `ICodeEditor.getLayoutInfo()` 公开返回完整布局几何（gutter 各段、content、minimap、viewportColumn/wrapping、scrollbar、overviewRuler 位置）。② 链接/内联提示点击按上游手势状态机工作：按下时未按触发键则松开不跳转、按住其它键取消悬停、中键按 `mouseMiddleClickAction`（`openLink` 执行 / `ctrlLeftClick` 当 Ctrl+左键 / `default` 保留既有中键行为）。③ hover/内联补全的 markdown 支持 `command:`/URL 链接点击与 `MonacoMarkdownString` flags（isTrusted/baseUri/主题图标/HTML 子集/alert），long-line 警告链接改上游命令 id。④ `editor.lineNumbers` 支持 `custom`（`lineNumbersRenderFn`）与 `lineNumberClassName` 装饰类名元数据。
- wave174：① 编辑器可编程隐藏任意行区间（`setHiddenAreas`/`getHiddenAreas`/`onDidChangeHiddenAreas`，按来源分组替换、事件仅在真实变化时发）。② `editor.definitionLinkOpensInPeek` 生效：按住触发键点击 inlay 提示的位置链接时直接开定义 peek（不跳转），宿主用 `SemiCodeEditor.isInPeek` 声明自身处于 peek 内。③ 上下文菜单的嵌套子菜单改为触发项旁的侧向弹层（悬停 250ms 展开、离开 750ms 收起、点击/回车立即展开、方向键进出、滚动关闭、`menuSubmenu` 指示图标）。④ 新增 `_executeStructuralDiffProvider` 命令（两 URI 结构化差异）并从包根导出 runtime。
- wave175：① 打开查找时的种子词按上游取“主选区”（多光标不再导致不播种；Ctrl/Cmd+E 支持多行选区种子与光标词回落）。② 编辑器右键菜单关闭后焦点回到编辑器（失焦关闭、sticky 菜单、菜单销毁与侧弹层关闭按上游语义不动焦点）。③ 内联进度 spinner 改由内容 widget 机制定位（随文档滚动/裁剪与上游一致）。④ 右下角浮动工具条的动作可带子菜单（点按弹出侧向子面板）。
- wave176：① “光标处的词”按上游配置（`wordSeparators`/`wordSegmenterLocales` 分类器）判定，影响查找种子、多光标加选与大小写变换。② 语义高亮按候选（URI+语言+同步状态）打分选择 provider，`documentUri` 参与 glob/scheme 匹配。③ 编辑器右键菜单打开时先把焦点给编辑器，菜单键随即可用。④ 片段占位符 `${1|a,b,c|}` 打开候选列表，选中后推进到下一占位符（`jumpToNextSnippetPlaceholder`）。
- wave177：① 补全、折叠、行范围语义高亮、内联补全四条生产服务按候选（URI+语言+同步状态）选择 provider。② 引用 peek 的文件/引用行可拖出（载荷为资源 URI 列表 + 文本行，落到编辑器即插入 URI 列表）。③ 三个上下文菜单的文案可由宿主按上游翻译 key 覆盖（默认不变）。④ 接受建议后 500ms 内防抖把最近项记忆交给宿主保存（切换工作区/共享作用域按选项区分）。
- wave178：① 悬停、代码操作、文档链接、文档高亮四条生产服务与三个 `has*Provider` 上下文键按候选（URI+语言+同步状态）打分。② 语言配置新增 `colorizedBracketPairs`：括号对着色与引导线按该子集（缺省回退语言 `brackets`）。③ 颜色选择器的呈现/装饰/flush/内联图标四项核实已接入并补齐配置变更测试。④ `hasCompletionItemProvider` 上下文键改候选打分，并提供读取已应用键值的测试钩子。
- wave179：① 代码操作/文档符号等全部剩余 `has*Provider` 上下文键与菜单门按候选打分（新增通用已应用键读取钩子）。② codeLens、inlay hints、文档符号（含 sticky 大纲）改按候选选择 provider。③ 文档/范围/输入触发格式化与颜色 provider 改按候选选择；颜色默认 provider 注册改上游 `'*'` 通配（修无 `documentUri` 被丢弃的问题）。④ 重命名、新符号名、签名帮助、定义与引用导航改按候选选择 provider。
- wave180：① `selection_range`/`linked_editing`/`structural_diff`/`sticky_folding_source` 四条生产 walk 改按候选选择 provider（`resolveStickyFoldingSource` 增可选 `candidate` 参数，null 保持 legacy 走法）。② `semi_code_editor` 最后 4 处 language-id-only 动作门（声明 ×2、语义 token 图例、marker 悬停代码操作）改按候选打分。③ `__electricCharacterSupport` 建模：docComment 自动闭合对（`characterPair.ts:14-31`，`close || ''`）+ 电击字符重缩进打字拦截器（`cursorTypeEditOperations.ts:487-545`，链位在 AutoClosing 之后）。
- wave181：① `isDoingComposition` 端到端建模——`applyTextInput` 增同名 flag、bridge composition 路径喂入，composition 提交跳过电击/自动缩进/overtype 拦截器（对齐 `cursorTypeOperations.ts:165-197` 六操作语义）。② sticky 模型刷新改上游 `Delayer(300)`（新 `support/delayer.dart` 1:1 移植）+ sticky 行点击列命中改行字符映射（`getEditorPositionFromNode`→`getColumnOfNodeOffset` 等价，tab/fullwidth/emoji 真实 cell）。③ minimap 宿主宽度按上游 fill/fit `minimapCharWidth` 方程（`editorOptions.ts:2991-2992`）并移除 40px 下限。④ 电击门空行残余更正并修镜像极性（上游空行恒读 `Other`；provider 对 `''` emit token 时端口不再误拒）。
- wave182：① composition 路径不播种 `onWillType`/overtyping 快照（上游 `_type` 仅 keyboard source 触发）；`CompositionEndOvertypeOperation` 建模（overtype 模式组合提交删后续字符）；多光标 preedit 走纯替换不再 auto-close（`isCompositionCommit` flag）。② token store 空行读补上游 default Other 折叠（含 7 消费点 blast-radius 裁定）、auto-closing 门镜像极性、encoded-only 非空注释/字符串行电击门按 encoded store 拒绝。③ minimap `minimapLeft` 改 editor-space、find band 打开时宿主/painter 共用 `outerHeight`。④ sticky 菜单标题默认改上游英文 `Sticky Scroll`、行 Semantics 标签跟随渲染行号。
- wave165：① 折叠模型：provider 返回越过文档末行范围时按上游丢弃（此前端口夹取到末行）；显式宿主折叠范围会跟随内容编辑平移。② 语言配置 `lineComment` 可用对象 `{ comment, noIndent: true }`，此时行注释落在第 0 列。③ `showScrollbars:false`（diff 内层 view）不再丢失刚滚动条宽度预留：contentWidth / reveal / placeholder 恒按 `verticalScrollbarSize` 计。④ `editor.action.inspectTokens` 浮层只显示光标下单个 token（移除了此前端口独有的整行 token 列表与 range 行）。
- wave164：① hover markdown 支持 GFM task list / horizontal rule / inline HTML 剥标签，图片语法不在正文出现（图片行仍渲染），blockquote alert 维持字面；② 悬停在 marker 上时 hover 显示诊断行（severity 图标/消息/source/code/relatedInformation）与 `View Problem`/`Quick Fix...` 动作（可用 `onMarkerHoverRelatedInformation`、`markerHoverActions` 自定义）；③ hover 浮层可用 Tab 聚焦行与行内按钮（复制按钮聚焦显形、Enter/Space 复制），`showHover` 支持 `{focus}`，verbosity 更新后焦点留在行上；④ 编辑器 UI 图标改为 codicon（不再使用 Material Icons）。
- wave163：① 滚动条/minimap 右键菜单新增宿主开关 `SemiCodeEditor.workbenchScrollbarContextMenu`（默认 false 不变）：开启后弹出上游 workbench 的 minimap 设置菜单（小地图/渲染字符/垂直大小/滑块/边侧），选择直接更新 `editor.minimap.*`。② `editor.renderFinalNewline`（默认 `on`）生效：`off` 隐藏文件以换行结尾时的末行行号，`dimmed` 用 `editorLineNumber.dimmedForeground`（缺键回退 `editorLineNumber.foreground` 40% alpha）。③ `editor.revealHorizontalRightPadding`（默认 15）与 `HORIZONTAL_EXTRA_PX=30` 参与水平 reveal；光标 reveal 不再只在字符完全出视口时才滚动。④ Unicode 高亮在未传 `unicodeHighlightLocale` 时自动使用平台 locale。
- wave162：① `stopRenderingLineAfter` 的 `Show more` 现在完整绘制 `.mtkoverflow` 盒（背景/边框/圆角/padding，悬停换 `button.hoverBackground` + 下划线 + pointer 光标；只读 `MonacoEditorView` 也支持，`SemiCodeEditor` 内层 opt-out）；`SemiCodeTheme` 新增 `buttonBackground`/`buttonHoverBackground`/`buttonBorder`。② 词高亮新增共享静态 query（同模型的无焦点编辑器复用有焦点编辑器的查询）；notebook-cell 隔离；`SemiDiffEditor` 的 modified 模型在 `singleFile` 也进入 multi-document provider。③ 浮动菜单支持 `group`/`order` 排序与组间分隔符、键位标签/提示上游组合（`label (keybinding)`）；默认 quickCommand tooltip 不再写死 `(F1)`。④ 行号游标行 `editorLineNumber.activeForeground` 在 `on`/`interval` 模式也生效（不再依赖 `renderLineHighlight`）；gutter 宽度改为上游公式（去掉 40px 下限与固定 +26 padding，`showFoldingControls: never`/`folding: false` 各少 16px）。
- wave161：diff 编辑器的 modified 子编辑器（inline / true-inline 的唯一编辑器就是 modified）不再显示竖向滚动箭头（`verticalHasArrows` 只作用于 split 的 original pane；横向箭头不受影响，上游 `_adjustOptionsForRightHandSide`）。diff pane 滚动条拇指颜色改为遵循主题 `scrollbarSlider.background/hoverBackground/activeBackground`（未定义才回退前景色 alpha .32/.62）；拖动（`.slider.active`）时 modified 为 `rgba(171,171,171,.4)`（vs/vs-dark），hc-black/hc-light 为透明；original 用主题 active 色。
- wave160：工作区符号 `#` picker 的查询不再按编辑器语言过滤——与上游一样问 `workspaceSymbolService` 里注册的全部 provider（`WorkspaceSymbolProviderRegistry.all()` 无 selector）；只要注册了至少一个 provider（任意语言）`CtrlCmd+T`/面板行/帮助行就可用。引用 peek 新增可选 `resolveReferenceLanguage`，为 `resolveReferenceDocument` 返回的文档声明语言（其它语言的预览改为纯文本）。
- 如宿主自己绘制行内按钮，请勿假设按钮与源码首列重叠。

## 5. 公开 API / standalone facade

- 38 导出的 Dart 映射见 `docs/monaco_editor_api.md` §7；事件返回 `MonacoSubscription`，`Monaco.dispose()` 清理全部资源。
- `createDiffEditor` 返回 `MonacoDiffEditor`（持有 original/modified model 与两个 controller）；Widget 层用 `SemiDiffEditor(originalText: ..., modifiedText: ...)` 渲染同一份文本（可编辑 diff 组件已移除）。
- wave158 新增/扩展公开 API：`kDefaultVerticalScrollbarSize`/`kDefaultHorizontalScrollbarSize`、diff pane 滚动条尺寸 props、`EditorScrollbar.arrowColor`、`FoldingModel.updatePost`/`addManualRanges`、`MonacoEditorViewState.foldingMemento`、`ReferencePreview.languageId`/`ReferencePreviewLanguageResolver`/`FileReferences.resolve(..., resolveLanguage:)`、`SymbolsQuickAccessProvider`（`editor_view/symbols_quick_access.dart`）。`SymbolsQuickAccessProvider` 尚未接 semi 宿主 `#` 模式/命令（见 `docs/monaco_editor_api.md` §6 与 `status.md`）。
- wave159 新增/扩展公开 API：`QuickAccessRegistry.standaloneWithWorkbench`、`symbolsQuickAccessProvider` / `hasWorkspaceSymbolProviderKey` / `showAllSymbolsCommandId`（`commands/quick_access.dart`）、`MonacoQuickAccessCommands.showAllSymbols`、`symbolsQuickAccessNoResultsLabelZh`、`SemiCodeEditorStateOf.quickAccessContextKeysForTest()`；行为变更：`Ctrl/Cmd+T` 不再对两种修饰键都响应（按平台 CtrlCmd），打开的 location range 为起点折叠。
- wave166 新增/扩展公开 API：`MonacoEditorOptions.renderLineHighlightOnlyWhenFocus`；`EditorLayerColors.inactiveLineHighlight`；`EditorCurrentLineLayer.inactiveColor` / `renderOnFocus`；`MonacoEditorView.renderLineHighlightOnlyWhenFocus`；`EditorLineNumberGutter.focused` / `inactiveLineHighlightColor`；`SnippetSession.isSelectingPlaceholder`；`DropIntoEditorController.handleControllerChange`；`LanguageSelector.scheme` / `notebookType` / `hasAccessToAllModels` / `exclusive` / `LanguageSelector.filter` / `score` / `isExclusive` / `targetsNotebooks` / `collectLanguageIds`；`LanguageFeatureCandidate`、`LanguageFeatureNotebookInfo`、`LanguageFeatureRegistry.notebookInfoResolver`、`providersForCandidate` / `orderedEntriesForCandidate` / `highestPriorityGroupForCandidate` / `topPriorityProvidersForCandidate` / `hasProvidersForCandidate`、`registeredLanguageIds`。
- wave167 新增/扩展公开 API：`MonacoEditorOptions.lineDecorationsWidth`（int 计算像素）/ `lineDecorationsWidthValidated` / `validateLineDecorationsWidth` / `computeLineDecorationsWidth` / `resolveLineDecorationsWidth` / `lineDecorationsWidthInPixels`；`LanguageSelector.globPattern` / `LanguageSelector.relativePattern` / `LanguageSelector.filter(globPattern:)` / `LanguageSelector.globPattern` 字段、`RelativePattern`、`matchGlobPattern`、`uriToFsPath`（经 `language_features.dart` re-export）；`LanguageConfiguration.declaredBrackets` / `hasOnEnterSupportSource`、`ResolvedLanguageConfiguration.hasOnEnterSupport`、`MoveLinesIndentSupport.resolvedOnEnter`；`SemiCodeView.renderLineHighlightOnlyWhenFocus`；`EditorLayerColors.hasExplicitLineHighlightBorder` / `currentLineBorderWidth` / `effectiveCurrentLineBorder` / `EditorCurrentLineLayer.borderWidth`、`SemiCodeTheme.isHighContrast`、`EditorGutterPainter.highlightBorderWidth`。
- wave168 新增/扩展公开 API：`MonacoRulerOption`（`column`/`color`/`copyWith`/`toMap`/`toJson`）、`MonacoEditorOptions.rulerOptions` / `effectiveRulerOptions` / `validateRulers`（`rulers` 构造器与 `copyWith` 参数放宽为 `Object?` 兼容 `{column,color}`）；`BracketColorizer.independentColorPoolPerBracketType`；`SemiCodeView.lineDecorationsWidth`（默认 `10`）。
- wave169 新增/扩展公开 API：`MonacoEditorController.leaveSnippet` / `cancelSnippet({bool resetSelection = false})` / `acceptSnippet` / `finishSnippet`；`InlineCompletionList.suppressSuggestions`（`bool?`）、`InlineCompletionContextKeys`、`InlineSuggestionSuggestGate`；`MonacoEditorView.createState()` 返回公共抽象门面 `MonacoEditorViewStateOf`（`getOffsetForColumn`/`getWidthOfLine`/`debugLayout`）及纯几何 `editor_line_horizontal_geometry.dart`；`UnicodeHighlightOptions` 布尔 map 解析行为对齐上游 `value === true`。
- wave170 新增/扩展公开 API：`PositionAffinity.leftOfInjectedText`；`ViewModel.modelToViewPosition({..., PositionAffinity? affinity})`；`EditorScrollbar.trackColor`；`EditorLayerColors.scrollbarBackground`；`EditorCursorsWidget.cursorBackground`；`editorCursorStyleToString`/`editorCursorStyleFromString`；纯策略 `folding_controls_visibility.dart` 函数。
- wave171 新增/扩展公开 API：`lib/src/monaco/language/fuzzy_scorer.dart`（`fuzzyScore`/`fuzzyScoreGraceful`/`fuzzyScoreGracefulAggressive`/`anyScore`/`createMatches` 等）、`scoreSuggestItem`/`fuzzyScoreIndices`；`CodeAction.isAI`、`compareCodeActions` AI 排序、`lightbulb_widget.dart`（`computeLightBulbInfo`/`computeCodeLightBulbPlacement`）；`column_selection.dart`（`columnSelect`/`ColumnSelectData` 等）；`click_link_trigger_modifier.dart`（`createOptions`/`TriggerModifier` 等）。
- wave172 新增/扩展公开 API：`fuzzy_scorer2.dart`（`prepareQuery`/`pieceToQuery`/`piecesToQuery`/`scoreFuzzy2`/`FuzzyScore2`/`normalizeMatches`）；`MonacoMarkdownString` + `parseMonacoMarkdownString`，`parseMonacoMarkdown` 新增 `supportHtml`/`supportAlertSyntax`/`supportThemeIcons`/`isTrusted`/`baseUri`/`kbdBackground`/`kbdForeground`/`alertColors` 可选参数；`SemiCodeEditor.onOpenLinkToSide`；`clickLinkSideBySideModifierPressedFor`；`diff_content_size.dart`（`DiffContentSizeHandle`/`DiffContentSizeChangedEvent`/`diffContentWidth`/`diffContentHeight`）、`SemiDiffEditor.contentSizeHandle`、`MonacoDiffEditor.getContentWidth()`/`onDidContentSizeChange`。
- wave173 新增/扩展公开 API：`SemiCodeEditorHandle.getLayoutInfo()` / `SemiCodeEditorStateOf.getLayoutInfo()`（返回 `EditorLayoutInfo`）；`editor_layout_info.dart`（`EditorLayoutInfo`/`EditorMinimapLayoutInfo`/`OverviewRulerPosition`/`RenderMinimap`/`EditorLayoutInfoComputer`）；`MonacoMouseMiddleClickAction` 枚举与 `MonacoEditorOptions.mouseMiddleClickAction` typed 字段；`MonacoLineNumbers.custom` + `LineNumberRenderFn`/`MonacoEditorOptions.lineNumbersRenderFn`；`MonacoHover.markdown`/`MonacoHoverPart.markdown`/`markdownContents` 与 `InlineCompletionMarkdownString` flags + `toMonacoMarkdownString()`；`parseMonacoMarkdown`/`parseMonacoMarkdownString` 的 `onLinkTap`/`linkRecognizers`/`linkTargets`；`ClickLinkGestureState`/`ClickLinkMouseEvent`/`ClickLinkKeyboardEvent`/`ClickLinkKeyDownOutcome`。
- wave174 新增/扩展公开 API：`SemiCodeEditorHandle`/`SemiCodeEditorStateOf` 的 `setHiddenAreas(List<Range>, {source, forceUpdate})`、`getHiddenAreas()`、`onDidChangeHiddenAreas`；`MonacoEditorOptions.definitionLinkOpensInPeek` typed 字段；`SemiCodeEditor.isInPeek`；`MonacoEditorController.executeStructuralDiffProvider(Uri, Uri)` 与 `structuralDiffCommand`；`lib/monaco_editor.dart` 导出 `src/monaco/runtime/runtime.dart` 与 `src/monaco/commands/structural_diff_command.dart`；新 `menu_submenu_layout.dart`（`calculateSubmenuMenuLayout`/`SubmenuHoverController`）。
- wave175 新增/扩展公开 API：`find_start.dart` 的 `seedSearchStringForFindStart`（`getSelectionSearchString` 等价的 primary-selection 播种入口）；`FloatingMenuAction.submenu`/`resolveFloatingMenuSubmenu`；`SemiCodeEditor` 内部 `_contentWidgetRegistry`（原 `_inlineHintsRegistry` 更名，同时承载 inline-progress spinner）。
- wave176 新增/扩展公开 API：`word_part_operations.getConfiguredWordAtPosition` 与 `MonacoEditorController.getConfiguredWordAtPosition(Position)`；`MonacoEditorController.languageFeatureCandidate`；`language_features.dart` 的 `shouldSynchronizeModel`/`LanguageFeatureCandidate.forDocument`/`kModelSyncLimit`；`completion.dart` `provideCompletions(providerFilter/noFilter)`；`MonacoEditorController.snippetChoiceCompletionProvider`/`snippetChoiceCompletionsRegistered`/`onShowSnippetChoiceSuggestions`/`jumpToNextSnippetPlaceholder`；新 `language/snippet_choice_completions.dart`。
- wave177 新增/扩展公开 API：`SemiCodeEditor.contextMenuLabels`（`Map<String, String>?`）与新 `editor_view/context_menu_labels.dart`（`MonacoContextMenuLabels`：33 个 nls key + `upstreamEnglish` 31 项）；`lib/monaco_editor.dart` 导出该文件；`LanguageFeatureCandidate.forDocument` 语义贯通到 completion/folding/range-semantic-tokens/inline-completion 服务（含 `documentUri` 参数）。
- wave178 新增/扩展公开 API：`LanguageConfiguration.colorizedBracketPairs`/`effectiveColorizedBracketPairs`/`recognizedBracketPairs` 与 `LanguageConfigurationService.setGlobalColorizedBracketPairsOverride`/`setColorizedBracketPairsOverride`；`MonacoLanguageConfiguration.colorizedBracketPairs`；`BracketColorizer.bracketPairs`；`SemiCodeEditorStateOf.completionProviderContextKeysForTest`。
- wave179 新增/扩展公开 API：`SemiCodeEditorStateOf.appliedContextKeysForTest`（通用已应用上下文键读取钩子）；`document_symbol.dart` 的 `orderedOutlineProvidersForCandidate`；`inlay_hint.dart` `listenForChanges` 的可选 `candidate` 参数；`formatting.dart` `documentFormattersFor(languageId, {..., candidate})`；`on_type_formatting.dart` 触发字符的可选 `candidate`；`signature_help.dart` `triggerCharactersForCandidate`/`retriggerCharactersForCandidate`；`rename.dart` `RenameSkeleton` 可选 `candidate`。
- wave180 新增/扩展公开 API：`sticky_folding_source.dart` `resolveStickyFoldingSource` 的可选 `LanguageFeatureCandidate? candidate` 参数；`SemiCodeEditorStateOf.semanticRenderingLegendForTest`（语义图例读取钩子）；新 `language/electric_character.dart`（`RichEditBrackets`/`BracketElectricCharacterSupport`/`findPrevBracketInRange`/`findMatchingBracketUp`）；`LanguageConfiguration.electricCharacterSupport` 字段与 `ResolvedLanguageConfiguration.brackets`/`electricCharacter` getter；`CursorConfiguration.electricChars`/`onElectricCharacter`；`standalone/monaco.dart` `setLanguageConfiguration` 解析 `__electricCharacterSupport.docComment`。
- wave181 新增/扩展公开 API：`applyTextInput` 的 `bool isDoingComposition = false` 参数（默认 false，既有调用点不变）；新 `support/delayer.dart` `Delayer<T>`；`SemiCodeEditor._stickyUpdateScheduler`/`_scheduleStickyModelRefresh`（对齐 `stickyScrollModelProvider.ts:49,89-98`）；`_minimapWidth` 的 `outerHeight` 参数。
- wave182 新增/扩展公开 API：`applyTextInput` 的 `bool isCompositionCommit = false` 参数；`EditorMinimap.editorOuterSize`（`Size?`，宿主传编辑器 outer 尺寸）与 `MinimapPainter.outerHeight`；`text_model_tokens` 的 `languageIdOfTokenPostfix` 顶层函数与 `getLineTokensFromEncodedStoreWithoutTokenizing`。
- wave165 新增/扩展公开 API：`CommentRule.lineCommentNoIndent`；`InspectTokensLineResult` 仅 `activeToken`（`InspectTokenEntry` 去 columns/range）；`MonacoEditorView` contentWidth 恒预留 `verticalScrollbarSize`（行为变更）。
- wave164 新增/扩展公开 API：`SemiCodeEditor.onMarkerHoverRelatedInformation`、`SemiCodeEditor.markerHoverActions`；`lib/src/monaco/language/marker_hover.dart`（`MarkerHover`、`computeMarkerHovers`、`markerLineMarkersForAnchor`、`sortMarkerHovers`、`markerHoverAccessibleContent`、`MarkerHoverStatusBarModel`、`markerHoverStatusBarModel`）；`MonacoHoverPart.markerHover`；`showHover` 命令 `{focus}` 选项（`noAutoFocus`/`focusIfVisible`/`autoFocusImmediately`）。
- wave163 新增/扩展公开 API：`SemiCodeEditor.workbenchScrollbarContextMenu`（bool，默认 false）；`MonacoEditorOptions.renderFinalNewline` / `MonacoRenderFinalNewline`；`MonacoEditorOptions.revealHorizontalRightPadding`（int 15）；`MonacoEditorView.revealHorizontalRightPadding` / `kHorizontalExtraPx` / `computeScrollLeftToReveal`；`DiffEditorPane.revealHorizontalRightPadding` / `DiffPane.revealHorizontalRightPadding`；`EditorLineNumberGutter.dimmedLineNumberColor` / `lineNumberLabel` 的 `renderFinalNewline`/`finalLineIsEmpty`；`SemiDiffTheme.lineNumberDimmedForeground`；`detectPlatformLocales` / `MonacoUnicodeLocaleDetection.fromPlatform` / `.resolve`。
- wave162 新增/扩展公开 API：`WordHighlighter.sharedQuery`、`WordHighlighterQuery`、`WordHighlighter.hasTextFocus`/`focus()`/`blur()`、`WordHighlighterRegistry.registerInlineDiffModified`/`unregisterInlineDiffModified`、`WordHighlighterRegistry.resetForTesting`、`WordHighlighter.schemeOfDocumentUri`；`FloatingMenuAction.group`/`.order`、`FloatingMenuEntry`、`ResolvedFloatingMenu.entries`/`withEntries`、`FloatingMenuConfig.useSeparatorsInPrimaryActions`、`floatingMenuActionLabel`/`floatingMenuActionTooltip`；`EditorViewport.overflowStyle`/`hoveredOverflowRow`、`OverflowingLineStyle`、`EditorLayerColors.buttonBackground`/`buttonHoverBackground`/`buttonBorder`、`SyntaxSpan.borderColor`/`borderWidth`、`MonacoEditorView.styleOverflowSuffix`。
- wave161 新增/扩展公开 API：`DiffPane.thumbActiveColor`、`DiffEditorPane.thumbActiveColor`（`Color?`，拖动拇指覆盖色；`null` → 调色板 `scrollbarSlider.activeBackground` → hover）；`SemiDiffEditor.verticalHasArrows` 只作用于 original pane（modified/unified 恒 false）。
- wave160 新增/扩展公开 API：`LanguageFeatureRegistry.all`、`WorkspaceSymbolService.provideAllWorkspaceSymbols({query, token})`、`SemiCodeEditor.resolveReferenceLanguage`、`SemiCodeEditorStateOf.referencePeekPreviewLanguagesForTest()`；行为变更：`SymbolsQuickAccessProvider.fromService` 跨语言查询、`hasWorkspaceSymbolProvider` 门控为任意 provider。
- `tokenize` 是轻量词法 token（keyword/identifier/number/string/delimiter/text），不是 TextMate scope；需要 TextMate 精确 token 请用 `SyntaxHighlighter`。
- `createWebWorker`、`colorizeElement` 显式不支持；`remeasureFonts` 为空操作（Widget 重建时自行度量）。

## 6. 验证与回滚

发布前验证：

```sh
bash tool/monaco_ci.sh
python3 tool/monaco_parity/check_drift.py
python3 tool/monaco_parity/gaps_report.py
flutter test benchmark/monaco_interaction_benchmark_test.dart --reporter expanded
```

当前基线（2026-12-31，wave182 后）：`flutter test test/monaco` **24814 passed / 137 skipped**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave182.log`）；options 190 spec = 98 implemented / 15 partial / 77 explicitException（180 editor key 默认值 0 diff）；旧 78 条 gap registry 36 verified / 42 partial / 0 open；LSP 312（wave182 无 LSP 变更）；CSS 7587（hover 918 / completion 5024）。
2026-12-16 M9 快照（历史）：`flutter test` 全仓 4484 passed / 118 skipped；`test/monaco` 1123 passed / 118 skipped；analyze 0 errors / 0 warnings；options 180/180 默认值 0 diff；gaps 78 verified / 0 open。

若需回滚：本版本无存储/序列化格式变更；controller、widget 与 options 均无外部持久化状态。主要风险来自上面表格中的行为/默认值差异，按版本回退代码即可。

## 7. 已知限制（发布说明须保留）

- wave158 残余：`SymbolsQuickAccessProvider` semi 宿主入口已由 wave159 关闭（`#` quick access 覆盖层，见上）；diff 滚动条 `useShadows` 为 no-op（上游硬编码 false）、modified 右栏 `verticalHasArrows` 与 `.slider.active` 等偏差见 `status.md`；SCSS 空 custom property `.x { --a: ; }` completion 偏差见 `status.md`；折叠显式宿主 ranges 不跟随内容编辑、`setRegions` stale EOF clamp 等见 `status.md`。
- 77 个选项为显式例外（当前注册表 190 spec = 180 editor：92 implemented / 13 partial / 75 explicitException + 7 model：4/1/2 + 2 standalone：1/1/0 + 1 config-schema：1/0/0 = 98/15/77，见 `docs/monaco_parity/options_matrix.md`）；真实设备 IME 矩阵、触摸长按/选区手柄、颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、可编辑 diff（`EditableDiffEditor` 已按维护者决定移除，现仅只读 `SemiDiffEditor`）、LSP adapter 未完成。
- 默认键位仅核心子集，未与 379 条快照做全量 diff。
- `createWebWorker`/`colorizeElement` 在 Flutter 侧不可用，调用会抛 `UnsupportedError`。
