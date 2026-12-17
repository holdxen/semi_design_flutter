# WP3-A：view zone 与可变行高架构设计

> 范围：只写设计，不改代码/测试/审计/manifest。对应 `MONACO_GAP_CLOSURE_PLAN.md` §7（WP3）与
> `MON-CORE-11`、`MON-F-07`、`MON-F-13`、`MON-F-20`、`MON-F-31`、`MON-F-51`、`MON-F-55`。
> 证据基线：静态阅读（未运行 app/测试），行号以当前工作区为准；上游为 `~/Documents/Code/Html/vscode`（HEAD `bfbf12b35b9`）。

## 1. 现状（关键事实）

- `EditorLineMetrics`（`editor_line_metrics.dart`）只解析**全局固定** `lineHeight`，并把 O(1) 行窗口算术（`visibleRowRange`、
  `rowTop`、`rowAtContentY`、`contentHeight`，L126–157）当布局接口；`EditorRowWindow` 和 `ViewLayout` 都消费它，而
  `ViewLayout` 目前只在 `view_model_test.dart` 使用，**尚未接入** widget。
- 竖直布局仍分散在调用点：`monaco_editor_view.dart` 用 `metrics.contentHeight(rowCount)`、`rowAtContentY`、
  `LayerGeometryFromScroll`（L1544–1650、L1345–1388）；`semi_code_editor.dart` 约 30 处 `_metrics.rowTop(viewLine) -
  _scroll.scrollTop` / `_metrics.lineHeight`；`editor_gutter.dart`、`selection_geometry.dart:216–224`、`editor_cursors.dart`、
  `layers/*.dart`、`diff_pane.dart:242`、`editor_minimap.dart` 同样假设固定行高。
- `ViewModel`（`view_model.dart`）已做折叠 + 折行投影（`ViewLine`、`modelToViewLine`、`viewToModelPosition`、
  `_segment`）；但折行按**字符数**切分，不看 tab 视觉列、CJK 宽字符，也不知道 inlay hint 注入宽度；
  `getVisibleRanges()`（L510–513）在折叠下按 view 行数返回 model 范围，语义不完整。
- 行间“插入区”没有抽象，现状各自打补丁：CodeLens 用 `_buildCodeLensBand`（L4186–4240）画顶部 22px 浮层，**不占行高**；
  Diff 把 spacer/折叠行**物化成 display document 空行**（`diff_view_model.dart` L230–315，`diff_pane.dart:242` 用
  `displayRowIndex * lineHeight`；`editable_diff_editor.dart` 明确未做 spacer）；InlayHint 的 `_hintsForRow` 仅在
  `startColumnOf(row)==1` 时返回（L469–482），续行 hint 被丢弃/夹到行尾，`_inlayWidthThrough` 按整模型行累计宽度。
- Sticky scroll 的 `_buildStickyScroll`（L5503–5625）是顶部覆盖层，按缩进猜祖先行、行高固定、不感知折叠、不占布局高度；section
  headers 仓库未实现（上游仅给 minimap 加 `minimap.sectionHeaderStyle/sectionHeaderText` 装饰）；minimap 按模型行 × 2px 直接换算。

## 2. 目标：三个坐标空间 + 一个竖直权威

1. **模型空间** `(modelLine, modelColumn)`：`Document` / controller / LSP provider。
2. **视图空间** `(viewLine, viewColumn)`：`ViewModel`，折叠隐藏行、折行段、注入文本（inlay hint）都在这里。
3. **内容像素空间** `(x, y)`：`ViewLayout`，由「每行高度 + 行后空白/zone」累加而来。

不变量：行高/zone/前缀和只在 `ViewLayout` 计算，**调用点不得再用 `(line - 1) * lineHeight` 推 y**；行编号永远是 view line，需要
model 行时用 `ViewModel` 或 `EditorRowSource.modelLineOf`；view zone 是**行间空白（whitespace）**，不制造 view line、不参与折叠/
折行编号（对应上游 `linesLayout.ts` 的 `EditorWhitespace` 与 `viewZones.ts` 的 `afterViewLineNumber`）；无自定义行高/zone 时走 O(1) 快路径。

## 3. 数据模型与接口

### 3.1 `EditorLineMetrics`（保留，不扩职责）
仍只回答“默认行高/字宽/padding/字体规则”。把 `rowTop`/`rowAtContentY`/`visibleRowRange` 标为 legacy 并迁到
`ViewLayout`；迁移后调用点清零（可 `@Deprecated`，但保留导出以免破坏公共 API，`editor_view.dart` 直接导出它）。

