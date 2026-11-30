import '../../../src/monaco/editor/standalone/common/monarch/monarch_compile.dart'
    show compile;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_common.dart'
    show ILexer;
import '../../../src/monaco/editor/standalone/common/monarch/monarch_types.dart'
    show IMonarchLanguage;

import '../../../src/monaco/languages/definitions/bat/bat.dart' as bat;
import '../../../src/monaco/languages/definitions/clojure/clojure.dart'
    as clojure;
import '../../../src/monaco/languages/definitions/cpp/cpp.dart' as cpp;
import '../../../src/monaco/languages/definitions/csharp/csharp.dart' as csharp;
import '../../../src/monaco/languages/definitions/css/css.dart' as css;
import '../../../src/monaco/languages/definitions/dart/dart.dart' as dart;
import '../../../src/monaco/languages/definitions/dockerfile/dockerfile.dart'
    as dockerfile;
import '../../../src/monaco/languages/definitions/elixir/elixir.dart' as elixir;
import '../../../src/monaco/languages/definitions/fsharp/fsharp.dart' as fsharp;
import '../../../src/monaco/languages/definitions/go/go.dart' as go;
import '../../../src/monaco/languages/definitions/graphql/graphql.dart'
    as graphql;
import '../../../src/monaco/languages/definitions/html/html.dart' as html;
import '../../../src/monaco/languages/definitions/ini/ini.dart' as ini;
import '../../../src/monaco/languages/definitions/java/java.dart' as java;
import '../../../src/monaco/languages/definitions/javascript/javascript.dart'
    as javascript;
import '../../../src/monaco/languages/definitions/julia/julia.dart' as julia;
import '../../../src/monaco/languages/definitions/kotlin/kotlin.dart' as kotlin;
import '../../../src/monaco/languages/definitions/less/less.dart' as less;
import '../../../src/monaco/languages/definitions/lua/lua.dart' as lua;
import '../../../src/monaco/languages/definitions/markdown/markdown.dart'
    as markdown;
import '../../../src/monaco/languages/definitions/perl/perl.dart' as perl;
import '../../../src/monaco/languages/definitions/php/php.dart' as php;
import '../../../src/monaco/languages/definitions/powershell/powershell.dart'
    as powershell;
import '../../../src/monaco/languages/definitions/python/python.dart' as python;
import '../../../src/monaco/languages/definitions/r/r.dart' as r;
import '../../../src/monaco/languages/definitions/ruby/ruby.dart' as ruby;
import '../../../src/monaco/languages/definitions/rust/rust.dart' as rust;
import '../../../src/monaco/languages/definitions/scala/scala.dart' as scala;
import '../../../src/monaco/languages/definitions/scss/scss.dart' as scss;
import '../../../src/monaco/languages/definitions/shell/shell.dart' as shell;
import '../../../src/monaco/languages/definitions/solidity/solidity.dart'
    as solidity;
import '../../../src/monaco/languages/definitions/sql/sql.dart' as sql;
import '../../../src/monaco/languages/definitions/swift/swift.dart' as swift;
import '../../../src/monaco/languages/definitions/typescript/typescript.dart'
    as typescript;
import '../../../src/monaco/languages/definitions/vb/vb.dart' as vb;
import '../../../src/monaco/languages/definitions/xml/xml.dart' as xml;
import '../../../src/monaco/languages/definitions/yaml/yaml.dart' as yaml;

/// Bridges the **ported Monaco language definitions**
/// (`lib/src/monaco/languages/definitions/*`) into the Flutter widget layer.
///
/// Every definition is the real Monarch language (tokenizer rules, brackets,
/// embedded languages), so [MonarchHighlighter] produces the same scopes as
/// Monaco instead of the compact hand-written fallbacks.
class MonarchLanguageRegistry {
  const MonarchLanguageRegistry._();

