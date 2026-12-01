// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/computeMovedLines.ts`.
import 'diff_support.dart';
import 'line_range.dart';
import 'range_mapping.dart';
import 'diff_algorithm.dart';
import 'lines_slice_char_sequence.dart';
import 'diff_utils.dart';
import 'myers_diff_algorithm.dart';
import '../textbuffer/range.dart';

List<LineRangeMapping> computeMovedLines(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
  List<int> hashedOriginalLines,
  List<int> hashedModifiedLines,
  ITimeout timeout,
) {
  _MovesResult simple = _computeMovesFromSimpleDeletionsToSimpleInsertions(
      changes, originalLines, modifiedLines, timeout);
  List<LineRangeMapping> moves = simple.moves;
  if (!timeout.isValid()) return <LineRangeMapping>[];

  final List<DetailedLineRangeMapping> filteredChanges =
      changes.where((DetailedLineRangeMapping c) => !simple.excludedChanges.contains(c)).toList();
  final List<LineRangeMapping> unchangedMoves = _computeUnchangedMoves(filteredChanges,
      hashedOriginalLines, hashedModifiedLines, originalLines, modifiedLines, timeout);
  moves.addAll(unchangedMoves);

  moves = _joinCloseConsecutiveMoves(moves);
  moves = moves.where((LineRangeMapping current) {
    final List<String> lines = current.original
        .toOffsetRange()
        .slice(originalLines)
        .map((String l) => l.trim())
        .toList();
    final String originalText = lines.join('\n');
    return originalText.length >= 15 &&
        _countWhere(lines, (String l) => l.length >= 2) >= 2;
  }).toList();
  moves = _removeMovesInSameDiff(changes, moves);
  return moves;
}

int _countWhere<T>(List<T> arr, bool Function(T t) predicate) {
  int count = 0;
  for (final T t in arr) {
    if (predicate(t)) count++;
  }
  return count;
}

class _MovesResult {
  _MovesResult(this.moves, this.excludedChanges);
  final List<LineRangeMapping> moves;
  final Set<DetailedLineRangeMapping> excludedChanges;
}

_MovesResult _computeMovesFromSimpleDeletionsToSimpleInsertions(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
  ITimeout timeout,
) {
  final List<LineRangeMapping> moves = <LineRangeMapping>[];

  final List<LineRangeFragment> deletions = changes
      .where((DetailedLineRangeMapping c) =>
          c.modified.isEmpty && c.original.length >= 3)
      .map((DetailedLineRangeMapping d) =>
          LineRangeFragment(d.original, originalLines, d))
      .toList();
  final Set<LineRangeFragment> insertions = changes
      .where((DetailedLineRangeMapping c) =>
          c.original.isEmpty && c.modified.length >= 3)
      .map((DetailedLineRangeMapping d) =>
          LineRangeFragment(d.modified, modifiedLines, d))
      .toSet();

  final Set<DetailedLineRangeMapping> excludedChanges =
      <DetailedLineRangeMapping>{};

  for (final LineRangeFragment deletion in deletions) {
    double highestSimilarity = -1;
    LineRangeFragment? best;
    for (final LineRangeFragment insertion in insertions) {
      final double similarity = deletion.computeSimilarity(insertion);
      if (similarity > highestSimilarity) {
        highestSimilarity = similarity;
        best = insertion;
      }
    }

    if (highestSimilarity > 0.90 && best != null) {
      insertions.remove(best);
      moves.add(LineRangeMapping(deletion.range, best.range));
      excludedChanges.add(deletion.source);
      excludedChanges.add(best.source);
    }

    if (!timeout.isValid()) {
      return _MovesResult(moves, excludedChanges);
    }
  }
  return _MovesResult(moves, excludedChanges);
}

class _PossibleMapping {
  _PossibleMapping(this.modifiedLineRange, this.originalLineRange);
  LineRange modifiedLineRange;
  LineRange originalLineRange;
}