### 3.2 自定义行高：`lib/src/monaco/editor_view/line_heights.dart`（新）
对齐上游 `viewLayout/lineHeights.ts` 与 `viewModelImpl.ts:483–486`（装饰 `lineHeight` 是**倍数**）：
```dart
class EditorLineHeightDecoration { final String id; final Range range; final double multiplier; } // 模型空间、带 id
class LineHeightsManager {
  void apply(List<EditorLineHeightDecoration> decorations, ViewModel viewModel);
  double heightForViewLine(int viewLine);          // 无装饰 -> defaultLineHeight
  double offsetForViewLine(int viewLine);          // 前缀和，O(log n)
  ({int viewLine, double top, double height})? locate(double contentY);
  int get revision;                                // 布局缓存/重排失效
}
```
- 模型 range → view range 用 `ViewModel.modelRangeToViewLineRange`；折叠隐藏行不参与；折行行的每个 view line 都取该高度
  （与上游把 model range 转 view range 后写入一致）。同一行多装饰取**最大**（上游 `maximumSpecialHeight`）；
  `height = round(multiplier * defaultLineHeight)`，下限 `minimumLineHeight`；前缀和按 revision 失效。
- 输入通道：`MonacoEditorView`/`EditorViewport`/`SemiCodeEditor`/`SemiCodeView` 增加 `lineHeightDecorations`（或由
  controller 的 tracked decoration 派生）。**不**复用 `EditorDecoration`：后者只描述绘制、无 id/tracked 语义。

### 3.3 view zone：`lib/src/monaco/editor_view/view_zones.dart`（新）
对齐 `IViewZone`（`browser/editorBrowser.ts:36–100`）与 `viewZones.ts`：anchor 用**模型行 + 可选列**，由 `ViewLayout`
换算为 `afterViewLine`；zone 自身是 whitespace。
```dart
enum ViewZoneKind { codeLens, diffSpacer, diffCollapsed, custom }
enum ViewZoneHitPolicy { capture, nearestLine, passthrough } // capture: zone 内点击不移动光标
class ViewZoneSpec {
  final String id; final int afterModelLine; // afterModelLine: 0 = 首行之前，否则插在该模型行之后
  final int? afterColumn;            // 折行时选包含该列的 view line；null = 行尾
  final PositionAffinity affinity;   // afterColumn 落在边界时的归属
  final int ordinal;                 // 同一 anchor 排序；缺省 afterColumn ?? 10000
  final bool showInHiddenAreas;      // 锚点被折叠隐藏时是否仍占高（上游同名字段）
  final int? heightInLines; final double? heightInPx; final double minWidthInPx; // px 优先；inLines 用 defaultLineHeight
  final ViewZoneKind kind; final ViewZoneHitPolicy hitPolicy;
  final WidgetBuilder? builder;      // 参与 EditorViewport 的滚动 Stack 渲染
}
class ViewZoneController extends ChangeNotifier { // CodeLens/Diff 每帧整体提交；setZones/addOrUpdate/remove；int get revision
}
```
解析规则（`ViewLayout.compute` 内完成，对齐上游 `_computeWhitespaceProps`）：
- `afterViewLine = afterColumn == null ? 锚点模型行末段的 view line : 含该列（按 affinity）的 view line`；`afterModelLine == 0` → 0。
- 锚点及紧随位置都在隐藏区时：`showInHiddenAreas == false` → 高度 0（不渲染、不占高）；`true` → 仍按 `afterViewLine` 占高（折叠带/
  CodeLens 默认 false，diff spacer 显式 true）。高度 `heightInPx ?? heightInLines * defaultLineHeight`（**上游用编辑器默认行高**，
  不是自定义行高），取整；`contentHeight` 加上它，`minWidthInPx` 并入 `contentWidth`。
- 便利构造 `ViewZoneSpec.beforeLine(line)` = `afterModelLine: line - 1, afterColumn: 行尾, ordinal: 很大`——等价上游 CodeLens
  的 `afterLineNumber = range.startLineNumber - 1` + `afterColumn = MAX_SAFE_SMALL_INTEGER`（`codelensWidget.ts:22–38`）。
- **above / below / after / before 的对应**（上游只有 `afterLineNumber`/`afterColumn`，0 = 首行前、行数 = 末行后；本设计用模型锚点表达四个方位）：

  | 语义 | 规范写法 | 上游等价 |
  |---|---|---|
  | above（某行上方） | `ViewZoneSpec.beforeLine(n)` = `afterModelLine: n - 1` + 大 ordinal | `afterLineNumber = n - 1`（CodeLens）+ 大 `afterColumn` |
  | after / below（某行下方） | `ViewZoneSpec.afterLine(n)` = `afterModelLine: n` | `afterLineNumber = n`（行尾） |
  | above first（首行上方） | `afterModelLine: 0` | `afterLineNumber = 0` |
  | below last（末行下方） | `afterModelLine: 末模型行`（行尾） | `afterLineNumber = lineCount` |

  `beforeLine` 的 `ordinal` 取 `1 << 30`（实现常量 `ViewZoneSpec.beforeLineOrdinal`），保证同一 anchor 上紧贴目标行、排在普通 zone 之后。
