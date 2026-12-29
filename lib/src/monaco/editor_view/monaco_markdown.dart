// Markdown renderer for hover and suggestion documentation.
//
// Approximates upstream `renderMarkdown` (`src/vs/base/browser/markdownRenderer.ts`,
// which runs marked with `gfm: true` and `breaks: false`) as a Flutter
// `InlineSpan` tree; hover-specific styling comes from
// `src/vs/base/browser/ui/hover/hoverWidget.css` and
// `src/vs/editor/contrib/hover/browser/hover.css`.
//
// Supported blocks:
// - ATX headings (`# … ######`) and setext headings (`Title\n===` → h1,
//   `Title\n---` → h2; `marked.js` block `lheading` rule, see
//   `_matchSetext`). Hover CSS only sets `line-height: 1.1` and margins for
//   `h1..h6`, so the sizes are the HTML default heading scale (2em, 1.5em,
//   1.17em, 1em, 0.83em, 0.67em), applied to [baseStyle]'s size.
// - fenced code blocks (the fence and its language id are not rendered); the
//   hover stylesheet paints `code` with `--vscode-textCodeBlock-background`,
//   passed in as [codeBackground] (falls back to a 12% foreground tint for
//   legacy themes without the key).
// - blockquotes (rendered with a `│` gutter; the browser default blockquote
//   margins are unavailable to the span API). With `supportAlertSyntax: true`
//   the first line of a blockquote matching `[!NOTE|TIP|IMPORTANT|WARNING|CAUTION]`
//   becomes a GitHub-style alert (`markdownRenderer.ts:164-211`): the marker
//   is replaced by a codicon + capitalized severity label in bold, and the
//   rest of the quotation keeps the `│` gutter (see the deviations in
//   `_matchAlertQuote`).
// - flat, ordered and nested (indented) lists; GFM task-list items
//   (`- [ ] x` / `- [x] x`) render the checkbox glyph the disabled
//   `<input type="checkbox">` paints (`☐` / `☑`) and drop the list bullet
//   (`renderedMarkdown.css:19-21` `li:has(input[type=checkbox]) {
//   list-style-type: none; }`); `marked` recognizes the task prefix with
//   `/^\[[ xX]\] /` and strips `/^\[[ xX]\] +/` (`marked.js:512-516`).
// - GFM tables: cells are joined like the accessible text upstream derives
//   from `innerText` (`getAccessibleContent` collapses the tab between cells
//   to one space), one row per line, header cells bold (`<th>` default).
// - GFM strikethrough (`~~x~~` → `<del>`, line-through).
// - horizontal rules (`---`, `***`, `___`, matching `marked`'s block `hr`
//   rule at `marked.js:969`): `<hr>` renders as the rule line
//   `───────────────` (a fixed run of `─`, since the span API has no
//   layout width; hover CSS only constrains `hr` to `min-width: 100%`,
//   `hoverWidget.css:38-40,45-53`). The rule line is a `marked` block, so it
//   ends a preceding list (`marked.js:412-414`). `Title\n---` is a setext
//   heading, not a paragraph + rule (`lheading` runs before `paragraph`,
//   `marked.js:1428-1445`).
// - HTML: marked's block and inline HTML tokens are dropped by the default
//   renderer (`markdownRenderer.ts:550-563`: `renderer.html` returns `''`
//   unless `supportHtml`, which is off by default — `htmlContent.ts:60,68`,
//   test `supportHtml is disabled by default`, `markdownRenderer.test.ts:
//   949-957`: `a<b>b</b>c` → `<p>abc</p>`), so inline tags such as
//   `<kbd>Ctrl</kbd>` / `<b>bold</b>` become their plain inner text (`Ctrl`,
//   `bold`); block-level HTML (block tags, comments, `<?…?>`, `<![…]>`,
//   `<![CDATA[…]]>`, raw-text tags) renders nothing. With `supportHtml: true`
//   the tags survive the sanitizer allow-list
//   (`markdownRenderer.ts:704-769` `allowedMarkdownHtmlTags` =
//   `basicMarkupHtmlTags` + `input`, `domSanitize.ts:16-77`) and the port maps
//   their inline semantics onto `TextStyle`: `b`/`strong` bold,
//   `i`/`em`/`cite`/`var`/`dfn` italic, `code` code style, `tt`/`samp`
//   monospace, `kbd` the keybinding-label style
//   (`renderedMarkdown.css:6-17`), `s`/`del`/`strike` line-through,
//   `u`/`ins` underline, `small` 0.833×, `mark` browser yellow, `br` newline,
//   `a` link style + plain-text href when the scheme passes
//   `domSanitize.ts:120-137` (command links need `isTrusted`,
//   `markdownRenderer.ts:781-783`), `span style` keeps only `color` /
//   `background-color` when the whole value matches the strict span-style
//   regex (`markdownRenderer.ts:739-753`). Disallowed tags are removed but
//   their content is kept, except DOMPurify's forbidden-content tags
//   (`script`, `style`, `title`, `iframe`, … `dompurify.js:1224-1252`), whose
//   content is dropped; comments / processing instructions / declarations /
//   CDATA are dropped. Images, non-checkbox inputs and checkbox inputs paint
//   no text and are dropped; `kbd` borders, radius, padding and box-shadow
//   are not representable in `TextStyle`.
//
// Supported inline syntax:
// - `` `code` `` (hover `code` background as above),
// - `**strong**`, `*em*`, `~~strike~~`,
// - `[label](href "title")` and bare `http(s)://` autolinks: the label/href
//   text is rendered with `--vscode-textLink-foreground` when [linkColor] is
//   supplied. Without [onLinkTap] the plain-text href is appended in
//   parentheses (the span API has no link activation or tooltip callback by
//   default). With [onLinkTap] the label is the whole link (upstream
//   `<a>label</a>`, `markdownRenderer.ts:120-159`), carries a
//   [TapGestureRecognizer] whose tap calls `onLinkTap(href)` (upstream
//   `activateLink`, `:581-600`), and the href suffix is omitted; the
//   recognizers are appended to [linkRecognizers] and must be disposed by the
//   caller. A link whose target scheme
//   the sanitizer would strip (`domSanitize.ts:147-174`: only http, https,
//   mailto, file, vscode-file, vscode-remote, vscode-remote-resource,
//   vscode-notebook-cell, internal, `#fragment`, relative targets with a
//   `baseUri`, and `command:` when `isTrusted`) renders only its plain label,
//   matching `rewriteRenderedLinks` (`markdownRenderer.ts:486-508`).
// - inline backslash escapes (`marked`'s `escape` rule),
// - theme icons (`supportThemeIcons: true`): `$(icon-name)` and
//   `$(icon-name~modifier)` render the bundled codicon as a `WidgetSpan`
//   (`markdownRenderer.ts:252-256` `renderLabelWithIcons`,
//   `base/browser/ui/iconLabel/iconLabels.ts:10-30`); an unknown name renders
//   nothing (upstream emits an empty codicon span), and `\$(icon)` escapes it
//   (`base/common/iconLabels.ts:20-23` `markdownEscapeEscapedIcons` doubling
//   the backslash before marked). Theme-icon rewriting runs on the rendered
//   output, so icons inside code spans/blocks, links and tables are rewritten
//   too (upstream does the same on the HTML string).
// - images `![alt](src "title")` render nothing in the text (`renderImage`
//   `markdownRenderer.ts:95-113` turns them into `<img alt src title>`, which
//   paints no text; the hover widget extracts them separately into image
//   rows), HTML tags are stripped as above.
//
// Preprocessing (`markdownRenderer.ts:565-580` `preprocessMarkdownString`):
// values longer than 100,000 UTF-16 code units are truncated to 100,000 +
// `…`, and theme-icon escaped backslashes are doubled when
// `supportThemeIcons` is set.
//
// Not supported (remaining MON-F-27 gaps): `MarkdownString.appendText` / `appendMarkdown` /
// `appendCodeblock` / `appendLink` builders, theme-icon rewriting inside
// `CodiconIcon`-backed widgets losing the code-span background, block HTML
// content parsed as raw HTML (the port runs inline markdown over it),
// sanitizer `style` expressions using `var(--vscode-…)`, `span.codicon` HTML
// classes, and the inline completion pipeline does not carry
// `MarkdownString` flags yet (warning messages store plain
// `InlineCompletionMarkdownString.value`).
import 'package:flutter/widgets.dart';
import 'package:flutter/gestures.dart'
    show GestureRecognizer, TapGestureRecognizer;

