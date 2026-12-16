// JSONC parser and AST for the JSON language core.
//
// Port of `vscode-json-languageservice`'s parser
// (`parser/jsonParser.js` — `parse`, AST node classes, syntax error ranges and
// messages), which itself sits on `jsonc-parser`'s scanner. The same AST backs
// validation, document symbols, folding ranges, selection ranges and document
// colors upstream.
//
// Upstream deviations (documented in `json.dart` and the module headers):
//   * Only the AST members the JSON language core consumes are ported
//     (`getNodeFromOffset`, node values/parents/children, syntax errors and
//     comment ranges). Schema validation is not part of this slice.
//   * Error message strings, numeric error codes, source and ranges are
//     identical to upstream; they are asserted against captured upstream output
//     in `test/monaco/languages/json/reference/upstream_json_reference.json`.
//
// Pure Dart: no Flutter, no editor controller, no `Document`.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import 'json_diagnostics.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';

/// AST node types, matching upstream `ASTNode.type` strings.
enum JsonNodeType { object, array, property, string, number, boolean, nullValue }

/// A JSON/JSONC AST node.
///
/// One class covers all upstream node classes; unused fields stay at their
/// defaults. [type] is [JsonNodeType.nullValue] for upstream `'null'`.
class JsonNode {
  JsonNode(this.type, this.offset, {this.parent, this.length = 0});

  final JsonNodeType type;

  /// Start offset in the document text (UTF-16 code units).
  int offset;

  /// Full length in UTF-16 code units, including quotes/brackets.
  int length;

  final JsonNode? parent;

  /// Primitive value for string/number/boolean, `null` for `null` nodes.
  /// Number nodes hold a JS-style IEEE-754 double ([double.nan] when the
  /// scanner reported a number error, matching upstream's `Number.NaN`).
  Object? value;

  /// Upstream `NumberASTNode.isInteger` (true when the token had no `.`).
  bool isInteger = true;

  /// Object properties (each a [JsonNodeType.property] node).
  final List<JsonNode> properties = <JsonNode>[];

  /// Array items.
  final List<JsonNode> items = <JsonNode>[];

  // Property node members.
  JsonNode? keyNode;
  JsonNode? valueNode;
  int colonOffset = -1;

  /// Upstream `children`: object properties, array items, or
  /// `[keyNode, valueNode]` for a property.
  List<JsonNode> get children {
    switch (type) {
      case JsonNodeType.object:
        return properties;
      case JsonNodeType.array:
        return items;
      case JsonNodeType.property:
        return <JsonNode>[keyNode!, ?valueNode];
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return const <JsonNode>[];
    }
  }

  /// Evaluates the plain Dart value of this node (upstream `getNodeValue`).
  Object? getNodeValue() {
    switch (type) {
      case JsonNodeType.array:
        return <Object?>[for (final JsonNode item in items) item.getNodeValue()];
      case JsonNodeType.object:
        return <String, Object?>{
          for (final JsonNode property in properties)
            property.keyNode!.value as String: property.valueNode?.getNodeValue(),
        };
      case JsonNodeType.property:
        return valueNode?.getNodeValue();
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
        return value;
      case JsonNodeType.nullValue:
        return null;
    }
  }

  @override
  String toString() => 'JsonNode(${type.name} @$offset+$length)';
}

/// A parsed JSON/JSONC document: root node, syntax errors and comment ranges.
class JsonDocument {
  const JsonDocument({
    this.root,
    this.syntaxErrors = const <JsonDiagnostic>[],
    this.comments = const <Range>[],
  });

  final JsonNode? root;

  /// Syntax errors found by the parser (including duplicate-key warnings and
  /// trailing-comma errors before validation applies its severity options).
  final List<JsonDiagnostic> syntaxErrors;

  /// Ranges of all `//` and `/* */` comments in source order (when parsed with
  /// `collectComments: true`).
  final List<Range> comments;

