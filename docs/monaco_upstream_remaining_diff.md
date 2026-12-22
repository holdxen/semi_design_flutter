# Monaco 与上游剩余外观 / 行为差异复核（M8 之后）

> 复核日期：2026-12-16
> 被审代码：`lib/src/monaco/**`（HEAD `df741e8dd`）
> 上游基线：VS Code **1.148.0 @ `bfbf12b35b9`**（`$HOME/Documents/Code/Html/vscode`），Monaco Editor **0.57.0 @ `85549d05`**（`$HOME/Documents/Code/Html/monaco-editor`）。默认值以 Monaco 0.57 standalone 的覆盖为准。
> 方法：按七个域（主题、几何、输入、键位、鼠标、浮层、选项/API）做静态源码对拍，并对 `docs/monaco_upstream_appearance_behavior_diff.md` 的 78 条旧发现逐条复核。**未做实机 / 截图 / golden 验证**；未评分性能。
> 与旧文档的关系：旧审计是修复前基线（今天很多结论已不成立），`docs/monaco_parity/gaps.md` 则把 78 条全部标成 `verified`。本报告只列**当前仍存在**的差异，并单独复核 `gaps.md` 的 `verified` 结论是否仍然成立。
> 分类：**A** = 与上游明确不一致；**B** = 上游已有、我方缺失；**C** = 计划 / status / 注释已声明的有意简化。严重度 P0/P1/P2 按用户可见影响。

---

## 0. 总结

修复工作本身是实打实的：旧审计的绝大多数**主症状**已消失——默认字号/字体族、默认显示开关、主题色表（4 套 431 色值与参考快照 0 差异）、view line 坐标、indent guide 数据源、选区活动端光标、撤销分组主路径、代理对、移动后 reveal、平台键位表、KeyChord、when 解析子集、列选命令、触摸滚动、pointerdown 立即定位、minimap 重绘、拖选边缘滚动、`scrollBy` 之外的大部分滚动行为、查找/补全/选择器/Code Action/Rename/Hover/SignatureHelp/InlayHint/CodeLens 的主流程，都已经按上游重做或补齐。

但仍不能认为"已抹平"。当前仍可列出约 90 项差异，其中不少是**旧条目只修了主场景**（例如 `gaps.md` 中标 `verified` 的 78 条里，约 40 条仍有明确残余），也出现了修复过程中引入的**新回归**。最值得先看的：

1. **[P0][A][新回归] 括号着色第 4–6 层变成全透明**：`bracketPalette` 不滤透明色，嵌套 4 层以上的括号直接"消失"（§1 C1）。
2. **[P0][A] 自动闭合引号缺少 word 字符/未配对保护**：`don` 后输入 `'` 得到 `don''`（§3 E1）。
3. **[P1][C] 内置 `vs` / `vs-dark` 的 token 颜色实际取 VS Code `light_vs` / `dark_vs`，不是 Monaco 0.57 standalone `themes.ts` 的规则**：这是计划里明确写过的选型，但相对"Monaco 0.57 默认外观"仍是可见差异（§1 C2）。
4. **[P1][A] 语义 token 额外画下划线、忽略 modifiers/字体样式**（§1 C3）。
5. **[P1][A] Suggest/Hover/菜单没有按组件读主题键；选中项前景色用错**（§1 C4）。
6. **[P1][A] 大量标为 `implemented` 的选项只是存值或窄化实现**：如 `scrollbar.*` 子选项、`bracketPairGuides`、`minimap/wrap` 子项；`options_matrix.md` 的"implemented"多数只由默认值/值域测试背书（§8 O5）。
7. **[P1][B] standalone facade 与 widget/controller 基本不连通**：全局命令、`addKeybindingRule(s)`、`setModelLanguage`、markers 不会自动作用到普通 `SemiCodeEditor`；Model/Editor 命令式 API 与细粒度事件大量缺失（§8 O1–O3）。
8. **[P1][A] 键位仍有硬编码 `(ctrl || meta)` 入口**，绕过解析器且 `extraKeybindings` 同权重无法覆盖默认；`Escape` 取消选区/移除额外光标、折叠整族命令、浮层类 when 上下文都缺（§4 K1–K6）。
9. **[P1][A] 输入细节**：Up/Down 有选区时基点错、折行 End 落点错、`autoClosingDelete/Overtype` 的 `auto` 当 `always`、连续编辑命令缺末尾 undo stop、不按 grapheme cluster 移动（§3 E2–E9）。
10. **[P1][A] 几何与浮层**：点击定位仍按固定 charWidth（CJK/emoji 偏列）、折行断点/宽度算法简化、minimap 长文档只画开头、sticky scroll 被 `IgnorePointer` 包住导致点击无效、suggest 只做前缀过滤、hover Markdown 只支持行内格式、签名帮助不可交互、重命名固定在顶部、编辑器失焦不关闭浮层（§2、§5、§6）。

需要先纠正的文档口径：

- `gaps.md` 全绿不代表语义等价；至少 §7 表中的条目应降为"部分完成"。
- `options_matrix.md` 中 `scrollbar`、`bracketPairGuides`、`minimap`、`stickyScroll`、`lineNumbers`、`rulers`、`find`、`suggest`、`inlayHints`、`quickSuggestions` 等标 `implemented` 与代码消费情况不符。
- `docs/monaco_editor_api.md` 称 `SemiCodeView` 支持 minimap，实际构造参数没有；文档计数"58 implemented / 122 explicit"与 registry 实际（187 spec / 62 implemented / 125 explicit）不一致。（以上为 **2026-12-16 复核快照**；当前注册表 189 spec = 180 editor 82/17/81 + 7 model 4/1/2 + 2 standalone 1/1/0 = 87/19/83，见 `options_matrix.md`。）
- 计划里"P0 剩余 0"的结论已被本次两个 P0 推翻。

---

## 1. 主题与颜色

**C1 [P0][A] 括号层级 ≥4 的括号变透明（新回归）**
- `SemiCodeTheme.bracketPalette` 原样返回 `editorBracketHighlight.foreground1..6`（`editor_view/semi_code_view.dart:750-759`），内置四套主题的第 4–6 色是 `0x00000000`（`editor_view/upstream_theme_colors.dart:89-91` 等）。
- 绘制按 `palette[bracketIndex % palette.length]` 取色（`editor_view/bracket_pair_colorizer.dart:253-255`），第 4、5、6 层取到全透明；上游先过滤透明色再循环前 3 色（VS Code `common/model/bracketPairsTextModelPart/colorizedBracketPairsDecorationProvider.ts:119-123`）。
- 影响所有主题、所有语言；未声明。修复只需在 `bracketPalette` 滤掉 alpha=0 的项或回退三色调色板。

**C2 [P1][C] 内置 vs/vs-dark 的 token 主题与 Monaco 0.57 standalone 不同（计划已声明）**
- 我方 `vs` / `vs-dark` 用 VS Code `light_vs` / `dark_vs` 的 TextMate 主题（`editor_view/monaco_builtin_themes.dart:74-88`、`upstream_textmate_themes.dart`），计划 §M1 明确写了该选型。
- Monaco 0.57 standalone 的 `vs`/`vs_dark` 是另一套短 token 规则（`src/vs/editor/standalone/common/themes.ts:14-104, 110-...`）。可量化差异举例：
  - 暗色注释：我方 `#6A9955`，Monaco `#608B4E`；
  - 暗色 `variable`：我方无通用规则（回退 `#D4D4D4`），Monaco `#74B0DF`；
  - 亮色 `constant.language`：我方 `#0000FF`，Monaco `constant` 为 `#dd0000`；
  - Monaco 的 `type`（亮 `#008080` / 暗 `#3DC9B0`）、`tag`、`attribute.name` 等短规则与 TextMate scope 主题覆盖范围不同；`light_vs`/`dark_vs` 基础版也没有通用 `entity.name.function`/`entity.name.type` 规则。
