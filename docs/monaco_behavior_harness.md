# Monaco 行为参考测试管线（Upstream → Flutter）

> 版本：首版（WP0-B，2026-12-17）
> 上游基线：Monaco Editor `0.57.0` @ `85549d055d7`；VS Code @ `bfbf12b35b9`
> 相关计划：[`MONACO_GAP_CLOSURE_PLAN.md`](../MONACO_GAP_CLOSURE_PLAN.md) §4.2 WP0、§17 测试与证据规范
> 本文件只描述测试基建，不修改任何条目的 manifest 状态。

## 1. 目的

此前 `test/monaco` 的测试预期多来自当前 Dart 实现，无法证明与 Upstream 行为等价。本管线固定一条单向链路：

```
scenario 输入（test/monaco/behavior/scenarios/*.json）
        │
        ▼  node tool/monaco_behavior/capture_behavior.mjs
Monaco 0.57（headless Chromium 中的真实编辑器 / find controller）
        │
        ▼  canonical JSON 预期（test/monaco/behavior/reference/*.json，入库）
Flutter 测试（test/monaco/behavior/*_test.dart）
        │  只调用 Dart 公开 API，断言用户可见结果
        ▼
与 Upstream 预期逐项比较（匹配范围/文本、选区、文档文本、替换计数）
```

设计约束：

- **预期只能由 Upstream 生成**；reference JSON 是生成物，禁止手改。
- **Flutter 侧只走公开 API**，不比较 JS API 形状、类名、方法签名或事件载荷。
- **不弱化断言**：暴露真实差距时保留完整断言，在 `known_gaps.json` 登记并默认 skip（附 TODO）；用环境变量可让同一断言原样运行并失败。
- 首版垂直切片为 **find / replace（`MON-F-18`、`MON-CORE-03`）**：38 个场景，其中 30 个当前与 Upstream 等价通过，8 个暴露真实差距（见 §9）。

## 2. 目录与职责

| 路径 | 职责 | 入库 |
|---|---|---|
| `tool/monaco_behavior/README.md` | 采集器入口与快速命令（详细说明指向本文件） | 同上 |
| `tool/monaco_behavior/runs/2026-12-17-wp0b-find.log` | 本机验证命令的原始输出（`--check`、默认测试、差距测试、analyze） | 同上 |
| `tool/monaco_behavior/capture_behavior.mjs` | 生成器：读取 scenarios，构建上游页面，驱动真实 Monaco，写 reference；`--check` 做漂移检查 | `tool/` 当前被 `.gitignore` 忽略，需 `git add -f` |
| `tool/monaco_behavior/families/find.mjs` | find 家族的页面内采集函数（把 `FindController` 的操作序列转成 canonical 结果） | 同上 |
| `test/monaco/behavior/scenarios/find.json` | find 场景输入规范（audit 条目、上游来源、38 个场景） | 是 |
| `test/monaco/behavior/reference/find.json` | 由 Upstream 生成的 canonical 预期（含输入回显与上游版本信息） | 是 |
| `test/monaco/behavior/known_gaps.json` | 已确认差距的机器可读登记（TODO、上游依据、Flutter 位置、观测差异） | 是 |
| `test/monaco/behavior/behavior_reference.dart` | 参考/场景/差距 JSON 的加载与类型化模型；不含任何预期值 | 是 |
| `test/monaco/behavior/find_behavior_test.dart` | Flutter 对照测试：公开 API 驱动 + 断言；完整性/一致性/差距登记校验 | 是 |
| `docs/monaco_behavior_harness.md` | 本文件 | 是 |

> `tool/` 在本仓库整体未纳入 git（与现有 `tool/monaco_reference/` 一致）。Dart 测试只依赖已入库的 `test/monaco/behavior/reference/find.json`，因此在没有 Upstream 检出和浏览器的环境里仍可运行；只有重新采集/`--check` 需要 `tool/` 与本地 Monaco 检出。若要把生成器一并提交，使用 `git add -f tool/monaco_behavior`。

## 3. 依赖

采集（重新生成 reference 或 `--check`）需要：

