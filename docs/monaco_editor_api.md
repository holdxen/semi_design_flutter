# Monaco Editor 公开 API 规格（M0 定稿）

> 状态：M0 产出，M1 开始按此实现；实现过程中若发现语义不可行，先修改本文并记录原因，
> 不允许实现与文档悄悄分叉。本文只冻结 M1–M2 需要的核心 API；语言 provider、装饰扩展、
> 命令注册等后续接口在对应里程碑追加，但命名和分层方向以此为准。

## 1. 命名与导出

| 名称 | 角色 | 状态 |
|---|---|---|
| `SemiCodeView` | 只读查看器，面向静态展示；公开 API 不变 | 已有 |
| `SemiCodeEditor` | 可编辑代码编辑器 Widget | 新增（M1 骨架，M2 可编辑） |
| `MonacoEditorController` | 编辑器状态、命令、光标、undo 的唯一入口 | 新增（M1） |
| `MonacoEditorOptions` | 不可变、强类型选项集合 | 新增（M1） |
| `MonacoEditorChange` / `MonacoEditorListener` | 控制器变更事件 | 新增（M1） |
| `MonacoEditorCommandHandler` | 命令处理函数类型 | 新增（M1） |
| `SemiDiffEditor` | diff 查看器（本轮保持只读） | 已有 |
| `Document`、`Position`、`Range`、`Selection` | 文本模型与坐标类型 | 已有内部类型，列入公开 barrel |

导出策略：

- 新增 `lib/monaco_editor.dart`，作为编辑器公开 API 的桶文件，导出上述类型和 `SemiCodeView` /
  `SemiDiffEditor` 等已有编辑器组件。
- 主 barrel `lib/semi_design_flutter.dart` 现有导出**全部保留**；新 API 是否加入主 barrel 在 M11
  再决定，不在本阶段造成重复导出冲突。
- 现有 `lib/src/monaco/editor_view/editor_view.dart` 的导出不删除。测试和 example 中已有的
  `package:semi_design_flutter/src/monaco/...` 深层导入暂不要求迁移。

## 2. 控制器

目标形态（M1 可先用 `Document` 作为 model 类型；`IDisposable` 是本项目内的小接口）：

```dart
abstract interface class MonacoEditorController {
  factory MonacoEditorController({
    String? text,                         // 与 model 互斥
    String languageId = 'plaintext',
    MonacoEditorOptions options = const MonacoEditorOptions(),
    Document? model,
    MonacoClipboard? clipboard,           // M2 增量；使 copy/cut/paste 命令可用
    LanguageConfigurationRegistry? languageConfigurations, // M3 增量；注释/缩进等规则
    DocumentFormattingService? formattingService, // M9 增量
  });

  /// 当前文档。外部传入的 model 不归 controller 所有。
  Document get model;

  /// 完整文本；setter 以单个可撤销编辑应用（保留公共前后缀，替换最小范围）。
  String get value;
  set value(String value);

  String get languageId;
  set languageId(String value);

  MonacoEditorOptions get options;
  set options(MonacoEditorOptions value);

  bool get readOnly;

  /// 主选区与全部选区。Selection 自带 anchor/active 方向；光标是 anchor == active。
  Selection get primarySelection;
  List<Selection> get selections;
  void setSelections(List<Selection> selections, {Selection? primary});

  bool get canUndo;
  bool get canRedo;
  void undo();
  void redo();

  /// M2: platform input (`TextEditingValue`) entry point. Applies the minimal
  /// text diff, marks the change user-initiated, and (unless closeUndoGroup)
  /// leaves the typing group open. Offsets are UTF-16 offsets in newText.
  bool applyTextInput(
    String newText, {
    required int selectionAnchorOffset,
    required int selectionExtentOffset,
    bool closeUndoGroup = false,
  });

  /// 执行内置或已注册命令。未知命令返回 false，不抛异常；只读模式下的编辑命令返回 false。
  bool executeCommand(String id, [Object? argument]);

  /// 监听内容、选区、选项变化；不接受 Flutter 的 ChangeNotifier（保持纯 Dart）。
  void addListener(MonacoEditorListener listener);
  void removeListener(MonacoEditorListener listener);

  /// 释放 controller 自己创建的监听、光标集合和 model（外部传入的 model 不释放）。
  void dispose();
}

typedef MonacoEditorListener = void Function(MonacoEditorChange change);

final class MonacoEditorChange {
  const MonacoEditorChange({
    this.content = false,
    this.selection = false,
    this.options = false,
    this.language = false,
    this.userInitiated = false,
  });

  final bool content;
  final bool selection;
  final bool options;
  final bool language;
  final bool userInitiated; // 命令/键盘触发，而非程序化 value setter
}
```

