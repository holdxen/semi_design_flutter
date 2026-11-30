// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/languages/defaultDocumentColorsComputer.test.ts
// @bfbf12b — all thirteen cases preserved.
// ---------------------------------------------------------------------------

import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/languages/default_document_colors_computer.dart'
    show
        IColor,
        IColorInformation,
        IDocumentColorComputerTarget,
        computeDefaultDocumentColors;

class TestDocumentModel implements IDocumentColorComputerTarget {
  TestDocumentModel(this._content);
  final String _content;

  @override
  String getValue() => _content;

  @override
  IPosition positionAt(int offset) {
    final List<String> lines = _content.substring(0, offset).split('\n');
    return Position(lines.length, lines.last.length + 1);
  }

  @override
  Iterable<RegExpMatch> findMatches(RegExp regex) => regex.allMatches(_content);
}

List<IColorInformation> _compute(String content) =>
    computeDefaultDocumentColors(TestDocumentModel(content));

void _assertCount(String content, int expected, String msg) {
  final int actual = _compute(content).length;
  assert(actual == expected, '$msg: expected $expected, got $actual for "$content"');
}

void _assertCounts(List<String> contents, List<int> expected, String msg) {
  final List<int> actual = contents.map((String c) => _compute(c).length).toList();
  assert(_intEq(actual, expected), '$msg: expected $expected, got $actual');
}

bool _intEq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _assertColor(String content, num r, num g, num b, num a, String msg) {
  final List<IColorInformation> colors = _compute(content);
  assert(colors.length == 1, '$msg: expected 1 color, got ${colors.length}');
  final IColor color = colors.first.color;
  assert(color.red == r && color.green == g && color.blue == b && color.alpha == a,
      '$msg: expected ($r,$g,$b,$a), got (${color.red},${color.green},${color.blue},${color.alpha})');
}

/// 1:1: `test('Hex colors in strings should be detected')`
void testHexInStrings() =>
    _assertColor("const color = '#ff0000';", 1, 0, 0, 1, 'hex single quote');

/// 1:1: `test('Hex colors in double quotes should be detected')`
void testHexDoubleQuotes() =>
    _assertColor('const color = "#00ff00";', 0, 1, 0, 1, 'hex double quote');

/// 1:1: `test('Multiple hex colors in array should be detected')`
void testMultipleHex() {
  final String content = "const colors = ['#ff0000', '#00ff00', '#0000ff'];";
  _assertCount(content, 3, '3 hex');
  final List<IColorInformation> colors = _compute(content);
  final IColor c0 = colors[0].color;
  assert(c0.red == 1 && c0.green == 0 && c0.blue == 0, 'first red, got ${c0.red},${c0.green},${c0.blue}');
  final IColor c1 = colors[1].color;
  assert(c1.red == 0 && c1.green == 1 && c1.blue == 0, 'second green, got ${c1.red},${c1.green},${c1.blue}');
  final IColor c2 = colors[2].color;
  assert(c2.red == 0 && c2.green == 0 && c2.blue == 1, 'third blue, got ${c2.red},${c2.green},${c2.blue}');
}

/// 1:1: `test('Existing functionality should still work')`
void testExisting() {
  _assertCount("const color = ' #ff0000';", 1, 'space before');
  _assertCount('#ff0000', 1, 'line start');
  _assertCount('  #ff0000', 1, 'whitespace before');
}

/// 1:1: `test('issue #261765: hex-like identifiers are not detected as colors')`
void testIssue261765() {
  _assertCounts(
    <String>[
      'class MyClass {\n\t#add() {}\n}',
      '#add-mailbox',
      "const color = ' #add(';",
      '  #ffffff-suffix',
      '#add.call()',
      '#add:',
    ],
    <int>[0, 0, 0, 0, 0, 0],
    'hex-like',
  );
  _assertCounts(
    <String>[
      '#add', '#add;', '#add)', '#add,', '#add }', "'#add'", '"#add"', '#add\nnext',
    ],
    <int>[1, 1, 1, 1, 1, 1, 1, 1],
    'valid short hex',
  );
}

/// 1:1: `test('8-digit hex colors should also work')`
void test8DigitHex() =>
    _assertColor("const color = '#ff0000ff';", 1, 0, 0, 1, '8-digit hex');

/// 1:1: hsl tests
void testHsl() {
  for (final String c in <String>[
    'hsl(253, 100.00%, 47.10%)',
    'hsl(253, 100%, 47.10%)',
    'hsl(0, 83.60%, 47.80%)',
    'hsl(253.5, 100%, 50%)',
    'hsl(360.0, 50%, 50%)',
    'hsl(100.5, 50.5%, 50.5%)',
    'hsl(0.5, 50%, 50%)',
    'hsl(359.9, 100%, 50%)',
  ]) {
    _assertCount('const color = $c;', 1, 'hsl $c');
  }
  for (final String c in <String>[
    'hsla(253.5, 100%, 50%, 0.5)',
    'hsla(360.0, 50.5%, 50.5%, 1)',
    'hsla(0.5, 50%, 50%, 0.25)',
  ]) {
    _assertCount('const color = $c;', 1, 'hsla $c');
  }
  for (final String c in <String>[
    'hsl(253 100% 50%)',
    'hsl(253.5 100% 50%)',
    'hsla(253 100% 50% / 0.5)',
    'hsla(253.5 100% 50% / 0.5)',
    'hsla(253 100% 50% / 1)',
  ]) {
    _assertCount('const color = $c;', 1, 'hsl css4 $c');
  }
}

/// 1:1: `test('rgb and rgba with CSS Level 4 space-separated syntax should work')`
void testRgb() {
  for (final String c in <String>[
    'rgb(255 0 0)',
    'rgb(128 128 128)',
    'rgba(255 0 0 / 0.5)',
    'rgba(128 128 128 / 0.8)',
    'rgba(255 0 0 / 1)',
    'rgb(255, 0, 0)',
    'rgba(255, 0, 0, 0.5)',
  ]) {
    _assertCount('const color = $c;', 1, 'rgb $c');
  }
}

void runAll() {
  testHexInStrings();
  testHexDoubleQuotes();
  testMultipleHex();
  testExisting();
  testIssue261765();
  test8DigitHex();
  testHsl();
  testRgb();
}
