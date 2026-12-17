// Port of the single-model half of vscode `src/vs/editor/common/model/editStack.ts`.
//
// An undo element records one user-visible edit: the text changes it caused, the
// cursor state before and after, and the EOL/version on both sides. Consecutive
// typing *appends* to the same element (compressing the change list), which is
// why one undo removes a whole word typed without pausing.
//
// Ported:
//   * `SingleModelEditStackData` — the payload + its byte serialization.
//   * `SingleModelEditStackElement` — one element, with open/close/append.
//   * `EditStack` — the per-model stack and command manager.
//
// Not ported (out of scope for a single-document editor):
//   * `MultiModelEditStackElement` / `IUndoRedoDelegate` — workspace-level undo.
//   * `UndoRedoService`'s cross-resource bookkeeping, grouping, and confirmation
//     prompts. [EditStack] keeps a plain past/future pair instead.
//
// Dart differences:
//  * `ArrayBuffer` ↔ `Uint8List`; `Uint8Array` views are unnecessary here.
//  * `Selection` is the port's own type (see `selection.dart`).
//  * `instanceof` checks become a nullable `data` plus a `serialized` flag.

import 'dart:typed_data';

import 'selection.dart';
import 'text_change.dart';

/// 1:1: `export class SingleModelEditStackData`.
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

  /// 1:1: `static create(model, beforeCursorState)`.
  static SingleModelEditStackData create(
      int alternativeVersionId, int eol, List<Selection>? beforeCursorState) {
    return SingleModelEditStackData(
      alternativeVersionId,
      alternativeVersionId,
      eol,
      eol,
      beforeCursorState,
      beforeCursorState,
      <TextChange>[],
    );
  }

  final int beforeVersionId;
  int afterVersionId;
  final int beforeEOL;
  int afterEOL;
  final List<Selection>? beforeCursorState;
  List<Selection>? afterCursorState;
  List<TextChange> changes;

  /// 1:1: `append(model, textChanges, afterEOL, afterVersionId, afterCursorState)`.
  void append(
    List<TextChange> textChanges,
    int afterEOL,
    int afterVersionId,
    List<Selection>? afterCursorState,
  ) {
    if (textChanges.isNotEmpty) {
      changes = compressConsecutiveTextChanges(changes, textChanges);
    }
    this.afterEOL = afterEOL;
    this.afterVersionId = afterVersionId;
    this.afterCursorState = afterCursorState;
  }

  static int _writeSelectionsSize(List<Selection>? selections) =>
      4 + 4 * 4 * (selections?.length ?? 0);

  static int _writeSelections(
      Uint8List b, List<Selection>? selections, int offset) {
    _writeUInt32BE(b, selections?.length ?? 0, offset);
    offset += 4;
    if (selections != null) {
      for (final Selection selection in selections) {
        _writeUInt32BE(b, selection.selectionStartLineNumber, offset);
        offset += 4;
        _writeUInt32BE(b, selection.selectionStartColumn, offset);
        offset += 4;
        _writeUInt32BE(b, selection.positionLineNumber, offset);
        offset += 4;
        _writeUInt32BE(b, selection.positionColumn, offset);
        offset += 4;
      }
    }
    return offset;
  }

  static int _readSelections(
      Uint8List b, int offset, List<Selection> dest) {
    final int count = _readUInt32BE(b, offset);
    offset += 4;
    for (int i = 0; i < count; i++) {
      final int selectionStartLineNumber = _readUInt32BE(b, offset);
      offset += 4;
      final int selectionStartColumn = _readUInt32BE(b, offset);
      offset += 4;
      final int positionLineNumber = _readUInt32BE(b, offset);
      offset += 4;
      final int positionColumn = _readUInt32BE(b, offset);
      offset += 4;
      dest.add(Selection(selectionStartLineNumber, selectionStartColumn,
          positionLineNumber, positionColumn));
    }
    return offset;
  }

  /// 1:1: `serialize()`.
  Uint8List serialize() {
    int necessarySize = 4 + // beforeVersionId
        4 + // afterVersionId
        1 + // beforeEOL
        1 + // afterEOL
        _writeSelectionsSize(beforeCursorState) +
        _writeSelectionsSize(afterCursorState) +
        4; // change count
    for (final TextChange change in changes) {
      necessarySize += change.writeSize();
    }

    final Uint8List b = Uint8List(necessarySize);
    int offset = 0;
    _writeUInt32BE(b, beforeVersionId, offset);
    offset += 4;
    _writeUInt32BE(b, afterVersionId, offset);
    offset += 4;
    b[offset] = beforeEOL & 0xFF;
    offset += 1;
    b[offset] = afterEOL & 0xFF;
    offset += 1;
    offset = _writeSelections(b, beforeCursorState, offset);
    offset = _writeSelections(b, afterCursorState, offset);
    _writeUInt32BE(b, changes.length, offset);
    offset += 4;
    for (final TextChange change in changes) {
      offset = change.write(b, offset);
    }
    return b;
  }

  /// 1:1: `static deserialize(source)`.
  static SingleModelEditStackData deserialize(Uint8List b) {
    int offset = 0;
    final int beforeVersionId = _readUInt32BE(b, offset);
    offset += 4;
    final int afterVersionId = _readUInt32BE(b, offset);
    offset += 4;
    final int beforeEOL = b[offset++];
    final int afterEOL = b[offset++];
    final List<Selection> beforeCursorState = <Selection>[];
    offset = _readSelections(b, offset, beforeCursorState);
    final List<Selection> afterCursorState = <Selection>[];
    offset = _readSelections(b, offset, afterCursorState);
    final int changeCount = _readUInt32BE(b, offset);
    offset += 4;
    final List<TextChange> changes = <TextChange>[];
    for (int i = 0; i < changeCount; i++) {
      offset = TextChange.read(b, offset, changes);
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

  @override
  String toString() =>
      changes.map((TextChange c) => c.toString()).join(', ');
}

// Byte helpers, 1:1 with `base/common/buffer.ts`.
void _writeUInt32BE(Uint8List b, int value, int offset) {
  b[offset] = (value >> 24) & 0xFF;
  b[offset + 1] = (value >> 16) & 0xFF;
  b[offset + 2] = (value >> 8) & 0xFF;
  b[offset + 3] = value & 0xFF;
}

int _readUInt32BE(Uint8List b, int offset) =>
    (b[offset] << 24) |
    (b[offset + 1] << 16) |
    (b[offset + 2] << 8) |
    b[offset + 3];

/// 1:1: `export class SingleModelEditStackElement`.
///
/// `open()`/`close()` swap between the structured data and its bytes: while an
/// element can still be appended to it stays structured (so `compress` can run),
/// and it is serialized once it is finalized, which bounds memory for long
/// sessions.
class SingleModelEditStackElement {
  SingleModelEditStackElement(
      this.label, this.code, List<Selection>? beforeCursorState,
      {required int alternativeVersionId, required int eol})
      : _data = SingleModelEditStackData.create(
            alternativeVersionId, eol, beforeCursorState);

  final String label;
  final String code;

  SingleModelEditStackData? _data;
  Uint8List? _serialized;

  /// 1:1: `canAppend(model)`.
  ///
  /// True while the element is still open (structured), which is what makes
  /// consecutive typing fold into one undo step.
  bool canAppend() => _data != null;

  /// 1:1: `append(...)`.
  void append(
    List<TextChange> textChanges,
    int afterEOL,
    int afterVersionId,
    List<Selection>? afterCursorState,
  ) {
    _data?.append(textChanges, afterEOL, afterVersionId, afterCursorState);
  }

  /// 1:1: `close()`.
  void close() {
    final SingleModelEditStackData? data = _data;
    if (data != null) {
      _serialized = data.serialize();
      _data = null;
    }
  }

  /// 1:1: `open()`.
  void open() {
    final Uint8List? bytes = _serialized;
    if (bytes != null) {
      _data = SingleModelEditStackData.deserialize(bytes);
      _serialized = null;
    }
  }

  /// The payload, deserializing if needed.
  SingleModelEditStackData get data {
    final SingleModelEditStackData? open = _data;
    if (open != null) return open;
    return SingleModelEditStackData.deserialize(_serialized!);
  }

  /// 1:1: `toString()`.
  @override
  String toString() => data.toString();

  /// 1:1: `heapSize()`.
  int heapSize() {
    if (_data != null) close();
    return (_serialized?.length ?? 0) + 168; // heap overhead
  }
}

/// Applies an undo element's changes back to the document.
///
/// 1:1: the two `ITextModel` members `undo()`/`redo()` call.
abstract class UndoRedoModelHost {
  /// 1:1: `_applyUndo(changes, eol, resultingAlternativeVersionId, selection)`.
  void applyUndo(
      List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection);

  /// 1:1: `_applyRedo(changes, eol, resultingVersionId, selection)`.
  void applyRedo(
      List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection);
}

/// 1:1: `export class EditStack`.
///
/// The per-model undo/redo pair plus the "current group" that appends accumulate
/// into. A group is closed by [pushStackElement] (an edit boundary such as a
/// caret move into a different context) or by [popStackElement].
class EditStack {
  EditStack(this._model);

  final UndoRedoModelHost _model;

  final List<SingleModelEditStackElement> _past =
      <SingleModelEditStackElement>[];
  final List<SingleModelEditStackElement> _future =
      <SingleModelEditStackElement>[];

  SingleModelEditStackElement? _currentOpenStackElement;

  /// The version the stack expects; used to detect external edits.
  int? _lastVersionId;

  /// The EOL sequence the stack expects for a new element (see
  /// [SingleModelEditStackData.create]); updated by [setEOL] or passed
  /// explicitly to [getOrCreateEditStackElement].
  int _lastEOL = 0;

  /// Undo elements, oldest first.
  List<SingleModelEditStackElement> get past => List.unmodifiable(_past);

  /// Redo elements, oldest first.
  List<SingleModelEditStackElement> get future => List.unmodifiable(_future);

  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _future.isNotEmpty;

  /// 1:1: `getLastElement()`.
  SingleModelEditStackElement? getLastElement() {
    if (_past.isEmpty) return null;
    return _past[_past.length - 1];
  }

  /// 1:1: `pushElement(element, group)` (single-resource form).
  void pushElement(SingleModelEditStackElement element) {
    _past.add(element);
    _future.clear();
    _currentOpenStackElement = element;
  }

  /// 1:1: `pushStackElement()` — closes the current group.
  void pushStackElement() {
    final SingleModelEditStackElement? current = _currentOpenStackElement;
    if (current != null) {
      _currentOpenStackElement = null;
      current.close();
    }
  }

  /// 1:1: `popStackElement()` — reopens the current group so further edits
  /// append to it.
  void popStackElement() {
    final SingleModelEditStackElement? current = _currentOpenStackElement;
    if (current != null) {
      current.open();
    }
  }

  /// 1:1: `getOrCreateEditStackElement(beforeCursorState)`.
  ///
  /// Returns the open element, or creates one. This is the check that makes
  /// "type a, type b" one undo step.
  ///
  /// [alternativeVersionId] and [eol] are the model's *current* alternative
  /// version and `EndOfLineSequence`; they become the new element's
  /// `beforeVersionId`/`beforeEOL` (1:1 with Upstream
  /// `SingleModelEditStackData.create(model, beforeCursorState)`). Omitting them
  /// falls back to the last values tracked via [setVersionId] / [setEOL].
  SingleModelEditStackElement getOrCreateEditStackElement(
      List<Selection>? beforeCursorState,
      {int? alternativeVersionId, int? eol}) {
    final SingleModelEditStackElement? last = getLastElement();
    if (last != null && last.canAppend()) {
      return last;
    }

    final SingleModelEditStackElement newElement = SingleModelEditStackElement(
      'Typing',
      'undoredo.textBufferEdit',
      beforeCursorState,
      alternativeVersionId: alternativeVersionId ?? _lastVersionId ?? 0,
      eol: eol ?? _lastEOL,
    );
    pushElement(newElement);
    return newElement;
  }

  /// Records the alternative version the stack is tracking.
  void setVersionId(int alternativeVersionId) =>
      _lastVersionId = alternativeVersionId;

  /// Records the EOL sequence the stack is tracking.
  void setEOL(int eol) => _lastEOL = eol;

  /// 1:1: `undo()` — applies the top of the past stack, moving it to future.
  void undo() {
    if (_past.isEmpty) return;
    pushStackElement();

    final SingleModelEditStackElement element = _past.removeLast();
    _future.add(element);
    _lastVersionId = element._data?.beforeVersionId ??
        element.data.beforeVersionId;

    final SingleModelEditStackData data = element.data;
    _model.applyUndo(data.changes, data.beforeEOL, data.beforeVersionId,
        data.beforeCursorState);
  }

  /// 1:1: `redo()` — applies the top of the future stack, moving it to past.
  void redo() {
    if (_future.isEmpty) return;
    pushStackElement();

    final SingleModelEditStackElement element = _future.removeLast();
    _past.add(element);
    _lastVersionId = element.data.afterVersionId;

    final SingleModelEditStackData data = element.data;
    _model.applyRedo(data.changes, data.afterEOL, data.afterVersionId,
        data.afterCursorState);
  }

  /// 1:1: `removeElements(resource)` — drops the whole history.
  void clear() {
    _past.clear();
    _future.clear();
    _currentOpenStackElement = null;
  }
}