import '../codicon/codicon_data.dart';
import '../codicon/codicon_modifier.dart';
import '../codicon/codicon_widget.dart';
import '../language/markdown_string.dart';

final RegExp _lineEnding = RegExp(r'\r\n?|\n');
final RegExp _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final RegExp _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*)|$)');
final RegExp _closingHashes = RegExp(r'(?:^|[ \t]+)#+$');
final RegExp _quote = RegExp(r'^ {0,3}>[ \t]?(.*)$');
final RegExp _listItem = RegExp(r'^( *)([-+*]|[0-9]{1,9}[.)])[ \t]+(.*)$');
// `marked.js:969` block `hr` rule: three or more `-`, `_` or `*` with
// optional internal spaces/tabs, indented at most three spaces.
final RegExp _hrLine = RegExp(
  r'^ {0,3}(?:(?:-[\t ]*){3,}|(?:_[ \t]*){3,}|(?:\*[ \t]*){3,})$',
);
// `marked.js:972` `lheading`: the heading underline is ` {0,3}(=+|-+) *`
// (spaces only after the markers; a tab is not accepted). A single `=` or
// `-` is enough (`Title\n-` is h2 upstream).
final RegExp _setextUnderline = RegExp(r'^ {0,3}(=+|-+) *$');
// The lheading negative lookahead (`marked.js:972-978`): a line that starts
// a list (`bull + space`, only at column 0), an indented code block (4
// spaces), a fence, a blockquote, an ATX heading (without requiring the
// space after `#`) or a block HTML tag (only when the tag ends the line and
// a newline follows) interrupts the setext heading content.
final RegExp _setextBullStop = RegExp(r'^(?:[*+-]|\d{1,9}[.)]) ');
final RegExp _setextFenceStop = RegExp(r'^ {0,3}(?:`{3,}|~{3,})');
final RegExp _setextQuoteStop = RegExp(r'^ {0,3}>');
final RegExp _setextHeadingStop = RegExp(r'^ {0,3}#{1,6}');
final RegExp _setextHtmlStop = RegExp(r'^ {0,3}<[^\n>]+>$');
// `marked.js:512-516`: a GFM task item content starts with `[ ]`, `[x]` or
// `[X]` followed by at least one space; the marker (and all following
// spaces) is stripped before the item content is parsed.
final RegExp _taskPrefix = RegExp(r'^\[([ xX])\] +');
final RegExp _tableDelimiterCell = RegExp(r'^:?-{3,}:?$');
final RegExp _inlineLink = RegExp(
  r'\[([^\[\]\r\n]+)\]\(((?:[^()\s<>]|\([^()\s<>]*\))+)(?:[ \t]+"((?:[^"\\\r\n]|\\.)*)")?[ \t]*\)',
);
// `marked.js` inline `link` rule with an empty-able label for images:
// `![alt](src "title")`; marked also accepts a single-quoted or parenthesised
// title (`marked.js:1157-1162`).
final RegExp _inlineImage = RegExp(
  r'''!\[([^\[\]\r\n]*)\]\(((?:[^()\s<>]|\([^()\s<>]*\))+)(?:[ \t]+(?:"(?:[^"\\\r\n]|\\.)*"|'(?:[^'\\\r\n]|\\.)*'))?[ \t]*\)''',
);
final RegExp _autolink = RegExp(r'http(s)?://[^\s<>()\[\]]+');
// `marked.js:1147-1155` inline `tag` rule (`comment | </tag> | <tag …> |
// <?…?> | <!A…> | <![CDATA[…]]>`): marked tokenizes these as `html` tokens,
// which the default renderer (`markdownRenderer.ts:550-563`) drops.
final RegExp _htmlInlineTag = RegExp(
  r'(?:'
  r'<!--(?:-?>|[\s\S]*?(?:-->|$))'
  r'|</[a-zA-Z][\w:-]*\s*>'
  r'''|<[a-zA-Z][\w-]*(?:\s+[a-zA-Z:_][\w.:-]*(?:\s*=\s*"[^"]*"|\s*=\s*'[^']*'|\s*=\s*[^\s"'=<>`]+)?)*?\s*/?>'''
  r'|<\?[\s\S]*?\?>'
  r'|<![a-zA-Z]+\s[\s\S]*?>'
  r'|<!\[CDATA\[[\s\S]*?\]\]>'
  r')',
);
// `marked.js:990-1019` block `html` rule's block-level tag names (type 6).
const String _htmlBlockTagNames =
    'address|article|aside|base|basefont|blockquote|body|caption'
    '|center|col|colgroup|dd|details|dialog|dir|div|dl|dt|fieldset|figcaption'
    '|figure|footer|form|frame|frameset|h[1-6]|head|header|hr|html|iframe'
    '|legend|li|link|main|menu|menuitem|meta|nav|noframes|ol|optgroup|option'
    '|p|param|search|section|summary|table|tbody|td|tfoot|th|thead|title'
    '|tr|track|ul';
// Type 1: raw-text tags `<script|pre|style|textarea` (`marked.js:998`).
final RegExp _htmlRawTextOpen = RegExp(
  r'^<(script|pre|style|textarea)[\s>]',
  caseSensitive: false,
);
// Type 6: a block-level tag (`marked.js:1003`). The tag name is followed by
// ` +`, `/>`/`>`, or the end of the line (`marked.js`'s `\n` alternative).
final RegExp _htmlBlockTagOpen = RegExp(
  r'^</?(?:' + _htmlBlockTagNames + r')(?: +|/?>|\s*$)',
  caseSensitive: false,
);
// Type 7: any single tag alone on its line (`marked.js:1004-1005`).
// `_htmlTagAttribute` is marked's `attribute` rule (`marked.js:1009`).
const String _htmlTagAttribute =
    r''' +[a-zA-Z:_][\w.:-]*(?: *= *"[^"\n]*"| *= *'[^'\n]*'| *= *[^\s"'=<>`]+)?''';
