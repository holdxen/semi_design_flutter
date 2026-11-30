import '../../../src/monaco/editor/common/diff/legacy_lines_diff_computer.dart'
    show LegacyLinesDiffComputer;
import '../../../src/monaco/editor/common/diff/lines_diff_computer.dart'
    show ILinesDiffComputerOptions, LinesDiff;
import '../../../src/monaco/editor/common/diff/range_mapping.dart'
    show DetailedLineRangeMapping;

/// Line-level diff result between an original and a modified document.
enum DiffLineType { equal, insert, delete }

class DiffLine {
  const DiffLine(this.type, this.text);
  final DiffLineType type;
  final String text;
}

class DiffModel {
  const DiffModel({
    required this.originalLines,
    required this.modifiedLines,
    required this.added,
    required this.removed,
  });

  /// Original-side lines (equal / delete).
  final List<DiffLine> originalLines;

  /// Modified-side lines (equal / insert).
  final List<DiffLine> modifiedLines;

  final int added;
  final int removed;

  bool get isIdentical => added == 0 && removed == 0;

  /// Computes a line-level diff with the **ported Monaco algorithm**
  /// (`LegacyLinesDiffComputer` → `LcsDiff`/Myers + pretty-diff post
  /// processing), not a hand-written LCS.
  static DiffModel compute(String original, String modified) {
    final List<String> a = original.split('\n');
    final List<String> b = modified.split('\n');
    final LinesDiff diff = LegacyLinesDiffComputer().computeDiff(
      a,
      b,
      const ILinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        maxComputationTimeMs: 0,
        computeMoves: false,
      ),
    );

    final List<DiffLine> orig = <DiffLine>[];
    final List<DiffLine> mod = <DiffLine>[];
    int added = 0;
    int removed = 0;
    int oi = 0;
    int mi = 0;

    for (final DetailedLineRangeMapping change in diff.changes) {
      final int oStart = change.original.startLineNumber - 1;
      final int oEnd = change.original.endLineNumberExclusive - 1;
      final int mStart = change.modified.startLineNumber - 1;
      final int mEnd = change.modified.endLineNumberExclusive - 1;

      while (oi < oStart && mi < mStart) {
        orig.add(DiffLine(DiffLineType.equal, a[oi]));
        mod.add(DiffLine(DiffLineType.equal, b[mi]));
        oi++;
        mi++;
      }
      while (oi < oEnd) {
        orig.add(DiffLine(DiffLineType.delete, a[oi]));
        oi++;
        removed++;
      }
      while (mi < mEnd) {
        mod.add(DiffLine(DiffLineType.insert, b[mi]));
        mi++;
        added++;
      }
    }

    while (oi < a.length && mi < b.length) {
      orig.add(DiffLine(DiffLineType.equal, a[oi]));
      mod.add(DiffLine(DiffLineType.equal, b[mi]));
      oi++;
      mi++;
    }
    while (oi < a.length) {
      orig.add(DiffLine(DiffLineType.delete, a[oi]));
      oi++;
      removed++;
    }
    while (mi < b.length) {
      mod.add(DiffLine(DiffLineType.insert, b[mi]));
      mi++;
      added++;
    }

    return DiffModel(
      originalLines: orig,
      modifiedLines: mod,
      added: added,
      removed: removed,
    );
  }
}
