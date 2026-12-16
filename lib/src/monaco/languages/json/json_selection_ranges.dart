// JSON selection (smart select) ranges.
//
// Port of `vscode-json-languageservice`'s `getSelectionRanges`
// (`services/jsonSelectionRanges.js`), which the Monaco JSON worker calls.
//
// The result for each queried position is a linked chain starting at the
// innermost range and walking outward through `.parent` (upstream
// `SelectionRange`). Ranges include:
//   * string contents without quotes, then the quoted string;
//   * object/array contents without delimiters, then the full container;
//   * property (`"key": value`) and array-item ranges, optionally extended to
//     include the following comma (the upstream "afterComma" range);
//   * primitive values;
//   * finally the enclosing containers up to the root.
// Positions outside any node (empty/whitespace documents, end of file) yield a
// single empty range at the queried position.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_parser.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';

/// One selection range with a link to the next outer range (upstream
/// `SelectionRange`).
class JsonSelectionRange {
  const JsonSelectionRange(this.range, [this.parent]);

  final Range range;
  final JsonSelectionRange? parent;

  /// The chain from this (innermost) range outward.
  List<Range> get chain {
    final List<Range> result = <Range>[];
    JsonSelectionRange? current = this;
    while (current != null) {
      result.add(current.range);
      current = current.parent;
    }
    return result;
  }

  @override
  String toString() => 'JsonSelectionRange($range)';
}

class JsonSelectionRanges {
  const JsonSelectionRanges._();

  /// Returns one chain per position in [positions], in the same order.
  static List<JsonSelectionRange> find(
    JsonTextDocument document,
    List<Position> positions,
    JsonDocument jsonDocument,
  ) {
    final JsonScanner scanner = JsonScanner(document.text, ignoreTrivia: true);

    Range newRange(int start, int end) {
      final Position startPosition = document.positionAt(start);
      final Position endPosition = document.positionAt(end);
      return Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
    }

    int offsetAfterNextToken(int offset, JsonSyntaxKind expectedToken) {
      scanner.setPosition(offset);
      final JsonSyntaxKind token = scanner.scan();
      if (token == expectedToken) {
        return scanner.tokenOffset + scanner.tokenLength;
      }
      return -1;
    }

    JsonSelectionRange selectionRangeFor(Position position) {
      final int offset = document.offsetAt(position);
      JsonNode? node = jsonDocument.getNodeFromOffset(
        offset,
        includeRightBound: true,
      );
      final List<Range> result = <Range>[];
      while (node != null) {
        switch (node.type) {
          case JsonNodeType.string:
          case JsonNodeType.object:
          case JsonNodeType.array:
            // Range without ", [ or {.
            final int contentStart = node.offset + 1;
            final int contentEnd = node.offset + node.length - 1;
            if (contentStart < contentEnd &&
                offset >= contentStart &&
                offset <= contentEnd) {
              result.add(newRange(contentStart, contentEnd));
            }
            result.add(newRange(node.offset, node.offset + node.length));
          case JsonNodeType.number:
          case JsonNodeType.boolean:
          case JsonNodeType.nullValue:
          case JsonNodeType.property:
            result.add(newRange(node.offset, node.offset + node.length));
        }
        if (node.type == JsonNodeType.property ||
            (node.parent != null && node.parent!.type == JsonNodeType.array)) {
          final int afterCommaOffset = offsetAfterNextToken(
            node.offset + node.length,
            JsonSyntaxKind.commaToken,
          );
          if (afterCommaOffset != -1) {
            result.add(newRange(node.offset, afterCommaOffset));
          }
        }
        node = node.parent;
      }

      JsonSelectionRange? current;
      for (int index = result.length - 1; index >= 0; index--) {
        current = JsonSelectionRange(result[index], current);
      }
      current ??= JsonSelectionRange(
        Range(
          position.lineNumber,
          position.column,
          position.lineNumber,
          position.column,
        ),
      );
      return current;
    }

    return <JsonSelectionRange>[
      for (final Position position in positions) selectionRangeFor(position),
    ];
  }
}
