# LSP 最小垂直切片（WP8-B）+ 语言功能 provider 桥（WP8-F）实现说明与测试地图

> 对应设计：`docs/monaco_wp8_lsp_builtin_design.md` §5、§8、§9
> 写范围：`lib/src/monaco/lsp/`、`test/monaco/lsp/`
> 未修改 `marker_service.dart`、`language/`、controller、UI、审计文件与 manifest。
> 以上写范围为 WP8-B/F/G 当时口径；wave150 的 §7.6 workspace symbol resolve 补齐同时改动 `lib/src/monaco/language/workspace_symbol.dart` 与 `test/monaco/language/workspace_symbol_cache_upstream_test.dart`。
> WP8-B（LSP 核心：分帧/JSON-RPC/传输/生命周期/同步/诊断）见 §1–§5；
> WP8-F（LSP → 现有 language provider 桥）见 §6。

> **当前验证（2026-12-31，wave187 后）**：`flutter test test/monaco/lsp` **312 passed / 0 failed**（wave187 无 LSP 变更，仍 312；305 → +7 为 wave152 builtin host 注册接线，见 §7.7）；`flutter test test/monaco` **25027 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave187.log`）；`test/monaco/audit_support/support_mapping_test.dart` **29 passed**（`LSP_CLIENT_MAPPING.json` stats `localTestFiles: 26` / `localTestCount: 312`）。下文 §6.6 / §7.5 中的 207 / 263 / 3868 / 4100 计数是 2026-12-16 WP8-F / WP8-G 当时的局部运行快照，**不是当前数字**；当时记录的 17 条失败随后续 wave 修复，当前这些测试全绿。

## 1. 范围

已交付（纯 Dart，无直接 Flutter import）：

- **分帧**：`LspFrameCodec` 增量解析/编码 `Content-Length` 帧（大小写不敏感 header、UTF-8 字节长度、`Content-Type`/未知 header 忽略、粘包/分片、非法 header/JSON/UTF-8/超长消息抛 `LspProtocolError`，默认 64 MiB 上限）。
- **JSON-RPC**：`JsonRpcMessage`（request/notification/response/error，sealed 类型）+ `JsonRpcConnection`：
  - 请求/响应按单调 id 关联；通知；server→client 请求；未处理请求回 `-32601`；handler 抛 `LspResponseError` 原样回错误、其他异常回 `-32603`。
  - 取消：`LspCancellationToken`（可 await 的一次性信号）触发后**立即**向 server 发 `$/cancelRequest` 并以 `LspRequestCancelled` 结束调用方；server 返回 `-32800` 也映射为 `LspRequestCancelled`。
  - 超时：默认 10s（`initialize` 15s、`shutdown` 2s 由 client 指定），到期发 `$/cancelRequest` 并以 `LspRequestTimeout` 失败；迟到响应按未知 id 丢弃。
  - 断开：`onExit` → 所有 pending 以 `LspServerExited` 失败；transport 流关闭 → `LspConnectionClosed`；协议错误 → 以 `LspProtocolError` 关闭；`onClosed` 暴露关闭原因，`pendingRequestCount` 可断言无泄漏。
- **传输**：`LspTransport` 接口；`InMemoryTransportPair`（测试/进程内 fake server）；`StdioLspTransport`（`dart:io` 子进程，stderr 转 logger，退出码/`hasExited`）。`stdio` 不进 `lsp.dart` barrel（避免 Web 编译引入 `dart:io`），由 VM/桌面宿主显式 import。
- **生命周期**：`LspClient`：`initialize`（15s 超时）→ `initialized` → 文档同步/诊断 → `shutdown`（2s 超时；失败也继续 `exit`）→ `exit` → 关闭 transport → 清 marker；状态机 `stopped/starting/running/restarting/stopping/failed`，`onStateChanged` 广播流；`generation` 每次成功连接递增。
- **重连**：意外退出/断开后清 marker、停同步、失败 pending；按 `LspRestartPolicy`（默认 `[0.5, 1, 2, 4, 8]s`，最多 5 次）以 `restarting → running/failed` 重连；成功重连后重新 `initialize/initialized`，对仍跟踪的文档按当前版本/文本重放 `didOpen`；耗尽后 `failed`，`restart()` 或 `start()` 可恢复；`restart()` 在 `running` 时先优雅 `shutdown`。
- **文档同步**：`TextDocumentRegistry`（`track/untrack/setLanguageId`，原 URI 保留、查找大小写不敏感、open/close/language 事件）+ `TextDocumentSynchronizer`：
  - 仅 `initialize` 成功且读到 `textDocumentSync` 后开始；重连后重放 `didOpen`。
  - `didOpen {uri, languageId, version, text}`；`didChange` 支持 **incremental**（`range` + `rangeLength` + `text`；批内多变更按 offset 降序发送，保证 LSP 顺序应用与 `Document` 的 pre-batch range 语义一致）与 **full**（仅 `text`）；`didClose`；语言切换发 `didClose` 再 `didOpen`；`didSave` 不发。
  - 同步模式来自 `textDocumentSync`（数字 0/1/2 或 options `{openClose, change}`）。
- **诊断**：`LspDiagnosticsFeature` 解析 `textDocument/publishDiagnostics`（单个坏诊断跳过、整体坏 payload 丢弃不误清 marker）；`LspDiagnostic` 保留完整 LSP 字段（`tags/relatedInformation/data`）并可 `toMarkerData()`；`LspDiagnosticsBinding` 写入现有 `MarkerService`（owner `lsp:<clientId>`，key 为跟踪的 `Document`；空列表清除；未知/已关闭 URI 丢弃；`version` 小于文档当前版本视为过期丢弃）。`LspClient` 在文档关闭与断开/关闭时清理本 client 的 marker。
- **server→client 默认处理**：`workspace/configuration`（按 `items` 逐项返回宿主 `configurationProvider` 或 null）、`workspace/applyEdit`（`{applied:false, failureReason:'not supported'}`）、`client/registerCapability`/`unregisterCapability`（回 `null` 并记录日志）、`window/showMessage`（回调 `onShowMessage`）、`window/logMessage`（logger）、`$/progress`/未知通知忽略。

不在 WP8-B 切片（见 §5）：LSP provider features（completion/hover/…）、pull diagnostics（`textDocument/diagnostic`）、动态注册分发、22 feature 的 capabilities registry、命令策略、WebSocket/Web 传输、内置语言 worker、UI/controller 集成。

> **WP8-F 增补**：provider 桥已在同一写范围内实现（completion/hover/definition 族/references/rename/documentSymbols/foldingRanges/formatting/rangeFormatting/codeAction/signatureHelp/documentHighlight/selectionRange/documentLinks/onTypeFormatting），详见 §6。
>
> **WP8-G 增补**：§7 在同一写范围内补齐 codeLens（+ resolve + refresh 事件）、inlayHint（+ resolve）、semanticTokens（full/delta/range）、documentColor（+ colorPresentation）、linkedEditing、documentLink/completionItem/codeAction resolve、workspace/symbol（resolve 于 wave150 补齐，见 §7.6）、workspace/executeCommand（基础 `LspCommandPolicy`）与 pull diagnostics（`textDocument/diagnostic` 请求/解析，未接 MarkerService 自动调度）。§6 中“未实现 resolve/pull/命令策略”的旧说明以 §7 为准。动态注册、UI/controller 接入仍未做。

## 2. 文件

```text
lib/src/monaco/lsp/
  lsp.dart                                 完整 barrel（依赖 Document 层）
  protocol.dart                            纯协议子 barrel（零 Flutter 传递依赖，可跑 plain Dart VM）
  lsp_errors.dart                          LspException 体系 + JsonRpcErrorCodes
  lsp_disposable.dart                      typedef LspDisposable
  lsp_cancellation.dart                    LspCancellationToken(Source)
  lsp_capabilities.dart                    客户端 capabilities/initialize params、textDocumentSync、ServerCapabilities
  lsp_converters.dart                      LspPosition/LspRange、0/1-based 换算、severity 映射
  text_document_registry.dart              URI ↔ Document/languageId
  lsp_client.dart                          LspClient / Options / RestartPolicy / State / ShowMessage
  framing/lsp_frame_codec.dart
  json_rpc/json_rpc_messages.dart
  json_rpc/json_rpc_connection.dart
  transport/lsp_transport.dart
  transport/in_memory_lsp_transport.dart
  transport/stdio_lsp_transport.dart       VM/桌面专用（不进 barrel）
  document_sync/text_document_synchronizer.dart
  diagnostics/lsp_diagnostics.dart
  diagnostics/lsp_diagnostics_binding.dart
  features/lsp_diagnostics_feature.dart
  features/lsp_language_types.dart         适配类型：LspFeatureException/LspCommand/LspWorkspaceEdit/
                                           LspCompletionItem/LspCompletionResult/LspCodeAction/
                                           LspLanguageFeature
  features/lsp_language_converters.dart    纯转换函数：LSP JSON → 现有 language/ 类型与适配类型
  features/lsp_language_features.dart      LspLanguageFeatures + 各 provider（+ 富结果方法）
  features/lsp_language_feature_binding.dart  LspLanguageServiceSet + LspLanguageFeatureBinding
