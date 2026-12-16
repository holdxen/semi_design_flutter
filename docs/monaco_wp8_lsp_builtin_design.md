# WP8-A：内置语言 + LSP/worker 移植架构设计

> 版本：v1（2026-12-17）
> 上游基线：Monaco Editor `0.57.0` @ `85549d055d7`（`src/languages`、`monaco-lsp-client`）；VS Code @ `bfbf12b35b9`
> 相关：[`MONACO_GAP_CLOSURE_PLAN.md`](../MONACO_GAP_CLOSURE_PLAN.md) §12、[`docs/monaco_behavior_harness.md`](monaco_behavior_harness.md)、[`docs/monaco_parity/providers.md`](monaco_parity/providers.md)
> **本文件是设计，不是完成声明。本轮未实现任何代码、测试或资源；不修改审计文件、manifest 与其他文件。**
>
> 结论摘要：
> 1. 先落 **LSP initialize + 文档同步 + 诊断** 垂直切片：它同时验证传输、JSON-RPC、生命周期、`MarkerService` 与 `Document` 增量事件，且可被 4 个内置语言与后续 LSP provider 复用。
> 2. 4 个内置语言按 **JSON → CSS → HTML → TypeScript** 推进；tokenization 采用 **Monarch 解释器 + JSON 专用 tokenizer**，复用现有 TextMate `SyntaxHighlighter` 的缓存/失效框架，不把 4 个语言改成 TextMate 语法。
> 3. LSP 核心放纯 Dart 的 `lib/src/monaco/lsp/`（零 Flutter import），worker/语言服务用 **Dart isolate**（VM；Web 走条件实现）；TypeScript 语义能力 **经 LSP（外部 `tsserver`/`typescript-language-server`）** 提供，不在 WP8 内重写 TS 编译器。

## 1. 证据与现状

### 1.1 Upstream 内置语言：定义层与特性层分离

`src/languages/register.all.ts` 同时导出 `definitions/register.all` 与 `features/register.all`。四个语言都走 `languages.onLanguage(...)` 延迟 `import('./xMode')`，由 `setupMode(defaults)` 创建 `WorkerManager`、注册各 provider；`definitions/_.contribution.ts` 的 `registerLanguage` 负责 Monarch token 工厂与语言配置的懒加载。

| 语言 | 定义/入口 | 特性入口（行数） | worker 侧 | 证据 |
|---|---|---|---|---|
| CSS | `definitions/css/{register,css}.ts`（Monarch+conf） | `features/css/register.ts`(350)、`cssMode.ts`(145)、`workerManager.ts`(91) | `cssWorker.ts`(239)、`css.worker.ts`：`doValidation/doComplete/doHover/findDefinition/findReferences/findDocumentHighlights/findDocumentSymbols/doCodeActions/findDocumentColors/getColorPresentations/getFoldingRanges/getSelectionRanges/doRename/format` | 默认 `modeConfiguration` 全开，`onDidChange` 重注册 provider |
| HTML | `definitions/html/{register,html}.ts` | `features/html/register.ts`(309)、`htmlMode.ts`(171)、`workerManager.ts`(92) | `htmlWorker.ts`(164)：`doComplete/format/doHover/findDocumentHighlights/findDocumentLinks/findDocumentSymbols/getFoldingRanges/getSelectionRanges/doRename` | html/handlebars/razor 共用；后两者 `diagnostics/format` 默认关 |
| JSON | 无 definitions（id 注册在 `features/json/register.ts`） | `register.ts`(360)、`jsonMode.ts`(185)、`workerManager.ts`(93)、`tokenization.ts`(273) | `jsonWorker.ts`(235)：`doValidation/doComplete/doResolve/doHover/format/resetSchema/findDocumentSymbols/findDocumentColors/getColorPresentations/getFoldingRanges/getSelectionRanges/parseJSONDocument/getMatchingSchemas` | 用 `setTokensProvider(createTokenizationSupport(true))`，非 Monarch；schema 可配 |
| TypeScript | `definitions/typescript/{register,typescript}.ts`（javascript 另有 `definitions/javascript/`，不在本轮 4 语言范围） | `features/typescript/register.ts`(797)、`tsMode.ts`(176)、`workerManager.ts`(103)、`languageFeatures.ts` | `tsWorker.ts`(525) + `lib/typescriptServices.js`：`getSyntactic/Semantic/Suggestion/CompilerOptionsDiagnostics`、`getCompletionsAtPosition`、`getCompletionEntryDetails`、`getSignatureHelpItems`、`getQuickInfoAtPosition`、`getDocumentHighlights`、`getDefinitionAtPosition`、`getReferencesAtPosition`、`getNavigationTree`、`getFormattingEditsFor{Document,Range,AfterKeystroke}`、`findRenameLocations` 等 | typescript/javascript 各自由 `setupTypeScript/setupJavaScript` 建 worker；extra libs 与 compiler options 可配 |

共性机制（Dart 必须等价）：

- **WorkerManager**：懒建 worker；空闲 `2 * 60 * 1000` ms 后销毁（30s 轮询）；`onDidChange` 时 `_stopWorker()` 重建；`getLanguageServiceWorker(...resources)` 先 `withSyncedResources(resources)` 再调用 proxy。
- **诊断**：`common/lspLanguageFeatures.ts` 的 `DiagnosticsAdapter` 在模型创建/内容变化/语言变化时 500ms debounce 调用 `doValidation`，`editor.setModelMarkers(model, languageId, markers)`；模型销毁时清空。
- **通用 adapter**：`CompletionAdapter`（`?` 触发字符由各语言传入）、`HoverAdapter`、`DocumentHighlightAdapter`、`DefinitionAdapter`、`ReferenceAdapter`、`RenameAdapter`、`DocumentSymbolAdapter`、`DocumentLinkAdapter`、`DocumentFormattingEditProvider`、`DocumentRangeFormattingEditProvider`、`DocumentColorAdapter`、`FoldingRangeAdapter`、`SelectionRangeAdapter`。
- **Tokenization**：css/html/ts 由 `registerLanguage` 的懒加载器创建 Monarch tokenizer；JSON 由自定义 `JSONState` 逐行 tokenize，输出 `delimiter.*.json`、`string.key.json`、`keyword.json` 等 token 类型。

