// URI → Document mapping for LSP.
//
// `Document` has no URI or language id (only `MonacoModel` does), so the LSP
// layer keeps the mapping. The registry is deliberately independent of
// `MonacoModelService`/Flutter: hosts call [track] (or [LspClient.trackDocument])
// for models/documents that should be visible to the language server.
//
// Lookup is case-insensitive (URIs are lower-cased for the map key only);
// entries and outgoing messages keep the original URI. This fixes the upstream
// monaco-lsp-client behaviour where the lower-cased URI was also sent to the
// server.

import '../textbuffer/document.dart';
import 'lsp_disposable.dart';

/// Listener notified when a document starts being tracked.
typedef TextDocumentOpenListener = void Function(TextDocumentEntry entry);

/// Listener notified when a document stops being tracked.
typedef TextDocumentCloseListener = void Function(TextDocumentEntry entry);

/// Listener notified when a tracked document's language id changes.
typedef TextDocumentLanguageListener = void Function(
  TextDocumentEntry entry,
  String oldLanguageId,
  String newLanguageId,
);

/// Normalises a URI for registry lookup / comparison only.
String normalizeLspUri(String uri) => uri.toLowerCase();

/// A tracked document: URI, language id and the live [Document] instance.
class TextDocumentEntry {
  TextDocumentEntry({
    required this.uri,
    required this.languageId,
    required this.document,
  });

  /// URI exactly as given by the host (preserved in LSP messages).
  final String uri;

  /// Current language id; updated by [TextDocumentRegistry.setLanguageId].
  String languageId;

  /// The live document. It is the marker-service key for this document.
  final Document document;

  /// Lower-cased lookup key.
  String get key => normalizeLspUri(uri);

  @override
  String toString() => 'TextDocumentEntry($uri, $languageId)';
}

/// Tracks the documents an LSP client should synchronise.
class TextDocumentRegistry {
  final Map<String, TextDocumentEntry> _entries = <String, TextDocumentEntry>{};
  final List<TextDocumentOpenListener> _openListeners =
      <TextDocumentOpenListener>[];
  final List<TextDocumentCloseListener> _closeListeners =
      <TextDocumentCloseListener>[];
  final List<TextDocumentLanguageListener> _languageListeners =
      <TextDocumentLanguageListener>[];

  /// Number of tracked documents.
  int get length => _entries.length;

  /// Whether no document is tracked.
  bool get isEmpty => _entries.isEmpty;

  /// Tracked entries in insertion order.
  List<TextDocumentEntry> get entries =>
      List<TextDocumentEntry>.unmodifiable(_entries.values);

  /// Finds the entry for [uri] (case-insensitive lookup).
  TextDocumentEntry? entryForUri(String uri) => _entries[normalizeLspUri(uri)];

  /// Whether [uri] is tracked (case-insensitive).
  bool containsUri(String uri) => _entries.containsKey(normalizeLspUri(uri));

  /// Registers [listener] for document opens; returns a disposer.
  LspDisposable addOpenListener(TextDocumentOpenListener listener) {
    _openListeners.add(listener);
    return () => _openListeners.remove(listener);
  }

  /// Registers [listener] for document closes; returns a disposer.
  LspDisposable addCloseListener(TextDocumentCloseListener listener) {
    _closeListeners.add(listener);
    return () => _closeListeners.remove(listener);
  }

  /// Registers [listener] for language changes; returns a disposer.
  LspDisposable addLanguageChangeListener(
    TextDocumentLanguageListener listener,
  ) {
    _languageListeners.add(listener);
    return () => _languageListeners.remove(listener);
  }

  /// Starts tracking [document] under [uri]/[languageId].
  ///
  /// Re-tracking the same URI with the same document only updates the language
  /// id (emitting a language-change event). Re-tracking with a different
  /// document closes the old entry first (emitting close, then open).
  TextDocumentEntry track(String uri, String languageId, Document document) {
    final String key = normalizeLspUri(uri);
    final TextDocumentEntry? existing = _entries[key];
    if (existing != null) {
      if (identical(existing.document, document)) {
        if (existing.languageId != languageId) {
          setLanguageId(existing.uri, languageId);
        }
        return existing;
      }
      untrack(existing.uri);
    }

    final TextDocumentEntry entry = TextDocumentEntry(
      uri: uri,
      languageId: languageId,
      document: document,
    );
    _entries[key] = entry;
    for (final TextDocumentOpenListener listener
        in List<TextDocumentOpenListener>.of(_openListeners)) {
      listener(entry);
    }
    return entry;
  }

  /// Stops tracking [uri] (case-insensitive). Returns whether it was tracked.
  bool untrack(String uri) {
    final TextDocumentEntry? entry = _entries.remove(normalizeLspUri(uri));
    if (entry == null) return false;
    for (final TextDocumentCloseListener listener
        in List<TextDocumentCloseListener>.of(_closeListeners)) {
      listener(entry);
    }
    return true;
  }

  /// Changes the language id of a tracked document.
  ///
  /// Returns `false` when the document is unknown or the language is unchanged.
  bool setLanguageId(String uri, String languageId) {
    final TextDocumentEntry? entry = _entries[normalizeLspUri(uri)];
    if (entry == null || entry.languageId == languageId) return false;
    final String oldLanguageId = entry.languageId;
    entry.languageId = languageId;
    for (final TextDocumentLanguageListener listener
        in List<TextDocumentLanguageListener>.of(_languageListeners)) {
      listener(entry, oldLanguageId, languageId);
    }
    return true;
  }

  /// Drops every entry and listener without emitting close events.
  void dispose() {
    _entries.clear();
    _openListeners.clear();
    _closeListeners.clear();
    _languageListeners.clear();
  }
}
