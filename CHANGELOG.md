## 未发布

### Semi 组件：对齐上游 v2.106.0（2026-12-25）

按 [上游 v2.106.0 更新分诊](docs/upstream_v2.106.0_triage.md) 落地 12 个 P1 + 5 个 P2，均为已移植组件行为修复：

- **Slider**：步进吸附改为从 `min` 起算（`step=1` 也吸附），输出取整保留 `min` 的小数精度并对取整结果 clamp 到 `max`；新增 `validateStatus` / `semanticsLabel` / `semanticsHint` 并透传到每个手柄，`SemiFormSlider` 接入校验状态与错误/帮助提示语义。
- **TimePicker**：运行时改 `format`/`use12Hours` 后按已解析值重新格式化（不再用新 format 重解析 String seed 导致清空）；`disabled` 后面板点击/选列（含 inline）不再改值。
- **Navigation**：数字 `itemKey` 的 Sub 标题匹配字符串 `selectedKeys`；`selectedKeys`/`openKeys` 按内容判变化，items 新 List 重建时仅新解析出的 selected key 才自动展开祖先（不再把用户手动收起的子菜单重新打开）。
- **Notification / Modal**：离场期忽略 Notification 关闭钮的重复点击；Modal 从 `visible=false` 起立即停用 Esc/焦点并归还焦点，引擎路与区域路一致，重开恢复。
- **Upload**：图片墙 add 卡可 Tab 聚焦、Enter/Space 激活、具备 button 语义且 disabled 不可用；粘贴读取按代次失效，禁用/关闭后的迟到成功与错误均丢弃。
- **Tooltip / AutoComplete / Avatar**：Tooltip 不再给触发物额外增加 Tab 停点（hover/custom wrapper 不进入 traversal）；AutoComplete 输入/列表/option 增加 `expanded`、`controlsNodes`、`identifier`、active option `focused` 语义（`SemanticsRole.comboBox` 在当前 Flutter debug 检查未实现，暂不设置）；Avatar `onImageError` 每 src 版本只报一次并接收 error 对象（回调签名改为 `bool Function(Object? error)`）。
- **InputNumber / Toast**：移植 v2.106.0 的指数小数/MAX_SAFE 算术与回退（修复 `1e-300` 步进 NaN、`1e307` 变 Infinity 等）；Toast 离场后不再起旧计时器、离场中同 id 复出保留原槽位并重新进场。
- **Locale**：从 `@douyinfe/semi-ui@2.106.0` 重新生成 57 个语言包（ar/hi_IN/ko_KR/tr_TR 43 个已有文案更新、3 个 `imageCrop` 补齐、tr `Pagination.page` 显式空串，并补齐 55 个 locale 的 `selectTime`）；生成器缓存按 tag 隔离。

回归：`flutter test test/*.dart` 3529 passed（[日志](docs/porting_audit/runs/2026-12-25-semi-v2.106.0-tests.log)）。

### Monaco editor module

- **编辑器滚动条管理 parity（wave155）**：`EditorScrollbar` 补齐 `hidden`/`auto`/`visible` 自动显隐（悬停/区域内移动 reveal、滚动后 500ms 隐藏、拖动保持、`AnimatedOpacity` 100ms 淡入 / 800ms 淡出）、track 箭头（Codicon，50px 步进 + 200ms 后约 24fps 重复）、thumb 长度/行程/箭头 inset 拖动锚点、`scrollByPage` 翻页、Windows 正交偏移 140px 复位、context menu；`MonacoEditorView` 接入 `scrollbar.*` 全部子选项（visibility/size/sliderSize/hasArrows/arrowSize/scrollByPage/handleMouseWheel/alwaysConsumeMouseWheel/ignoreHorizontalScrollbarInContentHeight）、内容高度含横条、竖条宽度预留与滚轮消费语义，`SemiCodeEditor`/`SemiCodeView` 整编辑器悬停通知；diff pane（`DiffPane`/`DiffEditorPane`）接入可见性/箭头/scrollByPage 与 reveal，split diff 共享 `EditorScrollState` 的 content/viewport 尺寸改由 modified pane 独占（original 不再写），修完全新增时水平滚动条消失/无法拖动。新增 `scrollbar_visibility_test` 11、`scrollbar_arrows_test` 5、`scrollbar_content_height_test` 7、`scrollbar_wheel_options_test` 3、`diff_scrollbar_reveal_test` 5 并更新 `scrollbar_test`/`scrollbar_contextmenu_upstream_test`/`semi_code_view_test`；full `flutter test test/monaco` 22045 passed / 137 skipped。

- 按维护者决定移除 `EditableDiffEditor` 及其导出、example `editableDiff` 页与相关测试。上游只有 `DiffEditorWidget`（可编辑性由 `readOnly` / `originalEditable` 选项控制），不存在独立的 editable diff 组件；该名字是移植侧自造的。
- 维护约定：diff editor 以后只更新维护 `SemiDiffEditor`，不再新增独立 diff widget；只有上游确实存在其他独立组件（`EmbeddedDiffEditorWidget` / `MultiDiffEditorWidget`）时才按上游名字新增。将来若需要 editable diff，作为 `SemiDiffEditor` 的 `readOnly` / `originalEditable` 选项实现。
- 影响：`MonacoDiffEditor.goToDiff` / `accessibleDiffViewerNext` 依赖宿主 widget 注册对应命令，内置实现随组件一起移除；`revealFirstDiff` 需通过 `modifiedHandle` 定位；`renderMarginRevertIcon` 选项目前无消费方（inert）。

