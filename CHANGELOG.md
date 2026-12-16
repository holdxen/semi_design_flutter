## Unreleased

### Monaco editor module

- 纯 Dart 编辑内核：Document/PieceTree、CursorCollection、增量 ViewModel identity 路径。
- `SemiCodeEditor`：输入桥/IME composition、剪贴板、撤销重做、多光标、查找替换、折叠、自动缩进/闭合、注释、行操作、snippet、minimap、sticky scroll、rulers、glyph margin、右键菜单、goto line、rename、code action、symbol picker。
- `SemiCodeView`：只读查看器，内部使用只读 controller 与共享渲染管线。
- 语言平台：`LanguageFeatureRegistry`、CancellationToken、hover、completion/suggest、signature help、snippet parser/session、definition/reference、document/workspace symbols、rename、formatDocument/formatSelection、code action、marker、semantic tokens、inlay hints、code lens、document links、document color、inline completion。
- 语言平台渲染/交互：marker underline/overview、hover 浮层（基础 markdown 文本：行内代码/粗体/斜体/换行）、suggest 列表（过滤/排序/详情/键盘/鼠标）、signature 浮层与参数高亮、inlay hints、color underline、code lens、semantic tokens 前景/下划线、document link 下划线与 Ctrl/Cmd+点击、inline completion ghost text（Tab/Ctrl+Right 部分接受/输入消费）。
- Diff：只读 `SemiDiffEditor`；基础可编辑 `EditableDiffEditor`（双 controller、实时 diff、变更行着色、hunk 导航、采用左/右侧、全部左/右侧、行内采用按钮、只读对齐预览）。
- 公开 API：`lib/monaco_editor.dart` 导出 controller/widgets/语言服务/diff/commands/keybindings/decoration/scroll/syntax；`Monaco` standalone facade、`MonacoEditorController.registerCommand`、`extraKeybindings`。
- 示例：`codeEditor` 可编辑页、`codeEditorLanguage` 语言服务 demo、`diffEditor` 只读 diff。
- 文档：计划 v4、API 规格、基线、parity status、发布检查清单、IME 手测清单。
- 测试：`flutter test test/monaco` 当前 995 passed / 118 skipped；`flutter analyze lib/src/monaco test/monaco` 0 errors。benchmark 阈值断言与 `tool/monaco_ci.sh`。

### 已知限制

- 真实 macOS/Web IME 仍需按 `docs/monaco_editor_ime_checklist.md` 手动验证（macOS/Web 编译已分别通过）。
- example Web 默认图标 tree-shaking 当前需 `--no-tree-shake-icons` 绕过（CupertinoIcons codepoint 10003，示例整体问题）。
- `EditableDiffEditor` 的编辑模式尚未实现 spacer 行；提供只读“对齐预览”模式（复用 SemiDiffEditor 的 spacer/对齐）；隐藏未变更区域为基于折叠的简化实现，并支持工具栏切换。
- view zone/block decoration、suggest 触发字符/完整图标、snippet 变量 transform/镜像、semantic tokens 增量/修饰符、LSP adapter 等未完成。