- 既然以 Monaco 0.57 standalone 行为为默认基准，这一条至少要标成**明显且默认可见的偏离**（当前 status 的例外清单没写），或补一个可切换的"Monaco 0.57 内置主题"。

**C3 [P1][A] 语义 token 双重绘制，且忽略 tokenModifiers / fontStyle**
- `_decorations` 给每个语义 token 额外加 `EditorDecoration.underline`（`semi_code_editor.dart:1117-1131`），同时文本 span 已改前景色（`:3944-3963`）；上游只通过 token metadata 改前景与字体样式（`common/services/semanticTokensProviderStyling.ts:61-84`）。
- `_semanticTokenColor` 只按 tokenType 精确查表（`:4006-4009`），`SemanticToken.tokenModifiers` 未参与匹配；`type.modifier`、通配、bold/italic 都不支持。

**C4 [P1][A] 浮层主题键没有按组件区分；Suggest 选中项前景色错误**
- 浮层统一读 `editorWidget.background` + `foreground@20%` 边框（`semi_code_editor.dart:384-395` 及各浮层），未读 `editorSuggestWidget.*` / `editorHoverWidget.*` / `editorWidget.border`。
- Suggest 选中行文字仍是 `fg`（`:5012`），亮色下是黑字叠 `#0060C0`；上游用 `editorSuggestWidget.selectedForeground`（亮色 `#ffffff`，VS Code `contrib/suggest/browser/suggestWidget.ts:43-47`）。`selectedBackground` / `highlightForeground` / `focusHighlightForeground` 均未读。
- 高对比度主题下边框应为实心 `#6FC3DF` / `#0F4A85`，当前是半透明灰。

**C5 [P1][A] 高对比度主题的查找匹配色错误**
- 查找装饰只读 `editor.findMatchBackground` / `editor.findMatchHighlightBackground`（`semi_code_editor.dart:1174-1182`）。
- `hc-black` / `hc-light` 这两个键为空，只有 `editor.findMatchBorder`（`upstream_theme_colors.dart:767-768, 1079-1080`）；当前回退成橙色填充，而上游 HC 用边框 `#F38518` / `#006BBD`。

**C6 [P2][A/B] `defineTheme` 语义损失**
- `defineTheme` 总经 `SemiCodeTheme.fromThemeColors` 生成 chrome，该工厂只映射约 9 个字段（`semi_code_view.dart:685-725`），自定义主题的 `scrollbarSlider.*` / `minimapSlider.*` 丢失，回退成 `fg@32%/62%` 和 `fg@10%`。
- `colors['editor.foreground']` 只改 chrome，不影响无 scope 命中文本的颜色（上游会把 `editor.foreground` 写进 token 主题默认规则，`standaloneThemeService.ts:141-154`）。
- API 无 `inherit`、无 `semanticHighlighting` 参数；传 `tokenTheme` 时整体替换而非在 base 规则上追加（`monaco_builtin_themes.dart:126-158`）。

**C7 [P2][A] CodeLens / placeholder / ghost title / 空白字符颜色仍由前景派生**
- CodeLens `fg@70%`（`semi_code_editor.dart:4085`）未用 `editorCodeLens.foreground`；placeholder `fg@40%`（`:5926`）未用 `editor.placeholder.foreground`；ghost text `fg@45%` 且强制 italic（`:4489`）未用 `editorGhostText.foreground`；空白字符继承正文 token 色，未用 `editorWhitespace.foreground`（`display_text.dart:99-136`）。gutter 折叠控件颜色也未用 `editorGutter.foldingControlForeground`。

**C8 [P2][A] Overview ruler 诊断颜色用错键**
- `_rulerMarkers` 用 `editorError.foreground` / `editorWarning.foreground` / `editorInfo.foreground`（`semi_code_editor.dart:1190-1212, 1238`），上游用 `editorOverviewRuler.errorForeground` / `warningForeground` / `infoForeground`（默认值不同，如亮色错误 `#E51400` vs `rgba(255,18,18,0.7)`）。

**C9 [P2][A/B/C] 括号着色算法的简化**
- 不区分字符串/注释（已声明 C，`bracket_pair_colorizer.dart:8-11`）；
- 未配对闭括号用当前深度取色（`:147-152`），未用 `editorBracketHighlight.unexpectedBracket.foreground`；
- `independentColorPoolPerBracketType` 未参与算法，但选项在矩阵里标 `implemented`。

**C10 [P2][B] 431 色表实际消费很少；minimap 高亮未接**
- 四套主题非空色值 353/352/305/318 个，按字符串直接读主题表的键约 31 个 + 括号 6 个。未消费且已涉及功能的键包括 `editorSuggestWidget.*`、`editorHoverWidget.*`、`editorCodeLens.*`、`editorGhostText.foreground`、`editorGutter.*`、大部分 `editorOverviewRuler.*`、`editorLineNumber.dimmedForeground`、`minimap.selectionHighlight/errorHighlight/warningHighlight/findMatchHighlight` 等。

**C11 [P2][B] 无高对比度自动检测；`setTheme` 未知 id 抛异常**
- `MonacoThemes.of(Brightness)` 只返回 `vs` / `vs-dark`（`monaco_builtin_themes.dart:175-176`），无 `setAutoDetectHighContrast` 等价物（上游默认开启，`standaloneThemeService.ts:216, 362-380`）；`setTheme` 未知 id 应回退 `vs`。

**C12 [P2][A] Diff 编辑器主题是硬编码色**
- `diff/editor/diff_theme.dart:70-99` 固定亮/暗插入删除色，不随 `MonacoThemes` / 高对比度切换。

---

## 2. 字体、度量与布局几何

**L1 [P1][A] 点击/拖拽列映射仍按固定 charWidth**
- `_reportCaretAt` 用 `(contentX / metrics.charWidth).floor()` 再经 `rawIndexForVisualColumn` 换算（`monaco_editor_view.dart:1407-1420`），没有按实际 shaped 宽度或全角字符双列处理；CJK、emoji、比例字体下光标落列会偏。上游按 DOM/字形实测并按全角字符双 cell（VS Code `viewParts/viewLines/viewLine.ts:631-666`、`common/viewModel/monospaceLineBreaksComputer.ts:179-187`）。
- 与 `lib_text_metrics.dart:20-23` 注释"column mapping 走 row 的 TextPainter"不符。

**L2 [P1][A] `wordWrap` 断点与宽度算法不一致**
- `_segment` 用 UTF-16 `content.length` 计列（非可视列），只识别 ASCII 空格断点，不处理 tab 展开、全角/CJK 断点及默认 `wordWrapBreakAfter/BreakBeforeCharacters`（`view_model.dart:323-366`）。
- 折行宽度 `floor(width / charWidth)`（`semi_code_editor.dart:914-929`）未扣垂直滚动条宽与 2px 余量；上游见 `editorOptions.ts:3119-3126, 7032-7040`、`monospaceLineBreaksComputer.ts:179-201`。这两个 break 字符选项虽声明为例外，**默认断点行为本身仍不同**。

**L3 [P2][A] 空白字符颜色与折行 trailing/填充符**
- 空白字符作为普通字符替换进源码，继承 token 前景色，未用 `editorWhitespace.foreground`（`display_text.dart:99-136`、`editor_line.dart:245-253`）；`trailing` 模式在折行续行上只判断当前 segment（上游只在非续行时渲染，`viewLineRenderer.ts:497-500`）；tab 填充用 `·` 而非 NBSP（`:1113-1122`）。

