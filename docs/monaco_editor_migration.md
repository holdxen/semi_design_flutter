# Monaco 编辑器迁移指南（0.0.1 → 0.1.0）

> 适用版本：`semi_design_flutter 0.1.0`（行为变更基线 2026-12-16；当前状态与计数于 2026-12-25 同步）。本版本将 Monaco 对拍从 M0 推进到 M8，迁移动作表保留当时口径。
> 当前对拍状态见 `docs/monaco_parity/status.md`：独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry = 36 verified / 42 partial / 0 open；选项注册表 190 spec = 180 editor（82 implemented / 17 partial / 81 explicitException）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 88 / 19 / 83；公开 facade 覆盖 38 导出。
> 实现状态与已知例外见 `docs/monaco_editor_api.md` §9 与 `docs/monaco_upstream_parity_plan.md` §8。

## 1. 需要检查的破坏性/行为变更

| 领域 | 0.0.1 行为 | 0.1.0 行为 | 迁移动作 |
|---|---|---|---|
| 选项值域 | 原样保存任意值 | 构造时 clamp（`fontSize` 6..100、`lineHeight` 0..150、`letterSpacing` -5..20、`zoomLevel` -5..20、`tabSize`≥1、`wordWrapColumn`≥1、padding≥0） | 若依赖越界值，改为合法值或通过 `extraOptions` 存自定义键（仅显式例外） |
| 行高亮 | `showCurrentLine` 布尔字段 | 新增 `renderLineHighlight` 四模式；`showCurrentLine` 为派生 getter；`copyWith(showCurrentLine:)` 仍兼容 | 需要 gutter/全量高亮时改用 `renderLineHighlight` |
| 光标/折叠/查找等 | 仅 widget 参数或固定行为 | 通过 `MonacoEditorOptions` 的 `cursorStyle`/`cursorBlinking`/`cursorWidth`、`folding`/`showFoldingControls`/`foldingMaximumRegions`、`find`、`wordSeparators`、`multiCursorModifier` 等控制 | 从 widget 参数/硬编码迁移到 options；详见 `docs/monaco_parity/options_matrix.md` |
| 触摸 | 拖动=拖选 | 单指拖动=滚动；tap 在抬起时定位；鼠标/pen 仍拖选 | 移动端手势测试需按新语义更新 |
| 鼠标按下 | 等待 tap deadline 后才定位 | 指针按下当帧定位/选区；Alt/Ctrl+点击多光标（`multiCursorModifier` 可配） | 若自定义手势拦截按下事件，需注意与编辑器 Listener 的先后 |
| 滚轮 | 原始 delta；Ctrl/Meta+滚轮每事件 ±1 | 默认灵敏度 1、Alt×`fastScrollSensitivity`（默认 5）、主方向判定；Ctrl/Cmd+滚轮触控板累计、物理滚轮 ±1，并消费事件 | 若依赖原始 delta，覆盖 `mouseWheelScrollSensitivity`/`fastScrollSensitivity`/`scrollPredominantAxis` |
| 查找栏 | 查找/替换两行常显、宽 460、覆盖顶部 | 宽 419；替换行默认折叠，`Ctrl+H`（macOS `Cmd+Alt+F`）展开并聚焦；顶部让出 40/80px；无结果红色；`Alt+Enter` 全选匹配；替换 Enter/`Ctrl+Alt+Enter`；查找范围跟随所有选区；独立查找/替换历史 | 旧测试/布局若假定替换框常显或宽 460，需更新 |
| `HoverService` | 首个 provider 胜出 | 所有 provider 结果用 `---` 合并 | 若只想显示一个 provider，请在 provider 层控制，或只注册一个 |
| F12/定义/引用 | 总是打开选择器 | 单结果直接跳转；多结果打开选择器；空结果展示空态 | 更新依赖“单结果仍弹窗”的宿主流程 |
| CodeLens | 未 resolve 不显示；叠在源码行 | `CodeLensResolveProvider` 可解析 command；以顶部 lens 条展示，不遮挡源码 | 需要按行位置时等待后续 view zone；`onCodeLensCommand` 回调不变 |
| InlayHint | `Positioned` 叠字 | 注入行文本占宽（折行续行不注入）；`inlayHints.enabled/padding` 可控 | 依赖旧 `monaco-inlay-hint-*` widget key 的测试需改为检查行文本 |
| Diff 行内采用 | 按钮叠在每行第 1 列 | 按钮移到行尾；hunk 上/下一个带动滚动；新增 F7/Shift+F7；编辑态仍无 spacer | 视觉回归需更新；不要再假设按钮在第 1 列 |
| 上下文菜单 | 固定 6–7 项、不移动光标 | 右键先移动光标（不在选区内时）；动态项（转到定义/重命名）；键位标签；边缘避让；Shift+F10/菜单键；方向键/Enter/Esc | 自定义菜单项时检查与动态项的索引/顺序 |
| `keyboardEnabled:false` | 命令仍可能生效 | 完全忽略键盘命令与 fallback 光标移动 | 只读查看器不再需要额外拦截 |
| `Monaco.addEditorAction` | 返回 `void` | 返回 `MonacoSubscription`（可 `dispose` 取消命令） | 语句调用无需修改；需要取消时保存返回值 |
| `MonacoModelService.removeModel` | 仅移除 map | 触发 `onWillDisposeModel` 并交由 `Monaco.disposeModel` 释放 model | 通过 facade 管理生命周期；直接使用 service 时需自行 dispose |
| `Monaco.createWebWorker` / `colorizeElement` | 无 | 显式抛出 `UnsupportedError` | 改用 Dart isolate/自定义语言服务；DOM 着色改用 `tokenize`/`colorize` |
| `SemiCodeEditor` 只读 | `options.readOnly` | 新增 `domReadOnly`/`readOnlyMessage`/`ariaLabel`；`domReadOnly` 断开输入桥，`readOnly` 仍为命令门 | 只读展示优先使用 `readOnly`；需保留命令但禁用 DOM 输入时用 `domReadOnly` |
| 折叠 | 仅静态 `collapsedRegions` | 新增 `foldingRegions` + gutter 折叠按钮、`folding`/`showFoldingControls`/`foldingMaximumRegions` | 宿主需传入完整折叠区域列表以显示折叠控件；仅传 `collapsedRegions` 时仍可显示已折叠区域 |

