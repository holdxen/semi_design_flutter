// JSON document colors and color presentations.
//
// Port of `vscode-json-languageservice`'s `findDocumentColors` /
// `getColorPresentations` (`services/jsonDocumentSymbols.js`) and its color
// helpers (`utils/colors.js` / `hexDigit` / `colorFromHex`).
//
// Scope (see the upstream code): JSON colors only exist for string values
// matched by a JSON schema whose `format` is `color` or `color-hex`. Without a
// matching schema, the upstream JSON worker returns `[]`; this port does the
// same. A focused subset of JSON Schema is traversed for matching:
//   `properties`, `patternProperties`, `additionalProperties`, `items`,
//   `prefixItems`, and `allOf` (plus nested combinations).
// Schema validation diagnostics, `$ref` resolution, `anyOf`/`oneOf`/`if`, and
// remote schema loading are out of scope for this slice and are not claimed;
// array-form `items` is ignored like upstream's default 2020-12 draft (use
// `prefixItems`). `fileMatch` globs are simplified: a pattern without `/`
// matches the basename, a pattern with `/` is matched as a `**/`-prefixed glob
// against the URI path (upstream's globstar edge cases may differ).
//
// Supported color values are the hex forms upstream `colorFromHex` accepts:
// `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`. Note the upstream leniency: any
// string of those lengths starting with `#` parses, with non-hex digits
// treated as 0 (so `#GGGGGG` is opaque black) — asserted in the reference.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'dart:convert';

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_formatter.dart' show JsonTextEdit;
import 'json_parser.dart';
import 'json_text_document.dart';

/// RGBA color with channels in `[0, 1]`, mirroring upstream `Color`.
class JsonColor {
  const JsonColor({
    required this.red,
    required this.green,
    required this.blue,
    required this.alpha,
  });

  final double red;
  final double green;
  final double blue;
  final double alpha;

  /// 8-bit channels rounded the way upstream `getColorPresentations` does.
  int get red256 => (red * 255).round();
  int get green256 => (green * 255).round();
  int get blue256 => (blue * 255).round();
  int get alpha256 => (alpha * 255).round();

  @override
  bool operator ==(Object other) =>
      other is JsonColor &&
      other.red == red &&
      other.green == green &&
      other.blue == blue &&
      other.alpha == alpha;

  @override
  int get hashCode => Object.hash(red, green, blue, alpha);

  @override
  String toString() => 'JsonColor($red, $green, $blue, $alpha)';
}

/// A color value found in a JSON string, with its full string range (quotes
/// included), matching upstream `ColorInformation` after the adapter's
/// coordinate conversion.
class JsonColorInformation {
  const JsonColorInformation({required this.range, required this.color});

  final Range range;
  final JsonColor color;
}

/// A presentation for a color: the hex label and the text edit replacing the
/// color string (upstream `getColorPresentations` returns a JSON-quoted label).
class JsonColorPresentation {
  const JsonColorPresentation({required this.label, required this.textEdit});

  final String label;
  final JsonTextEdit textEdit;
}

/// A schema association, mirroring the `json.schemas` entries registered via
/// upstream `LanguageService.configure({ schemas })`.
class JsonSchemaAssociation {
  const JsonSchemaAssociation({
    required this.uri,
    this.fileMatch = const <String>[],
    this.schema,
  });

  /// Schema id; also matched against a document's `$schema` property.
  final String uri;

  /// Glob patterns for file URIs; `!` prefix excludes. Patterns without `/`
  /// match the basename; patterns with `/` match the URI path (a
  /// `**/`-prefixed glob).
  final List<String> fileMatch;

  /// The schema object (JSON-decoded map). `null` means "not available
  /// locally" (upstream would try to fetch it; this slice does not).
  final Map<String, Object?>? schema;
}

class JsonDocumentColors {
  const JsonDocumentColors._();

