// HTML formatter: document and range formatting.
//
// Upstream entry: `vscode-html-languageservice@5.2.0`'s
// `services/htmlFormatter.js#format`, which Monaco 0.57's HTML worker calls
// (`htmlWorker.ts` `format` -> `languageService.format`). Its first half
// (range expansion, the "start inside an element" guard, `trimLeft`, the
// initial indent level for range formatting and the single `TextEdit` result)
// is ported exactly; the second half (upstream `html_beautify`, js-beautify
// 1.15.1 bundled in `lib/umd/beautify/beautify-html.js`) is replaced by the
// **conservative re-indenter** described below.
//
// Why not js-beautify: upstream `html_beautify` is the full js-beautify
// pipeline and, for `<script>`/`<style>` content, delegates to js-beautify's
// JavaScript and CSS beautifiers (`style_html(source, options, js_beautify,
// css_beautify)`). This package has no JavaScript beautifier port, so byte
// parity with js-beautify is not achievable in pure Dart; a half-ported
// tokenizer/printer would be a silent mismatch machine. This port therefore
// implements the conservative contract and records the deviations.
//
// Conservative beautifier contract (asserted in
// `test/monaco/languages/html/html_formatter_test.dart`):
//   * line breaks are never added, removed or re-ordered as *structure*: every
//     input line stays one output line (existing blank lines are kept);
//   * leading indentation of every line is recomputed from element nesting:
//     the indentation = the number of open elements at the line's first
//     character, so `</tag>` lines align with their start tag and text lines
//     indent with their element. The unit is `tabSize` spaces when
//     `insertSpaces`, otherwise one `\t` per level;
//   * trailing spaces/tabs are removed, EOF trailing newlines/whitespace are
//     dropped, and all line endings become `\n` (upstream passes `eol: '\n'`
//     to the beautifier, so this part matches upstream);
//   * lines whose first character is inside a start tag (multi-line tags) and
//     the content/end-tag lines of `contentUnformatted` elements (default
//     `pre`/`textarea`, like the upstream beautifier defaults) are left
//     untouched, so attribute alignment and preformatted text survive. This
//     matches upstream for unindented preformatted blocks; a preformatted
//     close tag that was already indented keeps its indentation instead of
//     being flushed to column 0 (reference case `pre_indented_close`);
//   * `unformatted` tags are treated like `contentUnformatted`: their content
//     is preserved verbatim while the tags themselves still re-indent (upstream
//     js-beautify also prints the end tag of an unformatted element without the
//     element indent, which this port does not reproduce — see deviations);
//   * `endWithNewline` appends the final newline exactly when upstream does
//     (`includesEnd && endWithNewline`);
//   * `indentEmptyLines` indents blank lines with the nesting level at that
//     line (approximation: js-beautify uses its current printer indentation,
//     which is the same depth for well-formed input).
//
// Documented deviations from js-beautify (see `formatting` in the reference,
// cases tagged `category: "deviation"`):
//   * line structure: js-beautify splits lines when a block child follows on
//     the same line (`<div><div>x</div></div>`, `<p>a</p><p>b</p>`), joins
//     short inline content, re-wraps long text at `wrapLineLength`, and breaks
//     multi-line start tags onto one line. The conservative formatter keeps the
//     input's line structure and only re-indents;
//   * token normalization: js-beautify rewrites `<br/>` as `<br />`;
//   * document-level `extraLiners`/`indentInnerHtml`/`wrapAttributes` blank
//     lines and attribute wrapping are not reproduced (`wrapLineLength`,
//     `wrapAttributes*`, `extraLiners`, `indentInnerHtml`, `indentHandlebars`,
//     `maxPreserveNewLines`, `preserveNewLines` are accepted but not consulted;
//     `preserveNewLines: false` cannot collapse lines in a line-preserving
//     formatter);
//   * embedded `<style>` content is re-indented as-is instead of CSS-formatted,
//     and `<script>` content is re-indented instead of JavaScript-formatted
//     (upstream applies css_beautify/js_beautify there).
//
// For inputs whose line structure already matches js-beautify's choices (the
// `category: "parity"` reference cases) the output is byte-identical to
// upstream.
//
// Pure Dart: `HtmlTextDocument`, parser, `Range`/`Position`; no Flutter, no
// controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_parser.dart';
import 'html_text_document.dart';

