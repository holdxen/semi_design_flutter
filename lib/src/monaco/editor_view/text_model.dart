// TextModel: the document's state and its change notifications.
//
// 1:1 reference: `src/vs/editor/common/model/textModel.ts`. Monaco's `TextModel`
// is the public face of the buffer: it owns the `ITextBuffer`, exposes
// line/offset reads, applies edits, tracks decorations, and emits
// `onDidChangeContent`. `Document` already does all of that, so this file is the
// named layer rather than a second implementation:
//
//   TextModel          ← this file (state + events)
//     └─ Document      ← buffer + decorations + undo
//          └─ PieceTreeTextBuffer
//
// Why a thin wrapper at all: Monaco's layer names are load-bearing in the code
// that reads them (`TextModel` is what `TextModelResolverService` returns, what
// `IModelService` hands out). Keeping the name means a future port of those
// services has something to attach to, and it gives one obvious place for the
// model-level API that is *not* buffer-level (e.g. `getValueLengthInRange`,
// `pushEditOperations`) without widening `Document` further.
//
// What is intentionally absent: tokenization (`textModelTokens.ts`), the
// alternative-version tracking that feeds the view's line cache, and the
// `ModelService` registry. Those are later layers.


import '../textbuffer/decorations.dart' show DecorationSpec;
import '../textbuffer/document.dart'
    show Document, DocumentContentChange, DocumentContentChangedEvent;
import '../textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import '../textbuffer/piece_tree_types.dart' show EndOfLinePreference;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';

export '../textbuffer/document.dart'
    show DocumentContentChange, DocumentContentChangedEvent;

/// 1:1: `TextModel` — document state plus `onDidChangeContent`.
///
/// A single model may be attached to several view models; each view model listens
/// here for changes. That relationship is why this layer exists separately from
/// `Document`: `Document` is the storage contract, `TextModel` is the state
/// contract shared by every view.
class TextModel {
  TextModel._(this._document);

  /// Creates a model over [text].
  ///
  /// 1:1: `TextModel.createFromString` (the common standalone path).
  factory TextModel.createFromString(String text) =>
      TextModel._(Document.create(text));

  /// Wraps an existing document (used by tests and by the view layers).
  factory TextModel.wrap(Document document) => TextModel._(document);

  final Document _document;

  /// The underlying storage. View models read lines from here.
  Document get document => _document;

  // ---------------------------------------------------------------------------
  // Identity and version
  // ---------------------------------------------------------------------------

  /// 1:1: `getVersionId()` — monotonic, bumped once per applied edit batch.
  int getVersionId() => _document.getVersionId();

  /// 1:1: `getLanguageId()`; the port stores it on the view side for now.
  String get languageId => 'plaintext';

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// 1:1: `getLineCount()`.
  int getLineCount() => _document.getLineCount();

