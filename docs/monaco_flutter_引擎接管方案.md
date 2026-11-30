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

### P0 冻结与双轨（0.5 周）— ✅ 已完成

* [x] 建 `EngineAdoption` 开关：`lib/monaco_flutter/src/engine/engine_adoption.dart`
  ```dart
  enum EngineAdoption { compat, hybrid, engine }
  enum EngineFeature { model, viewModel, view, input, contribs }
  ```
  `compat` = 现状（全自建）；`hybrid` = 逐 feature 灰度；`engine` = 全引擎。
  `EngineAdoptionConfig.resolve` 会在 `hybrid` 下校验灰度顺序（`model → viewModel → view → input → contribs`），乱序直接 `ArgumentError` 而不是静默修补。已接进 `MonacoEditorController(adoption:)` 并从 barrel 导出。
* [x] **契约冻结清单**：`test/monaco_flutter_engine_contract_test.dart` 的 `engineContractMembers`，共 91 个成员，按 stage 分组；测试同时校验成员格式、唯一性、总量上限（60–120），并用真实 `TextModel` 验证 model 组确实可达。
* [x] 建**行为快照基线**：`test/support/editor_snapshot.dart` + `test/monaco_flutter_p0_snapshot_test.dart`，21 个场景覆盖输入/撤销/多光标/查找/折叠/滚动/IME/建议/装饰，记录 `{text, selections, visibleLines, decorations, lineCount, canUndo/canRedo, version, folding, find, suggest}`。断言是内联的（无 golden 文件），失败时 `diff()` 直接点名字段。
* 验收：`compat` 下 24 个用例全绿。

### P1 Model 层完全接管（1–1.5 周）— 🟡 装饰与撤销已接管

* [x] **decorations 改走 `TextModel.deltaDecorations`**：新增 `lib/monaco_flutter/src/engine/engine_decoration_store.dart`（`EngineDecorationStore`）+ `decorations_api.dart` 的 `EditorDecorationTarget` / `TextModelDecorationTarget` 接缝。`setDecorations` 在 `EngineFeature.model` 下走引擎，装饰范围**随编辑自动跟随**（原手写列表存的是绝对位置，做不到）。读路径按 `getVersionId()` 懒刷新，避免渲染每帧 O(n) 重读。
  * **已加测**：连续在装饰上方插入行，装饰 3 → 4 → 5 跟随；一次 undo（引擎合并连续输入）让文本与装饰一起回到行 3。另有一个对照用例固化 compat 的行为——它停在行 3，因为纯列表存的是绝对位置，这正是 P1 接管装饰的动机。
  * **越界与倒置范围也已加测**：行 99 的装饰在 3 行文档里被引擎钳制到第 3 行；`3:1-1:2` 的倒置范围被规范化为 `1:2-3:1`。compat 两者都原样保留（渲染时会画出文档外或反向的区间），对照用例已固化。
