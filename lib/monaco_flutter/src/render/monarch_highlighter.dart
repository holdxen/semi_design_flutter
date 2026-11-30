import '../../../src/monaco/editor/common/languages.dart'
    show Token, TokenizationResult;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_common.dart'
    show ILexer;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_compile.dart'
    show compile;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_lexer.dart'
    show
        IColorThemeForMonarch,
        IConfigurationForMonarch,
        ILanguageServiceForMonarch,
        IStandaloneThemeForMonarch,
        MonarchTokenizer;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_types.dart'
    show
        IMonarchLanguage,
        IMonarchLanguageRule,
        IShortActionCarrier,
        IShortMonarchLanguageRule1;
import 'monarch_language_registry.dart';
import 'tokens.dart';

class _LangService implements ILanguageServiceForMonarch {
  _LangService(this.languageId);
  final String languageId;
  @override
  int encodeLanguageId(String id) => 1;
  @override
  String? getLanguageIdByLanguageName(String languageName) => languageId;
  @override
  String? getLanguageIdByMimeType(String? mimeType) => null;
  @override
  bool isRegisteredLanguageId(String? id) => id == languageId;
  @override
  void requestBasicLanguageFeatures(String id) {}
}

class _ColorTheme implements IColorThemeForMonarch {
  const _ColorTheme();
  @override
  int matchToken(int languageId, String type) => 0;
}

class _Theme implements IStandaloneThemeForMonarch {
  const _Theme();
  @override
  Object getColorTheme() => const _ColorTheme();
}

class _Config implements IConfigurationForMonarch {
  const _Config();
  @override
  int getMaxTokenizationLineLength(String languageId) => 1 << 20;
}

/// A [SyntaxHighlighter] backed by the **ported Monarch lexer**.
///
/// Any language registered in [MonarchLanguageRegistry] (Dart, JS/TS, Python,
/// Java, Go, Rust, C/C++, C#, SQL, Markdown, HTML/CSS/SCSS/LESS, YAML, XML, …)
/// uses the real Monarch definition ported from `monaco-editor`. Unknown ids
/// fall back to the compact built-in definition, and `plaintext` emits no
/// tokens at all.
class MonarchHighlighter implements SyntaxHighlighter {
  MonarchHighlighter({this.languageId = 'dart'});

  final String languageId;
  MonarchTokenizer? _tokenizer;
  bool _isPlaintext = false;

  MonarchTokenizer _ensureTokenizer() {
    final MonarchTokenizer? existing = _tokenizer;
    if (existing != null) return existing;
    final ILexer? ported = MonarchLanguageRegistry.lexerFor(languageId);
    final String canonical =
        MonarchLanguageRegistry.resolve(languageId) ?? languageId;
    final ILexer lexer = ported ?? compile(canonical, _languageFor(canonical));
    final MonarchTokenizer tokenizer = MonarchTokenizer(
      _LangService(canonical),
      const _Theme(),
      canonical,
      lexer,
      const _Config(),
    );
    _tokenizer = tokenizer;
    return tokenizer;
  }

  @override
  List<MonacoToken> tokenizeLine(String line) {
    if (MonarchLanguageRegistry.resolve(languageId) == null &&
        (languageId == 'plaintext' ||
            languageId == 'text' ||
            languageId == 'txt')) {
      _isPlaintext = true;
    }
    if (_isPlaintext) return const <MonacoToken>[];
    final MonarchTokenizer t = _ensureTokenizer();
    final TokenizationResult result = t.tokenize(
      line,
      true,
      t.getInitialState(),
    );
    final List<Token> toks = result.tokens;
    final List<MonacoToken> out = <MonacoToken>[];
    for (int i = 0; i < toks.length; i++) {
      final int start = toks[i].offset;
      final int end = i + 1 < toks.length ? toks[i + 1].offset : line.length;
      final String rawScope = toks[i].type;
      if (rawScope.isEmpty || end <= start) continue;
      String scope = rawScope.split('.').first;
      // Whitespace / unmatched text carries no theme colour.
      if (scope == 'white' || scope == 'source') continue;
      // Monaco's `identifier` is the widget layer's `variable` scope (the
      // theme bridge exposes `variable` / `variable.predefined` colours).
      if (scope == 'identifier') scope = 'variable';
      out.add(MonacoToken(start, end, _typeFor(scope), scope: scope));
    }
    return out;
  }