  /// Finds color strings in [jsonDocument] using [schemas].
  ///
  /// [uri] is the document URI used for `fileMatch`; `$schema` in the document
  /// takes precedence over `fileMatch` exactly like upstream
  /// `getSchemaForResource`.
  static List<JsonColorInformation> find({
    required JsonTextDocument document,
    required JsonDocument jsonDocument,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
  }) {
    final JsonNode? root = jsonDocument.root;
    if (root == null) return <JsonColorInformation>[];
    final List<Map<String, Object?>> schemaMaps = _resolveSchemas(
      jsonDocument,
      uri,
      schemas,
    );
    if (schemaMaps.isEmpty) return <JsonColorInformation>[];

    final List<({JsonNode node, Map<String, Object?> schema})> matches =
        <({JsonNode node, Map<String, Object?> schema})>[];
    for (final Map<String, Object?> schema in schemaMaps) {
      _validate(root, schema, matches, 0);
    }

    final List<JsonColorInformation> result = <JsonColorInformation>[];
    final Set<int> visitedOffsets = <int>{};
    for (final ({JsonNode node, Map<String, Object?> schema}) match in matches) {
      final JsonNode node = match.node;
      if (node.type != JsonNodeType.string) continue;
      final Object? format = match.schema['format'];
      if (format != 'color' && format != 'color-hex') continue;
      if (!visitedOffsets.add(node.offset)) continue;
      final String value = (node.value as String?) ?? '';
      final JsonColor? color = colorFromHex(value);
      if (color != null) {
        result.add(
          JsonColorInformation(
            range: _rangeOf(document, node),
            color: color,
          ),
        );
      }
    }
    return result;
  }

  /// Color presentations for [color] replacing [range] (upstream
  /// `getColorPresentations`, which returns exactly one hex presentation).
  static List<JsonColorPresentation> presentations(
    JsonColor color,
    Range range,
  ) {
    String twoDigitHex(int n) {
      final String hex = n.toRadixString(16);
      return hex.length != 2 ? '0$hex' : hex;
    }

    final String rgb = '#${twoDigitHex(color.red256)}'
        '${twoDigitHex(color.green256)}'
        '${twoDigitHex(color.blue256)}';
    final String label =
        color.alpha == 1 ? rgb : '$rgb${twoDigitHex(color.alpha256)}';
    return <JsonColorPresentation>[
      JsonColorPresentation(
        label: label,
        textEdit: JsonTextEdit(
          range: range,
          // Upstream uses JSON.stringify(label), i.e. a JSON string literal.
          newText: jsonEncode(label),
        ),
      ),
    ];
  }

  /// Parses the hex forms upstream `colorFromHex` supports.
  ///
  /// Returns `null` for anything not starting with `#` or not of length
  /// 4/5/7/9. Invalid hex digits contribute 0 (upstream `hexDigit` behavior).
  static JsonColor? colorFromHex(String text) {
    if (text.isEmpty || text.codeUnitAt(0) != 0x23 /* # */) return null;
    int hex(int index) => _hexDigit(text.codeUnitAt(index));
    switch (text.length) {
      case 4:
        return JsonColor(
          red: (hex(1) * 0x11) / 255.0,
          green: (hex(2) * 0x11) / 255.0,
          blue: (hex(3) * 0x11) / 255.0,
          alpha: 1,
        );
      case 5:
        return JsonColor(
          red: (hex(1) * 0x11) / 255.0,
          green: (hex(2) * 0x11) / 255.0,
          blue: (hex(3) * 0x11) / 255.0,
          alpha: (hex(4) * 0x11) / 255.0,
        );
      case 7:
        return JsonColor(
          red: (hex(1) * 0x10 + hex(2)) / 255.0,
          green: (hex(3) * 0x10 + hex(4)) / 255.0,
          blue: (hex(5) * 0x10 + hex(6)) / 255.0,
          alpha: 1,
        );
      case 9:
        return JsonColor(
          red: (hex(1) * 0x10 + hex(2)) / 255.0,
          green: (hex(3) * 0x10 + hex(4)) / 255.0,
          blue: (hex(5) * 0x10 + hex(6)) / 255.0,
          alpha: (hex(7) * 0x10 + hex(8)) / 255.0,
        );
      default:
        return null;
    }
  }

  static int _hexDigit(int charCode) {
    const int digit0 = 48;
    const int digit9 = 57;
    const int upperA = 65;
    const int lowerA = 97;
    const int lowerF = 102;
    if (charCode < digit0) return 0;
    if (charCode <= digit9) return charCode - digit0;
    if (charCode < lowerA) charCode += lowerA - upperA;
    if (charCode >= lowerA && charCode <= lowerF) {
      return charCode - lowerA + 10;
    }
    return 0;
  }

  // -------------------------------------------------------------------------
  // Schema resolution (the subset needed for color matching).
  // -------------------------------------------------------------------------