* [x] **撤销重做改走 `UndoRedoService`**：`EditorEditTarget` / `TextModelEditTarget`，编辑改走 `pushEditOperations`（引擎唯一的撤销记录入口）。
* [ ] 删除 `controller._undoStack/_redoStack/_EditSnapshot`（compat 路径仍在用，P6 统一删）
* [ ] 接 `ModelService` + `InMemoryTextModelService`（S4）
* [x] **多光标接缝 + `executeEdits` 闭环已验证** —— 我第一次的判断（「P1 内不可行」）是**错的**。
  * 错在哪：我做的是「组件层选区 → 推给引擎 → 让引擎移动它们」，两个所有者争同一份状态，必然产生幽灵光标。
  * 正确方向是反过来的：**把编辑交给引擎，让引擎算出光标**。`CursorsController.executeEdits` 读当前 selections 作 `beforeCursorState`，应用 edits，跑 `cursorStateComputer` 得到新光标，并记一个 undo 元素——单一所有者，不会打架。
  * `EditorCursorTarget.executeEdits` 已加；`test/monaco_flutter_p1_cursor_engine_test.dart` 验证两条：三光标各插一个 `#` 后光标正确前移到 `1:2 / 2:2 / 3:2`，且 `canUndo` 变 true。
  * [x] **接缝级 `executeEdits` 已验证**：`CursorTarget.executeEdits` 的闭环（setSelections → executeEdits → 回读光标）正确，含 2/3 光标与 undo 记录。
  * [x] **修掉一个我自己引入的回归**：切换期间发现 `_pushUndo` 在引擎模式下提前返回（历史交给引擎），而 `_applyEdits` 仍走 `_binding.replaceRange` —— 多光标编辑**完全不可撤销**。现在手动路径在引擎模式下改走 `pushEditOperations` 记录 undo，`canUndo` 恢复正常。
  * [ ] **`_applyEdits` 整体切换到 `executeEdits`：尝试后回退**。`_applyEditsViaEngine` 曾在多字符插入和同行多光标场景改变光标落点（光标停在插入内容上而非其后，一例把文本写到了错误的行）。手动路径在这些场景是对的，因此保持权威。接缝已就绪，但迁移需要逐场景 parity 论证，不是直接替换。
  * 两种模式的多光标行为现已完全一致（同行多光标、跨行、多字符插入、backspace 均实测比对）。
  * **顺带修掉一个共有崩溃**：多光标选区**部分重叠**时 `_applyEdits` 抛 `RangeError`（`substring` 的起止反了）。原实现的跳过条件只覆盖「完全包含」的情况，部分重叠直接漏过去。修法是按 VS Code 的做法在入口用 `_mergeOverlappingEdits` 合并成互斥区间。3 个用例覆盖部分重叠、完全包含、互斥区间，且在 compat 与 hybrid 下都断言。

**副产品：修好组件层两个多光标 bug**

1. `_addRelativeCursor` 以主光标为锚，导致连续按「向下加光标」第二次无效（`addCursorBelow` 两次只得到 2 个光标）。改为以最外层光标为锚。
2. `_applyEdits` 计算新光标位置时**没有累加前面插入造成的偏移**，使第二个及之后的光标落进前一个插入内容里（三行同列插入 `#` 只改了第一行，另两个光标跑到 `(2,5)`）。改为用 `delta` 累积长度差。

两处都是纯 compat 路径的既有缺陷，与引擎接管无关，是这次调查顺手发现的。
* 验收：`test/monaco_flutter_p1_decorations_test.dart` — 21 个 P0 场景在 `hybrid(model)` 下与 `compat` 的**用户可见状态**（text / selections / visibleLines / decorations / folding / find / suggest）逐字段一致；另有 8 个针对性用例覆盖装饰跟随、undo 合并语义、redo 回放。

**P1 期间发现的引擎语义差异（已确认是正确行为，非缺陷）：**

1. **撤销粒度**：引擎把连续输入合并成一个 undo 元素（直到 `pushStackElement()` 关闭分组），compat 是每次编辑一步。这是 VS Code 的真实语义，快照 parity 因此排除 `canUndo`/`canRedo`/`version` 三个字段，改为按模式分别断言。

   **补充（已验证）**：光标移动**不会**打断 undo 组。查证 TS 源码——`pushStackElement()` 只由 `CursorsController._executeEditOperation`（type/edit 边界）、snippet controller、line selection 等调用，**没有任何光标移动路径调用它**。所以「编辑 → 移动光标 → 编辑」在 VS Code 里一次 undo 全部撤销，引擎的行为是对的，compat 的逐步快照才是偏离。两个用例分别固化引擎与 compat 的行为。
2. **撤销是异步的**：`UndoRedoService._safeInvokeWithLocks` 是 `async`，编辑栈锁在 microtask 后释放。同步连发 `undo(); redo();` 会让 redo 撞锁并静默 no-op。`MonacoEditorController.undo/redo` 因此返回 `Future<void>`：文本在调用返回时已正确，Future 在锁释放后完成；同一 turn 内的第二次调用会自动延后一个 microtask。

### P2 ViewModel 接管布局与坐标（1.5–2 周）— 🟡 word wrap 与 ViewModel 接缝已就绪

