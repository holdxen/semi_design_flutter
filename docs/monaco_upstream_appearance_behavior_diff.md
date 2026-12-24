# 我方 Monaco 编辑器与上游的外观 / 行为差异审计

> **历史 / 过期审计（2026-12-24 标注；审计日期 2026-12-16，修复前）**：本文是修复前基线审计，**不是当前状态**。文中“默认外观不一致”“系统性问题”等结论在后续 wave 修复后多数已不成立，行号与文件引用也停留在当时源码；请勿据此判断现状或直接按文施工。
> 当前状态 / 逐条残余以 `docs/monaco_parity/status.md`、`docs/monaco_parity/phase2_backlog.md`、`docs/monaco_upstream_remaining_diff.md` 为准；旧 78 条 gap registry（`docs/monaco_parity/gaps.md` / `tool/monaco_parity/gaps_report.py`）现为 36 verified / 42 partial / 0 open；独立审计 86 条为 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`PORTING_MONACO_MANIFEST.json` / `docs/porting_audit/monaco_summary.md`）。
> 紧接其后的“基线说明（2026-12-16 后续更新）”是 2026-12-16 当时的复核快照（当时记 34 verified / 44 partial），历史保留；之后 `gaps.md` 口径修正为 36 / 42。

> **基线说明（2026-12-16 后续更新）**：本文是修复前基线审计（审计日期 2026-12-16），其结论在大批修复后多数已不成立，**已被 `docs/monaco_upstream_remaining_diff.md`（当日剩余差异复核）取代**。文中 78 条发现的当前状态（34 条 verified、44 条按复核 §8 降为 partial）跟踪于 `docs/monaco_parity/gaps.md`；Phase 2 逐条差异与工作包见 `docs/monaco_parity/phase2_backlog.md`。请勿把本文结论当作现状。
>
> 审计日期：2026-12-16
> 我方实现：`lib/src/monaco/**`（入口 `lib/monaco_editor.dart`、`SemiCodeEditor`、`SemiCodeView`、`MonacoEditorController`）
> 上游基线：VS Code **1.148.0 @ `bfbf12b35b9`**（`$HOME/Documents/Code/Html/vscode`）与 Monaco Editor **0.57.0 @ `85549d05`**（`$HOME/Documents/Code/Html/monaco-editor`）。Monaco 0.57 的 editor 源码与 VS Code 同源；涉及默认值处已同时核对 `monaco-editor-core` 打包产物。
> 方法：对两边源码做静态对拍（主题、字体几何、输入编辑、键位命令、滚动鼠标、浮层 UI、选项默认值六个域并行），合并去重。**未做实机/截图验证**，排除性能与纯内部重构问题。
> 结论口径：**A** = 与上游明确不一致；**B** = 上游已有、我方缺失；**C** = 仓库文档或代码注释已声明的有意简化。P0/P1/P2 表示用户可见影响。

---

## 0. 总览

先说结论：

- **内核语义与上游对齐度较高**：文本模型/撤销栈、光标集合、命令与 `when` 基础、查找模型、diff 算法、TextMate 分词、行高解析规则、虚拟化窗口公式等都按上游源码移植，`vs` / `vs-dark` 的基础 chrome 色（背景、前景、选区、非活动选区、缩进参考线）也与 `standalone/common/themes.ts` 对得上。
- **外观层是“Flutter 重画的轻量实现”，不是 Monaco 视觉的逐像素还原**：光标、行号、当前行、缩进参考线、滚动条、minimap、sticky scroll、查找/补全/悬浮等要么缺主题键，要么用硬编码或前景色透明度推导；多数浮层尺寸、定位、交互是固定值近似。
- **默认外观开箱就不一致**：macOS 默认字号、minimap、glyph margin、括号着色、sticky scroll、空白字符显示等默认值都与 Monaco 0.57 / VS Code 1.148 相反或不同。
- **最严重的两项系统性问题**：① Monaco token 名被直接当作 TextMate scope，导致函数名/类型/数字等大面积错色或失色；② 折叠/折行后文本行使用 view line 坐标，而选区/光标/当前行/行号仍用 model line 坐标，叠加层整体错位。
- 仓库里 `docs/monaco_parity/status.md` 已声明不少“部分/轻量”项，但 `docs/monaco_editor_api.md` 声称“默认值与 Monaco 对齐”目前并不成立；多光标、undo、列选择等还有“文档已勾选但行为不符”的项。

### 0.1 建议优先修的顺序

1. 主题 token 规则 → TextMate scope 的正确映射（或换用 VS Code 的 TextMate 主题规则）。
2. 折叠/折行启用时，把图层几何与选区从 model line 换算到 view line（或在 ViewModel 提供坐标转换并让所有层使用）。
3. 把缩进参考线真正接上默认数据源；修正默认字号与默认显示开关。
4. 选区非空时保留活动端光标。
5. 多光标输入只改主光标并清空其他光标；代理对按 code unit 移动/删除。
6. 键入与命令编辑的 undo 分组边界（输入后退格被合并）。
7. 键盘移动/输入后自动 reveal 光标。
8. 平台相关默认键位（不要无差别双绑 Ctrl+Meta）与查找替换快捷键。
9. 鼠标：触摸滚动、内部拖放、Ctrl/Cmd+点击定义、Alt+点击 toggle、行号栏点击选行。
10. 浮层：inlay hint / code lens 占位、find 栏布局与替换回车、suggest 8 项上限、picker 过滤与空态。

---

## 1. 主题与颜色

### 1.1 [P0][A] token 规则直接拿 Monaco token 名当 TextMate scope，配色系统性错乱

- 上游：TextMate 语法产出层级 scope（如 `constant.numeric.dart`、`entity.name.function.dart`、`support.type.dart`、`entity.other.attribute-name`），VS Code 默认主题按完整 scope 匹配。
- 我方：`monaco_builtin_themes.dart` 把 Monaco standalone `themes.ts` 的短 token 名原样写成 scope（`number`、`type`、`attribute.name`、`tag` 等），而 TextMate 主题匹配只做“点边界前缀匹配”（`textmate/theme.dart:185-193`），规则见 `monaco_builtin_themes.dart:14-17, 132, 148, 212`。
- 具体后果：
  - `constant.numeric.dart` 不匹配 `number`，却匹配 `constant` → 数字得到 `#dd0000` / `#569CD6`，而不是 `#098658` / `#B5CEA8`；
  - `entity.name.function`、`support.type`、`storage.type`、`entity.name.tag`、`entity.other.attribute-name` 无规则命中，回落到默认前景色；
  - 现有测试只覆盖了 `keyword.control.dart`、`comment.line.dart`、`string.quoted.dart` 这些恰好能前缀命中的 case（`test/monaco/editor_view/monaco_builtin_themes_test.dart`）。
- 影响：函数名、类型、数字、标签、属性等大面积错色或无色，是当前最系统性的视觉偏差。

### 1.2 [P0][A] 当前行高亮画成整行实心填充，上游默认是 2px 边框

- 上游：Monaco 的 `vs` / `vs-dark` 内置主题没有定义 `editor.lineHighlightBackground`（`standalone/common/themes.ts`）；该键默认 `null`（`editorColorRegistry.ts:14`），因此默认走边框分支：`editor.lineHighlightBorder` light `#eeeeee` / dark `#282828`，2px 边框（`currentLineHighlight.ts:253-257`）。内容区只在**选区为空**时绘制（`:193-196`）。
- 我方：`SemiCodeTheme.vs.currentLine = #F3F3F3`、`vsDark.currentLine = #282828`（`semi_code_view.dart:610,623`）；`EditorCurrentLineLayer` 无条件整行填充、不判断选区是否为空（`background_layer.dart:69-88`），即使传入 border 也只画 1px。
- 影响：亮色主题多出整行底色；暗色从细边框变成整行填充；多行选区时当前行行为与上游不同。另外 `renderOnFocus` 默认 true，失焦时隐藏，而上游默认失焦仍显示（`renderLineHighlightOnlyWhenFocus=false`）。

### 1.3 [P1][A] 光标颜色取 `editor.foreground`，行号颜色用前景色 55% 透明度

- 上游：光标用 `editorCursor.foreground`（dark `#AEAFAD`，light `#000000`，`editorColorRegistry.ts:22`）；行号用 `editorLineNumber.foreground`（dark `#858585`，light `#237893`），活动行号用 `editorLineNumber.activeForeground`（dark `#c6c6c6`，light `#0B216F`）（`:30,49-50`）。
- 我方：光标 `widget.colors.foreground`（`monaco_editor_view.dart:1149-1155`）；行号统一 `foreground.withValues(alpha: 0.55)`（`editor_gutter.dart:72-74`），没有活动行号色，也没有光标专用主题键 / 多光标配色。
- 影响：亮色行号从上游蓝色变成灰色；暗色光标略亮；当前行号无法区分。

### 1.4 [P1][A] 诊断、查找和辅助色大量硬编码，不随主题切换

| 元素 | 上游主题键与默认值 | 我方 |
|---|---|---|
| 诊断 | `editorError.foreground` dark `#F14C4C` / light `#E51400`；warning `#CCA700` / `#BF8803`；info `#59a4f9` / `#0063d3`；hint `#eeeeee@70%` / `#6c6c6c` | `semi_code_editor.dart:703-712` 固定 `#E51400 / #BF8803 / #1A85FF / #6A9955`，不区分明暗；overview ruler 直接复用 |
| 查找匹配 | 当前 `editor.findMatchBackground` light `#A8AC94` / dark `#515C6A`；其余 `#EA5C0055`；overview `#d186167e` | `semi_code_editor.dart:692-697, 735-739` 固定橙色 `0x99FFB74D` / `0x55FFD54F` |
| 语义 token | 通过主题 token style 取前景与字体样式，不应额外加 underline | `semi_code_editor.dart:2250-2275` 固定深色色板（亮色主题也这样），并且同时叠 underline 装饰（`:658-668`） |
| 括号对 | `editorBracketHighlight.foreground1..3` light `#0431FA/#319331/#7B3814`，4–6 层透明 | `bracket_pair_colorizer.dart:19-36` 浅色用 `#B08600/#AF00DB/#0070C1/...`，4–6 层也有颜色；调色板按背景亮度选择，无法被主题覆盖 |
| 链接 / placeholder / ruler / CodeLens / InlayHint | 各自有主题键（`editorLink.activeForeground`、`editor.placeholder.foreground`、`editorRuler.foreground`、`editorCodeLens.foreground`、`editorInlayHint.foreground`） | 分别用固定 `#4DA3FF`、foreground@40%、foreground@14%、foreground@70%、foreground@55%（`semi_code_editor.dart:676-680, 2317-2326, 2396-2402, 3374, 3388-3393`） |

