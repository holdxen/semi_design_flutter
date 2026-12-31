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
//  * Version ids are plain increasing ints (`versionId`), plus
//    `alternativeVersionId` (which in TS tracks "the same visual state" and can
//    go backwards on undo); both are 0-based here and shifted +1 by the
//    `TextModel` wrapper.
//  * EOL changes go through [setEOL] / [pushEOL]; the buffer keeps line/column
//    ranges valid, so decoration offsets are recomputed after the EOL switch.

import 'decorations.dart';
import 'edit_stack.dart';
import 'indentation_guesser.dart' show IndentationSource;
import 'interval_tree.dart' show DecorationOptionsLike;
import 'model_types.dart';
import 'piece_tree_text_buffer.dart';
import 'piece_tree_text_buffer_builder.dart';
import 'piece_tree_types.dart';
import 'position.dart';
import 'range.dart';
import 'selection.dart';
import 'text_change.dart';
import 'text_model_search.dart' show SearchableModel;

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
    this.isFlush = false,
    this.isEolChange = false,
    this.eol = '',
    this.resultingSelection,
  });

  final List<DocumentContentChange> changes;
  final int versionId;
  final bool isUndoing;
  final bool isRedoing;

  /// 1:1: `IModelContentChangedEvent.isFlush` — true when the whole model was
  /// replaced (e.g. by [Document.setValue]).
  final bool isFlush;

  /// 1:1: `IModelContentChangedEvent.isEolChange` — true when the event
  /// describes an EOL switch ([Document.setEOL] / [Document.pushEOL]).
  final bool isEolChange;

  /// 1:1: `IModelContentChangedEvent.eol` — the (new) EOL string after the
  /// change (`'\n'` or `'\r\n'`).
  final String eol;

  final List<Selection>? resultingSelection;

  /// 1:1: `InternalModelContentChangeEvent._mergeChangeEvents`.
  ///
  /// Deferred emission merges events fired inside one batch (notably undo/redo,
  /// where a content edit and the `setEOL` restoration are one event):
  /// changes concatenate in fire order, `eol`/`versionId` come from the later
  /// event, `isEolChange` is true only when *both* are EOL changes, and
  /// undo/redo/flush flags OR together.
  static DocumentContentChangedEvent merge(
      DocumentContentChangedEvent a, DocumentContentChangedEvent b) {
    return DocumentContentChangedEvent(
      changes: <DocumentContentChange>[...a.changes, ...b.changes],
      versionId: b.versionId,
      isUndoing: a.isUndoing || b.isUndoing,
      isRedoing: a.isRedoing || b.isRedoing,
      isFlush: a.isFlush || b.isFlush,
      isEolChange: a.isEolChange && b.isEolChange,
      eol: b.eol,
      resultingSelection: b.resultingSelection ?? a.resultingSelection,
    );
  }

  DocumentContentChangedEvent withResultingSelection(
          List<Selection>? selection) =>
      DocumentContentChangedEvent(
        changes: changes,
        versionId: versionId,
        isUndoing: isUndoing,
        isRedoing: isRedoing,
        isFlush: isFlush,
        isEolChange: isEolChange,
        eol: eol,
        resultingSelection: selection ?? resultingSelection,
      );
}