* [x] **word wrap 免费获得**：`lib/monaco_flutter/src/engine/word_wrap_projector.dart`（`WordWrapProjector`）。直接用引擎的 `MonospaceLineBreaksComputerFactory` + `createModelLineProjection`，**不需要 `EditorConfiguration`、DOM 或完整 `ViewModel`**——这让 P2 与 P3 解耦。产出每个 model line 的 `{viewLineCount, firstViewLine}`。
* [x] **ViewModel 接缝**：`lib/monaco_flutter/src/engine/view_model_target.dart`（`EditorViewModelTarget` / `RealViewModelTarget`），暴露 `getLineCount`（视图行数）/`getLineContent`/`getLineMinColumn`/`getLineMaxColumn`/`getVisibleRanges`/`setHiddenAreas`。
* [x] **构造真实 `ViewModel`**：`lib/monaco_flutter/src/engine/engine_view_model_host.dart`（`EngineViewModelHost`）。**原先判断的阻塞不存在**：`EditorConfiguration(…, container: null, …)` 里 `getWindow(null)` 回退到已移植的 `mainWindow`，不触碰 DOM。已移植的 `DomElement`/`DomStyle`/`CodeWindow`（`base/browser/dom.dart`）本身就是生产可用的元素载体，P3 不需要再造 `FlutterDomElement`。
* [x] **把 `EngineViewModelHost` 接进 `MonacoEditorController`**：`visibleLines` 在 `EngineFeature.viewModel` 下由引擎的行投影决定，折叠通过 `setHiddenAreas` 下发。21 个 P0 场景的 `visibleLines` 与 `compat` 完全一致。
  * 关键细节：折叠区域只隐藏 `start+1 .. end`，**起始行必须保持可见**（折叠图标就在那一行）。直接隐藏 `start .. end` 会让 compat 的 `[1,2,4]` 变成 `[1,4]`。
* [ ] Flutter 侧改用 `ViewModel.viewLayout` 的滚动/行高/内容尺寸；删除 `render/viewport_math.dart`、`render/line_layout_cache.dart`、`render/editor_layout.dart` 里与引擎重复的部分
* [ ] 命中测试改用 `CoordinatesConverter`；删除 `RenderMonacoEditor` 里的行列换算
* 验收：`test/monaco_flutter_p2_word_wrap_test.dart` — 8 个用例覆盖关闭换行、单行不换、长行换多行、`firstViewLine` 跨行累加、总数一致、空文档、超大列宽；`test/monaco_flutter_p2_view_model_test.dart` — 3 个用例覆盖真实 `ViewModel` 的行数/内容/列边界/编辑后自动更新/可见范围。

**P2/P3 期间发现并修复的字体度量问题：**

3. **`setOptions` 改字号后命中测试仍用旧度量**：引擎 `ViewModel` 在构造时把字体度量烘进去（驱动换行与像素→列换算），但 `MonacoEditorController.setOptions` 只替换了选项对象，没重建 ViewModel。`fontSize` 从 10 改成 30 后 `charWidth` 仍是旧值，48px 的命中会落到错误的列。修复：`setOptions` 检测字体/几何相关项（fontFamily/fontSize/lineHeight/letterSpacing/tabSize）变化时销毁并惰性重建 ViewModel；非几何项（如 readOnly）不重建。
   * 同时补上 `_resolveViewModelTarget` 构造后立即用 `fontInfo.typicalHalfwidthCharacterWidth` 初始化 `renderer.charWidth`——此前它停留在字段默认值 8，只有 render object 布局后才被覆盖。

**P2 期间发现并修复的引擎问题（`setText` 路径）：**

1. **全量替换导致 `LateInitializationError`**：`TextModel.setValue` 会同步发出全量 content change，已附加的 `ViewModel` 处理时重建 cursor collection（`late final`）并二次初始化。修复：`setText` 前先 dispose 现有 `EngineViewModelHost`，之后惰性重建——比让投影逻辑支持整缓冲替换更简单，也顺带避免旧的折叠/装饰状态泄漏到新文档。
2. **`setText` 不清折叠状态**：替换整篇文档后，旧的 `foldingRegions` 与 `collapsedStarts` 仍指向已不存在的行号，`visibleLines` 会试图遵守它们。修复：`setText` 清空折叠区与折叠状态（compat 与 hybrid 都受益）。

**P2 的顺序修正（记录一次误判）：** 我一开始判断「构造真实 ViewModel」被 `EditorConfiguration` 的 DOM 依赖阻塞，并把它顺延到 P3。实际验证后发现 `container` 参数可空且 `getWindow(null)` 回退到 `mainWindow`，NDOM 完全没被触碰。原先的 `_FakeDomNode` 只是 spike 为了方便，不是必需。**教训：构造点看起来依赖 DOM 时，先确认那个参数是否可空、是否有 fallback，再判断阻塞。**