### 1.5 [P1][A] 浮层表面色与选中色用错主题键

- 上游：find/hover/suggest 等使用 `editorWidget.background`（dark `#252526` / light `#F3F3F3`）；suggest 选中项 `editorSuggestWidget.selectedBackground` = `list.activeSelectionBackground`（dark `#04395E` / light `#0060C0`）；菜单背景 `menu.background` = `dropdown.background`（dark `#3C3C3C` / light `#FFFFFF`）。
- 我方：find 栏（`semi_code_editor.dart:1269-1277`）、suggest（`:2887-2890`）、hover（`:3025-3029`）、code action / picker（`:1397-1399, 1516-1518, 1639-1641, 1749-1751`）、signature help（`:1898-1900`）、右键菜单（`:956-963`）全部用 `theme.colors.background`；选中项用编辑器选区色 `theme.colors.selection`（`:2905-2908, 1414-1417, 1667-1670, 1766-1769`）。
- 影响：暗色下浮层是 `#1E1E1E` 而非 `#252526`，选中项色偏蓝灰；无法像上游一样只改 widget 主题键。

### 1.6 [P1][A] 滚动条 / minimap 滑块颜色用前景透明度推导

- 上游：`scrollbarSlider.background` dark `#797979@40%` / light `#646464@40%`，hover `#646464@70%`，active `#BFBFBF@40%` / `#000000@60%`；minimap slider 是 `minimapSlider.background`（scrollbar slider 50%）。
- 我方：thumb = foreground@32%、hover = foreground@62%、无 active 色（`monaco_editor_view.dart:1391-1394`，`editor_scrollbar.dart:219-231`）；minimap slider = foreground@10%（`editor_minimap.dart:114-115`）。
- 影响：暗色下 thumb 偏亮，拖动态无变化；颜色无法主题化。

### 1.7 [P1][A] chrome 与 token 主题分离，切换主题不是原子操作

- 上游：`setTheme` 一次更新 token CSS、CSS 变量与颜色表，并广播主题变更（`standaloneThemeService.ts:342-359, 383-408`）。
- 我方：`SemiCodeEditor` / `SemiCodeView` 分别接收 `theme` 与 `highlighter`；高亮器在构造时固化颜色表（`textmate_code_theme.dart:34-41`，`syntax_highlighter.dart:96-108`）。`didUpdateWidget` 只更新测量、括号着色器与换行（`semi_code_editor.dart:431-436`），不重建 token 色表。
- 影响：宿主只换 `SemiCodeTheme` 会出现“chrome 变了、代码颜色没变”；必须同时重建并替换 highlighter。

### 1.8 [P1][A] 自定义主题可配置键过少；无高对比度主题、无 `defineTheme`/`setTheme` 等价物

- 上游：`IStandaloneThemeData.colors` 可设任意主题键；内置 `vs` / `vs-dark` / `hc-black` / `hc-light` 四套，`standaloneThemeService` 默认自动检测高对比度（`standaloneThemeService.ts:245, 362-373`）。
- 我方：`SemiCodeTheme` 只包 8 个 chrome 键（`background_layer.dart:109-132`），光标、行号、widget、find、括号、语义、滚动条等都不可由宿主设置；全仓无 `hc-black` / `hc-light` / `highContrast` 引用，无 `defineTheme` 等价物（后者在 `docs/monaco_editor_api.md:288` 已声明）。
- 影响：无法还原上游的完整主题系统，高对比度用户也无对应主题。

### 1.9 [P1][A] `SemiCodeTheme.fromColors` 推导的默认 chrome 与上游颜色默认值不符

- 上游：缺省回落到颜色注册表默认：selectionBackground light `#ADD6FF` / dark `#264F78`，inactiveSelection 为 selection 的 50% 透明，lineHighlightBackground 为 null，indentGuide = `editorWhitespace.foreground`（light `#33333333` / dark `#e3e4e229`）。
- 我方：`fromColors` 使用 `selection@60%`、`inactiveSelection@30%`、currentLine 固定 `#282828/#F3F3F3`、indentGuide 用 foreground `@16%/@20%`、active `@34%/@40%`（`semi_code_view.dart:577-591`）。
- 影响：不显式传 `semiTheme` 时，由 `TextMateCodeTheme.fromGrammar` 生成的编辑器选区永远半透明，非活动选区比例也不对。

### 1.10 [P2][A] sticky scroll 背景半透明 + 常驻下边框

- 上游：`editorStickyScroll.background` 就是 `editorBackground`，dark/light 无边框，hover 另有 `editorStickyScrollHover.background`。
- 我方：`background@96%` + 始终一条 `foreground@12%` 下边框，无 hover 背景（`semi_code_editor.dart:3112-3118`）。

### 1.11 [P2][B] 括号匹配高亮（`editorBracketMatch.*`）未实现

上游有匹配括号背景与边框（`editorBracketMatch.background` `#0064001a`，border dark `#888` / light `#B9B9B9`）；我方只有彩虹括号着色（`bracket_pair_colorizer.dart`），无匹配高亮。

---

## 2. 字体、度量与布局几何

### 2.1 [P0][A] 折叠/折行启用后，文本与叠加层不在同一坐标系

- 上游：`ViewLines`、行号、选区、光标、当前行高亮全部使用 view line 坐标；行号绘制前通过 `coordinatesConverter` 把 view 位置换算成 model 行号（`lineNumbers.ts:161-163`）；可见窗口按 view line 计算（`linesLayout.ts:644-696`）。
- 我方：文本行按 `ViewModel` 的 viewLine 构建（`monaco_editor_view.dart:1070-1072`，`editor_viewport.dart:300-304`），但覆盖层几何与选区仍按 model line：`LayerGeometryFromScroll` 用 `document.getLineCount()`（`editor_layer_metrics_bridge.dart:30-35`）；选区/光标直接使用 controller 的 model `Range`（`monaco_editor_view.dart:1030-1042, 1597-1610`）；行号栏按 `document.getLineCount()` 与 `metrics.rowTop(line)` 绘制（`editor_gutter.dart:104-120`）。
- 现象：折叠模型第 2–10 行后，文本第 2 行是模型第 11 行，但光标/选区/当前行/行号仍把模型第 11 行当作 view 第 11 行。折行同理。只有 identity 投影（无折叠/无折行）时才对得上。
- 触发面：`wordWrap` 非 off，或宿主传入 `collapsedRegions`（`SemiCodeEditor.collapsedRegions`）。

### 2.2 [P0][A/B] 缩进参考线实际不会绘制

- 上游默认 `guides.indentation = true`（`editorOptions.ts:5002`），`IndentGuidesOverlay` 为每个 view line 计算并绘制（`indentGuides.ts:189-227`）。
- 我方 `showIndentGuides` 默认 true（`editor_options.dart:36`），`MonacoEditorView` 也创建了 `EditorIndentGuidesLayer`（`monaco_editor_view.dart:1142-1146`），但层的数据来源是全局可空回调 `indentGuideRowsForContext`，默认返回空（`indent_guides_layer.dart:104-112`）；`lib/` 中没有任何地方给它赋值，只有测试如此做（`test/monaco/editor_view/layer_stack_test.dart:496`）。
- 结果：默认开启也一条线都不画。即使接上 `computeSimpleIndentGuides`，它也按字符数而非 tab 展开后的列计算缩进，active 线只对光标单行生效，而上游 active 范围是当前缩进作用域的多行区间（`indentGuides.ts:193-219`）。

### 2.3 [P1][A] 默认字号、字体族与上游不同（macOS 差 2px）

- 上游：`EDITOR_FONT_DEFAULTS.fontSize` macOS = **12**、其他平台 = 14（`fontInfo.ts:239-241`）；默认字体族 macOS 为 `Menlo, Monaco, 'Courier New', monospace`，Windows/Linux 各有默认；相同默认值也存在于 Monaco 0.57 的 `monaco-editor-core/esm/.../fontInfo.js`。
- 我方：`MonacoEditorOptions.fontSize` 恒 14（`editor_options.dart:26`）；`SemiCodeView.fontSize` 又是 13（`semi_code_view.dart:52`）；默认字体族 `'monospace'`，回退 `['Menlo','Consolas','Courier New','monospace']`（`semi_code_editor.dart:323-326`），少了 macOS 的 `Monaco`、多了 `Consolas`。
- 影响：本机 macOS 上默认行高 14×1.5 = 21px，上游为 12×1.5 = 18px；gutter、光标、minimap 等全部随之放大，点击/选区坐标也整体偏移。

### 2.4 [P1][A] 字符宽度测量口径不同，且 `letterSpacing` 不进入度量

- 上游：`typicalHalfwidthCharacterWidth` 取单字符 `'n'` 的宽度（`fontMeasurements.ts:183, 222-257`）；测量节点带 `letter-spacing`（`charWidthReader.ts:71-81`，`domFontInfo.ts:9-27`）；同时计算 `isMonospace`、`maxDigitWidth`。
- 我方：`measureCharWidth` 取 36 个 ASCII 字符的平均宽度（`lib_text_metrics.dart:18-20, 38-51`）；`TextStyle` 带 `letterSpacing`（`semi_code_editor.dart:533-540`），但测量入口没有传入，`EditorLineMetrics.charWidth` 不包含间距。
- 影响：比例字体/CJK 回退时列宽口径与上游不同；`letterSpacing != 0` 时光标、选区、点击定位按不含间距的列宽计算，而字形按含间距绘制，列越靠右偏移越大（默认 0 时不可见）。

