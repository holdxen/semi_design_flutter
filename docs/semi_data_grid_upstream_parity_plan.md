# SemiDataGrid × Glide Data Grid：上游对齐计划

- **对照基线**：本地 Glide Data Grid `6.0.4-alpha25`（HEAD `0875d78c`）。
- **目标范围**：`SemiDataGrid` + `SemiDataEditor`（含内置 renderer、浮层、滚动条、控制器与扩展契约）。
- **明确不做**：默认主题改用 Glide 固定色板；画布复选框改成 Glide 的几何/勾线样式（保留 SemiCheckbox 外观）。
- **原则**：按“可观察行为 → 视觉绘制 → API 语义 → 平台适配 → 可选扩展包”的顺序小步合入；每一批改动先补测试，再改实现，并在 `docs/semi_data_grid_glide_parity.md` 勾掉对应条目。

> 本文中的 `F:` 相对 `lib/src/semi_data_grid/`，`G:` 相对上游仓库的 `packages/core/src/`。

## 当前进度（2026-12-16）

- **Phase 1：完成**。默认行高 34、`enableGroups` 自动推导、selected sprite 用上游 `white`；已补 3 个回归用例。
- **Phase 2：完成（除有意差异）**。已对齐 Text hover 指示、URI 链接态、Protected、RowID、Number 分隔符、Loading 随机序列与颜色、Bubble 无障碍截断、Drilldown 缩略图/测量/阴影、Image 的 `imageEditorOverride`、Markdown 内置预览、`markdownViewBuilder` 钩子与 `onMarkdownLinkTap` 链接回调；并补对应像素/行为测试。
- **Phase 2 待定**：Text 编辑/删除同步 `displayData` 是否保留（计划中的“待确认”项，目前保留）。
- **Phase 3：完成**。焦点环改为上游 `highlightRegions` 的 1px 混合色 `solid-outline`，补齐 `splitRectIntoRegions` / `hugRectToTarget` 与 5/3 虚线；冻结阴影改固定黑色并加入 200ms 透明度过渡（`smoothScrollX/Y` 时即时切换）；编辑浮层改 2px 圆角、上游三层阴影和 60ms 淡入。
- **Phase 4：基本完成**。`trapFocus` 已从编辑器透传；`drawFocusRingMode: SemiDrawFocusRingMode.noEditor` 已实现并有测试；`getBounds(null, null)` 含表头与滚动偏移；`getMouseArgsForPosition` 改回原始坐标并另留 business 版本；追加行列改为一帧检查 + 50/150/350ms 退避（500ms 截止）；`emit` 的 copy/paste 经核对与上游一致；`scrollTo` 支持 cell/px 目标、padding、`hAlign/vAlign`、轴向与 `behavior: smooth` 动画（像素级对齐需 `smoothScrollX/Y: true`）；剪贴板新增可注入 `writeHtml` 平台钩子；粘贴不再强制依赖 `getCellsForSelection`；浮层支持 `isOutsideClick`；异步取数的 `SemiCancellationSignal` 已核对存在；`onCellFocused` 仅由无障碍焦点触发（已有语义动作测试）。待继续：`damage/updateCells` 局部刷新（Flutter 整层重画限制）。
- **Phase 5**：未开始（系统滚动条、出站拖放、真机读屏验收均属平台/验收项）。
- **Phase 6：部分完成**。自定义 renderer 的 `onPaste` 已保留 `lastUpdated/style/cursor/activationBehaviorOverride`；新增 `SemiRenderStateProvider` 与 `SemiDrawCellArgs.drawState/setDrawState`，支持按格持久化绘制状态；`drawPrep/deprep` 列内复用钩子已接；行分组新增 `SemiRowGroupingApi` 并支持裸整数组简写；`cells` 扩展包已实现 `spinner`、`star`、`tree-view`、`user-profile`、`button`、`sparkline`、`range`、`tags`、`date-picker`、`dropdown`、`article`（article 编辑器为简化版）。待继续：`links`、`multi-select` 与 `source` 扩展包。

---

## Phase 0：锁定基线与回归网

**目的**：避免“改了一处、另一处漂移”，并让每一项对齐都有可复现的验收。

1. 把本计划每一项映射成：
   - 一个 Flutter 测试（优先 `test/semi_data_grid_test.dart`；绘制类用 `PictureRecorder` / `RepaintBoundary.toImage` 做像素探针）；
   - 一条上游证据（文件 + 行号）；
   - 一条 parity 文档条目。