List<LineRangeMapping> _computeUnchangedMoves(
  List<DetailedLineRangeMapping> changes,
  List<int> hashedOriginalLines,
  List<int> hashedModifiedLines,
  List<String> originalLines,
  List<String> modifiedLines,
  ITimeout timeout,
) {
  final List<LineRangeMapping> moves = <LineRangeMapping>[];

  final SetMap<String, ({LineRange range})> original3LineHashes =
      SetMap<String, ({LineRange range})>();

  for (final DetailedLineRangeMapping change in changes) {
    for (int i = change.original.startLineNumber;
        i < change.original.endLineNumberExclusive - 2;
        i++) {
      final String key =
          '${hashedOriginalLines[i - 1]}:${hashedOriginalLines[i]}:${hashedOriginalLines[i + 1]}';
      original3LineHashes.add(key, (range: LineRange(i, i + 3)));
    }
  }

  final List<_PossibleMapping> possibleMappings = <_PossibleMapping>[];

  changes.sort(compareBy(
      (DetailedLineRangeMapping c) => c.modified.startLineNumber, numberComparator));

  for (final DetailedLineRangeMapping change in changes) {
    List<_PossibleMapping> lastMappings = <_PossibleMapping>[];
    for (int i = change.modified.startLineNumber;
        i < change.modified.endLineNumberExclusive - 2;
        i++) {
      final String key =
          '${hashedModifiedLines[i - 1]}:${hashedModifiedLines[i]}:${hashedModifiedLines[i + 1]}';
      final LineRange currentModifiedRange = LineRange(i, i + 3);

      final List<_PossibleMapping> nextMappings = <_PossibleMapping>[];
      original3LineHashes.forEach(key, (({LineRange range}) entry) {
        for (final _PossibleMapping lastMapping in lastMappings) {
          if (lastMapping.originalLineRange.endLineNumberExclusive + 1 ==
                  entry.range.endLineNumberExclusive &&
              lastMapping.modifiedLineRange.endLineNumberExclusive + 1 ==
                  currentModifiedRange.endLineNumberExclusive) {
            lastMapping.originalLineRange = LineRange(
                lastMapping.originalLineRange.startLineNumber,
                entry.range.endLineNumberExclusive);
            lastMapping.modifiedLineRange = LineRange(
                lastMapping.modifiedLineRange.startLineNumber,
                currentModifiedRange.endLineNumberExclusive);
            nextMappings.add(lastMapping);
            return;
          }
        }

        final _PossibleMapping mapping =
            _PossibleMapping(currentModifiedRange, entry.range);
        possibleMappings.add(mapping);
        nextMappings.add(mapping);
      });
      lastMappings = nextMappings;
    }

    if (!timeout.isValid()) {
      return <LineRangeMapping>[];
    }
  }

  possibleMappings.sort(reverseOrder(compareBy(
      (_PossibleMapping m) => m.modifiedLineRange.length, numberComparator)));

  final LineRangeSet modifiedSet = LineRangeSet();
  final LineRangeSet originalSet = LineRangeSet();

  for (final _PossibleMapping mapping in possibleMappings) {
    final int diffOrigToMod = mapping.modifiedLineRange.startLineNumber -
        mapping.originalLineRange.startLineNumber;
    final LineRangeSet modifiedSections =
        modifiedSet.subtractFrom(mapping.modifiedLineRange);
    final LineRangeSet originalTranslatedSections = originalSet
        .subtractFrom(mapping.originalLineRange)
        .getWithDelta(diffOrigToMod);

    final LineRangeSet modifiedIntersectedSections =
        modifiedSections.getIntersection(originalTranslatedSections);

    for (final LineRange s in modifiedIntersectedSections.ranges) {
      if (s.length < 3) continue;
      final LineRange modifiedLineRange = s;
      final LineRange originalLineRange = s.delta(-diffOrigToMod);

      moves.add(LineRangeMapping(originalLineRange, modifiedLineRange));
      modifiedSet.addRange(modifiedLineRange);
      originalSet.addRange(originalLineRange);
    }
  }

  moves.sort(compareBy(
      (LineRangeMapping m) => m.original.startLineNumber, numberComparator));

  final MonotonousArray<DetailedLineRangeMapping> monotonousChanges =
      MonotonousArray<DetailedLineRangeMapping>(changes);
  for (int i = 0; i < moves.length; i++) {
    final LineRangeMapping move = moves[i];
    final DetailedLineRangeMapping firstTouchingChangeOrig = monotonousChanges
        .findLastMonotonous((DetailedLineRangeMapping c) =>
            c.original.startLineNumber <= move.original.startLineNumber)!;
    final DetailedLineRangeMapping firstTouchingChangeMod =
        findLastMonotonous(changes, (DetailedLineRangeMapping c) =>
            c.modified.startLineNumber <= move.modified.startLineNumber)!;
    final int linesAbove = _maxInt(
        move.original.startLineNumber -
            firstTouchingChangeOrig.original.startLineNumber,
        move.modified.startLineNumber -
            firstTouchingChangeMod.modified.startLineNumber);

    final DetailedLineRangeMapping lastTouchingChangeOrig = monotonousChanges
        .findLastMonotonous((DetailedLineRangeMapping c) =>
            c.original.startLineNumber < move.original.endLineNumberExclusive)!;
    final DetailedLineRangeMapping lastTouchingChangeMod =
        findLastMonotonous(changes, (DetailedLineRangeMapping c) =>
            c.modified.startLineNumber < move.modified.endLineNumberExclusive)!;
    final int linesBelow = _maxInt(
        lastTouchingChangeOrig.original.endLineNumberExclusive -
            move.original.endLineNumberExclusive,
        lastTouchingChangeMod.modified.endLineNumberExclusive -
            move.modified.endLineNumberExclusive);

    int extendToTop;
    for (extendToTop = 0; extendToTop < linesAbove; extendToTop++) {
      final int origLine = move.original.startLineNumber - extendToTop - 1;
      final int modLine = move.modified.startLineNumber - extendToTop - 1;
      if (origLine < 1 || modLine < 1) break;
      if (modifiedSet.contains(modLine) || originalSet.contains(origLine)) break;
      if (!_areLinesSimilar(
          originalLines[origLine - 1], modifiedLines[modLine - 1], timeout)) {
        break;
      }
    }

    if (extendToTop > 0) {
      originalSet.addRange(LineRange(
          move.original.startLineNumber - extendToTop, move.original.startLineNumber));
      modifiedSet.addRange(LineRange(
          move.modified.startLineNumber - extendToTop, move.modified.startLineNumber));
    }

    int extendToBottom;
    for (extendToBottom = 0; extendToBottom < linesBelow; extendToBottom++) {
      final int origLine = move.original.endLineNumberExclusive + extendToBottom;
      final int modLine = move.modified.endLineNumberExclusive + extendToBottom;
      if (origLine > originalLines.length || modLine > modifiedLines.length) {
        break;
      }
      if (modifiedSet.contains(modLine) || originalSet.contains(origLine)) break;
      if (!_areLinesSimilar(
          originalLines[origLine - 1], modifiedLines[modLine - 1], timeout)) {
        break;
      }
    }

    if (extendToBottom > 0) {
      originalSet.addRange(LineRange(move.original.endLineNumberExclusive,
          move.original.endLineNumberExclusive + extendToBottom));
      modifiedSet.addRange(LineRange(move.modified.endLineNumberExclusive,
          move.modified.endLineNumberExclusive + extendToBottom));
    }

    if (extendToTop > 0 || extendToBottom > 0) {
      moves[i] = LineRangeMapping(
        LineRange(move.original.startLineNumber - extendToTop,
            move.original.endLineNumberExclusive + extendToBottom),
        LineRange(move.modified.startLineNumber - extendToTop,
            move.modified.endLineNumberExclusive + extendToBottom),
      );
    }
  }

  return moves;
}