## 0.1.0 — 2026-12-16

### Monaco editor module

- 纯 Dart 编辑内核：Document/PieceTree、CursorCollection、增量 ViewModel identity 路径。
- `SemiCodeEditor`：输入桥/IME composition、剪贴板、撤销重做、多光标、查找替换、折叠、自动缩进/闭合、注释、行操作、snippet、minimap、sticky scroll、rulers、glyph margin、右键菜单、goto line、rename、code action、symbol picker。
- `SemiCodeView`：只读查看器，内部使用只读 controller 与共享渲染管线。
- 语言平台：`LanguageFeatureRegistry`、CancellationToken、hover、completion/suggest、signature help、snippet parser/session、definition/reference、document/workspace symbols、rename、formatDocument/formatSelection、code action、marker、semantic tokens、inlay hints、code lens、document links、document color、inline completion。
- 语言平台渲染/交互：marker underline/overview、hover 浮层（多 provider 合并/上下翻转/可交互）、suggest 虚拟列表（滚动/详情侧栏/range/commitCharacters/filterText/Enter 策略/触发字符）、signature 浮层（Ctrl+Shift+Space、重载切换、参数文档）、inlay hints（注入行文本占宽）、code lens（resolve + 顶部 lens 条）、document colors（色块+下划线）、document links（tooltip/悬停高亮/Ctrl+点击）、semantic tokens、inline completion ghost text（range/filterText/部分接受）。
- M5–M7 交互补齐：KeyChord/默认核心键位/`when` 上下文、列选矩形、Alt+点击/多光标、内部文本拖放、触摸滚动、按下即定位、滚轮灵敏度/Alt 快滚/缩放累计、minimap 重绘、overview ruler 坐标、find 419 布局/替换折叠/Ctrl+H/Alt+Enter/多选区范围/独立历史、picker 单结果直达/过滤/空态/符号名/工作区实时结果、Code Action 分组/disabled/preferred/command/空态、Rename 预填/校验/rejectReason/预览、右键菜单边缘避让/键位标签/Shift+F10、浮层语义与焦点环、gutter 折叠控件/颜色色块/链接 tooltip、EditableDiff hunk 导航滚动/F7。
- 选项体系（M8；选项计数按 2026-12-25 当前注册表同步）：180 个 upstream editor option key 注册表（`options_registry.dart` / `options.json` / `options_matrix.md`），82 implemented / 17 partial / 81 explicitException；另有 7 个模型/派生 key（4/1/2）、2 个 standalone key（1/1/0）与 1 个 config-schema key（1/0/0；wave154 `editor.stablePeek`），合计 190 spec：88/19/83；值域 clamp、`detectIndentation`、`SemiCodeView` zoom、`domReadOnly`/`readOnlyMessage`/`ariaLabel`、`wordSeparators`/`multiCursorModifier`/cursor/folding/find/suggest/inlayHints/parameterHints/display/语言特性开关。
- 公开 API：`lib/monaco_editor.dart` 导出 controller/widgets/语言服务/diff/commands/keybindings/decoration/scroll/syntax/options registry；`Monaco` standalone facade 覆盖 38 个导出（模型/编辑器/diff/命令/键位/主题/markers/tokenize/colorize/openers/事件/销毁）；`MonacoEditorController.registerCommand`、`extraKeybindings`。
- 示例：`codeEditor` 可编辑页、`codeEditorLanguage` 语言服务 demo、`diffEditor` 只读 diff。
- 文档：计划 v4、API 规格、基线、parity status、发布检查清单、IME 手测清单。
- 测试（2026-12-26，wave155 后验证）：`flutter test test/monaco` **22045 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-26-monaco-tests-after-wave155.log`）；`flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco` exit 0（0 errors；12 warnings / 271 infos 为既有非致命告警）；`options_report` 180 editor key 默认值 0 diff，注册表 190 spec = 180 editor（82 implemented / 17 partial / 81 explicitException）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 88 implemented / 19 partial / 83 explicitException；独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`docs/porting_audit/monaco_summary.md`）；benchmark 阈值断言与 `tool/monaco_ci.sh`。2026-12-16 M9 历史快照为 1123 passed / 118 skipped（非当前计数）。

### 已知限制

- 真实 macOS/Web IME 仍需按 `docs/monaco_editor_ime_checklist.md` 手动验证（macOS/Web 编译已分别通过）。
- example Web 默认图标 tree-shaking 当前需 `--no-tree-shake-icons` 绕过（CupertinoIcons codepoint 10003，示例整体问题）。
- `EditableDiffEditor` 的编辑模式尚未实现 spacer 行；提供只读“对齐预览”模式（复用 SemiDiffEditor 的 spacer/对齐）；隐藏未变更区域为基于折叠的简化实现，并支持工具栏切换。
- 颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、触摸长按/选区手柄、EditableDiff 编辑态 spacer、LSP adapter、真实设备 IME 矩阵未完成；83 个选项为显式例外（190 = 180 editor + 7 model + 2 standalone + 1 config-schema；见 `docs/monaco_parity/options_matrix.md`）。