final RegExp _htmlSingleTagOpen = RegExp(
  r'^<(?!script|pre|style|textarea)([a-z][\w-]*)(?:' +
      _htmlTagAttribute +
      r')*? */?>(?=[ \t]*$)',
  caseSensitive: false,
);
final RegExp _htmlSingleTagClose = RegExp(
  r'^</(?!script|pre|style|textarea)[a-z][\w-]*\s*>(?=[ \t]*$)',
  caseSensitive: false,
);
// `markdownRenderer.ts:704-769` `allowedMarkdownHtmlTags` =
// `domSanitize.basicMarkupHtmlTags` (`domSanitize.ts:16-77`) + `input`.
const Set<String> _htmlAllowedTags = <String>{
  'a', 'abbr', 'b', 'bdo', 'blockquote', 'br', 'caption', 'cite', 'code',
  'col', 'colgroup', 'dd', 'del', 'details', 'dfn', 'div', 'dl', 'dt', 'em',
  'figcaption', 'figure', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'i',
  'img', 'input', 'ins', 'kbd', 'label', 'li', 'mark', 'ol', 'p', 'pre', 'q',
  'rp', 'rt', 'ruby', 's', 'samp', 'small', 'source', 'span', 'strike',
  'strong', 'sub', 'summary', 'sup', 'table', 'tbody', 'td', 'tfoot', 'th',
  'thead', 'time', 'tr', 'tt', 'u', 'ul', 'var', 'video', 'wbr',
};
// DOMPurify's `DEFAULT_FORBID_CONTENTS` (`dompurify.js:1224-1252`): when a
// tag is removed by the sanitizer, these tags' children are dropped too.
const Set<String> _htmlForbiddenContentTags = <String>{
  'annotation-xml', 'audio', 'colgroup', 'desc', 'foreignobject', 'head',
  'iframe', 'math', 'mi', 'mn', 'mo', 'ms', 'mtext', 'noembed', 'noframes',
  'noscript', 'plaintext', 'script', 'selectedcontent', 'style', 'svg',
  'template', 'thead', 'title', 'video', 'xmp',
};
// DOMPurify's `selfClosingTags` (`dompurify.js:402`).
const Set<String> _htmlVoidTags = <String>{
  'area', 'base', 'br', 'col', 'command', 'embed', 'hr', 'img', 'input',
  'keygen', 'link', 'meta', 'param', 'source', 'track', 'wbr',
};
// `markdownRenderer.ts:739-753` strict `style` attribute regex on `span`.
final RegExp _spanStyleAllowed = RegExp(
  r'^(?:color:(#[0-9a-fA-F]+|var\(--vscode(?:-[a-zA-Z0-9]+)+\));)?'
  r'(?:background-color:(#[0-9a-fA-F]+|var\(--vscode(?:-[a-zA-Z0-9]+)+\));)?'
  r'(?:display:inline-block;)?'
  r'(?:border-radius:[0-9]+px;)?$',
);
// `markdownRenderer.ts:183` alert marker pattern: `^\s*[!(types)]\s*?\n*`
// case-insensitive; the trailing whitespace/newlines are consumed by marked's
// line handling (`\n*` is consumed when the next line continues the same
// paragraph). The port strips only the marker itself so trailing text keeps
// its original spacing.
final RegExp _alertMarker = RegExp(
  r'^\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]',
  caseSensitive: false,
);
// `base/browser/ui/iconLabel/iconLabels.ts:10-30` `labelWithIconsRegex`.
final RegExp _themeIconLabel = RegExp(
  r'(\\)?\$\(([A-Za-z0-9-]+(?:~[A-Za-z]+)?)\)',
);
// `base/common/iconLabels.ts:20-23` `markdownEscapedIconsRegex`: a backslash
// followed by a theme icon; the replacement prepends a second backslash.
final RegExp _escapedThemeIcon = RegExp(
  r'\\(\$\([A-Za-z0-9-]+(?:~[A-Za-z]+)?\))',
);

/// Link schemes the sanitizer allows (`domSanitize.ts:120-137`,
/// `markdownRenderer.ts:773-789`), plus `command` when [isTrusted].
const Set<String> _allowedLinkSchemes = <String>{
  'http', 'https', 'mailto', 'file', 'vscode-file', 'vscode-remote',
  'vscode-remote-resource', 'vscode-notebook-cell', 'internal',
};

/// The HTML default heading scale (`h1..h6` in `em`), used because the hover
/// stylesheet does not override heading font sizes.
const List<double> _headingScale = <double>[2.0, 1.5, 1.17, 1.0, 0.83, 0.67];

/// A horizontal rule (`<hr>`) line: the span API has no layout width, so the
/// rule is a fixed run of box-drawing light horizontal characters
/// (`hoverWidget.css:38-40,45-53` only sets `hr` to `min-width: 100%`).
final String _horizontalRule = '─' * 16;

/// True for a line of spaces only: the blank line that ends marked's type 6/7
/// HTML block (`(?:(?:\n *)+\\n|$)`, `marked.js:1003-1005`).
final RegExp _blankLine = RegExp(r'^ *$');

/// The alert severity → codicon mapping (`markdownRenderer.ts:194-200`).
const Map<String, String> _alertIcons = <String, String>{
  'note': 'info',
  'tip': 'light-bulb',
  'important': 'comment',
  'warning': 'alert',
  'caution': 'stop',
};

class _MarkdownContext {
  const _MarkdownContext({
    required this.baseStyle,
    this.codeBackground,
    this.linkColor,
    this.supportHtml = false,
    this.supportAlertSyntax = false,
    this.isTrusted = false,
    this.baseUri,
    this.onLinkTap,
    this.linkRecognizers,
    this.linkTargets,
    this.kbdBackground,
    this.kbdForeground,
    this.alertColors,
  });

  final TextStyle baseStyle;
  final Color? codeBackground;
  final Color? linkColor;
  final bool supportHtml;
  final bool supportAlertSyntax;
  final bool isTrusted;
  final String? baseUri;
  /// `options.actionHandler` (`markdownRenderer.ts:316-334`, `activateLink`):
  /// called with the raw `data-href` when a link span is tapped.
  final void Function(String href)? onLinkTap;

  /// The [TapGestureRecognizer]s created for the link spans of this parse;
  /// the caller owns and disposes them (a Flutter recognizer is not managed
  /// by [TextSpan]).
  final List<GestureRecognizer>? linkRecognizers;

  /// Receives, for every created link recognizer, its resolved target href
  /// (`activateLink`'s `target.dataset['href']`), so a host hit test can map
  /// the recognizer back to the link target it activates.
  final Map<GestureRecognizer, String>? linkTargets;
  final Color? kbdBackground;
  final Color? kbdForeground;
  final Map<String, Color>? alertColors;
}

