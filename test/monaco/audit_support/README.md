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

---

# MON-SUP-01 证据：VS Code `src/vs/platform` ↔ Dart 能力入口映射

> 本节由 `PLATFORM_MAPPING.json` + `support_mapping_test.dart` 的 `MON-SUP-01` 分组守护。
> 上方 `MON-SUP-02`（LSP client）内容保持不变；本节只追加，不改写。
> 写范围仍为 `test/monaco/audit_support/`。

## 9. 结论摘要

`MON-SUP-01`（`VS Code platform layer (D1 dependency closure)`）当前 `status: UNVERIFIED`，
`differences` 中 D1/D2 明确写着「仅完成 D1 机械库存与文件主归属」「尚未建立 platform 服务 →
Dart 能力的逐项映射」。本节把 D2 这条结论落实为可机检的映射表。

需要澄清一处**描述精度**问题（不是「事实错误」，而是范围误读风险）：

> `upstream_behavior` 写的是「平台层只移植影响编辑器功能的 Dart 行为，**不要求整体翻译平台服务**」。

因此 `MON-SUP-01` 的验收标准**不是**「`src/vs/platform` 的 4586 个文件都有 Dart 对应物」——
那既不可能也不符合条目自身定义。可判定的标准是：

1. 任务点名的 **16 个 platform 模块**（commands / contextkey / keybinding / markers / actions /
   opener / notification / quickinput / instantiation / editor / webWorker / theme / storage /
   files / telemetry / configuration）**逐项**给出 Dart 入口或「不移植 + 原因」；
2. 每项都有**可验证证据**（Dart 文件路径 + 测试文件路径 + 具体符号行号）；
3. 平台层「与编辑器无关的部分」明确记为 `not-ported` 而不是遗漏。

本节的 20 条目覆盖了全部 16 个必需模块（另加 accessibility / clipboard / progress / dnd 4 个
编辑器直接依赖的模块）。结论是：**编辑器所需的平台能力已基本具备，缺口集中在 workbench 专属
基础设施（DI 容器、文件系统、遥测、持久化、Web Worker）**——这些在 Monaco standalone 里同样
不提供，属于有意的架构裁剪。

## 10. 上游基线

| 项 | 值 |
| --- | --- |
| 仓库 | `microsoft/vscode` |
| commit | `bfbf12b35b9`（2026-11-21） |
| 版本 | `1.148.0` |
| 路径 | `src/vs/platform/` |
| 顶层模块目录 | 112 |
| 条目库存文件数 | 4586（manifest `source.files`） |
| 本条目要求映射的模块 | 16 |

上游校验依赖本机 checkout：

```bash
cd /Users/zhouguiqing/Documents/Code/Html/vscode
git rev-parse --short HEAD   # 期望 bfbf12b35b9
```

## 11. 映射表（20 条目）

状态词表：`implemented` / `partial` / `not-ported` / `not-applicable`
（定义见 `PLATFORM_MAPPING.json` 的 `statusVocabulary`）。

> 注意：SUP-01 用 `not-ported` 而非 SUP-02 的 `missing`。原因是平台层「不移植」多为**有意裁剪**
> 而非「尚未发现」，词义必须区分，否则会误导后续排期。

### 11.1 任务点名的 16 个模块

