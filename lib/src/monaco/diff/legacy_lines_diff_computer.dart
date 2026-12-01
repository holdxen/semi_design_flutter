// Port of `LegacyLinesDiffComputer` from VSCode
// `src/vs/editor/common/diff/legacyLinesDiffComputer.ts` — 把 legacy `DiffComputer`
// 的输出适配成现代的 `LinesDiff` / `DetailedLineRangeMapping`。
import 'diff_support.dart';
import 'diff_computer.dart';
import 'line_range.dart';
import 'range_mapping.dart';
import 'lines_diff_computer.dart';
import '../textbuffer/range.dart';

class LegacyLinesDiffComputer implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options) {
    final DiffComputer diffComputer = DiffComputer(
      originalLines,
      modifiedLines,
      IDiffComputerOpts(
        shouldComputeCharChanges: true,
        shouldPostProcessCharChanges: true,
        shouldIgnoreTrimWhitespace: options.ignoreTrimWhitespace,
        shouldMakePrettyDiff: true,
        maxComputationTime: options.maxComputationTimeMs,
      ),
    );
    final IDiffComputerResult result = diffComputer.computeDiff();
    final List<DetailedLineRangeMapping> changes = <DetailedLineRangeMapping>[];
    DetailedLineRangeMapping? lastChange;

    for (final ILineChange c in result.changes) {
      final LineRange originalRange = c.originalEndLineNumber == 0
          ? LineRange(
              c.originalStartLineNumber + 1, c.originalStartLineNumber + 1)
          : LineRange(c.originalStartLineNumber, c.originalEndLineNumber + 1);

      final LineRange modifiedRange = c.modifiedEndLineNumber == 0
          ? LineRange(
              c.modifiedStartLineNumber + 1, c.modifiedStartLineNumber + 1)
          : LineRange(c.modifiedStartLineNumber, c.modifiedEndLineNumber + 1);

      DetailedLineRangeMapping change = DetailedLineRangeMapping(
        originalRange,
        modifiedRange,
        c.charChanges?.map((ICharChange cc) => RangeMapping(
              Range(
                cc.originalStartLineNumber,
                cc.originalStartColumn,
                cc.originalEndLineNumber,
                cc.originalEndColumn,
              ),
              Range(
                cc.modifiedStartLineNumber,
                cc.modifiedStartColumn,
                cc.modifiedEndLineNumber,
                cc.modifiedEndColumn,
              ),
            )).toList(),
      );

      if (lastChange != null) {
        if (lastChange.modified.endLineNumberExclusive ==
                change.modified.startLineNumber ||
            lastChange.original.endLineNumberExclusive ==
                change.original.startLineNumber) {
          // join touching diffs
          change = DetailedLineRangeMapping(
            lastChange.original.join(change.original),
            lastChange.modified.join(change.modified),
            (lastChange.innerChanges != null && change.innerChanges != null)
                ? <RangeMapping>[
                    ...lastChange.innerChanges!,
                    ...change.innerChanges!,
                  ]
                : null,
          );
          changes.removeLast();
        }
      }

      changes.add(change);
      lastChange = change;
    }

    assertFn(() {
      return checkAdjacentItems<DetailedLineRangeMapping>(changes,
          (DetailedLineRangeMapping m1, DetailedLineRangeMapping m2) =>
              m2.original.startLineNumber - m1.original.endLineNumberExclusive ==
                  m2.modified.startLineNumber -
                      m1.modified.endLineNumberExclusive &&
              m1.original.endLineNumberExclusive < m2.original.startLineNumber &&
              m1.modified.endLineNumberExclusive < m2.modified.startLineNumber);
    });

    return LinesDiff(changes, const <MovedText>[], result.quitEarly);
  }
}
