# test/monaco/common — MON-CORE-21 上游 common/node 测试逐文件移植

上游基线：**VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`**
（`1.134.0-8734-gbfbf12b35b9`，本地 checkout `~/Documents/Code/Html/vscode`）。

本目录为 `MON-CORE-21（Upstream editor test corpus not mapped to a feature）`
建立「上游测试 → Flutter 对照测试」的**逐文件证据**：只读取 `lib/`，写范围仅本目录。
文件名格式 `<upstream_name>_upstream_test.dart`，文件头注明上游路径 + commit。

## 方法（预期从哪里来）

1. 从 `test/monaco/audit_core/CORE21_TEST_CORPUS.json` 中挑 **DIRECT** 且本仓已有
   等价实现的测试文件，逐条把上游 `test(...)` 的 `assert` 改写成 Dart `expect`。
2. **没有一条预期来自 Dart 实现的反推**：字面量、before/after 标志、`calledFor`
   数组、`Range.toString()` 结果都照抄上游断言；上游用镜像模型/服务注册/worker
   等未移植 harness 的用例则 `skip` 并写明原因，绝不改写预期使其通过。
3. 对上游用例的可见范围做显式裁剪（例如 `editableTextModel.test.ts` 62 个用例只取
   两个 flag suite 的 11 个），裁剪原因逐条记录在下方映射表。
4. 防漂移：`UPSTREAM_MAPPING.json` 记录映射，`common_upstream_drift_test.dart`
   校验（a）映射自洽、（b）Dart 测试与 lib 目标文件存在、（c）映射 commit 与
   CORE-21 corpus 一致、（d）每个上游文件在 corpus 中仍是 `DIRECT` 的 test、
   （e）上游 checkout 存在时校验源文件存在且仍声明映射的 `suite(...)`。

## 映射表

| 上游测试文件（`src/vs/editor/test/`） | Dart 文件 | 上游用例（移植/跳过） | lib 目标 | 说明 |
|---|---|---|---|---|
| `common/core/lineRange.test.ts` | `line_range_upstream_test.dart` | 4 / 0 | `diff/line_range.dart` | `contains`、`addRange`、`getUnion`、`intersects` 全部移植 |
| `common/core/cursorColumns.test.ts` | `cursor_columns_upstream_test.dart` | 6 / 1 | `controller/goto_line.dart`、`controller/reindent_operations.dart`、`textbuffer/indentation.dart` | 可见列 ↔ 列、四个 tab stop helper 移植；`toStatusbarColumn` 未移植故整条 skip；emoji（📚）行见缺口 |
| `common/core/characterClassifier.test.ts` | `character_classifier_upstream_test.dart` | 1 / 0 | `textbuffer/word_character_classifier.dart` | 泛型 `CharacterClassifier<number>(0)` 由 `WordCharacterClassifier`（默认 0、同一 `get/set` 契约）承接 |
| `common/model/modelEditOperation.test.ts` | `model_edit_operation_upstream_test.dart` | 8 / 0 | `editor_view/text_model.dart`、`textbuffer/document.dart`、`textbuffer/piece_tree_text_buffer.dart`、`textbuffer/model_types.dart` | 反向编辑往返比较；wave20 修复 lib `_getInverseEditRanges` 后 8/8 通过 |
| `common/model/editableTextModel.test.ts` | `editable_text_model_flags_upstream_test.dart` | 11 / 0（另 51 超范围） | `editor_view/text_model.dart`、`textbuffer/document.dart` | 只取 `mightContainRTL` / `mightContainNonBasicASCII` 两个 suite；其余依赖未移植 `MirrorTextModel` |
| `common/model/model.modes.test.ts` | `model_modes_upstream_test.dart` | 3 / 11 | `editor_view/text_model_tokens.dart`、`language/tokenization/tokenization_types.dart` | 缓存行为 3 例；失效粒度 11 例为 documented deviation（见缺口） |
| `common/model/linesTextBuffer/linesTextBufferBuilder.test.ts` | `lines_text_buffer_builder_upstream_test.dart` | 12 / 0 | `textbuffer/piece_tree_text_buffer_builder.dart`、`textbuffer/piece_tree_text_buffer.dart` | EOL 探测 / BOM / RTL / 非基本 ASCII 标志全部移植 |
| `common/model/textChange.test.ts` | `text_change_upstream_test.dart` | 10 / 0 | `textbuffer/text_change.dart` | 9 个压缩用例（simple 1/2、complex1、gen1..gen6）+ `write`/`read` 往返（#118041） |
| `common/services/unicodeTextModelHighlighter.test.ts` | `unicode_text_model_highlighter_upstream_test.dart` | 1 / 0 | `language/unicode_highlighter.dart` | `computeUnicodeHighlights (#168068)` 完整预期对象（4 个 NBSP 范围） |

合计：**9 个上游测试文件、49 个上游用例断言移植为可执行测试、19 个上游用例 skip**，
另有 51 个上游用例因 harness 未移植而不在本批范围。

本目录共 **78 个 Dart `test`**（含 `common_upstream_drift_test.dart` 的 5 个防漂移测试）：
60 个执行、18 个 skip。

## 为什么没有移植更多上游文件（避免与既有测试重复）

`audit_core/README.md` 已统计 23 个上游文件在 `test/monaco/` 下已有对照测试；这些
文件不在本目录重复移植，例如：

- `common/model/textModel.test.ts`、`textModelSearch.test.ts`、
  `modelDecorations.test.ts`、`pieceTreeTextBuffer.test.ts`、
  `intervalTree.test.ts`、`editStack.test.ts` → `test/monaco/textbuffer/upstream_*.dart`
- `common/diff/diffComputer.test.ts`、`node/diffing/defaultLinesDiffComputer.test.ts`
  → `test/monaco/diff/upstream_*.dart`
- `common/core/range.test.ts` → `test/monaco/textbuffer/position_range_test.dart`
- `common/services/findSectionHeaders.test.ts` → `test/monaco/editor_view/section_headers_test.dart`
- `common/services/languageService.test.ts`、`modelService.test.ts` →
  `test/monaco/languages/…`、`test/monaco/standalone/model_service_upstream_test.dart`
- `common/modes/languageConfiguration.test.ts` → `test/monaco/language/language_configuration_upstream_test.dart`
- `common/viewLayout/lineHeights.test.ts` → `test/monaco/editor_view/line_heights_test.dart`

本批 9 个文件在 corpus 中**均无** Dart counterpart（`textChange.test.ts` 仅有主题
重叠的 `text_change_eol_test.dart`，且后者不是上游派生）。其余 DIRECT 文件
（`stringEdit` / `textEdit` / `textLength` / `stringBuilder` /
`positionOffsetTransformer` / `lineTokens` / `tokenStore` / `tokensStore` /
`bracketPairColorizer/*` / `prefixSumComputer` / `lineDecorations` /
`inlineDecorations` / `lineBreakData` / `monospaceLineBreaksComputer` /
`overviewZoneManager` / `richEditBrackets` / `characterPair` / `onEnter` /
`linkComputer` / `defaultDocumentColorsComputer` / `semanticTokensDto` /
`markerDecorationsService` / `languagesAssociations` / `languagesRegistry` /
`textResourceConfigurationService` / `editorWebWorker` / `textToHtmlTokenizer` 等）
依赖的类/函数在本仓没有等价实现（只读 `lib/`，本批无法补齐），因此未移植，
避免「测试自造实现」的伪证据。

## 跳过明细与缺口（重要，勿删）

1. ~~**`_getInverseEditRanges` 与上游不一致（lib 偏差）**~~ **已修复（wave20）**：`piece_tree_text_buffer.dart` 的 `_getInverseEditRanges` 已按上游逐行移植（非插入操作返回空 range、`prevOpEndLineNumber/Column` 累积、`eolCount/firstLineLength/lastLineLength`），`modelEditOperation` 8/8 通过。
   `lib/src/monaco/textbuffer/piece_tree_text_buffer.dart` 的
   `_getInverseEditRanges` 对**非插入操作**返回 `[start, start + 原 range 长度)` 而非
   上游的 `[start, start)`（上游仅按插入文本长度决定反向 range）。
   后果：`TextModel.applyEdits(..., computeUndoEdits: true)` 返回的反向编辑再应用时
   会多删/错删文本 —— 7 个上游用例（含 `Insert inline`）在「apply → apply inverse」
   往返后行内容被破坏（例如 `'My First LineLine.'`）。`Replace inline/multi line 1`
   恰好因为反向 range 与原文区间重合而通过。该偏差在
   `IValidEditOperation`（pushEditOperations 的 cursorStateComputer 输入）也可见，
   建议单独立项修复 lib。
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
4. **`CursorColumns.toStatusbarColumn` 未移植** —— 整条上游用例 skip。
5. **`MirrorTextModel` / `testApplyEditsWithSyncedModels` 未移植** ——
   `editableTextModel.test.ts` 的 51 个用例与 `editableTextModelAuto.test.ts` 全部
   4 个用例不在本批范围。
6. 其余未移植 DIRECT 文件见上节；它们不是「已覆盖」，而是「本仓无对应实现」。

## 验证

```
flutter test test/monaco/common        # 78 tests: 60 passed, 18 skipped, 0 failed
dart analyze test/monaco/common        # 0 error / 0 warning
```

## MON-CORE-21 结论与 manifest 建议

**是否具备升级证据：具备「逐文件上游派生对照」的雏形，但不足以转 VERIFIED。**

- 已完成：9 个上游文件、49 个用例断言逐条来自上游；corpus/commit 一致性、文件存在性、
  上游 suite 声明均由防漂移测试守护。
- 不足：CORE-21 corpus 有 **309 个 DIRECT** 文件，本批仅覆盖 9 个（约 3%）；
  `open_issues` 要求的 72 个 common 纯逻辑文件仍有大部分没有等价 lib 实现或未移植；
  33 个 browser/DOM NEEDS_HARNESS 与 114 快照仍无 harness。
- 反向证据：本批发现 1 处 lib 行为偏差（`_getInverseEditRanges`，会让 7 个上游
  用例失败）和 1 处 documented deviation（tokenization 失效粒度），说明当前实现
  **不能**宣称通过上游 common 行为验收。
- 建议状态：**PARTIAL**（保留 `UNVERIFIED` 也可，但不能升 VERIFIED）；先修
  `_getInverseEditRanges`，再继续扩移植面。

建议的 manifest 文案（供 lead 写入 `PORTING_MONACO_MANIFEST.json`，本任务不改 manifest）：

```json
"status": "PARTIAL",
"status_basis": "上游 common/core、common/model、common/services 的 9 个 DIRECT 上游测试文件已逐文件移植为 49 个上游派生用例（test/monaco/common/，67 passing / 11 documented skips）；防漂移测试校验 corpus/commit/文件存在/上游 suite。仍缺 300 个 DIRECT 文件与 NEEDS_HARNESS harness，且发现 lib _getInverseEditRanges 偏差导致 7 个上游用例失败，故不高于 PARTIAL。",
"tests": {
  "existing": [],
  "upstream_derived": [
    "test/monaco/common/line_range_upstream_test.dart",
    "test/monaco/common/cursor_columns_upstream_test.dart",
    "test/monaco/common/character_classifier_upstream_test.dart",
    "test/monaco/common/model_edit_operation_upstream_test.dart",
    "test/monaco/common/editable_text_model_flags_upstream_test.dart",
    "test/monaco/common/model_modes_upstream_test.dart",
    "test/monaco/common/lines_text_buffer_builder_upstream_test.dart",
    "test/monaco/common/text_change_upstream_test.dart",
    "test/monaco/common/unicode_text_model_highlighter_upstream_test.dart",
    "test/monaco/common/common_upstream_drift_test.dart",
    "test/monaco/audit_core/core21_test_corpus_test.dart",
    "test/monaco/audit_core/audit_core_summary_test.dart"
  ],
  "result": "PARTIAL_EVIDENCE: 9 upstream test files ported to 56 upstream-derived cases in test/monaco/common (67 passing / 11 documented skips); the previously found lib deviation (_getInverseEditRanges) was fixed in wave20; drift guard checks corpus/commit/file existence/upstream suites"
},
"evidence": [
  "test/monaco/common/UPSTREAM_MAPPING.json",
  "test/monaco/common/README.md",
  "test/monaco/audit_core/CORE21_TEST_CORPUS.json"
],
"open_issues": [
  "继续移植其余 DIRECT 上游测试并为 NEEDS_HARNESS 建 harness",
  "继续移植剩余 DIRECT 文件（prioritize common/model、common/core、common/viewLayout、common/viewModel）",
  "为 33 个 browser/DOM 上游测试建 Flutter widget/AX harness",
  "为 114 快照 + 5 GPU + 22 helper 决定处理方式（用户确认）",
  "修正 CORE-21 file_index 计数（267→485）并把 diff fixtures 链接到 MON-CORE-10"
]
```
