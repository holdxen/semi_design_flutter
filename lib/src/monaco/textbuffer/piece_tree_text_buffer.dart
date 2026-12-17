// Port of vscode-textbuffer `pieceTreeTextBuffer.ts`.
//
// The public face of the buffer: wraps [PieceTreeBase] with BOM tracking,
// RTL/unusual-terminator flags, EOL preference handling, and `applyEdits` — the
// single entry point that turns a list of edit operations into buffer mutations
// plus (optionally) the inverse operations the undo stack needs.
//
// Dart differences:
//  * `extends Disposable` + `Emitter` → a plain `_onDidChangeContent` list of
//    callbacks ([onDidChangeContent] / [addChangeListener]); no DI framework.
//  * `EndOfLinePreference` is a class of ints (see piece_tree_types.dart).
//  * `countEOL` returns a record; destructured with `.eolCount` etc.
//  * `Boolean(op.forceMoveMarkers)` → `op.forceMoveMarkers` (already a bool).

import 'eol_counter.dart';
import 'model_types.dart';
import 'piece_tree_base.dart';
import 'piece_tree_types.dart';
import 'position.dart';
import 'range.dart';
import 'text_change.dart';
import 'text_model_search.dart' show SearchableModel;

/// 1:1: `interface IReverseSingleEditOperation`.
class _ReverseSingleEditOperation extends IValidEditOperation {
  const _ReverseSingleEditOperation(
      super.identifier, super.range, super.text, super.textChange, this.sortIndex);

  final int sortIndex;
}

/// 1:1: `export class PieceTreeTextBuffer implements ITextBuffer`.
class PieceTreeTextBuffer implements SearchableModel {
  PieceTreeTextBuffer(
    List<StringBufferHolder> chunks,
    this._BOM,
    String eol,
    bool containsRTL,
    bool containsUnusualLineTerminators,
    bool isBasicASCII,
    bool eolNormalized,
  )   : _mightContainNonBasicASCII = !isBasicASCII,
        _mightContainRTL = containsRTL,
        _mightContainUnusualLineTerminators = containsUnusualLineTerminators {
    _pieceTree = PieceTreeBase(chunks, eol, eolNormalized);
  }

  late final PieceTreeBase _pieceTree;
  final String _BOM;

  bool _mightContainRTL;
  bool _mightContainUnusualLineTerminators;
  bool _mightContainNonBasicASCII;

  final List<void Function()> _changeListeners = <void Function()>[];

  /// 1:1: `onDidChangeContent` — fires after [applyEdits] mutated the buffer.
  void addChangeListener(void Function() listener) =>
      _changeListeners.add(listener);

  /// Releases listener registrations (1:1 with `Disposable.dispose`).
  void dispose() => _changeListeners.clear();

  // ---------------------------------------------------------------------------
  // TextBuffer
  // ---------------------------------------------------------------------------

  /// 1:1: `equals(other)`.
  bool equals(Object? other) {
    if (other is! PieceTreeTextBuffer) return false;
    if (_BOM != other._BOM) return false;
    if (getEOL() != other.getEOL()) return false;
    return _pieceTree.equal(other._pieceTree);
  }

  /// 1:1: `mightContainRTL()`.
  bool mightContainRTL() => _mightContainRTL;

  /// 1:1: `mightContainUnusualLineTerminators()`.
  bool mightContainUnusualLineTerminators() =>
      _mightContainUnusualLineTerminators;

  /// 1:1: `resetMightContainUnusualLineTerminators()`.
  void resetMightContainUnusualLineTerminators() {
    _mightContainUnusualLineTerminators = false;
  }

  /// 1:1: `mightContainNonBasicASCII()`.
  bool mightContainNonBasicASCII() => _mightContainNonBasicASCII;

  /// 1:1: `getBOM()`.
  String getBOM() => _BOM;

  /// 1:1: `getEOL()`.
  String getEOL() => _pieceTree.getEOL();

  /// 1:1: `createSnapshot(preserveBOM)`.
  ITextSnapshot createSnapshot(bool preserveBOM) =>
      _pieceTree.createSnapshot(preserveBOM ? _BOM : '');

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  int getOffsetAt(int lineNumber, int column) =>
      _pieceTree.getOffsetAt(lineNumber, column);