约定：

- **坐标**：沿用 `Position(lineNumber 1-based, column 1-based UTF-16 code unit)` 和 `Range` /
  `Selection` 的既有语义；不新造第二套坐标类型。
- **所有权**：
  - `text` 与 `model` 互斥；都不传时 controller 内部创建 `Document.create('')`。
  - controller 传入外部 `model` 时只添加监听，不 dispose 它；自己创建的才 dispose。
  - 控制器不依赖 Flutter SDK，可在纯 Dart 测试中运行；UI 以 `addListener` 订阅。
- **选区**：`setSelections` 规范化、去重、合并重叠（策略见 M1 实现文档）；`primarySelection`
  始终是 `selections` 中的一个。
- **`value` 更新**：以最小公共前后缀范围的一次编辑应用；合并为一个 undo 单元；触发
  `content` 变更事件。与用户输入触发的 `onChanged` 区分（见第 3 节）。
- **`applyTextInput`（M2 增量）**：平台输入桥专用入口。按公共前后缀求最小编辑，设置平台给出的
  选区偏移，事件标记 `userInitiated=true`；默认不关闭 undo 分组，组合输入结束时由 bridge 传入
  `closeUndoGroup: true`，使一次 IME 组合成为一个撤销步骤。
- **只读**：由 `options.readOnly` 单一来源控制；`SemiCodeView` 与只读 diff 在 controller 层
  强制 readOnly，不靠 Widget 隐藏按键。编辑命令在调度层拒绝并返回 `false`。
- **命令**：M1 先实现内置命令表与 `executeCommand`；公开的 `addCommand` /
  `addKeybindingRule` / `addEditorAction` 扩展点在 M3 随默认键位表一起冻结具体签名。
- **剪贴板（M2 增量）**：controller 接受 `MonacoClipboard` 依赖；提供
  `editor.action.clipboardCopyAction`（只读可用）、`...CutAction`、`...PasteAction`、
  `deleteLeft`、`deleteRight`、`deleteWordLeft`、`deleteWordRight`、`tab`（基础版）、
  `editor.action.insertNewline`（按语言配置自动缩进）、`editor.action.blockComment`、
  `editor.action.indentLines`、`editor.action.outdentLines`、`outdent`、
  `editor.action.deleteLines`、`editor.action.moveLinesUpAction`、`editor.action.moveLinesDownAction`、
  `editor.action.copyLinesUpAction`、`editor.action.copyLinesDownAction`、
  `editor.action.joinLines`、`editor.action.sortLinesAscending/Descending`、
  `editor.action.removeDuplicateLines`、`editor.action.reverseLines`、
  `editor.action.transformToUppercase/Lowercase/Titlecase/Snakecase/Camelcase/Pascalcase/Kebabcase`、
  `editor.action.duplicateSelection`、`editor.action.transpose`、
  `editor.action.insertCursorAbove/Below`、`editor.action.addSelectionToNext/PreviousFindMatch`、
  `editor.action.selectHighlights`、`cursorUndo`、`cursorRedo`、
  `editor.action.smartSelect.expand`、`editor.action.smartSelect.shrink`、`editor.action.formatDocument`、`editor.action.formatSelection`、
  `cursorColumnSelectUp/Down/PageUp/PageDown`、
  `editor.action.insertCursorAtEndOfEachLineSelected`；Alt/Option+拖拽为列选择，Alt/Option+点击添加光标。
- **语言配置（M3 增量）**：`LanguageConfigurationRegistry` 描述行/块注释、括号、自动闭合对与缩进规则；
  当前接入 `editor.action.commentLine` / `addCommentLine` / `removeCommentLine`（Ctrl/Cmd+/）与
  输入桥的自动闭合对（打开符自动补全、闭合符跳过、成对删除、选区包裹）。`SemiCodeEditor` 为内部 controller 注入 Flutter 适配器；
  外部 controller 由宿主注入（测试可用 `MemoryMonacoClipboard`）。
- **事件**：M1 保证 `content` / `selection` / `options` / `language`；焦点事件由 Widget/input 层
  另行提供，不提前塞进该事件类型。`language` 标志在实现中补充（切换语言需要通知高亮器/视图，
  这是 M0 文档之外的一个增量）。
- **`userInitiated`**：实现中补充的增量。由 `executeCommand` 触发的变更（包括键盘 undo/redo）为
  true，`controller.value` 等程序化修改为 false；`SemiCodeEditor.onChanged` 只响应 true 的
  content 变更，这样 M2 的输入桥只需走命令即可得到正确的回调语义。