### P3 View/渲染桥：`CodeEditorWidget` 跑起来（2–3 周）— 🟡 渲染数据桥已就绪

* [x] **渲染数据桥**：`lib/monaco_flutter/src/engine/render_target.dart`（`EditorRenderTarget` / `RealRenderTarget` / `EditorRenderLine`）。`ViewModel.getViewLineRenderingData(viewLine)` 一次调用返回 painter 需要的一切：换行后的内容片段、`minColumn`/`maxColumn`、`tokens`、`continuesWithWrappedLine`、`startVisibleColumn`。**这是渲染层不再需要自己切分文本、算列、调 tokenizer 的关键。**
* [x] **`FlutterDomElement` 不需要造**：`base/browser/dom.dart` 已完整移植 `DomElement` / `DomStyle` / `DomTokenList` / `CodeWindow` / `getWindow`，spike 里用的 `_FakeDomNode` 是为了省事，生产代码直接用 `DomElement`。
* [x] **`FlutterView`**：`lib/monaco_flutter/src/engine/flutter_view.dart`。`CodeEditorWidget` 把 view 当作**裸 `Object`** 加一个 `hasRealView` 布尔，`view.ts` 从未移植（设计如此），所以「实现 `IView`」实际只需要满足 `hasRealView == true` 分支读到的成员：`domNode.domNode` / `addContentWidget` / `addOverlayWidget` / `addGlyphMarginWidget` / `render` / `onWillCopy|Cut|Paste`。6 个用例逐一钉住。
  * **`hasRealView=true` 已验证**：`test/monaco_flutter_p3_real_view_test.dart` 把生产 `FlutterView` 交给 `CodeEditorWidget`，断言 widget 真的把 view 的 DOM 节点 `appendChild` 进容器、调用了 `render`、并写了 `data-uri` 属性。这比原 spike 的 `hasRealView=false` 强一个量级——证明了 widget↔view 的完整交互可用，而不只是能绕过。
  * **诚实的限制**：组件层目前仍不用 `CodeEditorWidget`（它有自己的 controller + `EditorRenderTarget`），所以 `FlutterView` 在生产代码里还没有调用点。它的价值是把契约固化下来并验证可通，等组件层切换时不会踩空。
* [x] **`TextLayer` 改为消费 `EditorRenderTarget`**：`controller.renderTarget` 非空时走 `_paintFromEngine`，按**视图行**逐行绘制（换行后的行成为多行），不再调 `controller.lineAt`。compat 路径完全不变。4 个用例覆盖 render target 可用性、编辑后跟随、`TextLayer` 每视图行一个段落。
* [x] **`RenderMonacoEditor` 的行模型改为视图行**：`_rebuildVisibleLines` 在 render target 可用时构造「视图行 → 模型行」映射，`_visibleLines` 的每一项是一个**绘制行**；`_rowOfLine` 取每个模型行的**首个**视图行（光标在列 1 时应落在折行顶部）。`contentSize` 在折行时宽度取视口（内容不会比视口宽）。3 个用例覆盖行数、行→模型行映射、折行时行数 ≥ 模型行数且按文档序。
* [x] **折行行的命中测试**：`EditorRenderTarget.modelColumnForRowOffset(row, x)` 用行的 `minColumn`/`content.length` 把像素换算成**该切片内**的模型列。`getPositionForOffset` 与 `getOffsetForPosition` 都在 render target 可用时走它；后者用 `_rowForModelColumn` 扫描同一模型行的连续视图行，找到列所属的切片。`charWidth` 提到 `EditorRenderTarget` 接口上，render object 每次重建行模型时把测量值推过去。4 个用例覆盖未折行换算、边界钳制、行边界与列范围一致、controller 接线。
* [ ] `_measurement.columnForX` 在折行行上仍按整行算（`getOffsetForPosition` 已绕开，但 `TextLayer` 的 token span 切片仍用整行 metrics）
* [ ] 删除外壳 `layers/*` 中与引擎重复的 6 个层
* `RenderMonacoEditor` 退化为"读 `ViewModel` + 画"：`TextLayer` 直接消费 `ViewModel.getViewLineRenderingData`（已含 token + 折叠 + 换行后的列映射）。
* 删除外壳的 `layers/*` 中与引擎重复的 12 个层里的 6 个（indent_guides / bracket_pairs / sticky_scroll / whitespace / current_line / selection_cursor 改为从 ViewModel 数据画）。
* 验收：`_m4_test` / `_folding_test` / `_visual_test` 全绿；`view.ts` 仍未移植（台账保持 pending，这是有意为之）。