| ID | 上游模块 | 上游路径 | Dart 入口 | 测试 | 状态 |
| --- | --- | --- | --- | --- | --- |
| SUP-01 | commands | `commands/common/commands.ts` | `command_catalog.dart`、controller `registerCommand`/`executeCommand`/`unregisterCommand`、`Monaco.registerCommand` | `command_catalog_test.dart`、`command_registry_lifecycle_test.dart` | partial |
| SUP-02 | contextkey | `contextkey/common/contextkey.ts` | `context_key_service.dart`（`evaluate` + when 解析器）、`diff_editor_context_keys.dart` | `context_key_service_test.dart`、`diff_editor_context_and_commands_test.dart` | partial |
| SUP-03 | keybinding | `keybinding/common/keybinding.ts` | `keybinding.dart`、`default_keybindings.dart`、`keybinding_label.dart`、`input/flutter_keymap.dart` | `keybinding_test.dart`、`contrib_keybindings_test.dart`、`flutter_keymap_test.dart` | partial |
| SUP-04 | markers | `markers/common/markerService.ts` | `language/marker_service.dart`、`controller/marker_navigation.dart` | `marker_service_upstream_test.dart`、`marker_service_events_test.dart`、`marker_navigation_test.dart` | partial |
| SUP-05 | actions | `actions/common/actions.ts` | `command_catalog.dart`（`MonacoCommandMetadata`）、`controller/floating_menu.dart` | `command_catalog_test.dart`、`contextmenu_upstream_test.dart`、`floating_menu_test.dart` | partial |
| SUP-06 | opener | `opener/common/opener.ts` | `Monaco.registerLinkOpener`/`registerEditorOpener`/`openLink`/`openEditor`、`SemiCodeEditor.onOpenLink`/`onOpenLocation` | `monaco_test.dart`、`links_upstream_test.dart` | **implemented** |
| SUP-07 | notification | `notification/common/notification.ts` | `SemiCodeEditor._announce`（`SemanticsService`）、`MonacoMessageController`、提示对话框 | `read_only_message_test.dart`、`unusual_line_terminators_widget_test.dart`、`tab_focus_mode_widget_test.dart` | partial |
| SUP-08 | quickinput | `quickinput/common/quickInput.ts` | `quick_access.dart`（`QuickAccessRegistry`）、`MonacoCommandQuickPick`、`MonacoQuickAccessCommands` | `quick_access_registry_test.dart`、`quick_command_test.dart`、`quick_help_test.dart`、`quick_outline_upstream_test.dart` | partial |
| SUP-09 | instantiation | `instantiation/common/instantiation.ts` | `Monaco` 单例（`models`/`markers`/`tokenizers`/命令表/键位表） | `monaco_test.dart`、`monaco_tokenization_api_test.dart` | not-ported |
| SUP-10 | editor | `editor/common/editor.ts` | `SemiCodeEditor`、`MonacoEditorView`、`MonacoModel`（`uri`）、`MonacoModelService` | `semi_code_editor_test.dart`、`monaco_editor_view_test.dart`、`model_service_upstream_test.dart` | partial |
| SUP-11 | webWorker | `webWorker/browser/webWorkerService.ts` | `Monaco.createWebWorker`（显式 `UnsupportedError`）、`lines_diff_computers.dart`（主 isolate 计算） | `monaco_test.dart` | not-ported |
| SUP-12 | theme | `theme/common/themeService.ts` | `upstream_theme_colors.dart`（4 套完整颜色表）、`monaco_builtin_themes.dart`（`MonacoThemes`）、`SemiCodeTheme` | `monaco_builtin_themes_test.dart`、`semi_code_view_test.dart`、`diff_theme_test.dart`、`high_contrast_facade_test.dart` | partial |
| SUP-13 | storage | `storage/common/storage.ts` | `command_history.dart`（`CommandsHistoryStorage` 接缝 + 内存实现） | `command_history_test.dart` | not-ported |
| SUP-14 | files | `files/common/files.ts` | 宿主 URI/打开回调（`MonacoModel.uri`、`onOpenLocation`、`registerEditorOpener`） | `model_service_upstream_test.dart`、`links_upstream_test.dart` | not-ported |
| SUP-15 | telemetry | `telemetry/common/telemetry.ts` | `computeDiffTelemetryEventName`（仅事件名常量） | `diff_editor_api_test.dart` | not-ported |
| SUP-16 | configuration | `configuration/common/configuration.ts` | `MonacoEditorOptions`、`options_registry.dart`（`MonacoOptionSpec`/`MonacoOptionStatus`） | `options_behavior_test.dart`、`behavior/options_behavior_test.dart`、`imperative_capability_matrix_test.dart` | partial |

### 11.2 额外覆盖的 4 个编辑器直接依赖模块