```

`protocol.dart` 导出：framing、JSON-RPC、transport 接口 + 内存 transport、errors、cancellation、disposable、capabilities、converters、`LspDiagnostic`、`LspDiagnosticsFeature`。`test/monaco/lsp/support/fake_stdio_server.dart` 仅 import 它并实际用 `dart run` 启动，证明该子集可脱离 Flutter 运行。

最小使用示例：

```dart
final MarkerService markers = MarkerService();
final LspClient client = LspClient(
  id: 'dart',
  createTransport: () async => StdioLspTransport(
    executable: 'dart',
    arguments: ['run', 'path/to/server.dart'],
  ),
  markerService: markers,
  logger: (String m) => debugPrint(m),
);
client.trackDocument('file:///project/main.dart', 'dart', document);
await client.start();          // initialize → initialized → didOpen
final Object? hover = await client.request('textDocument/hover', params: {...});
// 诊断自动写入 markers，owner = 'lsp:dart'
await client.shutdown();       // shutdown → exit → close
```

## 3. 测试与运行

```bash
flutter test test/monaco/lsp
flutter analyze lib/src/monaco/lsp test/monaco/lsp
flutter test test/monaco
```

| 测试文件 | 覆盖 |
|---|---|
| `lsp_frame_codec_test.dart` | 编码（UTF-8 字节长度）、粘包/逐字节分片、大小写 header/Content-Type/未知 header、非法 header/缺 Content-Length/重复冲突/坏 JSON/非对象/坏 UTF-8/超长消息/超长 header、reset |
| `json_rpc_messages_test.dart` | request/notification/response/error 往返、null result、字符串 id、错误 data、非法消息形状 |
| `json_rpc_connection_test.dart` | 并发请求 id 关联、通知双向、server→client 请求（含 async/`LspResponseError`/普通异常/-32601）、错误响应与 `-32800` 映射、超时 + `$/cancelRequest` + 迟到响应、取消立即返回且不污染其他请求、已取消 token 不发送、server crash/close/原始 transport close、协议错误关闭、关闭后调用抛错 |
| `lsp_capabilities_test.dart` | 客户端 capabilities、`initialize` 参数、`textDocumentSync` 数字/options/缺省、`LspServerCapabilities` |
| `text_document_registry_test.dart` | track/untrack/setLanguageId、大小写查找、重复 track、监听器 disposer、dispose |
| `text_document_synchronizer_test.dart` | 增量 sync（插入/多行替换/批内多变更/emoji UTF-16/版本）、full sync、无 capability 不发送、openClose-only、options `{change:2}`、启动前编辑后 didOpen 版本、start 后打开/关闭/重开、语言切换 didClose+didOpen、关闭后不再发送、服务端 shadow 文本与 `Document.getValue()` 一致 |
| `lsp_converters_test.dart` | 坐标/范围双向换算、severity 双向映射、`LspDiagnostic` 解析/字段保留/错误输入、`MarkerData` 映射 |
| `lsp_diagnostics_test.dart` | publish 解析（空列表/缺省/坏条目跳过/坏 payload）、`MarkerService` 绑定（owner、大小写 URI、未知/关闭文档、空清除、替换、过期版本、无版本、`clearForDocument/clearAll` 只清本 owner） |
| `lsp_client_test.dart` | 正常 initialize/params/顺序/状态流；initialize 错误/超时/transport 工厂失败；`publishDiagnostics` 端到端 → marker → 清空/关闭；多文档隔离；过期版本；server→client 默认请求/通知；client.request 错误/超时/取消；优雅 shutdown（顺序、marker 清理、重启后重放 didOpen）、shutdown 超时、shutdown during start、重复 shutdown；crash → pending 失败 → 重连 → didOpen 重放 → 诊断恢复；重试耗尽 → `failed` → `restart()` 恢复；禁用重连 → `failed` → `start()` 恢复 |
| `lsp_client_stdio_test.dart` | **真实子进程** `StdioLspTransport` + `fake_stdio_server.dart`：initialize、didOpen 诊断、增量 didChange 清诊断、请求/错误/未知方法、shutdown 后子进程退出；无 Dart 可执行文件时 `skip` 并说明原因，不伪装通过 |
| `lsp_language_converters_test.dart` | 纯转换（29 条）：CompletionItemKind 表/快照/snippet 展开/InsertReplaceEdit/旧 range/CompletionList 与数组/坏条目跳过；Hover MarkupContent/MarkedString/数组/空/坏 payload；Location 与 LocationLink（targetSelectionRange 回退）；WorkspaceEdit changes + documentChanges（version、资源操作计数、坏编辑跳过）；prepareRename Range/{range,placeholder}/defaultBehavior true|false；DocumentSymbol 层级 + SymbolInformation URI 过滤 + kind 名称；FoldingRange +1 与 kind；CodeAction/Command/富投影；SignatureHelp 参数偏移+clamp；DocumentHighlight；SelectionRange parent 链；DocumentLink；FormattingOptions |
| `lsp_language_features_test.dart` | 桥生命周期与结果契约（13 条）：initialize 前 provider 返回 null 且不发请求、initialize 成功后可用、didOpen/didChange 版本 0→1 与 URI、initialize 失败后不可用、shutdown 后返回 null 不发请求；未跟踪文档 → null；uriResolver 覆盖；预取消/请求中取消（`$/cancelRequest` + 返回 null）/server `-32800` → null；server error → `LspFeatureException`+code；超时（`requestTimeout` 覆盖）→ `LspRequestTimeout`+`$/cancelRequest`；请求中 shutdown → 包装 `LspConnectionClosed`；server crash；文档变更后迟到响应丢弃（版本守卫） |
| `lsp_language_providers_test.dart` | 每个 provider 的端到端（24 条）：真实 fake server 上的 method/params（URI/position/range/newName/includeDeclaration/options/context/ch）与响应转换；completion snippet+InsertReplaceEdit+富字段；hover；definition/declaration/implementation/typeDefinition/references；rename（本地/工作区/prepareRename 变体/无 prepareProvider 不发请求）；documentSymbols（层级 + SymbolInformation 过滤）；foldingRanges；formatting/rangeFormatting/onTypeFormatting；codeAction（投影 + 富结果 + triggerKind 2）；signatureHelp；documentHighlight；selectionRange；documentLinks；空/null/坏响应/server error 边界 |
| `lsp_language_binding_test.dart` | 注册生命周期（9 条）：initialize 后才注册、shutdown 注销、运行中 attach 立即注册、detach 注销/可重 attach、initialize 失败不注册、崩溃重连后重新注册并可继续服务；按已跟踪文档语言动态注册/注销/语言切换；显式 selector 固定注册；LSP priority 100 排在内置 provider 前；capability 门控；`requireServerCapability:false` 全量注册 |
| `lsp_language_service_integration_test.dart` | 通过现有 `*Service` 的完整链路（3 条）：HoverService/CompletionService/DefinitionService/DeclarationService/ImplementationService/TypeDefinitionService/ReferenceService；RenameService（provideRename/prepareRename）/DocumentSymbolService/FoldingRangeService（过滤）/DocumentFormattingService/DocumentRangeFormattingService；CodeActionService/SignatureHelpService/DocumentHighlightService/SelectionRangeService/DocumentLinkService/OnTypeFormattingService；断言注册后的服务结果与请求参数 |
| `lsp_language_features_stdio_test.dart` | **真实子进程** `StdioLspTransport` + `fake_stdio_server.dart`（新增 hover/completion/definition 响应）：桥的 hover（位置回显 range）、completion（snippet 展开 + 位置回显 filterText）、definition（URI 回显）跨真实管道；无 Dart 时 `skip` |
| `support/fake_lsp_server.dart` | 基于真实 `JsonRpcConnection` 的进程内 fake server + `FakeLspServerHarness`（每次重连新建 server）+ 方法/参数记录 |
| `support/lsp_language_test_support.dart` | `allFeatureCapabilities`/`registerDefaultBridgeHandlers`（全部桥方法的默认响应）/`startBridge`/`BridgeFixture`/`captureThrown` |
| `support/fake_stdio_server.dart` | 纯 Dart 子进程 fake server；WP8-F 增补 hover/completion/definition 响应与 capability |
| `support/lsp_test_utils.dart` | `pumpLsp`/`waitFor`/`StateRecorder`/`applyLspContentChanges`（服务端 shadow 校验） |

## 4. 与 `monaco-lsp-client`（上游 0.57）的设计差异

上游依据：`monaco-editor/monaco-lsp-client/src/adapters/{LspClient,LspCapabilitiesRegistry,TextDocumentSynchronizer}.ts`、`languageFeatures/LspDiagnosticsFeature.ts`、`common.ts`。

1. **初始化编排**：上游 `MonacoLspClient._init()` 为 `initialize({processId:null, capabilities, rootUri:null})` → `initialized({})` → `setServerCapabilities`（随后 22 个 feature 的 capability handler 启动同步）；本实现为 `initialize` → `initialized({})` → `synchronizer.start(serverCapabilities.textDocumentSync)`。顺序一致，但没有 22 个 feature 的构造/注册。`initialize` 参数增加可选 `clientInfo`、`rootUri`（默认仍为 `null`）、`initializationOptions`；不发送 `workspaceFolders`（capability 声明 false）。
2. **无 `LspCapabilitiesRegistry`/动态注册**：本实现从静态 `capabilities.textDocumentSync` 启动同步，客户端 capabilities 声明 `dynamicRegistration:false`；`client/registerCapability`/`unregisterCapability` 仅确认 `null`+日志，不做 handler 分发。上游声明 `dynamicRegistration:true` 并在 `textDocument/didChange` 注册后才启动同步。
3. **取消/超时/重连是上游缺口，本端补齐**：上游 feature 回调虽收 `CancellationToken` 但不发 `$/cancelRequest`，`LspClient` 无 `dispose/exit/reconnect`；本实现增加 `LspCancellationToken`→`$/cancelRequest`、每请求超时、`LspRestartPolicy` 退避重连与显式 `restart()`。
4. **`LspClient` 同时承担设计中的 supervisor 职责**：未单独建 `LspClientSupervisor`；状态机为 `running → restarting → running/failed`（重连尝试期间保持 `restarting`，不经过 `starting`），正常路径 `stopped → starting → running → stopping → stopped`。`onStateChanged` 为广播 `Stream`，对应设计的 `onDidChangeState`。
5. **URI 大小写**：上游 `TextDocumentSynchronizer` 把 `uri.toLowerCase()` 后的值发给 server；本实现查找/比较用小写 key，但 `didOpen/didChange/didClose` 与 `TextDocumentEntry.uri` 保留原始 URI。
6. **诊断 owner**：上游固定 `'lsp'`；本实现 `lsp:<clientId>`（按设计 §5.6，避免多 client 互清，并与 `builtin:<lang>` 隔离）。
7. **诊断转换**：上游 `toDiagnosticMarker` 把数字 `code` 转字符串、并映射 `tags/relatedInformation`；本实现 `MarkerData` 无 tags/relatedInformation 字段，因此只在 `LspDiagnostic` 上保留这些字段，`MarkerData.code` 保留原始 `int`/`String`。severity 缺省/未知→error 与上游一致。
8. **过期诊断**：本实现按 publish 的 `version` 丢弃 `version < document.getVersionId()` 的诊断；上游没有版本校验。
9. **配置请求默认值**：设计写 `workspace/configuration` 默认返回 `[]`；本实现按请求 `items` 返回等长 `null` 列表（可选 `configurationProvider`），避免真实 server 按索引取值越界。
10. **`TextDocumentRegistry` 独立于 `MonacoModelService`**：设计写监听 `MonacoModelService`（`uri=model.id`）。该服务位于 `standalone/`（Flutter/UI 层，且不在写范围），因此本实现提供纯 Dart 的 `track(uri, languageId, document)`/`LspClient.trackDocument`，由宿主/facade 桥接；`Document` 无 URI 的问题由本层解决。
11. **Pull diagnostics**：WP8-B/F 只实现 push；WP8-G 在桥层新增 `LspLanguageFeatures.pullDiagnostics`（`textDocument/diagnostic`、`previousResultId`、`full/unchanged/relatedDocuments`），但尚未接入 `MarkerService` 自动 debounce 调度（见 §7）。
12. **`openClose` 缺省**：options 对象未给 `openClose` 且 `change != 0` 时默认 `true`（LSP 规范默认 false）；显式 `openClose:false` 被尊重。理由：只声明 `change:2` 的 server 无法在没有 `didOpen` 的情况下跟踪文档；作为书面偏差记录。
13. **同步触发语义**：上游在 `textDocument/didChange` capability 出现时启动；本实现按静态 `textDocumentSync` 启动，`textDocumentSync` 缺失/0 时不发送任何文档通知（`openClose` 单独为 true 时只发 open/close）。

## 5. 与设计文档的偏差与未完成项

- **落位**：设计把转换函数放 `language/lsp/lsp_converters.dart`、诊断绑定放 `language/lsp/lsp_diagnostics_binding.dart`；本任务写范围仅 `lib/src/monaco/lsp/`，因此实际在 `lsp/lsp_converters.dart` 与 `lsp/diagnostics/lsp_diagnostics_binding.dart`。后续适配层可直接 re-export 或迁移。
- **零 Flutter import**：`lib/src/monaco/lsp/` 所有文件无直接 Flutter import；`protocol.dart` 子集传递闭包也零 Flutter，已用 plain `dart run` 子进程验证。但 `document_sync`、`diagnostics/lsp_diagnostics_binding.dart`、`lsp_client.dart`、`text_document_registry.dart` 依赖 `Document`，而 `Document` → `SemiLogger` → `package:flutter/foundation.dart`（既有代码，不在写范围），因此完整 `lsp.dart` barrel 不能直接跑在 plain Dart VM。若要把整个 LSP 核心整体迁入独立包，需要先让 `Document`/`SemiLogger` 去 Flutter 化或让 registry/sync 依赖接口。
- **取消令牌**：未复用 `language_features.dart` 的 `CancellationToken`（仅有 `isCancelled` 轮询字段、无监听回调，无法立即发 `$/cancelRequest`）；新增 `LspCancellationToken`/`LspCancellationTokenSource`。适配层可将既有 token 轮询桥接到它。
- **未完成**：22 个 provider feature 与 `LspServerCapabilities` 的完整类型化；`LspCapabilitiesRegistry` 动态注册/注销分发；pull diagnostics（`textDocument/diagnostic`、`previousResultId`、`relatedDocuments`）；`workspace/applyEdit` 本地应用；`LspCommandPolicy`/`LspCommands`；WebSocket/Web Worker 传输与条件导入；`LanguageRuntime`/`LspClientSupervisor` 独立类；`MonacoModelService` 自动跟踪；UI/controller/`SemiCodeEditor` 注入；内置语言 worker（独立任务）；真实 `typescript-language-server`/`tsserver` e2e（未安装时未启用）。


## 6. 语言功能 provider 桥（WP8-F）

> 写范围仍为 `lib/src/monaco/lsp/`、`test/monaco/lsp/`；未修改 `language/`、controller、UI、审计文件与 manifest。
> 设计落位（§5.4）把转换函数放 `language/lsp/`；本任务写范围仅 `lsp/`，因此全部落在 `lsp/features/`，后续适配层可直接 re-export 或迁移。

### 6.1 文件与导出

```text
lib/src/monaco/lsp/features/
  lsp_language_types.dart            适配类型 + LspLanguageFeature + LspFeatureException
  lsp_language_converters.dart       纯 LSP JSON → 现有 language/ 类型 / 适配类型
  lsp_language_features.dart         LspLanguageFeatures（请求/取消/超时/URI/版本/能力）+ 18 个 provider
  lsp_language_feature_binding.dart  LspLanguageServiceSet + LspLanguageFeatureBinding（注册生命周期）
