# SemiDataGrid × Glide Data Grid：功能对照与缺口报告

**核对日期**：2026-12-16（上一版 2026-12-07）。**对照基线**：本地 Glide Data Grid `6.0.4-alpha25`（`0875d78c`）与 `semi_design_flutter`（`35b33a27d` + 本轮修复）。主对照是 Glide 包公开的 `DataEditor`（`DataEditorAll`）↔ Flutter `SemiDataEditor`；底层 `DataGrid` ↔ `SemiDataGrid` 单独核对。Glide 的底层 `DataGrid` 未从 core 包入口导出，因此底层差异是实现层对照，不一律算作高层公开 API 缺口。Glide 官方 `cells` / `source` 扩展包另计，不混入 core。

**验证口径**：对照公开类型、入口接线、实际消费点与测试。本轮除静态比对外，还用临时 widget 探针实测了回调坐标与浮层落点（探针已删除，未留在仓库）。**已覆盖**表示主路径有对应实现，不表示所有边界或像素完全一致；**部分**表示有对应入口或实现但行为不完整；**缺失**表示调用方没有可用的对应能力；**平台差异**表示无需照搬 Web 机制。证据中 `G:` 相对 Glide 仓库的 `packages/core/src/`，`F:` 相对 Flutter 仓库的 `lib/src/semi_data_grid/`。

**本轮已修复（附回归测试）**：启用 `rowMarkers` 时 `onCellClicked` / `onCellActivated`（指针） / `onItemHovered` / `onMouseMove` 的列号曾多 1（实测点击业务列 1 得到 `[2, 0]`），键盘激活后浮层曾落在相邻列；跨列 `span` 曾只对 `SemiTextCell` 平移；表头/组头悬停曾不进 `hoverInfo`，组动作命中曾拿行列索引当像素坐标；格子 `hoverX/Y` 曾传画布绝对坐标而非格内局部坐标；`_paste` 曾不校验 `keybindings.paste`；`onColumnMoved`/`onColumnProposeMove` 曾传 mangled 列且移动后不选中目的列；`touchMode` 曾恒为 false；填充柄曾用反了的填充/描边色且忽略 `outline`，也没有填充十字光标；Marker 拖柄与 NewRow `addIcon` 曾未实现；`getCellsForSelection` 缺少 `true` 简写；自绘表头拿不到 `spriteManager`；URI `onClickUri` 从不触发；Marker/NewRow 无固定测宽；组头 `Rename` 用字体图标而非 sprite；触屏无方向锁。全部已对齐上游并有新用例守护（见第 6 节）。

## 1. 结论

SemiDataGrid 已具备电子表格主体。自 11-25 版本后 19 个提交补上了公开控制器、受控选区、`validateCell`/`provideEditor`、搜索受控态与 prelight、图片加载器接线、滚动条 overlay、剪切清源、行标记粘贴坐标。**本轮修掉了行标记下的业务坐标一致性、跨类型 span 平移、表头/组头 hover、填充视觉、拖列语义、touchMode、低层开关透出、`getCellsForSelection: true`、URI 链接回调、单元格固定测宽与触屏方向锁**。剩余差异集中在出站拖放、系统级滚动条与真机读屏验收。

| 优先级 | 仍存在的差异 | 对用户的影响 |
| --- | --- | --- |
| P2 · 完整度 | 外部拖放、`initialSize`（`rightElement`/`rightElementProps` 已实现） | 需要把外部数据拖入的业务要自己实现 |
| P2 · 验收 | 语义树逐格焦点与 `onCellFocused` 已对齐，真机读屏仍待实测 | 需要设备验收 |
| P2 · 性能 | `damage/updateCells` 仍整视口重画 | 大表频繁局部更新时成本更高 |
| P3 · 扩展 | `cells` 13 个 renderer、`source` 5 个数据适配器 | 不阻塞 core 对等 |

## 2. Core 功能矩阵