### 1.2 monaco-lsp-client（alpha，v0.1.0）

- `MonacoLspClient`（`src/adapters/LspClient.ts`，104 行）：`IMessageTransport` → `TypedChannel.fromTransport` → `api.getServer` → `LspCapabilitiesRegistry` / `TextDocumentSynchronizer` / `LspCommands` / `LspConnection`；构造时创建 **22 个 feature**，随后 `_init()` 发送 `initialize({processId:null, capabilities, rootUri:null})` → `initialized({})` → `setServerCapabilities`。`_lspclient_truth.cjs` 可提取该编排序列与 feature 顺序。
- **传输**：`@hediet/json-rpc` 的 `IMessageTransport`；`index.ts` 导出 `WebSocketTransport`、`createTransportToWorker`、`createTransportToIFrame`。仓库内没有 stdio 传输与重连逻辑。
- **文档同步**（`TextDocumentSynchronizer.ts`，182 行）：静态声明 `textDocument.synchronization.dynamicRegistration`；直到 server capability `textDocument/didChange` 出现才启动；对已存在/新建模型 `didOpen(languageId, uri, version, text)`；`onDidChangeContent` 发增量 `didChange(range/rangeLength/text + versionId)`；模型 `onWillDispose` 发 `didClose`。URI 统一 `toLowerCase()`；LSP 0-based ↔ Monaco 1-based 由 bridge 换算；`didChange` 前不校验 server 的 `syncKind`。
- **Capabilities**（`LspCapabilitiesRegistry.ts`，254 行）：静态 `ClientCapabilities` + `DynamicFromStaticOptions` 把 server capabilities 映射成 registration；支持 `client/registerCapability`、`client/unregisterCapability`；`deepAssign` 合并静态能力。
- **诊断**（`LspDiagnosticsFeature.ts`，207 行）：订阅 `textDocument/publishDiagnostics`；pull 模式按模型 500ms debounce 调 `textDocument/diagnostic`，维护 `previousResultId`，处理 `full/unchanged` 与 `relatedDocuments`；marker owner 为 `lsp`。
- **命令安全**（`LspCommands.ts`/`LspCommandPolicy.ts`）：server 返回的命令属于不可信输入；仅执行 (a) server 在 `executeCommandProvider.commands` 中声明、回送 `workspace/executeCommand` 的命令，或 (b) 白名单本地命令（默认仅 `editor.action.triggerSuggest`、`editor.action.triggerParameterHints`），其余丢弃。
- **取消与重连缺口**：feature 回调接收 `CancellationToken` 但实现只把它当参数，不发 `$/cancelRequest`（生成类型里已有 `CancelParams`，`types.ts:3291`、`:7410/:7511`）；`LspClient` 无 `dispose/exit/reconnect`。上游测试只有 `test/LspCommandPolicy.test.ts`，另有 `src/adapters/_lspclient_truth.cjs`、`_sync_truth.cjs`、`_capreg_truth.cjs`、`languageFeatures/_common_truth.cjs` 运行时真值提取器可作参考。

### 1.3 Dart 侧可复用资产与缺口

- 已有 provider 基础设施：`lib/src/monaco/language/language_features.dart`（`LanguageFeatureRegistry<T>`、`LanguageSelector`（仅 languageId/RegExp）、`CancellationToken/Source`）；已有 `HoverService`、`CompletionService`、`SignatureHelpService`、`DefinitionService`/`DeclarationService`/`ImplementationService`/`TypeDefinitionService`/`ReferenceService`、`DocumentSymbolService`、`FoldingRangeService`、`RenameService`、`CodeActionService`、`DocumentFormattingService`/`DocumentRangeFormattingService`、`DocumentColorService`、`SemanticTokensService`、`MarkerService` 等 20+ 服务，均为 `(Document, Position, CancellationToken)` provider 模式。
- `Document`（`textbuffer/document.dart`）：`getVersionId()`、`getValue()`、`addContentListener` 给出 `DocumentContentChangedEvent { changes: [{range, rangeOffset, rangeLength, text}], versionId }`，坐标 1-based，与 LSP bridge 转换天然对应；**`Document` 自身没有 URI/语言字段**（只有 `MonacoModel.id/uri/languageId` 有）。
- 接入面：`SemiCodeEditor` 显式注入 `hoverService/completionService/signatureHelpService/.../semanticTokensService` 与 `markers`；`Monaco`（`standalone/monaco.dart`）持有 `MarkerService`、`MonacoModelService`、`createEditor(..., languageConfigurations, formattingService)`。
- 语言配置：`LanguageConfiguration` + `LanguageConfigurationRegistry`（注释、括号、auto-closing、indent、onEnter）；**没有语言注册表、mimetype/扩展名推断、内置 tokenizer**。
- 高亮：`textmate/` 为 vscode-textmate 的 Dart 移植（`Grammar.tokenizeLine/tokenizeLine2`），`editor_view/syntax_highlighter.dart` 的 `SyntaxHighlighter` 直接依赖 `Grammar` 与 `StateStackImpl`，带行缓存与“首个未变状态即停”的失效逻辑；仓库内没有任何 `.tmLanguage` 资源；`Monaco.tokenize` 目前是占位的小型通用分词器。
- 无 isolate/worker/LSP 代码；`packages/semi_code_editor_lsp/` 是仅含 `.dart_tool/` 的空壳（`package_graph.json` 显示旧名为 `semi_code_editor_lsp`，依赖 `flutter` 与 `semi_design_flutter`），未入库。
- 构建/资源约束：根 `pubspec.yaml` 是单包、无 workspace/path 依赖；`example/pubspec.yaml` 仅 `path: ..`；`flutter.assets` 仅 `assets/icons/`、`assets/illustrations/`；`.gitignore` 忽略 `tool`、`build` 与审计/manifest 生成物。新增语法/数据资源必须改 `pubspec.yaml` 并随包发布；参考采集脚本需 `git add -f`。