| ID | 上游模块 | 上游路径 | Dart 入口 | 测试 | 状态 |
| --- | --- | --- | --- | --- | --- |
| SUP-17 | accessibility | `accessibility/common/accessibility.ts` | `SemanticsService` 公告 + Flutter `Semantics` 树、controller 公告事件 | `anchor_select_aria_model_test.dart`、`tab_focus_mode_widget_test.dart` | partial |
| SUP-18 | clipboard | `clipboard/common/clipboardService.ts` | `MonacoClipboard` 接缝、`MemoryMonacoClipboard`、`FlutterMonacoClipboard` | `clipboard_commands_test.dart`、`upstream_input_parity_test.dart` | partial |
| SUP-19 | progress | `progress/common/progress.ts` | `inline_progress.dart`（`InlineProgressManager`） | `inline_progress_test.dart` | partial |
| SUP-20 | dnd | `dnd/browser/dnd.ts` | `drop_into_editor.dart`（`EditorMimeTypes`/`EditorDataTransfer`/`DocumentDropEdit`） | `drop_into_editor_widget_test.dart`、`drop_into_editor_controller_test.dart`、`drop_into_editor_providers_test.dart` | partial |

### 11.3 统计

| 指标 | 值 |
| --- | --- |
| 映射条目总数 | **20** |
| `implemented` | **1**（opener） |
| `partial` | **14** |
| `not-ported` | **5**（instantiation / webWorker / storage / files / telemetry） |
| `not-applicable` | **0** |
| 任务要求的 16 个模块 | **16/16 全部有条目** |
| 去重 Dart 实现文件 | 31 |
| 去重测试文件 | 43 |
| 已记录缺口条数 | 73 |

> `not-applicable` 为 0 是有意的：`src/vs/platform` 里确实有构建期/纯 TS 的模块（如
> `jsonschemas`、`sandbox`），但它们不在本条目要求映射的 16 个模块内，因此没有条目需要
> 打 `not-applicable`。若后续扩展映射范围，这些模块才应进入词表。

## 12. 建议 status 与理由

建议 `MON-SUP-01.status`：**`UNVERIFIED` → `PARTIAL`**

依据 manifest 的状态定义：

- `PARTIAL` =「存在可识别实现，但已确认至少缺少一个上游行为、API 或分支」。
  本条目 14/20 条目为 `partial`、5 条 `not-ported`，缺口已逐条登记，完全符合。
- 不选 `VERIFIED`：本轮**未运行任何上游验收测试**（VS Code `src/vs/platform/**/test/` 未对照执行），
  且 5 个 `not-ported` 模块是明确缺失，不是「已确认不需要」。
- 不选 `MISSING`：16/16 必需模块都有映射结论，编辑器侧能力（命令/上下文键/键位/标记/主题/
  选项/打开器/快速输入）均已实现并有测试。
- 不选 `APPROXIMATE`：主要实现是行为等价移植（颜色表逐项、marker 分区语义、命令元数据），
  不是「架构不同但可用」的近似物。

### 12.1 5 个 `not-ported` 模块的性质（关键：都是有意裁剪，非疏漏）

| 模块 | 上游职责 | Dart 替代路径 | 为什么不需要 |
| --- | --- | --- | --- |
| instantiation | DI 容器（`createDecorator`/`serviceIds`） | `Monaco` 单例直接持有服务，宿主以构造参数/回调注入 | Monaco standalone 也不暴露 DI 容器；编辑器无扩展宿主 |
| webWorker | worker 生命周期管理 | `createWebWorker` 显式抛 `UnsupportedError`；diff 在主 isolate 计算 | Dart 无 Web Worker；行 diff 语义一致，仅缺并发隔离 |
| storage | 分层持久化（APPLICATION/PROFILE/WORKSPACE） | `CommandsHistoryStorage` 接缝 + 内存实现，宿主可注入 | 编辑器只需「最近命令」历史；跨会话持久化是宿主职责 |
| files | 文件系统服务与 provider 路由 | 模型 URI 仅作身份字符串，内容由宿主传入；打开走 `onOpenLocation` | Monaco standalone 同样不提供 `IFileService` |
| telemetry | 遥测上报与隐私分级 | 仅保留事件名常量，编辑器不产生网络上报 | 有意的隐私/体积裁剪 |

### 12.2 14 个 `partial` 的共性缺口（支撑 `partial`）

差距集中在**workbench 专属基础设施**，而不是编辑器行为：

1. **命令层（SUP-01）**：无 `onWillExecuteCommand`/`onDidExecuteCommand` 事件、无
   `registerCommandAlias`、无 `getCommands()` 注册表快照、无 `ICommandMetadata.args` 约束校验。