**L4 [P2][A/B] Gutter 宽度与 `lineNumbers` 模式**
- `_gutterWidth` 恒按 `digits*maxDigitWidth + 26`，不随 `folding=false` 或 `showFoldingControls: never` 去掉 16px 折叠列（`semi_code_editor.dart:375-377, 5532-5550`；上游 `editorOptions.ts:3050-3058`）。
- `lineNumbers:false` 时 gutter 不渲染，但折叠控件与 sticky 文本仍按 gutter 宽度定位（`:880, 5624, 6040-6052`），位置错乱。
- `lineNumbers` 只支持 bool，不支持 `relative` / `interval` / renderFn（`editor_options.dart:399`）。

**L5 [P2][A] `bracketPairGuides` 未接线**
- 缩进参考线本身已对齐上游：每行 guide 数按 `ceil(indent / indentSize)`，列位为 `(level - 1) * indentSize + 1`，空白行继承上下内容行的层级，active 高亮覆盖光标整个缩进作用域，tab 按 tab stop 展开计数（`layers/indent_guides_layer.dart`；`indentGuides.ts:189-219`）。
- `bracketPairGuides` 只有存值，无行为；`options_registry.dart:52` 标 `implemented`。

**L6 [P2][A] 折叠控件显示时机/外观**
- `showFoldingControls: mouseover` 被当作 always（有 fold 就常显 `▾/▸` 文本），无悬停显隐，颜色 `fg@55%` 而非 `editorGutter.foldingControlForeground`（`semi_code_editor.dart:844-900`；VS Code `contrib/folding/browser/folding.css:8-50`）；`foldingHighlight` 未实现（已声明）；无内置 folding provider（已声明）。

**L7 [P1][A/C] Minimap 仍是轻量行条图，且长文档采样坐标错误**
- 声明 C 的部分：按模型行画条块、不渲染字符/语法色/折叠/折行、无 `maxColumn`/`scale`/`renderCharacters`（`editor_minimap.dart:1-6`、`:100-145`）。
- 未声明的 bug：采样 `line += step` 但坐标仍 `(line-1)*2` 并在 `y > height` 时 `break`（`:83-99`），文档超过约 `height` 行后只画最前一小段，滑块与内容高度对不上；点击用 `fraction*maxScrollTop` 而非居中到所点行，无滑块拖动，且走 `onTapDown` 延迟（`:43-53`；上游 `minimap.ts:1365-1489`）。

**L8 [P1][A/B] Sticky scroll 交互失效、数据模型未对齐**
- 仅缩进启发式、最多 5 行（`maxLineCount` 写死），`defaultModel` / `scrollWithEditor` 不生效；祖先行从模型行取，未排除折叠隐藏行（`semi_code_editor.dart:5338-5364`）。
- 整个 sticky 层外层包了 `IgnorePointer`（`:6040-6052`），内部写的点击跳转/hover 实际不可触发；无 `editorStickyScroll.border`/hover 背景。
- 默认开启、语法着色、行号已经接上（旧 G-2.12 的主项已修）。

**L9 [P2][A] 滚动条可见性与子选项；overview ruler 过简**
- 垂直/水平滚动条始终 `visible: true`（`monaco_editor_view.dart:2050, 2074`），没有上游默认 `auto` 的悬停显示/淡出；14/12 宽写死（`editor_scrollbar.dart`），`scrollbar.vertical/horizontal`、箭头、`useShadows`、`alwaysConsumeMouseWheel` 都未接。
- overview ruler 仍是滚动条轨道内 2px 标记条（`editor_scrollbar.dart:193-220`），无独立车道/边框/光标标记；路径未显示 `editorOverviewRuler.*` 色（另见 C8）。
- 注：`overviewRulerLanes` 默认 2 是 Monaco standalone 覆盖后的值，**不是**缺陷（勿按 VS Code 默认 3 误报）。

**L10 [P2][A] `renderLineHighlight: gutter/all` 缺 gutter 背景/边框**
- 只改活动行号文字颜色（`semi_code_editor.dart:5640-5655`、`editor_gutter.dart:187-200`），未画当前行在 gutter 内的背景/边框（VS Code `currentLineHighlight.css:14-27`）。默认 `line` 模式不受影响。

**L11 [P2][A] Block 光标是纯色块覆盖，不是反色字形**
- 自绘实心块盖住字符（`monaco_editor_view.dart:2325-2333`）；上游 block cursor 包含字符文本、反色背景与前景（`viewCursors.ts:411`、`viewCursor.ts:260-265`）。`cursorStyle` 标 `implemented` 只覆盖了窄化实现。

**L12 [P2][B] Glyph margin 无交互**
- `EditorGlyphMargin` 只有 CustomPaint（`editor_glyph_margin.dart:54-86`），无点击/悬停/命中测试；marker 是自绘圆点。默认 `glyphMargin:false`，影响面小。

**L13 [P2][A] Rulers 仅 `List<int>`，且层叠可能压文字**
- 上游 `rulers` 支持 `{column, color}`（`editorOptions.ts:4108`），我方只 `List<int>`（`editor_options.dart:438`）；本报告未实机确认 z-order（`semi_code_editor.dart:5875-5905`）。

**L14 [P2][C] 仍是固定行高架构**
- 无 view zone / 装饰自定义行高；折叠靠 ViewModel 删行，不改变行高；CodeLens 走顶部 22px padding 而非按行 view zone（`editor_line_metrics.dart:158-160`、`semi_code_editor.dart:5611-5618`）。`allowVariableLineHeights` 与 status 已声明。

---

## 3. 输入与编辑行为

**E1 [P0][A] 自动闭合引号缺少 word 字符 / 未配对保护**
- 上游 `languageDefined` 下，`'`/`"` 紧跟 word 字符时不自动闭合；非 `always` 时还要做"光标后存在未匹配右括号"的平衡检查（`common/cursor/cursorTypeEditOperations.ts:278-310`）。
- 我方 `_allowsAutoClose` 只判 never / beforeWhitespace（`text_input_bridge.dart:411-423`），在 `don` 后输入 `'` 会得到 `don''`，继续输入 `t` 留下多余引号。

**E2 [P1][A] 自动配对删除/覆盖把 `auto` 当 `always`**
- 相邻 `open+close` 且模式非 never 就整对删除，不检查是否由编辑器自动插入，也忽略 `autoClosingDelete`；跳过已有右括号同理（`monaco_editor_controller.dart:1579-1611`、`text_input_bridge.dart:350-362`；上游 `cursorDeleteOperations.ts:75-148`）。`autoClosingDelete` 本身列为选项例外，但默认行为差异仍存在。

**E3 [P2][A] `autoSurround` 规则不完整**
- 用 `autoClosingPairs` 代替语言 `surroundingPairs`，缺"选区全空白"和"引号覆盖引号"的拒绝（`monaco_editor_controller.dart:596-600, 1567-1577`；上游 `cursorTypeEditOperations.ts:430-487, 1103-1116`）。

**E4 [P1][A] 非扩展 Up/Down 在有选区时基点错误**
- 上游 Up 从 selection start、Down 从 selection end 折叠后再移动（`cursorMoveOperations.ts:210-216, 248-254`）；我方始终从活动端出发（`cursor_collection.dart:122-145`），前向选区上下移动会跨过整段。

**E5 [P1][A] 折行后 `cursorEnd` 落点错误**
- 上游 `cursorEnd` 在非最后折行段先到可视行末，第二次才到模型行末（`cursorLineEnd` 才是模型行末，`cursorMoveCommands.ts:86-120`）；我方两者共用 `lineEnd`，总是模型行末（`monaco_editor_controller.dart:754-757, 1097-1110`）。

