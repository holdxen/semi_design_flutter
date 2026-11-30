# Monaco → 真正 Flutter 组件：组件化移植计划

> 状态：规划（未开始实现）
> 决策（已确认）：
> 1. 第一阶段范围：**编辑器核心（M0–M5）**；Diff/Multi-Diff 与移动端后续（M6/M7）。
> 2. 渲染路线：**自绘 RenderObject（RenderBox + TextPainter + CustomPainter）**。
> 3. 平台优先级：**桌面优先（macOS/Windows/Linux）**，并**包含 Flutter Web**。

---

## 1. 现状与前提

- `lib/src/monaco/**` 是 1:1 移植的 **纯 Dart 引擎**（无任何 `package:flutter` 引用）；
  `base/browser/dom.dart` 为 **DOM 影子载体**，不接 `dart:html`。
- 已有可复用逻辑：TextModel、ViewModel、Tokenization、Decorations、Commands、Keybinding、
  Language Services、Diff、inlineCompletions 等（约 1611 个文件已 tested）。
- `editor/browser/viewParts/**`（34 个）为 DOM 渲染部件，**不直接复用**，按"渲染语义"用 Flutter 重写。
- 结论：**引擎不动 → 新增 Flutter 适配/渲染层（新包）驱动引擎**。

---

## 2. 架构（三层）

```
lib/monaco_flutter/                # 新包（Flutter 组件层）
  controller/   MonacoEditorController / Options / Theme / Commands
  widget/       MonacoEditor(StatefulWidget) / MonacoEditorState
  render/       RenderMonacoEditor + 各 painter/layer
  input/        InputAdapter / TextInputBridge(IME) / Keyboard / Mouse / Touch
  overlays/     OverlayCoordinator + ghostText/suggest/hover/inlay/find/peek
  services/     ThemeBridge / KeybindingBridge / Clipboard / ContextMenu / A11y / Scroll
  host/         IMonacoHost（引擎与 Flutter 的唯一接缝）/ ViewportCoordinates
  engine/       EngineBinding / TextModelAdapter / ViewModelAdapter
↑ 仅通过 IMonacoHost 调用
lib/src/monaco/**                  # 既有引擎（保留、勿改渲染语义）
```

`IMonacoHost`（核心接缝，示例签名）：
```dart
abstract class IMonacoHost {
  Size get viewportSize;
  double get lineHeight;            // 来自字号/行高配置
  TextMeasurement measureText(String text, int startLine, TextStyle style);
  Offset positionToViewport(Position pos);   // 行/列 → 像素
  Position viewportToPosition(Offset px);    // 像素 → 行/列（命中测试）
  void requestFrame();
  void revealPosition(Position pos, RevealType type);
  void showOverlay(OverlayRequest req);
  void setImeEnabled(bool enabled);
  // ...焦点/剪贴板/主题/无障碍等最小原语
}
```

---

## 3. 里程碑与文件级任务（M0–M5）

### M0 契约与底座（1–2 周）
- [x] `host/i_monaco_host.dart`、`host/viewport_coordinates.dart`
- [~] `engine/engine_binding.dart`（当前为 `InMemoryEngineBinding` 桩；TextModel/ViewModel 订阅接入 → M2）
- [x] `controller/monaco_editor_controller.dart`（text/language/selection；undo/executeCommand → M2/M3）
- [x] `controller/monaco_editor_options.dart`、`monaco_theme.dart`
- [x] `widget/monaco_editor.dart`（骨架）
- 验收：可创建/销毁、空视口渲染、widget test 通过。**已通过（7 项测试）**。

### M1 只读渲染（3–4 周）
- [x] `render/monaco_editor_render_object.dart`（视口虚拟化、滚动、命中区域）
- [x] `render/monaco_editor_painter.dart` + `layers/text_layer.dart`
- [x] `render/line_layout_cache.dart`（行宽缓存 + 版本失效）
- [x] `layers/gutter_layer.dart`（行号）、`current_line_layer.dart`、`selection_cursor_layer.dart`、`minimap_layer.dart`（占位）
- [x] `services/scroll_bridge.dart`
- [x] `render/viewport_math.dart`（可见行窗口/内容高度，纯函数可测）
- 验收：golden 逐像素（多主题/字号）→ **待补 golden 基线**；10 万行滚动 ≥55fps（桌面/Web）→ **待基准测试**。
- 状态（M1 已完成基础实现）：只读虚拟化渲染可用；鼠标滚轮/触控板/拖拽滚动、键盘导航（方向/翻页/Home/End）、
  行号槽、当前行高亮、选区/光标、minimap 占位；`RenderMonacoEditor` 命中测试（像素↔行列）。
  测试：`test/monaco_flutter_m1_test.dart`（12 项）+ M0（7 项）全绿。