### 2.5 [P1][A] 水平内容宽度少算“末列后 4 列 + 垂直滚动条宽度”，也未用实际 shaped 宽度

- 上游：`contentWidth = maxLineWidth + scrollBeyondLastColumn × charWidth + verticalScrollbarWidth`（`scrollBeyondLastColumn` 默认 4，垂直滚动条宽 14，`viewLayout.ts:327-343`，`editorOptions.ts:6804-6808, 4315-4317`）。
- 我方：只取“视口内已构建行的最大字符数 × charWidth”（`editor_viewport.dart:238-246`），未加 4 列、未加滚动条宽、未加 letterSpacing，也没有基于最终 shaped 行宽。
- 数值示例：80 字符行、charWidth 8.4px、视口 800px → 我方 672px，上游 719.6px；`letterSpacing=2` 时 100 字符行实际渲染约 1040px，我方可滚范围只按 840px 算，右侧约 200px 永远滚不到。

### 2.6 [P1][A] Tab 不会按 tabSize 展开；空白字符渲染只是字符替换

- 上游：渲染器把 `\t` 展开到下一个 tab stop（`viewLineRenderer.ts:1090, 1113-1115`）；`renderWhitespace` 有 `none/boundary/selection/trailing/all` 五值（`editorOptions.ts:6779-6791`），空白色为 `editorWhitespace.foreground`（dark `#e3e4e229` / light `#33333333`）。
- 我方：`\t` 直接交给 `TextPainter`；只有 `showWhitespace=true` 时做 `replaceAll(' ', '·').replaceAll('\t', '→')`（`editor_viewport.dart:281-283`）；没有 tab stop 展开，空白符号用代码前景色；`renderWhitespace` 只有 bool。
- 影响：`\tfoo` 上游占 4+3 = 7 列，我方按 Flutter 默认制表符宽度显示；列→x 映射、选区、光标、折行计数全部不同。

### 2.7 [P1][A] 行号栏宽度 / contentLeft 公式少了 minChars 与 decorations/folding 列

- 上游：`contentLeft = glyphMarginWidth + lineNumbersWidth + lineDecorationsWidth`；`lineNumbersWidth = round(max(digits, lineNumbersMinChars) × maxDigitWidth)`，`lineNumbersMinChars` 默认 5，`lineDecorationsWidth` 默认 10（`editorOptions.ts:3055-3058, 6584-6588, 3448-3451`）；默认 `folding=true` 且 `showFoldingControls='mouseover'`，再加 16px 折叠区（`:3047-3052, 6857-6860`）。
- 我方：`width = max(digits × maxDigitWidth + 24, 40)`（`semi_code_editor.dart:3147-3158`），没有 minChars=5 的下限，也没有独立的 decorations/folding 列；折叠控件（▸/▾ 按钮、点击折叠/展开）完全未实现。
- 数值：fontSize 14、数字宽 8.4px 时，1 位数文件上游 contentLeft ≈ round(5×8.4)+10+16 = 68px，我方 40px，文本起点提前约 28px；5 位数文件也差约 2px。

### 2.8 [P1][A] Glyph margin 固定 16px，不随行高缩放

- 上游：`glyphMarginWidth = lineHeight × glyphMarginDecorationLaneCount`（默认 1，`editorOptions.ts:3061-3064`，`editorConfiguration.ts:56`）；fontSize 14、mac 行高 21 时宽 21px。
- 我方：`EditorGlyphMargin.width` 默认 16（`editor_glyph_margin.dart:20-28`），marker 画成半径 `clamp(lineHeight*0.18, 2.5, 5)` 的圆点（`:89-103`），不可交互。

### 2.9 [P1][A] 文本垂直基线算法与上游不同

- 上游：`.view-line` 设 `height = line-height = lineHeight`（`viewLine.ts:188-197`），由 CSS half-leading 在行盒内居中内容区。
- 我方：`TextStyle(height: 1.0)`（`semi_code_editor.dart:533-538`），使 `TextPainter` 行盒等于 fontSize，再整体 `(lineHeight - painter.height)/2` 居中（`editor_line.dart:335-341`）；行号栏同样处理（`editor_gutter.dart:119-123`）。
- 影响：当字体自然 ascent+descent ≠ fontSize 时，两式基线相差约 0.5–2px，随字体/字号变化；中文回退、emoji 混排时更明显。

### 2.10 [P1][A] 滚动条尺寸、滑块与 overview ruler 与上游不同

- 上游：垂直 14 / 水平 12（`editorOptions.ts:4315-4317`），滑块最小 20px（`scrollbarState.ts:9, 142`），overview ruler 默认 3 lanes 带边框（`editorOptions.ts:6699-6706`）。
- 我方：两根滚动条 thickness=10（`monaco_editor_view.dart:1388`），滑块最小 24（`editor_scrollbar.dart:40-42`），overview ruler 没有独立区域，只在滚动条轨道画 10×2 标记条（`:208-220`）。overview 本身是 `status.md` 声明的“轻量”C 类，但尺寸/滑块不一致属于 A。

### 2.11 [P1][A] Minimap 固定 84px 并把文档拉伸到满高；默认值还相反

- 上游：默认 `enabled=true`、`scale=1`、`maxColumn=120`、`renderCharacters=true`（`editorOptions.ts:3581-3593`）；每 view line 基高 2px，宽度按字符宽与 maxColumn 计算并加 8px gutter（`editorOptions.ts:2889-3000, 889`）。
- 我方：默认 `minimap=false`（`editor_options.dart:44`）；`width=84` 固定（`editor_minimap.dart:20-21`）；`lineScale = height/lineCount` 把整个文档拉伸填满编辑器高度（`:76-100`）；按 model line 采样，不看折叠/折行、不渲染字符、无 scale/maxColumn。
- 现象：10 行文件、300px 高时上游内容区只有约 20px，剩下留白；我方每行 30px 铺满全高。

### 2.12 [P1][A+B] Sticky scroll 最多 3 行、仅缩进启发式，不带行号/语法着色

- 上游：默认最多 5 行（可配 1–20，`editorOptions.ts:3294, 3330-3334`），模型默认 outline，左侧 margin 带行号（`stickyScrollWidget.ts:513`）。
- 我方：硬编码最多 3 行（`semi_code_editor.dart:3093-3101`），按缩进找祖先行，纯文本、不带行号、不覆盖 gutter；默认还关闭（`editor_options.dart:48` vs 上游 true）。

### 2.13 [P1][A] `wordWrap: on / bounded` 实际都按 80 列硬折，且没有 `wrappingIndent`

- 上游：`on` 按视口宽度折行，`bounded` 按 `min(视口, wordWrapColumn)`（`editorOptions.ts:6993-7010`）；`wrappingIndent` 在 VS Code 中默认 `'same'`，但 Monaco standalone 在 `editor.api.js:12` 把默认覆盖为 `'none'`。本计划按已确认的 D1 以 Monaco standalone 行为为默认基准，同时必须支持上游的全部 `wrappingIndent` 取值。
- 我方：任何非 off 都映射到 `wordWrapColumn`（`semi_code_editor.dart:568-571`）；`MonacoWordWrap.on` / `.bounded` 全仓无引用；`_segment` 按 `content.length` 计数（`view_model.dart:289-310`），不读视口宽度、不考虑 tab/全角；续行也没有缩进。
- 影响：`wordWrap: on` 改窗口宽度不会重排；`bounded` 与 `on` 无区别。

### 2.14 [P1][A] 固定行高架构：无自定义行高 / view zone / padding，窗口多 2 行 overscan

- 上游：`LinesLayout` 支持 decoration 自定义行高与 view zone（`linesLayout.ts:98-108, 162-173`）；`editor.padding.top/bottom` 默认 0（`editorOptions.ts:3753-3760`）。
- 我方：所有行 `rowTop=(n-1)*lineHeight`，没有自定义行高、view zone、padding（`editor_line_metrics.dart:107-130`）；虚拟化在可见区间外多建 `overscanRows=2`（`editor_row_window.dart:80`）。行高解析规则本身（0→1.5×fontSize(mac)/1.35×、<8 视为 em、取整、最小 8）与 `fontInfo.ts:34-49` 一致；只是乘 zoom 后上游会 `|0` 取整，我方不取整。
- 分类：view zone/可变行高在 `status.md:3, 145` 已声明 C；但 CodeLens/InlayHint 等已接入的功能受此限制，产生下面的可见重叠问题。

### 2.15 [P2][A] mouseWheelZoom 改的是 fontSize 而不是 EditorZoom 级别

- 上游：滚轮改 `EditorZoom.zoomLevel`（范围 -5..20，`editorZoom.ts:28-36`，`mouseHandler.ts:157-164`），`fontSize` 和 `lineHeight` 都乘 `1 + zoomLevel*0.1`（`fontInfo.ts:51-53`），最终 lineHeight 取整。
- 我方：`_zoomBy` 直接把 `options.fontSize` ±1 并 clamp 到 [6,72]（`semi_code_editor.dart:3140-3145`）；`EditorLineMetrics.resolve` 的 multiplier 调用方从不传（`:546-551`）。
- 影响：14→15（+7.1%）而上游是 14→15.4（+10%），比例漂移，行高不取整；`SemiCodeView` 完全没有缩放入口。

### 2.16 [P2][A] Rulers 颜色/高度/定位

- 上游：x 用 `typicalHalfwidthCharacterWidth`，色 `editorRuler.foreground`（dark `#5A5A5A` / light `lightgrey`），高度 `min(scrollHeight, 1000000)`，1px inset box-shadow（`rulers.ts:90-97`，`editorColorRegistry.ts:53`）。
- 我方：`x = column*charWidth - scrollLeft`，只在 charWidth>0 时画（`semi_code_editor.dart:3478-3502`），高度仅视口（`Positioned.fill`，`:3362-3375`），色为 foreground@14%（`:3374`）；暗色明显暗于 `#5A5A5A`。