**E6 [P2][A] 词移动跨行与多光标 WordStartFast**
- 行首 `wordLeft` 直接落到上一行行末，上游继续找上一行前一个词起始；上游多光标时禁用 WordStartFast，我方始终启用（`cursor_movement.dart:79, 136, 333-346`；`cursorWordOperations.ts:211-237`）。

**E7 [P1][A] 自动缩进/语言缩进规则不完整**
- `autoIndent:full` 下输入 `}` 应按 `indentationRules.decreaseIndentPattern` 反缩进，我方只在 Enter 时读 `increaseIndentPattern`，`decreaseIndentPattern` 未使用（`monaco_editor_controller.dart:1946-2001`；`autoIndent.ts:360-420`）。
- `OnEnterAction.indentOutdent` 被当作 indent，`OnEnterRule` 缺 previousLineText/appendText/removeText（`enterAction.ts:1-70`）；空格行 Tab 仍用启发式 `_goodIndentForLine`，不用语言配置（`monaco_editor_controller.dart:1717-1745, 1897-1914`）。status 写"编辑行为 已支持"过度。

**E8 [P1][A] 多数编辑命令结束后缺 undo stop**
- `_applyUserEditPlans` 只在开始前按命令类型 push，结束时不 push（`monaco_editor_controller.dart:3195-3254, 3305-3310`）；连续两次 Paste、连续 deleteLines、连续注释切换会合并成一个 undo 元素。上游这些 action 前后都 `pushUndoStop`（`linesOperations.ts:560-563`、`cursorTypeEditOperations.ts:709-730, 796-815`）。

**E9 [P1][A] 移动/删除只按 code point，不按 grapheme cluster**
- `nextCharLength`/`prevCharLength` 只合并代理对（`textbuffer/strings.dart:29-54`），组合音标、ZWJ emoji、肤色修饰符会被移动/退格拆开；上游用 GraphemeIterator（`src/vs/base/common/strings.ts:644-651`）。`strings.dart:30-33` 注释声称 M4 已处理 grapheme，与代码不符。

**E10 [P2][A] 多光标 overtype 缺失；overtype 与自动闭合顺序相反**
- overtype 调整只基于主选区/平台文本（`text_input_bridge.dart:208-221, 252-290`），多光标下其余光标只是插入；`_adjustOvertype` 先于 `_autoClose`，输入 `(` 会覆盖后面的 `)`，上游自动闭合 open-char 优先（`cursorTypeEditOperations.ts:557-567`、`cursorTypeOperations.ts:165-197`）。

**E11 [P2][A] `emptySelectionClipboard:false` 时仍整行复制/剪切**
- `_clipboardPayload` 不检查该选项（`monaco_editor_controller.dart:1185-1229`）；上游在 copy/cut 入口为空选区且选项关闭时直接放弃（`contrib/clipboard/browser/clipboard.ts:225-231`）。options_matrix 标 `implemented`。

**E12 [P2][A] `detectIndentation` 算法简化**
- 只看前 500 行中的第一条缩进行，宽度 1..8 即采纳，遇 tab 判 false（`monaco_editor_controller.dart:293-323`）；上游扫描前 1 万行做 tab/space 投票与差值评分（`common/model/indentationGuesser.ts:105-211`）。混合缩进文件会得到不同 tabSize/insertSpaces。

**E13 [P2][A/B] 模型 API 与编辑校验不完整**
- `Document` 无 `setValue`、`isDirty`、`alternativeVersionId`、`setEOL`、BOM/encoding 暴露（`textbuffer/document.dart`）；`_applyMonacoTextEdits` 不经 range 校验/裁剪，provider 返回越界或拆分代理对的 range 会被直接换算（`monaco_editor_controller.dart:1676-1695`；上游 `textModel.ts:1077-1126, 1295-1300`）；外部 `model.applyEdits` 后只 clamp 不映射光标（`:709-728`）。

**E14 [P2][C/B] Snippet 只实现子集**
- choices `${1|a,b|}` 原样输出、mirrors 不同步、transforms/环境变量不支持（`language/snippet.dart:3-9, 65-104`、`snippet_session.dart:1-6`）；没有 `editor.action.insertSnippet` 命令（`monaco_editor_controller.dart:734-1074`）。status 未写这些限制。

**E15 [P2][A] 多光标 IME / composition 边界**
- 多光标 composition 仍逐键写模型（status 已声明）；`applyTextInput` 多光标分支用主选区 `oldChanged` 匹配其它光标前文本，若第二光标前恰有相同字符串会替换前一字符（`monaco_editor_controller.dart:549-575`）；单光标 composition 结束分支在 `_autoClose` 前 return，提交文本末尾为括号/引号时不自动闭合（`text_input_bridge.dart:187-205`）。

**E16 [低置信/需实机]**
- IME 候选窗：输入桥只 `TextInput.attach` + `setEditingState`，未 `setCaretRect`/`setComposingRect`、`updateFloatingCursor` 为空（`text_input_bridge.dart:67-82, 460-465`）；preedit overlay 按固定 charWidth 定位且未计折行段偏移（`semi_code_editor.dart:5486-5518`），候选窗可能不跟随光标。
- 列选按 model 列、鼠标列选用像素外的 model 列（见 M2）；列记忆在输入后不清；cursorUndo 不恢复滚动。

---

## 4. 键位、命令与上下文

**K1 [P1][B] Escape 取消选区 / 移除额外光标命令缺失**
- 无 `cancelSelection`、`removeSecondaryCursors` 命令与键位；Escape 只处理浮层（`semi_code_editor.dart:3544-3893`）。上游 `coreCommands.ts:1778-1812`。用户按 Escape 无法收起普通选区/次要光标。

**K2 [P1][B] 查找/补全/重命名/快速修复等命令 ID 未注册**
- `editor.action.rename`、`editor.action.quickFix`、`editor.action.gotoLine`、`actions.find`、`actions.findWithSelection`、`editor.action.startFindReplaceAction`、`editor.action.nextMatchFindAction`、`closeFindWidget`、`editor.action.replaceAll`、`editor.action.selectAllMatches`、`acceptSelectedSuggestion`、`hideSuggestWidget`、`editor.action.triggerSuggest`、`editor.action.triggerParameterHints`、`editor.action.showHover` 等均不在 controller 命令表；UI 由 widget 直接调方法（`monaco_editor_controller.dart:734-1085`）。`controller.executeCommand(id)` 与宿主键位绑定无法触发它们。

**K3 [P1][A] 大量快捷键硬编码在 `SemiCodeEditor`，绕过解析器且跨平台双绑**
- `_handlePreviewKeyEvent` 用 `(ctrl || meta)`（`semi_code_editor.dart:3668-3746`）：符号 `Ctrl/⌘+Shift+O`、工作区符号 `Ctrl/⌘+T`、代码操作 `Ctrl/⌘+.`、签名 `Ctrl/⌘+Shift+Space`、补全 `Ctrl/⌘+Space`，且先于 `MonacoEditorView` 的键位解析（`monaco_editor_view.dart:803-831`）。
- 后果：mac 上 `Ctrl+T` 被夺走（上游是 transposeLetters，参考 `keybindings.json`）、`Ctrl+Shift+O` 多绑；Windows 上 `Meta+*` 被吞；宿主 `extraKeybindings` 无法覆盖这些内置键。F2 / `Ctrl+.` 入口也没检查只读。