  static MonacoTokenType _typeFor(String scope) => switch (scope) {
    'comment' => MonacoTokenType.comment,
    'string' => MonacoTokenType.string,
    'number' || 'constant' || 'regexp' => MonacoTokenType.number,
    'variable' ||
    'plain' ||
    'operator' ||
    'delimiter' ||
    'white' => MonacoTokenType.plain,
    _ => MonacoTokenType.keyword,
  };

  static IMonarchLanguageRule _rule(String regex, String token) =>
      IShortMonarchLanguageRule1(regex, IShortActionCarrier(token));

  /// Compact fallback used only when the id has no ported definition.
  static IMonarchLanguage _languageFor(String id) {
    switch (id) {
      case 'javascript':
      case 'js':
        return _jsLanguage(ts: false);
      case 'typescript':
      case 'ts':
        return _jsLanguage(ts: true);
      default:
        return _dartLanguage();
    }
  }

  static IMonarchLanguage _jsLanguage({required bool ts}) {
    final List<IMonarchLanguageRule> rules = <IMonarchLanguageRule>[
      _rule(r'//.*$', 'comment'),
      _rule(r'/\*.*?\*/', 'comment'),
      _rule(r'"(?:\\.|[^"\\])*"', 'string'),
      _rule(r"'(?:\\.|[^'\\])*'", 'string'),
      _rule(r'`(?:\\.|[^`\\])*`', 'string'),
      _rule(r'(true|false|null|undefined)\b', 'constant'),
      _rule(
        r'(var|let|const|function|return|if|else|for|while|do|switch|case|break|continue|new|typeof|instanceof|this|class|extends|super|import|export|from|async|await|yield|throw|try|catch|finally|delete|in|of|default|interface|type|enum|implements|namespace|declare|public|private|protected|readonly|abstract|as|keyof)\b',
        'keyword',
      ),
    ];
    if (ts) {
      rules.add(
        _rule(
          r'(string|number|boolean|symbol|bigint|any|unknown|never|void|object)\b',
          'type',
        ),
      );
    }
    rules.addAll(<IMonarchLanguageRule>[
      _rule(r'\d+(?:\.\d+)?', 'number'),
      _rule(r'[A-Za-z_$][\w$]*', 'variable'),
      _rule(r'[+\-*/%=<>!&|^~?:]+', 'operator'),
      _rule(r'[()\[\]{},.;]', 'delimiter'),
      _rule(r'\s+', ''),
    ]);
    return IMonarchLanguage(
      tokenizer: <String, List<IMonarchLanguageRule>>{'root': rules},
      start: 'root',
    );
  }

  /// A compact Dart tokenizer (comments / strings / numbers / keywords / types
  /// / constants / identifiers / operators / delimiters).
  static IMonarchLanguage _dartLanguage() {
    final List<IMonarchLanguageRule> root = <IMonarchLanguageRule>[
      _rule(r'//.*$', 'comment'),
      _rule(r'/\*.*?\*/', 'comment'),
      _rule(r'"(?:\\.|[^"\\])*"', 'string'),
      _rule(r"'(?:\\.|[^'\\])*'", 'string'),
      _rule(
        r'(if|else|for|while|do|switch|case|break|continue|return|class|enum|extends|implements|with|new|static|final|const|late|async|await|yield|import|export|library|part|try|catch|finally|throw|in|is|as|get|set|factory|mixin|required)\b',
        'keyword',
      ),
      _rule(
        r'(int|double|num|String|bool|dynamic|void|Object|List|Map|Set|Future|Stream|var|Function|Never)\b',
        'type',
      ),
      _rule(r'(true|false|null|this|super)\b', 'constant'),
      _rule(r'\d+(\.\d+)?', 'number'),
      _rule(r'[A-Za-z_]\w*', 'variable'),
      _rule(r'[+\-*/%=<>!&|^~?:]+', 'operator'),
      _rule(r'[()\[\]{},.;]', 'delimiter'),
      _rule(r'\s+', ''),
    ];
    return IMonarchLanguage(
      tokenizer: <String, List<IMonarchLanguageRule>>{'root': root},
      start: 'root',
    );
  }
}
