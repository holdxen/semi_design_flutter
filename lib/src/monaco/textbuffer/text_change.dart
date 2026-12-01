// Port of vscode `src/vs/editor/common/core/textChange.ts`.
//
// 1:1 port. Two things live here:
//   * `TextChange` — one replacement expressed in both old and new coordinates,
//     plus its binary serialization (undo stack payloads).
//   * `compressConsecutiveTextChanges` — folds two consecutive edit batches into
//     one batch expressed against the *original* document. This is what makes
//     "type `a`, type `b`" undo as a single step.
//
// Dart differences:
//  * TS tuples `[TextChange, TextChange]` become Dart records with two
//    positional fields, destructured the same way.
//  * `Uint8Array` becomes `Uint8List`; the buffer helpers are local because the
//     port has no `base/common/buffer` yet (four tiny functions, inlined).
//  * `substr` → `substring` (identical for non-negative args, which is all this
//    code produces).

import 'dart:typed_data';

String _escapeNewLine(String str) =>
    str.replaceAll('\n', r'\n').replaceAll('\r', r'\r');

/// 1:1: `export class TextChange`.
class TextChange {
  const TextChange(this.oldPosition, this.oldText, this.newPosition,
      this.newText);

  final int oldPosition;
  final String oldText;
  final int newPosition;
  final String newText;

  int get oldLength => oldText.length;
  int get oldEnd => oldPosition + oldText.length;
  int get newLength => newText.length;
  int get newEnd => newPosition + newText.length;

  @override
  String toString() {
    if (oldText.isEmpty) {
      return '(insert@$oldPosition "${_escapeNewLine(newText)}")';
    }
    if (newText.isEmpty) {
      return '(delete@$oldPosition "${_escapeNewLine(oldText)}")';
    }
    return '(replace@$oldPosition "${_escapeNewLine(oldText)}" '
        'with "${_escapeNewLine(newText)}")';
  }

  static int _writeStringSize(String str) => 4 + 2 * str.length;

  static int _writeString(Uint8List b, String str, int offset) {
    final int len = str.length;
    _writeUInt32BE(b, len, offset);
    offset += 4;
    for (int i = 0; i < len; i++) {
      _writeUInt16LE(b, str.codeUnitAt(i), offset);
      offset += 2;
    }
    return offset;
  }

  static String _readString(Uint8List b, int offset) {
    final int len = _readUInt32BE(b, offset);
    offset += 4;
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < len; i++) {
      sb.writeCharCode(_readUInt16LE(b, offset));
      offset += 2;
    }
    return sb.toString();
  }

  /// 1:1: `writeSize()`.
  int writeSize() =>
      4 + // oldPosition
      4 + // newPosition
      _writeStringSize(oldText) +
      _writeStringSize(newText);

  /// 1:1: `write(b, offset)`.
  int write(Uint8List b, int offset) {
    _writeUInt32BE(b, oldPosition, offset);
    offset += 4;
    _writeUInt32BE(b, newPosition, offset);
    offset += 4;
    offset = _writeString(b, oldText, offset);
    offset = _writeString(b, newText, offset);
    return offset;
  }

  /// 1:1: `static read(b, offset, dest)`.
  static int read(Uint8List b, int offset, List<TextChange> dest) {
    final int oldPosition = _readUInt32BE(b, offset);
    offset += 4;
    final int newPosition = _readUInt32BE(b, offset);
    offset += 4;
    final String oldText = _readString(b, offset);
    offset += _writeStringSize(oldText);
    final String newText = _readString(b, offset);
    offset += _writeStringSize(newText);
    dest.add(TextChange(oldPosition, oldText, newPosition, newText));
    return offset;
  }
}

// --- minimal big/little-endian helpers (1:1 with base/common/buffer.ts) -----

void _writeUInt32BE(Uint8List b, int value, int offset) {
  b[offset] = (value >> 24) & 0xff;
  b[offset + 1] = (value >> 16) & 0xff;
  b[offset + 2] = (value >> 8) & 0xff;
  b[offset + 3] = value & 0xff;
}

int _readUInt32BE(Uint8List b, int offset) =>
    (b[offset] << 24) |
    (b[offset + 1] << 16) |
    (b[offset + 2] << 8) |
    b[offset + 3];

void _writeUInt16LE(Uint8List b, int value, int offset) {
  b[offset] = value & 0xff;
  b[offset + 1] = (value >> 8) & 0xff;
}

int _readUInt16LE(Uint8List b, int offset) =>
    b[offset] | (b[offset + 1] << 8);

/// 1:1: `compressConsecutiveTextChanges(prevEdits, currEdits)`.
List<TextChange> compressConsecutiveTextChanges(
    List<TextChange>? prevEdits, List<TextChange> currEdits) {
  if (prevEdits == null || prevEdits.isEmpty) return currEdits;
  return TextChangeCompressor(prevEdits, currEdits).compress();
}

/// 1:1: `class TextChangeCompressor`.
class TextChangeCompressor {
  TextChangeCompressor(this._prevEdits, this._currEdits)
      : _prevLen = _prevEdits.length,
        _currLen = _currEdits.length;

  final List<TextChange> _prevEdits;
  final List<TextChange> _currEdits;
  final int _prevLen;
  final int _currLen;

  int _prevDeltaOffset = 0;
  int _currDeltaOffset = 0;