**K4 [P1][A] `extraKeybindings` 无法覆盖默认键位；`Monaco.addKeybindingRule(s)` 是空操作**
- 默认与宿主规则同权重 0、按插入顺序，默认在前（`keybinding.dart:137-142`；`monaco_editor_view.dart:446-450`），同 chord 永远先命中默认；上游动态规则权重 1000，必定覆盖默认（`standaloneServices.ts:431-448`）。
- `Monaco.addKeybindingRule(s)` 只写 `_keybindingRules`，无编辑器消费（`standalone/monaco.dart:390-399`）。

**K5 [P1][B] 格式化无默认键位**
- `editor.action.formatDocument` / `formatSelection` 只在提供 service 时注册（`monaco_editor_controller.dart:1019-1030`），键位表没有 `Shift+Alt+F` / `Ctrl+K Ctrl+F`（mac `Cmd+K Cmd+F`；上游 `formatActions.ts:218`）。

**K6 [P1][B] 浮层类 `when` 上下文键从不注入**
- `_keyContext` 只有 13 个键（`monaco_editor_view.dart:894-912`）；全仓没有 `findWidgetVisible`、`suggestWidgetVisible`、`inSnippetMode`、`parameterHintsVisible`、`editorHoverFocused`、`renameInputVisible`、`inlineSuggestionVisible`、`findInputFocussed`、`accessibilityModeEnabled`。宿主按 Monaco 文档写 `when: 'findWidgetVisible'` 永远 false。

**K7 [P2][A/B] 键位 API 表达力/生命周期**
- `EditorKey` 仅 37 个值，缺 F1/F2/F4/F5/F12、Space、Period/Comma、数字、Insert、多数字母（`keybinding.dart:18-56`）；只支持两段 chord；`addKeybindingRule(s)` 返回 `void` 而非上游 `IDisposable`（`standalone/monaco.dart:390-395`）。

**K8 [P2][A] Chord 状态无超时/失焦清理，非法第二键落入普通快捷键**
- `_pendingChord` 无 5s 超时、无失焦清空；第二键不匹配时先清空再 `resolve(chord)`，会执行该键单独绑定的命令，而 Monaco 离开 chord 并吞掉该键（`monaco_editor_view.dart:486, 812-826`；`abstractKeybindingService.ts:176-188, 345-351`）。

**K9 [P2][B] 具体默认键位缺项**
- 三平台均缺 `Shift+Backspace → deleteLeft`；mac 缺 `Ctrl+D → deleteRight`、`Ctrl+B/F/P/N`、`Ctrl+O → lineBreakInsert`、旧 `Ctrl+Shift+Left/Right → smartSelect`；mac `scrollLineUp/Down` 绑成 `Ctrl+Up/Down`（上游 `Ctrl+PageUp/PageDown`）；`Shift+Alt+I → insertCursorAtEndOfEachLineSelected` 未绑（`default_keybindings.dart:152-160, 231-237, 394-412`；`monaco_editor_controller.dart:1001`）。

**K10 [P2][A] 默认规则的 `when`/权重与上游不符**
- 三平台 85/74/70 条规则中仅 26/26/20 条带任何 `when`；重叠组合中 mac 51 / win 39 / linux 41 对缺上游条件，主要是 `textInputFocus`、`!editorReadonly`、`!accessibilityModeEnabled`；权重为 0（上游贡献命令多为 100）。

**K11 [P2][C] 建议列表 Tab 与 `tabCompletion` 默认值相反（已声明）**
- 默认 `tabCompletion: "off"`，但建议可见时 Tab 无条件提交（`semi_code_editor.dart:4819-4821`）。

**K12 [P2][C] `tabFocusMode` / `accessibilitySupport` 只存值**
- 无 `Ctrl+M`（mac `Ctrl+Shift+M`）`toggleTabFocusMode`；`editorTabMovesFocus` 恒 false；`accessibilityModeEnabled` 不注入（options_matrix 已列例外）。

**K13 [P2][C] 查找选项快捷键未实现**
- `Alt+C/R/W/P/L` 无绑定、无历史下拉；status 已写"选项快捷键未做"。

**K14 [低置信 / 需实机]**
- IME 组合期按键会走普通快捷键（`chordForKeyboardEvent` 不检查 composing，`flutter_keymap.dart:67-85`；上游把 composing 统一映射为 `KEY_IN_COMPOSITION`）。
- 用 `event.logicalKey` 而非物理键，AZERTY/Dvorak/AltGr 可能错配；小键盘 Enter/方向未映射；`Ctrl+Alt` 与 AltGr 未区分。
- 键位规模：mac 85 条 vs 参考快照 379 条（快照含 workbench/find/suggest 规则，仅作规模参考）。

---

## 5. 鼠标、滚动、触摸与焦点

**M1 [P1][A] 双击/三击后的拖选与 Shift 组合**
- 双击后拖动应为 `WordSelectDrag`、三击后 `LineSelectDrag`（`viewController.ts:259-279`、`cursorMoveCommands.ts:255-262`）；我方 `onPanStart` 固定先 `_reportCaretAt(_pressPosition, extend:false)`，`onPanUpdate` 永远字符级扩展（`monaco_editor_view.dart:1775-1812, 1853-1876`）；Shift+双击/三击被忽略（`:1170-1184`）。行尾双击 `wordRangeAt` 在 `index >= length` 返回 null（`cursor_movement.dart:425-426`），上游会选中最后一个词。

**M2 [P1][A] Alt/列选鼠标语义**
- 我方 Alt+拖动一律列选（`monaco_editor_view.dart:1782-1798`）；上游默认 `multiCursorModifier=altKey` 时 Alt+拖是"扩展最后光标"，列选为 Shift+Alt+拖，`columnSelection:true` 时普通拖动才是列选（`viewController.ts:281-305`）。
- `_updateColumnSelection` 用 model 列而非像素 mouseColumn、按 model 行而非 view 行，折叠/折行/tab 下框选错位（`:1080-1099`；上游 `coreCommands.ts:461-471`）。

**M3 [P1][A] 修饰键平台语义：链接/定义、Mac Ctrl+点击、拖拽复制**
- 链接/定义固定 Ctrl 或 Meta（`:1713, 1071-1077`），未与 `multiCursorModifier` 互斥（`clickLinkGesture.ts:101-112`）；mac Ctrl+点击既触发定义又定位，而上游 Ctrl+点击应右键且不处理选区（`mouseHandler.ts:320-324`）。
- 内部拖放复制固定 Ctrl/Meta（`:1245`）；上游 mac 为 Alt、其他平台 Ctrl（`dnd.ts:19-26`）。

**M4 [P1][A] 失焦不关闭浮层**
- `_onFocusChanged` 只上报状态（`semi_code_editor.dart:933-937`），suggest / signatureHelp / inlineCompletion / rename / 右键菜单在失焦或点击外部时不隐藏（上游 `suggestController.ts:282` 等）。

**M5 [P2][A] Minimap 交互（渲染问题见 L7）**
- 点击走 `onTapDown`（有 tap deadline）、把 `fraction*maxScrollTop` 当 scrollTop（非"居中显示被点行"）、无 slider 拖动；`side/scale/renderCharacters/showSlider` 均忽略（`editor_minimap.dart:43-53`；上游 `minimap.ts:1365-1489`）。

**M6 [P2][A] 内部拖放反馈与启动条件**
- 无 drop 指示装饰/复制光标/修饰键状态；启动不检查 readOnly、`dragAndDrop`、`columnSelection`、点击次数（`monaco_editor_view.dart:1730-1745`；`mouseHandler.ts:450-471`）。ghost/边缘滚动已由 status 声明。

**M7 [P2][A] 外部 drop 忽略指针位置**
- `DragTarget<String>` 只接受字符串、忽略 `details.offset`，一律在当前位置插入（`semi_code_editor.dart:5668-5680`、`monaco_editor_controller.dart:1037-1040`）；上游按指针目标投放并给 drop 指示（`codeEditorWidget.ts:380-398`）。

