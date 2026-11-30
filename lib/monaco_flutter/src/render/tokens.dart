/// Token category for syntax highlighting.
enum MonacoTokenType { keyword, string, comment, number, plain }

/// A styled span within a single line (UTF-16 offsets, `[start, end)`).
class MonacoToken {
  const MonacoToken(this.start, this.end, this.type, {this.scope});
  final int start;
  final int end;
  final MonacoTokenType type;

  /// Optional Monaco token scope (e.g. `keyword`, `type`, `variable`,
  /// `constant`, `operator`, `delimiter`) used for theme token-color lookup.
  final String? scope;
}

/// Pluggable line tokenizer. The ported engine tokenizer can be adapted to this
/// interface; [SimpleRegexHighlighter] is a language-agnostic default.
abstract class SyntaxHighlighter {
  List<MonacoToken> tokenizeLine(String line);
}

/// Adapts any external tokenizer (e.g. the ported Monarch lexer wrapped to emit
/// scopes) into a [SyntaxHighlighter]. This is the seam for wiring the real
/// engine tokenizer once language definitions are supplied.
class FunctionSyntaxHighlighter implements SyntaxHighlighter {
  const FunctionSyntaxHighlighter(this.tokenize);

  final List<MonacoToken> Function(String line) tokenize;

  @override
  List<MonacoToken> tokenizeLine(String line) => tokenize(line);
}

/// A richer regex highlighter that emits Monaco-like token *scopes*
/// (keyword / type / variable / constant / number / string / comment /
/// operator / delimiter), resolved against the theme's `tokenColors`.
class ScopeRegexHighlighter implements SyntaxHighlighter {
  const ScopeRegexHighlighter();

  static const Set<String> _types = <String>{
    'int', 'double', 'num', 'String', 'bool', 'dynamic', 'void', 'Object',
    'List', 'Map', 'Set', 'Future', 'Stream', 'var', 'Function', 'Never',
  };
  static const Set<String> _constants = <String>{
    'true', 'false', 'null', 'this', 'super',
  };
  static const Set<String> _keywords = <String>{
    'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'break', 'continue',
    'return', 'class', 'interface', 'enum', 'extends', 'implements', 'with',
    'new', 'static', 'final', 'const', 'late', 'async', 'await', 'yield',
    'import', 'export', 'library', 'part', 'try', 'catch', 'finally', 'throw',
    'in', 'is', 'as', 'get', 'set', 'factory', 'mixin', 'required', 'fun',
    'val', 'def', 'function', 'let',
  };

  static final RegExp _pattern = RegExp(
    r'//.*$'
    r'|/\*.*?\*/'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\.|[^'\\])*'"
    r'|\b\d+(?:\.\d+)?\b'
    r'|\b[A-Za-z_]\w*\b'
    r'|[+\-*/%=<>!&|^~?:]+',
    multiLine: true,
  );

  @override
  List<MonacoToken> tokenizeLine(String line) {
    final List<MonacoToken> out = <MonacoToken>[];
    for (final RegExpMatch m in _pattern.allMatches(line)) {
      final String s = m[0]!;
      String scope;
      MonacoTokenType type;
      if (s.startsWith('//') || s.startsWith('/*')) {
        scope = 'comment';
        type = MonacoTokenType.comment;
      } else if (s.startsWith('"') || s.startsWith("'")) {
        scope = 'string';
        type = MonacoTokenType.string;
      } else if (RegExp(r'^\d').hasMatch(s)) {
        scope = 'number';
        type = MonacoTokenType.number;
      } else if (_types.contains(s)) {
        scope = 'type';
        type = MonacoTokenType.keyword;
      } else if (_constants.contains(s)) {
        scope = 'constant';
        type = MonacoTokenType.keyword;
      } else if (_keywords.contains(s)) {
        scope = 'keyword';
        type = MonacoTokenType.keyword;
      } else if (RegExp(r'^[A-Za-z_]').hasMatch(s)) {
        scope = 'variable';
        type = MonacoTokenType.plain;
      } else {
        scope = 'operator';
        type = MonacoTokenType.plain;
      }
      out.add(MonacoToken(m.start, m.end, type, scope: scope));
    }
    return out;
  }
}

class SimpleRegexHighlighter implements SyntaxHighlighter {
  const SimpleRegexHighlighter();

  static final RegExp _pattern = RegExp(
    r'//.*$'
    r'|/\*.*?\*/'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\.|[^'\\])*'"
    r'|\b\d+(?:\.\d+)?\b'
    r'|\b(?:if|else|for|while|do|switch|case|break|continue|return|'
    r'class|interface|enum|extends|implements|new|this|super|static|final|'
    r'const|var|late|void|int|double|num|String|bool|dynamic|async|await|'
    r'import|export|library|part|fun|val|def|function|true|false|null)\b',
    multiLine: true,
  );

  @override
  List<MonacoToken> tokenizeLine(String line) {
    final List<MonacoToken> out = <MonacoToken>[];
    for (final RegExpMatch m in _pattern.allMatches(line)) {
      final String s = m[0]!;
      final MonacoTokenType type;
      if (s.startsWith('//') || s.startsWith('/*')) {
        type = MonacoTokenType.comment;
      } else if (s.startsWith('"') || s.startsWith("'")) {
        type = MonacoTokenType.string;
      } else if (RegExp(r'^\d').hasMatch(s)) {
        type = MonacoTokenType.number;
      } else {
        type = MonacoTokenType.keyword;
      }
      out.add(MonacoToken(m.start, m.end, type));
    }
    return out;
  }
}