## 2. 选项迁移速查

```dart
// 0.0.1 常见写法
SemiCodeEditor(
  controller: controller,
  // 光标样式等只能通过 MonacoEditorView 参数，SemiCodeEditor 未透传
);

// 0.1.0：统一走 MonacoEditorOptions
final options = MonacoEditorOptions(
  cursorStyle: MonacoCursorStyle.block,
  cursorBlinking: MonacoCursorBlinking.smooth,
  cursorWidth: 3,
  folding: true,
  showFoldingControls: MonacoShowFoldingControls.always,
  wordSeparators: '_',
  multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
  find: const MonacoFindOptions(
    seedSearchStringFromSelection:
        MonacoSeedSearchStringFromSelection.always,
    loop: false,
  ),
);
controller.options = options;
```

- 190 个 spec（180 editor key + 7 model + 2 standalone + 1 config-schema（`editor.stablePeek`，wave154）；88 implemented / 19 partial / 83 explicitException）的默认值/状态/覆盖测试见 `docs/monaco_parity/options_matrix.md`；未接入行为的 key 为 `explicit exception`，不会静默生效。
- 未建模的显式例外可写 `extraOptions: {'smoothScrolling': true}`，通过 `options.optionValue('smoothScrolling')` 读取。
- 值域越界会被 clamp；如需诊断宿主配置，请先用 `MonacoOptionSpec`（`options_registry.dart`）校验。

## 3. 查找栏迁移

