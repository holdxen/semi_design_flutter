# 从「1:1 移植引擎」到「真正可用的 Flutter 组件」：引擎接管方案

> 状态：待评审
> 配套文档：`docs/monaco_flutter_组件化计划.md`（M0–M7/V1–V14 已完成的那版，描述的是"自建迷你编辑器"路线）
> 本方案回答一个问题：**已经移植好的 `lib/src/monaco/**`（Monaco 引擎）如何真正成为 Flutter 组件的内核，而不是被绕开。**

---

## 0. 目标与硬约束

### 目标
把 `lib/monaco_flutter/` 从「自建迷你编辑器」改造为「**驱动已移植 Monaco 引擎的 Flutter 外壳**」，使组件行为由引擎决定，而非由外壳模拟。

### 硬约束
| 约束 | 说明 |
|---|---|
| **引擎只增不改** | `lib/src/monaco/**` 保持纯 Dart（零 `package:flutter`）。允许新增"适配用"公开方法，不改已有算法语义。 |
| **现有测试必须保绿** | 引擎 7386 项 + 组件 127 项为回归基线，任何阶段不得净减。 |
| **单一事实来源** | 同一语义只允许一处实现。外壳里已有的手写实现（撤销栈、选区模型、折叠模型、IME 状态机…）在对应阶段**删除**，不是并存。 |
| **逐阶段可回滚** | 每阶段有独立开关，灰度到 feature 级。 |

---

## 1. 现状盘点

### 1.1 两层规模

| 层 | 文件 | 行数 | 测试 | 状态 |
|---|---|---|---|---|
| 引擎 `lib/src/monaco/**` | 1693（1650 tested） | **575,251** | 7386 | 1:1 移植，纯 Dart |
| 组件 `lib/monaco_flutter/**` | 62 | **~14,350** | 127（VM + Chrome） | M0–M7 + V1–V14 自建 |

### 1.2 「已接入」只有 9 个文件

```
monaco_flutter.dart                              (re-export)
engine/engine_binding.dart                       (接口 + 内存桩)
engine/text_model_engine_binding.dart            → TextModel / UndoRedoService      ✔ V13
find/search_model.dart                           → TextModelSearch / SearchParams   ✔ V12
diff/diff_model.dart                             → LegacyLinesDiffComputer          ✔ V12
render/monarch_highlighter.dart                  → monarchCompile / MonarchTokenizer ✔ V3
render/monarch_language_registry.dart            → 37 门语言定义                     ✔ V7
render/editor_layout.dart                        → EditorLayoutInfoComputer          ✔ V10
theme/monaco_theme_bridge.dart                   → IStandaloneThemeData              ✔ V1
```

**其余 53 个文件与引擎无关。** 即：模型层接上了，视图层/输入层/贡献层全是并行重写。

### 1.3 外壳里与引擎重复的实现（这是要消除的核心问题）

| 外壳位置 | 重复的引擎能力 | 引擎里已有的实现 |
|---|---|---|
| `controller._undoStack/_redoStack`（快照式） | 撤销重做 | `platform/undoRedo/common/undoRedoService.dart`（4277L 模型已接，服务未接） |
| `controller.MonacoPosition/MonacoSelection` | 位置/选区 | `editor/common/core/position.dart`、`selection.dart` |
| `controller._extraSelections` 多光标 | 多光标 | `editor/common/cursor/cursor.dart`（1539L, tested） |
| `controller.FoldingRegion` + `_collapsedStarts` | 折叠 | `editor/contrib/folding/**`（已 tested） |
| `controller.SuggestState / HoverInfo / InlayHint` | IntelliSense 覆盖层 | `suggestController` / `contentHoverController` / `contentHoverWidgetWrapper`（本会话刚移植并通过真值） |
| `controller.EditorCommandRegistry / KeybindingRegistry` | 命令/键位 | `platform/commands` + `platform/keybinding` |
| `render/viewport_math.dart` 手算可见行 | ViewModel 行投影 | `viewModelImpl.dart`（2149L）+ `viewLayout` |
| `render/editor_layout.dart` 部分手算 | 布局 | 已部分接 `EditorLayoutInfoComputer`，但行高/滚动映射仍自算 |
| `input/text_input_bridge.dart`（裸 `TextInputClient`） | IME 状态机 | `textAreaEditContextInput.dart`（`TextAreaInput`，本会话用 19 组真实 IME 录制验证通过） |
| `input/keyboard_adapter.dart` / `mouse_adapter.dart` | 光标/编辑命令 | `coreCommands` + `cursor` + `viewController` |
| `find/find_controller.dart` 交互 | 查找控制器 | `editor/contrib/find/browser/findController.dart`（620L, tested） |