  /// 1:1: `getLineContent(lineNumber)`.
  String getLineContent(int lineNumber) => _document.getLineContent(lineNumber);

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) => _document.getLineLength(lineNumber);

  /// 1:1: `getLineMaxColumn(lineNumber)`.
  int getLineMaxColumn(int lineNumber) =>
      _document.getLineMaxColumn(lineNumber);

  /// 1:1: `getLineFirstNonWhitespaceColumn(lineNumber)`.
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line = getLineContent(lineNumber);
    for (int i = 0; i < line.length; i++) {
      final int c = line.codeUnitAt(i);
      if (c != 0x20 && c != 0x09) return i + 1;
    }
    return 0;
  }

  /// 1:1: `getEOL()`.
  String getEOL() => _document.getEOL();

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  int getOffsetAt(int lineNumber, int column) =>
      _document.getOffsetAt(lineNumber, column);

  /// 1:1: `getPositionAt(offset)`.
  Position getPositionAt(int offset) => _document.getPositionAt(offset);

  /// 1:1: `getFullModelRange()`.
  Range getFullModelRange() => _document.getFullModelRange();

  /// 1:1: `getValueInRange(range, eol)`.
  String getValueInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getValueInRange(range, eol);

  /// 1:1: `getValueLengthInRange(range, eol)`.
  ///
  /// Offsets use the text EOL, so a cross-line range needs compensation when
  /// the requested EOL differs in length from the document's EOL (1:1 with
  /// `PieceTreeTextBuffer.getValueLengthInRange`).
  int getValueLengthInRange(Range range,
      [int eol = EndOfLinePreference.textDefined]) {
    if (range.isEmptyRange()) return 0;

    if (range.startLineNumber == range.endLineNumber) {
      return range.endColumn - range.startColumn;
    }

    final int startOffset =
        getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset = getOffsetAt(range.endLineNumber, range.endColumn);

    int eolOffsetCompensation = 0;
    final String desiredEOL = EndOfLinePreference.toEol(eol, getEOL());
    final String actualEOL = getEOL();
    if (desiredEOL.length != actualEOL.length) {
      final int delta = desiredEOL.length - actualEOL.length;
      final int eolCount = range.endLineNumber - range.startLineNumber;
      eolOffsetCompensation = delta * eolCount;
    }

    return endOffset - startOffset + eolOffsetCompensation;
  }

  /// 1:1: `getValue()`.
  String getValue() => _document.getValue();

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  /// 1:1: `pushEditOperations(beforeCursorState, operations, cursorStateComputer)`
  /// — records undo and returns the derived cursor state.
  List<Selection>? pushEditOperations(
    List<Selection>? beforeCursorState,
    List<ValidAnnotatedEditOperation> operations,
    List<Selection>? Function(List<IValidEditOperation>)? cursorStateComputer,
  ) =>
      _document.pushEditOperations(
          beforeCursorState, operations, cursorStateComputer);

  /// 1:1: `applyEdits(operations, computeUndoEdits)`.
  List<IValidEditOperation> applyEdits(
          List<ValidAnnotatedEditOperation> operations,
          {bool computeUndoEdits = true}) =>
      _document.applyEdits(operations, computeUndoEdits: computeUndoEdits);

  /// 1:1: `undo()` / `redo()`.
  void undo() => _document.undo();
  void redo() => _document.redo();

  bool get canUndo => _document.canUndo;
  bool get canRedo => _document.canRedo;

  // ---------------------------------------------------------------------------
  // Decorations (the model-level subset the view needs)
  // ---------------------------------------------------------------------------

  /// 1:1: `deltaDecorations(oldDecorations, newDecorations)`.
  List<String> deltaDecorations(
          List<String> oldDecorations, List<DecorationSpec> newDecorations) =>
      _document.deltaDecorations(oldDecorations, newDecorations);

  /// 1:1: `getDecorationRange(id)`.
  Range? getDecorationRange(String id) => _document.getDecorationRange(id);

  // ---------------------------------------------------------------------------
  // Change notification
  // ---------------------------------------------------------------------------

  final List<void Function(TextModelContentChangedEvent)> _listeners =
      <void Function(TextModelContentChangedEvent)>[];

  /// 1:1: `onDidChangeContent`.
  ///
  /// Mirrors Monaco's event shape (`changes`, `versionId`, `isUndoing`,
  /// `isRedoing`) plus the resulting selection, which the view model needs in
  /// order to place cursors after an undo.
  void onDidChangeContent(
      void Function(TextModelContentChangedEvent event) listener) {
    _listeners.add(listener);
  }

  /// Removes a listener added with [onDidChangeContent].
  void removeOnDidChangeContent(
      void Function(TextModelContentChangedEvent event) listener) {
    _listeners.remove(listener);
  }

  /// Bridges `Document`'s event to the model-level event.
  ///
  /// Called by [attach]; kept separate so the subscription can be torn down.
  void _forward(DocumentContentChangedEvent e) {
    final TextModelContentChangedEvent event = TextModelContentChangedEvent(
      changes: e.changes,
      versionId: e.versionId,
      isUndoing: e.isUndoing,
      isRedoing: e.isRedoing,
      resultingSelection: e.resultingSelection,
    );
    for (final void Function(TextModelContentChangedEvent) listener
        in List<void Function(TextModelContentChangedEvent)>.of(_listeners)) {
      listener(event);
    }
  }

  /// Starts forwarding document changes to [onDidChangeContent].
  ///
  /// 1:1: in Monaco the model owns its emitter, so there is nothing to attach.
  /// The port wires the layers explicitly, which makes the dependency visible and
  /// makes disposal testable.
  void attach() {
    if (_attached) return;
    _document.addContentListener(_forward);
    _attached = true;
  }

  bool _attached = false;

  /// Releases listeners and the document.
  void dispose() {
    if (_attached) {
      _document.removeContentListener(_forward);
      _attached = false;
    }
    _listeners.clear();
    _document.dispose();
  }
}

/// 1:1: `IModelContentChangedEvent`.
class TextModelContentChangedEvent {
  const TextModelContentChangedEvent({
    required this.changes,
    required this.versionId,
    required this.isUndoing,
    required this.isRedoing,
    this.resultingSelection,
  });

  /// One entry per changed span, in application order.
  final List<DocumentContentChange> changes;

  /// The model's version after the change.
  final int versionId;

  final bool isUndoing;
  final bool isRedoing;

  /// Cursor state to apply after the change, when the edit computed one.
  final List<Selection>? resultingSelection;

  /// Whether the change grew the line count.
  bool get grewLineCount => changes.any(
      (DocumentContentChange c) => c.text.contains('\n') && c.rangeLength == 0);

  @override
  String toString() => 'TextModelContentChangedEvent(v$versionId, '
      '${changes.length} change(s))';
}
