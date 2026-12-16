// The document layer: buffer + decorations + undo/redo + events, sewn together.
//
// This is the v2 counterpart of vscode's `TextModel`, deliberately much smaller:
// it keeps the parts a Flutter editor actually needs (text, tracked ranges,
// history, change notification) and drops the parts that feed the browser view
// layer (tokenization state machines, injected-text bookkeeping, line-height and
// font invalidation, alternative-version tracking for view caching).
//
// Everything above this file (the controller, the renderer) talks to [Document]
// only — it never touches the buffer or the interval trees directly. That is what
// keeps the layering honest: one owner per concern.
//
// Dart differences / decisions:
//  * Edits are applied through [applyEdits], which is the *only* mutation path:
//    it validates, mutates the buffer, shifts decorations, records undo, and
//    fires events, in that order.
//  * `computeUndoEdits` is always on for user edits ([pushEditOperations]);
//    [applyEdits] takes an explicit flag so a caller can bypass history.
//  * Version ids are plain increasing ints; `alternativeVersionId` (which in TS
//    tracks "the same visual state") is not modelled.

import 'decorations.dart';
import 'edit_stack.dart';
import 'model_types.dart';
import 'piece_tree_text_buffer.dart';
import 'piece_tree_text_buffer_builder.dart';
import 'piece_tree_types.dart';
import 'position.dart';
import 'range.dart';
import 'selection.dart';
import 'text_change.dart';
import 'text_model_search.dart' show SearchableModel;
import '../../logging/semi_logger.dart';

/// One content change, as reported to listeners.
class DocumentContentChange {
  const DocumentContentChange({
    required this.range,
    required this.rangeOffset,
    required this.rangeLength,
    required this.text,
  });

  final Range range;
  final int rangeOffset;
  final int rangeLength;
  final String text;

  @override
  String toString() => 'DocumentContentChange($range, +${text.length})';
}

/// Fires after a batch of edits landed.
class DocumentContentChangedEvent {
  const DocumentContentChangedEvent({
    required this.changes,
    required this.versionId,
    required this.isUndoing,
    required this.isRedoing,
    this.resultingSelection,
  });

  final List<DocumentContentChange> changes;
  final int versionId;
  final bool isUndoing;
  final bool isRedoing;
  final List<Selection>? resultingSelection;
}

/// A mutable text document with history and decorations.
class Document implements DecorationHost, UndoRedoModelHost, SearchableModel {
  Document._(this._buffer);

  /// 1:1: build from a builder so the EOL/BOM flags come from the content.
  factory Document.create(String text,
      {int defaultEOL = DefaultEndOfLine.lf}) {
    final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
      ..acceptChunk(text);
    final PieceTreeTextBuffer buffer =
        builder.finish().create(defaultEOL).textBuffer;
    return Document._(buffer).._resetForBuffer();
  }

  final PieceTreeTextBuffer _buffer;

  late final DecorationManager _decorations = DecorationManager(this);
  late final EditStack _undoStack = EditStack(this);

  int _versionId = 0;

  /// 1:1: `_isUndoing` / `_isRedoing` — so listeners can distinguish the source.
  bool _isUndoing = false;
  bool _isRedoing = false;

  final List<void Function(DocumentContentChangedEvent)> _contentListeners =
      <void Function(DocumentContentChangedEvent)>[];

  final List<void Function()> _decorationListeners = <void Function()>[];