**M8 [P2][A] 拖选自动滚动：轴与时钟**
- 两轴同时越界时两轴一起滚（`:722-735, 754-760`），上游只启动一个轴（`mouseHandler.ts:426-432`）；ticker 固定按 16ms 计算、忽略 elapsed（`:748-770`），高刷新率下速度翻倍（`dragScrolling.ts:90-95, 128-130`）。

**M9 [P2][A] 鼠标中键被当左键**
- 内容区只特判右键（`:1705-1745`）；上游默认 `scrollOnMiddleClick=false` 时中键是列选（`viewController.ts:218-231`、`editorOptions.ts:6813-6816`）。

**M10 [P2][A] 链接 hover 激活与修饰键无关**
- 所有链接常驻 `editorLink.activeForeground`、悬停即高亮（`semi_code_editor.dart:1143-1157, 5082-5103`）；上游仅触发修饰键按下时激活（`links.ts:182-190, 290-295`）。

**M11 [P2][A] `scrollBy` 步长仍是空操作**
- `_handlePointerSignal` 传 `stepX/stepY`（`monaco_editor_view.dart:1475-1476`），但 `applyWheelScroll` 的 `stepX_/stepY_` 从不使用（`editor_scroll_state.dart:208-224`）。旧 G-5.8 该项并未真正修复。

**M12 [P2][A] 行号栏缺多光标修饰键**
- 只认 Shift 扩展（`editor_gutter.dart:95-123`）；上游 `startedOnLineNumbers` 分支下 multiCursor 修饰键可加光标/扩展最后光标（`viewController.ts:232-243`）。

**M13 [P2/C] 触摸/笔**
- 触摸拖动滚动、tap 定位已修；长按选词/选区手柄未实现（status 已声明）；pen 实际按鼠标选择（status 写"pen 选字未实现"已过时）。

**M14 [低置信 / 需实机]**
- 触控板捏合走 Flutter `PointerPanZoom`，全仓未处理；上游浏览器可转 ctrl+wheel。
- 滚轮 delta 未按上游 `/40*50` 归一化，滚动量/触控板灵敏度可能系统性不同。
- Ctrl+滚轮缩放物理滚轮用 `|dy|>=80` 分档，不同平台每格 delta 不同，可能"滚 4 格才缩放 1 级"。
- 120Hz 下拖选自动滚动速度翻倍（代码事实明确，建议实机确认）。

---

## 6. 浮层与语言 UI

**U1 [P1][A] Find 选项与交互缺口**
- 无 Preserve Case 按钮/Alt+P；`find.addExtraSpaceOnTop` 被忽略（恒预留 40/80）；`autoFindInSelection`、`closeOnResult`、`globalFindClipboard`、`cursorMoveOnType` 缺失；历史仅内存 20 条且用按钮循环，无下拉/输入内历史（`editor_options.dart:106-137`、`semi_code_editor.dart:1299-1425, 2319-2477, 5604, 6031`；上游 `findWidget.ts:415-416, 1173`、`findController.ts:275-276, 496, 729`）。

**U2 [P1][A+B] Suggest 过滤是前缀匹配，不是 fuzzy**
- 只对 `label`/`filterText` 做 `startsWith`，无语义评分、无匹配字符高亮（`semi_code_editor.dart:4567-4621, 4909-5048`；上游 `completionModel.ts:140, 203, 219`）。`suggest.showStatusBar`、`suggest.preview` 等子字段存在未消费，无状态栏（`:188-223`）。

**U3 [P1][A+B] Hover 内容与定位**
- Markdown 仅支持行内 code / bold / italic / 换行，不渲染代码块、列表、标题、图片，链接不可点；多 provider 的 `---` 分隔符原样显示；不显示诊断 marker；`hover.range` 未用；默认优先下方（上游 `hover.above` 默认 true）（`monaco_markdown.dart:1-70`、`semi_code_editor.dart:5148-5205`；`markdownHoverParticipant.ts:90`、`markerHoverParticipant.ts:64-135`、`hoverContribution.ts`）。翻转逻辑已存在（旧 G-6.13 主项已修）。

**U4 [P1][A] Rename UI 简化**
- 输入框固定屏幕顶部居中，不锚定到重命名位置；无 Shift+Enter 预览、无 accept/reject 按钮、无 diff 预览，仅"将修改 N 处"；不响应 `editor.rename.enablePreview`（`semi_code_editor.dart:1996-2095, 5979`；`renameWidget.ts:109, 177-202`）。

**U5 [P1][A+B] Quick Pick 过滤/尺寸**
- 符号与工作区符号仅大小写不敏感 `contains`，非 fuzzy，无匹配高亮/图标；工作区结果无文件名/行列描述；picker 固定宽 360（上游 quick input 默认 600）；无 back/多选（`semi_code_editor.dart:2790-2940, 3013-3200`；`quickInputList.ts:905, 1468`、`quickInput.css:8`）。

**U6 [P1][A] 只读提示不可见**
- `readOnlyMessage` 只作 Semantics hint（`semi_code_editor.dart:5596-5598`）；上游在尝试编辑时于光标处显示消息（`readOnlyMessage/browser/contribution.ts:29-36`）。

**U7 [P1][A] InlayHint 模型/选项不全**
- `MonacoInlayHint` 只有 label/kind/padding，无 tooltip、label parts、command、textEdits；无 `resolveInlayHint`；`inlayHints.maximumLength/fontSize/fontFamily` 与 `onUnlessPressed/offUnlessPressed`/范围配置未接；`padding=false` 无法关闭自带 padding（`editor_inlay_hint.dart:10-31`、`language/inlay_hint.dart`、`semi_code_editor.dart:4130-4200`；`languages.ts:2507-2525`、`inlayHintsController.ts:184-200, 749-767`）。折行续行不注入为已声明。

**U8 [P1][A] 右键菜单仍是固定项**
- 键位标签硬编码 Ctrl（macOS 也显示 Ctrl）；固定 6–8 项，无 Peek 子菜单、Command Palette/Format 等贡献项；分隔线硬编码 `i==2/5`，可选菜单项不足时位置错乱；无 menu/menuitem ARIA（`semi_code_editor.dart:1666-1720, 1791-1830`；`contextmenu.ts:72-76, 145-198`）。

**U9 [P1][B] SignatureHelp 不可交互**
- 整块 `IgnorePointer`，长文档不能滚动/选字、不能点重载；固定行上方 44px 且只 clamp 到 0，未做上下翻转；当前参数只加粗，未用 `editorHoverWidget.highlightForeground`（`semi_code_editor.dart:3437-3535`；`parameterHints.ts:79-85, 117-140`、`parameterHintsWidget.ts:214-241`）。

**U10 [P1][A+B] InlineCompletion 只取第一项，ghost text 不参与布局**
- 无多候选循环/Toolbar；ghost 仅 `Text` 叠加，不参与折行/行高；隐藏后缀按单行 charWidth 矩形，跨行 range 不成立；无语法着色、多行排版（`semi_code_editor.dart:4260-4277, 4440-4490`；`ghostTextView.ts:303-339`）。`inlineSuggest.*` 选项是已声明例外，但渲染缺口未声明。

**U11 [P1][A+B] Diff UI 缺口**
- 只读 `SemiDiffEditor` 无 revert/接受操作、无 hunk 导航/折叠；`diffWordWrap`、`useInlineViewWhenSpaceIsLimited`、`originalEditable`、折叠未支持；`Monaco.createDiffEditor` 只收 `MonacoEditorOptions`，不接 diffEditor 选项（`semi_diff_editor.dart:295-330`、`editable_diff_editor.dart:332-420`、`standalone/monaco.dart:493-511`）。
- EditableDiff 顶部 hunk bar 自绘（非 Monaco UI）、行内采用箭头仍叠行尾、编辑态无 spacer（后两项已有部分声明）。

