import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';

void main() {
  test('parses inline code, bold, italic and line breaks', () {
    final InlineSpan span = parseMonacoMarkdown(
      'a `b` **c** *d*\ne',
      baseStyle: const TextStyle(fontSize: 12),
    );
    final List<InlineSpan> children = (span as TextSpan).children!;
    expect(children.map((InlineSpan s) => (s as TextSpan).text).join(),
        'a b c d\ne');
    final TextSpan code = children[1] as TextSpan;
    expect(code.style!.fontFamily, 'monospace');
    final TextSpan bold = children[3] as TextSpan;
    expect(bold.style!.fontWeight, FontWeight.bold);
    final TextSpan italic = children[5] as TextSpan;
    expect(italic.style!.fontStyle, FontStyle.italic);
  });

  test('unterminated markers stay literal', () {
    final InlineSpan span =
        parseMonacoMarkdown('**not closed', baseStyle: const TextStyle());
    expect((span as TextSpan).children!.single.toPlainText(), '**not closed');
  });
}
