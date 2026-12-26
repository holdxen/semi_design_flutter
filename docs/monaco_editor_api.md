# Monaco Editor 公开 API 与实现状态

> 最后更新：2026-12-25（wave155 后复核；能力描述基线为 2026-12-16 M7/M8 自评，计数 2026-12-25 复核）
> 上游基线：VS Code `bfbf12b35b9`（1.148.0） / monaco-editor `85549d05`（0.57.0）
> 当前验证（2026-12-26，wave155 后）：`flutter test test/monaco` **22045 passed / 137 skipped**（`docs/porting_audit/runs/2026-12-26-monaco-tests-after-wave155.log`）；options 190 spec = 88 implemented / 19 partial / 83 explicitException；独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE（`docs/porting_audit/monaco_summary.md`）；旧 78 条 gap registry 36 verified / 42 partial / 0 open。
> 对拍状态见 `docs/monaco_parity/status.md`；旧 backlog 见 `docs/monaco_parity/gaps.md`；Phase 2 剩余差异与逐条状态见 `docs/monaco_upstream_remaining_diff.md` 与 `docs/monaco_parity/phase2_backlog.md`；选项矩阵见 `docs/monaco_parity/options_matrix.md`。

## 1. 导出入口

- `package:semi_design_flutter/monaco_editor.dart`：编辑器公开 barrel，导出 controller/options、commands/keybindings、find、全部语言服务、编辑与 diff Widget、textbuffer 类型、`Monaco` standalone facade 及选项注册表。
- `lib/src/monaco/...` 深层导入继续可用，未要求迁移。
- `lib/semi_design_flutter.dart` 保持既有导出；Monaco 模块不改变主 barrel。

## 2. Widget

| Widget | 状态 | 说明 |
|---|---|---|
| `SemiCodeEditor` | 已支持 | 可编辑代码编辑器：输入桥/IME preedit、剪贴板、撤销重做、多光标/列选、自动闭合/缩进、查找替换、折叠（宿主 `foldingRegions`/`collapsedRegions`）、建议/签名/hover/定义/引用（含 wave154 `editor.stablePeek` 的 Escape/close 门控）/符号/Code Action/Rename、CodeLens/InlayHint/颜色/链接、minimap/sticky scroll/rulers、inline suggestion 提示工具栏与多候选循环、右键菜单、查找栏/转到行。 |
| `SemiCodeView` | 已支持 | 只读查看器；内部使用只读 controller 与共享渲染管线；支持 `zoomLevel`/`mouseWheelZoom`、折叠、wrap 等。构造参数不含 minimap/glyphMargin/renderWhitespace（无 minimap，见复核 O5）。 |
| `SemiDiffEditor` | 已支持 | 只读并排/内联 diff，含 spacer 对齐、折叠未变更区、hunk 概览。 |
| ~~`EditableDiffEditor`~~ | 已移除 | 上游没有独立的 editable diff 组件：`DiffEditorWidget` 通过 `readOnly` / `originalEditable` 控制可编辑性。移植侧只保留只读 `SemiDiffEditor`。 |

> **Diff editor 维护约定（2026-12-17，维护者决定）**：上游没有 `EditableDiffEditor`，可编辑性只是 `DiffEditorWidget` 的 `readOnly` / `originalEditable` 选项；该组件已移除。后续 diff editor 只更新维护 `SemiDiffEditor`，不再新增独立 diff widget；除非上游确有其他独立组件（目前为 `EmbeddedDiffEditorWidget` 与 `MultiDiffEditorWidget`）并被移植。若将来需要 editable diff，应作为 `SemiDiffEditor` 的选项实现。

受控/非受控约定：

- 传 `controller` 时由外部拥有，Widget 不 dispose；`text` 与 `controller` 互斥（assert）。
- 不传 `controller` 时内部创建并随 Widget 释放；`text`/`languageId`/`options` 变化增量应用。
- `focusNode`/`scrollState` 传入则外部拥有；`highlighter` 始终调用方拥有。
- `onChanged` 只响应用户输入/命令导致的内容变化；程序化 `controller.value =` 不触发。