---

## 2. 目标架构

```
┌─────────────────────────────── Flutter（新增/保留）───────────────────────────────┐
│  widget/        MonacoEditor (StatefulWidget)                                     │
│  platform/      FlutterHost      —— IMonacoHost 的 Flutter 实现（测量/帧/滚动）    │
│  render/        RenderMonacoEditor ── 只负责「把引擎状态画出来」                    │
│  input/         PlatformBridge   —— RawKeyboard / TextInputClient → 引擎事件       │
│  overlays/      OverlayHost      —— SemiPopover/Overlay 承载引擎请求的覆盖层        │
└──────────────────────────────────┬────────────────────────────────────────────────┘
                                   │  只经 5 个接缝（§3）
┌──────────────────────────────────▼────────────────────────────────────────────────┐
│  lib/src/monaco/**（保持不动，纯 Dart）                                             │
│   ModelService → TextModel → Tokenization / Decorations / UndoRedo                 │
│   ViewModel → ViewLayout / CoordinatesConverter / CursorsController                │
│   CodeEditorWidget（contributions: find / suggest / hover / folding / inline…）     │
└───────────────────────────────────────────────────────────────────────────────────┘
```

**关键判断：不移植 `view.ts` 也能跑通 `CodeEditorWidget`。**
`codeEditorWidget.dart` 的 `createView(...)` 已经是可覆盖钩子（本会话为 `TestCodeEditor` 加的），`createConfiguration` 同样。因此 Flutter 层可以返回一个 `FlutterView`（实现 `IView` 需要的那几个成员：`domNode` / `addContentWidget` / `render` / `onWillCopy|Cut|Paste` / `isFocused`），让引擎的 widget 认为"有个真实的 view"，而真正的绘制交给 `RenderMonacoEditor`。这避免了移植 43 个 DOM 视图文件（`view.ts` 995L、`viewLines.ts`、`viewLayer.ts`…）中的绝大部分。

---

## 3. 五个接缝（Seam）设计

### S1 `IMonacoHost` 扩容（已存在，需补齐）

现状只有 6 个成员（`viewportSize` / `lineHeight` / `measureTextWidth` / `positionToViewport` / `viewportToPosition` / `requestFrame` / `setImeEnabled`）。需要补：

```dart
abstract class IMonacoHost {
  // 已有 —— 保留
  Size get viewportSize;
  double get lineHeight;
  double measureTextWidth(String text);
  Offset positionToViewport(int lineNumber, int column);
  ({int lineNumber, int column}) viewportToPosition(Offset offset);
  void requestFrame();
  void setImeEnabled(bool enabled);

  // 新增：布局输入（引擎据此算 EditorLayoutInfo）
  ({double width, double height}) get viewportSizePx;
  double get devicePixelRatio;
  ({double glyphMarginLeft, double lineNumbersWidth, double decorationsWidth,
    double contentLeft, double contentWidth, double minimapWidth,
    double verticalScrollbarWidth}) get layoutMetrics;

  // 新增：文本测量（按样式，非只按宽度）
  TextMeasurement measure(String text, {required bool monospace, double? tabSize});

  // 新增：滚动（引擎 ViewLayout 的输出 → Flutter 滚动控制器）
  void applyScroll(double scrollLeft, double scrollTop);
  void applyContentSize(double width, double height);

  // 新增：覆盖层（引擎贡献层请求 → Flutter Overlay）
  OverlayLease showOverlay(OverlayRequest request);
  void hideOverlay(OverlayLease lease);

  // 新增：剪贴板 / 焦点 / 无障碍
  Future<String?> readClipboard();
  Future<void> writeClipboard(String text);
  void revealPosition(int lineNumber, int column, RevealType type);
  void announce(String message);
}
```

实现类：`monaco_flutter/src/platform/flutter_host.dart`（新），替换当前散落在 `widget/` 里的等价逻辑。

