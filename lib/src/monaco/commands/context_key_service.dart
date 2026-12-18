// Context keys and the `when` expressions used by keybindings and (later)
// editor actions.
//
// Monaco's context key service stores named boolean/string/number values and
// evaluates expressions such as `editorTextFocus && !editorReadOnly`. The full
// implementation is a dependency-injected service; the editor only needs the
// expression evaluator and a small registry, so this is a deliberately small
// pure-Dart port of `common/contextkey.ts` semantics.
//
// Supported expression subset:
//   key              truthy lookup
//   !expr            negation
//   expr && expr     conjunction
//   expr || expr     disjunction
//   (expr)           grouping
//   key == value     equality (string / bool / number / quoted string)
//   key != value     inequality
//   key <  value     numeric comparison (upstream `ContextKeySmallerExpr`)
//   key <= value     numeric comparison (`ContextKeySmallerEqualsExpr`)
//   key >  value     numeric comparison (`ContextKeyGreaterExpr`)
//   key >= value     numeric comparison (`ContextKeyGreaterEqualsExpr`)
//
// Unknown keys are false for a bare key, and "not equal" for ==. Comparisons
// are case-sensitive, matching Monaco's string context keys.

class ContextKeyService {
  ContextKeyService([Map<String, Object?>? initial])
    : _values = <String, Object?>{...?initial};

  final Map<String, Object?> _values;

  Object? get(String key) => _values[key];

  bool getBool(String key) => _values[key] == true;

  String getString(String key, [String fallback = '']) {
    final Object? value = _values[key];
    return value is String ? value : fallback;
  }

  void set(String key, Object? value) {
    _values[key] = value;
  }

  void setAll(Map<String, Object?> values) {
    _values.addAll(values);
  }

  void remove(String key) {
    _values.remove(key);
  }

  /// Evaluates a Monaco-style `when` expression. A null/empty expression is true.
  bool evaluate(String? expression) {
    if (expression == null || expression.trim().isEmpty) return true;
    final _WhenParser parser = _WhenParser(expression, this);
    final bool result = parser.parse();
    if (!parser.atEnd) {
      throw FormatException('Unexpected token in when expression', expression);
    }
    return result;
  }
}

/// Parses and evaluates a `when` expression.
class _WhenParser {
  _WhenParser(this.input, this.context) {
    _skipWhitespace();
  }

  final String input;
  final ContextKeyService context;
  int _position = 0;

  bool get atEnd {
    _skipWhitespace();
    return _position >= input.length;
  }

  bool parse() => _parseOr();

  bool _parseOr() {
    bool value = _parseAnd();
    while (_match('||')) {
      final bool right = _parseAnd();
      value = value || right;
    }
    return value;
  }

  bool _parseAnd() {
    bool value = _parseUnary();
    while (_match('&&')) {
      final bool right = _parseUnary();
      value = value && right;
    }
    return value;
  }

  bool _parseUnary() {
    _skipWhitespace();
    if (_consume('!')) return !_parseUnary();
    if (_consume('(')) {
      final bool value = _parseOr();
      _expect(')');
      return value;
    }
    return _parseComparison();
  }

  bool _parseComparison() {
    final String key = _readIdentifier();
    _skipWhitespace();
    if (_consume('=~')) {
      final RegExp? regex = _readRegex();
      if (regex == null) return false;
      final Object? value = context.get(key);
      return value != null && regex.hasMatch(value.toString());
    }
    if (_consumeWord('not')) {
      _skipWhitespace();
      if (!_consumeWord('in')) {
        throw FormatException("Expected 'in' after 'not'", input, _position);
      }
      final Object? source = _readMembershipSource();
      return !_membershipContains(key, source);
    }
    if (_consumeWord('in')) {
      final Object? source = _readMembershipSource();
      return _membershipContains(key, source);
    }
    if (_consume('==')) {
      final Object? expected = _readValue();
      return _stringify(context.get(key)) == _stringify(expected);
    }
    if (_consume('!=')) {
      final Object? expected = _readValue();
      return _stringify(context.get(key)) != _stringify(expected);
    }
    // Comparison operators, in upstream precedence order: `<=`/`>=` must be
    // tested before `<`/`>` so the two-character forms win.
    if (_consume('<=')) return _compare(key, _readValue(), (num a, num b) => a <= b);
    if (_consume('>=')) return _compare(key, _readValue(), (num a, num b) => a >= b);
    if (_consume('<')) return _compare(key, _readValue(), (num a, num b) => a < b);
    if (_consume('>')) return _compare(key, _readValue(), (num a, num b) => a > b);
    final Object? value = context.get(key);
    return value == true;
  }

  /// Upstream `ContextKey{G,S}maller(Equals)Expr.evaluate`.
  ///
  /// Mirrors upstream exactly:
  ///   * `withFloatOrStr`: a string right-hand side that parses as a float becomes
  ///     that number; a non-numeric string stays a string;
  ///   * `evaluate` returns `false` when the right-hand side is a string (so
  ///     `a > b` is always false), and
  ///   * otherwise compares `parseFloat(contextValue)` with the number. A
  ///     non-numeric or missing left-hand value parses to `NaN`, and every
  ///     comparison against `NaN` is `false` — including `<=`/`>=`.
  bool _compare(String key, Object? right, bool Function(num, num) op) {
    if (right is bool || right == null) return false;
    final num? expected = right is num
        ? right
        : _parseFloat(right.toString());
    if (expected == null) return false; // RHS stayed a string -> false.
    final Object? raw = context.get(key);
    final num? actual = raw == null
        ? null
        : raw is num
            ? raw
            : _parseFloat(raw.toString());
    if (actual == null) return false; // NaN compared with anything
    return op(actual, expected);
  }

