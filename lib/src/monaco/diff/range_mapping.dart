// Port of VSCode `src/vs/editor/common/diff/rangeMapping.ts` (裁剪掉 TextEdit/AbstractText 的编辑相关方法)。
import 'diff_support.dart';
import 'line_range.dart';
import 'abstract_text.dart';
import 'diff_computer.dart' show IChange;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

const int _maxSafeInteger = 0x7FFFFFFF;

/// 把原文的一段行区间映射到修改后文本的一段行区间。
class LineRangeMapping {
  LineRangeMapping(this.original, this.modified);

  final LineRange original;
  final LineRange modified;

  LineRangeMapping flip() => LineRangeMapping(modified, original);

  LineRangeMapping join(LineRangeMapping other) =>
      LineRangeMapping(original.join(other.original), modified.join(other.modified));

  int get changedLineCount =>
      original.length > modified.length ? original.length : modified.length;

  RangeMapping toRangeMapping() {
    final Range? origInclusiveRange = original.toInclusiveRange();
    final Range? modInclusiveRange = modified.toInclusiveRange();
    if (origInclusiveRange != null && modInclusiveRange != null) {
      return RangeMapping(origInclusiveRange, modInclusiveRange);
    } else if (original.startLineNumber == 1 || modified.startLineNumber == 1) {
      if (!(modified.startLineNumber == 1 && original.startLineNumber == 1)) {
        throw BugIndicatingError('not a valid diff');
      }
      return RangeMapping(
        Range(original.startLineNumber, 1, original.endLineNumberExclusive, 1),
        Range(modified.startLineNumber, 1, modified.endLineNumberExclusive, 1),
      );
    } else {
      return RangeMapping(
        Range(original.startLineNumber - 1, _maxSafeInteger,
            original.endLineNumberExclusive - 1, _maxSafeInteger),
        Range(modified.startLineNumber - 1, _maxSafeInteger,
            modified.endLineNumberExclusive - 1, _maxSafeInteger),
      );
    }
  }

  RangeMapping toRangeMapping2(List<String> originalLines, List<String> modifiedLines) {
    if (_isValidLineNumber(original.endLineNumberExclusive, originalLines) &&
        _isValidLineNumber(modified.endLineNumberExclusive, modifiedLines)) {
      return RangeMapping(
        Range(original.startLineNumber, 1, original.endLineNumberExclusive, 1),
        Range(modified.startLineNumber, 1, modified.endLineNumberExclusive, 1),
      );
    }

    if (!original.isEmpty && !modified.isEmpty) {
      return RangeMapping(
        Range.fromPositions(
          Position(original.startLineNumber, 1),
          _normalizePosition(
              Position(original.endLineNumberExclusive - 1, _maxSafeInteger),
              originalLines),
        ),
        Range.fromPositions(
          Position(modified.startLineNumber, 1),
          _normalizePosition(
              Position(modified.endLineNumberExclusive - 1, _maxSafeInteger),
              modifiedLines),
        ),
      );
    }

    if (original.startLineNumber > 1 && modified.startLineNumber > 1) {
      return RangeMapping(
        Range.fromPositions(
          _normalizePosition(
              Position(original.startLineNumber - 1, _maxSafeInteger), originalLines),
          _normalizePosition(
              Position(original.endLineNumberExclusive - 1, _maxSafeInteger),
              originalLines),
        ),
        Range.fromPositions(
          _normalizePosition(
              Position(modified.startLineNumber - 1, _maxSafeInteger), modifiedLines),
          _normalizePosition(
              Position(modified.endLineNumberExclusive - 1, _maxSafeInteger),
              modifiedLines),
        ),
      );
    }

    throw BugIndicatingError();
  }

  @override
  String toString() => '{$original->$modified}';
}

