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
//
// Model-level capabilities that are not buffer reads live here, 1:1 with
// `textModel.ts`: `validatePosition` / `validateRange` / `isValidRange` /
// `modifyPosition` (surrogate-pair aware), `setValue` (fresh buffer, flush
// event, decorations/history reset), `createSnapshot` (chunk-coalescing
// `TextModelSnapshot`), `normalizeIndentation`, `mightContainRTL`,
// `getLinesContent`, `getCharacterCountInRange`, `findMatches` /
// `findNextMatch` / `findPreviousMatch`, and `getValue` / `getValueLength`
// with EOL and BOM options. Their expectations are frozen from the real
// Upstream runtime in `test/monaco/textbuffer/reference/`.


import '../textbuffer/decorations.dart' show DecorationSpec;
import '../textbuffer/document.dart'
    show Document, DocumentContentChange, DocumentContentChangedEvent;
import '../textbuffer/indentation.dart' as indentation;
import '../textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import '../textbuffer/piece_tree_types.dart'
    show DefaultEndOfLine, EndOfLinePreference, FindMatch, ITextSnapshot;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show isHighSurrogate;
import '../textbuffer/text_model_search.dart'
    show SearchParams, SearchableModel, TextModelSearch, limitFindCount;

export '../textbuffer/document.dart'
    show DocumentContentChange, DocumentContentChangedEvent;

/// 1:1: `TextModel` — document state plus `onDidChangeContent`.
///
/// A single model may be attached to several view models; each view model listens
/// here for changes. That relationship is why this layer exists separately from
/// `Document`: `Document` is the storage contract, `TextModel` is the state
/// contract shared by every view.
class TextModel implements SearchableModel {
  TextModel._(this._document, this._indentSize, this._insertSpaces);

  /// Creates a model over [text].
  ///
  /// 1:1: `TextModel.createFromString` (the common standalone path).
  ///
  /// [indentSize] and [insertSpaces] are the model options
  /// `TextModel.normalizeIndentation` reads. Upstream's defaults are
  /// `indentSize: 4, insertSpaces: true` (see `EDITOR_MODEL_DEFAULTS`); the
  /// current port does not model the full option set or indentation detection.
  factory TextModel.createFromString(
    String text, {
    int defaultEOL = DefaultEndOfLine.lf,
    int indentSize = 4,
    bool insertSpaces = true,
  }) =>
      TextModel._(
        Document.create(text, defaultEOL: defaultEOL),
        indentSize,
        insertSpaces,
      );

  /// Wraps an existing document (used by tests and by the view layers).
  factory TextModel.wrap(
    Document document, {
    int indentSize = 4,
    bool insertSpaces = true,
  }) =>
      TextModel._(
        document,
        indentSize,
        insertSpaces,
      );

  final Document _document;
  final int _indentSize;
  final bool _insertSpaces;

  /// The underlying storage. View models read lines from here.
  Document get document => _document;

  /// Effective `indentSize` option used by [normalizeIndentation].
  int get indentSize => _indentSize;

  /// Effective `insertSpaces` option used by [normalizeIndentation].
  bool get insertSpaces => _insertSpaces;

  // ---------------------------------------------------------------------------
  // Identity and version
  // ---------------------------------------------------------------------------

  /// 1:1: `getVersionId()` — monotonic, bumped once per applied edit batch.
  ///
  /// Upstream model versions start at 1 (a fresh `TextModel` is at version 1 and
  /// its first edit yields version 2). `Document`'s internal counter starts at
  /// 0, so the wrapper presents `document.getVersionId() + 1` and shifts event
  /// versions the same way.
  int getVersionId() => _document.getVersionId() + 1;

  /// 1:1: `getLanguageId()`; the port stores it on the view side for now.
  String get languageId => 'plaintext';

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// 1:1: `getLineCount()`.
  @override
  int getLineCount() => _document.getLineCount();