## 3. `MonacoEditorController`

核心成员：`model`/`value`/`languageId`/`options`/`readOnly`、`tabSize`/`insertSpaces`（含 `detectIndentation` 探测）、`primarySelection`/`selections`/`setSelections`、`canUndo`/`canRedo`/`undo`/`redo`、`applyTextInput`、`executeCommand`、`registerCommand`、`attachViewModel`、`dispose`。完整签名以源码 `lib/src/monaco/controller/monaco_editor_controller.dart` 为准。

- `executeCommand` 对未知命令或只读拒绝返回 `false`；`registerCommand(id, handler, allowReadOnly:)` 支持宿主扩展。
- `applyTextInput` 以最小 diff 应用用户输入并发出 `userInitiated` 变更；Undo 按命令/输入分组。
- 控制器不依赖 Widget；`ViewModel` 由 Widget attach，纯 headless 场景为 null。

## 4. 选项

- `MonacoEditorOptions` 为不可变值对象：`copyWith`、`==`/`hashCode`、`toString`。
- **180 个上游 editor option key** 在 `options_registry.dart` 中全部建模：82 个 `implemented`、17 个 `partial`、81 个 `explicitException`。注册表另有 7 个模型/派生 key（4 个 implemented、1 个 partial、2 个 explicit exception）、2 个 standalone key（1 个 implemented、1 个 partial、0 个 explicit exception）与 1 个 config-schema key（1 个 implemented、0 个 partial、0 个 explicit exception；wave154 `editor.stablePeek`），合计 **190 spec：88 个 implemented、19 个 partial、83 个 explicit exception**。`partial` 明确记录已接入子集与剩余差距；默认值对拍通过不等同于完整行为对拍通过。
  - 已实现高影响字段/子对象：`readOnly`、`domReadOnly`、`readOnlyMessage`、`ariaLabel`、`fontSize`、`lineHeight`、`fontFamily`、`letterSpacing`、`padding`、`tabSize`/`insertSpaces`（模型）、`wordWrap`/`wordWrapColumn`/`wrappingIndent`、`wordSeparators`、`multiCursorModifier`、`cursorStyle`/`cursorBlinking`/`cursorWidth`、`folding`/`showFoldingControls`/`foldingMaximumRegions`、`find`、`suggest`、`inlayHints`、`parameterHints`、`quickSuggestions`/`quickSuggestionsDelay`/`suggestOnTriggerCharacters`/`acceptSuggestionOnCommitCharacter`、`acceptSuggestionOnEnter`、`matchBrackets`、`renderLineHighlight`、`renderWhitespace`、`codeLens`、`colorDecorators`、`links`、`minimap`、`glyphMargin`、`stickyScroll`、`rulers`、`placeholder`、`scrollbar`、`bracketPairColorization`、`bracketPairGuides`、`autoIndent`/`autoClosing*`/`autoSurround`、`emptySelectionClipboard`/`multiCursorPaste`/`columnSelection`、滚动相关选项等。
  - 模型级：`tabSize`/`insertSpaces`、`detectIndentation`（按前导空白探测 tabSize/insertSpaces）、`bracketPairColorization.enabled`（映射到编辑器选项）为 implemented；`bracketPairColorization.independentColorPoolPerBracketType` 为 partial（括号对引导线按等类型层级取色槽，括号字符着色未按类型独立成池）；`trimAutoWhitespace`、`largeFileOptimizations` 为显式例外。standalone：`maxTokenizationLineLength` 为 partial（阈值已接入 tokenizer/TextModel/高亮器，缺 configuration-service 的 `[language]` 解析）、`suggest.fitWidthToDetails` 为 implemented。config-schema（wave154）：`stablePeek`（`editor.stablePeek`，`editorConfigurationSchema.ts:89-93`，boolean，默认 false，implemented）——不在 180 个 `EditorOption` 中，也不是 standalone 构造选项；typed `MonacoEditorOptions.stablePeek` + `optionValue('stablePeek')`，`SemiCodeEditor` 发布 `config.editor.stablePeek` 并给 `ReferencePeekOverlay` 传 `stablePeek:`，`closeReferenceSearch` 的 Escape/Shift+Escape 规则带 `!config.editor.stablePeek`（`onDidSelectReference` 的 'open' 规则由 `referencePeekOpenClosesPeek(source:, stablePeek:)` 建模）；已折叠进 `monacoOptionSpecByKey`，`monacoConfigOptionSpecByKey` 单独登记。偏差：端口无嵌入 preview editor 的 `'open'` 选择事件源，双栏 preview 点击走 tree/title 规则；宿主 `openReference` 命令路由仍用 `_closeReferencesPeek()` 关闭 tree/title（上游 `openReference` 行为），stablePeek 仅影响引用 peek 的 Escape/close 路径。
  - 折叠模型（`FoldingModel`，wave154 模型层；Semi 生产折叠接线未动）：`FoldingLineMemento`（`ILineMemento`）、`getMemento()`（collapsed+non-provider 排序；checksum 对 `start+1`/`end`，空为 null）、`applyMemento(Iterable<FoldingLineMemento>)`（校验范围；checksum null/0 不检查、mismatch 跳过；缺省 collapsed true/provider；合并 B 与 regions）、`_linesChecksum`（JS hash/stringHash/numberHash 的 int32 + truncated % 仿真）、`removeManualRanges(Iterable<IRange>)`（collapsed：binary search+parent walk 取 innermost、跳过 provider 祖先、删最近 non-provider；无命中→删全部 non-provider；非空选区→删相交 non-provider；provider 保留，recovered/userDefined 可删；幸存者重装保留 collapse/tracked）、`setRegions(newRegions,{selectionStartLines})` 选择阻塞（合并 B 前把 hidden area `start+1..end` 含 selection 的 collapsed range 展开；`sanitizeAndMerge` changed-span 规则）。测试 `folding_model_memento_test.dart` 27（upstream `foldingModel.test.ts:877-1005` fixtures 等）；folding_model 17 + sanitize 15 + memento 27 = 59。仍缺：Semi 自有 `FoldingModel` 绑定 controller model/projection `_foldingRegions`；`_applyComputedFoldingRanges` 用 `setRegions(selectionStartLines)` 取代手写 filter/selection loop；宿主显式路径把 manual 作为 userDefined 喂 `setRegions`；`_toggleFold`/`_foldAtCursor`/`_foldAll`/`_setFoldCollapseState`/`_createFoldingRangeFromSelection` 经 model `setCollapsed`/`toggle`/`collapseAll`/`expandAll` + 重读 regions（创建需公开 `addManual`/`updatePost`）；view-state memento 取代 `collapsedFoldStartLines`（`getMemento`/`applyMemento`）；`removeManualFoldingRanges` 命令用 `model.removeManualRanges(selections)`（含 recovered 删除）+ trigger；sticky projection 读 `_foldingRegions`；`setRegions` 仍 clamp stale EOF（上游 drop）；`wordPattern`/`indentationRules`/`onEnterRules`/`beforeText` flags 仍丢弃。
  - 显式例外可通过 `extraOptions: {'key': value}` 存取，并由 `optionValue(key)` 读取；不支持项不会伪装成已生效。`stablePeek` 同样接受 `extraOptions: {'stablePeek': true}` 覆盖。