bool _areLinesSimilar(String line1, String line2, ITimeout timeout) {
  if (line1.trim() == line2.trim()) return true;
  if (line1.length > 300 && line2.length > 300) return false;

  final MyersDiffAlgorithm myersDiffingAlgorithm = MyersDiffAlgorithm();
  final DiffAlgorithmResult result = myersDiffingAlgorithm.compute(
    LinesSliceCharSequence(
        <String>[line1], Range(1, 1, 1, line1.length), false),
    LinesSliceCharSequence(
        <String>[line2], Range(1, 1, 1, line2.length), false),
    timeout,
  );
  int commonNonSpaceCharCount = 0;
  final List<SequenceDiff> inverted =
      SequenceDiff.invert(result.diffs, line1.length);
  for (final SequenceDiff seq in inverted) {
    seq.seq1Range.forEach((int idx) {
      if (!isSpace(line1.codeUnitAt(idx))) commonNonSpaceCharCount++;
    });
  }

  int countNonWsChars(String str) {
    int count = 0;
    for (int i = 0; i < line1.length; i++) {
      if (!isSpace(str.codeUnitAt(i))) count++;
    }
    return count;
  }

  final int longerLineLength =
      countNonWsChars(line1.length > line2.length ? line1 : line2);
  return commonNonSpaceCharCount / longerLineLength > 0.6 &&
      longerLineLength > 10;
}

List<LineRangeMapping> _joinCloseConsecutiveMoves(List<LineRangeMapping> moves) {
  if (moves.isEmpty) return moves;

  moves.sort(compareBy(
      (LineRangeMapping m) => m.original.startLineNumber, numberComparator));

  final List<LineRangeMapping> result = <LineRangeMapping>[moves[0]];
  for (int i = 1; i < moves.length; i++) {
    final LineRangeMapping last = result[result.length - 1];
    final LineRangeMapping current = moves[i];

    final int originalDist =
        current.original.startLineNumber - last.original.endLineNumberExclusive;
    final int modifiedDist =
        current.modified.startLineNumber - last.modified.endLineNumberExclusive;
    final bool currentMoveAfterLast = originalDist >= 0 && modifiedDist >= 0;

    if (currentMoveAfterLast && originalDist + modifiedDist <= 2) {
      result[result.length - 1] = last.join(current);
      continue;
    }
    result.add(current);
  }
  return result;
}

List<LineRangeMapping> _removeMovesInSameDiff(
    List<DetailedLineRangeMapping> changes, List<LineRangeMapping> moves) {
  final MonotonousArray<DetailedLineRangeMapping> changesMonotonous =
      MonotonousArray<DetailedLineRangeMapping>(changes);
  return moves.where((LineRangeMapping m) {
    final DetailedLineRangeMapping diffBeforeEndOfMoveOriginal = changesMonotonous
            .findLastMonotonous((DetailedLineRangeMapping c) =>
                c.original.startLineNumber < m.original.endLineNumberExclusive) ??
        DetailedLineRangeMapping(LineRange(1, 1), LineRange(1, 1), null);
    final DetailedLineRangeMapping? diffBeforeEndOfMoveModified =
        findLastMonotonous(changes, (DetailedLineRangeMapping c) =>
            c.modified.startLineNumber < m.modified.endLineNumberExclusive);

    final bool differentDiffs =
        diffBeforeEndOfMoveOriginal != diffBeforeEndOfMoveModified;
    return differentDiffs;
  }).toList();
}

int _maxInt(int a, int b) => a > b ? a : b;
