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
    if (_consume('==')) {
      final Object? expected = _readValue();
      return _stringify(context.get(key)) == _stringify(expected);
    }
    if (_consume('!=')) {
      final Object? expected = _readValue();
      return _stringify(context.get(key)) != _stringify(expected);
    }
    final Object? value = context.get(key);
    return value == true;
  }

  Object? _readValue() {
    _skipWhitespace();
    if (_position < input.length && input.codeUnitAt(_position) == 0x27) {
      // single-quoted string
      _position++;
      final int start = _position;
      while (_position < input.length &&
          input.codeUnitAt(_position) != 0x27) {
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
      while (_position < input.length &&
          input.codeUnitAt(_position) != 0x22) {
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
      final bool isIdChar = (c >= 0x30 && c <= 0x39) ||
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
