/// Token category for syntax highlighting.
enum MonacoTokenType { keyword, string, comment, number }

/// A styled span within a single line (UTF-16 offsets, `[start, end)`).
class MonacoToken {
  const MonacoToken(this.start, this.end, this.type);
  final int start;
  final int end;
  final MonacoTokenType type;
}

/// Pluggable line tokenizer. The ported engine tokenizer can be adapted to this
/// interface; [SimpleRegexHighlighter] is a language-agnostic default.
abstract class SyntaxHighlighter {
  List<MonacoToken> tokenizeLine(String line);
}

/// A small regex-based highlighter (comments / strings / numbers / keywords).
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
