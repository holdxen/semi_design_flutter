// One language server attached to a `MonacoLanguageRuntime`.
//
// The handle bundles the pieces that move together:
//   * the `LspClient` (lifecycle, document synchronizer, diagnostics binding);
//   * the `LspLanguageFeatures` provider bridge;
//   * the `LspLanguageFeatureBinding` that registers those providers into the
//     runtime's service registries while the client is running.
//
// The runtime drives document tracking through [track], [untrack] and
// [setLanguageId]; the handle never decides which documents should be visible.
// [languageIds] optionally narrows that set (for example one JSON server and
// one Dart server sharing a runtime).

import '../lsp/lsp.dart';
import '../textbuffer/document.dart';

/// Handle for one LSP server attached to a `MonacoLanguageRuntime`.
class MonacoLspClientHandle {
  MonacoLspClientHandle({
    required this.id,
    required this.client,
    required this.features,
    required this.binding,
    this.languageIds,
    required this.ownsClient,
  });

  /// Client id; also the marker owner `lsp:<id>`.
  final String id;

  /// The LSP client driving this server.
  final LspClient client;

  /// Provider bridge bound to [client].
  final LspLanguageFeatures features;

  /// Registration glue into the runtime's service registries.
  final LspLanguageFeatureBinding binding;

  /// Languages this server should see; `null` means every attached document.
  final Set<String>? languageIds;

  /// Whether the runtime created [client] (and therefore disposes it on
  /// `MonacoLanguageRuntime.dispose`). External clients passed to
  /// `attachLspClient` are left running.
  final bool ownsClient;

  /// Marker owner used for diagnostics published by this client.
  String get markerOwner => client.markerOwner;

  /// Whether the client is connected and initialized.
  bool get isRunning => client.isRunning;

  /// Whether the client is currently started.
  LspClientState get state => client.state;

  /// Whether documents with [languageId] are tracked by this server.
  bool tracksLanguage(String languageId) =>
      languageIds == null || languageIds!.contains(languageId);

  /// URIs currently tracked by [client], in insertion order.
  List<String> get trackedUris => <String>[
    for (final TextDocumentEntry entry in client.documents.entries) entry.uri,
  ];

  /// Whether [uri] is tracked by [client].
  bool hasDocument(String uri) => client.documents.containsUri(uri);

  /// Starts tracking [model] under [uri]/[languageId].
  ///
  /// Called by the runtime for attached controllers; exposed for hosts that
  /// manage additional documents directly. If the client is running, `didOpen`
  /// is sent immediately; otherwise it is sent after `initialize`.
  void track(String uri, String languageId, Document model) {
    client.trackDocument(uri, languageId, model);
  }

  /// Stops tracking [uri]; sends `didClose` and clears this client's markers
  /// for the document when connected.
  bool untrack(String uri) => client.untrackDocument(uri);

  /// Updates the language id of a tracked document.
  ///
  /// The synchronizer follows upstream: `didClose` under the old language
  /// followed by `didOpen` under the new one; the feature binding reconciles
  /// its provider registrations.
  bool setLanguageId(String uri, String languageId) =>
      client.documents.setLanguageId(uri, languageId);

  /// Starts the client (`initialize` + `initialized` + `didOpen` for tracked
  /// documents). Idempotent while running.
  Future<void> start() => client.start();

  /// Restarts the client (graceful shutdown, then a fresh connection).
  Future<void> restart() => client.restart();

  /// Shuts the client down without disposing its streams.
  Future<void> shutdown() => client.shutdown();

  /// Detaches the provider binding and, when [ownsClient], disposes the client
  /// (`shutdown` + `exit` + closing streams). External clients stay running.
  Future<void> dispose() async {
    binding.detach();
    if (ownsClient) await client.dispose();
  }
}
