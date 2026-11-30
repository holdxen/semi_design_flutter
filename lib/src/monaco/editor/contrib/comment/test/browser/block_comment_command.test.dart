// Generated 1:1 from blockCommentCommand.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../../common/core/edit_operation.dart'
    show ISingleEditOperation;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../common/core/selection.dart' show Selection;
import '../../browser/block_comment_command.dart'
    show
        BlockCommentCommand,
        IEditOperationBuilderForBlockComment,
        ILanguageConfigurationServiceForBlockComment,
        ITextModelForBlockComment;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) =>
    (records[currentCase] ??= <Object?>[]).add(entry);
void _check(Object? a, Object? b) =>
    _add(<Object?>['eq', a.toString(), b.toString()]);
void _checkJson(Object? a, Object? b) =>
    _add(<Object?>['json', jsonEncode(a), jsonEncode(b)]);

class _Tokenization {
  void tokenizeIfCheap(int lineNumber) {}
}

class _FakeModel implements ITextModelForBlockComment {
  _FakeModel(List<String> lines) : lines = lines.toList();
  final List<String> lines;
  @override
  final Object tokenization = _Tokenization();
  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'commentMode';
  List<String> getLinesContent() => lines.toList();
}

class _Comments {
  final String blockCommentStartToken = '<0';
  final String blockCommentEndToken = '0>';
}

class _Config {
  final _Comments comments = _Comments();
}

class _ConfigService implements ILanguageConfigurationServiceForBlockComment {
  @override
  Object getLanguageConfiguration(String languageId) => _Config();
}

class _Inverse {
  _Inverse(this.range, this.text);
  final Range range;
  final String? text;
}

class _Helper {
  _Helper(this.inverse);
  final List<Object?> inverse;
  List<Object?> getInverseEditOperations() => inverse;
}

Position _positionAfter(int line, int column, String text) {
  final List<String> parts = text.split('\n');
  if (parts.length == 1) return Position(line, column + text.length);
  return Position(line + parts.length - 1, parts.last.length + 1);
}

List<Object?> _applyEdits(
    _FakeModel model, List<ISingleEditOperation> ops) {
  final List<ISingleEditOperation> sorted = ops.toList()
    ..sort((ISingleEditOperation a, ISingleEditOperation b) {
      final IRange ra = a.range;
      final IRange rb = b.range;
      if (ra.startLineNumber != rb.startLineNumber) {
        return rb.startLineNumber - ra.startLineNumber;
      }
      return rb.startColumn - ra.startColumn;
    });
  final List<Object?> inverse = <Object?>[];
  for (final ISingleEditOperation op in sorted) {
    final IRange r = op.range;
    final int startLine = r.startLineNumber - 1;
    final int startCol = r.startColumn - 1;
    final int endLine = r.endLineNumber - 1;
    final int endCol = r.endColumn - 1;
    final String before = model.lines[startLine].substring(0, startCol);
    String oldText = '';
    if (startLine == endLine) {
      oldText = model.lines[startLine].substring(startCol, endCol);
    } else {
      oldText = model.lines[startLine].substring(startCol);
      for (int i = startLine + 1; i < endLine; i++) {
        oldText += '\n' + model.lines[i];
      }
      oldText += '\n' + model.lines[endLine].substring(0, endCol);
    }
    final String after = model.lines[endLine].substring(endCol);
    final String newText = op.text ?? '';
    final List<String> replacement = newText.split('\n');
    replacement[replacement.length - 1] += after;
    model.lines
      ..removeRange(startLine, endLine + 1)
      ..insertAll(startLine, <String>[before + replacement[0], ...replacement.skip(1)]);
    final Position end =
        _positionAfter(r.startLineNumber, r.startColumn, newText);
    inverse.add(_Inverse(
      Range(r.startLineNumber, r.startColumn, end.lineNumber, end.column),
      oldText,
    ));
  }
  return inverse;
}

void _testBlockCommentCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, [
  bool insertSpace = true,
]) {
  final _FakeModel model = _FakeModel(lines);
  final BlockCommentCommand command =
      BlockCommentCommand(selection, insertSpace, _ConfigService());
  final List<ISingleEditOperation> ops = <ISingleEditOperation>[];
  command.getEditOperations(model, _Builder(ops));
  final List<Object?> inverse = _applyEdits(model, ops);
  _checkJson(model.getLinesContent(), expectedLines);
  final Selection actual =
      command.computeCursorState(model, _Helper(inverse));
  _check(actual.toString(), expectedSelection.toString());
}

class _Builder implements IEditOperationBuilderForBlockComment {
  _Builder(this.ops);
  final List<ISingleEditOperation> ops;
  @override
  void addTrackedEditOperation(IRange range, String? text) {
    ops.add(ISingleEditOperation(range, text));
  }
}