- **生命周期**（声明 → 解析 → 提交 → 失效 → 销毁）：
  1. **声明**：生产方（CodeLens / Diff / 宿主）只改 `ViewZoneController`（`setZones` / `addOrUpdate` / `remove` / `clear`）或
     `LineHeightsManager`（`apply` / `add` / `remove` / `sync`），不接触像素；改动即递增 revision。
  2. **解析**：`ViewLayout.compute` 在 `(viewModel, metrics, lineHeights, zones)` 任一 revision 变化时，把模型锚点经
     `ViewModel` 解析为 `afterViewLine`，计算隐藏区可见性（锚点后一位置在隐藏区且 `showInHiddenAreas == false` → 高度 0）、
     高度、`(afterViewLine, ordinal)` 排序与前缀和；同一帧输出**不可变**的 `ViewLayout` 快照，供渲染/命中/滚动共用。
  3. **提交**：`EditorViewport` / `MonacoEditorView` / layer geometry / 命中测试只读该快照；`contentHeight`/`maxScrollTop` 由快照
     给出并在布局期 clamp。zone 或行高变化引起的高度变化必须在同一轮 rebuild 内生效。
  4. **失效**：内容/折叠/折行改变 → `ViewModel` 重建；`viewModel.revision` 变化 → zone 重新解析（上游在 line mapping 变化时也做
     `_recomputeWhitespacesProps`）；`editor.lineHeight`/字体/zoom 变化 → `heightInLines` 与行高一起重算；模型行插入/删除由模型锚点
     重新解析吸收，无需手工改 view 行号。
  5. **销毁**：生产方 `remove`/`clear`，或整体 dispose `ViewZoneController`/`LineHeightsManager` 并解除监听；CodeLens 关闭或服务
     为空时清空 zone；diff 重算时用 `setZones` 整体替换。

### 3.4 `ViewLayout`（改造现有 `view_layout.dart`，唯一竖直权威）
```dart
ViewLayout.compute({
  required EditorLineMetrics metrics, required ViewModel viewModel,
  required double scrollTop, required double viewportHeight,
  LineHeightsManager? lineHeights, Iterable<ViewZoneSpec> viewZones = const [],
  double paddingTop = 0, double paddingBottom = 0, int overscanRows = 2 }); // 新参数可选，兼容现有测试
```
查询（除注明外均以 view line 为参数）：
- `defaultLineHeight`、`lineHeightFor`、`lineTop`（内容坐标，**含**其上方所有 zone）、`lineBottom`、`lineTopExcludingAdjacentZone`
  （上游 `includeViewZones` 边缘语义）；`contentHeight`（`paddingTop + Σ行高 + Σ可见 zone 高 + paddingBottom`）、`maxScrollTop`；
  `viewportData`（`firstVisible/lastVisible`、`top`、`bottom`、`firstLineDeltaTop`、`zonesInViewport` 含 `id/afterViewLine/top/height/spec`）。
- `({int? viewLine, ResolvedViewZone? zone, bool inPadding}) locateContentY(double y)`：命中 zone 返回 zone，调用方按 `hitPolicy`
  决定是否转位置。`scrollOffsetToRevealLine`、`scrollOffsetToRevealRange`、`scrollOffsetForLineTop`（替换 `revealLine(metrics)`）。
- `needsRelayoutComparedTo`：比较 `viewModel.revision`、`lineHeights.revision`、`viewZones.revision`、指标几何、`viewportHeight`；
  滚动比较用最小行高/窗口带。当 `lineHeights` 为空且无可见 zone：退回 `metrics` 的 O(1) 公式，保留现有快路径与测试期望。

### 3.5 `ViewModel` 扩展
- `int get revision`；`setMetrics(EditorLineMetrics)`（或邻近 `setWrapColumn` 新增 `setWrapWidthPx`）让折行用像素宽度。映射加
  `PositionAffinity`：`modelToViewPosition(pos, {affinity})`、`viewToModelPosition(pos, {affinity})`。现状注释（L60–67）说折行
  边界游标位归**前一行**，但 `modelToViewLine`（L459–462）与 `viewToModelPosition` 的边界归属并不完全一致；加 affinity 后
  明确：`left` 归前一行尾、`right` 归下一行首，默认保持现状并用测试钉死。
- `List<Range> modelRangeToViewRanges(Range)`：跨折行拆成逐 view line 段、丢弃隐藏行、按列裁剪；供选区/装饰/诊断；修正
  `getVisibleRanges()` 为折叠后的 model 区间集合。