  /// 1:1: `getLineContent(lineNumber)`.
  @override
  String getLineContent(int lineNumber) => _document.getLineContent(lineNumber);

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) => _document.getLineLength(lineNumber);

  /// 1:1: `getLineMaxColumn(lineNumber)`.
  @override
  int getLineMaxColumn(int lineNumber) =>
      _document.getLineMaxColumn(lineNumber);

  /// 1:1: `getLineMinColumn(lineNumber)`.
  int getLineMinColumn(int lineNumber) => 1;

  /// 1:1: `getLineFirstNonWhitespaceColumn(lineNumber)`.
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _document.getLineFirstNonWhitespaceColumn(lineNumber);

  /// 1:1: `getLineLastNonWhitespaceColumn(lineNumber)`.
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      _document.getLineLastNonWhitespaceColumn(lineNumber);

  /// 1:1: `getLinesContent()`.
  List<String> getLinesContent() => _document.getLinesContent();

  /// 1:1: `getEOL()`.
  @override
  String getEOL() => _document.getEOL();

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  @override
  int getOffsetAt(int lineNumber, int column) =>
      _document.getOffsetAt(lineNumber, column);

  /// 1:1: `getPositionAt(offset)`.
  @override
  Position getPositionAt(int offset) => _document.getPositionAt(offset);

  /// 1:1: `getFullModelRange()`.
  Range getFullModelRange() => _document.getFullModelRange();

  /// 1:1: `getValueInRange(range, eol)`.
  ///
  /// The range is validated first (clamped to the document, surrogate pairs
  /// expanded), 1:1 with `TextModel.getValueInRange`.
  @override
  String getValueInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getValueInRange(validateRange(range), eol);

  /// 1:1: `getValueLengthInRange(range, eol)`.
  ///
  /// Offsets use the text EOL, so a cross-line range needs compensation when
  /// the requested EOL differs in length from the document's EOL (1:1 with
  /// `PieceTreeTextBuffer.getValueLengthInRange`).
  int getValueLengthInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getValueLengthInRange(validateRange(range), eol);

  /// 1:1: `getCharacterCountInRange(range, eol)`.
  ///
  /// Counts user-perceived characters (a surrogate pair is one character)
  /// instead of UTF-16 code units.
  int getCharacterCountInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getCharacterCountInRange(validateRange(range), eol);

  /// 1:1: `getValue()`.
  ///
  /// Accepts the Upstream optional `eol` and `preserveBOM` arguments; the
  /// model's stored BOM is only prepended when [preserveBOM] is true.
  String getValue([
    int eol = EndOfLinePreference.textDefined,
    bool preserveBOM = false,
  ]) {
    final String value = getValueInRange(getFullModelRange(), eol);
    return preserveBOM ? _document.getBOM() + value : value;
  }

  /// 1:1: `getValueLength(eol, preserveBOM)`.
  int getValueLength([
    int eol = EndOfLinePreference.textDefined,
    bool preserveBOM = false,
  ]) {
    final int length = getValueLengthInRange(getFullModelRange(), eol);
    return preserveBOM ? _document.getBOM().length + length : length;
  }

  /// 1:1: `mightContainRTL()`.
  bool mightContainRTL() => _document.mightContainRTL();

  /// 1:1: `mightContainNonBasicASCII()`.
  bool mightContainNonBasicASCII() => _document.mightContainNonBasicASCII();

  /// 1:1: `mightContainUnusualLineTerminators()`.
  bool mightContainUnusualLineTerminators() =>
      _document.mightContainUnusualLineTerminators();

  /// 1:1: `createSnapshot(preserveBOM)`.
  ///
  /// Wraps the buffer snapshot in a [TextModelSnapshot], which coalesces the
  /// buffer's per-piece chunks and suppresses the empty first chunk upstream's
  /// `TextModelSnapshot` suppresses (an empty model reads `null`).
  ITextSnapshot createSnapshot([bool preserveBOM = false]) =>
      TextModelSnapshot(_document.createSnapshot(preserveBOM));

  // ---------------------------------------------------------------------------
  // Position / range validation and indentation
  // ---------------------------------------------------------------------------

  /// 1:1: `validatePosition(position)`.
  ///
  /// Clamps out-of-document positions and, when a position falls between the
  /// two code units of a high/low surrogate pair, moves it before the pair.
  ///
  /// Dart difference: [IPosition] is integer-typed, so Upstream's NaN and
  /// fractional inputs have no representation in this port. The clamping rules
  /// for all representable inputs are the same; see the reference README for
  /// the Upstream cases that cannot be ported.
  Position validatePosition(IPosition position) {
    if (position is Position &&
        _isValidPosition(position.lineNumber, position.column,
            surrogatePairs: true)) {
      return position;
    }
    return _validatePosition(position.lineNumber, position.column,
        surrogatePairs: true);
  }

  /// 1:1: `isValidRange(range)`.
  bool isValidRange(Range range) => _isValidRange(range, surrogatePairs: true);

  /// 1:1: `validateRange(range)`.
  ///
  /// Clamps both corners and expands a range that starts or ends inside a
  /// surrogate pair so it always covers the whole pair. A collapsed range
  /// inside a pair is moved before the pair instead of being expanded.
  Range validateRange(IRange range) {
    if (range is Range && _isValidRange(range, surrogatePairs: true)) {
      return range;
    }

    final Position start = _validatePosition(
        range.startLineNumber, range.startColumn,
        surrogatePairs: false);
    final Position end = _validatePosition(
        range.endLineNumber, range.endColumn,
        surrogatePairs: false);
    final int startLineNumber = start.lineNumber;
    final int startColumn = start.column;
    final int endLineNumber = end.lineNumber;
    final int endColumn = end.column;

    final bool startInsideSurrogatePair = _isInsideSurrogatePair(
        startLineNumber, startColumn,
        endColumnCheck: false);
    final bool endInsideSurrogatePair = _isInsideSurrogatePair(
        endLineNumber, endColumn,
        endColumnCheck: true);

    if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn, endLineNumber, endColumn);
    }

    if (startLineNumber == endLineNumber && startColumn == endColumn) {
      // Do not expand a collapsed range, simply move it before the pair.
      return Range(
          startLineNumber, startColumn - 1, endLineNumber, endColumn - 1);
    }

    if (startInsideSurrogatePair && endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn + 1);
    }

    if (startInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn);
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn + 1);
  }

  /// 1:1: `modifyPosition(rawPosition, offset)`.
  ///
  /// Moves [offset] UTF-16 code units from [rawPosition] and clamps the result
  /// to the document.
  Position modifyPosition(IPosition rawPosition, int offset) {
    final int candidate =
        getOffsetAt(rawPosition.lineNumber, rawPosition.column) + offset;
    final int length = _document.getLength();
    return getPositionAt(
        candidate < 0 ? 0 : (candidate > length ? length : candidate));
  }

  /// 1:1: `normalizeIndentation(str)`.
  ///
  /// Re-emits the leading whitespace run according to the model's
  /// `indentSize`/`insertSpaces` options; the rest of the string is untouched.
  String normalizeIndentation(String str) =>
      indentation.normalizeIndentation(str, _indentSize, _insertSpaces);

  bool _isValidPosition(int lineNumber, int column,
      {required bool surrogatePairs}) {
    if (lineNumber < 1 || column < 1) return false;
    if (lineNumber > getLineCount()) return false;
    if (column == 1) return true;
    final int maxColumn = getLineMaxColumn(lineNumber);
    if (column > maxColumn) return false;
    if (surrogatePairs) {
      final int charCodeBefore =
          getLineContent(lineNumber).codeUnitAt(column - 2);
      if (isHighSurrogate(charCodeBefore)) return false;
    }
    return true;
  }

  bool _isValidRange(IRange range, {required bool surrogatePairs}) {
    if (!_isValidPosition(range.startLineNumber, range.startColumn,
        surrogatePairs: false)) {
      return false;
    }
    if (!_isValidPosition(range.endLineNumber, range.endColumn,
        surrogatePairs: false)) {
      return false;
    }
    if (!surrogatePairs) return true;
    return !_isInsideSurrogatePair(range.startLineNumber, range.startColumn,
            endColumnCheck: false) &&
        !_isInsideSurrogatePair(range.endLineNumber, range.endColumn,
            endColumnCheck: true);
  }

  /// Whether [column] on [lineNumber] sits just after a high surrogate and
  /// therefore inside a high/low pair.
  ///
  /// Upstream checks the start unconditionally once `column > 1`, while the
  /// end check only applies when `endColumn <= lineLength` (an end-of-line
  /// position is never "inside" the pair).
  bool _isInsideSurrogatePair(int lineNumber, int column,
      {required bool endColumnCheck}) {
    if (column <= 1) return false;
    final int lineLength = getLineLength(lineNumber);
    if (endColumnCheck && column > lineLength) return false;
    return isHighSurrogate(getLineContent(lineNumber).codeUnitAt(column - 2));
  }

  Position _validatePosition(int rawLineNumber, int rawColumn,
      {required bool surrogatePairs}) {
    final int lineCount = getLineCount();
    if (rawLineNumber < 1) return const Position(1, 1);
    if (rawLineNumber > lineCount) {
      return Position(lineCount, getLineMaxColumn(lineCount));
    }
    final int lineNumber = rawLineNumber;
    if (rawColumn <= 1) return Position(lineNumber, 1);
    final int maxColumn = getLineMaxColumn(lineNumber);
    if (rawColumn >= maxColumn) return Position(lineNumber, maxColumn);
    if (surrogatePairs) {
      final int charCodeBefore =
          getLineContent(lineNumber).codeUnitAt(rawColumn - 2);
      if (isHighSurrogate(charCodeBefore)) {
        return Position(lineNumber, rawColumn - 1);
      }
    }
    return Position(lineNumber, rawColumn);
  }

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  /// 1:1: `setValue(value)`.
  ///
  /// [value] is either a [String] or an [ITextSnapshot] (read to the end).
  /// Replaces the whole text with a fresh buffer (re-detecting EOL/BOM),
  /// destroys all decorations and undo history, increments the version and
  /// emits one flush content-change event. As with the rest of this wrapper,
  /// listeners registered through [onDidChangeContent] only fire once
  /// [attach] has wired the document.
  void setValue(Object value) {
    final String text;
    if (value is String) {
      text = value;
    } else if (value is ITextSnapshot) {
      text = _readSnapshot(value);
    } else {
      throw ArgumentError.value(
          value, 'value', 'Expected a String or an ITextSnapshot');
    }
    _document.setValue(text);
  }

  static String _readSnapshot(ITextSnapshot snapshot) {
    final StringBuffer buffer = StringBuffer();
    String? chunk = snapshot.read();
    while (chunk != null) {
      buffer.write(chunk);
      chunk = snapshot.read();
    }
    return buffer.toString();
  }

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
  // Find
  // ---------------------------------------------------------------------------

  /// 1:1: `findMatches(searchString, searchScope, isRegex, matchCase,
  /// wordSeparators, captureMatches, limitResultCount = LIMIT_FIND_COUNT)`.
  ///
  /// [searchScope] accepts `null`, `true` or `false` for the whole model, a
  /// single [IRange], or a list of ranges. Matching Upstream, ranges are
  /// validated, sorted by start position and merged when they intersect.
  ///
  /// Port note: Upstream's non-regex single-line case calls the piece-tree
  /// buffer's `findMatchesLineByLine` fast path; this port routes every search
  /// through [TextModelSearch], the same engine the find controller uses. Both
  /// paths agree for whole-model and line-aligned scopes; see
  /// `test/monaco/textbuffer/reference/README.md` for the recorded difference
  /// when a fast-path scope ends in the middle of a line.
  List<FindMatch> findMatches(
    String searchString,
    Object? searchScope,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches, [
    int limitResultCount = limitFindCount,
  ]) {
    List<Range>? searchRanges;
    if (searchScope != null && searchScope is! bool) {
      List<IRange>? rawRanges;
      if (searchScope is IRange) {
        rawRanges = <IRange>[searchScope];
      } else if (searchScope is Iterable) {
        final List<Object?> items = searchScope.toList();
        if (items.every((Object? item) => item is IRange)) {
          rawRanges = items.cast<IRange>();
        }
      }
      if (rawRanges != null) {
        searchRanges =
            rawRanges.map((IRange r) => validateRange(r)).toList();
      }
    }

    searchRanges ??= <Range>[getFullModelRange()];

    searchRanges.sort((Range a, Range b) {
      final int lineDelta = a.startLineNumber - b.startLineNumber;
      if (lineDelta != 0) return lineDelta;
      return a.startColumn - b.startColumn;
    });

    final List<Range> uniqueSearchRanges = <Range>[];
    if (searchRanges.isNotEmpty) {
      Range merged = searchRanges[0];
      for (int i = 1; i < searchRanges.length; i++) {
        final Range current = searchRanges[i];
        if (Range.areIntersecting(merged, current)) {
          merged = merged.plus(current);
        } else {
          uniqueSearchRanges.add(merged);
          merged = current;
        }
      }
      uniqueSearchRanges.add(merged);
    }

    final SearchParams searchParams =
        SearchParams(searchString, isRegex, matchCase, wordSeparators);
    final List<FindMatch> result = <FindMatch>[];
    for (final Range searchRange in uniqueSearchRanges) {
      result.addAll(TextModelSearch.findMatches(
          this, searchParams, searchRange, captureMatches, limitResultCount));
    }
    return result;
  }

  /// 1:1: `findNextMatch(searchString, searchStart, isRegex, matchCase,
  /// wordSeparators, captureMatches)`.
  ///
  /// [rawSearchStart] is validated first and matching wraps around the model.
  FindMatch? findNextMatch(
    String searchString,
    IPosition rawSearchStart,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches,
  ) {
    final Position searchStart = validatePosition(rawSearchStart);
    return TextModelSearch.findNextMatch(
      this,
      SearchParams(searchString, isRegex, matchCase, wordSeparators),
      searchStart,
      captureMatches,
    );
  }

  /// 1:1: `findPreviousMatch(searchString, searchStart, isRegex, matchCase,
  /// wordSeparators, captureMatches)`.
  ///
  /// [rawSearchStart] is validated first and matching wraps around the model.
  FindMatch? findPreviousMatch(
    String searchString,
    IPosition rawSearchStart,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches,
  ) {
    final Position searchStart = validatePosition(rawSearchStart);
    return TextModelSearch.findPreviousMatch(
      this,
      SearchParams(searchString, isRegex, matchCase, wordSeparators),
      searchStart,
      captureMatches,
    );
  }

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
      versionId: e.versionId + 1,
      isUndoing: e.isUndoing,
      isRedoing: e.isRedoing,
      isFlush: e.isFlush,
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
    this.isFlush = false,
    this.resultingSelection,
  });

  /// One entry per changed span, in application order.
  final List<DocumentContentChange> changes;

  /// The model's version after the change.
  final int versionId;

  final bool isUndoing;
  final bool isRedoing;

  /// 1:1: `IModelContentChangedEvent.isFlush` — true when the whole model was
  /// replaced by [TextModel.setValue] rather than edited incrementally.
  final bool isFlush;

  /// Cursor state to apply after the change, when the edit computed one.
  final List<Selection>? resultingSelection;

  /// Whether the change grew the line count.
  bool get grewLineCount => changes.any(
      (DocumentContentChange c) => c.text.contains('\n') && c.rangeLength == 0);

  @override
  String toString() => 'TextModelContentChangedEvent(v$versionId, '
      '${changes.length} change(s))';
}

