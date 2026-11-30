// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/editStack.ts (451 lines).
// Translated 1:1. Do not refactor. (Upgraded from the earlier
// SingleModelEditStackData subset — it now uses the real core TextChange.)
//
// Adaptations: `ITextModel` (textModel.ts, not yet translated) is carried by
// the narrow abstract [EditStackModelHost] — textModel.dart's TextModel will
// implement it (TS `model._applyUndo` reads a TextModel-private member; the
// carrier makes it an abstract `applyUndo`). `ICursorStateComputer` is a
// function typedef. `URI.isUri` is the ported static. `nls.localize` is the
// ported nls.dart. `buffer` helpers come from the ported base/common/
// buffer.dart statics. `basename` from resources.dart (a `Uri` is a `URI`,
// so it flows through). `serialize(): ArrayBuffer` returns the byte list.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint8List;

import '../../../base/common/buffer.dart'
    show readUInt32BE_, readUInt8_, writeUInt32BE_, writeUInt8_;
import '../../../base/common/resources.dart' show basename;
import '../../../base/common/uri.dart' show URI;
import '../../../nls.dart' show localize;
import '../../../platform/undo_redo/common/undo_redo.dart'
    show
        IResourceUndoRedoElement,
        IUndoRedoElement,
        IUndoRedoServiceType,
        IWorkspaceUndoRedoElement,
        UndoRedoElementType,
        UndoRedoGroup;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../core/text_change.dart'
    show TextChange, compressConsecutiveTextChanges;
import '../model.dart' show EndOfLineSequence;
import '../text_model_edit_source.dart' show EditSources, TextModelEditSource;

String uriGetComparisonKey(URI resource) {
  return resource.toString();
}

/// 1:1: narrow carrier for `ITextModel` — editStack touches only these
/// members (textModel.dart's TextModel will implement this).
abstract class EditStackModelHost {
  URI get uri;
  int getAlternativeVersionId();
  String getEOL();
  void setEOL(int eol);
  void applyUndo(List<TextChange> changes, int beforeEOL, int beforeVersionId,
      List<Selection>? beforeCursorState);
  void applyRedo(List<TextChange> changes, int afterEOL, int afterVersionId,
      List<Selection>? afterCursorState);

  /// 1:1: `ITextModel.pushEditOperations` returns the inverse edit operations
  /// (editStack.ts consumes their `textChange`).
  List<IValidEditOperationCarrier> applyEdits(
      List<Object?> editOperations,
      bool computeUndoEdits,
      TextModelEditSource reason);
}

/// 1:1: `IUndoRedoDelegate`.
typedef IUndoRedoDelegate = Object? Function(MultiModelEditStackElement element);

/// 1:1: `ICursorStateComputer` (model.ts type alias) — the inverse edit
/// operation is carried by [IValidEditOperationCarrier].
typedef ICursorStateComputer = List<Selection>? Function(
    List<IValidEditOperationCarrier> inverseEditOperations);

/// 1:1: `IValidEditOperation` — `{ textChange }` carrier (model.ts erases the
/// interface; textModel.dart's applyEdits will produce these).
class IValidEditOperationCarrier {
  final TextChange textChange;

  /// 1:1: `IValidEditOperation.range` (the range of the edit *after* it was
  /// applied). Command cursor computation (`ReplaceCommand.computeCursorState`)
  /// reads `inverseEditOperations[0].range`; the original carrier only kept
  /// `textChange`, so the `range` gap is filled here (same object from
  /// `IReverseSingleEditOperation.range`).
  final Range? range;

  /// 1:1: `IValidEditOperation.identifier` (the TS interface keeps the
  /// originating operation identifier; snippetSession.insert/merge rely on it
  /// to distinguish its own edits from automatic whitespace edits).
  final Object? identifier;
  IValidEditOperationCarrier(this.textChange, [this.range, this.identifier]);
}

/// 1:1: `export class SingleModelEditStackData`.
class SingleModelEditStackData {
  final int beforeVersionId;
  int afterVersionId;
  final int beforeEOL;
  int afterEOL;
  final List<Selection>? beforeCursorState;
  List<Selection>? afterCursorState;
  List<TextChange> changes;

  SingleModelEditStackData(
      this.beforeVersionId,
      this.afterVersionId,
      this.beforeEOL,
      this.afterEOL,
      this.beforeCursorState,
      this.afterCursorState,
      this.changes);

