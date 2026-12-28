// Hover markdown GFM/HTML extras: task lists, blockquote alerts, horizontal
// rules, inline HTML (`kbd` etc.) and images.
//
// Expectations are derived from upstream, not from the port:
// - `src/vs/base/common/marked/marked.js` (marked v14, `gfm: true`,
//   `breaks: false`): task list prefix `/^\[[ xX]\] /` and strip
//   `/^\[[ xX]\] +/` (`marked.js:512-516`), checkbox renderer
//   `<input [checked=""] disabled="" type="checkbox">` (`marked.js:
//   1730-1760`), block `hr` rule (`marked.js:969`) and `<hr>` renderer
//   (`marked.js:1715-1717`), block `html` rule (`marked.js:997-1019`) and
//   inline `tag` rule (`marked.js:1147-1155`), image `link` rule
//   (`marked.js:1157-1162`);
// - `src/vs/base/browser/markdownRenderer.ts`: default renderer
//   (`markdownRenderer.ts:550-563`) returns `''` for html tokens because
//   `supportHtml` is off by default (`htmlContent.ts:62,68`; test
//   `supportHtml is disabled by default`, `markdownRenderer.test.ts:
//   944-950`: `a<b>b</b>c` -> `<p>abc</p>`); `renderImage` turns images into
//   `<img alt src title>` (`markdownRenderer.ts:95-113`; tests
//   `markdownRenderer.test.ts:187-197`); blockquote alerts only run when
//   `supportAlertSyntax` is set (`markdownRenderer.ts:164-211,526-528`,
//   default off `htmlContent.ts:62,68`; test `markdownRenderer.test.ts:
//   528-537` keeps the literal `[!NOTE]`);
// - `src/vs/editor/browser/widget/markdownRenderer/browser/
//   renderedMarkdown.css:19-21` (`li:has(input[type=checkbox])
//   { list-style-type: none; }`) drops the task-list bullet, and
//   `src/vs/base/browser/ui/hover/hoverWidget.css:38-40,45-53` sets `hr`
//   `min-width: 100%` (the span API has no layout width).
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';

const TextStyle _baseStyle = TextStyle(fontSize: 10, color: Color(0xFF202020));

/// The fixed run of `─` a horizontal rule renders as.
const String _rule = '────────────────';

TextSpan _parse(String source) =>
    parseMonacoMarkdown(source, baseStyle: _baseStyle) as TextSpan;

Iterable<TextSpan> _spans(TextSpan root) =>
    root.children!.whereType<TextSpan>();

TextSpan _spanWithText(TextSpan root, String text) =>
    _spans(root).singleWhere((TextSpan span) => span.text == text);