/// One formatting edit (upstream `TextEdit`; kept in this directory so the pure
/// core does not import `language/formatting.dart`).
class HtmlFormatEdit {
  const HtmlFormatEdit({required this.range, required this.newText});

  final Range range;
  final String newText;

  @override
  String toString() => 'HtmlFormatEdit($range -> ${newText.length} chars)';
}

/// HTML formatter options: the generic `FormattingOptions` plus Monaco's
/// `HTMLFormatConfiguration` fields (`htmlDefaults.options.format` in Monaco
/// `src/languages/features/html/register.ts`; recorded in
/// `html_language_metadata.dart` as [htmlFormatDefaults]).
///
/// Fields the conservative beautifier honours are documented on
/// [HtmlFormatter]; the remaining ones are accepted for API compatibility and
/// recorded as ignored in the file header.
class HtmlFormatOptions {
  const HtmlFormatOptions({
    this.tabSize = 4,
    this.insertSpaces = false,
    this.wrapLineLength = 120,
    this.unformatted,
    this.contentUnformatted,
    this.indentInnerHtml = false,
    this.preserveNewLines = true,
    this.maxPreserveNewLines,
    this.indentHandlebars = false,
    this.endWithNewline = false,
    this.extraLiners,
    this.wrapAttributes = 'auto',
    this.indentEmptyLines = false,
  });

  /// Indentation unit size (upstream `options.tabSize || 4`).
  final int tabSize;

  /// Spaces (`true`) or one `\t` (`false`) per indentation level (upstream
  /// `indent_char: options.insertSpaces ? ' ' : '\t'`).
  final bool insertSpaces;

  /// Accepted but not consulted (line wrapping is not performed).
  final int wrapLineLength;

  /// Element names whose whole range is left untouched (`null` = none).
  final List<String>? unformatted;

  /// Element names whose content lines are left untouched (`null` = the
  /// upstream beautifier default `['pre', 'textarea']`).
  final List<String>? contentUnformatted;

  /// Accepted but not consulted.
  final bool indentInnerHtml;

  /// Accepted but not consulted.
  final bool preserveNewLines;

  /// Accepted but not consulted.
  final int? maxPreserveNewLines;

  /// Accepted but not consulted.
  final bool indentHandlebars;

  /// Append a final `\n` when the formatted range reaches the document end
  /// (upstream `includesEnd && endWithNewline`).
  final bool endWithNewline;

  /// Accepted but not consulted.
  final List<String>? extraLiners;

  /// Accepted but not consulted.
  final String wrapAttributes;

  /// Indent blank lines with the nesting level at that line.
  final bool indentEmptyLines;

  @override
  String toString() =>
      'HtmlFormatOptions(tabSize: $tabSize, insertSpaces: $insertSpaces)';
}

/// The element tags treated as `contentUnformatted` when the caller passes no
/// value (the js-beautify default; upstream `htmlFormatter` forwards
/// `undefined` when the option is absent).
const List<String> htmlDefaultContentUnformatted = <String>['pre', 'textarea'];

/// HTML formatter (upstream `format(document, range, options)`).
class HtmlFormatter {
  const HtmlFormatter({this.data = HtmlData.defaults});

  final HtmlData data;