  /// Returns the innermost node containing [offset].
  ///
  /// With [includeRightBound], a node whose range ends exactly at [offset] also
  /// matches (upstream `getNodeFromOffset(offset, includeRightBound)`).
  JsonNode? getNodeFromOffset(int offset, {bool includeRightBound = false}) {
    final JsonNode? start = root;
    if (start == null) return null;
    return findJsonNodeAtOffset(
      start,
      offset,
      includeRightBound: includeRightBound,
    );
  }
}

/// Finds the innermost node at [offset] (upstream `findNodeAtOffset`).
JsonNode? findJsonNodeAtOffset(
  JsonNode node,
  int offset, {
  bool includeRightBound = false,
}) {
  if (!_contains(node, offset, includeRightBound)) return null;
  final List<JsonNode> children = node.children;
  for (int i = 0; i < children.length && children[i].offset <= offset; i++) {
    final JsonNode? item = findJsonNodeAtOffset(
      children[i],
      offset,
      includeRightBound: includeRightBound,
    );
    if (item != null) return item;
  }
  return node;
}

bool _contains(JsonNode node, int offset, bool includeRightBound) {
  return (offset >= node.offset && offset < node.offset + node.length) ||
      (includeRightBound && offset == node.offset + node.length);
}

/// Formats a JS-style number the way `String(number)` does in upstream symbol
/// details (`1.0` -> `1`, `1e2` -> `100`, `-0` -> `0`, `NaN`/`Infinity`).
String jsonNumberToString(num value) {
  if (value is int) return value.toString();
  final double d = value.toDouble();
  if (d.isNaN) return 'NaN';
  if (d.isInfinite) return d.isNegative ? '-Infinity' : 'Infinity';
  if (d == 0) return '0';
  String text = d.toString();
  if (text.endsWith('.0')) {
    text = text.substring(0, text.length - 2);
  }
  return text;
}

/// Parses `text` into a [JsonDocument] (upstream `JSONDocument`).
///
/// [languageId] is used as the diagnostic source, exactly like upstream
/// `parse(textDocument)` uses `textDocument.languageId`.
JsonDocument parseJson(
  String text, {
  String languageId = 'json',
  bool collectComments = true,
}) {
  return JsonParser.parse(
    JsonTextDocument(text),
    languageId: languageId,
    collectComments: collectComments,
  );
}

/// Port of upstream `parse(textDocument, config)`.
class JsonParser {
  JsonParser._(this._document, this._languageId, this._collectComments)
      : _text = _document.text,
        _scanner = JsonScanner(_document.text);

  final JsonTextDocument _document;
  final String _text;
  final String _languageId;
  final bool _collectComments;
  final JsonScanner _scanner;

  final List<JsonDiagnostic> _problems = <JsonDiagnostic>[];
  final List<Range> _comments = <Range>[];
  int _lastProblemOffset = -1;

  static JsonDocument parse(
    JsonTextDocument document, {
    String languageId = 'json',
    bool collectComments = true,
  }) {
    return JsonParser._(document, languageId, collectComments)._parse();
  }

  JsonDocument _parse() {
    final JsonSyntaxKind firstToken = _scanNext();
    JsonNode? root;
    if (firstToken != JsonSyntaxKind.eof) {
      root = _parseValue(null);
      if (root == null) {
        _error('Expected a JSON object, array or literal.', JsonErrorCode.undefined);
      } else if (_scanner.token != JsonSyntaxKind.eof) {
        _error('End of file expected.', JsonErrorCode.undefined);
      }
    }
    return JsonDocument(
      root: root,
      syntaxErrors: List<JsonDiagnostic>.unmodifiable(_problems),
      comments: List<Range>.unmodifiable(_comments),
    );
  }

  // -------------------------------------------------------------------------
  // Scanner/error plumbing.
  // -------------------------------------------------------------------------

  JsonSyntaxKind _scanNext() {
    while (true) {
      final JsonSyntaxKind token = _scanner.scan();
      _checkScanError();
      switch (token) {
        case JsonSyntaxKind.lineCommentTrivia:
        case JsonSyntaxKind.blockCommentTrivia:
          if (_collectComments) {
            _comments.add(_rangeAt(_scanner.tokenOffset, _scanner.tokenLength));
          }
        case JsonSyntaxKind.trivia:
        case JsonSyntaxKind.lineBreakTrivia:
          break;
        default:
          return token;
      }
    }
  }