### M2 可编辑 + IME（4–6 周）
- [x] `input/text_input_bridge.dart`（裸 `TextInputClient` 桥 + composition 状态机，选定方案）
- [x] `input/ime_composition.dart`（预编辑区间跟踪）、`input/editing_value_diff.dart`（值差分）
- [x] `input/keyboard_adapter.dart`（独立类：方向/选区扩展/撤销重做/全选/复制剪切粘贴 + `EditorClipboard` 抽象）
- [x] `input/mouse_adapter.dart`（独立类：点选/拖选/双击选词；只读态拖拽滚动）
- [x] 选择/复制粘贴/撤销重做接入：撤销重做 + 剪贴板 + 点选/拖选 + 多光标（Alt+↑/↓ 增删、Alt+点击；多光标编辑/撤销/渲染）
- [x] `input/input_adapter.dart`（`InputAdapter` 聚合 keyboard + mouse）
- 验收：选择/撤销/粘贴 e2e 已在 **Chrome(Web)** 通过（M1/M2/多光标/适配器/IME 矩阵）；中文/日/韩 IME 以逻辑矩阵回归覆盖，**真机 IME 仍待人工验收**。
- 状态（M2 完成度）：可编辑；裸 `TextInputClient` 驱动平台文本输入，预编辑合并为单次撤销；
  撤销/重做、全选、复制/剪切/粘贴、焦点自动开关、caret 矩形上报；多光标（Alt+↑/↓、Alt+点击）；
  键盘/鼠标/IME 事件已抽独立适配器。**Web(Chrome) 全量测试通过。** 点击光标已在 pointer-down 立即定位（避开双击仲裁 ~300ms 延迟）。
  测试：`monaco_flutter_m2_test.dart`(20) + `_m2_adapters`(5) + `_m2_multicursor`(7) + `_m2_ime_matrix`(5) = **37 项全绿**（VM 与 Chrome 均通过）。

### M3 命令 / 键位 / 菜单（3–4 周）
- [x] `controller/editor_command.dart`（`EditorCommand` / `EditorCommandRegistry` / `EditorCommandContext` + `standard()`）
- [x] `controller/keybinding.dart`（`KeyBinding` / `KeybindingRegistry` + `standard()`；mod=⌘/Ctrl 折叠）
- [x] `input/clipboard.dart`（`EditorClipboard` 抽象 + `PlatformEditorClipboard`）
- [x] 命令接入：`controller.executeCommand(id)` + `controller.commands.register(...)`；键盘适配器优先经 keybinding→command 分发（可扩展）
- [x] `services/context_menu_bridge.dart`（右键上下文菜单，命令驱动、按 `canRun` 启用/禁用）
- [x] 查找交互：`find/search_model.dart`（纯文本/正则/大小写/全词）、`find/find_controller.dart` + `overlays/find_bar.dart`（⌘/Ctrl+F 开关、上一/下一、匹配高亮层 `find_highlight_layer.dart`）
- 验收：快捷键/命令/查找回归用例全绿 → 已通过（`monaco_flutter_m3_test.dart` 8 + `monaco_flutter_find_test.dart` 8，VM + Chrome）。
- 状态（M3 完成）：命令系统 + 可扩展键位 + 右键菜单 + 查找交互已落地；自定义命令可注册并按键/菜单触发。

### M4 装饰与高级视图部件（3–5 周）
- [x] `render/decorations.dart` + `layers/decoration_layer.dart`（整行 / 行内范围背景）
- [x] `layers/indent_guides_layer.dart`（缩进参考线，按 tabSize）
- [x] `layers/overview_ruler_layer.dart`（右侧概览标尺：装饰标记 + 当前行）
- [x] `layers/bracket_pairs_layer.dart`（括号配对高亮，光标邻接括号）
- [x] 折叠：`FoldingRegion` + `setFoldingRegions/collapse/expand/toggleFold`；`visibleLines` 可见行映射；渲染按可见行虚拟化（内容高度/命中测试同步）；行号槽 chevron + 点击折叠。**修复**：chevron 改为自绘三角（不依赖字体字形）、独立 14px 图标命中区（点行号不再误折叠）、只读模式也可折叠；**延迟修复**：pointer-down 立即折叠（不再等 `onTapUp` 的双击仲裁 ~300ms），并跳过聚焦/IME
- [x] sticky scroll（`layers/sticky_scroll_layer.dart`，按折叠区间夹紧作用域表头）
- [x] minimap 实体化增强（逐行条形 + 装饰 overview 标记 + 视口框）；**点击/拖动滚动**
  （点击按视口比例跳转、拖动滑块保持抓取偏移，光标不动；测试
  `monaco_flutter_minimap_interaction_test.dart` 4 项）