  static List<Map<String, Object?>> _resolveSchemas(
    JsonDocument jsonDocument,
    String? uri,
    List<JsonSchemaAssociation> schemas,
  ) {
    // 1. `$schema` in the document root takes precedence.
    String? schemaId;
    final JsonNode? root = jsonDocument.root;
    if (root != null && root.type == JsonNodeType.object) {
      for (final JsonNode property in root.properties) {
        if (property.keyNode?.value == r'$schema' &&
            property.valueNode?.type == JsonNodeType.string) {
          schemaId = property.valueNode!.value as String;
          break;
        }
      }
    }
    if (schemaId != null) {
      final String normalizedId = _normalizeId(schemaId);
      for (final JsonSchemaAssociation association in schemas) {
        if (association.schema != null &&
            _normalizeId(association.uri) == normalizedId) {
          return <Map<String, Object?>>[association.schema!];
        }
      }
      // Upstream would try to load the schema; without a request service the
      // resolved schema is undefined, so no colors.
      return <Map<String, Object?>>[];
    }

    // 2. `fileMatch` associations.
    if (uri == null) return <Map<String, Object?>>[];
    final String normalizedResource = _normalizeResource(uri);
    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final JsonSchemaAssociation association in schemas) {
      final Map<String, Object?>? schema = association.schema;
      if (schema == null || association.fileMatch.isEmpty) continue;
      if (_matchesAny(association.fileMatch, normalizedResource)) {
        result.add(schema);
      }
    }
    return result;
  }

  static String _normalizeId(String id) {
    String value = id.trim();
    while (value.endsWith('#')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String _normalizeResource(String uri) {
    String value = uri;
    final int hashIndex = value.indexOf('#');
    if (hashIndex >= 0) value = value.substring(0, hashIndex);
    final int queryIndex = value.indexOf('?');
    if (queryIndex >= 0) value = value.substring(0, queryIndex);
    final int schemeEnd = value.indexOf('://');
    if (schemeEnd < 0) return value;
    final String scheme = value.substring(0, schemeEnd).toLowerCase();
    final String rest = value.substring(schemeEnd + 3);
    final int slash = rest.indexOf('/');
    if (slash < 0) return '$scheme://${rest.toLowerCase()}/';
    final String authority = rest.substring(0, slash).toLowerCase();
    return '$scheme://$authority${rest.substring(slash)}';
  }

  static String _pathOf(String normalizedResource) {
    final int schemeEnd = normalizedResource.indexOf('://');
    if (schemeEnd < 0) return normalizedResource;
    final String rest = normalizedResource.substring(schemeEnd + 3);
    final int slash = rest.indexOf('/');
    if (slash < 0) return '/';
    return rest.substring(slash);
  }

  static bool _matchesAny(List<String> patterns, String normalizedResource) {
    final String path = _pathOf(normalizedResource);
    final int lastSlash = path.lastIndexOf('/');
    final String basename = lastSlash >= 0 ? path.substring(lastSlash + 1) : path;
    bool match = false;
    for (final String rawPattern in patterns) {
      String pattern = rawPattern;
      final bool include = !pattern.startsWith('!');
      if (!include) pattern = pattern.substring(1);
      if (pattern.isEmpty) continue;
      if (pattern.startsWith('/')) pattern = pattern.substring(1);
      if (pattern.contains('/')) {
        final String normalizedPattern =
            pattern.startsWith('**/') ? pattern : '**/$pattern';
        if (_globRegex(normalizedPattern).hasMatch(path)) match = include;
      } else {
        if (_globRegex(pattern).hasMatch(basename)) match = include;
      }
    }
    return match;
  }

  static RegExp _globRegex(String glob) {
    final StringBuffer buffer = StringBuffer('^');
    int i = 0;
    while (i < glob.length) {
      final String ch = glob[i];
      if (ch == '*') {
        if (i + 1 < glob.length && glob[i + 1] == '*') {
          int j = i;
          while (j < glob.length && glob[j] == '*') {
            j++;
          }
          if (j < glob.length && glob[j] == '/') {
            buffer.write('(?:.*/)?');
            i = j + 1;
          } else {
            buffer.write('.*');
            i = j;
          }
        } else {
          buffer.write('[^/]*');
          i++;
        }
      } else if (ch == '?') {
        buffer.write('[^/]');
        i++;
      } else {
        buffer.write(RegExp.escape(ch));
        i++;
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString());
  }

  // -------------------------------------------------------------------------
  // Schema traversal for color-format matching.
  // -------------------------------------------------------------------------

  static Map<String, Object?>? _mapOf(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): entry.value,
      };
    }
    return null;
  }

  static RegExp? _tryRegex(String pattern) {
    try {
      return RegExp(pattern);
    } catch (_) {
      return null;
    }
  }

  /// Walks [node] under [schemaRef] in the same order upstream
  /// `JSONDocument.validate` does (allOf first, then type-specific children,
  /// then the node's own matching schema), collecting `(node, schema)` pairs.
  static void _validate(
    JsonNode node,
    Object? schemaRef,
    List<({JsonNode node, Map<String, Object?> schema})> matches,
    int depth,
  ) {
    if (depth > 64) return;
    if (node.type == JsonNodeType.property) {
      final JsonNode? valueNode = node.valueNode;
      if (valueNode != null) {
        _validate(valueNode, schemaRef, matches, depth + 1);
      }
      return;
    }
    final Map<String, Object?>? schema = _mapOf(schemaRef);
    if (schema == null) return; // boolean schemas carry no format

    final Object? allOf = schema['allOf'];
    if (allOf is List) {
      for (final Object? subSchema in allOf) {
        _validate(node, subSchema, matches, depth + 1);
      }
    }

    switch (node.type) {
      case JsonNodeType.object:
        _validateObject(node, schema, matches, depth);
      case JsonNodeType.array:
        _validateArray(node, schema, matches, depth);
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
      case JsonNodeType.property:
        break;
    }
    matches.add((node: node, schema: schema));
  }

  static void _validateObject(
    JsonNode node,
    Map<String, Object?> schema,
    List<({JsonNode node, Map<String, Object?> schema})> matches,
    int depth,
  ) {
    final Map<String, JsonNode?> seenKeys = <String, JsonNode?>{};
    final Set<String> unprocessed = <String>{};
    for (final JsonNode property in node.properties) {
      final String? key = property.keyNode?.value as String?;
      if (key == null) continue;
      seenKeys[key] = property.valueNode;
      unprocessed.add(key);
    }

    final Map<String, Object?>? properties = _mapOf(schema['properties']);
    if (properties != null) {
      for (final MapEntry<String, Object?> entry in properties.entries) {
        unprocessed.remove(entry.key);
        final JsonNode? child = seenKeys[entry.key];
        if (child != null) {
          _validate(child, entry.value, matches, depth + 1);
        }
      }
    }

    final Map<String, Object?>? patternProperties =
        _mapOf(schema['patternProperties']);
    if (patternProperties != null) {
      for (final MapEntry<String, Object?> entry
          in patternProperties.entries) {
        final RegExp? regex = _tryRegex(entry.key);
        if (regex == null) continue;
        final List<String> processed = <String>[];
        for (final String propertyName in unprocessed) {
          if (regex.hasMatch(propertyName)) {
            processed.add(propertyName);
            final JsonNode? child = seenKeys[propertyName];
            if (child != null) {
              _validate(child, entry.value, matches, depth + 1);
            }
          }
        }
        unprocessed.removeAll(processed);
      }
    }

    if (schema.containsKey('additionalProperties')) {
      final Object? additionalProperties = schema['additionalProperties'];
      if (additionalProperties != null && additionalProperties != false) {
        for (final String propertyName in unprocessed.toList()) {
          final JsonNode? child = seenKeys[propertyName];
          if (child != null) {
            _validate(child, additionalProperties, matches, depth + 1);
          }
        }
      }
      unprocessed.clear();
    }
  }

  static void _validateArray(
    JsonNode node,
    Map<String, Object?> schema,
    List<({JsonNode node, Map<String, Object?> schema})> matches,
    int depth,
  ) {
    int index = 0;
    final Object? prefixItems = schema['prefixItems'];
    if (prefixItems is List) {
      final int max = prefixItems.length < node.items.length
          ? prefixItems.length
          : node.items.length;
      for (; index < max; index++) {
        _validate(node.items[index], prefixItems[index], matches, depth + 1);
      }
    }
    final Object? items = schema['items'];
    if (items != null && items is! List && index < node.items.length) {
      for (; index < node.items.length; index++) {
        _validate(node.items[index], items, matches, depth + 1);
      }
    }
  }

  static Range _rangeOf(JsonTextDocument document, JsonNode node) {
    final Position start = document.positionAt(node.offset);
    final Position end = document.positionAt(node.offset + node.length);
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }
}