  static SingleModelEditStackData create(
      EditStackModelHost model, List<Selection>? beforeCursorState) {
    final int alternativeVersionId = model.getAlternativeVersionId();
    final int eol = getModelEOL(model);
    return SingleModelEditStackData(
        alternativeVersionId,
        alternativeVersionId,
        eol,
        eol,
        beforeCursorState,
        beforeCursorState,
        <TextChange>[]);
  }

  void append(EditStackModelHost model, List<TextChange> textChanges,
      int afterEOL, int afterVersionId, List<Selection>? afterCursorState) {
    if (textChanges.isNotEmpty) {
      changes = compressConsecutiveTextChanges(changes, textChanges);
    }
    this.afterEOL = afterEOL;
    this.afterVersionId = afterVersionId;
    this.afterCursorState = afterCursorState;
  }

  static int _writeSelectionsSize(List<Selection>? selections) {
    return 4 + 4 * 4 * (selections != null ? selections.length : 0);
  }

  static int _writeSelections(
      Uint8List b, List<Selection>? selections, int offset) {
    int o = offset;
    writeUInt32BE_(b, selections != null ? selections.length : 0, o);
    o += 4;
    if (selections != null) {
      for (final Selection selection in selections) {
        writeUInt32BE_(b, selection.selectionStartLineNumber, o);
        o += 4;
        writeUInt32BE_(b, selection.selectionStartColumn, o);
        o += 4;
        writeUInt32BE_(b, selection.positionLineNumber, o);
        o += 4;
        writeUInt32BE_(b, selection.positionColumn, o);
        o += 4;
      }
    }
    return o;
  }

  static int _readSelections(Uint8List b, int offset, List<Selection> dest) {
    int o = offset;
    final int count = readUInt32BE_(b, o);
    o += 4;
    for (int i = 0; i < count; i++) {
      final int selectionStartLineNumber = readUInt32BE_(b, o);
      o += 4;
      final int selectionStartColumn = readUInt32BE_(b, o);
      o += 4;
      final int positionLineNumber = readUInt32BE_(b, o);
      o += 4;
      final int positionColumn = readUInt32BE_(b, o);
      o += 4;
      dest.add(Selection(selectionStartLineNumber, selectionStartColumn,
          positionLineNumber, positionColumn));
    }
    return o;
  }

  /// 1:1: `serialize(): ArrayBuffer` — Dart returns the byte payload.
  Uint8List serialize() {
    int necessarySize = (4 // beforeVersionId
        +
        4 // afterVersionId
        +
        1 // beforeEOL
        +
        1 // afterEOL
        +
        SingleModelEditStackData._writeSelectionsSize(beforeCursorState) +
        SingleModelEditStackData._writeSelectionsSize(afterCursorState) +
        4 // change count
        );
    for (final TextChange change in changes) {
      necessarySize += change.writeSize();
    }

    final Uint8List b = Uint8List(necessarySize);
    int offset = 0;
    writeUInt32BE_(b, beforeVersionId, offset);
    offset += 4;
    writeUInt32BE_(b, afterVersionId, offset);
    offset += 4;
    writeUInt8_(b, beforeEOL, offset);
    offset += 1;
    writeUInt8_(b, afterEOL, offset);
    offset += 1;
    offset =
        SingleModelEditStackData._writeSelections(b, beforeCursorState, offset);
    offset =
        SingleModelEditStackData._writeSelections(b, afterCursorState, offset);
    writeUInt32BE_(b, changes.length, offset);
    offset += 4;
    for (final TextChange change in changes) {
      offset = change.write(b, offset);
    }
    return b;
  }

  static SingleModelEditStackData deserialize(Uint8List source) {
    final Uint8List b = source;
    int offset = 0;
    final int beforeVersionId = readUInt32BE_(b, offset);
    offset += 4;
    final int afterVersionId = readUInt32BE_(b, offset);
    offset += 4;
    final int beforeEOL = readUInt8_(b, offset);
    offset += 1;
    final int afterEOL = readUInt8_(b, offset);
    offset += 1;
    final List<Selection> beforeCursorState = <Selection>[];
    offset =
        SingleModelEditStackData._readSelections(b, offset, beforeCursorState);
    final List<Selection> afterCursorState = <Selection>[];
    offset =
        SingleModelEditStackData._readSelections(b, offset, afterCursorState);
    final int changeCount = readUInt32BE_(b, offset);
    offset += 4;
    final List<TextChange> changes = <TextChange>[];
    for (int i = 0; i < changeCount; i++) {
      offset = TextChange.read(b, offset, changes);
    }
    return SingleModelEditStackData(beforeVersionId, afterVersionId, beforeEOL,
        afterEOL, beforeCursorState, afterCursorState, changes);
  }
}

