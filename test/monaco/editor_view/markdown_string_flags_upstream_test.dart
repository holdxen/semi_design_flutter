// Upstream-derived tests for `MarkdownString` flags and setext headings.
//
// Expectations are derived from upstream, not from the port:
// - `src/vs/base/common/htmlContent.ts:16-69`: `IMarkdownString` flags and
//   `MarkdownString` constructor defaults (all flags false);
// - `src/vs/base/test/browser/markdownRenderer.test.ts`:
//   - `supportHtml` suite `:950-1024` (`supportHtml is disabled by default`
//     `:951-957`, `Renders html when supportHtml=true` `:959-965`,
//     `Should not include scripts even when supportHtml=true` `:967-973`,
//     `Should only allow checkbox inputs` `:1007-1016`),
//   - `Only allows inline-block display style on spans` `:62-70`,
//   - `Should not render command links by default` `:655-662` and
//     `Should render command links in trusted strings` `:664-672`,
//   - `Should remove relative links if there is no base url` `:767-775` and
//     `Should support relative links if baseurl is set` `:777-789`,
//   - ThemeIcons suites `:432-516` (`render appendMarkdown`
//     `:442-448`, `render appendMarkdown with escaped icon` `:450-456`,
//     `render icon in link` `:458-464`, `render icon in table`
//     `:466-487`, `render icon in <a> without href (#152170)` `:489-497`),
//   - Alerts suite `:517-545` (`Should render alert with data-severity
//     attribute and icon` `:518-526`, `Should render regular blockquote when
//     supportAlertSyntax is disabled` `:528-537`, `Should not transform
//     blockquotes without alert syntax` `:538-545`);
// - `src/vs/base/browser/markdownRenderer.ts`: renderer html override
//   `:550-563`, preprocess `:565-580` (`100_000` truncation +
//   `markdownEscapeEscapedIcons`), theme-icon rewrite `:252-256`,
//   `createAlertBlockquoteRenderer` `:164-211` (pattern `:183`, icon map
//   `:193-200`), `allowedMarkdownHtmlTags` `:704-707`,
//   `allowedMarkdownHtmlAttributes` `:709-770`, `getDomSanitizerConfig`
//   `:771-830`;
// - `src/vs/base/browser/ui/iconLabel/iconLabels.ts:10-37`
//   (`renderLabelWithIcons` regex `:10`, escaped icon → literal `$(name)`,
//   unknown name → still a codicon span with no glyph);
// - `src/vs/base/common/iconLabels.ts:20-23` (`markdownEscapeEscapedIcons`);
// - `src/vs/editor/browser/widget/markdownRenderer/browser/renderedMarkdown.css:6-17`
//   (`kbd` uses `keybindingLabel.background/foreground/border/bottomBorder` +
//   `widget.shadow`; the port maps background/foreground, the rest is not
//   representable in `TextStyle`);
// - `src/vs/workbench/contrib/markdown/browser/media/markdown.css:7-39`
//   (alert border uses `markdownAlert.<severity>.foreground`: note →
//   `editorInfo.foreground`, tip → `charts.green`, important → `charts.purple`,
//   warning → `editorWarning.foreground`, caution → `editorError.foreground`,
//   `workbench/contrib/markdown/common/markdownColors.ts:12-34`);
// - `src/vs/base/common/marked/marked.js:972-978` lheading rule and
//   `:1428-1445` block-tokenizer order (lheading after table/list/html and
//   before paragraph), `:969` hr rule, `:1022` blockquote rule.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_data.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';
import 'package:semi_design_flutter/src/monaco/language/markdown_string.dart';

const TextStyle _baseStyle = TextStyle(fontSize: 10, color: Color(0xFF202020));

/// `keybindingLabel.*` of the `vs` theme (`upstream_theme_colors.dart:226-229`).
const Color _vsKbdBackground = Color(0x66DDDDDD);
const Color _vsKbdForeground = Color(0xFF555555);

/// `WidgetSpan`s contribute U+FFFC to `toPlainText`; the tests compare the
/// visible text instead.
String _plain(TextSpan span) => span.toPlainText().replaceAll('\uFFFC', '');