- **注入文本**（见 §5.3）：`setInlineInjections(List<InlineInjection>)`、`ViewLine.injections`；
  `InlineInjection { int modelLine; int column; String text; double? widthPx; }`；折行时把注入文本当 opaque 内容计入
  宽度（列宽近似 = `text.length`，有 `widthPx` 时优先），同上游 `monospaceLineBreaksComputer.ts` 的 `LineInjectedText`。
  `EditorRowSource` 增加 `List<InlineInjection> injectionsOf(int row)`（Model source 返回空表）。

### 3.6 渲染层改造
- `EditorLayerGeometry`（`editor_layer.dart:62–138`）：`lineTop`/`heightForLine`/`lineAtY` 改读 `ViewLayout` 快照；保留
  `lineHeight` 作 `defaultLineHeight` 兼容字段，逐层把 `g.lineHeight` 换成 `g.heightForLine(line)`（`layers/*.dart`、
  `selection_geometry.dart`、`editor_cursors.dart`、`editor_gutter.dart` 等已 grep 到的固定行高消费点）。
- `EditorLinesViewport`：不再把子约束成固定 `lineHeight`；`EditorLineSlot` 带 `height`/`offsetY`，`RenderEditorLinesViewport`
  用 parentData 的 `offsetY` 定位并允许每行不同高度；新增 `EditorViewZoneSlot`（按 `ViewLayout` 的 top/height 布局）。
- `EditorViewport`：接收/计算 `ViewLayout`；行窗口由 `ViewLayout.viewportData` + overscan 得到（保留 `EditorRowWindow`
  作纯结构）；`_buildEditorLineSlot` 用 `layout.lineTop(row)`；渲染 `zonesInViewport` 的 builder，并把 zone `minWidth`
  纳入 `_reportContentWidth`；命中测试（当前在 `monaco_editor_view._modelPositionAt`）先查 `locateContentY` 处理 zone，
  再查行与注入列映射。
- `MonacoEditorView`：每帧用 `(viewModel, metrics, scroll, lineHeights, zones)` 生成 `ViewLayout`，同时喂给
  `EditorViewport`、`EditorLayerGeometry`、内容高度（含 `scrollBeyondLastLine` 的 `max(0, height - defaultLineHeight)`，
  对齐 `viewLayout.ts:263–275`）与 ruler/scrollbar。`SemiCodeEditor`/`SemiCodeView`/`DiffPane` 只持有
  `ViewZoneController` + `LineHeightsManager`，不再各自算 y。
- `EditorScrollState`：保留 clamp/notify，`reveal*` 改委托 `ViewLayout`（或移除 metrics 参数）。

## 4. 坐标换算矩阵

| 场景 | 输入 → 输出 | 唯一入口 |
|---|---|---|
| 光标/选区 | model pos ↔ view pos（折叠、折行、边界 affinity） | `ViewModel.modelToViewPosition/viewToModelPosition` |
| 选区矩形/装饰 | model range → 每个 view line 的列区间 | `ViewModel.modelRangeToViewRanges` + `EditorLayerGeometry` 的 top/height |
| 竖直定位 | view line ↔ 内容 y | `ViewLayout.lineTop/lineBottom/locateContentY` |
| 滚动 | 行/范围 → scrollTop；scrollTop → 可见带 | `ViewLayout.scrollOffsetToReveal*`、`viewportData` |
| 命中 | 本地 (x,y) → zone / view pos → model pos | `EditorViewport` + `ViewLayout.locateContentY` + `ViewModel.viewToModelPosition` |
| 水平命中/列 | 每行显示列 ↔ model column（tab/续行缩进/注入文本） | 每行 `ViewLine` 的 text/injections/indent；抽 `ViewLineColumnMap`，`EditorLayerGeometry.columnOffset` 过渡 |
| 装饰渲染 | 模型装饰 → y/高 | `heightForLine(line)` + `lineTop(line)`，禁止 `line * lineHeight` |
| 概览/滚动条/折叠按钮/gutter | view line → y 或 0..1 分数 | `lineTop`/`heightForLine`/`(lineTop+heightForLine/2)/contentHeight` |
| minimap | 模型行 ↔ minimap y | 经 `ViewModel` + `ViewLayout` 比例映射（§5.5） |

像素注意：`paddingTop` 已含在 `lineTop`；`scrollTop/scrollLeft` 只在转 canvas 坐标时减一次；`columnLeft` 属 WP3 文本布局。

## 5. 特性接入

