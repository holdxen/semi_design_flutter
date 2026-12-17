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
// - flat, ordered and nested (indented) lists.
// - GFM tables: cells are joined like the accessible text upstream derives
//   from `innerText` (`getAccessibleContent` collapses the tab between cells
//   to one space), one row per line, header cells bold (`<th>` default).
// - GFM strikethrough (`~~x~~` → `<del>`, line-through).
//
// Supported inline syntax:
// - `` `code` `` (hover `code` background as above),
// - `**strong**`, `*em*`, `~~strike~~`,
// - `[label](href "title")` and bare `http(s)://` autolinks: the label/href
//   text is rendered with `--vscode-textLink-foreground` when [linkColor] is
//   supplied, followed by the plain-text href in parentheses (the span API
//   has no link activation or tooltip callback).
// - inline backslash escapes (`marked`'s `escape` rule).
//
// Not supported (remaining MON-F-27 gaps): images (`<img>` contributes no text
// to the rendered document), GFM task-list checkboxes, blockquote alerts
// (`> [!NOTE]`), horizontal rules, HTML/`kbd` labels and real link activation.
import 'package:flutter/painting.dart';

final RegExp _lineEnding = RegExp(r'\r\n?|\n');
final RegExp _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final RegExp _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*)|$)');
final RegExp _closingHashes = RegExp(r'(?:^|[ \t]+)#+$');
final RegExp _quote = RegExp(r'^ {0,3}>[ \t]?(.*)$');
final RegExp _listItem = RegExp(r'^( *)([-+*]|[0-9]{1,9}[.)])[ \t]+(.*)$');
final RegExp _tableDelimiterCell = RegExp(r'^:?-{3,}:?$');
final RegExp _inlineLink = RegExp(
  r'\[([^\[\]\r\n]+)\]\(((?:[^()\s<>]|\([^()\s<>]*\))+)(?:[ \t]+"((?:[^"\\\r\n]|\\.)*)")?[ \t]*\)',
);
final RegExp _autolink = RegExp(r'http(s)?://[^\s<>()\[\]]+');

/// The HTML default heading scale (`h1..h6` in `em`), used because the hover
/// stylesheet does not override heading font sizes.
const List<double> _headingScale = <double>[2.0, 1.5, 1.17, 1.0, 0.83, 0.67];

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

  for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final String line = lines[lineIndex];
    final RegExpMatch? fence = _fence.firstMatch(line);
    final String? fenceMarker = fence?.group(1);
    final bool opensFence =
        fenceMarker != null &&
        (fenceMarker[0] == '~' || !fence!.group(2)!.contains('`'));
    final RegExpMatch? heading = _heading.firstMatch(line);
    final RegExpMatch? quote = _quote.firstMatch(line);
    final RegExpMatch? item = _listItem.firstMatch(line);

    // GFM table: a header row carrying at least one `|` followed by a
    // delimiter row of `:?-{3,}:?` cells (`marked` gfmTable).
    if (!opensFence &&
        heading == null &&
        quote == null &&
        item == null &&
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
      continue;
    }

    if (!opensFence && heading == null && quote == null && item == null) {
      prose.add(line);
      continue;
    }
    startBlock();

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
      spans.add(
        TextSpan(text: '${item.group(1)}$displayMarker ', style: baseStyle),
      );
      _appendInline(
        spans,
        item.group(3)!,
        baseStyle,
        codeBackground: codeBackground,
        linkColor: linkColor,
      );
    }

    if (lineIndex + 1 < lines.length) spans.add(lineBreak);
  }

  flushProse();
  if (spans.isEmpty) return TextSpan(text: '', style: baseStyle);
  return TextSpan(children: spans);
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
