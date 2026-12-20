// 1:1 port of `src/vs/editor/common/model/textModelText.ts`: an [AbstractText]
// view over a [Document] (used by the inline completions model to compute
// secondary edits and minimal replacements against the editor model).
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'abstract_text.dart' show AbstractText;
import 'text_text_length.dart';

/// 1:1: `export class TextModelText extends AbstractText`.
class TextModelText extends AbstractText {
  TextModelText(this._textModel);

  final Document _textModel;

  /// Upstream calls `_textModel.getValueInRange(range)`, which validates the
  /// range first (`TextModel.getValueInRange` → `validateRange`). The port's
  /// [Document.getValueInRange] does not validate, so out-of-range offsets
  /// produced by `getValueOfOffsetRange` past the document end are clamped the
  /// way the model's relaxed validation does.
  @override
  String getValueOfRange(Range range) =>
      _textModel.getValueInRange(_textModel.validateRangeRelaxed(range));

  @override
  int getLineLength(int lineNumber) => _textModel.getLineLength(lineNumber);

  @override
  int get lineCount => _textModel.getLineCount();

  @override
  TextLength get length {
    final int lastLineNumber = _textModel.getLineCount();
    final int lastLineLen = _textModel.getLineLength(lastLineNumber);
    return TextLength(lastLineNumber - 1, lastLineLen);
  }
}