  Range _rangeAt(int offset, int length) {
    final start = _document.positionAt(offset);
    final end = _document.positionAt(offset + length);
    return Range(
      start.lineNumber,
      start.column,
      end.lineNumber,
      end.column,
    );
  }

  void _errorAtRange(
    String message,
    int code,
    int startOffset,
    int endOffset, {
    MarkerSeverity severity = MarkerSeverity.error,
  }) {
    if (_problems.isEmpty || startOffset != _lastProblemOffset) {
      final start = _document.positionAt(startOffset);
      final end = _document.positionAt(endOffset);
      _problems.add(
        JsonDiagnostic(
          range: Range(
            start.lineNumber,
            start.column,
            end.lineNumber,
            end.column,
          ),
          severity: severity,
          message: message,
          code: code,
          source: _languageId,
        ),
      );
      _lastProblemOffset = startOffset;
    }
  }

  static final RegExp _whitespace = RegExp(r'\s');

  JsonNode? _error(
    String message,
    int code, {
    JsonNode? node,
    List<JsonSyntaxKind> skipUntilAfter = const <JsonSyntaxKind>[],
    List<JsonSyntaxKind> skipUntil = const <JsonSyntaxKind>[],
  }) {
    int start = _scanner.tokenOffset;
    int end = _scanner.tokenOffset + _scanner.tokenLength;
    if (start == end && start > 0) {
      start--;
      while (start > 0 && _whitespace.hasMatch(_text[start])) {
        start--;
      }
      end = start + 1;
    }
    _errorAtRange(message, code, start, end);
    if (node != null) _finalize(node, false);
    if (skipUntilAfter.isNotEmpty || skipUntil.isNotEmpty) {
      JsonSyntaxKind token = _scanner.token;
      while (token != JsonSyntaxKind.eof) {
        if (skipUntilAfter.contains(token)) {
          _scanNext();
          break;
        } else if (skipUntil.contains(token)) {
          break;
        }
        token = _scanNext();
      }
    }
    return node;
  }

  void _checkScanError() {
    switch (_scanner.tokenError) {
      case JsonScanError.invalidUnicode:
        _error(
          'Invalid unicode sequence in string.',
          JsonErrorCode.invalidUnicode,
        );
      case JsonScanError.invalidEscapeCharacter:
        _error(
          'Invalid escape character in string.',
          JsonErrorCode.invalidEscapeCharacter,
        );
      case JsonScanError.unexpectedEndOfNumber:
        _error(
          'Unexpected end of number.',
          JsonErrorCode.unexpectedEndOfNumber,
        );
      case JsonScanError.unexpectedEndOfComment:
        _error(
          'Unexpected end of comment.',
          JsonErrorCode.unexpectedEndOfComment,
        );
      case JsonScanError.unexpectedEndOfString:
        _error(
          'Unexpected end of string.',
          JsonErrorCode.unexpectedEndOfString,
        );
      case JsonScanError.invalidCharacter:
        _error(
          'Invalid characters in string. Control characters must be escaped.',
          JsonErrorCode.invalidCharacter,
        );
      case JsonScanError.none:
        break;
    }
  }

  JsonNode _finalize(JsonNode node, bool scanNext) {
    node.length = _scanner.tokenOffset + _scanner.tokenLength - node.offset;
    if (scanNext) _scanNext();
    return node;
  }

  // -------------------------------------------------------------------------
  // Grammar.
  // -------------------------------------------------------------------------

