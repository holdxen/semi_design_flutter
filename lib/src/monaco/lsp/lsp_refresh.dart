// Server → client refresh requests (LSP 3.17 `workspace/*/refresh`).
//
// Language servers send these as *requests* (not notifications) when cached
// results may have changed: `workspace/codeLens/refresh`,
// `workspace/inlayHint/refresh`, `workspace/semanticTokens/refresh` and
// `workspace/diagnostic/refresh`. The client must answer `null` and notify the
// host so it can re-query the affected provider; providers are stateless here
// (the semantic-tokens provider keeps its delta state and resets it when a
// full request is made), so the event is the contract.
//
// Upstream monaco-lsp-client wires these through `LspCapabilitiesRegistry`
// (`capabilities.workspaceCodeLensRefresh`, …). This Dart core keeps the event
// on [LspClient.onServerRefresh] (and exposes friendly streams from
// [LspLanguageFeatures]) because the repository has no dynamic capability
// registry yet.

/// One server refresh request handled by [JsonRpcConnection] wiring in
/// `lsp_client.dart`.
enum LspServerRefreshKind {
  /// `workspace/codeLens/refresh` — re-query `textDocument/codeLens`.
  codeLens('workspace/codeLens/refresh'),

  /// `workspace/inlayHint/refresh` — re-query `textDocument/inlayHint`.
  inlayHint('workspace/inlayHint/refresh'),

  /// `workspace/semanticTokens/refresh` — discard cached tokens and re-query.
  semanticTokens('workspace/semanticTokens/refresh'),

  /// `workspace/diagnostic/refresh` — re-run pull diagnostics.
  diagnostics('workspace/diagnostic/refresh');

  const LspServerRefreshKind(this.method);

  /// LSP request method name sent by the server.
  final String method;

  /// Maps a wire method name to its kind, or `null` when it is not a refresh
  /// request handled by this client.
  static LspServerRefreshKind? fromMethod(String method) {
    for (final LspServerRefreshKind kind in LspServerRefreshKind.values) {
      if (kind.method == method) return kind;
    }
    return null;
  }
}