void main() {
  group('GFM task lists', () {
    test('unchecked, checked and uppercase X items render checkbox glyphs', () {
      // `marked.js:512-516`: `/^\[[ xX]\] /`, `ischecked = istask[0] !==
      // '[ ] '`; `marked.js:1750` emits `<input [checked=""]
      // disabled="" type="checkbox">` before the item content.
      final TextSpan span = _parse('- [ ] todo\n- [x] done\n- [X] upper');
      expect(span.toPlainText(), '☐ todo\n☑ done\n☑ upper');
    });

    test('task items drop the list bullet', () {
      // `renderedMarkdown.css:19-21`:
      // `li:has(input[type=checkbox]) { list-style-type: none; }`.
      final TextSpan span = _parse('- [ ] todo\n- [x] done');
      expect(span.toPlainText(), isNot(contains('•')));
    });

    test('the task prefix requires a literal space after the brackets', () {
      // `marked.js:512` requires `[ ] ` / `[x] ` / `[X] ` (a space, not a
      // tab); anything else is an ordinary list item.
      final TextSpan span = _parse(
        '- [y] no\n- [ ]no space\n- [ ]\n- [x]\ttab',
      );
      expect(span.toPlainText(), '• [y] no\n• [ ]no space\n• [ ]\n• [x]\ttab');
    });

    test('ordered and nested task items use the same checkbox', () {
      // The task check runs for every list item, ordered or not
      // (`marked.js:512-516`).
      final TextSpan span = _parse(
        '1. [ ] ordered\n  - [x] nested\n* [X] star',
      );
      expect(span.toPlainText(), '☐ ordered\n  ☑ nested\n☑ star');
    });

    test('extra spaces after the marker are stripped and formatting works', () {
      // `marked.js:515` strips `/^\[[ xX]\] +/` (all following spaces) and
      // the rest of the item content is parsed as inline markdown.
      final TextSpan span = _parse(
        '- [ ]  two spaces\n- [x] **bold** and `code`',
      );
      expect(span.toPlainText(), '☐ two spaces\n☑ bold and code');
      expect(_spanWithText(span, 'bold').style!.fontWeight, FontWeight.bold);
      expect(_spanWithText(span, 'code').style!.fontFamily, 'monospace');
    });

    test('task-like bracket text in a table cell is not a task item', () {
      // Task detection is a list-item rule (`marked.js:512-516`), not inline.
      final TextSpan span = _parse(
        '| [ ] a | b |\n| --- | --- |\n| <kbd>x</kbd> | y |',
      );
      expect(span.toPlainText(), '[ ] a b\nx y');
    });
  });

  group('horizontal rules', () {
    test('dash, star and underscore rules all render as a rule line', () {
      // `marked.js:969`: `/^ {0,3}((?:-[\t ]*){3,}|(?:_[ \t]*){3,}|
      // (?:\*[ \t]*){3,})(?:\n+|$)/`; `marked.js:1715-1717`: `<hr>`.
      final TextSpan span = _parse(
        '---\n***\n___\n- - -\n* * *\n_ _ _\n----\n   ---\n---   ',
      );
      expect(
        span.toPlainText(),
        <String>[
          _rule,
          _rule,
          _rule,
          _rule,
          _rule,
          _rule,
          _rule,
          _rule,
          _rule,
        ].join('\n'),
      );
      final Iterable<TextSpan> rules = _spans(span)
          .where((TextSpan span) => span.text == _rule);
      expect(rules.length, 9);
      expect(rules.every((TextSpan span) => span.style == _baseStyle), isTrue);
    });

    test('four leading spaces are not a horizontal rule', () {
      // The `hr` rule allows at most three leading spaces (`marked.js:969`);
      // four spaces start an indented code block upstream (not ported).
      final TextSpan span = _parse('    ---');
      expect(span.toPlainText(), '    ---');
    });

    test('a rule ends a list item and separates paragraphs', () {
      // `marked.js:412-414`: a list ends when the next line is an `hr`.
      expect(
        _parse('- item\n---\n- next').toPlainText(),
        '• item\n$_rule\n• next',
      );
      expect(
        _parse('before\n\n---\n\nafter').toPlainText(),
        'before\n\n$_rule\n\nafter',
      );
    });

    test('a rule does not swallow a GFM table delimiter row', () {
      // The table delimiter row carries `|` (or `:`), required by
      // `marked.js:586` and `_isTableDelimiter`; it is a table, not an
      // `hr` (`marked.js:969` rejects `|`).
      final TextSpan span = _parse('a | b\n--- | ---\nc | d');
      expect(span.toPlainText(), 'a b\nc d');
      expect(span.toPlainText(), isNot(contains('─')));
      expect(_spanWithText(span, 'a').style!.fontWeight, FontWeight.bold);
    });
  });

  group('blockquote alerts', () {
    test('alert syntax stays a literal blockquote (default flags)', () {
      // `marked.js` has no alert rule; `createAlertBlockquoteRenderer`
      // (`markdownRenderer.ts:164-211`) is installed only when
      // `supportAlertSyntax` is set (`markdownRenderer.ts:526-528`), which
      // defaults to false (`htmlContent.ts:62,68`). With the default flags the
      // upstream test `Should render regular blockquote when supportAlertSyntax
      // is disabled` (`markdownRenderer.test.ts:528-537`) expects the literal
      // `[!NOTE]` text.
      final TextSpan span = _parse('> [!NOTE]\n> This is a note alert');
      expect(span.toPlainText(), '│ [!NOTE]\n│ This is a note alert');
      expect(_spanWithText(span, '[!NOTE]').style!.fontStyle, FontStyle.italic);
    });

    test('all alert severities stay literal and unknown ones too', () {
      // `markdownRenderer.ts:192-200` knows NOTE/TIP/IMPORTANT/WARNING/CAUTION
      // only behind `supportAlertSyntax`; default rendering is a blockquote.
      for (final String severity in <String>[
        'NOTE',
        'TIP',
        'IMPORTANT',
        'WARNING',
        'CAUTION',
        'BOGUS',
      ]) {
        final TextSpan span = _parse('> [!$severity]\n> body');
        expect(span.toPlainText(), '│ [!$severity]\n│ body');
      }
    });

    test('lowercase alert marker is literal too', () {
      // Without the custom renderer the marker is ordinary text; the
      // alert regex (`markdownRenderer.ts:183`) is never reached.
      expect(_parse('> [!note] lower').toPlainText(), '│ [!note] lower');
    });
  });

  group('inline HTML', () {
    test('inline tags are stripped and their text survives', () {
      // `supportHtml is disabled by default` (`markdownRenderer.test.ts:
      // 944-950`): `a<b>b</b>c` -> `<p>abc</p>`; the renderer's html handler
      // returns `''` (`markdownRenderer.ts:550-563`).
      final TextSpan span = _parse('a<b>b</b>c and <kbd>Ctrl</kbd>');
      expect(span.toPlainText(), 'abc and Ctrl');
    });

    test('<kbd> text is plain and inline formatting still applies', () {
      // `marked.js:685-707` tokenizes `<kbd>` / `</kbd>` as inline html
      // tokens; the inner text is an ordinary text token. `kbd` styling
      // (`renderedMarkdown.css:6-17`) only applies when the `<kbd>` element
      // survives `supportHtml: true`, which the port does not model.
      final TextSpan span = _parse('<kbd>Ctrl</kbd> then **bold**');
      expect(span.toPlainText(), 'Ctrl then bold');
      // The `<kbd>` text is an ordinary base-style text span (its tags emit
      // nothing), not a styled `kbd` element.
      final TextSpan plain = _spanWithText(span, 'Ctrl then ');
      expect(plain.style, _baseStyle);
      expect(_spanWithText(span, 'bold').style!.fontWeight, FontWeight.bold);
    });

    test('tags with attributes and other inline tags are stripped', () {
      // `marked.js:1147-1155` open-tag rule accepts attributes; the default
      // renderer drops every html token (`markdownRenderer.ts:550-563`).
      expect(_parse('<b onclick="alert(1)">b</b>').toPlainText(), 'b');
      expect(_parse('<i>it</i> <del>gone</del>').toPlainText(), 'it gone');
      expect(
        _parse('x<y> and a < b and <kbd>Ctrl+C</kbd>.').toPlainText(),
        'x and a < b and Ctrl+C.',
      );
    });

    test('code spans keep HTML literal', () {
      // `marked.js:1601-1606` tokenizes a code span before inline tags.
      final TextSpan span = _parse('`<kbd>Ctrl</kbd>` and <kbd>Ctrl</kbd>');
      expect(span.toPlainText(), '<kbd>Ctrl</kbd> and Ctrl');
      expect(
        _spanWithText(span, '<kbd>Ctrl</kbd>').style!.fontFamily,
        'monospace',
      );
    });

    test('block HTML, comments and raw-text tags are dropped entirely', () {
      // `marked.js:997-1019` block html rule; the renderer returns `''`
      // (`markdownRenderer.ts:550-563`).
      expect(_parse('<div>html</div>\n\nafter').toPlainText(), 'after');
      expect(_parse('<div>\nline2\n</div>\n\nafter').toPlainText(), 'after');
      expect(_parse('<!-- comment -->\nafter').toPlainText(), 'after');
      expect(_parse('<script>alert(1)</script>\nafter').toPlainText(), 'after');
      expect(_parse('<pre>pre text</pre>\nafter').toPlainText(), 'after');
    });

    test('a block tag inside prose only loses its tags', () {
      // `a <div>x</div> b` is one paragraph with inline html tokens
      // (`marked.js:685-707`), so the text `x` stays.
      expect(_parse('a <div>x</div> b').toPlainText(), 'a x b');
      // `<span>` is not a block tag; the paragraph stays inline.
      expect(_parse('<span>span text</span>').toPlainText(), 'span text');
      expect(_parse('a <!-- comment --> b').toPlainText(), 'a  b');
    });
  });

  group('images', () {
    test('image markup contributes no text to the span tree', () {
      // `renderImage` (`markdownRenderer.ts:95-113`) turns `![image](url)`
      // into `<img alt="image" src="url">`; an image element contributes no
      // text to the rendered line (the hover widget extracts images into
      // their own rows).
      expect(_parse('![image](icon.png)').toPlainText(), '');
      expect(
        _parse('see ![diagram](https://example.com/x.png) below').toPlainText(),
        'see  below',
      );
    });

    test('image title forms are accepted and dropped with the image', () {
      // `image rendering conforms to default` (`markdownRenderer.test.ts:
      // 187-197`) uses a single-quoted title; `marked.js:1157-1162` accepts
      // `"..."`, `'...'` and `(...)`.
      expect(
        _parse('![image](http://example.com/cat.gif "caption") tail')
            .toPlainText(),
        ' tail',
      );
      expect(
        _parse("![image](http://example.com/cat.gif 'caption')").toPlainText(),
        '',
      );
    });
  });

  group('composition', () {
    test('task, kbd and rule compose in one document', () {
      final TextSpan span = _parse(
        '- [x] Press <kbd>Ctrl</kbd>\n\n---\n\n**done**',
      );
      expect(span.toPlainText(), '☑ Press Ctrl\n\n$_rule\n\ndone');
      expect(_spanWithText(span, 'done').style!.fontWeight, FontWeight.bold);
    });

    test('fenced code keeps rule, task and html markers literal', () {
      // Fenced code content is not tokenized (`marked.js:261-270`).
      final TextSpan span = _parse('```\n---\n- [ ] x\n<div>y</div>\n```');
      expect(span.toPlainText(), '---\n- [ ] x\n<div>y</div>');
      expect(
        _spanWithText(span, '---\n- [ ] x\n<div>y</div>').style!.fontFamily,
        'monospace',
      );
    });
  });
}
