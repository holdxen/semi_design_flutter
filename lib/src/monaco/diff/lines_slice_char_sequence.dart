// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/linesSliceCharSequence.ts`.
import 'diff_support.dart';
import 'offset_range.dart';
import 'diff_algorithm.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// 一段行切片按「字符（含换行）」展开的序列，支持词/子词边界扩展。
class LinesSliceCharSequence implements IDiffSequence {
  LinesSliceCharSequence(this.lines, this.range, this.considerWhitespaceChanges) {
    _firstElementOffsetByLineIdx.add(0);
    for (int lineNumber = range.startLineNumber;
        lineNumber <= range.endLineNumber;
        lineNumber++) {
      String line = lines[lineNumber - 1];
      int lineStartOffset = 0;
      if (lineNumber == range.startLineNumber && range.startColumn > 1) {
        lineStartOffset = range.startColumn - 1;
        line = line.substring(lineStartOffset);
      }
      _lineStartOffsets.add(lineStartOffset);

      int trimmedWsLength = 0;
      if (!considerWhitespaceChanges) {
        final String trimmedStartLine = line.trimLeft();
        trimmedWsLength = line.length - trimmedStartLine.length;
        line = trimmedStartLine.trimRight();
      }
      _trimmedWsLengthsByLineIdx.add(trimmedWsLength);

      final int lineLength = lineNumber == range.endLineNumber
          ? _minInt(range.endColumn - 1 - lineStartOffset - trimmedWsLength,
              line.length)
          : line.length;
      for (int i = 0; i < lineLength; i++) {
        _elements.add(line.codeUnitAt(i));
      }

      if (lineNumber < range.endLineNumber) {
        _elements.add(0x0A);
        _firstElementOffsetByLineIdx.add(_elements.length);
      }
    }
  }

  final List<String> lines;
  final Range range;
  final bool considerWhitespaceChanges;

  final List<int> _elements = <int>[];
  final List<int> _firstElementOffsetByLineIdx = <int>[];
  final List<int> _lineStartOffsets = <int>[];
  final List<int> _trimmedWsLengthsByLineIdx = <int>[];

  String get text => getText(OffsetRange(0, length));

  String getText(OffsetRange range) =>
      range.map((int e) => String.fromCharCode(_elements[e])).join();

  @override
  int getElement(int offset) => _elements[offset];

  @override
  int get length => _elements.length;

  @override
  int? getBoundaryScore(int length) {
    final _CharBoundaryCategory prevCategory =
        _getCategory(length > 0 ? _elements[length - 1] : -1);
    final _CharBoundaryCategory nextCategory =
        _getCategory(length < _elements.length ? _elements[length] : -1);

    if (prevCategory == _CharBoundaryCategory.lineBreakCR &&
        nextCategory == _CharBoundaryCategory.lineBreakLF) {
      return 0;
    }
    if (prevCategory == _CharBoundaryCategory.lineBreakLF) {
      return 150;
    }

    int score = 0;
    if (prevCategory != nextCategory) {
      score += 10;
      if (prevCategory == _CharBoundaryCategory.wordLower &&
          nextCategory == _CharBoundaryCategory.wordUpper) {
        score += 1;
      }
    }
    score += _categoryBoundaryScore(prevCategory);
    score += _categoryBoundaryScore(nextCategory);
    return score;
  }

  Position translateOffset(int offset,
      {String preference = 'right'}) {
    final int i = findLastIdxMonotonous(
        _firstElementOffsetByLineIdx, (int value) => value <= offset);
    final int lineOffset = offset - _firstElementOffsetByLineIdx[i];
    return Position(
      range.startLineNumber + i,
      1 +
          _lineStartOffsets[i] +
          lineOffset +
          ((lineOffset == 0 && preference == 'left')
              ? 0
              : _trimmedWsLengthsByLineIdx[i]),
    );
  }

  Range translateRange(OffsetRange range) {
    final Position pos1 = translateOffset(range.start, preference: 'right');
    final Position pos2 = translateOffset(range.endExclusive, preference: 'left');
    if (pos2.isBeforePosition(pos1)) {
      return Range.fromPositions(pos2, pos2);
    }
    return Range.fromPositions(pos1, pos2);
  }

