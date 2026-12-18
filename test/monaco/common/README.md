# test/monaco/common — MON-CORE-21 上游 common/node 测试逐文件移植

上游基线：**VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`**
（`1.134.0-8734-gbfbf12b35b9`，本地 checkout `~/Documents/Code/Html/vscode`）。

本目录为 `MON-CORE-21（Upstream editor test corpus not mapped to a feature）`
建立「上游测试 → Flutter 对照测试」的**逐文件证据**：只读取 `lib/`，写范围仅本目录。
文件名格式 `<upstream_name>_upstream_test.dart`，文件头注明上游路径 + commit。

<!-- common-totals: files=25 ported=224 skipped=99 outOfScope=71 dartTests=330 dartSkips=100 -->

上述标记由 `common_upstream_drift_test.dart` 校验（文件数、上游用例移植/跳过/超范围数、
Dart `test(...)` 数与 `skip:` 数必须与映射表和磁盘一致）。

## 方法（预期从哪里来）

1. 从 `test/monaco/audit_core/CORE21_TEST_CORPUS.json` 中挑 **DIRECT** 且本仓已有
   等价实现的测试文件，逐条把上游 `test(...)` 的 `assert` 改写成 Dart `expect`。
2. **没有一条预期来自 Dart 实现的反推**：字面量、before/after 标志、`calledFor`
   数组、`Range.toString()` / `Position.toString()` 结果都照抄上游断言；上游用镜像模型/
   服务注册/worker 等未移植 harness 的用例则 `skip` 并写明原因，绝不改写预期使其通过。
3. 对上游用例的可见范围做显式裁剪（例如 `editableTextModel.test.ts` 62 个用例只取
   两个 flag suite 的 11 个；`positionOffsetTransformer.test.ts` 只裁掉越过文档末尾
   的那一条预期），裁剪原因逐条记录在下方映射表与缺口清单。
4. 防漂移：`UPSTREAM_MAPPING.json` 记录映射，`common_upstream_drift_test.dart`
   校验（a）映射自洽、（b）Dart 测试与 lib 目标文件存在、（c）映射 commit 与
   CORE-21 corpus 一致、（d）每个上游文件在 corpus 中仍是 `DIRECT` 的 test、
   （e）上游 checkout 存在时校验源文件存在且仍声明映射的 `suite(...)`、
   （f）目录内没有未映射的 `*_upstream_test.dart`，单文件移植数不超过其 Dart
   `test(...)` 数、（g）README 顶部机器可读 totals 标记与映射/磁盘一致。

## 映射表

| 上游测试文件（`src/vs/editor/test/`） | Dart 文件 | 上游用例（移植/跳过） | lib 目标 | 说明 |
|---|---|---|---|---|
| `common/core/lineRange.test.ts` | `line_range_upstream_test.dart` | 4 / 0 | `diff/line_range.dart` | `contains`、`addRange`、`getUnion`、`intersects` 全部移植 |
| `common/core/cursorColumns.test.ts` | `cursor_columns_upstream_test.dart` | 6 / 1 | `controller/goto_line.dart`、`controller/reindent_operations.dart`、`textbuffer/indentation.dart` | 可见列 ↔ 列、四个 tab stop helper 移植；`toStatusbarColumn` 未移植故整条不移植（省略，不写成 skip 测试）；emoji（📚）行见缺口 3 |
| `common/core/characterClassifier.test.ts` | `character_classifier_upstream_test.dart` | 1 / 0 | `textbuffer/word_character_classifier.dart` | 泛型 `CharacterClassifier<number>(0)` 由 `WordCharacterClassifier`（默认 0、同一 `get/set` 契约）承接 |
| `common/core/positionOffsetTransformer.test.ts` | `position_offset_transformer_upstream_test.dart` | 2 / 0 | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/piece_tree_text_buffer.dart` | 上游纯 `PositionOffsetTransformer` 在本仓没有独立类，由 `TextModel.getPositionAt/getOffsetAt`（该映射唯一消费者）承接；`getPosition` 末条越界预期按缺口 6 裁剪 |
| `common/model/modelEditOperation.test.ts` | `model_edit_operation_upstream_test.dart` | 8 / 0 | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/piece_tree_text_buffer.dart`、`textbuffer/model_types.dart` | 反向编辑往返比较；wave20 修复 lib `_getInverseEditRanges` 后 8/8 通过 |
| `common/model/editableTextModel.test.ts` | `editable_text_model_flags_upstream_test.dart` | 47 / 3（另 12 超范围） | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/model_types.dart`、`textbuffer/range.dart` | 认领 50/62 例：`mightContainRTL`（6）+ `mightContainNonBasicASCII`（5）两个 flag suite，以及 `EditorModel - EditableTextModel.applyEdits` suite 中走共享 helper `testApplyEditsWithSyncedModels` 的 39 例（original/expected 行数组与 `editOp` 参数由上游源码机械转写，断言复刻该 helper 三步）。3 例 `high-low surrogates 1/2/3` skip，见缺口 14（lib `applyEdits` 未跑 `_validateEditOperations`/`validateRange`）。12 例超范围：2 overlapping 期望抛错、2 change-while-emitting 需 raw change stream、3 EOL/undo 内部、5 CRLF 归一化在另一 suite |
| `common/model/model.modes.test.ts` | `model_modes_upstream_test.dart` | 3 / 11 | `editor_view/text_model_tokens.dart`、`language/tokenization/tokenization_types.dart` | 缓存行为 3 例；失效粒度 11 例为 documented deviation（见缺口 2） |
| `common/model/linesTextBuffer/linesTextBufferBuilder.test.ts` | `lines_text_buffer_builder_upstream_test.dart` | 12 / 0 | `textbuffer/piece_tree_text_buffer_builder.dart`、`textbuffer/piece_tree_text_buffer.dart` | EOL 探测 / BOM / RTL / 非基本 ASCII 标志全部移植 |
| `common/model/editStack.test.ts` | `edit_stack_upstream_test.dart` | 1 / 0 | `textbuffer/edit_stack.dart`、`textbuffer/text_change.dart`、`textbuffer/selection.dart`、`textbuffer/piece_tree_types.dart` | 上游唯一用例 issue #118041：`SingleModelEditStackData` 序列化/反序列化后逐字段相等（Dart 无结构相等，改逐字段 `expect`） |
| `common/model/textModelTokens.test.ts` | `text_model_tokens_upstream_test.dart` | 1 / 1 | `diff/offset_range.dart` | 上游 `RangePriorityQueueImpl` 未移植；`addRange` 的合并算法与 lib `OffsetRangeSet.addRange` 逐行同源（`offsetRange.ts`），按它移植；`addRangeAndResize` skip |
| `common/model/textChange.test.ts` | `text_change_upstream_test.dart` | 10 / 0 | `textbuffer/text_change.dart` | 9 个压缩用例（simple 1/2、complex1、gen1..gen6）+ `write`/`read` 往返（#118041） |
| `common/modes/supports/characterPair.test.ts` | `character_pair_support_upstream_test.dart` | 7 / 6 | `language/language_configuration.dart`、`language/auto_closing.dart` | 7 个配置组合用例由 `effectiveAutoClosingPairs`/`effectiveSurroundingPairs` 承接（含 brackets 派生）；6 个 `shouldAutoClose` 见缺口 8 |
| `common/services/unicodeTextModelHighlighter.test.ts` | `unicode_text_model_highlighter_upstream_test.dart` | 1 / 0 | `language/unicode_highlighter.dart` | `computeUnicodeHighlights (#168068)` 完整预期对象（4 个 NBSP 范围） |
| `common/model/model.test.ts` | `model_upstream_test.dart` | 21 / 11 | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/piece_tree_text_buffer.dart`、`language/document_highlight.dart` | `Editor Model - Model` 的 17 个取值/插入/删除用例、`Model Line Separators` 3 例（U+2028 与 lone CR 行切分）、`Words › Get word at position`；9 个 `eventing` 与 2 个多语言 `Words` 用例见缺口 11/5 |
| `common/model/linesTextBuffer/linesTextBuffer.test.ts` | `lines_text_buffer_upstream_test.dart` | 18 / 11 | `textbuffer/piece_tree_text_buffer.dart`、`editor_view/text_model.dart`、`textbuffer/model_types.dart` | `_getInverseEditRanges`（私有 static）经其唯一公开投影 `applyEdits(computeUndoEdits: true)` 的 reverse op range 断言 18 例；`_toSingleEditOperation` 11 例见缺口 12 |
| `common/core/range.test.ts` | `range_upstream_test.dart` | 9 / 0 | `textbuffer/range.dart`、`textbuffer/position.dart` | 9 个上游 test 全部移植（empty / swap×2 / no-swap×2 / `compareRangesUsingEnds` / `containsPosition` / `containsRange` / `areIntersecting`）。Dart 禁止同名静态+实例成员，按 lib 头注释映射：`isEmpty()`→`isEmptyRange()`、`containsPosition()`→`containsPositionIn()`、`containsRange()`→`containsOther()`；两个静态比较函数同名保留 |
| `common/model/textModelSearch.test.ts` | `text_model_search_upstream_test.dart` | 6 / 0（另 36 超范围） | `textbuffer/text_model_search.dart`、`editor_view/text_model.dart`、`textbuffer/word_character_classifier.dart` | 只取上游 42 例中**未被** `test/monaco/textbuffer/upstream_text_model_test.dart` 认领的用例：`isMultilineRegexSource`（2）、`parseSearchRequest invalid`、`\r can never be found`、#74715 `\d*` 空匹配、#100134 零长匹配跨代理对（LF+CRLF 双跑）。其余 36 例由该文件的冻结上游运行时捕获覆盖，不重复认领 |
| `common/core/textLength.test.ts` | `text_length_upstream_test.dart` | 2 / 0 | `textbuffer/document.dart`、`textbuffer/position.dart`、`diff/editor/diff_editor_api.dart` | 本仓**无独立 `TextLength` 类**（`lib/` 里唯一的 `TextLength` 是 `line_injected_text.dart` 的局部变量 `injectedTextLength`）。上游 `TextLength.ofText(t)` 的唯一直观测投影是文档末位置 `TextLength.fromPosition(positionAt(t.length))` = `(lineNumber-1, column-1)`，lib 中消费该算术的是 `diff_editor_api.dart` 的 `addToPosition`/`lengthBetweenPositions` 内联实现；2 例经 `Document.getPositionAt` 断言，期望写成上游 `TextLength.toString()` 字面量 |
| `common/languages/defaultDocumentColorsComputer.test.ts` | `default_document_colors_upstream_test.dart` | 13 / 0 | `language/default_document_colors.dart`、`language/color.dart` | 13 个上游 test 全部移植。上游 `TestDocumentModel` 的三成员 duck-type（`getValue`/`positionAt`/`findMatches`）即 lib 的 `DocumentColorComputerTarget`，测试按上游原样重建。上游 `RGBA.red/green/blue` 是 `[0,1]` 分数、lib `MonacoColor` 暴露 8-bit 通道，故以 `channel(f)=(f*255).round()` 换算（1→255、0→0），断言数字仍来自上游字面量 |
| `common/services/findSectionHeaders.test.ts` | `find_section_headers_upstream_test.dart` | 20 / 0 | `editor_view/section_headers.dart`、`textbuffer/range.dart` | 20 个上游 test 全部移植。上游 `ISectionHeaderFinderTarget` 即 lib `SectionHeaderFinderTarget`（测试按上游重建 `TestSectionHeaderFinderTarget`）；上游 `foldingRules: { markers: { start } }` 对应 lib `foldingMarkers: SectionHeaderFoldingMarkers`；上游 `{...options, blockCommentStartToken}` 对象展开在 Dart 按字段重建同一 options。`section headers must be in comments when specified` 上游只断言 `shouldBeInComments` 标志，逐条照抄 |
| `common/model/editableTextModelAuto.test.ts` | `editable_text_model_auto_upstream_test.dart` | 4 / 0 | `editor_view/text_model.dart`、`textbuffer/model_types.dart`、`textbuffer/range.dart` | `auto1..auto4` 全部移植：编辑列表与期望行数组为上游字面量，断言复刻上游共享 helper `testApplyEditsWithSyncedModels` 的三步（应用→expected、应用反向→original、反向的反向→原编辑）。上游额外驱动的 `MirrorTextModel` 镜像模型在 lib 无对应类，故镜像同步断言不移植（不属于上游 `assert` 字面量） |
| `common/services/editorWebWorker.test.ts` | `editor_web_worker_upstream_test.dart` | 4 / 0（另 23 超范围） | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/piece_tree_text_buffer.dart` | 27 例中 4 个 `ICommonModel#*` 移植（offsetAt / positionAt / validatePosition #15882 / getValueInRange #17424）。上游经 `worker.addModel(lines)` 建模型，Dart 用 `Document.create` + `TextModel.wrap` 承接同一 piece-tree buffer；`Number.MAX_VALUE`→`1<<40`、`Number.MIN_VALUE`→`0`（`IPosition` 为整数）。23 例驱动 `$computeStringDiff`/`$computeMoreMinimalEdits`/`$computeDiff`/`$textualSuggest`/diff-computer fallback，本仓无对应可观测 API |
| `common/viewLayout/lineHeights.test.ts` | `line_heights_upstream_test.dart` | 18 / 20 | `editor_view/line_heights.dart`、`editor_view/view_model.dart`、`textbuffer/range.dart` | 38 例中 18 个移植：默认/自定义行高、累积高度、重叠 last-wins/max、改 id、复杂组合、auto-commit-on-read。观测面映射：上游 `insertOrChangeCustomLineHeight(px)` → Dart `EditorLineHeightDecoration.multiplier = px/defaultLineHeight`；`heightForLineNumber(n)`→`heightForViewLine(n)`、`getAccumulatedLineHeightsIncludingLineNumber(n)`→`offsetForViewLine(n+1)`；`CustomLineHeightData[]` 构造 → `apply(decorations, viewModel)`。20 个 `onLinesInserted`/`onLinesDeleted` 用例 skip（Dart 管理器按 ViewModel 投影重解析、无行表移位 API，见缺口 15） |
| `common/model/textModelWithTokens.test.ts` | `text_model_with_tokens_upstream_test.dart` | 1 / 28 | `editor_view/bracket_matcher.dart`、`textbuffer/document.dart`、`textbuffer/position.dart`、`textbuffer/range.dart` | 29 例中 1 个移植：`bracket matching 2`（20 条括号匹配断言 + 全模型逐位 `assertIsNotBracket`）。上游比较两个括号 `Range`，Dart `findMatchingBrackets` 返回两个括号 `Position`，期望 `Range(l,c,l,c+1)`→`Position(l,c)`。`bracket matching 1` 在 (2,4) 是 lib 偏差（见缺口 17）故 skip；其余 27 例依赖多字符括号对、token 感知括号匹配、嵌入语言/registry、或公开的 `TextModel` guides API（缺口 16） |
| `common/viewLayout/linesLayout.test.ts` | `lines_layout_upstream_test.dart` | 2 / 10 | `editor_view/view_layout.dart`、`editor_view/view_zones.dart`、`editor_view/editor_line_metrics.dart` | 12 例中 2 个移植（LinesLayout 1 / LinesLayout Padding 的非 whitespace 部分）：`new LinesLayout(count, lineHeight, padTop, padBottom, [])`→`ViewLayout.forRowCount`；`getLinesTotalHeight`→`contentHeight`；`getVerticalOffsetForLineNumber`→`lineTop`；`insertWhitespace`→`ViewZoneSpec.afterLine(heightInPx)`。10 例 skip：2 条是「光标落在 whitespace 内」的 zone 命中偏差（缺口 18），其余依赖 whitespace 变更访问器、`findInsertionIndex`、viewportData/centeredLineNumber、`getWhitespaceViewportData`/`getWhitespaceAtVerticalOffset` |

