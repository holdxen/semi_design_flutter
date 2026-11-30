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

### 数据层（移植 `TextModel`）

`MonacoEditorController` 默认使用 `TextModelEngineBinding`：文本存储、行/偏移换算、
EOL 归一化由移植的 `TextModel` + `PieceTreeTextBuffer` 承担，编辑通过
`TextModel.applyEdits` **增量更新**（不再每次按键重建整篇文档）。CRLF 文档读取时
统一为 LF（与 controller 的偏移模型一致）。

### 双轨开关（`EngineAdoption`）

`MonacoEditorController` 后面的实现有两个来源：组件层自建逻辑，和已移植的引擎。
`adoption` 参数决定每个能力走哪一边：

```dart
enum EngineAdoption { compat, hybrid, engine }
enum EngineFeature { model, viewModel, view, input, contribs }
```

- **`compat`（默认）** — 全部走组件层。行为与 M0–M7 一致。
- **`hybrid`** — 逐能力灰度，必须按依赖顺序开启：`model → viewModel → view → input → contribs`。乱序会抛 `ArgumentError`（不静默修补）。
- **`engine`** — 引擎已接管的能力全开。

```dart
// 推荐起点：模型层（撤销/装饰/搜索）+ 视图模型（几何/换行/折叠）走引擎
MonacoEditorController(text: src, adoption: EngineAdoptionConfig.recommended);
```

| 特性 | 引擎接管后获得的行为 |
|---|---|
| `EngineFeature.model` | 撤销按 VS Code 语义**合并连续输入**（不是每次按键一步）；装饰区间**随编辑自动跟随**；find 在多 EOL 形态下正确 |
| `EngineFeature.viewModel` | 软换行、折叠由引擎的视图行模型决定；`renderTarget` 提供逐行渲染数据 |

> **默认值为何是 `compat`**：把默认切成 `recommended` 会改变既有行为（撤销粒度、
> 装饰实现），并且每个 controller 会多建一份 `EditorConfiguration` + `ViewModel`。
> 因此引擎接管是**显式 opt-in**，等所有调用方都声明了自己的 adoption 再考虑改默认。

### 布局与文本度量（Monaco 公式）

- **槽位布局**由移植的 `EditorLayoutInfoComputer.computeLayout` 计算：
  `glyphMargin + lineNumbers(max(digits, lineNumbersMinChars) * maxDigitWidth)
  + lineDecorationsWidth(含 16px 折叠控件区)` 得到 `contentLeft`；minimap 宽度也由
  同一计算得出（`minimapWidth` 作为上限），随窗口宽度收缩。
- **列 → 像素**不再用 `(column-1)*charWidth`：`render/text_measurement.dart` 先按
  `tabSize` 展开 Tab（到下一个制表位），再用 `TextPainter` 的 shaping 结果取每个
  UTF-16 边界的位置，因此 **CJK 宽字符、emoji、组合字符、非等宽字体** 的光标、
  选区、装饰、inlay hint 都与文本对齐；命中测试用同一映射反查列号。
- 字体度量：`charWidth` 取数字 `0` 的 advance，`maxDigitWidth` 取 0–9 中最宽者
  （与 Monaco 的 `FontInfo` 口径一致）。
- 折叠 chevron 位于 decorations 区（行号右侧），命中区同 position。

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
| 滚动条 | 右侧垂直 + 底部水平（Monaco 14px/10px 布局）；点击轨道跳转、拖滑块滚动，hover/拖动会高亮，内容不溢出时不显示 |
| 光标样式 | `cursorStyle: MonacoCursorStyle.line / block / blockOutline / underline / lineThin / underlineThin`，`cursorWidth`（0=自动） |
| 字体连字 | `fontLigatures: true`（启用 `liga` / `calt`，`letterSpacing` 仍生效） |
| 行号 / 当前行 | `relativeLineNumbers: true`；`renderLineHighlight: none / gutter / line / all` |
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