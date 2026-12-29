# Monaco 上游对齐计划（外观 + 行为）

> **已被取代（2026-12-16）：** 当前执行计划见根目录 `MONACO_GAP_CLOSURE_PLAN.md`。
> 本页保留为历史记录；其中“M0 完成”“全绿”等状态不是当前审计结论。

> 关联审计：`docs/monaco_upstream_appearance_behavior_diff.md`（2026-12-16，78 条编号发现）
> 上游基线固定为：VS Code **1.148.0 @ `bfbf12b35b9`**、Monaco Editor **0.57.0 @ `85549d05`**
> 计划日期：2026-12-16
> 估算口径：1 名全职工程师；人日为粗估，范围 ±30%

## 执行状态

> **口径说明（2026-12-28 复核）：** 本节及全文的“完成/全绿/verified/180 key”均为 **2026-12-16 的历史执行快照**，其中的 998/1022/1123 passed、118 skipped、78 verified 等数字**不是当前计数**。当前验证（2026-12-30，wave176 后）：`flutter test test/monaco` **24394 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave176.log`）；选项注册表 **190 spec = 180 editor（92/13/75）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 98/15/77**；独立审计 **86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE**（`docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry 为 **36 verified / 42 partial / 0 open**（`tool/monaco_parity/gaps_report.py`）。当前计划见根目录 `MONACO_GAP_CLOSURE_PLAN.md` 与 `docs/monaco_parity/status.md`。