  /// 1:1: `getPositionAt(offset)`.
  Position getPositionAt(int offset) => _pieceTree.getPositionAt(offset);

  /// 1:1: `getRangeAt(start, length)`.
  Range getRangeAt(int start, int length) {
    final int end = start + length;
    final Position startPosition = getPositionAt(start);
    final Position endPosition = getPositionAt(end);
    return Range(startPosition.lineNumber, startPosition.column,
        endPosition.lineNumber, endPosition.column);
  }

  /// 1:1: `getValueInRange(range, eol = TextDefined)`.
  String getValueInRange(Range range,
      [int eol = EndOfLinePreference.textDefined]) {
    if (range.isEmptyRange()) return '';
    final String lineEnding = _getEndOfLine(eol);
    return _pieceTree.getValueInRange(range, lineEnding);
  }

  /// 1:1: `getValueLengthInRange(range, eol = TextDefined)`.
  int getValueLengthInRange(Range range,
      [int eol = EndOfLinePreference.textDefined]) {
    if (range.isEmptyRange()) return 0;

    if (range.startLineNumber == range.endLineNumber) {
      return range.endColumn - range.startColumn;
    }

    final int startOffset =
        getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset = getOffsetAt(range.endLineNumber, range.endColumn);

    // Offsets use the text EOL, so compensate when the requested EOL differs.
    int eolOffsetCompensation = 0;
    final String desiredEOL = _getEndOfLine(eol);
    final String actualEOL = getEOL();
    if (desiredEOL.length != actualEOL.length) {
      final int delta = desiredEOL.length - actualEOL.length;
      final int eolCount = range.endLineNumber - range.startLineNumber;
      eolOffsetCompensation = delta * eolCount;
    }

    return endOffset - startOffset + eolOffsetCompensation;
  }

  /// 1:1: `getCharacterCountInRange(range, eol = TextDefined)`.
  ///
  /// Counts user-perceived characters: a surrogate pair is one character.
  int getCharacterCountInRange(Range range,
      [int eol = EndOfLinePreference.textDefined]) {
    if (_mightContainNonBasicASCII) {
      int result = 0;

      final int fromLineNumber = range.startLineNumber;
      final int toLineNumber = range.endLineNumber;
      for (int lineNumber = fromLineNumber;
          lineNumber <= toLineNumber;
          lineNumber++) {
        final String lineContent = getLineContent(lineNumber);
        final int fromOffset =
            lineNumber == fromLineNumber ? range.startColumn - 1 : 0;
        final int toOffset = lineNumber == toLineNumber
            ? range.endColumn - 1
            : lineContent.length;

        for (int offset = fromOffset; offset < toOffset; offset++) {
          if (_isHighSurrogate(lineContent.codeUnitAt(offset))) {
            result = result + 1;
            offset = offset + 1;
          } else {
            result = result + 1;
          }
        }
      }

      result += _getEndOfLine(eol).length * (toLineNumber - fromLineNumber);
      return result;
    }

    return getValueLengthInRange(range, eol);
  }

  static bool _isHighSurrogate(int code) => code >= 0xD800 && code <= 0xDBFF;

  /// 1:1: `getNearestChunk(offset)`.
  String getNearestChunk(int offset) => _pieceTree.getNearestChunk(offset);

  /// 1:1: `getLength()`.
  int getLength() => _pieceTree.getLength();

  /// 1:1: `getLineCount()`.
  int getLineCount() => _pieceTree.getLineCount();

  /// 1:1: `getLinesContent()`.
  List<String> getLinesContent() => _pieceTree.getLinesContent();

  /// 1:1: `getLineContent(lineNumber)`.
  String getLineContent(int lineNumber) =>
      _pieceTree.getLineContent(lineNumber);

  /// 1:1: `getLineCharCode(lineNumber, index)`.
  int getLineCharCode(int lineNumber, int index) =>
      _pieceTree.getLineCharCode(lineNumber, index);

