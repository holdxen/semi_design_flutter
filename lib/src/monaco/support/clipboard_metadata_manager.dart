// Port of `InMemoryClipboardMetadataManager`
// (`src/vs/editor/browser/controller/editContext/clipboardUtils.ts:83-104`,
// VS Code `bfbf12b35b9`).
//
// Every clipboard write records a bit of metadata under the text that was
// written (`:17-30,92-94`); a paste whose text matches the stored one reads
// it back (`:96-103`, consulted at `:310` when the clipboard carries no
// serialized `vscode-editor-data` flavour). The instance is process-wide
// (`static readonly INSTANCE`), so a copy in one editor is visible to a
// paste in another — the per-controller fields the port used before wave189
// lost `isBlock` / `multicursorText` across editors.
//
// Keying is one slot of `{ lastCopiedValue, data }`, not a map: `set`
// overwrites it, `get` matches the pasted text EXACTLY (`:97`) and clears
// the slot on a mismatch (`:101`), so an unrelated paste forgets the last
// copy. Tests reset it the way the upstream suite does —
// `InMemoryClipboardMetadataManager.INSTANCE.get('')`
// (`columnSelectionPaste.test.ts:31-33`).
//
// The port has no `vscode-editor-data` clipboard flavour (documented
// residual), so this manager is the port's only metadata channel — upstream
// would prefer the serialized flavour and fall back to this.

/// The metadata recorded alongside one clipboard write — the subset of
/// upstream `ClipboardStoredMetadata` (`clipboardUtils.ts:116-123`) the port
/// can populate.
///
/// Upstream also carries `version`, `id` (a per-copy uuid) and `mode` (the
/// rich-text flavour). They only exist to validate/replay the serialized
/// `vscode-editor-data` flavour the port does not write, so they are absent
/// here (documented deviation); `isFromEmptySelection`, `isBlock` and
/// `multicursorText` are what `textAreaEditContext.ts:300-302` reads back
/// into a `PastePayload`.
final class ClipboardStoredMetadata {
  const ClipboardStoredMetadata({
    required this.isFromEmptySelection,
    required this.isBlock,
    required this.multicursorText,
  });

  /// `ClipboardStoredMetadata.isFromEmptySelection` (`clipboardUtils.ts:40`)
  /// — the copy came from a caret, so a paste may become `pasteOnNewLine`
  /// when `emptySelectionClipboard` is on (`textAreaEditContext.ts:301`).
  final bool isFromEmptySelection;

  /// `ClipboardStoredMetadata.isBlock` (`:41`) — the copy came from a real
  /// column select (`viewModel.getCursorColumnSelectData().isReal`, `:49`),
  /// so the paste routes into `PasteOperation._blockPaste`
  /// (`cursorTypeEditOperations.ts:712`).
  final bool isBlock;

  /// `ClipboardStoredMetadata.multicursorText` (`:42`) — one entry per
  /// copied selection, distributed back one-per-cursor on paste
  /// (`cursorTypeEditOperations.ts:738-740`).
  final List<String>? multicursorText;
}

/// 1:1: `InMemoryClipboardMetadataManager` (`clipboardUtils.ts:83-104`).
///
/// A process-wide singleton holding the metadata of the LAST clipboard
/// write, keyed by the exact text that was written.
final class InMemoryClipboardMetadataManager {
  InMemoryClipboardMetadataManager._();

  /// `public static readonly INSTANCE = new InMemoryClipboardMetadataManager()`
  /// (`clipboardUtils.ts:84`).
  // Upstream's field name kept verbatim for a 1:1 port; Dart's
  // lowerCamelCase lint does not apply to ported upstream identifiers.
  // ignore: non_constant_identifier_names
  static final InMemoryClipboardMetadataManager INSTANCE =
      InMemoryClipboardMetadataManager._();

  ({String lastCopiedValue, ClipboardStoredMetadata data})? _lastState;

  /// `set(lastCopiedValue, data)` (`clipboardUtils.ts:92-94`) — overwrites
  /// the single slot with the text just written to the clipboard.
  ///
  /// Upstream's `storeMetadataInMemory` (`:23-30`) additionally normalises
  /// `\r\n` → `\n` for Firefox, whose paste event rewrites CRLF; Flutter
  /// hosts are not Firefox, so the text is stored verbatim.
  void set(String lastCopiedValue, ClipboardStoredMetadata data) {
    _lastState = (lastCopiedValue: lastCopiedValue, data: data);
  }

  /// `get(pastedText)` (`clipboardUtils.ts:96-103`) — returns the stored
  /// metadata when [pastedText] matches the last copied value EXACTLY
  /// (`:97`), otherwise clears the slot and returns null (`:101`).
  ClipboardStoredMetadata? get(String pastedText) {
    final ({String lastCopiedValue, ClipboardStoredMetadata data})? state =
        _lastState;
    if (state != null && state.lastCopiedValue == pastedText) {
      // match!
      return state.data;
    }
    _lastState = null;
    return null;
  }
}
