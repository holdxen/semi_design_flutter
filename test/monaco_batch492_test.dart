// 1:1 replay of transpose.ts.
// Truth: tool/ts2dart/_batch492_truth.cjs -> batch492_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/editor/common/commands/command_interfaces.dart'
    show IEditOperationBuilder, ILineTokensForCommand, ITextModelForCommand, ITokenizationForCommand;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/cursor_common.dart' show ICursorSimpleModel;
import '../lib/src/monaco/editor/contrib/caret_operations/browser/transpose.dart'
    show TransposeLettersAction;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch492_truth.json').readAsStringSync())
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

class _Model implements ICursorSimpleModel {
  _Model(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMinColumn(int lineNumber) => 1;

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) => 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      lines[lineNumber - 1].length + 1;

  @override
  Position normalizePosition(Position position, int affinity) => position;

  @override
  int getLineIndentColumn(int lineNumber) => 1;

  String getValueInRange(IRange range) => lines[range.startLineNumber - 1]
      .substring(range.startColumn - 1, range.endColumn - 1);
}

class _Editor {
  _Editor(this.lines, this.selections);

  final List<String> lines;
  final List<Selection> selections;
  final List<Object?> calls = <Object?>[];

  bool hasModel() => true;
  _Model getModel() => _Model(lines);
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

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  void check(String name, List<String> lines, List<Selection> selections) {
    final _Editor editor = _Editor(lines, selections);
    TransposeLettersAction().run(_FakeAccessor(), editor, null);
    expect(editor.calls, expected[name], reason: name);
  }

  test('TransposeLettersAction matches real TS truth', () {
    check('middle', <String>['abcd'], <Selection>[Selection(1, 3, 1, 3)]);
    check('end', <String>['abcd'], <Selection>[Selection(1, 5, 1, 5)]);
    check('beginning', <String>['abcd'], <Selection>[Selection(1, 1, 1, 1)]);
    check('secondAtLen2', <String>['ab'], <Selection>[Selection(1, 2, 1, 2)]);
    check('nonEmpty', <String>['abcd'], <Selection>[Selection(1, 2, 1, 4)]);
    check('multiple', <String>['abcd', 'xy'], <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
    ]);
  });
}

class _FakeAccessor implements ServicesAccessor {
  @override
  Object? get(Object id) => null;
}