- Node.js（本机验证：`v26.11.1`；ESM + `node:child_process`/`node:fs` 即可）；
- 本地 Monaco 检出 `~/Documents/Code/Html/monaco-editor` @ `85549d055d7`，其 `node_modules` 含：
  - `monaco-editor-core`（随 Monaco 0.57.0 打包的 ESM 构建，本机版本 `0.56.0-dev-20260625`，采集结果中记录为 `monacoCoreVersion`）；
  - `esbuild`（本机 `0.25.9`，用于把 ESM 打成页面 bundle）；
  - `playwright`（本机 `1.56.1`，用于 headless Chromium）；
- 本地 VS Code 检出 `~/Documents/Code/Html/vscode` @ `bfbf12b35b9`（本管线用于 commit 固定校验；find 家族不读取其文件）；
- 可由 Playwright 启动的 Chrome/Chromium（优先 `channel: 'chrome'`，失败则回退 Playwright 自带 Chromium；可用 `MONACO_BEHAVIOR_CHANNEL` 指定）。

可用 `MONACO_HOME`、`VSCODE_HOME` 覆盖检出路径。**不做任何新的 npm/pip/pub 安装**：完全复用 Monaco 检出已有的 `esbuild`/`playwright`，与 `tool/monaco_reference/capture.mjs` 的构建方式一致（esbuild 打包 `monaco-editor-core/esm/vs/editor/editor.main.js`、生成 worker 与 CSS，本地 HTTP 服务 + Playwright 页面）。

运行 Flutter 测试需要：Flutter SDK（本机 `3.47.7` / Dart 3，`flutter test`）与仓库现有依赖；无需 Node、Chrome 或 Upstream 检出。

版本固定：采集脚本校验 `monacoVersion=0.57.0`、`monacoCommit=85549d055d7`、`vscodeCommit=bfbf12b35b9`，不一致时直接退出并提示；仅当明确要迁移基线时用 `MONACO_BEHAVIOR_ALLOW_UNPINNED=1`（此时会把不匹配项写入 reference 的 `upstream.pinMismatch`）。

## 4. 运行命令

```sh
# 1) 重新采集全部家族（写 test/monaco/behavior/reference/*.json）
node tool/monaco_behavior/capture_behavior.mjs

# 只采集 find；或只做漂移检查（不写文件，reference 过期时退出码非 0）
node tool/monaco_behavior/capture_behavior.mjs --family find
node tool/monaco_behavior/capture_behavior.mjs --check

# 2) 运行 Flutter 对照测试（默认：已知差距 skip，其余必须通过）
flutter test test/monaco/behavior

# 3) 让已知差距原样运行（预期失败，用于确认差距仍然存在）
MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior --reporter expanded

# 4) 静态检查
flutter analyze test/monaco/behavior
```

本机验证结果（2026-12-17）：

| 命令 | 结果 |
|---|---|
| `node tool/monaco_behavior/capture_behavior.mjs` | `Captured 38 'find' scenarios (Monaco 0.57.0 @ 85549d055d7, VS Code bfbf12b35b9)` |
| `node tool/monaco_behavior/capture_behavior.mjs --check` | `matches upstream capture (38 scenarios)`，退出码 0 |
| `flutter test test/monaco/behavior` | 34 passed，8 skipped（已知差距） |
| `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior --reporter compact` | 34 passed，8 failed（恰为 `known_gaps.json` 的 8 条） |
| `flutter analyze test/monaco/behavior` | No issues found |

本机原始输出保存在 `tool/monaco_behavior/runs/2026-12-17-wp0b-find.log`（`tool/` 未入库，供本地复核）。

`--check` 会比较除 `generatedAt` 与 `upstream.{browser,node,playwright}` 之外的全部内容（包括上游 commit、输入回显与预期结果），因此可以放进有 Upstream 检出 + Chrome 的 CI 任务里做 reference 防漂移检查。

## 5. 场景 JSON 格式

文件：`test/monaco/behavior/scenarios/<family>.json`