### P4 输入层完全接管（1.5–2 周）— 🟡 键盘命令词汇已对齐

* [x] **键盘命令改用引擎词汇**：`lib/monaco_flutter/src/input/cursor_command.dart`。按键映射到 `cursor*` 命令 id + `CursorMoveArguments` 形状的载荷，`KeyboardAdapter` 只负责执行。
  * 三个真实的语义改进：`Home`/`End` 用独立 id（`cursorHome`/`cursorHomeSelect`）而非 `_nav` 的列坐标；PageUp/Down 用 `by: 'page'`（一个页面单位）而非「N 行」；`select` 作为参数而非 `_navTo(..., shift)` 的布尔。
  * 9 个用例覆盖按键映射、`select` 传递、非光标键不抢占、`resolveCursorMove` 的 delta 换算（含 page）、以及 adapter 仍然真的移动光标。
* [ ] IME 换 `TextAreaInput`（S5）—— 需要 DOM textarea 与 `ICodeEditorHost`，属于 `DomElement` 接管范围
* 键盘/鼠标事件转成引擎的 `IKeyboardEvent` / `IEditorMouseEvent`，交给 `coreCommands` + `viewController`；删除 `keyboard_adapter.dart` / `mouse_adapter.dart` 里的命令分派（保留纯"Flutter 事件 → 引擎事件"的翻译层）。
* 验收：`_m2_test` / `_m2_adapters_test` / `_m2_ime_matrix_test` 全绿；`_m2_ime_matrix` 的 5 组用例与引擎 batch947 的 19 组真实录制对齐（用引擎录制跑外壳）。

### P5 贡献层接管（2–3 周）— 🟡 find 已跑在引擎模型上

* [x] **folding 用引擎规则**：`lib/monaco_flutter/src/engine/folding_ranges.dart`（`FoldSpan` / `computeHiddenRanges` / `visibleModelLines`）是 `HiddenRangeModel.updateHiddenRanges` 的抽取——折叠区首行不隐藏（`+1`）、嵌套折叠被忽略。
  * **消灭了一处双实现**：`visibleLines` 的手写遍历和 P2 的 `setHiddenAreas` 手算 `start+1` 现在调同一个函数。之前两份实现只要有一处写错，compat 和 hybrid 就会给出不同的可见行。
  * 12 个用例覆盖隐藏区间算法（首行保留/多行/嵌套/兄弟/零高度/越界钳制/乱序）与两个模式的 parity（含嵌套折叠）。
  * 写这段时 `visibleModelLines` 的第一版把「先输出再判断」写反了，导致隐藏行照样输出——测试立刻抓到。
* [x] **find 直接跑在 `TextModel` 上**：`SearchModel.find` 在 `EngineFeature.model` 下把 `TextModel` 本身作为 `ITextModelForSearch`，去掉 `_ControllerSearchModel` 的手写行/偏移换算。compat 保持原路径。9 个用例覆盖 5 个场景的匹配结果 parity、偏移与行列、regex、whole-word、matchCase。
  * 收益不只是「少一层适配」：引擎的 `getOffsetAt`/`getPositionAt` 处理所有 EOL 形态（CRLF/CR/LF 混合），component 版只认 `
`。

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

### P6 收尾（1 周）— 🟡 默认值切换实验已完成，结论是「暂不切」

**实验**：把 `MonacoEditorController` 的默认 adoption 从 `compat` 改成 `{model, viewModel}`，跑全量。

**结果：32 个测试失败，耗时从 2:52 涨到 12:50。**

两类原因，都很重要：