- 验收：装饰 golden + 折叠/粘性滚动交互测试 → 折叠/括号/sticky/minimap 交互用例已通过；golden 待补。
- 状态（M4 完成）：装饰层 / 缩进参考线 / 概览标尺 / 折叠 / 括号配对 / sticky scroll / minimap 增强 已落地。
  测试：`monaco_flutter_m4_test.dart`(5) + `monaco_flutter_folding_test.dart`(3)，VM + Chrome。

### M5 语言特性 / IntelliSense（4–6 周）
- [x] 语法高亮：可插拔 `SyntaxHighlighter` 接口 + `SimpleRegexHighlighter` 默认实现；`TextLayer` 按 token 着色；`controller.setHighlighter(...)`
- [x] 覆盖层：`suggest`（`SuggestState` + `layers/suggest_layer.dart`，上下选择/接受）、`hover`（`HoverInfo` + `layers/hover_layer.dart`）、`inlay hints`（`InlayHint` + `layers/inlay_hints_layer.dart`）
- [x] ghost text（inline completion 预览）：`layers/ghost_text_layer.dart` + `controller.setGhostText(...)`（复用 inline completions 语义）
- [x] 无障碍：编辑器外层 `Semantics(label:'Code editor', hint:'N lines', textField:true)`
- 验收：suggest/hover/inline 交互测试；与引擎 model 状态一致 → 高亮/ghost/suggest/hover/inlay 交互用例已通过（VM + Chrome）。
- 状态（M5 完成）：语法高亮 + ghost text + suggest/hover/inlay 覆盖层 + 基础无障碍 已落地。
  测试：`monaco_flutter_m5_test.dart`(8)。

### 后续（本阶段外）
- [x] **M6 Diff（基础）**：`diff/diff_model.dart`（行级 LCS）+ `DiffEditorController` + `DiffEditor`（左右双栏；删除红 / 新增绿高亮）
- [x] **M6 Multi-Diff**：`diff/multi_diff.dart`（`FileDiffEntry`/`MultiDiffModel` 汇总）+ `diff/multi_diff_editor.dart`（多文件列表，逐文件头部 +added/-removed + 双栏 diff）
- [x] **M7 slice1**：触摸长按选词（`MouseAdapter.onLongPress`）+ 性能缓存（`widestLineLength` 按内容版本缓存、`visibleLines` 按内容/折叠版本缓存）
- [x] **M7 slice2**：选择手柄（`layers/selection_handles_layer.dart`，`options.showSelectionHandles`）+ 性能基准回归（10 万行 viewport math / 可见行缓存）
- [x] **M7 slice3**：滚动惯性（`services/scroll_inertia.dart` + `Ticker` 接线，只读态拖拽 fling）+ 使用文档 `docs/monaco_flutter_usage.md`
- [x] **M7 slice4 发布打包**：`example/lib/pages/monaco_editor.dart` 演示页（已登记到示例侧栏「编辑器」）+ 根 `pubspec.yaml` 描述更新
- 状态：M6 单文件 + 多文件 Diff 均已落地（`monaco_flutter_m6_test.dart` 8）。
  M7：`monaco_flutter_m7_test.dart`(7)（VM + Chrome）；示例页 `example` 分析通过。

### 质量收尾
- [x] **golden 像素基线**：`test/monaco_flutter_golden_test.dart` + `test/goldens/*.png`（light / dark / selection+decoration）
- [x] **真机 IME 验收清单**：`docs/monaco_flutter_ime_checklist.md`（人工执行待填）
- [ ] 10 万行真实帧率基准（需实机 profiler）

---

## 4. 测试策略
- 引擎：沿用现有 1611 文件单元测试（保持绿）。
- 组件：golden（主题/字体/缩放/RTL）、widget 交互测试。
- 集成：桌面三平台 + Flutter Web 的输入/滚动/选择。
- 性能基准：10 万行、长行、频繁键入、minimap、折叠。
- IME 专项矩阵：中文（拼音候选）、日文、韩文、组合取消。

## 5. 风险与对策
| 风险 | 对策 |
|---|---|
| IME/组合输入（桌面/Web 差异大） | 隐藏输入桥 + composition 状态机 + 专项矩阵 |
| 文本 shaping/连字/RTL | 第一阶段限定特性；依赖 TextPainter |
| 大文件性能（尤其 Web/CanvasKit） | 行虚拟化 + 行缓存 + 分层重绘 + 按需 tokenize |
| 覆盖层定位 | 统一 ViewportCoordinates 坐标层 |
| 与引擎 carrier 事件耦合 | IMonacoHost 最小原语隔离，UI 不直接调 carrier |
| Flutter Web 文本测量差异 | 统一 TextPainter 测量层，Web 基准单独跟踪 |