## 2.5 Standalone facade（M11 增量）

`Monaco` 提供全局模型/命令/键位注册：`createModel`、`createEditor`、`registerCommand`、`addEditorAction`、`addKeybindingRule(s)`；`createEditor` 会把已注册命令附加到新 controller。`MonacoEditorController.registerCommand` 可注册宿主命令；`SemiCodeEditor.extraKeybindings` 与默认键位合并（weight 高者优先）。

## 2.6 语言平台基础（M7 增量）

`InlineCompletionService` 返回首个非空 inline completion provider 的结果。`DocumentColorService` 合并 provider 的 MonacoColorInformation（range + ARGB）。`DocumentLinkService` 合并 provider 的 DocumentLink（range/target/tooltip）。`CodeLensService` 合并 provider 的 CodeLens（range + optional command）。`InlayHintService` 合并 provider 的 InlayHint（position/label/kind）。`SemanticTokensService` 获取 decoded semantic tokens（legend 由 provider 提供）。`WorkspaceSymbolService` 查询工作区符号（WorkspaceSymbol/位置）。`DocumentSymbolService` 合并 provider 返回的符号树（DocumentSymbol）；`SemiCodeEditor.documentSymbolService` 提供 Ctrl/Cmd+Shift+O symbol picker；`definitionService` 提供 F12 definition picker、`referenceService` 提供 Shift+F12 reference picker；同模型位置直接跳转，带 URI 的位置通过 `onOpenLocation` 回调交由宿主打开。`RenameService`（返回 MonacoTextEdit）与 `CodeActionService`（返回 CodeAction）同样按语言/优先级调度。`DefinitionService` / `ReferenceService` 按语言/优先级合并 provider 结果（`MonacoLocation`，异常隔离、取消令牌）；UI 待后续。`DocumentFormattingService` 按语言/优先级获取文档格式化编辑（`MonacoTextEdit`），命令接入待后续。`SnippetParser.parse` 解析基础 snippet 语法（含变量替换）并返回文本与 tab stop 范围；`SnippetSession` 负责插入、用 tracked range 跟踪占位符并支持 next/previous 跳转。`SignatureHelpService` 提供按优先级选择 provider 的签名帮助查询（异常隔离、取消令牌），UI 待后续接入。`CompletionService` 提供 `provideCompletions(controller, position)`，合并所有匹配 provider 的结果（优先级顺序、失败 provider 跳过、`isIncomplete` 合并）。`HoverService` 提供 `provideHover(controller, position)`，provider 按优先级调用、首个非空结果返回；`SemiCodeEditor.hoverService` 在鼠标悬停 300ms 后显示浮层；`completionService` 在输入后显示基础 suggest 列表；`signatureHelpService` 在输入后显示基础签名帮助浮层。

`LanguageFeatureRegistry<T>` 按语言选择器注册/注销 provider，并按优先级返回；`CancellationTokenSource` 提供取消令牌。`MarkerService` 以 model 为键、owner 为分区保存诊断标记并通知监听者；传入 `SemiCodeEditor.markers` 后，标记渲染为下划线装饰与滚动条 overview 标记。后续 feature service（hover/completion 等）将在其之上调度。

## 3. `SemiCodeEditor` Widget

```dart
class SemiCodeEditor extends StatefulWidget {
  const SemiCodeEditor({
    super.key,
    this.controller,                      // 或 text + languageId + options，二选一
    this.text,
    this.languageId = 'plaintext',
    this.options,
    this.theme = SemiCodeTheme.vs,
    this.highlighter,
    this.focusNode,
    this.autofocus = false,
    this.scrollState,
    this.semanticLabel,
    this.onChanged,
    this.onSelectionChanged,
    this.onSelectionsChanged,
    this.onFocusChanged,
  });

  final MonacoEditorController? controller;
  final String? text;
  final String languageId;
  final MonacoEditorOptions? options;
  final SemiCodeTheme theme;
  final SyntaxHighlighter? highlighter;
  final FocusNode? focusNode;
  final bool autofocus;
  final EditorScrollState? scrollState;
  final String? semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<Selection>? onSelectionChanged;
  final ValueChanged<List<Selection>>? onSelectionsChanged;
  final ValueChanged<bool>? onFocusChanged;
}
```

约定：

