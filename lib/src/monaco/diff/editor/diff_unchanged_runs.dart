// Collapsed unchanged runs shared by the diff editor layouts.
//
// 1:1 reference: `UnchangedRegion.fromDiffs` in
// `src/vs/editor/browser/widget/diffEditor/diffEditorViewModel.ts`:
//
//   * a run that touches the document start/end keeps `contextLineCount` lines
//     at the side touching a change (the document edge itself stays visible);
//     a run between two changes keeps `contextLineCount` lines at both ends;
//   * the remaining middle is only collapsed when it holds at least
//     `minimumLineCount` rows;
//   * the whole document is never collapsed (identical files keep every line).
//
// `SemiDiffEditor` uses the same runs to build display rows and paired hidden
// ranges for its inner panes.
//
// The rows are the aligned diff rows (`DiffRow`): every unchanged row pairs one
// original line with one modified line, which is what makes the hidden window
// identical on both sides even when preceding changes shifted the line numbers.

import 'diff_view_model.dart' show DiffRow, DiffRowKind;

/// One collapsed unchanged run, in row coordinates.
class DiffUnchangedRun {
  const DiffUnchangedRun({
    required this.id,
    required this.startRow,
    required this.endRowExclusive,
    required this.hiddenStartRow,
    required this.hiddenEndRowExclusive,
  });

  /// First row of the whole unchanged run (including context rows).
  final int startRow;

  /// Row after the last row of the whole unchanged run.
  final int endRowExclusive;

  /// First hidden row (inclusive). Rows `[hiddenStartRow, hiddenEndRowExclusive)`
  /// are the lines the band stands in for.
  final int hiddenStartRow;

  /// Row after the last hidden row.
  final int hiddenEndRowExclusive;

  /// The zero-based modified model line at the start of the unchanged run.
  /// Unlike a display-row index, this is shared by inline and split layouts.
  final int id;

  /// Number of rows the band hides when nothing is revealed.
  int get hiddenCount => hiddenEndRowExclusive - hiddenStartRow;
}

/// Computes the collapsible unchanged runs of [rows].
///
/// Negative `contextLineCount` / `minimumLineCount` are treated as `0`.
/// A run is returned only when its hidden middle is at least `minimumLineCount`
/// rows long (a `minimumLineCount` of `0` can therefore return a run whose
/// hidden middle is empty; callers that render a band must check
/// [DiffUnchangedRun.hiddenCount]).
List<DiffUnchangedRun> computeDiffUnchangedRuns(
  List<DiffRow> rows, {
  required int contextLineCount,
  required int minimumLineCount,
}) {
  final int context = contextLineCount < 0 ? 0 : contextLineCount;
  final int minimum = minimumLineCount < 0 ? 0 : minimumLineCount;
  final List<DiffUnchangedRun> result = <DiffUnchangedRun>[];
  int i = 0;
  while (i < rows.length) {
    if (rows[i].kind != DiffRowKind.unchanged) {
      i++;
      continue;
    }
    int j = i;
    while (j < rows.length && rows[j].kind == DiffRowKind.unchanged) {
      j++;
    }
    final bool atStart = i == 0;
    final bool atEnd = j == rows.length;

    // A document with no changes at all: never collapse everything.
    if (atStart && atEnd) {
      i = j;
      continue;
    }

    final int hiddenStart;
    final int hiddenEnd;
    if (atStart) {
      hiddenStart = i;
      hiddenEnd = j - context;
    } else if (atEnd) {
      hiddenStart = i + context;
      hiddenEnd = j;
    } else {
      hiddenStart = i + context;
      hiddenEnd = j - context;
    }

    if (hiddenEnd - hiddenStart >= minimum) {
      result.add(
        DiffUnchangedRun(
          id: rows[i].modifiedLine! - 1,
          startRow: i,
          endRowExclusive: j,
          hiddenStartRow: hiddenStart,
          hiddenEndRowExclusive: hiddenEnd,
        ),
      );
    }
    i = j;
  }
  return result;
}
