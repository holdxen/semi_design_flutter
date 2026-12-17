import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';

// Expectations in this file are derived from upstream, not from the port:
// - `src/vs/base/common/marked/marked.js` (defaults: `gfm: true`,
//   `breaks: false`) for which markdown constructs exist at all,
// - `src/vs/base/browser/ui/hover/hoverWidget.css` and
//   `src/vs/editor/contrib/hover/browser/hover.css` for hover styling
//   (`code` uses `--vscode-textCodeBlock-background`, `a` uses
//   `--vscode-textLink-foreground`; headings keep the browser's `h1..h6`
//   default sizes because hover CSS only overrides line-height/margins),
// - `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts`
//   `getAccessibleContent` for text content of table cells etc.
const TextStyle _baseStyle = TextStyle(fontSize: 10, color: Color(0xFF202020));

/// `textCodeBlock.background` of the `vs` theme (`upstream_theme_colors.dart`,
/// registered in `src/vs/platform/theme/common/colors/editorColors.ts`).
const Color _vsCodeBlockBackground = Color(0x66DCDCDC);

/// `textLink.foreground` of the `vs` theme.
const Color _vsLinkForeground = Color(0xFF006AB1);

TextSpan _parse(String source, {Color? codeBackground, Color? linkColor}) =>
    parseMonacoMarkdown(
      source,
      baseStyle: _baseStyle,
      codeBackground: codeBackground,
      linkColor: linkColor,
    ) as TextSpan;

Iterable<TextSpan> _spans(TextSpan root) =>
    root.children!.whereType<TextSpan>();

TextSpan _spanWithText(TextSpan root, String text) =>
    _spans(root).singleWhere((TextSpan span) => span.text == text);

void main() {
  test('code uses the theme code-block background for both code kinds', () {
    // `hover.css`: `.monaco-hover code { background-color: var(
    //   --vscode-textCodeBlock-background); }`.
    final TextSpan span = _parse(
      'a `inline`\n\n```\nfenced\n```',
      codeBackground: _vsCodeBlockBackground,
    );
    for (final String code in <String>['inline', 'fenced']) {
      final TextSpan codeSpan = _spanWithText(span, code);
      expect(codeSpan.style!.fontFamily, 'monospace');
      expect(codeSpan.style!.backgroundColor, _vsCodeBlockBackground);
    }
  });

  test('links use textLink.foreground and keep the href as plain text', () {
    final TextSpan span = _parse(
      '[label](https://example.com/page)',
      linkColor: _vsLinkForeground,
    );
    final TextSpan label = _spanWithText(span, 'label');
    expect(label.style!.color, _vsLinkForeground);
    expect(label.style!.decoration, TextDecoration.underline);
    // The span API has no tooltip/link callback; the href stays readable.
    expect(span.toPlainText(), 'label (https://example.com/page)');
  });

  test('inline code and links fall back when the theme key is absent', () {
    final TextSpan span = _parse('a `inline` [label](https://e.com)');
    final TextSpan code = _spanWithText(span, 'inline');
    expect(
      code.style!.backgroundColor,
      _baseStyle.color!.withValues(alpha: 0.12),
    );
    // Legacy palettes without `textLink.foreground` keep the base color; the
    // underline is what marks the link.
    expect(_spanWithText(span, 'label').style!.color, _baseStyle.color);
  });

  test('GFM strikethrough renders as line-through text', () {
    // `marked` runs with `gfm: true`; `~~x~~` tokenizes to `<del>`.
    final TextSpan span = _parse('a ~~gone~~ b');
    expect(span.toPlainText(), 'a gone b');
    final TextSpan strikethrough = _spanWithText(span, 'gone');
    expect(strikethrough.style!.decoration, TextDecoration.lineThrough);
  });

  test('headings use the HTML default h1..h6 scale', () {
    // Hover CSS only sets `line-height: 1.1` and margins for `h1..h6`, so the
    // sizes are the browser defaults 2em, 1.5em, 1.17em, 1em, 0.83em, 0.67em.
    final TextSpan span = _parse(
      '# one\n## two\n### three\n#### four\n##### five\n###### six',
    );
    final List<double> sizes = <double>[
      for (final String text in <String>[
        'one',
        'two',
        'three',
        'four',
        'five',
        'six',
      ])
        _spanWithText(span, text).style!.fontSize!,
    ];
    expect(sizes[0], closeTo(20, 0.001));
    expect(sizes[1], closeTo(15, 0.001));
    expect(sizes[2], closeTo(11.7, 0.001));
    expect(sizes[3], closeTo(10, 0.001));
    expect(sizes[4], closeTo(8.3, 0.001));
    expect(sizes[5], closeTo(6.7, 0.001));
    expect(_spanWithText(span, 'one').style!.fontWeight, FontWeight.bold);
  });

  test('GFM table cells become readable text with a bold header row', () {
    // `getAccessibleContent` collapses the tab between table cells to one
    // space; rows stay on separate lines and `<th>` is bold by default.
    final TextSpan span = _parse(
      '| Name | Type |\n| --- | --- |\n| Ada | Human |',
    );
    expect(span.toPlainText(), 'Name Type\nAda Human');
    expect(_spanWithText(span, 'Name').style!.fontWeight, FontWeight.bold);
    expect(_spanWithText(span, 'Type').style!.fontWeight, FontWeight.bold);
    expect(_spanWithText(span, 'Ada').style!.fontWeight, isNull);
    expect(_spanWithText(span, 'Human').style!.fontWeight, isNull);
  });

  test('GFM table alignment colons are accepted', () {
    final TextSpan span = _parse('a | b\n:--- | ---:\nc | d');
    expect(span.toPlainText(), 'a b\nc d');
  });

  test('nested lists keep their source indentation depth', () {
    final TextSpan span = _parse(
      '- outer\n  - inner\n    - deepest\n1. one\n   1. two',
    );
    expect(
      span.toPlainText(),
      '• outer\n  • inner\n    • deepest\n1. one\n   1. two',
    );
  });

  test('an inline "title" is accepted and does not leak into the text', () {
    // `marked` link tokens carry `href` + `title`; `<a title=…>` shows only the
    // label, so the title must not add visible text of its own.
    final TextSpan span = _parse(
      '[label](https://example.com "Look inside")',
      linkColor: _vsLinkForeground,
    );
    expect(span.toPlainText(), 'label (https://example.com)');
    expect(span.toPlainText(), isNot(contains('Look inside')));
    final TextSpan label = _spanWithText(span, 'label');
    expect(label.style!.decoration, TextDecoration.underline);
  });

  test('backslash escapes render as literal punctuation', () {
    // `marked`'s `escape` rule: `\` + ASCII punctuation.
    final TextSpan span = _parse(r'\*not italic\* and \`not code\`');
    expect(span.toPlainText(), '*not italic* and `not code`');
    expect(
      _spans(span).every((TextSpan span) => span.style == _baseStyle),
      isTrue,
    );
  });

  test('bare http(s) URLs are link-colored', () {
    final TextSpan span = _parse(
      'see https://example.com/doc now',
      linkColor: _vsLinkForeground,
    );
    expect(span.toPlainText(), 'see https://example.com/doc now');
    final TextSpan url = _spanWithText(span, 'https://example.com/doc');
    expect(url.style!.color, _vsLinkForeground);
    expect(url.style!.decoration, TextDecoration.underline);
  });
}