InlineSpan parseMonacoMarkdown(
  String source, {
  required TextStyle baseStyle,
  Color? codeBackground,
  Color? linkColor,
  bool supportHtml = false,
  bool supportAlertSyntax = false,
  bool supportThemeIcons = false,
  bool isTrusted = false,
  String? baseUri,
  void Function(String href)? onLinkTap,
  List<GestureRecognizer>? linkRecognizers,
  Map<GestureRecognizer, String>? linkTargets,
  Color? kbdBackground,
  Color? kbdForeground,
  Map<String, Color>? alertColors,
}) {
  assert(onLinkTap == null || linkRecognizers != null);
  final _MarkdownContext ctx = _MarkdownContext(
    baseStyle: baseStyle,
    codeBackground: codeBackground,
    linkColor: linkColor,
    supportHtml: supportHtml,
    supportAlertSyntax: supportAlertSyntax,
    isTrusted: isTrusted,
    baseUri: baseUri,
    onLinkTap: onLinkTap,
    linkRecognizers: linkRecognizers,
    linkTargets: linkTargets,
    kbdBackground: kbdBackground,
    kbdForeground: kbdForeground,
    alertColors: alertColors,
  );
  // `preprocessMarkdownString` (`markdownRenderer.ts:565-580`): truncate long
  // values to 100,000 code units + `…`, and escape escaped theme icons.
  String value = source;
  if (value.length > 100000) {
    value = '${value.substring(0, 100000)}…';
  }
  if (supportThemeIcons) {
    value = value.replaceAllMapped(
      _escapedThemeIcon,
      (Match match) => '\\${match.group(0)}',
    );
  }
  final List<InlineSpan> spans = <InlineSpan>[];
  final List<String> lines = value.split(_lineEnding);
  final List<String> prose = <String>[];
  final TextSpan lineBreak = TextSpan(text: '\n', style: baseStyle);

  void flushProse() {
    if (prose.isEmpty) return;
    _appendInline(spans, prose.join('\n'), baseStyle, ctx);
    prose.clear();
  }

  void startBlock() {
    if (prose.isNotEmpty) {
      flushProse();
      spans.add(lineBreak);
    } else if (spans.isNotEmpty && !_endsWithLineBreak(spans)) {
      spans.add(lineBreak);
    }
  }

  // True while the previous prose line continues an open paragraph (a blank
  // line, block or table ends it). Only block HTML type 6 and raw-text/comment
  // HTML blocks interrupt a paragraph; the marked block `html` rule's type 7
  // (`marked.js:1004-1005`) requires the tag to start a new block, and the
  // paragraph rule only interrupts on block tags (`marked.js:1019-1020`).
  bool paragraphOpen = false;
  // The open paragraph's lines can still become a setext heading while its
  // first line satisfies lheading's negative lookahead (`marked.js:972-978`).
  bool paragraphSetextAllowed = false;

  for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final String line = lines[lineIndex];
    final RegExpMatch? fence = _fence.firstMatch(line);
    final String? fenceMarker = fence?.group(1);
    final bool opensFence =
        fenceMarker != null &&
        (fenceMarker[0] == '~' || !fence!.group(2)!.contains('`'));
    final RegExpMatch? heading = _heading.firstMatch(line);
    final bool isHr = _hrLine.hasMatch(line);
    final RegExpMatch? quote = _quote.firstMatch(line);
    // `- - -` is a horizontal rule before it is a list item (`marked.js:412`).
    final RegExpMatch? item = isHr || opensFence || heading != null
        ? null
        : _listItem.firstMatch(line);
    final bool startsBlock =
        opensFence || heading != null || isHr || quote != null || item != null;

    // Block HTML: the default renderer drops the whole token
    // (`markdownRenderer.ts:550-563`, `supportHtml` off,
    // `htmlContent.ts:60,68`). With `supportHtml` the tags are processed by
    // the inline HTML handler so the sanitizer's allow-list applies.
    if (!startsBlock) {
      final int? htmlEnd = _htmlBlockEnd(
        lines,
        lineIndex,
        allowSingleTag: !paragraphOpen,
      );
      if (htmlEnd != null) {
        startBlock();
        paragraphOpen = false;
        if (supportHtml) {
          _appendInline(
            spans,
            lines.sublist(lineIndex, htmlEnd + 1).join('\n'),
            baseStyle,
            ctx,
          );
          if (htmlEnd + 1 < lines.length) spans.add(lineBreak);
        }
        lineIndex = htmlEnd;
        continue;
      }
    }

    // GFM table: a header row carrying at least one `|` followed by a
    // delimiter row of `:?-{3,}:?` cells (`marked` gfmTable).
    if (!startsBlock &&
        line.contains('|') &&
        lineIndex + 1 < lines.length &&
        _isTableDelimiter(lines[lineIndex + 1])) {
      startBlock();
      final List<List<String>> rows = <List<String>>[_tableCells(line)];
      lineIndex += 2;
      while (lineIndex < lines.length &&
          lines[lineIndex].contains('|') &&
          !_isTableDelimiter(lines[lineIndex]) &&
          !_quote.hasMatch(lines[lineIndex]) &&
          !_listItem.hasMatch(lines[lineIndex])) {
        rows.add(_tableCells(lines[lineIndex]));
        lineIndex++;
      }
      lineIndex--;
      for (int row = 0; row < rows.length; row++) {
        if (row > 0) spans.add(lineBreak);
        _appendTableRow(
          spans,
          rows[row],
          ctx,
          header: row == 0,
        );
      }
      if (lineIndex + 1 < lines.length) spans.add(lineBreak);
      paragraphOpen = false;
      continue;
    }

    // Setext heading (`marked.js:972` lheading rule): runs after the block
    // tokens above and before paragraph (`marked.js:1428-1445`), so
    // `Title\n---` is h2 while a standalone `---` stays a horizontal rule.
    // The underline line matches the block `hr` rule, so check it before the
    // `hr` branch; an open paragraph's accumulated lines supply the content.
    if (!opensFence && heading == null && quote == null &&
        !_blankLine.hasMatch(line)) {
      final RegExpMatch? underline = _setextUnderline.firstMatch(line);
      if (underline != null && paragraphOpen && paragraphSetextAllowed) {
        final String marker = underline.group(1)!;
        _appendInline(
          spans,
          prose.join('\n'),
          _headingStyle(baseStyle, marker[0] == '=' ? 1 : 2),
          ctx,
        );
        prose.clear();
        paragraphOpen = false;
        paragraphSetextAllowed = false;
        if (lineIndex + 1 < lines.length) spans.add(lineBreak);
        continue;
      }
      if (underline != null && !paragraphOpen) {
        // A standalone underline (`---`, `===`) is not a setext heading.
      } else if (!paragraphOpen && !isHr) {
        final ({int end, int level, String content})? setext =
            _matchSetext(lines, lineIndex);
        if (setext != null) {
          startBlock();
          _appendInline(
            spans,
            setext.content,
            _headingStyle(baseStyle, setext.level),
            ctx,
          );
          lineIndex = setext.end;
          if (lineIndex + 1 < lines.length) spans.add(lineBreak);
          paragraphOpen = false;
          continue;
        }
      }
    }

    if (!startsBlock) {
      prose.add(line);
      paragraphOpen = line.trim().isNotEmpty;
      if (paragraphOpen) {
        // `marked.js:972-978`: every line inside the lheading content group
        // must not match the negative lookahead (`bull `, `blockCode`,
        // `fences`, `blockquote`, `heading`, `html`).
        if (prose.length == 1) {
          paragraphSetextAllowed = !_setextLineStops(
            line,
            hasNewline: lineIndex < lines.length - 1,
          );
        } else if (paragraphSetextAllowed &&
            _setextLineStops(line, hasNewline: lineIndex < lines.length - 1)) {
          paragraphSetextAllowed = false;
        }
      } else {
        paragraphSetextAllowed = false;
      }
      continue;
    }
    startBlock();
    paragraphOpen = false;

    if (opensFence) {
      final int closeIndex = _fencedCodeEnd(lines, lineIndex, fenceMarker);
      spans.add(
        TextSpan(
          text: lines.sublist(lineIndex + 1, closeIndex).join('\n'),
          style: _codeStyle(baseStyle, codeBackground),
        ),
      );
      lineIndex = closeIndex;
    } else if (heading != null) {
      final int level = heading.group(1)!.length;
      final String title = (heading.group(2) ?? '')
          .trimRight()
          .replaceFirst(_closingHashes, '')
          .trimRight();
      _appendInline(
        spans,
        title,
        _headingStyle(baseStyle, level),
        ctx,
      );
    } else if (isHr) {
      // `<hr>` (`marked.js:1715-1717`): the span API has no layout width, so
      // the rule is a fixed run of box-drawing light horizontal characters.
      spans.add(TextSpan(text: _horizontalRule, style: baseStyle));
    } else if (quote != null) {
      final TextStyle quoteStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
      );
      // Alert syntax only applies when this line is the first of the
      // blockquote token (`createAlertBlockquoteRenderer` inspects the first
      // paragraph's first inline `text` token, `markdownRenderer.ts:164-211`).
      final bool firstQuoteLine =
          lineIndex == 0 || !_quote.hasMatch(lines[lineIndex - 1]);
      final ({String severity, String label, String icon, String rest})?
          alert = supportAlertSyntax && firstQuoteLine
          ? _matchAlertQuote(quote.group(1)!)
          : null;
      spans.add(TextSpan(text: '│ ', style: quoteStyle));
      if (alert != null) {
        final TextStyle titleStyle = quoteStyle.copyWith(
          fontWeight: FontWeight.bold,
          color: alertColors?[alert.severity] ?? quoteStyle.color,
        );
        final InlineSpan? icon = _themeIconSpan(alert.icon, titleStyle);
        if (icon != null) spans.add(icon);
        spans.add(TextSpan(text: alert.label, style: titleStyle));
        if (alert.rest.trim().isNotEmpty) {
          _appendInline(spans, alert.rest, quoteStyle, ctx);
        }
      } else {
        _appendInline(spans, quote.group(1)!, quoteStyle, ctx);
      }
    } else if (item != null) {
      final String marker = item.group(2)!;
      final String displayMarker = marker.length == 1 ? '•' : marker;
      final String content = item.group(3)!;
      final RegExpMatch? task = _taskPrefix.firstMatch(content);
      if (task != null) {
        // `marked.js:1730-1760` renders a task item as
        // `<input [checked=""] disabled="" type="checkbox"> ` before the
        // item content; `renderedMarkdown.css:19-21` removes the bullet
        // (`li:has(input[type=checkbox]) { list-style-type: none; }`).
        final bool checked = task.group(1) != ' ';
        spans.add(
          TextSpan(
            text: '${item.group(1)}${checked ? '☑' : '☐'} ',
            style: baseStyle,
          ),
        );
        _appendInline(spans, content.substring(task.end), baseStyle, ctx);
      } else {
        spans.add(
          TextSpan(text: '${item.group(1)}$displayMarker ', style: baseStyle),
        );
        _appendInline(spans, content, baseStyle, ctx);
      }
    }

    if (lineIndex + 1 < lines.length) spans.add(lineBreak);
  }

  flushProse();
  if (spans.isEmpty) {
    return TextSpan(text: '', style: baseStyle);
  }
  final TextSpan root = TextSpan(children: spans);
  // `markdownRenderer.ts:252-256`: with `supportThemeIcons`, the rendered
  // output is rewritten by `renderLabelWithIcons` after marked runs.
  return supportThemeIcons ? _rewriteThemeIcons(root) : root;
}