```json
{
  "schema": "monaco-behavior-scenarios/v1",
  "family": "find",
  "title": "Find and replace behavior (FindController / FindOptions)",
  "auditEntries": ["MON-F-18", "MON-CORE-03"],
  "upstreamSources": { "vscode": ["..."], "monaco": ["..."] },
  "notes": ["..."],
  "scenarios": [
    {
      "id": "matches.plain.case-insensitive",
      "description": "Plain search is case-insensitive by default; ...",
      "text": "foo Foo foo\nfoo",
      "options": {
        "searchString": "foo",
        "matchCase": false,
        "wholeWord": false,
        "isRegex": false,
        "replaceString": "",
        "loop": true
      },
      "selection": { "startLineNumber": 1, "startColumn": 1, "endLineNumber": 1, "endColumn": 1 },
      "scope": null,
      "steps": [],
      "matchDetail": "all"
    }
  ]
}
```

字段（全部显式写出，不依赖隐含默认值，保证生成器与 Dart 测试对同一文档的解释一致）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 全局唯一、描述性的稳定 id；测试名即 id；建议 `<组>.<行为>` |
| `description` | string | 一句话行为描述；同时回显进 reference，供审计复核 |
| `text` | string | 初始文档文本；含 `\r\n` 时上游与 Dart 都会识别为 CRLF 文档 |
| `options.searchString` | string | 查找串，非空（空串不属于本首版场景） |
| `options.matchCase` / `wholeWord` / `isRegex` | bool | 对应 `FindOptions.matchCase` / `wholeWord` / `regex` |
| `options.replaceString` | string | 替换串（可为空） |
| `options.loop` | bool | 对应 `FindController(loop:)` 与上游 `find.loop` |
| `selection` | range | 查找开始前的初始选区（折叠光标即起止相同） |
| `scope` | range \| null | find-in-selection 范围；`null` 表示全文档 |
| `steps` | string[] | 依次执行的 `findNext` / `findPrevious` / `replace` / `replaceAll`；可为空 |
| `matchDetail` | `"all"` \| `"count"` | `all` 采集完整匹配列表；`count` 只采集匹配数（用于 2 万级匹配场景避免 reference 膨胀） |

range 统一为 `{startLineNumber, startColumn, endLineNumber, endColumn}`，行列均为 1 基、列为 UTF-16 code unit（与 Monaco `Range`、Dart `Range` 相同，不做换算）。

`steps` 语义与采集内容：

| op | 上游驱动 | 采集结果（每一步） |
|---|---|---|
| `findNext` | `FindController.moveToNextMatch()` | `selection`、`matchCount` |
| `findPrevious` | `FindController.moveToPrevMatch()` | `selection`、`matchCount` |
| `replace` | `FindController.replace()`（场景先在 `findNext` 选中匹配） | `text`、`selection`、`matchCount` |
| `replaceAll` | `FindController.replaceAll()` | `text`、`selection`、`matchCount`、`replaceCount`（上游实际执行的替换次数） |

场景级预期：

- `matchCount`：搜索/作用域生效后的匹配总数；
- `matches`：按文档顺序的 `{range 字段, text}` 列表（仅 `matchDetail: "all"`）；
- `steps`：与 `steps` 一一对应的上述结果。

## 6. 参考 JSON 格式与来源

文件：`test/monaco/behavior/reference/<family>.json`（生成物，不手改）

```json
{
  "schema": "monaco-behavior-reference/v1",
  "family": "find",
  "generatedAt": "2026-12-17T...",
  "generator": "tool/monaco_behavior/capture_behavior.mjs",
  "upstream": {
    "monacoVersion": "0.57.0",
    "monacoCoreVersion": "0.56.0-dev-20260625",
    "monacoCommit": "85549d055d7",
    "vscodeCommit": "bfbf12b35b9",
    "platform": "mac",
    "browser": "158.0.8127.37",
    "node": "v26.11.1",
    "playwright": "1.56.1"
  },
  "scenarios": {
    "matches.plain.case-insensitive": {
      "description": "...",
      "input": { "text": "...", "options": {}, "scope": null, "selection": {}, "steps": [], "matchDetail": "all" },
      "expected": { "matchCount": 4, "matches": [], "steps": [] }
    }
  }
}
```

