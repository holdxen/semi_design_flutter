// 1:1 replay of caretOperations.ts.
// Truth: tool/ts2dart/_batch493_truth.cjs -> batch493_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/commands/command_interfaces.dart'
    show
        IEditOperationBuilder,
        ILineTokensForCommand,
        ITextModelForCommand,
        ITokenizationForCommand;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/editor/contrib/caret_operations/browser/caret_operations.dart'
    show MoveCaretLeftAction, MoveCaretRightAction;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch493_truth.json').readAsStringSync())
        as Map<String, dynamic>);

List<int> _r(IRange r) =>
    <int>[r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];

class _Tokens implements ILineTokensForCommand {
  @override
  int findTokenIndexAtOffset(int offset) => 0;

  @override
  int getStandardTokenType(int tokenIndex) => 0;
}

class _Tokenization implements ITokenizationForCommand {
  @override
  bool hasAccurateTokensForLine(int lineNumber) => false;

  @override
  ILineTokensForCommand getLineTokens(int lineNumber) => _Tokens();
}

class _CommandModel implements ITextModelForCommand {
  _CommandModel(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  String getEOL() => '\n';

  @override
  String getValueInRange(IRange range) => lines[range.startLineNumber - 1]
      .substring(range.startColumn - 1, range.endColumn - 1);

  @override
  ITokenizationForCommand get tokenization => _Tokenization();
}

class _Builder implements IEditOperationBuilder {
  final List<Map<String, Object?>> edits = <Map<String, Object?>>[];

  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) {
    edits.add(<String, Object?>{'range': _r(range), 'text': text});
  }

  @override
  void addTrackedEditOperation(IRange range, String? text,
      [bool? forceMoveMarkers]) {
    addEditOperation(range, text, forceMoveMarkers);
  }

  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) => 'id';
}

class _Editor {
  _Editor(this.lines, this.selections);

  final List<String> lines;
  final List<Selection> selections;
  final List<Object?> calls = <Object?>[];

  bool hasModel() => true;
  Object getModel() => _CommandModel(lines);
  List<Selection> getSelections() => selections;

  void pushUndoStop() => calls.add('undoStop');

  void executeCommands(String id, List<Object> commands) {
    final _CommandModel model = _CommandModel(lines);
    final _Builder builder = _Builder();
    for (final Object command in commands) {
      (command as dynamic).getEditOperations(model, builder);
    }
    calls.add(<String, Object?>{'id': id, 'edits': builder.edits});
  }
}

class _Accessor implements ServicesAccessor {
  @override
  Object? get(Object id) => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  void check(String name, Object action, List<String> lines,
      List<Selection> selections) {
    final _Editor editor = _Editor(lines, selections);
    (action as dynamic).run(_Accessor(), editor, null);
    expect(editor.calls, expected[name], reason: name);
  }

  test('MoveCaretAction matches real TS truth', () {
    check('left', MoveCaretLeftAction(), <String>['abcdef'],
        <Selection>[Selection(1, 3, 1, 6)]);
    check('right', MoveCaretRightAction(), <String>['abcdef'],
        <Selection>[Selection(1, 3, 1, 6)]);
    check('multiple', MoveCaretLeftAction(), <String>['abcdef', 'xyz'],
        <Selection>[Selection(1, 2, 1, 4), Selection(2, 1, 2, 3)]);
    check('empty', MoveCaretLeftAction(), <String>['abcdef'],
        <Selection>[Selection(1, 3, 1, 3)]);
  });
}