  /// Formats [document] (or [range] inside it).
  ///
  /// Always returns a single edit replacing the (expanded) range, exactly like
  /// upstream.
  List<HtmlFormatEdit> format(
    HtmlTextDocument document, {
    Range? range,
    HtmlFormatOptions options = const HtmlFormatOptions(),
  }) {
    String value = document.text;
    bool includesEnd = true;
    int initialIndentLevel = 0;
    final int tabSize = options.tabSize == 0 ? 4 : options.tabSize;
    Range resultRange;
    if (range != null) {
      int startOffset = document.offsetAt(
        Position(range.startLineNumber, range.startColumn),
      );
      // Include all leading whitespace iff at the beginning of the line.
      int extendedStart = startOffset;
      while (extendedStart > 0 && _isWhitespaceAt(value, extendedStart - 1)) {
        extendedStart--;
      }
      if (extendedStart == 0 || _isEolAt(value, extendedStart - 1)) {
        startOffset = extendedStart;
      } else if (extendedStart < startOffset) {
        // Else keep at least one whitespace.
        startOffset = extendedStart + 1;
      }
      // Include all following whitespace until the end of the line.
      int endOffset = document.offsetAt(
        Position(range.endLineNumber, range.endColumn),
      );
      int extendedEnd = endOffset;
      while (extendedEnd < value.length && _isWhitespaceAt(value, extendedEnd)) {
        extendedEnd++;
      }
      if (extendedEnd == value.length || _isEolAt(value, extendedEnd)) {
        endOffset = extendedEnd;
      }
      final Position startPosition = document.positionAt(startOffset);
      final Position endPosition = document.positionAt(endOffset);
      resultRange = Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
      // Do not modify when the substring starts inside an element: ending
      // inside an element is fine as it does not cause formatting errors.
      final String firstHalf = value.substring(0, startOffset);
      if (RegExp(r'.*[<][^>]*$').hasMatch(firstHalf)) {
        return <HtmlFormatEdit>[
          HtmlFormatEdit(
            range: resultRange,
            newText: value.substring(startOffset, endOffset),
          ),
        ];
      }
      includesEnd = endOffset == value.length;
      value = value.substring(startOffset, endOffset);
      if (startOffset != 0) {
        final Position startOfLine = Position(resultRange.startLineNumber, 1);
        initialIndentLevel = _computeIndentLevel(
          document.text,
          document.offsetAt(startOfLine),
          tabSize,
        );
      }
    } else {
      final Position end = document.positionAt(value.length);
      resultRange = Range(1, 1, end.lineNumber, end.column);
    }
    String result = _beautify(
      value,
      options,
      tabSize,
      endWithNewline: includesEnd && options.endWithNewline,
    );
    if (initialIndentLevel > 0) {
      final String indent = options.insertSpaces
          ? ' ' * (tabSize * initialIndentLevel)
          : '\t' * initialIndentLevel;
      result = result.split('\n').join('\n$indent');
      if (resultRange.startColumn == 1) {
        // Keep the indent of the first line.
        result = indent + result;
      }
    }
    return <HtmlFormatEdit>[
      HtmlFormatEdit(range: resultRange, newText: result),
    ];
  }

  // -------------------------------------------------------------------------
  // Conservative re-indenter.
  // -------------------------------------------------------------------------

  String _beautify(
    String value,
    HtmlFormatOptions options,
    int tabSize, {
    required bool endWithNewline,
  }) {
    final String unit = options.insertSpaces ? ' ' * tabSize : '\t';
    final String text = _trimLeft(value);
    final String normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (normalized.isEmpty) return '';
    final HtmlDocument parsed = HtmlParser(data: data)
        .parse(normalized, data.voidElements);
    final List<String> contentUnformatted = (options.contentUnformatted ??
            htmlDefaultContentUnformatted)
        .map((String tag) => tag.toLowerCase())
        .toList(growable: false);
    final List<String> unformatted =
        (options.unformatted ?? const <String>[])
        .map((String tag) => tag.toLowerCase())
        .toList(growable: false);
    final List<_HtmlSkipRange> skipRanges = <_HtmlSkipRange>[];
    void visit(HtmlNode node) {
      final String? tag = node.tag;
      if (tag != null) {
        final String name = tag.toLowerCase();
        // Both upstream `unformatted` and `content_unformatted` tags read their
        // content raw; this port keeps the content lines untouched either way
        // (the start/end tags are still re-indented — see the file header).
        if (unformatted.contains(name) || contentUnformatted.contains(name)) {
          final int? startTagEnd = node.startTagEnd;
          if (startTagEnd != null && startTagEnd < node.end) {
            // Upstream reads the content raw up to the end tag and prints the
            // end tag itself without the element indent, so the preserved
            // region reaches `node.end` (see the file header).
            skipRanges.add(_HtmlSkipRange(startTagEnd, node.end));
          }
        }
      }
      for (final HtmlNode child in node.children) {
        visit(child);
      }
    }

    for (final HtmlNode root in parsed.roots) {
      visit(root);
    }

    final List<String> lines = normalized.split('\n');
    final List<String> output = <String>[];
    int lineStart = 0;
    for (final String line in lines) {
      final int lineLength = line.length;
      int first = 0;
      while (first < lineLength && _isIndentChar(line[first])) {
        first++;
      }
      if (first == lineLength) {
        // Blank line: upstream `indentEmptyLines` indents it with the current
        // nesting level (otherwise it stays empty).
        output.add(
          options.indentEmptyLines
              ? unit * _depthAt(parsed, lineStart)
              : '',
        );
        lineStart += lineLength + 1;
        continue;
      }
      final int offset = lineStart + first;
      if (_isInSkipRange(skipRanges, offset)) {
        output.add(line);
      } else if (_isInsideStartTag(parsed, offset)) {
        // Multi-line tag continuation lines keep their alignment.
        output.add(line);
      } else {
        final int depth = _depthAt(parsed, offset);
        output.add('${unit * depth}${_trimRight(line.substring(first))}');
      }
      lineStart += lineLength + 1;
    }
    String result = output.join('\n').replaceFirst(RegExp(r'\s+$'), '');
    if (endWithNewline) result += '\n';
    return result;
  }
}