/// 1:1: `export class SingleModelEditStackElement implements IResourceUndoRedoElement`.
class SingleModelEditStackElement implements IResourceUndoRedoElement {
  Object model; // 1:1: `ITextModel | URI`

  Object _data; // 1:1: `SingleModelEditStackData | Uint8List`

  final String label;
  final String code;

  SingleModelEditStackElement(this.label, this.code,
      EditStackModelHost model, List<Selection>? beforeCursorState)
      : model = model,
        _data = SingleModelEditStackData.create(model, beforeCursorState);

  /// 1:1: `get type(): UndoRedoElementType.Resource`.
  @override
  int get type => UndoRedoElementType.Resource;

  // 1:1: IResourceUndoRedoElement members (port declares async signatures).
  @override
  bool? get confirmBeforeUndo => null;

  @override
  Future<void>? undo() async {
    undoSync();
    return null;
  }

  @override
  Future<void>? redo() async {
    redoSync();
    return null;
  }

  /// 1:1: the sync body of TS `undo()`.
  void undoSync() {
    if (URI.isUri(model)) {
      // don't have a model
      throw StateError('Invalid SingleModelEditStackElement');
    }
    if (_data is SingleModelEditStackData) {
      _data = (_data as SingleModelEditStackData).serialize();
    }
    final SingleModelEditStackData data =
        SingleModelEditStackData.deserialize(_data as Uint8List);
    (model as EditStackModelHost).applyUndo(data.changes, data.beforeEOL,
        data.beforeVersionId, data.beforeCursorState);
  }

  /// 1:1: the sync body of TS `redo()`.
  void redoSync() {
    if (URI.isUri(model)) {
      // don't have a model
      throw StateError('Invalid SingleModelEditStackElement');
    }
    if (_data is SingleModelEditStackData) {
      _data = (_data as SingleModelEditStackData).serialize();
    }
    final SingleModelEditStackData data =
        SingleModelEditStackData.deserialize(_data as Uint8List);
    (model as EditStackModelHost).applyRedo(data.changes, data.afterEOL,
        data.afterVersionId, data.afterCursorState);
  }

  /// 1:1: `get resource(): URI`.
  URI get resource {
    if (URI.isUri(model)) {
      return model as URI;
    }
    return (model as EditStackModelHost).uri;
  }

  @override
  String toString() {
    final SingleModelEditStackData data = (_data is SingleModelEditStackData
        ? _data as SingleModelEditStackData
        : SingleModelEditStackData.deserialize(_data as Uint8List));
    return data.changes.map((TextChange change) => change.toString()).join(', ');
  }

  bool matchesResource(URI resource) {
    final URI uri =
        (URI.isUri(model) ? model as URI : (model as EditStackModelHost).uri);
    return (uri.toString() == resource.toString());
  }

  void setModel(Object model) {
    this.model = model;
  }

  bool canAppend(Object model) {
    return (identical(model, this.model) && _data is SingleModelEditStackData);
  }

  void append(EditStackModelHost model, List<TextChange> textChanges,
      int afterEOL, int afterVersionId, List<Selection>? afterCursorState) {
    if (_data is SingleModelEditStackData) {
      (_data as SingleModelEditStackData).append(
          model, textChanges, afterEOL, afterVersionId, afterCursorState);
    }
  }

  void close() {
    if (_data is SingleModelEditStackData) {
      _data = (_data as SingleModelEditStackData).serialize();
    }
  }

  void open() {
    if (_data is! SingleModelEditStackData) {
      _data = SingleModelEditStackData.deserialize(_data as Uint8List);
    }
  }

  int heapSize() {
    if (_data is SingleModelEditStackData) {
      _data = (_data as SingleModelEditStackData).serialize();
    }
    return (_data as Uint8List).length + 168 /* heap overhead */;
  }
}