2. 增加两类通用探针，避免每个用例重复造轮子：
   - **Canvas 像素探针**：在固定尺寸、固定主题的 `PictureRecorder` 上调用 painter，读取指定像素，断言颜色/描边宽度/圆角/下划线；
   - **几何探针**：对 `getBounds`、`scrollTo`、`drawFocusRing`、`mouseArgsForPosition` 直接断言返回值与可见区域。
3. 建立回归命令：

```sh
flutter test test/semi_data_grid_test.dart \
  test/semi_data_grid_resize_repaint_test.dart \
  test/semi_data_grid_scrollbar_test.dart
```

4. 约定：每批改动单独提交；涉及 breaking change 的批次在提交说明里写清迁移方式。

**产出**：对齐清单（可直接加在 parity 文档末尾）；测试辅助函数。

---

## Phase 1：默认值与最小可见差异（先做，影响面最大）

### 1.1 默认行高 32 → 34

- 改 `F:data_editor/semi_data_editor.dart` 的 `rowHeight` 默认值为 `SemiRowHeight.fixed(34)`，对齐 `G:data-editor/data-editor.tsx:897`。
- 现有测试中大量用例显式依赖 32；凡是断言像素/行位置的用例，显式传入 `rowHeight: const SemiRowHeight.fixed(32)`，不要隐式依赖默认值。
- 验收：不传 `rowHeight` 时首行高度为 34；传入 32 时行为不变。

### 1.2 `enableGroups` 自动开启

- 上游按 `columns.some(c => c.group !== undefined)` 自动开启（`G:data-editor/data-editor.tsx:1131`）。
- 将 `SemiDataEditorProps.enableGroups` 改为可空（默认 `null`），内部计算 `effectiveEnableGroups = enableGroups ?? columns.any((c) => c.group != null)`。
- 所有读取点统一改成 effective 值：`_headerHeight`、传给 `SemiDataGridProps.groupHeaderHeight` / `enableGroups` 等（`F:data_editor/semi_data_editor.dart:3577,3956`）。
- 允许显式 `false` / `true` 覆盖，保持 Flutter 侧已有的显式控制能力。
- 验收：列配置带 `group` 且未传 `enableGroups` 时，出现分组表头；显式 `false` 时仍可关闭。

### 1.3 Selected sprite 的背景色

- Flutter 目前在 `SemiSpriteVariant.selected` 用 `theme.bgCell`，上游硬编码 white（`G:internal/data-grid/data-grid-sprites.ts:36`）。
- 改回 `Color(0xFFFFFFFF)`；在暗色主题下记录这是一次有意的上游对齐，而非主题缺陷。
- 验收：选中状态 sprite 的底色像素为 white。

### 1.4 更新文档

- parity 文档中“默认尺寸与列分组 **部分**”改成已对齐，并补测试名。

**工作量**：约 1 天。**风险**：默认行高变化会让既有截图/几何测试失败，需逐项改成显式参数。

---

## Phase 2：内置单元格 renderer 的绘制对齐

统一路径：`F:cells/` + `F:internal/data_grid/render/`；每个 renderer 补“Canvas 像素探针”和必要的 `measure` 断言。