/// 1:1: `class TextModelSnapshot implements ITextSnapshot`.
///
/// Upstream's model-level snapshot wraps the buffer's `ITextSnapshot` and:
///  * coalesces chunks until at least 64K characters have been collected (so a
///    large single-piece file is returned in one `read()`, and a many-piece
///    file in a small number of reads);
///  * skips empty chunks, which is why an empty model's first `read()` is
///    `null` even though the raw buffer snapshot yields an empty BOM chunk.
///
/// The wrapper is single-pass (`read()` after the end keeps returning `null`),
/// exactly like the buffer snapshot it wraps.
class TextModelSnapshot implements ITextSnapshot {
  TextModelSnapshot(this._source);

  static const int _chunkSize = 64 * 1024;

  final ITextSnapshot _source;
  bool _eos = false;

  @override
  String? read() {
    if (_eos) return null;

    final List<String> result = <String>[];
    int resultLength = 0;

    while (true) {
      final String? chunk = _source.read();
      if (chunk == null) {
        _eos = true;
        if (result.isEmpty) return null;
        return result.join();
      }
      if (chunk.isNotEmpty) {
        result.add(chunk);
        resultLength += chunk.length;
      }
      if (resultLength >= _chunkSize) {
        return result.join();
      }
    }
  }
}