### 5.1 CodeLens 按行（`MON-F-07`）
- 移除 `_buildCodeLensBand` 顶部覆盖层（及 `semi_code_editor.dart:5770/6210–6237` 的顶层 `Positioned`）。
- `_refreshCodeLenses` 按 `lens.range.startLineNumber` 分组，每组注册一个 zone：`afterModelLine = line - 1,
  afterColumn = 行尾, ordinal 很大, heightInPx = codeLensHeight(22), kind = codeLens, hitPolicy = capture`（对齐上游
  `CodeLensWidget`：`afterLineNumber = range.startLineNumber - 1`、`heightInPx`、`afterColumn = MAX_SAFE_SMALL_INTEGER`、
  `suppressMouseDown = true`，lens 文本由 `CodeLensContentWidget` 叠在该行）。Flutter 中让 zone `builder` 直接渲染该行
  lens 的横向 `Row`/`Wrap`（点击回调 `onCodeLensCommand`）。
- 折叠：lens 行是折叠头则正常显示；整行被隐藏且 `showInHiddenAreas=false` 时 zone 高 0。多行 range 按起始行归组
  （上游合并 range 后取 `startLineNumber`），是否跨行需产品确认；`codeLens` 关闭/服务为空时清空 zones；首版全量建。

### 5.2 EditableDiff spacer 与折叠带（`MON-F-13`）
- `DiffRender` 增加 `List<ViewZoneSpec>`（或 `DiffViewZones` 纯数据，由 pane 转 spec），对齐
  `diffEditorViewZones.ts:255–320`：`afterModelLine` 锚定、`heightInPx` 取对侧行数 × 行高、`showInHiddenAreas: true`、
  `suppressMouseDown`（→ `capture`）、`minWidthInPx` 由 deleted code 宽度给出；折行导致的对侧多行在不折行侧补
  `(count - 1) * lineHeight`。
- 迁移顺序：先让 **spacer** 走 view zone（`heightInLines` 或 `heightInPx`），两栏共享行高基准；`EditableDiffEditor` 复用该
  `DiffRender`，删除 display document 空行技巧；`diff_pane.dart` 的 `DiffCollapsedBand` 绘制改读 `ViewLayout` 的 zone
  top/height（删除 `band.displayRowIndex * lineHeight`）。
- 折叠带（hideUnchangedRegions）若要彻底去掉 display 行，需“隐藏区 + zone”组合；首版保留 display 行物化（风险小），待
  WP3 补 `ViewModel.setHiddenAreas` 后再迁——明确的有意分期。自定义行高与 diff：两栏行高装饰不同会让 spacer 高度失配；
  spacer 必须用共享 `defaultLineHeight` 计算，并声明“diff 下不自定义行高”的限制，避免滚动错位。

### 5.3 InlayHint 折行续行（`MON-F-31`）
- 根因：hint 在 `EditorViewport` 才注入，`ViewModel._segment` 先按字符折行；`_hintsForRow` 又只处理首段。
- 目标：hint 作为 `InlineInjection` 提升到 `ViewModel`（§3.5），折行时按显示宽度计入；归属包含其模型列的 view line
  （越界归最后一段；边界列按 affinity 与光标同规则，避免“hint 与光标分家”）。`ViewLine.injections` 直接供 viewport 注入，
  删除 `_hintsForRow`。
- 渲染：`_injectInlayHints` 改为按 **row-local** 位置消费 `injectionsOf(row)`；hint 不继承语法色；hint 宽度计入 `EditorLine`
  shaped 宽度（横向滚动、`_needsExactColumns`）与 `contentWidth`。命中：`_modelPositionAt` 删除 `_inlayWidthThrough` 的
  “整行累计”假设，改由该 row 的 `injectionsOf(row)` + `indent` + tab 算显示列 → model 列；`_inlayModelColumnForDisplay` 下沉到 row。
- 时序：hint 异步刷新 → `setInlineInjections` → 若折行断点变化则 `ViewModel.revision++` → 布局重建；编辑中清空/保留旧 hint
  沿用现状。精确宽度（CJK/emoji/比例字体/`widthInEm`）属 WP3 文本布局；本设计先支持“列宽近似 + 可选 `widthPx`”。

### 5.4 Section headers 与 sticky scroll（`MON-F-51`、`MON-F-55`）
- **先澄清范围**：上游 `sectionHeaders` 是 minimap 专属（`sectionHeaders.ts` 只产出 `minimap.sectionHeaderStyle` 装饰，
  `minimap.ts:1186–1230` 渲染）；编辑器顶部固定行来自 `stickyScroll` 的 outline/folding 模型。建议拆成两个交付物。