/// Renders a [MonacoMarkdownString] using its `MarkdownString` flags
/// (`supportHtml`, `supportAlertSyntax`, `supportThemeIcons`, `isTrusted`,
/// `baseUri`). Style parameters that are not flags stay separate.
InlineSpan parseMonacoMarkdownString(
  MonacoMarkdownString markdown, {
  required TextStyle baseStyle,
  Color? codeBackground,
  Color? linkColor,
  Color? kbdBackground,
  Color? kbdForeground,
  Map<String, Color>? alertColors,
  void Function(String href)? onLinkTap,
  List<GestureRecognizer>? linkRecognizers,
  Map<GestureRecognizer, String>? linkTargets,
}) => parseMonacoMarkdown(
  markdown.value,
  baseStyle: baseStyle,
  codeBackground: codeBackground,
  linkColor: linkColor,
  supportHtml: markdown.supportHtml,
  supportAlertSyntax: markdown.supportAlertSyntax,
  supportThemeIcons: markdown.supportThemeIcons,
  isTrusted: markdown.isTrusted,
  baseUri: markdown.baseUri,
  onLinkTap: onLinkTap,
  linkRecognizers: linkRecognizers,
  linkTargets: linkTargets,
  kbdBackground: kbdBackground,
  kbdForeground: kbdForeground,
  alertColors: alertColors,
);

/// `marked.js:972-978` lheading match starting at [index]: the content lines
/// (at least the first) followed by an underline of `=+` or `-+` with at
/// most three leading spaces and only trailing spaces. Returns the underline
/// line index, the heading level (1 for `=`, 2 for `-`) and the raw content.
({int end, int level, String content})? _matchSetext(
  List<String> lines,
  int index,
) {
  final String first = lines[index];
  if (first.trim().isEmpty) return null;
  if (_setextLineStops(first, hasNewline: index < lines.length - 1)) {
    return null;
  }
  final List<String> content = <String>[first];
  int j = index;
  while (j + 1 < lines.length) {
    final String next = lines[j + 1];
    final RegExpMatch? underline = _setextUnderline.firstMatch(next);
    if (underline != null) {
      final String marker = underline.group(1)!;
      return (
        end: j + 1,
        level: marker[0] == '=' ? 1 : 2,
        content: content.join('\n'),
      );
    }
    if (next.trim().isEmpty) return null;
    if (_setextLineStops(next, hasNewline: j + 1 < lines.length - 1)) {
      return null;
    }
    content.add(next);
    j++;
  }
  return null;
}

bool _setextLineStops(String line, {required bool hasNewline}) =>
    _setextBullStop.hasMatch(line) ||
    line.startsWith('    ') ||
    _setextFenceStop.hasMatch(line) ||
    _setextQuoteStop.hasMatch(line) ||
    _setextHeadingStop.hasMatch(line) ||
    (hasNewline && _setextHtmlStop.hasMatch(line));

/// If a blockquote line starts with `[!NOTE]` / `[!TIP]` / `[!IMPORTANT]` /
/// `[!WARNING]` / `[!CAUTION]` (case-insensitive, optional leading
/// whitespace), returns the lowercase severity, its capitalized label, the
/// codicon name and the line content after the marker. Mirrors
/// `createAlertBlockquoteRenderer` (`markdownRenderer.ts:164-211`).
({String severity, String label, String icon, String rest})?
_matchAlertQuote(String content) {
  final RegExpMatch? match = _alertMarker.firstMatch(content);
  if (match == null) return null;
  final String severity = match.group(1)!.toLowerCase();
  final String label =
      severity[0].toUpperCase() + severity.substring(1).toLowerCase();
  return (
    severity: severity,
    label: label,
    icon: _alertIcons[severity]!,
    rest: content.substring(match.end),
  );
}

/// If `lines[index]` starts a marked block HTML token (`marked.js`'s block
/// `html` rule, `marked.js:997-1019`), returns the index of the token's last
/// line; otherwise `null`. The default renderer drops the token entirely
/// (`markdownRenderer.ts:550-563`, `supportHtml` off — `htmlContent.ts:60,68`),
/// so the port skips those lines; with `supportHtml` the caller keeps them.
///
/// Raw-text tags (`script|pre|style|textarea`), comments, processing
/// instructions, declarations and CDATA end at their closing marker; block
/// tags (type 6, `marked.js:1003`) and single tags alone on a line (type 7,
/// `marked.js:1004-1005`) continue to the next blank line (or the end).
/// [allowSingleTag] is false while a paragraph is open, because type 7 does
/// not interrupt a paragraph (`marked.js:1019-1020`).
int? _htmlBlockEnd(
  List<String> lines,
  int index, {
  required bool allowSingleTag,
}) {
  final String line = lines[index];
  int indent = 0;
  while (indent < line.length && indent < 4 && line[indent] == ' ') {
    indent++;
  }
  if (indent > 3 || indent >= line.length || line[indent] != '<') return null;
  final String rest = line.substring(indent);
  // Type 1: `<script|pre|style|textarea` followed by `[\s>]`.
  final RegExpMatch? raw = _htmlRawTextOpen.firstMatch(rest);
  if (raw != null) {
    final String name = raw.group(1)!.toLowerCase();
    final RegExp close = RegExp('</$name>', caseSensitive: false);
    for (int i = index; i < lines.length; i++) {
      if (close.hasMatch(lines[i])) return i;
    }
    return lines.length - 1;
  }
  // Type 2: comment `<!--…` ends at `-->` (`-?>` also closes `<!-->`).
  if (rest.startsWith('<!--')) return _htmlCloseLine(lines, index, '-->');
  // Type 3: processing instruction `<?…?>`.
  if (rest.startsWith('<?')) return _htmlCloseLine(lines, index, '?>');
  // Type 5: CDATA `<![CDATA[…]]>` (checked before a declaration).
  if (rest.startsWith('<![CDATA[')) {
    return _htmlCloseLine(lines, index, ']]>');
  }
  // Type 4: declaration `<!A…>` (case-insensitive: `marked.js` html rule uses
  // the `i` flag, so `<!doctype html>` counts as a declaration too).
  if (rest.length > 2 && rest.startsWith('<!') && _isAsciiLetter(rest[2])) {
    return _htmlCloseLine(lines, index, '>');
  }
  final bool singleTag =
      _htmlSingleTagOpen.hasMatch(rest) || _htmlSingleTagClose.hasMatch(rest);
  if (!_htmlBlockTagOpen.hasMatch(rest) && !(allowSingleTag && singleTag)) {
    return null;
  }
  for (int i = index + 1; i < lines.length; i++) {
    if (_blankLine.hasMatch(lines[i])) return i;
  }
  return lines.length - 1;
}

/// Index of the first line at or after [index] containing [marker], or the
/// last line when the marker never closes (`$` in marked's regexes).
int _htmlCloseLine(List<String> lines, int index, String marker) {
  for (int i = index; i < lines.length; i++) {
    if (lines[i].contains(marker)) return i;
  }
  return lines.length - 1;
}

bool _isAsciiLetter(String char) {
  final int code = char.codeUnitAt(0);
  return (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);
}

bool _endsWithLineBreak(List<InlineSpan> spans) {
  if (spans.isEmpty) return false;
  final InlineSpan last = spans.last;
  return last is TextSpan && last.text == '\n';
}

/// Index of the closing fence line (or `lines.length` when unclosed).
int _fencedCodeEnd(List<String> lines, int openIndex, String fenceMarker) {
  for (int i = openIndex + 1; i < lines.length; i++) {
    final RegExpMatch? closingFence = _fence.firstMatch(lines[i]);
    final String? closingMarker = closingFence?.group(1);
    if (closingMarker != null &&
        closingMarker[0] == fenceMarker[0] &&
        closingMarker.length >= fenceMarker.length &&
        closingFence!.group(2)!.trim().isEmpty) {
      return i;
    }
  }
  return lines.length;
}

