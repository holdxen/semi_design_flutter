## 未发布

### Monaco editor module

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
- 选项体系（M8；选项计数按 2026-12-23 当前注册表同步）：180 个 upstream editor option key 注册表（`options_registry.dart` / `options.json` / `options_matrix.md`），82 implemented / 17 partial / 81 explicitException；另有 7 个模型/派生 key（4/1/2）与 2 个 standalone key（1/1/0），合计 189 spec：87/19/83；值域 clamp、`detectIndentation`、`SemiCodeView` zoom、`domReadOnly`/`readOnlyMessage`/`ariaLabel`、`wordSeparators`/`multiCursorModifier`/cursor/folding/find/suggest/inlayHints/parameterHints/display/语言特性开关。
- 公开 API：`lib/monaco_editor.dart` 导出 controller/widgets/语言服务/diff/commands/keybindings/decoration/scroll/syntax/options registry；`Monaco` standalone facade 覆盖 38 个导出（模型/编辑器/diff/命令/键位/主题/markers/tokenize/colorize/openers/事件/销毁）；`MonacoEditorController.registerCommand`、`extraKeybindings`。
- 示例：`codeEditor` 可编辑页、`codeEditorLanguage` 语言服务 demo、`diffEditor` 只读 diff。
- 文档：计划 v4、API 规格、基线、parity status、发布检查清单、IME 手测清单。
- 测试（2026-12-24，wave146 后验证）：`flutter test test/monaco` **21275 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-24-monaco-tests-after-wave146.log`）；`flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco` exit 0（0 errors；12 warnings / 268 infos 为既有测试文件的非致命告警）；`options_report` 180 editor key 默认值 0 diff，注册表 189 spec = 180 editor（82 implemented / 17 partial / 81 explicitException）+ 7 model（4/1/2）+ 2 standalone（1/1/0）= 87 implemented / 19 partial / 83 explicitException；独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`docs/porting_audit/monaco_summary.md`）；benchmark 阈值断言与 `tool/monaco_ci.sh`。2026-12-16 M9 历史快照为 1123 passed / 118 skipped（非当前计数）。

### 已知限制

- 真实 macOS/Web IME 仍需按 `docs/monaco_editor_ime_checklist.md` 手动验证（macOS/Web 编译已分别通过）。
- example Web 默认图标 tree-shaking 当前需 `--no-tree-shake-icons` 绕过（CupertinoIcons codepoint 10003，示例整体问题）。
- `EditableDiffEditor` 的编辑模式尚未实现 spacer 行；提供只读“对齐预览”模式（复用 SemiDiffEditor 的 spacer/对齐）；隐藏未变更区域为基于折叠的简化实现，并支持工具栏切换。
- 颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、触摸长按/选区手柄、EditableDiff 编辑态 spacer、LSP adapter、真实设备 IME 矩阵未完成；83 个选项为显式例外（189 = 180 editor + 7 model + 2 standalone；见 `docs/monaco_parity/options_matrix.md`）。
