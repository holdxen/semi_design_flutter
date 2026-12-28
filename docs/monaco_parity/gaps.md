# Monaco 上游对齐 gap registry

> 由 `tool/monaco_parity/gen_gaps.py` 从 `docs/monaco_upstream_appearance_behavior_diff.md` 生成；**不要自动覆盖**，
> 后续由人工维护 Status / Test / Evidence 列。状态取值：`open` / `in_progress` / `verified` / `partial` / `wontfix`。`partial` = 主症状已修但复核 §8 指出明确残余。
> `wontfix` 只能对应计划 §8 显式例外。
>
> **口径说明（2026-12-24）：** 本表是 2026-12-16 复核口径的**旧 78 条 gap registry**，不是当前 86 条独立审计（后者 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE，见 `docs/monaco_parity/status.md` 与 `docs/porting_audit/monaco_summary.md`）。状态计数与 `tool/monaco_parity/gaps_report.py` 一致（36 verified / 42 partial / 0 open）；后续 wave 只同步了个别计数（如 G-7.2 的 190 spec），未把每条后续修复回填到各行（例如 G-6.11 的 inline completion 多候选循环与提示工具栏在 wave145 已接线，当前状态见 `status.md`）。当前能力与残余以 `status.md`、`phase2_backlog.md` 和独立审计为准。

共 **78** 条。按严重度：P0 13、P1 52、P2 13。按类型：A 71、B 6、C 1。按状态：verified 36、partial 42（2026-12-16 复核 §8 降级；本轮 E4/E5/E8 关闭了 2 条残余）。

| 里程碑 | 条目数 |
|---|---:|
| M1 | 14 |
| M2 | 9 |
| M3 | 13 |
| M4 | 9 |
| M5 | 4 |
| M6 | 10 |
| M7 | 15 |
| M8 | 4 |