bool _isTableDelimiter(String line) {
  if (!line.contains('|')) return false;
  final List<String> cells = _tableCells(line);
  if (cells.length < 2) return false;
  return cells.every(_tableDelimiterCell.hasMatch);
}

List<String> _tableCells(String line) {
  String trimmed = line.trim();
  if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
  if (trimmed.endsWith('|')) trimmed = trimmed.substring(0, trimmed.length - 1);
  return trimmed
      .split('|')
      .map((String cell) => cell.trim())
      .toList(growable: false);
}

void _appendTableRow(
  List<InlineSpan> spans,
  List<String> cells,
  _MarkdownContext ctx, {
  required bool header,
}) {
  final TextStyle cellStyle = header
      ? ctx.baseStyle.copyWith(fontWeight: FontWeight.bold)
      : ctx.baseStyle;
  for (int i = 0; i < cells.length; i++) {
    if (i > 0) spans.add(TextSpan(text: ' ', style: cellStyle));
    _appendInline(spans, cells[i], cellStyle, ctx);
  }
}

TextStyle _headingStyle(TextStyle baseStyle, int level) {
  final double size = baseStyle.fontSize ?? 14;
  return baseStyle.copyWith(
    fontWeight: FontWeight.bold,
    fontSize: size * _headingScale[level - 1],
  );
}

TextStyle _codeStyle(TextStyle baseStyle, Color? codeBackground) =>
    baseStyle.copyWith(
      fontFamily: 'monospace',
      backgroundColor:
          codeBackground ??
          baseStyle.color?.withValues(alpha: 0.12) ??
          const Color(0x1F808080),
    );

/// `renderedMarkdown.css:6-17`:
/// `kbd { background-color: var(--vscode-keybindingLabel-background);
/// color: var(--vscode-keybindingLabel-foreground); border: 1px solid
/// var(--vscode-keybindingLabel-border); border-bottom-color:
/// var(--vscode-keybindingLabel-bottomBorder); box-shadow: inset 0 -1px 0
/// var(--vscode-widget-shadow); border-radius: 3px; padding: 1px 3px; }`
/// plus the browser default monospace `kbd` font. `TextStyle` can paint the
/// background and foreground only; border/radius/padding/shadow are not
/// representable in an `InlineSpan`.
TextStyle _kbdStyle(TextStyle baseStyle, _MarkdownContext ctx) =>
    baseStyle.copyWith(
      fontFamily: 'monospace',
      backgroundColor:
          ctx.kbdBackground ??
          baseStyle.color?.withValues(alpha: 0.12) ??
          const Color(0x1F808080),
      color: ctx.kbdForeground ?? baseStyle.color,
    );

/// HTML inline tag styles for the allowed inline elements
/// (`markdownRenderer.ts:704-769`, `renderedMarkdown.css:6-17`, browser
/// defaults for `b`/`i`/`code`/`s`/`u`/`small`/`mark`).
TextStyle? _htmlTagStyle(
  String name,
  TextStyle style,
  _MarkdownContext ctx,
) {
  switch (name) {
    case 'b':
    case 'strong':
      return style.copyWith(fontWeight: FontWeight.bold);
    case 'i':
    case 'em':
    case 'cite':
    case 'var':
    case 'dfn':
      return style.copyWith(fontStyle: FontStyle.italic);
    case 'code':
      return _codeStyle(style, ctx.codeBackground);
    case 'tt':
    case 'samp':
      return style.copyWith(fontFamily: 'monospace');
    case 'kbd':
      return _kbdStyle(style, ctx);
    case 's':
    case 'del':
    case 'strike':
      return style.copyWith(
        decoration: TextDecoration.combine(<TextDecoration>[
          if (style.decoration case final TextDecoration decoration) decoration,
          TextDecoration.lineThrough,
        ]),
      );
    case 'u':
    case 'ins':
      return style.copyWith(
        decoration: TextDecoration.combine(<TextDecoration>[
          if (style.decoration case final TextDecoration decoration) decoration,
          TextDecoration.underline,
        ]),
      );
    case 'small':
      return style.copyWith(fontSize: (style.fontSize ?? 14) * 0.833);
    case 'mark':
      return style.copyWith(
        backgroundColor: const Color(0xFFFFFF00),
        color: const Color(0xFF000000),
      );
    default:
      return null;
  }
}

bool _isAllowedLinkHref(String href, _MarkdownContext ctx) {
  if (href.isEmpty) return false;
  if (href.startsWith('#')) return true;
  final RegExpMatch? scheme = RegExp(
    r'^([a-zA-Z][a-zA-Z0-9+.-]*):',
  ).firstMatch(href);
  if (scheme != null) {
    final String name = scheme.group(1)!.toLowerCase();
    if (name == 'command') {
      // `rewriteRenderedLinks` (`markdownRenderer.ts:491-496`): `command:`
      // links require `isTrusted`; `_workbench.downloadResource` is always
      // dropped.
      if (!ctx.isTrusted) return false;
      return !RegExp(
        r'^command:(///)?_workbench\.downloadResource',
        caseSensitive: false,
      ).hasMatch(href);
    }
    return _allowedLinkSchemes.contains(name);
  }
  // Relative target: the sanitizer allows it only with a `baseUri`
  // (`domSanitize.ts:120-137` `allowRelativePaths`).
  return ctx.baseUri != null;
}

/// `resolveWithBaseUri` (`base/common/htmlContent.ts:306-317`): a target with
/// a scheme is unchanged; otherwise it is resolved against [baseUri] (its
/// directory when the base path does not end with `/`, `resolvePath`).
/// Activated links resolve here before `actionHandler` (`activateLink`
/// `markdownRenderer.ts:581-600`).
String _resolveLinkHref(String href, String? baseUri) {
  if (baseUri == null) return href;
  if (RegExp(r'^\w[\w\d+.-]*:').hasMatch(href)) return href;
  try {
    return Uri.parse(baseUri).resolve(href).toString();
  } catch (_) {
    return href;
  }
}

/// Creates a [TapGestureRecognizer] for [href] (`activateLink`) and records it
/// in [ctx.linkRecognizers] for disposal.
TapGestureRecognizer _createLinkRecognizer(
  String href,
  _MarkdownContext ctx,
) {
  final void Function(String href) onLinkTap = ctx.onLinkTap!;
  final String resolved = _resolveLinkHref(href, ctx.baseUri);
  final TapGestureRecognizer recognizer = TapGestureRecognizer()
    ..onTap = () => onLinkTap(resolved);
  ctx.linkRecognizers!.add(recognizer);
  ctx.linkTargets?[recognizer] = resolved;
  return recognizer;
}

/// Clones the label spans [spans] added since [start] so every text leaf
/// carries a tap recognizer for [href] (upstream the whole `<a>` element is
/// clickable, its children included; a Flutter `TextSpan` only dispatches taps
/// that directly hit its own text, `text_span.dart:114-127`).
void _attachLinkTap(
  List<InlineSpan> spans,
  int start,
  String href,
  _MarkdownContext ctx,
) {
  if (ctx.onLinkTap == null) return;
  final List<InlineSpan> label = spans.sublist(start);
  spans.removeRange(start, spans.length);
  InlineSpan attach(InlineSpan span) {
    if (span is! TextSpan) return span;
    final bool hasText = span.text != null && span.text!.isNotEmpty;
    final TapGestureRecognizer? recognizer = hasText
        ? _createLinkRecognizer(href, ctx)
        : null;
    final List<InlineSpan>? children = span.children;
    return TextSpan(
      text: span.text,
      style: span.style,
      recognizer: recognizer,
      children: children?.map(attach).toList(growable: false),
    );
  }

  spans.addAll(label.map(attach));
}

/// Parses a `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA` colour.
Color? _parseHexColor(String? hex) {
  if (hex == null || !hex.startsWith('#')) return null;
  String digits = hex.substring(1);
  if (digits.length == 3 || digits.length == 4) {
    digits = digits
        .split('')
        .map((String char) => '$char$char')
        .join();
  }
  if (digits.length != 6 && digits.length != 8) return null;
  final int? value = int.tryParse(digits, radix: 16);
  if (value == null) return null;
  return Color(digits.length == 6 ? 0xFF000000 | value : value);
}