合计：**25 个上游测试文件、224 个上游用例断言移植为可执行测试、99 个上游用例不移植**
（其中 100 个在 Dart 里以 `skip:` 测试显式保留——`linesLayout` 把 2 个已移植用例里
不成立的越界断言拆成独立的 skip 证据，故 skip 数比不移植用例多 1；1 个
`CursorColumns.toStatusbarColumn` 整条省略），另有 71 个上游用例因 harness 未移植或
已被别处认领而不在本批范围。

本目录共 **337 个 Dart `test`**：**237 个执行、100 个 skip**
（其中 330 个上游派生测试：230 执行 + 100 skip；另 7 个为防漂移测试）。

注意：`common/model/model.test.ts` 与已由 `test/monaco/textbuffer/upstream_text_model_test.dart`
覆盖的 `common/model/textModel.test.ts` 是**两个不同的上游文件**（前者测编辑/行分隔/word
取值，后者测 `TextModelData.fromString`/validate/快照），本批只新增前者，未重复后者。

## 为什么没有移植更多上游文件（避免与既有测试重复）

`audit_core/README.md` 已统计 23 个上游文件在 `test/monaco/` 下已有对照测试；这些
文件不在本目录重复移植，例如：

- `common/model/textModel.test.ts`、`textModelSearch.test.ts`（本批只补该文件未被认领的
  6 个纯逻辑/回归用例，见映射表）、
  `modelDecorations.test.ts`、`pieceTreeTextBuffer.test.ts`、
  `intervalTree.test.ts`、`textModelTokens` 之外的 token 家族、`editStack.test.ts` 的
  同主题自写测试 → `test/monaco/textbuffer/upstream_*.dart`