| 能力 | 对照结果 | 证据（上游 → Flutter） |
| --- | --- | --- |
| 数据入口：`columns`、`rows`、`getCellContent` | **已覆盖**。 | `G:data-editor/data-editor.tsx:286,318,546` → `F:data_editor/semi_data_editor.dart:49,140,1791` |
| 视口虚拟化、固定/动态行高、冻结列和尾部数据行 | **已覆盖主路径**。`freezeTrailingRows + trailingRowOptions.sticky` 已按上游算式并入冻结行。 | `G:internal/scrolling-data-grid/scrolling-data-grid.tsx:121`、`G:data-editor/data-editor.tsx:4278` → `F:data_editor/semi_data_editor.dart:1340`、`F:internal/scrolling_data_grid/semi_scrolling_data_grid.dart:69` |
| 默认尺寸与列分组 | **已覆盖**。默认行高 34；`enableGroups` 未显式传入时按 `columns.some(c => c.group != null)` 自动开启，显式值仍可覆盖（上游没有该显式开关）。 | `G:data-editor/data-editor.tsx:897,1131` → `F:data_editor/semi_data_editor.dart:62,65,3582-3586,3965-3968` |
| 列宽、自动测宽、`grow`、拖动和双击边线重测 | **已覆盖主路径**。拖动指示线已接画笔并有像素断言；批量重测走控制器。调用方写回列宽仍需替换列表。 | `G:data-editor/use-column-sizer.ts:27,78`、`G:data-editor/data-editor.tsx:751` → `F:data_editor/semi_column_sizer.dart:99`、`F:data_editor/semi_data_editor.dart:2645`、`F:internal/data_grid/render/semi_data_grid_painter.dart:1114` |
| 表头、列组动作、图标、菜单、指示器、样式、自绘与高亮 | **已覆盖主路径**。表头点击、组头点击与菜单隔离、`preventDefault` 已接线且有测试；表头与组头的 hover 高亮、hover 位置、组动作 hover 已接通并有用例。`fixedShadowX/Y` 仅底层可配。 | `G:data-editor/data-editor.tsx:229–264,473,4230`、`G:internal/data-grid/data-grid.tsx:1184–1192,1332–1350` → `F:data_editor/semi_data_editor.dart:3170–3210`、`F:internal/data_grid/semi_data_grid.dart:1279–1311,1584–1590`、`F:internal/data_grid/render/semi_data_grid_painter.dart:678–683,911–917,1046–1068` |
| 行分组、折叠与数据索引 | **已覆盖**。有嵌套分组、折叠、导航/跨组选区、路径查询、行索引映射；新增 `SemiRowGroupingApi` 包装 row/item 映射与按路径更新；`groups` 支持裸整数简写并归一化为 `SemiRowGroup`；折叠状态仍需业务写回（与上游 `useCollapsingGroups` 扩展包一致）。 | `G:data-editor/row-grouping-api.ts:17–73`、`G:docs/examples/row-grouping.stories.tsx:75–115` → `F:data_editor/semi_row_grouping.dart` |
| 行标记、行/列/矩形/多范围选区、span、混合策略 | **已覆盖主路径**。受控 `gridSelection`、从真实事件读取的修饰键、四个鼠标回调的业务坐标、跨类型 `span` 平移都已对齐；越界选区自动清空。 | `G:data-editor/data-editor.tsx:368–409,494–510,969–1013,1373–1379`、`G:internal/data-grid/data-grid.tsx:1076–1092` → `F:data_editor/semi_data_editor.dart:947–975,1876–1975,2990–3015,3078`、`F:internal/data_grid/semi_types.dart:329–346` |
| 键盘导航、编辑激活、焦点样式 | **已覆盖**。方向键、Tab/Enter、Esc、键入编辑、快捷键已有；`activation` 已贯通浮层；`trapFocus` 已透传；`drawFocusRing` 除 bool 外新增 `SemiDrawFocusRingMode.noEditor`，浮层打开时关闭焦点高亮。 | `G:data-editor/data-editor.tsx:575–581,676–693,3447` → `F:data_editor/semi_key_handler.dart:90,155,473`、`F:data_editor/semi_data_editor.dart:2152–2166,4108` |
| 单格/批量编辑、删除、填充 | **已覆盖主路径**。有 `onCellEdited`/`onCellsEdited`、删除拦截、填充柄与方向配置、`onFillPattern` 可取消。 | `G:data-editor/data-editor.tsx:205–217,247–256,668–670` → `F:data_editor/semi_data_editor.dart:1590,2224,3341`、`F:data_editor/semi_key_handler.dart:832` |
| 编辑校验、覆写浮层编辑器 | **已覆盖高层入口**。`validateCell`（拒绝/改写）与 `provideEditor`（优先于 renderer）都已接到浮层，业务坐标转换有测试。 | `G:data-editor/data-editor.tsx:277–281,478,4321–4327` → `F:data_editor/semi_data_editor.dart:415–436,4091–4112`、`F:internal/data_grid_overlay_editor/semi_data_grid_overlay_editor.dart:123–159,204–219` |
| 编辑浮层容器与点击外部 | **已覆盖主路径/平台差异**。`isOutsideClick` 已接入（返回 false 可保持浮层打开）；Flutter 用 `Stack` 承载浮层，无 portal 宿主等价物。 | `G:data-editor/data-editor.tsx:660–665,698,4325` → `F:data_editor/semi_data_editor.dart`、`F:internal/data_grid_overlay_editor/semi_data_grid_overlay_editor.dart` |
| 批量取数 `getCellsForSelection` | **已覆盖主路径**。同步/异步回调（`FutureOr`，异步分支被 await）与 `true` 自动逐格读取都已支持——Dart 无 union，`true` 形态是 `getCellsForSelectionFromContent` 开关，越界格给 loading cell。`AbortSignal` 由 Flutter 的 `SemiCancellationSignal` 等价物承载，通过 `getCellsForSelectionWithSignal` 传入；编辑器销毁时 cancel，另有代际守卫保证旧结果不覆盖新结果。 | `G:data-editor/use-cells-for-selection.ts:7–67` → `F:data_editor/semi_data_editor.dart:1758–1800`、`F:internal/data_grid/semi_types.dart:190–222`、`F:data_editor/semi_data_editor_fns.dart:19` |
| 搜索：内置扫描、受控值/结果、导航与预亮 | **已覆盖主路径**。`searchValue` 驱动输入框，受控结果驱动计数/导航/prelight 高亮（有像素级测试），行标记坐标已剥离。 | `G:internal/data-grid-search/data-grid-search.tsx:111–161,183–199,321–348,491` → `F:data_editor/semi_data_editor.dart:751–871,3755`、`F:internal/data_grid/render/semi_data_grid_painter.dart:359–364` |
| 复制/粘贴格式与配置 | **部分**。有 TSV、带表头、HTML 解码与系统读取；系统写入默认仍是 `text/plain`，新增 `SemiClipboard.writeHtml` 平台钩子可转发 HTML；无布尔 `onPaste` 简写（回调返回 bool 可替代）；粘贴不再强制依赖 `getCellsForSelection`（与上游一致，单格/多格粘贴都可用）。`keybindings.paste: false` 现在会真正拦住粘贴。 | `G:data-editor/data-editor.tsx:637,3583,3640–3705,3772–3875` → `F:data_editor/semi_clipboard.dart:19–52,131–224`、`F:data_editor/semi_data_editor.dart:3378–3384,4066–4079` |
| 剪切源清除 | **已覆盖**。复制成功后才清源；`onDelete` 未配置→允许、`false`→不清、返回替代选区→按替代范围清；跳过只读；写剪贴板失败时不清理。 | `G:data-editor/data-editor.tsx:3879–3905` → `F:data_editor/semi_clipboard.dart:370–412`、`F:data_editor/semi_data_editor.dart:3341–3360`、`test/semi_data_grid_test.dart:2952–3090` |
| 行标记下的粘贴 | **已覆盖**。批量粘贴按标记偏移写入、末列不越界；单格粘贴读首数据列。 | `G:data-editor/data-editor.tsx:3695–3705,3723–3765` → `F:data_editor/semi_data_editor.dart:1727–1745,3378–3390`、`test/semi_data_grid_test.dart:3094–3146` |
| 增加行/列和尾行固定 | **已覆盖主路径**。行/列回调均可返回 `FutureOr` 并被 await，支持 `top/bottom/left/right/index`，等待尺寸增长后选中；`sticky` 计入冻结；等待策略为“一帧检查 + 50/150/350ms 退避，500ms 截止”。 | `G:data-editor/data-editor.tsx:221–225,291–302,1687–1793` → `F:data_editor/semi_data_editor.dart:1444–1586,1340` |
| 行/列内部拖动与拖动时自动滚动 | **已覆盖主路径**。列拖拽有 20px 预热、drop 预览与 `onColumnProposeMove`；两个回调现在都收业务列，移动完成后选中目的列。行拖拽与边缘自动滚动已有。 | `G:internal/data-grid-dnd/data-grid-dnd.tsx:13–79,366–455`、`G:data-editor/data-editor.tsx:2659–2680` → `F:data_editor/semi_data_editor.dart:3134–3160` |
| 跨组件拖放 | **入站已覆盖，出站平台差异**。`onDragOverCell`/`onDragLeave`/`onDrop` 接在 Flutter `DragTarget` 上，坐标按业务列剥离、同一格只报一次，对齐 `G:internal/data-grid/data-grid.tsx:1614–1673`。出站的 `isDraggable`/`onDragStart` 依赖浏览器 `DataTransfer` + 截图拖影，Flutter 需要调用方自己提供 `Draggable` 的 feedback，不做等价入口。 | `G:internal/data-grid/data-grid.tsx:188–211,1565–1669` → `F:internal/data_grid/semi_data_grid.dart:1766–1834`、`F:data_editor/semi_data_editor.dart:283–298` |
| Pointer 边界与取消 | **已覆盖主路径**。取消会通知 `onMouseUp(..., isOutside: true)` 收尾拖动/填充；移出释放与触屏滚动抢占有测试。 | `G:internal/data-grid/data-grid.tsx:1138–1186` → `F:internal/data_grid/semi_data_grid.dart:1402–1422`、`F:data_editor/semi_data_editor.dart:3560–3604` |
| 触屏、系统滚动条与滚动宿主 | **部分**。手指拖动+惯性+滚后抑制点击已有；`touchMode` 跟随最近一次指针类型（触摸时表头菜单会出现）；`preventDiagonalScrolling` 已实现（首个超过阈值的方向锁住整段手势）。滚动条为自绘 overlay（悬停/滚动淡入、拖动、轨道跳转）；`rightElement`/`rightElementProps`（sticky/fill）已实现；语义节点暴露 `scrollLeft/Right/Up/Down`（每步一列/一行，经 `onAccessibilityScroll` → `_applyScroll`），缺系统级滚动条。 | `G:internal/scrolling-data-grid/scrolling-data-grid.tsx:35–67`、`G:internal/scrolling-data-grid/infinite-scroller.tsx:204–285,329–372`、`G:internal/data-grid/data-grid.tsx:422,843` → `F:data_editor/semi_data_editor.dart:3695–3745,3795–3818`、`F:internal/data_grid/semi_data_grid.dart:1345–1355`、`F:internal/scrolling_data_grid/semi_data_grid_scrollbar.dart:1–239` |
| 无障碍 | **已覆盖主路径**。语义树按有效可见列与行几何建节点，每个格子节点带真实尺寸（100×32 级）与自己的可达焦点标记，`onDidGainAccessibilityFocus` 回报位置；根节点为滚动宿主，暴露四个 scroll action（已移除 `IgnorePointer`，其默认 `isBlockingUserActions` 会吞掉这些 action）；选中/只读/聚焦状态与 revision 刷新齐全。真机读屏仍需实测。 | `G:internal/data-grid/data-grid.tsx:1737–1856` → `F:internal/data_grid/semi_data_grid.dart:1040–1270` |
| 渲染缓存、局部刷新与大表性能 | **部分**。`shouldRepaint`/`RepaintBoundary`/文本缓存/视口绘制/图片窗口均有；`damage(cells)` 会刷新画笔与语义但**不消费格坐标**（整视口重画）；动态行高滚动总高度仍逐行累加。 | `G:internal/data-grid/data-grid.tsx:934–950`、`G:internal/data-grid/render/data-grid-render.ts:170–238` → `F:internal/data_grid/semi_data_grid.dart:240–324`、`F:internal/data_grid/render/semi_data_grid_painter.dart:34–76,1387–1439` |

