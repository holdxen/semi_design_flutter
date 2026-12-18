// Port of VSCode `src/vs/editor/common/core/text/abstractText.ts`
// (`AbstractText` / `LineBasedText` / `ArrayText` / `StringText`) plus the
// minimal `PositionOffsetTransformer` it needs
// (`src/vs/editor/common/core/text/positionToOffsetImpl.ts`).
//
// The earlier version of this file only kept the read-only line accessors that
// the diff computer needed. `textEdit.test.ts` (MON-CORE-21) drives
// `TextEdit.apply` / `TextEdit.inverse` over an `AbstractText`, so the file now
// carries the full upstream surface:
//  * `endPositionExclusive`/`lineRange`/`getValue`/`getValueOfOffsetRange`/
//    `getLineAt`/`getLines`/`getLinesOfRange`/`equals` on [AbstractText];
//  * `LineBasedText` (callback-backed) with `ArrayText` on top;
//  * `StringText` backed by a cached [PositionOffsetTransformer].
// Kept verbatim from upstream:
//  * `getLineLength` = length of `(line,1)-(line,MAX_SAFE_INTEGER)` (out of
//    range columns are clamped by `StringText`'s transformer, like JS
//    `substring` clamps);
//  * `PositionOffsetTransformer`'s `\r\n`-aware line offset table and its
//    `_validatePosition` clamping (used by `getOffset`);
//  * `StringText.getValueOfRange` = `getOffsetRange(range).substring(value)`.
//
// Dart differences (documented):
//  * `Number.MAX_SAFE_INTEGER` -> [maxSafeInteger].
//  * `splitLines` (upstream `base/common/strings.ts`) splits on `\r\n`, `\r`
//    and `\n`, reproduced by [_splitLines].
//  * `assert(_lineCount >= 1)` in `LineBasedText` throws an [ArgumentError].
//  * `equals(other)` returns a plain `bool` (no `IEquatable` interface).
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'line_range.dart';
import 'offset_range.dart';
import 'text_text_length.dart';

/// Upstream `Number.MAX_SAFE_INTEGER`.
const int maxSafeInteger = 9007199254740991;

/// Upstream `base/common/strings.ts#splitLines`: splits on `\r\n`, `\r`, `\n`.
List<String> _splitLines(String value) =>
    value.split(RegExp(r'\r\n|\r|\n'));

/// Port of `src/vs/editor/common/core/text/positionToOffsetImpl.ts`
/// (`PositionOffsetTransformerBase` + `PositionOffsetTransformer`), keeping
/// only what `AbstractText`/`TextEdit` need: offset<->position conversion.
///
/// The upstream `Deps` indirection (to break the circular import with
/// `stringEdit.ts` / `textEdit.ts`) is unnecessary in Dart because this class
/// only uses [TextLength], [Range] and [OffsetRange].
class PositionOffsetTransformer {
  PositionOffsetTransformer(this.text);

  final String text;

  List<int>? _lineStartOffsetByLineIdx;
  List<int>? _lineEndOffsetByLineIdx;

  List<int> get _starts {
    _computeLineOffsets();
    return _lineStartOffsetByLineIdx!;
  }

  List<int> get _ends {
    _computeLineOffsets();
    return _lineEndOffsetByLineIdx!;
  }

  void _computeLineOffsets() {
    if (_lineStartOffsetByLineIdx != null) {
      return;
    }
    final List<int> starts = <int>[0];
    final List<int> ends = <int>[];
    for (int i = 0; i < text.length; i++) {
      if (text[i] == '\n') {
        starts.add(i + 1);
        if (i > 0 && text[i - 1] == '\r') {
          ends.add(i - 1);
        } else {
          ends.add(i);
        }
      }
    }
    ends.add(text.length);
    _lineStartOffsetByLineIdx = starts;
    _lineEndOffsetByLineIdx = ends;
  }

  /// 1:1: `getOffset(position)`.
  int getOffset(Position position) {
    final Position valPos = _validatePosition(position);
    return _starts[valPos.lineNumber - 1] + valPos.column - 1;
  }

  /// 1:1: `_validatePosition(position)`.
  Position _validatePosition(Position position) {
    if (position.lineNumber < 1) {
      return const Position(1, 1);
    }
    final int lineCount = textLength.lineCount + 1;
    if (position.lineNumber > lineCount) {
      final int lineLength = getLineLength(lineCount);
      return Position(lineCount, lineLength + 1);
    }
    if (position.column < 1) {
      return Position(position.lineNumber, 1);
    }
    final int lineLength = getLineLength(position.lineNumber);
    if (position.column - 1 > lineLength) {
      return Position(position.lineNumber, lineLength + 1);
    }
    return position;
  }

  /// 1:1: `getPosition(offset)` (`findLastIdxMonotonous(i => i <= offset)`).
  Position getPosition(int offset) {
    final List<int> starts = _starts;
    int idx = -1;
    for (int i = 0; i < starts.length; i++) {
      if (starts[i] <= offset) {
        idx = i;
      } else {
        break;
      }
    }
    if (idx < 0) {
      throw ArgumentError('offset $offset is before the first line start');
    }
    return Position(idx + 1, offset - starts[idx] + 1);
  }