2. **上下文键（SUP-02）**：不支持 `<`/`<=`/`>`/`>=` 比较；无 `RawContextKey`/AST/`serialize()`；
   无作用域（child/scoped）与 overrides 栈。
3. **键位（SUP-03）**：无用户自定义键位覆盖与 `onDidUpdateKeybindings` 事件语义（仅有
   `keybindingRevision` 计数器）；无 `AbstractKeybindingService` 的 chord 累积定时器。
4. **标记（SUP-04）**：无 `installResourceFilter`、`getStatistics()`、`isSourceTruncated()`；
   变更事件同步触发（上游用 `MicrotaskEmitter` 合并到微任务）。
5. **动作/菜单（SUP-05）**：无 `MenuId`/`MenuRegistry`/`IMenuService` 贡献注册表，
   右键菜单分组在 `floating_menu` 内硬编码。
6. **通知（SUP-07）**：无 `INotificationService` 四级通道、`NotificationPriority`、
   `NeverShowAgainScope`、`INotificationActions`。
7. **快速输入（SUP-08）**：无通用 `IQuickPick`/`IInputOptions` 控件模型、无多步 quick input 状态机。
8. **编辑器输入（SUP-10）**：无 `IEditorInput` 抽象（模型直接承载内容）、无
   `EditorActivation`/`EditorResolution`/`EditorOpenSource`。
9. **主题（SUP-12）**：无 `IThemeService`/`IColorRegistry` 运行时注册（扩展无法 `registerColor`）、
   无 `IThemingParticipant`、无文件/产品图标主题。
10. **配置（SUP-16）**：无 `IConfigurationService`/`ConfigurationTarget` 分层、
    无 `IConfigurationChangeEvent`/`IInspectValue`、无 schema 贡献。
11. **无障碍（SUP-17）**：`accessibilitySupport`/`accessibilityPageSize` 为 `explicitException`
    （仅存值），无 `AccessibleView`、无 `CONTEXT_ACCESSIBILITY_MODE_ENABLED`。
12. **剪贴板（SUP-18）**：仅纯文本读写；无 `readFindText`/`readResources`/`readImage`。
13. **进度（SUP-19）**：仅编辑器内联进度；无 `ProgressLocation` 全局位置与 `IProgressIndicator`。
14. **拖放（SUP-20）**：仅编辑器 drop into editor；无 `CodeDataTransfers` 全局表、
    `LocalSelectionTransfer`、资源拖放处理器。

### 12.3 Dart 侧超出上游的部分（不影响 status，但应记录）

- 模型资源键接受**任意宿主对象**（`Document`/`Uri`/`MonacoModel`），上游固定为 `URI`。
- `MarkerService` 变更事件**同步**触发，比上游微任务合并更适合 Flutter 的帧内一致性。
- `MonacoClipboard` 是可注入接缝，控制器保持**纯 Dart**（可在无 Flutter 环境运行）。
- `options_registry.dart` 逐项标注 `implemented`/`partial`/`explicitException`，比上游更显式地
  承认差距。

## 13. 建议 manifest 文案（可直接粘贴）

### 13.1 `status` / `status_basis`

```json
"status": "PARTIAL",
"status_basis": "已建立 src/vs/platform → Dart 能力的逐项映射证据：test/monaco/audit_support/PLATFORM_MAPPING.json 共 20 条目（1 implemented / 14 partial / 5 not-ported / 0 not-applicable），覆盖任务要求的全部 16 个 platform 模块（commands/contextkey/keybinding/markers/actions/opener/notification/quickinput/instantiation/editor/webWorker/theme/storage/files/telemetry/configuration），另加 accessibility/clipboard/progress/dnd 4 个编辑器直接依赖模块；共引用 31 个去重 Dart 实现文件与 43 个去重测试文件，每条附符号级 evidence。编辑器所需的平台能力已基本具备：命令注册/执行/注销、when 表达式求值、三平台键位与双段 chord、owner/resource 标记分区与导航、命令元数据驱动的右键菜单与快速输入、4 套内置主题完整颜色表、强类型编辑器选项、链接/位置打开器、读屏公告与剪贴板接缝。判为 PARTIAL 而非 VERIFIED 的原因：本轮未运行任何上游 src/vs/platform/**/test/ 验收测试；5 个模块为有意裁剪的 not-ported（instantiation 用 Monaco 单例替代 DI 容器、webWorker 显式 UnsupportedError、storage 用 CommandsHistoryStorage 接缝、files 交给宿主、telemetry 仅保留事件名常量）；14 个 partial 模块存在已登记的 workbench 专属缺口（命令执行事件、用户键位覆盖、MenuRegistry、INotificationService、通用 IQuickPick、IConfigurationService 分层、IColorRegistry 运行时注册等），详见 PLATFORM_MAPPING.json 各条 gaps。"
```