- `common/diff/diffComputer.test.ts`、`node/diffing/defaultLinesDiffComputer.test.ts`
  → `test/monaco/diff/upstream_*.dart`
- `common/core/range.test.ts` → `test/monaco/textbuffer/position_range_test.dart`
  （该文件是自写行为矩阵；本批另按上游字面预期在 `range_upstream_test.dart` 完成 9/9 移植，
  两者来源不同，映射表只认领后者）
- `common/services/findSectionHeaders.test.ts` → `test/monaco/editor_view/section_headers_test.dart`
  （该文件把上游 20 例改写成含 minimap 集成/绘制/语言配置解析的行为测试；第五批另按上游
  字面预期在 `find_section_headers_upstream_test.dart` 完成 20/20 移植，映射表只认领后者）
- `common/services/languageService.test.ts`、`modelService.test.ts` →
  `test/monaco/languages/…`、`test/monaco/standalone/model_service_upstream_test.dart`
- `common/modes/languageConfiguration.test.ts` → `test/monaco/language/language_configuration_upstream_test.dart`
- `common/viewLayout/lineHeights.test.ts` → `test/monaco/editor_view/line_heights_test.dart`

`editStack.test.ts` 的 `SingleModelEditStackData` 往返断言本批已移植（`edit_stack_upstream_test.dart`）；
`test/monaco/textbuffer/edit_stack_test.dart` 是自写行为矩阵、不是上游派生，二者主题重叠但
来源不同（本目录条目携带上游字面量）。