```

全部从 `lsp.dart` 导出；**不加入 `protocol.dart`**（桥依赖 `Document` → `language/` → Flutter，不满足纯协议子集零 Flutter 传递依赖的约束）。

最小使用示例：

```dart
final features = LspLanguageFeatures(client: client);
final services = LspLanguageServiceSet(
  completion: completionService, hover: hoverService,
  definition: definitionService, rename: renameService, /* … */
);
final binding = LspLanguageFeatureBinding(
  features: features, services: services, priority: 100,
)..attach();                       // 跟随 client 状态与已跟踪文档
await client.start();              // initialize 成功后自动注册，shutdown/failed 时自动注销
// 宿主也可直接调用 provider：
final hover = await features.hover.provideHover(model, const Position(1, 7), token);
```

### 6.2 覆盖的 provider

| 功能 | LSP 方法 | 现有 provider 接口 | 富结果/适配方法（补现有接口缺口） |
|---|---|---|---|
| completion | `textDocument/completion` | `CompletionProvider` + `CompletionTriggerCharacterProvider` | `provideCompletion` → `LspCompletionResult` |
| hover | `textDocument/hover` | `HoverProvider` | — |
| definition | `textDocument/definition` | `DefinitionProvider` | — |
| declaration | `textDocument/declaration` | `DeclarationProvider` | — |
| implementation | `textDocument/implementation` | `ImplementationProvider` | — |
| typeDefinition | `textDocument/typeDefinition` | `TypeDefinitionProvider` | — |
| references | `textDocument/references` | `ReferenceProvider`（`includeDeclaration`） | — |
| rename | `textDocument/rename` + `textDocument/prepareRename` | `RenameProvider` + `RenamePrepareProvider` | `provideRenameWorkspaceEdit` → `LspWorkspaceEdit` |
| documentSymbols | `textDocument/documentSymbol` | `DocumentSymbolProvider` | — |
| foldingRanges | `textDocument/foldingRange` | `FoldingRangeProvider` | — |
| formatting | `textDocument/formatting` | `DocumentFormattingProvider` | — |
| rangeFormatting | `textDocument/rangeFormatting` | `DocumentRangeFormattingProvider` | — |
| onTypeFormatting | `textDocument/onTypeFormatting` | `OnTypeFormattingEditProvider` | — |
| codeAction | `textDocument/codeAction` | `CodeActionProvider` | `provideCodeActionsDetailed` → `List<LspCodeAction>` |
| signatureHelp | `textDocument/signatureHelp` | `SignatureHelpProvider` | — |
| documentHighlight | `textDocument/documentHighlight` | `DocumentHighlightProvider` | — |
| selectionRange | `textDocument/selectionRange` | `SelectionRangeProvider` | — |
| documentLink | `textDocument/documentLink` | `DocumentLinkProvider` | — |

### 6.3 生命周期与请求语义

- **注册**：`LspLanguageFeatureBinding.attach()` 监听 `client.onStateChanged` 与 `client.documents` 的 open/close/language 事件；仅当 `client.isRunning`（`initialize` 成功且完成 `initialized`/`didOpen`）时注册，进入 `restarting/failed/stopping/stopped` 时全部注销；重连成功后按新 capabilities 重新注册。`sync()` 幂等，运行中 attach 立即注册，`detach()` 注销并取消监听。
- **语言选择**：默认按 `client.documents` 中当前跟踪文档的 `languageId` 分别注册 `LanguageSelector.language(id)`，随 track/untrack/语言切换更新；传入 `selector` 时固定使用该 selector。
- **能力门控**：默认只注册 `InitializeResult.capabilities` 中对应 capability 非 `null`/非 `false` 的 feature（`requireServerCapability: false` 可关闭）；`renameProvider.prepareProvider` 单独门控 `prepareRename`。
- **优先级**：默认 `100`（设计 §4.4：LSP 100、内置 0），同语言下先于内置 provider 被服务查询。
- **URI 映射**：`LspLanguageFeatures.uriForDocument` 优先 `uriResolver`，否则在 `client.documents` 中按 `Document` 同一实例查找；未跟踪文档 → `null` 且不发请求。请求保留注册时的原始 URI 拼写（不做小写化）。
- **版本**：`didOpen`/`didChange` 由 `TextDocumentSynchronizer` 携带 `version`；LSP 位置请求本身不带版本，桥在请求前捕获 `Document.getVersionId()`，响应返回时版本已变化则丢弃结果（返回 `null`）；`WorkspaceEdit.documentChanges` 的 `textDocument.version` 保留在 `LspWorkspaceTextEdit.version`。
- **取消**：现有 `CancellationToken` 只能轮询，桥每 `cancellationPollInterval`（默认 2ms）轮询并转发到 `LspCancellationToken`，从而立即发送 `$/cancelRequest` 并让调用返回 `null`；已取消 token 不发请求；server 返回 `-32800` 也返回 `null`。
- **结果契约**：未运行/未跟踪/预取消/请求中取消/stale → `null`；server 返回 JSON `null` → `null`；空数组 → 空结果（`[]`、空 `CompletionList`）；hover 空 contents、signatureHelp 无签名 → `null`；server error、超时、连接关闭、不可转换响应 → `LspFeatureException`（`method` + `cause`，`errorCode` 暴露 JSON-RPC code）。现有 `*Service` 会捕获 provider 异常并继续，等价于“无结果”。
- **server→client**：沿用 `LspClient` 的现有处理（`workspace/configuration`、`workspace/applyEdit` 回 `applied:false`、`client/registerCapability`/`unregisterCapability` 回 `null`、`window/showMessage`/`logMessage`、`$/progress` 忽略）；本桥不新增 server→client 请求。

### 6.4 与现有 `language/` 接口的偏差与缺口处理

1. **CompletionItem**：无 snippet 标志、`additionalTextEdits`、`command`、`preselect`、`tags`、`insertTextRules`、`insert`/`replace` 双区间、`labelDetails`。桥把 snippet（`insertTextFormat:2`）用现有 `SnippetParser` 展开为纯文本（与内置 JSON provider 相同近似），`range` 取替换区间（`textEdit.range`/`replace`/旧 `range`）；其余字段保留在 `LspCompletionItem`/`LspCompletionResult`。LSP `Unit(11)`、`Color(16)` 在 Dart 枚举中无对应项，映射为 `value`。请求不发送 `completion context`（接口无 trigger kind/character）；`triggerCharacters` 来自 `completionProvider` capability；`completionItem/resolve` 见 §7。
2. **Hover**：`MonacoHover.contents` 是单一字符串；`MarkedString` 对象转为围栏代码块（` ```lang `），数组用空行连接，`MarkupContent.kind` 被忽略（宿主按 markdown/纯文本渲染）；空 contents 返回 `null`。
3. **Location**：`MonacoLocation` 只有一个 `range`、`uri` 可空；`LocationLink` 取 `targetUri` + `targetSelectionRange`（缺失时回退 `targetRange`），`originSelectionRange`/`targetRange` 丢弃（VS Code 导航同样以 `targetSelectionRange` 作为落点；上游 monaco-lsp-client 同时保留两个 range）。
4. **DocumentSymbol**：无 URI、`tags` 字段；`SymbolInformation[]` 形态按请求文档 URI（大小写不敏感）过滤，跨文件符号丢弃；`tags`/`containerName` 丢弃；`kind` 用 lowerCamelCase 字符串（`function`/`class`/`enumMember`/`typeParameter`…，与仓库既有内置 provider 的 lowerCamel 风格一致）。
5. **FoldingRange**：`startLine/endLine` +1（0-based inclusive → 1-based inclusive，与上游一致）；`kind` 仅映射 `comment`/`imports`/`region`，其余为 `null`；`startCharacter`/`endCharacter`/`collapsedText` 丢弃。
6. **Formatting options**：现有格式化 provider 不接收 options；桥在 `LspLanguageFeatureOptions.formattingOptions` / `formattingOptionsFor(model)` 提供，仅发送 `tabSize`/`insertSpaces`（与上游一致）；`trimTrailingWhitespace`/`insertFinalNewline`/`trimFinalNewlines` 不发送。`onTypeFormatting` 的 `ch` 与 options 来自接口参数；触发字符取自 `documentOnTypeFormattingProvider.firstTriggerCharacter`/`moreTriggerCharacter`。
7. **WorkspaceEdit / Rename / CodeAction**：`MonacoTextEdit` 无 URI，`RenameProvider`/`CodeActionProvider` 只能返回当前文档的编辑；桥在现有接口上过滤到当前文档，跨文件编辑、`documentChanges` 的 `version`、`CreateFile/RenameFile/DeleteFile` 资源操作（只计数、不执行）保留在 `LspWorkspaceEdit`。`CodeAction` 的 `command` 只保留 id，`arguments` 与 `data` 保留在 `LspCodeAction`/`LspCommand`；`disabled.reason` → `disabled`；`context` 固定 `diagnostics: []` + 可配置 `triggerKind`（默认 1 Invoked）；`codeAction/resolve` 见 §7。
8. **prepareRename**：`null` 结果返回 `null`（服务/宿主回退默认行为，与上游 `resolveRenameLocation` 返回 null 一致）；`{defaultBehavior:true}` → 空 `RenamePrepareResult()`；`{defaultBehavior:false}` → 带通用 `rejectReason`（接口无布尔字段）；仅 server 声明 `renameProvider.prepareProvider:true` 时才发请求。
9. **SignatureHelp**：无 `context`；参数 `label: [start,end]` 按签名 label 切片，非法偏移保留原始拼写；`activeSignature`/`activeParameter` 钳制到有效范围；无签名 → `null`。
10. **SelectionRange**：每个位置一条 parent 链（内→外）；坏条目 → 空链（保持与 positions 对齐，由 `SelectionRangeService` 自行校验）；无 `provideSelectionRanges` 之外的 smart-select 逻辑。
11. **DocumentLink**：现有 `MonacoDocumentLink` 投影丢弃 `data`；`documentLink/resolve` 见 §7。
12. **DocumentHighlight**：不再实现 `TextualDocumentHighlightProvider`；由 `DocumentHighlightService` 的默认/合并模式决定是否使用 LSP 结果。

