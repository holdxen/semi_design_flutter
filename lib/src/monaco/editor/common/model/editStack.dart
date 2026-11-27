// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/editStack.ts (SingleModelEditStackData
// subset). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint8List;

import '../core/selection.dart' show Selection;

/// 1:1: `TextChange` binary encoding subset.
class TextChange {
  TextChange(this.oldPosition, this.oldText, this.newPosition, this.newText);

  final int oldPosition;
  final String oldText;
  final int newPosition;
  final String newText;

  static int _stringSize(String s) => 4 + 2 * s.length;

  int writeSize() => 8 + _stringSize(oldText) + _stringSize(newText);

  static void _writeUInt32BE(Uint8List b, int v, int o) {
    b[o] = (v >> 24) & 255;
    b[o + 1] = (v >> 16) & 255;
    b[o + 2] = (v >> 8) & 255;
    b[o + 3] = v & 255;
  }

  static int _readUInt32BE(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static int _writeString(Uint8List b, String s, int o) {
    _writeUInt32BE(b, s.length, o);
    o += 4;
    for (int i = 0; i < s.length; i++) {
      final int code = s.codeUnitAt(i);
      b[o] = code & 255;
      b[o + 1] = (code >> 8) & 255;
      o += 2;
    }
    return o;
  }

  static String _readString(Uint8List b, int offset, List<int> next) {
    final int len = _readUInt32BE(b, offset);
    int o = offset + 4;
    final StringBuffer s = StringBuffer();
    for (int i = 0; i < len; i++) {
      s.writeCharCode(b[o] | (b[o + 1] << 8));
      o += 2;
    }
    next[0] = o;
    return s.toString();
  }

  int write(Uint8List b, int o) {
    _writeUInt32BE(b, oldPosition, o);
    o += 4;
    _writeUInt32BE(b, newPosition, o);
    o += 4;
    o = _writeString(b, oldText, o);
    o = _writeString(b, newText, o);
    return o;
  }

  static int read(Uint8List b, int o, List<TextChange> dest) {
    final int oldPosition = _readUInt32BE(b, o);
    o += 4;
    final int newPosition = _readUInt32BE(b, o);
    o += 4;
    final List<int> next = <int>[0];
    final String oldText = _readString(b, o, next);
    o = next[0];
    final String newText = _readString(b, o, next);
    o = next[0];
    dest.add(TextChange(oldPosition, oldText, newPosition, newText));
    return o;
  }
}

/// 1:1: `SingleModelEditStackData`.
class SingleModelEditStackData {
  SingleModelEditStackData(
    this.beforeVersionId,
    this.afterVersionId,
    this.beforeEOL,
    this.afterEOL,
    this.beforeCursorState,
    this.afterCursorState,
    this.changes,
  );

  final int beforeVersionId;
  int afterVersionId;
  final int beforeEOL;
  int afterEOL;
  final List<Selection>? beforeCursorState;
  List<Selection>? afterCursorState;
  List<TextChange> changes;

  static int _selectionsSize(List<Selection>? selections) =>
      4 + 4 * 4 * (selections?.length ?? 0);

  static int _writeSelections(
      Uint8List b, List<Selection>? selections, int o) {
    TextChange._writeUInt32BE(b, selections?.length ?? 0, o);
    o += 4;
    if (selections != null) {
      for (final Selection s in selections) {
        TextChange._writeUInt32BE(b, s.selectionStartLineNumber, o);
        o += 4;
        TextChange._writeUInt32BE(b, s.selectionStartColumn, o);
        o += 4;
        TextChange._writeUInt32BE(b, s.positionLineNumber, o);
        o += 4;
        TextChange._writeUInt32BE(b, s.positionColumn, o);
        o += 4;
      }
    }
    return o;
  }

  static int _readSelections(Uint8List b, int o, List<Selection> dest) {
    final int count = TextChange._readUInt32BE(b, o);
    o += 4;
    for (int i = 0; i < count; i++) {
      final int sl = TextChange._readUInt32BE(b, o);
      o += 4;
      final int sc = TextChange._readUInt32BE(b, o);
      o += 4;
      final int el = TextChange._readUInt32BE(b, o);
      o += 4;
      final int ec = TextChange._readUInt32BE(b, o);
      o += 4;
      dest.add(Selection(sl, sc, el, ec));
    }
    return o;
  }

  Uint8List serialize() {
    int necessarySize = 4 + 4 + 1 + 1 +
        _selectionsSize(beforeCursorState) +
        _selectionsSize(afterCursorState) +
        4;
    for (final TextChange change in changes) {
      necessarySize += change.writeSize();
    }
    final Uint8List b = Uint8List(necessarySize);
    int o = 0;
    TextChange._writeUInt32BE(b, beforeVersionId, o);
    o += 4;
    TextChange._writeUInt32BE(b, afterVersionId, o);
    o += 4;
    b[o] = beforeEOL;
    o += 1;
    b[o] = afterEOL;
    o += 1;
    o = _writeSelections(b, beforeCursorState, o);
    o = _writeSelections(b, afterCursorState, o);
    TextChange._writeUInt32BE(b, changes.length, o);
    o += 4;
    for (final TextChange change in changes) {
      o = change.write(b, o);
    }
    return b;
  }

  static SingleModelEditStackData deserialize(Uint8List source) {
    final Uint8List b = source;
    int o = 0;
    final int beforeVersionId = TextChange._readUInt32BE(b, o);
    o += 4;
    final int afterVersionId = TextChange._readUInt32BE(b, o);
    o += 4;
    final int beforeEOL = b[o];
    o += 1;
    final int afterEOL = b[o];
    o += 1;
    final List<Selection> beforeCursorState = <Selection>[];
    o = _readSelections(b, o, beforeCursorState);
    final List<Selection> afterCursorState = <Selection>[];
    o = _readSelections(b, o, afterCursorState);
    final int changeCount = TextChange._readUInt32BE(b, o);
    o += 4;
    final List<TextChange> changes = <TextChange>[];
    for (int i = 0; i < changeCount; i++) {
      o = TextChange.read(b, o, changes);
    }
    return SingleModelEditStackData(
      beforeVersionId,
      afterVersionId,
      beforeEOL,
      afterEOL,
      beforeCursorState,
      afterCursorState,
      changes,
    );
  }
}
