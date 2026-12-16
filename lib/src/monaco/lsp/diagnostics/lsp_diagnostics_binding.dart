// Applies published LSP diagnostics to the existing [MarkerService].
//
// Owner convention: `lsp:<clientId>` (the design's rule; upstream
// monaco-lsp-client hard-codes `lsp`). Keeping one owner per client means two
// language servers never clear each other's markers, and builtin language
// markers (`builtin:<lang>`) stay separate.
//
// `MarkerService.setMarkers` is keyed by the `Document` object (the same key
// `SemiCodeEditor`/`Monaco` use), so the tracked entry supplies the key.
// Notifications for untracked/closed documents are dropped, and diagnostics
// whose `version` is older than the live document are dropped as stale.

import '../../language/marker_service.dart';
import '../../textbuffer/document.dart';
import '../text_document_registry.dart';
import 'lsp_diagnostics.dart';

/// Writes [LspDocumentDiagnostics] into [MarkerService] for tracked documents.
class LspDiagnosticsBinding {
  LspDiagnosticsBinding({
    required this.markerService,
    required this.documents,
    required this.owner,
  });

  final MarkerService markerService;
  final TextDocumentRegistry documents;

  /// Marker owner, e.g. `lsp:typescript`.
  final String owner;

  /// Applies [diagnostics] for its URI.
  ///
  /// Returns `true` when markers were written, `false` when the document is
  /// unknown/closed or the diagnostics are stale. An empty diagnostic list
  /// clears the owner's markers for that document.
  bool apply(LspDocumentDiagnostics diagnostics) {
    final TextDocumentEntry? entry = documents.entryForUri(diagnostics.uri);
    if (entry == null) return false;
    final int? version = diagnostics.version;
    if (version != null && version < entry.document.getVersionId()) {
      return false;
    }
    markerService.setMarkers(entry.document, owner, diagnostics.markers);
    return true;
  }

  /// Removes this owner's markers from one document (e.g. when it closes).
  void clearForDocument(Document document) {
    markerService.removeAll(document, owner: owner);
  }

  /// Removes this owner's markers from every tracked document.
  void clearAll() {
    for (final TextDocumentEntry entry in documents.entries) {
      markerService.removeAll(entry.document, owner: owner);
    }
  }
}