### 6.5 未完成/未覆盖

- 22 feature 中未桥接（截至 WP8-F；WP8-G 已补齐 `codeLens`、`inlayHint`、`semanticTokens`、`documentColor`、`linkedEditing`、各 resolve、`workspace/symbol`、`workspace/executeCommand` 与 pull diagnostics 请求/解析，见 §7）。
- `LspCommand` 仅作为数据返回（`command` + `arguments`），不自动执行；基础 `LspCommandPolicy` 见 §7。
- 桥不做请求去重/防抖/排队：`restarting` 期间的新调用直接返回 `null`；不缓存结果。
- 未修改 `language/`、controller、UI；宿主/运行时（`LanguageRuntime`、`SemiCodeEditor` 注入、`MonacoModelService` 自动跟踪）仍需后续任务接入。
- 内置语言（CSS/HTML/JSON/TS）与 worker 仍属其他任务。

### 6.6 验证记录

```bash
flutter analyze lib/src/monaco/lsp test/monaco/lsp   # No issues found
flutter test test/monaco/lsp                         # 207 tests passed（原 128 + 新增 79；2026-12-16 WP8-F 快照）
flutter test test/monaco                             # 3868 passed, 118 skipped（2026-12-16 WP8-F 快照）
```

新增 79 条测试：`lsp_language_converters_test.dart` 29、`lsp_language_providers_test.dart` 24、`lsp_language_features_test.dart` 13、`lsp_language_binding_test.dart` 9、`lsp_language_service_integration_test.dart` 3、`lsp_language_features_stdio_test.dart` 1（真实子进程，无 Dart 时 skip）。

## 7. WP8-G：LSP provider 桥扩展（codeLens / inlayHint / semanticTokens / documentColor / linkedEditing / resolve / workspace / pull diagnostics）

> 写范围仍仅 `lib/src/monaco/lsp/`、`test/monaco/lsp/`；未修改 `language/`、controller、UI、审计/manifest。
> 本节补充 §6 之后新增的能力；§6 中“未实现 resolve/pull/命令策略”的说明以本节为准。

### 7.1 新增文件与导出

```text
lib/src/monaco/lsp/
  lsp_refresh.dart                      LspServerRefreshKind（workspace/{codeLens,inlayHint,semanticTokens,diagnostic}/refresh）
  lsp_command_policy.dart               LspCommandPolicy / LspCommandKind / LspResolvedCommand / isLspCommandUri
  features/lsp_extended_providers.dart  （part of lsp_language_features.dart）新增 provider 实现
```

`lsp.dart` 新增导出 `lsp_command_policy.dart`、`lsp_refresh.dart`；`lsp_extended_providers.dart` 是 `lsp_language_features.dart` 的 `part`，不单独导出。`LspLanguageFeatures` 新增字段：

`codeLenses`、`inlayHints`、`semanticTokens`、`documentColors`、`linkedEditing`、`workspaceSymbols`，以及刷新流 `onDidChangeCodeLens` / `onDidChangeInlayHints` / `onDidChangeSemanticTokens` / `onDidChangeDiagnostics`。

`LspLanguageFeature` 枚举新增：`codeLens`、`inlayHint`、`semanticTokens`、`documentColor`、`linkedEditing`、`workspaceSymbol`、`executeCommand`、`pullDiagnostics`。`LspLanguageFeatureOptions` 新增 `allowedLocalCommands`、`localCommandHandler`（均为可选，保持兼容）。

`LspLanguageServiceSet` 新增可选服务：`codeLenses`、`inlayHints`、`semanticTokens`、`rangeSemanticTokens`、`documentColors`、`linkedEditing`、`workspaceSymbols`；`LspLanguageFeatureBinding` 按 capability 自动注册/注销。`DocumentLinkService` 没有 resolve 接口，`LspDocumentLinkProvider` 额外暴露 `provideDocumentLinksDetailed`/`resolveDocumentLink`；`DocumentColorService` 没有 colorPresentation 接口，`LspDocumentColorProvider` 额外暴露 `provideColorPresentations`。

### 7.2 覆盖矩阵