TextSpan _parse(
  String source, {
  bool supportHtml = false,
  bool supportAlertSyntax = false,
  bool supportThemeIcons = false,
  bool isTrusted = false,
  String? baseUri,
  Color? kbdBackground,
  Color? kbdForeground,
  Map<String, Color>? alertColors,
}) => parseMonacoMarkdown(
  source,
  baseStyle: _baseStyle,
  supportHtml: supportHtml,
  supportAlertSyntax: supportAlertSyntax,
  supportThemeIcons: supportThemeIcons,
  isTrusted: isTrusted,
  baseUri: baseUri,
  kbdBackground: kbdBackground,
  kbdForeground: kbdForeground,
  alertColors: alertColors,
) as TextSpan;

Iterable<TextSpan> _spans(TextSpan root) =>
    root.children!.whereType<TextSpan>();

TextSpan _spanWithText(TextSpan root, String text) =>
    _spans(root).singleWhere((TextSpan span) => span.text == text);

void main() {
  group('MonacoMarkdownString flags model', () {
    test('all flags default to false', () {
      // `htmlContent.ts:51-69`: `isTrustedOrOptions = false` sets
      // `supportThemeIcons`, `supportHtml` and `supportAlertSyntax` to false;
      // the options object defaults each to false and `isTrusted` to
      // undefined.
      const MonacoMarkdownString markdown = MonacoMarkdownString('x');
      expect(markdown.value, 'x');
      expect(markdown.isTrusted, isFalse);
      expect(markdown.supportThemeIcons, isFalse);
      expect(markdown.supportHtml, isFalse);
      expect(markdown.supportAlertSyntax, isFalse);
      expect(markdown.baseUri, isNull);
      expect(markdown.uris, isNull);
    });

    test('options object enables individual flags', () {
      const MonacoMarkdownString markdown = MonacoMarkdownString(
        'x',
        isTrusted: true,
        supportThemeIcons: true,
        supportHtml: true,
        supportAlertSyntax: true,
        baseUri: 'https://example.com/path/',
      );
      expect(markdown.isTrusted, isTrue);
      expect(markdown.supportThemeIcons, isTrue);
      expect(markdown.supportHtml, isTrue);
      expect(markdown.supportAlertSyntax, isTrue);
      expect(markdown.baseUri, 'https://example.com/path/');
    });

    test('parseMonacoMarkdownString passes every flag through', () {
      final TextSpan span = parseMonacoMarkdownString(
        const MonacoMarkdownString(
          r'> [!NOTE]\n> <kbd>Ctrl</kbd> $(zap)',
          supportAlertSyntax: true,
          supportHtml: true,
          supportThemeIcons: true,
        ),
        baseStyle: _baseStyle,
        kbdBackground: _vsKbdBackground,
        kbdForeground: _vsKbdForeground,
      ) as TextSpan;
      expect(span.toPlainText(), contains('Note'));
      expect(span.toPlainText(), isNot(contains('[!NOTE]')));
      expect(span.toPlainText(), isNot(contains(r'$(zap)')));
      expect(
        _spanWithText(span, 'Ctrl').style!.backgroundColor,
        _vsKbdBackground,
      );
    });
  });

  group('setext headings', () {
    test('Title\\n=== is h1 and Title\\n--- is h2', () {
      // `marked.js:972` lheading `/^(?!bull |blockCode|fences|blockquote|
      // heading|html)(...)+?\n {0,3}(=+|-+) *(?:\n+|$)/`; `marked.js:638-650`
      // depth 1 for `=`, 2 for `-`. Browser default h1 = 2em, h2 = 1.5em.
      final TextSpan equals = _parse('Title\n===');
      expect(equals.toPlainText(), 'Title');
      final TextSpan h1 = _spanWithText(equals, 'Title');
      expect(h1.style!.fontWeight, FontWeight.bold);
      expect(h1.style!.fontSize, 20);

      final TextSpan dashes = _parse('Title\n---');
      expect(dashes.toPlainText(), 'Title');
      final TextSpan h2 = _spanWithText(dashes, 'Title');
      expect(h2.style!.fontWeight, FontWeight.bold);
      expect(h2.style!.fontSize, 15);
    });

    test('a single = or - is a valid underline, trailing spaces allowed', () {
      // `marked.js:972`: `(=+|-+) *` — one or more markers, spaces only.
      expect(
        _parse('a\n=').children!
            .whereType<TextSpan>()
            .any((TextSpan s) => s.style!.fontSize == 20),
        isTrue,
      );
      expect(
        _parse('Title\n-  ').children!
            .whereType<TextSpan>()
            .any((TextSpan s) => s.style!.fontSize == 15),
        isTrue,
      );
      // A tab after the markers is not in ` *`, so it is not a setext line
      // (`marked.js` probe: `Title\n---\t` → paragraph + hr).
      final TextSpan tab = _parse('Title\n---\t');
      expect(tab.toPlainText(), 'Title\n────────────────');
    });

    test('a multi-line paragraph becomes a multi-line setext heading', () {
      // `marked.js:972`: the content group spans lines
      // (`(?:.|\n(?!...))+?`).
      final TextSpan span = _parse('a\nb\n===');
      expect(span.toPlainText(), 'a\nb');
      for (final TextSpan piece in _spans(span)) {
        if (piece.text == '\n') continue;
        expect(piece.style!.fontSize, 20);
        expect(piece.style!.fontWeight, FontWeight.bold);
      }
    });

    test('inline markdown inside a setext heading is parsed', () {
      final TextSpan span = _parse('a *x*\n===');
      expect(span.toPlainText(), 'a x');
      expect(_spanWithText(span, 'x').style!.fontStyle, FontStyle.italic);
      // The heading style is inherited as the base of the inline span.
      expect(_spanWithText(span, 'x').style!.fontSize, 20);
      expect(_spanWithText(span, 'x').style!.fontWeight, FontWeight.bold);
    });

    test('standalone --- stays a horizontal rule; blank line separates', () {
      // `marked.js:969` hr; `marked.js:972` lheading never starts on `---`
      // because the content group requires a character before the newline.
      expect(_parse('---').toPlainText(), '────────────────');
      // `text\n\n---` → `<p>text</p>\n<hr>` (the blank line ends the
      // paragraph; lheading cannot match across it).
      final TextSpan separated = _parse('text\n\n---');
      expect(separated.toPlainText(), 'text\n\n────────────────');
      expect(_spanWithText(separated, 'text').style!.fontSize, 10);
    });

    test('a list or blockquote line cannot start a setext heading', () {
      // `marked.js:972-978`: lheading's negative lookahead excludes
      // `bull `, `blockCode`, `fences`, `blockquote`, `heading`, `html`.
      expect(_parse('- a\n---').toPlainText(), '• a\n────────────────');
      expect(_parse('> q\n---').toPlainText(), '│ q\n────────────────');
      // lheading's `blockCode` lookahead (` {4}`) rejects a four-space line
      // inside the setext content, so it stays a paragraph (`marked.js`:
      // `a\n    b\n===` → `<p>a\n    b\n===</p>`).
      expect(_parse('a\n    b\n===').toPlainText(), 'a\n    b\n===');
      // A leading `#` or fence start also rejects lheading.
      expect(_parse('# H\n---').toPlainText(), 'H\n────────────────');
      // `***` / `___` are not setext underlines.
      expect(_parse('Title\n***').toPlainText(), 'Title\n────────────────');
    });

    test('a setext heading can interrupt nothing: paragraph continuation', () {
      // `marked.js:1014`: `|lheading` is removed from the paragraph
      // interruption list, so `a\n- b\n---` is a paragraph then a list then
      // hr (`a\n- b\n===` is paragraph + list with a heading in the item).
      expect(_parse('a\n- b\n---').toPlainText(), 'a\n• b\n────────────────');
    });
  });

  group('supportHtml', () {
    test('disabled by default: a<b>b</b>c renders abc', () {
      // `markdownRenderer.test.ts:951-957`.
      expect(_parse('a<b>b</b>c').toPlainText(), 'abc');
    });

    test('enabled: a<b>b</b>c keeps b bold and drops tags from the text', () {
      // `markdownRenderer.test.ts:959-965`: `<p>a<b>b</b>c</p>`.
      final TextSpan span = _parse('a<b>b</b>c', supportHtml: true);
      expect(span.toPlainText(), 'abc');
      expect(_spanWithText(span, 'b').style!.fontWeight, FontWeight.bold);
    });

    test('<kbd>Ctrl</kbd> uses keybindingLabel colors and monospace', () {
      // `renderedMarkdown.css:6-17`: kbd background/foreground/border from
      // `keybindingLabel.*`; browser default `kbd` is monospace. Only
      // background and foreground are representable in a `TextSpan`.
      final TextSpan span = _parse(
        'Press <kbd>Ctrl</kbd> now',
        supportHtml: true,
        kbdBackground: _vsKbdBackground,
        kbdForeground: _vsKbdForeground,
      );
      expect(span.toPlainText(), 'Press Ctrl now');
      final TextSpan kbd = _spanWithText(span, 'Ctrl');
      expect(kbd.style!.backgroundColor, _vsKbdBackground);
      expect(kbd.style!.color, _vsKbdForeground);
      expect(kbd.style!.fontFamily, 'monospace');
    });

    test(
      'kbd falls back to the code-block-style tint when no colors are given',
      () {
        final TextSpan span = _parse('<kbd>Ctrl</kbd>', supportHtml: true);
        final TextSpan kbd = _spanWithText(span, 'Ctrl');
        expect(
          kbd.style!.backgroundColor,
          _baseStyle.color!.withValues(alpha: 0.12),
        );
        expect(kbd.style!.color, _baseStyle.color);
      },
    );

    test('default flags leave <kbd> text plain', () {
      // `markdownRenderer.test.ts:951-957` + `renderedMarkdown.css:6-17`
      // only applies when the element survives `supportHtml`.
      final TextSpan span = _parse('<kbd>Ctrl</kbd>');
      expect(span.toPlainText(), 'Ctrl');
      expect(_spanWithText(span, 'Ctrl').style, _baseStyle);
    });

    test('b, i, code, s, u, small and mark map to TextStyle', () {
      final TextSpan span = _parse(
        '<b>B</b> <i>I</i> <code>C</code> <s>S</s> <u>U</u> '
        '<small>M</small> <mark>K</mark>',
        supportHtml: true,
      );
      expect(span.toPlainText(), 'B I C S U M K');
      expect(_spanWithText(span, 'B').style!.fontWeight, FontWeight.bold);
      expect(_spanWithText(span, 'I').style!.fontStyle, FontStyle.italic);
      expect(_spanWithText(span, 'C').style!.fontFamily, 'monospace');
      expect(
        _spanWithText(span, 'S').style!.decoration,
        TextDecoration.lineThrough,
      );
      expect(
        _spanWithText(span, 'U').style!.decoration,
        TextDecoration.underline,
      );
      expect(_spanWithText(span, 'M').style!.fontSize, closeTo(8.33, 0.01));
      expect(
        _spanWithText(span, 'K').style!.backgroundColor,
        const Color(0xFFFFFF00),
      );
    });

    test(
      'scripts are removed with their contents; event handlers are ignored',
      () {
        // `markdownRenderer.test.ts:967-973`: `a<b onclick="alert(1)">b</b>
        // <script>alert(2)</script>c` → `<p>a<b>b</b>c</p>`.
        final TextSpan span = _parse(
          'a<b onclick="alert(1)">b</b><script>alert(2)</script>c',
          supportHtml: true,
        );
        expect(span.toPlainText(), 'abc');
        expect(_spanWithText(span, 'b').style!.fontWeight, FontWeight.bold);
      },
    );

    test(
      'style on span keeps only inline-block and color/background rules',
      () {
        // `markdownRenderer.test.ts:62-70`:
        // `<span style="display:inline-block;">allowed</span>
        //  <span style="display:block;">blocked</span>` →
        // `<span style="display:inline-block;">allowed</span><span>blocked</span>`;
        // the strict span-style regex is `markdownRenderer.ts:739-753`.
        final TextSpan span = _parse(
          '<span style="color:#ff0000;background-color:#00ff00;">allowed</span>'
          '<span style="display:block;">blocked</span>',
          supportHtml: true,
        );
        expect(span.toPlainText(), 'allowedblocked');
        final TextSpan allowed = _spanWithText(span, 'allowed');
        expect(allowed.style!.color, const Color(0xFFFF0000));
        expect(allowed.style!.backgroundColor, const Color(0xFF00FF00));
        final TextSpan blocked = _spanWithText(span, 'blocked');
        expect(blocked.style!.color, _baseStyle.color);
        expect(blocked.style!.backgroundColor, isNull);
      },
    );

    test('input type=text is removed; checkbox paints no text', () {
      // `markdownRenderer.test.ts:1007-1016`:
      // `text: <input type="text">\ncheckbox:<input type="checkbox">` →
      // `<p>text: \ncheckbox:<input type="checkbox" disabled=""></p>`.
      final TextSpan span = _parse(
        'text: <input type="text">\ncheckbox:<input type="checkbox">',
        supportHtml: true,
      );
      expect(span.toPlainText(), 'text: \ncheckbox:');
    });

    test('unknown tags are removed but their text stays', () {
      // DOMPurify `ALLOWED_TAGS` only; e.g. `<x-foo>` is not in
      // `basicMarkupHtmlTags` (`domSanitize.ts:16-77`), so the tag goes and
      // the text is kept (DOMPurify default KEEP_CONTENT).
      final TextSpan span = _parse('a<x-foo>b</x-foo>c', supportHtml: true);
      expect(span.toPlainText(), 'abc');
    });

    test('nested tags restore the outer style', () {
      final TextSpan span = _parse('<b>a <i>b</i> c</b>', supportHtml: true);
      expect(span.toPlainText(), 'a b c');
      expect(_spanWithText(span, 'a ').style!.fontWeight, FontWeight.bold);
      expect(_spanWithText(span, 'b').style!.fontStyle, FontStyle.italic);
      expect(_spanWithText(span, 'b').style!.fontWeight, FontWeight.bold);
      expect(_spanWithText(span, ' c').style!.fontStyle, isNull);
      expect(_spanWithText(span, ' c').style!.fontWeight, FontWeight.bold);
    });
  });

  group('links and isTrusted / baseUri', () {
    test('command links are dropped unless isTrusted', () {
      // `markdownRenderer.test.ts:655-672`:
      // `<p>command1 command2</p>` by default; with `isTrusted: true` the
      // links survive.
      final TextSpan untrusted = _parse(
        '[command1](command:doFoo) <a href="command:doFoo">command2</a>',
        supportHtml: true,
      );
      expect(untrusted.toPlainText(), 'command1 command2');
      final TextSpan trusted = _parse(
        '[command1](command:doFoo) <a href="command:doFoo">command2</a>',
        supportHtml: true,
        isTrusted: true,
      );
      expect(
        trusted.toPlainText(),
        'command1 (command:doFoo) command2 (command:doFoo)',
      );
      expect(
        _spanWithText(trusted, 'command1').style!.decoration,
        TextDecoration.underline,
      );
    });

    test('relative links need baseUri', () {
      // `markdownRenderer.test.ts:767-789`.
      final TextSpan without = _parse(
        '[text](./foo) <a href="./bar">bar</a>',
        supportHtml: true,
        isTrusted: true,
      );
      expect(without.toPlainText(), 'text bar');
      final TextSpan withBase = _parse(
        '[text](./foo) <a href="./bar">bar</a>',
        supportHtml: true,
        isTrusted: true,
        baseUri: 'https://example.com/path/',
      );
      expect(withBase.toPlainText(), 'text (./foo) bar (./bar)');
    });

    test('http links still keep href text by default', () {
      final TextSpan span = _parse('[label](https://example.com/page)');
      expect(span.toPlainText(), 'label (https://example.com/page)');
    });
  });

  group('supportThemeIcons', () {
    test(r'off by default: $(zap) stays literal', () {
      // `markdownRenderer.test.ts:500-516` ThemeIcons off.
      expect(
        _parse(r'$(zap) $(not a theme icon) $(add)').toPlainText(),
        r'$(zap) $(not a theme icon) $(add)',
      );
    });

    test('on: known icons become codicon widgets, unknown stays literal', () {
      // `markdownRenderer.test.ts:442-448`:
      // `$(zap) $(not a theme icon) $(add)` →
      // `<span class="codicon codicon-zap"></span> $(not a theme icon)
      //  <span class="codicon codicon-add"></span>`;
      // `iconLabels.ts:10`: `[A-Za-z0-9-]+` (`not a theme icon` has spaces
      // so it is not an icon marker).
      final TextSpan span = _parse(
        r'$(zap) $(not a theme icon) $(add)',
        supportThemeIcons: true,
      );
      expect(_plain(span), r' $(not a theme icon) ');
      final List<WidgetSpan> icons = _allSpans(span)
          .whereType<WidgetSpan>()
          .toList();
      expect(icons, hasLength(2));
      expect((icons[0].child as CodiconIcon).icon, Codicon.zap);
      expect((icons[1].child as CodiconIcon).icon, Codicon.add);
    });

    test('an unknown icon name is dropped like an empty codicon span', () {
      // `renderLabelWithIcons` emits `<span class="codicon codicon-xxx">`
      // for any name matching the regex; the icon font has no glyph for an
      // unknown name, so it paints nothing.
      expect(
        _parse(r'a$(unknown-name)b', supportThemeIcons: true).toPlainText(),
        'ab',
      );
    });

    test(r'escaped icon becomes literal $(name), escaped backslash too', () {
      // `markdownRenderer.test.ts:450-456`: `\$(zap) $(not a theme icon)
      // $(add)` → `$(zap) $(not a theme icon) <span codicon-add></span>`;
      // `iconLabels.ts:20-23` doubles the backslash before marked runs.
      final TextSpan span = _parse(
        r'\$(zap) $(not a theme icon) $(add)',
        supportThemeIcons: true,
      );
      expect(_plain(span), r'$(zap) $(not a theme icon) ');
      expect(_allSpans(span).whereType<WidgetSpan>(), hasLength(1));
      // `\\$(zap)` preprocesses to `\\\$(zap)`, marked renders
      // `\$(zap)` and the rewriter turns the escaped icon into literal
      // `$(zap)` (`markdownRenderer.test.ts:450-456`; iconLabels probe).
      final TextSpan doubled = _parse(r'\\$(zap)', supportThemeIcons: true);
      expect(_plain(doubled), r'$(zap)');
      expect(_allSpans(doubled).whereType<WidgetSpan>(), isEmpty);
    });

    test('icons render inside links, tables and code spans', () {
      // `markdownRenderer.test.ts:458-487`: theme-icon rewriting runs on the
      // whole rendered HTML string, so icons also appear in a link label and
      // table cells; the port rewrites every text node of the span tree.
      final TextSpan link = _parse(
        r'[$(zap)-link](#link)',
        supportThemeIcons: true,
      );
      expect(_plain(link), '-link (#link)');
      expect(_allSpans(link).whereType<WidgetSpan>(), hasLength(1));
      final TextSpan table = _parse(
        '| text | text |\n|---|---|\n| \$(zap) | [\$(zap)-link](#link) |',
        supportThemeIcons: true,
      );
      expect(_plain(table), 'text text\n -link (#link)');
      expect(_allSpans(table).whereType<WidgetSpan>(), hasLength(2));
      final TextSpan code = _parse(r'`$(zap)`', supportThemeIcons: true);
      expect(_plain(code), '');
      expect(_allSpans(code).whereType<WidgetSpan>(), hasLength(1));
    });

    test('a modifier suffix is accepted; unknown modifiers drop the glyph', () {
      // `iconLabels.ts:10`: modifier is `~[A-Za-z]+`; `ThemeIcon.asClassNameArray`
      // only maps `spin`/`disabled`/`wrench` semantics via CSS selectors.
      final TextSpan spin = _parse(r'$(sync~spin)x', supportThemeIcons: true);
      expect(_plain(spin), 'x');
      expect(_allSpans(spin).whereType<WidgetSpan>(), hasLength(1));
    });

    test(
      'values longer than 100,000 code units are truncated with an ellipsis',
      () {
        // `markdownRenderer.ts:568-570` `preprocessMarkdownString`: values over
        // 100_000 freeze the UI, so they become 100_000 chars + `…`.
        final String long = 'a' * 100001;
        final TextSpan span = _parse(long);
        expect(span.toPlainText().length, 100001);
        expect(span.toPlainText().endsWith('…'), isTrue);
      },
    );
  });

  group('supportAlertSyntax', () {
    test('NOTE becomes an alert with the Note label and info icon', () {
      // `markdownRenderer.test.ts:518-526`: blockquote
      // `data-severity="note"`, contains the text and `codicon-info`.
      // `markdownRenderer.ts:183` pattern, `:193-200` icon map, `:210` output.
      final TextSpan span = _parse(
        '> [!NOTE]\n> This is a note alert',
        supportAlertSyntax: true,
      );
      expect(_plain(span), '│ Note\n│ This is a note alert');
      final TextSpan label = _spanWithText(span, 'Note');
      expect(label.style!.fontWeight, FontWeight.bold);
      final List<WidgetSpan> icons = _allSpans(span)
          .whereType<WidgetSpan>()
          .toList();
      expect(icons, hasLength(1));
      expect((icons[0].child as CodiconIcon).icon, Codicon.info);
    });

    test('all five severities map to their icons and capitalized labels', () {
      // `markdownRenderer.ts:193-200`: note→info, tip→light-bulb,
      // important→comment, warning→alert, caution→stop; label is
      // `type[0].toUpperCase() + type.slice(1).toLowerCase()` (`:204-205`).
      const Map<String, IconData> expected = <String, IconData>{
        'NOTE': Codicon.info,
        'TIP': Codicon.lightBulb,
        'IMPORTANT': Codicon.comment,
        'WARNING': Codicon.alert,
        'CAUTION': Codicon.stop,
      };
      expected.forEach((String type, IconData icon) {
        final TextSpan span = _parse(
          '> [!$type]\n> body',
          supportAlertSyntax: true,
        );
        final String label = type[0] + type.substring(1).toLowerCase();
        expect(_plain(span), '│ $label\n│ body');
        final WidgetSpan widget = _allSpans(span)
            .whereType<WidgetSpan>()
            .single;
        expect((widget.child as CodiconIcon).icon, icon);
      });
    });

    test('lowercase marker is accepted (case-insensitive regex)', () {
      // `markdownRenderer.ts:183`: pattern has the `i` flag.
      final TextSpan span = _parse(
        '> [!note]\n> lower',
        supportAlertSyntax: true,
      );
      expect(_plain(span), '│ Note\n│ lower');
    });

    test('disabled: literal [!NOTE] blockquote', () {
      // `markdownRenderer.test.ts:528-537`.
      final TextSpan span = _parse('> [!NOTE]\n> This is a note alert');
      expect(span.toPlainText(), '│ [!NOTE]\n│ This is a note alert');
      expect(_spanWithText(span, '[!NOTE]').style!.fontStyle, FontStyle.italic);
    });

    test('unknown marker and non-alert blockquotes stay plain', () {
      // `markdownRenderer.test.ts:538-545`; `[!BOGUS]` is not in the pattern.
      expect(
        _parse('> [!BOGUS]\n> body', supportAlertSyntax: true).toPlainText(),
        '│ [!BOGUS]\n│ body',
      );
      expect(
        _parse(
          '> This is a regular blockquote',
          supportAlertSyntax: true,
        ).toPlainText(),
        '│ This is a regular blockquote',
      );
      expect(
        _allSpans(
          _parse('> This is a regular blockquote', supportAlertSyntax: true),
        ).whereType<WidgetSpan>(),
        isEmpty,
      );
    });

    test('inline formatting in the alert body is parsed', () {
      // `markdownRenderer.ts:207-210`: remaining paragraph tokens are
      // rendered normally (`<strong>bold</strong>`).
      final TextSpan span = _parse(
        '> [!NOTE]\n> **bold**',
        supportAlertSyntax: true,
      );
      expect(_plain(span), '│ Note\n│ bold');
      expect(_spanWithText(span, 'bold').style!.fontWeight, FontWeight.bold);
    });

    test(
      'alert title uses markdownAlert.<severity>.foreground when supplied',
      () {
        // `workbench/contrib/markdown/browser/media/markdown.css:7-26,28-33`:
        // the title color is `--vscode-markdownAlert-<severity>-foreground`
        // which maps to editorInfo/charts.green/charts.purple/
        // editorWarning/editorError; hover has no markdown.css, so the port
        // accepts the colors optionally.
        final TextSpan span = _parse(
          '> [!WARNING]\n> body',
          supportAlertSyntax: true,
          alertColors: <String, Color>{'warning': const Color(0xFFBF8803)},
        );
        expect(
          _spanWithText(span, 'Warning').style!.color,
          const Color(0xFFBF8803),
        );
      },
    );

    test('the alert marker must be the first text token of the quote', () {
      // `markdownRenderer.ts:175-181`: only a first paragraph whose first
      // inline token is a plain `text` token matches; `**x** [!NOTE]` starts
      // with `strong`, so it is not an alert.
      expect(
        _parse('> text [!NOTE]\n> x', supportAlertSyntax: true).toPlainText(),
        '│ text [!NOTE]\n│ x',
      );
    });
  });
}

Iterable<InlineSpan> _allSpans(InlineSpan root) sync* {
  yield root;
  if (root is TextSpan && root.children != null) {
    for (final InlineSpan child in root.children!) {
      yield* _allSpans(child);
    }
  }
}
