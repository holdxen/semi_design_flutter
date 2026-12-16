// JSON document symbols.
//
// Port of `vscode-json-languageservice`'s `findDocumentSymbols2`
// (`services/jsonDocumentSymbols.js`), which is what the Monaco JSON worker
// calls (`JSONWorker.findDocumentSymbols`). The hierarchical result is built
// breadth-first: top-level symbols first, then each symbol's children in the
// order their parent was queued.
//
// Upstream mapping (LSP SymbolKind -> lower-case name used here):
//   object  -> module    string -> string    number  -> number
//   array   -> array     boolean -> boolean  null    -> variable
//
// Documented deviations:
//   * `findDocumentSymbols2`'s special-case for `keybindings.json` URIs needs
//     the document URI and is not implemented in this pure-text slice.
//   * `resultLimit` / `onResultLimitExceeded`: the limit is honored; the
//     callback is not modelled.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_parser.dart';
import 'json_text_document.dart';

/// Symbol kinds emitted for JSON nodes (upstream LSP `SymbolKind` names).
enum JsonSymbolKind { module, string, number, array, boolean, variable }

/// Hierarchical document symbol, analogous to the existing `DocumentSymbol`
/// type but purely Dart (the provider binding converts it).
class JsonDocumentSymbol {
  const JsonDocumentSymbol({
    required this.name,
    required this.kind,
    required this.range,
    required this.selectionRange,
    this.detail,
    this.children = const <JsonDocumentSymbol>[],
  });

  /// Property key label (or array index for array items).
  final String name;

  /// Primitive value as text (`"1"`, `"true"`, `"null"`, string contents), or
  /// `"{}"`/`"[]"` for empty containers. `null` for non-empty containers.
  final String? detail;

  final JsonSymbolKind kind;

  /// Full range of the property / array item.
  final Range range;

  /// Range of the property key; for array items the same as [range].
  final Range selectionRange;

  final List<JsonDocumentSymbol> children;

  @override
  String toString() =>
      'JsonDocumentSymbol($name${detail == null ? '' : ', detail: $detail'}, '
      '${kind.name}, ${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, '
      '${children.length} children)';
}

class JsonDocumentSymbols {
  const JsonDocumentSymbols._();

  /// Returns the hierarchical symbols for [jsonDocument] in [document].
  ///
  /// [resultLimit] mirrors upstream `context.resultLimit`: `null` or `0` means
  /// unlimited; a positive value caps the total number of symbols.
  static List<JsonDocumentSymbol> find(
    JsonTextDocument document,
    JsonDocument jsonDocument, {
    int? resultLimit,
  }) {
    final JsonNode? root = jsonDocument.root;
    if (root == null) return <JsonDocumentSymbol>[];

    int limit = (resultLimit == null || resultLimit == 0)
        ? _maxInt
        : resultLimit;
    final List<JsonDocumentSymbol> result = <JsonDocumentSymbol>[];
    final List<({JsonNode node, List<JsonDocumentSymbol> result})> toVisit =
        <({JsonNode node, List<JsonDocumentSymbol> result})>[
      (node: root, result: result),
    ];
    int nextToVisit = 0;

    void collectOutlineEntries(JsonNode node, List<JsonDocumentSymbol> target) {
      if (node.type == JsonNodeType.array) {
        for (int index = 0; index < node.items.length; index++) {
          final JsonNode item = node.items[index];
          if (limit > 0) {
            limit--;
            final Range range = _rangeOf(document, item);
            final JsonDocumentSymbol symbol = JsonDocumentSymbol(
              name: '$index',
              kind: _kindOf(item.type),
              range: range,
              selectionRange: range,
              children: <JsonDocumentSymbol>[],
            );
            target.add(symbol);
            toVisit.add((node: item, result: symbol.children));
          }
        }
      } else if (node.type == JsonNodeType.object) {
        for (final JsonNode property in node.properties) {
          final JsonNode? valueNode = property.valueNode;
          if (valueNode == null) continue;
          if (limit > 0) {
            limit--;
            final JsonDocumentSymbol symbol = JsonDocumentSymbol(
              name: _keyLabel(property),
              detail: _detail(valueNode),
              kind: _kindOf(valueNode.type),
              range: _rangeOf(document, property),
              selectionRange: _rangeOf(document, property.keyNode!),
              children: <JsonDocumentSymbol>[],
            );
            target.add(symbol);
            toVisit.add((node: valueNode, result: symbol.children));
          }
        }
      }
    }

    while (nextToVisit < toVisit.length) {
      final ({JsonNode node, List<JsonDocumentSymbol> result}) next =
          toVisit[nextToVisit++];
      collectOutlineEntries(next.node, next.result);
    }
    return result;
  }

  static const int _maxInt = 0x7fffffffffffffff;

  static Range _rangeOf(JsonTextDocument document, JsonNode node) {
    final Position start = document.positionAt(node.offset);
    final Position end = document.positionAt(node.offset + node.length);
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }

  static JsonSymbolKind _kindOf(JsonNodeType type) {
    switch (type) {
      case JsonNodeType.object:
        return JsonSymbolKind.module;
      case JsonNodeType.string:
        return JsonSymbolKind.string;
      case JsonNodeType.number:
        return JsonSymbolKind.number;
      case JsonNodeType.array:
        return JsonSymbolKind.array;
      case JsonNodeType.boolean:
        return JsonSymbolKind.boolean;
      case JsonNodeType.nullValue:
        return JsonSymbolKind.variable;
      case JsonNodeType.property:
        // Properties are not turned into symbols by the upstream collector.
        return JsonSymbolKind.variable;
    }
  }

  static String _keyLabel(JsonNode property) {
    String name = (property.keyNode?.value as String?) ?? '';
    name = name.replaceAll('\n', '↵');
    if (name.isNotEmpty && name.trim().isNotEmpty) return name;
    return '"$name"';
  }

  static String? _detail(JsonNode node) {
    switch (node.type) {
      case JsonNodeType.boolean:
        return node.value == true ? 'true' : 'false';
      case JsonNodeType.number:
        return jsonNumberToString(node.value as num);
      case JsonNodeType.nullValue:
        return 'null';
      case JsonNodeType.string:
        return node.value as String;
      case JsonNodeType.array:
        return node.items.isEmpty ? '[]' : null;
      case JsonNodeType.object:
        return node.properties.isEmpty ? '{}' : null;
      case JsonNodeType.property:
        return null;
    }
  }
}