其余 DIRECT 文件依赖的类/函数在本仓没有等价实现（只读 `lib/`，本批无法补齐），因此未移植，
避免「测试自造实现」的伪证据：`stringEdit` / `textEdit` /
`stringBuilder` / `lineTokens`（上游 `LineTokens` 是视图侧 token 容器，本仓同名类是
TextMate 输出器）/ `tokenStore` / `tokensStore` / `bracketPairColorizer/*`
（`beforeEditPositionMapper` / `brackets` / `combineTextEditInfos` / `concat23Trees` /
`getBracketPairsInRange` / `length` / `smallImmutableSet` / `tokenizer`）/
`prefixSumComputer` / `lineDecorations` / `inlineDecorations` / `lineBreakData` /
`monospaceLineBreaksComputer` / `overviewZoneManager` / `richEditBrackets` /
`electricCharacter` / `onEnter` / `linkComputer` /
`semanticTokensDto` / `semanticTokensProviderStyling` / `markerDecorationsService` /
`languagesAssociations` / `languagesRegistry` / `textResourceConfigurationService` /
`editorWebWorker`（仅 3 个 `ICommonModel` 用例可映射到模型，其余依赖未移植 worker）/
`textToHtmlTokenizer` / `viewLineRenderer` / `linesLayout`（本仓 `ViewLayout` 是内容坐标
语义、方法与上游 `LinesLayout` 不重叠）/ `glyphLanesModel` / `model.line`
（`computeIndentLevel` 只是 `editor_view/layers/indent_guides_layer.dart` 内的私有
helper，没有公开观测点）/ `modelInjectedText`（已被
`test/monaco/textbuffer/upstream_text_model_remaining_test.dart` 的运行时捕获覆盖）/
`annotations` / `cursorAtomicMoveOperations`（`AtomicTabMoveOperations` 无等价类）/
`supports/tokenization`（上游 `TokenTheme` 属 editor 侧 `tokenization.ts`：颜色不校验 `#`、
`_match` 返回已合并 defaults 的 `ThemeTrieElementRule`；本仓 `textmate/theme.dart` 是
vscode-textmate `theme.ts` 的 1:1 移植：颜色必须 `#rrggbb`、defaults 由 `getDefaults()`
单独提供、`match()` 只回 scope 自身规则。两者语义不同源，强行移植会变成「测试自造实现」，
故不移植；已实测确认不是 lib 偏差：`parseTheme` 对 `'F8F8F2'` 返回 null 而 `'#F8F8F2'`
正常，与 vscode-textmate 一致）/
`textModelWithTokens`（本仓无 `findPrevBracket`，且 indent-guide 用例需要
`TextModel.guides` 公开 API）。

## 跳过明细与缺口（重要，勿删）

1. ~~**`_getInverseEditRanges` 与上游不一致（lib 偏差）**~~ **已修复（wave20）**：`piece_tree_text_buffer.dart` 的 `_getInverseEditRanges` 已按上游逐行移植（非插入操作返回空 range、`prevOpEndLineNumber/Column` 累积、`eolCount/firstLineLength/lastLineLength`），`modelEditOperation` 8/8 通过。
   历史记录：曾对**非插入操作**返回 `[start, start + 原 range 长度)` 而非上游的
   `[start, start)`，导致 `applyEdits(..., computeUndoEdits: true)` 反向编辑错删文本。