- 接口：`StickyScrollLine { modelLine, viewLine, text, indent, FoldingRegion? fold }`；
  `StickyScrollModelProvider.stickyLines({required int topViewLine, required int maxCount})`（outline/folding/缩进回退）；
  `SectionHeaderProvider.headers(Document)`（供 minimap 及可选 sticky 区段）。`StickyScrollState` 由 `ViewModel` + provider 产出；
  渲染仍是 `SemiCodeEditor` 顶部覆盖层（不改内容高度，对齐上游 `IOverlayWidget`），但必须用 `ViewModel.modelToViewLine` 过滤
  隐藏行、用 `ViewLayout.lineTop/lineHeightFor` 定位/估高；sticky 行高建议固定 `defaultLineHeight` 以免滚动抖动。
  `maxLineCount`/`scrollWithEditor`/outline 选择等 options 后续接入；点击跳转用 `scrollOffsetForLineTop(viewLine)`；覆盖区内
  命中需等价 `hitPolicy=capture`（否则点击穿过到正文）。
- `SectionHeader` 若只服务 minimap：作为 `EditorDecoration` 扩展字段/独立列表交给 `EditorMinimap`，minimap 改用
  `ViewModel`/`ViewLayout` 比例映射（模型行 → 内容 y → minimap y），不再 `modelLine * 2`。若产品确认要“编辑器内固定 section
  header”，再复用 `StickyScrollModelProvider` 的同一宿主与测试。现状 sticky 不跳过折叠隐藏行、高度硬编码 5 行，迁移必须补
  “隐藏行过滤 + 选项驱动”测试。

### 5.5 其他消费方
- `editor_gutter.dart`：高亮/行号/折叠图标用 `heightForLine` + `lineTop`，命中用 `locateContentY`。
- `editor_minimap.dart`：`minimapScrollOffset`/`minimapLineAt`/`minimapScrollTopToCenter` 改为经 `ViewLayout` 的内容高度/行 top
  比例；按模型行的 section header 需要模型→view→y 映射。
- ruler/overview：`_rulerMarkers.fractionForLine` 改用 `ViewLayout`（含 zone 高度）；find 的 `_revealMatch` 用 `scrollOffsetToRevealRange`。
  横向 scroll 宽高仍由 `MonacoEditorView` 汇总，但 `contentHeight` 来源换成 `ViewLayout`，`minWidthInPx` 计入 `contentWidth`。

## 6. 迁移阶段（每阶段可独立合并、可回退）

- **P0 基线（本次 WP3-A）**：只落本文档与评审结论；记录现有几何/折叠/inlay/diff 行为为回归基线。
- **P1 单一竖直权威（固定行高）**：扩展 `ViewLayout` 并接入 `MonacoEditorView`/`EditorViewport`/`EditorLayerGeometry`/
  `SemiCodeEditor`/`SemiCodeView`/`DiffPane`/gutter/minimap；删除重复的 `(line-1)*lineHeight`。验收：现有测试 + golden
  不变，`ViewLayout` 不再只是测试代码。
- **P2 可变行高**：`LineHeightsManager` + `lineHeightDecorations` 通道；层/选区/光标/命中/滚动条改用 `heightForLine`；
  折叠/折行映射与 `PositionAffinity` 补齐；修 `getVisibleRanges`。
- **P3 行间空白/ViewZone**：`ViewZoneSpec`/`ViewZoneController` + `ViewLayout` zone 解析 + `EditorLinesViewport` zone
  slot + 命中策略 + contentHeight/contentWidth；快路径回归测试。
- **P4 特性迁移（风险从低到高）**：1) CodeLens → zone（渲染/点击/折叠/滚动钳制）；2) Sticky scroll + section headers/minimap
  （复用 `ViewLayout`，不改内容高度）；3) InlayHint 注入 `ViewModel`/折行 + 行内命中（改折行断点，需最充分回归）；
  4) EditableDiff spacer → zone、`DiffPane` 折叠带改用 `ViewLayout`；折叠带 display 行留到 P5。
- **P5 清理**：移除旧固定高度入口、`EditorLineMetrics.rowTop/rowAtContentY` 调用点、CodeLens 顶栏、display document spacer
  物化；更新 `MONACO_GAP_CLOSURE_PLAN.md`/审计状态与 golden。每阶段先加/固化测试再改调用点，旧路径保留到对应新测试通过。

## 7. 测试场景

- **纯单元**：`ViewLayout` 覆盖可变行高（单行/多装饰取最大/前缀和/折叠隐藏）、zone（首行前、行后、折行 `afterColumn`、多 ordinal、
  隐藏区 `showInHiddenAreas` 0/保留、heightInLines vs px、minWidth）、`locateContentY` 落在行/zone/padding、`contentHeight`/`maxScrollTop`、
  reveal 行/范围、`needsRelayout`、空 zone 快路径。`ViewModel` 覆盖注入文本折行（边界前/后、续行归属、tab/宽字符近似）、affinity
  双向映射、折叠+折行组合、`modelRangeToViewRanges`、`getVisibleRanges`、增量快路径在注入文本/自定义行高下的 revision。