### S2 选项桥：`MonacoEditorOptions` → `IEditorConfiguration`

`EditorConfiguration` 的端口已存在（982 行，`editor/browser/config/editorConfiguration.dart`）。需要：

```dart
// 新增 monaco_flutter/src/engine/editor_configuration_factory.dart
IEditorConfiguration createEditorConfiguration({
  required MonacoEditorOptions options,
  required IMonacoHost host,
  required bool isSimpleWidget,
});
```
把外壳的 `MonacoEditorOptions`（含 `MonacoTheme`、`cursorStyle`、`renderWhitespace`…）逐项映射到引擎的 212 个 `EditorOption` 常量。**映射表要写成常量表 + 单测**，这是最容易静默错的地方。

### S3 `FlutterView implements IView`（核心）

```dart
// 新增 monaco_flutter/src/engine/flutter_view.dart
class FlutterView implements IView {
  FlutterView({required this.host, required this.onInvalidate});
  // IView 的最小实现：
  //   domNode —— 返回一个 DomCarrier（引擎只用于 appendChild/setAttribute）
  //   render()/layout() —— 触发 onInvalidate()（Flutter 侧 markNeedsPaint）
  //   addContentWidget / addOverlayWidget / … —— 转 host.showOverlay
  //   onWillCopy/onWillCut/onWillPaste —— 转发引擎事件
}
```
并通过已有的 `configureCodeEditorWidgetViewForReplay(...)` 等价方式注入（生产路径新增一个 `viewFactory` 参数，而非用 `ForReplay` 命名）。

### S4 Model 服务接线

* 已接：`TextModelEngineBinding` 直接 `new TextModel(...)`（服务桩）。
* 改为：真实 `ModelService`（860L, tested）+ `InMemoryTextModelService`，由 `CodeEditorWidget` 正常 `setModel`。
* 收益：`onDidChangeModelContent` / decorations / markers / language 变更全部走引擎事件，外壳不用再自己发。

### S5 IME 桥（替换 `text_input_bridge.dart`）

`TextAreaInput`（`textAreaEditContextInput.dart`）已用 19 组真实浏览器 IME 录制验证。桥法：

```dart
// Flutter 的 TextInputClient 事件 → TextAreaInput 期望的 ICompleteTextAreaWrapper
class FlutterTextAreaWrapper implements ICompleteTextAreaWrapper {
  // onInput / onCompositionStart|Update|End / onKeyDown → Emitter 转发
  // getValue / setValue / getSelectionStart|End / setSelectionRange → 虚拟 textarea 状态
}
```
宿主实现 `ITextAreaInputHost`（`getScreenReaderContent` / `deduceModelPosition`）即可。**这一步删掉 `input/ime_composition.dart` + `input/editing_value_diff.dart`。**

---

## 4. 分阶段路线

每阶段的公共 Definition of Done：
1. `dart analyze lib/src/monaco lib/monaco_flutter` = 0 error / 0 warning；
2. 引擎全量 + 组件全量测试绿（净增测试数）；
3. 本阶段的**删除清单**已执行（不留双份实现）；
4. 计划文档追加一条记录。

### P0 冻结与双轨（0.5 周）

* [ ] 建 `EngineAdoption` 开关：
  ```dart
  enum EngineAdoption { compat, hybrid, engine }
  ```
  `compat` = 现状（全自建）；`hybrid` = 逐 feature 灰度；`engine` = 全引擎。
* [ ] **契约冻结清单**：把引擎里被 Flutter 层将要用到的公开成员列成白名单（约 60 个），后续只增。
* [ ] 建**行为快照基线**：对 20 个典型场景（输入/撤销/多光标/查找/折叠/滚动/IME）录制 `{text, selections, scroll, decorations}` 快照，`compat` 与 `engine` 两种模式都要跑，用于证明迁移无回归。
* 验收：快照基线在 `compat` 下全绿。

### P1 Model 层完全接管（1–1.5 周）

* 接 `ModelService` + `InMemoryTextModelService`（S4）。
* 撤销重做改走 `UndoRedoService`；删除 `controller._undoStack/_redoStack/_EditSnapshot`。
* 多光标改走 `CursorsController` 的选区状态；删除 `controller._extraSelections` 与 `MonacoSelection/MonacoPosition`，改用引擎 `Position/Selection`（保留对外 API 的薄包装 `typedef`，避免破坏 demo）。
* decorations 改走 `TextModel.deltaDecorations`；删除 `render/decorations.dart` 的手写命中判定。
* 验收：`monaco_flutter_text_model_binding_test` / `_m2_multicursor_test` / `_js_semantics_*` 在 `hybrid(model=engine)` 下全绿；快照与 `compat` 一致。