Position _normalizePosition(Position position, List<String> content) {
  if (position.lineNumber < 1) return Position(1, 1);
  if (position.lineNumber > content.length) {
    return Position(content.length, content[content.length - 1].length + 1);
  }
  final String line = content[position.lineNumber - 1];
  if (position.column > line.length + 1) {
    return Position(position.lineNumber, line.length + 1);
  }
  return position;
}

bool _isValidLineNumber(int lineNumber, List<String> lines) =>
    lineNumber >= 1 && lineNumber <= lines.length;

/// 带行内字符变化的行区间映射。
class DetailedLineRangeMapping extends LineRangeMapping {
  DetailedLineRangeMapping(super.original, super.modified, this.innerChanges);

  final List<RangeMapping>? innerChanges;

  static DetailedLineRangeMapping fromRangeMappings(
      List<RangeMapping> rangeMappings) {
    final LineRange originalRange = LineRange.joinAll(
        rangeMappings.map((RangeMapping r) => LineRange.fromRangeInclusive(r.originalRange)).toList());
    final LineRange modifiedRange = LineRange.joinAll(
        rangeMappings.map((RangeMapping r) => LineRange.fromRangeInclusive(r.modifiedRange)).toList());
    return DetailedLineRangeMapping(originalRange, modifiedRange, rangeMappings);
  }

  @override
  DetailedLineRangeMapping flip() => DetailedLineRangeMapping(
      modified, original, innerChanges?.map((RangeMapping c) => c.flip()).toList());

  DetailedLineRangeMapping withInnerChangesFromLineRanges() =>
      DetailedLineRangeMapping(original, modified, <RangeMapping>[toRangeMapping()]);
}

/// 把原文的一段字符区间映射到修改后文本的一段字符区间。
class RangeMapping {
  RangeMapping(this.originalRange, this.modifiedRange);

  final Range originalRange;
  final Range modifiedRange;

  RangeMapping flip() => RangeMapping(modifiedRange, originalRange);

  RangeMapping join(RangeMapping other) => RangeMapping(
      originalRange.plus(other.originalRange),
      modifiedRange.plus(other.modifiedRange));

  static RangeMapping joinAll(List<RangeMapping> rangeMappings) {
    if (rangeMappings.isEmpty) {
      throw BugIndicatingError('Cannot join an empty list of range mappings');
    }
    RangeMapping result = rangeMappings[0];
    for (int i = 1; i < rangeMappings.length; i++) {
      result = result.join(rangeMappings[i]);
    }
    return result;
  }

  static void assertSorted(List<RangeMapping> rangeMappings) {
    for (int i = 1; i < rangeMappings.length; i++) {
      final RangeMapping previous = rangeMappings[i - 1];
      final RangeMapping current = rangeMappings[i];
      if (!(Position.isBeforeOrEqual(
              previous.originalRange.getEndPosition(),
              current.originalRange.getStartPosition()) &&
          Position.isBeforeOrEqual(previous.modifiedRange.getEndPosition(),
              current.modifiedRange.getStartPosition()))) {
        throw BugIndicatingError('Range mappings must be sorted');
      }
    }
  }

  @override
  String toString() => '{$originalRange->$modifiedRange}';
}

