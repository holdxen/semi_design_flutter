# Monaco Editor for Flutter — 源码对照与实施计划 v4

> **已被取代（2026-12-16）：** 本计划的“1:1 API/渲染移植”路线与“已完成”口径不再作为当前验收依据。
> 当前范围、审计状态与补齐顺序以根目录 `MONACO_GAP_CLOSURE_PLAN.md` 和
> `PORTING_MONACO_MANIFEST.json` 为准；用户已确认不要求与 JS API 形状兼容。

> 基线：**VS Code 1.148.0 @ `bfbf12b35b9`**（`$HOME/Documents/Code/Html/vscode`）和
> **monaco-editor 0.57.0 @ `85549d05`**（`$HOME/Documents/Code/Html/monaco-editor`）。
> 本文取代 `monaco_editor_计划_v3.md` 和 `code_editor_方案_v2.md` 的路线部分：v2 的诊断仍然成立
> （不搬 DOM、不做双轨、不做 1:1 移植），v3 的范围过小，本文按实际源码体量重新拆解。
> 计划以**一名全职工程师**为估算单位，不含设计、产品等待时间。

> **当前执行状态（2026-12-16 收尾稿快照；非当前计数）**：M0–M9 基础能力完成；M10 基础渲染与 inline 交互完成；M11 基础交付完成。
> 自动化测试 **995 passed / 118 skipped（2026-12-16 快照）**，`flutter analyze` 0 errors / 0 warnings，`tool/monaco_ci.sh`（test/analyze/benchmark/example analyze）通过；
> 当前验证（2026-12-27，wave161 后）：`flutter test test/monaco` **23076 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave161.log`），选项注册表 **190 spec = 88/19/83**（180 editor 82/17/81 + 7 model 4/1/2 + 2 standalone 1/1/0 + 1 config-schema 1/0/0），独立审计 86 条 = 29 VERIFIED / 54 PARTIAL / 1 APPROXIMATE / 2 NOT_APPLICABLE；见 `docs/monaco_parity/status.md` 与 `docs/porting_audit/monaco_summary.md`。
> 100k 行单行编辑的 ViewModel 更新由 47.09ms 降到约 0.15ms（identity 路径）。明细见
> `docs/monaco_editor_baseline.md`、`docs/monaco_parity/status.md` 与 `docs/monaco_editor_release_checklist.md`。
>
> **M1 范围决策（2026-12-16）**：M1 的增量 ViewModel 先覆盖 identity 路径（无折叠、无折行、单 change）；
> 折叠/折行/多 change 的增量投影与可变行高 ViewLayout 推迟到 M6（与 view parts 一起做），避免阻塞
> M2 输入桥。公开命令/快捷键注册扩展点按 API 文档约定在 M3 冻结。
>
> **里程碑状态（2026-12-16 收尾稿）**：
> - **M0–M9**：基础能力完成（各 provider 服务与主要 UI；细节见 `docs/monaco_parity/status.md` 未勾选项）。
> - **M10**：SemanticTokens（文本前景/彩色下划线）、InlayHint、CodeLens、DocumentLink、DocumentColor、InlineCompletion 的服务与基础渲染/交互接入；inline completion 支持 Tab、Ctrl/Cmd+Right 部分接受、输入消费 ghost 前缀。
> - **M11**：`MonacoEditorController.registerCommand`、`SemiCodeEditor.extraKeybindings`、`Monaco` standalone facade、公开 API smoke 测试、语言服务与可编辑 diff 示例、README/API 文档、`tool/monaco_ci.sh`、benchmark 阈值、CHANGELOG；`EditableDiffEditor` 支持双 controller、实时 diff、变更行着色、hunk 导航/采用左/右侧/全部采用/行内采用、折叠式隐藏未变更区域。
>
> 仍待做（不阻塞当前基础版本）：`EditableDiffEditor` 编辑模式 spacer 行（已有只读对齐预览）、真实 macOS/Web IME 手测、view zone/block decoration、
> 部分高级渲染（snippet mirror/transform、semantic tokens 增量/修饰符）与 LSP adapter。
>
### M0 — 对拍、基准与决策（1 周）

- **WP0.1 对拍清单**：新增 `tool/monaco_parity/` 脚本，从本地 VS Code 源码提取并生成
  `docs/monaco_parity/`：180 个 option key、126 个命令 ID（含 102 个已注册编辑器 action）、
  60 个 contrib 模块、25 个 viewPart、27 类 provider 注册接口、默认快捷键表。生成结果入库，
  CI 不需要本地源码。
- **WP0.2 性能基准**：10k/100k/1M 行文档的打开、滚动、分词、查找、首帧；预留输入延迟基准入口。
  统计 `lib/src/monaco` 与上游模块的覆盖率看板（按功能项，不按行数）。基线写入 `docs/monaco_editor_baseline.md`；
  阈值在 M0 实测后锁定，后续 CI 防回退。
- **WP0.3 IME 可行性 spike**：在 example 写最小 `TextInputClient` 试验页，验证 macOS 与 Web 的
  拼音组合、候选、提交/取消、选区和硬件键盘事件；记录各平台差异，决定是否需要平台插件或降级路径。
- **WP0.4 API 规格**：写 `docs/monaco_editor_api.md`：`MonacoEditorController` / `SemiCodeEditor` /
  `SemiCodeView`、模型所有权、dispose、受控/非受控、事件、命令与扩展点、导出策略；评审后冻结。
- **WP0.5 测试基础设施**：可实现假 IME/假文本输入连接的 Widget 测试工具、记录画布/金图基础设施、
  平台修饰键矩阵 helper。
- **验收**：对拍清单可重现；基准可一键跑；spike 结论明确；API 文档评审通过。

### M1 — 编辑内核骨架与增量视图（3 周）

- **WP1.1 CursorCollection**：参照 `common/cursor/cursorCollection.ts`、`cursor.ts`，实现多光标开集、
  主光标、方向、列记忆、规范化、重叠合并、读选区；先做单测，不接 UI。
- **WP1.2 命令与快捷键基础设施**：命令注册表、ID 常量、`EditorCommand`、参数与返回值、
  context key 服务、快捷键解析（含 when 表达式）、平台默认键位；首批接入现有导航键与全选/复制粘贴
  占位命令。
- **WP1.3 EditorController**：模型/光标/选项/命令/焦点/滚动通知的唯一状态入口；一次性编辑事务；
  `executeCommand`；控制器级事件；`dispose` 语义。纯 Dart，可无 Widget 测试。
- **WP1.4 模型编辑事务**：完善 `Document.pushEditOperations` 的编辑器契约——编辑来源、选区计算、
  撤销分组、版本号、装饰/折叠更新；**撤销/重做恢复选区**（现有只 restore text）。
- **WP1.5 增量 ViewModel / ViewLayout**：替换 eager 重建。实现行投影（折叠/折行）、`ViewModelLines`、
  行高前缀和（`LinesLayout`）、内容尺寸、滚动偏移、模型↔视图坐标转换；编辑只失效受影响区间。
  现有 `view_layout.dart`/`view_model.dart` 重构，保持只读路径行为。
- **WP1.6 Widget 接入**：`MonacoEditorView` 改由 controller 驱动，移除 `State` 内的光标/键位逻辑；
  现有层继续渲染，但通过事件失效。抽出内部 `EditorSurface`；`SemiCodeView` 变成只读 controller
  的薄外观，公开 API 不变。
- **源码参考**：`common/cursor/*`、`common/viewModel/*`、`common/viewLayout/*`、`browser/coreCommands.ts`、
  `common/viewModelEventDispatcher.ts`、`common/model/textModel.ts`。
- **验收**：现有 monaco 测试保持全绿；controller 单测覆盖光标/命令/撤销；100k 行按一次键不再全量重建
  （基准验证）；旧键位行为不回归。

### M2 — 输入、IME、剪贴板、基础编辑（3 周）

- **WP2.1 TextInputBridge**：`TextInputClient` 实现与连接生命周期（获得/失去焦点、关闭、错误）；
  `updateEditingValue` → 与模型镜像比较 → 生成编辑；`setEditingState`/选区同步；配置禁用自动更正/
  拼写建议；获取 caret rect 供候选框定位。
- **WP2.2 硬件键盘输入**：不经过 IME 的字符键入、死键、emoji、多键事件；与 TextInputBridge 去重，
  避免重复插入；命令键优先级。
- **WP2.3 IME 组合**：组合区间显示下划线；组合中不写入 undo（提交时合并）；组合刷新/取消/选区交互；
  平台差异（macOS、Web、Windows、Linux）在测试矩阵里逐项验证。
- **WP2.4 剪贴板**：copy/cut/paste、多选区、空选区整行复制语义、换行规范化、粘贴后光标；后续
  （M3）再做缩进保留。
- **WP2.5 基础编辑命令**：插入/替换选区、回车、退格/删除（字符/整行）、Tab、撤销/重做、全选；
  自动滚到光标、闪烁重置、只读模式；`overtype` 先留接口。
- **WP2.6 渲染与语义**：组合下划线、编辑后选择/光标同步、焦点态；最小 Semantics（文本内容与焦点）。
- **验收**：假 IME Widget 测试覆盖组合提交/取消/替换；真实 macOS 与 Web 手动矩阵通过；
  连续输入合并 undo；撤销恢复选区；剪贴板与只读模式正确；现有测试无回归。

### M3 — 语言配置与编辑行为（3 周）

- **WP3.1 LanguageConfiguration**：移植注释（行/块）、括号对、autoClosingPairs、surroundingPairs、
  缩进规则、onEnterRules、wordPattern；注册语言配置与默认配置；与 TextMate 语言注册对接。
- **WP3.2 缩进**：tabSize/insertSpaces、缩进/反缩进行、自动缩进（none/keep/brackets/advanced/full）、
  onEnterRules、粘贴保留缩进、trim trailing whitespace、insert final newline。
- **WP3.3 自动闭合**：括号/引号补全、跳过闭合符、成对删除、选中包裹、overtype、before whitespace 策略。
- **WP3.4 注释**：切换行注释、添加/移除行注释、块注释、空行处理。
- **WP3.5 行级命令**：插入行（上/下）、删除行、移动/复制行、合并行、转置、排序（升/降）、
  去重行、反转行、删除左侧/右侧、trim 行尾、大小写转换（upper/lower/title/snake/camel/pascal/kebab）、
  复制选区、删除重复行。
- **WP3.6 词级命令**：按词移动/选择/删除、按词部分（camelCase/snake_case）操作、分隔符配置。
- **WP3.7 光标操作**：上下移动/复制行、转置字符、拖动行（若 Monaco 对应行为需要）。
- **验收**：每种命令有行为测试；至少用 3 种语言配置（plaintext / dart / json）验证配置差异；
  快捷键与 Monaco 默认映射对照表逐项核对。

### M4 — 查找/替换、折叠、聚焦高亮（2.5 周）

- **WP4.1 Find 模型与语义**：查找选项（大小写、全词、正则、查找选区）、多行/零宽/捕获组、替换
  字符串；复用 `text_model_search.dart` 并补齐替换与选区范围；JS 正则语义用现有 `VscodeRegex`
  包装并测试边界。
- **WP4.2 查找栏 UI**：Monaco 风格覆盖式查找/替换控件、按钮、匹配计数、快捷键
  （Ctrl/Cmd+F、H、F3/Shift+F3、Alt+Enter 全选匹配、Esc）、从选区 seed、搜索历史（内存/存储服务）。
- **WP4.3 匹配高亮与导航**：全部匹配/当前匹配装饰、滚动到匹配、循环查找、概览标尺标记（若 M6 前
  没有概览标尺则先只做文本装饰）。
- **WP4.4 替换**：单个/全部、正则捕获组、替换后选区与 undo 分组、选区保持。
- **WP4.5 折叠**：折叠 provider（先缩进折叠，后接 TextMate/syntax 范围）、隐藏区域同步、gutter 折叠
  控件、折叠/展开/全部/按层级/递归折叠命令、折叠高亮、折叠区编辑边界、`unfoldOnClickAfterEndOfLine`。
- **WP4.6 其他高亮/导航**：括号匹配高亮与跳转、选中词高亮、goto line（Ctrl/Cmd+G）、
  不可见字符/Unicode 高亮可延后到 M6。
- **验收**：1 万命中查找无明显卡顿（基准）；正则与零宽用例；折叠区域内外编辑不越界；
  查找/折叠命令可通过命令 ID 调用。

### M5 — 多光标与选区智能（2 周）

- **WP5.1 多光标交互**：添加上/下光标、Alt/Ctrl+点击、列选择、选择下/上一个匹配、全选匹配、
  Ctrl/Cmd+D、添加选区到下一个查找匹配、光标撤销/重做、移除次级光标、拖动多光标。
- **WP5.2 多光标编辑语义**：每个光标生成编辑、重叠/相邻编辑合并规则、undo 合并、多选区剪贴板、
  选区规范化。
- **WP5.3 选区智能**：按括号/词/缩进扩展与收缩（smart select）、行选择、全选、扩展行选区；
  `selectionRangeProvider` 接口预留给 M10。
- **验收**：Monaco 多光标命令清单中的核心命令均有测试；多光标输入/删除/粘贴行为一致；
  单光标路径不回归。

### M6 — 视图与交互完备度（3 周）

- **WP6.1 选项体系**：集中 `EditorOptions`（约 50–60 个首批选项：字体/行高、tab、折行、光标、
  选区、行号、渲染空白、当前行、滚动条、滚动、鼠标滚轮、缩进、自动闭合、注释、多光标等），
  默认值/校验/语言覆盖；选项变更事件驱动重绘。
- **WP6.2 关键 ViewPart**：glyph margin、行装饰、行号模式（on/off/relative/interval/custom）、
  边距、overview ruler、rulers、whitespace、renderLineHighlight、scroll decoration、word wrap indicator、
  placeholder text、long lines、控制字符/Unicode 高亮、unusual line terminators、bracket match 指示。
- **WP6.3 扩展视图 API**：view zone、content widget、overlay widget、block decoration、注入文本、
  可变行高（按测量高度同步布局）；模型坐标到像素的 API 与滚动/可见性通知。
- **WP6.4 minimap + sticky scroll**：minimap 行/token 绘制、滑块、点击/拖动导航；sticky scroll 根据
  折叠/语法/缩进选择惰性行、浮层显示与交互。
- **WP6.5 输入周边**：右键菜单与动作菜单、拖放文本、拖入编辑器（先用纯文本，provider 延后）、
  中键行为、滚轮缩放、平滑滚动、字号缩放命令、automaticLayout。
- **WP6.6 可访问性基础**：Semantics 文本/命令/控件可被读屏发现；完整屏幕阅读器模式不在本轮。
- **验收**：金图/Widget 测试覆盖主要 view part；选项变更即时生效；10 万行滚动与编辑基准达标；
  minimap/sticky scroll 在 10 万行下可用。

### M7 — 语言平台基础 + 标记 + hover（3.5 周）

- **WP7.1 模型与基础服务**：`TextModelService`（URI/多模型/语言关联/创建释放/事件）、
  标记服务（owner、severity、tags、变更事件）、配置服务（语言/资源覆盖）、存储服务、通知服务、
  editor opener / link opener 接口；模型→标记装饰同步。
- **WP7.2 Provider 基础设施**：`LanguageFeatureRegistry`（选择器、注册/注销、优先级）、请求调度
  （去抖、取消令牌、版本校验、异常隔离、过期丢弃）、provider 接口类型定义；覆盖 27 类注册入口，
  未接入的可以先入表。
- **WP7.3 标记渲染**：波浪下划线/严重级别样式、行尾/概览标尺标记、标记 hover 文本、标记变更通知；
  与 hover/问题导航的接口。
- **WP7.4 Hover**：Provider 接口、Markdown 内容、异步加载态、多个 provider 合并、锚定浮层
  （优先实现不依赖 DOM 的定位：行/列 → 像素）、延迟/隐藏/滚动语义。
- **WP7.5 共享浮层/列表基础**：QuickInput/列表组件（用于 goto line 升级、symbols、命令面板）、
  锚定层、Markdown 渲染（代码块/内联代码/链接），供后续 suggest/hover/rename 共用。
- **验收**：provider 生命周期/取消/错误隔离有单测；hover 浮层在滚动、缩放、折行下定位正确；
  标记与模型编辑同步；goto line 用新 QuickInput 实现。

### M8 — 补全、签名帮助、snippet（4 周）

- **WP8.1 Snippet 引擎**：语法解析、tab stop、占位符镜像、变量（`TM_SELECTED_TEXT` 等）、
  变换（如有余力）、嵌套 snippet、转义、与 undo 合并；纯 Dart 单测。
- **WP8.2 补全模型**：provider 结果适配（insertText/range/textEdit、filterText、commitCharacters、
  sortText、preselect、incomplete）、触发字符、quick suggestions、缓存/resolve、模糊过滤排序、
  详情请求、取消与版本校验。
- **WP8.3 Suggest Widget**：列表、图标、筛选、键盘导航（上下/Enter/Tab/Esc/Ctrl+Space）、选中详情、
  可滚动、位置随光标/折行更新、aria 语义；接受后应用 snippet/textEdit。
- **WP8.4 签名帮助**：provider、触发字符、重载切换、参数高亮、锚定显示；parameter hints 作为后续可选项。
- **验收**：补全 Widget 测试覆盖键盘操作与提交；snippet 单测覆盖占位符/变量/嵌套；补全不会阻塞输入；
  未知/过期 provider 结果不污染 UI。

### M9 — 导航、重命名、格式化、Code Action、符号（3 周）

- **WP9.1 导航**：定义/声明/类型定义/实现/引用的 provider；单结果直接跳转、多结果 QuickPick；
  引用查找面板/peek 轻量版；链接 provider 的 token 化可点击链接；打开器（跳转到外部位置）。
- **WP9.2 符号**：document/workspace symbol provider、QuickPick、outline 入口（宿主可自建面板）。
- **WP9.3 重命名**：rename provider、校验/冲突处理、重命名输入框、documents edits 应用（宿主回调）、
  拒绝/错误提示。
- **WP9.4 格式化**：文档/范围/输入时格式化、formatOnType/Paste、格式化冲突选择（多个 provider）、
  编辑合并进 undo。
- **WP9.5 Code Action**：code action provider、lightbulb、动作菜单、quick fix、命令型/编辑型 action、
  组织导入/源码操作（由 provider 决定）；与诊断标记联动。
- **WP9.6 高亮/编辑辅助**：文档高亮（当前词出现位置）与重命名/引用高亮联动；in-place replace（可选）。
- **验收**：各 provider 接口有 mock 驱动测试；多结果选择、取消、过期结果不崩溃；格式化与重命名
  修改可一步撤销。

### M10 — 高级语言特性（4 周）

- **WP10.1 Semantic tokens**：document/range provider、legend、编码 token、着色与增量化。
- **WP10.2 Inlay hints**：provider、行内渲染、布局宽度/命中、开关命令。
- **WP10.3 Code lens**：provider、渲染、resolve、命令触发。
- **WP10.4 Links**：链接 provider、点击态/下划线、打开器。
- **WP10.5 Color**：color provider、装饰、拾色器（简化版 HSV/RGB/Hex）、修改回写。
- **WP10.6 Inline completions**：provider、ghost text 渲染、接受/部分接受/拒绝、触发与生命周期；
  这是单体量最大、交互最复杂的 contrib，先做可用子集。
- **WP10.7 Linked editing、selection range、document highlight、new symbol names**：按实际需求
  逐项接入；selection range 接入 M5 的 smart select。
- **WP10.8 LSP 适配器（可选，M10 之外 +2–3 周）**：LSP client 结果 → provider 接口的适配层；
  传输/进程由宿主负责；覆盖补全、hover、定义、引用、诊断、格式化、重命名、code action、符号、
  semantic tokens、inlay hints。
- **验收**：每个特性独立 demo + 测试；inline completion 不明显影响输入延迟；所有异步结果带版本校验。

### M11 — 可编辑 diff、公开 API 与收尾（4 周）

- **WP11.1 可编辑 diff**：双 controller 同步、行映射、未改动区域隐藏/展开、接受/拒绝块、内联模式、
  滚动同步、编辑后去抖重算、光标保持；diff 选项（ignoreTrimWhitespace、renderSideBySide 等）。
- **WP11.2 多文件 diff**：Monaco 有 MultiDiffEditor；本轮不做，作为后续扩展点。
- **WP11.3 独立公开 API**：`lib/monaco_editor.dart` 导出 controller/widget/模型服务/主题/命令/标记/
  分词 API；`registerCommand`、`addEditorAction`、`addKeybindingRule(s)`、`createModel` 等门面；
  所有权与 dispose 规则写入文档。
- **WP11.4 文档与示例**：example 增加可编辑 demo、find/多光标/multi-cursor、可编辑 diff、
  语言 provider mock demo；README 更新支持矩阵与已知限制。
- **WP11.5 硬化**：单元/Widget/金图/性能门槛全覆盖；异常输入与生命周期（dispose 顺序、模型切换、
  连接丢失）；内存与缓存上限；平台矩阵；changelog。
- **验收**：发布检查表全过；示例可离线运行；性能门槛进入 CI；公开 API 文档完成。

### 排期总表

| 里程碑 | 工期 | 累计 | 主要产出 |
|---|---:|---:|---|
| M0 | 1 周 | 1 | 对拍清单、基准、IME spike、API 定稿 |
| M1 | 3 周 | 4 | CursorCollection、命令层、Controller、增量 ViewModel |
| M2 | 3 周 | 7 | IME、剪贴板、基础编辑 |
| M3 | 3 周 | 10 | 语言配置、缩进、括号、注释、行/词/光标操作 |
| M4 | 2.5 周 | 12.5 | 查找替换、折叠、括号匹配、goto line |
| M5 | 2 周 | 14.5 | 多光标、smart select |
| M6 | 3 周 | 17.5 | 视图完备、minimap、sticky scroll、选项体系 |
| M7 | 3.5 周 | 21 | 模型/标记服务、provider 平台、hover |
| M8 | 4 周 | 25 | snippet、补全、签名帮助 |
| M9 | 3 周 | 28 | 导航、符号、重命名、格式化、code action |
| M10 | 4 周 | 32 | advanced providers（含 inline completions） |
| M11 | 4 周 | 36 | 可编辑 diff、公开 API、文档与硬化 |

**交付切点**：
- **M0–M4（12.5 周）** = 可用的可编辑代码编辑器（编辑、IME、find、折叠、缩进/括号/注释），不含多光标；
- **M0–M5（14.5 周）** = 推荐的最低完整编辑体验；
- **M0–M6（17.5 周）** = 桌面查看/编辑体验较完整，可先发布；
- **M0–M10（32 周）** = 加上语言 provider 平台，可接 LSP；
- **M0–M11（36 周）** = 加上可编辑 diff 与正式对外 API。

估算是工程时间，不包含调研中的平台障碍导致的等待。实际开始前建议用 M0 的 spike 重新校准 M2。

---

## 6. 测试、性能与质量策略

1. **纯逻辑单测**（占大头）：model/undo/cursor/commands/search/folding/language config/provider 调度，
   全部不依赖 Flutter。随机编辑 + undo/redo 还原原文与版本号的不变量测试；光标规范化/合并的
   property test。
2. **行为对照用例**：从 Monaco 自身测试（219 个文件 / 8.5 万行）中挑选**语义用例**改写为 Dart 测试，
   重点是光标移动矩阵、删除/输入、选区保持、换行/缩进、多光标合并、查找边界；**不做 v1 那种
   全量 TS 真值录制**，只保留疑难行为的轻量 fixture。
3. **Widget/交互测试**：假 `TextInputClient`/IME 注入、鼠标与键盘事件、平台修饰键表、金图；
   find/suggest/hover/rename 浮层的定位与键盘用例。
4. **平台矩阵**：优先 macOS + Web；Windows/Linux 随后；每个平台验证 IME、剪贴板、修饰键、字体度量。
   测试里用可替换的平台抽象，CI 至少跑 Linux/Web（视项目 CI 条件）+ 本地 macOS 手测。
5. **性能基准与门槛**：M0 建立基准，M1 后每次里程碑跑：打开/首帧、连续输入延迟、滚动帧时间、
   分词增量、查找、内存；阈值按 M0 实测锁定，CI 慢环境用相对回归阈值或单独 job。
6. **对拍看板**：`docs/monaco_parity/` 中记录"选项/命令/provider/viewPart"支持状态，
   每个里程碑更新；避免"以为支持了其实没有"。
7. **提交前检查**：`dart analyze`、`dart format --set-exit-if-changed`、单测、示例编译；
   纯 Dart 层不得 import Flutter（可用 CI 检查）。

---

## 7. 风险与待决事项

| 风险/事项 | 影响 | 应对 |
|---|---|---|
| Flutter 各平台 IME/`TextInputClient` 行为差异 | 高 | M0 spike 先验证 macOS + Web；输入层隔离在 `input/`；必要时平台插件或回退到硬件键事件；保留真实平台手测矩阵 |
| 每次编辑重建 ViewModel | 高 | M1 作为硬性前置；性能基准与"不得全量重建"测试；不要先把编辑接到 eager 实现上 |
| 光标/撤销语义细节多 | 中高 | 复用 Monaco 测试用例做语义对照；先做 CursorCollection 单测再接 UI；编辑事务统一入口 |
| 语言平台吞掉大部分预算 | 高 | 分层 T2 独立决策；provider 底座 + 共享 UI 先行；跳过/延后 inline completions 等大模块 |
| CJK/emoji/组合字符/制表符的列与测量 | 中高 | 统一 UTF-16 列语义与坐标转换；M0–M2 建测试矩阵；折行先等宽后测量宽度 |
| 与现有只读 API 不兼容 | 中 | `SemiCodeView` 保持行为；新 controller 层逐步替换内部状态；现有 monaco 测试作为回归网 |
| 公开 API 过早冻结/反复 | 中 | M0 API 文档评审；M1 后只加不改语义；独立 barrel 导出隔离 |
| 性能优化导致实现复杂 | 中 | 先正确后优化，但增量 ViewModel 必须早做；基准 + 剖析驱动，不做猜测性优化 |
| 缺少上游语言服务 | 中 | 明确只做 provider 平台，不实现 TS/JSON 等语言服务；LSP 适配器可选 |

**开始前需要拍板的三件事**：

1. 公开入口：`SemiCodeEditor` 新 Widget + `MonacoEditorController`（推荐），还是给 `SemiCodeView` 加
   `readOnly` 开关？两者可以并存但控制器仍需要。
2. 是否把可编辑编辑器作为独立导出 barrel/独立 package，还是继续挂在主 barrel？推荐独立 barrel
   `lib/monaco_editor.dart`，主 barrel 暂保留只读导出。
3. 本轮是否包含 T2 语言平台与 M11 可编辑 diff；若只做编辑器，停在 M6，预算约 17.5 周。

---

## 8. 附录：源码阅读清单与 provider 清单

### 8.1 关键源码文件（继续深入时先读这些）

- 模型：`src/vs/editor/common/model/textModel.ts`、`common/model.ts`、`common/model/textModelParts` 相关、
  `common/model/textModelSearch.ts`、`common/model/indentationGuesser.ts`
- 光标：`common/cursor/cursorCollection.ts`、`cursorMoveCommands.ts`、`cursorTypeOperations.ts`、
  `cursorDeleteOperations.ts`、`cursorWordOperations.ts`
- 命令/键位：`browser/coreCommands.ts`、`browser/editorExtensions.ts`、`contrib/*/browser/*.ts` 的
  `registerEditorAction`/`primary`
- 选项：`common/config/editorOptions.ts`（180 项）
- 视图模型：`common/viewModel/viewModelImpl.ts`、`modelLineProjection.ts`、
  `monospaceLineBreaksComputer.ts`、`common/viewLayout/linesLayout.ts`
- 输入：`browser/controller/editContext/textArea/textAreaEditContext.ts`、
  `editContext/native/nativeEditContext.ts`、`editContext/clipboardUtils.ts`
- 视图部件：`browser/viewParts/viewLines/`、`viewCursors/`、`selections/`、`minimap/`、
  `overviewRuler/`、`lineNumbers/`、`currentLineHighlight/`、`indentGuides/`、`glyphMargin/`、
  `whitespace/`、`decorations/`、`contentWidgets/`、`overlayWidgets/`、`viewZones/`
- 语言平台：`common/languages.ts`、`common/services/languageFeaturesService.ts`、
  `common/languageFeatureRegistry.ts`、`common/services/markerDecorationsService.ts`、
  `standalone/browser/standaloneLanguages.ts`、`standalone/browser/standaloneEditor.ts`
- contrib 重点：`contrib/find/`、`contrib/folding/`、`contrib/multicursor/`、`contrib/comment/`、
  `contrib/linesOperations/`、`contrib/wordOperations/`、`contrib/snippet/`、`contrib/suggest/`、
  `contrib/hover/`、`contrib/codeAction/`、`contrib/gotoSymbol/`、`contrib/rename/`、`contrib/format/`
- 公开 API：`$HOME/Documents/Code/Html/vscode/src/vs/monaco.d.ts`（8,789 行）与
  `$HOME/Documents/Code/Html/monaco-editor/node_modules/monaco-editor-core/monaco.d.ts`

### 8.2 27 类语言 provider 注册入口

`registerTokensProvider`（两组）、`registerDocumentSemanticTokensProvider`、
`registerDocumentRangeSemanticTokensProvider`、`registerCompletionItemProvider`、
`registerHoverProvider`、`registerSignatureHelpProvider`、`registerDefinitionProvider`、
`registerDeclarationProvider`、`registerTypeDefinitionProvider`、`registerImplementationProvider`、
`registerReferenceProvider`、`registerDocumentHighlightProvider`、`registerDocumentSymbolProvider`、
`registerRenameProvider`、`registerNewSymbolNameProvider`、`registerDocumentFormattingEditProvider`、
`registerDocumentRangeFormattingEditProvider`、`registerOnTypeFormattingEditProvider`、
`registerCodeActionProvider`、`registerCodeLensProvider`、`registerColorProvider`、
`registerLinkProvider`、`registerFoldingRangeProvider`、`registerSelectionRangeProvider`、
`registerLinkedEditingRangeProvider`、`registerInlineCompletionsProvider`、`registerInlayHintsProvider`。

### 8.3 默认快捷键提取方式

- `browser/coreCommands.ts` 中的 `MOVE_*`、选择扩展、撤销/重做、复制粘贴等；
- 各 contrib 的 `KeybindingWeight` + `primary`/`secondary`/`mac`/`win`/`linux` 字段；
- `standalone` 的 `addKeybindingRule(s)` 公共接口；
- 生成一张 `commandId × platform × key` 表，作为 M1/M3 的实现清单与回归依据。
