// Port of VSCode `src/vs/editor/common/diff/linesDiffComputer.ts`.
import 'range_mapping.dart';

abstract interface class ILinesDiffComputer {
  LinesDiff computeDiff(List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options);
}

class ILinesDiffComputerOptions {
  const ILinesDiffComputerOptions({
    required this.ignoreTrimWhitespace,
    required this.maxComputationTimeMs,
    required this.computeMoves,
    this.extendToSubwords = false,
  });

  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;
  final bool computeMoves;
  final bool extendToSubwords;
}

class LinesDiff {
  const LinesDiff(this.changes, this.moves, this.hitTimeout);

  final List<DetailedLineRangeMapping> changes;
  final List<MovedText> moves;
  final bool hitTimeout;
}

class MovedText {
  const MovedText(this.lineRangeMapping, this.changes);

  final LineRangeMapping lineRangeMapping;
  final List<DetailedLineRangeMapping> changes;

  MovedText flip() => MovedText(
      lineRangeMapping.flip(),
      changes.map((DetailedLineRangeMapping c) => c.flip()).toList());
}
