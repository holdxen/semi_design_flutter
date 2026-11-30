// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.ts
// (629 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the `ITextBuffer` interface lives in model.ts; model.dart
// carries it as erased types, so a narrow local [ITextBuffer] marker is
// declared here. `IValidatedEditOperation` / `IReverseSingleEditOperation` /
// `IInternalModelContentChange` become local classes. `op._isTracked` is read
// through model.dart's public `isTracked` getter. `Emitter<void>` +
// `Disposable._register` -> `Disposable.register`. String regexes become
// `RegExp`. TS `_register` maps to the ported `register` method name.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/strings.dart' as strings
    show
        containsRTL,
        containsUnusualLineTerminators,
        firstNonWhitespaceIndex,
        isBasicASCII,
        isHighSurrogate,
        lastNonWhitespaceIndex;
import '../../core/misc/eol_counter.dart' show countEOL, StringEOL;
import '../../core/position.dart' show Position;
import '../../core/range.dart' show Range;
import '../../core/text_change.dart' show TextChange;
import '../../model.dart'
    show
        ApplyEditsResult,
        EndOfLinePreference,
        FindMatch,
        SearchData,
        ValidAnnotatedEditOperation;
import '../pieceTreeTextBuffer/piece_tree_base.dart'
    show ITextSnapshot, PieceTreeBase, StringBuffer;

/// 1:1: narrow local `ITextBuffer` marker (model.ts owns the full interface).
abstract class ITextBuffer implements IDisposable {}

/// 1:1: `export interface IValidatedEditOperation`.
class IValidatedEditOperation {
  int sortIndex;
  Object? identifier; // 1:1: `ISingleEditOperationIdentifier | null`
  Range range;
  int rangeOffset;
  int rangeLength;
  String text;
  int eolCount;
  int firstLineLength;
  int lastLineLength;
  bool forceMoveMarkers;
  bool isAutoWhitespaceEdit;
  IValidatedEditOperation({
    required this.sortIndex,
    required this.identifier,
    required this.range,
    required this.rangeOffset,
    required this.rangeLength,
    required this.text,
    required this.eolCount,
    required this.firstLineLength,
    required this.lastLineLength,
    required this.forceMoveMarkers,
    required this.isAutoWhitespaceEdit,
  });
}

/// 1:1: `interface IReverseSingleEditOperation extends IValidEditOperation`.
class IReverseSingleEditOperation {
  final int sortIndex;
  final Object? identifier;
  final Range range;
  final String text;
  final TextChange textChange;
  IReverseSingleEditOperation({
    required this.sortIndex,
    required this.identifier,
    required this.range,
    required this.text,
    required this.textChange,
  });
}

/// 1:1: `interface IInternalModelContentChange` (from model.ts, local carrier).
class IInternalModelContentChange {
  final Range range;
  final int rangeLength;
  final String text;
  final int rangeOffset;
  final bool forceMoveMarkers;
  IInternalModelContentChange({
    required this.range,
    required this.rangeLength,
    required this.text,
    required this.rangeOffset,
    required this.forceMoveMarkers,
  });
}

/// 1:1: `export class PieceTreeTextBuffer extends Disposable implements ITextBuffer`.
class PieceTreeTextBuffer extends Disposable implements ITextBuffer {
  final PieceTreeBase _pieceTree;
  final String _BOM;
  bool _mightContainRTL;
  bool _mightContainUnusualLineTerminators;
  bool _mightContainNonBasicASCII;

  final Emitter<void> _onDidChangeContent = Emitter<void>();

  PieceTreeTextBuffer(
      List<StringBuffer> chunks,
      String BOM,
      String eol,
      bool containsRTL,
      bool containsUnusualLineTerminators,
      bool isBasicASCII,
      bool eolNormalized)  : _BOM = BOM,
        _mightContainRTL = containsRTL,
        _mightContainUnusualLineTerminators = containsUnusualLineTerminators,
        _mightContainNonBasicASCII = !isBasicASCII,
        _pieceTree = PieceTreeBase(chunks, eol, eolNormalized) {
    register(_onDidChangeContent);
  }

