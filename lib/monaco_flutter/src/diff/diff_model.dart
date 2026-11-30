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

  /// Computes a line-level diff with an LCS dynamic program.
  ///
  /// Note: O(n·m) memory/time; fine for typical files. A Myers implementation
  /// can replace this for very large documents.
  static DiffModel compute(String original, String modified) {
    final List<String> a = original.split('\n');
    final List<String> b = modified.split('\n');
    final int n = a.length;
    final int m = b.length;

    final List<List<int>> dp =
        List<List<int>>.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (int i = n - 1; i >= 0; i--) {
      for (int j = m - 1; j >= 0; j--) {
        dp[i][j] = a[i] == b[j]
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }

    final List<DiffLine> orig = <DiffLine>[];
    final List<DiffLine> mod = <DiffLine>[];
    int added = 0;
    int removed = 0;
    int i = 0;
    int j = 0;
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        orig.add(DiffLine(DiffLineType.equal, a[i]));
        mod.add(DiffLine(DiffLineType.equal, b[j]));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        orig.add(DiffLine(DiffLineType.delete, a[i]));
        removed++;
        i++;
      } else {
        mod.add(DiffLine(DiffLineType.insert, b[j]));
        added++;
        j++;
      }
    }
    while (i < n) {
      orig.add(DiffLine(DiffLineType.delete, a[i]));
      removed++;
      i++;
    }
    while (j < m) {
      mod.add(DiffLine(DiffLineType.insert, b[j]));
      added++;
      j++;
    }

    return DiffModel(
      originalLines: orig,
      modifiedLines: mod,
      added: added,
      removed: removed,
    );
  }
}