### P2 ViewModel 接管布局与坐标（1.5–2 周）

* 构造真实 `ViewModel`（`EditorConfiguration` + `DOMLineBreaksComputerFactory` + `MonospaceLineBreaksComputerFactory` + `ILanguageConfigurationService` + `IThemeService` + attachedView）。
* Flutter 侧改用 `ViewModel.viewLayout` 的滚动/行高/内容尺寸；删除 `render/viewport_math.dart`、`render/line_layout_cache.dart`、`render/editor_layout.dart` 里与引擎重复的部分（`EditorLayoutInfoComputer` 接入保留）。
* 命中测试改用 `CoordinatesConverter`；删除 `RenderMonacoEditor` 里的行列换算。
* **word wrap 免费获得**（引擎 `ViewModelLinesFromProjectedModel` 本就支持）——这是 P2 最大的功能收益。
* 验收：`_m1_test` / `_editor_layout_test` / `_text_metrics_test` 在 `hybrid(view=engine)` 下全绿；新增 word wrap 用例 3 项。

### P3 View/渲染桥：`CodeEditorWidget` 跑起来（2–3 周）

* 实现 `FlutterView`（S3）+ `FlutterDomElement`（引擎要 `setAttribute` / `appendChild` 的最小载体）。
* `CodeEditorWidget` 用 `createConfiguration` / `createView` 两个钩子注入 Flutter 实现，**不移植 `view.ts`**。
* `RenderMonacoEditor` 退化为"读 `ViewModel` + 画"：`TextLayer` 直接消费 `ViewModel.getViewLineRenderingData`（已含 token + 折叠 + 换行后的列映射）。
* 删除外壳的 `layers/*` 中与引擎重复的 12 个层里的 6 个（indent_guides / bracket_pairs / sticky_scroll / whitespace / current_line / selection_cursor 改为从 ViewModel 数据画）。
* 验收：`_m4_test` / `_folding_test` / `_visual_test` 全绿；`view.ts` 仍未移植（台账保持 pending，这是有意为之）。

### P4 输入层完全接管（1.5–2 周）

* IME 换 `TextAreaInput`（S5）；删除 `input/text_input_bridge.dart` / `ime_composition.dart` / `editing_value_diff.dart`。
* 键盘/鼠标事件转成引擎的 `IKeyboardEvent` / `IEditorMouseEvent`，交给 `coreCommands` + `viewController`；删除 `keyboard_adapter.dart` / `mouse_adapter.dart` 里的命令分派（保留纯"Flutter 事件 → 引擎事件"的翻译层）。
* 验收：`_m2_test` / `_m2_adapters_test` / `_m2_ime_matrix_test` 全绿；`_m2_ime_matrix` 的 5 组用例与引擎 batch947 的 19 组真实录制对齐（用引擎录制跑外壳）。

### P5 贡献层接管（2–3 周）

按本会话刚移植并通过真值的顺序接：

| Feature | 引擎控制器 | 删除外壳 |
|---|---|---|
| 查找 | `findController`（620L） | `find/find_controller.dart` 交互部分（保留 `SearchModel`，它已接引擎） |
| 建议 | `suggestController`（416L，本会话纯逻辑已验证） | `controller.SuggestState` + `layers/suggest_layer` 的状态机 |
| 悬停 | `contentHoverController`（622L）+ `contentHoverWidgetWrapper` | `controller.HoverInfo` |
| 内联补全 | `inlineCompletionsController` | `layers/ghost_text_layer` 的状态判定 |
| 折叠 | `folding` 贡献 | `controller.FoldingRegion` |
| 重命名 | `renameWidget`（本会话纯逻辑已验证） | 新增 |

每个 feature 单独灰度、单独快照验证。

### P6 收尾（1 周）