**U12 [P2][A] Code Action 分组展示**
- 分组标题直接用 kind 原串（`quickfix`），无本地化/图标；disabled 原因显示为 title 后的附加文本，而非替换标签；无 keybinding 标签（`semi_code_editor.dart:2545-2660`；`codeActionMenu.ts:26-36, 44-50, 72-78`）。

**U13 [P2][B] Go to Line 仅支持行号**
- 不支持 `line:column`、相对/负数/偏移语法，无占位与校验提示（`semi_code_editor.dart:2098-2215`；`gotoLineQuickAccess.ts:156-221`）。

**U14 [P2][B] 括号匹配 `near` 与 `always` 等价；overview ruler 无括号匹配标记**
- 只要非 never 就在光标处匹配（`semi_code_editor.dart:1076-1095`）；未绘制 `editorOverviewRuler.bracketMatchForeground`。

**U15 [P2][A] `quickSuggestions` 类型/默认语义**
- 实现为 bool，上游为 `{other, comments, strings}` 对象（默认 comments/strings 不触发）；当前注释/字符串内也会触发（`editor_options.dart:249, 378`、`semi_code_editor.dart:4506`）。options_matrix 标 `implemented`。

**U16 [P2] 浮层文案中英文混杂**
- 查找、重命名为中文，Code Action 空态为英文 `No code actions available`；若未做本地化，与 Monaco 0.57 standalone 默认英文 UI 不一致（需产品确认）。
- Find 栏预留高度固定 40/80 与实际控件高度可能有像素差（未实机）。

---

## 7. 选项体系、公开 API 与文档

**O1 [P1][B] standalone facade 与 widget/controller 基本不连通**
- `registerCommand` / `addCommand` 只遍历 `_editors`（经 `Monaco.createEditor` 创建），`SemiCodeEditor` 内部自建 controller（`standalone/monaco.dart:353`、`semi_code_editor.dart:401`）。
- `addKeybindingRule(s)` 只写入列表、无消费者（`standalone/monaco.dart:390`、`monaco_editor_view.dart:446`）。
- `setModelLanguage` 只改 `MonacoModel.languageId`，已建 controller 不同步（`:413`）；markers 需宿主显式传 `SemiCodeEditor(markers: ...)`（`semi_code_editor.dart:424`）。
- 以上都未列入显式例外；按 Monaco 心智使用 global API 会静默无效。

**O2 [P1][B] Editor 命令式 API 与细粒度事件缺失**
- controller 只暴露 `model/value/languageId/options/selections/undo/redo/applyTextInput/executeCommand/registerCommand/listener/dispose`（`monaco_editor_controller.dart:71`）。
- 对照 `monaco.d.ts` 的 `IStandaloneCodeEditor` 缺：`getValue/setValue`（只有 value）、`getSelection/setSelection`、`getModel/setModel`、`updateOptions/getOptions/getOption`、`trigger/addAction/getAction`、`changeDecorations/deltaDecorations/removeDecorations`、`revealLine/revealLineInCenter/revealPosition/revealRange`、`getVisibleRanges`、`saveViewState/restoreViewState`、`focus/hasTextFocus`、`addContentWidget/addOverlayWidget/removeWidget/layout`；事件只有一个聚合 `MonacoEditorChange`，无 `onDidChangeModelContent` / `onDidChangeCursorSelection` / `onDidFocusEditorText` 等。
- `MonacoEditorAPI` 只映射 create/createModel/createDiffEditor/defineTheme/setTheme/addCommand/registerCommand（`standalone/monaco.dart:228`）。

**O3 [P1][B] Model/URI API 不完整**
- `MonacoModel` 只有 `id/document/languageId/dispose`（`monaco.dart:87`）；`Document` 缺 `setValue`、`updateOptions`、`setEOL`、`isDirty`、`getAlternativeVersionId`、`getLinesContent`、`getAllDecorations`、`getLineDecorations`、`saveViewState/restoreViewState`；无 `Uri`，`createModel` 强制 id，`getModel` 不规范化（`:404, 410`）。
- 无局部 `updateOptions`（controller 只有整体 `options` setter，`monaco_editor_controller.dart:276`）；`MonacoModelService.dispose()` 不调用 `model.dispose()`（`monaco.dart:113`）。

**O4 [P1][A] `controller.value =` 与上游 `setValue` 语义不同**
- 用公共前后缀最小 diff、保留选区/装饰、写入 undo 栈（`monaco_editor_controller.dart:357`）；上游 `TextModel.setValue` 清空 undo/decorations 并重置 cursor（`textModel.ts:514-548`）。如果刻意偏离，应列入显式例外。

**O5 [P1][A] 大量 `implemented` 选项只是窄化实现/仅存值**
- `options_registry.dart` 的 62 个 `implemented` 中：`lineNumbers` 仅 bool、`rulers` 仅 `List<int>`、`scrollbar` 仅 `showScrollbars` 映射、`minimap`/`stickyScroll` 仅 `enabled`、`bracketPairGuides` 仅 `indentation`、`quickSuggestions` 仅 bool、`find`/`suggest`/`inlayHints` 仅覆盖少数子字段（`editor_options.dart:399, 438, 781, 816, 823, 850`）。
- `scrollbar`、`bracketPairGuides` 字段在 `lib/` 中 0 处消费；矩阵的"implemented"依据多为 `options_registry_test`（默认值/值域），并不代表行为对拍（见 `docs/monaco_parity/options_matrix.md`）。
- `SemiCodeView` 的 `bracketPairColorization: false`（`semi_code_view.dart:65`）与 Monaco 默认 true 不同；该 widget 也无 minimap/glyphMargin/renderWhitespace 参数。

**O6 [P2][B] 语言注册 API 不完整**
- 语言能力通过服务实例 `LanguageFeatureRegistry.register`（`language/language_features.dart:64`、`completion.dart:85`），宿主需自行把服务传给每个 editor；无 `monaco.languages` 全局注册语义。
- 上游 27 类 provider 中，Declaration/TypeDefinition/Implementation/DocumentHighlight/SelectionRange/LinkedEditing/OnTypeFormatting/TokensProvider 等无对应服务（`docs/monaco_parity/providers.md` vs barrel）；折叠 provider 为已声明例外。

**O7 [P2][A] 值域校验与参考元数据仍有错**
- `fontSize:0` 上游回退默认字号（`editorOptions.ts:2154-2160`），我方 clamp 到 6（`editor_options.dart:307`）；`cursorWidth` 无 clamp；`fastScrollSensitivity<=0` 上游回退 5、`mouseWheelScrollSensitivity==0` 回退 1（`editorOptions.ts:6487, 6609`）；`foldingMaximumRegions` 未 clamp（上游 10..65000）；`padding` 无 1000 上限；`quickSuggestionsDelay` 未 clamp。
- `reference/options.json` 与 registry 中 `cursorWidth.max=50`、`foldingMaximumRegions.min=0`、`readOnlyMessage.type=string?` 与上游（0.57 `editorOptions.js`、类型 `IMarkdownString`）不符，所以"默认值 0 diff"不能证明值域/类型一致。

**O8 [P2][A] 运行时通过 controller 更新 options 的刷新路径不全**
- `controller.options = ...` 触发的监听只重测 metrics/包装/括号（`semi_code_editor.dart:967`）；`domReadOnly` 从 false 改 true 后输入桥仍附着（bridge 只监听 readOnly，`text_input_bridge.dart:119-123`）；`folding` 改 false 不会立刻清折叠；只有 `didUpdateWidget` 会重建输入桥/同步折叠。