  OffsetRange? findWordContaining(int offset) {
    if (offset < 0 || offset >= _elements.length) return null;
    if (!_isWordChar(_elements[offset])) return null;
    int start = offset;
    while (start > 0 && _isWordChar(_elements[start - 1])) {
      start--;
    }
    int end = offset;
    while (end < _elements.length && _isWordChar(_elements[end])) {
      end++;
    }
    return OffsetRange(start, end);
  }

  OffsetRange? findSubWordContaining(int offset) {
    if (offset < 0 || offset >= _elements.length) return null;
    if (!_isWordChar(_elements[offset])) return null;
    int start = offset;
    while (start > 0 &&
        _isWordChar(_elements[start - 1]) &&
        !_isUpperCase(_elements[start])) {
      start--;
    }
    int end = offset;
    while (end < _elements.length &&
        _isWordChar(_elements[end]) &&
        !_isUpperCase(_elements[end])) {
      end++;
    }
    return OffsetRange(start, end);
  }

  int countLinesIn(OffsetRange range) =>
      translateOffset(range.endExclusive).lineNumber -
      translateOffset(range.start).lineNumber;

  @override
  bool isStronglyEqual(int offset1, int offset2) =>
      _elements[offset1] == _elements[offset2];

  OffsetRange extendToFullLines(OffsetRange range) {
    final int start =
        findLastMonotonous(_firstElementOffsetByLineIdx, (int x) => x <= range.start) ??
            0;
    final int end = findFirstMonotonous(
            _firstElementOffsetByLineIdx, (int x) => range.endExclusive <= x) ??
        _elements.length;
    return OffsetRange(start, end);
  }
}

int _minInt(int a, int b) => a < b ? a : b;

bool _isWordChar(int charCode) =>
    (charCode >= CharCode.lowerA && charCode <= CharCode.lowerZ) ||
    (charCode >= CharCode.upperA && charCode <= CharCode.upperZ) ||
    (charCode >= CharCode.digit0 && charCode <= CharCode.digit9);

bool _isUpperCase(int charCode) =>
    charCode >= CharCode.upperA && charCode <= CharCode.upperZ;

enum _CharBoundaryCategory {
  wordLower,
  wordUpper,
  wordNumber,
  end,
  other,
  separator,
  space,
  lineBreakCR,
  lineBreakLF,
}

const Map<_CharBoundaryCategory, int> _score = <_CharBoundaryCategory, int>{
  _CharBoundaryCategory.wordLower: 0,
  _CharBoundaryCategory.wordUpper: 0,
  _CharBoundaryCategory.wordNumber: 0,
  _CharBoundaryCategory.end: 10,
  _CharBoundaryCategory.other: 2,
  _CharBoundaryCategory.separator: 30,
  _CharBoundaryCategory.space: 3,
  _CharBoundaryCategory.lineBreakCR: 10,
  _CharBoundaryCategory.lineBreakLF: 10,
};

int _categoryBoundaryScore(_CharBoundaryCategory category) => _score[category]!;

_CharBoundaryCategory _getCategory(int charCode) {
  if (charCode == CharCode.lineFeed) return _CharBoundaryCategory.lineBreakLF;
  if (charCode == CharCode.carriageReturn) {
    return _CharBoundaryCategory.lineBreakCR;
  }
  if (isSpace(charCode)) return _CharBoundaryCategory.space;
  if (charCode >= CharCode.lowerA && charCode <= CharCode.lowerZ) {
    return _CharBoundaryCategory.wordLower;
  }
  if (charCode >= CharCode.upperA && charCode <= CharCode.upperZ) {
    return _CharBoundaryCategory.wordUpper;
  }
  if (charCode >= CharCode.digit0 && charCode <= CharCode.digit9) {
    return _CharBoundaryCategory.wordNumber;
  }
  if (charCode == -1) return _CharBoundaryCategory.end;
  if (charCode == CharCode.comma || charCode == CharCode.semicolon) {
    return _CharBoundaryCategory.separator;
  }
  return _CharBoundaryCategory.other;
}
