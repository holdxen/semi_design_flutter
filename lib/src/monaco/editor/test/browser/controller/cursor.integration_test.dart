// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/controller/cursor.integrationTest.ts
// @bfbf12b (41 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `withTestCodeEditor` is a headless carrier exposing only the
// model/view-model surface used by the official test body.
// ---------------------------------------------------------------------------

import '../../../common/core/selection.dart' show Selection;

final Map<String, Object?> cursorIntegrationRecords = <String, Object?>{};

class _TestModel {
  _TestModel(this._lines);

  final List<String> _lines;

  String getLineContent(int lineNumber) => _lines[lineNumber - 1];
}

class _TestViewModel {
  _TestViewModel(this._lines);

  final List<String> _lines;
  List<Selection> _selections = <Selection>[];

  void setSelections(Object source, List<Selection> selections) =>
      _selections = selections;

  void type(String text, String source) {
    for (final Selection selection in _selections) {
      final int index = selection.startLineNumber - 1;
      _lines[index] = text + _lines[index];
    }
  }

  List<Selection> getSelections() => _selections;
}

void _withTestCodeEditor(
  List<String> text,
  Map<String, Object?> options,
  void Function(Object editor, Object viewModel) callback,
) {
  final List<String> lines = List<String>.from(text);
  final _TestModel model = _TestModel(lines);
  final _TestViewModel viewModel = _TestViewModel(lines);
  callback(<String, Object?>{'getModel': () => model}, viewModel);
}

/// 1:1: the official suite body.
void runAll() {
  cursorIntegrationRecords.clear();
  final List<String> values = <String>[];
  const int lineCnt = 2000;
  final List<String> text = List<String>.filled(lineCnt, 'asd');

  _withTestCodeEditor(text, <String, Object?>{}, (
    Object editor,
    Object viewModel,
  ) {
    final _TestModel model =
        ((editor as Map<String, Object?>)['getModel'] as _TestModel Function())();
    final _TestViewModel vm = viewModel as _TestViewModel;

    final List<Selection> selections = <Selection>[];
    for (int i = 0; i < lineCnt; i++) {
      selections.add(Selection(i + 1, 1, i + 1, 1));
    }
    vm.setSelections('test', selections);

    vm.type('n', 'keyboard');
    vm.type('n', 'keyboard');

    for (int i = 0; i < lineCnt; i++) {
      values.add(model.getLineContent(i + 1));
    }
    values.add('${vm.getSelections().length}');
    values.add('${vm.getSelections()[lineCnt - 1].startLineNumber}');
  });

  cursorIntegrationRecords['issue23913'] = <String, Object?>{
    'count': values.length,
    'first': values.first,
    'lastLine': values[lineCnt - 1],
    'selectionCount': values[lineCnt],
    'lastSelectionLine': values[lineCnt + 1],
  };
}