  JsonNode? _parseArray(JsonNode? parent) {
    if (_scanner.token != JsonSyntaxKind.openBracketToken) return null;
    final JsonNode node = JsonNode(
      JsonNodeType.array,
      _scanner.tokenOffset,
      parent: parent,
    );
    _scanNext(); // consume OpenBracketToken
    bool needsComma = false;
    while (_scanner.token != JsonSyntaxKind.closeBracketToken &&
        _scanner.token != JsonSyntaxKind.eof) {
      if (_scanner.token == JsonSyntaxKind.commaToken) {
        if (!needsComma) {
          _error('Value expected', JsonErrorCode.valueExpected);
        }
        final int commaOffset = _scanner.tokenOffset;
        _scanNext(); // consume comma
        if (_scanner.token == JsonSyntaxKind.closeBracketToken) {
          if (needsComma) {
            _errorAtRange(
              'Trailing comma',
              JsonErrorCode.trailingComma,
              commaOffset,
              commaOffset + 1,
            );
          }
          continue;
        }
      } else if (needsComma) {
        _error('Expected comma', JsonErrorCode.commaExpected);
      }
      final JsonNode? item = _parseValue(node);
      if (item == null) {
        _error(
          'Value expected',
          JsonErrorCode.valueExpected,
          skipUntil: const <JsonSyntaxKind>[
            JsonSyntaxKind.closeBracketToken,
            JsonSyntaxKind.commaToken,
          ],
        );
      } else {
        node.items.add(item);
      }
      needsComma = true;
    }
    if (_scanner.token != JsonSyntaxKind.closeBracketToken) {
      return _error(
        'Expected comma or closing bracket',
        JsonErrorCode.commaOrCloseBracketExpected,
        node: node,
      );
    }
    return _finalize(node, true);
  }

  JsonNode? _parseObject(JsonNode? parent) {
    if (_scanner.token != JsonSyntaxKind.openBraceToken) return null;
    final JsonNode node = JsonNode(
      JsonNodeType.object,
      _scanner.tokenOffset,
      parent: parent,
    );
    final Map<String, Object> keysSeen = <String, Object>{};
    _scanNext(); // consume OpenBraceToken
    bool needsComma = false;
    while (_scanner.token != JsonSyntaxKind.closeBraceToken &&
        _scanner.token != JsonSyntaxKind.eof) {
      if (_scanner.token == JsonSyntaxKind.commaToken) {
        if (!needsComma) {
          _error('Property expected', JsonErrorCode.propertyExpected);
        }
        final int commaOffset = _scanner.tokenOffset;
        _scanNext(); // consume comma
        if (_scanner.token == JsonSyntaxKind.closeBraceToken) {
          if (needsComma) {
            _errorAtRange(
              'Trailing comma',
              JsonErrorCode.trailingComma,
              commaOffset,
              commaOffset + 1,
            );
          }
          continue;
        }
      } else if (needsComma) {
        _error('Expected comma', JsonErrorCode.commaExpected);
      }
      final JsonNode? property = _parseProperty(node, keysSeen);
      if (property == null) {
        _error(
          'Property expected',
          JsonErrorCode.propertyExpected,
          skipUntil: const <JsonSyntaxKind>[
            JsonSyntaxKind.closeBraceToken,
            JsonSyntaxKind.commaToken,
          ],
        );
      } else {
        node.properties.add(property);
      }
      needsComma = true;
    }
    if (_scanner.token != JsonSyntaxKind.closeBraceToken) {
      return _error(
        'Expected comma or closing brace',
        JsonErrorCode.commaOrCloseBraceExpected,
        node: node,
      );
    }
    return _finalize(node, true);
  }