({Color? color, Color? background}) _parseSpanStyle(String style) {
  final RegExpMatch? match = _spanStyleAllowed.firstMatch(style);
  if (match == null) return (color: null, background: null);
  return (
    color: _parseHexColor(match.group(1)),
    background: _parseHexColor(match.group(2)),
  );
}

class _HtmlOpenTag {
  _HtmlOpenTag({
    required this.name,
    required this.previousStyle,
    this.hrefSuffix,
    this.href,
    this.labelStart,
  });

  final String name;
  final TextStyle previousStyle;
  final String? hrefSuffix;

  /// The allowed `href` of an `<a>` tag (`rewriteRenderedLinks`); null when
  /// the tag has no allowed target or is not a link.
  final String? href;

  /// The index in the inline [spans] list where the `<a>` label started, so
  /// the spans can be made tappable when the tag closes.
  final int? labelStart;
}

({String name, bool closing, bool selfClosing, Map<String, String> attrs})?
_parseHtmlTag(String raw) {
  final RegExpMatch? match = RegExp(
    r'^<(/?)([a-zA-Z][\w:-]*)([\s\S]*?)>$',
  ).firstMatch(raw);
  if (match == null) return null;
  String attrsText = match.group(3) ?? '';
  bool selfClosing = false;
  if (attrsText.endsWith('/')) {
    selfClosing = true;
    attrsText = attrsText.substring(0, attrsText.length - 1);
  }
  final Map<String, String> attrs = <String, String>{};
  final RegExp attrRegex = RegExp(
    r'''([a-zA-Z_:][\w.:-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?''',
  );
  for (final RegExpMatch attr in attrRegex.allMatches(attrsText)) {
    final String name = attr.group(1)!.toLowerCase();
    if (attrs.containsKey(name)) continue;
    attrs[name] = attr.group(2) ?? attr.group(3) ?? attr.group(4) ?? '';
  }
  return (
    name: match.group(2)!.toLowerCase(),
    closing: match.group(1) == '/',
    selfClosing: selfClosing,
    attrs: attrs,
  );
}

TextStyle _linkStyle(TextStyle baseStyle, Color? linkColor) =>
    baseStyle.copyWith(
      decoration: TextDecoration.combine(<TextDecoration>[
        if (baseStyle.decoration case final TextDecoration decoration)
          decoration,
        TextDecoration.underline,
      ]),
      color: linkColor,
    );

void _appendInline(
  List<InlineSpan> spans,
  String source,
  TextStyle startStyle,
  _MarkdownContext ctx,
) {
  final StringBuffer plain = StringBuffer();
  TextStyle currentStyle = startStyle;
  final List<_HtmlOpenTag> openTags = <_HtmlOpenTag>[];

  void flushPlain() {
    if (plain.isEmpty) return;
    spans.add(TextSpan(text: plain.toString(), style: currentStyle));
    plain.clear();
  }

  TextStyle linkStyle() => _linkStyle(currentStyle, ctx.linkColor);

  int i = 0;
  while (i < source.length) {
    // Inline escape (`marked`'s `escape` rule): `\` before ASCII punctuation
    // renders that character literally.
    if (source[i] == '\\' &&
        i + 1 < source.length &&
        _isEscapable(source[i + 1])) {
      plain.write(source[i + 1]);
      i += 2;
      continue;
    }
    if (source.startsWith('`', i)) {
      final int close = source.indexOf('`', i + 1);
      if (close != -1) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 1, close),
            style: _codeStyle(currentStyle, ctx.codeBackground),
          ),
        );
        i = close + 1;
        continue;
      }
    }
    if (source.startsWith('~~', i)) {
      final int close = source.indexOf('~~', i + 2);
      if (close != -1 && close > i + 2) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 2, close),
            style: currentStyle.copyWith(
              decoration: TextDecoration.combine(<TextDecoration>[
                if (currentStyle.decoration
                    case final TextDecoration decoration)
                  decoration,
                TextDecoration.lineThrough,
              ]),
            ),
          ),
        );
        i = close + 2;
        continue;
      }
    }
    if (source.startsWith('**', i)) {
      final int close = source.indexOf('**', i + 2);
      if (close != -1 && close > i + 2) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 2, close),
            style: currentStyle.copyWith(fontWeight: FontWeight.bold),
          ),
        );
        i = close + 2;
        continue;
      }
    }
    if (source[i] == '*' && (i + 1 >= source.length || source[i + 1] != '*')) {
      final int close = source.indexOf('*', i + 1);
      if (close != -1 && close > i + 1) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 1, close),
            style: currentStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        i = close + 1;
        continue;
      }
    }
    if (source.startsWith('![', i)) {
      // Image `![alt](src "title")`: upstream `renderImage`
      // (`markdownRenderer.ts:95-113`) turns it into an `<img alt src title>`
      // element, which paints no text; the hover widget extracts images into
      // their own rows (`_hoverImagesFor`), so the span contributes nothing.
      final Match? image = _inlineImage.matchAsPrefix(source, i);
      if (image != null) {
        i = image.end;
        continue;
      }
    }
    if (source[i] == '[' && (i == 0 || source[i - 1] != '!')) {
      final Match? link = _inlineLink.matchAsPrefix(source, i);
      if (link != null) {
        final String href = link.group(2)!;
        final bool allowed = _isAllowedLinkHref(href, ctx);
        flushPlain();
        final int labelStart = spans.length;
        _appendInline(
          spans,
          link.group(1)!,
          allowed ? linkStyle() : currentStyle,
          ctx,
        );
        if (allowed) {
          if (ctx.onLinkTap != null) {
            // `activateLink` (`markdownRenderer.ts:581-600`): tapping the
            // link's label runs the action handler with the href. Upstream
            // renders `<a>label</a>` only, so the `(href)` suffix is omitted.
            _attachLinkTap(spans, labelStart, href, ctx);
          } else {
            // The documentation span API has no link activation callback or
            // tooltip; the href stays as plain text after the label so the
            // target is not lost. (`title` only feeds the unavailable tooltip
            // upstream.) A target the sanitizer strips leaves only the label
            // (`rewriteRenderedLinks`, `markdownRenderer.ts:486-508`).
            spans.add(TextSpan(text: ' ($href)', style: currentStyle));
          }
        }
        i = link.end;
        continue;
      }
    }
    if (source.startsWith('http://', i) || source.startsWith('https://', i)) {
      final Match? autolink = _autolink.matchAsPrefix(source, i);
      if (autolink != null) {
        flushPlain();
        final String href = autolink.group(0)!;
        spans.add(
          TextSpan(
            text: href,
            style: linkStyle(),
            recognizer: ctx.onLinkTap == null
                ? null
                : _createLinkRecognizer(href, ctx),
          ),
        );
        i = autolink.end;
        continue;
      }
    }
    if (source[i] == '<') {
      // Inline HTML tag (`marked.js:1147-1155` `tag` rule): the default
      // renderer returns `''` for html tokens (`markdownRenderer.ts:550-563`),
      // so `<kbd>Ctrl</kbd>` -> `Ctrl`, `<b>bold</b>` -> `bold`; the tags are
      // skipped and their inner text stays as ordinary text. With
      // `supportHtml` the allowed tags are kept and mapped onto `TextStyle`.
      final Match? tag = _htmlInlineTag.matchAsPrefix(source, i);
      if (tag != null) {
        final String raw = tag.group(0)!;
        if (!ctx.supportHtml) {
          i = tag.end;
          continue;
        }
        // Comments, processing instructions, declarations and CDATA are
        // removed by the sanitizer; their content is part of the token.
        if (raw.startsWith('<!--') ||
            raw.startsWith('<?') ||
            raw.startsWith('<![CDATA[') ||
            (raw.startsWith('<!') &&
                raw.length > 2 &&
                _isAsciiLetter(raw[2]))) {
          i = tag.end;
          continue;
        }
        final ({String name, bool closing, bool selfClosing, Map<String, String> attrs})? parsed = _parseHtmlTag(raw);
        if (parsed == null) {
          i = tag.end;
          continue;
        }
        if (parsed.name == 'input' || parsed.name == 'img') {
          // Images paint no text; only checkbox inputs survive the sanitizer
          // (disabled) and paint a checkbox without text. Both are dropped
          // from the text content (`markdownRenderer.ts:337-352`).
          i = tag.end;
          continue;
        }
        if (parsed.closing) {
          int matchIndex = -1;
          for (int k = openTags.length - 1; k >= 0; k--) {
            if (openTags[k].name == parsed.name) {
              matchIndex = k;
              break;
            }
          }
          if (matchIndex != -1) {
            flushPlain();
            while (openTags.length > matchIndex + 1) {
              openTags.removeLast();
            }
            final _HtmlOpenTag closed = openTags.removeLast();
            currentStyle = closed.previousStyle;
            if (closed.href != null &&
                closed.labelStart != null &&
                ctx.onLinkTap != null) {
              _attachLinkTap(spans, closed.labelStart!, closed.href!, ctx);
            } else if (closed.hrefSuffix != null) {
              spans.add(
                TextSpan(text: closed.hrefSuffix!, style: currentStyle),
              );
            }
          }
          i = tag.end;
          continue;
        }
        if (_htmlForbiddenContentTags.contains(parsed.name)) {
          // Remove the element and its content (DOMPurify
          // `DEFAULT_FORBID_CONTENTS`, `dompurify.js:1224-1252`).
          final RegExp close = RegExp(
            '</${RegExp.escape(parsed.name)}\\s*>',
            caseSensitive: false,
          );
          final Match? closeMatch = close.firstMatch(
            source.substring(tag.end),
          );
          i = closeMatch != null ? tag.end + closeMatch.end : source.length;
          continue;
        }
        final bool selfClosing =
            parsed.selfClosing || _htmlVoidTags.contains(parsed.name);
        if (!_htmlAllowedTags.contains(parsed.name)) {
          // Disallowed tag removed, content kept.
          i = tag.end;
          continue;
        }
        if (parsed.name == 'br' && !parsed.closing) {
          flushPlain();
          spans.add(TextSpan(text: '\n', style: currentStyle));
          i = tag.end;
          continue;
        }
        if (parsed.name == 'hr') {
          flushPlain();
          spans.add(TextSpan(text: '\n', style: currentStyle));
          i = tag.end;
          continue;
        }
        if (selfClosing) {
          flushPlain();
          i = tag.end;
          continue;
        }
        flushPlain();
        TextStyle? newStyle;
        String? hrefSuffix;
        String? linkHref;
        final int linkLabelStart = spans.length;
        if (parsed.name == 'a') {
          final String? href = parsed.attrs['href'];
          if (href != null && _isAllowedLinkHref(href, ctx)) {
            newStyle = linkStyle();
            if (ctx.onLinkTap != null) {
              linkHref = href;
            } else {
              hrefSuffix = ' ($href)';
            }
          }
        } else if (parsed.name == 'span') {
          final String? styleAttr = parsed.attrs['style'];
          if (styleAttr != null) {
            final ({Color? color, Color? background}) parsedStyle =
                _parseSpanStyle(styleAttr);
            if (parsedStyle.color != null ||
                parsedStyle.background != null) {
              newStyle = currentStyle.copyWith(
                color: parsedStyle.color ?? currentStyle.color,
                backgroundColor:
                    parsedStyle.background ?? currentStyle.backgroundColor,
              );
            }
          }
        } else {
          newStyle = _htmlTagStyle(parsed.name, currentStyle, ctx);
        }
        openTags.add(
          _HtmlOpenTag(
            name: parsed.name,
            previousStyle: currentStyle,
            hrefSuffix: hrefSuffix,
            href: linkHref,
            labelStart: linkHref == null ? null : linkLabelStart,
          ),
        );
        if (newStyle != null) currentStyle = newStyle;
        i = tag.end;
        continue;
      }
    }
    if (source[i] == '\n') {
      flushPlain();
      spans.add(TextSpan(text: '\n', style: currentStyle));
      i++;
      continue;
    }
    plain.write(source[i]);
    i++;
  }
  flushPlain();
}

