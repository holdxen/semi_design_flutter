# MON-SUP-02 证据：monaco-lsp-client ↔ Dart LSP 实现映射

> 写范围：`test/monaco/audit_support/`（本目录）。
> 本目录**不修改** `lib/`、`tool/porting_audit/`、`PORTING_MONACO_MANIFEST.json`、`docs/` 或其它 `test/`。
> 目的：为审计条目 `MON-SUP-02`（Monaco LSP client）提供可机检的映射证据，并纠正该条目中**已过期**的描述。

## 1. 结论摘要

`MON-SUP-02` 当前 `status: UNVERIFIED`、`flutter.files: []`、`tests.result: NO_TEST`，其 `differences` 第 1 条声称：

> **MON-SUP-02-D1**：「Dart 侧尚无 monaco-lsp-client 等价实现：没有 LSP 传输、initialize/能力协商、文档同步或语言特性适配；现有语言能力仍走编辑器内部 provider registry。」

这条描述**与仓库事实不符**，已过期：

- `lib/src/monaco/lsp/` 已有 **11 个顶层文件 + 15 个子目录文件**（共 26 个 `.dart`），覆盖分帧、JSON-RPC、传输（in-memory + stdio）、`LspClient` 生命周期与重连、capabilities、文档同步、诊断（push + pull）、命令策略，以及 **22 个语言特性 provider**。
- `test/monaco/lsp/` 已有 **22 个测试文件 / 263 个测试用例**，其中包含真实 `dart run` 子进程 stdio 端到端测试（`lsp_client_stdio_test.dart`、`lsp_language_features_stdio_test.dart`）。
- 上游 22 个 `languageFeatures/Lsp*Feature.ts` **全部**有对应 Dart provider 与测试。

因此 `flutter.files: []` 与 `tests.result: NO_TEST` 同样过期。建议状态从 `UNVERIFIED` 改为 **`PARTIAL`**（理由见 §4）。

## 2. 上游基线

| 项 | 值 |
| --- | --- |
| 仓库 | `monaco-editor` |
| commit | `85549d05`（2026-11-13） |
| Monaco 版本 | `0.57.0` |
| 包 | `@vscode/monaco-lsp-client@0.1.0` |
| 路径 | `monaco-lsp-client/` |
| 文件数 | 44 |
| 顶层模块 | `LspClient`、`LspConnection`、`TextDocumentSynchronizer`、`LspCapabilitiesRegistry`、`LspCommandPolicy`、`LspCommands`、`ITextModelBridge`、`types`、`utils`、`index`、`generator` |
| 语言特性模块 | 22 个 `Lsp*Feature.ts` + `common.ts` |

上游 `LspClient.createFeatures()` 注册的 22 个 feature 是映射的核心对照面。

## 3. 映射表

状态词表：`implemented` / `partial` / `missing` / `not-applicable`（定义见 JSON `statusVocabulary`）。

### 3.1 核心模块（11）

| ID | 上游模块 | Dart 实现 | 测试 | 状态 |
| --- | --- | --- | --- | --- |
| LSP-01 | `LspClient` | `lsp_client.dart` | `lsp_client_test.dart`、`lsp_client_stdio_test.dart` | implemented |
| LSP-02 | `LspConnection` | `lsp_client.dart`、`json_rpc_connection.dart` | `lsp_client_test.dart`、`json_rpc_connection_test.dart` | partial |
| LSP-03 | `TextDocumentSynchronizer` | `document_sync/text_document_synchronizer.dart`、`text_document_registry.dart` | `text_document_synchronizer_test.dart`、`text_document_registry_test.dart` | implemented |
| LSP-04 | `LspCapabilitiesRegistry` | `lsp_capabilities.dart` | `lsp_capabilities_test.dart` | partial |
| LSP-05 | `LspCommandPolicy` | `lsp_command_policy.dart` | `lsp_command_policy_test.dart` | implemented |
| LSP-06 | `LspCommands` | `features/lsp_language_features.dart`、`lsp_command_policy.dart` | `lsp_language_features_test.dart` | partial |
| LSP-07 | `ITextModelBridge` | `text_document_synchronizer.dart`、`text_document_registry.dart` | `text_document_synchronizer_test.dart` | partial |
| LSP-08 | `utils`（Disposable/Store） | `lsp_disposable.dart` | `lsp_language_binding_test.dart` | partial |
| LSP-09 | `types.ts`（7514 行生成类型） | `lsp_capabilities.dart`、`lsp_converters.dart`、`features/lsp_language_types.dart`、`diagnostics/lsp_diagnostics.dart` | `lsp_converters_test.dart`、`lsp_language_converters_test.dart`、`lsp_extended_converters_test.dart` | partial |
| LSP-10 | `index`（入口 + WebSocket/worker/iframe 传输） | `lsp.dart`、`protocol.dart`、`transport/*` | `lsp_client_stdio_test.dart`、`lsp_language_features_stdio_test.dart` | partial |
| LSP-11 | `generator`（构建期 codegen） | — | — | not-applicable |

