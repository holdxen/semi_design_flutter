## Unreleased

### Monaco editor module

- 纯 Dart 编辑内核：Document/PieceTree、CursorCollection、增量 ViewModel identity 路径。
- `SemiCodeEditor`：输入桥/IME composition、剪贴板、撤销重做、多光标、查找替换、折叠、自动缩进/闭合、注释、行操作、snippet、minimap、sticky scroll、rulers、glyph margin、右键菜单、goto line、rename、code action、symbol picker。
- `SemiCodeView`：只读查看器，内部使用只读 controller 与共享渲染管线。
- 语言平台：`LanguageFeatureRegistry`、CancellationToken、hover、completion/suggest、signature help、snippet parser/session、definition/reference、document/workspace symbols、rename、formatDocument/formatSelection、code action、marker、semantic tokens、inlay hints、code lens、document links、document color、inline completion。
- 语言平台渲染/交互：marker underline/overview、hover 浮层、suggest 列表（过滤/排序/详情/键盘/鼠标）、signature 浮层与参数高亮、inlay hints、color underline、code lens、semantic tokens 前景/下划线、document link 下划线与 Ctrl/Cmd+点击、inline completion ghost text（Tab/Ctrl+Right 部分接受/输入消费）。
- Diff：只读 `SemiDiffEditor`；基础可编辑 `EditableDiffEditor`（双 controller、实时 diff、变更行着色、hunk 导航、采用左/右侧、全部左/右侧）。
- 公开 API：`lib/monaco_editor.dart` 导出 controller/widgets/语言服务/diff/commands/keybindings/decoration/scroll/syntax；`Monaco` standalone facade、`MonacoEditorController.registerCommand`、`extraKeybindings`。
- 示例：`codeEditor` 可编辑页、`codeEditorLanguage` 语言服务 demo、`diffEditor` 只读 diff。
- 文档：计划 v4、API 规格、基线、parity status、发布检查清单、IME 手测清单。
- 测试：`flutter test test/monaco` 当前 986 passed / 118 skipped；`flutter analyze lib/src/monaco test/monaco` 0 errors。benchmark 阈值断言与 `tool/monaco_ci.sh`。

### 已知限制

- 真实 macOS/Web IME 仍需按 `docs/monaco_editor_ime_checklist.md` 手动验证。
- `EditableDiffEditor` 尚未实现 spacer 行、隐藏未变更区域与块内联控件。
- view zone/block decoration、hover markdown、suggest 触发字符/完整图标、snippet 变量 transform/镜像、semantic tokens 增量/修饰符、LSP adapter 等未完成。
'''
python3 - <<'PY'
from pathlib import Path
p=Path('docs/monaco_editor_release_checklist.md')
s=p.read_text().replace('- [ ] changelog 最终整理', '- [x] CHANGELOG 整理（Unreleased 段落）')
p.write_text(s)
p=Path('docs/monaco_editor_计划_v4.md')
s=p.read_text().replace('''> `EditorDecoration`/`EditorScrollState`/`SyntaxHighlighter` 等视图扩展导出，API 文档公开扩展点已按现状校对。
> 测试 **986 passed / 118 skipped**。
''','''> `EditorDecoration`/`EditorScrollState`/`SyntaxHighlighter` 等视图扩展导出，API 文档公开扩展点已按现状校对；
> `EditableDiffEditor` 支持全部左/右侧、CHANGELOG 已整理。测试 **986 passed / 118 skipped**。
''')
p.write_text(s)
p=Path('docs/monaco_parity/status.md')
s=p.read_text().replace('- [x] 基础可编辑 diff（EditableDiffEditor：双 controller、实时 diff、变更行着色、hunk 导航/采用左/右侧）', '- [x] 基础可编辑 diff（EditableDiffEditor：双 controller、实时 diff、变更行着色、hunk 导航/采用左/右侧/全部左/右侧）')
p.write_text(s)
PY