### 2.1 本轮已修复的差异（附回归测试）与剩余差异

已修复项列在这里并标出守护它们的用例；保留的差异在下一张表。

| 场景 | 修复内容 |
| --- | --- |
| 行标记下四个鼠标回调列号 +1 | `onCellClicked` / `onCellActivated`（指针）/ `onItemHovered` / `onMouseMove` 统一经 `_businessArgs` 或就地减 `_markerOffset`，对齐 `G:data-editor/data-editor.tsx:2372,2429,2547,2808`。`renderer.onClick` 与 `onCellsEdited` 仍用 mangled 坐标，与上游一致。守护：`row markers keep mouse callbacks in business columns`（5 例）。 |
| 键盘激活后浮层落在相邻列 | `_reselectForKeyboard` 用 `getBounds(location.col + _markerOffset, row)`，与指针路径从 `a.bounds` 拿到的 mangled 边界一致（`G:data-editor/data-editor.tsx:3311`）。守护：同组的 `keyboard activation opens the overlay on the selection`。 |
| 跨列 `span` 只平移文本格 | 新增 `SemiGridCell.withSpan`，所有 11 种单元格实现它；`_readCellContent` 不再特判 `SemiTextCell`，对齐 `G:data-editor/data-editor.tsx:1373–1379`。守护：`row markers shift spans on every cell kind`。 |
| 表头/组头悬停不进 `hoverInfo` | 低层 `hoverInfo` 改为对 cell/header/groupHeader 都赋值，对齐 `G:internal/data-grid/data-grid.tsx:1332–1350`。守护：`header hover`（2 例）。 |
| 组动作命中用行列索引当像素坐标 | 组动作 hover 判定改用 `a.hoverPosition` 的画布坐标，对齐 `G:internal/data-grid/render/data-grid-render.header.ts:246`。 |
| 格内 hover 坐标传了画布绝对值 | 单元格 `hoverX/Y` 改为相对格子起点（`hoverInfo[1]` 本就是 `localEventX/Y`）；表头改为相对表头原点、菜单按钮判定再加回原点，对齐 `G:internal/data-grid/data-grid.tsx:1345`、`header.ts:559`。 |
| 自动滚动夹取列号少 1 | `_adjustSelectionOnScroll` 的上限改为 `_mangledColumns.length - 1`，对齐 `G:data-editor/data-editor.tsx:2845`。 |
| 粘贴不看 `keybindings.paste` | `_paste` 开头加闸门，快捷键 `Actions` 也走同一条路径（`G:data-editor/data-editor.tsx:3583`）。守护：`paste respects keybindings.paste: false`。 |
| 列拖动回调坐标与收尾 | 两个回调改收业务列，移动成功后 `setSelectedColumns(fromSingleSelection(endIndex))`，对齐 `G:data-editor/data-editor.tsx:2659–2680`。守护：`column moves report business columns and select the target`。 |
| `touchMode` 恒 false | `SemiDataGridProps.touchMode` 改为可空：null（默认）跟随网格自己的 `_lastWasTouch` 并在触摸/鼠标切换时重绘，非 null 由调用方钉住，对齐 `G:internal/data-grid/data-grid.tsx:422,843`。守护：`touchMode follows the last pointer kind`。 |
| 填充柄填充/描边反了、`outline` 无效 | 改为 accent 实心 + 仅 `outline > 0` 时在**外侧**描 `bgCell`，对齐 `G:internal/data-grid/render/data-grid.render.rings.ts:285–320`。守护：`a fillHandle outline is stroked outside the filled square`。 |
| 无填充十字光标 | 低层光标新增 `precise`（crosshair）态，`overFill || isFilling` 触发；编辑器把 `_fillHandlePressed` 作为 `isFilling` 传入并在按下时重绘，对齐 `G:internal/data-grid/data-grid.tsx:978–981`、`G:data-editor/data-editor.tsx:4290`。守护：`holding the fill handle shows the crosshair cursor`。 |
| 高层不转发 `imageLoader`/阴影 | 新增 `SemiDataEditorProps.imageWindowLoader`、`fixedShadowX`、`fixedShadowY` 并透传给网格。守护：`the editor forwards imageWindowLoader and shadow flags`。 |
| Marker 缺拖柄 | 补 `drawHandle` 的复选框右移 + hover 淡入 grip；`checkedboxAlpha` 按上游三分支实现。守护：`marker drag handle draws a grip`。 |
| NewRow 固定画 `+` | 有 `addIcon` 时改走 `spriteManager.drawSprite`（`alwaysShowIcon` 由 hint 决定），无图标才画两条 2px 圆头描线；并补 `measure: () => 200`，对齐 `G:cells/new-row-cell.tsx:5–58`。守护：`the new-row cell resolves addIcon through the sprite manager`。 |
| 缺 `getCellsForSelection: true` | 新增 `getCellsForSelectionFromContent` 开关，按 `getCellContent` 逐格取块、越界给 loading cell，对齐 `G:data-editor/use-cells-for-selection.ts:20–37`。守护：`getCellsForSelectionFromContent drives copy without a callback`。 |
| 自绘表头无 `spriteManager` | `SemiDrawHeaderArgs` 补 `spriteManager`，对齐 `G:internal/data-grid/data-grid-types.ts:41-58`。 |
| URI `onClickUri` 从不触发 | 补 `isOverLinkText` 命中（文字外扩 4px）、`onSelect` 阻止选格、`onClick` 触发回调，`needsHoverFor` 按 `hoverEffect` 判定，对齐 `G:cells/uri-cell.tsx:36–116`。守护：`a linky uri cell fires onClickUri on the link text`、`a plain uri cell never fires onClickUri`。 |
| Marker/NewRow 无固定测宽 | 分别补 `measure: 44` / `measure: 200`。守护：`the marker renderer measures 44`。 |
| 组头 `Rename` 用字体图标 | `SemiGroupAction` 新增 `sprite` 字段，编辑器改为 `sprite: 'renameIcon'`，画笔优先画 sprite、无 sprite 时回落 `IconData`，对齐 `G:data-editor/data-editor.tsx:1413`、`G:internal/data-grid/render/data-grid-render.header.ts:257`。 |
| 触屏无方向锁 | 新增 `preventDiagonalScrolling`：首个超过 touch slop 的方向锁住整段手势，后续只走该轴，对齐 `G:internal/scrolling-data-grid/infinite-scroller.tsx:218–233`。守护：`preventDiagonalScrolling locks the touch drag to one axis`。 |