## 2. 目标与非目标

**目标（对应 WP8 §12.4）**：css/html/json/typescript 的注册、语言配置、真实 tokenization、默认 provider 与源行为测试；`monaco-lsp-client` 功能等价（含传输、同步、诊断、补全、hover、跳转、重命名、code action、签名等）；Dart worker/isolate 具备请求/响应、模型同步、取消、超时、错误隔离、断开/重连与生命周期测试；至少一个真实或等价测试 LSP server 的端到端验证（含取消/错误/重连）；`tokenize`/`colorize` 使用真实 tokenizer。

**非目标（同批不在本设计内）**：其余 76 个可选 language definitions；`createWebWorker`/`colorizeElement`/`remeasureFonts` 的平台 API 形态（另属 WP8 平台子项，但本设计的 `LanguageWorker` 是其底座）；GPU 渲染；随包分发 Node/语言服务器二进制；Monaco JS API 形状兼容；移动端/Web 的完整语言服务支持（架构预留，验收以桌面 VM 为主）。

## 3. 总体分层与文件落位

```text
UI/编辑层     SemiCodeEditor / MonacoEditorController / Document
   │ 显式注入 + Monaco.facade 编排
适配层        lib/src/monaco/language/lsp/       LSP provider → 现有 provider/service
              lib/src/monaco/language/builtin/  内置语言 → 现有 provider/service
              lib/src/monaco/language/runtime/  LanguageRuntime（注册表 + worker + 生命周期）
服务层        lib/src/monaco/language/{hover,completion,navigation,marker_service,...}.dart（复用）
协议/解析层   lib/src/monaco/lsp/               JSON-RPC、分帧、传输、capabilities、同步、生命周期
              lib/src/monaco/language/tokenization/  TokenizationSupport + Monarch/JSON
              lib/src/monaco/language/builtin/{css,html,json,typescript}/ 纯 Dart 语言服务
运行时        lib/src/monaco/worker/              Isolate worker、LanguageWorkerManager
```

决策：**LSP 核心放根包 `lib/src/monaco/lsp/`，不新建独立包**。理由：根包无 workspace/path 依赖，`example` 依赖 `..`，新包要同时改根/示例 pubspec 与 CI；将 `lib/src/monaco/lsp/` 保持零 Flutter import，可在 P6 需要发布时整体迁入 `packages/semi_code_editor_lsp/`。空的 `packages/semi_code_editor_lsp/` 应在 P0 删除（或明确作为 P6 迁移目标，不能留着误导）。

## 4. 内置语言设计

### 4.1 语言注册与配置

- 新增 `lib/src/monaco/language/registry/language_registry.dart`：`MonacoLanguage { id, extensions, aliases, mimetypes }`、`LanguageRegistry { register(...), languageIdForPath(path), languageIdForMime(mime), onDidChange }`、`registerBuiltinLanguages()`（仅 css/html/json/typescript + 既有 plaintext）。`MonacoModelService`、`SemiCodeEditor` 的 `languageId` 与 `Monaco.tokenize` 统一从这里解析、按扩展名推断。
- 语言配置复用 `LanguageConfigurationRegistry`，新增 `lib/src/monaco/language/registry/builtin_language_configs.dart`，把 `definitions/{css,html,typescript}/*.ts` 与 JSON 配置中的 `comments/brackets/autoClosingPairs/wordPattern/indentationRules/onEnterRules` 移植为 `LanguageConfiguration`；`Monaco.createEditor` 默认注入内置配置。`wordPattern` 等 RegExp 用 Dart `RegExp`（保留上游 pattern 文本）。

### 4.2 Tokenization

- 新增 `lib/src/monaco/language/tokenization/`：
  - `tokenization_support.dart`：`abstract interface class TokenizationSupport { Object get initialState; TokenizeLineResult tokenizeLine(String line, Object? state); }`；`TokenizedToken { start, end, type }`。
  - `registry/tokenization_registry.dart`：按 languageId 注册；`tokenize(text, languageId)` 供 `Monaco.tokenize` 使用；`colorize` 消费 token 类型 + 主题映射。
  - `json/json_tokenization.dart`：逐行移植 `features/json/tokenization.ts`（`JSONState`、`parents` 栈、注释支持），token 类型字符串与原实现一致（`string.key.json` 等）。
  - `monarch/monarch_tokenizer.dart` + `monarch_language.dart`（`IMonarchLanguage` 的 Dart 形态：`tokenPostfix`、`defaultToken`、`tokenizer` 状态表、`start`、`include`、`next/prev`、`bracket`/`case` 规则）；`monarch_builtin_definitions.dart` 移植 `definitions/{css,html,typescript}/*.ts`（共约 934 行）；javascript 不在本轮范围（上游 `definitions/javascript/` 可留待后续）。
  - `token_theme.dart`：`Map<String, String>` 将 Monaco token 类型映射到现有 TextMate scope（如 `string.key.json → string.quoted.double.json`）以复用主题；映射表须以测试固定，避免颜色漂移。
- 高亮渲染：给 `SyntaxHighlighter` 增加 `LineTokenizer` 抽象（`tokenizeLine` 返回 `(tokens, endState)`），`TextMateLineTokenizer` 包装现有 `Grammar`；新增 `BuiltinLineTokenizer` 包装 `TokenizationSupport`。保留行缓存、失效与“首状态未变即停”逻辑不变；`SemiCodeEditor` 的 `highlighter` 仍由调用方持有，按 languageId 构造。
- 备选与回退：若 Monarch 解释器在 P3 发现 JS RegExp 语义（lookbehind/回溯引用/unicode property）或 `next/prev` 状态复杂度过高，可将 3 个定义改用 VS Code 扩展自带 tmLanguage 并接入 TextMate 引擎，token 类型差异作为**书面例外**记录，但 JSON 仍走专用 tokenizer。优先级：正确 token 区间与类型 > 颜色。