| 功能 | LSP 方法 | 现有接口映射 | 富结果 / 适配方法 |
|---|---|---|---|
| codeLens | `textDocument/codeLens`、`codeLens/resolve` | `CodeLensProvider` + `CodeLensResolveProvider`（`MonacoCodeLens`/`MonacoCommand`） | `provideCodeLensesDetailed` → `List<LspCodeLens>`；`resolveCodeLensDetailed`；`onDidChangeCodeLens` |
| inlayHint | `textDocument/inlayHint`、`inlayHint/resolve` | `InlayHintProvider`（`MonacoInlayHint`） | `provideInlayHintsDetailed` → `List<LspInlayHint>`；`resolveInlayHint`；`onDidChangeInlayHints` |
| semanticTokens | `textDocument/semanticTokens/full`、`.../full/delta`、`.../range` | `SemanticTokensProvider`、`DocumentRangeSemanticTokensProvider` | `provideSemanticTokensDetailed` → `LspSemanticTokensResult`（resultId/rawData/edits）；`toSemanticTokens()` → `SemanticTokens`（保留 resultId/rawData）；`provideRangeSemanticTokensDetailed`；`resetDeltaState`；`onDidChangeSemanticTokens` |
| documentColor | `textDocument/documentColor`、`textDocument/colorPresentation` | `DocumentColorProvider`（`MonacoColorInformation`/`MonacoColor`） | `provideColorPresentations` → `List<LspColorPresentation>` |
| linkedEditing | `textDocument/linkedEditingRange` | `LinkedEditingRangeProvider`（`LinkedEditingRanges`） | `wordPattern` 保留源串并尽力编译为 `RegExp` |
| documentLink | `textDocument/documentLink`、`documentLink/resolve` | `DocumentLinkProvider`（`MonacoDocumentLink`，丢弃 `data`） | `provideDocumentLinksDetailed` → `List<LspDocumentLink>`；`resolveDocumentLink` |
| completion resolve | `completionItem/resolve` | `CompletionProvider` + `CompletionItemResolveProvider`（`CompletionItem`；provider 身份经 `Expando` 链接回 `LspCompletionItem`） | `resolveCompletionItemDetailed` → `LspCompletionItem?`；capability `resolveCompletionItem` 供 `CompletionService` 自动调用（`provideCompletionItems` 的投影与解析结果都保留链接） |
| codeAction resolve | `codeAction/resolve` | —（`CodeActionProvider` 无 resolve） | `resolveCodeAction` |
| workspace symbol | `workspace/symbol`、`workspaceSymbol/resolve` | `WorkspaceSymbolProvider` + `WorkspaceSymbolResolveProvider`（`WorkspaceSymbol`；`WorkspaceSymbolResolveCapability` 运行时门控） | `provideWorkspaceSymbols`；`resolveWorkspaceSymbol`（camelCase 方法；capability `workspaceSymbolProvider.resolveProvider == true`；tags/data/hasRange 保留；响应覆盖合并，见 §7.6） |
| executeCommand | `workspace/executeCommand` | —（命令不自动执行） | `LspLanguageFeatures.executeCommand` → `LspCommandExecution` |
| pull diagnostics | `textDocument/diagnostic` | —（未接 `MarkerService` 自动调度） | `LspLanguageFeatures.pullDiagnostics` → `LspPullDiagnosticsResult` |

### 7.3 请求/转换细节

- **能力门控**：所有新增 provider 与 resolve 方法在发请求前检查 capability；`resolveProvider` 缺失（或为 `codeLensProvider: true` 等布尔形态）时不发 resolve 请求并返回 `null`；semantic tokens 分别检查 `full`、`full.delta`、`range`。`requireServerCapability:false` 只影响 binding 注册，provider 级门控仍然生效。
- **刷新**：`LspClient` 将 `workspace/codeLens/refresh`、`workspace/inlayHint/refresh`、`workspace/semanticTokens/refresh`、`workspace/diagnostic/refresh` 作为 server→client **请求**处理：回 `null` 并写入 `onServerRefresh` 广播流；`LspLanguageFeatures` 再暴露按特性过滤的 `Stream<void>`。客户端 `initialize` capabilities 同步声明 `refreshSupport`。
- **semantic tokens 编码**：`data` 每 5 个整数解码为 `(deltaLine, deltaStart, length, tokenType, tokenModifiers)`；`tokenType` 映射 `legend.tokenTypes`，位掩码映射 `legend.tokenModifiers`；`SemanticToken` 保持 0-based（无 +1）。越界 type 的 token 跳过但游标继续推进；未知 modifier 位忽略；`data` 长度非 5 的倍数、负数、坏 edit 抛 `FormatException`（由桥包成 `LspFeatureException`）。delta 的 `start/deleteCount` 按 **previous 数组坐标**（与 VS Code 应用语义一致）应用，支持多 edit/乱序/纯删除；delta 失败或返回 `null` 时回退 full；重连（`client.generation` 变化）自动丢弃旧 delta 状态。`LspSemanticTokensResult.toSemanticTokens()` 按上游 `SemanticTokens { resultId?: string; data: Uint32Array }`（`languages.ts:2542`、Monaco `editor.api.d.ts:8582`、`LspSemanticTokensFeature.ts:86-118`）投影，保留 `resultId` 与已合并的 `rawData`：`SemanticTokensService.lastResultId` 因此记录 LSP 响应的 resultId（full→`tokens-1`、delta→`tokens-2`），`releaseLastResult()` 把该 id 传回适配器的 `releaseDocumentSemanticTokens(resultId)` 清掉缓存，下一次回到 full；服务端省略 `resultId` 时投影为 null、服务 `lastResultId` 为 null 且下一次仍为 full。
- **color**：LSP `{red,green,blue,alpha}` 浮点 `[0,1]` → `MonacoColor.fromRgba`（通道 `(v*255).round()`，越界钳制）；反向 `monacoColorToLspColor` 发 `0..1` 浮点。`colorPresentation` 发送 `{textDocument, color, range}`。
- **inlay hint**：LSP 省略 padding 时默认 `false`（与 `MonacoInlayHint` 默认 `true` 不同，桥显式赋值）；`label` 支持字符串与 `InlayHintLabelPart[]`（拼接 value）；`kind` 1→type、2→parameter、其余→other；`tooltip`（MarkupContent/string）→ 文本；`textEdits` 保留在 `LspInlayHint`。
- **resolve 回传**：`LspCompletionItem`/`LspCodeAction`/`LspCodeLens`/`LspInlayHint`/`LspDocumentLink` 新增可选 `raw`（服务端原始 JSON）；resolve 请求原样回传（保留 `data`、label parts、`insertTextFormat` 等），响应通过 `lspMergeResolveJson` 覆盖合并后再转换。宿主手工构造的对象回退为按字段重新编码。
- **linked editing**：`wordPattern`（JS regex 源串）保留在 `wordPatternSource`，并用 `compileLinkedEditingWordPattern` 尝试编译到 `wordPattern`；不支持语法编译失败时仅保留源串。
- **workspace/symbol + workspaceSymbol/resolve**：`Location` 保留 range；LSP 3.17 `{uri}`-only location 回退 `Range(1,1,1,1)` 但置 `WorkspaceSymbol.hasRange=false`（回传时只发 `{uri}`）；`lspWorkspaceSymbolFromJson`/`lspWorkspaceSymbolToJson` 全程保留 `tags`（LSP `SymbolTag` 1 → 小写 `'deprecated'`，未知 tag 忽略）、opaque `data` 与 `hasRange`。`resolveWorkspaceSymbol` 仅在 `workspaceSymbolProvider.resolveProvider == true` 时发送 `workspaceSymbol/resolve`（LSP 3.17 camelCase，非 `workspace/symbol/resolve`），响应经 `lspMergeResolveJson` 覆盖合并，省略字段保留请求（缓存原始符号）值；无 capability / 未 running / 预取消 / 请求中取消（`$/cancelRequest`）/ server `null` / `-32800` → `null`；server error / 超时 / 坏响应 → `LspFeatureException`（method `workspaceSymbol/resolve`）。缓存与 service 包装见 §7.6。
- **命令策略**：`LspCommandPolicy` 复刻上游 `LspCommandPolicy.ts`：server 在 `executeCommandProvider.commands` 声明的命令回送 `workspace/executeCommand`（server 优先）；默认本地白名单仅 `editor.action.triggerSuggest`、`editor.action.triggerParameterHints`，宿主可用 `allowedLocalCommands` 追加；其余丢弃。本地命令交 `localCommandHandler`，不发 server；server 错误/本地 handler 异常通过 `LspCommandExecution.error` 返回而不抛出。`isLspCommandUri` 提供 `command:` URI 判定（供宿主过滤链接）。
- **pull diagnostics**：`pullDiagnostics(model, token, {previousResultId})` 发送 `{textDocument, previousResultId?}`，解析 `full`/`unchanged`、items（`LspDiagnostic`，含 tags/relatedInformation/data）与 `relatedDocuments`；空/`null`/错误/stale 遵循桥统一契约。

### 7.4 与现有 `language/` 接口的偏差（新增部分）

1. **colorPresentation**：`language/color.dart` 无对应 provider/service；仅在 LSP 层提供 `LspColorPresentation`，未修改 `language/`。
2. **inlayHint resolve / documentLink resolve / codeAction resolve**：现有接口无 resolve 回调；LSP 层提供独立方法（`LspInlayHintProvider.resolveInlayHint`、`LspDocumentLinkProvider.resolveDocumentLink`、`LspCodeActionProvider.resolveCodeAction`）；现有 `*Service` 不会自动调用它们。**completionItem resolve** 已接回 `language/` 层：`CompletionItemResolveProvider`（`resolveCompletionItem(model, item, token)`）是 `CompletionProvider` 的可选能力，`CompletionService.resolveCompletionItem` 按产出 provider 调用；`LspCompletionProvider` 实现该能力（富方法改名 `resolveCompletionItemDetailed`），suggest widget 在 focus/accept 时自动解析。
3. **codeLens 刷新**：`CodeLensService` 无变更通知；`onDidChangeCodeLens`（及 features/provider 上的流）由宿主监听后自行重新查询。无状态缓存/自动重新 resolve。
4. **codeLens data 保留**：现有 `MonacoCodeLens` 无 `data`；`provideCodeLenses` 用 identity map 暂存本次结果的 `data` 供 `CodeLensService.resolveCodeLenses` 流程使用，下一次 `provideCodeLenses` 会清空该 map；长期持有请用 `LspCodeLens` + `provideCodeLensesDetailed`/`resolveCodeLensDetailed`。
5. **semantic tokens**：`SemanticTokens` 已有 `resultId`/`rawData`；`SemanticTokensService` 消费 `SemanticTokensEdits` 做 delta 合并，而 LSP 适配器在自身缓存里合并 delta 后仍返回 full `SemanticTokens`（`LspSemanticTokensResult` 另带 `edits`）。`SemanticTokensService` 不暴露 legend，宿主需从 provider/`LspLanguageFeatures.semanticTokensLegend` 读取（`DocumentRangeSemanticTokensService.legendFor` 已可读 range 设计的 legend）。
6. **workspace symbol**：`MonacoLocation` 必填 range，uri-only location 仍回退 `Range(1,1,1,1)`；但 `WorkspaceSymbol.hasRange=false` 保留“无 range”语义，`lspWorkspaceSymbolToJson` 对该符号只回传 `{uri}`（对应 upstream `ProtocolWorkspaceSymbol.hasRange`），`tags`/`data` 不再丢弃。`WorkspaceSymbolResolveProvider`/`WorkspaceSymbolResolveCapability`、`[sessionId,itemIndex]` 缓存与 `WorkspaceSymbolResolvingCachedProvider` 见 §7.6。
7. **pull diagnostics**：未实现 500ms debounce、`previousResultId` 自动维护、`relatedDocuments` 写入 registry/MarkerService、`workspace/diagnostic`；`LspClient` 只负责 `workspace/diagnostic/refresh` 转发。
8. **executeCommand**：未接入 controller 本地命令注册表；`localCommandHandler` 由宿主提供。命令结果/错误不自动展示 UI。
9. **documentLink command URI**：`isLspCommandUri` 只提供判定，`LspDocumentLink` 不自动过滤 `command:` target（保持上游数据无损；宿主/UI 应过滤）。
10. **client capabilities**：`buildLspClientCapabilities()` 增补了新特性声明（标准 token type/modifier 列表、resolveSupport、refreshSupport 等）；这是对 `initialize` 参数的加性变更，原有字段不变。

