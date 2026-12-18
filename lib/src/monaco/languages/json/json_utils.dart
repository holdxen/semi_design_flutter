// Shared pure-Dart helpers for the JSON completion/hover slice.
//
// These utilities mirror the small AST helpers the upstream JSON language
// service uses from `jsonc-parser` / `vscode-json-languageservice`
// (`getNodePath`, `contains`, `getNodeValue` equality and JS
// `JSON.stringify`-compatible encoding). The JSON core (`json.dart`) stays
// pure Dart: no Flutter, controller or `Document`.

import 'dart:convert';

import 'json_parser.dart';

/// Whether [offset] lies inside [node] (upstream `contains`).
bool jsonNodeContains(
  JsonNode node,
  int offset, {
  bool includeRightBound = false,
}) {
  return (offset >= node.offset && offset < node.offset + node.length) ||
      (includeRightBound && offset == node.offset + node.length);
}

/// Root-to-node path of keys/array indices (upstream `getNodePath`).
///
/// Property keys become [String] entries and array items become [int] entries.
/// For a property key node the path includes that key; for the root node the
/// path is empty.
List<Object?> jsonNodePath(JsonNode node) {
  final List<Object?> path = <Object?>[];
  JsonNode current = node;
  while (true) {
    final JsonNode? parent = current.parent;
    if (parent == null) break;
    if (parent.type == JsonNodeType.property) {
      final Object? key = parent.keyNode?.value;
      if (key is String) path.add(key);
    } else if (parent.type == JsonNodeType.array) {
      final int index = parent.items.indexOf(current);
      if (index >= 0) path.add(index);
    }
    current = parent;
  }
  return path.reversed.toList();
}

/// Depth-first visit of [root] and its children (upstream `JSONDocument.visit`).
///
/// The visitor returns whether to descend into the node's children; visiting
/// stops early when it returns `false`. Returns the last visitor result.
bool visitJsonNodes(JsonNode? root, bool Function(JsonNode node) visitor) {
  if (root == null) return true;
  bool doVisit(JsonNode node) {
    final bool descend = visitor(node);
    if (!descend) return false;
    for (final JsonNode child in node.children) {
      if (!doVisit(child)) return false;
    }
    return true;
  }

  return doVisit(root);
}

/// Deep JSON value equality (upstream `objects.equals`), used to match enum and
/// const values against AST node values.
bool jsonValuesEqual(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!jsonValuesEqual(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final MapEntry<Object?, Object?> entry in a.entries) {
      final Object? key = entry.key;
      Object? other;
      if (b.containsKey(key)) {
        other = b[key];
      } else if (key is String && b.containsKey(key)) {
        other = b[key];
      } else {
        return false;
      }
      if (!jsonValuesEqual(entry.value, other)) return false;
    }
    return true;
  }
  return a == b;
}

/// Normalizes JSON values the way JavaScript's `JSON.stringify` sees them:
/// integral doubles print without a trailing `.0`, `-0` prints as `0`, and
/// non-finite numbers become `null`.
Object? normalizeJsonValue(Object? value) {
  if (value is double) {
    if (value.isNaN || value.isInfinite) return null;
    if (value == 0) return 0;
    if (value == value.truncateToDouble() && value.abs() < 1e21) {
      return value.toInt();
    }
    return value;
  }
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key.toString(): normalizeJsonValue(entry.value),
    };
  }
  if (value is List) {
    return <Object?>[
      for (final Object? item in value) normalizeJsonValue(item),
    ];
  }
  return value;
}

/// JS-compatible compact `JSON.stringify(value)`.
String jsonStringify(Object? value) => jsonEncode(normalizeJsonValue(value));

/// JS-compatible pretty `JSON.stringify(value, null, '\t')`.
String jsonPrettyStringify(Object? value) =>
    const JsonEncoder.withIndent('\t').convert(normalizeJsonValue(value));

/// Upstream `stringifyObject` (`utils/json.ts`), used for `defaultSnippets`
/// bodies: pretty JSON with tab indentation where string *values* beginning
/// with `^` are emitted verbatim (the caret marks snippet text such as `$1`
/// placeholders) and every other literal goes through `JSON.stringify`.
///
/// Unlike [jsonPrettyStringify] the closing braces are not escaped, because
/// the output is snippet insert text rather than plain text.
String jsonStringifySnippetValue(Object? value) {
  String stringifyLiteral(Object? literal) {
    if (literal is String && literal.startsWith('^')) {
      return literal.substring(1);
    }
    return jsonStringify(literal);
  }

  return _stringifySnippetObject(
    normalizeJsonValue(value),
    '',
    stringifyLiteral,
  );
}

String _stringifySnippetObject(
  Object? object,
  String indent,
  String Function(Object?) stringifyLiteral,
) {
  final String newIndent = '$indent\t';
  if (object is List) {
    if (object.isEmpty) return '[]';
    final StringBuffer buffer = StringBuffer('[\n');
    for (int i = 0; i < object.length; i++) {
      buffer.write(newIndent);
      buffer.write(
        _stringifySnippetObject(object[i], newIndent, stringifyLiteral),
      );
      if (i < object.length - 1) buffer.write(',');
      buffer.write('\n');
    }
    buffer.write('$indent]');
    return buffer.toString();
  }
  if (object is Map) {
    if (object.isEmpty) return '{}';
    final StringBuffer buffer = StringBuffer('{\n');
    final List<Object?> keys = object.keys.toList(growable: false);
    for (int i = 0; i < keys.length; i++) {
      final Object? key = keys[i];
      buffer.write(newIndent);
      buffer.write(jsonStringify(key is String ? key : '$key'));
      buffer.write(': ');
      buffer.write(
        _stringifySnippetObject(object[key], newIndent, stringifyLiteral),
      );
      if (i < keys.length - 1) buffer.write(',');
      buffer.write('\n');
    }
    buffer.write('$indent}');
    return buffer.toString();
  }
  return stringifyLiteral(object);
}

/// Node type name matching upstream AST/schema type names (`null` for
/// [JsonNodeType.nullValue]).
String jsonNodeTypeName(JsonNodeType type) {
  switch (type) {
    case JsonNodeType.object:
      return 'object';
    case JsonNodeType.array:
      return 'array';
    case JsonNodeType.property:
      return 'property';
    case JsonNodeType.string:
      return 'string';
    case JsonNodeType.number:
      return 'number';
    case JsonNodeType.boolean:
      return 'boolean';
    case JsonNodeType.nullValue:
      return 'null';
  }
}