### 13.2 `flutter.files`（替换当前 10 个候选文件）

```json
"flutter": {
  "files": [
    "lib/src/monaco/commands/command_catalog.dart",
    "lib/src/monaco/commands/context_key_service.dart",
    "lib/src/monaco/commands/keybinding.dart",
    "lib/src/monaco/commands/default_keybindings.dart",
    "lib/src/monaco/commands/keybinding_label.dart",
    "lib/src/monaco/commands/quick_access.dart",
    "lib/src/monaco/commands/command_history.dart",
    "lib/src/monaco/commands/command_match.dart",
    "lib/src/monaco/commands/tf_idf.dart",
    "lib/src/monaco/controller/monaco_editor_controller.dart",
    "lib/src/monaco/controller/marker_navigation.dart",
    "lib/src/monaco/controller/editor_options.dart",
    "lib/src/monaco/controller/options_registry.dart",
    "lib/src/monaco/controller/read_only_message.dart",
    "lib/src/monaco/controller/floating_menu.dart",
    "lib/src/monaco/controller/clipboard.dart",
    "lib/src/monaco/controller/inline_progress.dart",
    "lib/src/monaco/controller/tab_focus_mode.dart",
    "lib/src/monaco/language/marker_service.dart",
    "lib/src/monaco/language/navigation.dart",
    "lib/src/monaco/input/flutter_keymap.dart",
    "lib/src/monaco/input/flutter_clipboard.dart",
    "lib/src/monaco/editor_view/semi_code_editor.dart",
    "lib/src/monaco/editor_view/monaco_editor_view.dart",
    "lib/src/monaco/editor_view/semi_code_view.dart",
    "lib/src/monaco/editor_view/monaco_builtin_themes.dart",
    "lib/src/monaco/editor_view/upstream_theme_colors.dart",
    "lib/src/monaco/editor_view/upstream_textmate_themes.dart",
    "lib/src/monaco/editor_view/drop_into_editor.dart",
    "lib/src/monaco/diff/editor/diff_editor_context_keys.dart",
    "lib/src/monaco/diff/editor/diff_editor_api.dart",
    "lib/src/monaco/standalone/monaco.dart"
  ],
  "symbols": [
    "MonacoCommandCatalog",
    "MonacoCommandMetadata",
    "MonacoCommandQuickPick",
    "MonacoQuickAccessCommands",
    "ContextKeyService",
    "EditorKey",
    "EditorKeyChord",
    "KeybindingRule",
    "KeybindingResolver",
    "defaultMonacoKeybindings",
    "formatMonacoKeybinding",
    "currentMonacoOperatingSystem",
    "editorKeyFor",
    "QuickAccessRegistry",
    "QuickAccessProviderDescriptor",
    "CommandsHistoryStorage",
    "CommandsHistory",
    "InMemoryCommandsHistoryStorage",
    "MarkerService",
    "MarkerData",
    "MarkerSeverity",
    "MarkerTag",
    "MarkerChange",
    "MarkerNavigationController",
    "MarkerList",
    "MonacoEditorOptions",
    "MonacoOptionSpec",
    "MonacoOptionStatus",
    "MonacoMessageController",
    "FloatingMenuAction",
    "FloatingMenuConfig",
    "ResolvedFloatingMenu",
    "MonacoClipboard",
    "MemoryMonacoClipboard",
    "FlutterMonacoClipboard",
    "InlineProgressManager",
    "InlineProgressOperation",
    "SemiCodeEditor",
    "MonacoEditorView",
    "SemiCodeTheme",
    "MonacoThemes",
    "MonacoTheme",
    "vsThemeColors",
    "vsDarkThemeColors",
    "hcBlackThemeColors",
    "hcLightThemeColors",
    "EditorMimeTypes",
    "EditorDataTransfer",
    "DocumentDropEdit",
    "Monaco",
    "Monaco.instance",
    "MonacoModelService",
    "MonacoModel",
    "MonacoLinkOpener",
    "MonacoCodeEditorOpener",
    "MonacoLocation",
    "computeDiffTelemetryEventName"
  ]
}
```