- **Widget/交互**：CodeLens 按行占高、多 lens 同行、折叠头/隐藏行、点击命令、滚动后不遮正文；diff spacer 两栏对齐与 diagonal fill、
  `DiffPane` 折叠带位置、滚动同步；inlay hint 续行渲染、点击/选区在 hint 前后/中间、hint 出现后折行变化；变量行高下行号/折叠按钮/
  gutter 高亮/选区/光标/双击三击/拖选；sticky/section header 折叠隐藏、`maxLineCount`、点击跳转、覆盖区点击；minimap/ruler/滚动条比例。
- **回归/性能**：`editor_viewport_test`、`view_model_test`、`folding_rendering_test`、`scroll_beyond_last_line_test`、`caret_*`、`selection_*`、
  `shaped_hit_test_test`、`large_document_test`（100k 行空 zone 快路径成本）、`monaco_editor_view_test`；行为参考管线
  （`test/monaco/behavior`）补 codelens/inlay/diff/spacer 场景。**Golden**：固定字体/DPR 下 codelens、diff spacer、折叠带、sticky、变量行高截图。

## 8. 风险、兼容与开放问题

1. **几何泄漏面大**：固定行高假设散落在 `semi_code_editor.dart`（约 30 处）与各层/交互代码；漏改一处即光标、选区、装饰或
   点击错位。缓解：P1 一次性收口 + grep 门禁（`rowTop|rowAtContentY|lineHeight`）+ golden/几何测试；旧 API 标 deprecated。
2. **InlayHint 折行改动面最大**：注入宽度会改变折行断点、行键、命中、选区与滚动高度，hint 异步刷新可能抖动；宽字符/
   比例字体需实测宽度。缓解：放 P4 最后、先加行为参考测试、接口预留 `widthPx`。
3. **折叠 × zone 语义**：锚点隐藏、`showInHiddenAreas`、折叠带与 spacer/CodeLens 重叠、折叠后滚动钳制；需按上游语义建
   单元测试，不能靠“高度 0 就完事”。注意 diff `showInHiddenAreas` 与折叠带 display 行物化的过渡冲突。
4. **性能**：每帧每层若做二分查找/分配 snapshot 会退化；要求 `ViewLayout` 每帧只构建一次、层共享快照、空 zone 走快路径，
   并在 `large_document_test` 加预算断言。
5. **Diff 两栏同步 / API 兼容**：自定义行高/折行会让两栏内容高度不一致，spacer 用共享默认行高并把限制写进 API 文档；
   `editor_view.dart` 导出 `EditorLineMetrics`/`ViewLayout`/`view_model` 等，新增参数保持可选、不删除已有方法。
6. **开放问题（需 lead/产品确认）**：`MON-F-51 sectionHeaders` 是仅 minimap 还是要“编辑器内固定 section header”（上游只有前者）；
   CodeLens 多行 range 归行与同行多组 lens 合并策略；自定义行高进 `EditorDecoration` 公共 API 还是独立 `lineHeightDecorations`（本文建议
   独立）；EditableDiff 折叠带是在 WP3 内彻底改 hidden areas + zone，还是沿用 display 行物化到 WP5。
7. **未验证声明**：现状结论来自静态阅读，未运行测试或对照上游 golden；`afterColumn` 边界、affinity 默认值、折叠区 zone 的
   精确行为以 `viewZones.ts`/`codelensWidget.ts` 阅读为准，落地时须用测试锁定。

## 9. 实现落地核对（2026-12-17 补记）

> §1–§8 是设计评审稿（已随 commit `ba33f351f` 入库）的原文，保留设计时基线。本节核对后续 landed 的代码，避免把“设计目标”
> 误读为“已完成”；结论来自静态阅读当前工作区与测试文件，未在本节重新运行全量测试。

### 9.1 已按设计落地或超出设计

