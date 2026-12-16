// JSON/JSONC formatter.
//
// Direct port of `jsonc-parser`'s formatter (`impl/format.js`), which is what
// `vscode-json-languageservice`'s `format(document, range, options)` uses (the
// JSON worker calls that for both document and range formatting).
//
// Behavior notes (all asserted against captured upstream output):
//   * Key order and string contents are never rewritten; only whitespace
//     between tokens changes.
//   * A trailing comma is preserved (the formatter has no syntax validation).
//   * EOL is taken from the first line break in the document; CRLF documents
//     stay CRLF.
//   * `insertFinalNewline` only adds a newline when the document has tokens.
//   * Range formatting expands the requested range to whole lines, keeps the
//     indentation level computed from the leading whitespace of the first
//     line, and only emits edits inside the expanded range.
//   * An invalid token stops later edits (edits already produced are kept),
//     matching upstream's `hasError` flag.
//
// Pure Dart: only `Range`/`Position` and `JsonTextDocument`/`JsonScanner`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';

/// Formatting options, mirroring upstream `FormattingOptions` plus the
/// `jsonc-parser` options the JSON service forwards.
///
/// Defaults follow Monaco's editor defaults (`tabSize: 4`, `insertSpaces:
/// true`); `insertFinalNewline` and `keepLines` default to `false` like
/// upstream.
class JsonFormattingOptions {
  const JsonFormattingOptions({
    this.tabSize = 4,
    this.insertSpaces = true,
    this.insertFinalNewline = false,
    this.keepLines = false,
    this.eol = '\n',
  });

  final int tabSize;
  final bool insertSpaces;
  final bool insertFinalNewline;
  final bool keepLines;

  /// Fallback EOL used when the document contains no line break. Upstream
  /// hard-codes `\n` here; keeping it configurable does not change behavior
  /// for documents that already contain a line break.
  final String eol;

  JsonFormattingOptions copyWith({
    int? tabSize,
    bool? insertSpaces,
    bool? insertFinalNewline,
    bool? keepLines,
    String? eol,
  }) {
    return JsonFormattingOptions(
      tabSize: tabSize ?? this.tabSize,
      insertSpaces: insertSpaces ?? this.insertSpaces,
      insertFinalNewline: insertFinalNewline ?? this.insertFinalNewline,
      keepLines: keepLines ?? this.keepLines,
      eol: eol ?? this.eol,
    );
  }
}

/// One formatting edit in 1-based document coordinates.
class JsonTextEdit {
  const JsonTextEdit({required this.range, required this.newText});

  final Range range;
  final String newText;

  @override
  bool operator ==(Object other) =>
      other is JsonTextEdit &&
      other.range.startLineNumber == range.startLineNumber &&
      other.range.startColumn == range.startColumn &&
      other.range.endLineNumber == range.endLineNumber &&
      other.range.endColumn == range.endColumn &&
      other.newText == newText;

  @override
  int get hashCode => Object.hash(
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
    newText,
  );

  @override
  String toString() =>
      'JsonTextEdit(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn} -> ${_escaped(newText)})';

  static String _escaped(String text) =>
      text.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
}

class JsonFormatter {
  const JsonFormatter._();

  // -------------------------------------------------------------------------
  // Public API.
  // -------------------------------------------------------------------------

  /// Formats the whole document.
  static List<JsonTextEdit> format(
    String text, {
    JsonFormattingOptions options = const JsonFormattingOptions(),
  }) {
    return _format(text, null, options);
  }

  /// Formats the lines touched by [range].
  static List<JsonTextEdit> formatRange(
    String text,
    Range range, {
    JsonFormattingOptions options = const JsonFormattingOptions(),
  }) {
    final JsonTextDocument document = JsonTextDocument(text);
    final int rangeStart = document.offsetAt(
      Position(range.startLineNumber, range.startColumn),
    );
    final int rangeEnd = document.offsetAt(
      Position(range.endLineNumber, range.endColumn),
    );
    return _format(
      text,
      (start: rangeStart, end: rangeEnd < rangeStart ? rangeStart : rangeEnd),
      options,
    );
  }