### 13.3 `tests`

```json
"tests": {
  "existing": [
    "test/monaco/commands/command_catalog_test.dart",
    "test/monaco/commands/command_history_test.dart",
    "test/monaco/commands/command_match_test.dart",
    "test/monaco/commands/context_key_service_test.dart",
    "test/monaco/commands/contrib_keybindings_test.dart",
    "test/monaco/commands/keybinding_test.dart",
    "test/monaco/commands/quick_access_registry_test.dart",
    "test/monaco/commands/marker_navigation_keybindings_test.dart",
    "test/monaco/commands/toggle_high_contrast_command_test.dart",
    "test/monaco/commands/tf_idf_test.dart",
    "test/monaco/controller/marker_navigation_test.dart",
    "test/monaco/controller/floating_menu_test.dart",
    "test/monaco/controller/read_only_message_test.dart",
    "test/monaco/controller/clipboard_commands_test.dart",
    "test/monaco/controller/inline_progress_test.dart",
    "test/monaco/controller/toggle_tab_focus_mode_test.dart",
    "test/monaco/controller/upstream_input_parity_test.dart",
    "test/monaco/controller/monaco_editor_controller_test.dart",
    "test/monaco/language/marker_service_upstream_test.dart",
    "test/monaco/language/marker_service_events_test.dart",
    "test/monaco/input/flutter_keymap_test.dart",
    "test/monaco/input/marker_navigation_keymap_test.dart",
    "test/monaco/input/tab_key_bridge_test.dart",
    "test/monaco/input/text_input_bridge_test.dart",
    "test/monaco/editor_view/semi_code_editor_test.dart",
    "test/monaco/editor_view/monaco_editor_view_test.dart",
    "test/monaco/editor_view/semi_code_view_test.dart",
    "test/monaco/editor_view/monaco_builtin_themes_test.dart",
    "test/monaco/editor_view/links_upstream_test.dart",
    "test/monaco/editor_view/contextmenu_upstream_test.dart",
    "test/monaco/editor_view/quick_command_test.dart",
    "test/monaco/editor_view/quick_help_test.dart",
    "test/monaco/editor_view/quick_outline_upstream_test.dart",
    "test/monaco/editor_view/tab_focus_mode_widget_test.dart",
    "test/monaco/editor_view/anchor_select_aria_model_test.dart",
    "test/monaco/editor_view/unusual_line_terminators_widget_test.dart",
    "test/monaco/editor_view/drop_into_editor_widget_test.dart",
    "test/monaco/editor_view/drop_into_editor_controller_test.dart",
    "test/monaco/editor_view/drop_into_editor_providers_test.dart",
    "test/monaco/editor_view/imperative_capability_matrix_test.dart",
    "test/monaco/editor_view/find_shortcuts_platform_test.dart",
    "test/monaco/standalone/monaco_test.dart",
    "test/monaco/standalone/model_service_upstream_test.dart",
    "test/monaco/standalone/command_registry_lifecycle_test.dart",
    "test/monaco/standalone/diff_editor_context_and_commands_test.dart",
    "test/monaco/standalone/high_contrast_facade_test.dart",
    "test/monaco/standalone/diff_editor_api_test.dart",
    "test/monaco/diff/diff_theme_test.dart",
    "test/monaco/languages/monaco_tokenization_api_test.dart",
    "test/monaco/options_behavior_test.dart",
    "test/monaco/behavior/options_behavior_test.dart",
    "test/monaco/audit_support/support_mapping_test.dart"
  ],
  "upstream_derived": [],
  "result": "PASS",
  "note": "上列 52 个本地测试文件实测 852 个用例全部通过（flutter test 输出 +852: All tests passed!）；其中 test/monaco/audit_support/support_mapping_test.dart 含 15 个 MON-SUP-01 用例守护 PLATFORM_MAPPING.json 防漂移（schema/词表/evidence/文件存在/路径越界/16 模块覆盖/stats 一致/上游路径存在/模块目录存在），加上原有 14 个 SUP-02 用例共 29 个。upstream_derived 为空：尚未把 VS Code src/vs/platform/**/test/ 逐条移植为 Dart 对照测试，这也是 status 停在 PARTIAL 而非 VERIFIED 的主因。"
}
```