### 4.3 服务层与 provider

- 每个语言在 `lib/src/monaco/language/builtin/<lang>/` 实现**纯 Dart 服务**（不依赖 Flutter/Editor），方法对齐上游 worker，输入为文本/uri/offset，输出为已有 Dart 类型或 LSP 中立类型：
  - `json/`: `JsonDocument`（移植 jsonc-parser 的 parse/traverse/findNodeAtLocation）+ `JsonLanguageService`（validate/complete/hover/format/documentSymbols/folding/selection/colors）+ `json_schema_store.dart`（`$schema`/`schema` 配置、`fileMatch`；默认无 schema 时只做语法与基础补全）。
  - `css/`: `CssParser` + `CssLanguageService` + `css_data.dart`（默认属性/at 规则/伪类/伪元素数据，来源 `vscode-css-languageservice` 数据，MIT 保留声明）。
  - `html/`: `HtmlParser` + `HtmlLanguageService` + `html_data.dart`（标签/属性/值集）。
  - `typescript/`: 只做 `typescript_language_config.dart` 与 tokenization；语义方法不在 Dart 内重写（见 4.5）。
- 统一接口 `BuiltinLanguageService`（`languageId` + 上述方法，worker 侧按 languageId 选择实现）；主 isolate 的 provider 绑定：`lib/src/monaco/language/builtin/builtin_provider_bindings.dart` 把服务注册进已有 registry——`CompletionProvider`、`HoverProvider`、`DefinitionProvider`/`ReferenceProvider`、`DocumentHighlightProvider`、`RenameProvider`、`FoldingRangeProvider`、`SelectionRangeProvider`、`DocumentSymbolProvider`、`DocumentFormattingProvider`/`DocumentRangeFormattingProvider`（`DocumentFormattingService`）、`DocumentColorProvider`（`DocumentColorService`）等；服务实现 `DiagnosticsAdapter` 等价物：`Document.addContentListener` → 500ms debounce → 校验 → `MarkerService.setMarkers(document, 'builtin:<lang>', markers)`；`dispose` 时清空 markers。若服务在 isolate 内，绑定层通过 `LanguageWorker` 代理（见 §6）。
- 生命周期：`LanguageRuntime`（`lib/src/monaco/language/runtime/language_runtime.dart`）持有 `LanguageRegistry`、`TokenizationRegistry`、`LanguageWorkerManager`、各 provider 注册表、`MarkerService` 引用；提供 `start()/dispose()/setModeConfiguration(languageId, ...)`、`onDidChangeLanguageConfiguration`。`SemiCodeEditor`/`Monaco` 仍通过构造参数接收 service；`LanguageRuntime` 负责**默认装配**（例如 `Monaco.createEditor` 未传 service 时使用 runtime 内注册的 service）。

### 4.4 Provider 矩阵、优先级与 LSP 共存

- 必须覆盖（P4 完成度按此验收，其余能力可降级但须登记）：CSS——诊断、补全、hover、文档符号、折叠、选择范围、格式化、定义/引用、颜色；HTML——补全、hover、诊断（仅 html）、文档符号、折叠、链接、格式化、重命名；JSON——诊断、补全（含 resolve）、hover、格式化、文档符号、折叠、选择范围；TS——tokenize+配置+折叠/文档符号（语法级），语义能力走 LSP。
- 优先级：`LanguageFeatureRegistry` 现有 priority 语义保持；LSP provider 注册优先级 **100**，内置 provider **0**。与上游“LSP client + 内置 features 并存”一致；hover/completion 按现有服务规则合并/覆盖。诊断 owner 分离：`builtin:<lang>` 与 `lsp:<clientId>`，避免互相清空。
- `documentSelector`：现有 `LanguageSelector` 只支持 languageId；LSP 的 `{language, scheme, pattern}` 在 `lib/src/monaco/language/lsp/lsp_document_selector.dart` 先过滤（schema/pattern 可后置），再注册到 registry；多语言 selector 按 languageId 展开。

### 4.5 TypeScript 策略（需 lead/用户确认）

- 不把 `typescriptServices.js`（数 MB JS）或 TS 编译器移植到 Dart。推荐：**TS tokenization/配置由 Dart 内置；语义 provider（补全/诊断/定义/引用/重命名/格式化/code action）通过 LSP 连接外部 `typescript-language-server` 或 `tsserver`**（stdio），把“内置 TS 默认 provider”定义为可通过 `LanguageRuntime` 一行配置装配的 LSP 客户端。桌面端测试可装真实 server；无 server 时降级为语法级能力（tokenize/折叠/文档符号），并在 UI 诊断中明确提示“未连接 TS 语言服务器”，不伪装完整。
- 若用户拒绝外部 Node 依赖，则 TS 语义能力须另立范围（纯 Dart TS 前端/类型检查工期远超 WP8 预算），本设计不承诺。

## 5. LSP client 设计

### 5.1 传输与分帧