  List<TextChange> compress() {
    final List<TextChange> result = <TextChange>[];
    int prevIndex = 0;
    int currIndex = 0;

    TextChange? prevEdit = _getPrev(prevIndex);
    TextChange? currEdit = _getCurr(currIndex);

    while (prevIndex < _prevLen || currIndex < _currLen) {
      if (prevEdit == null) {
        _acceptCurr(result, currEdit!);
        currEdit = _getCurr(++currIndex);
        continue;
      }

      if (currEdit == null) {
        _acceptPrev(result, prevEdit);
        prevEdit = _getPrev(++prevIndex);
        continue;
      }

      if (currEdit.oldEnd <= prevEdit.newPosition) {
        _acceptCurr(result, currEdit);
        currEdit = _getCurr(++currIndex);
        continue;
      }

      if (prevEdit.newEnd <= currEdit.oldPosition) {
        _acceptPrev(result, prevEdit);
        prevEdit = _getPrev(++prevIndex);
        continue;
      }

      if (currEdit.oldPosition < prevEdit.newPosition) {
        final (TextChange, TextChange) split = _splitCurr(
            currEdit, prevEdit.newPosition - currEdit.oldPosition);
        _acceptCurr(result, split.$1);
        currEdit = split.$2;
        continue;
      }

      if (prevEdit.newPosition < currEdit.oldPosition) {
        final (TextChange, TextChange) split = _splitPrev(
            prevEdit, currEdit.oldPosition - prevEdit.newPosition);
        _acceptPrev(result, split.$1);
        prevEdit = split.$2;
        continue;
      }

      // At this point, currEdit.oldPosition === prevEdit.newPosition
      final TextChange mergePrev;
      final TextChange mergeCurr;

      if (currEdit.oldEnd == prevEdit.newEnd) {
        mergePrev = prevEdit;
        mergeCurr = currEdit;
        prevEdit = _getPrev(++prevIndex);
        currEdit = _getCurr(++currIndex);
      } else if (currEdit.oldEnd < prevEdit.newEnd) {
        final (TextChange, TextChange) split =
            _splitPrev(prevEdit, currEdit.oldLength);
        mergePrev = split.$1;
        mergeCurr = currEdit;
        prevEdit = split.$2;
        currEdit = _getCurr(++currIndex);
      } else {
        final (TextChange, TextChange) split =
            _splitCurr(currEdit, prevEdit.newLength);
        mergePrev = prevEdit;
        mergeCurr = split.$1;
        prevEdit = _getPrev(++prevIndex);
        currEdit = split.$2;
      }

      result.add(TextChange(mergePrev.oldPosition, mergePrev.oldText,
          mergeCurr.newPosition, mergeCurr.newText));
      _prevDeltaOffset += mergePrev.newLength - mergePrev.oldLength;
      _currDeltaOffset += mergeCurr.newLength - mergeCurr.oldLength;
    }

    final List<TextChange> merged = _merge(result);
    return _removeNoOps(merged);
  }

  void _acceptCurr(List<TextChange> result, TextChange currEdit) {
    result.add(_rebaseCurr(_prevDeltaOffset, currEdit));
    _currDeltaOffset += currEdit.newLength - currEdit.oldLength;
  }

  void _acceptPrev(List<TextChange> result, TextChange prevEdit) {
    result.add(_rebasePrev(_currDeltaOffset, prevEdit));
    _prevDeltaOffset += prevEdit.newLength - prevEdit.oldLength;
  }

  TextChange? _getCurr(int currIndex) =>
      currIndex < _currLen ? _currEdits[currIndex] : null;

  TextChange? _getPrev(int prevIndex) =>
      prevIndex < _prevLen ? _prevEdits[prevIndex] : null;

  static TextChange _rebaseCurr(int prevDeltaOffset, TextChange currEdit) =>
      TextChange(currEdit.oldPosition - prevDeltaOffset, currEdit.oldText,
          currEdit.newPosition, currEdit.newText);

  static TextChange _rebasePrev(int currDeltaOffset, TextChange prevEdit) =>
      TextChange(prevEdit.oldPosition, prevEdit.oldText,
          prevEdit.newPosition + currDeltaOffset, prevEdit.newText);

  static (TextChange, TextChange) _splitPrev(TextChange edit, int offset) {
    final String preText = edit.newText.substring(0, offset);
    final String postText = edit.newText.substring(offset);
    return (
      TextChange(edit.oldPosition, edit.oldText, edit.newPosition, preText),
      TextChange(edit.oldEnd, '', edit.newPosition + offset, postText),
    );
  }

  static (TextChange, TextChange) _splitCurr(TextChange edit, int offset) {
    final String preText = edit.oldText.substring(0, offset);
    final String postText = edit.oldText.substring(offset);
    return (
      TextChange(edit.oldPosition, preText, edit.newPosition, edit.newText),
      TextChange(edit.oldPosition + offset, postText, edit.newEnd, ''),
    );
  }

  static List<TextChange> _merge(List<TextChange> edits) {
    if (edits.isEmpty) return edits;

    final List<TextChange> result = <TextChange>[];
    TextChange prev = edits[0];
    for (int i = 1; i < edits.length; i++) {
      final TextChange curr = edits[i];
      if (prev.oldEnd == curr.oldPosition) {
        // Merge into `prev`.
        prev = TextChange(prev.oldPosition, prev.oldText + curr.oldText,
            prev.newPosition, prev.newText + curr.newText);
      } else {
        result.add(prev);
        prev = curr;
      }
    }
    result.add(prev);
    return result;
  }

  static List<TextChange> _removeNoOps(List<TextChange> edits) {
    if (edits.isEmpty) return edits;
    final List<TextChange> result = <TextChange>[];
    for (final TextChange edit in edits) {
      if (edit.oldText == edit.newText) continue;
      result.add(edit);
    }
    return result;
  }
}