### 13.4 `evidence`

```json
"evidence": [
  "docs/porting_audit/source_inventory.json",
  "docs/porting_audit/monaco_file_index.json",
  "test/monaco/audit_support/PLATFORM_MAPPING.json",
  "test/monaco/audit_support/README.md",
  "test/monaco/audit_support/support_mapping_test.dart",
  "test/monaco/common/UPSTREAM_MAPPING.json",
  "test/monaco/audit_core/CORE19_CONTRIBUTIONS.json"
]
```

### 13.5 `differences`（替换 D1/D2，保留 D3）

```json
[
  {
    "id": "MON-SUP-01-D1",
    "summary": "D1 机械库存与文件主归属已完成，并在本轮补上 D2 要求的逐项映射：test/monaco/audit_support/PLATFORM_MAPPING.json 用 20 条目把任务点名的 16 个 src/vs/platform 模块（commands/contextkey/keybinding/markers/actions/opener/notification/quickinput/instantiation/editor/webWorker/theme/storage/files/telemetry/configuration）逐一映射到 lib/src/monaco/ 的能力入口，另加 accessibility/clipboard/progress/dnd 4 个编辑器直接依赖模块；每条含 upstreamPath + 符号级 evidence + Dart 文件 + 测试文件 + gaps。"
  },
  {
    "id": "MON-SUP-01-D2",
    "summary": "原「所列 Flutter 文件只是候选 Dart 入口，尚未建立 platform 服务 → Dart 能力的逐项映射」已过期：映射已建立且由 support_mapping_test.dart 的 15 个 MON-SUP-01 用例机检（文件存在、路径不越界、16 模块全覆盖、stats 与 entries 一致、上游路径与模块目录存在）。结论为 1 implemented（opener）/ 14 partial / 5 not-ported，编辑器所需平台能力已基本具备。"
  },
  {
    "id": "MON-SUP-01-D3",
    "summary": "`src/vs/platform/agentHost` 等与 Monaco 编辑器核心无直接关系的服务仍按“全部文件”纳入库存（4586 文件、112 个顶层模块）；本条目只映射其中影响编辑器的 16+4 个模块，其余模块不逐一映射，理由是本条目 upstream_behavior 已声明「不要求整体翻译平台服务」。如需裁剪 source.files 范围须另行记录，本轮不擅自排除。"
  },
  {
    "id": "MON-SUP-01-D4",
    "summary": "5 个 not-ported 模块均为有意裁剪而非疏漏：instantiation（用 Monaco 单例替代 createDecorator/serviceIds 依赖注入容器）、webWorker（createWebWorker 显式抛 UnsupportedError，行 diff 改在主 isolate 计算）、storage（用 CommandsHistoryStorage 接缝 + 内存实现，宿主可注入）、files（模型 URI 仅作身份字符串，文件读写交给宿主 onOpenLocation/registerEditorOpener）、telemetry（仅保留 diffEditor.computeDiff 事件名常量，编辑器不产生网络上报）。"
  },
  {
    "id": "MON-SUP-01-D5",
    "summary": "14 个 partial 模块的缺口集中在 workbench 专属基础设施，不影响编辑器行为：无 onWillExecuteCommand/onDidExecuteCommand 与 registerCommandAlias；contextkey 不支持 < <= > >= 与 RawContextKey AST；无用户键位覆盖（keybindings.json）与 onDidUpdateKeybindings；markers 无 installResourceFilter/getStatistics/isSourceTruncated；无 MenuId/MenuRegistry/IMenuService；无 INotificationService 四级通道与 NotificationPriority；无通用 IQuickPick/IInputOptions；无 IEditorInput 与 EditorActivation/EditorResolution；无 IThemeService/IColorRegistry 运行时注册与 IThemingParticipant；无 IConfigurationService/ConfigurationTarget 分层；accessibilitySupport/accessibilityPageSize 为 explicitException；clipboard 仅纯文本；progress 仅编辑器内联；dnd 仅编辑器内 drop。"
  }
]
```