`input` 是场景输入的回显。完整性测试会逐字段比较 `input` 与 `scenarios/find.json` 中规范化后的输入：若有人改了 scenario 却忘了重新采集，测试会失败（`reference input differs from the scenario file`），从而避免“测的是旧输入”。

上游采集如何得到这些值（`families/find.mjs`）：

1. `monaco.editor.createModel(text, 'plaintext')` + `monaco.editor.create(...)`（`automaticLayout: false`）；
2. `editor.setSelection(...)` 设初始选区；
3. `const find = editor.getContribution('editor.contrib.findController')`，调用 `find.start(opts, { searchString, isRegex, matchCase, wholeWord, replaceString, loop, searchScope })`——`searchScope` 走与查找控件相同的状态字段，由上游 `FindModelBoundToEditorModel.research()` 处理；
4. 匹配列表来自上游查找模型实际创建的 decorations（`_decorations.getCount()` / `getDecorationRangeAt(i)`），匹配文本用 `model.getValueInRange(range)`；
5. 步骤依次调用上游 `moveToNextMatch()` / `moveToPrevMatch()` / `replace()` / `replaceAll()`，每步读取 `editor.getSelection()`、`model.getValue()` 与 `getState().matchesCount`；
6. `replaceAll` 的 `replaceCount` 用上游同一套 `_findMatches(..., limit = MAX_SAFE_SMALL_INTEGER)` 计算，即上游实际替换数量（超过 `MATCHES_LIMIT` 时 `_largeReplaceAll` 仍替换全部）；`replaceAll` 后的 `selection` 是上游 `ReplaceAllCommand` 的 tracked selection。

页面固定：1000×700 视口、DPR 1、强制 macOS User-Agent（与 `tool/monaco_reference/capture.mjs` 一致，保证与平台相关的默认值稳定）；`upstream.platform` 记为 `mac`。

## 7. Flutter 对照层

`test/monaco/behavior/find_behavior_test.dart` 对每个 scenario 只使用公开 API（`package:semi_design_flutter/monaco_editor.dart`）：

| 场景字段/预期 | Dart 公开 API |
|---|---|
| `text` | `MonacoEditorController(text: ...)` |
| `selection` | `editor.setSelections([Selection(...)])`（在构造 `FindController` 之前） |
| `options.searchString/matchCase/wholeWord/isRegex/replaceString` | `FindOptions(searchString:, matchCase:, wholeWord:, regex:, replaceString:)` |
| `options.loop` | `FindController(loop:)` |
| `scope` | `find.setSearchScope(Range(...))` |
| `steps: findNext/findPrevious/replace/replaceAll` | `find.findNext()` / `find.findPrevious()` / `find.replace()` / `find.replaceAll()` |
| `expected.matchCount` / `expected.matches` | `find.matchCount`；`find.matches` + `editor.model.getValueInRange(match.range)` |
| `expected.steps[*].selection` | `editor.primarySelection`（范围化后比较 1 基行列） |
| `expected.steps[*].text` | `editor.value` |
| `expected.steps[*].replaceCount` | `find.replaceAll()` 的返回值 |
| `expected.steps[*].matchCount` | 步骤后的 `find.matchCount` |

约束：

- 不触碰 `lib/` 私有实现，不比较 JS API 名称/返回形状（例如不比较上游 `moveToNextMatch()` 的布尔返回）；
- 匹配范围与选区按 1 基行列直接比较（两端同为 UTF-16 列口径）；
- 每个 scenario 生成一个 `test(id)`；新增场景自动成为新测试；
- `known_gaps.json` 中的场景默认 `skip`，skip 原因带上 `TODO(...)` 与 Flutter 位置；`MONACO_BEHAVIOR_RUN_GAPS=1` 时跳过被取消，断言原样执行。

完整性测试（不依赖 `known_gaps`）：

1. reference 固定上游基线：`monacoVersion=0.57.0`、`monacoCommit=85549d055d7`、`vscodeCommit=bfbf12b35b9`、`platform=mac`；
2. scenario 文件与 reference 的 id、description、input 完全一致（防 stale capture）；
3. 每个 known gap 都指向真实 scenario，且 `todo`/`upstream`/`flutter`/`observed` 非空；
4. 覆盖守卫：至少一个纯匹配场景、一个 `count` 场景、四种 step op 均被覆盖、场景数 ≥ 20。