仍存差异：

| 场景 | 具体差异与证据 |
| --- | --- |
| ~~`AbortSignal`~~ | 已由 `SemiCancellationSignal` + `getCellsForSelectionWithSignal` 对齐；另有编辑器内部代际守卫处理旧结果（`F:internal/data_grid/semi_types.dart:190–222`）。 |
| `initialSize` | 上游只是 `useResizeDetector` 在首次测量前的兜底，避免 0×0 时直接返回空（`G:internal/scrolling-data-grid/infinite-scroller.tsx:19,326-333`）；Flutter 由 `LayoutBuilder` 拿到约束，不存在这个空窗，因此不设等价入口。 |

## 3. Glide 的 9 个 DataEditorRef 方法逐一对照

`SemiDataEditorController` 已公开全部 9 项（`F:data_editor/semi_data_editor.dart:453–518`）。

| Glide 方法 | Flutter 现状 | 仍需补齐 |
| --- | --- | --- |
| `appendRow` | `appendRow(col, {openOverlay})`，await 消费者；先等一帧，再以 50/150/350ms 退避轮询，500ms 截止，行数增长后选中并开浮层。 | 已对齐上游 500ms 退避语义（Flutter 额外保留首帧检查）。 |
| `appendColumn` | 同上，支持 `left/right/index`。 | 同上。 |
| `updateCells` | 转 mangled 坐标后 `damage`，刷新画笔与语义。 | `damage` 不消费格坐标，整视口重画；语义按 revision 全量重建。 |
| `getBounds` | `(null, null)` 返回 `-scrollX/-scrollY` 起点、含表头与 `overscrollY` 的整个滚动内容；单格返回网格局部坐标。 | 已对齐上游“整个滚动区域”语义。 |
| `focus` | `gridController.focus()` → `FocusNode.requestFocus`。 | 上游优先恢复语义树逐格焦点；Flutter 只聚焦画布。 |
| `emit` | 5 个事件齐全；`delete`/fill 复用按键路径使 `onKeyDown` 可取消，`copy`/`paste` 直接调内部函数（与上游 `onCopy`/`onPasteInternal` 一致）；`cut` 刻意不提供（与上游 `EmitEvents` 一致）。 | 已对齐。 |
| `scrollTo` | 支持 cell/px 目标、`paddingX/Y`、`hAlign/vAlign`、轴向；像素级对齐依赖 `smoothScrollX/Y: true`；`behavior: smooth` 用 300ms easeInOut 动画。 | 已对齐；平滑曲线与浏览器原生实现不完全一致。 |
| `remeasureColumns` | 对每列异步 `_normalSizeColumn`。 | 与上游一致。 |
| `getMouseArgsForPosition` | 返回**原始**网格坐标（含行标记列）；剥离标记的版本另起 `getBusinessMouseArgsForPosition`。 | 已对齐上游坐标语义。 |