| ID | 级别 | 类型 | 标题 | 里程碑 | 状态 | 关闭测试 |
|---|---|---|---|---|---|---|
| G-1.1 | P0 | A | token 规则直接拿 Monaco token 名当 TextMate scope，配色系统性错乱 | M1 | verified | monaco_builtin_themes_test |
| G-1.2 | P0 | A | 当前行高亮画成整行实心填充，上游默认是 2px 边框 | M1 | verified | layer_stack_test + monaco_builtin_themes_test |
| G-1.3 | P1 | A | 光标颜色取 `editor.foreground`，行号颜色用前景色 55% 透明度 | M2 | verified | monaco_builtin_themes_test |
| G-1.4 | P1 | A | 诊断、查找和辅助色大量硬编码，不随主题切换 | M2 | partial | monaco_builtin_themes_test + semi_code_editor_test；partial 残余（复核 §8）：语义 token 下划线/修饰符、HC 查找色、CodeLens 色 |
| G-1.5 | P1 | A | 浮层表面色与选中色用错主题键 | M2 | partial | semi_code_editor_test；partial 残余（复核 §8）：组件级主题键、Suggest 选中前景 |
| G-1.6 | P1 | A | 滚动条 / minimap 滑块颜色用前景透明度推导 | M2 | partial | monaco_builtin_themes_test；partial 残余（复核 §8）：defineTheme 丢失滚动条/minimap 色 |
| G-1.7 | P1 | A | chrome 与 token 主题分离，切换主题不是原子操作 | M2 | verified | semi_code_editor_test |
| G-1.8 | P1 | A | 自定义主题可配置键过少；无高对比度主题、无 `defineTheme`/`setTheme` 等价物 | M2 | partial | monaco_builtin_themes_test；partial 残余（复核 §8）：defineTheme 语义缺口（inherit/semanticHighlighting/editor.foreground/tokenTheme 追加） |
| G-1.9 | P1 | A | `SemiCodeTheme.fromColors` 推导的默认 chrome 与上游颜色默认值不符 | M2 | verified | monaco_builtin_themes_test |
| G-1.10 | P2 | A | sticky scroll 背景半透明 + 常驻下边框 | M2 | verified | semi_code_editor_test |
| G-1.11 | P2 | B | 括号匹配高亮（`editorBracketMatch.*`）未实现 | M2 | verified | semi_code_editor_test |
| G-2.1 | P0 | A | 折叠/折行启用后，文本与叠加层不在同一坐标系 | M1 | verified | view_line_selection_test + full suite |
| G-2.2 | P0 | A/B | 缩进参考线实际不会绘制 | M1 | verified | layer_stack_test |
| G-2.3 | P1 | A | 默认字号、字体族与上游不同（macOS 差 2px） | M1 | verified | semi_code_view_test + reference_defaults_test |
| G-2.4 | P1 | A | 字符宽度测量口径不同，且 `letterSpacing` 不进入度量 | M3 | verified | lib_text_metrics_test |
| G-2.5 | P1 | A | 水平内容宽度少算“末列后 4 列 + 垂直滚动条宽度”，也未用实际 shaped 宽度 | M3 | verified | monaco_editor_view_test |
| G-2.6 | P1 | A | Tab 不会按 tabSize 展开；空白字符渲染只是字符替换 | M3 | partial | semi_code_editor_test；partial 残余（复核 §8）：空白字符颜色/trailing/续行/tab 填充 |
| G-2.7 | P1 | A | 行号栏宽度 / contentLeft 公式少了 minChars 与 decorations/folding 列 | M3 | partial | line_number_gutter_test；partial 残余（复核 §8）：gutter 宽度随 folding/lineNumbers 模式；lineNumbers 非 bool 模式 |
| G-2.8 | P1 | A | Glyph margin 固定 16px，不随行高缩放 | M3 | verified | semi_code_editor_test |
| G-2.9 | P1 | A | 文本垂直基线算法与上游不同 | M3 | verified | semi_code_editor_test |
| G-2.10 | P1 | A | 滚动条尺寸、滑块与 overview ruler 与上游不同 | M3 | partial | scrollbar_test；partial 残余（复核 §8）：滚动条 auto/子选项、overview ruler 光标标记 |
| G-2.11 | P1 | A | Minimap 固定 84px 并把文档拉伸到满高；默认值还相反 | M3 | partial | semi_code_editor_test；partial 残余（复核 §8）：minimap 字符/交互/长文档采样 |
| G-2.12 | P1 | A+B | Sticky scroll 最多 3 行、仅缩进启发式，不带行号/语法着色 | M3 | partial | semi_code_editor_test；partial 残余（复核 §8）：sticky scroll 点击（IgnorePointer）/模型/选项 |
| G-2.13 | P1 | A | `wordWrap: on / bounded` 实际都按 80 列硬折，且没有 `wrappingIndent` | M3 | partial | semi_code_editor_test；partial 残余（复核 §8）：wrap 断点/宽度算法 |
| G-2.14 | P1 | A | 固定行高架构：无自定义行高 / view zone / padding，窗口多 2 行 overscan | M3 | partial | semi_code_editor_test；padding/overscan 已对齐，可变行高/view zone 按 status.md 推迟到 M6（C 类）；partial 残余（复核 §8）：view zone/可变行高仍为 C 类 |
| G-2.15 | P2 | A | mouseWheelZoom 改的是 fontSize 而不是 EditorZoom 级别 | M3 | verified | semi_code_editor_test + editor_line_metrics_test |
| G-2.16 | P2 | A | Rulers 颜色/高度/定位 | M3 | verified | semi_code_editor_test |
| G-2.17 | P0 | A | 存在选区时活动端光标不绘制 | M1 | verified | caret_visible_test |
| G-3.1 | P0 | A | 多光标键入 / IME 输入只作用于主光标，并清空其他光标 | M1 | verified | multicursor_input_test |
| G-3.2 | P0 | A | 有选区时按 Left/Right 会先移动再折叠；纵向/Home/Page 忽略折行与可视列 | M1 | verified | selection_collapse_test + wrapped_cursor_movement_test + upstream_input_parity_test（Up/Down selection edge、wrapped cursorEnd） |
| G-3.3 | P0 | A | 撤销分组边界错误：键入与后续退格/编辑合并；连续退格又不合并 | M1 | verified | undo_grouping_test + upstream_input_parity_test（consecutive paste/deleteLines separate undo elements） |
| G-3.4 | P0 | A | 代理对（emoji 等）按 UTF-16 code unit 移动/删除 | M1 | verified | surrogate_pairs_test |
| G-3.5 | P0 | A | 键盘移动/翻页/输入后不自动把光标滚动到可见区 | M1 | verified | caret_reveal_test |
| G-3.6 | P1 | A | cursorUndo 历史采集范围不对 | M4 | verified | m4_edit_test（滚动由 caret reveal 兜底） |
| G-3.7 | P1 | A | deleteWord 缺空白启发式/自动闭合对删除，且 mac 键位冲突 | M4 | partial | clipboard_commands_test + cursor_movement_test；partial 残余（复核 §8）：auto pair delete 未区分 auto-inserted |
| G-3.8 | P1 | A | 粘贴：空选区整行粘贴与多光标按行分发缺失 | M4 | partial | clipboard_commands_test；partial 残余（复核 §8）：emptySelectionClipboard=false |
| G-3.9 | P1 | A | 自动闭合 / 自动缩进简化，只作用于主光标且选项被压扁 | M4 | partial | m4_edit_test + auto_indent_test；partial 残余（复核 §8）：auto pair word 字符保护、autoIndent 反缩进/enter rules |
| G-3.10 | P1 | A | 行操作 / 大小写 / 排序 / 去重 / 转置只处理主选区；空选区大小写不生效 | M4 | verified | line_operations_test |
| G-3.11 | P1 | A | Tab 语义：部分选区会整行缩进 | M4 | partial | m4_edit_test；partial 残余（复核 §8）：空行 Tab 未用语言规则 |
| G-3.12 | P1 | A | Overtype 会覆盖换行、跨行删除 | M4 | partial | semi_code_editor_test；partial 残余（复核 §8）：多光标 overtype |
| G-3.13 | P1 | A | 只读保护不完整 | M4 | verified | m4_edit_test + multicursor_commands_test |
| G-3.14 | P2 | C | IME preedit 直接写入文档 | M4 | partial | semi_code_editor_test；单光标 preedit 暂存 overlay，多光标保留即时分发，真实设备矩阵未验证；partial 残余（复核 §8）：多光标 composition |
| G-4.1 | P0 | A | 默认键位表不区分平台地双绑 Ctrl/Meta，劫持系统快捷键 | M1 | verified | keybinding_test |
| G-4.2 | P0 | A | 查找/替换/跳转快捷键在 macOS/Windows 上错绑 | M1 | verified | find_shortcuts_platform_test |
| G-4.3 | P1 | B | 大量默认键位/核心命令缺失，键位模型不支持 KeyChord | M5 | partial | keybinding_test + m4_edit_test；KeyChord/核心命令已补齐，全量 379 条键位快照留 M8 校准；partial 残余（复核 §8）：折叠/查找/建议等命令与 F1/F5 等键位 |
| G-4.4 | P1 | A | 列选择命令语义错误 | M5 | partial | keybinding_test + m4_edit_test + semi_code_editor_test；partial 残余（复核 §8）：鼠标列选用像素列/view 行 |
| G-4.5 | P1 | A | Alt+点击 / 鼠标多光标语义不完整 | M5 | partial | semi_code_editor_test；Alt toggle/双击/三击/只读与 gutter 选行；partial 残余（复核 §8）：Alt/列选/双击拖选/平台修饰键 |
| G-4.6 | P1 | A | `when` 上下文与只读保护不一致 | M5 | partial | context_key_service_test + keybinding_test + semi_code_editor_test；partial 残余（复核 §8）：浮层类 context key |
| G-5.1 | P1 | A | 触摸拖动被实现为拖选，移动端无法用手指滚动正文 | M6 | partial | semi_code_editor_test（touch drag scroll / tap 定位）；partial 残余（复核 §8）：长按/选区手柄仍为已声明限制 |
| G-5.2 | P1 | A | Minimap 滚动/编辑后不重绘，滑块始终不动 | M6 | verified | semi_code_editor_test |
| G-5.3 | P1 | A | 选区拖拽的边缘自动滚动在视口内 24px 就触发 | M6 | verified | drag_autoscroll_test |
| G-5.4 | P1 | A | Ctrl/Cmd+滚轮缩放：触控板不累计、逐事件 ±1、不消费滚动事件 | M6 | verified | semi_code_editor_test |
| G-5.5 | P1 | A | `keyboardEnabled: false` 对键盘命令无效 | M6 | verified | monaco_editor_view_test |
| G-5.6 | P1 | B | 内部拖放文本、Ctrl/Cmd+点击定义、行号栏选行缺失 | M6 | partial | semi_code_editor_test（拖放移动/复制、Ctrl+点击定义、gutter 选行）；partial 残余（复核 §8）：拖放指示/启动条件 |
| G-5.7 | P1 | A | 鼠标按下后光标定位被推迟到 tap deadline | M6 | verified | semi_code_editor_test |
| G-5.8 | P2 | A | 滚轮缺灵敏度/Alt 快滚/主方向判定；`scrollBy` 参数是空操作 | M6 | partial | wheel_scroll_test；partial 残余（复核 §8）：scrollBy 步长仍为空操作 |
| G-5.9 | P2 | A | Overview ruler 标记坐标基准错误 | M6 | partial | 按 view line 行偏移/scrollHeight 映射（semi_code_editor）；partial 残余（复核 §8）：overview ruler 光标标记 |
| G-5.10 | P2 | A | 布局约束后的滚动偏移不通知；内容宽度只增不减 | M6 | verified | semi_code_editor_test + editor_scroll_state |
| G-6.1 | P1 | A | InlayHint 直接叠在原文上，不占字符宽度 | M7 | partial | semi_code_editor_test（注入行文本/后续文本右移、内容宽度、光标与点击列映射）；partial 残余（复核 §8）：按行 view zone 类限制仍为已声明 |
| G-6.2 | P1 | A+B | CodeLens 覆盖源码行，未 resolve 的 lens 不显示 | M7 | partial | semi_code_editor_test（顶部 lens 条不遮挡源码、resolveCodeLens 后显示与点击）；partial 残余（复核 §8）：按行 view zone 类限制仍为已声明 |
| G-6.3 | P1 | A | 查找栏布局与上游不同：替换区不能折叠、固定 460 宽、覆盖顶部代码 | M7 | partial | semi_code_editor_test（419 宽、替换区折叠/展开、Ctrl+H、顶部让位）；partial 残余（复核 §8）：find.addExtraSpaceOnTop 等 find 选项 |
| G-6.4 | P1 | A | 查找/替换键盘与状态不完整 | M7 | partial | semi_code_editor_test（Alt+Enter 全选、替换 Enter、Ctrl+Alt+Enter 全部替换、范围随所有选区、独立历史、无结果红色）；partial 残余（复核 §8）：find 选项/历史 |
| G-6.5 | P1 | A | Suggest 列表固定最多 8 项且不能滚动 | M7 | partial | semi_code_editor_test（ListView 虚拟列表/第 9 项可选、上下翻转、宽度按内容、详情侧栏）；partial 残余（复核 §8）：suggest 选项/过滤 |
| G-6.6 | P1 | A | Suggest 接受忽略 `range`/`commitCharacters`/Enter 策略 | M7 | partial | semi_code_editor_test（range 接受、commit 字符、acceptSuggestionOnEnter、quickSuggestions/triggerCharacters）；partial 残余（复核 §8）：suggest 选项/过滤 |
| G-6.7 | P1 | A/B | F12/引用/文档符号 picker：无过滤、无空态、丢弃符号名 | M7 | partial | semi_code_editor_test（单结果直达、符号过滤/子符号/空态、工作区实时查询与名称/容器）；partial 残余（复核 §8）：fuzzy 过滤/描述 |
| G-6.8 | P1 | A/B | Code Action 与 Rename 缺命令执行、禁用/首选/空态、预填/校验 | M7 | partial | semi_code_editor_test（分组/禁用/首选/命令/空态；重命名预填/校验/rejectReason/预览）；partial 残余（复核 §8）：rename UI/分组 |
| G-6.9 | P1 | A | 右键菜单固定 6–7 项，不移动光标，无快捷键/子菜单/边缘避让/键盘入口 | M7 | partial | semi_code_editor_test（光标移动/键位标签/动态项/边缘避让/Shift+F10+方向键+Enter）；partial 残余（复核 §8）：菜单仍固定项 |
| G-6.10 | P1 | B | 浮层交互控件不可键盘聚焦、无读屏语义、无焦点环 | M7 | partial | semi_code_editor_test（查找/右键/补全语义、InkWell 焦点、输入框 focusBorder、picker 行语义）；partial 残余（复核 §8）：列表 Tab 逐项聚焦 |
| G-6.11 | P1 | A | Inline completion 忽略 `range/filterText`，ghost text 直接叠在后缀上 | M7 | partial | semi_code_editor_test（range 替换/覆盖后缀、filterText 校验）；partial 残余（复核 §8）：inline completion 多候选/布局 |
| G-6.12 | P1 | A | EditableDiff：hunk 导航不滚动定位，采用按钮叠在代码第 1 列 | M7 | partial | editable_diff_editor_test；spacer 行仍为 §8 C 例外；partial 残余（复核 §8）：diff 选项/UI |
| G-6.13 | P2 | A | Hover 固定在下方且不可交互 | M7 | verified | semi_code_editor_test + hover_service_test |
| G-6.14 | P2 | A/B | SignatureHelp 无手动触发键、无重载切换、不显示参数文档；`Ctrl+Shift+Space` 被补全逻辑吞掉 | M7 | verified | semi_code_editor_test |
| G-6.15 | P2 | B | 折叠控件、括号匹配高亮、颜色装饰器和链接状态未完成 | M7 | partial | semi_code_editor_test（gutter 折叠切换、色块、链接 tooltip/悬停高亮；括号匹配已存在；取色器为 §8 C 例外）；partial 残余（复核 §8）：unexpected bracket/independent pool；取色器仍为 C 类 |
| G-7.1 | P0 | A | 默认外观选项与上游不一致 | M1 | verified | reference_defaults_test |
| G-7.2 | P1 | B | 26 个字段 vs 上游 180 个 option key，高影响力选项整族缺失 | M8 | partial | options_registry_test + options_behavior_test + options.json/options_matrix.md（190 spec：180 editor 全注册 + 7 model + 2 standalone + 1 config-schema `stablePeek`；editor 90 implemented / 13 partial / 77 explicitException，model 4/1/2，standalone 1/1/0，config 1/0/0，合计 96/15/79 均有说明；generator 已产出 standalone 与 config-schema specs）；partial 残余（复核 §8）：implemented 口径过宽 |
| G-7.3 | P1 | A | 值域校验、zoom 联动、tabSize 回退不一致 | M8 | partial | options_registry_test + options_behavior_test（clamp、SemiCodeView zoomLevel/Ctrl+滚轮、tabSize 探测与统一）；partial 残余（复核 §8）：值域/参考元数据 |
| G-7.4 | P2 | A | `readOnly` 只有布尔，缺 `domReadOnly` / `readOnlyMessage` / `aria*` | M8 | partial | options_behavior_test（domReadOnly 断开输入桥、ariaLabel/readOnlyMessage 语义、readOnly+domReadOnly 语义）；ariaRequired/accessibility* 为显式存值；partial 残余（复核 §8）：可见只读提示/aria |
| G-7.5 | P2 | A | 文档与代码漂移 | M8 | partial | docs/monaco_editor_api.md 重写、status.md 重新校准、README/CHANGELOG 更新；partial 残余（复核 §8）：文档/计数仍漂移（复核 O10） |