/// 1:1: `export class MultiModelEditStackElement implements IWorkspaceUndoRedoElement`.
class MultiModelEditStackElement implements IWorkspaceUndoRedoElement {
  final String label;
  final String code;
  bool _isOpen;

  final List<SingleModelEditStackElement> _editStackElementsArr;
  final Map<String, SingleModelEditStackElement> _editStackElementsMap =
      <String, SingleModelEditStackElement>{};

  IUndoRedoDelegate? _delegate;

  /// 1:1: `readonly type = UndoRedoElementType.Workspace`.
  @override
  int get type => UndoRedoElementType.Workspace;

  /// 1:1: `get resources(): readonly URI[]`.
  List<URI> get resources => _editStackElementsArr
      .map((SingleModelEditStackElement e) => e.resource)
      .toList();

  MultiModelEditStackElement(this.label, this.code,
      List<SingleModelEditStackElement> editStackElements)
      : _isOpen = true,
        _editStackElementsArr = editStackElements.sublist(0) {
    for (final SingleModelEditStackElement editStackElement
        in _editStackElementsArr) {
      final String key = uriGetComparisonKey(editStackElement.resource);
      _editStackElementsMap[key] = editStackElement;
    }
    _delegate = null;
  }

  void setDelegate(IUndoRedoDelegate delegate) {
    _delegate = delegate;
  }

  Object? prepareUndoRedo() {
    final IUndoRedoDelegate? delegate = _delegate;
    if (delegate != null) {
      return delegate(this);
    }
    return null;
  }

  List<URI> getMissingModels() {
    final List<URI> result = <URI>[];
    for (final SingleModelEditStackElement editStackElement
        in _editStackElementsArr) {
      if (URI.isUri(editStackElement.model)) {
        result.add(editStackElement.model as URI);
      }
    }
    return result;
  }

  bool matchesResource(URI resource) {
    final String key = uriGetComparisonKey(resource);
    return (_editStackElementsMap.containsKey(key));
  }

  void setModel(Object model) {
    final String key = uriGetComparisonKey(
        URI.isUri(model) ? model as URI : (model as EditStackModelHost).uri);
    if (_editStackElementsMap.containsKey(key)) {
      _editStackElementsMap[key]!.setModel(model);
    }
  }

  bool canAppend(EditStackModelHost model) {
    if (!_isOpen) {
      return false;
    }
    final String key = uriGetComparisonKey(model.uri);
    if (_editStackElementsMap.containsKey(key)) {
      final SingleModelEditStackElement editStackElement =
          _editStackElementsMap[key]!;
      return editStackElement.canAppend(model);
    }
    return false;
  }

  void append(EditStackModelHost model, List<TextChange> textChanges,
      int afterEOL, int afterVersionId, List<Selection>? afterCursorState) {
    final String key = uriGetComparisonKey(model.uri);
    final SingleModelEditStackElement editStackElement =
        _editStackElementsMap[key]!;
    editStackElement.append(
        model, textChanges, afterEOL, afterVersionId, afterCursorState);
  }

  void close() {
    _isOpen = false;
  }

  void open() {
    // cannot reopen
  }

  @override
  bool? get confirmBeforeUndo => null;

  @override
  Future<void>? undo() async {
    undoSync();
    return null;
  }

  @override
  Future<void>? redo() async {
    redoSync();
    return null;
  }

  /// 1:1: the sync body of TS `undo()`.
  void undoSync() {
    _isOpen = false;

    for (final SingleModelEditStackElement editStackElement
        in _editStackElementsArr) {
      editStackElement.undoSync();
    }
  }

  /// 1:1: the sync body of TS `redo()`.
  void redoSync() {
    for (final SingleModelEditStackElement editStackElement
        in _editStackElementsArr) {
      editStackElement.redoSync();
    }
  }

  int heapSize(URI resource) {
    final String key = uriGetComparisonKey(resource);
    if (_editStackElementsMap.containsKey(key)) {
      final SingleModelEditStackElement editStackElement =
          _editStackElementsMap[key]!;
      return editStackElement.heapSize();
    }
    return 0;
  }

  List<SingleModelEditStackElement> split() {
    return _editStackElementsArr;
  }

  @override
  String toString() {
    final List<String> result = <String>[];
    for (final SingleModelEditStackElement editStackElement
        in _editStackElementsArr) {
      result.add(
          '${basename(editStackElement.resource)}: ${editStackElement}');
    }
    return '{${result.join(', ')}}';
  }
}