## 6. 预估
- M0–M5（桌面 + Web 核心编辑器）：**约 16–25 周（1–2 人）**。
- 关键路径：M1 渲染虚拟化 → M2 IME/选择。
- 可提前交付：M1 完成即可发布"只读代码查看器"。

## 7. 立即可做的收尾（与本计划并行）
1. 复验 HEAD `255f6284d` 的 batch919–924（未经独立复验）。
2. 处理未提交 WIP `base/browser/ui/inputbox/inputBox.dart`（补测试或回退）。
3. 在 M0 开始前冻结"引擎 API 冻结清单"，避免渲染层反复改接口。

### 视觉对齐 V1（Monaco 真实主题/布局）
- [x] 主题桥接：`theme/monaco_theme_bridge.dart` 读取引擎 `vs / vs_dark`（`IStandaloneThemeData` 的 colors + token rules）→ `MonacoTheme` + `tokenColors`；`MonacoEditorController` 默认使用 `MonacoThemeBridge.light()`（即 Monaco `vs`）
- [x] 布局常数：`lineNumbersMinChars` / `lineDecorationsWidth` / `glyphMargin` / `glyphMarginWidth` + `gutterWidthFor(...)`（Monaco 风格行号槽宽度）
- [x] 字体：新增 `letterSpacing` 注入 `textStyle`
- [x] 高亮颜色：`TextLayer` 优先使用主题 `tokenColors[scope]`（keyword/string/comment/number）
- [x] **V1b**：`ScopeRegexHighlighter`（keyword/type/variable/constant/number/string/comment/operator scope）+ `FunctionSyntaxHighlighter` 接缝（可插入移植 Monarch lexer 的 scope 输出）；`fontFamilyFallback` Monaco 风格字体栈
- 说明：移植引擎的 Monarch lexer 需语言定义（仓库未自带语言包），故以可插拔接缝提供，接入具体语言 tokenizer 时无需改渲染层
- [x] **V2**：光标闪烁（Ticker，聚焦时）、圆角选区（`roundedSelection`）、当前行边框（`showCurrentLineBorder`）、空白符渲染（`renderWhitespace`：空格点 / Tab 箭头）
- [x] **V3 真·移植 tokenizer**：`render/monarch_highlighter.dart` 使用引擎的 `monarchCompile.compile` + `MonarchTokenizer`（最小服务桩）+ 内置 Dart 语言定义，产出真实 token scope（keyword/type/constant/number/string/comment/variable/operator/delimiter）；`TextLayer` 依 scope 取主题色
- [x] **V4 minimap**：按 token 着色的缩放字符块。**修复**：改为固定迷你行高（1.5–3px）+ 随滚动偏移的窗口 + 固定字符宽裁切；
  之前“把全文拉伸/压缩到 minimap 高度 + 按全文最长行缩放字符宽”的算法错误（短文件变稀疏小点、长行整体缩成细线），已移除
- [x] **V5 suggest/hover 用 SemiPopover**：受控 `visible` + `trigger: custom`，锚定光标处（1x1 anchor）；suggest 列表项点击接受，键盘 ↑/↓/Enter/Esc 导航；移除 Canvas 自绘弹层
- [x] **V6 JS/TS Monarch 定义**：`MonarchHighlighter(languageId: 'javascript' / 'typescript')` 复用移植 lexer，产出 keyword/type/string/number/comment/variable/operator/delimiter scope
- [x] **V7 多语言（移植定义直连）**：新增 `render/monarch_language_registry.dart`，
  接入 37 门语言的**真实 Monaco Monarch 定义**（Python/Java/Kotlin/Scala/Go/Rust/
  C/C++/C#/Swift/Ruby/PHP/Lua/Perl/R/Julia/Shell/PowerShell/Bat/SQL/GraphQL/
  Markdown/HTML/CSS/SCSS/LESS/YAML/XML/INI/Dockerfile/Clojure/Elixir/F#/VB/Solidity
  + Dart/JS/TS），支持别名与 lexer 缓存；`TextLayer` 支持复合 scope 的逐级回退
  取色。修复了移植定义实际跑起来暴露的两处引擎缺陷：
  ① 三元素短规则 `[regex, 'token', '@next']` 的 `IShortActionCarrier` 未处理；
  ② 翻译后的 map 字面量按 key 排序，导致 `@default` 抢在 `@keywords` 前命中，
  以及 `start` 落到非 `root` 状态（定义补 `start: 'root'`，cases 中 default 后置）。
  测试：`monaco_flutter_languages_test.dart`(8)。