  JsonNode? _parseProperty(JsonNode parent, Map<String, Object> keysSeen) {
    final JsonNode node = JsonNode(
      JsonNodeType.property,
      _scanner.tokenOffset,
      parent: parent,
    );
    JsonNode? key = _parseString(node);
    if (key == null) {
      if (_scanner.token == JsonSyntaxKind.unknown) {
        // Give a more helpful error message.
        _error(
          'Property keys must be doublequoted',
          JsonErrorCode.propertyKeysMustBeDoublequoted,
        );
        final JsonNode keyNode = JsonNode(
          JsonNodeType.string,
          _scanner.tokenOffset,
          parent: node,
          length: _scanner.tokenLength,
        );
        keyNode.value = _scanner.tokenValue;
        key = keyNode;
        _scanNext(); // consume Unknown
      } else {
        return null;
      }
    }
    node.keyNode = key;

    // For JSON files that forbid code comments, there is a convention to use
    // the key name "//" to add comments. Multiple instances are okay.
    if (key.value != '//') {
      final Object? seen = keysSeen[key.value as String];
      if (seen != null) {
        _errorAtRange(
          'Duplicate object key',
          JsonErrorCode.duplicateKey,
          node.keyNode!.offset,
          node.keyNode!.offset + node.keyNode!.length,
          severity: MarkerSeverity.warning,
        );
        if (seen is JsonNode) {
          _errorAtRange(
            'Duplicate object key',
            JsonErrorCode.duplicateKey,
            seen.keyNode!.offset,
            seen.keyNode!.offset + seen.keyNode!.length,
            severity: MarkerSeverity.warning,
          );
        }
        keysSeen[key.value as String] = true;
      } else {
        keysSeen[key.value as String] = node;
      }
    }

    if (_scanner.token == JsonSyntaxKind.colonToken) {
      node.colonOffset = _scanner.tokenOffset;
      _scanNext(); // consume ColonToken
    } else {
      _error('Colon expected', JsonErrorCode.colonExpected);
      if (_scanner.token == JsonSyntaxKind.stringLiteral &&
          _document.positionAt(key.offset + key.length).lineNumber <
              _document.positionAt(_scanner.tokenOffset).lineNumber) {
        node.length = key.length;
        return node;
      }
    }

    final JsonNode? value = _parseValue(node);
    if (value == null) {
      return _error(
        'Value expected',
        JsonErrorCode.valueExpected,
        node: node,
        skipUntil: const <JsonSyntaxKind>[
          JsonSyntaxKind.closeBraceToken,
          JsonSyntaxKind.commaToken,
        ],
      );
    }
    node.valueNode = value;
    node.length = value.offset + value.length - node.offset;
    return node;
  }

  JsonNode? _parseString(JsonNode? parent) {
    if (_scanner.token != JsonSyntaxKind.stringLiteral) return null;
    final JsonNode node = JsonNode(
      JsonNodeType.string,
      _scanner.tokenOffset,
      parent: parent,
    );
    node.value = _scanner.tokenValue;
    return _finalize(node, true);
  }

  JsonNode? _parseNumber(JsonNode? parent) {
    if (_scanner.token != JsonSyntaxKind.numericLiteral) return null;
    final JsonNode node = JsonNode(
      JsonNodeType.number,
      _scanner.tokenOffset,
      parent: parent,
    );
    // Upstream NumberASTNodeImpl initializes value to Number.NaN and only
    // overwrites it when the scanner reported no error.
    node.value = double.nan;
    if (_scanner.tokenError == JsonScanError.none) {
      final String tokenValue = _scanner.tokenValue;
      final double? numberValue = double.tryParse(tokenValue);
      if (numberValue == null || numberValue.isNaN) {
        return _error(
          'Invalid number format.',
          JsonErrorCode.undefined,
          node: node,
        );
      }
      node.value = numberValue;
      node.isInteger = !tokenValue.contains('.');
    }
    return _finalize(node, true);
  }

  JsonNode? _parseLiteral(JsonNode? parent) {
    switch (_scanner.token) {
      case JsonSyntaxKind.nullKeyword:
        final JsonNode node = JsonNode(
          JsonNodeType.nullValue,
          _scanner.tokenOffset,
          parent: parent,
        );
        return _finalize(node, true);
      case JsonSyntaxKind.trueKeyword:
        final JsonNode node = JsonNode(
          JsonNodeType.boolean,
          _scanner.tokenOffset,
          parent: parent,
        );
        node.value = true;
        return _finalize(node, true);
      case JsonSyntaxKind.falseKeyword:
        final JsonNode node = JsonNode(
          JsonNodeType.boolean,
          _scanner.tokenOffset,
          parent: parent,
        );
        node.value = false;
        return _finalize(node, true);
      default:
        return null;
    }
  }

  JsonNode? _parseValue(JsonNode? parent) {
    return _parseArray(parent) ??
        _parseObject(parent) ??
        _parseString(parent) ??
        _parseNumber(parent) ??
        _parseLiteral(parent);
  }
}
