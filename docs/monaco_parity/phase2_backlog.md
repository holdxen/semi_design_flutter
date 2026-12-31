# Monaco Phase 2 差异 backlog

> 来源：`docs/monaco_upstream_remaining_diff.md`（2026-12-16 复核，逐条标题/ID 原文）；工作包映射见 `docs/monaco_upstream_parity_plan_phase2.md` §4。
> 本表是 Phase 2 的计分板，不替代 `docs/monaco_parity/gaps.md`（旧 78 条，部分已降为 `partial`）。旧条目与本表条目按问题域对应，不一一映射。
> 复核报告正文列 95 条（C/L/E/K/M/U/O），另有 E16、K14、M14 三条低置信/需实机项，共 98 行；低置信项归 WP0，需要实机或运行时参考采集才能关闭。
>
> **维护约定**
> - 一行一条差异；ID、级别（P0/P1/P2）、类型（A/B/C，保留复核报告里的组合类型如 `A/B`）、标题与复核报告一致，修改前先改复核报告。
> - `status` 取值：`open`（未开始）/ `in_progress`（并行实现中）/ `verified`（已修复且有证据）/ `wontfix`（已批准例外）。
> - 每行成为 `verified` 前必须在 `covering test` 或 `evidence` 写出可复现的证据：行为/对拍/golden 测试名，或参考 JSON/截图/真机验收记录。只加默认值测试不算；只有"已声明 C 类"不算，必须同时有 `wontfix` 审批记录。
> - `WP`：WP0 低置信验证与基线采集；WP1 主题（C1–C12）；WP2 几何（L1–L13）；WP2b 可变行高（L14）；WP3 输入（E1–E16）；WP4 键位（K1–K14）；WP5 鼠标（M1–M14）；WP6 浮层（U1–U16）；WP7 选项/API/文档（O1–O12）。
> - 更新本表时同步复核 `gaps.md` 和 `status.md` 的口径，避免再次出现"全绿但只修主场景"。

