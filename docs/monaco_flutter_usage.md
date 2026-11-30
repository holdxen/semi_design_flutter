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
>
> `MonacoEditor` 会铺满父级给它的约束：用 `Expanded`（有界高度）或
> `SizedBox(width:, height:)` 控制尺寸；不要放在无界约束里（例如未设高度的
> `Column`/`ListView` 子项），否则无法计算视口。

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
| 语法高亮 | `controller.setHighlighter(MonarchHighlighter(languageId: 'python'))` |
| 光标平滑移动 | `MonacoEditorOptions(cursorSmoothCaretAnimation: true)`（默认关闭，120ms ease-out） |
| Peek 视图 | `controller.showPeek(PeekState(...))`、`peekNext` / `peekPrevious`、Esc 或关闭按钮 |
| Minimap 交互 | `showMinimap: true` 时点击右侧 minimap 跳转视口、拖动滑块连续滚动（不移动光标） |
| 提示 | `setInlayHints`, `setHover`, `showSuggestions`, `setGhostText` |

### 多语言高亮（移植的 Monarch 定义）

`MonarchHighlighter` 直接使用 `lib/src/monaco/languages/definitions/*` 里
**从 Monaco 1:1 移植的 Monarch 语言定义**（真实 tokenizer 规则 / 嵌入语言 /
关键字表），不是简化的正则近似：

```dart
controller.setLanguageId('python');
controller.setHighlighter(MonarchHighlighter(languageId: 'python'));
// 别名可用：py / js / ts / tsx / c++ / yml / md ...
```

已接入：Dart、JavaScript、TypeScript、Python、Java、Kotlin、Scala、Go、Rust、
C/C++、C#、Swift、Ruby、PHP、Lua、Perl、R、Julia、Shell、PowerShell、Bat、
SQL、GraphQL、Markdown、HTML、CSS、SCSS、LESS、YAML、XML、INI、Dockerfile、
Clojure、Elixir、F#、VB、Solidity（完整列表见
`MonarchLanguageRegistry.supportedIds`）。

- 词法结果按 Monaco scope 输出（`keyword.control`、`type.identifier`、
  `string.quoted`…），`TextLayer` 用「精确 scope → 逐级去掉 `.xxx`」的方式查找
  主题 token 颜色，因此真实 Monaco 主题的复合 scope 规则也能命中。
- `identifier` 归一为组件层的 `variable` scope；`white` / `source` 不产生 token。
- 编译后的 lexer 按语言缓存（`MonarchLanguageRegistry.lexerFor`），切换文件不重复编译。
- `plaintext` / 未知语言不抛错：前者不产出 token，后者回退到内置精简定义。

### Peek 视图

```dart
controller.showPeek(PeekState(
  title: 'Peek definition',
  locations: <PeekLocation>[
    PeekLocation(title: 'sample.dart', text: snippet, line: 12),
    PeekLocation(title: 'other.dart', text: other, line: 1),
  ],
));
// controller.peekNext(); controller.peekPrevious(); controller.hidePeek();
```

- 在光标所在行下方展开只读迷你编辑器（复用 `MonacoEditor`，因此带语法高亮、
  行号与目标行高亮），上方为标题 / 当前位置 / `n of m` / 上下切换 / 关闭。
- `Esc` 关闭并归还焦点给主编辑器；无 location 时 `showPeek` 自动忽略。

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