## 4. 内置单元格：13 种 renderer 的差异

| 单元格 | 已有能力 / 仍存差异 |
| --- | --- |
| Text | 绘制/换行/测宽/编辑/删除/粘贴齐；hover 已按上游绘制文本胶囊并设 `text` 光标；编辑与删除同步写 `displayData` 仍为 Flutter 有意差异（上游只写 `data`）。`G:cells/text-cell.tsx:9–63` ↔ `F:cells/semi_text_cell.dart:14–87` |
| Number | 删除可真正清空；千分位支持 `null`/`false`/自定义字符串，编辑器按上游透传。`G:cells/number-cell.tsx:12–63` ↔ `F:cells/semi_number_cell.dart:41–90`、`F:internal/data_grid/semi_types.dart:468–512` |
| Boolean | 接近：命中切换、删除、粘贴一致。`G:cells/boolean-cell.tsx:15–135` ↔ `F:cells/semi_boolean_cell.dart:9–188` |
| Bubble | 无障碍字符串按上游在 10,000 字符处截断。`G:common/utils.tsx:259–274` ↔ `F:cells/semi_misc_cells.dart:25–35,126` |
| Drilldown | 格内已绘制图片缩略图、按图片宽度测宽（+18）并按上游 `-4` 收尾；阴影用 `Canvas.drawShadow` 近似上游 9-slice 双层阴影，气泡高度按 em/lineHeight 计算。`G:cells/drilldown-cell.tsx:14–37,93–116,129–158,207–242` ↔ `F:cells/semi_misc_cells.dart:596–760` |
| Image | 格内缩略图与浮层 viewer 均已有；`imageEditorOverride` 已贯通到 `SemiEditorProps` 和 image renderer，未接的是上游 `renderImage`（DataEditor 本身也不传该 prop）。`G:cells/image-cell.tsx:8–116` ↔ `F:cells/semi_cell_registry.dart:20–110`、`F:cells/semi_cell_types.dart:383–420` |
| Loading | 颜色与按 JS 32 位 xorshift 生成的随机序列已对齐。`G:cells/loading-cell.tsx:7–53` ↔ `F:cells/semi_misc_cells.dart:143–191` |
| Markdown | 浮层预览已改为内置 Markdown 渲染（标题、列表、代码块、粗体/斜体/行内代码/链接样式），不再截断为 4 行；新增 `markdownViewBuilder` 等价于 `markdownDivCreateNode`；链接点击通过 `onMarkdownLinkTap` 回调交给业务处理（默认不自动打开外部）。`G:cells/markdown-cell.tsx:8–43` ↔ `F:cells/semi_misc_cells.dart:308–356`、`F:internal/data_grid_overlay_editor/private/semi_markdown_overlay_editor.dart`、`F:internal/data_grid_overlay_editor/private/semi_markdown_view.dart` |
| Protected | 12 个星号、`textLight`、固定测宽 108 已对齐。`G:cells/protected-cell.tsx:5–41` ↔ `F:cells/semi_misc_cells.dart:198–246` |
| RowID | 使用 `textLight` 并遵守 `contentAlign`。`G:cells/row-id-cell.tsx:7–35` ↔ `F:cells/semi_misc_cells.dart:252–310` |
| URI | **链接态已对齐**：`hoverEffect` 才用 `linkColor`；悬停到文字（外扩 4px）才画下划线并切 pointer，回调只在点击时要求 `onClickUri`；`onSelect` 阻止选格移动。`G:cells/uri-cell.tsx:41–154` ↔ `F:cells/semi_misc_cells.dart:363–490`、`F:cells/semi_cell_types.dart:74–82`、`F:internal/data_grid/semi_data_grid.dart:340–391` |
| Marker（内部） | 数字/复选框/`both`/`checkbox-visible` 分支齐；拖柄（复选框右移 + 6 个 2×2 grip 点）、`both` 下 hover 数字淡出、`measure: 44` 都已对齐。`G:cells/marker-cell.tsx:51–109` ↔ `F:cells/semi_misc_cells.dart:627–760` |
| NewRow（内部） | hover 底色、sprite `addIcon`、无图标时的两条描线加号、`measure: 200` 都已对齐上游。`G:cells/new-row-cell.tsx:5–58` ↔ `F:cells/semi_misc_cells.dart:679–790` |

