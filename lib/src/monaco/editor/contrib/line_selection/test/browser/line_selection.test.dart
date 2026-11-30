// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/lineSelection/test/browser/lineSelection.test.ts
// Truth: tool/ts2dart/_batch557_truth.cjs -> batch557_truth.json
// ---------------------------------------------------------------------------

import 'dart:convert';
import 'dart:io';

import '../../../../../platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/cursor_common.dart'
    show
        CursorState,
        PartialCursorState,
        PartialModelCursorState,
        SelectionStartKind,
        SingleCursorState;
import '../../../lineSelection/browser/line_selection.dart' show ExpandLineSelectionAction;

class _Accessor implements ServicesAccessor {
  @override
  Object? get(ServiceIdentifier id) => null;
}

const List<String> _lines = <String>[
  '    \tMy First Line\t ',
  '\tMy Second Line',
  '    Third Line🐶',
  '',
  '1',
];

class _Model {
  void pushStackElement() {}
  int getLineCount() => _lines.length;
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;
}

class _ViewModel {
  _ViewModel() : _state = _stateAt(Position(1, 1));
  final _Model model = _Model();
  late SingleCursorState _state;

  static SingleCursorState _stateAt(Position p) => SingleCursorState(
        Range(p.lineNumber, p.column, p.lineNumber, p.column),
        SelectionStartKind.Simple,
        0,
        p,
        0,
      );

  List<CursorState> getCursorStates() =>
      <CursorState>[CursorState(_state, _state)];
  void setCursorStates(Object? source, int reason, List<PartialCursorState> states) =>
      _state = (states[0] as PartialModelCursorState).modelState;
  void revealAllCursors(Object? source, bool center) {}
}

class _Editor {
  _Editor() : _viewModel = _ViewModel();
  final _ViewModel _viewModel;
  bool hasModel() => true;
  Object getViewModel() => _viewModel;
  void setPosition(Position p) =>
      _viewModel._state = _ViewModel._stateAt(p);
  Selection getSelection() => _viewModel._state.selection;
}

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch557_truth.json').readAsStringSync())
        as Map<String, dynamic>);

/// 1:1 replay of the official `LineSelection` suite.
void runAll() {
  final Map<String, dynamic> truth = _truth();
  final List<dynamic> cases = truth['cases'] as List<dynamic>;
  final _Editor editor = _Editor();
  final ExpandLineSelectionAction action = ExpandLineSelectionAction();
  final _Accessor accessor = _Accessor();

  for (final dynamic raw in cases) {
    final String name = raw[0] as String;
    if (!name.startsWith('repeat')) {
      final int line = int.parse(name.split(':')[0]);
      final int column = int.parse(name.split(':')[1]);
      editor.setPosition(Position(line, column));
    }
    action.run(accessor, editor, null);
    final Selection selection = editor.getSelection();
    final String actual =
        '${selection.startLineNumber}:${selection.startColumn}-${selection.endLineNumber}:${selection.endColumn}';
    if (actual != raw[1]) {
      throw StateError('lineSelection $name: expected ${raw[1]}, got $actual');
    }
  }
}
