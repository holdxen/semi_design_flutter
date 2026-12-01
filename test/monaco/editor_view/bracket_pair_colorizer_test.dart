// 括号对着色：按嵌套深度分配颜色，配对括号同色，可增量失效。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_pair_colorizer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';

List<String> _lines(List<String> l) => l;

String Function(int) _reader(List<String> lines) => (int n) => lines[n - 1];

void main() {
  group('depth colorization', () {
    test('nested brackets get increasing, matched colors', () {
      final List<String> lines = _lines(<String>['{', '  [', '    (', '    )', '  ]', '}']);
      final BracketColorizer c = BracketColorizer();
      final String Function(int) read = _reader(lines);

      expect(c.colorsFor(1, read, totalLines: 6)[0], 0, reason: '{ 深度 0');
      expect(c.colorsFor(2, read, totalLines: 6)[2], 1, reason: '[');
      expect(c.colorsFor(3, read, totalLines: 6)[4], 2, reason: '(');
      expect(c.colorsFor(4, read, totalLines: 6)[4], 2, reason: ') 与 ( 同色');
      expect(c.colorsFor(5, read, totalLines: 6)[2], 1, reason: '] 与 [ 同色');
      expect(c.colorsFor(6, read, totalLines: 6)[0], 0, reason: '} 与 { 同色');
    });

    test('same-line nesting', () {
      final BracketColorizer c = BracketColorizer();
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['f({[()]})']), totalLines: 1);
      // f ( { [ ( ) ] } )
      expect(colors[1], 0); // (
      expect(colors[2], 1); // {
      expect(colors[3], 2); // [
      expect(colors[4], 3); // (
      expect(colors[5], 3); // )
      expect(colors[6], 2); // ]
      expect(colors[7], 1); // }
      expect(colors[8], 0); // )
    });

    test('an unmatched close is colored by current depth and does not throw', () {
      final BracketColorizer c = BracketColorizer();
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['})']), totalLines: 1);
      expect(colors.containsKey(0), isTrue);
      expect(colors.containsKey(1), isTrue);
    });

    test('invalidateFrom recomputes after an edit', () {
      final List<String> lines = <String>['(', ')'];
      final BracketColorizer c = BracketColorizer();
      expect(c.colorsFor(2, _reader(lines), totalLines: 2)[0], 0);

      // Edit line 1: `(` -> `[(` so the `)` line's bracket now sits at depth 1.
      lines[0] = '[(';
      c.invalidateFrom(1);
      expect(c.colorsFor(2, _reader(lines), totalLines: 2)[0], 1);
    });
  });

  group('applyBracketColors', () {
    test('overrides bracket foregrounds and keeps text contiguous', () {
      final int base = 0xFF000000;
      final List<int> palette = <int>[0xFFFF0000, 0xFF00FF00];
      final List<SyntaxSpan> spans = applyBracketColors(
        const <SyntaxSpan>[], // 无语法高亮，纯文本
        'a(b)c'.length,
        <int, int>{1: 0, 3: 0},
        palette,
        base,
      );

      // 覆盖整行、连续：
      expect(spans.first.start, 0);
      expect(spans.last.end, 5);
      // 括号字符用调色板红色，其余用 base。
      final int parenColor = spans
          .firstWhere((SyntaxSpan s) => s.start == 1)
          .foreground;
      expect(parenColor, palette[0]);
      final int textColor =
          spans.firstWhere((SyntaxSpan s) => s.start == 0).foreground;
      expect(textColor, base);
    });
  });
}