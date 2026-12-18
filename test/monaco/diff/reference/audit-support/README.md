# MON-SUP-01 / MON-SUP-02 缺失模块的 Upstream 运行时参照

本目录的 `upstream_reference.json` **不是手写期望值**，而是用上游真实源码在 Node 中
执行采集的结果，供 Dart 移植逐字段对照。

## 采集方式（可复现）

```bash
VSCODE_CHECKOUT=$HOME/Documents/Code/Html/vscode \
MONACO_CHECKOUT=$HOME/Documents/Code/Html/monaco-editor \
  node test/monaco/diff/tools/collect_audit_support_reference.mjs
```

脚本用 monaco-editor 仓库里的 `esbuild` 把下面三个上游模块打包成临时 ESM（写在
系统临时目录，**不进仓库**），在 Node 里 `import` 后直接调用上游函数：

| 上游仓库 | commit | 模块 | 采集内容 |
| --- | --- | --- | --- |
| VS Code | `bfbf12b35b9` | `src/vs/platform/markers/common/markers.ts` | `IMarkerData.makeKey` / `makeKeyOptionalMessage`（9 个输入）、`MarkerSeverity.toString` / `toStringPlural`（6 个取值） |
| VS Code | `bfbf12b35b9` | `src/vs/platform/contextkey/common/contextkey.ts` | `ContextKeyExpr.deserialize(...).evaluate(...)` 的 `<` / `<=` / `>` / `>=` 用例（54 条） |
| monaco-editor | `85549d05` | `monaco-lsp-client/src/utils.ts` | `Disposable` / `DisposableStore` 的分步操作轨迹（16 个事件 + 警告文本 + 错误消息） |

JSON 里记录了每个模块的 `sha256` 与两个 checkout 的 commit，用于判断上游是否漂移。
采集是确定性的（无时间戳/随机数）：重复运行得到**逐字节相同**的文件
（sha256 `f349bdf4…` 前后一致，已验证）。

## 使用方

| 测试 | 作用 |
| --- | --- |
| `test/monaco/diff/upstream_audit_support_reference_test.dart` | 逐字段对照本 JSON（95 用例）；不需要 Node 或上游 checkout |
| `test/monaco/audit_support/upstream_gap_closure_test.dart` | 仓库内回归（上游测试原例的期望值 + Dart 侧边界/集成点，56 用例） |

## 已记录的差异（有意保留）

- **数字 `code`**：上游 `makeKeyOptionalMessage` 只判断 `typeof code === 'string'`，
  数字 `code` 会读 `code.value.replace(...)` 并抛 `TypeError`
  （`Cannot read properties of undefined (reading 'replace')`）。Dart 侧以
  `ArgumentError` 拒绝，而不是伪造 key；JSON 中该用例记录为 `{"throws": {...}}`。
- **`console.warn`**：上游对「向已 dispose 的 store 再 add」调用
  `console.warn(new Error(...))`。Dart 没有 console，改为可注入的
  `disposableStoreWarn` 钩子；警告文本（含上游打印的 `Error: ` 前缀）逐字一致，
  未安装钩子时静默丢弃（与上游同为非抛异常行为）。
- **`Disposable._register`**：上游是 `protected`；Dart 无此修饰符，改为公开的
  `register`，并在文档中约束「仅由持有实例调用」。

## 上游未覆盖、仍然缺失的部分

详见 `test/monaco/audit_support/PLATFORM_MAPPING.json` / `LSP_CLIENT_MAPPING.json`
各条目 `gaps`。本目录只覆盖已移植的三项（contextkey 比较、marker key、DisposableStore），
其余（MenuRegistry、INotificationService、IConfigurationService、WebSocket worker
传输、LSP 动态能力注册等）仍未移植。