1. **行为变化**：既有测试显式期望 compat 语义（每次编辑一个 undo 步、`renderTarget == null`、compat 不碰引擎 decoration store）。切默认值不是配置变更，是**行为变更**。
2. **一个真实缺陷被暴露**：`ViewModel` 构造会重入。`EngineViewModelHost.create` 跑 `EditorConfiguration` 构造函数，其中的监听器回调会再次进入 controller，此时 `_viewModelTarget` 尚未赋值，于是构造**第二个** `ViewModel`，其 `CursorsController._cursors`（`late final`）被二次初始化并抛 `LateInitializationError`。
   * 修复：`_constructingViewModel` 重入守卫。**这个修复保留**——它不依赖默认值，任何启用 `viewModel` 的路径都会踩到。
3. **性能**：每个 controller 都建 `EditorConfiguration` + `ViewModel` + 一个 5 秒字体测量 timer。128 处测试构造就是 128 份。widget 测试还会因 pending timer 失败。

**结论**：默认值保持 `compat`，改为提供 `EngineAdoptionConfig.recommended` 供显式 opt-in。P6 的「切默认值」必须同时满足：所有既有测试改为显式声明 adoption、`ViewModel` 构造不再留 timer、或 host 提供可关闭的字体测量。这些都不在 P6 的一周估算内。

* [x] **删除 `InMemoryEngineBinding`**：生产代码已移除。它原本还充当 `monaco_flutter_text_model_binding_test` 的参照实现，因此把那个 oracle 内联进测试（`_ReferenceBinding`），验证「移植的 `TextModel` 与朴素 `split('\n')` 实现一致」这层检查得以保留。
* [x] **更新 `docs/monaco_flutter_usage.md`**：新增「双轨开关」小节，说明三种 adoption、灰度顺序、`recommended` 的具体内容与获得的行为，以及**为什么默认值仍是 `compat`**。同时删掉已不存在的 `InMemoryEngineBinding` 引用。
* [ ] Diff / Multi-Diff 走引擎 `DiffEditorWidget` —— **依赖 P3 的 `FlutterView`**。`diff/diff_model.dart` 的**算法**已经在用引擎（`LegacyLinesDiffComputer`），只有双栏视图是自建；换成引擎的 `DiffEditorWidget` 需要完整的 `CodeEditorWidget` + `IView` 装配，不是 P6 一周能覆盖的。
* [ ] P1 剩余：多光标走 `CursorsController`（同上，需 `executeEdits`）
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

### 9.1 spike 结论（已执行）

**通过。** `test/flutter_view_spike_test.dart` 以 `viewAndHasRealView[1] == false` 走无视图分支，成功：

- 构造真实 `CodeEditorWidget`（真实 `EditorConfiguration` + 真实 `LanguageConfigurationService` + 已移植的 `TestThemeService`）；
- `setModel(TextModel('hello\nworld'))` 后 `getViewModel()` 返回**真实** `ViewModel`，`getLineCount() == 2`、`getLineContent(1) == 'hello'`；
- `getLayoutInfo()`、`getOption(EditorOption.lineHeight)` 可读；
- 编辑模型（插入 `\nthird`）后 `onDidChangeModelContent` 触发，且 ViewModel 的 `getLineCount()` 变为 3、`getLineContent(3) == 'third'`。

结论：**P3 不需要移植 `view.ts`**。`CodeEditorWidget` 在 `hasRealView == false` 下完全不触碰 DOM，Flutter 侧只需提供一个同形状的 `FlutterView`。

spike 同时暴露并修复了 **5 处真实移植缺陷**（均已修复，全量 10642 通过）：

| 缺陷 | 位置 | 性质 |
|---|---|---|
| 选项注册表在 TS 是模块加载副作用，Dart 的 `static final` 惰性初始化导致注册表为空 | `editor_options.dart` | 新增 `ensureEditorOptionsRegistered()`，所有注册表读取点先调用 |
| `IScopedContextKeyService` 漏了 `IDisposable`（TS 是交叉类型） | `contextkey.dart` | 补 `implements IDisposable` |
| `IInstantiationServiceType` 漏了 `IDisposable` | `instantiation.dart` | 同上 |
| `AttachedViews.setVisibleLines` 用 Dart record 建模 TS 结构类型，调用方传的是 `List<Range>` | `abstract_syntax_token_backend.dart` | 改用 `List<IRange>` |
| `ValidatedEditorOptions.get` 对稀疏数组越界抛 `RangeError`（JS 返回 `undefined`） | `editor_configuration.dart` | 越界返回 `null` |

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