/// Inclusive-start/exclusive-end offset range that must not be re-indented.
class _HtmlSkipRange {
  const _HtmlSkipRange(this.start, this.end);

  final int start;
  final int end;
}

bool _isInSkipRange(List<_HtmlSkipRange> ranges, int offset) {
  for (final _HtmlSkipRange range in ranges) {
    if (offset >= range.start && offset < range.end) return true;
  }
  return false;
}

/// Nesting depth at [offset]: the number of elements whose content interval
/// (`[startTagEnd, endTagStart)` / `[startTagEnd, end)`) contains the offset.
///
/// An `</tag>` line starts at that element's `endTagStart`, which is outside the
/// content interval, so it aligns with the start tag. A line starting at a start
/// tag is before its own `startTagEnd`, so it aligns with its parent.
int _depthAt(HtmlDocument document, int offset) {
  int depth = 0;
  void visit(HtmlNode node) {
    if (node.tag == null) {
      for (final HtmlNode child in node.children) {
        visit(child);
      }
      return;
    }
    final int? startTagEnd = node.startTagEnd;
    final int contentEnd = node.endTagStart ?? node.end;
    if (startTagEnd != null &&
        offset >= startTagEnd &&
        offset < contentEnd) {
      depth++;
      for (final HtmlNode child in node.children) {
        visit(child);
      }
    }
  }

  for (final HtmlNode root in document.roots) {
    visit(root);
  }
  return depth;
}

/// True when [offset] falls inside some element's start tag (`<` .. `>`
/// exclusive of both ends' outside), i.e. on an attribute continuation line.
bool _isInsideStartTag(HtmlDocument document, int offset) {
  bool found = false;
  void visit(HtmlNode node) {
    if (found) return;
    if (node.tag != null) {
      final int startTagEnd = node.startTagEnd ?? node.end;
      if (node.start < offset && offset < startTagEnd) {
        found = true;
        return;
      }
    }
    for (final HtmlNode child in node.children) {
      visit(child);
    }
  }

  for (final HtmlNode root in document.roots) {
    visit(root);
  }
  return found;
}

// ---------------------------------------------------------------------------
// Upstream `htmlFormatter.js` helpers.
// ---------------------------------------------------------------------------

String _trimLeft(String value) => value.replaceFirst(RegExp(r'^\s+'), '');

String _trimRight(String value) => value.replaceFirst(RegExp(r'[ \t]+$'), '');

bool _isWhitespaceAt(String text, int offset) {
  if (offset < 0 || offset >= text.length) return false;
  return text.codeUnitAt(offset) == 0x20 || text.codeUnitAt(offset) == 0x09;
}

bool _isEolAt(String text, int offset) {
  if (offset < 0 || offset >= text.length) return false;
  return text.codeUnitAt(offset) == 0x0d || text.codeUnitAt(offset) == 0x0a;
}

bool _isIndentChar(String ch) => ch == ' ' || ch == '\t';

int _computeIndentLevel(String content, int offset, int tabSize) {
  int i = offset;
  int nChars = 0;
  while (i < content.length) {
    final String ch = content[i];
    if (ch == ' ') {
      nChars++;
    } else if (ch == '\t') {
      nChars += tabSize;
    } else {
      break;
    }
    i++;
  }
  return nChars ~/ tabSize;
}
