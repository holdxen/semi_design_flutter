// LSP core barrel for the root package.
//
// Vertical slice: JSON-RPC framing/connection + in-memory transport +
// client lifecycle (`initialize`/`initialized`/`shutdown`/`exit`) + document
// sync (`didOpen`/`didChange`/`didClose`, incremental or full) + push
// diagnostics converted to the repo's `MarkerData`/`MarkerService`.
//
// Zero direct Flutter imports. The protocol-only subset also runs on a plain
// Dart VM and is exported separately from `protocol.dart`; this barrel adds
// the `Document`-bound layers (registry, sync, binding, client). Note that
// `Document` itself transitively imports `SemiLogger` → Flutter, so a plain
// Dart child process should import `protocol.dart` instead of this file.
//
// `transport/stdio_lsp_transport.dart` is intentionally NOT exported here
// because it imports `dart:io`; VM/desktop hosts import it explicitly.
//
// See `test/monaco/lsp/README.md` for the upstream `monaco-lsp-client`
// design-difference notes and test map.

export 'diagnostics/lsp_diagnostics_binding.dart';
export 'document_sync/text_document_synchronizer.dart';
export 'features/lsp_language_converters.dart';
export 'features/lsp_language_feature_binding.dart';
export 'features/lsp_language_features.dart';
export 'features/lsp_language_types.dart';
export 'lsp_command_policy.dart';
export 'lsp_client.dart';
export 'lsp_refresh.dart';
export 'protocol.dart';
export 'text_document_registry.dart';
