// The narrow engine surface P1 needs for decorations.
//
// `EngineDecorationStore` must work against either a real `TextModel` or a test
// double, and the component layer must not import `TextModel` transitively
// unless P1 is actually active. This interface is that seam: two methods, both
// already on `ITextModel`.
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IModelDeltaDecoration;

/// The decoration members of `ITextModel` (model.ts).
abstract class EditorDecorationTarget {
  /// 1:1: `ITextModel.deltaDecorations`.
  List<String> deltaDecorations(
      List<String> oldDecorations, List<IModelDeltaDecoration> newDecorations);

  /// 1:1: `ITextModel.getDecorationRange`.
  Range? getDecorationRange(String decorationId);

  /// 1:1: `ITextModel.getVersionId`.
  ///
  /// Used to decide whether cached ranges are stale. Tracked ranges only change
  /// when the content version changes, so this is a sound invalidation key.
  int getVersionId();
}

/// [EditorDecorationTarget] backed by the ported `TextModel`.
class TextModelDecorationTarget implements EditorDecorationTarget {
  TextModelDecorationTarget(this._model);

  final dynamic _model;

  @override
  List<String> deltaDecorations(List<String> oldDecorations,
          List<IModelDeltaDecoration> newDecorations) =>
      (_model.deltaDecorations(oldDecorations, newDecorations) as List)
          .cast<String>();

  @override
  Range? getDecorationRange(String decorationId) =>
      _model.getDecorationRange(decorationId) as Range?;

  @override
  int getVersionId() => _model.getVersionId() as int;
}

/// The editing members of `ITextModel` (model.ts) that P1 needs.
///
/// Kept separate from [EditorDecorationTarget] because the undo-family methods
/// are only used by the edit path, and a caller that only paints decorations
/// should not have to provide them.
abstract class EditorEditTarget {
  /// 1:1: `ITextModel.pushEditOperations`.
  ///
  /// This is the only edit entry point that records an undo element, so the
  /// controller must use it (not `applyEdits`) for user edits.
  List<Object?>? pushEditOperations(
      List<Object?>? beforeCursorState,
      List<Object?> operations,
      Object? cursorStateComputer);

  /// 1:1: `ITextModel.canUndo`.
  bool canUndo();

  /// 1:1: `ITextModel.canRedo`.
  bool canRedo();

  /// 1:1: `ITextModel.undo`.
  ///
  /// Returns the completion future: the edit itself is applied synchronously,
  /// but the service releases its edit-stack lock asynchronously. A caller that
  /// issues another history operation immediately must await this first,
  /// otherwise the second operation sees the stack locked and becomes a no-op.
  Future<void>? undo();

  /// 1:1: `ITextModel.redo`. See [undo] for the locking contract.
  Future<void>? redo();

  /// 1:1: `ITextModel.pushStackElement`.
  ///
  /// Ends the current undo coalescing group, so the next edit starts a new one.
  void pushStackElement();

  /// Current document text.
  String getValue();
}

/// [EditorEditTarget] backed by the ported `TextModel`.
class TextModelEditTarget implements EditorEditTarget {
  TextModelEditTarget(this._model);

  final dynamic _model;

  @override
  List<Object?>? pushEditOperations(
          List<Object?>? beforeCursorState,
          List<Object?> operations,
          Object? cursorStateComputer) =>
      _model.pushEditOperations(
          beforeCursorState, operations, cursorStateComputer) as List<Object?>?;

  @override
  bool canUndo() => _model.canUndo() as bool;

  @override
  bool canRedo() => _model.canRedo() as bool;

  @override
  Future<void>? undo() => _model.undo() as Future<void>?;

  @override
  Future<void>? redo() => _model.redo() as Future<void>?;

  @override
  void pushStackElement() => _model.pushStackElement();

  @override
  String getValue() => _model.getValue() as String;
}