* Diff / Multi-Diff 走引擎 `DiffEditorWidget`（当前 `diff/diff_model.dart` 已用 `LegacyLinesDiffComputer`，但双栏视图是自建）。
* 删除 `engine_binding.dart` 的 `InMemoryEngineBinding`（P1 后已无用户）。
* 更新 `docs/monaco_flutter_usage.md`，标注 `EngineAdoption` 默认值。
* 台账：把外壳已覆盖的引擎行标记为 `tested`（本会话已做 1650 条，剩余 43 条 DOM 视图文件保持 pending 且**不需要**移植）。

---

## 5. 双轨与回滚

```dart
MonacoEditor(
  engine: EngineAdoption.hybrid,       // 默认值 P0=compat → P6 后=engine
  engineFeatures: {                    // 细粒度灰度
    EngineFeature.model,               // P1
    EngineFeature.viewModel,           // P2
    EngineFeature.view,                // P3
    EngineFeature.input,               // P4
    EngineFeature.contribs,            // P5
  },
)
```
每个 feature 未启用时走现有实现。灰度顺序必须严格 model → viewModel → view → input → contribs（后者依赖前者）。

---

## 6. 验收矩阵

| 维度 | 方法 | 通过标准 |
|---|---|---|
| 行为一致 | §4 的 20 场景快照，`compat` vs 各阶段 | 逐字节一致（允许明确定义的差异清单） |
| 单元 | 引擎 7386 + 组件 127 | 净增，零回归 |
| 视觉 | golden（light/dark/selection/decoration） | 每阶段重生成并人工确认 diff |
| IME | 引擎 batch947 的 19 组真实录制驱动 Flutter 组件 | 组件侧产出与引擎 `TextAreaInput` 一致 |
| 性能 | 10 万行 scroll/typing、`--profile` | 桌面 ≥ 55fps；不得比 `compat` 慢 20% 以上 |
| 平台 | VM + Chrome + macOS/Windows | 每阶段各跑一次 |

---

## 7. 风险

| 风险 | 影响 | 对策 |
|---|---|---|
| P3 的 `FlutterView` 与 `CodeEditorWidget` 私有调用面不匹配 | 高（可能被迫移植 `view.ts`） | P2 结束前先做 1 天 spike：用假 `FlutterView` 把 `CodeEditorWidget` 跑起来（`createInstance` + `setModel`），验证可达。**这是本方案唯一的技术不确定点，必须先验证。** |
| 引擎服务桩过多，真实服务接上后副作用连锁 | 中 | P1 只接 Model/UndoRedo，其余保持桩；每接一个服务跑全量 |
| 212 个 `EditorOption` 映射漏项 | 中 | 映射表写成常量表 + 覆盖测试（逐一断言 get 到期望默认值） |
| 迁移期双实现导致行为漂移 | 中 | 快照基线 + 每阶段删除清单强制 |
| 现有 127 项组件测试大量依赖自建 API | 中 | 保留对外 API 薄包装（`MonacoSelection` 变 `typedef` 等），测试改断言不改调用 |

---

## 8. 工作量与建议顺序

| 阶段 | 估算 | 累计 | 交付价值 |
|---|---|---|---|
| P0 | 0.5 周 | 0.5 | 可安全回滚 |
| P1 | 1–1.5 周 | 2 | 撤销/多光标/装饰变正确 |
| P2 | 1.5–2 周 | 4 | **word wrap**、折叠布局、坐标权威化 |
| P3 (spike) | 1 天 | 4.2 | 决定 P3 可行性 |
| P3 | 2–3 周 | 7 | 行渲染由引擎驱动 |
| P4 | 1.5–2 周 | 9 | IME 用引擎状态机 |
| P5 | 2–3 周 | 12 | IntelliSense 全引擎 |
| P6 | 1 周 | 13 | 收尾 |

**建议：P0 + P1 + P2 先做（4 周）**。这三阶段不依赖任何未移植文件，风险最低、收益最大（word wrap 与正确的撤销/多光标），且做完后外壳的行数可下降约 25%。

**P3 的 spike 必须在 P2 之前做**（1 天），因为它决定整个后半段的路线：能跑通则按上面走；不能跑通则退化为"只接管 ViewModel，渲染继续自建"（P3/P3+ 删除约 30% 而非 60% 的外壳代码）。

---

## 9. 立即可执行的第一步