/// A mutable text document with history and decorations.
class Document
    implements
        DecorationHost,
        UndoRedoModelHost,
        SearchableModel,
        IndentationSource {
  Document._(this._buffer, this._defaultEOL, this.isForSimpleWidget);

  /// 1:1: build from a builder so the EOL/BOM flags come from the content.
  ///
  /// [isForSimpleWidget] mirrors the fourth argument of upstream
  /// `IModelService.createModel(value, languageSelection, resource?,
  /// isForSimpleWidget = false)` (`modelService.ts:440`) — the only place a
  /// `TextModel` gets the flag (`textModel.ts:320`).
  factory Document.create(
    String text, {
    int defaultEOL = DefaultEndOfLine.lf,
    bool isForSimpleWidget = false,
  }) {
    final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
      ..acceptChunk(text);
    final PieceTreeTextBuffer buffer =
        builder.finish().create(defaultEOL).textBuffer;
    return Document._(buffer, defaultEOL, isForSimpleWidget)
      .._resetForBuffer();
  }

  PieceTreeTextBuffer _buffer;

  bool _isDisposed = false;

  /// 1:1: `ITextModel.isDisposed()` (`common/model.ts:972`,
  /// `common/model/textModel.ts:645-646`): whether [dispose] has run. Upstream
  /// sets `_isDisposed = true` inside `TextModel.dispose()`
  /// (`textModel.ts:418`) and never resets it.
  ///
  /// Deliberate port difference: the buffer accessors are not guarded by
  /// upstream's `_assertNotDisposed()` (`textModel.ts:443-447`), so this flag
  /// reports the lifecycle state without changing the existing post-dispose
  /// read/edit behaviour.
  bool get isDisposed => _isDisposed;

  /// The `defaultEOL` the model was created with; [setValue] builds the
  /// replacement buffer with the same fallback (1:1 with `TextModel`'s
  /// `_options.defaultEOL`).
  final int _defaultEOL;

  /// The `DefaultEndOfLine` used as the fallback for [setValue] replacements.
  int get defaultEOL => _defaultEOL;

  /// 1:1: `ITextModel.isForSimpleWidget` (`model.ts:724-729`, `@internal`:
  /// "This model is constructed for a simple widget code editor"), stored
  /// from the creation options (`textModel.ts:251,320`) that default to
  /// `false` (`textModel.ts:193-194` `DEFAULT_CREATION_OPTIONS`).
  ///
  /// The only upstream setter is `IModelService.createModel(...,
  /// isForSimpleWidget = false)` (`modelService.ts:440`): every
  /// `createModel(..., true)` call site lives under `src/vs/workbench/**`
  /// (chat, notebook diff, debug REPL, suggest-enabled input, terminal chat)
  /// and none under `src/vs/editor/**`, while Monaco's standalone
  /// `createModel` (`standaloneEditor.ts:224-235` → `standaloneCodeEditor.ts:
  /// 616-617`) passes three arguments and `monaco.d.ts` never exposes the
  /// flag — so a model built through this port's public surface is always
  /// `false`. It feeds `shouldSynchronizeModel`
  /// (`language_features.dart`: `model.ts:1629-1633`).
  final bool isForSimpleWidget;

  /// 1:1: `TextModel._options.trimAutoWhitespace` passed down to the buffer so
  /// auto-whitespace edits record their trim candidates.
  ///
  /// Defaults to `false`: a bare [Document] (the buffer-level API used by tests
  /// and the controller) keeps the historical "record nothing" behaviour, and
  /// [TextModel] turns it on according to its resolved options.
  bool trimAutoWhitespace = false;

  /// 1:1: `TextModel._trimAutoWhitespaceLines` — the lines the *last* buffer
  /// edit marked as auto-whitespace removal candidates, or `null` when that
  /// edit recorded none.
  List<int>? trimAutoWhitespaceLineNumbers;

  late DecorationManager _decorations = _newDecorationManager();
  late EditStack _undoStack = EditStack(this);

  DecorationManager _newDecorationManager() {
    final DecorationManager manager = DecorationManager(this);
    manager.addChangeListener(() {
      for (final void Function() listener
          in List<void Function()>.of(_decorationListeners)) {
        listener();
      }
    });
    manager.addDecorationsChangedListener(
        (ModelDecorationsChangedEvent event) {
      for (final void Function(ModelDecorationsChangedEvent) listener
          in List<void Function(ModelDecorationsChangedEvent)>.of(
              _decorationChangedListeners)) {
        listener(event);
      }
    });
    return manager;
  }

  int _versionId = 0;

  /// 1:1: `_alternativeVersionId` — the version a view can cache against; undo
  /// moves it back to the element's `beforeVersionId`, redo forward again.
  /// Exposed as +1 by [TextModel.getAlternativeVersionId].
  int _alternativeVersionId = 0;

  /// 1:1: `_isUndoing` / `_isRedoing` — so listeners can distinguish the source.
  bool _isUndoing = false;
  bool _isRedoing = false;

  final List<void Function(DocumentContentChangedEvent)> _contentListeners =
      <void Function(DocumentContentChangedEvent)>[];

  // 1:1: `DidChangeContentEmitter` deferred state. `beginDeferredEmit` /
  // `endDeferredEmit` coalesce events fired during one model operation; this is
  // what turns undo-of-(edit+EOL) into a single content event.
  int _contentDeferredCnt = 0;
  DocumentContentChangedEvent? _deferredContentEvent;

  void _beginDeferredContentEmit() => _contentDeferredCnt++;

  void _endDeferredContentEmit([List<Selection>? resultingSelection]) {
    _contentDeferredCnt--;
    if (_contentDeferredCnt == 0) {
      final DocumentContentChangedEvent? pending = _deferredContentEvent;
      if (pending != null) {
        _deferredContentEvent = null;
        _dispatchContentEvent(
            resultingSelection == null
                ? pending
                : pending.withResultingSelection(resultingSelection));
      }
    }
  }

  void _emitContentEvent(DocumentContentChangedEvent event) {
    if (_contentDeferredCnt > 0) {
      final DocumentContentChangedEvent? pending = _deferredContentEvent;
      _deferredContentEvent =
          pending == null ? event : DocumentContentChangedEvent.merge(pending, event);
      return;
    }
    _dispatchContentEvent(event);
  }

  void _dispatchContentEvent(DocumentContentChangedEvent event) {
    for (final void Function(DocumentContentChangedEvent) listener
        in List<void Function(DocumentContentChangedEvent)>.of(
            _contentListeners)) {
      listener(event);
    }
  }

  final List<void Function()> _decorationListeners = <void Function()>[];

  final List<void Function(ModelDecorationsChangedEvent)>
      _decorationChangedListeners =
      <void Function(ModelDecorationsChangedEvent)>[];

  void _resetForBuffer() {
    _versionId = 0;
    _alternativeVersionId = 0;
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// 1:1: `getVersionId()`.
  @override
  int getVersionId() => _versionId;

  /// 1:1: `getAlternativeVersionId()`.
  int getAlternativeVersionId() => _alternativeVersionId;

  /// The number of lines.
  @override
  int getLineCount() => _buffer.getLineCount();

  /// Total length in UTF-16 code units.
  int getLength() => _buffer.getLength();

  /// 1:1: `mightContainRTL()`.
  bool mightContainRTL() => _buffer.mightContainRTL();

  /// 1:1: `mightContainNonBasicASCII()`.
  bool mightContainNonBasicASCII() => _buffer.mightContainNonBasicASCII();

  /// 1:1: `mightContainUnusualLineTerminators()`.
  bool mightContainUnusualLineTerminators() =>
      _buffer.mightContainUnusualLineTerminators();

  /// 1:1: `getBOM()`.
  String getBOM() => _buffer.getBOM();

  /// The whole text.
  String getValue() => _buffer.getValueInRange(
      Range(1, 1, getLineCount(), getLineMaxColumn(getLineCount())));

  /// One line, without its terminator.
  @override
  String getLineContent(int lineNumber) => _buffer.getLineContent(lineNumber);

  /// Line length without the terminator.
  @override
  int getLineLength(int lineNumber) => _buffer.getLineLength(lineNumber);

  /// 1:1: `getLinesContent()`.
  List<String> getLinesContent() => _buffer.getLinesContent();

  /// Highest valid column on a line (`length + 1`).
  @override
  int getLineMaxColumn(int lineNumber) =>
      _buffer.getLineMaxColumn(lineNumber);

  /// 1:1: `getLineFirstNonWhitespaceColumn(lineNumber)`.
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _buffer.getLineFirstNonWhitespaceColumn(lineNumber);

  /// 1:1: `getLineLastNonWhitespaceColumn(lineNumber)`.
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      _buffer.getLineLastNonWhitespaceColumn(lineNumber);

  /// The document's EOL (`'\n'` or `'\r\n'`).
  @override
  String getEOL() => _buffer.getEOL();

  /// 1:1: `getEndOfLineSequence()` — `EndOfLineSequence.lf` (0) or `.crlf` (1).
  int getEndOfLineSequence() => getEOL() == '\n'
      ? EndOfLineSequence.lf
      : EndOfLineSequence.crlf;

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

  /// 1:1: `getValueLengthInRange(range, eol = TextDefined)`.
  int getValueLengthInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _buffer.getValueLengthInRange(range, eol);

  /// 1:1: `getCharacterCountInRange(range, eol = TextDefined)`.
  int getCharacterCountInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _buffer.getCharacterCountInRange(range, eol);

  /// 1:1: `createSnapshot(preserveBOM)`.
  ITextSnapshot createSnapshot(bool preserveBOM) =>
      _buffer.createSnapshot(preserveBOM);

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
  // Whole-document replacement
  // ---------------------------------------------------------------------------

  /// 1:1: `TextModel.setValue` — replaces the whole text with a fresh buffer,
  /// drops all decorations and undo history, increments the version, and emits
  /// one flush content-change event.
  ///
  /// Upstream creates a new `ITextBuffer` with the model's `defaultEOL`; the
  /// replacement buffer is built the same way, so the EOL and BOM of [value]
  /// are re-detected rather than forced onto the old buffer's EOL.
  void setValue(String value) {
    final Range oldFullModelRange = getFullModelRange();
    final int oldModelValueLength = getValueLengthInRange(oldFullModelRange);
    final PieceTreeTextBuffer oldBuffer = _buffer;

    final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
      ..acceptChunk(value);
    _buffer = builder.finish().create(_defaultEOL).textBuffer;
    oldBuffer.dispose();

    // Destroy all decorations (1:1: upstream resets the decoration map and
    // trees without firing a decoration-change event).
    _decorations.dispose();
    _decorations = _newDecorationManager();

    // Destroy the edit history and settings.
    _undoStack = EditStack(this);
    trimAutoWhitespaceLineNumbers = null;

    _versionId++;
    _alternativeVersionId = _versionId;

    final DocumentContentChangedEvent event = DocumentContentChangedEvent(
      changes: <DocumentContentChange>[
        DocumentContentChange(
          range: oldFullModelRange,
          rangeOffset: 0,
          rangeLength: oldModelValueLength,
          text: getValue(),
        ),
      ],
      versionId: _versionId,
      isUndoing: false,
      isRedoing: false,
      isFlush: true,
      eol: getEOL(),
    );
    _emitContentEvent(event);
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
    _beginDeferredContentEmit();
    List<Selection>? afterCursorState;
    try {
      // One undo element per user gesture: get (or create) the open element, then
      // append this batch's changes to it.
      final SingleModelEditStackElement element =
          _undoStack.getOrCreateEditStackElement(
        beforeCursorState,
        alternativeVersionId: _alternativeVersionId,
        eol: getEndOfLineSequence(),
      );

      final ApplyEditsResult result =
          _buffer.applyEdits(operations, trimAutoWhitespace, true);
      trimAutoWhitespaceLineNumbers = result.trimAutoWhitespaceLineNumbers;

      afterCursorState = cursorStateComputer
          ?.call(result.reverseEdits ?? const <IValidEditOperation>[]);

      final List<TextChange> textChanges = _textChangesOf(result);
      _afterEdits(result, afterCursorState);
      // Record the *post-edit* alternative version and EOL, matching Upstream's
      // `editStackElement.append(..., getModelEOL(model),
      // model.getAlternativeVersionId(), ...)`.
      element.append(
        textChanges,
        getEndOfLineSequence(),
        _alternativeVersionId,
        afterCursorState,
      );
      return afterCursorState;
    } finally {
      // Deferred content events fire after the undo element recorded the edit,
      // matching Upstream's `DidChangeContentEmitter.endDeferredEmit`.
      _endDeferredContentEmit(afterCursorState);
    }
  }

  /// 1:1: `applyEdits(operations, computeUndoEdits)`.
  ///
  /// With `computeUndoEdits: false` the edit bypasses history (used for undo and
  /// redo themselves).
  List<IValidEditOperation> applyEdits(
      List<ValidAnnotatedEditOperation> operations,
      {bool computeUndoEdits = true}) {
    _beginDeferredContentEmit();
    try {
      final ApplyEditsResult result =
          _buffer.applyEdits(operations, trimAutoWhitespace, computeUndoEdits);
      trimAutoWhitespaceLineNumbers = result.trimAutoWhitespaceLineNumbers;
      final List<IValidEditOperation> reverse =
          result.reverseEdits ?? const <IValidEditOperation>[];
      _afterEdits(result, null);
      return reverse;
    } finally {
      _endDeferredContentEmit();
    }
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
    _alternativeVersionId = _versionId;
    _undoStack.setVersionId(_alternativeVersionId);
    // 1:1: `_doApplyEdits` fires `onDidChangeDecorations` (all flags set) before
    // the content event when an edit moved decorations.
    _decorations.fireAllChanged();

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
        eol: getEOL(),
        isEolChange: false,
        resultingSelection: resultingSelection,
      );
      _emitContentEvent(event);
    }
  }

  // ---------------------------------------------------------------------------
  // EOL changes
  // ---------------------------------------------------------------------------

  /// 1:1: `setEOL(eol)` — switches the buffer's EOL sequence without touching
  /// the undo stack.
  ///
  /// Decorations keep their line/column range (offsets are recomputed), the
  /// version and alternative version advance, and one content-change event with
  /// `isEolChange: true` and the full-model replacement change is emitted.
  /// Setting the current EOL again is a no-op (no version bump, no event).
  void setEOL(int eol) {
    final String newEOL =
        eol == EndOfLineSequence.crlf ? '\r\n' : '\n';
    if (_buffer.getEOL() == newEOL) return;

    final Range oldFullModelRange = getFullModelRange();
    final int oldModelValueLength = getValueLengthInRange(oldFullModelRange);

    // 1:1: `_onBeforeEOLChange()` — resolve every decoration's range before the
    // offset space changes.
    _decorations.ensureAllNodesHaveRanges();
    _buffer.setEOL(newEOL);
    _versionId++;
    _alternativeVersionId = _versionId;
    // 1:1: `_onAfterEOLChange()` — map the preserved ranges back to offsets.
    _decorations.applyEOLChange(_versionId);

    final DocumentContentChangedEvent event = DocumentContentChangedEvent(
      changes: <DocumentContentChange>[
        DocumentContentChange(
          range: oldFullModelRange,
          rangeOffset: 0,
          rangeLength: oldModelValueLength,
          text: getValue(),
        ),
      ],
      versionId: _versionId,
      isUndoing: false,
      isRedoing: false,
      isEolChange: true,
      eol: getEOL(),
    );
    _emitContentEvent(event);
  }

  /// 1:1: `pushEOL(eol)` — the preferred way to change EOL: lands on the undo
  /// stack as (part of) the current edit group.
  void pushEOL(int eol) {
    if (getEndOfLineSequence() == eol) return;
    _beginDeferredContentEmit();
    try {
      final SingleModelEditStackElement element =
          _undoStack.getOrCreateEditStackElement(
        null,
        alternativeVersionId: _alternativeVersionId,
        eol: getEndOfLineSequence(),
      );
      setEOL(eol);
      element.append(
        const <TextChange>[],
        getEndOfLineSequence(),
        _alternativeVersionId,
        null,
      );
    } finally {
      _endDeferredContentEmit();
    }
  }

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
    _applyUndoRedoEdits(changes, eol,
        resultingVersionId: resultingVersionId,
        isUndoing: true,
        resultingSelection: resultingSelection);
  }

  @override
  void applyRedo(List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection) {
    _applyUndoRedoEdits(changes, eol,
        resultingVersionId: resultingVersionId,
        isUndoing: false,
        resultingSelection: resultingSelection);
  }

  /// 1:1: `_applyUndoRedoEdits(edits, eol, isUndoing, isRedoing, …)`.
  ///
  /// Undo applies the *old* text at the old positions; redo applies the new text
  /// at the new ones. Both bypass history so they do not record themselves.
  void _applyUndoRedoEdits(
    List<TextChange> changes,
    int eol, {
    required int resultingVersionId,
    required bool isUndoing,
    List<Selection>? resultingSelection,
  }) {
    _beginDeferredContentEmit();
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

      // Undo/redo must not create a new history entry.
      final ApplyEditsResult result =
          _buffer.applyEdits(operations, trimAutoWhitespace, false);
      trimAutoWhitespaceLineNumbers = result.trimAutoWhitespaceLineNumbers;
      _afterEdits(result, resultingSelection);
      // 1:1: `_applyUndoRedoEdits` restores the stack element's EOL, then
      // overwrites the alternative version with the element's recorded
      // alternative version id.
      setEOL(eol);
      _alternativeVersionId = resultingVersionId;
    } finally {
      _isUndoing = false;
      _isRedoing = false;
      // 1:1: `_onDidChangeDecorations.endDeferredEmit()` /
      // `_eventEmitter.endDeferredEmit(resultingSelection)`.
      _endDeferredContentEmit(resultingSelection);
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
  ///
  /// Returns tree nodes for source compatibility with existing controller/view
  /// callers; use [TextModel.getDecorationsInRange] or
  /// [DecorationManager.getModelDecorationsInRange] for `IModelDecoration`
  /// values.
  List<Object?> getDecorationsInRange(Range range,
          [int ownerId = 0,
          bool filterOutValidation = false,
          bool filterFontDecorations = false,
          bool onlyMarginDecorations = false]) =>
      _decorations.getDecorationsInRange(range, ownerId, filterOutValidation,
          filterFontDecorations, onlyMarginDecorations);

  /// Removes every decoration belonging to [ownerId].
  void removeDecorationsWithOwnerId(int ownerId) =>
      _decorations.removeAllDecorationsWithOwnerId(ownerId);

  /// 1:1: `removeAllDecorationsWithOwnerId(ownerId)`.
  void removeAllDecorationsWithOwnerId(int ownerId) =>
      _decorations.removeAllDecorationsWithOwnerId(ownerId);

  /// 1:1: `getDecorationOptions(decorationId)`.
  DecorationOptionsLike? getDecorationOptions(String decorationId) =>
      _decorations.getDecorationOptions(decorationId);

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation, filterFontDecorations)`.
  List<ModelDecoration> getAllDecorations(
          [int ownerId = 0,
          bool filterOutValidation = false,
          bool filterFontDecorations = false]) =>
      _decorations.getAllModelDecorations(
          ownerId, filterOutValidation, filterFontDecorations);

  /// 1:1: `getOverviewRulerDecorations(ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  List<ModelDecoration> getOverviewRulerDecorations(
          [int ownerId = 0,
          bool filterOutValidation = false,
          bool filterFontDecorations = false]) =>
      _decorations.getOverviewRulerDecorations(
          ownerId, filterOutValidation, filterFontDecorations);

  /// 1:1: `getAllMarginDecorations(ownerId)`.
  List<ModelDecoration> getAllMarginDecorations([int ownerId = 0]) =>
      _decorations.getAllMarginDecorations(ownerId);

  /// 1:1: `getInjectedTextDecorations(ownerId)`.
  List<ModelDecoration> getInjectedTextDecorations([int ownerId = 0]) =>
      _decorations.getInjectedTextDecorations(ownerId);

  /// 1:1: `getInjectedTextInInterval(host, start, end, ownerId)` — raw-offset
  /// injected-text query used by `TextModel.getLineInjectedText`.
  List<ModelDecoration> getInjectedTextInInterval(
          int startOffset, int endOffset, [int ownerId = 0]) =>
      _decorations.getInjectedTextInInterval(startOffset, endOffset, ownerId);

  /// 1:1: `getFontDecorationsInRange(range, ownerId)`.
  List<ModelDecoration> getFontDecorationsInRange(Range range,
          [int ownerId = 0]) =>
      _decorations.getFontDecorationsInRange(range, ownerId);

  /// 1:1: `getCustomLineHeightsDecorations(ownerId)`.
  List<ModelDecoration> getCustomLineHeightsDecorations([int ownerId = 0]) =>
      _decorations.getCustomLineHeightsDecorations(ownerId);

  /// 1:1: `getCustomLineHeightsDecorationsInRange(range, ownerId)`.
  List<ModelDecoration> getCustomLineHeightsDecorationsInRange(Range range,
          [int ownerId = 0]) =>
      _decorations.getCustomLineHeightsDecorationsInRange(range, ownerId);

  /// 1:1: `getLineDecorations(lineNumber, ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  List<ModelDecoration> getLineDecorations(
          int lineNumber,
          [int ownerId = 0,
          bool filterOutValidation = false,
          bool filterFontDecorations = false]) =>
      _decorations.getLineDecorations(
          lineNumber, ownerId, filterOutValidation, filterFontDecorations);

  /// 1:1: `getLinesDecorations(_startLineNumber, _endLineNumber, ownerId,
  /// filterOutValidation, filterFontDecorations, onlyMarginDecorations)`.
  List<ModelDecoration> getLinesDecorations(
          int startLineNumber,
          int endLineNumber,
          [int ownerId = 0,
          bool filterOutValidation = false,
          bool filterFontDecorations = false,
          bool onlyMarginDecorations = false]) =>
      _decorations.getLinesDecorations(startLineNumber, endLineNumber, ownerId,
          filterOutValidation, filterFontDecorations, onlyMarginDecorations);

  /// 1:1: `changeDecorations(callback, ownerId)`.
  T? changeDecorations<T>(
          T Function(DecorationChangeAccessor changeAccessor) callback,
          [int ownerId = 0]) =>
      _decorations.changeDecorations(callback, ownerId);

  /// 1:1: `_validateRangeRelaxedNoAllocations(range)` — clamps both corners to
  /// the document without surrogate-pair expansion.
  @override
  Range validateRangeRelaxed(IRange range) {
    final int linesCount = getLineCount();

    int startLineNumber = range.startLineNumber;
    int startColumn = range.startColumn;
    if (startLineNumber < 1) {
      startLineNumber = 1;
      startColumn = 1;
    } else if (startLineNumber > linesCount) {
      startLineNumber = linesCount;
      startColumn = getLineMaxColumn(startLineNumber);
    } else if (startColumn <= 1) {
      startColumn = 1;
    } else {
      final int maxColumn = getLineMaxColumn(startLineNumber);
      if (startColumn >= maxColumn) startColumn = maxColumn;
    }

    int endLineNumber = range.endLineNumber;
    int endColumn = range.endColumn;
    if (endLineNumber < 1) {
      endLineNumber = 1;
      endColumn = 1;
    } else if (endLineNumber > linesCount) {
      endLineNumber = linesCount;
      endColumn = getLineMaxColumn(endLineNumber);
    } else if (endColumn <= 1) {
      endColumn = 1;
    } else {
      final int maxColumn = getLineMaxColumn(endLineNumber);
      if (endColumn >= maxColumn) endColumn = maxColumn;
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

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

  /// 1:1: `onDidChangeDecorations` with Upstream's event payload.
  void addDecorationsChangedListener(
          void Function(ModelDecorationsChangedEvent event) listener) =>
      _decorationChangedListeners.add(listener);

  /// Removes a listener added with [addDecorationsChangedListener].
  void removeDecorationsChangedListener(
          void Function(ModelDecorationsChangedEvent event) listener) =>
      _decorationChangedListeners.remove(listener);

  /// Releases listener registrations and decorations, and marks the document
  /// disposed (`isDisposed` becomes true).
  ///
  /// 1:1: upstream `TextModel.dispose()` (`common/model/textModel.ts:414-432`)
  /// sets `_isDisposed = true` and disposes the model's parts. The port's
  /// `dispose` is idempotent per the `IDisposable` contract: once
  /// [isDisposed] is true a repeated call returns immediately, so listeners
  /// and decorations are released exactly once.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _contentListeners.clear();
    _decorationListeners.clear();
    _decorationChangedListeners.clear();
    _decorations.dispose();
  }
}
