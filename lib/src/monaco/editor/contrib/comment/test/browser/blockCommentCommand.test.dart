// Generated 1:1 from blockCommentCommand.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../../common/core/editOperation.dart'
    show ISingleEditOperation;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../common/core/selection.dart' show Selection;
import '../../browser/blockCommentCommand.dart'
    show BlockCommentCommand, ILanguageConfigurationServiceForBlockComment;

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

class _FakeModel {
  _FakeModel(List<String> lines) : lines = lines.toList();
  final List<String> lines;
  final _Tokenization tokenization = _Tokenization();
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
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
      ..removeRange(startLine, endLine - startLine + 1)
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

class _Builder {
  _Builder(this.ops);
  final List<ISingleEditOperation> ops;
  void addTrackedEditOperation(IRange range, String? text) {
    ops.add(ISingleEditOperation(range, text));
  }
}

void test_00() {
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

void test_01() {
  currentCase = 'Editor Contrib - Block Comment Command :: insertSpace false';
  _testBlockCommentCommand(
    lines: string[],
    selection: Selection,
    expectedLines: string[],
    expectedSelection: Selection,
  );
  _testBlockCommentCommand(
    <String>["some text"],
    Selection(1, 1, 1, 5),
    <String>["<0some0> text"],
    Selection(1, 3, 1, 7),
  );
}

void test_02() {
  currentCase = 'Editor Contrib - Block Comment Command :: insertSpace false does not remove space';
  _testBlockCommentCommand(
    lines: string[],
    selection: Selection,
    expectedLines: string[],
    expectedSelection: Selection,
  );
  _testBlockCommentCommand(
    <String>["<0 some 0> text"],
    Selection(1, 4, 1, 8),
    <String>[" some  text"],
    Selection(1, 1, 1, 7),
  );
}

void runAll() {
  test_00();
  test_01();
  test_02();
}
