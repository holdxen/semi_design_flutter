// Sends textDocument/didOpen, didChange and didClose for tracked documents.
//
// Mirrors upstream monaco-lsp-client's TextDocumentSynchronizer, with these
// deliberate differences:
//  * sync only starts after the client has finished `initialize` and read the
//    server's `textDocumentSync` capability (upstream starts on the
//    `textDocument/didChange` registration);
//  * incremental and full sync kinds are both handled from the capability;
//  * the original URI (not a lower-cased copy) is sent; lookup stays
//    case-insensitive in [TextDocumentRegistry];
//  * multi-change edit batches are ordered descending by offset before being
//    emitted, because LSP applies `contentChanges` sequentially and the
//    Document reports pre-batch ranges.
//
// Timing: nothing is sent before [start]; [stop] detaches listeners and does
// not send didClose (the client is shutting down / the connection is gone).

import '../../textbuffer/document.dart';
import '../lsp_capabilities.dart';
import '../lsp_converters.dart';
import '../lsp_disposable.dart';
import '../text_document_registry.dart';

/// Synchronises tracked [Document]s with a language server.
class TextDocumentSynchronizer {
  TextDocumentSynchronizer({
    required this.documents,
    required this.sendNotification,
    this.logger,
  });

  /// Registry whose open/close/language events drive the sync lifecycle.
  final TextDocumentRegistry documents;

  /// Sends a JSON-RPC notification (method + params map). Exceptions are
  /// caught and logged so a dead connection never breaks document edits.
  final void Function(String method, Object? params) sendNotification;

  final void Function(String message)? logger;

  LspTextDocumentSync _sync = LspTextDocumentSync.none;
  bool _started = false;
  LspDisposable? _removeOpenListener;
  LspDisposable? _removeCloseListener;
  LspDisposable? _removeLanguageListener;
  final Map<String, void Function(DocumentContentChangedEvent)>
  _contentListeners = <String, void Function(DocumentContentChangedEvent)>{};

  /// Whether document notifications are currently being sent.
  bool get isStarted => _started;

  /// The sync mode currently in effect.
  LspTextDocumentSync get sync => _sync;

  /// Starts sending notifications for every already-tracked document and for
  /// documents tracked/closed/changed afterwards.
  void start(LspTextDocumentSync sync) {
    if (_started) return;
    _started = true;
    _sync = sync;
    _removeOpenListener = documents.addOpenListener(_onOpen);
    _removeCloseListener = documents.addCloseListener(_onClose);
    _removeLanguageListener = documents.addLanguageChangeListener(
      _onLanguageChanged,
    );
    for (final TextDocumentEntry entry in List<TextDocumentEntry>.of(
      documents.entries,
    )) {
      _attach(entry);
    }
  }

  /// Stops sending notifications and detaches all listeners.
  ///
  /// Does not send `didClose`: called on shutdown/disconnect, where the server
  /// is going away and no longer wants document lifecycle events.
  void stop() {
    if (!_started) return;
    _started = false;
    _removeOpenListener?.call();
    _removeOpenListener = null;
    _removeCloseListener?.call();
    _removeCloseListener = null;
    _removeLanguageListener?.call();
    _removeLanguageListener = null;
    for (final TextDocumentEntry entry in List<TextDocumentEntry>.of(
      documents.entries,
    )) {
      _detach(entry);
    }
    _sync = LspTextDocumentSync.none;
  }

  // ---------------------------------------------------------------------------
  // Registry listeners
  // ---------------------------------------------------------------------------

  void _onOpen(TextDocumentEntry entry) {
    if (!_started) return;
    _attach(entry);
  }

  void _onClose(TextDocumentEntry entry) {
    if (!_started) return;
    _detach(entry);
    if (_sync.openClose) {
      _send('textDocument/didClose', <String, Object?>{
        'textDocument': <String, Object?>{'uri': entry.uri},
      });
    }
  }

  void _onLanguageChanged(
    TextDocumentEntry entry,
    String oldLanguageId,
    String newLanguageId,
  ) {
    if (!_started) return;
    _detach(entry);
    if (_sync.openClose) {
      // Upstream behaviour: close under the old language, reopen under the new.
      _send('textDocument/didClose', <String, Object?>{
        'textDocument': <String, Object?>{'uri': entry.uri},
      });
    }
    _attach(entry);
  }

  void _attach(TextDocumentEntry entry) {
    if (!_sync.isEnabled) return;
    if (_sync.openClose) _sendDidOpen(entry);
    if (!_sync.sendsChanges) return;
    final String key = normalizeLspUri(entry.uri);
    if (_contentListeners.containsKey(key)) return;
    void listener(DocumentContentChangedEvent event) =>
        _onContentChanged(entry, event);
    entry.document.addContentListener(listener);
    _contentListeners[key] = listener;
  }

  void _detach(TextDocumentEntry entry) {
    final void Function(DocumentContentChangedEvent)? listener =
        _contentListeners.remove(normalizeLspUri(entry.uri));
    if (listener != null) entry.document.removeContentListener(listener);
  }

  // ---------------------------------------------------------------------------
  // Notifications
  // ---------------------------------------------------------------------------

  void _sendDidOpen(TextDocumentEntry entry) {
    _send('textDocument/didOpen', <String, Object?>{
      'textDocument': <String, Object?>{
        'uri': entry.uri,
        'languageId': entry.languageId,
        'version': entry.document.getVersionId(),
        'text': entry.document.getValue(),
      },
    });
  }

  void _onContentChanged(
    TextDocumentEntry entry,
    DocumentContentChangedEvent event,
  ) {
    if (!_started || !_sync.sendsChanges || event.changes.isEmpty) return;
    final List<Map<String, Object?>> contentChanges;
    if (_sync.kind == LspTextDocumentSyncKind.full) {
      contentChanges = <Map<String, Object?>>[
        <String, Object?>{'text': entry.document.getValue()},
      ];
    } else {
      final List<DocumentContentChange> ordered = _orderChangesDescending(
        event.changes,
      );
      contentChanges = <Map<String, Object?>>[
        for (final DocumentContentChange change in ordered)
          <String, Object?>{
            'range': LspRange.fromMonacoRange(change.range).toJson(),
            'rangeLength': change.rangeLength,
            'text': change.text,
          },
      ];
    }
    _send('textDocument/didChange', <String, Object?>{
      'textDocument': <String, Object?>{
        'uri': entry.uri,
        'version': event.versionId,
      },
      'contentChanges': contentChanges,
    });
  }

  /// Orders a change batch so sequential LSP application produces the same
  /// final text. `Document` reports pre-batch ranges and emits edits in
  /// descending offset order already; sorting explicitly also covers batches
  /// from other sources. Ties keep their original relative order.
  List<DocumentContentChange> _orderChangesDescending(
    List<DocumentContentChange> changes,
  ) {
    if (changes.length < 2) return changes;
    final List<int> indices = List<int>.generate(changes.length, (int i) => i)
      ..sort((int a, int b) {
        final int byOffset = changes[b].rangeOffset.compareTo(
          changes[a].rangeOffset,
        );
        return byOffset != 0 ? byOffset : a.compareTo(b);
      });
    return <DocumentContentChange>[for (final int i in indices) changes[i]];
  }

  void _send(String method, Map<String, Object?> params) {
    try {
      sendNotification(method, params);
    } catch (error) {
      logger?.call('Failed to send $method: $error');
    }
  }
}