| 项 | 当前差异 | 需要做的改动 | 验收 |
| --- | --- | --- | --- |
| Text hover | Flutter 填满整格、无圆角、用 `bgCellMedium`、不设文本光标；上游是圆角文本胶囊、默认 `textDark` 10% 透明、`overrideCursor("text")` | 在 `drawEditHoverIndicator` 中按文本 measure 计算胶囊矩形；实现 `fullSize` 的 inset 几何；圆角取 `theme.roundingRadius ?? 4`；颜色用 `hoverEffectTheme?.bgColor ?? textDark.withOpacity(0.1)`；把 `overrideCursor("text")` 接进 `SemiDrawCellArgs` | 像素探针断言圆角/背景色；hover 时 cursor 为 text；`fullSize` 与普通模式几何各一例 |
| URI | Flutter 始终用 `linkColor` + 下划线；上游只有 `hoverEffect === true` 为 link 色，下划线只在悬停到链接文本上时绘制 | 将 `draw` 拆成“普通文本”和“hovered link”两分支；按链接文本命中区域判断 hover；普通态使用 `textDark`、无下划线；保留现有 `onClickUri`/`onSelect` 命中逻辑 | 悬停前/后、`hoverEffect` 开/关、左右/居中对齐各一例；点击链接外文本不触发 |
| Protected | Flutter 斜线填充 + 单星；上游 12 个星号、固定 measure 108 | 按 `G:cells/protected-cell.tsx:17` 重画 12 个星号；补 `measure: () => 108`；线宽/端点样式按上游 | 像素探针：无斜线、出现 12 个星号；measure 返回 108 |
| RowID | Flutter `textMedium` 左对齐；上游 `textLight` 且遵循 `contentAlign` | 改用 `drawTextCell` / `theme.textLight`，透传 `contentAlign` 与截断逻辑 | 左/中/右对齐像素探针；颜色断言 |
| Number | 千分位仅支持 bool/空串，不支持自定义分隔符字符串 | 对齐上游 number cell 的字符串分隔符与空串语义；补数据模型和 paste/delete 用例 | 自定义分隔符、关闭千分位、删除清空 |
| Loading | 颜色/随机序列未逐位对齐 | 按上游 loading-cell 的色板与序列生成方式重写绘制；随机源可注入以便测试 | 固定随机种子下颜色序列逐像素断言 |
| Drilldown | 未绘制缩略图、按文本宽度 measure、无阴影 | 接入 `imageLoader` 在格内绘制缩略图；按图片尺寸测宽；补边框/阴影 | 有图/无图/加载中/多胶囊像素探针 |
| Image 浮层 | 缺少 `renderImage` / `imageEditorOverride` 等价入口 | 在 image renderer 的 `provideEditor` 上增加可选自定义构建回调，默认沿用现有 `PageView`；允许替换编辑 UI | 自定义编辑器可替换默认 UI；默认路径不回归 |
| Markdown 浮层 | 显示原文（4 行截断），无 `markdownDivCreateNode` | 选择 Markdown 渲染方案（引入依赖或内置最小解析器）；非编辑态渲染 HTML/Markdown，编辑态仍用 `SemiGrowingEntry`；接出可扩展的渲染钩子 | 粗体/列表/链接/代码块/4 行截断的渲染探针；编辑↔预览切换 |
| Bubble 无障碍字符串 | 没有上游的 10,000 字符封顶 | 在 `getAccessibilityString` 合并逻辑加 10,000 封顶，与上游 `makeAccessibilityStringForArray` 一致 | 超长数组字符串长度断言 |
| Text 的 `displayData` 同步 | Flutter 在编辑/删除时同时写 `displayData`，上游只写 `data` | **待确认**：若要求严格 API 对齐，改为只写 `data`；若保留显示正确性，则在文档中列为有意差异。建议最后单独决策，不与本批混改 | 明确决策并落文档 |

**建议批次**：先 Text/URI/Protected/RowID（改动小、风险低），再 Drilldown/Image/Markdown（需要数据与资源接线），最后 Number/Loading/Bubble。

**工作量**：约 3–5 天。**风险**：Markdown 依赖选型；Drilldown 需要把 `imageLoader` 传进 renderer 绘制链。

---

## Phase 3：焦点、高亮、冻结阴影与编辑浮层

### 3.1 焦点环与高亮环

- 删除/停用 painter 里额外的 `_drawFocusRing`（`F:internal/data_grid/render/semi_data_grid_painter.dart:1271`）；上游高层的焦点通过 `highlightRegions` 的 `solid-outline` 区域绘制（`G:data-editor/data-editor.tsx:1240`）。
- `_drawHighlightRings` 对齐上游：
  - 线宽统一为 1（当前 Flutter 是 2）；
  - `solid-outline` 颜色按上游 `blend(blend(color, borderColor), bgCell)` 混色；
  - 虚线节距 5/3（当前 6/4）；
  - 范围跨冻结列/冻结行、跨视口时按 `splitRectIntoRegions` + `hugRectToTarget` 拆段/裁剪，不能整段覆盖冻结区。
- 保留高层 `drawFocusRing` 开关语义：开启时给当前 anchor cell 加焦点区域，多格选区另有 `highlightRange`。
- 验收：
  - 单格焦点：只出现一圈 1px 混合色描边；
  - 多格选区：range 外框与 anchor 焦点环分别存在，不重叠加粗；
  - 冻结列/行、部分出屏的 highlight region 均正确裁剪；
  - 删除 `_drawFocusRing` 后低层 `SemiDataGrid` 的 `drawFocus` 仍只影响选中底色。

### 3.2 冻结区阴影

- 阴影颜色改为上游固定 `rgba(0,0,0,0.2)`（`G:internal/data-grid/data-grid.tsx:1888`），不再用 `theme.textDark`。
- 实现 200ms 的透明度过渡；上游在 `smoothScrollX/Y` 为 true 时不加 transition。建议把 X/Y 阴影从 painter 中拆成独立 overlay widget，用 `AnimatedOpacity`/`AnimationController` 控制，避免每帧重画全表。
- `opacityY` 的 `absoluteOffsetY` 上游按固定 32 计算（`G:internal/data-grid/data-grid.tsx:1881`），Flutter 用当前行高；这是“上游 bug vs Flutter 改进”的确认点，默认建议保留按行高计算并在文档注明，若要逐字对齐则复刻 32。
- 验收：滚动过冻结边界时阴影出现/消失；颜色和时长像素/行为测试。