### 7.5 测试与验证（WP8-G）

新增测试文件：

| 文件 | 覆盖 |
|---|---|
| `lsp_extended_converters_test.dart` | semantic tokens legend/解码/越界/坏数据/delta 多 edit/重叠/full 回退/range；color 浮点↔8bit/钳制/坏数据；inlay hint label parts/padding 默认/kind/tooltip/textEdits/raw 回传/坏条目；linked editing ranges/wordPattern 编译与降级；workspace symbol Location 与 uri-only 回退；code lens parse/编码/坏条目；document link data/raw/坏条目；completion/codeAction resolve 编码与 merge；pull diagnostics full/unchanged/relatedDocuments/坏 kind |
| `lsp_command_policy_test.dart` | 默认本地白名单、server 优先、宿主扩展白名单、`fromCapabilities`、resolve 参数拷贝/拒绝、`isLspCommandUri` |
| `lsp_refresh_test.dart` | 四种 refresh 请求逐一回 `null`、事件顺序、features/provider 流、刷新后 provider 仍可查询 |
| `lsp_extended_providers_test.dart` | fake server 端到端：codeLens provide/resolve/refresh/门控/空/null/坏响应/error；inlay provide/resolve/门控/空/null/error；semantic full→delta→range 参数与结果/delta 失败回退/reset/门控（无 full/无 delta/无 range）/空/null/error/坏数据/请求中取消（`$/cancelRequest`）/stale 丢弃且不污染 delta 状态；documentColor + colorPresentation 参数/结果/门控/空/null/error；linkedEditing 范围/wordPattern/门控/null/坏响应；workspace/symbol Location/uri-only/门控/空/null/error/预取消；executeCommand server/local/未知/取消/额外白名单/server 与本地错误/无 capability/shutdown；pull diagnostics full/unchanged/previousResultId/relatedDocuments/门控/null/坏响应/error/stale；documentLink detailed+resolve+门控；shutdown 后新 provider 全部 null 且零请求 |
| `lsp_resolve_providers_test.dart` | `completionItem/resolve` 原样回传 item JSON（含 snippet/data）并合并详情/文档/additionalTextEdits；`codeAction/resolve` 回传原 action JSON（含 edit/command/disabled/data）并合并 edit/command；resolve 门控、未跟踪文档、预取消、null、坏响应、server error、shutdown |
| `lsp_extended_binding_test.dart` | 扩展服务注册（7 个服务/capability 门控/`requireServerCapability:false` 仍受 provider 级门控）、经现有 `CodeLensService`（含 resolve）/`InlayHintService`/`SemanticTokensService`/`DocumentRangeSemanticTokensService`/`DocumentColorService`/`LinkedEditingRangeService`/`WorkspaceSymbolService` 的完整调用、shutdown 注销 |
| `lsp_workspace_symbol_resolve_test.dart` | wave150（18 tests，F-49 收尾）：`WorkspaceSymbol` tags/data/hasRange 往返与 uri-only（`{uri}`、hasRange=false、回退 range 保留）/ malformed tags；`workspaceSymbol/resolve` 请求参数与合并（data/tags/location、省略字段保留请求值、uri-only 只发 `{uri}`、resolved location/range/containerName/kind）；capability 需 `workspaceSymbolProvider.resolveProvider === true`（布尔/缺失/false/无 workspace/symbol 均拒绝、shutdown 后拒绝且零请求、`requireServerCapability:false` 仍门控）；server error/坏响应 → `LspFeatureException`（method `workspaceSymbol/resolve`）、`-32800` → null、预取消/请求中取消（`$/cancelRequest`）；`WorkspaceSymbolAdapter` 缓存 `[sessionId,itemIndex]` 与 `WorkspaceSymbolService` 集成（canResolve、cache id、merge、单会话替换） |

验证记录：

```bash
flutter analyze lib/src/monaco/lsp test/monaco/lsp   # No issues found
flutter test test/monaco/lsp                         # 263 tests passed（2026-12-16 WP8-G 快照）
flutter analyze                                      # 0 个 lsp 相关告警（全仓库仍有其他目录既有告警）
flutter test test/monaco                             # 4100 passed, 118 skipped, 17 failed（2026-12-16 WP8-G 快照；17 条均在 diff/editor 与 controller/comment，无 lsp 失败）
```

2026-12-16 WP8-G 快照记录：`test/monaco` 全量运行中，`test/monaco/lsp` 全部通过；17 条失败位于 `test/monaco/diff/editor/editable_diff_editor_breadcrumbs_test.dart`（13 条）与 `test/monaco/controller/comment_upstream_test.dart`（4 条），不属于 `lsp/` 写范围，未在当次任务中修改。

2026-12-28（wave166 后）复跑（当前基线）：

```bash
flutter test test/monaco/lsp                         # 312 passed / 0 failed（wave166 无 LSP 变更，仍 312）
flutter test test/monaco                             # 25027 passed / 137 skipped / 0 failed
flutter test test/monaco/audit_support/support_mapping_test.dart
                                                     # 29 passed（LSP_CLIENT_MAPPING.json stats localTestFiles 26 / localTestCount 312）
```

2026-12-25（wave153 后）复跑（历史）：

```bash
flutter test test/monaco/lsp                         # 312 passed / 0 failed（wave153 无 LSP 变更，仍 312）
flutter test test/monaco                             # 21919 passed / 137 skipped / 0 failed
```

2026-12-25（wave152 后）复跑（历史）：

```bash
flutter test test/monaco/lsp                         # 312 passed / 0 failed（305 → +7，wave152 builtin host 接线见 §7.7）
flutter test test/monaco                             # 21793 passed / 137 skipped / 0 failed
flutter test test/monaco/audit_support/support_mapping_test.dart
                                                     # 29 passed（LSP_CLIENT_MAPPING.json stats localTestFiles 26 / localTestCount 312）
```

2026-12-25（wave151 后）复跑（历史）：

```bash
flutter test test/monaco/lsp                         # 305 passed / 0 failed（287 → +18）
flutter test test/monaco/language/workspace_symbol_upstream_test.dart test/monaco/language/workspace_symbol_cache_upstream_test.dart
                                                     # 42 passed（17 + 25）
flutter test test/monaco                             # 21681 passed / 137 skipped / 0 failed
```

### 7.6 wave150：workspace symbol resolve 补齐（F-49 收尾）

> 本节取代 §7.2–§7.5 中“workspace symbol 无 resolve / `tags`/`data`/无 range 语义丢弃”的旧说明；写范围：`lib/src/monaco/language/workspace_symbol.dart`、`lib/src/monaco/lsp/features/{lsp_extended_providers,lsp_language_converters,lsp_language_features}.dart`、`test/monaco/lsp/`、`test/monaco/language/workspace_symbol_cache_upstream_test.dart`。