### 2.17 [P0][A] 存在选区时活动端光标不绘制

- 上游：为每个 selection 的活动端各建一个 cursor，选区非空时光标仍画在活动端（`viewCursors.ts:166-176, 225-250, 352-365`）。
- 我方：`_CaretLayer.paint` 对 `context.selections` 中非空 Range 直接 `continue`（`monaco_editor_view.dart:1608-1611`）；controller 路径下 `_selections` 返回原始选区（`:1030-1042`）。
- 影响：拖动、Shift 选择、Alt 列选、多光标选区全部没有光标，光标定位也不在活动端。这会让编辑时的“当前输入位置”失去视觉提示。

---

## 3. 输入与编辑行为

### 3.1 [P0][A] 多光标键入 / IME 输入只作用于主光标，并清空其他光标

- 上游：输入事件把全部 selection 交给 `TypeOperations.typeWithInterceptors`，逐光标应用字符/自动闭合（`cursor.ts:578, 609-615`，`cursorTypeOperations.ts:165`）。
- 我方：`EditorInputBridge._valueFromController` 只用 `controller.primarySelection` 生成单个 `TextEditingValue`；`applyTextInput` 无论文本是否变化都把 `_cursors` 替换成单个 selection（`text_input_bridge.dart:77-95, 159-166`；`monaco_editor_controller.dart:409-493`）。
- 影响：N 个光标时键入/IME 只改主光标，其余光标消失；自动闭合也只作用于主光标。

### 3.2 [P0][A] 有选区时按 Left/Right 会先移动再折叠；纵向/Home/Page 忽略折行与可视列

- 上游：已有选区时 Left/Right 直接折叠到 selection 起点/终点，不再额外移动一格（`cursorMoveOperations.ts:64-77, 138-151`）；Up/Down 以 WrappedLine 为单位（`coreCommands.ts:755-776`），纵向移动用 visibleColumn + leftover 列记忆（`cursorMoveOperations.ts:163-190`）；Home 对折行按 view line 取首非空白（`coreCommands.ts:48-84`）。
- 我方：`moveSelections` 从活动端 `cursor.position` 先 `moveCursor` 再 `Selection.collapsed`（`cursor_collection.dart:115-149`）；`moveCursor` 只看 `Document`，按模型行号移动、Home 按模型行、列记忆用原始列号（`cursor_movement.dart:88-160, 180-197`）。
- 影响：有选区按左/右键多移一格；开启折行后 Up/Down/Home/Page 的落点与看到的不一致。

### 3.3 [P0][A] 撤销分组边界错误：键入与后续退格/编辑合并；连续退格又不合并

- 上游：`editStream` 按上一操作类型决定是否在编辑前 push 撤销点（`cursorTypeEditOperations.ts:1022-1040`）；DeleteLeft 依据 `prevEditOperationType` 决定前后 push（`coreCommands.ts:2050-2072`）。
- 我方：键入经 `applyTextInput` 追加到当前打开的撤销组，仅 IME composition 结束才 close；所有命令编辑经 `_applyUserEditPlans` 先 `pushEditOperations` 追加同一组，再在末尾 `pushStackElement`（`monaco_editor_controller.dart:2118-2165`；`document.dart:193-210`）。
- 影响：“输入 abc 后按 Backspace”会合成一个撤销元素，一次撤销把输入和退格一起撤销；而两次独立退格各自 push，变成两步。

### 3.4 [P0][A] 代理对（emoji 等）按 UTF-16 code unit 移动/删除

- 上游：左右移动使用 `strings.prevCharLength/nextCharLength`（`cursorMoveOperations.ts:30-37, 104-110`）。
- 我方：`moveCursor` 直接 column±1；`_deleteByCharacter` 直接 offset±1 建编辑计划（`cursor_movement.dart:88-101`；`monaco_editor_controller.dart:1007-1038`）。
- 影响：emoji 高/低代理之间会产生非法光标并删掉半个字符。

### 3.5 [P0][A] 键盘移动/翻页/输入后不自动把光标滚动到可见区

- 上游：光标命令执行后统一 `revealAll(..., VerticalRevealType.Simple, revealHorizontal: true, Smooth)`（`cursor.ts:517-539`）；各移动命令也逐一 reveal（如 `coreCommands.ts:606-619, 1001, 1236`）。
- 我方：controller 移动后只 `_emit(selection: true)`；`MonacoEditorView._onControllerChanged` 只同步选区，不滚动（`monaco_editor_view.dart:405-414`，`semi_code_editor.dart:580-590`）。全仓仅 find、goto、location 四处调用 `revealLineMinimal`（`semi_code_editor.dart:753-759, 1129, 1621, 1732`）。
- 影响：方向键、PageUp/Down、输入、撤销都可能把光标移出视口，而视图不跟随；长行上的定位也不会水平滚入视野。

### 3.6 [P1][A] cursorUndo 历史采集范围不对

- 上游：监听所有 `onDidChangeCursorSelection` 记录旧状态，内容变化清空栈，上限 50，恢复时也恢复 scrollTop/scrollLeft（`cursorUndo.ts:50-118`）。
- 我方：只有 `_insertCursorAtLineEnds`、`_addOccurrence`、`_selectAllOccurrences`、`_addCursor` 等少数命令调用 `_pushCursorHistory`（`monaco_editor_controller.dart:1361, 1402, 1439, 1508`）；普通移动/`setSelections`/鼠标都不入栈；上限 100，不保存滚动，未随内容变化清空。
- 影响：cursorUndo 经常“没有可撤”或撤回到不相关状态。

### 3.7 [P1][A] deleteWord 缺空白启发式/自动闭合对删除，且 mac 键位冲突

- 上游：`DeleteWordLeft` 先走 `whitespaceHeuristics`，并检查 autoClosing 成对删除（`cursorWordOperations.ts:423-453`）；mac 主键为 `Alt+Backspace`（`wordOperations.ts:415-426`）；`WordStartFast` 在“单个分隔符+常规字符”时会跳过该分隔符（`cursorWordOperations.ts:228-247`）。
- 我方：`_deleteByWord` 直接 `moveCursor(wordLeft/wordRight)` 删除区间（`cursor_movement.dart:288-324`）；默认键位又给所有平台绑了 `Ctrl+Backspace/Delete`（`default_keybindings.dart:90-97`）。
- 影响：`foo.bar` 光标在 `.` 后按词左移会停在 `.` 前而不是 `foo` 首；mac 的 `Ctrl+Backspace` 上游是删除单字符，我方却删词。

### 3.8 [P1][A] 粘贴：空选区整行粘贴与多光标按行分发缺失

- 上游：按剪贴板 metadata 的 `pasteOnNewLine` 行首整行粘贴，多光标且 `multiCursorPaste='spread'` 时按行分发给各光标（`cursorTypeEditOperations.ts:709-760, 797-815`；`clipboard.ts:310-330`）。
- 我方：`_clipboardRanges` 复制整行文本但不保留 metadata；`_paste` 把完整文本插入每个 selection 起点（`monaco_editor_controller.dart:967-1005`）。
- 影响：整行复制后在行中粘贴会插在行中；多光标粘贴时每个光标都粘贴全文，而非按行分发。

### 3.9 [P1][A] 自动闭合 / 自动缩进简化，只作用于主光标且选项被压扁

- 上游：自动闭合按所有 selection 在 `typeWithInterceptors` 中应用（含 IME composition 路径，`cursor.ts:578`，`cursorTypeOperations.ts:165`）；选项含 `autoClosingBrackets`（四值）、`autoClosingQuotes`、`autoClosingOvertype`、`autoSurround`（`editorOptions.ts:6204-6320`）。
- 我方：自动闭合只在 TextInputBridge 检测到非组合、非 overtype 输入且只针对平台主选区时生效（`text_input_bridge.dart:145-155, 220-321`）；只有一个 `bool autoClosingBrackets`，不区分括号/引号，无 `beforeWhitespace`/`surroundingPairs`/`autoClosingOvertype`；回车自动缩进只做当前行缩进 + 单 delta 的 onEnterRules（`monaco_editor_controller.dart:1189-1272`）。

### 3.10 [P1][A] 行操作 / 大小写 / 排序 / 去重 / 转置只处理主选区；空选区大小写不生效

- 上游：这些命令循环 `editor.getSelections()`；单光标单行时 Sort/Dedup 默认作用于整个文档；空选区大小写转换作用于光标处单词（`linesOperations.ts:183-193, 240-355, 511-572, 1057-1155`）。
- 我方：`_sortSelectedLines/_removeDuplicateLines/_reverseLines/_deleteSelectedLines/_moveSelectedLines/_copySelectedLines` 均基于 `_primaryLineRange()`；`_transformSelection` 空选区直接 return；`_transpose` 只取主选区（`monaco_editor_controller.dart:1600-1900, 1691-1708`）。`deleteLines` 光标落到列 1，上游保留原列位置。

### 3.11 [P1][A] Tab 语义：部分选区会整行缩进

- 上游：`TabOperation` 空选区跳到下一个缩进位（空白行按语法重算缩进）；单行非整行选区在选区处插入缩进；只有整行/多行选区才做行缩进（`cursorTypeEditOperations.ts:844-945`）。
- 我方：只要任一 selection 非空就整体 `_changeLineIndent(indent: true)`（`monaco_editor_controller.dart:1158-1188`）；空白色行只插入空格，不按语法重算；缩进位用 `column % tabSize`，上游用 indentSize/可见列。

### 3.12 [P1][A] Overtype 会覆盖换行、跨行删除

- 上游：替换终点限制在初始行最大列，不删除换行（`replaceCommand.ts:35-64`）。
- 我方：`_adjustOvertype` 用 `oldText.substring(oldStart)` 为尾串并按 `min(inserted.length, oldTail.length)` 删除，尾串含 `\n`，行尾输入会删换行、把下一行拼上来（`text_input_bridge.dart:185-218`）。