  /// 1:1: `get onDidChangeContent(): Event<void>`.
  Object Function(void Function() callback) get onDidChangeContent =>
      (void Function() callback) {
        return _onDidChangeContent.event((_) => callback());
      };

  // #region TextBuffer
  bool equals(Object other) {
    if (other is! PieceTreeTextBuffer) {
      return false;
    }
    if (_BOM != other._BOM) {
      return false;
    }
    if (getEOL() != other.getEOL()) {
      return false;
    }
    return _pieceTree.equal(other._pieceTree);
  }

  bool mightContainRTL() {
    return _mightContainRTL;
  }

  bool mightContainUnusualLineTerminators() {
    return _mightContainUnusualLineTerminators;
  }

  void resetMightContainUnusualLineTerminators() {
    _mightContainUnusualLineTerminators = false;
  }

  bool mightContainNonBasicASCII() {
    return _mightContainNonBasicASCII;
  }

  String getBOM() {
    return _BOM;
  }

  String getEOL() {
    return _pieceTree.getEOL();
  }

  ITextSnapshot createSnapshot(bool preserveBOM) {
    return _pieceTree.createSnapshot(preserveBOM ? _BOM : '');
  }

  int getOffsetAt(int lineNumber, int column) {
    return _pieceTree.getOffsetAt(lineNumber, column);
  }

  Position getPositionAt(int offset) {
    return _pieceTree.getPositionAt(offset);
  }

  Range getRangeAt(int start, int length) {
    final int end = start + length;
    final Position startPosition = getPositionAt(start);
    final Position endPosition = getPositionAt(end);
    return Range(startPosition.lineNumber, startPosition.column,
        endPosition.lineNumber, endPosition.column);
  }

  String getValueInRange(Range range, [int eol = EndOfLinePreference.TextDefined]) {
    if (range.isEmpty()) {
      return '';
    }

    final String lineEnding = _getEndOfLine(eol);
    return _pieceTree.getValueInRange(range, lineEnding);
  }

