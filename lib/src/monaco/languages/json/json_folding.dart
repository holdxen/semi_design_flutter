// JSON/JSONC folding ranges.
//
// Port of `vscode-json-languageservice`'s `getFoldingRanges`
// (`services/jsonFolding.js`), which the Monaco JSON worker calls and the
// folding adapter converts from LSP 0-based lines to Monaco 1-based lines.
//
// Behavior:
//   * `{...}` and `[...]` fold from their opening line to the line before the
//     closing bracket, but only when the body spans at least one full line
//     (`closeLine > openLine + 1`).
//   * Multi-line block comments fold as `comment`; single-line ones do not.
//     An unclosed block comment resumes scanning at the start of the next line
//     (upstream recovery), so later containers still fold.
//   * `// #region` ... `// #endregion` line comments fold as `region` (the end
//     pattern is upstream's unanchored `endregion` alternation; `// region`
//     without `#` does not start a region).
//   * At most one range starts on a given line (the first close wins).
//   * `rangeLimit` follows upstream's nesting-level pruning algorithm.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';

/// Folding kinds emitted by the JSON service. `object`/`array` are JSON
/// service-level kinds; Monaco's folding adapter maps only `comment` and
/// `region` to `FoldingRangeKind`.
enum JsonFoldingRangeKind { object, array, comment, region }

/// A folding range with 1-based inclusive lines (this package's convention;
/// the existing `MonacoFoldingRange` uses the same coordinates).
class JsonFoldingRange {
  const JsonFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
  });

  final int startLine;
  final int endLine;
  final JsonFoldingRangeKind? kind;

  @override
  bool operator ==(Object other) =>
      other is JsonFoldingRange &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(startLine, endLine, kind);

  @override
  String toString() => 'JsonFoldingRange($startLine..$endLine, ${kind?.name})';
}

class JsonFoldingRangeComputer {
  const JsonFoldingRangeComputer._();

  static final RegExp _regionPattern =
      RegExp(r'^//\s*#(region\b)|(endregion\b)');

