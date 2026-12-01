// Port of `LineRangeFragment` from VSCode
// `src/vs/editor/common/diff/defaultLinesDiffComputer/utils.ts`.
import 'line_range.dart';
import 'range_mapping.dart';

class LineRangeFragment {
  LineRangeFragment(this.range, this.lines, this.source) {
    int counter = 0;
    for (int i = range.startLineNumber - 1;
        i < range.endLineNumberExclusive - 1;
        i++) {
      final String line = lines[i];
      for (int j = 0; j < line.length; j++) {
        counter++;
        final int key = _getKey(line[j]);
        _histogram[key] = (_histogram[key] ?? 0) + 1;
      }
      counter++;
      final int key = _getKey('\n');
      _histogram[key] = (_histogram[key] ?? 0) + 1;
    }
    _totalCount = counter;
  }

  static final Map<String, int> _chrKeys = <String, int>{};

  static int _getKey(String chr) {
    int? key = _chrKeys[chr];
    if (key == null) {
      key = _chrKeys.length;
      _chrKeys[chr] = key;
    }
    return key;
  }

  final LineRange range;
  final List<String> lines;
  final DetailedLineRangeMapping source;

  final Map<int, int> _histogram = <int, int>{};
  late final int _totalCount;

  double computeSimilarity(LineRangeFragment other) {
    int sumDifferences = 0;
    int maxKey = 0;
    for (final int k in _histogram.keys) {
      if (k > maxKey) maxKey = k;
    }
    for (final int k in other._histogram.keys) {
      if (k > maxKey) maxKey = k;
    }
    for (int i = 0; i <= maxKey; i++) {
      sumDifferences += ((_histogram[i] ?? 0) - (other._histogram[i] ?? 0)).abs();
    }
    return 1 - (sumDifferences / (_totalCount + other._totalCount));
  }
}