/// 1:1: `export type EditStackElement`.
typedef EditStackElement = Object;

int getModelEOL(EditStackModelHost model) {
  final String eol = model.getEOL();
  if (eol == '\n') {
    return EndOfLineSequence.LF;
  } else {
    return EndOfLineSequence.CRLF;
  }
}

bool isEditStackElement(IUndoRedoElement? element) {
  if (element == null) {
    return false;
  }
  return ((element is SingleModelEditStackElement) ||
      (element is MultiModelEditStackElement));
}

/// 1:1: `export class EditStack`.
class EditStack {
  final EditStackModelHost _model;
  final IUndoRedoServiceType _undoRedoService;

  EditStack(this._model, this._undoRedoService);

  void pushStackElement() {
    final IUndoRedoElement? lastElement =
        _undoRedoService.getLastElement(_model.uri);
    if (isEditStackElement(lastElement)) {
      (lastElement as dynamic).close();
    }
  }

  void popStackElement() {
    final IUndoRedoElement? lastElement =
        _undoRedoService.getLastElement(_model.uri);
    if (isEditStackElement(lastElement)) {
      (lastElement as dynamic).open();
    }
  }

  void clear() {
    _undoRedoService.removeElements(_model.uri);
  }

  Object _getOrCreateEditStackElement(
      List<Selection>? beforeCursorState, UndoRedoGroup? group) {
    final IUndoRedoElement? lastElement =
        _undoRedoService.getLastElement(_model.uri);
    if (isEditStackElement(lastElement) &&
        (lastElement as dynamic).canAppend(_model)) {
      return lastElement as Object;
    }
    final SingleModelEditStackElement newElement =
        SingleModelEditStackElement(localize('edit', 'Typing'),
            'undoredo.textBufferEdit', _model, beforeCursorState);
    _undoRedoService.pushElement(newElement, group);
    return newElement;
  }

  void pushEOL(int eol) {
    final Object editStackElement = _getOrCreateEditStackElement(null, null);
    _model.setEOL(eol);
    (editStackElement as dynamic).append(_model, <TextChange>[],
        getModelEOL(_model), _model.getAlternativeVersionId(), null);
  }

  List<Selection>? pushEditOperation(
      List<Selection>? beforeCursorState,
      List<Object?> editOperations,
      ICursorStateComputer? cursorStateComputer,
      [UndoRedoGroup? group,
      TextModelEditSource? reason]) {
    final TextModelEditSource actualReason =
        reason ?? EditSources.unknown(name: 'pushEditOperation');
    final Object editStackElement =
        _getOrCreateEditStackElement(beforeCursorState, group);
    final List<IValidEditOperationCarrier> inverseEditOperations =
        _model.applyEdits(editOperations, true, actualReason);
    final List<Selection>? afterCursorState = EditStack._computeCursorState(
        cursorStateComputer, inverseEditOperations);
    final List<Map<String, Object>> textChanges = inverseEditOperations
        .asMap()
        .entries
        .map((MapEntry<int, IValidEditOperationCarrier> entry) =>
            <String, Object>{'index': entry.key, 'textChange': entry.value.textChange})
        .toList();
    textChanges.sort((a, b) {
      final TextChange ta = a['textChange']! as TextChange;
      final TextChange tb = b['textChange']! as TextChange;
      if (ta.oldPosition == tb.oldPosition) {
        return (a['index'] as int) - (b['index'] as int);
      }
      return ta.oldPosition - tb.oldPosition;
    });
    (editStackElement as dynamic).append(
        _model,
        textChanges
            .map((Map<String, Object> op) => op['textChange']! as TextChange)
            .toList(),
        getModelEOL(_model),
        _model.getAlternativeVersionId(),
        afterCursorState);
    return afterCursorState;
  }

  static List<Selection>? _computeCursorState(
      ICursorStateComputer? cursorStateComputer,
      List<IValidEditOperationCarrier> inverseEditOperations) {
    try {
      return cursorStateComputer != null
          ? cursorStateComputer(inverseEditOperations)
          : null;
    } catch (e) {
      // 1:1: `onUnexpectedError(e)` — errors.ts pending full port.
      assert(() {
        // ignore: avoid_print
        print('Unexpected error: $e');
        return true;
      }());
      return null;
    }
  }
}