- `optionValue(String key)` 返回上游形态（枚举数值/字符串、嵌套对象如 `minimap`/`find`/`suggest`/`padding` 等），用于 `options.json` 自动对比。
- 值域校验（构造时 clamp）：`fontSize` 6..100、`lineHeight` 0..150、`letterSpacing` -5..20、`zoomLevel` -5..20、`tabSize`≥1、`wordWrapColumn`≥1、padding≥0。`zoomLevel` 对字号/行高/宽度联动（`SemiCodeEditor` 与 `SemiCodeView` 均支持 Ctrl/Cmd+滚轮）。
- 默认值对齐：`test/monaco/parity/options_registry_test.dart` 与 `tool/monaco_parity/options_report.dart` 对比 `options.json` 0 diff；`reference_defaults_test.dart` 覆盖关键默认值。

## 5. 命令、键位与上下文

- 默认键位来自上游快照（`docs/monaco_parity/reference/keybindings.json` 的子集）：编辑/导航/多光标/查找/缩进/跳括号/注释 chord/上下插行/滚动/列选等。
- `KeybindingRule` 支持 `nextChord`（两段 KeyChord）、权重/顺序；`KeybindingResolver` 支持单键优先于序列首键、多段解析与 pending chord。
- `ContextKeyService` 支持 `in`/`not in`/`=~`；view 注入 `editorTextFocus`/`textInputFocus`/`editorFocus`/`writable`/`editorReadOnly(r)`/`editorHasSelection`/`editorHasMultipleSelections`/`editorColumnSelection`/`editorLangId` 等；`when` 中的 `extraKeybindings` 可观察 `writable`/选区。
- 扩展点：`MonacoEditorController.registerCommand`、`SemiCodeEditor.extraKeybindings`、`Monaco.addCommand`/`addEditorAction`/`addKeybindingRule(s)`。
- 全量 379 条键位快照与 M7 功能键位（F1/F5 等）留待后续选项/命令补全时校准（当前仅核心子集）。