/// Rebuilds `TextSpan` trees with `renderLabelWithIcons`
/// (`base/browser/ui/iconLabel/iconLabels.ts:10-30`) applied to every text
/// node: `$(name)` becomes a codicon `WidgetSpan`, an escaped `\$(name)`
/// becomes the literal `$(name)` (without the backslash), and an unknown
/// name is dropped (upstream's empty codicon span paints no glyph).
InlineSpan _rewriteThemeIcons(InlineSpan span) {
  if (span is! TextSpan) return span;
  final TextStyle style = span.style ?? const TextStyle();
  final List<InlineSpan>? children = span.children;
  List<InlineSpan>? newChildren;
  if (children != null) {
    bool changed = false;
    final List<InlineSpan> list = <InlineSpan>[];
    for (final InlineSpan child in children) {
      final InlineSpan rewritten = _rewriteThemeIcons(child);
      if (!identical(rewritten, child)) changed = true;
      list.add(rewritten);
    }
    if (changed) newChildren = list;
  }
  final String? text = span.text;
  if (text == null || !text.contains(r'$(')) {
    if (newChildren == null) return span;
    return TextSpan(
      text: text,
      style: span.style,
      recognizer: span.recognizer,
      children: newChildren,
    );
  }
  final List<InlineSpan> pieces = <InlineSpan>[];
  int start = 0;
  for (final RegExpMatch match in _themeIconLabel.allMatches(text)) {
    if (match.start > start) {
      pieces.add(
        TextSpan(
          text: text.substring(start, match.start),
          style: style,
          recognizer: span.recognizer,
        ),
      );
    }
    final String id = match.group(2)!;
    if (match.group(1) != null) {
      pieces.add(
        TextSpan(text: '\$($id)', style: style, recognizer: span.recognizer),
      );
    } else {
      final InlineSpan? icon = _themeIconSpan(id, style);
      if (icon != null) pieces.add(icon);
    }
    start = match.end;
  }
  if (start < text.length) {
    pieces.add(
      TextSpan(
        text: text.substring(start),
        style: style,
        recognizer: span.recognizer,
      ),
    );
  }
  if (newChildren != null) pieces.addAll(newChildren);
  // The rebuilt parent has no text of its own, so the recognizer belongs only
  // on the text leaves (a Flutter `TextSpan` dispatches taps that hit its own
  // text, never through a parent's recognizer).
  return TextSpan(style: span.style, children: pieces);
}

/// `renderIcon({ id: codicon })` (`iconLabels.ts:32-37`): the codicon glyph
/// as a `WidgetSpan`, inheriting `font-size`/`color` from [style] like
/// `hoverWidget.css:160-163` (`.codicon { color: inherit; font-size: inherit;
/// vertical-align: middle; }`). Unknown id → `null` (empty span upstream).
InlineSpan? _themeIconSpan(String id, TextStyle style) {
  String name = id;
  String? modifier;
  final int tilde = id.indexOf('~');
  if (tilde != -1) {
    name = id.substring(0, tilde);
    modifier = id.substring(tilde + 1);
  }
  final IconData? icon = Codicon.byName(name);
  if (icon == null) return null;
  CodiconModifier codiconModifier = CodiconModifier.none;
  if (modifier == 'spin') {
    // `.codicon-<name>.codicon-modifier-spin` only animates these names
    // (`codicon-modifiers.css:16-19`).
    if (name == 'sync' ||
        name == 'loading' ||
        name == 'gear' ||
        name == 'notebook-state-executing') {
      codiconModifier = const CodiconModifier.spin();
    }
  } else if (modifier == 'disabled') {
    codiconModifier = const CodiconModifier(opacity: 0.4);
  }
  final double size = style.fontSize ?? 12;
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: CodiconIcon(
      icon,
      size: size,
      color: style.color,
      modifier: codiconModifier,
    ),
  );
}

/// 1:1: `marked`'s `escape` rule: backslash followed by ASCII punctuation.
bool _isEscapable(String char) {
  const String punctuation = "!\"#\$%&'()*+,-./:;<=>?@[\\]^_`{|}~";
  return punctuation.contains(char);
}
