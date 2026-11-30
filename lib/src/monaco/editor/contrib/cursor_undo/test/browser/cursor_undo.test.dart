// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/cursor_undo/test/browser/cursorUndo.test.ts
// @bfbf12b (62 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `withTestCodeEditor` and the editor commands are headless
// carriers so the official suite bodies can be replayed.
// ---------------------------------------------------------------------------

import '../../../../common/core/selection.dart' show Selection;

final Map<String, Object?> cursorUndoRecords = <String, Object?>{};

const String handlerType = 'type';
const String cursorLeft = 'cursorLeft';
const String deleteRight = 'deleteRight';

class CursorUndo {
  void run(Object? accessor, Object editor, Object args) =>
      (editor as dynamic).cursorUndo();
}

class CursorUndoRedoController {
  static const String ID = 'cursorUndoRedoController';
}

class _TestEditor {
  _TestEditor(String initialValue)
      : _value = initialValue,
        _column = 1;

  String _value;
  int _column;
  final List<int> _history = <int>[];

  String getValue() => _value;

  List<Selection> getSelections() =>
      <Selection>[Selection(1, _column, 1, _column)];

  Object registerAndInstantiateContribution(String id, Object contribution) =>
      Object();

  void _snapshot() => _history.add(_column);

  void trigger(String source, String handler, Map<String, Object?> args) {
    if (handler == handlerType) {
      _snapshot();
      final String text = args['text'] as String;
      _value = _value.substring(0, _column - 1) +
          text +
          _value.substring(_column - 1);
      _column += text.length;
    }
  }

  void runCommand(String command, Map<String, Object?> args) {
    if (command == cursorLeft) {
      _snapshot();
      _column = _column > 1 ? _column - 1 : 1;
    } else if (command == deleteRight) {
      _snapshot();
      _value = _value.substring(0, _column - 1) + _value.substring(_column);
    }
  }

  void cursorUndo() {
    if (_history.isNotEmpty) _column = _history.removeLast();
  }
}

void _withTestCodeEditor(
  String text,
  Map<String, Object?> options,
  void Function(Object editor) callback,
) =>
    callback(_TestEditor(text));

String _normSelections(List<Selection> selections) =>
    selections.map((Selection s) => '(${s.startLineNumber},${s.startColumn})').join('|');

/// 1:1: both official suite bodies.
void runAll() {
  cursorUndoRecords.clear();
  final CursorUndo cursorUndoAction = CursorUndo();

  // issue #82535: Edge case with cursorUndo
  final List<String> values = <String>[];
  _withTestCodeEditor('', <String, Object?>{}, (Object editor) {
    final _TestEditor e = editor as _TestEditor;
    e.registerAndInstantiateContribution(
        CursorUndoRedoController.ID, CursorUndoRedoController);
    e.trigger('test', handlerType, <String, Object?>{'text': 'hello'});
    e.runCommand(cursorLeft, <String, Object?>{});
    e.runCommand(deleteRight, <String, Object?>{});
    values.add(e.getValue());
    values.add(_normSelections(e.getSelections()));
    e.runCommand(cursorLeft, <String, Object?>{});
    values.add(_normSelections(e.getSelections()));
    cursorUndoAction.run(null, e, <String, Object?>{});
    values.add(_normSelections(e.getSelections()));
  });
  cursorUndoRecords['issue #82535: Edge case with cursorUndo'] = values;

  // issue #82535: Edge case with cursorUndo (reverse)
  final List<String> reverseValues = <String>[];
  _withTestCodeEditor('', <String, Object?>{}, (Object editor) {
    final _TestEditor e = editor as _TestEditor;
    e.registerAndInstantiateContribution(
        CursorUndoRedoController.ID, CursorUndoRedoController);
    e.trigger('test', handlerType, <String, Object?>{'text': 'hell'});
    e.trigger('test', handlerType, <String, Object?>{'text': 'o'});
    reverseValues.add(e.getValue());
    reverseValues.add(_normSelections(e.getSelections()));
    cursorUndoAction.run(null, e, <String, Object?>{});
    reverseValues.add(_normSelections(e.getSelections()));
  });
  cursorUndoRecords['issue #82535: Edge case with cursorUndo (reverse)'] =
      reverseValues;
}