**O9 [P2][A] 只读提示与 aria 语义**
- `readOnlyMessage` 是 `String?` 且只作 Semantics hint；`ariaLabel` 默认 `'Editor content'` 时被替换成 `'N lines of language'`（`semi_code_editor.dart:5591`），上游默认语义就是 Editor content；`ariaRequired` 未接。

**O10 [P2][A] 文档/声明漂移**
- `docs/monaco_editor_api.md` 称 `SemiCodeView` 支持 minimap（实际无，`semi_code_view.dart:50`）；计数"58 implemented / 122 explicit"与 registry 实际（187 spec / 62 implemented / 125 explicit；多出的 7 个是模型/派生 key）不一致，`gaps.md`/`status.md` 沿用旧口径。（以上为 **2026-12-16 复核快照**；当前注册表 189 spec：87 implemented / 19 partial / 83 explicitException，文档计数已于 2026-12-23 同步。）
- `gaps.md` 78 条全 `verified` 偏乐观（见 §8）；`status.md` 若写"编辑行为 已支持 … snippet/列选/pen"也过度。
- 旧审计 `docs/monaco_upstream_appearance_behavior_diff.md` 仍保留修复前结论，读者容易误读为现状。

**O11 [P2][B] API 形状差异**
- `MonacoCommandDescriptor` 用 `handler` 而非 `run`（`monaco.dart:61`）；`registerCommand`/`addKeybindingRule(s)` 返回 void 而非 `IDisposable`；`addEditorAction` 的订阅 dispose 只移除命令、不移除 keybinding；`onDidChangeMarkers` 载荷是 `MonacoModel?/null` 而非 `Uri[]`；`MarkerData` 缺 `tags`/`relatedInformation`；`defineTheme` 无 `inherit`。

**O12 [P2][C] 显式不支持项**
- `Monaco.createWebWorker`、`colorizeElement` 抛 `UnsupportedError`（`standalone/monaco.dart:538-546`），已在计划 §8 声明。

---

## 8. `gaps.md` 的 `verified` 复核

以下旧条目**主症状已修但仍有明确残余**，不应继续算作完全 `verified`（按 ID）：

- 主题：`G-1.4`（语义 token 下划线/修饰符、HC 查找色、CodeLens 色）、`G-1.5`（组件级主题键/选中前景）、`G-1.6`（defineTheme 丢滚动条/minimap 色）、`G-1.8`（defineTheme 语义缺口）。
- 几何：`G-2.6`（空白字符颜色/trailing/tab 填充）、`G-2.7`（gutter 宽度随 folding/lineNumbers 模式）、`G-2.10`（滚动条 auto/子选项、overview ruler 光标标记）、`G-2.11`（minimap 字符/交互/长文档）、`G-2.12`（sticky scroll 点击/模型/选项）、`G-2.13`（wrap 断点/宽度算法）、`G-2.14`（view zone/可变行高，已声明 C）。
- 输入：`G-3.2`（Up/Down 基点、折行 End）、`G-3.3`（命令末尾 undo stop）、`G-3.7`（auto pair delete 的 auto）、`G-3.8`（emptySelectionClipboard=false）、`G-3.9`（word 字符保护、autoIndent 反缩进/enter rules）、`G-3.11`（空行 Tab 语言规则）、`G-3.12`（多光标 overtype）、`G-3.14`（多光标 composition）。
- 键位：`G-4.3`（折叠/查找/建议等命令与 F1/F5 等键位）、`G-4.4`（鼠标列选用像素列/view 行）、`G-4.5`（Alt/列选/双击拖选/平台修饰键）、`G-4.6`（浮层类 context key）。
- 鼠标：`G-5.1`（长按/手柄，已声明）、`G-5.6`（拖放指示/启动条件）、`G-5.8`（scrollBy 步长）、`G-5.9`（overview 光标标记）。
- 浮层：`G-6.1`/`G-6.2`（已声明 view zone 类限制）、`G-6.3`（addExtraSpaceOnTop 等 find 选项）、`G-6.4`（find 选项/历史）、`G-6.5`/`G-6.6`（suggest 选项/过滤）、`G-6.7`（fuzzy/描述）、`G-6.8`（rename UI/分组）、`G-6.9`（菜单固定项）、`G-6.10`（列表 Tab 逐项聚焦）、`G-6.11`（inline completion 多候选/布局）、`G-6.12`（diff 选项/UI）、`G-6.15`（unexpected bracket/independent pool/色块以外的取色器仍 C）。
- 选项/文档：`G-7.2`（implemented 过宽）、`G-7.3`（值域/参考元数据）、`G-7.4`（可见只读提示/aria）、`G-7.5`（新漂移）。

其余旧条目可认为主症状已修，例如 `G-1.2/1.3/1.7/1.9/1.10/1.11`、`G-2.1/2.3/2.4/2.5/2.8/2.9/2.15/2.16/2.17`、`G-3.1/3.4/3.5/3.6/3.10/3.13`、`G-4.1/4.2`、`G-5.2/5.3/5.5/5.7/5.10`、`G-6.13/6.14`、`G-7.1`。

---

## 9. 建议的修复顺序

1. **C1** 括号调色板滤透明色（改动极小，影响全语言）。
2. **E1** 自动闭合引号的 word 字符 / 未配对保护（会产生错误文本）。
3. **E4/E5/E2/E8/E9** 光标移动语义、auto 配对删除、命令末尾 undo stop、grapheme cluster。
4. **C3/C4/C5/C7/C8** 语义 token 下划线、浮层组件主题键与选中前景、HC 查找边框、派生色改读主题键；**C2** 需要产品决策：是否提供 Monaco 0.57 内置 token 主题。
5. **K3/K4/K1/K6/K2** 去硬编码快捷键、让宿主规则可覆盖、补 Escape/命令 ID/浮层 context key。
6. **O5/O1/O2/O3** 先纠正 `options_matrix` 的 `implemented` 口径，再补 facade 连通性与 Editor/Model API。
7. **L1/L2/L7/L8** 点击列映射、折行算法、minimap 长文档、sticky scroll 交互。
8. **U1–U11** 浮层细节（find 选项、suggest fuzzy、hover markdown、rename、signature help、inline completion、diff）。
9. 其余 P2 与已声明例外按需处理，并在 `status.md` / `gaps.md` 明确列为 C 类。

---

## 10. 方法、覆盖与未验证项

- 全部为静态源码对照；未跑实机、截图、golden。字体度量、DPI、IME 候选窗、闪烁/滚动节奏、拖拽自动滚动、触控板捏合、120Hz 刷新率、CJK/emoji 点击偏差都需要实机确认。
- 未运行 `flutter test`（本环境未执行；沙箱不能写 fvm cache）。默认值"0 diff"的结论依据 `docs/monaco_parity/reference/options.json` 与 `options_registry.dart` 的静态比对，未重新运行 `options_report.dart`。
- 未审计 `lib/src/monaco/diff` 的全部主题色/几何细节（仅抽查）；未逐行验证 Document/PieceTree 内部撤销/选区映射；未评分性能（每帧 caret ticker `setState` 整视图、滚动重建视图、内容变化即请求 suggest 等仍值得单独排查）。
- 未覆盖无障碍输出与屏幕阅读器行为；只确认了部分语义缺口。
- 上游对比以 VS Code 1.148 为主、Monaco 0.57 打包产物抽查；涉及 standalone 默认值以 `editor.api.js` 覆盖为准（`overviewRulerLanes=2`、`glyphMargin=false`、`wrappingIndent=none`、`autoIndent=advanced`）。