renderer 未提供测量时列宽回退 150，与上游 `defaultSize` 一致（`F:data_editor/semi_column_sizer.dart:10–22`）。

### 4.1 自定义单元格契约

`SemiCustomCell` / `SemiCustomRenderer` 已有 `isMatch`/`onPasteData`/绘制/测宽/`onSelect`/`onClick`/编辑/删除/粘贴，`rendererLookup` 可覆盖内置或加自定义；`onPaste` 重建现在保留 `lastUpdated/style/cursor/activationBehaviorOverride`；`SemiDrawCellArgs` 新增 `drawState`/`setDrawState`，由网格级 `SemiRenderStateProvider` 按格持久化并触发重绘；`drawPrep/deprep` 已接（列内 renderer 切换时调用前一 prep 的 deprep，并携带 `font/fillStyle/renderer/deprep` 结果）。仍存：Flutter 无 Canvas 级字体/填充状态，`font/fillStyle` 仅作为值透传（`F:cells/semi_cell_types.dart`、`F:internal/data_grid/render/semi_draw_grid_arg.dart` ↔ `G:cells/cell-types.ts:16–124`）。

## 5. Glide `cells` 包与 `source` 包

13 个 `cells` renderer 已全部实现：`spinner`、`star`、`tree-view`、`user-profile`、`button`、`sparkline`、`range`、`tags`、`date-picker`、`dropdown`、`article`、`links`、`multi-select`。所有 `cells` 浮层编辑器已改用 Semi 组件（`SemiCheckbox`/`SemiInput`/`SemiButton`/`SemiSelect`/`SemiDatePicker`/`SemiTimePicker`/`SemiSlider`/`SemiTag`/`SemiIcon`），不再依赖 Material 控件。仍存的编辑器差异：`article` 是简化版 Markdown 文本编辑加只读预览，尚未对齐上游 Toast UI WYSIWYG；`multi-select` 用 SemiCheckbox/SemiTag 列表 + 自定义添加替代上游 react-select 下拉；`date-picker` 用 SemiDatePicker/SemiTimePicker 替代原生 HTML input。`source` 5 个适配器中已实现 `useMovableColumns`（`SemiMovableColumns`），其余 4 个（async data source、collapsing groups、column sort、undo redo）尚未实现。