  /// Alias → canonical language id (Monaco `register.ts` aliases).
  static const Map<String, String> aliases = <String, String>{
    'js': 'javascript',
    'jsx': 'javascript',
    'mjs': 'javascript',
    'cjs': 'javascript',
    'ts': 'typescript',
    'tsx': 'typescript',
    'py': 'python',
    'rb': 'ruby',
    'cs': 'csharp',
    'c#': 'csharp',
    'c++': 'cpp',
    'h': 'cpp',
    'hpp': 'cpp',
    'cc': 'cpp',
    'kt': 'kotlin',
    'kts': 'kotlin',
    'rs': 'rust',
    'golang': 'go',
    'sh': 'shell',
    'bash': 'shell',
    'zsh': 'shell',
    'ps1': 'powershell',
    'pwsh': 'powershell',
    'yml': 'yaml',
    'md': 'markdown',
    'htm': 'html',
    'xhtml': 'html',
    'sass': 'scss',
    'plaintext': 'plaintext',
    'text': 'plaintext',
    'txt': 'plaintext',
  };

  /// Language ids with a ported Monarch definition wired into the widget layer.
  static const List<String> supportedIds = <String>[
    'dart',
    'javascript',
    'typescript',
    'python',
    'java',
    'kotlin',
    'scala',
    'go',
    'rust',
    'cpp',
    'csharp',
    'swift',
    'ruby',
    'php',
    'lua',
    'perl',
    'r',
    'julia',
    'shell',
    'powershell',
    'bat',
    'sql',
    'graphql',
    'markdown',
    'html',
    'css',
    'scss',
    'less',
    'yaml',
    'xml',
    'ini',
    'dockerfile',
    'clojure',
    'elixir',
    'fsharp',
    'vb',
    'solidity',
  ];

  /// Canonical id for [languageId] (aliases resolved), or null.
  static String? resolve(String? languageId) {
    if (languageId == null || languageId.isEmpty) return null;
    final String id = languageId.toLowerCase();
    final String canonical = aliases[id] ?? id;
    return supportedIds.contains(canonical) ? canonical : null;
  }

  /// The ported Monarch definition for [languageId], or null when unknown.
  static IMonarchLanguage? languageFor(String? languageId) {
    final String? id = resolve(languageId);
    if (id == null) return null;
    switch (id) {
      case 'dart':
        return dart.language;
      case 'javascript':
        return javascript.language;
      case 'typescript':
        return typescript.language;
      case 'python':
        return python.language;
      case 'java':
        return java.language;
      case 'kotlin':
        return kotlin.language;
      case 'scala':
        return scala.language;
      case 'go':
        return go.language;
      case 'rust':
        return rust.language;
      case 'cpp':
        return cpp.language;
      case 'csharp':
        return csharp.language;
      case 'swift':
        return swift.language;
      case 'ruby':
        return ruby.language;
      case 'php':
        return php.language;
      case 'lua':
        return lua.language;
      case 'perl':
        return perl.language;
      case 'r':
        return r.language;
      case 'julia':
        return julia.language;
      case 'shell':
        return shell.language;
      case 'powershell':
        return powershell.language;
      case 'bat':
        return bat.language;
      case 'sql':
        return sql.language;
      case 'graphql':
        return graphql.language;
      case 'markdown':
        return markdown.language;
      case 'html':
        return html.language;
      case 'css':
        return css.language;
      case 'scss':
        return scss.language;
      case 'less':
        return less.language;
      case 'yaml':
        return yaml.language;
      case 'xml':
        return xml.language;
      case 'ini':
        return ini.language;
      case 'dockerfile':
        return dockerfile.language;
      case 'clojure':
        return clojure.language;
      case 'elixir':
        return elixir.language;
      case 'fsharp':
        return fsharp.language;
      case 'vb':
        return vb.language;
      case 'solidity':
        return solidity.language;
      default:
        return null;
    }
  }

  static final Map<String, ILexer> _lexerCache = <String, ILexer>{};

  /// Compiled lexer for [languageId], cached per canonical id.
  ///
  /// `compile()` reads (never mutates) the definition, so the result is shared
  /// by every highlighter instance of that language.
  static ILexer? lexerFor(String? languageId) {
    final String? id = resolve(languageId);
    if (id == null) return null;
    final ILexer? cached = _lexerCache[id];
    if (cached != null) return cached;
    final IMonarchLanguage? language = languageFor(id);
    if (language == null) return null;
    final ILexer lexer = compile(id, language);
    _lexerCache[id] = lexer;
    return lexer;
  }
}