- `lib/src/monaco/lsp/transport/lsp_transport.dart`：`abstract interface class LspTransport { Future<void> start(); Stream<List<int>> get incoming; void send(List<int> bytes); Future<void> close(); Future<void> get onExit; }`。
- `framing/lsp_frame_codec.dart`：按 `Content-Length` 增量解析（大小写不敏感 header、`\r\n\r\n`、UTF-8 解码、跳过 `Content-Type`）；`encodeFrame(Map)` 输出 `Content-Length: N\r\n\r\n<body>`；非法 header/超长消息（上限可配，默认 64MB）抛 `LspProtocolError` 并终止连接，不静默丢帧。
- 实现：`stdio_lsp_transport.dart`（`dart:io` `Process.start`，写入 stdin、读 stdout；stderr 转 logger；`Process.exitCode` → `onExit`；仅 VM/桌面）；`websocket_lsp_transport.dart`（Web 与远程 server，复用同一 codec 文本帧）；`in_memory_lsp_transport.dart`（测试：`StreamController` 双端）。通过条件导入 `transport/lsp_transport_io.dart` / `_web.dart` 暴露 `createLspTransport(LspServerConfig)`；Web 构建不得 import `dart:io`。

### 5.2 JSON-RPC 与连接

- `json_rpc/json_rpc_connection.dart`：`JsonRpcConnection` 持有 transport，维护：单调 `int nextId`、`Map<int, _PendingRequest>`（completer + timer + cancel 标记）、通知处理器表、server→client 请求处理器表。`request(method, params, {timeout, cancelToken})`、`notify`、`onNotification`、`onRequest`；错误对象保留 `{code, message, data}` → `LspResponseError`；`-32800 RequestCancelled` 映射为 `LspRequestCancelled`。
- 取消：`CancellationToken` 触发时发送 `$/cancelRequest {id}` 并让调用方立刻收到取消（不等待 server）；每个请求的 `timeout`（默认 10s，可配；initialize 15s、shutdown 2s）到期发 cancel + 超时错误。
- Server→client：`client/registerCapability`、`client/unregisterCapability`（对齐上游）；`window/showMessage`→logger/通知；`window/logMessage`→logger；`workspace/configuration` 返回 `[]` 或宿主配置（默认 `[]`，避免阻塞）；`workspace/applyEdit` 默认返回 `{applied:false, failureReason:'not supported'}`（上游未实现，显式拒绝优于挂起）；`$/progress` 忽略。所有 server 请求在 handler 未注册时回 `-32601`。

### 5.3 文档同步

- `lib/src/monaco/lsp/text_document_registry.dart`：`TextDocumentEntry { uri, languageId, Document document }`；`TextDocumentRegistry` 监听 `MonacoModelService`（`uri=model.id`、`languageId`、`document`）并提供 `track(uri, languageId, document)` 给未用 facade 的 `SemiCodeEditor` 宿主；`Document` 无 URI 的问题由本层解决（默认 `inmemory://model/<n>`；有 `file://` 路径的宿主显式传入）。语言变化按上游处理：`didClose` 旧语言 + `didOpen` 新语言。
- `document_sync/text_document_synchronizer.dart`（移植上游）：`didOpen {languageId, uri, version: document.getVersionId(), text}`；`Document.addContentListener` → 增量 `didChange {version, contentChanges:[{range, rangeLength, text}]}`（`DocumentContentChange` 字段直接映射）；`didClose` on dispose；`syncKind` 按 server `textDocumentSync` 取 `None/Full/Incremental`，Full 模式发整文档；`didSave` 默认不发（与上游 `didSave:false`）。
- 时机：仅在 `initialize` 成功后、收到 server 的 sync capability/registration 后开始发送（与上游一致）；重连后为所有仍打开的文档重新 `didOpen`（版本号延续当前 `getVersionId()`）；请求发出前若文档有未发送变更，先 flush 同步队列，保证 server 看到版本一致。URI 大小写：内部统一 `toLowerCase()` 仅用于查找，发送保留原始 URI（修正上游混用风险）。

### 5.4 Capabilities 与 features

- `lsp/lsp_capabilities_registry.dart`：移植 `LspCapabilitiesRegistry`（静态 client capabilities 合并、server capability → registration、动态注册/注销、按 capability 分发 handler），Dart 用 `Map<String, Object?>` + 类型化 options；`getClientCapabilities()` 汇总各 feature 注册的静态能力，保证 `initialize` 参数与上游同构（`_lspclient_truth.cjs` 可作期望）。
- `lsp/features/`：按上游 22 个 feature 一一对应（`lsp_completion_feature.dart`、`lsp_hover_feature.dart`、`lsp_signature_help_feature.dart`、`lsp_definition_feature.dart`、`lsp_declaration_feature.dart`、`lsp_type_definition_feature.dart`、`lsp_implementation_feature.dart`、`lsp_references_feature.dart`、`lsp_document_highlight_feature.dart`、`lsp_document_symbol_feature.dart`、`lsp_rename_feature.dart`、`lsp_code_action_feature.dart`、`lsp_code_lens_feature.dart`、`lsp_document_link_feature.dart`、`lsp_formatting_feature.dart`、`lsp_range_formatting_feature.dart`、`lsp_on_type_formatting_feature.dart`、`lsp_folding_range_feature.dart`、`lsp_selection_range_feature.dart`、`lsp_inlay_hints_feature.dart`、`lsp_semantic_tokens_feature.dart`、`lsp_diagnostics_feature.dart`）。每个 feature 只做 capability 注册 + LSP↔Dart 转换 + 调现有 provider/service；**转换函数集中**在 `lib/src/monaco/language/lsp/lsp_converters.dart`（Position/Range 1-based↔0-based、CompletionItemKind、SymbolKind、DiagnosticSeverity→`MarkerSeverity`、DiagnosticTag、WorkspaceEdit→`Document` edits、MarkupContent）。
- `LspServerConfig { id, languageIds, documentSelector, command(List<String>), env, rootUri, initializationOptions, transportFactory }`；`LspClientSupervisor` 按配置懒启动（对应上游 per-language WorkerManager 懒启动）。

### 5.5 生命周期与重连