  /// Computes folding ranges for [text].
  ///
  /// [rangeLimit] mirrors upstream `context.rangeLimit`; when more ranges are
  /// produced than the limit, ranges are pruned by nesting level (outer levels
  /// first, up to the limit) exactly like upstream.
  static List<JsonFoldingRange> compute(String text, {int? rangeLimit}) {
    final JsonTextDocument document = JsonTextDocument(text);
    final List<_MutableRange> ranges = <_MutableRange>[];
    final List<int> nestingLevels = <int>[];
    final List<_MutableRange> stack = <_MutableRange>[];
    int prevStart = -1;

    void addRange(_MutableRange range) {
      ranges.add(range);
      nestingLevels.add(stack.length);
    }

    final JsonScanner scanner = JsonScanner(text);
    JsonSyntaxKind token = scanner.scan();
    while (token != JsonSyntaxKind.eof) {
      switch (token) {
        case JsonSyntaxKind.openBraceToken:
        case JsonSyntaxKind.openBracketToken:
          final int startLine =
              document.positionAt(scanner.tokenOffset).lineNumber;
          final _MutableRange range = _MutableRange(
            startLine: startLine,
            endLine: startLine,
            kind: token == JsonSyntaxKind.openBraceToken
                ? JsonFoldingRangeKind.object
                : JsonFoldingRangeKind.array,
          );
          stack.add(range);
        case JsonSyntaxKind.closeBraceToken:
        case JsonSyntaxKind.closeBracketToken:
          final JsonFoldingRangeKind kind =
              token == JsonSyntaxKind.closeBraceToken
                  ? JsonFoldingRangeKind.object
                  : JsonFoldingRangeKind.array;
          if (stack.isNotEmpty && stack.last.kind == kind) {
            final _MutableRange range = stack.removeLast();
            final int line =
                document.positionAt(scanner.tokenOffset).lineNumber;
            if (line > range.startLine + 1 && prevStart != range.startLine) {
              range.endLine = line - 1;
              addRange(range);
              prevStart = range.startLine;
            }
          }
        case JsonSyntaxKind.blockCommentTrivia:
          final int startLine =
              document.positionAt(scanner.tokenOffset).lineNumber;
          final int endLine = document
              .positionAt(scanner.tokenOffset + scanner.tokenLength)
              .lineNumber;
          if (scanner.tokenError == JsonScanError.unexpectedEndOfComment &&
              startLine + 1 < document.lineCount) {
            scanner.setPosition(
              document.offsetAt(Position(startLine + 1, 1)),
            );
          } else {
            if (startLine < endLine) {
              addRange(
                _MutableRange(
                  startLine: startLine,
                  endLine: endLine,
                  kind: JsonFoldingRangeKind.comment,
                ),
              );
              prevStart = startLine;
            }
          }
        case JsonSyntaxKind.lineCommentTrivia:
          final String commentText = text.substring(
            scanner.tokenOffset,
            scanner.tokenOffset + scanner.tokenLength,
          );
          final RegExpMatch? match = _regionPattern.firstMatch(commentText);
          if (match != null) {
            final int line =
                document.positionAt(scanner.tokenOffset).lineNumber;
            if (match.group(1) != null) {
              // Start pattern matched.
              stack.add(
                _MutableRange(
                  startLine: line,
                  endLine: line,
                  kind: JsonFoldingRangeKind.region,
                ),
              );
            } else {
              int i = stack.length - 1;
              while (i >= 0 && stack[i].kind != JsonFoldingRangeKind.region) {
                i--;
              }
              if (i >= 0) {
                final _MutableRange range = stack[i];
                stack.removeRange(i, stack.length);
                if (line > range.startLine && prevStart != range.startLine) {
                  range.endLine = line;
                  addRange(range);
                  prevStart = range.startLine;
                }
              }
            }
          }
        case JsonSyntaxKind.commaToken:
        case JsonSyntaxKind.colonToken:
        case JsonSyntaxKind.nullKeyword:
        case JsonSyntaxKind.trueKeyword:
        case JsonSyntaxKind.falseKeyword:
        case JsonSyntaxKind.stringLiteral:
        case JsonSyntaxKind.numericLiteral:
        case JsonSyntaxKind.lineBreakTrivia:
        case JsonSyntaxKind.trivia:
        case JsonSyntaxKind.unknown:
        case JsonSyntaxKind.eof:
          break;
      }
      token = scanner.scan();
    }

    List<_MutableRange> selected = ranges;
    if (rangeLimit != null && ranges.length > rangeLimit) {
      // Upstream pruning: count ranges per nesting level (< 30), then keep
      // complete outer levels and as many at the boundary level as fit.
      final List<int> counts = List<int>.filled(30, 0);
      for (final int level in nestingLevels) {
        if (level < 30) counts[level] += 1;
      }
      int entries = 0;
      int maxLevel = 0;
      for (int i = 0; i < counts.length; i++) {
        final int n = counts[i];
        if (n != 0) {
          if (n + entries > rangeLimit) {
            maxLevel = i;
            break;
          }
          entries += n;
        }
      }
      final List<_MutableRange> limited = <_MutableRange>[];
      for (int i = 0; i < ranges.length; i++) {
        final int level = nestingLevels[i];
        if (level < maxLevel || (level == maxLevel && entries++ < rangeLimit)) {
          limited.add(ranges[i]);
        }
      }
      selected = limited;
    }

    return <JsonFoldingRange>[
      for (final _MutableRange range in selected)
        JsonFoldingRange(
          startLine: range.startLine,
          endLine: range.endLine,
          kind: range.kind,
        ),
    ];
  }
}

class _MutableRange {
  _MutableRange({
    required this.startLine,
    required this.endLine,
    required this.kind,
  });

  final int startLine;
  int endLine;
  final JsonFoldingRangeKind kind;
}