List<DetailedLineRangeMapping> lineRangeMappingFromRangeMappings(
  List<RangeMapping> alignments,
  AbstractText originalLines,
  AbstractText modifiedLines, {
  bool dontAssertStartLine = false,
}) {
  final List<DetailedLineRangeMapping> changes = <DetailedLineRangeMapping>[];
  final List<DetailedLineRangeMapping> mappings = alignments
      .map((RangeMapping a) => _getLineRangeMapping(a, originalLines, modifiedLines))
      .toList();
  for (final List<DetailedLineRangeMapping> g in groupAdjacentBy<DetailedLineRangeMapping>(
      mappings,
      (DetailedLineRangeMapping a1, DetailedLineRangeMapping a2) =>
          a1.original.intersectsOrTouches(a2.original) ||
          a1.modified.intersectsOrTouches(a2.modified))) {
    final DetailedLineRangeMapping first = g[0];
    final DetailedLineRangeMapping last = g[g.length - 1];
    changes.add(DetailedLineRangeMapping(
      first.original.join(last.original),
      first.modified.join(last.modified),
      g.map((DetailedLineRangeMapping a) => a.innerChanges![0]).toList(),
    ));
  }

  assertFn(() {
    if (!dontAssertStartLine && changes.isNotEmpty) {
      if (changes[0].modified.startLineNumber !=
          changes[0].original.startLineNumber) {
        return false;
      }
      if (modifiedLines.lineCount -
              changes[changes.length - 1].modified.endLineNumberExclusive !=
          originalLines.lineCount -
              changes[changes.length - 1].original.endLineNumberExclusive) {
        return false;
      }
    }
    return checkAdjacentItems<DetailedLineRangeMapping>(changes,
        (DetailedLineRangeMapping m1, DetailedLineRangeMapping m2) =>
            m2.original.startLineNumber - m1.original.endLineNumberExclusive ==
                m2.modified.startLineNumber - m1.modified.endLineNumberExclusive &&
            m1.original.endLineNumberExclusive < m2.original.startLineNumber &&
            m1.modified.endLineNumberExclusive < m2.modified.startLineNumber);
  });

  return changes;
}

DetailedLineRangeMapping _getLineRangeMapping(
    RangeMapping rangeMapping, AbstractText originalLines, AbstractText modifiedLines) {
  int lineStartDelta = 0;
  int lineEndDelta = 0;

  if (rangeMapping.modifiedRange.endColumn == 1 &&
      rangeMapping.originalRange.endColumn == 1 &&
      rangeMapping.originalRange.startLineNumber + lineStartDelta <=
          rangeMapping.originalRange.endLineNumber &&
      rangeMapping.modifiedRange.startLineNumber + lineStartDelta <=
          rangeMapping.modifiedRange.endLineNumber) {
    lineEndDelta = -1;
  }

  if (rangeMapping.modifiedRange.startColumn - 1 >=
          modifiedLines.getLineLength(rangeMapping.modifiedRange.startLineNumber) &&
      rangeMapping.originalRange.startColumn - 1 >=
          originalLines.getLineLength(rangeMapping.originalRange.startLineNumber) &&
      rangeMapping.originalRange.startLineNumber <=
          rangeMapping.originalRange.endLineNumber + lineEndDelta &&
      rangeMapping.modifiedRange.startLineNumber <=
          rangeMapping.modifiedRange.endLineNumber + lineEndDelta) {
    lineStartDelta = 1;
  }

  final LineRange originalLineRange = LineRange(
      rangeMapping.originalRange.startLineNumber + lineStartDelta,
      rangeMapping.originalRange.endLineNumber + 1 + lineEndDelta);
  final LineRange modifiedLineRange = LineRange(
      rangeMapping.modifiedRange.startLineNumber + lineStartDelta,
      rangeMapping.modifiedRange.endLineNumber + 1 + lineEndDelta);

  return DetailedLineRangeMapping(
      originalLineRange, modifiedLineRange, <RangeMapping>[rangeMapping]);
}

LineRangeMapping lineRangeMappingFromChange(IChange change) {
  LineRange originalRange;
  if (change.originalEndLineNumber == 0) {
    originalRange = LineRange(
        change.originalStartLineNumber + 1, change.originalStartLineNumber + 1);
  } else {
    originalRange =
        LineRange(change.originalStartLineNumber, change.originalEndLineNumber + 1);
  }

  LineRange modifiedRange;
  if (change.modifiedEndLineNumber == 0) {
    modifiedRange = LineRange(
        change.modifiedStartLineNumber + 1, change.modifiedStartLineNumber + 1);
  } else {
    modifiedRange =
        LineRange(change.modifiedStartLineNumber, change.modifiedEndLineNumber + 1);
  }

  return LineRangeMapping(originalRange, modifiedRange);
}