- **受控/非受控（以 controller 是否存在区分）**：
  - 传 `controller`：外部拥有它，Widget 不 dispose；此时 `text` / `languageId` / `options` 必须为
    null/默认，避免双写；`onChanged` 仍可监听用户输入，但不拦截修改。
  - 不传 `controller`：Widget 内部以 `text`、`languageId`、`options` 创建并拥有 controller；
    `didUpdateWidget` 中把这些变化应用为 controller 的更新（`text` 变化走最小 diff 编辑，不重建
    Document/选区/highlighter）。`dispose` 释放内部 controller。
  - 两者同时传入时由 `assert` 报错。
- **`onChanged`**：只在用户输入/粘贴/命令导致内容变化时触发，程序化设置 `controller.value`、
  `SemiCodeView(text:)` 的文本更新不触发。回调参数为最新全文。
- **选区回调**：`onSelectionChanged` 只在主选区变化时触发（带方向）；`onSelectionsChanged`
  在任何选区集合变化时触发（为多光标预留）。
- **只读**：没有单独的 `readOnly` 参数，唯一来源是 `options.readOnly`；`SemiCodeEditor` 在只读时
  不连接 `TextInputClient`、不弹出输入法，但保留导航/选择/复制命令。
- **所有权**：
  - `focusNode` / `scrollState`：传入则外部拥有，不传则 Widget 创建并释放。
  - `highlighter`：始终由调用方拥有（与现有 `SemiCodeView` 语义一致）。
  - `controller`：见上。
- **`text` 变化**：内部应用最小编辑，不销毁重建 Document；高亮按受影响行失效；光标 clamp；
  外部 `SemiCodeView` 的 `initialCaret` 行为不改变。
- **多光标渲染**：`selections` 列表直接驱动现有 selections/cursors 图层；主光标区分仍由
  `Selection` 顺序与 `primarySelection` 保证。

## 4. `SemiCodeView` 的兼容契约

- 构造函数、字段与回调签名**不变**；不添加 `@Deprecated`。
- 内部持有只读 `MonacoEditorController`（M1 迁移完成后），`text` 更新以最小 diff 应用；
  公开字段作为 `MonacoEditorOptions` 的语法糖，映射见下：
  - `fontSize` / `lineHeight` / `fontFamily` → 选项同名字段；
  - `showLineNumbers`、`showIndentGuides`、`showCurrentLine`、`showScrollbars`、
    `scrollBeyondLastLine`、`bracketPairColorization`、`wrapColumn` → 对应选项；
  - `showCaret`、`initialCaret`、`onCaretChanged`、`onSelectionChanged` 保持 Widget 层语义；
  - `folds` / `foldingModel` / `decorations` / `scrollState` / `highlighter` 的所有权与更新
    语义保持不变。
- `SemiCodeView` 永远只读；它的 controller 拒绝一切编辑命令。
- 对外可观察行为（光标 clamp、外部 `initialCaret` 重新播种、投影设置变化、高亮失效）由现有
  monaco 测试（基线：746 passed / 118 skipped）锁定；重构中若测试暴露不一致，以现有行为为准。

## 5. `MonacoEditorOptions`

- 不可变值类型，`copyWith`、`==` / `hashCode`、`toString`；默认构造与 Monaco 默认值对齐，
  但 `SemiCodeView` 的既有默认（如 fontSize 13）在映射时显式传入，不让旧组件默认值漂移。
- 字段命名对齐 Monaco 的 camelCase option key；选项含义以 `docs/monaco_parity/options.md` 为准。
- 只暴露已实现选项；不为未实现选项创建"空字段"。按里程碑分批增加：
  - **M6 已补**：`autoIndent`、`autoClosingBrackets`、`placeholder`、`rulers`、`minimap`、`glyphMargin`、`renderWhitespace`、`mouseWheelZoom`、`stickyScroll`、`overtype`。
  - **批 1（M1–M2）**：`readOnly`、`fontSize`、`lineHeight`、`fontFamily`、`letterSpacing`、
    `tabSize`、`insertSpaces`、`wordWrap`、`wordWrapColumn`、`scrollBeyondLastLine`、
    `scrollBeyondLastColumn`、`lineNumbers`、`renderLineHighlight`、`showIndentGuides`、
    `bracketPairColorization`、`cursorStyle`、`cursorWidth`、`cursorBlinking`、`scrollbar`、
    `padding`、`wordSeparators`、`mouseWheelScrollSensitivity`、`mouseWheelZoom`。
  - **批 2（M3–M6）**：自动缩进、自动闭合、注释、多光标、find、folding、whitespace、minimap、
    stickyScroll、rulers、glyphMargin、lineDecorationsWidth、lineNumbersMinChars、placeholder 等。
  - **批 3（M7–M10）**：语言特性开关（suggest、hover、quickSuggestions、snippetSuggestions、
    codeLens、inlayHints、semanticTokens、links、colorDecorators、occurrencesHighlight 等）。