### 3.2 语言特性模块（23，含 `common.ts`）

| ID | 上游模块 | Dart provider | 测试 | 状态 |
| --- | --- | --- | --- | --- |
| LSP-F01 | `LspCompletionFeature` | `LspCompletionProvider` | `lsp_language_providers_test.dart` 等 | implemented |
| LSP-F02 | `LspHoverFeature` | `LspHoverProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F03 | `LspDefinitionFeature` | `LspDefinitionProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F04 | `LspDeclarationFeature` | `LspDeclarationProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F05 | `LspTypeDefinitionFeature` | `LspTypeDefinitionProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F06 | `LspImplementationFeature` | `LspImplementationProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F07 | `LspReferencesFeature` | `LspReferencesProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F08 | `LspDocumentHighlightFeature` | `LspDocumentHighlightProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F09 | `LspDocumentSymbolFeature` | `LspDocumentSymbolProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F10 | `LspRenameFeature` | `LspRenameProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F11 | `LspCodeActionFeature` | `LspCodeActionProvider` | `lsp_language_providers_test.dart`、`lsp_resolve_providers_test.dart` | implemented |
| LSP-F12 | `LspCodeLensFeature` | `LspCodeLensProvider` | `lsp_extended_providers_test.dart` | implemented |
| LSP-F13 | `LspDocumentLinkFeature` | `LspDocumentLinkProvider` | `lsp_language_providers_test.dart`、`lsp_extended_providers_test.dart` | implemented |
| LSP-F14 | `LspFormattingFeature` | `LspFormattingProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F15 | `LspRangeFormattingFeature` | `LspRangeFormattingProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F16 | `LspOnTypeFormattingFeature` | `LspOnTypeFormattingProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F17 | `LspFoldingRangeFeature` | `LspFoldingRangeProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F18 | `LspSelectionRangeFeature` | `LspSelectionRangeProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F19 | `LspInlayHintsFeature` | `LspInlayHintProvider` | `lsp_extended_providers_test.dart` | implemented |
| LSP-F20 | `LspSemanticTokensFeature` | `LspSemanticTokensProvider` | `lsp_extended_providers_test.dart` | implemented |
| LSP-F21 | `LspSignatureHelpFeature` | `LspSignatureHelpProvider` | `lsp_language_providers_test.dart` | implemented |
| LSP-F22 | `LspDiagnosticsFeature` | `LspDiagnosticsFeature` + `LspDiagnosticsBinding` | `lsp_diagnostics_test.dart` | implemented |
| LSP-F23 | `common.ts`（共用助手） | `lsp_language_converters.dart`、`lsp_language_types.dart`、`lsp_converters.dart` | `lsp_language_converters_test.dart`、`lsp_extended_converters_test.dart`、`lsp_converters_test.dart` | implemented |

### 3.3 统计

| 指标 | 值 |
| --- | --- |
| 映射条目总数 | **34**（11 核心 + 23 特性） |
| `implemented` | **26** |
| `partial` | **7** |
| `missing` | **0** |
| `not-applicable` | **1** |
| Dart 顶层文件 | 11 |
| Dart 子目录文件 | 15（合计 26） |
| 本地测试文件 | 22（+ `support/` 4 个辅助文件） |
| 本地测试用例 | 263 |
| 上游 languageFeatures 模块 | 22（全部有对应实现） |

> 没有 `missing`：上游 22 个 feature 全部有 Dart 对应物。差距集中在**架构性能力**（动态注册、Web 传输、编辑器命令重写、完整协议类型表），不是特性缺失。

## 4. 建议 status 与理由

建议 `MON-SUP-02.status`：**`UNVERIFIED` → `PARTIAL`**

依据 manifest 的状态定义：