1. **1 天 spike**：`test/flutter_view_spike_test.dart` — 造 `FlutterView implements IView`（最小实现）+ `EditorConfiguration`，`createInstance(CodeEditorWidget, domElement, options, widgetOptions)` 后 `setModel`，断言 `getViewModel()` 非空、`onDidChangeModelContent` 能 fire。**这一步只验证可行性，不做生产代码。**
2. spike 通过 → 建 `EngineAdoption` 开关 + 快照基线（P0）。
3. spike 失败 → 重新评估：改为"P1+P2 only"路线，并把 `view.ts` 等视图文件加入待移植清单。

---

## 附录 A：本方案依赖的、已就绪的引擎能力

| 能力 | 文件 | 行数 | 验证 |
|---|---|---|---|
| TextModel（PieceTree） | `editor/common/model/textModel.dart` | 4277 | tested |
| ModelService | `editor/common/services/modelService.dart` | 860 | tested |
| UndoRedoService | `platform/undoRedo/common/undoRedoService.dart` | — | tested |
| ViewModel | `editor/common/viewModel/viewModelImpl.dart` | 2149 | tested |
| CursorsController | `editor/common/cursor/cursor.dart` | 1539 | tested |
| CodeEditorWidget（含两个可覆盖钩子） | `editor/browser/widget/codeEditor/codeEditorWidget.dart` | ~3400 | tested |
| EditorConfiguration | `editor/browser/config/editorConfiguration.dart` | 982 | tested |
| EditorLayoutInfoComputer | `editor/common/config/editorOptions.dart` | — | tested |
| TextAreaInput（19 组真实 IME） | `editor/browser/controller/editContext/textArea/textAreaEditContextInput.dart` | 840 | tested |
| findController | `editor/contrib/find/browser/findController.dart` | 620 | tested |
| suggestController | `editor/contrib/suggest/browser/suggestController.dart` | 416 | tested |
| contentHoverController / WidgetWrapper | `editor/contrib/hover/browser/*` | 622 + 431 | tested |
| EditorLayoutInfoComputer | `editor/common/config/editorOptions.dart` | — | tested |
| Monarch 词法器 | `editor/common/languages/modesRegistry` + `monarch*` | — | tested |
| LegacyLinesDiffComputer | `editor/common/diff/legacyLinesDiffComputer.dart` | — | tested |

## 附录 B：**不需要**移植的（P3 采用 `FlutterView` 后）

`view.ts`(995) / `viewLines.ts` / `viewLayer.ts` / `viewContentWidgets` 之外的 viewParts、`mouseHandler.ts`、`textAreaEditContext.ts`(922)、`contentWidgets` 之外的 DOM 层——即台账里剩余 43 个 DOM 视图文件中的绝大多数。这是本方案相对"先把 43 个文件全移植完再做组件"能省下的主要工作量。

---

# 第二阶段：文件名蛇形化（snake_case）

> 追加要求：把移植的 Dart 代码文件改成符合 Dart 规范的 snake_case 文件名。

## A1. 现状实测

`analysis_options.yaml` 引入 `package:flutter_lints/flutter.yaml` → `package:lints/recommended.yaml` → `core.yaml`，其中 `file_names` 规则**已启用**。因此 `dart analyze lib/src/monaco` 当前报告 **871 条** `file_names` info（不计入 error/warning，所以一直没被当作阻塞项）。

| 分类 | 数量 | 示例 |
|---|---|---|
| **已是 snake_case** | 598 | `port_baseline.dart`、`configurations.dart` |
| `lowerCamel` | **847** | `fastDomNode` → `fast_dom_node`、`mockKeybindingService` → `mock_keybinding_service` |
| `PascalCase` | **30** | `TestCodeEditor` 目录下的 `lsp/adapters/TextDocumentSynchronizer` |
| 带点的复合名 | **186** | `typescriptServices.d`、`register.all`、`ts.worker`、`freemarker2-angle-dollar.test` |
| **合计需重命名** | **1,063** | 目标文件名全部可推导，**无前导数字冲突** |

### A1.1 必须特殊处理的 5 处同名冲突

朴素规则会把两个不同文件映射到同一个名字：