- 旧：`Ctrl+F` 后替换框直接可输入。
- 新：`Ctrl+F` 折叠替换行；`Ctrl+H` 或点击 `▸` 展开并聚焦。`Ctrl+Alt+Enter` 全部替换；`Alt+Enter` 全选匹配。
- `FindController` 新增 `loop`（默认 true）；`setSearchScope` 仍可用，多选区使用 `setSearchScopes`。

## 4. Diff 迁移

- `EditableDiffEditor` 已按维护者决定移除（上游无此组件）；上游的可编辑 diff 是 `DiffEditorWidget` + `readOnly: false` / `originalEditable: true`，移植侧目前只提供只读 `SemiDiffEditor`。维护约定：以后只更新维护 `SemiDiffEditor`；只有上游确有其他独立 diff 组件（`EmbeddedDiffEditorWidget` / `MultiDiffEditorWidget`）时才新增。
- `hideUnchangedRegions` 仍通过折叠简化实现；编辑态 spacer 行、块内联控件尚未实现（§8 C 类）。
- 如宿主自己绘制行内按钮，请勿假设按钮与源码首列重叠。

## 5. 公开 API / standalone facade

- 38 导出的 Dart 映射见 `docs/monaco_editor_api.md` §7；事件返回 `MonacoSubscription`，`Monaco.dispose()` 清理全部资源。
- `createDiffEditor` 返回 `MonacoDiffEditor`（持有 original/modified model 与两个 controller）；Widget 层用 `SemiDiffEditor(originalText: ..., modifiedText: ...)` 渲染同一份文本（可编辑 diff 组件已移除）。
- `tokenize` 是轻量词法 token（keyword/identifier/number/string/delimiter/text），不是 TextMate scope；需要 TextMate 精确 token 请用 `SyntaxHighlighter`。
- `createWebWorker`、`colorizeElement` 显式不支持；`remeasureFonts` 为空操作（Widget 重建时自行度量）。

## 6. 验证与回滚

发布前验证：

```sh
bash tool/monaco_ci.sh
python3 tool/monaco_parity/check_drift.py
python3 tool/monaco_parity/gaps_report.py
flutter test benchmark/monaco_interaction_benchmark_test.dart --reporter expanded
```

当前基线（2026-12-26，wave155 后）：`flutter test test/monaco` **22045 passed / 137 skipped**（`docs/porting_audit/runs/2026-12-26-monaco-tests-after-wave155.log`）；options 190 spec = 88 implemented / 19 partial / 83 explicitException（180 editor key 默认值 0 diff）；旧 78 条 gap registry 36 verified / 42 partial / 0 open；LSP 312（wave155 无变更）；CSS 6729。
2026-12-16 M9 快照（历史）：`flutter test` 全仓 4484 passed / 118 skipped；`test/monaco` 1123 passed / 118 skipped；analyze 0 errors / 0 warnings；options 180/180 默认值 0 diff；gaps 78 verified / 0 open。

若需回滚：本版本无存储/序列化格式变更；controller、widget 与 options 均无外部持久化状态。主要风险来自上面表格中的行为/默认值差异，按版本回退代码即可。

## 7. 已知限制（发布说明须保留）

- 83 个选项为显式例外（当前注册表 190 spec = 180 editor：82 implemented / 17 partial / 81 explicitException + 7 model：4/1/2 + 2 standalone：1/1/0 + 1 config-schema：1/0/0 = 88/19/83，见 `docs/monaco_parity/options_matrix.md`）；真实设备 IME 矩阵、触摸长按/选区手柄、颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、可编辑 diff（`EditableDiffEditor` 已按维护者决定移除，现仅只读 `SemiDiffEditor`）、LSP adapter 未完成。
- 默认键位仅核心子集，未与 379 条快照做全量 diff。
- `createWebWorker`/`colorizeElement` 在 Flutter 侧不可用，调用会抛 `UnsupportedError`。