- [x] **V8 光标平滑移动**：`MonacoEditorOptions.cursorSmoothCaretAnimation`
  （默认 false，`cursorSmoothCaretAnimationDuration` 默认 120ms，ease-out）。
  渲染层缓存上一帧光标矩形，逐帧插值到新位置；滚动会取消动画；多光标只动画主光标。
  测试：`monaco_flutter_smooth_caret_test.dart`(4)。
- [x] **V9 Peek 视图**：`overlays/peek_view.dart` + `PeekState/PeekLocation`，
  `controller.showPeek/peekNext/peekPrevious/hidePeek`；在光标行下方展示只读迷你
  编辑器（语法高亮 + 目标行高亮），头部含 `n of m`、上一处/下一处/关闭，Esc 关闭并
  归还焦点。测试：`monaco_flutter_peek_test.dart`(5)。
- [x] **V10 布局/度量对齐**：`render/editor_layout.dart` 适配并调用引擎的
  `EditorLayoutInfoComputer.computeLayout`（glyph / 行号 / 折叠装饰 / contentLeft /
  minimap 宽度）；`render/text_measurement.dart` 实现 Tab 展开到制表位 + 基于
  `TextPainter` shaping 的列→x 映射与反查，CJK/emoji/组合字符/非等宽字体不再依赖
  `(column-1)*charWidth`；`charWidth`=数字 0 的 advance、`maxDigitWidth`=0–9 最宽值；
  折叠 chevron 移到 decorations 区并同步命中区。golden 已按新布局重生成。
  测试：`monaco_flutter_editor_layout_test.dart`(3) + `monaco_flutter_text_metrics_test.dart`(5)。
- [x] **V11 选项对齐（光标/字体/行号/当前行）**：`cursorStyle`（line / block /
  blockOutline / underline / lineThin / underlineThin）+ `cursorWidth`（0=自动，平滑光标
  动画同几何）；`fontLigatures`（liga/calt，接入 `TextStyle.fontFeatures`）；
  `relativeLineNumbers`（活动行绝对、其余为距离）；`renderLineHighlight`
  （none / gutter / line / all，默认 line，与 Monaco 一致不再默认染行号）。
  测试：`monaco_flutter_options_parity_test.dart`(5)；golden 同步更新。
- [x] **V12 接入移植算法（diff / find）**：`DiffModel.compute` 改用移植的
  `LegacyLinesDiffComputer`（内部走 `LcsDiff`/Myers + pretty-diff 后处理），
  不再自写 O(n·m) LCS；`SearchModel` 改用移植的 `TextModelSearch` +
  `SearchParams`（大小写/正则/多行/整词 `USUAL_WORD_SEPARATORS`/零长度匹配推进），
  并为 `ITextModelForSearch` 写了 controller 适配器。修复适配器把
  `EndOfLinePreference` 当字符码导致多行搜索用 NUL 分隔的真实 bug。
  测试：`monaco_flutter_find_diff_port_test.dart`(8)。
- [x] **V13 数据层接入移植 `TextModel`**：新增 `TextModelEngineBinding`（移植
  `TextModel` + `PieceTreeTextBuffer` + 最小服务桩），`EngineBinding` 增加
  `replaceRange`，controller 的单点编辑/多光标编辑改为**增量 applyEdits**（自下而上），
  不再每次按键 `setValue` 整篇重建；默认 binding 切换为 `TextModelEngineBinding`，
  EOL 读取归一为 LF。测试：`monaco_flutter_text_model_binding_test.dart`(5)。
- [x] **V14 滚动条（scrollbars）**：新增 `layers/scrollbar_layer.dart`（垂直 14px +
  水平 10px，尺寸/位置来自 `EditorLayoutInfo`），滑块按视口/内容比例定位，点击轨道
  跳转、拖动滑块滚动（保持抓取偏移），hover/拖动高亮、溢出时显示；minimap 与
  overview ruler 右移让出滚动条；命中滚动条不移动光标。测试：
  `monaco_flutter_scrollbar_test.dart`(4) + minimap 测试同步滚动条偏移。
- [ ] 后续：把 controller 的 undo/redo 委托给移植 `UndoRedoService`、接入模型
  decorations/folding；实机 profiler 帧率基准、word wrap
- 测试：全量 **127** 测试 VM 全绿，visual 17 项 + folding 6 项 + m2 21 项 Chrome 通过。