- `PARTIAL` =「存在可识别实现，但已确认至少缺少一个上游行为、API 或分支」。
- 不选 `VERIFIED`：本轮**未运行上游验收测试**（`monaco-lsp-client/test/LspCommandPolicy.test.ts` 未对照执行），且存在 7 个 `partial` 模块的确认差距。
- 不选 `MISSING`：实现广泛存在，26/34 模块 `implemented` 且有 263 个测试。
- 不选 `APPROXIMATE`：多数模块是行为等价移植，不是「不同架构但可用」。

### 4.1 已确认的 7 项差距（支撑 `partial`）

1. **LSP-04 动态能力注册缺失**：上游 `LspCapabilitiesRegistry.registerCapabilityHandler` / `addStaticClientCapabilities` 支持 `client/registerCapability` 动态注册分发（22 个 feature 都注册了 handler）；Dart 侧所有 `dynamicRegistration` 硬编码 `false`，`client/registerCapability` 只记日志并回 `null`（`lsp_client.dart:682`）。
2. **LSP-10 Web 传输缺失**：上游导出 `WebSocketTransport`、`createTransportToWorker`、`createTransportToIFrame`；Dart 侧只有 `StdioLspTransport`（VM/桌面）与 `InMemoryLspTransport`，Web 侧仅留 TODO 注释（`transport/lsp_transport.dart:5`）。
3. **LSP-06 编辑器命令重写缺失**：上游 `LspCommands` 用 `monaco.editor.registerCommand` 注册 `_monacoLspClient.executeServerCommand.<n>` 并重写 completion/codeLens/codeAction 的 `command`；Dart 侧把命令交回宿主（`LspCommandExecution`），不重写 command id。
4. **LSP-02 聚合类型形状不同**：上游 `LspConnection` 是 5 依赖聚合结构体；Dart 侧职责分散在 `LspClient` 字段与 `JsonRpcConnection`，无同名类型。
5. **LSP-07 模型桥接口缺失**：上游有 `ITextModelBridge` 抽象 + `assertTargetTextModel` 断言；Dart 侧直接绑定本仓 `Document` + `TextDocumentRegistry`。
6. **LSP-08 DisposableStore 缺失**：只有 `typedef LspDisposable = void Function()`，无批量注册/逆序释放容器。
7. **LSP-09 协议类型表不完整**：上游 `types.ts` 是 7514 行生成的全量 LSP 类型（含 `SemanticTokenTypes` 全表、`ErrorCodes`、`SymbolKind` 等）；Dart 侧是手写子集，语义 token 类型走字符串而非生成枚举。

### 4.2 Dart 侧超出上游的部分（不影响 status，但应记录）

- `protocol.dart` 纯协议子 barrel：零 Flutter 传递依赖，可在 plain Dart VM / isolate / worker 中运行（由 `fake_stdio_server.dart` 实际 `dart run` 验证）。
- `LspRestartPolicy` 重连退避（上游无重连逻辑）。
- pull diagnostics（`textDocument/diagnostic`）与 push diagnostics 并存。
- `LspClient` 显式状态机 `stopped/starting/running/restarting/stopping/failed` + `generation`。
- 请求级超时（默认 10s / initialize 15s / shutdown 2s）与 `$/cancelRequest` 双向取消。

## 5. 建议 manifest 文案（可直接粘贴）

### 5.1 `status` / `status_basis`

```json
"status": "PARTIAL",
"status_basis": "Dart 侧已存在 lib/src/monaco/lsp/ 的等价实现：11 个顶层文件 + 15 个子目录文件（26 个 .dart），覆盖分帧/JSON-RPC/传输/生命周期/能力协商/文档同步/诊断/命令策略，并实现上游 createFeatures() 的全部 22 个 languageFeatures 模块；test/monaco/lsp/ 22 个文件 263 个测试（含 dart run 子进程 stdio 端到端）。逐模块映射见 test/monaco/audit_support/LSP_CLIENT_MAPPING.json（34 条目：26 implemented / 7 partial / 1 not-applicable）。判为 PARTIAL 而非 VERIFIED 的原因：本轮未运行上游 monaco-lsp-client/test/LspCommandPolicy.test.ts 做行为对照，且存在 7 项已确认差距（动态能力注册 client/registerCapability 未分发、WebSocket/worker/iframe 传输缺失、编辑器命令 id 重写缺失、LspConnection 聚合类型缺失、ITextModelBridge 抽象缺失、DisposableStore 缺失、types.ts 全量协议类型未生成）。"
```

### 5.2 `flutter.files`（替换当前的空数组）

