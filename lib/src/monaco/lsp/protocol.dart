// Pure-protocol sub-barrel: framing, JSON-RPC, transports, capabilities,
// diagnostics parsing/conversion and the diagnostics notification feature.
//
// Everything exported here has zero Flutter imports (transitively): it runs in
// a plain Dart VM, a Dart isolate or a Web worker, which makes it suitable for
// a future standalone `semi_code_editor_lsp` package and for language-server
// processes. The full `lsp.dart` barrel additionally exposes document-sync and
// the `LspClient`, which depend on the repo's `Document` (and therefore on
// `SemiLogger` → Flutter).

export 'diagnostics/lsp_diagnostics.dart';
export 'features/lsp_diagnostics_feature.dart';
export 'framing/lsp_frame_codec.dart';
export 'json_rpc/json_rpc_connection.dart';
export 'json_rpc/json_rpc_messages.dart';
export 'lsp_cancellation.dart';
export 'lsp_capabilities.dart';
export 'lsp_converters.dart';
export 'lsp_disposable.dart';
export 'lsp_errors.dart';
export 'transport/in_memory_lsp_transport.dart';
export 'transport/lsp_transport.dart';