- `LspClientSupervisor`（`lib/src/monaco/lsp/lsp_client_supervisor.dart`）状态机：`stopped → starting → running → stopping → stopped`，异常路径 `starting/running → failed → restarting → starting`。`initialize` 成功前不接受 provider 注册；失败/超时（15s）→ `failed` + 明确错误。
- 正常关闭：`shutdown` 请求（2s 超时）→ `exit` 通知 → 关闭 transport → 清 pending；同时清空 `lsp:<id>` 诊断与 provider 注册（避免残留），状态置 `stopped`。
- 意外退出：`onExit` → 所有 pending 以 `LspServerExited` 失败 → 清理旧 generation 的注册与定时器 → 按退避 `[0.5, 1, 2, 4, 8]s`（上限 30s）重连，默认最多 5 次；成功后重建 `JsonRpcConnection`/capabilities/features、重新 `initialize`/`initialized`、重放 `didOpen`、重发 pull diagnostics（新 generation 的 `previousResultId` 置空）。耗尽后进入 `failed`，仅显式 `restart()` 或宿主重新配置可恢复；每次状态变化触发 `onDidChangeState`（供 UI/日志/测试断言）。

### 5.6 诊断

- 推送：`textDocument/publishDiagnostics` → 校验 uri 对应文档（`TextDocumentRegistry`）→ `MarkerService.setMarkers(document, 'lsp:<clientId>', markers)`；空数组也写（清空）。丢弃已关闭文档与旧 generation 的通知。
- 拉取：当 server 提供 `diagnosticProvider` 时按模型 500ms debounce 发 `textDocument/diagnostic`，维护 `previousResultId`，处理 `full/unchanged/relatedDocuments`（相关文档映射到 registry）；模型 dispose 取消定时器与待处理请求；与推送并存时以后到者为准（同 owner 覆盖）。

### 5.7 命令与安全

- 移植 `LspCommandPolicy` 语义（可用上游 `test/LspCommandPolicy.test.ts` 全量期望）：默认本地白名单仅 `editor.action.triggerSuggest`、`editor.action.triggerParameterHints`；`executeCommandProvider.commands` 中的命令回送 `workspace/executeCommand`；其余丢弃。宿主可追加白名单，但不允许 server 任意触发本地命令（`type` 等）。
- code action 的 `edit` 在本地按 `WorkspaceEdit` 应用（映射到当前/其他已注册 `Document` 的 edits，经 `applyEdits` 保留撤销栈）；`data` 原样回传 `codeAction/resolve`。命令执行失败不崩溃编辑器，记录日志并返回错误结果。

## 6. Dart isolate / worker 架构

- 新增 `lib/src/monaco/worker/`：
  - `language_worker.dart`：`abstract interface class LanguageWorker { Future<T> request<T>(String method, Map<String, Object?> params, {Object? expectedVersion, CancellationToken? cancelToken}); Future<void> syncDocument(TextDocumentSnapshot snapshot, {List<DocumentContentChange>? changes}); Future<void> closeDocument(String uri); Future<void> configure(Map<String, Object?> options); Future<void> dispose(); }`；`TextDocumentSnapshot { uri, languageId, version, text }`。
  - `in_process_language_worker.dart`：同 isolate 直接调用内置服务（测试、小程序、Web 降级）。
  - `isolate_language_worker.dart`：VM 下 `Isolate.spawn(workerEntry, ...)`，`SendPort/ReceivePort` 收发纯 Map/List（大文本可用 `TransferableTypedData`），协议消息 `{kind: 'req'|'res'|'cancel'|'sync'|'close'|'configure'|'diag'|'dispose', ...}`；`worker_entry.dart` 在 isolate 内维护 `Map<uri, shadow document>` 与 `BuiltinLanguageService` 实例，单线程顺序处理；每个请求带 `expectedVersion`，若 shadow 版本落后先应用排队的 sync 再执行；`cancel` 消息设置对应 token（每个请求独立 `CancellationTokenSource`）。
  - `language_worker_manager.dart`：每语言一个 worker，懒启动；空闲 2 分钟停止（对齐 `STOP_WHEN_IDLE_FOR`）；配置变更停止重建；崩溃/非正常退出使 pending 失败并按退避重启（与 LSP supervisor 共用 `RestartPolicy`）；`withSyncedResources` 等价：请求前确保目标 uri 已同步（见 `syncDocument`）。
  - `worker_transport_web.dart`（条件实现）：Web 无 `dart:isolate`，使用 Web Worker 或 WebSocket 连接外部语言服务；MVP 先返回 `UnsupportedError`/in-process，`createWebWorker` 的 Dart 等价 API 在平台子项中定型。
- 边界：主 isolate 持有 `Document`、provider 注册表、`MarkerService` 与 UI；isolate 持有影子文本、解析器/服务实例（及可选的语言服务器进程）。诊断由 worker 以 `diag` 通知推送（带 uri/version），主 isolate 校验版本后写入 `MarkerService`；过期版本丢弃。
- LSP 与 isolate：MVP 的 LSP transport 在主 isolate 异步 I/O（`Process` 非阻塞）；`JsonRpcConnection` 保持 isolate-agnostic，后续可将“进程 + 分帧 + JSON 解码”整体迁入 isolate（`IsolateLspTransport`），主线程只收发 `Map`。共享的 `RestartPolicy`、`LanguageWorker` 接口保证两套机制一致。

## 7. 复用现有 Dart 服务层与接入点

