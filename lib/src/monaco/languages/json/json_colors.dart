// JSON document colors and color presentations.
//
// Port of `vscode-json-languageservice`'s `findDocumentColors` /
// `getColorPresentations` (`services/jsonDocumentSymbols.js`) and its color
// helpers (`utils/colors.js` / `hexDigit` / `colorFromHex`).
//
// Scope (see the upstream code): JSON colors only exist for string values
// matched by a JSON schema whose `format` is `color` or `color-hex`. Without a
// matching schema, the upstream JSON worker returns `[]`; this port does the
// same. Upstream `findDocumentColors` calls
// `JSONDocument.getMatchingSchemas(schema.schema)` (the full `validate`
// traversal with a `SchemaCollector`, `parser/jsonParser.js:280`), then keeps
// `!s.inverted && s.schema.format in {color, color-hex} && s.node.type ===
// 'string'`, one result per node offset (`visitedNode`), with the full node
// range (quotes included) and `colorFromHex` parsing. `JsonDocumentColors.find`
// uses the same shared matcher (`JsonSchemaMatcher.matchingSchemasForAll`,
// which applies upstream's combined `{allOf: [...]}` wrapper when several
// schemas resolve), so colors honor `not` inversion, `if`/`then`/`else`,
// `dependentSchemas`/`dependencies`, `anyOf`/`oneOf` best-branch selection,
// `unevaluatedProperties`/`unevaluatedItems`, `contains`'s no-op collector and
// the draft-dependent array keywords through the same `getMatchingSchemas`
// validation traversal used by completion/hover. Schema validation diagnostics
// live in `json_schema_validation.dart`.
//
// `JsonDocumentColors.find` accepts the resolved schema set from
// `JsonLanguageService.documentColorsAsync`, so relative/remote `$schema` and
// external `fileMatch` schemas plus transitive remote `$ref` targets loaded by
// the host are used for colors too; the synchronous `documentColors` / `find`
// path resolves locally only.
// `find` also mirrors upstream `findDocumentColors(document, doc, context)`'s
// `resultLimit` and `onResultLimitExceeded`: the limit counts first-visited
// format-matching string nodes (even values that do not parse as colors), the
// exhausting node is still reported, then the callback fires with the URI and
// traversal stops (`null` = unlimited, `0`/negative still yields one color).
// `fileMatch` globs are simplified: a pattern without `/`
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
import 'json_schema.dart'
    show
        JsonSchemaAssociation,
        JsonSchemaMatch,
        JsonSchemaMatcher,
        JsonSchemaResolution,
        JsonSchemaResolver;
import 'json_text_document.dart';

export 'json_schema.dart' show JsonSchemaAssociation;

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

class JsonDocumentColors {
  const JsonDocumentColors._();

  /// Finds color strings in [jsonDocument] using [schemas].
  ///
  /// [uri] is the document URI used for `fileMatch`; `$schema` in the document
  /// takes precedence over `fileMatch` exactly like upstream
  /// `getSchemaForResource`.
  ///
  /// [resolution] is an already-resolved schema set (from
  /// `JsonSchemaResolver.resolveAsync`, used by
  /// `JsonLanguageService.documentColorsAsync` for remote/relative `$schema`
  /// loading); `null` resolves locally from [jsonDocument], [uri] and [schemas].
  ///
  /// [resultLimit] and [onResultLimitExceeded] mirror upstream
  /// `findDocumentColors(document, doc, context)` (`jsonDocumentSymbols.js`):
  /// the limit counts every first-visited `format: color`/`color-hex` string
  /// node, whether or not its value parses as a color. When the node that
  /// exhausts the budget has been processed, `onResultLimitExceeded` is called
  /// with [uri] (nullable here because the pure-text API can resolve a
  /// document `$schema` without a URI) and matching stops; that last node is
  /// still included. `null` means `Number.MAX_VALUE` (unlimited). A limit of
  /// `0` or less therefore still yields the first color, like upstream.
  static List<JsonColorInformation> find({
    required JsonTextDocument document,
    required JsonDocument jsonDocument,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    JsonSchemaResolution? resolution,
    int? resultLimit,
    void Function(String? uri)? onResultLimitExceeded,
  }) {
    final JsonNode? root = jsonDocument.root;
    if (root == null) return <JsonColorInformation>[];
    final List<Map<String, Object?>> schemaMaps =
        resolution?.schemas ??
        JsonSchemaResolver.resolve(
          document: jsonDocument,
          uri: uri,
          schemas: schemas,
        ).schemas;
    if (schemaMaps.isEmpty) return <JsonColorInformation>[];

    // Upstream `findDocumentColors` runs `doc.getMatchingSchemas(schema.schema)`
    // over the whole document (`focusOffset = -1`) and walks the validation
    // traversal's matches in order. `matchingSchemasForAll` reproduces
    // upstream's combined `{allOf: [...]}` schema for several resolved roots.
    final List<JsonSchemaMatch> matches =
        JsonSchemaMatcher.matchingSchemasForAll(root, schemaMaps);

    final List<JsonColorInformation> result = <JsonColorInformation>[];
    final Set<int> visitedOffsets = <int>{};
    int? limit = resultLimit;
    for (final JsonSchemaMatch match in matches) {
      if (match.inverted) continue;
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
      if (limit != null) {
        limit = limit - 1;
        if (limit <= 0) {
          onResultLimitExceeded?.call(uri);
          return result;
        }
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

  static Range _rangeOf(JsonTextDocument document, JsonNode node) {
    final Position start = document.positionAt(node.offset);
    final Position end = document.positionAt(node.offset + node.length);
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }
}
