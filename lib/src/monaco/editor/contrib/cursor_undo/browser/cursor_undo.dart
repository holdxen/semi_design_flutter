// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/cursor_undo/browser/cursorUndo.ts
// @bfbf12b (163 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased `IEditorContribution` is a local carrier; EditorAction
// and registration come from editorExtensionsContracts.dart.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../browser/editor_extensions_contracts.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        ServicesAccessor,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../../nls.dart' show localize2;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;

/// 1:1: `interface IEditorContribution` (erased carrier).
abstract class IEditorContribution {}

/// 1:1: `class CursorState` (module-private).
class CursorState {
  CursorState(this.selections);

  final List<Selection> selections;

  bool equals(CursorState other) {
    final int thisLen = selections.length;
    final int otherLen = other.selections.length;
    if (thisLen != otherLen) {
      return false;
    }
    for (int i = 0; i < thisLen; i++) {
      if (!selections[i].equalsSelection(other.selections[i])) {
        return false;
      }
    }
    return true;
  }
}

/// 1:1: `class StackElement` (module-private).
class StackElement {
  StackElement(this.cursorState, this.scrollTop, this.scrollLeft);

  final CursorState cursorState;
  final int scrollTop;
  final int scrollLeft;
}

/// 1:1: `export class CursorUndoRedoController`
class CursorUndoRedoController extends Disposable implements IEditorContribution {
  CursorUndoRedoController(this._editor) : super() {
    _isCursorUndoRedo = false;
    _undoStack = <StackElement>[];
    _redoStack = <StackElement>[];

    register((_editor as dynamic).onDidChangeModel((Object e) {
      _undoStack = <StackElement>[];
      _redoStack = <StackElement>[];
    }));
    register((_editor as dynamic).onDidChangeModelContent((Object e) {
      _undoStack = <StackElement>[];
      _redoStack = <StackElement>[];
    }));
    register((_editor as dynamic).onDidChangeCursorSelection((Object e) {
      if (_isCursorUndoRedo) {
        return;
      }
      if ((e as dynamic).oldSelections == null) {
        return;
      }
      if ((e as dynamic).oldModelVersionId != (e as dynamic).modelVersionId) {
        return;
      }
      final CursorState prevState =
          CursorState((e as dynamic).oldSelections as List<Selection>);
      final bool isEqualToLastUndoStack = _undoStack.isNotEmpty &&
          _undoStack[_undoStack.length - 1].cursorState.equals(prevState);
      if (!isEqualToLastUndoStack) {
        _undoStack.add(StackElement(prevState,
            (_editor as dynamic).getScrollTop() as int,
            (_editor as dynamic).getScrollLeft() as int));
        _redoStack = <StackElement>[];
        if (_undoStack.length > 50) {
          // keep the cursor undo stack bounded
          _undoStack.removeAt(0);
        }
      }
    }));
  }

  static const String ID = 'editor.contrib.cursorUndoRedoController';

  static CursorUndoRedoController? get(Object editor) =>
      (editor as dynamic).getContribution<CursorUndoRedoController>(ID)
          as CursorUndoRedoController?;

  final Object _editor;
  late bool _isCursorUndoRedo;
  late List<StackElement> _undoStack;
  late List<StackElement> _redoStack;

  void cursorUndo() {
    if (!((_editor as dynamic).hasModel() as bool) || _undoStack.isEmpty) {
      return;
    }

    _redoStack.add(StackElement(
        CursorState((_editor as dynamic).getSelections() as List<Selection>),
        (_editor as dynamic).getScrollTop() as int,
        (_editor as dynamic).getScrollLeft() as int));
    _applyState(_undoStack.removeLast());
  }

  void cursorRedo() {
    if (!((_editor as dynamic).hasModel() as bool) || _redoStack.isEmpty) {
      return;
    }

    _undoStack.add(StackElement(
        CursorState((_editor as dynamic).getSelections() as List<Selection>),
        (_editor as dynamic).getScrollTop() as int,
        (_editor as dynamic).getScrollLeft() as int));
    _applyState(_redoStack.removeLast());
  }

  void _applyState(StackElement stackElement) {
    _isCursorUndoRedo = true;
    (_editor as dynamic).setSelections(stackElement.cursorState.selections);
    (_editor as dynamic).setScrollPosition(<String, Object?>{
      'scrollTop': stackElement.scrollTop,
      'scrollLeft': stackElement.scrollLeft,
    });
    _isCursorUndoRedo = false;
  }
}

/// 1:1: `export class CursorUndo`
class CursorUndo extends EditorAction {
  @override
  String get id => 'cursorUndo';

  @override
  Object get label => localize2('cursor.undo', 'Cursor Undo');

  @override
  Object? get precondition => null;

  static Map<String, Object?> get _kbOpts => <String, Object?>{
        'kbExpr': EditorContextKeys.textInputFocus,
        'primary': KeyMod.CtrlCmd | KeyCode.KeyU,
        'weight': KeybindingWeight.EditorContrib,
      };

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    CursorUndoRedoController.get(editor)?.cursorUndo();
  }
}

/// 1:1: `export class CursorRedo`
class CursorRedo extends EditorAction {
  @override
  String get id => 'cursorRedo';

  @override
  Object get label => localize2('cursor.redo', 'Cursor Redo');

  @override
  Object? get precondition => null;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    CursorUndoRedoController.get(editor)?.cursorRedo();
  }
}

/// 1:1: module-level registrations (exposed as a function in Dart).
void registerCursorUndoActions() {
  // eager because it needs to listen to record cursor state ASAP
  registerEditorContribution(CursorUndoRedoController.ID,
      CursorUndoRedoController, EditorContributionInstantiation.Eager);
  registerEditorAction(CursorUndo);
  registerEditorAction(CursorRedo);
}
