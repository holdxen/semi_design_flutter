// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/test/browser/
// computeGhostText.test.ts
// Runtime truth: tool/ts2dart/_batch632_truth.cjs (real TS transpile+replay).
// `createTextModel` is replaced by a minimal headless model double preserving
// getValueInRange/getPositionAt semantics used by the test helper.
// ---------------------------------------------------------------------------

import '../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../inlineCompletions/browser/model/compute_ghost_text.dart' show computeGhostText;
import '../../../inlineCompletions/browser/model/single_text_edit_helpers.dart'
    show ITextModelForSingleTextEditHelpers;

class _TestModel implements ITextModelForSingleTextEditHelpers {
  _TestModel(this._text) : _lines = _text.split('\n');

  final String _text;
  final List<String> _lines;

  String getLineContent(int lineNumber) =>
      lineNumber >= 1 && lineNumber <= _lines.length
          ? _lines[lineNumber - 1]
          : '';

  @override
  String getValueInRange(Range range, [int? endOfLinePreference]) {
    if (range.startLineNumber == range.endLineNumber) {
      final String line = getLineContent(range.startLineNumber);
      return line.substring(
        range.startColumn - 1,
        range.endColumn - 1 > line.length ? line.length : range.endColumn - 1,
      );
    }
    final String start = getLineContent(range.startLineNumber)
        .substring(range.startColumn - 1);
    final StringBuffer buffer = StringBuffer(start);
    buffer.write('\n');
    for (int line = range.startLineNumber + 1;
        line < range.endLineNumber;
        line++) {
      buffer.write(getLineContent(line));
      buffer.write('\n');
    }
    final String endLine = getLineContent(range.endLineNumber);
    buffer.write(endLine.substring(
      0,
      range.endColumn - 1 > endLine.length ? endLine.length : range.endColumn - 1,
    ));
    return buffer.toString();
  }

  Position getPositionAt(int offset) {
    int line = 1;
    int column = 1;
    for (int i = 0; i < offset && i < _text.length; i++) {
      if (_text.codeUnitAt(i) == 10) {
        line++;
        column = 1;
      } else {
        column++;
      }
    }
    return Position(line, column);
  }
}

/// 1:1: `getOutput` test helper.
Object? getOutput(String text, String suggestion) {
  final int rangeStartOffset = text.indexOf('[');
  final int rangeEndOffset = text.indexOf(']') - 1;
  final String cleanedText = text.replaceFirst('[', '').replaceFirst(']', '');
  final _TestModel model = _TestModel(cleanedText);
  final Range range = Range.fromPositions(
    model.getPositionAt(rangeStartOffset),
    end: model.getPositionAt(rangeEndOffset),
  );
  final Map<String, Object?> result = <String, Object?>{};
  for (final String option in <String>['prefix', 'subword']) {
    result[option] = computeGhostText(
      TextReplacement(range, suggestion),
      model,
      option,
    )?.render(cleanedText, true);
  }
  final Set<Object?> values = result.values.toSet();
  if (values.length == 1) return values.first;
  return result;
}

void _check(String text, String suggestion, Object? expected) {
  final Object? actual = getOutput(text, suggestion);
  if (expected is Map) {
    final Map<String, Object?> map = (actual as Map).cast<String, Object?>();
    for (final MapEntry<Object?, Object?> entry in expected.entries) {
      final String key = entry.key as String;
      assert(map[key] == entry.value,
          '$text / $suggestion: $key expected ${entry.value}, got ${map[key]}');
    }
  } else {
    assert(actual == expected,
        '$text / $suggestion: expected $expected, got $actual');
  }
}

Map<String, Object?> _subword(String value) =>
    <String, Object?>{'prefix': null, 'subword': value};

void testBasic() {
  _check('[foo]baz', 'foobar', 'foo[bar]baz');
  _check('[aaa]aaa', 'aaaaaa', 'aaa[aaa]aaa');
  _check('[foo]baz', 'boobar', null);
  _check('[foo]foo', 'foofoo', 'foo[foo]foo');
  _check('foo[]', 'bar\nhello', 'foo[bar\nhello]');
}

void testEmptyGhostText() {
  _check('[foo]', 'foo', 'foo');
}

void testWhitespaceIndentation() {
  _check('[ foo]', 'foobar', ' foo[bar]');
  _check('[\tfoo]', 'foobar', '\tfoo[bar]');
  _check('[\t foo]', '\tfoobar', '\t foo[bar]');
  _check('[\tfoo]', '\t\tfoobar', _subword('\t[\t]foo[bar]'));
  _check('[\t]', '\t\tfoobar', '\t[\tfoobar]');
  _check('\t[]', '\t', '\t[\t]');
  _check('\t[\t]', '', '\t\t');
  _check('[ ]', 'return 1', ' [return 1]');
}

void testWhitespaceOutsideOfIndentation() {
  _check('bar[ foo]', 'foobar', null);
  _check('bar[\tfoo]', 'foobar', null);
}

void testUnsupportedCase() {
  _check('fo[o\n]', 'x\nbar', null);
}

void testNewLine() {
  _check('fo[o\n]', 'o\nbar', 'foo\n[bar]');
}

void testMultiPartDiffing() {
  _check('foo[()]', '(x);', _subword('foo([x])[;]'));
  _check('[\tfoo]', '\t\tfoobar', _subword('\t[\t]foo[bar]'));
  _check('[(y ===)]', '(y === 1) { f(); }',
      _subword('(y ===[ 1])[ { f(); }]'));
  _check('[(y ==)]', '(y === 1) { f(); }', _subword('(y ==[= 1])[ { f(); }]'));
}

void testMultiPartDiffing1() {
  _check('[if () ()]', 'if (1 == f()) ()', _subword('if ([1 == f()]) ()'));
}

void testMultiPartDiffing2() {
  _check('[)]', '())', _subword('[(])[)]'));
  _check('[))]', '(())', _subword('[((]))'));
}

void testParenthesisMatching() {
  _check('[console.log()]', 'console.log({ label: "(" })',
      _subword('console.log([{ label: "(" }])'));
}

void runAll() {
  testBasic();
  testEmptyGhostText();
  testWhitespaceIndentation();
  testWhitespaceOutsideOfIndentation();
  testUnsupportedCase();
  testNewLine();
  testMultiPartDiffing();
  testMultiPartDiffing1();
  testMultiPartDiffing2();
  testParenthesisMatching();
}