## 6. 测试与验证

```sh
flutter test test/semi_data_grid_test.dart test/semi_data_grid_resize_repaint_test.dart \
  test/semi_data_grid_scrollbar_test.dart
```

**320 项全部通过**（修复前 289 项，累计新增 31 项回归用例）。另用一次性探针实测了回调坐标、浮层落点、光标链与语义树，探针文件已删除。

本轮新增的回归用例（全部通过）：

| 场景 | 用例 |
| --- | --- |
| 行标记下 `onCellClicked` 业务列 | `onCellClicked reports the business column` |
| 行标记下指针激活业务列 | `pointer activation reports the business column` |
| 行标记下 hover/move 业务列 | `onItemHovered and onMouseMove report business columns` |
| 行标记下键盘浮层落点 | `keyboard activation opens the overlay on the selection` |
| renderer 点击仍拿 mangled 坐标 | `a renderer click sees the mangled position` |
| 表头 hover 进入画笔并有局部坐标 | `a hovered header gets the hover position and highlight` |
| 组头 hover 进入画笔 | `group header hover reaches the painter` |
| 跨类型 `span` 平移 | `row markers shift spans on every cell kind` |
| 粘贴遵守 `keybindings.paste` | `paste respects keybindings.paste: false` |
| 拖列业务坐标并选中目的列 | `column moves report business columns and select the target` |
| 填充柄 `outline` 描边 | `a fillHandle outline is stroked outside the filled square` |
| 填充十字光标 | `holding the fill handle shows the crosshair cursor` |
| `touchMode` 跟随指针类型 | `touchMode follows the last pointer kind` |
| 高层透出 loader/阴影 | `the editor forwards imageWindowLoader and shadow flags` |
| Marker 拖柄 | `marker drag handle draws a grip` |
| NewRow 走 sprite | `the new-row cell resolves addIcon through the sprite manager` |
| `getCellsForSelection: true` 驱动复制 | `getCellsForSelectionFromContent drives copy without a callback` |
| URI 链接命中触发回调 | `a linky uri cell fires onClickUri on the link text` |
| URI 无 `hoverEffect` 不触发 | `a plain uri cell never fires onClickUri` |
| Marker/NewRow 固定测宽 | `the marker renderer measures 44` |
| 触屏方向锁 | `preventDiagonalScrolling locks the touch drag to one axis` |
| URI 链接光标与回落 | `a linky uri cell shows a pointer cursor over the link` |
| 逐格语义焦点与真实尺寸 | `every exposed cell is its own focus target` |
| 入站拖放的业务坐标与投放 | `an external drag reports business cells and drops` |
| 拖出网格的上报 | `a drag that leaves the grid reports onDragLeave` |
| `rightElement` 贴内容末尾 | `rightElement rides at the end of the content` |
| `sticky` rightElement 贴视口 | `a sticky rightElement stays pinned when scrolled` |
| 慢速旧复制不覆盖新复制 | `a superseded async copy never reaches the clipboard` |
| 语义节点暴露滚动 action | `the grid node exposes scroll actions` |
| 默认行高 34 且 `enableGroups` 保持自动 | `rowHeight defaults to 34 and enableGroups stays automatic` |
| 列带 `group` 时自动出现分组表头 | `columns with a group enable the group header automatically` |
| 无分组列时不显示分组表头 | `an ungrouped column list keeps groups off` |