- 复用（不重写）：`LanguageFeatureRegistry`/`LanguageSelector`/`CancellationToken`；`HoverService`、`CompletionService`、`SignatureHelpService`、`DefinitionService`/`DeclarationService`/`ImplementationService`/`TypeDefinitionService`/`ReferenceService`、`DocumentSymbolService`、`FoldingRangeService`、`RenameService`、`CodeActionService`（含 snippet/workspace edit 能力）、`DocumentFormattingService`/`DocumentRangeFormattingService`、`DocumentColorService`、`MarkerService`、`LanguageConfigurationRegistry`、`SyntaxHighlighter` 的缓存框架。
- 需要扩展（最小改动）：`LanguageSelector` 支持 scheme/pattern（或先在 LSP 适配层过滤）；`Document` 保持无 URI，由 `TextDocumentRegistry` 映射；`SemiCodeEditor` 增加可选 `lspClients`/`languageRuntime` 参数（或由 `Monaco` facade 传入 service，避免 widget 构造参数继续膨胀）；`Monaco.createEditor`/`Monaco.tokenize` 接入 `LanguageRegistry`/`TokenizationRegistry`。
- 新增装配：`LanguageRuntime` 作为默认 provider 工厂；宿主可只用一个 `LanguageRuntime` 完成“注册 4 语言 + 启动 LSP + 注入 provider”，也可继续手工注入单个 service。
- 不修改 `SemanticTokens`/`InlayHint` 等现有 UI 管线的语义，只新增 provider；LSP 侧先覆盖诊断/补全/hover/跳转/符号/重命名/格式化，semantic tokens、inlay hints、code lens 放 P2 后段。

## 8. 最小垂直切片（推荐：LSP initialize + 诊断）

**选择与证据**：上游 `monaco-lsp-client` 只有一个命令策略测试，传输/同步/取消/重连均无 Dart 代码，`MON-SUP-02` 仍 `UNVERIFIED`；而编辑器侧 `MarkerService`、`Document.addContentListener` 与 `SemiCodeEditor.markers` 已存在，诊断是最短的端到端闭环。先打通它，后续每个 LSP provider 都是“加转换 + 加 feature”；内置语言也在同一 `MarkerService`/provider 接缝上落地。

- 交付文件：`lsp/framing/lsp_frame_codec.dart`、`lsp/json_rpc/json_rpc_connection.dart`、`lsp/transport/{lsp_transport,in_memory_lsp_transport,stdio_lsp_transport}.dart`、`lsp/lsp_client.dart`（initialize/initialized/shutdown/exit + 状态 + generation）、`lsp/lsp_capabilities_registry.dart`（最小：textDocumentSync、publishDiagnostics、pull diagnostic）、`lsp/document_sync/text_document_synchronizer.dart`、`lsp/features/lsp_diagnostics_feature.dart`、`lsp/text_document_registry.dart`、`language/lsp/lsp_converters.dart`、`language/lsp/lsp_diagnostics_binding.dart`（写 `MarkerService`）。测试同 §9；`tool/monaco_lsp/fake_lsp_server.dart` 提供可脚本化的 stdio server。
- 验收：in-memory 与真实 stdio 各跑通一次；`initialize` 参数/顺序匹配 `_lspclient_truth.cjs`；didOpen/didChange/didClose 次数与增量内容正确；`publishDiagnostics` 与 pull diagnostic 均落到 `MarkerService`（range/severity/message/code/source 与期望一致）；server 崩溃 → pending 失败 → 重启 → 重新 didOpen → 诊断恢复；`shutdown` 后进程退出、无 pending 泄漏；取消一个进行中的请求不会污染结果。**不含** tokenization 与内置语言服务。

## 9. 测试与参考管线

- **LSP 参考**：移植上游 `test/LspCommandPolicy.test.ts` 为 `test/monaco/lsp/lsp_command_policy_test.dart`；用 `_lspclient_truth.cjs`、`_sync_truth.cjs`、`_capreg_truth.cjs`、`_common_truth.cjs` 在 Monaco 检出上生成 canonical JSON，入库到 `test/monaco/lsp/reference/`（初始化参数、feature 顺序、坐标/枚举转换关系），Dart 测试只比这些可观察关系；采集脚本放 `tool/monaco_lsp/`（`tool/` 被 ignore，需 `git add -f`）。
- **LSP 协议/生命周期**：`test/monaco/lsp/` 单元测试——分帧（分片/粘包/超大/非法 header）、JSON-RPC（并发 id、错误、超时、`$/cancelRequest`、server request 未处理返回 -32601）、同步（增量/全量/版本/语言切换/关闭）、capabilities（动态注册/注销）、supervisor（崩溃退避、5 次耗尽、重启后重放 didOpen）。端到端：`FakeLspServer`（in-memory + stdio 两种），可选真实 `typescript-language-server`/`tsserver`（设环境变量启用，不存在则 skip 并登记，不伪装通过）。
- **内置语言参考**：扩展现有 WP0-B 管线（当前 harness 只打包 `monaco-editor-core/esm/vs/editor/editor.main.js` 与 `editor.worker.js`，语言 families 需补 `pageImports/pageSetup` 并额外 esbuild 打包 4 个 `x.worker.ts`，再让 `MonacoEnvironment.getWorker` 按 label 返回对应 worker；`src/languages/**` 经 `../../../editor` 解析到 `monaco-editor-core/esm/vs/editor/editor.api`，`vscode-*-languageservice` 已在 Monaco 检出 `node_modules`）——`tool/monaco_behavior/families/tokenization.mjs` 用真实 Monaco 0.57 对固定 fixture 生成 `monaco.editor.tokenize` 结果 → `test/monaco/behavior/reference/tokenization.json`；`tokenization_behavior_test.dart` 断言 token 区间与类型（颜色不在此断言）。`families/language_features.mjs` 采集真实 Monaco 诊断/补全/hover/符号/折叠的 canonical 结果 → `reference/{json,css,html}_language.json`；Dart 测试比 severity/range/code/message（message 按上游原样断言；若存在版本/区域差异先记录再决定归一化）与补全 label/kind/insertText/textEdit。fixture 与 worker 版本写入 reference 元数据。
- **服务级单测**：`test/monaco/language/builtin/{json,css,html}_service_test.dart`（解析/诊断/补全/折叠/格式化，用例取上游行为或由参考 JSON 派生）；tokenizer 测试覆盖跨行状态、注释、转义、未闭合、CRLF。
- **回归**：以上全部并入 `flutter test test/monaco`；`flutter analyze` 零新告警；`MONACO_BEHAVIOR_RUN_GAPS=1` 保持可运行。证据回填 `PORTING_MONACO_MANIFEST.json` 由实施任务另做（本设计不改 manifest）。

