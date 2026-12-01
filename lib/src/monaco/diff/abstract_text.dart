// Port of minimal `AbstractText` / `ArrayText` from VSCode
// `src/vs/editor/common/core/text/abstractText.ts` — 只保留 diff 需要的读取能力。
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// 行文本的只读抽象（1-based 行号）。
abstract class AbstractText {
  int get lineCount;

  int getLineLength(int lineNumber);

  String getValueOfRange(Range range);
}

/// 由 `List<String>` 构建的只读文本。
class ArrayText implements AbstractText {
  ArrayText(this._lines);

  final List<String> _lines;

  @override
  int get lineCount => _lines.length;

  @override
  int getLineLength(int lineNumber) => _lines[lineNumber - 1].length;

  @override
  String getValueOfRange(Range range) {
    final Position start = range.getStartPosition();
    final Position end = range.getEndPosition();
    if (start.lineNumber == end.lineNumber) {
      return _lines[start.lineNumber - 1]
          .substring(start.column - 1, end.column - 1);
    }
    final StringBuffer sb = StringBuffer();
    sb.write(_lines[start.lineNumber - 1].substring(start.column - 1));
    for (int line = start.lineNumber + 1; line < end.lineNumber; line++) {
      sb.write('\n');
      sb.write(_lines[line - 1]);
    }
    sb.write('\n');
    sb.write(_lines[end.lineNumber - 1].substring(0, end.column - 1));
    return sb.toString();
  }
}