  /// Applies [edits] to [text] (highest offset first, like an editor would).
  ///
  /// Edits are non-overlapping; for edits at the same offset the later edit is
  /// applied first so earlier edits keep their precedence, matching the
  /// captured upstream reduction order.
  static String applyEdits(String text, List<JsonTextEdit> edits) {
    if (edits.isEmpty) return text;
    final JsonTextDocument document = JsonTextDocument(text);
    final List<
      ({int start, int end, String text, int index})
    > spans = <({int start, int end, String text, int index})>[];
    for (int i = 0; i < edits.length; i++) {
      final JsonTextEdit edit = edits[i];
      spans.add((
        start: document.offsetAt(
          Position(edit.range.startLineNumber, edit.range.startColumn),
        ),
        end: document.offsetAt(
          Position(edit.range.endLineNumber, edit.range.endColumn),
        ),
        text: edit.newText,
        index: i,
      ));
    }
    spans.sort((a, b) {
      final int byStart = b.start.compareTo(a.start);
      if (byStart != 0) return byStart;
      // Stable order: original edit order is preserved for equal offsets.
      return a.index.compareTo(b.index);
    });
    String result = text;
    for (final ({int start, int end, String text, int index}) span in spans) {
      result = result.substring(0, span.start) +
          span.text +
          result.substring(span.end);
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // Port of jsonc-parser `format`.
  // -------------------------------------------------------------------------

  static List<JsonTextEdit> _format(
    String documentText,
    ({int start, int end})? range,
    JsonFormattingOptions options,
  ) {
    int initialIndentLevel;
    late String formatText;
    late int formatTextStart;
    late int rangeStart;
    late int rangeEnd;

    if (range != null) {
      rangeStart = range.start;
      rangeEnd = range.start + (range.end - range.start);
      formatTextStart = rangeStart;
      while (formatTextStart > 0 &&
          !_isEol(documentText, formatTextStart - 1)) {
        formatTextStart--;
      }
      int endOffset = rangeEnd;
      while (endOffset < documentText.length &&
          !_isEol(documentText, endOffset)) {
        endOffset++;
      }
      formatText = documentText.substring(formatTextStart, endOffset);
      initialIndentLevel = _computeIndentLevel(formatText, options);
    } else {
      formatText = documentText;
      initialIndentLevel = 0;
      formatTextStart = 0;
      rangeStart = 0;
      rangeEnd = documentText.length;
    }

    final String eol = _getEol(options, documentText);
    final int tabSize = options.tabSize == 0 ? 4 : options.tabSize;
    final String indentValue = options.insertSpaces ? ' ' * tabSize : '\t';
    int numberLineBreaks = 0;
    int indentLevel = 0;
    bool hasError = false;

    final JsonScanner scanner = JsonScanner(formatText);
    final List<({int offset, int length, String content})> editOperations =
        <({int offset, int length, String content})>[];

    String newLinesAndIndent() {
      if (numberLineBreaks > 1) {
        return _repeat(eol, numberLineBreaks) +
            _repeat(indentValue, initialIndentLevel + indentLevel);
      }
      return eol + _repeat(indentValue, initialIndentLevel + indentLevel);
    }

    JsonSyntaxKind scanNext() {
      JsonSyntaxKind token = scanner.scan();
      numberLineBreaks = 0;
      while (token == JsonSyntaxKind.trivia ||
          token == JsonSyntaxKind.lineBreakTrivia) {
        if (token == JsonSyntaxKind.lineBreakTrivia && options.keepLines) {
          numberLineBreaks += 1;
        } else if (token == JsonSyntaxKind.lineBreakTrivia) {
          numberLineBreaks = 1;
        }
        token = scanner.scan();
      }
      hasError = token == JsonSyntaxKind.unknown ||
          scanner.tokenError != JsonScanError.none;
      return token;
    }

    void addEdit(String text, int startOffset, int endOffset) {
      if (!hasError &&
          (range == null ||
              (startOffset < rangeEnd && endOffset > rangeStart)) &&
          documentText.substring(startOffset, endOffset) != text) {
        editOperations.add((
          offset: startOffset,
          length: endOffset - startOffset,
          content: text,
        ));
      }
    }

    JsonSyntaxKind firstToken = scanNext();
    if (options.keepLines && numberLineBreaks > 0) {
      addEdit(_repeat(eol, numberLineBreaks), 0, 0);
    }
    if (firstToken != JsonSyntaxKind.eof) {
      final int firstTokenStart = scanner.tokenOffset + formatTextStart;
      final String initialIndent = _repeat(indentValue, initialIndentLevel);
      addEdit(initialIndent, formatTextStart, firstTokenStart);
    }

    while (firstToken != JsonSyntaxKind.eof) {
      int firstTokenEnd =
          scanner.tokenOffset + scanner.tokenLength + formatTextStart;
      JsonSyntaxKind secondToken = scanNext();
      String replaceContent = '';
      bool needsLineBreak = false;

      while (numberLineBreaks == 0 &&
          (secondToken == JsonSyntaxKind.lineCommentTrivia ||
              secondToken == JsonSyntaxKind.blockCommentTrivia)) {
        final int commentTokenStart = scanner.tokenOffset + formatTextStart;
        addEdit(' ', firstTokenEnd, commentTokenStart);
        firstTokenEnd =
            scanner.tokenOffset + scanner.tokenLength + formatTextStart;
        needsLineBreak = secondToken == JsonSyntaxKind.lineCommentTrivia;
        replaceContent = needsLineBreak ? newLinesAndIndent() : '';
        secondToken = scanNext();
      }

      if (secondToken == JsonSyntaxKind.closeBraceToken) {
        if (firstToken != JsonSyntaxKind.openBraceToken) {
          indentLevel--;
        }
        if ((options.keepLines && numberLineBreaks > 0) ||
            (!options.keepLines &&
                firstToken != JsonSyntaxKind.openBraceToken)) {
          replaceContent = newLinesAndIndent();
        } else if (options.keepLines) {
          replaceContent = ' ';
        }
      } else if (secondToken == JsonSyntaxKind.closeBracketToken) {
        if (firstToken != JsonSyntaxKind.openBracketToken) {
          indentLevel--;
        }
        if ((options.keepLines && numberLineBreaks > 0) ||
            (!options.keepLines &&
                firstToken != JsonSyntaxKind.openBracketToken)) {
          replaceContent = newLinesAndIndent();
        } else if (options.keepLines) {
          replaceContent = ' ';
        }
      } else {
        switch (firstToken) {
          case JsonSyntaxKind.openBracketToken:
          case JsonSyntaxKind.openBraceToken:
            indentLevel++;
            if ((options.keepLines && numberLineBreaks > 0) ||
                !options.keepLines) {
              replaceContent = newLinesAndIndent();
            } else {
              replaceContent = ' ';
            }
          case JsonSyntaxKind.commaToken:
            if ((options.keepLines && numberLineBreaks > 0) ||
                !options.keepLines) {
              replaceContent = newLinesAndIndent();
            } else {
              replaceContent = ' ';
            }
          case JsonSyntaxKind.lineCommentTrivia:
            replaceContent = newLinesAndIndent();
          case JsonSyntaxKind.blockCommentTrivia:
            if (numberLineBreaks > 0) {
              replaceContent = newLinesAndIndent();
            } else if (!needsLineBreak) {
              replaceContent = ' ';
            }
          case JsonSyntaxKind.colonToken:
            if (options.keepLines && numberLineBreaks > 0) {
              replaceContent = newLinesAndIndent();
            } else if (!needsLineBreak) {
              replaceContent = ' ';
            }
          case JsonSyntaxKind.stringLiteral:
            if (options.keepLines && numberLineBreaks > 0) {
              replaceContent = newLinesAndIndent();
            } else if (secondToken == JsonSyntaxKind.colonToken &&
                !needsLineBreak) {
              replaceContent = '';
            }
          case JsonSyntaxKind.nullKeyword:
          case JsonSyntaxKind.trueKeyword:
          case JsonSyntaxKind.falseKeyword:
          case JsonSyntaxKind.numericLiteral:
          case JsonSyntaxKind.closeBraceToken:
          case JsonSyntaxKind.closeBracketToken:
            if (options.keepLines && numberLineBreaks > 0) {
              replaceContent = newLinesAndIndent();
            } else {
              if ((secondToken == JsonSyntaxKind.lineCommentTrivia ||
                      secondToken == JsonSyntaxKind.blockCommentTrivia) &&
                  !needsLineBreak) {
                replaceContent = ' ';
              } else if (secondToken != JsonSyntaxKind.commaToken &&
                  secondToken != JsonSyntaxKind.eof) {
                hasError = true;
              }
            }
          case JsonSyntaxKind.unknown:
            hasError = true;
          case JsonSyntaxKind.trivia:
          case JsonSyntaxKind.lineBreakTrivia:
          case JsonSyntaxKind.eof:
            // Unreachable: scanNext skips trivia and the loop stops at EOF.
            break;
        }
        if (numberLineBreaks > 0 &&
            (secondToken == JsonSyntaxKind.lineCommentTrivia ||
                secondToken == JsonSyntaxKind.blockCommentTrivia)) {
          replaceContent = newLinesAndIndent();
        }
      }

      if (secondToken == JsonSyntaxKind.eof) {
        if (options.keepLines && numberLineBreaks > 0) {
          replaceContent = newLinesAndIndent();
        } else {
          replaceContent = options.insertFinalNewline ? eol : '';
        }
      }

      final int secondTokenStart = scanner.tokenOffset + formatTextStart;
      addEdit(replaceContent, firstTokenEnd, secondTokenStart);
      firstToken = secondToken;
    }

    final JsonTextDocument document = JsonTextDocument(documentText);
    return <JsonTextEdit>[
      for (final ({int offset, int length, String content}) operation
          in editOperations)
        JsonTextEdit(
          range: Range(
            document.positionAt(operation.offset).lineNumber,
            document.positionAt(operation.offset).column,
            document.positionAt(operation.offset + operation.length).lineNumber,
            document.positionAt(operation.offset + operation.length).column,
          ),
          newText: operation.content,
        ),
    ];
  }

  static String _repeat(String text, int count) {
    if (count <= 0) return '';
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < count; i++) {
      buffer.write(text);
    }
    return buffer.toString();
  }

  static int _computeIndentLevel(String content, JsonFormattingOptions options) {
    int i = 0;
    int nChars = 0;
    final int tabSize = options.tabSize == 0 ? 4 : options.tabSize;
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

  static String _getEol(JsonFormattingOptions options, String text) {
    for (int i = 0; i < text.length; i++) {
      final String ch = text[i];
      if (ch == '\r') {
        if (i + 1 < text.length && text[i + 1] == '\n') {
          return '\r\n';
        }
        return '\r';
      } else if (ch == '\n') {
        return '\n';
      }
    }
    return options.eol;
  }

  static bool _isEol(String text, int offset) {
    if (offset < 0 || offset >= text.length) return false;
    final String ch = text[offset];
    return ch == '\r' || ch == '\n';
  }
}