## 6. 语言服务与浮层

- 服务均从 barrel 导出：`HoverService`（多 provider 合并）、`CompletionService`（虚拟列表、range/commitCharacters/filterText、Enter 策略、触发字符）、`SignatureHelpService`（Ctrl+Shift+Space、Up/Down 重载、参数文档）、`DefinitionService`/`ReferenceService`（单结果直达、多结果选择器、空态）、`DocumentSymbolService`（子符号扁平化/过滤/空态）、`WorkspaceSymbolService`（实时输入结果）、`CodeActionService`（disabled/preferred/command/分组/空态）、`RenameService`（可选 `RenamePrepareProvider` rejectReason、预填/校验/预览）、`InlayHintService`（注入行文本占位）、`CodeLensService`（可选 `CodeLensResolveProvider` resolve；顶部 lens 条展示）、`DocumentLinkService`（tooltip/悬停）、`DocumentColorService`（色块+下划线；无取色器）、`SemanticTokensService`、`InlineCompletionService`（range/filterText/ghost 文本）、`MarkerService`。
- 语言选择器（wave154）：`LanguageSelector.any(List<LanguageSelector>)` composite/array arm（上游 `DocumentSelector` 数组）匹配任一 filter；`isBuiltin` 为计算 getter（单 selector 显式 flag、array `some` 递归、空 false）；`register(isBuiltin:)` 与 selector flag OR 成 effective flag；一次注册一条 entry（即使多个 filter 匹配）；priority/registration order 不变；`document_symbol`/`sticky`/`structural_diff`/`color`/`highlight` 消费。测试 `language_selector_array_test.dart` 15；language selector/builtin 45；sticky editor 86；host wiring 336。仍缺：`scheme`/`notebookType`/`hasAccessToAllModels`/`exclusive`/字符串通配 `*`/per-filter score range max 未建模；array 按引用保存；尚无生产 host 注册 array selector；无 extension-host 自动 builtin stamping。
- Inline suggestion：`SemiCodeEditor` 已接 `InlineCompletionsHintsModel`（`inline_suggest_hints.dart`）与 `InlineCompletionsHintsWidget`，覆盖 `showToolbar` always/onHover/never、Accept/Accept Word/Accept Line、Alt+]/Alt+[ 多候选循环、更多操作下拉与 blur gating（`inline_completions_hints_wiring_test.dart` 19）；wave152/153 已接 `MonacoInlineCompletion.warning`、`InlineCompletionList.commands`、`inlineCompletionVisibleItems`/visibility、`provideCompletionsList` + cached-satisfying in-flight join、list commands 写入 hints model 与 derived-copy 清理。wave155 无变更。仍未接：`showCollapsed` 仅 inline-edit 派生无 host setter、NES inline edits、`inlineSuggest.edits` typed 子选项、`PositionAffinity`、hover placement/scroll-without-move 等（见 `options_matrix.md` 的 inlineSuggest 注）。
- Snippet（`SnippetSession`，wave154）：fromSource/merge 的 per-occurrence `lineLeadingWhitespace`（`_startFromMultipleSelections` fragment 携带并下发，含 nested merge）；`applyEdits` 可选 `perEditLineLeadingWhitespace`（默认 true 按 post-edit 文档给 additions 每个 edit 计算；false 恢复上游纯 multi-edit `''`；单 edit 恒 `''`）；`_applyEditLineLeadingWhitespaces` 只用 non-main additions 构建 post-additions 文档；`drop_into_editor.dart` 的 `applySnippetEditsToEditor` 传 `perEditLineLeadingWhitespace: false`。测试 +7（`snippet_session_test` +6 含 upstream #103818 oracle；`snippet_overtyping_capturer_test` +1 `captureOvertyping:false`）；snippet+snippet_session 136。仍缺：applyEdits main/addition stop-count 启发式（无 tabstop fragment 视为 addition；未来 mixed batch caveat）、overlapping/unsorted edits 不支持、merge session 按 range 顺序而非 caller 顺序、程序化调用方未传 `captureOvertyping:false`、wave153 遗留。
- CSS/SCSS/LESS（wave154）：CSS 目录 **6729 passed**（6701 → +28）；invalid multi-condition `@at-root` 错误恢复（`@at-root (without: media, supports)` 的 `css-rparentexpected` + `[CurlyR]` resync + `css-lcurlyexpected`；`(with: rule) and (without: media)` + trailing ElementName selector 的 `[CurlyR,SemiColon]` resync）；`@at-root` 逗号每 selector wrapper 一个 Class symbol（`@at-root .a, .b` 两 symbol）；`@content(...)` 参数内 completion（content FunctionArgument parent=@content；`_nodePath` 访问 colorOnlyChildren；`#{...}` 插值后 `$variables` 提案；nested `var()` 首参 custom properties；非 var 函数空）；SCSS `@at-root` Stylesheet fallback completion；`VariableCollector` SCSS selector 位置的 `--a` 标识符供 `var()` 提案。测试新 `css_scss_less_wave154_atroot_test.dart` 5 + `css_scss_less_wave154_completion_test.dart` 13；completion 4714；validation 751；symbols/folding 154（52→56 symbols）；selection/colors 321（62→64 / 217→219）；hover 370；nav 133；analyze clean。仍缺：invalid multi-condition `@at-root` 的 hover 仍与上游不同（上游 `<@at-root>`/specificity range 0..56 vs 端口 text-based 吞 trailing markup/end 59/60；`and` 形 0..25 vs 62/67）；`@content` 之外 CSS format/completion/hover/nav 无 live runtime 接线；malformed at-root query 形状（除两个 fixture）未做 oracle；SCSS custom-property 声明值 quirk（`.x { --a: red }`）为既有差异。
- 浮层交互：查找栏、选择器、右键菜单、补全等具备按钮/选中/禁用语义；按钮与右键项通过 `InkWell` 可聚焦，输入框有 `focusBorder`；语义标签测试见 `semi_code_editor_test.dart`。
- 已知例外（§8）：Color picker、代码折叠 provider（宿主提供 `foldingRegions`）、CodeLens 按行 view zone、InlayHint 折行续行注入、触摸长按/手柄、真实设备 IME 矩阵。

## 7. Standalone facade（38 导出对标）

`Monaco` facade（`lib/src/monaco/standalone/monaco.dart`）提供：

- 模型：`createModel`、`getModel`、`getModels`、`setModelLanguage`、`disposeModel`、`onDidCreateModel`、`onWillDisposeModel`、`onDidChangeModelLanguage`。
- 标记：`setModelMarkers`、`removeAllMarkers`、`getModelMarkers`、`onDidChangeMarkers`。
- 编辑器/diff：`createEditor`、`getEditors`、`disposeEditor`、`onDidCreateEditor`、`createDiffEditor`、`getDiffEditors`、`createMultiFileDiffEditor`、`onDidCreateDiffEditor`。
- 命令/键位：`addCommand(MonacoCommandDescriptor)`、`registerCommand`、`addEditorAction`、`addKeybindingRule(s)`。
- 主题/度量：`defineTheme`、`setTheme`、`remeasureFonts`。
- 分词/着色：`tokenize`（词法级 token：keyword/identifier/number/string/delimiter/text）、`colorize` / `colorizeModelLine`（转义 HTML）。
- Openers：`registerLinkOpener`/`openLink`、`registerEditorOpener`/`openEditor`。
- 命名空间：`createMonacoEditorAPI()` 返回 `MonacoEditorAPI`。
- 显式不支持：`createWebWorker`、`colorizeElement` 抛出 `UnsupportedError`（DOM/Worker 专属）。
- 事件/命令订阅返回 `MonacoSubscription`（`dispose()` 取消）；`Monaco.dispose()` 清理 controllers/models/markers/commands。

API smoke 测试：`test/monaco/standalone_api_test.dart`、`test/monaco/public_api_test.dart`。

## 8. 测试与验收命令

```sh
flutter test test/monaco
flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco
flutter test tool/monaco_parity/options_report.dart   # 180 editor key 默认值 0 diff（190 spec 总表见 options_matrix.md）
flutter test benchmark/monaco_interaction_benchmark_test.dart --reporter expanded
python3 tool/monaco_parity/check_drift.py            # 上游 pin 漂移检查
python3 tool/monaco_parity/build_options_reference.py # 重新生成 options.json/registry/matrix
python3 tool/monaco_parity/gaps_report.py
```

当前基线（2026-12-26，wave155 后）：`flutter test test/monaco` **22045 passed / 137 skipped**（跳过项为缺 TextMate 语料；`docs/porting_audit/runs/2026-12-26-monaco-tests-after-wave155.log`）；options 190 spec = 180 editor（82/17/81）+ 7 model（4/1/2）+ 2 standalone（1/1/0）+ 1 config-schema（1/0/0）= 88 implemented / 19 partial / 83 explicitException（180 editor key 默认值 0 diff）；LSP 312（wave155 无变更）；CSS 6729；独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE；真实设备矩阵/IME 手测未执行（见发布检查清单）。
2026-12-16 快照（历史）：全仓 `flutter test` 4484 passed / 118 skipped；`test/monaco` 1123 passed / 118 skipped；`flutter analyze` 0 errors/0 warnings；180 个上游 editor option key 默认值 0 diff。

## 9. 显式例外（摘要）

完整清单见 `docs/monaco_upstream_parity_plan.md` §8 与 `docs/monaco_parity/options_matrix.md`：

- 颜色装饰器只提供色块与下划线，无上游取色器；折叠区域由宿主 `foldingRegions` 提供，无内置折叠 provider。
- CodeLens 使用顶部 lens 条而非按行 `CodeLensViewZone`；InlayHint 注入只作用于模型行首段（折行续行不注入）。
- `EditableDiffEditor` 已按维护者决定移除（上游没有独立可编辑 diff 组件；可编辑性应作为 `SemiDiffEditor` 的 `readOnly`/`originalEditable` 选项实现，尚未实现）；触摸长按/选区手柄未实现（pen 按鼠标选择）；真实设备 IME 矩阵未跑。
- 83 个选项为显式例外（180 editor 81 + 7 model 2 + 2 standalone 0 + 1 config-schema 0；存值/可在矩阵查看原因），如 `trimAutoWhitespace`、`largeFileOptimizations`（模型级）、`cursorHeight`、`cursorSurroundingLines`、`cursorSmoothCaretAnimation`、`smoothScrolling`、`accessibilityPageSize`、`wordWrapOverride1`/`wordWrapOverride2` 等。
