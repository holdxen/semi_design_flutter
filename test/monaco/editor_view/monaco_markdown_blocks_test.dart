import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';

const TextStyle _baseStyle = TextStyle(fontSize: 12, color: Color(0xFF202020));

TextSpan _parse(String source) =>
    parseMonacoMarkdown(source, baseStyle: _baseStyle) as TextSpan;

TextSpan _findSpan(TextSpan root, String text) => root.children!
    .whereType<TextSpan>()
    .singleWhere((span) => span.text == text);

void main() {
  test('fenced code omits fence and language and preserves literal lines', () {
    const String code = '  **raw**\n\n# still code\n> still code\n`raw`';
    final TextSpan span = _parse('Before\n\n```dart\n$code\n```\n\nAfter');

    expect(span.toPlainText(), 'Before\n\n$code\n\nAfter');
    final TextStyle style = _findSpan(span, code).style!;
    expect(style.fontFamily, 'monospace');
    expect(style.backgroundColor, _baseStyle.color!.withValues(alpha: 0.12));
    expect(_findSpan(span, 'After').style, _baseStyle);
  });

  test(
    'fences close with a matching marker and at least the opening length',
    () {
      const String code = '```\n~~~\n~~~~ more';
      final TextSpan span = _parse('~~~~ text\n$code\n~~~~~\nAfter');

      expect(span.toPlainText(), '$code\nAfter');
      expect(_findSpan(span, code).style!.fontFamily, 'monospace');
    },
  );

  test('an unclosed fence treats the rest of the documentation as code', () {
    final TextSpan span = _parse('```\n**literal**\n');

    expect(span.toPlainText(), '**literal**\n');
    expect(_findSpan(span, '**literal**\n').style!.fontFamily, 'monospace');
  });

  test('headings, quotes, and flat lists compose with inline formatting', () {
    final TextSpan span = _parse(
      '# Top ###\n### Detail\n> Quoted **bold**\n> second line\n'
      '- `code`\n+ *item*\n* last\n3. third\n4) fourth',
    );

    expect(
      span.toPlainText(),
      'Top\nDetail\n│ Quoted bold\n│ second line\n'
      '• code\n• item\n• last\n3. third\n4) fourth',
    );
    final TextStyle top = _findSpan(span, 'Top').style!;
    final TextStyle detail = _findSpan(span, 'Detail').style!;
    expect(top.fontWeight, FontWeight.bold);
    expect(top.fontSize, greaterThan(detail.fontSize!));
    expect(detail.fontSize, greaterThan(_baseStyle.fontSize!));
    expect(_findSpan(span, 'Quoted ').style!.fontStyle, FontStyle.italic);
    final TextStyle boldQuote = _findSpan(span, 'bold').style!;
    expect(boldQuote.fontStyle, FontStyle.italic);
    expect(boldQuote.fontWeight, FontWeight.bold);
    expect(_findSpan(span, 'code').style!.fontFamily, 'monospace');
    expect(_findSpan(span, 'item').style!.fontStyle, FontStyle.italic);
  });

  test('links underline the label and expose the URL as plain text', () {
    const String url = 'https://example.com/Item_(API)';
    final TextSpan span = _parse(
      'See [the **API**]($url) or ![image](icon.png).',
    );

    // `![image](icon.png)` is an `<img>` upstream (`renderImage`,
    // `markdownRenderer.ts:95-113`): it paints no text, so the image markup
    // contributes nothing to the span text (the hover widget extracts images
    // into their own rows via `_hoverImagesFor`).
    expect(span.toPlainText(), 'See the API ($url) or .');
    expect(_findSpan(span, 'the ').style!.decoration, TextDecoration.underline);
    final TextSpan label = _findSpan(span, 'API');
    expect(label.style!.decoration, TextDecoration.underline);
    expect(label.style!.fontWeight, FontWeight.bold);
    expect(label.recognizer, isNull);
    expect(_findSpan(span, ' ($url)').style, _baseStyle);
  });

  test(
    'normalizes line endings and preserves whitespace and multiline prose',
    () {
      final TextSpan span = _parse('\r\n**two\r\nlines**\r\n\r\n> quote\r\n');

      expect(span.toPlainText(), '\ntwo\nlines\n\n│ quote\n');
      expect(_findSpan(span, 'two\nlines').style!.fontWeight, FontWeight.bold);
    },
  );
}
