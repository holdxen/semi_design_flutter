import 'diff_model.dart';

/// One file's original/modified content in a multi-file diff.
class FileDiffEntry {
  const FileDiffEntry({
    required this.fileName,
    required this.original,
    required this.modified,
  });

  final String fileName;
  final String original;
  final String modified;
}

class FileDiffResult {
  const FileDiffResult(this.fileName, this.diff);
  final String fileName;
  final DiffModel diff;
}

/// Aggregates a list of [FileDiffEntry] into per-file [DiffModel]s + totals.
class MultiDiffModel {
  const MultiDiffModel(this.results);

  final List<FileDiffResult> results;

  int get totalAdded =>
      results.fold(0, (int s, FileDiffResult r) => s + r.diff.added);
  int get totalRemoved =>
      results.fold(0, (int s, FileDiffResult r) => s + r.diff.removed);
  bool get isIdentical => totalAdded == 0 && totalRemoved == 0;

  static MultiDiffModel compute(List<FileDiffEntry> files) {
    return MultiDiffModel(<FileDiffResult>[
      for (final FileDiffEntry f in files)
        FileDiffResult(f.fileName, DiffModel.compute(f.original, f.modified)),
    ]);
  }
}