  /// JS `parseFloat` prefix parse (`'11px'` -> 11, `'2abc'` -> 2), returning
  /// `null` where JS yields `NaN`. `Infinity` is a valid JS float result.
  static num? _parseFloat(String text) {
    final String trimmed = text.trimLeft();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('Infinity')) return double.infinity;
    if (trimmed.startsWith('-Infinity')) return double.negativeInfinity;
    final RegExpMatch? match = RegExp(
      r'^[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?',
    ).firstMatch(trimmed);
    if (match == null) return null;
    return num.tryParse(match.group(0)!);
  }

  Object? _readMembershipSource() {
    final Object? literal = _readValue();
    if (literal is String) {
      final Object? fromContext = context.get(literal);
      if (fromContext != null) return fromContext;
    }
    return literal;
  }

  bool _membershipContains(String key, Object? source) {
    final Object? item = context.get(key);
    if (source == null || item == null) return false;
    if (source is Iterable) {
      return source.any(
        (Object? element) => _stringify(element) == _stringify(item),
      );
    }
    if (source is Map) {
      return source.containsKey(item);
    }
    if (source is String) {
      return source
          .split(RegExp(r'\s+'))
          .where((String part) => part.isNotEmpty)
          .contains(item.toString());
    }
    return false;
  }

  RegExp? _readRegex() {
    _skipWhitespace();
    if (_position >= input.length) return null;
    if (input.codeUnitAt(_position) != 0x2F) {
      // Treat a bare token as a pattern without flags.
      final String token = _readToken();
      return RegExp(token);
    }
    _position++;
    final StringBuffer pattern = StringBuffer();
    bool escaped = false;
    while (_position < input.length) {
      final int c = input.codeUnitAt(_position++);
      if (escaped) {
        pattern.writeCharCode(0x5C);
        pattern.writeCharCode(c);
        escaped = false;
        continue;
      }
      if (c == 0x5C) {
        escaped = true;
        continue;
      }
      if (c == 0x2F) break;
      pattern.writeCharCode(c);
    }
    final int flagStart = _position;
    while (_position < input.length) {
      final int c = input.codeUnitAt(_position);
      if ((c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A)) {
        _position++;
      } else {
        break;
      }
    }
    final String flags = input.substring(flagStart, _position);
    return RegExp(
      pattern.toString(),
      caseSensitive: !flags.contains('i'),
      multiLine: flags.contains('m'),
      unicode: flags.contains('u'),
      dotAll: flags.contains('s'),
    );
  }

  bool _consumeWord(String word) {
    _skipWhitespace();
    if (!input.startsWith(word, _position)) return false;
    final int end = _position + word.length;
    if (end < input.length) {
      final int c = input.codeUnitAt(end);
      final bool isIdChar =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          c == 0x5F ||
          c == 0x2E;
      if (isIdChar) return false;
    }
    _position = end;
    return true;
  }

  Object? _readValue() {
    _skipWhitespace();
    if (_position < input.length && input.codeUnitAt(_position) == 0x27) {
      // single-quoted string
      _position++;
      final int start = _position;
      while (_position < input.length && input.codeUnitAt(_position) != 0x27) {
        _position++;
      }
      final String value = input.substring(start, _position);
      if (_position < input.length) _position++;
      return value;
    }
    if (_position < input.length && input.codeUnitAt(_position) == 0x22) {
      // double-quoted string
      _position++;
      final int start = _position;
      while (_position < input.length && input.codeUnitAt(_position) != 0x22) {
        _position++;
      }
      final String value = input.substring(start, _position);
      if (_position < input.length) _position++;
      return value;
    }
    final String token = _readToken();
    if (token == 'true') return true;
    if (token == 'false') return false;
    final num? asNumber = num.tryParse(token);
    return asNumber ?? token;
  }

  String _readIdentifier() {
    _skipWhitespace();
    final int start = _position;
    while (_position < input.length) {
      final int c = input.codeUnitAt(_position);
      final bool isIdChar =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          c == 0x5F ||
          c == 0x2E; // dot for namespaced keys like editor.action
      if (!isIdChar) break;
      _position++;
    }
    if (start == _position) {
      throw FormatException('Expected a context key', input, _position);
    }
    return input.substring(start, _position);
  }

  String _readToken() {
    _skipWhitespace();
    final int start = _position;
    while (_position < input.length) {
      final int c = input.codeUnitAt(_position);
      if (_isWhitespace(c) ||
          input.startsWith('&&', _position) ||
          input.startsWith('||', _position) ||
          c == 0x29) {
        break;
      }
      _position++;
    }
    if (start == _position) {
      throw FormatException('Expected a value', input, _position);
    }
    return input.substring(start, _position);
  }

  void _skipWhitespace() {
    while (_position < input.length &&
        _isWhitespace(input.codeUnitAt(_position))) {
      _position++;
    }
  }

  static bool _isWhitespace(int c) => c == 0x20 || c == 0x09 || c == 0x0A;

  bool _consume(String token) {
    _skipWhitespace();
    if (input.startsWith(token, _position)) {
      _position += token.length;
      return true;
    }
    return false;
  }

  bool _match(String token) {
    _skipWhitespace();
    if (input.startsWith(token, _position)) {
      _position += token.length;
      return true;
    }
    return false;
  }

  void _expect(String token) {
    if (!_consume(token)) {
      throw FormatException('Expected "$token"', input, _position);
    }
  }

  static String _stringify(Object? value) {
    if (value == null) return '';
    if (value is bool || value is num) return value.toString();
    return value.toString();
  }
}