### 3.3 编辑浮层样式

- 外框圆角固定为 2px（不跟随 `theme.roundingRadius`），对齐 `G:internal/data-grid-overlay-editor/data-grid-overlay-editor-style.tsx`。
- 阴影按上游 `0 0 0 1px accent` + `0 0 1px rgba(62,65,86,.4)` + `0 6px 12px rgba(62,65,86,.15)`，不再用 Semi 的 focusBorder/elevatedShadow。
- 增加 60ms 淡入；补齐 `max-height: calc(100vh - targetY - 10)` 的等价约束。
- 保留现有文本测宽和 `max-width: 400` 逻辑。
- 验收：浮层四角半径 2px；淡入动画可测；不同 target 靠近底部时浮层不越界。

**工作量**：约 2–4 天。**风险**：阴影动画涉及 painter 结构；焦点环删除可能影响现有依赖额外 ring 的测试。

---

## Phase 4：交互、控制器与 API 语义

### 4.1 `trapFocus` 与 `drawFocusRing: "no-editor"`

- `SemiDataEditorProps` 增加 `trapFocus`（默认 false），传入 `SemiKeyHandler`（字段已存在：`F:data_editor/semi_key_handler.dart:90,155`）。
- `drawFocusRing` 增加 `"no-editor"` 等价能力：建议引入 `SemiDrawFocusRingMode`/sealed 类型，同时保留 bool 构造的兼容转换；编辑浮层打开时把 `highlightFocus` 和 `drawFocus` 同步关闭。
- 验收：打开编辑器时当前格焦点环消失；`trapFocus: false` 时 Tab 不锁定，true 时锁在网格内。

### 4.2 `onCellFocused` 语义

- 当前 Flutter 高层在选区移动时就回调（`F:data_editor/semi_data_editor.dart:316,2100`），上游 `DataEditorProps` 把该 prop 从透传中排除（`G:data-editor/data-editor.tsx:146`），底层 `DataGrid` 只从无障碍焦点触发。
- 方案 A（严格对齐）：从 `SemiDataEditorProps` 移除 `onCellFocused`，需要选区回调的调用方改用 `onGridSelectionChange`；低层保留 `SemiDataGridProps.onCellFocused`。
- 方案 B（兼容）：保留字段但标记 deprecated，语义改成仅无障碍焦点触发，并写迁移说明。
- 建议先做方案 B 并同步文档，下一大版本再移除。

### 4.3 控制器方法补齐

- `scrollTo`：补齐上游 `ScrollToFn` 形态——支持列/行 cell 或 px、方向、`paddingX/Y`、`hAlign/vAlign`、`behavior`；保留现有 `(col, row, axis)` 便捷重载或做适配层。见 `G:data-editor/data-editor.tsx:700-712`、上游实现 `:1524`。
- `getBounds`：无参时返回滚动内容矩形（含滚动偏移，相对视口）；单格时维持 canvas-local 但需明确坐标系文档。对齐 `F:data_editor/semi_data_editor.dart:545` 与上游 `:4007`。
- `getMouseArgsForPosition`：补可选 event 参数；返回原始（含 row marker）坐标，若继续保留“剥离标记”的 Flutter 扩展则另起方法，不要混用上游语义。
- `appendRow`/`appendColumn`：上游指数退避最多 500ms；Flutter 固定 10 帧（`F:data_editor/semi_data_editor.dart:1444-1586`）改为退避轮询，并允许 `behavior` 参数。
- 验收：控制器每个方法都有几何/时序探针；行标记偏移与冻结列下坐标正确。

### 4.4 `emit`、剪贴板与局部刷新

- `emit(copy/paste)` 走与快捷键相同的 `onKeyDown`/keybindings 路径（当前直接调用内部 `_copy/_paste`，`F:data_editor/semi_data_editor.dart:2712`）。
- 剪贴板写入增加平台可扩展的 HTML 通道；默认仍写 `text/plain`，自定义平台可实现 HTML。
- `updateCells`/`damage(cells)` 做局部脏区刷新：painter 增加 cell 级 damage 集合，语义树只刷新对应节点；避免整视口 `_scheduleRefresh`（`F:internal/data_grid/semi_data_grid.dart:260-270`）。
- 异步 `getCellsForSelection` 增加可取消信号等价物（例如 `SemiCancellationToken` + `cancel()`），并保留当前“旧请求不覆盖新结果”的代际保护。
- 验收：damage 后只重绘目标区域（绘制计数断言）；取消后晚到回调不写剪贴板；paste 被 `keybindings.paste: false` 与 `onKeyDown` 拦截。