- 语言级覆盖（`Map<String, MonacoEditorOptions>` 或配置服务）在 M7 随服务层加入；M0/M1 不提前
  固定签名。

## 5.5 可编辑 Diff（M11 增量）

`EditableDiffEditor` 接受两个外部 controller，实时计算 diff、给变更行着色，并提供 hunk 导航、“采用左侧/采用右侧”、全部采用与 hunk 行内采用按钮；`hideUnchangedRegions` 通过折叠未变更行实现简化隐藏，工具栏可切换显示；工具栏“对齐预览”切换到只读 `SemiDiffEditor`（含 spacer 对齐），可返回编辑。滚动状态可共享。当前未实现 spacer 行、块内联控件与隐藏未变更区域，完整对比仍由 `SemiDiffEditor` 提供。

## 6. 命令与快捷键（M1 语义）

- 内置命令 ID 尽量与 Monaco 保持一致：导航类 `cursorLeft` / `cursorRight` / `cursorUp` /
  `cursorDown` / `cursorHome` / `cursorEnd` / `cursorWordLeft` / `cursorWordRight` /
  `cursorPageUp` / `cursorPageDown` / `cursorLineStart` / `cursorLineEnd` 等；编辑类
  `deleteLeft` / `deleteRight` / `deleteWordLeft` / `deleteWordRight` / `insertLineAfter` 等；
  action 类 `editor.action.selectAll`、`editor.action.commentLine`、`editor.action.formatDocument`、
  `editor.action.find` 等。
- M1 从现有 `MonacoEditorView` 的导航键位迁移到命令表，行为不变；M3 起补齐 contrib 的默认
  键位表，并生成 `commandId × platform × key` 对照（Mac 的 Meta、Windows/Linux 的 Ctrl 分开）。
- `SemiCodeEditor` 的 `executeCommand` 返回值用于宿主判断命令是否被接受；命令内部异常不吞掉，
  但只读/禁用导致的拒绝返回 `false`。
- 快捷键注册扩展点：M11 已提供 `MonacoEditorController.registerCommand` 与 `SemiCodeEditor.extraKeybindings`，以及 `Monaco.addKeybindingRule(s)` facade。

## 7. 公开扩展点（当前实现）

- **装饰**：`SemiCodeEditor.decorations` 接收宿主 `EditorDecoration` 列表，与 marker/find/link 等内置装饰合并；`EditorDecoration` 已从 barrel 导出。`controller.addDecoration` 暂未提供，宿主可自行维护装饰列表并传入。
- **模型/语言服务**：`MonacoModelService`、`LanguageFeatureRegistry`、hover/completion/signature/snippet/navigation/symbol/rename/formatting/code action/marker/semantic tokens/inlay hint/code lens/link/color/inline completion 服务均从 barrel 导出；LSP 适配器未实现。
- **查找**：`FindController` 导出；查找栏由 `SemiCodeEditor` 内置。
- **Diff**：`SemiDiffEditor` 保持只读完整对比；`EditableDiffEditor` 提供双 controller、实时 diff、hunk 采用左/右侧的基础可编辑 diff；spacer、隐藏未变更区域、块内联控件未实现。
- **快捷键**：`MonacoEditorController.registerCommand`、`SemiCodeEditor.extraKeybindings`、`KeybindingRule`/`EditorKeyChord`/`EditorKey` 导出；`Monaco.addKeybindingRule(s)` facade 可集中管理。
- **主题**：`SemiCodeTheme` 保留；`defineTheme`/`setTheme` 风格 API 未提供，宿主直接构造 `SemiCodeTheme`。
- **Editor 视图 API**：`EditorScrollState`、`SyntaxHighlighter`/`SyntaxSpan`、`MonacoContentWidget`、`MonacoOverlayWidget`、`EditorGlyphMarker` 均从 barrel 导出。

## 8. 实现/测试契约

- M1 结束时必须存在针对以下行为的测试：controller 构造/所有权、`value` 最小编辑与 undo、
  只读命令拒绝、选区集合规范化、撤销恢复选区、`SemiCodeView` 公共 API 全量回归。
- `SemiCodeView` 与 `SemiCodeEditor` 共享同一模型→视图管道；任何新增功能若在两条路径行为
  不同，必须有明确的只读/编辑差异理由并写测试。
- 本规格中所有公共名称在 M1 实现后进入回归检查；重命名需同步修改本文与本规格的迁移说明。
