// Markdown renderer for hover and suggestion documentation.
//
// Approximates upstream `renderMarkdown` (`src/vs/base/browser/markdownRenderer.ts`,
// which runs marked with `gfm: true` and `breaks: false`) as a Flutter
// `InlineSpan` tree; hover-specific styling comes from
// `src/vs/base/browser/ui/hover/hoverWidget.css` and
// `src/vs/editor/contrib/hover/browser/hover.css`.
//
// Supported blocks:
// - ATX headings (`# … ######`). Hover CSS only sets `line-height: 1.1` and
//   margins for `h1..h6`, so the sizes are the HTML default heading scale
//   (2em, 1.5em, 1.17em, 1em, 0.83em, 0.67em), applied to [baseStyle]'s size.
// - fenced code blocks (the fence and its language id are not rendered); the
//   hover stylesheet paints `code` with `--vscode-textCodeBlock-background`,
//   passed in as [codeBackground] (falls back to a 12% foreground tint for
//   legacy themes without the key).
// - blockquotes (rendered with a `│` gutter; the browser default blockquote
//   margins are unavailable to the span API).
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
//   ends a preceding list (`marked.js:412-414`).
// - HTML: marked's block and inline HTML tokens are dropped by the default
//   renderer (`markdownRenderer.ts:550-563`: `renderer.html` returns `''`
//   unless `supportHtml`, which is off by default — `htmlContent.ts:62,68`,
//   test `supportHtml is disabled by default`, `markdownRenderer.test.ts:
//   944-950`: `a<b>b</b>c` → `<p>abc</p>`), so inline tags such as
//   `<kbd>Ctrl</kbd>` / `<b>bold</b>` become their plain inner text (`Ctrl`,
//   `bold`); block-level HTML (block tags, comments, `<?…?>`, `<![…]>`,
//   `<![CDATA[…]]>`, raw-text tags) renders nothing. `kbd` styling
//   (`renderedMarkdown.css:6-17`) only applies when `supportHtml` keeps the
//   `<kbd>` element and the port does not model `MarkdownString` flags.
//
// Supported inline syntax:
// - `` `code` `` (hover `code` background as above),
// - `**strong**`, `*em*`, `~~strike~~`,
// - `[label](href "title")` and bare `http(s)://` autolinks: the label/href
//   text is rendered with `--vscode-textLink-foreground` when [linkColor] is
//   supplied, followed by the plain-text href in parentheses (the span API
//   has no link activation or tooltip callback).
// - inline backslash escapes (`marked`'s `escape` rule),
// - images `![alt](src "title")` render nothing in the text (`renderImage`
//   `markdownRenderer.ts:95-113` turns them into `<img alt src title>`, which
//   paints no text; the hover widget extracts them separately into image
//   rows), HTML tags are stripped as above.
//
// Not supported (remaining MON-F-27 gaps): blockquote alerts (`> [!NOTE]`
// renders as a normal blockquote; upstream `createAlertBlockquoteRenderer`
// `markdownRenderer.ts:164-211` only runs when `supportAlertSyntax` is set,
// off by default `htmlContent.ts:62,68` — test `markdownRenderer.test.ts:
// 528-537`), `kbd` styling, setext headings, real link activation,
// `MarkdownString` flags (`supportHtml`, `supportAlertSyntax`,
// `supportThemeIcons`).
import 'package:flutter/painting.dart';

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

InlineSpan parseMonacoMarkdown(
  String source, {
  required TextStyle baseStyle,
  Color? codeBackground,
  Color? linkColor,
}) {
  final List<InlineSpan> spans = <InlineSpan>[];
  final List<String> lines = source.split(_lineEnding);
  final List<String> prose = <String>[];
  final TextSpan lineBreak = TextSpan(text: '\n', style: baseStyle);

  void flushProse() {
    if (prose.isEmpty) return;
    _appendInline(
      spans,
      prose.join('\n'),
      baseStyle,
      codeBackground: codeBackground,
      linkColor: linkColor,
    );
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
    // `htmlContent.ts:62,68`).
    if (!startsBlock) {
      final int? htmlEnd = _htmlBlockEnd(
        lines,
        lineIndex,
        allowSingleTag: !paragraphOpen,
      );
      if (htmlEnd != null) {
        startBlock();
        lineIndex = htmlEnd;
        paragraphOpen = false;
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
          baseStyle,
          header: row == 0,
          codeBackground: codeBackground,
          linkColor: linkColor,
        );
      }
      if (lineIndex + 1 < lines.length) spans.add(lineBreak);
      paragraphOpen = false;
      continue;
    }

    if (!startsBlock) {
      prose.add(line);
      paragraphOpen = line.trim().isNotEmpty;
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
        codeBackground: codeBackground,
        linkColor: linkColor,
      );
    } else if (isHr) {
      // `<hr>` (`marked.js:1715-1717`): the span API has no layout width, so
      // the rule is a fixed run of box-drawing light horizontal characters.
      spans.add(TextSpan(text: _horizontalRule, style: baseStyle));
    } else if (quote != null) {
      final TextStyle quoteStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
      );
      spans.add(TextSpan(text: '│ ', style: quoteStyle));
      _appendInline(
        spans,
        quote.group(1)!,
        quoteStyle,
        codeBackground: codeBackground,
        linkColor: linkColor,
      );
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
        _appendInline(
          spans,
          content.substring(task.end),
          baseStyle,
          codeBackground: codeBackground,
          linkColor: linkColor,
        );
      } else {
        spans.add(
          TextSpan(text: '${item.group(1)}$displayMarker ', style: baseStyle),
        );
        _appendInline(
          spans,
          content,
          baseStyle,
          codeBackground: codeBackground,
          linkColor: linkColor,
        );
      }
    }

    if (lineIndex + 1 < lines.length) spans.add(lineBreak);
  }

  flushProse();
  if (spans.isEmpty) return TextSpan(text: '', style: baseStyle);
  return TextSpan(children: spans);
}