2. **tokenization 失效粒度（documented deviation，`model.modes` 11/14 用例）**
   `lib/src/monaco/editor_view/text_model_tokens.dart` 文件头明确记录：本移植
   「synchronously tokenize on demand」，编辑后失效**从首个变更行起的整个后缀**；
   上游只重编码被触及的行。因此上游 `calledFor` 期望（如一次行内插入后只重编码
   `['-']`）在 Dart 侧不可能成立，保留为 skip 证据。
3. **CJK/emoji 可见列宽度（`cursorColumns` 行级缺口）**
   `lib/src/monaco/controller/goto_line.dart` 的 `_nextVisibleColumn` 只把 CJK
   全角字符计 2 宽，没有上游 `strings.isEmojiImprecise`（📚 等 emoji 计 2 宽）。
   上游 `visibleColumnFromColumn` / `columnFromVisibleColumn` 里的 `📚az` 行因此
   略去（该两组断言其余 40+ 行照旧移植）。
4. **`CursorColumns.toStatusbarColumn` 未移植** —— 整条上游用例省略（不虚构测试）。
5. **`MirrorTextModel` / `testApplyEditsWithSyncedModels` 未移植** ——
   `editableTextModel.test.ts` 的 51 个用例与 `editableTextModelAuto.test.ts` 全部
   4 个用例不在本批范围。
6. **offset 越过文档末尾时位置映射不一致（`positionOffsetTransformer` 裁剪）**
   上游 `PositionOffsetTransformer.getPosition` 对越界 offset 外推
   （`'123456\nabcdef\nghijkl\nmnopqr'` 的 offset 28 → `(4,8)`）；本仓
   `TextModel.getPositionAt`（piece tree）夹到文档末尾 → `(4,7)`。最小复现：

   ```dart
   final model = TextModel.createFromString('123456\nabcdef\nghijkl\nmnopqr');
   model.getPositionAt(28); // (4,7); upstream PositionOffsetTransformer → (4,8)
   ```

   因此 `getPosition` 的上游末条预期被裁剪（其余 28 条与 `getOffset` 往返全部保留）。
7. ~~**`brackets` 不派生 auto-closing pairs（lib 缺口）**~~ **已修复（wave21）**：`LanguageConfiguration.effectiveAutoClosingPairs` 按上游 `CharacterPairSupport` 的 `else if (config.brackets)` 派生，且显式空 `surroundingPairs` 不再回退（`surroundingPairs ?? effectiveAutoClosingPairs`）；`characterPair` 的 7 个配置组合用例全部通过。
   上游 `CharacterPairSupport` 在未配置 `autoClosingPairs` 时用 `brackets` 派生
   `getAutoClosingPairs()`；本仓 `LanguageConfiguration` 只有 `autoClosingPairs`/
   `brackets` 两个独立字段，没有该派生，`MonacoEditorController._autoClosingPairs()`
   只读 `autoClosingPairs`。最小复现：只注册 `brackets: [CharacterPair('a','b')]`
   的语言，键入 `a` 不会自动补 `b`，而上游会。
8. **`shouldAutoClose` 的 token 类型门控未移植（`characterPair` 6 个用例）**
   上游 `StandardAutoClosingPairConditional.shouldAutoClose(scopedLineTokens, column)`
   依据 `notIn`（string/comment）判断是否自动闭合；`lib/src/monaco/language/
   auto_closing.dart` 文件头明确记录该 token 部分「remains a separate backlog item」，
   本仓无 `ScopedLineTokens`/`createFakeScopedLineTokens` 等价物，6 个用例 skip。
9. **显式空 `surroundingPairs` 的回退语义偏差（lib 偏差，未被上游测试覆盖）**
   上游 `this._surroundingPairs = config.surroundingPairs || this._autoClosingPairs`
   （JS 中空数组为真值 → 显式 `[]` 保持空）；本仓 `effectiveSurroundingPairs` 在
   `surroundingPairs` 为空列表时回退到 `autoClosingPairs`。上游
   `only empty surroundingPairs` 用例因未配置 `autoClosingPairs` 而两侧同为空、
   断言仍通过；差异只在「显式空 surroundingPairs + 非空 autoClosingPairs」组合出现。
   最小复现：

   ```dart
   final c = LanguageConfiguration(
     autoClosingPairs: [CharacterPair('a', 'b')],
     surroundingPairs: const <CharacterPair>[],
   );
   c.effectiveSurroundingPairs; // [a,b]；上游 CharacterPairSupport.getSurroundingPairs() → []
   ```

10. 其余未移植 DIRECT 文件（`model.line` / `textModelWithTokens` 等，见上节）；它们
    不是「已覆盖」，而是「本仓无对应实现」。
11. **`registerViewModel` / `ModelRawContentChangedEvent` 未移植（`model.test.ts` 9 个
    eventing 用例 skip）**：上游 `Editor Model - Model` 的 eventing 断言语义依赖
    `thisModel.registerViewModel(spyViewModel)` 收到的 raw 变更流
    （`ModelRawLineChanged` / `ModelRawLinesInserted` / `ModelRawLinesDeleted` /
    `ModelRawFlush` 及其 `versionId`/`isUndoing`/`isRedoing` 标志）。本仓 `TextModel`
    只暴露聚合的 `onDidChangeContent`（`TextModelContentChangedEvent`），没有
    `IViewModel` 注册接口，也没有 raw change 观测点，因此 9 个 eventing 用例
    （insert/delete 各 4 个 + `setValue eventing`）全部 skip，未改写预期。