仍建议补的验收：

| 优先级 | 场景 | 通过条件 |
| --- | --- | --- |
| P2 | 出站拖放 | 从网格拖出数据需要调用方提供 `Draggable` feedback，属平台差异；若要补，应同时定义拖影内容。 |
| P2 | 系统滚动条 | 自绘 overlay 之外仍无系统级滚动条；语义滚动 action 已覆盖读屏/键盘滚动。 |
| P2 | 真机读屏 | 可见格、冻结尾行能被 VoiceOver/TalkBack 定位并激活；语义焦点移动不会误改选区。 |

## 7. 与上一版报告的差异摘要

已修复（上一版或本轮核查标为缺口、当前已对齐）：受控选区 `gridSelection`、`validateCell`/`provideEditor`、`damage` 接线与语义刷新、9 个 `DataEditorRef` 高层暴露、搜索受控值与 prelight、图片缩略图绘制、列宽拖动指示线、剪切清源、行标记粘贴坐标、表头点击与 `preventDefault`、追加行列异步语义、`sticky` 冻结、数字删除清空、分组复制行数、组头重命名契约、滚动条 overlay、触屏拖动/惯性、`spanRangeBehavior` 接入鼠标拖选、浮层 `activation` 贯通；**本轮另修**：4 个鼠标回调列号偏移、键盘浮层落点偏移、`span` 只平移文本格、表头/组头 hover 不进 `hoverInfo`、组动作命中坐标、格内 hover 局部坐标、自动滚动列号夹取、`keybindings.paste` 闸门、拖列业务坐标与选中目的列、`touchMode` 跟随指针、填充柄填充/描边与 `outline`、填充十字光标、高层透出 `imageWindowLoader`/`fixedShadowX/Y`、Marker 拖柄、NewRow sprite 图标、`getCellsForSelection: true`、自绘表头 `spriteManager`、URI `onClickUri`、Marker/NewRow 测宽、组头 `Rename` sprite、触屏方向锁。

仍存：出站拖放（平台差异）、系统滚动条、`initialSize`（无等价必要，见 2.1）。