/// If `lines[index]` starts a marked block HTML token (`marked.js`'s block
/// `html` rule, `marked.js:997-1019`), returns the index of the token's last
/// line; otherwise `null`. The default renderer drops the token entirely
/// (`markdownRenderer.ts:550-563`, `supportHtml` off — `htmlContent.ts:62,68`),
/// so the port skips those lines.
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
  TextStyle baseStyle, {
  required bool header,
  Color? codeBackground,
  Color? linkColor,
}) {
  final TextStyle cellStyle = header
      ? baseStyle.copyWith(fontWeight: FontWeight.bold)
      : baseStyle;
  for (int i = 0; i < cells.length; i++) {
    if (i > 0) spans.add(TextSpan(text: ' ', style: cellStyle));
    _appendInline(
      spans,
      cells[i],
      cellStyle,
      codeBackground: codeBackground,
      linkColor: linkColor,
    );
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

void _appendInline(
  List<InlineSpan> spans,
  String source,
  TextStyle baseStyle, {
  Color? codeBackground,
  Color? linkColor,
}) {
  final StringBuffer plain = StringBuffer();

  void flushPlain() {
    if (plain.isEmpty) return;
    spans.add(TextSpan(text: plain.toString(), style: baseStyle));
    plain.clear();
  }

  TextStyle linkStyle() => baseStyle.copyWith(
    decoration: TextDecoration.combine(<TextDecoration>[
      if (baseStyle.decoration case final TextDecoration decoration) decoration,
      TextDecoration.underline,
    ]),
    color: linkColor,
  );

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
            style: _codeStyle(baseStyle, codeBackground),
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
            style: baseStyle.copyWith(
              decoration: TextDecoration.combine(<TextDecoration>[
                if (baseStyle.decoration case final TextDecoration decoration)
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
            style: baseStyle.copyWith(fontWeight: FontWeight.bold),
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
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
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
        flushPlain();
        _appendInline(
          spans,
          link.group(1)!,
          linkStyle(),
          codeBackground: codeBackground,
          linkColor: linkColor,
        );
        // The documentation span API has no link activation callback or
        // tooltip; the href stays as plain text after the label so the target
        // is not lost. (`title` only feeds the unavailable tooltip upstream.)
        spans.add(TextSpan(text: ' (${link.group(2)})', style: baseStyle));
        i = link.end;
        continue;
      }
    }
    if (source.startsWith('http://', i) || source.startsWith('https://', i)) {
      final Match? autolink = _autolink.matchAsPrefix(source, i);
      if (autolink != null) {
        flushPlain();
        spans.add(TextSpan(text: autolink.group(0)!, style: linkStyle()));
        i = autolink.end;
        continue;
      }
    }
    if (source[i] == '<') {
      // Inline HTML tag (`marked.js:1147-1155` `tag` rule): the default
      // renderer returns `''` for html tokens (`markdownRenderer.ts:550-563`),
      // so `<kbd>Ctrl</kbd>` -> `Ctrl`, `<b>bold</b>` -> `bold`; the tags are
      // skipped and their inner text stays as ordinary text.
      final Match? tag = _htmlInlineTag.matchAsPrefix(source, i);
      if (tag != null) {
        i = tag.end;
        continue;
      }
    }
    if (source[i] == '\n') {
      flushPlain();
      spans.add(TextSpan(text: '\n', style: baseStyle));
      i++;
      continue;
    }
    plain.write(source[i]);
    i++;
  }
  flushPlain();
}

/// 1:1: `marked`'s `escape` rule: backslash followed by ASCII punctuation.
bool _isEscapable(String char) {
  const String punctuation = "!\"#\$%&'()*+,-./:;<=>?@[\\]^_`{|}~";
  return punctuation.contains(char);
}