| ID | Level | Class | Title | WP | Status | Covering test | Evidence |
|---|---|---|---|---|---|---|---|
| C1 | P0 | A | 括号层级 ≥4 的括号变透明（新回归） | WP1 | verified | monaco_builtin_themes_test | fixed in this round; `bracketPalette` drops alpha=0 entries and cycles the 3 visible colors |
| C2 | P1 | C | 内置 vs/vs-dark 的 token 主题与 Monaco 0.57 standalone 不同（计划已声明） | WP1 | verified | monaco_builtin_themes_test | Built-in token rules are generated from the Monaco 0.57 standalone theme snapshot; TextMate behavior is asserted |
| C3 | P1 | A | 语义 token 双重绘制，且忽略 tokenModifiers / fontStyle | WP1 | in_progress | semi_code_editor_test | Removed the duplicate underline; modifier selectors and semantic font styles remain |
| C4 | P1 | A | 浮层主题键没有按组件区分；Suggest 选中项前景色错误 | WP1 | verified | semi_code_editor_test（suggest uses component theme keys） | Suggest surface, border, selected background and selected foreground use their component colors |
| C5 | P1 | A | 高对比度主题的查找匹配色错误 | WP1 | verified | semi_code_editor_test（high-contrast find matches use the theme border） | HC find matches now fall back to the theme's border key |
| C6 | P2 | A/B | `defineTheme` 语义损失 | WP1 | in_progress | monaco_builtin_themes_test | Foreground/default token color and scrollbar/minimap colors are wired; inherit=false and full token-rule merge semantics remain |
| C7 | P2 | A | CodeLens / placeholder / ghost title / 空白字符颜色仍由前景派生 | WP1 | in_progress | editor_viewport_test（visible whitespace markers use editorWhitespace.foreground） | CodeLens, placeholder, ghost text and whitespace colors are keyed; validate each surface and its fallback |
| C8 | P2 | A | Overview ruler 诊断颜色用错键 | WP1 | in_progress |  | Diagnostic ruler markers now read editorOverviewRuler.*Foreground; add a painter-level assertion |
| C9 | P2 | A/B/C | 括号着色算法的简化 | WP1 | open |  |  |
| C10 | P2 | B | 431 色表实际消费很少；minimap 高亮未接 | WP1 | open |  |  |
| C11 | P2 | B | 无高对比度自动检测；`setTheme` 未知 id 抛异常 | WP1 | in_progress | monaco_builtin_themes_test | Unknown ids now fall back to vs; platform high-contrast auto-detection remains |
| C12 | P2 | A | Diff 编辑器主题是硬编码色 | WP1 | verified | diff_theme_test | DiffEditor resolves inserted/removed, gutter, unchanged-region, overview and border colors from active theme keys |
| L1 | P1 | A | 点击/拖拽列映射仍按固定 charWidth | WP2 | verified | shaped_hit_test_test | Visible rows use RenderEditorLine shaped offsets; proportional/CJK/emoji, wrapped view positions and inlay hint mapping covered |
| L2 | P1 | A | `wordWrap` 断点与宽度算法不一致 | WP2 | open |  |  |
| L3 | P2 | A | 空白字符颜色与折行 trailing/填充符 | WP2 | open |  |  |
| L4 | P2 | A/B | Gutter 宽度与 `lineNumbers` 模式 | WP2 | open |  |  |
| L5 | P2 | A | 缩进参考线 active 范围与 tab 列；`bracketPairGuides` 未接线 | WP2 | in_progress | layer_stack_test | Guides now use upstream per-line counts/columns, blank-line inheritance and active scope; bracketPairGuides remain unwired |
| L6 | P2 | A | 折叠控件显示时机/外观 | WP2 | open |  |  |
| L7 | P1 | A/C | Minimap 仍是轻量行条图，且长文档采样坐标错误 | WP2 | in_progress | editor_minimap_test | Fixed scroll-window sampling, click-to-center and drag; full character rendering/options/highlights remain |
| L8 | P1 | A/B | Sticky scroll 交互失效、数据模型未对齐 | WP2 | in_progress | semi_code_editor_test（sticky scroll pins enclosing lines while scrolling） | Sticky rows are clickable now; outline model/options/hover and hidden-fold filtering remain |
| L9 | P2 | A | 滚动条可见性与子选项；overview ruler 过简 | WP2 | open |  |  |
| L10 | P2 | A | `renderLineHighlight: gutter/all` 缺 gutter 背景/边框 | WP2 | verified | gutter_highlight_test + options_behavior_test | Gutter paints the active line's editor.lineHighlightBackground and 2px border in gutter/all modes, including wrapped rows, and the option test asserts the mode reaches the gutter |
| L11 | P2 | A | Block 光标是纯色块覆盖，不是反色字形 | WP2 | verified | layer_stack_test + monaco_builtin_themes_test | Block caret repaints the grapheme using editorCursor.background (opposite of cursor color when absent); canvas layer test records the glyph paint and palette maps the theme key |
| L12 | P2 | B | Glyph margin 无交互 | WP2 | open |  |  |
| L13 | P2 | A | Rulers 仅 `List<int>`，且层叠可能压文字 | WP2 | open |  |  |
| L14 | P2 | C | 仍是固定行高架构 | WP2b | open |  |  |
| E1 | P0 | A | 自动闭合引号缺少 word 字符 / 未配对保护 | WP3 | verified | auto_closing_test | fixed in this round; word-character guard and unmatched-closer balance check |
| E2 | P1 | A | 自动配对删除/覆盖把 `auto` 当 `always` | WP3 | verified | upstream_input_parity_test + text_input_bridge_test | Tracks auto-inserted close characters; explicit always/never and backslash behavior covered |
| E3 | P2 | A | `autoSurround` 规则不完整 | WP3 | verified | upstream_input_parity_test + text_input_bridge_test | Uses surroundingPairs fallback; whitespace-only and quote-over-quote cases rejected |
| E4 | P1 | A | 非扩展 Up/Down 在有选区时基点错误 | WP3 | verified | upstream_input_parity_test | Up and Down collapse to the appropriate selection edge |
| E5 | P1 | A | 折行后 `cursorEnd` 落点错误 | WP3 | verified | upstream_input_parity_test | Wrapped cursorEnd reaches visual line end before model line end |
| E6 | P2 | A | 词移动跨行与多光标 WordStartFast | WP3 | verified | upstream_input_parity_test + cursor_movement_test | Previous-line word start and multicursor fallback covered |
| E7 | P1 | A | 自动缩进/语言缩进规则不完整 | WP3 | verified | upstream_input_parity_test + controller tests | DecreaseIndentPattern, OnEnterRule fields/actions and blank-line Tab covered |
| E8 | P1 | A | 多数编辑命令结束后缺 undo stop | WP3 | verified | upstream_input_parity_test | Consecutive paste and deleteLines are separate undo elements |
| E9 | P1 | A | 移动/删除只按 code point，不按 grapheme cluster | WP3 | verified | strings_grapheme_test | Combining marks and emoji clusters move/delete as a grapheme |
| E10 | P2 | A | 多光标 overtype 缺失；overtype 与自动闭合顺序相反 | WP3 | verified | upstream_input_parity_test + text_input_bridge_test | Overtype applies at each cursor; auto-close precedes overtype |
| E11 | P2 | A | `emptySelectionClipboard:false` 时仍整行复制/剪切 | WP3 | verified | upstream_input_parity_test | Empty-selection copy/cut are no-ops when disabled |
| E12 | P2 | A | `detectIndentation` 算法简化 | WP3 | verified | upstream_input_parity_test | Tabs/spaces voting and indentation deltas follow upstream guesser |
| E13 | P2 | A/B | 模型 API 与编辑校验不完整 | WP3 | in_progress | upstream_input_parity_test | Edit range validation and external cursor mapping fixed; Editor/Model API surface remains under O2/O3 |
| E14 | P2 | C/B | Snippet 只实现子集 | WP3 | in_progress | snippet_test + snippet_session_test | Nested placeholders, choices, mirrors/ranges, variables, insertSnippet command and Tab/Shift+Tab navigation added; regex transforms remain literal, widget completion/session integration needs broader coverage |
| E15 | P2 | A | 多光标 IME / composition 边界 | WP3 | verified | upstream_input_parity_test + text_input_bridge_test | Secondary cursor lookback and composition-end auto-close covered; full device matrix remains E16 |
| E16 | P2 | A | IME 候选窗 / preedit 定位等低置信项（需实机） | WP0 | open |  | low-confidence; needs runtime/device verification (WP0 checklist) |
| K1 | P1 | B | Escape 取消选区 / 移除额外光标命令缺失 | WP4 | verified | upstream_input_parity_test + keybinding_test + semi_code_editor_test | Commands and platform-neutral Escape bindings remove secondary cursors first, then collapse selection; widget sequence covered |
| K2 | P1 | B | 查找/补全/重命名/快速修复等命令 ID 未注册 | WP4 | open |  |  |
| K3 | P1 | A | 大量快捷键硬编码在 `SemiCodeEditor`，绕过解析器且跨平台双绑 | WP4 | open |  | 未关闭；wave97 把 inline suggestion 的 showNext/showPrevious 默认键（Alt+]/Alt+[）放进键位表，wave98 把 Tab/Ctrl+Right/Escape 三个 inline 默认键也迁入键位表（带 upstream when），其余 contrib 的硬编码键仍在 |
| K4 | P1 | A | `extraKeybindings` 无法覆盖默认键位；`Monaco.addKeybindingRule(s)` 是空操作 | WP4 | open |  | 未关闭；wave97 起 inline suggestion 的 7 个动作在 widget 预览处理里经键位解析器分发（`_isInlineSuggestCommand`），wave98 起 Tab/Ctrl+Right/Escape 的默认 inline 键也由同一解析器解析（宿主规则可替换），其余硬编码键仍在 |
| K5 | P1 | B | 格式化无默认键位 | WP4 | verified | keybinding_test | Shift+Alt+F formats the document (Linux Ctrl+Shift+I), and Ctrl/Cmd+K Ctrl/Cmd+F formats the selection; added the missing keyI logical key mapping |
| K6 | P1 | B | 浮层类 `when` 上下文键从不注入 | WP4 | open |  |  |
| K7 | P2 | A/B | 键位 API 表达力/生命周期 | WP4 | open |  |  |
| K8 | P2 | A | Chord 状态无超时/失焦清理，非法第二键落入普通快捷键 | WP4 | open |  |  |
| K9 | P2 | B | 具体默认键位缺项 | WP4 | open |  |  |
| K10 | P2 | A | 默认规则的 `when`/权重与上游不符 | WP4 | open |  |  |
| K11 | P2 | C | 建议列表 Tab 与 `tabCompletion` 默认值相反（已声明） | WP4 | open |  |  |
| K12 | P2 | C | `tabFocusMode` / `accessibilitySupport` 只存值 | WP4 | open |  |  |
| K13 | P2 | C | 查找选项快捷键未实现 | WP4 | open |  |  |
| K14 | P2 | A | IME 组合期快捷键、物理键与小键盘/AltGr 映射（需实机） | WP0 | open |  | low-confidence; needs runtime/device verification (WP0 checklist) |
| M1 | P1 | A | 双击/三击后的拖选与 Shift 组合 | WP5 | open |  |  |
| M2 | P1 | A | Alt/列选鼠标语义 | WP5 | open |  |  |
| M3 | P1 | A | 修饰键平台语义：链接/定义、Mac Ctrl+点击、拖拽复制 | WP5 | open |  |  |
| M4 | P1 | A | 失焦不关闭浮层 | WP5 | in_progress | semi_code_editor_test（rename and overlay flows） | Suggest/signature/inline/hover/menu close on blur; rename preserves its own input focus; add explicit outside-focus behavior test |
| M5 | P2 | A | Minimap 交互（渲染问题见 L7） | WP5 | open |  |  |
| M6 | P2 | A | 内部拖放反馈与启动条件 | WP5 | open |  |  |
| M7 | P2 | A | 外部 drop 忽略指针位置 | WP5 | open |  |  |
| M8 | P2 | A | 拖选自动滚动：轴与时钟 | WP5 | open |  |  |
| M9 | P2 | A | 鼠标中键被当左键 | WP5 | verified | controller_view_test | Middle-button press and drag now create a column selection by default, matching scrollOnMiddleClick=false; automatic middle-click scrolling for the true option remains an explicit option exception |
| M10 | P2 | A | 链接 hover 激活与修饰键无关 | WP5 | open |  |  |
| M11 | P2 | A | `scrollBy` 步长仍是空操作 | WP5 | open |  |  |
| M12 | P2 | A | 行号栏缺多光标修饰键 | WP5 | open |  |  |
| M13 | P2 | C | 触摸/笔 | WP5 | open |  |  |
| M14 | P2 | A | 触控板捏合、滚轮归一化、120Hz 拖选滚动（需实机） | WP0 | open |  | low-confidence; needs runtime/device verification (WP0 checklist) |
| U1 | P1 | A | Find 选项与交互缺口 | WP6 | open | test/monaco/editor_view/find_global_clipboard_test.dart | 未关闭；wave105 回补 `find.globalFindClipboard`（`MonacoEditorController.readFindText`/`writeFindText` 宿主回调或 `findTextClipboard`，`_openFind`/F3 无选区种子时读全局词并回写、重新聚焦同步）与 `find.history`/`replaceHistory`（`never` 时历史为空）；仍缺 workspace 持久化存储、历史下拉 UI（wave175 已关闭多光标 selection seed：`_openFind` 按上游 primary-selection 播种，12 tests） |
| U2 | P1 | A+B | Suggest 过滤是前缀匹配，不是 fuzzy | WP6 | in_progress | fuzzy_match_test + semi_code_editor_test（suggest uses fuzzy subsequence matching） | Fuzzy subsequence and word-start behavior wired; upstream score ordering, match highlight and suggest.* filters remain |
| U3 | P1 | A+B | Hover 内容与定位 | WP6 | in_progress | monaco_markdown_blocks_test | Fenced code, headings, quotes, flat lists and visible-link URLs render; marker hover/range/default above placement and richer Markdown remain |
| U4 | P1 | A | Rename UI 简化 | WP6 | open |  |  |
| U5 | P1 | A+B | Quick Pick 过滤/尺寸 | WP6 | open |  |  |
| U6 | P1 | A | 只读提示不可见 | WP6 | open |  |  |
| U7 | P1 | A | InlayHint 模型/选项不全 | WP6 | open |  |  |
| U8 | P1 | A | 右键菜单仍是固定项 | WP6 | open |  |  |
| U9 | P1 | B | SignatureHelp 不可交互 | WP6 | open |  |  |
| U10 | P1 | A+B | InlineCompletion 只取第一项，ghost text 不参与布局 | WP6 | open | test/monaco/editor_view/inline_suggest_cycle_test.dart + test/monaco/editor_view/inline_suggest_multicursor_test.dart + test/monaco/language/ghost_text_test.dart | 「只取第一项」已由 wave97 关闭：保留整个候选列表与选中下标，`editor.action.inlineSuggest.showNext`/`showPrevious`（Alt+]/Alt+[ 进键位表，precondition `writable && inlineSuggestionVisible`）按 `(idx + delta + n) % n` 轮换，`UpdateRequest.satisfies` 决定是否重新请求 provider；wave99 对齐 computeGhostText（26 个上游用例）与多光标 secondary edits/最小编辑光标落位；ghost text 仍是 overlay、不参与布局（这部分未关闭） |
| U11 | P1 | A+B | Diff UI 缺口 | WP6 | open | test/monaco/diff/editor/diff_line_numbers_test.dart | 未关闭；wave100 审计并回补 diff 行号绘制：diff gutter 接入 `editor.lineNumbers` 四模式、`editorLineNumber.*` 颜色、`lineNumbersMinChars` 宽度、`lineNumbers: off` 隐藏；`shouldRepaint` 修订。wave101 回补：`hideOriginalLineNumbers`/`compactMode` 进 `_RenderOptions` 并随 `diffOptionsHandle` 原地重渲染（`inlineViewHideOriginalLineNumbers`）；compact-control 折叠带画行号列 `line-number-control` fold/unfold 图标；moved-block `modifiedContentLeft` 计入 35px split gutter。wave103 回补：pane gutter `+`/`−` 绘制级断言（`lastPaintedTexts`）与内联布局 original 行号 strip（`diff-inline-original-strip`，`hideOriginalLineNumbers`/`compactMode` 隐藏）。仍缺：golden 截图断言 |
| U12 | P2 | A | Code Action 分组展示 | WP6 | open |  |  |
| U13 | P2 | B | Go to Line 仅支持行号 | WP6 | open |  |  |
| U14 | P2 | B | 括号匹配 `near` 与 `always` 等价；overview ruler 无括号匹配标记 | WP6 | open |  |  |
| U15 | P2 | A | `quickSuggestions` 类型/默认语义 | WP6 | verified | test/monaco/editor_view/suggest_quick_suggest_token_category_test.dart + test/monaco/editor_view/suggest_options_upstream_test.dart | 三类对象 + on/inline/off/offWhenInlineCompletions 取值已接线（wave22）；comment/string token 类别在触发时按上游 `suggestModel.ts:418-434` 判定（wave93），默认配置下注释/字符串内不再触发 quick suggest（此前端口在注释/字符串内也触发） |
| U16 | P2 | A | 浮层文案中英文混杂 | WP6 | open |  | 文案本地化未做；U16 下的「Find 栏预留高度固定 40/80」备注已关闭：wave94 接入 `find.addExtraSpaceOnTop`，wave95 把查找栏改为上游 overlay 定位（编辑器顶部、minimap 左侧）+ `FindWidgetViewZone` 实测高度（减 `padding.top`），见 test/monaco/editor_view/find_add_extra_space_on_top_test.dart |
| O1 | P1 | B | standalone facade 与 widget/controller 基本不连通 | WP7 | in_progress | semi_code_editor_test（Monaco facade commands, keybindings, and markers reach widgets） | Global commands, dynamic keybindings, markers and model language propagate; facade model lifecycle and action disposal semantics remain |
| O2 | P1 | B | Editor 命令式 API 与细粒度事件缺失 | WP7 | open |  |  |
| O3 | P1 | B | Model/URI API 不完整 | WP7 | open |  |  |
| O4 | P1 | A | `controller.value =` 与上游 `setValue` 语义不同 | WP7 | open |  |  |
| O5 | P1 | A | 大量 `implemented` 选项只是窄化实现/仅存值 | WP7 | verified | options_registry_test + options_matrix.md | 190 specs = 180 editor (93 implemented / 13 partial / 74 explicitException) + 7 model (4/1/2) + 2 standalone (1/1/0) + 1 config-schema (1/0/0) = 98 / 15 / 77; generator emits standalone and config-schema specs |
| O6 | P2 | B | 语言注册 API 不完整 | WP7 | open |  |  |
| O7 | P2 | A | 值域校验与参考元数据仍有错 | WP7 | open |  |  |
| O8 | P2 | A | 运行时通过 controller 更新 options 的刷新路径不全 | WP7 | open |  |  |
| O9 | P2 | A | 只读提示与 aria 语义 | WP7 | open |  |  |
| O10 | P2 | A | 文档/声明漂移 | WP7 | open |  |  |
| O11 | P2 | B | API 形状差异 | WP7 | open |  |  |
| O12 | P2 | C | 显式不支持项 | WP7 | open |  |  |