  /// 1:1: `getOffsetRange(range)`.
  OffsetRange getOffsetRange(Range range) =>
      OffsetRange(getOffset(range.getStartPosition()),
          getOffset(range.getEndPosition()));

  /// 1:1: `getRange(offsetRange)`.
  Range getRange(OffsetRange offsetRange) => Range.fromPositions(
        getPosition(offsetRange.start),
        getPosition(offsetRange.endExclusive),
      );

  /// 1:1: `getTextLength(offsetRange)`.
  TextLength getTextLength(OffsetRange offsetRange) =>
      TextLength.ofRange(getRange(offsetRange));

  /// 1:1: `textLength`.
  TextLength get textLength {
    final List<int> starts = _starts;
    final int lineIdx = starts.length - 1;
    return TextLength(lineIdx, text.length - starts[lineIdx]);
  }

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) =>
      _ends[lineNumber - 1] - _starts[lineNumber - 1];
}

/// 1:1: `export abstract class AbstractText`.
abstract class AbstractText {
  String getValueOfRange(Range range);

  /// Number of lines. This is the pre-existing accessor of this port (used by
  /// `range_mapping.dart`); it equals upstream `length.lineCount + 1` for
  /// every implementation in this file.
  int get lineCount;

  TextLength get length;

  /// 1:1: `endPositionExclusive`.
  Position get endPositionExclusive => length.addToPosition(const Position(1, 1));

  /// 1:1: `lineRange`.
  LineRange get lineRange => length.toLineRange();

  /// 1:1: `getValue()`.
  String getValue() => getValueOfRange(length.toRange());

  /// 1:1: `getValueOfOffsetRange(range)`.
  String getValueOfOffsetRange(OffsetRange range) =>
      getValueOfRange(getTransformer().getRange(range));

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) =>
      getValueOfRange(Range(lineNumber, 1, lineNumber, maxSafeInteger)).length;

  PositionOffsetTransformer? _transformer;

  /// 1:1: `getTransformer()`.
  PositionOffsetTransformer getTransformer() {
    return _transformer ??= PositionOffsetTransformer(getValue());
  }

  /// 1:1: `getLineAt(lineNumber)`.
  String getLineAt(int lineNumber) =>
      getValueOfRange(Range(lineNumber, 1, lineNumber, maxSafeInteger));

  /// 1:1: `getLines()`.
  List<String> getLines() => _splitLines(getValue());

  /// 1:1: `getLinesOfRange(range)`.
  List<String> getLinesOfRange(LineRange range) => <String>[
        for (int line = range.startLineNumber;
            line < range.endLineNumberExclusive;
            line++)
          getLineAt(line),
      ];

  /// 1:1: `equals(other)`.
  bool equals(AbstractText other) {
    if (identical(this, other)) {
      return true;
    }
    return getValue() == other.getValue();
  }
}

/// 1:1: `export class LineBasedText extends AbstractText`.
class LineBasedText extends AbstractText {
  LineBasedText(this._getLineContent, this._lineCount) {
    if (!(_lineCount >= 1)) {
      throw ArgumentError('lineCount must be >= 1');
    }
  }

  final String Function(int lineNumber) _getLineContent;
  final int _lineCount;

  @override
  String getValueOfRange(Range range) {
    if (range.startLineNumber == range.endLineNumber) {
      return _getLineContent(range.startLineNumber)
          .substring(range.startColumn - 1, range.endColumn - 1);
    }
    final StringBuffer result = StringBuffer(
        _getLineContent(range.startLineNumber).substring(range.startColumn - 1));
    for (int i = range.startLineNumber + 1; i < range.endLineNumber; i++) {
      result
        ..write('\n')
        ..write(_getLineContent(i));
    }
    result
      ..write('\n')
      ..write(_getLineContent(range.endLineNumber)
          .substring(0, range.endColumn - 1));
    return result.toString();
  }

  @override
  int getLineLength(int lineNumber) => _getLineContent(lineNumber).length;

  @override
  int get lineCount => _lineCount;

  @override
  TextLength get length {
    final String lastLine = _getLineContent(_lineCount);
    return TextLength(_lineCount - 1, lastLine.length);
  }
}

/// 1:1: `export class ArrayText extends LineBasedText`.
class ArrayText extends LineBasedText {
  ArrayText(List<String> lines)
      : super((int lineNumber) => lines[lineNumber - 1], lines.length);
}

/// 1:1: `export class StringText extends AbstractText`.
class StringText extends AbstractText {
  StringText(this.value);

  final String value;

  late final PositionOffsetTransformer _t = PositionOffsetTransformer(value);

  @override
  String getValueOfRange(Range range) =>
      _t.getOffsetRange(range).substring(value);

  @override
  int get lineCount => _t.textLength.lineCount + 1;

  @override
  TextLength get length => _t.textLength;

  /// Upstream overrides `getTransformer()` to return the cached transformer.
  @override
  PositionOffsetTransformer getTransformer() => _t;
}