## 8. 首版覆盖：find / replace

- 审计条目：`MON-F-18`（find）、`MON-CORE-03`（ITextModel 查找能力）
- 上游源码依据（记录在 `scenarios/find.json` 的 `upstreamSources`）：
  - `src/vs/editor/contrib/find/browser/findController.ts`
  - `src/vs/editor/contrib/find/browser/findModel.ts`
  - `src/vs/editor/contrib/find/browser/findState.ts`
  - `src/vs/editor/contrib/find/browser/findDecorations.ts`
  - `src/vs/editor/contrib/find/browser/replaceAllCommand.ts`
  - `src/vs/editor/contrib/find/browser/replacePattern.ts`
  - `src/vs/editor/common/model/textModelSearch.ts`
  - `src/vs/editor/common/core/wordHelper.ts`
  - Monaco：`src/features/find/register.js`

场景分布（38 个）：

| 组 | 数量 | 覆盖行为 |
|---|---:|---|
| matches | 19 | 大小写敏感/不敏感、无匹配、相邻匹配、默认词分隔符与连字符、正则（数字、捕获、多行、非法正则、行首 `^`、非重叠）、Unicode 代理对列偏移、CRLF 普通/多行、单行作用域、多行作用域展开（2 条差距）、匹配上限（1 条差距） |
| navigation | 9 | 从光标/匹配中间/文档首尾的 next/prev、环绕、起始位置在匹配上、整段匹配被选中时的 next（1 条差距）与 prev、`loop=false`、无匹配时选区不变 |
| replacement | 10 | `replaceAll` 静态/空替换/捕获组/多行/正则转义（差距）/大小写算子（差距）/选区跟踪（2 条差距）；单次 `replace` 静态与正则捕获组 |

结果：30 个场景通过；8 个场景如实暴露差距并按 `known_gaps.json` skip。当 `MONACO_BEHAVIOR_RUN_GAPS=1` 时，这 8 个场景全部失败，失败信息与差距登记一致（见 §9）。

## 9. 已知差距（8 条，均为 `MON-F-18`）

机器可读版本在 `test/monaco/behavior/known_gaps.json`；本表为摘要。