### 13.6 `open_issues`

```json
"open_issues": [
  "移植 VS Code src/vs/platform/**/test/ 中的验收测试为 Dart 对照测试（当前 tests.upstream_derived 为空，是 PARTIAL 而非 VERIFIED 的主因）；优先 contextkey 的 Parser 比较运算、keybindingsRegistry 的 weight/chord 解析、markerService 的 changeOne/changeAll/remove。",
  "补齐 contextkey 的 < / <= / > / >= 比较与 RawContextKey/ContextKeyExpr AST，使 when 表达式达到逐符号等价。",
  "为命令层补 onWillExecuteCommand/onDidExecuteCommand 事件与 registerCommandAlias，以支持宿主埋点与命令别名。",
  "评估是否引入 MenuId/MenuRegistry 与 INotificationService：若宿主需要扩展贡献右键菜单或通知中心，则必须移植；否则在文档中记录为有意偏离。",
  "确认 5 个 not-ported 模块的裁剪是否被接受：instantiation（DI 容器）、webWorker（并发隔离）、storage（跨会话持久化）、files（文件系统服务）、telemetry（遥测上报）。若某项后续需要，应单独立项而非在本条目内补。",
  "本条目只映射影响编辑器的 16+4 个模块；src/vs/platform 其余 90+ 个顶层模块（chat/terminal/remote/extensionManagement 等）不纳入映射，理由是 upstream_behavior 声明不要求整体翻译平台服务。"
]
```

## 14. 防漂移测试（MON-SUP-01 分组）

`support_mapping_test.dart` 在原有 14 个 SUP-02 用例之上**新增 15 个 MON-SUP-01 用例**
（合计 29，`flutter test test/monaco/audit_support` 全绿）：

1. **platform schema（3）**：顶层字段齐全、`auditEntry == "MON-SUP-01"`、`upstreamRoot` 以
   `src/vs/platform` 开头、`localRoot`/`localTestRoot` 固定、status 词表为
   `implemented/partial/not-ported/not-applicable`、entry id 唯一且以 `SUP-` 前缀。
2. **platform entries（6）**：每条有 `status` + 非空 `evidence` + `notes`；`upstreamPath` 必须落在
   `src/vs/platform/` 下；`implemented`/`partial` 必须同时有本地文件与测试；`not-ported` 必须记录
   `gaps`，若有本地替代文件则 `notes` 必须解释替代路径；引用的 Dart/测试文件**必须存在**；本地路径
   必须落在 `lib/src/monaco/` 或 `test/monaco/` 之下；**16 个必需模块全部有条目**。
3. **platform stats（3）**：`total` 与 `byStatus` 与 entries 一致；`distinctLocalFiles`/
   `distinctTestFiles` 与实际引用去重集合一致；`requiredModuleCount`/`requiredModulesCovered` 与
   entries 一致且 `requiredModulesMissing` 为空。
4. **platform upstream（2）**：VS Code checkout 存在时，每个 `upstreamPath` 与
   `upstreamRelatedPaths` 必须存在；条目指向的 `src/vs/platform/<module>` 目录必须仍存在。
   checkout 不存在时**跳过而非失败**（CI 无 VS Code checkout 仍可通过）。

## 15. 复现

```bash
flutter test test/monaco/audit_support
dart analyze test/monaco/audit_support
```

上游校验依赖本机 checkout：

```bash
cd /Users/zhouguiqing/Documents/Code/Html/vscode
git rev-parse --short HEAD   # 期望 bfbf12b35b9
```

## 16. 相关文件（MON-SUP-01）

| 文件 | 说明 |
| --- | --- |
| `PLATFORM_MAPPING.json` | 机器可读平台映射表（20 条目 + 统计 + requiredModules），`support_mapping_test.dart` 的校验对象 |
| `support_mapping_test.dart` | 防漂移测试（29 用例 = 14 SUP-02 + 15 SUP-01） |
| `../../lib/src/monaco/` | 被映射的 Dart 实现（只读引用，未修改） |
| `../../PORTING_MONACO_MANIFEST.json` | `MON-SUP-01` 条目（本轮未修改，仅提供建议文案 §13） |