void test_00() {
  currentCase = 'Editor Contrib - Block Comment Command :: empty selection wraps itself';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 3, 1, 3),
    <String>["fi<0  0>rst", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 6),
  );
}

void test_01() {
  currentCase = 'Editor Contrib - Block Comment Command :: invisible selection ignored';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(2, 1, 1, 1),
    <String>["<0 first", " 0>\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 4, 2, 1),
  );
}

void test_02() {
  currentCase = 'Editor Contrib - Block Comment Command :: bug9511';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 1),
    <String>["<0 first 0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 4, 1, 9),
  );
  _testBlockCommentCommand(
    <String>["<0first0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 8, 1, 3),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 1, 6),
  );
}

void test_03() {
  currentCase = 'Editor Contrib - Block Comment Command :: one line selection';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 3),
    <String>["fi<0 rst 0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 9),
  );
}

void test_04() {
  currentCase = 'Editor Contrib - Block Comment Command :: one line selection toggle';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 3),
    <String>["fi<0 rst 0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 6, 1, 9),
  );
  _testBlockCommentCommand(
    <String>["fi<0rst0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 8, 1, 5),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 3, 1, 6),
  );
  _testBlockCommentCommand(
    <String>["<0 first 0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 10, 1, 1),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 1, 6),
  );
  _testBlockCommentCommand(
    <String>["<0 first0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 9, 1, 1),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 1, 6),
  );
  _testBlockCommentCommand(
    <String>["<0first 0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 9, 1, 1),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 1, 6),
  );
  _testBlockCommentCommand(
    <String>["fi<0rst0>", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 8, 1, 5),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 3, 1, 6),
  );
}

void test_05() {
  currentCase = 'Editor Contrib - Block Comment Command :: multi line selection';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 1),
    <String>["<0 first", "\tse 0>cond line", "third line", "fourth line", "fifth"],
    Selection(1, 4, 2, 4),
  );
}

void test_06() {
  currentCase = 'Editor Contrib - Block Comment Command :: multi line selection toggle';
  _testBlockCommentCommand(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 1),
    <String>["<0 first", "\tse 0>cond line", "third line", "fourth line", "fifth"],
    Selection(1, 4, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["<0first", "\tse0>cond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 3),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["<0 first", "\tse0>cond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 3),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["<0first", "\tse 0>cond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 3),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["<0 first", "\tse 0>cond line", "third line", "fourth line", "fifth"],
    Selection(2, 4, 1, 3),
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    Selection(1, 1, 2, 4),
  );
}

void test_07() {
  currentCase = 'Editor Contrib - Block Comment Command :: fuzzy removes';
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 5, 1, 7),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 5, 1, 6),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 5, 1, 5),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 5, 1, 11),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 1, 1, 11),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
  _testBlockCommentCommand(
    <String>["asd <0 qwe", "asd 0> qwe"],
    Selection(2, 7, 1, 11),
    <String>["asd qwe", "asd qwe"],
    Selection(1, 5, 2, 4),
  );
}

void test_08() {
  currentCase = 'Editor Contrib - Block Comment Command :: bug #30358';
  _testBlockCommentCommand(
    <String>["<0 start 0> middle end"],
    Selection(1, 20, 1, 23),
    <String>["<0 start 0> middle <0 end 0>"],
    Selection(1, 23, 1, 26),
  );
  _testBlockCommentCommand(
    <String>["<0 start 0> middle <0 end 0>"],
    Selection(1, 13, 1, 19),
    <String>["<0 start 0> <0 middle 0> <0 end 0>"],
    Selection(1, 16, 1, 22),
  );
}

void test_09() {
  currentCase = 'Editor Contrib - Block Comment Command :: issue #34618';
  _testBlockCommentCommand(
    <String>["<0  0> middle end"],
    Selection(1, 4, 1, 4),
    <String>[" middle end"],
    Selection(1, 1, 1, 1),
  );
}

void test_10() {
  currentCase = 'Editor Contrib - Block Comment Command :: insertSpace false';
  _testBlockCommentCommand(
    <String>["some text"],
    Selection(1, 1, 1, 5),
    <String>["<0some0> text"],
    Selection(1, 3, 1, 7),
    false,
  );
}

void test_11() {
  currentCase = 'Editor Contrib - Block Comment Command :: insertSpace false does not remove space';
  _testBlockCommentCommand(
    <String>["<0 some 0> text"],
    Selection(1, 4, 1, 8),
    <String>[" some  text"],
    Selection(1, 1, 1, 7),
    false,
  );
}

void runAll() {
  test_00();
  test_01();
  test_02();
  test_03();
  test_04();
  test_05();
  test_06();
  test_07();
  test_08();
  test_09();
  test_10();
  test_11();
}
