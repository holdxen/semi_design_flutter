// Port of VSCode
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/beforeEditPositionMapper.ts`
// (`TextEditInfo`, `BeforeEditPositionMapper`).
//
// 1:1 with these Dart differences (documented per member):
//  * upstream stores state in mutable private fields (`nextEditIdx`,
//    `deltaOldToNewLineCount`, …) and `TextEditInfoCache`'s `public readonly`
//    objects; here the fields are private and exposed through getters
//    ([TextEditInfoCache.offsetObj] etc.).
//  * `Length | null` becomes [Length?].
//  * `TextEditInfo.fromModelContentChanges(changes)` takes the pair
//    `(Range, String)` per change instead of the `IModelContentChange` DTO
//    (this port has no mirror-text-model DTO); the mapping is 1:1 —
//    `positionToLength(range.getStartPosition())`,
//    `positionToLength(range.getEndPosition())`, `lengthOfString(text)`, then
//    `reverse()`.
//  * `toString()` keeps the upstream string form so tests can assert it.
import '../diff/text_text_length.dart';
import 'length.dart';
import 'range.dart';

/// 1:1: `export class TextEditInfo`.
class TextEditInfo {
  /// 1:1: `TextEditInfo.fromModelContentChanges(changes)` — the changes must be
  /// sorted in ascending order; the result is reversed.
  static List<TextEditInfo> fromModelContentChanges(
      List<(Range, String)> changes) {
    final List<TextEditInfo> edits = <TextEditInfo>[
      for (final (Range, String) change in changes)
        TextEditInfo(
          positionToLength(change.$1.getStartPosition()),
          positionToLength(change.$1.getEndPosition()),
          lengthOfString(change.$2),
        ),
    ];
    return edits.reversed.toList();
  }

  const TextEditInfo(this.startOffset, this.endOffset, this.newLength);

  final Length startOffset;
  final Length endOffset;
  final Length newLength;

  @override
  String toString() =>
      '[${lengthToObj(startOffset)}...${lengthToObj(endOffset)}) -> '
      '${lengthToObj(newLength)}';
}

/// 1:1: `export class BeforeEditPositionMapper`.
class BeforeEditPositionMapper {
  int _nextEditIdx = 0;
  int _deltaOldToNewLineCount = 0;
  int _deltaOldToNewColumnCount = 0;
  int _deltaLineIdxInOld = -1;
  final List<TextEditInfoCache> _edits;

  /// [edits] must be sorted by offset in ascending order.
  BeforeEditPositionMapper(List<TextEditInfo> edits)
      : _edits = <TextEditInfoCache>[
          for (final TextEditInfo edit in edits) TextEditInfoCache.from(edit),
        ];

  /// [offset] must be equal to or greater than the last offset this method has
  /// been called with.
  Length getOffsetBeforeChange(Length offset) {
    _adjustNextEdit(offset);
    return _translateCurToOld(offset);
  }

  /// [offset] must be equal to or greater than the last offset this method has
  /// been called with.
  /// Returns null if there is no edit anymore.
  Length? getDistanceToNextChange(Length offset) {
    _adjustNextEdit(offset);

    final TextEditInfoCache? nextEdit =
        _nextEditIdx < _edits.length ? _edits[_nextEditIdx] : null;
    final Length? nextChangeOffset =
        nextEdit != null ? _translateOldToCur(nextEdit.offsetObj) : null;
    if (nextChangeOffset == null) {
      return null;
    }

    return lengthDiffNonNegative(offset, nextChangeOffset);
  }

  Length _translateOldToCur(TextLength oldOffsetObj) {
    if (oldOffsetObj.lineCount == _deltaLineIdxInOld) {
      return toLength(
          oldOffsetObj.lineCount + _deltaOldToNewLineCount,
          oldOffsetObj.columnCount + _deltaOldToNewColumnCount);
    } else {
      return toLength(oldOffsetObj.lineCount + _deltaOldToNewLineCount,
          oldOffsetObj.columnCount);
    }
  }

  Length _translateCurToOld(Length newOffset) {
    final TextLength offsetObj = lengthToObj(newOffset);
    if (offsetObj.lineCount - _deltaOldToNewLineCount == _deltaLineIdxInOld) {
      return toLength(offsetObj.lineCount - _deltaOldToNewLineCount,
          offsetObj.columnCount - _deltaOldToNewColumnCount);
    } else {
      return toLength(
          offsetObj.lineCount - _deltaOldToNewLineCount, offsetObj.columnCount);
    }
  }

  void _adjustNextEdit(Length offset) {
    while (_nextEditIdx < _edits.length) {
      final TextEditInfoCache nextEdit = _edits[_nextEditIdx];

      // After applying the edit, what is its end offset (considering all
      // previous edits)?
      final Length nextEditEndOffsetInCur =
          _translateOldToCur(nextEdit.endOffsetAfterObj);

      if (lengthLessThanEqual(nextEditEndOffsetInCur, offset)) {
        // We are after the edit, skip it
        _nextEditIdx++;

        final TextLength nextEditEndOffsetInCurObj =
            lengthToObj(nextEditEndOffsetInCur);

        // Before applying the edit, what is its end offset (considering all
        // previous edits)?
        final TextLength nextEditEndOffsetBeforeInCurObj =
            lengthToObj(_translateOldToCur(nextEdit.endOffsetBeforeObj));

        final int lineDelta = nextEditEndOffsetInCurObj.lineCount -
            nextEditEndOffsetBeforeInCurObj.lineCount;
        _deltaOldToNewLineCount += lineDelta;

        final int previousColumnDelta =
            _deltaLineIdxInOld == nextEdit.endOffsetBeforeObj.lineCount
                ? _deltaOldToNewColumnCount
                : 0;
        final int columnDelta = nextEditEndOffsetInCurObj.columnCount -
            nextEditEndOffsetBeforeInCurObj.columnCount;
        _deltaOldToNewColumnCount = previousColumnDelta + columnDelta;
        _deltaLineIdxInOld = nextEdit.endOffsetBeforeObj.lineCount;
      } else {
        // We are in or before the edit.
        break;
      }
    }
  }
}

/// 1:1: `class TextEditInfoCache`.
class TextEditInfoCache {
  /// 1:1: `TextEditInfoCache.from(edit)`.
  factory TextEditInfoCache.from(TextEditInfo edit) => TextEditInfoCache(
      edit.startOffset, edit.endOffset, edit.newLength);

  TextEditInfoCache(Length startOffset, Length endOffset, Length textLength)
      : endOffsetBeforeObj = lengthToObj(endOffset),
        endOffsetAfterObj = lengthToObj(lengthAdd(startOffset, textLength)),
        offsetObj = lengthToObj(startOffset);

  final TextLength endOffsetBeforeObj;
  final TextLength endOffsetAfterObj;
  final TextLength offsetObj;
}