  void _resetForBuffer() {
    _decorations.addChangeListener(() {
      for (final void Function() listener in _decorationListeners) {
        listener();
      }
    });
    _versionId = 0;
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// 1:1: `getVersionId()`.
  @override
  int getVersionId() => _versionId;

  /// The number of lines.
  @override
  int getLineCount() => _buffer.getLineCount();

  /// Total length in UTF-16 code units.
  int getLength() => _buffer.getLength();

  /// The whole text.
  String getValue() => _buffer.getValueInRange(
      Range(1, 1, getLineCount(), getLineMaxColumn(getLineCount())));

  /// One line, without its terminator.
  @override
  String getLineContent(int lineNumber) => _buffer.getLineContent(lineNumber);

  /// Line length without the terminator.
  int getLineLength(int lineNumber) => _buffer.getLineLength(lineNumber);

  /// Highest valid column on a line (`length + 1`).
  @override
  int getLineMaxColumn(int lineNumber) =>
      _buffer.getLineMaxColumn(lineNumber);

  /// The document's EOL (`'\n'` or `'\r\n'`).
  @override
  String getEOL() => _buffer.getEOL();

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  @override
  @override
  int getOffsetAt(int lineNumber, int column) =>
      _buffer.getOffsetAt(lineNumber, column);

  /// 1:1: `getPositionAt(offset)`.
  @override
  Position getPositionAt(int offset) => _buffer.getPositionAt(offset);

  /// 1:1: `getValueInRange(range, eol = TextDefined)`.
  @override
  String getValueInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _buffer.getValueInRange(range, eol);

  /// 1:1: `getRangeAt(startOffset, endOffset)`.
  @override
  Range? getRangeAt(int startOffset, int endOffset) {
    final Position a = getPositionAt(startOffset);
    final Position b = getPositionAt(endOffset);
    return Range(a.lineNumber, a.column, b.lineNumber, b.column);
  }

  /// The full document range.
  Range getFullModelRange() {
    final int lastLine = getLineCount();
    return Range(1, 1, lastLine, getLineMaxColumn(lastLine));
  }

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  /// 1:1: `pushEditOperations(beforeCursorState, operations, cursorStateComputer)`
  /// — the user-edit entry point. Records undo and returns the derived cursors.
  ///
  /// [cursorStateComputer] receives the inverse operations and may return the
  /// post-edit selections; it is what makes multi-cursor edits land correctly.
  List<Selection>? pushEditOperations(
    List<Selection>? beforeCursorState,
    List<ValidAnnotatedEditOperation> operations,
    List<Selection>? Function(List<IValidEditOperation> inverseOperations)?
        cursorStateComputer,
  ) {
    return _pushEditOperations(
        beforeCursorState, operations, cursorStateComputer);
  }

  List<Selection>? _pushEditOperations(
    List<Selection>? beforeCursorState,
    List<ValidAnnotatedEditOperation> operations,
    List<Selection>? Function(List<IValidEditOperation> inverseOperations)?
        cursorStateComputer,
  ) {
    // One undo element per user gesture: get (or create) the open element, then
    // append this batch's changes to it.
    final SingleModelEditStackElement element =
        _undoStack.getOrCreateEditStackElement(beforeCursorState);

    final ApplyEditsResult result =
        _buffer.applyEdits(operations, false, true);

    final List<Selection>? afterCursorState =
        cursorStateComputer?.call(result.reverseEdits ?? const <IValidEditOperation>[]);

    final List<TextChange> textChanges = _textChangesOf(result);
    element.append(
      textChanges,
      _eolIndex(),
      _versionId,
      afterCursorState,
    );

    _afterEdits(result, afterCursorState);
    return afterCursorState;
  }

  /// 1:1: `applyEdits(operations, computeUndoEdits)`.
  ///
  /// With `computeUndoEdits: false` the edit bypasses history (used for undo and
  /// redo themselves).
  List<IValidEditOperation> applyEdits(
      List<ValidAnnotatedEditOperation> operations,
      {bool computeUndoEdits = true}) {
    final ApplyEditsResult result =
        _buffer.applyEdits(operations, false, computeUndoEdits);
    final List<IValidEditOperation> reverse =
        result.reverseEdits ?? const <IValidEditOperation>[];
    _afterEdits(result, null);
    return reverse;
  }

  /// Turns the buffer's content changes into the `TextChange` list undo needs.
  List<TextChange> _textChangesOf(ApplyEditsResult result) {
    // `reverseEdits` already carries the exact (oldOffset, oldText, newOffset,
    // newText) tuples the edit stack stores.
    final List<IValidEditOperation>? reverse = result.reverseEdits;
    if (reverse == null) return const <TextChange>[];
    return reverse.map((IValidEditOperation op) => op.textChange).toList();
  }

  /// Shifts decorations, bumps the version, and notifies listeners.
  void _afterEdits(ApplyEditsResult result,
      List<Selection>? resultingSelection) {
    for (final InternalModelContentChange change in result.changes) {
      _decorations.acceptReplace(
          change.rangeOffset, change.rangeLength, change.text.length, false);
    }

    // Only a real content change advances the version; a no-op edit must not
    // invalidate caches or look like an edit to listeners.
    if (result.changes.isEmpty) return;

    _versionId++;
    _undoStack.setVersionId(_versionId);

    {
      final DocumentContentChangedEvent event = DocumentContentChangedEvent(
        changes: <DocumentContentChange>[
          for (final InternalModelContentChange change in result.changes)
            DocumentContentChange(
              range: change.range,
              rangeOffset: change.rangeOffset,
              rangeLength: change.rangeLength,
              text: change.text,
            ),
        ],
        versionId: _versionId,
        isUndoing: _isUndoing,
        isRedoing: _isRedoing,
        resultingSelection: resultingSelection,
      );
      for (final void Function(DocumentContentChangedEvent) listener
          in _contentListeners) {
        listener(event);
      }
    }
  }

  /// 1:1: `getModelEOL()` as the stack's small int.
  int _eolIndex() =>
      getEOL() == '\r\n' ? 2 : 1;

  // ---------------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------------

  bool get canUndo => _undoStack.canUndo;

  bool get canRedo => _undoStack.canRedo;

  /// 1:1: `undo()`.
  void undo() => _undoStack.undo();

  /// 1:1: `redo()`.
  void redo() => _undoStack.redo();

  /// 1:1: `pushStackElement()` — closes the current undo group.
  void pushStackElement() => _undoStack.pushStackElement();

  /// 1:1: `popStackElement()`.
  void popStackElement() => _undoStack.popStackElement();

  /// Clears history (e.g. after a programmatic [setValue]).
  void clearHistory() => _undoStack.clear();

  // ---------------------------------------------------------------------------
  // UndoRedoModelHost — how the stack applies an element
  // ---------------------------------------------------------------------------

  @override
  void applyUndo(List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection) {
    _applyUndoRedoEdits(changes, eol, isUndoing: true,
        resultingSelection: resultingSelection);
  }

  @override
  void applyRedo(List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection) {
    _applyUndoRedoEdits(changes, eol, isUndoing: false,
        resultingSelection: resultingSelection);
  }

  /// 1:1: `_applyUndoRedoEdits(edits, eol, isUndoing, isRedoing, …)`.
  ///
  /// Undo applies the *old* text at the old positions; redo applies the new text
  /// at the new ones. Both bypass history so they do not record themselves.
  void _applyUndoRedoEdits(
    List<TextChange> changes,
    int eol, {
    required bool isUndoing,
    List<Selection>? resultingSelection,
  }) {
    _isUndoing = isUndoing;
    _isRedoing = !isUndoing;
    try {
      final List<ValidAnnotatedEditOperation> operations =
          <ValidAnnotatedEditOperation>[];
      for (final TextChange change in changes) {
        final int position = isUndoing ? change.newPosition : change.oldPosition;
        final String text = isUndoing ? change.oldText : change.newText;
        final int length =
            isUndoing ? change.newText.length : change.oldText.length;
        final Position start = getPositionAt(position);
        final Position end = getPositionAt(position + length);
        operations.add(ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          text,
          false,
          false,
          false,
        ));
      }

      SemiLogger.d('applyUndoRedo isUndoing=$isUndoing ops=${operations.length} '
          'changes=${changes.length}');
      for (final op in operations) {
        SemiLogger.d('  op range=${op.range} text=${op.text}');
      }
      // Undo/redo must not create a new history entry.
      final ApplyEditsResult result =
          _buffer.applyEdits(operations, false, false);
      _afterEdits(result, resultingSelection);
    } finally {
      _isUndoing = false;
      _isRedoing = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Decorations
  // ---------------------------------------------------------------------------

  /// 1:1: `deltaDecorations(oldDecorations, newDecorations, ownerId)`.
  List<String> deltaDecorations(
          List<String> oldDecorations,
          List<DecorationSpec> newDecorations, [int ownerId = 0]) =>
      _decorations.deltaDecorations(oldDecorations, newDecorations, ownerId);

  /// 1:1: `getDecorationRange(id)`.
  Range? getDecorationRange(String decorationId) =>
      _decorations.getDecorationRange(decorationId);

  /// 1:1: `getTrackedRange(id)`.
  Range? getTrackedRange(String decorationId) =>
      _decorations.getDecorationRange(decorationId);

  /// 1:1: `setTrackedRange(id, range, stickiness)`.
  String? setTrackedRange(String? id, Range? newRange, int stickiness) =>
      _decorations.setTrackedRange(id, newRange, stickiness);

  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation)`.
  List<Object?> getDecorationsInRange(Range range,
          [int ownerId = 0, bool filterOutValidation = false]) =>
      _decorations.getDecorationsInRange(range, ownerId, filterOutValidation);

  /// Removes every decoration belonging to [ownerId].
  void removeDecorationsWithOwnerId(int ownerId) =>
      _decorations.removeAllDecorationsWithOwnerId(ownerId);

  // ---------------------------------------------------------------------------
  // Events
  // ---------------------------------------------------------------------------

  /// 1:1: `onDidChangeContent`.
  void addContentListener(
          void Function(DocumentContentChangedEvent event) listener) =>
      _contentListeners.add(listener);

  /// Removes a content listener added with [addContentListener].
  ///
  /// Not in the TS source (`Event` handles unsubscription via `IDisposable`); the
  /// port uses plain callback lists, so removal is explicit. A widget that
  /// subscribes in `initState` must unsubscribe in `dispose`, otherwise the
  /// document keeps it (and its element) alive.
  void removeContentListener(
          void Function(DocumentContentChangedEvent event) listener) =>
      _contentListeners.remove(listener);

  /// 1:1: `onDidChangeDecorations`.
  void addDecorationListener(void Function() listener) =>
      _decorationListeners.add(listener);

  /// Removes a decoration listener added with [addDecorationListener].
  void removeDecorationListener(void Function() listener) =>
      _decorationListeners.remove(listener);

  /// Releases listener registrations.
  void dispose() {
    _contentListeners.clear();
    _decorationListeners.clear();
    _decorations.dispose();
  }
}