**工作量**：约 3–5 天。**风险**：控制器坐标系和 `scrollTo` 签名是 breaking change；局部刷新影响 painter 缓存/语义刷新正确性，需要大量回归。

---

## Phase 5：平台能力的等价实现

这些在 Web 上依赖浏览器对象，Flutter 只能定义等价 API；目标是行为等价，不是逐行移植。

### 5.1 系统级滚动条

- 当前是自绘 overlay（`F:internal/scrolling_data_grid/semi_data_grid_scrollbar.dart`）。
- 增加“系统/平台滚动条”模式：使用 Flutter `Scrollbar` 或平台自适应实现，支持拖动、轨道点击、滚动时淡入、触屏隐藏；保留 overlay 作为默认或可配置项。
- 验收：桌面鼠标/触控板拖动；滚动位置与自绘滚动条一致；语义滚动 action 不回归。

### 5.2 出站拖放

- 上游 `isDraggable` / `onDragStart` 依赖浏览器 `DataTransfer` 和截图拖影；Flutter 提供等价入口：由调用方返回 feedback widget，内部用 `Draggable`/`LongPressDraggable` 承载，坐标按业务列剥离；保留入站 `DragTarget` 现有实现。
- 验收：从网格拖出可触发 `onDragStart`；拖影由调用方提供；落在外部 `DragTarget` 的坐标正确。

### 5.3 真机无障碍验收

- 语义树逐格焦点已具备；补 VoiceOver/TalkBack 的手工验收脚本（可见格、冻结列、冻结尾行、语义滚动、激活后的选区变化）。
- 将 `onDidGainAccessibilityFocus` 与真实焦点/选区同步，写回归测试或至少一份验收记录。

**工作量**：约 2–4 天 + 真机测试时间。

---

## Phase 6：扩展契约与可选包

### 6.1 自定义单元格契约

- 补 `drawPrep` / `deprep`、每格 `drawState`、`overrideCursor` 在自定义 renderer 上的等价能力。
- `SemiCustomRenderer.onPaste` 重建时保留 `lastUpdated/style/activationBehaviorOverride`（当前会丢）。
- 验收：自定义 renderer 的 prep 只跑一次/每格；paste 重建后原始字段保留。

### 6.2 `cells` 与 `source` 包

- `cells` 的 13 个 renderer（dropdown、multi-select、date picker 等）与 `source` 的 5 个数据适配器是上游独立扩展包，不阻塞 core 对等。
- 建议按“最常用 3 个 → 其余”分批：每批先补数据模型/测量/命中/粘贴/编辑器契约，再补视觉；每批单独测试与文档。
- 验收：每个 renderer 至少覆盖 draw/measure/onPaste/provideEditor；每个 source hook 覆盖数据更新与行数变化。

**工作量**：较大，建议单独排期；若目标是 core 行为/像素对齐，可先不启动。

---

## 明确不做/不移植

- 默认主题改用 Glide 固定色板：保留 SEMI 主题派生。
- 画布复选框改为 Glide 样式：保留 SemiCheckbox 绘制（几何/命中已对齐，不改视觉）。
- `initialSize`：Flutter 由 `LayoutBuilder` 获取约束，不存在上游 0×0 首帧空窗，无需等价入口。
- 浏览器 DOM 专属机制（portal 宿主、`DataTransfer` 本身、CSS transition 引擎）以等价 Flutter 机制替换，不追求逐个 DOM 节点一致。

---

## 执行顺序与验收清单

1. **Phase 1** → 默认行高/分组/sprite；修正现有测试夹具。
2. **Phase 2** → 单元格 renderer：先 Text/URI/Protected/RowID，再 Drilldown/Image/Markdown，再 Number/Loading/Bubble。
3. **Phase 3** → 焦点/高亮、阴影、浮层样式。
4. **Phase 4** → trapFocus/focusRing、控制器、emit/剪贴板、局部刷新。
5. **Phase 5** → 滚动条、出站拖放、真机无障碍。
6. **Phase 6** → 自定义契约、`cells`/`source`。

每完成一项：

- [ ] 代码改动 + 对应回归测试通过；
- [ ] 像素/几何探针或手工验收记录；
- [ ] `docs/semi_data_grid_glide_parity.md` 对应条目从“部分/缺失”改为“已覆盖”并写明测试名；
- [ ] 若存在有意保留的差异，写进文档的“仍存差异”并给出理由。