### 3.13 [P1][A] 只读保护不完整

- 上游：只读在命令执行层统一拒绝，`applyTextInput` 不能改只读模型；`insertCursorAbove/Below` 在只读编辑器直接 return（`multicursor.ts:82-86, 134-136`）。
- 我方：`applyTextInput` 本身不检查 `readOnly`（`monaco_editor_controller.dart:409`），宿主直接调用可改只读文本；`insertCursorAbove/Below` 标了 `allowReadOnly: true`（`:746-755`）。`keyboardEnabled` 也不是命令门（见 5.5）。

### 3.14 [P2][C] IME preedit 直接写入文档

- 我方注释明确写“apply the preedit text to the document immediately”（`text_input_bridge.dart:5-8`）；上游把 composition 留在文本输入层，经 `CompositionOperation` / `compositionEnd` 提交（`cursorTypeEditOperations.ts:820-880`）。组合取消/撤销分组可能出现空撤销元素与瞬时模型变化。

---

## 4. 键位与命令

### 4.1 [P0][A] 默认键位表不区分平台地双绑 Ctrl/Meta，劫持系统快捷键

- 上游：`CtrlCmd` 在 Windows/Linux 是 Ctrl、mac 是 Cmd，并有平台专用覆盖（如 Linux 加光标 `Shift+Alt+Up/Down`、mac `Ctrl+A/E` = 行首/行尾、mac 词移动 `Option+Left/Right` 等）。
- 我方：几乎所有命令同时注册 ctrl 与 meta 版本（`default_keybindings.dart:62-71, 85-88, 100-107, 126-154, 162-171`）。具体后果：
  - Windows/Linux 上 `Win+方向键`、`Win+A` 等系统键被吞；
  - mac 上 `Ctrl+A` 变全选而不是行首，`Ctrl+Left/Right` 变按词移动（劫持 Mission Control）；
  - Linux 上 `Shift+Alt+Up/Down` 被绑成复制行，而上游是加光标；
  - mac `Ctrl+Backspace` 被绑成删词，而上游是删左字符；
  - Linux 的 joinLines / 块注释键位与上游不一致。
- 文件注释里“Extra rules are harmless”的判断不成立：Flutter 侧接收后直接当命令处理，冲突键会覆盖系统语义。

### 4.2 [P0][A] 查找/替换/跳转快捷键在 macOS/Windows 上错绑

- 上游：Find `CtrlCmd+F`；Replace `Ctrl+H`（mac `CtrlCmd+Alt+F`）；Next `F3`（mac `CtrlCmd+G`）；Prev `Shift+F3`（mac `CtrlCmd+Shift+G`）；mac `Ctrl+H` 是 DeleteLeft 的第二键位；Go to Line `CtrlCmd+G`（`findController.ts:566-575, 777-809, 1008-1016`；`coreCommands.ts:2050-2058`）。
- 我方：`(ctrl||meta)+F` 或 `+H` 都打开查找，`(ctrl||meta)+G` 打开 goto line（`semi_code_editor.dart:1186-1204`）。
- 影响：mac 上 `Cmd+H`（系统隐藏应用）、`Cmd+G`（应=Find Next）、`Cmd+Shift+G`（应=Find Previous）被劫持；`Ctrl+H`（应删左字符）反而打开查找；Windows 上 `Ctrl+H` 应直接进入 Replace，我方只开 Find。

### 4.3 [P1][B] 大量默认键位/核心命令缺失，键位模型不支持 KeyChord