  /// 1:1: `getCharCode(offset)`.
  int getCharCode(int offset) => _pieceTree.getCharCode(offset);

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) => _pieceTree.getLineLength(lineNumber);

  /// 1:1: `getLineMinColumn(lineNumber)`.
  int getLineMinColumn(int lineNumber) => 1;

  /// 1:1: `getLineMaxColumn(lineNumber)`.
  int getLineMaxColumn(int lineNumber) => getLineLength(lineNumber) + 1;

  /// 1:1: `getLineFirstNonWhitespaceColumn(lineNumber)`.
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final int result = firstNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) return 0;
    return result + 1;
  }

  /// 1:1: `getLineLastNonWhitespaceColumn(lineNumber)`.
  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final int result = lastNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) return 0;
    return result + 2;
  }

  /// 1:1: `getPieceTree()` — exposes the underlying tree for tests.
  PieceTreeBase getPieceTree() => _pieceTree;

  String _getEndOfLine(int eol) {
    switch (eol) {
      case EndOfLinePreference.lf:
        return '\n';
      case EndOfLinePreference.crlf:
        return '\r\n';
      case EndOfLinePreference.textDefined:
        return getEOL();
      default:
        throw ArgumentError.value(eol, 'eol', 'Unknown EOL preference');
    }
  }

  /// 1:1: `setEOL(newEOL)`.
  void setEOL(String newEOL) => _pieceTree.setEOL(newEOL);

  // ---------------------------------------------------------------------------
  // applyEdits
  // ---------------------------------------------------------------------------

  /// 1:1: `applyEdits(rawOperations, recordTrimAutoWhitespace, computeUndoEdits)`.
  ApplyEditsResult applyEdits(List<ValidAnnotatedEditOperation> rawOperations,
      bool recordTrimAutoWhitespace, bool computeUndoEdits) {
    bool mightContainRTL = _mightContainRTL;
    bool mightContainUnusualLineTerminators =
        _mightContainUnusualLineTerminators;
    bool mightContainNonBasicASCII = _mightContainNonBasicASCII;
    bool canReduceOperations = true;

    final List<ValidatedEditOperation> operations = <ValidatedEditOperation>[];
    for (int i = 0; i < rawOperations.length; i++) {
      final ValidAnnotatedEditOperation op = rawOperations[i];
      if (canReduceOperations && op.isTracked) {
        canReduceOperations = false;
      }
      final Range validatedRange = op.range;
      String? opText = op.text;
      if (opText != null && opText.isNotEmpty) {
        bool textMightContainNonBasicASCII = true;
        if (!mightContainNonBasicASCII) {
          textMightContainNonBasicASCII = !_isBasicASCIIString(opText);
          mightContainNonBasicASCII = textMightContainNonBasicASCII;
        }
        if (!mightContainRTL && textMightContainNonBasicASCII) {
          mightContainRTL = containsRTL(opText);
        }
        if (!mightContainUnusualLineTerminators &&
            textMightContainNonBasicASCII) {
          mightContainUnusualLineTerminators =
              containsUnusualLineTerminators(opText);
        }
      }

      String validText = '';
      if (opText != null && opText.isNotEmpty) {
        final ({int eolCount, int firstLineLength, int lastLineLength, int eol})
            counted = countEOL(opText);
        final int strEOL = counted.eol;

        final String bufferEOL = getEOL();
        final int expectedStrEOL = bufferEOL == '\r\n'
            ? StringEOL.crlf
            : StringEOL.lf;
        if (strEOL == StringEOL.unknown || strEOL == expectedStrEOL) {
          validText = opText;
        } else {
          validText = opText.replaceAll(RegExp(r'\r\n|\r|\n'), bufferEOL);
        }
      }

      operations.add(ValidatedEditOperation(
        sortIndex: i,
        identifier: op.identifier,
        range: validatedRange,
        rangeOffset:
            getOffsetAt(validatedRange.startLineNumber, validatedRange.startColumn),
        rangeLength: getValueLengthInRange(validatedRange),
        text: validText,
        forceMoveMarkers: op.forceMoveMarkers,
        isAutoWhitespaceEdit: op.isAutoWhitespaceEdit,
        isTracked: op.isTracked,
      ));
    }

    final ({bool mightContainRTL, bool mightContainUnusualLineTerminators,
      bool mightContainNonBasicASCII, List<ValidatedEditOperation> operations,
      bool hasTouchingRanges}) validated =
        _validateOperations(operations, canReduceOperations,
            mightContainRTL, mightContainUnusualLineTerminators,
            mightContainNonBasicASCII);

    _mightContainRTL = validated.mightContainRTL;
    _mightContainUnusualLineTerminators =
        validated.mightContainUnusualLineTerminators;
    _mightContainNonBasicASCII = validated.mightContainNonBasicASCII;
    final List<ValidatedEditOperation> ops = validated.operations;
    final bool hasTouchingRanges = validated.hasTouchingRanges;

    // Delta-encode operations.
    final List<Range> reverseRanges =
        (computeUndoEdits || recordTrimAutoWhitespace)
            ? _getInverseEditRanges(ops)
            : const <Range>[];

    final List<({int lineNumber, String oldContent})>
        newTrimAutoWhitespaceCandidates =
        <({int lineNumber, String oldContent})>[];
    if (recordTrimAutoWhitespace) {
      for (int i = 0; i < ops.length; i++) {
        final ValidatedEditOperation op = ops[i];
        final Range reverseRange = reverseRanges[i];

        if (op.isAutoWhitespaceEdit && op.range.isEmptyRange()) {
          // Record the future line numbers that might become auto-whitespace
          // removal candidates on the next edit.
          for (int lineNumber = reverseRange.startLineNumber;
              lineNumber <= reverseRange.endLineNumber;
              lineNumber++) {
            String currentLineContent = '';
            if (lineNumber == reverseRange.startLineNumber) {
              currentLineContent = getLineContent(op.range.startLineNumber);
              if (firstNonWhitespaceIndex(currentLineContent) != -1) {
                continue;
              }
            }
            newTrimAutoWhitespaceCandidates
                .add((lineNumber: lineNumber, oldContent: currentLineContent));
          }
        }
      }
    }

    List<IValidEditOperation>? reverseOperations;
    if (computeUndoEdits) {
      int reverseRangeDeltaOffset = 0;
      final List<IValidEditOperation> rev = <IValidEditOperation>[];
      for (int i = 0; i < ops.length; i++) {
        final ValidatedEditOperation op = ops[i];
        final Range reverseRange = reverseRanges[i];
        final String bufferText = getValueInRange(op.range);
        final int reverseRangeOffset = op.rangeOffset + reverseRangeDeltaOffset;
        reverseRangeDeltaOffset += (op.text.length - bufferText.length);

        rev.add(_ReverseSingleEditOperation(
          op.identifier,
          reverseRange,
          bufferText,
          TextChange(op.rangeOffset, bufferText, reverseRangeOffset, op.text),
          op.sortIndex,
        ));
      }

      // Can only sort reverse operations when the order is not significant.
      if (!hasTouchingRanges) {
        rev.sort((IValidEditOperation a, IValidEditOperation b) =>
            (a as _ReverseSingleEditOperation)
                .sortIndex
                .compareTo((b as _ReverseSingleEditOperation).sortIndex));
      }
      reverseOperations = rev;
    }

    final List<InternalModelContentChange> contentChanges =
        _doApplyEdits(ops);

    List<int>? trimAutoWhitespaceLineNumbers;
    if (recordTrimAutoWhitespace && newTrimAutoWhitespaceCandidates.isNotEmpty) {
      // Descending line numbers, so removals do not shift later indices.
      newTrimAutoWhitespaceCandidates.sort(
          (({int lineNumber, String oldContent}) a,
                  ({int lineNumber, String oldContent}) b) =>
              b.lineNumber - a.lineNumber);

      trimAutoWhitespaceLineNumbers = <int>[];
      for (int i = 0; i < newTrimAutoWhitespaceCandidates.length; i++) {
        final int lineNumber =
            newTrimAutoWhitespaceCandidates[i].lineNumber;
        if (i > 0 &&
            newTrimAutoWhitespaceCandidates[i - 1].lineNumber == lineNumber) {
          // Do not have the same line number twice.
          continue;
        }

        final String prevContent = newTrimAutoWhitespaceCandidates[i].oldContent;
        final String lineContent = getLineContent(lineNumber);

        if (lineContent.isEmpty ||
            lineContent == prevContent ||
            firstNonWhitespaceIndex(lineContent) != -1) {
          continue;
        }

        trimAutoWhitespaceLineNumbers.add(lineNumber);
      }
    }

    for (final void Function() listener in _changeListeners) {
      listener();
    }

    return ApplyEditsResult(
        reverseOperations, contentChanges, trimAutoWhitespaceLineNumbers);
  }

  /// 1:1: the sort + overlap validation + optional reduction of `applyEdits`.
  ({bool mightContainRTL, bool mightContainUnusualLineTerminators,
    bool mightContainNonBasicASCII, List<ValidatedEditOperation> operations,
    bool hasTouchingRanges}) _validateOperations(
    List<ValidatedEditOperation> operations,
    bool canReduceOperations,
    bool mightContainRTL,
    bool mightContainUnusualLineTerminators,
    bool mightContainNonBasicASCII,
  ) {
    // Sort operations ascending.
    operations.sort(_sortOpsAscending);

    bool hasTouchingRanges = false;
    for (int i = 0, count = operations.length - 1; i < count; i++) {
      final Position rangeEnd = operations[i].range.getEndPosition();
      final Position nextRangeStart = operations[i + 1].range.getStartPosition();

      if (Position.isBeforeOrEqual(nextRangeStart, rangeEnd)) {
        if (Position.isBefore(nextRangeStart, rangeEnd)) {
          // overlapping ranges
          throw StateError('Overlapping ranges are not allowed!');
        }
        hasTouchingRanges = true;
      }
    }

    return (
      mightContainRTL: mightContainRTL,
      mightContainUnusualLineTerminators: mightContainUnusualLineTerminators,
      mightContainNonBasicASCII: mightContainNonBasicASCII,
      operations: canReduceOperations ? _reduceOperations(operations) : operations,
      hasTouchingRanges: hasTouchingRanges,
    );
  }

  /// 1:1: `_sortOpsAscending` — by range start, then by end.
  static int _sortOpsAscending(
      ValidatedEditOperation a, ValidatedEditOperation b) {
    final int cmp = Range.compareRangesUsingEnds(a.range, b.range);
    if (cmp == 0) {
      return a.sortIndex - b.sortIndex;
    }
    return cmp;
  }

  /// 1:1: `_reduceOperations` — collapse huge batches into one edit.
  List<ValidatedEditOperation> _reduceOperations(
      List<ValidatedEditOperation> operations) {
    if (operations.length < 1000) {
      // A thousand edits work fine regardless of their shape.
      return operations;
    }
    return <ValidatedEditOperation>[_toSingleEditOperation(operations)];
  }

  /// 1:1: `_toSingleEditOperation`.
  ValidatedEditOperation _toSingleEditOperation(
      List<ValidatedEditOperation> operations) {
    bool forceMoveMarkers = false;
    final Range firstEditRange = operations[0].range;
    final Range lastEditRange = operations[operations.length - 1].range;
    final Range entireEditRange = Range(
        firstEditRange.startLineNumber,
        firstEditRange.startColumn,
        lastEditRange.endLineNumber,
        lastEditRange.endColumn);
    int lastEndLineNumber = firstEditRange.startLineNumber;
    int lastEndColumn = firstEditRange.startColumn;
    final List<String> result = <String>[];

    for (final ValidatedEditOperation operation in operations) {
      final Range range = operation.range;
      forceMoveMarkers = forceMoveMarkers || operation.forceMoveMarkers;

      // (1) push old text
      result.add(getValueInRange(Range(lastEndLineNumber, lastEndColumn,
          range.startLineNumber, range.startColumn)));

      // (2) push new text
      if (operation.text.isNotEmpty) {
        result.add(operation.text);
      }

      lastEndLineNumber = range.endLineNumber;
      lastEndColumn = range.endColumn;
    }

    final String text = result.join();

    return ValidatedEditOperation(
      sortIndex: 0,
      identifier: operations[0].identifier,
      range: entireEditRange,
      rangeOffset: getOffsetAt(
          entireEditRange.startLineNumber, entireEditRange.startColumn),
      rangeLength: getValueLengthInRange(entireEditRange),
      text: text,
      forceMoveMarkers: forceMoveMarkers,
      isAutoWhitespaceEdit: operations[0].isAutoWhitespaceEdit,
      isTracked: operations[0].isTracked,
    );
  }

  /// 1:1: `_getInverseEditRanges`.
  ///
  /// Ported line-for-line from upstream `pieceTreeTextBuffer.ts`
  /// (`prevOpEndLineNumber`/`prevOpEndColumn` accumulation + `op.eolCount` /
  /// `firstLineLength` / `lastLineLength`). A non-insert operation inverts to
  /// an **empty** range at the operation's start (upstream returns
  /// `(start, start)` when `op.text.length === 0`), which matters for undo
  /// re-application.
  static List<Range> _getInverseEditRanges(
      List<ValidatedEditOperation> operations) {
    final List<Range> result = <Range>[];

    int prevOpEndLineNumber = 0;
    int prevOpEndColumn = 0;
    ValidatedEditOperation? prevOp;
    for (final ValidatedEditOperation op in operations) {
      final Range opRange = op.range;
      final int startLineNumber;
      final int startColumn;

      if (prevOp != null) {
        final int prevEndLine = prevOp.range.endLineNumber;
        final int prevEndColumn = prevOp.range.endColumn;
        if (prevEndLine == opRange.startLineNumber) {
          startLineNumber = prevOpEndLineNumber;
          startColumn = prevOpEndColumn + (opRange.startColumn - prevEndColumn);
        } else {
          startLineNumber =
              prevOpEndLineNumber + (opRange.startLineNumber - prevEndLine);
          startColumn = opRange.startColumn;
        }
      } else {
        startLineNumber = opRange.startLineNumber;
        startColumn = opRange.startColumn;
      }

      final Range resultRange;
      if (op.text.isNotEmpty) {
        // The operation inserts something.
        final ({int eolCount, int firstLineLength, int lastLineLength, int eol})
            counted = countEOL(op.text);
        final int lineCount = counted.eolCount + 1;
        if (lineCount == 1) {
          // Single-line insert.
          resultRange = Range(
            startLineNumber,
            startColumn,
            startLineNumber,
            startColumn + counted.firstLineLength,
          );
        } else {
          // Multi-line insert.
          resultRange = Range(
            startLineNumber,
            startColumn,
            startLineNumber + lineCount - 1,
            counted.lastLineLength + 1,
          );
        }
      } else {
        // Nothing inserted: upstream returns an empty range.
        resultRange = Range(
          startLineNumber,
          startColumn,
          startLineNumber,
          startColumn,
        );
      }

      prevOpEndLineNumber = resultRange.endLineNumber;
      prevOpEndColumn = resultRange.endColumn;
      result.add(resultRange);
      prevOp = op;
    }

    return result;
  }

  /// 1:1: `_doApplyEdits`.
  List<InternalModelContentChange> _doApplyEdits(
      List<ValidatedEditOperation> operations) {
    final List<ValidatedEditOperation> reversed =
        List<ValidatedEditOperation>.of(operations)..sort(_sortOpsDescending);

    final List<InternalModelContentChange> contentChanges =
        <InternalModelContentChange>[];

    for (final ValidatedEditOperation op in reversed) {
      final int start = op.rangeOffset;
      final int length = op.rangeLength;
      final String text = op.text;

      // A zero-length edit that inserts nothing is a no-op and must not appear
      // as a content change (nor fire an event).
      if (length == 0 && text.isEmpty) continue;

      if (start > _pieceTree.getLength()) {
        // Out-of-range edits are clamped by the caller; treat as append.
        _pieceTree.insert(_pieceTree.getLength(), text);
        continue;
      }

      if (length > 0) {
        _pieceTree.delete(start, length);
      }
      if (text.isNotEmpty) {
        _pieceTree.insert(start, text);
      }

      contentChanges.add(InternalModelContentChange(
        range: op.range,
        rangeOffset: start,
        rangeLength: length,
        text: text,
      ));
    }

    return contentChanges;
  }

  /// 1:1: `_sortOpsDescending`.
  static int _sortOpsDescending(
      ValidatedEditOperation a, ValidatedEditOperation b) {
    final int cmp = Range.compareRangesUsingEnds(a.range, b.range);
    if (cmp == 0) {
      return b.sortIndex - a.sortIndex;
    }
    return cmp > 0 ? -1 : 1;
  }

  /// 1:1: `_isBasicASCII` for a whole string.
  static bool _isBasicASCIIString(String text) {
    for (int i = 0; i < text.length; i++) {
      final int code = text.codeUnitAt(i);
      if (code < 0 || code > 127) return false;
    }
    return true;
  }
}