- **provider 能力**：`LspWorkspaceSymbolProvider` 现实现 `WorkspaceSymbolProvider, WorkspaceSymbolResolveProvider, WorkspaceSymbolResolveCapability`；`supportsResolve` / `supportsWorkspaceSymbolResolve` 仅当 `workspaceSymbolProvider.resolveProvider == true`（LSP 3.17 `WorkspaceSymbolOptions`；布尔 capability、缺失或 `false` 均视为不支持）时为 `true`；`WorkspaceSymbolItem.canResolve` 读取该运行时能力。
- **协议方法**：`workspace/symbol` 请求 `{query}`；resolve 请求方法为 LSP 3.17 的 **`workspaceSymbol/resolve`**（camelCase，不是 `workspace/symbol/resolve`）。
- **`WorkspaceSymbol` 字段**：新增 `tags`（`Set<String>`，小写名，`'deprecated'` 对应 LSP `SymbolTag` 1，未知 tag 忽略）、`data`（opaque `Object?`）与 `hasRange`（对应 vscode-languageclient `ProtocolWorkspaceSymbol.hasRange`）。`lspWorkspaceSymbolFromJson` / `lspWorkspaceSymbolToJson` 全程保留这三个字段；`location` 带 range 时原样回传，uri-only 时回退 `Range(1,1,1,1)` 但 `hasRange=false`，`toJson` 只发 `{uri}`（`MonacoLocation` 必填 range 的 `Range(1,1,1,1)` 仅是内存占位）。
- **resolve 合并**：`resolveWorkspaceSymbol` 用 `lspWorkspaceSymbolToJson` 重建请求参数后发送；响应经 `lspMergeResolveJson(params, result, 'WorkspaceSymbol')` 覆盖合并，响应省略的 `tags`/`containerName`/`data` 保留请求（缓存原始符号）的值；resolved `location`/range、`kind`、`containerName` 等覆盖请求值。
- **空/取消/错误契约**：未 `running`、预取消、请求中取消（发 `$/cancelRequest` 后返回 `null`）、server `null`、server `-32800` 取消、无 resolve capability（不发请求）→ `null`；server error / 超时 / 连接关闭 / 坏响应 → `LspFeatureException` 且 `method == 'workspaceSymbol/resolve'`；`requireServerCapability:false` 只影响 binding 注册，provider 级门控仍生效。
- **缓存**：`WorkspaceSymbolAdapter`（port 自 VS Code `NavigateTypeAdapter`）把非空结果按 `[sessionId, itemIndex]` 的 `cacheId` 缓存原始符号（含 `tags`/`data`/`hasRange`），resolve 先查缓存再把响应合并到缓存符号上并保留 cacheId；取消/空结果不建会话。`WorkspaceSymbolService` 为注册的每个 provider 懒包装 `WorkspaceSymbolCachedProvider`（非 resolve）或 `WorkspaceSymbolResolvingCachedProvider`（resolve-capable，保留 capability），并保留上游 `lastResultId` 的单会话语义（新结果释放上一会话）。
- **测试**：新增 `test/monaco/lsp/lsp_workspace_symbol_resolve_test.dart` **18 tests**；`test/monaco/language/workspace_symbol_cache_upstream_test.dart` **20 → 25 tests（+5）**；`test/monaco/language/workspace_symbol_upstream_test.dart` 17 tests → workspace-symbol language 合计 **42 passed**；`flutter test test/monaco/lsp` **305 passed / 0 failed**；全量 `flutter test test/monaco` **21524 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-25-monaco-tests-after-wave150.log`）；`test/monaco/audit_support/LSP_CLIENT_MAPPING.json` stats 同步为 `localTestFiles: 26` / `localTestCount: 305`（由 Lead 更新）。
- **仍缺**：`language/workspace_symbol.dart` 之外的 UI 端 WorkspaceSymbol 选择器/符号快捷访问（`symbolsQuickAccess`）等 F-49 残余不在本 LSP 桥范围内，见审计条目 open issues。

### 7.7 wave152：builtin 宿主注册接线（LSP / JSON / CSS；HTML 仅 registry 测试）

> 写范围：`lib/src/monaco/lsp/features/lsp_language_feature_binding.dart`、`lib/src/monaco/runtime/{language_runtime_options,monaco_language_runtime,css_document_links_runtime}.dart`、`lib/src/monaco/languages/json/json_language_mode.dart`（CSS 的生产接线在 runtime 的 document-links binding；`css_language_mode.dart`/`css.dart` 无 `isBuiltin` 改动）、`test/monaco/lsp/lsp_language_binding_test.dart`、`test/monaco/languages/{json,css,html}/…`、`test/monaco/runtime/*`；`test/monaco/audit_support/LSP_CLIENT_MAPPING.json` stats 由 Lead 同步为 `localTestFiles: 26` / `localTestCount: 312`（`support_mapping_test.dart` 29 passed）。wave151 已在 `LanguageSelector` / `LanguageFeatureRegistry` 建模 `isBuiltin`（priority → non-builtin → registration order）；wave152 把生产注册路径接上：

- **LSP**：`LspLanguageFeatureBinding.isBuiltin` 默认 `false`；`_registerFor` / `_matchAll` 构造 `LanguageSelector.language(key, isBuiltin: isBuiltin)`，`_registerFeature` 也把 `isBuiltin` 传给 registry；`MonacoLspServerConfig.isBuiltin` 默认 `false` → `addLspServer` → `attachLspClient(..., isBuiltin=false)`。显式配置的 LSP server 默认非 builtin（与上游 extension-host 从 `IExtensionDescription.isBuiltin` 取 flag 一致：外部扩展默认 false），需要时由 host 自行 opt-in；`attachLspClient(isBuiltin: true)` 标记为 builtin。
- **JSON / JSONC**：`JsonLanguageModeConfig.isBuiltin` 默认 `true`（`jsonc` 同）→ selector；`MonacoLanguageRuntimeOptions.jsonBuiltin` / `jsoncBuiltin` 默认 `true`，runtime 注册 mode/provider 时使用；`JsonLanguageModeConfig(isBuiltin: false)` 与 runtime flag 是 host 级显式退出。
- **CSS**：`MonacoLanguageRuntimeOptions.cssBuiltin` 默认 `true` → runtime 的 `CssDocumentLinksRuntimeBinding` 注册使用该 flag（CSS document links 是 port 唯一 live CSS provider host；其他 CSS provider 的 builtin 标记只有 registry 级测试）；`CssDocumentLinksRuntimeBinding.isBuiltin` 默认 `true`；可经 runtime flag 或 binding 构造函数显式退出。
- **HTML**：目前只有 provider-binding registry 测试（`html_provider_bindings_test.dart`），无 live runtime/mode host；后续接 host 时同样按上游内置扩展使用 `isBuiltin: true`。
- **上游对照**：上游没有 per-provider opt-out；port 的 flag 是 host 级显式 opt-out（供测试/嵌入方使用），默认值按内置语言扩展设定（JSON/CSS `true`，外部 LSP server `false`）。
- **测试**：`lsp_language_binding_test.dart` +7（`builtin registration flag` 组：defaults to non-builtin and keeps the LSP priority；isBuiltin: true marks every tracked-language provider builtin；isBuiltin: true is folded into an explicit selector；a builtin LanguageSelector marks the registration builtin；builtin LSP providers sort after equal-priority non-builtin providers registered before them；a non-builtin LSP provider keeps later-registration-first order at equal priority；builtin de-prioritisation stays within the same priority）；LSP 目录 **312 passed**；JSON 目录 **1877**（+3：默认 builtin / 同 priority non-builtin 优先 / 显式 false 退出）；CSS 目录 **6627**（+1；wave153 后 **6701**，+74）；HTML 目录 **500**（+1）；runtime **85**（+9：JSON/JSONC/CSS builtin 默认与 opt-out、LSP config/attach 默认非 builtin 与显式 builtin）。
- **仍缺**：HTML 无生产 provider host；selector-array 的 `isBuiltinSelector` 在 wave152 时未建模（wave154 已补 `LanguageSelector.any` + `isBuiltin` 递归 `some`，见 `docs/monaco_parity/status.md`）；无 extension manifest → provider 的自动映射（`extension.isBuiltin` 由 host 显式传）；LSP README/mapping stats 见上。

### 7.8 wave153：LSP 无变更（当时仍 312）

wave153 的 126 条新增测试来自 F-32 inline semi 接线（11）、F-31 inlay viewport/SyntaxSpan（10）、F-25 symbol navigation（25）、F-54 snippet applyEdits（6）与 F-56 CSS（74），均不在 `test/monaco/lsp` 下；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`LSP_CLIENT_MAPPING.json` stats 保持 `localTestFiles: 26` / `localTestCount: 312`（`support_mapping_test.dart` 29 passed）。全量 `flutter test test/monaco` = **21919 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-25-monaco-tests-after-wave153.log`）。

### 7.9 wave154：LSP 无变更（wave154 时仍 312）

wave154 的新增测试集中在 F-25 gotoSymbol 宿主接线残余（`reference_peek_symbol_navigation_wiring_test.dart`，含 `editor.stablePeek`）、F-54 snippet per-occurrence 插入行首空白（`snippet_session_test` +6、`snippet_overtyping_capturer_test` +1）、折叠模型 memento（`folding_model_memento_test` 27）、语言选择器数组（`language_selector_array_test` 15）与 F-56 CSS（`css_scss_less_wave154_atroot_test` 5 + `css_scss_less_wave154_completion_test` 13），均不在 `test/monaco/lsp` 下；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`LSP_CLIENT_MAPPING.json` stats 保持 `localTestFiles: 26` / `localTestCount: 312`（`support_mapping_test.dart` 29 passed）。全量 `flutter test test/monaco` = **22012 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-25-monaco-tests-after-wave154.log`）。

### 7.10 wave158：LSP 无变更（当前基线仍 312）

wave158 的新增测试集中在 F-49 引用/工作区符号（reference 62：`references_model_upstream_test` 20→26、`reference_peek_preview_syntax_test` +1、`workspace_symbol_upstream_test` +2、`symbols_quick_access_test` 53 等）、语言配置 regex flags（`language_configuration_regex_flags_test` 20 + standalone 10；HTML metadata +5 assertions 未新增测试数）、Semi 折叠模型生产接线（`folding_model_semi_wiring_test` 10 + `folding_model_update_post_test` 9）、diff 滚动条尺寸/箭头色/内容宽度（`diff_scrollbar_size_test` 4 + `scrollbar_arrow_color_test` 2 + `monaco_editor_view_content_width_test` 6）与 CSS（`css_scss_less_wave158_atroot_hover_test` 16 + `css_scss_less_wave158_custom_property_completion_test` 6；CSS 目录 7587，+858），均不在 `test/monaco/lsp` 下；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`LSP_CLIENT_MAPPING.json` stats 保持 `localTestFiles: 26` / `localTestCount: 312`（`support_mapping_test.dart` 29 passed）。全量 `flutter test test/monaco` = **23031 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave158.log`）。

### 7.11 wave159：LSP 无变更（当前基线仍 312）

wave159 的新增测试全部在 F-49 symbolsQuickAccess host reachability（`workspace_symbols_quick_access_wiring_test` 27，不在 `test/monaco/lsp` 下）；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23058 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave159.log`）。

### 7.12 wave160：LSP 无变更（当前基线仍 312）

wave160 的新增测试在 F-49 残余（`workspace_symbol_upstream_test` +6、`workspace_symbols_quick_access_wiring_test` +1、`reference_peek_preview_syntax_integration_test` +3），均不在 `test/monaco/lsp` 下。行为说明：`#` 工作区符号查询改为上游 selector-less `WorkspaceSymbolProviderRegistry.all()`，`LspWorkspaceSymbolProvider` 无论以哪种语言的 selector 注册都会被问（与上游 ext host 一致）；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23068 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave160.log`）。

### 7.13 wave161：LSP 无变更（当前基线仍 312）

wave161 的新增测试在 F-13/CORE-11 diff modified pane 滚动条残余（`diff_scrollbar_modified_pane_test` 8，不在 `test/monaco/lsp` 下）。行为说明：diff 编辑器 modified/unified pane 的竖向滚动箭头强制关闭、拇指颜色改走主题 `scrollbarSlider.*`、modified 拖动色 `.slider.active` 覆盖（rgba(171,171,171,.4) / HC transparent），与 LSP 无关；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23076 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-27-monaco-tests-after-wave161.log`）。

### 7.14 wave162：LSP 无变更（当前基线仍 312）

wave162 为四路并行（longLinesHelper +14、wordHighlighter +10、floatingMenu +31、lineNumbers +10），全部新增测试都不在 `test/monaco/lsp` 下。行为说明：词高亮的共享静态 query 与 notebook-cell / inline-diff multiFile 特例、diff 编辑器注册 modified 到 `WordHighlighterRegistry` 不影响 LSP 桥；`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23141 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave162.log`）。

### 7.15 wave163：LSP 无变更（当前基线仍 312）

wave163 为四路并行（contextmenu minimap 设置 +13、renderFinalNewline +20、revealHorizontalRightPadding +27、unicodeHighlighter OS locale +18），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23219 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave163.log`）。

### 7.16 wave164：LSP 无变更（当前基线仍 312）

wave164 为四路并行（hover markdown GFM +24、marker hover participant +44、codicon UI 图标替换 +5、hover 键盘焦点/Tab +12），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23304 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave164.log`）。

### 7.17 wave165：LSP 无变更（当前基线仍 312）

wave165 为四路并行（folding EOF/host ranges +17、lineComment.noIndent +14、diff inner contentWidth reserve +13、inspectTokens overlay 裁剪 +8 = 53），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23448 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave166.log`）。

### 7.18 wave166：LSP 无变更（当前基线仍 312）

wave166 为四路并行（LanguageSelector scoring +25、renderLineHighlightOnlyWhenFocus +23、snippet 选择驱动取消 +17、autoIndent 阶梯核对 +26 = 91），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 仍 **312 passed / 0 failed**，`flutter test test/monaco` **23448 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave166.log`）。

### 7.19 wave167：LSP 无变更（当前基线仍 312）

wave167 为四路并行（lineDecorationsWidth +16、LanguageSelector glob pattern +35、onEnter `_onEnterSupport` 空门控 +18、当前行边框规则与 SemiCodeView prop +23 = 92），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **23540 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-28-monaco-tests-after-wave167.log`）。

### 7.20 wave168：LSP 无变更（当前基线仍 312）

wave168 为四路并行（rulers 对象形式 +22、编程编辑退出 overtyping 捕获 +9、括号字符独立色池 +17、lineNumbers off / SemiCodeView 装饰列宽 +9 = 57），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **23597 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave168.log`）。

### 7.21 wave169：LSP 无变更（当前基线仍 312）

wave169 为四路并行（unicodeHighlight 选项收口 +22、leaveSnippet/acceptSnippet 命令 +20、getOffsetForColumn/getWidthOfLine +13、list 级 suppressSuggestions 上下文键 +54 = 109），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **23706 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave169.log`）。

### 7.22 wave170：LSP 无变更（当前基线仍 312）

wave170 为四路并行（cursorStyle +46、scrollbar.background 轨道色 +14、PositionAffinity.leftOfInjectedText +10、showFoldingControls +17 = 87），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **23793 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave170.log`）。

### 7.23 wave171：LSP 无变更（当前基线仍 312）

wave171 为四路并行（suggest 打分 +43、lightbulb +39、columnSelection +32、严格触发修饰键 +34 = 148），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **23941 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave171.log`）。

### 7.24 wave172：LSP 无变更（当前基线仍 312）

wave172 为四路并行（quickOutline scoreFuzzy2 +23、markdown flags +39、side-by-side openToSide +20、diff trackColor/contentWidth +13 = 95），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24036 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave172.log`）。

### 7.25 wave173：LSP 无变更（当前基线仍 312）

wave173 为四路并行（getLayoutInfo +43、ClickLinkGesture 状态机与 mouseMiddleClickAction +55、hover markdown 链接激活/flags +34、lineNumbers custom/className +26 = 158），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24194 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave173.log`）。

### 7.26 wave174：LSP 无变更（当前基线仍 312）

wave174 为四路并行（setHiddenAreas 公开 API +18、definitionLinkOpensInPeek 开 peek +21、嵌套菜单侧向弹出/250ms 悬停 +26、`_executeStructuralDiffProvider` 命令 +16 = 81），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24275 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave174.log`）。

### 7.27 wave175：LSP 无变更（当前基线仍 312）

wave175 为四路并行（find primary-selection seed +12、上下文菜单 onHide refocus +15、inline progress 迁 ContentWidgetRegistry +8、floatingMenu secondary 子菜单 +20 = 55），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24330 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-29-monaco-tests-after-wave175.log`）。

### 7.28 wave176：LSP 无变更（当前基线仍 312）

wave176 为四路并行（getConfiguredWordAtPosition 保真 +23、semantic tokens candidate API +17、菜单开侧聚焦 +6、snippet choice picker +18 = 64），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24394 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave176.log`）。

### 7.29 wave177：LSP 无变更（当前基线仍 312）

wave177 为四路并行（四条生产 service 接 candidate API +38、reference peek 行拖拽 +7、菜单文案宿主可覆盖 +8、suggest 记忆防抖落盘 +6 = 59），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24453 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave177.log`）。

### 7.30 wave178：LSP 无变更（当前基线仍 312）

wave178 为四路并行（hover/codeAction/documentLink/documentHighlight 四服务与 3 个上下文键接 candidate +19+7、`colorizedBracketPairs` 建模 +34、colorPicker 残余收口 +4、`hasCompletionItemProvider` 键 +7 = 64），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24517 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave178.log`）。

### 7.31 wave179：LSP 无变更（当前基线仍 312）

wave179 为四路并行（`MON-F-52` candidate 化收尾：8 个 `has*Provider` 上下文键 + 菜单门 +16、codeLens/inlayHints/documentSymbol +39、formatting/onTypeFormatting/color + `'*'` 选择器修复 +18、rename/newSymbolNames/signatureHelp/navigation +43 = 116），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24633 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave179.log`）。

### 7.32 wave180：LSP 无变更（当前基线仍 312）

wave180 为四路并行（`MON-F-52` candidate 化清尾：selection_range/linked_editing/structural_diff/sticky_folding_source 四 walk 与 `semi_code_editor` 最后 4 处动作门 +69、`__electricCharacterSupport` 建模 +35 = 104），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24737 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-30-monaco-tests-after-wave180.log`）。

### 7.33 wave181：LSP 无变更（当前基线仍 312）

wave181 为四路并行（`isDoingComposition` 端到端 +10、电击门空行镜像极性 +9、sticky `Delayer(300)`+字符映射列命中 +17、minimap 宿主 fill/fit 宽度 +14 = 50），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24787 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave181.log`）。

### 7.34 wave182：LSP 无变更（当前基线仍 312）

wave182 为四路并行（composition 输入路径保真 +7、token store 读三残余 +10、sticky 菜单英文/Semantics +5、minimap editor-space/find-band +5 = 27），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24814 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave182.log`）。

### 7.35 wave183：LSP 无变更（当前基线仍 312）

wave183 为四路并行（pushStackElement undo 分组 +8、token store getLineTokens/auto-closing encoded +11、sticky hover/mouseTarget +6、minimap 条带提出/verticalScrollbarSize +12 = 37），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24851 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave183.log`）。

### 7.36 wave184：LSP 无变更（当前基线仍 312）

wave184 为四路并行（token store 写/读边 +10、pushStack G1/G2/G3/G5 +9、sticky hover 收尾 +6、minimap fallback/proportional 证伪/落位 blocker +4 = 29），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24880 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave184.log`）。

### 7.37 wave185：LSP 无变更（当前基线仍 312）

wave185 为四路并行（竖条迁移+条带落位 +10、proportional 锚定+去 step +4、pushStack G4 followUp +8、sticky peek+过期引用撤销 +6 = 28），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24908 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave185.log`）。

### 7.38 wave186：LSP 无变更（当前基线仍 312）

wave186 为四路并行（proportional slider/blocks +9、条带滚轮+粘性菜单 +10、Enter 文本路径 +12、isForSimpleWidget +13 = 44），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **24952 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave186.log`）。

### 7.39 wave187：LSP 无变更（当前基线仍 312）

wave187 为四路并行（列块粘贴 +38、键盘拆分+G7 +14、滚轮缩放/门 +13、粘性几何/层叠 +10 = 75），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **25027 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave187.log`）。

### 7.40 wave188：LSP 无变更（当前基线仍 312）

wave188 为四路并行（滚轮族收尾 +19、proportional 渲染保真 +10、G7 尾三件 +7、multiCursorLimit +10 = 46），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **25073 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave188.log`）。

### 7.41 wave189：LSP 无变更（当前基线仍 312）

wave189 为四路并行（G7 生产者 +5、multiCursorLimit 尾巴 +12、minimap contained 保真 +7、paste 区残余 +12 = 36），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **25112 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave189.log`；含外来提交 `5f868bee7` 的 3 条 diff-editor 测试）。

### 7.42 wave190：LSP 无变更（当前基线仍 312）

wave190 为四路并行（G7 打字尾 +6、minimap 窗口 exact +2、columnSelection 三残余 +14、diff pane 滚轮 +7 = 29），全部新增测试都不在 `test/monaco/lsp` 下。`flutter test test/monaco/lsp` 单独复跑仍 **312 passed / 0 failed**，`flutter test test/monaco` **25141 passed / 137 skipped / 0 failed**（`docs/porting_audit/runs/2026-12-31-monaco-tests-after-wave190.log`）。
