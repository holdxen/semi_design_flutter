// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/dnd/browser/dnd.ts (242 lines).
// Translated 1:1. Do not refactor.
// Adaptations: erased editor/services are dynamic carriers; the command and
// platform constant are injectable seams.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;

/// 1:1: `hasTriggerModifier`.
bool hasTriggerModifier(Object e) =>
    dndIsMacintosh ? (e as dynamic).altKey as bool : (e as dynamic).ctrlKey as bool;

/// Platform hook (TS reads `isMacintosh` at module load).
bool dndIsMacintosh = false;

/// 1:1: `DragAndDropCommand` seam (the real port is a separate file).
typedef DragAndDropCommandFactory = Object Function(
  Selection selection,
  Position position,
  bool copy,
);

DragAndDropCommandFactory createDragAndDropCommand = (
  Selection selection,
  Position position,
  bool copy,
) =>
    <String, Object?>{
      'selection': selection,
      'position': position,
      'copy': copy,
    };

/// 1:1: `DragAndDropController`.
class DragAndDropController extends Disposable {
  static const String ID = 'editor.contrib.dragAndDrop';

  static int get TRIGGER_KEY_VALUE =>
      dndIsMacintosh ? KeyCode.Alt : KeyCode.Ctrl;

  /// Replay seam: normalized current drag selection.
  String get dragSelectionForReplay {
    final Selection? s = _dragSelection;
    if (s == null) return 'null';
    return '${s.startLineNumber}:${s.startColumn}-${s.endLineNumber}:${s.endColumn}';
  }

  static DragAndDropController? get(dynamic editor) =>
      editor.getContribution(ID) as DragAndDropController?;

  DragAndDropController(this._editor) {
    _dndDecorationIds = _editor.createDecorationsCollection();
    register(_editor.onMouseDown((Object e) => _onEditorMouseDown(e)));
    register(_editor.onMouseUp((Object e) => _onEditorMouseUp(e)));
    register(_editor.onMouseDrag((Object e) => _onEditorMouseDrag(e)));
    register(_editor.onMouseDrop((Object e) => _onEditorMouseDrop(e)));
    register(_editor.onMouseDropCanceled(() => _onEditorMouseDropCanceled()));
    register(_editor.onKeyDown((Object e) => onEditorKeyDown(e)));
    register(_editor.onKeyUp((Object e) => onEditorKeyUp(e)));
    register(_editor.onDidBlurEditorWidget(() => onEditorBlur()));
    register(_editor.onDidBlurEditorText(() => onEditorBlur()));
    _mouseDown = false;
    _modifierPressed = false;
    _dragSelection = null;
  }

  final dynamic _editor;
  Selection? _dragSelection;
  late final dynamic _dndDecorationIds;
  bool _mouseDown = false;
  bool _modifierPressed = false;

  static const Object _decorationOptions = <String, Object?>{
    'description': 'dnd-target',
    'className': 'dnd-target',
  };

  void onEditorBlur() {
    _removeDecoration();
    _dragSelection = null;
    _mouseDown = false;
    _modifierPressed = false;
  }

  void onEditorKeyDown(Object e) {
    if (!(_editor.getOption(EditorOption.dragAndDrop) as bool) ||
        (_editor.getOption(EditorOption.columnSelection) as bool)) {
      return;
    }
    if (hasTriggerModifier(e)) _modifierPressed = true;
    if (_mouseDown && hasTriggerModifier(e)) {
      _editor.updateOptions(<String, Object?>{'mouseStyle': 'copy'});
    }
  }

  void onEditorKeyUp(Object e) {
    if (!(_editor.getOption(EditorOption.dragAndDrop) as bool) ||
        (_editor.getOption(EditorOption.columnSelection) as bool)) {
      return;
    }
    if (hasTriggerModifier(e)) _modifierPressed = false;
    if (_mouseDown && (e as dynamic).keyCode == TRIGGER_KEY_VALUE) {
      _editor.updateOptions(<String, Object?>{'mouseStyle': 'default'});
    }
  }

  void _onEditorMouseDown(Object mouseEvent) {
    _mouseDown = true;
  }

  void _onEditorMouseUp(Object mouseEvent) {
    _mouseDown = false;
    _editor.updateOptions(<String, Object?>{'mouseStyle': 'text'});
  }