| 现有 A | 现有 B | 都会变成 | 处理 |
|---|---|---|---|
| `css/cssWorker.dart`（269L，worker host） | `css/css.worker.dart`（26L，`register.d` 风格入口） | `css_worker.dart` | B 改名 `css_worker_entry.dart`，并在文件头注明与 A 的对应关系 |
| `typescript/tsWorker.dart`（576L） | `typescript/ts.worker.dart`（44L） | `ts_worker.dart` | B → `ts_worker_entry.dart` |
| `html/htmlWorker.dart` | `html/html.worker.dart` | `html_worker.dart` | B → `html_worker_entry.dart` |
| `json/jsonWorker.dart` | `json/json.worker.dart` | `json_worker.dart` | B → `json_worker_entry.dart` |
| `placeholderTextContribution.dart`（89L，真实现） | `placeholderText.contribution.dart`（33L，re-export 门面） | `placeholder_text_contribution.dart` | B → `placeholder_text_contribution_reexport.dart` |

**为什么不统一把两两合并？** 它们的内容完全不同（一个是 576 行的 worker 主实现，一个是 44 行的注册入口 / 一个是 89 行实现，一个是 33 行 `export` 门面）。合并等于重写，违反"1:1 不重构"。

### A1.2 带点名字的保留语义

`.` 在 Dart 文件名里没有语义，但本项目用它编码了 TS 的来源形态：

| 后缀 | 含义 | 保留？ |
|---|---|---|
| `*.test.dart` | 对应上游 `*.test.ts`（262 个） | **保留**，只蛇形化主体：`postiats.test.dart` 不变；`freemarker2-angle-dollar.test.dart` → `freemarker2_angle_dollar.test.dart` |
| `*.d.dart` | 对应上游 `*.d.ts` 类型声明（69 个） | **保留**：`typescriptServices.d.dart` → `typescript_services.d.dart` |
| `*.all.dart` | `register.all.ts` 聚合器 | **保留**：`register.all.dart` 不变 |
| `*.wgsl.dart` | WGSL 着色器源码载体（2 个） | **保留**：`fullFileRenderStrategy.wgsl.dart` 不变 |
| `*.worker.dart` | monaco 的 worker 入口 | 见 A1.1，改名 `*_worker_entry.dart` |

## A2. 影响面

| 面 | 数量 | 说明 |
|---|---|---|
| 需改名的文件 | **1,063** | 引擎 1,661 个 Dart 文件中的 64% |
| 需要改写的 `import` 语句 | **~15,556** 条 | 分布在 `lib/`、`test/`、`example/`、`tool/` |
| `export` 指令 | 80 条 | 引擎内部 barrel |
| `part` / `part of` | 各 1 条 | 需同步 |
| 台账 `PORT_PROGRESS.md` 路径列 | **1,693** 行 | 全表重写 |
| 计划文档 `monaco_editor_1to1_移植计划.md` | 43 处路径 | 仅历史记录，**不改**（见 A4） |
| `docs/port-results/*.json` | 173 个文件的 `dart` 字段 | 仅历史记录，**不改** |

## A3. 执行方案（一次性机械迁移，非分批）

**不要用 IDE 重命名**（1656 个文件、万级 import，逐个会漏）。用一次性脚本 + 两次全量验证：

### 步骤

1. **生成映射表**（冻结）
   ```
   tool/rename/gen_snake_map.dart
   → 输出 tool/rename/snake_map.json  { "旧相对路径": "新相对路径", ... }
   ```
   含 A1.1 的 5 条手工覆盖。人工 review 该 JSON（1,063 条，可 5 分钟扫完）。

2. **预检**
   - 断言所有新路径在文件系统上不存在（除自身）；
   - 断言映射是双射；
   - 记录 `git status` 干净（要求先提交或 stash，见 A5）。

3. **执行改名 + 改写引用**
   ```
   tool/rename/apply_snake_map.dart --dry-run   # 先出报告
   tool/rename/apply_snake_map.dart
   ```
   逻辑：
   - `git mv` 每个文件（保留 history）；
   - 遍历 `lib/ test/ example/ tool/` 下所有 `.dart`，把 `import '…'`、`export '…'`、`part '…'`、`part of '…'` 中的**相对路径**按映射替换（解析后匹配，不用字符串前缀匹配，避免 `foo.dart` 误伤 `foo.dart.bak`）；
   - 绝对 `package:` 路径按映射替换；
   - **不动** 文件内的 `// Port of vscode/src/vs/...` 注释（那是 TS 源路径，与 Dart 文件名无关）。