## 10. 分阶段任务与人日估算

| 阶段 | 内容（可独立合并/回退） | 验收 | 人日 |
|---|---|---|---:|
| P0 基础设施 | 删除/处置空 `packages/semi_code_editor_lsp`；`LanguageRegistry` 雏形；`tool/monaco_lsp` 与 `test/monaco/lsp` 骨架；参考管线扩展点 | 骨架测试可跑、`analyze` 通过 | 1–2 |
| P1 LSP 核心 + 垂直切片 | §8 全部；取消、超时、初步重启；命令策略移植 | §8 验收全过；fake stdio + in-memory | 3–5 |
| P2 LSP provider 适配 | completion/hover/signature/definition/references/documentSymbol/rename/formatting/codeAction/folding/selection；`SemiCodeEditor`/`Monaco` 接入；命令安全端到端 | 每个 feature 至少 1 个 fake server 测试 + 1 个真实 server（可选）e2e | 4–6 |
| P3 Tokenization | `TokenizationSupport`、Monarch 解释器、JSON tokenizer、3 个内置定义、主题映射、`SyntaxHighlighter` 抽象、`Monaco.tokenize/colorize` 接入 | 参考 tokenization 全过；跨行/CRLF/注释用例 | 3–4 |
| P4 CSS/HTML/JSON 服务 | 3 个语言服务 + 数据 + provider 绑定 + 诊断 debounce + 隔离 worker | 参考语言行为全过；CSS/HTML/JSON 各示例文档 | 4–6 |
| P5 TypeScript 策略 | TS tokenize/config/折叠/符号；LSP 配置化 TS server 接入；无 server 降级提示 | TS token 参考通过；真实/替身 server e2e（可 skip 有记录） | 1–2 |
| P6 集成与验收 | 4 语言 + LSP 的示例、默认注册清单、性能基线（大文件 tokenize/补全）、文档与可选包迁移 | WP8 语言/LSP 退出标准逐条有证据 | 1–2 |
| **合计** | | | **17–27** |

> WP8 计划总量 25–40 人日；其余 8–13 人日用于 standalone 平台项（`createWebWorker`/`colorizeElement`/`remeasureFonts`）、示例与发布。若 TS 改为纯 Dart 语义实现，需另加 8–12 人日且风险极高（见 §4.5）。

## 11. 风险与开放问题

| 风险 | 影响 | 缓解 |
|---|---|---|
| Monarch 解释器保真（JS RegExp、状态 next/prev、include 展开） | token 类型/区间与上游不一致 | 参考 JSON 逐例对比；正则必要时走 `oniguruma_dart`；P3 早失败则改 tmLanguage + 书面例外 |
| CSS/HTML/JSON 语言服务范围大（数据、格式化、schema、边界） | P4 超期或只做半套 | 按 provider 矩阵分级；先诊断/补全/hover/符号/折叠，颜色/格式化/重命名可分批；所有缺口登记，不称完整 |
| TS 语义无法在 Dart 等价 | D2 验收缺口 | 明确 LSP 外部 server 方案需用户确认；测试用真实/替身 server；无 server 降级且提示 |
| 上游 LSP client 自身缺取消/重连/退出 | 无可直接依赖的“等价行为” | 以 LSP 3.17 协议 + 现有 `_truth` 编排为准；新增行为写独立测试并在文档标注“上游未实现，本端补齐” |
| `Document` 无 URI、模型标识不统一 | 同步/诊断错配 | `TextDocumentRegistry` 单点映射；`MonacoModel.id` 即 uri；测试覆盖多模型与语言切换 |
| 增量同步/UTF-16/CRLF 与版本竞态 | 诊断偏移、server 状态错乱 | 版本随每次 change；请求前 flush；参考用例含 CRLF、emoji（UTF-16 代理对）、多变更批次 |
| 隔离与主线程一致性（诊断/取消/重启） | 旧结果覆盖新结果、泄漏 | generation/version 双重校验；`RestartPolicy` 复用；pending 清理测试 |
| `tool/` 与生成物不入库 | 参考无法复现 | 参考 JSON 入库 `test/`；工具按现有约定 `git add -f`；脚本固定 Monaco commit 与 npm 包版本 |
| Web/移动端无 `dart:io`/isolate/Node server | 平台能力不齐 | 条件导入 + in-process/WebSocket 降级；验收以桌面 VM 为主，Web/移动单列范围 |
| 主题 token 类型映射漂移 | 4 语言高亮颜色与现状不一致 | `token_theme.dart` 表驱动 + golden/快照测试；token 正确性优先于颜色 |
| 资源与包体（语法/数据、TS LSP 依赖） | 包体增大、移动端不可用 | 按需加载资源；数据压缩；TS 仅桌面可选 |

**待确认问题**：(1) TS 语义是否接受外部 LSP server（Node）依赖；若否，TS 验收降级为 tokenize/配置/语法能力。(2) 4 个内置语言是否允许分阶段关闭部分 provider（如颜色/格式化）后再补。(3) `Monaco.tokenize`/`colorize` 是否要求同步返回（现有 API 为同步；Monarch 可同步，TextMate 已同步，保持同步，隔离 worker 仅用于异步 provider）。(4) LSP server 的 `documentSelector` 是否需要支持 scheme/pattern（默认仅 languageId）。(5) 是否接受把 `packages/semi_code_editor_lsp` 作为 P6 迁移目标而非现在独立。

## 12. 本轮边界

本文件只产出架构设计；**未实现** §3–§9 的任何文件、接口、测试或资源，未运行实现验证，未修改 `lib/`、`test/`、审计文件或 `PORTING_MONACO_MANIFEST.json`。后续实施须按 §10 分阶段提交，并以 §9 的 Upstream 参考测试作为 `VERIFIED` 证据。