12. **私有 static helper 不可观测（`linesTextBuffer.test.ts` 11 个用例 skip）**：
    `PieceTreeTextBuffer._toSingleEditOperation` 是 library-private，唯一调用点
    `_reduceOperations` 仅在 1000+ 操作时触发；上游 test 直接以 1-9 个编辑调用它并断言
    合并后的 `IValidatedEditOperation`。公开 `applyEdits` 无法构造等价输入（补 997 个
    no-op 会改变合并文本），故 11 例 skip。同一文件的 `_getInverseEditRanges` 有公开投影
    （`applyEdits(..., computeUndoEdits: true)` 的 reverse operation `range`），18 例已移植。

13. **无独立 `TextLength` 类（`textLength.test.ts` 经投影断言）**：本仓没有
    `TextLength` 类型（`lib/` 里唯一的 `TextLength` 是 `line_injected_text.dart` 的局部变量
    `injectedTextLength`，与上游无关）。上游 `TextLength` 的唯一直观测投影是文档末位置：
    `TextLength.ofText(t) == TextLength.fromPosition(positionAt(t.length))`
    `== (lineNumber - 1, column - 1)`，lib 中消费同一算术的是
    `diff/editor/diff_editor_api.dart` 的 `addToPosition` / `lengthBetweenPositions` 内联实现。
    2 例因此经 `Document.getPositionAt` 断言、期望写成上游 `TextLength.toString()` 字面量
    （`'0,0'` 等），未新增 `TextLength` 类（不改 `lib/`）。最小复现：

    ```dart
    // 上游 TextLength.ofText 在本仓没有同名观测点：
    //   TextLength.ofText('a😀𝄞b') → new TextLength(0, 6)
    // 等价投影：
    final Document d = Document.create('a😀𝄞b');
    final Position end = d.getPositionAt('a😀𝄞b'.length); // 1,7
    // (end.lineNumber - 1, end.column - 1) == (0, 6)
    ```

14. **`applyEdits` 不校验 range（`editableTextModel.test.ts` 3 例 skip，lib 偏差）**：
    上游 `TextModel.applyEdits` 先经 `_validateEditOperations` →
    `_validateEditRange`/`validateRange`（`StringOffsetValidationType.SurrogatePairs`）把
    落在代理对中间的 range 前移或扩展成整对，再交给 buffer。本仓
    `TextModel.applyEdits`（`editor_view/text_model.dart:889`）直接委托
    `Document.applyEdits` → `PieceTreeTextBuffer.applyEdits`，**不经过**
    `validateRange`；`validateRange` 本身已按上游 1:1 实现，只是这条路径没调用它。
    因此 `high-low surrogates 1/2/3` 失败（切开的代理对被原样写入），
    `high-low surrogates 4`（range 正好包住整对）通过。按「发现 lib 偏差不改 lib」
    处理：3 例 `skip:` 并保留上游预期字面量。最小复现：

    ```dart
    final TextModel m = TextModel.createFromString('\u{1F4DA}some'); // '📚some'
    m.validateRange(Range(1, 2, 1, 2)); // [1,1 -> 1,1]  ← 校验器本身正确
    m.applyEdits(<ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(null, Range(1, 2, 1, 2), 'a', false, false, false),
    ]);
    m.getValue().runes.toList();
    // 上游: [97, 128218, 115, 111, 109, 101]  ('a📚some')
    // 本仓: [55357, 97, 56538, 115, 111, 109, 101]  (代理对被切开)
    // 若调用方自己先 validateRange 再 applyEdits，则结果与上游一致：
    //   m2.applyEdits([... m2.validateRange(Range(1, 2, 1, 2)) ...]) → 'a📚some'
    ```

15. **`LineHeightsManager` 无行表移位 API（`lineHeights.test.ts` 20 个用例 skip）**：
    上游 `LineHeightsManager` 维护有序 `CustomLine[]` 行表，支持 `onLinesInserted` /
    `onLinesDeleted` 在文档结构变化时平移行号与前缀和。本仓
    `lib/src/monaco/editor_view/line_heights.dart` 的 `LineHeightsManager` 改为
    「按 `ViewModel` 投影重解析」：`apply`/`add`/`remove` 接收 `ViewModel` 后把
    model 行装饰解析成 view 行，不暴露 `onLinesInserted`/`onLinesDeleted`，也没有
    待提交变更队列（读取时总是即时解析）。因此依赖行表移位或 pending 队列的 20 个
    上游用例（deleting/inserting lines 系列 + interleaved callers 系列）无法构造等价
    输入，全部 `skip:` 并保留上游预期字面量；其余 18 个纯高度/累积查询用例逐条通过。
    最小复现（本仓不存在该 API）：

    ```dart
    // 上游：
    //   manager.onLinesDeleted(5, 7); // 行 10..12 的自定义高度平移到 7..9
    // 本仓 LineHeightsManager 无 onLinesDeleted；等价效果需重建 ViewModel 后
    // 重新 apply 同一批 decorations（由 ViewModel 投影负责行号映射）。
    ```