  void _onEditorMouseDrag(Object mouseEvent) {
    final dynamic target = (mouseEvent as dynamic).target;
    if (_dragSelection == null) {
      final List<Selection> selections =
          (_editor.getSelections() as List<Selection>? ?? <Selection>[]);
      final List<Selection> possible = selections
          .where((Selection s) =>
              target.position != null && s.containsPosition(target.position as Position))
          .toList();
      if (possible.length == 1) {
        _dragSelection = possible[0];
      } else {
        return;
      }
    }
    if (hasTriggerModifier((mouseEvent as dynamic).event as Object)) {
      _editor.updateOptions(<String, Object?>{'mouseStyle': 'copy'});
    } else {
      _editor.updateOptions(<String, Object?>{'mouseStyle': 'default'});
    }
    if (target.position != null) {
      final Position pos = target.position as Position;
      if (_dragSelection!.containsPosition(pos)) {
        _removeDecoration();
      } else {
        showAt(pos);
      }
    }
  }

  void _onEditorMouseDropCanceled() {
    _editor.updateOptions(<String, Object?>{'mouseStyle': 'text'});
    _removeDecoration();
    _dragSelection = null;
    _mouseDown = false;
  }

  void _onEditorMouseDrop(Object mouseEvent) {
    final dynamic event = mouseEvent as dynamic;
    final dynamic target = event.target;
    final dynamic targetPosition = target == null ? null : (target as dynamic).position;
    if (target != null &&
        (_hitContent(target as Object) || _hitMargin(target)) &&
        targetPosition != null) {
      final Position newCursorPosition =
          Position(targetPosition.lineNumber as int, targetPosition.column as int);
      if (_dragSelection == null) {
        List<Selection>? newSelections;
        if (event.event.shiftKey as bool) {
          final Selection? primarySelection = _editor.getSelection() as Selection?;
          if (primarySelection != null) {
            newSelections = <Selection>[
              Selection(
                primarySelection.selectionStartLineNumber,
                primarySelection.selectionStartColumn,
                newCursorPosition.lineNumber,
                newCursorPosition.column,
              ),
            ];
          }
        } else {
          newSelections = (_editor.getSelections() as List<Selection>? ?? <Selection>[])
              .map((Selection selection) {
            if (selection.containsPosition(newCursorPosition)) {
              return Selection(
                newCursorPosition.lineNumber,
                newCursorPosition.column,
                newCursorPosition.lineNumber,
                newCursorPosition.column,
              );
            }
            return selection;
          }).toList();
        }
        _editor.setSelections(newSelections ?? <Selection>[], 'mouse', 3);
      } else if (!_dragSelection!.containsPosition(newCursorPosition) ||
          ((hasTriggerModifier(event.event as Object) || _modifierPressed) &&
              (_dragSelection!.getEndPosition().equals(newCursorPosition) ||
                  _dragSelection!.getStartPosition().equals(newCursorPosition)))) {
        _editor.pushUndoStop();
        _editor.executeCommand(
          ID,
          createDragAndDropCommand(
            _dragSelection!,
            newCursorPosition,
            hasTriggerModifier(event.event as Object) || _modifierPressed,
          ),
        );
        _editor.pushUndoStop();
      }
    }
    _editor.updateOptions(<String, Object?>{'mouseStyle': 'text'});
    _removeDecoration();
    _dragSelection = null;
    _mouseDown = false;
  }

  /// 1:1: `showAt(position)`.
  void showAt(Position position) {
    _dndDecorationIds.set(<Object?>[
      <String, Object?>{
        'range': Range(position.lineNumber, position.column,
            position.lineNumber, position.column),
        'options': _decorationOptions,
      },
    ]);
    _editor.revealPosition(position, 1);
  }

  void _removeDecoration() => _dndDecorationIds.clear();

  bool _hitContent(Object target) {
    final int type = (target as dynamic).type as int;
    return type == 1 || type == 2;
  }

  bool _hitMargin(Object target) {
    final int type = (target as dynamic).type as int;
    return type == 3 || type == 4 || type == 5;
  }

  @override
  void dispose() {
    _removeDecoration();
    _dragSelection = null;
    _mouseDown = false;
    _modifierPressed = false;
    super.dispose();
  }
}
