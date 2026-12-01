// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/lineSequence.ts`.
import 'diff_support.dart';
import 'offset_range.dart';
import 'diff_algorithm.dart';

/// 行序列：以「trim 后内容的 perfect hash」为比较元素，严格相等用原始行。
class LineSequence implements IDiffSequence {
  LineSequence(this.trimmedHash, this.lines);

  final List<int> trimmedHash;
  final List<String> lines;

  @override
  int getElement(int offset) => trimmedHash[offset];

  @override
  int get length => trimmedHash.length;

  @override
  int? getBoundaryScore(int length) {
    final int indentationBefore =
        length == 0 ? 0 : _getIndentation(lines[length - 1]);
    final int indentationAfter =
        length == lines.length ? 0 : _getIndentation(lines[length]);
    return 1000 - (indentationBefore + indentationAfter);
  }

  String getText(OffsetRange range) =>
      lines.sublist(range.start, range.endExclusive).join('\n');

  @override
  bool isStronglyEqual(int offset1, int offset2) =>
      lines[offset1] == lines[offset2];
}

int _getIndentation(String str) {
  int i = 0;
  while (i < str.length &&
      (str.codeUnitAt(i) == CharCode.space ||
          str.codeUnitAt(i) == CharCode.tab)) {
    i++;
  }
  return i;
}