  int getValueLengthInRange(Range range,
      [int eol = EndOfLinePreference.TextDefined]) {
    if (range.isEmpty()) {
      return 0;
    }

    if (range.startLineNumber == range.endLineNumber) {
      return (range.endColumn - range.startColumn);
    }

    final int startOffset =
        getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset = getOffsetAt(range.endLineNumber, range.endColumn);

    // offsets use the text EOL, so we need to compensate for length differences
    // if the requested EOL doesn't match the text EOL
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

  int getCharacterCountInRange(Range range,
      [int eol = EndOfLinePreference.TextDefined]) {
    if (_mightContainNonBasicASCII) {
      // we must count by iterating

      int result = 0;

      final int fromLineNumber = range.startLineNumber;
      final int toLineNumber = range.endLineNumber;
      for (int lineNumber = fromLineNumber;
          lineNumber <= toLineNumber;
          lineNumber++) {
        final String lineContent = getLineContent(lineNumber);
        final int fromOffset =
            (lineNumber == fromLineNumber ? range.startColumn - 1 : 0);
        final int toOffset = (lineNumber == toLineNumber
            ? range.endColumn - 1
            : lineContent.length);

        for (int offset = fromOffset; offset < toOffset; offset++) {
          if (strings.isHighSurrogate(lineContent.codeUnitAt(offset))) {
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

  String getNearestChunk(int offset) {
    return _pieceTree.getNearestChunk(offset);
  }

  int getLength() {
    return _pieceTree.getLength();
  }

  int getLineCount() {
    return _pieceTree.getLineCount();
  }

  List<String> getLinesContent() {
    return _pieceTree.getLinesContent();
  }

  String getLineContent(int lineNumber) {
    return _pieceTree.getLineContent(lineNumber);
  }

  int getLineCharCode(int lineNumber, int index) {
    return _pieceTree.getLineCharCode(lineNumber, index);
  }

  int getCharCode(int offset) {
    return _pieceTree.getCharCode(offset);
  }

  int getLineLength(int lineNumber) {
    return _pieceTree.getLineLength(lineNumber);
  }

  int getLineMinColumn(int lineNumber) {
    return 1;
  }

  int getLineMaxColumn(int lineNumber) {
    return getLineLength(lineNumber) + 1;
  }

  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final int result = strings.firstNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) {
      return 0;
    }
    return result + 1;
  }

  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final int result = strings.lastNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) {
      return 0;
    }
    return result + 2;
  }

  String _getEndOfLine(int eol) {
    switch (eol) {
      case EndOfLinePreference.LF:
        return '\n';
      case EndOfLinePreference.CRLF:
        return '\r\n';
      case EndOfLinePreference.TextDefined:
        return getEOL();
      default:
        throw StateError('Unknown EOL preference');
    }
  }

  void setEOL(String newEOL) {
    _pieceTree.setEOL(newEOL);
  }

  ApplyEditsResult applyEdits(
      List<ValidAnnotatedEditOperation> rawOperations,
      bool recordTrimAutoWhitespace,
      bool computeUndoEdits) {
    bool mightContainRTL = _mightContainRTL;
    bool mightContainUnusualLineTerminators = _mightContainUnusualLineTerminators;
    bool mightContainNonBasicASCII = _mightContainNonBasicASCII;
    bool canReduceOperations = true;

    List<IValidatedEditOperation> operations = <IValidatedEditOperation>[];
    final List<IValidatedEditOperation?> opsSlot =
        List<IValidatedEditOperation?>.filled(rawOperations.length, null);
    for (int i = 0; i < rawOperations.length; i++) {
      final ValidAnnotatedEditOperation op = rawOperations[i];
      if (canReduceOperations && op.isTracked) {
        canReduceOperations = false;
      }
      final Range validatedRange = op.range;
      if (op.text != null && op.text!.isNotEmpty) {
        bool textMightContainNonBasicASCII = true;
        if (!mightContainNonBasicASCII) {
          textMightContainNonBasicASCII = !strings.isBasicASCII(op.text!);
          mightContainNonBasicASCII = textMightContainNonBasicASCII;
        }
        if (!mightContainRTL && textMightContainNonBasicASCII) {
          // check if the new inserted text contains RTL
          mightContainRTL = strings.containsRTL(op.text!);
        }
        if (!mightContainUnusualLineTerminators && textMightContainNonBasicASCII) {
          // check if the new inserted text contains unusual line terminators
          mightContainUnusualLineTerminators =
              strings.containsUnusualLineTerminators(op.text!);
        }
      }

      String validText = '';
      int eolCount = 0;
      int firstLineLength = 0;
      int lastLineLength = 0;
      if (op.text != null && op.text!.isNotEmpty) {
        int strEOL;
        final (int e, int fl, int ll, int se) = countEOL(op.text!);
        eolCount = e;
        firstLineLength = fl;
        lastLineLength = ll;
        strEOL = se;

        final String bufferEOL = getEOL();
        final int expectedStrEOL =
            (bufferEOL == '\r\n' ? StringEOL.CRLF : StringEOL.LF);
        if (strEOL == StringEOL.Unknown || strEOL == expectedStrEOL) {
          validText = op.text!;
        } else {
          validText = op.text!.replaceAll(RegExp(r'\r\n|\r|\n'), bufferEOL);
        }
      }

      opsSlot[i] = IValidatedEditOperation(
        sortIndex: i,
        identifier: op.identifier,
        range: validatedRange,
        rangeOffset: getOffsetAt(
            validatedRange.startLineNumber, validatedRange.startColumn),
        rangeLength: getValueLengthInRange(validatedRange),
        text: validText,
        eolCount: eolCount,
        firstLineLength: firstLineLength,
        lastLineLength: lastLineLength,
        forceMoveMarkers: op.forceMoveMarkers,
        isAutoWhitespaceEdit: op.isAutoWhitespaceEdit,
      );
    }
    operations = opsSlot.cast<IValidatedEditOperation>();

    // Sort operations ascending
    operations.sort(_sortOpsAscending);

    bool hasTouchingRanges = false;
    for (int i = 0, count = operations.length - 1; i < count; i++) {
      final Position rangeEnd = operations[i].range.getEndPosition();
      final Position nextRangeStart = operations[i + 1].range.getStartPosition();

      if (nextRangeStart.isBeforeOrEqual(rangeEnd)) {
        if (nextRangeStart.isBefore(rangeEnd)) {
          // overlapping ranges
          throw StateError('Overlapping ranges are not allowed!');
        }
        hasTouchingRanges = true;
      }
    }

    if (canReduceOperations) {
      operations = _reduceOperations(operations);
    }

    // Delta encode operations
    final List<Range> reverseRanges =
        (computeUndoEdits || recordTrimAutoWhitespace)
            ? getInverseEditRanges(operations)
            : <Range>[];
    final List<Map<String, Object>> newTrimAutoWhitespaceCandidates =
        <Map<String, Object>>[];
    if (recordTrimAutoWhitespace) {
      for (int i = 0; i < operations.length; i++) {
        final IValidatedEditOperation op = operations[i];
        final Range reverseRange = reverseRanges[i];

        if (op.isAutoWhitespaceEdit && op.range.isEmpty()) {
          // Record already the future line numbers that might be auto
          // whitespace removal candidates on next edit
          for (int lineNumber = reverseRange.startLineNumber;
              lineNumber <= reverseRange.endLineNumber;
              lineNumber++) {
            String currentLineContent = '';
            if (lineNumber == reverseRange.startLineNumber) {
              currentLineContent = getLineContent(op.range.startLineNumber);
              if (strings.firstNonWhitespaceIndex(currentLineContent) != -1) {
                continue;
              }
            }
            newTrimAutoWhitespaceCandidates
                .add(<String, Object>{'lineNumber': lineNumber, 'oldContent': currentLineContent});
          }
        }
      }
    }

    List<IReverseSingleEditOperation>? reverseOperations;
    if (computeUndoEdits) {
      int reverseRangeDeltaOffset = 0;
      reverseOperations = <IReverseSingleEditOperation>[];
      final List<IReverseSingleEditOperation?> revSlot = List<
          IReverseSingleEditOperation?>.filled(operations.length, null);
      for (int i = 0; i < operations.length; i++) {
        final IValidatedEditOperation op = operations[i];
        final Range reverseRange = reverseRanges[i];
        final String bufferText = getValueInRange(op.range);
        final int reverseRangeOffset = op.rangeOffset + reverseRangeDeltaOffset;
        reverseRangeDeltaOffset += (op.text.length - bufferText.length);

        revSlot[i] = IReverseSingleEditOperation(
          sortIndex: op.sortIndex,
          identifier: op.identifier,
          range: reverseRange,
          text: bufferText,
          textChange:
              TextChange(op.rangeOffset, bufferText, reverseRangeOffset, op.text),
        );
      }
      reverseOperations = revSlot.cast<IReverseSingleEditOperation>();

      // Can only sort reverse operations when the order is not significant
      if (!hasTouchingRanges) {
        reverseOperations.sort((a, b) => a.sortIndex - b.sortIndex);
      }
    }

    _mightContainRTL = mightContainRTL;
    _mightContainUnusualLineTerminators = mightContainUnusualLineTerminators;
    _mightContainNonBasicASCII = mightContainNonBasicASCII;

    final List<IInternalModelContentChange> contentChanges =
        _doApplyEdits(operations);

    List<int>? trimAutoWhitespaceLineNumbers;
    if (recordTrimAutoWhitespace && newTrimAutoWhitespaceCandidates.isNotEmpty) {
      // sort line numbers auto whitespace removal candidates for next edit descending
      newTrimAutoWhitespaceCandidates
          .sort((a, b) => (b['lineNumber'] as int) - (a['lineNumber'] as int));

      trimAutoWhitespaceLineNumbers = <int>[];
      for (int i = 0, len = newTrimAutoWhitespaceCandidates.length; i < len; i++) {
        final int lineNumber = newTrimAutoWhitespaceCandidates[i]['lineNumber'] as int;
        if (i > 0 &&
            newTrimAutoWhitespaceCandidates[i - 1]['lineNumber'] == lineNumber) {
          // Do not have the same line number twice
          continue;
        }

        final String prevContent =
            newTrimAutoWhitespaceCandidates[i]['oldContent'] as String;
        final String lineContent = getLineContent(lineNumber);

        if (lineContent.isEmpty ||
            lineContent == prevContent ||
            strings.firstNonWhitespaceIndex(lineContent) != -1) {
          continue;
        }

        trimAutoWhitespaceLineNumbers.add(lineNumber);
      }
    }

    _onDidChangeContent.fire(null);

    return ApplyEditsResult(
        reverseOperations, contentChanges, trimAutoWhitespaceLineNumbers);
  }

  /// Transform operations such that they represent the same logic edit,
  /// but that they also do not cause OOM crashes.
  List<IValidatedEditOperation> _reduceOperations(
      List<IValidatedEditOperation> operations) {
    if (operations.length < 1000) {
      // We know from empirical testing that a thousand edits work fine regardless of their shape.
      return operations;
    }

    // At one point, due to how events are emitted and how each operation is handled,
    // some operations can trigger a high amount of temporary string allocations,
    // that will immediately get edited again.
    // e.g. a formatter inserting ridiculous ammounts of \n on a model with a single line
    // Therefore, the strategy is to collapse all the operations into a huge single edit operation
    return <IValidatedEditOperation>[_toSingleEditOperation(operations)];
  }

  IValidatedEditOperation _toSingleEditOperation(
      List<IValidatedEditOperation> operations) {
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

    for (int i = 0, len = operations.length; i < len; i++) {
      final IValidatedEditOperation operation = operations[i];
      final Range range = operation.range;

      forceMoveMarkers = forceMoveMarkers || operation.forceMoveMarkers;

      // (1) -- Push old text
      result.add(getValueInRange(Range(lastEndLineNumber, lastEndColumn,
          range.startLineNumber, range.startColumn)));

      // (2) -- Push new text
      if (operation.text.length > 0) {
        result.add(operation.text);
      }

      lastEndLineNumber = range.endLineNumber;
      lastEndColumn = range.endColumn;
    }

    final String text = result.join('');
    final (int eolCount, int firstLineLength, int lastLineLength, int _) =
        countEOL(text);

    return IValidatedEditOperation(
      sortIndex: 0,
      identifier: operations[0].identifier,
      range: entireEditRange,
      rangeOffset: getOffsetAt(
          entireEditRange.startLineNumber, entireEditRange.startColumn),
      rangeLength: getValueLengthInRange(entireEditRange,
          EndOfLinePreference.TextDefined),
      text: text,
      eolCount: eolCount,
      firstLineLength: firstLineLength,
      lastLineLength: lastLineLength,
      forceMoveMarkers: forceMoveMarkers,
      isAutoWhitespaceEdit: false,
    );
  }

  List<IInternalModelContentChange> _doApplyEdits(
      List<IValidatedEditOperation> operations) {
    operations.sort(_sortOpsDescending);

    final List<IInternalModelContentChange> contentChanges =
        <IInternalModelContentChange>[];

    // operations are from bottom to top
    for (int i = 0; i < operations.length; i++) {
      final IValidatedEditOperation op = operations[i];

      final int startLineNumber = op.range.startLineNumber;
      final int startColumn = op.range.startColumn;
      final int endLineNumber = op.range.endLineNumber;
      final int endColumn = op.range.endColumn;

      if (startLineNumber == endLineNumber &&
          startColumn == endColumn &&
          op.text.isEmpty) {
        // no-op
        continue;
      }

      if (op.text.isNotEmpty) {
        // replacement
        _pieceTree.delete(op.rangeOffset, op.rangeLength);
        _pieceTree.insert(op.rangeOffset, op.text, true);
      } else {
        // deletion
        _pieceTree.delete(op.rangeOffset, op.rangeLength);
      }

      final Range contentChangeRange =
          Range(startLineNumber, startColumn, endLineNumber, endColumn);
      contentChanges.add(IInternalModelContentChange(
        range: contentChangeRange,
        rangeLength: op.rangeLength,
        text: op.text,
        rangeOffset: op.rangeOffset,
        forceMoveMarkers: op.forceMoveMarkers,
      ));
    }
    return contentChanges;
  }

  List<FindMatch> findMatchesLineByLine(
      Range searchRange, SearchData searchData, bool captureMatches, int limitResultCount) {
    return _pieceTree.findMatchesLineByLine(
        searchRange, searchData, captureMatches, limitResultCount);
  }

  // #endregion

  // #region helper
  // testing purpose.
  PieceTreeBase getPieceTree() {
    return _pieceTree;
  }

  // 1:1: `public static _getInverseEditRange` — public in TS, so public here.
  static Range getInverseEditRange(Range range, String text) {
    final int startLineNumber = range.startLineNumber;
    final int startColumn = range.startColumn;
    final (int eolCount, int firstLineLength, int lastLineLength, int _) =
        countEOL(text);
    Range resultRange;

    if (text.length > 0) {
      // the operation inserts something
      final int lineCount = eolCount + 1;

      if (lineCount == 1) {
        // single line insert
        resultRange = Range(startLineNumber, startColumn, startLineNumber,
            startColumn + firstLineLength);
      } else {
        // multi line insert
        resultRange = Range(startLineNumber, startColumn,
            startLineNumber + lineCount - 1, lastLineLength + 1);
      }
    } else {
      // There is nothing to insert
      resultRange = Range(startLineNumber, startColumn, startLineNumber, startColumn);
    }

    return resultRange;
  }

  /// Assumes `operations` are validated and sorted ascending
  // 1:1: `public static _getInverseEditRanges` — public in TS.
  static List<Range> getInverseEditRanges(
      List<IValidatedEditOperation> operations) {
    final List<Range> result = <Range>[];

    int prevOpEndLineNumber = 0;
    int prevOpEndColumn = 0;
    IValidatedEditOperation? prevOp;
    for (int i = 0, len = operations.length; i < len; i++) {
      final IValidatedEditOperation op = operations[i];

      int startLineNumber;
      int startColumn;

      if (prevOp != null) {
        if (prevOp.range.endLineNumber == op.range.startLineNumber) {
          startLineNumber = prevOpEndLineNumber;
          startColumn =
              prevOpEndColumn + (op.range.startColumn - prevOp.range.endColumn);
        } else {
          startLineNumber = prevOpEndLineNumber +
              (op.range.startLineNumber - prevOp.range.endLineNumber);
          startColumn = op.range.startColumn;
        }
      } else {
        startLineNumber = op.range.startLineNumber;
        startColumn = op.range.startColumn;
      }

      Range resultRange;

      if (op.text.length > 0) {
        // the operation inserts something
        final int lineCount = op.eolCount + 1;

        if (lineCount == 1) {
          // single line insert
          resultRange = Range(startLineNumber, startColumn, startLineNumber,
              startColumn + op.firstLineLength);
        } else {
          // multi line insert
          resultRange = Range(startLineNumber, startColumn,
              startLineNumber + lineCount - 1, op.lastLineLength + 1);
        }
      } else {
        // There is nothing to insert
        resultRange = Range(startLineNumber, startColumn, startLineNumber, startColumn);
      }

      prevOpEndLineNumber = resultRange.endLineNumber;
      prevOpEndColumn = resultRange.endColumn;

      result.add(resultRange);
      prevOp = op;
    }

    return result;
  }

  static int _sortOpsAscending(
      IValidatedEditOperation a, IValidatedEditOperation b) {
    final int r = Range.compareRangesUsingEnds(a.range, b.range);
    if (r == 0) {
      return a.sortIndex - b.sortIndex;
    }
    return r;
  }

  static int _sortOpsDescending(
      IValidatedEditOperation a, IValidatedEditOperation b) {
    final int r = Range.compareRangesUsingEnds(a.range, b.range);
    if (r == 0) {
      return b.sortIndex - a.sortIndex;
    }
    return -r;
  }
  // #endregion
}
