# Monaco for Flutter — 使用指南

`lib/monaco_flutter/` 是纯 Flutter 自绘的代码编辑器组件（不依赖 DOM），驱动已移植的 Monaco 引擎语义。

```dart
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
```

## 1. 最小编辑器

```dart
final MonacoEditorController controller = MonacoEditorController(
  text: 'void main() {\n  print("hi");\n}',
  languageId: 'dart',
  options: const MonacoEditorOptions(fontSize: 14),
);

MonacoEditor(controller: controller)
```

> 组件需置于 `MaterialApp` / `Scaffold` 内（查找栏/右键菜单/IME 需要 Material 环境）。

## 2. 常用能力

| 能力 | API |
|---|---|
| 文本 | `controller.setText`, `insertText`, `deleteBackward`, `replaceRange` |
| 选择 | `setCursor`, `setSelection`, `selectAll`, 多光标 `addCursorAbove/Below` |
| 撤销 | `undo`, `redo`, `canUndo/canRedo` |
| 命令 | `controller.executeCommand('undo')`, `controller.commands.register(EditorCommand(...))` |
| 查找 | `controller.toggleFind()`（⌘/Ctrl+F） |
| 装饰 | `controller.setDecorations([MonacoDecoration(...)])` |
| 折叠 | `setFoldingRegions([FoldingRegion(startLine:2,endLine:10)])`, `toggleFold(2)` |
| 语法高亮 | `controller.setHighlighter(const SimpleRegexHighlighter())` |
| 提示 | `setInlayHints`, `setHover`, `showSuggestions`, `setGhostText` |

## 3. 主题与选项

```dart
controller.setTheme(MonacoTheme.dark);
controller.setOptions(const MonacoEditorOptions(
  showLineNumbers: true,
  showMinimap: true,
  showIndentGuides: true,
  showOverviewRuler: true,
  showStickyScroll: true,
  showSelectionHandles: true,
));
```

## 4. Diff / Multi-Diff

```dart
// 单文件
final DiffEditorController diff = DiffEditorController(original: 'a\nb', modified: 'a\nc');
DiffEditor(controller: diff);

// 多文件
MultiDiffEditor(files: const [
  FileDiffEntry(fileName: 'a.dart', original: '...', modified: '...'),
]);
```

## 5. 自定义命令与键位

```dart
controller.commands.register(EditorCommand(
  id: 'my.format',
  label: 'Format',
  run: (ctx) => ctx.controller.setText(format(ctx.controller.text)),
));

final kb = KeybindingRegistry();
kb.bind(const KeyBinding(key: LogicalKeyboardKey.keyI, commandId: 'my.format', mod: true));
```

（`KeyboardAdapter`/`InputAdapter` 默认使用标准命令与键位表。）

## 6. 测试与验证

- 组件测试：`test/monaco_flutter_*.dart`（VM）。
- Web：`flutter test --platform chrome test/monaco_flutter_m7_test.dart`。