4. **更新台账**
   - `PORT_PROGRESS.md`：只重写 `dart 路径` 列（第 4 列），其余列不动；
   - `docs/port-results/*.json`：**不改**（历史快照，记录的是当时状态）；
   - `docs/monaco_editor_1to1_移植计划.md`：**不改**（历史记录）。

5. **验证（三重）**
   ```
   dart analyze lib test example        # 期望：0 error / 0 warning，file_names info 从 871 → 0（除保留后缀外）
   flutter test test/monaco_*_test.dart # 期望：7386 passed 不变
   flutter test                         # 全量，含 monaco_flutter
   ```
   再核对：`grep -c "file_names" <(dart analyze lib/src/monaco)` 应为 0。

6. **回滚点**
   整个迁移是**单一 commit**，`git revert` 即完全回退。

### 为什么一次性而不是分批

分批会让映射表在中间状态不完整（A 批改完 B 批未改时，跨批 import 指向哪个名字不明确）。而这一步是纯机械变换、无逻辑改动，一次性做 + 单一 commit 反而是最容易审计和回滚的。

## A4. 明确不改的东西

| 项 | 原因 |
|---|---|
| 文件内的**类名/函数名/变量名** | 这是 Dart 代码元素命名（`PascalCase` 类、`lowerCamel` 成员），符合 lint；只改**文件名**。 |
| `// Port of vscode/src/vs/...` 注释 | 记录的是 TS 源路径，与 Dart 文件名无关。 |
| `docs/` 下的历史文档与 `port-results/*.json` | 历史快照，改写会失真。 |
| `*.test.dart` / `*.d.dart` / `*.all.dart` / `*.wgsl.dart` 的**后缀** | 编码了上游来源形态，有信息价值（见 A1.2）。 |
| `lib/monaco_flutter/` 与 `test/` | 实测**已经是 100% snake_case**（非蛇形文件数 = 0），无需处理。 |

## A5. 前置条件与冲突处理

1. **必须先提交当前工作区。** 当前有大量未提交改动（本会话批次 943–964 的产物 + 并发的 `monaco_flutter` 改动）。建议：
   ```
   git add -A && git commit -m "wip: batches 943-964 + monaco_flutter V14"
   ```
   迁移本身再单独一个 commit。
2. **与并发的 `monaco_flutter` 改动竞争。** 观察到有另一路进程在改 `lib/monaco_flutter/`（时间戳 22:28–22:29）。虽然本次改名不碰 `monaco_flutter/`，但若对方在同一时间提交包含 `lib/src/monaco/` 的 import 改写，会产生冲突。**建议：改名期间暂停该路，或改名后立即 rebase 并跑全量。**
3. **`tool/ts2dart/*.cjs` 里的路径**：这些是 TS 真值脚本，读写的是 `vscode/src/vs/` 与 `tool/ts2dart/_batchNNN_truth.json`，与 Dart 文件名无关；只有 `port_compare.cjs` / `port_verify.cjs` / `_js_semantics_diff_truth.cjs` 里可能硬编码 `lib/src/monaco/...`，需按映射替换（脚本内已有路径常量）。

## A6. 工作量

| 步骤 | 估算 |
|---|---|
| 映射脚本 + 预检 | 2–3 小时 |
| 人工 review 映射表（1,063 条） | 0.5 小时 |
| 执行 + import 改写 | 0.5 小时（脚本） |
| 台账重写 | 0.5 小时 |
| 三重验证 + 修漏（预计 5–15 处） | 2–4 小时 |
| **合计** | **1–1.5 人天** |

## A7. 与主方案的顺序建议

**先做文件名蛇形化，再做引擎接管（P0–P6）。** 理由：
- 改名是纯机械变换，**零逻辑风险**，越早做，之后写的新代码（P0–P6 的适配层）就都建在正确命名上，不必二次改；
- 若先做接管，接管过程会产生大量新 import，之后再改名要额外处理这些新文件；
- 唯一代价是：改名后 `PORT_PROGRESS.md` 的路径列与 `port-results/*.json` 会不一致（前者已更新、后者是历史快照）。建议在 `PORT_PROGRESS.md` 顶部加一行说明：**"2026-12-01 起 dart 路径列已蛇形化；`docs/port-results/*.json` 为历史快照，保留旧名。"**