- **M0 基础设施完成（2026-12-16 快照）**：上游参考捕获器 `tool/monaco_reference/capture.mjs`、参考快照 `docs/monaco_parity/reference/`（174 个 Monaco 0.57 runtime options、model defaults、三平台键位、4 套内置主题、6 个 VS Code TextMate 主题、5 个布局场景与截图）、gap registry `docs/monaco_parity/gaps.md`（78 条）、Dart 侧默认值对比与 gap 覆盖测试已完成；`flutter test test/monaco` 全绿（998 passed / 118 skipped，2026-12-16 快照）。
- **M0 收尾项**：G-1.1（token 配色）与 G-2.1（折叠/折行坐标）的对照测试与首次失败复现留作 M1 的第一个 PR；`parity_report.dart` 已能报告默认值差异（当前 8 项）。
- **M0 发现**：Monaco standalone 的真实默认值以 `editor.api.js` 覆盖为准（`wrappingIndent=none`、`glyphMargin=false`、`autoIndent=advanced`、`overviewRulerLanes=2`）；VS Code 1.148 的 180 个 option key 中有 6 个不在 Monaco 0.57 的 `EditorOptions` 中，M8 需单独标注。
- **M1 进展（2026-12-16，round 1）**：`vs` / `vs-dark` 的 token 主题已切换为 VS Code `light_vs` / `dark_vs` 的 TextMate 主题（`upstream_textmate_themes.dart`，G-1.1）；选区非空时活动端仍绘制光标（G-2.17）；按操作类型切分撤销组（G-3.3）；移动/删除按 code point 处理代理对（G-3.4）。`gaps.md` 中 4 条已 `verified`，M1 剩余 10 条。
- **M1 进展（2026-12-16，round 2）**：缩进参考线接上默认数据源（G-2.2）；选区变化后在视图层自动 reveal 光标（G-3.5）；默认键位改为平台表，消除 Ctrl/Meta 双绑（G-4.1）；查找/替换/跳转快捷键按平台修正，macOS Ctrl+H 回归 deleteLeft（G-4.2）。多光标键入已作用于全部光标、左右键折叠选区已完成（G-3.1/G-3.2 标为 `in_progress`，IME 组合与折行纵向移动待办）。`gaps.md` 现为 **8 verified / 2 in_progress / 68 open**。
- **M1 进展（2026-12-16，round 3）**：当前行高亮改为上游语义（G-1.2）：`vs` / `vs-dark` 使用 2px `editor.lineHighlightBorder`、无背景填充；有选区时隐藏内容区高亮；`renderLineHighlightOnlyWhenFocus=false`（失焦仍显示），并保留 `renderOnFocus` 供显式模式切换。`gaps.md` 现为 **9 verified / 2 in_progress / 67 open**。
- **M1 进展（2026-12-16，round 4）**：默认值对齐（G-7.1）：平台字号/fontFamily、`bracketPairColorization`/`minimap`/`stickyScroll` 默认开启、`renderWhitespace` 改为五值枚举默认 `selection`；`MonacoEditorOptions` 构造器改为运行期平台默认（破坏性 API 变更，默认参数站点改为 nullable + `MonacoEditorOptions.defaults`）。`gaps.md` 现为 **10 verified / 2 in_progress / 66 open**。
- **M1 进展（2026-12-16，round 5）**：view line 坐标系（G-2.1）：图层几何改用 `ViewModel.viewLineCount`，光标/当前行/选区/装饰/缩进参考线/行号栏/glyph margin 都通过 `modelToViewPosition/modelToViewLine` 映射；选区与装饰按折行分段、跳过折叠隐藏行，新增 `view_line_selection_test`。`gaps.md` 现为 **11 verified / 2 in_progress / 65 open**。
- **M1 进展（2026-12-16，round 6）**：折行纵向移动（G-3.2）：控制器新增 `attachViewModel`，`cursorUp/Down/PageUp/PageDown` 与 smart Home 使用 view line 投影和可视列记忆，控制器/view 正确挂接/解除 ViewModel，新增 `wrapped_cursor_movement_test`；多光标 IME（G-3.1）：平台文本 diff 对每个光标按其选区或光标前 composition 文本应用，新增多光标组合/提交测试。`gaps.md` 现为 **13 verified / 0 in_progress / 65 open，P0 剩余 0**。
- **M1 结论**：M1 的全部 P0 纠偏已完成（theme、view line 坐标、indent guides、defaults、caret、undo、surrogate、reveal、平台键位、多光标输入、折行移动）；唯一剩余的 M1 项是 P1 的 **G-2.3**（`SemiCodeView` 历史 13px 默认字号与整体默认字体族）。后续按计划进入 M2（完整主题系统）。
- **M1 全部完成（2026-12-16，M2 round 1）**：关闭 G-2.3：`SemiCodeView` 默认字号改为跟随 `MonacoEditorOptions.defaults`（平台默认），新增 `font_family.dart` 把 Monaco 的 CSS 字体族列表解析为 Flutter 的 primary family + fallback；`SemiCodeEditor` / `SemiCodeView` 都使用该解析，修正 CSS 列表被当成单个 Flutter family 的问题。`gaps.md` 现为 **14 verified / 64 open，M1 剩余 0**；开始进入 M2。
- **M2 进展（2026-12-16，round 1 快照）**：参考捕获器新增 `theme-colors.json`（4 套主题 × 431 个 color id 的实际解析值）；生成 `upstream_theme_colors.dart`（vs 353 / vs-dark 352 / hc-black 305 / hc-light 318 个颜色常量）；`SemiCodeTheme` 增加 `themeColors` / `color()` / `bracketPalette`，新增 `SemiCodeTheme.hcBlack` / `hcLight` 与 `MonacoThemes.hcBlack` / `hcLight`。已接入主题键：行号、光标、浮层表面/菜单/选中行、find 匹配、诊断、document link、overview ruler、sticky scroll 背景、括号调色板。`flutter test test/monaco` 全绿（1022 passed / 118 skipped，2026-12-16 快照）。
- **M2 进展（2026-12-16，round 2）**：实现 `MonacoThemes.defineTheme` / `setTheme` / `current`（`ValueNotifier<MonacoTheme>`）与 `Monaco` facade 同名 API，自定义主题以 base theme + 任意 color id 覆盖派生；`SemiCodeTheme.fromThemeColors` 从完整 color map 构造 chrome。G-1.8 已 verified；4 套内置主题（含 HC）和主题切换数据模型测试通过。`gaps.md` 现为 **15 verified / 63 open，M2 剩余 8**。
- **M2 进展（2026-12-16，round 3）**：光标 `editorCursor.foreground`、行号 `editorLineNumber.foreground` 与活动行号 `editorLineNumber.activeForeground`、滚动条 `scrollbarSlider.*` 三态色、minimap `minimapSlider.background`、`SemiCodeTheme.fromColors` 的选区/当前行/缩进参考线默认值、sticky scroll 背景（`editorStickyScroll.background`，无边框）均接入主题键（G-1.3/1.6/1.9/1.10）。`gaps.md` 现为 **19 verified / 59 open，M2 剩余 4**。
- **M2 进展（2026-12-16，round 4）**：semantic token 改为按主题 `semanticTokenColors` 着色（内置 vs/vs-dark/hc-black 映射，未定义类型不再被硬编码覆盖）；新增括号匹配高亮（`editorBracketMatch.*` + 结构配对扫描 + 新 `bracketMatch` 装饰）；G-1.4/1.5/1.11 已 verified。`gaps.md` 现为 **22 verified / 56 open，M2 剩余 1**。
- **M2 完成（2026-12-16，round 5）**：G-1.7：`SemiCodeEditor` / `SemiCodeView` 默认跟随 `MonacoThemes.current` 并在切换时重测字体/重绘（显式传入 `theme` 时保持固定）；`SyntaxHighlighter` 支持原地 `retheme`，`TextMateCodeTheme` 监听全局主题重建 grammar/colorMap 并通知 highlighter；`MonacoTheme.textMateTheme` 默认跟随全局主题。测试验证 `setTheme('vs-dark')` 同时把编辑器背景从 `#FFFFFE` 切到 `#1E1E1E`、关键字色从 `#0000FF` 切到 `#569CD6`。`gaps.md` 现为 **23 verified / 55 open，M2 全部 gap 关闭**。
- **M3 进展（2026-12-16，round 1）**：G-2.4：字符宽度改为 Monaco 的 `'n'` 样本并让 `letterSpacing` 进入 `measureCharWidth` / `measureDigitWidth` 及缓存 key（verified）；G-2.5：新增 `scrollBeyondLastColumn`，`contentWidth` 加 4×charWidth + 14px 滚动条宽（shaped 宽度待办）；G-2.7：编辑器 gutter 改为 `max(digits,5)×maxDigitWidth + 10 + 16`（SemiCodeView 待办）；G-2.8：glyph margin 宽度改为 lineHeight（verified）；G-2.10：滚动条 14/12、最小滑块 20（overview ruler 待办）；G-2.12：sticky scroll 上限改 5（outline/行号/着色待办）；G-2.16：ruler 颜色改用 `editorRuler.foreground`（高度/定位待办）。`gaps.md` 现为 **25 verified / 5 in_progress / 48 open，M3 剩余 11**。
- **M3 进展（2026-12-16，round 2）**：G-2.15：新增 `zoomLevel`（-5..20）并按 `fontSize * (1 + zoomLevel/10)` 计算有效字号，`_zoomBy` 改为调 zoomLevel；G-2.9：`TextStyle.height` 改为 `lineHeight / fontSize`，按 CSS line-height half-leading 排布；G-2.16：rulers 高度按 `scrollHeight` 裁剪、位置随滚动，颜色/高度/定位完成（verified）。`gaps.md` 现为 **26 verified / 6 in_progress / 46 open，M3 剩余 10**。
- **M3 进展（2026-12-16，round 3）**：G-2.5：内容宽度改用已构建行的实际 shaped 宽度（并保留未构建行的估算），verified；G-2.11：minimap 改为 2px 行高、按滚动比例映射滑块、不再拉伸满高（动态宽度/字形待办）；G-2.13：`wordWrap: on` 按视口宽度折行、`bounded` 取视口与 `wordWrapColumn` 较小值（`wrappingIndent` 待办）。`gaps.md` 现为 **27 verified / 7 in_progress / 44 open，M3 剩余 9**。
- **M3 进展（2026-12-16，round 4）**：G-2.7：`SemiCodeView` gutter 也改为 `max(digits,5)×maxDigitWidth + 26`，verified；G-2.15：行高在 zoom 后按 `FontInfo` 规则取整（`lineHeight | 0`），加入单测，verified；G-2.10：滚动条 14/12 + 最小滑块 20，overview ruler 保持轻量轨道，verified。`gaps.md` 现为 **30 verified / 4 in_progress / 44 open，M3 剩余 6**。
- **M3 进展（2026-12-16，round 5）**：G-2.9：行文本 `TextStyle.height` 验证为 `lineHeight / fontSize`，CSS half-leading 基线 verified；G-2.11：minimap 宽度改为上游公式（minimapMaxColumn=120、minimapGutter=8、按编辑器宽度/字体度量计算，40..120 clamp），并修正 2px 行高与滑块映射，verified；G-2.12：sticky scroll 增加语法着色（复用 highlighter spans），行号/outline 仍待办。`gaps.md` 现为 **32 verified / 2 in_progress / 44 open，M3 剩余 4**。
- **M3 进展（2026-12-16，round 6）**：G-2.14：`MonacoEditorOptions` / `SemiCodeView` 新增 `paddingTop` / `paddingBottom`，`EditorLineMetrics` 纳入 padding 到 `rowTop` / `contentHeight` / `rowAtContentY` / `visibleRowRange`，几何层与行窗口跟随；overscan 默认从 2 行降至 1 行（单测同步更新）。可变行高/view zone 仍为 C 类待办。`gaps.md` 现为 **32 verified / 3 in_progress / 43 open，M3 剩余 4**。
- **M3 进展（2026-12-16，round 7）**：G-2.12：sticky scroll 移到外层 Stack 覆盖 gutter/minimap 之前的区域，补行号、语法着色、点击跳转；G-2.13：`wrappingIndent`（none/same/indent/deepIndent）接入 ViewModel 折行与视图/几何/命中映射；G-2.6：tab 按 tabStop 展开，`renderWhitespace` 五模式（none/boundary/selection/trailing/all）接入，span/括号/命中/内容宽度同步 tab 视觉列；G-2.14：padding 与 overscan（默认 1）对齐，可变行高/view zone 按 `status.md` 推迟到 M6（C 类）。`gaps.md` 现为 **36 verified / 0 in_progress / 42 open，M3 全部 gap 关闭**。
- **M3 完成**：G-2.4–G-2.16 全部 verified；下一步进入 M4。
- **M4 完成（2026-12-16）**：G-3.6–G-3.14 全部 verified：`cursorUndo` 改为普通选区变化自动入栈（上限 50、内容变化清空）；`deleteWord` 空白启发式/自动闭合对删除/`WordStartFast`；粘贴 metadata（空选区整行 `pasteOnNewLine`、多光标 `multicursorText`/`spread` 分发）；自动闭合与 `autoSurround`/`autoClosingOvertype` 按全部光标与四值选项；`autoIndent` 五策略；行操作/大小写/排序/去重/转置全部 selection、空选区大小写与 deleteLines 保列；Tab 三种语义与可见列；overtype 不跨行；只读保护覆盖 `applyTextInput`/加光标；单光标 IME preedit 暂存输入层并用 overlay 渲染，提交/取消单 undo。`gaps.md` 现为 **45 verified / 0 in_progress / 33 open，M4 全部 gap 关闭**。
- **M4 下一步**：进入 M5（命令、键位、上下文）。
- **M5 完成（2026-12-16）**：G-4.3–G-4.6 全部 verified：`KeybindingRule` 支持 `nextChord`，解析器支持两段 KeyChord、权重/顺序与单键优先级；view 维护 pending chord，并补齐 `]`/`[`/`\`/B/N/O/P 等键与映射；新增 `editor.action.jumpToBracket`、`insertLineBefore/After`、`scrollLineUp/Down/PageUp/Down` 与 `indentLines/outdentLines`、`Ctrl+K Ctrl+C/U` 注释键位；`ContextKeyService` 支持 `in` / `not in` / `=~`，view 注入 `editorTextFocus`/`textInputFocus`/`editorFocus`/`writable`/`editorReadOnly(r)`/`editorHasSelection`/`editorHasMultipleSelections`/`editorColumnSelection` 等键；新增 `columnSelection` 选项与 `cursorColumnSelect*` 矩形列选（左右扩展、上下/翻页、Tab 键位对齐）；Alt+点击 toggle、双击/三击更新最后光标、只读拒绝、行号栏点击/拖动选行。`gaps.md` 现为 **49 verified / 0 in_progress / 29 open，M5 全部 gap 关闭**。
- **M5 下一步**：进入 M6（鼠标、滚动、触摸、焦点）。说明：全量 379 条默认键位快照与占位功能键（F1/F5 等）计划在 M8 选项/API 对齐时统一校准。
- **M6 完成（2026-12-16）**：G-5.1–G-5.10 全部 verified：触摸拖动改为滚动（tap 仍定位光标）、`keyboardEnabled: false` 真正忽略键盘、pointer-down 立即定位/多击与文本拖放（Alt/Ctrl 复制）、行号栏选行、Ctrl/Cmd+点击定义、minimap 按 version/scroll 数值触发重绘、边缘自动滚动只在视口外按距离分档、滚轮灵敏度/Alt 快滚/主方向与 `scrollBy` 修复、Ctrl/Cmd+滚轮触控板累计并消费事件、overview ruler 按 view line 行偏移/scrollHeight 映射、`applyMetrics` clamp 后帧末通知与内容宽度可缩小。`gaps.md` 现为 **59 verified / 0 in_progress / 19 open，M6 全部 gap 关闭**。
- **M6 下一步**：进入 M7（浮层与语言 UI）。
- **M7 进展（2026-12-16，round 1）**：G-6.13 Hover：多 provider 合并、上下空间翻转、水平/垂直 clamp、hover 可悬停交互（150ms 延迟关闭）、点击/滚动关闭；G-6.14 SignatureHelp：`Ctrl+Shift+Space` 手动触发不再被补全吞掉、Up/Down 切换重载并显示 `1/2` 计数、显示当前参数文档。`gaps.md` 现为 **61 verified / 0 in_progress / 17 open，M7 剩余 13**。
- **M7 下一步**：G-6.3/6.4 Find 布局与键盘状态、G-6.5/6.6 Suggest、G-6.7 Picker 过滤/空态、G-6.8 Code Action/Rename、G-6.9 右键菜单、G-6.10 可访问性、G-6.11 InlineCompletion、G-6.12 Diff hunk 导航、G-6.15 折叠控件/颜色装饰器/链接状态、G-6.1/6.2 Inlay/CodeLens 占位。
- **M7 进展（2026-12-16，round 1 续）**：G-6.11 InlineCompletion：接受/部分接受按 `range` 替换并移动 caret，ghost text 覆盖 range 后缀、多行文本渲染，`filterText` 参与输入消费校验；G-6.9 右键菜单：右键不在选区时先移动光标，动态项（F12 转到定义 / F2 重命名）、快捷键标签、视口边缘 clamp、Shift+F10/菜单键打开、方向键/Enter/Esc 键盘操作。`gaps.md` 现为 **63 verified / 0 in_progress / 15 open，M7 剩余 11**。
- **M7 下一步**：G-6.3/6.4 Find、G-6.5/6.6 Suggest、G-6.7 Picker、G-6.8 Code Action/Rename、G-6.10 可访问性、G-6.12 Diff hunk 导航、G-6.15 折叠/颜色/链接、G-6.1/6.2 Inlay/CodeLens。
- **M7 进展（2026-12-16，round 2）**：G-6.7 Picker：F12/引用单结果直达、空态（未找到定义/引用）、列表滚动；文档符号扁平化含 container、实时筛选、空态与键盘导航；工作区符号改为输入框内实时结果列表（名称/容器/kind、方向键/Enter/Esc）。G-6.12 Diff：hunk 导航带动 scroll 定位、F7/Shift+F7 键盘导航、行内采用按钮移到行尾不再遮挡首字符；spacer 行仍为 §8 C 例外。`gaps.md` 现为 **65 verified / 0 in_progress / 13 open，M7 剩余 9**。
- **M7 下一步**：G-6.3/6.4 Find、G-6.5/6.6 Suggest、G-6.8 Code Action/Rename、G-6.10 可访问性、G-6.15 折叠/颜色/链接、G-6.1/6.2 Inlay/CodeLens。
- **M7 进展（2026-12-16，round 3）**：G-6.3 Find 布局：宽 419、替换区默认折叠/可展开、`Ctrl+H` 强制展开并聚焦替换框、查找可见时顶部让出 40/80px；G-6.4 Find 状态：`Alt+Enter` 全选匹配、替换 Enter、`Ctrl+Alt+Enter` 全部替换、无结果红色计数、查找/替换独立历史、查找范围跟随所有选区（`FindController` 支持多范围）并在选区变化时同步。`gaps.md` 现为 **67 verified / 0 in_progress / 11 open，M7 剩余 7**。
- **M7 下一步**：G-6.5/6.6 Suggest、G-6.8 Code Action/Rename、G-6.10 可访问性、G-6.15 折叠/颜色/链接、G-6.1/6.2 Inlay/CodeLens。
- **M7 进展（2026-12-16，round 4）**：G-6.5 Suggest：`ListView` 虚拟列表（最多 8 项高度、可滚动、方向键到任意项并滚动可见）、上下空间翻转、宽度按内容计算、详情独立侧栏；G-6.6：接受按 `item.range` 替换；`commitCharacters` 自动接受；新增 `acceptSuggestionOnEnter`（on/smart/off）、`quickSuggestions`、`CompletionTriggerCharacterProvider` 触发字符；自动触发仅在用户输入且为词字符/触发字符时进行。`gaps.md` 现为 **69 verified / 0 in_progress / 9 open，M7 剩余 5**。
- **M7 下一步**：G-6.8 Code Action/Rename、G-6.10 可访问性、G-6.15 折叠/颜色/链接、G-6.1/6.2 Inlay/CodeLens。
- **M7 进展（2026-12-16，round 5）**：G-6.8 Code Action：`disabled`/`isPreferred`/`command` 字段、按 kind 分组、首选星标、禁用原因、空态 “No code actions available”、命令执行；Rename：预填选区/词、`prepareRename` rejectReason（可选 `RenamePrepareProvider`）、空/同名校验、错误提示、编辑数量预览。G-6.15：gutter 折叠控件（`foldingRegions`，点击折叠/展开）、颜色色块、链接 hover tooltip 与悬停高亮；括号匹配高亮沿用既有实现。`gaps.md` 现为 **71 verified / 0 in_progress / 7 open，M7 剩余 3**。
- **M7 下一步**：G-6.10 浮层可访问性、G-6.1 InlayHint 占位、G-6.2 CodeLens 占位/resolve。
- **M7 进展（2026-12-16，round 6）**：G-6.10 可访问性：查找/右键/补全/picker/Code Action 交互项增加 `Semantics` 按钮/选中/禁用/标签（`excludeSemantics` 避免重复朗读），查找按钮与右键项改用 `InkWell` 获得焦点与焦点底色；查找/替换/重命名/工作区/转到行输入框增加 `focusedBorder`，符号筛选框增加焦点下划线；补全/picker 行沿用键盘导航与选中高亮。`gaps.md` 现为 **72 verified / 0 in_progress / 6 open，M7 剩余 2**。
- **M7 下一步**：G-6.1 InlayHint 占位、G-6.2 CodeLens 占位/resolve。
- **M7 完成（2026-12-16，round 7）**：G-6.1 InlayHint 改为注入真实行文本（`EditorInlayHint` → `EditorViewport` 插入 display text/span，后续文本右移、行宽计入内容宽度、光标/选区经 `columnOffset` 与指针映射补偿，支持主题色/背景与 padding）；G-6.2 CodeLens 增加 `CodeLensResolveProvider`/`resolveCodeLenses`（无 command 时 resolve，解析失败不显示），并以顶部 lens 条替代按行覆盖，避免遮挡源码。`gaps.md` 现为 **74 verified / 0 in_progress / 4 open，M7 全部 gap 关闭，剩余全部属于 M8**。
- **M7 下一步**：进入 M8（选项与公开 API 完整度）。
- **M8 进展（2026-12-16，round 1）**：新增 180-key 选项注册表 `options_registry.dart` 与 `docs/monaco_parity/reference/options.json`（默认值取自 Monaco 0.57 捕获 + 6 个 VS Code-only key 默认值；58 implemented / 122 explicit exceptions，均有 note——**2026-12-16 快照口径**，当前注册表 190 spec = 180 editor 85/17/78 + 7 model 4/1/2 + 2 standalone 1/1/0 + 1 config-schema（wave154 `editor.stablePeek`）1/0/0 = 91/19/80），`tool/monaco_parity/options_report.dart` 与 `options_registry_test` 自动对比默认值 0 diff；`MonacoEditorOptions` 新增 `optionValue`/`extraOptions` 及高影响字段/子对象（find/suggest/inlayHints/parameterHints、cursor、folding、wordSeparators、multiCursorModifier、matchBrackets、renderLineHighlight、domReadOnly/readOnlyMessage/ariaLabel 等）；值域 clamp、SemiCodeView zoomLevel/Ctrl+滚轮、`detectIndentation` 模型选项、tabSize 统一；新增 `options_behavior_test` 覆盖关键行为。`gaps.md` 现为 **76 verified / 0 in_progress / 2 open（均 M8）**。
- **M8 下一步**：公开 API facade 38 导出对齐与 API smoke test；G-7.2 剩余行为/矩阵核对；G-7.5 文档/状态/CHANGELOG 校准。
- **M8 完成（2026-12-16，round 2 快照）**：standalone `Monaco` facade 覆盖 38 导出（模型/事件/编辑器/diff/命令/键位/主题/markers/tokenize/colorize/openers/`createMonacoEditorAPI`；`createWebWorker`/`colorizeElement` 显式抛 `UnsupportedError`）；新增 `standalone_api_test`。生成 `docs/monaco_parity/options_matrix.md`（180 key 状态+覆盖测试/例外原因），`options_report.dart` 纳入 `monaco_ci.sh`。重写 `docs/monaco_editor_api.md`、校准 `docs/monaco_parity/status.md`、更新 README/CHANGELOG。`gaps.md` 当时记录为 **78 verified / 0 in_progress / 0 open**（2026-12-16 快照；当前为 36 verified / 42 partial / 0 open，选项注册表现已扩为 190 spec = 91/19/80）。
- **M8 下一步**：进入 M9（回归、性能与发布）。
- **M9 进展（2026-12-16，round 1 快照）**：全仓 `flutter test` 4484 passed / 118 skipped；`test/monaco` 1123 passed / 118 skipped（均为 2026-12-16 快照，非当前计数）；analyze 0 errors/0 warnings（158 infos）；`tool/monaco_ci.sh` exit 0；新增 `benchmark/monaco_interaction_benchmark_test.dart`（find 21.0ms、suggest service 0.09ms、scroll window <0.001ms、theme switch <0.001ms、100k input apply 33.2ms debug，已如实记录未达 60fps 风险）；`check_drift.py` 确认上游 pin 一致；版本号 `pubspec.yaml` → `0.1.0`，CHANGELOG 定版；新增 `docs/monaco_editor_migration.md`、`docs/monaco_parity/drift.md`；重写发布检查清单与 baseline M9 复测。**真实设备矩阵与 IME 手测因当前无真机/人工输入条件未执行**，已在 release checklist 标记为发布前人工阻塞项。
- **M9 完成（2026-12-16，自动化与发布材料；人工真机项阻塞）**：CI/全量测试/benchmark/漂移检查完成，发布候选 `0.1.0` 材料齐备（`docs/monaco_editor_migration.md`、`docs/monaco_parity/drift.md`、release checklist、baseline M9）。**真实 macOS/Windows/Linux/Web/Android/iOS 设备矩阵与 IME 手测未执行**（当前无真机/人工输入条件），已在 release checklist 中列为发布前必须人工签字项；100k 逐键输入 debug 33ms 超单帧预算，profile/release 未测，作为已知风险记录。

## 已确认的决策（2026-12-16）

- **D1 参照对象**：按建议，以 **Monaco standalone 0.57 的编辑器行为** + **VS Code 1.148 默认 TextMate 主题颜色**为基准；M0 参考捕获器先验证“TextMate 语法 + 内置主题”的真实上游颜色。选项默认值以 Monaco standalone 的覆盖为准（`MonacoEditorOptions` 对齐 `editor.api.js` 覆盖后的值）。
- **D2 默认值破坏性变更**：按建议，允许把默认字号/minimap/sticky scroll 等对齐到上游；为老用户提供显式 legacy 配置，变更写入 breaking change 与迁移指南。
- **D3 范围**：按建议，包含完整 **peek view** 与**全部 180 个 option key**，放在 R3（M7/M8）。
- **D4 人力**：按建议，采用**双轨并行**（视图轨 + 行为轨），目标工期 **16–21 周**；执行时按 §5.2 分轨，汇合 M9。
- **D5 平台**：**桌面端优先**（macOS/Windows/Linux）；Web 在 R3 前不做适配验收，但 M1/M3 的度量代码不要新增 `dart:io` 依赖，给后续 Web 留出平台抽象接口。移动端触摸/IME 行为仍需在 M6/M4 的桌面验收后补设备矩阵。

---

## 0. 目标

把审计中的 A（明确不一致）和 B（上游已有、我方缺失）全部抹平，使同一主题、同一文档、同一选项、同一输入序列下，我方 Monaco 编辑器与上游的**外观与行为语义等价**。

这里的“等价”分三层验收：

1. **默认视觉等价**：默认主题、默认选项、默认文档下，编辑器框架、代码着色、行号、光标、选区、当前行、滚动条、minimap、浮层的颜色、尺寸、定位与上游一致。
2. **行为等价**：同样的按键、鼠标、触摸、IME、命令和选项变更序列，产生相同的模型文本、选区/光标、滚动位置、命令结果和浮层状态。
3. **配置等价**：上游的 option key、默认值、类型/值域、平台差异、主题键和默认键位都有对应实现；不再用自创的布尔近似替代上游枚举或子配置。

“抹平”是默认结果，不再保留审计里的 A 类差异；确实无法等价的部分必须列在 §8 的显式例外清单里，并说明原因，不能以“轻量/简化”隐式保留。

### 0.1 范围

包含：

- 编辑器视图与布局：字体度量、行高、tab 展开、折行、折叠、view zone、padding、行号、glyph margin、rulers、缩进参考线、当前行、选区、光标、滚动条、overview ruler、minimap、sticky scroll、content/overlay widget。
- 编辑行为：输入与 IME、剪贴板、撤销/重做、自动闭合、自动缩进、行/词操作、多光标、列选择、只读、overtype、查找/替换模型。
- 命令与键位：全部 `editor.*` / editor action、平台默认键位、when 上下文、KeyChord。
- 鼠标/触摸/滚动：点击、双击/三击、拖选、自动滚动、内部拖放、滚轮/触控板、缩放、minimap/滚动条/gutter 交互。
- 浮层与语言 UI：find/replace、suggest、hover、signature help、picker、peek、code action、rename、code lens、inlay hints、semantic tokens、links、colors、inline completion、括号匹配、折叠控件、右键菜单、diff editor。
- 主题系统与选项体系：`vs` / `vs-dark` / `hc-black` / `hc-light`、自定义主题、全部 180 个 option key。
- 公开 API 中与上述能力相关的部分（`Monaco` standalone facade、命令/快捷键/主题/provider 注册）。

不包含（或单列为显式例外）：

- VS Code workbench 层（扩展宿主、设置 UI、活动栏、命令面板 UI、任务/调试等）——对齐对象是 Monaco 编辑器。
- DOM 级无障碍树、浏览器 CSS 实现细节、字体光栅化像素级一致——平台渲染不同，验收用几何/颜色精确值 + 截图标量容差，见 §6。
- 操作系统原生菜单、IME 候选窗、系统触控板手势的底层实现，只对齐编辑器侧行为。
- LSP adapter、网络拉取主题/语法包。

### 0.2 工作原则

- 上游源码就是规格；每个差异点必须有一个可复现的对照测试（语义快照/行为脚本/golden）才能关闭。
- 不为已有差异补“看起来像”的近似实现；枚举、子配置、默认值都按上游建模。
- 不删除/跳过现有测试来让 CI 变绿；行为变化要明确改测试预期并写进 CHANGELOG。
- 每关闭一个审计条目，在 gap registry 里写测试名；不接受“代码看起来改了但没测试”。
- 默认值对齐属于破坏性变更，按 §7 的迁移策略处理。

---

## 1. 计划跟踪方式

新增 `docs/monaco_parity/gaps.md` 作为唯一 backlog：

- 每个审计条目对应一个 gap，例如 `G-1.1`、`G-2.1`、`G-4.1`；审计章节号直接复用。
- 状态：`open` / `in_progress` / `verified` / `wontfix`。`wontfix` 只能出现在 §8 例外清单。
- 字段：上游证据、我方文件、主里程碑、关闭测试名、平台/主题覆盖矩阵。
- 每个 PR 只允许让 gap 状态前进，附测试证据；CI 汇总“剩余 open 数”和“P0 剩余数”。
- 每个里程碑结束跑一次 `tool/monaco_parity/extract.py`，重生成 options/commands/contribs/viewParts/providers 清单并与入库版本 diff，防止上游漂移被忽略。

配套产物：

| 产物 | 位置/形式 | 用途 |
|---|---|---|
| 上游清单 JSON | `docs/monaco_parity/generated/*.json` | 选项默认值、命令、平台键位、主题键、CSS 度量常数 |
| 上游参考捕获器 | `tool/monaco_reference/`（Node + Playwright，仅开发依赖） | 在 headless Chromium 运行 Monaco 0.57，导出颜色/几何/行为 transcript |
| Flutter 语义转储器 | `test/monaco/parity/` helper | 从 controller/图层导出与参考同构的 JSON（选区、文本、滚动、矩形、颜色） |
| golden 基线 | `test/monaco/golden/` | 固定测试字体下的截图基线，覆盖固定尺寸与 DPR |
| 审计到 gap 映射 | `docs/monaco_parity/gaps.md` | 防止条目丢失、重复或漏关 |

> M0 的第一件事不是改编辑器代码，而是让“差异”可测量。没有参考捕获器之前，后续阶段只能靠肉眼，容易再次出现“测试全绿但视觉/行为仍不对”的情况。

---

## 2. 里程碑总览

| 里程碑 | 目标 | 覆盖审计条目 | 估算（人日） |
|---|---|---|---:|
| M0 | 基准与对拍基础设施 | 全部条目的可测性基础 | 4–5 |
| M1 | P0 纠偏（默认视觉正确、明显行为错误） | 1.1–1.3、2.1–2.3、2.17、3.1–3.5、4.1–4.2、7.1 | 15–20 |
| M2 | 主题系统 | 1.3–1.11、6.x 中颜色/surface 部分 | 10–14 |
| M3 | 字体、度量、布局 | 2.4–2.16、6.1–6.2 的布局基础 | 20–25 |
| M4 | 输入与编辑行为 | 3.6–3.14、6.4/6.6/6.8 中编辑语义 | 15–20 |
| M5 | 命令、键位、上下文 | 4.3–4.6 | 10–14 |
| M6 | 鼠标、滚动、触摸、焦点 | 5.1–5.10 | 10–14 |
| M7 | 浮层与语言 UI | 6.1–6.15 | 25–32 |
| M8 | 选项与公开 API 完整度 | 7.2–7.5 及全部 option key | 10–15 |
| M9 | 回归、性能、发布 | 全量验收 | 8–12 |

单人串行约 **24–31 周**（约 6–7 个月）；按 §5 的双轨并行约 **16–21 周**。

发布门：

- **R1（M0 + M1）**：默认外观成立，P0 全部 verified，允许先交付。
- **R2（M2–M6）**：主题、几何、编辑、键位、鼠标交互对齐，核心日常使用不再有已知行为差异。
- **R3（M7–M8）**：语言 UI、完整选项与 API 对齐。
- **R4（M9）**：回归、真实设备矩阵、发布。

---

## 3. 工作包细节

### M0 — 基准与对拍基础设施（4–5 人日）

1. 固化版本与清单：`tool/monaco_parity/extract.py` 继续维护 180 个 key 的静态清单；运行时快照由 `tool/monaco_reference/capture.mjs` 生成：
   - `defaults.json`：Monaco 0.57 实际的 174 个 `EditorOptions` 默认值（含 standalone 覆盖）；
   - `model-defaults.json`：默认 `ITextModel` 选项（`tabSize`、`insertSpaces`、`trimAutoWhitespace`、括号着色选项）；
   - `keybindings.json`：`mac` / `win` / `linux` 三平台由 `KeybindingsRegistry` 解析出的默认键位（command、when、weight、chord）；
   - `themes.json`：`vs` / `vs_dark` / `hc_black` / `hc_light` 的 colors、token rules；
   - `textmate-themes.json`：VS Code 1.148 默认 TextMate 主题 JSON（`light_vs`、`dark_vs`、`light_plus`、`dark_plus`、`hc_*`）；
   - `layout.json` + `screenshots/`：运行时几何/颜色语义快照与截图（替代单独的 CSS 常数表，CSS 数值以计算样式和 `getLayoutInfo()` 为准）。
2. 建 `tool/monaco_reference/`：
   - 用 Playwright 启动本地 Monaco 0.57，加载测试文档与测试主题/语法；
   - 场景：默认、主题切换、长短行、tab/CJK/emoji/CRLF、wrap/fold/scroll、各浮层、各输入序列；
   - 导出三类快照：语义快照（颜色/几何/状态）、行为 transcript（文本+选区+滚动+widget 状态）、截图。
   - 固定测试字体（打包进两侧测试资源），没有固定字体时只比颜色/几何语义，不做像素断言。
3. Flutter 侧 `test/monaco/parity/` 导出同构 JSON；写比较器，先验证现有差异能复现（例如 G-2.1、G-1.1）。
4. 建 `docs/monaco_parity/gaps.md`，把审计报告 78 条全部映射进去。
5. CI：PR 跑单测/widget/语义快照；夜间任务跑参考捕获器 + golden + 上游漂移检查；`tool/monaco_ci.sh` 增加 parity gate。
6. 平台准备：检查 Web 构建；`editor_line_metrics.dart` 直接使用 `dart:io Platform` 的问题要在 M1/M3 中换成平台抽象层，避免 Web 上无法编译。

**退出标准**：至少 G-1.1（主题映射）、G-2.1（折叠/折行坐标）能通过同一比较器复现失败；生成的 options/keybindings/themes 清单入库；CI 有 parity 任务入口。

### M1 — P0 纠偏（15–20 人日）

目标是让“默认打开就看到”的差异消失，并修掉会导致编辑结果错误、光标丢失、撤销错乱的行为问题。

> **M1 主题落地约定**：Monaco 的 `vs` / `vs-dark` 分别使用 VS Code `light_vs` / `dark_vs` 的 TextMate token 主题，以保持主题 id、chrome 色与 Monaco 内置主题的对应关系；VS Code 1.148 自己的默认 `Light 2026` / `Dark 2026` 作为独立命名主题，后续再提供，不替换 `vs` / `vs-dark` 的语义。

1. **主题 token → scope**（G-1.1）
   - 先用 M0 参考捕获器确认 Monaco 0.57 在“TextMate 语法 + 内置 vs/vs-dark 主题”下的真实期望色（避免把 Monarch 规则和 TextMate 规则混为一谈）。
   - 若内置 `vs` 主题只覆盖 Monarch token 名：为 TextMate 路径引入 VS Code 默认 TextMate 主题规则（`light_vs` / `dark_vs` / `dark_plus` 等按基线版本提取），Monarch 路径保留短 token 名规则；`SemiCodeView` 当前使用 TextMate 高亮器，走 TextMate 主题。
   - 无论哪种路径，补 token 颜色矩阵测试：`constant.numeric.dart`、`entity.name.function.dart`、`support.type.dart`、`storage.type`、`entity.name.tag`、`entity.other.attribute-name`、字符串/注释内嵌等。
   - 解除 `monaco_builtin_themes.dart` 头注释里“短 token 名直接当 scope”的设计；不能让用户自己猜颜色差异。
2. **view line 坐标系**（G-2.1、G-2.17）
   - 在 ViewModel 暴露 `positionAt`/`model↔view` 转换（冻结、折行、view zone 统一处理）。
   - `EditorLayerGeometry` 行号改为 view 行；选区/光标/当前行/行号/装饰/rulers/overview ruler 全部走转换。
   - 补测试：折叠区域前后、折行行内/跨行、多选区、隐藏行上方的光标、行号映射。
3. **缩进参考线**（G-2.2）
   - 默认数据源从 ViewModel + tabSize 生成，去掉“只有测试赋值”的全局回调；支持 active scope、tab 展开后的列、缩进参考线选项族。
   - 补 widget/golden 测试。
4. **默认值对齐**（G-7.1、G-1.2、G-2.3）
   - `MonacoEditorOptions` 默认值按 Monaco standalone 覆盖后的上游：平台 fontSize（macOS 12 / 其他 14）、平台 fontFamily、bracketPairColorization=true、minimap=true、stickyScroll=true、renderWhitespace=`selection` 枚举、glyphMargin=false、autoIndent=`advanced`、wrappingIndent=`none`、overviewRulerLanes=2。
   - 处理 `SemiCodeView` 历史默认（fontSize 13、wrapColumn 等）：默认改为上游值；如必须兼容，提供显式 `legacyDefaults`/旧命名构造并写迁移指南，但不能让默认路径保留差异（见 §7 决策 D2）。
   - 当前行改为上游语义：选区非空时不绘制、默认失焦仍显示、颜色/边框走主题键（默认 vs/vs-dark 是 2px 边框，不是整行填充）。
5. **光标/选区基础**（G-2.17、G-1.3）
   - 选区非空时在活动端保留光标；只读时 solid；composition 时隐藏；光标色走 `editorCursor.foreground`；多光标独立色。
   - 补选区/多光标/只读/IME 组合测试。
6. **撤销分组与字符操作**（G-3.3、G-3.4）
   - 建 operation type（typing/delete/command）并按上游 `shouldPushStackElementBetween` 边界切分；连续退格合并、输入与退格分开。
   - 左右移动/删除按 grapheme/code point（与上游 strings 行为一致，覆盖 emoji、组合字符、CRLF）。
7. **光标自动 reveal**（G-3.5）
   - 在命令执行与输入提交后统一 reveal（垂直 minimal + 水平），覆盖方向键、Page、Home/End、输入、撤销、多光标。
8. **平台键位安全**（G-4.1、G-4.2）
   - 引入 `CtrlCmd` 抽象和每平台默认表；只有 mac 绑定 Meta 为主，删除跨平台双绑的系统快捷键；补 mac/Windows/Linux 的键位快照。
   - 查找/替换/跳转快捷键按上游平台修正（mac `Cmd+F` / `Cmd+Alt+F` / `Cmd+G` / `Cmd+Shift+G`；Windows `Ctrl+H` 进入替换）。
   - 该 WP 与 M5 的完整键位系统共用实现，但 P0 的冲突项必须先关闭。

**退出标准**：审计中 P0 条目全部 `verified`；R1 的参考快照（默认/主题/折叠/折行/选区/撤销）与上游一致；`CHANGELOG` 写明破坏性默认值变更。

### M2 — 主题系统（10–14 人日）

1. 主题数据模型：
   - `MonacoTheme` 包含完整颜色表 + token 规则；内置 `vs`、`vs-dark`、`hc-black`、`hc-light`。
   - 从上游 `themes.ts` 和颜色注册表提取全部键与默认值，生成 Dart 数据或构建期资源；禁止前景色透明度推导代替键值。
   - 提供 `defineTheme` / `setTheme` 等价 API，支持按上游方式覆盖任意 theme key；主题切换原子更新 chrome 与 token。
2. 组件接入主题键：
   - 光标、行号/活动行号、当前行、选区/非活动选区、缩进参考线、括号高亮/匹配、诊断、find 高亮、overview ruler、minimap、sticky scroll、scrollbar slider。
   - 浮层 surface：find、hover、suggest、code action、picker、signature help、右键菜单使用 `editorWidget.*` / `menu.*` / `list.*` 而不是 `editor.background`。
   - 链接、placeholder、ruler、CodeLens、InlayHint、语义 token 使用各自主题键。
3. HC 与自动检测：四套主题、`MediaQuery.highContrastOf`/平台检测、HC 下的边框/对比度规则。
4. 测试：
   - 主题键覆盖门：`grep`/lint 禁止 `editor_view` 中除主题定义外的硬编码 `Color(0x...)`；语义 token 与 bracket 色板也必须来自主题。
   - 每个内置主题的键值矩阵与上游 JSON 对比。
   - 主题切换后 chrome 与 token 同时变化；自定义 theme 覆盖测试；HC 自动切换测试。

**退出标准**：审计 1.3–1.11 全部 verified；随机 theme 键与上游取值逐项相等；组件无硬编码颜色；金图评审通过。

### M3 — 字体、度量、布局（20–25 人日）

1. **字体度量**
   - 单字符 `'n'` 宽度、`maxDigitWidth`、`isMonospace`、`letterSpacing`、字体回退链、平台默认字体串；Web 平台抽象（替换 `dart:io Platform`）。
   - 字符宽度/zoom/DPR 的换算与上游一致；比例字体、CJK、emoji 列宽规则对齐。
2. **Tab 与字符列**
   - `\t` 按 tabSize 展开到 tab stop；渲染、选区、折行、缩进参考线、光标定位、命中测试都使用展开后的可见列；`renderWhitespace` 五模式与 `editorWhitespace.foreground`。
3. **内容尺寸与滚动**
   - contentWidth 公式：shaped 行宽 + `scrollBeyondLastColumn`（默认 4）+ 垂直滚动条宽度；内容缩小时回收；水平滚动条计入 `scrollBeyondLastLine=false` 的高度。
   - `scrollBeyondLastLine`、`scrollBeyondLastColumn`、`revealHorizontalRightPadding` 等语义。
4. **Gutter 与行号**
   - `lineNumbersMinChars`、`lineDecorationsWidth`、folding 列、`glyphMarginWidth = lineHeight × lane`；`lineNumbers` 四种模式（on/off/relative/interval）、活动行号色、末行 dimmed、tabular-nums。
   - 折叠控件（▸/▾、hover 显示、点击折叠/展开）与折叠高亮。
5. **Padding / view zone / 行高**
   - `padding.top/bottom`；自定义行高（decoration 行高）、view zone、block decoration；为 M7 的 find view zone、code lens、inlay hint 提供布局基础。
6. **折行**
   - `wordWrap` 三种模式按视口宽度、`wrappingIndent`、resize 重排、折行行映射；折行下选区/光标/行号/缩进参考线/查找高亮一致。
7. **滚动条与 overview**
   - 垂直 14 / 水平 12 默认、sliderSize/arrowSize、auto/visible/hidden、最小滑块 20、active/hover 状态、`scrollByPage`；overview ruler 作为独立 lane，带 marker/光标/选区/查找/诊断轨道。
8. **Minimap**
   - 默认开启；字符/glyph 渲染、scale/maxColumn/side/showSlider/autohide；随滚动/编辑重绘；点击居中平滑滚动、拖动滑块、hover 滑块；minimap 在滚动条左侧；滚轮在 minimap 上可滚动。
9. **Sticky scroll**
   - 默认 5 行、outline/folding/indentation 回退、左侧行号、点击跳转、与横向滚动同步、主题色与边框。
10. **缩放与状态通知**
    - `EditorZoom`/zoomLevel（-5..20）而非直接改 fontSize；lineHeight 整数化；`fontZoom`。
    - `applyMetrics` clamp 后发通知；gutter/外部监听/minimap 同步；`_measuredContentWidth` 可缩小。
11. **验收**
    - 生成几何快照矩阵：短/长行、tab、CJK/emoji、折行、折叠、zoom、padding、view zone，与上游在 1px 舍入规则内相等（明确写出每项的容差）。
    - 固定字体 golden 像素评审（允许字体光栅化差异）。

**退出标准**：审计 2.4–2.16 全部 verified；`tool/monaco_ci.sh` 的几何快照全绿；minimap/sticky/scrollbar 交互测试通过。

### M4 — 输入与编辑行为（15–20 人日）

1. **输入分发**
   - `EditorInputBridge` 对全部 selection 生成编辑；键入、IME、自动闭合、overtype、粘贴、撤销分组都按多光标处理；无“只改主光标”路径。
2. **IME**
   - composition 区间不在模型里提前写入（或按上游 CompositionOperation 语义实现）；preedit 下划线渲染、提交/取消/替换、composition overtype、与 undo/自动闭合的交互；真实 macOS/Windows/Linux/Android/iOS/Web 矩阵。
3. **剪贴板**
   - `pasteOnNewLine`、空选区整行复制/剪切/粘贴、多光标 `spread` 按行分发、`multiCursorPaste`、overtypeOnPaste、语法高亮复制（如上游支持）。
4. **类型操作**
   - `autoClosingBrackets`（四值）/`autoClosingQuotes`/`autoClosingOvertype`/`autoClosingDelete`/`autoSurround`；`beforeWhitespace`、`languageDefined` 的 token 判定；`autoIndent` 五策略（含 `full` 的 onEnterRules/indentationRules）。
   - Tab 语义（空选区跳缩进位、部分选区插入缩进、整行/多行缩进）、`indentSize`、空白行重算缩进、insertLineAbove/Below、trimAutoWhitespace、detectIndentation。
   - overtype 替换不跨行。
5. **光标/选择**
   - 按 grapheme/词（wordSeparators、camelCase/snake_case、WordStartFast）移动/选择；智能 Home；折行下的上下移动、可视列记忆、sticky column；按页移动；括号跳转/匹配选择。
   - 有选区按左右折叠；多光标合并/重叠语义；`cursorUndo` 完整历史（含鼠标/普通移动、滚动位置、内容变化清空、上限 50）。
6. **行/词操作**
   - 所有行/大小写/排序/去重/转置命令作用于全部 selection；单光标单行 Sort/Dedup 的整文档语义；空选区大小写对词作用；deleteLines 保持列位置。
7. **多光标交互**
   - Alt+点击 toggle、只读拒绝；上下加光标；矩形列选择（含 Left/Right、拖拽）；Alt+双击只作用于最后光标；粘贴/删除/输入/自动闭合的多光标语义。
8. **只读与模式**
   - `readOnly`/`domReadOnly`/`readOnlyMessage`、`writable` precondition、`keyboardEnabled`、只读 cursor solid、插入/覆盖模式状态与 cursor style。
9. **验收**
   - 行为 transcript：用同一脚本在 M0 参考器和 Flutter 上执行，比较模型文本/选区/滚动/模式，逐条相等。
   - IME 用 fake TextInputClient widget 测试 + 真实设备手测记录（每平台）。
   - 撤销分组用“输入→退格→输入→undo/redo”等序列做 transcript。

**退出标准**：审计 3.6–3.14 及与 6.x 重叠的编辑语义全部 verified；无只作用于主光标的命令；平台 IME 清单签字。

### M5 — 命令、快捷键、上下文（10–14 人日）

1. 命令清单：从 `keybindings`/action 提取覆盖表（126 个 command ID、102 个 action）；补齐核心命令，ID/参数/返回值按上游；未实现的功能命令在对应 M7 功能里关闭。
2. 键位系统：
   - `CtrlCmd` 平台解析；每平台默认表由 `generated/keybindings.json` 驱动；KeyChord（`Ctrl+K Ctrl+C`）；resolve 优先级。
   - when 表达式完整子集（`&& || ! == != in not in =~`）；context keys：`editorTextFocus`、`textInputFocus`、`writable`、`editorReadOnly`、`columnSelection`、`tabDoesNotMoveFocus` 等。
   - `extraKeybindings`/`registerCommand` 等公开扩展点按 API 文档冻结。
3. 查找/替换/跳转快捷键统一由键位表驱动，删除 `semi_code_editor` 中硬编码的 ctrl/meta 分支。
4. 测试：默认键位表按平台逐项与上游 JSON 对比；when 解析器属性测试；`addKeybindingRule` 覆盖测试。

**退出标准**：审计 4.3–4.6 verified；默认键位快照 0 diff；无跨平台误绑。

### M6 — 鼠标、滚动、触摸、焦点（10–14 人日）

1. 指针：按下即定位（不依赖 tap deadline）、双击选词/三击选行/四击全选、拖选方向、边缘外自动滚动（距离/视口分档与上游一致）、内部拖放移动/复制、Alt+点击 toggle、Ctrl/Cmd+点击定义、列选拖拽、多光标拖拽。
2. 触摸：单指拖动滚动正文、长按选词+选区手柄、触摸与选区冲突、pen 选字；与鼠标路径分离。
3. 滚轮/触控板：delta 归一化、主方向、Alt 快滚、灵敏度、平滑滚动、Ctrl/Cmd+滚轮按手势累计并消费事件（不滚外层）、`scrollBy` 修复。
4. 滚动条/minimap/overview：轨道点击翻页/跳转、滑块拖动、hover/active、minimap 点击居中平滑与滑块拖动、滚轮在 gutter/minimap 上也能滚。
5. 焦点：点击聚焦、失焦/聚焦视觉、Tab 焦点、IME 连接/断开、只读/禁用视觉、自动 reveal、blur 时当前行/光标状态。
6. 验收：widget 手势测试 + transcript；真实设备矩阵测滚动/触摸/DPI；golden 测指针状态。

**退出标准**：审计 5.1–5.10 verified；无 tap 延迟、无触摸拖动误选、无滚轮事件穿透。

### M7 — 浮层与语言 UI（25–32 人日）

这是最大也是依赖最多的阶段，必须在 M3 的 view zone/行高/定位基础之后做。

1. **通用浮层布局**：content widget/overlay widget 的 above/below、翻转、clamp、最大宽高、滚动；find view zone、code lens/inlay 的注入文本（占宽度）。
2. **Find/Replace**：上游布局（宽 419/高 34、替换区折叠）、`Ctrl+H` 展开、`Alt+Enter` 全选匹配、替换框 Enter/全部替换、查找范围随所有选区、独立查找/替换历史、无结果状态、seed 选项、选项开关快捷键。
3. **Suggest**：虚拟列表（>8 项可滚动）、above/below、宽度/高度、详情侧栏、`range`/`commitCharacters`/`filterText`、Enter/Tab 策略、触发字符/自动建议、模糊排序、图标、状态栏。
4. **Hover/Signature**：上下定位、可交互、点按/滚动关闭、多 provider 合并、参数文档、重载切换、手动触发（`Ctrl+Shift+Space`，不能补全抢占）。
5. **导航/Peek/Picker**：F12 单结果直达、多结果 peek/跳转、Shift+F12 引用、文档/工作区符号实时过滤与空态、符号名/容器/图标、单结果直达；代码操作支持 disabled/preferred/command/空态/分组；Rename 预填/校验/rejectReason/预览；格式化 picker。
6. **语言特性渲染**：CodeLens（resolve + view zone）、InlayHint（注入占位）、Color decorator/取色器、DocumentLink tooltip/active、InlineCompletion ghost text（range/filterText/多行）、semantic tokens 主题样式与增量，snippet 镜像/transform。
7. **其他视图**：括号匹配高亮与选择、折叠控件/命令、sticky 交互、右键菜单动态项/键位显示/边缘避让/Shift+F10、diff editor（hunk 导航滚动、side-by-side/inline 切换、折叠未变更、editable 的 spacer/接受拒绝）。
8. **可访问性**：所有浮层按钮/列表/菜单可键盘聚焦、角色 Semantics、焦点环、读屏标签。
9. **验收**：每个组件有固定 provider 场景 + 上游截图/几何快照；行为 transcript 覆盖打开/键盘操作/关闭；a11y 语义测试。

**退出标准**：审计 6.1–6.15 全部 verified；每个浮层的几何/颜色/键盘行为与上游快照一致；a11y 用例通过。

### M8 — 选项与公开 API 完整度（10–15 人日，随功能并行）

1. 选项注册表：180 个 key 全量建模（类型、默认值、值域、平台差异、子配置、嵌套更新），`MonacoEditorOptions` 暴露等价字段/子对象；不支持项不能静默忽略。
2. 逐项行为接入：各功能实现时同时接入对应选项；M8 做最后清单核对，任何“字段存在但无效果”的选项必须删掉或实现。
3. 模型级选项：`detectIndentation`、`trimAutoWhitespace`、`tabSize`/`insertSpaces`、`bracketPairColorizationOptions`、`largeFileOptimizations` 等。
4. 公开 API：`Monaco` standalone facade 的 38 个导出对标（create/model/editor/commands/themes/markers/tokenization），多模型、事件与销毁语义；命令/键位/主题注册扩展点。
5. 文档：重写 `docs/monaco_editor_api.md` 的实现状态；重新校准 `docs/monaco_parity/status.md`（删除已完成但实际未完成项）；更新 `README`/CHANGELOG/迁移指南。
6. 验收：`options.json` 与实现默认值/值域自动对比 0 diff；选项生效矩阵（每个选项至少一个测试或声明由哪项测试覆盖）；API smoke test。

**退出标准**：审计 7.2–7.5 verified；180 个 key 全部有状态（实现/显式例外）；公开 API 文档与代码一致。

### M9 — 回归、性能与发布（8–12 人日）

1. 全量跑：`flutter test`、`flutter analyze`、benchmark、`tool/monaco_ci.sh`、parity 语义快照、golden、参考捕获器、上游漂移检查。
2. 真实设备矩阵：macOS / Windows / Linux / Web / Android / iOS；每平台测 IME、触摸、DPI、系统快捷键冲突、字体回退、高对比度。
3. 性能门槛：输入延迟、100k 行滚动、主题切换、find/suggest 响应；在 profile/release 下记录，对比 M0 基线不退化。
4. 发布：breaking change 迁移指南、CHANGELOG、版本号、已知例外清单。
5. 上游漂移机制：固定版本；升级时先跑 M0 提取器和参考快照，新增差异进入 gaps.md，不在同一 PR 悄悄升级。

**退出标准**：全部 gap 为 verified 或 §8 例外；真实设备矩阵签字；性能指标达标；文档/状态/CHANGELOG 同步。

---

## 4. 审计条目 → 里程碑对照（防漏项）

| 审计章节 | 条目 | 主里程碑 |
|---|---|---|
| 1 主题与颜色 | 1.1–1.2 | M1 |
| | 1.3–1.11 | M2（1.3/1.10 部分在 M1/M3 关闭） |
| 2 字体、度量与布局 | 2.1–2.3、2.17 | M1 |
| | 2.4–2.16 | M3 |
| 3 输入与编辑 | 3.1–3.5 | M1 |
| | 3.6–3.14 | M4 |
| 4 键位与命令 | 4.1–4.2 | M1 |
| | 4.3–4.6 | M5 |
| 5 滚动、鼠标与交互 | 5.1–5.10 | M6 |
| 6 浮层与语言 UI | 6.1–6.15 | M7（颜色/surface 子项在 M2 关闭） |
| 7 选项体系 | 7.1 | M1 |
| | 7.2–7.5 | M8（随功能并行接入） |

补充：审计报告里列为 C 的已声明简化（轻量 minimap、view zone 缺失、picker 替代 peek 等）如果仍然保留，则 R3 未完成；它们要么在本计划里按 M7/M3 补齐，要么进入 §8 例外清单，不能继续以 C 类名义存在。

---

## 5. 排期、依赖与并行

### 5.1 关键依赖

```
M0 ──> M1 ──┬──> M2 ──> M3 ──> M7 ──> M9
            │         └──> M6 ──┘
            └──> M4 ──> M5 ──> M8 ──> M9
```

- M0 必须在 M1 前完成（否则 P0 修复没有验证基线）。
- M2 可早于 M3；M3 的 view zone/行高必须早于 M7 的 find/code lens/inlay。
- M4/M5 与 M2/M3 可并行；M8 随功能逐步接入，最后做覆盖核对。
- M6 依赖 M3 的度量与 M1 的坐标/键位基础；M7 依赖 M3 和 M4（suggest/find 的编辑语义）。

### 5.2 两种排法

- **单人（串行）**：M0 → M1 → M2 → M3 → M4 → M5 → M6 → M7 → M8 → M9，约 24–31 周。
- **双人（推荐）**：
  - 轨道 A（视图）：M0 → M1 → M2 → M3 → M6 → M7；
  - 轨道 B（行为）：M0 → M1 → M4 → M5 → M8 → 支持 M7 的编辑语义；
  - 汇合 M9，约 16–21 周。
- **R1 交付点**：M1 结束即可发布一个“默认视觉与 P0 行为已对齐”的版本，不必等全量完成。

---

## 6. 验证策略

### 6.1 三层对比

1. **语义快照（必选、每次 PR）**
   - 颜色：按主题键/token scope 的取值，精确相等。
   - 几何：行高、行号栏宽、contentLeft、滚动条/minimap 尺寸、行矩形、光标矩形，按上游的取整规则比较（默认允许 ±1px 舍入差，单项必须写明容差）。
   - 配置：options 默认值/值域、默认键位表、theme key 表，与生成 JSON 自动 diff。
2. **行为 transcript（必选、每次 PR）**
   - 固定脚本在参考器和 Flutter 上执行，比较文本、selections、scrollTop/Left、mode、widget 状态。
   - 覆盖：键入/IME/删除/粘贴/撤销/redo/多光标/列选/查找替换/折行/折叠/自动闭合/自动缩进/键位/鼠标手势。
3. **视觉 golden（每日/发布前）**
   - 固定测试字体（两侧同一字体文件）、DPR 1 和 2、多主题、多尺寸。
   - 由于 Skia/Impeller 与浏览器字体光栅化不同，允许像素差阈值；但颜色、布局、尺寸必须先用语义快照卡住。golden 只作为视觉回归网，不用容忍度掩盖“颜色/尺寸错了”的语义问题。

### 6.2 平台矩阵

- 必测：macOS、Windows、Linux（桌面）、Chrome/Web，移动端至少 Android/iOS 各一台。
- 平台专项：IME（拼音/日文/Emoji）、AltGr、死键、系统快捷键冲突、触摸滚动/长按、DPI 1/2/3、高对比度、字体回退。
- 无法进 CI 的项目在发布清单里保留人工签字记录，不能默认“没测 = 通过”。

### 6.3 现有测试

- `test/monaco` 的 746 passed / 118 skipped 基线在 M0 先固化（2026-12-16 快照）；对 86 条 textmate 语料跳过逻辑保持“缺语料跳过、有语料全过”语义，但 M1 的主题测试必须新增，不能靠跳过。
- 改动行为导致旧测试失败时：先判断旧测试是否在固化错误行为；是则更新预期并在 PR 说明；否则修实现。禁止 `skip`/`delete` 来绕过。

---

## 7. 风险、假设与需拍板的决策

### 7.1 主要风险

1. **主题基准歧义**：Monaco standalone 的 `vs`/`vs-dark` 短 token 规则与 VS Code TextMate 主题规则不是一回事。M0 必须先确认“TextMate 语法 + 内置主题”在上游的真实颜色，再决定用 VS Code TextMate 主题数据还是做映射；否则可能把“修对了 scope，却对错了参照”。
2. **Peek view / 完整 minimap / code lens view zone** 工作量最大且接口牵一发而动全身；M7 的 25–32 人日是粗估，可能需要二次拆分。
3. **像素级一致不可达**：Flutter 与浏览器字体/抗锯齿/合成不同。计划以“语义快照精确 + golden 阈值”验收；如果需要像素级，必须接受固定测试字体和更高成本，且不能外推到真实平台字体。
4. **破坏性默认值**：字号 13→12/14、minimap 默认开启、sticky scroll 默认开启等会改变既有使用方的观感。需要版本和迁移策略（见 §7.2 D2）。
5. **平台 IME/触摸** 无法靠单测覆盖，真实设备时间要预留；Android/iOS 的关键路径尤其需要经验投入。
6. **上游漂移**：固定在 1.148/0.57；升级时更新提取器和快照，不在功能 PR 中附带升级。

### 7.2 开工前需要你拍板

- **D1 参照对象**：以“Monaco standalone 0.57 编辑器行为 + VS Code 1.148 默认 TextMate 主题颜色”为准，还是只以 Monaco standalone 内置主题为准？建议先按前者，M0 用参考捕获器确认。
- **D2 默认值破坏性变更**：是否允许把 `SemiCodeView`/`SemiCodeEditor` 的默认字号（13）、默认 minimap/sticky 等直接改成上游默认？建议允许，并提供一个显式 legacy 配置给老用户，变更写进 breaking change；若不允许，会保留至少 7.1 这一条永久差异。
- **D3 是否包含完整 peek view 与全部 180 个 option key**：本计划默认“包含”，放在 R3（M7/M8）。若先要短周期交付，可把 peek 和部分低频选项移到 R3 之后，但 R1/R2 不受影响。
- **D4 人力与设备**：1 人还是 2 人并行？有哪些真实设备可做 IME/触摸矩阵？这决定采用 §5.2 的 24–31 周还是 16–21 周。
- **D5 平台范围**：Web 是否与桌面同一验收级别？当前 `editor_line_metrics.dart` 的 `dart:io Platform` 需要改成平台抽象，这会牵涉 Web 构建验证。

---

## 8. 显式例外清单（初始为空，验收时必须解释）

目前建议列入、需在 M9 复核的候选例外（最终以实际验证结果为准）：

- 字体光栅化/抗锯齿/子像素定位的像素差异（语义几何和颜色必须一致；平台字体回退链无法与浏览器完全相同的部分，需固定测试字体或明确不测）。
- 浏览器 DOM/CSS 的无障碍树与内部样式实现细节（语义角色和可操作行为要一致，DOM 结构不要求一致）。
- VS Code workbench 专属能力（扩展宿主、workbench 设置/命令面板、任务/调试等）——不属于 Monaco 编辑器范围。
- 操作系统原生菜单/IME 候选窗/系统触控板手势的底层 UI（只对齐编辑器侧响应）。
- 真实 macOS/Windows/Linux/Android/iOS/Web IME 设备矩阵尚未执行；多光标 IME composition 仍采用即时分发路径（单光标已暂存 preedit），待 M6/M9 真机验收。
- 颜色装饰器只提供色块与自定义下划线，不提供上游取色器交互（`status.md` 已声明 C）；折叠区域由宿主通过 `foldingRegions` 提供，编辑器不内置缩进/括号折叠 provider。
- CodeLens 以顶部可横向滚动的 lens 条展示，不实现按行 `CodeLensViewZone` 行高；InlayHint 注入只作用于模型行首段（折行续行不注入）。
- 122 个选项 key 为显式例外（仅存值/可经 `extraOptions` 读取，原因与覆盖测试见 `options_matrix.md`；**2026-12-16 快照口径**——当前注册表 190 spec = 180 editor 92 implemented / 13 partial / 75 explicitException + 7 model 4/1/2 + 2 standalone 1/1/0 + 1 config-schema（wave154 `stablePeek`）1/0/0 = 98/15/77，显式例外共 77）；`createWebWorker`、`colorizeElement` 为 DOM/Worker 专属，显式抛 `UnsupportedError`。
- 若不选 D3，则 peek view/低频选项的阶段性缺席；R3 完成前不得称为“已抹平”。

任何新差异如果决定不修，必须在这里写原因、影响范围和用户可见后果，并在 `gaps.md` 标 `wontfix`；不允许只改文档状态。

---

## 9. 开工前检查清单

- [ ] 确认 D1–D5（§7.2）。
- [ ] 冻结上游 commit 并记录；`extract.py` 生成四份 JSON 并入库。
- [ ] `tool/monaco_reference/` 能在本地跑通并导出至少 5 个基准场景。
- [ ] `gaps.md` 建好，78 条审计条目全部有 G-ID 和主里程碑。
- [ ] `tool/monaco_ci.sh` 能跑语义快照/单测/analyze/benchmark。
- [ ] 固定测试字体、golden 基线目录和 CI 运行环境确定。
- [ ] 破坏性默认值变更的 CHANGELOG/迁移指南模板就绪。
- [ ] 明确第一迭代只做 M0 和 M1，并在 M1 结束评审 R1。

---

## 10. 最近三个可交付切片（如果要短周期验收）

1. **切片 1（M0 + M1 前半）**：主题 token 映射 + 默认值 + 当前行/光标/行号颜色 + 主题键快照；约 2 周。可直接看到默认外观变化。
2. **切片 2（M1 后半）**：折叠/折行坐标、缩进参考线、选区光标、撤销分组、代理对、自动 reveal、平台键位安全；约 2 周。R1 完成。
3. **切片 3（M2 + M3 的基础）**：完整主题系统、字体度量、tab 展开、contentWidth、gutter/行号、滚动条；约 3–4 周。进入 R2。

每个切片都独立跑 parity gate；切片结束更新 gaps.md、status.md 与 CHANGELOG。