```json
"flutter": {
  "files": [
    "lib/src/monaco/lsp/lsp.dart",
    "lib/src/monaco/lsp/protocol.dart",
    "lib/src/monaco/lsp/lsp_client.dart",
    "lib/src/monaco/lsp/lsp_capabilities.dart",
    "lib/src/monaco/lsp/lsp_command_policy.dart",
    "lib/src/monaco/lsp/lsp_converters.dart",
    "lib/src/monaco/lsp/lsp_cancellation.dart",
    "lib/src/monaco/lsp/lsp_disposable.dart",
    "lib/src/monaco/lsp/lsp_errors.dart",
    "lib/src/monaco/lsp/lsp_refresh.dart",
    "lib/src/monaco/lsp/text_document_registry.dart",
    "lib/src/monaco/lsp/framing/lsp_frame_codec.dart",
    "lib/src/monaco/lsp/json_rpc/json_rpc_messages.dart",
    "lib/src/monaco/lsp/json_rpc/json_rpc_connection.dart",
    "lib/src/monaco/lsp/transport/lsp_transport.dart",
    "lib/src/monaco/lsp/transport/in_memory_lsp_transport.dart",
    "lib/src/monaco/lsp/transport/stdio_lsp_transport.dart",
    "lib/src/monaco/lsp/document_sync/text_document_synchronizer.dart",
    "lib/src/monaco/lsp/diagnostics/lsp_diagnostics.dart",
    "lib/src/monaco/lsp/diagnostics/lsp_diagnostics_binding.dart",
    "lib/src/monaco/lsp/features/lsp_diagnostics_feature.dart",
    "lib/src/monaco/lsp/features/lsp_language_types.dart",
    "lib/src/monaco/lsp/features/lsp_language_converters.dart",
    "lib/src/monaco/lsp/features/lsp_language_features.dart",
    "lib/src/monaco/lsp/features/lsp_language_feature_binding.dart",
    "lib/src/monaco/lsp/features/lsp_extended_providers.dart"
  ],
  "symbols": []
}
```

### 5.3 `tests`

```json
"tests": {
  "existing": [
    "test/monaco/lsp/json_rpc_connection_test.dart",
    "test/monaco/lsp/json_rpc_messages_test.dart",
    "test/monaco/lsp/lsp_capabilities_test.dart",
    "test/monaco/lsp/lsp_client_stdio_test.dart",
    "test/monaco/lsp/lsp_client_test.dart",
    "test/monaco/lsp/lsp_command_policy_test.dart",
    "test/monaco/lsp/lsp_converters_test.dart",
    "test/monaco/lsp/lsp_diagnostics_test.dart",
    "test/monaco/lsp/lsp_extended_binding_test.dart",
    "test/monaco/lsp/lsp_extended_converters_test.dart",
    "test/monaco/lsp/lsp_extended_providers_test.dart",
    "test/monaco/lsp/lsp_frame_codec_test.dart",
    "test/monaco/lsp/lsp_language_binding_test.dart",
    "test/monaco/lsp/lsp_language_converters_test.dart",
    "test/monaco/lsp/lsp_language_features_stdio_test.dart",
    "test/monaco/lsp/lsp_language_features_test.dart",
    "test/monaco/lsp/lsp_language_providers_test.dart",
    "test/monaco/lsp/lsp_language_service_integration_test.dart",
    "test/monaco/lsp/lsp_refresh_test.dart",
    "test/monaco/lsp/lsp_resolve_providers_test.dart",
    "test/monaco/lsp/text_document_registry_test.dart",
    "test/monaco/lsp/text_document_synchronizer_test.dart",
    "test/monaco/audit_support/support_mapping_test.dart"
  ],
  "upstream_derived": [],
  "result": "PASS",
  "note": "test/monaco/lsp/ 22 个文件 263 个用例全部通过；test/monaco/audit_support/support_mapping_test.dart 14 个用例守护本映射表防漂移。upstream_derived 为空：尚未把上游 monaco-lsp-client/test/LspCommandPolicy.test.ts 逐条移植。"
}
```

### 5.4 `evidence`

```json
"evidence": [
  "docs/porting_audit/source_inventory.json",
  "docs/porting_audit/monaco_file_index.json",
  "test/monaco/audit_support/LSP_CLIENT_MAPPING.json",
  "test/monaco/audit_support/README.md",
  "test/monaco/lsp/README.md"
]
```

### 5.5 `differences`（替换已过期的 D1）