| 设计条目 | 落地位置 | 测试证据（`test/monaco/...`） |
|---|---|---|
| `ViewLayout` 成为唯一竖直权威 + 固定行高快路径 | `view_layout.dart`（`ViewLayout.compute`/`forRowCount`、`lineTop`/`lineHeightFor`/`locateContentY`/`zonesInViewport`）；`monaco_editor_view.dart` 的 `_buildLayout`/`_currentLayout`；`editor_viewport.dart` 消费 `layout` | `editor_view/view_layout_test.dart`(20)、`view_layout_widget_test.dart`、`monaco_editor_view_zones_test.dart` |
| 装饰行高 | `line_heights.dart`（`EditorLineHeightDecoration`/`LineHeightsManager`/snapshot）；`SemiCodeEditor.lineHeightDecorations`/`lineHeights`；minimap、glyph margin、层、选区、光标接入 | `line_heights_test.dart`(17)、`layer_line_height_zone_test.dart`、`cursors_line_height_zone_test.dart`、`glyph_margin_zone_test.dart`、`minimap_line_height_zone_test.dart` |
| view zone 模型与布局/命中 | `view_zones.dart`（`ViewZoneSpec`、`beforeLine`/`afterLine`、`ViewZoneController`、hidden/`showInHiddenAreas`、px/lines、hit policy）；`view_layout.dart` 解析与前缀和；`EditorViewport`/`MonacoEditorView` 渲染与 hit test | `view_zones_test.dart`(40)、`view_zones_widget_test.dart`(5 `testWidgets`)、`semi_code_editor_view_zones_test.dart`(6 `testWidgets`) |
| CodeLens 按行 view zone | `semi_code_editor.dart`：`_codeLensZones` + `_buildCodeLensZone` + `_codeLensLayoutInfo`（上游 `max(1.3, lineHeight/fontSize)` 与 `codeLensFontSize` 公式）；顶部 band 已移除 | `code_lens_widget_test.dart`(18 `testWidgets`) |
| EditableDiff spacer | `editable_diff_editor.dart`：按 `_rows` 对齐数据生成 `_spacerZones`/`_bandZones`（`ViewZoneKind.diffSpacer`/`diffCollapsed`），编辑态不再靠 display document 空行；隐藏未变更仍走 `_collapsedRegions` 折叠投影 | `diff/editor/editable_diff_*`（含 partial reveal/breadcrumbs） |
| section headers | `section_headers.dart` + `editor_minimap.dart`（按上游 1.148 仅服务于 minimap） | `section_headers_test.dart`(28) |

### 9.2 仍未落地或与上游有差距（不计入 WP3 完成度）

1. **InlayHint 折行续行（`MON-F-31`）未落地**：`ViewModel` 仍无注入文本/`PositionAffinity`/`modelRangeToViewRanges`；
   `editor_viewport.dart` 的 `_hintsForRow` 仍只在 `startColumnOf(row) == 1` 时注入，续行 hint 不参与折行与宽度（§5.3 目标）。
2. **通用隐藏区未落地**：`ViewModel` 仍只有折叠专用 `setCollapsedRegions`（`view_model.dart:143`），没有按 source 合并的
   `setHiddenAreas`；`getVisibleRanges()` 仍返回单段 view 空间范围（`view_model.dart:510-513`）。折叠与 diff 隐藏未变更都仍经折叠投影
   （`editable_diff_editor.dart` 的 `_collapsedRegions`），`diffCollapsed` zone 只负责画折叠带；`showInHiddenAreas` 的“锚点被隐藏”
   语义仅在 `ViewLayout` 内按折叠投影局部处理（`view_layout.dart:1124`）。
3. **sticky scroll 模型未改**：`semi_code_editor.dart` 的 `_stickyLines`（约 L11267）仍是缩进祖先启发式，只是定位/估高改用
   `ViewLayout`；outline/folding/indentation provider、`maxLineCount`/`scrollWithEditor` 等未接。section headers 未作为 sticky 输入
   （与上游一致，但 §5.4 的可选方案未做）。
4. **选项与审计文档滞后**：`options_registry.dart:35` 的 `allowVariableLineHeights` 仍标 `explicitException`（行为已接入）；
   `docs/monaco_parity/status.md`、`gaps.md`、`monaco_upstream_remaining_diff.md` 仍描述“CodeLens 顶部 lens 条”“EditableDiff 编辑态
   无 spacer”“view zone/可变行高 C 类”，与当前实现不符，收口时需统一更新。
5. **滚动锚定未显式实现**：zone/行高在滚动中变化（CodeLens resolve、diff 重算、折叠）时“首可见行保持”尚无量测或测试，当前依赖 clamp
   （§8 风险 3/4）。
6. **旧入口清理未清零**：`EditorLineMetrics.rowTop`/`rowAtContentY`/`visibleRowRange` 仍作为兼容 API 保留；全仓仍有约 9 处固定行高
   调用/fallback（`diff_pane.dart:864,895`、`editor_glyph_margin.dart:183`、`editor_scroll_state.dart:104,114`、
   `editor_gutter.dart:170,256`、`editor_layer_metrics_bridge.dart:92` 等），其中部分带 layout 分支，P5 清零未完成。

### 9.3 建议的下一步

- 先更新选项/审计文档状态（9.2-4），并补滚动锚定测试（9.2-5），避免“已实现”与“已声明例外”互相矛盾；
- InlayHint 注入提升到 `ViewModel` 单独排期：它改折行断点、行键与命中，回归面最大，必须先补行为参考测试（§5.3）；
- 通用 hidden areas 与 sticky 模型分别按上游 `HiddenAreasModel`/`StickyModelProvider` 另开任务，不在本轮冒进。