- 上游仍有 `Ctrl/Cmd+]` `[` 缩进/反缩进、`Ctrl+Shift+\` 跳括号、`Ctrl+K Ctrl+C/U` 注释、mac `Ctrl+A/E`、`Ctrl+O` 插行、`Ctrl+Enter / Ctrl+Shift+Enter` 上下插行、scrollLineUp/PageUp 等（`linesOperations.ts:614-690`，`bracketMatching.ts:33-39`，`comment.ts:106-127`，`coreCommands.ts:1061-1070, 1198-1208, 1984-1992, 1432-1544`）。
- 我方：`EditorKey` 枚举只覆盖少量键，没有 `]`、`[`、`\`、`O`、`E`、`B`、`N`、`P` 等（`keybinding.dart:18-47`）；`KeybindingRule` 只接受单 chord，无法表达 `Ctrl+K Ctrl+C`（`:95-111`）；上表命令大多未实现；未发现命令面板（F1/`Ctrl+Shift+P`）。

### 4.4 [P1][A] 列选择命令语义错误

- 上游：`cursorColumnSelect*` 是 `ColumnSelectCommand`，维护 `columnSelectData` 做矩形列选；初始键 `CtrlCmd+Shift+Alt+方向键`，另有 Left/Right（`coreCommands.ts:437-585, 1941-1959`）。
- 我方：只注册 Up/Down/PageUp/PageDown；处理函数用 `_addCursor(steps: _viewportLinesFromArgument(argument))`（`monaco_editor_controller.dart:756-786`），而 view 对所有命令都传 `{'viewportLines': ...}`（`monaco_editor_view.dart:648-655`），于是 `Ctrl+Alt+Shift+Up` 一次把光标加到视口高度之外而不是上移一行；也不进入矩形列选状态。`Alt+拖拽` 只是逐行普通 selection（`monaco_editor_view.dart:809-825`），没有“每行同一可视列范围”语义。

### 4.5 [P1][A] Alt+点击 / 鼠标多光标语义不完整

- 上游：`CreateCursor` 在已有多个光标且新位置落入已有 selection 时移除该光标（toggle，`coreCommands.ts:896-970`）；Alt+点击/Alt+拖拽/Alt+双击分别分派到 createCursor / columnSelect / lastCursorWordSelect（`viewController.ts:243-305`）。
- 我方：Alt+点击永远 append（`monaco_editor_view.dart:830-846`），不 toggle、不检查 readOnly、不区分点击次数；`_publishSelection` 写回 controller 时永远是单选区（`:425-439`）；行号栏没有点击/拖动选行（`editor_gutter.dart:51-70`），而上游 `selectOnLineNumbers` 默认 true（`mouseHandler.ts:314-331`）。

### 4.6 [P1][A] `when` 上下文与只读保护不一致

- 上游默认规则带 `editorTextFocus`/`textInputFocus`，编辑命令带 `writable`，列选带 `columnSelection`（`coreCommands.ts:696-705, 2004-2035, 1941-1959`）。
- 我方：默认规则 `when` 全为 null；resolver 只传 `editorTextFocus`/`editorReadOnly` 两个 key（`monaco_editor_view.dart:640-655`）；ContextKeyService 只支持 `&& || ! == !=` 子集，不支持 `in` / `not in` / `=~`（`context_key_service.dart:10-20`）。
- 影响：宿主用 `extraKeybindings` 写 `writable`、`columnSelection` 等条件会静默不匹配。

---

## 5. 滚动、鼠标与输入交互

### 5.1 [P1][A] 触摸拖动被实现为拖选，移动端无法用手指滚动正文

- 上游：`PointerEventHandler` 对 touch 的 onChange 用平移量滚动，touch 的 pointerdown 直接返回、不进入选择；pen 才用于选区（`pointerHandler.ts:66-69, 96-100`）。
- 我方：触摸与鼠标共用同一个 `GestureDetector.onPanStart`，一律进入选区拖拽（`monaco_editor_view.dart:1203-1227, 1248-1260`），没有 touch scroll 路径，也没有长按选词/选区手柄。触摸滚动属 B，触摸拖动语义错误属 A。

### 5.2 [P1][A] Minimap 滚动/编辑后不重绘，滑块始终不动

- 上游：minimap 在 `onScrollChanged` 时标记重绘并处理行内容变化（`minimap.ts:1608-1623, 577-578, 988-1004`）。
- 我方：`_MinimapPainter.shouldRepaint` 比较 `oldDelegate.scroll.scrollTop != scroll.scrollTop`，新旧 painter 持有同一个可变对象，恒为 false；`document` 只比身份（`editor_minimap.dart:129-133`）。`ListenableBuilder` 虽重建，painter 却不重绘。
- 影响：滚动或编辑后 minimap 基本不更新，滑块位置不动（直到高度/颜色变化触发重绘）。

### 5.3 [P1][A] 选区拖拽的边缘自动滚动在视口内 24px 就触发

- 上游：只在指针目标为 `OUTSIDE_EDITOR` 时启动自动滚动（`mouseHandler.ts:426-432`）；速度按指针超出距离、视口行数分档，左右/上下独立（`dragScrolling.ts:107-124`）。
- 我方：视口内距边缘 24px 即触发，固定每帧最大 16px，按 0.25–1.0 强度线性变化（`monaco_editor_view.dart:526-551, 554-568`）。
- 影响：在编辑器内正常拖选、接近但未离开时就开始滚动，且速度偏慢不可控。

### 5.4 [P1][A] Ctrl/Cmd+滚轮缩放：触控板不累计、逐事件 ±1、不消费滚动事件

- 上游：物理滚轮每格 ±1；触控板按 50ms 手势累计 delta 并换算 zoom；修饰键规则按平台排除 Shift/Alt，并 `preventDefault()/stopPropagation()`（`mouseHandler.ts:149-198`）。
- 我方：任意 Ctrl/Meta 滚轮都直接 `onZoomChange!(±1)` 并 return（`monaco_editor_view.dart:1005-1011`）；未用 `PointerSignalResolver` 消费事件，外层 `ListView` 会同时滚动页面（`:994-1019`）。
- 影响：触控板每帧都改字号，缩放极快；页面与编辑器同时滚动。

### 5.5 [P1][A] `keyboardEnabled: false` 对键盘命令无效

- 我方字段文档写“关闭时忽略按键”（`monaco_editor_view.dart:185-188`），但 `_handleKeyEvent` 的 controller 分支不检查 `keyboardEnabled`（`:638-657`），仅 `_publishSelection` 检查（`:425-436`）；`SemiCodeView` 专门传 `keyboardEnabled: widget.showCaret`（`semi_code_view.dart:527`）。
- 影响：只读展示视图按方向键仍改 controller 选区；配合可编辑 controller 时该开关也挡不住编辑命令。

### 5.6 [P1][B] 内部拖放文本、Ctrl/Cmd+点击定义、行号栏选行缺失

- 上游：拖放移动/复制选中文本（`mouseHandler.ts:459-490`）；Ctrl/Cmd+点击跳转定义（`goToDefinitionAtPosition.ts:63-66`）；点击/拖动行号选整行且不抢焦。
- 我方：只有外部 `DragTarget<String>` 的 drop 入口（`semi_code_editor.dart:3197-3210`），内部拖动一律进入选区扩展；点击只回调宿主 `onLinkActivated` 且仅匹配 document link（`semi_code_editor.dart:2143-2158, 3250`），`definitionService` 只绑 F12（`:2012-2018`）；行号栏只处理滚轮。

### 5.7 [P1][A] 鼠标按下后光标定位被推迟到 tap deadline

- 上游：光标/选区在 mousedown 当帧处理（`mouseHandler.ts:330-334`）。
- 我方：点击定位全走 `GestureDetector.onTapDown`（`monaco_editor_view.dart:1175-1187`）；Flutter `TapGestureRecognizer` 的 deadline 为 `kPressTimeout`（100ms），快速点击要等指针抬起/手势接受后才回调。单击定位、Alt+点击、双击选词都比鼠标按下滞后，和后续拖动衔接时第一帧不一定有选区。

### 5.8 [P2][A] 滚轮缺灵敏度/Alt 快滚/主方向判定；`scrollBy` 参数是空操作

- 上游：`mouseWheelScrollSensitivity`、Alt × `fastScrollSensitivity`（默认 5）、`scrollPredominantAxis`（默认 true）等（`scrollableElement.ts:486-519, 783-787`）。
- 我方：直接使用 Flutter 原始 delta（`editor_scroll_state.dart:188-209`）；`MonacoEditorView.scrollBy` 注释为“每格像素”，但 `stepsY = dy/stepY` 后又乘回 `stepY`，数值恒等于 dy（`monaco_editor_view.dart:1012-1018`）。

### 5.9 [P2][A] Overview ruler 标记坐标基准错误

- 上游：标记按行垂直偏移 / `scrollHeight`（含 scrollBeyondLastLine 与 view zones）映射（`overviewRuler.ts:47-60`）。
- 我方：`fraction = (line-1)/lineCount`（`semi_code_editor.dart:716-743`），而滚动高度另加了 scrollBeyondLastLine 留白（`monaco_editor_view.dart:1078-1080`），折行/折叠下又应按 view 行算。滚动到底或大文件折行时标记与文本错位；没有光标/选区标记。

### 5.10 [P2][A] 布局约束后的滚动偏移不通知；内容宽度只增不减

- 我方 `applyMetrics` 限制 `scrollTop/scrollLeft` 但未发出通知（`editor_scroll_state.dart:61-79`），唯一调用点丢弃返回值（`monaco_editor_view.dart:1087`）；resize 或删除内容后，gutter、sticky scroll、外部监听者、minimap 仍保留旧值。`_onContentWidthMeasured` 只接受更大宽度且 `_measuredContentWidth` 永不重置（`monaco_editor_view.dart:615-620, 1084-1086`），删掉最长行或缩字号后横向滚动范围不会回收。

---

## 6. 浮层与语言 UI

### 6.1 [P1][A] InlayHint 直接叠在原文上，不占字符宽度

- 上游：通过 `InjectedTextOptions` 注入文本行，由视图为提示预留宽度并重排后续文本（`inlayHintsController.ts:538-546, 675-695`）。
- 我方：`Positioned` 的 `Text` 直接叠在 `(column, rowTop)`，不改行内容、不预留宽度（`semi_code_editor.dart:2383-2404`）。
- 影响：参数名/类型提示盖住后面的 `)`、标识符或运算符；行宽、水平滚动和光标列计算都不包含 hint。

### 6.2 [P1][A+B] CodeLens 覆盖源码行，未 resolve 的 lens 不显示

- 上游：用 `CodeLensViewZone` 在源码行上方保留高度，再作为 content widget 放到下一行；无 `command` 的 lens 会调用 `resolveCodeLens` 后再更新（`codelensWidget.ts:17-36, 238-250`，`codelensController.ts:406-418`）。
- 我方：lens 直接放在同一行 `rowTop`，带 0.92 不透明背景盖住行首字符（`semi_code_editor.dart:2300-2330`）；`command == null` 直接返回空（`:2301-2302`），`CodeLensService` 也没有 resolve 流程（`code_lens.dart:35-67`）。

### 6.3 [P1][A] 查找栏布局与上游不同：替换区不能折叠、固定 460 宽、覆盖顶部代码

- 上游：初始宽 419、高 34；替换区默认 `display:none`，由按钮展开；通过 `FindWidgetViewZone` 在顶部让出空间（`findWidget.ts:80, 90-103, 1264`，`findWidget.css:8-40, 180-182`）；`Ctrl+H` 强制展开替换区并聚焦替换框（`findController.ts:1004-1011, 1046-1055`）。
- 我方：查找/替换两行始终显示，宽固定 460（`semi_code_editor.dart:1251-1344`）；直接 overlay 放在 `top:8, right:8`（`:3411-3416`），没有顶部 view zone；`Ctrl+H` 与 `Ctrl+F` 共用 `_openFind()`，只聚焦查找框（`:1186-1190, 797-799`）。

### 6.4 [P1][A] 查找/替换键盘与状态不完整

- 上游：`Alt+Enter` 选中全部匹配（`findController.ts:1200-1207`）；替换框 `Enter` 替换当前项（`:1164-1173`）；`Ctrl+Alt+Enter` 全部替换（`:1175-1198`）；查找范围跟随所有选区更新（`findWidget.ts:856-870`）；无结果时红色状态（`:426-430`）。
- 我方：替换 `TextField` 没有 `onSubmitted`，回车不会替换（`semi_code_editor.dart:1327-1334`）；没有上述快捷键；查找范围只是静态 `Range`（`find_controller.dart:79`，`semi_code_editor.dart:802-819`）；历史只记录查找文本并用按钮循环（`:877-907`）；无结果只显示灰色文字（`:1298-1301`）。

### 6.5 [P1][A] Suggest 列表固定最多 8 项且不能滚动

- 上游：虚拟化 `List` 支持滚动/翻页/键盘导航；按上下可用空间选择 `ABOVE/BELOW`，宽度/最大高度按内容计算；文档详情是独立侧栏（`suggestWidget.ts:234-245, 611-625, 878-917`，`suggestWidgetDetails.ts:46, 53-63`）。
- 我方：构建和方向键循环都把数量截断到 8（`semi_code_editor.dart:2788-2805, 2883`）；固定 280 宽、固定显示在光标下方（`:2884-2896`）；文档详情最多 4 行内联截断（`:2945-2964`）。第 9 项及之后永远无法选中；靠近底部时列表会冲出视口。

### 6.6 [P1][A] Suggest 接受忽略 `range`/`commitCharacters`/Enter 策略

- 上游：按 provider 的 `range` 推导 editStart/editInsertEnd/editReplaceEnd；输入 commit 字符自动接受；Enter 需满足 `acceptSuggestionOnEnter` 与 `MakesTextEdit` 条件；自动触发受 `quickSuggestions`/触发字符控制（`suggest.ts:103-114`，`suggestCommitCharacters.ts:38-45`，`suggestController.ts:843-873`，`suggestModel.ts:226, 389-455`）。
- 我方：`CompletionItem` 带 `range`/`commitCharacters`（`completion.dart:47-61`），但接受逻辑只按当前 caret 重算 word 范围并插入（`semi_code_editor.dart:2698-2761`）；Enter/Tab 只要列表可见就无条件接受（`:2802-2806`）；任何内容变化都会安排 suggest（`:602-604`）。
- 影响：替换范围、点号提交、禁止 Enter 接受等语义失效；粘贴/撤销/程序化修改也会触发补全。

### 6.7 [P1][A/B] F12/引用/文档符号 picker：无过滤、无空态、丢弃符号名

- 上游：F12 单结果直接跳转，多结果进入 peek/跳转；文档符号 quick pick 实时按输入过滤、显示无匹配提示、展示全部符号与容器/图标；工作区符号随输入实时查询并显示 label/description（`goToCommands.ts:177-190`，`gotoSymbolQuickAccess.ts:179-222, 334-353, 404-407`，`symbolsQuickAccess.ts:70-79, 91-105, 138-205`）。
- 我方：F12/Shift+F12 总是打开顶部居中列表（`semi_code_editor.dart:1555-1595`）；列表固定 8 项、无输入框、无空态（`:1627-1689, 1737-1801`）；`DocumentSymbol.children` 存在但只渲染顶层（`:1693-1708`）；无结果静默返回（`:1567, 1703`）；工作区符号只在提交查询后调用 provider 并立即关闭查询栏（`:1490-1511`），转换时丢弃 `name/kind/containerName`（`:1504-1507`），最终只显示“第 x 行/URI”（`:1675-1679`）。
- 分类：picker 替代 peek 已在 `status.md:188-189` 声明（C）；固定 8 项/无过滤/丢弃符号名是 A；单结果直达与 peek 是 B。

### 6.8 [P1][A/B] Code Action 与 Rename 缺命令执行、禁用/首选/空态、预填/校验

- 上游 Code Action：过滤 `disabled`、识别 preferred；无可用操作显示 “No code actions available”；菜单按 kind 分组、显示 disabled 文案与快捷键（`codeAction.ts:82-86`，`codeActionCommands.ts:92-93, 120-122`，`codeActionMenu.ts:44-49, 67-80`）。
- 我方：`CodeAction` 只有 title/kind/edit，没有 `disabled/preferred/command`（`code_action.dart:16-28`）；只显示前 8 项、无过滤（`semi_code_editor.dart:1390-1443`）；无操作静默返回（`:1364`），command-only action 无法表达/执行。
- 上游 Rename：用 `loc.text` 预填当前符号名并选中一部分；拒绝空/同名；支持 rejectReason 与预览（`renameWidget.ts:437-441, 496-499, 566-578`，`rename.ts:295-313`）。
- 我方 Rename：只把当前选区文本填入输入框（`semi_code_editor.dart:1002-1010`），无选区时 F2 打开空输入框；提交时 trim 并静默丢弃失败（`:1030-1047`），无 prepareRename、错误提示或预览。

### 6.9 [P1][A] 右键菜单固定 6–7 项，不移动光标，无快捷键/子菜单/边缘避让/键盘入口

- 上游：右键时若点击位置不在选区内，先把光标移到点击位置；支持 Shift+F10/菜单键；菜单项动态构建、带分组/分隔线/子菜单/键位标签（`contextmenu.ts:120-138, 153-196, 231-242`）。
- 我方：`_showContextMenu` 只保存指针坐标（`semi_code_editor.dart:922-924`），不改 selection；菜单只有撤销/重做/剪切/复制/粘贴/全选（`:954-986`）；只有 `onPointerDown` 的第二键入口（`monaco_editor_view.dart:1170-1173`）；菜单直接以指针坐标定位，无视口边缘翻转（`semi_code_editor.dart:3456-3460`）。

### 6.10 [P1][B] 浮层交互控件不可键盘聚焦、无读屏语义、无焦点环

- 上游：查找按钮是带 label 的 `SimpleButton`，查找栏根节点 `role="dialog"`，输入框有 `focusBorder`，补全列表有 listbox/option 语义。
- 我方：查找按钮、picker 行、补全行、右键项都是 `GestureDetector + Text`，没有 Semantics/Focus/按钮角色（`semi_code_editor.dart:1223-1248, 1410-1414, 1762-1765, 2900-2905, 931-951`）；所有输入框 `InputBorder.none`（`:1262-1267`）；只有编辑区根节点有 Semantics（`:3211-3217`）。

### 6.11 [P1][A] Inline completion 忽略 `range/filterText`，ghost text 直接叠在后缀上

- 上游：通过 `ghost-text-hidden`/替换范围隐藏或覆盖原文本，并以 after injected text 渲染（`ghostTextView.ts:303-339`）。
- 我方：`MonacoInlineCompletion` 有 `range`/`filterText`（`inline_completion.dart:8-20`），但只取 `items.first`（`semi_code_editor.dart:2461-2477`），渲染忽略这两个字段，只在 caret 位置叠斜体 `Text(item.insertText)`（`:2594-2617`）；接受也从当前 caret 直接插入（`:2530-2553`）。光标行已有后缀时会重叠；多行 ghost text 不参与行高/换行布局。

### 6.12 [P1][A] EditableDiff：hunk 导航不滚动定位，采用按钮叠在代码第 1 列

- 上游：hunk toolbar、gutter 操作与 F7/Shift+F7 导航执行接受/回退/定位（`diffEditor.contribution.ts:32-58`，`commands.ts:171-225`）。
- 我方：“上一个/下一个”只修改 `_hunkIndex`，不滚动（`editable_diff_editor.dart:301-306`）；采用按钮通过 contentWidget 放在 `(line, 1)`（`:254-288`），渲染在文本之上，会盖住每行首字符；编辑态双栏没有 spacer 行，行不对齐（`:375-419`）。spacer 已在文件头声明 C，但导航不滚动、按钮遮挡是 A。

### 6.13 [P2][A] Hover 固定在下方且不可交互

- 上游：按上下空间选择 `ABOVE/BELOW`；鼠标按下隐藏 hover；多 participant 合并（`contentHoverWidget.ts:326-345`，`contentHoverController.ts:138-147`，`contentHoverComputer.ts:77-95`）。
- 我方：hover 固定画在行下方（`semi_code_editor.dart:3016-3019`），整块 `IgnorePointer` 无法选中文本/点链接（`:3021-3024`）；只有鼠标离开位置才清空（`:2974-2988`）；`HoverService` 命中首个 provider 即返回（`hover.dart:44-66`）。

### 6.14 [P2][A/B] SignatureHelp 无手动触发键、无重载切换、不显示参数文档；`Ctrl+Shift+Space` 被补全逻辑吞掉

- 上游：`Ctrl+Shift+Space` 手动触发；Up/Down 切换重载；显示当前参数文档与重载计数（`parameterHints.ts:79-85, 117-140`，`parameterHintsWidget.ts:214-223, 240-241`）。
- 我方：只在内容变化后 100ms 自动查询（`semi_code_editor.dart:603-604, 1803-1808`）；不渲染 `ParameterInformation.documentation`（`:1875-1930`）；当前 `Ctrl+Shift+Space` 会被 `_handleSuggestKeyEvent` 的 `Ctrl+Space` 分支吞掉并触发补全（`:2764-2776`）。

### 6.15 [P2][B] 折叠控件、括号匹配高亮、颜色装饰器和链接状态未完成

- 折叠：只有宿主传入的静态 `collapsedRegions`，无 gutter 折叠按钮/点击展开（`semi_code_editor.dart:105, 221, 564`）。
- 括号匹配：只有彩虹着色，无匹配高亮/选择匹配括号。
- 颜色装饰器：仅转成 underline 装饰，没有色块与取色器（`semi_code_editor.dart:670-675`；`status.md:206` 已声明 C）。
- DocumentLink：统一固定 `0x4DA3FF` 下划线，无 tooltip/hover/active 状态（`:676-681`；`document_link.dart:8-16` 的 tooltip 未用）。

---

## 7. 选项体系

### 7.1 [P0][A] 默认外观选项与上游不一致

| 选项 | 上游默认（VS Code 1.148 / Monaco 0.57） | 我方默认（`editor_options.dart`） | 我方消费点 |
|---|---|---|---|
| `fontSize` | macOS **12**，其他平台 14（`fontInfo.ts:239-241`） | 14（`:26`），`SemiCodeView` 另为 13 | 度量/绘制 |
| `bracketPairColorization.enabled` | **true**（`textModelDefaults.ts:13-16`） | **false**（`:39`） | `semi_code_editor.dart:555` |
| `minimap.enabled` | **true**（`editorOptions.ts:3581-3583`） | **false**（`:44`） | `semi_code_editor.dart:3466` |
| `stickyScroll.enabled` | **true**（`editorOptions.ts:3294-3296`） | **false**（`:48`） | `semi_code_editor.dart:3271` |
| `renderWhitespace` | 枚举，默认 **`selection`**（`editorOptions.ts:6779-6782`） | `bool`，默认 **false**（`:46`） | `semi_code_editor.dart:3243` |
| `fontFamily` | 平台字体串（`fontInfo.ts:226`） | `null` → `'monospace'` + 回退栈 | `semi_code_editor.dart:323-325, 530-532` |
| `readOnly` | false | false | — |
| `lineHeight` / `letterSpacing` / `tabSize` / `insertSpaces` / `wordWrap` / `scrollBeyondLastLine` / `lineNumbers` / `showIndentGuides` / `showCurrentLine` / `mouseWheelZoom` | 0 / 0 / 4 / true / off / true / on / true / 'line' / false | 一致或布尔近似 | — |

其中 `wordWrap: on` 的实际语义错误见 2.13；`lineNumbers` 只支持 bool，缺少 `relative/interval` 与 `lineNumbersMinChars` 等（`editorOptions.ts:4029-4045, 6584-6588`）；`rulers` 只支持 `List<int>`，不能带颜色（上游可以是数字或 `{column, color}`，`editorOptions.ts:4111-4136`）。

> **Monaco standalone 默认值覆盖（已核实）**：`monaco-editor-core/esm/vs/editor/editor.api.js:12-15` 把 `wrappingIndent` 默认设为 `none`、`glyphMargin` 设为 `false`、`autoIndent` 设为 `advanced`、`overviewRulerLanes` 设为 `2`。因此 `glyphMargin` 的默认值（false）与我方一致，不属于默认值差异；`autoIndent` 的上游默认是 `advanced`（不是 `full`），我方仍需实现五值枚举（见 3.9）；`wrappingIndent` 和 `overviewRulerLanes` 我方尚未实现。审计其余“默认值相反”的结论（`bracketPairColorization`、`minimap`、`stickyScroll`、`renderWhitespace`、macOS 字号）不受这组覆盖影响。

### 7.2 [P1][B] 26 个字段 vs 上游 180 个 option key，高影响力选项整族缺失

我方 `MonacoEditorOptions` 只有 26 个字段（`editor_options.dart:24-50`），上游 `editorOptions.ts` 有 180 个 key（见 `docs/monaco_parity/options.md`）。缺失的高影响分组：

- **导航/编辑**：`wordSeparators`（写死 `usualWordSeparators`，`cursor_movement.dart:77, 357`）、`multiCursorModifier`（写死 Alt，`monaco_editor_view.dart:832-846`）。
- **光标**：`cursorStyle`、`cursorBlinking`、`cursorSmoothCaretAnimation`、`cursorWidth`、`cursorHeight`、`cursorSurroundingLines`；目前只存在于 widget 参数，且 `SemiCodeEditor` 未透传（实际永远 line + blink + 宽 2）。
- **折叠**：`folding`（默认 true）、`showFoldingControls`、`foldingStrategy`、`foldingHighlight`、`foldingMaximumRegions`；无折叠选项，也没有折叠 gutter。
- **查找**：`find.seedSearchStringFromSelection`（默认 `'always'`）、`find.findOnType`、`find.loop`；我方只在存在非空单行选区时预填（`semi_code_editor.dart:761-796`），无选区时光标处单词不会填入。
- **补全/提示**：`suggest.*`、`inlineSuggest.*`、`quickSuggestions*`、`parameterHints`、`inlayHints.*`、`semanticHighlighting`。
- **显示/滚动**：`padding.top/bottom`、`renderLineHighlight` 四模式、`renderLineHighlightOnlyWhenFocus`、`matchBrackets`、`selectionHighlight`、`occurrencesHighlight`、`smoothScrolling`、`fastScrollSensitivity`、`mouseWheelScrollSensitivity`、`scrollBeyondLastColumn`。
- **模型/缩进**：`detectIndentation`（默认 true）、`trimAutoWhitespace`（默认 true）、`largeFileOptimizations`；我方不会按文档探测缩进。
- **可访问性**：`ariaLabel`（默认 "Editor content"）、`accessibilitySupport`、`accessibilityPageSize`、`tabFocusMode`；`SemiCodeEditor` 用独立 `semanticLabel` 参数代替。

### 7.3 [P1][A] 值域校验、zoom 联动、tabSize 回退不一致

- 无值域校验：`fontSize` 上游 6..100、`lineHeight` 0..150、`letterSpacing` -5..20、`wordWrapColumn` ≥1（`editorOptions.ts:2154-2160, 3483, 6577-6579, 7042-7045`）；我方直接存原值（`editor_options.dart:26-33`）。
- zoom 语义见 2.15；`SemiCodeView` 不能缩放。
- `tabSize` 回退：controller 把 `<=0` 当 1（`monaco_editor_controller.dart:1170, 1194, 1920`），编辑器缩进把 `<=0` 当 4（`semi_code_editor.dart:3090`）。

### 7.4 [P2][A] `readOnly` 只有布尔，缺 `domReadOnly` / `readOnlyMessage` / `aria*`

- 上游把 `readOnly`（默认 false）、`domReadOnly`（false）、`readOnlyMessage`、`ariaLabel` 分开（`editorOptions.ts:6431-6432, 6738-6741, 6191-6193`）。
- 我方只有 `bool readOnly`（`editor_options.dart:25`），命令门 `if (readOnly && !entry.allowReadOnly) return false;`（`monaco_editor_controller.dart:2213`）加输入桥开关；没有只读提示、DOM 级只读分离或 aria 选项。

### 7.5 [P2][A] 文档与代码漂移

- `docs/monaco_editor_api.md:252` 声称“默认构造与 Monaco 默认值对齐”，实际 fontSize/minimap/bracketPairColorization/stickyScroll/renderWhitespace 均不对齐（`glyphMargin` 的 false 与 Monaco standalone 覆盖后的默认值一致，已核实）。
- `docs/monaco_editor_api.md:255-259` 把 `scrollBeyondLastColumn`、`cursorStyle`、`cursorWidth`、`cursorBlinking`、`scrollbar`、`padding`、`wordSeparators`、`mouseWheelScrollSensitivity`、`renderLineHighlight` 列为“批 1（M1–M2）”字段，但 `MonacoEditorOptions` 当前没有这些字段。
- `docs/monaco_parity/status.md:31` 仍写“右键菜单 未开始”，而代码已有基础菜单；`:214-216` 把 EditableDiff 的“hunk 导航/采用/隐藏未变更区”标为已完成，但文件头注释明确写着 accept/reject 与 hide-unchanged 尚未实现，实际采用按钮也存在遮挡问题。
- `status.md` 勾选的“多光标粘贴 / cursorUndo / 键盘列选择 / 多光标交互”与本报告 3.1、3.6、4.4、4.5 不符，建议重新校准。

---

## 8. 已声明的有意简化（C 类，简列）

这些在代码注释或 `docs/monaco_parity/status.md` 中已有声明，不是“隐瞒的差异”，但会影响观感：

- 轻量 minimap（采样行条 + 滑块，不渲染字符/语法色；`editor_minimap.dart:1-6`）。
- overview ruler 只汇总 marker 与 find 标记，不是通用装饰轨道（`semi_code_editor.dart:716-744`）。
- sticky scroll 按缩进启发式、最多 3 行、纯文本（`semi_code_editor.dart:3080-3137`）。
- whitespace 是 all-or-nothing 的字符替换（`editor_viewport.dart:281-283`）。
- 括号彩虹着色不区分字符串/注释（`bracket_pair_colorizer.dart:11`）。
- content/overlay widget 为简化实现（`monaco_content_widget.dart:3-6`）。
- IME preedit 直接写文档（`text_input_bridge.dart:5-8`）。
- 词分类器跳过 `Intl.Segmenter`（`word_character_classifier.dart:5-8`）。
- smart select 只做 word → 行 → 含换行行 → 文档（`status.md:129`）。
- 只读 diff 已支持双栏/内联与对齐预览，但 EditableDiff 编辑态无 spacer、无 accept/reject 完整流程（`editable_diff_editor.dart:1-6`）。
- snippet 镜像/transform、semantic tokens 增量/修饰符、多模型/配置/存储/通知服务、snippet 占位符镜像等仍未完成（`status.md` 未勾选项）。
- 没有命令面板 / peek view；picker 是替代方案（`status.md:188-189`）。
- 没有 `defineTheme` / `setTheme`；宿主直接构造 `SemiCodeTheme`（`docs/monaco_editor_api.md:288`）。

---

## 9. 审计文件

### 我方（只读）

- `lib/src/monaco/controller/editor_options.dart`、`monaco_editor_controller.dart`、`cursor_movement.dart`、`cursor_collection.dart`、`clipboard.dart`
- `lib/src/monaco/input/text_input_bridge.dart`、`flutter_keymap.dart`、`flutter_clipboard.dart`
- `lib/src/monaco/commands/default_keybindings.dart`、`keybinding.dart`、`context_key_service.dart`
- `lib/src/monaco/editor_view/*.dart`（`monaco_editor_view.dart`、`semi_code_editor.dart`、`semi_code_view.dart`、`editor_gutter.dart`、`editor_scrollbar.dart`、`editor_minimap.dart`、`editor_viewport.dart`、`editor_line.dart`、`editor_line_metrics.dart`、`editor_glyph_margin.dart`、`editor_layer.dart`、`editor_layer_metrics_bridge.dart`、`editor_row_window.dart`、`editor_row_source.dart`、`editor_lines_viewport.dart`、`view_model.dart`、`view_layout.dart`、`lib_text_metrics.dart`、`monaco_builtin_themes.dart`、`textmate_code_theme.dart`、`syntax_highlighter.dart`、`bracket_pair_colorizer.dart`、`selection_geometry.dart`、`caret_animation.dart`、`monaco_content_widget.dart`、`monaco_overlay_widget.dart` 等）及 `editor_view/layers/*`
- `lib/src/monaco/textbuffer/document.dart`、`word_character_classifier.dart`、`selection.dart`（局部）
- `lib/src/monaco/find/find_controller.dart`
- `lib/src/monaco/language/*.dart`（hover、completion、signature_help、code_lens、inlay_hint、inline_completion、document_symbol、workspace_symbol、code_action、rename、document_link）
- `lib/src/monaco/diff/editor/*`
- `docs/monaco_parity/status.md`、`docs/monaco_editor_api.md`、`docs/monaco_parity/options.md`

### 上游（VS Code 1.148.0）

- 配置/度量：`src/vs/editor/common/config/editorOptions.ts`、`fontInfo.ts`、`editorZoom.ts`、`src/vs/editor/common/core/misc/textModelDefaults.ts`、`src/vs/editor/common/core/editorColorRegistry.ts`、`src/vs/platform/theme/common/colors/*.ts`
- 主题：`src/vs/editor/standalone/common/themes.ts`、`standaloneTheme.ts`、`browser/standaloneThemeService.ts`
- 视图：`src/vs/editor/common/viewLayout/{viewLayout,linesLayout,viewLineRenderer}.ts`、`browser/viewParts/{viewLines,viewCursors,lineNumbers,currentLineHighlight,indentGuides,glyphMargin,rulers,minimap,overviewRuler}/*`
- 输入/鼠标：`src/vs/editor/common/cursor/*`、`browser/controller/{mouseHandler,pointerHandler,dragScrolling}.ts`、`browser/view/viewController.ts`、`browser/coreCommands.ts`
- 命令/contrib：`src/vs/editor/contrib/{find,suggest,hover,parameterHints,contextmenu,gotoSymbol,quickAccess,codeAction,rename,codelens,inlayHints,colorPicker,links,bracketMatching,folding,stickyScroll,inlineCompletions,diffEditor,multicursor,linesOperations,wordOperations,comment,cursorUndo,smartSelect,clipboard,caretOperations}/browser/*`
- `src/vs/editor/browser/widget/codeEditor/editor.css`、`src/vs/editor/browser/widget/diffEditor/*`
- Monaco 0.57 打包产物：`monaco-editor/node_modules/monaco-editor-core/esm/vs/editor/common/config/fontInfo.js`、`editorOptions.js`、`standalone/common/themes.js`

---

## 10. 未覆盖与风险

- 全部为静态源码对照，**未真机/截图/golden 验证**；字体度量、DPI、闪烁时序、缩放节奏、拖拽自动滚动速度需实机确认。
- 未审计 `lib/src/monaco/diff/editor` 的全部主题色与几何细节（仅抽查）；未逐一核对所有 overlay 的边框/选中色。
- 未验证移动端软键盘/IME、死亡键、AltGr、长按、选区手柄，以及 Flutter 默认 `TextEditingShortcuts` 与编辑器 `Focus` 的竞争。
- 未逐行验证 Document/PieceTree 内部撤销/选区映射实现（撤销分组结论基于 `Document` 对外语义与 `getOrCreateEditStackElement` 推导）。
- 未审计 `monaco-editor` 0.57 打包产物与 VS Code 1.148 的逐文件 diff；除默认值抽查外均以 VS Code 源码为准。
- 未评分性能（例如每帧 caret ticker `setState` 整个视图、每次滚动重建整棵视图、内容变化即请求 suggest 的 provider 压力）——不属于本次“外观与行为”结论，但值得单独排查。
- 未覆盖无障碍（Semantics）实现细节与屏幕阅读器输出；仅确认浮层交互控件缺少语义。