16. **`TextModel.getLineIndentGuide` 无公开 API（`textModelWithTokens` 18 例 skip）**：
    上游 `common/model/textModelWithTokens.test.ts` 的 `TextModel.getLineIndentGuide` suite
    （18 例）断言 `model.getLineIndentGuide(lineNumber)` 返回的
    `{ indentLevel, guideStarts }`。本仓的 indent-guide 计算全部在
    `lib/src/monaco/editor_view/layers/indent_guides_layer.dart` 内部（
    `_IndentGuidesData.indentOf` / `guideCount` 都是私有成员，对外只暴露绘制层
    `IndentGuideRow`/`EditorIndentGuidesLayer`），`TextModel` 没有对应入口，因此这
    18 例保留上游预期字面量并 skip。最小复现（本仓不存在该 API）：

    ```dart
    // 上游：
    //   model.getLineIndentGuide(2) -> { indentLevel: 1, guideStarts: [...] }
    // 本仓：无 TextModel.getLineIndentGuide；等价计算只能经
    //   EditorIndentGuidesLayer/_IndentGuidesData（私有），测试不可达。
    ```
17. **`findMatchingBrackets` 不回退到「结束于光标的闭括号」（lib 偏差，
    `textModelWithTokens` 的 `bracket matching 1`）**：
    上游 `BracketPairs.matchBracket(position)` 在位置 `(2,4)`（文本
    `)]}{[(\n)]}{[(`）匹配到 `[Range(2,3,2,4), Range(1,4,1,5)]`：该位置同时是
    `}`（结束于光标）和 `{`（开始于光标）的边界，上游优先取**结束于光标**的闭括号
    及其配对；本仓 `findMatchingBrackets` 先取「开始于光标」的开括号，若它没有配对
    则直接返回 `null`。最小复现：

    ```dart
    findMatchingBrackets(Document.create(')]}{[(\n)]}{[('), const Position(2, 4))
    // 本仓：null
    // 上游：Range(2,3,2,4) 与 Range(1,4,1,5) 配对
    ```
18. **zone 内垂直偏移的行号命中语义不同（lib 偏差，`linesLayout` 2 条断言）**：
    上游 `LinesLayout.getLineNumberAtOrAfterVerticalOffset(y)` 对落在 whitespace
    区间内的 `y` 返回**其后一行**（10 行 10px + 第 2 行后 5px whitespace 时，
    `y = 20/21/24` → 3）；本仓 `ViewLayout.lineNumberAtVerticalOffset(y)` 对 zone 内
    的 `y` 返回**最近锚定行**（→ 2），这是 `view_zones.dart` 明确记录的
    `nearestLine` 命中策略。最小复现：

    ```dart
    ViewLayout.forRowCount(
      metrics: EditorLineMetrics(fontSize: 14, lineHeight: 10, charWidth: 8,
          letterSpacing: 0),
      viewLineCount: 10, scrollTop: 0, viewportHeight: 60,
      viewZones: <ViewZoneSpec>[ViewZoneSpec.afterLine(2, id: 'a', heightInPx: 5)],
    ).lineNumberAtVerticalOffset(20)
    // 本仓：2；上游 getLineNumberAtOrAfterVerticalOffset(20)：3
    ```

## 验证

```
flutter test test/monaco/common        # 337 tests: 237 passed, 100 skipped, 0 failed
dart analyze test/monaco/common        # 0 error / 0 warning
```

## MON-CORE-21 结论与 manifest 建议

**是否具备升级证据：具备「逐文件上游派生对照」的雏形，但不足以转 VERIFIED。**

- 已完成：25 个上游文件、224 个上游用例断言逐条来自上游；corpus/commit 一致性、文件存在性、
  上游 suite 声明、目录内无孤儿派生文件、README 统计一致性均由防漂移测试守护。
- 不足：CORE-21 corpus 有 **309 个 DIRECT** 文件，本批累计覆盖 25 个（约 8.1%）；
  `open_issues` 要求的 72 个 common 纯逻辑文件仍有大部分没有等价 lib 实现或未移植；
  33 个 browser/DOM NEEDS_HARNESS 与 114 快照仍无 harness。
- 反向证据：本批累计发现 4 处 lib 偏差/缺口（`brackets` 不派生 auto-closing pairs、
  显式空 `surroundingPairs` 回退偏差、越界 offset 位置映射夹取差异、`applyEdits` 不校验
  代理对 range）和 1 处
  documented deviation（tokenization 失效粒度），说明当前实现**不能**宣称通过上游
  common 行为验收。第三批新增的 `model.test.ts` / `linesTextBuffer.test.ts` 未发现
  新的 lib 偏差（含 U+2028 与 lone-CR 行切分、`_getInverseEditRanges` 18 例均逐条通过），
  但暴露 2 处「观测面」缺口（缺口 11 raw change stream、缺口 12 私有 helper）。
  第四批（`range` 9 例、`textModelSearch` 6 例、`textLength` 2 例、
  `defaultDocumentColorsComputer` 13 例，共 30 例）同样未发现新的 lib 偏差；
  其中 `textLength` 暴露 1 处「观测面」缺口（缺口 13：本仓无独立 `TextLength` 类）。
  第五批（`findSectionHeaders` 20 例、`editableTextModelAuto` 4 例，共 24 例）**未发现新的
  lib 偏差**：`findSectionHeaders` 的 20 条断言（含 100/97 行分块边界、块注释结束标记剥离、
  region `label` 组列号）与 `editableTextModelAuto` 的 4 条编辑往返断言逐条通过。
  仅记录 1 处「观测面」差异：上游 `testApplyEditsWithSyncedModels` 额外驱动 `MirrorTextModel`
  镜像模型，lib 无对应类，镜像同步断言不移植（不影响上游 `assert` 字面量覆盖）。
  第五批第二轮补 `editableTextModel.test.ts` 的 `applyEdits` suite 39 例（36 通过 + 3 skip），
  **发现 1 处新的 lib 偏差**（缺口 14）：`TextModel.applyEdits` 未调用上游
  `_validateEditOperations`/`validateRange`，落在代理对中间的 range 不会被前移/扩展。
  第六批（`editorWebWorker` 4 例、`lineHeights` 18 例，共 22 例）**未发现新的 lib 偏差**：
  `editorWebWorker` 的 4 条 `ICommonModel` offset↔position/validatePosition/getValueInRange
  断言逐条通过；`lineHeights` 的 18 条高度/累积查询断言逐条通过。仅记录 1 处「观测面」
  缺口（缺口 15：`LineHeightsManager` 无 `onLinesInserted`/`onLinesDeleted` 行表移位 API，
  20 例 skip）。第六批第二轮（`textModelWithTokens` 1 例、`linesLayout` 2 例，共 3 例）
  **发现 2 处新的 lib 偏差**：缺口 17（`findMatchingBrackets` 在「光标同时是闭括号终点
  与开括号起点」处不回退到闭括号，上游有回退）与缺口 18（zone 内垂直偏移的行号命中语义
  不同：本仓取最近锚定行、上游取其后一行）；另记录 1 处「观测面」缺口（缺口 16：
  `TextModel.getLineIndentGuide` 无公开 API，18 例 skip）。