```json
[
  {
    "id": "MON-SUP-02-D1",
    "summary": "Dart 侧已存在等价实现（lib/src/monaco/lsp/，26 个 .dart）：分帧/JSON-RPC/in-memory+stdio 传输/生命周期与重连/能力协商/文档同步/push+pull 诊断/命令策略，以及上游 createFeatures() 全部 22 个 languageFeatures 的 provider 与 language provider 桥。原「Dart 侧尚无 monaco-lsp-client 等价实现」的描述已过期。"
  },
  {
    "id": "MON-SUP-02-D2",
    "summary": "已完成逐模块映射与测试归属（34 条目，见 test/monaco/audit_support/LSP_CLIENT_MAPPING.json）；仍缺上游行为对照：未执行 monaco-lsp-client/test/LspCommandPolicy.test.ts，也未对 22 个 feature 做上游用例逐条移植（upstream_derived 为空）。"
  },
  {
    "id": "MON-SUP-02-D3",
    "summary": "架构性差距（7 项）：① 不支持 client/registerCapability 动态能力注册（dynamicRegistration 全为 false）；② 无 WebSocket/worker/iframe 传输（仅 stdio 与 in-memory）；③ 无编辑器命令 id 重写（上游 _monacoLspClient.executeServerCommand.<n>）；④ 无 LspConnection 聚合类型；⑤ 无 ITextModelBridge 抽象与 assertTargetTextModel；⑥ 无 DisposableStore；⑦ types.ts 7514 行全量协议类型未生成（手写子集）。"
  }
]
```

### 5.6 `open_issues`

```json
"open_issues": [
  "移植上游 monaco-lsp-client/test/LspCommandPolicy.test.ts 为 Dart 对照测试，并补 22 个 feature 的上游用例（当前 tests.upstream_derived 为空）。",
  "实现 client/registerCapability / client/unregisterCapability 动态能力注册分发，替换 lsp_capabilities.dart 中硬编码的 dynamicRegistration: false。",
  "补齐 Web 侧传输：WebSocketTransport、worker 与 iframe 传输（当前 transport/lsp_transport.dart 仅 TODO 注释）。",
  "决定是否需要 LspConnection 聚合类型、ITextModelBridge 抽象与 DisposableStore 容器，以达成逐符号等价；否则在文档中记录为有意偏离。",
  "评估是否引入 LSP 类型生成器以覆盖 types.ts 全量协议类型（含 SemanticTokenTypes/ErrorCodes/SymbolKind 等枚举）。",
  "D2 仅要求 css/html/json/typescript 内置语言与 LSP/worker；其余 76 个可选 language definitions 不纳入本条目。"
]
```

## 6. 防漂移测试

`support_mapping_test.dart`（14 个用例）在 `flutter test test/monaco/audit_support` 下守护本映射表：

1. **schema**：顶层字段齐全、`upstreamCommit` 是十六进制 SHA、`auditEntry == "MON-SUP-02"`、status 词表覆盖所有取值、entry id 唯一。
2. **entries**：每个 entry 有 `status` + 非空 `evidence`；非 `not-applicable` 必须引用本地文件；`implemented` 必须引用测试；引用的 Dart/测试文件**必须存在**；本地路径必须落在 `lib/src/monaco/lsp/` 或 `test/monaco/lsp/` 之下。
3. **stats**：`total` 与 `byStatus` 与实际 entries 一致；`localTopLevelFiles`/`localSubdirFiles`/`localTestFiles`/`localTestCount` 与磁盘实时统计一致（新增 LSP 测试后必须同步 JSON，否则红灯）；核心/特性条目计数一致。
4. **upstream**：上游 checkout 存在时，每个 `upstreamPath` 必须存在；`languageFeatures/Lsp*Feature.ts` 模块数必须等于已映射的 feature 数（上游增删 feature 即红灯）。checkout 不存在时**跳过而非失败**（CI 无 Monaco checkout 仍可通过）。

## 7. 复现

```bash
flutter test test/monaco/audit_support
dart analyze test/monaco/audit_support
```

上游校验依赖本机 checkout：

```bash
cd /Users/zhouguiqing/Documents/Code/Html/monaco-editor
git rev-parse --short HEAD   # 期望 85549d05
```

## 8. 相关文件

| 文件 | 说明 |
| --- | --- |
| `LSP_CLIENT_MAPPING.json` | 机器可读映射表（34 条目 + 统计），`support_mapping_test.dart` 的校验对象 |
| `support_mapping_test.dart` | 防漂移测试（14 用例） |
| `../../lib/src/monaco/lsp/` | 被映射的 Dart 实现（只读引用，未修改） |
| `../lsp/README.md` | LSP 实现侧的 WP8-B/F/G 设计与测试地图 |
