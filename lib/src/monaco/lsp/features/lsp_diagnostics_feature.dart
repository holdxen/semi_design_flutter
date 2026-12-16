// Push diagnostics: parses `textDocument/publishDiagnostics` notifications into
// [LspDocumentDiagnostics] (and [MarkerData]-compatible entries).
//
// The feature is transport-agnostic: [handlePublishDiagnostics] can be called
// directly with notification params, or [attach] registers it on a
// [JsonRpcConnection]. Document lookup / MarkerService writes happen in
// `LspDiagnosticsBinding` so parsing can be unit-tested in isolation.

import '../diagnostics/lsp_diagnostics.dart';
import '../json_rpc/json_rpc_connection.dart';
import '../json_rpc/json_rpc_messages.dart';
import '../lsp_disposable.dart';

/// Parses `textDocument/publishDiagnostics` notifications.
class LspDiagnosticsFeature {
  LspDiagnosticsFeature({this.onDiagnostics, this.logger});

  /// Called for every valid publish notification, including empty lists.
  final void Function(LspDocumentDiagnostics diagnostics)? onDiagnostics;

  final void Function(String message)? logger;

  LspDisposable? _detach;

  /// Registers this feature's notification handler on [connection].
  void attach(JsonRpcConnection connection) {
    detach();
    _detach = connection.onNotification(
      'textDocument/publishDiagnostics',
      _onNotification,
    );
  }

  /// Removes the handler registered by [attach].
  void detach() {
    _detach?.call();
    _detach = null;
  }

  void _onNotification(JsonRpcNotification notification) {
    handlePublishDiagnostics(notification.params);
  }

  /// Parses notification params and notifies [onDiagnostics].
  ///
  /// Returns `null` (without throwing) when the params are malformed. A single
  /// malformed diagnostic is skipped so valid siblings still reach the host.
  LspDocumentDiagnostics? handlePublishDiagnostics(Object? params) {
    final LspDocumentDiagnostics? parsed = parsePublishDiagnostics(params);
    if (parsed == null) return null;
    onDiagnostics?.call(parsed);
    return parsed;
  }

  /// Pure parser shared with tests; does not invoke [onDiagnostics].
  static LspDocumentDiagnostics? parsePublishDiagnostics(Object? params) {
    if (params is! Map) return null;
    final Object? rawUri = params['uri'];
    if (rawUri is! String || rawUri.isEmpty) return null;
    final Object? rawVersion = params['version'];
    final int? version = rawVersion is num ? rawVersion.toInt() : null;
    final Object? rawDiagnostics = params['diagnostics'];

    // An omitted `diagnostics` array is treated as "no diagnostics"; a
    // present-but-invalid value is rejected so we never clear markers by
    // accident on a malformed payload.
    final List<LspDiagnostic> diagnostics = <LspDiagnostic>[];
    if (rawDiagnostics != null) {
      if (rawDiagnostics is! List) return null;
      for (final Object? raw in rawDiagnostics) {
        try {
          diagnostics.add(LspDiagnostic.fromJson(raw));
        } on FormatException {
          // Skip the malformed entry; the rest of the list is still valid.
        }
      }
    }
    return LspDocumentDiagnostics(
      uri: rawUri,
      version: version,
      diagnostics: diagnostics,
    );
  }
}