- 建议状态：**PARTIAL**（保留 `UNVERIFIED` 也可，但不能升 VERIFIED）；建议优先补
  `brackets→autoClosingPairs` 派生与 scoped line tokens（可一次解开 7 个上游用例），
  再继续扩移植面。

建议的 manifest 文案（供 lead 写入 `PORTING_MONACO_MANIFEST.json`，本任务不改 manifest）：

```json
"status": "PARTIAL",
"status_basis": "上游 common/core、common/model、common/modes、common/services、common/languages、common/viewLayout 的 25 个 DIRECT 上游测试文件已逐文件移植为 224 个上游派生用例（test/monaco/common/，237 passing / 100 documented skips）；防漂移测试校验 corpus/commit/文件存在/上游 suite/统计一致性。仍缺 284 个 DIRECT 文件与 NEEDS_HARNESS harness；已记录 6 处 lib 行为缺口/偏差（brackets 不派生 autoClosingPairs、显式空 surroundingPairs 回退、越界 offset 夹取、applyEdits 不校验代理对 range、findMatchingBrackets 不回退到闭括号、zone 内偏移行号命中语义），故不高于 PARTIAL。",
"tests": {
  "existing": [],
  "upstream_derived": [
    "test/monaco/common/line_range_upstream_test.dart",
    "test/monaco/common/cursor_columns_upstream_test.dart",
    "test/monaco/common/character_classifier_upstream_test.dart",
    "test/monaco/common/position_offset_transformer_upstream_test.dart",
    "test/monaco/common/model_edit_operation_upstream_test.dart",
    "test/monaco/common/editable_text_model_flags_upstream_test.dart",
    "test/monaco/common/model_modes_upstream_test.dart",
    "test/monaco/common/lines_text_buffer_builder_upstream_test.dart",
    "test/monaco/common/edit_stack_upstream_test.dart",
    "test/monaco/common/text_model_tokens_upstream_test.dart",
    "test/monaco/common/text_change_upstream_test.dart",
    "test/monaco/common/character_pair_support_upstream_test.dart",
    "test/monaco/common/unicode_text_model_highlighter_upstream_test.dart",
    "test/monaco/common/model_upstream_test.dart",
    "test/monaco/common/lines_text_buffer_upstream_test.dart",
    "test/monaco/common/range_upstream_test.dart",
    "test/monaco/common/text_model_search_upstream_test.dart",
    "test/monaco/common/text_length_upstream_test.dart",
    "test/monaco/common/default_document_colors_upstream_test.dart",
    "test/monaco/common/find_section_headers_upstream_test.dart",
    "test/monaco/common/editable_text_model_auto_upstream_test.dart",
    "test/monaco/common/editor_web_worker_upstream_test.dart",
    "test/monaco/common/line_heights_upstream_test.dart",
    "test/monaco/common/text_model_with_tokens_upstream_test.dart",
    "test/monaco/common/lines_layout_upstream_test.dart",
    "test/monaco/common/common_upstream_drift_test.dart",
    "test/monaco/audit_core/core21_test_corpus_test.dart",
    "test/monaco/audit_core/audit_core_summary_test.dart"
  ],
  "result": "PARTIAL_EVIDENCE: 25 upstream test files ported to 224 upstream-derived cases in test/monaco/common (237 passing / 100 documented skips); the previously found lib deviation (_getInverseEditRanges) was fixed in wave20; drift guard checks corpus/commit/file existence/upstream suites/README totals"
},
"evidence": [
  "test/monaco/common/UPSTREAM_MAPPING.json",
  "test/monaco/common/README.md",
  "test/monaco/audit_core/CORE21_TEST_CORPUS.json"
],
"open_issues": [
  "继续移植其余 DIRECT 上游测试并为 NEEDS_HARNESS 建 harness",
  "继续移植剩余 DIRECT 文件（prioritize common/model、common/core、common/viewLayout、common/viewModel）",
  "补 scoped line tokens 与 token 类型门控（解开 characterPair 6 个 shouldAutoClose skip）",
  "为 33 个 browser/DOM 上游测试建 Flutter widget/AX harness",
  "为 114 快照 + 5 GPU + 22 helper 决定处理方式（用户确认）",
  "修正 CORE-21 file_index 计数（267→485）并把 diff fixtures 链接到 MON-CORE-10"
]
```