| # | 场景 | Upstream 行为 / 来源 | Flutter 现状 / 位置 | 观测（期望 vs 实际） |
|---|---|---|---|---|
| 1 | `matches.scope.multiline-expands` | `findModel.ts` `research()`：多行 find scope 扩展为 `[startLine,1]..[endLine,getLineMaxColumn(endLine)]` | `find_controller.dart` `_refresh()` 把 `_searchScopes` 原样传给 `TextModelSearch.findMatches` | scope `1:5-2:6`：期望 3 个匹配（1:1、1:9、2:5）；实际 1 个（1:9） |
| 2 | `matches.scope.multiline-end-column-1` | 同上，且 `endColumn===1` 时 `endLine-1` 再取行末 | 同上 | scope `1:5-2:1`：期望 2 个（1:1、1:9）；实际 1 个（1:9） |
| 3 | `matches.limit.matches-limit` | `findModel.ts` `MATCHES_LIMIT = 19999` | `find_controller.dart` `_matchLimit = 20000` | 20001 个 `a`：期望 19999；实际 20000 |
| 4 | `nav.selection-on-match.next` | `findModel.ts` `moveToNextMatch()` 从选区 end 开始；`research()` 从选区推导当前匹配位置 | `find_controller.dart` `findNext()` 在 `_currentIndex==-1` 时从选区 start 找第一个 `start >= caret` 的匹配 | 选区 `1:1-1:4`：期望 `1:9-1:12`；实际重新选中 `1:1-1:4` |
| 5 | `replaceAll.regex.escapes` | `replacePattern.ts` `parseReplaceString()`：正则替换中 `\\`→`\`、`\n`→LF、`\t`→TAB | `find_controller.dart` `_expandReplacement()` 只展开 `$$/$&/$0/$n`，反斜杠转义原样保留 | 期望 `a<LF>b<TAB>\c ...`；实际 `a\nb\t\\c ...` 字面量 |
| 6 | `replaceAll.regex.case-ops` | `replacePattern.ts`：`\u/\U/\l/\L` 作用于捕获引用 | `_expandReplacement()` 无大小写算子 | 期望 `FOO bar FOO`；实际 `\Ufoo bar \Ufoo` |
| 7 | `replaceAll.selection-range-preserved` | `replaceAllCommand.ts`：`trackSelection` 跟踪原选区穿过全部编辑 | `find_controller.dart` `replaceAll()` 把光标固定到 `firstReplacementEnd`，折叠原选区 | 选区 `1:6-1:7` 在 `foo→longer` 后：期望 `1:9-1:10`；实际 `1:9-1:9` |
| 8 | `replaceAll.selection-caret-tracked` | 同上：折叠光标随其前方替换位移 | 同上 | 光标 `1:5` 在 `foo→X` 后：期望 `1:3`；实际 `1:2` |

影响与处理：

- 1–4 影响查找结果/导航（多行 find-in-selection 漏匹配、匹配上限差 1、已有整词选区时“下一个”原地不动）；
- 5–6 影响正则替换的替换串语法（缺少转义与大小写算子）；
- 7–8 影响 replace-all 后的光标/选区位置；
- 本轮 WP0-B 不修改 `lib/`，因此未修复；断言保持原样，仅通过 `known_gaps.json` 默认 skip 并在 skip 原因中标注 TODO。**这些差距需要实现方在 `MON-F-18` 中逐条修复**（修复后删除对应 gap 条目即可自动纳入默认通过集）。
- 不是“降低标准”：`MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior` 会执行同一批断言并失败 8 条，可作为差距仍存在的证据。

## 10. 如何新增场景

1. 在 `test/monaco/behavior/scenarios/<family>.json` 的 `scenarios` 追加一个对象，显式填写 `id`、`description`、`text`、完整 `options`、`selection`、`scope`、`steps`、`matchDetail`。
   - `description` 写清“上游应表现出什么行为”，必要时在 `upstreamSources` 增加文件；
   - 优先一个场景只验证一类行为；暴露差距的场景不要删减断言。
2. 运行 `node tool/monaco_behavior/capture_behavior.mjs --family find` 重新生成 reference。
3. 运行 `flutter test test/monaco/behavior`：
   - 通过：完成；
   - 失败：先核对 Upstream 预期是否正是场景想验证的行为（对照上游源码/上游测试）；确认是 Flutter 真实差距后，在 `known_gaps.json` 增加条目（`todo`、`upstream`、`flutter`、`observed` 均必填），**不要**改 reference 或删断言，并如实报告。
4. 运行 `node tool/monaco_behavior/capture_behavior.mjs --check` 和 `flutter analyze test/monaco/behavior`。
5. 如需验证差距仍存在：`MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior --reporter expanded`。

场景校验（采集脚本执行，报错会指出字段与 scenario id）：未知字段、缺字段、空 `searchString`、非法 range、未知 op、重复 id 都会被拒绝。

## 11. 如何新增行为家族

以新增 `diff` 或 `keybinding` 为例：

1. 新建 `tool/monaco_behavior/families/<family>.mjs`，导出：

   ```js
   export const family = {
     name: '<family>',
     scenarioFile: '<family>.json',   // test/monaco/behavior/scenarios/
     referenceFile: '<family>.json',  // test/monaco/behavior/reference/
     run: async (input) => { /* 在浏览器页面内运行；只依赖 globalThis.__BEHAVIOR__ 与 input */ },
   };
   ```

   `run` 会被 Playwright 序列化进页面执行，必须自包含（不能引用模块作用域变量/导入）；当前页面入口暴露 `globalThis.__BEHAVIOR__ = { monaco }`。若家族需要额外上游模块或内核 API，在 `capture_behavior.mjs` 的 `buildPage()` 入口中一并导出。
2. 新建 `test/monaco/behavior/scenarios/<family>.json`（schema 同上，`family` 填 `<family>`）。采集脚本的通用校验会检查场景结构，但 `steps` 的 op 集合目前按 find 定义；新家族若需不同 op 语义，应把校验与 `run` 一起扩展。
3. 运行 `node tool/monaco_behavior/capture_behavior.mjs --family <family>` 生成 `test/monaco/behavior/reference/<family>.json`；不带 `--family` 会采集所有家族。
4. 新建 `test/monaco/behavior/<family>_behavior_test.dart`，复用 `behavior_reference.dart` 的加载器；`known_gaps.json` 为跨家族共享（按 scenario id 区分）。
5. 更新本文件 §8–§9 的覆盖与差距说明。

说明：`capture_behavior.mjs` 的通用部分（固定校验、场景校验、输入回显、`--check`、页面构建、浏览器、输出路径）与家族无关；首版只有 `find` 一个家族，家族级 `op` 白名单目前也集中在脚本顶部，等第二个家族落地时再抽象成家族自描述校验。

## 12. 限制与未覆盖

- **范围**：首版只覆盖 find 控制器的核心行为（匹配、导航、替换、replace-all、find scope、loop）。尚未覆盖：
  - 查找/替换 UI 的布局、焦点、键盘、历史、`find.*` 子选项、`replaceAll` 超过 19999 匹配时的文本结果、`preserveCase` 替换、多光标/多选区下的查找替换、find-in-selection 的 `autoFindInSelection` 交互、查找浮层的几何/主题；
  - 其它家族（diff、keybinding、options、tokenization、hover/suggest 等 UI 行为）尚无场景；它们需要各自的 `families/*.mjs` 与 Dart 测试。
- **上游版本**：`monaco-editor` 0.57.0 实际使用其 `node_modules/monaco-editor-core` ESM 构建（`0.56.0-dev-20260625`）；reference 同时记录 `monacoVersion` 与 `monacoCoreVersion`，`--check` 固定校验前者与两个 git commit。
- **平台**：页面强制 macOS UA，`upstream.platform=mac`；Windows/Linux 的 find 行为（默认 `wordSeparators` 相同）未单独采集。`wordSeparators` 采用上游默认值，场景未传自定义分隔符。
- **浏览器**：`upstream.browser/node/playwright` 为环境信息，`--check` 忽略这些易变字段；不同 Chrome 版本理论上可能带来上游渲染差异，但 find 逻辑结果应稳定。
- **已知差距的 skip**：默认测试绿但含 8 个 skip；这不是“已通过”。`WP0` 的退出标准要求管线能对一个已确认缺口产出失败测试——`MONACO_BEHAVIOR_RUN_GAPS=1` 即提供该失败证据；修复后应移除 `known_gaps.json` 条目。
- **上游采集依赖本地检出与 Chrome**：没有这些环境时只能运行已入库的 reference 对照测试，不能重新采集或 `--check`。
- **非目标**：不比较 JS API 形状（命名空间、导出数量、方法签名、事件载荷），不替代 widget/golden/桌面设备测试，不修改 manifest；条目状态与 `tests.upstream_derived` 回填仍由 manifest 维护者按本文件结果处理。
- **`tool/` 未入库**：如前述，需要 `git add -f tool/monaco_behavior` 才能让生成器随仓库分发；否则只能使用已生成的 reference。

## 13. 与 WP0 退出标准的关系

- 已满足：参考管线可运行；对已确认等价行为产出通过测试（30 个 find 场景）；对已确认缺口产出失败测试/失败证据（8 个 gap 场景，`MONACO_BEHAVIOR_RUN_GAPS=1` 下全部失败）；测试预期全部由 Upstream 运行时生成，不依赖当前 Dart 实现；文档化了依赖、命令、格式、扩展方式与限制。
- 本轮未做（超出 WP0-B 写范围）：`PORTING_MONACO_MANIFEST.json` 的 `tests.upstream_derived`/证据回填、审计脚本更新、84 条条目的来源→场景总表；建议后续把 `test/monaco/behavior/find_behavior_test.dart` 与 `known_gaps.json` 关联到 `MON-F-18`/`MON-CORE-03`，并在修复 8 条差距后删除对应 gap 条目。
